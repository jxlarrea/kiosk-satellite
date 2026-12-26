import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../managers/camera/kiosk_cameras.dart';

/// Readies the WebRTC library for camera streams, once: a camera's sound
/// plays as media, at the media volume and on the media route, rather than
/// as a call. The app keeps the library away from the audio mode, audio
/// focus and the audio route altogether (KioskApplication), so the wake
/// word, echo cancellation and the music playing stay as they are. Runs
/// before anything else reaches the library, which sets itself up on the
/// first call it gets.
///
/// Loopback is left out of the networks ICE gathers on: the plugin clears
/// the library's own default, and every camera then carried candidates
/// on 127.0.0.1 that no server can reach, each one pinged and failing for
/// as long as the stream plays.
///
/// Its errors go to the app log (WebRtcErrorLog): they are the only word on
/// why a hardware decoder did not take a stream.
Future<void> cameraWebRtcReady() async {
  if (_webRtcInitialized) return;
  await (_webRtcReady ??= WebRTC.initialize(
    options: {
      'logSeverity': 'error',
      'networkIgnoreMask': ['adapterTypeLoopback'],
      'androidAudioConfiguration': {
        'androidAudioAttributesUsageType': 'media',
        'androidAudioAttributesContentType': 'movie',
      },
    },
  ).whenComplete(() => _webRtcReady = null));
  _webRtcInitialized = true;
}

bool _webRtcInitialized = false;
Future<void>? _webRtcReady;

/// How long a connection has to show its first frame before it counts as
/// failed, as the camera view waits.
const cameraPeerStartup = Duration(seconds: 10);

/// How long a connection that takes packets may go on waiting for a
/// picture it can start from. A camera sends a whole picture (a keyframe)
/// only every so often, every ten seconds and more on some, and the
/// pictures between build on it. A stream joined in between has nothing to
/// show until the next one, and neither Go2RTC nor Home Assistant can make
/// a camera send it sooner.
const cameraPeerKeyframeWait = Duration(seconds: 30);

/// How often a connection waiting for a keyframe is looked at again.
const _keyframePoll = Duration(seconds: 5);

/// What a connection that showed no picture in time is short of.
enum CameraStartupVerdict {
  /// Whole frames reached the decoder and none came out: this device
  /// cannot decode the stream.
  undecodable,

  /// Packets arrive and no frame could be put together from them yet:
  /// the stream waits for the camera's next keyframe.
  awaitingKeyframe,

  /// Packets arrive with enough of them lost on the way that no keyframe
  /// came through whole. Waiting does not help: the next one is as likely
  /// to arrive with a hole in it.
  losingPackets,

  /// Nothing arrives.
  noPicture,
}

/// Reads the receiver's counts after [cameraPeerStartup]: the [packets]
/// received and the ones [lost] on the way, the frames put together from
/// them ([received]) and the frames decoded ([frames]).
///
/// Packets with no frame decoded used to read as a codec the device cannot
/// decode, whatever the reason. A stream still waiting for its first
/// keyframe looks the same from the decoder's end, and that sent a camera
/// with a long gap between keyframes to HLS as "cannot be played" when it
/// only had to wait. The frames put together tell the two apart: a frame
/// counts once it has a keyframe to stand on, so none received means none
/// was offered to the decoder.
///
/// A stream that loses packets is told apart from one that only waits. A
/// keyframe is the largest burst a camera sends and Go2RTC sends nothing
/// twice, so on a path that drops one packet in two hundred or more, every
/// keyframe is likely to arrive with a hole in it and take the pictures
/// after it along. A tester's 4 Mbps stream at 2% loss decoded one frame a
/// second and froze for nine seconds at a time.
CameraStartupVerdict cameraStartupVerdict({
  required int packets,
  required int received,
  required int frames,
  int lost = 0,
}) {
  if (packets <= 0 || frames > 0) return CameraStartupVerdict.noPicture;
  if (received > 0) return CameraStartupVerdict.undecodable;
  return lost * 200 >= packets
      ? CameraStartupVerdict.losingPackets
      : CameraStartupVerdict.awaitingKeyframe;
}

/// How long a dropped connection gets to come back by itself before it
/// counts as failed: WebRTC recovers most of these on its own.
const _disconnectGrace = Duration(seconds: 4);

/// One WebRTC connection to a kiosk camera, receiving its video, drawn
/// into [renderer] by the platform's own decoder, and its sound when
/// [audio] asks for it. A camera whose configuration names a data channel
/// ([cameraDataChannel]) gets one in the offer as well. It signals through
/// the app as the camera view does: the whole offer once its ICE candidates
/// are gathered, the answer back, and for a Home Assistant camera,
/// candidates trickled after it.
class CameraPeer {
  CameraPeer({
    required this.cameras,
    required this.cameraId,
    required this.onFailed,
    this.fullscreen = false,
    this.audio = false,
    this.trace,
    this.note,
  });

  final KioskCameras cameras;
  final String cameraId;

  /// Asks for the camera's full screen stream, where it has one.
  final bool fullscreen;

  /// Receives the camera's sound as well, which plays as media.
  final bool audio;

  /// Told how long each step of the connection took, for the log.
  final void Function(String steps)? trace;

  /// Told what the connection is waiting on when it takes longer than
  /// usual, for the log.
  final void Function(String message)? note;

  /// Runs once when the connection fails or shows no picture in time,
  /// with why. The owner closes it and tries again.
  final void Function(CameraPeerFailure failure) onFailed;

  final renderer = RTCVideoRenderer();

  /// True from the first frame drawn.
  final showing = ValueNotifier<bool>(false);

  RTCPeerConnection? _pc;
  Future<void> Function()? _closeSignal;
  Timer? _startup;
  Timer? _grace;
  bool _closed = false;
  bool _failed = false;
  final _since = Stopwatch();
  int _packetsSeen = 0;
  bool _awaitingKeyframe = false;

  Future<void> start() async {
    _since.start();
    final clock = Stopwatch()..start();
    final steps = <String>[];
    void step(String name) => steps.add('$name ${clock.elapsedMilliseconds}');
    // Home Assistant is asked for the ICE servers while the library and
    // the renderer set themselves up.
    final configuring = cameras
        .rtcConfig(cameraId)
        .then<Map<String, Object?>?>(
          (config) => config,
          onError: (Object _) => null,
        );
    await cameraWebRtcReady();
    await renderer.initialize();
    step('renderer');
    if (_closed) return;
    renderer.onFirstFrameRendered = () {
      if (_closed) return;
      _startup?.cancel();
      step('first frame');
      trace?.call(steps.join(', '));
      showing.value = true;
    };
    _startup = Timer(cameraPeerStartup, () => unawaited(_timedOut()));
    try {
      final config = await configuring;
      step('config');
      if (_closed) return;
      final pc = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        if (config?['iceServers'] case final List servers)
          'iceServers': servers,
      });
      if (_closed) {
        await pc.dispose();
        return;
      }
      _pc = pc;
      step('peer');
      Future<RTCRtpTransceiver> receive(RTCRtpMediaType kind) =>
          pc.addTransceiver(
            kind: kind,
            init: RTCRtpTransceiverInit(
              direction: TransceiverDirection.RecvOnly,
            ),
          );
      // A camera that names a data channel gets the offer Home Assistant's
      // own player makes: the sound, the picture and the data channel, in
      // that order. Google takes no other for a Nest camera. The sound is
      // then in the offer whether or not it plays here.
      final channel = cameraDataChannel(config);
      if (channel != null) await receive(RTCRtpMediaType.RTCRtpMediaTypeAudio);
      final video = await receive(RTCRtpMediaType.RTCRtpMediaTypeVideo);
      // H.265 out of the offer unless Settings > Cameras allows it, as the
      // camera view does: the server then sends H.264 or says it cannot.
      if (!cameras.allowH265) await _withoutH265(video);
      if (channel == null && audio) {
        await receive(RTCRtpMediaType.RTCRtpMediaTypeAudio);
      }
      // Nothing is sent on the channel. It only has to be in the offer.
      if (channel != null) {
        await pc.createDataChannel(channel, RTCDataChannelInit());
      }
      pc.onTrack = (event) {
        if (_closed || event.track.kind != 'video') return;
        if (event.streams.isNotEmpty) renderer.srcObject = event.streams.first;
      };
      pc.onConnectionState = _onState;
      final gathered = <String>[];
      final kinds = <String>{};
      final more = StreamController<void>.broadcast();
      pc.onIceCandidate = (candidate) {
        final kind = RegExp(
          r' typ (\w+)',
        ).firstMatch(candidate.candidate ?? '')?.group(1);
        if (kind == null) return;
        gathered.add('$kind@${clock.elapsedMilliseconds}');
        kinds.add(kind);
        if (!more.isClosed) more.add(null);
      };
      final offer = await pc.createOffer({});
      await pc.setLocalDescription(offer);
      step('offer');
      await _gathered(pc, iceWants(config?['iceServers']), kinds, more.stream);
      unawaited(more.close());
      step('candidates [${gathered.join(' ')}]');
      if (_closed) return;
      final local = await pc.getLocalDescription();
      final sdp = local?.sdp ?? offer.sdp ?? '';
      final mids = offerMids(sdp);
      final ({String answer, Future<void> Function() close}) signal;
      try {
        signal = await cameras.offer(cameraId, sdp, (candidate) {
          if (_closed) return;
          final ice = candidateFor(candidate, mids);
          if (ice == null) return;
          unawaited(pc.addCandidate(ice).catchError((Object _) {}));
        }, fullscreen: fullscreen);
      } catch (e) {
        _fail(CameraPeerFailure('signaling failed: $e', signaling: e));
        return;
      }
      step('answer');
      _closeSignal = signal.close;
      if (_closed) {
        await signal.close();
        return;
      }
      // Asked for the picture and the sound, a server that has the sound
      // in a codec this device takes and the picture in one it does not
      // (H.265 left out of the offer) answers with the sound alone. That
      // connects, plays the sound and never shows a frame.
      if (!answerSendsVideo(signal.answer)) {
        _fail(
          CameraPeerFailure(
            'the answer carries no video this device asked for',
            noVideo: true,
          ),
        );
        return;
      }
      await pc.setRemoteDescription(
        RTCSessionDescription(cleanAnswer(signal.answer), 'answer'),
      );
      step('remote');
      // Sound that was asked for only to make the offer whole stays
      // silent. Nothing has arrived yet: the connection is not up.
      if (channel != null && !audio) await _playSound(pc, false);
      pc.onIceConnectionState = (state) {
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected &&
            !steps.any((s) => s.startsWith('connected'))) {
          step('connected');
        }
      };
    } catch (e) {
      _fail(CameraPeerFailure('$e'));
    }
  }

  /// No picture in time. A stream whose frames reached the decoder and
  /// came to nothing is one this device cannot play, which is worth
  /// saying: another way to play it is the fix, not another try. One that
  /// takes packets and has no keyframe to start from yet gets longer, for
  /// as long as packets keep coming, up to [cameraPeerKeyframeWait]. One
  /// that loses packets on the way does not: it fails here, and its owner
  /// moves to the next way to play.
  Future<void> _timedOut() async {
    final inbound = await inboundVideo();
    if (_closed || showing.value) return;
    final seconds = _since.elapsed.inSeconds;
    final verdict = inbound == null
        ? CameraStartupVerdict.noPicture
        : cameraStartupVerdict(
            packets: inbound.packets,
            received: inbound.received,
            frames: inbound.frames,
            lost: inbound.lost,
          );
    switch (verdict) {
      case CameraStartupVerdict.undecodable:
        _fail(
          CameraPeerFailure(
            '${inbound!.codec} stream connected (${inbound.packets} packets) '
            'but decoded 0 frames',
            undecodable: inbound.codec,
          ),
        );
      case CameraStartupVerdict.awaitingKeyframe:
        final more = inbound!.packets > _packetsSeen;
        _packetsSeen = inbound.packets;
        if (more && _since.elapsed < cameraPeerKeyframeWait) {
          if (!_awaitingKeyframe) {
            _awaitingKeyframe = true;
            note?.call(
              'connected (${inbound.packets} packets) and no keyframe after '
              '$seconds s: waiting for the camera to send one',
            );
          }
          _startup = Timer(_keyframePoll, () => unawaited(_timedOut()));
          return;
        }
        _fail(
          CameraPeerFailure(
            '${inbound.packets} packets and no keyframe after $seconds s',
            noKeyframe: true,
          ),
        );
      case CameraStartupVerdict.losingPackets:
        _fail(
          CameraPeerFailure(
            '${inbound!.packets} packets, ${inbound.lost} lost on the way and '
            'no whole keyframe after $seconds s',
            noKeyframe: true,
          ),
        );
      case CameraStartupVerdict.noPicture:
        _fail(CameraPeerFailure('no picture after $seconds s'));
    }
  }

  /// Silences the camera's sound, or lets it play again, without touching
  /// the connection.
  Future<void> muteSound(bool muted) async {
    final pc = _pc;
    if (pc == null || !audio) return;
    await _playSound(pc, !muted);
  }

  Future<void> _playSound(RTCPeerConnection pc, bool plays) async {
    try {
      for (final receiver in await pc.getReceivers()) {
        final track = receiver.track;
        if (track != null && track.kind == 'audio') track.enabled = plays;
      }
    } catch (_) {}
  }

  /// The codec of the sound received so far, or null when none has come.
  Future<String?> inboundAudio() async {
    final pc = _pc;
    if (pc == null) return null;
    try {
      final reports = await pc.getStats();
      final codecs = {
        for (final r in reports)
          if (r.type == 'codec') r.id: '${r.values['mimeType'] ?? ''}',
      };
      for (final r in reports) {
        final v = r.values;
        if (r.type != 'inbound-rtp' ||
            (v['kind'] ?? v['mediaType']) != 'audio') {
          continue;
        }
        final packets = (v['packetsReceived'] as num?)?.toInt() ?? 0;
        return packets > 0 ? codecLabel(codecs[v['codecId']]) : null;
      }
    } catch (_) {}
    return null;
  }

  /// What the video receiver has taken so far: packets, the ones lost on
  /// the way, the frames put together from them, frames decoded, its codec
  /// as a person writes it (`H.264`), the decoder in use and the frames it
  /// shows a second. Null before there is one.
  Future<
    ({
      int packets,
      int lost,
      int received,
      int frames,
      String codec,
      String decoder,
      double fps,
    })?
  >
  inboundVideo() async {
    final pc = _pc;
    if (pc == null) return null;
    try {
      final reports = await pc.getStats();
      final codecs = {
        for (final r in reports)
          if (r.type == 'codec') r.id: '${r.values['mimeType'] ?? ''}',
      };
      for (final r in reports) {
        final v = r.values;
        if (r.type != 'inbound-rtp' ||
            (v['kind'] ?? v['mediaType']) != 'video') {
          continue;
        }
        return (
          packets: (v['packetsReceived'] as num?)?.toInt() ?? 0,
          lost: math.max(0, (v['packetsLost'] as num?)?.toInt() ?? 0),
          received: (v['framesReceived'] as num?)?.toInt() ?? 0,
          frames: (v['framesDecoded'] as num?)?.toInt() ?? 0,
          codec: codecLabel(codecs[v['codecId']]),
          decoder: '${v['decoderImplementation'] ?? ''}',
          fps: (v['framesPerSecond'] as num?)?.toDouble() ?? 0,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _withoutH265(RTCRtpTransceiver video) async {
    try {
      final usable = await (_withoutH265Codecs ??= _listWithoutH265());
      if (usable.isNotEmpty) await video.setCodecPreferences(usable);
    } catch (_) {
      // Older decoders list no capabilities: the offer goes as it is.
      _withoutH265Codecs = null;
    }
  }

  /// The video codecs this device receives, H.265 left out. Asked once:
  /// the answer is the device's decoders, and listing them takes the
  /// platform a while on a slow kiosk.
  static Future<List<RTCRtpCodecCapability>>? _withoutH265Codecs;

  static Future<List<RTCRtpCodecCapability>> _listWithoutH265() async {
    final capabilities = await getRtpReceiverCapabilities('video');
    return [
      for (final codec
          in capabilities.codecs ?? const <RTCRtpCodecCapability>[])
        if (!RegExp('h265|hevc', caseSensitive: false).hasMatch(codec.mimeType))
          codec,
    ];
  }

  /// Waits for the ICE candidates to be gathered, at most 2.5 s: the
  /// servers take the whole offer at once. Gathering often never reports
  /// itself complete where a STUN server cannot be reached one way (over
  /// IPv6, say), so it also ends once every kind of candidate the ICE
  /// servers can give ([wants]) has come, a host one included, and no
  /// other has come for a quarter of a second.
  ///
  /// Gathering reported complete counts only once a host candidate has
  /// come. The first connection after the app starts can find the list
  /// of networks still empty, and it then reports itself complete with
  /// nothing gathered, a moment before the candidates arrive.
  Future<void> _gathered(
    RTCPeerConnection pc,
    Set<String> wants,
    Set<String> kinds,
    Stream<void> more,
  ) async {
    bool complete() =>
        pc.iceGatheringState ==
            RTCIceGatheringState.RTCIceGatheringStateComplete &&
        kinds.contains('host');
    if (complete()) return;
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    pc.onIceGatheringState = (_) {
      if (complete()) finish();
    };
    Timer? quiet;
    final sub = more.listen((_) {
      quiet?.cancel();
      // Candidates that come after an early "complete" get the same quiet
      // quarter of a second, so the ones a STUN server gives are not left
      // behind the host ones.
      if (kinds.contains('host') && (kinds.containsAll(wants) || complete())) {
        quiet = Timer(const Duration(milliseconds: 250), finish);
      }
    });
    await done.future.timeout(
      const Duration(milliseconds: 2500),
      onTimeout: () {},
    );
    quiet?.cancel();
    await sub.cancel();
  }

  void _onState(RTCPeerConnectionState state) {
    if (_closed) return;
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _fail(CameraPeerFailure('connection $state'));
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _grace ??= Timer(_disconnectGrace, () {
          _grace = null;
          if (_pc?.connectionState ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            _fail(CameraPeerFailure('disconnected'));
          }
        });
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _grace?.cancel();
        _grace = null;
      default:
    }
  }

  void _fail(CameraPeerFailure why) {
    if (_closed || _failed) return;
    _failed = true;
    onFailed(why);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _startup?.cancel();
    _grace?.cancel();
    renderer.onFirstFrameRendered = null;
    final pc = _pc;
    _pc = null;
    try {
      renderer.srcObject = null;
    } catch (_) {}
    await _closeSignal?.call().catchError((Object _) {});
    await pc?.dispose().catchError((Object _) {});
    await renderer.dispose().catchError((Object _) {});
    showing.dispose();
  }
}

/// The kinds of ICE candidate beyond `host` that [iceServers] (an
/// RTCConfiguration's list) can give: `srflx` from a STUN or TURN server,
/// and `relay` from a TURN one.
Set<String> iceWants(Object? iceServers) {
  final wants = <String>{};
  if (iceServers is! List) return wants;
  for (final server in iceServers) {
    final urls = server is Map ? server['urls'] ?? server['url'] : null;
    for (final url in urls is List ? urls : [urls]) {
      final text = '$url'.toLowerCase();
      if (text.startsWith('stun:') || text.startsWith('stuns:')) {
        wants.add('srflx');
      } else if (text.startsWith('turn:') || text.startsWith('turns:')) {
        wants.addAll(['srflx', 'relay']);
      }
    }
  }
  return wants;
}

/// The name of the data channel [config], a camera's
/// [KioskCameras.rtcConfig], asks for in the offer, or null when it asks
/// for none.
String? cameraDataChannel(Map<String, Object?>? config) =>
    switch (config?['dataChannel']) {
      final String name when name.isNotEmpty => name,
      _ => null,
    };

/// Why a [CameraPeer] gave up.
class CameraPeerFailure {
  const CameraPeerFailure(
    this.why, {
    this.signaling,
    this.undecodable,
    this.noVideo = false,
    this.noKeyframe = false,
  });

  final String why;

  /// The camera answered the offer without any video in it.
  final bool noVideo;

  /// Packets came and no keyframe among them: for
  /// [cameraPeerKeyframeWait], or with packets lost on the way.
  final bool noKeyframe;

  /// What the offer failed with, when the camera never answered it.
  final Object? signaling;

  /// The codec of a stream that took packets and decoded no frame.
  final String? undecodable;

  @override
  String toString() => why;
}

/// Whether a decoder's name says software stands in for the hardware one, as
/// in `c2.android.avc.decoder (fallback from: OMX.MTK.VIDEO.DECODER.AVC)`.
bool isDecoderFallback(String decoder) => decoder.contains('(fallback from:');

/// A codec's mime type as a person writes it: `video/H265` is `H.265`.
String codecLabel(String? mimeType) {
  final raw = (mimeType == null || mimeType.isEmpty) ? 'unknown' : mimeType;
  return raw
      .replaceFirst(RegExp('^(video|audio)/'), '')
      .replaceFirstMapped(RegExp('^h26', caseSensitive: false), (_) => 'H.26');
}

/// [sdp] without the ICE candidates whose port is not a number up to
/// 65535: a misconfigured Go2RTC candidates list sends such lines, and
/// the whole answer is refused for one of them. The camera view drops
/// them the same way.
String cleanAnswer(String sdp) => sdp
    .split(RegExp(r'\r?\n'))
    .where((line) {
      if (!line.startsWith('a=candidate:')) return true;
      final parts = line.split(' ');
      final port = parts.length > 5 ? int.tryParse(parts[5]) : null;
      return port != null && port <= 65535;
    })
    .join('\r\n');

/// Whether [sdp], a camera's answer, sends video: it has a video section
/// that is neither rejected (port 0) nor without a direction towards this
/// device (`inactive` or `recvonly`).
bool answerSendsVideo(String sdp) {
  var video = false, sends = false;
  for (final line in sdp.split(RegExp(r'\r?\n'))) {
    if (line.startsWith('m=')) {
      if (video && sends) return true;
      final parts = line.split(' ');
      video = parts.first == 'm=video';
      sends = video && parts.length > 1 && parts[1] != '0';
    } else if (video) {
      final text = line.trim();
      if (text == 'a=inactive' || text == 'a=recvonly') sends = false;
    }
  }
  return video && sends;
}

/// The `a=mid` of each media section of [sdp], in order.
List<String> offerMids(String sdp) => [
  for (final line in sdp.split(RegExp(r'\r?\n')))
    if (line.startsWith('a=mid:')) line.substring(6).trim(),
];

/// A trickled candidate as the peer connection takes it, or null for one
/// to leave out. Home Assistant sends `sdpMLineIndex` without `sdpMid`,
/// and libwebrtc aborts the whole app on a candidate without a mid, so it
/// comes from the offer's media sections ([mids]). An empty candidate,
/// the end of the candidates, is left out.
RTCIceCandidate? candidateFor(
  Map<String, Object?> candidate,
  List<String> mids,
) {
  final line = candidate['candidate'];
  if (line is! String || line.trim().isEmpty) return null;
  final index = (candidate['sdpMLineIndex'] as num?)?.toInt() ?? 0;
  final mid = switch (candidate['sdpMid']) {
    final String m when m.isNotEmpty => m,
    _ => index >= 0 && index < mids.length ? mids[index] : null,
  };
  if (mid == null) return null;
  return RTCIceCandidate(line, mid, index);
}
