import 'package:flutter/services.dart';
import 'camera_resolutions.dart';

/// Dart side of the native snapshot bridge (`DeviceCamera.kt`).
///
/// One call, one JPEG. The native side shares the camera with the motion
/// detector: while motion holds the sensor the snapshot rides its session,
/// otherwise the camera is opened, read once, and released.
class NativeCamera {
  static const _channel = MethodChannel('kiosk_satellite/camera');

  /// [listener] hears every list of the lens facings the native side reads
  /// on its own: after a USB camera is plugged in or unplugged and a few
  /// times after the start. `unplugged` is true when a USB camera went, so
  /// a facing missing from the list is gone and not still to come.
  /// `replugged` is true when an unplugged one is back. `unsupported` is
  /// true while a USB camera is connected that Android does not list.
  static void onCamerasListed(
    void Function(
      List<String> facings, {
      bool unplugged,
      bool replugged,
      bool unsupported,
    })?
    listener,
  ) {
    _channel.setMethodCallHandler(
      listener == null
          ? null
          : (call) async {
              final args = call.arguments;
              if (call.method != 'camerasListed' || args is! Map) return;
              listener(
                (args['facings'] as List).whereType<String>().toList(),
                unplugged: args['unplugged'] == true,
                replugged: args['replugged'] == true,
                unsupported: args['unsupported'] == true,
              );
            },
    );
  }

  static Future<CameraStreamingCapabilities> streamCapabilities(
    Map<String, Object> config,
  ) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'streamCapabilities',
      config,
    );
    if (result == null) {
      throw const FormatException('Camera capabilities unavailable');
    }
    return CameraStreamingCapabilities.fromJson(result);
  }

  /// A JPEG still from [camera] ('front', 'back' or 'external') turned [rotation]
  /// more degrees clockwise (the Camera rotation setting), aimed at
  /// [width]x[height] (CameraX lands on the nearest size the hardware
  /// offers). Throws a [PlatformException] when the capture fails, or a
  /// [MissingPluginException] when no Activity is attached (the cached
  /// engine outlives the Activity; there is no camera without one).
  static Future<Uint8List?> snapshot({
    required String camera,
    int rotation = 0,
    required int width,
    required int height,
  }) => _channel.invokeMethod<Uint8List>('snapshot', {
    'camera': camera,
    'rotation': rotation,
    'width': width,
    'height': height,
  });

  /// Whether the device has any camera at all. False on hardware whose ROM
  /// ships no camera HAL (LineageOS ports on Echo Shows).
  static Future<bool> hasCamera() async =>
      await _channel.invokeMethod<bool>('hasCamera') ?? false;

  /// The lens facings the device offers ('front'/'back'/'external'). Probed through
  /// Camera2 directly, so it answers even where CameraX cannot initialize.
  static Future<List<String>> facings() async =>
      (await _channel.invokeMethod<List<Object?>>(
        'facings',
      ))?.whereType<String>().toList() ??
      const [];

  /// Sizes available to the selected camera's video surface, without opening it.
  static Future<List<String>> streamResolutions(String camera) async =>
      (await _channel.invokeListMethod<String>('streamResolutions', {
        'camera': camera,
      })) ??
      const [];
}

/// The capture target for a snapshot-resolution setting value (the tier's
/// height; see the definition for why these exact 4:3 sizes). One mapping
/// for every path that captures — the ephemeral snapshot and the capture
/// use case pre-bound into the motion session — so the output is identical
/// whichever way a frame is taken. Unknown values (a downgrade, an edited
/// import) fall back to the default tier.
(int, int) snapshotResolution(String value) => switch (value) {
  '720' => (960, 720),
  '1080' => (1440, 1080),
  _ => (640, 480),
};
