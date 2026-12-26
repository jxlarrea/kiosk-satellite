import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/ui/camera_player/webrtc_error_log.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_peer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> lines(Logger log) => [
    for (final e in log.recent) '${e.level.name} ${e.message}',
  ];

  test('an exception is logged without its stack trace', () {
    final log = Logger();
    WebRtcErrorLog(log)
      ..add('initDecode failed')
      ..add('android.media.MediaCodec\$CodecException: Error 0x80001000')
      ..add(
        'android.media.MediaCodec\$CodecException: Error 0x80001000\n'
        '\tat android.media.MediaCodec.native_configure(Native Method)\n',
      );
    expect(lines(log), [
      'debug WebRTC library: initDecode failed',
      'debug WebRTC library: '
          'android.media.MediaCodec\$CodecException: Error 0x80001000',
    ]);
  });

  test('an error that comes with every frame is logged once a minute', () {
    final log = Logger();
    var now = DateTime(2026, 12, 26, 12);
    final errors = WebRtcErrorLog(log, now: () => now);
    for (var i = 0; i < 100; i++) {
      errors.add('decode() - no HW buffers available');
    }
    expect(log.recent, hasLength(1));
    now = now.add(const Duration(minutes: 1));
    errors.add('decode() - no HW buffers available');
    expect(log.recent, hasLength(2));
  });

  test('different errors stop at the limit for the minute', () {
    final log = Logger();
    final errors = WebRtcErrorLog(
      log,
      perMinute: 5,
      now: () => DateTime(2026, 12, 26, 12),
    );
    for (var i = 0; i < 50; i++) {
      errors.add('error $i');
    }
    expect(log.recent, hasLength(5));
  });

  test('errors from the plugin reach the log once', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('FlutterWebRTC.Event');
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final log = Logger();
    // Every camera that connects asks.
    WebRtcErrorLog.listen(log);
    WebRtcErrorLog.listen(log);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeSuccessEnvelope({
        'event': 'onLogData',
        'data': 'initDecode failed',
      }),
      (_) {},
    );
    await pumpEventQueue();
    expect(lines(log), ['debug WebRTC library: initDecode failed']);
  });

  test('a decoder standing in for the hardware one is told apart', () {
    expect(
      isDecoderFallback(
        'c2.android.avc.decoder (fallback from: OMX.MTK.VIDEO.DECODER.AVC)',
      ),
      isTrue,
    );
    expect(isDecoderFallback('OMX.MTK.VIDEO.DECODER.AVC'), isFalse);
    // The device has no other: nothing fell back.
    expect(isDecoderFallback('c2.android.avc.decoder'), isFalse);
    expect(isDecoderFallback(''), isFalse);
  });
}
