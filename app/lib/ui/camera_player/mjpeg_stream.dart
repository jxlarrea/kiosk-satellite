import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../core/certificate_log.dart';

/// The MJPEG stream of a camera, Home Assistant's (`camera_proxy_stream`)
/// or Go2RTC's (`stream.mjpeg`), decoded in the app: a multipart response
/// of JPEG pictures, each shown as it arrives. Only the newest picture is
/// decoded, so a slow device skips frames rather than falling behind, and
/// a picture larger than its tile is decoded at the tile's size
/// ([showAt]): a 4K camera in a grid of four costs a sixteenth of the work
/// and of the memory.
class MjpegStream {
  MjpegStream({
    required this.uri,
    required this.onFailed,
    this.authorization,
    this.allowInvalidCertificate = false,
  });

  final Uri uri;

  /// The Authorization header that opens the stream: Home Assistant's
  /// token, a Go2RTC server's login, or null for none.
  final String? authorization;

  /// Whether a certificate the device does not trust is accepted, as the
  /// Go2RTC server's settings allow.
  final bool allowInvalidCertificate;

  /// Runs once when the stream ends, fails or stops delivering pictures.
  final void Function(String why) onFailed;

  /// The newest picture, null before the first. It may be smaller than
  /// the camera's own picture, see [showAt].
  final frame = ValueNotifier<ui.Image?>(null);

  /// Whether the server answered and ended the stream without a byte,
  /// which is how Go2RTC answers for a stream that has no JPEG video.
  bool get endedEmpty => _endedEmpty;
  bool _endedEmpty = false;
  bool _answered = false;

  /// The camera's own picture size, null before the first picture.
  ui.Size? get sourceSize => _sourceSize;
  ui.Size? _sourceSize;

  /// The box the picture is drawn in, in physical pixels, and whether it
  /// covers the box or fits inside it. Pictures are decoded no larger
  /// than this needs. Unset, they are decoded whole.
  void showAt(ui.Size box, {required bool cover}) {
    _box = box;
    _cover = cover;
  }

  ui.Size? _box;
  bool _cover = false;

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
      if (allowInvalidCertificate) {
        client.badCertificateCallback = (certificate, host, port) =>
            CertificateLog.dart(
              'camera',
              host,
              certificate,
              host == uri.host
                  ? 'the camera server allows invalid certificates'
                  : null,
            );
      }
      final request = await client.getUrl(uri);
      final authorization = this.authorization;
      if (authorization != null) {
        request.headers.set(HttpHeaders.authorizationHeader, authorization);
      }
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
        onDone: () {
          _endedEmpty = !_answered;
          _fail('the stream ended');
        },
        cancelOnError: true,
      );
    } catch (e) {
      _fail('$e');
    }
  }

  void _onBytes(List<int> chunk) {
    if (_closed) return;
    if (chunk.isNotEmpty) _answered = true;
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
          image = await _picture(bytes);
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

  Future<ui.Image> _picture(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      _sourceSize = ui.Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
      final size = mjpegDecodeSize(
        descriptor.width,
        descriptor.height,
        _box,
        cover: _cover,
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: size?.width,
        targetHeight: size?.height,
      );
      return (await codec.getNextFrame()).image;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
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

/// The size to decode a [width] by [height] JPEG at for a [box] in
/// physical pixels, or null to decode it whole: when nothing says where it
/// shows, or it is no larger than the box needs. A JPEG decodes straight to
/// any eighth of its size, at a fraction of the work, so the answer is the
/// smallest eighth that still fills the box and never needs enlarging.
({int width, int height})? mjpegDecodeSize(
  int width,
  int height,
  ui.Size? box, {
  required bool cover,
}) {
  if (box == null || width <= 0 || height <= 0) return null;
  if (!box.width.isFinite || !box.height.isFinite) return null;
  if (box.width <= 0 || box.height <= 0) return null;
  final x = box.width / width, y = box.height / height;
  final scale = cover ? math.max(x, y) : math.min(x, y);
  final eighths = (scale * 8).ceil();
  if (eighths >= 8) return null;
  final n = math.max(1, eighths);
  return (width: (width * n + 7) ~/ 8, height: (height * n + 7) ~/ 8);
}

/// The bytes of an MJPEG stream not made into pictures yet: a growable
/// buffer that drops what has been read from its front. It also remembers
/// how far [takeJpeg] has walked the picture arriving, so each chunk of a
/// large picture is looked at once and not again with every chunk after
/// it.
class MjpegBuffer {
  Uint8List _data = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;

  /// Where the picture being walked starts, or -1 between pictures.
  int _soi = -1;

  /// The next byte of it to look at, which may lie past [_end] when a
  /// segment's length says so.
  int _walk = 0;

  /// Whether [_walk] is inside the picture's coded data.
  bool _coded = false;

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
      if (_soi >= 0) _soi -= _start;
      _walk -= _start;
      _start = 0;
    }
    _data.setRange(_end, _end + chunk.length, chunk);
    _end += chunk.length;
  }

  void clear() {
    _start = _end = 0;
    _soi = -1;
    _walk = 0;
    _coded = false;
  }
}

/// Takes the first whole JPEG picture out of [b], with whatever comes
/// before it (multipart boundaries and headers), or null when there is no
/// whole picture yet. It walks the JPEG's own segments, so a thumbnail
/// inside one is not mistaken for its end.
Uint8List? takeJpeg(MjpegBuffer b) {
  while (true) {
    final data = b._data;
    final end = b._end;
    if (b._soi < 0) {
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
      b._start = b._soi = soi;
      b._walk = soi + 2;
      b._coded = false;
    }
    final stop = _jpegEnd(b);
    if (stop == null) return null;
    final soi = b._soi;
    b._soi = -1;
    if (stop < 0) {
      // Not a picture after all: look again past this marker.
      b._start = soi + 2;
      continue;
    }
    b._start = stop;
    return data.sublist(soi, stop);
  }
}

/// Where the JPEG being walked in [b] ends (past its end marker), null
/// when the bytes run out first, or -1 when it is not a JPEG's structure.
/// It picks up where the last call stopped.
int? _jpegEnd(MjpegBuffer b) {
  final data = b._data;
  final end = b._end;
  // Plain locals, written back on the way out: the walk reads every byte
  // of every picture, and a local a closure captured would live on the
  // heap.
  var i = b._walk;
  var coded = b._coded;
  int? result;
  walk:
  while (true) {
    if (coded) {
      // The picture's coded data, where 0xFF is either stuffed (followed
      // by 0x00), a restart marker or the next marker.
      final last = end - 1;
      while (true) {
        // Nearly every byte of a picture is passed here.
        while (i < last && data[i] != 0xFF) {
          i++;
        }
        if (i >= last) break walk;
        final next = data[i + 1];
        if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
          i += 2;
        } else if (next == 0xFF) {
          i++;
        } else {
          break;
        }
      }
      coded = false;
    }
    if (i < end && data[i] != 0xFF) {
      // A picture opens with a marker. Past that, bytes that are no marker
      // may lie between two segments, as some cameras pad them. Decoders
      // pass over these, so a picture with them still shows.
      if (i == b._soi + 2) return -1;
      while (i < end && data[i] != 0xFF) {
        i++;
      }
    }
    if (i + 1 >= end) break;
    final marker = data[i + 1];
    if (marker == 0xFF) {
      // A fill byte before the marker.
      i++;
      continue;
    }
    if (marker == 0x00) {
      // No marker either: decoders pass over it as well.
      i += 2;
      continue;
    }
    if (marker == 0xD9) {
      result = i + 2;
      break;
    }
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    if (i + 3 >= end) break;
    final length = (data[i + 2] << 8) | data[i + 3];
    if (length < 2) return -1;
    i += 2 + length;
    // After a start of scan comes the coded data.
    if (marker == 0xDA) coded = true;
  }
  b._walk = i;
  b._coded = coded;
  return result;
}
