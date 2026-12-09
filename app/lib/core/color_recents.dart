import 'package:shared_preferences/shared_preferences.dart';

/// The last colors saved from the color picker, newest first, kept on the
/// device for every picker: the app's and the remote admin's, which reads
/// and adds to them through the colorRecents and colorRemember commands.
///
/// Each is "r,g,b", or "r,g,b,a" with its alpha from 0 to 254 when it was
/// saved see-through, so the same color at two opacities is two colors.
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

  /// Puts [color] first, without repeating it, and keeps the newest [size].
  static Future<List<String>> remember(String color) async {
    final value = normalColor(color);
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

  /// [recent] for a picker with no opacity: each color as "r,g,b", and
  /// only the newest of those that differ in opacity alone.
  static List<String> opaque(List<String> recent) =>
      {for (final c in recent) c.split(',').take(3).join(',')}.toList();
}

/// [color] as "r,g,b" with each channel a whole number from 0 to 255, or
/// as "r,g,b,a" when it has an alpha under 255. 250,250,250 when it is
/// neither three nor four numbers.
String normalColor(String color) {
  final parts = color.split(',').map((p) => int.tryParse(p.trim())).toList();
  if ((parts.length != 3 && parts.length != 4) || parts.any((p) => p == null)) {
    return '250,250,250';
  }
  final channels = parts.map((p) => p!.clamp(0, 255)).toList();
  if (channels.length == 4 && channels[3] == 255) channels.removeLast();
  return channels.join(',');
}
