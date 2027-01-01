/// Screen brightness below 1% (issue #2274). On a panel with Android's
/// 0..255 scale, 1% is the raw value 3, and a dark bedroom wants the two
/// under it. Those are the only levels such a panel has below 1%, so the
/// sliders get a stop for each and nothing finer. Mirrored on the remote
/// (adaptive_curve.js).
library;

import '../settings/definitions.dart';

/// The levels a brightness slider moves through: off, the two below 1%,
/// then whole percents.
final brightnessStops = <double>[
  0,
  0.004,
  0.008,
  for (var i = 1; i <= 100; i++) i / 100,
];

/// The settings whose sliders move through [brightnessStops].
final brightnessStopKeys = {
  defaultBrightness.key,
  screensaverBrightnessLevel.key,
  screensaverDimLevel.key,
};

/// The stop nearest [level], which may sit between two: a level set from
/// Home Assistant or read off the panel.
int brightnessStopFor(num level) {
  var nearest = 0;
  for (var i = 1; i < brightnessStops.length; i++) {
    if ((brightnessStops[i] - level).abs() <
        (brightnessStops[nearest] - level).abs()) {
      nearest = i;
    }
  }
  return nearest;
}

/// A 0..1 level as the percentage to show: whole, with one decimal below
/// 1%.
num brightnessPercent(num level) {
  final percent = level * 100;
  if (percent >= 1) return percent.round();
  final tenths = (percent * 10).round();
  return tenths % 10 == 0 ? tenths ~/ 10 : tenths / 10;
}

/// A typed level as it is stored, at the precision [brightnessPercent]
/// shows.
double roundBrightness(num level) =>
    level >= 0.01 ? (level * 100).round() / 100 : (level * 1000).round() / 1000;
