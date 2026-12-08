import 'dart:async';

/// A volume captured before a voice turn. A Sonos group keeps one per
/// room so even ducking to zero preserves each room's original level.
class DuckingVolume {
  DuckingVolume(this.level, this.write, {this.read});

  final int level;
  final Future<bool> Function(int percent) write;

  /// The level now, asked of the player at the end of the turn. A player
  /// without one is followed through [VolumeDucker.report].
  final Future<int?> Function()? read;
}

/// Serializes temporary volume writes and restoration for one player.
/// Each queued operation reads the latest desired state. A voice turn
/// ending during a slow write therefore restores after that write ends.
///
/// A level someone else set during the turn is kept at its end: a voice
/// command for the speaker's volume would otherwise be undone by the
/// restoration (issue #1768).
class VolumeDucker {
  VolumeDucker({
    required this.capture,
    required this.onError,
    this.announcement = const Duration(seconds: 30),
  });

  final Future<List<DuckingVolume>?> Function() capture;
  final void Function(Object error) onError;

  /// How long after a turn a level kept as someone else's is still put
  /// back when the player returns to the temporary one. An announcement
  /// raises the level and puts the old one back when it is over, which
  /// may be after the turn.
  final Duration announcement;
  Future<void> _pending = Future.value();
  List<DuckingVolume>? _volumes;
  double? _applied = 1;
  double _factor = 1;
  bool _active = false;
  bool _closed = false;

  /// The player reported the temporary level since it was written, so a
  /// different one after it is not a report from before the write.
  bool _echoed = false;

  /// The level someone else set since.
  int? _outside;

  /// The factor of the write in flight. A player may echo a level before
  /// it answers the request for it.
  double? _writing;

  /// The level left alone at the end of the last turn, with the temporary
  /// one the player was on before.
  ({DuckingVolume volume, int temporary})? _kept;
  Timer? _keptTimer;

  Future<void> update({required bool active, required double factor}) {
    if (_closed) return _pending;
    _active = active;
    _factor = factor.clamp(0, 1);
    return _enqueue();
  }

  /// The normal volume shown by the slider while temporary writes are
  /// echoed by the remote player. A group uses its rooms' average.
  int? get volume {
    final volumes = _volumes;
    if (volumes == null) return null;
    return _outside ?? _average(volumes);
  }

  /// A level the player reports. After the player echoed the temporary
  /// level, a different one was set by someone else: it shows on the
  /// slider and stays at the end of the turn. The temporary level coming
  /// back means an announcement had raised it, and nothing changed.
  void report(int level) {
    if (_closed) return;
    final volumes = _volumes;
    if (volumes == null) {
      final kept = _kept;
      if (kept == null || level != kept.temporary) return;
      _forgetKept();
      _pending = _pending
          .then((_) async {
            if (_volumes != null || _closed) return;
            if (!await kept.volume.write(kept.volume.level)) {
              onError(StateError('player refused a volume change'));
            }
          })
          .catchError((Object error) {
            onError(error);
          });
      return;
    }
    // A group's rooms are asked at the end of the turn instead.
    if (volumes.length != 1) return;
    final volume = volumes.single;
    if (volume.read != null) return;
    final applied = _applied;
    if (applied == null) {
      // No telling what the player is on while a write is in flight or
      // failed, other than the level being written.
      final writing = _writing;
      if (writing != null && level == _temporary(volume, writing)) {
        _echoed = true;
      }
      return;
    }
    if (level == _temporary(volume, applied)) {
      _echoed = true;
      _outside = null;
    } else if (_echoed) {
      _outside = level;
    }
  }

  /// A slider change during a voice turn changes the level restored at
  /// its end. The temporary output stays attenuated throughout the turn.
  Future<bool> setVolume(int percent, Future<bool> Function(int) write) {
    if (_closed) return Future.value(false);
    final operation = _pending
        .then((_) async {
          final volumes = _volumes;
          if (volumes == null) return write(percent);
          final previous = _average(volumes);
          _volumes = [
            for (final item in volumes)
              DuckingVolume(
                (previous == 0 ? percent : item.level * percent / previous)
                    .round()
                    .clamp(0, 100),
                item.write,
                read: item.read,
              ),
          ];
          _applied = null;
          _echoed = false;
          _outside = null;
          await _sync();
          return _applied != null;
        })
        .catchError((Object error) {
          onError(error);
          return false;
        });
    _pending = operation.then((_) {});
    return operation;
  }

  /// Stop accepting updates and put the old player back before its
  /// connection is closed, even if a duck request is still in flight.
  Future<void> close() {
    _closed = true;
    _active = false;
    _forgetKept();
    return _enqueue();
  }

  static int _average(List<DuckingVolume> volumes) =>
      (volumes.fold<int>(0, (sum, v) => sum + v.level) / volumes.length)
          .round();

  static int _temporary(DuckingVolume volume, double factor) =>
      (volume.level * factor).round().clamp(0, 100);

  void _forgetKept() {
    _keptTimer?.cancel();
    _keptTimer = null;
    _kept = null;
  }

  /// At the end of a turn, take out the levels someone else set during
  /// it so the restoration leaves them alone.
  Future<void> _keepOutsideLevels() async {
    final volumes = _volumes!;
    final applied = _applied!;
    final outside = _outside;
    _outside = null;
    final changed = await Future.wait([
      for (final volume in volumes)
        () async {
          final read = volume.read;
          if (read == null) return outside != null;
          try {
            final level = await read();
            return level != null && level != _temporary(volume, applied);
          } catch (_) {
            // An unreadable room goes back to its level as before.
            return false;
          }
        }(),
    ]);
    if (!changed.contains(true)) return;
    if (!_closed && volumes.length == 1 && volumes.single.read == null) {
      final volume = volumes.single;
      _kept = (volume: volume, temporary: _temporary(volume, applied));
      _keptTimer = Timer(announcement, _forgetKept);
    }
    final rest = [
      for (var i = 0; i < volumes.length; i++)
        if (!changed[i]) volumes[i],
    ];
    if (rest.isNotEmpty) {
      _volumes = rest;
      return;
    }
    _volumes = null;
    _applied = 1;
  }

  Future<void> _enqueue() {
    return _pending = _pending.then((_) => _sync()).catchError((Object error) {
      onError(error);
    });
  }

  Future<void> _sync() async {
    if (_volumes == null) {
      if (!_active) return;
      final volumes = await capture();
      if (!_active || volumes == null || volumes.isEmpty) return;
      _forgetKept();
      _volumes = volumes;
      _applied = 1;
      _echoed = false;
      _outside = null;
    }
    if (!_active && _applied != null && _applied != 1) {
      await _keepOutsideLevels();
      // Nothing left to restore. A turn that began meanwhile starts over.
      if (_volumes == null) {
        if (_active) await _sync();
        return;
      }
    }
    final factor = _active ? _factor : 1.0;
    if (_applied != factor) {
      // A failed request may have reached the player. Keep the original
      // levels until restoration succeeds rather than capturing them again.
      _applied = null;
      _echoed = false;
      _outside = null;
      _writing = factor;
      final List<bool> results;
      try {
        results = await Future.wait([
          for (final volume in _volumes!)
            volume.write(_temporary(volume, factor)),
        ]);
      } finally {
        _writing = null;
      }
      if (results.any((ok) => !ok)) {
        onError(StateError('player refused a temporary volume change'));
        return;
      }
      _applied = factor;
    }
    if (!_active && factor == 1) _volumes = null;
  }
}
