import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';

import 'ctc_decoder.dart';
import 'detection_gate.dart';
import 'log_mel.dart';
import 'manifest.dart';
import 'ort_init.dart';
import 'ort_tensor_io.dart';
import 'ort_float_runner.dart';
import 'stream_matcher.dart';
import 'window_level.dart';
import '../oww/oww_session_loader.dart';
import '../wake_msg.dart';
import '../near_miss.dart';
import '../pcm16.dart';
import '../chunk_telemetry.dart';

/// Entry point of the vsWakeWord compute isolate. Pure Dart + FFI (no platform
/// channels): the main isolate owns the mic and forwards raw PCM here as bare
/// Uint8List messages; control messages are Maps.
void vswwIsolateEntry(SendPort mainPort) {
  final worker = _IsolateWorker(mainPort);
  final port = ReceivePort();
  mainPort.send(port.sendPort); // hand our port back to main
  port.listen((msg) {
    if (msg is Uint8List) {
      worker.onAudio(msg);
    } else if (msg is Map) {
      switch (msg['type']) {
        case WakeMsg.init:
          worker.init(msg);
        case WakeMsg.pause:
          worker.pauseDetection();
        case WakeMsg.resume:
          worker.resumeDetection(msg['absSample'] as int?);
        case WakeMsg.armStop:
          worker.armStop(msg['active'] == true);
        case WakeMsg.setPlayback:
          worker.setPlayback(msg['active'] == true);
        case WakeMsg.setTelemetry:
          worker.setTelemetry(
            msg['enabled'] == true,
            tester: msg['tester'] == true,
          );
        case WakeMsg.setNearMisses:
          worker.setNearMisses(msg['enabled'] == true);
        case WakeMsg.stop:
          worker.stop();
          port.close();
      }
    }
  });
}

class _Kw {
  _Kw(
    this.id,
    this.wakeWord,
    this.manifest,
    this.session,
    this.inputName,
    this.decoder,
    this.stream,
    this.gate, {
    this.isStop = false,
    this.playbackScale,
  }) : scale = gate.confidenceScale;
  final String id;
  final String wakeWord;
  final nearMiss = NearMissTracker();

  /// Stop classifier rather than a wake word: armed only during interruptible
  /// states, and firing interrupts playback instead of starting a turn.
  final bool isStop;
  final VswwManifest manifest;
  final OrtSession session;
  final String inputName;
  final CtcDecoder decoder;
  final StreamMatcher stream;
  final DetectionGate gate;

  /// The confidence gate scale, and the one the decoder and the gate take
  /// while the kiosk plays audio (null keeps it).
  final double scale;
  final double? playbackScale;

  OrtFloatRunner? runner;

  /// When the silence veto last logged for this word.
  int vetoLoggedMs = -(1 << 30);

  /// Set when the first-inference output check fails: the session is released
  /// and the model never scored again (removing mid-iteration would break the
  /// scoring loop).
  bool dead = false;
}

class _IsolateWorker {
  _IsolateWorker(this._main);
  final SendPort _main;
  late final _chunkTelemetry = ChunkTelemetry(_main);

  static const _chunkSamples = 1280;

  /// A wake word match is dropped when both the whole window and its
  /// loudest [_vetoSpanMs] read below this RMS (about -54 dBFS), and a stop
  /// word match when the whole window does: speech that quiet is far from
  /// the microphone.
  static const _rmsVeto = 0.002;
  static const _vetoSpanMs = 500;

  /// How often the veto logs one word's decisions, so a word that matches
  /// on several windows in a row logs once.
  static const _vetoLogEveryMs = 2000;

  final List<_Kw> _kws = [];
  LogMelExtractor? _extractor;
  VswwFeatureConfig? _feature;
  Float32List? _ring;

  // One input tensor and one run-options handle for the whole session: every
  // model scores the same feature window, so writing it once per chunk into a
  // persistent native buffer replaces a per-model create/copy/release cycle.
  ReusableInputTensor? _input;
  OrtRunOptions? _runOptions;
  int _head = 0;
  int _filled = 0;
  int _samplesSinceInfer = 0;
  int _epochMs = 0;

  /// Total samples that have entered the ring, in the *mic's* timeline: the
  /// main isolate keeps the same count and re-syncs us on resume (it goes on
  /// counting while detection is paused and we are not being fed). Shared
  /// origin is what lets a detection name an absolute sample the main isolate
  /// can find again in its pre-roll ring.
  int _absSamples = 0;
  final _pending = BytesBuilder(copy: false);
  final _chunk = Float32List(_chunkSamples);
  bool _stopped = false;

  /// A wake word fired and we are waiting to be re-armed: wake models go quiet,
  /// but the stop classifier does not, since the turn it started is exactly
  /// when the user might say "stop".
  bool _detected = false;
  bool _stopArmed = false;
  bool _playback = false;

  // Energy gate: the card's "skip inference while the room is quiet" policy,
  // handed to us as plain numbers. Inference is the entire cost here (log-mel
  // + ONNX); the ring write is a memcpy. So we gate only _infer() and keep the
  // ring filling, which means the sample clock never skips, the pre-roll stays
  // continuous, and waking needs no replay buffer: the last 1.3s of audio is
  // already in the window.
  bool _energyEnabled = false;
  double _wakeRms = 0;
  int _sleepAfterChunks = 0;
  bool _sleeping = false;
  int _silentChunks = 0;

  void _log(String level, String message) =>
      _main.send({'type': WakeMsg.log, 'level': level, 'message': message});

  static bool _sameFeature(VswwFeatureConfig a, VswwFeatureConfig b) =>
      a.windowSamples == b.windowSamples &&
      a.frames == b.frames &&
      a.nMels == b.nMels &&
      a.hopSamples == b.hopSamples &&
      a.sampleRate == b.sampleRate;

  void init(Map msg) {
    try {
      ensureOrtInit();
      final gate = msg['energyGate'];
      if (gate is Map && gate['enabled'] == true) {
        _energyEnabled = true;
        _wakeRms = (gate['wakeRms'] as num).toDouble();
        _sleepAfterChunks = (gate['sleepAfterChunks'] as num).toInt();
      }
      _nearMisses = msg['nearMisses'] == true;
      final loader = OwwSessionLoader(
        onFallback: (error) =>
            _log('info', 'XNNPACK session unavailable, using CPU: $error'),
      );
      for (final md in (msg['models'] as List)) {
        final manifest = VswwManifest.fromJson(
          jsonDecode(md['manifestJson'] as String) as Map<String, dynamic>,
        );
        // One log-mel extractor feeds every model, so they must agree on the
        // feature shape. Rejecting a mismatch beats silently scoring a model
        // against features it was never trained on.
        if (_feature != null && !_sameFeature(_feature!, manifest.feature)) {
          _log(
            'warn',
            'skipped "${md['id']}": feature config differs from the loaded models',
          );
          continue;
        }
        final rawOnnx = md['onnx'];
        final onnxBytes = switch (rawOnnx) {
          TransferableTypedData t => t.materialize().asUint8List(),
          Uint8List b => b,
          _ => throw ArgumentError('Invalid ONNX buffer: ${rawOnnx.runtimeType}'),
        };
        final session = loader.load(onnxBytes);
        // Sensitivity setting resolved to a multiplier.
        final scale = (md['confidenceScale'] as num?)?.toDouble() ?? 1.0;
        final decoder = CtcDecoder(
          manifest.ctc,
          confidenceScale: scale,
          runtime: manifest.runtime,
        );
        final isStop = md['stop'] == true;
        _kws.add(
          _Kw(
            md['id'] as String,
            md['wakeWord'] as String,
            manifest,
            session,
            session.inputNames.first,
            decoder,
            StreamMatcher(manifest, decoder),
            DetectionGate(manifest.runtime, confidenceScale: scale),
            isStop: isStop,
            playbackScale: (md['playbackConfidenceScale'] as num?)?.toDouble(),
          ),
        );
        _feature ??= manifest.feature;
        _log(
          'info',
          'loaded "${md['id']}"${isStop ? ' (stop classifier)' : ''}'
              '${scale == 1.0 ? '' : ', conf gate scale x${scale.toStringAsFixed(2)}'}',
        );
      }
      if (_kws.isEmpty) {
        _main.send({'type': WakeMsg.error, 'message': 'no models loaded'});
        return;
      }
      final f = _feature!;
      _extractor = LogMelExtractor(f);
      _ring = _extractor!.ringBuffer;
      _input = ReusableInputTensor.create([1, f.frames, f.nMels]);
      _runOptions = OrtRunOptions();
      _log(
        'info',
        _energyEnabled
            ? 'energy gate on (wake rms $_wakeRms, sleep after $_sleepAfterChunks quiet chunks)'
            : 'energy gate off',
      );
      setPlayback(msg['playback'] == true);
      _main.send({'type': WakeMsg.ready});
    } catch (e) {
      _main.send({'type': WakeMsg.error, 'message': '$e'});
    }
  }

  void onAudio(Uint8List bytes) {
    if (_stopped) return;
    if (_detected && !_stopArmed) return; // nothing left to score
    _pending.add(bytes);
    final buf = _pending.takeBytes();
    const chunkBytes = _chunkSamples * 2;
    var offset = 0;
    while (buf.length - offset >= chunkBytes) {
      _chunkTelemetry.begin(_telemetry);
      try {
        final samples = pcm16Samples(buf, offset, offset + chunkBytes);
        for (var i = 0; i < _chunkSamples; i++) {
          _chunk[i] = samples[i] / 32768.0;
        }
        offset += chunkBytes;
        _ingest(_chunk);
      } finally {
        _chunkTelemetry.end();
      }
      if (_detected && !_stopArmed) break;
    }
    _pending.clear();
    if (offset < buf.length) {
      _pending.add(Uint8List.sublistView(buf, offset));
    }
  }

  void _ingest(Float32List chunk) {
    final ring = _ring;
    if (ring == null) return;
    final n = ring.length;
    // Bulk copy in at most two runs instead of a per-sample modulo walk.
    var src = 0;
    var remaining = chunk.length;
    while (remaining > 0) {
      final len = math.min(remaining, n - _head);
      ring.setRange(_head, _head + len, chunk, src);
      _head = (_head + len) % n;
      src += len;
      remaining -= len;
    }
    if (_filled < n) _filled = math.min(n, _filled + chunk.length);
    _samplesSinceInfer += chunk.length;
    _absSamples += chunk.length;
    _epochMs += 80;
    // The ring is always fed; only the expensive part is gated.
    if (_filled >= n && _shouldInfer(chunk)) {
      _infer(); // synchronous — we are already off the UI
    }
  }

  /// The card's energy gate: is this chunk worth running inference on?
  ///
  /// Mirrors the browser engine's gate (sleep after N consecutive chunks below
  /// the wake RMS, resume on the first chunk at or above it), minus its replay
  /// buffer, which exists because its inference owns the audio window. Ours is
  /// external and never stopped filling, so on wake the window already holds
  /// the last 1.3 s including whatever just got loud.
  bool _shouldInfer(Float32List chunk) {
    if (!_energyEnabled) return true;
    final rms = _rms(chunk);
    if (_sleeping) {
      if (rms < _wakeRms) return false;
      _sleeping = false;
      _silentChunks = 0;
      _log('info', 'energy gate: awake (rms ${rms.toStringAsFixed(4)})');
      return true;
    }
    if (rms >= _wakeRms) {
      _silentChunks = 0;
      return true;
    }
    _silentChunks++;
    if (_silentChunks < _sleepAfterChunks) return true;
    _sleeping = true;
    // Drop detector state with the audio we are about to stop scoring, so a
    // pre-silence fragment cannot pair up with post-silence speech.
    for (final k in _kws) {
      k.stream.reset();
      k.gate.reset();
    }
    _log('info', 'energy gate: asleep (rms ${rms.toStringAsFixed(4)})');
    return false;
  }

  static double _rms(Float32List samples) {
    var sum = 0.0;
    for (var i = 0; i < samples.length; i++) {
      sum += samples[i] * samples[i];
    }
    return math.sqrt(sum / samples.length);
  }

  /// Telemetry emission (tester or mic level meter watching).
  bool _telemetry = false;

  /// A tester is watching: report hits in telemetry but never fire them,
  /// and run the stop classifier unarmed so its scores show. The mic level
  /// meter keeps this OFF — it only reads rms, and suppressing detections
  /// for it made the device deaf while the settings page was open.
  bool _tester = false;
  bool _nearMisses = false;

  void setTelemetry(bool enabled, {bool tester = false}) {
    _telemetry = enabled;
    _tester = enabled && tester;
  }

  void setNearMisses(bool enabled) {
    if (_nearMisses == enabled) return;
    _nearMisses = enabled;
    for (final k in _kws) {
      k.nearMiss.reset();
    }
  }

  void _infer() {
    final ring = _ring, extractor = _extractor;
    if (ring == null || extractor == null) return;
    final newSamples = _samplesSinceInfer;
    _samplesSinceInfer = 0;
    final nowMs = _epochMs;

    // The window RMS only matters for a match (the silence veto) or a
    // watching tester, so it is computed on first use instead of walking the
    // whole 1.3 s window on every chunk. The ring is full, so its oldest
    // sample (the window's first) is at _head.
    double? windowRms;
    double rms() => windowRms ??= math.sqrt(
      extractor.sumSquares(ring, _head) / ring.length,
    );

    final features = extractor.extractRing(ring, _head, newSamples: newSamples);
    _input!.write(features);

    for (final k in _kws) {
      if (k.dead) continue;
      // Wake models go quiet once one has fired (until re-armed); the stop
      // classifier only runs while the card says playback is interruptible,
      // or while a tester is watching it (telemetry, no real detection).
      if (k.isStop ? (!_stopArmed && !_tester) : _detected) continue;
      final tOut = k.manifest.tOut;
      final vocab = k.manifest.ctc.vocabSize;
      final sw = _telemetry ? (Stopwatch()..start()) : null;
      final logits = _run(k);
      sw?.stop();
      if (logits == null) continue;

      final decode = k.decoder.decode(logits, tOut, vocab);
      final perWindow = k.decoder.match(decode);
      if (k.manifest.runtime.streamMatch) {
        k.stream.update(decode, newSamples);
      }
      final streamRes = k.manifest.runtime.streamMatch
          ? k.stream.analyze()
          : MatchResult.miss;

      MatchResult combined = MatchResult.miss;
      if (perWindow.matched && streamRes.matched) {
        combined = perWindow.matchedConfidence >= streamRes.matchedConfidence
            ? perWindow
            : streamRes;
      } else if (perWindow.matched) {
        combined = perWindow;
      } else if (streamRes.matched) {
        combined = streamRes;
      }

      final matched = combined.matched && _passesVeto(k, rms(), nowMs);
      final fired = k.gate.update(
        matched: matched,
        matchedConfidence: combined.matchedConfidence,
        targetIndex: combined.targetIndex,
        targetGroupIndex: combined.targetGroupIndex,
        nowMs: nowMs,
      );
      // What to report: the match on a hit, otherwise the window's closest
      // below-gate alignment. Not the stream's: it reuses its last verdict
      // until new phonemes arrive, so its near score would outlive the word.
      final scored = combined.matched ? combined : perWindow;
      // The stop word too: it only scores while armed, so its near misses
      // are the "stop" a response talked over.
      if (_nearMisses) {
        final miss = k.nearMiss.update(
          score: scored.score,
          threshold: scored.threshold.isFinite
              ? scored.threshold
              : k.manifest.ctc.minMatchedConfidence,
          fired: fired,
          detail: () => {
            'decoded': k.manifest.ctc.phonemesFor(decode.ids),
            'editDistance': scored.scoredEditDistance < (1 << 20)
                ? scored.scoredEditDistance
                : -1,
          },
        );
        if (miss != null) {
          _main.send({
            'type': WakeMsg.nearMiss,
            'id': k.id,
            'wakeWord': k.wakeWord,
            if (k.isStop) 'stop': true,
            ...miss,
          });
        }
      }
      if (_telemetry) {
        // A CTC model has no continuous probability; the meaningful signal
        // is the matched confidence when the decoder aligns a target (a hit
        // or a below-gate near miss), plus what phonemes it actually
        // decoded — the whole point of the tester for vsWakeWord: seeing
        // that it heard [ax l eh k s ax] and how far that is from the
        // target. Blank frames dropped; only rendered when speech is
        // present, so the log is signal not silence.
        final conf = scored.score;
        final decoded = k.manifest.ctc.phonemesFor(decode.ids);
        _chunkTelemetry.add({
          'type': WakeMsg.telemetry,
          'id': k.id,
          'wakeWord': k.wakeWord,
          't': nowMs,
          'score': conf.isFinite ? conf : 0.0,
          'threshold': scored.threshold.isFinite
              ? scored.threshold
              : (k.manifest.ctc.minMatchedConfidence.isFinite
                    ? k.manifest.ctc.minMatchedConfidence
                    : 0.0),
          'fired': fired,
          'nearMiss': conf.isFinite && !fired,
          'editDistance': scored.scoredEditDistance < (1 << 20)
              ? scored.scoredEditDistance
              : -1,
          'matchedConfidence': conf.isFinite ? conf : null,
          'decoded': decoded,
          'rms': rms(),
          'latencyUs': sw?.elapsedMicroseconds ?? 0,
        });
      }
      // Tester open: the hit is in telemetry above, but must not fire a
      // real detection (that would start a voice interaction). Keep
      // scoring — do not latch _detected. Tester only: the mic level
      // meter's telemetry must never eat a real wake word.
      if (fired && _tester) continue;
      if (fired) {
        k.stream.consumeMatch();
        if (k.isStop) {
          _log(
            'info',
            'stop word detected (conf ${combined.matchedConfidence.toStringAsFixed(2)}, ed ${combined.editDistance})',
          );
          // Report and keep listening. We do NOT disarm ourselves: the card
          // owns the stop state and disarms us as part of tearing the
          // interruptible state down. Deciding here would fork that state.
          // The gate's cooldown, not a self-disarm, is what stops the same
          // word firing twice before the card's command lands.
          final conf = combined.matchedConfidence;
          _main.send({
            'type': WakeMsg.detection,
            'id': k.id,
            'wakeWord': k.wakeWord,
            'stop': true,
            // For the diagnostics log, as with a wake word.
            'score': conf.isFinite ? conf : 0.0,
            'threshold': combined.gateThreshold.isFinite
                ? combined.gateThreshold
                : 0.0,
            'editDistance': combined.editDistance < (1 << 20)
                ? combined.editDistance
                : -1,
            'decoded': k.manifest.ctc.phonemesFor(decode.ids),
          });
          return;
        }
        final wakeEnd = _wakeEndSample(
          k,
          combined,
          identical(combined, perWindow),
        );
        _log(
          'info',
          'detected "${k.id}" (conf ${combined.matchedConfidence.toStringAsFixed(2)}, ed ${combined.editDistance}, wake ended ${_absSamples - wakeEnd} samples back)',
        );
        _detected = true;
        final conf = combined.matchedConfidence;
        _main.send({
          'type': WakeMsg.detection,
          'id': k.id,
          'wakeWord': k.wakeWord,
          'wakeEndSample': wakeEnd,
          // For the diagnostics log: what the match scored against what it
          // had to clear, and what the model actually heard.
          'score': conf.isFinite ? conf : 0.0,
          'threshold': combined.gateThreshold.isFinite
              ? combined.gateThreshold
              : 0.0,
          'editDistance': combined.editDistance < (1 << 20)
              ? combined.editDistance
              : -1,
          'decoded': k.manifest.ctc.phonemesFor(decode.ids),
        });
        return;
      }
    }
  }

  /// Whether a match in a window of RMS [windowRms] is loud enough to keep.
  ///
  /// The whole window used to be the only measure, which on a quiet
  /// microphone dropped a wake word said in a normal voice a few meters
  /// away: the word fills about half the window and the quiet around it
  /// pulls the RMS down. The loudest stretch of the window is measured too
  /// and either one at the veto keeps the match, so every match the window
  /// alone kept is still kept. A match the window alone would have dropped
  /// is logged with both levels, kept or not.
  ///
  /// The stop word keeps the whole window as its only measure. It matches
  /// much more loosely than a wake word and listens while the kiosk talks,
  /// so a quiet stretch of the answer left over by echo cancellation must
  /// not be enough to end it.
  bool _passesVeto(_Kw k, double windowRms, int nowMs) {
    if (windowRms >= _rmsVeto) return true;
    if (k.isStop) return false;
    final feature = _feature!;
    final loudest = loudestRms(
      _ring!,
      _head,
      feature.sampleRate * _vetoSpanMs ~/ 1000,
      step: feature.hopSamples,
    );
    final kept = loudest >= _rmsVeto;
    if (nowMs - k.vetoLoggedMs >= _vetoLogEveryMs) {
      k.vetoLoggedMs = nowMs;
      _log(
        'info',
        'silence veto: ${kept ? 'kept' : 'dropped'} a "${k.id}" match '
            '(loudest $_vetoSpanMs ms ${_dbfs(loudest)}, '
            'window ${_dbfs(windowRms)}, veto ${_dbfs(_rmsVeto)})',
      );
    }
    return kept;
  }

  static String _dbfs(double rms) => rms > 0
      ? '${(20 * math.log(rms) / math.ln10).toStringAsFixed(1)} dBFS'
      : '-inf dBFS';

  /// Absolute sample index where the matched wake word ended.
  ///
  /// This is what makes a one-shot phrase work: the caller can start the audio
  /// stream exactly after "okay nabu" and keep every sample of "turn off the
  /// lights", without replaying the wake word into STT. Detection fires up to a
  /// window late, so the end has to be recovered from the match alignment
  /// rather than assumed to be now.
  int _wakeEndSample(_Kw k, MatchResult m, bool fromWindow) {
    final windowSamples = _feature!.windowSamples;
    final tOut = k.manifest.tOut;
    final frameSamples = windowSamples ~/ tOut;
    int samplesBack;
    if (fromWindow && m.endFrame >= 0) {
      // Window frame `endFrame` ends this many samples before the window edge.
      samplesBack = windowSamples - (m.endFrame + 1) * frameSamples;
    } else if (!fromWindow) {
      samplesBack = k.stream.lastMatchSamplesBack;
    } else {
      samplesBack = 0; // no alignment: treat the wake as ending now
    }
    if (samplesBack < 0) samplesBack = 0;
    if (samplesBack > windowSamples) samplesBack = windowSamples;
    final end = _absSamples - samplesBack;
    return end < 0 ? 0 : end;
  }

  Float32List? _run(_Kw k) {
    try {
      k.runner ??= OrtFloatRunner(
        k.session,
        _runOptions!,
        _input!,
        expectedElements: k.manifest.tOut * k.manifest.ctc.vocabSize,
      );
      return k.runner!.run();
    } catch (e) {
      // A shape/type mismatch is permanent. Drop this model instead of
      // retrying it and logging on every chunk.
      if (e is StateError) {
        k.dead = true;
        k.runner?.release();
        k.session.release();
      }
      _log('warn', 'inference error for "${k.id}": $e');
      return null;
    }
  }

  /// Main paused detection with no wake word heard (an intercom call):
  /// the wake words stop being scored, as after a detection, and an armed
  /// stop word is all that still runs until [resumeDetection].
  void pauseDetection() {
    if (_stopped) return;
    _detected = true;
  }

  /// Re-arm after a voice turn. Keeps the loaded ONNX sessions (resuming must
  /// be instant — reloading them per wake would be pure waste) but clears the
  /// audio window and all detector state so speech from the turn we just
  /// handled can't fire a stale detection.
  void resumeDetection([int? absSample]) {
    if (_stopped) return;
    _detected = false;
    for (final k in _kws) {
      k.nearMiss.reset();
    }
    _samplesSinceInfer = 0;
    // Main kept counting through the turn while we were not being fed; adopt
    // its count or every later detection names a sample it has long evicted.
    if (absSample != null) _absSamples = absSample;
    // The ring is shared with the stop classifier, so only blank it when the
    // stop word is not listening; wiping it mid-playback would leave stop deaf
    // for a whole window while it refills. Resetting the wake detectors below
    // is what actually prevents a stale re-fire.
    if (!_stopArmed) {
      _head = 0;
      _filled = 0;
      _pending.clear();
    }
    for (final k in _kws) {
      if (k.isStop) continue; // armed independently; not ours to reset
      k.stream.reset();
      k.gate.reset();
    }
    _log('info', 're-armed');
  }

  /// Arm/disarm the stop classifier. Clears its detector state on the way in so
  /// speech from before the interruptible state started cannot fire it.
  void armStop(bool active) {
    if (_stopped || _stopArmed == active) return;
    _stopArmed = active;
    for (final k in _kws) {
      if (!k.isStop) continue;
      k.stream.reset();
      k.gate.reset();
      k.nearMiss.reset();
    }
    _log('info', active ? 'stop word armed' : 'stop word disarmed');
  }

  /// Move the wake words to their playback confidence gates, or back. The
  /// stream and the hit counter keep their state: a wake word spoken as the
  /// music starts still counts.
  void setPlayback(bool active) {
    if (_stopped || _playback == active) return;
    _playback = active;
    final moves = <String>[];
    for (final k in _kws) {
      final playback = k.playbackScale;
      if (playback == null) continue;
      final from = k.gate.confidenceScale;
      final to = active ? playback : k.scale;
      k.decoder.confidenceScale = to;
      k.gate.confidenceScale = to;
      moves.add(
        '"${k.id}" conf gate scale x${from.toStringAsFixed(2)} -> '
        'x${to.toStringAsFixed(2)}',
      );
    }
    if (moves.isEmpty) return;
    _log(
      'info',
      active
          ? 'kiosk playing audio, wake word sensitivity raised '
                '(${moves.join(', ')})'
          : 'kiosk playback ended, wake word sensitivity restored '
                '(${moves.join(', ')})',
    );
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final k in _kws) {
      k.runner?.release();
      if (!k.dead) k.session.release(); // dead models released at drop time
    }
    _kws.clear();
    _ring = null; // may be the extractor's native memory
    _extractor?.dispose();
    _extractor = null;
    _input?.release();
    _input = null;
    _runOptions?.release();
    _runOptions = null;
    _main.send({'type': WakeMsg.stopped});
  }
}
