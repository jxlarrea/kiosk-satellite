import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/todo/todo_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/ui/compass/compass_touch_claims.dart';
import 'package:kiosk_satellite/ui/entity_picker.dart' show PickField;
import 'package:kiosk_satellite/managers/screensaver/screensaver_widgets.dart';
import 'package:kiosk_satellite/ui/calendar_overlay.dart' show CalendarBands;
import 'package:kiosk_satellite/ui/kit.dart' show ControlBox;
import 'package:kiosk_satellite/ui/screensaver_view.dart'
    show CalendarWidgetOverlay;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/todo_overlay.dart';
import 'package:kiosk_satellite/ui/todo_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lists = [
  TodoDirectoryEntry(
    entity: 'todo.groceries',
    name: 'Groceries',
    open: 9,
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
  TodoDirectoryEntry(
    entity: 'todo.mia_s_tasks',
    name: 'Mia\'s tasks',
    open: 2,
    features: 127,
  ),
  TodoDirectoryEntry(
    entity: 'todo.home_projects',
    name: 'Home projects',
    open: 4,
    features: 7,
  ),
  TodoDirectoryEntry(
    entity: 'todo.packing_for_nana_s',
    name: 'Packing for Nana\'s',
    open: 0,
    features: 127,
  ),
];

const _saved =
    '[{"entity":"todo.groceries","icon":"mdi:cart-outline","color":"72,130,132"},'
    '{"entity":"todo.chores","icon":"mdi:broom","color":"168,122,31"},'
    '{"entity":"todo.leo_s_tasks","name":"Leo","person":"person.leo","color":"76,111,165"},'
    '{"entity":"todo.mia_s_tasks","name":"Mia","person":"person.mia","color":"138,90,156"},'
    '{"entity":"todo.home_projects","icon":"mdi:hammer-wrench","color":"192,97,58"},'
    '{"entity":"todo.packing_for_nana_s","icon":"mdi:bag-suitcase-outline","color":"86,129,79"}]';

Map<String, List<TodoItem>> _items() {
  final now = DateTime.now();
  DateTime day(int ahead) => DateTime(now.year, now.month, now.day + ahead);
  TodoItem i(
    String name, {
    int? due,
    int? hour,
    bool done = false,
    String note = '',
  }) => TodoItem(
    uid: name,
    summary: name,
    description: note,
    due: due == null ? null : day(due),
    at: due == null || hour == null
        ? null
        : DateTime(now.year, now.month, now.day + due, hour),
    done: done,
  );
  return {
    'todo.groceries': [
      i('Milk', note: 'One gallon, 2%'),
      for (final n in ['Eggs', 'Sourdough bread', 'Bananas', 'Olive oil']) i(n),
      i('Coffee beans', note: 'The dark roast'),
      for (final n in ['Greek yogurt', 'Tomatoes', 'Dish soap']) i(n),
      for (final n in ['Butter', 'Apples', 'Paper towels', 'Rice', 'Cheddar'])
        i(n, done: true),
    ],
    'todo.chores': [
      i('Take out the recycling', due: -1),
      i('Water the plants', due: 0, note: 'The ferns too'),
      i('Feed Biscuit', due: 0, hour: 23),
      i('Vacuum the living room', due: 1),
      i('Change the furnace filter', due: 4, note: 'Size 16 x 25 x 1'),
      i('Wash the car'),
      i('Unload the dishwasher', done: true),
      i('Fold the laundry', done: true),
    ],
    'todo.leo_s_tasks': [
      i('Piano practice', due: 0),
      i('Math worksheet', due: 1),
      i('Tidy your room', due: 4),
    ],
    'todo.mia_s_tasks': [
      i('Return library books', due: 0),
      i('Dentist form', due: 2),
    ],
    'todo.home_projects': [
      i('Fix the gate latch'),
      i('Call the plumber', due: 1),
      i('Order air filters'),
      i('Paint the hallway'),
    ],
    'todo.packing_for_nana_s': const [],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> container() async {
    SharedPreferences.setMockInitialValues({
      // No Home Assistant: the test feeds the lists itself.
      'ks.ha.url': '',
      'ks.ha.token': '',
      'ks.todo.lists': _saved,
    });
    final c = AppContainer();
    await c.settings.init();
    await c.todo.init();
    return c;
  }

  Future<void> show(
    WidgetTester tester,
    AppContainer c, {
    Brightness brightness = Brightness.light,
    Key? boundary,
  }) async {
    c.todo.visible.value = true;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        home: RepaintBoundary(
          key: boundary,
          child: Scaffold(
            body: Stack(children: [TodoOverlay(container: c)]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    c.todo.feed(lists: _lists, items: _items());
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> open(WidgetTester tester, AppContainer c, String list) async {
    c.todo.opening = list;
    c.todo.reopened.value++;
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> letGo(WidgetTester tester, AppContainer c) async {
    c.todo.visible.value = false;
    await tester.pump();
    // The socket closes a minute after the last screen lets go.
    await tester.pump(const Duration(seconds: 61));
  }

  for (final (name, size) in [
    ('a tablet', const Size(1280, 800)),
    ('a tablet in portrait', const Size(753, 1205)),
    ('an Echo Show 5', const Size(960, 480)),
    // Its real logical size at density 195.
    ('an Echo Show 5 at 1.22x', const Size(788, 394)),
    ('a phone', const Size(390, 844)),
    ('a small phone', const Size(340, 640)),
  ]) {
    testWidgets('every list draws on $name', (tester) async {
      final c = await container();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await show(tester, c);
      // Today by default: the overdue item and the ones due today.
      expect(find.text('Take out the recycling'), findsOneWidget);
      expect(find.text('Piano practice'), findsOneWidget);
      expect(find.text('Wash the car'), findsNothing);
      expect(tester.takeException(), isNull, reason: 'Today on $name');
      for (final list in [
        todoSmartUpcoming,
        'todo.groceries',
        'todo.chores',
        'todo.leo_s_tasks',
        'todo.packing_for_nana_s',
      ]) {
        await open(tester, c, list);
        expect(tester.takeException(), isNull, reason: '$list on $name');
      }
      await open(tester, c, 'todo.chores');
      expect(find.text('Wash the car'), findsOneWidget);
      // The list is unreachable: the banner and the last items.
      c.todo.feed(lists: _lists, items: _items(), link: TodoLink.offline);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('unreachable'), findsOneWidget);
      expect(find.text('Take out the recycling'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'offline on $name');
      await letGo(tester, c);
    });
  }

  testWidgets('a list opens from the rail and its items sort and fold', (
    tester,
  ) async {
    final c = await container();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await show(tester, c);
    await tester.tap(find.text('Chores').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('6 open'), findsNothing);
    expect(find.textContaining('6 open'), findsOneWidget);
    expect(find.textContaining('1 overdue'), findsOneWidget);
    expect(find.text('COMPLETED · 2'), findsOneWidget);
    // My order shows the handles, by name does not.
    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(6));
    // A drag by the handle is the list's, never a Compass swipe.
    final grip = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle_rounded).first),
      pointer: 7,
    );
    expect(CompassTouchClaims.claimed(7), isTrue);
    // Let go without a tap, which would open the item.
    await grip.cancel();
    expect(CompassTouchClaims.claimed(7), isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    await c.settings.set(defs.todoSort, 'name');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    final first = tester.getTopLeft(find.text('Change the furnace filter')).dy;
    expect(first, lessThan(tester.getTopLeft(find.text('Feed Biscuit')).dy));
    // The Completed section folds, and Show completed takes it away.
    // Its names stay in Add again, so count the ticked boxes.
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
    await tester.tap(find.text('COMPLETED · 2'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await c.settings.set(defs.todoShowCompleted, false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('COMPLETED · 2'), findsNothing);
    // The list remembered for Open on's "The list open last".
    expect(c.settings.get(defs.todoLastList), 'todo.chores');
    // Home projects takes no dates or notes: its editor leaves them out.
    await tester.tap(find.text('Home projects'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Fix the gate latch'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Edit item'), findsOneWidget);
    expect(find.text('Notes'), findsNothing);
    expect(find.text('Due date'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Chores').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Wash the car'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Due date'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    // An item with a due date has an X before the date's box, so the date
    // and the time end at the same edge.
    await tester.tap(find.text('Take out the recycling'));
    await tester.pump(const Duration(milliseconds: 400));
    Rect box(IconData icon) => tester.getRect(
      find.ancestor(of: find.byIcon(icon), matching: find.byType(ControlBox)),
    );
    final date = box(Icons.calendar_today_outlined);
    expect(date.right, box(Icons.schedule_rounded).right);
    expect(
      tester.getRect(find.byTooltip('Remove the due date')).right,
      lessThanOrEqualTo(date.left),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  testWidgets('Focus on who is at the kiosk moves to their list, once each', (
    tester,
  ) async {
    final c = await container();
    for (final key in [
      defs.groundControlEnabled,
      defs.cameraEnabled,
      defs.visionMatchEnabled,
    ]) {
      await c.settings.set(key, true);
    }
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final focused = <FaceTodoFocused>[];
    final heard = c.bus.on<FaceTodoFocused>().listen(focused.add);
    addTearDown(heard.cancel);
    void sees(String? id, [String name = '']) =>
        c.bus.publish(FaceInViewChanged(id: id, name: name));
    // Open on Today, with nobody there.
    await show(tester, c);
    expect(find.text('Tidy your room'), findsNothing);
    expect(focused, isEmpty);
    // Leo is recognized: the view moves to his list and says so.
    sees('l1', 'Leo');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Tidy your room'), findsOneWidget);
    expect([for (final e in focused) e.name], ['Leo']);
    expect(focused.single.id, 'l1');
    // He picks another list: nothing takes it back while he stays.
    await tester.tap(find.text('Chores').first);
    await tester.pump(const Duration(milliseconds: 300));
    sees('l1', 'Leo');
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Wash the car'), findsOneWidget);
    expect(focused, hasLength(1));
    // Mia comes instead: her list, and her card, once the touch is old.
    await tester.tap(find.text('Wash the car'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    sees('m1', 'Mia');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Wash the car'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Dentist form'), findsOneWidget);
    expect([for (final e in focused) e.name], ['Leo', 'Mia']);
    // Someone with no list changes nothing.
    sees('x1', 'Sam');
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Dentist form'), findsOneWidget);
    expect(focused, hasLength(2));
    // A list asked for by name is nobody's face at work.
    await open(tester, c, 'todo.chores');
    sees('m1', 'Mia');
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  testWidgets('Up next adds one line for the to-do items due today', (
    tester,
  ) async {
    final c = await container();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Future<void> show(Map<String, Object?> config, {Color? night}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CalendarWidgetOverlay(
              // A new key each time, so the widget starts over.
              key: UniqueKey(),
              container: c,
              spec: ScreensaverWidget(
                position: 'top_left',
                type: 'calendar',
                config: {...screensaverWidgetDefaults('calendar'), ...config},
              ),
              nightColor: night,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      c.todo.feed(lists: _lists, items: _items());
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }

    // Before 11 PM Feed Biscuit is still due and only the recycling is
    // late. After it both are.
    final late = DateTime.now().hour >= 23 ? 2 : 1;
    final line = find.textContaining('5 to do today', findRichText: true);
    final dots = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is CalendarBands,
    );
    // Off until asked for: a widget saved before the switch has no line.
    await show(const {});
    expect(line, findsNothing);

    // On: one line with what is due today, the overdue ones counted in,
    // and the marks of the lists those are on. No item is named.
    await show(const {'todos': true});
    expect(line, findsOneWidget);
    expect(
      find.textContaining('$late overdue', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Take out the recycling'), findsNothing);
    // Chores, Leo and Mia have something due today. Groceries has not.
    expect(find.byType(TodoDisc), findsNWidgets(3));

    // A list hidden on this kiosk is left out of the count and the marks.
    await c.todo.setHidden('todo.leo_s_tasks', true);
    await show(const {'todos': true});
    expect(find.textContaining('4 to do today', findRichText: true), findsOne);
    expect(find.byType(TodoDisc), findsNWidgets(2));
    await c.todo.setHidden('todo.leo_s_tasks', false);

    // Colored dots and night mode draw one dot in the lists' colors.
    await show(const {'todos': true, 'dots': true});
    expect(find.byType(TodoDisc), findsNothing);
    expect(dots, findsOneWidget);
    await show(const {'todos': true}, night: const Color(0xFF822222));
    expect(find.byType(TodoDisc), findsNothing);
    expect(line, findsOneWidget);

    // Nothing due today and nothing overdue: no line.
    c.todo.feed(
      lists: _lists,
      items: {'todo.groceries': _items()['todo.groceries']!},
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.textContaining('to do today', findRichText: true),
      findsNothing,
    );

    // Both switches off is a widget of events, never an empty one.
    await show(const {'todos': false, 'events': false});
    expect(line, findsNothing);

    // A tap on the line opens the To-do view on Today.
    await show(const {'todos': true, 'events': false});
    await tester.tap(line);
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.todo.visible.value, isTrue);
    expect(c.todo.opening, todoSmartToday);

    await tester.pumpWidget(const SizedBox());
    await letGo(tester, c);
  });

  testWidgets('Settings\' switches take adding, editing and deleting away', (
    tester,
  ) async {
    final c = await container();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await c.settings.set(defs.todoAllowEdit, false);
    await show(tester, c);
    await open(tester, c, 'todo.groceries');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('ADD AGAIN'), findsNothing);
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    // The checkboxes stay.
    expect(find.byType(TodoCheckbox), findsWidgets);
    await c.settings.set(defs.todoAllowEdit, true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('ADD AGAIN'), findsOneWidget);
    expect(find.text('Butter'), findsOneWidget);
    // Clear completed goes with Allow deleting items.
    await open(tester, c, 'todo.chores');
    expect(find.text('Clear'), findsOneWidget);
    await c.settings.set(defs.todoAllowDelete, false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Clear'), findsNothing);
    await open(tester, c, 'todo.groceries');
    // Add again follows what is typed.
    await tester.enterText(find.byType(TextField), 'ap');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Apples'), findsOneWidget);
    expect(find.text('Butter'), findsNothing);
    // Adding an item gives the keyboard back, so the list shows it.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 100));
    expect(field.focusNode!.hasFocus, isFalse);
    expect(field.controller!.text, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await c.settings.set(defs.todoAddAgain, false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('ADD AGAIN'), findsNothing);
    expect(tester.takeException(), isNull);
    await letGo(tester, c);
  });

  for (final (name, width) in [('a wide pane', 1280.0), ('a phone', 390.0)]) {
    testWidgets('Settings > To-do lists every list on $name', (tester) async {
      final c = await container();
      c.homeAssistant.connectionOk.value = true;
      tester.view.physicalSize = Size(width, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: SettingsScreen(container: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(
        find.text('To-do').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('To-do').first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      c.todo.feed(
        lists: _lists,
        personNames: const {'person.leo': 'Leo', 'person.mia': 'Mia'},
      );
      await c.todo.setHidden('todo.home_projects', true);
      await tester.pump(const Duration(milliseconds: 200));
      for (final text in [
        'Open To-do',
        'Groceries',
        'todo.groceries',
        'todo.leo_s_tasks · Leo',
        'Hidden on this kiosk',
        'Open on',
        'Add again',
        'Allow adding and editing items',
        'Allow deleting items',
        'Close when idle',
        // The lists by voice need the blueprint: the last group says so.
        'Voice To-do',
        'Manage to-do lists using Voice Satellite',
        'Needs the Kiosk Satellite to-do blueprint and an LLM conversation '
            'agent in Home Assistant.',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      // A wide pane has the arrows beside the handle. A phone keeps the
      // handle alone.
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(6));
      expect(
        find.byIcon(Icons.arrow_upward),
        width > 640 ? findsNWidgets(6) : findsNothing,
      );
      expect(tester.takeException(), isNull);

      // The switch on a row goes to every kiosk with the list.
      await tester.tap(find.byType(Switch).first);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        decodeTodoSources(c.settings.get(defs.todoLists)).first.on,
        isFalse,
      );

      // A tap opens the list's name, color, icon, person and Hide on this
      // kiosk.
      await tester.tap(find.text('Leo').first);
      await tester.pump(const Duration(milliseconds: 400));
      for (final text in ['Color', 'Icon', 'Person', 'Hide on this kiosk']) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      // Person stacks in the dialog: its name in line with the rows around
      // it, the field across the dialog and the hint under the field.
      Rect inDialog(Finder f) => tester.getRect(
        find.descendant(of: find.byType(Dialog), matching: f).first,
      );
      final person = inDialog(find.text('Person'));
      final field = inDialog(find.byType(PickField));
      final hint = inDialog(find.text('Shows their picture'));
      expect(person.left, inDialog(find.text('Icon')).left);
      expect(field.left, person.left);
      expect(field.top, greaterThan(person.bottom));
      expect(field.right, inDialog(find.byType(Switch)).right);
      expect(hint.left, person.left);
      expect(hint.top, greaterThan(field.bottom));
      await tester.tap(find.text('Hide on this kiosk'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.todo.list('todo.leo_s_tasks')!.hiddenHere, isTrue);
      // What was not changed is not kept: the person stays, no name of its
      // own was typed over Settings' one.
      final leo = decodeTodoSources(
        c.settings.get(defs.todoLists),
      ).firstWhere((l) => l.entity == 'todo.leo_s_tasks');
      expect(leo.name, 'Leo');
      expect(leo.person, 'person.leo');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 61));
    });
  }

  // Set KS_TODO_REVIEW_DIR to keep a picture of each list at each size,
  // in both themes, with the app's own fonts.
  final review = Platform.environment['KS_TODO_REVIEW_DIR'];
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
    for (final (label, size) in [
      ('tablet', const Size(1280, 800)),
      ('show5', const Size(960, 480)),
      ('phone', const Size(390, 844)),
    ]) {
      for (final brightness in Brightness.values) {
        final c = await container();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final key = GlobalKey();
        await show(tester, c, brightness: brightness, boundary: key);
        await tester.pump(const Duration(milliseconds: 600));
        for (final list in [
          todoSmartToday,
          'todo.chores',
          'todo.groceries',
          'todo.packing_for_nana_s',
        ]) {
          await open(tester, c, list);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 1);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$review/$label-${brightness.name}-${list.split('.').last}.png',
            ).writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }
        await letGo(tester, c);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    tester.view.reset();
  });
}
