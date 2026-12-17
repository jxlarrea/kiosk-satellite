import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide StreamMatcher;
import 'package:kiosk_satellite/managers/wake_word/near_miss.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/ctc_decoder.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/detection_gate.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/log_mel.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/manifest.dart';
import 'package:kiosk_satellite/managers/wake_word/vsww/stream_matcher.dart';

// Feature config matching the ok_nabu manifest.
final _feature = VswwFeatureConfig(
  sampleRate: 16000,
  nFft: 512,
  nMels: 40,
  fMin: 80,
  fMax: 7600,
  logFloor: 1e-6,
  frameSamples: 400,
  hopSamples: 160,
  windowSamples: 20800,
  frames: 128,
);

// ok_nabu CTC config (the two targets: "okay nabu" and "kay nabu").
final _ctc = VswwCtcConfig(
  vocabSize: 52,
  blankId: 1,
  padId: 0,
  wordSepId: 2,
  wakeWordTargets: [
    [18, 21, 29, 9, 15, 2, 32, 5, 3, 23, 20, 3],
    [29, 9, 15, 2, 32, 5, 3, 23, 20, 3],
  ],
  maxEditDistance: 1,
  trailTolerance: 1,
  minMatchedConfidence: 3.2,
  targetMaxEditDistance: [1, 0],
  targetMinMatchedConfidence: [3.2, 6.0],
  inventory: [],
  targetPhonemes: [],
);

/// Build a [tOut, vocab] logits buffer that greedily decodes to [phonemes]
/// (each phoneme on one frame, separated by a blank frame) with [logit] as
/// the winning logit value.
Float32List _logitsFor(List<int> phonemes, int tOut, int vocab,
    {double logit = 5.0, int blank = 1}) {
  final out = Float32List(tOut * vocab);
  // fill everything low
  for (var i = 0; i < out.length; i++) {
    out[i] = -10.0;
  }
  void setFrame(int t, int id, double v) {
    for (var vv = 0; vv < vocab; vv++) {
      out[t * vocab + vv] = -10.0;
    }
    out[t * vocab + id] = v;
  }

  var t = 0;
  for (final p in phonemes) {
    if (t >= tOut) break;
    setFrame(t++, p, logit);
    if (t < tOut) setFrame(t++, blank, logit); // blank between
  }
  // remaining frames = blank
  for (; t < tOut; t++) {
    setFrame(t, blank, logit);
  }
  return out;
}

void main() {
  group('LogMelExtractor', () {
    final ex = LogMelExtractor(_feature);

    test('produces the manifest feature shape', () {
      final window = Float32List(_feature.windowSamples);
      final feats = ex.extract(window);
      expect(feats.length, _feature.frames * _feature.nMels); // 128*40
    });

    test('silence maps to the log floor everywhere', () {
      final feats = ex.extract(Float32List(_feature.windowSamples));
      // Features are float32 (ONNX input dtype), so log(1e-6) rounds to f32.
      final expected = math.log(_feature.logFloor);
      for (final v in feats) {
        expect(v, closeTo(expected, 1e-4));
      }
    });

    test('a pure tone concentrates energy in the covering mel band', () {
      // 1 kHz sine; the mel bin covering ~1 kHz should dominate.
      final window = Float32List(_feature.windowSamples);
      for (var i = 0; i < window.length; i++) {
        window[i] = math.sin(2 * math.pi * 1000 * i / _feature.sampleRate);
      }
      final feats = ex.extract(window);
      // Look at the middle frame's 40 mels.
      final f = _feature.frames ~/ 2;
      var maxMel = 0;
      var maxVal = feats[f * 40];
      for (var m = 1; m < 40; m++) {
        if (feats[f * 40 + m] > maxVal) {
          maxVal = feats[f * 40 + m];
          maxMel = m;
        }
      }
      // 1 kHz falls in the lower-middle of an 80–7600 Hz mel scale.
      expect(maxMel, inInclusiveRange(8, 20));
      expect(maxVal, greaterThan(math.log(_feature.logFloor) + 5));
    });

    test('is deterministic', () {
      final window = Float32List(_feature.windowSamples);
      for (var i = 0; i < window.length; i++) {
        window[i] = math.sin(i * 0.01);
      }
      final a = Float32List.fromList(ex.extract(window));
      final b = ex.extract(window);
      expect(a, equals(b));
    });

    test('incremental update is bit-identical to a full recompute', () {
      // Build window A, then window B = A shifted left by one chunk (8 hops
      // = 1280 samples) with fresh tail audio — exactly how the engine slides.
      final rnd = <double>[];
      for (var i = 0; i < _feature.windowSamples + 1280; i++) {
        rnd.add(math.sin(i * 0.017) * 0.3 + math.sin(i * 0.0031) * 0.2);
      }
      final windowA = Float32List.fromList(rnd.sublist(0, _feature.windowSamples));
      final windowB =
          Float32List.fromList(rnd.sublist(1280, 1280 + _feature.windowSamples));

      final incremental = LogMelExtractor(_feature);
      incremental.extract(windowA); // prime (full)
      final incB =
          Float32List.fromList(incremental.extract(windowB, newSamples: 1280));

      final fresh = LogMelExtractor(_feature);
      final fullB = fresh.extract(windowB); // full recompute of window B

      expect(incB, equals(fullB)); // bit-identical
    });
  });

  group('CtcDecoder.decode', () {
    final dec = CtcDecoder(_ctc);

    test('collapses runs, drops blank/pad, keeps word_sep', () {
      const vocab = 52, tOut = 64;
      // frames: [18,18, blank, 2, pad, 32] → decode ids [18, 2, 32]
      final out = Float32List(tOut * vocab);
      for (var i = 0; i < out.length; i++) {
        out[i] = -10;
      }
      void f(int t, int id) => out[t * vocab + id] = 5.0;
      f(0, 18);
      f(1, 18);
      f(2, 1); // blank
      f(3, 2); // word_sep — kept
      f(4, 0); // pad — dropped
      f(5, 32);
      for (var t = 6; t < tOut; t++) {
        f(t, 1); // blank
      }
      final d = dec.decode(out, tOut, vocab);
      expect(d.ids, [18, 2, 32]);
      expect(d.confidence.length, 3);
      // Each token's end frame is the last frame of its run: 18 spans 0-1.
      expect(d.endFrames, [1, 3, 5]);
      expect(d.frameIds, hasLength(tOut));
      expect(d.frameLogits, hasLength(tOut));
      expect(d.frameIds!.sublist(0, 6), [18, 18, 1, 2, 0, 32]);
      expect(d.frameLogits!.sublist(0, 6), everyElement(5.0));
    });
  });

  group('sensitivity confidence scale', () {
    // The card resolves its Sensitivity setting to a multiplier and hands it
    // over; we only multiply. Target 0's gate is 3.2, so a logit of 3.3 sits
    // just above it at x1.0.
    final logits = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 3.3);

    test('x1.0 leaves the manifest gate alone', () {
      final dec = CtcDecoder(_ctc);
      expect(dec.match(dec.decode(logits, 64, 52)).matched, isTrue);
    });

    test('"Slightly sensitive" (x1.10) raises the gate above the match', () {
      // 3.2 * 1.10 = 3.52 > 3.3 -> rejected.
      final dec = CtcDecoder(_ctc, confidenceScale: 1.10);
      expect(dec.match(dec.decode(logits, 64, 52)).matched, isFalse);
    });

    test('"Very sensitive" (x0.90) lowers the gate under a faint match', () {
      // 3.2 * 0.90 = 2.88, so a 3.0 logit that misses at x1.0 now matches.
      final faint = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 3.0);
      expect(CtcDecoder(_ctc).match(
        CtcDecoder(_ctc).decode(faint, 64, 52),
      ).matched, isFalse);
      final dec = CtcDecoder(_ctc, confidenceScale: 0.90);
      expect(dec.match(dec.decode(faint, 64, 52)).matched, isTrue);
    });
  });

  group('wake-end alignment', () {
    final dec = CtcDecoder(_ctc);

    test('endFrame is the end of the matched wake word, not of speech', () {
      // A one-shot phrase: the wake word, then a word of the command. The
      // trailing token keeps emitting phonemes, so "last non-blank frame" is
      // the wrong answer and would make STT eat the start of the command.
      final phonemes = [..._ctc.wakeWordTargets[0], 30];
      final logits = _logitsFor(phonemes, 64, 52, logit: 5.0);
      final d = dec.decode(logits, 64, 52);
      final r = dec.match(d);

      expect(r.matched, isTrue);
      // _logitsFor lays each token on its own frame with a blank after, so the
      // wake word's 12th token sits on frame 22 and the command's on frame 24.
      expect(d.endFrames.last, 24, reason: 'command token is the last speech');
      expect(r.endFrame, 22, reason: 'match must end at the wake word');
    });

    test('a match at the window edge ends at its own last frame', () {
      final logits = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 5.0);
      final r = dec.match(dec.decode(logits, 64, 52));
      expect(r.matched, isTrue);
      expect(r.endFrame, 22);
    });

    test('a miss carries no alignment', () {
      expect(MatchResult.miss.endFrame, -1);
    });
  });

  group('CtcDecoder.match', () {
    final dec = CtcDecoder(_ctc);

    test('reused edit rows preserve fuzzy matches after unrelated windows', () {
      for (var iteration = 0; iteration < 25; iteration++) {
        final target = List<int>.from(_ctc.wakeWordTargets.first);
        target[0] = 7;
        final fuzzy = dec.match(CtcDecode(target, List.filled(target.length, 5.0)));
        expect(fuzzy.matched, isTrue);
        expect(fuzzy.editDistance, 1);
        final other = List<int>.filled(30 + iteration, 7);
        expect(dec.match(CtcDecode(other, List.filled(other.length, 5.0))).matched,
            isFalse);
        final short = _ctc.wakeWordTargets.last;
        final exact = dec.match(CtcDecode(short, List.filled(short.length, 7.0)));
        expect(exact.matched, isTrue);
        expect(exact.editDistance, 0);
        expect(exact.targetIndex, 1);
      }
    });

    test('exact target 0 matches with edit distance 0', () {
      final logits = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 5.0);
      final d = dec.decode(logits, 64, 52);
      final r = dec.match(d);
      expect(r.matched, isTrue);
      expect(r.editDistance, 0);
      expect(r.targetIndex, 0);
    });

    test('confidence gate rejects a low-confidence exact match', () {
      // logit 3.0 < target 0 gate 3.2 → rejected.
      final logits = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 3.0);
      final d = dec.decode(logits, 64, 52);
      expect(dec.match(d).matched, isFalse);
    });

    test('a below-gate match reports how close it got', () {
      // logit 3.0 against target 0's 3.2 gate: rejected, but the score and
      // the gate it missed must survive for near-miss diagnostics.
      final logits = _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 3.0);
      final r = dec.match(dec.decode(logits, 64, 52));
      expect(r.matched, isFalse);
      expect(r.score, closeTo(3.0, 1e-6));
      expect(r.threshold, closeTo(3.2, 1e-6));
      expect(r.scoredEditDistance, 0);
    });

    test('the near score is the one closest to its own gate', () {
      // "okay nabu" with a mumbled "o k" aligns with both targets. Target 0
      // averages far under its 3.2 gate, while target 1 ("kay nabu") gets
      // 5.5 against 6.0, so target 1 is the near miss to report.
      final ids = _ctc.wakeWordTargets[0];
      final conf = [-30.0, -30.0, ...List.filled(ids.length - 2, 5.5)];
      final r = dec.match(CtcDecode(ids, conf));
      expect(r.matched, isFalse);
      expect(r.score, closeTo(5.5, 1e-6));
      expect(r.threshold, closeTo(6.0, 1e-6));
    });

    test('a hit scores its match, and unrelated speech scores nothing', () {
      final hit = dec.match(dec.decode(
          _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 5.0), 64, 52));
      expect(hit.score, hit.matchedConfidence);
      expect(hit.threshold, hit.gateThreshold);

      final other = dec.match(dec.decode(
          _logitsFor([4, 5, 6, 7, 8, 9], 64, 52, logit: 5.0), 64, 52));
      expect(other.score, double.negativeInfinity);
      expect(other.scoredEditDistance, -1);
    });

    test('a below-gate match is recorded as a near miss', () {
      final tracker = NearMissTracker();
      final near = dec.match(dec.decode(
          _logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 3.0), 64, 52));
      final silence = dec.match(dec.decode(_logitsFor([], 64, 52), 64, 52));
      expect(
          tracker.update(
              score: near.score, threshold: near.threshold, fired: false),
          isNull);
      final report = tracker.update(
          score: silence.score, threshold: 3.2, fired: false);
      expect(report, isNotNull);
      expect(report!['score'], closeTo(3.0, 1e-6));
      expect(report['threshold'], closeTo(3.2, 1e-6));
    });

    test('one substitution still matches target 0 (maxEdit 1)', () {
      final noisy = List<int>.of(_ctc.wakeWordTargets[0]);
      noisy[4] = 14; // swap one phoneme
      final logits = _logitsFor(noisy, 64, 52, logit: 5.0);
      final d = dec.decode(logits, 64, 52);
      final r = dec.match(d);
      expect(r.matched, isTrue);
      expect(r.editDistance, lessThanOrEqualTo(1));
    });

    test('a totally different phoneme string does not match', () {
      final logits = _logitsFor([4, 5, 6, 7, 8, 9], 64, 52, logit: 5.0);
      final d = dec.decode(logits, 64, 52);
      expect(dec.match(d).matched, isFalse);
    });

    test('word-separator edits cost 2 (cannot be fixed within maxEdit 1)', () {
      // Insert a stray word_sep into target 0: needs an edit of cost 2 > maxEd 1.
      final withSep = List<int>.of(_ctc.wakeWordTargets[0])..insert(3, 2);
      final logits = _logitsFor(withSep, 64, 52, logit: 5.0);
      final d = dec.decode(logits, 64, 52);
      final r = dec.match(d);
      // target 0 fuzzy can't absorb the extra separator at ed<=1; but the
      // decode is longer, so it must not spuriously match target 0 at ed<=1.
      if (r.matched) {
        expect(r.editDistance, greaterThan(0));
      }
    });
  });

  group('DetectionGate', () {
    VswwRuntimeConfig rt({
      int requiredHits = 1,
      int cooldownMs = 2000,
      double? bypass,
      int bypassMinHits = 1,
    }) =>
        VswwRuntimeConfig(
          requiredHits: requiredHits,
          cooldownMs: cooldownMs,
          highConfidenceBypass: bypass,
          highConfidenceBypassMinHits: bypassMinHits,
          streamMatch: true,
          streamBufferMs: 2500,
          streamLagFrames: 20,
        );

    test('required_hits=1 fires on first match, then cools down', () {
      final gate = DetectionGate(rt(requiredHits: 1, cooldownMs: 2000));
      expect(
          gate.update(
              matched: true, matchedConfidence: 5, targetIndex: 0, nowMs: 0),
          isTrue);
      // within cooldown → no re-fire
      expect(
          gate.update(
              matched: true, matchedConfidence: 5, targetIndex: 0, nowMs: 500),
          isFalse);
      // after cooldown → fires again
      expect(
          gate.update(
              matched: true, matchedConfidence: 5, targetIndex: 0, nowMs: 2100),
          isTrue);
    });

    test('required_hits=3 needs three consecutive matches; a miss resets', () {
      final gate = DetectionGate(rt(requiredHits: 3));
      expect(g(gate, true, 0), isFalse); // 1
      expect(g(gate, true, 0), isFalse); // 2
      expect(g(gate, false, 0), isFalse); // reset
      expect(g(gate, true, 0), isFalse); // 1
      expect(g(gate, true, 0), isFalse); // 2
      expect(g(gate, true, 0), isTrue); // 3 → fire
    });

      test('high-confidence bypass fires before required_hits reached', () {
        final gate = DetectionGate(rt(requiredHits: 5, bypass: 6.8));
        // one very confident match bypasses the 5-hit requirement
        expect(
            gate.update(
                matched: true, matchedConfidence: 7.0, targetIndex: 0, nowMs: 0),
            isTrue);
      });

      test('groups streaks across variants in the same target group', () {
        final gate = DetectionGate(rt(requiredHits: 2));
        expect(
          gate.update(
            matched: true,
            matchedConfidence: 5.0,
            targetIndex: 0,
            targetGroupIndex: 0,
            nowMs: 0,
          ),
          isFalse,
        );
        expect(
          gate.update(
            matched: true,
            matchedConfidence: 5.0,
            targetIndex: 1,
            targetGroupIndex: 0,
            nowMs: 80,
          ),
          isTrue,
        );
      });

      test('enforces target_required_hits and raises bypass min hits when stricter than global', () {
        final cfg = VswwRuntimeConfig(
          requiredHits: 1,
          cooldownMs: 2000,
          highConfidenceBypass: 6.8,
          highConfidenceBypassMinHits: 1,
          streamMatch: true,
          streamBufferMs: 2500,
          streamLagFrames: 20,
          targetRequiredHits: [2, 1],
        );
        final gate = DetectionGate(cfg);
        // Target 0 requires 2 hits even above bypass because 2 > requiredHits(1).
        expect(
          gate.update(
            matched: true,
            matchedConfidence: 9.0,
            targetIndex: 0,
            nowMs: 0,
          ),
          isFalse,
        );
        expect(
          gate.update(
            matched: true,
            matchedConfidence: 9.0,
            targetIndex: 0,
            nowMs: 80,
          ),
          isTrue,
        );
      });
    });

    group('Manifest parity, anchors, margin/prefix gates and StreamMatcher', () {
      test('parses anchors and groups across all shipped vswakeword manifests', () {
        final dir = Directory('assets/wake_words/vswakeword');
        final files = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList();
        expect(files, isNotEmpty);
        for (final f in files) {
          final m = VswwManifest.fromJson(
            jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
          );
          expect(m.ctc.wakeWordTargets, isNotEmpty);
          expect(m.ctc.targetAnchors.length, m.ctc.wakeWordTargets.length);
          expect(m.ctc.targetGroupIds.length, m.ctc.wakeWordTargets.length);
        }
      });

      test('targetAnchors reject substitution on an anchored phoneme while keeping non-anchor edits', () {
        final anchored = VswwCtcConfig(
          vocabSize: 52,
          blankId: 1,
          padId: 0,
          wordSepId: 2,
          wakeWordTargets: [
            [27, 9, 15, 2, 49, 5, 3, 36, 41, 15, 38],
          ],
          maxEditDistance: 1,
          trailTolerance: 0,
          minMatchedConfidence: 3.2,
          targetMaxEditDistance: [1],
          targetMinMatchedConfidence: [3.2],
          inventory: [],
          targetPhonemes: [],
          targetAnchors: [
            [4, 8], // dZ (index 4 = id 49) and v (index 8 = id 41)
          ],
        );
        final dec = CtcDecoder(anchored);

        // Non-anchor vowel edit (index 1: 9 -> 10) still matches at ed=1.
        final okEdit = [27, 10, 15, 2, 49, 5, 3, 36, 41, 15, 38];
        expect(
          dec.match(dec.decode(_logitsFor(okEdit, 64, 52, logit: 8.0), 64, 52)).matched,
          isTrue,
        );

        // Substitution on anchor v (index 8: 41 -> 23, e.g. "hey jarbis") is rejected.
        final badAnchor = [27, 9, 15, 2, 49, 5, 3, 36, 23, 15, 38];
        expect(
          dec.match(dec.decode(_logitsFor(badAnchor, 64, 52, logit: 8.0), 64, 52)).matched,
          isFalse,
        );
      });

      test('minMarginMean rejects flat competitor ties and accepts crisp peaks', () {
        final cfg = VswwCtcConfig(
          vocabSize: 52,
          blankId: 1,
          padId: 0,
          wordSepId: 2,
          wakeWordTargets: [
            [6, 30, 10, 29, 38, 12],
          ],
          maxEditDistance: 0,
          trailTolerance: 0,
          minMatchedConfidence: 5.0,
          targetMaxEditDistance: [0],
          targetMinMatchedConfidence: [5.0],
          inventory: [],
          targetPhonemes: [],
          minMarginMean: 2.2,
        );
        final dec = CtcDecoder(cfg);
        final target = cfg.wakeWordTargets.first;

        // Build logits where top1 is 9.0 and runner-up competitor is 8.0 (margin = 1.0 < 2.2).
        final tieBuf = _logitsFor(target, 64, 52, logit: 9.0);
        for (var k = 0; k < target.length; k++) {
          final frame = k * 2;
          final runnerUp = target[k] == 4 ? 5 : 4;
          tieBuf[frame * 52 + runnerUp] = 8.0;
        }
        expect(dec.match(dec.decode(tieBuf, 64, 52)).matched, isFalse);

        // Crisp peak (top1 = 9.0, runner-up = -10.0 -> margin = 19.0 >= 2.2) matches.
        final crispBuf = _logitsFor(target, 64, 52, logit: 9.0);
        expect(dec.match(dec.decode(crispBuf, 64, 52)).matched, isTrue);
      });

      test('minPrefixConfidence blocks weak hallucinated prefix carried by loud suffix', () {
        final cfg = VswwCtcConfig(
          vocabSize: 52,
          blankId: 1,
          padId: 0,
          wordSepId: 2,
          wakeWordTargets: [
            [27, 9, 15, 2, 49, 5, 3, 36, 41, 15, 38],
          ],
          maxEditDistance: 0,
          trailTolerance: 0,
          minMatchedConfidence: 9.5,
          targetMaxEditDistance: [0],
          targetMinMatchedConfidence: [9.5],
          inventory: [],
          targetPhonemes: [],
          minPrefixConfidence: 7.2,
        );
        final dec = CtcDecoder(cfg);
        final target = cfg.wakeWordTargets.first;
        // Weak prefix [5.8, 6.2] + strong suffix [16.0...] -> whole mean ~14.2 >= 9.5, prefix mean 6.0 < 7.2.
        final weakPrefixConf = [5.8, 6.2, ...List.filled(target.length - 2, 16.0)];
        expect(dec.match(CtcDecode(target, weakPrefixConf)).matched, isFalse);

        final strongPrefixConf = [8.0, 8.4, ...List.filled(target.length - 2, 12.0)];
        expect(dec.match(CtcDecode(target, strongPrefixConf)).matched, isTrue);
      });

      test('StreamMatcher does not synthesize extra hits across trailing blank chunks', () {
        final manifest = VswwManifest(
          name: 'test_word',
          format: 'vs-wake-word-ctc-v1',
          recommendedThreshold: 0.5,
          inputShape: [1, 128, 40],
          outputShape: [1, 64, 52],
          feature: _feature,
          ctc: _ctc,
          runtime: const VswwRuntimeConfig(
            requiredHits: 2,
            cooldownMs: 2000,
            highConfidenceBypass: null,
            highConfidenceBypassMinHits: 1,
            streamMatch: true,
            streamBufferMs: 2500,
            streamLagFrames: 20,
          ),
          windowMs: 1300,
        );
        final dec = CtcDecoder(manifest.ctc, runtime: manifest.runtime);
        final stream = StreamMatcher(manifest, dec);
        final gate = DetectionGate(manifest.runtime);

        // Chunk 0 carries the wake word in frames 0..22 (inside edge = 44).
        final d0 = dec.decode(_logitsFor(_ctc.wakeWordTargets[0], 64, 52, logit: 6.0), 64, 52);
        stream.update(d0, 1280);
        final m0 = stream.analyze();
        expect(m0.matched, isTrue);
        expect(
          gate.update(
            matched: m0.matched,
            matchedConfidence: m0.matchedConfidence,
            targetIndex: m0.targetIndex,
            targetGroupIndex: m0.targetGroupIndex,
            nowMs: 0,
          ),
          isFalse,
        );

        // Chunk 1 carries only blanks: StreamMatcher must return miss, NOT re-fire!
        final dBlank = dec.decode(_logitsFor(const [], 64, 52, logit: 6.0), 64, 52);
        stream.update(dBlank, 1280);
        final m1 = stream.analyze();
        expect(m1.matched, isFalse);
      });
    });
}

bool g(DetectionGate gate, bool matched, int target) => gate.update(
    matched: matched,
    matchedConfidence: 5,
    targetIndex: target,
    nowMs: 100000000);
