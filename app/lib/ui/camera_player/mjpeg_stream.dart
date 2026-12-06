import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Home Assistant's MJPEG stream of a camera (`camera_proxy_stream`),
/// decoded in the app: a multipart response of JPEG pictures, each shown
/// as it arrives. Only the newest picture is decoded, so a slow device
/// skips frames rather than falling behind.
class MjpegStream {
  MjpegStream({required this.uri, required this.token, required this.onFailed});

  final Uri uri;
  final String token;

  /// Runs once when the stream ends, fails or stops delivering pictures.
  final void Function(String why) onFailed;

  /// The newest picture, null before the first.
  final frame = ValueNotifier<ui.Image?>(null);

  /// How long the stream may go without a picture, the first included.
  static const stallAfter = Duration(seconds: 12);

  HttpClient? _client;
  StreamSubscription<List<int>>? _body;
  Timer? _stall;
  bool _closed = false;
  bool _failed = false;

  final _buffer = MjpegBuffer();
  Uint8List? _pending;
  bool _decoding = false;

  Future<void> start() async {
    _armStall();
    try {
      final client = _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      if (_closed) return;
      if (response.statusCode != HttpStatus.ok) {
        unawaited(response.drain<void>().catchError((Object _) {}));
        _fail('HTTP ${response.statusCode}');
        return;
      }
      _body = response.listen(
        _onBytes,
        onError: (Object e) => _fail('$e'),
        onDone: () => _fail('the stream ended'),
        cancelOnError: true,
      );
    } catch (e) {
      _fail('$e');
    }
  }

  void _onBytes(List<int> chunk) {
    if (_closed) return;
    _buffer.add(chunk);
    Uint8List? newest;
    while (true) {
      final picture = takeJpeg(_buffer);
      if (picture == null) break;
      newest = picture;
    }
    // A stream that never forms a picture must not grow without end.
    if (_buffer.length > 8 * 1024 * 1024) _buffer.clear();
    if (newest == null) return;
    _pending = newest;
    unawaited(_decode());
  }

  Future<void> _decode() async {
    if (_decoding) return;
    _decoding = true;
    try {
      while (!_closed) {
        final bytes = _pending;
        if (bytes == null) break;
        _pending = null;
        ui.Image image;
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final next = await codec.getNextFrame();
          codec.dispose();
          image = next.image;
        } catch (_) {
          // One broken picture is not a broken stream.
          continue;
        }
        if (_closed) {
          image.dispose();
          break;
        }
        _armStall();
        final old = frame.value;
        frame.value = image;
        old?.dispose();
      }
    } finally {
      _decoding = false;
    }
  }

  void _armStall() {
    _stall?.cancel();
    _stall = Timer(stallAfter, () => _fail('no picture for 12 s'));
  }

  void _fail(String why) {
    if (_closed || _failed) return;
    _failed = true;
    onFailed(why);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _stall?.cancel();
    unawaited(_body?.cancel());
    _client?.close(force: true);
    final last = frame.value;
    frame.value = null;
    last?.dispose();
    frame.dispose();
  }
}

/// The bytes of an MJPEG stream not made into pictures yet: a growable
/// buffer that drops what has been read from its front.
class MjpegBuffer {
  Uint8List _data = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;

  int get length => _end - _start;

  void add(List<int> chunk) {
    if (_end + chunk.length > _data.length) {
      final needed = length + chunk.length;
      final next = needed > _data.length
          ? Uint8List(needed * 2)
          : _data; // room enough once the read part goes
      next.setRange(0, length, _data, _start);
      _data = next;
      _end = length;
      _start = 0;
    }
    _data.setRange(_end, _end + chunk.length, chunk);
    _end += chunk.length;
  }

  void clear() => _start = _end = 0;
}

/// Takes the first whole JPEG picture out of [b], with whatever comes
/// before it (multipart boundaries and headers), or null when there is no
/// whole picture yet. It walks the JPEG's own segments, so a thumbnail
/// inside one is not mistaken for its end.
Uint8List? takeJpeg(MjpegBuffer b) {
  final data = b._data;
  final end = b._end;
  var soi = -1;
  for (var i = b._start; i + 1 < end; i++) {
    if (data[i] == 0xFF && data[i + 1] == 0xD8) {
      soi = i;
      break;
    }
  }
  if (soi < 0) {
    // Nothing but headers so far. Keep the last byte, which may be the
    // first half of the start marker.
    if (b.length > 1) b._start = end - 1;
    return null;
  }
  final stop = jpegEnd(data, soi, end);
  if (stop == null) {
    b._start = soi;
    return null;
  }
  if (stop < 0) {
    // Not a picture after all: look again past this marker.
    b._start = soi + 2;
    return takeJpeg(b);
  }
  final picture = Uint8List.fromList(data.sublist(soi, stop));
  b._start = stop;
  return picture;
}

/// Where the JPEG starting at [start] in [data] ends (past its end marker),
/// null when [end] comes first, or -1 when it is not a JPEG's structure.
@visibleForTesting
int? jpegEnd(Uint8List data, int start, int end) {
  var i = start + 2;
  while (i + 1 < end) {
    if (data[i] != 0xFF) return -1;
    final marker = data[i + 1];
    if (marker == 0xFF) {
      // A fill byte before the marker.
      i++;
      continue;
    }
    if (marker == 0xD9) return i + 2;
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    if (i + 3 >= end) return null;
    final length = (data[i + 2] << 8) | data[i + 3];
    if (length < 2) return -1;
    i += 2 + length;
    if (marker != 0xDA) continue;
    // After a start of scan comes the picture's coded data, where 0xFF is
    // either stuffed (followed by 0x00), a restart marker or the next
    // marker.
    while (true) {
      if (i + 1 >= end) return null;
      if (data[i] == 0xFF) {
        final next = data[i + 1];
        if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
          i += 2;
          continue;
        }
        if (next == 0xFF) {
          i++;
          continue;
        }
        break;
      }
      i++;
    }
  }
  return null;
}
