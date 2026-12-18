import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../calendar/calendar_model.dart'
    show calendarPalette, dateOnly, parseRgb, rgbToHex;

/// What Settings > To-do keeps for one Home Assistant to-do list: the name
/// and the color it wears on the kiosk, its icon and the person whose
/// picture stands in for the icon.
///
/// Only what was changed is kept. An empty [name] reads Home Assistant's
/// name, an empty [color] the palette's color for its place and an empty
/// [icon] the To-do icon.
@immutable
class TodoSource {
  const TodoSource({
    required this.entity,
    this.name = '',
    this.color = '',
    this.icon = '',
    this.person = '',
    this.on = true,
  });

  final String entity;
  final String name;

  /// "r,g,b", or empty.
  final String color;

  /// An icon name such as `mdi:cart-outline`, or empty.
  final String icon;

  /// A Home Assistant person entity, or empty.
  final String person;

  /// Off keeps the list in Settings without showing it on any kiosk.
  final bool on;

  TodoSource copyWith({
    String? name,
    String? color,
    String? icon,
    String? person,
    bool? on,
  }) => TodoSource(
    entity: entity,
    name: name ?? this.name,
    color: color ?? this.color,
    icon: icon ?? this.icon,
    person: person ?? this.person,
    on: on ?? this.on,
  );

  Map<String, Object?> toJson() => {
    'entity': entity,
    if (name.isNotEmpty) 'name': name,
    if (color.isNotEmpty) 'color': color,
    if (icon.isNotEmpty) 'icon': icon,
    if (person.isNotEmpty) 'person': person,
    'on': on,
  };

  static TodoSource? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final entity = '${raw['entity'] ?? ''}'.trim();
    if (!isTodoEntity(entity)) return null;
    final color = '${raw['color'] ?? ''}'.trim();
    final person = '${raw['person'] ?? ''}'.trim();
    return TodoSource(
      entity: entity,
      name: '${raw['name'] ?? ''}'.trim(),
      color: parseRgb(color) == null ? '' : color,
      icon: '${raw['icon'] ?? ''}'.trim(),
      person: person.startsWith('person.') ? person : '',
      on: raw['on'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoSource &&
      other.entity == entity &&
      other.name == name &&
      other.color == color &&
      other.icon == icon &&
      other.person == person &&
      other.on == on;

  @override
  int get hashCode => Object.hash(entity, name, color, icon, person, on);
}

final _todoEntity = RegExp(r'^todo\.[a-z0-9_]+$');

bool isTodoEntity(String id) => _todoEntity.hasMatch(id);

List<TodoSource> decodeTodoSources(String json) {
  try {
    final raw = jsonDecode(json);
    final seen = <String>{};
    return [
      if (raw is List)
        for (final item in raw)
          if (TodoSource.fromJson(item) case final s? when seen.add(s.entity))
            s,
    ];
  } catch (_) {
    return const [];
  }
}

String encodeTodoSources(List<TodoSource> lists) =>
    jsonEncode([for (final l in lists) l.toJson()]);

/// The `todo.lists` validator: a JSON array of lists, each a to-do entity.
String? validateTodoSources(Object? value) {
  if (value is! String) return 'must be a JSON array';
  try {
    final raw = jsonDecode(value);
    if (raw is! List) return 'must be a JSON array';
    if (raw.length > 64) return 'at most 64 lists';
    for (final item in raw) {
      if (TodoSource.fromJson(item) == null) {
        return 'each list needs a to-do entity';
      }
    }
    return null;
  } catch (_) {
    return 'must be a JSON array';
  }
}

/// What Home Assistant says about one to-do list: its name, how many items
/// are open and what its integration allows.
@immutable
class TodoDirectoryEntry {
  const TodoDirectoryEntry({
    required this.entity,
    required this.name,
    this.open,
    this.features = 0,
  });

  final String entity;
  final String name;

  /// The entity's state: the items not completed. Null while unavailable.
  final int? open;

  /// Home Assistant's TodoListEntityFeature bits.
  final int features;

  static TodoDirectoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final entity = '${raw['e'] ?? ''}';
    if (!isTodoEntity(entity)) return null;
    final features = raw['f'];
    return TodoDirectoryEntry(
      entity: entity,
      name: '${raw['n'] ?? ''}'.trim(),
      open: int.tryParse('${raw['s'] ?? ''}'),
      features: features is num ? features.toInt() : 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoDirectoryEntry &&
      other.entity == entity &&
      other.name == name &&
      other.open == open &&
      other.features == features;

  @override
  int get hashCode => Object.hash(entity, name, open, features);
}

/// Home Assistant's TodoListEntityFeature bits.
abstract final class TodoFeature {
  static const create = 1;
  static const delete = 2;
  static const update = 4;
  static const move = 8;
  static const dueDate = 16;
  static const dueDatetime = 32;
  static const description = 64;
}

/// A list as the kiosk shows it: Settings' choices over Home Assistant's.
@immutable
class TodoList {
  const TodoList({
    required this.entity,
    required this.name,
    required this.color,
    this.icon = '',
    this.person = '',
    this.on = true,
    this.hiddenHere = false,
    this.features = 0,
    this.open,
    this.known = true,
  });

  final String entity;
  final String name;

  /// "r,g,b", always set.
  final String color;
  final String icon;
  final String person;

  /// Settings' switch, which travels with the fleet.
  final bool on;

  /// Hide on this kiosk, which stays on the kiosk.
  final bool hiddenHere;
  final int features;

  /// Home Assistant's count of open items, null when it gave none.
  final int? open;

  /// Home Assistant has this list. False for a saved one it no longer
  /// reports.
  final bool known;

  bool get shown => on && !hiddenHere && known;

  bool allows(int feature) => features & feature != 0;

  /// The first letter of the name, for the avatar disc of a person's list.
  String get initial {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first).toUpperCase();
  }

  @override
  bool operator ==(Object other) =>
      other is TodoList &&
      other.entity == entity &&
      other.name == name &&
      other.color == color &&
      other.icon == icon &&
      other.person == person &&
      other.on == on &&
      other.hiddenHere == hiddenHere &&
      other.features == features &&
      other.open == open &&
      other.known == known;

  @override
  int get hashCode => Object.hash(
    entity,
    name,
    color,
    icon,
    person,
    on,
    hiddenHere,
    features,
    open,
    known,
  );
}

/// The icon of a list with none of its own.
const todoDefaultIcon = 'mdi:format-list-checks';

/// What plugins see of the to-do lists: each one Home Assistant has that
/// is on, in the order of Settings > To-do, with the name, the color as
/// #rrggbb and the icon the kiosk draws it with, its person, whether this
/// kiosk hides it and its count of open items. The items come from Home
/// Assistant.
List<Map<String, Object?>> pluginTodoLists(List<TodoList> lists) => [
  for (final l in lists)
    if (l.on && l.known)
      {
        'entity': l.entity,
        'name': l.name,
        'color': rgbToHex(l.color),
        'icon': l.icon.isEmpty ? todoDefaultIcon : l.icon,
        'person': l.person.isEmpty ? null : l.person,
        'hidden': l.hiddenHere,
        'open': l.open,
      },
];

/// A list's name when neither Settings nor Home Assistant has one:
/// `todo.home_projects` reads Home projects.
String todoNameFromEntity(String entity) {
  final words = entity.split('.').last.replaceAll('_', ' ').trim();
  if (words.isEmpty) return entity;
  return words[0].toUpperCase() + words.substring(1);
}

/// The lists in the order of Settings, then the ones Home Assistant has
/// that Settings does not know yet, in Home Assistant's order. A list
/// takes the palette's color for its place unless Settings gave it one.
///
/// [directory] is null until Home Assistant answered: the saved lists
/// then stand alone and count as known.
List<TodoList> resolveTodoLists(
  List<TodoSource> saved,
  List<TodoDirectoryEntry>? directory,
  Set<String> hidden,
) {
  final byEntity = {
    if (directory != null)
      for (final d in directory) d.entity: d,
  };
  final out = <TodoList>[];
  TodoList build(TodoSource s, TodoDirectoryEntry? d) {
    final place = out.length;
    return TodoList(
      entity: s.entity,
      name: s.name.isNotEmpty
          ? s.name
          : (d != null && d.name.isNotEmpty)
          ? d.name
          : todoNameFromEntity(s.entity),
      color: s.color.isNotEmpty
          ? s.color
          : calendarPalette[place % calendarPalette.length].rgb,
      icon: s.icon,
      person: s.person,
      on: s.on,
      hiddenHere: hidden.contains(s.entity),
      features: d?.features ?? 0,
      open: d?.open,
      known: directory == null || d != null,
    );
  }

  final seen = <String>{};
  for (final s in saved) {
    if (seen.add(s.entity)) out.add(build(s, byEntity[s.entity]));
  }
  if (directory != null) {
    for (final d in directory) {
      if (seen.add(d.entity)) out.add(build(TodoSource(entity: d.entity), d));
    }
  }
  return out;
}

/// One item of a list as Home Assistant sends it.
@immutable
class TodoItem {
  const TodoItem({
    required this.uid,
    required this.summary,
    this.description = '',
    this.due,
    this.at,
    this.done = false,
  });

  final String uid;
  final String summary;
  final String description;

  /// The local day the item is due, at midnight.
  final DateTime? due;

  /// The local time it is due, for an item due at a time of day.
  final DateTime? at;
  final bool done;

  TodoItem copyWith({bool? done}) => TodoItem(
    uid: uid,
    summary: summary,
    description: description,
    due: due,
    at: at,
    done: done ?? this.done,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoItem &&
      other.uid == uid &&
      other.summary == summary &&
      other.description == description &&
      other.due == due &&
      other.at == at &&
      other.done == done;

  @override
  int get hashCode => Object.hash(uid, summary, description, due, at, done);
}

final _dayOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// An item from `todo/item/subscribe`. Null for one with no name.
TodoItem? parseHaTodoItem(Object? raw) {
  if (raw is! Map) return null;
  final uid = '${raw['uid'] ?? ''}'.trim();
  var summary = '${raw['summary'] ?? ''}'.trim();
  if (summary.isEmpty) summary = uid;
  if (summary.isEmpty) return null;
  DateTime? due, at;
  final rawDue = raw['due'];
  if (rawDue is String && rawDue.isNotEmpty) {
    if (_dayOnly.hasMatch(rawDue)) {
      final d = DateTime.tryParse(rawDue);
      if (d != null) due = DateTime(d.year, d.month, d.day);
    } else {
      // Home Assistant sends a time with its offset, often in UTC, so the
      // day is read in the kiosk's own time.
      final t = DateTime.tryParse(rawDue)?.toLocal();
      if (t != null) {
        at = t;
        due = dateOnly(t);
      }
    }
  }
  final description = raw['description'];
  return TodoItem(
    uid: uid,
    summary: summary,
    description: description is String ? description.trim() : '',
    due: due,
    at: at,
    done: '${raw['status'] ?? ''}'.toLowerCase() == 'completed',
  );
}

/// Whole days from [from]'s date to [to]'s, counted on the calendar so a
/// change to summer time does not lose a day.
int todoDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Where an item's due date stands against now.
enum TodoDue { none, overdue, today, tomorrow, thisWeek, later }

TodoDue todoDue(TodoItem item, DateTime now) {
  final due = item.due;
  if (due == null) return TodoDue.none;
  final days = todoDaysBetween(now, due);
  if (days < 0) return TodoDue.overdue;
  if (days == 0) {
    final at = item.at;
    return at != null && at.isBefore(now) ? TodoDue.overdue : TodoDue.today;
  }
  if (days == 1) return TodoDue.tomorrow;
  return days < 7 ? TodoDue.thisWeek : TodoDue.later;
}

/// How a list's open items are ordered.
enum TodoSort {
  /// Home Assistant's order, which dragging changes.
  manual,
  due,
  name;

  static TodoSort parse(String raw) => switch (raw) {
    'due' => TodoSort.due,
    'name' => TodoSort.name,
    _ => TodoSort.manual,
  };
}

/// The time an item is due for sorting: its time, or the end of its day
/// for one due that day at no time, so a timed item comes first.
DateTime? _dueMoment(TodoItem i) =>
    i.at ?? i.due?.add(const Duration(hours: 24));

int _compareMoments(DateTime? x, DateTime? y) {
  if (x == null && y == null) return 0;
  if (x == null) return 1;
  if (y == null) return -1;
  return x.compareTo(y);
}

/// The open items of [items] in [sort]'s order. Dart's sort is not stable,
/// so ties keep Home Assistant's order by their place.
List<TodoItem> openItems(List<TodoItem> items, TodoSort sort) {
  final open = [
    for (final i in items)
      if (!i.done) i,
  ];
  if (open.length < 2 || sort == TodoSort.manual) return open;
  if (sort == TodoSort.due) {
    final keyed = [for (final (n, i) in open.indexed) (n, _dueMoment(i), i)];
    keyed.sort((a, b) {
      final c = _compareMoments(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final (_, _, i) in keyed) i];
  }
  final keyed = [
    for (final (n, i) in open.indexed) (n, i.summary.toLowerCase(), i),
  ];
  keyed.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, _, i) in keyed) i];
}

/// The earliest-due open item of [items] or the first open item when none
/// has a due date. Null when no item is open.
TodoItem? nextOpenItem(List<TodoItem> items) {
  TodoItem? firstOpen;
  TodoItem? bestDated;
  DateTime? bestMoment;
  for (final i in items) {
    if (i.done) continue;
    firstOpen ??= i;
    final m = _dueMoment(i);
    if (m != null && (bestMoment == null || m.isBefore(bestMoment))) {
      bestMoment = m;
      bestDated = i;
    }
  }
  return bestDated ?? firstOpen;
}

List<TodoItem> doneItems(List<TodoItem> items) => [
  for (final i in items)
    if (i.done) i,
];

/// An item with the list it is on, for the views that draw several lists.
typedef TodoEntry = ({String entity, TodoItem item});

List<TodoEntry> _sortEntriesByDue(List<TodoEntry> entries) {
  if (entries.length < 2) return entries;
  final keyed = [
    for (final (n, e) in entries.indexed) (n, _dueMoment(e.item), e),
  ];
  keyed.sort((a, b) {
    final c = _compareMoments(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, _, e) in keyed) e];
}

/// The open items due today or before, the overdue ones first, each group
/// by when it is due and then by the order of [lists].
({List<TodoEntry> overdue, List<TodoEntry> today}) todayEntries(
  List<String> lists,
  Map<String, List<TodoItem>> items,
  DateTime now,
) {
  final overdue = <TodoEntry>[], today = <TodoEntry>[];
  for (final entity in lists) {
    for (final item in items[entity] ?? const <TodoItem>[]) {
      if (item.done || item.due == null) continue;
      switch (todoDue(item, now)) {
        case TodoDue.overdue:
          overdue.add((entity: entity, item: item));
        case TodoDue.today:
          today.add((entity: entity, item: item));
        default:
      }
    }
  }
  return (overdue: _sortEntriesByDue(overdue), today: _sortEntriesByDue(today));
}

/// The lists the Calendar view has of the ones this kiosk shows: its
/// [pick] of them, or all of them with none picked or none of the pick
/// left.
List<TodoList> todoPanelLists(List<TodoList> shown, Set<String> pick) {
  if (pick.isEmpty) return shown;
  final kept = [
    for (final l in shown)
      if (pick.contains(l.entity)) l,
  ];
  return kept.isEmpty ? shown : kept;
}

/// A Calendar view's pick of lists as Settings stores it: a JSON array of
/// entity ids.
Set<String> decodeTodoPick(String json) {
  try {
    final raw = jsonDecode(json);
    if (raw is! List) return const {};
    return {
      for (final id in raw)
        if (id is String && isTodoEntity(id)) id,
    };
  } catch (_) {
    return const {};
  }
}

/// Counts for the Today and Upcoming smart lists without sorting or
/// grouping entries.
({int today, bool late, int upcoming}) smartTodoCounts(
  List<String> lists,
  Map<String, List<TodoItem>> items,
  DateTime now, {
  int days = 7,
}) {
  var today = 0, overdue = 0, upcoming = 0;
  for (final entity in lists) {
    for (final item in items[entity] ?? const <TodoItem>[]) {
      if (item.done || item.due == null) continue;
      final ahead = todoDaysBetween(now, item.due!);
      if (ahead < 0) {
        overdue++;
        today++;
      } else if (ahead == 0) {
        today++;
        final at = item.at;
        if (at != null && at.isBefore(now)) overdue++;
      } else if (ahead <= days) {
        upcoming++;
      }
    }
  }
  return (today: today, late: overdue > 0, upcoming: upcoming);
}

/// The open items due after today and within [days] days, by day.
List<({DateTime day, List<TodoEntry> entries})> upcomingEntries(
  List<String> lists,
  Map<String, List<TodoItem>> items,
  DateTime now, {
  int days = 7,
}) {
  final all = <TodoEntry>[];
  for (final entity in lists) {
    for (final item in items[entity] ?? const <TodoItem>[]) {
      if (item.done || item.due == null) continue;
      final ahead = todoDaysBetween(now, item.due!);
      if (ahead >= 1 && ahead <= days) all.add((entity: entity, item: item));
    }
  }
  final sorted = _sortEntriesByDue(all);
  final out = <({DateTime day, List<TodoEntry> entries})>[];
  for (final e in sorted) {
    if (out.isEmpty || out.last.day != e.item.due) {
      out.add((day: e.item.due!, entries: [e]));
    } else {
      out.last.entries.add(e);
    }
  }
  return out;
}

/// How long until any open item in [items] changes its due state or until
/// local midnight when date labels turn over.
Duration nextTodoRollover(Iterable<TodoItem> items, DateTime now) {
  var next = DateTime(
    now.year,
    now.month,
    now.day + 1,
  ).add(const Duration(milliseconds: 5));
  for (final item in items) {
    if (item.done || item.at == null) continue;
    final turn = item.at!.add(const Duration(milliseconds: 5));
    if (turn.isAfter(now) && turn.isBefore(next)) {
      next = turn;
    }
  }
  final wait = next.difference(now);
  return wait < const Duration(milliseconds: 50)
      ? const Duration(milliseconds: 50)
      : wait;
}

/// How many of [items] are open and how many of those are overdue.
({int open, int overdue}) todoCounts(List<TodoItem> items, DateTime now) {
  var open = 0, overdue = 0;
  for (final i in items) {
    if (i.done) continue;
    open++;
    if (todoDue(i, now) == TodoDue.overdue) overdue++;
  }
  return (open: open, overdue: overdue);
}

/// The names Add again offers: the completed items whose name is not open
/// again, each once, narrowed to the ones that hold [typed]. A name that
/// starts with it comes before one that only contains it.
List<TodoItem> addAgainItems(
  List<TodoItem> items, {
  String typed = '',
  int limit = 8,
}) {
  final open = {
    for (final i in items)
      if (!i.done) i.summary.toLowerCase(),
  };
  final want = typed.trim().toLowerCase();
  final seen = <String>{};
  final starts = <TodoItem>[], holds = <TodoItem>[];
  for (final i in items) {
    if (!i.done) continue;
    final name = i.summary.toLowerCase();
    if (open.contains(name) || !seen.add(name)) continue;
    if (want.isEmpty || name.startsWith(want)) {
      starts.add(i);
    } else if (name.contains(want)) {
      holds.add(i);
    }
  }
  return [...starts, ...holds].take(limit).toList();
}
