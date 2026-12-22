import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_manager.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A ring from start to Stop, Snooze or Silence after, driven by a clock
/// the test moves: what rings, what it holds on the way (the screen, the
/// screensaver, the stop word, the brightness) and what survives a
/// restart. The native side is absent here, so only Dart's own timing and
/// the commands it reaches for are checked. 2026-10-02 is a Friday.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late SettingsManager settings;
  late AlarmManager alarms;
  late List<(String, Map<String, Object?>)> calls;
  late List<VoiceInteractionChanged> holds;
  late List<HaEventRequested> haEvents;
  late DateTime now;
  late CommandRegistry registry;
  var takeoverOk = true;

  Future<void> build(
    List<Map<String, Object?>> list, {
    Map<String, Object> extra = const {},
    Future<Uint8List?> Function(String, String, String, String)? tts,
    bool Function(String mode)? takesAlarms,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.alarms.list': jsonEncode(list),
      ...extra,
    });
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    registry = commands;
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    calls = [];
    holds = [];
    haEvents = [];
    bus.on<VoiceInteractionChanged>().listen(holds.add);
    bus.on<HaEventRequested>().listen(haEvents.add);
    for (final name in [
      'bringToFront',
      'screenOn',
      'stopScreensaver',
      'alarmBrightness',
      'setStopWordArmed',
      'alarmTakeover',
      'holdScreensaver',
    ]) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (p) async {
            calls.add((name, p));
            if (name == 'alarmTakeover' && p['phase'] != null && !takeoverOk) {
              return const CommandResult.fail('refused');
            }
            return const CommandResult.ok();
          },
        ),
      );
    }
    alarms = AlarmManager(
      bus,
      commands,
      log,
      settings,
      clock: () => now,
      tts: tts,
    );
    if (takesAlarms != null) alarms.screensaverTakesAlarms = takesAlarms;
    await alarms.init();
    await pumpEventQueue();
  }

  tearDown(() async {
    await alarms.dispose();
  });

  Map<String, Object?> daily(
    String time, {
    String id = 'a',
    bool sunrise = false,
    String label = '',
  }) => {
    'id': id,
    'time': time,
    'days': [0, 1, 2, 3, 4, 5, 6],
    'label': label,
    'sunrise': sunrise,
    'on': true,
  };

  Iterable<String> named(String name) =>
      calls.where((c) => c.$1 == name).map((c) => jsonEncode(c.$2));

  test('openAlarms with alarm next asks the list for the next alarm', () async {
    now = DateTime(2026, 10, 2, 6, 0);
    await build([daily('09:00', id: 'late'), daily('07:00', id: 'early')]);
    expect((await registry.execute('openAlarms', const {})).ok, isTrue);
    expect(alarms.focus.value, isNull);
    expect(alarms.visible.value, isTrue);
    alarms.visible.value = false;
    expect(
      (await registry.execute('openAlarms', {'alarm': 'next'})).ok,
      isTrue,
    );
    expect(alarms.focus.value, 'early');
    expect(alarms.visible.value, isTrue);
    expect(
      (await registry.execute('openAlarms', {'alarm': 'late'})).ok,
      isFalse,
    );
  });

  test('openAlarms with alarm next and none set opens the list', () async {
    now = DateTime(2026, 10, 2, 6, 0);
    await build([]);
    await registry.execute('openAlarms', {'alarm': 'next'});
    expect(alarms.focus.value, isNull);
    expect(alarms.visible.value, isTrue);
  });

  test('a due alarm rings, comes forward and arms the stop word', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00', label: 'Wake up')]);
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.ids, ['a']);
    expect(s.labels, ['Wake up']);
    expect(s.takeover, isNull);
    expect(s.ownView, isTrue);
    expect(named('bringToFront'), isNotEmpty);
    expect(
      named('setStopWordArmed'),
      contains('{"armed":true,"holder":"alarm"}'),
    );
    expect(holds.single.active, isTrue);
    expect(holds.single.reason, 'alarm');
    expect(holds.single.source, InteractionSource.command);
  });

  test('an alarm is not due before its minute or long after it', () async {
    now = DateTime(2026, 10, 2, 6, 59, 30);
    await build([daily('07:00')]);
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
    // Asleep through the whole Silence after window: skipped, not late.
    now = DateTime(2026, 10, 2, 7, 11);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.idle);
  });

  test(
    'snooze holds it off for the snooze length, then it rings again',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')]);
      expect(await alarms.snooze(), isTrue);
      var s = alarms.status.value;
      expect(s.phase, AlarmPhase.snoozed);
      expect(s.snoozedUntil, DateTime(2026, 10, 2, 7, 10, 5));
      expect(s.next?.at, DateTime(2026, 10, 2, 7, 10, 5));
      expect(holds.last.active, isFalse);
      now = DateTime(2026, 10, 2, 7, 10, 6);
      await alarms.check();
      s = alarms.status.value;
      expect(s.phase, AlarmPhase.ringing);
      expect(s.ids, ['a']);
    },
  );

  test('any snooze length from the slider holds it off (#1585)', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')]);
    await settings.set(defs.alarmsSnoozeMinutes, 3);
    expect(await alarms.snooze(), isTrue);
    expect(alarms.status.value.snoozedUntil, DateTime(2026, 10, 2, 7, 3, 5));
  });

  test('stop ends it and the same ring never comes back', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')]);
    expect(await alarms.stop(), isTrue);
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(named('setStopWordArmed').last, '{"armed":false,"holder":"alarm"}');
    now = DateTime(2026, 10, 2, 7, 1);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
  });

  test('the stop word stops a ringing alarm by default', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')]);
    bus.publish(const StopWordDetected());
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
  });

  test('the stop word can snooze a ringing alarm instead (#2084)', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')], extra: {'ks.alarms.stop_word': 'snooze'});
    bus.publish(const StopWordDetected());
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.snoozed);
    final until = DateTime(2026, 10, 2, 7, 10, 5);
    expect(alarms.status.value.snoozedUntil, until);
    expect(named('setStopWordArmed').last, '{"armed":false,"holder":"alarm"}');

    // A "stop" meant for something else leaves the snooze alone.
    now = DateTime(2026, 10, 2, 7, 5);
    bus.publish(const StopWordDetected());
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.snoozed);
    expect(alarms.status.value.snoozedUntil, until);

    // The second ring listens for it again.
    now = DateTime(2026, 10, 2, 7, 10, 6);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    expect(named('setStopWordArmed').last, '{"armed":true,"holder":"alarm"}');
    bus.publish(const StopWordDetected());
    await pumpEventQueue();
    expect(alarms.status.value.snoozedUntil, DateTime(2026, 10, 2, 7, 20, 6));
  });

  test('the stop word can leave a ringing alarm alone (#2084)', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')], extra: {'ks.alarms.stop_word': 'ignore'});
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    expect(named('setStopWordArmed'), isEmpty);

    // Heard for a timer that rings at the same time.
    bus.publish(const StopWordDetected());
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.ringing);

    // A new pick counts for the ring going on.
    await settings.set(defs.alarmsStopWord, 'stop');
    await pumpEventQueue();
    expect(named('setStopWordArmed').last, '{"armed":true,"holder":"alarm"}');
    await settings.set(defs.alarmsStopWord, 'ignore');
    await pumpEventQueue();
    expect(named('setStopWordArmed').last, '{"armed":false,"holder":"alarm"}');
    expect(await alarms.stop(), isTrue);
    expect(alarms.status.value.phase, AlarmPhase.idle);
  });

  test('silence after ends a ring nobody stops, as stopped', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')]);
    now = DateTime(2026, 10, 2, 7, 10, 6);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.idle);
  });

  test('a one time alarm turns itself off once it rings', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([
      {'id': 'o', 'time': '07:00', 'date': '2026-10-02', 'on': true},
    ]);
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    final stored = decodeAlarms(settings.get(defs.alarmsList)).single;
    expect(stored.on, isFalse);
    expect(stored.date, isNull);
  });

  test('saving a one time alarm dates it to its next ring', () async {
    now = DateTime(2026, 10, 2, 9);
    await build(const []);
    final saved = await alarms.save(const Alarm(id: 'n', hour: 8, minute: 0));
    expect(saved.date, '2026-10-03');
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 8));
  });

  test('Clock with Let alarms take over rings on the screensaver', () async {
    takeoverOk = true;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {'ks.screensaver.enabled': true, 'ks.screensaver.mode': 'clock'},
    );
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.takeover, 'clock');
    expect(s.ownView, isFalse);
    expect(named('alarmTakeover'), contains('{"phase":"ringing"}'));
    expect(holds.last.source, InteractionSource.native);
    await alarms.stop();
    expect(named('alarmTakeover').last, '{"phase":null}');
  });

  test('a refused takeover falls back to the alarm own view', () async {
    takeoverOk = false;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': 'weather_mood',
      },
    );
    expect(alarms.status.value.takeover, isNull);
    expect(alarms.status.value.ownView, isTrue);
    expect(holds.last.source, InteractionSource.command);
    takeoverOk = true;
  });

  test('the takeover switch off keeps the own view', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': 'clock',
        'ks.screensaver.clock_alarm_takeover': false,
      },
    );
    expect(alarms.status.value.takeover, isNull);
    expect(named('alarmTakeover'), isEmpty);
  });

  // Issue #1794: a plugin screensaver published to take alarms rings like
  // Clock does, with no setting of its own.
  const pluginMode = 'plugin:bedside:clock';

  test('a plugin screensaver that takes alarms rings on itself', () async {
    takeoverOk = true;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': pluginMode,
      },
      takesAlarms: (mode) => mode == pluginMode,
    );
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.takeover, pluginMode);
    expect(s.ownView, isFalse);
    expect(named('alarmTakeover'), contains('{"phase":"ringing"}'));
    expect(holds.last.source, InteractionSource.native);
    await alarms.stop();
    expect(named('alarmTakeover').last, '{"phase":null}');
  });

  test('a plugin screensaver that does not take alarms keeps the own '
      'view', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': pluginMode,
      },
    );
    expect(alarms.status.value.takeover, isNull);
    expect(alarms.status.value.ownView, isTrue);
    expect(named('alarmTakeover'), isEmpty);
  });

  test('a ring moves to the own view when its plugin screensaver '
      'goes', () async {
    takeoverOk = true;
    var published = true;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': pluginMode,
      },
      takesAlarms: (mode) => published && mode == pluginMode,
    );
    expect(alarms.status.value.takeover, pluginMode);
    // A change that leaves the renderer in place changes nothing.
    await alarms.screensaversChanged();
    expect(alarms.status.value.takeover, pluginMode);
    expect(holds.last.source, InteractionSource.native);
    published = false;
    await alarms.screensaversChanged();
    await pumpEventQueue();
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.takeover, isNull);
    expect(s.ownView, isTrue);
    expect(named('alarmTakeover').last, '{"phase":null}');
    expect(holds.last.active, isTrue);
    expect(holds.last.source, InteractionSource.command);
  });

  test('a renderer change leaves a ring on Clock alone', () async {
    takeoverOk = true;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(
      [daily('07:00')],
      extra: {'ks.screensaver.enabled': true, 'ks.screensaver.mode': 'clock'},
    );
    await alarms.screensaversChanged();
    expect(alarms.status.value.takeover, 'clock');
  });

  group('The screensaver changes under an alarm (#1961)', () {
    // Clock overnight, Immich from 06:50, with a sunrise from 06:30 to its
    // ring at 07:00.
    Future<void> sunriseOnClock() async {
      takeoverOk = true;
      now = DateTime(2026, 10, 2, 6, 45);
      await build(
        [daily('07:00', sunrise: true)],
        extra: {
          'ks.screensaver.enabled': true,
          'ks.screensaver.mode': 'clock',
          'ks.screensaver.schedule_enabled': true,
          'ks.screensaver.schedule':
              '[{"at":"00:00","mode":"clock"},{"at":"06:50","mode":"immich"}]',
        },
      );
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(alarms.status.value.takeover, 'clock');
    }

    test('a sunrise on Clock moves to the own view when the schedule '
        'puts Immich up and its ring stays there', () async {
      await sunriseOnClock();
      now = DateTime(2026, 10, 2, 6, 50, 1);
      bus.publish(const ScreensaverViewChanged(view: 'immich'));
      await pumpEventQueue();
      var s = alarms.status.value;
      expect(s.phase, AlarmPhase.sunrise);
      expect(s.takeover, isNull);
      expect(s.ownView, isTrue);
      expect(named('alarmTakeover').last, '{"phase":null}');
      expect(holds.last.active, isTrue);
      expect(holds.last.source, InteractionSource.command);
      // The own view dismissing the screensaver does not end the sunrise.
      bus.publish(const ScreensaverStateChanged(active: false));
      await pumpEventQueue();
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      calls.clear();
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      s = alarms.status.value;
      expect(s.phase, AlarmPhase.ringing);
      expect(s.takeover, isNull);
      expect(s.ownView, isTrue);
      expect(named('alarmTakeover'), isEmpty);
    });

    test('a ring on Clock moves to the own view when the schedule puts '
        'Immich up', () async {
      takeoverOk = true;
      now = DateTime(2026, 10, 2, 6, 49, 5);
      await build(
        [daily('06:49')],
        extra: {
          'ks.screensaver.enabled': true,
          'ks.screensaver.mode': 'clock',
          'ks.screensaver.schedule_enabled': true,
          'ks.screensaver.schedule':
              '[{"at":"00:00","mode":"clock"},{"at":"06:50","mode":"immich"}]',
        },
      );
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      expect(alarms.status.value.takeover, 'clock');
      now = DateTime(2026, 10, 2, 6, 50, 1);
      bus.publish(const ScreensaverViewChanged(view: 'immich'));
      await pumpEventQueue();
      final s = alarms.status.value;
      expect(s.phase, AlarmPhase.ringing);
      expect(s.takeover, isNull);
      expect(s.ownView, isTrue);
      expect(named('alarmTakeover').last, '{"phase":null}');
      expect(holds.last.source, InteractionSource.command);
    });

    test('a view change that keeps Clock in force changes nothing', () async {
      await sunriseOnClock();
      bus.publish(const ScreensaverViewChanged(view: 'clock'));
      bus.publish(const ScreensaverViewChanged(view: 'blank'));
      await pumpEventQueue();
      expect(alarms.status.value.takeover, 'clock');
      expect(named('alarmTakeover'), isNot(contains('{"phase":null}')));
      expect(holds.last.source, InteractionSource.native);
    });

    test('a ring on Clock carries on on Weather Mood when it takes alarms '
        'too', () async {
      takeoverOk = true;
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(
        [daily('07:00')],
        extra: {'ks.screensaver.enabled': true, 'ks.screensaver.mode': 'clock'},
      );
      expect(alarms.status.value.takeover, 'clock');
      await settings.set(defs.screensaverMode, 'weather_mood');
      bus.publish(const ScreensaverViewChanged(view: 'weather_mood'));
      await pumpEventQueue();
      final s = alarms.status.value;
      expect(s.phase, AlarmPhase.ringing);
      expect(s.takeover, 'weather_mood');
      expect(named('alarmTakeover'), isNot(contains('{"phase":null}')));
      expect(holds.last.source, InteractionSource.native);
    });
  });

  test('a sunrise alarm brightens ahead and rings at full', () async {
    now = DateTime(2026, 10, 2, 6, 45);
    await build([daily('07:00', sunrise: true)]);
    var s = alarms.status.value;
    expect(s.phase, AlarmPhase.sunrise);
    expect(s.sunriseStart, DateTime(2026, 10, 2, 6, 30));
    final level = calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'];
    expect(level, closeTo(0.02 + 0.98 * 0.5, 0.01));
    now = DateTime(2026, 10, 2, 7, 0, 1);
    await alarms.check();
    s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'], 1);
    await alarms.stop();
    expect(
      calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'],
      isNull,
    );
  });

  test('a 1 minute sunrise starts a minute ahead', () async {
    now = DateTime(2026, 10, 2, 6, 58, 59);
    await build(
      [daily('07:00', sunrise: true)],
      extra: {'ks.alarms.sunrise_minutes': '1'},
    );
    expect(alarms.status.value.phase, AlarmPhase.idle);
    now = DateTime(2026, 10, 2, 6, 59, 30);
    await alarms.check();
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.sunrise);
    expect(s.sunriseStart, DateTime(2026, 10, 2, 6, 59));
    final level = calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'];
    expect(level, closeTo(0.02 + 0.98 * 0.5, 0.01));
    now = DateTime(2026, 10, 2, 7, 0, 1);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    expect(calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'], 1);
  });

  test('a 5 minute sunrise starts 5 minutes ahead', () async {
    now = DateTime(2026, 10, 2, 6, 56);
    await build(
      [daily('07:00', sunrise: true)],
      extra: {'ks.alarms.sunrise_minutes': '5'},
    );
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.sunrise);
    expect(s.sunriseStart, DateTime(2026, 10, 2, 6, 55));
  });

  test('a short sunrise moves the brightness more often', () async {
    now = DateTime(2026, 10, 2, 6, 0);
    await build([]);
    Duration step(int minutes) =>
        AlarmManager.sunriseStep(Duration(minutes: minutes));
    expect(step(1), const Duration(seconds: 1));
    expect(step(5), const Duration(seconds: 5));
    // 10 minutes and longer keep the pace they had.
    expect(step(10), const Duration(seconds: 10));
    expect(step(30), const Duration(seconds: 10));
    expect(AlarmManager.sunriseStep(Duration.zero), const Duration(seconds: 1));
  });

  test('a 1 minute sunrise climbs every second', () {
    fakeAsync((async) {
      now = DateTime(2026, 10, 2, 6, 59);
      build(
        [daily('07:00', sunrise: true)],
        extra: {'ks.alarms.sunrise_minutes': '1'},
      );
      async.elapse(const Duration(milliseconds: 10));
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      final before = calls.where((c) => c.$1 == 'alarmBrightness').length;
      for (var i = 1; i <= 5; i++) {
        now = DateTime(2026, 10, 2, 6, 59, i);
        async.elapse(const Duration(seconds: 1));
      }
      final levels = [
        for (final c in calls)
          if (c.$1 == 'alarmBrightness') c.$2['level'] as double,
      ];
      expect(levels.length - before, 5);
      expect(levels.last, closeTo(0.02 + 0.98 * 5 / 60, 0.001));
    });
  });

  test('stopping a sunrise skips its ring', () async {
    now = DateTime(2026, 10, 2, 6, 45);
    await build([daily('07:00', sunrise: true)]);
    await alarms.stop();
    // The skipped ring no longer counts as the next one.
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
    now = DateTime(2026, 10, 2, 7, 0, 1);
    await alarms.check();
    expect(alarms.status.value.phase, AlarmPhase.idle);
  });

  test('stopping the sunrise of a one time alarm turns it off', () async {
    now = DateTime(2026, 10, 2, 6, 45);
    await build([
      {'id': 'o', 'time': '07:00', 'date': '2026-10-02', 'sunrise': true},
    ]);
    expect(alarms.status.value.phase, AlarmPhase.sunrise);
    await alarms.stop();
    expect(decodeAlarms(settings.get(defs.alarmsList)).single.on, isFalse);
    expect(alarms.status.value.next, isNull);
  });

  group('Ending a sunrise early (#1878)', () {
    Future<void> clockSunrise() async {
      takeoverOk = true;
      now = DateTime(2026, 10, 2, 6, 45);
      await build(
        [daily('07:00', sunrise: true)],
        extra: {'ks.screensaver.enabled': true, 'ks.screensaver.mode': 'clock'},
      );
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(alarms.status.value.takeover, 'clock');
    }

    test('a touch on the screensaver ends it for good and the alarm still '
        'rings', () async {
      await clockSunrise();
      bus.publish(const ScreensaverStateChanged(active: false));
      await pumpEventQueue();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(
        calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'],
        isNull,
      );
      // The next checks leave the sunrise off.
      for (final second in [15, 30, 45]) {
        now = DateTime(2026, 10, 2, 6, 45, second);
        await alarms.check();
        expect(alarms.status.value.phase, AlarmPhase.idle);
      }
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });

    test('alarmEndSunrise ends it, keeps the ring and survives a '
        'restart', () async {
      await clockSunrise();
      haEvents.clear();
      final result = await registry.execute('alarmEndSunrise', const {
        'source': 'plugin:tap',
      });
      expect(result.ok, isTrue);
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(named('alarmTakeover').last, '{"phase":null}');
      expect(haEvents, isEmpty);
      await pumpEventQueue();
      final runtime = settings.get(defs.alarmsRuntime);
      await alarms.dispose();
      now = DateTime(2026, 10, 2, 6, 50);
      await build(
        [daily('07:00', sunrise: true)],
        extra: {
          'ks.alarms.runtime': runtime,
          'ks.screensaver.enabled': true,
          'ks.screensaver.mode': 'clock',
        },
      );
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      // The next day's sunrise starts as usual.
      await alarms.stop();
      now = DateTime(2026, 10, 3, 6, 45);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
    });

    test('alarmEndSunrise on the own view ends it too', () async {
      now = DateTime(2026, 10, 2, 6, 45);
      await build([daily('07:00', sunrise: true)]);
      expect(alarms.status.value.ownView, isTrue);
      expect(await alarms.endSunrise(), isTrue);
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(alarms.status.value.ownView, isFalse);
    });

    test('alarmEndSunrise fails with no sunrise going', () async {
      now = DateTime(2026, 10, 2, 6, 0);
      await build([daily('07:00', sunrise: true)]);
      final idle = await registry.execute('alarmEndSunrise', const {});
      expect(idle.ok, isFalse);
      expect(idle.error, 'no sunrise is going');
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      expect((await registry.execute('alarmEndSunrise', const {})).ok, isFalse);
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });
  });

  group('Skip before an alarm (#1479)', () {
    test('shows inside the window only, and not with it Off', () async {
      now = DateTime(2026, 10, 2, 6, 49);
      await build([daily('07:00')]);
      expect(alarms.status.value.skip, isNull);
      now = DateTime(2026, 10, 2, 6, 50);
      await alarms.check();
      expect(alarms.status.value.skip?.at, DateTime(2026, 10, 2, 7));
      expect(alarms.status.value.skip?.ids, ['a']);
      await settings.set(defs.alarmsSkipMinutes, '0');
      await pumpEventQueue();
      expect(alarms.status.value.skip, isNull);
      await settings.set(defs.alarmsSkipMinutes, '15');
      now = DateTime(2026, 10, 2, 6, 46);
      await alarms.check();
      expect(alarms.status.value.skip?.at, DateTime(2026, 10, 2, 7));
    });

    test('skips one day of a repeating alarm and rings the next', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([daily('07:00')]);
      expect(await alarms.skip(), isTrue);
      expect(alarms.status.value.skip, isNull);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
      expect(decodeAlarms(settings.get(defs.alarmsList)).single.on, isTrue);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 3, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });

    test('turns a one time alarm off', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([
        {'id': 'o', 'time': '07:00', 'date': '2026-10-02', 'on': true},
      ]);
      expect(await alarms.skip(), isTrue);
      final stored = decodeAlarms(settings.get(defs.alarmsList)).single;
      expect(stored.on, isFalse);
      expect(alarms.status.value.next, isNull);
    });

    test('skips every alarm set to the same minute', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([
        daily('07:00', id: 'a'),
        {
          'id': 'b',
          'time': '07:00',
          'days': [5],
          'on': true,
        },
        daily('08:00', id: 'c'),
      ]);
      expect(alarms.status.value.skip?.ids, ['a', 'b']);
      await alarms.skip();
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(alarms.status.value.next?.id, 'c');
    });

    test('ends a sunrise and its ring', () async {
      now = DateTime(2026, 10, 2, 6, 52);
      await build([daily('07:00', sunrise: true)]);
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(alarms.status.value.skip?.at, DateTime(2026, 10, 2, 7));
      haEvents.clear();
      expect(await alarms.skip(source: 'test'), isTrue);
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(
        calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'],
        isNull,
      );
      expect(haEvents.map((e) => e.data['event_type']), ['skipped']);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
    });

    test('a sunrise outside the window offers no Skip', () async {
      now = DateTime(2026, 10, 2, 6, 40);
      await build([daily('07:00', sunrise: true)]);
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(alarms.status.value.skip, isNull);
    });

    test('nothing to skip while a ring or a snooze is going', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')]);
      expect(alarms.status.value.skip, isNull);
      expect(await alarms.skip(), isFalse);
      await alarms.snooze();
      expect(alarms.status.value.skip, isNull);
      expect((await registry.execute('alarmSkip', const {})).ok, isFalse);
    });

    test('fires skipped and survives a restart', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([daily('07:00', label: 'Work')]);
      haEvents.clear();
      expect((await registry.execute('alarmSkip', const {})).ok, isTrue);
      expect(haEvents.single.data['event_type'], 'skipped');
      expect(haEvents.single.data['label'], 'Work');
      await pumpEventQueue();
      final runtime = settings.get(defs.alarmsRuntime);
      await alarms.dispose();
      now = DateTime(2026, 10, 2, 7, 0, 30);
      await build(
        [daily('07:00', label: 'Work')],
        extra: {'ks.alarms.runtime': runtime},
      );
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
    });

    test('editing a skipped alarm brings its ring back', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([daily('07:00')]);
      await alarms.skip();
      final alarm = alarms.alarms.value.single;
      await alarms.save(alarm.copyWith(label: 'Gym'), allowDuplicate: true);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
    });
  });

  group('Undo a skip (#2061)', () {
    test('brings the ring of a repeating alarm back', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([daily('07:00')]);
      expect(alarms.skippedNext(), isNull);
      expect(await alarms.unskip(), isFalse);
      expect((await registry.execute('alarmUnskip', const {})).ok, isFalse);
      await alarms.skip();
      expect(alarms.skippedNext()?.at, DateTime(2026, 10, 2, 7));
      expect(alarms.skippedNext()?.ids, ['a']);
      haEvents.clear();
      expect((await registry.execute('alarmUnskip', const {})).ok, isTrue);
      expect(haEvents.map((e) => e.data['event_type']), ['unskipped']);
      expect(alarms.skippedNext(), isNull);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });

    test('turns a one time alarm on again for the same day', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([
        {'id': 'o', 'time': '07:00', 'date': '2026-10-02', 'on': true},
        daily('07:00'),
      ]);
      await alarms.skip();
      expect(alarms.skippedNext()?.ids, unorderedEquals(['a', 'o']));
      expect(await alarms.unskip(), isTrue);
      final once = alarms.alarms.value.singleWhere((a) => a.id == 'o');
      expect(once.on, isTrue);
      expect(once.date, '2026-10-02');
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.ids, unorderedEquals(['a', 'o']));
    });

    test(
      'takes the soonest of two skipped rings and keeps the other',
      () async {
        now = DateTime(2026, 10, 1, 21);
        await build([daily('07:00')]);
        await alarms.skip();
        await alarms.skip();
        expect(alarms.status.value.next?.at, DateTime(2026, 10, 4, 7));
        expect(await alarms.unskip(), isTrue);
        expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
        expect(alarms.skippedNext()?.at, DateTime(2026, 10, 3, 7));
      },
    );

    test('is gone once the ring is past or the alarm changed', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([daily('07:00')]);
      await alarms.skip();
      await alarms.setEnabled('a', false);
      expect(alarms.skippedNext(), isNull);
      await alarms.setEnabled('a', true);
      expect(alarms.skippedNext(), isNull);
      await alarms.skip();
      now = DateTime(2026, 10, 2, 7, 0, 1);
      expect(alarms.skippedNext(), isNull);
      expect(await alarms.unskip(), isFalse);
    });

    test('survives a restart', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([daily('07:00')]);
      await alarms.skip();
      await pumpEventQueue();
      final runtime = settings.get(defs.alarmsRuntime);
      await alarms.dispose();
      await build([daily('07:00')], extra: {'ks.alarms.runtime': runtime});
      expect(alarms.skippedNext()?.at, DateTime(2026, 10, 2, 7));
      expect(await alarms.unskip(), isTrue);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 2, 7));
    });
  });

  group('Skips keep their own mark', () {
    test('a skip just after a stopped ring does not ring it again', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([daily('07:00')]);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      now = DateTime(2026, 10, 2, 7, 1);
      await alarms.stop();
      // Inside Silence after, where the 7:00 ring still counts as due.
      now = DateTime(2026, 10, 2, 7, 2);
      expect(await alarms.skip(), isTrue);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 4, 7));
      now = DateTime(2026, 10, 3, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 4, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });

    test('a second skip takes the ring after and keeps the first', () async {
      now = DateTime(2026, 10, 2, 6, 55);
      await build([daily('07:00')]);
      expect(await alarms.skip(), isTrue);
      expect(await alarms.skip(), isTrue);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 4, 7));
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 3, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
    });

    test('a skip saved by an older version still holds', () async {
      // Before the skipped rings had their own list, a skip was a
      // handled mark on a ring still ahead.
      now = DateTime(2026, 10, 2, 6, 58);
      await build(
        [daily('07:00')],
        extra: {
          'ks.alarms.runtime': jsonEncode({
            'handled': {'a': DateTime(2026, 10, 2, 7).millisecondsSinceEpoch},
          }),
        },
      );
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
    });
  });

  group('Skip one alarm by its id (#1726)', () {
    Map<String, Object?> once(String time, String date, {String id = 'o'}) => {
      'id': id,
      'time': time,
      'date': date,
      'label': 'Once',
      'on': true,
    };

    Map<String, Object?> listed(String id) =>
        (alarms.statusJson['alarms'] as List)
            .cast<Map<String, Object?>>()
            .singleWhere((a) => a['id'] == id);

    test('a one time alarm at the same minute still rings', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([
        daily('07:00', id: 'wake', label: 'Wake-up'),
        once('07:00', '2026-10-02'),
      ]);
      haEvents.clear();
      expect(await alarms.skipAlarm('wake', source: 'test'), isNull);
      expect(
        [for (final e in haEvents) (e.data['event_type'], e.data['alarm_id'])],
        [('skipped', 'wake')],
      );
      // Still on, with its repeat days.
      final wake = alarms.alarms.value.singleWhere((a) => a.id == 'wake');
      expect(wake.on, isTrue);
      expect(wake.days, hasLength(7));
      expect(
        listed('wake')['next'],
        DateTime(2026, 10, 3, 7).toUtc().toIso8601String(),
      );
      expect(
        listed('wake')['skipped'],
        DateTime(2026, 10, 2, 7).toUtc().toIso8601String(),
      );
      expect(listed('o').containsKey('skipped'), isFalse);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      expect(alarms.status.value.ids, ['o']);
      await alarms.stop();
      // Past the ring, nothing is skipped any more.
      expect(listed('wake').containsKey('skipped'), isFalse);
      now = DateTime(2026, 10, 3, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.ids, ['wake']);
    });

    test('an earlier alarm still rings and is still the next one', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([daily('07:00', id: 'wake'), once('06:00', '2026-10-02')]);
      expect(await alarms.skipAlarm('wake'), isNull);
      expect(alarms.status.value.next?.id, 'o');
      now = DateTime(2026, 10, 2, 6, 0, 1);
      await alarms.check();
      expect(alarms.status.value.ids, ['o']);
      await alarms.stop();
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
    });

    test('asking twice skips one ring', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([daily('07:00', id: 'wake')]);
      expect(await alarms.skipAlarm('wake'), isNull);
      haEvents.clear();
      expect(await alarms.skipAlarm('wake'), isNull);
      expect(haEvents, isEmpty);
      expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
    });

    test('says why nothing was skipped', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([
        daily('07:00', id: 'wake'),
        {...daily('09:00', id: 'off'), 'on': false},
        daily('10:00', id: 'later'),
      ]);
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      expect(await alarms.skipAlarm('nope'), 'no such alarm');
      expect(await alarms.skipAlarm('off'), 'that alarm is off');
      expect(await alarms.skipAlarm('wake'), contains('ringing or snoozed'));
      // Another alarm ringing does not stand in the way.
      expect(await alarms.skipAlarm('later'), isNull);
      expect(alarms.status.value.phase, AlarmPhase.ringing);
    });

    test('turns a one time alarm off', () async {
      now = DateTime(2026, 10, 1, 21);
      await build([once('07:00', '2026-10-02')]);
      expect(await alarms.skipAlarm('o'), isNull);
      expect(decodeAlarms(settings.get(defs.alarmsList)).single.on, isFalse);
      expect(alarms.status.value.next, isNull);
    });

    test('ends the sunrise of an alarm alone on it', () async {
      now = DateTime(2026, 10, 2, 6, 52);
      await build([daily('07:00', id: 'wake', sunrise: true)]);
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(await alarms.skipAlarm('wake'), isNull);
      expect(alarms.status.value.phase, AlarmPhase.idle);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
    });

    test('a shared sunrise goes on for the alarm left on it', () async {
      now = DateTime(2026, 10, 2, 6, 52);
      await build([
        daily('07:00', id: 'wake', sunrise: true),
        {...once('07:00', '2026-10-02'), 'sunrise': true},
      ]);
      expect(alarms.status.value.ids, unorderedEquals(['wake', 'o']));
      expect(await alarms.skipAlarm('wake'), isNull);
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(alarms.status.value.ids, ['o']);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.ringing);
      expect(alarms.status.value.ids, ['o']);
    });

    test('a shared sunrise ends when no alarm left asks for one', () async {
      now = DateTime(2026, 10, 2, 6, 52);
      await build([
        daily('07:00', id: 'wake', sunrise: true),
        once('07:00', '2026-10-02'),
      ]);
      expect(alarms.status.value.phase, AlarmPhase.sunrise);
      expect(await alarms.skipAlarm('wake'), isNull);
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(
        calls.lastWhere((c) => c.$1 == 'alarmBrightness').$2['level'],
        isNull,
      );
      await alarms.check();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      expect(alarms.status.value.ids, ['o']);
    });

    test('survives a restart and comes back with an edit', () async {
      now = DateTime(2026, 10, 1, 21);
      final list = [daily('07:00', id: 'wake'), daily('08:00', id: 'b')];
      await build(list);
      final answer = await registry.execute('alarmSkip', const {
        'id': 'wake',
        'source': 'test',
      });
      expect(answer.ok, isTrue);
      expect(
        (answer.data as Map)['skipped'],
        DateTime(2026, 10, 2, 7).toUtc().toIso8601String(),
      );
      expect(
        (await registry.execute('alarmSkip', const {'id': 'nope'})).error,
        'no such alarm',
      );
      await pumpEventQueue();
      final runtime = settings.get(defs.alarmsRuntime);
      await alarms.dispose();
      now = DateTime(2026, 10, 2, 6);
      await build(list, extra: {'ks.alarms.runtime': runtime});
      expect(alarms.status.value.next?.id, 'b');
      final wake = alarms.alarms.value.singleWhere((a) => a.id == 'wake');
      await alarms.save(wake.copyWith(label: 'Gym'), allowDuplicate: true);
      expect(alarms.status.value.next?.id, 'wake');
      expect(listed('wake').containsKey('skipped'), isFalse);
    });
  });

  test('a snooze survives a restart', () async {
    now = DateTime(2026, 10, 2, 7, 5);
    await build(
      [daily('07:00')],
      extra: {
        'ks.alarms.runtime': jsonEncode({
          'handled': {'a': DateTime(2026, 10, 2, 7).millisecondsSinceEpoch},
          'snooze': {
            'ids': ['a'],
            'at': DateTime(2026, 10, 2, 7).millisecondsSinceEpoch,
            'until': DateTime(2026, 10, 2, 7, 10).millisecondsSinceEpoch,
          },
        }),
      },
    );
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.snoozed);
    expect(s.snoozedUntil, DateTime(2026, 10, 2, 7, 10));
  });

  test(
    'the open list holds the screensaver and lets go when it closes',
    () async {
      now = DateTime(2026, 10, 2, 9);
      await build(const []);
      alarms.visible.value = true;
      alarms.visible.value = false;
      await pumpEventQueue();
      expect(named('holdScreensaver'), [
        '{"holder":"alarms","held":true}',
        '{"holder":"alarms","held":false}',
      ]);
    },
  );

  test('a second alarm at the same time on the same days is refused', () async {
    now = DateTime(2026, 10, 2, 9);
    await build([
      {'id': 'o', 'time': '07:00', 'on': false},
      {
        'id': 'w',
        'time': '06:30',
        'days': [1, 2, 3, 4, 5],
      },
    ]);
    // Another one time alarm at 7:00, even with the first one off.
    expect(
      () => alarms.save(const Alarm(id: 'n1', hour: 7, minute: 0)),
      throwsA(
        isA<DuplicateAlarm>().having((e) => e.existing.id, 'existing', 'o'),
      ),
    );
    // Same days, in any order, are the same repeat.
    expect(
      () => alarms.save(
        const Alarm(id: 'n2', hour: 6, minute: 30, days: [5, 4, 3, 2, 1]),
      ),
      throwsA(isA<DuplicateAlarm>()),
    );
    // Other days or another minute are a different alarm.
    await alarms.save(const Alarm(id: 'n3', hour: 6, minute: 30, days: [6]));
    await alarms.save(const Alarm(id: 'n4', hour: 7, minute: 1));
    // Saving an alarm over itself is no duplicate.
    await alarms.save(
      const Alarm(id: 'w', hour: 6, minute: 30, days: [1, 2, 3, 4, 5]),
    );
    expect(alarms.alarms.value, hasLength(4));
  });

  test('the save command answers duplicate for the remote to word', () async {
    now = DateTime(2026, 10, 2, 9);
    await build([
      {'id': 'o', 'time': '07:00'},
    ]);
    final r = await registry.execute('alarmSave', {
      'alarm': {'time': '07:00', 'on': true},
    });
    expect(r.ok, isFalse);
    expect(r.error, 'duplicate');
    expect(alarms.alarms.value, hasLength(1));
  });

  test('turning an existing alarm on is never refused', () async {
    now = DateTime(2026, 10, 2, 9);
    await build([
      {'id': 'a', 'time': '07:00'},
      {'id': 'b', 'time': '07:00', 'on': false},
    ]);
    expect(await alarms.setEnabled('b', true), isTrue);
  });

  test('deleting a ringing alarm stops it', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build([daily('07:00')]);
    expect(await alarms.delete('a'), isTrue);
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(alarms.alarms.value, isEmpty);
  });

  group('Home Assistant events', () {
    List<String> fired() => [
      for (final e in haEvents) '${e.data['event_type']} ${e.data['alarm_id']}',
    ];

    test('a ring, a snooze and a stop each fire one', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00', label: 'Wake up')]);
      expect(haEvents.single.name, 'kiosk_satellite_alarm');
      expect(haEvents.single.data, {
        'event_type': 'ringing',
        'alarm_id': 'a',
        'label': 'Wake up',
        'time': '07:00',
        'days': ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'],
        'enabled': true,
      });
      await alarms.snooze();
      await pumpEventQueue();
      expect(
        haEvents.last.data['snoozed_until'],
        DateTime(2026, 10, 2, 7, 10, 5).toUtc().toIso8601String(),
      );
      now = DateTime(2026, 10, 2, 7, 10, 6);
      await alarms.check();
      await alarms.stop();
      await pumpEventQueue();
      expect(fired(), ['ringing a', 'snoozed a', 'ringing a', 'stopped a']);
    });

    test('a ring nobody stops fires silenced', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')]);
      now = DateTime(2026, 10, 2, 7, 10, 6);
      await alarms.check();
      await pumpEventQueue();
      expect(fired(), ['ringing a', 'silenced a']);
    });

    test('a sunrise fires before its ring', () async {
      now = DateTime(2026, 10, 2, 6, 45);
      await build([daily('07:00', sunrise: true)]);
      now = DateTime(2026, 10, 2, 7, 0, 1);
      await alarms.check();
      await pumpEventQueue();
      expect(fired(), ['sunrise a', 'ringing a']);
    });

    test('changes to the list fire created, updated and deleted', () async {
      now = DateTime(2026, 10, 2, 6);
      await build([daily('07:00')]);
      expect(haEvents, isEmpty);
      await alarms.save(
        const Alarm(id: 'b', hour: 8, minute: 30, days: [1, 2, 3, 4, 5]),
      );
      await alarms.setEnabled('a', false);
      await alarms.delete('b');
      await pumpEventQueue();
      expect(fired(), ['created b', 'updated a', 'deleted b']);
      expect(haEvents[1].data['enabled'], isFalse);
      expect(haEvents[2].data['days'], ['mon', 'tue', 'wed', 'thu', 'fri']);
    });

    test('deleting a ringing alarm still names it when it stops', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00', label: 'Wake up')]);
      await alarms.delete('a');
      await pumpEventQueue();
      expect(fired(), ['ringing a', 'deleted a', 'stopped a']);
      expect(haEvents.last.data['label'], 'Wake up');
    });
  });

  group('ease in', () {
    const channel = MethodChannel('kiosk_satellite/alarms');
    late List<Map<Object?, Object?>> rings;

    setUp(() {
      rings = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'ring') return null;
            rings.add(call.arguments as Map<Object?, Object?>);
            return true;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<int> easeOf(
      Map<String, Object?> alarm, {
      Map<String, Object> extra = const {},
    }) async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([alarm], extra: extra);
      return rings.single['easeMs']! as int;
    }

    test('rings at once by default', () async {
      expect(await easeOf(daily('07:00')), 0);
    });

    test('follows the default switch over its seconds', () async {
      expect(
        await easeOf(
          daily('07:00'),
          extra: {'ks.alarms.ease_in': true, 'ks.alarms.ease_in_seconds': 45},
        ),
        45000,
      );
    });

    test("an alarm's own choice wins either way", () async {
      expect(
        await easeOf(
          {...daily('07:00'), 'ease': false},
          extra: {'ks.alarms.ease_in': true},
        ),
        0,
      );
      await alarms.dispose();
      rings.clear();
      expect(await easeOf({...daily('07:00'), 'ease': true}), 30000);
    });
  });

  group('phrase', () {
    test('the default phrase names the time and the label', () async {
      now = DateTime(2026, 10, 2, 9);
      await build([daily('07:00', label: 'Gym')]);
      final alarm = alarms.alarms.value.single;
      expect(
        alarms.phraseFor(alarm, DateTime(2026, 10, 2, 7)),
        "It's 7:00 AM. Gym",
      );
    });

    test('fills the hour, the minute and the date', () async {
      await build([
        {
          ...daily('07:00'),
          'phrase':
              '{hour} {minute} {dayofmonth} {month} {year}, {date}, {day}',
        },
      ]);
      expect(
        alarms.phraseFor(
          alarms.alarms.value.single,
          DateTime(2026, 10, 2, 19, 5),
        ),
        '7 5 2 October 2026, October 2, 2026, Friday',
      );
    });

    test('{hour} reads 12 at midnight on an AM/PM clock', () async {
      await build([
        {...daily('00:00'), 'phrase': '{hour}'},
      ]);
      expect(
        alarms.phraseFor(alarms.alarms.value.single, DateTime(2026, 10, 2)),
        '12',
      );
    });

    test('asks Home Assistant for the name only when it is used', () async {
      await build([
        {...daily('07:00'), 'phrase': 'Good morning {name}!'},
      ]);
      var asked = 0;
      final named = AlarmManager(
        bus,
        registry,
        Logger(),
        settings,
        clock: () => now,
        userName: () async {
          asked++;
          return 'Sam';
        },
      );
      final alarm = alarms.alarms.value.single;
      expect(
        await named.spokenPhrase(alarm, DateTime(2026, 10, 2, 7)),
        'Good morning Sam!',
      );
      expect(asked, 1);
      await named.spokenPhrase(
        alarm.copyWith(phrase: "It's {time}"),
        DateTime(2026, 10, 2, 7),
      );
      expect(asked, 1);
    });

    test('a failed name lookup says the phrase without it', () async {
      await build([
        {...daily('07:00'), 'phrase': 'Good morning {name}!'},
      ]);
      final named = AlarmManager(
        bus,
        registry,
        Logger(),
        settings,
        clock: () => now,
        userName: () async => throw StateError('offline'),
      );
      expect(
        await named.spokenPhrase(
          alarms.alarms.value.single,
          DateTime(2026, 10, 2, 7),
        ),
        'Good morning!',
      );
    });

    test("an alarm's own phrase wins over the default", () async {
      now = DateTime(2026, 10, 2, 9);
      await build([
        {...daily('07:00', label: 'Gym'), 'phrase': 'Happy {day}, {label}'},
      ]);
      expect(
        alarms.phraseFor(alarms.alarms.value.single, DateTime(2026, 10, 2, 7)),
        'Happy Friday, Gym',
      );
    });

    test('{time} and {hour} follow the alarms 24-hour clock', () async {
      final evening = DateTime(2026, 10, 2, 19, 5);
      await build(
        [
          {...daily('19:05'), 'phrase': '{time} {hour}'},
        ],
        extra: {'ks.alarms.clock_24h': true},
      );
      expect(alarms.phraseFor(alarms.alarms.value.single, evening), '19:05 19');
      await settings.set(defs.alarmsClock24h, false);
      expect(
        alarms.phraseFor(alarms.alarms.value.single, evening),
        '7:05 PM 7',
      );
    });

    test('an AM/PM clock says AM/PM in a 24-hour language', () async {
      await initializeDateFormatting();
      await build(
        [
          {...daily('19:05'), 'phrase': '{time}'},
        ],
        extra: {'ks.alarms.clock_24h': false},
      );
      // With plain spaces, which every text to speech engine reads.
      expect(
        Intl.withLocale(
          'es',
          () => alarms.phraseFor(
            alarms.alarms.value.single,
            DateTime(2026, 10, 2, 19, 5),
          ),
        ),
        '7:05 p. m.',
      );
    });

    test('no label leaves no stray stop', () async {
      now = DateTime(2026, 10, 2, 9);
      await build([daily('07:00')]);
      expect(
        alarms.phraseFor(alarms.alarms.value.single, DateTime(2026, 10, 2, 7)),
        "It's 7:00 AM.",
      );
    });
  });

  group('say (#1585)', () {
    const channel = MethodChannel('kiosk_satellite/alarms');
    late List<MethodCall> native;
    late List<String> spoken;

    Future<Uint8List?> tts(
      String engine,
      String language,
      String voice,
      String message,
    ) async {
      spoken.add(message);
      return Uint8List.fromList(const [1, 2, 3]);
    }

    const paths = MethodChannel('plugins.flutter.io/path_provider');
    late Directory temp;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      native = [];
      spoken = [];
      temp = Directory.systemTemp.createTempSync('ks_alarm_say');
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return call.method == 'ring' ? true : null;
      });
      messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(paths, null);
      temp.deleteSync(recursive: true);
    });

    Iterable<MethodCall> rings() =>
        native.where((c) => c.method == 'ring' && c.arguments['loop'] == false);

    test('a snooze is said once at the alarm volume', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')], tts: tts);
      expect(await alarms.snooze(), isTrue);
      expect(await alarms.say('  Snooze 1, 10 minutes '), isNull);
      expect(spoken, ['Snooze 1, 10 minutes']);
      final ring = rings().single.arguments as Map;
      expect(ring['volume'], settings.get(defs.alarmsVolume).toDouble());
      expect(ring['path'], isNotEmpty);
      // The same words again come from disk.
      expect(await alarms.say('Snooze 1, 10 minutes'), isNull);
      expect(spoken, hasLength(1));
      expect(rings(), hasLength(2));
    });

    test('a percent only makes it quieter than the alarm', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')], tts: tts);
      await settings.set(defs.alarmsVolume, 0.6);
      await alarms.snooze();
      expect(await alarms.say('Snooze 1', percent: 20), isNull);
      expect(await alarms.say('Snooze 1', percent: 90), isNull);
      expect(rings().map((c) => (c.arguments as Map)['volume']), [0.2, 0.6]);
      expect(await alarms.say('Snooze 1', percent: 4), isNotNull);
      expect(await alarms.say('Snooze 1', percent: 101), isNotNull);
      expect(rings(), hasLength(2));
    });

    test('a ringing alarm and an idle one refuse it', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00'), daily('09:00', id: 'b')], tts: tts);
      expect(await alarms.say('Hello'), 'an alarm is ringing');
      expect(await alarms.stop(), isTrue);
      now = now.add(AlarmManager.sayGrace);
      expect(await alarms.say('Alarm off'), isNull);
      now = now.add(const Duration(seconds: 1));
      expect(await alarms.say('Too late'), 'no alarm is going');
      expect(spoken, ['Alarm off']);
    });

    test('empty and long texts are refused', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build([daily('07:00')], tts: tts);
      await alarms.snooze();
      expect(await alarms.say('  '), isNotNull);
      expect(await alarms.say('x' * 251), isNotNull);
      expect(spoken, isEmpty);
    });

    test('a ring that starts while Home Assistant speaks wins', () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(
        [daily('07:00')],
        tts: (engine, language, voice, message) async {
          // The snooze ends while the words are made.
          now = DateTime(2026, 10, 2, 7, 11);
          await alarms.check();
          return Uint8List.fromList(const [1]);
        },
      );
      await alarms.snooze();
      expect(await alarms.say('Snoozed'), 'an alarm is ringing');
      expect(rings(), isEmpty);
    });

    test('the command answers why it did not speak', () async {
      now = DateTime(2026, 10, 2, 9);
      await build([daily('07:00')], tts: tts);
      final result = await registry.execute('alarmSay', {'text': 'Hi'});
      expect(result.ok, isFalse);
      expect(result.error, 'no alarm is going');
    });
  });
}
