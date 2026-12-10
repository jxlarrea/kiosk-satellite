/// Home Assistant's error code for a `weather/subscribe_forecast` of a type
/// the weather entity has no forecast of, as `daily` for the National
/// Weather Service, whose entities have `hourly` and `twice_daily` only.
const forecastNotSupported = 'forecast_not_supported';

/// The forecast type that gives the days of a weather entity with
/// [supportedFeatures]: `daily` when it has one, as Home Assistant's own
/// card picks, else `twice_daily` for [foldTwiceDaily] when it has that.
/// `daily` too when the features are unknown.
String daysForecastType(Object? supportedFeatures) =>
    supportedFeatures is int &&
        supportedFeatures & 1 == 0 &&
        supportedFeatures & 4 != 0
    ? 'twice_daily'
    : 'daily';

/// The calendar day the entry of a daily forecast stamped [datetime] is
/// for.
///
/// An entry at midnight UTC names a date and not a moment: Open-Meteo
/// stamps every day that way wherever the home is, and in local time the
/// Americas would read the evening before (issue #1823). Any other time is
/// a moment, as the local midnight or noon most integrations send, and its
/// day is the local one.
DateTime? forecastDay(Object? datetime) {
  final when = DateTime.tryParse('${datetime ?? ''}');
  if (when == null) return null;
  final named =
      when.isUtc &&
      when.hour == 0 &&
      when.minute == 0 &&
      when.second == 0 &&
      when.millisecond == 0 &&
      when.microsecond == 0;
  final t = when.isUtc && !named ? when.toLocal() : when;
  return DateTime(t.year, t.month, t.day);
}

/// The `twice_daily` forecast [raw] as a daily one (issue #1823): each day
/// entry with the night after it, in the order they came.
///
/// A day keeps its own fields, with the night's temperature as `templow`
/// and the higher `precipitation_probability` of the two. A night with no
/// day before it, as the first entry in the evening, is a day of its own
/// with a low and no high, unless the day of that date follows, as after an
/// entry for the rest of the night in the small hours. Each `datetime` is
/// the local midnight of the day the entry started on.
List<Map<String, Object?>> foldTwiceDaily(Object? raw) {
  if (raw is! List) return const [];
  final days = <DateTime, Map<String, Object?>>{};
  // The day entry still waiting for its night.
  Map<String, Object?>? open;
  for (final item in raw) {
    if (item is! Map) continue;
    final when = DateTime.tryParse('${item['datetime'] ?? ''}')?.toLocal();
    if (when == null) continue;
    final day = DateTime(when.year, when.month, when.day);
    final entry = <String, Object?>{
      for (final e in item.entries)
        if (e.key != 'is_daytime') '${e.key}': e.value,
      'datetime': day.toIso8601String(),
    };
    if (item['is_daytime'] != false) {
      open = days[day] = entry;
      continue;
    }
    final low = item['temperature'];
    final rain = item['precipitation_probability'];
    if (open == null) {
      final alone = days.putIfAbsent(day, () => entry..remove('temperature'));
      alone['templow'] ??= low;
      continue;
    }
    if (low is num) open['templow'] = low;
    final dayRain = open['precipitation_probability'];
    if (rain is num && (dayRain is! num || rain > dayRain)) {
      open['precipitation_probability'] = rain;
    }
    open = null;
  }
  return days.values.toList();
}
