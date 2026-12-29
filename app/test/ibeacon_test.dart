import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/battery_saver/battery_saver_manager.dart';
import 'package:kiosk_satellite/managers/btproxy/bt_proxy_manager.dart';
import 'package:kiosk_satellite/managers/service/service_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const noAdvHint =
      'Not available on this device: its Bluetooth hardware cannot broadcast '
      'beacons.';

  late List<MethodCall> btCalls;
  Map<String, Object?>? beaconSupportAnswer;
  Map<String, Object?>? beaconConfigureAnswer;

  Future<(
    EventBus,
    SettingsManager,
    BatterySaverManager,
    ServiceManager,
    BtProxyManager,
    CommandRegistry,
  )>
  boot(Map<String, Object> initial, {bool screenOn = true}) async {
    btCalls = [];
    SharedPreferences.setMockInitialValues(initial);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('kiosk_satellite/bluetooth_proxy'),
      (call) async {
        btCalls.add(call);
        if (call.method == 'ibeaconSupport') return beaconSupportAnswer;
        if (call.method == 'ibeaconConfigure') {
          return beaconConfigureAnswer ??
              {
                'enabled': (call.arguments as Map?)?['enabled'] == true,
                'advertising':
                    (call.arguments as Map?)?['enabled'] == true &&
                    (call.arguments as Map?)?['batterySaverPaused'] != true,
                'paused':
                    (call.arguments as Map?)?['batterySaverPaused'] == true,
                'unsupported': false,
                'error': null,
              };
        }
        if (call.method == 'start') return 'kiosk-satellite-ad603b';
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('kiosk_satellite/background'),
      (_) async => null,
    );

    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    final batterySaver = BatterySaverManager(
      bus,
      commands,
      log,
      settings,
      readScreenOn: () => screenOn,
      readOnScreen: () => true,
    );
    await batterySaver.init();
    final service = ServiceManager(bus, commands, log, settings);
    await service.init();
    final btProxy = BtProxyManager(bus, commands, log, settings);
    addTearDown(() async {
      await btProxy.dispose();
      await service.dispose();
      await batterySaver.dispose();
    });
    await btProxy.init();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return (bus, settings, batterySaver, service, btProxy, commands);
  }

  setUp(() {
    beaconSupportAnswer = {'supported': true, 'known': true, 'hint': null};
    beaconConfigureAnswer = null;
  });

  group('iBeacon definitions and validation', () {
    test('sits under ESPHome > iBeacon without gating on Enable ESPHome', () {
      final beaconDefs = [
        for (final d in defs.allSettings)
          if (d.subpage == 'iBeacon') d,
      ];
      expect(beaconDefs.map((d) => d.key), [
        'ibeacon.enabled',
        'ibeacon.uuid',
        'ibeacon.major',
        'ibeacon.minor',
        'ibeacon.interval',
        'ibeacon.tx_power',
        'ibeacon.measured_power',
      ]);
      expect(defs.ibeaconEnabled.dependsOn, isNull);
      for (final d in beaconDefs.skip(1)) {
        expect(d.dependsOn, 'ibeacon.enabled', reason: d.key);
      }
      expect(defs.ibeaconUuid.perDevice, isTrue);
      expect(defs.ibeaconMajor.perDevice, isTrue);
      expect(defs.ibeaconMinor.perDevice, isTrue);
      expect(defs.ibeaconMeasuredPower.perDevice, isTrue);

      final allKeys = [for (final d in defs.allSettings) d.key];
      expect(
        allKeys.indexOf(defs.ibeaconEnabled.key),
        greaterThan(allKeys.indexOf(defs.btproxyNearbySort.key)),
      );
      expect(
        allKeys.indexOf(defs.ibeaconMeasuredPower.key),
        lessThan(allKeys.indexOf(defs.locationEnabled.key)),
      );
    });

    test('normalizes and validates UUID, Major and Minor', () {
      expect(
        defs.normalizeIBeaconUuid('E2C56DB5DFFB48D2B060D0F5A71096E0'),
        'e2c56db5-dffb-48d2-b060-d0f5a71096e0',
      );
      expect(
        defs.normalizeIBeaconUuid('  E2C56DB5-DFFB-48D2-B060-D0F5A71096E0 '),
        'e2c56db5-dffb-48d2-b060-d0f5a71096e0',
      );
      expect(defs.validateIBeaconUuid(''), isNull);
      expect(defs.validateIBeaconUuid('not-a-uuid'), isNotNull);
      expect(defs.validateIBeaconUuid('12-34567890abcdef1234567890abcdef'), isNotNull);

      expect(defs.validateIBeaconId(0), isNull);
      expect(defs.validateIBeaconId(65535), isNull);
      expect(defs.validateIBeaconId('42'), isNull);
      expect(defs.validateIBeaconId(-1), isNotNull);
      expect(defs.validateIBeaconId(65536), isNotNull);
      expect(defs.validateIBeaconId(1.5), isNotNull);
      expect(defs.validateIBeaconId(''), isNotNull);
      expect(defs.validateIBeaconId(null), isNotNull);
    });
  });

  group('BtProxyManager iBeacon lifecycle', () {
    test('runs with Enable ESPHome off and generates a v4 UUID on first start', () async {
      final (_, settings, _, service, _, _) = await boot({
        'ks.esphome.enabled': false,
        'ks.ibeacon.enabled': true,
      });
      final generated = settings.get(defs.ibeaconUuid);
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(generated),
        isTrue,
        reason: 'generated UUID was $generated',
      );
      // ESPHome server never started.
      expect(btCalls.where((c) => c.method == 'start'), isEmpty);
      final configures = btCalls
          .where((c) => c.method == 'ibeaconConfigure')
          .toList();
      expect(configures.length, 1);
      final args = configures.single.arguments as Map;
      expect(args['enabled'], isTrue);
      expect(args['uuid'], generated);
      expect(args['major'], 1);
      expect(args['minor'], 1);
      expect(args['interval'], '250ms');
      expect(args['txPower'], 'medium');
      expect(args['measuredPower'], -59);
      expect(args['batterySaverPaused'], isFalse);

      // Foreground service keeps the process alive for iBeacon.
      expect(service.reasons.map((r) => r.id), contains('ibeacon'));
      expect(service.neededGrants()['bluetoothAdvertise'], isTrue);
      expect(service.neededGrants()['bluetooth'], isFalse);
    });

    test('clearing the UUID while active generates a fresh UUID', () async {
      final (_, settings, _, _, _, _) = await boot({
        'ks.ibeacon.enabled': true,
        'ks.ibeacon.uuid': 'e2c56db5-dffb-48d2-b060-d0f5a71096e0',
      });
      btCalls.clear();
      await settings.set(defs.ibeaconUuid, '');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final next = settings.get(defs.ibeaconUuid);
      expect(next, isNotEmpty);
      expect(next, isNot('e2c56db5-dffb-48d2-b060-d0f5a71096e0'));
      final configures = btCalls
          .where((c) => c.method == 'ibeaconConfigure')
          .toList();
      expect(configures.length, 1);
      expect((configures.single.arguments as Map)['uuid'], next);
    });

    test('Battery Saver Mode pauses and resumes iBeacon on screen off/on', () async {
      final (bus, _, _, service, _, _) = await boot({
        'ks.ibeacon.enabled': true,
        'ks.ibeacon.uuid': 'e2c56db5-dffb-48d2-b060-d0f5a71096e0',
        'ks.battery_saver.enabled': true,
        'ks.battery_saver.bluetooth_beacon': true,
      });
      btCalls.clear();
      bus.publish(const ScreenStateChanged(on: false));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final pausedCall = btCalls
          .where((c) => c.method == 'ibeaconConfigure')
          .last;
      expect((pausedCall.arguments as Map)['batterySaverPaused'], isTrue);
      expect(service.reasons.map((r) => r.id), isNot(contains('ibeacon')));

      bus.publish(const ScreenStateChanged(on: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final resumedCall = btCalls
          .where((c) => c.method == 'ibeaconConfigure')
          .last;
      expect((resumedCall.arguments as Map)['batterySaverPaused'], isFalse);
      expect(service.reasons.map((r) => r.id), contains('ibeacon'));
    });

    test('hardware without BLE advertiser turns the switch off, while '
        'Bluetooth temporarily off at boot leaves it on', () async {
      beaconSupportAnswer = {'supported': true, 'known': false, 'hint': null};
      final (_, settingsOffBt, _, _, proxyOffBt, _) = await boot({
        'ks.ibeacon.enabled': true,
        'ks.ibeacon.uuid': 'e2c56db5-dffb-48d2-b060-d0f5a71096e0',
      });
      expect(settingsOffBt.get(defs.ibeaconEnabled), isTrue);
      expect(proxyOffBt.ibeaconKnownUnsupported, isFalse);

      beaconSupportAnswer = {
        'supported': false,
        'known': true,
        'hint': noAdvHint,
      };
      final (_, settingsNoAdv, _, _, proxyNoAdv, commands) = await boot({
        'ks.ibeacon.enabled': true,
      });
      expect(settingsNoAdv.get(defs.ibeaconEnabled), isFalse);
      expect(proxyNoAdv.ibeaconKnownUnsupported, isTrue);
      expect(proxyNoAdv.ibeaconHint, noAdvHint);
      final res = await commands.execute('getIBeaconSupport', const {});
      expect(res.ok, isTrue);
      expect((res.data as Map)['supported'], isFalse);
      expect((res.data as Map)['hint'], noAdvHint);
    });
  });
}
