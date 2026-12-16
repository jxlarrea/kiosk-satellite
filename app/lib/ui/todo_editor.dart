import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../l10n/generated/ui_strings.dart';
import '../l10n/messages.dart';
import '../managers/todo/todo_model.dart';
import 'calendar_overlay.dart' show CalendarLayout, calendarGround;
import 'date_picker.dart';
import 'kit.dart';
import 'theme.dart';
import 'time_picker.dart';
import 'toast.dart';
import 'todo_widgets.dart';

/// Opens the editor of [item] on [entity]: a dialog on a roomy screen, a
/// page on a short or a narrow one. Resolves once it has closed.
Future<void> showTodoEditor(
  BuildContext context,
  AppContainer container,
  String entity,
  TodoItem item,
) {
  final roomy = todoLayout(MediaQuery.sizeOf(context)) == CalendarLayout.roomy;
  return showDialog<void>(
    context: context,
    useSafeArea: roomy,
    builder: (_) => _TodoEditor(
      container: container,
      entity: entity,
      item: item,
      page: !roomy,
    ),
  );
}

class _TodoEditor extends StatefulWidget {
  const _TodoEditor({
    required this.container,
    required this.entity,
    required this.item,
    required this.page,
  });

  final AppContainer container;
  final String entity;
  final TodoItem item;
  final bool page;

  @override
  State<_TodoEditor> createState() => _TodoEditorState();
}

class _TodoEditorState extends State<_TodoEditor> {
  AppContainer get c => widget.container;
  late final _name = TextEditingController(text: widget.item.summary);
  late final _notes = TextEditingController(text: widget.item.description);
  late DateTime? _due = widget.item.due;
  late TimeOfDay? _time = widget.item.at == null
      ? null
      : TimeOfDay.fromDateTime(widget.item.at!);
  late bool _hasName = widget.item.summary.trim().isNotEmpty;
  bool _saving = false;

  TodoList? get _list => c.todo.list(widget.entity);
  bool _allows(int feature) => _list?.allows(feature) ?? false;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime? get _at {
    final due = _due, time = _time;
    if (due == null || time == null) return null;
    return DateTime(due.year, due.month, due.day, time.hour, time.minute);
  }

  Future<void> _save() async {
    if (_saving || _name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final navigator = Navigator.of(context);
    try {
      await c.todo.updateItem(
        widget.entity,
        widget.item,
        summary: _name.text,
        description: _notes.text,
        due: _due,
        at: _at,
      );
      navigator.pop();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      showToastIn(overlay, title: s.todoChangeFailed, kind: ToastKind.error);
    }
  }

  Future<void> _delete() async {
    final s = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final navigator = Navigator.of(context);
    final ok = await showConfirmDialog(
      context,
      title: s.todoDeleteTitle,
      message: s.todoDeleteMessage(widget.item.summary),
      confirmLabel: s.commonDelete,
      destructive: true,
    );
    if (!ok) return;
    try {
      await c.todo.removeItem(widget.entity, widget.item);
      navigator.pop();
    } catch (_) {
      showToastIn(overlay, title: s.todoChangeFailed, kind: ToastKind.error);
    }
  }

  Future<void> _pickDate() async {
    final s = l10n(context);
    final now = DateTime.now();
    final picked = await showKsDatePicker(
      context,
      title: s.todoSortDue,
      initial: ksDateString(_due ?? now),
      first: DateTime(now.year - 5),
      last: DateTime(now.year + 20),
    );
    final day = picked == null ? null : DateTime.tryParse(picked);
    if (day != null && mounted) {
      setState(() => _due = DateTime(day.year, day.month, day.day));
    }
  }

  Future<void> _pickTime() async {
    final s = l10n(context);
    final now = TimeOfDay.now();
    final start = _time ?? TimeOfDay(hour: (now.hour + 1) % 24, minute: 0);
    String two(int n) => n.toString().padLeft(2, '0');
    final picked = await showKsTimePicker(
      context,
      title: s.todoFieldTime,
      initial: '${two(start.hour)}:${two(start.minute)}',
    );
    final parts = picked?.split(':');
    if (parts == null || parts.length < 2 || !mounted) return;
    final hour = int.tryParse(parts[0]), minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return;
    setState(() {
      _time = TimeOfDay(hour: hour, minute: minute);
      // A time needs a day to be due on.
      _due ??= DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      );
    });
  }

  String _dateText(UiStrings s) {
    final due = _due;
    if (due == null) return s.todoNone;
    final now = DateTime.now();
    final days = todoDaysBetween(now, due);
    final date = due.year == now.year
        ? todoDateFormat('MMMEd').format(due)
        : todoDateFormat('yMMMEd').format(due);
    if (days == 0) {
      return '${s.todoDueToday}, ${todoDateFormat('MMMd').format(due)}';
    }
    if (days == 1) {
      return '${s.todoDueTomorrow}, ${todoDateFormat('MMMd').format(due)}';
    }
    return date;
  }

  Widget _box(IconData icon, String text, VoidCallback onTap, bool set) {
    final scheme = Theme.of(context).colorScheme;
    return ControlBox(
      onTap: onTap,
      padding: const EdgeInsets.only(left: 10, right: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              fontSize: 14.5,
              color: set ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String title, String? hint, Widget control, {Widget? clear}) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (hint != null)
                  Text(
                    hint,
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          // The X sits before the box, so the boxes of both rows end at
          // the row's edge.
          ?clear,
          control,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canDate =
        _allows(TodoFeature.dueDate) || _allows(TodoFeature.dueDatetime);
    final canTime = _allows(TodoFeature.dueDatetime);
    final canDelete = c.todo.allowDelete && _allows(TodoFeature.delete);
    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          maxLength: 255,
          decoration: InputDecoration(
            labelText: s.todoSortName,
            counterText: '',
          ),
          onChanged: (v) {
            final has = v.trim().isNotEmpty;
            if (has != _hasName) setState(() => _hasName = has);
          },
        ),
        if (_allows(TodoFeature.description))
          TextField(
            controller: _notes,
            textCapitalization: TextCapitalization.sentences,
            minLines: 2,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: s.todoFieldNotes,
              alignLabelWithHint: true,
            ),
          ),
      ],
    );
    final dates = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (canDate)
          _row(
            s.todoSortDue,
            null,
            _box(
              Icons.calendar_today_outlined,
              _dateText(s),
              _pickDate,
              _due != null,
            ),
            clear: _due == null
                ? null
                : IconButton(
                    tooltip: s.todoRemoveDueDate,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() {
                      _due = null;
                      _time = null;
                    }),
                  ),
          ),
        if (canDate && canTime)
          Divider(height: 1, color: scheme.outlineVariant),
        if (canTime)
          _row(
            s.todoFieldTime,
            s.todoOptional,
            _box(
              Icons.schedule_rounded,
              _time == null
                  ? s.todoNone
                  : todoTime(
                      context,
                      DateTime(2000, 1, 1, _time!.hour, _time!.minute),
                    ),
              _pickTime,
              _time != null,
            ),
            clear: _time == null
                ? null
                : IconButton(
                    tooltip: s.todoRemoveTime,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() => _time = null),
                  ),
          ),
      ],
    );
    final save = FilledButton(
      onPressed: _saving || !_hasName ? null : () => unawaited(_save()),
      child: Text(s.commonSave),
    );
    final delete = canDelete
        ? TextButton(
            onPressed: () => unawaited(_delete()),
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: Text(s.commonDelete),
          )
        : null;
    if (!widget.page) {
      return AlertDialog(
        title: Text(s.todoEditItem),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [fields, dates],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          delete ?? const SizedBox.shrink(),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(s.commonCancel),
              ),
              save,
            ],
          ),
        ],
      );
    }
    // A page: the fields beside the date and time on a short screen, over
    // them on a narrow one.
    final size = MediaQuery.sizeOf(context);
    final short = todoLayout(size) == CalendarLayout.short;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(16, 2, 0, 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: dates,
    );
    final hasDates = canDate || canTime;
    return Dialog.fullscreen(
      backgroundColor: calendarGround(theme),
      child: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: s.commonBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      s.todoEditItem,
                      style: TextStyle(
                        fontFamily: Ks.displayFont,
                        fontSize: short ? 20 : 22,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (short) ...[
                    if (canDelete)
                      IconButton(
                        tooltip: s.commonDelete,
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => unawaited(_delete()),
                      ),
                    const SizedBox(width: 8),
                    save,
                    const SizedBox(width: 16),
                  ],
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: short
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 16,
                        children: [
                          Expanded(child: fields),
                          if (hasDates) Expanded(child: card),
                        ],
                      )
                    : Column(
                        spacing: 14,
                        children: [fields, if (hasDates) card],
                      ),
              ),
            ),
            if (!short)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 16, 16),
                child: Row(children: [?delete, const Spacer(), save]),
              ),
          ],
        ),
      ),
    );
  }
}
