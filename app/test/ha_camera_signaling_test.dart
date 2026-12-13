import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/camera_signaling.dart';

/// A Home Assistant that signs anyone in and answers the two camera
/// commands, counting the sockets it was opened with.
class _FakeHomeAssistant {
  late final HttpServer _server;
  final sockets = <WebSocket>[];
  final received = <Map<String, dynamic>>[];
  int configAsked = 0;

  /// Entities whose offer gets no answer.
  final silent = <String>{};

  /// Entities whose offer is refused.
  final refused = <String>{};

  /// The data channel each of these entities asks for in its offer, as a
  /// Google Nest camera does.
  final dataChannels = <String, String>{};

  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.transform(WebSocketTransformer()).listen((socket) {
      sockets.add(socket);
      void send(Map<String, Object?> message) {
        // A reply to a socket the test already closed goes nowhere.
        try {
          socket.add(jsonEncode(message));
        } on StateError catch (_) {}
      }

      send({'type': 'auth_required'});
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        received.add(msg);
        final id = msg['id'];
        switch (msg['type']) {
          case 'auth':
            send({'type': 'auth_ok'});
          case 'camera/webrtc/get_client_config':
            configAsked++;
            send({
              'id': id,
              'type': 'result',
              'success': true,
              'result': {
                'configuration': {
                  'iceServers': [
                    {'urls': 'stun:stun.example:3478'},
                  ],
                },
                'dataChannel': ?dataChannels[msg['entity_id']],
              },
            });
          case 'camera/webrtc/offer':
            final entity = msg['entity_id'] as String;
            if (refused.contains(entity)) {
              send({
                'id': id,
                'type': 'result',
                'success': false,
                'error': {'code': 'webrtc_offer_failed'},
              });
              return;
            }
            send({'id': id, 'type': 'result', 'success': true});
            if (silent.contains(entity)) return;
            send({
              'id': id,
              'type': 'event',
              'event': {'type': 'session', 'session_id': 's$id'},
            });
            send({
              'id': id,
              'type': 'event',
              'event': {'type': 'answer', 'answer': 'answer to $entity'},
            });
            send({
              'id': id,
              'type': 'event',
              'event': {
                'type': 'candidate',
                'candidate': {'candidate': 'c $entity', 'sdpMLineIndex': 0},
              },
            });
          case 'unsubscribe_events':
            send({'id': id, 'type': 'result', 'success': true});
        }
      });
    });
  }

  Future<void> stop() async {
    for (final socket in sockets) {
      await socket.close();
    }
    await _server.close(force: true);
  }
}

void main() {
  late _FakeHomeAssistant ha;
  late HaCameraSignaling signaling;
  var token = 'abc';

  setUp(() async {
    token = 'abc';
    ha = _FakeHomeAssistant();
    await ha.start();
    signaling = HaCameraSignaling(
      baseUrl: () => ha.url,
      token: () => token,
      log: Logger(),
    );
  });

  tearDown(() async {
    signaling.close();
    await ha.stop();
    HaCameraSignaling.idleClose = const Duration(seconds: 30);
    HaCameraSignaling.configFor = const Duration(minutes: 5);
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test('every camera rides one socket, signed in once', () async {
    final candidates = <String>[];
    final config = await signaling.clientConfig('camera.a');
    expect(config!['iceServers'], isNotEmpty);
    final a = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (c) => candidates.add('${c['candidate']}'),
    );
    final b = await signaling.offer(
      entityId: 'camera.b',
      offer: 'offer b',
      onCandidate: (c) => candidates.add('${c['candidate']}'),
    );
    await settle();
    expect(a.answer, 'answer to camera.a');
    expect(b.answer, 'answer to camera.b');
    expect(candidates, ['c camera.a', 'c camera.b']);
    expect(ha.sockets, hasLength(1));
    expect(ha.received.where((m) => m['type'] == 'auth'), hasLength(1));
    expect(ha.received.first['access_token'], 'abc');
    await a.session.close();
    await b.session.close();
  });

  test('the ICE servers are remembered for a while', () async {
    await signaling.clientConfig('camera.a');
    await signaling.clientConfig('camera.a');
    expect(ha.configAsked, 1);
    await signaling.clientConfig('camera.b');
    expect(ha.configAsked, 2);
    HaCameraSignaling.configFor = Duration.zero;
    await signaling.clientConfig('camera.a');
    expect(ha.configAsked, 3);
  });

  test(
    'the data channel a camera asks for comes with its ICE servers',
    () async {
      ha.dataChannels['camera.nest'] = 'dataSendChannel';
      final nest = await signaling.clientConfig('camera.nest');
      expect(nest!['dataChannel'], 'dataSendChannel');
      expect(nest['iceServers'], isNotEmpty);
      final other = await signaling.clientConfig('camera.a');
      expect(other!.containsKey('dataChannel'), isFalse);
      expect(other['iceServers'], isNotEmpty);
    },
  );

  test('closing a session ends the stream on Home Assistant', () async {
    final a = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (_) {},
    );
    final offerId = ha.received.firstWhere(
      (m) => m['type'] == 'camera/webrtc/offer',
    )['id'];
    await a.session.close();
    await a.session.close();
    await settle();
    final ended = ha.received.where((m) => m['type'] == 'unsubscribe_events');
    expect(ended, hasLength(1));
    expect(ended.single['subscription'], offerId);
    expect(a.session.isClosed, isTrue);
  });

  test('the socket closes once no camera uses it, and opens again', () async {
    HaCameraSignaling.idleClose = const Duration(milliseconds: 100);
    final a = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (_) {},
    );
    // A stream keeps it open past the idle time.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(ha.sockets.single.closeCode, isNull);
    await a.session.close();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(ha.sockets.single.closeCode, isNotNull);
    final again = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (_) {},
    );
    expect(again.answer, 'answer to camera.a');
    expect(ha.sockets, hasLength(2));
    await again.session.close();
  });

  test('a refused offer fails and leaves the socket to the others', () async {
    ha.refused.add('camera.bad');
    final good = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (_) {},
    );
    await expectLater(
      signaling.offer(
        entityId: 'camera.bad',
        offer: 'offer',
        onCandidate: (_) {},
      ),
      throwsA(isA<StateError>()),
    );
    expect(good.session.isClosed, isFalse);
    final other = await signaling.offer(
      entityId: 'camera.b',
      offer: 'offer b',
      onCandidate: (_) {},
    );
    expect(other.answer, 'answer to camera.b');
    expect(ha.sockets, hasLength(1));
    await good.session.close();
    await other.session.close();
  });

  test(
    'a socket that drops fails what waits and closes the sessions',
    () async {
      ha.silent.add('camera.quiet');
      final playing = await signaling.offer(
        entityId: 'camera.a',
        offer: 'offer a',
        onCandidate: (_) {},
      );
      final waiting = signaling.offer(
        entityId: 'camera.quiet',
        offer: 'offer',
        onCandidate: (_) {},
      );
      final failed = expectLater(waiting, throwsA(isA<StateError>()));
      await settle();
      await ha.sockets.single.close();
      await failed;
      expect(playing.session.isClosed, isTrue);
      // The next camera opens a new one.
      final next = await signaling.offer(
        entityId: 'camera.b',
        offer: 'offer b',
        onCandidate: (_) {},
      );
      expect(next.answer, 'answer to camera.b');
      expect(ha.sockets, hasLength(2));
      await playing.session.close();
      await next.session.close();
    },
  );

  test('a new token signs in on a new socket', () async {
    final a = await signaling.offer(
      entityId: 'camera.a',
      offer: 'offer a',
      onCandidate: (_) {},
    );
    token = 'def';
    final b = await signaling.offer(
      entityId: 'camera.b',
      offer: 'offer b',
      onCandidate: (_) {},
    );
    expect(ha.sockets, hasLength(2));
    expect(
      ha.received
          .where((m) => m['type'] == 'auth')
          .map((m) => m['access_token']),
      ['abc', 'def'],
    );
    // The first stream keeps its socket until it ends.
    expect(ha.sockets.first.closeCode, isNull);
    await a.session.close();
    await settle();
    expect(ha.sockets.first.closeCode, isNotNull);
    await b.session.close();
  });
}
