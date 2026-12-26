import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../core/logging.dart';
import '../../l10n/generated/ui_strings.dart';
import '../../managers/camera/camera_manager.dart'
    show CameraSignalingException;
import '../../managers/camera/kiosk_cameras.dart';
import '../native_dashboard/camera_peer.dart';
import '../video_surface.dart';
import 'mjpeg_stream.dart';
import 'webrtc_error_log.dart';

/// A status line for a camera tile, in the kiosk's language.
typedef CameraStatus = String Function(UiStrings s);

/// How each way to play is named in a status line and in the log.
const cameraTransportLabels = {
  'webrtc': 'WebRTC',
  'go2rtc-hls': 'HLS',
  'hls': 'HLS',
  'mjpeg': 'MJPEG',
};

/// One camera of the camera view, played natively: over WebRTC, over HLS
/// (Go2RTC's or Home Assistant's) through the platform's player, or over
/// MJPEG (Home Assistant's or Go2RTC's) decoded in the app. It walks the
/// camera's ways to play in the order Settings > Cameras gives them, with
/// the WebView
/// player's retry ladder: a failure that names the way to play (a stream
/// that decodes nothing, a server that refuses the offer) moves to the
/// next one at once, and anonymous failures move after three in a row.
/// A still picture fills the tile until the first frame, and again while
/// it reconnects.
class CameraStream extends ChangeNotifier {
  CameraStream({
    required this.cameras,
    required this.log,
    required this.cameraId,
    required this.fullscreen,
    required this.snapshots,
    this.audio = false,
    this.onPlaying,
  }) : modes = cameras.transports(cameraId);

  final KioskCameras cameras;
  final Logger log;
  final String cameraId;

  /// Playing the camera's full screen stream, where it has one.
  final bool fullscreen;

  /// Whether the still picture shows until the first frame.
  final bool snapshots;

  /// Plays the camera's sound (Settings > Cameras, one camera on screen).
  /// MJPEG has none.
  final bool audio;

  /// Runs each time the camera starts showing frames.
  final VoidCallback? onPlaying;

  /// The ways to play, best first.
  final List<String> modes;

  /// The connection showing, at most one of the three.
  CameraPeer? get peer => _peer;
  VideoPlayerController? get video => _video;
  MjpegStream? get mjpeg => _mjpeg;

  /// Showing frames since it last connected.
  bool get live => _live;

  /// The picture's own size, null before it is known.
  Size? get mediaSize {
    final peer = _peer, video = _video;
    if (peer != null) {
      final v = peer.renderer.value;
      return v.width > 0 ? Size(v.width, v.height) : null;
    }
    if (video != null && video.value.isInitialized) return video.value.size;
    return _mjpeg?.sourceSize;
  }

  /// The still picture until then, a link good for one fetch.
  String? get snapshot => _snapshot;

  /// Whether the sound is silenced for now, see [muteSound].
  bool get soundMuted => _soundMuted;
  bool _soundMuted = false;

  /// Silences the sound while the camera keeps playing, or lets it play
  /// again: the camera screensaver under the voice overlay.
  void muteSound(bool muted) {
    if (muted == _soundMuted) return;
    _soundMuted = muted;
    unawaited(_peer?.muteSound(muted));
    unawaited(_video?.setVolume(_volume));
  }

  double get _volume => audio && !_soundMuted ? 1 : 0;

  /// What the tile says, or null for nothing.
  CameraStatus? get status => _status;

  /// The way to play in use, as [cameraTransportLabels] names it.
  String get protocol => cameraTransportLabels[_mode] ?? _mode;

  /// Gave up: every way to play decoded nothing on this device, and the
  /// tile says so.
  bool get undecodable => _undecodableHere;

  static const _strikeLimit = 3;
  static const _snapshotEvery = Duration(seconds: 10);
  static const _stallPoll = Duration(seconds: 5);
  static const _stallAfter = Duration(seconds: 12);

  CameraPeer? _peer;
  VideoPlayerController? _video;
  MjpegStream? _mjpeg;
  String? _go2rtcHls;
  bool _live = false;
  String? _snapshot;
  CameraStatus? _status;
  bool _undecodableHere = false;

  bool _wanted = false;
  bool _disposed = false;
  int _attempt = 0;
  int _modeIndex = 0;
  int _modeFailures = 0;
  String? _undecoded;
  DateTime? _snapshotAsked;
  int _snapshotFetch = 0;
  Timer? _retry;
  Timer? _stallWatch;
  final _connecting = Stopwatch();

  /// Bumped for every connection attempt and release, so an answer that
  /// arrives for an attempt already gone is dropped.
  int _generation = 0;

  String get _mode => modes.isEmpty ? 'webrtc' : modes[_modeIndex];

  void start() {
    if (_wanted || _disposed) return;
    _wanted = true;
    _showSnapshot();
    _connect();
  }

  void _connect() {
    if (!_wanted) return;
    _connecting.reset();
    _connecting.start();
    _retry?.cancel();
    switch (_mode) {
      case 'go2rtc-hls':
        unawaited(_connectGo2RtcHls());
      case 'hls':
        unawaited(_connectHomeAssistantHls());
      case 'mjpeg':
        unawaited(_connectMjpeg());
      default:
        unawaited(_connectWebRtc());
    }
  }

  void _setStatus(CameraStatus? status) {
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ── WebRTC ────────────────────────────────────────────────────────────

  Future<void> _connectWebRtc() async {
    final generation = ++_generation;
    _setStatus((s) => s.cameraViewerConnecting);
    WebRtcErrorLog.listen(log);
    late final CameraPeer peer;
    peer = newPeer((failure) {
      if (_generation != generation || _peer != peer) return;
      _peerFailed(failure);
    });
    peer.showing.addListener(() {
      if (_generation != generation || !peer.showing.value) return;
      _ready();
      // Logged once the size is known, a moment after the first frame.
      void sized() {
        final v = peer.renderer.value;
        if (v.width <= 0) return;
        peer.renderer.removeListener(sized);
        log.info(
          'camera',
          '$cameraId: playing over WebRTC, '
              '${v.width.round()}x${v.height.round()}',
        );
      }

      peer.renderer.addListener(sized);
      sized();
      // What decodes it and how fast, once it has run a moment: a software
      // decoder standing in for the hardware one is the first thing to
      // rule out on a kiosk that runs hot.
      Timer(const Duration(seconds: 3), () async {
        if (_generation != generation) return;
        final video = await peer.inboundVideo();
        if (video == null || _generation != generation) return;
        final line =
            '$cameraId: ${video.codec} decoded by '
            '${video.decoder.isEmpty ? 'an unnamed decoder' : video.decoder} '
            'at ${video.fps.round()} fps';
        if (isDecoderFallback(video.decoder)) {
          log.warn('camera', '$line, the hardware decoder did not take it');
        } else {
          log.debug('camera', line);
        }
      });
      if (audio) {
        if (_soundMuted) unawaited(peer.muteSound(true));
        // "No sound received" answers the first question a silent baby
        // monitor raises (issue #235).
        Timer(const Duration(seconds: 3), () async {
          if (_generation != generation) return;
          final codec = await peer.inboundAudio();
          log.info(
            'camera',
            codec == null
                ? '$cameraId: no sound received from the camera'
                : '$cameraId: playing $codec sound',
          );
        });
      }
    });
    _peer = peer;
    _notify();
    await peer.start();
  }

  /// The WebRTC connection of one attempt. Tests put their own in its
  /// place: a real one needs the platform's WebRTC library.
  @protected
  @visibleForTesting
  CameraPeer newPeer(void Function(CameraPeerFailure failure) onFailed) =>
      CameraPeer(
        cameras: cameras,
        cameraId: cameraId,
        fullscreen: fullscreen,
        audio: audio,
        trace: (steps) =>
            log.debug('camera', '$cameraId: WebRTC steps in ms: $steps'),
        note: (message) => log.info('camera', '$cameraId: $message'),
        onFailed: onFailed,
      );

  void _peerFailed(CameraPeerFailure failure) {
    final undecodable = failure.undecodable;
    if (undecodable != null) {
      log.warn(
        'camera',
        '$cameraId: $failure; this device cannot play it'
            '${_decodeHint(undecodable)}',
      );
      _cannotDecode(undecodable);
      return;
    }
    log.debug('camera', '$cameraId: WebRTC failed: $failure');
    if (failure.noVideo || failure.noKeyframe) {
      // The server answered and left the picture out, or its packets
      // brought nothing to start a picture from, for half a minute or with
      // packets lost on the way: this way to play does not work here, as
      // much as a refused offer says so. Another one is tried at once, and
      // nothing says the device cannot decode it.
      _again(
        (s, seconds) => s.cameraViewerConnectionRetry(seconds),
        switchMode: modes.length > 1,
      );
      return;
    }
    final error = failure.signaling;
    if (error == null) {
      if (failure.why.startsWith('no picture')) {
        _again((s, seconds) => s.cameraViewerConnectionRetry(seconds));
      } else {
        _again((s, _) => s.cameraViewerReconnecting);
      }
      return;
    }
    // Go2RTC refused the offer and named JPEG as the stream's video. No
    // offer gets that over WebRTC and its HLS has nothing to carry either,
    // so the stream plays over MJPEG, with no wait: the server has said
    // which way works (issue #1864).
    if (error is CameraSignalingException &&
        modes.contains('mjpeg') &&
        refusalNamesJpeg(error.body)) {
      log.debug('camera', '$cameraId: the stream is JPEG');
      _playOver('mjpeg');
      return;
    }
    // What a failed offer gets to claim. A server that answered and
    // refused is not a network fault (issue #160), and it has told this
    // way to play no: another one is tried at once.
    final network = error is SocketException || error is TimeoutException;
    final String Function(UiStrings, String) headline;
    if (error is CameraSignalingException) {
      headline = switch (error.statusCode) {
        404 => (s, seconds) => s.cameraViewerMissingRetry(seconds),
        401 || 403 => (s, seconds) => s.cameraViewerLoginRetry(seconds),
        _ => (s, seconds) => s.cameraViewerStartDelayedRetry(seconds),
      };
    } else if (network) {
      headline = (s, seconds) => s.cameraViewerServerRetry(seconds);
    } else {
      headline = (s, seconds) => s.cameraViewerConnectionRetry(seconds);
    }
    _again(headline, switchMode: !network && modes.length > 1);
  }

  // ── HLS ───────────────────────────────────────────────────────────────

  Future<void> _connectGo2RtcHls() async {
    final generation = ++_generation;
    _setStatus((s) => s.cameraViewerConnecting);
    String? url;
    try {
      url = await cameras.go2rtcHlsUrl(cameraId, fullscreen: fullscreen);
    } catch (e) {
      log.debug('camera', '$cameraId: Go2RTC HLS failed: $e');
    }
    if (_generation != generation) {
      if (url != null) cameras.releaseGo2rtcHls(url);
      return;
    }
    if (url == null) {
      _again((s, seconds) => s.cameraViewerServerRetry(seconds));
      return;
    }
    _go2rtcHls = url;
    await _playVideo(url, generation);
  }

  Future<void> _connectHomeAssistantHls() async {
    final generation = ++_generation;
    _setStatus((s) => s.cameraViewerConnecting);
    final url = await cameras.hlsUrl(cameraId);
    if (_generation != generation) return;
    if (url == null) {
      // Home Assistant saying no to the stream is this way's answer, not a
      // blip: the next one is tried at once.
      log.debug('camera', '$cameraId: Home Assistant gave no HLS stream');
      _again(
        (s, seconds) => s.cameraViewerStartDelayedRetry(seconds),
        switchMode: modes.length > 1,
      );
      return;
    }
    await _playVideo(url, generation);
  }

  Future<void> _playVideo(String url, int generation) async {
    VideoPlayerController video;
    try {
      // Flutter's texture, or the native surface where a decoder refuses
      // the texture (the Echo Show 8's MediaTek AVC decoder, issue #374).
      video = await openVideo(
        (viewType) => VideoPlayerController.networkUrl(
          Uri.parse(url),
          formatHint: VideoFormat.hls,
          videoPlayerOptions: mutedVideoOptions,
          viewType: viewType,
        ),
        onFallback: (e) => log.debug(
          'camera',
          '$cameraId: decoder refused the video surface, retrying on a '
              'platform view: $e',
        ),
      );
    } catch (e) {
      if (_generation != generation) return;
      _videoFailed(e);
      return;
    }
    if (_generation != generation) {
      unawaited(video.dispose());
      return;
    }
    _video = video;
    try {
      // The sound plays alongside whatever else is playing: the options
      // never take audio focus, at any volume.
      await video.setVolume(_volume);
      await video.play();
    } catch (_) {}
    if (_generation != generation) return;
    video.addListener(_onVideo);
    final size = video.value.size;
    log.info(
      'camera',
      '$cameraId: playing over $protocol, '
          '${size.width.round()}x${size.height.round()}',
    );
    _ready();
    // Playlists that keep answering while the picture stops are a silent
    // failure without this. The position is asked of the player itself:
    // the controller's own stops at the length a live stream had when it
    // started, a few seconds in, and a stream playing fine then read as
    // stalled and was started over every twenty seconds.
    Duration? last;
    var still = DateTime.now();
    _stallWatch = Timer.periodic(_stallPoll, (_) async {
      if (_video != video) return;
      Duration? position;
      try {
        position = await video.position;
      } catch (_) {}
      if (_video != video || position == null) return;
      if (position != last) {
        last = position;
        still = DateTime.now();
      } else if (DateTime.now().difference(still) > _stallAfter) {
        log.warn('camera', '$cameraId: $protocol stalled');
        _again((s, _) => s.cameraViewerReconnecting);
      }
    });
  }

  void _onVideo() {
    final video = _video;
    if (video == null || !video.value.hasError) return;
    _videoFailed(video.value.errorDescription ?? 'player error');
  }

  void _videoFailed(Object error) {
    if (isVideoDecoderFailure(error)) {
      log.warn(
        'camera',
        '$cameraId: the $protocol stream failed to decode: $error',
      );
      _cannotDecode(null);
      return;
    }
    log.debug('camera', '$cameraId: $protocol failed: $error');
    _again((s, _) => s.cameraViewerReconnecting);
  }

  // ── MJPEG ─────────────────────────────────────────────────────────────

  Future<void> _connectMjpeg() async {
    final generation = ++_generation;
    _setStatus((s) => s.cameraViewerConnecting);
    final target = cameras.mjpegTarget(cameraId, fullscreen: fullscreen);
    if (target == null) {
      _again(
        (s, seconds) => s.cameraViewerHaRetry(seconds),
        switchMode: modes.length > 1,
      );
      return;
    }
    late final MjpegStream mjpeg;
    mjpeg = MjpegStream(
      uri: target.uri,
      authorization: target.authorization,
      allowInvalidCertificate: target.allowInvalidCertificate,
      onFailed: (why) {
        if (_generation != generation) return;
        if (mjpeg.endedEmpty) {
          // Go2RTC's answer for a stream with no JPEG video. That is this
          // way's answer, not a blip: the next one is tried at once, so a
          // camera that plays no other way at the moment is not asked
          // three times for a stream it does not have.
          log.debug('camera', '$cameraId: the server gave no MJPEG stream');
          _again(
            (s, _) => s.cameraViewerReconnecting,
            switchMode: modes.length > 1,
          );
          return;
        }
        log.warn('camera', '$cameraId: MJPEG stream failed: $why');
        _again((s, _) => s.cameraViewerReconnecting);
      },
    );
    void first() {
      if (mjpeg.frame.value == null || _generation != generation) return;
      mjpeg.frame.removeListener(first);
      final size = mjpeg.sourceSize ?? Size.zero;
      log.info(
        'camera',
        '$cameraId: playing over MJPEG '
            '(${size.width.round()}x${size.height.round()})',
      );
      _ready();
    }

    mjpeg.frame.addListener(first);
    _mjpeg = mjpeg;
    _notify();
    await mjpeg.start();
  }

  // ── The ladder ────────────────────────────────────────────────────────

  /// The camera shows frames: the picture gives way and the ladder starts
  /// over.
  void _ready() {
    _attempt = 0;
    _modeFailures = 0;
    _undecoded = null;
    _snapshotFetch++;
    _dropSnapshot();
    if (!_live) {
      _live = true;
      log.debug(
        'camera',
        '$cameraId: live over $protocol after '
            '${_connecting.elapsedMilliseconds} ms',
      );
      onPlaying?.call();
    }
    _setStatus(null);
  }

  /// A connected stream that decodes nothing. Where the camera has another
  /// way to play, that is tried at once. A codec the other way already
  /// delivered undecoded will not decode on this one either, so the second
  /// time the tile says so instead of looping between the two (issue #543).
  void _cannotDecode(String? codec) {
    final key = codec ?? '';
    if (modes.length > 1 && _undecoded != key) {
      _undecoded = key;
      final next =
          cameraTransportLabels[modes[(_modeIndex + 1) % modes.length]];
      _again((s, _) => s.cameraViewerTrying(next ?? ''), switchMode: true);
      return;
    }
    _release();
    _undecodableHere = true;
    _setStatus(
      codec == null
          ? (s) => s.cameraViewerCannotDecodeStream
          : (s) => s.cameraViewerCannotDecode(codec),
    );
  }

  /// Drops the attempt and tries again after a growing wait, moving to the
  /// next way to play when [switchMode] says so or after three failures.
  void _again(
    String Function(UiStrings s, String seconds) message, {
    bool switchMode = false,
  }) {
    _release();
    if (!_wanted) return;
    // Whatever froze on the tile is out of date: a fresh picture stands in
    // until the stream is back.
    _live = false;
    _showSnapshot();
    _attempt++;
    _modeFailures++;
    if (modes.length > 1 && (switchMode || _modeFailures >= _strikeLimit)) {
      _modeIndex = (_modeIndex + 1) % modes.length;
      _modeFailures = 0;
      log.debug('camera', '$cameraId: switching to $protocol');
    }
    final delay = Duration(
      milliseconds: math.min(30000, 1000 * math.pow(2, _attempt).toInt()),
    );
    final seconds = '${delay.inSeconds}';
    _setStatus((s) => message(s, seconds));
    _retry?.cancel();
    _retry = Timer(delay, _connect);
  }

  /// Drops the attempt and plays over [mode] at once, with no wait and no
  /// failure counted: the server named the way that works. A failure of
  /// [mode] itself still waits, through [_again].
  void _playOver(String mode) {
    _release();
    if (!_wanted) return;
    _live = false;
    _showSnapshot();
    _modeIndex = modes.indexOf(mode);
    _modeFailures = 0;
    log.debug('camera', '$cameraId: switching to $protocol');
    _connect();
  }

  /// Ends the connection in hand, of whichever kind.
  void _release() {
    _generation++;
    _stallWatch?.cancel();
    _stallWatch = null;
    final peer = _peer, video = _video, mjpeg = _mjpeg, hls = _go2rtcHls;
    _peer = null;
    _video = null;
    _mjpeg = null;
    _go2rtcHls = null;
    if (peer != null) unawaited(peer.close());
    if (video != null) {
      video.removeListener(_onVideo);
      unawaited(video.dispose());
    }
    mjpeg?.close();
    if (hls != null) cameras.releaseGo2rtcHls(hls);
    _notify();
  }

  // ── The still picture ─────────────────────────────────────────────────

  /// A fresh still picture while the stream is not showing, at most one
  /// every ten seconds: a ladder walking its first rungs a second or two
  /// apart would ask again for the same picture.
  void _showSnapshot() {
    if (!snapshots || _live || !_wanted) return;
    final now = DateTime.now();
    final asked = _snapshotAsked;
    if (asked != null && now.difference(asked) < _snapshotEvery) return;
    _snapshotAsked = now;
    final fetch = ++_snapshotFetch;
    unawaited(
      cameras.snapshotUrl(cameraId, fullscreen: fullscreen).then((url) {
        if (fetch != _snapshotFetch || !_wanted || _live) return;
        if (url == null) {
          log.debug('camera', '$cameraId: no snapshot');
          return;
        }
        _dropSnapshot();
        _snapshot = url;
        _notify();
      }),
    );
  }

  /// Stops playing and lets go of everything.
  /// Lets go of the still picture. Each link is good for one fetch, so a
  /// picture left in the image cache would never be shown again.
  void _dropSnapshot() {
    final url = _snapshot;
    if (url == null) return;
    _snapshot = null;
    unawaited(NetworkImage(url).evict());
  }

  void stop() {
    if (!_wanted) return;
    _wanted = false;
    _dropSnapshot();
    _retry?.cancel();
    _release();
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    super.dispose();
  }
}

/// Whether [refusal], a Go2RTC server's answer to an offer it refused,
/// names JPEG among the stream's own video: `streams: codecs not matched:
/// video:JPEG => video:VP8, video:H264, ...`, with what the stream has
/// before the arrow and what the offer asked for after it.
bool refusalNamesJpeg(String refusal) {
  final has = RegExp(r'codecs not matched:(.*?)=>').firstMatch(refusal);
  return has != null && has.group(1)!.contains('video:JPEG');
}

/// What to do about a device that took H.265 and decoded none of it: the
/// setting that let H.265 through is the fix (issue #543).
String _decodeHint(String codec) => codec == 'H.265'
    ? '; turn off Allow H.265 streams under Camera Streams so the server '
          'is asked for H.264'
    : '';
