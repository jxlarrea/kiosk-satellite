import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/permissions.dart';
import 'package:kiosk_satellite/managers/voice/wake_catalog.dart';
import 'package:kiosk_satellite/managers/wake_word/engine.dart';
import 'package:kiosk_satellite/managers/wake_word/ks_wake/ks_wake_engine.dart';
import 'package:kiosk_satellite/managers/wake_word/ks_wake/ks_wake_ffi.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_msg.dart';

void main() {
  test('ksWakePathAuthTag is deterministic and sensitive to path bytes', () {
    const p1 =
        '/data/user/0/me.jxl.kiosk_satellite/files/ks_wake_models/alexa.kswake';
    const p2 =
        '/data/user/0/me.jxl.kiosk_satellite/files/ks_wake_models/ok_nabu.kswake';
    expect(ksWakePathAuthTag(p1), equals(ksWakePathAuthTag(p1)));
    expect(ksWakePathAuthTag(p1), isNot(equals(ksWakePathAuthTag(p2))));
  });

  test('buildWakeConfig resolves KS-Wake curated models and stop word', () {
    final cfg = buildWakeConfig(
      engine: WakeWordEngineType.ksWake,
      activeIds: const ['hey_jarvis', 'hey_mycroft', 'ok_nova', 'alexa'],
      sensitivity: 'very',
      fineTune: 5,
      stopFineTune: -5,
      noiseGate: true,
      stopWord: true,
    );
    expect(cfg.engine, WakeWordEngineType.ksWake);
    expect(cfg.models.map((m) => m.id).toList(), ['hey_jarvis', 'ok_nova']);
    expect(
      cfg.models.first.manifestUrl,
      'asset:///assets/wake_words/ks_wake/hey_jarvis.kswake',
    );
    expect(cfg.models.first.thresholdOffset, closeTo(-0.21, 1e-9));
    expect(cfg.models.first.playbackConfidenceScale, isNull);
    expect(cfg.stopModel, isNotNull);
    expect(cfg.stopModel!.id, 'ok_stop');
    expect(cfg.stopModel!.thresholdOffset, closeTo(-0.04, 1e-9));
  });

  test(
    'KsWakeEngine materializes models, caches matching headers and trims wake end',
    () async {
      final scratchRoot = Directory('/mnt/dev/scratchpad-gemini/kiosk-satellite');
      if (!await scratchRoot.exists()) {
        await scratchRoot.create(recursive: true);
      }
      final tmpDir = await scratchRoot.createTemp('ks_wake_engine_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      var reads = 0;
      Future<Uint8List> fakeReader(String url) async {
        reads++;
        final name = Uri.parse(url).pathSegments.last;
        final file = File('assets/wake_words/ks_wake/$name');
        return file.readAsBytes();
      }

      final micCtrl = StreamController<Uint8List>.broadcast();
      addTearDown(micCtrl.close);

      SendPort? toEngine;
      final fromEngine = ReceivePort();
      addTearDown(fromEngine.close);
      final isolateMsgs = <Object?>[];
      final readySent = Completer<Map>();

      fromEngine.listen((msg) {
        isolateMsgs.add(msg);
        if (msg is Map && msg['type'] == WakeMsg.init) {
          if (!readySent.isCompleted) readySent.complete(msg);
          toEngine?.send({'type': WakeMsg.ready});
        } else if (msg is Map && msg['type'] == WakeMsg.stop) {
          toEngine?.send({'type': WakeMsg.stopped});
        }
      });

      final engine = KsWakeEngine(
        Logger(),
        cacheDirectory: () async => tmpDir,
        reader: fakeReader,
        mic: () => micCtrl.stream,
        micPermission: () async => PermissionOutcome.granted,
        spawner: (entry, mainPort, debugName) async {
          toEngine = mainPort;
          mainPort.send(fromEngine.sendPort);
          return null;
        },
      );

      final cfg = buildWakeConfig(
        engine: WakeWordEngineType.ksWake,
        activeIds: const ['hey_jarvis', 'ok_nova'],
        sensitivity: 'moderately',
        noiseGate: false,
        stopWord: true,
      );

      final detected = <String>[];
      var stopFired = 0;
      await engine.start(
        config: cfg,
        onDetection: (m) async => detected.add(m.id),
        onStopDetection: () async => stopFired++,
      );

      expect(engine.running, isTrue);
      expect(engine.supportsStopWord, isTrue);
      expect(engine.wakeEndIsAligned, isTrue);
      expect(engine.modelPrecision('hey_jarvis'), 'int8');
      expect(engine.modelPrecision('ok_nova'), 'int8');
      expect(engine.modelPrecision('ok_stop'), 'int8');

      final initMsg = await readySent.future;
      expect(File('${initMsg['backbonePath']}').existsSync(), isTrue);
      expect((initMsg['models'] as List).length, 3);
      expect(reads, 4);

      // Feed two 1280-sample chunks (2560 samples total) and simulate an aligned
      // wake-word end at sample 1600: pre-roll must trim away the first 1600
      // samples and deliver only the 960 trailing command samples.
      final chunk = Uint8List(1280 * 2);
      micCtrl.add(chunk);
      micCtrl.add(chunk);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      toEngine!.send({
        'type': WakeMsg.detection,
        'id': 'hey_jarvis',
        'wakeWord': 'Hey Jarvis',
        'wakeEndSample': 1600,
        'score': 0.994,
        'threshold': 0.888,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(detected, ['hey_jarvis']);

      var streamedSamples = 0;
      await engine.startAudioStream((pcm, preRoll) {
        if (preRoll) streamedSamples += pcm.length ~/ 2;
      });
      expect(streamedSamples, 2560 - 1600);

      toEngine!.send({
        'type': WakeMsg.detection,
        'id': 'ok_stop',
        'wakeWord': 'Ok Stop',
        'stop': true,
        'score': 0.991,
        'threshold': 0.976,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(stopFired, 1);

      await engine.stop();

      // Restarting with identical KSWW0002 headers reuses cached files on disk
      // without rewriting them.
      final backboneMtime = File(
        '${tmpDir.path}/ks_wake_backbone_v3_q8.kswake',
      ).lastModifiedSync();
      final payload2 = await engine.loadModels(cfg);
      expect(payload2, isNotNull);
      expect(
        File(
          '${tmpDir.path}/ks_wake_backbone_v3_q8.kswake',
        ).lastModifiedSync(),
        equals(backboneMtime),
      );
    },
  );
}
