import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/permissions.dart';
import 'package:kiosk_satellite/managers/audio/noise_level_manager.dart';
import 'package:kiosk_satellite/managers/battery_saver/battery_saver_manager.dart';
import 'package:kiosk_satellite/managers/gestures/gestures_manager.dart';
import 'package:kiosk_satellite/managers/service/service_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel = MethodChannel('kiosk_satellite/background');

  late EventBus bus;
  late Logger log;
  late CommandRegistry commands;
  late SettingsManager settings;
  late BatterySaverManager batterySaver;
  late List<MethodCall> backgroundCalls;
  late int? batteryLevel;
  late bool charging;
  late bool screenOn;
  late bool onScreen;

  Future<void> setUpHarness({
    Map<String, Object> initialPrefs = const {},
    int? initialBattery = 65,
    bool initialCharging = false,
    bool initialScreenOn = true,
    bool initialOnScreen = true,
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    backgroundCalls = [];
    batteryLevel = initialBattery;
    charging = initialCharging;
    screenOn = initialScreenOn;
    onScreen = initialOnScreen;

    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async {
        backgroundCalls.add(call);
        if (call.method == 'serviceStatus') {
          return <String, Object?>{
            'running': true,
            'foreground': true,
            'types': <String>['specialUse'],
            'cpuLockHeld': false,
            'wifiLockHeld': false,
            'screenInteractive': screenOn,
          };
        }
        return null;
      },
    );
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
    });

    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    batterySaver = BatterySaverManager(
      bus,
      commands,
      log,
      settings,
      readBattery: () async => (level: batteryLevel, charging: charging),
      readScreenOn: () => screenOn,
      readOnScreen: () => onScreen,
    );
    await batterySaver.init();
    addTearDown(() async {
      await batterySaver.dispose();
    });
  }

  test('is inactive by default and marks all settings perDevice', () async {
    await setUpHarness();
    expect(batterySaver.state.enabled, isFalse);
    expect(batterySaver.state.active, isFalse);
    expect(batterySaver.state.releaseMulticastLock, isFalse);
    expect(batterySaver.state.releaseWifiLock, isFalse);
    expect(batterySaver.state.releaseCpuLock, isFalse);

    final bsDefs = defs.allSettings.where(
      (d) => d.subpage == 'Battery Saver Mode' && d.linksTo == null,
    );
    expect(bsDefs.length, 12);
    for (final def in bsDefs) {
      expect(def.perDevice, isTrue, reason: def.key);
    }
    expect(defs.batterySaverMenu.linksTo, 'ui.drawer_items');
  });

  test('pushes native lock state and responds to screen transitions', () async {
    await setUpHarness();
    backgroundCalls.clear();

    await settings.set(defs.batterySaverEnabled, true);
    await Future<void>.delayed(Duration.zero);

    expect(batterySaver.state.active, isTrue);
    expect(batterySaver.state.releaseMulticastLock, isTrue);
    expect(batterySaver.state.releaseWifiLock, isTrue);
    expect(batterySaver.state.releaseCpuLock, isTrue);
    // Screen is on and app is on screen: audio, Bluetooth, GPS and WebView stay active.
    expect(batterySaver.state.pauseBackgroundAudio, isFalse);
    expect(batterySaver.state.pauseBluetoothScan, isFalse);
    expect(batterySaver.state.pauseLocation, isFalse);
    expect(batterySaver.state.pauseWebView, isFalse);

    final lockCalls = backgroundCalls
        .where((c) => c.method == 'setBatterySaverLocks')
        .toList();
    expect(lockCalls, isNotEmpty);
    expect(lockCalls.last.arguments, {
      'multicastLock': true,
      'wifiLock': true,
      'cpuLock': true,
      'screenOn': true,
    });

    // Screen turns off: screen-off restrictions activate.
    screenOn = false;
    bus.publish(const ScreenStateChanged(on: false));
    await Future<void>.delayed(Duration.zero);

    expect(batterySaver.state.pauseBackgroundAudio, isTrue);
    expect(batterySaver.state.pauseBluetoothScan, isTrue);
    expect(batterySaver.state.pauseLocation, isTrue);
    expect(batterySaver.state.pauseWebView, isTrue);
    expect(batterySaver.state.pauseCamera, isFalse);
    expect(batterySaver.state.pauseEsphome, isFalse);

    await settings.set(defs.batterySaverCamera, true);
    await settings.set(defs.batterySaverEsphome, true);
    await Future<void>.delayed(Duration.zero);
    expect(batterySaver.state.pauseCamera, isTrue);
    expect(batterySaver.state.pauseEsphome, isTrue);

    final cmdRes = await commands.execute('getBatterySaverStatus', const {});
    expect(cmdRes.ok, isTrue);
    final data = cmdRes.data! as Map<String, Object?>;
    expect(data['active'], isTrue);
    expect((data['suppressed']! as Map)['audioLock' /* check key */], isNull);
    expect((data['suppressed']! as Map)['backgroundAudio'], isTrue);
    expect((data['suppressed']! as Map)['esphome'], isTrue);
  });

  test(
    'pauses Battery Saver Mode when plugged in at or above minimum battery level',
    () async {
      await setUpHarness(
        initialPrefs: {
          'ks.battery_saver.enabled': true,
          'ks.battery_saver.disable_when_plugged': true,
          'ks.battery_saver.plugged_min_level': 80,
        },
        initialBattery: 67,
        initialCharging: true,
        initialScreenOn: false,
      );

      // Plugged in at 67% (< 80%): Battery Saver Mode remains active.
      expect(batterySaver.state.active, isTrue);
      expect(batterySaver.state.pausedWhilePlugged, isFalse);
      expect(batterySaver.state.releaseMulticastLock, isTrue);
      expect(batterySaver.state.pauseBackgroundAudio, isTrue);

      // Battery charges to 80% while plugged in: pauses automatically.
      bus.publish(const BatteryStateUpdated(charging: true, level: 80));
      await Future<void>.delayed(Duration.zero);

      expect(batterySaver.state.enabled, isTrue);
      expect(batterySaver.state.pausedWhilePlugged, isTrue);
      expect(batterySaver.state.active, isFalse);
      expect(batterySaver.state.releaseMulticastLock, isFalse);
      expect(batterySaver.state.releaseWifiLock, isFalse);
      expect(batterySaver.state.releaseCpuLock, isFalse);
      expect(batterySaver.state.pauseBackgroundAudio, isFalse);

      // Unplugged at 80%: reactivates immediately.
      bus.publish(const BatteryStateUpdated(charging: false, level: 80));
      await Future<void>.delayed(Duration.zero);

      expect(batterySaver.state.pausedWhilePlugged, isFalse);
      expect(batterySaver.state.active, isTrue);
      expect(batterySaver.state.releaseMulticastLock, isTrue);
    },
  );

  test(
    'ServiceManager omits paused reasons and reports lock suppression',
    () async {
      await setUpHarness(
        initialPrefs: {
          'ks.voice.enabled': true,
          'ks.wake_word.enabled': true,
          'ks.wake_word.background': true,
          'ks.esphome.enabled': true,
          'ks.btproxy.enabled': true,
          'ks.esphome.entities': true,
          'ks.location.enabled': true,
          'ks.camera.enabled': true,
          'ks.battery_saver.enabled': true,
          'ks.battery_saver.camera': true,
          'ks.battery_saver.esphome': true,
        },
        initialScreenOn: false,
      );
      final service = ServiceManager(bus, commands, log, settings);
      await service.init();
      addTearDown(service.dispose);

      final reasonIds = [for (final r in service.reasons) r.id];
      expect(reasonIds, ['sessions']);

      final st = await service.status();
      expect(st['cpuLockSuppressed'], isTrue);
      expect(st['wifiLockSuppressed'], isTrue);
    },
  );

  test(
    'NoiseLevelManager and GesturesManager release mic hold in background under audioLock',
    () async {
      await setUpHarness(
        initialPrefs: {
          'ks.audio.adaptive_volume': true,
          'ks.gestures.mappings':
              '[{"id":"g1","trigger":{"type":"claps","claps":2},"action":{"type":"command","command":"stopScreensaver"}}]',
          'ks.battery_saver.enabled': true,
          'ks.battery_saver.audio_lock': true,
        },
      );

      var noiseMicSubs = 0;
      var clapMicSubs = 0;
      final noiseController = StreamController<Uint8List>.broadcast(
        onListen: () => noiseMicSubs++,
        onCancel: () => noiseMicSubs--,
      );
      final clapController = StreamController<Uint8List>.broadcast(
        onListen: () => clapMicSubs++,
        onCancel: () => clapMicSubs--,
      );
      addTearDown(() async {
        await noiseController.close();
        await clapController.close();
      });

      final noise = NoiseLevelManager(
        bus,
        commands,
        log,
        settings: settings,
        tap: () => const Stream<Uint8List>.empty(),
        micStream: () => noiseController.stream,
        micPermission: () async => PermissionOutcome.granted,
      );
      final gestures = GesturesManager(
        bus,
        commands,
        log,
        settings,
        micStream: () => clapController.stream,
        micPermission: () async => PermissionOutcome.granted,
      );
      await noise.init();
      await gestures.init();
      addTearDown(() async {
        await noise.dispose();
        await gestures.dispose();
      });
      await Future<void>.delayed(Duration.zero);

      expect(noiseMicSubs, 1);
      expect(clapMicSubs, 1);

      // Screen turns off: both release their microphone hold.
      screenOn = false;
      bus.publish(const ScreenStateChanged(on: false));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(noiseMicSubs, 0);
      expect(clapMicSubs, 0);

      // Screen wakes: both resume holding the microphone.
      screenOn = true;
      bus.publish(const ScreenStateChanged(on: true));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(noiseMicSubs, 1);
      expect(clapMicSubs, 1);
    },
  );
}
