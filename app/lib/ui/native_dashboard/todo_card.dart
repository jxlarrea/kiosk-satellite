import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/calendar/calendar_model.dart' show parseRgb;
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_todo.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback;
import '../../managers/todo/todo_model.dart';
import '../mdi_icon.dart';
import '../toast.dart';
import '../todo_widgets.dart' show todoTime;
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

  double get pad => m.inset + 2;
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
  if (layout == 'count') return 2 * m.rowHeight + m.gap;
  return measuredCardHeights.of(card, width) ??
      TodoSizes(m).estimate(layout, todoItemsOf(card.config));
}

/// Home Assistant's to-do lists on a native dashboard: one list with its
/// checkboxes, its items as chips, what is due today, a row for each
/// list, one row or a count. A checkbox checks an item off and a tap
/// anywhere else opens the To-do view. A Kiosk Satellite card, not one of
/// Home Assistant's.
class TodoCard extends StatefulWidget {
  const TodoCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<TodoCard> createState() => _TodoCardState();
}

class _TodoCardState extends State<TodoCard> {
  DashboardTodo? get _source => widget.scope.manager.todo;
  DashboardTodo? _listened;
  Timer? _tick;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _follow();
  }

  @override
  void didUpdateWidget(TodoCard old) {
    super.didUpdateWidget(old);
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

  void _changed() {
    if (mounted) setState(() {});
  }

  /// While the card shows it keeps its lists' items coming and redraws at
  /// each minute's turn, so due dates turn over. Offstage it lets them go.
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
      final entity = todoEntityOf(config);
      source.watch(this, entities: {?entity});
    } else {
      final pick = todoPickOf(config);
      source.watch(this, entities: pick?.toSet());
    }
    final now = todoCardClock();
    _tick = Timer(
      Duration(seconds: 60 - now.second, milliseconds: 5 - now.millisecond),
      () {
        if (!mounted) return;
        setState(() {});
        _follow();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card;
    final layout = todoLayoutOf(card.config);
    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: runCardAction(scope, tapAction(card, null), null),
        onLongPress: runCardAction(scope, holdAction(card, null), null),
        child: _TodoBody(
          card: card,
          scope: scope,
          source: _source,
          layout: layout,
          now: todoCardClock(),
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
  });

  final DashboardCard card;
  final CardScope scope;
  final DashboardTodo? source;
  final String layout;
  final DateTime now;

  DashboardTheme get t => scope.theme;
  DashboardMetrics get m => scope.metrics;
  TodoSizes get z => TodoSizes(m);

  Color get _red => t.dark ? const Color(0xFFF28B82) : const Color(0xFFC5221F);
  Color get _amber =>
      t.dark ? const Color(0xFFFCC934) : const Color(0xFFB06000);

  TextStyle get _name => scope.bodyText.copyWith(height: 1.3);
  TextStyle get _second => scope.secondaryText.copyWith(height: 1.3);
  TextStyle get _label => TextStyle(
    fontSize: z.label,
    fontWeight: FontWeight.w600,
    letterSpacing: .8,
    height: 1.4,
    color: t.muted,
  );

  /// A list's color, lifted a step on a dark card as the To-do view lifts
  /// it.
  Color _color(TodoList list) {
    // Glass is one tint all over: a color of its own would not read on it.
    if (t.glass) return t.text;
    final rgb = parseRgb(list.color);
    final color = rgb == null
        ? t.primary
        : Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3);
    return t.dark ? Color.lerp(color, Colors.white, .3)! : color;
  }

  /// A list's mark: its person's picture or initial on its color, or its
  /// icon on a tint of it.
  Widget _disc(TodoList list, double size) {
    final color = _color(list);
    if (list.person.isEmpty) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: .2),
        ),
        child: MdiIcon(
          name: list.icon.isEmpty ? todoDefaultIcon : list.icon,
          size: size * .56,
          color: color,
          fallback: Icons.checklist_rounded,
        ),
      );
    }
    final initial = Text(
      list.initial,
      style: TextStyle(
        fontSize: size * .42,
        fontWeight: FontWeight.w600,
        height: 1,
        color: t.dark ? const Color(0xFF1A1B1E) : Colors.white,
      ),
    );
    final picture = source?.picture(list.entity);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      child: picture == null
          ? initial
          : ClipOval(
              child: Image.network(
                picture.url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                headers: picture.headers,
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
      color: t.primary.withValues(alpha: t.dark ? .22 : .12),
      borderRadius: BorderRadius.circular(z.pill / 2),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: TextStyle(
        fontSize: z.label,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: t.primary,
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
    if (due == null) return (text: '', color: t.muted, strong: false);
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
        return (text: l.todoDueTomorrow, color: t.muted, strong: false);
      case TodoDue.thisWeek:
        return (
          text: DateFormat.E().format(due),
          color: t.muted,
          strong: false,
        );
      default:
        return (
          text: due.year == now.year
              ? DateFormat.MMMd().format(due)
              : DateFormat.yMMMd().format(due),
          color: t.muted,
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
        : (text: '', color: t.muted, strong: false);
    return SizedBox(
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
                color: item.done ? t.muted : t.text,
                decoration: item.done ? TextDecoration.lineThrough : null,
                decorationColor: t.muted,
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
    final canAdd =
        todoShowsAdd(card.config) &&
        (source?.allowEdit ?? false) &&
        !(source?.offline ?? true) &&
        list.allows(TodoFeature.create);
    return SizedBox(
      height: z.head,
      child: Row(
        children: [
          _disc(list, z.disc),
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
                  style: _name,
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
          if (canAdd)
            Semantics(
              label: l.todoAddItemTo(list.name),
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_add(context, list)),
                child: Container(
                  width: z.disc,
                  height: z.disc,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.box,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: z.disc * .56,
                    color: t.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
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
      final entity = todoEntityOf(card.config);
      final list = entity == null ? null : src.list(entity);
      if (list == null || !list.known) return _noList(context);
      final items = src.items(list.entity);
      return Opacity(
        opacity: src.offline ? .6 : 1,
        child: switch (layout) {
          'chips' => _chips(context, list, items),
          'compact' => _compact(context, list, items),
          'count' => _count(context, list, items),
          _ => _list(context, list, items),
        },
      );
    }
    final lists = todoCardLists(src.lists, todoPickOf(card.config));
    return Opacity(
      opacity: src.offline ? .6 : 1,
      child: layout == 'today'
          ? _today(context, lists)
          : _lists(context, lists),
    );
  }

  EdgeInsets get _padding =>
      EdgeInsets.fromLTRB(z.pad, z.pad - 4, z.pad, z.pad - 2);

  Widget _list(BuildContext context, TodoList list, List<TodoItem>? items) {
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
          _head(context, list, items),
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

  Widget _chips(BuildContext context, TodoList list, List<TodoItem>? items) {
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
          _head(context, list, items),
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
                        color: t.box,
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
                    border: Border.all(color: t.muted.withValues(alpha: .4)),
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
                              color: late ? _red : t.muted,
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
  InlineSpan _next(BuildContext context, UiStrings l, List<TodoItem>? items) {
    if (items == null) return TextSpan(text: l.commonLoading);
    final counts = todoCounts(items, now);
    if (counts.open == 0) {
      return TextSpan(text: items.isEmpty ? l.todoEmpty : l.todoAllDone);
    }
    if (counts.overdue > 0) {
      return TextSpan(
        text: l.todoOverdueShort('${counts.overdue}'),
        style: TextStyle(color: _red, fontWeight: FontWeight.w500),
      );
    }
    final next = openItems(items, TodoSort.due).first;
    // Nothing dated, as on a shopping list: the first few names.
    if (next.due == null) {
      return TextSpan(
        text: [
          for (final i in openItems(items, TodoSort.manual).take(4)) i.summary,
        ].join(', '),
      );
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
    var open = 0;
    for (final list in lists) {
      final items = src.items(list.entity);
      open += items == null ? list.open ?? 0 : todoCounts(items, now).open;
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
          for (final list in lists)
            () {
              final items = src.items(list.entity);
              final count = items == null
                  ? list.open ?? 0
                  : todoCounts(items, now).open;
              return InkWell(
                borderRadius: BorderRadius.circular(m.radius * .6),
                onTap: runCardAction(scope, {
                  'action': 'navigate',
                  'navigation_path': 'ks://todo/${list.entity}',
                }, null),
                child: SizedBox(
                  height: z.row + 4,
                  child: Row(
                    children: [
                      _disc(list, z.small),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              list.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _name,
                            ),
                            Text.rich(
                              _next(context, l, items),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _second,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$count',
                        style: _name.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }

  Widget _compact(BuildContext context, TodoList list, List<TodoItem>? items) {
    final l = l10n(context);
    final title = '${card.config['title'] ?? ''}'.trim();
    final open = items == null ? list.open ?? 0 : todoCounts(items, now).open;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: m.inset - 2, end: m.inset),
      child: LayoutBuilder(
        builder: (context, box) {
          // Half a section wide: the count moves under the name.
          final wide = box.maxWidth >= 240;
          return Row(
            children: [
              _disc(list, z.disc),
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
                      style: _name,
                    ),
                    Text.rich(
                      wide
                          ? _next(context, l, items)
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
      padding: EdgeInsets.all(z.pad - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _disc(list, z.small - 4),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title.isEmpty ? list.name : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _name,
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
                  color: t.text,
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
                      color: counts.overdue > 0 ? _red : t.muted,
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
