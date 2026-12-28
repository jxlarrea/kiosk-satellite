import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_calendar.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/calendar_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The Calendar card shows the calendars of Settings > Calendar on a
/// native dashboard in four layouts: Agenda, Up next, Week strip and
/// Compact. A tap opens the Calendar view.

/// Saturday, December 12, at 3:10 PM.
final _now = DateTime(2026, 12, 12, 15, 10);

DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 12, day, hour, minute);

CalendarEvent _timed(
  String summary,
  DateTime start,
  DateTime end,
  List<String> calendars, {
  String location = '',
}) => CalendarEvent(
  summary: summary,
  start: start,
  end: end,
  allDay: false,
  calendars: calendars,
  location: location,
);

CalendarEvent _allDay(
  String summary,
  int day,
  List<String> calendars, {
  int days = 1,
}) => CalendarEvent(
  summary: summary,
  start: _at(day, 0),
  end: _at(day + days, 0),
  allDay: true,
  calendars: calendars,
);

const _leo = 'calendar.leo', _sam = 'calendar.sam', _mia = 'calendar.mia';
const _home = 'calendar.home';

final _market = _timed('Farmers market', _at(12, 9), _at(12, 10, 30), [_sam]);
final _soccer = _timed("Leo's soccer game", _at(12, 14, 30), _at(12, 16), [
  _leo,
], location: 'Lincoln Field');
final _dinner = _timed(
  'Dinner with the Parkers',
  _at(12, 18, 30),
  _at(12, 20, 30),
  [_sam, _mia],
  location: 'Osteria Lupo',
);
final _recycling = _allDay('Recycling', 13, [_home]);
final _brunch = _timed("Brunch at Nana's", _at(13, 11), _at(13, 12), [_sam]);
final _dentist = _timed('Dentist', _at(14, 8, 15), _at(14, 9), [_mia]);
final _piano = _timed('Piano lesson', _at(14, 16, 30), _at(14, 17), [_leo]);
final _offsite = _allDay('Team offsite', 15, [_sam], days: 2);

List<CalendarEvent> get _week =>
    [_market, _soccer, _dinner, _recycling, _brunch, _dentist, _piano, _offsite]
      ..sort(compareEvents);

class _FakeCalendar extends ChangeNotifier implements DashboardCalendar {
  @override
  Listenable get changes => this;

  @override
  List<CalendarSource> calendars = const [
    CalendarSource(entity: _leo, name: 'Leo', color: '72,130,132'),
    CalendarSource(entity: _sam, name: 'Sam', color: '192,97,58'),
    CalendarSource(entity: _mia, name: 'Mia', color: '138,90,156'),
    CalendarSource(entity: _home, name: 'Home', color: '168,122,31'),
  ];

  @override
  Set<String> hidden = const {};

  @override
  List<CalendarEvent> events = const [];

  @override
  bool clock24h = false;

  @override
  ({String url, Map<String, String> headers})? picture(String entity) => null;

  final watched = <Object, (DateTime, DateTime)>{};

  @override
  void watch(Object holder, DateTime from, DateTime to) =>
      watched[holder] = (from, to);

  @override
  void unwatch(Object holder) => watched.remove(holder);

  void changed() => notifyListeners();
}

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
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

  group('what a card lists', () {
    test('an agenda has what is left of today and each later day', () {
      final agenda = calendarAgenda(_week, _now, days: 3, limit: 6);
      expect(agenda.more, 0);
      expect(
        [
          for (final d in agenda.days)
            '${d.day.day}: ${d.events.map((e) => e.summary).join(', ')}',
        ],
        [
          // The market is over.
          "12: Leo's soccer game, Dinner with the Parkers",
          // The all-day one first.
          "13: Recycling, Brunch at Nana's",
          '14: Dentist, Piano lesson',
        ],
      );
    });

    test('an agenda counts what its limit leaves out', () {
      final agenda = calendarAgenda(_week, _now, days: 4, limit: 3);
      expect(agenda.days.map((d) => d.events.length), [2, 1]);
      // Brunch, Dentist, Piano lesson and the offsite.
      expect(agenda.more, 4);
    });

    test('today stays in an agenda with nothing left on it', () {
      final agenda = calendarAgenda(
        [_market, _brunch],
        _now,
        days: 3,
        limit: 6,
      );
      expect(agenda.days.map((d) => d.day.day), [12, 13]);
      expect(agenda.days.first.events, isEmpty);
    });

    test('an event over several days is listed on its first', () {
      expect(calendarDayEvents(_week, _at(15, 0), _now).map((e) => e.summary), [
        'Team offsite',
      ]);
      expect(calendarDayEvents(_week, _at(16, 0), _now), isEmpty);
      // One that began before today is today's.
      final trip = _allDay('Trip', 11, [_sam], days: 3);
      expect(calendarDayEvents([trip], _now, _now), [trip]);
    });

    test('what is coming starts with what is on', () {
      final allDay = _allDay('Birthday', 12, [_mia]);
      expect(
        calendarComing([..._week, allDay], _now, days: 2).map((e) => e.summary),
        [
          "Leo's soccer game",
          'Dinner with the Parkers',
          // Today's all-day one after today's timed ones.
          'Birthday',
          'Recycling',
          "Brunch at Nana's",
        ],
      );
      expect(calendarEventIsOn(_soccer, _now), isTrue);
      expect(calendarEventIsOn(_dinner, _now), isFalse);
      expect(calendarEventIsOn(allDay, _now), isFalse);
    });

    test('a card keeps to its calendars, or leaves the hidden ones out', () {
      // Hidden with its chip in the Calendar view.
      final shown = calendarCardEvents(_week, hidden: {_sam});
      expect(shown.map((e) => e.summary), isNot(contains('Farmers market')));
      // A shared event stays for the calendar still showing.
      expect(shown.firstWhere((e) => e.summary == _dinner.summary).calendars, [
        _mia,
      ]);
      // The card's own pick stands whatever is hidden.
      final picked = calendarCardEvents(_week, pick: [_sam], hidden: {_sam});
      expect(picked.map((e) => e.summary), [
        'Team offsite',
        'Farmers market',
        'Dinner with the Parkers',
        "Brunch at Nana's",
      ]);
    });

    test('a week strip has a dot for each calendar of a day', () {
      expect(calendarsOn(_week, _at(12, 0)), [_sam, _leo, _mia]);
      expect(calendarsOn(_week, _at(17, 0)), isEmpty);
    });

    test('a card reads its settings', () {
      expect(calendarLayoutOf({}), 'agenda');
      expect(calendarLayoutOf({'layout': 'month'}), 'agenda');
      expect(calendarDaysOf({'days': 9}), 3);
      expect(calendarEventsOf({}), 6);
      expect(calendarEventsOf({'layout': 'up-next'}), 3);
      expect(calendarEventsOf({'layout': 'up-next', 'events': 5}), 5);
      expect(calendarEventsOf({'layout': 'compact', 'events': 5}), 1);
      expect(calendarPickOf({'calendars': <String>[]}), isNull);
      expect(calendarCardLink({}), 'ks://calendar');
      expect(calendarCardLink({'calendar_view': 'week'}), 'ks://calendar/week');
      expect(calendarCardLink({'calendar_view': 'year'}), 'ks://calendar');
    });
  });

  group('the card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeCalendar calendar;
    final ran = <Map<String, Object?>>[];

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
      dir = await Directory.systemTemp.createTemp('native-dashboards-calendar');
      final log = Logger();
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: _FakeSocket(log),
      );
      await manager.init();
      manager.runKioskAction = (action) async {
        ran.add(action);
        return CommandResult.ok();
      };
    });

    setUp(() {
      calendarCardClock = () => _now;
      calendar = _FakeCalendar()..events = _week;
      manager.calendar = calendar;
      ran.clear();
    });

    tearDown(() {
      calendarCardClock = DateTime.now;
      manager.calendar = null;
    });

    Future<void> pumpCard(
      WidgetTester tester,
      Map<String, Object?> config, {
      double width = 400,
      Brightness brightness = Brightness.light,
      String skin = 'default',
    }) async {
      // The view gives Compact its one row. The other layouts take the
      // height of what they list.
      final compact = config['layout'] == 'compact';
      final card = DashboardCard.fromJson({'type': 'calendar', ...config}, 'c');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Builder(
            builder: (context) => Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                height: compact ? 56 : null,
                child: DashboardCardView(
                  card: card,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: skin),
                    DashboardMetrics.of(ScreenClass.regular),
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

    testWidgets('a card of set rows is that tall on a page and on a tab', (
      tester,
    ) async {
      final m = DashboardMetrics.of(ScreenClass.regular);
      // One day with two events, far less than seven rows of them.
      for (final holder in ['swipe', 'tabs']) {
        final card = DashboardCard.fromJson({
          'type': holder,
          'cards': [
            {
              'type': 'calendar',
              'tab_name': 'Calendar',
              'days': 1,
              'grid_options': {'rows': 7},
            },
          ],
        }, 'h');
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (context) => Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 400,
                  height: 700,
                  child: DashboardCardView(
                    card: card,
                    scope: CardScope(manager, DashboardTheme.of(context), m),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        final shown = tester.getRect(find.byType(CalendarCard));
        expect(shown.height, 7 * m.rowHeight + 6 * m.cardGap, reason: holder);
        expect(shown.width, 400, reason: holder);
        expect(tester.takeException(), isNull, reason: holder);
      }
    });

    testWidgets("its title is written as every card's", (tester) async {
      for (final skin in const [
        'default',
        'glass',
        'notebook',
        'wood',
        'linen',
      ]) {
        for (final brightness in Brightness.values) {
          await pumpCard(
            tester,
            {'title': 'Family'},
            brightness: brightness,
            skin: skin,
          );
          expect(
            tester.widget<Text>(find.text('Family')).style,
            tester
                .widget<DashboardCardView>(find.byType(DashboardCardView))
                .scope
                .titleText,
            reason: '$skin ${brightness.name}',
          );
        }
      }
    });

    testWidgets('an agenda lists the days with their dates', (tester) async {
      await pumpCard(tester, {});
      // Today and the two days after it, the market over.
      for (final text in ['SAT', '12', 'SUN', '13', 'MON', '14']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Farmers market'), findsNothing);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top("Leo's soccer game"), lessThan(top('Recycling')));
      expect(top('Recycling'), lessThan(top("Brunch at Nana's")));
      expect(top("Brunch at Nana's"), lessThan(top('Piano lesson')));
      // The one that is on says so, with its time and where it is.
      expect(
        find.text(
          'Now · 2:30 PM to 4:00 PM · Lincoln Field',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.text('6:30 PM to 8:30 PM · Osteria Lupo', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('All day', findRichText: true), findsOneWidget);
      // On two calendars and listed once.
      expect(find.text('Dinner with the Parkers'), findsOneWidget);
      expect(find.textContaining('more'), findsNothing);
      // It asks for the days it draws.
      expect(calendar.watched.values.single, (_at(12, 0), _at(15, 0)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an agenda follows Days to show, Events to show and Location', (
      tester,
    ) async {
      await pumpCard(tester, {
        'title': 'Family',
        'days': 5,
        'events': 3,
        'show_location': false,
      });
      expect(find.text('Family'), findsOneWidget);
      expect(find.text('Recycling'), findsOneWidget);
      expect(find.text("Brunch at Nana's"), findsNothing);
      // Brunch, Dentist, Piano lesson and the offsite.
      expect(find.text('+4 more'), findsOneWidget);
      expect(
        find.text('Now · 2:30 PM to 4:00 PM', findRichText: true),
        findsOneWidget,
      );
      expect(calendar.watched.values.single, (_at(12, 0), _at(17, 0)));
    });

    testWidgets('a card follows the calendar as it changes', (tester) async {
      await pumpCard(tester, {});
      calendar
        ..events = [_brunch]
        ..changed();
      await tester.pump();
      // Nothing left today, which stays with its date.
      expect(find.text('Nothing else today'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text("Brunch at Nana's"), findsOneWidget);
      calendar
        ..events = const []
        ..changed();
      await tester.pump();
      expect(find.text('Nothing planned'), findsOneWidget);
      // With no calendar set it says where to add one.
      calendar
        ..calendars = const []
        ..changed();
      await tester.pump();
      expect(find.text('No calendars yet'), findsOneWidget);
      expect(find.textContaining('Settings > Calendar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the hidden calendars and the card\'s own pick', (
      tester,
    ) async {
      calendar.hidden = {_leo};
      await pumpCard(tester, {});
      expect(find.text("Leo's soccer game"), findsNothing);
      expect(find.text('Dentist'), findsOneWidget);
      await pumpCard(tester, {
        'calendars': [_leo],
      });
      expect(find.text("Leo's soccer game"), findsOneWidget);
      expect(find.text('Piano lesson'), findsOneWidget);
      expect(find.text('Dentist'), findsNothing);
    });

    testWidgets('times follow the calendar\'s 24-hour clock', (tester) async {
      calendar.clock24h = true;
      await pumpCard(tester, {});
      expect(
        find.text('18:30 to 20:30 · Osteria Lupo', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('Up next has the event that is on, then the ones after it', (
      tester,
    ) async {
      await pumpCard(tester, {'layout': 'up-next'});
      expect(find.text('NOW'), findsOneWidget);
      expect(find.text('50 min left'), findsOneWidget);
      expect(find.text("Leo's soccer game"), findsOneWidget);
      expect(find.text('2:30 PM to 4:00 PM · Lincoln Field'), findsOneWidget);
      // Its calendar's initial, with no person's picture.
      expect(find.text('L'), findsOneWidget);
      // Two more, one line each.
      expect(find.text('Dinner with the Parkers'), findsOneWidget);
      expect(find.text('6:30 PM'), findsOneWidget);
      expect(find.text('Recycling'), findsOneWidget);
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text("Brunch at Nana's"), findsNothing);
      // It looks a week ahead.
      expect(calendar.watched.values.single, (_at(12, 0), _at(19, 0)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Up next counts down to the next event', (tester) async {
      calendar.events = [_market, _dinner, _brunch, _dentist];
      await pumpCard(tester, {'layout': 'up-next', 'events': 4});
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('in 3 h 20 min'), findsOneWidget);
      // Both of its calendars.
      expect(find.text('S'), findsOneWidget);
      expect(find.text('M'), findsOneWidget);
      expect(find.text('Sun 11:00 AM'), findsOneWidget);
      expect(find.text('Mon 8:15 AM'), findsOneWidget);
      // Nothing left today: the next day is named.
      calendar
        ..events = [_market, _recycling, _brunch]
        ..changed();
      await tester.pump();
      expect(find.text('TOMORROW'), findsOneWidget);
      expect(find.text('Recycling'), findsOneWidget);
      expect(find.text('All day'), findsOneWidget);
      // One event to show is the large one alone.
      await pumpCard(tester, {'layout': 'up-next', 'events': 1});
      expect(find.text('Recycling'), findsOneWidget);
      expect(find.text("Brunch at Nana's"), findsNothing);
      calendar
        ..events = const []
        ..changed();
      await tester.pump();
      expect(find.text('Nothing planned'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a week strip has seven days over what is left of today', (
      tester,
    ) async {
      await pumpCard(tester, {'layout': 'week', 'events': 1});
      for (var day = 12; day <= 18; day++) {
        expect(find.text('$day'), findsOneWidget, reason: '$day');
      }
      expect(find.text('19'), findsNothing);
      expect(find.text("Leo's soccer game"), findsOneWidget);
      expect(find.text('Dinner with the Parkers'), findsNothing);
      expect(find.text('+1 more'), findsOneWidget);
      // Tomorrow's are dots, not rows.
      expect(find.text('Recycling'), findsNothing);
      calendar
        ..events = [_brunch]
        ..changed();
      await tester.pump();
      expect(find.text('Nothing else today'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Compact is one row with the next event', (tester) async {
      await pumpCard(tester, {'layout': 'compact'});
      expect(find.text("Leo's soccer game"), findsOneWidget);
      expect(
        find.text('Now · 2:30 PM to 4:00 PM', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('50 min left'), findsOneWidget);
      // At half a section the time left takes the place of the times.
      await pumpCard(tester, {'layout': 'compact'}, width: 196);
      expect(find.text("Leo's soccer game"), findsOneWidget);
      expect(find.text('50 min left'), findsNothing);
      expect(
        find.text('Now · 50 min left', findRichText: true),
        findsOneWidget,
      );
      calendar
        ..events = [_market, _brunch]
        ..changed();
      await tester.pump();
      // The day it is on, on its disc and in words.
      expect(find.text('13'), findsOneWidget);
      expect(find.text('Tomorrow 11:00 AM'), findsOneWidget);
      calendar
        ..events = const []
        ..changed();
      await tester.pump();
      expect(find.text('Nothing planned'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card draws in every layout on a dark card', (tester) async {
      for (final layout in calendarCardLayouts) {
        await pumpCard(tester, {'layout': layout}, brightness: Brightness.dark);
        expect(find.text("Leo's soccer game"), findsOneWidget, reason: layout);
        expect(tester.takeException(), isNull, reason: layout);
      }
    });

    testWidgets('a tap opens the Calendar view', (tester) async {
      await pumpCard(tester, {});
      await tester.tap(find.text('Recycling'));
      await tester.pump();
      expect(ran, [
        {'type': 'calendar'},
      ]);
      // On the view the card names.
      ran.clear();
      await pumpCard(tester, {'layout': 'compact', 'calendar_view': 'week'});
      await tester.tap(find.byType(CalendarCard));
      await tester.pump();
      expect(ran, [
        {'type': 'calendar', 'view': 'week'},
      ]);
      // A tap action of its own stands in for it.
      ran.clear();
      await pumpCard(tester, {
        'tap_action': {'action': 'none'},
      });
      await tester.tap(find.text('Recycling'));
      await tester.pump();
      expect(ran, isEmpty);
    });

    testWidgets('a card offstage lets the events go', (tester) async {
      Widget tree(bool shown) => MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => TickerMode(
            enabled: shown,
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 400,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({'type': 'calendar'}, 'c'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(tree(true));
      await tester.pump();
      expect(calendar.watched, hasLength(1));
      await tester.pumpWidget(tree(false));
      await tester.pump();
      expect(calendar.watched, isEmpty);
      await tester.pumpWidget(tree(true));
      await tester.pump();
      expect(calendar.watched, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      expect(calendar.watched, isEmpty);
    });

    test('a card is a section wide and as tall as what it lists', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      final agenda = DashboardCard.fromJson({'type': 'calendar'}, 'c');
      expect(agenda.grid.columns, 12);
      expect(DashboardCard.fitsContent('calendar'), isTrue);
      expect(calendarCardHeight(agenda, 400, m), greaterThan(m.rowHeight));
      final compact = DashboardCard.fromJson({
        'type': 'calendar',
        'layout': 'compact',
      }, 'c');
      expect(compact.grid, (columns: 12, rows: 1));
      expect(calendarCardHeight(compact, 400, m), m.rowHeight);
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
        {'type': 'calendar', ...card},
        h24: false,
        manager: manager,
      ).expand((g) => g.rows).toList();
      SettingRow row(Map<String, Object?> card, String id) =>
          rows(card).firstWhere((r) => r.id == id);
      bool has(Map<String, Object?> card, String id) =>
          rows(card).any((r) => r.id == id);

      // An agenda of 3 days and 6 events of every calendar, until set.
      final layout = row({}, 'layout');
      expect(layout.value, 'agenda');
      expect(layout.options, [
        ('agenda', 'Agenda'),
        ('up-next', 'Up next'),
        ('week', 'Week strip'),
        ('compact', 'Compact'),
      ]);
      expect(layout.apply!('week')['layout'], 'week');
      expect(layout.apply!('agenda').containsKey('layout'), isFalse);
      expect(row({}, 'days').value, 3);
      expect(row({}, 'days').apply!(5)['days'], 5);
      expect(row({}, 'days').apply!(3).containsKey('days'), isFalse);
      expect(row({}, 'events').value, 6);
      expect(row({'layout': 'up-next'}, 'events').value, 3);
      expect(
        row({'layout': 'up-next'}, 'events').apply!(3).containsKey('events'),
        isFalse,
      );
      expect(row({'layout': 'up-next'}, 'events').apply!(6)['events'], 6);
      // A count kept for one layout is not carried to another.
      expect(
        row({'events': 9}, 'layout').apply!('week').containsKey('events'),
        isFalse,
      );
      // Days to show is the Agenda's, and Compact is one event with no
      // title.
      expect(has({'layout': 'week'}, 'days'), isFalse);
      expect(has({'layout': 'compact'}, 'events'), isFalse);
      expect(has({'layout': 'compact'}, 'show_location'), isFalse);
      expect(has({'layout': 'compact'}, 'title'), isFalse);
      expect(has({}, 'title'), isTrue);
      expect(has({}, 'entity'), isFalse);
      final location = row({}, 'show_location');
      expect(location.value, isTrue);
      expect(location.apply!(false)['show_location'], isFalse);
      expect(
        row({
          'show_location': false,
        }, 'show_location').apply!(true).containsKey('show_location'),
        isFalse,
      );

      // The calendars of Settings > Calendar, all of them until some are
      // taken out.
      final calendars = row({}, 'calendars');
      expect(calendars.options.map((o) => o.$2), ['Leo', 'Sam', 'Mia', 'Home']);
      expect(calendars.value, [_leo, _sam, _mia, _home]);
      expect(calendars.apply!([_mia, _leo])['calendars'], [_leo, _mia]);
      expect(
        row(
          {
            'calendars': [_leo],
          },
          'calendars',
        ).apply!([_leo, _sam, _mia, _home]).containsKey('calendars'),
        isFalse,
      );
      expect(calendars.apply!(<String>[]).containsKey('calendars'), isFalse);

      // A tap opens the calendar, on the view picked.
      final tap = row({}, 'tap_action');
      expect(tap.value, 'default');
      expect(tap.options.first.$2, contains('Open the calendar'));
      final view = row({}, 'calendar_view');
      expect(view.value, 'default');
      expect(view.options.map((o) => o.$1), [
        'default',
        'day',
        'week',
        'month',
        'schedule',
      ]);
      expect(view.apply!('month')['calendar_view'], 'month');
      expect(
        row({
          'calendar_view': 'month',
        }, 'calendar_view').apply!('default').containsKey('calendar_view'),
        isFalse,
      );
      // Another tap action has no view to pick.
      expect(
        has({
          'tap_action': {'action': 'none'},
        }, 'calendar_view'),
        isFalse,
      );
    });
  });
}
