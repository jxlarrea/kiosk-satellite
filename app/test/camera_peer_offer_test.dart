import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/camera/kiosk_cameras.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_peer.dart';

/// The platform side of the WebRTC library: it notes what a peer
/// connection is asked to receive, in the order asked, and which tracks
/// are switched off. It gathers a host and a STUN candidate right after the
/// offer is set, so a connection does not wait long for them.
class _Platform {
  /// `audio` and `video` for a transceiver, `channel <label>` for a data
  /// channel.
  final asked = <String>[];

  /// The tracks disabled, by kind.
  final silenced = <String>[];

  /// What the peer connection was made with.
  Map<Object?, Object?>? configuration;

  /// Whether the camera's answer was taken.
  bool answered = false;

  /// The peer connections released for good.
  final disposed = <String>[];

  static const _method = MethodChannel('FlutterWebRTC.Method');
  static const _events = [
    'FlutterWebRTC/Texture1',
    'FlutterWebRTC/peerConnectionEventpc',
    'FlutterWebRTC/dataChannelEventpcdc',
  ];

  static const _parameters = {
    'transactionId': '',
    'encodings': <Object?>[],
    'headerExtensions': <Object?>[],
    'codecs': <Object?>[],
    'rtcp': {'cname': '', 'reducedSize': false},
  };

  Map<String, Object?> _receiver(String kind) => {
    'receiverId': 'receiver-$kind',
    'track': {'id': kind, 'label': kind, 'kind': kind, 'enabled': true},
    'rtpParameters': _parameters,
  };

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in _events) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    messenger.setMockMethodCallHandler(_method, (call) async {
      final args = call.arguments is Map ? call.arguments as Map : const {};
      switch (call.method) {
        case 'createVideoRenderer':
          return {'textureId': 1};
        case 'createPeerConnection':
          configuration = args['configuration'] as Map?;
          return {'peerConnectionId': 'pc'};
        case 'addTransceiver':
          final kind = args['mediaType'] as String;
          asked.add(kind);
          return {
            'transceiverId': 'transceiver-$kind',
            'direction': 'recvonly',
            'mid': '',
            'sender': {
              'senderId': 'sender-$kind',
              'track': <Object?, Object?>{},
              'rtpParameters': _parameters,
              'ownsTrack': false,
            },
            'receiver': _receiver(kind),
          };
        case 'createDataChannel':
          asked.add('channel ${args['label']}');
          return {'id': 1, 'label': args['label'], 'flutterId': 'dc'};
        case 'createOffer' || 'getLocalDescription':
          return {'sdp': 'the offer', 'type': 'offer'};
        case 'setLocalDescription':
          // Once the peer waits for them, as a device gathers them.
          Timer(const Duration(milliseconds: 20), () {
            for (final kind in const ['host', 'srflx']) {
              messenger.handlePlatformMessage(
                _events[1],
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'event': 'onCandidate',
                  'candidate': {
                    'candidate':
                        'candidate:1 1 udp 1 192.0.2.1 50000 typ $kind',
                    'sdpMid': '0',
                    'sdpMLineIndex': 0,
                  },
                }),
                (_) {},
              );
            }
          });
        case 'setRemoteDescription':
          answered = true;
        case 'peerConnectionDispose':
          disposed.add('${args['peerConnectionId']}');
        case 'getReceivers':
          return {
            'receivers': [
              for (final kind in asked)
                if (!kind.startsWith('channel')) _receiver(kind),
            ],
          };
        case 'mediaStreamTrackSetEnable':
          if (args['enabled'] == false) silenced.add('${args['trackId']}');
      }
      return null;
    });
  }

  void remove() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in _events) {
      messenger.setMockMethodCallHandler(MethodChannel(name), null);
    }
    messenger.setMockMethodCallHandler(_method, null);
  }
}

/// One camera that answers every offer with its picture and its sound.
class _Cameras implements KioskCameras {
  _Cameras(this.config);

  final Map<String, Object?>? config;
  final offers = <String>[];

  @override
  List<({String id, String name})> get list => const [(id: 'cam', name: 'Cam')];

  @override
  String? sourceOf(String id) => 'ha:camera.cam';

  @override
  List<String> transports(String id) => const ['webrtc'];

  @override
  Future<Map<String, Object?>?> rtcConfig(String id) async => config;

  @override
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  }) async {
    offers.add(offer);
    return (
      answer:
          'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=sendonly\r\n'
          'm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=sendonly\r\n'
          'm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\n',
      close: () async {},
    );
  }

  @override
  Future<String?> hlsUrl(String id) async => null;

  @override
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  void releaseGo2rtcHls(String url) {}

  @override
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false}) => null;

  @override
  Future<String?> snapshotUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  bool get allowH265 => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Platform platform;

  setUp(() => platform = _Platform()..install());
  tearDown(() => platform.remove());

  /// Connects a camera with [config], up to its answer taken.
  Future<void> connect(
    Map<String, Object?>? config, {
    required bool audio,
  }) async {
    final cameras = _Cameras(config);
    final failures = <CameraPeerFailure>[];
    final peer = CameraPeer(
      cameras: cameras,
      cameraId: 'cam',
      audio: audio,
      onFailed: failures.add,
    );
    unawaited(peer.start());
    final waited = Stopwatch()..start();
    while (!platform.answered && waited.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    // What follows the answer runs with no wait in it.
    await pumpEventQueue();
    expect(failures, isEmpty);
    expect(cameras.offers, ['the offer']);
    expect(platform.answered, isTrue);
    platform.answered = false;
    await peer.close();
  }

  const nest = <String, Object?>{
    'iceServers': [
      {'urls': 'stun:stun.example:3478'},
    ],
    'dataChannel': 'dataSendChannel',
  };

  test('a camera that names a data channel is offered sound, picture and '
      'the channel, in that order', () async {
    await connect(nest, audio: false);
    expect(platform.asked, ['audio', 'video', 'channel dataSendChannel']);
    // The name is for the offer, not for the peer connection.
    expect(platform.configuration, {
      'sdpSemantics': 'unified-plan',
      'iceServers': nest['iceServers'],
    });
  });

  test('its sound stays silent unless the camera plays with sound', () async {
    await connect(nest, audio: false);
    expect(platform.silenced, ['audio']);
  });

  test('with sound, the same offer and the sound plays', () async {
    await connect(nest, audio: true);
    expect(platform.asked, ['audio', 'video', 'channel dataSendChannel']);
    expect(platform.silenced, isEmpty);
  });

  test('a camera that names none keeps its offer', () async {
    await connect(const {'iceServers': <Object?>[]}, audio: false);
    expect(platform.asked, ['video']);
    expect(platform.silenced, isEmpty);
    platform.asked.clear();
    await connect(null, audio: true);
    expect(platform.asked, ['video', 'audio']);
    expect(platform.silenced, isEmpty);
  });

  test('a closed connection is released, not only closed', () async {
    // A peer connection that is closed and not disposed stays with the
    // platform for as long as the app runs, with what it allocated.
    await connect(null, audio: false);
    expect(platform.disposed, ['pc']);
  });

  test('the data channel a configuration names', () {
    expect(cameraDataChannel(null), isNull);
    expect(cameraDataChannel(const {'iceServers': <Object?>[]}), isNull);
    expect(cameraDataChannel(const {'dataChannel': ''}), isNull);
    expect(cameraDataChannel(const {'dataChannel': true}), isNull);
    expect(cameraDataChannel(nest), 'dataSendChannel');
  });
}
