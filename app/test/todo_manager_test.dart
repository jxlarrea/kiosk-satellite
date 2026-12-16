import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/ground_control/mine.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/managers/voice/ha_socket.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Home Assistant as the To-do manager sees it: one template that lists
/// the to-do entities and one item subscription per list, each answering
/// at once and again on every change.
class _FakeSocket extends HaSocket {
  _FakeSocket() : super(baseUrl: () => '', token: () => '');

  final lists = <Map<String, Object?>>[
    {'e': 'todo.groceries', 'n': 'Groceries', 's': '2', 'f': 127},
    {'e': 'todo.chores', 'n': 'Chores', 's': '1', 'f': 127},
    {'e': 'todo.leo_s_tasks', 'n': 'Leo\'s tasks', 's': '0', 'f': 7},
  ];
  final items = <String, List<Map<String, Object?>>>{
    'todo.groceries': [
      {'uid': 'g1', 'summary': 'Milk', 'status': 'needs_action'},
      {'uid': 'g2', 'summary': 'Eggs', 'status': 'needs_action'},
      {'uid': 'g3', 'summary': 'Butter', 'status': 'completed'},
    ],
    'todo.chores': [
      {
        'uid': 'c1',
        'summary': 'Recycling',
        'status': 'needs_action',
        'due': '2026-12-14',
      },
    ],
  };
  final templates = <Map<String, Object?>>[];
  final itemSubscriptions = <String>[];
  final listeners = <String, void Function(Map<String, Object?>)>{};
  void Function(Map<String, Object?>)? directory;
  final requests = <Map<String, Object?>>[];
  final ended = <String>[];
  bool down = false;
  bool refuse = false;
  @override
  int connections = 1;

  @override
  bool get connected => !down;

  Map<String, Object?> _result(List<String> people) => {
    'result': jsonEncode({
      'lists': lists,
      'people': [
        for (final p in people) [p, '/api/image/serve/$p/512x512', 'Leo M.'],
      ],
    }),
  };

  void pushLists() =>
      directory?.call(_result((templates.last['variables'] as Map)['people']));

  void pushItems(String entity) =>
      listeners[entity]?.call({'items': items[entity] ?? const []});

  @override
  Future<Future<void> Function()> subscribe(
    Map<String, Object?> command,
    void Function(Map<String, Object?> event) onEvent, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (down) throw StateError('not connected');
    if (command['type'] == 'render_template') {
      templates.add(command);
      directory = onEvent;
      final people = ((command['variables'] as Map)['people'] as List)
          .cast<String>();
      Future.microtask(() => onEvent(_result(people)));
      return () async => ended.add('template');
    }
    final entity = '${command['entity_id']}';
    itemSubscriptions.add(entity);
    listeners[entity] = onEvent;
    Future.microtask(() => pushItems(entity));
    return () async {
      ended.add(entity);
      listeners.remove(entity);
    };
  }

  @override
  Future<Object?> request(
    Map<String, Object?> command, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    requests.add(command);
    if (refuse) throw StateError('refused');
    return null;
  }

  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsManager settings;
  late TodoManager todo;
  late _FakeSocket socket;
  late EventBus bus;
  late CommandRegistry commands;

  Future<void> build({Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues({
      'ks.todo.lists': jsonEncode([
        {'entity': 'todo.leo_s_tasks', 'name': 'Leo', 'person': 'person.leo'},
        {'entity': 'todo.chores'},
      ]),
      ...prefs,
    });
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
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
    socket = _FakeSocket();
    todo = TodoManager(
      bus,
      commands,
      log,
      settings,
      socket: socket,
      clock: () => DateTime(2026, 12, 15, 13),
    );
    await todo.init();
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('nothing reaches Home Assistant until a screen watches', () async {
    await build();
    await settle();
    expect(socket.templates, isEmpty);
    expect(todo.link.value, TodoLink.idle);
    // The saved lists stand alone until then.
    expect(
      [for (final l in todo.lists.value) l.entity],
      ['todo.leo_s_tasks', 'todo.chores'],
    );
  });

  test('every list in Home Assistant shows, the saved ones first', () async {
    await build();
    final view = Object();
    todo.watch(view);
    await settle();
    expect(todo.link.value, TodoLink.live);
    expect(
      [for (final l in todo.lists.value) l.entity],
      ['todo.leo_s_tasks', 'todo.chores', 'todo.groceries'],
    );
    expect(todo.list('todo.leo_s_tasks')!.name, 'Leo');
    expect(todo.list('todo.groceries')!.open, 2);
    expect(socket.itemSubscriptions.toSet(), {
      'todo.leo_s_tasks',
      'todo.chores',
      'todo.groceries',
    });
    expect(todo.items.value['todo.groceries'], hasLength(3));
    // The person's picture comes with the lists, as a full address.
    expect((socket.templates.single['variables'] as Map)['people'], [
      'person.leo',
    ]);
    expect(todo.pictures.value['person.leo'], contains('/api/image/serve/'));
    expect(todo.personNames.value['person.leo'], 'Leo M.');

    // A change in Home Assistant lands at once.
    socket.items['todo.groceries']!.add({
      'uid': 'g4',
      'summary': 'Bread',
      'status': 'needs_action',
    });
    socket.pushItems('todo.groceries');
    expect(todo.items.value['todo.groceries'], hasLength(4));

    // A new list in Home Assistant shows without being added.
    socket.lists.add({'e': 'todo.packing', 'n': 'Packing', 's': '0', 'f': 127});
    socket.pushLists();
    await settle();
    expect(todo.list('todo.packing')!.shown, isTrue);
    expect(socket.itemSubscriptions, contains('todo.packing'));

    todo.unwatch(view);
    await settle();
    expect(todo.link.value, TodoLink.idle);
    expect(socket.ended, containsAll(['template', 'todo.groceries']));
  });

  test('the lists command asks Home Assistant again when nothing is on '
      'screen', () async {
    await build();
    List<String> read(CommandResult? r) => [
      for (final l in (r!.data as Map)['lists'] as List)
        if ((l as Map)['known'] == true) '${l['entity']}',
    ];
    final first = await commands.execute('todoLists', const {});
    expect(read(first), isNot(contains('todo.shopping_list')));
    // Nothing follows the lists any more.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(todo.link.value, TodoLink.idle);
    // A list made in Home Assistant and one removed while nothing on the
    // kiosk follows the lists.
    socket.lists
      ..add({
        'e': 'todo.shopping_list',
        'n': 'Shopping List',
        's': '0',
        'f': 127,
      })
      ..removeWhere((l) => l['e'] == 'todo.groceries');
    final second = await commands.execute('todoLists', const {});
    expect(read(second), contains('todo.shopping_list'));
    expect(read(second), isNot(contains('todo.groceries')));
    expect(socket.templates, hasLength(2));
  });

  test('a card watches its own list and Settings none', () async {
    await build();
    final settingsPage = Object(), card = Object();
    todo.watch(settingsPage, entities: const {});
    await settle();
    expect(socket.templates, hasLength(1));
    expect(socket.itemSubscriptions, isEmpty);
    todo.watch(card, entities: {'todo.chores'});
    await settle();
    expect(socket.itemSubscriptions, ['todo.chores']);
    todo.unwatch(card);
    await settle();
    expect(socket.ended, ['todo.chores']);
    expect(todo.items.value, isEmpty);
    expect(todo.link.value, TodoLink.live);
  });

  test('a list hidden on this kiosk or switched off is not drawn', () async {
    await build(
      prefs: {
        'ks.todo.hidden': jsonEncode(['todo.groceries']),
      },
    );
    todo.watch(Object());
    await settle();
    expect(
      [for (final l in todo.shown) l.entity],
      ['todo.leo_s_tasks', 'todo.chores'],
    );
    expect(socket.itemSubscriptions, isNot(contains('todo.groceries')));
    await todo.setHidden('todo.groceries', false);
    await settle();
    expect(socket.itemSubscriptions, contains('todo.groceries'));
    expect(jsonDecode(settings.get(defs.todoHidden)), isEmpty);

    // Settings' switch goes to every kiosk with the list.
    await todo.saveLists([
      for (final s in todo.settingsOrder)
        s.entity == 'todo.chores' ? s.copyWith(on: false) : s,
    ]);
    await settle();
    expect(todo.list('todo.chores')!.shown, isFalse);
    expect(socket.ended, contains('todo.chores'));
    expect(decodeTodoSources(settings.get(defs.todoLists)), hasLength(3));
  });

  test('checking off answers at once and goes back when refused', () async {
    await build();
    todo.watch(Object());
    await settle();
    final milk = todo.items.value['todo.groceries']!.first;
    final done = todo.setDone('todo.groceries', milk, true);
    expect(todo.items.value['todo.groceries']!.first.done, isTrue);
    await done;
    expect(socket.requests.single, {
      'type': 'call_service',
      'domain': 'todo',
      'service': 'update_item',
      'target': {'entity_id': 'todo.groceries'},
      'service_data': {'item': 'g1', 'status': 'completed'},
    });

    socket.refuse = true;
    await expectLater(
      todo.setDone(
        'todo.groceries',
        todo.items.value['todo.groceries']![1],
        true,
      ),
      throwsStateError,
    );
    expect(todo.items.value['todo.groceries']![1].done, isFalse);
  });

  test('adding, editing, moving and removing send what changed', () async {
    await build();
    todo.watch(Object());
    await settle();
    await todo.addItem(
      'todo.chores',
      ' Feed Biscuit ',
      at: DateTime(2026, 12, 15, 18),
    );
    expect(socket.requests.last['service'], 'add_item');
    expect(socket.requests.last['service_data'], {
      'item': 'Feed Biscuit',
      'due_datetime': '2026-12-15 18:00:00',
    });

    final item = todo.items.value['todo.chores']!.single;
    socket.requests.clear();
    // Nothing changed: nothing is sent.
    await todo.updateItem(
      'todo.chores',
      item,
      summary: item.summary,
      description: '',
      due: item.due,
    );
    expect(socket.requests, isEmpty);
    await todo.updateItem(
      'todo.chores',
      item,
      summary: 'Take out the recycling',
      description: 'Blue bin',
    );
    expect(socket.requests.single['service_data'], {
      'item': 'c1',
      'rename': 'Take out the recycling',
      'description': 'Blue bin',
      'due_date': null,
    });

    final groceries = todo.items.value['todo.groceries']!;
    await todo.moveItem('todo.groceries', groceries[1], null);
    expect(
      [for (final i in todo.items.value['todo.groceries']!) i.uid],
      ['g2', 'g1', 'g3'],
    );
    expect(socket.requests.last, {
      'type': 'todo/item/move',
      'entity_id': 'todo.groceries',
      'uid': 'g2',
    });
    await todo.moveItem('todo.groceries', groceries[1], groceries[0]);
    expect(socket.requests.last['previous_uid'], 'g1');

    await todo.removeItem('todo.groceries', groceries[2]);
    expect(socket.requests.last['service_data'], {
      'item': ['g3'],
    });
    expect(todo.items.value['todo.groceries'], hasLength(2));
    await todo.clearCompleted('todo.groceries');
    expect(socket.requests.last['service'], 'remove_completed_items');
  });

  test('an unreachable Home Assistant keeps the last items', () async {
    await build();
    todo.watch(Object());
    await settle();
    expect(todo.items.value['todo.groceries'], hasLength(3));
    socket.down = true;
    todo.watch(Object(), entities: {'todo.chores'});
    await settle();
    // A forced sync, as the link check makes one.
    await settings.set(defs.haToken, 'changed');
    await settle();
    expect(todo.link.value, TodoLink.offline);
    expect(todo.items.value['todo.groceries'], hasLength(3));
    socket.down = false;
    socket.connections++;
    await settings.set(defs.haToken, 'again');
    await settle();
    expect(todo.link.value, TodoLink.live);
  });

  test('a person\'s list is Ground Control\'s, then their person\'s, then '
      'the one with their name', () async {
    await build();
    todo.watch(Object());
    await settle();
    expect(
      todo
          .listFor(
            const Speaking(
              id: 'p1',
              name: 'Leo',
              things: {'todo_list': 'todo.chores', 'person': 'person.leo'},
            ),
          )!
          .entity,
      'todo.chores',
    );
    expect(
      todo
          .listFor(
            const Speaking(
              id: 'p1',
              name: 'Leonard',
              things: {'person': 'person.leo'},
            ),
          )!
          .entity,
      'todo.leo_s_tasks',
    );
    expect(
      todo.listFor(const Speaking(id: 'p2', name: 'chores'))!.entity,
      'todo.chores',
    );
    expect(todo.listFor(const Speaking(id: 'p3', name: 'Mia')), isNull);
  });

  test('the view opens where it was asked to, or on Open on', () async {
    await build();
    todo.watch(Object());
    await settle();
    expect(todo.startList(), todoSmartToday);
    await settings.set(defs.todoOpenOn, 'first');
    expect(todo.startList(), 'todo.leo_s_tasks');
    await settings.set(defs.todoOpenOn, 'last');
    todo.remember('todo.groceries');
    await settle();
    expect(todo.startList(), 'todo.groceries');
    await commands.execute('openTodo', {'list': 'todo.chores'});
    expect(todo.visible.value, isTrue);
    expect(todo.startList(), 'todo.chores');
    await commands.execute('openTodo', {'list': 'upcoming'});
    expect(todo.startList(), todoSmartUpcoming);
    expect(todo.reopened.value, 1);
    bus.publish(const ScreensaverStateChanged(active: true));
    await settle();
    expect(todo.visible.value, isFalse);
    final status =
        (await commands.execute('todoStatus', const {}))!.data as Map;
    expect((status['lists'] as List).first['entity'], 'todo.leo_s_tasks');
    expect(status['link'], 'live');
  });

  test('identical item and directory echoes do not notify again', () async {
    await build();
    todo.watch(Object());
    await settle();
    var itemNotifications = 0;
    var listNotifications = 0;
    todo.items.addListener(() => itemNotifications++);
    todo.lists.addListener(() => listNotifications++);

    final milk = todo.items.value['todo.groceries']!.first;
    await todo.setDone('todo.groceries', milk, true);
    expect(itemNotifications, 1);

    // Home Assistant echoes the same completed state back on the subscription.
    socket.items['todo.groceries']![0] = {
      'uid': 'g1',
      'summary': 'Milk',
      'status': 'completed',
    };
    socket.pushItems('todo.groceries');
    expect(itemNotifications, 1);

    // Repeating an unchanged directory result notifies neither directory nor lists.
    socket.pushLists();
    expect(listNotifications, 0);
  });
}
