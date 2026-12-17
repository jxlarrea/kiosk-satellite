import 'dart:math' as math;
import 'dart:typed_data';

import 'manifest.dart';

/// Result of greedy CTC decoding: the collapsed phoneme ids, per-phoneme
/// confidence (mean raw logit of the frame-run that emitted it) and peak
/// competitor margin (top1 - top2 logit) per run.
class CtcDecode {
  CtcDecode(
    this.ids,
    this.confidence, [
    this.endFrames = const [],
    this.frameIds,
    this.frameLogits,
    this.peakMargin = const [],
    this.frameMargins,
  ]);
  final List<int> ids;
  final List<double> confidence;

  /// Peak (top1 - top2) logit margin across each collapsed token's frame run.
  final List<double> peakMargin;

  /// Index of the last raw frame in each collapsed token's run, in whatever
  /// timeline the logits came from (an inference window for [CtcDecoder.decode]
  /// or the stitched buffer for [StreamMatcher.analyze]). Lets a caller recover
  /// when a matched wake word ended, which the collapsed [ids] alone cannot
  /// say. Empty when the caller does not need alignment.
  final List<int> endFrames;

  /// Per-frame greedy winners and competitor margins. These reusable buffers
  /// let the streaming matcher consume the decode without scanning the full
  /// logits again.
  final Int32List? frameIds;
  final Float32List? frameLogits;
  final Float32List? frameMargins;
}

/// Result of matching a decode against the manifest's wake-word targets.
class MatchResult {
  const MatchResult({
    required this.matched,
    required this.targetIndex,
    required this.editDistance,
    required this.matchedConfidence,
    required this.gateThreshold,
    this.targetGroupIndex = -1,
    this.endFrame = -1,
    this.nearConfidence = double.negativeInfinity,
    this.nearThreshold = double.negativeInfinity,
    this.nearEditDistance = -1,
  });

  static const miss = MatchResult(
    matched: false,
    targetIndex: -1,
    editDistance: 1 << 30,
    matchedConfidence: double.negativeInfinity,
    gateThreshold: double.negativeInfinity,
  );

  final bool matched;
  final int targetIndex;
  final int targetGroupIndex;
  final int editDistance;

  /// Raw frame index where the matched wake word ends, in the decode's own
  /// timeline. Note this is the end of the *matched region*, not of speech: in
  /// a one-shot phrase ("okay nabu turn off the lights") the trailing command
  /// keeps emitting phonemes, so the last non-blank frame is far later. -1 when
  /// unmatched or when the decode carried no alignment.
  final int endFrame;

  /// Mean raw-logit confidence over the matched window (drives the
  /// high-confidence bypass).
  final double matchedConfidence;
  final double gateThreshold;

  /// On a miss, the target alignment that came closest to its confidence
  /// gate: its mean confidence, the gate it fell short of and its edit
  /// distance. Lets near-miss diagnostics and the tester say how close a
  /// rejected wake word got. -infinity (and -1) when nothing aligned.
  final double nearConfidence;
  final double nearThreshold;
  final int nearEditDistance;

  /// What this verdict scored and had to clear: the match on a hit, the
  /// closest below-gate alignment on a miss.
  double get score => matched ? matchedConfidence : nearConfidence;
  double get threshold => matched ? gateThreshold : nearThreshold;
  int get scoredEditDistance => matched ? editDistance : nearEditDistance;
}

/// Greedy CTC decode + phoneme matching, ported from vsWakeWord's decoder
/// (greedyDecodeWithConfidence + anchored editDistance + margin/prefix gates).
class CtcDecoder {
  CtcDecoder(this.ctc, {this.confidenceScale = 1.0, this.runtime});

  final VswwCtcConfig ctc;
  final VswwRuntimeConfig? runtime;
  List<int> _editPrev = [];
  List<int> _editCurr = [];
  Int32List _frameIds = Int32List(0);
  Float32List _frameLogits = Float32List(0);
  Float32List _frameMargins = Float32List(0);

  /// Sensitivity multiplier resolved into a plain scale factor on confidence
  /// and margin gates (see [WakeWordModelRef.confidenceScale]). Scales the gate
  /// rather than the measured confidence so a match is judged against a moved
  /// bar and the logged confidence still means the same thing. Moves while the
  /// kiosk plays audio.
  double confidenceScale;

  /// Greedy decode of raw logits, shape [tOut, vocab] row-major.
  CtcDecode decode(Float32List logits, int tOut, int vocab) {
    if (_frameIds.length != tOut) {
      _frameIds = Int32List(tOut);
      _frameLogits = Float32List(tOut);
      _frameMargins = Float32List(tOut);
    }
    for (var t = 0; t < tOut; t++) {
      final off = t * vocab;
      var best = 0;
      var bestVal = logits[off];
      var secondVal = double.negativeInfinity;
      for (var v = 1; v < vocab; v++) {
        final x = logits[off + v];
        if (x > bestVal) {
          secondVal = bestVal;
          bestVal = x;
          best = v;
        } else if (x > secondVal) {
          secondVal = x;
        }
      }
      _frameIds[t] = best;
      _frameLogits[t] = bestVal;
      _frameMargins[t] = secondVal.isFinite ? (bestVal - secondVal) : 0.0;
    }

    final ids = <int>[];
    final conf = <double>[];
    final margins = <double>[];
    final endFrames = <int>[];
    var i = 0;
    while (i < tOut) {
      final tok = _frameIds[i];
      var j = i;
      var sum = 0.0;
      var maxMar = 0.0;
      while (j < tOut && _frameIds[j] == tok) {
        sum += _frameLogits[j];
        final m = _frameMargins[j];
        if (m > maxMar) maxMar = m;
        j++;
      }
      if (tok != ctc.blankId && tok != ctc.padId) {
        ids.add(tok);
        conf.add(sum / (j - i));
        margins.add(maxMar);
        endFrames.add(j - 1);
      }
      i = j;
    }
    return CtcDecode(
      ids,
      conf,
      endFrames,
      _frameIds,
      _frameLogits,
      margins,
      _frameMargins,
    );
  }

  /// Best accepted match of [decode] against all wake-word targets, or
  /// [MatchResult.miss].
  MatchResult match(CtcDecode decode) {
    final ids = decode.ids;
    final conf = decode.confidence;
    final margins = decode.peakMargin;
    final endFrames = decode.endFrames;
    final len = ids.length;
    MatchResult best = MatchResult.miss;
    var nearConf = double.negativeInfinity;
    var nearGate = double.negativeInfinity;
    var nearEd = -1;

    double meanSlice(List<double> xs, int start, int winLen) {
      if (winLen <= 0 || start + winLen > xs.length) {
        return double.negativeInfinity;
      }
      var s = 0.0;
      for (var k = start; k < start + winLen; k++) {
        s += xs[k];
      }
      return s / winLen;
    }

    void recordNear(double val, double bar, int ed) {
      if (bar > 0 &&
          val.isFinite &&
          (nearEd < 0 || val / bar > nearConf / nearGate)) {
        nearConf = val;
        nearGate = bar;
        nearEd = ed;
      }
    }

    int reqHits(int ti) => runtime?.requiredHitsFor(ti) ?? 1;

    void consider(int ti, int start, int winLen, int ed) {
      final gate = ctc.minConfidenceFor(ti) * confidenceScale;
      final mc = meanSlice(conf, start, winLen);
      if (mc < gate) {
        recordNear(mc, gate, ed);
        return;
      }

      final minMar = ctc.minMarginMeanFor(ti) * confidenceScale;
      if (minMar > 0.0) {
        final mm = margins.length >= start + winLen
            ? meanSlice(margins, start, winLen)
            : 0.0;
        if (mm < minMar) {
          recordNear(mm, minMar, ed);
          return;
        }
      }

      final prefGate = ctc.minPrefixConfidenceFor(ti) * confidenceScale;
      if (prefGate.isFinite) {
        final prefLen = math.min(ctc.prefixTokens, winLen);
        final pm = meanSlice(conf, start, prefLen);
        if (pm < prefGate) {
          recordNear(pm, prefGate, ed);
          return;
        }
      }

      // Prefer lower edit distance, then higher confidence, then fewer required hits.
      final better =
          !best.matched ||
          ed < best.editDistance ||
          (ed == best.editDistance &&
              (mc > best.matchedConfidence ||
                  (mc == best.matchedConfidence &&
                      reqHits(ti) < reqHits(best.targetIndex))));
      if (better) {
        final last = start + winLen - 1;
        best = MatchResult(
          matched: true,
          targetIndex: ti,
          targetGroupIndex: ctc.groupIdFor(ti),
          editDistance: ed,
          matchedConfidence: mc,
          gateThreshold: gate,
          endFrame: last < endFrames.length ? endFrames[last] : -1,
        );
      }
    }

    for (var ti = 0; ti < ctc.wakeWordTargets.length; ti++) {
      final target = ctc.wakeWordTargets[ti];
      final tlen = target.length;
      if (tlen == 0 || len < tlen) continue;
      final maxEd = ctc.maxEditFor(ti);
      final anchors = ctc.anchorsFor(ti);

      // 1) exact substring fast path (ed = 0)
      final exactStart = ctc.trailTolerance >= 0
          ? math.max(0, len - tlen - ctc.trailTolerance)
          : 0;
      for (var start = exactStart; start + tlen <= len; start++) {
        var exact = true;
        for (var k = 0; k < tlen; k++) {
          if (ids[start + k] != target[k]) {
            exact = false;
            break;
          }
        }
        if (exact && _trailOk(start, tlen, len)) {
          consider(ti, start, tlen, 0);
        }
      }

      // 2) fuzzy path (asymmetric window winLen = tlen .. tlen+maxEd)
      if (maxEd > 0) {
        for (var winLen = tlen; winLen <= tlen + maxEd; winLen++) {
          if (winLen > len) break;
          final startMax = len - winLen;
          final startMin = ctc.trailTolerance >= 0
              ? math.max(0, len - winLen - ctc.trailTolerance)
              : 0;
          for (var start = startMin; start <= startMax; start++) {
            final ed = anchors.isNotEmpty
                ? _edAnchored(ids, start, winLen, target, anchors)
                : _editDistance(ids, start, winLen, target, 0, tlen);
            if (ed <= maxEd) consider(ti, start, winLen, ed);
          }
        }
      }
    }
    if (best.matched || nearEd < 0) return best;
    return MatchResult(
      matched: false,
      targetIndex: -1,
      editDistance: 1 << 30,
      matchedConfidence: double.negativeInfinity,
      gateThreshold: double.negativeInfinity,
      nearConfidence: nearConf,
      nearThreshold: nearGate,
      nearEditDistance: nearEd,
    );
  }

  bool _trailOk(int start, int winLen, int len) {
    if (ctc.trailTolerance < 0) return true;
    return (len - (start + winLen)) <= ctc.trailTolerance;
  }

  /// Anchored edit distance matching benchmark_standard.py ed_anchored: every
  /// anchor index into [target] must appear literally in order inside the hay
  /// slice, and edit distances are summed over the sub-spans between anchors.
  int _edAnchored(
    List<int> hay,
    int hayStart,
    int hayLen,
    List<int> target,
    List<int> anchors,
  ) {
    final hayEnd = hayStart + hayLen;
    var cursor = hayStart;
    var prevT = 0;
    var total = 0;
    for (var k = 0; k < anchors.length; k++) {
      final ai = anchors[k];
      final want = target[ai];
      var found = -1;
      for (var p = cursor; p < hayEnd; p++) {
        if (hay[p] == want) {
          found = p;
          break;
        }
      }
      if (found < 0) return 1 << 29;
      total += _editDistance(
        hay,
        cursor,
        found - cursor,
        target,
        prevT,
        ai - prevT,
      );
      prevT = ai + 1;
      cursor = found + 1;
    }
    total += _editDistance(
      hay,
      cursor,
      hayEnd - cursor,
      target,
      prevT,
      target.length - prevT,
    );
    return total;
  }

  /// Modified Levenshtein where any edit involving the word-separator token
  /// costs 2. [hay] window is ids[hayStart .. hayStart+hayLen) and [target]
  /// slice is target[targetStart .. targetStart+targetLen).
  int _editDistance(
    List<int> hay,
    int hayStart,
    int hayLen,
    List<int> target,
    int targetStart,
    int targetLen,
  ) {
    final sep = ctc.wordSepId;
    int cost(int t) => t == sep ? 2 : 1;
    final m = targetLen;
    if (_editPrev.length < m + 1) {
      _editPrev = List<int>.filled(m + 1, 0);
      _editCurr = List<int>.filled(m + 1, 0);
    }
    var prev = _editPrev;
    var curr = _editCurr;
    prev[0] = 0;
    for (var j = 1; j <= m; j++) {
      prev[j] = prev[j - 1] + cost(target[targetStart + j - 1]);
    }
    for (var i = 1; i <= hayLen; i++) {
      final hi = hay[hayStart + i - 1];
      curr[0] = prev[0] + cost(hi);
      for (var j = 1; j <= m; j++) {
        final tj = target[targetStart + j - 1];
        int subCost;
        if (hi == tj) {
          subCost = 0;
        } else if (hi == sep || tj == sep) {
          subCost = 2;
        } else {
          subCost = 1;
        }
        final ins = curr[j - 1] + cost(tj);
        final del = prev[j] + cost(hi);
        final sub = prev[j - 1] + subCost;
        var best = ins;
        if (del < best) best = del;
        if (sub < best) best = sub;
        curr[j] = best;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[m];
  }
}
