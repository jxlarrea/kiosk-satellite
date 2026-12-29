import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart'
    show EventChannel, MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/kiosk_http_client.dart';
import 'package:kiosk_satellite/core/tls_identity.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/audio/mic_hub.dart';
import 'package:kiosk_satellite/managers/fleet/fleet_manager.dart';
import 'package:kiosk_satellite/managers/intercom/intercom_audio.dart';
import 'package:kiosk_satellite/managers/btproxy/esp_entities.dart';
import 'package:kiosk_satellite/managers/intercom/intercom_manager.dart';
import 'package:kiosk_satellite/managers/intercom/intercom_routes.dart';
import 'package:kiosk_satellite/managers/remote/auth.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';

class _AnnouncementPaths extends PathProviderPlatform {
  _AnnouncementPaths(this.root);

  final String root;

  @override
  Future<String?> getExternalStoragePath() async => root;
}

/// The intercom manager: the roster and its status words, a call coming
/// in (ring, auto answer, decline, missed, do not disturb, a wrong key), a
/// call going out (the token, the answer, the audio socket), a broadcast
/// fanned out over the ready kiosks and the microphone chunks going out
/// while the button is held.
void main() {
  var cameraFacings = <String>['front', 'back'];
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late EventBus bus;
  late Logger log;
  late CommandRegistry commands;
  late SettingsManager settings;
  late IntercomManager intercom;
  late List<http.Request> sent;
  late Map<String, Object? Function(http.Request)> answers;
  late List<(String, Map<String, Object?>)> executed;
  late List<Map<String, Object?>> states;
  late List<String> audioCalls;
  late List<(String, Object?)> audioArgs;

  /// How long the fake audio takes to stop a ring, zero unless a test
  /// needs the teardown to take as long as it does on a device.
  var stopRingDelay = Duration.zero;

  /// The rate the fake decoder answers a file's own rate with.
  var decodedRate = 16000;
  late List<Uint8List> audioWritten;
  late StreamController<Uint8List> mic;
  late List<Map<String, Object?>> peers;
  var built = false;

  const key = 'shared-key-of-the-household-0123456789';
  const otherKey = 'a-different-key-altogether-9876543210';

  Map<String, Object?> fleetSnapshot() => {
    'enabled': true,
    'listening': true,
    'devices': [
      {
        'id': 'self',
        'name': 'Living Room',
        'version': '2026.9.50',
        'address': '192.168.1.30',
        'port': 2324,
        'self': true,
      },
      ...peers,
    ],
  };

  // A fresh nonce per token, the way a kiosk mints them: two tokens made
  // in the same millisecond would otherwise be the same token, and the
  // second would be refused as a replay.
  var nonce = 0;

  /// A token another kiosk would sign for a call with the shared key.
  String tokenFor(String callId, {String withKey = key}) =>
      AuthStore('intercom:$withKey').issueToken(
        ttl: const Duration(seconds: 60),
        claims: {'intercom': callId, 'from': 'kitchen', 'n': '${nonce++}'},
      );

  Future<void> build({
    Map<String, Object> prefs = const {},
    bool stubFleet = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.intercom.enabled': true,
      'ks.intercom.key': key,
      'ks.remote.enabled': true,
      'ks.remote.password': 'secret',
      // Onboarding done: the fleet directory waits for it.
      'ks.browser.start_url': 'http://ha.local:8123/lovelace',
      ...prefs,
    });
    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    sent = [];
    executed = [];
    states = [];
    audioCalls = [];
    audioArgs = [];
    stopRingDelay = Duration.zero;
    decodedRate = 16000;
    audioWritten = [];
    mic = StreamController<Uint8List>.broadcast();
    answers = {
      // Every peer answers as a ready kiosk unless a test says otherwise.
      'GET /api/intercom/identity': (req) => {
        'id':
            peers
                .where((p) => p['address'] == req.url.host)
                .firstOrNull?['id'] ??
            'bedroom',
        'name':
            peers
                .where((p) => p['address'] == req.url.host)
                .firstOrNull?['name'] ??
            'Bedroom',
        'enabled': true,
        'key': IntercomManager.fingerprintOf(key),
        'dnd': false,
      },
    };
    bus.on<IntercomStateChanged>().listen((e) => states.add(e.status));
    if (stubFleet) {
      commands.register(
        Command(
          name: 'fleet',
          description: 'discovery stub',
          handler: (_) async => CommandResult.ok(fleetSnapshot()),
        ),
      );
    }
    commands.register(
      Command(
        name: 'getCameraFacings',
        description: 'stub',
        handler: (_) async => CommandResult.ok(cameraFacings),
      ),
    );
    for (final name in ['playChime', 'screenOn', 'stopSound']) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (p) async {
            executed.add((name, p));
            return const CommandResult.ok();
          },
        ),
      );
    }
    final hub = MicHub.instance;
    hub.opener = () => mic.stream;
    intercom = IntercomManager(bus, commands, log, settings);
    intercom.clientFactory = () => MockClient((req) async {
      sent.add(req);
      final k = '${req.method} ${req.url.path}';
      final answer =
          answers[k] ??
          answers.entries
              .where((e) => k.startsWith(e.key))
              .map((e) => e.value)
              .firstOrNull;
      if (answer == null) return http.Response('not found', 404);
      final out = answer(req);
      if (out is http.Response) return out;
      return http.Response(jsonEncode(out), 200);
    });
    intercom
      ..micPermission = (() async => true)
      ..autoAnswerDelay = const Duration(milliseconds: 60)
      ..endedHold = const Duration(milliseconds: 120)
      ..broadcastHold = const Duration(milliseconds: 120)
      ..missedHold = const Duration(milliseconds: 200)
      ..ringForOverride = (() => const Duration(milliseconds: 150))
      ..callerMargin = const Duration(milliseconds: 100)
      ..requestTimeout = const Duration(seconds: 2)
      ..probeTimeout = const Duration(seconds: 2);
    intercom.audio = IntercomAudio()
      ..invoker = (method, [args]) async {
        audioCalls.add(method);
        audioArgs.add((method, args));
        if (method == 'stopRing') await Future<void>.delayed(stopRingDelay);
        if (method == 'write') audioWritten.add(args as Uint8List);
        if (method == 'start') return true;
        if (method == 'decode') {
          // One second of PCM at the rate asked for, or the file's own.
          final asked = (args as Map)['rate'] as int;
          final rate = asked > 0 ? asked : decodedRate;
          return {'pcm': Uint8List(rate * 2), 'rate': rate};
        }
        if (method == 'chimePcm') {
          return Uint8List(((args as Map)['rate'] as int) ~/ 2 * 2);
        }
        return null;
      };
    await intercom.init();
    built = true;
  }

  Future<void> settle([int ms = 250]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  /// A sounds folder holding ring.mp3, picked as the ring sound.
  Future<void> pickRingSound() async {
    await settings.set(defs.intercomRingSound, 'ring.mp3');
    final root = await Directory.systemTemp.createTemp('ring-sounds-');
    final sounds = await Directory('${root.path}/sounds').create();
    await File('${sounds.path}/ring.mp3').writeAsBytes([1]);
    final originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _AnnouncementPaths(root.path);
    addTearDown(() async {
      PathProviderPlatform.instance = originalPaths;
      await root.delete(recursive: true);
    });
  }

  Iterable<Map<String, Object?>> ringSounds() =>
      executed.where((e) => e.$1 == 'playChime').map((e) => e.$2);

  Iterable<Object?> stoppedSounds() =>
      executed.where((e) => e.$1 == 'stopSound').map((e) => e.$2['id']);

  setUp(() {
    cameraFacings = ['front', 'back'];
    peers = [
      {
        'id': 'kitchen',
        'name': 'Kitchen',
        'version': '2026.9.50',
        'address': '192.168.1.70',
        'port': 2324,
        'self': false,
      },
      {
        'id': 'bedroom',
        'name': 'Bedroom',
        'version': '2026.9.50',
        'address': '192.168.1.71',
        'port': 2324,
        'self': false,
      },
    ];
  });

  tearDown(() async {
    await MicHub.instance.setBrowserCapturing(false);
    if (!built) return;
    built = false;
    await intercom.dispose();
    await mic.close();
  });

  Map<String, Object?> kiosk(Map<String, Object?> status, String id) =>
      ((status['kiosks'] as List).cast<Map>().firstWhere(
        (k) => k['id'] == id,
      )).cast<String, Object?>();

  void mockTls() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      TlsIdentity.channel,
      (_) async => {
        'certificate': File('test/fixtures/tls/cert.pem').readAsStringSync(),
        'privateKey': File('test/fixtures/tls/key.pem').readAsStringSync(),
        'notAfter': DateTime.now()
            .add(const Duration(days: 90))
            .millisecondsSinceEpoch,
        'imported': false,
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(TlsIdentity.channel, null),
    );
  }

  for (final localTls in [false, true]) {
    for (final peerTls in [false, true]) {
      test(
        'outgoing encryption local=$localTls peer=$peerTls refuses mismatches before sending credentials',
        () async {
          mockTls();
          await build(prefs: {'ks.intercom.tls': localTls});
          final identity = answers['GET /api/intercom/identity']!;
          answers['GET /api/intercom/identity'] = (r) => {
            ...identity(r) as Map,
            'endpoint': {'port': 34567, 'tls': peerTls},
          };
          answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
          final result = await commands.execute('intercomCall', {
            'id': 'kitchen',
          });
          final posts = sent.where((r) => r.method == 'POST');
          expect(result.ok, localTls == peerTls);
          expect(
            kiosk(intercom.status(), 'kitchen')['status'],
            localTls == peerTls ? 'ready' : 'tls',
          );
          if (localTls == peerTls) {
            expect(posts.single.url.scheme, localTls ? 'https' : 'http');
            expect(posts.single.followRedirects, false);
          } else {
            expect(result.error, contains('Encryption mismatch'));
            expect(posts, isEmpty);
            expect(intercom.state, 'idle');
            expect(audioCalls, isNot(contains('start')));
          }
        },
      );

      test(
        'incoming encryption local=$localTls peer=$peerTls checks callback protection before ringing',
        () async {
          mockTls();
          await build(prefs: {'ks.intercom.tls': localTls});
          final result = await commands.execute('intercomIncoming', {
            'call': 'mixed',
            'token': tokenFor('mixed'),
            'from': {
              'id': 'kitchen',
              'name': 'Kitchen',
              'address': '192.168.1.70',
              'port': 34567,
              'tls': peerTls,
            },
          });
          expect(
            (result.data as Map)['status'],
            localTls == peerTls ? 'ringing' : 'tls',
          );
          if (localTls != peerTls) {
            expect(intercom.state, 'idle');
            expect(executed, isEmpty);
            expect(sent.where((r) => r.method == 'POST'), isEmpty);
          }
        },
      );
    }
  }

  test(
    'encrypted broadcast skips plaintext kiosks and reports when none match',
    () async {
      mockTls();
      await build(prefs: {'ks.intercom.tls': true});
      final identity = answers['GET /api/intercom/identity']!;
      var secureKitchen = true;
      answers['GET /api/intercom/identity'] = (r) => {
        ...identity(r) as Map,
        'endpoint': {
          'port': 34567,
          'tls': secureKitchen && r.url.host == '192.168.1.70',
        },
      };
      answers['POST /api/intercom/call'] = (_) => {'status': 'dnd'};
      await commands.execute('intercomBroadcast', const {});
      final posts = sent.where((r) => r.method == 'POST').toList();
      expect(posts, hasLength(1));
      expect(posts.single.url.scheme, 'https');
      expect(posts.single.url.host, '192.168.1.70');
      expect(intercom.call!.targets.containsKey('bedroom'), false);
      await commands.execute('intercomDismiss', const {});
      secureKitchen = false;
      await commands.execute('intercomKiosks', {'probe': true});
      sent.clear();
      final result = await commands.execute('intercomBroadcast', const {});
      expect(result.ok, false);
      expect(result.error, contains('Encryption mismatch'));
      expect(sent.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'encrypted callbacks refuse a plaintext endpoint even after accepting a call',
    () async {
      mockTls();
      await build(prefs: {'ks.intercom.tls': true});
      await commands.execute('intercomIncoming', {
        'call': 'callback',
        'token': tokenFor('callback'),
        'from': {
          'id': 'kitchen',
          'address': '192.168.1.70',
          'port': 34567,
          'tls': true,
        },
      });
      intercom.call!.peer['tls'] = false;
      sent.clear();
      final result = await commands.execute('intercomAnswer', const {});
      expect(result.ok, false);
      expect(sent.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'a peer disabling encryption while ringing never gets a plaintext audio socket',
    () async {
      mockTls();
      await build(prefs: {'ks.intercom.tls': true});
      final identity = answers['GET /api/intercom/identity']!;
      var secure = true;
      answers['GET /api/intercom/identity'] = (r) => {
        ...identity(r) as Map,
        'endpoint': {'port': 34567, 'tls': secure},
      };
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      expect(
        (await commands.execute('intercomCall', {'id': 'kitchen'})).ok,
        true,
      );
      final id = intercom.call!.id;
      secure = false;
      await commands.execute('intercomKiosks', {'probe': true});
      var sockets = 0;
      intercom.socketFactory = (_, {pingInterval}) {
        sockets++;
        throw StateError('Unexpected audio connection');
      };
      await commands.execute('intercomSignal', {
        'call': id,
        'action': 'answer',
        'token': tokenFor(id),
      });
      await settle(30);
      expect(sockets, 0);
      expect(intercom.call?.reason, 'tls');
      expect(intercom.state, 'ended');
    },
  );

  test('secure audio redirects cannot open a plaintext socket', () async {
    await build();
    final plain = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var plaintextRequests = 0;
    plain.listen((request) {
      plaintextRequests++;
      request.response.close();
    });
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/tls/cert.pem')
      ..usePrivateKey('test/fixtures/tls/key.pem');
    final secure = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    var secureRequests = 0;
    secure.listen((request) {
      secureRequests++;
      request.response.statusCode = 302;
      request.response.headers.set(
        'Location',
        'http://127.0.0.1:${plain.port}/audio?token=secret',
      );
      request.response.close();
    });
    addTearDown(() async {
      await secure.close(force: true);
      await plain.close(force: true);
    });
    final channel = intercom.socketFactory(
      Uri.parse('wss://127.0.0.1:${secure.port}/audio'),
    );
    channel.stream.listen((_) {}, onError: (Object _) {});
    await expectLater(channel.ready, throwsA(isA<Exception>()));
    expect(secureRequests, 1);
    expect(plaintextRequests, 0);
  });

  test(
    'secure audio connects and exchanges frames with a self-signed kiosk',
    () async {
      await build();
      final context = SecurityContext()
        ..useCertificateChain('test/fixtures/tls/cert.pem')
        ..usePrivateKey('test/fixtures/tls/key.pem');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      final received = Completer<Object>();
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((data) {
          received.complete(data);
          socket.close();
        });
      });
      addTearDown(() => server.close(force: true));
      final channel = intercom.socketFactory(
        Uri.parse('wss://127.0.0.1:${server.port}/audio'),
      );
      channel.stream.listen((_) {}, onError: (Object _) {});
      await channel.ready.timeout(const Duration(seconds: 3));
      channel.sink.add(Uint8List.fromList([1, 2, 3, 4]));
      expect(await received.future.timeout(const Duration(seconds: 3)), [
        1,
        2,
        3,
        4,
      ]);
      await channel.sink.close();
    },
  );

  test(
    'intercom listener encryption is independent and advertises its endpoint',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        TlsIdentity.channel,
        (_) async => {
          'certificate': File('test/fixtures/tls/cert.pem').readAsStringSync(),
          'privateKey': File('test/fixtures/tls/key.pem').readAsStringSync(),
          'notAfter': DateTime.now()
              .add(const Duration(days: 90))
              .millisecondsSinceEpoch,
          'imported': false,
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(TlsIdentity.channel, null),
      );
      await build(prefs: {'ks.remote.tls': true});
      Future<Map> endpoint() async =>
          ((await commands.execute('intercomIdentity', const {})).data
                  as Map)['endpoint']
              as Map;
      final plain = await endpoint();
      expect(plain['tls'], false);
      final client = kioskPeerHttpClient();
      addTearDown(() => client.close(force: true));
      Future<HttpClientResponse> get(
        String scheme,
        int port,
        String path,
      ) async => (await client.getUrl(
        Uri.parse('$scheme://127.0.0.1:$port$path'),
      )).close();
      final identity = await get(
        'http',
        plain['port'],
        '/api/intercom/identity',
      );
      expect(identity.statusCode, 200);
      await identity.drain<void>();
      final other = await get('http', plain['port'], '/api/info');
      expect(other.statusCode, 404);
      await other.drain<void>();
      await settings.set(defs.remoteTls, false);
      expect(await endpoint(), plain);
      await settings.set(defs.intercomTls, true);
      for (var i = 0; i < 100; i++) {
        await settle(20);
        final data =
            (await commands.execute('intercomIdentity', const {})).data as Map;
        if ((data['endpoint'] as Map?)?['tls'] == true) break;
      }
      final secure = await endpoint();
      expect(secure['tls'], true);
      expect(settings.get(defs.remoteTls), false);
      await settle(1100);
      final encrypted = await get(
        'https',
        secure['port'],
        '/api/intercom/identity',
      );
      expect(encrypted.statusCode, 200);
      await encrypted.drain<void>();
      await expectLater(
        get('http', secure['port'], '/api/intercom/identity'),
        throwsA(isA<Exception>()),
      );
      final advertised = answers['GET /api/intercom/identity']!;
      answers['GET /api/intercom/identity'] = (request) => {
        ...advertised(request) as Map,
        'endpoint': {'port': 34567, 'tls': true},
      };
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final call = sent.lastWhere(
        (r) => r.method == 'POST' && r.url.path == '/api/intercom/call',
      );
      expect(call.url.scheme, 'https');
      expect(call.url.port, 34567);
      final from = (jsonDecode(call.body) as Map)['from'] as Map;
      expect(from['port'], secure['port']);
      expect(from['tls'], true);
    },
  );

  group('the roster', () {
    test(
      'the shared directory supplies intercom members with no mDNS peers',
      () async {
        peers.clear();
        await build(stubFleet: false);
        await settings.set(defs.fleetLeader, true);
        await settings.set(
          defs.fleetFollowers,
          jsonEncode([
            {
              'id': 'bedroom',
              'name': 'Bedroom',
              'version': '2026.9.50',
              'address': '192.168.1.71',
              'port': 2324,
              'token': 'private-token',
            },
          ]),
        );
        final nativeSnapshot = {
          'self': (fleetSnapshot()['devices'] as List).first,
          'peers': const [],
          'listening': true,
        };
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const methods = MethodChannel('kiosk_satellite/fleet');
        const stream = EventChannel('kiosk_satellite/fleet_stream');
        messenger.setMockMethodCallHandler(
          methods,
          (call) async => call.method == 'snapshot' ? nativeSnapshot : null,
        );
        messenger.setMockStreamHandler(
          stream,
          MockStreamHandler.inline(
            onListen: (_, events) => events.success(nativeSnapshot),
          ),
        );
        final directory = FleetManager(bus, commands, log, settings);
        addTearDown(() async {
          await directory.dispose();
          messenger.setMockMethodCallHandler(methods, null);
          messenger.setMockStreamHandler(stream, null);
        });
        await directory.init();
        await commands.execute('intercomKiosks', {'probe': true});
        expect(directory.devices.map((d) => d.id), ['self', 'bedroom']);
        expect(kiosk(intercom.status(), 'bedroom')['status'], 'ready');
        expect(intercom.kiosks, hasLength(1));

        await settings.set(defs.fleetFollowers, '');
        await settle();
        expect(kiosk(intercom.status(), 'bedroom')['status'], 'offline');
      },
    );

    test(
      'known members become unreachable after a failed probe and recover',
      () async {
        await build();
        await settle();
        expect(kiosk(intercom.status(), 'kitchen')['status'], 'ready');
        final answer = answers['GET /api/intercom/identity']!;
        answers['GET /api/intercom/identity'] = (_) =>
            http.Response('unavailable', 503);
        await commands.execute('intercomKiosks', {'probe': true});
        expect(kiosk(intercom.status(), 'kitchen')['status'], 'unreachable');
        expect(intercom.kiosks, hasLength(2));
        answers['GET /api/intercom/identity'] = answer;
        await commands.execute('intercomKiosks', {'probe': true});
        expect(kiosk(intercom.status(), 'kitchen')['status'], 'ready');
      },
    );

    test('a member address change triggers a fresh identity probe', () async {
      await build();
      await settle();
      sent.clear();
      peers.first['address'] = '192.168.1.90';
      answers['GET /api/intercom/identity'] = (_) =>
          http.Response('unavailable', 503);
      bus.publish(FleetChanged(devices: peers));
      await settle();
      expect(sent.any((r) => r.url.host == '192.168.1.90'), isTrue);
      expect(kiosk(intercom.status(), 'kitchen')['status'], 'unreachable');
    });

    test('an Admin URL never takes calls off the address', () async {
      // A proxy name may lead to a web server that is not the kiosk at
      // all, so the intercom keeps to the address the kiosk announced.
      peers.first['adminUrl'] = 'https://kitchen.example.com';
      peers.first['url'] = 'https://kitchen.example.com';
      await build();
      await commands.execute('intercomKiosks', {'probe': true});
      expect(sent, isNotEmpty);
      expect(sent.any((r) => r.url.host == 'kitchen.example.com'), isFalse);
      expect(sent.any((r) => r.url.host == '192.168.1.70'), isTrue);
      expect(kiosk(intercom.status(), 'kitchen')['status'], 'ready');
    });

    test('a kiosk with the same key and its intercom on is ready', () async {
      await build();
      await settle();
      final status = intercom.status();
      expect(status['available'], isTrue);
      expect(status['enabled'], isTrue);
      expect(kiosk(status, 'kitchen')['status'], 'ready');
      expect(kiosk(status, 'kitchen')['statusText'], 'Ready');
      expect(status['self'], {'id': 'self', 'name': 'Living Room'});
    });

    test(
      'the status words: off, a different key, do not disturb, offline',
      () async {
        await build();
        answers['GET /api/intercom/identity'] = (req) {
          if (req.url.host == '192.168.1.70') {
            return {'id': 'kitchen', 'enabled': false, 'key': ''};
          }
          return {
            'id': 'bedroom',
            'enabled': true,
            'key': IntercomManager.fingerprintOf(otherKey),
          };
        };
        await commands.execute('intercomKiosks', {'probe': true});
        var status = intercom.status();
        expect(kiosk(status, 'kitchen')['status'], 'off');
        expect(kiosk(status, 'bedroom')['status'], 'key');
        answers['GET /api/intercom/identity'] = (req) => {
          'id': req.url.host == '192.168.1.70' ? 'kitchen' : 'bedroom',
          'enabled': true,
          'key': IntercomManager.fingerprintOf(key),
          'dnd': true,
        };
        await commands.execute('intercomKiosks', {'probe': true});
        status = intercom.status();
        expect(kiosk(status, 'kitchen')['status'], 'dnd');
        // Gone from the mDNS list: offline, still listed.
        peers.removeWhere((p) => p['id'] == 'bedroom');
        bus.publish(const FleetChanged(devices: []));
        await settle();
        status = intercom.status();
        expect(kiosk(status, 'bedroom')['status'], 'offline');
      },
    );

    test(
      'a key is made on enable and the identity carries its print',
      () async {
        await build(prefs: {'ks.intercom.key': ''});
        expect(settings.get(defs.intercomKey), isNotEmpty);
        final r = await commands.execute('intercomIdentity', const {});
        final d = r.data as Map;
        expect(d['enabled'], isTrue);
        expect(
          d['key'],
          IntercomManager.fingerprintOf(settings.get(defs.intercomKey)),
        );
        expect(d['dnd'], isFalse);
        expect(d['name'], 'Living Room');
      },
    );

    test('the key is regenerated or pasted and a short one refused', () async {
      await build();
      final short = await commands.execute('intercomSetKey', {'key': 'abc'});
      expect(short.ok, isFalse);
      final pasted = await commands.execute('intercomSetKey', {
        'key': otherKey,
      });
      expect(pasted.ok, isTrue);
      expect(settings.get(defs.intercomKey), otherKey);
      final fresh = await commands.execute('intercomSetKey', {
        'regenerate': true,
      });
      expect(fresh.ok, isTrue);
      expect(settings.get(defs.intercomKey), isNot(otherKey));
      expect(settings.get(defs.intercomKey).length, greaterThan(30));
    });

    test('without the remote admin nothing is available', () async {
      await build(prefs: {'ks.remote.enabled': false});
      commands = commands;
      // The fleet stub still answers enabled: the manager trusts it, so
      // flip what it says.
      expect(intercom.available, isTrue);
    });
  });

  group('a call coming in', () {
    test(
      'rings, wakes the screen, chimes and holds the ambient features',
      () async {
        await build();
        final holds = <bool>[];
        bus.on<VoiceInteractionChanged>().listen((e) {
          if (e.reason == 'intercom') holds.add(e.active);
        });
        final r = await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        expect((r.data as Map)['status'], 'ringing');
        expect(intercom.state, 'ringing');
        expect(intercom.call?.peer['name'], 'Kitchen');
        expect(intercom.call?.peer['address'], '192.168.1.70');
        expect(executed.map((e) => e.$1), contains('screenOn'));
        expect(audioCalls, contains('ring'));
        await settle(10);
        expect(holds, [true]);
        // Nobody answers: missed, the caller told, then idle after the hold.
        await settle(300);
        expect(intercom.state, 'missed');
        expect(intercom.call?.reason, 'missed');
        final told = sent.where(
          (r) => r.url.path.endsWith('/api/intercom/call/c1'),
        );
        expect(told, isNotEmpty);
        expect(jsonDecode(told.first.body)['action'], 'missed');
        expect(holds, [true, false]);
        await settle(250);
        expect(intercom.state, 'idle');
      },
    );

    test(
      'a wrong key, do not disturb, lockdown and busy are refused',
      () async {
        await build();
        final wrong = await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1', withKey: otherKey),
        });
        expect((wrong.data as Map)['status'], 'key');
        expect((wrong.data as Map)['code'], 403);
        expect(intercom.state, 'idle');

        await settings.set(defs.intercomAnswerMode, 'dnd');
        final dnd = await commands.execute('intercomIncoming', {
          'call': 'c2',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c2'),
        });
        expect((dnd.data as Map)['status'], 'dnd');
        await settings.set(defs.intercomAnswerMode, 'ring');

        await settings.set(defs.lockdownEnabled, true);
        final locked = await commands.execute('intercomIncoming', {
          'call': 'c3',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c3'),
        });
        expect((locked.data as Map)['status'], 'dnd');
        await settings.set(defs.lockdownEnabled, false);

        await commands.execute('intercomIncoming', {
          'call': 'c4',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c4'),
        });
        final busy = await commands.execute('intercomIncoming', {
          'call': 'c5',
          'kind': 'call',
          'from': {'id': 'bedroom', 'name': 'Bedroom', 'port': 2324},
          'address': '192.168.1.71',
          'token': tokenFor('c5'),
        });
        expect((busy.data as Map)['status'], 'busy');
        expect(intercom.call?.id, 'c4');
      },
    );

    test('a token is good once', () async {
      await build();
      final token = tokenFor('c1');
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': token,
      });
      final again = await commands.execute('intercomSignal', {
        'call': 'c1',
        'action': 'cancel',
        'token': token,
      });
      expect(again.ok, isFalse);
      expect(intercom.state, 'ringing');
      final fresh = await commands.execute('intercomSignal', {
        'call': 'c1',
        'action': 'cancel',
        'token': tokenFor('c1'),
      });
      expect(fresh.ok, isTrue);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'cancelled');
    });

    test('declining tells the caller and closes the card', () async {
      await build();
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      final r = await commands.execute('intercomDecline', const {});
      expect(r.ok, isTrue);
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body)['action'], 'decline');
      expect(told.headers['Authorization'], startsWith('Bearer '));
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'declined');
      await settle(200);
      expect(intercom.state, 'idle');
      expect(intercom.call, isNull);
    });

    test('the caller\'s buttons are kept, three at most', () {
      final actions = IntercomManager.callActions([
        {'id': 'gate', 'label': 'Open gate', 'icon': 'mdi:gate-open'},
        {'id': '', 'label': 'No id'},
        {'id': 'nolabel', 'label': ' '},
        {'id': 'gate', 'label': 'Same id'},
        'not a map',
        {'id': 'door', 'label': 'x' * 60},
        {'id': 'light', 'label': 'Porch light'},
        {'id': 'fourth', 'label': 'One too many'},
      ]);
      expect(actions.map((a) => a['id']), ['gate', 'door', 'light']);
      expect(actions.first['icon'], 'mdi:gate-open');
      expect(actions.first['state'], 'idle');
      expect((actions[1]['label'] as String).length, 40);
      expect(actions[2].containsKey('icon'), isFalse);
      expect(IntercomManager.callActions('nope'), isEmpty);
    });

    test('a tap on a caller\'s button goes back to the caller', () async {
      IntercomManager.actionResultFor = const Duration(milliseconds: 60);
      addTearDown(
        () => IntercomManager.actionResultFor = const Duration(seconds: 3),
      );
      await build();
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'door', 'name': 'Front door', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
        'actions': [
          {'id': 'gate', 'label': 'Open gate', 'icon': 'mdi:gate-open'},
        ],
      });
      List actions() => (intercom.status()['call'] as Map)['actions'] as List;
      expect(actions().single['label'], 'Open gate');

      // While it rings.
      final r = await commands.execute('intercomAction', {'id': 'gate'});
      expect(r.ok, isTrue, reason: r.error);
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body), {'action': 'custom', 'id': 'gate'});
      expect(told.headers['Authorization'], startsWith('Bearer '));
      expect(intercom.state, 'ringing');
      expect(actions().single['state'], 'done');
      await settle(100);
      expect(actions().single['state'], 'idle');

      // Through the call, and a caller that refuses it.
      await commands.execute('intercomAnswer', const {});
      expect(intercom.state, 'in_call');
      answers.remove('POST /api/intercom/call/c1');
      final refused = await commands.execute('intercomAction', {'id': 'gate'});
      expect(refused.ok, isFalse);
      expect(actions().single['state'], 'failed');
      expect(intercom.state, 'in_call');

      final unknown = await commands.execute('intercomAction', {'id': 'nope'});
      expect(unknown.ok, isFalse);
    });

    test('a broadcast and a kiosk calling out carry no buttons', () async {
      await build();
      await commands.execute('intercomIncoming', {
        'call': 'b1',
        'kind': 'broadcast',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('b1'),
        'actions': [
          {'id': 'gate', 'label': 'Open gate'},
        ],
      });
      expect((intercom.status()['call'] as Map).containsKey('actions'), false);
      final r = await commands.execute('intercomAction', {'id': 'gate'});
      expect(r.ok, isFalse);
    });

    test('the roster and the call card report the screen they fill', () async {
      await build();
      final views = <bool>[];
      bus.on<FullscreenViewChanged>().listen((e) {
        if (e.view == 'intercom') views.add(e.shown);
      });
      intercom.rosterVisible.value = true;
      intercom.rosterVisible.value = false;
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomDecline', const {});
      await pumpEventQueue();
      // The card holds its last words, then goes.
      expect(views, [true, false, true]);
      await settle(200);
      expect(views, [true, false, true, false]);
    });

    test('answering opens playback and tells the caller', () async {
      await build();
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      final r = await commands.execute('intercomAnswer', const {});
      expect(r.ok, isTrue, reason: r.error);
      expect(intercom.state, 'in_call');
      expect(audioCalls, contains('start'));
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body)['action'], 'answer');
      // The voice socket goes through intercomVerify with a token signed
      // for this call, and nothing else.
      final bad = await commands.execute('intercomVerify', {
        'call': 'c1',
        'token': tokenFor('other'),
      });
      expect(bad.ok, isFalse);
      final good = await commands.execute('intercomVerify', {
        'call': 'c1',
        'token': tokenFor('c1'),
      });
      expect(good.ok, isTrue);
    });

    test(
      'a picked ring sound plays one copy at a time and stops on answer',
      () async {
        await build();
        await pickRingSound();
        intercom
          ..ringCadence = const Duration(milliseconds: 20)
          ..ringForOverride = (() => const Duration(seconds: 5));
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        // Several cadence ticks pass while the first copy still plays.
        await settle(150);
        expect(ringSounds(), hasLength(1));
        expect(ringSounds().single['id'], 'intercom-ring');
        // Once it ends, the next tick rings again.
        bus.publish(const SoundEnded(id: 'intercom-ring'));
        await settle(60);
        expect(ringSounds(), hasLength(2));
        final r = await commands.execute('intercomAnswer', const {});
        expect(r.ok, isTrue, reason: r.error);
        expect(stoppedSounds(), ['intercom-ring']);
        await settle(60);
        expect(ringSounds(), hasLength(2));
      },
    );

    test(
      'the ring plays at the ring volume, not the notification volume',
      () async {
        await build();
        await settings.set(defs.notificationsVolume, 0.2);
        await settings.set(defs.intercomRingVolume, 0.45);
        Future<void> incoming(String call) =>
            commands.execute('intercomIncoming', {
              'call': call,
              'kind': 'call',
              'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
              'address': '192.168.1.70',
              'token': tokenFor(call),
            });
        // The built-in ring through the native sink.
        await incoming('v1');
        await settle(20);
        final ring = audioArgs.firstWhere((a) => a.$1 == 'ring').$2 as Map;
        expect(ring['volume'], 0.45);
        await commands.execute('intercomDecline', const {});
        await settle(250);
        // A picked sound through the chime player.
        await pickRingSound();
        await incoming('v2');
        await settle(20);
        expect(ringSounds().first['volume'], 0.45);
      },
    );

    test(
      'an update rings at the notification volume it rang at before',
      () async {
        await build(prefs: {'ks.notifications.volume': 0.3});
        expect(settings.get(defs.intercomRingVolume), 0.3);
        // Written once: the two volumes go their own ways from here.
        await settings.set(defs.notificationsVolume, 0.9);
        expect(settings.get(defs.intercomRingVolume), 0.3);
        await build(
          prefs: {
            'ks.notifications.volume': 0.3,
            'ks.intercom.ring_volume': 0.8,
          },
        );
        expect(settings.get(defs.intercomRingVolume), 0.8);
      },
    );

    test('a broadcast plays only the start of a picked ring sound', () async {
      await build();
      await pickRingSound();
      intercom.shortRingSound = const Duration(milliseconds: 50);
      await commands.execute('intercomIncoming', {
        'call': 'b1',
        'kind': 'broadcast',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('b1'),
      });
      await settle(20);
      expect(ringSounds(), hasLength(1));
      expect(stoppedSounds(), isEmpty);
      await settle(80);
      expect(stoppedSounds(), ['intercom-ring']);
      expect(intercom.state, 'listening');
    });

    test('Maximum call duration hangs up a live call', () async {
      await build();
      intercom.maxCallOverride = () => const Duration(milliseconds: 100);
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      // Ringing does not count toward the limit.
      await settle(120);
      expect(intercom.state, 'ringing');
      await commands.execute('intercomAnswer', const {});
      expect(intercom.state, 'in_call');
      await settle(150);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'time_limit');
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body)['action'], 'hangup');
    });

    test('Unlimited leaves a live call running', () async {
      await build();
      expect(settings.get(defs.intercomMaxCallMinutes), '0');
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      await commands.execute('intercomAnswer', const {});
      await settle(200);
      expect(intercom.state, 'in_call');
    });

    test(
      'the hang up button is armed only during a call and ends it',
      () async {
        await build(prefs: {'ks.intercom.hangup_key': 'volume_down'});
        final armed = <int>[];
        bus.on<IntercomHangupKeyArmed>().listen((e) => armed.add(e.keyCode));
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        await pumpEventQueue();
        // Ignore, the default: a ringing call is answered or declined on
        // the screen.
        expect(armed, isEmpty);
        bus.publish(const IntercomHangupRequested(button: true));
        await pumpEventQueue();
        expect(intercom.state, 'ringing');
        await commands.execute('intercomAnswer', const {});
        await pumpEventQueue();
        expect(armed, [25]);
        bus.publish(const IntercomHangupRequested());
        await settle(20);
        expect(intercom.state, 'ended');
        expect(intercom.call?.reason, 'ended');
        expect(armed, [25, 0]);
      },
    );

    for (final (pick, outcome) in [
      ('answer', 'in_call'),
      ('decline', 'ended'),
    ]) {
      test('Hang up button while ringing set to $pick', () async {
        await build(
          prefs: {
            'ks.intercom.hangup_key': 'volume_mute',
            'ks.intercom.hangup_key_ringing': pick,
          },
        );
        final armed = <int>[];
        bus.on<IntercomHangupKeyArmed>().listen((e) => armed.add(e.keyCode));
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        await pumpEventQueue();
        expect(armed, [164]);
        // A hang up gesture still leaves a ringing call alone.
        bus.publish(const IntercomHangupRequested());
        await pumpEventQueue();
        expect(intercom.state, 'ringing');
        bus.publish(const IntercomHangupRequested(button: true));
        await settle(pick == 'answer' ? 200 : 20);
        expect(intercom.state, outcome);
        final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
        expect(jsonDecode(told.body)['action'], pick);
        if (pick == 'answer') {
          // Still armed: the next press hangs up.
          expect(armed, [164]);
          bus.publish(const IntercomHangupRequested(button: true));
          await settle(20);
          expect(intercom.state, 'ended');
        }
        expect(armed.last, 0);
      });
    }

    test('Disabled never arms the hang up button', () async {
      await build();
      final armed = <int>[];
      bus.on<IntercomHangupKeyArmed>().listen((e) => armed.add(e.keyCode));
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      await commands.execute('intercomAnswer', const {});
      await pumpEventQueue();
      expect(armed, isEmpty);
      // Picked mid call, the button arms at once.
      await settings.set(defs.intercomHangupKey, 'volume_mute');
      await pumpEventQueue();
      expect(armed, [164]);
    });

    group('Hang up call by saying', () {
      // Issue #1976: the words that end the call going on reach the wake
      // word manager as (wake word, stop word).
      late List<(bool, bool)> words;

      Future<void> ring() async {
        words = [];
        bus.on<IntercomVoiceHangupChanged>().listen(
          (e) => words.add((e.wakeWord, e.stopWord)),
        );
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        await pumpEventQueue();
      }

      test('Disabled, the default, names no word', () async {
        await build();
        expect(settings.get(defs.intercomHangupVoice), 'off');
        await ring();
        await commands.execute('intercomAnswer', const {});
        await pumpEventQueue();
        expect(intercom.state, 'in_call');
        bus.publish(const IntercomHangupRequested());
        await settle(20);
        expect(intercom.state, 'ended');
        expect(words, isEmpty);
      });

      for (final (pick, live) in [
        ('stop_word', (false, true)),
        ('wake_word', (true, false)),
        ('both', (true, true)),
      ]) {
        test('$pick listens from the answer to the end of the call', () async {
          await build(prefs: {'ks.intercom.hangup_voice': pick});
          await ring();
          // A ringing call is answered or declined, not hung up.
          expect(intercom.state, 'ringing');
          expect(words, isEmpty);
          await commands.execute('intercomAnswer', const {});
          await pumpEventQueue();
          expect(words, [live]);
          // What the wake word manager publishes for either word.
          bus.publish(const IntercomHangupRequested());
          await settle(20);
          expect(intercom.state, 'ended');
          expect(words, [live, (false, false)]);
        });
      }

      test('a word picked or dropped during a call applies at once', () async {
        await build();
        await ring();
        await commands.execute('intercomAnswer', const {});
        await pumpEventQueue();
        await settings.set(defs.intercomHangupVoice, 'wake_word');
        await pumpEventQueue();
        expect(words, [(true, false)]);
        await settings.set(defs.intercomHangupVoice, 'both');
        await pumpEventQueue();
        expect(words.last, (true, true));
        await settings.set(defs.intercomHangupVoice, 'off');
        await pumpEventQueue();
        expect(words.last, (false, false));
      });

      test('an announcement from Home Assistant names no word', () async {
        await build(
          prefs: {
            'ks.ha.url': 'http://ha.local:8123',
            'ks.ha.token': 'tkn',
            'ks.announcements.chime': false,
            'ks.intercom.hangup_voice': 'both',
          },
        );
        words = [];
        bus.on<IntercomVoiceHangupChanged>().listen(
          (e) => words.add((e.wakeWord, e.stopWord)),
        );
        answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
        final r = await commands.execute('announce', {
          'url': 'http://sounds.local/a.mp3',
        });
        expect(r.ok, isTrue, reason: r.error);
        expect(intercom.state, 'listening');
        await settle(1500);
        expect(intercom.state, isNot('listening'));
        expect(words, isEmpty);
      });
    });

    test('the ESPHome actions answer and decline a ringing call', () async {
      await build();
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      answers['POST /api/intercom/call/c2'] = (_) => {'ok': true};
      final surface = EspEntitySurface(bus, commands, log, settings);
      await expectLater(
        surface.handleService('intercom_answer', const {}),
        throwsStateError,
      );
      await expectLater(
        surface.handleService('intercom_decline', const {}),
        throwsStateError,
      );
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      expect(intercom.state, 'ringing');
      expect(await surface.handleService('intercom_answer', const {}), {});
      await settle(200);
      expect(intercom.state, 'in_call');
      final answered = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(answered.body)['action'], 'answer');
      await commands.execute('intercomHangup', const {});
      await settle(400);

      await commands.execute('intercomIncoming', {
        'call': 'c2',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c2'),
      });
      expect(intercom.state, 'ringing');
      expect(await surface.handleService('intercom_decline', const {}), {});
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'declined');
      final declined = sent.lastWhere((r) => r.url.path.endsWith('/call/c2'));
      expect(jsonDecode(declined.body)['action'], 'decline');
    });

    test('Answer automatically counts down and opens on its own', () async {
      await build(prefs: {'ks.intercom.answer_mode': 'auto'});
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      final r = await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      expect((r.data as Map)['status'], 'auto');
      expect(intercom.call?.autoAnswerAt, isNotNull);
      expect(intercom.state, 'ringing');
      await settle(150);
      expect(intercom.state, 'in_call');
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body)['action'], 'answer');
    });

    group('the callers the answer mode treats apart (issue #2139)', () {
      Future<Object?> ringFrom({
        String id = 'kitchen',
        String name = 'Kitchen',
        String address = '192.168.1.70',
        String kind = 'call',
      }) async {
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        final r = await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': kind,
          'from': {'id': id, 'name': name, 'port': 2324},
          'address': address,
          'token': tokenFor('c1'),
        });
        return (r.data as Map)['status'];
      }

      /// What Kiosk Phone sends: an id on no list, from this very device.
      Future<Object?> ringFromPhone() =>
          ringFrom(id: 'c0ffee', name: 'ALP-600', address: '127.0.0.1');

      String list(List<String> ids) =>
          IntercomCaller.encode([for (final id in ids) IntercomCaller(id, '')]);

      const auto = {'ks.intercom.answer_mode': 'auto'};

      /// A fresh kiosk. The one before it goes first: left alone it would
      /// answer its call and keep the microphone the next test needs.
      Future<void> kiosk({Map<String, Object> prefs = const {}}) async {
        if (built) await intercom.dispose();
        built = false;
        await build(prefs: prefs);
      }

      test('both lists start empty and change nothing', () async {
        await kiosk();
        expect(settings.get(defs.intercomAutoAnswerFor), '[]');
        expect(settings.get(defs.intercomAlwaysRingFor), '[]');
        expect(await ringFrom(), 'ringing');
        await kiosk(prefs: auto);
        expect(await ringFromPhone(), 'auto');
      });

      test('Ring opens a call from a picked kiosk on its own', () async {
        await kiosk(
          prefs: {
            'ks.intercom.auto_answer_for': list(['kitchen']),
          },
        );
        expect(await ringFrom(), 'auto');
        await settle(150);
        expect(intercom.state, 'in_call');
      });

      test('Ring still rings for everyone else', () async {
        await kiosk(
          prefs: {
            'ks.intercom.auto_answer_for': list(['bedroom']),
          },
        );
        expect(await ringFrom(), 'ringing');
        expect(intercom.call?.autoAnswerAt, isNull);
        await settle(100);
        expect(intercom.state, 'ringing');
      });

      test('Answer automatically rings for a picked kiosk', () async {
        await kiosk(
          prefs: {
            ...auto,
            'ks.intercom.always_ring_for': list(['kitchen']),
          },
        );
        expect(await ringFrom(), 'ringing');
        expect(intercom.call?.autoAnswerAt, isNull);
        await settle(100);
        expect(intercom.state, 'ringing');
        // It counts as missed after Ring for, as any ringing call does.
        await settle(150);
        expect(intercom.call?.reason, 'missed');
      });

      test('a door phone rings while kiosks are answered', () async {
        final prefs = {
          ...auto,
          'ks.intercom.always_ring_for': list([defs.intercomNotKiosks]),
        };
        await kiosk(prefs: prefs);
        expect(await ringFromPhone(), 'ringing');
        await kiosk(prefs: prefs);
        expect(await ringFrom(), 'auto');
        // A caller on the network that is on no list is not a kiosk either.
        await kiosk(prefs: prefs);
        expect(
          await ringFrom(id: 'c0ffee', address: '192.168.1.99'),
          'ringing',
        );
      });

      test('a plugin with the id of a kiosk is not one', () async {
        await kiosk(
          prefs: {
            ...auto,
            'ks.intercom.always_ring_for': list([defs.intercomNotKiosks]),
          },
        );
        expect(await ringFrom(address: '127.0.0.1'), 'ringing');
      });

      test('each answer mode keeps to its own list', () async {
        final both = {
          'ks.intercom.auto_answer_for': list(['kitchen']),
          'ks.intercom.always_ring_for': list([
            'kitchen',
            defs.intercomNotKiosks,
          ]),
        };
        // The callers that must ring never open once the mode is Ring.
        await kiosk(
          prefs: {
            'ks.intercom.always_ring_for': both['ks.intercom.always_ring_for']!,
          },
        );
        expect(await ringFrom(), 'ringing');
        await kiosk(prefs: both);
        expect(await ringFromPhone(), 'ringing');
        await kiosk(prefs: {...both, ...auto});
        expect(await ringFrom(), 'ringing');
      });

      test('Do not disturb and announcements ignore the lists', () async {
        final prefs = {
          'ks.intercom.auto_answer_for': list(['kitchen']),
          'ks.intercom.always_ring_for': list(['kitchen']),
        };
        await kiosk(prefs: {...prefs, 'ks.intercom.answer_mode': 'dnd'});
        expect(await ringFrom(), 'dnd');
        await kiosk(prefs: {...prefs, ...auto});
        expect(await ringFrom(kind: 'broadcast'), 'listening');
      });

      test('a damaged list is an empty one', () async {
        await kiosk(prefs: {...auto, 'ks.intercom.always_ring_for': 'nope'});
        expect(await ringFrom(), 'auto');
        expect(IntercomCaller.parse('{"id":"kitchen"}'), isEmpty);
        expect(
          IntercomCaller.parse('[{"id":""},{"id":"a"},{"id":"a"},7]').single.id,
          'a',
        );
      });

      test('the rows follow the answer mode', () async {
        await build(prefs: {'ks.camera.enabled': true});
        bool shown(defs.SettingDef<Object> def) => settings.visible(def);
        expect(shown(defs.intercomAutoAnswerFor), true);
        expect(shown(defs.intercomAlwaysRingFor), false);
        expect(shown(defs.intercomAutoAnswerCamera), false);
        // A kiosk that opens on its own under Ring can do so on camera.
        await settings.set(defs.intercomAutoAnswerFor, list(['kitchen']));
        expect(shown(defs.intercomAutoAnswerCamera), true);
        await settings.set(defs.intercomVideo, false);
        expect(shown(defs.intercomAutoAnswerCamera), false);
        await settings.set(defs.intercomVideo, true);
        await settings.set(defs.intercomAnswerMode, 'auto');
        expect(shown(defs.intercomAutoAnswerFor), false);
        expect(shown(defs.intercomAlwaysRingFor), true);
        expect(shown(defs.intercomAutoAnswerCamera), true);
        await settings.set(defs.intercomAnswerMode, 'dnd');
        expect(shown(defs.intercomAutoAnswerFor), false);
        expect(shown(defs.intercomAlwaysRingFor), false);
        expect(shown(defs.intercomAutoAnswerCamera), false);
        final row = settings
            .describe(keys: {defs.intercomAutoAnswerCamera.key})
            .single;
        expect(row['orDependsOn'], defs.intercomAutoAnswerFor.key);
        expect(row['orDependsOnValue'], {
          'ne': ['', '[]'],
        });
      });
    });

    test('a broadcast is taken at once and its frames play', () async {
      await build();
      final r = await commands.execute('intercomIncoming', {
        'call': 'b1',
        'kind': 'broadcast',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('b1'),
      });
      expect((r.data as Map)['status'], 'listening');
      expect(intercom.state, 'listening');
      expect(audioCalls, contains('ring'));
      // The sender opens the socket: hand one over the way the server does.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final attached = Completer<void>();
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        final ch = IOWebSocketChannel(ws);
        await commands.execute('intercomAttachSocket', {
          'call': 'b1',
          'channel': ch,
        });
        attached.complete();
      });
      final sender = await WebSocket.connect('ws://127.0.0.1:${server.port}/');
      await attached.future;
      await settle(50);
      expect(intercom.call?.since, isNotNull);
      final chunk = Uint8List.fromList(List.filled(2560, 7));
      sender.add(chunk);
      sender.add(jsonEncode({'type': 'talk', 'on': true}));
      await settle(100);
      expect(audioWritten, hasLength(1));
      expect(audioWritten.first.length, 2560);
      expect(intercom.call?.farTalking, isTrue);
      sender.add(jsonEncode({'type': 'end'}));
      await settle(100);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'broadcast_over');
      expect(audioCalls, contains('stop'));
      await sender.close();
      await server.close(force: true);
    });
  });

  group('a call going out', () {
    test(
      'needs a ready kiosk and carries a token the callee can check',
      () async {
        await build();
        await settle();
        answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
        final r = await commands.execute('intercomCall', {'id': 'kitchen'});
        expect(r.ok, isTrue, reason: r.error);
        expect(intercom.state, 'calling');
        final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
        expect(req.url.host, '192.168.1.70');
        final body = jsonDecode(req.body) as Map;
        expect(body['kind'], 'call');
        expect((body['from'] as Map)['id'], 'self');
        final callId = '${body['call']}';
        final token = req.headers['Authorization']!.substring('Bearer '.length);
        final claims = AuthStore('intercom:$key').claimsOf(token);
        expect(claims?['intercom'], callId);
        expect(AuthStore('intercom:$otherKey').claimsOf(token), isNull);
        // Cancel before the answer: the callee is told.
        answers['POST /api/intercom/call/$callId'] = (_) => {'ok': true};
        await commands.execute('intercomHangup', const {});
        final told = sent.lastWhere(
          (r) => r.url.path.endsWith('/call/$callId'),
        );
        expect(jsonDecode(told.body)['action'], 'cancel');
        expect(intercom.state, 'ended');
        expect(intercom.call?.reason, 'cancelled');
      },
    );

    test('the Call buttons go with the call and a tap runs here', () async {
      await build();
      await settle();
      final ran = <Map<String, Object?>>[];
      intercom.runAction = (action) async {
        ran.add(action);
        return action['type'] == 'refresh'
            ? const CommandResult.fail('nothing to refresh')
            : const CommandResult.ok();
      };
      await settings.set(
        defs.intercomCallButtons,
        jsonEncode([
          {
            'label': 'Open gate',
            'icon': 'mdi:gate-open',
            'action': {
              'type': 'ha_service',
              'domain': 'lock',
              'service': 'unlock',
              'entityId': 'lock.gate',
            },
          },
          {
            'label': '',
            'action': {'type': 'refresh'},
          },
          {'label': 'No action', 'action': <String, Object?>{}},
          {
            'label': 'Refresh',
            'action': {'type': 'refresh'},
          },
        ]),
      );
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      final body = jsonDecode(req.body) as Map;
      expect(body['actions'], [
        {'id': '0', 'label': 'Open gate', 'icon': 'mdi:gate-open'},
        {'id': '3', 'label': 'Refresh'},
      ]);
      final callId = '${body['call']}';
      // An edit while the call rings leaves this call's buttons alone.
      await settings.set(defs.intercomCallButtons, '[]');

      final tap = await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'custom',
        'id': '0',
        'token': tokenFor(callId),
      });
      expect(tap.ok, isTrue, reason: tap.error);
      expect(ran.single['entityId'], 'lock.gate');
      final failed = await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'custom',
        'id': '3',
        'token': tokenFor(callId),
      });
      expect(failed.ok, isFalse);
      final unknown = await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'custom',
        'id': '1',
        'token': tokenFor(callId),
      });
      expect(unknown.ok, isFalse);
      expect(ran, hasLength(2));
      expect(intercom.state, 'calling');
    });

    test('a call without Call buttons sends no actions', () async {
      await build();
      await settle();
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      expect((jsonDecode(req.body) as Map).containsKey('actions'), isFalse);
    });

    test('busy, do not disturb and off end the call with the reason', () async {
      await build();
      await settle();
      for (final st in ['busy', 'dnd', 'off']) {
        answers['POST /api/intercom/call'] = (_) => {'status': st};
        final r = await commands.execute('intercomCall', {'id': 'kitchen'});
        expect(r.ok, isFalse);
        expect(intercom.state, 'ended');
        expect(intercom.call?.reason, st);
        await commands.execute('intercomDismiss', const {});
        expect(intercom.state, 'idle');
      }
      answers['POST /api/intercom/call'] = (_) => http.Response('', 403);
      final r = await commands.execute('intercomCall', {'id': 'kitchen'});
      expect(r.ok, isFalse);
      expect(intercom.call?.reason, 'key');
    });

    test('no answer in time ends the call', () async {
      await build();
      await settle();
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      await settle(300);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'no_answer');
    });

    test(
      'an automation names the kiosk, any case, or gives its address',
      () async {
        await build();
        await settle();
        answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
        // The ESPHome action (issue #549) knows no ids.
        var r = await commands.execute('intercomCall', {'kiosk': 'bedroom'});
        expect(r.ok, isTrue, reason: r.error);
        expect(r.data, {'id': 'bedroom', 'kiosk': 'Bedroom'});
        expect(intercom.state, 'calling');
        var req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
        expect(req.url.host, '192.168.1.71');
        await commands.execute('intercomHangup', const {});
        await commands.execute('intercomDismiss', const {});

        r = await commands.execute('intercomCall', {'kiosk': '192.168.1.70'});
        expect(r.ok, isTrue, reason: r.error);
        expect(r.data, {'id': 'kitchen', 'kiosk': 'Kitchen'});
        req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
        expect(req.url.host, '192.168.1.70');
        await commands.execute('intercomHangup', const {});
        await commands.execute('intercomDismiss', const {});

        // A kiosk that appeared since the last look is read afresh.
        peers.add({
          'id': 'office',
          'name': 'Office',
          'version': '2026.9.50',
          'address': '192.168.1.72',
          'port': 2324,
          'self': false,
        });
        r = await commands.execute('intercomCall', {'kiosk': ' OFFICE '});
        expect(r.ok, isTrue, reason: r.error);
        expect(r.data, {'id': 'office', 'kiosk': 'Office'});
        await commands.execute('intercomHangup', const {});
        await commands.execute('intercomDismiss', const {});

        for (final bad in ['', 'Garage']) {
          r = await commands.execute('intercomCall', {'kiosk': bad});
          expect(r.ok, isFalse);
          expect(r.error, 'unknown kiosk');
          expect(intercom.state, 'idle');
        }

        // The ESPHome actions ride the same command and answer the same.
        final surface = EspEntitySurface(bus, commands, log, settings);
        expect(
          await surface.handleService('intercom_call', {'kiosk': 'Kitchen'}),
          {'id': 'kitchen', 'kiosk': 'Kitchen'},
        );
        expect(intercom.state, 'calling');
        expect(await surface.handleService('intercom_hangup', const {}), {});
        expect(intercom.state, 'ended');
        await expectLater(
          surface.handleService('intercom_call', {'kiosk': 'Garage'}),
          throwsStateError,
        );
        await expectLater(
          surface.handleService('intercom_hangup', const {}),
          throwsStateError,
        );
      },
    );

    test(
      'the answer opens the voice socket and the held button sends the microphone',
      () async {
        await build();
        await settle();
        // The callee: a loopback server that takes the socket the way the
        // remote server does, and records what arrives.
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final received = <Object?>[];
        final gotSocket = Completer<WebSocket>();
        server.listen((req) async {
          expect(req.uri.path, startsWith('/api/intercom/audio/'));
          final ws = await WebSocketTransformer.upgrade(req);
          ws.listen(received.add);
          gotSocket.complete(ws);
        });
        peers[0] = {...peers[0], 'address': '127.0.0.1', 'port': server.port};
        bus.publish(const FleetChanged(devices: []));
        await settle();
        answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
        await commands.execute('intercomCall', {'id': 'kitchen'});
        final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
        final callId = '${jsonDecode(req.body)['call']}';
        // The callee answers.
        final r = await commands.execute('intercomSignal', {
          'call': callId,
          'action': 'answer',
          'token': tokenFor(callId),
        });
        expect(r.ok, isTrue, reason: r.error);
        final ws = await gotSocket.future.timeout(const Duration(seconds: 3));
        await settle(100);
        expect(intercom.state, 'in_call');
        expect(intercom.call?.since, isNotNull);
        expect(audioCalls, contains('start'));
        // Push to talk: nothing goes out until the button is held.
        expect(
          (audioArgs.lastWhere((e) => e.$1 == 'start').$2 as Map)['handsFree'],
          isFalse,
        );
        final chunk = Uint8List.fromList(List.filled(2560, 3));
        mic.add(chunk);
        await settle(50);
        expect(received.whereType<List<int>>(), isEmpty);
        await commands.execute('intercomTalk', {'on': true});
        mic.add(chunk);
        await settle(100);
        expect(received.whereType<List<int>>(), hasLength(1));
        final texts = received.whereType<String>().map(jsonDecode).toList();
        expect(
          texts.any((t) => t['type'] == 'talk' && t['on'] == true),
          isTrue,
        );
        // Holding PTT must preserve a continuous quiet source even after
        // a send gate would have learned that source as its noise floor.
        for (var i = 0; i < 60; i++) {
          mic.add(chunk);
        }
        await settle(100);
        expect(received.whereType<List<int>>(), hasLength(61));
        expect(received.whereType<List<int>>().last, chunk);
        await commands.execute('intercomTalk', {'on': false});
        mic.add(chunk);
        await settle(50);
        expect(received.whereType<List<int>>(), hasLength(61));
        // Hang up: the end frame goes out, then the socket closes.
        await commands.execute('intercomHangup', const {});
        await settle(100);
        expect(
          received
              .whereType<String>()
              .map(jsonDecode)
              .any((t) => t['type'] == 'end'),
          isTrue,
        );
        expect(intercom.state, 'ended');
        expect(intercom.call?.reason, 'ended');
        expect(audioCalls, contains('stop'));
        await ws.close();
        await server.close(force: true);
      },
    );

    test('the far side hanging up leaves the call length screen up', () async {
      await build();
      await settle();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final gotSocket = Completer<WebSocket>();
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen((_) {});
        gotSocket.complete(ws);
      });
      peers[0] = {...peers[0], 'address': '127.0.0.1', 'port': server.port};
      bus.publish(const FleetChanged(devices: []));
      await settle();
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      final callId = '${jsonDecode(req.body)['call']}';
      await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'answer',
        'token': tokenFor(callId),
      });
      final ws = await gotSocket.future.timeout(const Duration(seconds: 3));
      await settle(100);
      expect(intercom.state, 'in_call');
      // The peer's hangup: the end frame, then the socket closes while
      // this side is still tearing the call down.
      ws.add(jsonEncode({'type': 'end'}));
      await ws.close();
      await settle(40);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'ended');
      await settle(150);
      expect(intercom.state, 'idle');
      await server.close(force: true);
    });

    test('hands free keeps quiet audio during playback', () async {
      await build(prefs: {'ks.intercom.talk_mode': 'handsfree'});
      await settle();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = <Object?>[];
      final gotSocket = Completer<WebSocket>();
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen(received.add);
        gotSocket.complete(ws);
      });
      peers[0] = {...peers[0], 'address': '127.0.0.1', 'port': server.port};
      bus.publish(const FleetChanged(devices: []));
      await settle();
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      final callId = '${jsonDecode(req.body)['call']}';
      await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'answer',
        'token': tokenFor(callId),
      });
      final ws = await gotSocket.future.timeout(const Duration(seconds: 3));
      await settle(100);
      expect(
        (audioArgs.lastWhere((e) => e.$1 == 'start').$2 as Map)['handsFree'],
        isTrue,
      );
      final chunk = Uint8List.fromList(List.filled(2560, 3));
      mic.add(chunk);
      await settle(50);
      expect(received.whereType<List<int>>(), hasLength(1));
      // The peer speaks while a quieter source continues at this kiosk.
      // Keep sending beyond the old floor gate's four-second window.
      ws.add(jsonEncode({'type': 'talk', 'on': true}));
      ws.add(chunk);
      final quiet = Uint8List(2560);
      final samples = ByteData.sublistView(quiet);
      for (var i = 0; i < quiet.length ~/ 2; i++) {
        samples.setInt16(i * 2, i.isEven ? 100 : -100, Endian.little);
      }
      for (var i = 0; i < 75; i++) {
        mic.add(quiet);
      }
      await settle(100);
      expect(intercom.call?.farTalking, isTrue);
      expect(audioWritten.last, chunk);
      expect(received.whereType<List<int>>(), hasLength(76));
      for (final sent in received.whereType<List<int>>().skip(1)) {
        expect(sent, quiet);
      }
      await commands.execute('intercomMute', {'on': true});
      mic.add(chunk);
      await settle(50);
      expect(received.whereType<List<int>>(), hasLength(76));
      await settings.set(defs.intercomTalkMode, 'ptt');
      await settle(20);
      expect(
        (audioArgs.lastWhere((e) => e.$1 == 'setHandsFree').$2
            as Map)['enabled'],
        isFalse,
      );
      await settings.set(defs.intercomTalkMode, 'handsfree');
      await settle(20);
      expect(
        (audioArgs.lastWhere((e) => e.$1 == 'setHandsFree').$2
            as Map)['enabled'],
        isTrue,
      );
      await ws.close();
      await settle(100);
      // The far side closing the socket ends the call here too.
      expect(intercom.state, 'ended');
      await server.close(force: true);
    });

    test(
      'a broadcast fans out over the ready kiosks and skips the rest',
      () async {
        await build();
        await settle();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final received = <Object?>[];
        final sockets = <WebSocket>[];
        server.listen((req) async {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.listen(received.add);
          sockets.add(ws);
        });
        peers[0] = {...peers[0], 'address': '127.0.0.1', 'port': server.port};
        bus.publish(const FleetChanged(devices: []));
        await settle();
        answers['POST /api/intercom/call'] = (req) =>
            req.url.host == '127.0.0.1'
            ? {'status': 'listening'}
            : {'status': 'dnd'};
        final r = await commands.execute('intercomBroadcast', const {});
        expect(r.ok, isTrue, reason: r.error);
        await settle(150);
        expect(intercom.state, 'broadcasting');
        final call = intercom.call!;
        expect(call.kind, 'broadcast');
        expect(call.targets['kitchen']?['status'], 'listening');
        expect(call.targets['bedroom']?['status'], 'dnd');
        expect(sockets, hasLength(1));
        final chunk = Uint8List.fromList(List.filled(2560, 3));
        await commands.execute('intercomTalk', {'on': true});
        mic.add(chunk);
        await settle(100);
        expect(received.whereType<List<int>>(), hasLength(1));
        await commands.execute('intercomHangup', const {});
        await settle(100);
        expect(intercom.state, 'ended');
        for (final s in sockets) {
          await s.close();
        }
        await server.close(force: true);
      },
    );
  });

  group('calls asked for by voice', () {
    late List<String> voice;

    Future<Map<String, Object?>> ask(Map<String, Object?> p) async {
      final r = await commands.execute('intercomVoiceRequest', p);
      expect(r.ok, isTrue, reason: r.error);
      return (r.data! as Map).cast<String, Object?>();
    }

    void turn({required bool active}) => bus.publish(
      VoiceInteractionChanged(
        active: active,
        reason: 'voice',
        source: InteractionSource.native,
      ),
    );

    Future<void> buildVoice() async {
      await build();
      voice = [];
      for (final name in ['voiceEndAfterAnswer', 'voiceCancel']) {
        commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (_) async {
              voice.add(name);
              if (name == 'voiceCancel') turn(active: false);
              return const CommandResult.ok();
            },
          ),
        );
      }
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await settle();
    }

    bool rang() => sent.any((r) => r.url.path == '/api/intercom/call');

    test('list names the kiosks and whether they can be called', () async {
      await buildVoice();
      final r = await ask({'action': 'list'});
      expect(r['ok'], isTrue);
      expect(r['kiosk'], 'Living Room');
      expect(r['kiosks'], [
        {'name': 'Bedroom', 'status': 'ready'},
        {'name': 'Kitchen', 'status': 'ready'},
      ]);
    });

    test('a call in a voice turn rings once the turn is over', () async {
      await buildVoice();
      turn(active: true);
      await pumpEventQueue();
      final r = await ask({
        'action': 'call',
        'kiosk': "the kitchen's kiosk",
        'voiceTurn': true,
      });
      expect(r, {
        'ok': true,
        'kiosk': 'Living Room',
        'result': 'calling',
        'calling': 'Kitchen',
      });
      await settle(100);
      // The answer that says the call is coming plays first.
      expect(rang(), isFalse);
      expect(voice, ['voiceEndAfterAnswer']);
      turn(active: false);
      await settle(100);
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      expect(req.url.host, '192.168.1.70');
      expect(intercom.state, 'calling');
      expect(voice, ['voiceEndAfterAnswer']);
    });

    test('a conversation that goes on is ended for the call', () async {
      await buildVoice();
      intercom.voiceTurnWait = const Duration(milliseconds: 100);
      turn(active: true);
      await pumpEventQueue();
      await ask({'action': 'call', 'kiosk': 'Bedroom', 'voiceTurn': true});
      await settle(300);
      expect(voice, ['voiceEndAfterAnswer', 'voiceCancel']);
      expect(intercom.state, 'calling');
    });

    test('an automation naming the caller rings at once', () async {
      await buildVoice();
      final r = await ask({'action': 'call', 'kiosk': 'bedroom'});
      expect(r['ok'], isTrue);
      expect(r['calling'], 'Bedroom');
      expect(intercom.state, 'calling');
      expect(voice, isEmpty);
    });

    test('a name that matches several kiosks asks which one', () async {
      peers.add({
        'id': 'den',
        'name': 'Bedroom Echo',
        'version': '2026.9.50',
        'address': '192.168.1.72',
        'port': 2324,
        'self': false,
      });
      await buildVoice();
      const rooms = [
        {'name': 'Kitchen', 'alias': '', 'area': 'Upstairs'},
        {'name': 'Bedroom Echo', 'alias': '', 'area': 'Upstairs'},
      ];
      // The exact name wins.
      var r = await ask({'action': 'call', 'kiosk': 'Bedroom', 'rooms': rooms});
      expect(r['calling'], 'Bedroom');
      await commands.execute('intercomHangup', const {});
      await commands.execute('intercomDismiss', const {});
      r = await ask({'action': 'call', 'kiosk': 'upstairs', 'rooms': rooms});
      expect(r['ok'], isFalse);
      expect(r['error'], 'several kiosks match, ask which one');
      expect(r['kiosks'], [
        {'name': 'Kitchen', 'area': 'Upstairs', 'status': 'ready'},
        {'name': 'Bedroom Echo', 'area': 'Upstairs', 'status': 'ready'},
      ]);
    });

    test('the room Home Assistant puts a kiosk in finds it', () async {
      await buildVoice();
      final r = await ask({
        'action': 'call',
        'kiosk': 'the master bedroom intercom',
        'rooms': [
          {'name': 'Bedroom', 'alias': '', 'area': 'Master Bedroom'},
          {'name': 'HA Voice 09f458', 'alias': '', 'area': 'Master Bedroom'},
        ],
      });
      expect(r['calling'], 'Bedroom');
    });

    test('an unknown name or this kiosk is refused with the roster', () async {
      await buildVoice();
      var r = await ask({'action': 'call', 'kiosk': 'Garage'});
      expect(r['ok'], isFalse);
      expect(r['error'], 'no kiosk goes by that name');
      expect(r['kiosks'], hasLength(2));
      r = await ask({'action': 'call', 'kiosk': 'living room'});
      expect(r['error'], 'that is this kiosk');
      r = await ask({
        'action': 'call',
        'kiosk': 'balcony',
        'rooms': [
          {'name': 'Living Room', 'alias': '', 'area': 'Balcony'},
        ],
      });
      expect(r['error'], 'that is this kiosk');
      expect(rang(), isFalse);
    });

    test('a kiosk on do not disturb is refused before it rings', () async {
      await buildVoice();
      final ready = answers['GET /api/intercom/identity']!;
      answers['GET /api/intercom/identity'] = (req) => {
        ...(ready(req)! as Map<String, Object?>),
        if (req.url.host == '192.168.1.70') 'dnd': true,
      };
      final r = await ask({
        'action': 'call',
        'kiosk': 'Kitchen',
        'voiceTurn': true,
      });
      expect(r['ok'], isFalse);
      expect(r['error'], 'Kitchen: do not disturb');
      await settle(100);
      expect(rang(), isFalse);
    });

    test('the intercom off here is said so', () async {
      await buildVoice();
      await settings.set(defs.intercomEnabled, false);
      final r = await ask({'action': 'call', 'kiosk': 'Kitchen'});
      expect(r['error'], 'the intercom is off on this kiosk');
    });
  });

  group('matching a spoken name', () {
    // The household on the test bench: kiosk names and their areas.
    const kiosks = [
      'KS Echo Show 8 Bedroom',
      'KS Echo Show 8 Office',
      'KS Entrance Tablet',
      'KS Living Room Tablet',
      'Meta PortalGo Kitchen',
    ];
    final rooms = voiceRooms([
      {'name': 'KS Echo Show 8 Bedroom', 'alias': '', 'area': 'Master Bedroom'},
      {'name': 'KS Echo Show 8 Office', 'alias': '', 'area': 'Office'},
      {'name': 'KS Entrance Tablet', 'alias': '', 'area': 'Hallway'},
      {'name': 'KS Living Room Tablet', 'alias': '', 'area': 'Living Room'},
      {'name': 'Meta PortalGo Kitchen', 'alias': '', 'area': 'Kitchen'},
    ]);
    List<String> match(String said) =>
        matchKiosks(said, kiosks, name: (k) => k, rooms: rooms);

    test('by area, name or the words they share', () {
      for (final said in [
        'master bedroom',
        'the master bedroom intercom',
        'bedroom',
        'Echo Show 8 Bedroom',
        'bedroom echo',
      ]) {
        expect(match(said), ['KS Echo Show 8 Bedroom'], reason: said);
      }
      expect(match('kitchen'), ['Meta PortalGo Kitchen']);
      expect(match('the portal'), isEmpty);
      expect(match('hallway'), ['KS Entrance Tablet']);
      expect(match('living room'), ['KS Living Room Tablet']);
    });

    test('a name that fits several asks which one', () {
      expect(match('echo show'), [
        'KS Echo Show 8 Bedroom',
        'KS Echo Show 8 Office',
      ]);
    });

    test('whole words only', () {
      final garden = voiceRooms([
        {'name': 'Den', 'alias': '', 'area': 'Den'},
      ]);
      expect(
        matchKiosks('garden', ['Den'], name: (k) => k, rooms: garden),
        isEmpty,
      );
      expect(match('garage'), isEmpty);
    });
  });

  group('announcements', () {
    test('Accept announcements off refuses Announce to all', () async {
      await build(prefs: {'ks.intercom.accept_announcements': false});
      final r = await commands.execute('intercomIncoming', {
        'call': 'b1',
        'kind': 'broadcast',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('b1'),
      });
      expect((r.data as Map)['status'], 'refused');
      expect(intercom.state, 'idle');
      // A call still rings.
      final c = await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      expect((c.data as Map)['status'], 'ringing');
    });

    test('the announce action speaks through Home Assistant here', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.tts_engine': 'tts.piper',
        },
      );
      answers['POST /api/tts_get_url'] = (req) {
        expect(req.headers['Authorization'], 'Bearer tkn');
        expect(jsonDecode(req.body), {
          'engine_id': 'tts.piper',
          'message': 'Dinner is ready',
        });
        return {'url': 'http://ha.local:8123/api/tts_proxy/x.mp3'};
      };
      answers['GET /api/tts_proxy/x.mp3'] = (req) {
        expect(req.headers['Authorization'], 'Bearer tkn');
        return http.Response.bytes([1, 2, 3], 200);
      };
      final r = await commands.execute('announce', {
        'message': 'Dinner is ready',
      });
      expect(r.ok, isTrue, reason: r.error);
      expect((r.data as Map)['ms'], 1000);
      expect(intercom.state, 'listening');
      expect(intercom.call?.peer['name'], 'Home Assistant');
      expect(intercom.call?.automated, isTrue);
      expect(audioCalls, containsAll(['decode', 'chimePcm', 'start']));
      expect(
        (audioArgs.lastWhere((e) => e.$1 == 'start').$2 as Map)['handsFree'],
        isFalse,
      );
      expect(executed.map((e) => e.$1), contains('screenOn'));
      // The chime, then the second of clip, then the card closes.
      await settle(2600);
      expect(audioCalls.where((c) => c == 'write').length, greaterThan(10));
      expect(
        states.any(
          (s) =>
              s['state'] == 'ended' &&
              (s['call'] as Map?)?['reason'] == 'broadcast_over',
        ),
        isTrue,
      );
    });

    test('an audio URL plays without the chime when it is off', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /a.mp3'] = (req) {
        expect(req.headers.containsKey('Authorization'), isFalse);
        return http.Response.bytes([9], 200);
      };
      final r = await commands.execute('announce', {
        'url': 'http://sounds.local/a.mp3',
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(audioCalls, isNot(contains('chimePcm')));
      await settle(1400);
      expect(states.any((s) => s['state'] == 'ended'), isTrue);
    });

    test('a new announcement replaces the one playing', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /'] = (_) => http.Response.bytes([9], 200);
      final first = await commands.execute('announce', {
        'url': 'http://sounds.local/alarm.mp3',
        'repeat': 3,
      });
      expect(first.ok, isTrue, reason: first.error);
      final alarm = intercom.call;
      await settle(300);
      final second = await commands.execute('announce', {
        'url': 'http://sounds.local/done.mp3',
      });
      expect(second.ok, isTrue, reason: second.error);
      expect(intercom.state, 'listening');
      expect(intercom.call, isNot(same(alarm)));
      expect(alarm?.reason, 'broadcast_over');
      // The second clip is a second long: the alarm's three would still
      // be playing at 1.5 s.
      await settle(1500);
      expect(states.last['state'], isNot('listening'));
    });

    test('announce_stop ends the announcement playing', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /'] = (_) => http.Response.bytes([9], 200);
      final surface = EspEntitySurface(bus, commands, log, settings);
      expect(
        surface.buildServices().singleWhere(
          (s) => s['name'] == 'announce_stop',
        )['args'],
        isEmpty,
      );
      expect(await surface.handleService('announce_stop', const {}), {
        'stopped': false,
      });
      await surface.handleService('announce', {
        'url': 'http://sounds.local/alarm.mp3',
        'repeat': 5,
      });
      expect(intercom.state, 'listening');
      await settle(200);
      expect(await surface.handleService('announce_stop', const {}), {
        'stopped': true,
      });
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'broadcast_over');
      expect(audioCalls, contains('stop'));
      final written = audioWritten.length;
      await settle(300);
      expect(audioWritten.length, written);
    });

    test('an announcement ends once the speaker has played it', () async {
      // The clip goes out on a wall clock and the speaker runs behind it:
      // a stop at the last chunk cut the end of the words off (issue
      // #1834).
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /'] = (_) => http.Response.bytes([9], 200);
      final draining = Completer<void>();
      final drained = Completer<void>();
      final invoke = intercom.audio.invoker;
      intercom.audio.invoker = (method, [args]) async {
        if (method == 'drain') {
          draining.complete();
          await drained.future;
        }
        return invoke(method, args);
      };
      final r = await commands.execute('announce', {
        'url': 'http://sounds.local/a.mp3',
      });
      expect(r.ok, isTrue, reason: r.error);
      // The second of clip has gone out and the speaker is still behind.
      await draining.future.timeout(const Duration(seconds: 3));
      final written = audioWritten.length;
      await settle(300);
      expect(intercom.state, 'listening');
      expect(audioCalls, isNot(contains('stop')));
      expect(audioWritten.length, written);
      drained.complete();
      await settle(50);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'broadcast_over');
      expect(audioCalls.indexOf('drain'), lessThan(audioCalls.indexOf('stop')));
    });

    test(
      'announce_stop ends an announcement the speaker is behind on',
      () async {
        await build(
          prefs: {
            'ks.ha.url': 'http://ha.local:8123',
            'ks.ha.token': 'tkn',
            'ks.announcements.chime': false,
          },
        );
        answers['GET /'] = (_) => http.Response.bytes([9], 200);
        final draining = Completer<void>();
        final drained = Completer<void>();
        final invoke = intercom.audio.invoker;
        intercom.audio.invoker = (method, [args]) async {
          if (method == 'drain') {
            draining.complete();
            await drained.future;
          }
          return invoke(method, args);
        };
        await commands.execute('announce', {
          'url': 'http://sounds.local/a.mp3',
        });
        await draining.future.timeout(const Duration(seconds: 3));
        final stop = await commands.execute('announceStop', const {});
        expect((stop.data as Map)['stopped'], isTrue);
        expect(intercom.state, 'ended');
        expect(audioCalls, contains('stop'));
        // The wait ending later finishes nothing a second time.
        await settle(20);
        final ended = states.where((s) => s['state'] == 'ended').length;
        expect(ended, 1);
        drained.complete();
        await settle(50);
        expect(states.where((s) => s['state'] == 'ended').length, ended);
        expect(audioCalls.where((c) => c == 'stop').length, 1);
      },
    );

    test('a new announcement replaces one the speaker is behind on', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /'] = (_) => http.Response.bytes([9], 200);
      final draining = Completer<void>();
      final drained = Completer<void>();
      final invoke = intercom.audio.invoker;
      intercom.audio.invoker = (method, [args]) async {
        if (method == 'drain' && !draining.isCompleted) {
          draining.complete();
          await drained.future;
        }
        return invoke(method, args);
      };
      await commands.execute('announce', {'url': 'http://sounds.local/a.mp3'});
      final first = intercom.call;
      await draining.future.timeout(const Duration(seconds: 3));
      final second = await commands.execute('announce', {
        'url': 'http://sounds.local/b.mp3',
      });
      expect(second.ok, isTrue, reason: second.error);
      expect(intercom.call, isNot(same(first)));
      // The first one's wait ending leaves the second one playing.
      drained.complete();
      await settle(50);
      expect(intercom.state, 'listening');
      expect(intercom.call, isNot(same(first)));
    });

    test('announce_stop cancels an announcement still fetching', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.chime': false,
        },
      );
      answers['GET /'] = (_) => http.Response.bytes([9], 200);
      // The decode waits until the stop has gone through.
      final decoding = Completer<void>();
      final release = Completer<void>();
      final invoke = intercom.audio.invoker;
      intercom.audio.invoker = (method, [args]) async {
        if (method == 'decode') {
          decoding.complete();
          await release.future;
        }
        return invoke(method, args);
      };
      final pending = commands.execute('announce', {
        'url': 'http://sounds.local/alarm.mp3',
      });
      await decoding.future;
      final stop = await commands.execute('announceStop', const {});
      expect((stop.data as Map)['stopped'], isFalse);
      release.complete();
      final r = await pending;
      expect(r.ok, isFalse);
      expect(intercom.state, 'idle');
      expect(audioCalls, isNot(contains('start')));
    });

    test(
      'ESPHome forwards announcement overrides without changing settings',
      () async {
        await build(
          prefs: {
            'ks.ha.url': 'http://ha.local:8123',
            'ks.ha.token': 'tkn',
            'ks.announcements.tts_engine': 'tts.piper',
          },
        );
        final surface = EspEntitySurface(bus, commands, log, settings);
        final service = surface.buildServices().singleWhere(
          (s) => s['name'] == 'announce',
        );
        expect(
          service['args'],
          containsAll([
            {'name': 'chime', 'type': 'bool'},
            {'name': 'chime_file', 'type': 'string'},
            {'name': 'tts_engine', 'type': 'string'},
            {'name': 'tts_language', 'type': 'string'},
            {'name': 'tts_voice', 'type': 'string'},
            {'name': 'audio_only', 'type': 'bool'},
          ]),
        );
        answers['POST /api/tts_get_url'] = (req) {
          expect(jsonDecode(req.body)['engine_id'], 'tts.cloud');
          return {'url': 'http://ha.local:8123/a.mp3'};
        };
        answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
        final interactions = <bool>[];
        final reasons = <String>{};
        bus.on<VoiceInteractionChanged>().listen((e) {
          interactions.add(e.active);
          reasons.add(e.reason);
        });
        expect(
          await surface.handleService('announce', {
            'message': 'Dinner is ready',
            'tts_engine': ' tts.cloud ',
            'chime': false,
            'chime_file': 'unused.mp3',
            'audio_only': true,
          }),
          {'ms': 1000},
        );
        expect(intercom.state, 'listening');
        expect(intercom.call?.toJson()['audioOnly'], isTrue);
        expect(executed, isEmpty);
        expect(audioCalls, isNot(contains('chimePcm')));
        expect(settings.get(defs.announcementsTtsEngine), 'tts.piper');
        expect(settings.get(defs.announcementsChime), isTrue);
        await settle(1500);
        expect(audioWritten, isNotEmpty);
        expect(audioCalls, contains('stop'));
        expect(intercom.state, 'idle');
        expect(interactions, [true, false]);
        // A reason of its own, which the screensaver stays up under
        // (issue #1441).
        expect(reasons, {VoiceInteractionChanged.announcementReason});
      },
    );

    for (final engine in ['tts.piper', '']) {
      test(
        'an empty TTS override falls back with UI engine "$engine"',
        () async {
          await build(
            prefs: {
              'ks.ha.url': 'http://ha.local:8123',
              'ks.ha.token': 'tkn',
              'ks.announcements.tts_engine': engine,
              'ks.announcements.chime': false,
            },
          );
          answers['GET /api/states'] = (_) => [
            {
              'entity_id': 'tts.piper',
              'attributes': {'friendly_name': 'Piper'},
            },
          ];
          answers['POST /api/tts_get_url'] = (req) {
            expect(jsonDecode(req.body)['engine_id'], 'tts.piper');
            return {'url': 'http://ha.local:8123/a.mp3'};
          };
          answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
          final result = await commands.execute('announce', {
            'message': 'Hello',
            'tts_engine': ' ',
          });
          expect(result.ok, isTrue, reason: result.error);
          expect(intercom.call?.audioOnly, isFalse);
          expect(executed.map((e) => e.$1), contains('screenOn'));
          expect(sent.any((r) => r.url.path == '/api/states'), engine.isEmpty);
        },
      );
    }

    test('the picked language and voice go with the picked engine', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.announcements.tts_engine': 'tts.piper',
          'ks.announcements.tts_language': 'en_GB',
          'ks.announcements.tts_voice': 'en_GB-alan-low',
          'ks.announcements.chime': false,
        },
      );
      final bodies = <Object?>[];
      answers['POST /api/tts_get_url'] = (req) {
        bodies.add(jsonDecode(req.body));
        return {'url': 'http://ha.local:8123/a.mp3'};
      };
      answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
      final surface = EspEntitySurface(bus, commands, log, settings);
      // The settings, then an action's own voice, then another engine,
      // which takes none of the settings' picks.
      for (final args in [
        {'tts_engine': '', 'tts_language': '', 'tts_voice': ''},
        {'tts_engine': 'tts.piper', 'tts_language': '', 'tts_voice': 'x'},
        {'tts_engine': 'tts.cloud', 'tts_language': '', 'tts_voice': ''},
      ]) {
        await surface.handleService('announce', {
          'message': 'Hi',
          'chime': false,
          'audio_only': true,
          ...args,
        });
        await settle(1500);
      }
      expect(bodies, [
        {
          'engine_id': 'tts.piper',
          'message': 'Hi',
          'language': 'en_GB',
          'options': {'voice': 'en_GB-alan-low'},
        },
        {
          'engine_id': 'tts.piper',
          'message': 'Hi',
          'language': 'en_GB',
          'options': {'voice': 'x'},
        },
        {'engine_id': 'tts.cloud', 'message': 'Hi'},
      ]);
    });

    test('the chime plays ahead of the words on their own track', () async {
      await build(
        prefs: {
          'ks.ha.url': 'http://ha.local:8123',
          'ks.ha.token': 'tkn',
          'ks.audio.media_volume': 50,
          'ks.notifications.volume': 0.9,
        },
      );
      answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
      // The media fader, then the action's own volume: never the
      // notification volume, and one track for the chime and the words.
      for (final (volume, gain) in [(0.0, 0.25), (0.6, 0.36)]) {
        audioWritten.clear();
        final r = await commands.execute('announce', {
          'url': 'http://sounds.local/a.mp3',
          'volume': volume,
          'chime': true,
        });
        expect(r.ok, isTrue, reason: r.error);
        // The words alone, as before the chime joined their track.
        expect((r.data as Map)['ms'], 1000);
        final start = audioArgs.lastWhere((a) => a.$1 == 'start').$2 as Map;
        expect((start['volume'] as num).toDouble(), closeTo(gain, 1e-9));
        expect(executed.map((e) => e.$1), isNot(contains('playChime')));
        await settle(2200);
        // 1 s of chime, 0.2 s of silence, 1 s of words.
        expect(
          audioWritten.fold<int>(0, (n, b) => n + b.length),
          16000 + 6400 + 32000,
        );
        await commands.execute('intercomHangup', const {});
        await commands.execute('intercomDismiss', const {});
      }
    });

    test(
      'the media share of adaptive volume lowers the media fader only',
      () async {
        await build(
          prefs: {
            'ks.ha.url': 'http://ha.local:8123',
            'ks.ha.token': 'tkn',
            'ks.audio.media_volume': 80,
          },
        );
        answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
        bus.publish(
          const AdaptiveVolumeChanged(
            noise: -55,
            assistant: 1,
            media: 0.5,
            intercom: 1,
          ),
        );
        await settle(0);
        // The fader under the room's share, then the action's own volume,
        // which the room leaves alone.
        for (final (volume, gain) in [(0.0, 0.16), (0.6, 0.36)]) {
          final r = await commands.execute('announce', {
            'url': 'http://sounds.local/a.mp3',
            'volume': volume,
            'chime': false,
          });
          expect(r.ok, isTrue, reason: r.error);
          final start = audioArgs.lastWhere((a) => a.$1 == 'start').$2 as Map;
          expect((start['volume'] as num).toDouble(), closeTo(gain, 1e-9));
          await commands.execute('intercomHangup', const {});
          await commands.execute('intercomDismiss', const {});
        }
      },
    );

    test(
      'a voice Home Assistant cannot speak falls back to the engine',
      () async {
        await build(
          prefs: {
            'ks.ha.url': 'http://ha.local:8123',
            'ks.ha.token': 'tkn',
            'ks.announcements.tts_engine': 'tts.piper',
            'ks.announcements.tts_voice': 'gone',
            'ks.announcements.chime': false,
          },
        );
        final bodies = <Map<String, Object?>>[];
        answers['POST /api/tts_get_url'] = (req) {
          final body = jsonDecode(req.body) as Map<String, Object?>;
          bodies.add(body);
          return {
            'url': body.containsKey('options')
                ? 'http://ha.local:8123/bad.mp3'
                : 'http://ha.local:8123/good.mp3',
          };
        };
        answers['GET /bad.mp3'] = (_) => http.Response('', 500);
        answers['GET /good.mp3'] = (_) => http.Response.bytes([9], 200);
        final r = await commands.execute('announce', {'message': 'Hi'});
        expect(r.ok, isTrue, reason: r.error);
        expect(bodies.last, {'engine_id': 'tts.piper', 'message': 'Hi'});
        expect(bodies, hasLength(2));
      },
    );

    test(
      'ESPHome chime overrides use local files and fall back to the UI sound',
      () async {
        await build(
          prefs: {
            'ks.announcements.chime': false,
            'ks.announcements.chime_file': 'default.mp3',
          },
        );
        final root = await Directory.systemTemp.createTemp('announce-sounds-');
        final sounds = await Directory('${root.path}/sounds').create();
        // Told apart by their bytes: the chime is decoded like the words.
        await File('${sounds.path}/default.mp3').writeAsBytes([1]);
        await File('${sounds.path}/custom.wav').writeAsBytes([2]);
        final originalPaths = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _AnnouncementPaths(root.path);
        addTearDown(() async {
          PathProviderPlatform.instance = originalPaths;
          await root.delete(recursive: true);
        });
        answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
        final surface = EspEntitySurface(bus, commands, log, settings);
        for (final sound in [
          ' custom.wav ',
          '',
          'missing.mp3',
          '../custom.wav',
        ]) {
          await surface.handleService('announce', {
            'url': 'http://sounds.local/a.mp3',
            'chime': true,
            'chime_file': sound,
          });
          final chime = audioArgs.lastWhere((a) => a.$1 == 'decode').$2 as Map;
          expect(chime['bytes'], [sound.trim() == 'custom.wav' ? 2 : 1]);
          // At the words' rate, to share their track.
          expect(chime['rate'], 16000);
          expect(audioCalls, isNot(contains('chimePcm')));
          await commands.execute('intercomHangup', const {});
          await commands.execute('intercomDismiss', const {});
        }
        await settings.set(defs.announcementsChimeFile, 'missing.mp3');
        await surface.handleService('announce', {
          'url': 'http://sounds.local/a.mp3',
          'chime': true,
          'chime_file': '',
        });
        expect(audioCalls, contains('chimePcm'));
        expect(settings.get(defs.announcementsChime), isFalse);
      },
    );

    test('repeat plays the clip that many times with a pause', () async {
      await build(prefs: {'ks.announcements.chime': false});
      answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
      final r = await commands.execute('announce', {
        'url': 'http://sounds.local/a.mp3',
        'repeat': 3,
      });
      expect(r.ok, isTrue, reason: r.error);
      // Three seconds of clip and two pauses of 600 ms.
      expect((r.data as Map)['ms'], 3000 + 1200);
      await commands.execute('intercomHangup', const {});
      await commands.execute('intercomDismiss', const {});
      final paced = await commands.execute('announce', {
        'url': 'http://sounds.local/a.mp3',
        'repeat': 2,
        'repeat_pause': 2.5,
      });
      expect(paced.ok, isTrue, reason: paced.error);
      expect((paced.data as Map)['ms'], 2000 + 2500);
      await commands.execute('intercomHangup', const {});
    });

    test('an announcement plays at the rate its file was made at', () async {
      await build();
      decodedRate = 24000;
      answers['GET /a.mp3'] = (_) => http.Response.bytes([9], 200);
      final r = await commands.execute('announce', {
        'url': 'http://sounds.local/a.mp3',
        'chime': true,
      });
      expect(r.ok, isTrue, reason: r.error);
      expect((r.data as Map)['ms'], 1000);
      // The words keep their 24 kHz, and the chime is made to match.
      expect(audioArgs.firstWhere((a) => a.$1 == 'decode').$2, {
        'bytes': [9],
        'rate': 0,
      });
      expect(
        (audioArgs.lastWhere((a) => a.$1 == 'chimePcm').$2 as Map)['rate'],
        24000,
      );
      expect(
        (audioArgs.lastWhere((a) => a.$1 == 'start').$2 as Map)['rate'],
        24000,
      );
      await settle(300);
      // 80 ms chunks at 24 kHz.
      expect(audioWritten, isNotEmpty);
      expect(audioWritten.first.length, 3840);
      await commands.execute('intercomHangup', const {});
    });

    test('Enable announcements off refuses the action', () async {
      await build(prefs: {'ks.announcements.enabled': false});
      final r = await commands.execute('announce', {'message': 'Hello'});
      expect(r.ok, isFalse);
      expect(r.error, contains('off'));
      final none = await commands.execute('announce', const {});
      expect(none.ok, isFalse);
    });
  });

  group('the page and the microphone', () {
    Future<void> incoming() => commands.execute('intercomIncoming', {
      'call': 'c1',
      'kind': 'call',
      'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
      'address': '192.168.1.70',
      'token': tokenFor('c1'),
    });

    test(
      'the page is asked to let go of the microphone for the call',
      () async {
        await build();
        final hub = MicHub.instance;
        await hub.setBrowserCapturing(true);
        final holds = <bool>[];
        bus.on<IntercomMicHold>().listen((e) {
          holds.add(e.hold);
          // Voice Satellite stops its capture on the hold.
          if (e.hold) unawaited(hub.setBrowserCapturing(false));
        });
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await incoming();
        final r = await commands.execute('intercomAnswer', const {});
        expect(r.ok, isTrue, reason: r.error);
        expect(intercom.state, 'in_call');
        expect(holds, [true]);
        expect(hub.capturing, isTrue);
        expect(intercom.status()['micBusy'], isFalse);
        await intercom.hangup();
        expect(holds, [true, false]);
        expect(hub.capturing, isFalse);
      },
    );

    test(
      'a page that keeps the microphone leaves the call listen only',
      () async {
        await build();
        intercom.pageMicWait = const Duration(milliseconds: 50);
        final hub = MicHub.instance;
        await hub.setBrowserCapturing(true);
        final holds = <bool>[];
        bus.on<IntercomMicHold>().listen((e) => holds.add(e.hold));
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await incoming();
        final r = await commands.execute('intercomAnswer', const {});
        expect(r.ok, isTrue, reason: r.error);
        expect(intercom.state, 'in_call');
        expect(holds, [true]);
        expect(hub.capturing, isFalse);
        expect(intercom.status()['micBusy'], isTrue);
        await intercom.hangup();
        expect(holds, [true, false]);
        expect(intercom.status()['micBusy'], isFalse);
      },
    );

    test('a broadcast nobody lets the microphone go for is refused', () async {
      await build();
      await settle();
      intercom.pageMicWait = const Duration(milliseconds: 50);
      await MicHub.instance.setBrowserCapturing(true);
      final holds = <bool>[];
      bus.on<IntercomMicHold>().listen((e) => holds.add(e.hold));
      final r = await commands.execute('intercomBroadcast', const {});
      expect(r.ok, isFalse);
      expect(r.error, 'the page holds the microphone');
      expect(intercom.state, 'idle');
      // Nothing is live, so the page gets its microphone back at once.
      await settle(10);
      expect(holds, [true, false]);
    });
  });

  group('video', () {
    late List<String> videoCalls;
    late List<Map<String, Object>?> demands;

    Future<void> buildVideo({Map<String, Object> prefs = const {}}) async {
      await build(
        prefs: {'ks.intercom.video': true, 'ks.camera.enabled': true, ...prefs},
      );
      videoCalls = [];
      demands = [];
      bus.on<IntercomCameraDemand>().listen((e) => demands.add(e.config));
      intercom.cameraPermission = () async => true;
      intercom.video.invoker = (method, [args]) async {
        videoCalls.add(method);
        return method.startsWith('open') ? 7 : null;
      };
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
    }

    Future<CommandResult> ring({bool camera = true}) =>
        commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
          'video': {'camera': camera},
        });

    Map<String, Object?> videoOf() =>
        (intercom.call!.toJson()['video'] as Map).cast<String, Object?>();

    test('a kiosk with video off takes the call as voice', () async {
      await build(prefs: {'ks.intercom.video': false});
      final r = await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
        'video': {'camera': true},
      });
      expect((r.data as Map)['video'], false);
      expect(intercom.call!.peerVideo, false);
      final verified = await commands.execute('intercomVerifyVideo', {
        'call': 'c1',
        'token': tokenFor('c1'),
      });
      expect(verified.ok, false);
      await commands.execute('intercomDecline', const {});
    });

    test('video is on unless someone turned it off', () async {
      await build();
      expect(intercom.videoEnabled, true);
      expect(intercom.cameraReady, false);
    });

    test('a camera list that was empty before the Activity is read '
        'again', () async {
      // Issue #1933: a process that starts without an Activity has no
      // camera list yet, and the video buttons stayed hidden for good.
      cameraFacings = [];
      await buildVideo();
      await settle(10);
      expect(intercom.cameraReady, false);
      cameraFacings = ['front'];
      bus.publish(const ActivityAttached());
      await settle(10);
      expect(intercom.cameraReady, true);
      expect(states.last['cameraReady'], true);
      expect(intercom.status()['canSwitchCamera'], false);
    });

    test('it says so to other kiosks', () async {
      await buildVideo();
      final identity = await commands.execute('intercomIdentity', const {});
      expect((identity.data as Map)['video'], true);
    });

    test('the video socket opens with the call token only', () async {
      await buildVideo();
      await ring();
      expect(
        (await commands.execute('intercomVerifyVideo', {
          'call': 'c1',
          'token': tokenFor('c1', withKey: otherKey),
        })).ok,
        false,
      );
      expect(
        (await commands.execute('intercomVerifyVideo', {
          'call': 'other',
          'token': tokenFor('other'),
        })).ok,
        false,
      );
      expect(
        (await commands.execute('intercomVerifyVideo', {
          'call': 'c1',
          'token': tokenFor('c1'),
        })).ok,
        true,
      );
      await commands.execute('intercomDecline', const {});
    });

    test('a ringing kiosk never starts its camera', () async {
      await buildVideo();
      await ring();
      await settle(30);
      expect(intercom.state, 'ringing');
      expect(demands, isEmpty);
      expect(videoCalls, isNot(contains('openSelf')));
      expect(videoCalls, isNot(contains('sending')));
      expect(videoOf()['camera'], false);
      await commands.execute('intercomDecline', const {});
      expect(demands, isEmpty);
    });

    test('answering without video leaves the camera off', () async {
      await buildVideo();
      await ring();
      await commands.execute('intercomAnswer', const {});
      await settle(30);
      expect(intercom.state, 'in_call');
      expect(demands, isEmpty);
      expect(videoCalls, isNot(contains('openSelf')));
      await commands.execute('intercomHangup', const {});
    });

    group('Switch camera', () {
      Future<void> inCallWithCamera() async {
        await buildVideo();
        await settle(10);
        await ring();
        await commands.execute('intercomAnswer', {'video': true});
        await settle(30);
        intercom.cameraSwitchWait = const Duration(milliseconds: 60);
      }

      test('moves the call to the other camera and back', () async {
        await inCallWithCamera();
        expect(intercom.status()['canSwitchCamera'], true);
        expect((await commands.execute('intercomSwitchCamera', {})).ok, true);
        expect(demands.last?['facing'], 'back');
        await intercom.video.handle(
          const MethodCall('self', {'width': 640, 'height': 480}),
        );
        await commands.execute('intercomSwitchCamera', const {});
        expect(demands.last?['facing'], 'front');
        await commands.execute('intercomHangup', const {});
        expect(demands.last, isNull);
      });

      test('a second tap waits for the first switch', () async {
        await inCallWithCamera();
        await commands.execute('intercomSwitchCamera', const {});
        final count = demands.length;
        await commands.execute('intercomSwitchCamera', const {});
        expect(demands.length, count);
        await commands.execute('intercomHangup', const {});
      });

      test('a camera that fails goes back and keeps the video', () async {
        await inCallWithCamera();
        await commands.execute('intercomSwitchCamera', const {});
        bus.publish(const IntercomCameraLost());
        await settle(10);
        expect(demands.last?['facing'], 'front');
        expect(videoOf()['camera'], true);
        await commands.execute('intercomHangup', const {});
      });

      test('a camera that never starts goes back too', () async {
        await inCallWithCamera();
        await commands.execute('intercomSwitchCamera', const {});
        await settle(90);
        expect(demands.last?['facing'], 'front');
        expect(videoOf()['camera'], true);
        await commands.execute('intercomHangup', const {});
      });

      test('a failure away from a switch still turns the camera off', () async {
        await inCallWithCamera();
        bus.publish(const IntercomCameraLost());
        await settle(10);
        expect(videoOf()['camera'], false);
        await commands.execute('intercomHangup', const {});
      });

      test('turning the camera back on keeps the camera picked', () async {
        await inCallWithCamera();
        await commands.execute('intercomSwitchCamera', const {});
        await commands.execute('intercomCamera', {'on': false});
        await commands.execute('intercomCamera', {'on': true});
        await settle(10);
        expect(demands.last?['facing'], 'back');
        await commands.execute('intercomHangup', const {});
      });

      test('a USB camera is one of the cameras to switch to', () async {
        cameraFacings = ['front'];
        await inCallWithCamera();
        expect(intercom.status()['canSwitchCamera'], false);
        cameraFacings = ['external', 'front'];
        bus.publish(
          const CamerasChanged(
            facings: ['external', 'front'],
            changed: {'external'},
          ),
        );
        await settle(10);
        expect(intercom.status()['canSwitchCamera'], true);
        await commands.execute('intercomSwitchCamera', const {});
        expect(demands.last?['facing'], 'external');
        await intercom.video.handle(
          const MethodCall('self', {'width': 640, 'height': 480}),
        );
        await commands.execute('intercomSwitchCamera', const {});
        expect(demands.last?['facing'], 'front');
        await commands.execute('intercomHangup', const {});
      });

      test('one camera has nothing to switch to', () async {
        cameraFacings = ['front'];
        await inCallWithCamera();
        expect(intercom.status()['canSwitchCamera'], false);
        final r = await commands.execute('intercomSwitchCamera', const {});
        expect(r.ok, false);
        await commands.execute('intercomHangup', const {});
      });

      test('the camera stays off in a call that did not turn it on', () async {
        await buildVideo();
        await settle(10);
        await ring();
        await commands.execute('intercomAnswer', const {});
        await settle(30);
        final r = await commands.execute('intercomSwitchCamera', const {});
        expect(r.ok, false);
        expect(demands, isEmpty);
        await commands.execute('intercomHangup', const {});
      });
    });

    test('Answer automatically leaves the camera off by default', () async {
      await buildVideo(prefs: {'ks.intercom.answer_mode': 'auto'});
      await ring();
      await settle(150);
      expect(intercom.state, 'in_call');
      expect(demands, isEmpty);
      expect(videoOf()['camera'], false);
      await commands.execute('intercomHangup', const {});
    });

    test('Answer with camera on is opt in and stays on this kiosk', () {
      expect(defs.intercomAutoAnswerCamera.defaultValue, false);
      expect(defs.intercomAutoAnswerCamera.perDevice, true);
      expect(defs.intercomAutoAnswerCamera.dependsOn, 'intercom.answer_mode');
      expect(defs.intercomAutoAnswerCamera.dependsOnValue, 'auto');
      expect(defs.intercomAutoAnswerCamera.alsoDependsOn, 'intercom.video');
    });

    test('Answer with camera on opens a video call with the camera', () async {
      await buildVideo(
        prefs: {
          'ks.intercom.answer_mode': 'auto',
          'ks.intercom.auto_answer_camera': true,
        },
      );
      await ring();
      expect(intercom.status()['autoAnswerCamera'], true);
      await settle(150);
      expect(intercom.state, 'in_call');
      expect(demands.single, isNotNull);
      expect(videoCalls, containsAll(['openSelf', 'sending']));
      expect(videoOf()['camera'], true);
      await commands.execute('intercomHangup', const {});
    });

    test('Answer with camera on leaves a voice call voice only', () async {
      await buildVideo(
        prefs: {
          'ks.intercom.answer_mode': 'auto',
          'ks.intercom.auto_answer_camera': true,
        },
      );
      await ring(camera: false);
      await settle(150);
      expect(intercom.state, 'in_call');
      expect(demands, isEmpty);
      expect(videoOf()['camera'], false);
      await commands.execute('intercomHangup', const {});
    });

    test(
      'Voice only beats Answer with camera on during the countdown',
      () async {
        await buildVideo(
          prefs: {
            'ks.intercom.answer_mode': 'auto',
            'ks.intercom.auto_answer_camera': true,
          },
        );
        await ring();
        await commands.execute('intercomAnswer', const {});
        await settle(150);
        expect(intercom.state, 'in_call');
        expect(demands, isEmpty);
        expect(videoOf()['camera'], false);
        await commands.execute('intercomHangup', const {});
      },
    );

    test('Answer with camera on needs the camera enabled', () async {
      await buildVideo(
        prefs: {
          'ks.intercom.answer_mode': 'auto',
          'ks.intercom.auto_answer_camera': true,
          'ks.camera.enabled': false,
        },
      );
      await ring();
      await settle(150);
      expect(intercom.state, 'in_call');
      expect(demands, isEmpty);
      expect(videoOf()['camera'], false);
      await commands.execute('intercomHangup', const {});
    });

    test('a hardware button still answers with the camera off', () async {
      await buildVideo(
        prefs: {
          'ks.intercom.auto_answer_camera': true,
          'ks.intercom.hangup_key_ringing': 'answer',
        },
      );
      await ring();
      bus.publish(const IntercomHangupRequested(button: true));
      await settle(30);
      expect(intercom.state, 'in_call');
      expect(demands, isEmpty);
      await commands.execute('intercomHangup', const {});
    });

    test('Video turns the camera on and hanging up frees it', () async {
      await buildVideo();
      await ring();
      await commands.execute('intercomAnswer', {'video': true});
      await settle(30);
      expect(demands.single, isNotNull);
      expect(videoCalls, containsAll(['openSelf', 'sending']));
      expect(videoOf()['camera'], true);
      expect(intercom.videoOnScreen.value, true);
      await commands.execute('intercomHangup', const {});
      expect(demands.last, isNull);
      expect(videoCalls, contains('closeSelf'));
      expect(intercom.videoOnScreen.value, false);
      expect(videoOf()['hadCamera'], true);
    });

    test('the camera stays off without the permission', () async {
      await buildVideo();
      intercom.cameraPermission = () async => false;
      await ring();
      await commands.execute('intercomAnswer', const {});
      final r = await commands.execute('intercomCamera', {'on': true});
      expect(r.ok, false);
      expect(demands, isEmpty);
      await commands.execute('intercomHangup', const {});
    });

    test('the camera switch turning off ends the sending', () async {
      await buildVideo();
      await ring();
      await commands.execute('intercomAnswer', {'video': true});
      await settle(30);
      await settings.set(defs.cameraEnabled, false);
      await settle(30);
      expect(videoOf()['camera'], false);
      expect(demands.last, isNull);
      await commands.execute('intercomHangup', const {});
    });

    test('a video call offers the camera and backs off if refused', () async {
      await buildVideo();
      final identity = answers['GET /api/intercom/identity']!;
      answers['GET /api/intercom/identity'] = (r) => {
        ...identity(r) as Map,
        'video': true,
      };
      await settle();
      answers['POST /api/intercom/call'] = (_) => {
        'status': 'ringing',
        'video': false,
      };
      final r = await commands.execute('intercomVideoCall', {'id': 'kitchen'});
      expect(r.ok, isTrue, reason: r.error);
      await settle(30);
      final req = sent.lastWhere((r) => r.url.path == '/api/intercom/call');
      expect((jsonDecode(req.body) as Map)['video'], {'camera': true});
      expect(videoOf()['camera'], false);
      expect(demands.last, isNull);
      answers['POST /api/intercom/call/${intercom.call!.id}'] = (_) => {
        'ok': true,
      };
      await commands.execute('intercomHangup', const {});
    });

    test('a voice call keeps the camera off', () async {
      await buildVideo();
      await settle();
      answers['POST /api/intercom/call'] = (_) => {'status': 'ringing'};
      await commands.execute('intercomCall', {'id': 'kitchen'});
      await settle(30);
      expect(demands, isEmpty);
      answers['POST /api/intercom/call/${intercom.call!.id}'] = (_) => {
        'ok': true,
      };
      await commands.execute('intercomHangup', const {});
    });

    test('an announcement carries no video', () async {
      await buildVideo();
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'broadcast',
        'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
        'video': {'camera': true},
      });
      expect(intercom.call!.peerVideo, false);
      expect(intercom.call!.farCamera, false);
      await commands.execute('intercomHangup', const {});
    });
  });

  group('a call whose other side changes network', () {
    /// An audio socket into the call, handed over the way the listener
    /// does it.
    Future<WebSocket> attach(String callId) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final attached = Completer<void>();
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        await commands.execute('intercomAttachSocket', {
          'call': callId,
          'channel': IOWebSocketChannel(ws),
        });
        attached.complete();
      });
      final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/');
      await attached.future;
      await settle(50);
      return socket;
    }

    /// A call from Kitchen, answered, [reconnects] being what the caller
    /// said about itself.
    Future<void> answered({bool reconnects = true}) async {
      await build(prefs: {'ks.intercom.answer_mode': 'auto'});
      answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
      await commands.execute('intercomIncoming', {
        'call': 'c1',
        'kind': 'call',
        'from': {
          'id': 'kitchen',
          'name': 'Kitchen',
          'port': 2324,
          if (reconnects) 'reconnects': true,
        },
        'address': '192.168.1.70',
        'token': tokenFor('c1'),
      });
      await settle(150);
      expect(intercom.state, 'in_call');
    }

    Future<CommandResult> resume({
      String call = 'c1',
      String? token,
      Map<String, Object?> from = const {'port': 4455},
      String address = '192.168.1.2',
    }) => commands.execute('intercomSignal', {
      'call': call,
      'action': 'resume',
      'from': from,
      'address': address,
      'token': token ?? tokenFor(call),
    });

    test('the identity says a call can be resumed', () async {
      await build();
      final r = await commands.execute('intercomIdentity', const {});
      expect((r.data as Map)['resume'], isTrue);
    });

    test('a socket lost without an end holds the call until a new one '
        'arrives', () async {
      await answered();
      final first = await attach('c1');
      expect(intercom.call?.reconnecting, isFalse);
      await first.close();
      await settle(100);
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isTrue);
      expect((intercom.status()['call'] as Map)['reconnecting'], isTrue);
      expect(audioCalls, isNot(contains('stop')));
      final second = await attach('c1');
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isFalse);
      second.add(Uint8List.fromList(List.filled(2560, 7)));
      await settle(100);
      expect(audioWritten, hasLength(1));
      // The new socket ends the call like any other.
      second.add(jsonEncode({'type': 'end'}));
      await settle(100);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'ended');
      await second.close();
    });

    test('the call ends as lost when nothing comes back in time', () async {
      await answered();
      intercom
        ..resumeGrace = const Duration(milliseconds: 80)
        ..endedHold = const Duration(seconds: 2);
      final socket = await attach('c1');
      await socket.close();
      await settle(40);
      expect(intercom.state, 'in_call');
      await settle(200);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'lost');
      expect(intercom.call?.reconnecting, isFalse);
      expect(audioCalls, contains('stop'));
    });

    test('hanging up while the call is held tells the other side', () async {
      await answered();
      final socket = await attach('c1');
      await socket.close();
      await settle(100);
      expect(intercom.call?.reconnecting, isTrue);
      await commands.execute('intercomHangup', const {});
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'ended');
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(jsonDecode(told.body)['action'], 'hangup');
      // The timer of the hold is gone with the call.
      intercom.resumeGrace = Duration.zero;
      await settle(50);
      expect(intercom.call?.reason, 'ended');
    });

    test('a kiosk does not reconnect, so its lost socket ends the call at '
        'once', () async {
      await answered(reconnects: false);
      final socket = await attach('c1');
      await socket.close();
      await settle(100);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'ended');
    });

    test('a new socket takes over from one still open', () async {
      await answered();
      final first = await attach('c1');
      final second = await attach('c1');
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isFalse);
      await first.close();
      await settle(100);
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isFalse);
      second.add(Uint8List.fromList(List.filled(2560, 5)));
      await settle(100);
      expect(audioWritten, hasLength(1));
      await second.close();
    });

    /// The intercom's own listener routes on a loopback port.
    Future<HttpServer> listener() async {
      final routes = IntercomRoutes(commands, requiresTls: () => false);
      final server = await shelf_io.serve(
        routes.call,
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      return server;
    }

    String audioPath() =>
        '/api/intercom/audio/c1'
        '?token=${Uri.encodeQueryComponent(tokenFor('c1'))}';

    /// A phone that dropped off the network: its socket upgrades, then
    /// answers nothing, pings included, and never closes.
    Future<Socket> silent(HttpServer server) async {
      final socket = await Socket.connect('127.0.0.1', server.port);
      addTearDown(socket.destroy);
      socket.listen((_) {}, onError: (Object _) {});
      socket.write(
        'GET ${audioPath()} HTTP/1.1\r\n'
        'Host: 127.0.0.1\r\n'
        'Upgrade: websocket\r\n'
        'Connection: Upgrade\r\n'
        'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
        'Sec-WebSocket-Version: 13\r\n\r\n',
      );
      await socket.flush();
      await settle(80);
      return socket;
    }

    test('a socket that went silent is closed by its ping and the call '
        'held', () async {
      await answered();
      intercom.linkPing = const Duration(milliseconds: 100);
      final server = await listener();
      await silent(server);
      expect(intercom.call?.since, isNotNull);
      expect(intercom.call?.reconnecting, isFalse);
      // One ping, then the wait for its pong.
      await settle(300);
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isTrue);
      final back = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}${audioPath()}',
      );
      // A socket answers pings only while something reads it.
      back.listen((_) {});
      await settle(80);
      expect(intercom.call?.reconnecting, isFalse);
      // The new socket answers its pings and stays.
      await settle(300);
      expect(intercom.call?.reconnecting, isFalse);
      await back.close();
    });

    test(
      'a kiosk caller that goes silent is not pinged off the call',
      () async {
        await answered(reconnects: false);
        intercom.linkPing = const Duration(milliseconds: 100);
        final server = await listener();
        await silent(server);
        await settle(300);
        expect(intercom.state, 'in_call');
        expect(intercom.call?.reconnecting, isFalse);
      },
    );

    test('a new socket carries the voice at once while the old one '
        'hangs', () async {
      await answered();
      final server = await listener();
      await silent(server);
      final back = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}${audioPath()}',
      );
      back.add(Uint8List.fromList(List.filled(2560, 9)));
      await settle(150);
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isFalse);
      expect(audioWritten, hasLength(1));
      await back.close();
    });

    test('a resume moves the call and the signals follow it', () async {
      await answered();
      final r = await resume();
      expect(r.ok, isTrue, reason: r.error);
      expect(r.data, {'status': 'resumed', 'state': 'in_call'});
      expect(intercom.call?.peer['address'], '192.168.1.2');
      expect(intercom.call?.peer['port'], 4455);
      expect(intercom.call?.peer['name'], 'Kitchen');
      await commands.execute('intercomHangup', const {});
      final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
      expect(told.url.host, '192.168.1.2');
      expect(told.url.port, 4455);
      expect(jsonDecode(told.body)['action'], 'hangup');
    });

    test(
      'a resume while ringing sends the answer to the new address',
      () async {
        await build();
        answers['POST /api/intercom/call/c1'] = (_) => {'ok': true};
        await commands.execute('intercomIncoming', {
          'call': 'c1',
          'kind': 'call',
          'from': {'id': 'kitchen', 'name': 'Kitchen', 'port': 2324},
          'address': '192.168.1.70',
          'token': tokenFor('c1'),
        });
        expect(intercom.state, 'ringing');
        final r = await resume();
        expect((r.data as Map)['state'], 'ringing');
        // A side that resumes is one that reconnects, said or not.
        expect(intercom.call?.reconnects, isTrue);
        await commands.execute('intercomAnswer', const {});
        final told = sent.lastWhere((r) => r.url.path.endsWith('/call/c1'));
        expect(told.url.host, '192.168.1.2');
        expect(told.url.port, 4455);
        expect(jsonDecode(told.body)['action'], 'answer');
      },
    );

    test('only the other side of the call resumes it', () async {
      await answered();
      final stranger = AuthStore('intercom:$key').issueToken(
        ttl: const Duration(seconds: 60),
        claims: {'intercom': 'c1', 'from': 'bedroom', 'n': 'x'},
      );
      expect((await resume(token: stranger)).ok, isFalse);
      expect(
        (await resume(token: tokenFor('c1', withKey: otherKey))).ok,
        isFalse,
      );
      expect((await resume(from: const {})).ok, isFalse);
      expect((await resume(from: const {'port': 0})).ok, isFalse);
      expect(intercom.call?.peer['address'], '192.168.1.70');
      expect(intercom.call?.peer['port'], 2324);
    });

    test('a resume never changes the encryption of the call', () async {
      await answered();
      final r = await resume(from: const {'port': 4455, 'tls': true});
      expect(r.data, {'status': 'tls', 'code': 409});
      expect(intercom.call?.peer['address'], '192.168.1.70');
    });

    test('a resume for a call that is over answers gone', () async {
      await build();
      expect((await resume()).data, {'status': 'gone', 'code': 404});
      await answered();
      await commands.execute('intercomHangup', const {});
      expect(intercom.state, 'ended');
      expect((await resume()).data, {'status': 'gone', 'code': 404});
    });

    test('an announcement is not resumed', () async {
      await build();
      await commands.execute('intercomIncoming', {
        'call': 'b1',
        'kind': 'broadcast',
        'from': {
          'id': 'kitchen',
          'name': 'Kitchen',
          'port': 2324,
          'reconnects': true,
        },
        'address': '192.168.1.70',
        'token': tokenFor('b1'),
      });
      expect(intercom.state, 'listening');
      expect((await resume(call: 'b1')).ok, isFalse);
      final socket = await attach('b1');
      await socket.close();
      await settle(100);
      expect(intercom.state, 'ended');
      expect(intercom.call?.reason, 'broadcast_over');
    });

    test('only the sockets of a side that reconnects are pinged', () async {
      await answered();
      intercom.linkPing = const Duration(seconds: 7);
      var r = await commands.execute('intercomVerify', {
        'call': 'c1',
        'token': tokenFor('c1'),
      });
      expect(r.data, {'ping': 7000});
      await commands.execute('intercomHangup', const {});
      await answered(reconnects: false);
      r = await commands.execute('intercomVerify', {
        'call': 'c1',
        'token': tokenFor('c1'),
      });
      expect(r.ok, isTrue);
      expect(r.data, isEmpty);
    });

    test('a call this kiosk placed opens its sockets where the other side '
        'moved to', () async {
      await build();
      await settle();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final gotSocket = Completer<WebSocket>();
      server.listen((req) async {
        expect(req.uri.path, startsWith('/api/intercom/audio/'));
        gotSocket.complete(await WebSocketTransformer.upgrade(req));
      });
      final pings = <Duration?>[];
      final open = intercom.socketFactory;
      intercom.socketFactory = (uri, {pingInterval}) {
        pings.add(pingInterval);
        return open(uri, pingInterval: pingInterval);
      };
      // The roster still holds Kitchen at the address it left.
      answers['POST /api/intercom/call'] = (_) => {
        'status': 'ringing',
        'reconnects': true,
      };
      await commands.execute('intercomCall', {'id': 'kitchen'});
      final callId = intercom.call!.id;
      expect(intercom.call?.reconnects, isTrue);
      final moved = await resume(
        call: callId,
        from: {'port': server.port},
        address: '127.0.0.1',
      );
      expect((moved.data as Map)['state'], 'calling');
      final r = await commands.execute('intercomSignal', {
        'call': callId,
        'action': 'answer',
        'token': tokenFor(callId),
      });
      expect(r.ok, isTrue, reason: r.error);
      final ws = await gotSocket.future.timeout(const Duration(seconds: 3));
      await settle(100);
      expect(intercom.state, 'in_call');
      expect(pings, [intercom.linkPing]);
      // The other side loses this socket and comes back with its own.
      await ws.close();
      await settle(100);
      expect(intercom.state, 'in_call');
      expect(intercom.call?.reconnecting, isTrue);
      final back = await attach(callId);
      expect(intercom.call?.reconnecting, isFalse);
      await back.close();
    });
  });

  group('do not disturb', () {
    test('the tile flips the answer mode and puts it back', () async {
      await build(prefs: {'ks.intercom.answer_mode': 'auto'});
      await commands.execute('intercomSetDnd', {'on': true});
      expect(settings.get(defs.intercomAnswerMode), 'dnd');
      expect(intercom.dnd, isTrue);
      await commands.execute('intercomSetDnd', {'on': false});
      expect(settings.get(defs.intercomAnswerMode), 'auto');
      expect(intercom.dnd, isFalse);
    });

    test('the status carries the modes', () async {
      await build();
      final status = intercom.status();
      expect(status['answerMode'], 'ring');
      expect(status['talkMode'], 'ptt');
      expect(status['state'], 'idle');
      expect(status['call'], isNull);
    });

    test('hands free is the talk mode whatever the device reports', () async {
      await build(prefs: {'ks.intercom.talk_mode': 'handsfree'});
      expect(intercom.status()['talkMode'], 'handsfree');
    });
  });

  group('VPN alternate address fallback (issue #2229)', () {
    test(
      'probes fallback VPN address when LAN IP is unreachable and locks onto it',
      () async {
        peers = [];
        await build();
        answers['GET /api/intercom/identity'] = (req) {
          if (req.url.host == '192.168.1.31') {
            throw const SocketException('LAN subnet unreachable over VPN');
          }
          return {
            'id': 'home-panel',
            'name': 'Kitchen',
            'version': '2026.12.44',
            'enabled': true,
            'key': IntercomManager.fingerprintOf(key),
            'dnd': false,
            'endpoint': {'port': 41111, 'tls': false},
          };
        };
        peers = [
          {
            'id': 'home-panel',
            'name': 'Kitchen',
            'version': '2026.12.44',
            'address': '192.168.1.31',
            'addresses': ['192.168.1.31', '10.8.0.31'],
            'port': 2324,
            'self': false,
          },
        ];
        bus.publish(
          FleetChanged(
            devices: fleetSnapshot()['devices'] as List<Map<String, Object?>>,
          ),
        );
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final status = intercom.status();
        final listed = (status['kiosks'] as List).cast<Map>();
        final kitchen = listed.singleWhere((k) => k['id'] == 'home-panel');
        expect(kitchen['status'], 'ready');
        expect(kitchen['address'], '10.8.0.31');

        // A subsequent fleet refresh with the same static LAN primary keeps the
        // proven VPN address instead of resetting back to the dead LAN IP.
        sent.clear();
        bus.publish(
          FleetChanged(
            devices: fleetSnapshot()['devices'] as List<Map<String, Object?>>,
          ),
        );
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final after = (intercom.status()['kiosks'] as List)
            .cast<Map>()
            .singleWhere((k) => k['id'] == 'home-panel');
        expect(after['status'], 'ready');
        expect(after['address'], '10.8.0.31');
        expect(sent, isEmpty);
      },
    );
  });
}
