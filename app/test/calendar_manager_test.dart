import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_edits.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_manager.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_requests.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/voice/ha_socket.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Home Assistant as the calendar sees it: a subscription per calendar
/// that answers with the events at once and again on every change, or an
/// older Home Assistant that only answers calendar.get_events.
class _FakeSocket extends HaSocket {
  _FakeSocket({this.live = true}) : super(baseUrl: () => '', token: () => '');

  bool live;

  /// The calendars Home Assistant has not loaded yet, and whether it has
  /// not set up its calendars at all.
  final notLoaded = <String>{};
  bool noCalendarsYet = false;
  final subscriptions = <Map<String, Object?>>[];
  final listeners = <String, void Function(Map<String, Object?>)>{};
  final events = <String, List<Map<String, Object?>>>{};
  final requests = <Map<String, Object?>>[];

  /// Each calendar's supported_features, as its state carries them.
  final features = <String, int>{};
  int ended = 0;
  int refused = 0;

  /// The forecast types asked for, in order, the entries each one sends
  /// and whether the weather entity has no daily forecast.
  final forecastTypes = <String>[];
  final forecasts = <String, List<Map<String, Object?>>>{};
  bool noDaily = false;
  bool noTwiceDaily = false;

  /// Whether Home Assistant has not loaded the weather entity yet.
  bool noWeatherYet = false;

  @override
  bool get connected => true;

  void push(String entity) =>
      listeners[entity]?.call({'events': events[entity] ?? const []});

  @override
  Future<Future<void> Function()> subscribe(
    Map<String, Object?> command,
    void Function(Map<String, Object?> event) onEvent, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (command['type'] == 'calendar/event/subscribe') {
      if (!live || noCalendarsYet) {
        throw HaError('Unknown command.', code: 'unknown_command');
      }
      if (notLoaded.contains(command['entity_id'])) {
        refused++;
        throw HaError(
          'Calendar entity not found: ${command['entity_id']}',
          code: 'not_found',
        );
      }
    }
    // The people's pictures and the calendars' features: the states
    // right after the result, as Home Assistant sends them.
    if (command['type'] == 'subscribe_entities') {
      final ids = (command['entity_ids'] as List).cast<String>();
      Future.microtask(
        () => onEvent({
          'a': {
            for (final id in ids)
              id: {
                'a': {'supported_features': ?features[id]},
              },
          },
        }),
      );
      return () async {};
    }
    if (command['type'] == 'weather/subscribe_forecast') {
      final type = '${command['forecast_type']}';
      forecastTypes.add(type);
      if (noWeatherYet) {
        throw HaError(
          'Weather entity not found: ${command['entity_id']}',
          code: 'invalid_entity_id',
        );
      }
      if ((noDaily && type == 'daily') ||
          (noTwiceDaily && type == 'twice_daily')) {
        throw HaError(
          'The weather entity does not support forecast type: $type',
          code: 'forecast_not_supported',
        );
      }
      Future.microtask(
        () => onEvent({'type': type, 'forecast': forecasts[type] ?? const []}),
      );
      return () async {};
    }
    subscriptions.add(command);
    final entity = '${command['entity_id']}';
    if (command['type'] == 'calendar/event/subscribe') {
      listeners[entity] = onEvent;
      // Home Assistant sends the window's events right after the result.
      Future.microtask(() => push(entity));
    }
    return () async {
      ended++;
      listeners.remove(entity);
    };
  }

  @override
  Future<Object?> request(
    Map<String, Object?> command, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    requests.add(command);
    if (noCalendarsYet) {
      throw HaError(
        'Service calendar.get_events not found.',
        code: 'not_found',
      );
    }
    final ids = ((command['target'] as Map)['entity_id'] as List)
        .cast<String>();
    return {
      'response': {
        for (final id in ids) id: {'events': events[id] ?? const []},
      },
    };
  }

  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsManager settings;
  late CalendarManager calendar;
  late _FakeSocket socket;

  Future<void> build({bool live = true}) async {
    SharedPreferences.setMockInitialValues({
      'ks.calendar.calendars': jsonEncode([
        {'entity': 'calendar.leo', 'name': 'Leo', 'color': '168,122,31'},
        {'entity': 'calendar.sam', 'name': 'Sam', 'color': '192,97,58'},
        {
          'entity': 'calendar.work',
          'name': 'Work',
          'color': '76,111,165',
          'on': false,
        },
      ]),
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    for (final name in ['screenOn', 'bringToFront', 'stopScreensaver']) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (_) async => const CommandResult.ok(),
        ),
      );
    }
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    socket = _FakeSocket(live: live);
    calendar = CalendarManager(bus, commands, log, settings, socket: socket);
    await calendar.init();
  }

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  final soccer = {
    'summary': 'Soccer practice',
    'start': '2026-10-19T16:00:00-05:00',
    'end': '2026-10-19T17:30:00-05:00',
    'uid': 'shared-1',
  };

  test('nothing reaches Home Assistant until a screen watches', () async {
    await build();
    await settle();
    expect(socket.subscriptions, isEmpty);
    expect(calendar.snapshot.value.link, CalendarLink.idle);
  });

  test('each calendar\'s features come with the people\'s pictures', () async {
    await build();
    socket.features['calendar.leo'] = calendarCreates | calendarUpdates;
    socket.features['calendar.sam'] = 0;
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(calendar.calendarAllows('calendar.leo', calendarCreates), isTrue);
    expect(calendar.calendarAllows('calendar.leo', calendarDeletes), isFalse);
    expect(calendar.calendarAllows('calendar.sam', calendarCreates), isFalse);
    // One not read yet is left to Home Assistant to refuse.
    expect(calendar.calendarAllows('calendar.maya', calendarCreates), isTrue);
    calendar.unwatch(holder);
  });

  test('a calendar marked Read only takes nothing from this kiosk', () async {
    await build();
    await calendar.saveCalendars([
      for (final c in calendar.calendars.value)
        c.entity == 'calendar.leo' ? c.copyWith(readOnly: true) : c,
    ]);
    await settle();
    expect(calendar.source('calendar.leo')!.readOnly, isTrue);
    for (final feature in [calendarCreates, calendarUpdates, calendarDeletes]) {
      expect(calendar.calendarAllows('calendar.leo', feature), isFalse);
      expect(calendar.calendarAllows('calendar.sam', feature), isTrue);
    }
    // Its integration still takes them: the switch is this kiosk's.
    expect(calendar.integrationAllows('calendar.leo', calendarCreates), isTrue);
    final draft = CalendarDraft(
      summary: 'Dentist',
      start: DateTime(2026, 10, 22, 16),
      end: DateTime(2026, 10, 22, 17),
      allDay: false,
    );
    final event = CalendarEvent(
      summary: 'Dentist',
      start: draft.start,
      end: draft.end,
      allDay: false,
      calendars: const ['calendar.leo'],
      uid: 'a',
    );
    // The backstop under the screen and voice: nothing is sent.
    await expectLater(
      calendar.createEvent('calendar.leo', draft),
      throwsStateError,
    );
    await expectLater(
      calendar.updateEvent('calendar.leo', event, draft),
      throwsStateError,
    );
    await expectLater(
      calendar.deleteEvent('calendar.leo', event, 'this'),
      throwsStateError,
    );
    expect(socket.requests, isEmpty);
  });

  test('each calendar that is on gets a subscription for the span', () async {
    await build();
    socket.events['calendar.leo'] = [soccer];
    socket.events['calendar.sam'] = [
      soccer,
      {
        'summary': 'Book club',
        'start': '2026-10-20T19:00:00-05:00',
        'end': '2026-10-20T20:30:00-05:00',
      },
    ];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(socket.subscriptions.map((s) => s['entity_id']), [
      'calendar.leo',
      'calendar.sam',
    ]);
    expect(socket.subscriptions.first['start'], endsWith('Z'));
    final s = calendar.snapshot.value;
    expect(s.link, CalendarLink.live);
    expect(s.events, hasLength(2));
    final shared = s.events.firstWhere((e) => e.summary == 'Soccer practice');
    expect(shared.calendars, ['calendar.leo', 'calendar.sam']);

    // A change in Home Assistant arrives on the subscription.
    socket.events['calendar.sam'] = [soccer];
    socket.push('calendar.sam');
    await settle();
    expect(calendar.snapshot.value.events, hasLength(1));

    // The last screen lets go: the subscriptions end.
    calendar.unwatch(holder);
    await settle();
    expect(socket.ended, 2);
    expect(calendar.snapshot.value.link, CalendarLink.idle);
  });

  test('the weather comes from the daily forecast', () async {
    await build();
    await settings.set(defs.calendarWeatherEntity, 'weather.home');
    socket.forecasts['daily'] = [
      {
        'datetime': '2026-10-19T00:00:00+00:00',
        'condition': 'sunny',
        'temperature': 68,
        'templow': 54,
      },
    ];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(socket.forecastTypes, ['daily']);
    final day = calendar.forecast.value[DateTime(2026, 10, 19)]!;
    expect(day.high, 68);
    expect(day.low, 54);
    calendar.unwatch(holder);
  });

  // Home Assistant restarted and its weather entity is not loaded yet
  // (issue #2271).
  test('the weather comes once its entity is loaded', () async {
    await build();
    await settings.set(defs.calendarWeatherEntity, 'weather.home');
    socket.noWeatherYet = true;
    socket.forecasts['daily'] = [
      {
        'datetime': '2026-10-19T00:00:00+00:00',
        'condition': 'sunny',
        'temperature': 68,
        'templow': 54,
      },
    ];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(socket.forecastTypes, ['daily']);
    expect(calendar.forecast.value, isEmpty);
    socket.noWeatherYet = false;
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(socket.forecastTypes, ['daily', 'daily']);
    expect(calendar.forecast.value[DateTime(2026, 10, 19)]!.high, 68);
    calendar.unwatch(holder);
  });

  test('an entity with no daily forecast gives its twice daily one', () async {
    await build();
    await settings.set(defs.calendarWeatherEntity, 'weather.knyc');
    socket.noDaily = true;
    String at(int hour) =>
        DateTime(2026, 10, 19, hour).toUtc().toIso8601String();
    socket.forecasts['twice_daily'] = [
      {
        'datetime': at(6),
        'is_daytime': true,
        'condition': 'sunny',
        'temperature': 68,
      },
      {
        'datetime': at(18),
        'is_daytime': false,
        'condition': 'clear-night',
        'temperature': 54,
      },
    ];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(socket.forecastTypes, ['daily', 'twice_daily']);
    final day = calendar.forecast.value[DateTime(2026, 10, 19)]!;
    expect(day.condition, 'sunny');
    expect(day.high, 68);
    expect(day.low, 54);
    expect(calendar.forecast.value, hasLength(1));
    calendar.unwatch(holder);
  });

  test('an entity with only an hourly forecast gives it as days', () async {
    await build();
    await settings.set(defs.calendarWeatherEntity, 'weather.openweathermap');
    socket
      ..noDaily = true
      ..noTwiceDaily = true;
    String at(int hour) =>
        DateTime(2026, 10, 19, hour).toUtc().toIso8601String();
    socket.forecasts['hourly'] = [
      {'datetime': at(9), 'condition': 'sunny', 'temperature': 61},
      {'datetime': at(12), 'condition': 'sunny', 'temperature': 68},
      {'datetime': at(15), 'condition': 'rainy', 'temperature': 66},
      {'datetime': at(21), 'condition': 'clear-night', 'temperature': 54},
    ];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(socket.forecastTypes, ['daily', 'twice_daily', 'hourly']);
    final day = calendar.forecast.value[DateTime(2026, 10, 19)]!;
    expect(day.condition, 'sunny');
    expect(day.high, 68);
    expect(day.low, 54);
    expect(calendar.forecast.value, hasLength(1));
    calendar.unwatch(holder);
  });

  test('a span inside the subscribed one needs no new subscription', () async {
    await build();
    calendar.watch(Object(), DateTime(2026, 10, 1), DateTime(2026, 11, 1));
    await settle();
    final count = socket.subscriptions.length;
    calendar.watch(Object(), DateTime(2026, 10, 19), DateTime(2026, 10, 20));
    await settle();
    expect(socket.subscriptions.length, count);
  });

  test(
    'spans apart get their own subscriptions, spans that touch one',
    () async {
      await build();
      socket.events['calendar.leo'] = [soccer];
      final week = Object(), today = Object();
      calendar.watch(week, DateTime(2027, 6, 1), DateTime(2027, 6, 22));
      calendar.watch(today, DateTime(2026, 10, 19), DateTime(2026, 10, 20));
      await settle();
      final leo = [
        for (final s in socket.subscriptions)
          if (s['entity_id'] == 'calendar.leo') s,
      ];
      expect(leo.map((s) => s['start']), [
        DateTime(2026, 10, 19).toUtc().toIso8601String(),
        DateTime(2027, 6, 1).toUtc().toIso8601String(),
      ]);
      expect(
        leo.first['end'],
        DateTime(2026, 10, 20).toUtc().toIso8601String(),
      );
      // An event both spans answer with comes out once.
      expect(calendar.snapshot.value.events, hasLength(1));

      socket.subscriptions.clear();
      calendar.watch(week, DateTime(2026, 10, 20), DateTime(2026, 11, 3));
      await settle();
      expect(socket.subscriptions, hasLength(2));
      expect(
        socket.subscriptions.first['start'],
        DateTime(2026, 10, 19).toUtc().toIso8601String(),
      );
      expect(
        socket.subscriptions.first['end'],
        DateTime(2026, 11, 3).toUtc().toIso8601String(),
      );
      await calendar.dispose();
    },
  );

  test('polling asks for each span', () async {
    await build(live: false);
    socket.events['calendar.leo'] = [soccer];
    calendar.watch(Object(), DateTime(2027, 6, 1), DateTime(2027, 6, 22));
    calendar.watch(Object(), DateTime(2026, 10, 19), DateTime(2026, 10, 20));
    await settle();
    expect(socket.requests, hasLength(2));
    expect(calendar.snapshot.value.events, hasLength(1));
    await calendar.dispose();
  });

  test('show only one calendar, then all of them', () async {
    await build();
    await calendar.showOnly('calendar.sam');
    expect(calendar.hidden.value, {'calendar.leo'});
    await calendar.showOnly(null);
    expect(calendar.hidden.value, isEmpty);
  });

  // Home Assistant restarted and has not loaded every calendar yet.
  test('the events of a calendar come once it is loaded', () async {
    await build();
    socket.events['calendar.leo'] = [soccer];
    socket.events['calendar.sam'] = [
      {
        'summary': 'Book club',
        'start': '2026-10-20T19:00:00-05:00',
        'end': '2026-10-20T20:30:00-05:00',
      },
    ];
    socket.features['calendar.sam'] = 0;
    socket.notLoaded.add('calendar.sam');
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    List<String> shown() => [
      for (final e in calendar.snapshot.value.events) e.summary,
    ];
    expect(shown(), ['Soccer practice']);
    expect(calendar.snapshot.value.link, CalendarLink.live);

    socket.notLoaded.clear();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    await settle();
    expect(shown(), ['Soccer practice', 'Book club']);
    // Only the late one was asked for again, and its changes arrive.
    expect(socket.refused, 1);
    expect(socket.subscriptions.map((s) => s['entity_id']), [
      'calendar.leo',
      'calendar.sam',
    ]);
    socket.events['calendar.sam'] = [];
    socket.push('calendar.sam');
    expect(shown(), ['Soccer practice']);

    calendar.unwatch(holder);
    await settle();
    expect(socket.ended, 2);
  });

  test(
    'a calendar that is not there is not asked for with no screen',
    () async {
      await build();
      socket.notLoaded.add('calendar.sam');
      final holder = Object();
      calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
      await settle();
      expect(socket.refused, 1);
      calendar.unwatch(holder);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(socket.refused, 1);
    },
  );

  // Right after a restart Home Assistant knows no calendar command either,
  // like one older than 2026.5.
  test('calendars that are not set up yet go live, not polled', () async {
    await build();
    socket.noCalendarsYet = true;
    socket.events['calendar.leo'] = [soccer];
    final holder = Object();
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(calendar.snapshot.value.link, CalendarLink.offline);
    socket.noCalendarsYet = false;
    // What the link check does once it finds the link offline.
    calendar.watch(holder, DateTime(2026, 10, 18), DateTime(2026, 10, 26));
    await settle();
    expect(calendar.snapshot.value.link, CalendarLink.live);
    expect(calendar.snapshot.value.events, hasLength(1));
    calendar.unwatch(holder);
  });

  test('an older Home Assistant is asked with calendar.get_events', () async {
    await build(live: false);
    socket.events['calendar.leo'] = [soccer];
    calendar.watch(Object(), DateTime(2026, 10, 18), DateTime(2026, 10, 25));
    await settle();
    expect(calendar.snapshot.value.link, CalendarLink.polled);
    expect(socket.requests.single['service'], 'get_events');
    expect(calendar.snapshot.value.events.single.summary, 'Soccer practice');
    calendar.unwatch(calendar);
    await calendar.dispose();
  });

  test('hiding a calendar is kept per kiosk', () async {
    await build();
    await calendar.setHidden('calendar.sam', true);
    expect(calendar.hidden.value, {'calendar.sam'});
    expect(jsonDecode(settings.get(defs.calendarHidden)), ['calendar.sam']);
    expect(defs.calendarHidden.perDevice, isTrue);
    await calendar.setHidden('calendar.sam', false);
    expect(calendar.hidden.value, isEmpty);
  });

  test('openCalendar opens on the view and day asked for', () async {
    await build();
    final result = await calendar.commands.execute('openCalendar', {
      'view': 'month',
      'date': '2026-10-31',
    });
    expect(result.ok, isTrue);
    expect(calendar.visible.value, isTrue);
    expect(calendar.opening.view, 'month');
    expect(calendar.opening.date, DateTime(2026, 10, 31));
    await calendar.commands.execute('hideCalendar', const {});
    expect(calendar.visible.value, isFalse);
  });
}
