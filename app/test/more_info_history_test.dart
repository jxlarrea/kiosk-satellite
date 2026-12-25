import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_history.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/cover_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info_history.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The moment the tests are at.
final historyTestNow = DateTime(2026, 12, 24, 14, 40);

DateTime _ago(num minutes) =>
    historyTestNow.subtract(Duration(seconds: (minutes * 60).round()));

double _s(DateTime at) => at.millisecondsSinceEpoch / 1000;

/// A Home Assistant with a day, a week and a month of made up readings.
class FakeHistorySocket extends DashboardHaSocket {
  FakeHistorySocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <Map<String, Object?>>[];

  /// Whether Home Assistant answers, and with anything at all.
  bool answers = true;
  bool empty = false;

  /// The states of each entity, newest first, with the minutes ago each
  /// began.
  static const states = <String, List<(String, num)>>{
    'binary_sensor.door': [
      ('off', 42),
      ('on', 44),
      ('off', 112),
      ('on', 123),
      ('off', 385),
      ('on', 386),
      ('off', 410),
      ('on', 413),
      ('off', 1034),
      ('on', 1038),
      ('off', 1500),
    ],
    'sensor.washer': [
      ('Spinning', 6),
      ('Rinsing', 30),
      ('Washing', 82),
      ('Off', 722),
      ('unavailable', 797),
      ('Off', 987),
      ('Finished', 1071),
      ('Washing', 1143),
      ('Off', 2000),
    ],
    'person.alex': [
      ('Work', 312),
      ('not_home', 336),
      ('home', 988),
      ('not_home', 1002),
      ('Gym', 1073),
      ('home', 1500),
    ],
    'light.lamp': [('on', 15), ('off', 600), ('on', 900), ('off', 1600)],
    'input_number.target': [('21', 30), ('19', 700), ('20.5', 1500)],
  };

  static double temperature(DateTime t) {
    final h = t.hour + t.minute / 60;
    return 20.6 +
        1.1 * math.exp(-math.pow(h - 20, 2) / 24) -
        1.2 * math.exp(-math.pow(h - 5.5, 2) / 14) +
        .05 * math.sin(t.minute * 1.7 + t.day);
  }

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(message);
    if (!answers) return null;
    switch (message['type']) {
      case 'recorder/get_statistics_metadata':
        final id = (message['statistic_ids'] as List).single as String;
        return {
          'result': [
            if (id != 'sensor.new') {'statistic_id': id},
          ],
        };
      case 'recorder/statistics_during_period':
        final id = (message['statistic_ids'] as List).single as String;
        if (empty || id == 'sensor.new') return {'result': {}};
        final span = DateTime.parse(
          message['end_time'] as String,
        ).difference(DateTime.parse(message['start_time'] as String));
        final step = message['period'] == 'hour' ? 60 : 5;
        final first = _ago(span.inMinutes);
        final start = DateTime(first.year, first.month, first.day, first.hour);
        return {
          'result': {
            id: [
              for (
                var at = start;
                at.add(Duration(minutes: step)).isBefore(historyTestNow);
                at = at.add(Duration(minutes: step))
              )
                if (id != 'sensor.gap' ||
                    at.isBefore(_ago(700)) ||
                    at.isAfter(_ago(560)))
                  {
                    'start': at.millisecondsSinceEpoch,
                    'end': at.millisecondsSinceEpoch + step * 60000,
                    if (id == 'sensor.energy')
                      'state': 1184.6 - _minutes(at) * .0105
                    else ...{
                      'mean': temperature(at),
                      'min': temperature(at) - (step == 60 ? .3 : .02),
                      'max': temperature(at) + (step == 60 ? .4 : .02),
                    },
                  },
            ],
          },
        };
      case 'history/history_during_period':
        final id = (message['entity_ids'] as List).single as String;
        return {
          'result': {if (!empty) id: _rows(id)},
        };
    }
    return {'success': true, 'result': null};
  }

  static double _minutes(DateTime at) =>
      historyTestNow.difference(at).inMinutes.toDouble();

  List<Map<String, Object?>> _rows(String id) {
    if (id == 'climate.hall') {
      var heating = false;
      var v = 20.4;
      return [
        for (var m = 1440; m > 0; m -= 10)
          () {
            final at = _ago(m);
            final goal = at.hour >= 22 || at.hour < 6 ? 19.0 : 21.0;
            heating = v < goal - .25 || heating && v < goal + .15;
            v += heating ? .11 : -.07;
            return {
              's': 'heat',
              'a': {
                'current_temperature': double.parse(v.toStringAsFixed(1)),
                'temperature': goal,
                'hvac_action': heating ? 'heating' : 'idle',
              },
              'lu': _s(at),
            };
          }(),
      ];
    }
    if (id == 'button.bell') {
      return [
        for (final m in const [1190, 1105, 402, 174, 161, 38])
          {'s': _ago(m).toUtc().toIso8601String(), 'lu': _s(_ago(m))},
      ];
    }
    if (id == 'event.remote') {
      return [
        for (final (type, m) in const [('double_press', 90), ('press', 20)])
          {
            's': _ago(m).toUtc().toIso8601String(),
            'a': {'event_type': type},
            'lu': _s(_ago(m)),
          },
      ];
    }
    return [
      for (final (state, m) in states[id]?.reversed ?? const <(String, num)>[])
        {'s': state, 'lu': _s(_ago(math.min(m, 1440)))},
    ];
  }

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

/// Every entity the fake Home Assistant has, as it is now.
Map<String, Object?> historyTestEntities() {
  Map<String, Object?> e(
    String state,
    String name,
    num since, [
    Map<String, Object?> more = const {},
  ]) => {
    's': state,
    'a': {'friendly_name': name, ...more},
    'lc': _s(_ago(since)),
  };
  const degrees = {
    'unit_of_measurement': '°C',
    'device_class': 'temperature',
    'state_class': 'measurement',
  };
  return {
    'sensor.temp': e('20.9', 'Temperature', 2, degrees),
    'sensor.gap': e('20.9', 'Bedroom', 2, degrees),
    'sensor.new': e('20.9', 'New', 2, degrees),
    'sensor.energy': e('1184.6', 'Kitchen energy', 4, const {
      'unit_of_measurement': 'kWh',
      'device_class': 'energy',
      'state_class': 'total_increasing',
    }),
    'climate.hall': e('heat', 'Thermostat', 60, const {
      'current_temperature': 20.8,
      'temperature': 21,
      'hvac_action': 'heating',
      'hvac_modes': ['off', 'heat', 'auto'],
      'supported_features': 1,
    }),
    'binary_sensor.door': e('off', 'Front door', 42, const {
      'device_class': 'door',
    }),
    'sensor.washer': e('Spinning', 'Washer', 6, const {
      'device_class': 'enum',
      'options': ['Off', 'Washing', 'Rinsing', 'Spinning', 'Finished'],
    }),
    'person.alex': e('Work', 'Alex', 312),
    'light.lamp': e('on', 'Lamp', 15, const {
      'supported_color_modes': ['onoff'],
      'color_mode': 'onoff',
    }),
    'input_number.target': e('21', 'Target', 30, const {
      'min': 5,
      'max': 30,
      'step': .5,
    }),
    'button.bell': e(_ago(38).toUtc().toIso8601String(), 'Doorbell', 38),
    'event.remote': e(_ago(20).toUtc().toIso8601String(), 'Remote', 20, const {
      'event_type': 'press',
    }),
  };
}

/// Words Home Assistant has for the states of the entities above.
const historyTestWords = {
  'component.binary_sensor.entity_component.door.state.on': 'Open',
  'component.binary_sensor.entity_component.door.state.off': 'Closed',
  'component.person.entity_component._.state.not_home': 'Away',
};

EntityState _state(
  String id,
  String state, [
  Map<String, Object?> attributes = const {},
]) => EntityState(entityId: id, state: state, attributes: attributes);

HistoryRow _row(String state, num minutesAgo, [Map<String, Object?>? a]) =>
    (at: _ago(minutesAgo), state: state, attributes: a ?? const {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('how a history is drawn', () {
    HistoryKind kind(String id, [Map<String, Object?> a = const {}]) =>
        historyKindOf(id, _state(id, '1', a));

    test('goes by what the states are, as in Home Assistant', () {
      expect(
        kind('sensor.a', {'state_class': 'measurement'}),
        HistoryKind.number,
      );
      expect(
        kind('sensor.a', {'unit_of_measurement': '%'}),
        HistoryKind.number,
      );
      expect(kind('sensor.a', {'device_class': 'aqi'}), HistoryKind.number);
      expect(kind('input_number.a'), HistoryKind.number);
      expect(
        kind('sensor.a', {
          'state_class': 'total_increasing',
          'unit_of_measurement': 'kWh',
        }),
        HistoryKind.meter,
      );
      expect(
        kind('sensor.a', {'state_class': 'measurement_angle'}),
        HistoryKind.meter,
      );
      expect(kind('climate.a'), HistoryKind.climate);
      expect(kind('humidifier.a'), HistoryKind.climate);
      expect(kind('button.a'), HistoryKind.events);
      expect(kind('event.a'), HistoryKind.events);
      expect(kind('sensor.a'), HistoryKind.states);
      expect(kind('light.a'), HistoryKind.states);
      expect(historyKindOf('lock.a', null), HistoryKind.states);
    });

    test('states in a row that are the same are one', () {
      final view = HistoryView.of(
        'binary_sensor.a',
        HistoryAnswer(
          rows: [_row('off', 1440), _row('off', 900), _row('on', 60)],
        ),
        HistoryRange.day,
        now: historyTestNow,
        live: EntityState(
          entityId: 'binary_sensor.a',
          state: 'off',
          lastChanged: _ago(1),
        ),
      );
      // The last is not in Home Assistant's history yet.
      expect(
        [for (final s in view.states) (s.state, s.known)],
        [('off', false), ('on', true), ('off', true)],
      );
      expect(view.states[1].from, _ago(60));
      expect(view.states.last.from, _ago(1));
      expect(view.states.last.to, historyTestNow);
    });

    test('one state all along began when the entity says', () {
      final view = HistoryView.of(
        'light.a',
        HistoryAnswer(rows: [_row('off', 1440)]),
        HistoryRange.day,
        now: historyTestNow,
        live: EntityState(
          entityId: 'light.a',
          state: 'off',
          lastChanged: _ago(5000),
        ),
      );
      expect(view.states.single.from, _ago(5000));
      expect(view.states.single.known, isTrue);
    });

    test('a number that goes away leaves a gap', () {
      final view = HistoryView.of(
        'sensor.a',
        HistoryAnswer(
          rows: [
            _row('10', 1440),
            _row('20', 1200),
            _row('unavailable', 1000),
            _row('30', 700),
            // Too short to see.
            _row('unknown', 400),
            _row('40', 399),
          ],
        ),
        HistoryRange.day,
        now: historyTestNow,
        live: _state('sensor.a', '40', {'unit_of_measurement': 'W'}),
      );
      expect(view.line, hasLength(2));
      expect(view.gaps, [(from: _ago(1000), to: _ago(700))]);
      expect(view.line.first.last.at, _ago(1000));
      expect(view.line.last.last.at, historyTestNow);
      expect(view.lowest?.value, 10);
      expect(view.highest, (at: _ago(399), value: 40.0));
      // By how long each held: 240, 200, 300 and 399 minutes.
      expect(
        view.average,
        closeTo((10 * 240 + 20 * 200 + 30 * 300 + 40 * 399) / 1139, .02),
      );
    });

    test('a week is in averages with how far the readings went', () {
      final stats = [
        for (var h = 167; h > 0; h--)
          (
            from: _ago(h * 60 + 40),
            to: _ago(h * 60 - 20),
            value: 20.0 + h % 2,
            min: 19.0,
            max: 22.0,
          ),
      ];
      final view = HistoryView.of(
        'sensor.a',
        HistoryAnswer(stats: stats, longTerm: true),
        HistoryRange.week,
        now: historyTestNow,
        live: _state('sensor.a', '20.5', {'state_class': 'measurement'}),
      );
      expect(view.averaged, isTrue);
      final line = view.line.single;
      expect(line, hasLength(inInclusiveRange(84, 88)));
      expect(line[10].value, closeTo(20.5, 1e-9));
      expect((line[10].min, line[10].max), (19.0, 22.0));
      expect(line.last.at, historyTestNow);
      expect(view.average, closeTo(20.5, .01));
      expect(view.lowest?.value, 19);
      expect(view.highest?.value, 22);
    });

    test('a month is in whole days', () {
      final start = HistoryRange.month.start(historyTestNow);
      expect(start, DateTime(2026, 11, 24));
      final view = HistoryView.of(
        'sensor.a',
        HistoryAnswer(
          longTerm: true,
          stats: [
            for (var h = 0; h < 30 * 24 + 14; h++)
              (
                from: start.add(Duration(hours: h)),
                to: start.add(Duration(hours: h + 1)),
                // Each day goes from its number to 23 more.
                value: h ~/ 24 + h % 24.0,
                min: h ~/ 24 + h % 24.0,
                max: h ~/ 24 + h % 24.0,
              ),
          ],
        ),
        HistoryRange.month,
        now: historyTestNow,
        live: _state('sensor.a', '30', {'state_class': 'measurement'}),
      );
      expect(view.from, start);
      // One for each day and the two ends.
      expect(view.line.single, hasLength(33));
      expect(view.line.single[1].at, DateTime(2026, 11, 24, 12));
      expect(view.line.single[1].value, closeTo(11.5, 1e-9));
      expect(view.line.single[2].value, closeTo(12.5, 1e-9));
    });

    test('decimals go by what the readings came with', () {
      HistoryView of(List<String> rows, String live) => HistoryView.of(
        'input_number.a',
        HistoryAnswer(
          rows: [for (final (i, r) in rows.indexed) _row(r, 900 - i * 100)],
        ),
        HistoryRange.day,
        now: historyTestNow,
        live: _state('input_number.a', live),
      );
      expect(of(['19.5', '20'], '21').decimals, 1);
      expect(of(['19', '20'], '21').decimals, 0);
      expect(of(['19'], '21.123456').decimals, 3);
    });

    test('statistics with hours missing have a gap', () {
      final stats = [
        for (var h = 160; h > 0; h--)
          if (h < 50 || h > 60)
            (
              from: _ago(h * 60),
              to: _ago(h * 60 - 60),
              value: 1.0,
              min: 1.0,
              max: 1.0,
            ),
      ];
      HistoryView of(EntityState live) => HistoryView.of(
        'sensor.a',
        HistoryAnswer(stats: stats, longTerm: true),
        HistoryRange.week,
        now: historyTestNow,
        live: live,
      );
      const a = {'state_class': 'measurement'};
      final view = of(_state('sensor.a', '1', a));
      expect(view.gaps, [(from: _ago(60 * 60), to: _ago(49 * 60))]);
      expect(view.line, hasLength(2));
    });

    test('a thermostat has its target in steps and when it heated', () {
      Map<String, Object?> a(double now, double? goal, String doing) => {
        'current_temperature': now,
        'temperature': goal,
        'hvac_action': doing,
      };
      final view = HistoryView.of(
        'climate.a',
        HistoryAnswer(
          rows: [
            _row('heat', 1440, a(20, 21, 'heating')),
            _row('heat', 1200, a(21, 21, 'idle')),
            _row('heat', 600, a(20.5, 19, 'idle')),
            _row('off', 300, a(20, null, 'off')),
            _row('heat', 200, a(19, 22, 'heating')),
          ],
        ),
        HistoryRange.day,
        now: historyTestNow,
        live: _state('climate.a', 'heat', a(19.5, 22, 'heating')),
      );
      expect(view.ran('heating'), const Duration(minutes: 440));
      // Nothing to aim for while it is off.
      expect(view.targets, hasLength(2));
      expect(view.targets.first, [
        (at: _ago(1440), value: 21.0),
        (at: _ago(600), value: 21.0),
        (at: _ago(600), value: 19.0),
        (at: _ago(300), value: 19.0),
      ]);
      expect(view.line.single.last.value, 19.5);
      expect((view.lowest?.value, view.highest?.value), (19, 21));
    });

    test('a moment counts once and only inside the range', () {
      final pressed = _ago(100).toUtc().toIso8601String();
      final view = HistoryView.of(
        'button.a',
        HistoryAnswer(
          rows: [
            _row(_ago(3000).toUtc().toIso8601String(), 1440),
            _row(pressed, 100),
            _row('unavailable', 50),
            // Home Assistant restarted.
            _row(pressed, 40),
          ],
        ),
        HistoryRange.day,
        now: historyTestNow,
        live: _state('button.a', pressed),
      );
      expect([for (final m in view.moments) m.at], [_ago(100)]);
    });
  });

  group('the dialog', () {
    late Directory dir;
    late FakeHistorySocket socket;
    late NativeDashboardManager manager;

    setUpAll(() async {
      for (final font in ['Rubik', 'PatrickHand', 'Montserrat']) {
        await (FontLoader(
          font,
        )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
      }
      dir = await Directory.systemTemp.createTemp('native-dashboards-history');
      final log = Logger();
      socket = FakeHistorySocket(log);
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket,
      );
      await manager.init();
    });

    tearDownAll(() => dir.delete(recursive: true));

    setUp(() {
      historyClock = () => historyTestNow;
      changedAgoClock = () => historyTestNow;
      socket
        ..answers = true
        ..empty = false
        ..calls.clear();
      manager.words.value = historyTestWords;
      manager.entities.applyCompressed({'a': historyTestEntities()});
    });

    tearDown(() {
      manager.closeMoreInfo();
      manager.themeId.value = 'default';
      historyClock = DateTime.now;
      changedAgoClock = DateTime.now;
    });

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1280, 800),
      Brightness brightness = Brightness.light,
      String skin = 'default',
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      manager.themeId.value = skin;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Stack(children: [NativeMoreInfoLayer(manager: manager)]),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> history(
      WidgetTester tester,
      String id, {
      String? range,
    }) async {
      manager.showMoreInfo(id, history: true);
      await tester.pump();
      await tester.pump();
      if (range != null) {
        await tester.tap(find.text(range));
        await tester.pump();
        await tester.pump();
      }
    }

    /// Takes the dialog down with its timers.
    Future<void> done(WidgetTester tester) async {
      manager.closeMoreInfo();
      await tester.pumpWidget(const SizedBox());
    }

    final graph = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is HistoryGraphPainter,
    );
    final bar = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is HistoryBarPainter,
    );

    testWidgets('the button swaps the controls for the history and back', (
      tester,
    ) async {
      await pump(tester);
      manager.showMoreInfo('light.lamp');
      await tester.pump();
      expect(find.byType(MoreInfoHistory), findsNothing);
      expect(
        socket.calls.where((c) => '${c['type']}'.startsWith('history/')),
        isEmpty,
      );
      await tester.tap(find.byTooltip('History'));
      await tester.pump();
      await tester.pump();
      expect(bar, findsOneWidget);
      expect(find.text('For 15 min'), findsOneWidget);
      expect(find.text('On 2 times, 5 h 15 min in total'), findsOneWidget);
      await tester.tap(find.byTooltip('History'));
      await tester.pump();
      expect(find.byType(MoreInfoHistory), findsNothing);
      // The next one opens on its controls again.
      manager.toggleMoreInfoHistory();
      manager.closeMoreInfo();
      manager.showMoreInfo('light.lamp');
      await tester.pump();
      expect(find.byType(MoreInfoHistory), findsNothing);
      await done(tester);
    });

    testWidgets('a card action opens it on the history', (tester) async {
      await pump(tester);
      await manager.runAction({'action': 'history'}, entity: 'sensor.temp');
      await tester.pump();
      await tester.pump();
      expect(manager.moreInfo.value, 'sensor.temp');
      expect(graph, findsOneWidget);
      // Back closes what opened on its history.
      expect(manager.moreInfoHistoryBack(), isFalse);
      // The controls are a tap away, and Back then returns to them.
      manager
        ..toggleMoreInfoHistory()
        ..toggleMoreInfoHistory();
      expect(manager.moreInfoHistoryBack(), isTrue);
      expect(manager.moreInfoHistory.value, isFalse);
      // An entity of its own, as More info has it.
      await manager.runAction({
        'action': 'history',
        'entity': 'light.lamp',
      }, entity: 'sensor.temp');
      expect(manager.moreInfo.value, 'light.lamp');
      expect(withCoverOpens({'action': 'history'}, 'left'), {
        'action': 'history',
        'cover_opens': 'left',
      });
      await done(tester);
    });

    testWidgets('a sensor asks for the statistics of each range', (
      tester,
    ) async {
      await pump(tester);
      await history(tester, 'sensor.temp');
      Map<String, Object?> asked() => socket.calls.lastWhere(
        (c) => c['type'] == 'recorder/statistics_during_period',
      );
      expect(asked()['period'], '5minute');
      expect(find.text('20.9 °C'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Min to max'), findsNothing);
      for (final word in ['Min', 'Average', 'Max']) {
        expect(find.text(word), findsOneWidget);
      }
      await tester.tap(find.text('7 d'));
      await tester.pump();
      await tester.pump();
      expect(asked()['period'], 'hour');
      expect(find.text('Min to max'), findsOneWidget);
      await tester.tap(find.text('30 d'));
      await tester.pump();
      await tester.pump();
      expect(graph, findsOneWidget);
      expect(
        socket.calls.where((c) => c['type'] == 'history/history_during_period'),
        isEmpty,
      );
      // Read again every minute while it is up.
      final before = socket.calls.length;
      await tester.pump(const Duration(seconds: 61));
      expect(socket.calls.length, greaterThan(before));
      await done(tester);
    });

    testWidgets('an entity no card shows is asked about once its state is in', (
      tester,
    ) async {
      await pump(tester);
      manager.entities.applyCompressed({
        'r': ['sensor.temp'],
      });
      manager.showMoreInfo('sensor.temp', history: true);
      await tester.pump();
      bool asked(Map<String, dynamic> c) =>
          '${c['type']}'.startsWith(RegExp('history/|recorder/'));
      expect(socket.calls.where(asked), isEmpty);
      manager.entities.applyCompressed({'a': historyTestEntities()});
      await tester.pump();
      await tester.pump();
      expect(find.text('30 d'), findsOneWidget);
      expect(graph, findsOneWidget);
      expect(
        socket.calls.where((c) => c['type'] == 'history/history_during_period'),
        isEmpty,
      );
      await done(tester);
      // One that never says is asked about all the same.
      socket.calls.clear();
      await pump(tester);
      manager.showMoreInfo('light.gone', history: true);
      await tester.pump();
      expect(socket.calls.where(asked), isEmpty);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(find.text('No history in this period'), findsOneWidget);
      await done(tester);
    });

    test('a number that never moved has no scale under zero', () {
      HistoryScale of(double v) => HistoryScale.of(
        HistoryView(
          kind: HistoryKind.meter,
          from: _ago(60),
          to: historyTestNow,
          line: [
            [(at: _ago(60), value: v, min: v, max: v)],
          ],
        ),
      );
      expect(of(0).low, 0);
      expect(of(0).ticks.length, greaterThan(1));
      expect(of(5).low, 4);
      expect(of(-3).low, -4);
    });

    testWidgets('30 days only where Home Assistant has them', (tester) async {
      await pump(tester);
      await history(tester, 'sensor.new');
      expect(find.text('30 d'), findsNothing);
      await done(tester);
      await pump(tester);
      await history(tester, 'binary_sensor.door');
      expect(find.text('7 d'), findsOneWidget);
      expect(find.text('30 d'), findsNothing);
      await done(tester);
    });

    testWidgets('a meter is a line and nothing else', (tester) async {
      await pump(tester);
      await history(tester, 'sensor.energy', range: '7 d');
      expect(graph, findsOneWidget);
      expect(find.text('1,184.6 kWh'), findsOneWidget);
      expect(find.text('Min'), findsNothing);
      expect(find.text('Min to max'), findsNothing);
      await done(tester);
    });

    testWidgets('a thermostat has its target and how long it heated', (
      tester,
    ) async {
      await pump(tester);
      await history(tester, 'climate.hall');
      expect(find.text('20.8°'), findsOneWidget);
      expect(find.text('Heating, set to 21.0°'), findsOneWidget);
      expect(find.text('Target temperature'), findsOneWidget);
      expect(find.text('Heating'), findsNWidgets(2));
      expect(find.text('30 d'), findsNothing);
      await done(tester);
    });

    testWidgets('a door lists its changes, newest first', (tester) async {
      await pump(tester);
      await history(tester, 'binary_sensor.door');
      expect(find.text('For 42 min'), findsOneWidget);
      expect(find.text('Open 5 times, 21 min in total'), findsOneWidget);
      expect(find.text('1:58 PM'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('1:58 PM')).dy,
        lessThan(tester.getTopLeft(find.text('1:56 PM')).dy),
      );
      await done(tester);
    });

    testWidgets('a button has the times it was pressed', (tester) async {
      await pump(tester);
      await history(tester, 'button.bell');
      expect(find.text('6 times'), findsOneWidget);
      expect(find.text('Last at 2:02 PM'), findsOneWidget);
      expect(find.text('Pressed'), findsWidgets);
      await done(tester);
      await pump(tester);
      await history(tester, 'event.remote');
      expect(find.text('Double press'), findsOneWidget);
      await done(tester);
    });

    testWidgets('a touch reads that moment for five seconds', (tester) async {
      await pump(tester);
      await history(tester, 'binary_sensor.door');
      final box = tester.getRect(bar);
      // Ten minutes before now, closed since 1:58 PM.
      var finger = await tester.startGesture(
        Offset(box.right - box.width * 10 / 1440, box.top + 20),
      );
      await tester.pump();
      expect(find.text('Since 1:58 PM'), findsOneWidget);
      // Onto the two minutes it was open, which a finger covers.
      await finger.moveTo(
        Offset(box.right - box.width * 48 / 1440, box.top + 20),
      );
      await tester.pump();
      expect(find.text('1:56 PM to 1:58 PM'), findsOneWidget);
      await finger.moveTo(Offset(box.left + 1, box.top + 20));
      await tester.pump();
      expect(find.text('Until 9:22 PM'), findsOneWidget);
      await finger.up();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Until 9:22 PM'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('For 42 min'), findsOneWidget);
      await done(tester);

      await pump(tester);
      await history(tester, 'sensor.temp');
      final line = tester.getRect(graph);
      finger = await tester.startGesture(line.center);
      await tester.pump();
      expect(find.text('Now'), findsNothing);
      await finger.up();
      // Another range starts over.
      await tester.tap(find.text('7 d'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Now'), findsOneWidget);
      await done(tester);
    });

    testWidgets('no answer says so and tries again', (tester) async {
      socket.answers = false;
      await pump(tester);
      await history(tester, 'sensor.temp');
      expect(find.text('Home Assistant does not answer'), findsOneWidget);
      socket.answers = true;
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(graph, findsOneWidget);
      // A graph on screen stays when Home Assistant is gone for a moment.
      socket.answers = false;
      await tester.pump(const Duration(seconds: 61));
      expect(graph, findsOneWidget);
      await done(tester);
      socket
        ..answers = true
        ..empty = true;
      manager.entities.applyCompressed({
        'a': {
          'button.never': {
            's': 'unknown',
            'a': {'friendly_name': 'Never'},
          },
        },
      });
      await pump(tester);
      await history(tester, 'button.never');
      expect(find.text('No history in this period'), findsOneWidget);
      await done(tester);
    });

    for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
      for (final b in Brightness.values) {
        testWidgets('$skin in ${b.name} draws every kind at every size', (
          tester,
        ) async {
          for (final size in const [
            Size(1280, 800),
            Size(960, 480),
            Size(360, 740),
          ]) {
            for (final id in historyTestEntities().keys) {
              await pump(tester, size: size, skin: skin, brightness: b);
              await history(tester, id, range: '7 d');
              expect(
                graph.evaluate().length + bar.evaluate().length,
                1,
                reason: '$id at $size',
              );
              expect(tester.takeException(), isNull, reason: '$id at $size');
              await done(tester);
            }
          }
        });
      }
    }

    testWidgets('large text fits', (tester) async {
      for (final id in historyTestEntities().keys) {
        await pump(tester, size: const Size(360, 740), textScale: 1.5);
        await history(tester, id);
        expect(tester.takeException(), isNull, reason: id);
        await done(tester);
      }
    });
  });
}
