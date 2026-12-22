import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../settings/definitions.dart' as defs;
import '../sendspin/session_player.dart';
import '../settings/settings_manager.dart';
import '../wake_word/background_listening.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';

/// One entry in the launcher whitelist: the package to open and the label
/// cached at pick time, so both UIs can name it without asking the device.
class LauncherApp {
  const LauncherApp({required this.package, required this.label});

  final String package;
  final String label;

  Map<String, Object?> toJson() => {'package': package, 'label': label};
}

/// Decode launcher.apps, dropping anything malformed rather than failing:
/// the setting is written by the pickers but can arrive over the API.
List<LauncherApp> decodeLauncherApps(String json) {
  try {
    final raw = jsonDecode(json);
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && '${item['package'] ?? ''}'.trim().isNotEmpty)
          LauncherApp(
            package: '${item['package']}'.trim(),
            label: '${item['label'] ?? item['package']}',
          ),
    ];
  } catch (_) {
    return const [];
  }
}

/// Decode kiosk.allowed_apps, the packages a locked kiosk offers.
Set<String> decodeKioskAllowedApps(String json) {
  try {
    final raw = jsonDecode(json);
    if (raw is! List) return const {};
    return {
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    };
  } catch (_) {
    return const {};
  }
}

/// Decode launcher.app_displays: the display each app opens on, by
/// package. An empty name is the kiosk's own display, and an app left out
/// follows launcher.display.
Map<String, String> decodeLauncherAppDisplays(String json) {
  try {
    final raw = jsonDecode(json);
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String &&
            (entry.key as String).trim().isNotEmpty &&
            entry.value is String)
          (entry.key as String).trim(): entry.value as String,
    };
  } catch (_) {
    return const {};
  }
}

/// A display apps can open on (issue #1942). [key] is what launcher.display
/// stores: empty for the kiosk's own display, the display's name for any
/// other.
class LauncherDisplay {
  const LauncherDisplay({
    required this.key,
    required this.name,
    required this.id,
    required this.width,
    required this.height,
  });

  final String key;
  final String name;

  /// Android's id, which changes each time the display is connected.
  final int id;
  final int width;
  final int height;

  Map<String, Object?> toJson() => {
    'key': key,
    'name': name,
    'id': id,
    'width': width,
    'height': height,
    'default': key.isEmpty,
  };
}

/// Decode the platform's display list, dropping anything malformed.
List<LauncherDisplay> decodeLauncherDisplays(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map && item['key'] is String && item['name'] is String)
        LauncherDisplay(
          key: item['key'] as String,
          name: item['name'] as String,
          id: (item['id'] as num?)?.toInt() ?? 0,
          width: (item['width'] as num?)?.toInt() ?? 0,
          height: (item['height'] as num?)?.toInt() ?? 0,
        ),
];

/// The minimal app launcher (issue #114): a whitelisted set of installed
/// apps the kiosk can open, and the clock that brings the kiosk back.
///
/// The overlay itself is AppLauncherOverlay in the kiosk screen's stack;
/// this manager owns its visibility, the installed-apps enumeration the
/// pickers read, the icon cache, and auto-return: after any launchApp
/// (this launcher, a gesture, an ESPHome button), an armed timer calls bringToFront
/// once the configured time has passed with the app still backgrounded
/// and untouched. The "untouched" comes from a native touch watch window
/// (TouchWatchOverlay, issue #317) that reports every touch in the other
/// app; each one restarts the clock, so the return only ever interrupts
/// an app nobody is using. Where the watch cannot be put up the clock
/// runs plain, which is what it always did. Media playing in any other
/// app holds the return too (issue #1055), and so does a call (issue
/// #1155): the clock waits for it to end and then runs its full time
/// again.
///
/// The return button (issue #2076) is the way back by hand: a native
/// button over the other app (ReturnButtonOverlay), put up by the same
/// pause that arms auto-return and independent of it.
class AppLauncherManager extends Manager with WidgetsBindingObserver {
  AppLauncherManager(super.bus, super.commands, super.log, this._settings);

  final SettingsManager _settings;

  static const _channel = MethodChannel('kiosk_satellite/background');

  /// Whether the launcher overlay is up. The overlay widget listens.
  final visible = ValueNotifier<bool>(false);

  /// True while Compass shows this as the view in hand. Compass then
  /// decides when it goes (Return to center), so its own idle close stands
  /// down, and the screensaver starts over it as over a dashboard.
  final compassView = ValueNotifier<bool>(false);

  /// PNG bytes per package, null cached too (missing app, no icon). Cleared
  /// never: icons are stable and the set is bounded by the whitelist.
  final _icons = <String, Uint8List?>{};

  /// The displays apps can open on, the kiosk's own first. One entry on
  /// most kiosks, and empty where the platform cannot say.
  List<LauncherDisplay> displays = const [];

  StreamSubscription<AppLaunched>? _launchSub;
  StreamSubscription<SettingChanged>? _settingSub;
  StreamSubscription<ScreensaverStateChanged>? _saverSub;
  Timer? _returnTimer;

  /// Set by [AppLaunched] and consumed by the pause that follows it. The
  /// window keeps an old launch from arming a return on some unrelated
  /// background trip minutes later (the drawer, a permission screen).
  DateTime? _launchedAt;
  static const _armWindow = Duration(seconds: 15);

  /// What the clock ran out on and now waits for to end, at which point
  /// the full idle time starts over. Null while the clock runs plain.
  _Hold? _heldBy;
  static const _mediaPoll = Duration(seconds: 5);

  /// Whether the last trip off screen was to an app the kiosk opened. Kept
  /// while the kiosk is on screen: a voice interaction or a camera view can
  /// bring it forward and send it back behind that same app.
  bool _awayInLaunchedApp = false;

  /// Whether the return button is up over the other app. Read by the tests.
  bool returnButtonUp = false;

  /// Whether the native touch watch is up for the current arm; false also
  /// while nothing is armed. Read by the tests and the logs.
  bool watchingTouches = false;

  @override
  String get name => 'launcher';

  /// Optional role-permission resolver wired by [AppContainer].
  ({bool restricted, bool appsAllowed, Set<String>? allowedPackages})
      Function()?
      resolveRoleAccess;

  /// The configured whitelist, decoded fresh so setting changes apply live.
  List<LauncherApp> get apps =>
      decodeLauncherApps(_settings.get(defs.launcherApps));

  /// The whitelist's apps permitted for the active non-admin role (or Guest
  /// while Kiosk Mode is locked), in the whitelist's order.
  List<LauncherApp> get kioskApps {
    final access = resolveRoleAccess?.call();
    if (access == null) return apps;
    if (!access.appsAllowed) return const [];
    final allowed = access.allowedPackages;
    if (allowed == null) return apps;
    return [
      for (final app in apps)
        if (allowed.contains(app.package)) app,
    ];
  }

  /// Whether the open launcher came from the unlocked admin Quick Controls,
  /// past the exit gesture and PIN.
  bool _unlocked = false;

  /// What the launcher shows now: the role's permitted apps when role
  /// restrictions apply, unless it was opened from an unlocked admin session.
  List<LauncherApp> get shown {
    if (_unlocked) return apps;
    final access = resolveRoleAccess?.call();
    if (access == null) {
      return _settings.get(defs.kioskEnabled) ? kioskApps : apps;
    }
    return access.restricted ? kioskApps : apps;
  }

  /// The apps a plugin may open (issue #1122): the launcher's apps, the
  /// role's allowed apps when restricted, and none while the launcher is
  /// off, Apps is not allowed for the active role or Lockdown Mode holds.
  List<LauncherApp> get pluginApps {
    if (!_settings.get(defs.launcherEnabled) ||
        _settings.get(defs.lockdownEnabled)) {
      return const [];
    }
    final access = resolveRoleAccess?.call();
    if (access == null || !access.restricted) return apps;
    return kioskApps;
  }

  /// Opens the launcher. [unlocked] is the full menu's open, which shows
  /// every app even while kiosk mode is on.
  void open({bool unlocked = false}) {
    _unlocked = unlocked;
    visible.value = true;
  }

  @override
  Future<void> init() async {
    commands.register(
      Command(
        name: 'installedApps',
        description:
            'Every launchable app on the device, alphabetical: '
            '[{package, label}]. What the whitelist pickers choose from.',
        handler: (_) async {
          try {
            final raw = await _channel.invokeMethod<List<Object?>>('listApps');
            return CommandResult.ok([
              for (final item in raw ?? const [])
                if (item is Map)
                  {
                    'package': '${item['package']}',
                    'label': '${item['label']}',
                  },
            ]);
          } on MissingPluginException {
            return const CommandResult.fail('listing apps is Android-only');
          } on PlatformException catch (e) {
            return CommandResult.fail('could not list apps: $e');
          }
        },
      ),
    );

    commands.register(
      Command(
        name: 'displays',
        description:
            'The displays an app can open on, the kiosk\'s own first: '
            '[{key, name, id, width, height, default}]. key is what '
            'launcher.display and launchApp take.',
        handler: (_) async {
          await refreshDisplays();
          return CommandResult.ok([for (final d in displays) d.toJson()]);
        },
      ),
    );

    commands.register(
      Command(
        name: 'foregroundApp',
        description:
            'The app on screen right now: {package, label}. Naming other '
            'apps needs the Usage access grant; without it the answer is '
            'this app while it is frontmost and {package: null} otherwise.',
        handler: (_) async {
          try {
            final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
              'foregroundApp',
            );
            if (raw != null) {
              return CommandResult.ok({
                'package': '${raw['package']}',
                'label': '${raw['label']}',
              });
            }
          } on MissingPluginException {
            // Not Android; fall through to what the lifecycle knows.
          } on PlatformException catch (e) {
            log.warn(name, 'foregroundApp failed: $e');
          }
          // No grant (or no usage event yet): the one app we can still
          // vouch for is ourselves, while resumed.
          final resumed = Lifecycle.onScreen;
          return CommandResult.ok({
            'package': resumed ? 'me.jxl.kiosk_satellite' : null,
            'label': resumed ? 'Kiosk Satellite' : null,
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'showAppLauncher',
        description:
            'Open the app launcher overlay. Fails when no apps are '
            'configured, so a caller can say so instead of showing nothing.',
        handler: (_) async {
          // The master switch is a hard gate for every opener — the menu
          // checks it itself, and ESPHome and the remote API both land here.
          if (!_settings.get(defs.launcherEnabled)) {
            return const CommandResult.fail('the app launcher is disabled');
          }
          if (apps.isEmpty) {
            return const CommandResult.fail('no launcher apps configured');
          }
          // Whoever stands at a locked kiosk gets its apps only, whatever
          // opened the launcher.
          if (_settings.get(defs.kioskEnabled) && kioskApps.isEmpty) {
            return const CommandResult.fail(
              'no launcher apps are allowed in kiosk mode',
            );
          }
          // Same choreography as a camera view: an ESPHome open must land on a
          // lit, frontmost kiosk, not behind a dark panel or screensaver.
          await commands.execute('screenOn', const {});
          await commands.execute('bringToFront', const {});
          await commands.execute('stopScreensaver', const {});
          open();
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'pluginLauncherApps',
        description:
            'The launcher apps a plugin may open: [{package, label}]. '
            'Only the kiosk mode apps while kiosk mode is on and none '
            'while the launcher is off or Lockdown Mode holds.',
        handler: (_) async =>
            CommandResult.ok([for (final app in pluginApps) app.toJson()]),
      ),
    );

    commands.register(
      Command(
        name: 'pluginLaunchApp',
        description:
            'Open a launcher app for a plugin. Fails for a package '
            'pluginLauncherApps does not list.',
        params: const {'package': 'Android package from pluginLauncherApps'},
        handler: (p) async {
          final package = '${p['package'] ?? ''}'.trim();
          if (!pluginApps.any((app) => app.package == package)) {
            return const CommandResult.fail(
              'the app is not one the launcher offers',
            );
          }
          return commands.execute('launchApp', {'package': package});
        },
      ),
    );

    commands.register(
      Command(
        name: 'hideAppLauncher',
        description: 'Close the app launcher overlay.',
        handler: (_) async {
          visible.value = false;
          return const CommandResult.ok();
        },
      ),
    );

    _launchSub = bus.on<AppLaunched>().listen((_) {
      _launchedAt = DateTime.now();
      // The overlay's job ended the moment another app came up over it.
      visible.value = false;
    });

    // An abandoned launcher gives way to the screensaver rather than
    // greeting whoever walks past at 3am.
    _saverSub = bus.on<ScreensaverStateChanged>().listen((e) {
      // A Compass view stays under the screensaver, as a dashboard does.
      if (e.active && !compassView.value) visible.value = false;
    });

    // Auto-return rides on bringToFront, which Android 10+ only honors
    // with the draw-over-apps grant, and the return button is drawn with
    // it: send the grant screen when either switch goes on without it, the
    // same dance as restartApp and the status-bar shield.
    _settingSub = bus.on<SettingChanged>().listen((e) async {
      // Turning the launcher off closes an overlay already on screen.
      if (e.key == defs.launcherEnabled.key && e.value != true) {
        visible.value = false;
        await _hideReturnButton();
        return;
      }
      if (e.key == defs.launcherReturnButton.key && e.value != true) {
        await _hideReturnButton();
        return;
      }
      // A changed whitelist warms its icons right away, so the next open
      // never waits on them, and an app taken off it gives up its display.
      if (e.key == defs.launcherApps.key) {
        warmIcons();
        await _dropRemovedAppDisplays();
        return;
      }
      if ((e.key != defs.launcherAutoReturn.key &&
              e.key != defs.launcherReturnButton.key) ||
          e.value != true) {
        return;
      }
      try {
        final can =
            await _channel.invokeMethod<bool>('canBringToFront') ?? false;
        if (!can) {
          unawaited(
            commands.execute('requestOsPermissions', {
              'which': ['overlay'],
            }),
          );
        }
      } on MissingPluginException {
        // Not Android; nothing to grant.
      } on PlatformException catch (e) {
        log.warn(name, 'overlay grant check failed: $e');
      }
    });

    if (Platform.isAndroid) WidgetsBinding.instance.addObserver(this);
    BackgroundListening.onTouchSeen = touchSeen;
    BackgroundListening.onReturnTapped = returnTapped;
    BackgroundListening.onReturnedToBackground = sentBack;
    BackgroundListening.onDisplaysChanged = () => unawaited(refreshDisplays());
    await refreshDisplays();

    // The whitelist is small and icons are immutable: warm them at boot
    // so the launcher's very first open paints complete.
    if (_settings.get(defs.launcherEnabled)) warmIcons();
  }

  /// Read the displays again: at start, when one is plugged or unplugged
  /// and whenever a settings UI asks for the list.
  Future<void> refreshDisplays() async {
    try {
      displays = decodeLauncherDisplays(
        await _channel.invokeMethod<Object?>('listDisplays'),
      );
    } on MissingPluginException {
      displays = const [];
    } on PlatformException catch (e) {
      log.warn(name, 'listing displays failed: $e');
    }
    _settings.updateLauncherDisplays([
      for (final d in displays) (key: d.key, name: d.name),
    ]);
    _showDisplayRow();
  }

  /// The Display row is left out of both settings UIs while the device
  /// has one display, and so is the Display per app group under it.
  void _showDisplayRow() {
    final key = defs.launcherDisplay.key;
    if (severalDisplays) {
      defs.deviceHiddenKeys.remove(key);
    } else {
      defs.deviceHiddenKeys.add(key);
    }
  }

  /// Whether there is a display to choose: a second one is connected.
  bool get severalDisplays => displays.length > 1;

  /// The display each app opens on, for the apps that do not follow
  /// launcher.display.
  Map<String, String> get appDisplays =>
      decodeLauncherAppDisplays(_settings.get(defs.launcherAppDisplays));

  /// Saves [display] as the display [package] opens on. Null goes back to
  /// following launcher.display, and empty is the kiosk's own display.
  Future<void> setAppDisplay(String package, String? display) async {
    final next = {...appDisplays};
    display == null ? next.remove(package) : next[package] = display;
    await _settings.setFromJson(defs.launcherAppDisplays.key, jsonEncode(next));
  }

  /// An app taken off the launcher gives up the display picked for it.
  Future<void> _dropRemovedAppDisplays() async {
    final picks = appDisplays;
    final kept = {for (final app in apps) app.package};
    if (picks.keys.every(kept.contains)) return;
    await _settings.setFromJson(
      defs.launcherAppDisplays.key,
      jsonEncode({
        for (final entry in picks.entries)
          if (kept.contains(entry.key)) entry.key: entry.value,
      }),
    );
  }

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final returned = _returned.returned(state);
    if (state == AppLifecycleState.paused) {
      final launched = _launchedAt;
      _awayInLaunchedApp =
          launched != null &&
          DateTime.now().difference(launched) <= _armWindow;
      if (_awayInLaunchedApp) _arm();
    } else if (returned) {
      _disarm();
      unawaited(_hideReturnButton());
      _launchedAt = null;
    }
  }

  /// The kiosk is behind an app it opened: set up the ways back.
  void _arm() {
    // Both flags at runtime: the stored switches survive the master switch
    // going off, and must not act while it is.
    if (!_settings.get(defs.launcherEnabled)) return;
    if (_settings.get(defs.launcherReturnButton)) {
      unawaited(_showReturnButton());
    }
    if (!_settings.get(defs.launcherAutoReturn)) return;
    final seconds = _settings.get(defs.launcherAutoReturnSeconds).toInt();
    log.info(name, 'auto-return armed: ${seconds}s idle');
    _startClock(seconds);
    unawaited(_watchTouches(true));
    if (_settings.get(defs.launcherAutoReturnMedia)) {
      unawaited(_checkMediaAccess());
    }
  }

  /// The kiosk came forward over a launched app for a voice interaction or
  /// a camera view and went back behind it, so the ways back are needed
  /// again. Public because it is a callback.
  void sentBack() {
    if (!_awayInLaunchedApp) return;
    // The pause that follows arms them, unless it got here first.
    if (Lifecycle.onScreen) {
      _launchedAt = DateTime.now();
    } else {
      _arm();
    }
  }

  /// The return button's tap. Public because it is the channel callback.
  Future<void> returnTapped() async {
    log.info(name, 'return button: bringing the kiosk back');
    final result = await commands.execute('bringToFront', const {});
    if (result.data == false) {
      log.warn(name, 'the return button needs the draw-over-apps grant');
    }
  }

  Future<void> _showReturnButton() async {
    returnButtonUp = true;
    final up = await _returnButton(true);
    // Back on screen or switched off while the answer was on its way.
    if (!returnButtonUp) return;
    returnButtonUp = up;
    if (!up) {
      log.warn(
        name,
        'the return button cannot show (draw-over-apps grant missing?)',
      );
    }
  }

  Future<void> _hideReturnButton() async {
    if (!returnButtonUp) return;
    returnButtonUp = false;
    await _returnButton(false);
  }

  Future<bool> _returnButton(bool show) async {
    try {
      return await _channel.invokeMethod<bool>('returnButton', {
            'show': show,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      log.warn(name, 'return button failed: $e');
      return false;
    }
  }

  /// (Re)start the idle clock. Armed once on pause, and again on every
  /// touch the watch reports, so the return only fires after [seconds]
  /// with nobody touching the other app.
  void _startClock(int seconds) {
    _heldBy = null;
    _schedule(Duration(seconds: seconds), seconds);
  }

  void _schedule(Duration after, int seconds) {
    _returnTimer?.cancel();
    late final Timer timer;
    timer = Timer(after, () => _ranOut(timer, seconds));
    _returnTimer = timer;
  }

  /// The clock ran out, or a hold looks again. A call or playing media
  /// keeps the kiosk away and is asked about again shortly; once it ends
  /// the full idle time starts over.
  Future<void> _ranOut(Timer timer, int seconds) async {
    final hold = await _holdNow();
    // A touch, a return or a disarm while the answer was on its way owns
    // the clock now.
    if (!identical(_returnTimer, timer)) return;
    if (hold != null) {
      if (_heldBy != hold) {
        log.info(
          name,
          hold == _Hold.call
              ? 'auto-return: a call is on, waiting for it to end'
              : 'auto-return: media is playing, waiting for it to stop',
        );
      }
      _heldBy = hold;
      _schedule(_mediaPoll, seconds);
      return;
    }
    if (_heldBy != null) {
      final ended = _heldBy == _Hold.call ? 'the call ended' : 'media stopped';
      log.info(name, 'auto-return: $ended, ${seconds}s again');
      _startClock(seconds);
      return;
    }
    _returnTimer = null;
    unawaited(_watchTouches(false));
    // The state may have moved since the timer was set; only pull the
    // kiosk forward if it is genuinely still behind the other app.
    if (Lifecycle.onScreen) return;
    log.info(name, 'auto-return: bringing the kiosk back');
    final result = await commands.execute('bringToFront', const {});
    if (result.data == false) {
      log.warn(name, 'auto-return needs the draw-over-apps grant');
    }
  }

  /// What keeps the kiosk away right now, if anything. A call needs no
  /// grant, so it is asked about first and holds even without
  /// Notification access.
  Future<_Hold?> _holdNow() async {
    if (!_settings.get(defs.launcherAutoReturnMedia)) return null;
    if (await _inCall()) return _Hold.call;
    if (await SessionPlayer.anyPlaying()) return _Hold.media;
    return null;
  }

  Future<bool> _inCall() async {
    try {
      return await _channel.invokeMethod<bool>('inCall') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Said once per arm, like the touch watch's warning: without the grant
  /// no media reads as playing, so only touches and calls hold the clock.
  Future<void> _checkMediaAccess() async {
    if (await SessionPlayer.hasAccess()) return;
    if (_returnTimer == null) return;
    log.warn(
      name,
      'auto-return: media playing in the other app cannot be seen '
      '(Notification access missing), only touches and calls hold the '
      'return',
    );
  }

  void _disarm() {
    _heldBy = null;
    if (_returnTimer == null && !watchingTouches) return;
    _returnTimer?.cancel();
    _returnTimer = null;
    unawaited(_watchTouches(false));
  }

  /// The native touch watch's report (issue #317): someone is using the
  /// other app, so the idle clock starts over. Public because it is the
  /// channel callback; ignored while nothing is armed.
  void touchSeen() {
    if (_returnTimer == null) return;
    final seconds = _settings.get(defs.launcherAutoReturnSeconds).toInt();
    log.debug(name, 'auto-return: touch in the other app, ${seconds}s again');
    _startClock(seconds);
  }

  Future<void> _watchTouches(bool on) async {
    try {
      final up =
          await _channel.invokeMethod<bool>('watchTouches', {'on': on}) ??
          false;
      watchingTouches = on && up;
      if (on && !up) {
        // No grant, or an app that hides overlays: the clock runs plain,
        // as it did before the watch existed.
        log.warn(
          name,
          'auto-return: touches in the other app cannot be seen '
          '(draw-over-apps grant missing?), returning after the time '
          'regardless',
        );
      }
    } on MissingPluginException {
      watchingTouches = false;
    } on PlatformException catch (e) {
      watchingTouches = false;
      log.warn(name, 'touch watch failed: $e');
    }
  }

  /// The cached icon without a channel round trip, for the overlay's
  /// synchronous first frame; [hasIcon] tells a missing app's cached null
  /// from a fetch that has not happened yet.
  Uint8List? cachedIcon(String package) => _icons[package];
  bool hasIcon(String package) => _icons.containsKey(package);

  /// Fetch every whitelisted icon into the cache ahead of need, so the
  /// launcher's first open paints its tiles in one frame instead of
  /// flashing placeholders while each icon loads.
  void warmIcons() {
    for (final app in apps) {
      if (!_icons.containsKey(app.package)) unawaited(icon(app.package));
    }
  }

  /// The launcher icon for [package] as PNG bytes, memoized. Null when the
  /// app is gone or the platform cannot render one.
  Future<Uint8List?> icon(String package) async {
    if (_icons.containsKey(package)) return _icons[package];
    Uint8List? bytes;
    try {
      // Typed by hand rather than through invokeMethod's cast: an answer
      // of the wrong shape means no icon, never a throw out of a warm-up.
      final raw = await _channel.invokeMethod<Object?>('appIcon', {
        'package': package,
      });
      bytes = raw is Uint8List ? raw : null;
    } on MissingPluginException {
      bytes = null;
    } on PlatformException catch (e) {
      log.warn(name, 'icon for $package failed: $e');
      bytes = null;
    }
    _icons[package] = bytes;
    return bytes;
  }

  @override
  Future<void> dispose() async {
    if (Platform.isAndroid) WidgetsBinding.instance.removeObserver(this);
    BackgroundListening.onTouchSeen = null;
    BackgroundListening.onReturnTapped = null;
    BackgroundListening.onReturnedToBackground = null;
    BackgroundListening.onDisplaysChanged = null;
    _disarm();
    unawaited(_hideReturnButton());
    await _launchSub?.cancel();
    await _settingSub?.cancel();
    await _saverSub?.cancel();
    _returnTimer?.cancel();
    visible.dispose();
    compassView.dispose();
  }
}

/// What holds the auto-return clock once it runs out.
enum _Hold { media, call }
