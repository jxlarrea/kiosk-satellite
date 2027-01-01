import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../chunk_telemetry.dart';
import '../pcm16.dart';
import '../wake_msg.dart';
import 'ks_wake_ffi.dart';

/// Entry point of the KS-Wake compute isolate. Pure Dart and FFI with no
/// platform channels: the main isolate owns the mic and forwards raw PCM16
/// chunks here while control commands arrive as Maps.
void ksWakeIsolateEntry(SendPort mainPort) {
  final worker = _KsWakeWorker(mainPort);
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

class _LoadedKeyword {
  _LoadedKeyword({
    required this.slot,
    required this.id,
    required this.wakeWord,
    required this.offset,
    required this.isStop,
  });

  final int slot;
  final String id;
  final String wakeWord;
  final double offset;
  final bool isStop;
  double visualGauge = 0.0;
}

class _KsWakeWorker {
  _KsWakeWorker(this._main);

  final SendPort _main;
  late final _chunkTelemetry = ChunkTelemetry(_main);

  KsWakeNativeSession? _session;
  final _bySlot = <int, _LoadedKeyword>{};
  final _words = <_LoadedKeyword>[];
  final _hopEvents = <KsWakeDecodedEvent>[];

  /// Partial bytes left over when an incoming PCM16 buffer is not an exact
  /// multiple of one 10 ms hop (320 bytes).
  final _rem = Uint8List(KsWakeNativeSession.hopBytes);
  int _remLen = 0;

  bool _stopped = false;
  bool _detected = false;
  bool _stopArmed = false;
  bool _playback = false;
  bool _telemetry = false;
  bool _tester = false;
  bool _nearMisses = false;

  bool _energyEnabled = false;
  double _wakeRms = 0.0;
  int _sleepAfterChunks = 0;
  int _quietChunks = 0;
  bool _asleep = false;

  /// Total PCM16 samples received on the microphone timeline.
  int _absSamples = 0;

  /// Microphone sample coordinate corresponding to `session.processedSamples == 0`
  /// after the latest start, turn resume or energy-gate wake.
  int _engineBaseSample = 0;

  void _log(String level, String message) =>
      _main.send({'type': WakeMsg.log, 'level': level, 'message': message});

  void init(Map msg) {
    try {
      final backbonePath = '${msg['backbonePath'] ?? ''}';
      if (backbonePath.isEmpty) {
        throw StateError('missing KS-Wake backbone path');
      }
      final session = KsWakeNativeSession.create(backbonePath, threads: 1);
      if (session == null) {
        throw StateError('KS-Wake native session failed to initialize');
      }
      _session = session;

      for (final raw in msg['models'] as List) {
        final e = raw as Map;
        final id = '${e['id']}';
        final wakeWord = '${e['wakeWord']}';
        final path = '${e['path']}';
        final isStop = e['stop'] == true;
        final offset = (e['thresholdOffset'] as num?)?.toDouble() ?? 0.0;
        final flags = isStop ? ksWakeKwIsStop : ksWakeKwArmed;
        final slot = session.addKeyword(path, flags: flags);
        if (slot < 0) {
          throw StateError('KS-Wake failed to load "$id"');
        }
        session.setKeywordThresholdOffset(slot, offset);
        session.setKeywordCooldownMs(slot, isStop ? 900 : 1600);
        final kw = _LoadedKeyword(
          slot: slot,
          id: id,
          wakeWord: wakeWord,
          offset: offset,
          isStop: isStop,
        );
        _words.add(kw);
        _bySlot[slot] = kw;
      }

      if (_words.isEmpty) {
        throw StateError('no KS-Wake keywords loaded');
      }

      final gate = msg['energyGate'];
      if (gate is Map && gate['enabled'] == true) {
        final rms = (gate['wakeRms'] as num?)?.toDouble() ?? 0.0;
        final sleep = (gate['sleepAfterChunks'] as num?)?.toInt() ?? 0;
        if (rms > 0 && sleep > 0) {
          _energyEnabled = true;
          _wakeRms = rms;
          _sleepAfterChunks = sleep;
        }
      }

      _nearMisses = msg['nearMisses'] == true;
      _playback = msg['playback'] == true;
      _syncArmedAndSideband();

      _log(
        'info',
        'listening with ${_words.map((w) => w.id).join(', ')} (int8)',
      );
      _main.send({'type': WakeMsg.ready});
    } catch (e) {
      _session?.close();
      _session = null;
      _main.send({'type': WakeMsg.error, 'message': '$e'});
    }
  }

  void _syncArmedAndSideband() {
    final session = _session;
    if (session == null) return;

    session.setNearMissesEnabled(_nearMisses || _tester);
    for (final w in _words) {
      final wantArmed = _tester ? true : (w.isStop ? _stopArmed : !_detected);
      session.setKeywordArmed(w.slot, wantArmed);
    }

    var pbFlags = ksWakePlaybackIdle;
    if (_playback) pbFlags |= ksWakePlaybackMusic;
    if (_stopArmed) pbFlags |= ksWakePlaybackTts;
    final echoActive = (_playback || _stopArmed) ? 0.75 : 0.0;
    session.updateSideband(
      playbackFlags: pbFlags,
      echoActive: echoActive,
      speechClarity: 1.0,
    );
  }

  void onAudio(Uint8List bytes) {
    final session = _session;
    if (_stopped || session == null || bytes.isEmpty) return;

    final chunkSamples = bytes.length ~/ 2;
    final chunkStartSample = _absSamples;
    _absSamples += chunkSamples;

    final needRms = _energyEnabled || _telemetry;
    final rms = needRms ? _pcmRms(bytes) : 0.0;

    if (_energyEnabled && !_tester && !_stopArmed) {
      if (rms >= _wakeRms) {
        if (_asleep) {
          _asleep = false;
          _remLen = 0;
          session.reset();
          _engineBaseSample = chunkStartSample;
        }
        _quietChunks = 0;
      } else if (!_asleep && ++_quietChunks >= _sleepAfterChunks) {
        _asleep = true;
        _remLen = 0;
        session.reset();
      }
      if (_asleep) {
        if (_telemetry) {
          _chunkTelemetry.begin(true);
          final tMs = _absSamples ~/ 16;
          for (final w in _words) {
            w.visualGauge *= 0.7;
            _chunkTelemetry.add({
              'type': WakeMsg.telemetry,
              'id': w.id,
              'wakeWord': w.wakeWord,
              't': tMs,
              'score': w.visualGauge,
              'threshold': session.effectiveThreshold(w.slot),
              'rms': rms,
              'fired': false,
              'nearMiss': false,
            });
          }
          _chunkTelemetry.end();
        }
        return;
      }
    } else if (_asleep) {
      _asleep = false;
      _quietChunks = 0;
      _remLen = 0;
      session.reset();
      _engineBaseSample = chunkStartSample;
    }

    _chunkTelemetry.begin(_telemetry);
    _hopEvents.clear();

    var offset = 0;
    if (_remLen > 0) {
      final take = math.min(
        KsWakeNativeSession.hopBytes - _remLen,
        bytes.length,
      );
      _rem.setRange(_remLen, _remLen + take, bytes, 0);
      _remLen += take;
      offset += take;
      if (_remLen == KsWakeNativeSession.hopBytes) {
        session.processHopBytes(_rem, 0, _hopEvents);
        _remLen = 0;
      }
    }

    while (offset + KsWakeNativeSession.hopBytes <= bytes.length) {
      session.processHopBytes(bytes, offset, _hopEvents);
      offset += KsWakeNativeSession.hopBytes;
    }

    if (offset < bytes.length) {
      final left = bytes.length - offset;
      _rem.setRange(0, left, bytes, offset);
      _remLen = left;
    }

    // Track per-slot events produced within this chunk.
    final slotEv = <int, KsWakeDecodedEvent>{};
    for (final ev in _hopEvents) {
      final prev = slotEv[ev.keywordSlot];
      if (prev == null ||
          (ev.kind == ksWakeEventDetection &&
              prev.kind != ksWakeEventDetection) ||
          ev.stage2Score > prev.stage2Score) {
        slotEv[ev.keywordSlot] = ev;
      }
    }

    if (_telemetry) {
      final tMs = _absSamples ~/ 16;
      for (final w in _words) {
        final ev = slotEv[w.slot];
        final thr = ev?.acceptThreshold ?? session.effectiveThreshold(w.slot);
        double score;
        var fired = false;
        var near = false;
        var decoded = '';
        if (ev != null) {
          score = ev.stage2Score;
          fired = ev.kind == ksWakeEventDetection;
          near = ev.kind == ksWakeEventNearMiss;
          w.visualGauge = score;
          decoded =
              's1=${ev.stage1Llr.toStringAsFixed(2)} '
              'slot=${ev.minSlotScore.toStringAsFixed(2)}';
        } else {
          final s1 = session.lastStage1Llr(w.slot);
          final s1Thr = session.effectiveStage1Threshold(w.slot);
          final target = rms < 0.002
              ? 0.0
              : (((s1 + 2.4) / math.max(0.6, s1Thr + 2.4)).clamp(0.0, 1.0) *
                        (thr * 0.42))
                    .toDouble();
          w.visualGauge = target > w.visualGauge
              ? target
              : w.visualGauge * 0.72 + target * 0.28;
          score = w.visualGauge;
        }
        _chunkTelemetry.add({
          'type': WakeMsg.telemetry,
          'id': w.id,
          'wakeWord': w.wakeWord,
          't': tMs,
          'score': score,
          'threshold': thr,
          'rms': rms,
          'fired': fired,
          'nearMiss': near,
          if (decoded.isNotEmpty) 'decoded': decoded,
        });
      }
      _chunkTelemetry.end();
    }

    if (_tester) return;

    for (final ev in _hopEvents) {
      final w = _bySlot[ev.keywordSlot];
      if (w == null) continue;
      final detail =
          's1=${ev.stage1Llr.toStringAsFixed(2)} '
          'slot=${ev.minSlotScore.toStringAsFixed(2)}';

      if (ev.kind == ksWakeEventDetection) {
        if (w.isStop) {
          if (!_stopArmed) continue;
          _log(
            'info',
            'stop word detected (${ev.stage2Score.toStringAsFixed(3)})',
          );
          _main.send({
            'type': WakeMsg.detection,
            'id': w.id,
            'wakeWord': w.wakeWord,
            'stop': true,
            'score': ev.stage2Score,
            'threshold': ev.acceptThreshold,
            'decoded': detail,
            ..._scores(ev),
          });
          continue;
        }
        if (_detected) continue;
        _detected = true;
        _syncArmedAndSideband();
        final wakeEndSample = _engineBaseSample + ev.endSample;
        _log(
          'info',
          'detected "${w.id}" (${ev.stage2Score.toStringAsFixed(3)} against '
              '${ev.acceptThreshold.toStringAsFixed(3)}, $detail)',
        );
        _main.send({
          'type': WakeMsg.detection,
          'id': w.id,
          'wakeWord': w.wakeWord,
          'wakeEndSample': wakeEndSample,
          'score': ev.stage2Score,
          'threshold': ev.acceptThreshold,
          'decoded': detail,
          ..._scores(ev),
        });
      } else if (ev.kind == ksWakeEventNearMiss && _nearMisses) {
        if (w.isStop && !_stopArmed) continue;
        if (!w.isStop && _detected) continue;
        _main.send({
          'type': WakeMsg.nearMiss,
          'id': w.id,
          'wakeWord': w.wakeWord,
          if (w.isStop) 'stop': true,
          'score': ev.stage2Score,
          'threshold': ev.acceptThreshold,
          'decoded': detail,
          ..._scores(ev),
        });
      }
    }
  }

  /// Both stages' numbers and where the word sits, for the details of a
  /// submitted recording (WakeSubmitter).
  Map<String, Object> _scores(KsWakeDecodedEvent ev) => {
    'wordStartSample': _engineBaseSample + ev.startSample,
    'wordEndSample': _engineBaseSample + ev.endSample,
    'stage1Score': ev.stage1Llr,
    'stage1Threshold': ?_session?.effectiveStage1Threshold(ev.keywordSlot),
    'minSlotScore': ev.minSlotScore,
  };

  void pauseDetection() {
    if (_stopped) return;
    _detected = true;
    _syncArmedAndSideband();
  }

  void resumeDetection(int? absSample) {
    if (_stopped) return;
    _detected = false;
    _asleep = false;
    _quietChunks = 0;
    _remLen = 0;
    if (absSample != null) _absSamples = absSample;
    _session?.reset();
    _engineBaseSample = _absSamples;
    for (final w in _words) {
      w.visualGauge = 0.0;
    }
    _syncArmedAndSideband();
  }

  void armStop(bool active) {
    if (_stopped || _stopArmed == active) return;
    _stopArmed = active;
    _syncArmedAndSideband();
    _log('info', active ? 'stop word armed' : 'stop word disarmed');
  }

  void setPlayback(bool active) {
    if (_stopped || _playback == active) return;
    _playback = active;
    _syncArmedAndSideband();
  }

  void setTelemetry(bool enabled, {bool tester = false}) {
    _telemetry = enabled;
    final nextTester = enabled && tester;
    if (_tester != nextTester) {
      _tester = nextTester;
      _syncArmedAndSideband();
    }
  }

  void setNearMisses(bool enabled) {
    if (_stopped || _nearMisses == enabled) return;
    _nearMisses = enabled;
    _syncArmedAndSideband();
  }

  static double _pcmRms(Uint8List bytes) {
    final end = bytes.length & ~1;
    if (end == 0) return 0.0;
    final samples = pcm16Samples(bytes, 0, end);
    var sum = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i] / 32768.0;
      sum += s * s;
    }
    return math.sqrt(sum / samples.length);
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _session?.close();
    _session = null;
    _main.send({'type': WakeMsg.stopped});
  }
}
