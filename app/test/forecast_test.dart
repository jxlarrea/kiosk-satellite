import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/home_assistant/forecast.dart';

/// A moment of the device's own day [day] at [hour], as an integration
/// that stamps moments sends it.
String at(DateTime day, int hour) =>
    DateTime(day.year, day.month, day.day, hour).toUtc().toIso8601String();

void main() {
  group('the day of a daily entry', () {
    test('midnight UTC names its date in every time zone', () {
      // Open-Meteo's stamp. West of UTC its local time is the evening
      // before, which labeled every day one early (issue #1823).
      expect(forecastDay('2026-12-10T00:00:00+00:00'), DateTime(2026, 12, 10));
      expect(forecastDay('2026-12-10T00:00:00Z'), DateTime(2026, 12, 10));
    });

    test('a moment is read in local time', () {
      final day = DateTime(2026, 12, 10);
      // Local midnight and local noon, as most integrations send.
      expect(forecastDay(at(day, 0)), day);
      expect(forecastDay(at(day, 12)), day);
      expect(forecastDay(at(day, 23)), day);
    });

    test('a date or a time with no zone is taken as written', () {
      expect(forecastDay('2026-12-10'), DateTime(2026, 12, 10));
      expect(forecastDay('2026-12-10T18:30:00'), DateTime(2026, 12, 10));
    });

    test('nothing to read is no day', () {
      expect(forecastDay(null), isNull);
      expect(forecastDay('nope'), isNull);
    });
  });

  test('days come from the daily forecast, else from the twice daily one', () {
    // Daily 1, hourly 2, twice daily 4.
    expect(daysForecastType(1), 'daily');
    expect(daysForecastType(3), 'daily');
    expect(daysForecastType(7), 'daily');
    // The National Weather Service: hourly and twice daily.
    expect(daysForecastType(6), 'twice_daily');
    expect(daysForecastType(4), 'twice_daily');
    // Hourly alone, none and unknown are asked as before.
    expect(daysForecastType(2), 'daily');
    expect(daysForecastType(0), 'daily');
    expect(daysForecastType(null), 'daily');
  });

  group('a twice daily forecast as days', () {
    final today = DateTime(2026, 12, 10);
    final tomorrow = DateTime(2026, 12, 11);
    final after = DateTime(2026, 12, 12);
    Map<String, Object?> half(
      DateTime day,
      int hour, {
      required bool daytime,
      required num temperature,
      String condition = 'sunny',
      num? rain,
    }) => {
      'datetime': at(day, hour),
      'is_daytime': daytime,
      'condition': condition,
      'temperature': temperature,
      'precipitation_probability': ?rain,
    };

    test('each day takes the night after it as its low', () {
      final days = foldTwiceDaily([
        half(today, 6, daytime: true, temperature: 52, rain: 10),
        half(
          today,
          18,
          daytime: false,
          temperature: 35,
          condition: 'rainy',
          rain: 60,
        ),
        half(tomorrow, 6, daytime: true, temperature: 48, rain: 30),
        half(tomorrow, 18, daytime: false, temperature: 31, rain: 20),
      ]);
      expect(days, hasLength(2));
      expect(forecastDay(days[0]['datetime']), today);
      expect(days[0]['temperature'], 52);
      expect(days[0]['templow'], 35);
      // The day's own condition, and the wetter half's chance of rain.
      expect(days[0]['condition'], 'sunny');
      expect(days[0]['precipitation_probability'], 60);
      expect(days[0].containsKey('is_daytime'), isFalse);
      expect(forecastDay(days[1]['datetime']), tomorrow);
      expect(days[1]['temperature'], 48);
      expect(days[1]['templow'], 31);
      expect(days[1]['precipitation_probability'], 30);
    });

    test('in the evening today is the night alone, with a low only', () {
      final days = foldTwiceDaily([
        half(today, 18, daytime: false, temperature: 35, condition: 'cloudy'),
        half(tomorrow, 6, daytime: true, temperature: 48),
        half(tomorrow, 18, daytime: false, temperature: 31),
        half(after, 6, daytime: true, temperature: 50),
      ]);
      expect(days, hasLength(3));
      expect(forecastDay(days[0]['datetime']), today);
      expect(days[0].containsKey('temperature'), isFalse);
      expect(days[0]['templow'], 35);
      expect(days[0]['condition'], 'cloudy');
      expect(days[1]['temperature'], 48);
      expect(days[1]['templow'], 31);
      // The list ends on a day: a high and no low.
      expect(forecastDay(days[2]['datetime']), after);
      expect(days[2]['temperature'], 50);
      expect(days[2].containsKey('templow'), isFalse);
    });

    test('the rest of last night is not today\'s low', () {
      final days = foldTwiceDaily([
        half(today, 2, daytime: false, temperature: 30),
        half(today, 6, daytime: true, temperature: 52),
        half(today, 18, daytime: false, temperature: 35),
      ]);
      expect(days, hasLength(1));
      expect(days.single['temperature'], 52);
      expect(days.single['templow'], 35);
    });

    test('an entry with no is_daytime counts as a day', () {
      final days = foldTwiceDaily([
        {'datetime': at(today, 6), 'temperature': 52},
        half(today, 18, daytime: false, temperature: 35),
      ]);
      expect(days.single['temperature'], 52);
      expect(days.single['templow'], 35);
    });

    test('nothing to read is no days', () {
      expect(foldTwiceDaily(null), isEmpty);
      expect(
        foldTwiceDaily([
          'nope',
          {'datetime': 'nope'},
        ]),
        isEmpty,
      );
    });
  });
}
