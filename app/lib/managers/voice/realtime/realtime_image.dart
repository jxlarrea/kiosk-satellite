import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'mcp_client.dart';

typedef ToolImageNormalizer =
    Future<McpImage?> Function(Uint8List bytes, {String? mimeType});

const _imageChannel = MethodChannel('kiosk_satellite/image');

/// Validates and bounds a tool image before it goes out on a realtime
/// voice socket. On Android, `ImageScaler` downscales frames past
/// [maxEdge] or [maxBytes] and stands EXIF-rotated stills upright on a
/// background thread. In unit tests without a platform handler, the
/// validated bytes stand as they are.
Future<McpImage?> normalizeToolImage(
  Uint8List bytes, {
  String? mimeType,
  int maxEdge = 1024,
  int maxBytes = 512 * 1024,
  int quality = 82,
}) async {
  final valid = McpImage.fromBytes(bytes, mimeType: mimeType);
  if (valid == null) return null;
  try {
    final reply = await _imageChannel
        .invokeMethod<Map<Object?, Object?>>('scaleToolImage', {
          'bytes': bytes,
          'maxEdge': maxEdge,
          'maxBytes': maxBytes,
          'quality': quality,
        })
        .timeout(const Duration(seconds: 10));
    if (reply == null) return valid;
    if (reply['ok'] != true) return null;
    final scaled = reply['bytes'];
    final mime = reply['mimeType'];
    if (scaled is! Uint8List || mime is! String) return null;
    return McpImage.fromBytes(scaled, mimeType: mime);
  } on MissingPluginException {
    return valid;
  } on FlutterError {
    return valid;
  }
}
