import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../managers/native_dashboards/dashboard_cameras.dart';

/// Readies the WebRTC library for camera streams, once: a camera's sound
/// plays as media, at the media volume and on the media route, rather than
/// as a call. The app keeps the library away from the audio mode, audio
/// focus and the audio route altogether (KioskApplication), so the wake
/// word, echo cancellation and the music playing stay as they are. Runs
/// before anything else reaches the library, which sets itself up on the
/// first call it gets.
Future<void> cameraWebRtcReady() => _webRtcReady ??= WebRTC.initialize(
  options: {
    'logSeverity': 'none',
    'androidAudioConfiguration': {
      'androidAudioAttributesUsageType': 'media',
      'androidAudioAttributesContentType': 'movie',
    },
  },
);
Future<void>? _webRtcReady;

/// How long a connection has to show its first frame before it counts as
/// failed, as the camera view waits.
const cameraPeerStartup = Duration(seconds: 10);

/// How long a dropped connection gets to come back by itself before it
/// counts as failed: WebRTC recovers most of these on its own.
const _disconnectGrace = Duration(seconds: 4);

/// One WebRTC connection to a kiosk camera, receiving its video, drawn
/// into [renderer] by the platform's own decoder, and its sound when
/// [audio] asks for it. It signals through the app as the camera view
/// does: the whole offer once its ICE candidates are gathered, the answer
/// back, and for a Home Assistant camera, candidates trickled after it.
class CameraPeer {
  CameraPeer({
    required this.cameras,
    required this.cameraId,
    required this.onFailed,
    this.fullscreen = false,
    this.audio = false,
    this.trace,
  });

  final DashboardCameras cameras;
  final String cameraId;

  /// Asks for the camera's full screen stream, where it has one.
  final bool fullscreen;

  /// Receives the camera's sound as well, which plays as media.
  final bool audio;

  /// Told how long each step of the connection took, for the log.
  final void Function(String steps)? trace;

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

  Future<void> start() async {
    final clock = Stopwatch()..start();
    final steps = <String>[];
    void step(String name) => steps.add('$name ${clock.elapsedMilliseconds}');
    await cameraWebRtcReady();
    await renderer.initialize();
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
      final config = await cameras.rtcConfig(cameraId);
      step('config');
      if (_closed) return;
      final pc = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        if (config?['iceServers'] case final List servers)
          'iceServers': servers,
      });
      if (_closed) {
        await pc.close();
        return;
      }
      _pc = pc;
      final video = await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      // H.265 out of the offer unless Settings > Cameras allows it, as the
      // camera view does: the server then sends H.264 or says it cannot.
      if (!cameras.allowH265) await _withoutH265(video);
      if (audio) {
        await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
        );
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
        more.add(null);
      };
      final offer = await pc.createOffer({});
      await pc.setLocalDescription(offer);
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
      await pc.setRemoteDescription(
        RTCSessionDescription(cleanAnswer(signal.answer), 'answer'),
      );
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

  /// No picture in time. A stream that delivered packets and decoded no
  /// frame is one this device cannot play, which is worth saying: another
  /// way to play it is the fix, not another try.
  Future<void> _timedOut() async {
    final inbound = await inboundVideo();
    if (_closed || showing.value) return;
    final seconds = cameraPeerStartup.inSeconds;
    if (inbound != null && inbound.packets > 0 && inbound.frames == 0) {
      _fail(
        CameraPeerFailure(
          '${inbound.codec} stream connected (${inbound.packets} packets) '
          'but decoded 0 frames',
          undecodable: inbound.codec,
        ),
      );
    } else {
      _fail(CameraPeerFailure('no picture after $seconds s'));
    }
  }

  /// Silences the camera's sound, or lets it play again, without touching
  /// the connection.
  Future<void> muteSound(bool muted) async {
    final pc = _pc;
    if (pc == null || !audio) return;
    try {
      for (final receiver in await pc.getReceivers()) {
        final track = receiver.track;
        if (track != null && track.kind == 'audio') track.enabled = !muted;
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

  /// What the video receiver has taken so far: packets, frames decoded and
  /// its codec as a person writes it (`H.264`). Null before there is one.
  Future<({int packets, int frames, String codec})?> inboundVideo() async {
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
          frames: (v['framesDecoded'] as num?)?.toInt() ?? 0,
          codec: codecLabel(codecs[v['codecId']]),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _withoutH265(RTCRtpTransceiver video) async {
    try {
      final capabilities = await getRtpReceiverCapabilities('video');
      final usable = <RTCRtpCodecCapability>[
        for (final codec
            in capabilities.codecs ?? const <RTCRtpCodecCapability>[])
          if (!RegExp(
            'h265|hevc',
            caseSensitive: false,
          ).hasMatch(codec.mimeType))
            codec,
      ];
      if (usable.isNotEmpty) await video.setCodecPreferences(usable);
    } catch (_) {
      // Older decoders list no capabilities: the offer goes as it is.
    }
  }

  /// Waits for the ICE candidates to be gathered, at most 2.5 s: the
  /// servers take the whole offer at once. Gathering often never reports
  /// itself complete where a STUN server cannot be reached one way (over
  /// IPv6, say), so it also ends once every kind of candidate the ICE
  /// servers can give ([wants]) has come, a host one included, and no
  /// other has come for a quarter of a second.
  Future<void> _gathered(
    RTCPeerConnection pc,
    Set<String> wants,
    Set<String> kinds,
    Stream<void> more,
  ) async {
    if (pc.iceGatheringState ==
        RTCIceGatheringState.RTCIceGatheringStateComplete) {
      return;
    }
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    pc.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete) {
        finish();
      }
    };
    Timer? quiet;
    final sub = more.listen((_) {
      quiet?.cancel();
      if (kinds.contains('host') && kinds.containsAll(wants)) {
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
    await pc?.close().catchError((Object _) {});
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

/// Why a [CameraPeer] gave up.
class CameraPeerFailure {
  const CameraPeerFailure(this.why, {this.signaling, this.undecodable});

  final String why;

  /// What the offer failed with, when the camera never answered it.
  final Object? signaling;

  /// The codec of a stream that took packets and decoded no frame.
  final String? undecodable;

  @override
  String toString() => why;
}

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
