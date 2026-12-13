import 'package:intl/intl.dart';

/// The part of a media player's volume a slider covers, in percent: from
/// `min_value` to `max_value` in steps of `step`, as a Pill card or a
/// Tile's volume slider sets them. 0 to 100 in steps of 1 unless the card
/// says otherwise, and the whole range when Min is not under Max.
class VolumeRange {
  const VolumeRange._(this.min, this.max, this.step);

  factory VolumeRange.of(Map<String, Object?> config) {
    double own(String key, double fallback) => config[key] is num
        ? (config[key] as num).toDouble().clamp(0, 100).toDouble()
        : fallback;
    final lo = own('min_value', 0), hi = own('max_value', 100);
    final step = config['step'] is num && (config['step'] as num) > 0
        ? (config['step'] as num).toDouble()
        : 1.0;
    return lo < hi ? VolumeRange._(lo, hi, step) : VolumeRange._(0, 100, step);
  }

  final double min;
  final double max;
  final double step;

  /// Where [level], from 0 to 1 as Home Assistant has it, stands on the
  /// slider. A level set past either end by something else shows at that
  /// end and is not changed until the slider is moved.
  double fractionOf(double level) =>
      ((level * 100 - min) / (max - min)).clamp(0, 1).toDouble();

  /// The percent at [fraction] of the slider, at the nearest step and
  /// never past either end.
  double percentAt(double fraction) {
    final raw = min + (max - min) * fraction.clamp(0, 1);
    final steps = raw / step;
    final v = steps.isFinite && steps.abs() < 1e9 ? steps.round() * step : raw;
    return v.clamp(min, max).toDouble();
  }

  /// The `volume_level` to send for [fraction] of the slider.
  double levelAt(double fraction) =>
      double.parse((percentAt(fraction) / 100).toStringAsFixed(4));

  /// [fraction] of the slider as the percent it sets, such as `45%`.
  String textAt(double fraction) =>
      '${NumberFormat.decimalPattern().format(percentAt(fraction))}%';
}
