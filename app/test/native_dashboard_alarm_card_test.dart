import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_manager.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_alarms.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/alarms_overlay.dart' show AlarmWheel;
import 'package:kiosk_satellite/ui/clock_faces.dart' show FlipCard;
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/alarm_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/native_dashboard/timers_card.dart'
    show TickDialPainter;
import 'package:kiosk_satellite/ui/theme.dart';

/// The Time Alarm card shows the kiosk's alarms on a native dashboard in
/// seven layouts. Its plus sets an alarm on the card, Skip leaves the next
/// ring out with an Undo and a tap on an alarm opens its details.

/// Monday, December 21, at 10:48 PM.
final alarmTestNow = DateTime(2026, 12, 21, 22, 48);

const _work = Alarm(
  id: 'work',
  hour: 6,
  minute: 30,
  days: [1, 2, 3, 4, 5],
  label: 'Work',
);
const _kids = Alarm(
  id: 'kids',
  hour: 7,
  minute: 15,
  days: [1, 3, 5],
  label: 'Kids up',
);
const _swim = Alarm(
  id: 'swim',
  hour: 9,
  minute: 0,
  days: [0, 6],
  label: 'Swim',
);
const _nap = Alarm(id: 'nap', hour: 13, minute: 30, label: 'Nap', on: false);

class FakeAlarms extends ChangeNotifier implements DashboardAlarms {
  @override
  Listenable get changes => this;

  @override
  List<Alarm> alarms = const [_work, _kids, _swim, _nap];

  @override
  AlarmStatus status = const AlarmStatus();

  final out = <String, Set<DateTime>>{};
  final done = <String>[];

  @override
  DateTime? upcoming(Alarm alarm, DateTime now) {
    var at = nextRing(alarm, now);
    while (at != null && leftOut(alarm.id, at)) {
      at = nextRing(alarm, at);
    }
    return at;
  }

  @override
  bool leftOut(String id, DateTime at) => out[id]?.contains(at) ?? false;

  @override
  ({List<String> ids, DateTime at})? skipped(DateTime now) {
    final all = {for (final s in out.values) ...s}.toList()..sort();
    return all.isEmpty
        ? null
        : (
            ids: [
              for (final e in out.entries)
                if (e.value.contains(all.first)) e.key,
            ],
            at: all.first,
          );
  }

  @override
  bool clock24h = false;

  @override
  bool canManage = true;

  @override
  Future<({Alarm alarm, bool existed})> set(
    int hour,
    int minute,
    List<int> days,
  ) async {
    done.add('set $hour:$minute $days');
    for (final a in alarms) {
      if (a.hour == hour && a.minute == minute && '${a.days}' == '$days') {
        return (alarm: a, existed: true);
      }
    }
    final alarm = Alarm(
      id: 'new',
      hour: hour,
      minute: minute,
      days: days,
      date: days.isEmpty ? onceDate(hour, minute, alarmTestNow) : null,
    );
    alarms = sortAlarms([...alarms, alarm]);
    notifyListeners();
    return (alarm: alarm, existed: false);
  }

  @override
  Future<void> setEnabled(String id, bool on) async => done.add('$id $on');

  @override
  Future<void> skip() async => done.add('skip');

  @override
  Future<void> unskip() async => done.add('unskip');

  @override
  Future<void> stop() async => done.add('stop');

  @override
  void open([String? id]) => done.add('open ${id ?? 'view'}');

  /// Alarm Work snoozed until 6:40 AM, at 6:32 on Tuesday.
  void snoozeWork() {
    alarmCardClock = () => DateTime(2026, 12, 22, 6, 32);
    status = AlarmStatus(
      phase: AlarmPhase.snoozed,
      ids: const ['work'],
      at: DateTime(2026, 12, 22, 6, 30),
      snoozedUntil: DateTime(2026, 12, 22, 6, 40),
    );
  }

  void changed() => notifyListeners();
}

class FakeAlarmSocket extends DashboardHaSocket {
  FakeAlarmSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what the card works out', () {
    test('its layout, its count and its switches', () {
      expect(alarmLayoutOf(const {}), 'list');
      expect(alarmLayoutOf(const {'layout': 'ring'}), 'ring');
      expect(alarmLayoutOf(const {'layout': 7}), 'list');
      expect(alarmCountOf(const {}), isNull);
      expect(alarmCountOf(const {'alarms': 3}), 3);
      expect(alarmCountOf(const {'alarms': 0}), isNull);
      expect(alarmCountOf(const {'alarms': 'two'}), isNull);
      expect(alarmShowsOff(const {}), isTrue);
      expect(alarmShowsOff(const {'show_off': false}), isFalse);
      expect(alarmShowsSkip(const {'show_skip': false}), isFalse);
      expect(alarmKeypad(const {'alarm_input': 'keypad'}), isTrue);
    });

    test('the rings of the days ahead', () {
      final skipped = DateTime(2026, 12, 22, 6, 30);
      final days = alarmDays(
        const [
          _work,
          Alarm(id: 'same', hour: 6, minute: 30, days: [3]),
          _kids,
          _swim,
          _nap,
          // Rings once, tomorrow.
          Alarm(id: 'once', hour: 5, minute: 0, date: '2026-12-22'),
          // Rang once and is off.
          Alarm(id: 'past', hour: 4, minute: 0, on: false),
        ],
        alarmTestNow,
        leftOut: (id, at) => id == 'work' && at == skipped,
      );
      expect(days, hasLength(7));
      // Today's are behind.
      expect(days.first, isEmpty);
      expect(days[1], [
        (at: DateTime(2026, 12, 22, 5), skipped: false),
        (at: skipped, skipped: true),
      ]);
      // Two alarms at one minute are one ring.
      expect(days[2], [
        (at: DateTime(2026, 12, 23, 6, 30), skipped: false),
        (at: DateTime(2026, 12, 23, 7, 15), skipped: false),
      ]);
      expect(days[5], [(at: DateTime(2026, 12, 26, 9), skipped: false)]);
    });

    test('a skipped one time alarm keeps its place though it is off', () {
      final at = DateTime(2026, 12, 22, 5);
      final days = alarmDays(
        const [Alarm(id: 'once', hour: 5, minute: 0, on: false)],
        alarmTestNow,
        leftOut: (id, t) => t == at,
      );
      expect([for (final d in days) ...d], [(at: at, skipped: true)]);
    });
  });

  group('the card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late FakeAlarms alarms;

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
      dir = await Directory.systemTemp.createTemp('native-dashboards-alarms');
      final log = Logger();
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: FakeAlarmSocket(log),
      );
      await manager.init();
    });

    setUp(() {
      alarmCardClock = () => alarmTestNow;
      alarms = FakeAlarms();
      manager.alarms = alarms;
    });

    tearDown(() {
      alarmCardClock = DateTime.now;
      manager.alarms = null;
    });

    Future<void> pumpCard(
      WidgetTester tester,
      Map<String, Object?> config, {
      double width = 400,
      Brightness brightness = Brightness.light,
      String skin = 'default',
      ScreenClass screen = ScreenClass.regular,
      double textScale = 1,
      bool preview = false,
    }) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final compact = config['layout'] == 'compact';
      final m = DashboardMetrics.of(screen).withTextScale(textScale);
      final card = DashboardCard.fromJson({
        'type': 'time-alarm',
        ...config,
      }, 'a');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Builder(
            builder: (context) => Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                height: compact ? m.rowHeight : null,
                child: DashboardCardView(
                  key: UniqueKey(),
                  card: card,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: skin),
                    m,
                    preview: preview,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// Past the toast's time on screen.
    Future<void> toastGone(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    Finder rich(String text) => find.text(text, findRichText: true);

    testWidgets("its title is written as a Timers card's", (tester) async {
      for (final skin in const [
        'default',
        'glass',
        'notebook',
        'wood',
        'linen',
      ]) {
        for (final brightness in Brightness.values) {
          for (final width in const [220.0, 400.0]) {
            final styles = <TextStyle?>[];
            for (final type in const ['time-alarm', 'timers']) {
              await pumpCard(
                tester,
                {'type': type, 'title': 'Kitchen'},
                width: width,
                brightness: brightness,
                skin: skin,
              );
              styles.add(tester.widget<Text>(find.text('Kitchen')).style);
            }
            expect(
              styles.first,
              styles.last,
              reason: '$skin ${brightness.name} at $width',
            );
          }
        }
      }
    });

    testWidgets('a list has every alarm with its switch', (tester) async {
      await pumpCard(tester, {'title': 'Mornings'});
      double top(String text) => tester.getTopLeft(rich(text)).dy;
      expect(top('6:30 AM'), lessThan(top('7:15 AM')));
      expect(top('7:15 AM'), lessThan(top('9:00 AM')));
      expect(top('9:00 AM'), lessThan(top('1:30 PM')));
      // The next one says how long until it rings.
      expect(rich('in 7 h 42 min · Weekdays'), findsOneWidget);
      expect(rich('Mon, Wed, Fri'), findsOneWidget);
      expect(rich('Weekends'), findsOneWidget);
      expect(rich('Once'), findsOneWidget);
      final switches = tester
          .widgetList<DashboardSwitch>(find.byType(DashboardSwitch))
          .toList();
      expect([for (final s in switches) s.value], [true, true, true, false]);
      await tester.tap(find.byType(DashboardSwitch).at(1));
      await tester.tap(find.byType(DashboardSwitch).last);
      expect(alarms.done, ['kids false', 'nap true']);
      // A tap on an alarm opens its details and the header the view.
      alarms.done.clear();
      await tester.tap(find.text('Swim'));
      await tester.tap(find.text('Mornings'));
      expect(alarms.done, ['open swim', 'open view']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a blank title leaves the header out', (tester) async {
      final icon = find.byWidgetPredicate(
        (w) => w is MdiIcon && w.name.startsWith('mdi:alarm'),
      );
      final plus = find.bySemanticsLabel('Set an alarm');
      for (final layout in alarmCardLayouts) {
        if (layout == 'compact') continue;
        for (final title in [null, '', '  ']) {
          await pumpCard(tester, {'layout': layout, 'title': ?title});
          expect(find.text('Alarms'), findsNothing, reason: layout);
          expect(find.text('Next alarm'), findsNothing, reason: layout);
          expect(icon, findsNothing, reason: layout);
          expect(plus, findsOneWidget, reason: layout);
        }
        final bare = tester.getSize(find.byType(AlarmCard)).height;
        await pumpCard(tester, {'layout': layout, 'title': 'Mornings'});
        expect(find.text('Mornings'), findsOneWidget, reason: layout);
        expect(icon, findsOneWidget, reason: layout);
        expect(plus, findsOneWidget, reason: layout);
        expect(
          tester.getSize(find.byType(AlarmCard)).height,
          // A List and Tiles have the button at their foot instead.
          layout == 'list' || layout == 'tiles'
              ? greaterThanOrEqualTo(bare)
              : greaterThan(bare),
          reason: layout,
        );
        // Its cross closes a new alarm, with a header and without one.
        for (final title in ['', 'Mornings']) {
          await pumpCard(tester, {'layout': layout, 'title': title});
          await tester.tap(plus);
          await tester.pumpAndSettle();
          expect(find.byType(AlarmWheel), findsOneWidget, reason: layout);
          expect(plus, findsNothing, reason: layout);
          await tester.tap(find.bySemanticsLabel('Cancel'));
          await tester.pumpAndSettle();
          expect(find.byType(AlarmWheel), findsNothing, reason: layout);
          expect(plus, findsOneWidget, reason: layout);
        }
      }
      // A user who may not set alarms has no plus in the header's place.
      alarms.canManage = false;
      for (final layout in alarmCardLayouts) {
        await pumpCard(tester, {'layout': layout});
        expect(plus, findsNothing, reason: layout);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a list keeps to its count and to the alarms that are on', (
      tester,
    ) async {
      await pumpCard(tester, {'title': 'Wake up', 'alarms': 2});
      expect(find.text('Wake up'), findsOneWidget);
      expect(find.byType(DashboardSwitch), findsNWidgets(2));
      expect(find.text('+2 more'), findsOneWidget);
      await pumpCard(tester, {'show_off': false});
      expect(find.byType(DashboardSwitch), findsNWidgets(3));
      expect(find.text('Nap'), findsNothing);
      expect(find.textContaining('more'), findsNothing);
      // With none on, it says so and opens the Alarms view.
      alarms
        ..alarms = const [_nap]
        ..changed();
      await tester.pump();
      expect(find.text('No alarms set'), findsOneWidget);
      await tester.tap(find.text('Alarms').last);
      expect(alarms.done, ['open view']);
    });

    testWidgets('tiles have the days an alarm repeats on', (tester) async {
      await pumpCard(tester, {'layout': 'tiles'});
      expect(find.byType(DashboardSwitch), findsNWidgets(4));
      // Two to a line, seven letters on the three that repeat.
      final work = tester.getTopLeft(find.text('Work'));
      final kids = tester.getTopLeft(find.text('Kids up'));
      final swim = tester.getTopLeft(find.text('Swim'));
      expect(kids.dy, work.dy);
      expect(swim.dy, greaterThan(work.dy));
      expect(find.text('W'), findsNWidgets(3));
      expect(find.text('Once'), findsOneWidget);
      await tester.tap(find.text('Kids up'));
      expect(alarms.done, ['open kids']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Next alarm has it large over the ones after it', (
      tester,
    ) async {
      await pumpCard(tester, {'layout': 'next'});
      expect(rich('6:30 AM'), findsOneWidget);
      expect(find.text('in 7 h 42 min'), findsOneWidget);
      expect(find.text('Tomorrow'), findsOneWidget);
      // The ones that ring, each with its day, and not the one that is off.
      expect(find.text('Kids up'), findsOneWidget);
      expect(find.text('Wednesday'), findsOneWidget);
      expect(find.text('Saturday'), findsOneWidget);
      expect(find.text('Nap'), findsNothing);
      await tester.tap(find.text('Skip'));
      expect(alarms.done, ['skip']);
      await pumpCard(tester, {
        'layout': 'next',
        'alarms': 2,
        'show_skip': false,
      });
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Swim'), findsNothing);
      expect(find.text('+1 more'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a skipped ring stays with an Undo', (tester) async {
      alarms.out['work'] = {DateTime(2026, 12, 22, 6, 30)};
      for (final layout in ['next', 'ring', 'flip', 'week']) {
        await pumpCard(tester, {'layout': layout});
        expect(
          find.text('Tomorrow at 6:30 AM is skipped'),
          findsOneWidget,
          reason: layout,
        );
        await tester.tap(find.text('Undo'));
        expect(alarms.done, ['unskip'], reason: layout);
        alarms.done.clear();
        expect(tester.takeException(), isNull, reason: layout);
      }
      // The next ring is the one after it.
      await pumpCard(tester, {'layout': 'next'});
      expect(find.text('in 31 h 42 min'), findsOneWidget);
      alarms
        ..out.clear()
        ..changed();
      await tester.pump();
      expect(find.text('Undo'), findsNothing);
      expect(find.text('in 7 h 42 min'), findsOneWidget);
    });

    testWidgets('a skipped ring with nothing left to ring', (tester) async {
      alarms
        ..alarms = const [Alarm(id: 'once', hour: 6, minute: 0, on: false)]
        ..out['once'] = {DateTime(2026, 12, 22, 6)};
      for (final layout in ['next', 'ring', 'flip', 'week']) {
        await pumpCard(tester, {'layout': layout});
        expect(find.text('No alarms set'), findsOneWidget, reason: layout);
        expect(find.text('Undo'), findsOneWidget, reason: layout);
        expect(tester.takeException(), isNull, reason: layout);
      }
    });

    testWidgets('Ring is lit for the time left', (tester) async {
      await pumpCard(tester, {'layout': 'ring'});
      TickDialPainter dial() =>
          tester
                  .widgetList<CustomPaint>(find.byType(CustomPaint))
                  .map((p) => p.painter)
                  .firstWhere((p) => p is TickDialPainter)
              as TickDialPainter;
      // 7 h 42 min of 12 hours.
      expect(dial().share, closeTo(.6417, .001));
      expect(find.text('6:30'), findsOneWidget);
      expect(find.text('AM'), findsOneWidget);
      expect(find.text('Work'), findsOneWidget);
      alarms
        ..snoozeWork()
        ..changed();
      await tester.pump();
      expect(find.text('6:40'), findsOneWidget);
      expect(find.text('Snoozed until 6:40 AM'), findsOneWidget);
      expect(find.text('in 8 min'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      await tester.tap(find.text('Stop'));
      expect(alarms.done, ['stop']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Flip Clock has the hour, the minute and AM', (tester) async {
      await pumpCard(tester, {'layout': 'flip'});
      List<String> faces() => [
        for (final f in tester.widgetList<FlipCard>(find.byType(FlipCard)))
          f.value,
      ];
      expect(faces(), ['6', '30']);
      expect(find.text('AM'), findsOneWidget);
      expect(rich('Tomorrow · in 7 h 42 min'), findsOneWidget);
      alarms.clock24h = true;
      await pumpCard(tester, {'layout': 'flip'});
      expect(faces(), ['06', '30']);
      expect(find.text('AM'), findsNothing);
    });

    testWidgets('Week has the rings of seven days', (tester) async {
      await pumpCard(tester, {'layout': 'week'});
      for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
        expect(find.text(day), findsOneWidget, reason: day);
      }
      expect(find.text('6:30'), findsNWidgets(4));
      expect(find.text('7:15'), findsNWidgets(2));
      expect(find.text('9:00'), findsNWidgets(2));
      expect(find.text('Skip'), findsOneWidget);
      // Four days where the card is half a section.
      await pumpCard(tester, {'layout': 'week'}, width: 196);
      expect(find.text('Thu'), findsOneWidget);
      expect(find.text('Fri'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Compact is one row that opens the Alarms view', (
      tester,
    ) async {
      await pumpCard(tester, {'layout': 'compact'});
      expect(find.text('6:30 AM'), findsOneWidget);
      expect(find.text('Tomorrow · Work'), findsOneWidget);
      expect(find.text('in 7 h 42 min'), findsOneWidget);
      await tester.tap(find.text('6:30 AM'));
      expect(alarms.done, ['open view']);
      await pumpCard(tester, {'layout': 'compact'}, width: 196);
      expect(find.text('in 7 h 42 min'), findsNothing);
      alarms.alarms = const [];
      await pumpCard(tester, {'layout': 'compact'});
      expect(find.text('No alarms'), findsOneWidget);
      expect(find.text('Set an alarm'), findsOneWidget);
      alarms
        ..alarms = const [_work]
        ..snoozeWork();
      await pumpCard(tester, {'layout': 'compact'});
      expect(find.text('Snoozed until 6:40 AM'), findsOneWidget);
      alarms.done.clear();
      await tester.tap(find.text('Stop'));
      expect(alarms.done, ['stop']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a snoozed alarm has Stop in place of its switch', (
      tester,
    ) async {
      // It rings once, so it is off already.
      alarms
        ..alarms = [_work.copyWith(on: false, days: []), _kids]
        ..snoozeWork();
      for (final layout in ['list', 'tiles']) {
        await pumpCard(tester, {'layout': layout, 'show_off': false});
        expect(find.byType(DashboardSwitch), findsOneWidget, reason: layout);
        expect(rich('Snoozed until 6:40 AM'), findsOneWidget, reason: layout);
        await tester.tap(find.text('Stop'));
      }
      expect(alarms.done, ['stop', 'stop']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the plus sets an alarm on the card with the wheel', (
      tester,
    ) async {
      await pumpCard(tester, {});
      await tester.tap(find.bySemanticsLabel('Set an alarm'));
      await tester.pumpAndSettle();
      expect(find.byType(AlarmWheel), findsOneWidget);
      // The next full hour, once.
      expect(find.text('Rings in 1 h 12 min'), findsNothing);
      expect(find.text('Rings in 12 min'), findsOneWidget);
      expect(find.text('Repeat'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Tuesday'));
      await tester.tap(find.bySemanticsLabel('Thursday'));
      await tester.pump();
      expect(rich('Tue, Thu'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Thursday'));
      await tester.pump();
      await tester.tap(find.text('Set'));
      await tester.pump();
      expect(alarms.done, ['set 23:0 [2]']);
      expect(find.byType(AlarmWheel), findsNothing);
      expect(rich('11:00 PM'), findsOneWidget);
      // The toast opens the new alarm's details.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Alarm set'), findsOneWidget);
      expect(find.text('Rings in 24 h 12 min'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      expect(alarms.done.last, 'open new');
      await toastGone(tester);
    });

    testWidgets('the wheel scrolls to another time', (tester) async {
      await pumpCard(tester, {});
      await tester.tap(find.bySemanticsLabel('Set an alarm'));
      await tester.pumpAndSettle();
      final wheels = find.byType(ListWheelScrollView);
      final extent = tester
          .widget<ListWheelScrollView>(wheels.at(1))
          .itemExtent;
      await tester.drag(wheels.at(1), Offset(0, -3 * extent));
      await tester.pumpAndSettle();
      expect(find.text('Rings in 15 min'), findsOneWidget);
      await tester.tap(find.text('Set'));
      await tester.pump();
      expect(alarms.done, ['set 23:3 []']);
      await toastGone(tester);
    });

    testWidgets('an alarm that exists is turned on, not set twice', (
      tester,
    ) async {
      alarms.alarms = const [Alarm(id: 'late', hour: 23, minute: 0)];
      await pumpCard(tester, {});
      await tester.tap(find.bySemanticsLabel('Set an alarm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text('You already have an alarm at 11:00 PM'),
        findsOneWidget,
      );
      expect(alarms.alarms, hasLength(1));
      await toastGone(tester);
    });

    testWidgets('the keypad takes a time from the right', (tester) async {
      await pumpCard(tester, {'alarm_input': 'keypad', 'alarms': 1});
      await tester.tap(find.bySemanticsLabel('Set an alarm'));
      await tester.pumpAndSettle();
      Future<void> type(List<String> keys) async {
        for (final k in keys) {
          await tester.tap(find.bySemanticsLabel(k).last);
        }
        await tester.pump();
      }

      // Set waits for a time that can be.
      await tester.tap(find.text('Set'));
      expect(alarms.done, isEmpty);
      await type(['6', '4']);
      expect(rich('00:64'), findsOneWidget);
      await tester.tap(find.text('Set'));
      expect(alarms.done, isEmpty);
      await type(['5']);
      expect(rich('06:45'), findsOneWidget);
      // 11 PM comes next, so it starts on PM.
      expect(find.text('Rings in 19 h 57 min'), findsOneWidget);
      await tester.tap(find.text('AM').last);
      await tester.pump();
      expect(find.text('Rings in 7 h 57 min'), findsOneWidget);
      // A key with no room left does nothing, and Delete takes one out.
      await type(['00', 'Delete', '0']);
      expect(rich('06:40'), findsOneWidget);
      await tester.tap(find.text('Set'));
      await tester.pump();
      expect(alarms.done, ['set 6:40 []']);
      await toastGone(tester);
      // Twenty-four hours have no AM or PM.
      alarms.clock24h = true;
      await pumpCard(tester, {'alarm_input': 'keypad'});
      await tester.tap(find.bySemanticsLabel('Set an alarm'));
      await tester.pumpAndSettle();
      expect(find.text('PM'), findsNothing);
      await type(['1', '8', '3', '0']);
      await tester.tap(find.text('Set'));
      await tester.pump();
      expect(alarms.done.last, 'set 18:30 []');
      await toastGone(tester);
    });

    testWidgets('no alarm at all says so and sets one', (tester) async {
      alarms.alarms = const [];
      for (final layout in alarmCardLayouts) {
        if (layout == 'compact') continue;
        await pumpCard(tester, {'layout': layout});
        expect(find.text('No alarms'), findsOneWidget, reason: layout);
        await tester.tap(find.text('Set an alarm'));
        await tester.pumpAndSettle();
        expect(find.byType(AlarmWheel), findsOneWidget, reason: layout);
        // The cross closes it.
        await tester.tap(find.bySemanticsLabel('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('No alarms'), findsOneWidget, reason: layout);
        expect(tester.takeException(), isNull, reason: layout);
      }
      expect(alarms.done, isEmpty);
    });

    testWidgets('a user who may not manage alarms only sees them', (
      tester,
    ) async {
      alarms.canManage = false;
      await pumpCard(tester, {});
      expect(find.bySemanticsLabel('Set an alarm'), findsNothing);
      await tester.tap(find.byType(DashboardSwitch).first);
      expect(alarms.done.where((d) => d.startsWith('work')), isEmpty);
      alarms.out['work'] = {DateTime(2026, 12, 22, 6, 30)};
      for (final layout in alarmCardSkipping) {
        await pumpCard(tester, {'layout': layout});
        expect(find.text('Skip'), findsNothing, reason: layout);
        expect(find.text('Undo'), findsNothing, reason: layout);
      }
      alarms.alarms = const [];
      await pumpCard(tester, {});
      expect(find.text('No alarms'), findsOneWidget);
      expect(find.text('Set an alarm'), findsNothing);
      // An alarm that is snoozed can still be stopped.
      alarms
        ..alarms = const [_work]
        ..snoozeWork();
      await pumpCard(tester, {});
      expect(find.text('Stop'), findsOneWidget);
    });

    testWidgets('sample alarms stand in while the card is edited', (
      tester,
    ) async {
      alarms.alarms = const [];
      for (final layout in alarmCardLayouts) {
        await pumpCard(tester, {'layout': layout}, preview: true);
        expect(find.text('No alarms'), findsNothing, reason: layout);
        expect(tester.takeException(), isNull, reason: layout);
      }
      await pumpCard(tester, {}, preview: true);
      expect(find.byType(DashboardSwitch), findsNWidgets(4));
      await tester.tap(find.byType(DashboardSwitch).first);
      await tester.tap(find.text('Alarm').first);
      expect(alarms.done, isEmpty);
      // Alarms of its own are what it shows.
      alarms.alarms = const [_work];
      await pumpCard(tester, {}, preview: true);
      expect(find.byType(DashboardSwitch), findsOneWidget);
    });

    testWidgets('two alarms at one minute are one ring', (tester) async {
      alarms.alarms = const [
        _work,
        Alarm(id: 'gym', hour: 6, minute: 30, days: [2], label: 'Gym'),
      ];
      await pumpCard(tester, {'layout': 'ring'});
      expect(find.text('Work, Gym'), findsOneWidget);
    });

    testWidgets('a ring days away has its day and no hours', (tester) async {
      alarms.alarms = const [_swim];
      await pumpCard(tester, {'layout': 'next'});
      expect(find.text('Saturday'), findsOneWidget);
      expect(find.textContaining('in '), findsNothing);
    });

    testWidgets('it draws at every size, in every skin and in both themes', (
      tester,
    ) async {
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final brightness in Brightness.values) {
          for (final layout in alarmCardLayouts) {
            for (final (width, screen, scale) in [
              (400.0, ScreenClass.regular, 1.0),
              (196.0, ScreenClass.regular, 1.0),
              (300.0, ScreenClass.compact, 1.0),
              (147.0, ScreenClass.compact, 1.0),
              (320.0, ScreenClass.phone, 1.5),
              (900.0, ScreenClass.regular, 1.0),
            ]) {
              for (final title in ['', 'Mornings']) {
                await pumpCard(
                  tester,
                  {'layout': layout, 'title': title},
                  width: width,
                  screen: screen,
                  textScale: scale,
                  skin: skin,
                  brightness: brightness,
                );
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$skin $brightness $layout $width $title',
                );
              }
            }
          }
        }
      }
    });

    testWidgets('the wheel and the keypad fit every size', (tester) async {
      for (final input in ['wheel', 'keypad']) {
        for (final (width, screen, scale) in [
          (400.0, ScreenClass.regular, 1.0),
          (196.0, ScreenClass.regular, 1.0),
          (147.0, ScreenClass.compact, 1.0),
          (320.0, ScreenClass.phone, 1.5),
          (900.0, ScreenClass.regular, 1.0),
        ]) {
          for (final (h24, title) in [
            (false, ''),
            (true, ''),
            (false, 'Mornings'),
          ]) {
            alarms.clock24h = h24;
            await pumpCard(
              tester,
              {'alarm_input': input, 'title': title},
              width: width,
              screen: screen,
              textScale: scale,
            );
            await tester.tap(find.bySemanticsLabel('Set an alarm'));
            await tester.pumpAndSettle();
            expect(find.text('Set'), findsOneWidget);
            expect(
              tester.takeException(),
              isNull,
              reason: '$input $width $scale $h24',
            );
          }
        }
      }
    });

    test('a card is a section wide and as tall as what it lists', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      for (final layout in alarmCardLayouts) {
        final card = DashboardCard.fromJson({
          'type': 'time-alarm',
          'layout': layout,
        }, layout);
        expect(card.grid.columns, 12);
        expect(card.grid.rows, layout == 'compact' ? 1 : 3);
        final height = alarmCardHeight(card, 400, m);
        expect(
          height,
          layout == 'compact' ? m.rowHeight : greaterThan(2 * m.rowHeight),
          reason: layout,
        );
      }
      expect(DashboardCard.fitsContent('time-alarm'), isTrue);
    });

    testWidgets('an accent color of its own takes the place of the skin\'s', (
      tester,
    ) async {
      const pink = Color(0xFFE91E63);
      List<Color?> icons() => [
        for (final i in tester.widgetList<MdiIcon>(
          find.byWidgetPredicate(
            (w) => w is MdiIcon && w.name.startsWith('mdi:alarm'),
          ),
        ))
          i.color,
      ];
      TickDialPainter dial() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<TickDialPainter>()
          .single;
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final layout in alarmCardLayouts) {
          await pumpCard(tester, {
            'layout': layout,
            'title': 'Mornings',
          }, skin: skin);
          expect(icons(), isNot(contains(pink)), reason: '$skin $layout');
          await pumpCard(tester, {
            'layout': layout,
            'title': 'Mornings',
            'color': '#E91E63',
          }, skin: skin);
          expect(icons(), [pink], reason: '$skin $layout');
          expect(tester.takeException(), isNull, reason: '$skin $layout');
        }
        await pumpCard(tester, {
          'layout': 'ring',
          'color': '#E91E63',
        }, skin: skin);
        expect(dial().color, pink, reason: skin);
        final button = tester.widget<DashboardSwitch>(await () async {
          await pumpCard(tester, {'color': '#E91E63'}, skin: skin);
          return find.byType(DashboardSwitch).first;
        }());
        expect(button.scope.theme.primary, pink, reason: skin);
      }
      // Words in it are lighter where it is too dark to read on its tint.
      await pumpCard(tester, {
        'layout': 'next',
        'color': '#E91E63',
      }, brightness: Brightness.dark);
      // The app's theme fades from light to dark.
      await tester.pump(const Duration(seconds: 1));
      final words = tester.widget<Text>(find.text('in 7 h 42 min')).style!;
      expect(
        words.color!.computeLuminance(),
        greaterThan(pink.computeLuminance()),
      );
      // A snoozed alarm is amber on any accent.
      alarms.snoozeWork();
      await pumpCard(tester, {
        'layout': 'ring',
        'title': 'Mornings',
        'color': '#E91E63',
      });
      expect(icons(), isNot(contains(pink)));
      expect(dial().color, isNot(pink));
      // A color the app does not know leaves the skin's.
      alarms = FakeAlarms();
      manager.alarms = alarms;
      await pumpCard(tester, {'layout': 'ring'});
      final skins = dial().color;
      await pumpCard(tester, {'layout': 'ring', 'color': 'no-such-color'});
      expect(dial().color, skins);
    });

    testWidgets('its settings', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      List<SettingRow> rows(Map<String, Object?> card) => cardSettings(
        context,
        {'type': 'time-alarm', ...card},
        h24: false,
        manager: manager,
      ).expand((g) => g.rows).toList();
      SettingRow row(Map<String, Object?> card, String id) =>
          rows(card).firstWhere((r) => r.id == id);
      const own = {
        'title',
        'layout',
        'alarms',
        'show_off',
        'alarm_input',
        'show_skip',
        'color',
      };
      List<String> ids(String layout) => [
        for (final r in rows({'layout': layout}))
          if (own.contains(r.id)) r.id,
      ];

      final layout = row({}, 'layout');
      expect(layout.value, 'list');
      expect(layout.options, [
        ('list', 'List'),
        ('tiles', 'Tiles'),
        ('next', 'Next alarm'),
        ('ring', 'Ring'),
        ('flip', 'Flip Clock'),
        ('week', 'Week'),
        ('compact', 'Compact'),
      ]);
      expect(layout.apply!('week')['layout'], 'week');
      expect(layout.apply!('list').containsKey('layout'), isFalse);
      // A row for what the layout can use and no other.
      expect(ids('list'), [
        'title',
        'layout',
        'alarms',
        'show_off',
        'alarm_input',
        'color',
      ]);
      expect(ids('tiles'), ids('list'));
      expect(ids('next'), [
        'title',
        'layout',
        'alarms',
        'alarm_input',
        'show_skip',
        'color',
      ]);
      for (final l in ['ring', 'flip', 'week']) {
        expect(ids(l), [
          'title',
          'layout',
          'alarm_input',
          'show_skip',
          'color',
        ]);
      }
      expect(ids('compact'), ['layout', 'color']);
      expect(rows({}).any((r) => r.id == 'entity' || r.id == 'name'), isFalse);

      final count = row({}, 'alarms');
      expect(count.value, 'all');
      expect(count.options.first, ('all', 'All'));
      expect(count.apply!('4')['alarms'], 4);
      expect(
        row({'alarms': 4}, 'alarms').apply!('all').containsKey('alarms'),
        isFalse,
      );
      expect(row({'alarms': 4}, 'alarms').value, '4');
      final off = row({}, 'show_off');
      expect(off.value, isTrue);
      expect(off.apply!(false)['show_off'], isFalse);
      expect(off.apply!(true).containsKey('show_off'), isFalse);
      final skip = row({'layout': 'ring'}, 'show_skip');
      expect(skip.value, isTrue);
      expect(skip.apply!(false)['show_skip'], isFalse);
      expect(skip.apply!(true).containsKey('show_skip'), isFalse);
      final accent = row({}, 'color');
      expect(accent.title, 'Accent color');
      expect(accent.value, isNull);
      expect(accent.apply!('pink')['color'], 'pink');
      expect(
        row({'color': 'pink'}, 'color').apply!(null).containsKey('color'),
        isFalse,
      );
      final input = row({}, 'alarm_input');
      expect(input.value, 'wheel');
      expect(input.apply!('keypad')['alarm_input'], 'keypad');
      expect(input.apply!('wheel').containsKey('alarm_input'), isFalse);
    });
  });
}
