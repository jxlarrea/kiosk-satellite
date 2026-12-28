import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../reactive_level.dart';
import 'openai_realtime_backend.dart';
import 'realtime_backend.dart';
import 'realtime_player.dart';

enum RealtimeSpeechOutcome { done, canceled, error }

class RealtimeSpeechResult {
  const RealtimeSpeechResult.done()
    : outcome = RealtimeSpeechOutcome.done,
      error = null;
  const RealtimeSpeechResult.canceled()
    : outcome = RealtimeSpeechOutcome.canceled,
      error = null;
  const RealtimeSpeechResult.error(String this.error)
    : outcome = RealtimeSpeechOutcome.error;

  final RealtimeSpeechOutcome outcome;
  final String? error;
}

/// The instructions for a one-shot spoken announcement on a realtime model:
/// no custom persona, no conversation and no tools.
const realtimeAnnouncementInstructions =
    'You are reading an announcement aloud on a smart speaker. '
    'Say the requested text word for word in its language and say nothing else.';

/// Builds a [RealtimeConfig] stripped down for a one-shot announcement:
/// keeps the provider's connection, model, voice and speed without persona
/// instructions, reasoning overhead, web search or proactive mode.
RealtimeConfig realtimeAnnouncementConfig(RealtimeConfig base) =>
    RealtimeConfig(
      provider: base.provider,
      endpoint: base.endpoint,
      apiKey: base.apiKey,
      model: base.model,
      voice: base.voice,
      instructions: realtimeAnnouncementInstructions,
      speed: base.speed,
    );

/// Speaks one line through a [RealtimeBackend] and [RealtimePlayerPort]
/// without opening the microphone or exposing tools, then closes both once
/// the audio has played out.
class RealtimeSpeechRunner {
  RealtimeSpeechRunner({
    required this.backendFactory,
    required this.player,
    required this.text,
    this.language = '',
    this.onSpeaking,
    this.onLevel,
    this.connectTimeout = const Duration(seconds: 15),
    this.firstAudioTimeout = const Duration(seconds: 20),
    this.responseTimeout = const Duration(seconds: 60),
    this.prebuffer = const Duration(milliseconds: 300),
    this.prebufferWait = const Duration(milliseconds: 600),
    this.pollInterval = const Duration(milliseconds: 40),
  });

  final RealtimeBackend Function() backendFactory;
  final RealtimePlayerPort player;
  final String text;
  final String language;
  final void Function()? onSpeaking;
  final void Function(double level)? onLevel;
  final Duration connectTimeout;
  final Duration firstAudioTimeout;
  final Duration responseTimeout;
  final Duration prebuffer;
  final Duration prebufferWait;
  final Duration pollInterval;

  final _done = Completer<RealtimeSpeechResult>();
  final _staged = <Uint8List>[];
  final _levels = ReactiveLevel();
  RealtimeBackend? _backend;
  StreamSubscription<RealtimeEvent>? _sub;
  Timer? _connectTimer;
  Timer? _firstAudioTimer;
  Timer? _responseTimer;
  Timer? _prebufferTimer;
  bool _playerOpen = false;
  bool _canceled = false;
  bool _released = false;
  bool _speakingNotified = false;
  bool _responseDone = false;
  int _outRate = 24000;
  int _stagedFrames = 0;
  int _writtenFrames = 0;

  static String sanitizeLine(String raw) => raw
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ' ')
      .trim();

  Future<RealtimeSpeechResult> run() async {
    final clean = sanitizeLine(text);
    if (clean.isEmpty) {
      return const RealtimeSpeechResult.error('The text must not be empty');
    }
    try {
      final backend = backendFactory();
      _backend = backend;
      _outRate = backend.capabilities.outputRate;
      if (_canceled) return const RealtimeSpeechResult.canceled();

      final opened = await player.start(_outRate);
      _playerOpen = opened;
      if (_canceled) return const RealtimeSpeechResult.canceled();
      if (!opened) {
        return const RealtimeSpeechResult.error(
          'Audio could not be played on the device',
        );
      }

      _sub = backend.events.listen(_onEvent);
      _connectTimer = Timer(connectTimeout, () {
        _finish(
          const RealtimeSpeechResult.error('The assistant timed out'),
        );
      });
      unawaited(backend.start(RealtimeStart(language: language)));
      return await _done.future;
    } catch (_) {
      return _canceled
          ? const RealtimeSpeechResult.canceled()
          : const RealtimeSpeechResult.error(
              'The assistant connection failed',
            );
    } finally {
      _cancelTimers();
      await _sub?.cancel();
      _sub = null;
      final backend = _backend;
      _backend = null;
      if (backend != null) {
        try {
          await backend.close();
        } catch (_) {}
      }
      if (_playerOpen) {
        _playerOpen = false;
        if (_canceled) {
          try {
            await player.flush();
          } catch (_) {}
        }
        try {
          await player.stop();
        } catch (_) {}
      }
      onLevel?.call(0);
    }
  }

  Future<void> cancel() async {
    if (_canceled) return;
    _canceled = true;
    _finish(const RealtimeSpeechResult.canceled());
  }

  void _finish(RealtimeSpeechResult result) {
    if (!_done.isCompleted) _done.complete(result);
  }

  void _cancelTimers() {
    _connectTimer?.cancel();
    _connectTimer = null;
    _firstAudioTimer?.cancel();
    _firstAudioTimer = null;
    _responseTimer?.cancel();
    _responseTimer = null;
    _prebufferTimer?.cancel();
    _prebufferTimer = null;
  }

  void _onEvent(RealtimeEvent event) {
    if (_canceled || _done.isCompleted) return;
    switch (event) {
      case RealtimeReady():
        _connectTimer?.cancel();
        _connectTimer = null;
        _firstAudioTimer = Timer(firstAudioTimeout, () {
          _finish(
            const RealtimeSpeechResult.error('The assistant timed out'),
          );
        });
        _backend?.speak(sanitizeLine(text));
      case RealtimeAudio(pcm: final pcm):
        if (_responseDone || pcm.isEmpty) return;
        if (_firstAudioTimer != null) {
          _firstAudioTimer?.cancel();
          _firstAudioTimer = null;
          _responseTimer = Timer(responseTimeout, () {
            _finish(
              const RealtimeSpeechResult.error('The assistant timed out'),
            );
          });
        }
        if (_released) {
          _writeChunk(pcm);
          return;
        }
        _staged.add(pcm);
        _stagedFrames += pcm.length ~/ 2;
        final targetFrames = _outRate * prebuffer.inMilliseconds ~/ 1000;
        if (_stagedFrames >= targetFrames) {
          _releaseStaged();
        } else {
          _prebufferTimer ??= Timer(prebufferWait, _releaseStaged);
        }
      case RealtimeResponseDone():
        if (_responseDone) return;
        _responseDone = true;
        _cancelTimers();
        _releaseStaged();
        if (_writtenFrames == 0) {
          _finish(
            const RealtimeSpeechResult.error(
              'The assistant returned no audio',
            ),
          );
          return;
        }
        final backend = _backend;
        _backend = null;
        if (backend != null) unawaited(backend.close());
        unawaited(_drainPlayback());
      case RealtimeClosed():
        if (!_responseDone) {
          _finish(
            const RealtimeSpeechResult.error(
              'The assistant connection failed',
            ),
          );
        }
      default:
        break;
    }
  }

  void _releaseStaged() {
    _prebufferTimer?.cancel();
    _prebufferTimer = null;
    if (_released) return;
    _released = true;
    for (final chunk in _staged) {
      _writeChunk(chunk);
    }
    _staged.clear();
  }

  void _writeChunk(Uint8List pcm) {
    if (!_playerOpen || _canceled) return;
    if (!_speakingNotified) {
      _speakingNotified = true;
      onSpeaking?.call();
    }
    player.write(pcm);
    _writtenFrames += pcm.length ~/ 2;
    if (onLevel != null) {
      onLevel!(_levels.playback(_rmsLevel(pcm)));
    }
  }

  static double _rmsLevel(Uint8List pcm) {
    final samples = pcm.length ~/ 2;
    if (samples == 0) return 0;
    final data = ByteData.sublistView(pcm);
    var sum = 0.0;
    for (var i = 0; i < samples; i++) {
      final sample = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += sample * sample;
    }
    final rms = math.sqrt(sum / samples);
    return rms <= 0 ? 0 : (rms * 4).clamp(0.0, 1.0);
  }

  Future<void> _drainPlayback() async {
    final totalMs = (_writtenFrames * 1000 ~/ _outRate) + 3000;
    final deadline = DateTime.now().add(Duration(milliseconds: totalMs));
    while (!_canceled && !_done.isCompleted && _playerOpen) {
      int played = 0;
      try {
        played = await player.played();
      } catch (_) {
        break;
      }
      if (played >= _writtenFrames) break;
      if (DateTime.now().isAfter(deadline)) break;
      await Future<void>.delayed(pollInterval);
    }
    if (_canceled) {
      _finish(const RealtimeSpeechResult.canceled());
    } else {
      _finish(const RealtimeSpeechResult.done());
    }
  }
}
