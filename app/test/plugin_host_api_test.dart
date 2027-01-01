import 'package:kiosk_satellite/managers/native_dashboards/dashboard_media.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/home_assistant/plugin_ha_socket.dart';
import 'package:kiosk_satellite/managers/plugins/plugin_host_api.dart';
import 'package:kiosk_satellite/managers/sendspin/plugin_ma_socket.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/managers/voice/assist_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late EventBus bus;
  late Logger log;
  late CommandRegistry commands;
  late PluginHostApi api;
  late List<String> executed;
  late List<Map<String, Object?>> sent;
  const session = {'id': 'example', 'session': 'one'};

  void register(
    String name,
    Future<CommandResult> Function(Map<String, Object?>) handler,
  ) {
    commands.register(
      Command(
        name: name,
        description: 'test',
        handler: (p) {
          executed.add(name);
          return handler(p);
        },
      ),
    );
  }

  Future<Map<String, Object?>> read(
    String command, {
    Map<String, Object?> params = const {},
    String token = 'one',
  }) => api.execute({
    'id': 'example',
    'session': token,
    'command': command,
    'arguments': params,
  });
  void subscribe(String name, {bool subscribed = true}) =>
      api.subscription({...session, 'event': name, 'subscribed': subscribed});

  setUp(() {
    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    executed = [];
    sent = [];
    api = PluginHostApi(commands, bus, (event) async {
      sent.add(event);
    });
    api.open({
      ...session,
      'capabilities': ['host.read'],
    });
  });
  tearDown(() async {
    await api.dispose();
    await bus.dispose();
  });

  test(
    'catalog is explicit and destructive or arbitrary commands never reach KS',
    () async {
      for (final name in [
        'stopScreensaver',
        'setBrightness',
        'evalJs',
        'getLocalStorage',
        'getSystemPermissions',
        'runPluginCommand',
        'getSettings',
        'exitApp',
      ]) {
        register(name, (_) async => const CommandResult.ok());
        expect((await read(name))['ok'], false, reason: name);
      }
      final result = await read('getHostApi');
      expect(result['ok'], true);
      expect((result['data'] as Map)['commands'], [
        ...PluginHostApi.commandNames,
        ...PluginHostApi.playerCommandNames,
      ]);
      expect((result['data'] as Map)['events'], PluginHostApi.eventNames);
      expect(executed, isEmpty);
    },
  );

  test(
    'transient controls require their own capability and never expose internal results',
    () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['apiVersion'], 1);
      expect(catalog['commands'], [
        'getHostApi',
        ...PluginHostApi.controlNames,
        ...PluginHostApi.playerControlNames,
      ]);
      expect(catalog['events'], isEmpty);
      register('isScreenOn', (_) async => const CommandResult.ok(true));
      expect((await read('isScreenOn'))['ok'], false);
      subscribe('screen.state');
      bus.publish(const ScreenStateChanged(on: true, source: 'app'));
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(sent, isEmpty);
      final arguments = <String, Map<String, Object?>>{
        'showCameraView': {'viewId': 'front-door', 'toggle': true},
        'focusCamera': {'cameraId': 'front'},
        'sendspinControl': {'command': 'pause'},
        'setVolume': {'percent': '40', 'channel': 'assistant'},
        'setWakeWordMuted': {'muted': true},
        'showOverlayPage': {'url': 'https://example.com'},
        'showLinkPage': {'url': 'http://example.com'},
        'loadUrl': {'url': 'https://example.com'},
        'openCalendar': {'view': 'week', 'date': '2026-10-22'},
        'loadDashboard': {'dashboard': 'lovelace'},
        'haNavigate': {'path': 'lovelace/home'},
        'launchApp': {'package': 'com.example.music'},
        'openPluginView': {
          'id': 'hello-world/hello-board',
          'args': ['tasks'],
        },
        'openKioskLink': {'url': 'ks://alarms'},
        'openAlarms': {'alarm': 'next'},
        'sayAlarm': {'text': 'Snooze 2, 10 minutes'},
        'startTimer': {'seconds': '240', 'name': ' Tea '},
        'controlTimer': {'id': 't1', 'action': 'pause'},
        'setTimerRemaining': {'id': 't1', 'seconds': '90'},
      };
      const alarms = {
        'snoozeAlarm': 'alarmSnooze',
        'stopAlarm': 'alarmStop',
        'skipNextAlarm': 'alarmSkip',
        'endAlarmSunrise': 'alarmEndSunrise',
        'sayAlarm': 'alarmSay',
      };
      // The timer controls reach their commands with numbers.
      const timers = <String, Map<String, Object?>>{
        'startTimer': {'seconds': 240, 'name': 'Tea'},
        'controlTimer': {'id': 't1', 'action': 'pause'},
        'setTimerRemaining': {'id': 't1', 'action': 'set', 'seconds': 90},
      };
      String target(String name) => switch (name) {
        'launchApp' => 'pluginLaunchApp',
        'openKioskLink' => 'pluginOpenKioskLink',
        'startTimer' => 'timerStart',
        'controlTimer' || 'setTimerRemaining' => 'timerControl',
        _ => alarms[name] ?? name,
      };
      final expected = <String, List<Map<String, Object?>>>{};
      final got = <String, List<Map<String, Object?>>>{};
      for (final name in PluginHostApi.controlNames) {
        (expected[target(name)] ??= []).add(
          name == 'screenOff'
              ? {'prompt': false}
              : timers[name] ??
                    {
                      ...?arguments[name],
                      if (alarms.containsKey(name)) 'source': 'plugin:example',
                    },
        );
      }
      for (final command in expected.keys) {
        register(command, (p) async {
          (got[command] ??= []).add(Map.of(p));
          return const CommandResult.ok({'secret': 'hidden'});
        });
      }
      for (final name in PluginHostApi.controlNames) {
        final result = await read(name, params: arguments[name] ?? {});
        expect(result['ok'], true, reason: name);
        expect(result.toString(), isNot(contains('secret')));
      }
      expect(got, expected);
      expect(executed, PluginHostApi.controlNames.map(target));
      api.close(session);
      expect((await read('stopScreensaver'))['ok'], false);
    },
  );

  test(
    'control arguments reject writes, permission prompts and executable URLs',
    () async {
      api.open({
        ...session,
        'capabilities': ['host.read', 'host.control'],
      });
      for (final name in [
        'setSettings',
        'setBrightness',
        'cameraDeleteView',
        'evalJs',
        'haCallService',
        'exitApp',
        'keepScreenAwake',
        'pauseScreensaver',
      ]) {
        register(name, (_) async => const CommandResult.ok());
        expect((await read(name))['ok'], false, reason: name);
      }
      final invalid = <String, List<Map<String, Object?>>>{
        'screenOff': [
          {'prompt': true},
        ],
        'stopScreensaver': [
          {'permanent': true},
        ],
        'showCameraView': [
          {},
          {'viewId': 'front', 'toggle': 'true'},
        ],
        'sendspinControl': [
          {'command': 'delete'},
          {'command': 'volume'},
        ],
        'setVolume': [
          {},
          {'percent': 40},
          {'percent': '101'},
          {'percent': '-1'},
          {'percent': 'loud'},
          {'percent': '40', 'channel': 'alarm'},
          {'percent': '40', 'channel': 'master', 'extra': true},
        ],
        'getVolume': [
          {'channel': 'alarm'},
          {'channel': true},
        ],
        'setWakeWordMuted': [
          {},
          {'muted': 'true'},
          {'muted': true, 'extra': true},
        ],
        'openCalendar': [
          {'view': 'year'},
          {'view': true},
          {'date': 'tomorrow'},
          {'date': '2026-10-22T09:00'},
          {'view': 'day', 'highlight': 'x'},
        ],
        'haNavigate': [
          {'path': '../config'},
          {'path': 'https://evil.test'},
        ],
        'launchApp': [
          {},
          {'package': ''},
          {'package': 'music'},
          {'package': 'com.example/.Main'},
          {'package': 'com.example', 'activity': 'Main'},
        ],
        'openAlarms': [
          {'alarm': 'first'},
          {'alarm': true},
          {'alarm': 'next', 'view': 'list'},
        ],
        'snoozeAlarm': [
          {'minutes': '5'},
        ],
        'endAlarmSunrise': [
          {'minutes': '5'},
        ],
        'sayAlarm': [
          {},
          {'text': ''},
          {'text': '   '},
          {'text': true},
          {'text': 'x' * 251},
          {'text': 'Snoozed', 'volume': '50'},
          {'text': 'Snoozed', 'percent': 20},
          {'text': 'Snoozed', 'percent': '4'},
          {'text': 'Snoozed', 'percent': '101'},
          {'text': 'Snoozed', 'percent': 'loud'},
          {'text': 'Snoozed', 'pitch': 1},
        ],
        'startTimer': [
          {},
          {'seconds': 240},
          {'seconds': '0'},
          {'seconds': '86400'},
          {'seconds': '1.5'},
          {'seconds': 'soon'},
          {'name': 'Tea'},
          {'seconds': '240', 'name': true},
          {'seconds': '240', 'name': 'x' * 41},
          {'seconds': '240', 'minutes': '4'},
        ],
        'controlTimer': [
          {},
          {'id': 't1'},
          {'action': 'pause'},
          {'id': '', 'action': 'pause'},
          {'id': 't1', 'action': 'set'},
          {'id': 't1', 'action': 'add'},
          {'id': 't1', 'action': true},
        ],
        'setTimerRemaining': [
          {},
          {'id': 't1'},
          {'seconds': '90'},
          {'id': 't1', 'seconds': 90},
          {'id': 't1', 'seconds': '0'},
          {'id': 't1', 'seconds': '86400'},
          {'id': '', 'seconds': '90'},
        ],
        'openKioskLink': [
          {},
          {'url': ''},
          {'url': 'ks://nothing'},
          {'url': 'ks://alarms?x=1'},
          {'url': 'https://example.com'},
          {'url': 'app://com.example.music'},
          {'url': 'ks://alarms', 'extra': true},
        ],
        'showLinkPage': [
          {'url': 'javascript:alert(1)'},
          {'url': 'intent://settings'},
          {'url': 'https://user:password@example.com'},
          {'url': 'x' * 2049},
        ],
      };
      for (final entry in invalid.entries) {
        register(entry.key, (_) async => const CommandResult.ok());
        for (final params in entry.value) {
          expect(
            (await read(entry.key, params: params))['ok'],
            false,
            reason: '${entry.key} $params',
          );
        }
      }
      expect(executed, isEmpty);
    },
  );

  test(
    'reads validate arguments and strip unapproved response fields',
    () async {
      register(
        'getDeviceInfo',
        (_) async => const CommandResult.ok({
          'name': 'Panel',
          'model': 'Panel Maker Test',
          'device': 'rk3576_u',
          'board': 'rk3576',
          'manufacturer': 'Panel Maker',
          'abis': ['arm64-v8a', 'armeabi-v7a', 'armeabi'],
          'sdkInt': 34,
          'ramFree': 2147483648,
          'ramTotal': 4294967296,
          'storageFree': 17179869184,
          'storageTotal': 34359738368,
          'ip': '192.0.2.5',
          'ipv6': ['2001:db8::5', 'fe80::5'],
          'battery': 82,
          'brightness': 0.35,
          'screenOn': false,
          'screenWidth': 1920,
          'screenHeight': 1080,
          'screenDensity': 1.5,
          'fingerprint': 'private',
          'token': 'secret',
        }),
      );
      register('getBrightness', (p) async {
        expect(p, {'panel': true});
        return const CommandResult.ok(0.4);
      });
      expect(
        (await read('getDeviceInfo', params: {'includeSecrets': true}))['ok'],
        false,
      );
      final data = (await read('getDeviceInfo'))['data'] as Map;
      expect(data['name'], 'Panel');
      expect(data['model'], 'Panel Maker Test');
      expect(data['device'], 'rk3576_u');
      expect(data['board'], 'rk3576');
      expect(data['manufacturer'], 'Panel Maker');
      expect(data['abis'], ['arm64-v8a', 'armeabi-v7a', 'armeabi']);
      expect(data['sdkInt'], 34);
      expect(data['ramFree'], 2147483648);
      expect(data['ramTotal'], 4294967296);
      expect(data['storageFree'], 17179869184);
      expect(data['storageTotal'], 34359738368);
      expect(data['ip'], '192.0.2.5');
      expect(data['ipv6'], ['2001:db8::5', 'fe80::5']);
      expect(data['battery'], 82);
      expect(data['brightness'], 0.35);
      expect(data['screenOn'], false);
      expect(data['screenWidth'], 1920);
      expect(data['screenHeight'], 1080);
      expect(data['screenDensity'], 1.5);
      expect(data.containsKey('fingerprint'), false);
      expect(data.containsKey('token'), false);
      expect(
        (await read('getBrightness', params: {'panel': true}))['data'],
        0.4,
      );
      expect(
        (await read('getBrightness', params: {'panel': 'true'}))['ok'],
        false,
      );
      expect(
        (await read(
          'getBrightness',
          params: {'panel': true, 'ceiling': true},
        ))['ok'],
        false,
      );
      expect(executed, ['getDeviceInfo', 'getBrightness']);
    },
  );

  test('getStats carries the CPU clock and battery temperature', () async {
    register(
      'getStats',
      (_) async => const CommandResult.ok({
        'battery': 64,
        'charging': false,
        'cpu': 18.5,
        'cpuClock': 1324.8,
        'temp': 44.0,
        'batteryTemp': 31.8,
        'memFree': 1073741824,
        'memTotal': 4294967296,
        'thermalZones': ['cpu-0'],
      }),
    );
    final data = (await read('getStats'))['data'] as Map;
    expect(data['batteryTemp'], 31.8);
    expect(data['cpuClock'], 1324.8);
    expect(data['temp'], 44.0);
    expect(data.containsKey('thermalZones'), false);
  });

  test(
    'missing capability, stale sessions and stopped reads are rejected',
    () async {
      final completion = Completer<CommandResult>();
      register('isScreenOn', (_) => completion.future);
      api.close(session);
      api.open({
        ...session,
        'capabilities': ['overlay'],
      });
      expect((await read('isScreenOn'))['ok'], false);
      expect(executed, isEmpty);
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
      final pending = read('isScreenOn');
      api.close(session);
      api.open({
        'id': 'example',
        'session': 'two',
        'capabilities': ['host.read'],
      });
      api.close(session);
      completion.complete(const CommandResult.ok(true));
      expect((await pending)['ok'], false);
      expect((await read('getHostApi'))['ok'], false);
      expect((await read('getHostApi', token: 'two'))['ok'], true);
    },
  );

  test(
    'dashboard reads require host.read and expose only sanitized URL fields',
    () async {
      register(
        'getDashboardState',
        (_) async => const CommandResult.ok({
          'homeAssistantUrl':
              'https://name:password@ha.test?access_token=secret',
          'startUrl': 'https://ha.test/dashboard/main?kiosk=true#secret',
          'currentUrl': 'http://127.0.0.1:18123/dashboard/kitchen?token=secret',
          'currentPath': 'do-not-trust-this-field',
          'accessToken': 'secret',
        }),
      );
      final result = await read('getDashboardState');
      expect(result['ok'], true);
      expect(result['data'], {
        'homeAssistantUrl': 'https://ha.test',
        'startUrl': 'https://ha.test/dashboard/main',
        'currentUrl': 'http://127.0.0.1:18123/dashboard/kitchen',
        'currentPath': '/dashboard/kitchen',
      });
      expect(
        (await read(
          'getDashboardState',
          params: {'url': 'https://other.test'},
        ))['ok'],
        false,
      );
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      executed.clear();
      expect((await read('getDashboardState'))['ok'], false);
      expect(executed, isEmpty);
    },
  );

  test(
    'browser notifications follow routes and URL settings without exposing their values',
    () async {
      subscribe('browser.state');
      bus.publish(const UrlChanged(url: 'https://ha.test/room?secret=one'));
      bus.publish(const PageChanged(url: 'https://ha.test/room#secret'));
      bus.publish(
        const SettingChanged(
          key: 'browser.start_url',
          value: 'https://user:secret@ha.test',
        ),
      );
      bus.publish(
        const SettingChanged(key: 'ha.url', value: 'https://other.test'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, hasLength(1));
      expect(sent.single['event'], 'browser.state');
      expect((sent.single['payload'] as Map).keys, ['time']);
      sent.clear();
      bus.publish(const SettingChanged(key: 'ha.token', value: 'secret'));
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(sent, isEmpty);
      bus.publish(const UrlChanged(url: 'https://ha.test/next'));
      await Future<void>.delayed(Duration.zero);
      api.close(session);
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(sent, isEmpty);
    },
  );

  test('camera views and dashboards are listed without internals', () async {
    register(
      'cameraGetConfig',
      (_) async => const CommandResult.ok({
        'servers': [
          {'id': 's', 'url': 'http://user:pw@go2rtc:1984'},
        ],
        'cameras': [
          {'id': 'c1', 'url': 'rtsp://secret'},
        ],
        'views': [
          {
            'id': 'a1b2c3d4e5f60718293a4b5c6d7e8f90',
            'name': 'Front door',
            'cameraIds': ['c1', 'c2'],
            'grid': 4,
          },
          {'id': 'default', 'name': 'Default', 'cameraIds': []},
        ],
      }),
    );
    final views = await read('getCameraViews');
    expect(views['data'], [
      {
        'id': 'a1b2c3d4e5f60718293a4b5c6d7e8f90',
        'name': 'Front door',
        'cameraCount': 2,
      },
      {'id': 'default', 'name': 'Default', 'cameraCount': 0},
    ]);
    expect(views.toString(), isNot(contains('rtsp')));
    expect((await read('getCameraViews', params: {'all': true}))['ok'], false);

    var configured = true;
    register(
      'haListDashboards',
      (_) async => !configured
          ? const CommandResult.fail('Home Assistant not configured')
          : const CommandResult.ok([
              {
                'url_path': 'ks://dashboard/house',
                'title': 'House',
                'native': true,
              },
              {
                'url_path': 'lovelace',
                'title': 'Overview',
                'icon': 'mdi:home',
                'require_admin': false,
              },
              {'url_path': 'dashboard-cams', 'title': 'Cameras'},
              {
                'url_path': 'energy',
                'title': 'Energy',
                'icon': 'mdi:lightning-bolt',
                'builtIn': true,
              },
              {'url_path': '', 'title': 'Broken'},
            ]),
    );
    register('haListDashboardViews', (p) async {
      if (p['url_path'] == 'ks://dashboard/house') {
        return const CommandResult.ok([
          {'route': 'kitchen', 'title': 'Kitchen'},
        ]);
      }
      if (p['url_path'] == 'dashboard-cams') {
        return const CommandResult.fail('could not read the dashboard');
      }
      if (p['url_path'] == 'energy') return const CommandResult.ok([]);
      return const CommandResult.ok([
        {'route': 'home', 'title': 'Home', 'icon': 'mdi:sofa', 'cards': 12},
        {'route': 'garage', 'subview': true},
        {'route': ''},
      ]);
    });
    final dashboards = await read('getDashboards');
    expect(dashboards['data'], [
      {
        'urlPath': 'ks://dashboard/house',
        'title': 'House',
        'icon': null,
        'custom': false,
        'builtIn': false,
        'native': true,
        'views': [
          {
            'path': 'ks://dashboard/house/kitchen',
            'title': 'Kitchen',
            'icon': null,
            'subview': false,
          },
        ],
      },
      {
        'urlPath': 'lovelace',
        'title': 'Overview',
        'icon': 'mdi:home',
        'custom': false,
        'builtIn': false,
        'native': false,
        'views': [
          {
            'path': 'lovelace/home',
            'title': 'Home',
            'icon': 'mdi:sofa',
            'subview': false,
          },
          {
            'path': 'lovelace/garage',
            'title': 'garage',
            'icon': null,
            'subview': true,
          },
        ],
      },
      // A dashboard whose views cannot be read still lists, without views.
      {
        'urlPath': 'dashboard-cams',
        'title': 'Cameras',
        'icon': null,
        'custom': false,
        'builtIn': false,
        'native': false,
        'views': [],
      },
      // One of Home Assistant's own pages, opened by its bare path.
      {
        'urlPath': 'energy',
        'title': 'Energy',
        'icon': 'mdi:lightning-bolt',
        'custom': false,
        'builtIn': true,
        'native': false,
        'views': [],
      },
    ]);
    configured = false;
    expect((await read('getDashboards'))['ok'], false);
  });

  test('launcher apps list and open only through the launcher', () async {
    api.open({
      ...session,
      'capabilities': ['host.read', 'host.control'],
    });
    register(
      'pluginLauncherApps',
      (_) async => const CommandResult.ok([
        {'package': 'com.example.music', 'label': 'Music', 'icon': 'x'},
      ]),
    );
    expect((await read('getLauncherApps'))['data'], [
      {'package': 'com.example.music', 'label': 'Music'},
    ]);
    register('installedApps', (_) async => const CommandResult.ok([]));
    expect((await read('installedApps'))['ok'], false);
    register('launchApp', (_) async => const CommandResult.ok());
    register(
      'pluginLaunchApp',
      (p) async => p['package'] == 'com.example.music'
          ? const CommandResult.ok()
          : const CommandResult.fail('the app is not one the launcher offers'),
    );
    final opened = await read(
      'launchApp',
      params: {'package': 'com.example.music'},
    );
    expect(opened, {'ok': true});
    final refused = await read(
      'launchApp',
      params: {'package': 'com.example.other'},
    );
    expect(refused['ok'], false);
    expect(executed, isNot(contains('launchApp')));
  });

  test('haNavigate takes queries and reports arriving on the view', () async {
    api.open({
      ...session,
      'capabilities': ['host.control'],
    });
    var outcome = 'navigated';
    final paths = <Object?>[];
    register('haNavigate', (p) async {
      paths.add(p['path']);
      return CommandResult.ok(outcome);
    });
    Future<Object?> go(String path) async =>
        (await read('haNavigate', params: {'path': path}))['data'];
    expect(await go('lovelace/0'), true);
    outcome = 'already';
    expect(await go('/cameras/0?camera=garage'), true);
    outcome = 'off-origin';
    expect(await go('local/dashboard.html#kitchen'), false);
    outcome = 'failed';
    expect(await go('lovelace/0/'), false);
    expect(paths, [
      'lovelace/0',
      '/cameras/0?camera=garage',
      'local/dashboard.html#kitchen',
      'lovelace/0/',
    ]);
    for (final bad in [
      '../config',
      'lovelace/../config',
      'lovelace/./x',
      'https://evil.test',
      'lovelace/0?x=a b',
      '?only=query',
    ]) {
      expect(
        (await read('haNavigate', params: {'path': bad}))['ok'],
        false,
        reason: bad,
      );
    }
    expect(paths, hasLength(4));
  });

  test('volume reads and writes pass the channel through', () async {
    api.open({
      ...session,
      'capabilities': ['host.read', 'host.control'],
    });
    final seen = <Map<String, Object?>>[];
    register('getVolume', (p) async {
      seen.add(p);
      return const CommandResult.ok(35);
    });
    register('setVolume', (p) async {
      seen.add(p);
      return const CommandResult.ok();
    });
    expect((await read('getVolume'))['data'], 35);
    expect(
      (await read('getVolume', params: {'channel': 'intercom'}))['data'],
      35,
    );
    expect(
      (await read('setVolume', params: {'percent': ' 12.5 '}))['ok'],
      true,
    );
    expect(seen, [
      {},
      {'channel': 'intercom'},
      {'percent': ' 12.5 '},
    ]);
    final projected = PluginHostApi.project(
      const SettingChanged(key: 'audio.assistant_volume', value: 40),
    );
    expect(projected?.$1, 'device.volume');
    expect(projected?.$2, isEmpty);
    expect(
      PluginHostApi.project(
        const SettingChanged(key: 'audio.duck_volume', value: 40),
      ),
      isNull,
    );
  });

  test('setWakeWordMuted answers the muted state it set', () async {
    api.open({
      ...session,
      'capabilities': ['host.read', 'host.control'],
    });
    final seen = <Map<String, Object?>>[];
    register('setWakeWordMuted', (p) async {
      seen.add(p);
      return CommandResult.ok(p['muted']);
    });
    expect(
      await read('setWakeWordMuted', params: {'muted': true}),
      containsPair('data', true),
    );
    expect(
      await read('setWakeWordMuted', params: {'muted': false}),
      containsPair('data', false),
    );
    expect(seen, [
      {'muted': true},
      {'muted': false},
    ]);
    register(
      'getWakeWordState',
      (_) async => const CommandResult.ok({
        'enabled': true,
        'listening': false,
        'muted': true,
        'releaseReason': 'muted',
      }),
    );
    final state = (await read('getWakeWordState'))['data'] as Map;
    expect(state['muted'], true);
    expect(state.containsKey('releaseReason'), false);
  });

  test('errors do not expose internal response details', () async {
    register(
      'haStatus',
      (_) async => const CommandResult.fail('Authorization: secret'),
    );
    final result = await read('haStatus');
    expect(result['ok'], false);
    expect(result.toString(), isNot(contains('secret')));
  });

  test('device reads allow only string lists for ABIs and IPv6', () async {
    final values = <String, Object?>{};
    register('getDeviceInfo', (_) async => CommandResult.ok(values));
    for (final field in ['abis', 'ipv6']) {
      for (final valid in [
        null,
        <String>[],
        ['value'],
      ]) {
        values[field] = valid;
        final result = await read('getDeviceInfo');
        expect(result['ok'], true);
        expect((result['data'] as Map)[field], valid);
      }
      for (final invalid in [
        'value',
        ['value', 32],
        [
          ['value'],
        ],
        {'key': 'value'},
        ['x' * 40000],
      ]) {
        values[field] = invalid;
        expect((await read('getDeviceInfo'))['ok'], false, reason: field);
      }
      values[field] = <String>[];
    }
    values['board'] = ['rk3576'];
    expect((await read('getDeviceInfo'))['ok'], false);
  });

  test('unexpected objects and oversized results are refused', () async {
    register(
      'isScreenOn',
      (_) async => const CommandResult.ok({'secret': 'value'}),
    );
    register(
      'getDeviceInfo',
      (_) async => CommandResult.ok({'name': 'x' * 40000}),
    );
    expect((await read('isScreenOn'))['ok'], false);
    expect((await read('getDeviceInfo'))['ok'], false);
  });

  test('the noise level needs its own capability', () async {
    register(
      'getNoiseLevel',
      (_) async => const CommandResult.ok({
        'available': true,
        'dbfs': -42,
        'held': false,
        'updated': '2026-10-08T12:00:00.000Z',
        'secret': 'hidden',
      }),
    );
    final plain = (await read('getHostApi'))['data'] as Map;
    expect(plain['commands'], isNot(contains('getNoiseLevel')));
    expect(plain['events'], isNot(contains('audio.noise')));
    expect((await read('getNoiseLevel'))['ok'], false);
    subscribe('audio.noise');
    bus.publish(
      const NoiseLevelChanged(available: true, dbfs: -42, held: false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 130));
    expect(sent, isEmpty);
    expect(executed, isEmpty);

    api.open({
      ...session,
      'capabilities': ['host.read', 'noise'],
    });
    final catalog = (await read('getHostApi'))['data'] as Map;
    expect(catalog['capabilities'], ['host.read', 'noise']);
    expect(catalog['commands'], contains('getNoiseLevel'));
    expect(catalog['events'], contains('audio.noise'));
    final result = await read('getNoiseLevel');
    expect(result['data'], {
      'available': true,
      'dbfs': -42,
      'held': false,
      'updated': '2026-10-08T12:00:00.000Z',
    });
    subscribe('audio.noise');
    bus.publish(
      const NoiseLevelChanged(available: true, dbfs: -42, held: true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 130));
    final event = sent.single;
    expect(event['event'], 'audio.noise');
    expect(event['payload'], containsPair('dbfs', -42));
    expect(event['payload'], containsPair('held', true));
    expect(event['payload'], containsPair('available', true));

    // Without host.read the capability opens nothing.
    api.open({
      ...session,
      'capabilities': ['host.control', 'noise'],
    });
    expect((await read('getNoiseLevel'))['ok'], false);
  });

  group('screensaver mode', () {
    late PluginHostApi modesApi;
    late Map<String, String> holds;
    const modes = [
      {'id': 'clock', 'label': 'Clock'},
      {'id': 'plugin:example:monitor', 'label': 'Monitor (Example)'},
    ];

    Future<Map<String, Object?>> run(
      String command, {
      Map<String, Object?> params = const {},
      String id = 'example',
    }) => modesApi.execute({
      'id': id,
      'session': 'one',
      'command': command,
      'arguments': params,
    });

    setUp(() {
      holds = {};
      modesApi = PluginHostApi(
        commands,
        bus,
        (event) async {},
        screensaverModes: PluginScreensaverModes(
          read: () => {
            'mode': holds.values.lastOrNull ?? 'clock',
            'saved': 'clock',
            'schedule': null,
            'override': holds.values.lastOrNull,
            'active': false,
            'modes': modes,
          },
          hold: (owner, mode) {
            if (!modes.any((m) => m['id'] == mode)) return false;
            holds.remove(owner);
            holds[owner] = mode;
            return true;
          },
          release: holds.remove,
        ),
      );
    });
    tearDown(() => modesApi.dispose());

    test('needs its own capability, with or without host access', () async {
      modesApi.open({
        ...session,
        'capabilities': ['host.read', 'host.control'],
      });
      final plain = (await run('getHostApi'))['data'] as Map;
      expect(plain['commands'], isNot(contains('getScreensaverMode')));
      expect((await run('getScreensaverMode'))['ok'], false);
      expect(
        (await run('setScreensaverMode', params: {'mode': 'clock'}))['ok'],
        false,
      );
      expect(holds, isEmpty);

      // The capability alone opens a session, and only these commands.
      modesApi.open({
        ...session,
        'capabilities': ['screensaver.mode'],
      });
      final catalog = (await run('getHostApi'))['data'] as Map;
      expect(catalog['capabilities'], ['screensaver.mode']);
      expect(catalog['commands'], [
        'getHostApi',
        ...PluginHostApi.screensaverModeCommandNames,
      ]);
      expect(catalog['events'], isEmpty);
      expect((await run('isScreensaverActive'))['ok'], false);
      final state = await run('getScreensaverMode');
      expect(state['ok'], true);
      expect((state['data'] as Map)['modes'], modes);
      expect(executed, isEmpty);
    });

    test('holds a mode per session and lets go when it closes', () async {
      modesApi.open({
        ...session,
        'capabilities': ['screensaver.mode'],
      });
      modesApi.open({
        'id': 'other',
        'session': 'one',
        'capabilities': ['screensaver.mode'],
      });
      for (final params in [
        <String, Object?>{},
        {'mode': ''},
        {'mode': true},
        {'mode': 'clock', 'extra': 'x'},
      ]) {
        expect((await run('setScreensaverMode', params: params))['ok'], false);
      }
      expect(
        (await run('clearScreensaverMode', params: {'x': 'y'}))['ok'],
        false,
      );
      final unknown = await run('setScreensaverMode', params: {'mode': 'nope'});
      expect(unknown['ok'], false);
      expect(unknown['error'], 'Unknown screensaver mode');
      expect(holds, isEmpty);

      final set = await run(
        'setScreensaverMode',
        params: {'mode': 'plugin:example:monitor'},
      );
      expect(set['ok'], true);
      expect(set.containsKey('data'), false);
      await run('setScreensaverMode', params: {'mode': 'clock'}, id: 'other');
      expect(holds, {
        'example:one': 'plugin:example:monitor',
        'other:one': 'clock',
      });
      expect(
        ((await run('getScreensaverMode'))['data'] as Map)['override'],
        'clock',
      );

      // Clearing touches only the caller's own hold.
      expect((await run('clearScreensaverMode', id: 'other'))['ok'], true);
      expect(holds, {'example:one': 'plugin:example:monitor'});
      modesApi.close(session);
      expect(holds, isEmpty);
    });
  });

  test('events are opt-in, projected, coalesced and revoked on stop', () async {
    subscribe('screensaver.state');
    subscribe('device.light');
    bus.publish(const ScreensaverStateChanged(active: true));
    bus.publish(const RoomLightChanged(source: 'sensor', lux: 1));
    bus.publish(const RoomLightChanged(source: 'sensor', lux: 9));
    bus.publish(const SettingChanged(key: 'secret', value: 'token'));
    bus.publish(const MotionDetected());
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(sent, hasLength(2));
    final light = sent.firstWhere((e) => e['event'] == 'device.light');
    expect((light['payload'] as Map)['lux'], 9);
    expect((light['payload'] as Map)['source'], 'sensor');
    expect((light['payload'] as Map)['time'], isA<String>());
    expect(
      sent.every((e) => e['id'] == 'example' && e['session'] == 'one'),
      true,
    );
    sent.clear();
    subscribe('device.light', subscribed: false);
    bus.publish(const RoomLightChanged(source: 'sensor', lux: 20));
    bus.publish(const ScreensaverStateChanged(active: false));
    await Future<void>.delayed(Duration.zero);
    api.close(session);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sent, isEmpty);
  });

  test(
    'voice state reads and events carry the turn state, never its words',
    () async {
      register(
        'voiceStatus',
        (_) async => const CommandResult.ok({
          'enabled': true,
          'state': 'responding',
          'command': 'turn on the lights',
          'answer': 'Turned on the lights',
          'satelliteEntity': 'assist_satellite.kitchen',
        }),
      );
      final result = await read('getVoiceState');
      expect(result['ok'], true);
      expect(result['data'], {
        'enabled': true,
        'state': 'responding',
        'companion': false,
        'assistant': null,
        'skinSelected': false,
        'overlay': 'hidden',
      });
      expect(executed, ['voiceStatus']);
      subscribe('voice.state');
      bus.publish(const VoiceSatelliteStateChanged('listening', assistant: 1));
      bus.publish(const VoiceSatelliteStateChanged('processing', assistant: 2));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, hasLength(1));
      expect(sent.single['event'], 'voice.state');
      expect((sent.single['payload'] as Map)['state'], 'processing');
      expect((sent.single['payload'] as Map)['companion'], false);
      expect((sent.single['payload'] as Map)['assistant'], 2);
    },
  );

  test(
    'intercom reads and events carry what the sensors show, once per change',
    () async {
      register(
        'intercomSensors',
        (_) async => const CommandResult.ok({
          'enabled': true,
          'state': 'ringing',
          'kiosk': 'Kitchen',
          'dnd': false,
          'kiosks': [],
        }),
      );
      final result = await read('getIntercomState');
      expect(result['ok'], true);
      expect(result['data'], {
        'enabled': true,
        'state': 'ringing',
        'kiosk': 'Kitchen',
        'dnd': false,
      });
      expect(executed, ['intercomSensors']);
      subscribe('intercom.state');
      Map<String, Object?> status(String state, {bool talking = false}) => {
        'state': state,
        'dnd': false,
        'call': {
          'peer': {'name': 'Kitchen', 'address': '10.0.0.2'},
          'talking': talking,
        },
        'kiosks': [
          {'name': 'Kitchen', 'address': '10.0.0.2'},
        ],
      };
      bus.publish(IntercomStateChanged(status('in_call')));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, hasLength(1));
      expect(sent.single['event'], 'intercom.state');
      final payload = Map.of(sent.single['payload'] as Map)..remove('time');
      expect(payload, {'state': 'in_call', 'kiosk': 'Kitchen', 'dnd': false});
      sent.clear();
      bus.publish(IntercomStateChanged(status('in_call', talking: true)));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      bus.publish(const IntercomStateChanged({'state': 'idle', 'dnd': true}));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect((sent.single['payload'] as Map)['kiosk'], '');
      expect((sent.single['payload'] as Map)['dnd'], true);
    },
  );

  test(
    'HA reads validate IDs and project only the SDK entity fields',
    () async {
      register('haPluginReadEntity', (params) async {
        expect(params, {'entityId': 'sensor.room'});
        return const CommandResult.ok({
          'entityId': 'sensor.room',
          'status': 'available',
          'state': '20',
          'attributes': {'unit': 'C'},
          'secret': 'hidden',
        });
      });
      for (final id in ['sensor.*', '../config', 'sensor.room?x=y']) {
        expect(
          (await read('getHaEntityState', params: {'entityId': id}))['ok'],
          false,
        );
      }
      final result = await read(
        'getHaEntityState',
        params: {'entityId': 'sensor.room'},
      );
      expect(result['ok'], true);
      expect((result['data'] as Map)['attributes'], {'unit': 'C'});
      expect((result['data'] as Map).containsKey('secret'), false);
    },
  );

  test(
    'entity subscriptions route by session, coalesce per entity and revoke',
    () async {
      final watches = <Map<String, Object?>>[];
      final releases = <Map<String, Object?>>[];
      register('haPluginWatchEntity', (p) async {
        watches.add(p);
        return const CommandResult.ok();
      });
      register('haPluginUnwatchEntity', (p) async {
        releases.add(p);
        return const CommandResult.ok();
      });
      subscribe('ha.entity.sensor.room');
      subscribe('ha.entity.sensor.other');
      expect(watches, hasLength(2));
      expect(watches.first['owner'], 'example:one');
      bus.publish(
        const PluginHaStateChanged('wrong:one', 'sensor.room', {
          'state': 'private',
        }),
      );
      bus.publish(
        const PluginHaStateChanged('example:one', 'sensor.room', {
          'state': '20',
          'attributes': {'unit': 'C'},
        }),
      );
      bus.publish(
        const PluginHaStateChanged('example:one', 'sensor.other', {
          'state': 'on',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, hasLength(2));
      expect(sent.any((event) => event.toString().contains('private')), false);
      sent.clear();
      subscribe('ha.entity.sensor.room', subscribed: false);
      bus.publish(
        const PluginHaStateChanged('example:one', 'sensor.room', {
          'state': '21',
        }),
      );
      api.close(session);
      api.open({
        ...session,
        'session': 'two',
        'capabilities': ['host.read'],
      });
      bus.publish(
        const PluginHaStateChanged('example:one', 'sensor.other', {
          'state': 'stale',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      expect(
        releases.any(
          (p) => p['owner'] == 'example:one' && !p.containsKey('entityId'),
        ),
        true,
      );
    },
  );

  group('Screensaver appearance (issue #1250)', () {
    late SettingsManager settings;
    late ValueNotifier<String?> view;
    late ValueNotifier<bool> night;
    late bool shared;
    late bool nowPlaying;

    setUp(() async {
      await api.dispose();
      SharedPreferences.setMockInitialValues({});
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      view = ValueNotifier(null);
      night = ValueNotifier(false);
      nowPlaying = false;
      shared = false;
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        screensaver: PluginScreensaverFeed(
          view: view,
          night: night,
          nowPlaying: () => nowPlaying,
          nowPlayingShared: () => shared,
          settings: settings,
        ),
      );
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
    });

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 150));

    const day = {
      'view': 'clock',
      'night': false,
      'nowPlaying': false,
      'nowPlayingShared': false,
      'textColor': null,
      'backgroundColor': null,
      'cardColor': null,
      'widgetsHidden': false,
    };

    test('reads the Night mode the clock wears', () async {
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['commands'], contains('getScreensaverAppearance'));
      expect(catalog['events'], contains('screensaver.appearance'));
      expect((await read('getScreensaverAppearance'))['data'], {
        ...day,
        'view': null,
      });

      // Night mode is the clock's: another view never wears it.
      night.value = true;
      view.value = 'photos';
      expect(
        ((await read('getScreensaverAppearance'))['data'] as Map)['night'],
        false,
      );

      view.value = 'clock';
      await settings.set(defs.screensaverClockNightColor, '10,20,30');
      await settings.set(defs.screensaverClockNightHideWidgets, true);
      expect((await read('getScreensaverAppearance'))['data'], {
        'view': 'clock',
        'night': true,
        'nowPlaying': false,
        'nowPlayingShared': false,
        'textColor': 0xFF0A141E,
        'backgroundColor': 0xFF000000,
        'cardColor': null,
        'widgetsHidden': true,
      });

      await settings.set(defs.screensaverClockStyle, 'flip');
      expect(
        ((await read('getScreensaverAppearance'))['data'] as Map)['cardColor'],
        0xFF141414,
      );

      // Now Playing hides the face.
      nowPlaying = true;
      expect(
        ((await read('getScreensaverAppearance'))['data'] as Map)['night'],
        false,
      );

      // Beside a shared player the face stays in sight, Night mode and all.
      shared = true;
      final beside = (await read('getScreensaverAppearance'))['data'] as Map;
      expect(beside['nowPlayingShared'], true);
      expect(beside['night'], true);
      expect(beside['textColor'], 0xFF0A141E);
    });

    test('tells subscribers when the look changes, once', () async {
      subscribe('screensaver.appearance');
      view.value = 'clock';
      await settle();
      expect(sent.single['event'], 'screensaver.appearance');
      expect(sent.single['payload'], containsPair('night', false));
      sent.clear();

      night.value = true;
      await settle();
      expect(sent.single['payload'], containsPair('night', true));
      expect(sent.single['payload'], containsPair('textColor', 0xFF822222));
      sent.clear();

      await settings.set(defs.screensaverClockNightBgColor, '1,2,3');
      await settle();
      expect(
        sent.single['payload'],
        containsPair('backgroundColor', 0xFF010203),
      );
      sent.clear();

      // A change that leaves the look as it was is not news.
      await settings.set(defs.screensaverClockNightCardColor, '9,9,9');
      await settle();
      expect(sent, isEmpty);

      nowPlaying = true;
      bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: true));
      await settle();
      expect(sent.single['payload'], {
        ...day,
        'nowPlaying': true,
        'time': (sent.single['payload'] as Map)['time'],
      });
      sent.clear();

      nowPlaying = false;
      view.value = null;
      await settle();
      expect(sent.single['payload'], containsPair('view', null));
    });
  });

  group('screensaver tint', () {
    late List<String> tints;
    late bool showing;

    setUp(() async {
      await api.dispose();
      tints = [];
      showing = true;
      final settings = SettingsManager(bus, commands, log);
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        screensaver: PluginScreensaverFeed(
          view: ValueNotifier(null),
          night: ValueNotifier(false),
          nowPlaying: () => false,
          nowPlayingShared: () => false,
          settings: settings,
          setTint: (id, color) {
            if (!showing) return false;
            tints.add('$id ${color.toRadixString(16)}');
            return true;
          },
          clearTint: (id) => tints.add('$id clear'),
        ),
      );
    });

    Future<Map<String, Object?>> tint(Map<String, Object?> params) =>
        read('setScreensaverTint', params: params);

    test('needs the screensaver capability', () async {
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['commands'], isNot(contains('setScreensaverTint')));
      expect((await tint({'color': '#822222'}))['ok'], false);
      expect(tints, isEmpty);
    });

    test('tints the plugin\'s own screensaver and clears with it', () async {
      // A renderer needs no host capability for it, and gets nothing else.
      api.open({
        ...session,
        'capabilities': ['screensaver'],
      });
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['commands'], [
        'getHostApi',
        'setScreensaverTint',
        'clearScreensaverTint',
      ]);
      expect(catalog['events'], isEmpty);
      expect((await read('getScreensaverAppearance'))['ok'], false);
      for (final bad in ['822222', '#82222', '#82222g', '#FF822222', '']) {
        expect((await tint({'color': bad}))['ok'], false, reason: bad);
      }
      expect((await tint({'color': '#822222', 'extra': true}))['ok'], false);
      expect(tints, isEmpty);

      expect((await tint({'color': '#8a2Be2'}))['ok'], true);
      expect(tints, ['example ff8a2be2']);

      showing = false;
      final refused = await tint({'color': '#822222'});
      expect(refused['ok'], false);
      expect(refused['error'], contains('on screen'));

      expect((await read('clearScreensaverTint'))['ok'], true);
      expect(tints.last, 'example clear');

      // A session that ends takes its tint with it.
      tints.clear();
      api.close(session);
      expect(tints, ['example clear']);
    });
  });

  test('screensaver.slide reaches the plugin asked for, once per step', () async {
    api.open({
      ...session,
      'capabilities': ['host.read', 'screensaver'],
    });
    const other = {'id': 'other', 'session': 'two'};
    api.open({
      ...other,
      'capabilities': ['host.read', 'screensaver'],
    });
    final id = session['id'] as String;
    expect(api.stepScreensaver(id, 1), isFalse);
    for (final s in [session, other]) {
      api.subscription({
        ...s,
        'event': 'screensaver.slide',
        'subscribed': true,
      });
    }
    // Quick presses are not merged into one.
    expect(api.stepScreensaver(id, 1), isTrue);
    expect(api.stepScreensaver(id, 1), isTrue);
    expect(api.stepScreensaver(id, -1), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sent.map((e) => (e['id'], e['event'])).toSet(), {
      (id, 'screensaver.slide'),
    });
    expect(sent.map((e) => (e['payload'] as Map)['direction']), [
      'next',
      'next',
      'previous',
    ]);
    api.subscription({
      ...session,
      'event': 'screensaver.slide',
      'subscribed': false,
    });
    expect(api.stepScreensaver(id, 1), isFalse);
    expect(api.stepScreensaver('missing', 1), isFalse);
  });

  group('Home Assistant access', () {
    late _FakeHa ha;
    late PluginHostApi haApi;
    const haSession = {'id': 'ha-plugin', 'session': 'two'};

    setUp(() {
      ha = _FakeHa();
      haApi = PluginHostApi(commands, bus, (event) async {
        sent.add(event);
      }, ha: ha);
      haApi.open({
        ...haSession,
        'capabilities': ['ha'],
      });
      haApi.open({
        ...session,
        'capabilities': ['host.read'],
      });
    });

    tearDown(() => haApi.dispose());

    test('needs the ha capability', () async {
      final refused = await haApi.haCall({
        ...session,
        'message': {'type': 'call_service'},
      });
      expect(refused['ok'], false);
      expect((refused['data'] as Map)['code'], 'not_allowed');
      expect(ha.calls, isEmpty);
      final ok = await haApi.haCall({
        ...haSession,
        'message': {'type': 'call_service', 'domain': 'light'},
      });
      expect(ok, {
        'ok': true,
        'data': {'done': true},
      });
      expect(ha.calls.single.$1, 'ha-plugin:two');
      expect(ha.calls.single.$2, {'type': 'call_service', 'domain': 'light'});
    });

    test("errors keep Home Assistant's code and message", () async {
      ha.answer = {
        'ok': false,
        'error': {'code': 'service_not_found', 'message': 'Not found'},
      };
      expect(
        await haApi.haCall({
          ...haSession,
          'message': {'type': 'call_service'},
        }),
        {
          'ok': false,
          'error': 'service_not_found: Not found',
          'data': {'code': 'service_not_found', 'message': 'Not found'},
        },
      );
    });

    test('subscription events arrive in order, none merged', () async {
      expect(
        (await haApi.haSubscribe({
          ...haSession,
          'key': 'door',
          'message': {'type': 'subscribe_trigger'},
        }))['ok'],
        true,
      );
      for (var i = 0; i < 3; i++) {
        ha.emit!('ha-plugin:two', 'door', {
          'type': 'event',
          'event': {'n': i},
        });
      }
      // Another session's owner hears nothing here.
      ha.emit!('example:one', 'door', {'type': 'event'});
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.map((e) => e['event']), [
        'ha.subscription.door',
        'ha.subscription.door',
        'ha.subscription.door',
      ]);
      expect(sent.map((e) => ((e['payload'] as Map)['event'] as Map)['n']), [
        0,
        1,
        2,
      ]);
      expect(sent.every((e) => e['session'] == 'two'), true);
    });

    test('a slow plugin hears how many events it missed', () async {
      for (var i = 0; i < 70; i++) {
        ha.emit!('ha-plugin:two', 'busy', {'type': 'event', 'event': i});
      }
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, hasLength(65));
      expect(sent.last['payload'], containsPair('type', 'overflow'));
      expect(sent.last['payload'], containsPair('dropped', 6));
    });

    test('unsubscribing drops queued events and the end of a session '
        'releases everything', () async {
      ha.emit!('ha-plugin:two', 'door', {'type': 'event'});
      haApi.haUnsubscribe({...haSession, 'key': 'door'});
      expect(ha.unsubscribed, [('ha-plugin:two', 'door')]);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, isEmpty);
      haApi.close(haSession);
      expect(ha.released, ['ha-plugin:two']);
    });

    test('getHostApi lists the capability', () async {
      haApi.open({
        ...haSession,
        'capabilities': ['ha', 'host.read'],
      });
      final api = await haApi.execute({
        ...haSession,
        'command': 'getHostApi',
        'arguments': const {},
      });
      final data = api['data'] as Map;
      expect(data['capabilities'], ['host.read', 'ha']);
      expect(data['haSubscriptions'], {
        'eventPrefix': 'ha.subscription.',
        'maxSubscriptions': 16,
      });
    });
  });

  group('Music Assistant access', () {
    late _FakeMa ma;
    late PluginHostApi maApi;
    const maSession = {'id': 'ma-plugin', 'session': 'three'};

    setUp(() {
      ma = _FakeMa();
      maApi = PluginHostApi(commands, bus, (event) async {
        sent.add(event);
      }, ma: ma);
      maApi.open({
        ...maSession,
        'capabilities': ['ma'],
      });
      maApi.open({
        ...session,
        'capabilities': ['host.read', 'ha'],
      });
    });

    tearDown(() => maApi.dispose());

    test('needs the ma capability', () async {
      final refused = await maApi.maCall({
        ...session,
        'command': 'players/all',
        'args': const {},
      });
      expect(refused['ok'], false);
      expect((refused['data'] as Map)['code'], 'not_allowed');
      expect(ma.calls, isEmpty);
      final ok = await maApi.maCall({
        ...maSession,
        'command': 'players/all',
        'args': {'limit': 5},
      });
      expect(ok, {
        'ok': true,
        'data': [
          {'player_id': 'p1'},
        ],
      });
      expect(ma.calls.single.$1, 'ma-plugin:three');
      expect(ma.calls.single.$2, 'players/all');
      expect(ma.calls.single.$3, {'limit': 5});
      final malformed = await maApi.maCall({
        ...maSession,
        'command': 'players/all',
        'args': 'x',
      });
      expect((malformed['data'] as Map)['code'], 'invalid_message');
    });

    test("errors keep Music Assistant's code and message", () async {
      ma.answer = {
        'ok': false,
        'error': {'code': '22', 'message': 'Insufficient permissions'},
      };
      expect(
        await maApi.maCall({
          ...maSession,
          'command': 'music/library/remove_item',
          'args': const {},
        }),
        {
          'ok': false,
          'error': '22: Insufficient permissions',
          'data': {'code': '22', 'message': 'Insufficient permissions'},
        },
      );
    });

    test('events arrive in order under their key', () async {
      expect(
        (await maApi.maSubscribe({
          ...maSession,
          'key': 'queue',
          'filter': {
            'events': ['queue_updated'],
          },
        }))['ok'],
        true,
      );
      expect(ma.subscribed.single.$3, {
        'events': ['queue_updated'],
      });
      for (var i = 0; i < 3; i++) {
        ma.emit!('ma-plugin:three', 'queue', {
          'type': 'event',
          'event': 'queue_updated',
          'data': {'n': i},
        });
      }
      ma.emit!('example:one', 'queue', {'type': 'event'});
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.map((e) => e['event']), [
        'ma.subscription.queue',
        'ma.subscription.queue',
        'ma.subscription.queue',
      ]);
      expect(sent.map((e) => ((e['payload'] as Map)['data'] as Map)['n']), [
        0,
        1,
        2,
      ]);
      expect(sent.every((e) => e['session'] == 'three'), true);
    });

    test('unsubscribing drops queued events and the end of a session '
        'releases everything', () async {
      ma.emit!('ma-plugin:three', 'queue', {'type': 'event'});
      maApi.maUnsubscribe({...maSession, 'key': 'queue'});
      expect(ma.unsubscribed, [('ma-plugin:three', 'queue')]);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, isEmpty);
      maApi.close(maSession);
      expect(ma.released, ['ma-plugin:three']);
    });

    test('getHostApi lists the capability', () async {
      final api = await maApi.execute({
        ...maSession,
        'command': 'getHostApi',
        'arguments': const {},
      });
      final data = api['data'] as Map;
      expect(data['capabilities'], ['ma']);
      expect(data['maSubscriptions'], {
        'eventPrefix': 'ma.subscription.',
        'maxSubscriptions': 16,
      });
      expect(data['haSubscriptions'], isNull);
    });
  });

  group('Sendspin player (issue #1053)', () {
    const player = {
      'enabled': true,
      'running': true,
      'connected': true,
      'playing': true,
      'clientId': 'f00d',
      'playerName': 'Kitchen Tablet',
      'serverName': 'Music Assistant',
      'maConfigured': true,
      'maPlayerId': 'f00d',
      'maServerId': 'abc123',
      'maServerName': 'Home',
      'maServerVersion': '2.10.2',
    };

    test('getSendspinPlayer reads the identity and nothing else', () async {
      register('sendspinPlayer', (_) async {
        return const CommandResult.ok({...player, 'token': 'secret'});
      });
      final result = await read('getSendspinPlayer');
      expect(result['ok'], true);
      expect(result['data'], player);
      expect(executed, ['sendspinPlayer']);
    });

    test('sendspin.player follows the identity', () async {
      subscribe('sendspin.player');
      bus.publish(SendspinPlayerChanged({...player, 'connected': false}));
      bus.publish(const SendspinPlayerChanged(player));
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'sendspin.player');
      expect(sent.single['payload'], {
        ...player,
        'time': (sent.single['payload'] as Map)['time'],
      });
    });
  });

  test('a plugin reads what its cards are set to', () async {
    PluginCard card(String plugin, String key) => PluginCard.fromManifest(
      plugin,
      {
        'key': key,
        'name': 'List',
        'settings': [
          {
            'key': 'entity',
            'type': 'entity',
            'name': 'Entity',
            'domains': ['todo'],
          },
          {'key': 'done', 'type': 'switch', 'name': 'Done', 'default': false},
          {'key': 'title', 'type': 'text', 'name': 'Title'},
        ],
      },
      const {'type': 'text', 'text': 'x'},
    )!;
    final list = card('example', 'list'), meter = card('example', 'meter');
    final theirs = card('other', 'list');
    dashboardPluginCards.replaceAll({
      list.type: list,
      meter.type: meter,
      theirs.type: theirs,
    });
    addTearDown(() {
      dashboardPluginCards.replaceAll(const {});
      pluginCardPresence.setCards(const {});
    });
    // No card on a dashboard yet: each of its cards has none to name.
    expect((await read('getCardSettings'))['data'], {
      'cards': {'list': <Object?>[], 'meter': <Object?>[]},
    });
    subscribe('cards.settings');
    pluginCardPresence.setCards({
      list.type: [
        {
          'type': list.type,
          'entity': 'todo.chores',
          'title': 'Chores',
          // What belongs to the dashboard is none of the plugin's.
          'grid_options': {'columns': 12, 'rows': 'auto'},
          'tap_action': {'action': 'none'},
          'visibility': [
            {'condition': 'state', 'entity': 'person.sam', 'state': 'home'},
          ],
        },
        {'type': list.type, 'entity': 'todo.shopping', 'done': true},
      ],
      theirs.type: [
        {'type': theirs.type, 'entity': 'todo.secret'},
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    // The event names no settings: the plugin reads them again.
    expect(sent.single['event'], 'cards.settings');
    expect((sent.single['payload'] as Map).keys, ['time']);
    expect((await read('getCardSettings'))['data'], {
      'cards': {
        // Each setting as the card's template reads it, defaults included.
        'list': [
          {'entity': 'todo.chores', 'done': false, 'title': 'Chores'},
          {'entity': 'todo.shopping', 'done': true},
        ],
        'meter': <Object?>[],
      },
    });
    sent.clear();
    // The same cards again, and another plugin's card set to something
    // else, are no news.
    pluginCardPresence.setCards({
      list.type: [
        {'type': list.type, 'entity': 'todo.chores', 'title': 'Chores'},
        {'type': list.type, 'entity': 'todo.shopping', 'done': true},
      ],
      theirs.type: [
        {'type': theirs.type, 'entity': 'todo.other'},
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(sent, isEmpty);
    // A card set to another list is.
    pluginCardPresence.setCards({
      list.type: [
        {'type': list.type, 'entity': 'todo.garden', 'title': 'Chores'},
        {'type': list.type, 'entity': 'todo.shopping', 'done': true},
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(sent.single['event'], 'cards.settings');
    final cards =
        ((await read('getCardSettings'))['data'] as Map)['cards'] as Map;
    expect((cards['list'] as List).first, {
      'entity': 'todo.garden',
      'done': false,
      'title': 'Chores',
    });
    // The counts follow the same cards.
    expect(((await read('getCardState'))['data'] as Map)['placed'], 2);
  });

  test('a plugin hears where its cards are', () async {
    final holder = Object(), other = Object();
    addTearDown(() {
      pluginCardPresence
        ..shown(holder, 'plugin:example/meter', false)
        ..shown(other, 'plugin:example/meter', false)
        ..setCards(const {});
    });
    expect((await read('getCardState'))['data'], {
      'placed': 0,
      'shown': 0,
      'cards': <String, Object?>{},
    });
    subscribe('dashboard.cards');
    // On a dashboard, then on screen twice, then off it again.
    pluginCardPresence.setCards({
      'plugin:example/meter': [{}, {}],
      'plugin:other/clock': [{}],
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(sent.single['event'], 'dashboard.cards');
    expect((sent.single['payload'] as Map)['placed'], 2);
    expect((sent.single['payload'] as Map)['shown'], 0);
    sent.clear();
    pluginCardPresence
      ..shown(holder, 'plugin:example/meter', true)
      ..shown(other, 'plugin:example/meter', true);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect((sent.single['payload'] as Map)['cards'], {
      'meter': {'placed': 2, 'shown': 2},
    });
    sent.clear();
    // Another plugin's cards are none of its business.
    pluginCardPresence.setCards({
      'plugin:example/meter': [{}, {}],
      'plugin:other/clock': [{}, {}, {}],
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(sent, isEmpty);
    pluginCardPresence
      ..shown(holder, 'plugin:example/meter', false)
      ..shown(other, 'plugin:example/meter', false);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect((sent.single['payload'] as Map)['shown'], 0);
    expect((await read('getCardState'))['data'], {
      'placed': 2,
      'shown': 0,
      'cards': {
        'meter': {'placed': 2, 'shown': 0},
      },
    });
  });

  group('Now playing and the queue', () {
    late _Player player;

    setUp(() async {
      await api.dispose();
      player = _Player();
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        player: player,
      );
      api.open({
        ...session,
        'capabilities': ['host.read', 'host.control'],
      });
    });

    test('getNowPlaying reads what plays, without the artwork URL', () async {
      var now = (await read('getNowPlaying'))['data'] as Map;
      expect(now['active'], isFalse);
      expect(now['title'], isNull);
      expect(now['playerName'], isNull);
      final at = DateTime.now().millisecondsSinceEpoch;
      player.nowPlaying.value = {
        'title': 'Teardrop',
        'artist': 'Massive Attack',
        'artworkUrl': 'https://ha.local/api/media_player_proxy/x?token=secret',
        'playing': false,
        'positionMs': 60000,
        'durationMs': 330000,
        'receivedAt': at,
        'supportedCommands': ['play', 'pause', 'volume'],
      };
      now = (await read('getNowPlaying'))['data'] as Map;
      expect(now, {
        'active': true,
        'playing': false,
        'title': 'Teardrop',
        'artist': 'Massive Attack',
        'album': null,
        'artwork': true,
        'positionMs': 60000,
        'durationMs': 330000,
        'volume': 40,
        'muted': false,
        'playerName': 'Living room',
        'commands': ['play', 'pause', 'volume'],
      });
      expect(jsonEncode(now), isNot(contains('secret')));
      // The artwork itself, by the bytes.
      final art = (await read('getPlayerArtwork'))['data'] as Map;
      expect(base64Decode(art['data'] as String), [1, 2, 3]);
      expect(player.artworkAsked.single, contains('token=secret'));
    });

    test('player.state fires on a change, not on each report', () async {
      subscribe('player.state');
      final at = DateTime.now().millisecondsSinceEpoch;
      Map<String, Object?> track(int position, int receivedAt) => {
        'title': 'Teardrop',
        'playing': true,
        'positionMs': position,
        'durationMs': 330000,
        'receivedAt': receivedAt,
      };
      player.nowPlaying.value = track(60000, at);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'player.state');
      expect((sent.single['payload'] as Map)['title'], 'Teardrop');
      sent.clear();
      // A report a second on that matches the time passing sends nothing.
      player.nowPlaying.value = track(61000, at + 1000);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, isEmpty);
      // A seek does.
      player.nowPlaying.value = track(200000, at + 1000);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'player.state');
      sent.clear();
      // So does a pause.
      player.nowPlaying.value = {...track(200000, at), 'playing': false};
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect((sent.single['payload'] as Map)['playing'], isFalse);
    });

    test('the queue is read, held while followed and played from', () async {
      player.queue.value = [
        {'id': 'a', 'title': 'Before', 'played': true},
        {
          'id': 'b',
          'title': 'Teardrop',
          'artist': 'Massive Attack',
          'durationMs': 330000,
          'artworkUrl': 'https://ma.local/b.jpg',
          'current': true,
        },
        {'id': 'c', 'title': 'Angel', 'artist': ''},
      ];
      player.queueUpNext.value = 1;
      final queue = (await read('getPlayerQueue'))['data'] as Map;
      expect(queue['available'], isTrue);
      expect(queue['upNext'], 1);
      expect(queue['items'], [
        {
          'id': 'b',
          'title': 'Teardrop',
          'artist': 'Massive Attack',
          'durationMs': 330000,
          'current': true,
          'artwork': true,
        },
        {
          'id': 'c',
          'title': 'Angel',
          'artist': null,
          'durationMs': null,
          'current': false,
          'artwork': false,
        },
      ]);
      final art = await read('getPlayerArtwork', params: {'id': 'b'});
      expect(art['ok'], isTrue);
      expect(player.artworkAsked.last, 'https://ma.local/b.jpg');
      expect(
        (await read('getPlayerArtwork', params: {'id': 'c'}))['ok'],
        false,
      );
      // Following the queue holds it fetched until the plugin lets go.
      subscribe('player.queue');
      expect(player.holders, hasLength(1));
      player.queueUpNext.value = 0;
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'player.queue');
      expect((sent.single['payload'] as Map)['upNext'], 0);
      subscribe('player.queue', subscribed: false);
      expect(player.holders, isEmpty);
      subscribe('player.queue');
      api.close(session);
      expect(player.holders, isEmpty);
    });

    test('the player controls need host.control and a player', () async {
      api.open({
        'id': 'reader',
        'session': 'r',
        'capabilities': ['host.read'],
      });
      final denied = await api.execute({
        'id': 'reader',
        'session': 'r',
        'command': 'playQueueItem',
        'arguments': {'id': 'c'},
      });
      expect(denied['ok'], isFalse);
      expect((await read('playQueueItem', params: {'id': 'c'}))['ok'], true);
      expect(player.played, ['c']);
      // Nothing plays: no volume to set or mute to flip.
      expect(
        (await read('setPlayerVolume', params: {'percent': '30'}))['ok'],
        isFalse,
      );
      player.nowPlaying.value = {'title': 'Angel', 'playing': true};
      expect(
        (await read('setPlayerVolume', params: {'percent': '30'}))['ok'],
        isTrue,
      );
      expect(player.volumes, [30]);
      expect(
        (await read('setPlayerVolume', params: {'percent': '130'}))['ok'],
        isFalse,
      );
      expect(
        (await read('setPlayerMuted', params: {'muted': true}))['ok'],
        isTrue,
      );
      expect(player.muted, isTrue);
      await read('setPlayerMuted', params: {'muted': false});
      expect(player.muted, isFalse);
      // Each call sets the state asked for, whatever the player reported.
      expect(player.mutes, [true, false]);
    });
  });

  group('Navigation view (issue #1366)', () {
    test('getNavigationView reads the view on screen', () async {
      expect((await read('getNavigationView'))['data'], {
        'mode': 'compass',
        'view': 'dashboard',
        'type': 'webview',
        'id': null,
        'dialog': null,
        'nowPlayingLayout': null,
        'nowPlayingPanel': null,
        'nowPlayingSide': null,
        'nowPlayingControls': null,
      });
      bus.publish(
        const NavigationViewChanged(
          mode: 'compass',
          view: 'dashboard',
          type: 'native',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect((await read('getNavigationView'))['data'], {
        'mode': 'compass',
        'view': 'dashboard',
        'type': 'native',
        'id': null,
        'dialog': null,
        'nowPlayingLayout': null,
        'nowPlayingPanel': null,
        'nowPlayingSide': null,
        'nowPlayingControls': null,
      });
      bus.publish(
        const NavigationViewChanged(mode: 'compass', view: 'camera', id: 'a1'),
      );
      await Future<void>.delayed(Duration.zero);
      expect((await read('getNavigationView'))['data'], {
        'mode': 'compass',
        'view': 'camera',
        'type': null,
        'id': 'a1',
        'dialog': null,
        'nowPlayingLayout': null,
        'nowPlayingPanel': null,
        'nowPlayingSide': null,
        'nowPlayingControls': null,
      });
      expect(executed, isEmpty);
    });

    test('navigation.view follows the view', () async {
      subscribe('navigation.view');
      bus.publish(
        const NavigationViewChanged(
          mode: 'compass',
          view: 'dashboard',
          type: 'native',
          dialog: 'popup',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'navigation.view');
      expect(sent.single['payload'], {
        'mode': 'compass',
        'view': 'dashboard',
        'type': 'native',
        'id': null,
        'dialog': 'popup',
        'nowPlayingLayout': null,
        'nowPlayingPanel': null,
        'nowPlayingSide': null,
        'nowPlayingControls': null,
        'time': (sent.single['payload'] as Map)['time'],
      });
    });

    // How Now Playing is drawn (issue #1893).
    test('navigation.view carries how Now Playing is drawn', () async {
      subscribe('navigation.view');
      const layout = NowPlayingLayout(
        layout: 'vertical',
        panel: 'lyrics',
        side: 'bottom',
        controls: true,
      );
      bus.publish(
        const NavigationViewChanged(
          mode: 'compass',
          view: 'now_playing',
          nowPlaying: layout,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 180));
      const drawn = {
        'mode': 'compass',
        'view': 'now_playing',
        'type': null,
        'id': null,
        'dialog': null,
        'nowPlayingLayout': 'vertical',
        'nowPlayingPanel': 'lyrics',
        'nowPlayingSide': 'bottom',
        'nowPlayingControls': true,
      };
      expect(sent.single['event'], 'navigation.view');
      expect(sent.single['payload'], {
        ...drawn,
        'time': (sent.single['payload'] as Map)['time'],
      });
      expect((await read('getNavigationView'))['data'], drawn);
    });
  });

  group('Voice skins (issue #1027)', () {
    late SettingsManager settings;
    late ValueNotifier<AssistView> view;
    late ValueNotifier<double> level;
    String? companionState;

    const answering = AssistView(
      phase: AssistPhase.speaking,
      command: 'turn on the lights',
      answer: 'Turned on the lights',
      tools: ['Turn on'],
    );

    setUp(() async {
      await api.dispose();
      SharedPreferences.setMockInitialValues({});
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      view = ValueNotifier(AssistView.hidden);
      level = ValueNotifier(0);
      companionState = null;
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        voice: PluginVoiceFeed(
          view: view,
          level: level,
          settings: settings,
          companionState: () => companionState,
        ),
      );
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
    });

    Future<void> settle([int ms = 150]) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    test('the conversation text needs its own capability', () async {
      final plain = (await read('getHostApi'))['data'] as Map;
      expect(plain['commands'], isNot(contains('getVoiceText')));
      expect(plain['events'], isNot(contains('voice.text')));
      expect((await read('getVoiceText'))['ok'], false);
      subscribe('voice.text');
      view.value = answering;
      await settle();
      expect(sent, isEmpty);

      api.open({
        ...session,
        'capabilities': ['host.read', 'voice.text'],
      });
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['capabilities'], ['host.read', 'voice.text']);
      expect(catalog['commands'], contains('getVoiceText'));
      expect(catalog['events'], contains('voice.text'));
      expect((await read('getVoiceText'))['data'], {
        'command': 'turn on the lights',
        'answer': 'Turned on the lights',
        'tools': ['Turn on'],
        'streaming': false,
        'announcement': false,
      });

      // Without host.read the capability opens nothing.
      api.open({
        ...session,
        'capabilities': ['host.control', 'voice.text'],
      });
      expect((await read('getVoiceText'))['ok'], false);
    });

    test('the text follows the Conversation settings', () async {
      api.open({
        ...session,
        'capabilities': ['host.read', 'voice.text'],
      });
      subscribe('voice.text');
      view.value = answering;
      await settle();
      expect(sent.single['event'], 'voice.text');
      expect(
        sent.single['payload'],
        containsPair('answer', 'Turned on the lights'),
      );
      sent.clear();

      await settings.set(defs.voiceShowCommand, false);
      await settings.set(defs.voiceShowTools, false);
      await settle();
      final payload = sent.single['payload'] as Map;
      expect(payload['command'], '');
      expect(payload['tools'], isEmpty);
      expect(payload['answer'], 'Turned on the lights');
      sent.clear();

      await settings.set(defs.voiceShowAnswer, false);
      expect((await read('getVoiceText'))['data'], {
        'command': '',
        'answer': '',
        'tools': <String>[],
        'streaming': false,
        'announcement': false,
      });

      // Nothing new to say: no event.
      view.value = answering.copyWith(command: 'something else');
      await settle();
      expect(sent.where((e) => e['event'] == 'voice.text'), hasLength(1));
      expect((sent.last['payload'] as Map)['answer'], '');
      sent.clear();
      view.value = answering.copyWith(command: 'another thing');
      await settle();
      expect(sent, isEmpty);
    });

    test('the voice level follows the bar and goes out quickly', () async {
      subscribe('voice.level');
      view.value = const AssistView(phase: AssistPhase.listening);
      level.value = 0.4;
      await settle(70);
      expect(sent.single['event'], 'voice.level');
      expect((sent.single['payload'] as Map)['level'], 0.4);
      sent.clear();

      // Thinking, the bar rests, and so does the level.
      view.value = const AssistView(phase: AssistPhase.thinking);
      level.value = 0.8;
      await settle(70);
      expect((sent.single['payload'] as Map)['level'], 0);
      sent.clear();

      view.value = const AssistView(phase: AssistPhase.speaking);
      level.value = 2;
      await settle(70);
      expect((sent.last['payload'] as Map)['level'], 1);
      sent.clear();

      view.value = AssistView.hidden;
      await settle(70);
      expect((sent.single['payload'] as Map)['level'], 0);
    });

    test('a plugin hears whether its skin is picked', () async {
      register(
        'voiceStatus',
        (_) async => const CommandResult.ok({'enabled': true, 'state': 'idle'}),
      );
      expect((await read('getVoiceState'))['data'], {
        'enabled': true,
        'state': 'idle',
        'companion': false,
        'assistant': null,
        'skinSelected': false,
        'overlay': 'hidden',
      });
      subscribe('voice.skin');
      await settings.set(defs.voiceSkin, 'plugin:example');
      await settle();
      expect(sent.single['event'], 'voice.skin');
      expect((sent.single['payload'] as Map)['selected'], true);
      expect(
        ((await read('getVoiceState'))['data'] as Map)['skinSelected'],
        true,
      );
      sent.clear();
      await settings.set(defs.voiceSkin, 'plugin:another');
      await settle();
      expect((sent.single['payload'] as Map)['selected'], false);
    });

    test('a skin picked for Assistant 2 draws only its turns', () async {
      register(
        'voiceStatus',
        (_) async => const CommandResult.ok({'enabled': true, 'state': 'idle'}),
      );
      subscribe('voice.skin');
      subscribe('voice.overlay');
      await settings.set(defs.voiceSkin2, 'plugin:example');
      await settle();
      // Nothing shows: picked for either assistant reads as selected.
      expect((sent.single['payload'] as Map)['selected'], true);
      sent.clear();

      view.value = const AssistView(phase: AssistPhase.listening);
      await settle();
      expect(sent.map((e) => e['event']), ['voice.skin', 'voice.overlay']);
      expect((sent.first['payload'] as Map)['selected'], false);
      expect(
        ((await read('getVoiceState'))['data'] as Map)['skinSelected'],
        false,
      );
      view.value = AssistView.hidden;
      await settle();
      sent.clear();

      // Assistant 2's turn: selected before the overlay shows.
      view.value = const AssistView(phase: AssistPhase.listening, assistant: 2);
      await settle();
      expect(sent.map((e) => e['event']), ['voice.overlay']);
      expect(
        ((await read('getVoiceState'))['data'] as Map)['skinSelected'],
        true,
      );
    });

    test('a skin follows the Appearance settings', () async {
      expect((await read('getVoiceAppearance'))['data'], {
        'theme': 'auto',
        'background': null,
        'textScale': 1.0,
        'reactive': true,
      });
      subscribe('voice.appearance');
      await settings.set(defs.voiceBackgroundOpacity, 40);
      await settings.set(defs.voiceTextScale, 150);
      await settings.set(defs.voiceTheme, 'dark');
      await settle();
      expect(sent.single['event'], 'voice.appearance');
      expect(sent.single['payload'], containsPair('background', 0.4));
      expect(sent.single['payload'], containsPair('textScale', 1.5));
      expect(sent.single['payload'], containsPair('theme', 'dark'));
      sent.clear();

      // With the reactive bar off, the level holds at 0.
      subscribe('voice.level');
      view.value = const AssistView(phase: AssistPhase.listening);
      level.value = 0.6;
      await settle(70);
      expect((sent.last['payload'] as Map)['level'], 0.6);
      sent.clear();
      await settings.set(defs.voiceReactiveBar, false);
      await settle();
      expect(
        sent.firstWhere((e) => e['event'] == 'voice.appearance')['payload'],
        containsPair('reactive', false),
      );
      expect(
        (sent.firstWhere((e) => e['event'] == 'voice.level')['payload']
            as Map)['level'],
        0,
      );
      sent.clear();
      level.value = 0.9;
      await settle(70);
      expect(sent, isEmpty);
    });

    test('voice.state follows the turn a companion screen shows '
        '(issue #2112)', () async {
      // Its own Voice Satellite is off and idle throughout.
      register(
        'voiceStatus',
        (_) async =>
            const CommandResult.ok({'enabled': false, 'state': 'idle'}),
      );
      Future<Map> state() async => (await read('getVoiceState'))['data'] as Map;
      companionState = 'idle';
      expect(await state(), {
        'enabled': false,
        'state': 'idle',
        'companion': true,
        'assistant': null,
        'skinSelected': false,
        'overlay': 'hidden',
      });
      subscribe('voice.state');
      subscribe('voice.overlay');

      companionState = 'listening';
      view.value = const AssistView(phase: AssistPhase.listening);
      await settle();
      // The overlay first, as with a turn of the kiosk's own.
      expect(sent.map((e) => e['event']), ['voice.overlay', 'voice.state']);
      expect(sent.last['payload'], containsPair('state', 'listening'));
      expect(sent.last['payload'], containsPair('companion', true));
      expect(sent.last['payload'], containsPair('assistant', 1));
      expect(await state(), containsPair('state', 'listening'));
      expect(await state(), containsPair('assistant', 1));
      sent.clear();

      // The words change, the state does not: no event.
      view.value = const AssistView(
        phase: AssistPhase.listening,
        command: 'turn on',
      );
      await settle();
      expect(sent, isEmpty);

      for (final (next, phase) in [
        ('processing', AssistPhase.thinking),
        ('responding', AssistPhase.speaking),
      ]) {
        companionState = next;
        view.value = AssistView(phase: phase);
        await settle();
        expect(sent.single['event'], 'voice.state');
        expect(sent.single['payload'], containsPair('state', next));
        sent.clear();
      }

      // Companion screen mode turned off mid turn: the turn ends here.
      companionState = null;
      view.value = AssistView.hidden;
      await settle();
      expect(sent.map((e) => e['event']), ['voice.overlay', 'voice.state']);
      expect(sent.last['payload'], containsPair('state', 'idle'));
      expect(sent.last['payload'], containsPair('companion', false));
      expect(await state(), containsPair('companion', false));
    });

    test('a plugin hears when the overlay shows, idle or not', () async {
      register(
        'voiceStatus',
        (_) async => const CommandResult.ok({'enabled': true, 'state': 'idle'}),
      );
      subscribe('voice.overlay');
      // A preview: nothing listens or speaks, and the overlay shows.
      view.value = answering.copyWith(lingering: true);
      await settle();
      expect(sent.single['event'], 'voice.overlay');
      expect((sent.single['payload'] as Map)['overlay'], 'full');
      expect(((await read('getVoiceState'))['data'] as Map)['overlay'], 'full');
      sent.clear();
      view.value = answering.copyWith(docked: true);
      await settle();
      expect((sent.single['payload'] as Map)['overlay'], 'docked');
      sent.clear();
      view.value = AssistView.hidden;
      await settle();
      expect((sent.single['payload'] as Map)['overlay'], 'hidden');
    });

    test(
      'getVoiceProfile and voice.profile expose configured providers, voices and wake words without secrets (issue #2189)',
      () async {
        await settings.set(defs.voiceEnabled, true);
        await settings.set(
          defs.voiceWakeWords,
          jsonEncode(['ok_nabu', 'hey_jarvis']),
        );
        await settings.set(defs.voiceHaWakeWord, 'Okay Nabu');
        await settings.set(defs.voiceHaWakeWord2, 'Hey Jarvis');
        await settings.set(defs.voiceRealtimeGeminiApiKey, 'super-secret-key');
        await settings.set(
          defs.voiceRealtimeGeminiEndpoint,
          'wss://relay.internal/live',
        );
        await settings.set(
          defs.voiceRealtimeInstructions,
          'Top secret instructions',
        );
        await settings.set(defs.voiceRealtimeGeminiVoice, 'Aoede');

        // Unvalidated realtime provider falls back to assist.
        await settings.set(defs.voiceEngine1, 'gemini');
        final before = (await read('getVoiceProfile'))['data'] as Map;
        final beforeSlots = before['assistants'] as List;
        expect((beforeSlots[0] as Map)['provider'], 'assist');
        expect((beforeSlots[0] as Map)['voice'], isNull);

        subscribe('voice.profile');
        sent.clear();

        // Validate Gemini on slot 1 and Vercel with a Gemini model on slot 2.
        final geminiSig = sha256Of([
          'gemini',
          'wss://relay.internal/live',
          'super-secret-key',
        ]);
        await settings.set(defs.voiceRealtimeGeminiValidated, geminiSig);
        await settings.set(defs.voiceRealtimeVercelApiKey, 'vercel-secret');
        await settings.set(
          defs.voiceRealtimeVercelModel,
          'google/gemini-2.5-flash',
        );
        await settings.set(
          defs.voiceRealtimeVercelValidated,
          sha256Of(['vercel', '', 'vercel-secret']),
        );
        await settings.set(defs.voiceEngine2, 'vercel');
        await settle();

        expect(sent.map((e) => e['event']), ['voice.profile']);
        final payload = sent.single['payload'] as Map;
        expect(payload.toString(), isNot(contains('super-secret-key')));
        expect(payload.toString(), isNot(contains('vercel-secret')));
        expect(payload.toString(), isNot(contains('relay.internal')));
        expect(payload.toString(), isNot(contains('Top secret')));

        final profile = (await read('getVoiceProfile'))['data'] as Map;
        expect(profile['enabled'], true);
        expect(profile['assistants'], [
          {
            'slot': 1,
            'provider': 'gemini',
            'family': 'gemini',
            'voice': 'Aoede',
            'wakeWord': {'model': 'ok_nabu', 'phrase': 'Okay Nabu'},
          },
          {
            'slot': 2,
            'provider': 'vercel',
            'family': 'gemini',
            'voice': 'Puck',
            'wakeWord': {'model': 'hey_jarvis', 'phrase': 'Hey Jarvis'},
          },
        ]);
      },
    );

    test(
      'voice.speak stands on its own, scopes ordered events to the caller, enforces rate limits and cancels on session close (issue #2189)',
      () async {
        final spoken = <Map<String, Object?>>[];
        final canceled = <(String, String?)>[];
        var seq = 0;
        await api.dispose();
        api = PluginHostApi(
          commands,
          bus,
          (event) async => sent.add(event),
          voice: PluginVoiceFeed(
            view: view,
            level: level,
            settings: settings,
            speak: ({
              required owner,
              required text,
              assistant = 1,
              chime = false,
              overlay = false,
            }) async {
              final id = 'speech_${++seq}';
              spoken.add({
                'owner': owner,
                'id': id,
                'text': text,
                'assistant': assistant,
                'chime': chime,
                'overlay': overlay,
              });
              return CommandResult.ok({'id': id, 'assistant': assistant});
            },
            cancelSpeech: (owner, {id}) {
              canceled.add((owner, id));
              return true;
            },
          ),
        );

        // Plain host.control does not grant speak.
        api.open({
          ...session,
          'capabilities': ['host.control'],
        });
        expect(
          (await read('speak', params: {'text': 'Hello'}))['ok'],
          false,
        );

        // voice.speak works standalone without host.read or host.control.
        api.open({
          ...session,
          'capabilities': ['voice.speak'],
        });
        api.open({
          'id': 'other',
          'session': 'two',
          'capabilities': ['voice.speak'],
        });
        final catalog = (await read('getHostApi'))['data'] as Map;
        expect(catalog['capabilities'], ['voice.speak']);
        expect(catalog['commands'], ['getHostApi', 'speak', 'cancelSpeech']);
        expect(catalog['events'], ['voice.speech']);

        subscribe('voice.speech');
        api.subscription({
          'id': 'other',
          'session': 'two',
          'event': 'voice.speech',
          'subscribed': true,
        });

        // Argument validation rejects empty text, oversized text and invalid slots.
        for (final bad in <Map<String, Object?>>[
          {},
          {'text': '   '},
          {'text': 'x' * 501},
          {'text': 'Hi', 'assistant': '3'},
          {'text': 'Hi', 'assistant': 2},
          {'text': 'Hi', 'chime': 'true'},
          {'text': 'Hi', 'extra': true},
        ]) {
          expect((await read('speak', params: bad))['ok'], false);
        }

        final res = await read(
          'speak',
          params: {
            'text': '  Waste collection tomorrow  ',
            'assistant': '2',
            'chime': true,
            'overlay': false,
          },
        );
        expect(res['ok'], true);
        expect(res['data'], {'id': 'speech_1', 'assistant': 2});
        expect(spoken.single, {
          'owner': 'example:one',
          'id': 'speech_1',
          'text': 'Waste collection tomorrow',
          'assistant': 2,
          'chime': true,
          'overlay': false,
        });

        // Both speaking and done fired inside the same debounce tick must arrive in order,
        // and only to example:one, never to other:two.
        bus.publish(
          const PluginSpeechChanged(
            owner: 'example:one',
            id: 'speech_1',
            assistant: 2,
            state: 'speaking',
          ),
        );
        bus.publish(
          const PluginSpeechChanged(
            owner: 'example:one',
            id: 'speech_1',
            assistant: 2,
            state: 'done',
          ),
        );
        await settle();
        expect(sent, hasLength(2));
        expect(sent.map((e) => e['id']).toSet(), {'example'});
        expect(
          sent.map((e) => (e['payload'] as Map)['state']).toList(),
          ['speaking', 'done'],
        );

        final cancelRes = await read(
          'cancelSpeech',
          params: {'id': 'speech_1'},
        );
        expect(cancelRes, {'ok': true, 'data': true});
        expect(canceled.single, ('example:one', 'speech_1'));

        // Up to 12 speeches per minute per plugin succeed, the 13th is refused.
        for (var i = 1; i < PluginHostApi.maxSpeechesPerMinute; i++) {
          expect(
            (await read('speak', params: {'text': 'Step $i'}))['ok'],
            true,
          );
        }
        final limited = await read('speak', params: {'text': 'Too many'});
        expect(limited['ok'], false);
        expect(limited['error'], 'speech rate limit exceeded');

        // Closing the session cancels any active speech owned by it.
        canceled.clear();
        api.close(session);
        expect(canceled, [('example:one', null)]);
      },
    );
  });

  group('Alarms (issue #1585)', () {
    final status = {
      'phase': 'ringing',
      'ids': ['a1'],
      'labels': ['', 'Work'],
      'at': '2026-11-24T12:00:00.000Z',
      'snoozedUntil': null,
      'takeover': 'clock',
      'next': {'id': 'a1', 'at': '2026-11-25T12:00:00.000Z'},
      'alarms': [
        {'id': 'a1', 'time': '07:00', 'label': 'Work'},
      ],
      'visible': false,
    };

    test('getAlarmState reads the phase and times, not the list', () async {
      register('alarmsStatus', (_) async => CommandResult.ok(status));
      final result = await read('getAlarmState');
      expect(result['ok'], true);
      expect(result['data'], {
        'phase': 'ringing',
        'label': 'Work',
        'at': '2026-11-24T12:00:00.000Z',
        'snoozedUntil': null,
        'next': '2026-11-25T12:00:00.000Z',
      });
    });

    test('alarm.state follows the phase, once per change', () async {
      subscribe('alarm.state');
      bus.publish(AlarmStateChanged(status));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent.single['event'], 'alarm.state');
      expect((sent.single['payload'] as Map)['phase'], 'ringing');
      sent.clear();
      // An edit to the list alone changes nothing a plugin sees.
      bus.publish(AlarmStateChanged({...status, 'alarms': const []}));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      bus.publish(
        AlarmStateChanged({
          ...status,
          'phase': 'snoozed',
          'snoozedUntil': '2026-11-24T12:10:00.000Z',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final payload = Map.of(sent.single['payload'] as Map)..remove('time');
      expect(payload, {
        'phase': 'snoozed',
        'label': 'Work',
        'at': '2026-11-24T12:00:00.000Z',
        'snoozedUntil': '2026-11-24T12:10:00.000Z',
        'next': '2026-11-25T12:00:00.000Z',
      });
    });

    test('sayAlarm passes a quieter percent through', () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      Map<String, Object?>? got;
      register('alarmSay', (p) async {
        got = Map.of(p);
        return const CommandResult.ok();
      });
      final result = await read(
        'sayAlarm',
        params: {'text': 'Snooze 2', 'percent': '20'},
      );
      expect(result['ok'], true);
      expect(got, {
        'text': 'Snooze 2',
        'percent': '20',
        'source': 'plugin:example',
      });
    });

    test('alarm controls say why nothing happened', () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      register(
        'alarmSnooze',
        (_) async => const CommandResult.fail('no alarm is ringing'),
      );
      final result = await read('snoozeAlarm');
      expect(result, {'ok': false, 'error': 'no alarm is ringing'});
      // Reads stay out of reach without host.read.
      register('alarmsStatus', (_) async => CommandResult.ok(status));
      expect((await read('getAlarmState'))['ok'], false);
    });
  });

  group('Calendars (issue #1899)', () {
    late ValueNotifier<List<CalendarSource>> calendars;
    late ValueNotifier<Set<String>> hidden;

    setUp(() async {
      await api.dispose();
      calendars = ValueNotifier(const [
        CalendarSource(
          entity: 'calendar.sam',
          name: 'Sam',
          color: '192,97,58',
          person: 'person.sam',
        ),
        CalendarSource(
          entity: 'calendar.home',
          name: 'Home',
          color: '72,130,132',
        ),
        CalendarSource(
          entity: 'calendar.work',
          name: 'Work',
          color: '76,111,165',
          on: false,
        ),
      ]);
      hidden = ValueNotifier(const {'calendar.home'});
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        calendar: PluginCalendarFeed(calendars: calendars, hidden: hidden),
      );
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
    });

    test('getCalendars reads the ones that are on, in order', () async {
      expect((await read('getCalendars'))['data'], {
        'calendars': [
          {
            'entity': 'calendar.sam',
            'name': 'Sam',
            'color': '#c0613a',
            'person': 'person.sam',
            'hidden': false,
          },
          {
            'entity': 'calendar.home',
            'name': 'Home',
            'color': '#488284',
            'person': null,
            'hidden': true,
          },
        ],
      });
      final api = (await read('getHostApi'))['data'] as Map;
      expect(api['commands'], contains('getCalendars'));
      expect(api['events'], contains('calendars.state'));
    });

    test('calendars.state follows the list and the chips, once', () async {
      subscribe('calendars.state');
      hidden.value = const {};
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'calendars.state');
      final list = (sent.single['payload'] as Map)['calendars'] as List;
      expect(list.map((c) => (c as Map)['hidden']), [false, false]);
      sent.clear();
      // The same list again sends nothing.
      hidden.value = <String>{};
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, isEmpty);
      // A new color does.
      calendars.value = [
        calendars.value.first.copyWith(color: '0,0,0'),
        ...calendars.value.skip(1),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 180));
      final first =
          ((sent.single['payload'] as Map)['calendars'] as List).first as Map;
      expect(first['color'], '#000000');
    });

    test('without the calendars the read fails', () async {
      await api.dispose();
      api = PluginHostApi(commands, bus, (event) async => sent.add(event));
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
      expect((await read('getCalendars'))['ok'], isFalse);
    });
  });

  group('To-do lists', () {
    late ValueNotifier<List<TodoList>> lists;
    late Set<Object> following;
    var reads = 0;

    setUp(() async {
      await api.dispose();
      reads = 0;
      following = {};
      lists = ValueNotifier(const [
        TodoList(
          entity: 'todo.leo',
          name: 'Leo',
          color: '76,111,165',
          person: 'person.leo',
          open: 3,
        ),
        TodoList(
          entity: 'todo.groceries',
          name: 'Groceries',
          color: '72,130,132',
          icon: 'mdi:cart-outline',
          hiddenHere: true,
          open: 9,
        ),
        TodoList(
          entity: 'todo.work',
          name: 'Work',
          color: '192,97,58',
          on: false,
        ),
        // Saved in Settings and gone from Home Assistant.
        TodoList(
          entity: 'todo.old',
          name: 'Old',
          color: '168,122,31',
          known: false,
        ),
      ]);
      api = PluginHostApi(
        commands,
        bus,
        (event) async => sent.add(event),
        todo: PluginTodoFeed(
          lists: lists,
          read: () async {
            reads++;
            return lists.value;
          },
          follow: following.add,
          unfollow: following.remove,
        ),
      );
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
    });

    test('getTodoLists reads the ones that are on, in order', () async {
      expect((await read('getTodoLists'))['data'], {
        'lists': [
          {
            'entity': 'todo.leo',
            'name': 'Leo',
            'color': '#4c6fa5',
            'icon': 'mdi:format-list-checks',
            'person': 'person.leo',
            'hidden': false,
            'open': 3,
          },
          {
            'entity': 'todo.groceries',
            'name': 'Groceries',
            'color': '#488284',
            'icon': 'mdi:cart-outline',
            'person': null,
            'hidden': true,
            'open': 9,
          },
        ],
      });
      // Read from Home Assistant for the call.
      expect(reads, 1);
      final api = (await read('getHostApi'))['data'] as Map;
      expect(api['commands'], contains('getTodoLists'));
      expect(api['events'], contains('todo.state'));
    });

    test('todo.state follows the lists and their counts, once', () async {
      // The lists stay read from Home Assistant while a plugin follows.
      expect(following, isEmpty);
      subscribe('todo.state');
      expect(following, hasLength(1));
      TodoList leo({int open = 3, String color = '76,111,165'}) => TodoList(
        entity: 'todo.leo',
        name: 'Leo',
        color: color,
        person: 'person.leo',
        open: open,
      );
      lists.value = [leo(open: 2), ...lists.value.skip(1)];
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent.single['event'], 'todo.state');
      final list = (sent.single['payload'] as Map)['lists'] as List;
      expect(list.map((l) => (l as Map)['open']), [2, 9]);
      sent.clear();
      // The same lists again send nothing.
      lists.value = [leo(open: 2), ...lists.value.skip(1)];
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(sent, isEmpty);
      // A new color does.
      lists.value = [leo(open: 2, color: '0,0,0'), ...lists.value.skip(1)];
      await Future<void>.delayed(const Duration(milliseconds: 180));
      final first =
          ((sent.single['payload'] as Map)['lists'] as List).first as Map;
      expect(first['color'], '#000000');
      // A plugin that stops following lets go of the lists.
      subscribe('todo.state', subscribed: false);
      expect(following, isEmpty);
    });

    test('a closed plugin lets go of the lists', () async {
      subscribe('todo.state');
      expect(following, hasLength(1));
      api.close(session);
      expect(following, isEmpty);
    });

    test('without the lists the read fails', () async {
      await api.dispose();
      api = PluginHostApi(commands, bus, (event) async => sent.add(event));
      api.open({
        ...session,
        'capabilities': ['host.read'],
      });
      expect((await read('getTodoLists'))['ok'], isFalse);
    });
  });

  group('Timers (issue #1814)', () {
    Map<String, Object?> status({
      int now = 1000,
      int remaining = 240,
      bool active = true,
      bool canStart = true,
    }) => {
      'canStart': canStart,
      'now': now,
      'internal': 'hidden',
      'timers': [
        {
          'id': 'shared:k2/t9',
          'name': 'Oven',
          'remaining': 0,
          'duration': 600,
          'active': false,
          'finished': true,
          'origin': 'Kitchen',
          'canEdit': false,
          'endsAt': null,
        },
        {
          'id': 't1',
          'name': 'Tea',
          'remaining': remaining,
          'duration': 300,
          'active': active,
          'finished': false,
          'origin': '',
          'canEdit': true,
          'endsAt': active ? 241000 : null,
          'source': 'hidden',
        },
        'not a timer',
      ],
    };
    final seen = {
      'canStart': true,
      'now': 1000,
      'timers': [
        {
          'id': 'shared:k2/t9',
          'name': 'Oven',
          'remaining': 0,
          'duration': 600,
          'active': false,
          'finished': true,
          'origin': 'Kitchen',
          'canEdit': false,
          'endsAt': null,
        },
        {
          'id': 't1',
          'name': 'Tea',
          'remaining': 240,
          'duration': 300,
          'active': true,
          'finished': false,
          'origin': '',
          'canEdit': true,
          'endsAt': 241000,
        },
      ],
    };

    test('getTimers reads own and shared timers, field by field', () async {
      register('timersStatus', (_) async => CommandResult.ok(status()));
      final result = await read('getTimers');
      expect(result, {'ok': true, 'data': seen});
      expect(executed, ['timersStatus']);
    });

    test('timers.state carries the list, once per change', () async {
      subscribe('timers.state');
      bus.publish(TimersStateChanged(status()));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent.single['event'], 'timers.state');
      expect(Map.of(sent.single['payload'] as Map)..remove('time'), seen);
      sent.clear();
      // A running timer's time left moves on its own, as the clock does.
      bus.publish(TimersStateChanged(status(now: 6000, remaining: 235)));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      // A pause changes what a plugin draws.
      bus.publish(
        TimersStateChanged(status(now: 6000, remaining: 235, active: false)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final paused = ((sent.single['payload'] as Map)['timers'] as List)[1];
      expect((paused as Map)['active'], false);
      expect(paused['endsAt'], isNull);
      expect(paused['remaining'], 235);
      sent.clear();
      // A paused timer's time left changes only when someone sets it.
      bus.publish(
        TimersStateChanged(status(now: 9000, remaining: 90, active: false)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        (((sent.single['payload'] as Map)['timers'] as List)[1]
            as Map)['remaining'],
        90,
      );
      sent.clear();
      bus.publish(
        TimersStateChanged(
          status(now: 9000, remaining: 90, active: false, canStart: false),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect((sent.single['payload'] as Map)['canStart'], false);
    });

    test('timers.state stays with sessions that read', () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      subscribe('timers.state');
      bus.publish(TimersStateChanged(status()));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      register('timersStatus', (_) async => CommandResult.ok(status()));
      expect((await read('getTimers'))['ok'], false);
      expect(executed, isEmpty);
    });

    test('timer controls say why nothing happened', () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      var error = 'no such timer';
      register('timerControl', (_) async => CommandResult.fail(error));
      register('timerStart', (_) async => CommandResult.fail(error));
      expect(
        await read('controlTimer', params: {'id': 'gone', 'action': 'cancel'}),
        {'ok': false, 'error': 'no such timer'},
      );
      error = 'this timer cannot be changed';
      expect(
        await read('setTimerRemaining', params: {'id': 't1', 'seconds': '60'}),
        {'ok': false, 'error': 'this timer cannot be changed'},
      );
      error = 'Voice Satellite is off';
      expect(await read('startTimer', params: {'seconds': '60'}), {
        'ok': false,
        'error': 'Voice Satellite is off',
      });
      // Home Assistant's own words for a timer it refused stay on the kiosk.
      error = 'Sorry, I am not aware of any device called Kitchen';
      final refused = await read('startTimer', params: {'seconds': '60'});
      expect(refused['ok'], false);
      expect(refused['error'], isNot(contains('Kitchen')));
    });

    test('startTimer leaves an empty name out', () async {
      api.open({
        ...session,
        'capabilities': ['host.control'],
      });
      Map<String, Object?>? got;
      register('timerStart', (p) async {
        got = Map.of(p);
        return const CommandResult.ok();
      });
      expect(
        await read('startTimer', params: {'seconds': ' 60 ', 'name': ' '}),
        {'ok': true},
      );
      expect(got, {'seconds': 60});
    });
  });

  test('native and Flutter event contracts match', () {
    final source = File(
      'android/app/src/main/kotlin/me/jxl/kiosk_satellite/plugins/PluginHostPolicy.kt',
    ).readAsStringSync();
    final names = RegExp(
      r'"([a-z]+\.[a-z]+)"',
    ).allMatches(source).map((m) => m[1]).toSet();
    expect(names, {
      ...PluginHostApi.eventNames,
      ...PluginHostApi.noiseEventNames,
      ...PluginHostApi.voiceTextEventNames,
      ...PluginHostApi.visionMatchEventNames,
      ...PluginHostApi.voiceMatchEventNames,
      ...PluginHostApi.voiceSpeakEventNames,
    });
  });

  group('Vision Match and Voice Match', () {
    const ana = {
      'id': 'a1',
      'name': 'Ana',
      'color': '#3366ff',
      'person': 'person.ana',
      'personName': 'Ana Larrea',
      'user': 'u-ana',
      'score': 0.82,
    };
    const leo = {
      'id': 'l1',
      'name': 'Leo',
      'color': null,
      'person': '',
      'personName': '',
      'user': null,
      'score': 0.7,
    };
    const vision = {
      'enabled': true,
      'atKiosk': ana,
      'people': [ana, leo],
      'present': true,
      'looking': true,
    };
    const voice = {
      'enabled': true,
      'show': true,
      'showPicture': true,
      'state': 'recognized',
      'speaker': {...ana, 'by': 'voice', 'picture': true},
    };

    Map<String, Object?> voiceState = voice;

    Future<void> settle([int ms = 150]) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    setUp(() {
      register('visionMatchState', (_) async => const CommandResult.ok(vision));
      voiceState = voice;
      register('voiceMatchState', (_) async => CommandResult.ok(voiceState));
    });

    test('each needs its own capability', () async {
      final plain = (await read('getHostApi'))['data'] as Map;
      for (final name in ['getVisionMatch', 'getVoiceMatch']) {
        expect(plain['commands'], isNot(contains(name)));
        expect((await read(name))['ok'], false);
      }
      expect(
        plain['events'],
        isNot(anyOf(contains('vision.match'), contains('voice.match'))),
      );
      subscribe('vision.match');
      subscribe('vision.arrival');
      subscribe('voice.match');
      bus.publish(const VisionMatchChanged(vision));
      bus.publish(const VoiceMatchChanged(voice));
      bus.publish(
        const FaceArrivalReported(
          type: 'arrived',
          name: 'Ana',
          person: 'person.ana',
          who: ana,
        ),
      );
      await settle();
      expect(sent, isEmpty);

      api.open({
        ...session,
        'capabilities': ['host.read', 'vision.match'],
      });
      var catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['capabilities'], ['host.read', 'vision.match']);
      expect(catalog['commands'], contains('getVisionMatch'));
      expect(catalog['commands'], isNot(contains('getVoiceMatch')));
      expect(
        catalog['events'],
        containsAll(['vision.match', 'vision.arrival']),
      );
      expect(catalog['events'], isNot(contains('voice.match')));
      expect((await read('getVisionMatch'))['data'], vision);
      expect((await read('getVoiceMatch'))['ok'], false);

      api.open({
        ...session,
        'capabilities': ['host.read', 'voice.match'],
      });
      catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['capabilities'], ['host.read', 'voice.match']);
      expect(catalog['events'], contains('voice.match'));
      expect((await read('getVoiceMatch'))['data'], voice);
      expect((await read('getVisionMatch'))['ok'], false);

      // Without host.read the capabilities open nothing.
      api.open({
        ...session,
        'capabilities': ['host.control', 'vision.match', 'voice.match'],
      });
      expect((await read('getVisionMatch'))['ok'], false);
      expect((await read('getVoiceMatch'))['ok'], false);
    });

    test('the picture of the speaker comes as bytes with their id', () async {
      final asked = <Object?>[];
      Object? picture = {'type': 'image/png', 'data': 'QUJD'};
      register('usersPersonPicture', (p) async {
        asked.add(p['person']);
        return picture == null
            ? const CommandResult.fail('no picture')
            : CommandResult.ok(picture);
      });
      // Not without the capability.
      expect((await read('getSpeakerPicture'))['ok'], false);
      api.open({
        ...session,
        'capabilities': ['host.read', 'voice.match'],
      });
      expect((await read('getSpeakerPicture'))['data'], {
        'id': ana['id'],
        'data': 'QUJD',
      });
      expect(asked, [ana['person']]);
      picture = null;
      expect((await read('getSpeakerPicture'))['ok'], false);
    });

    test('nobody recognized or no picture gives none', () async {
      api.open({
        ...session,
        'capabilities': ['host.read', 'voice.match'],
      });
      register('usersPersonPicture', (_) async => fail('not asked'));
      for (final speaker in [
        null,
        {...ana, 'by': 'voice', 'picture': false},
      ]) {
        voiceState = {...voice, 'speaker': speaker};
        expect((await read('getSpeakerPicture'))['ok'], false);
      }
    });

    test('face.recognition opens nothing anymore', () async {
      api.open({
        ...session,
        'capabilities': ['host.read', 'face.recognition'],
      });
      final catalog = (await read('getHostApi'))['data'] as Map;
      expect(catalog['capabilities'], ['host.read']);
      expect((await read('getFaceRecognition'))['ok'], false);
      expect((await read('getVisionMatch'))['ok'], false);
    });

    test('changes, speakers and arrivals reach a subscribed plugin, each '
        'arrival on its own', () async {
      api.open({
        ...session,
        'capabilities': ['host.read', 'vision.match', 'voice.match'],
      });
      subscribe('vision.match');
      subscribe('vision.arrival');
      subscribe('voice.match');
      bus.publish(const VisionMatchChanged(vision));
      bus.publish(const VoiceMatchChanged(voice));
      bus.publish(
        const FaceArrivalReported(
          type: 'arrived',
          name: 'Ana',
          person: 'person.ana',
          who: ana,
        ),
      );
      bus.publish(
        const FaceArrivalReported(
          type: 'left',
          name: 'Leo',
          person: '',
          who: leo,
        ),
      );
      await settle();
      final state = sent.firstWhere((e) => e['event'] == 'vision.match');
      expect((state['payload'] as Map)['atKiosk'], ana);
      expect((state['payload'] as Map)['people'], hasLength(2));
      final speaker = sent.firstWhere((e) => e['event'] == 'voice.match');
      expect((speaker['payload'] as Map)['speaker'], {
        ...ana,
        'by': 'voice',
        'picture': true,
      });
      final arrivals = [
        for (final e in sent)
          if (e['event'] == 'vision.arrival') e['payload'] as Map,
      ];
      expect(arrivals.map((a) => a['event']), ['arrived', 'left']);
      expect(arrivals.first['who'], ana);
      expect(arrivals.last['who'], leo);
    });

    test('only the documented fields go out', () {
      final state = PluginHostApi.visionMatch({
        ...vision,
        'secret': 'x',
        'atKiosk': {...ana, 'color': 'red', 'score': 3, 'frames': 'no'},
        'people': [
          for (var i = 0; i < 20; i++)
            {'name': 'P$i', 'person': 'person.p$i', 'id': 'x$i'},
        ],
        'present': 'yes',
      })!;
      expect(state.keys, [
        'enabled',
        'atKiosk',
        'people',
        'present',
        'looking',
      ]);
      expect(state['atKiosk'], {...ana, 'color': null, 'score': 1.0});
      expect(state['present'], isNull);
      expect(state['people'], hasLength(PluginHostApi.maxPeopleInView));
      expect((state['people'] as List).first, {
        'id': 'x0',
        'name': 'P0',
        'color': null,
        'person': 'person.p0',
        'personName': '',
        'user': null,
        'score': null,
      });
      expect(PluginHostApi.visionMatch('nope'), isNull);
    });

    test('a voice nobody enrolled and unknown values are plain', () {
      final state = PluginHostApi.voiceMatch({
        'enabled': true,
        'show': 'yes',
        'state': 'shouting',
        'speaker': {'name': '', 'score': 0.31, 'by': 'magic', 'extra': 1},
      })!;
      expect(state, {
        'enabled': true,
        'show': false,
        'showPicture': false,
        'state': 'none',
        'speaker': {
          'id': null,
          'name': '',
          'color': null,
          'person': '',
          'personName': '',
          'user': null,
          'score': 0.31,
          'by': null,
          'picture': false,
        },
      });
      expect(PluginHostApi.voiceMatch({'state': 'matching'}), {
        'enabled': false,
        'show': false,
        'showPicture': false,
        'state': 'matching',
        'speaker': null,
      });
      expect(PluginHostApi.voiceMatch(null), isNull);
    });
  });

  test('exposes getActiveUser, user.state and privacy-filtered calendar/to-do feeds', () async {
    var activeSnap = <String, Object?>{
      'id': 'guest',
      'name': 'Guest',
      'isGuest': true,
      'role': {'id': 'guest', 'name': 'Guest', 'permissions': const {}},
    };
    register('getActiveUser', (_) async => CommandResult.ok(activeSnap));

    final initial = await read('getActiveUser');
    expect(initial['ok'], isTrue);
    expect((initial['data'] as Map)['id'], 'guest');

    subscribe('user.state');
    activeSnap = {
      'id': 'u_xavier',
      'name': 'Xavier',
      'isGuest': false,
      'role': {'id': 'admin', 'name': 'Admin', 'permissions': const {}},
    };
    bus.publish(
      const ActiveUserChanged(
        userId: 'u_xavier',
        name: 'Xavier',
        roleId: 'admin',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 140));
    final userEvent = sent.lastWhere((e) => e['event'] == 'user.state');
    expect((userEvent['payload'] as Map)['id'], 'u_xavier');

    // Privacy filter hides other users' calendars and to-do lists from PluginHostApi.
    final calNotifier = ValueNotifier<List<CalendarSource>>(const [
      CalendarSource(
        entity: 'calendar.family',
        name: 'Family',
        color: '59,130,246',
      ),
      CalendarSource(
        entity: 'calendar.maya',
        name: 'Maya',
        color: '236,72,153',
      ),
    ]);
    final hiddenNotifier = ValueNotifier<Set<String>>(const {});
    const todoEntries = [
      TodoList(
        entity: 'todo.shopping',
        name: 'Shopping',
        color: '59,130,246',
        open: 3,
      ),
      TodoList(
        entity: 'todo.maya',
        name: 'Maya Tasks',
        color: '236,72,153',
        open: 5,
      ),
    ];
    final todoNotifier = ValueNotifier<List<TodoList>>(todoEntries);
    final filteredApi = PluginHostApi(
      commands,
      bus,
      (event) async => sent.add(event),
      calendar: PluginCalendarFeed(
        calendars: calNotifier,
        hidden: hiddenNotifier,
        filter: (c) => c.entity != 'calendar.maya',
      ),
      todo: PluginTodoFeed(
        lists: todoNotifier,
        read: () async => todoEntries,
        follow: (_) {},
        unfollow: (_) {},
        filter: (l) => l.entity != 'todo.maya',
      ),
    );
    filteredApi.open({
      ...session,
      'capabilities': ['host.read'],
    });
    final cals = await filteredApi.execute({
      'id': 'example',
      'session': 'one',
      'command': 'getCalendars',
      'arguments': const {},
    });
    expect(
      ((cals['data'] as Map)['calendars'] as List)
          .map((c) => (c as Map)['entity'])
          .toList(),
      ['calendar.family'],
    );
    final todos = await filteredApi.execute({
      'id': 'example',
      'session': 'one',
      'command': 'getTodoLists',
      'arguments': const {},
    });
    expect(
      ((todos['data'] as Map)['lists'] as List)
          .map((l) => (l as Map)['entity'])
          .toList(),
      ['todo.shopping'],
    );
    await filteredApi.dispose();
  });

  group('getUpdateState and update.state', () {
    test('fails cleanly without update feed and rejects update control commands', () async {
      final unavailable = await read('getUpdateState');
      expect(unavailable['ok'], isFalse);

      for (final forbidden in [
        'getUpdateStatus',
        'getSystemUpdateStatus',
        'checkUpdateNow',
        'checkSystemUpdateNow',
        'installUpdate',
        'installSystemUpdate',
        'completeSystemUpdateReboot',
      ]) {
        register(forbidden, (_) async => const CommandResult.ok({'secret': 1}));
        expect((await read(forbidden))['ok'], isFalse, reason: forbidden);
      }
      expect(executed, isEmpty);
    });

    test('projects cached app and system update state and deduplicates progress churn', () async {
      var appCurrent = '2026.12.44';
      String? appAvailable;
      var appBusy = false;
      var sysSupported = false;
      String? sysTitle;
      String? sysCurrent;
      String? sysAvailable;
      String? sysManual;
      var sysBusy = false;
      var sysReboot = false;

      final updateEvents = <Map<String, Object?>>[];
      final updateApi = PluginHostApi(
        commands,
        bus,
        (event) async => updateEvents.add(event),
        updates: PluginUpdateFeed(
          appCurrentVersion: () => appCurrent,
          appAvailableVersion: () => appAvailable,
          appInProgress: () => appBusy,
          systemSupported: () => sysSupported,
          systemTitle: () => sysTitle,
          systemCurrentVersion: () => sysCurrent,
          systemAvailableVersion: () => sysAvailable,
          systemManualVersion: () => sysManual,
          systemInProgress: () => sysBusy,
          systemRebootRequired: () => sysReboot,
        ),
      );
      addTearDown(updateApi.dispose);

      Future<Map<String, Object?>> exec(
        String command, {
        Map<String, Object?> params = const {},
      }) => updateApi.execute({
        'id': 'example',
        'session': 'one',
        'command': command,
        'arguments': params,
      });

      // host.control alone cannot read or subscribe to update state.
      updateApi.open({
        ...session,
        'capabilities': ['host.control'],
      });
      expect((await exec('getUpdateState'))['ok'], isFalse);
      updateApi.subscription({
        ...session,
        'event': 'update.state',
        'subscribed': true,
      });

      updateApi.open({
        ...session,
        'capabilities': ['host.read'],
      });
      expect(
        (await exec('getUpdateState', params: {'extra': true}))['ok'],
        isFalse,
      );

      final initial = await exec('getUpdateState');
      expect(initial, {
        'ok': true,
        'data': {
          'available': false,
          'app': {
            'currentVersion': '2026.12.44',
            'availableVersion': null,
            'available': false,
            'inProgress': false,
          },
          'system': {
            'supported': false,
            'title': null,
            'currentVersion': null,
            'availableVersion': null,
            'manualVersion': null,
            'available': false,
            'inProgress': false,
            'rebootRequired': false,
          },
        },
      });

      updateApi.subscription({
        ...session,
        'event': 'update.state',
        'subscribed': true,
      });

      // Publishing UpdateStateChanged with no change in projected state sends nothing.
      bus.publish(const UpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, isEmpty);

      // App update found.
      appAvailable = '2026.12.45';
      bus.publish(const UpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, hasLength(1));
      final firstPayload = Map<String, Object?>.of(
        updateEvents.single['payload'] as Map<String, Object?>,
      )..remove('time');
      expect(firstPayload['available'], isTrue);
      expect(firstPayload['app'], {
        'currentVersion': '2026.12.44',
        'availableVersion': '2026.12.45',
        'available': true,
        'inProgress': false,
      });

      // Download starts: one event when inProgress turns true, none for mid-download ticks.
      updateEvents.clear();
      appBusy = true;
      bus.publish(const UpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, hasLength(1));
      expect(
        ((updateEvents.single['payload'] as Map)['app'] as Map)['inProgress'],
        isTrue,
      );

      updateEvents.clear();
      bus.publish(const UpdateStateChanged());
      bus.publish(const UpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, isEmpty);

      // System image support: manual successor image, OTA override and seamless rebootRequired.
      appAvailable = null;
      appBusy = false;
      sysSupported = true;
      sysTitle = 'LineageOS 18.1 Kiosk Satellite Edition for Echo Show 8 (2nd gen)';
      sysCurrent = '2026.10.4';
      sysManual = '2026.10.6';
      bus.publish(const SystemUpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, hasLength(1));
      final manualPayload = updateEvents.single['payload'] as Map;
      expect(manualPayload['available'], isTrue);
      expect(manualPayload['system'], {
        'supported': true,
        'title':
            'LineageOS 18.1 Kiosk Satellite Edition for Echo Show 8 (2nd gen)',
        'currentVersion': '2026.10.4',
        'availableVersion': null,
        'manualVersion': '2026.10.6',
        'available': true,
        'inProgress': false,
        'rebootRequired': false,
      });

      // When an OTA release is also present, availableVersion wins and manualVersion hides.
      updateEvents.clear();
      sysAvailable = '2026.12.1';
      final otaRead = (await exec('getUpdateState'))['data'] as Map;
      expect((otaRead['system'] as Map)['availableVersion'], '2026.12.1');
      expect((otaRead['system'] as Map)['manualVersion'], isNull);

      // Seamless A/B update waiting on reboot keeps top-level available true.
      sysAvailable = null;
      sysManual = null;
      sysReboot = true;
      bus.publish(const SystemUpdateStateChanged());
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(updateEvents, hasLength(1));
      final rebootPayload = updateEvents.single['payload'] as Map;
      expect(rebootPayload['available'], isTrue);
      expect((rebootPayload['system'] as Map)['available'], isFalse);
      expect((rebootPayload['system'] as Map)['rebootRequired'], isTrue);
    });
  });
}

String sha256Of(List<String> lines) =>
    sha256.convert(utf8.encode(lines.join('\n'))).toString();

class _FakeHa extends HaPluginSocket {
  _FakeHa() : super(baseUrl: () => '', token: () => '', log: Logger());

  final calls = <(String, Map<String, Object?>)>[];
  final unsubscribed = <(String, String)>[];
  final released = <String>[];
  Map<String, Object?> answer = {
    'ok': true,
    'result': {'done': true},
  };

  @override
  Future<Map<String, Object?>> call(
    String owner,
    Map<String, Object?> message,
  ) async {
    calls.add((owner, message));
    return answer;
  }

  @override
  Future<Map<String, Object?>> subscribe(
    String owner,
    String key,
    Map<String, Object?> message,
  ) async => {'ok': true};

  @override
  void unsubscribe(String owner, String key) => unsubscribed.add((owner, key));

  @override
  void release(String owner) => released.add(owner);
}

class _FakeMa extends MaPluginSocket {
  _FakeMa() : super(baseUrl: () => '', token: () => '', log: Logger());

  final calls = <(String, String, Map<String, Object?>)>[];
  final subscribed = <(String, String, Map<String, Object?>)>[];
  final unsubscribed = <(String, String)>[];
  final released = <String>[];
  Map<String, Object?> answer = {
    'ok': true,
    'result': [
      {'player_id': 'p1'},
    ],
  };

  @override
  Future<Map<String, Object?>> call(
    String owner,
    String command,
    Map<String, Object?> args,
  ) async {
    calls.add((owner, command, args));
    return answer;
  }

  @override
  Future<Map<String, Object?>> subscribe(
    String owner,
    String key,
    Map<String, Object?> filter,
  ) async {
    subscribed.add((owner, key, filter));
    return {'ok': true};
  }

  @override
  void unsubscribe(String owner, String key) => unsubscribed.add((owner, key));

  @override
  void release(String owner) => released.add(owner);
}

class _Player implements DashboardMedia {
  @override
  bool get grouped => false;
  @override
  Future<List<GroupSpeaker>?> readSpeakers() async => null;
  @override
  Future<void> setSpeakerVolume(String id, int percent) async {}
  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier(null);
  @override
  String get playerName => 'Living room';
  @override
  bool get volumeAvailable => true;
  @override
  int? get volumeLevel => 40;
  @override
  Future<void> control(String command) async {}
  final volumes = <int>[];
  @override
  Future<void> setVolume(int percent) async => volumes.add(percent);
  @override
  bool muted = false;
  @override
  Future<void> toggleMute() async => muted = !muted;
  final mutes = <bool>[];
  @override
  Future<void> setMuted(bool on) async {
    mutes.add(on);
    muted = on;
  }

  final artworkAsked = <String>[];
  @override
  Future<Uint8List?> artwork(String url) async {
    artworkAsked.add(url);
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  bool get libraryAvailable => true;
  @override
  Future<void> showNowPlaying() async {}
  @override
  final ValueNotifier<List<Map<String, Object?>>> queue = ValueNotifier(
    const [],
  );
  @override
  final ValueNotifier<int> queueUpNext = ValueNotifier(0);
  final holders = <Object>{};
  @override
  void holdQueue(Object holder) => holders.add(holder);
  @override
  void releaseQueue(Object holder) => holders.remove(holder);
  @override
  bool get queueAvailable => true;
  @override
  Future<({List<Map<String, Object?>> items, int upNext})> readQueue() async =>
      (items: queue.value, upNext: queueUpNext.value);
  final played = <String>[];
  @override
  Future<bool> playQueueItem(String id) async {
    played.add(id);
    return true;
  }
}
