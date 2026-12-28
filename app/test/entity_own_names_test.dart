import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/entity_list.dart';
import 'package:kiosk_satellite/managers/home_assistant/entity_list_script.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An entity's own name, the way Home Assistant's entity picker shows it:
/// "Vitrines RGB" for the light whose `friendly_name` is "Woonkamer
/// Vitrines RGBW Ledcontroller Vitrines RGB" (issue #1875). The entity
/// picker lists by it, and a native dashboard with Short entity names on
/// shows it on its cards.
///
/// The home these tests share: a LED controller with a main light that
/// has no name of its own and two lights that do, a helper with no device
/// and a sensor the entity registry does not hold.
const _controller = 'Woonkamer Vitrines RGBW Ledcontroller';

const _states = [
  {
    'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller',
    'state': 'on',
    'attributes': {'friendly_name': _controller},
  },
  {
    'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller_rgb',
    'state': 'on',
    'attributes': {'friendly_name': '$_controller Vitrines RGB'},
  },
  {
    'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller_white',
    'state': 'on',
    'attributes': {'friendly_name': '$_controller Vitrines Wit'},
  },
  {
    'entity_id': 'input_boolean.guests',
    'state': 'off',
    'attributes': {'friendly_name': 'Guests'},
  },
  {
    'entity_id': 'sensor.from_yaml',
    'state': '4',
    'attributes': {'friendly_name': 'From YAML'},
  },
  {
    'entity_id': 'sensor.older_kind',
    'state': '4',
    'attributes': {'friendly_name': '$_controller uptime'},
  },
  {
    'entity_id': 'sensor.no_name_at_all',
    'state': '4',
    'attributes': <String, Object?>{},
  },
];

/// What each entity is listed as: its name and its device.
const _listed = {
  // No name of its own: its device's, and no device to repeat it.
  'light.woonkamer_vitrines_rgbw_ledcontroller': (_controller, null),
  'light.woonkamer_vitrines_rgbw_ledcontroller_rgb': (
    'Vitrines RGB',
    _controller,
  ),
  // The name a person gave it wins over the integration's.
  'light.woonkamer_vitrines_rgbw_ledcontroller_white': (
    'Vitrines Wit',
    _controller,
  ),
  'input_boolean.guests': ('Guests', null),
  'sensor.from_yaml': ('From YAML', null),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('withoutDevicePrefix', () {
    test("takes the device's name off the front of an entity's", () {
      expect(
        withoutDevicePrefix('Kitchen Light Power', 'Kitchen Light'),
        'Power',
      );
      // The case of the device's name does not matter, and a dash or a
      // colon between the two goes too.
      expect(
        withoutDevicePrefix('kitchen light: Power', 'Kitchen Light'),
        'Power',
      );
      expect(
        withoutDevicePrefix('Kitchen Light - Power', 'Kitchen Light'),
        'Power',
      );
      // A first word in lowercase gets a capital. One with a capital of
      // its own, as a brand's, stays as it is.
      expect(
        withoutDevicePrefix('Kitchen Light power draw', 'Kitchen Light'),
        'Power draw',
      );
      expect(
        withoutDevicePrefix('Kitchen Light iBeacon', 'Kitchen Light'),
        'iBeacon',
      );
    });

    test('leaves a name that only looks alike', () {
      // No space, dash or colon after the device's name.
      expect(withoutDevicePrefix('Kitchen Lights', 'Kitchen Light'), isNull);
      expect(withoutDevicePrefix('Hall Power', 'Kitchen Light'), isNull);
      expect(withoutDevicePrefix('Power', 'Kitchen Light'), isNull);
      expect(withoutDevicePrefix('Power', null), isNull);
      expect(withoutDevicePrefix(null, 'Kitchen Light'), isNull);
      // The same name as the device leaves nothing.
      expect(withoutDevicePrefix('Kitchen Light', 'Kitchen Light'), '');
    });
  });

  group('entityOwnName', () {
    test('the name a person gave comes before the integration\'s, and a '
        'name set to nothing is no name', () {
      expect(entityOwnName(name: 'Mine', originalName: 'Power'), 'Mine');
      expect(entityOwnName(originalName: ' Power '), 'Power');
      expect(entityOwnName(name: '', originalName: 'Power'), isNull);
      expect(entityOwnName(), isNull);
      // A number, as some integrations name an entity.
      expect(entityOwnName(originalName: 2), '2');
    });

    test("only an entity that carries its device's name has it taken off", () {
      // Before Home Assistant 2026.6 the registry gives "Kitchen Light
      // Power" for an entity of the older kind.
      expect(
        entityOwnName(
          originalName: 'Kitchen Light Power',
          carriesDevice: true,
          deviceName: 'Kitchen Light',
        ),
        'Power',
      );
      // Named like its device alone: no name of its own.
      expect(
        entityOwnName(
          originalName: 'Kitchen Light',
          carriesDevice: true,
          deviceName: 'Kitchen Light',
        ),
        isNull,
      );
      // An entity of the newer kind keeps a name that starts like its
      // device's, as Home Assistant does.
      expect(
        entityOwnName(
          originalName: 'Kitchen Light Power',
          deviceName: 'Kitchen Light',
        ),
        'Kitchen Light Power',
      );
      // The device's name is not known: the name as it is.
      expect(
        entityOwnName(originalName: 'Kitchen Light Power', carriesDevice: true),
        'Kitchen Light Power',
      );
    });
  });

  group('entityListName', () {
    test("an entity's own name comes first, with its device beside it", () {
      expect(
        entityListName(
          fallback: 'id',
          friendlyName: 'Freezer Power',
          ownName: 'Power',
          deviceName: 'Freezer',
        ),
        (name: 'Power', device: 'Freezer'),
      );
    });

    test("an entity with no name of its own goes by its device's", () {
      for (final own in [null, '', '  ']) {
        expect(
          entityListName(
            fallback: 'id',
            friendlyName: 'Freezer',
            ownName: own,
            deviceName: 'Freezer',
          ),
          (name: 'Freezer', device: null),
        );
      }
      // No state attribute to read it from either.
      expect(entityListName(fallback: 'id', deviceName: 'Freezer'), (
        name: 'Freezer',
        device: null,
      ));
    });

    test('an entity named like its device does not repeat it', () {
      expect(
        entityListName(
          fallback: 'id',
          friendlyName: 'Freezer',
          ownName: 'freezer',
          deviceName: 'Freezer',
        ),
        (name: 'freezer', device: null),
      );
    });

    test('an entity outside the registry keeps its friendly name, and one '
        'with no name at all the fallback', () {
      expect(entityListName(fallback: 'id', friendlyName: 'From YAML'), (
        name: 'From YAML',
        device: null,
      ));
      expect(entityListName(fallback: 'No name at all'), (
        name: 'No name at all',
        device: null,
      ));
    });
  });

  test('the list read over REST and the websocket names each entity by its '
      'own name', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(_states));
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        if (msg['type'] == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final Object? result = switch (msg['type']) {
          'config/area_registry/list' => const <Object?>[],
          'config/device_registry/list' => [
            // The name a person gave the device wins over the
            // integration's.
            {'id': 'dev1', 'name': 'H801', 'name_by_user': _controller},
          ],
          'config/entity_registry/list' => [
            {
              'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller',
              'device_id': 'dev1',
              'name': null,
              'original_name': null,
            },
            {
              'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller_rgb',
              'device_id': 'dev1',
              'name': null,
              'original_name': 'Vitrines RGB',
            },
            {
              'entity_id': 'light.woonkamer_vitrines_rgbw_ledcontroller_white',
              'device_id': 'dev1',
              'name': 'Vitrines Wit',
              'original_name': 'White',
            },
            {
              'entity_id': 'input_boolean.guests',
              'device_id': null,
              'name': null,
              'original_name': 'Guests',
            },
            // An entity of the older kind as a Home Assistant from before
            // 2026.6 lists it: its device's name is in its own.
            {
              'entity_id': 'sensor.older_kind',
              'device_id': 'dev1',
              'has_entity_name': false,
              'name': null,
              'original_name': '$_controller uptime',
            },
          ],
          'frontend/get_translations' => {'resources': <String, Object?>{}},
          _ => null,
        };
        socket.add(
          jsonEncode({
            'id': msg['id'],
            'type': 'result',
            'success': true,
            'result': result,
          }),
        );
      });
    });
    addTearDown(() => server.close(force: true));
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://127.0.0.1:${server.port}',
      'ks.ha.token': 'token',
    });
    final bus = EventBus();
    final log = Logger();
    final settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    final ha = HomeAssistantManager(bus, CommandRegistry(log), log, settings)
      // A kiosk whose start page is a native dashboard has no page to read.
      ..pageInUse = () => false;
    final got = await ha.listEntities();
    final byId = {for (final e in got!) '${e['entity_id']}': e};
    for (final MapEntry(:key, :value) in _listed.entries) {
      expect((byId[key]!['name'], byId[key]!['device']), value, reason: key);
    }
    expect(byId['sensor.no_name_at_all']!['name'], 'No Name At All');
    expect(
      (
        byId['sensor.older_kind']!['name'],
        byId['sensor.older_kind']!['device'],
      ),
      ('Uptime', _controller),
    );
  });

  test("the list read from the page's hass names each entity the same "
      'way', () async {
    final dir = await Directory.systemTemp.createTemp('entity-names');
    addTearDown(() => dir.delete(recursive: true));
    final hass = {
      'language': 'nl',
      'config': {'version': '2026.12.2'},
      'states': {for (final s in _states) s['entity_id']: s},
      'areas': <String, Object?>{},
      'devices': {
        'dev1': {'id': 'dev1', 'name': 'H801', 'name_by_user': _controller},
      },
      // The registry for display as Home Assistant's frontend keeps it:
      // `name` is the one a person set, else the integration's.
      'entities': {
        'light.woonkamer_vitrines_rgbw_ledcontroller': {'device_id': 'dev1'},
        'light.woonkamer_vitrines_rgbw_ledcontroller_rgb': {
          'device_id': 'dev1',
          'name': 'Vitrines RGB',
        },
        'light.woonkamer_vitrines_rgbw_ledcontroller_white': {
          'device_id': 'dev1',
          'name': 'Vitrines Wit',
        },
        'input_boolean.guests': {'name': 'Guests'},
        // An entity of the older kind. A Home Assistant from 2026.6 on
        // has taken its device's name off already, an older one has not.
        'sensor.older_kind': {'device_id': 'dev1', 'name': 'Uptime'},
      },
    };
    final older = {
      ...hass,
      'config': {'version': '2025.11.3'},
      'entities': {
        ...hass['entities']! as Map,
        'sensor.older_kind': {
          'device_id': 'dev1',
          'name': '$_controller uptime',
        },
        // The newer kind keeps a name that starts like its device's.
        'light.woonkamer_vitrines_rgbw_ledcontroller_rgb': {
          'device_id': 'dev1',
          'name': 'Vitrines RGB',
          'has_entity_name': true,
        },
      },
    };
    final harness = File('${dir.path}/harness.mjs');
    await harness.writeAsString('''
import { runInNewContext } from 'node:vm';
const out = [];
for (const hass of ${jsonEncode([hass, older])}) {
  const document = { querySelector: () => ({ hass }) };
  out.push(JSON.parse(runInNewContext(${jsonEncode(entityListScript)}, { document, window: {} })));
}
console.log(JSON.stringify(out));
''');
    final result = await Process.run('node', [harness.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final lists = jsonDecode((result.stdout as String).trim()) as List;
    // The same names from a current Home Assistant and from an older one.
    for (final decoded in lists.cast<Map>()) {
      final byId = {
        for (final e in (decoded['entities'] as List).cast<Map>())
          '${e['entity_id']}': e,
      };
      for (final MapEntry(:key, :value) in _listed.entries) {
        expect((byId[key]!['name'], byId[key]!['device']), value, reason: key);
      }
      expect(
        (
          byId['sensor.older_kind']!['name'],
          byId['sensor.older_kind']!['device'],
        ),
        ('Uptime', _controller),
      );
      // The page has no prettified id to offer: the id as it is, as before.
      expect(byId['sensor.no_name_at_all']!['name'], 'sensor.no_name_at_all');
    }
  });

  group('EntityStore', () {
    const rgb = 'light.woonkamer_vitrines_rgbw_ledcontroller_rgb';
    Map<String, Object?> state(String name) => {
      's': 'on',
      'a': {'friendly_name': name},
    };

    test('a state has its short name once Home Assistant gave it, and its '
        'full name either way', () {
      final store = EntityStore()
        ..applyCompressed({
          'a': {rgb: state('$_controller Vitrines RGB')},
        });
      expect(store[rgb]!.shortName, '$_controller Vitrines RGB');
      var told = 0;
      store.watch(rgb).addListener(() => told++);
      store.applyNames({rgb: 'Vitrines RGB'});
      expect(store[rgb]!.shortName, 'Vitrines RGB');
      // The full name is Home Assistant's, as before.
      expect(store[rgb]!.friendlyName, '$_controller Vitrines RGB');
      expect(told, 1);
      // The same name again draws nothing again.
      store.applyNames({rgb: 'Vitrines RGB'});
      expect(told, 1);
      // A state change keeps it.
      store.applyCompressed({
        'c': {
          rgb: {
            '+': {'s': 'off'},
          },
        },
      });
      expect(store[rgb]!.state, 'off');
      expect(store[rgb]!.shortName, 'Vitrines RGB');
      // The name is cleared in Home Assistant: the friendly name again.
      store.applyNames({rgb: null});
      expect(store[rgb]!.shortName, '$_controller Vitrines RGB');
      expect(store.names, isEmpty);
    });

    test('a name known before the state arrives is on the state from its '
        'first frame, from the cache too', () {
      final store = EntityStore()..applyNames({rgb: 'Vitrines RGB'});
      expect(store[rgb], isNull);
      store.seed({rgb: state('$_controller Vitrines RGB')});
      expect(store[rgb]!.shortName, 'Vitrines RGB');
      expect(store[rgb]!.confirmed, isFalse);
      store.applyCompressed({
        'a': {rgb: state('$_controller Vitrines RGB')},
      });
      expect(store[rgb]!.shortName, 'Vitrines RGB');
      expect(store[rgb]!.confirmed, isTrue);
    });

    test('an entity with no name at all goes by its id', () {
      final store = EntityStore()
        ..applyCompressed({
          'a': {
            'sensor.x': {'s': '1', 'a': <String, Object?>{}},
          },
        });
      expect(store['sensor.x']!.shortName, 'sensor.x');
      expect(store['sensor.x']!.friendlyName, 'sensor.x');
    });

    test('non-string and non-numeric attributes fall back cleanly (#2175)', () {
      final state = EntityState(
        entityId: 'sensor.bad_attrs',
        state: '42',
        attributes: const {
          'friendly_name': false,
          'icon': false,
          'device_class': false,
          'unit_of_measurement': false,
          'entity_picture': true,
          'supported_features': 'all',
        },
      );
      expect(state.friendlyName, 'sensor.bad_attrs');
      expect(state.icon, isNull);
      expect(state.deviceClass, isNull);
      expect(state.unit, isNull);
      expect(state.entityPicture, isNull);
      expect(state.supportedFeatures, isNull);
    });
  });

  test('haListEntities and entityListScript ignore boolean and numeric '
      'attributes (#2175)', () async {
    const badStates = [
      {
        'entity_id': 'sensor.bool_false',
        'state': '42',
        'attributes': {
          'friendly_name': false,
          'icon': false,
          'device_class': false,
          'unit_of_measurement': false,
        },
      },
      {
        'entity_id': 'sensor.bool_true',
        'state': '19.5',
        'attributes': {
          'friendly_name': true,
          'icon': 123,
          'device_class': true,
          'unit_of_measurement': 100,
        },
      },
      {
        'entity_id': 'sensor.bad_attrs_map',
        'state': 'ok',
        'attributes': false,
      },
    ];

    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(badStates));
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        if (msg['type'] == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final Object? result = switch (msg['type']) {
          'config/area_registry/list' => const <Object?>[],
          'config/device_registry/list' => const <Object?>[],
          'config/entity_registry/list' => [
            {
              'entity_id': 'sensor.bool_false',
              'icon': 'mdi:flash',
            },
          ],
          'frontend/get_translations' => {'resources': <String, Object?>{}},
          _ => null,
        };
        socket.add(
          jsonEncode({
            'id': msg['id'],
            'type': 'result',
            'success': true,
            'result': result,
          }),
        );
      });
    });
    addTearDown(() => server.close(force: true));

    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://127.0.0.1:${server.port}',
      'ks.ha.token': 'token',
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    final ha = HomeAssistantManager(bus, commands, log, settings)
      ..pageInUse = () => false;
    await ha.init();
    addTearDown(ha.dispose);

    final cmdResult = await commands.execute('haListEntities', {
      'icons': true,
    });
    expect(cmdResult.ok, isTrue, reason: '${cmdResult.error}');
    final restById = {
      for (final e in (cmdResult.data as List).cast<Map>())
        '${e['entity_id']}': e,
    };
    expect(restById['sensor.bool_false']!['name'], 'Bool False');
    expect(restById['sensor.bool_false']!['icon'], 'mdi:flash');
    expect(restById['sensor.bool_false']!['device_class'], isNull);
    expect(restById['sensor.bool_false']!['unit'], isNull);
    expect(restById['sensor.bool_false']!['state'], '42');

    expect(restById['sensor.bool_true']!['name'], 'Bool True');
    expect(restById['sensor.bool_true']!['icon'], 'mdi:eye');
    expect(restById['sensor.bool_true']!['device_class'], isNull);
    expect(restById['sensor.bool_true']!['unit'], isNull);
    expect(restById['sensor.bool_true']!['state'], '19.5');

    expect(restById['sensor.bad_attrs_map']!['name'], 'Bad Attrs Map');
    expect(restById['sensor.bad_attrs_map']!['device_class'], isNull);

    final hass = {
      'language': 'en',
      'config': {'version': '2026.12.3'},
      'states': {for (final s in badStates) s['entity_id']: s},
      'areas': <String, Object?>{},
      'devices': <String, Object?>{},
      'entities': {
        'sensor.bool_false': {'icon': 'mdi:flash'},
      },
    };
    final jsRes = await Process.run('node', [
      '--input-type=module',
      '-e',
      '''
import { runInNewContext } from 'node:vm';
const document = { querySelector: () => ({ hass: ${jsonEncode(hass)} }) };
console.log(runInNewContext(${jsonEncode(entityListScript)}, { document, window: {} }));
''',
    ]);
    expect(jsRes.exitCode, 0, reason: '${jsRes.stderr}');
    final pageDecoded = jsonDecode((jsRes.stdout as String).trim()) as Map;
    final pageById = {
      for (final e in (pageDecoded['entities'] as List).cast<Map>())
        '${e['entity_id']}': e,
    };
    expect(pageById['sensor.bool_false']!['name'], 'sensor.bool_false');
    expect(pageById['sensor.bool_false']!['icon'], 'mdi:flash');
    expect(pageById['sensor.bool_false']!['device_class'], isNull);
    expect(pageById['sensor.bool_false']!['unit'], isNull);
    expect(pageById['sensor.bool_true']!['name'], 'sensor.bool_true');
    expect(pageById['sensor.bool_true']!['icon'], isNull);
    expect(pageById['sensor.bool_true']!['device_class'], isNull);
    expect(pageById['sensor.bool_true']!['unit'], isNull);
  });

  test('the names are kept for the next start, for the entities a stored '
      'dashboard still shows', () async {
    final dir = await Directory.systemTemp.createTemp('entity-names');
    addTearDown(() => dir.delete(recursive: true));
    Future<NativeDashboardManager> start() async {
      final log = Logger();
      final manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
      );
      await manager.init();
      addTearDown(manager.dispose);
      return manager;
    }

    Future<Map> written() async {
      final file = File('${dir.path}/ha_words.json');
      for (var i = 0; i < 100; i++) {
        if (file.existsSync()) {
          final raw = jsonDecode(file.readAsStringSync()) as Map;
          if (raw['names'] is Map && (raw['names'] as Map).isNotEmpty) {
            return raw['names'] as Map;
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('the names were not written');
    }

    const rgb = 'light.woonkamer_vitrines_rgbw_ledcontroller_rgb';
    final first = await start();
    await first.put({
      'schema': 1,
      'id': 'home',
      'path': 'home',
      'title': 'Home',
      'views': [
        {
          'path': 'main',
          'title': 'Home',
          'sections': [
            {
              'cards': [
                {'type': 'tile', 'entity': rgb},
              ],
            },
          ],
        },
      ],
    });
    // The socket read the registry entries of what was on screen, one of
    // them an entity of a card removed since.
    first.socket.onNames!({rgb: 'Vitrines RGB', 'light.gone': 'Gone'});
    expect(await written(), {rgb: 'Vitrines RGB', 'light.gone': 'Gone'});
    await pumpEventQueue();

    final next = await start();
    expect(next.entities.names, {rgb: 'Vitrines RGB'});
    // The card's first frame, painted from the state cache, has the name.
    next.entities.seed({
      rgb: {
        's': 'on',
        'a': {'friendly_name': '$_controller Vitrines RGB'},
      },
    });
    expect(next.entities[rgb]!.shortName, 'Vitrines RGB');
  });
}
