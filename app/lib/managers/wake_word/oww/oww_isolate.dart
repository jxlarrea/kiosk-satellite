import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../vsww/ort_init.dart';
import '../vsww/ort_tensor_io.dart';
import '../vsww/ort_float_runner.dart';
import 'oww_gate.dart';
import 'oww_model_store.dart' show isTfliteModel;
import 'oww_pipeline.dart';
import 'oww_session_loader.dart';
import '../wake_msg.dart';
import '../near_miss.dart';
import '../pcm16.dart';
import '../chunk_telemetry.dart';

/// Entry point of the openWakeWord compute isolate.
void owwIsolateEntry(SendPort mainPort) {
  final worker = _OwwWorker(mainPort);
  final port = ReceivePort();
  mainPort.send(port.sendPort);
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
    this.gate, {
    this.session,
    this.interpreter,
    this.isStop = false,
    this.playbackCutoff,
  }) : cutoff = gate.cutoff;
  final String id;
  final String wakeWord;
  final nearMiss = NearMissTracker();

  /// The classifier: an ONNX session, or a LiteRT interpreter for a
  /// `.tflite` one. Both take the same 16 x 96 embedding window.
  final OrtSession? session;
  final Interpreter? interpreter;
  final OwwGate gate;
  final bool isStop;

  /// The gate's cutoff, and the one it takes while the kiosk plays audio
  /// (null keeps it).
  final double cutoff;
  final double? playbackCutoff;

  OrtFloatRunner? runner;
  late final Tensor? tfInput = interpreter?.getInputTensor(0);
  late final Tensor? tfOutput = interpreter?.getOutputTensor(0);
}

class _OwwWorker {
  _OwwWorker(this._main);
  final SendPort _main;
  late final _chunkTelemetry = ChunkTelemetry(_main);

  static const _chunkSamples = OwwPipeline.chunkSamples; // 1280 = 80 ms

  final List<_Kw> _kws = [];
  OwwPipeline? _pipeline;
  final _pending = BytesBuilder(copy: false);
  final Float32List _chunk = Float32List(_chunkSamples);
  final List<OrtSession> _sharedSessions = [];

  // One run-options handle and one classifier input tensor for the worker's
  // lifetime (created in init, released in stop), as in the vsww isolate.
  OrtRunOptions? _runOptions;
  ReusableInputTensor? _clsInput;
  bool _stopped = false;
  bool _detected = false;
  bool _stopArmed = false;
  bool _playback = false;

  // The card's energy gate, resolved to numbers. Worth far more here than for
  // the other engines: openWakeWord's chain is the most expensive of the three.
  bool _energyEnabled = false;
  double _wakeRms = 0;
  int _sleepAfterChunks = 0;
  bool _sleeping = false;
  int _silentChunks = 0;

  int _absSamples = 0;

  void _log(String level, String message) =>
      _main.send({'type': WakeMsg.log, 'level': level, 'message': message});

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
      OrtSession load(Uint8List bytes) {
        final s = loader.load(bytes);
        _sharedSessions.add(s);
        return s;
      }

      final mel = load(msg['melspectrogram'] as Uint8List);
      final emb = load(msg['embedding'] as Uint8List);
      _pipeline = OwwPipeline(melSession: mel, embeddingSession: emb);
      _runOptions = OrtRunOptions();
      _clsInput = ReusableInputTensor.create([
        1,
        OwwPipeline.embeddingWindow,
        OwwPipeline.embeddingDim,
      ]);

      for (final md in (msg['models'] as List)) {
        final bytes = md['model'] as Uint8List;
        final cutoff = (md['cutoff'] as num).toDouble();
        final isStop = md['stop'] == true;
        final tflite = isTfliteModel(bytes);
        try {
          _kws.add(
            _Kw(
              md['id'] as String,
              md['wakeWord'] as String,
              OwwGate(cutoff: cutoff),
              session: tflite ? null : load(bytes),
              interpreter: tflite ? loadOwwTflite(bytes) : null,
              isStop: isStop,
              playbackCutoff: (md['playbackCutoff'] as num?)?.toDouble(),
            ),
          );
        } catch (e) {
          _log('error', 'model "${md['id']}" not loaded: $e');
          continue;
        }
        _log(
          'info',
          'loaded "${md['id']}"${tflite ? ' (tflite)' : ''}'
              '${isStop ? ' (stop classifier)' : ''} '
              '(cutoff ${cutoff.toStringAsFixed(3)})',
        );
      }
      if (_kws.isEmpty) {
        _main.send({'type': WakeMsg.error, 'message': 'no models loaded'});
        return;
      }

      // Pre-fill the classifier window with noise embeddings before any audio
      // arrives, so the first real chunk is judged against openWakeWord's
      // expected state rather than zeros.
      final sw = Stopwatch()..start();
      _pipeline!.warmup();
      sw.stop();
      _log('info', 'warmed up in ${sw.elapsedMilliseconds}ms');

      setPlayback(msg['playback'] == true);
      _main.send({'type': WakeMsg.ready});
    } catch (e) {
      _main.send({'type': WakeMsg.error, 'message': '$e'});
    }
  }

  void onAudio(Uint8List bytes) {
    if (_stopped) return;
    if (_detected && !_stopArmed) return;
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

  /// Telemetry emission (tester or mic level meter watching).
  bool _telemetry = false;

  /// A tester is watching: report hits without firing them and run the
  /// stop classifier unarmed. Never set for the mic level meter — see the
  /// vsWakeWord isolate.
  bool _tester = false;
  bool _nearMisses = false;
  double _chunkRms = 0;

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

  void _ingest(Float32List chunk) {
    final pipeline = _pipeline;
    if (pipeline == null) return;
    _absSamples += chunk.length;
    if (_telemetry || _energyEnabled) {
      var sum = 0.0;
      for (final s in chunk) {
        sum += s * s;
      }
      _chunkRms = math.sqrt(sum / chunk.length);
    }
    if (!_shouldScore(_chunkRms)) return;

    // mel + embedding run once per chunk and are shared by every classifier;
    // only the per-model head runs per wake word.
    final window = pipeline.process(chunk);
    if (window == null) return;
    // Every classifier scores the same window, so it is written once into the
    // shared persistent input tensor.
    _clsInput!.write(window);
    _windowBytes = Uint8List.sublistView(window);

    for (final k in _kws) {
      // Stop classifier runs while armed, or while a tester watches it.
      if (k.isStop ? (!_stopArmed && !_tester) : _detected) continue;
      final sw = _telemetry ? (Stopwatch()..start()) : null;
      final probability = _classify(k);
      sw?.stop();
      if (probability == null) continue;
      final trigger = k.gate.update(probability, _absSamples ~/ 16);
      // The stop word too, which only scores while armed.
      if (_nearMisses) {
        final miss = k.nearMiss.update(
          score: probability,
          threshold: k.gate.cutoff,
          fired: trigger != null,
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
        _chunkTelemetry.add({
          'type': WakeMsg.telemetry,
          'id': k.id,
          'wakeWord': k.wakeWord,
          't': _absSamples ~/ 16,
          'score': probability,
          'threshold': k.gate.cutoff,
          'fired': trigger != null,
          'rms': _chunkRms,
          'latencyUs': sw?.elapsedMicroseconds ?? 0,
        });
      }
      if (trigger == null) continue;
      // Tester open: recorded in telemetry, but do not fire a real
      // detection (it would start a voice interaction). Keep scoring.
      // Tester only: the mic level meter must never eat a real wake word.
      if (_tester) continue;

      if (k.isStop) {
        _log(
          'info',
          'stop word detected (${trigger.name}, score ${probability.toStringAsFixed(3)})',
        );
        _main.send({
          'type': WakeMsg.detection,
          'id': k.id,
          'wakeWord': k.wakeWord,
          'stop': true,
          // For the diagnostics log, as with a wake word.
          'score': probability,
          'threshold': k.gate.cutoff,
          'trigger': trigger.name,
        });
        return;
      }

      _log(
        'info',
        'detected "${k.id}" (${trigger.name}, score ${probability.toStringAsFixed(3)})',
      );
      _detected = true;
      _main.send({
        'type': WakeMsg.detection,
        'id': k.id,
        'wakeWord': k.wakeWord,
        // A window classifier: it knows the wake word happened recently, not
        // where it ended, so the stream starts at the detection instant.
        'wakeEndSample': _absSamples,
        // For the diagnostics log.
        'score': probability,
        'threshold': k.gate.cutoff,
        'trigger': trigger.name,
      });
      return;
    }
  }

  /// The window the classifiers score this chunk, as bytes for LiteRT.
  Uint8List? _windowBytes;

  double? _classify(_Kw k) {
    try {
      final interpreter = k.interpreter;
      if (interpreter != null) {
        k.tfInput!.data = _windowBytes!;
        interpreter.invoke();
        return Float32List.sublistView(k.tfOutput!.data)[0];
      }
      k.runner ??= OrtFloatRunner(k.session!, _runOptions!, _clsInput!);
      return k.runner!.run()[0];
    } catch (e) {
      _log('warn', 'inference error: $e');
      return null;
    }
  }

  bool _shouldScore(double rms) {
    if (!_energyEnabled) return true;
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
    _pipeline?.reset();
    for (final k in _kws) {
      k.gate.reset();
    }
    _log('info', 'energy gate: asleep (rms ${rms.toStringAsFixed(4)})');
    return false;
  }

  void armStop(bool active) {
    if (_stopped || _stopArmed == active) return;
    _stopArmed = active;
    for (final k in _kws) {
      if (!k.isStop) continue;
      k.gate.reset();
      k.nearMiss.reset();
    }
    _log('info', active ? 'stop word armed' : 'stop word disarmed');
  }

  /// Move the wake words to their playback cutoffs, or back. The gates keep
  /// their state: a wake word spoken as the music starts still counts.
  void setPlayback(bool active) {
    if (_stopped || _playback == active) return;
    _playback = active;
    final moves = <String>[];
    for (final k in _kws) {
      final playback = k.playbackCutoff;
      if (playback == null) continue;
      final from = k.gate.cutoff;
      k.gate.cutoff = active ? playback : k.cutoff;
      moves.add(
        '"${k.id}" cutoff ${from.toStringAsFixed(3)} -> '
        '${k.gate.cutoff.toStringAsFixed(3)}',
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

  /// Main paused detection with no wake word heard (an intercom call):
  /// the wake words stop being scored, as after a detection, and an armed
  /// stop word is all that still runs until [resumeDetection].
  void pauseDetection() {
    if (_stopped) return;
    _detected = true;
  }

  /// Re-arm after a turn. Wipes the stream so the wake word we just handled
  /// cannot fire again, restoring the noise-warmed window rather than zeros.
  void resumeDetection(int? absSample) {
    if (_stopped) return;
    _detected = false;
    if (absSample != null) _absSamples = absSample;
    _pending.clear();
    _pipeline?.reset();
    for (final k in _kws) {
      if (k.isStop) continue;
      k.gate.reset();
      k.nearMiss.reset();
    }
    _log('info', 're-armed');
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final k in _kws) {
      k.runner?.release();
      k.interpreter?.close();
    }
    _pipeline?.dispose();
    _pipeline = null;
    for (final s in _sharedSessions) {
      s.release();
    }
    _sharedSessions.clear();
    _kws.clear();
    _clsInput?.release();
    _clsInput = null;
    _runOptions?.release();
    _runOptions = null;
    _main.send({'type': WakeMsg.stopped});
  }
}

/// A `.tflite` openWakeWord classifier on LiteRT, checked to take the
/// 16 x 96 float embedding window and give one float probability. Shared
/// with the upload check, which loads a model before accepting it.
Interpreter loadOwwTflite(Uint8List bytes) {
  final interpreter = Interpreter.fromBuffer(bytes);
  try {
    final input = interpreter.getInputTensor(0);
    final output = interpreter.getOutputTensor(0);
    final elements = input.shape.fold<int>(1, (a, b) => a * b);
    if (input.type != TensorType.float32 ||
        elements != OwwPipeline.embeddingWindow * OwwPipeline.embeddingDim ||
        output.type != TensorType.float32) {
      throw StateError(
        'not an openWakeWord classifier (input ${input.shape} '
        '${input.type.name}, output ${output.shape} ${output.type.name})',
      );
    }
    return interpreter;
  } catch (_) {
    interpreter.close();
    rethrow;
  }
}
