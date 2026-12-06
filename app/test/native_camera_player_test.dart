import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/camera_grid_layout.dart';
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
        token: 'abc',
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
    },
  );

  test('codec names read as a person writes them', () {
    expect(codecLabel('video/H264'), 'H.264');
    expect(codecLabel('video/H265'), 'H.265');
    expect(codecLabel('video/VP8'), 'VP8');
    expect(codecLabel(null), 'unknown');
  });
}
