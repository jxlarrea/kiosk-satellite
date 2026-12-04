// Android can report every unused buffer slot while WebView releases a codec.
// Group only FREE-slot messages on the codec's temporary cleanup surfaces.
// Other surfaces, buffer states and errors keep their original lines.
final _codecCleanup = RegExp(
  r'^(\d{2}-\d{2} \d{2}:\d{2}:\d{2})\.\d+ '
  r'([WE])/BufferQueueProducer\s*\(\s*(\d+)\): '
  r'(\[(?:MediaCodec\.release|ImageReader-1x1f\d+[^\]]*)\]'
  r'\(id:[^)]+\) (?:detachBuffer|cancelBuffer): slot )'
  r'\d+( is not owned by the producer \(state = FREE\))$',
);

// A HAL1 camera whose stream stops between analyzed frames (see
// LegacyStreamPause.kt) logs about 20 lines for every stop and restart, 40 a
// second at the default Motion frame rate. Android's compatibility layer
// logs six: the repeating request set and cancelled, the device state going
// to CAPTURING and back to IDLE and a warning for each request setting the
// old driver does not have. CameraX logs the rest at debug level, most of
// them only until KioskApplication turns its debug lines off, on the start
// after the camera is first seen.
final _logLine = RegExp(
  r'^\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+ ([DIW])/(\w+)\s*\(\s*(\d+)\): (.*)$',
);
final _objectId = RegExp(r'@[0-9a-f]+');

/// The compatibility layer's own lines. Only a HAL1 camera logs them.
bool _layerMessage(String level, String tag, String message) => switch (tag) {
  'RequestQueue' =>
    level == 'I' && message.startsWith('Repeating capture request '),
  'CameraDeviceState' =>
    level == 'I' &&
        (message.endsWith('to state IDLE') ||
            message.endsWith('to state CAPTURING')),
  'LegacyRequestMapper' => level == 'W',
  _ => false,
};

/// What CameraX logs as a repeating request starts and stops. Android 7
/// cuts a tag at 23 characters.
bool _requestMessage(String level, String tag, String message) {
  if (level != 'D') return false;
  if (tag.startsWith('Camera2CaptureRequestBu')) {
    return message == 'createCaptureRequest' ||
        message.startsWith('applyAeFpsRange: ') ||
        message.startsWith('applyVideoStabilization: ');
  }
  return switch (tag) {
    'Camera2CameraImpl' =>
      message.contains('} Use case ') &&
          (message.endsWith(' ACTIVE') || message.endsWith(' INACTIVE')),
    'UseCaseAttachState' => message.startsWith(
      'Active and attached use case: ',
    ),
    'CaptureSession' =>
      message == 'Attempting to submit CaptureRequest after setting' ||
          message == 'Issuing request for session.' ||
          message == 'Skipping issueRepeatingCaptureRequests for no surface.' ||
          message == 'CameraCaptureSession.onReady() OPENED',
    'RequestMonitor' => message.startsWith('RequestListener '),
    _ => false,
  };
}

/// Shortens the two kinds of platform messages that can fill the log: a
/// decoder's buffer cleanup bursts and a HAL1 camera's stream stops.
Stream<String> compactLogcat(Stream<String> lines) =>
    _compactCameraStream(_compactCodecCleanup(lines));

/// Keeps the first of each camera stream message and one counted line for
/// the repeats between two other lines. CameraX's lines are only shortened
/// once the compatibility layer has logged, so another camera's log stays
/// whole. Any other message of those tags, an error or a state such as
/// CONFIGURING included, stays as it is.
Stream<String> _compactCameraStream(Stream<String> lines) async* {
  final seen = <String>{};
  var layer = false;
  String? last;
  var count = 0;

  String entry() =>
      count == 1 ? last! : '$last [$count similar camera stream messages]';

  await for (final line in lines) {
    var repeat = false;
    final match = _logLine.firstMatch(line);
    if (match != null) {
      final level = match.group(1)!;
      final tag = match.group(2)!;
      final message = match.group(4)!;
      final ofLayer = _layerMessage(level, tag, message);
      layer = layer || ofLayer;
      if (ofLayer || _requestMessage(level, tag, message)) {
        // Each request and its listener are new objects.
        final key = '$level/$tag ${match.group(3)} $message';
        repeat = !seen.add(key.replaceAll(_objectId, '@')) && layer;
      }
    }
    if (repeat) {
      last = line;
      count++;
      continue;
    }
    if (last != null) yield entry();
    last = null;
    count = 0;
    yield line;
  }
  if (last != null) yield entry();
}

/// Keeps one original line and a count for each consecutive cleanup burst.
/// Matching includes the second, process, queue, operation and severity so
/// separate releases and distinct failures remain separate entries.
Stream<String> _compactCodecCleanup(Stream<String> lines) async* {
  String? first;
  String? previousKey;
  var count = 0;

  String entry() =>
      count == 1 ? first! : '$first [$count similar buffer cleanup messages]';

  await for (final line in lines) {
    final match = _codecCleanup.firstMatch(line);
    final key = match == null
        ? null
        : [for (var i = 1; i <= match.groupCount; i++) match.group(i)].join();
    if (key != null && key == previousKey) {
      count++;
      continue;
    }
    if (first != null) yield entry();
    first = null;
    previousKey = key;
    count = 0;
    if (key == null) {
      yield line;
    } else {
      first = line;
      count = 1;
    }
  }
  if (first != null) yield entry();
}
