import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Whether the kiosk is playing audio, for the wake words' playback
/// thresholds (`WakeWordModelRef.playbackConfidenceScale`).
///
/// Sleeps at 0 Hz while the kiosk is quiet, waking on `echoAudible` pushes
/// from `EchoReference` and polling once a second until playback finishes.
/// Playback starts after a few seconds of audio and ends after a few quiet
/// ones: a chime or the gap between two tracks should not move the thresholds
/// back and forth.
class PlaybackWatch {
  PlaybackWatch({
    required this.onChanged,
    required this.wanted,
    Future<bool> Function()? played,
    bool? eventDriven,
  }) : _played = played ?? _nativePlayed,
       _eventDriven = eventDriven ?? (played == null);

  /// Called with the new state on every change.
  final void Function(bool playing) onChanged;

  /// Whether anything still listens. Once it says no, the watch stops on
  /// its next poll, so every way an engine stops is covered.
  final bool Function() wanted;
  final Future<bool> Function() _played;
  final bool _eventDriven;

  static const period = Duration(seconds: 1);

  /// Polls in a row that must agree before the state flips.
  static const confirmPolls = 3;

  /// A player writes a little ahead of the speaker and in bursts, so the
  /// question covers more than one poll.
  static const _window = Duration(milliseconds: 1500);

  static const _channel = MethodChannel('kiosk_satellite/audio_routing');

  static final Set<PlaybackWatch> _live = {};

  /// Wake every active event-driven watch when native audio enters
  /// `EchoReference`.
  static void notifyAudible() {
    for (final watch in _live.toList(growable: false)) {
      watch._wake();
    }
  }

  static Future<bool> _nativePlayed() => playedWithin(_window);

  /// Whether the kiosk played anything in the last [window].
  static Future<bool> playedWithin(Duration window) async {
    try {
      return await _channel.invokeMethod<bool>('playedWithin', {
            'ms': window.inMilliseconds,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Timer? _timer;
  bool _active = false;
  bool _polling = false;
  bool _playing = false;
  bool _wokeDuringPoll = false;
  int _streak = 0;

  bool get playing => _playing;
  bool get running => _active;

  /// True while the 1 Hz confirmation timer is actively ticking.
  @visibleForTesting
  bool get timerActive => _timer != null;

  void start() {
    if (_active) return;
    _active = true;
    if (_eventDriven) {
      _live.add(this);
      // Check once in case audio was already playing when the engine started.
      unawaited(_checkInitial());
    } else {
      _timer = Timer.periodic(period, (_) => poll());
    }
  }

  Future<void> _checkInitial() async {
    if (!_active || !wanted()) {
      if (_active) stop();
      return;
    }
    final played = await _played();
    if (!_active) return;
    if (played) _wake();
  }

  void _wake() {
    if (!_active || !_eventDriven) return;
    if (_polling) _wokeDuringPoll = true;
    _timer ??= Timer.periodic(period, (_) => poll());
  }

  /// Stop polling and forget the state, without reporting the change: the
  /// engine it was for has stopped and forgets it too.
  void stop() {
    _active = false;
    _live.remove(this);
    _timer?.cancel();
    _timer = null;
    _playing = false;
    _wokeDuringPoll = false;
    _streak = 0;
  }

  @visibleForTesting
  Future<void> poll() async {
    if (_polling) return;
    if (!wanted()) {
      stop();
      return;
    }
    _polling = true;
    _wokeDuringPoll = false;
    try {
      final played = await _played();
      // Stopped while it asked.
      if (!_active) return;
      if (played == _playing) {
        _streak = 0;
        if (!played && _eventDriven && !_wokeDuringPoll) {
          _timer?.cancel();
          _timer = null;
        }
        return;
      }
      if (++_streak < confirmPolls) return;
      _streak = 0;
      _playing = played;
      onChanged(played);
      if (!played && _eventDriven && !_wokeDuringPoll) {
        _timer?.cancel();
        _timer = null;
      }
    } finally {
      _polling = false;
    }
  }
}
