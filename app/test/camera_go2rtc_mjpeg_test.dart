import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/camera/camera_manager.dart';
import 'package:kiosk_satellite/managers/camera/kiosk_cameras.dart';
import 'package:kiosk_satellite/managers/camera/models.dart';
import 'package:kiosk_satellite/ui/camera_player/camera_stream.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_peer.dart';

/// A Go2RTC stream whose video is JPEG (issue #1864): Go2RTC refuses its
/// WebRTC offer, its HLS playlist comes back empty and `stream.mjpeg` is
/// the one way it plays.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // What Go2RTC 1.9.14 answered the reporter's offer with.
  const jpegRefusal =
      'streams: codecs not matched: video:JPEG => video:VP8, video:VP9, '
      'video:AV1, video:H264, audio:OPUS, audio:G722, audio:PCMU, '
      'audio:PCMA, audio:S16B, audio:S16L';
  const h265Refusal = 'streams: codecs not matched: video:H265 => video:H264';

  const go2rtc = CameraSource(
    id: 'cam',
    name: 'Cam',
    kind: 'go2rtc',
    serverId: 'srv',
    streamName: 'cam',
  );

  test('a Go2RTC camera has MJPEG as its last way to play', () {
    expect(go2rtc.playbackTransports(), ['webrtc', 'go2rtc-hls', 'mjpeg']);
    expect(go2rtc.playbackTransports(preferHls: true), [
      'go2rtc-hls',
      'webrtc',
      'mjpeg',
    ]);
    // A stream the server no longer lists is not asked for three ways.
    expect(go2rtc.copyWith(missing: true).playbackTransports(), ['webrtc']);
  });

  group('a refused offer', () {
    test('names JPEG when the stream has it', () {
      expect(refusalNamesJpeg(jpegRefusal), isTrue);
      expect(
        refusalNamesJpeg(
          'streams: codecs not matched: video:H265, video:JPEG, audio:AAC '
          '=> video:H264',
        ),
        isTrue,
      );
    });

    test('does not when the stream has other video', () {
      expect(refusalNamesJpeg(h265Refusal), isFalse);
      expect(refusalNamesJpeg('streams: dial tcp: i/o timeout'), isFalse);
      expect(refusalNamesJpeg(''), isFalse);
      // JPEG asked for is not JPEG had.
      expect(
        refusalNamesJpeg(
          'streams: codecs not matched: video:H264 => video:JPEG, video:RAW',
        ),
        isFalse,
      );
    });
  });

  test('a JPEG stream plays over MJPEG, with the server\'s login', () async {
    HttpOverrides.global = null;
    final jpeg = File(
      'test/fixtures/photo-orientation-6.jpg',
    ).readAsBytesSync();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final asked = <String>[];
    String? login;
    server.listen((request) async {
      asked.add('${request.uri}');
      login = request.headers.value(HttpHeaders.authorizationHeader);
      final response = request.response
        ..bufferOutput = false
        ..headers.contentType = ContentType.parse(
          'multipart/x-mixed-replace;boundary=frame',
        );
      response.add(ascii.encode('--frame\r\nContent-Type: image/jpeg\r\n\r\n'));
      response.add(jpeg);
      response.add(ascii.encode('\r\n'));
      await response.flush();
    });

    final cameras = _Cameras(go2rtc.playbackTransports())
      ..refusal = jpegRefusal
      ..mjpeg = (
        uri: Uri.parse(
          'http://127.0.0.1:${server.port}/api/stream.mjpeg?src=cam',
        ),
        authorization: 'Basic abc',
        allowInvalidCertificate: false,
      );
    final log = Logger();
    final played = Completer<void>();
    final stream = _Stream(cameras, log, onPlaying: played.complete);
    addTearDown(stream.dispose);
    stream.start();
    await played.future.timeout(const Duration(seconds: 10));

    expect(stream.live, isTrue);
    expect(stream.protocol, 'MJPEG');
    expect(stream.status, isNull);
    expect(stream.mjpeg!.frame.value!.width, greaterThan(0));
    expect(asked, ['/api/stream.mjpeg?src=cam']);
    expect(login, 'Basic abc');
    // Straight from the refused offer: Go2RTC's HLS was never asked for.
    expect(cameras.hlsAsked, 0);
    expect(cameras.offers, 1);
    final lines = [for (final entry in log.recent) entry.message];
    expect(lines, contains('cam: the stream is JPEG'));
    expect(lines, contains('cam: switching to MJPEG'));
    expect(lines.where((line) => line.contains('switching to HLS')), isEmpty);
  });

  test('a stream with no JPEG video moves on at once', () async {
    HttpOverrides.global = null;
    // Go2RTC answers `stream.mjpeg` for such a stream with 200 and nothing.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var asked = 0;
    server.listen((request) async {
      asked++;
      await request.response.close();
    });
    final cameras = _Cameras(const ['mjpeg', 'webrtc'])
      ..refusal = h265Refusal
      ..mjpeg = (
        uri: Uri.parse(
          'http://127.0.0.1:${server.port}/api/stream.mjpeg?src=cam',
        ),
        authorization: null,
        allowInvalidCertificate: false,
      );
    final log = Logger();
    final moved = log.stream.firstWhere(
      (entry) => entry.message == 'cam: switching to WebRTC',
    );
    final stream = _Stream(cameras, log);
    addTearDown(stream.dispose);
    stream.start();
    // The first failure moves on, where a stream that broke gets three
    // tries, the first of them two seconds later.
    await moved.timeout(const Duration(seconds: 1));
    expect(asked, 1);
    expect(stream.live, isFalse);
    final lines = [for (final entry in log.recent) entry.message];
    expect(lines, contains('cam: the server gave no MJPEG stream'));
    expect(
      lines.where((line) => line.contains('MJPEG stream failed')),
      isEmpty,
    );
  });

  test('MJPEG is asked for the moment the offer is refused', () {
    fakeAsync((async) {
      final cameras = _Cameras(go2rtc.playbackTransports())
        ..refusal = jpegRefusal
        ..clock = async;
      final stream = _Stream(cameras, Logger());
      stream.start();
      async.flushMicrotasks();
      // No wait: the server said which way works.
      expect(cameras.mjpegAskedAt, [Duration.zero]);
      expect(cameras.hlsAsked, 0);
      stream.dispose();
    });
  });

  test('a stream with no MJPEG to give is not asked in a loop', () {
    fakeAsync((async) {
      // The offer is refused for JPEG every time and the MJPEG stream is
      // never there: each round still waits, longer every time.
      final cameras = _Cameras(go2rtc.playbackTransports())
        ..refusal = jpegRefusal
        ..clock = async;
      final stream = _Stream(cameras, Logger());
      stream.start();
      async.elapse(const Duration(minutes: 2));
      expect(cameras.mjpegAskedAt.length, lessThan(12));
      expect(cameras.offers, lessThan(12));
      // The wait between two tries grew to its limit of thirty seconds.
      final asks = cameras.mjpegAskedAt;
      expect(asks.last - asks[asks.length - 2], const Duration(seconds: 30));
      stream.dispose();
    });
  });

  test('another refusal walks to HLS as before', () {
    fakeAsync((async) {
      final cameras = _Cameras(go2rtc.playbackTransports())
        ..refusal = h265Refusal
        ..clock = async;
      final stream = _Stream(cameras, Logger());
      stream.start();
      async.flushMicrotasks();
      expect(cameras.hlsAsked, 0);
      expect(cameras.mjpegAskedAt, isEmpty);
      // A refused offer moves to the next way after the first wait.
      async.elapse(const Duration(seconds: 2));
      expect(cameras.hlsAsked, 1);
      expect(cameras.mjpegAskedAt, isEmpty);
      stream.dispose();
    });
  });

  test('a camera with no MJPEG stays on WebRTC', () {
    fakeAsync((async) {
      // A WHEP endpoint answering with the same words has nothing else.
      final cameras = _Cameras(const ['webrtc'])
        ..refusal = jpegRefusal
        ..clock = async;
      final stream = _Stream(cameras, Logger());
      stream.start();
      async.elapse(const Duration(seconds: 10));
      expect(cameras.mjpegAskedAt, isEmpty);
      expect(cameras.offers, greaterThan(1));
      expect(stream.protocol, 'WebRTC');
      stream.dispose();
    });
  });
}

/// A camera stream whose WebRTC connection is Go2RTC refusing the offer.
class _Stream extends CameraStream {
  _Stream(_Cameras cameras, Logger log, {super.onPlaying})
    : _fake = cameras,
      super(
        cameras: cameras,
        log: log,
        cameraId: 'cam',
        fullscreen: false,
        snapshots: false,
      );

  final _Cameras _fake;

  @override
  CameraPeer newPeer(void Function(CameraPeerFailure failure) onFailed) =>
      _RefusedPeer(_fake, onFailed);
}

class _RefusedPeer extends CameraPeer {
  _RefusedPeer(this._fake, void Function(CameraPeerFailure) onFailed)
    : super(cameras: _fake, cameraId: 'cam', onFailed: onFailed);

  final _Cameras _fake;
  bool _closed = false;

  @override
  Future<void> start() async {
    await null;
    if (_closed) return;
    _fake.offers++;
    final error = CameraSignalingException(
      500,
      _fake.refusal,
      Uri.parse('http://go2rtc:1984/api/webrtc?src=cam'),
    );
    onFailed(CameraPeerFailure('signaling failed: $error', signaling: error));
  }

  @override
  Future<void> close() async {
    _closed = true;
  }
}

class _Cameras implements KioskCameras {
  _Cameras(this.modes);

  final List<String> modes;
  String refusal = '';
  CameraMjpegTarget? mjpeg;
  FakeAsync? clock;

  int offers = 0;
  int hlsAsked = 0;
  final mjpegAskedAt = <Duration>[];

  @override
  List<({String id, String name})> get list => const [(id: 'cam', name: 'Cam')];

  @override
  String? sourceOf(String id) => 'go2rtc:http://go2rtc:1984/cam';

  @override
  List<String> transports(String id) => modes;

  @override
  Future<Map<String, Object?>?> rtcConfig(String id) async => null;

  @override
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  }) async => (answer: '', close: () async {});

  @override
  Future<String?> hlsUrl(String id) async => null;

  @override
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false}) async {
    hlsAsked++;
    return null;
  }

  @override
  void releaseGo2rtcHls(String url) {}

  @override
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false}) {
    mjpegAskedAt.add(clock?.elapsed ?? Duration.zero);
    return mjpeg;
  }

  @override
  Future<String?> snapshotUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  bool get allowH265 => false;
}
