import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/screen/brightness_levels.dart';

/// Brightness below 1% (issue #2274). test/adaptive_curve_test.mjs pins the
/// same values on the remote.
void main() {
  test('the sliders have two stops below 1%, then whole percents', () {
    expect(brightnessStops.length, 103);
    expect(brightnessStops.take(5), [0, 0.004, 0.008, 0.01, 0.02]);
    expect(brightnessStops.last, 1);
    for (final (level, stop) in [
      (0.0, 0),
      (1 / 255, 1),
      (2 / 255, 2),
      (3 / 255, 3),
      (0.5, 52),
      (1.0, 102),
    ]) {
      expect(brightnessStopFor(level), stop, reason: '$level');
    }
  });

  test('only a level below 1% shows a decimal', () {
    for (final (level, percent) in [
      (0.0, '0'),
      (1 / 255, '0.4'),
      (2 / 255, '0.8'),
      (0.0099, '1'),
      (0.01, '1'),
      (0.125, '13'),
      (1.0, '100'),
    ]) {
      expect('${brightnessPercent(level)}', percent, reason: '$level');
    }
    expect(roundBrightness(0.0042), 0.004);
    expect(roundBrightness(0.126), 0.13);
  });
}
