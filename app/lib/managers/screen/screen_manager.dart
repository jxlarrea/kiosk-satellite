import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart'
    show
        PointerCancelEvent,
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        PointerUpEvent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/headless.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../wake_word/background_listening.dart';
import 'adaptive_brightness.dart';
import 'brightness_levels.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';

/// Brightness, keep-awake, and screen power.
///
/// "Screen on/off" is real display power, never a brightness trick: on is a
/// wake-lock poke (no permission needed), off is device-admin lockNow — an
/// active admin is the only way Android lets an app power the panel off, so
/// without the grant the off button reports why instead of faking it. The
/// black screensaver keeps its own brightness-zero overlay (it must keep the
/// app alive for motion and wake word), independent of these commands.
///
/// Brightness has two layers. The ceiling is the level in a bright room:
/// the Maximum brightness setting for the dashboard, the screensaver's own
/// slider while it shows. Adaptive brightness (issue #343) multiplies it by
/// a factor the room's light sets before it reaches the panel, so a
/// screensaver at 20% is 20% by day and a few percent at night with no
/// setting moving. The screensaver deals in ceilings (`ceiling: true` on
/// the commands), since the number it saves must survive the room changing
/// under it. Everything else (Home Assistant's Screen light, the remote
/// admin's slider, the JS API) is a knob on the setting that governs the
/// level: Default brightness with adaptive brightness off, Maximum
/// brightness with it on. A write stores the setting and the panel follows
/// (after the screensaver, while one shows); a read is that setting's
/// level, so a write reads back as written rather than as the room dimmed
/// it. The panel itself is readable with `panel: true`, for the Panel
/// brightness diagnostic sensor.
class ScreenManager extends Manager with WidgetsBindingObserver {
  ScreenManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    this._wakeSettle = const Duration(milliseconds: 700),
    this._activitySettle = const Duration(milliseconds: 1500),
    this._adaptiveWriteGap = const Duration(seconds: 2),
    this._adaptiveDelayUnit = const Duration(seconds: 1),
    this._adaptiveInteractionHold = const Duration(seconds: 4),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final SettingsManager _settings;
  final DateTime Function() _now;

  /// How long a wake lock, then a wake Activity, get to light the panel
  /// before [_confirmWake] looks; injectable so tests need not wait.
  final Duration _wakeSettle;
  final Duration _activitySettle;

  /// The least time between an adaptive step and the panel write before
  /// it, whoever made that one. The bridge looks at every write 600ms
  /// later and treats a value it does not find as the framework reverting
  /// it (it toggles the OS auto mode and writes again), and writes landing
  /// within milliseconds of each other are what wedge the Android 14
  /// brightness synchronizer; an adaptive step can wait.
  final Duration _adaptiveWriteGap;

  /// One second of [defs.adaptiveResponseDelay], and how long after a
  /// physical touch or button press darkening stays held on the device
  /// sensor; injectable for tests.
  final Duration _adaptiveDelayUnit;
  final Duration _adaptiveInteractionHold;

  @override
  String get name => 'screen';

  bool _screenOn = true;

  bool get isScreenOn => _screenOn;

  /// Move the logical state and tell everyone, once. Both the app's own
  /// screenOn/screenOff and the system's broadcasts land here, so a change
  /// is announced exactly once no matter which of them saw it first: the
  /// broadcast that follows this app's own lockNow finds the flag already
  /// moved and stays quiet.
  void _setScreenOn(bool on, {required String source}) {
    if (_screenOn == on) return;
    _screenOn = on;
    log.debug(name, 'screen ${on ? 'on' : 'off'} ($source)');
    bus.publish(ScreenStateChanged(on: on, source: source));
  }

  /// The screensaver asks the screen to stay on while its overlay is up (see
  /// [_applyWakelock]).
  bool _screensaverHold = false;

  /// The intercom's roster or call screen is up. A call takes over from the
  /// screensaver, which lets go of the screen as it stands down, so without
  /// this the OS timeout runs through the call (discussion #729: a Portal fell
  /// into Meta's home screen dream during a call nobody touched).
  bool _intercomHold = false;

  /// A sunrise or a ringing alarm holds the screen on the same way.
  bool _alarmHold = false;

  /// The panel level from before a sunrise took it, for when no other
  /// write came in meanwhile.
  double? _lastWrittenBeforeAlarm;

  /// The level an alarm's sunrise has put on the panel, or null. While
  /// set, every other write is remembered in [_heldLevel] instead of
  /// landing, and that level comes back when the alarm lets go. The face
  /// light's screen light holds the panel the same way
  /// ([_faceLightHolds]) and makes way for an alarm.
  double? _alarmLevel;
  double? _heldLevel;

  /// Whether the level in [_alarmLevel] is the face light's and not an
  /// alarm's.
  bool _faceLightHolds = false;

  @override
  Future<void> init() async {
    // No panel: nothing to keep awake, light or dim. The commands stay so
    // their callers get answers instead of missing handlers.
    if (Headless.active) {
      _screenOn = false;
      _registerCommands();
      return;
    }
    await _applyWakelock();

    // Reapplied every time the app reaches the foreground. The apply above
    // is not enough on its own: at boot this init runs on the cached engine
    // before the Activity exists, so wakelock_plus throws "wakelock requires
    // a foreground activity" and "Keep screen on" silently never takes
    // effect until the setting is toggled by hand (issue #167). The flag is
    // also a property of the Activity window, so a recreated Activity (crash
    // self-heal, config change) starts without it. Both cases end with a
    // resume, which is the retry.
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _pointerRouteAdded = true;

    // The panel's real state, however it got there. Without this the flag
    // below only ever moved when this app itself turned the screen on or
    // off, so the power button, the OS idle timeout or another app left
    // every mirror of it stale — the Screen light stuck on, the remote admin
    // disagreeing with the tablet in front of you (issue #41).
    // Through BackgroundListening, which multiplexes this channel: setting a
    // handler on it directly would replace the one carrying download and
    // volume pushes.
    BackgroundListening.onScreenStateChanged = (on) =>
        _setScreenOn(on, source: 'system');
    // Seed from reality rather than assuming on: a device whose screen is
    // already off when the app starts would otherwise report on until
    // something happened to change it.
    try {
      final interactive = await _background.invokeMethod<bool>(
        'isScreenInteractive',
      );
      if (interactive != null) _screenOn = interactive;
    } catch (_) {}

    // An explicitly set always-on preference answers the question without
    // waiting for a screen-off to observe. Unset (-1) says nothing: the ROM
    // default applies and is not readable, so that case waits for the probe.
    // Watched as well as read: it is changed in Android's settings while
    // this app runs, and nothing else would ever tell us.
    BackgroundListening.onAmbientDisplayChanged = _applyAmbientSetting;
    try {
      _applyAmbientSetting(
        await _background.invokeMethod<int>('ambientDisplaySetting') ?? -1,
      );
    } catch (_) {}

    // External brightness changes (quick settings, the OS auto mode):
    // pushed by the native observer so every mirror of the value — the
    // remote admin's slider, the ESPHome brightness state — tracks the panel
    // instead of the last value this app happened to write.
    _brightness.setMethodCallHandler((call) async {
      if (call.method == 'brightnessChanged') {
        final level = (call.arguments as num?)?.toDouble();
        // While a window override is up (no-grant fallback), a system value
        // change does not alter what the panel shows; reporting it would
        // move every mirror to a number the panel is not displaying.
        if (level != null && _overrideLevel == null) _onPanelChanged(level);
      }
      // Both of these are here to be readable in a device's own log: what
      // levels mean on this panel is invisible from outside, and it decides
      // whether a level lands where it was asked for (issue #270).
      if (call.method == 'brightnessRange') {
        _logBrightnessScale(call.arguments as Map?);
      }
      if (call.method == 'brightnessRecovered') {
        final args = (call.arguments as Map?) ?? const {};
        log.warn(
          name,
          'brightness write reverted by the system (asked '
          '${args['asked']}, reverted to ${args['reverted']}); toggled '
          'the OS auto brightness mode and wrote it again',
        );
      }
      if (call.method == 'brightnessClamped') {
        final args = (call.arguments as Map?) ?? const {};
        log.warn(
          name,
          'brightness written as ${args['asked']}, the system kept '
          '${args['kept']}',
        );
      }
      return null;
    });

    // Logged once at start, since a panel whose scale is not the usual
    // 0..255 is the difference between a brightness slider that works and
    // one that lands in the dark.
    try {
      _logBrightnessScale(
        await _brightness.invokeMethod<Map<Object?, Object?>>('range'),
      );
    } catch (_) {}

    // The light level adaptive brightness follows, the device sensor's or
    // a Home Assistant entity's, from the adaptive light manager (up
    // before this one). The factor is known before the default brightness
    // below is written, so the first write of a session already lands
    // dimmed.
    await _probeLight();
    bus.on<AdaptiveLightChanged>().listen(_onLight);
    bus.on<UserInputObserved>().listen((_) => _noteUserInput());
    bus.on<VolumeKeyPressed>().listen((_) => _noteUserInput());
    bus.on<ActivityDetected>().listen((e) {
      if (e.source == 'touch' || e.source == 'key') _noteUserInput();
    });
    bus.on<ScreensaverStateChanged>().listen((e) => _onScreensaver(e.active));
    bus.on<FullscreenViewChanged>().listen((e) async {
      if (e.view == 'alarm' && e.shown != _alarmHold) {
        _alarmHold = e.shown;
        await _applyWakelock();
      }
      if (e.view != 'intercom' || e.shown == _intercomHold) return;
      _intercomHold = e.shown;
      await _applyWakelock();
    });

    if (_adaptiveOn) {
      // A session starts at Maximum brightness dimmed for the room as it
      // is; Default brightness stands down while the switch is on.
      final lux = _lastLux;
      _factor = lux == null ? 1.0 : _curve.factor(lux);
      _logAdaptiveOn(lux);
      await _setCeiling(_maxBrightness);
    } else if (_settings.get(defs.setBrightnessOnLaunch)) {
      // The default brightness, applied at start when its gate is on. Also
      // applied live as the slider moves (or the gate turns on): brightness
      // is the kind of setting whose feedback should be the panel itself.
      await setBrightness(_settings.get(defs.defaultBrightness).toDouble());
    }

    bus.on<SettingChanged>().listen((e) async {
      if (e.key == defs.keepScreenOn.key || e.key == defs.haHoldMode.key) {
        await _applyWakelock();
      }
      // Default brightness is the level itself while adaptive brightness
      // is off, from the slider, Home Assistant's light or the remote,
      // whether or not the launch gate is on (the gate decides start-up,
      // not whether a knob turns).
      if (e.key == defs.defaultBrightness.key && !_adaptiveOn) {
        await _applyKnob();
      }
      if (e.key == defs.setBrightnessOnLaunch.key &&
          e.value == true &&
          !_adaptiveOn) {
        await _applyKnob();
      }
      if (e.key == defs.adaptiveBrightness.key) {
        await _onAdaptiveSwitch();
      } else if (e.key == defs.adaptiveMaxBrightness.key && _adaptiveOn) {
        // The factor is the curve over Maximum, so it moves too.
        _resetDarkening();
        final lux = _lastLux;
        if (lux != null) _factor = _curve.factor(lux);
        await _applyKnob();
      } else if (_curveKeys.contains(e.key) && _adaptiveOn) {
        _resetDarkening();
        final lux = _lastLux;
        if (lux != null) await _moveFactor(_curve.factor(lux), force: true);
      } else if (e.key == defs.adaptiveResponseDelay.key && _adaptiveOn) {
        _evaluateDarkening();
      }
    });

    _registerCommands();
  }

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'getBrightness',
          description: 'Current screen brightness (0..1)',
          params: const {
            'ceiling':
                'true for the bright-room level adaptive brightness dims '
                'from (the screensaver deals in these)',
            'panel':
                'true for what the panel shows right now; without either '
                'flag, the level the Screen light controls (Default '
                'brightness, or Maximum brightness with adaptive '
                'brightness on)',
          },
          handler: (p) async => CommandResult.ok(
            await getBrightness(
              ceiling: p['ceiling'] == true,
              panel: p['panel'] == true,
            ),
          ),
        ),
      )
      ..register(
        Command(
          name: 'isScreenOn',
          description: 'Whether the screen is (logically) on',
          handler: (_) async => CommandResult.ok(isScreenOn),
        ),
      )
      ..register(
        Command(
          name: 'getAmbientDisplay',
          description:
              'Whether this device leaves an ambient lock screen lit after the '
              'screen is turned off, which no app can override',
          handler: (_) async => CommandResult.ok(ambientDisplay),
        ),
      )
      ..register(
        Command(
          name: 'setBrightness',
          description: 'Set screen brightness',
          params: const {
            'level': 'Brightness 0..1',
            'ceiling':
                'true to set the bright-room level adaptive brightness dims '
                'from for this session (the screensaver does); without it '
                'the write sets Default brightness, or Maximum brightness '
                'with adaptive brightness on',
          },
          handler: (p) async {
            final level = (p['level'] as num?)?.toDouble();
            if (level == null || level < 0 || level > 1) {
              return const CommandResult.fail('level must be 0..1');
            }
            if (!await setBrightness(level, ceiling: p['ceiling'] == true)) {
              return CommandResult.fail(_lastRefusal ?? 'brightness not set');
            }
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'screenOn',
          description: 'Wake the display (works on a sleeping panel)',
          params: const {
            'path':
                "'activity' to skip the wake lock and wake through the "
                'activity route only, to tell which route works on a '
                'panel that stays dark',
          },
          handler: (p) async {
            await screenOn(activityOnly: p['path'] == 'activity');
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'screenOff',
          description:
              'Turn the display off (needs the device admin permission)',
          params: const {
            'prompt':
                'false to fail quietly without raising the device '
                'admin grant screen (unattended callers like the '
                'screensaver timer)',
          },
          handler: (p) async {
            if (await screenOff()) return const CommandResult.ok();
            if (p['prompt'] == false) {
              return const CommandResult.fail(
                'the device admin permission is not active',
              );
            }
            // Missing grant: put Android's own activation screen up on the
            // device — one tap there and the next press works. Via the
            // Activity when one is up (Samsung shows the proper dialog only
            // then); the app-context fallback covers a detached Activity.
            try {
              await _admin.invokeMethod('requestScreenOffAdmin');
            } catch (_) {
              try {
                await _background.invokeMethod('requestScreenOffAdmin');
              } catch (_) {}
            }
            return const CommandResult.fail(
              'Turning the screen off needs a one-time permission. The tablet '
              'is now showing the "device admin" grant screen. Approve it '
              'there, then try again.',
            );
          },
        ),
      )
      ..register(
        Command(
          name: 'alarmBrightness',
          description:
              "An alarm's sunrise takes the panel: a level 0..1 to show, "
              'or null to hand it back to whatever set it last.',
          params: const {'level': '0..1, or null to let go'},
          handler: (p) async {
            final level = (p['level'] as num?)?.toDouble();
            if (level == null) {
              // The face light's hold is not the alarm's to end.
              if (_faceLightHolds) return const CommandResult.ok();
              await _releasePanel();
              return const CommandResult.ok();
            }
            // An alarm takes the panel over from the face light and gives
            // back what the face light would have.
            _faceLightHolds = false;
            await _holdPanel(level);
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'faceLightBrightness',
          description:
              "The face light's screen light takes the panel: a level "
              '0..1 to show or null to hand it back to whatever set it '
              'last. Refused while an alarm holds the panel.',
          params: const {'level': '0..1 or null to let go'},
          handler: (p) async {
            final level = (p['level'] as num?)?.toDouble();
            if (level == null) {
              if (!_faceLightHolds) return const CommandResult.ok();
              _faceLightHolds = false;
              await _releasePanel();
              return const CommandResult.ok();
            }
            if (_alarmLevel != null && !_faceLightHolds) {
              return const CommandResult.fail('An alarm holds the panel.');
            }
            _faceLightHolds = true;
            await _holdPanel(level);
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'keepScreenAwake',
          description:
              'Hold the panel on regardless of the keep-awake setting. '
              'The screensaver uses this so a black overlay stays black-and-on '
              'rather than letting the OS power the display off underneath it, '
              'which would also freeze the app and drop the admin server.',
          params: const {'enabled': 'true to hold the screen on'},
          handler: (p) async {
            _screensaverHold = p['enabled'] == true;
            await _applyWakelock();
            return const CommandResult.ok();
          },
        ),
      );
  }

  /// See the observer registration in [init]: a resume means there is now a
  /// foreground Activity, which is exactly what a failed or lost wakelock
  /// apply was missing. Enable and disable both just set or clear a window
  /// flag, so reapplying on every resume is harmless when nothing changed.
  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_returned.returned(state)) return;
    unawaited(_applyWakelock());
  }

  @override
  Future<void> dispose() async {
    _adaptiveRetry?.cancel();
    _darkeningTimer?.cancel();
    if (_pointerRouteAdded) {
      WidgetsBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      _pointerRouteAdded = false;
    }
    WidgetsBinding.instance.removeObserver(this);
  }

  /// Keep the screen on when the user's setting asks for it, the
  /// screensaver or the intercom is holding it, or hold mode is pinning the
  /// current view (issue #266: a held recipe that goes dark defeats the
  /// point).
  /// `FLAG_KEEP_SCREEN_ON` (via wakelock_plus) stops
  /// the OS display timeout — the panel stays powered, brightness is ours to
  /// set (0 for black), and the app is never backgrounded into a freeze.
  Future<void> _applyWakelock() async {
    final want =
        _settings.get(defs.keepScreenOn) ||
        _screensaverHold ||
        _intercomHold ||
        _alarmHold ||
        _settings.get(defs.haHoldMode);
    try {
      want ? await WakelockPlus.enable() : await WakelockPlus.disable();
      if (_wakelockRetryPending) {
        _wakelockRetryPending = false;
        log.info(name, 'wakelock ${want ? 'enabled' : 'disabled'} on retry');
      }
    } catch (e) {
      _wakelockRetryPending = true;
      log.warn(name, 'wakelock ${want ? 'enable' : 'disable'} failed: $e');
    }
  }

  /// A failed apply waiting for its resume retry; only exists so the retry
  /// logs its success and the fix is visible in the app logs.
  bool _wakelockRetryPending = false;

  /// The level of the window override currently masking the system value,
  /// null when none is up. Set only by the no-grant fallback in
  /// [_write]; while set, IT is what the panel shows, so reads
  /// report it and system-value observer events are ignored.
  double? _overrideLevel;

  /// The barcode scanner's screen light is up (issue #1148): the window
  /// override holds full brightness on top of everything else, and
  /// [_overrideLevel] only records what comes back when it goes.
  bool _scanLight = false;

  /// Light the screen at full brightness for the barcode scanner, or put
  /// back what it covered. Only the window override, so the system
  /// setting, the brightness entity and adaptive brightness stay where
  /// they are, and writes made meanwhile land underneath it.
  Future<void> holdScanLight(bool on) async {
    if (_scanLight == on) return;
    _scanLight = on;
    try {
      if (on) {
        await ScreenBrightness().setApplicationScreenBrightness(1.0);
      } else if (_overrideLevel case final level?) {
        await ScreenBrightness().setApplicationScreenBrightness(level);
      } else {
        await ScreenBrightness().resetApplicationScreenBrightness();
      }
    } catch (e) {
      log.warn(name, 'scan light ${on ? 'on' : 'off'} failed: $e');
    }
  }

  void _logBrightnessScale(Map<Object?, Object?>? range) {
    if (range == null) return;
    log.info(name, brightnessScaleLine(range));
  }

  /// The scale in use, then the two things the device says about it: the
  /// maximum its framework constant reports and the one Android converts
  /// the setting with. A tablet whose constant says 4095 while Android
  /// converts on 255 is at full brightness from a few percent of the
  /// slider up, and these three numbers side by side are how that shows
  /// in a log (issue #1430).
  @visibleForTesting
  static String brightnessScaleLine(Map<Object?, Object?> range) {
    final reported = range['reportedMax'];
    final framework = range['frameworkMax'];
    return 'brightness scale ${range['min']}..${range['max']}'
        '${reported == null ? '' : ', reported $reported'}'
        '${framework == null ? '' : ', framework $framework'}';
  }

  // ── Adaptive brightness ────────────────────────────────────────────────

  /// The bright-room level: Maximum brightness for the dashboard, the
  /// screensaver's slider while it shows, or a panel-level write undone by
  /// the factor. Null until something sets it or the panel is read for it.
  double? _ceiling;

  /// What the ceiling is multiplied by on its way to the panel: 1 with
  /// adaptive brightness off.
  double _factor = 1.0;

  double? _lastLux;

  /// Whether [_lastLux] is this session's, or the last one's (the device
  /// manager remembers it for drivers that emit nothing at registration,
  /// the adaptive light manager for an entity still connecting).
  bool _luxLive = false;

  /// Which source [_lastLux] came from (`sensor`, `entity` or `none`).
  String _lightSource = 'none';

  /// Readings waiting out [defs.adaptiveResponseDelay] before dimming the
  /// panel, and the factor the latest one asked for. Keeping the window's
  /// samples lets the panel dim to the highest factor seen across the
  /// window: a passing shadow clears with no write, while dark-end sensor
  /// jitter still dims on schedule instead of resetting the clock forever.
  final List<({DateTime at, double factor})> _darkeningSamples = [];
  double? _desiredFactor;
  Timer? _darkeningTimer;

  /// Physical touches and button presses at the device hold darkening back
  /// on the device sensor while a hand is near the bezel.
  bool _pointerRouteAdded = false;
  final Set<int> _downPointers = {};
  DateTime? _interactionUntil;

  /// The level this manager last wrote to the panel, whichever layer asked
  /// for it. Tells the observer's echo of this app's own write from a
  /// change made elsewhere, and is what an adaptive step compares against.
  double? _lastWritten;
  DateTime? _lastWriteAt;
  Timer? _adaptiveRetry;

  /// An adaptive step smaller than this is not written: the eye does not
  /// see it, and every write is a settings round trip the framework has
  /// opinions about. The eye judges brightness by ratio, so below 20% the
  /// step shrinks with the level. At a fixed 3% the panel stopped just
  /// over 3% in the dark and never reached a Minimum brightness of 0.4%
  /// (issue #2274).
  static const _adaptiveStep = 0.03;
  static const _adaptiveStepShare = 0.15;

  static double _adaptiveStepAt(double from, double to) =>
      min(_adaptiveStep, _adaptiveStepShare * max(from, to));

  /// How far the observer's value may sit from the last write and still be
  /// that write coming back (the panel scale quantizes, and a ROM may keep
  /// a neighbor of the value asked for).
  static const _echoTolerance = 0.02;

  /// Not gated on the device's sensor (issue #911): a Home Assistant
  /// entity can stand in for it, and with no reading at all the curve
  /// holds the screen at Maximum brightness.
  bool get _adaptiveOn => _settings.get(defs.adaptiveBrightness);

  /// The screensaver is showing, and whether it has taken the panel this
  /// session (a Dim or Black mode, its own brightness, a schedule entry's
  /// level: all of them arrive as ceiling writes while it shows). A knob
  /// turned while it owns the panel is stored and lands when it ends; a
  /// screensaver that leaves brightness alone (a clock with Screensaver
  /// brightness off) is no reason to hold a slider back.
  bool _screensaverActive = false;
  bool _screensaverOwnsPanel = false;
  bool _knobPending = false;

  /// When a ceiling write last landed with no screensaver announced. The
  /// screensaver dims before it says it is showing (start applies its
  /// visuals, then publishes), so its first write reaches this manager a
  /// beat ahead of the event; a write that recent is the session taking
  /// the panel, not a stale one. Without it a knob turned under a black
  /// screensaver went straight to the panel and the restore at dismissal
  /// undid it, so the slider never seemed to work (issue #569).
  DateTime? _ceilingWrittenAt;
  static const _ownershipWindow = Duration(seconds: 3);

  /// Why the last knob write was refused (the range validation), for the
  /// command's answer.
  String? _lastRefusal;

  /// How long after the screensaver's own restore write the knob lands:
  /// two writes within milliseconds of each other are what wedge the
  /// framework's brightness synchronizer.
  static const _afterScreensaver = Duration(milliseconds: 250);

  /// The setting the Screen light and the remote slider turn right now.
  defs.SettingDef<num> get _knobDef =>
      _adaptiveOn ? defs.adaptiveMaxBrightness : defs.defaultBrightness;

  double get _knobLevel => _settings.get(_knobDef).toDouble().clamp(0.0, 1.0);

  /// The Screen light's level for a panel value: the panel itself with
  /// adaptive brightness off, Maximum brightness with it on.
  double _levelFor(double panel) => _adaptiveOn ? _maxBrightness : panel;

  /// Put the knob's setting on the panel: Maximum brightness dimmed for
  /// the room, or Default brightness as is. Under the screensaver it
  /// waits, and the mirrors still hear the new level.
  Future<void> _applyKnob() async {
    if (_screensaverActive && _screensaverOwnsPanel) {
      _knobPending = true;
      final panel = _lastWritten ?? await _readPanel() ?? _knobLevel;
      bus.publish(BrightnessChanged(level: _knobLevel, panel: panel));
      return;
    }
    await _setCeiling(_knobLevel);
  }

  Future<void> _onScreensaver(bool active) async {
    _screensaverActive = active;
    if (active) {
      final at = _ceilingWrittenAt;
      _ceilingWrittenAt = null;
      _screensaverOwnsPanel =
          at != null && _now().difference(at) < _ownershipWindow;
      return;
    }
    _screensaverOwnsPanel = false;
    // The screensaver restored the ceiling it saved when it started; a
    // knob turned meanwhile, or Maximum brightness as the dashboard's
    // level under adaptive brightness, lands now.
    final pending = _knobPending;
    _knobPending = false;
    if (!pending && !_adaptiveOn) return;
    if (!pending && _ceiling == _maxBrightness) return;
    await Future<void>.delayed(_afterScreensaver);
    if (_screensaverActive) return;
    await _applyKnob();
  }

  double get _maxBrightness =>
      _settings.get(defs.adaptiveMaxBrightness).toDouble().clamp(0.0, 1.0);

  /// The curve's settings other than Maximum brightness, which is also
  /// the knob and has its own handling.
  static final _curveKeys = {
    defs.adaptiveMinBrightness.key,
    defs.adaptiveDarkLux.key,
    defs.adaptiveBrightLux.key,
    defs.adaptivePoint2Position.key,
    defs.adaptivePoint2Level.key,
    defs.adaptivePoint3Position.key,
    defs.adaptivePoint3Level.key,
    defs.adaptiveInverted.key,
  };

  /// The four-point curve from its settings. Its factor is the level over
  /// Maximum brightness, since the same factor scales the screensaver's
  /// own level and it should reach the same share of it in the dark.
  AdaptiveCurve get _curve => AdaptiveCurve.fromSettings(
    minLevel: _settings
        .get(defs.adaptiveMinBrightness)
        .toDouble()
        .clamp(0.0, 1.0),
    maxLevel: _maxBrightness,
    darkLux: _settings.get(defs.adaptiveDarkLux).toDouble(),
    brightLux: _settings.get(defs.adaptiveBrightLux).toDouble(),
    point2Position: _settings.get(defs.adaptivePoint2Position).toDouble(),
    point2Level: _settings.get(defs.adaptivePoint2Level).toDouble(),
    point3Position: _settings.get(defs.adaptivePoint3Position).toDouble(),
    point3Level: _settings.get(defs.adaptivePoint3Level).toDouble(),
    inverted: _settings.get(defs.adaptiveInverted),
  );

  static String _formatLux(double lux) => lux == lux.roundToDouble()
      ? lux.toInt().toString()
      : lux.toStringAsFixed(1);

  void _logAdaptiveOn(double? lux) {
    log.info(
      name,
      'adaptive brightness on'
      '${lux == null ? '' : ' (${_formatLux(lux)} lx'
                '${_luxLive ? '' : ' last known'}, factor '
                '${_factor.toStringAsFixed(2)})'}',
    );
  }

  Future<void> _probeLight() async {
    try {
      final res = await commands.execute('getAdaptiveLight', const {});
      if (!res.ok || res.data is! Map) return;
      final data = res.data as Map;
      _lastLux = (data['lux'] as num?)?.toDouble();
      _luxLive = data['live'] == true;
      if (data['source'] is String) _lightSource = data['source'] as String;
    } catch (_) {}
  }

  Duration get _responseDelay {
    final seconds = _settings.get(defs.adaptiveResponseDelay).toDouble();
    if (seconds <= 0) return Duration.zero;
    return Duration(
      microseconds: (_adaptiveDelayUnit.inMicroseconds * seconds).round(),
    );
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerMoveEvent) {
      _downPointers.add(event.pointer);
      _noteUserInput();
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _downPointers.remove(event.pointer);
      _noteUserInput();
    }
  }

  void _noteUserInput() {
    _interactionUntil = _now().add(_adaptiveInteractionHold);
  }

  void _resetDarkening() {
    _darkeningTimer?.cancel();
    _darkeningTimer = null;
    _darkeningSamples.clear();
    _desiredFactor = null;
  }

  /// A new reading, or a new source. A source with nothing to report yet
  /// (an entity just picked) leaves the screen where it is until it does.
  /// The first live reading, a source switch and any brightening step apply
  /// at once; dimming waits out [_responseDelay] and any active hand
  /// interaction on the device sensor.
  void _onLight(AdaptiveLightChanged e) {
    final lux = e.lux;
    if (lux == null) return;
    final immediate =
        _lastLux == null || (!_luxLive && e.live) || e.source != _lightSource;
    _lastLux = lux;
    _luxLive = e.live;
    _lightSource = e.source;
    if (!_adaptiveOn) return;
    final next = _curve.factor(lux);
    if (immediate || next >= _factor || _responseDelay <= Duration.zero) {
      _resetDarkening();
      unawaited(_moveFactor(next));
      return;
    }
    _desiredFactor = next;
    _darkeningSamples.add((at: _now(), factor: next));
    _evaluateDarkening();
  }

  void _evaluateDarkening() {
    _darkeningTimer?.cancel();
    _darkeningTimer = null;
    final desired = _desiredFactor;
    if (!_adaptiveOn || desired == null || _darkeningSamples.isEmpty) {
      _resetDarkening();
      return;
    }
    final delay = _responseDelay;
    if (delay <= Duration.zero) {
      _resetDarkening();
      unawaited(_moveFactor(desired));
      return;
    }
    final now = _now();
    if (_lightSource == 'sensor') {
      if (_downPointers.isNotEmpty) _noteUserInput();
      final holdUntil = _interactionUntil;
      if (holdUntil != null && now.isBefore(holdUntil)) {
        _darkeningTimer = Timer(holdUntil.difference(now), _evaluateDarkening);
        return;
      }
    }
    final windowStart = now.subtract(delay);
    if (!windowStart.isBefore(_darkeningSamples.first.at)) {
      var startIdx = 0;
      while (startIdx + 1 < _darkeningSamples.length &&
          !_darkeningSamples[startIdx + 1].at.isAfter(windowStart)) {
        startIdx++;
      }
      if (startIdx > 0) _darkeningSamples.removeRange(0, startIdx);
      var highWater = _darkeningSamples.first.factor;
      for (var i = 1; i < _darkeningSamples.length; i++) {
        if (_darkeningSamples[i].factor > highWater) {
          highWater = _darkeningSamples[i].factor;
        }
      }
      if (highWater < _factor) {
        if (desired >= highWater) _resetDarkening();
        unawaited(_moveFactor(highWater));
        if (_desiredFactor == null) return;
      }
    }
    var blocker = -1;
    for (var i = _darkeningSamples.length - 1; i >= 0; i--) {
      if (_darkeningSamples[i].factor >= _factor) {
        blocker = i;
        break;
      }
    }
    final nextIdx = blocker + 1;
    if (nextIdx >= _darkeningSamples.length) {
      _resetDarkening();
      return;
    }
    final due = _darkeningSamples[nextIdx].at.add(delay);
    final wait = due.difference(now);
    _darkeningTimer = Timer(
      wait.isNegative ? Duration.zero : wait,
      _evaluateDarkening,
    );
  }

  /// Change the factor. The ceiling is read off the panel first where
  /// nothing has set one yet: the panel shows ceiling times the factor as
  /// it is now, and undoing it with the new one would find a ceiling that
  /// never was (a panel at 70% under no dimming, read after the factor
  /// dropped to 0.15, would make the ceiling 100%).
  Future<void> _moveFactor(double next, {bool force = false}) async {
    final previous = _factor;
    _factor = next;
    await _seedCeiling(previous);
    await _applyFactor(force: force);
  }

  /// The switch flipped. On: Maximum brightness, dimmed for the room as it
  /// is. Off: the factor goes, and the panel goes back to Default
  /// brightness where that is set, else stays at the ceiling undimmed.
  Future<void> _onAdaptiveSwitch() async {
    _resetDarkening();
    _adaptiveRetry?.cancel();
    _adaptiveRetry = null;
    if (_adaptiveOn) {
      final lux = _lastLux;
      _factor = lux == null ? 1.0 : _curve.factor(lux);
      _logAdaptiveOn(lux);
      await _applyKnob();
      return;
    }
    if (_factor == 1.0) return;
    _factor = 1.0;
    log.info(name, 'adaptive brightness off');
    if (_settings.get(defs.setBrightnessOnLaunch)) {
      await _applyKnob();
    } else if (!_screensaverActive) {
      final ceiling = _ceiling;
      if (ceiling != null) await _setCeiling(ceiling);
    }
  }

  /// The ceiling, read off the panel when nothing has set one yet: the
  /// current panel level undone by the current factor.
  Future<double?> _seedCeiling([double? atFactor]) async {
    final known = _ceiling;
    if (known != null) return known;
    final panel = await _readPanel();
    if (panel == null) return null;
    final factor = atFactor ?? _factor;
    final seeded = (factor > 0 ? panel / factor : panel).clamp(0.0, 1.0);
    _ceiling = seeded;
    return seeded;
  }

  /// Write ceiling times factor, unless the panel is already within a
  /// step of it. [force] writes regardless: the curve moving is a change
  /// the user is watching for.
  Future<void> _applyFactor({bool force = false}) async {
    _adaptiveRetry?.cancel();
    _adaptiveRetry = null;
    final ceiling = await _seedCeiling();
    if (ceiling == null) return;
    final target = (ceiling * _factor).clamp(0.0, 1.0);
    final last = _lastWritten;
    if (!force &&
        last != null &&
        (target - last).abs() < _adaptiveStepAt(last, target)) {
      return;
    }
    final lastAt = _lastWriteAt;
    final since = lastAt == null
        ? _adaptiveWriteGap
        : _now().difference(lastAt);
    if (since < _adaptiveWriteGap) {
      _adaptiveRetry = Timer(
        _adaptiveWriteGap - since,
        () => unawaited(_applyFactor(force: force)),
      );
      return;
    }
    if (await _write(target)) {
      final lux = _lastLux;
      log.debug(
        name,
        'adaptive brightness: ${lux == null ? '' : '${_formatLux(lux)} lx, '}'
        'factor ${_factor.toStringAsFixed(2)}, panel '
        '${brightnessPercent(target)}% of ${brightnessPercent(ceiling)}%',
      );
      // The Panel brightness sensor hears every step; the light's level
      // is the setting and does not move.
      bus.publish(BrightnessChanged(level: _levelFor(target), panel: target));
    }
  }

  /// The system value moved. This app's own write coming back through the
  /// observer is nothing new; anything else (quick settings, another app)
  /// is the panel's new truth, and under adaptive brightness the ceiling
  /// is that value undone by the factor.
  void _onPanelChanged(double level) {
    final written = _lastWritten;
    if (written != null && (level - written).abs() < _echoTolerance) {
      if (!_adaptiveOn) bus.publish(BrightnessChanged(level: level));
      return;
    }
    _lastWritten = level;
    final ceiling = _adaptiveOn && _factor > 0
        ? (level / _factor).clamp(0.0, 1.0)
        : level;
    _ceiling = ceiling;
    bus.publish(BrightnessChanged(level: _levelFor(level), panel: level));
  }

  /// The level the Screen light controls: the panel with adaptive
  /// brightness off, Maximum brightness with it on. With [ceiling], the
  /// bright-room level adaptive brightness dims from (what the screensaver
  /// saves); with [panel], what the panel shows: the window override while
  /// one is up (the no-grant fallback), else the system setting, never the
  /// plugin's stale view, which stops tracking reality the moment anything
  /// else (quick settings) moves the panel. All three are one number with
  /// adaptive brightness off.
  Future<double?> getBrightness({
    bool ceiling = false,
    bool panel = false,
  }) async {
    if (panel || !_adaptiveOn) return _readPanel();
    if (ceiling) return _seedCeiling();
    return _maxBrightness;
  }

  Future<double?> _readPanel() async {
    final override = _overrideLevel;
    if (override != null) return override;
    try {
      final level = await _brightness.invokeMethod<double>('get');
      if (level != null) return level;
    } catch (_) {
      // Not Android, or the channel is unavailable: plugin fallback below.
    }
    try {
      return await ScreenBrightness().application;
    } catch (e) {
      log.warn(name, 'getBrightness failed: $e');
      return null;
    }
  }

  /// Turn the knob, or with [ceiling] set the bright-room level for this
  /// session (the screensaver's own level, its restore point). A knob
  /// write stores Default brightness, or Maximum brightness with adaptive
  /// brightness on, and the setting's change handler puts it on the panel
  /// (after the screensaver, while one shows), so a write from Home
  /// Assistant sticks instead of lasting until the room's light next
  /// moves. Refused, with the reason in the log and the command's answer,
  /// when it would cross the other end of the adaptive range.
  Future<bool> setBrightness(double level, {bool ceiling = false}) async {
    final clamped = level.clamp(0.0, 1.0);
    if (ceiling) {
      // Only the screensaver asks for a ceiling from outside; while it
      // shows, that is it taking the panel. Before it has said so, remember
      // when: the announcement follows the write.
      if (_screensaverActive) {
        _screensaverOwnsPanel = true;
      } else {
        _ceilingWrittenAt = _now();
      }
      return _setCeiling(clamped);
    }
    {
      final def = _knobDef;
      // Trim float noise (ESPHome carries a float32: 0.6 arrives as
      // 0.6000000238) so a whole percent stores as one.
      final rounded = num.parse(clamped.toStringAsFixed(4)).toDouble();
      final message = _settings.validate(def, rounded);
      if (message != null) {
        _lastRefusal = message;
        log.warn(name, 'brightness ${brightnessPercent(rounded)}%: $message');
        // The mirrors go back to the level that stands.
        final panel = _lastWritten ?? await _readPanel() ?? _knobLevel;
        bus.publish(BrightnessChanged(level: _knobLevel, panel: panel));
        return false;
      }
      _lastRefusal = null;
      if (_settings.get(def) == rounded) {
        // Nothing to store; the panel may still have drifted from it.
        await _applyKnob();
      } else {
        await _settings.set(def, rounded);
      }
      return true;
    }
  }

  /// Set the bright-room level for this session and put it on the panel,
  /// dimmed by the factor.
  Future<bool> _setCeiling(double level) async {
    _ceiling = level;
    final panel = (level * _factor).clamp(0.0, 1.0);
    if (!await _write(panel)) return false;
    bus.publish(BrightnessChanged(level: _levelFor(panel), panel: panel));
    return true;
  }

  /// Put [level] on the panel and keep every other write from it until
  /// [_releasePanel].
  Future<void> _holdPanel(double level) async {
    if (_alarmLevel == null) {
      _lastWrittenBeforeAlarm = _lastWritten ?? await _readPanel();
    }
    _alarmLevel = level.clamp(0.0, 1.0);
    await _write(_alarmLevel!, alarm: true);
  }

  /// Hand the panel back: the last level something else asked for while it
  /// was held, else the one from before.
  Future<void> _releasePanel() async {
    if (_alarmLevel == null) return;
    _alarmLevel = null;
    final back = _heldLevel ?? _lastWrittenBeforeAlarm;
    _heldLevel = null;
    _lastWrittenBeforeAlarm = null;
    if (back != null) await _write(back);
  }

  Future<bool> _write(double level, {bool alarm = false}) async {
    if (_alarmLevel != null && !alarm) {
      // The sunrise owns the panel; this is what comes back after it.
      _heldLevel = level.clamp(0.0, 1.0);
      return true;
    }
    final clamped = level.clamp(0.0, 1.0);
    _lastWritten = clamped;
    _lastWriteAt = _now();
    // The real thing first: write the system setting, so the value every
    // other surface reads (quick settings, the ESPHome state) moves too.
    // Needs the "Modify system settings" grant; false without it.
    try {
      if (await _brightness.invokeMethod<bool>('set', {'level': clamped}) ==
          true) {
        // Drop any app-window override so the system value shows through,
        // unless the scanner's light is holding it.
        _overrideLevel = null;
        if (!_scanLight) {
          try {
            await ScreenBrightness().resetApplicationScreenBrightness();
          } catch (_) {}
        }
        return true;
      }
    } catch (_) {}
    // No grant: the window override still visibly dims the fullscreen
    // kiosk, it just cannot move the system slider with it.
    if (_scanLight) {
      _overrideLevel = clamped;
      return true;
    }
    try {
      await ScreenBrightness().setApplicationScreenBrightness(clamped);
      _overrideLevel = clamped;
      return true;
    } catch (e) {
      log.warn(name, 'setBrightness failed: $e');
      return false;
    }
  }

  /// Restore OS-controlled brightness (undoes any app override).
  Future<void> resetBrightness() async {
    if (_scanLight) {
      _overrideLevel = null;
      return;
    }
    try {
      await ScreenBrightness().resetApplicationScreenBrightness();
      _overrideLevel = null;
    } catch (e) {
      log.warn(name, 'resetBrightness failed: $e');
    }
  }

  /// App-scoped bridge (lives on the cached engine); carries the wake-lock
  /// poke that lights a sleeping panel and the device-admin lockNow that
  /// truly powers it off.
  static const _background = MethodChannel('kiosk_satellite/background');

  /// Activity-scoped (see MainActivity): the device-admin grant dialog.
  static const _admin = MethodChannel('kiosk_satellite/admin');

  /// System brightness bridge (BrightnessBridge.kt): the real panel value,
  /// its observer, and the "Modify system settings" grant.
  static const _brightness = MethodChannel('kiosk_satellite/brightness');

  /// True panel off via device-admin lockNow — never a brightness trick;
  /// the brightness slider owns brightness (issue #2). Returns false when
  /// the device admin permission is not active, in which case nothing
  /// happens at all.
  ///
  /// A panel already dark is left alone (issue #440). lockNow on a sleeping
  /// device does nothing to the panel but still re-arms the keyguard, and
  /// Android plays the lock sound for it, so every repeat clicked audibly
  /// in a dark room; a blanket lights-off automation that includes the
  /// Screen entity sends one every time it runs. The panel itself is
  /// asked, not the logical flag: that flag reads true optimistically
  /// while a wake is still being confirmed and false after a wake that
  /// never lit the panel, both cases where the panel is what counts. A
  /// skipped call still counts as done, since the ask was for a dark panel
  /// and that is what there is; false is reserved for the missing grant,
  /// which the command turns into the grant screen.
  Future<bool> screenOff() async {
    final lit = await _isInteractive();
    if (lit == false) {
      log.debug(name, 'screen already off; leaving the lock alone');
      _setScreenOn(false, source: 'app');
      return true;
    }
    var ok = false;
    try {
      ok = await _background.invokeMethod('screenOff') == true;
    } catch (_) {}
    if (ok) {
      // A wake confirmation still in flight would otherwise judge this
      // deliberate dark panel as a failed wake.
      _wakeGeneration++;
      _setScreenOn(false, source: 'app');
      unawaited(_probeAmbientDisplay());
    }
    return ok;
  }

  /// Whether this device leaves its panel lit after a screen-off.
  ///
  /// lockNow is everything an app is allowed to do, and on a device with an
  /// always-on display that is not enough: it sleeps and locks, then the ROM
  /// lights a dim clock (issue #51). Nothing distinguishes that from a real
  /// power-off except looking at the panel afterwards, which is what
  /// [_probeAmbientDisplay] does.
  bool get ambientDisplay => _settings.get(defs.screenAmbientDisplay);

  /// Take the always-on display preference as read: 1 on, 0 off, -1 unset
  /// (the ROM's own default, which is not readable and is on for some, so
  /// that case is left to [_probeAmbientDisplay]).
  void _applyAmbientSetting(int setting) {
    if (setting != 0 && setting != 1) return;
    _setAmbientDisplay(setting == 1);
  }

  Future<void> _setAmbientDisplay(bool on) async {
    if (on == ambientDisplay) return;
    await _settings.set(defs.screenAmbientDisplay, on);
    log.info(
      name,
      on
          ? 'this device keeps its panel lit after a screen off (always-on '
                'display); the Home Assistant screen entity is withdrawn'
          : 'the panel goes dark on a screen off; the Home Assistant screen '
                'entity is back',
    );
    bus.publish(AmbientDisplayChanged(on: on));
  }

  /// Display.STATE_OFF, the one value that means the panel is dark.
  static const _displayStateOff = 1;

  /// Look at the panel shortly after a screen-off and remember what we find.
  ///
  /// Twice, and seconds apart: the sleep transition takes a moment, and a
  /// panel that is going to stay lit is lit for good, so a single early
  /// reading would call every device ambient.
  Future<void> _probeAmbientDisplay() async {
    var lit = false;
    for (final delay in const [
      Duration(milliseconds: 1500),
      Duration(seconds: 5),
    ]) {
      await Future<void>.delayed(delay);
      // A wake in the meantime makes the reading meaningless: the panel is
      // on because the screen is on.
      if (_screenOn) return;
      try {
        final state = await _background.invokeMethod<int>('displayState');
        if (state == null || state == 0) return; // unknown, nothing learned
        lit = state != _displayStateOff;
      } catch (_) {
        return;
      }
      if (!lit) break;
    }
    await _setAmbientDisplay(lit);
  }

  /// Light a sleeping panel.
  ///
  /// Two routes. The wake lock first: a poke that needs no permission and
  /// is a no-op on a lit panel. It runs before the logical-state guard, and
  /// must: the power button (or screenOff above) puts the display to sleep
  /// without this manager necessarily hearing about it, so _screenOn can
  /// still read true in exactly the situation the admin's "Screen on"
  /// exists for. Then, a beat later, a look at the panel: some devices
  /// accept the lock and leave the display dark (issue #305, a Galaxy Tab
  /// S7+), and the only trace was a "screen on" log line over a black
  /// panel while every mirror of the state said lit. A panel still asleep
  /// then goes through the second route, an Activity the system lights the
  /// panel for (WakeActivity), and both outcomes are logged so a device
  /// where neither works says so.
  ///
  /// [activityOnly] skips the wake lock: the command's diagnostic, to tell
  /// on a device which of the two routes works.
  Future<void> screenOn({bool activityOnly = false}) async {
    if (Headless.active) return;
    if (!activityOnly) {
      try {
        await _background.invokeMethod('wakeScreen');
      } catch (_) {}
    }
    // Optimistic, as the ACTION_SCREEN_ON broadcast reports a wake too and
    // whichever arrives first moves the flag; the confirmation takes it
    // back if the panel turns out to have stayed dark.
    _setScreenOn(true, source: 'app');
    unawaited(_confirmWake(activityOnly: activityOnly));
  }

  /// Bumped by every wake and every screenOff, so a confirmation that a
  /// newer request has overtaken stops instead of judging a panel it did
  /// not move.
  int _wakeGeneration = 0;

  Future<void> _confirmWake({required bool activityOnly}) async {
    final generation = ++_wakeGeneration;
    if (!activityOnly) {
      await Future<void>.delayed(_wakeSettle);
      if (generation != _wakeGeneration) return;
      // Unanswerable (no bridge): nothing more to do.
      final lit = await _isInteractive();
      if (lit == null) return;
      if (lit) {
        await _dismissKeyguard(generation);
        return;
      }
      log.warn(
        name,
        'the wake lock did not light the panel; trying the activity route',
      );
    }
    String? outcome;
    try {
      outcome = await _background.invokeMethod<String>('wakeScreenViaActivity');
    } catch (_) {}
    if (outcome != 'started') {
      log.warn(
        name,
        outcome == 'no_overlay_grant'
            ? 'the activity route needs the Display over other apps '
                  'permission; the panel stays dark'
            : 'the activity route could not start; the panel stays dark',
      );
      _setScreenOn(false, source: 'probe');
      return;
    }
    await Future<void>.delayed(_activitySettle);
    if (generation != _wakeGeneration) return;
    final lit = await _isInteractive();
    if (lit == null) return;
    if (lit) {
      log.info(name, 'the activity route lit the panel');
      _setScreenOn(true, source: 'app');
      await _dismissKeyguard(generation);
    } else {
      log.warn(name, 'the panel stayed dark after both wake routes');
      _setScreenOn(false, source: 'probe');
    }
  }

  /// Clear the lock screen the screen-off left armed (issue #372).
  ///
  /// screenOff is device-admin lockNow, and lockNow arms the keyguard on
  /// any device that has one, PIN or not. A panel lit on top of it has
  /// the kiosk paused underneath, so the screensaver stands down and
  /// releases its wake hold, and the keyguard's own timeout sleeps the
  /// panel again seconds later: unattended, the screen-on never sticks.
  /// The native side launches WakeActivity, which asks the keyguard to go
  /// once it is showing over it; an unsecured keyguard goes on its own. A
  /// secured one is the person's lock and is left alone, named in the log
  /// so a dark panel that keeps coming back has an explanation.
  ///
  /// The request is then checked, because a ROM can refuse it without a
  /// word: Fire OS 8 lets only apps holding an Amazon signature permission
  /// dismiss or show over its keyguard, and drops everyone else's request
  /// with no callback. A lock screen still up after the request gets the
  /// one fix that works there named in the log, so the person is not left
  /// reading "dismissing it" over a panel that keeps going dark.
  ///
  /// A kiosk whose window has the focus has no lock screen in front of it,
  /// even when the keyguard reads as locked: another app holding the
  /// keyguard off leaves it in that state after a screen-off (issue #1847).
  /// The native side then asks from the kiosk's own Activity and launches
  /// nothing over it.
  Future<void> _dismissKeyguard(int generation) async {
    String? outcome;
    try {
      outcome = await _background.invokeMethod<String>('dismissKeyguard');
    } catch (_) {
      return;
    }
    switch (outcome) {
      case 'started':
        log.info(name, 'the panel lit on the lock screen; dismissing it');
        // The activity's own backstop is 3s; a dismissal that worked is
        // long done by then.
        await Future<void>.delayed(_activitySettle * 2);
        if (generation != _wakeGeneration) return;
        bool? locked;
        try {
          locked = await _background.invokeMethod<bool>('keyguardLocked');
        } catch (_) {
          return;
        }
        if (locked == true) {
          log.warn(
            name,
            'the lock screen refused to go: this ROM lets only its own apps '
            'dismiss it (Fire OS does), so the kiosk stays behind it. '
            'Disable the lock screen: adb shell locksettings set-disabled '
            'true, then reboot',
          );
        }
      case 'in_front':
        // Nothing is over the kiosk, so there is no verdict to wait for
        // (issue #1847).
        log.debug(
          name,
          'the lock screen reads as locked with the kiosk in front of it; '
          'asked it to go from the kiosk',
        );
      case 'secure':
        // Show over lock screen puts the kiosk on top of it instead
        // (discussion #1105).
        if (_settings.get(defs.screenShowOnLockScreen)) {
          log.info(
            name,
            'the panel lit on a secured lock screen; showing over it',
          );
        } else {
          log.warn(
            name,
            'the panel lit on a secured lock screen; the kiosk stays behind '
            'it until the device is unlocked. Turn on Show over lock screen '
            'to show it anyway',
          );
        }
      case 'no_overlay_grant':
        log.warn(
          name,
          'the panel lit on the lock screen; dismissing it needs the '
          'Display over other apps permission',
        );
      case 'failed':
        log.warn(
          name,
          'the panel lit on the lock screen and the dismiss could not start',
        );
    }
  }

  /// Whether the display is awake right now, null when the bridge cannot
  /// say (no platform, a detached engine).
  Future<bool?> _isInteractive() async {
    try {
      return await _background.invokeMethod<bool>('isScreenInteractive');
    } catch (_) {
      return null;
    }
  }
}
