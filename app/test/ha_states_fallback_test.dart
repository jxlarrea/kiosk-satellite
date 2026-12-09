import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Home Assistant answers `/api/states` with HTTP 500 when one entity has
/// an attribute it cannot write as JSON. The websocket's `get_states`
/// still answers, without that entity (issue #1793).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding answers every HTTP request with 400. These tests
  // talk to a real server on the loopback.
  setUp(() => HttpOverrides.global = null);

  const states = [
    {
      'entity_id': 'sensor.tablet_battery',
      'state': '100',
      'attributes': {
        'friendly_name': 'Tablet Battery',
        'unit_of_measurement': '%',
        'device_class': 'battery',
      },
    },
    {
      'entity_id': 'light.hall',
      'state': 'on',
      'attributes': {'friendly_name': 'Hall'},
    },
  ];

  /// A Home Assistant stand-in whose `/api/states` answers [restStatus].
  /// [asked] takes each REST path and websocket command in order.
  Future<(HttpServer, HomeAssistantManager)> start(
    List<String> asked, {
    required int restStatus,
    bool socketFails = false,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        asked.add('GET ${request.uri.path}');
        expect(request.headers.value('Authorization'), 'Bearer token');
        request.response.statusCode = restStatus;
        if (restStatus == 200) {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(states));
        }
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        final type = '${msg['type']}';
        if (type == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        asked.add(type);
        final Object? result = switch (type) {
          'get_states' => states,
          'config/area_registry/list' => [
            {'area_id': 'hall', 'name': 'Hallway'},
          ],
          'config/device_registry/list' => const <Object?>[],
          'config/entity_registry/list' => [
            {'entity_id': 'light.hall', 'area_id': 'hall'},
          ],
          'frontend/get_translations' => {
            'resources': {'component.light.title': 'Licht'},
          },
          _ => null,
        };
        socket.add(
          jsonEncode(
            socketFails && type == 'get_states'
                ? {
                    'id': msg['id'],
                    'type': 'result',
                    'success': false,
                    'error': {'code': 'unknown_error'},
                  }
                : {
                    'id': msg['id'],
                    'type': 'result',
                    'success': true,
                    'result': result,
                  },
          ),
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
    return (server, ha);
  }

  test('the REST answer is used when it comes', () async {
    final asked = <String>[];
    final (_, ha) = await start(asked, restStatus: 200);
    final got = await ha.fetchStates();
    expect(got!.map((s) => s['entity_id']), [
      'sensor.tablet_battery',
      'light.hall',
    ]);
    expect(asked, ['GET /api/states']);
  });

  test('a server error on the REST states asks the websocket', () async {
    final asked = <String>[];
    final (_, ha) = await start(asked, restStatus: 500);
    final got = await ha.fetchStates();
    expect(got!.map((s) => s['entity_id']), [
      'sensor.tablet_battery',
      'light.hall',
    ]);
    expect(asked, ['GET /api/states', 'get_states']);
  });

  test('the entity picker lists the entities after a server error', () async {
    final asked = <String>[];
    final (_, ha) = await start(asked, restStatus: 500);
    final got = await ha.listEntities();
    expect(got, isNotNull);
    final byId = {for (final e in got!) '${e['entity_id']}': e};
    expect(byId['sensor.tablet_battery']!['state'], '100 %');
    expect(byId['sensor.tablet_battery']!['name'], 'Tablet Battery');
    expect(byId['light.hall']!['area'], 'Hallway');
    expect(byId['light.hall']!['domain_title'], 'Licht');
    expect(asked.take(2), ['GET /api/states', 'get_states']);
  });

  test('a refused token does not ask the websocket', () async {
    final asked = <String>[];
    final (_, ha) = await start(asked, restStatus: 401);
    expect(await ha.fetchStates(), isNull);
    expect(asked, ['GET /api/states']);
  });

  test('no states when the websocket fails as well', () async {
    final asked = <String>[];
    final (_, ha) = await start(asked, restStatus: 500, socketFails: true);
    expect(await ha.fetchStates(), isNull);
    expect(await ha.listEntities(), isNull);
  });
}
