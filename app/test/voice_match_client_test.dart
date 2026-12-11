import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/voice/voice_match_client.dart';

/// The first message each session sends, from a local service.
Future<(HttpServer, Stream<Map<String, Object?>>)> _service() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final starts = StreamController<Map<String, Object?>>();
  server.listen((req) async {
    final ws = await WebSocketTransformer.upgrade(req);
    ws.listen((m) {
      if (m is! String) return;
      final msg = jsonDecode(m) as Map<String, Object?>;
      if (msg['type'] != 'start') return;
      starts.add(msg);
      ws.add(jsonEncode({'type': 'ready', 'session': 's1'}));
    });
  });
  return (server, starts.stream);
}

void main() {
  test('a follow-up says who the conversation already recognized', () async {
    final (server, starts) = await _service();
    final got = StreamIterator(starts);
    final sessions = <String>[];
    VoiceMatchTurn open({String? speaker, String? continues}) =>
        VoiceMatchTurn.open(
          baseUrl: 'http://127.0.0.1:${server.port}',
          token: 't',
          deviceId: 'k1',
          deviceName: 'Kitchen',
          policy: 'people',
          people: const ['xavier'],
          onEvent: (_) {},
          follow: true,
          speaker: speaker,
          continues: continues,
          onReady: sessions.add,
        );

    final first = open();
    expect(await got.moveNext(), isTrue);
    expect(got.current.containsKey('speaker'), isFalse);
    first.end();

    final followup = open(speaker: 'xavier', continues: 's1');
    expect(await got.moveNext(), isTrue);
    expect(got.current['speaker'], 'xavier');
    expect(got.current['continues'], 's1');
    expect(got.current['mode'], 'follow');
    followup.end();
    // The session id from the service's answer, for the next follow-up.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(sessions, ['s1', 's1']);
    await server.close(force: true);
  });

  test('a session says how it started: the wake word, what heard it and '
      'who answers', () async {
    final (server, starts) = await _service();
    final got = StreamIterator(starts);
    VoiceMatchTurn open({
      String? wakeWord,
      bool seamless = false,
      String? assistant,
      String? language,
      String? interaction,
    }) => VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      onEvent: (_) {},
      follow: true,
      wakeWord: wakeWord,
      wakeWordEngine: 'microWakeWord',
      wakeWordModel: 'alexa',
      seamless: seamless,
      assistant: assistant,
      language: language,
      interaction: interaction,
    );

    final woken = open(
      wakeWord: 'Alexa',
      seamless: true,
      assistant: 'assist',
      language: 'fr',
      interaction: 'wake_word',
    );
    expect(await got.moveNext(), isTrue);
    expect(got.current['interaction'], 'wake_word');
    expect(got.current['wake_word'], 'Alexa');
    expect(got.current['wake_word_engine'], 'microWakeWord');
    expect(got.current['wake_word_model'], 'alexa');
    expect(got.current['seamless'], isTrue);
    expect(got.current['assistant'], 'assist');
    expect(got.current['language'], 'fr');
    woken.end();

    // No wake word was said (a follow-up or a turn Home Assistant
    // started): nothing about one and nothing to leave out.
    final asked = open(assistant: 'realtime', interaction: 'question');
    expect(await got.moveNext(), isTrue);
    // A reply to something Home Assistant asked: Ground Control takes a
    // short answer for it.
    expect(got.current['interaction'], 'question');
    expect(got.current.containsKey('wake_word'), isFalse);
    expect(got.current.containsKey('wake_word_engine'), isFalse);
    expect(got.current.containsKey('wake_word_model'), isFalse);
    expect(got.current.containsKey('language'), isFalse);
    expect(got.current['seamless'], isFalse);
    expect(got.current['assistant'], 'realtime');
    asked.end();
    await server.close(force: true);
  });

  test('the kind of question goes to the service once it has answered the '
      'start', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final got = <Map<String, Object?>>[];
    final ends = StreamController<void>();
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((m) {
        if (m is! String) return;
        final msg = jsonDecode(m) as Map<String, Object?>;
        got.add(msg);
        if (msg['type'] == 'start') {
          ws.add(jsonEncode({'type': 'ready', 'session': 's1'}));
        }
        if (msg['type'] == 'end') ends.add(null);
      });
    });
    VoiceMatchTurn open() => VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      onEvent: (_) {},
      follow: true,
      interaction: 'question',
    );
    final seen = StreamIterator(ends.stream);

    // Known before the service answered: kept, and sent right after.
    final early = open()..interaction('start_conversation');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    early.end();
    expect(await seen.moveNext(), isTrue);
    expect([for (final m in got) m['type']], ['start', 'interaction', 'end']);
    expect(got[0]['interaction'], 'question');
    expect(got[1]['interaction'], 'start_conversation');

    // Known later, as for an ask_question: sent when it is.
    got.clear();
    final late = open();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    late.interaction('ask_question');
    late.end();
    expect(await seen.moveNext(), isTrue);
    expect([for (final m in got) m['type']], ['start', 'interaction', 'end']);
    expect(got[1]['interaction'], 'ask_question');
    await server.close(force: true);
  });

  test('what happened at the kiosk goes to the service in order with the '
      'audio, with why the session closed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final got = <Object>[];
    final ends = StreamController<void>();
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((m) {
        if (m is! String) {
          got.add('audio');
          return;
        }
        final msg = jsonDecode(m) as Map<String, Object?>;
        got.add(msg);
        if (msg['type'] == 'start') {
          ws.add(jsonEncode({'type': 'ready', 'session': 's1'}));
        }
        if (msg['type'] == 'end') ends.add(null);
      });
    });
    final turn = VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      onEvent: (_) {},
      follow: true,
      kiosk: const {'echo_cancellation': 'gtcrn', 'gain_db': 6},
    );
    final pcm = Uint8List(2560);
    // Before the service answered: kept in the order it happened.
    turn
      ..feed(pcm)
      ..signal('response_start')
      ..feed(pcm);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // And after, as it happens.
    turn
      ..signal('answer_end', {'reason': 'interrupted', 'heard_ms': 900})
      ..feed(pcm)
      ..end(reason: 'silence');
    expect(await StreamIterator(ends.stream).moveNext(), isTrue);
    String kind(Object m) => m is Map ? m['type']! as String : m as String;
    expect(
      [for (final m in got) kind(m)],
      ['start', 'audio', 'signal', 'audio', 'signal', 'audio', 'end'],
    );
    final start = got[0] as Map;
    expect(start['kiosk'], {'echo_cancellation': 'gtcrn', 'gain_db': 6});
    expect((got[2] as Map)['name'], 'response_start');
    expect(got[4], {
      'type': 'signal',
      'name': 'answer_end',
      'reason': 'interrupted',
      'heard_ms': 900,
    });
    expect((got[6] as Map)['reason'], 'silence');
    // Nothing goes out once it is over.
    turn.signal('answer_start');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got, hasLength(7));
    await server.close(force: true);
  });

  test('a session with nothing to say about the kiosk or its end says '
      'neither', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final got = <Map<String, Object?>>[];
    final ends = StreamController<void>();
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((m) {
        if (m is! String) return;
        final msg = jsonDecode(m) as Map<String, Object?>;
        got.add(msg);
        if (msg['type'] == 'start') {
          ws.add(jsonEncode({'type': 'ready', 'session': 's1'}));
        }
        if (msg['type'] == 'end') ends.add(null);
      });
    });
    final turn = VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      onEvent: (_) {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    turn.end();
    expect(await StreamIterator(ends.stream).moveNext(), isTrue);
    expect(got[0].containsKey('kiosk'), isFalse);
    expect(got[1], {'type': 'end'});
    await server.close(force: true);
  });

  test('a follow session says whether this kiosk wants Isolation', () async {
    final (server, starts) = await _service();
    final got = StreamIterator(starts);
    VoiceMatchTurn open({required bool follow, bool? isolation}) =>
        isolation == null
        ? VoiceMatchTurn.open(
            baseUrl: 'http://127.0.0.1:${server.port}',
            token: 't',
            deviceId: 'k1',
            deviceName: 'Kitchen',
            policy: 'anyone',
            onEvent: (_) {},
            follow: follow,
          )
        : VoiceMatchTurn.open(
            baseUrl: 'http://127.0.0.1:${server.port}',
            token: 't',
            deviceId: 'k1',
            deviceName: 'Kitchen',
            policy: 'anyone',
            isolation: isolation,
            onEvent: (_) {},
            follow: follow,
          );

    for (final (follow, isolation, expected) in [
      (true, false, false),
      (true, null, true), // on unless the kiosk turned it off
    ]) {
      final turn = open(follow: follow, isolation: isolation);
      expect(await got.moveNext(), isTrue);
      expect(got.current['isolation'], expected);
      turn.end();
    }
    // A live session has no Trimming, so nothing to isolate.
    final live = open(follow: false, isolation: true);
    expect(await got.moveNext(), isTrue);
    expect(got.current.containsKey('isolation'), isFalse);
    // Nor a wake word for Ground Control to verify or align.
    for (final key in [
      'wake_word_verifier',
      'verifier_trusts_enrolled',
      'verifier_strictness',
      'wake_word_aligner',
    ]) {
      expect(got.current.containsKey(key), isFalse, reason: key);
    }
    live.end();

    // The kiosk's own Wake Word Verifier and Wake Word Aligner switches go
    // with each Trimming session: on unless the kiosk turned them off. Trust
    // enrolled voices is off unless the kiosk turned it on, and a strictness
    // only goes when the kiosk sets its own.
    final defaults = VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      onEvent: (_) {},
      follow: true,
    );
    expect(await got.moveNext(), isTrue);
    expect(got.current['wake_word_verifier'], isTrue);
    expect(got.current['verifier_trusts_enrolled'], isFalse);
    expect(got.current.containsKey('verifier_strictness'), isFalse);
    expect(got.current['wake_word_aligner'], isTrue);
    defaults.end();
    final off = VoiceMatchTurn.open(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 't',
      deviceId: 'k1',
      deviceName: 'Kitchen',
      policy: 'anyone',
      wakeWordVerifier: false,
      verifierTrustsEnrolled: true,
      verifierStrictness: 4,
      wakeWordAligner: false,
      onEvent: (_) {},
      follow: true,
    );
    expect(await got.moveNext(), isTrue);
    expect(got.current['wake_word_verifier'], isFalse);
    expect(got.current['verifier_trusts_enrolled'], isTrue);
    expect(got.current['verifier_strictness'], 4);
    expect(got.current['wake_word_aligner'], isFalse);
    expect(got.current.containsKey('wake_verified'), isFalse);
    off.end();

    // Wait for wake word verification: a session whose wake word Ground
    // Control already passed names that check. Only a wake word has one.
    for (final (wakeWord, expected) in [('Okay Nabu', 'c1'), (null, null)]) {
      final verified = VoiceMatchTurn.open(
        baseUrl: 'http://127.0.0.1:${server.port}',
        token: 't',
        deviceId: 'k1',
        deviceName: 'Kitchen',
        policy: 'anyone',
        wakeVerified: 'c1',
        wakeWord: wakeWord,
        onEvent: (_) {},
        follow: true,
      );
      expect(await got.moveNext(), isTrue);
      expect(got.current['wake_verified'], expected);
      verified.end();
    }
    await server.close(force: true);
  });
}
