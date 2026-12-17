/// Parsed `vs-wake-word-ctc-v1` manifest (the JSON that ships beside each
/// vsWakeWord `.onnx`). Mirrors the fields the vsWakeWord runtime reads.
library;

import 'dart:math' as math;

class VswwFeatureConfig {
  const VswwFeatureConfig({
    required this.sampleRate,
    required this.nFft,
    required this.nMels,
    required this.fMin,
    required this.fMax,
    required this.logFloor,
    required this.frameSamples,
    required this.hopSamples,
    required this.windowSamples,
    required this.frames,
  });

  final int sampleRate;
  final int nFft;
  final int nMels;
  final double fMin;
  final double fMax;
  final double logFloor;
  final int frameSamples;
  final int hopSamples;
  final int windowSamples;
  final int frames;

  factory VswwFeatureConfig.fromJson(Map<String, dynamic> j) {
    return VswwFeatureConfig(
      sampleRate: (j['sample_rate'] as num).toInt(),
      nFft: (j['n_fft'] as num).toInt(),
      nMels: (j['n_mels'] as num).toInt(),
      fMin: (j['f_min'] as num).toDouble(),
      fMax: (j['f_max'] as num).toDouble(),
      logFloor: (j['log_floor'] as num).toDouble(),
      frameSamples: (j['frame_samples'] as num).toInt(),
      hopSamples: (j['hop_samples'] as num).toInt(),
      windowSamples: (j['window_samples'] as num).toInt(),
      frames: (j['frames'] as num).toInt(),
    );
  }
}

class VswwCtcConfig {
  const VswwCtcConfig({
    required this.vocabSize,
    required this.blankId,
    required this.padId,
    required this.wordSepId,
    required this.wakeWordTargets,
    required this.maxEditDistance,
    required this.trailTolerance,
    required this.minMatchedConfidence,
    required this.targetMaxEditDistance,
    required this.targetMinMatchedConfidence,
    required this.inventory,
    required this.targetPhonemes,
    this.targetAnchors = const [],
    this.targetGroupIds = const [],
    this.minMarginMean = 0.0,
    this.targetMinMarginMean = const [],
    this.minPrefixConfidence = double.negativeInfinity,
    this.targetMinPrefixConfidence = const [],
    this.prefixTokens = 2,
  });

  final int vocabSize;
  final int blankId;
  final int padId;
  final int wordSepId;

  /// Phoneme label per vocab id, for rendering a decode as readable
  /// phonemes in the wake-word tester. Empty when the manifest omits it.
  final List<String> inventory;

  /// The wake-word targets as phoneme labels (one list per target), so the
  /// tester can show what the model is listening *for*.
  final List<List<String>> targetPhonemes;

  /// A decoded id sequence rendered to phoneme labels (blanks/pads dropped).
  String phonemesFor(List<int> ids) {
    if (inventory.isEmpty) return '';
    final out = <String>[];
    for (final id in ids) {
      if (id == blankId || id == padId) continue;
      if (id == wordSepId) {
        out.add('_');
      } else if (id >= 0 && id < inventory.length) {
        out.add(inventory[id]);
      }
    }
    return out.join(' ');
  }

  /// Each target is a sequence of phoneme ids.
  final List<List<int>> wakeWordTargets;

  final int maxEditDistance;

  /// -1 = disabled.
  final int trailTolerance;

  /// Global confidence gate in raw-logit units (-inf = disabled).
  final double minMatchedConfidence;

  /// Per-target overrides (empty = use global).
  final List<int> targetMaxEditDistance;
  final List<double> targetMinMatchedConfidence;

  /// Sorted target indices per wake-word target that must match literally
  /// in order during fuzzy edit-distance alignment.
  final List<List<int>> targetAnchors;

  /// Streak-grouping id per target so consecutive windows matching variants
  /// of the same phrase count toward one hit streak.
  final List<int> targetGroupIds;

  /// Minimum mean (top1 - top2) competitor margin across matched tokens.
  final double minMarginMean;
  final List<double?> targetMinMarginMean;

  /// Minimum mean raw logit across the leading [prefixTokens] matched tokens.
  final double minPrefixConfidence;
  final List<double?> targetMinPrefixConfidence;
  final int prefixTokens;

  int maxEditFor(int targetIndex) =>
      (targetIndex >= 0 && targetIndex < targetMaxEditDistance.length)
      ? targetMaxEditDistance[targetIndex]
      : maxEditDistance;

  double minConfidenceFor(int targetIndex) =>
      (targetIndex >= 0 && targetIndex < targetMinMatchedConfidence.length)
      ? targetMinMatchedConfidence[targetIndex]
      : minMatchedConfidence;

  List<int> anchorsFor(int targetIndex) =>
      (targetIndex >= 0 && targetIndex < targetAnchors.length)
      ? targetAnchors[targetIndex]
      : const [];

  int groupIdFor(int targetIndex) {
    if (targetIndex >= 0 && targetIndex < targetGroupIds.length) {
      return targetGroupIds[targetIndex];
    }
    if (targetIndex >= 0 && targetIndex < wakeWordTargets.length) {
      // Group variants that differ only by word-separator placement when
      // wake_word_target_groups was not explicitly constructed.
      final target = wakeWordTargets[targetIndex];
      for (var i = 0; i < targetIndex; i++) {
        if (_sameStripped(wakeWordTargets[i], target, wordSepId)) return i;
      }
    }
    return targetIndex;
  }

  double minMarginMeanFor(int targetIndex) {
    if (targetIndex >= 0 && targetIndex < targetMinMarginMean.length) {
      final v = targetMinMarginMean[targetIndex];
      if (v != null) return v;
    }
    return minMarginMean;
  }

  double minPrefixConfidenceFor(int targetIndex) {
    if (targetIndex >= 0 && targetIndex < targetMinPrefixConfidence.length) {
      final v = targetMinPrefixConfidence[targetIndex];
      if (v != null) return v;
    }
    return minPrefixConfidence;
  }

  static bool _sameStripped(List<int> a, List<int> b, int sep) {
    var ia = 0, ib = 0;
    while (true) {
      while (ia < a.length && a[ia] == sep) {
        ia++;
      }
      while (ib < b.length && b[ib] == sep) {
        ib++;
      }
      if (ia >= a.length && ib >= b.length) return true;
      if (ia >= a.length || ib >= b.length) return false;
      if (a[ia] != b[ib]) return false;
      ia++;
      ib++;
    }
  }

  static List<int> _parseTargetGroups(
    Object? rawGroups,
    List<List<int>> targets,
    int wordSepId,
  ) {
    final labelToId = <String, int>{};
    int idFor(String key) => labelToId.putIfAbsent(key, () => labelToId.length);
    if (rawGroups is List && rawGroups.length >= targets.length) {
      return [
        for (var i = 0; i < targets.length; i++)
          rawGroups[i] == null ? i : idFor('${rawGroups[i]}'),
      ];
    }
    final out = <int>[];
    for (var i = 0; i < targets.length; i++) {
      final stripped = targets[i].where((t) => t != wordSepId).join(',');
      out.add(idFor(stripped.isEmpty ? 'target:$i' : stripped));
    }
    return out;
  }

  factory VswwCtcConfig.fromJson(Map<String, dynamic> j) {
    final targets = ((j['wake_word_targets'] as List?) ?? const [])
        .map((t) => (t as List).map((e) => (e as num).toInt()).toList())
        .toList();
    final wordSepId = (j['word_sep_id'] as num?)?.toInt() ?? 2;
    final defaultMaxEd = (j['max_edit_distance'] as num?)?.toInt() ?? 1;
    final defaultMinConf =
        (j['min_matched_confidence'] as num?)?.toDouble() ??
        double.negativeInfinity;

    final rawAnchors = j['wake_word_target_anchors'];
    final anchors = <List<int>>[];
    if (rawAnchors is List) {
      for (var ti = 0; ti < targets.length; ti++) {
        final tlen = targets[ti].length;
        final item = ti < rawAnchors.length ? rawAnchors[ti] : null;
        if (item is List) {
          final parsed =
              item
                  .whereType<num>()
                  .map((e) => e.toInt())
                  .where((idx) => idx >= 0 && idx < tlen)
                  .toSet()
                  .toList()
                ..sort();
          anchors.add(parsed);
        } else {
          anchors.add(const []);
        }
      }
    }

    return VswwCtcConfig(
      vocabSize: (j['vocab_size'] as num).toInt(),
      blankId: (j['blank_id'] as num?)?.toInt() ?? 1,
      padId: (j['pad_id'] as num?)?.toInt() ?? 0,
      wordSepId: wordSepId,
      wakeWordTargets: targets,
      maxEditDistance: defaultMaxEd,
      trailTolerance: (j['wake_word_trail_tolerance'] as num?)?.toInt() ?? -1,
      minMatchedConfidence: defaultMinConf,
      targetMaxEditDistance:
          ((j['target_max_edit_distance'] as List?) ?? const [])
              .map((e) => e == null ? defaultMaxEd : math.max(0, (e as num).toInt()))
              .toList(),
      targetMinMatchedConfidence:
          ((j['target_min_matched_confidence'] as List?) ?? const [])
              .map((e) => e == null ? defaultMinConf : (e as num).toDouble())
              .toList(),
      inventory: ((j['inventory'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
      targetPhonemes: ((j['wake_word_target_phonemes'] as List?) ?? const [])
          .map((t) => (t as List).map((e) => '$e').toList())
          .toList(),
      targetAnchors: anchors,
      targetGroupIds: _parseTargetGroups(
        j['wake_word_target_groups'],
        targets,
        wordSepId,
      ),
      minMarginMean: (j['min_margin_mean'] as num?)?.toDouble() ?? 0.0,
      targetMinMarginMean:
          ((j['target_min_margin_mean'] as List?) ?? const [])
              .map((e) => (e as num?)?.toDouble())
              .toList(),
      minPrefixConfidence:
          (j['min_prefix_confidence'] as num?)?.toDouble() ??
          double.negativeInfinity,
      targetMinPrefixConfidence:
          ((j['target_min_prefix_confidence'] as List?) ?? const [])
              .map((e) => (e as num?)?.toDouble())
              .toList(),
      prefixTokens: math.max(1, (j['prefix_tokens'] as num?)?.toInt() ?? 2),
    );
  }
}

class VswwRuntimeConfig {
  const VswwRuntimeConfig({
    required this.requiredHits,
    required this.cooldownMs,
    required this.highConfidenceBypass,
    required this.highConfidenceBypassMinHits,
    required this.streamMatch,
    required this.streamBufferMs,
    required this.streamLagFrames,
    this.targetRequiredHits = const [],
  });

  final int requiredHits;
  final int cooldownMs;

  /// Raw-logit threshold, or null when disabled.
  final double? highConfidenceBypass;
  final int highConfidenceBypassMinHits;
  final bool streamMatch;
  final int streamBufferMs;
  final int streamLagFrames;
  final List<int?> targetRequiredHits;

  int requiredHitsFor(int targetIndex) {
    if (targetIndex >= 0 && targetIndex < targetRequiredHits.length) {
      final v = targetRequiredHits[targetIndex];
      if (v != null && v > 0) return v;
    }
    return math.max(1, requiredHits);
  }

  int bypassMinHitsFor(int targetIndex, int resolvedRequiredHits) {
    final baseMin = math.max(1, highConfidenceBypassMinHits);
    if (targetIndex >= 0 && targetIndex < targetRequiredHits.length) {
      final v = targetRequiredHits[targetIndex];
      if (v != null && v > requiredHits) {
        return math.max(baseMin, resolvedRequiredHits);
      }
    }
    return baseMin;
  }

  factory VswwRuntimeConfig.fromJson(Map<String, dynamic> j) {
    return VswwRuntimeConfig(
      requiredHits: math.max(1, (j['required_hits'] as num?)?.toInt() ?? 1),
      cooldownMs: (j['cooldown_ms'] as num?)?.toInt() ?? 2000,
      highConfidenceBypass: (j['high_confidence_bypass'] as num?)?.toDouble(),
      highConfidenceBypassMinHits:
          math.max(1, (j['high_confidence_bypass_min_hits'] as num?)?.toInt() ?? 1),
      streamMatch: (j['stream_match'] as bool?) ?? true,
      streamBufferMs: (j['stream_buffer_ms'] as num?)?.toInt() ?? 2500,
      streamLagFrames: (j['stream_lag_frames'] as num?)?.toInt() ?? 20,
      targetRequiredHits: ((j['target_required_hits'] as List?) ?? const [])
          .map((e) {
            final v = (e as num?)?.toInt();
            return (v != null && v > 0) ? v : null;
          })
          .toList(),
    );
  }
}

/// A full parsed CTC manifest.
class VswwManifest {
  const VswwManifest({
    required this.name,
    required this.format,
    required this.recommendedThreshold,
    required this.inputShape,
    required this.outputShape,
    required this.feature,
    required this.ctc,
    required this.runtime,
    required this.windowMs,
  });

  final String name;
  final String format;
  final double recommendedThreshold;
  final List<int> inputShape; // [1, frames, mels]
  final List<int> outputShape; // [1, T_out, vocab]
  final VswwFeatureConfig feature;
  final VswwCtcConfig ctc;
  final VswwRuntimeConfig runtime;
  final double windowMs;

  bool get isCtc => format == 'vs-wake-word-ctc-v1';
  int get tOut => outputShape[1];

  factory VswwManifest.fromJson(Map<String, dynamic> j) {
    final feature = VswwFeatureConfig.fromJson(
      (j['feature_config'] as Map).cast<String, dynamic>(),
    );
    return VswwManifest(
      name: j['name'] as String,
      format: j['format'] as String,
      recommendedThreshold:
          (j['recommended_threshold'] as num?)?.toDouble() ?? 0.5,
      inputShape: ((j['input'] as Map)['shape'] as List)
          .map((e) => (e as num).toInt())
          .toList(),
      outputShape: ((j['output'] as Map)['shape'] as List)
          .map((e) => (e as num).toInt())
          .toList(),
      feature: feature,
      ctc: VswwCtcConfig.fromJson((j['ctc'] as Map).cast<String, dynamic>()),
      runtime: VswwRuntimeConfig.fromJson(
        ((j['runtime'] as Map?) ?? const {}).cast<String, dynamic>(),
      ),
      // window_ms drives the stream frame timing; default from window/sr.
      windowMs:
          ((j['feature_config'] as Map)['window_ms'] as num?)?.toDouble() ??
          (feature.windowSamples * 1000 / feature.sampleRate),
    );
  }
}
