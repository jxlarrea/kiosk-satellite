import 'dart:async';

import 'package:flutter/foundation.dart';

import '../wake_word/vsww/native_mic.dart';

/// One native microphone capture shared by wake detection, claps and RTSP.
/// Capture opens for the first subscriber and closes after the last leaves.
class MicHub {
  MicHub._();

  static final MicHub instance = MicHub._();
  static Stream<Uint8List> _defaultOpener() => NativeMic().stream();

  Stream<Uint8List> Function() _opener = _defaultOpener;

  /// Opens the underlying native capture. Replaced in tests.
  Stream<Uint8List> Function() get opener => _opener;
  set opener(Stream<Uint8List> Function() value) {
    _opener = value;
  }

  /// Optional dual-tap opener used in tests to supply separate clean and wake
  /// taps without opening a platform EventChannel.
  Stream<DualMicChunk> Function()? dualOpener;

  final browserCapturing = ValueNotifier<bool>(false);
  StreamController<Uint8List>? _out;
  StreamController<DualMicChunk>? _dualOut;
  final _tap = StreamController<Uint8List>.broadcast();
  final _wakeTap = StreamController<Uint8List>.broadcast();
  StreamSubscription<DualMicChunk>? _native;
  Future<void> _pending = Future.value();

  bool get capturing => _native != null;

  Stream<Uint8List> stream() {
    _out ??= StreamController<Uint8List>.broadcast(
      onListen: () => unawaited(_sync()),
      onCancel: () => unawaited(_sync()),
    );
    return _out!.stream;
  }

  /// Dual-tap capture stream pairing clean human-ear audio (`pcm`) with the
  /// wake-word detector tap (`wake`). Shares the single native capture with
  /// [stream] and [tap].
  Stream<DualMicChunk> dualStream() {
    _dualOut ??= StreamController<DualMicChunk>.broadcast(
      onListen: () => unawaited(_sync()),
      onCancel: () => unawaited(_sync()),
    );
    return _dualOut!.stream;
  }

  /// The chunks of a capture someone else holds open. Listening here never
  /// opens the microphone, so a reader of the room's noise level records
  /// nothing the wake word engine was not already hearing.
  Stream<Uint8List> tap() => _tap.stream;

  /// Passive tap of the un-denoised wake/ambient tap (`Tap 2`), preserving
  /// true room noise floor and acoustic transients when KS-AEC isolates speech on Tap 1.
  Stream<Uint8List> wakeTap() => _wakeTap.stream;

  Stream<DualMicChunk> _openDual() {
    if (dualOpener != null) return dualOpener!();
    if (!identical(_opener, _defaultOpener)) {
      return _opener().map((b) => (pcm: b, wake: b));
    }
    return NativeMic().dualStream();
  }

  Future<void> _sync({bool reopen = false}) {
    _pending = _pending
        .then((_) async {
          final wanted =
              (_out?.hasListener == true || _dualOut?.hasListener == true) &&
              !browserCapturing.value;
          if (!wanted || reopen) {
            final sub = _native;
            _native = null;
            await sub?.cancel();
          }
          if (wanted && _native == null) {
            _native = _openDual().listen(
              (chunk) {
                _out?.add(chunk.pcm);
                _dualOut?.add(chunk);
                if (_tap.hasListener) _tap.add(chunk.pcm);
                if (_wakeTap.hasListener) _wakeTap.add(chunk.wake);
              },
              onError: (Object e) {
                _out?.addError(e);
                _dualOut?.addError(e);
              },
            );
          }
        })
        .catchError((Object e) {
          _out?.addError(e);
          _dualOut?.addError(e);
        });
    return _pending;
  }

  /// Browser capture gets exclusive ownership until its last track stops.
  /// Wait for native cancellation before allowing getUserMedia to proceed.
  Future<void> setBrowserCapturing(bool active) {
    browserCapturing.value = active;
    return _sync();
  }

  /// Apply changed device, source, gain, AGC or channel settings.
  Future<void> bounce() => _sync(reopen: true);
}
