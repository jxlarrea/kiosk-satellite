import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../resized_image.dart';

/// The visualizer's colors with no album art to take them from.
const defaultVisualizerColors = [
  Color(0xFF8AD4FF),
  Color(0xFF5A9CF8),
  Color(0xFF6E6BE0),
  Color(0xFF1A2142),
];

/// Shades around one [color], brightest first and the ground last.
List<Color> visualizerColorsFrom(Color color) {
  final hsl = HSLColor.fromColor(color);
  Color shade(double turn, double lightness) => hsl
      .withHue((hsl.hue + turn) % 360)
      .withLightness(lightness.clamp(0.0, 1.0))
      .toColor();
  final light = hsl.lightness.clamp(.5, .8);
  return [
    shade(-14, light + .1),
    shade(0, light),
    shade(24, light * .8),
    shade(12, .16),
  ];
}

/// Four colors that stand out in the picture, brightest first. The last is
/// its dark tone. Dark or gray ones are lifted, as they are drawn on black.
Future<List<Color>> visualizerColorsOf(Uint8List picture) async {
  final codec = await instantiateResizedCodec(picture, targetWidth: 48);
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  try {
    final data = await image.toByteData();
    if (data == null) return defaultVisualizerColors;
    return visualizerColorsIn(data.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

/// [visualizerColorsOf] for plain RGBA pixels.
List<Color> visualizerColorsIn(Uint8List rgba) {
  // Alike pixels share a bucket, five bits a channel.
  final buckets = <int, List<int>>{};
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final sum = buckets.putIfAbsent(
      (r >> 4) << 8 | (g >> 4) << 4 | b >> 4,
      () => [0, 0, 0, 0],
    );
    sum[0] += r;
    sum[1] += g;
    sum[2] += b;
    sum[3]++;
  }
  if (buckets.isEmpty) return defaultVisualizerColors;
  final total = buckets.values.fold(0, (n, s) => n + s[3]);
  final found = [
    for (final s in buckets.values)
      (
        color: Color.fromARGB(255, s[0] ~/ s[3], s[1] ~/ s[3], s[2] ~/ s[3]),
        share: s[3] / total,
      ),
  ];
  double weight(({Color color, double share}) c) {
    final hsv = HSVColor.fromColor(c.color);
    return pow(c.share, .4) * (.12 + hsv.saturation) * (.15 + hsv.value);
  }

  double distance(Color a, Color b) =>
      sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2)) / sqrt(3);

  final picked = <Color>[];
  while (picked.length < 3) {
    ({Color color, double share})? best;
    var top = 0.0;
    for (final c in found) {
      final apart = picked.isEmpty
          ? 1.0
          : picked.map((p) => distance(p, c.color)).reduce(min);
      if (apart < .12) continue;
      final score = weight(c) * min(1, apart * 2.5);
      if (score > top) {
        top = score;
        best = c;
      }
    }
    if (best == null) break;
    picked.add(best.color);
  }
  if (picked.isEmpty) picked.add(found.first.color);
  // A picture of one color: its own shades.
  while (picked.length < 3) {
    final hsl = HSLColor.fromColor(picked.first);
    picked.add(
      hsl
          .withLightness(
            (hsl.lightness + (picked.length == 1 ? .16 : -.14)).clamp(.2, .9),
          )
          .toColor(),
    );
  }

  Color lifted(Color c, double least) {
    final hsl = HSLColor.fromColor(c);
    return hsl.lightness >= least ? c : hsl.withLightness(least).toColor();
  }

  final bright = [
    for (final (i, c) in picked.indexed) lifted(c, i == 0 ? .6 : .52),
  ]..sort((a, b) => b.computeLuminance().compareTo(a.computeLuminance()));

  // The dark tone: the picture's average hue, deep.
  double r = 0, g = 0, b = 0;
  for (final c in found) {
    r += c.color.r * c.share;
    g += c.color.g * c.share;
    b += c.color.b * c.share;
  }
  final mean = HSLColor.fromColor(
    Color.from(alpha: 1, red: r, green: g, blue: b),
  );
  return [
    ...bright,
    mean
        .withLightness(min(mean.lightness, .18))
        .withSaturation(min(1, mean.saturation * 1.4))
        .toColor(),
  ];
}
