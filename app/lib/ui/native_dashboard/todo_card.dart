import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/material.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/calendar/calendar_model.dart' show parseRgb;
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_todo.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback;
import '../../managers/todo/todo_model.dart';
import '../mdi_icon.dart';
import '../resized_image.dart';
import '../toast.dart';
import '../todo_widgets.dart' show todoDateFormat, todoTime;
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'template_cards.dart' show reportCardHeight;

/// The time a To-do card goes by. Tests set their own.
@visibleForTesting
DateTime Function() todoCardClock = DateTime.now;

/// A To-do card's measures, which it draws by and the layout guesses its
/// height with until it has drawn.
class TodoSizes {
  const TodoSizes(this.m);

  final DashboardMetrics m;

  /// The grid's rows against the usual 56, so a short panel's card is as
  /// much smaller as its grid.
  double get _k => m.rowHeight / 56;

  double get pad => m.pad;
  double get row => (44 * _k).roundToDouble();
  double get head => (44 * _k).roundToDouble();
  double get disc => (36 * _k).roundToDouble();
  double get small => (32 * _k).roundToDouble();
  double get box => (22 * _k).roundToDouble();
  double get chip => (38 * _k).roundToDouble();
  double get pill => (24 * _k).roundToDouble();
  double get label => m.state * .92;
  double get more => (26 * _k).roundToDouble();

  /// The height until the card has drawn: a few rows of its layout.
  double estimate(String layout, int items) => switch (layout) {
    'chips' => 2 * pad + head + 3 * (chip + 8),
    'lists' => 2 * pad + pill + 8 + 4 * (row + 4),
    _ => 2 * pad + head + math.min(items, 5) * row + more,
  };
}

/// The height a To-do card takes. Compact is one row of the grid and
/// Count two. The other layouts are as tall as what they list: what the
/// card measured once drawn, and a guess until then.
double todoCardHeight(DashboardCard card, double width, DashboardMetrics m) {
  final layout = todoLayoutOf(card.config);
  if (layout == 'compact') return m.rowHeight;
  if (layout == 'count') return 2 * m.rowHeight + m.cardGap;
  return measuredCardHeights.of(card, width) ??
      TodoSizes(m).estimate(layout, todoItemsOf(card.config));
}

/// What a one list layout draws: its list, and the lists on its chips
/// for a List or Chips card that switches between several. [picked] is the
/// chip tapped last.
({TodoList? list, List<TodoList> chips}) todoCardDrawn(
  DashboardTodo source,
  Map<String, dynamic> config,
  String? picked,
) {
  final entity = todoEntityOf(config);
  final many = todoSwitchLists(source.all, todoSwitchOf(config));
  if (many.length > 1) {
    return (list: todoSwitchShown(many, picked, entity), chips: many);
  }
  if (many.length == 1) return (list: many.first, chips: const []);
  return (list: entity == null ? null : source.list(entity), chips: const []);
}

/// Where a tap on a To-do card goes. A card that switches between lists
/// opens the To-do view on the one it shows, unless the card has a tap
/// action of its own.
Map<String, Object?>? todoCardTap(
  DashboardCard card,
  DashboardTodo? source,
  String? picked,
) {
  final action = tapAction(card, null);
  if (action == null || source == null || card.config['tap_action'] is Map) {
    return action;
  }
  if (!todoCardOneList.contains(todoLayoutOf(card.config))) return action;
  final drawn = todoCardDrawn(source, card.config, picked);
  final list = drawn.list;
  if (drawn.chips.isEmpty || list == null) return action;
  return {'action': 'navigate', 'navigation_path': 'ks://todo/${list.entity}'};
}

/// Home Assistant's to-do lists on a native dashboard: one list with its
/// checkboxes, its items as chips, what is due today, a row for each
/// list, one row or a count. A List or Chips card with more lists has
/// them as chips and draws the one tapped. A checkbox checks an item off
/// and a tap anywhere else opens the To-do view. A Kiosk Satellite card,
/// not one of Home Assistant's.
class TodoCard extends StatefulWidget {
  const TodoCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<TodoCard> createState() => _TodoCardState();
}

class _CardSnapshot {
  const _CardSnapshot({
    required this.offline,
    required this.allowEdit,
    required this.lists,
    required this.itemLists,
    required this.pictures,
  });

  final bool offline;
  final bool allowEdit;
  final List<TodoList?> lists;
  final List<List<TodoItem>?> itemLists;
  final List<String?> pictures;

  bool sameAs(_CardSnapshot other) {
    if (offline != other.offline ||
        allowEdit != other.allowEdit ||
        !listEquals(lists, other.lists) ||
        !listEquals(pictures, other.pictures) ||
        itemLists.length != other.itemLists.length) {
      return false;
    }
    for (var i = 0; i < itemLists.length; i++) {
      if (!identical(itemLists[i], other.itemLists[i]) &&
          !listEquals(itemLists[i], other.itemLists[i])) {
        return false;
      }
    }
    return true;
  }
}

class _TodoCardState extends State<TodoCard> {
  DashboardTodo? get _source => widget.scope.manager.todo;
  DashboardTodo? _listened;
  Timer? _tick;
  bool _shown = true;
  bool _dirtyOffstage = false;
  _CardSnapshot? _drawn;

  /// The chip tapped last on a card that switches between lists. The card
  /// starts on its own list each time it is built anew.
  String? _picked;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasShown = _shown;
    _shown = TickerMode.valuesOf(context).enabled;
    _follow();
    if (!wasShown && _shown && _dirtyOffstage) {
      _dirtyOffstage = false;
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(TodoCard old) {
    super.didUpdateWidget(old);
    if (!todoSwitchOf(widget.card.config).contains(_picked)) _picked = null;
    _listen();
    _follow();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _listened?.changes.removeListener(_changed);
    _listened?.unwatch(this);
    super.dispose();
  }

  void _listen() {
    final source = _source;
    if (identical(source, _listened)) return;
    _listened?.changes.removeListener(_changed);
    _listened?.unwatch(this);
    _listened = source;
    source?.changes.addListener(_changed);
  }

  _CardSnapshot? _captureSnapshot() {
    final src = _source;
    if (src == null) return null;
    final config = widget.card.config;
    final layout = todoLayoutOf(config);
    if (todoCardOneList.contains(layout)) {
      final drawn = todoCardDrawn(src, config, _picked);
      final list = drawn.list;
      if (drawn.chips.isEmpty) {
        return _CardSnapshot(
          offline: src.offline,
          allowEdit: src.allowEdit,
          lists: [list],
          itemLists: [list == null ? null : src.items(list.entity)],
          pictures: [list == null ? null : src.picture(list.entity)?.url],
        );
      }
      // Every chip has its list's count, so every list counts.
      return _CardSnapshot(
        offline: src.offline,
        allowEdit: src.allowEdit,
        lists: drawn.chips,
        itemLists: [for (final l in drawn.chips) src.items(l.entity)],
        pictures: [for (final l in drawn.chips) src.picture(l.entity)?.url],
      );
    }
    final lists = todoCardLists(src.lists, todoPickOf(config));
    return _CardSnapshot(
      offline: src.offline,
      allowEdit: src.allowEdit,
      lists: lists,
      itemLists: [for (final l in lists) src.items(l.entity)],
      pictures: [for (final l in lists) src.picture(l.entity)?.url],
    );
  }

  Iterable<TodoItem> _watchedItems() sync* {
    final src = _source;
    if (src == null) return;
    final config = widget.card.config;
    if (todoCardOneList.contains(todoLayoutOf(config))) {
      final drawn = todoCardDrawn(src, config, _picked);
      for (final l in drawn.chips.isEmpty ? [?drawn.list] : drawn.chips) {
        final items = src.items(l.entity);
        if (items != null) yield* items;
      }
      return;
    }
    for (final l in todoCardLists(src.lists, todoPickOf(config))) {
      final items = src.items(l.entity);
      if (items != null) yield* items;
    }
  }

  void _changed() {
    if (!mounted) return;
    if (!_shown) {
      _dirtyOffstage = true;
      return;
    }
    final next = _captureSnapshot();
    if (_drawn != null && next != null && _drawn!.sameAs(next)) {
      return;
    }
    _drawn = next;
    _scheduleTick();
    setState(() {});
  }

  void _scheduleTick() {
    _tick?.cancel();
    _tick = null;
    if (!_shown || _listened == null) return;
    final wait = nextTodoRollover(_watchedItems(), todoCardClock());
    _tick = Timer(wait, () {
      if (!mounted) return;
      _scheduleTick();
      setState(() {});
    });
  }

  /// While the card shows it keeps its lists' items coming and schedules
  /// the next due rollover. Offstage it lets them go.
  void _follow() {
    final source = _listened;
    _tick?.cancel();
    _tick = null;
    if (source == null) return;
    if (!_shown) {
      source.unwatch(this);
      return;
    }
    final config = widget.card.config;
    if (todoCardOneList.contains(todoLayoutOf(config))) {
      // A card that switches keeps all its lists coming, so a chip has
      // its count and a tap on it has the items there already.
      final many = todoSwitchOf(config);
      source.watch(
        this,
        entities: many.isEmpty ? {?todoEntityOf(config)} : many,
      );
    } else {
      final pick = todoPickOf(config);
      source.watch(this, entities: pick?.toSet());
    }
    _scheduleTick();
  }

  @override
  Widget build(BuildContext context) {
    // Every build, whatever asked for it: a snapshot older than what is on
    // screen would have _changed skip items the card still has to draw.
    _drawn = _captureSnapshot();
    final scope = widget.scope, card = widget.card;
    final layout = todoLayoutOf(card.config);
    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: runCardAction(scope, todoCardTap(card, _source, _picked), null),
        onLongPress: runCardAction(scope, holdAction(card, null), null),
        child: _TodoBody(
          card: card,
          scope: scope,
          source: _source,
          layout: layout,
          now: todoCardClock(),
          picked: _picked,
          onPick: (entity) {
            scope.feedback(TouchFeedback.tap);
            setState(() => _picked = entity);
            _scheduleTick();
          },
        ),
      ),
    );
    return CardShell(
      scope: scope,
      // As tall as what it lists: it measures itself once drawn and the
      // view lays out around it, again as items come and go.
      child: layout == 'compact' || layout == 'count'
          ? body
          : reportCardHeight(card, body),
    );
  }
}

class _TodoBody extends StatelessWidget {
  const _TodoBody({
    required this.card,
    required this.scope,
    required this.source,
    required this.layout,
    required this.now,
    required this.picked,
    required this.onPick,
  });

  final DashboardCard card;
  final CardScope scope;
  final DashboardTodo? source;
  final String layout;
  final DateTime now;

  /// The chip tapped last on a card that switches between lists, and what
  /// a tap on another calls.
  final String? picked;
  final ValueChanged<String> onPick;

  DashboardTheme get t => scope.theme;
  DashboardMetrics get m => scope.metrics;
  TodoSizes get z => TodoSizes(m);

  bool get _offline => source?.offline ?? false;
  Color _fade(Color c) => _offline ? c.withValues(alpha: c.a * .6) : c;
  Color get _ink => _fade(t.text);
  Color get _muted => _fade(t.muted);

  Color get _red =>
      _fade(t.dark ? const Color(0xFFF28B82) : const Color(0xFFC5221F));
  Color get _amber =>
      _fade(t.dark ? const Color(0xFFFCC934) : const Color(0xFFB06000));

  TextStyle get _title => scope.titleText.copyWith(height: 1.3, color: _ink);
  TextStyle get _name => scope.bodyText.copyWith(height: 1.3, color: _ink);
  TextStyle get _second =>
      scope.secondaryText.copyWith(height: 1.3, color: _muted);
  TextStyle get _label => TextStyle(
    fontSize: z.label,
    fontWeight: FontWeight.w600,
    letterSpacing: .8,
    height: 1.4,
    color: _muted,
  );

  /// A list's color, lifted a step on a dark card as the To-do view lifts
  /// it.
  Color _color(TodoList list) {
    // Glass is one tint all over: a color of its own would not read on it.
    if (t.glass) return _ink;
    final rgb = parseRgb(list.color);
    final color = rgb == null
        ? t.primary
        : Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3);
    return _fade(t.dark ? Color.lerp(color, Colors.white, .3)! : color);
  }

  /// A list's mark: its person's picture or initial on its color, or its
  /// icon on a tint of it.
  Widget _disc(BuildContext context, TodoList list, double size) {
    final color = _color(list);
    if (list.person.isEmpty) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: color.a * .2),
        ),
        child: MdiIcon(
          name: list.icon.isEmpty ? todoDefaultIcon : list.icon,
          size: size * .56,
          color: color,
          fallback: Icons.checklist_rounded,
        ),
      );
    }
    final initialInk = t.dark ? const Color(0xFF1A1B1E) : Colors.white;
    final initial = Text(
      list.initial,
      style: TextStyle(
        fontSize: size * .42,
        fontWeight: FontWeight.w600,
        height: 1,
        color: _fade(initialInk),
      ),
    );
    final picture = source?.picture(list.entity);
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      child: picture == null
          ? initial
          : ClipOval(
              child: Image(
                image: SizedImage.network(
                  picture.url,
                  headers: picture.headers,
                  width: px,
                  height: px,
                ),
                width: size,
                height: size,
                fit: BoxFit.cover,
                opacity: _offline ? const AlwaysStoppedAnimation(.6) : null,
                errorBuilder: (_, _, _) => Center(child: initial),
              ),
            ),
    );
  }

  Widget _pill(String text) => Container(
    height: z.pill,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _fade(t.primary.withValues(alpha: t.dark ? .22 : .12)),
      borderRadius: BorderRadius.circular(z.pill / 2),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: TextStyle(
        fontSize: z.label,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: _fade(t.primary),
      ),
    ),
  );

  /// An item's due date as a card has room for it: Overdue, Today or the
  /// time, Tomorrow, a weekday or the date.
  ({String text, Color color, bool strong}) _due(
    BuildContext context,
    UiStrings l,
    TodoItem item,
  ) {
    final due = item.due;
    if (due == null) return (text: '', color: _muted, strong: false);
    final at = item.at;
    switch (todoDue(item, now)) {
      case TodoDue.overdue:
        return (text: l.todoOverdue, color: _red, strong: true);
      case TodoDue.today:
        return (
          text: at == null ? l.todoDueToday : todoTime(context, at),
          color: _amber,
          strong: true,
        );
      case TodoDue.tomorrow:
        return (text: l.todoDueTomorrow, color: _muted, strong: false);
      case TodoDue.thisWeek:
        return (
          text: todoDateFormat('E').format(due),
          color: _muted,
          strong: false,
        );
      default:
        return (
          text: due.year == now.year
              ? todoDateFormat('MMMd').format(due)
              : todoDateFormat('yMMMd').format(due),
          color: _muted,
          strong: false,
        );
    }
  }

  /// Checks [item] off or opens it again, asking first when the card says
  /// so. Otherwise a toast offers Undo.
  Future<void> _toggle(
    BuildContext context,
    String entity,
    TodoItem item,
  ) async {
    final src = source;
    if (src == null) return;
    final l = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final done = !item.done;
    scope.feedback(TouchFeedback.tap);
    if (todoConfirms(card.config)) {
      final yes = await scope.manager.ask(
        done
            ? l.todoConfirmDone(item.summary)
            : l.todoConfirmReopen(item.summary),
      );
      if (!yes) return;
    }
    try {
      await src.setDone(entity, item, done);
      if (!done || todoConfirms(card.config)) return;
      showToastIn(
        overlay,
        title: item.summary,
        message: l.todoMarkedDone,
        kind: ToastKind.success,
        duration: const Duration(seconds: 5),
        actionLabel: l.todoUndo,
        onAction: () => unawaited(
          src.setDone(entity, item.copyWith(done: true), false).catchError((
            Object _,
          ) {
            showToastIn(
              overlay,
              title: l.todoChangeFailed,
              kind: ToastKind.error,
            );
          }),
        ),
      );
    } catch (_) {
      showToastIn(overlay, title: l.todoChangeFailed, kind: ToastKind.error);
    }
  }

  Future<void> _add(BuildContext context, TodoList list) async {
    final src = source;
    if (src == null) return;
    final l = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    scope.feedback(TouchFeedback.tap);
    final answer = await scope.manager.askInput({
      'type': 'text',
      'title': l.todoAddTo(list.name),
      'placeholder': l.todoAddItem,
      'max_length': 255,
    });
    final text = answer?.value?.trim() ?? '';
    if (text.isEmpty) return;
    try {
      await src.addItem(list.entity, text);
    } catch (_) {
      showToastIn(overlay, title: l.todoChangeFailed, kind: ToastKind.error);
    }
  }

  bool _canCheck(TodoList list) =>
      !(source?.offline ?? true) && list.allows(TodoFeature.update);

  /// The checkbox of an item, in a target as tall as its row.
  Widget _check(BuildContext context, TodoList list, TodoItem item) {
    final l = l10n(context);
    final can = _canCheck(list);
    return Semantics(
      label: item.done
          ? l.todoReopen(item.summary)
          : l.todoMarkDone(item.summary),
      checked: item.done,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: can
            ? () => unawaited(_toggle(context, list.entity, item))
            : null,
        child: SizedBox(
          width: z.box + 18,
          height: z.row,
          child: Center(
            child: IgnorePointer(
              child: DashboardCheckbox(
                scope: scope,
                value: item.done,
                onChanged: can ? (_) {} : null,
                size: z.box,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One item of a List card.
  Widget _item(
    BuildContext context,
    TodoList list,
    TodoItem item, {
    bool due = true,
  }) {
    final l = l10n(context);
    final when = due && !item.done
        ? _due(context, l, item)
        : (text: '', color: _muted, strong: false);
    return SizedBox(
      key: ValueKey(item.uid),
      height: z.row,
      child: Row(
        children: [
          _check(context, list, item),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              item.summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _name.copyWith(
                fontWeight: FontWeight.w400,
                color: item.done ? _muted : _ink,
                decoration: item.done ? TextDecoration.lineThrough : null,
                decorationColor: _muted,
              ),
            ),
          ),
          if (when.text.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              when.text,
              maxLines: 1,
              style: _second.copyWith(
                color: when.color,
                fontWeight: when.strong ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _more(BuildContext context, int left, {double indent = 0}) => SizedBox(
    height: z.more,
    child: Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(l10n(context).calendarMore('$left'), style: _second),
      ),
    ),
  );

  /// A list's name over its counts, with its mark and the plus.
  Widget _head(BuildContext context, TodoList list, List<TodoItem>? items) {
    final l = l10n(context);
    final title = '${card.config['title'] ?? ''}'.trim();
    final InlineSpan sub;
    if (source?.offline ?? false) {
      sub = TextSpan(text: l.todoOfflineTitle);
    } else if (items == null) {
      sub = TextSpan(text: l.commonLoading);
    } else {
      final counts = todoCounts(items, now);
      if (counts.open == 0) {
        sub = TextSpan(text: items.isEmpty ? l.todoEmpty : l.todoAllDone);
      } else {
        sub = TextSpan(
          text: l.todoOpenCount('${counts.open}'),
          children: [
            if (counts.overdue > 0) ...[
              const TextSpan(text: ' · '),
              TextSpan(
                text: l.todoOverdueShort('${counts.overdue}'),
                style: TextStyle(color: _red, fontWeight: FontWeight.w500),
              ),
            ],
          ],
        );
      }
    }
    return SizedBox(
      height: z.head,
      child: Row(
        children: [
          _disc(context, list, z.disc),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.isEmpty ? list.name : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _title,
                ),
                Text.rich(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _second,
                ),
              ],
            ),
          ),
          if (_canAdd(list)) _plus(context, list),
        ],
      ),
    );
  }

  bool _canAdd(TodoList list) =>
      todoShowsAdd(card.config) &&
      (source?.allowEdit ?? false) &&
      !(source?.offline ?? true) &&
      list.allows(TodoFeature.create);

  /// The plus that adds an item to [list].
  Widget _plus(BuildContext context, TodoList list) => Semantics(
    label: l10n(context).todoAddItemTo(list.name),
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(_add(context, list)),
      child: Container(
        width: z.disc,
        height: z.disc,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: t.box),
        child: Icon(Icons.add_rounded, size: z.disc * .56, color: _muted),
      ),
    ),
  );

  /// One list of a card that switches between several: its mark, its name
  /// and how many items it has open, with a dot when one is overdue.
  Widget _listChip(BuildContext context, TodoList list, bool selected) {
    final items = source?.items(list.entity);
    final counts = items == null ? null : todoCounts(items, now);
    final open = counts?.open ?? list.open ?? 0;
    final height = z.small;
    return Semantics(
      label: list.name,
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The chip of the list shown takes the tap and does nothing, so
        // it does not open the To-do view as the rest of the card does.
        onTap: selected ? () {} : () => onPick(list.entity),
        child: Container(
          height: height,
          padding: const EdgeInsetsDirectional.only(start: 4, end: 10),
          decoration: BoxDecoration(
            color: _fade(
              // Glass is one tint all over, so the chip picked takes more
              // of it to stand apart from the others.
              selected
                  ? t.primary.withValues(
                      alpha: t.glass
                          ? .4
                          : t.dark
                          ? .22
                          : .12,
                    )
                  : t.box,
            ),
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _disc(context, list, height - 8),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  list.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _second.copyWith(
                    color: _ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (open > 0) ...[
                const SizedBox(width: 6),
                if ((counts?.overdue ?? 0) > 0) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _red,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  '$open',
                  style: _second.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The top of a card that switches between [lists]: a chip for each,
  /// as the To-do view has on a small screen, and the plus for the one
  /// [shown]. The card's title goes over them as a label.
  Widget _switcher(
    BuildContext context,
    List<TodoList> lists,
    TodoList shown,
    List<TodoItem>? items,
  ) {
    final l = l10n(context);
    final title = '${card.config['title'] ?? ''}'.trim();
    final status = (source?.offline ?? false)
        ? l.todoOfflineTitle
        : items == null
        ? l.commonLoading
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty)
          SizedBox(
            height: z.pill + 4,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _label,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: (z.head - z.disc) / 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  // The first line of chips level with the plus.
                  padding: EdgeInsets.only(top: (z.disc - z.small) / 2),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final list in lists)
                        _listChip(context, list, list.entity == shown.entity),
                    ],
                  ),
                ),
              ),
              if (_canAdd(shown)) ...[
                const SizedBox(width: 8),
                _plus(context, shown),
              ],
            ],
          ),
        ),
        if (status != null)
          SizedBox(
            height: z.more,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(status, style: _second),
            ),
          ),
      ],
    );
  }

  /// A card with no list to show: never picked, or gone.
  Widget _noList(BuildContext context) {
    final l = l10n(context);
    if (layout == 'compact' || layout == 'count') {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: z.pad),
        child: Row(
          children: [
            Icon(Icons.checklist_rounded, size: z.disc * .6, color: t.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l.todoCardNoList,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _second,
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.all(z.pad + 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.checklist_rounded, size: 32, color: t.muted),
          const SizedBox(height: 8),
          Text(l.todoCardNoList, style: _name, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            l.todoCardNoListHint,
            style: _second,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final src = source;
    if (src == null) return _noList(context);
    if (todoCardOneList.contains(layout)) {
      final drawn = todoCardDrawn(src, card.config, picked);
      final list = drawn.list;
      if (list == null || !list.known) return _noList(context);
      final items = src.items(list.entity);
      return switch (layout) {
        'chips' => _chips(context, list, items, drawn.chips),
        'compact' => _compact(context, list, items),
        'count' => _count(context, list, items),
        _ => _list(context, list, items, drawn.chips),
      };
    }
    final lists = todoCardLists(src.lists, todoPickOf(card.config));
    return layout == 'today' ? _today(context, lists) : _lists(context, lists);
  }

  /// The card's padding around a list. Its head and its last row are
  /// taller than what they show, so less room over and under them leaves
  /// the list's disc as far from the card's top as from its side.
  EdgeInsets get _padding =>
      EdgeInsets.fromLTRB(z.pad, z.pad - 4, z.pad, z.pad - 2);

  /// A list's head, or its chips on a card that switches between [more].
  Widget _top(
    BuildContext context,
    TodoList list,
    List<TodoItem>? items,
    List<TodoList> more,
  ) => more.isEmpty
      ? _head(context, list, items)
      : _switcher(context, more, list, items);

  Widget _list(
    BuildContext context,
    TodoList list,
    List<TodoItem>? items,
    List<TodoList> more,
  ) {
    final l = l10n(context);
    final open = openItems(items ?? const [], TodoSort.manual);
    final done = doneItems(items ?? const []);
    final count = todoItemsOf(card.config);
    final shown = open.take(count).toList();
    final left = open.length - shown.length;
    final dues = todoShowsDue(card.config);
    return Padding(
      padding: _padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _top(context, list, items, more),
          for (final i in shown) _item(context, list, i, due: dues),
          if (left > 0) _more(context, left, indent: z.box + 20),
          if (items != null && items.isEmpty)
            SizedBox(
              height: z.more,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(l.todoCardNothing, style: _second),
              ),
            ),
          if (todoShowsCompleted(card.config))
            for (final i in done.take(5)) _item(context, list, i, due: false),
        ],
      ),
    );
  }

  Widget _chips(
    BuildContext context,
    TodoList list,
    List<TodoItem>? items,
    List<TodoList> more,
  ) {
    final l = l10n(context);
    final open = openItems(items ?? const [], TodoSort.manual);
    final count = todoItemsOf(card.config);
    final shown = open.take(count).toList();
    final left = open.length - shown.length;
    final can = _canCheck(list);
    final radius = BorderRadius.circular(z.chip * .32);
    return Padding(
      padding: _padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _top(context, list, items, more),
          const SizedBox(height: 4),
          if (items != null && items.isEmpty)
            SizedBox(
              height: z.more,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(l.todoCardNothing, style: _second),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final i in shown)
                Semantics(
                  key: ValueKey(i.uid),
                  label: l.todoMarkDone(i.summary),
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: can
                        ? () => unawaited(_toggle(context, list.entity, i))
                        : null,
                    child: Container(
                      height: z.chip,
                      padding: const EdgeInsetsDirectional.only(
                        start: 9,
                        end: 13,
                      ),
                      decoration: BoxDecoration(
                        color: _fade(t.box),
                        borderRadius: radius,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IgnorePointer(
                            child: DashboardCheckbox(
                              scope: scope,
                              value: false,
                              onChanged: can ? (_) {} : null,
                              size: z.box - 4,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              i.summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _name.copyWith(
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (left > 0)
                Container(
                  height: z.chip,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: _muted.withValues(alpha: _muted.a * .4),
                    ),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(l.calendarMore('$left'), style: _second),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// A list's mark as a small dot, with its name where there is room.
  Widget _tag(TodoList list, bool named) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: _color(list)),
      ),
      if (named) ...[
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: Text(
            list.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _second,
          ),
        ),
      ],
    ],
  );

  Widget _today(BuildContext context, List<TodoList> lists) {
    final l = l10n(context);
    final src = source!;
    final byEntity = {for (final list in lists) list.entity: list};
    final items = {
      for (final list in lists) list.entity: ?src.items(list.entity),
    };
    final t0 = todayEntries(
      [for (final list in lists) list.entity],
      items,
      now,
    );
    final all = [...t0.overdue, ...t0.today];
    final shown = all.take(todoItemsOf(card.config)).toList();
    final left = all.length - shown.length;
    final title = '${card.config['title'] ?? ''}'.trim();
    return Padding(
      padding: _padding,
      child: LayoutBuilder(
        builder: (context, box) {
          // The list's name beside its dot only where the row has room.
          final named = box.maxWidth >= 300;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: z.head - 4,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        (title.isEmpty ? l.todoToday : title).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _label,
                      ),
                    ),
                    _pill(l.todoToDoCount('${all.length}')),
                  ],
                ),
              ),
              if (all.isEmpty)
                SizedBox(
                  height: z.row,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(l.todoNothingDue, style: _second),
                  ),
                ),
              for (final e in shown)
                () {
                  final list = byEntity[e.entity]!;
                  final late = todoDue(e.item, now) == TodoDue.overdue;
                  final at = e.item.at;
                  final when = late
                      ? l.todoOverdue
                      : at == null
                      ? ''
                      : todoTime(context, at);
                  return SizedBox(
                    key: ValueKey('${e.entity}/${e.item.uid}'),
                    height: z.row,
                    child: Row(
                      children: [
                        _check(context, list, e.item),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            e.item.summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _name.copyWith(fontWeight: FontWeight.w400),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _tag(list, named),
                        if (when.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Text(
                            when,
                            maxLines: 1,
                            style: _second.copyWith(
                              color: late ? _red : _muted,
                              fontWeight: late
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }(),
              if (left > 0) _more(context, left, indent: z.box + 20),
            ],
          );
        },
      ),
    );
  }

  /// What a list has coming, in a line: how many are overdue, or its next
  /// item and when that is due.
  InlineSpan _next(
    BuildContext context,
    UiStrings l,
    List<TodoItem>? items, {
    ({int open, int overdue})? counts,
  }) {
    if (items == null) return TextSpan(text: l.commonLoading);
    final c = counts ?? todoCounts(items, now);
    if (c.open == 0) {
      return TextSpan(text: items.isEmpty ? l.todoEmpty : l.todoAllDone);
    }
    if (c.overdue > 0) {
      return TextSpan(
        text: l.todoOverdueShort('${c.overdue}'),
        style: TextStyle(color: _red, fontWeight: FontWeight.w500),
      );
    }
    final next = nextOpenItem(items)!;
    // Nothing dated, as on a shopping list: the first few names.
    if (next.due == null) {
      final firstFour = <String>[];
      for (final i in items) {
        if (!i.done) {
          firstFour.add(i.summary);
          if (firstFour.length == 4) break;
        }
      }
      return TextSpan(text: firstFour.join(', '));
    }
    final when = _due(context, l, next);
    return TextSpan(
      text: next.summary,
      children: [
        if (when.text.isNotEmpty) ...[
          const TextSpan(text: ' · '),
          TextSpan(
            text: when.text,
            style: TextStyle(
              color: when.color,
              fontWeight: when.strong ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ],
      ],
    );
  }

  Widget _lists(BuildContext context, List<TodoList> lists) {
    final l = l10n(context);
    final src = source!;
    final perList =
        <
          ({
            TodoList list,
            List<TodoItem>? items,
            ({int open, int overdue})? counts,
            int open,
          })
        >[];
    var open = 0;
    for (final list in lists) {
      final items = src.items(list.entity);
      final counts = items == null ? null : todoCounts(items, now);
      final listOpen = counts == null ? list.open ?? 0 : counts.open;
      open += listOpen;
      perList.add((list: list, items: items, counts: counts, open: listOpen));
    }
    final title = '${card.config['title'] ?? ''}'.trim();
    return Padding(
      padding: _padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: z.head - 4,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    (title.isEmpty ? l.todoTitle : title).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label,
                  ),
                ),
                _pill(l.todoOpenCount('$open')),
              ],
            ),
          ),
          if (lists.isEmpty)
            SizedBox(
              height: z.row,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(l.todoNoLists, style: _second),
              ),
            ),
          for (final entry in perList)
            InkWell(
              key: ValueKey(entry.list.entity),
              borderRadius: BorderRadius.circular(m.radius * .6),
              onTap: runCardAction(scope, {
                'action': 'navigate',
                'navigation_path': 'ks://todo/${entry.list.entity}',
              }, null),
              child: SizedBox(
                height: z.row + 4,
                child: Row(
                  children: [
                    _disc(context, entry.list, z.small),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.list.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _name,
                          ),
                          Text.rich(
                            _next(
                              context,
                              l,
                              entry.items,
                              counts: entry.counts,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _second,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${entry.open}',
                      style: _name.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _compact(BuildContext context, TodoList list, List<TodoItem>? items) {
    final l = l10n(context);
    final title = '${card.config['title'] ?? ''}'.trim();
    final counts = items == null ? null : todoCounts(items, now);
    final open = counts == null ? list.open ?? 0 : counts.open;
    return Padding(
      // The disc keeps the card's inset, as a tile's, and the words at
      // the other end the room words keep.
      padding: EdgeInsetsDirectional.only(start: m.inset, end: m.pad),
      child: LayoutBuilder(
        builder: (context, box) {
          // Half a section wide: the count moves under the name.
          final wide = box.maxWidth >= 240;
          return Row(
            children: [
              _disc(context, list, z.disc),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? list.name : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _title,
                    ),
                    Text.rich(
                      wide
                          ? _next(context, l, items, counts: counts)
                          : TextSpan(text: l.todoOpenCount('$open')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _second,
                    ),
                  ],
                ),
              ),
              if (wide && open > 0) ...[
                const SizedBox(width: 10),
                _pill('$open'),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _count(BuildContext context, TodoList list, List<TodoItem>? items) {
    final l = l10n(context);
    final title = '${card.config['title'] ?? ''}'.trim();
    final counts = items == null
        ? (open: list.open ?? 0, overdue: 0)
        : todoCounts(items, now);
    final done = items == null ? 0 : items.length - counts.open;
    final total = counts.open + done;
    final color = _color(list);
    return Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _disc(context, list, z.small - 4),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title.isEmpty ? list.name : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _title,
                ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${counts.open}',
                style: TextStyle(
                  fontSize: m.title * 1.9,
                  fontWeight: FontWeight.w400,
                  height: 1,
                  color: _ink,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    counts.overdue > 0
                        ? l.todoOverdueShort('${counts.overdue}')
                        : counts.open == 0 && total > 0
                        ? l.todoAllDone
                        : l.todoOpenLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _second.copyWith(
                      color: counts.overdue > 0 ? _red : _muted,
                      fontWeight: counts.overdue > 0
                          ? FontWeight.w500
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
              SizedBox.square(
                dimension: z.disc + 4,
                child: CustomPaint(
                  painter: _RingPainter(
                    share: total == 0 ? 0 : done / total,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How much of a list is done, as a ring in its color.
class _RingPainter extends CustomPainter {
  const _RingPainter({required this.share, required this.color});

  final double share;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    final rect = Offset.zero & size;
    final ring = rect.deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      ring,
      0,
      math.pi * 2,
      false,
      paint..color = color.withValues(alpha: .24),
    );
    if (share > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        math.pi * 2 * share.clamp(0, 1),
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share || old.color != color;
}
