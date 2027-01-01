import '../voice/ha_socket.dart' show HaError;

/// Home Assistant's error code for a `weather/subscribe_forecast` of a type
/// the weather entity has no forecast of, as `daily` for the National
/// Weather Service, whose entities have `hourly` and `twice_daily` only.
const forecastNotSupported = 'forecast_not_supported';

/// The forecast type that gives the days of a weather entity with
/// [supportedFeatures]: `daily` when it has one, as Home Assistant's own
/// card picks, else `twice_daily` for [foldTwiceDaily] when it has that,
/// else `hourly` for [foldHourly], as OpenWeatherMap's free forecast has
/// no other. `daily` too when the features are unknown or name none.
String daysForecastType(Object? supportedFeatures) {
  if (supportedFeatures is! int || supportedFeatures & 1 != 0) return 'daily';
  if (supportedFeatures & 4 != 0) return 'twice_daily';
  return supportedFeatures & 2 != 0 ? 'hourly' : 'daily';
}

/// Opens the forecast that gives a weather entity's days with [subscribe],
/// which is given the forecast type: [first], then the other types in turn
/// when Home Assistant has no forecast of that one.
///
/// Any other refusal is for now, as for an entity that is not loaded yet
/// after Home Assistant restarted (issue #2271). It is asked for again
/// after a wait that doubles from 2 seconds to a minute, for as long as
/// [wanted] says so, and [onWaiting] hears of the first one. Null when it
/// is not wanted any more. Throws when the entity has no forecast at all
/// or the connection is lost.
Future<T?> openDaysForecast<T>(
  Future<T> Function(String type) subscribe, {
  required bool Function() wanted,
  void Function(Object error)? onWaiting,
  String first = 'daily',
}) async {
  final types = {first, 'daily', 'twice_daily', 'hourly'};
  for (var asked = 0; ; asked++) {
    HaError? refused;
    for (final type in types) {
      if (!wanted()) return null;
      try {
        return await subscribe(type);
      } on HaError catch (e) {
        refused = e;
        if (e.code != forecastNotSupported) break;
      }
    }
    if (refused!.code == forecastNotSupported) throw refused;
    if (!wanted()) return null;
    if (asked == 0) onWaiting?.call(refused);
    await Future<void>.delayed(Duration(seconds: asked < 5 ? 2 << asked : 60));
  }
}

/// The forecast [raw] of [type] as days: a `daily` one as it came, a
/// `twice_daily` one through [foldTwiceDaily] and an `hourly` one through
/// [foldHourly].
Object? forecastDays(String type, Object? raw) => switch (type) {
  'twice_daily' => foldTwiceDaily(raw),
  'hourly' => foldHourly(raw),
  _ => raw,
};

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

/// The `hourly` forecast [raw] as a daily one, for an entity with no
/// daily and no twice daily forecast, as OpenWeatherMap's free forecast of
/// a reading every three hours: one day for each local date it has
/// readings of.
///
/// A day's `temperature` is the highest of its readings and its `templow`
/// the lowest, with no `templow` for a day of one reading. Its `condition`
/// is the one most of its readings from 6 in the morning to 9 at night
/// have, or most of them all for a day with none in those hours, and the
/// earlier one when two tie. `precipitation_probability` is the highest
/// and `precipitation` the sum. The first day is what is left of today.
/// The last one is left out when its readings stop before 3 in the
/// afternoon, since a high taken from a morning alone would read low.
List<Map<String, Object?>> foldHourly(Object? raw) {
  if (raw is! List) return const [];
  final days = <DateTime, List<(DateTime, Map)>>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final at = DateTime.tryParse('${item['datetime'] ?? ''}')?.toLocal();
    if (at == null) continue;
    (days[DateTime(at.year, at.month, at.day)] ??= []).add((at, item));
  }
  if (days.length > 1 && days.values.last.every((r) => r.$1.hour < 15)) {
    days.remove(days.keys.last);
  }
  return [
    for (final MapEntry(key: day, value: readings) in days.entries)
      _dayOfHours(day, readings),
  ];
}

Map<String, Object?> _dayOfHours(DateTime day, List<(DateTime, Map)> readings) {
  final temperatures = [
    for (final (_, r) in readings)
      if (r['temperature'] case final num t) t,
  ];
  num? most(String key, num Function(num a, num b) pick) {
    num? found;
    for (final (_, r) in readings) {
      if (r[key] case final num v) found = found == null ? v : pick(found, v);
    }
    return found;
  }

  final byDay = [
    for (final (at, r) in readings)
      if (at.hour >= 6 && at.hour < 21) r,
  ];
  final counts = <String, int>{};
  for (final r in byDay.isEmpty ? [for (final (_, r) in readings) r] : byDay) {
    if (r['condition'] case final String c) counts[c] = (counts[c] ?? 0) + 1;
  }
  String? condition;
  for (final MapEntry(:key, :value) in counts.entries) {
    if (condition == null || value > counts[condition]!) condition = key;
  }
  return {
    'datetime': day.toIso8601String(),
    'condition': ?condition,
    if (temperatures.isNotEmpty)
      'temperature': temperatures.reduce((a, b) => a > b ? a : b),
    if (temperatures.length > 1)
      'templow': temperatures.reduce((a, b) => a < b ? a : b),
    'precipitation_probability': ?most(
      'precipitation_probability',
      (a, b) => a > b ? a : b,
    ),
    'precipitation': ?most('precipitation', (a, b) => a + b),
  };
}
