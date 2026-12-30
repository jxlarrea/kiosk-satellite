import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_manager.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/calendar_editor.dart';
import 'package:kiosk_satellite/ui/calendar_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _calendars =
    '[{"entity":"calendar.family","name":"Family","color":"72,130,132"},'
    '{"entity":"calendar.sam","name":"Sam","color":"192,97,58"},'
    '{"entity":"calendar.maya","name":"Maya","color":"138,90,156"},'
    '{"entity":"calendar.leo","name":"Leo","color":"168,122,31"}]';

const _wall = Size(1920, 1080);
const _tablet = Size(1280, 800);

/// This week's Monday.
final _monday = weekStart(DateTime.now(), 1);

CalendarEvent _e(
  String title,
  int day,
  double from,
  double to,
  List<String> who, {
  bool allDay = false,
}) {
  DateTime at(double h) => DateTime(
    _monday.year,
    _monday.month,
    _monday.day + day,
    h.floor(),
    ((h % 1) * 60).round(),
  );
  return CalendarEvent(
    summary: title,
    start: at(from),
    end: at(to),
    allDay: allDay,
    calendars: [for (final w in who) 'calendar.$w'],
  );
}

List<CalendarEvent> _week() => [
  for (var d = 0; d < 5; d++) _e('School', d, 8.34, 12, ['maya', 'leo']),
  _e('Recycling pickup', 2, 0, 24, ['family'], allDay: true),
  _e('Field trip', 4, 0, 24, ['leo'], allDay: true),
  _e('Gymnastics', 0, 17, 18.5, ['maya']),
  _e('Parent evening', 0, 19.5, 20.5, ['family']),
  _e('Run club', 1, 6.5, 7.5, ['sam']),
  _e('Swimming', 1, 16, 17.5, ['maya']),
  _e('Soccer', 1, 16.5, 18, ['leo']),
  _e('Dentist', 2, 9, 10, ['sam']),
  _e('Piano lesson', 2, 15.5, 16.25, ['family', 'maya']),
  _e('Book club', 2, 19, 20.5, ['family']),
  _e('Art club', 3, 13.5, 15, ['maya']),
  _e('Night shift', 3, 22, 26, ['sam']),
  _e('Dinner with the Millers', 4, 18.5, 21, ['family']),
  _e('Groceries', 5, 9, 10.5, ['family']),
  _e('Ski day', 6, 10, 16, ['family', 'sam', 'maya', 'leo']),
]..sort(compareEvents);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> container({bool edit = false}) async {
    SharedPreferences.setMockInitialValues({
      // No Home Assistant: the test feeds the events itself.
      'ks.ha.url': '',
      'ks.ha.token': '',
      'ks.calendar.calendars': _calendars,
      'ks.calendar.week_start': 'monday',
      'ks.calendar.clock_24h': true,
      'ks.calendar.allow_edit': edit,
    });
    final c = AppContainer();
    await c.settings.init();
    await c.calendar.init();
    return c;
  }

  void feed(AppContainer c, [List<CalendarEvent>? events]) =>
      c.calendar.snapshot.value = CalendarSnapshot(
        events: events ?? _week(),
        link: CalendarLink.live,
      );

  Future<void> show(
    WidgetTester tester,
    AppContainer c,
    Size size, {
    DateTime? date,
    List<CalendarEvent>? events,
    Brightness? brightness,
    GlobalKey? boundary,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    c.calendar.opening = (view: 'week', date: date);
    c.calendar.visible.value = true;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: brightness == null ? null : buildTheme(brightness),
          home: Scaffold(
            body: Stack(children: [CalendarOverlay(container: c)]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    feed(c, events);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> letGo(WidgetTester tester, AppContainer c) async {
    c.calendar.visible.value = false;
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));
  }

  final hide = find.byTooltip('Hide the side panel');
  final open = find.byTooltip('Show the side panel');

  /// The tile a title in the grid sits on.
  Rect tile(WidgetTester tester, String title, [int at = 0]) => tester.getRect(
    find
        .ancestor(of: find.text(title).at(at), matching: find.byType(InkWell))
        .first,
  );

  testWidgets('events stand at their hours in their day', (tester) async {
    final c = await container();
    await show(
      tester,
      c,
      _wall,
      date: addDays(_monday, 7),
      events: [
        _e('Swimming', 7, 16, 17.5, ['maya']),
        _e('Soccer', 7, 16.5, 18, ['leo']),
        _e('Art club', 8, 16, 17, ['maya']),
        _e('Night shift', 9, 22, 26, ['sam']),
        _e('Library day', 9, 0, 24, ['maya'], allDay: true),
      ],
    );
    final swimming = tile(tester, 'Swimming');
    final soccer = tile(tester, 'Soccer');
    final art = tile(tester, 'Art club');
    // 50 an hour, less the hair between events.
    expect(swimming.height, closeTo(75, 4));
    expect(soccer.top - swimming.top, closeTo(25, .1));
    expect(art.top, closeTo(swimming.top, .1));
    // Side by side, both within Monday.
    expect(soccer.left, greaterThanOrEqualTo(swimming.right));
    expect(art.left, greaterThan(soccer.right));
    expect(swimming.width, closeTo(soccer.width, .1));
    // Past midnight it shows on both days, cut there, and not as all day.
    expect(find.text('Night shift'), findsNWidgets(2));
    final late = tile(tester, 'Night shift');
    final early = tile(tester, 'Night shift', 1);
    expect(late.height, closeTo(100, 4));
    expect(early.height, closeTo(100, 4));
    expect(early.left, greaterThan(late.right));
    expect(late.top - early.top, closeTo(22 * 50, .1));
    expect(find.text('Library day'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  testWidgets('another week opens at 7, or before its first event, also '
      'when that loads late', (tester) async {
    final c = await container();
    await show(
      tester,
      c,
      _tablet,
      date: addDays(_monday, 7),
      events: [
        _e('Art club', 8, 16, 17, ['maya']),
        // Carried over midnight: no reason to open at midnight.
        _e('Night shift', 9, 22, 26, ['sam']),
      ],
    );
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.text('Art club'),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position().pixels, 337.5);
    final early = [
      _e('Art club', 8, 16, 17, ['maya']),
      _e('Run club', 8, 5.5, 6.5, ['sam']),
    ];
    feed(c, early);
    await tester.pump();
    await tester.pump();
    expect(position().pixels, 262.5);
    // Not under someone's finger.
    await tester.dragFrom(const Offset(900, 600), const Offset(0, -100));
    await tester.pump();
    final at = position().pixels;
    expect(at, greaterThan(262.5));
    feed(c);
    feed(c, [
      _e('Art club', 8, 16, 17, ['maya']),
    ]);
    await tester.pump();
    await tester.pump();
    expect(position().pixels, at);
    await letGo(tester, c);
  });

  testWidgets('the panel stays on today and its month goes to a week', (
    tester,
  ) async {
    final c = await container();
    await show(tester, c, _wall);
    final today = DateFormat.EEEE().add_d().format(DateTime.now());
    expect(find.text(today), findsOneWidget);
    await tester.tap(find.byTooltip('Next').first);
    await tester.pump(const Duration(milliseconds: 50));
    feed(c);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(today), findsOneWidget);
    expect(
      find.text('Week ${weekNumber(addDays(_monday, 7))}'),
      findsOneWidget,
    );
    // A day in the small month brings up its week.
    final there = DateTime(_monday.year, _monday.month + 3, 15);
    for (var i = 0; i < 6; i++) {
      final day = find.bySemanticsLabel(DateFormat.yMMMMd().format(there));
      if (day.evaluate().isNotEmpty) {
        await tester.tap(day);
        break;
      }
      await tester.tap(find.byTooltip('Next').last);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('Week ${weekNumber(weekStart(there, 1))}'),
      findsOneWidget,
    );
    expect(find.text(today), findsOneWidget);
    await letGo(tester, c);
  });

  testWidgets('its switches hide calendars and a long press keeps one', (
    tester,
  ) async {
    final c = await container();
    await show(
      tester,
      c,
      _wall,
      date: addDays(_monday, 7),
      events: [
        _e('Swimming', 7, 16, 17.5, ['maya']),
        _e('Groceries', 7, 9, 10.5, ['family']),
        _e('Soccer', 8, 16.5, 18, ['leo']),
      ],
    );
    // One place for them: the chips are gone while the panel shows.
    expect(find.byType(CalendarChip), findsNothing);
    await tester.tap(find.text('Maya'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.calendar.hidden.value, {'calendar.maya'});
    expect(find.text('Swimming'), findsNothing);
    expect(find.text('Groceries'), findsOneWidget);
    await tester.longPress(find.text('Leo'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.calendar.hidden.value, {
      'calendar.family',
      'calendar.sam',
      'calendar.maya',
    });
    expect(find.text('Soccer'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);
    await tester.tap(find.text('Show all'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.calendar.hidden.value, isEmpty);
    expect(find.text('Groceries'), findsOneWidget);
    await letGo(tester, c);
  });

  testWidgets('put away, the panel stays away and the chips are back', (
    tester,
  ) async {
    final c = await container(edit: true);
    await show(tester, c, _tablet);
    expect(find.text('New event'), findsOneWidget);
    await tester.tap(hide);
    await tester.pump(const Duration(milliseconds: 50));
    expect(hide, findsNothing);
    expect(find.byType(CalendarChip), findsNWidgets(4));
    expect(find.text('New event'), findsOneWidget);
    expect(c.settings.get(defs.calendarWeekPanelOpen), isFalse);
    expect(defs.calendarWeekPanelOpen.perDevice, isTrue);
    // Closed and opened again.
    c.calendar.visible.value = false;
    await tester.pump(const Duration(milliseconds: 50));
    c.calendar.opening = (view: 'week', date: null);
    c.calendar.visible.value = true;
    await tester.pump(const Duration(milliseconds: 50));
    expect(hide, findsNothing);
    await tester.tap(open);
    await tester.pump(const Duration(milliseconds: 50));
    expect(hide, findsOneWidget);
    expect(find.byType(CalendarChip), findsNothing);
    await letGo(tester, c);
  });

  testWidgets('a tap on an empty hour starts an event there', (tester) async {
    final c = await container(edit: true);
    await show(tester, c, _wall, date: addDays(_monday, 7), events: const []);
    // Nothing on it: the week says so and still takes a new event.
    expect(find.text('Nothing planned this week'), findsOneWidget);
    final note = find.ancestor(
      of: find.text('Nothing planned this week'),
      matching: find.byType(Container),
    );
    expect(tester.getSize(note.first).width, lessThan(400));
    final label = tester.getRect(find.text('10:00'));
    await tester.tapAt(Offset(1000, label.center.dy + 20));
    await tester.pump();
    final slot = find.byType(CalendarSlot);
    expect(slot, findsOneWidget);
    expect(tester.getRect(slot).top, closeTo(label.top + 9, 1));
    await tester.tap(slot);
    await tester.pumpAndSettle();
    expect(find.text('10:00'), findsWidgets);
    expect(find.text('11:00'), findsWidgets);
    expect(find.byType(Dialog), findsOneWidget);
    c.calendar.visible.value = false;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('no room for the hours keeps the stacked week', (tester) async {
    for (final size in const [
      Size(800, 1280),
      Size(960, 480),
      Size(390, 844),
    ]) {
      final c = await container();
      await show(tester, c, size);
      expect(find.text('15:00'), findsNothing, reason: '$size');
      expect(hide, findsNothing);
      expect(open, findsNothing);
      expect(tester.takeException(), isNull, reason: '$size');
      await letGo(tester, c);
    }
    // A 1280 tablet at a larger UI scale still has the panel.
    final scaled = await container();
    await show(tester, scaled, const Size(1200, 750));
    expect(hide, findsOneWidget);
    expect(tester.takeException(), isNull);
    await letGo(tester, scaled);
    // The hours alone, with no button for a panel that does not fit.
    final c = await container();
    await show(tester, c, const Size(1024, 768));
    expect(find.text('15:00'), findsWidgets);
    expect(hide, findsNothing);
    expect(open, findsNothing);
    expect(find.byType(CalendarChip), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  // Set KS_CALENDAR_WEEK_REVIEW_DIR to keep a picture of the week at each
  // size, in both themes.
  final review = Platform.environment['KS_CALENDAR_WEEK_REVIEW_DIR'];
  testWidgets('review pictures', skip: review == null, (tester) async {
    await tester.runAsync(() async {
      await (FontLoader(
        'Rubik',
      )..addFont(rootBundle.load('assets/fonts/Rubik.ttf'))).load();
      final icons = File(
        '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/flutter'}'
        '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
      if (icons.existsSync()) {
        final bytes = icons.readAsBytesSync();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
      }
    });
    Future<void> shoot(GlobalKey key, String name) => tester.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$review/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    for (final (label, size) in [
      ('wall', _wall),
      ('tablet', _tablet),
      ('scaled', const Size(1200, 750)),
      ('small', const Size(1024, 768)),
    ]) {
      for (final brightness in Brightness.values) {
        final c = await container(edit: true);
        c.calendar.forecast.value = {
          for (var i = 0; i < 5; i++)
            addDays(dateOnly(DateTime.now()), i): DayForecast(
              condition: const ['cloudy', 'rainy', 'rainy', 'sunny', 'fog'][i],
              high: 5.0 + i,
              low: 1.0 * i - 1,
            ),
        };
        final key = GlobalKey();
        await show(tester, c, size, brightness: brightness, boundary: key);
        await tester.pump(const Duration(milliseconds: 600));
        await shoot(key, '$label-${brightness.name}');
        if (hide.evaluate().isNotEmpty) {
          await tester.longPress(find.text('Maya'));
          await tester.pump(const Duration(milliseconds: 600));
          await shoot(key, '$label-${brightness.name}-one');
          await tester.tap(find.text('Show all'));
          await tester.tap(hide);
          await tester.pump(const Duration(milliseconds: 600));
          await shoot(key, '$label-${brightness.name}-away');
        }
        await letGo(tester, c);
      }
    }
  });
}
