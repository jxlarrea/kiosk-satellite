import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/permissions.dart';
import 'package:kiosk_satellite/managers/audio/mic_hub.dart';
import 'package:kiosk_satellite/managers/wake_word/engine.dart';
import 'package:kiosk_satellite/managers/wake_word/isolate_engine.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/native_mic.dart';

class _DualTapTestEngine extends IsolateWakeEngine {
  _DualTapTestEngine(super.log, {super.spawner, super.micPermission});

  @override
  String get tag => 'test_dual';

  @override
  WakeWordEngineType get engineType => WakeWordEngineType.vsWakeWord;

  @override
  void Function(SendPort) get isolateEntry => (_) {};

  @override
  Future<WakeModelPayload?> loadModels(WakeWordConfig config) async =>
      const WakeModelPayload(
        models: [
          {'id': 'hey_jarvis'},
        ],
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final hub = MicHub.instance;
  final opener = hub.opener;

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'RTSP shares capture and browser ownership releases every native reader',
    () async {
      var opens = 0;
      var closes = 0;
      final captures = <StreamController<Uint8List>>[];
      hub.opener = () {
        opens++;
        final stream = StreamController<Uint8List>(
          onCancel: () {
            closes++;
          },
        );
        captures.add(stream);
        return stream.stream;
      };
      final wakeFrames = <Uint8List>[];
      final rtspFrames = <Uint8List>[];
      final wake = hub.stream().listen(wakeFrames.add);
      final rtsp = hub.stream().listen(rtspFrames.add);
      await settle();
      expect(opens, 1);
      captures.last.add(Uint8List.fromList([1, 2]));
      await settle();
      expect(wakeFrames.single, rtspFrames.single);
      await wake.cancel();
      await settle();
      expect(closes, 0);
      await hub.setBrowserCapturing(true);
      expect(closes, 1);
      expect(hub.capturing, false);
      await hub.bounce();
      expect(opens, 1);
      await hub.setBrowserCapturing(false);
      expect(opens, 2);
      await rtsp.cancel();
      await settle();
      expect(closes, 2);
      hub.opener = opener;
      for (final stream in captures) {
        await stream.close();
      }
    },
  );

  test(
    'a subscriber joining during cancellation waits before reopening',
    () async {
      final closed = Completer<void>();
      var opens = 0;
      hub.opener = () {
        opens++;
        return StreamController<Uint8List>(
          onCancel: () => closed.future,
        ).stream;
      };
      final first = hub.stream().listen((_) {});
      await settle();
      await first.cancel();
      await settle();
      final second = hub.stream().listen((_) {});
      await settle();
      expect(opens, 1);
      closed.complete();
      await settle();
      expect(opens, 2);
      await second.cancel();
      await settle();
      hub.opener = opener;
    },
  );

  test('the tap hears only a capture someone else holds open', () async {
    var opens = 0;
    final capture = StreamController<Uint8List>();
    hub.opener = () {
      opens++;
      return capture.stream;
    };
    final tapped = <Uint8List>[];
    final tap = hub.tap().listen(tapped.add);
    await settle();
    expect(opens, 0);
    expect(hub.capturing, false);
    final wake = hub.stream().listen((_) {});
    await settle();
    expect(opens, 1);
    capture.add(Uint8List.fromList([1, 2]));
    await settle();
    expect(tapped, hasLength(1));
    await wake.cancel();
    await settle();
    // The tap alone keeps nothing open.
    expect(hub.capturing, false);
    await tap.cancel();
    hub.opener = opener;
    await capture.close();
  });

  test('NativeMic.decodeEvent handles both single Uint8List and dual-tap List<Object?>', () {
    final single = Uint8List.fromList([1, 2, 3, 4]);
    final decodedSingle = NativeMic.decodeEvent(single);
    expect(identical(decodedSingle.pcm, single), true);
    expect(identical(decodedSingle.wake, single), true);

    final clean = Uint8List.fromList([10, 20, 30]);
    final wake = Uint8List.fromList([40, 50, 60]);
    final decodedDual = NativeMic.decodeEvent(<Object?>[clean, wake]);
    expect(identical(decodedDual.pcm, clean), true);
    expect(identical(decodedDual.wake, wake), true);
  });

  test('dualStream shares one native capture while stream and tap get clean pcm', () async {
    var opens = 0;
    final capture = StreamController<DualMicChunk>();
    hub.dualOpener = () {
      opens++;
      return capture.stream;
    };
    final cleanReceived = <Uint8List>[];
    final tapReceived = <Uint8List>[];
    final dualReceived = <DualMicChunk>[];

    final subDual = hub.dualStream().listen(dualReceived.add);
    final subClean = hub.stream().listen(cleanReceived.add);
    final subTap = hub.tap().listen(tapReceived.add);
    await settle();
    expect(opens, 1);

    final humanPcm = Uint8List.fromList([11, 22]);
    final wakePcm = Uint8List.fromList([77, 88]);
    capture.add((pcm: humanPcm, wake: wakePcm));
    await settle();

    expect(cleanReceived.single, humanPcm);
    expect(tapReceived.single, humanPcm);
    expect(dualReceived.single.pcm, humanPcm);
    expect(dualReceived.single.wake, wakePcm);

    await subDual.cancel();
    await settle();
    expect(hub.capturing, true);
    await subClean.cancel();
    await settle();
    expect(hub.capturing, false);
    await subTap.cancel();
    hub.dualOpener = null;
    await capture.close();
  });

  test('IsolateWakeEngine feeds wake tap to isolate and clean human tap to wakeClip and STT stream', () async {
    final capture = StreamController<DualMicChunk>();
    hub.dualOpener = () => capture.stream;

    final isolateRx = ReceivePort();
    final isolateReceivedPcm = <Uint8List>[];
    late SendPort toEngine;

    final engine = _DualTapTestEngine(
      Logger(),
      micPermission: () async => PermissionOutcome.granted,
      spawner: (_, mainPort, _) async {
        toEngine = mainPort;
        isolateRx.listen((msg) {
          if (msg is Map && msg['type'] == WakeMsg.init) {
            mainPort.send({'type': WakeMsg.ready});
          } else if (msg is Map && msg['type'] == WakeMsg.stop) {
            mainPort.send({'type': WakeMsg.stopped});
          } else if (msg is Uint8List) {
            isolateReceivedPcm.add(msg);
          }
        });
        mainPort.send(isolateRx.sendPort);
        return null;
      },
    );

    await engine.start(
      config: const WakeWordConfig(
        engine: WakeWordEngineType.vsWakeWord,
        models: [
          WakeWordModelRef(
            id: 'hey_jarvis',
            wakeWord: 'Hey Jarvis',
            manifestUrl: 'https://example.invalid/hey_jarvis.json',
          ),
        ],
      ),
      onDetection: (_) async {},
    );
    expect(engine.running, true);

    final humanWake = Uint8List.fromList(List<int>.filled(2560, 0x11));
    final asrWake = Uint8List.fromList(List<int>.filled(2560, 0x77));
    capture.add((pcm: humanWake, wake: asrWake));
    await settle();

    expect(isolateReceivedPcm, hasLength(1));
    expect(isolateReceivedPcm.single[0], 0x77);

    toEngine.send({
      'type': WakeMsg.detection,
      'id': 'hey_jarvis',
      'wakeEndSample': 640,
    });
    await settle();

    final clip = engine.wakeClip(const Duration(milliseconds: 80));
    expect(clip, isNotNull);
    expect(clip!.every((b) => b == 0x11), true);

    final sttChunks = <Uint8List>[];
    await engine.startAudioStream((pcm, _) => sttChunks.add(pcm));
    final humanCmd = Uint8List.fromList(List<int>.filled(2560, 0x22));
    final asrCmd = Uint8List.fromList(List<int>.filled(2560, 0x88));
    capture.add((pcm: humanCmd, wake: asrCmd));
    await settle();

    expect(sttChunks, isNotEmpty);
    expect(sttChunks.first.every((b) => b == 0x11), true);
    expect(sttChunks.last.every((b) => b == 0x22), true);

    await engine.stop();
    isolateRx.close();
    hub.dualOpener = null;
    await capture.close();
  });
}
