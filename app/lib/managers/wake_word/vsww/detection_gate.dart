import 'dart:math' as math;

import 'manifest.dart';

/// Counter-mode detection gate. Consumes one per-chunk verdict
/// (matched/confidence/target/group) and decides whether a wake word fired,
/// applying consecutive-hit counting, per-target hit overrides, high-confidence
/// bypass and cooldown.
///
/// Feed one result per 80 ms audio chunk in order.
class DetectionGate {
  DetectionGate(this.runtime, {this.confidenceScale = 1.0});

  /// Sensitivity multiplier from the integration, applied to the
  /// high-confidence bypass for the same reason the CTC gates get it: the
  /// bypass is a confidence threshold, so leaving it fixed would neutralize the
  /// setting at the top end (see CtcDecoder.confidenceScale).
  double confidenceScale;

  final VswwRuntimeConfig runtime;

  int _hits = 0;
  int _bypassHits = 0;
  int _lastGroupIndex = -1;
  int _streakReqHits = 0;
  int _streakBypassMinHits = 0;
  int _lastTriggerAtMs = -1 << 30;

  void reset() {
    _hits = 0;
    _bypassHits = 0;
    _lastGroupIndex = -1;
    _streakReqHits = 0;
    _streakBypassMinHits = 0;
  }

  /// Update with a chunk verdict. Returns true on a fresh detection.
  ///  - [matched]: per-window OR stream match this chunk.
  ///  - [matchedConfidence]: mean raw logit over the matched window.
  ///  - [targetIndex]: which wake-word target matched.
  ///  - [targetGroupIndex]: target group id for streak continuity (-1 falls back to [targetIndex]).
  ///  - [nowMs]: monotonic clock in ms (for cooldown).
  bool update({
    required bool matched,
    required double matchedConfidence,
    required int targetIndex,
    int targetGroupIndex = -1,
    required int nowMs,
  }) {
    if (!matched) {
      reset();
      return false;
    }

    final group = targetGroupIndex >= 0 ? targetGroupIndex : targetIndex;
    final baseReqHits = runtime.requiredHitsFor(targetIndex);
    final baseBypassMinHits = runtime.bypassMinHitsFor(
      targetIndex,
      baseReqHits,
    );
    final sameGroup = _lastGroupIndex >= 0 && group == _lastGroupIndex;
    if (!sameGroup) {
      _hits = 0;
      _bypassHits = 0;
      _streakReqHits = 0;
      _streakBypassMinHits = 0;
    }
    final reqHits = (sameGroup && _streakReqHits > 0)
        ? math.max(baseReqHits, _streakReqHits)
        : baseReqHits;
    final bypassMinHits = (sameGroup && _streakBypassMinHits > 0)
        ? math.max(baseBypassMinHits, _streakBypassMinHits)
        : baseBypassMinHits;

    _lastGroupIndex = group;
    _streakReqHits = reqHits;
    _streakBypassMinHits = bypassMinHits;
    _hits++;

    final base = runtime.highConfidenceBypass;
    final bypass = base == null ? null : base * confidenceScale;
    if (bypass != null && matchedConfidence >= bypass) {
      _bypassHits++;
    } else {
      _bypassHits = 0;
    }

    final trigger =
        (bypass != null && _bypassHits >= bypassMinHits) || (_hits >= reqHits);
    if (!trigger) return false;

    reset();
    if ((nowMs - _lastTriggerAtMs) < runtime.cooldownMs) return false;
    _lastTriggerAtMs = nowMs;
    return true;
  }
}
