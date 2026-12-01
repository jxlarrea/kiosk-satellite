import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';

/// What the device has for a proximity sensor, from the native
/// `ProximitySensor.kt` bridge: whether there is one, its name and maker
/// (shown under the switch, because the name is what tells a hover sensor
/// from a phone's call-only "palm" sensor), and why not when there is
/// none.
///
/// Unknown counts as supported: a missing answer (no bridge, as in tests)
/// must never switch a feature off on a device that has the sensor.
class ProximitySupport {
  const ProximitySupport({
    required this.supported,
    this.name,
    this.vendor,
    this.maximumRange,
    this.resolution,
    this.driver,
    this.rawFile,
    this.hint,
  });

  static const unknown = ProximitySupport(supported: true);

  final bool supported;

  /// The sensor's name as Android reports it ("Palm Proximity Sensor
  /// version 2", "STK3310 Proximity"), null while unknown.
  final String? name;

  /// The sensor's maker, null while unknown.
  final String? vendor;

  /// The maximum range and resolution advertised by the Android driver.
  /// These are nominally centimeters but binary drivers may report flags.
  final double? maximumRange;
  final double? resolution;

  /// The Rockchip Sensortek driver bound on an NSPanel Pro ("ps_stk3a5x"),
  /// null on every other device.
  final String? driver;

  /// Where that driver publishes its raw count, when it does.
  final String? rawFile;

  /// Why [supported] is false, in a sentence fit for a settings row.
  final String? hint;

  Map<String, Object?> toJson() => {
    'supported': supported,
    if (name != null) 'name': name,
    if (vendor != null) 'vendor': vendor,
    if (maximumRange != null) 'maximumRange': maximumRange,
    if (resolution != null) 'resolution': resolution,
    if (driver != null) 'driver': driver,
    if (rawFile != null) 'rawFile': rawFile,
    if (hint != null) 'hint': hint,
  };
}

/// Proximity-sensor detection for the screensaver: Motion Detection's two
/// legs on the device's proximity sensor instead of the camera.
///
/// "Dismiss on proximity" watches the sensor while the screensaver is
/// showing and publishes [ProximityDetected] when something comes close,
/// which the screensaver consumes to wake. "Postpone screensaver on
/// proximity" extends it the way the camera's postpone leg does: the
/// sensor is also watched between screensavers, with the screen on, so
/// someone standing at the panel keeps resetting the idle timer. The
/// sensor costs nothing worth gating, so the only gates are the switches,
/// the screensaver being enabled at all for the postpone leg, and the
/// screen being on (a dark panel has no screensaver to postpone).
///
/// The native side reports near/far transitions, with the resting state
/// at registration flagged so it is never taken for an approach. A near
/// that holds (someone standing there) republishes every few seconds so
/// the postpone leg keeps holding the screensaver off.
///
/// Where the device has no sensor, [enabled] reads false and both settings
/// pages render the switch disabled with the reason. Something that turns
/// the switch on there (the remote API, a settings import) is undone in the
/// setting itself. A miss at boot is not written into the setting: a
/// dynamic sensor registered after this process started (the Lenovo Smart
/// Clock's, issue #1674) turns up when it is asked about again a little
/// later, and the switch is still as the person left it.
class ProximityManager extends Manager {
  ProximityManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    this.holdInterval = const Duration(seconds: 5),
    this.recheckDelays = const [
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 20),
      Duration(seconds: 40),
    ],
  });

  final SettingsManager _settings;

  /// How often a held near republishes. Injectable for tests only.
  final Duration holdInterval;

  /// The waits between asks after a miss at boot, for a sensor that is
  /// registered after this process started. Injectable for tests only.
  final List<Duration> recheckDelays;
  Timer? _recheck;

  static const _methods = MethodChannel('kiosk_satellite/proximity_sensor');
  static const _stream = EventChannel(
    'kiosk_satellite/proximity_sensor_stream',
  );

  @override
  String get name => 'proximity';

  /// The native answer, null until the bridge has answered; the sync
  /// getters below are for UI code and read as supported until then, so a
  /// row is never disabled on a guess.
  ProximitySupport? _support;

  bool get proximityKnownUnsupported => _support?.supported == false;

  /// The sensor's name, once known and where there is one.
  String? get sensorName => _support?.name;

  /// The sensor's maker, once known and where there is one.
  String? get sensorVendor => _support?.vendor;

  /// Why the switch is disabled, once known.
  String? get proximityHint => _support?.hint;

  /// The active schedule entry's override (issue #437): true/false wins
  /// over the switch for the entry's hours, null between sessions and for
  /// entries without one.
  bool? _schedulePolicy;

  /// The dismiss leg's gate: the switch (or the schedule's override of
  /// it), on a device with a sensor.
  bool get enabled =>
      (_schedulePolicy ?? _settings.get(defs.screensaverDismissOnProximity)) &&
      !proximityKnownUnsupported;

  /// The postpone leg's gate: rides on Dismiss on proximity (the postpone
  /// switch is an extension of it, hidden and inert without it), on a
  /// device whose screensaver can start at all.
  bool get _postponeEnabled =>
      enabled &&
      _settings.get(defs.screensaverPostponeOnProximity) &&
      _settings.get(defs.screensaverEnabled);

  StreamSubscription<Object?>? _sub;
  Timer? _hold;
  bool _screensaverActive = false;
  bool _screenOn = true;

  /// Whether the sensor should be watched right now.
  bool get _shouldRun =>
      _screensaverActive ? enabled : _postponeEnabled && _screenOn;

  @override
  Future<void> init() async {
    bus.on<ScreensaverStateChanged>().listen((e) {
      _screensaverActive = e.active;
      _sync();
    });
    bus.on<ScreenStateChanged>().listen((e) {
      _screenOn = e.on;
      _sync();
    });
    // Session start publishes the policy before the active event above,
    // and boundary crossings mid-session publish on their own; either way
    // the sensor starts or stops to match within a tick.
    bus.on<ScreensaverMotionPolicyChanged>().listen((e) {
      _schedulePolicy = e.dismissOnProximity;
      _sync();
    });
    bus.on<SettingChanged>().listen((e) {
      if (e.key != defs.screensaverDismissOnProximity.key &&
          e.key != defs.screensaverPostponeOnProximity.key &&
          e.key != defs.screensaverEnabled.key) {
        return;
      }
      // The switch turned on where there is no sensor (the settings page
      // never offers it, but the remote API and a settings import can):
      // back off, and the write lands here again as false.
      if (e.key == defs.screensaverDismissOnProximity.key &&
          proximityKnownUnsupported &&
          _settings.get(defs.screensaverDismissOnProximity)) {
        unawaited(_guardSupport());
        return;
      }
      _sync();
    });

    commands.register(
      Command(
        name: 'getProximitySupport',
        description:
            'Whether the device has a proximity sensor, its name, maker, '
            'range and resolution or why it has none',
        handler: (_) async =>
            CommandResult.ok((await proximitySupport()).toJson()),
      ),
    );
    commands.register(
      Command(
        name: 'getProximityEnabled',
        description: 'Whether proximity sensor detection is enabled',
        handler: (_) async => CommandResult.ok(enabled),
      ),
    );

    await proximitySupport();
    if (proximityKnownUnsupported) _scheduleRecheck(0);

    // Seed the panel state from reality (a device that boots with its
    // screen already off must not watch for a screensaver to postpone)
    // and let the postpone leg start if it is due. Best-effort: a failure
    // leaves the default and the next ScreenStateChanged corrects it.
    final on = await commands.execute('isScreenOn', const {});
    if (on.ok && on.data is bool) _screenOn = on.data as bool;
    _sync();
  }

  /// The native answer. A sensor is asked about once. A miss is asked
  /// again each time, since the sensor may be registered later (issue
  /// #1674), and a failed or missing ask keeps the last answer, so a bridge
  /// that was not ready gets asked again.
  Future<ProximitySupport> proximitySupport() async {
    final known = _support;
    if (known != null && known.supported) return known;
    try {
      final raw = await _methods.invokeMethod<Map<Object?, Object?>>('support');
      if (raw == null) return known ?? ProximitySupport.unknown;
      final answer = ProximitySupport(
        supported: raw['supported'] != false,
        name: raw['name'] as String?,
        vendor: raw['vendor'] as String?,
        maximumRange: (raw['maximumRange'] as num?)?.toDouble(),
        resolution: (raw['resolution'] as num?)?.toDouble(),
        driver: raw['driver'] as String?,
        rawFile: raw['rawFile'] as String?,
        hint: raw['hint'] as String?,
      );
      _support = answer;
      if (known != null && answer.supported) {
        _recheck?.cancel();
        _recheck = null;
        log.info(name, 'proximity sensor found${_describeSensor()}');
        bus.publish(const DeviceSensorAppeared('proximity'));
        _sync();
      }
      return answer;
    } catch (_) {
      return known ?? ProximitySupport.unknown;
    }
  }

  /// Asks again after a miss at boot, a few times over the first minute or
  /// so.
  void _scheduleRecheck(int attempt) {
    if (attempt >= recheckDelays.length) return;
    _recheck = Timer(recheckDelays[attempt], () async {
      _recheck = null;
      if (!proximityKnownUnsupported) return;
      await proximitySupport();
      if (proximityKnownUnsupported) _scheduleRecheck(attempt + 1);
    });
  }

  /// Keeps the switch off where there is still no sensor when something
  /// turns it on.
  Future<void> _guardSupport() async {
    final support = await proximitySupport();
    if (support.supported ||
        !_settings.get(defs.screensaverDismissOnProximity)) {
      return;
    }
    await _settings.set(defs.screensaverDismissOnProximity, false);
    final why = support.hint ?? 'Not available on this device.';
    log.warn(
      name,
      'Dismiss on proximity kept off: '
      '${why[0].toLowerCase()}${why.substring(1)}',
    );
  }

  void _sync() {
    if (!_shouldRun) {
      _stop();
      return;
    }
    _start();
  }

  void _start() {
    if (_sub != null) return;
    log.info(
      name,
      'sensor on${_describeSensor()}'
      '${_screensaverActive ? '' : ', between screensavers'}',
    );
    _sub = _stream.receiveBroadcastStream().listen(
      (raw) {
        if (raw is! Map) return;
        if (raw['diagnostic'] case final String message) {
          // Which source the session reads and what it saw, for reports.
          raw['level'] == 'warn'
              ? log.warn(name, message)
              : log.info(name, message);
          return;
        }
        final near = raw['near'] == true;
        final distance = switch ((raw['distance'], raw['resting'])) {
          (final num d, final num r) =>
            ' ($d, resting ${r.toStringAsFixed(1)})',
          (final num d, _) => ' ($d)',
          _ => '',
        };
        if (raw['initial'] == true) {
          // The resting state at registration: something already on the
          // sensor is not an approach, and a far is nothing at all.
          log.debug(name, 'resting ${near ? 'near' : 'far'}$distance');
          return;
        }
        _hold?.cancel();
        _hold = null;
        if (!near) {
          log.debug(name, 'far$distance');
          return;
        }
        log.debug(name, 'near$distance');
        bus.publish(const ProximityDetected());
        _hold = Timer.periodic(holdInterval, (_) {
          log.debug(name, 'still near');
          // Held: postpones the next screensaver, never dismisses one that
          // started with the thing already close.
          bus.publish(const ProximityDetected(held: true));
        });
      },
      onError: (Object e) {
        log.warn(name, 'sensor stream failed: $e');
        _stop();
      },
    );
  }

  /// The name, range, resolution and driver, so a log shows the sensor's
  /// shape.
  String _describeSensor() {
    final s = _support;
    if (s == null) return '';
    final parts = [
      ?s.name,
      if (s.maximumRange case final r?) 'range $r',
      if (s.resolution case final r?) 'resolution $r',
      if (s.driver case final d?) 'driver $d',
    ];
    return parts.isEmpty ? '' : ' (${parts.join(', ')})';
  }

  void _stop() {
    _hold?.cancel();
    _hold = null;
    if (_sub == null) return;
    unawaited(_sub!.cancel());
    _sub = null;
    log.info(name, 'sensor off');
  }

  @override
  Future<void> dispose() async {
    _recheck?.cancel();
    _recheck = null;
    _stop();
  }
}
