import 'package:shared_preferences/shared_preferences.dart';

/// The last colors saved from the color picker, newest first, as "r,g,b",
/// kept on the device for every picker: the app's and the remote admin's,
/// which reads and adds to them through the colorRecents and
/// colorRemember commands.
abstract final class ColorRecents {
  static const _key = 'color_picker.recent';

  /// How many the picker keeps.
  static const size = 8;

  static Future<List<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_key) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Puts [rgb] first, without repeating it, and keeps the newest [size].
  static Future<List<String>> remember(String rgb) async {
    final value = normalRgb(rgb);
    final next = [
      value,
      for (final c in await load())
        if (c != value) c,
    ].take(size).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, next);
    } catch (_) {}
    return next;
  }
}

/// [rgb] as "r,g,b" with each channel a whole number from 0 to 255, or
/// 250,250,250 when it is not three numbers.
String normalRgb(String rgb) {
  final parts = rgb.split(',').map((p) => int.tryParse(p.trim())).toList();
  if (parts.length != 3 || parts.any((p) => p == null)) return '250,250,250';
  return parts.map((p) => p!.clamp(0, 255)).join(',');
}
