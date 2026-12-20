import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/generated/ui_strings.dart';
import '../l10n/messages.dart';
import '../managers/settings/definitions.dart' as defs;
import '../managers/todo/todo_manager.dart';
import '../managers/todo/todo_model.dart';
import 'calendar_overlay.dart' show CalendarLayout, calendarGround;
import 'compass/compass_center.dart';
import 'compass/compass_touch_claims.dart';
import 'kit.dart';
import 'theme.dart';
import 'toast.dart';
import 'todo_editor.dart';
import 'todo_widgets.dart';

/// Home Assistant's to-do lists as a full screen overlay: the lists in a
/// rail on a roomy screen and as chips on a short or a narrow one, the
/// items of the one in hand with their checkboxes and due dates, and Today
/// and Upcoming, which collect the dated items of every list. Shown
/// through [TodoManager.visible], so the kiosk menu, a card, the remote
/// admin and Settings open the same one.
class TodoOverlay extends StatelessWidget {
  const TodoOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: container.todo.visible,
    builder: (context, visible, _) {
      if (!visible) return const SizedBox.shrink();
      return Positioned.fill(child: TodoScreen(container: container));
    },
  );
}

/// One row of the view: an item and the list it is on.
typedef _Entry = TodoEntry;

/// A run of rows under an optional heading.
class _Section {
  const _Section({
    required this.rows,
    this.heading,
    this.late = false,
    this.done = false,
    this.reorder = false,
  });

  final List<_Entry> rows;
  final String? heading;

  /// The heading reads in the overdue color.
  final bool late;

  /// The Completed section: it folds and offers Clear.
  final bool done;

  /// The rows drag by their handle.
  final bool reorder;
}

/// What the Calendar view asks of the To-do view it draws inside itself:
/// the lists with **Show to-do lists** on.
class TodoPanelSpec {
  const TodoPanelSpec({this.lists = const {}, this.onClose, this.hold});

  /// The lists it keeps to. Empty is every list this kiosk shows.
  final Set<String> lists;

  /// A sheet over a small calendar has a close button, which calls this.
  /// The panel beside a wide one has none.
  final VoidCallback? onClose;

  /// Opens a dialog of the lists as the Calendar opens its own, so the
  /// calendar stays open under it and takes it down when it closes.
  final Future<void> Function(Future<void> Function() open)? hold;
}

class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key, required this.container, this.panel});

  final AppContainer container;

  /// Set by the Calendar view: the same lists, chips, rows, editor and add
  /// field in a column the width of a phone, with no ground, eyebrow or
  /// idle close of its own. The surface under it is the Calendar's.
  final TodoPanelSpec? panel;

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  AppContainer get c => widget.container;
  TodoManager get todo => c.todo;
  bool get _panel => widget.panel != null;

  /// The lists this screen has: the kiosk's, or the Calendar view's pick
  /// of them. A pick with none of them left is every list again.
  List<TodoList> get _lists =>
      todoPanelLists(todo.shown, widget.panel?.lists ?? const {});

  late String _list;
  Timer? _idle;
  Timer? _rollover;
  StreamSubscription<SettingChanged>? _settingsSub;
  StreamSubscription<ActiveUserChanged>? _activeUserSub;
  StreamSubscription<UsersDirectoryChanged>? _usersDirSub;
  final _add = TextEditingController();
  final _addFocus = FocusNode();
  bool _shown = true;
  bool _shortLayout = false;

  late final Listenable _dataChanges = Listenable.merge([
    todo.lists,
    todo.items,
    todo.link,
    todo.directory,
  ]);

  /// The list a new item on Today goes on.
  String? _addTo;

  /// The Completed section is open.
  bool _doneOpen = true;

  /// The dialogs open over the view, whose touches are reported while one
  /// is up.
  int _dialogs = 0;
  bool _hearing = false;

  /// The person whose list this screen last showed because of their face,
  /// for the action card: once per person while the view is open.
  String? _focusedFor;
  Timer? _touchHold;
  static const _focusHold = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    // The lists in the Calendar view are nobody's opening of the To-do
    // view: they start on their own, whatever was asked of it last.
    final asked = _panel ? null : todo.opening;
    _list = todo.startList(fresh: _panel, among: _panel ? _lists : null);
    // A list that was asked for is nobody's face at work.
    if (asked == null) _announceFocus();
    todo.focus.addListener(_onFace);
    todo.items.addListener(_scheduleRollover);
    todo.watch(this);
    if (!_panel) todo.reopened.addListener(_reopen);
    _addFocus.addListener(_onFocus);
    _armIdle();
    _scheduleRollover();
    _settingsSub = c.bus.on<SettingChanged>().listen((e) {
      if (e.key.startsWith('todo.')) _rebuild();
    });
    _activeUserSub = c.bus.on<ActiveUserChanged>().listen((_) {
      if (!mounted) return;
      _touchHold?.cancel();
      _focusedFor = null;
      final currentAllowed = _smart || _lists.any((l) => l.entity == _list);
      if (!currentAllowed) {
        _add.clear();
        _addFocus.unfocus();
      }
      if (!currentAllowed || (!_addFocus.hasFocus && _dialogs == 0)) {
        final next = todo.startList(fresh: true, among: _panel ? _lists : null);
        if (next != _list) {
          _add.clear();
          _list = next;
          _doneOpen = true;
        }
      }
      setState(() {});
    });
    _usersDirSub = c.bus.on<UsersDirectoryChanged>().listen((_) {
      if (!mounted) return;
      if (!_smart && !_lists.any((l) => l.entity == _list)) {
        _add.clear();
        _addFocus.unfocus();
        _list = todo.startList(fresh: true, among: _panel ? _lists : null);
        _doneOpen = true;
      }
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown == _shown) return;
    _shown = shown;
    if (shown) {
      todo.watch(this);
      _scheduleRollover();
    } else {
      _rollover?.cancel();
      _rollover = null;
      todo.unwatch(this);
    }
  }

  @override
  void dispose() {
    _idle?.cancel();
    _rollover?.cancel();
    _settingsSub?.cancel();
    _activeUserSub?.cancel();
    _usersDirSub?.cancel();
    _hearDialogs(false);
    _touchHold?.cancel();
    todo.focus.removeListener(_onFace);
    todo.items.removeListener(_scheduleRollover);
    if (!_panel) todo.reopened.removeListener(_reopen);
    _addFocus.removeListener(_onFocus);
    todo.unwatch(this);
    _add.dispose();
    _addFocus.dispose();
    super.dispose();
  }

  void _scheduleRollover() {
    _rollover?.cancel();
    _rollover = null;
    if (!_shown) return;
    final wait = nextTodoRollover([
      for (final list in todo.items.value.values) ...list,
    ], DateTime.now());
    _rollover = Timer(wait, () {
      if (!mounted) return;
      _scheduleRollover();
      _rebuild();
    });
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _reopen() {
    if (!mounted) return;
    final asked = todo.opening;
    setState(() => _list = todo.startList());
    // Opened again: the person in front of it gets the card again.
    _touchHold?.cancel();
    _focusedFor = null;
    if (asked == null) _announceFocus();
  }

  /// Focus on who is at the kiosk: moves to the list of the person Face
  /// Recognition names, once for each person while the view is open and
  /// once the last touch is [_focusHold] old. The hold calls this again
  /// when it ends.
  void _onFace() {
    if (!mounted || (_touchHold?.isActive ?? false)) return;
    final lead = todo.focus.value;
    final who = todo.focusPerson;
    if (lead == null || who == null || who.id == _focusedFor) return;
    // Their list is not among the ones the calendar shows: nothing moves.
    if (_panel && !_lists.any((l) => l.entity == lead)) return;
    // Someone typing or in a dialog keeps their place for now.
    if (_addFocus.hasFocus || _dialogs > 0) {
      _touch();
      return;
    }
    if (_list != lead) {
      _add.clear();
      setState(() {
        _list = lead;
        _doneOpen = true;
      });
    }
    _announceFocus();
  }

  /// Vision Match's action card, the standard sign that a face changed
  /// something: when the view first shows a person their list. Skipped when
  /// embedded as the Calendar view's To-do panel so Calendar's own card stays
  /// on screen.
  void _announceFocus() {
    if (_panel) return;
    final who = todo.focusPerson;
    if (who == null || who.id == _focusedFor) return;
    if (_list != todo.focus.value) return;
    _focusedFor = who.id;
    c.bus.publish(FaceTodoFocused(id: who.id, name: who.name));
  }

  /// Someone touched the view.
  void _touch() {
    _touchHold?.cancel();
    _touchHold = Timer(_focusHold, _onFace);
  }

  void _onFocus() {
    _armIdle();
    // Only the short layout swaps its header row when the add field
    // focuses, and the Calendar's lists move the field over the keyboard.
    if (_shortLayout || _panel) _rebuild();
  }

  void _armIdle() {
    _idle?.cancel();
    // Typing happens on the keyboard, out of this screen's reach, and a
    // Compass view goes when Return to center says so. The lists in the
    // Calendar view close with the calendar.
    if (_panel) return;
    if (_addFocus.hasFocus || _dialogs > 0 || todo.compassView.value) return;
    final minutes =
        int.tryParse(c.settings.get(defs.todoIdleCloseMinutes)) ?? 0;
    if (minutes <= 0) return;
    _idle = Timer(Duration(minutes: minutes), () {
      if (!todo.compassView.value) todo.visible.value = false;
    });
  }

  /// While a dialog is open the view does not close for idle.
  Future<void> _hold(Future<void> Function() open) async {
    if (widget.panel?.hold case final hold?) return hold(open);
    if (_dialogs++ == 0) _hearDialogs(true);
    _idle?.cancel();
    try {
      await open();
    } finally {
      if (--_dialogs == 0) {
        _hearDialogs(false);
        if (mounted) _armIdle();
      }
    }
  }

  /// Dialogs are routes above the kiosk screen, out of reach of the
  /// Listener that reports its touches. Report theirs the same way while
  /// one is up, so the screensaver's idle clock hears someone at work.
  void _hearDialogs(bool on) {
    if (on == _hearing) return;
    _hearing = on;
    final router = GestureBinding.instance.pointerRouter;
    if (on) {
      router.addGlobalRoute(_reportTouch);
    } else {
      router.removeGlobalRoute(_reportTouch);
    }
  }

  void _reportTouch(PointerEvent event) {
    if (event is PointerDownEvent) {
      c.bus.publish(const ActivityDetected(source: 'touch'));
    }
  }

  void _select(String list) {
    if (list == _list) return;
    _add.clear();
    _addFocus.unfocus();
    setState(() {
      _list = list;
      _doneOpen = true;
    });
    // The list open last is the To-do view's own.
    if (!_panel) todo.remember(list);
  }

  void _foldDone() => setState(() => _doneOpen = !_doneOpen);

  bool get _smart => _list == todoSmartToday || _list == todoSmartUpcoming;

  // ── Changes ───────────────────────────────────────────────────────────

  void _failed(OverlayState overlay, UiStrings s) =>
      showToastIn(overlay, title: s.todoChangeFailed, kind: ToastKind.error);

  Future<void> _toggle(_Entry e) async {
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final done = !e.item.done;
    try {
      await todo.setDone(e.entity, e.item, done);
      if (!done) return;
      // A stray tap on a wall panel costs nothing: Undo opens it again.
      showToastIn(
        overlay,
        title: e.item.summary,
        message: s.todoMarkedDone,
        kind: ToastKind.success,
        duration: const Duration(seconds: 5),
        actionLabel: s.todoUndo,
        onAction: () => unawaited(
          todo
              .setDone(e.entity, e.item.copyWith(done: true), false)
              .catchError((Object _) => _failed(overlay, s)),
        ),
      );
    } catch (_) {
      _failed(overlay, s);
    }
  }

  Future<void> _submit(String entity, {bool today = false}) async {
    final text = _add.text.trim();
    if (text.isEmpty) return;
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final now = DateTime.now();
    _add.clear();
    // The keyboard goes away, so the list shows the new item.
    _addFocus.unfocus();
    try {
      await todo.addItem(
        entity,
        text,
        due: today ? DateTime(now.year, now.month, now.day) : null,
      );
    } catch (_) {
      _failed(overlay, s);
    }
  }

  Future<void> _again(String entity, TodoItem item) async {
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    _add.clear();
    // As after typing an item: the list shows it back among the open ones.
    _addFocus.unfocus();
    try {
      await todo.setDone(entity, item, false);
    } catch (_) {
      _failed(overlay, s);
    }
  }

  Future<void> _move(
    String entity,
    List<TodoItem> open,
    int from,
    int to,
  ) async {
    if (from == to) return;
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final item = open[from];
    final rest = [...open]..removeAt(from);
    try {
      await todo.moveItem(entity, item, to == 0 ? null : rest[to - 1]);
    } catch (_) {
      _failed(overlay, s);
    }
  }

  Future<void> _clearCompleted(String entity, int count) async {
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    await _hold(() async {
      final ok = await showConfirmDialog(
        context,
        title: s.todoClearCompleted,
        message: s.todoClearCompletedConfirm('$count'),
        confirmLabel: s.commonClear,
        destructive: true,
      );
      if (!ok) return;
      try {
        await todo.clearCompleted(entity);
      } catch (_) {
        _failed(overlay, s);
      }
    });
  }

  void _edit(_Entry e) =>
      unawaited(_hold(() => showTodoEditor(context, c, e.entity, e.item)));

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_panel) return _buildPanel(context);
    final theme = Theme.of(context);
    final layout = todoLayout(MediaQuery.sizeOf(context));
    _shortLayout = layout == CalendarLayout.short;
    final s = l10n(context);
    final compact = layout != CalendarLayout.roomy;
    return Listener(
      onPointerDown: (_) {
        _armIdle();
        _touch();
      },
      child: GestureDetector(
        // The ground only shields the dashboard underneath, and a tap on
        // it puts the keyboard away.
        behavior: HitTestBehavior.opaque,
        onTap: _addFocus.unfocus,
        child: Material(
          color: calendarGround(theme),
          child: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: _dataChanges,
                    builder: (context, _) => _body(context, layout),
                  ),
                ),
                Positioned(
                  top: compact ? 12 : 20,
                  left: compact ? 16 : 28,
                  child: KsEyebrow(label: s.todoTitle, compact: compact),
                ),
                Positioned(
                  top: compact ? 0 : 8,
                  right: compact ? 4 : 8,
                  // Left out while the view is the Compass center, where
                  // closing it would only open it again.
                  child: CompassCenterHides(
                    container: c,
                    kind: 'todo',
                    child: IconButton(
                      tooltip: s.commonClose,
                      iconSize: 28,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      color: theme.colorScheme.onSurfaceVariant,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => compassClose(
                        c,
                        'todo',
                        () => todo.visible.value = false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── In the Calendar view ──────────────────────────────────────────────

  /// The lists as the Calendar view draws them: a column the width of a
  /// phone. The To-do label with the arrow that opens the To-do view, the
  /// chips, the counts, the rows and the add field at the foot, which
  /// moves under the chips while someone types so the keyboard does not
  /// cover it.
  Widget _buildPanel(BuildContext context) => Listener(
    onPointerDown: (_) => _touch(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _addFocus.unfocus,
      child: ListenableBuilder(
        listenable: _dataChanges,
        builder: (context, _) => _panelBody(context),
      ),
    ),
  );

  Widget _panelBody(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final spec = widget.panel!;
    final shown = _lists;
    final current = shown.isEmpty
        ? todoSmartToday
        : _smart || shown.any((l) => l.entity == _list)
        ? _list
        : todoSmartToday;
    final top = SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 20),
          Expanded(
            child: Text(
              s.todoTitle.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .8,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: s.todoOpenRow,
            icon: const Icon(Icons.open_in_full_rounded, size: 22),
            color: scheme.onSurfaceVariant,
            onPressed: () => unawaited(todo.open(list: current)),
          ),
          if (spec.onClose != null)
            IconButton(
              tooltip: s.commonClose,
              icon: const Icon(Icons.close_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: spec.onClose,
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
    if (shown.isEmpty) {
      // Home Assistant has none, or has not answered yet.
      final offline = todo.link.value == TodoLink.offline;
      final loading = todo.directory.value == null && !offline;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          top,
          Expanded(
            child: Center(
              child: loading
                  ? const SizedBox.shrink()
                  : offline
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: _OfflineBanner(dense: true),
                    )
                  : _Message(
                      icon: Icons.checklist_rounded,
                      title: s.todoNoLists,
                      hint: s.todoNoListsHint,
                    ),
            ),
          ),
        ],
      );
    }
    const layout = CalendarLayout.narrow;
    final now = DateTime.now();
    final view = _View.of(c, s, current, shown, now, doneOpen: _doneOpen);
    final addRow = _addRow(context, view, layout);
    final offline = todo.link.value == TodoLink.offline;
    final adding = _addFocus.hasFocus && addRow != null;
    final field = addRow == null
        ? null
        : KeyedSubtree(key: _panelAddKey, child: addRow);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        SizedBox(
          height: 36,
          child: _Chips(
            container: c,
            lists: shown,
            selected: current,
            smart: view.smartCounts,
            now: now,
            onSelect: _select,
            inset: 16,
          ),
        ),
        if (adding)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: field,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Text.rich(
            _countsOf(context, view, layout, now, dated: false),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
          ),
        ),
        if (offline)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: _OfflineBanner(dense: true),
          ),
        Expanded(
          child: _Sections(
            state: this,
            view: view,
            layout: layout,
            now: now,
            offline: offline,
            bare: true,
          ),
        ),
        if (!adding && field != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: field,
          )
        else
          const SizedBox(height: 8),
      ],
    );
  }

  /// Keeps the add field's text and caret as it moves over the keyboard.
  final _panelAddKey = GlobalKey();

  Widget _body(BuildContext context, CalendarLayout layout) {
    final s = l10n(context);
    final shown = todo.shown;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (shown.isEmpty) {
      // Home Assistant has none, or has not answered yet.
      final loading =
          todo.directory.value == null && todo.link.value != TodoLink.offline;
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 72, 16, 16 + keyboard),
        child: Center(
          child: loading
              ? const SizedBox.shrink()
              : todo.link.value == TodoLink.offline
              ? ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: const _OfflineBanner(),
                )
              : _Message(
                  icon: Icons.checklist_rounded,
                  title: s.todoNoLists,
                  hint: s.todoNoListsHint,
                ),
        ),
      );
    }
    // The list in hand left the kiosk: back to Today.
    final current = _smart || shown.any((l) => l.entity == _list)
        ? _list
        : todoSmartToday;
    final now = DateTime.now();
    final view = _View.of(c, s, current, shown, now, doneOpen: _doneOpen);
    final addRow = _addRow(context, view, layout);
    final offline = todo.link.value == TodoLink.offline;
    final sections = _Sections(
      state: this,
      view: view,
      layout: layout,
      now: now,
      offline: offline,
    );
    switch (layout) {
      case CalendarLayout.roomy:
        final again = _againRow(view, bottomGap: 16);
        return Padding(
          padding: EdgeInsets.fromLTRB(28, 68, 56, keyboard),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 288,
                child: _Rail(
                  container: c,
                  lists: shown,
                  selected: current,
                  smart: view.smartCounts,
                  now: now,
                  onSelect: _select,
                ),
              ),
              const SizedBox(width: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (offline) ...[
                      const _OfflineBanner(),
                      const SizedBox(height: 12),
                    ],
                    _Header(
                      view: view,
                      layout: layout,
                      now: now,
                      menu: _menu(view),
                    ),
                    const SizedBox(height: 16),
                    if (addRow != null) ...[addRow, const SizedBox(height: 16)],
                    ?again,
                    Expanded(child: sections),
                  ],
                ),
              ),
            ],
          ),
        );
      case CalendarLayout.short:
        final adding = _addFocus.hasFocus && addRow != null;
        final again = adding ? _againRow(view, topGap: 8) : null;
        return Stack(
          children: [
            if (!adding)
              Positioned(
                top: 6,
                left: 104,
                right: 56,
                height: 36,
                child: _Chips(
                  container: c,
                  lists: shown,
                  selected: current,
                  smart: view.smartCounts,
                  now: now,
                  onSelect: _select,
                ),
              ),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 50, 16, keyboard),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 46,
                      child: adding
                          ? Row(
                              children: [
                                Expanded(child: addRow),
                                TextButton(
                                  onPressed: () {
                                    _add.clear();
                                    _addFocus.unfocus();
                                  },
                                  child: Text(s.commonCancel),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Flexible(
                                  child: _Header(
                                    view: view,
                                    layout: layout,
                                    now: now,
                                    menu: null,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                if (addRow != null)
                                  SizedBox(width: 300, child: addRow)
                                else
                                  const Spacer(),
                                ?_menu(view),
                              ],
                            ),
                    ),
                    if (offline) ...[
                      const SizedBox(height: 6),
                      const _OfflineBanner(dense: true),
                    ],
                    ?again,
                    const SizedBox(height: 8),
                    Expanded(child: sections),
                  ],
                ),
              ),
            ),
          ],
        );
      case CalendarLayout.narrow:
        final again = _againRow(view, bottomGap: 12);
        return Stack(
          children: [
            Positioned(
              top: 56,
              left: 0,
              right: 0,
              height: 36,
              child: _Chips(
                container: c,
                lists: shown,
                selected: current,
                smart: view.smartCounts,
                now: now,
                onSelect: _select,
                inset: 16,
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 104, 12, keyboard),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (offline) ...[
                      const _OfflineBanner(dense: true),
                      const SizedBox(height: 8),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _Header(
                        view: view,
                        layout: layout,
                        now: now,
                        menu: _menu(view),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (addRow != null) ...[addRow, const SizedBox(height: 12)],
                    ?again,
                    Expanded(child: sections),
                  ],
                ),
              ),
            ),
          ],
        );
    }
  }

  /// The add field, or null where nothing can be added: Upcoming, a list
  /// that takes no new items or Settings' switch off.
  Widget? _addRow(BuildContext context, _View view, CalendarLayout layout) {
    if (!todo.allowEdit || view.smart == todoSmartUpcoming) return null;
    final s = l10n(context);
    final today = view.smart == todoSmartToday;
    String? target = view.list?.entity;
    Widget? pick;
    if (today) {
      final takers = [
        for (final l in _lists)
          if (l.allows(TodoFeature.create)) l,
      ];
      if (takers.isEmpty) return null;
      final lead = todo.focus.value;
      target = takers.any((l) => l.entity == _addTo)
          ? _addTo
          : takers.any((l) => l.entity == lead)
          ? lead
          : takers.first.entity;
      final picked = takers.firstWhere((l) => l.entity == target);
      pick = takers.length < 2
          ? null
          : PopupMenuButton<String>(
              tooltip: s.todoAddListLabel,
              onSelected: (entity) => setState(() => _addTo = entity),
              itemBuilder: (_) => [
                for (final l in takers)
                  PopupMenuItem(value: l.entity, child: Text(l.name)),
              ],
              child: _PickBox(text: picked.name),
            );
    } else if (view.list == null || !view.list!.allows(TodoFeature.create)) {
      return null;
    }
    final entity = target!;
    return _AddField(
      controller: _add,
      focusNode: _addFocus,
      // Where the field is short the hint is too: beside the list picker
      // the longer one would be cut.
      hint: today && layout != CalendarLayout.short && !_panel
          ? s.todoAddForToday
          : s.todoAddItem,
      dense: layout != CalendarLayout.roomy,
      trailing: pick,
      onSubmit: () => unawaited(_submit(entity, today: today)),
    );
  }

  /// Add again: the completed items of the list in hand, narrowed to what
  /// is typed without rebuilding the rest of the screen on keystrokes.
  Widget? _againRow(_View view, {double topGap = 0, double bottomGap = 0}) {
    final list = view.list;
    final items = view.items;
    if (list == null ||
        items == null ||
        !todo.allowEdit ||
        !c.settings.get(defs.todoAddAgain) ||
        !list.allows(TodoFeature.update) ||
        addAgainItems(items).isEmpty) {
      return null;
    }
    return _AgainStrip(
      controller: _add,
      items: items,
      topGap: topGap,
      bottomGap: bottomGap,
      onTap: (item) => unawaited(_again(list.entity, item)),
    );
  }

  Widget? _menu(_View view) {
    final list = view.list;
    if (list == null) return null;
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final sort = c.settings.get(defs.todoSort);
    final showDone = c.settings.get(defs.todoShowCompleted);
    final doneCount = doneItems(view.items ?? const []).length;
    final canClear =
        todo.allowDelete && list.allows(TodoFeature.delete) && doneCount > 0;
    PopupMenuItem<String> radio(String value, String label) => PopupMenuItem(
      value: 'sort:$value',
      child: Row(
        children: [
          Icon(
            sort == value
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 22,
            color: sort == value ? scheme.primary : scheme.outline,
          ),
          const SizedBox(width: 14),
          Text(label),
        ],
      ),
    );
    return PopupMenuButton<String>(
      tooltip: s.todoMore,
      icon: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant),
      onSelected: (value) {
        if (value.startsWith('sort:')) {
          unawaited(c.settings.set(defs.todoSort, value.substring(5)));
        } else if (value == 'done') {
          unawaited(c.settings.set(defs.todoShowCompleted, !showDone));
        } else if (value == 'clear') {
          unawaited(_clearCompleted(list.entity, doneCount));
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: 36,
          child: Text(
            s.todoSortBy.toUpperCase(),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: .8,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        radio('manual', s.todoSortManual),
        radio('due', s.todoSortDue),
        radio('name', s.todoSortName),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'done',
          child: Row(
            children: [
              Expanded(child: Text(s.todoShowCompleted)),
              IgnorePointer(
                child: Switch(value: showDone, onChanged: (_) {}),
              ),
            ],
          ),
        ),
        if (canClear)
          PopupMenuItem(
            value: 'clear',
            child: Text(
              s.todoClearCompleted,
              style: TextStyle(color: scheme.error),
            ),
          ),
      ],
    );
  }
}

/// What the view draws for the list in hand, worked out once per build.
class _View {
  _View({
    required this.title,
    required this.sections,
    required this.smartCounts,
    this.smart,
    this.list,
    this.items,
    this.open = 0,
    this.overdue = 0,
    this.done = 0,
    this.subtitle,
    this.message,
  });

  /// [todoSmartToday], [todoSmartUpcoming] or null for a list.
  final String? smart;
  final TodoList? list;

  /// The list's items, null while they load.
  final List<TodoItem>? items;
  final String title;
  final String? subtitle;
  final int open, overdue, done;
  final List<_Section> sections;
  final ({int today, bool late, int upcoming}) smartCounts;

  /// Shown in place of the rows: nothing here, all done, nothing due.
  final ({IconData icon, String title, String hint, bool listColor})? message;

  static _View of(
    AppContainer c,
    UiStrings s,
    String current,
    List<TodoList> shown,
    DateTime now, {
    required bool doneOpen,
  }) {
    final todo = c.todo;
    final all = todo.items.value;
    final order = [for (final l in shown) l.entity];
    final countsAll = smartTodoCounts(order, all, now);
    if (current == todoSmartToday) {
      final t = todayEntries(order, all, now);
      final count = t.overdue.length + t.today.length;
      return _View(
        smart: current,
        title: s.todoToday,
        subtitle: s.todoToDoCount('$count'),
        open: count,
        overdue: t.overdue.length,
        smartCounts: (
          today: count,
          late: t.overdue.isNotEmpty,
          upcoming: countsAll.upcoming,
        ),
        sections: [
          if (t.overdue.isNotEmpty)
            _Section(
              rows: t.overdue,
              heading: s.todoOverdueCount('${t.overdue.length}'),
              late: true,
            ),
          if (t.today.isNotEmpty)
            _Section(
              rows: t.today,
              heading: s.todoDueTodayCount('${t.today.length}'),
            ),
        ],
        message: count > 0
            ? null
            : (
                icon: Icons.event_available_rounded,
                title: s.todoNothingDue,
                hint: s.todoNothingDueHint,
                listColor: false,
              ),
      );
    }
    if (current == todoSmartUpcoming) {
      final days = upcomingEntries(order, all, now);
      final count = days.fold<int>(0, (n, d) => n + d.entries.length);
      return _View(
        smart: current,
        title: s.todoUpcoming,
        subtitle: s.todoToDoCount('$count'),
        open: count,
        smartCounts: (
          today: countsAll.today,
          late: countsAll.late,
          upcoming: count,
        ),
        sections: [
          for (final d in days)
            _Section(
              rows: d.entries,
              heading: todoDaysBetween(now, d.day) == 1
                  ? s.todoDueTomorrow
                  : todoDateFormat('MMMEd').format(d.day),
            ),
        ],
        message: count > 0
            ? null
            : (
                icon: Icons.event_available_rounded,
                title: s.todoNothingDue,
                hint: s.todoNothingDueHint,
                listColor: false,
              ),
      );
    }
    final list = shown.firstWhere((l) => l.entity == current);
    final items = all[current];
    if (items == null) {
      return _View(
        list: list,
        title: list.name,
        sections: const [],
        smartCounts: countsAll,
      );
    }
    final sort = TodoSort.parse(c.settings.get(defs.todoSort));
    final open = openItems(items, sort);
    final done = doneItems(items);
    final counts = todoCounts(items, now);
    final showDone = c.settings.get(defs.todoShowCompleted);
    final manual =
        sort == TodoSort.manual &&
        todo.allowEdit &&
        list.allows(TodoFeature.move) &&
        open.length > 1;
    return _View(
      list: list,
      items: items,
      title: list.name,
      open: open.length,
      overdue: counts.overdue,
      done: done.length,
      smartCounts: countsAll,
      sections: [
        if (open.isNotEmpty)
          _Section(
            rows: [for (final i in open) (entity: current, item: i)],
            reorder: manual,
          ),
        if (showDone && done.isNotEmpty)
          _Section(
            rows: doneOpen
                ? [for (final i in done) (entity: current, item: i)]
                : const [],
            heading: s.todoCompletedCount('${done.length}'),
            done: true,
          ),
      ],
      message: open.isNotEmpty
          ? null
          : done.isEmpty
          ? (
              icon: Icons.playlist_add_rounded,
              title: s.todoEmptyTitle,
              hint: list.allows(TodoFeature.create) && todo.allowEdit
                  ? s.todoEmptyHint
                  : '',
              listColor: true,
            )
          : (
              icon: Icons.done_all_rounded,
              title: s.todoAllDone,
              hint: s.todoAllDoneHint,
              listColor: true,
            ),
    );
  }
}

/// The card surface the rows stand on, a step off the ground. The light
/// ground is nearly white, so the card takes a hairline there.
BoxDecoration _cardDecoration(BuildContext context, {double radius = 24}) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  return BoxDecoration(
    color: dark
        ? theme.colorScheme.surfaceContainer
        : theme.colorScheme.surfaceContainerLowest,
    borderRadius: BorderRadius.circular(radius),
    border: dark ? null : Border.all(color: theme.colorScheme.outlineVariant),
  );
}

/// The counts of the list in hand: what is open and overdue on a list,
/// how much there is to do on Today and Upcoming. Today leads with the
/// date unless [dated] is false, as beside a calendar, which has it.
InlineSpan _countsOf(
  BuildContext context,
  _View view,
  CalendarLayout layout,
  DateTime now, {
  bool dated = true,
}) {
  final s = l10n(context);
  final scheme = Theme.of(context).colorScheme;
  final late = TextStyle(color: scheme.error, fontWeight: FontWeight.w500);
  if (view.smart != null) {
    final date = todoDateFormat(
      layout == CalendarLayout.roomy ? 'MMMMEEEEd' : 'MMMEd',
    ).format(now);
    return TextSpan(
      text: view.smart == todoSmartToday && dated
          ? '$date · ${view.subtitle}'
          : view.subtitle,
      children: [
        if (!dated && view.overdue > 0) ...[
          const TextSpan(text: ' · '),
          TextSpan(text: s.todoOverdueShort('${view.overdue}'), style: late),
        ],
      ],
    );
  }
  if (view.items == null) return const TextSpan(text: '');
  if (view.open == 0) {
    return TextSpan(text: view.done == 0 ? s.todoEmpty : s.todoAllDone);
  }
  return TextSpan(
    text: s.todoOpenCount('${view.open}'),
    children: [
      if (view.overdue > 0) ...[
        const TextSpan(text: ' · '),
        TextSpan(text: s.todoOverdueShort('${view.overdue}'), style: late),
      ],
    ],
  );
}

/// The title of the list in hand with its counts under or beside it.
class _Header extends StatelessWidget {
  const _Header({
    required this.view,
    required this.layout,
    required this.now,
    this.menu,
  });

  final _View view;
  final CalendarLayout layout;
  final DateTime now;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 14, color: scheme.onSurfaceVariant);
    final sub = _countsOf(context, view, layout, now);
    final title = Text(
      view.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: Ks.displayFont,
        fontSize: switch (layout) {
          CalendarLayout.roomy => 30,
          CalendarLayout.short => 22,
          CalendarLayout.narrow => 26,
        },
        height: 1.15,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
    );
    final counts = Text.rich(
      sub,
      style: muted,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (layout == CalendarLayout.short) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: title),
          const SizedBox(width: 10),
          Flexible(child: counts),
        ],
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: layout == CalendarLayout.roomy ? 56 : 52,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [title, const SizedBox(height: 2), counts],
            ),
          ),
          ?menu,
        ],
      ),
    );
  }
}

/// The field that adds an item, with the list picker of Today inside it.
class _AddField extends StatelessWidget {
  const _AddField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onSubmit,
    this.dense = false,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final VoidCallback onSubmit;
  final bool dense;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = _cardDecoration(context, radius: dense ? 14 : 16);
    return ListenableBuilder(
      listenable: focusNode,
      child: Row(
        children: [
          Icon(Icons.add_rounded, size: dense ? 22 : 24, color: scheme.primary),
          SizedBox(width: dense ? 8 : 12),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              maxLength: 255,
              onSubmitted: (_) => onSubmit(),
              style: TextStyle(
                fontSize: dense ? 15.5 : 17,
                color: scheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                counterText: '',
                isCollapsed: true,
                filled: false,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
      builder: (context, row) => Container(
        height: dense ? 46 : 56,
        padding: EdgeInsets.only(left: dense ? 12 : 16, right: 6),
        decoration: base.copyWith(
          border: focusNode.hasFocus
              ? Border.all(color: scheme.primary, width: 2)
              : Border.all(color: scheme.outlineVariant),
        ),
        child: row,
      ),
    );
  }
}

class _PickBox extends StatelessWidget {
  const _PickBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      constraints: const BoxConstraints(maxWidth: 180),
      padding: const EdgeInsets.only(left: 14, right: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Ks.radiusControl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, color: scheme.onSurface),
            ),
          ),
          Icon(
            Icons.expand_more_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _AgainStrip extends StatefulWidget {
  const _AgainStrip({
    required this.controller,
    required this.items,
    required this.onTap,
    this.topGap = 0,
    this.bottomGap = 0,
  });

  final TextEditingController controller;
  final List<TodoItem> items;
  final ValueChanged<TodoItem> onTap;
  final double topGap;
  final double bottomGap;

  @override
  State<_AgainStrip> createState() => _AgainStripState();
}

class _AgainStripState extends State<_AgainStrip> {
  late String _typed = widget.controller.text.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(_AgainStrip old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _typed = widget.controller.text.trim().toLowerCase();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    final next = widget.controller.text.trim().toLowerCase();
    if (next != _typed && mounted) {
      setState(() => _typed = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offered = addAgainItems(widget.items, typed: _typed);
    if (offered.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: widget.topGap, bottom: widget.bottomGap),
      child: _AgainRow(items: offered, onTap: widget.onTap),
    );
  }
}

/// Add again and the names it offers, which scroll under the edge fade.
class _AgainRow extends StatelessWidget {
  const _AgainRow({required this.items, required this.onTap});

  final List<TodoItem> items;
  final ValueChanged<TodoItem> onTap;

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 10),
            child: Text(
              s.todoAddAgain.toUpperCase(),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .8,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: EdgeFade(
              axis: Axis.horizontal,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => Material(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onTap(items[i]),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 9, right: 14),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 17,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            items[i].summary,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: BoxConstraints(minHeight: dense ? 40 : 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 22,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: s.todoOfflineTitle,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: ' ${s.todoOfflineHint}'),
                ],
              ),
              style: TextStyle(fontSize: 14.5, color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.hint,
    this.color,
  });

  final IconData icon;
  final String title;
  final String hint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = color ?? scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ink.withValues(alpha: .18),
            ),
            child: Icon(icon, size: 30, color: ink),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                hint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How many items of [list] are open and whether one is overdue: counted
/// from its items once they are loaded, Home Assistant's own count before.
({int open, bool late}) _countOf(AppContainer c, TodoList list, DateTime now) {
  final items = c.todo.items.value[list.entity];
  if (items == null) return (open: list.open ?? 0, late: false);
  final counts = todoCounts(items, now);
  return (open: counts.open, late: counts.overdue > 0);
}

class _Count extends StatelessWidget {
  const _Count({required this.count, required this.late, required this.color});

  final int count;
  final bool late;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (late) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.error,
            ),
          ),
          const SizedBox(width: 7),
        ],
        Text(
          '$count',
          style: TextStyle(
            fontSize: 14,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// The plain disc of Today and Upcoming.
class _SmartDisc extends StatelessWidget {
  const _SmartDisc({
    required this.icon,
    required this.selected,
    this.size = 36,
  });

  final IconData icon;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected
            ? scheme.onPrimaryContainer.withValues(alpha: .14)
            : scheme.surfaceContainerHighest,
      ),
      child: Icon(
        icon,
        size: size * .56,
        color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      ),
    );
  }
}

/// The lists down the left of a roomy screen.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.container,
    required this.lists,
    required this.selected,
    required this.smart,
    required this.now,
    required this.onSelect,
  });

  final AppContainer container;
  final List<TodoList> lists;
  final String selected;
  final ({int today, bool late, int upcoming}) smart;
  final DateTime now;
  final ValueChanged<String> onSelect;

  Widget _row(
    BuildContext context, {
    required String id,
    required Widget disc,
    required String name,
    required int count,
    required bool late,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final on = id == selected;
    final ink = on ? scheme.onPrimaryContainer : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: on ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(Ks.radiusRow),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ks.radiusRow),
          onTap: () => onSelect(id),
          child: Container(
            height: 52,
            padding: const EdgeInsets.only(left: 8, right: 16),
            child: Row(
              children: [
                disc,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: ink,
                    ),
                  ),
                ),
                _Count(
                  count: count,
                  late: late,
                  color: on ? ink : scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return EdgeFade(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _row(
            context,
            id: todoSmartToday,
            disc: _SmartDisc(
              icon: Icons.today_rounded,
              selected: selected == todoSmartToday,
            ),
            name: s.todoToday,
            count: smart.today,
            late: smart.late,
          ),
          _row(
            context,
            id: todoSmartUpcoming,
            disc: _SmartDisc(
              icon: Icons.event_note_rounded,
              selected: selected == todoSmartUpcoming,
            ),
            name: s.todoUpcoming,
            count: smart.upcoming,
            late: false,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Text(
              s.todoLists.toUpperCase(),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .8,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final l in lists)
            () {
              final count = _countOf(container, l, now);
              return _row(
                context,
                id: l.entity,
                disc: TodoDisc(container: container, list: l),
                name: l.name,
                count: count.open,
                late: count.late,
              );
            }(),
        ],
      ),
    );
  }
}

/// The lists as chips, for a short or a narrow screen. They scroll under
/// the edge fade and keep the one in hand in sight.
class _Chips extends StatefulWidget {
  const _Chips({
    required this.container,
    required this.lists,
    required this.selected,
    required this.smart,
    required this.now,
    required this.onSelect,
    this.inset = 0,
  });

  final AppContainer container;
  final List<TodoList> lists;
  final String selected;
  final ({int today, bool late, int upcoming}) smart;
  final DateTime now;
  final ValueChanged<String> onSelect;
  final double inset;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> {
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_Chips old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[widget.selected]?.currentContext;
      if (target == null || !mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: .5,
          duration: const Duration(milliseconds: 200),
        ),
      );
    });
  }

  Widget _chip({
    required String id,
    required Widget disc,
    required String name,
    required int count,
    required bool late,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final on = id == widget.selected;
    final ink = on ? scheme.onPrimaryContainer : scheme.onSurface;
    return Padding(
      key: _keys.putIfAbsent(id, GlobalKey.new),
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: on ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => widget.onSelect(id),
          child: Container(
            height: 36,
            padding: const EdgeInsets.only(left: 6, right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                disc,
                const SizedBox(width: 7),
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 7),
                  _Count(
                    count: count,
                    late: late,
                    color: on ? ink : scheme.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final smart = widget.smart;
    return EdgeFade(
      axis: Axis.horizontal,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(left: widget.inset, right: 10),
        child: Row(
          children: [
            _chip(
              id: todoSmartToday,
              disc: _SmartDisc(
                icon: Icons.today_rounded,
                selected: widget.selected == todoSmartToday,
                size: 24,
              ),
              name: s.todoToday,
              count: smart.today,
              late: smart.late,
            ),
            _chip(
              id: todoSmartUpcoming,
              disc: _SmartDisc(
                icon: Icons.event_note_rounded,
                selected: widget.selected == todoSmartUpcoming,
                size: 24,
              ),
              name: s.todoUpcoming,
              count: smart.upcoming,
              late: false,
            ),
            for (final l in widget.lists)
              () {
                final count = _countOf(widget.container, l, widget.now);
                return _chip(
                  id: l.entity,
                  disc: TodoDisc(
                    container: widget.container,
                    list: l,
                    size: 24,
                  ),
                  name: l.name,
                  count: count.open,
                  late: count.late,
                );
              }(),
          ],
        ),
      ),
    );
  }
}

/// The rows of the list in hand: cards of rows that scroll, or two columns
/// of them on a short screen.
class _Sections extends StatelessWidget {
  const _Sections({
    required this.state,
    required this.view,
    required this.layout,
    required this.now,
    required this.offline,
    this.bare = false,
  });

  final _TodoScreenState state;
  final _View view;
  final CalendarLayout layout;
  final DateTime now;
  final bool offline;

  /// In the Calendar view the rows stand on its panel: no cards of their
  /// own and no handles, which the width has no room for.
  final bool bare;

  double get _rowHeight => switch (layout) {
    CalendarLayout.roomy => 60,
    CalendarLayout.short => 48,
    CalendarLayout.narrow => 56,
  };

  Widget _tile(
    BuildContext context,
    _Entry e, {
    required bool first,
    int? handle,
  }) {
    final todo = state.todo;
    final list = todo.list(e.entity);
    final canCheck = !offline && (list?.allows(TodoFeature.update) ?? false);
    final canEdit = canCheck && todo.allowEdit && !e.item.done;
    return _ItemTile(
      key: ValueKey('${e.entity}/${e.item.uid}'),
      container: state.c,
      entry: e,
      list: list,
      layout: layout,
      now: now,
      first: first,
      tagged: view.smart != null,
      offline: offline,
      handle: handle,
      minHeight: _rowHeight,
      onToggle: canCheck ? () => unawaited(state._toggle(e)) : null,
      onOpen: canEdit ? () => state._edit(e) : null,
    );
  }

  Widget _heading(BuildContext context, _Section section) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final list = view.list;
    final canClear =
        section.done &&
        list != null &&
        !offline &&
        state.todo.allowDelete &&
        list.allows(TodoFeature.delete);
    final label = Text(
      section.heading!.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: .8,
        color: section.late ? scheme.error : scheme.onSurfaceVariant,
      ),
    );
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          const SizedBox(width: 20),
          if (section.done)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Ks.radiusRow),
                  onTap: state._foldDone,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: label),
                        const SizedBox(width: 4),
                        Icon(
                          state._doneOpen
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(child: label),
          const SizedBox(width: 8),
          if (canClear)
            TextButton(
              onPressed: () =>
                  unawaited(state._clearCompleted(list.entity, view.done)),
              child: Text(s.commonClear),
            ),
        ],
      ),
    );
  }

  Widget? _messageCard(BuildContext context) {
    final m = view.message;
    if (m == null) return null;
    final list = view.list;
    return Container(
      decoration: bare ? null : _cardDecoration(context),
      alignment: Alignment.center,
      child: _Message(
        icon: m.icon,
        title: m.title,
        hint: m.hint,
        color: m.listColor && list != null
            ? todoColor(context, list.color)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = _messageCard(context);
    final body = layout == CalendarLayout.short
        ? _columns(context, message)
        : _scroll(context, message);
    if (!offline) return body;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Color fade(Color c) => c.withValues(alpha: c.a * .6);
    return Theme(
      data: theme.copyWith(
        colorScheme: scheme.copyWith(
          primary: fade(scheme.primary),
          onSurface: fade(scheme.onSurface),
          onSurfaceVariant: fade(scheme.onSurfaceVariant),
          outline: fade(scheme.outline),
          outlineVariant: fade(scheme.outlineVariant),
          error: fade(scheme.error),
          errorContainer: fade(scheme.errorContainer),
          onErrorContainer: fade(scheme.onErrorContainer),
          tertiaryContainer: fade(scheme.tertiaryContainer),
          onTertiaryContainer: fade(scheme.onTertiaryContainer),
        ),
      ),
      child: body,
    );
  }

  Widget _scroll(BuildContext context, Widget? message) {
    final slivers = <Widget>[
      if (message != null) SliverToBoxAdapter(child: message),
    ];
    for (final section in view.sections) {
      if (section.heading != null) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(
                top: slivers.isEmpty ? 0 : 12,
                bottom: 4,
              ),
              child: _heading(context, section),
            ),
          ),
        );
      }
      if (section.rows.isEmpty) continue;
      final rows = section.rows;
      slivers.add(
        DecoratedSliver(
          decoration: bare ? const BoxDecoration() : _cardDecoration(context),
          sliver: SliverPadding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            sliver: section.reorder && !bare
                ? SliverReorderableList(
                    itemCount: rows.length,
                    onReorderItem: (from, to) => unawaited(
                      state._move(
                        rows.first.entity,
                        [for (final r in rows) r.item],
                        from,
                        to,
                      ),
                    ),
                    proxyDecorator: (child, _, _) => Material(
                      elevation: 6,
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(16),
                      child: child,
                    ),
                    itemBuilder: (context, i) =>
                        _tile(context, rows[i], first: i == 0, handle: i),
                  )
                : SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) =>
                        _tile(context, rows[i], first: i == 0),
                  ),
          ),
        ),
      );
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 32)));
    return EdgeFade(child: CustomScrollView(slivers: slivers));
  }

  /// A short screen: the rows flow down two columns, the first filled to
  /// the screen's height before the second takes any, built lazily so long
  /// lists do not lay out and repaint offscreen items.
  Widget _columns(BuildContext context, Widget? message) {
    if (message != null) {
      final rest = _cells([
        for (final section in view.sections)
          if (section.done) section,
      ]);
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 16),
            sliver: SliverCrossAxisGroup(
              slivers: [
                SliverCrossAxisExpanded(
                  flex: 1,
                  sliver: SliverToBoxAdapter(child: message),
                ),
                const SliverConstrainedCrossAxis(
                  maxExtent: 12,
                  sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
                ),
                SliverCrossAxisExpanded(
                  flex: 1,
                  sliver: rest.isEmpty
                      ? const SliverToBoxAdapter(child: SizedBox.shrink())
                      : _columnSliver(context, rest),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final cells = _cells(view.sections);
    return LayoutBuilder(
      builder: (context, box) {
        final fit = math.max(1, ((box.maxHeight - 16) / _rowHeight).floor());
        var per = math.max(fit, (cells.length / 2).ceil());
        // A heading goes over with its rows rather than end the column.
        if (per > 1 && per < cells.length && cells[per - 1].section != null) {
          per--;
        }
        final left = cells.sublist(0, math.min(per, cells.length));
        final right = per < cells.length
            ? cells.sublist(per)
            : const <({_Section? section, _Entry? entry, bool first})>[];
        return EdgeFade(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 16),
                sliver: SliverCrossAxisGroup(
                  slivers: [
                    SliverCrossAxisExpanded(
                      flex: 1,
                      sliver: _columnSliver(context, left),
                    ),
                    const SliverConstrainedCrossAxis(
                      maxExtent: 12,
                      sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
                    ),
                    SliverCrossAxisExpanded(
                      flex: 1,
                      sliver: right.isEmpty
                          ? const SliverToBoxAdapter(child: SizedBox.shrink())
                          : _columnSliver(context, right),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<({_Section? section, _Entry? entry, bool first})> _cells(
    List<_Section> sections,
  ) {
    final cells = <({_Section? section, _Entry? entry, bool first})>[];
    for (final section in sections) {
      if (section.heading != null) {
        cells.add((section: section, entry: null, first: false));
      }
      for (final (i, e) in section.rows.indexed) {
        cells.add((
          section: null,
          entry: e,
          first: i == 0 && section.heading == null,
        ));
      }
    }
    return cells;
  }

  Widget _columnSliver(
    BuildContext context,
    List<({_Section? section, _Entry? entry, bool first})> cells,
  ) => DecoratedSliver(
    decoration: _cardDecoration(context, radius: 20),
    sliver: SliverPadding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      sliver: SliverList.builder(
        itemCount: cells.length,
        itemBuilder: (context, i) {
          final cell = cells[i];
          if (cell.section case final section?) {
            return SizedBox(
              height: _rowHeight,
              child: _heading(context, section),
            );
          }
          return _tile(context, cell.entry!, first: cell.first);
        },
      ),
    ),
  );
}

final _whitespace = RegExp(r'\s+');

/// One item: its checkbox, name and note, the list it is on in Today and
/// Upcoming, its due date and the handle that drags it.
class _ItemTile extends StatelessWidget {
  const _ItemTile({
    super.key,
    required this.container,
    required this.entry,
    required this.list,
    required this.layout,
    required this.now,
    required this.first,
    required this.tagged,
    required this.minHeight,
    this.offline = false,
    this.handle,
    this.onToggle,
    this.onOpen,
  });

  final AppContainer container;
  final _Entry entry;
  final TodoList? list;
  final CalendarLayout layout;
  final DateTime now;
  final bool first;
  final bool tagged;
  final bool offline;
  final double minHeight;
  final int? handle;
  final VoidCallback? onToggle;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final item = entry.item;
    final narrow = layout == CalendarLayout.narrow;
    final short = layout == CalendarLayout.short;
    final kind = item.done ? TodoDue.none : todoDue(item, now);
    // Under a heading that names the day, the time alone says the rest.
    final due = item.done
        ? ''
        : tagged
        ? todoDueBrief(context, item, now)
        : todoDueText(context, s, item, now, short: narrow || short);
    final baseColor = list == null ? null : todoColor(context, list!.color);
    final color = baseColor == null || !offline
        ? baseColor
        : baseColor.withValues(alpha: baseColor.a * .6);

    // A narrow row keeps the width for the name: the list and the due date
    // move under it.
    InlineSpan? under;
    if (narrow) {
      final bits = <InlineSpan>[
        if (tagged && list != null) TextSpan(text: list!.name),
        if (due.isNotEmpty)
          TextSpan(
            text: due,
            style: TextStyle(
              color: todoDueInk(
                scheme,
                tagged && kind == TodoDue.today ? TodoDue.none : kind,
              ),
              fontWeight:
                  kind == TodoDue.overdue || (kind == TodoDue.today && !tagged)
                  ? FontWeight.w500
                  : FontWeight.w400,
            ),
          ),
        if (item.description.isNotEmpty) TextSpan(text: item.description),
      ];
      if (bits.isNotEmpty) {
        under = TextSpan(
          children: [
            for (final (i, b) in bits.indexed) ...[
              if (i > 0) const TextSpan(text: ' · '),
              b,
            ],
          ],
        );
      }
    } else if (!short && item.description.isNotEmpty) {
      under = TextSpan(text: item.description.replaceAll(_whitespace, ' '));
    }
    final name = Text(
      item.summary,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: switch (layout) {
          CalendarLayout.roomy => 17,
          CalendarLayout.short => 15.5,
          CalendarLayout.narrow => 16.5,
        },
        fontWeight: item.done ? FontWeight.w400 : FontWeight.w500,
        color: item.done ? scheme.onSurfaceVariant : scheme.onSurface,
        decoration: item.done ? TextDecoration.lineThrough : null,
      ),
    );
    final row = Row(
      children: [
        TodoCheckbox(
          done: item.done,
          label: item.done
              ? s.todoReopen(item.summary)
              : s.todoMarkDone(item.summary),
          onChanged: onToggle == null ? null : (_) => onToggle!(),
          target: short ? 44 : 48,
          box: short ? 24 : 26,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                name,
                if (under != null)
                  Text.rich(
                    under,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!narrow && tagged && list != null) ...[
          const SizedBox(width: 12),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          // A short screen's rows are half as wide: the dot stands alone.
          if (!short) ...[
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                list!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
        if (!narrow && due.isNotEmpty) ...[
          const SizedBox(width: 12),
          TodoDueLabel(
            text: due,
            // The time of an item due today reads plain there.
            kind: tagged && kind == TodoDue.today ? TodoDue.none : kind,
          ),
        ],
        if (handle != null)
          // A drag by the handle is the list's, never a Compass swipe.
          CompassClaimTouches(
            behavior: HitTestBehavior.opaque,
            child: ReorderableDragStartListener(
              index: handle!,
              child: SizedBox(
                width: 40,
                height: 48,
                child: Icon(
                  Icons.drag_handle_rounded,
                  size: 24,
                  color: scheme.outline,
                ),
              ),
            ),
          )
        else
          const SizedBox(width: 8),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(left: 6, right: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: first
              ? null
              : Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(Ks.radiusRow),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: row,
          ),
        ),
      ),
    );
  }
}
