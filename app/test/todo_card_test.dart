import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_todo.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/native_dashboard/todo_card.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/toast.dart';

/// Tuesday, December 15, at 1 PM.
final _now = DateTime(2026, 12, 15, 13);

TodoItem _i(String name, {int? due, int? hour, bool done = false}) => TodoItem(
  uid: name,
  summary: name,
  due: due == null ? null : DateTime(2026, 12, 15 + due),
  at: due == null || hour == null ? null : DateTime(2026, 12, 15 + due, hour),
  done: done,
);

class _FakeTodo extends ChangeNotifier implements DashboardTodo {
  @override
  Listenable get changes => this;

  @override
  List<TodoList> lists = const [
    TodoList(
      entity: 'todo.groceries',
      name: 'Groceries',
      color: '72,130,132',
      icon: 'mdi:cart-outline',
      features: 127,
      open: 9,
    ),
    TodoList(
      entity: 'todo.chores',
      name: 'Chores',
      color: '168,122,31',
      icon: 'mdi:broom',
      features: 127,
      open: 6,
    ),
    TodoList(
      entity: 'todo.leo',
      name: 'Leo',
      color: '76,111,165',
      person: 'person.leo',
      features: 127,
      open: 3,
    ),
    TodoList(
      entity: 'todo.home',
      name: 'Home projects',
      color: '192,97,58',
      features: 0,
      open: 2,
    ),
  ];

  @override
  List<TodoList> get all => lists;

  final data = <String, List<TodoItem>>{
    'todo.groceries': [
      for (final n in [
        'Milk',
        'Eggs',
        'Sourdough bread',
        'Bananas',
        'Olive oil',
        'Coffee beans',
        'Greek yogurt',
        'Tomatoes',
        'Dish soap',
      ])
        _i(n),
      _i('Butter', done: true),
    ],
    'todo.chores': [
      _i('Take out the recycling', due: -1),
      _i('Water the plants', due: 0),
      _i('Feed Biscuit', due: 0, hour: 18),
      _i('Vacuum the living room', due: 1),
      _i('Change the furnace filter', due: 4),
      _i('Wash the car'),
      _i('Unload the dishwasher', done: true),
      _i('Fold the laundry', done: true),
    ],
    'todo.leo': [
      _i('Piano practice', due: 0),
      _i('Math worksheet', due: 1),
      _i('Tidy your room', due: 4),
    ],
    'todo.home': [_i('Fix the gate latch'), _i('Call the plumber', due: 1)],
  };

  @override
  TodoList? list(String entity) {
    for (final l in lists) {
      if (l.entity == entity) return l;
    }
    return null;
  }

  @override
  List<TodoItem>? items(String entity) => data[entity];

  @override
  bool offline = false;

  @override
  bool allowEdit = true;

  @override
  ({String url, Map<String, String> headers})? picture(String entity) => null;

  final watched = <Object, Set<String>?>{};
  final checked = <(String, String, bool)>[];
  final added = <(String, String)>[];

  @override
  void watch(Object holder, {Set<String>? entities}) =>
      watched[holder] = entities;

  @override
  void unwatch(Object holder) => watched.remove(holder);

  @override
  Future<void> setDone(String entity, TodoItem item, bool done) async {
    checked.add((entity, item.uid, done));
    data[entity] = [
      for (final i in data[entity]!)
        i.uid == item.uid ? i.copyWith(done: done) : i,
    ];
    notifyListeners();
  }

  @override
  Future<void> addItem(String entity, String summary) async {
    added.add((entity, summary));
  }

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
  late NativeDashboardManager manager;
  late _FakeTodo todo;
  final review = Platform.environment['KS_TODO_REVIEW_DIR'];

  setUpAll(() async {
    if (review != null) {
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
    }
    final dir = await Directory.systemTemp.createTemp('todo-card');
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
  });

  setUp(() {
    todoCardClock = () => _now;
    todo = _FakeTodo();
    manager.todo = todo;
  });

  Widget cell(
    Map<String, Object?> config,
    double width, {
    double? height,
    String skin = 'default',
    ScreenClass screen = ScreenClass.regular,
  }) => Builder(
    builder: (context) => SizedBox(
      width: width,
      height: height,
      child: DashboardCardView(
        card: DashboardCard.fromJson({'type': 'todo', ...config}, 'c'),
        scope: CardScope(
          manager,
          DashboardTheme.of(context, id: skin),
          DashboardMetrics.of(screen).withRadius(18),
        ),
      ),
    ),
  );

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        home: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  const chores = {'entity': 'todo.chores'};

  testWidgets('a List card shows its open items, the rest as more', (
    tester,
  ) async {
    await show(tester, cell(chores, 400));
    expect(find.text('Chores'), findsOneWidget);
    expect(find.textContaining('6 open'), findsOneWidget);
    expect(find.textContaining('1 overdue'), findsOneWidget);
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Wash the car'), findsNothing);
    expect(find.text('+1 more'), findsOneWidget);
    expect(find.text('Fold the laundry'), findsNothing);
    // It watches its own list and nothing else.
    expect(todo.watched.values.single, {'todo.chores'});
    expect(tester.takeException(), isNull);

    // Every item, the completed ones and no due dates.
    await show(
      tester,
      cell({
        ...chores,
        'items': 8,
        'show_completed': true,
        'show_due': false,
        'title': 'House',
      }, 400),
    );
    expect(find.text('House'), findsOneWidget);
    expect(find.text('Wash the car'), findsOneWidget);
    expect(find.text('Fold the laundry'), findsOneWidget);
    expect(find.text('Tomorrow'), findsNothing);
    expect(find.textContaining('more'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a title beside the list's icon is written as every card's", (
    tester,
  ) async {
    for (final skin in const [
      'default',
      'glass',
      'notebook',
      'wood',
      'linen',
    ]) {
      for (final brightness in Brightness.values) {
        for (final (layout, height) in const [
          ('list', null),
          ('compact', 56.0),
          ('count', 120.0),
        ]) {
          await show(
            tester,
            cell(
              {...chores, 'layout': layout, 'title': 'House'},
              400,
              height: height,
              skin: skin,
            ),
            brightness: brightness,
          );
          final style = tester.widget<Text>(find.text('House')).style!;
          final title = tester
              .widget<DashboardCardView>(find.byType(DashboardCardView))
              .scope
              .titleText;
          final reason = '$skin ${brightness.name} $layout';
          expect(style.fontSize, title.fontSize, reason: reason);
          expect(style.fontWeight, title.fontWeight, reason: reason);
          expect(style.color, title.color, reason: reason);
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
    }
  });

  testWidgets('a checkbox checks off with Undo, or asks first', (tester) async {
    await show(tester, cell(chores, 400));
    await tester.tap(find.byType(DashboardCheckbox).first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(todo.checked.single, (
      'todo.chores',
      'Take out the recycling',
      true,
    ));
    expect(find.text('Marked done'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(todo.checked.last, ('todo.chores', 'Take out the recycling', false));
    dismissToast();
    await tester.pump(const Duration(seconds: 1));

    // Ask before checking off: nothing changes until Confirm.
    todo.checked.clear();
    await show(tester, cell({...chores, 'confirm': true}, 400));
    await tester.tap(find.byType(DashboardCheckbox).first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(todo.checked, isEmpty);
    expect(
      manager.confirmation.value!.text,
      'Mark Take out the recycling done?',
    );
    manager.answerConfirmation(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(todo.checked.single, (
      'todo.chores',
      'Take out the recycling',
      true,
    ));
    expect(find.text('Marked done'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the plus asks for a name and adds it', (tester) async {
    await show(tester, cell(chores, 400));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    final question = manager.confirmation.value!;
    expect(question.text, 'Add to Chores');
    expect(question.input!.type, 'text');
    manager.answerConfirmation(true, question, ' Sweep the porch ');
    await tester.pump(const Duration(milliseconds: 100));
    expect(todo.added.single, ('todo.chores', 'Sweep the porch'));

    // No plus where the list takes no items, Settings says no or the
    // card turned it off.
    for (final config in [
      {'entity': 'todo.home'},
      {...chores, 'add_button': false},
    ]) {
      await show(tester, cell(config, 400));
      expect(find.byIcon(Icons.add_rounded), findsNothing);
    }
    todo.allowEdit = false;
    await show(tester, cell(chores, 400));
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Chips, Today, Lists, Compact and Count draw', (tester) async {
    await show(
      tester,
      cell({'layout': 'chips', 'entity': 'todo.groceries'}, 400),
    );
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Tomatoes'), findsOneWidget);
    expect(find.text('Dish soap'), findsNothing);
    expect(find.text('+1 more'), findsOneWidget);
    await tester.tap(find.text('Eggs'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(todo.checked.single, ('todo.groceries', 'Eggs', true));
    dismissToast();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);

    await show(tester, cell({'layout': 'today'}, 400));
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('4 to do'), findsOneWidget);
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(find.text('Piano practice'), findsOneWidget);
    expect(find.text('Vacuum the living room'), findsNothing);
    // Every list this kiosk shows.
    expect(todo.watched.values.single, isNull);
    expect(tester.takeException(), isNull);
    // A pick of lists, and a narrow card.
    await show(
      tester,
      cell({
        'layout': 'today',
        'lists': ['todo.leo'],
      }, 196),
    );
    expect(find.text('1 to do'), findsOneWidget);
    expect(todo.watched.values.single, {'todo.leo'});
    expect(tester.takeException(), isNull);

    await show(tester, cell({'layout': 'lists'}, 400));
    expect(find.text('TO-DO'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Home projects'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await show(tester, cell({'layout': 'compact', ...chores}, 400, height: 56));
    expect(find.text('Chores'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await show(tester, cell({'layout': 'compact', ...chores}, 196, height: 56));
    expect(find.text('6 open'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await show(tester, cell({'layout': 'count', ...chores}, 196, height: 120));
    expect(find.text('6'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await show(
      tester,
      cell(
        {'layout': 'count', 'entity': 'todo.leo'},
        150,
        height: 104,
        screen: ScreenClass.compact,
      ),
    );
    expect(find.text('3'), findsOneWidget);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a card with no list says so, and an unreachable one dims', (
    tester,
  ) async {
    for (final config in <Map<String, Object?>>[
      {},
      {'entity': 'todo.gone'},
      {'layout': 'compact'},
      {'layout': 'count', 'entity': 'light.desk'},
    ]) {
      await show(
        tester,
        cell(config, 300, height: config['layout'] == null ? null : 120),
      );
      expect(find.text('No list picked'), findsOneWidget, reason: '$config');
      expect(tester.takeException(), isNull, reason: '$config');
    }
    todo.offline = true;
    await show(tester, cell(chores, 400));
    expect(find.text('Home Assistant is unreachable.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TodoCard),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    await tester.tap(find.byType(DashboardCheckbox).first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(todo.checked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a single-list card skips rebuilds for other lists and sizes '
      'person avatars', (tester) async {
    final prevFetch = SizedImage.fetch;
    SizedImage.fetch = (url, headers) => throw StateError(url);
    addTearDown(() => SizedImage.fetch = prevFetch);
    var builds = 0;
    await show(
      tester,
      Builder(
        builder: (context) => SizedBox(
          width: 400,
          child: DashboardCardView(
            card: DashboardCard.fromJson(const {
              'type': 'todo',
              'entity': 'todo.leo',
            }, 'c'),
            scope: CardScope(
              manager,
              DashboardTheme.of(context),
              DashboardMetrics.of(ScreenClass.regular).withRadius(18),
            ),
          ),
        ),
      ),
    );
    tester.element(find.byType(TodoCard)).visitChildren((child) {
      builds++;
    });
    expect(builds, 1);

    // Changing another list leaves todo.leo's card untouched.
    var cardDirty = false;
    final cardElement = tester.element(find.byType(TodoCard));
    await todo.setDone(
      'todo.groceries',
      todo.data['todo.groceries']!.first,
      true,
    );
    cardDirty = cardElement.dirty;
    expect(cardDirty, isFalse);
  });

  const many = {
    'entity': 'todo.chores',
    'more_lists': ['todo.leo', 'todo.groceries'],
  };

  testWidgets('a card that comes back while its items load draws them once '
      'they are in, the same ones as before too', (tester) async {
    Widget staged(Map<String, Object?> config, bool shown) =>
        TickerMode(enabled: shown, child: cell(config, 400));
    for (final config in <Map<String, Object?>>[
      chores,
      {...chores, 'layout': 'chips'},
      {
        ...chores,
        'more_lists': ['todo.leo'],
      },
      {
        'layout': 'today',
        'lists': ['todo.chores'],
      },
    ]) {
      final drawn = find.textContaining('Water the plants');
      await show(tester, staged(config, true));
      expect(drawn, findsOneWidget, reason: '$config');

      // The view goes offstage and the list's items are let go of, which
      // happens when something else still watches another list.
      await show(tester, staged(config, false));
      final items = todo.data.remove('todo.chores')!;
      todo.changed();
      await tester.pump();

      await show(tester, staged(config, true));
      expect(drawn, findsNothing, reason: '$config');

      // Home Assistant sends the same items again.
      todo.data['todo.chores'] = [...items];
      todo.changed();
      await tester.pump();
      expect(drawn, findsOneWidget, reason: '$config');
      await tester.pumpWidget(const SizedBox());
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a List card with more lists has a chip for each and draws '
      'the one tapped', (tester) async {
    await show(tester, cell(many, 400));
    // A chip for each list, in the order of Settings, and no head.
    final names = ['Groceries', 'Chores', 'Leo'];
    for (final name in names) {
      expect(find.text(name), findsOneWidget);
    }
    final placed = [...names]
      ..sort((a, b) {
        final p = tester.getTopLeft(find.text(a));
        final q = tester.getTopLeft(find.text(b));
        return p.dy != q.dy ? p.dy.compareTo(q.dy) : p.dx.compareTo(q.dx);
      });
    expect(placed, names);
    expect(find.textContaining('open'), findsNothing);
    // Each chip has its count.
    for (final count in ['9', '6', '3']) {
      expect(find.text(count), findsOneWidget);
    }
    // It starts on its own list and keeps every list coming.
    expect(find.text('Take out the recycling'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);
    expect(todo.watched.values.single, {
      'todo.chores',
      'todo.leo',
      'todo.groceries',
    });
    expect(tester.takeException(), isNull);

    // A tap on a chip draws that list. The plus and the checkboxes are
    // that list's.
    await tester.tap(find.text('Leo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Piano practice'), findsOneWidget);
    expect(find.text('Take out the recycling'), findsNothing);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    final question = manager.confirmation.value!;
    expect(question.text, 'Add to Leo');
    manager.answerConfirmation(true, question, 'Read a chapter');
    await tester.pump(const Duration(milliseconds: 100));
    expect(todo.added.single, ('todo.leo', 'Read a chapter'));
    await tester.tap(find.byType(DashboardCheckbox).first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(todo.checked.single, ('todo.leo', 'Piano practice', true));
    dismissToast();
    await tester.pump(const Duration(seconds: 1));

    // A tap on the chip of the list shown changes nothing.
    await tester.tap(find.text('Leo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Math worksheet'), findsOneWidget);

    // Chips draws the items of the list tapped as pills, under the same
    // chips. The title goes over them. A card built anew starts on its
    // own list again.
    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      cell({...many, 'layout': 'chips', 'title': 'Family'}, 400),
    );
    expect(find.text('FAMILY'), findsOneWidget);
    expect(find.text('Water the plants'), findsOneWidget);
    await tester.tap(find.text('Groceries'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Water the plants'), findsNothing);
    expect(tester.takeException(), isNull);

    // On a narrow card the chips wrap.
    await tester.pumpWidget(const SizedBox());
    await show(tester, cell(many, 220));
    expect(
      tester.getTopLeft(find.text('Leo')).dy,
      greaterThan(tester.getTopLeft(find.text('Groceries')).dy),
    );
    expect(tester.takeException(), isNull);

    // Unreachable: the card says so under the chips and nothing changes.
    todo.offline = true;
    todo.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Home Assistant is unreachable.'), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('more lists are for List and Chips, and need a second list', () {
    expect(todoSwitchOf(many), {'todo.chores', 'todo.leo', 'todo.groceries'});
    expect(todoSwitchOf({...many, 'layout': 'chips'}), hasLength(3));
    // Compact and Count stay one list. Today and Lists have their own pick.
    for (final layout in ['compact', 'count', 'today', 'lists']) {
      expect(todoSwitchOf({...many, 'layout': layout}), isEmpty);
    }
    // The card's own list alone is no switch, and a pick for Today is not
    // a List card's.
    expect(todoSwitchOf({'entity': 'todo.chores'}), isEmpty);
    expect(
      todoSwitchOf({
        'entity': 'todo.chores',
        'more_lists': ['todo.chores'],
      }),
      isEmpty,
    );
    expect(
      todoSwitchOf({
        'entity': 'todo.chores',
        'lists': ['todo.leo'],
      }),
      isEmpty,
    );
    // With no list of its own the card starts on the first.
    final none = {
      'more_lists': ['todo.leo', 'todo.groceries'],
    };
    expect(todoCardDrawn(todo, none, null).list!.entity, 'todo.groceries');
    expect(todoCardDrawn(todo, none, 'todo.leo').list!.entity, 'todo.leo');
    // A list Home Assistant no longer has gets no chip, and with one list
    // left the card is a plain List card.
    final gone = todoCardDrawn(todo, {
      'entity': 'todo.chores',
      'more_lists': ['todo.gone'],
    }, null);
    expect(gone.list!.entity, 'todo.chores');
    expect(gone.chips, isEmpty);

    // A tap opens the To-do view on the list shown, unless the card has
    // an action of its own.
    DashboardCard card(Map<String, Object?> c) =>
        DashboardCard.fromJson({'type': 'todo', ...c}, 'c');
    expect(
      todoCardTap(card(many), todo, null)!['navigation_path'],
      'ks://todo/todo.chores',
    );
    expect(
      todoCardTap(card(many), todo, 'todo.leo')!['navigation_path'],
      'ks://todo/todo.leo',
    );
    expect(
      todoCardTap(
        card({
          ...many,
          'tap_action': {'action': 'more-info'},
        }),
        todo,
        'todo.leo',
      ),
      {'action': 'more-info'},
    );
    expect(
      todoCardTap(card({'layout': 'today'}), todo, null)!['navigation_path'],
      'ks://todo/today',
    );
  });

  test('a card\'s tap opens the To-do view on its list', () {
    expect(todoCardLink({'entity': 'todo.chores'}), 'ks://todo/todo.chores');
    expect(todoCardLink({}), 'ks://todo');
    expect(todoCardLink({'layout': 'today'}), 'ks://todo/today');
    expect(todoCardLink({'layout': 'lists'}), 'ks://todo');
    expect(defaultTapKind('todo', null), 'todo');
    expect(todoItemsOf({'layout': 'chips'}), 8);
    expect(todoItemsOf({'items': 31}), 5);
    expect(todoItemsOf({'items': 12}), 12);
    final m = DashboardMetrics.of(ScreenClass.regular);
    DashboardCard card(Map<String, Object?> c) =>
        DashboardCard.fromJson({'type': 'todo', ...c}, 'c');
    expect(todoCardHeight(card({'layout': 'compact'}), 400, m), m.rowHeight);
    expect(
      todoCardHeight(card({'layout': 'count'}), 196, m),
      2 * m.rowHeight + m.gap,
    );
  });

  // Set KS_TODO_REVIEW_DIR to keep a picture of every layout in each
  // theme and on the Glass skin.
  testWidgets('the editor has the list under General and the rest under '
      'Appearance', (tester) async {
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
    Map<String, List<String>> groups(Map<String, Object?> card) => {
      for (final g in cardSettings(
        context,
        {'type': 'todo', ...card},
        h24: false,
        manager: manager,
      ))
        g.key: [for (final r in g.rows) r.id],
    };
    // One list is what the card is about, as an entity is for other cards.
    final list = groups({'entity': 'todo.chores'});
    expect(list['general'], ['entity', 'title']);
    expect(list['appearance'], containsAll(['layout', 'items', 'show_due']));
    expect(list['appearance'], isNot(contains('entity')));
    expect(groups({'layout': 'count'})['general'], ['entity', 'title']);
    // Today and Lists keep to a pick of lists, which stays with the layout.
    final today = groups({'layout': 'today'});
    expect(today['general'], ['title']);
    expect(today['appearance'], containsAll(['layout', 'lists']));
    // List and Chips add more lists to their own. The others do not.
    expect(list['appearance'], contains('more_lists'));
    expect(groups({'layout': 'chips'})['appearance'], contains('more_lists'));
    for (final layout in ['today', 'lists', 'compact', 'count']) {
      expect(
        groups({'layout': layout})['appearance'],
        isNot(contains('more_lists')),
      );
    }
    final row = cardSettings(
      context,
      {'type': 'todo', 'entity': 'todo.chores'},
      h24: false,
      manager: manager,
    ).expand((g) => g.rows).firstWhere((r) => r.id == 'more_lists');
    // The card's own list is not offered again.
    expect(
      [for (final o in row.options) o.$1],
      ['todo.groceries', 'todo.leo', 'todo.home'],
    );
    expect(row.value, isEmpty);
    expect(row.apply!(['todo.leo', 'todo.groceries'])['more_lists'], [
      'todo.groceries',
      'todo.leo',
    ]);
    expect(row.apply!(const []).containsKey('more_lists'), isFalse);
  });

  testWidgets('review pictures', skip: review == null, (tester) async {
    tester.view.physicalSize = const Size(2136, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (name, brightness, skin) in [
      ('light', Brightness.light, 'default'),
      ('dark', Brightness.dark, 'default'),
      ('glass', Brightness.dark, 'glass'),
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(brightness),
          home: Builder(
            builder: (context) => RepaintBoundary(
              key: key,
              child: Container(
                color: skin == 'glass'
                    ? const Color(0xFF606C7D)
                    : DashboardTheme.of(context).background,
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Column(
                      spacing: 8,
                      children: [
                        cell(chores, 400, skin: skin),
                        cell(
                          {'layout': 'compact', ...chores},
                          400,
                          height: 56,
                          skin: skin,
                        ),
                      ],
                    ),
                    Column(
                      spacing: 8,
                      children: [
                        cell(
                          {'layout': 'chips', 'entity': 'todo.groceries'},
                          400,
                          skin: skin,
                        ),
                        cell({'layout': 'today'}, 400, skin: skin),
                      ],
                    ),
                    Column(
                      spacing: 8,
                      children: [
                        cell({'layout': 'lists'}, 400, skin: skin),
                        Row(
                          spacing: 8,
                          children: [
                            cell(
                              {'layout': 'count', ...chores},
                              196,
                              height: 120,
                              skin: skin,
                            ),
                            cell(
                              {'layout': 'count', 'entity': 'todo.leo'},
                              196,
                              height: 120,
                              skin: skin,
                            ),
                          ],
                        ),
                      ],
                    ),
                    Column(
                      spacing: 8,
                      children: [
                        cell(many, 400, skin: skin),
                        cell(
                          {
                            'layout': 'chips',
                            'entity': 'todo.groceries',
                            'more_lists': ['todo.chores', 'todo.leo'],
                            'title': 'Family',
                          },
                          400,
                          skin: skin,
                        ),
                        cell(
                          {
                            ...many,
                            'more_lists': ['todo.leo', 'todo.home'],
                          },
                          260,
                          skin: skin,
                        ),
                      ],
                    ),
                    Column(
                      spacing: 8,
                      children: [
                        cell(
                          {...chores, 'items': 6, 'show_completed': true},
                          400,
                          skin: skin,
                        ),
                        cell(
                          {'layout': 'compact', ...chores},
                          196,
                          height: 56,
                          skin: skin,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '$review/cards-$name.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
