import 'dart:async' show StreamSubscription, Timer, unawaited;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/command_registry.dart';
import '../../core/app_locales.dart';
import '../../l10n/generated/ui_strings.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../core/rom_profile.dart';
import '../files/files_manager.dart' show legacyStorage;
import '../gestures/gesture_mappings.dart';
import '../launcher/app_launcher_manager.dart' show decodeLauncherAppDisplays;
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../users/user_manager.dart';
import '../users/user_model.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';
import '../wake_word/background_listening.dart';
import '../wake_word/system_permissions.dart' show SystemPermissions;

/// Whether the status bar stays hidden: its Screen setting, or kiosk mode
/// and lockdown, which always hide both bars (a visible navigation bar or
/// taskbar is a way out of the kiosk, and the status bar opens the shade).
/// main.dart picks the system UI mode from these and the native side gets
/// them as "hideStatusBar" and "hideNavigationBar".
bool hidesStatusBar(SettingsManager settings) =>
    settings.get(defs.screenHideStatusBar) || _kioskHidesBars(settings);

/// Whether the navigation bar stays hidden; see [hidesStatusBar].
bool hidesNavigationBar(SettingsManager settings) =>
    settings.get(defs.screenHideNavigationBar) || _kioskHidesBars(settings);

bool _kioskHidesBars(SettingsManager settings) =>
    settings.get(defs.kioskEnabled) || settings.get(defs.lockdownEnabled);

/// Lockdown: keeping the device in the app and the app on the device.
///
/// The declarative half lives in the Kiosk settings; this manager folds them
/// into one flag bundle and pushes it over the platform channel, where
/// KioskLock.kt does the Activity-level work (key swallowing, screen
/// re-wake, the status-bar shield, screen pinning, tap counting). The
/// gesture comes back the other way as [KioskExitGesture]; the kiosk screen
/// owns the PIN prompt and the menu it guards.
///
/// iOS has no self-lockdown for ordinary apps (Guided Access is the OS's
/// answer), so everything here is Android-only and quietly inert elsewhere.
class KioskManager extends Manager with WidgetsBindingObserver {
  KioskManager(super.bus, super.commands, super.log, this._settings);

  final SettingsManager _settings;

  /// Armed when the app loses the foreground under lockdown (or under
  /// kiosk mode with Disable home wanted but not pinned); see
  /// [didChangeAppLifecycleState].
  Timer? _reclaimTimer;

  /// Set by the kiosk screen while its drawer or the settings are open:
  /// grant screens launched from there pause the app legitimately, and
  /// the kiosk-mode reclaim must not yank the owner out of them.
  bool menuBusy = false;

  /// Whether the device itself can be restarted from here (issue #528): as
  /// device owner through the device policy, or through a granted Shizuku
  /// connection. Read by the drawer's Restart Device entry; refreshed by
  /// every support ask and whenever the Shizuku connection changes.
  final rebootSupported = ValueNotifier<bool>(false);

  /// The last sanctioned app launch (launcher, gesture, ESPHome). A pause
  /// right after one is the launched app coming up — the launcher's
  /// auto-return owns the way back, not the reclaim.
  DateTime? _appLaunchedAt;
  static const _launchGrace = Duration(seconds: 15);

  /// Last resume-triggered re-pin attempt; see [_repinOnResume]. On devices
  /// without ownership startLockTask pops a consent dialog, and on OEMs
  /// where that dialog pauses the Activity, declining it would resume us
  /// straight into asking again, forever. The cooldown breaks that loop.
  DateTime? _repinAt;
  static const _repinCooldown = Duration(seconds: 5);

  /// The kiosk is standing down for an update install (issue #170): lock
  /// task pinning blocks Android's install confirmation screen outright,
  /// and the foreground reclaim would pull the kiosk back over it within
  /// seconds. Set by pauseKioskForInstall, cleared by
  /// resumeKioskAfterInstall or the backstop timer below.
  bool _installPause = false;
  Timer? _installPauseTimer;

  /// The panel's logical state, mirrored from the screen manager's
  /// announcements, for the HOME press gate in [onHomePressed].
  bool _screenOn = true;

  /// A confirmation nobody answers must not leave the kiosk down forever:
  /// after this long the protections re-arm on their own.
  static const _installPauseLimit = Duration(minutes: 10);

  /// Kiosk mode wants Home dead. When the pin holds, it already is; the
  /// reclaim covers the gap where pinning was declined or lost.
  bool get _kioskHomeGuard =>
      _settings.get(defs.kioskEnabled) && _settings.get(defs.kioskDisableHome);

  static const _channel = MethodChannel('kiosk_satellite/kiosk_lock');

  /// The device-admin grant screen for "Screen off" (see MainActivity /
  /// BackgroundBridge; the Activity one shows the proper one-tap dialog).
  static const _adminChannel = MethodChannel('kiosk_satellite/admin');
  static const _backgroundChannel = MethodChannel('kiosk_satellite/background');
  static const _brightnessChannel = MethodChannel('kiosk_satellite/brightness');
  static const _mediaSessionsChannel = MethodChannel(
    'kiosk_satellite/media_sessions',
  );

  @override
  String get name => 'kiosk';

  /// Whether lockdown is on — the kiosk screen swaps the drawer swipe for
  /// the exit gesture while this holds.
  bool get locked => _settings.get(defs.kioskEnabled);

  StreamSubscription<SettingChanged>? _settingsSubscription;

  String get _lockShieldText => lookupUiStrings(
    appLocaleForLanguage(_settings.get(defs.uiLanguage)),
  ).lockdownScreenLocked;

  /// Whether Lockdown Mode holds (discussion #143): the kiosk screen keeps
  /// a touch shield over everything and the exit gesture disables the mode
  /// instead of opening the menu.
  bool get lockdownActive => _settings.get(defs.lockdownEnabled);

  /// Lifts a lock started from the kiosk menu after Unlock automatically
  /// after (issue #1367). Canceled when the lock ends any other way.
  Timer? _autoUnlockTimer;

  /// The kiosk menu's Lockdown Mode entry. Locks from Home Assistant or
  /// the remote admin go straight to the setting and never time out.
  Future<void> lockFromMenu() async {
    await _settings.set(defs.lockdownEnabled, true);
    _autoUnlockTimer?.cancel();
    _autoUnlockTimer = null;
    final minutes = _settings.get(defs.lockdownAutoUnlockMinutes).round();
    if (minutes <= 0 || !lockdownActive) return;
    log.info(name, 'lockdown from the menu: unlocking in $minutes min');
    _autoUnlockTimer = Timer(Duration(minutes: minutes), () async {
      _autoUnlockTimer = null;
      if (!lockdownActive) return;
      log.info(name, 'lockdown: unlocking automatically');
      await _settings.set(defs.lockdownEnabled, false);
    });
  }

  /// Taps a gesture variant needs; 0 disables the counter. Lockdown and
  /// kiosk each pick their own variant, but only one is armed at a time —
  /// the lockdown gesture replaces the kiosk one while the mode holds.
  static int gestureTapCount(String gesture) => switch (gesture) {
    'taps5' || 'taps5hold' => 5,
    'taps7' || 'taps7hold' => 7,
    _ => 0,
  };

  /// Optional multi-user coordinator, set by the app container.
  UserManager? users;

  /// Whether [pin] matches the configured PIN. An empty setting means no
  /// PIN is asked at all.
  bool get pinRequired => _settings.get(defs.kioskPin).isNotEmpty;
  bool pinMatches(String pin) => pin == _settings.get(defs.kioskPin);

  /// Whether unlocking Kiosk Mode (or Lockdown Mode when [lockdown] is true)
  /// requires a PIN: either the device kiosk PIN or a permitted user's PIN.
  bool pinRequiredFor({bool lockdown = false}) =>
      pinRequired || (users?.hasUnlockPin(lockdown: lockdown) ?? false);

  /// Checks [pin] against permitted user PINs first, then the device kiosk PIN.
  ({bool ok, KioskUser? user}) verifyUnlockPin(
    String pin, {
    bool lockdown = false,
  }) {
    final matchedUser = users?.matchUnlockPin(pin, lockdown: lockdown);
    if (matchedUser != null) return (ok: true, user: matchedUser);
    return (ok: pinRequired && pinMatches(pin), user: null);
  }

  // ── Ground Control Vision Match ──

  /// Everyone Face Recognition names at the kiosk, by Ground Control person
  /// id, and their names.
  Map<String, String> _facesInView = const {};
  StreamSubscription<FaceInViewChanged>? _facesSubscription;

  /// Whether a chosen person was in view when Disable Lockdown Mode for
  /// last looked, so a lock from Home Assistant holds until someone chosen
  /// arrives again.
  bool _chosenWasHere = false;
  Timer? _faceRelockTimer;

  /// Whether the exit gesture skips the kiosk PIN now: Skip PIN when an admin
  /// is recognized (Kiosk Mode) or Disable Lockdown Mode for allowed users
  /// (Lockdown Mode), with a qualifying recognized user at the kiosk. Says so
  /// in the log and to Ground Control's vision session when it does.
  bool faceSkipsPin({required bool lockdown}) {
    final rule = lockdown ? defs.lockdownFaceDisable : defs.kioskFaceSkipPin;
    if (!_settings.visible(rule) || !_settings.get(rule)) {
      return false;
    }
    final who = _allowedFaceFor(lockdown: lockdown);
    if (who == null) return false;
    log.info(
      name,
      '${lockdown ? 'lockdown' : 'kiosk'} PIN skipped: ${who.name} is at the '
      'kiosk',
    );
    bus.publish(FacePinSkipped(lockdown: lockdown, name: who.name, id: who.id));
    return true;
  }

  /// A recognized user in view whose role qualifies for [lockdown] unlock or
  /// Kiosk Mode PIN skip, or null. When Users & Roles has no users configured
  /// yet, any enrolled Ground Control person in view qualifies.
  ({String id, String name})? _allowedFaceFor({required bool lockdown}) {
    final u = users;
    if (u != null && u.multiUserConfigured) {
      return u.matchingFaceInView(
        _facesInView,
        (_, role) => lockdown
            ? (role.permissions.admin || role.permissions.unlockLockdown)
            : role.permissions.admin,
      );
    }
    if (_facesInView.isEmpty) return null;
    final first = _facesInView.entries.first;
    return (id: first.key, name: first.value);
  }

  /// Disable Lockdown Mode for allowed users: Lockdown Mode off when an
  /// allowed user whose role can disable Lockdown Mode arrives. With Turn
  /// Lockdown Mode back on, on again [defs.lockdownFaceRelockAfter] after none
  /// is in view.
  void _followFaces() {
    final on =
        _settings.visible(defs.lockdownFaceDisable) &&
        _settings.get(defs.lockdownFaceDisable);
    final relock =
        on &&
        _settings.visible(defs.lockdownFaceRelock) &&
        _settings.get(defs.lockdownFaceRelock);
    if (!relock) {
      _faceRelockTimer?.cancel();
      _faceRelockTimer = null;
    }
    if (!on) {
      _chosenWasHere = false;
      return;
    }
    final who = _allowedFaceFor(lockdown: true);
    if (who != null) {
      _faceRelockTimer?.cancel();
      _faceRelockTimer = null;
      if (!_chosenWasHere && lockdownActive) {
        log.info(name, 'lockdown off: ${who.name} is at the kiosk');
        bus.publish(
          FaceLockdownChanged(locked: false, name: who.name, id: who.id),
        );
        unawaited(_settings.set(defs.lockdownEnabled, false));
      }
    } else if (relock && !lockdownActive && _faceRelockTimer == null) {
      _faceRelockTimer = Timer(defs.lockdownFaceRelockAfter, () {
        _faceRelockTimer = null;
        if (lockdownActive || _allowedFaceFor(lockdown: true) != null) {
          return;
        }
        log.info(name, 'lockdown on: no allowed user is at the kiosk');
        bus.publish(const FaceLockdownChanged(locked: true));
        unawaited(_settings.set(defs.lockdownEnabled, true));
      });
    }
    _chosenWasHere = who != null;
  }

  /// Whether the System UI guard (the accessibility service that closes
  /// the notification shade and recents while protections hold) is enabled
  /// in Android's Accessibility settings.
  Future<bool> uiGuardEnabled() async =>
      await _invoke<bool>('hasUiGuard') ?? false;

  /// Open Android's Accessibility settings, where the guard is enabled.
  /// On a custom ROM exposing IRomPermissionService, grant directly first.
  Future<void> openUiGuardSettings() async {
    if (await RomChannel.hasPermissionService()) {
      await RomChannel.grantPermissions(const ['uiGuard']);
      if (await uiGuardEnabled()) return;
    }
    await _invoke<void>('openUiGuardSettings');
  }

  /// Let touches through the screen-level lockdown shield (or stop again):
  /// the exit gesture's PIN dialog is ordinary Flutter UI underneath it.
  Future<void> setLockShieldPassThrough(bool value) {
    _pinPassThrough = value;
    return _pushPassThrough();
  }

  bool _pinPassThrough = false;
  bool _screensaverUp = false;
  StreamSubscription<ScreensaverStateChanged>? _screensaverSubscription;

  /// Lockdown Mode > Allow At a Glance tap actions, while the screensaver
  /// shows: the screen-level shield lets touches through and the in-app
  /// shield (LockdownShield) passes only the ones on an At a Glance entity
  /// with a tap action. Never under Blackout, which shows nothing to tap.
  final glanceThroughShield = ValueNotifier<bool>(false);

  /// Whether the last input was a navigation key and not a touch. Quick
  /// Controls draws its focus ring only while this holds, so a tablet used
  /// by touch never shows one. Flutter's own highlight mode does not do
  /// here: a volume key or a back gesture's key press turns it on, and the
  /// keys the dashboard page takes never reach it.
  final keysDriving = ValueNotifier<bool>(false);

  bool get _glanceThrough =>
      lockdownActive &&
      _screensaverUp &&
      _settings.visible(defs.lockdownAllowGlance) &&
      _settings.get(defs.lockdownAllowGlance) &&
      !_settings.get(defs.lockdownBlackout);

  bool _glanceDisposed = false;

  void _syncGlanceThrough() {
    if (_glanceDisposed) return;
    final through = _glanceThrough;
    if (glanceThroughShield.value == through) return;
    glanceThroughShield.value = through;
    unawaited(_pushPassThrough());
  }

  Future<void> _pushPassThrough() => _invoke<void>('lockShieldPassThrough', {
    'value': _pinPassThrough || glanceThroughShield.value,
  });

  bool _navCapture = false;

  /// Tell the native side whether Flutter has a surface up that navigates
  /// with the dpad/arrow keys (issue #377): the drawer, the settings
  /// route, the screensaver, a lockdown or a full-screen overlay. While
  /// false, MainActivity hands those keys to the frontmost WebView (all
  /// but left, which opens the drawer). Kept and re-pushed on each new
  /// Activity, which starts with the flag down.
  Future<void> setNavCapture(bool capture) {
    _navCapture = capture;
    return _invoke<void>('navCapture', capture);
  }

  bool _volumeKeys = false;

  /// Tell the native side whether the hardware volume keys steer the
  /// followed media player (issue #544): the kiosk screen decides from
  /// the setting, the player and what is on screen; lockdown overrides
  /// it here, since under lockdown no key does anything. Kept and
  /// re-pushed on each new Activity and on a lockdown flip.
  Future<void> setVolumeKeys(bool active) {
    _volumeKeys = active;
    return _pushVolumeKeys();
  }

  Future<void> _pushVolumeKeys() =>
      _invoke<void>('volumeKeys', _volumeKeys && !lockdownActive);

  /// The intercom's hang up button, an Android key code or 0. Kept and
  /// re-pushed on each new Activity.
  int _hangupKey = 0;

  /// Which route, if any, a device restart has here (issue #528):
  /// `{supported, route, reason}` with route `device_owner` or `shizuku`.
  /// Owner first, since it needs nothing running; a device owner keeps the
  /// entry whatever Shizuku does. Also refreshes [rebootSupported].
  Future<Map<String, Object?>> rebootSupport() async {
    var owner = false;
    try {
      owner =
          await _backgroundChannel.invokeMethod<bool>('isDeviceOwner') ?? false;
    } on PlatformException catch (_) {
      // Not owner is the safe reading of a bridge that cannot say.
    } on MissingPluginException catch (_) {
      // Tests and non-Android hosts.
    }
    Map<String, Object?> answer;
    if (owner) {
      answer = const {'supported': true, 'route': 'device_owner'};
    } else {
      final shizuku = await commands.execute('getShizukuState', const {});
      final granted =
          shizuku.ok &&
          shizuku.data is Map &&
          (shizuku.data as Map)['granted'] == true;
      answer = granted
          ? const {'supported': true, 'route': 'shizuku'}
          : const {
              'supported': false,
              'route': null,
              'reason':
                  'Restarting the device needs Kiosk Satellite provisioned '
                  'as the device owner or a granted Shizuku connection.',
            };
    }
    rebootSupported.value = answer['supported'] == true;
    return answer;
  }

  @override
  Future<void> init() async {
    commands.register(
      Command(
        name: 'launchApp',
        description:
            'Open another Android app by package name, leaving the kiosk '
            'running behind it (issue #44). Unpins first when Disable home '
            'button holds; the kiosk re-pins when it returns (issue #250). '
            'Fails when the package is not installed or has nothing '
            'launchable. Opens on the display given, else on the one picked '
            'for the app, else on the App Launcher\'s display (issue #1942). A display that is not '
            'connected leaves the app on the kiosk\'s own.',
        params: const {
          'package': 'Android package, e.g. com.android.deskclock',
          'display':
              'Optional display to open on: a key from the displays '
              'command, the name of the display. Empty is the kiosk\'s '
              'own display.',
        },
        handler: (p) async {
          final package = '${p['package'] ?? ''}'.trim();
          if (package.isEmpty) {
            return const CommandResult.fail('package required');
          }
          final display = launchDisplay(p['display'], package);
          return _openOverKiosk(
            what: display.isEmpty ? package : '$package on $display',
            package: package,
            open: () => _backgroundChannel.invokeMethod<bool>('launchApp', {
              'package': package,
              if (display.isNotEmpty) 'display': display,
            }),
            notOpened: '$package is not installed, or has no app to open',
            unavailable: 'opening apps is Android-only',
          );
        },
      ),
    );

    commands.register(
      Command(
        name: 'openUri',
        description:
            'Open a deep link or custom URI with whatever app claims it '
            '(gesture actions, issue #99). Fails when nothing on the device '
            'handles the scheme.',
        params: const {'uri': 'URI to open, e.g. myapp://path or geo:0,0'},
        handler: (p) async {
          final uri = '${p['uri'] ?? ''}'.trim();
          if (uri.isEmpty) return const CommandResult.fail('uri required');
          return _openOverKiosk(
            what: 'uri $uri',
            package: uri,
            open: () =>
                _backgroundChannel.invokeMethod<bool>('openUri', {'uri': uri}),
            notOpened: 'nothing on the device opens $uri',
            unavailable: 'opening URIs is Android-only',
          );
        },
      ),
    );

    commands.register(
      Command(
        name: 'pauseKioskForInstall',
        description:
            'Stand the kiosk protections down (unpin, drop the shields) so '
            'Android\'s install confirmation can show and be answered '
            '(issue #170). The update manager calls this right before an '
            'install that needs confirming.',
        handler: (_) async {
          log.info(name, 'standing down for an install confirmation');
          _installPause = true;
          _installPauseTimer?.cancel();
          _installPauseTimer = Timer(_installPauseLimit, () {
            if (!_installPause) return;
            log.warn(
              name,
              'the install confirmation was never answered; re-arming',
            );
            unawaited(commands.execute('resumeKioskAfterInstall', const {}));
          });
          await _apply(force: false);
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'resumeKioskAfterInstall',
        description:
            'Re-arm the kiosk protections after a declined or failed '
            'install. A successful install never needs this: the process '
            'dies with the install and the relaunch re-arms on its own.',
        handler: (_) async {
          _installPauseTimer?.cancel();
          _installPauseTimer = null;
          if (_installPause) log.info(name, 're-arming after the install');
          _installPause = false;
          await _apply();
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'openSystemSettings',
        description: 'Open the Android Settings app over the kiosk.',
        handler: (_) => _openOverKiosk(
          what: 'Android settings',
          package: 'com.android.settings',
          open: () =>
              _backgroundChannel.invokeMethod<bool>('openSystemSettings'),
          notOpened: 'could not open settings',
          unavailable: 'Android settings is Android-only',
        ),
      ),
    );

    commands.register(
      Command(
        name: 'openPortalAiService',
        description:
            "Open Meta's AI service app over the kiosk on a Meta Portal, "
            'where Enable AI logging turns on the faster person sensor '
            '(issue #2015).',
        handler: (_) => _openOverKiosk(
          what: "Meta's AI service",
          package: 'com.facebook.portal.aiservice',
          open: () =>
              _backgroundChannel.invokeMethod<bool>('openPortalAiService'),
          notOpened: "Meta's AI service is not on this device",
          unavailable: "Meta's AI service is Android-only",
        ),
      ),
    );

    commands.register(
      Command(
        name: 'exitApp',
        description: 'Close Kiosk Satellite',
        handler: (_) async {
          log.info(name, 'exiting application');
          // Pinned tasks refuse to be backgrounded; unpin before leaving.
          await _apply(force: false);
          // A true quit: the native side stops the foreground service (so
          // START_STICKY will not revive us), clears the task, and ends the
          // process. SystemNavigator.pop only finished the Activity and left
          // the service keeping the app alive in the background.
          try {
            await _backgroundChannel.invokeMethod<void>('exit');
          } on PlatformException catch (e) {
            log.warn(name, 'native exit failed, falling back: $e');
            await SystemNavigator.pop();
          } on MissingPluginException catch (e) {
            log.warn(name, 'native exit unavailable, falling back: $e');
            await SystemNavigator.pop();
          }
          return const CommandResult.ok();
        },
      ),
    );

    // A device restart, as opposed to the app restart below (issue #528).
    // Android lets no ordinary app reboot: the device owner may through
    // the device policy, and the shell user Shizuku runs as may set the
    // power control property. Neither is assumed; the support ask decides
    // and the drawer, the remote tile and the ESPHome button all read it,
    // so a button that could only fail never shows.
    commands.register(
      Command(
        name: 'getDeviceRebootSupport',
        description:
            'Whether the whole device can be restarted from here: as device '
            'owner, or through a granted Shizuku connection. Answers '
            '{supported, route, reason}.',
        quiet: true,
        handler: (_) async => CommandResult.ok(await rebootSupport()),
      ),
    );

    commands.register(
      Command(
        name: 'rebootDevice',
        description:
            'Restart the whole device, not just the app. Device owner or '
            'Shizuku only; restartApp covers every other kiosk.',
        handler: (_) async {
          final support = await rebootSupport();
          if (support['supported'] != true) {
            return CommandResult.fail('${support['reason']}');
          }
          final route = support['route'];
          log.info(name, 'restarting device ($route)');
          if (route == 'device_owner') {
            try {
              final answer = await _backgroundChannel
                  .invokeMapMethod<String, Object?>('rebootDevice');
              if (answer?['ok'] == true) return const CommandResult.ok();
              return CommandResult.fail(
                '${answer?['error'] ?? 'Android refused the restart'}',
              );
            } on PlatformException catch (e) {
              return CommandResult.fail('restart failed: $e');
            } on MissingPluginException {
              return const CommandResult.fail('restart is Android-only');
            }
          }
          final result = await commands.execute('runShizukuAction', {
            'action': 'reboot',
          });
          return result.ok
              ? const CommandResult.ok()
              : CommandResult.fail(
                  result.error ?? 'Shizuku refused the restart',
                );
        },
      ),
    );

    commands.register(
      Command(
        name: 'restartApp',
        description:
            'Kill and relaunch the whole app. The clean-slate recovery for '
            'anything a page reload cannot fix; the same mechanism the frame '
            'watchdog uses',
        handler: (_) async {
          // The relaunch is a background activity start from a process that
          // has just died, which Android 10+ only honors with the
          // draw-over-apps grant. Refuse up front rather than killing an app
          // that cannot come back, and send the grant screen to the device -
          // the same dance as Screen off and its admin grant. Android 9 and
          // older restart fine without it.
          final device = await commands.execute('getDeviceInfo', const {});
          final sdk = (device.data is Map)
              ? ((device.data as Map)['sdkInt'] as num?)?.toInt()
              : null;
          if (sdk != null && sdk >= 29) {
            final canReturn =
                await _backgroundChannel.invokeMethod<bool>(
                  'canBringToFront',
                ) ??
                false;
            if (!canReturn) {
              unawaited(
                commands.execute('requestOsPermissions', {
                  'which': ['overlay'],
                }),
              );
              return const CommandResult.fail(
                'Restarting needs the "Display over other apps" permission '
                'or the app cannot bring itself back. The grant screen is '
                'opening on the device; allow it there and retry.',
              );
            }
          }
          log.info(name, 'restarting application');
          try {
            await _backgroundChannel.invokeMethod<void>('restartProcess', {
              'reason':
                  'restart requested (kiosk menu, remote admin or ESPHome)',
            });
          } on PlatformException catch (e) {
            return CommandResult.fail('restart failed: $e');
          } on MissingPluginException {
            return const CommandResult.fail('restart is Android-only');
          }
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'requestOsPermissions',
        description:
            'Fire the OS permission prompts on the device: microphone '
            'always; notifications, battery-optimization exemption and '
            'draw-over-apps too when full=true. The dialogs appear on the '
            'device screen; the remote wizard sends someone to tap them.',
        params: const {
          'full': 'true for the whole recommended set',
          'which':
              'explicit list of permissions to request (microphone, camera, '
              'notifications, batteryOptimizations, overlay, location, '
              'bluetoothScan, bluetoothConnect, bluetoothAdvertise, '
              'writeSettings, allFiles, usageAccess, notificationAccess, '
              'deviceAdmin); overrides full',
        },
        handler: (p) async {
          const known = <String, Permission>{
            'microphone': Permission.microphone,
            'camera': Permission.camera,
            'notifications': Permission.notification,
            'batteryOptimizations': Permission.ignoreBatteryOptimizations,
            'overlay': Permission.systemAlertWindow,
            // Only a page ever wants this, but the Device page's permission
            // list offers it like the rest, and the remote admin can only
            // ask through this command (issue #156).
            'location': Permission.locationWhenInUse,
            // The Bluetooth proxy's pair. Requested through
            // SystemPermissions.requestBluetooth below: one dialog covers
            // both on Android 12+ (they share the "Nearby devices" group);
            // below that the real gate is location (issue #240).
            'bluetoothScan': Permission.bluetoothScan,
            'bluetoothConnect': Permission.bluetoothConnect,
            'bluetoothAdvertise': Permission.bluetoothAdvertise,
          };
          final which = p['which'];
          final allAsked = which is List
              ? [for (final name in which) '$name']
              : p['full'] == true
              ? [
                  for (final k in known.keys)
                    if (k != 'location' &&
                        k != 'bluetoothScan' &&
                        k != 'bluetoothConnect' &&
                        k != 'bluetoothAdvertise')
                      k,
                  'deviceAdmin',
                ]
              : const ['microphone'];
          if (await RomChannel.hasPermissionService()) {
            await RomChannel.grantPermissions(allAsked);
          }
          final wanted = which is List
              ? [
                  for (final name in which)
                    if (known.containsKey(name)) name as String,
                ]
              // "The recommended set" deliberately excludes location (no
              // native feature uses it; pages ask for it themselves) and
              // the Bluetooth pair (the proxy is off by default): an
              // unexplained prompt during onboarding is exactly the kind
              // of thing that gets an app distrusted.
              : p['full'] == true
              ? [
                  for (final k in known.keys)
                    if (k != 'location' &&
                        k != 'bluetoothScan' &&
                        k != 'bluetoothConnect' &&
                        k != 'bluetoothAdvertise')
                      k,
                ]
              : const ['microphone'];
          final results = <String, bool>{};
          for (final name in wanted) {
            try {
              results[name] =
                  name == 'bluetoothScan' || name == 'bluetoothConnect'
                  ? await SystemPermissions.requestBluetooth()
                  : name == 'bluetoothAdvertise'
                  ? await SystemPermissions.requestBluetoothAdvertise()
                  // The grant, then the location settings screen when
                  // the system switch is what is off: the sensors need
                  // both, like scanning does.
                  : name == 'location'
                  ? await SystemPermissions.requestLocation()
                  : (await known[name]!.request()).isGranted;
            } catch (_) {
              results[name] = false;
            }
          }
          // "Modify system settings" (real brightness writes) is a settings
          // Activity like the admin screen below; both go after the runtime
          // dialogs so they cannot bury them.
          final askWriteSettings =
              which is List && which.contains('writeSettings');
          if (askWriteSettings) {
            try {
              if (await _brightnessChannel.invokeMethod<bool>('canWrite') ==
                  true) {
                results['writeSettings'] = true;
              } else {
                await _brightnessChannel.invokeMethod('requestWrite');
                // Only launched: the user grants (or not) on that screen.
                results['writeSettings'] = false;
              }
            } catch (_) {
              results['writeSettings'] = false;
            }
          }
          // "All files access" (the File Manager's shared-storage root) is
          // the same kind of settings screen as "Modify system settings" on
          // Android 11+. Before that no such screen exists and the grant is
          // the legacy storage pair, a normal runtime dialog (issue #175).
          final askAllFiles = which is List && which.contains('allFiles');
          if (askAllFiles) {
            try {
              if (await _backgroundChannel.invokeMethod<bool>(
                    'hasAllFilesAccess',
                  ) ==
                  true) {
                results['allFiles'] = true;
              } else if (await legacyStorage()) {
                results['allFiles'] =
                    (await Permission.storage.request()).isGranted;
              } else {
                await _backgroundChannel.invokeMethod('requestAllFilesAccess');
                // Only launched: the user grants (or not) on that screen.
                results['allFiles'] = false;
              }
            } catch (_) {
              results['allFiles'] = false;
            }
          }
          // "Usage access" (the Foreground app sensor naming other apps)
          // is another such settings screen, on every supported release.
          final askUsage = which is List && which.contains('usageAccess');
          if (askUsage) {
            try {
              if (await _backgroundChannel.invokeMethod<bool>(
                    'hasUsageAccess',
                  ) ==
                  true) {
                results['usageAccess'] = true;
              } else {
                await _backgroundChannel.invokeMethod('requestUsageAccess');
                // Only launched: the user grants (or not) on that screen.
                results['usageAccess'] = false;
              }
            } catch (_) {
              results['usageAccess'] = false;
            }
          }
          // "Notification access" (the Media Session player source reading
          // other apps' sessions) is one more settings screen.
          final askNotificationAccess =
              which is List && which.contains('notificationAccess');
          if (askNotificationAccess) {
            try {
              if (await _mediaSessionsChannel.invokeMethod<bool>('hasAccess') ==
                  true) {
                results['notificationAccess'] = true;
              } else {
                await _mediaSessionsChannel.invokeMethod('requestAccess');
                // Only launched: the user grants (or not) on that screen.
                results['notificationAccess'] = false;
              }
            } catch (_) {
              results['notificationAccess'] = false;
            }
          }
          // Device admin (the real "Screen off") is an Activity, not a
          // dialog, so it goes LAST: launched earlier it would bury the
          // runtime permission prompts. Activity channel first — Samsung
          // only shows the one-tap activation screen to a foreground
          // Activity — with the app-context fallback for a detached one.
          final askAdmin = which is List
              ? which.contains('deviceAdmin')
              : p['full'] == true;
          if (askAdmin) {
            if (await BackgroundListening.isScreenOffAvailable()) {
              results['deviceAdmin'] = true;
            } else {
              try {
                await _adminChannel.invokeMethod('requestScreenOffAdmin');
                results['deviceAdmin'] = true;
              } catch (_) {
                try {
                  await _backgroundChannel.invokeMethod('requestScreenOffAdmin');
                  results['deviceAdmin'] = true;
                } catch (_) {
                  results['deviceAdmin'] = false;
                }
              }
            }
          }
          if (results.values.any((v) => v)) {
            bus.publish(const RemoteStatusChanged('service'));
          }
          return CommandResult.ok(results);
        },
      ),
    );

    commands.register(
      Command(
        name: 'hasUiGuard',
        description:
            'Whether the System UI guard accessibility service is enabled '
            'in Android settings. The remote UI shows the status; enabling '
            'it can only be done on the device.',
        handler: (_) async => CommandResult.ok(await uiGuardEnabled()),
      ),
    );

    commands.register(
      Command(
        name: 'hasOverlayPermission',
        description:
            'Whether the draw-over-apps grant is held. The lockdown shield '
            'and the foreground reclaim both ride on it.',
        handler: (_) async => CommandResult.ok(
          await _invoke<bool>('hasOverlayPermission') ?? false,
        ),
      ),
    );

    commands.register(
      Command(
        name: 'openUiGuardSettings',
        description:
            'Open Android Accessibility settings on the device, where the '
            'System UI guard is enabled.',
        handler: (_) async {
          await openUiGuardSettings();
          return const CommandResult.ok();
        },
      ),
    );

    bus.on<AppLaunched>().listen((_) => _appLaunchedAt = DateTime.now());

    // The drawer reads rebootSupported synchronously, so the answer is
    // kept warm: once the managers are up (Shizuku registers its commands
    // after this one) and again on every Shizuku state report, which is
    // how a grant made from the Device page reaches the drawer.
    bus.on<ShizukuStateChanged>().listen((_) => unawaited(rebootSupport()));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(rebootSupport()),
    );

    // The reclaim stands down while the panel is dark (issue #291); a
    // screen coming back on with the app still paused is where the watch
    // picks back up, and is the only signal of it: a kiosk that lost the
    // foreground while the screen was off gets no lifecycle event when
    // the panel relights.
    bus.on<ScreenStateChanged>().listen((e) {
      _screenOn = e.on;
      if (!e.on) return;
      if (Lifecycle.onScreen) return;
      _armReclaim();
    });

    _facesSubscription = bus.on<FaceInViewChanged>().listen((e) {
      _facesInView = {
        for (final p in e.people) p.id: p.name,
        if (e.id != null) e.id!: e.name,
      };
      _followFaces();
    });
    _screensaverSubscription = bus.on<ScreensaverStateChanged>().listen((e) {
      _screensaverUp = e.active;
      _syncGlanceThrough();
    });
    _settingsSubscription = bus.on<SettingChanged>().listen((event) {
      if (event.key == defs.lockdownEnabled.key ||
          event.key == defs.lockdownAllowScreensaver.key ||
          event.key == defs.lockdownAllowGlance.key ||
          event.key == defs.lockdownBlackout.key) {
        _syncGlanceThrough();
      }
      if (event.key == defs.lockdownEnabled.key ||
          event.key.startsWith('lockdown.face_') ||
          event.key.startsWith('vision_match.') ||
          event.key == defs.groundControlEnabled.key ||
          event.key == defs.usersDirectory.key ||
          event.key == defs.usersRoles.key ||
          event.key == defs.usersAllowedProfiles.key) {
        _followFaces();
      }
      if (Platform.isAndroid &&
          (event.key == defs.usersDirectory.key ||
              event.key == defs.usersRoles.key)) {
        unawaited(_apply());
      }
      if (event.key == defs.uiLanguage.key && pushFlags) {
        unawaited(_invoke<void>('lockShieldText', {'text': _lockShieldText}));
      }
      // A lock that ends any other way takes its menu timer with it.
      if (event.key == defs.lockdownEnabled.key && event.value != true) {
        _autoUnlockTimer?.cancel();
        _autoUnlockTimer = null;
      }
    });
    bus.on<ActiveUserChanged>().listen((_) {
      if (Platform.isAndroid) {
        unawaited(_apply());
      }
    });
    if (!Platform.isAndroid) return;

    WidgetsBinding.instance.addObserver(this);

    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'ready':
          // A fresh Activity starts unarmed; re-push the flags.
          await _apply();
          if (_navCapture) await _invoke<void>('navCapture', true);
          if (_volumeKeys) await _pushVolumeKeys();
          if (_hangupKey != 0) await _invoke<void>('hangupKey', _hangupKey);
        case 'exitGesture':
          log.info(name, 'exit gesture detected');
          bus.publish(const KioskExitGesture());
        case 'gesture':
          final id = '${call.arguments}';
          log.info(name, 'gesture detected: $id');
          bus.publish(GestureDetected(id: id));
        case 'backPressed':
          bus.publish(const KioskBackPressed());
        // The home-launcher relays (issue #219): the role dialog's
        // outcome, and a HOME press on the already-front kiosk. Forwarded
        // as bus events; the home launcher manager and the kiosk screen
        // own what happens next.
        case 'homeRoleResult':
          bus.publish(HomeRoleChanged(held: call.arguments == true));
        case 'homePressed':
          onHomePressed();
        case 'volumeKey':
          bus.publish(VolumeKeyPressed(direction: '${call.arguments}'));
        case 'hangupKey':
          log.info(name, 'hang up button pressed');
          bus.publish(const IntercomHangupRequested(button: true));
        // A dpad press MainActivity handed to the dashboard: activity,
        // like the keys and touches Flutter sees itself.
        case 'pageKey':
          keysDriving.value = true;
          bus.publish(const ActivityDetected(source: 'key'));
        case 'userInput':
          bus.publish(const UserInputObserved());
      }
      return null;
    });

    bus.on<IntercomHangupKeyArmed>().listen((e) async {
      if (e.keyCode == _hangupKey) return;
      _hangupKey = e.keyCode;
      await _invoke<void>('hangupKey', _hangupKey);
    });

    bus.on<SettingChanged>().listen((e) async {
      if (!e.key.startsWith('kiosk.') &&
          !e.key.startsWith('gestures.') &&
          !e.key.startsWith('lockdown.') &&
          !e.key.startsWith('home.') &&
          e.key != defs.browserCutoutMode.key &&
          e.key != defs.screenOrientation.key &&
          e.key != defs.screenHideStatusBar.key &&
          e.key != defs.screenHideNavigationBar.key &&
          e.key != defs.screenShowOnLockScreen.key) {
        return;
      }
      // Lockdown flips on: reclaim the foreground first, so an app opened
      // via the launcher or launchApp cannot sit above the shield.
      if (e.key == defs.lockdownEnabled.key && e.value == true) {
        unawaited(commands.execute('bringToFront', const {}));
      }
      // The volume key routing follows the lockdown flag.
      if (e.key == defs.lockdownEnabled.key && _volumeKeys) {
        await _pushVolumeKeys();
      }
      // Enabling the shield needs the draw-over-apps grant; fire the system
      // settings page the first time so the person is standing in front of
      // the right screen.
      if ((e.key == defs.kioskDisableStatusBar.key ||
              e.key == defs.kioskStartOnBoot.key) &&
          e.value == true) {
        final has = await _invoke<bool>('hasOverlayPermission') ?? false;
        if (!has) await _invoke<void>('requestOverlayPermission');
      }
      await _apply();
    });

    await _apply();
  }

  /// The one way anything is raised over the kiosk on purpose: another
  /// app, a deep link, the Android Settings app. Every such launch takes
  /// the same two steps or the guards undo it. A pinned task cannot be
  /// switched away from, so the launch used to "succeed" while Android
  /// showed its unpin toast instead of the app (issue #250): unpin first,
  /// and the resume re-pin in didChangeAppLifecycleState arms the pin
  /// again on the way back. And the pause the launch causes looks like an
  /// escape to the Disable home reclaim, which pulled Android Settings
  /// back under the kiosk a second after a gesture opened it (issue #417):
  /// [AppLaunched] marks the pause sanctioned, hands the launcher's
  /// auto-return the way back and has the foreground app sensor re-read.
  /// [open] reports whether anything came up; [what] names it in the log
  /// and, unless [package] says otherwise, on the event.
  /// The display [package] opens on: the one a command names, else the
  /// one picked for the app, else the App Launcher's, the last two while
  /// the launcher is on. Empty is the kiosk's own.
  @visibleForTesting
  String launchDisplay(Object? asked, String package) {
    if (asked != null) return '$asked'.trim();
    if (!_settings.get(defs.launcherEnabled)) return '';
    final own = decodeLauncherAppDisplays(
      _settings.get(defs.launcherAppDisplays),
    )[package];
    return own ?? _settings.get(defs.launcherDisplay);
  }

  Future<CommandResult> _openOverKiosk({
    required String what,
    String? package,
    required Future<bool?> Function() open,
    required String notOpened,
    required String unavailable,
  }) async {
    final wasPinned = await _invoke<bool>('unpin') ?? false;
    try {
      if (await open() != true) {
        // Nothing came up, so no pause and no resume re-pin: put the pin
        // back now rather than leave the kiosk unprotected.
        if (wasPinned) await _apply();
        return CommandResult.fail(notOpened);
      }
      log.info(name, 'opened $what');
      // Stamped here as well as off the bus: the pause can land before
      // the bus delivers, and a late stamp is a reclaim that fires.
      _appLaunchedAt = DateTime.now();
      bus.publish(AppLaunched(package: package ?? what));
      return const CommandResult.ok();
    } on PlatformException catch (e) {
      if (wasPinned) await _apply();
      return CommandResult.fail('could not open $what: $e');
    } on MissingPluginException {
      return CommandResult.fail(unavailable);
    }
  }

  /// The unpinned half of lockdown's home protection: if the app loses the
  /// foreground while the mode holds (a transient-bar Home or Recents, an
  /// app another automation raised), pull it straight back. Same
  /// bringToFront the launcher's auto-return rides on, so it needs the
  /// same draw-over-apps grant, and it keeps retrying until it lands or
  /// the mode ends.
  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final returned = _returned.returned(state);
    if (state == AppLifecycleState.paused) {
      _armReclaim();
    } else if (returned) {
      _reclaimTimer?.cancel();
      _reclaimTimer = null;
      _repinOnResume();
    }
  }

  /// The pinned half of the same protection (issue #250): the pin stands
  /// down for a sanctioned launch, and a manual unpin used to defeat
  /// Disable home button until the setting was toggled. Every return to
  /// the foreground re-checks; setPinned no-ops while the pin holds, so an
  /// ordinary resume costs one channel call. menuBusy resumes are the
  /// owner coming back from a grant screen they opened themselves, not a
  /// moment to pop a pinning consent dialog over.
  void _repinOnResume() {
    if (_installPause || menuBusy) return;
    if (!lockdownActive && !_kioskHomeGuard) return;
    final last = _repinAt;
    if (last != null && DateTime.now().difference(last) < _repinCooldown) {
      return;
    }
    _repinAt = DateTime.now();
    unawaited(_apply());
  }

  /// Arm the reclaim if the protections want it: from a pause, and from a
  /// screen-on that finds the app still paused.
  void _armReclaim() {
    // The pause that follows pauseKioskForInstall is Android's install
    // confirmation coming up, the one screen the reclaim must leave
    // alone, under lockdown included (issue #170).
    if (_installPause) return;
    if (!lockdownActive) {
      final launched = _appLaunchedAt;
      final sanctioned =
          launched != null &&
          DateTime.now().difference(launched) <= _launchGrace;
      if (!_kioskHomeGuard || sanctioned || menuBusy) return;
    }
    _reclaimTimer?.cancel();
    _reclaimTimer = Timer(const Duration(seconds: 1), _reclaimForeground);
  }

  Future<void> _reclaimForeground() async {
    // Armed before the install pause began (the timer rechecks): stand
    // down rather than cover the install confirmation.
    if (_installPause) return;
    if (Lifecycle.onScreen) return;
    if (!lockdownActive) {
      if (!_kioskHomeGuard || menuBusy) return;
      // Pinned means Home is already dead system-wide: whatever paused
      // the app, it was not an escape this guard needs to answer.
      if (await _invoke<bool>('isPinned') ?? false) return;
    }
    // A dark panel pauses the Activity exactly like an escape does, but
    // bringToFront begins by waking the screen, so reclaiming here relights
    // a display that was deliberately turned off (issue #291). Screen off
    // is not an escape: stand down and let the screen-on listener re-arm
    // the watch, so an app raised over the dark kiosk is still answered
    // once the panel is lit.
    if ((await commands.execute('isScreenOn', const {})).data == false) {
      return;
    }
    log.info(name, 'reclaiming the foreground');
    final result = await commands.execute('bringToFront', const {});
    if (result.data == false) {
      log.warn(name, 'foreground reclaim needs the draw-over-apps grant');
    }
    _reclaimTimer = Timer(const Duration(seconds: 5), _reclaimForeground);
  }

  /// A HOME intent landed on the already-front kiosk (the kiosk holds the
  /// HOME role, issue #219). Published as [HomeKeyPressed] so the kiosk
  /// screen closes what is open and returns to the dashboard, unless the
  /// screen is off: nobody presses Home on a dark panel (the press that
  /// wakes a device is consumed by the wake), so a HOME intent then is the
  /// system's, not a person's. A Meta Portal starts its stock dream on
  /// every sleep and that dream launches HOME, which with the kiosk as the
  /// home app arrived here a second after the kiosk's own screenOff; the
  /// screensaver dismissal it triggered lit the panel again, so an
  /// explicit screen off never held (issue #553). That HOME is now dropped
  /// natively by its extra (HomeRole.isHomePress), since after a power
  /// button press its SCREEN_OFF arrives here seconds after it.
  void onHomePressed() {
    if (!_screenOn) {
      log.info(name, 'HOME while the screen is off: ignored');
      return;
    }
    bus.publish(const HomeKeyPressed());
  }

  @override
  Future<void> dispose() async {
    _faceRelockTimer?.cancel();
    await _facesSubscription?.cancel();
    await _settingsSubscription?.cancel();
    await _screensaverSubscription?.cancel();
    if (!_glanceDisposed) {
      _glanceDisposed = true;
      glanceThroughShield.dispose();
    }
    if (Platform.isAndroid) WidgetsBinding.instance.removeObserver(this);
    _reclaimTimer?.cancel();
    _reclaimTimer = null;
    _installPauseTimer?.cancel();
    _installPauseTimer = null;
    _autoUnlockTimer?.cancel();
    _autoUnlockTimer = null;
  }

  bool _stalePinAsked = false;

  /// Log, once, that the app ended a pin it found as it started. The pin
  /// belonged to a process that had closed: an update or a restart with
  /// the kiosk pinned leaves one, and unpinning with it in place restarts
  /// the Activity without end (issue #1565). Asked on the first apply an
  /// Activity answers, as the channel needs one.
  Future<void> _noteStalePin() async {
    if (_stalePinAsked) return;
    final ended = await _invoke<bool>('endedStalePin');
    if (ended == null) return;
    _stalePinAsked = true;
    if (ended) {
      log.warn(name, 'ended a pin left over from before the app restarted');
    }
  }

  /// Whether the flag bundle actually goes to the platform. Keyed off the
  /// OS in real use; headless tests flip it on so they can watch "apply"
  /// land on the mocked channel.
  @visibleForTesting
  bool pushFlags = Platform.isAndroid;

  /// Push the armed flags to the Activity. With [force] false the bundle is
  /// all-off regardless of settings (used on exit, where staying pinned
  /// would block the app from closing).
  Future<void> _apply({bool force = true}) async {
    if (!pushFlags) return;
    // While the kiosk stands down for an install confirmation, any apply
    // that races it (a settings change, a fresh Activity's ready) must not
    // re-arm over Android's install screen. resumeKioskAfterInstall clears
    // the flag before its own apply, so re-arming goes through unharmed.
    force = force && !_installPause;
    await _noteStalePin();
    // Lockdown arms the whole kiosk bundle without touching the persisted
    // kiosk settings: on exit the device returns to exactly the protections
    // the owner configured, kiosk mode on or off.
    final lockdown = force && _settings.get(defs.lockdownEnabled);
    final on = (force && _settings.get(defs.kioskEnabled)) || lockdown;
    // One gesture slot on the native side: while lockdown holds, its own
    // exit gesture is armed and the kiosk one stands down (the menu it
    // would open is unreachable under the shield anyway).
    final gesture = lockdown
        ? _settings.get(defs.lockdownExitGesture)
        : _settings.get(defs.kioskExitGesture);
    // The status-bar shield needs the draw-over-apps grant. The kiosk
    // toggle requests it interactively at enable time; lockdown is flipped
    // remotely with nobody cooperative in front of the device, so it takes
    // the shield only if the grant is already there and never fires the
    // grant screen for whoever is being locked out to approve.
    final shieldGranted =
        lockdown &&
        !_settings.get(defs.kioskDisableStatusBar) &&
        (await _invoke<bool>('hasOverlayPermission') ?? false);
    // The pin the owner asked for themselves, consent dialog and all;
    // distinct from the pin lockdown would add on top.
    final kioskHome =
        force &&
        _settings.get(defs.kioskEnabled) &&
        _settings.get(defs.kioskDisableHome);
    await _invoke<void>('apply', {
      'lockShieldText': _lockShieldText,
      // Back and the bar-blink watcher are tied to the master switch, not
      // their own toggles: a kiosk the back button can background — or one
      // where the bars linger — is not locked in any useful sense.
      'back': on,
      'bars': on,
      'volume': lockdown || (on && _settings.get(defs.kioskDisableVolume)),
      'power': lockdown || (on && _settings.get(defs.kioskDisablePower)),
      'statusBar':
          shieldGranted || (on && _settings.get(defs.kioskDisableStatusBar)),
      'home': lockdown || kioskHome,
      // Without device ownership, pinning pops a consent dialog with a
      // "No thanks" button and printed unpin instructions — every time,
      // and shown to exactly the person lockdown is meant to lock out.
      // When the pin demand comes only from lockdown, pin silently
      // (device owner) or not at all; the lifecycle watchdog reclaims
      // the foreground instead.
      'homeSilent': lockdown && !kioskHome,
      // With the home role held on a non-owner device the native side
      // skips the pin (HOME already returns to the kiosk); this setting
      // asks it to pin anyway. The role check itself is native and always
      // current, so only the preference rides the bundle (issue #219).
      'homeRolePin': _settings.get(defs.homeKeepPinning),
      'gestureTaps': !on ? 0 : gestureTapCount(gesture),
      // The System UI guard (accessibility service, owner-enabled once in
      // Android settings): shade slams shut whenever the status bar is
      // being protected, recents bounces under lockdown. Kiosk mode's own
      // recents defense stays the pin the owner consented to.
      'a11yShade':
          lockdown || (on && _settings.get(defs.kioskDisableStatusBar)),
      // Recents bounce: under lockdown always; under kiosk whenever
      // Disable home is wanted. No pinned check needed — a pinned device
      // never shows recents, so the guard only ever fires in the gap
      // where the pin is not holding.
      'a11yRecents': lockdown || kioskHome,
      // The screen-level shield (draw-over-apps): covers the whole display
      // above every app, so escaping the kiosk buys a screen that still
      // does not answer. Falls back to the in-app Flutter shield alone
      // when the overlay grant is missing (the native side checks).
      'lockShield': lockdown,
      'lockBlackout': lockdown && _settings.get(defs.lockdownBlackout),
      // Hold-the-last-tap variants (issue #120): tapping a dashboard
      // button repeatedly can reach any count, but never ends in a
      // deliberate hold.
      'gestureTapHold': gesture.endsWith('hold'),
      // Configurable gestures (issue #99): armed whenever any are
      // configured, kiosk mode or not. Disable Gestures is the kiosk-time
      // opt-out; the force=false bundle (app exit) disarms them like
      // everything else. Lockdown disarms them all: the exit gesture is
      // the only thing a locked screen listens for.
      'gestures':
          !force ||
              lockdown ||
              (users != null &&
                  users!.rolePermissionsEnforced &&
                  !users!.activeRole.permissions.gestures)
          ? const <Map<String, Object?>>[]
          : nativeGestureTriggers(
              decodeGestureMappings(_settings.get(defs.gestureMappings)),
            ),
      // Window layout, not lockdown: applied whatever the kiosk switch says,
      // including the force=false bundle on exit (the window keeps its shape).
      'cutout': _settings.get(defs.browserCutoutMode),
      'orientation': _settings.get(defs.screenOrientation),
      'hideStatusBar': hidesStatusBar(_settings),
      'hideNavigationBar': hidesNavigationBar(_settings),
      'showOnLockScreen': _settings.get(defs.screenShowOnLockScreen),
    });
  }

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      log.warn(name, '$method failed: ${e.message}');
    } on MissingPluginException {
      // No Activity yet (cold start); its "ready" call will re-apply.
    }
    return null;
  }
}
