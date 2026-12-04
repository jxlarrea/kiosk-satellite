import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/device/logcat.dart';

String bufferLine(
  int slot, {
  String time = '12:03:11.233',
  String priority = 'W',
  String process = '21719',
  String surface = 'MediaCodec.release',
  String queue = '54d700000031',
  String operation = 'detachBuffer',
  String state = 'FREE',
}) =>
    '09-20 $time $priority/BufferQueueProducer($process): '
    '[$surface](id:$queue,api:3,p:$process,c:$process) '
    '$operation: slot $slot is not owned by the producer (state = $state)';

Future<List<String>> compact(List<String> lines) =>
    compactLogcat(Stream.fromIterable(lines)).toList();

/// What a HAL1 camera logs for one stop and restart of its analysis stream,
/// [second] seconds into the minute: Android's compatibility layer and
/// CameraX, as an Android 7.1 emulator printed them. [listener] is the
/// request listener's object ID, a new one on every restart.
List<String> streamCycle(int second, {String listener = '74d8c71'}) {
  final at = '12-03 19:48:${second.toString().padLeft(2, '0')}';
  const analysis =
      'androidx.camera.core.ImageAnalysis-47d47f63-af29-4a50-bacd-5b0151fc3d8c';
  const capture =
      'androidx.camera.core.ImageCapture-a5780524-572f-4f9c-ac49-3a3ff5270f26';
  const callback =
      'androidx.camera.camera2.internal.CameraBurstCaptureCallback';
  const request = 'androidx.media3.common.FlagSet\$Builder@82f4910';
  return [
    '$at.117 D/Camera2CameraImpl( 3089): {Camera@c5305f[id=0]} '
        'Use case $analysis ACTIVE',
    '$at.117 D/UseCaseAttachState( 3089): Active and attached use case: '
        '[$capture, $analysis] for camera: 0',
    '$at.117 D/CaptureSession( 3089): '
        'Attempting to submit CaptureRequest after setting',
    '$at.117 D/CaptureSession( 3089): Issuing request for session.',
    '$at.117 D/Camera2CaptureRequestBu( 3089): createCaptureRequest',
    '$at.117 D/Camera2CaptureRequestBu( 3089): '
        'applyAeFpsRange: expectedFrameRateRange = [0, 0]',
    '$at.117 D/Camera2CaptureRequestBu( 3089): '
        'applyVideoStabilization: mode = null',
    '$at.117 D/RequestMonitor( 3089): RequestListener $callback@$listener '
        'monitoring $request',
    '$at.117 I/RequestQueue( 3089): Repeating capture request set.',
    '$at.117 W/LegacyRequestMapper( 3089): convertRequestMetadata - '
        'control.awbRegions setting is not supported, ignoring value',
    '$at.117 W/LegacyRequestMapper( 3089): convertRequestToMetadata - '
        'Ignoring android.lens.focusDistance false, only 0.0f is supported',
    '$at.145 I/CameraDeviceState( 3089): '
        'Legacy camera service transitioning to state CAPTURING',
    '$at.145 D/RequestMonitor( 3089): RequestListener $callback@$listener '
        'done $request',
    '$at.146 D/Camera2CameraImpl( 3089): {Camera@c5305f[id=0]} '
        'Use case $analysis INACTIVE',
    '$at.146 D/UseCaseAttachState( 3089): Active and attached use case: '
        '[$capture] for camera: 0',
    '$at.146 D/CaptureSession( 3089): '
        'Attempting to submit CaptureRequest after setting',
    '$at.146 D/CaptureSession( 3089): '
        'Skipping issueRepeatingCaptureRequests for no surface.',
    '$at.146 I/RequestQueue( 3089): Repeating capture request cancelled.',
    '$at.187 I/CameraDeviceState( 3089): '
        'Legacy camera service transitioning to state IDLE',
    '$at.187 D/CaptureSession( 3089): CameraCaptureSession.onReady() OPENED',
  ];
}

void main() {
  test(
    'a decoder cleanup burst retains one warning and its total count',
    () async {
      final lines = [for (var slot = 10; slot < 64; slot++) bufferLine(slot)];
      expect(await compact(lines), [
        '${lines.first} [54 similar buffer cleanup messages]',
      ]);
    },
  );

  test('temporary ImageReader cleanup groups across milliseconds', () async {
    final first = bufferLine(13, surface: 'ImageReader-1x1f22u256m2-21719-1');
    expect(
      await compact([
        first,
        bufferLine(
          14,
          surface: 'ImageReader-1x1f22u256m2-21719-1',
          time: '12:03:11.234',
        ),
      ]),
      ['$first [2 similar buffer cleanup messages]'],
    );
  });

  test('cancellation errors retain their severity and operation', () async {
    final warning = bufferLine(63);
    final error = bufferLine(6, priority: 'E', operation: 'cancelBuffer');
    expect(
      await compact([
        warning,
        error,
        bufferLine(7, priority: 'E', operation: 'cancelBuffer'),
      ]),
      [warning, '$error [2 similar buffer cleanup messages]'],
    );
  });

  test('other surfaces and non-FREE states remain verbatim', () async {
    final lines = [
      for (final surface in [
        'SurfaceView',
        'ImageReader-640x480f23m4-21719-39',
        'ImageReader-1x10f22u256m2-21719-1',
      ])
        for (var slot = 0; slot < 2; slot++) bufferLine(slot, surface: surface),
      for (final state in ['ACQUIRED', 'QUEUED', 'DEQUEUED'])
        for (var slot = 0; slot < 2; slot++) bufferLine(slot, state: state),
      '09-20 12:03:11.233 E/BufferQueueProducer(21719): '
          '[MediaCodec.release] queueBuffer: BufferQueue has been abandoned',
    ];
    expect(await compact(lines), lines);
  });

  test(
    'distinct releases and intervening diagnostics remain separate',
    () async {
      final lines = [
        bufferLine(1),
        bufferLine(2, time: '12:03:12.233'),
        bufferLine(3, time: '12:03:12.233', queue: '54d700000032'),
        bufferLine(4, time: '12:03:12.233', process: '21720'),
        '09-20 12:03:12.234 W/cr_MediaCodecBridge(21719): Codec released',
        bufferLine(5, time: '12:03:12.233', process: '21720'),
      ];
      expect(await compact(lines), lines);
    },
  );

  test('crash traces and unrelated messages survive a cleanup burst', () async {
    final crash = [
      '09-20 12:03:11.234 E/AndroidRuntime(21719): FATAL EXCEPTION: main',
      'java.lang.IllegalStateException: codec failed',
      '    at example.Player.release(Player.java:42)',
      '',
      '09-20 12:05:15.951 W/kiosk_satellite(21719): Missing inline cache',
    ];
    expect(await compact([bufferLine(1), bufferLine(2), ...crash]), [
      '${bufferLine(1)} [2 similar buffer cleanup messages]',
      ...crash,
    ]);
  });

  test('a camera stream that stops and restarts keeps one of each line and '
      'a count', () async {
    final lines = [
      for (var s = 10; s < 40; s++) ...streamCycle(s, listener: '${s}a'),
    ];
    expect(await compact(lines), [
      ...streamCycle(10, listener: '10a'),
      '${lines.last} [580 similar camera stream messages]',
    ]);
  });

  test('another message between the stops ends the count there', () async {
    const other = '12-03 19:48:12.000 I/CameraMotion( 3089): camera bound';
    expect(
      await compact([
        ...streamCycle(10),
        ...streamCycle(11),
        other,
        ...streamCycle(13),
        streamCycle(14).first,
      ]),
      [
        ...streamCycle(10),
        '${streamCycle(11).last} [20 similar camera stream messages]',
        other,
        '${streamCycle(14).first} [21 similar camera stream messages]',
      ],
    );
  });

  test('a new warning from the camera layer shows among the repeats', () async {
    const torch =
        '12-03 19:48:11.900 W/LegacyRequestMapper( 3089): mapAeAndFlashMode - '
        'Ignore flash.mode == TORCH;camera does not support it';
    expect(
      await compact([...streamCycle(10), ...streamCycle(11), torch, torch]),
      [
        ...streamCycle(10),
        '${streamCycle(11).last} [20 similar camera stream messages]',
        torch,
        torch,
      ],
    );
  });

  test('errors and other states of the camera layer stay as they are', () async {
    final lines = [
      for (var i = 0; i < 2; i++) ...[
        '12-03 19:48:10.100 I/CameraDeviceState( 3089): '
            'Legacy camera service transitioning to state CONFIGURING',
        '12-03 19:48:10.200 E/CameraDeviceState( 3089): '
            'Cannot call idle while in state: 0',
        '12-03 19:48:10.300 I/CameraDeviceState( 3089): '
            'Legacy camera service transitioning to state ERROR',
        '12-03 19:48:10.400 E/RequestQueue( 3089): '
            'cancel failed: no repeating request exists.',
        '12-03 19:48:10.500 D/CaptureSession( 3089): Issuing capture request.',
        '12-03 19:48:10.600 D/Camera2CameraImpl( 3089): {Camera@c5305f[id=0]} '
            'Transitioning camera internal state: OPENED --> CLOSING',
      ],
    ];
    expect(await compact([...streamCycle(9), ...lines]), [
      ...streamCycle(9),
      ...lines,
    ]);
  });

  test('a camera without the compatibility layer keeps every line', () async {
    final lines = [
      for (var s = 10; s < 13; s++)
        for (final line in streamCycle(s))
          if (!line.contains('RequestQueue') &&
              !line.contains('CameraDeviceState') &&
              !line.contains('LegacyRequestMapper'))
            line,
    ];
    expect(await compact(lines), lines);
  });

  test('empty logs and isolated warnings remain unchanged', () async {
    expect(await compact([]), isEmpty);
    expect(await compact([bufferLine(1)]), [bufferLine(1)]);
  });
}
