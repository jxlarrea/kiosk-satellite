import 'package:flutter/foundation.dart';

import '../todo/todo_model.dart';

/// Home Assistant's to-do lists as a native dashboard's To-do card sees
/// them: the lists this kiosk shows, their items and their people's
/// pictures. The container gives it the To-do manager's.
abstract class DashboardTodo {
  /// Tells of a change to the lists, their items or the pictures.
  Listenable get changes;

  /// The lists this kiosk shows, in the order of Settings.
  List<TodoList> get lists;

  /// Every list in the order of Settings, the ones turned off or hidden
  /// on this kiosk too, which is what a plugin card's `todo_lists` reads.
  List<TodoList> get all;

  /// A list by its entity, shown or not, or null for one Home Assistant
  /// does not have.
  TodoList? list(String entity);

  /// A list's items, null while they load.
  List<TodoItem>? items(String entity);

  /// Home Assistant is unreachable: the items are the last received.
  bool get offline;

  /// Settings > To-do > Allow adding and editing items.
  bool get allowEdit;

  /// Where the picture of [entity]'s person is and what to send for it,
  /// or null for a list with no person or no picture.
  ({String url, Map<String, String> headers})? picture(String entity);

  /// [holder] draws [entities], or every list this kiosk shows when null.
  void watch(Object holder, {Set<String>? entities});

  /// [holder] stopped drawing.
  void unwatch(Object holder);

  Future<void> setDone(String entity, TodoItem item, bool done);

  Future<void> addItem(String entity, String summary);
}

/// How a To-do card lays a list out: its items with their checkboxes, its
/// items as chips, what is due today on every list, one row for each
/// list, one row for one list, or its count of open items.
const todoCardLayouts = ['list', 'chips', 'today', 'lists', 'compact', 'count'];

/// The layouts that draw one list, picked as the card's `entity`. The
/// others draw several, picked as its `lists`.
const todoCardOneList = {'list', 'chips', 'compact', 'count'};

/// The layouts that can hold more lists than their own: the card's
/// `more_lists` join its `entity` as chips over the items, and a tap on
/// one draws that list.
const todoCardSwitching = {'list', 'chips'};

/// A To-do card's `layout`, list until set.
String todoLayoutOf(Map<String, dynamic> card) {
  final layout = card['layout'];
  return todoCardLayouts.contains(layout) ? layout as String : 'list';
}

/// The list a one list layout draws: the card's `entity`.
String? todoEntityOf(Map<String, dynamic> card) {
  final entity = card['entity'];
  return entity is String && isTodoEntity(entity) ? entity : null;
}

/// The lists Today and Lists keep to: the card's `lists`, or null for
/// every list this kiosk shows.
List<String>? todoPickOf(Map<String, dynamic> card) {
  final pick = card['lists'];
  if (pick is! List) return null;
  final ids = [
    for (final id in pick)
      if (id is String && isTodoEntity(id)) id,
  ];
  return ids.isEmpty ? null : ids;
}

/// The lists a List or Chips card adds to its own: its `more_lists`.
List<String> todoMoreOf(Map<String, dynamic> card) {
  final more = card['more_lists'];
  if (more is! List) return const [];
  return [
    for (final id in more)
      if (id is String && isTodoEntity(id)) id,
  ];
}

/// The lists a List or Chips card switches between: its `entity` and its
/// `more_lists`. Empty for a card of one list, which has no chips.
Set<String> todoSwitchOf(Map<String, dynamic> card) {
  if (!todoCardSwitching.contains(todoLayoutOf(card))) return const {};
  final ids = {?todoEntityOf(card), ...todoMoreOf(card)};
  return ids.length > 1 ? ids : const {};
}

/// The lists of [ids] Home Assistant has, in the order of Settings. A
/// list turned off or hidden on this kiosk still shows on a card that
/// names it, as the one list of a card does.
List<TodoList> todoSwitchLists(List<TodoList> all, Set<String> ids) => [
  for (final l in all)
    if (l.known && ids.contains(l.entity)) l,
];

/// The list a switching card draws: the one its chips picked, else its
/// `entity`, else the first.
TodoList? todoSwitchShown(
  List<TodoList> lists,
  String? picked,
  String? entity,
) {
  if (lists.isEmpty) return null;
  for (final id in [picked, entity]) {
    if (id == null) continue;
    for (final l in lists) {
      if (l.entity == id) return l;
    }
  }
  return lists.first;
}

/// How many items a layout lists until the card sets its own.
int todoDefaultItems(String layout) => switch (layout) {
  'chips' => 8,
  _ => 5,
};

/// The most items a card lists: its `items` from 1 to 30, else its
/// layout's own count. The rest are counted as more.
int todoItemsOf(Map<String, dynamic> card) {
  final items = card['items'];
  return items is num && items >= 1 && items <= 30
      ? items.toInt()
      : todoDefaultItems(todoLayoutOf(card));
}

/// Completed items under the open ones of a List card, off until set.
bool todoShowsCompleted(Map<String, dynamic> card) =>
    card['show_completed'] == true;

/// Due dates beside a List card's items, on until turned off.
bool todoShowsDue(Map<String, dynamic> card) => card['show_due'] != false;

/// The plus that adds an item, on until turned off.
bool todoShowsAdd(Map<String, dynamic> card) => card['add_button'] != false;

/// Ask before checking an item off, off until set: a check then shows
/// Undo for a few seconds instead.
bool todoConfirms(Map<String, dynamic> card) => card['confirm'] == true;

/// Where a tap on a To-do card goes: the To-do view, on the card's list
/// or on Today for the layouts that draw several.
String todoCardLink(Map<String, dynamic> card) {
  final layout = todoLayoutOf(card);
  if (todoCardOneList.contains(layout)) {
    final entity = todoEntityOf(card);
    return entity == null ? 'ks://todo' : 'ks://todo/$entity';
  }
  return layout == 'today' ? 'ks://todo/today' : 'ks://todo';
}

/// The lists a card that draws several shows of [lists]: those in [pick],
/// in the order of Settings, or all of them with no pick.
List<TodoList> todoCardLists(List<TodoList> lists, List<String>? pick) => [
  for (final l in lists)
    if (pick == null || pick.contains(l.entity)) l,
];
