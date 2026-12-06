import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../managers/native_dashboards/dashboard_cameras.dart';

/// How long a connection has to show its first frame before it counts as
/// failed, as the camera view waits.
const cameraPeerStartup = Duration(seconds: 10);

/// How long a dropped connection gets to come back by itself before it
/// counts as failed: WebRTC recovers most of these on its own.
const _disconnectGrace = Duration(seconds: 4);

/// One WebRTC connection to a kiosk camera, receiving its video and no
/// sound, drawn into [renderer] by the platform's own decoder. It signals
/// through the app as the camera view does: the whole offer once its ICE
/// candidates are gathered, the answer back, and for a Home Assistant
/// camera, candidates trickled after it. No sound track is negotiated, so
/// the kiosk's audio routing is never touched.
class CameraPeer {
  CameraPeer({
    required this.cameras,
    required this.cameraId,
    required this.onFailed,
  });

  final DashboardCameras cameras;
  final String cameraId;

  /// Runs once when the connection fails or shows no picture in time,
  /// with why. The owner closes it and tries again.
  final void Function(String why) onFailed;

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
    await renderer.initialize();
    if (_closed) return;
    renderer.onFirstFrameRendered = () {
      if (_closed) return;
      _startup?.cancel();
      showing.value = true;
    };
    _startup = Timer(
      cameraPeerStartup,
      () => _fail('no picture after ${cameraPeerStartup.inSeconds} s'),
    );
    try {
      final config = await cameras.rtcConfig(cameraId);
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
      pc.onTrack = (event) {
        if (_closed || event.track.kind != 'video') return;
        if (event.streams.isNotEmpty) renderer.srcObject = event.streams.first;
      };
      pc.onConnectionState = _onState;
      final offer = await pc.createOffer({});
      await pc.setLocalDescription(offer);
      await _gathered(pc);
      if (_closed) return;
      final local = await pc.getLocalDescription();
      final sdp = local?.sdp ?? offer.sdp ?? '';
      final mids = offerMids(sdp);
      final signal = await cameras.offer(cameraId, sdp, (candidate) {
        if (_closed) return;
        final ice = candidateFor(candidate, mids);
        if (ice == null) return;
        unawaited(pc.addCandidate(ice).catchError((Object _) {}));
      });
      _closeSignal = signal.close;
      if (_closed) {
        await signal.close();
        return;
      }
      await pc.setRemoteDescription(
        RTCSessionDescription(cleanAnswer(signal.answer), 'answer'),
      );
    } catch (e) {
      _fail('$e');
    }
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

  /// Waits for the ICE candidates to be gathered, at most 2.5 s, as the
  /// camera view does: the servers take the whole offer at once.
  Future<void> _gathered(RTCPeerConnection pc) async {
    if (pc.iceGatheringState ==
        RTCIceGatheringState.RTCIceGatheringStateComplete) {
      return;
    }
    final done = Completer<void>();
    pc.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !done.isCompleted) {
        done.complete();
      }
    };
    await done.future.timeout(
      const Duration(milliseconds: 2500),
      onTimeout: () {},
    );
  }

  void _onState(RTCPeerConnectionState state) {
    if (_closed) return;
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _fail('connection $state');
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _grace ??= Timer(_disconnectGrace, () {
          _grace = null;
          if (_pc?.connectionState ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            _fail('disconnected');
          }
        });
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _grace?.cancel();
        _grace = null;
      default:
    }
  }

  void _fail(String why) {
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
