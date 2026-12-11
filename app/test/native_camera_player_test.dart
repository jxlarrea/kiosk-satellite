import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size, instantiateImageCodec;

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/camera/camera_manager.dart';
import 'package:kiosk_satellite/ui/camera_grid_layout.dart';
import 'package:kiosk_satellite/ui/camera_player/native_camera_player.dart';
import 'package:kiosk_satellite/ui/camera_player/mjpeg_stream.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_peer.dart';

/// The native camera view: the grid it lays tiles on, the MJPEG pictures
/// it cuts out of Home Assistant's stream and the codec names it logs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('grid layout', () {
    test('every grid size places every slot, without overlap', () {
      for (var slots = 1; slots <= 12; slots++) {
        for (final portrait in [false, true]) {
          final layout = CameraGridLayout(slots, portrait: portrait);
          expect(layout.tiles.length, slots, reason: '$slots slots');
          final taken = <(int, int)>{};
          for (final (column, row, columnSpan, rowSpan) in layout.tiles) {
            expect(column + columnSpan, lessThanOrEqualTo(layout.columns));
            expect(row + rowSpan, lessThanOrEqualTo(layout.rows));
            for (var c = column; c < column + columnSpan; c++) {
              for (var r = row; r < row + rowSpan; r++) {
                expect(taken.add((c, r)), isTrue, reason: '$slots at $c,$r');
              }
            }
          }
        }
      }
    });

    test('portrait is the landscape layout transposed', () {
      final wide = CameraGridLayout(5);
      final tall = CameraGridLayout(5, portrait: true);
      expect((tall.columns, tall.rows), (wide.rows, wide.columns));
      for (var i = 0; i < 5; i++) {
        final (c, r, cs, rs) = wide.tiles[i];
        expect(tall.tiles[i], (r, c, rs, cs));
      }
    });

    test('cameras fill the largest slots first', () {
      // 10 slots: two large tiles at slots 0 and 5.
      expect(CameraGridLayout(10).priority.take(2), [0, 5]);
      expect(CameraGridLayout(4).priority, [0, 1, 2, 3]);
    });

    test('a grid past 12 falls back to a square one', () {
      final layout = CameraGridLayout(14);
      expect((layout.columns, layout.rows), (4, 4));
      expect(layout.tiles.length, 14);
    });
  });

  group('MJPEG', () {
    final jpeg = File(
      'test/fixtures/photo-orientation-6.jpg',
    ).readAsBytesSync();

    List<int> part(List<int> picture) => [
      ...ascii.encode(
        '--frame\r\nContent-Type: image/jpeg\r\n'
        'Content-Length: ${picture.length}\r\n\r\n',
      ),
      ...picture,
      ...ascii.encode('\r\n'),
    ];

    test('cuts whole pictures out of a multipart stream', () {
      final buffer = MjpegBuffer()..add([...part(jpeg), ...part(jpeg)]);
      final first = takeJpeg(buffer);
      final second = takeJpeg(buffer);
      expect(first, jpeg);
      expect(second, jpeg);
      expect(takeJpeg(buffer), isNull);
    });

    test('waits for the rest of a picture split across chunks', () {
      final bytes = part(jpeg);
      final buffer = MjpegBuffer();
      final half = bytes.length ~/ 2;
      buffer.add(bytes.sublist(0, half));
      expect(takeJpeg(buffer), isNull);
      buffer.add(bytes.sublist(half));
      expect(takeJpeg(buffer), jpeg);
    });

    test('takes the picture byte by byte as well', () {
      final buffer = MjpegBuffer();
      Uint8List? got;
      for (final byte in part(jpeg)) {
        buffer.add([byte]);
        got ??= takeJpeg(buffer);
      }
      expect(got, jpeg);
    });

    test('pictures larger than the buffer arrive whole, chunk after chunk', () {
      // Coded data long enough to make the buffer grow and move what it
      // holds, with every byte that needs care in it: stuffed 0xFF, restart
      // markers and fill bytes.
      final coded = <int>[
        for (var i = 0; i < 90000; i++)
          ...switch (i % 7) {
            0 => [0xFF, 0x00],
            3 => [0xFF, 0xD0 + i % 8],
            5 => [0xFF, 0xFF, 0x00],
            _ => [i & 0x7F],
          },
      ];
      final picture = Uint8List.fromList([
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x01, 0x02, //
        0xFF, 0xDA, 0x00, 0x02, ...coded, 0xFF, 0xD9,
      ]);
      final stream = [...part(picture), ...part(picture), ...part(jpeg)];
      for (final size in [1, 7, 4096, 65536, 100000]) {
        final buffer = MjpegBuffer();
        final got = <Uint8List>[];
        for (var at = 0; at < stream.length; at += size) {
          buffer.add(stream.sublist(at, (at + size).clamp(0, stream.length)));
          while (true) {
            final next = takeJpeg(buffer);
            if (next == null) break;
            got.add(next);
          }
        }
        expect(got, [picture, picture, jpeg], reason: 'chunks of $size');
      }
    });

    test('a thumbnail inside a picture is not its end', () {
      // A picture whose APP1 segment carries a whole small JPEG.
      final inner = [0xFF, 0xD8, 0xFF, 0xD9];
      final app1 = [0xFF, 0xE1, 0x00, 2 + inner.length, ...inner];
      final picture = [
        0xFF, 0xD8, ...app1, //
        0xFF, 0xDA, 0x00, 0x02, 0x11, 0xFF, 0x00, 0x22, 0xFF, 0xD0, 0x33,
        0xFF, 0xD9,
      ];
      final buffer = MjpegBuffer()..add(part(picture));
      expect(takeJpeg(buffer), picture);
    });

    test('a picture with bytes between its segments is still a picture', () {
      // Some cameras pad their segments. Decoders pass over the padding.
      final first = 4 + ((jpeg[4] << 8) | jpeg[5]);
      final padded = Uint8List.fromList([
        ...jpeg.sublist(0, first),
        0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, //
        ...jpeg.sublist(first),
      ]);
      final stream = [...part(padded), ...part(jpeg), ...part(padded)];
      for (final size in [1, 5, stream.length]) {
        final buffer = MjpegBuffer();
        final got = <Uint8List>[];
        for (var at = 0; at < stream.length; at += size) {
          buffer.add(stream.sublist(at, (at + size).clamp(0, stream.length)));
          while (true) {
            final next = takeJpeg(buffer);
            if (next == null) break;
            got.add(next);
          }
        }
        expect(got, [padded, jpeg, padded], reason: 'chunks of $size');
      }
    });

    test('a picture with such bytes decodes', () async {
      final first = 4 + ((jpeg[4] << 8) | jpeg[5]);
      final padded = Uint8List.fromList([
        ...jpeg.sublist(0, first),
        0x00, 0x00, 0x00, //
        ...jpeg.sublist(first),
      ]);
      final codec = await instantiateImageCodec(padded);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(0));
      frame.image.dispose();
      codec.dispose();
    });

    test('bytes that only start like a picture are passed', () {
      final buffer = MjpegBuffer()
        ..add([0xFF, 0xD8, 0x00, 0x41, ...part(jpeg)]);
      expect(takeJpeg(buffer), jpeg);
    });
  });

  group('MJPEG decode size', () {
    test('a picture is decoded whole where it shows at its own size', () {
      expect(mjpegDecodeSize(640, 360, null, cover: false), isNull);
      expect(
        mjpegDecodeSize(640, 360, const Size(640, 360), cover: false),
        isNull,
      );
      expect(
        mjpegDecodeSize(640, 360, const Size(1280, 800), cover: false),
        isNull,
      );
      expect(mjpegDecodeSize(640, 360, Size.infinite, cover: false), isNull);
      expect(mjpegDecodeSize(640, 360, Size.zero, cover: false), isNull);
    });

    test('a large picture is decoded at the eighth that fills its tile', () {
      // 4K in a 640 by 400 tile: 640 / 3840 is a sixth, so two eighths.
      expect(mjpegDecodeSize(3840, 2160, const Size(640, 400), cover: false), (
        width: 960,
        height: 540,
      ));
      // Covering the tile takes the larger of the two scales.
      expect(mjpegDecodeSize(3840, 2160, const Size(640, 400), cover: true), (
        width: 960,
        height: 540,
      ));
      expect(mjpegDecodeSize(3840, 2160, const Size(400, 640), cover: true), (
        width: 1440,
        height: 810,
      ));
      // Never smaller than an eighth, and odd sizes round up as the
      // decoder does.
      expect(mjpegDecodeSize(3841, 2161, const Size(10, 10), cover: false), (
        width: 481,
        height: 271,
      ));
    });
  });

  test('ICE gathering waits only for what the ICE servers can give', () {
    expect(iceWants(null), isEmpty);
    expect(
      iceWants([
        {'urls': 'stun:stun.home-assistant.io:3478'},
      ]),
      {'srflx'},
    );
    expect(
      iceWants([
        {
          'urls': ['turn:turn.example.com:3478?transport=udp'],
          'username': 'u',
          'credential': 'p',
        },
      ]),
      {'srflx', 'relay'},
    );
  });

  test('camera sound never changes the audio mode, focus or route', () {
    // flutter_webrtc switches the audio mode to a call and takes audio focus
    // when a remote sound track arrives, unless it is told not to before
    // anything starts. The wake word and echo cancellation depend on it.
    final app = File(
      'android/app/src/main/kotlin/me/jxl/kiosk_satellite/KioskApplication.kt',
    ).readAsStringSync();
    expect(
      app,
      contains('AudioSwitchManager.setAudioSessionManagementEnabled(false)'),
    );
    // Its playback goes out as media, not as a call, and that is set up
    // before the first call into the library.
    final peer = File(
      'lib/ui/native_dashboard/camera_peer.dart',
    ).readAsStringSync();
    expect(peer, contains("'androidAudioAttributesUsageType': 'media'"));
    final start = RegExp(
      r'Future<void> start\(\) async \{(.*?)\n  \}',
      dotAll: true,
    ).firstMatch(peer)?.group(1);
    expect(start, isNotNull);
    expect(
      start!.indexOf('await cameraWebRtcReady();'),
      lessThan(start.indexOf('await renderer.initialize();')),
    );
  });

  test(
    'the MJPEG stream shows pictures fetched with the bearer token',
    () async {
      HttpOverrides.global = null;
      final jpeg = File(
        'test/fixtures/photo-orientation-6.jpg',
      ).readAsBytesSync();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      String? token;
      server.listen((request) async {
        token = request.headers.value(HttpHeaders.authorizationHeader);
        final response = request.response
          ..bufferOutput = false
          ..headers.contentType = ContentType.parse(
            'multipart/x-mixed-replace;boundary=frame',
          );
        response.add(
          ascii.encode('--frame\r\nContent-Type: image/jpeg\r\n\r\n'),
        );
        response.add(jpeg);
        response.add(ascii.encode('\r\n'));
        await response.flush();
      });
      final failed = <String>[];
      final stream = MjpegStream(
        uri: Uri.parse(
          'http://127.0.0.1:${server.port}/api/camera_proxy_stream/x',
        ),
        authorization: 'Bearer abc',
        onFailed: failed.add,
      );
      addTearDown(stream.close);
      final first = Completer<void>();
      stream.frame.addListener(() {
        if (stream.frame.value != null && !first.isCompleted) first.complete();
      });
      await stream.start();
      await first.future.timeout(const Duration(seconds: 10));
      expect(token, 'Bearer abc');
      expect(stream.frame.value!.width, greaterThan(0));
      expect(failed, isEmpty);
      // The camera's own size is known whatever size it is decoded at.
      expect(stream.sourceSize!.width, greaterThan(0));
    },
  );

  test('an answer without video for this device is told apart', () {
    String answer(String video, {String audio = 'a=sendonly'}) => [
      'v=0',
      'o=- 1 1 IN IP4 0.0.0.0',
      's=go2rtc',
      't=0 0',
      video,
      'c=IN IP4 0.0.0.0',
      'a=mid:0',
      'm=audio 9 UDP/TLS/RTP/SAVPF 111',
      'a=mid:1',
      audio,
      '',
    ].join('\r\n');
    expect(
      answerSendsVideo(answer('m=video 9 UDP/TLS/RTP/SAVPF 100\r\na=sendonly')),
      isTrue,
    );
    // Go2RTC, asked for H.264 of an H.265 camera along with its sound.
    expect(
      answerSendsVideo(answer('m=video 9 UDP/TLS/RTP/SAVPF 100\r\na=inactive')),
      isFalse,
    );
    expect(
      answerSendsVideo(answer('m=video 0 UDP/TLS/RTP/SAVPF 100')),
      isFalse,
    );
    expect(answerSendsVideo('v=0\r\nm=audio 9 RTP/AVP 0\r\n'), isFalse);
    // Sound that is inactive says nothing about the video before it.
    expect(
      answerSendsVideo(
        answer(
          'm=video 9 UDP/TLS/RTP/SAVPF 100\r\na=sendonly',
          audio: 'a=inactive',
        ),
      ),
      isTrue,
    );
    // Video as the last section.
    expect(
      answerSendsVideo('v=0\nm=audio 9 RTP/AVP 0\nm=video 9 RTP/AVP 96\n'),
      isTrue,
    );
  });

  group('a connection with no picture in time', () {
    test('is waiting for a keyframe while no frame could be put together', () {
      // What a tester's log showed: 4098 packets in ten seconds and
      // libwebrtc dropping every frame for want of a keyframe.
      expect(
        cameraStartupVerdict(packets: 4098, received: 0, frames: 0),
        CameraStartupVerdict.awaitingKeyframe,
      );
    });

    test('is not waited out when packets are lost on the way', () {
      // The same tester's stream: 2% of its packets lost, so no keyframe
      // came through whole.
      expect(
        cameraStartupVerdict(packets: 4098, lost: 82, received: 0, frames: 0),
        CameraStartupVerdict.losingPackets,
      );
      // One in two hundred is the line. A stray lost packet is not it.
      expect(
        cameraStartupVerdict(packets: 4000, lost: 20, received: 0, frames: 0),
        CameraStartupVerdict.losingPackets,
      );
      expect(
        cameraStartupVerdict(packets: 4000, lost: 3, received: 0, frames: 0),
        CameraStartupVerdict.awaitingKeyframe,
      );
      // Frames the decoder took and could not decode say more than loss.
      expect(
        cameraStartupVerdict(packets: 4098, lost: 82, received: 9, frames: 0),
        CameraStartupVerdict.undecodable,
      );
    });

    test('cannot be decoded when whole frames reached the decoder', () {
      expect(
        cameraStartupVerdict(packets: 4098, received: 120, frames: 0),
        CameraStartupVerdict.undecodable,
      );
    });

    test('has no picture when nothing arrives', () {
      expect(
        cameraStartupVerdict(packets: 0, received: 0, frames: 0),
        CameraStartupVerdict.noPicture,
      );
    });

    test('waits longer for a keyframe than for a first packet', () {
      expect(cameraPeerKeyframeWait, greaterThan(cameraPeerStartup));
    });
  });

  group('the full screen stream', () {
    const single = '${CameraManager.singleViewPrefix}cam1';

    test('plays for the camera expanded from a grid', () {
      expect(
        NativeCameraPlayer.playsFullscreen(
          viewId: 'default',
          cameraId: 'cam1',
          focus: 'cam1',
        ),
        isTrue,
      );
      expect(
        NativeCameraPlayer.playsFullscreen(
          viewId: 'default',
          cameraId: 'cam2',
          focus: 'cam1',
        ),
        isFalse,
      );
      expect(
        NativeCameraPlayer.playsFullscreen(
          viewId: 'default',
          cameraId: 'cam1',
          focus: null,
        ),
        isFalse,
      );
    });

    test('plays for the camera a dashboard card opened full screen', () {
      expect(
        NativeCameraPlayer.playsFullscreen(
          viewId: single,
          cameraId: 'cam1',
          focus: null,
        ),
        isTrue,
      );
    });
  });

  test('codec names read as a person writes them', () {
    expect(codecLabel('video/H264'), 'H.264');
    expect(codecLabel('video/H265'), 'H.265');
    expect(codecLabel('video/VP8'), 'VP8');
    expect(codecLabel(null), 'unknown');
  });
}
