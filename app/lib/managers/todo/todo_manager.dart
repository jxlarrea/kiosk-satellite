import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../analytics/usage_counters.dart';
import '../calendar/calendar_model.dart' show decodeHidden;
import '../ground_control/mine.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../voice/ha_socket.dart';
import '../voice/voice_requests_manager.dart' show normalizeKioskName;
import 'todo_model.dart';

/// How the lists reach the kiosk right now.
enum TodoLink {
  /// Nothing on screen needs them.
  idle,

  /// Home Assistant pushes every change.
  live,

  /// Home Assistant is not reachable. The last items stay on screen.
  offline,
}

/// The names of the two lists the view makes from every list's dates.
const todoSmartToday = 'today';
const todoSmartUpcoming = 'upcoming';

/// Home Assistant's to-do lists, as a full screen view and a dashboard
/// card show them.
///
/// Every to-do list Home Assistant has shows without being added. What
/// Settings > To-do changed about one (its name, color, icon, person and
/// switch) lives in `todo.lists`, which also keeps their order. The lists
/// hidden on this kiosk live in `todo.hidden`.
///
/// The screens say which lists they draw through [watch], and only while
/// one does is there a subscription to Home Assistant: one template that
/// follows the lists themselves (names, open counts, what each allows and
/// the people's pictures) and one `todo/item/subscribe` for each list
/// drawn.
class TodoManager extends Manager {
  TodoManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    HaSocket? socket,
    DateTime Function()? clock,
    this.checkEvery = const Duration(seconds: 20),
    this.closeAfter = const Duration(seconds: 60),
    this.away = defs.recognitionArrivalAway,
  }) : _clock = clock ?? DateTime.now,
       _socket =
           socket ??
           HaSocket(
             baseUrl: () => _settings.get(defs.haUrl),
             token: () => _settings.get(defs.haToken),
           );

  final SettingsManager _settings;
  final DateTime Function() _clock;
  final HaSocket _socket;

  /// How often a live link checks it still is one.
  final Duration checkEvery;

  /// The socket stays open this long after the last screen let go, so
  /// opening the view again is instant.
  final Duration closeAfter;

  /// Someone recognized at the kiosk counts until they have been out of
  /// view this long.
  final Duration away;

  /// The full screen view is up.
  final visible = ValueNotifier<bool>(false);

  /// True while Compass shows this as the view in hand, so Compass decides
  /// when it goes and the view's own idle close stands down.
  final compassView = ValueNotifier<bool>(false);

  /// Set by [open] just before [visible] goes true: the list the view
  /// starts on ([todoSmartToday], [todoSmartUpcoming] or an entity), or
  /// null for Settings' Open on.
  String? opening;

  /// Counts the opens that found the view already up, so the open one
  /// takes the new [opening].
  final reopened = ValueNotifier<int>(0);

  /// What Settings changed about the lists, in order.
  final sources = ValueNotifier<List<TodoSource>>(const []);
  final hidden = ValueNotifier<Set<String>>(const {});

  /// Home Assistant's to-do lists, null until it answered once.
  final directory = ValueNotifier<List<TodoDirectoryEntry>?>(null);

  /// Every list, Settings' choices over Home Assistant's, in order.
  final lists = ValueNotifier<List<TodoList>>(const []);

  /// The items of each list that is being watched.
  final items = ValueNotifier<Map<String, List<TodoItem>>>(const {});
  final link = ValueNotifier<TodoLink>(TodoLink.idle);

  /// Each person's picture, as a full URL on Home Assistant.
  final pictures = ValueNotifier<Map<String, String>>(const {});

  /// Each person's name in Home Assistant.
  final personNames = ValueNotifier<Map<String, String>>(const {});

  /// What Ground Control keeps for a person by their id, set by the
  /// composition root from the people it sends.
  Map<String, String> Function(String id) personThings = _noThings;
  static Map<String, String> _noThings(String _) => const {};

  /// Personal to-do list of the currently active Kiosk Satellite user when
  /// set, used when opening To-do while no camera face focus is active.
  String? Function()? activeUserTodoList;

  /// Optional privacy filter checking whether a to-do list is visible to the
  /// currently active user on this kiosk.
  bool Function(TodoList list)? visibleToActiveUser;

  /// The list of the person Face Recognition names at the kiosk, while
  /// Settings > To-do > Focus on who is at the kiosk is on.
  final focus = ValueNotifier<String?>(null);

  final _subs = <StreamSubscription<Object?>>[];
  final _holders = <Object, Set<String>?>{};
  final _itemEnds = <String, Future<void> Function()>{};
  Future<void> Function()? _directoryEnd;
  String _directoryKey = '';
  int _subscribedOn = -1;
  int _generation = 0;
  bool _syncing = false;
  bool _syncAgain = false;
  bool _scheduled = false;
  bool _forceNext = false;
  Timer? _check;
  Timer? _close;
  DateTime? _updatedAt;
  ({String id, String name})? _atKiosk;

  /// How many times Home Assistant has given the lists, so a read can
  /// tell a fresh answer from the one before it.
  int _directoryReads = 0;
  final _readWaiters = <Completer<void>>[];
  Timer? _leaving;

  static final _trailingSlashes = RegExp(r'/+$');

  @override
  String get name => 'todo';

  /// The lists this kiosk shows to the active user, in order.
  List<TodoList> get shown => [
    for (final l in lists.value)
      if (l.shown && (visibleToActiveUser?.call(l) ?? true)) l,
  ];

  TodoList? list(String entity) {
    for (final l in lists.value) {
      if (l.entity == entity) return l;
    }
    return null;
  }

  /// Optional resolver supplying a to-do list's Home Assistant `person.*` link
  /// from Users & Roles.
  String Function(String entity, {String storedPerson})? resolvePerson;

  /// Optional per-role overrides for adding/editing and deleting items.
  bool Function()? allowEditOverride;
  bool Function()? allowDeleteOverride;

  bool get allowEdit =>
      allowEditOverride?.call() ?? _settings.get(defs.todoAllowEdit);
  bool get allowDelete =>
      allowDeleteOverride?.call() ?? _settings.get(defs.todoAllowDelete);

  @override
  Future<void> init() async {
    sources.value = decodeTodoSources(_settings.get(defs.todoLists));
    hidden.value = decodeHidden(_settings.get(defs.todoHidden));
    _resolve();
    _registerCommands();
    _subs
      ..add(
        bus.on<SettingChanged>().listen((e) {
          if (e.key == defs.todoLists.key) {
            sources.value = decodeTodoSources(_settings.get(defs.todoLists));
            _resolve();
            _requestSync();
            return;
          }
          if (e.key == defs.todoHidden.key) {
            hidden.value = decodeHidden(_settings.get(defs.todoHidden));
            _resolve();
            _requestSync();
            return;
          }
          if (e.key == defs.haUrl.key || e.key == defs.haToken.key) {
            unawaited(_socket.close());
            _requestSync(force: true);
            return;
          }
          if (e.key == defs.todoFaceFocus.key ||
              e.key.startsWith('vision_match.') ||
              e.key.startsWith('ground_control.') ||
              e.key.startsWith('camera.')) {
            _refreshFocus();
          }
        }),
      )
      ..add(bus.on<FaceInViewChanged>().listen(_onFace))
      ..add(
        bus.on<ActiveUserChanged>().listen((_) => _onUserVisibilityChanged()),
      )
      ..add(
        bus.on<UsersDirectoryChanged>().listen(
          (_) => _onUserVisibilityChanged(),
        ),
      )
      ..add(
        // An abandoned view gives way to the screensaver, as the calendar
        // does. A Compass view stays under it.
        bus.on<ScreensaverStateChanged>().listen((e) {
          if (e.active && !compassView.value) visible.value = false;
        }),
      );
  }

  @override
  Future<void> dispose() async {
    _check?.cancel();
    _close?.cancel();
    _leaving?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    await _endAll();
    await _socket.close();
    for (final waiter in _readWaiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _readWaiters.clear();
    visible.dispose();
    compassView.dispose();
    reopened.dispose();
    sources.dispose();
    hidden.dispose();
    directory.dispose();
    lists.dispose();
    items.dispose();
    link.dispose();
    pictures.dispose();
    personNames.dispose();
    focus.dispose();
  }

  void _resolve() {
    final resolve = resolvePerson;
    final effectiveSources = resolve == null
        ? sources.value
        : [
            for (final s in sources.value)
              s.copyWith(person: resolve(s.entity, storedPerson: s.person)),
          ];
    final next = resolveTodoLists(
      effectiveSources,
      directory.value,
      hidden.value,
    );
    if (!listEquals(next, lists.value)) lists.value = next;
    _refreshFocus();
  }

  void _onUserVisibilityChanged() {
    _resolve();
    _refreshFocus();
    items.value = {...items.value};
    if (_holders.isNotEmpty) _requestSync();
  }

  // ── What the screens draw ─────────────────────────────────────────────

  /// [holder] draws [entities], or every list this kiosk shows when null.
  /// An empty set follows the lists themselves with none of their items,
  /// which is what Settings needs.
  void watch(Object holder, {Set<String>? entities}) {
    if (_holders.containsKey(holder) &&
        setEquals(_holders[holder], entities) &&
        (_holders[holder] == null) == (entities == null)) {
      return;
    }
    _holders[holder] = entities;
    _requestSync();
  }

  /// [holder] stopped drawing.
  void unwatch(Object holder) {
    if (_holders.containsKey(holder)) {
      _holders.remove(holder);
      _requestSync();
    }
  }

  /// The lists read from Home Assistant now, for a caller that draws
  /// nothing: the ones already here when Home Assistant does not answer.
  Future<List<TodoList>> readLists() async {
    // The lists are followed right now: what is here is current.
    // Otherwise the lists here are from the last time something followed
    // them, and Home Assistant may have made or removed one since.
    final followed = _directoryEnd != null && link.value == TodoLink.live;
    if (followed) return lists.value;
    final seen = _directoryReads;
    final holder = Object();
    watch(holder, entities: const {});
    try {
      if (_directoryReads == seen && link.value != TodoLink.offline) {
        final waiter = Completer<void>();
        _readWaiters.add(waiter);
        void onLink() {
          if (link.value == TodoLink.offline && !waiter.isCompleted) {
            waiter.complete();
          }
        }

        link.addListener(onLink);
        try {
          await waiter.future.timeout(
            const Duration(seconds: 8),
            onTimeout: () {},
          );
        } finally {
          link.removeListener(onLink);
          _readWaiters.remove(waiter);
        }
      }
    } finally {
      unwatch(holder);
    }
    return lists.value;
  }

  /// When the items last arrived, for the banner while Home Assistant is
  /// unreachable.
  DateTime? get updatedAt => _updatedAt;

  Future<void> open({String? list}) async {
    await commands.execute('screenOn', const {});
    await commands.execute('bringToFront', const {});
    await commands.execute('stopScreensaver', const {});
    unawaited(UsageCounters.bump(_settings, 'todo_opens'));
    opening = list;
    if (visible.value) reopened.value++;
    visible.value = true;
  }

  /// The list the view starts on: the one asked for, the person at the
  /// kiosk's, or Settings' Open on. The lists in the Calendar view start
  /// [fresh], with no list asked for, and keep to [among], their own pick.
  String startList({bool fresh = false, List<TodoList>? among}) {
    final asked = fresh ? null : opening;
    final here = among ?? shown;
    bool has(String? entity) =>
        entity != null && here.any((l) => l.entity == entity);
    if (asked == todoSmartToday || asked == todoSmartUpcoming) return asked!;
    if (has(asked)) return asked!;
    if (asked == null && has(focus.value)) return focus.value!;
    final activeTodo = activeUserTodoList?.call();
    if (asked == null && has(activeTodo)) return activeTodo!;
    switch (_settings.get(defs.todoOpenOn)) {
      case 'first':
        if (here.isNotEmpty) return here.first.entity;
      case 'last':
        final last = _settings.get(defs.todoLastList);
        if (last == todoSmartUpcoming) return last;
        if (has(last)) return last;
    }
    return todoSmartToday;
  }

  /// Remembers the list in hand for Open on's "The list open last".
  void remember(String list) {
    if (_settings.get(defs.todoLastList) != list) {
      unawaited(_settings.set(defs.todoLastList, list));
    }
  }

  /// Stands in for Home Assistant in a widget test: the lists it has and
  /// their items, as if a live link had brought them.
  @visibleForTesting
  void feed({
    required List<TodoDirectoryEntry> lists,
    Map<String, List<TodoItem>> items = const {},
    TodoLink link = TodoLink.live,
    Map<String, String> pictures = const {},
    Map<String, String> personNames = const {},
  }) {
    directory.value = lists;
    this.pictures.value = pictures;
    this.personNames.value = personNames;
    _resolve();
    this.items.value = items;
    _subscribedOn = _socket.connections;
    this.link.value = link;
  }

  // ── Settings ──────────────────────────────────────────────────────────

  /// Every list as Settings saves it, in [order]: what was changed about
  /// each and nothing else.
  Future<void> saveLists(List<TodoSource> order) {
    sources.value = order;
    _resolve();
    return _settings.set(defs.todoLists, encodeTodoSources(order));
  }

  /// The lists as Settings draws them: every one, in order, as a source.
  List<TodoSource> get settingsOrder {
    final saved = {for (final s in sources.value) s.entity: s};
    return [
      for (final l in lists.value)
        saved[l.entity] ?? TodoSource(entity: l.entity),
    ];
  }

  /// Hide or show one list on this kiosk.
  Future<void> setHidden(String entity, bool hide) async {
    final next = {...hidden.value};
    if (hide) {
      next.add(entity);
    } else {
      next.remove(entity);
    }
    hidden.value = next;
    _resolve();
    await _settings.set(defs.todoHidden, jsonEncode(next.toList()));
  }

  // ── People ────────────────────────────────────────────────────────────

  /// The list of [person]: the one Ground Control has for them, the one
  /// set for their Home Assistant person or the one with their name.
  /// Voice's "my list" and the face at the kiosk find the same one. The
  /// face looks among the lists this kiosk shows. A voice asks with
  /// [everywhere], since a list hidden on this kiosk still takes an item.
  TodoList? listFor(Speaking person, {bool everywhere = false}) {
    final entity = person.things['todo_list'];
    final ha = person.things['person'];
    final word = normalizeKioskName(person.name);
    final here = everywhere
        ? [
            for (final l in lists.value)
              if (l.on && l.known) l,
          ]
        : shown;
    for (final match in <bool Function(TodoList)>[
      (l) => entity != null && l.entity == entity,
      (l) => ha != null && ha.isNotEmpty && l.person == ha,
      (l) => word.isNotEmpty && normalizeKioskName(l.name) == word,
    ]) {
      for (final l in here) {
        if (match(l)) return l;
      }
    }
    return null;
  }

  /// The person [focus] is for, for the action card.
  ({String id, String name})? get focusPerson =>
      focus.value == null ? null : _atKiosk;

  void _onFace(FaceInViewChanged e) {
    final id = e.id;
    if (id != null) {
      _leaving?.cancel();
      _leaving = null;
      _atKiosk = (id: id, name: e.name);
    } else if (_atKiosk != null && _leaving == null) {
      _leaving = Timer(away, () {
        _leaving = null;
        _atKiosk = null;
        _refreshFocus();
      });
    }
    _refreshFocus();
  }

  void _refreshFocus() {
    final who = _atKiosk;
    final on =
        _settings.visible(defs.todoFaceFocus) &&
        _settings.get(defs.todoFaceFocus);
    focus.value = who == null || !on
        ? null
        : listFor(
            Speaking(id: who.id, name: who.name, things: personThings(who.id)),
          )?.entity;
  }

  // ── Changing items ────────────────────────────────────────────────────

  Future<void> addItem(
    String entity,
    String summary, {
    DateTime? due,
    DateTime? at,
    String description = '',
  }) async {
    await _service(entity, 'add_item', {
      'item': summary.trim(),
      if (at != null)
        'due_datetime': _stamp(at)
      else if (due != null)
        'due_date': _day(due),
      if (description.trim().isNotEmpty) 'description': description.trim(),
    });
    unawaited(UsageCounters.bump(_settings, 'todo_adds'));
  }

  /// Checks [item] off or opens it again. The row answers at once and
  /// Home Assistant's list follows.
  Future<void> setDone(String entity, TodoItem item, bool done) async {
    _patch(
      entity,
      (list) => [
        for (final i in list) i.uid == item.uid ? i.copyWith(done: done) : i,
      ],
    );
    try {
      await _service(entity, 'update_item', {
        'item': item.uid,
        'status': done ? 'completed' : 'needs_action',
      });
      if (done) unawaited(UsageCounters.bump(_settings, 'todo_checks'));
    } catch (_) {
      _patch(
        entity,
        (list) => [
          for (final i in list) i.uid == item.uid ? i.copyWith(done: !done) : i,
        ],
      );
      rethrow;
    }
  }

  /// Saves the editor's fields. A null [due] takes the date away.
  Future<void> updateItem(
    String entity,
    TodoItem item, {
    required String summary,
    required String description,
    DateTime? due,
    DateTime? at,
  }) {
    final l = list(entity);
    final data = <String, Object?>{'item': item.uid};
    if (summary.trim().isNotEmpty && summary.trim() != item.summary) {
      data['rename'] = summary.trim();
    }
    if (description.trim() != item.description &&
        (l == null || l.allows(TodoFeature.description))) {
      data['description'] = description.trim().isEmpty
          ? null
          : description.trim();
    }
    if (due != item.due || at != item.at) {
      if (at != null) {
        data['due_datetime'] = _stamp(at);
      } else {
        data['due_date'] = due == null ? null : _day(due);
      }
    }
    if (data.length == 1) return Future.value();
    return _service(entity, 'update_item', data);
  }

  Future<void> removeItem(String entity, TodoItem item) async {
    final before = items.value[entity];
    _patch(
      entity,
      (list) => [
        for (final i in list)
          if (i.uid != item.uid) i,
      ],
    );
    try {
      await _service(entity, 'remove_item', {
        'item': [item.uid],
      });
    } catch (_) {
      if (before != null) _patch(entity, (_) => before);
      rethrow;
    }
  }

  Future<void> clearCompleted(String entity) =>
      _service(entity, 'remove_completed_items', const {});

  /// Moves [item] to stand after [after], or first when it is null.
  Future<void> moveItem(String entity, TodoItem item, TodoItem? after) async {
    final before = items.value[entity];
    _patch(entity, (list) {
      final rest = [
        for (final i in list)
          if (i.uid != item.uid) i,
      ];
      final at = after == null
          ? 0
          : rest.indexWhere((i) => i.uid == after.uid) + 1;
      return [...rest.take(at), item, ...rest.skip(at)];
    });
    try {
      await _write({
        'type': 'todo/item/move',
        'entity_id': entity,
        'uid': item.uid,
        'previous_uid': ?after?.uid,
      });
    } catch (_) {
      if (before != null) _patch(entity, (_) => before);
      rethrow;
    }
  }

  void _patch(String entity, List<TodoItem> Function(List<TodoItem>) change) {
    final current = items.value[entity];
    if (current == null) return;
    items.value = {...items.value, entity: change(current)};
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

  /// A local time as Home Assistant's service reads it, in its own zone's
  /// wall clock: the kiosk and Home Assistant share a home.
  static String _stamp(DateTime t) =>
      '${_day(t)} ${_two(t.hour)}:${_two(t.minute)}:00';

  Future<void> _service(
    String entity,
    String service,
    Map<String, Object?> data,
  ) => _write({
    'type': 'call_service',
    'domain': 'todo',
    'service': service,
    'target': {'entity_id': entity},
    'service_data': data,
  });

  Future<void> _write(Map<String, Object?> message) async {
    try {
      await _socket.request(message, timeout: const Duration(seconds: 20));
    } finally {
      if (_holders.isEmpty) {
        // Nothing on screen holds the socket open: close it as a screen
        // letting go would.
        _close?.cancel();
        _close = Timer(closeAfter, () {
          _close = null;
          if (_holders.isEmpty) unawaited(_socket.close());
        });
      }
    }
  }

  // ── Home Assistant ────────────────────────────────────────────────────

  /// Screens watch from build and let go from dispose, so the work waits
  /// for a microtask and every request in the same frame lands as one.
  void _requestSync({bool force = false}) {
    if (force) _forceNext = true;
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_syncing) {
        _syncAgain = true;
        return;
      }
      unawaited(_sync());
    });
  }

  /// The lists whose items some holder draws.
  Set<String> get _wanted {
    final out = <String>{};
    for (final entities in _holders.values) {
      if (entities == null) {
        out.addAll([for (final l in shown) l.entity]);
      } else {
        out.addAll(entities);
      }
    }
    // A list Home Assistant no longer has cannot be subscribed to.
    final known = directory.value;
    if (known != null) {
      final ids = {for (final d in known) d.entity};
      out.removeWhere((e) => !ids.contains(e));
    }
    return out;
  }

  Future<void> _sync() async {
    _syncing = true;
    try {
      do {
        _syncAgain = false;
        if (_holders.isEmpty) {
          _letGo();
          continue;
        }
        _close?.cancel();
        _close = null;
        final force = _forceNext;
        _forceNext = false;
        final dropped =
            link.value == TodoLink.offline ||
            (link.value == TodoLink.live &&
                (!_socket.connected || _socket.connections != _subscribedOn));
        if (force || dropped || link.value == TodoLink.idle) {
          await _subscribeAll();
        } else {
          await _reconcile(_generation);
        }
      } while (_syncAgain);
    } finally {
      _syncing = false;
    }
  }

  /// Nothing needs the lists: end the subscriptions now, the socket a
  /// little later.
  void _letGo() {
    _check?.cancel();
    _check = null;
    _generation++;
    unawaited(_endAll());
    if (link.value != TodoLink.idle) link.value = TodoLink.idle;
    _close ??= Timer(closeAfter, () {
      _close = null;
      if (_holders.isEmpty) unawaited(_socket.close());
    });
  }

  Future<void> _endAll() async {
    final ends = [..._itemEnds.values, ?_directoryEnd];
    _itemEnds.clear();
    _directoryEnd = null;
    _directoryKey = '';
    for (final end in ends) {
      await end();
    }
  }

  /// The people whose pictures the lists wear.
  List<String> get _people => {
    for (final l in lists.value)
      if (l.person.isNotEmpty) l.person,
    for (final s in sources.value)
      if (s.person.isNotEmpty) s.person,
  }.toList()..sort();

  static const _template =
      "{% set ns = namespace(l=[], p=[]) %}"
      "{% for s in states.todo %}"
      "{% set ns.l = ns.l + [{'e': s.entity_id, 'n': s.name, 's': s.state, "
      "'f': s.attributes.supported_features | default(0)}] %}"
      "{% endfor %}"
      "{% for p in people %}"
      "{% set ns.p = ns.p + [[p, state_attr(p, 'entity_picture') or '', "
      "state_attr(p, 'friendly_name') or '']] %}"
      "{% endfor %}"
      "{{ {'lists': ns.l, 'people': ns.p} | to_json }}";

  Future<void> _subscribeAll() async {
    final generation = ++_generation;
    await _endAll();
    try {
      await _subscribeDirectory(generation);
    } catch (e) {
      if (generation != _generation) return;
      log.warn(name, 'reading the to-do lists failed: $e');
      link.value = TodoLink.offline;
      _watchLink();
      return;
    }
    if (generation != _generation) return;
    _subscribedOn = _socket.connections;
    link.value = TodoLink.live;
    await _reconcile(generation);
    _watchLink();
  }

  void _watchLink() {
    _check?.cancel();
    _check = Timer.periodic(checkEvery, (_) => _checkLink());
  }

  Future<void> _subscribeDirectory(int generation) async {
    final people = _people;
    final first = Completer<void>();
    final end = await _socket.subscribe(
      {
        'type': 'render_template',
        'template': _template,
        'variables': {'people': people},
      },
      (event) {
        if (generation != _generation) return;
        _onDirectory(event['result'], live: first.isCompleted);
        if (!first.isCompleted) first.complete();
      },
    );
    if (generation != _generation) {
      await end();
      return;
    }
    _directoryEnd = end;
    _directoryKey = people.join(',');
    // The first result is what says which lists there are to subscribe to.
    await first.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw TimeoutException('no answer for the to-do lists'),
    );
  }

  void _onDirectory(Object? raw, {bool live = true}) {
    Object? data = raw;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        return;
      }
    }
    if (data is! Map) return;
    _directoryReads++;
    for (final waiter in _readWaiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _readWaiters.clear();
    final rawLists = data['lists'];
    final nextDirectory = [
      if (rawLists is List)
        for (final item in rawLists) ?TodoDirectoryEntry.fromJson(item),
    ];
    final prevDirectory = directory.value;
    final entitiesChanged =
        prevDirectory == null ||
        prevDirectory.length != nextDirectory.length ||
        !setEquals(
          {for (final d in prevDirectory) d.entity},
          {for (final d in nextDirectory) d.entity},
        );
    if (prevDirectory == null || !listEquals(nextDirectory, prevDirectory)) {
      directory.value = nextDirectory;
    }
    final rawPeople = data['people'];
    final found = <String, String>{};
    final names = <String, String>{};
    if (rawPeople is List) {
      for (final entry in rawPeople) {
        if (entry is! List || entry.length < 2) continue;
        if ('${entry[1]}'.isNotEmpty) {
          found['${entry[0]}'] = _absolute('${entry[1]}');
        }
        if (entry.length > 2 && '${entry[2]}'.isNotEmpty) {
          names['${entry[0]}'] = '${entry[2]}';
        }
      }
    }
    if (!mapEquals(found, pictures.value)) pictures.value = found;
    if (!mapEquals(names, personNames.value)) personNames.value = names;
    _resolve();
    // Only reconcile item subscriptions when a list actually came or went.
    if (live && entitiesChanged) _requestSync();
  }

  /// Starts the item subscriptions that are wanted and ends the others.
  Future<void> _reconcile(int generation) async {
    if (_directoryEnd != null && _directoryKey != _people.join(',')) {
      // Someone was linked to a list: the template has to name them.
      final old = _directoryEnd;
      _directoryEnd = null;
      await old?.call();
      try {
        await _subscribeDirectory(generation);
      } catch (e) {
        log.warn(name, 'reading the people failed: $e');
      }
      if (generation != _generation) return;
    }
    final wanted = _wanted;
    for (final entity in [..._itemEnds.keys]) {
      if (!wanted.contains(entity)) {
        final end = _itemEnds.remove(entity);
        await end?.call();
      }
    }
    if (generation != _generation) return;
    final gone = items.value.keys.where((e) => !wanted.contains(e)).toList();
    if (gone.isNotEmpty) {
      items.value = {
        for (final e in items.value.entries)
          if (wanted.contains(e.key)) e.key: e.value,
      };
    }
    for (final entity in wanted) {
      if (_itemEnds.containsKey(entity)) continue;
      try {
        final end = await _socket.subscribe({
          'type': 'todo/item/subscribe',
          'entity_id': entity,
        }, (event) => _onItems(generation, entity, event['items']));
        if (generation != _generation) {
          await end();
          return;
        }
        _itemEnds[entity] = end;
      } catch (e) {
        if (generation != _generation) return;
        if (!_socket.connected) {
          log.warn(name, 'subscribing to $entity failed: $e');
          link.value = TodoLink.offline;
          return;
        }
        // The list itself refused: the others still load.
        log.warn(name, '$entity could not be read: $e');
      }
    }
  }

  void _onItems(int generation, String entity, Object? raw) {
    if (generation != _generation) return;
    _updatedAt = _clock();
    final next = [
      if (raw is List)
        for (final item in raw) ?parseHaTodoItem(item),
    ];
    if (listEquals(items.value[entity], next)) return;
    items.value = {...items.value, entity: next};
  }

  /// A dropped socket ends its subscriptions without a word: notice and
  /// subscribe again.
  void _checkLink() {
    if (_holders.isEmpty || _syncing) return;
    final dropped =
        link.value == TodoLink.offline ||
        (link.value == TodoLink.live &&
            (!_socket.connected || _socket.connections != _subscribedOn));
    if (dropped) _requestSync(force: true);
  }

  String _absolute(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final base = _settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(_trailingSlashes, '');
    return '$base${path.startsWith('/') ? '' : '/'}$path';
  }

  /// A person's picture as Home Assistant serves it, for the remote admin:
  /// its browser may not reach Home Assistant, and has no token for it.
  Future<({String type, List<int> bytes})?> _readPicture(String person) async {
    final url = pictures.value[person];
    if (url == null) return null;
    final base = _absolute('');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(Uri.parse(url));
      // The token goes to Home Assistant and nowhere else.
      if (url.startsWith(base)) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${_settings.get(defs.haToken)}',
        );
      }
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > 600 * 1024) return null;
      }
      return (
        type: response.headers.contentType?.mimeType ?? 'image/jpeg',
        bytes: bytes,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  // ── Commands ──────────────────────────────────────────────────────────

  Map<String, Object?> status() {
    final now = _clock();
    final names = {
      for (final d in directory.value ?? const <TodoDirectoryEntry>[])
        if (d.name.isNotEmpty) d.entity: d.name,
    };
    return {
      'visible': visible.value,
      'link': link.value.name,
      'updatedAt': _updatedAt?.toIso8601String(),
      'focus': focus.value,
      'lists': [
        for (final l in lists.value)
          {
            'entity': l.entity,
            'name': l.name,
            // Home Assistant's own name, which a list with no name of its
            // own in Settings reads.
            'haName': ?names[l.entity],
            'color': l.color,
            if (l.icon.isNotEmpty) 'icon': l.icon,
            if (l.person.isNotEmpty) ...{
              'person': l.person,
              'personName': ?personNames.value[l.person],
              // Read with todoPicture.
              'picture': pictures.value.containsKey(l.person),
            },
            'on': l.on,
            'hidden': l.hiddenHere,
            'known': l.known,
            'features': l.features,
            'open': ?l.open,
            if (items.value[l.entity] case final loaded?) ...{
              'overdue': todoCounts(loaded, now).overdue,
              'items': loaded.length,
            },
          },
      ],
    };
  }

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'openTodo',
          description: 'Open the full screen To-do view on the kiosk.',
          params: const {
            'list': 'optional: today, upcoming or a to-do list entity',
          },
          handler: (p) async {
            final asked = '${p['list'] ?? ''}'.trim();
            await open(list: asked.isEmpty ? null : asked);
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'hideTodo',
          description: 'Close the To-do view.',
          handler: (_) async {
            visible.value = false;
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'todoStatus',
          description:
              'The to-do lists as this kiosk shows them, how they arrive '
              'and how many items are loaded.',
          quiet: true,
          handler: (_) async => CommandResult.ok(status()),
        ),
      )
      ..register(
        Command(
          name: 'todoLists',
          description:
              'Every to-do list in Home Assistant with what Settings '
              'changed about it, read from Home Assistant now.',
          quiet: true,
          handler: (_) async {
            await readLists();
            return CommandResult.ok(status());
          },
        ),
      )
      ..register(
        Command(
          name: 'todoPicture',
          description:
              "The picture of a to-do list's person, as base64 image "
              'bytes.',
          params: const {'person': 'The person entity'},
          quiet: true,
          handler: (p) async {
            final picture = await _readPicture('${p['person'] ?? ''}');
            if (picture == null) {
              return const CommandResult.fail('no picture');
            }
            return CommandResult.ok({
              'type': picture.type,
              'data': base64Encode(picture.bytes),
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'todoSetHidden',
          description: 'Hide or show one to-do list on this kiosk.',
          params: const {
            'entity': 'The to-do list entity',
            'hidden': 'true or false',
          },
          handler: (p) async {
            final entity = '${p['entity'] ?? ''}';
            if (!isTodoEntity(entity)) {
              return const CommandResult.fail('no such list');
            }
            await setHidden(entity, p['hidden'] == true);
            return const CommandResult.ok();
          },
        ),
      );
  }
}
