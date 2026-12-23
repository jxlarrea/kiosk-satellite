import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A generated stand-in for the one thing no capture can show: a panel that
/// is truly powered off. With the display dark nothing composites frames,
/// so PixelCopy either fails outright (Android 11) or hands back a
/// half-drawn page (Android 16), and the WebView fallback is no better.
/// This says what the display actually shows.
Future<Uint8List> screenOffPlaceholder({int width = 1280}) async {
  // Match the panel's aspect so the admin's preview box keeps its shape;
  // 16:10 landscape when the size is unreadable.
  final size = ui.PlatformDispatcher.instance.implicitView?.physicalSize;
  final aspect = (size != null && size.width > 0 && size.height > 0)
      ? size.height / size.width
      : 10 / 16;
  final w = (width > 0 ? width : 1280).toDouble();
  final h = (w * aspect).roundToDouble();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w, h),
    Paint()..color = const Color(0xFF101014),
  );
  final text = TextPainter(
    text: TextSpan(
      text: 'Screen off',
      style: TextStyle(color: const Color(0x99FFFFFF), fontSize: w / 18),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, Offset((w - text.width) / 2, (h - text.height) / 2));
  final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// What the display is actually showing, including the WebView, menus and
/// screensaver, captured via PixelCopy from the active Flutter surface or
/// the composed Android window on a background thread (see ScreenCapture.kt).
/// Null when there is no live Activity window (the app is
/// backgrounded), on Android < 8, or when the platform declines; callers
/// fall back to the WebView's own main-thread, page-only capture.
class ScreenCapture {
  static const _channel = MethodChannel('kiosk_satellite/screen_capture');
  static const _image = MethodChannel('kiosk_satellite/image');

  /// On the boundary around the whole app (main.dart), for [captureFlutter].
  static final flutterKey = GlobalKey();

  @visibleForTesting
  static int? sdkInt;

  /// Android 7 has no PixelCopy, so [capture] never answers there.
  static Future<bool> _hasPixelCopy() async {
    try {
      sdkInt ??= (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    } catch (_) {
      return true; // Not Android (tests).
    }
    return sdkInt! >= 26;
  }

  /// What Flutter itself draws, as JPEG, for Android 7 only (issue #2120).
  /// A WebView is not part of the picture, so this is for a screen that no
  /// page shows on. Null on Android 8 and later, where [capture] covers it.
  static Future<Uint8List?> captureFlutter({
    int width = 1280,
    int quality = 80,
  }) async {
    if (await _hasPixelCopy()) return null;
    try {
      final context = flutterKey.currentContext;
      final boundary = context?.findRenderObject();
      if (context == null ||
          !context.mounted ||
          boundary is! RenderRepaintBoundary ||
          boundary.size.isEmpty) {
        return null;
      }
      final image = await boundary.toImage(
        // Never above the panel's own resolution, like the native copy.
        pixelRatio: math.min(
          width / boundary.size.width,
          View.of(context).devicePixelRatio,
        ),
      );
      try {
        final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (raw == null) return null;
        return await _image.invokeMethod<Uint8List>('encodeJpeg', {
          'rgba': raw.buffer.asUint8List(),
          'width': image.width,
          'height': image.height,
          'quality': quality,
        });
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> capture({
    int width = 1280,
    int quality = 80,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('capture', {
        'width': width,
        'quality': quality,
      });
    } catch (_) {
      // MissingPluginException while the Activity is destroyed, or any
      // platform failure: not an error, just "no window to capture".
      return null;
    }
  }

  /// The display as an image ready to paint, [width] pixels across: the
  /// raw pixels straight from the copy, with no JPEG round trip. Null
  /// under the same conditions as [capture].
  static Future<ui.Image?> captureImage({int width = 1280}) async {
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>(
        'capture',
        {'width': width, 'raw': true},
      );
      if (answer == null) return null;
      final w = answer['width'];
      final h = answer['height'];
      final rowBytes = answer['rowBytes'];
      final pixels = answer['pixels'];
      if (w is! int || h is! int || pixels is! Uint8List) return null;
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        pixels,
        w,
        h,
        ui.PixelFormat.rgba8888,
        done.complete,
        rowBytes: rowBytes is int ? rowBytes : null,
      );
      return await done.future;
    } catch (_) {
      return null;
    }
  }
}
