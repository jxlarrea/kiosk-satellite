import 'package:flutter/services.dart';

/// Paired 16 kHz mono PCM16 chunks from native capture: [pcm] is the clean
/// human-ear voice tap (Assist STT, Voice Match, pre-roll, RTSP and plugins)
/// and [wake] is the phoneme-preserving wake-word detector tap (identical to
/// [pcm] when single-tap cancellation or raw capture is active).
typedef DualMicChunk = ({Uint8List pcm, Uint8List wake});

/// Dart side of the native 16 kHz mono PCM16 microphone stream (Android
/// `MicRecorder`, EventChannel `kiosk_satellite/mic`).
///
/// Listening starts capture; cancelling the subscription stops it and releases
/// the mic. Each event is either a single chunk of little-endian 16-bit PCM
/// bytes or a 2-element list `[cleanPcm, wakePcm]` when KS-AEC dual-tap runs.
class NativeMic {
  static const _channel = EventChannel('kiosk_satellite/mic');

  /// The user's capture device as an AudioRouting selector
  /// ("type|address|name", empty = Android routes). Set by AudioRoutingManager
  /// at startup and on setting changes; read when a stream opens, so it must
  /// be current before the engine (re)starts.
  static String deviceSelector = '';

  /// The capture tuning from Microphone settings, set alongside
  /// [deviceSelector] and read at the same moment: the platform applies all
  /// of it when the session opens, so changing any of them needs a restart.
  static num gainDb = 0;

  /// The gain the device adds under [gainDb]: the Echo images' base gain
  /// for the raw microphone (EchoImageSettings), 0 elsewhere. It goes to
  /// the platform on its own, since the platform bounds [gainDb] to the
  /// slider's range.
  static num baseGainDb = 0;

  /// The Android capture source: 'mic' (the raw microphone) or
  /// 'voice_communication' (the call path).
  static String captureMode = 'mic';

  /// The kiosk's echo canceller over the capture, fed what the kiosk plays.
  static bool softwareEchoCancellation = true;

  /// Which canceller runs: the Echo cancellation method setting's value
  /// ('auto', 'gtcrn', 'aec3' or Automatic's verdict, 'auto:gtcrn' or
  /// 'auto:aec3').
  static String echoMethod = 'auto';

  /// True only when verified KS-AEC is actively running with a locked
  /// acoustic delay on the current output (pushed by AudioRoutingManager).
  /// False for AEC3, vendor AEC, Automatic testing and cold-boot or
  /// post-output-change starts before delay lock.
  static bool fastEchoSettle = false;

  /// Voice-tap noise suppression (KS-AEC neural cleanup or WebRTC NS).
  static bool noiseSuppression = false;

  /// 1-based channel of a multichannel microphone to capture; 0 lets the
  /// platform downmix (which averages every channel together).
  static num channel = 0;

  /// 'auto' asks for 16 kHz mono and lets the platform convert; 'hardware'
  /// opens 48 kHz stereo, the only format some sound cards record in, and
  /// the native side converts. Either way this stream is 16 kHz mono.
  static String captureFormat = 'auto';

  /// Where the capture's warnings go (a format that failed, a read that
  /// stalled), so they reach the app log and not only logcat. Set by
  /// AudioRoutingManager with the other capture settings.
  static void Function(String warning)? onWarning;

  static const _levels = MethodChannel('kiosk_satellite/mic_levels');

  /// How loud the last [length] of the microphone was, in dBFS per 20 ms,
  /// oldest first, measured before the noise suppressor. Null where the
  /// platform does not keep them or the microphone has not delivered.
  static Future<List<double>?> recentLevels(Duration length) async {
    try {
      final r = await _levels.invokeMethod<List<Object?>>('recent', {
        'ms': length.inMilliseconds,
      });
      if (r == null || r.isEmpty) return null;
      return [for (final v in r) (v as num).toDouble()];
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Decodes a single-tap [Uint8List] event (Realtime, Intercom, AEC3 or raw
  /// mic) or a dual-tap 2-element list `[cleanPcm, wakePcm]` from `EventChannel`.
  /// Must check `is Uint8List` before `is List` because `Uint8List` implements
  /// `List<int>` in Dart.
  static DualMicChunk decodeEvent(Object? e) {
    if (e is Uint8List) {
      return (pcm: e, wake: e);
    }
    if (e is List && e.length >= 2 && e[0] is Uint8List && e[1] is Uint8List) {
      return (pcm: e[0] as Uint8List, wake: e[1] as Uint8List);
    }
    final bytes = e as Uint8List;
    return (pcm: bytes, wake: bytes);
  }

  Stream<DualMicChunk> dualStream() => _channel
      .receiveBroadcastStream({
        if (deviceSelector.isNotEmpty) 'device': deviceSelector,
        'source': captureMode,
        'gainDb': gainDb,
        'baseGainDb': baseGainDb,
        'softwareAec': softwareEchoCancellation,
        'echoMethod': echoMethod,
        'noiseSuppression': noiseSuppression,
        'channel': channel,
        'format': captureFormat,
      })
      // Besides PCM the platform sends the capture's warnings (a format
      // that failed, a read that stalled), so they reach the app log. The
      // echo canceller logs through AudioRoutingManager's channel.
      .where((e) {
        if (e is! Map) return true;
        final warning = e['warning'];
        if (warning is String) onWarning?.call(warning);
        return false;
      })
      .map(decodeEvent);

  Stream<Uint8List> stream() => dualStream().map((c) => c.pcm);
}
