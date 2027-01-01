import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/home_assistant/forecast.dart';
import 'package:kiosk_satellite/managers/voice/ha_socket.dart';

/// A moment of the device's own day [day] at [hour], as an integration
/// that stamps moments sends it.
String at(DateTime day, int hour) =>
    DateTime(day.year, day.month, day.day, hour).toUtc().toIso8601String();

void main() {
  group('opening the forecast of the days', () {
    HaError unsupported() => HaError('no', code: forecastNotSupported);
    HaError missing() => HaError('not found', code: 'invalid_entity_id');

    test('tries each type once and gives up with none', () async {
      final asked = <String>[];
      await expectLater(
        openDaysForecast<int>(
          (type) async {
            asked.add(type);
            throw unsupported();
          },
          first: 'hourly',
          wanted: () => true,
        ),
        throwsA(isA<HaError>()),
      );
      expect(asked, ['hourly', 'daily', 'twice_daily']);
    });

    test('a lost connection is not asked again', () async {
      await expectLater(
        openDaysForecast<int>(
          (_) async => throw StateError('closed'),
          wanted: () => true,
        ),
        throwsStateError,
      );
    });

    // Home Assistant restarted and the entity is not loaded yet (issue
    // #2271).
    test('asks again for an entity that is not loaded yet', () {
      fakeAsync((async) {
        final asked = <(int, String)>[];
        final waiting = <Object>[];
        var loaded = false;
        String? opened;
        openDaysForecast<String>(
          (type) async {
            asked.add((async.elapsed.inSeconds, type));
            if (!loaded) throw missing();
            if (type == 'daily') throw unsupported();
            return type;
          },
          wanted: () => true,
          onWaiting: waiting.add,
        ).then((v) => opened = v);
        async.elapse(const Duration(seconds: 190));
        expect(asked, [
          for (final at in [0, 2, 6, 14, 30, 62, 122, 182]) (at, 'daily'),
        ]);
        expect(waiting, hasLength(1));
        loaded = true;
        async.elapse(const Duration(minutes: 5));
        expect(asked.skip(8), [(242, 'daily'), (242, 'twice_daily')]);
        expect(opened, 'twice_daily');
      });
    });

    test('stops asking once it is not wanted', () {
      fakeAsync((async) {
        var asked = 0;
        var wanted = true;
        var done = false;
        openDaysForecast<int>((_) async {
          asked++;
          throw missing();
        }, wanted: () => wanted).then((v) => done = v == null);
        async.elapse(const Duration(seconds: 3));
        expect(asked, 2);
        wanted = false;
        async.elapse(const Duration(minutes: 5));
        expect(asked, 2);
        expect(done, isTrue);
      });
    });
  });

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

  test('days come from the daily forecast, else the twice daily or hourly', () {
    // Daily 1, hourly 2, twice daily 4.
    expect(daysForecastType(1), 'daily');
    expect(daysForecastType(3), 'daily');
    expect(daysForecastType(7), 'daily');
    // The National Weather Service: hourly and twice daily.
    expect(daysForecastType(6), 'twice_daily');
    expect(daysForecastType(4), 'twice_daily');
    // OpenWeatherMap's free forecast: hourly alone.
    expect(daysForecastType(2), 'hourly');
    // None and unknown are asked as before.
    expect(daysForecastType(0), 'daily');
    expect(daysForecastType(null), 'daily');
  });

  test('each forecast type comes back as days', () {
    final day = DateTime(2026, 12, 10);
    final daily = [
      {'datetime': at(day, 0), 'temperature': 9, 'templow': 2},
    ];
    expect(forecastDays('daily', daily), same(daily));
    final halves = [
      {'datetime': at(day, 6), 'is_daytime': true, 'temperature': 9},
      {'datetime': at(day, 18), 'is_daytime': false, 'temperature': 2},
    ];
    expect(forecastDays('twice_daily', halves), foldTwiceDaily(halves));
    final hours = [
      {'datetime': at(day, 9), 'temperature': 5},
      {'datetime': at(day, 15), 'temperature': 9},
    ];
    expect(forecastDays('hourly', hours), foldHourly(hours));
    expect((forecastDays('hourly', hours) as List).single['templow'], 5);
  });

  group('an hourly forecast as days', () {
    final today = DateTime(2026, 12, 10);
    final tomorrow = DateTime(2026, 12, 11);
    final after = DateTime(2026, 12, 12);
    Map<String, Object?> hour(
      DateTime day,
      int hour,
      num temperature, {
      String condition = 'cloudy',
      num? chance,
      num? rain,
    }) => {
      'datetime': at(day, hour),
      'condition': condition,
      'temperature': temperature,
      'precipitation_probability': ?chance,
      'precipitation': ?rain,
    };

    test('a day has the highest and the lowest of its readings', () {
      // Every three hours, as OpenWeatherMap's free forecast.
      final days = foldHourly([
        hour(today, 18, 7),
        hour(today, 21, 5),
        hour(tomorrow, 0, 3, condition: 'clear-night'),
        hour(tomorrow, 3, 1, condition: 'clear-night'),
        hour(tomorrow, 6, 2, condition: 'sunny', chance: 10),
        hour(tomorrow, 9, 6, condition: 'sunny', chance: 20, rain: .2),
        hour(tomorrow, 12, 11, condition: 'rainy', chance: 80, rain: 1.5),
        hour(tomorrow, 15, 12, condition: 'sunny', chance: 30),
        hour(tomorrow, 18, 8, condition: 'rainy', chance: 60, rain: .3),
        hour(tomorrow, 21, 4, condition: 'clear-night'),
      ]);
      expect(days, hasLength(2));
      // What is left of today.
      expect(days[0]['datetime'], today.toIso8601String());
      expect(days[0]['temperature'], 7);
      expect(days[0]['templow'], 5);
      expect(days[0]['condition'], 'cloudy');
      expect(days[1]['datetime'], tomorrow.toIso8601String());
      expect(days[1]['temperature'], 12);
      expect(days[1]['templow'], 1);
      // What most of the day's readings say, the nights left out.
      expect(days[1]['condition'], 'sunny');
      expect(days[1]['precipitation_probability'], 80);
      expect(days[1]['precipitation'], 2.0);
      expect(forecastDay(days[1]['datetime']), tomorrow);
    });

    test('a tie goes to the earlier condition', () {
      final days = foldHourly([
        hour(tomorrow, 9, 6, condition: 'rainy'),
        hour(tomorrow, 12, 9, condition: 'sunny'),
        hour(tomorrow, 15, 9, condition: 'sunny'),
        hour(tomorrow, 18, 7, condition: 'rainy'),
      ]);
      expect(days.single['condition'], 'rainy');
    });

    test('a night alone takes its own condition, and one reading no low', () {
      final days = foldHourly([hour(today, 23, 4, condition: 'clear-night')]);
      expect(days.single['condition'], 'clear-night');
      expect(days.single['temperature'], 4);
      expect(days.single, isNot(contains('templow')));
      expect(days.single, isNot(contains('precipitation')));
    });

    test('a last day that stops in the morning is left out', () {
      final hours = [
        hour(tomorrow, 9, 6),
        hour(tomorrow, 15, 10),
        hour(after, 0, 3),
        hour(after, 9, 5),
      ];
      expect(foldHourly(hours).map((d) => d['datetime']), [
        tomorrow.toIso8601String(),
      ]);
      // With a reading in the afternoon it stays.
      expect(foldHourly([...hours, hour(after, 15, 9)]), hasLength(2));
      // The only day is never left out.
      expect(foldHourly([hour(after, 9, 5)]), hasLength(1));
    });

    test('nothing to read is no days', () {
      expect(foldHourly(null), isEmpty);
      expect(
        foldHourly([
          'nope',
          {'datetime': 'nope'},
        ]),
        isEmpty,
      );
    });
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
