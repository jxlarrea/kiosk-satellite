import 'dart:math' as math;

import 'ctc_decoder.dart';
import 'manifest.dart';

/// Cross-window streaming matcher, ported from `ctc-decoder.js`
/// (enableStreamMatch / streamUpdate / streamAnalyze).
///
/// Stitches per-frame argmax phonemes across successive inference windows —
/// sampled `lag` frames behind the window edge, where emissions have enough
/// right-context to stabilize — into a rolling buffer, then runs the same
/// edit-distance matcher over the collapsed sequence. Catches wake words that
/// straddle a single 1.3 s window (e.g. "okay … nabu" with a pause).
class StreamMatcher {
  StreamMatcher(this.manifest, this._decoder)
    : _frameMs = manifest.windowMs / manifest.tOut,
      _lag = _clamp(
        math.max(4, manifest.runtime.streamLagFrames),
        manifest.tOut - 2,
      ),
      _frameSamples = (manifest.feature.windowSamples / manifest.tOut).round() {
    _bufFrames = math.max(
      manifest.tOut,
      (manifest.runtime.streamBufferMs / _frameMs).round(),
    );
  }

  final VswwManifest manifest;
  final CtcDecoder _decoder;
  final double _frameMs;
  final int _lag;
  final int _frameSamples;
  late final int _bufFrames;

  final List<int> _ids = [];
  final List<double> _logits = [];
  final List<double> _margins = [];
  int _sampleAcc = 0;
  bool _bootstrapped = false;
  bool _dirtySinceAnalyze = false;
  int _matchStreak = 0;
  int _lastMatchSamplesBack = 0;

  /// How many samples before the current inference window's end the last
  /// matched wake word finished. The stitched buffer is sampled `lag` frames
  /// behind the window edge, so even its newest frame is already that far in
  /// the past. Anything earlier adds on top.
  int get lastMatchSamplesBack => _lastMatchSamplesBack;

  static int _clamp(int v, int hi) => v < 0 ? 0 : (v > hi ? hi : v);

  void reset() {
    _ids.clear();
    _logits.clear();
    _margins.clear();
    _sampleAcc = 0;
    _bootstrapped = false;
    _dirtySinceAnalyze = false;
    _matchStreak = 0;
    _lastMatchSamplesBack = 0;
  }

  /// Clear matched phoneme history after a confirmed detection so the same
  /// utterance cannot fire again once cooldown expires.
  void consumeMatch() {
    _ids.clear();
    _logits.clear();
    _margins.clear();
    _dirtySinceAnalyze = false;
    _matchStreak = 0;
  }

  /// Feed one inference window's greedy decode plus the number of new audio
  /// samples since the previous update. The decoder already found each frame's
  /// winning token, so repeating the full vocabulary scan here is unnecessary.
  void update(CtcDecode decode, int newSamples) {
    final frameIds = decode.frameIds;
    final frameLogits = decode.frameLogits;
    final frameMargins = decode.frameMargins;
    if (frameIds == null || frameLogits == null) {
      throw StateError('stream matching requires per-frame decode data');
    }
    final tOut = frameIds.length;
    final blank = manifest.ctc.blankId;
    final pad = manifest.ctc.padId;

    void push(int t) {
      final id = frameIds[t];
      _ids.add(id);
      _logits.add(frameLogits[t]);
      _margins.add(
        (frameMargins != null && t < frameMargins.length) ? frameMargins[t] : 0.0,
      );
      if (id != blank && id != pad) _dirtySinceAnalyze = true;
    }

    final edge = tOut - _lag; // frames before this are stable
    if (!_bootstrapped) {
      for (var t = 0; t < edge; t++) {
        push(t);
      }
      _bootstrapped = true;
    } else {
      _sampleAcc += newSamples;
      var newFrames = _sampleAcc ~/ _frameSamples;
      _sampleAcc -= newFrames * _frameSamples;
      if (newFrames > edge) newFrames = edge;
      for (var t = edge - newFrames; t < edge; t++) {
        if (t >= 0) push(t);
      }
    }

    // trim to buffer length from the front
    final overflow = _ids.length - _bufFrames;
    if (overflow > 0) {
      _ids.removeRange(0, overflow);
      _logits.removeRange(0, overflow);
      _margins.removeRange(0, overflow);
    }
  }

  /// Run the matcher over the current stitched buffer.
  MatchResult analyze() {
    // Only re-evaluate when at least one non-blank phoneme arrived since the
    // previous check. Otherwise trailing blank chunks would re-match the same
    // buffered tokens and synthesize multiple consecutive hits from one chunk.
    if (!_dirtySinceAnalyze) return MatchResult.miss;
    _dirtySinceAnalyze = false;

    // Collapse consecutive duplicates, drop blank/pad, average logits.
    final blank = manifest.ctc.blankId;
    final pad = manifest.ctc.padId;
    final ids = <int>[];
    final conf = <double>[];
    final margins = <double>[];
    final endFrames = <int>[];
    var i = 0;
    while (i < _ids.length) {
      final tok = _ids[i];
      var j = i;
      var sum = 0.0;
      var maxMar = 0.0;
      while (j < _ids.length && _ids[j] == tok) {
        sum += _logits[j];
        final m = _margins[j];
        if (m > maxMar) maxMar = m;
        j++;
      }
      if (tok != blank && tok != pad) {
        ids.add(tok);
        conf.add(sum / (j - i));
        margins.add(maxMar);
        endFrames.add(j - 1);
      }
      i = j;
    }

    final result = _decoder.match(
      CtcDecode(ids, conf, endFrames, null, null, margins),
    );
    if (result.matched) {
      // Translate the buffer-relative end frame into samples behind the
      // current window edge, the one timeline the caller can anchor to.
      final framesFromEnd = math.max(0, (_ids.length - 1) - result.endFrame);
      _lastMatchSamplesBack = (_lag + framesFromEnd) * _frameSamples;
      _matchStreak++;
      if (_matchStreak >= 4) {
        // one utterance shouldn't re-fire after cooldown
        _ids.clear();
        _logits.clear();
        _margins.clear();
        _matchStreak = 0;
      }
    } else {
      _matchStreak = 0;
    }
    return result;
  }
}
