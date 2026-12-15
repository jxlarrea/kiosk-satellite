import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/json_worker.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/ha_connection_hub.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/voice/voice_requests_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late int socketsOpened;
  late Duration authGreetingDelay;
  late List<Map<String, Object?>> received;
  final activeSockets = <WebSocket>[];

  setUp(() async {
    HttpOverrides.global = null;
    socketsOpened = 0;
    authGreetingDelay = Duration.zero;
    received = [];
    activeSockets.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/api/') {
        final auth = req.headers.value(HttpHeaders.authorizationHeader);
        req.response.statusCode = auth == 'Bearer secret-token' ? 200 : 401;
        req.response.write('{"message":"API running."}');
        await req.response.close();
        return;
      }
      socketsOpened++;
      final ws = await WebSocketTransformer.upgrade(req);
      activeSockets.add(ws);
      void sendWs(Map<String, Object?> payload) {
        if (ws.readyState != WebSocket.open || ws.closeCode != null) return;
        try {
          ws.add(jsonEncode(payload));
        } on StateError {
          // Closed during teardown while background subscribe frames were queued.
        }
      }

      if (authGreetingDelay > Duration.zero) {
        await Future<void>.delayed(authGreetingDelay);
      }
      sendWs({'type': 'auth_required'});
      ws.listen((raw) {
        final msg = (jsonDecode(raw as String) as Map).cast<String, Object?>();
        received.add(msg);
        final type = msg['type'];
        if (type == 'auth') {
          if (msg['access_token'] == 'secret-token') {
            sendWs({'type': 'auth_ok'});
          } else {
            sendWs({'type': 'auth_invalid', 'message': 'Invalid'});
          }
          return;
        }
        final id = msg['id'];
        if (type == 'ping') {
          sendWs({'id': id, 'type': 'pong'});
          return;
        }
        if (type == 'auth/current_user') {
          sendWs({
            'id': id,
            'type': 'result',
            'success': true,
            'result': {'id': 'u1', 'is_admin': true},
          });
          return;
        }
        if (type == 'lovelace/dashboards/list') {
          sendWs({
            'id': id,
            'type': 'result',
            'success': true,
            'result': [
              {
                'id': 'home_panel',
                'url_path': 'dashboard-home',
                'title': 'Home',
                'mode': 'storage',
              },
            ],
          });
          return;
        }
        if (type == 'large_payload') {
          final big = List<String>.filled(2000, 'entity.state.payload.value');
          sendWs({
            'id': id,
            'type': 'result',
            'success': true,
            'result': {'items': big},
          });
          return;
        }
        sendWs({
          'id': id,
          'type': 'result',
          'success': true,
          'result': {'echo': type},
        });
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

  test(
    'reset with unchanged credentials preserves in-flight handshake',
    () async {
      authGreetingDelay = const Duration(milliseconds: 50);
      final hub = makeHub();
      final firstCall = hub.request({'type': 'auth/current_user'});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await hub.reset();
      final secondCall = hub.request({'type': 'lovelace/dashboards/list'});

      final results = await Future.wait([firstCall, secondCall]);
      expect((results[0] as Map)['is_admin'], isTrue);
      expect((results[1] as List).single['url_path'], 'dashboard-home');
      expect(socketsOpened, 1);
      await hub.close();
    },
  );

  test(
    'credential change mid-handshake aborts stale attempt and reconnects cleanly',
    () async {
      authGreetingDelay = const Duration(milliseconds: 60);
      var currentToken = 'stale-token';
      final hub = HaConnectionHub(
        baseUrl: () => 'http://127.0.0.1:${server.port}',
        token: () => currentToken,
        heartbeatInterval: () => const Duration(seconds: 30),
        pongTimeout: () => const Duration(seconds: 10),
        connectTimeout: () => const Duration(seconds: 2),
      );

      Object? staleError;
      final staleFuture = hub
          .request({'type': 'hub_cmd'})
          .catchError((Object e) {
            staleError = e;
            return null;
          });
      await Future<void>.delayed(const Duration(milliseconds: 15));

      currentToken = 'secret-token';
      await hub.reset();

      final dashboards =
          await hub.request({'type': 'lovelace/dashboards/list'}) as List;
      await staleFuture;
      expect(staleError, isA<StateError>());
      expect(dashboards.single['url_path'], 'dashboard-home');
      expect(hub.connected, isTrue);
      expect(socketsOpened, 2);
      await hub.close();
    },
  );

  test(
    'onboarding back-to-back haUrl and haToken updates list dashboards (#1954)',
    () async {
      authGreetingDelay = const Duration(milliseconds: 40);
      SharedPreferences.setMockInitialValues({});
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      final ha = HomeAssistantManager(bus, commands, log, settings);
      final voiceRequests = VoiceRequestsManager(
        bus,
        commands,
        log,
        settings,
        socket: ha.createSocketClient(),
      );
      await ha.init();
      await voiceRequests.init();
      addTearDown(() async {
        await voiceRequests.dispose();
        await ha.dispose();
        await bus.dispose();
      });

      await settings.set(defs.haUrl, 'http://127.0.0.1:${server.port}');
      await settings.set(defs.haToken, 'secret-token');
      final err = await ha.validateConnection();
      expect(err, isNull);

      final dashboards = await ha.listDashboards();
      expect(dashboards, isNotNull);
      expect(
        dashboards!.any((d) => d['url_path'] == 'dashboard-home'),
        isTrue,
      );
    },
  );
}
