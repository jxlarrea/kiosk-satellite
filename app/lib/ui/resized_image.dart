import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Decoding images smaller than they are stored, without Impeller's GPU
/// downscale on OpenGL ES.
///
/// Impeller shrinks a decoded image by attaching the uploaded texture to a
/// framebuffer on its IO thread. On the Mali-T720 OpenGL ES driver that
/// attachment can come up incomplete while the main thread re-creates the
/// window surface for a hybrid composition WebView, and Impeller then
/// aborts the process. Where that can happen, these helpers have Android
/// scale the image to its drawn size first, so Flutter only uploads it.
/// Everywhere else they are the plain Flutter calls.
class GpuResize {
  GpuResize._();

  static const _channel = MethodChannel('kiosk_satellite/image');

  /// Whether Impeller may downscale on the GPU through OpenGL ES here. Safe
  /// until [init] answers on Android, the plain Flutter path elsewhere.
  static bool risky = !kIsWeb && Platform.isAndroid;

  static Future<void> init() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      risky = await _channel.invokeMethod<bool>('gpuResizeRisky') ?? true;
    } catch (_) {
      risky = true;
    }
  }

  /// Android's upright decode of [bytes] at exactly [width] x [height], or
  /// null when Android declines (animated images, unknown formats).
  static Future<Map<Object?, Object?>?> _downscale(
    Uint8List bytes,
    int width,
    int height, {
    required int sourceWidth,
    required int sourceHeight,
    bool png = false,
  }) async {
    try {
      return await _channel.invokeMethod<Map<Object?, Object?>>('downscale', {
        'bytes': bytes,
        'width': width,
        'height': height,
        // Flutter's upright size, which Android must read the same.
        'sourceWidth': sourceWidth,
        'sourceHeight': sourceHeight,
        'png': png,
      });
    } catch (_) {
      return null;
    }
  }
}

/// [MemoryImage] decoded at a smaller size, as [ResizeImage] would decode
/// it. The sizing rules are [ResizeImage]'s.
ImageProvider resizedMemoryImage(
  Uint8List bytes, {
  int? width,
  int? height,
  ResizeImagePolicy policy = ResizeImagePolicy.exact,
  bool allowUpscaling = false,
}) {
  final memory = MemoryImage(bytes);
  if (width == null && height == null) return memory;
  if (!GpuResize.risky) {
    return ResizeImage(
      memory,
      width: width,
      height: height,
      policy: policy,
      allowUpscaling: allowUpscaling,
    );
  }
  return _CpuResizedImage(bytes, width, height, policy, allowUpscaling);
}

/// [ui.instantiateImageCodec] with a target size, without the GPU downscale
/// on OpenGL ES. Either target may be null, as there.
Future<ui.Codec> instantiateResizedCodec(
  Uint8List bytes, {
  int? targetWidth,
  int? targetHeight,
}) async {
  if (!GpuResize.risky || (targetWidth == null && targetHeight == null)) {
    return ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
  }
  return _decode(bytes, (w, h) => (targetWidth, targetHeight));
}

/// Premultiplied RGBA of [bytes] at exactly [width] x [height], as
/// `toByteData(format: ImageByteFormat.rawRgba)` would give it, or null to
/// let the caller decode and read it back with Flutter. Only answers where
/// [GpuResize.risky]: that read back goes through a framebuffer.
Future<Uint8List?> cpuRgba(Uint8List bytes, int width, int height) async {
  if (!GpuResize.risky) return null;
  final (sourceWidth, sourceHeight) = await imageUprightSize(bytes);
  final result = await GpuResize._downscale(
    bytes,
    width,
    height,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
  );
  final pixels = result?['pixels'];
  return pixels is Uint8List ? pixels : null;
}

/// A PNG of [bytes] fitted inside [box] x [box], or null to let the caller
/// encode it with Flutter. Only answers where [GpuResize.risky]: Flutter's
/// own PNG encode reads the texture back through a framebuffer.
Future<Uint8List?> cpuPngThumbnail(Uint8List bytes, int box) async {
  if (!GpuResize.risky) return null;
  final (width, height) = await imageUprightSize(bytes);
  final scale = box / (width > height ? width : height);
  final target = scale >= 1
      ? (width, height)
      : (
          (width * scale).round().clamp(1, width),
          (height * scale).round().clamp(1, height),
        );
  final result = await GpuResize._downscale(
    bytes,
    target.$1,
    target.$2,
    sourceWidth: width,
    sourceHeight: height,
    png: true,
  );
  final png = result?['png'];
  return png is Uint8List ? png : null;
}

/// The upright size Flutter's codec reports for [bytes]. Reads the header
/// only, without decoding the pixels.
Future<(int, int)> imageUprightSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (descriptor.width, descriptor.height);
    descriptor.dispose();
    return size;
  } finally {
    buffer.dispose();
  }
}

bool _isJpeg(Uint8List bytes) =>
    bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;

/// Whether [bytes] holds a multi-frame GIF, an animated WebP or an APNG.
/// Reads headers and block lengths only, without decoding pixels.
@visibleForTesting
bool isAnimatedImage(Uint8List bytes) {
  if (bytes.length >= 13 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61) {
    return _hasMultipleGifFrames(bytes);
  }
  if (bytes.length >= 21 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50 &&
      bytes[12] == 0x56 &&
      bytes[13] == 0x50 &&
      bytes[14] == 0x38 &&
      bytes[15] == 0x58) {
    return (bytes[20] & 0x02) != 0;
  }
  if (bytes.length >= 33 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return _isApng(bytes);
  }
  return false;
}

bool _hasMultipleGifFrames(Uint8List bytes) {
  var i = 13;
  final packed = bytes[10];
  if ((packed & 0x80) != 0) {
    i += 3 * (1 << ((packed & 0x07) + 1));
  }
  var frames = 0;
  while (i < bytes.length) {
    final introducer = bytes[i];
    if (introducer == 0x3B) return false;
    if (introducer == 0x21) {
      i += 2;
      while (i < bytes.length && bytes[i] != 0) {
        i += 1 + bytes[i];
      }
      i++;
    } else if (introducer == 0x2C) {
      frames++;
      if (frames > 1) return true;
      if (i + 10 > bytes.length) return false;
      final localPacked = bytes[i + 9];
      i += 10;
      if ((localPacked & 0x80) != 0) {
        i += 3 * (1 << ((localPacked & 0x07) + 1));
      }
      if (i >= bytes.length) return false;
      i++; // LZW minimum code size.
      while (i < bytes.length && bytes[i] != 0) {
        i += 1 + bytes[i];
      }
      i++;
    } else {
      return false;
    }
  }
  return false;
}

bool _isApng(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  var i = 8;
  while (i + 12 <= bytes.length) {
    final length = view.getUint32(i);
    if (length < 0 || i + 12 + length > bytes.length) return false;
    final type = view.getUint32(i + 4);
    // acTL (0x6163544C) appears before the first IDAT (0x49444154).
    if (type == 0x6163544C) {
      return length >= 8 && view.getUint32(i + 8) > 1;
    }
    if (type == 0x49444154 || type == 0x49454E44) return false;
    i += 12 + length;
  }
  return false;
}

/// The smallest size the JPEG decoder produces by itself that covers
/// [width] x [height], or null when none comes close enough.
///
/// libjpeg-turbo scales by n/8 and sizes each side as `ceil(side * n / 8)`.
/// Skia picks n by rounding the scale it is asked for to the nearest eighth,
/// so asking for exactly that size gets it, upright or not. A size more
/// than twice the target's pixels (just above an eighth) would cost memory
/// for nothing, so that one is left to Android.
@visibleForTesting
(int, int)? jpegEighthSize(
  int sourceWidth,
  int sourceHeight,
  int width,
  int height,
) {
  // Below 16 pixels the rounding up could push Skia to the next eighth.
  if (sourceWidth < 16 || sourceHeight < 16) return null;
  for (var n = 1; n <= 8; n++) {
    final w = (sourceWidth * n + 7) ~/ 8;
    final h = (sourceHeight * n + 7) ~/ 8;
    if (w < width || h < height) continue;
    if (n == 8) return (sourceWidth, sourceHeight);
    return w * h <= 2 * width * height ? (w, h) : null;
  }
  return null;
}

/// The size [ResizeImage] asks the codec for, with the codec's own way of
/// filling in a missing side.
@visibleForTesting
(int, int) resolvedTargetSize(
  int intrinsicWidth,
  int intrinsicHeight,
  int? width,
  int? height,
  ResizeImagePolicy policy,
  bool allowUpscaling,
) {
  int? targetWidth;
  int? targetHeight;
  switch (policy) {
    case ResizeImagePolicy.exact:
      targetWidth = width;
      targetHeight = height;
      if (!allowUpscaling) {
        if (targetWidth != null && targetWidth > intrinsicWidth) {
          targetWidth = intrinsicWidth;
        }
        if (targetHeight != null && targetHeight > intrinsicHeight) {
          targetHeight = intrinsicHeight;
        }
      }
    case ResizeImagePolicy.fit:
      final aspectRatio = intrinsicWidth / intrinsicHeight;
      final maxWidth = width ?? intrinsicWidth;
      final maxHeight = height ?? intrinsicHeight;
      var fitWidth = intrinsicWidth;
      var fitHeight = intrinsicHeight;
      if (fitWidth > maxWidth) {
        fitWidth = maxWidth;
        fitHeight = fitWidth ~/ aspectRatio;
      }
      if (fitHeight > maxHeight) {
        fitHeight = maxHeight;
        fitWidth = (fitHeight * aspectRatio).floor();
      }
      if (allowUpscaling) {
        if (width == null) {
          fitHeight = height!;
          fitWidth = (fitHeight * aspectRatio).floor();
        } else if (height == null) {
          fitWidth = width;
          fitHeight = fitWidth ~/ aspectRatio;
        } else {
          fitWidth = [
            maxWidth,
            (maxHeight * aspectRatio).floor(),
          ].reduce((a, b) => a < b ? a : b);
          fitHeight = [
            maxHeight,
            maxWidth ~/ aspectRatio,
          ].reduce((a, b) => a < b ? a : b);
        }
      }
      targetWidth = fitWidth;
      targetHeight = fitHeight;
  }
  return _complete(intrinsicWidth, intrinsicHeight, targetWidth, targetHeight);
}

// ImageDescriptor.instantiateCodec's rules for a missing or invalid side.
(int, int) _complete(
  int width,
  int height,
  int? targetWidth,
  int? targetHeight,
) {
  if (targetWidth != null && targetWidth <= 0) targetWidth = null;
  if (targetHeight != null && targetHeight <= 0) targetHeight = null;
  if (targetWidth == null && targetHeight == null) return (width, height);
  if (targetWidth == null) {
    return ((targetHeight! * (width / height)).round(), targetHeight);
  }
  if (targetHeight == null) {
    return (targetWidth, targetWidth ~/ (width / height));
  }
  return (targetWidth, targetHeight);
}

/// Decodes [bytes] at the size [target] picks from the upright intrinsic
/// size: as is when that is the stored size, at the JPEG decoder's own
/// scale when one covers it and through Android otherwise. When Android
/// declines (an animated image, a format it cannot read, a size larger
/// than the stored one), the image is decoded at its stored size and the
/// widget scales it when it draws. A target size is never handed to
/// Flutter here: that is the GPU resize this file exists to avoid, and a
/// Now Playing cover smaller than the backdrop's 160 pixels or an animated
/// one still reached it (issue #1433).
Future<ui.Codec> _decode(
  Uint8List bytes,
  (int?, int?) Function(int width, int height) target,
) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.ImageDescriptor descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
  } finally {
    buffer.dispose();
  }
  if (isAnimatedImage(bytes)) {
    return descriptor.instantiateCodec();
  }
  final (requestedWidth, requestedHeight) = target(
    descriptor.width,
    descriptor.height,
  );
  final (width, height) = _complete(
    descriptor.width,
    descriptor.height,
    requestedWidth,
    requestedHeight,
  );
  if (width == descriptor.width && height == descriptor.height) {
    return descriptor.instantiateCodec();
  }
  // A JPEG decodes at an eighth of its size, so asking for exactly that
  // size leaves Impeller nothing to resize, and the widget scales the rest
  // when it draws. This costs no more than Flutter's own decode did.
  final eighth = _isJpeg(bytes)
      ? jpegEighthSize(descriptor.width, descriptor.height, width, height)
      : null;
  if (eighth != null) {
    return descriptor.instantiateCodec(
      targetWidth: eighth.$1,
      targetHeight: eighth.$2,
    );
  }
  final scaled =
      width < descriptor.width && height <= descriptor.height ||
          width <= descriptor.width && height < descriptor.height
      ? await GpuResize._downscale(
          bytes,
          width,
          height,
          sourceWidth: descriptor.width,
          sourceHeight: descriptor.height,
        )
      : null;
  final pixels = scaled?['pixels'];
  if (pixels is! Uint8List) return descriptor.instantiateCodec();
  descriptor.dispose();
  final rawBuffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  try {
    return await ui.ImageDescriptor.raw(
      rawBuffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    ).instantiateCodec();
  } finally {
    rawBuffer.dispose();
  }
}

class _CpuResizedImage extends ImageProvider<_CpuResizedImage> {
  const _CpuResizedImage(
    this.bytes,
    this.width,
    this.height,
    this.policy,
    this.allowUpscaling,
  );

  final Uint8List bytes;
  final int? width;
  final int? height;
  final ResizeImagePolicy policy;
  final bool allowUpscaling;

  @override
  Future<_CpuResizedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_CpuResizedImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _CpuResizedImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _decode(bytes, (w, h) {
      final (tw, th) = resolvedTargetSize(
        w,
        h,
        width,
        height,
        policy,
        allowUpscaling,
      );
      return (tw, th);
    }),
    scale: 1.0,
    debugLabel: kReleaseMode
        ? null
        : 'CpuResizedImage(${describeIdentity(bytes)})',
  );

  @override
  bool operator ==(Object other) =>
      other is _CpuResizedImage &&
      identical(other.bytes, bytes) &&
      other.width == width &&
      other.height == height &&
      other.policy == policy &&
      other.allowUpscaling == allowUpscaling;

  @override
  int get hashCode => Object.hash(
    identityHashCode(bytes),
    width,
    height,
    policy,
    allowUpscaling,
  );
}

/// A picture from the network or from a file decoded no larger than it is
/// drawn: scaled down to cover [width] x [height] pixels with [cover] or to
/// fit inside them without it. It is never scaled up. A camera's 4K still
/// shown on a small card then takes the memory of the card, not of the
/// camera. Where [GpuResize.risky], the scaling stays off the GPU.
@immutable
class SizedImage extends ImageProvider<SizedImage> {
  /// The picture at the address [source], fetched with [headers]. When
  /// [unresizedSource] is given for a Home Assistant `/api/camera_proxy/`
  /// still, the first fetch for that camera checks [unresizedSource] so an
  /// animated camera (GIF, animated WebP or APNG) keeps all its frames while
  /// a static camera uses the server-scaled [source] from then on.
  const SizedImage.network(
    this.source, {
    this.unresizedSource,
    this.headers = const {},
    required this.width,
    required this.height,
    this.cover = true,
    this.fetchCount = 0,
  }) : file = false;

  /// The picture in the file at the path [source].
  const SizedImage.file(
    this.source, {
    required this.width,
    required this.height,
    this.cover = true,
  }) : file = true,
       unresizedSource = null,
       headers = const {},
       fetchCount = 0;

  final String source;
  final String? unresizedSource;
  final bool file;
  final Map<String, String> headers;
  final int width;
  final int height;
  final bool cover;

  /// A new number fetches the address again: the image cache keeps a
  /// picture by its address, so the same address would come back from it
  /// unchanged, such as an image that changes on the server.
  final int fetchCount;

  /// Made on first use, so it follows the app's own trust rules
  /// ([HttpOverrides]).
  static final HttpClient _client = HttpClient()..autoUncompress = false;

  /// Fetches an address's bytes. Swapped in tests, which have no network.
  @visibleForTesting
  static Future<Uint8List> Function(String url, Map<String, String> headers)
  fetch = _fetch;

  static const int _maxTrackedUrls = 128;

  /// Whether each `/api/camera_proxy/<entity>` endpoint serves an animated
  /// image (`true`) or a static still (`false`).
  static final Map<String, bool> _cameraProxyAnimated = <String, bool>{};

  /// Whether the last decoded picture for a camera proxy base or URL had
  /// multiple frames.
  static final Map<String, bool> _animatedUrls = <String, bool>{};

  static String? _cameraProxyBase(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.contains('/api/camera_proxy/')) return null;
    return uri.replace(query: '', fragment: '').toString();
  }

  static void _putBounded(Map<String, bool> map, String key, bool value) {
    map.remove(key);
    if (map.length >= _maxTrackedUrls) {
      map.remove(map.keys.first);
    }
    map[key] = value;
  }

  /// Whether the last decoded picture for [url] (or its camera proxy entity)
  /// had multiple frames.
  static bool wasAnimated(String? url) {
    if (url == null || url.isEmpty) return false;
    return _animatedUrls[_cameraProxyBase(url) ?? url] ?? false;
  }

  @visibleForTesting
  static void resetAnimationState() {
    _cameraProxyAnimated.clear();
    _animatedUrls.clear();
  }

  static Future<Uint8List> _fetch(
    String url,
    Map<String, String> headers,
  ) async {
    final uri = Uri.parse(url);
    final request = await _client.getUrl(uri);
    headers.forEach(request.headers.add);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<List<int>>(<int>[]);
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: uri,
      );
    }
    final bytes = await consolidateHttpClientResponseBytes(response);
    if (bytes.isEmpty) throw StateError('$uri is an empty file');
    return bytes;
  }

  /// The size to decode a [sourceWidth] x [sourceHeight] picture at, or
  /// nulls for its own size.
  @visibleForTesting
  (int?, int?) target(int sourceWidth, int sourceHeight) {
    final across = width / sourceWidth, down = height / sourceHeight;
    final scale = cover ? math.max(across, down) : math.min(across, down);
    if (scale >= 1 || scale <= 0) return (null, null);
    return (
      (sourceWidth * scale).ceil().clamp(1, sourceWidth),
      (sourceHeight * scale).ceil().clamp(1, sourceHeight),
    );
  }

  @override
  Future<SizedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<SizedImage>(this);

  @override
  ImageStreamCompleter loadImage(SizedImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(key),
        scale: 1.0,
        debugLabel: kReleaseMode ? null : 'SizedImage($source)',
      );

  Future<ui.Codec> _load(SizedImage key) async {
    try {
      final full = unresizedSource;
      final proxyBase = full == null ? null : _cameraProxyBase(full);
      final fetchUrl =
          !file && full != null && _cameraProxyAnimated[proxyBase] != false
          ? full
          : source;
      final bytes = file
          ? await File(source).readAsBytes()
          : await fetch(fetchUrl, headers);
      final ui.Codec codec;
      if (GpuResize.risky) {
        codec = await _decode(bytes, target);
      } else {
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        final ui.ImageDescriptor descriptor;
        try {
          descriptor = await ui.ImageDescriptor.encoded(buffer);
        } finally {
          buffer.dispose();
        }
        final (w, h) = target(descriptor.width, descriptor.height);
        codec = await descriptor.instantiateCodec(
          targetWidth: w,
          targetHeight: h,
        );
      }
      final animated = codec.frameCount > 1;
      if (proxyBase != null) {
        _putBounded(_cameraProxyAnimated, proxyBase, animated);
      }
      if (!file) {
        _putBounded(
          _animatedUrls,
          _cameraProxyBase(source) ?? source,
          animated,
        );
      }
      return codec;
    } catch (_) {
      // A failed load is asked for again the next time, not kept.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SizedImage &&
      other.source == source &&
      other.file == file &&
      other.width == width &&
      other.height == height &&
      other.cover == cover &&
      other.fetchCount == fetchCount;

  @override
  int get hashCode =>
      Object.hash(source, file, width, height, cover, fetchCount);
}
