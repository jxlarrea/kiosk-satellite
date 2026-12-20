import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_manager.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/ui/calendar_overlay.dart';
import 'package:kiosk_satellite/ui/calendar_settings.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/todo_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _calendars =
    '[{"entity":"calendar.leo","name":"Leo","color":"168,122,31"},'
    '{"entity":"calendar.sam","name":"Sam","color":"192,97,58"},'
    '{"entity":"calendar.maya","name":"Maya","color":"138,90,156"}]';

const _lists = [
  TodoDirectoryEntry(
    entity: 'todo.groceries',
    name: 'Groceries',
    open: 4,
    features: 127,
  ),
  TodoDirectoryEntry(
    entity: 'todo.chores',
    name: 'Chores',
    open: 6,
    features: 127,
  ),
  TodoDirectoryEntry(
    entity: 'todo.leo_s_tasks',
    name: 'Leo\'s tasks',
    open: 3,
    features: 127,
  ),
];

const _saved =
    '[{"entity":"todo.groceries","icon":"mdi:cart-outline","color":"72,130,132"},'
    '{"entity":"todo.chores","icon":"mdi:broom","color":"86,129,79"},'
    '{"entity":"todo.leo_s_tasks","name":"Leo","person":"person.leo","color":"168,122,31"}]';

Map<String, List<TodoItem>> _items() {
  final now = DateTime.now();
  TodoItem i(String name, {int? due, bool done = false, String note = ''}) =>
      TodoItem(
        uid: name,
        summary: name,
        description: note,
        due: due == null ? null : DateTime(now.year, now.month, now.day + due),
        done: done,
      );
  return {
    'todo.groceries': [
      i('Milk', note: 'One gallon, 2%'),
      for (final n in ['Eggs', 'Sourdough bread', 'Bananas']) i(n),
      i('Butter', done: true),
    ],
    'todo.chores': [
      i('Take out the recycling', due: -1),
      i('Water the plants', due: 0, note: 'The ferns too'),
      i('Feed Biscuit', due: 0),
      i('Vacuum the living room', due: 1),
      i('Change the furnace filter', due: 4),
      i('Wash the car'),
      i('Unload the dishwasher', done: true),
    ],
    'todo.leo_s_tasks': [
      i('Piano practice', due: 0),
      i('Math worksheet', due: 1),
      i('Tidy your room', due: 4),
    ],
  };
}

List<CalendarEvent> _week() {
  final today = dateOnly(DateTime.now());
  DateTime at(int day, int h, [int m = 0]) =>
      DateTime(today.year, today.month, today.day + day, h, m);
  CalendarEvent e(
    String title,
    DateTime start,
    DateTime end,
    List<String> calendars, {
    bool allDay = false,
  }) => CalendarEvent(
    summary: title,
    start: start,
    end: end,
    allDay: allDay,
    calendars: calendars,
  );
  return [
    e('Recycling pickup', at(0, 0), at(1, 0), ['calendar.sam'], allDay: true),
    e('Team standup', at(0, 9), at(0, 9, 30), ['calendar.sam']),
    e('Dentist', at(0, 11, 30), at(0, 12, 15), ['calendar.maya']),
    e('Choir', at(0, 15, 30), at(0, 16, 30), ['calendar.maya']),
    e('Soccer practice', at(0, 16), at(0, 17, 30), [
      'calendar.leo',
      'calendar.sam',
    ]),
    e('Taco night', at(0, 18, 30), at(0, 19, 30), ['calendar.leo']),
    e('Gym', at(1, 6, 30), at(1, 7, 30), ['calendar.sam']),
    e('Piano lesson', at(1, 15, 30), at(1, 16, 15), ['calendar.maya']),
    e('Book club', at(1, 19), at(1, 20, 30), ['calendar.sam']),
    e('Art club', at(2, 15, 15), at(2, 16, 30), ['calendar.maya']),
    e('Movie night', at(3, 19), at(3, 21), ['calendar.leo']),
  ]..sort(compareEvents);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> container({
    bool on = true,
    String pick = '[]',
    bool edit = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      // No Home Assistant: the test feeds the events and the lists itself.
      'ks.ha.url': '',
      'ks.ha.token': '',
      'ks.calendar.calendars': _calendars,
      'ks.calendar.show_todo': on,
      'ks.calendar.todo_lists': pick,
      'ks.todo.lists': _saved,
      'ks.todo.allow_edit': edit,
    });
    final c = AppContainer();
    await c.settings.init();
    await c.calendar.init();
    await c.todo.init();
    return c;
  }

  void feedCalendar(AppContainer c) => c.calendar.snapshot.value =
      CalendarSnapshot(events: _week(), link: CalendarLink.live);

  Future<void> show(
    WidgetTester tester,
    AppContainer c, {
    String view = 'week',
    Brightness brightness = Brightness.light,
    Key? boundary,
  }) async {
    c.calendar.opening = (view: view, date: null);
    c.calendar.visible.value = true;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        home: RepaintBoundary(
          key: boundary,
          child: Scaffold(
            body: Stack(children: [CalendarOverlay(container: c)]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    feedCalendar(c);
    c.todo.feed(lists: _lists, items: _items());
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> toView(WidgetTester tester, AppContainer c, String view) async {
    c.calendar.opening = (view: view, date: null);
    c.calendar.reopened.value++;
    await tester.pump(const Duration(milliseconds: 100));
    feedCalendar(c);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> letGo(WidgetTester tester, AppContainer c) async {
    c.calendar.visible.value = false;
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    // The sockets close a minute after the last screen lets go.
    await tester.pump(const Duration(seconds: 61));
  }

  void size(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('a wide calendar has the lists beside it in every view', (
    tester,
  ) async {
    final c = await container();
    size(tester, const Size(1280, 800));
    await show(tester, c);
    for (final view in ['day', 'week', 'month', 'schedule']) {
      await toView(tester, c, view);
      expect(tester.takeException(), isNull, reason: view);
      // The calendar and Today's items stand side by side.
      expect(find.text('Recycling pickup'), findsWidgets, reason: view);
      expect(find.text('Take out the recycling'), findsOneWidget);
      expect(find.text('Piano practice'), findsOneWidget);
      expect(find.text('Wash the car'), findsNothing);
      final panel = tester.getRect(find.byType(TodoScreen));
      expect(panel.width, 328);
      expect(panel.right, 1280 - 28);
      expect(panel.bottom, 800 - 24);
    }
    // The lists have no close button of their own: the To-do button in
    // the header, beside the view switcher, puts them away and back. It
    // reads as picked while they are open and counts what is due while
    // they are not.
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    final button = find.byTooltip('To-do');
    expect(button, findsOneWidget);
    IconButton toggle() => tester.widget<IconButton>(
      find.ancestor(of: button, matching: find.byType(IconButton)),
    );
    Finder count() =>
        find.descendant(of: find.byType(Badge), matching: find.text('4'));
    expect(toggle().isSelected, isTrue);
    expect(count(), findsNothing);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TodoScreen), findsNothing);
    expect(toggle().isSelected, isFalse);
    expect(count(), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The kiosk keeps it: opened again, the calendar still has its width.
    expect(c.settings.get(defs.calendarTodoOpen), isFalse);
    expect(defs.calendarTodoOpen.perDevice, isTrue);
    await toView(tester, c, 'week');
    expect(find.byType(TodoScreen), findsNothing);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TodoScreen), findsOneWidget);
    expect(c.settings.get(defs.calendarTodoOpen), isTrue);

    // A chip shows its list, with what is open and overdue on it.
    // The chips scroll: Chores waits past the panel's edge.
    await tester.ensureVisible(find.text('Chores').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Chores').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Wash the car'), findsOneWidget);
    expect(find.textContaining('6 open'), findsOneWidget);
    expect(find.textContaining('1 overdue'), findsOneWidget);
    // The lists in the calendar do not change the To-do view's own.
    expect(c.settings.get(defs.todoLastList), '');
    expect(tester.takeException(), isNull);

    // The arrow opens the To-do view on that list.
    await tester.tap(find.byTooltip('Open To-do'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.todo.visible.value, isTrue);
    expect(c.todo.opening, 'todo.chores');
    c.todo.visible.value = false;

    // Off takes them away and the calendar has its width back.
    await c.settings.set(defs.calendarShowTodo, false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TodoScreen), findsNothing);
    expect(find.text('Wash the car'), findsNothing);
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  testWidgets('the lists keep to the ones picked', (tester) async {
    final c = await container(pick: '["todo.groceries","todo.leo_s_tasks"]');
    size(tester, const Size(1280, 800));
    await show(tester, c);
    // Today has what is due on those lists only.
    expect(find.text('Piano practice'), findsOneWidget);
    expect(find.text('Take out the recycling'), findsNothing);
    expect(find.text('Chores'), findsNothing);
    // Its chip, and the list a new item for today goes on.
    expect(find.text('Groceries'), findsWidgets);
    // A pick with none of the lists left is every list again.
    await c.settings.set(defs.calendarTodoLists, '["todo.gone"]');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  testWidgets('Focus on who is at the kiosk moves the lists to theirs without '
      'overwriting the calendar action card', (tester) async {
    for (final (pick, moves) in [
      ('[]', true),
      // Their list is left out of the calendar's pick: nothing moves.
      ('["todo.groceries","todo.chores"]', false),
    ]) {
      final c = await container(pick: pick);
      for (final key in [
        defs.groundControlEnabled,
        defs.cameraEnabled,
        defs.visionMatchEnabled,
      ]) {
        await c.settings.set(key, true);
      }
      size(tester, const Size(1280, 800));
      final calFocused = <FaceCalendarFocused>[];
      final todoFocused = <FaceTodoFocused>[];
      final heardCal = c.bus.on<FaceCalendarFocused>().listen(calFocused.add);
      final heardTodo = c.bus.on<FaceTodoFocused>().listen(todoFocused.add);
      addTearDown(() async {
        await heardCal.cancel();
        await heardTodo.cancel();
      });
      await show(tester, c);
      expect(find.text('Tidy your room'), findsNothing);
      c.bus.publish(const FaceInViewChanged(id: 'l1', name: 'Leo'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Tidy your room'),
        moves ? findsOneWidget : findsNothing,
        reason: pick,
      );
      expect([for (final e in calFocused) e.name], ['Leo']);
      expect(todoFocused, isEmpty);
      expect(tester.takeException(), isNull);
      await letGo(tester, c);
    }
  });

  testWidgets('off, which it is at first, the calendar is as it was', (
    tester,
  ) async {
    expect(defs.calendarShowTodo.defaultValue, isFalse);
    for (final dimensions in [const Size(1280, 800), const Size(390, 844)]) {
      final c = await container(on: false);
      size(tester, dimensions);
      await show(tester, c);
      expect(find.byType(TodoScreen), findsNothing);
      expect(find.byTooltip('To-do'), findsNothing);
      expect(find.text('To-do'), findsNothing);
      expect(tester.takeException(), isNull);
      await letGo(tester, c);
    }
  });

  for (final (name, dimensions) in [
    ('an Echo Show 5', const Size(960, 480)),
    ('an Echo Show 5 at 1.22x', const Size(788, 394)),
    ('a tablet in portrait', const Size(753, 1205)),
    // Wide enough for the roomy calendar, not for the lists beside it.
    ('a small tablet', const Size(1024, 768)),
  ]) {
    testWidgets('$name opens the lists from a button in the header', (
      tester,
    ) async {
      final c = await container();
      size(tester, dimensions);
      await show(tester, c);
      // The calendar keeps its width until the button is tapped.
      expect(find.byType(TodoScreen), findsNothing);
      final button = find.byTooltip('To-do');
      expect(button, findsOneWidget);
      // What is overdue or due today, counted on the button.
      expect(
        find.descendant(of: find.byType(Badge), matching: find.text('4')),
        findsOneWidget,
      );
      for (final view in ['day', 'month', 'schedule', 'week']) {
        await toView(tester, c, view);
        expect(tester.takeException(), isNull, reason: '$view on $name');
        expect(find.byTooltip('To-do'), findsOneWidget, reason: view);
      }
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Take out the recycling'), findsOneWidget);
      final sheet = tester.getRect(find.byType(TodoScreen));
      expect(sheet.right, dimensions.width);
      expect(sheet.width, 344);
      expect(tester.takeException(), isNull, reason: name);
      // Its own close button, or a tap outside, puts it away.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TodoScreen), findsNothing);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tapAt(const Offset(40, 200));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TodoScreen), findsNothing);
      expect(tester.takeException(), isNull, reason: name);
      await letGo(tester, c);
    });
  }

  testWidgets('a phone opens the lists from a button across from New event', (
    tester,
  ) async {
    final c = await container();
    size(tester, const Size(390, 844));
    await show(tester, c);
    expect(find.byType(TodoScreen), findsNothing);
    expect(find.byTooltip('To-do'), findsNothing);
    final button = find.widgetWithText(FloatingActionButton, 'To-do');
    expect(button, findsOneWidget);
    expect(tester.getRect(button).left, 16);
    expect(find.descendant(of: button, matching: find.text('4')), findsOne);
    for (final view in ['day', 'month', 'schedule', 'week']) {
      await toView(tester, c, view);
      expect(tester.takeException(), isNull, reason: view);
    }
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final sheet = tester.getRect(find.byType(TodoScreen));
    expect(sheet.bottom, 844);
    expect(sheet.width, 390);
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(195, 80));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TodoScreen), findsNothing);
    await letGo(tester, c);
  });

  testWidgets('the add field stands at the foot and moves over the keyboard, '
      'and goes with Allow adding and editing items off', (tester) async {
    final c = await container();
    size(tester, const Size(1280, 800));
    await show(tester, c);
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    final panel = tester.getRect(find.byType(TodoScreen));
    expect(tester.getRect(field).bottom, greaterThan(panel.bottom - 60));
    // Typing: the field moves under the chips, clear of the keyboard.
    await tester.tap(field);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getRect(field).top, lessThan(panel.top + 140));
    await tester.enterText(field, 'Sweep the porch');
    expect(find.text('Sweep the porch'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await letGo(tester, c);

    final locked = await container(edit: false);
    await show(tester, locked);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await letGo(tester, locked);
  });

  testWidgets('Settings > Calendar has Show to-do lists and picks the lists', (
    tester,
  ) async {
    final c = await container(on: false);
    c.homeAssistant.connectionOk.value = true;
    size(tester, const Size(500, 6000));
    await tester.pumpWidget(MaterialApp(home: SettingsScreen(container: c)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Calendar').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    c.todo.feed(lists: _lists);
    await tester.pump(const Duration(milliseconds: 100));
    // The group is named as the To-do page is. Off, Lists does not show.
    expect(find.text('To-do'), findsWidgets);
    expect(find.text('Show to-do lists'), findsOneWidget);
    expect(find.text('Adds the to-do lists to the calendar.'), findsOneWidget);
    expect(find.byType(CalendarTodoListsRow), findsNothing);
    await c.settings.set(defs.calendarShowTodo, true);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    final row = find.byType(CalendarTodoListsRow);
    expect(row, findsOneWidget);
    expect(find.text('The to-do lists the calendar shows.'), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('All lists')),
      findsOneWidget,
    );

    // The dialog has a box for each list, all checked.
    await tester.tap(
      find.descendant(of: row, matching: find.text('All lists')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final boxes = find.byType(CheckboxListTile);
    expect(boxes, findsNWidgets(3));
    for (final box in tester.widgetList<CheckboxListTile>(boxes)) {
      expect(box.value, isTrue);
    }
    // Chores out: the two left are stored, in the order of Settings.
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Chores'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      c.settings.get(defs.calendarTodoLists),
      '["todo.groceries","todo.leo_s_tasks"]',
    );
    expect(
      find.descendant(of: row, matching: find.text('Groceries, Leo')),
      findsOneWidget,
    );

    // None checked would be every list again, so Save waits for one.
    await tester.tap(
      find.descendant(of: row, matching: find.text('Groceries, Leo')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Groceries'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Leo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNull,
    );
    // Every list checked stores no pick, so a list added later shows too.
    for (final name in ['Groceries', 'Chores', 'Leo']) {
      await tester.tap(find.widgetWithText(CheckboxListTile, name));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.settings.get(defs.calendarTodoLists), '[]');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 61));
  });

  test('the pick of lists must be to-do entities', () {
    expect(defs.validateCalendarTodoLists('[]'), isNull);
    expect(defs.validateCalendarTodoLists('["todo.chores"]'), isNull);
    expect(defs.validateCalendarTodoLists('["light.desk"]'), isNotNull);
    expect(defs.validateCalendarTodoLists('{"a":1}'), isNotNull);
    expect(defs.validateCalendarTodoLists('nope'), isNotNull);
    expect(decodeTodoPick('["todo.a","light.b",3]'), {'todo.a'});
    expect(decodeTodoPick('nope'), isEmpty);
  });

  // Set KS_CALENDAR_TODO_REVIEW_DIR to keep a picture of the lists in the
  // calendar at each size, in both themes.
  final review = Platform.environment['KS_CALENDAR_TODO_REVIEW_DIR'];
  testWidgets(
    'embedded To-do panel does not overwrite Calendar face focus card',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = await container();
      for (final key in [
        defs.groundControlEnabled,
        defs.cameraEnabled,
        defs.visionMatchEnabled,
        defs.visionMatchFaceDetection,
        defs.visionMatchFaceRecognition,
        defs.calendarFaceFocus,
        defs.todoFaceFocus,
      ]) {
        await c.settings.set(key, true);
      }
      await c.settings.set(defs.groundControlAddress, 'http://127.0.0.1:8080');
      c.calendar.personThings = (id) =>
          id == 'gc_leo' ? const {'calendar': 'calendar.leo'} : const {};
      c.todo.personThings = (id) =>
          id == 'gc_leo' ? const {'todo_list': 'todo.leo_s_tasks'} : const {};
      c.todo.feed(lists: _lists, items: _items());

      final calCards = <FaceCalendarFocused>[];
      final todoCards = <FaceTodoFocused>[];
      final subCal = c.bus.on<FaceCalendarFocused>().listen(calCards.add);
      final subTodo = c.bus.on<FaceTodoFocused>().listen(todoCards.add);
      addTearDown(() async {
        await subCal.cancel();
        await subTodo.cancel();
      });

      c.bus.publish(const FaceInViewChanged(id: 'gc_leo', name: 'Leo'));
      await tester.pump();

      await show(tester, c);
      expect(calCards.length, 1);
      expect(calCards.single.name, 'Leo');
      expect(todoCards, isEmpty);

      await letGo(tester, c);
    },
  );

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
    for (final (label, dimensions) in [
      ('tablet', const Size(1280, 800)),
      ('portrait', const Size(800, 1280)),
      ('show5', const Size(960, 480)),
      ('phone', const Size(390, 844)),
    ]) {
      for (final brightness in Brightness.values) {
        final c = await container();
        tester.view.physicalSize = dimensions;
        tester.view.devicePixelRatio = 1.0;
        final key = GlobalKey();
        await show(tester, c, brightness: brightness, boundary: key);
        await tester.pump(const Duration(milliseconds: 600));
        final beside = dimensions.width >= 1100;
        for (final view
            in beside ? ['week', 'day', 'month', 'schedule'] : ['week']) {
          await toView(tester, c, view);
          await tester.pump(const Duration(milliseconds: 300));
          await shoot(key, '$label-${brightness.name}-$view');
        }
        if (beside) {
          await tester.tap(find.byTooltip('To-do'));
          await tester.pump(const Duration(milliseconds: 300));
          await shoot(key, '$label-${brightness.name}-away');
          await tester.tap(find.byTooltip('To-do'));
          await tester.pump(const Duration(milliseconds: 300));
        }
        c.todo.feed(lists: _lists, items: _items());
        await tester.pump(const Duration(milliseconds: 100));
        if (beside) {
          await tester.ensureVisible(find.text('Chores').first);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.text('Chores').first);
          await tester.pump(const Duration(milliseconds: 400));
          await shoot(key, '$label-${brightness.name}-chores');
        } else {
          final phone = dimensions.width < 640;
          await tester.tap(
            phone
                ? find.widgetWithText(FloatingActionButton, 'To-do')
                : find.byTooltip('To-do'),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await shoot(key, '$label-${brightness.name}-open');
        }
        await letGo(tester, c);
      }
    }
    tester.view.reset();
  });
}
