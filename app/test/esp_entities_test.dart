import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/headless.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/btproxy/esp_entities.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late EspEntitySurface surface;
  late Logger log;
  late List<(String, Object?)> pushed;
  late List<(String, List<int>)> images;
  late List<(String, Map<String, Object?>)> executed;
  var cameraPresent = true;
  // Null for a device without a battery (issue #367).
  int? battery = 73;
  // Null for a battery whose HAL has no temperature sensor.
  double? batteryTemp = 31.46;
  // Null where no CPU load source is readable (issue #824).
  double? cpuUsage = 12.4;
  double? cpuClock = 1785.6;
  var cameraFacings = <String>['front', 'back'];
  var bluetooth = <String, Object?>{};
  var ips = <String, Object?>{};
  var deviceIp = '192.168.1.5';
  var dashboardsUnreachable = false;
  var catalogChanges = 0;
  var updateStatus = <String, Object?>{};
  Map<String, Object?>? storage;
  // The restart support ask (issue #528): null answers like a kiosk with
  // no owner and no Shizuku, where the command exists but says no.
  Map<String, Object?>? rebootSupport;

  setUp(() async {
    cameraPresent = true;
    rebootSupport = null;
    deviceIp = '192.168.1.5';
    updateStatus = {
      'currentVersion': '2026.8.52',
      'availableVersion': '2026.8.53',
      'availableNotes': 'Notes',
      'releaseUrl': 'https://example/r',
    };
    battery = 73;
    batteryTemp = 31.46;
    cpuUsage = 12.4;
    cpuClock = 1785.6;
    storage = {'free': 16384 * 1024 * 1024, 'total': 32768 * 1024 * 1024};
    dashboardsUnreachable = false;
    catalogChanges = 0;
    cameraFacings = ['front', 'back'];
    ips = {
      'ipv4': {
        'wlan0': ['192.168.1.5'],
      },
      'ipv6': {
        'wlan0': ['fe80::1'],
      },
    };
    bluetooth = {
      'connected': 2,
      'devices': ['Kitchen Speaker', 'Keyboard'],
      'enabled': true,
    };
    SharedPreferences.setMockInitialValues({
      'ks.camera.enabled': true,
      'ks.launcher.enabled': true,
      'ks.btproxy.enabled': true,
      'ks.btproxy.connections': true,
      'ks.motion.sensor': true,
      'ks.screensaver.brightness_level': 0.4,
      'ks.sendspin.player_active': true,
      'ks.sendspin.fullscreen': true,
      'ks.ha.url': 'https://ha.local',
      // A bare dashboard URL, the way the setup wizard writes it.
      'ks.browser.start_url': 'https://ha.local/lovelace',
    });
    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    surface = EspEntitySurface(
      bus,
      commands,
      log,
      settings,
      onCatalogChanged: () => catalogChanges++,
    );
    pushed = [];
    images = [];
    executed = [];

    void stub(String name, Object? result) => commands.register(
      Command(
        name: name,
        description: name,
        handler: (p) async {
          executed.add((name, Map<String, Object?>.from(p)));
          return CommandResult.ok(result);
        },
      ),
    );
    stub('getLightLevel', {'present': true, 'lux': 42.0});
    stub('getProximitySupport', {
      'supported': true,
      'name': 'STK3310 Proximity',
    });
    commands.register(
      Command(
        name: 'hasDeviceCamera',
        description: 'stub',
        handler: (_) async => CommandResult.ok(cameraPresent),
      ),
    );
    commands.register(
      Command(
        name: 'getCameraFacings',
        description: 'stub',
        handler: (_) async => CommandResult.ok(cameraFacings),
      ),
    );
    commands.register(
      Command(
        name: 'getStats',
        description: 'stub',
        handler: (_) async => CommandResult.ok({
          'battery': battery,
          'charging': true,
          'cpu': cpuUsage,
          'cpuClock': cpuClock,
          'temp': 41,
          'batteryTemp': batteryTemp,
        }),
      ),
    );
    commands.register(
      Command(
        name: 'getDeviceRebootSupport',
        description: 'stub',
        handler: (_) async => CommandResult.ok(
          rebootSupport ?? const {'supported': false, 'route': null},
        ),
      ),
    );
    stub('cameraGetConfig', {
      'views': [
        {
          'id': 'v1',
          'name': 'Front door',
          'cameraIds': ['c1'],
        },
        {'id': 'v2', 'name': 'Empty view', 'cameraIds': []},
      ],
    });
    commands.register(
      Command(
        name: 'haListDashboards',
        description: 'stub',
        handler: (p) async {
          executed.add(('haListDashboards', Map<String, Object?>.from(p)));
          return dashboardsUnreachable
              ? const CommandResult.fail('could not list dashboards')
              : const CommandResult.ok([
                  {'url_path': 'lovelace'},
                ]);
        },
      ),
    );
    stub('haListDashboardViews', [
      {'route': 'home'},
      {'route': 'cameras'},
    ]);
    commands.register(
      Command(
        name: 'getDeviceDetails',
        description: 'stub',
        handler: (_) async => CommandResult.ok({
          'ram': {'free': 512 * 1024 * 1024, 'total': 4096 * 1024 * 1024},
          'storage': storage,
          'androidBuild': 'TP1A.220624.014',
        }),
      ),
    );
    stub('getUptime', {'app': 4200, 'network': 100});
    commands.register(
      Command(
        name: 'getIpAddresses',
        description: 'stub',
        handler: (_) async => CommandResult.ok(ips),
      ),
    );
    stub('foregroundApp', {'package': 'me.jxl.kiosk_satellite'});
    commands.register(
      Command(
        name: 'getBluetoothConnections',
        description: 'stub',
        handler: (_) async => CommandResult.ok(bluetooth),
      ),
    );
    stub('btProxyNearby', {'count': 13});
    stub('esphomeStatus', {
      'connections': ['AA:BB:CC:DD:EE:FF'],
      'connectionSlots': 3,
    });
    stub('isScreenOn', true);
    stub('getBrightness', 0.4);
    stub('getVolume', 55);
    commands.register(
      Command(
        name: 'getUpdateStatus',
        description: 'stub',
        handler: (_) async => CommandResult.ok(updateStatus),
      ),
    );
    stub('getNextAlarm', {'at': '2026-08-19T07:00:00+00:00'});
    commands.register(
      Command(
        name: 'getDeviceInfo',
        description: 'stub',
        handler: (_) async => CommandResult.ok({
          'model': 'samsung SM-X700',
          'osVersion': 'Android 13',
          'ip': deviceIp,
          'appVersion': '2026.8.104',
        }),
      ),
    );
    stub('evalJs', '"https://ha.local/lovelace/home"');
    stub('getDashboardState', {'currentUrl': 'https://ha.local/lovelace/home'});
    stub('screenshot', base64Encode([1, 2, 3]));
    for (final name in [
      'screenOn',
      'screenOff',
      'setBrightness',
      'setVolume',
      'startScreensaver',
      'stopScreensaver',
      'postponeScreensaver',
      'nextScreensaverSlide',
      'previousScreensaverSlide',
      'reload',
      'loadStartUrl',
      'clearWebCache',
      'restartApp',
      'rebootDevice',
      'bringToFront',
      'showAppLauncher',
      'showMusicAssistant',
      'openMusicLibrary',
      'hideCameraView',
      'hideCalendar',
      'hideMusicLibrary',
      'hideAlarms',
      'closeNativePopup',
      'hideAppLauncher',
      'hideOverlayPage',
      'showCameraView',
      'haNavigate',
      'installUpdate',
      'checkUpdateNow',
      'takeCameraSnapshot',
      'dismissNotification',
    ]) {
      stub(name, null);
    }
  });

  tearDown(() => surface.detach());

  group('ESPHome set_brightness', () {
    test('advertises a percentage argument and action responses', () {
      final action = surface.buildServices().singleWhere(
        (service) => service['name'] == 'set_brightness',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], [
        {'name': 'brightness', 'type': 'float'},
      ]);
    });

    test('accepts zero, fractional percentages and full brightness', () async {
      for (final brightness in [0, 0.5, 42, 100]) {
        executed.clear();
        expect(
          await surface.handleService('set_brightness', {
            'brightness': brightness,
          }),
          isEmpty,
        );
        expect(executed.single.$1, 'setBrightness');
        expect(executed.single.$2, {'level': brightness / 100.0});
      }
    });

    test('refuses while adaptive brightness is on', () async {
      await settings.set(defs.adaptiveBrightness, true);
      final defaultLevel = settings.get(defs.defaultBrightness);
      final maximum = settings.get(defs.adaptiveMaxBrightness);
      for (final brightness in [0, 50, 100]) {
        await expectLater(
          surface.handleService('set_brightness', {'brightness': brightness}),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('Turn off adaptive brightness'),
            ),
          ),
        );
      }
      expect(executed, isEmpty);
      expect(settings.get(defs.adaptiveBrightness), isTrue);
      expect(settings.get(defs.defaultBrightness), defaultLevel);
      expect(settings.get(defs.adaptiveMaxBrightness), maximum);
      await settings.set(defs.adaptiveBrightness, false);
      await surface.handleService('set_brightness', {'brightness': 0});
      expect(executed.single.$1, 'setBrightness');
      expect(executed.single.$2, {'level': 0.0});
    });

    test('rejects missing, nonnumeric and out of range values', () async {
      for (final args in <Map<String, Object?>>[
        {},
        for (final value in [
          null,
          '0',
          false,
          -1,
          101,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ])
          {'brightness': value},
      ]) {
        await expectLater(
          surface.handleService('set_brightness', args),
          throwsA(isA<StateError>()),
        );
      }
      expect(executed, isEmpty);
    });

    test('reports command failures to the calling automation', () async {
      final failingCommands = CommandRegistry(log);
      final failingSurface = EspEntitySurface(
        bus,
        failingCommands,
        log,
        settings,
      );
      failingCommands.register(
        Command(
          name: 'setBrightness',
          description: 'refused brightness write',
          handler: (_) async => const CommandResult.fail('brightness refused'),
        ),
      );
      await expectLater(
        failingSurface.handleService('set_brightness', {'brightness': 0}),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'brightness refused',
          ),
        ),
      );
    });
  });

  group('ESPHome vs_cancel', () {
    test('is advertised only while Voice Satellite is enabled', () async {
      bool advertised() =>
          surface.buildServices().any((s) => s['name'] == 'vs_cancel');
      expect(advertised(), isFalse);
      await settings.set(defs.voiceEnabled, true);
      expect(advertised(), isTrue);
      final action = surface.buildServices().singleWhere(
        (service) => service['name'] == 'vs_cancel',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], isEmpty);
    });

    test('runs voiceCancel', () async {
      commands.register(
        Command(
          name: 'voiceCancel',
          description: 'voiceCancel',
          handler: (p) async {
            executed.add(('voiceCancel', Map<String, Object?>.from(p)));
            return const CommandResult.ok();
          },
        ),
      );
      expect(await surface.handleService('vs_cancel', const {}), isEmpty);
      expect(executed.single.$1, 'voiceCancel');
    });
  });

  test('picker groups honor categories before the entity type', () {
    expect(
      EspEntitySurface.categoryLabel({'type': 'switch', 'category': 1}),
      'Configuration',
    );
    expect(
      EspEntitySurface.categoryLabel({'type': 'sensor', 'category': 2}),
      'Diagnostics',
    );
    expect(
      EspEntitySurface.categoryLabel({'type': 'text', 'category': 1}),
      'Configuration',
    );
    for (final type in ['sensor', 'text_sensor', 'binary_sensor', 'camera']) {
      expect(EspEntitySurface.categoryLabel({'type': type}), 'Sensor');
    }
    for (final type in ['light', 'switch', 'select', 'button', 'update']) {
      expect(EspEntitySurface.categoryLabel({'type': type}), 'Control');
    }
  });

  /// The frames sent so far as "id:bytes" strings, comparable by value.
  List<String> frames() => [
    for (final (id, jpeg) in images) '$id:${jpeg.join(',')}',
  ];

  Future<void> attach() async {
    surface.attach(
      (objectId, value) async => pushed.add((objectId, value)),
      (objectId, jpeg) async => images.add((objectId, jpeg)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }

  group('ESPHome set_screensaver_brightness', () {
    test('advertises a percentage argument and action responses', () {
      final action = surface.buildServices().singleWhere(
        (service) => service['name'] == 'set_screensaver_brightness',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], [
        {'name': 'brightness', 'type': 'float'},
      ]);
    });

    test('saves zero, fractional percentages and full brightness', () async {
      final defaultLevel = settings.get(defs.defaultBrightness);
      await surface.build();
      await attach();
      executed.clear();
      for (final brightness in [0, 0.5, 42, 100]) {
        pushed.clear();
        expect(
          await surface.handleService('set_screensaver_brightness', {
            'brightness': brightness,
          }),
          isEmpty,
        );
        await pumpEventQueue();
        expect(settings.get(defs.screensaverBrightnessLevel), brightness / 100);
        expect(
          pushed,
          contains(('screensaver_brightness_level', brightness.round())),
        );
      }
      expect(settings.get(defs.defaultBrightness), defaultLevel);
      expect(settings.get(defs.screensaverBrightnessEnabled), isFalse);
      expect(executed, isEmpty);
    });

    test('refuses while adaptive brightness is on', () async {
      await settings.set(defs.adaptiveBrightness, true);
      for (final brightness in [0, 50, 100]) {
        await expectLater(
          surface.handleService('set_screensaver_brightness', {
            'brightness': brightness,
          }),
          throwsA(isA<StateError>()),
        );
      }
      expect(settings.get(defs.screensaverBrightnessLevel), 0.4);
      expect(settings.get(defs.adaptiveBrightness), isTrue);
      expect(executed, isEmpty);
      await settings.set(defs.adaptiveBrightness, false);
      await surface.handleService('set_screensaver_brightness', {
        'brightness': 0,
      });
      expect(settings.get(defs.screensaverBrightnessLevel), 0);
    });

    test('rejects missing, nonnumeric and out of range values', () async {
      for (final args in <Map<String, Object?>>[
        {},
        for (final value in [
          null,
          '0',
          false,
          -1,
          101,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ])
          {'brightness': value},
      ]) {
        await expectLater(
          surface.handleService('set_screensaver_brightness', args),
          throwsA(isA<StateError>()),
        );
      }
      expect(settings.get(defs.screensaverBrightnessLevel), 0.4);
      expect(executed, isEmpty);
    });
  });

  group('ESPHome set_battery_saver', () {
    test('advertises an enabled boolean argument and action responses', () {
      final action = surface.buildServices().singleWhere(
        (service) => service['name'] == 'set_battery_saver',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], [
        {'name': 'enabled', 'type': 'bool'},
      ]);
    });

    test('turns Battery Saver Mode on and off with esphome source', () async {
      final changes = <SettingChanged>[];
      final sub = bus.on<SettingChanged>().listen(changes.add);
      addTearDown(sub.cancel);

      expect(settings.get(defs.batterySaverEnabled), isFalse);
      expect(
        await surface.handleService('set_battery_saver', {'enabled': true}),
        isEmpty,
      );
      await Future<void>.delayed(Duration.zero);
      expect(settings.get(defs.batterySaverEnabled), isTrue);
      expect(changes.last.key, defs.batterySaverEnabled.key);
      expect(changes.last.source, 'esphome');

      expect(
        await surface.handleService('set_battery_saver', {'enabled': false}),
        isEmpty,
      );
      await Future<void>.delayed(Duration.zero);
      expect(settings.get(defs.batterySaverEnabled), isFalse);
    });

    test('rejects missing or nonboolean enabled values', () async {
      for (final args in <Map<String, Object?>>[
        {},
        {'enabled': null},
        {'enabled': 1},
        {'enabled': 'true'},
      ]) {
        await expectLater(
          surface.handleService('set_battery_saver', args),
          throwsA(isA<StateError>()),
        );
      }
      expect(settings.get(defs.batterySaverEnabled), isFalse);
    });

    test('is omitted and refused on headless devices', () async {
      Headless.debugActive = true;
      addTearDown(() => Headless.debugActive = false);

      expect(
        surface.buildServices().any((s) => s['name'] == 'set_battery_saver'),
        isFalse,
      );
      await expectLater(
        surface.handleService('set_battery_saver', {'enabled': true}),
        throwsA(isA<StateError>()),
      );
      expect(settings.get(defs.batterySaverEnabled), isFalse);
    });
  });

  test(
    'plugin scalar states replay on attach and honor exclusions and commands',
    () async {
      final pluginEntities = [
        {
          'objectId': 'plugin_demo____sensor_ping',
          'name': 'Ping',
          'type': 'sensor',
          'state': 12.5,
        },
        {
          'objectId': 'plugin_demo____text_sensor_link',
          'name': 'Link',
          'type': 'text_sensor',
          'state': 'WiFi',
        },
        {
          'objectId': 'plugin_demo____binary_sensor_ready',
          'name': 'Ready',
          'type': 'binary_sensor',
          'state': false,
        },
        {
          'objectId': 'plugin_demo____select_mode',
          'name': 'Mode',
          'type': 'select',
          'options': ['Auto', 'Fast'],
          'state': null,
        },
        {
          'objectId': 'plugin_demo____switch_power',
          'name': 'Power',
          'type': 'switch',
          'state': false,
        },
      ];
      commands.register(
        Command(
          name: 'getPluginEntities',
          description: 'fixture',
          handler: (_) async => CommandResult.ok(pluginEntities),
        ),
      );
      commands.register(
        Command(
          name: 'pluginEntityCommand',
          description: 'fixture',
          handler: (p) async {
            executed.add(('pluginEntityCommand', p));
            return CommandResult.ok(null);
          },
        ),
      );
      expect(
        (await surface.build())
            .where((e) => '${e['objectId']}'.startsWith('plugin_'))
            .length,
        5,
      );
      await attach();
      for (final entity in pluginEntities) {
        expect(pushed, contains((entity['objectId'], entity['state'])));
      }
      bus.publish(
        const PluginEntityStateChanged('plugin_demo____sensor_ping', null),
      );
      await pumpEventQueue();
      expect(pushed.last, ('plugin_demo____sensor_ping', null));
      await settings.set(
        defs.esphomeExcludedEntities,
        jsonEncode([
          'plugin_demo____text_sensor_link',
          'plugin_demo____select_mode',
          'plugin_demo____switch_power',
        ]),
      );
      final filtered = await surface.build();
      expect(
        filtered.any((e) => e['objectId'] == 'plugin_demo____text_sensor_link'),
        false,
      );
      pushed.clear();
      bus.publish(
        const PluginEntityStateChanged(
          'plugin_demo____text_sensor_link',
          'Ethernet',
        ),
      );
      await surface.handleCommand('plugin_demo____select_mode', 'Fast');
      await surface.handleCommand('plugin_demo____switch_power', false);
      bus.publish(
        const PluginEntityStateChanged('plugin_demo____switch_power', true),
      );
      await pumpEventQueue();
      expect(
        pushed.where((e) => e.$1 == 'plugin_demo____switch_power'),
        isEmpty,
      );
      expect(
        pushed.where((e) => e.$1 == 'plugin_demo____text_sensor_link'),
        isEmpty,
      );
      expect(executed.where((e) => e.$1 == 'pluginEntityCommand'), isEmpty);
      await settings.set(defs.esphomeExcludedEntities, '[]');
      await surface.handleCommand('plugin_demo____select_mode', 'Fast');
      expect(executed.last.$1, 'pluginEntityCommand');
      expect(executed.last.$2, {
        'objectId': 'plugin_demo____select_mode',
        'value': 'Fast',
      });
      await surface.handleCommand('plugin_demo____switch_power', false);
      expect(executed.last.$1, 'pluginEntityCommand');
      expect(executed.last.$2, {
        'objectId': 'plugin_demo____switch_power',
        'value': false,
      });
    },
  );

  test(
    'exclusions default to empty and filter only selected entity IDs',
    () async {
      final all = await surface.build();
      expect(settings.get(defs.esphomeExcludedEntities), '[]');
      expect(await surface.build(includeExcluded: true), all);
      const excluded = ['screen', 'battery', 'screenshot', 'kiosk', 'update'];
      expect(all.map((e) => e['objectId']), containsAll(excluded));
      await settings.set(defs.esphomeExcludedEntities, jsonEncode(excluded));
      expect(
        await surface.build(),
        all.where((e) => !excluded.contains(e['objectId'])).toList(),
      );
      expect(await surface.build(includeExcluded: true), all);
      await settings.set(defs.esphomeExcludedEntities, '[]');
      expect(await surface.build(), all);
    },
  );

  test('excluded entities receive no state, images or commands', () async {
    await settings.set(
      defs.esphomeExcludedEntities,
      jsonEncode(['kiosk', 'screenshot', 'battery', 'device_camera']),
    );
    await surface.build();
    await attach();
    expect(pushed.any((p) => p.$1 == 'battery' || p.$1 == 'kiosk'), isFalse);
    expect(pushed.any((p) => p.$1 == 'charging'), isTrue);
    executed.clear();
    final kioskBefore = settings.get(defs.kioskEnabled);
    await surface.handleCommand('kiosk', !kioskBefore);
    await surface.handleCommand('screenshot', 'capture');
    await surface.handleCommand('device_camera', 'capture');
    expect(settings.get(defs.kioskEnabled), kioskBefore);
    expect(executed, isEmpty);
    bus.publish(ScreenshotTaken(jpeg: Uint8List.fromList([9, 8, 7])));
    await pumpEventQueue();
    expect(images, isEmpty);
    expect(pushed.any((p) => p.$1 == 'last_screenshot'), isTrue);

    await settings.set(defs.esphomeExcludedEntities, '[]');
    await surface.handleCommand('kiosk', !kioskBefore);
    bus.publish(ScreenshotTaken(jpeg: Uint8List.fromList([9, 8, 7])));
    await pumpEventQueue();
    expect(settings.get(defs.kioskEnabled), !kioskBefore);
    expect(frames(), ['screenshot:9,8,7']);
  });

  test(
    'exclusions validate a string list and survive settings reload',
    () async {
      for (final invalid in ['{}', '[1]', '[""]', 'broken']) {
        expect(
          settings.validate(defs.esphomeExcludedEntities, invalid),
          isNotNull,
        );
      }
      const value = '["battery","temporarily_missing_entity"]';
      expect(settings.validate(defs.esphomeExcludedEntities, value), isNull);
      await settings.set(defs.esphomeExcludedEntities, value);
      final reloaded = SettingsManager(EventBus(), CommandRegistry(log), log);
      await reloaded.init();
      expect(reloaded.get(defs.esphomeExcludedEntities), value);
    },
  );

  test('Close overlays closes every overlay and leaves the page', () async {
    var screensaver = false;
    commands.register(
      Command(
        name: 'isScreensaverActive',
        description: 'stub',
        handler: (_) async => CommandResult.ok(screensaver),
      ),
    );
    await attach();
    executed.clear();
    await surface.handleCommand('close_overlays', null);
    final closed = [for (final e in executed) e.$1];
    expect(
      closed,
      containsAll([
        'closeNativePopup',
        'hideCameraView',
        'hideCalendar',
        'hideMusicLibrary',
        'hideAlarms',
        'hideAppLauncher',
        'hideOverlayPage',
      ]),
    );
    // No screensaver up: the screen is left as it is.
    expect(closed, isNot(contains('stopScreensaver')));
    expect(closed, isNot(contains('loadStartUrl')));

    screensaver = true;
    executed.clear();
    await surface.handleCommand('close_overlays', null);
    expect(executed.map((e) => e.$1), contains('stopScreensaver'));
  });

  test('Now Playing follows the view and brings it up', () async {
    commands.register(
      Command(
        name: 'showNowPlaying',
        description: 'stub',
        handler: (p) async {
          executed.add(('showNowPlaying', Map<String, Object?>.from(p)));
          return const CommandResult.ok();
        },
      ),
    );
    await attach();
    // Off at attach: no session, nothing to show.
    expect(pushed, contains(('now_playing', false)));
    pushed.clear();
    // The screensaver reports the view on screen, whether the takeover
    // or someone opening it put it there. Other full screen views do not
    // count.
    bus.publish(const ScreensaverStateChanged(active: true));
    bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: true));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pushed.last, ('now_playing', true));
    bus.publish(const FullscreenViewChanged(view: 'intercom', shown: false));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pushed.last, ('now_playing', true));
    bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: false));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pushed.last, ('now_playing', false));
    // Turning it on asks the Sendspin manager for the view; off while it
    // shows stops the session, off otherwise does nothing.
    await surface.handleCommand('now_playing', true);
    expect(executed.map((e) => e.$1), contains('showNowPlaying'));
    executed.clear();
    await surface.handleCommand('now_playing', false);
    expect(executed.map((e) => e.$1), isNot(contains('stopScreensaver')));
    bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: true));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await surface.handleCommand('now_playing', false);
    expect(executed.map((e) => e.$1), contains('stopScreensaver'));
  });

  test('Now Playing is seeded from the managers at attach', () async {
    // The view launched by playback before the server came up: the
    // switch must not start off asserting "off".
    for (final (name, result) in [
      ('isScreensaverActive', true),
      ('isNowPlayingShown', true),
    ]) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (_) async => CommandResult.ok(result),
        ),
      );
    }
    await attach();
    expect(pushed, contains(('screensaver_active', true)));
    expect(pushed, contains(('now_playing', true)));
  });

  test('Now Playing is listed with a player, takeover or not', () async {
    // The view opens from the switch without "Now Playing" instead of the
    // screensaver.
    Future<List<String>> ids() async => [
      for (final d in await surface.build()) '${d['objectId']}',
    ];
    await settings.set(defs.sendspinFullscreen, false);
    await settings.set(defs.sendspinPlayerActive, true);
    expect(await ids(), contains('now_playing'));
    expect(await ids(), contains('now_playing_alongside_screensaver'));
    expect(await ids(), contains('visualizer'));
    await settings.set(defs.sendspinPlayerActive, false);
    expect(await ids(), isNot(contains('now_playing')));
    expect(await ids(), isNot(contains('visualizer')));
  });

  group('the Voice Satellite sensor', () {
    test('is listed only while Voice Satellite is enabled', () async {
      Future<List<String>> ids() async => [
        for (final d in await surface.build()) '${d['objectId']}',
      ];
      expect(await ids(), isNot(contains('voice_satellite_state')));
      await settings.set(defs.voiceEnabled, true);
      final catalog = await surface.build();
      final sensor = catalog.singleWhere(
        (d) => d['objectId'] == 'voice_satellite_state',
      );
      expect(sensor['type'], 'text_sensor');
      expect(sensor['name'], 'Voice Satellite');
      expect(
        catalog.map((d) => d['objectId']),
        isNot(contains('voice_satellite')),
      );
    });

    test('is seeded at attach and follows the turn', () async {
      await settings.set(defs.voiceEnabled, true);
      commands.register(
        Command(
          name: 'voiceStatus',
          description: 'stub',
          handler: (_) async => const CommandResult.ok({'state': 'listening'}),
        ),
      );
      await attach();
      expect(pushed, contains(('voice_satellite_state', 'listening')));
      for (final state in ['processing', 'responding', 'idle']) {
        bus.publish(VoiceSatelliteStateChanged(state));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(pushed.last, ('voice_satellite_state', state));
      }
    });
  });

  group('the VS timer sensors', () {
    Map<String, Object?> timer(
      String id, {
      String? endsAt,
      bool finished = false,
    }) => {
      'timer_id': id,
      'is_active': endsAt != null,
      'ends_at': endsAt,
      'finished': finished,
    };

    test('are listed only while Voice Satellite is enabled', () async {
      Future<List<String>> ids() async => [
        for (final d in await surface.build()) '${d['objectId']}',
      ];
      expect(await ids(), isNot(contains('vs_timers')));
      expect(await ids(), isNot(contains('vs_next_timer')));
      await settings.set(defs.voiceEnabled, true);
      final catalog = await surface.build();
      final count = catalog.singleWhere((d) => d['objectId'] == 'vs_timers');
      expect(count['type'], 'sensor');
      // A count, not 1.0 timers.
      expect(count['accuracyDecimals'], 0);
      expect(
        catalog.singleWhere(
          (d) => d['objectId'] == 'vs_next_timer',
        )['deviceClass'],
        'timestamp',
      );
    });

    test('go with Enable timers, with Mute timers and the actions', () async {
      // Issue #1508: a kiosk that leaves timers to the user's own setup
      // lists none of them.
      await settings.set(defs.voiceEnabled, true);
      const timerEntities = {'vs_timers', 'vs_next_timer', 'vs_mute_timers'};
      const timerActions = {
        'vs_start_timer',
        'vs_list_timers',
        'vs_pause_timer',
        'vs_resume_timer',
        'vs_cancel_timer',
        'vs_add_time',
        'vs_remove_time',
      };
      Future<Set<String>> ids() async => {
        for (final d in await surface.build()) '${d['objectId']}',
      };
      Set<String> actions() => {
        for (final s in surface.buildServices()) '${s['name']}',
      };
      expect(await ids(), containsAll(timerEntities));
      expect(actions(), containsAll(timerActions));
      await settings.set(defs.timersEnabled, false);
      expect((await ids()).intersection(timerEntities), isEmpty);
      expect(actions().intersection(timerActions), isEmpty);
      // The rest of Voice Satellite stays.
      expect(await ids(), contains('vs_mute'));
      expect(actions(), contains('vs_cancel'));
    });

    test('count pending timers and show the soonest running end', () async {
      await settings.set(defs.voiceEnabled, true);
      commands.register(
        Command(
          name: 'voiceTimers',
          description: 'stub',
          handler: (_) async => CommandResult.ok({
            'timers': [timer('a', endsAt: '2026-10-08T18:00:00.000Z')],
          }),
        ),
      );
      await attach();
      expect(pushed, contains(('vs_timers', 1)));
      expect(pushed, contains(('vs_next_timer', '2026-10-08T18:00:00.000Z')));

      bus.publish(
        VoiceTimersChanged([
          timer('a', endsAt: '2026-10-08T18:00:00.000Z'),
          timer('b', endsAt: '2026-10-08T17:30:00.000Z'),
          timer('c'),
          timer('d', finished: true),
        ]),
      );
      await pumpEventQueue();
      expect(pushed.reversed.take(2), [
        ('vs_next_timer', '2026-10-08T17:30:00.000Z'),
        ('vs_timers', 3),
      ]);

      bus.publish(VoiceTimersChanged([timer('c')]));
      await pumpEventQueue();
      expect(pushed.reversed.take(2), [
        ('vs_next_timer', null),
        ('vs_timers', 1),
      ]);
    });

    test('vs_list_timers answers with the list', () async {
      await settings.set(defs.voiceEnabled, true);
      final action = surface.buildServices().singleWhere(
        (service) => service['name'] == 'vs_list_timers',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], isEmpty);
      commands.register(
        Command(
          name: 'voiceTimers',
          description: 'stub',
          handler: (_) async => CommandResult.ok({
            'timers': [timer('a')],
          }),
        ),
      );
      expect(await surface.handleService('vs_list_timers', const {}), {
        'timers': [timer('a')],
      });
    });

    test('the timer actions run voiceTimerControl', () async {
      await settings.set(defs.voiceEnabled, true);
      final names = [for (final s in surface.buildServices()) '${s['name']}'];
      expect(
        names,
        containsAll([
          'vs_pause_timer',
          'vs_resume_timer',
          'vs_cancel_timer',
          'vs_add_time',
          'vs_remove_time',
        ]),
      );
      var refuse = false;
      commands.register(
        Command(
          name: 'voiceTimerControl',
          description: 'stub',
          handler: (p) async {
            executed.add(('voiceTimerControl', Map<String, Object?>.from(p)));
            return refuse
                ? const CommandResult.fail('no timer')
                : const CommandResult.ok();
          },
        ),
      );
      expect(
        await surface.handleService('vs_add_time', {
          'timer_id': 'a',
          'hours': 0,
          'minutes': 5,
          'seconds': 0,
        }),
        isEmpty,
      );
      expect(executed.last.$2, {
        'timer_id': 'a',
        'action': 'add',
        'hours': 0,
        'minutes': 5,
        'seconds': 0,
      });
      await surface.handleService('vs_resume_timer', {'timer_id': 'a'});
      expect(executed.last.$2['action'], 'resume');
      refuse = true;
      expect(
        () => surface.handleService('vs_cancel_timer', {'timer_id': 'b'}),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Alarm actions (#1726)', () {
    const wake = {
      'id': 'k3v9x2qa',
      'time': '07:00',
      'days': [1, 2, 3, 4, 5],
      'label': 'Wake-up',
      'tone': '',
      'sunrise': false,
      'on': true,
      'speak': false,
      'phrase': '',
      'next': '2026-10-05T12:00:00.000Z',
      'skipped': '2026-10-02T12:00:00.000Z',
    };
    const wakeAnswer = {
      'alarm_id': 'k3v9x2qa',
      'label': 'Wake-up',
      'time': '07:00',
      'days': ['mon', 'tue', 'wed', 'thu', 'fri'],
      'enabled': true,
      'next_ring': '2026-10-05T12:00:00.000Z',
      'skipped_ring': '2026-10-02T12:00:00.000Z',
    };

    Map<String, Object?> action(String name) =>
        surface.buildServices().singleWhere((s) => s['name'] == name);

    test('alarm_list answers with every alarm and its alarm_id', () async {
      expect(action('alarm_list')['supportsResponse'], isTrue);
      expect(action('alarm_list')['args'], isEmpty);
      commands.register(
        Command(
          name: 'alarmsStatus',
          description: 'stub',
          handler: (_) async => CommandResult.ok({
            'phase': 'idle',
            'alarms': [
              wake,
              {
                'id': 'once',
                'time': '18:30',
                'days': <int>[],
                'label': '',
                'on': false,
                'next': null,
              },
            ],
          }),
        ),
      );
      expect(await surface.handleService('alarm_list', const {}), {
        'alarms': [
          wakeAnswer,
          {
            'alarm_id': 'once',
            'label': '',
            'time': '18:30',
            'days': <String>[],
            'enabled': false,
            'next_ring': null,
            'skipped_ring': null,
          },
        ],
      });
    });

    test('alarm_skip skips the alarm it names and no other', () async {
      expect(action('alarm_skip')['supportsResponse'], isTrue);
      expect(action('alarm_skip')['args'], [
        {'name': 'alarm_id', 'type': 'string'},
      ]);
      String? refuse;
      commands.register(
        Command(
          name: 'alarmSkip',
          description: 'stub',
          handler: (p) async {
            executed.add(('alarmSkip', Map<String, Object?>.from(p)));
            return refuse != null
                ? CommandResult.fail(refuse)
                : const CommandResult.ok(wake);
          },
        ),
      );
      expect(
        await surface.handleService('alarm_skip', {'alarm_id': ' k3v9x2qa '}),
        wakeAnswer,
      );
      expect(executed.last.$1, 'alarmSkip');
      expect(executed.last.$2, {'id': 'k3v9x2qa', 'source': 'esphome'});
      // An empty id is an error, never the next alarm.
      executed.clear();
      await expectLater(
        surface.handleService('alarm_skip', {'alarm_id': ''}),
        throwsA(isA<StateError>()),
      );
      expect(executed, isEmpty);
      refuse = 'no such alarm';
      await expectLater(
        surface.handleService('alarm_skip', {'alarm_id': 'nope'}),
        throwsA(isA<StateError>().having((e) => e.message, 'message', refuse)),
      );
    });
  });

  test('the catalog carries the full entity set', () async {
    final catalog = await surface.build();
    final ids = [for (final d in catalog) '${d['objectId']}'];
    expect(
      ids,
      containsAll([
        'screen',
        'screensaver_active',
        'now_playing',
        'volume',
        'postpone_screensaver',
        'screensaver_next_slide',
        'screensaver_previous_slide',
        'notifications_dismiss_all',
        'reload',
        'load_start_url',
        'close_overlays',
        'clear_cache',
        'restart',
        'bring_to_front',
        'open_launcher',
        'camera_view',
        'close_camera_view',
        'active_camera_view',
        'dashboard_view',
        'default_dashboard',
        'update',
        'device_camera',
        'take_snapshot',
        'last_snapshot',
        'take_screenshot',
        'last_screenshot',
        'illuminance',
        'panel_brightness',
        'motion',
        'next_alarm',
        'last_interaction',
        'next_screensaver',
        'screensaver_brightness_level',
        'screensaver_timeout',
        'screensaver_screen_off_after',
        'assistant_volume',
        'media_volume',
        'clock_background',
        'kiosk',
        'lockdown',
        'ha_kiosk',
        'keep_screen_on',
        'remote',
        'screensaver_brightness',
        'screensaver',
        'screensaver_schedule',
        'screensaver_widgets',
        'now_playing_alongside_screensaver',
        'visualizer',
        'hold_mode',
        'dashboard_rotation',
        'camera_enabled',
        'rtsp_streaming',
        'screensaver_motion',
        'screensaver_face',
        'screensaver_proximity',
        'theme',
        'screensaver_mode',
        'screensaver_clock_style',
        'battery',
        'charging',
        'cpu',
        'cpu_clock',
        'cpu_temp',
        'battery_temp',
        'ram_free',
        'ram_total',
        'storage_free',
        'storage_total',
        'url',
        'foreground_app',
        'btproxy_nearby',
        'device_info',
        'wifi_signal',
        'ipv4_address',
        'ipv6_address',
        'app_uptime',
        'network_uptime',
        'admin_url',
      ]),
    );
    // Attributes have nowhere to live in the ESPHome protocol, so the
    // Device and IP detail is its own entity here.
    for (final id in [
      'android_version',
      'android_build',
      'app_version',
      'ipv4_interfaces',
      'ipv6_interfaces',
    ]) {
      expect(ids, contains(id), reason: id);
      final def = catalog.firstWhere((d) => d['objectId'] == id);
      expect(def['category'], 2, reason: id);
      expect(def['type'], 'text_sensor', reason: id);
    }
    expect(ids, contains('connectivity'));
    expect(ids, contains('bt_max_connections'));
    expect(ids, contains('bt_devices_connected'));
    expect(ids, contains('last_seen'));
    final byId = {for (final d in catalog) d['objectId']: d};
    for (final id in ['storage_free', 'storage_total']) {
      expect(byId[id]!['type'], 'sensor');
      expect(byId[id]!['category'], 2);
      expect(byId[id]!['deviceClass'], 'data_size');
      expect(byId[id]!['unit'], 'MiB');
    }
    expect(byId['storage_free']!['stateClass'], 1);
    expect(byId['storage_total']!['stateClass'], 0);
    // Only views with cameras become options; 'Closed' leads. The
    // per-view show buttons ride along.
    expect(byId['camera_view']!['options'], ['Closed', 'Front door']);
    expect(byId['camera_view_v1']!['name'], 'Show Front door');
    expect(byId.containsKey('camera_view_v2'), isFalse);
    expect(byId['dashboard_view']!['options'], [
      'lovelace/home',
      'lovelace/cameras',
    ]);
    // Both cameras: the display on every device, the hardware where it is.
    expect(byId['device_camera']!['type'], 'camera');
    expect(byId['screenshot']!['type'], 'camera');
    expect(byId['screensaver_mode']!['options'], isNotEmpty);
  });

  test('connected Bluetooth devices ride the proxy switch', () async {
    // Off with the proxy, whatever the platform would answer.
    await settings.set(defs.btproxyEnabled, false);
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('bt_devices_connected')));

    // Back on, and the sensor comes with the rest of the proxy set.
    await settings.set(defs.btproxyEnabled, true);
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('bt_devices_connected'));
  });

  test('a device Android will not answer for gets no sensor', () async {
    // No adapter, or no Nearby devices grant: an entity that could only
    // ever read unknown is not published at all.
    bluetooth = {};
    final ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('bt_devices_connected')));
    expect(ids, contains('btproxy_nearby'));
  });

  test('a link coming up pushes without waiting for the poll', () async {
    await surface.build();
    await attach();
    pushed.clear();
    bluetooth = {
      'connected': 3,
      'devices': ['Kitchen Speaker', 'Keyboard', 'Yale Lock'],
      'enabled': true,
    };
    bus.publish(const BluetoothLinksChanged());
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['bt_devices_connected'], 3);
    // The budget rides the same read.
    expect(byId['bt_max_connections'], 3);
  });

  test('a camera-less device keeps the screenshot camera', () async {
    cameraPresent = false;
    final catalog = await surface.build();
    final ids = [for (final d in catalog) '${d['objectId']}'];
    expect(ids, contains('screenshot'));
    expect(ids, contains('take_screenshot'));
    expect(ids, contains('last_screenshot'));
    expect(ids, isNot(contains('device_camera')));
    expect(ids, isNot(contains('rtsp_streaming')));
    expect(ids, isNot(contains('take_snapshot')));
    expect(ids, isNot(contains('motion'))); // rides the camera
  });

  test('the Presence sensors are listed with their switch and follow '
      'Ground Control\'s looks', () async {
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('presence')));
    expect(ids, isNot(contains('looking')));
    for (final def in [
      defs.groundControlEnabled,
      defs.visionMatchEnabled,
      defs.visionMatchPresenceSensors,
    ]) {
      await settings.set(def, true);
    }
    final catalog = await surface.build();
    ids = [for (final d in catalog) '${d['objectId']}'];
    expect(ids, containsAll(['presence', 'looking']));
    final presence = catalog.firstWhere((d) => d['objectId'] == 'presence');
    expect(presence['type'], 'binary_sensor');
    expect(presence['deviceClass'], 'occupancy');
    await attach();
    expect(pushed, contains(('presence', false)));
    expect(pushed, contains(('looking', false)));
    pushed.clear();
    bus.publish(const VisionPresenceChanged(present: true, looking: true));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed, containsAll([('presence', true), ('looking', true)]));
  });

  test(
    'switching the camera off keeps its entities and blanks motion',
    () async {
      // The catalog follows the hardware: an automation that arms the
      // camera through the day must not re-list the device on every flip
      // (issue #339).
      await settings.set(defs.cameraEnabled, false);
      final ids = [for (final d in await surface.build()) '${d['objectId']}'];
      expect(ids, contains('device_camera'));
      expect(ids, contains('rtsp_streaming'));
      expect(ids, contains('take_snapshot'));
      expect(ids, contains('last_snapshot'));
      expect(ids, contains('motion'));
      // The screenshot camera never depended on the camera switch.
      expect(ids, contains('screenshot'));

      // Off, the motion sensor is listed but reads unknown, and nothing a
      // stale detector says gets through.
      await attach();
      expect(pushed, contains(('motion', null)));
      expect(pushed, isNot(contains(('motion', false))));
      pushed.clear();
      bus.publish(const MotionDetected());
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(pushed.any((p) => p.$1 == 'motion'), isFalse);

      // Back on, it clears and reads again.
      await settings.set(defs.cameraEnabled, true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(pushed, contains(('motion', false)));
      pushed.clear();
      bus.publish(const MotionDetected());
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(pushed, contains(('motion', true)));

      // The Motion sensor setting alone does the same, without a re-list.
      pushed.clear();
      await settings.set(defs.motionSensor, false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(pushed, contains(('motion', null)));
      final again = [for (final d in await surface.build()) '${d['objectId']}'];
      expect(again, contains('motion'));
    },
  );

  test('the camera answers a "Camera off" frame while disabled', () async {
    await settings.set(defs.cameraEnabled, false);
    await surface.build();
    await attach();
    expect(images, isEmpty);

    // A fetch from Home Assistant gets the frame, not a capture attempt.
    await surface.handleCommand('device_camera', 'capture');
    expect(images, hasLength(1));
    expect(images.single.$1, 'device_camera');
    final frame = images.single.$2;
    expect(frame.length, greaterThan(1000));
    expect(frame.sublist(0, 2), [0xFF, 0xD8]); // a JPEG
    expect(executed.any((e) => e.$1 == 'takeCameraSnapshot'), isFalse);
    expect(pushed.any((p) => p.$1 == 'last_snapshot'), isFalse);

    // On, a fetch captures again.
    images.clear();
    await settings.set(defs.cameraEnabled, true);
    await surface.handleCommand('device_camera', 'capture');
    expect(executed.any((e) => e.$1 == 'takeCameraSnapshot'), isTrue);
    expect(images, isEmpty);
  });

  test('connecting gets a black frame without opening the camera', () async {
    await settings.set(defs.cameraEnabled, true);
    await surface.build();
    await attach();
    images.clear();
    executed.clear();

    await surface.handleCommand('device_camera', 'subscribed');
    expect(images, hasLength(1));
    expect(images.single.$1, 'device_camera');
    final frame = images.single.$2;
    expect(frame.sublist(0, 2), [0xFF, 0xD8]); // a JPEG
    expect(frame.length, lessThan(1000)); // not the "Camera off" frame
    expect(executed.any((e) => e.$1 == 'takeCameraSnapshot'), isFalse);
    expect(pushed.any((p) => p.$1 == 'last_snapshot'), isFalse);

    // Off, the frame still says so.
    images.clear();
    await settings.set(defs.cameraEnabled, false);
    await surface.handleCommand('device_camera', 'subscribed');
    expect(images.single.$2.length, greaterThan(1000));
  });

  test('the camera facing select needs both facings', () async {
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('camera_device'));

    // Single-camera hardware (Echo Show 5): no choice, no dropdown.
    cameraFacings = ['front'];
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('camera_device')));

    // A USB or monitor webcam as the only camera (Raspberry Pi).
    cameraFacings = ['external'];
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('camera_device')));

    // An empty answer means the probe could not look, not one camera:
    // stay optimistic like hasDeviceCamera.
    cameraFacings = [];
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('camera_device'));

    // But no camera at all beats any facing answer.
    cameraPresent = false;
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('camera_device')));
  });

  test(
    'the theme select pins the dashboard theme from Home Assistant',
    () async {
      final catalog = await surface.build();
      final select = catalog.firstWhere((d) => d['objectId'] == 'theme');
      expect(select['type'], 'select');
      expect(select['options'], ['Auto', 'Light', 'Dark']);

      await surface.handleCommand('theme', 'Dark');
      expect(settings.get(defs.haTheme), 'dark');
      await surface.handleCommand('theme', 'light');
      expect(settings.get(defs.haTheme), 'light');
      await surface.handleCommand('theme', 'Auto');
      expect(settings.get(defs.haTheme), 'auto');
    },
  );

  test('the camera facing select speaks in labels, stores the value', () async {
    final catalog = await surface.build();
    final select = catalog.firstWhere((d) => d['objectId'] == 'camera_device');
    expect(select['options'], ['Front', 'Back']);

    await surface.handleCommand('camera_device', 'Back');
    expect(settings.get(defs.cameraDevice), 'back');
    // The raw stored vocabulary is accepted too.
    await surface.handleCommand('camera_device', 'front');
    expect(settings.get(defs.cameraDevice), 'front');
  });

  test('a USB camera joins the camera facing select', () async {
    cameraFacings = ['front'];
    settings.updateCameraFacings(cameraFacings);
    var ids = [for (final d in await surface.build()) d['objectId']];
    expect(ids, isNot(contains('camera_device')));
    expect(surface.missesCamera(['front']), isFalse);
    expect(surface.missesCamera(['front', 'external']), isTrue);

    cameraFacings = ['front', 'external'];
    settings.updateCameraFacings(cameraFacings);
    final catalog = await surface.build();
    final select = catalog.firstWhere((d) => d['objectId'] == 'camera_device');
    expect(select['options'], ['Front', 'External']);
    expect(surface.missesCamera(cameraFacings), isFalse);
    // One that went keeps its entities.
    expect(surface.missesCamera(['front']), isFalse);
    expect(surface.missesCamera([]), isFalse);

    await surface.handleCommand('camera_device', 'External');
    expect(settings.get(defs.cameraDevice), 'external');
  });

  test(
    'multiple lenses sharing a facing appear with lens labels in ESPHome',
    () async {
      cameraFacings = ['back', 'front', 'back:2', 'front:3'];
      settings.updateCameraFacings(
        cameraFacings,
        labels: {
          'front': 'Front (Wide)',
          'front:3': 'Front (Ultrawide)',
          'back': 'Back (Wide)',
          'back:2': 'Back (Ultrawide)',
        },
      );
      final catalog = await surface.build();
      final select = catalog.firstWhere(
        (d) => d['objectId'] == 'camera_device',
      );
      expect(select['options'], [
        'Front (Wide)',
        'Front (Ultrawide)',
        'Back (Wide)',
        'Back (Ultrawide)',
      ]);

      await surface.handleCommand('camera_device', 'Front (Ultrawide)');
      expect(settings.get(defs.cameraDevice), 'front:3');
      await surface.handleCommand('camera_device', 'back:2');
      expect(settings.get(defs.cameraDevice), 'back:2');
      // Existing automations using the base label still land on the primary lens.
      await surface.handleCommand('camera_device', 'Back');
      expect(settings.get(defs.cameraDevice), 'back');
    },
  );

  test('a camera found late is missing from the catalog', () async {
    cameraPresent = false;
    cameraFacings = [];
    await surface.build();
    expect(surface.missesCamera([]), isFalse);
    expect(surface.missesCamera(['external']), isTrue);
  });

  test('a setting flipped from Home Assistant names its caller', () async {
    // A switch written by an automation and one written on the device look
    // the same in the settings line without this, and the difference is
    // the whole diagnosis when a screensaver keeps turning itself off.
    await surface.handleCommand('screensaver', false);
    expect(settings.get(defs.screensaverEnabled), isFalse);
    final lines = log.recent.map((e) => '${e.tag}: ${e.message}').toList();
    expect(lines, contains('esphome: command screensaver = false'));
    expect(
      lines,
      contains('settings: set screensaver.enabled = false [esphome]'),
    );
  });

  test('the Visualizer switch turns it on and off', () async {
    await surface.handleCommand('visualizer', true);
    expect(settings.get(defs.sendspinVisualizer), isTrue);
    await surface.handleCommand('visualizer', false);
    expect(settings.get(defs.sendspinVisualizer), isFalse);
  });

  test('the widgets switch turns screensaver widgets on and off', () async {
    await surface.handleCommand('screensaver_widgets', false);
    expect(settings.get(defs.screensaverWidgetsEnabled), isFalse);
    await surface.handleCommand('screensaver_widgets', true);
    expect(settings.get(defs.screensaverWidgetsEnabled), isTrue);
  });

  test(
    'the alongside switch shows Now Playing beside the screensaver',
    () async {
      await surface.handleCommand('now_playing_alongside_screensaver', true);
      expect(settings.get(defs.sendspinFullscreenSplit), isTrue);
      await surface.handleCommand('now_playing_alongside_screensaver', false);
      expect(settings.get(defs.sendspinFullscreenSplit), isFalse);
    },
  );

  test('the schedule switch turns scheduled screensavers on and off', () async {
    await surface.handleCommand('screensaver_schedule', true);
    expect(settings.get(defs.screensaverScheduleEnabled), isTrue);
    await surface.handleCommand('screensaver_schedule', false);
    expect(settings.get(defs.screensaverScheduleEnabled), isFalse);
  });

  test(
    'the rotation switch turns dashboard view rotation on and off',
    () async {
      await surface.handleCommand('dashboard_rotation', true);
      expect(settings.get(defs.haRotationEnabled), isTrue);
      // Rotation alone: hold mode stays off, so the screensaver still runs.
      expect(settings.get(defs.haHoldMode), isFalse);
      await surface.handleCommand('dashboard_rotation', false);
      expect(settings.get(defs.haRotationEnabled), isFalse);
    },
  );

  test('the slide buttons step the showing slideshow', () async {
    executed.clear();
    await surface.handleCommand('screensaver_next_slide', null);
    await surface.handleCommand('screensaver_previous_slide', null);
    expect(executed.map((e) => e.$1).toList(), [
      'nextScreensaverSlide',
      'previousScreensaverSlide',
    ]);
  });

  test('the Music Assistant button follows the server address', () async {
    // No address configured: no button.
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('show_music_assistant')));

    await settings.set(defs.sendspinMaUrl, '192.168.1.10:8095');
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('show_music_assistant'));

    executed.clear();
    await surface.handleCommand('show_music_assistant', null);
    expect(executed.map((e) => e.$1).toList(), ['showMusicAssistant']);
  });

  test('the Music Library button needs a source to browse', () async {
    await settings.set(defs.haUrl, '');
    await settings.set(defs.sendspinMaUrl, '');
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('show_music_library')));

    await settings.set(defs.sendspinMaUrl, '192.168.1.10:8095');
    await settings.set(defs.sendspinMaToken, 'token');
    ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('show_music_library'));

    executed.clear();
    await surface.handleCommand('show_music_library', null);
    expect(executed.map((e) => e.$1).toList(), ['openMusicLibrary']);
  });

  test('the Restart device button follows the restart support ask', () async {
    // No owner, no Shizuku: no button, the app restart stays.
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, contains('restart'));
    expect(ids, isNot(contains('restart_device')));
    expect(surface.rebootButtonListed, false);

    rebootSupport = {'supported': true, 'route': 'device_owner'};
    final catalog = await surface.build();
    ids = [for (final d in catalog) '${d['objectId']}'];
    expect(ids, contains('restart_device'));
    expect(surface.rebootButtonListed, true);
    final entity = catalog.firstWhere((d) => d['objectId'] == 'restart_device');
    expect(entity['type'], 'button');
    expect(entity['name'], 'Restart device');

    executed.clear();
    await surface.handleCommand('restart_device', null);
    expect(executed.map((e) => e.$1).toList(), ['rebootDevice']);
  });

  test('the alarm buttons run the alarm commands', () async {
    final ran = <(String, Map<String, Object?>)>[];
    for (final name in ['alarmStop', 'alarmSnooze', 'alarmSkip']) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (p) async {
            ran.add((name, Map<String, Object?>.from(p)));
            return const CommandResult.ok();
          },
        ),
      );
    }
    final catalog = await surface.build();
    final skip = catalog.firstWhere((d) => d['objectId'] == 'alarm_skip');
    expect(skip['type'], 'button');
    expect(skip['name'], 'Skip next alarm');

    await surface.handleCommand('alarm_stop', null);
    await surface.handleCommand('alarm_snooze', null);
    await surface.handleCommand('alarm_skip', null);
    expect(ran.map((e) => e.$1), ['alarmStop', 'alarmSnooze', 'alarmSkip']);
    for (final (_, params) in ran) {
      expect(params, {'source': 'esphome'});
    }
  });

  test('the Flashlight switch is listed only with a flash', () async {
    var ids = [for (final d in await surface.build()) '${d['objectId']}'];
    expect(ids, isNot(contains('flashlight')));

    commands.register(
      Command(
        name: 'getFlashlightSupport',
        description: 'stub',
        handler: (_) async => CommandResult.ok({'supported': true}),
      ),
    );
    final catalog = await surface.build();
    final entity = catalog.firstWhere((d) => d['objectId'] == 'flashlight');
    expect(entity['type'], 'switch');
    expect(entity['name'], 'Flashlight');
    expect(entity['category'], 1);

    await surface.handleCommand('flashlight', true);
    expect(settings.get(defs.cameraFlashlight), true);
    await surface.handleCommand('flashlight', false);
    expect(settings.get(defs.cameraFlashlight), false);
  });

  group('the LED Control entities', () {
    void lights() => commands.register(
      Command(
        name: 'ledStatus',
        description: 'ledStatus',
        handler: (_) async => CommandResult.ok({'scene': null}),
      ),
    );

    test('are listed only with lights, LED Control on or off', () async {
      const all = ['led_control', 'led_idle', 'led_idle_effect'];
      var ids = [for (final d in await surface.build()) '${d['objectId']}'];
      for (final id in all) {
        expect(ids, isNot(contains(id)));
      }

      lights();
      final catalog = await surface.build();
      ids = [for (final d in catalog) '${d['objectId']}'];
      expect(ids, containsAll(all));
      final master = catalog.firstWhere((d) => d['objectId'] == 'led_control');
      expect(master['type'], 'light');
      expect(master['name'], 'LED Control');
      expect(master['colorCapable'], isNull);
      expect(master['category'], isNull);
      final light = catalog.firstWhere((d) => d['objectId'] == 'led_idle');
      expect(light['type'], 'light');
      expect(light['name'], 'LED Control Idle');
      expect(light['colorCapable'], true);
      expect(light['category'], 1);
      final labels = [
        for (final o in defs.ledIdleStyle.options!)
          defs.ledIdleStyle.optionLabels![o],
      ];
      expect(light['effects'], labels);
      expect(labels, containsAll(['Solid', 'Breathing', 'Rainbow']));
      final effect = catalog.firstWhere(
        (d) => d['objectId'] == 'led_idle_effect',
      );
      expect(effect['name'], 'LED Control Idle Effect');
      expect(effect['options'], labels);

      // The LED Control light turns LED Control back on, so nothing goes
      // with it.
      await settings.set(defs.ledEnabled, false);
      ids = [for (final d in await surface.build()) '${d['objectId']}'];
      expect(ids, containsAll(all));
    });

    test('the LED Control light drives the master switch and brightness '
        '(issue #1688)', () async {
      lights();
      await surface.build();
      await attach();
      Object? led() => pushed.lastWhere((p) => p.$1 == 'led_control').$2;
      expect(led(), {'on': true, 'brightness': 1.0});

      await surface.handleCommand('led_control', {'on': false});
      expect(settings.get(defs.ledEnabled), isFalse);
      expect(led(), {'on': false, 'brightness': 1.0});

      await surface.handleCommand('led_control', {
        'on': true,
        'brightness': 0.333,
      });
      expect(settings.get(defs.ledEnabled), isTrue);
      expect(settings.get(defs.ledBrightness), 33);
      expect(led(), {'on': true, 'brightness': 0.33});

      // Dimmed all the way down, the lights still show at the lowest step.
      await surface.handleCommand('led_control', {'brightness': 0.0});
      expect(settings.get(defs.ledBrightness), 5);

      // A change on the LED Control page reaches the light too.
      await settings.set(defs.ledBrightness, 60);
      await Future<void>.delayed(Duration.zero);
      expect(led(), {'on': true, 'brightness': 0.6});
    });

    test('the light drives the Idle group and reports it back', () async {
      lights();
      await surface.build();
      await attach();
      Object? led() => pushed.lastWhere((p) => p.$1 == 'led_idle').$2;
      expect(led(), {
        'on': false,
        'effect': 'Solid',
        'brightness': 0.1,
        'red': 1.0,
        'green': 1.0,
        'blue': 1.0,
      });

      await surface.handleCommand('led_idle', {
        'on': true,
        'brightness': 0.524,
        'red': 1.0,
        'green': 0.5,
        'blue': 0.0,
      });
      expect(settings.get(defs.ledIdleEnabled), isTrue);
      expect(settings.get(defs.ledIdleBrightness), 52);
      expect(settings.get(defs.ledIdleLightColor), '255,128,0');
      expect(led(), {
        'on': true,
        'effect': 'Solid',
        'brightness': 0.52,
        'red': 1.0,
        'green': 128 / 255,
        'blue': 0.0,
      });

      // Dimmed all the way down, the lights still show at the lowest step.
      await surface.handleCommand('led_idle', {'brightness': 0.0});
      expect(settings.get(defs.ledIdleBrightness), 5);

      await surface.handleCommand('led_idle', {'on': false});
      expect(settings.get(defs.ledIdleEnabled), isFalse);
    });

    test('the light picks an effect by label in any case', () async {
      lights();
      await surface.build();
      await attach();
      Object? led() => pushed.lastWhere((p) => p.$1 == 'led_idle').$2;

      await surface.handleCommand('led_idle', {
        'on': true,
        'effect': 'Candy Cane',
      });
      expect(settings.get(defs.ledIdleStyle), 'candy_cane');
      expect((led() as Map)['effect'], 'Candy cane');

      await surface.handleCommand('led_idle', {'effect': 'northern_lights'});
      expect(settings.get(defs.ledIdleStyle), 'northern_lights');

      // An effect the kiosk does not have leaves the look as it was.
      await surface.handleCommand('led_idle', {'effect': 'None'});
      expect(settings.get(defs.ledIdleStyle), 'northern_lights');

      // The select changing the look moves the light's effect too.
      await surface.handleCommand('led_idle_effect', 'Sparkle');
      await Future<void>.delayed(Duration.zero);
      expect((led() as Map)['effect'], 'Sparkle');
    });

    test('the effect select speaks in labels, stores the value', () async {
      lights();
      await surface.build();
      await surface.handleCommand('led_idle_effect', 'Breathing');
      expect(settings.get(defs.ledIdleStyle), 'breathe');
      await surface.handleCommand('led_idle_effect', 'solid');
      expect(settings.get(defs.ledIdleStyle), 'solid');
    });
  });

  test('IPv6 leads with the routable address, without its scope id', () async {
    ips = {
      'ipv4': {
        'wlan0': ['192.168.1.50'],
        'eth0': ['10.0.3.2'],
      },
      'ipv6': {
        'wlan0': ['fe80::1234%wlan0', '2001:db8::50'],
      },
    };
    await surface.build();
    await attach();
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['ipv4_address'], '192.168.1.50');
    expect(byId['ipv4_interfaces'], 'wlan0: 192.168.1.50; eth0: 10.0.3.2');
    expect(byId['ipv6_address'], '2001:db8::50');
    expect(byId['ipv6_interfaces'], 'wlan0: fe80::1234, 2001:db8::50');
  });

  test(
    'a device without a battery gets no Battery entity (issue #367)',
    () async {
      battery = null;
      final catalog = await surface.build();
      final ids = [for (final d in catalog) '${d['objectId']}'];
      expect(ids, isNot(contains('battery')));
      // Charging is its own reading: a mains-powered box still says it is
      // on external power.
      expect(ids, contains('charging'));
      await attach();
      final byId = {for (final (id, value) in pushed) id: value};
      expect(byId.containsKey('battery'), isFalse);
      expect(byId['charging'], true);
      expect(byId['cpu'], 12);
    },
  );

  test(
    'a battery with no temperature sensor gets no Battery temperature entity',
    () async {
      batteryTemp = null;
      final catalog = await surface.build();
      final byObject = {for (final d in catalog) '${d['objectId']}': d};
      expect(byObject.containsKey('battery_temp'), isFalse);
      expect(byObject.containsKey('battery'), isTrue);
      await attach();
      final byId = {for (final (id, value) in pushed) id: value};
      expect(byId.containsKey('battery_temp'), isFalse);
    },
  );

  test(
    'a device with no CPU load source gets CPU clock but no CPU usage',
    () async {
      cpuUsage = null;
      final catalog = await surface.build();
      final byObject = {for (final d in catalog) '${d['objectId']}': d};
      expect(byObject.containsKey('cpu'), isFalse);
      expect(byObject.containsKey('cpu_clock'), isTrue);
      await attach();
      final byId = {for (final (id, value) in pushed) id: value};
      expect(byId.containsKey('cpu'), isFalse);
      expect(byId['cpu_clock'], 1786);
    },
  );

  test('a device without cpufreq gets no CPU clock entity', () async {
    cpuClock = null;
    final catalog = await surface.build();
    final byObject = {for (final d in catalog) '${d['objectId']}': d};
    expect(byObject.containsKey('cpu_clock'), isFalse);
    expect(byObject.containsKey('cpu'), isTrue);
  });

  test('CPU clock is a frequency diagnostic in MHz', () async {
    final catalog = await surface.build();
    final entity = catalog.firstWhere((d) => d['objectId'] == 'cpu_clock');
    expect(entity['deviceClass'], 'frequency');
    expect(entity['unit'], 'MHz');
    expect(entity['category'], 2);
    expect(entity['stateClass'], 1);
  });

  test('Battery temperature is a one-decimal temperature diagnostic', () async {
    final catalog = await surface.build();
    final entity = catalog.firstWhere((d) => d['objectId'] == 'battery_temp');
    expect(entity['deviceClass'], 'temperature');
    expect(entity['unit'], '°C');
    expect(entity['category'], 2);
    expect(entity['accuracyDecimals'], 1);
  });

  test('a closed page clears the current page and dashboard view', () async {
    await surface.build();
    await attach();
    pushed.clear();
    bus.publish(const UrlChanged(url: ''));
    await pumpEventQueue();
    expect(pushed, containsAll([('url', null), ('dashboard_view', null)]));
  });

  test('Current page stays within what Home Assistant accepts', () async {
    await surface.build();
    await attach();
    pushed.clear();
    final whole = 'https://ha.local/${'a' * 238}';
    expect(whole, hasLength(255));
    bus.publish(UrlChanged(url: whole));
    // Home Assistant's login page (issue #2095).
    bus.publish(PageChanged(url: '$whole-and-more'));
    await pumpEventQueue();
    expect(pushed.where((e) => e.$1 == 'url'), [
      ('url', whole),
      ('url', whole),
    ]);
  });

  test('attach pushes an initial snapshot from the live sources', () async {
    await surface.build();
    await attach();
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['battery'], 73);
    expect(byId['charging'], true);
    expect(byId['cpu'], 12);
    expect(byId['cpu_clock'], 1786);
    expect(byId['cpu_temp'], 41);
    expect(byId['battery_temp'], 31.5);
    expect(byId['ram_free'], 512);
    expect(byId['ram_total'], 4096);
    expect(byId['storage_free'], 16384);
    expect(byId['storage_total'], 32768);
    expect(byId['ipv4_address'], '192.168.1.5');
    expect(byId['ipv6_address'], 'fe80::1');
    // Uptimes are timestamp anchors: the moment the
    // app started, rendered by HA as "n hours ago".
    final appAnchor = DateTime.parse('${byId['app_uptime']}');
    final drift = DateTime.now().toUtc().difference(appAnchor).inSeconds - 4200;
    expect(drift.abs(), lessThan(30));
    expect(DateTime.parse('${byId['last_seen']}'), isA<DateTime>());
    expect(byId['foreground_app'], 'me.jxl.kiosk_satellite');
    expect(byId['btproxy_nearby'], 13);
    // The budget, not the usage: the connected-devices sensor is the
    // number that moves.
    expect(byId['bt_max_connections'], 3);
    expect(byId['bt_devices_connected'], 2);
    expect(byId['volume'], 55);
    expect(byId['screen'], {'on': true, 'brightness': 0.4});
    expect((byId['update'] as Map)['latest'], '2026.8.53');
    expect(byId['next_alarm'], '2026-08-19T07:00:00+00:00');
    expect(byId['admin_url'], 'disabled'); // remote.enabled defaults false
    expect(byId['device_info'], 'samsung SM-X700');
    expect(byId['android_version'], 'Android 13');
    expect(byId['android_build'], 'TP1A.220624.014');
    expect(byId['app_version'], '2026.8.104');
    expect(byId['ipv4_interfaces'], 'wlan0: 192.168.1.5');
    expect(byId['ipv6_interfaces'], 'wlan0: fe80::1');
    expect(byId['kiosk'], false);
    expect(byId['camera_enabled'], true);
    expect(byId['rtsp_streaming'], false);
    expect(byId['screensaver_brightness_level'], 40);
    expect(byId['illuminance'], 42);
    // The selects report first values instead of sitting on "unknown".
    expect(byId['camera_view'], 'Closed');
    expect(byId['active_camera_view'], 'none');
    expect(byId['url'], 'https://ha.local/lovelace/home');
    expect(byId['dashboard_view'], 'lovelace/home');
    // The start URL names the dashboard alone, which is its first view.
    expect(byId['default_dashboard'], 'lovelace/home');
  });

  test('storage poll reports full disks and clears missing readings', () {
    fakeAsync((async) {
      surface.build();
      async.flushMicrotasks();
      surface.attach(
        (objectId, value) async => pushed.add((objectId, value)),
        (objectId, jpeg) async => images.add((objectId, jpeg)),
      );
      async.flushMicrotasks();

      void poll(Map<String, Object?>? reading, Object? free, Object? total) {
        storage = reading;
        pushed.clear();
        async.elapse(const Duration(seconds: 60));
        final byId = {for (final (id, value) in pushed) id: value};
        expect(byId, containsPair('storage_free', free));
        expect(byId, containsPair('storage_total', total));
      }

      poll({'free': 0, 'total': 32768 * 1024 * 1024}, 0, 32768);
      poll(null, null, null);
      poll({'free': null, 'total': null}, null, null);
      poll({'free': -1, 'total': 0}, null, null);
      poll({'free': 512 * 1024, 'total': 32768 * 1024 * 1024}, 0, 32768);
      poll(
        {'free': 8192 * 1024 * 1024, 'total': 32768 * 1024 * 1024},
        8192,
        32768,
      );
      surface.detach();
    });
  });

  // Issue #1947: only a Kiosk Satellite Edition image for an Echo device
  // answers with a wear reading, and an eMMC older than 5.0 has none.
  test('storage wear and health are listed only with a reading', () async {
    var ids = {for (final d in await surface.build()) d['objectId']};
    expect(ids, isNot(contains('storage_wear')));
    expect(ids, isNot(contains('storage_health')));

    storage = {...?storage, 'wear': null, 'health': null};
    ids = {for (final d in await surface.build()) d['objectId']};
    expect(ids, isNot(contains('storage_wear')));
    expect(ids, isNot(contains('storage_health')));

    storage = {...?storage, 'wear': 40, 'health': null};
    ids = {for (final d in await surface.build()) d['objectId']};
    expect(ids, contains('storage_wear'));
    expect(ids, isNot(contains('storage_health')));
  });

  test('storage wear and health report once per connection', () async {
    storage = {...?storage, 'wear': 40, 'health': 'Normal'};
    final catalog = await surface.build();
    final byId = {for (final d in catalog) d['objectId']: d};
    expect(byId['storage_wear']!['type'], 'sensor');
    expect(byId['storage_wear']!['unit'], '%');
    expect(byId['storage_wear']!['stateClass'], 1);
    expect(byId['storage_wear']!['category'], 2);
    expect(byId['storage_health']!['type'], 'text_sensor');
    expect(byId['storage_health']!['category'], 2);

    await attach();
    expect(pushed, contains(('storage_wear', 40)));
    expect(pushed, contains(('storage_health', 'Normal')));
    expect(pushed.where((p) => p.$1 == 'storage_wear'), hasLength(1));
  });

  test('the admin URL follows an address that turns up after the start '
      '(issue #1251)', () {
    fakeAsync((async) {
      settings.set(defs.remoteEnabled, true);
      deviceIp = '';
      surface.build();
      async.flushMicrotasks();
      surface.attach(
        (objectId, value) async => pushed.add((objectId, value)),
        (objectId, jpeg) async => images.add((objectId, jpeg)),
      );
      async.flushMicrotasks();
      expect(pushed.where((p) => p.$1 == 'admin_url'), isEmpty);

      deviceIp = '10.0.0.124';
      bus.publish(const NetworkStateChanged(up: true));
      async.elapse(const Duration(seconds: 3));
      expect(
        pushed.lastWhere((p) => p.$1 == 'admin_url').$2,
        'http://10.0.0.124:2324',
      );

      // A new lease with no outage in between: the poll picks it up.
      deviceIp = '10.0.0.125';
      async.elapse(const Duration(seconds: 60));
      expect(
        pushed.lastWhere((p) => p.$1 == 'admin_url').$2,
        'http://10.0.0.125:2324',
      );
      surface.detach();
    });
  });

  test('a re-attach sends the uptime anchors again', () async {
    // A server restart hands the surface a fresh native hub with no
    // values, and the anchors have not moved: without a resend Home
    // Assistant reads Unknown for both uptimes until the app restarts.
    await surface.build();
    await attach();
    final first = pushed.where((p) => p.$1 == 'app_uptime').length;
    expect(first, 1);
    surface.detach();
    pushed.clear();
    await attach();
    final again = [
      for (final p in pushed)
        if (p.$1 == 'app_uptime') p.$2,
    ];
    expect(again, hasLength(1));
    expect(DateTime.parse('${again.single}'), isA<DateTime>());
    expect(pushed.where((p) => p.$1 == 'network_uptime'), hasLength(1));
  });

  test(
    'the default dashboard select rewrites the start URL without loading it',
    () async {
      final catalog = await surface.build();
      final select = catalog.firstWhere(
        (d) => d['objectId'] == 'default_dashboard',
      );
      expect(select['type'], 'select');
      expect(select['category'], 1);
      expect(select['options'], ['lovelace/home', 'lovelace/cameras']);
      await attach();
      executed.clear();
      pushed.clear();

      await surface.handleCommand('default_dashboard', 'lovelace/cameras');
      await Future<void>.delayed(Duration.zero);
      expect(settings.get(defs.startUrl), 'https://ha.local/lovelace/cameras');
      // The page stays put: the Dashboard view select is the one that
      // navigates, this one only decides where the kiosk comes back to.
      expect(executed, isEmpty);
      // The state rides the setting change, like the other selects.
      expect(pushed, contains(('default_dashboard', 'lovelace/cameras')));

      // An option outside the list changes nothing.
      executed.clear();
      await surface.handleCommand('default_dashboard', 'other/view');
      expect(settings.get(defs.startUrl), 'https://ha.local/lovelace/cameras');
      expect(executed, isEmpty);

      // The start URL set on the device reaches the select too.
      pushed.clear();
      await settings.set(defs.startUrl, 'https://ha.local/lovelace');
      await Future<void>.delayed(Duration.zero);
      expect(pushed, contains(('default_dashboard', 'lovelace/home')));
    },
  );

  test('commands land on the shared command handlers', () async {
    await surface.build();
    await attach();
    executed.clear();
    await surface.handleCommand('screen', {'on': false});
    await surface.handleCommand('screen', {'brightness': 0.7});
    await surface.handleCommand('volume', 30.0);
    await surface.handleCommand('camera_view', 'Front door');
    await surface.handleCommand('camera_view_v1', null);
    await surface.handleCommand('camera_view', 'Closed');
    await surface.handleCommand('dashboard_view', 'lovelace/cameras');
    await surface.handleCommand('update', 'install');
    await surface.handleCommand('update', 'check');
    expect(executed.map((e) => e.$1).toList(), [
      'screenOff',
      'setBrightness',
      'setVolume',
      'showCameraView',
      'showCameraView',
      'hideCameraView',
      'haNavigate',
      'installUpdate',
      'checkUpdateNow',
    ]);
    expect(executed[3].$2['viewId'], 'v1');
    expect(executed[4].$2['viewId'], 'v1');
    expect(executed[6].$2['path'], 'lovelace/cameras');
  });

  test('a mid-download update state carries a 0-100 percentage', () async {
    await surface.build();
    await attach();
    pushed.clear();
    // The manager reports a 0..1 fraction; the wire wants percent.
    updateStatus['progress'] = 0.42;
    bus.publish(const UpdateStateChanged());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final state =
        pushed.lastWhere((p) => p.$1 == 'update').$2 as Map<String, Object?>;
    expect(state['inProgress'], true);
    expect(state['progress'], closeTo(42, 1e-9));
  });

  group('Firmware entity', () {
    var systemStatus = <String, Object?>{};

    setUp(() {
      systemStatus = {
        'supported': true,
        'currentVersion': '2026.10.4',
        'availableVersion': '2026.10.5',
        'availableNotes': '# Version 2026.10.5\n\n- **A fix.** Details.',
        'releaseUrl':
            'https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/releases/tag/biscuit-2026.10.5',
        'state': 'idle',
        'progress': null,
        'title': 'LineageOS for the Echo Dot',
      };
      commands.register(
        Command(
          name: 'getSystemUpdateStatus',
          description: 'stub',
          handler: (_) async => CommandResult.ok(systemStatus),
        ),
      );
      for (final name in ['installSystemUpdate', 'checkSystemUpdateNow']) {
        commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (p) async {
              executed.add((name, Map<String, Object?>.from(p)));
              return const CommandResult.ok(null);
            },
          ),
        );
      }
    });

    Future<Map<String, Object?>> firmwareState() async {
      await surface.build();
      await attach();
      pushed.clear();
      bus.publish(const SystemUpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return pushed.lastWhere((p) => p.$1 == 'firmware').$2
          as Map<String, Object?>;
    }

    test('is listed only where the image updates itself', () async {
      final supported = systemStatus;
      systemStatus = {'supported': false};
      var ids = (await surface.build()).map((e) => e['objectId']);
      expect(ids, isNot(contains('firmware')));
      systemStatus = supported;
      final catalog = await surface.build();
      final firmware = catalog.singleWhere((e) => e['objectId'] == 'firmware');
      expect(firmware['type'], 'update');
      expect(firmware['name'], 'Firmware');
      expect(firmware['deviceClass'], 'firmware');
      ids = catalog.map((e) => e['objectId']);
      expect(ids, contains('update'));
    });

    test('install and check reach the system update commands', () async {
      await surface.build();
      await attach();
      executed.clear();
      await surface.handleCommand('firmware', 'install');
      await surface.handleCommand('firmware', 'check');
      expect(executed.map((e) => e.$1).toList(), [
        'installSystemUpdate',
        'checkSystemUpdateNow',
      ]);
    });

    test('carries the versions, the notes and the release page', () async {
      final state = await firmwareState();
      expect(state['current'], '2026.10.4');
      expect(state['latest'], '2026.10.5');
      expect(state['title'], 'LineageOS for the Echo Dot');
      expect(state['summary'], '# Version 2026.10.5\n\n- **A fix.** Details.');
      expect(state['url'], systemStatus['releaseUrl']);
      expect(state['inProgress'], false);
      expect(state.containsKey('progress'), isFalse);
    });

    // A Dot on the CM14.1 image: its updater has nothing newer, the new
    // image installs by hand.
    test('a new image that installs by hand shows with its guide', () async {
      const guide =
          'https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot.md#moving-from-the-cm141-image';
      systemStatus
        ..['currentVersion'] = '2026.10.5'
        ..['availableVersion'] = null
        ..['availableNotes'] = null
        ..['releaseUrl'] =
            'https://github.com/jxlarrea/lineageos-biscuit-kiosk-satellite/releases/tag/2026.10.5'
        ..['manualVersion'] = '2026.10.6'
        ..['manualNotes'] = '- **LineageOS 18.1.** Details.'
        ..['manualUrl'] = guide;
      final state = await firmwareState();
      expect(state['current'], '2026.10.5');
      expect(state['latest'], '2026.10.6');
      expect(state['url'], guide);
      expect(
        state['summary'],
        'Version 2026.10.6 is a new image that installs by hand, not as an '
        'update. Follow the [guide]($guide).\n\n'
        '- **LineageOS 18.1.** Details.',
      );
    });

    test('an update the updater can install comes first', () async {
      systemStatus['manualVersion'] = '2026.10.6';
      systemStatus['manualUrl'] = 'https://example.com/guide';
      final state = await firmwareState();
      expect(state['latest'], '2026.10.5');
      expect(state['url'], systemStatus['releaseUrl']);
    });

    test('a download carries a percentage, the install none', () async {
      systemStatus['state'] = 'downloading';
      systemStatus['progress'] = 0.42;
      var state = await firmwareState();
      expect(state['inProgress'], true);
      expect(state['progress'], closeTo(42, 1e-9));
      systemStatus['state'] = 'installing';
      systemStatus['progress'] = null;
      bus.publish(const SystemUpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      state =
          pushed.lastWhere((p) => p.$1 == 'firmware').$2
              as Map<String, Object?>;
      expect(state['inProgress'], true);
      expect(state.containsKey('progress'), isFalse);
    });
  });

  // Issue #819: Home Assistant shows the summary as the full release
  // notes, so it must not be cut to the 255 characters of the old MQTT
  // attribute.
  Future<String> pushedSummary() async {
    await surface.build();
    await attach();
    pushed.clear();
    bus.publish(const UpdateStateChanged());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final state =
        pushed.lastWhere((p) => p.$1 == 'update').$2 as Map<String, Object?>;
    return state['summary'] as String;
  }

  test('the update entity carries the full release notes', () async {
    final notes = '## What is new\n\n${'- **A change.** Details.\n' * 200}';
    updateStatus['availableNotes'] = notes;
    expect(await pushedSummary(), notes.trim());
  });

  test('notes past the frame budget stop at a whole release', () async {
    final body = '- **A change.** Détails über ünïcode.\n' * 300;
    final releases = [
      for (var i = 9; i > 0; i--) '# Version 2026.8.$i\n\n$body',
    ];
    updateStatus['availableNotes'] = releases.join('\n\n');
    final summary = await pushedSummary();
    expect(utf8.encode(summary).length, lessThanOrEqualTo(30 * 1024));
    expect(summary, startsWith(releases.first));
    expect(
      summary,
      endsWith('\n\nThe rest of the notes are on the GitHub releases page.'),
    );
    final kept = summary.split('# Version ').length - 1;
    expect(summary, contains(releases[kept - 1].trimRight()));
    expect(kept, lessThan(releases.length));
  });

  test('setting-backed entities write settings and echo real state', () async {
    await surface.build();
    await attach();
    pushed.clear();
    await surface.handleCommand('kiosk', true);
    expect(settings.get(defs.kioskEnabled), isTrue);
    await surface.handleCommand('screensaver_mode', 'Black');
    expect(settings.get(defs.screensaverMode), 'black');
    await surface.handleCommand('assistant_volume', 60.0);
    expect(settings.get(defs.assistantVolume), 60);
    await surface.handleCommand('screensaver_brightness_level', 30.0);
    expect(settings.get(defs.screensaverBrightnessLevel), closeTo(0.3, 1e-9));
    // The timeout is seconds, not a percentage: 600 lands as 600.
    await surface.handleCommand('screensaver_timeout', 600.0);
    expect(settings.get(defs.screensaverTimeoutSeconds), 600);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // The SettingChanged events echoed the new states back to HA.
    expect(pushed, contains(('kiosk', true)));
    expect(pushed, contains(('assistant_volume', 60)));
    expect(pushed, contains(('screensaver_brightness_level', 30)));
    expect(pushed, contains(('screensaver_timeout', 600)));
  });

  test('screensaver brightness level moves in 1% steps, volumes in 5% '
      '(issue #1898)', () async {
    final catalog = await surface.build();
    final brightness = catalog.firstWhere(
      (e) => e['objectId'] == 'screensaver_brightness_level',
    );
    expect(brightness['min'], 0);
    expect(brightness['max'], 100);
    expect(brightness['step'], 1);
    final volume = catalog.firstWhere((e) => e['objectId'] == 'media_volume');
    expect(volume['step'], 5);
  });

  test(
    'screensaver timeout is a seconds box clamped to its own range',
    () async {
      final catalog = await surface.build();
      final timeout = catalog.firstWhere(
        (e) => e['objectId'] == 'screensaver_timeout',
      );
      expect(timeout['type'], 'number');
      expect(timeout['unit'], 's');
      expect(timeout['deviceClass'], 'duration');
      expect(timeout['mode'], 1);
      expect(timeout['min'], 0);
      expect(timeout['max'], 86400);
      expect(timeout['step'], 1);
      expect(timeout['category'], 1);
      // The percent sliders keep their own range and no device class.
      final volume = catalog.firstWhere((e) => e['objectId'] == 'media_volume');
      expect(volume['max'], 100);
      expect(volume['unit'], '%');
      expect(volume.containsKey('deviceClass'), isFalse);
      await attach();
      await surface.handleCommand('screensaver_timeout', 90000.0);
      expect(settings.get(defs.screensaverTimeoutSeconds), 86400);
      await surface.handleCommand('screensaver_timeout', -5.0);
      expect(settings.get(defs.screensaverTimeoutSeconds), 0);
    },
  );

  test(
    'screensaver screen off after is a minutes slider clamped to the setting range',
    () async {
      final catalog = await surface.build();
      final screenOff = catalog.firstWhere(
        (e) => e['objectId'] == 'screensaver_screen_off_after',
      );
      expect(screenOff['type'], 'number');
      expect(screenOff['unit'], 'min');
      expect(screenOff['deviceClass'], 'duration');
      expect(screenOff['mode'], 2);
      expect(screenOff['min'], 0);
      expect(screenOff['max'], 120);
      expect(screenOff['step'], 1);
      expect(screenOff['category'], 1);
      await attach();
      pushed.clear();
      await surface.handleCommand('screensaver_screen_off_after', 15.0);
      expect(settings.get(defs.screensaverScreenOffMinutes), 15);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pushed, contains(('screensaver_screen_off_after', 15)));
      await surface.handleCommand('screensaver_screen_off_after', 150.0);
      expect(settings.get(defs.screensaverScreenOffMinutes), 120);
      await surface.handleCommand('screensaver_screen_off_after', -1.0);
      expect(settings.get(defs.screensaverScreenOffMinutes), 0);
    },
  );

  test(
    'intercom volume is a percent slider listed while the intercom is on',
    () async {
      var catalog = await surface.build();
      expect(catalog.where((e) => e['objectId'] == 'intercom_volume'), isEmpty);
      await settings.set(defs.intercomEnabled, true);
      catalog = await surface.build();
      final volume = catalog.singleWhere(
        (e) => e['objectId'] == 'intercom_volume',
      );
      expect(volume['type'], 'number');
      expect(volume['name'], 'Intercom volume');
      expect(volume['min'], 0);
      expect(volume['max'], 100);
      expect(volume['unit'], '%');
      expect(volume['category'], 1);
      await attach();
      expect(pushed, contains(('intercom_volume', 60)));
      await surface.handleCommand('intercom_volume', 35.0);
      expect(settings.get(defs.intercomVolume), 35);
      pushed.clear();
      await settings.set(defs.intercomVolume, 80);
      await Future<void>.delayed(Duration.zero);
      expect(pushed, contains(('intercom_volume', 80)));
    },
  );

  test(
    'RTSP configuration switch syncs both ways without changing the catalog',
    () async {
      final catalog = await surface.build();
      final entity = catalog.singleWhere(
        (e) => e['objectId'] == 'rtsp_streaming',
      );
      expect(entity['name'], 'RTSP Streaming');
      expect(entity['type'], 'switch');
      expect(entity['category'], 1);
      await attach();
      pushed.clear();

      await surface.handleCommand('rtsp_streaming', true);
      expect(settings.get(defs.cameraRtspEnabled), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pushed, contains(('rtsp_streaming', true)));

      await surface.handleCommand('rtsp_streaming', false);
      expect(settings.get(defs.cameraRtspEnabled), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pushed, contains(('rtsp_streaming', false)));

      pushed.clear();
      await settings.set(defs.cameraRtspEnabled, true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pushed, contains(('rtsp_streaming', true)));
      expect(await surface.build(), catalog);
      expect(catalogChanges, 0);
    },
  );

  test('a fetch of the screenshot camera captures the display', () async {
    cameraPresent = false;
    await surface.build();
    await attach();
    await surface.handleCommand('screenshot', 'capture');
    expect(frames(), ['screenshot:1,2,3']);
    // A fetch feeds the entity and nothing else: Last screenshot belongs
    // to the button alone.
    expect(pushed.any((p) => p.$1 == 'last_screenshot'), isFalse);
    expect(settings.internal('esphome_last_screenshot'), isEmpty);
  });

  test('the screenshot camera feeds beside the device camera', () async {
    // Camera hardware present and on: the display still has its own
    // camera entity, and the Take screenshot button feeds it too.
    await surface.build();
    await attach();
    await surface.handleCommand('screenshot', 'capture');
    await surface.handleCommand('take_screenshot', null);
    expect(frames(), ['screenshot:1,2,3', 'screenshot:1,2,3']);
    expect(executed.any((e) => e.$1 == 'takeCameraSnapshot'), isFalse);
    // Only the button press stamped Last screenshot.
    final stamps = [
      for (final p in pushed)
        if (p.$1 == 'last_screenshot') p.$2,
    ];
    expect(stamps, hasLength(1));
    // Kept for the next attach, broker-retention style.
    expect(settings.internal('esphome_last_screenshot'), '${stamps.single}');
  });

  test('a remote admin capture feeds the camera and stamps', () async {
    await surface.build();
    await attach();
    bus.publish(ScreenshotTaken(jpeg: Uint8List.fromList([9, 8, 7])));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(frames(), ['screenshot:9,8,7']);
    final stamps = [
      for (final p in pushed)
        if (p.$1 == 'last_screenshot') p.$2,
    ];
    expect(stamps, hasLength(1));
    expect(settings.internal('esphome_last_screenshot'), '${stamps.single}');
  });

  test('the persisted capture stamps reseed at attach', () async {
    await settings.setInternal(
      'esphome_last_screenshot',
      '2026-08-28T18:44:41.000Z',
    );
    await settings.setInternal(
      'esphome_last_snapshot',
      '2026-08-28T18:40:00.000Z',
    );
    await surface.build();
    await attach();
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['last_screenshot'], '2026-08-28T18:44:41.000Z');
    expect(byId['last_snapshot'], '2026-08-28T18:40:00.000Z');

    // Without camera hardware there is no snapshot sensor to seed.
    pushed.clear();
    surface.detach();
    cameraPresent = false;
    await surface.build();
    await attach();
    final again = {for (final (id, value) in pushed) id: value};
    expect(again['last_screenshot'], '2026-08-28T18:44:41.000Z');
    expect(again.containsKey('last_snapshot'), isFalse);
  });

  test('motion pulses on and back off after the configured delay', () async {
    await surface.build();
    await attach();
    pushed.clear();
    bus.publish(const MotionDetected());
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed, contains(('motion', true)));
  });

  test('touches and spoken turns stamp Last interaction, ambient noise '
      'does not', () async {
    await surface.build();
    await attach();
    pushed.clear();
    // None of these count as the user interacting.
    bus.publish(const MotionDetected());
    bus.publish(const ActivityDetected(source: 'motion'));
    bus.publish(const VoiceInteractionChanged(active: true, reason: 'media'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed.any((p) => p.$1 == 'last_interaction'), isFalse);
    bus.publish(const ActivityDetected(source: 'touch'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final stamps = [
      for (final p in pushed)
        if (p.$1 == 'last_interaction') p,
    ];
    expect(stamps, hasLength(1));
    expect(DateTime.parse('${stamps.single.$2}'), isA<DateTime>());
    // Persisted so a restart can reseed it, broker-retention style.
    expect(
      settings.internal('esphome_last_interaction'),
      '${stamps.single.$2}',
    );
  });

  test('a power button wake stamps Last interaction, the app\'s own wakes '
      'do not (issue #348)', () async {
    await surface.build();
    await attach();
    pushed.clear();
    bus.publish(const ScreenStateChanged(on: true, source: 'app'));
    bus.publish(const ScreenStateChanged(on: false, source: 'system'));
    bus.publish(const ScreenStateChanged(on: true, source: 'probe'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed.any((p) => p.$1 == 'last_interaction'), isFalse);
    bus.publish(const ScreenStateChanged(on: true, source: 'system'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final stamps = [
      for (final p in pushed)
        if (p.$1 == 'last_interaction') p,
    ];
    expect(stamps, hasLength(1));
    expect(DateTime.parse('${stamps.single.$2}'), isA<DateTime>());
  });

  group('the dashboard view list (issue #362)', () {
    int reads() => executed.where((e) => e.$1 == 'haListDashboards').length;

    test('a read that fails at start leaves the select out, and a '
        'persisted list keeps it in without asking', () async {
      dashboardsUnreachable = true;
      var ids = [for (final d in await surface.build()) '${d['objectId']}'];
      expect(ids, isNot(contains('dashboard_view')));
      expect(settings.internal('mqtt_dashboard_views'), isEmpty);

      // The list the last successful read left behind (either surface's)
      // serves the next start, so the select is there from the first
      // connection even while Home Assistant is still down.
      await settings.setInternal(
        'mqtt_dashboard_views',
        jsonEncode(['lovelace/home']),
      );
      executed.clear();
      final catalog = await surface.build();
      ids = [for (final d in catalog) '${d['objectId']}'];
      expect(ids, contains('dashboard_view'));
      final select = catalog.firstWhere(
        (d) => d['objectId'] == 'dashboard_view',
      );
      expect(select['options'], ['lovelace/home']);
      expect(reads(), 0);
    });

    test('a successful read at start is kept for the next one', () async {
      await surface.build();
      expect(jsonDecode(settings.internal('mqtt_dashboard_views')), [
        'lovelace/home',
        'lovelace/cameras',
      ]);
    });

    test('a list learned while serving re-lists the catalog, once', () async {
      dashboardsUnreachable = true;
      await surface.build();
      await attach();
      expect(catalogChanges, 0);

      // Still unreachable: nothing to re-list, nothing persisted.
      await surface.relearnDashboardViews();
      expect(catalogChanges, 0);
      expect(settings.internal('mqtt_dashboard_views'), isEmpty);

      dashboardsUnreachable = false;
      await surface.relearnDashboardViews();
      expect(catalogChanges, 1);
      expect(jsonDecode(settings.internal('mqtt_dashboard_views')), [
        'lovelace/home',
        'lovelace/cameras',
      ]);
      // The restart that follows rebuilds with the list in place.
      final catalog = await surface.build();
      final select = catalog.firstWhere(
        (d) => d['objectId'] == 'dashboard_view',
      );
      expect(select['options'], ['lovelace/home', 'lovelace/cameras']);

      // The same list again, or a read that fails, never restarts the
      // server: that makes every entity unavailable for a moment.
      await surface.relearnDashboardViews();
      dashboardsUnreachable = true;
      await surface.relearnDashboardViews();
      expect(catalogChanges, 1);
      expect(jsonDecode(settings.internal('mqtt_dashboard_views')), [
        'lovelace/home',
        'lovelace/cameras',
      ]);
    });

    test('custom pages join the options and follow the setting', () async {
      await surface.build();
      await attach();
      await settings.setFromJson(
        defs.haCustomPages.key,
        jsonEncode([
          {'name': 'Wall', 'path': '/local/wall.html#den'},
        ]),
      );
      await pumpEventQueue();
      expect(catalogChanges, 1);
      var select = (await surface.build()).firstWhere(
        (d) => d['objectId'] == 'dashboard_view',
      );
      expect(select['options'], [
        'lovelace/home',
        'lovelace/cameras',
        'local/wall.html#den',
      ]);

      // A re-read from the page keeps them, without a second restart.
      await surface.relearnDashboardViews();
      expect(catalogChanges, 1);

      await settings.setFromJson(defs.haCustomPages.key, '[]');
      await pumpEventQueue();
      expect(catalogChanges, 2);
      select = (await surface.build()).firstWhere(
        (d) => d['objectId'] == 'dashboard_view',
      );
      expect(select['options'], ['lovelace/home', 'lovelace/cameras']);
    });

    test('the page reporting a dashboard change re-reads the list, '
        'coalesced, from the page only', () {
      dashboardsUnreachable = true;
      fakeAsync((async) {
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(milliseconds: 100));
        executed.clear();
        dashboardsUnreachable = false;
        // A create fires several reports in a row: one read.
        bus.publish(const HaDashboardsChanged(reason: 'panels'));
        bus.publish(const HaDashboardsChanged(reason: 'lovelace'));
        async.elapse(const Duration(seconds: 2));
        expect(reads(), 0);
        async.elapse(const Duration(seconds: 2));
        expect(reads(), 1);
        expect(catalogChanges, 1);
        final read = executed.firstWhere((e) => e.$1 == 'haListDashboards');
        expect(read.$2, {'source': 'page'});
        surface.detach();
      });
    });

    test('the poll never re-reads the list', () {
      dashboardsUnreachable = true;
      fakeAsync((async) {
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(milliseconds: 100));
        executed.clear();
        dashboardsUnreachable = false;
        async.elapse(const Duration(minutes: 30));
        expect(reads(), 0);
        expect(catalogChanges, 0);
        surface.detach();
      });
    });
  });

  group('the followed player entities (issue #741)', () {
    const media = [
      'media_play',
      'media_pause',
      'media_next',
      'media_previous',
      'media_state',
      'media_title',
      'media_artist',
      'media_source',
    ];
    List<String> ids(List<Map<String, Object?>> catalog) => [
      for (final d in catalog) '${d['objectId']}',
    ];

    test('the switch sits in the main group under Album art cache, off', () {
      // The cache row hangs off the duck slider on both surfaces, so the
      // def right after it renders directly below the cache.
      final index = defs.allSettings.indexOf(defs.sendspinDuckPercent);
      expect(defs.allSettings[index + 1], same(defs.sendspinEsphomeEntities));
      expect(defs.sendspinEsphomeEntities.category, 'Sendspin');
      expect(defs.sendspinEsphomeEntities.subpage, isNull);
      expect(defs.sendspinEsphomeEntities.section, isNull);
      expect(defs.sendspinEsphomeEntities.defaultValue, false);
      expect(settings.visible(defs.sendspinEsphomeEntities), isTrue);
    });

    test('exist only with Expose ESPHome entities on', () async {
      expect(ids(await surface.build()).where(media.contains), isEmpty);
      await settings.set(defs.sendspinEsphomeEntities, true);
      final catalog = await surface.build();
      expect(ids(catalog), containsAll(media));
      // Buttons and text sensors, never a media_player: ESPHome's has no
      // track and no skip.
      for (final d in catalog) {
        if (media.contains(d['objectId'])) {
          expect(d['type'], anyOf('button', 'text_sensor'));
        }
      }
    });

    test('the buttons send the transport to the followed player', () async {
      commands.register(
        Command(
          name: 'sendspinControl',
          description: 'stub',
          handler: (p) async {
            executed.add(('sendspinControl', Map<String, Object?>.from(p)));
            return const CommandResult.ok();
          },
        ),
      );
      await settings.set(defs.sendspinEsphomeEntities, true);
      executed.clear();
      for (final id in [
        'media_play',
        'media_pause',
        'media_next',
        'media_previous',
      ]) {
        await surface.handleCommand(id, null);
      }
      expect(
        [
          for (final e in executed)
            if (e.$1 == 'sendspinControl') e.$2['command'],
        ],
        ['play', 'pause', 'next', 'previous'],
      );
    });

    test('the sensors are seeded at attach and follow the summary', () async {
      commands.register(
        Command(
          name: 'mediaPlayerState',
          description: 'stub',
          handler: (_) async => const CommandResult.ok({
            'state': 'playing',
            'title': 'Song',
            'artist': 'Band',
            'source': 'YouTube',
          }),
        ),
      );
      await settings.set(defs.sendspinEsphomeEntities, true);
      await attach();
      expect(
        pushed,
        containsAll([
          ('media_state', 'playing'),
          ('media_title', 'Song'),
          ('media_artist', 'Band'),
          ('media_source', 'YouTube'),
        ]),
      );
      pushed.clear();
      bus.publish(
        const MediaSummaryChanged({
          'state': 'idle',
          'title': '',
          'artist': '',
          'source': 'YouTube',
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(pushed, [
        ('media_state', 'idle'),
        ('media_title', ''),
        ('media_artist', ''),
        ('media_source', 'YouTube'),
      ]);
    });

    test('nothing is pushed while the switch is off', () async {
      await attach();
      bus.publish(
        const MediaSummaryChanged({
          'state': 'playing',
          'title': 'Song',
          'artist': 'Band',
          'source': 'YouTube',
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(pushed.where((p) => media.contains(p.$1)), isEmpty);
    });
  });

  group('the media_player_move action (issue #1857)', () {
    test(
      'moves the music to the player it names and answers with it',
      () async {
        final action = surface.buildServices().singleWhere(
          (s) => s['name'] == 'media_player_move',
        );
        expect(action['supportsResponse'], isTrue);
        expect(action['args'], [
          {'name': 'player', 'type': 'string'},
        ]);
        String? refuse;
        commands.register(
          Command(
            name: 'mediaPlayerMove',
            description: 'stub',
            handler: (p) async {
              executed.add(('mediaPlayerMove', Map<String, Object?>.from(p)));
              return refuse != null
                  ? CommandResult.fail(refuse)
                  : const CommandResult.ok({
                      'source': 'music_assistant',
                      'id': 'patio',
                      'name': 'Patio',
                    });
            },
          ),
        );
        expect(
          await surface.handleService('media_player_move', {'player': 'Patio'}),
          {'source': 'music_assistant', 'id': 'patio', 'name': 'Patio'},
        );
        expect(executed.last.$1, 'mediaPlayerMove');
        expect(executed.last.$2, {'player': 'Patio'});
        // What the kiosk refused reaches the automation as the error.
        refuse = 'Nothing from Music Assistant to move.';
        await expectLater(
          surface.handleService('media_player_move', {'player': 'Patio'}),
          throwsA(
            isA<StateError>().having((e) => e.message, 'message', refuse),
          ),
        );
      },
    );
  });

  group('the Person sensor (discussion #353, issue #734)', () {
    List<String> ids(List<Map<String, Object?>> catalog) => [
      for (final d in catalog) '${d['objectId']}',
    ];
    void stub(String name, Object? result) => commands.register(
      Command(
        name: name,
        description: name,
        handler: (_) async => CommandResult.ok(result),
      ),
    );

    test('exists only with the Person Sensor switch on, on a device with a '
        'person sensor', () async {
      stub('getPersonSensorSupport', {'supported': true});
      stub('getPersonSensor', {'running': true, 'present': false});
      expect(ids(await surface.build()), isNot(contains('person')));
      await settings.set(defs.personSensorEnabled, true);
      final catalog = await surface.build();
      final person = catalog.singleWhere((d) => d['objectId'] == 'person');
      expect(person['type'], 'binary_sensor');
      expect(person['deviceClass'], 'occupancy');
    });

    test('Dismiss on person alone does not list it', () async {
      stub('getPersonSensorSupport', {'supported': true});
      stub('getPersonSensor', {'running': true, 'present': true});
      await settings.set(defs.screensaverDismissOnPerson, true);
      expect(ids(await surface.build()), isNot(contains('person')));
      await attach();
      bus.publish(const PersonSensorChanged(present: true));
      await Future<void>.delayed(Duration.zero);
      expect(pushed.where((p) => p.$1 == 'person'), isEmpty);
    });

    test('a device without one lists it never, switch or no switch', () async {
      stub('getPersonSensorSupport', {'supported': false, 'hint': 'none'});
      await settings.set(defs.personSensorEnabled, true);
      expect(ids(await surface.build()), isNot(contains('person')));
    });

    test('reads the sensor at attach and follows its changes', () async {
      stub('getPersonSensorSupport', {'supported': true});
      stub('getPersonSensor', {'running': true, 'present': true});
      await settings.set(defs.personSensorEnabled, true);
      await surface.build();
      await attach();
      expect(pushed, contains(('person', true)));
      pushed.clear();
      bus.publish(const PersonSensorChanged(present: false));
      await Future<void>.delayed(Duration.zero);
      expect(pushed, contains(('person', false)));
    });

    test('unknown while the sensor cannot be read', () async {
      stub('getPersonSensorSupport', {'supported': true});
      stub('getPersonSensor', {
        'running': false,
        'present': false,
        'error': 'Log access not granted.',
      });
      await settings.set(defs.personSensorEnabled, true);
      await surface.build();
      await attach();
      expect(pushed, contains(('person', null)));
    });
  });

  group('People count (issue #2015)', () {
    void stub(String name, Object? result) => commands.register(
      Command(
        name: name,
        description: name,
        handler: (_) async => CommandResult.ok(result),
      ),
    );

    test(
      'listed next to Person, unknown without the AI metrics frames',
      () async {
        stub('getPersonSensorSupport', {'supported': true});
        stub('getPersonSensor', {'running': true, 'present': false});
        await settings.set(defs.personSensorEnabled, true);
        final catalog = await surface.build();
        final count = catalog.singleWhere(
          (d) => d['objectId'] == 'people_count',
        );
        expect(count['type'], 'sensor');
        expect(count['accuracyDecimals'], 0);
        await attach();
        expect(pushed, contains(('people_count', null)));
      },
    );

    test('reads the count at attach and follows its changes', () async {
      stub('getPersonSensorSupport', {'supported': true});
      stub('getPersonSensor', {'running': true, 'present': true, 'people': 2});
      await settings.set(defs.personSensorEnabled, true);
      await surface.build();
      await attach();
      expect(pushed, contains(('people_count', 2)));
      pushed.clear();
      bus.publish(const PersonSensorChanged(present: true, people: 3));
      await Future<void>.delayed(Duration.zero);
      expect(pushed, contains(('people_count', 3)));
      bus.publish(const PersonSensorChanged(present: true));
      await Future<void>.delayed(Duration.zero);
      expect(pushed.last, ('people_count', null));
    });

    test('not listed without the Person Sensor switch', () async {
      stub('getPersonSensorSupport', {'supported': true});
      final catalog = await surface.build();
      expect(catalog.where((d) => d['objectId'] == 'people_count'), isEmpty);
    });
  });

  group('the location sensors (issue #363)', () {
    const fix = {
      'latitude': 45.5019,
      'longitude': -73.5674,
      'time': 1756500000000,
      'accuracy': 8.0,
      'altitude': 31.0,
      'speed': 0.5,
    };
    const locationIds = [
      'gps_latitude',
      'gps_longitude',
      'gps_accuracy',
      'altitude',
      'speed',
      'last_location_fix',
    ];

    List<String> ids(List<Map<String, Object?>> catalog) => [
      for (final d in catalog) '${d['objectId']}',
    ];

    // The two location commands are not in the shared stubs: each test
    // here decides what the manager answers.
    void stub(String name, Object? result) => commands.register(
      Command(
        name: name,
        description: name,
        handler: (_) async => CommandResult.ok(result),
      ),
    );

    test('exist only with Report location on, on a device with a '
        'receiver', () async {
      stub('getLocationSupport', {'supported': true});
      stub('getLocation', {'enabled': true, 'streaming': true});
      expect(ids(await surface.build()), isNot(containsAll(locationIds)));
      await settings.set(defs.locationEnabled, true);
      final catalog = await surface.build();
      expect(ids(catalog), containsAll(locationIds));
      // Six decimals, or a coordinate rounds to a whole degree; no state
      // class on the coordinates, a mean position being nothing.
      final lat = catalog.singleWhere((d) => d['objectId'] == 'gps_latitude');
      expect(lat['unit'], '°');
      expect(lat['accuracyDecimals'], 6);
      expect(lat['stateClass'], isNull);
      final speed = catalog.singleWhere((d) => d['objectId'] == 'speed');
      expect(speed['deviceClass'], 'speed');
      expect(speed['unit'], 'm/s');
      final stamp = catalog.singleWhere(
        (d) => d['objectId'] == 'last_location_fix',
      );
      expect(stamp['type'], 'text_sensor');
      expect(stamp['deviceClass'], 'timestamp');
    });

    test(
      'a device without a receiver lists none, switch or no switch',
      () async {
        stub('getLocationSupport', {'supported': false, 'hint': 'no GPS'});
        await settings.set(defs.locationEnabled, true);
        expect(ids(await surface.build()), isNot(containsAll(locationIds)));
      },
    );

    test('a fix lands on all six at once', () async {
      stub('getLocationSupport', {'supported': true});
      stub('getLocation', {'enabled': true, 'streaming': true});
      await settings.set(defs.locationEnabled, true);
      await surface.build();
      await attach();
      pushed.clear();
      bus.publish(
        LocationChanged(
          latitude: 45.5019,
          longitude: -73.5674,
          time: DateTime.fromMillisecondsSinceEpoch(1756500000000, isUtc: true),
          accuracy: 8.4,
          altitude: 31.2,
          speed: 0.5,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final byId = {for (final (id, value) in pushed) id: value};
      expect(byId['gps_latitude'], 45.5019);
      expect(byId['gps_longitude'], -73.5674);
      expect(byId['gps_accuracy'], 8);
      expect(byId['altitude'], 31);
      expect(byId['speed'], 0.5);
      expect(byId['last_location_fix'], '2025-08-29T20:40:00.000Z');
    });

    test(
      'the last fix the manager holds seeds the sensors at attach',
      () async {
        stub('getLocationSupport', {'supported': true});
        stub('getLocation', {'enabled': true, 'streaming': true, 'fix': fix});
        await settings.set(defs.locationEnabled, true);
        await surface.build();
        await attach();
        final byId = {for (final (id, value) in pushed) id: value};
        expect(byId['gps_latitude'], 45.5019);
        expect(byId['gps_longitude'], -73.5674);
        expect(byId['last_location_fix'], '2025-08-29T20:40:00.000Z');
      },
    );

    test('no fix yet leaves the sensors alone', () async {
      stub('getLocationSupport', {'supported': true});
      stub('getLocation', {'enabled': true, 'streaming': false});
      await settings.set(defs.locationEnabled, true);
      await surface.build();
      await attach();
      expect(pushed.map((p) => p.$1), isNot(contains('gps_latitude')));
    });
  });

  test('Next screensaver follows the idle clock and reads unknown while '
      'the screensaver shows (issue #406)', () async {
    await surface.build();
    await attach();
    pushed.clear();
    final due = DateTime.utc(2026, 9, 1, 12, 5);
    bus.publish(ScreensaverCountdownChanged(due: due));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed, [('next_screensaver', '2026-09-01T12:05:00.000Z')]);
    // The clock ran out and the screensaver came up: nothing to wait for.
    pushed.clear();
    bus.publish(const ScreensaverCountdownChanged(due: null));
    bus.publish(const ScreensaverStateChanged(active: true));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed.where((p) => p.$1 == 'next_screensaver'), [
      ('next_screensaver', null),
    ]);
    // A moment arriving under a showing session waits for the dismissal.
    pushed.clear();
    final next = DateTime.utc(2026, 9, 1, 12, 20);
    bus.publish(ScreensaverCountdownChanged(due: next));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed.any((p) => p.$1 == 'next_screensaver'), isFalse);
    bus.publish(const ScreensaverStateChanged(active: false));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pushed.where((p) => p.$1 == 'next_screensaver'), [
      ('next_screensaver', '2026-09-01T12:20:00.000Z'),
    ]);
  });

  test('Next screensaver is seeded from the running clock at attach', () async {
    commands.register(
      Command(
        name: 'getScreensaverDue',
        description: 'stub',
        handler: (_) async =>
            const CommandResult.ok('2026-09-01T12:05:00.000Z'),
      ),
    );
    await surface.build();
    await attach();
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['next_screensaver'], '2026-09-01T12:05:00.000Z');
  });

  test('the persisted stamp reseeds Last interaction at attach', () async {
    await settings.setInternal(
      'esphome_last_interaction',
      '2026-08-18T20:00:00.000Z',
    );
    await surface.build();
    await attach();
    final byId = {for (final (id, value) in pushed) id: value};
    expect(byId['last_interaction'], '2026-08-18T20:00:00.000Z');
  });

  group('the Ambient light limiter (issue #521)', () {
    List<Object?> lux() => [
      for (final p in pushed)
        if (p.$1 == 'illuminance') p.$2,
    ];

    test('a real transition reaches the entity at once, a driver flapping '
        'between two values is held to one row per half minute', () {
      fakeAsync((async) {
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(minutes: 5));
        pushed.clear();
        // Lights go out: the damper's leading reading and its settled
        // trailing value both land.
        bus.publish(const LightLevelChanged(lux: 43));
        async.elapse(const Duration(seconds: 2));
        bus.publish(const LightLevelChanged(lux: 2.4));
        async.flushMicrotasks();
        expect(lux(), [43, 2]);

        async.elapse(const Duration(minutes: 5));
        pushed.clear();
        // The Rockchip square wave: 10 and 160 every 2 seconds for 10
        // minutes, 300 readings.
        for (var i = 0; i < 300; i++) {
          bus.publish(LightLevelChanged(lux: i.isEven ? 10 : 160));
          async.elapse(const Duration(seconds: 2));
        }
        expect(lux().length, lessThanOrEqualTo(4 + 20));
        expect(lux().toSet().difference({10, 160}), isEmpty);
        surface.detach();
      });
    });

    test('a detach forgets the wire so the next registration seeds the '
        'entity at once', () {
      fakeAsync((async) {
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(seconds: 1));
        expect(lux(), [42]);
        surface.detach();
        pushed.clear();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(seconds: 1));
        expect(lux(), [42]);
        surface.detach();
      });
    });
  });

  group('the Ambient noise sensor (issue #910)', () {
    List<Object?> noise() => [
      for (final p in pushed)
        if (p.$1 == 'ambient_noise') p.$2,
    ];

    test('is listed on every kiosk', () async {
      final catalog = await surface.build();
      final sensor = catalog.firstWhere(
        (e) => e['objectId'] == 'ambient_noise',
      );
      expect(sensor['name'], 'Ambient noise');
      expect(sensor['unit'], 'dBFS');
      expect(sensor['stateClass'], 1);
    });

    test('follows the meter and goes unknown when it stops', () {
      fakeAsync((async) {
        commands.register(
          Command(
            name: 'getNoiseLevel',
            description: 'stub',
            handler: (_) async =>
                const CommandResult.ok({'available': true, 'dbfs': -50}),
          ),
        );
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(seconds: 1));
        expect(noise(), [-50]);
        bus.publish(
          const NoiseLevelChanged(available: true, dbfs: -38, held: false),
        );
        async.flushMicrotasks();
        expect(noise(), [-50, -38]);
        bus.publish(
          const NoiseLevelChanged(available: false, dbfs: null, held: false),
        );
        async.flushMicrotasks();
        expect(noise(), [-50, -38, null]);
        // Back again: a first reading, never held by the bucket.
        bus.publish(
          const NoiseLevelChanged(available: true, dbfs: -38, held: false),
        );
        async.flushMicrotasks();
        expect(noise().last, -38);
        surface.detach();
      });
    });
  });

  group('native dashboards in the dashboard selects (discussion #1729)', () {
    var natives = <String>['wall'];
    String? shown;

    setUp(() {
      natives = ['wall'];
      shown = null;
      commands
        ..register(
          Command(
            name: 'dashboardList',
            description: 'stub',
            handler: (_) async => CommandResult.ok([
              for (final path in natives) {'path': path, 'title': path},
            ]),
          ),
        )
        ..register(
          Command(
            name: 'nativeDashboardShown',
            description: 'stub',
            handler: (_) async => CommandResult.ok({'link': shown}),
          ),
        );
      for (final name in ['openNativeDashboard', 'closeNativeDashboard']) {
        commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (p) async {
              executed.add((name, Map<String, Object?>.from(p)));
              return const CommandResult.ok();
            },
          ),
        );
      }
    });

    List<Object?> optionsOf(List<Map<String, Object?>> catalog, String id) =>
        catalog.firstWhere((d) => d['objectId'] == id)['options']! as List;

    test('they lead both selects, and a re-read from the page keeps '
        'them', () async {
      final catalog = await surface.build();
      const all = [
        'ks://dashboard/wall/home',
        'ks://dashboard/wall/cameras',
        'lovelace/home',
        'lovelace/cameras',
      ];
      expect(optionsOf(catalog, 'dashboard_view'), all);
      expect(optionsOf(catalog, 'default_dashboard'), all);
      await attach();
      await surface.relearnDashboardViews();
      expect(catalogChanges, 0);
    });

    test('they join a list kept from before they existed', () async {
      await settings.setInternal(
        'mqtt_dashboard_views',
        jsonEncode(['lovelace/home']),
      );
      final catalog = await surface.build();
      expect(optionsOf(catalog, 'dashboard_view'), [
        'ks://dashboard/wall/home',
        'ks://dashboard/wall/cameras',
        'lovelace/home',
      ]);
    });

    test('a native start URL reads as its option and is set from '
        'one', () async {
      await settings.set(defs.startUrl, 'ks://dashboard/wall');
      await surface.build();
      await attach();
      expect(
        pushed,
        contains(('default_dashboard', 'ks://dashboard/wall/home')),
      );

      await surface.handleCommand(
        'default_dashboard',
        'ks://dashboard/wall/cameras',
      );
      await Future<void>.delayed(Duration.zero);
      expect(settings.get(defs.startUrl), 'ks://dashboard/wall/cameras');
      expect(
        pushed,
        contains(('default_dashboard', 'ks://dashboard/wall/cameras')),
      );

      // With an explicit native Compass center, picking another native view
      // updates nav.compass_layout with the chosen view too.
      await settings.setFromJson(
        defs.navCompassLayout.key,
        '{"center":{"kind":"native_dashboard","path":"wall/home"},"left":[{"kind":"menu"}]}',
      );
      pushed.clear();
      await surface.handleCommand(
        'default_dashboard',
        'ks://dashboard/wall/cameras',
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        settings.get(defs.navCompassLayout),
        contains('"path":"wall/cameras"'),
      );
      expect(
        pushed,
        contains(('default_dashboard', 'ks://dashboard/wall/cameras')),
      );
    });

    test('picking one opens it over the kiosk', () async {
      await surface.build();
      await attach();
      executed.clear();
      await surface.handleCommand(
        'dashboard_view',
        'ks://dashboard/wall/cameras',
      );
      expect(executed.map((e) => e.$1), [
        'stopScreensaver',
        'hideCameraView',
        'openNativeDashboard',
      ]);
      expect(executed.last.$2, {'path': 'wall', 'view': 'cameras'});
    });

    test('the view select follows the native view on screen, and the page '
        'once it closes', () async {
      shown = 'ks://dashboard/wall/cameras';
      await surface.build();
      await attach();
      // On screen at server start, over the page.
      expect(
        pushed,
        contains(('dashboard_view', 'ks://dashboard/wall/cameras')),
      );
      expect(pushed, isNot(contains(('dashboard_view', 'lovelace/home'))));

      pushed.clear();
      // The page moving under a native dashboard leaves the select on it.
      bus.publish(const UrlChanged(url: 'https://ha.local/lovelace/cameras'));
      await pumpEventQueue();
      expect(pushed, isNot(contains(('dashboard_view', 'lovelace/cameras'))));

      bus.publish(const NativeDashboardShown(link: 'ks://dashboard/wall/home'));
      await pumpEventQueue();
      expect(pushed, contains(('dashboard_view', 'ks://dashboard/wall/home')));

      bus.publish(const NativeDashboardShown(link: null));
      await pumpEventQueue();
      expect(pushed.last, ('dashboard_view', 'lovelace/cameras'));
    });

    test('a dashboard added or removed re-lists the catalog, and an edit '
        'that keeps the views does not', () {
      fakeAsync((async) {
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.elapse(const Duration(milliseconds: 100));

        bus.publish(const NativeDashboardsChanged());
        async.elapse(const Duration(seconds: 2));
        expect(catalogChanges, 0);

        natives = ['wall', 'den'];
        // A save fires once per dashboard: one re-read.
        bus.publish(const NativeDashboardsChanged());
        bus.publish(const NativeDashboardsChanged());
        async.elapse(const Duration(seconds: 2));
        expect(catalogChanges, 1);

        natives = ['den'];
        bus.publish(const NativeDashboardsChanged());
        async.elapse(const Duration(seconds: 2));
        expect(catalogChanges, 2);
        surface.detach();
      });
      return surface.build().then((catalog) {
        expect(optionsOf(catalog, 'dashboard_view'), [
          'ks://dashboard/den/home',
          'ks://dashboard/den/cameras',
          'lovelace/home',
          'lovelace/cameras',
        ]);
      });
    });
  });

  group('the Screen orientation sensor (issue #1832)', () {
    final binding = TestWidgetsFlutterBinding.instance;
    final view = binding.platformDispatcher.implicitView!;

    tearDown(view.resetPhysicalSize);

    List<Object?> orientation() => [
      for (final p in pushed)
        if (p.$1 == 'screen_orientation') p.$2,
    ];

    test('is a diagnostic text sensor on every kiosk', () async {
      final catalog = await surface.build();
      final sensor = catalog.firstWhere(
        (e) => e['objectId'] == 'screen_orientation',
      );
      expect(sensor['name'], 'Screen orientation');
      expect(sensor['type'], 'text_sensor');
      expect(sensor['category'], 2);
    });

    test('sends the orientation and each turn, but nothing else', () async {
      view.physicalSize = const Size(1280, 800);
      await surface.build();
      await attach();
      expect(orientation(), ['landscape']);
      view.physicalSize = const Size(800, 1280);
      await pumpEventQueue();
      expect(orientation(), ['landscape', 'portrait']);
      // A keyboard or a bar changes the metrics and not the orientation.
      view.physicalSize = const Size(800, 1200);
      await pumpEventQueue();
      expect(orientation(), ['landscape', 'portrait']);
      view.physicalSize = const Size(1280, 800);
      await pumpEventQueue();
      expect(orientation(), ['landscape', 'portrait', 'landscape']);
      // A fresh hub after a restart gets the value again.
      surface.detach();
      view.physicalSize = const Size(800, 1280);
      await pumpEventQueue();
      expect(orientation(), ['landscape', 'portrait', 'landscape']);
      await attach();
      expect(orientation().last, 'portrait');
      surface.detach();
      view.physicalSize = const Size(1280, 800);
      await pumpEventQueue();
      expect(orientation().last, 'portrait');
    });

    test('reads a square as landscape and no window as nothing', () {
      expect(screenOrientationOf(const Size(800, 800)), 'landscape');
      expect(screenOrientationOf(const Size(600, 1024)), 'portrait');
      expect(screenOrientationOf(Size.zero), isNull);
      expect(screenOrientationOf(null), isNull);
    });
  });

  group('Active user and Active role entities', () {
    test(
      'omits active_user and active_role when single-user and exposes them with live switching once users exist',
      () async {
        final initialCatalog = await surface.build();
        expect(
          initialCatalog.any((e) => e['objectId'] == 'active_user'),
          isFalse,
        );
        expect(
          initialCatalog.any((e) => e['objectId'] == 'active_role'),
          isFalse,
        );

        var activeId = 'guest';
        var activeName = 'Guest';
        var activeRoleName = 'Guest';
        var directoryUsers = <Map<String, Object?>>[
          {
            'id': 'u_xavier',
            'name': 'Xavier',
            'roleId': 'admin',
            'allowedOnThisKiosk': true,
          },
          {
            'id': 'u_maya',
            'name': 'Maya',
            'roleId': 'household',
            'allowedOnThisKiosk': true,
          },
        ];

        commands.register(
          Command(
            name: 'usersStatus',
            description: 'stub',
            handler: (_) async => CommandResult.ok({
              'activeUserId': activeId,
              'activeUserName': activeName,
              'activeRoleName': activeRoleName,
              'users': directoryUsers,
            }),
          ),
        );
        commands.register(
          Command(
            name: 'getActiveUser',
            description: 'stub',
            handler: (_) async => CommandResult.ok({
              'id': activeId,
              'name': activeName,
              'isGuest': activeId == 'guest',
              'role': {'name': activeRoleName},
            }),
          ),
        );
        Map<String, Object?>? lastSwitchArgs;
        commands.register(
          Command(
            name: 'usersSwitchActive',
            description: 'stub',
            handler: (p) async {
              lastSwitchArgs = Map<String, Object?>.from(p);
              final targetId = '${p['userId']}';
              if (targetId == 'u_xavier') {
                activeId = 'u_xavier';
                activeName = 'Xavier';
                activeRoleName = 'Admin';
              }
              bus.publish(
                ActiveUserChanged(
                  userId: activeId,
                  name: activeName,
                  roleId: activeId == 'u_xavier' ? 'admin' : 'guest',
                ),
              );
              return const CommandResult.ok();
            },
          ),
        );

        final catalog = await surface.build();
        final userEntity = catalog.firstWhere(
          (e) => e['objectId'] == 'active_user',
        );
        final roleEntity = catalog.firstWhere(
          (e) => e['objectId'] == 'active_role',
        );
        expect(userEntity['type'], 'select');
        expect(userEntity['options'], ['Xavier', 'Maya', 'Guest']);
        expect(roleEntity['type'], 'text_sensor');

        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        await pumpEventQueue();
        expect(pushed, contains(('active_user', 'Guest')));
        expect(pushed, contains(('active_role', 'Guest')));

        // Selecting Xavier from Home Assistant calls usersSwitchActive with bypassPin: true.
        pushed.clear();
        await surface.handleCommand('active_user', 'Xavier');
        await pumpEventQueue();
        expect(lastSwitchArgs, {'userId': 'u_xavier', 'bypassPin': true});
        expect(pushed, contains(('active_user', 'Xavier')));
        expect(pushed, contains(('active_role', 'Admin')));

        // Editing non-name user fields fires UsersDirectoryChanged without bouncing the ESPHome catalog.
        final beforeChanges = catalogChanges;
        bus.publish(const UsersDirectoryChanged());
        await pumpEventQueue();
        expect(catalogChanges, beforeChanges);

        // Adding or renaming a user changes selectable options and triggers onCatalogChanged once.
        directoryUsers = [
          ...directoryUsers,
          {
            'id': 'u_leo',
            'name': 'Leo',
            'roleId': 'restricted',
            'allowedOnThisKiosk': true,
          },
        ];
        bus.publish(const UsersDirectoryChanged());
        await pumpEventQueue();
        expect(catalogChanges, beforeChanges + 1);
      },
    );
  });

  group('the Wi-Fi signal sensor (issue #2217)', () {
    Map<String, Object?>? networkLink;

    void registerLink() {
      commands.register(
        Command(
          name: 'getNetworkLink',
          description: 'stub',
          handler: (_) async => CommandResult.ok(networkLink),
        ),
      );
    }

    List<Object?> wifiReadings() => [
      for (final p in pushed)
        if (p.$1 == 'wifi_signal') p.$2,
    ];

    test('is a diagnostic signal_strength sensor in dBm on display and '
        'headless kiosks', () async {
      final catalog = await surface.build();
      final sensor = catalog.firstWhere((e) => e['objectId'] == 'wifi_signal');
      expect(sensor['name'], 'Wi-Fi signal');
      expect(sensor['type'], 'sensor');
      expect(sensor['deviceClass'], 'signal_strength');
      expect(sensor['unit'], 'dBm');
      expect(sensor['stateClass'], 1);
      expect(sensor['category'], 2);

      Headless.debugActive = true;
      addTearDown(() => Headless.debugActive = false);
      final headlessIds = [
        for (final e in await surface.build()) '${e['objectId']}',
      ];
      expect(headlessIds, contains('wifi_signal'));
    });

    test('reports Wi-Fi RSSI, clears to null on Ethernet or invalid readings '
        'and refreshes after network changes', () {
      fakeAsync((async) {
        networkLink = {'type': 'wifi', 'rssi': -58, 'speedMbps': 433};
        registerLink();
        surface.build();
        async.flushMicrotasks();
        surface.attach(
          (objectId, value) async => pushed.add((objectId, value)),
          (objectId, jpeg) async => images.add((objectId, jpeg)),
        );
        async.flushMicrotasks();
        expect(wifiReadings(), [-58]);

        // Switching to Ethernet clears the reading to null rather than leaving
        // a stale value or reporting 0 dBm.
        pushed.clear();
        networkLink = {'type': 'ethernet'};
        bus.publish(const NetworkStateChanged(up: true));
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(wifiReadings(), [null]);

        // Invalid Android RSSI values (0, -127, null) also report null.
        for (final bad in <Object?>[0, -127, null]) {
          pushed.clear();
          networkLink = {'type': 'wifi', 'rssi': bad};
          async.elapse(const Duration(seconds: 60));
          async.flushMicrotasks();
          expect(wifiReadings(), [null]);
        }

        // Offline reports null, then a Wi-Fi reconnect reports the new RSSI.
        pushed.clear();
        networkLink = null;
        bus.publish(const NetworkStateChanged(up: false));
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(wifiReadings(), [null]);

        pushed.clear();
        networkLink = {'type': 'wifi', 'rssi': -64};
        bus.publish(const NetworkStateChanged(up: true));
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(wifiReadings(), [-64]);
        surface.detach();
      });
    });
  });

  group('the Ground Control sensor (issue #2218)', () {
    var gcStatus = 'searching';
    var gcEnabled = true;

    void registerGc() {
      commands.register(
        Command(
          name: 'groundControlStatus',
          description: 'stub',
          handler: (_) async => CommandResult.ok({
            'enabled': gcEnabled,
            'status': gcStatus,
            'baseUrl': 'http://192.168.1.10:10900',
            'people': const <Map<String, Object?>>[],
          }),
        ),
      );
    }

    List<Object?> gcReadings() => [
      for (final p in pushed)
        if (p.$1 == 'ground_control') p.$2,
    ];

    test('is listed only while Enable Ground Control is on, including on '
        'headless kiosks', () async {
      final offIds = [
        for (final e in await surface.build()) '${e['objectId']}',
      ];
      expect(offIds, isNot(contains('ground_control')));

      await settings.set(defs.groundControlEnabled, true);
      final catalog = await surface.build();
      final sensor = catalog.firstWhere(
        (e) => e['objectId'] == 'ground_control',
      );
      expect(sensor['name'], 'Ground Control');
      expect(sensor['type'], 'text_sensor');
      expect(sensor['icon'], 'mdi:server-network');
      expect(sensor['category'], 2);

      Headless.debugActive = true;
      addTearDown(() => Headless.debugActive = false);
      final headlessIds = [
        for (final e in await surface.build()) '${e['objectId']}',
      ];
      expect(headlessIds, contains('ground_control'));
    });

    test('follows every live Ground Control status transition without '
        'duplicating unchanged pushes', () async {
      gcEnabled = true;
      gcStatus = 'searching';
      registerGc();
      await settings.set(defs.groundControlEnabled, true);
      await surface.build();
      surface.attach(
        (objectId, value) async => pushed.add((objectId, value)),
        (objectId, jpeg) async => images.add((objectId, jpeg)),
      );
      await pumpEventQueue();
      expect(gcReadings(), ['Searching']);

      // Non-connection updates (such as enrolled people changing while
      // connected) do not re-push the same state.
      for (final (code, expected) in const [
        ('connecting', 'Connecting'),
        ('pending', 'Waiting for approval'),
        ('connected', 'Connected'),
        ('connected', 'Connected'),
        ('unreachable', 'Not reachable'),
        ('waiting_ha', 'Waiting for Home Assistant'),
        ('refused', 'Sign-in refused'),
        ('declined', 'Declined'),
        ('unsigned', 'Not accepted'),
      ]) {
        gcStatus = code;
        bus.publish(const RemoteStatusChanged('ground-control'));
        await pumpEventQueue();
        expect(gcReadings().last, expected);
      }
      expect(gcReadings(), [
        'Searching',
        'Connecting',
        'Waiting for approval',
        'Connected',
        'Not reachable',
        'Waiting for Home Assistant',
        'Sign-in refused',
        'Declined',
        'Not accepted',
      ]);

      // A fresh hub after detach receives the current status again.
      surface.detach();
      pushed.clear();
      gcStatus = 'connected';
      surface.attach(
        (objectId, value) async => pushed.add((objectId, value)),
        (objectId, jpeg) async => images.add((objectId, jpeg)),
      );
      await pumpEventQueue();
      expect(gcReadings(), ['Connected']);
    });
  });
}
