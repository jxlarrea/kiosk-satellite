import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../l10n/generated/ui_strings.dart';
import '../l10n/messages.dart';
import '../managers/calendar/calendar_model.dart'
    show calendarPalette, parseRgb;
import '../managers/todo/todo_model.dart';
import 'color_picker.dart';
import 'entity_picker.dart';
import 'kit.dart';
import 'mdi_icon.dart';
import 'plugin_list_setting.dart' show pickPluginIcon;
import 'settings_search.dart' show SearchLandingTarget;
import 'theme.dart';
import 'todo_widgets.dart';

/// Settings > To-do's first card: open the view on this kiosk.
class TodoOpenCard extends StatelessWidget {
  const TodoOpenCard({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    return SettingsCard(
      children: [
        SearchLandingTarget(
          id: 'x:todo_open',
          child: SettingsRow(
            leading: const Icon(Icons.checklist_rounded),
            title: Text(s.todoOpenRow),
            subtitle: Text(s.todoOpenRowHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
              unawaited(container.commands.execute('openTodo', const {}));
            },
          ),
        ),
      ],
    );
  }
}

/// Every to-do list Home Assistant has, in the order the view shows them:
/// each with its mark, name, entity and a switch, a handle to drag it by
/// and a tap to edit its name, color, icon and person. Mirrored by the
/// Lists card on the remote's To-do page.
class TodoListsCard extends StatefulWidget {
  const TodoListsCard({super.key, required this.container});

  final AppContainer container;

  @override
  State<TodoListsCard> createState() => _TodoListsCardState();
}

class _TodoListsCardState extends State<TodoListsCard> {
  AppContainer get c => widget.container;

  @override
  void initState() {
    super.initState();
    // The lists themselves, with none of their items.
    c.todo.watch(this, entities: const {});
  }

  @override
  void dispose() {
    c.todo.unwatch(this);
    super.dispose();
  }

  Future<void> _save(List<TodoSource> order) => c.todo.saveLists(order);

  void _move(int from, int to) {
    final next = [...c.todo.settingsOrder];
    if (from < 0 || from >= next.length || to < 0 || to >= next.length) return;
    next.insert(to, next.removeAt(from));
    unawaited(_save(next));
  }

  void _switch(String entity, bool on) => unawaited(
    _save([
      for (final s in c.todo.settingsOrder)
        s.entity == entity ? s.copyWith(on: on) : s,
    ]),
  );

  Future<void> _edit(TodoList list) async {
    final source = c.todo.settingsOrder.firstWhere(
      (s) => s.entity == list.entity,
      orElse: () => TodoSource(entity: list.entity),
    );
    final home = c.todo.directory.value
        ?.where((d) => d.entity == list.entity)
        .map((d) => d.name)
        .firstOrNull;
    final result = await showDialog<({TodoSource source, bool hidden})>(
      context: context,
      builder: (_) => _TodoListDialog(
        container: c,
        list: list,
        source: source,
        haName: home ?? '',
      ),
    );
    if (result == null) return;
    await _save([
      for (final s in c.todo.settingsOrder)
        s.entity == list.entity ? result.source : s,
    ]);
    if (result.hidden != list.hiddenHere) {
      await c.todo.setHidden(list.entity, result.hidden);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      c.todo.lists,
      c.todo.pictures,
      c.todo.personNames,
    ]),
    builder: (context, _) {
      final s = l10n(context);
      final lists = c.todo.lists.value;
      if (lists.isEmpty) {
        return SettingsCard(
          children: [
            SettingsRow(
              leading: const Icon(Icons.checklist_rounded),
              title: Text(s.todoNoLists),
              subtitle: Text(s.todoNoListsHint),
            ),
          ],
        );
      }
      final orderable = lists.length > 1;
      final arrows = orderable && !tightPane(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsCard(
            children: [
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: lists.length,
                // onReorderItem: newIndex is already adjusted for the
                // removal.
                onReorderItem: _move,
                itemBuilder: (context, index) => Column(
                  key: ValueKey(lists[index].entity),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index > 0)
                      const Divider(
                        height: 1,
                        indent: Ks.inset,
                        endIndent: Ks.inset,
                      ),
                    _row(context, s, lists, index, orderable, arrows),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget _row(
    BuildContext context,
    UiStrings s,
    List<TodoList> lists,
    int index,
    bool orderable,
    bool arrows,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = lists[index];
    final person = list.person.isEmpty
        ? ''
        : c.todo.personNames.value[list.person] ??
              todoNameFromEntity(list.person);
    final dim = !list.on || !list.known;
    final alpha = dim ? .5 : 1.0;
    final mutedInk = dim
        ? scheme.onSurfaceVariant.withValues(alpha: .5)
        : scheme.onSurfaceVariant;
    final Widget under;
    final muted = TextStyle(fontSize: 13.5, color: mutedInk);
    if (!list.known) {
      under = Text(s.todoNotInHa, style: muted);
    } else if (list.hiddenHere) {
      under = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.visibility_off_outlined, size: 15, color: mutedInk),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              s.todoHiddenHere,
              style: muted,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else {
      under = Text(
        person.isEmpty ? list.entity : '${list.entity} · $person',
        style: muted,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return InkWell(
      onTap: () => unawaited(_edit(list)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, Ks.inset - 4, 10),
        child: Row(
          children: [
            if (orderable)
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  width: 36,
                  height: 44,
                  child: Icon(Icons.drag_handle, color: scheme.outline),
                ),
              )
            else
              const SizedBox(width: 12),
            const SizedBox(width: 6),
            TodoDisc(
              container: c,
              list: list,
              alpha: alpha,
              pictureUrl: list.person.isEmpty
                  ? null
                  : c.todo.pictures.value[list.person],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Text(
                    list.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: dim
                          ? scheme.onSurface.withValues(alpha: .5)
                          : scheme.onSurface,
                    ),
                  ),
                  under,
                ],
              ),
            ),
            if (arrows) ...[
              IconButton(
                tooltip: s.commonMoveUp,
                icon: const Icon(Icons.arrow_upward),
                onPressed: index == 0 ? null : () => _move(index, index - 1),
              ),
              IconButton(
                tooltip: s.commonMoveDown,
                icon: const Icon(Icons.arrow_downward),
                onPressed: index == lists.length - 1
                    ? null
                    : () => _move(index, index + 1),
              ),
            ],
            const SizedBox(width: 4),
            Semantics(
              label: s.todoShowList(list.name),
              child: Switch(
                value: list.on,
                onChanged: (on) => _switch(list.entity, on),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodoListDialog extends StatefulWidget {
  const _TodoListDialog({
    required this.container,
    required this.list,
    required this.source,
    required this.haName,
  });

  final AppContainer container;
  final TodoList list;
  final TodoSource source;

  /// Home Assistant's own name for the list, which an empty name reads.
  final String haName;

  @override
  State<_TodoListDialog> createState() => _TodoListDialogState();
}

class _TodoListDialogState extends State<_TodoListDialog> {
  late final _name = TextEditingController(text: widget.list.name);
  late String _color = widget.list.color;
  late String _icon = widget.source.icon;
  late String _person = widget.source.person;
  late bool _hidden = widget.list.hiddenHere;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Color _rgb(String raw) {
    final rgb = parseRgb(raw);
    return rgb == null
        ? Colors.grey
        : Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3);
  }

  String _colorName(UiStrings s, String name) => switch (name) {
    'Teal' => s.calendarColorTeal,
    'Rust' => s.calendarColorRust,
    'Blue' => s.calendarColorBlue,
    'Plum' => s.calendarColorPlum,
    'Ochre' => s.calendarColorOchre,
    'Sage' => s.calendarColorSage,
    'Rose' => s.calendarColorRose,
    'Slate' => s.calendarColorSlate,
    _ => name,
  };

  Widget _swatch(Color color, bool on, String label, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        selected: on,
        button: true,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Container(
            width: 40,
            height: 40,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: on ? color : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickIcon() async {
    final s = l10n(context);
    final picked = await pickPluginIcon(
      context,
      title: s.todoEditIcon,
      value: _icon,
    );
    if (picked != null && mounted) setState(() => _icon = picked);
  }

  void _done() {
    final typed = _name.text.trim();
    // Only what was changed is kept: Home Assistant's name and the
    // palette's color for the list's place stay theirs to give.
    final name = typed == widget.haName ? '' : typed;
    final color = _color == widget.list.color && widget.source.color.isEmpty
        ? ''
        : _color;
    Navigator.of(context).pop((
      source: widget.source.copyWith(
        name: name,
        color: color,
        icon: _icon,
        person: _person,
      ),
      hidden: _hidden,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final inPalette = calendarPalette.any((p) => p.rgb == _color);
    final label = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    final ink = todoColor(context, _color);
    return AlertDialog(
      title: Text(widget.list.name),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: s.todoSortName,
                  hintText: widget.haName.isEmpty ? null : widget.haName,
                ),
              ),
              Text(s.todoEditColor, style: label),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final p in calendarPalette)
                    _swatch(
                      _rgb(p.rgb),
                      p.rgb == _color,
                      _colorName(s, p.name),
                      () => setState(() => _color = p.rgb),
                    ),
                  Tooltip(
                    message: s.calendarColorCustom,
                    child: InkResponse(
                      radius: 24,
                      onTap: () async {
                        final picked = await pickColor(
                          context,
                          initial: _color,
                          title: s.calendarColorCustom,
                        );
                        if (picked != null && mounted) {
                          setState(() => _color = picked);
                        }
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: inPalette
                                ? Colors.transparent
                                : _rgb(_color),
                            width: 2,
                          ),
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: inPalette ? null : _rgb(_color),
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Icon(
                            Icons.palette_outlined,
                            size: 18,
                            color: inPalette
                                ? scheme.onSurfaceVariant
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SettingsRow(
                contentPadding: EdgeInsets.zero,
                title: Text(s.todoEditIcon),
                subtitle: Text(s.todoEditIconHint),
                trailing: ControlBox(
                  onTap: () => unawaited(_pickIcon()),
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MdiIcon(
                        name: _icon.isEmpty ? todoDefaultIcon : _icon,
                        size: 22,
                        color: ink,
                        fallback: Icons.checklist_rounded,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              PickRow(
                title: s.todoEditPerson,
                description: s.todoEditPersonHint,
                dialogTitle: s.todoEditPerson,
                spec: entitySpec(
                  context,
                  widget.container.commands,
                  domains: const ['person'],
                ),
                value: _person,
                placeholder: s.todoNone,
                allowClear: true,
                stacked: true,
                onPick: (id) => setState(() => _person = id ?? ''),
              ),
              SettingsRow(
                contentPadding: EdgeInsets.zero,
                title: Text(s.todoEditHide),
                subtitle: Text(s.todoEditHideHint),
                trailing: Switch(
                  value: _hidden,
                  onChanged: (on) => setState(() => _hidden = on),
                ),
                onTap: () => setState(() => _hidden = !_hidden),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.commonCancel),
        ),
        FilledButton(onPressed: _done, child: Text(s.commonSave)),
      ],
    );
  }
}
