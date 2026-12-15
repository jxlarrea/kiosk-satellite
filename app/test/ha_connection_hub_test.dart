import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/json_worker.dart';
import 'package:kiosk_satellite/managers/home_assistant/ha_connection_hub.dart';

void main() {
  late HttpServer server;
  late int socketsOpened;
  late List<Map<String, Object?>> received;
  final activeSockets = <WebSocket>[];

  setUp(() async {
    socketsOpened = 0;
    received = [];
    activeSockets.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      socketsOpened++;
      final ws = await WebSocketTransformer.upgrade(req);
      activeSockets.add(ws);
      ws.add(jsonEncode({'type': 'auth_required'}));
      ws.listen((raw) {
        final msg = (jsonDecode(raw as String) as Map).cast<String, Object?>();
        received.add(msg);
        final type = msg['type'];
        if (ws.readyState != WebSocket.open) return;
        if (type == 'auth') {
          ws.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final id = msg['id'];
        if (type == 'ping') {
          ws.add(jsonEncode({'id': id, 'type': 'pong'}));
          return;
        }
        if (type == 'large_payload') {
          final big = List<String>.filled(2000, 'entity.state.payload.value');
          ws.add(
            jsonEncode({
              'id': id,
              'type': 'result',
              'success': true,
              'result': {'items': big},
            }),
          );
          return;
        }
        ws.add(
          jsonEncode({
            'id': id,
            'type': 'result',
            'success': true,
            'result': {'echo': type},
          }),
        );
      });
    });
  });

  tearDown(() async {
    for (final ws in activeSockets) {
      await ws.close();
    }
    await server.close(force: true);
  });

  HaConnectionHub makeHub() => HaConnectionHub(
    baseUrl: () => 'http://127.0.0.1:${server.port}',
    token: () => 'secret-token',
    heartbeatInterval: () => const Duration(seconds: 30),
    pongTimeout: () => const Duration(seconds: 10),
    connectTimeout: () => const Duration(seconds: 5),
  );

  test(
    'multiplexes hub calls, subscriptions and virtual clients onto one socket',
    () async {
      final hub = makeHub();
      final clientA = hub.createClient();
      final clientB = hub.createClient();

      final results = await Future.wait([
        hub.request({'type': 'hub_cmd'}),
        clientA.request({'type': 'voice_cmd'}),
        clientB.request({'type': 'calendar_cmd'}),
      ]);

      expect(socketsOpened, 1);
      expect(hub.connections, 1);
      expect((results[0] as Map)['echo'], 'hub_cmd');
      expect((results[1] as Map)['echo'], 'voice_cmd');
      expect((results[2] as Map)['echo'], 'calendar_cmd');

      final eventsA = <Map<String, Object?>>[];
      final eventsB = <Map<String, Object?>>[];
      await clientA.subscribe({
        'type': 'subscribe_events',
        'event_type': 'a',
      }, eventsA.add);
      await clientB.subscribe({
        'type': 'subscribe_events',
        'event_type': 'b',
      }, eventsB.add);

      final subA =
          received.firstWhere((m) => m['event_type'] == 'a')['id'] as int;
      final subB =
          received.firstWhere((m) => m['event_type'] == 'b')['id'] as int;

      activeSockets.single.add(
        jsonEncode({
          'id': subA,
          'type': 'event',
          'event': {'tag': 'from_a'},
        }),
      );
      activeSockets.single.add(
        jsonEncode({
          'id': subB,
          'type': 'event',
          'event': {'tag': 'from_b'},
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(eventsA.single['tag'], 'from_a');
      expect(eventsB.single['tag'], 'from_b');

      // Closing clientA unsubscribes only subA and leaves the shared socket
      // and clientB's subscription alive.
      await clientA.close();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(hub.connected, isTrue);
      expect(clientB.connected, isTrue);
      expect(
        received.any(
          (m) => m['type'] == 'unsubscribe_events' && m['subscription'] == subA,
        ),
        isTrue,
      );

      activeSockets.single.add(
        jsonEncode({
          'id': subB,
          'type': 'event',
          'event': {'tag': 'still_alive'},
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(eventsB.last['tag'], 'still_alive');
      expect(socketsOpened, 1);

      await hub.close();
    },
  );

  test(
    'decodes large responses off-thread via JsonWorker in order',
    () async {
      final hub = makeHub();
      final res =
          await hub.request({'type': 'large_payload'}) as Map<String, Object?>;
      final items = res['items'] as List;
      expect(items.length, 2000);
      expect(jsonEncode(res).length, greaterThan(JsonWorker.offThreadFrom));
      expect(socketsOpened, 1);
      await hub.close();
    },
  );
}
