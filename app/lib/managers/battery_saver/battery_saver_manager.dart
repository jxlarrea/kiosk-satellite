import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/lifecycle.dart';
import '../../core/manager.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'battery_saver_state.dart';

/// Coordinates Battery Saver Mode across native locks and Dart managers.
///
/// Computes a single [BatterySaverState] from the settings under
/// Settings > Device > Battery Saver Mode, the current screen and foreground
/// state and the battery's external power and charge level. Pushes the native
/// lock flags to Android so Wi-Fi, multicast and CPU locks release at once
/// and publishes [BatterySaverChanged] for the Dart managers that hold the
/// microphone, Bluetooth scanner, GPS receiver, camera, WebView and ESPHome
/// server.
class BatterySaverManager extends Manager with WidgetsBindingObserver {
  BatterySaverManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    this.readBattery,
    this.readScreenOn,
    this.readOnScreen,
  });

  final SettingsManager _settings;
  final Future<({int? level, bool charging})> Function()? readBattery;
  final bool Function()? readScreenOn;
  final bool Function()? readOnScreen;

  static const _channel = MethodChannel('kiosk_satellite/background');
  static const _nativeTimeout = Duration(seconds: 3);

  static const _watchedKeys = {
    'battery_saver.enabled',
    'battery_saver.disable_when_plugged',
    'battery_saver.plugged_min_level',
    'battery_saver.multicast_lock',
    'battery_saver.wifi_lock',
    'battery_saver.cpu_lock',
    'battery_saver.audio_lock',
    'battery_saver.bluetooth_scan',
    'battery_saver.bluetooth_beacon',
    'battery_saver.location',
    'battery_saver.webview',
    'battery_saver.camera',
    'battery_saver.esphome',
  };

  final _subs = <StreamSubscription<Object?>>[];

  bool _charging = false;
  int? _batteryLevel;
  bool _screenOn = true;
  bool _onScreen = true;
  BatterySaverState _state = BatterySaverState.inactive;

  BatterySaverState get state => _state;

  @override
  String get name => 'battery_saver';

  @override
  Future<void> init() async {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      // No binding in headless unit tests.
    }

    if (readScreenOn != null) {
      _screenOn = readScreenOn!();
    }
    _onScreen = readOnScreen != null ? readOnScreen!() : Lifecycle.onScreen;

    if (readBattery != null) {
      try {
        final reading = await readBattery!();
        _charging = reading.charging;
        _batteryLevel = reading.level;
      } catch (_) {
        // Platform unavailable.
      }
    }

    commands.register(
      Command(
        name: 'getBatterySaverStatus',
        description:
            'Current Battery Saver Mode state, including whether it is active '
            'or paused while plugged in and which locks and features are '
            'currently suppressed.',
        quiet: true,
        handler: (_) async => CommandResult.ok(_state.toJson()),
      ),
    );

    _subs.add(
      bus.on<SettingChanged>().listen((e) {
        if (_watchedKeys.contains(e.key)) unawaited(_sync());
      }),
    );
    _subs.add(
      bus.on<ScreenStateChanged>().listen((e) {
        if (_screenOn == e.on) return;
        _screenOn = e.on;
        unawaited(_sync());
      }),
    );
    _subs.add(
      bus.on<BatteryStateUpdated>().listen((e) {
        if (_charging == e.charging && _batteryLevel == e.level) return;
        _charging = e.charging;
        _batteryLevel = e.level;
        unawaited(_sync());
      }),
    );
    _subs.add(
      bus.on<PowerChanged>().listen((e) {
        if (_charging == e.charging) return;
        _charging = e.charging;
        unawaited(_sync());
      }),
    );

    await _sync(forceNative: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = readOnScreen != null
        ? readOnScreen!()
        : !Lifecycle.offScreen(state);
    if (_onScreen == next) return;
    _onScreen = next;
    unawaited(_sync());
  }

  @override
  Future<void> dispose() async {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {
      // No binding in headless unit tests.
    }
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
  }

  /// Pure computation of [BatterySaverState] from current inputs.
  BatterySaverState compute() {
    final s = _settings;
    final enabled = s.get(defs.batterySaverEnabled);
    final disableWhenPlugged = s.get(defs.batterySaverDisableWhenPlugged);
    final minLevel = s.get(defs.batterySaverPluggedMinLevel).round().clamp(
      0,
      100,
    );
    final pausedWhilePlugged =
        enabled &&
        disableWhenPlugged &&
        _charging &&
        _batteryLevel != null &&
        _batteryLevel! >= minLevel;
    return BatterySaverState(
      enabled: enabled,
      disableWhenPlugged: disableWhenPlugged,
      minPluggedLevel: minLevel,
      pausedWhilePlugged: pausedWhilePlugged,
      charging: _charging,
      batteryLevel: _batteryLevel,
      screenOn: _screenOn,
      onScreen: _onScreen,
      multicastLock: s.get(defs.batterySaverMulticastLock),
      wifiLock: s.get(defs.batterySaverWifiLock),
      cpuLock: s.get(defs.batterySaverCpuLock),
      audioLock: s.get(defs.batterySaverAudioLock),
      bluetoothScan: s.get(defs.batterySaverBluetoothScan),
      bluetoothBeacon: s.get(defs.batterySaverBluetoothBeacon),
      location: s.get(defs.batterySaverLocation),
      webview: s.get(defs.batterySaverWebview),
      camera: s.get(defs.batterySaverCamera),
      esphome: s.get(defs.batterySaverEsphome),
    );
  }

  Future<void> _sync({bool forceNative = false}) async {
    final next = compute();
    final previous = _state;
    final changed = next != previous;
    final nativeChanged =
        forceNative ||
        next.releaseMulticastLock != previous.releaseMulticastLock ||
        next.releaseWifiLock != previous.releaseWifiLock ||
        next.releaseCpuLock != previous.releaseCpuLock ||
        next.screenOn != previous.screenOn;

    _state = next;
    _settings.batterySaverState = next;

    if (nativeChanged) {
      try {
        await _channel
            .invokeMethod<void>('setBatterySaverLocks', {
              'multicastLock': next.releaseMulticastLock,
              'wifiLock': next.releaseWifiLock,
              'cpuLock': next.releaseCpuLock,
              'screenOn': next.screenOn,
            })
            .timeout(_nativeTimeout);
      } catch (_) {
        // No native bridge in tests.
      }
    }

    if (changed) {
      if (next.active != previous.active ||
          next.pausedWhilePlugged != previous.pausedWhilePlugged) {
        if (next.pausedWhilePlugged) {
          log.info(
            name,
            'paused while plugged in (${_batteryLevel ?? 0}% >= ${next.minPluggedLevel}%)',
          );
        } else if (next.active) {
          log.info(name, 'active');
        } else {
          log.info(name, 'off');
        }
      }
      bus.publish(BatterySaverChanged(next));
      bus.publish(const RemoteStatusChanged('batterySaver'));
      bus.publish(const RemoteStatusChanged('service'));
    }
  }
}
