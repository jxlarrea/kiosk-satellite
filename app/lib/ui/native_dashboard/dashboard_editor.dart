import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../entity_picker.dart';
import '../kit.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';

/// The native dashboard editor, on the device: the edit bar, the dashboard
/// with its cards picked by a tap and an Add card slot closing each
/// section, the card picker and a card's settings panel. Every change goes
/// to the [DashboardEditor]'s working copy, and Done saves it.

/// A card type's name, as the picker and the settings panel title say it.
String cardTypeName(BuildContext context, String type) {
  final l = l10n(context);
  return switch (type) {
    'tile' => l.nativeDashboardsTile,
    'light' => l.nativeDashboardsLightCard,
    'thermostat' => l.nativeDashboardsThermostat,
    'button' => l.gestureButton,
    'entities' => l.settingScreensaverGlanceEntitiesTitle,
    'sensor' => l.esphomeTypeSensorGroup,
    'heading' => l.nativeDashboardsHeading,
    _ => type,
  };
}

String _cardTypeHint(BuildContext context, String type) {
  final l = l10n(context);
  return switch (type) {
    'tile' => l.nativeDashboardsTileHint,
    'light' => l.nativeDashboardsLightHint,
    'thermostat' => l.nativeDashboardsThermostatHint,
    'button' => l.nativeDashboardsButtonHint,
    'entities' => l.nativeDashboardsEntitiesHint,
    'sensor' => l.nativeDashboardsSensorHint,
    'heading' => l.nativeDashboardsHeadingHint,
    _ => '',
  };
}

const _cardTypeIcons = {
  'tile': 'mdi:card-outline',
  'light': 'mdi:lightbulb',
  'thermostat': 'mdi:thermostat',
  'button': 'mdi:gesture-tap-button',
  'entities': 'mdi:format-list-bulleted',
  'sensor': 'mdi:eye',
  'heading': 'mdi:format-header-1',
};

/// The Add card picker: the card types the editor offers. The type, or
/// null when dismissed.
Future<String?> showCardPicker(BuildContext context) {
  final l = l10n(context);
  return showDialog<String>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(l.nativeDashboardsAddCard),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        content: SizedBox(
          width: 460,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final type in editableCardTypes)
                ListTile(
                  leading: MdiIcon(
                    name: _cardTypeIcons[type]!,
                    size: 26,
                    color: scheme.primary,
                    fallback: Icons.dashboard_outlined,
                  ),
                  title: Text(cardTypeName(context, type)),
                  subtitle: Text(_cardTypeHint(context, type)),
                  onTap: () => Navigator.of(context).pop(type),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
        ],
      );
    },
  );
}

/// The bar over a dashboard in edit mode: its views, Undo and Redo, Add
/// card and Done.
class DashboardEditBar extends StatelessWidget {
  const DashboardEditBar({
    super.key,
    required this.editor,
    required this.manager,
    required this.view,
    required this.viewPath,
    required this.scope,
    required this.onAdd,
  });

  final DashboardEditor editor;
  final NativeDashboardManager manager;
  final DashboardView view;
  final ValueNotifier<String?> viewPath;
  final CardScope scope;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final m = scope.metrics, t = scope.theme;
    final dashboard = editor.dashboard;
    return Padding(
      padding: EdgeInsets.fromLTRB(m.padding, m.gap, 8, 0),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(
              child: dashboard.views.length > 1
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final v in dashboard.views)
                              ButtonSegment(
                                value: v.path,
                                label: Text(v.title),
                              ),
                          ],
                          selected: {view.path},
                          onSelectionChanged: (s) {
                            editor.select(null);
                            viewPath.value = s.first;
                          },
                        ),
                      ),
                    )
                  : Text(
                      dashboard.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: m.title + 2,
                        fontWeight: FontWeight.w600,
                        color: t.text,
                      ),
                    ),
            ),
            IconButton(
              tooltip: l.gestureUndo,
              color: t.text,
              onPressed: editor.canUndo ? editor.undo : null,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: l.nativeDashboardsRedo,
              color: t.text,
              onPressed: editor.canRedo ? editor.redo : null,
              icon: const Icon(Icons.redo),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(l.nativeDashboardsAddCard),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => unawaited(manager.finishEditing()),
              child: Text(l.dashboardPickerDone),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// The dashboard in edit mode: the view's cards, each picked by a tap
/// rather than run, with a toolbar on the one picked, and an Add card slot
/// at the end of each section. The settings panel of the picked card opens
/// over the right side.
class DashboardEditCanvas extends StatefulWidget {
  const DashboardEditCanvas({
    super.key,
    required this.editor,
    required this.view,
    required this.scope,
  });

  final DashboardEditor editor;
  final DashboardView view;
  final CardScope scope;

  @override
  State<DashboardEditCanvas> createState() => DashboardEditCanvasState();
}

class DashboardEditCanvasState extends State<DashboardEditCanvas> {
  /// Whether the picked card's settings panel is open.
  bool _settings = false;

  DashboardEditor get editor => widget.editor;

  int get _viewIndex {
    final i = editor.dashboard.views.indexWhere(
      (v) => v.path == widget.view.path,
    );
    return i < 0 ? 0 : i;
  }

  /// Adds a card from the picker to [section] of the view (the picked
  /// card's section, else the last) and opens its settings.
  Future<void> add({int? section}) async {
    final type = await showCardPicker(context);
    if (type == null || !mounted) return;
    final v = _viewIndex;
    final sections = editor.dashboard.views[v].sections.length;
    final target =
        section ??
        editor.selected?.section ??
        (sections == 0 ? null : sections - 1);
    final made = addCard(editor.doc, v, target, newCard(type));
    editor.apply(made.doc, select: made.at);
    setState(() => _settings = true);
  }

  void _act(CardAt at, String action) {
    switch (action) {
      case 'settings':
        setState(() => _settings = true);
      case 'up' || 'down':
        final moved = moveCard(editor.doc, at, action == 'up' ? -1 : 1);
        if (moved != null) editor.apply(moved.doc, select: moved.at);
      case 'duplicate':
        final copy = duplicateCard(editor.doc, at);
        editor.apply(copy.doc, select: copy.at);
      case 'remove':
        setState(() => _settings = false);
        editor.apply(removeCard(editor.doc, at));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, m = scope.metrics;
    final v = _viewIndex;
    // The view as drawn in edit mode: each section closes with an Add card
    // slot, a card of its own the layout places like any other.
    final drawn = copyDashboardDoc(editor.doc);
    final drawnView = ((drawn['views'] as List)[v] as Map);
    final sections = (drawnView['sections'] as List?) ?? const [];
    for (final s in sections) {
      ((s as Map)['cards'] as List).add({
        'type': '_add',
        'grid_options': {'columns': 12, 'rows': 1},
      });
    }
    final view = NativeDashboard.fromJson(drawn).views[v];
    final cardAtOf = Map<DashboardCard, CardAt>.identity();
    final slotOf = Map<DashboardCard, int>.identity();
    for (final (si, s) in view.sections.indexed) {
      for (final (ci, c) in s.cards.indexed) {
        if (ci == s.cards.length - 1) {
          slotOf[c] = si;
        } else {
          cardAtOf[c] = (view: v, section: si, card: ci);
        }
      }
    }
    final selected = editor.selected;
    final open = _settings && selected != null && selected.view == v;
    return LayoutBuilder(
      builder: (context, box) {
        final panelWidth = box.maxWidth < 640 ? box.maxWidth : 420.0;
        final canvasWidth = open && box.maxWidth >= 640
            ? box.maxWidth - panelWidth
            : box.maxWidth;
        final layout = layoutView(view, canvasWidth, m);
        return Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: canvasWidth,
              child: GestureDetector(
                // A tap on the page away from the cards lets go of the pick.
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  editor.select(null);
                  setState(() => _settings = false);
                },
                child: view.sections.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l.nativeDashboardsEmptyView,
                              style: TextStyle(color: scope.theme.muted),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () => unawaited(add()),
                              icon: const Icon(Icons.add),
                              label: Text(l.nativeDashboardsAddCard),
                            ),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        padding: EdgeInsets.only(top: m.gap),
                        child: SizedBox(
                          height: layout.height + m.rowHeight,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              for (final p in layout.cards)
                                Positioned.fromRect(
                                  rect: p.rect,
                                  child: slotOf.containsKey(p.card)
                                      ? _AddSlot(
                                          scope: scope,
                                          onTap: () => unawaited(
                                            add(section: slotOf[p.card]),
                                          ),
                                        )
                                      : _EditableCard(
                                          card: p.card,
                                          at: cardAtOf[p.card]!,
                                          selected:
                                              cardAtOf[p.card] == selected,
                                          scope: scope,
                                          onTap: (at) {
                                            editor.select(at);
                                          },
                                          onAction: _act,
                                        ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            if (open)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: panelWidth,
                child: CardSettingsPanel(
                  key: ValueKey(selected),
                  editor: editor,
                  at: selected,
                  scope: scope,
                  onClose: () => setState(() => _settings = false),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A card in edit mode: drawn as on the dashboard but not run by a tap,
/// which picks it instead. The picked one wears an outline and a toolbar.
class _EditableCard extends StatelessWidget {
  const _EditableCard({
    required this.card,
    required this.at,
    required this.selected,
    required this.scope,
    required this.onTap,
    required this.onAction,
  });

  final DashboardCard card;
  final CardAt at;
  final bool selected;
  final CardScope scope;
  final ValueChanged<CardAt> onTap;
  final void Function(CardAt at, String action) onAction;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    Widget tool(IconData icon, String label, String action) => IconButton(
      tooltip: label,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      onPressed: () => onAction(at, action),
      icon: Icon(icon),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(at),
            child: IgnorePointer(
              child: DashboardCardView(card: card, scope: scope),
            ),
          ),
        ),
        if (selected) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(scope.metrics.radius),
                  border: Border.all(color: scheme.primary, width: 2.5),
                ),
              ),
            ),
          ),
          Positioned(
            top: -20,
            right: 8,
            child: Material(
              elevation: 3,
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(100),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    tool(
                      Icons.edit_outlined,
                      l.nativeDashboardsCardSettings,
                      'settings',
                    ),
                    tool(Icons.arrow_upward, l.commonMoveUp, 'up'),
                    tool(Icons.arrow_downward, l.commonMoveDown, 'down'),
                    tool(
                      Icons.content_copy_outlined,
                      l.fleetDuplicate,
                      'duplicate',
                    ),
                    tool(Icons.delete_outline, l.commonRemove, 'remove'),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The slot that closes a section in edit mode: a dashed outline with Add
/// card in it.
class _AddSlot extends StatelessWidget {
  const _AddSlot({required this.scope, required this.onTap});

  final CardScope scope;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final radius = BorderRadius.circular(scope.metrics.radius);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: t.muted.withValues(alpha: .5), width: 1.5),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, color: t.muted),
              const SizedBox(width: 8),
              Text(
                l10n(context).nativeDashboardsAddCard,
                style: TextStyle(color: t.muted, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The settings of the card at [at]: its own fields on the Card tab, what a
/// tap and a hold do on the Actions tab. Each change goes to the working
/// copy at once, so the card on the left shows it.
class CardSettingsPanel extends StatefulWidget {
  const CardSettingsPanel({
    super.key,
    required this.editor,
    required this.at,
    required this.scope,
    required this.onClose,
  });

  final DashboardEditor editor;
  final CardAt at;
  final CardScope scope;
  final VoidCallback onClose;

  @override
  State<CardSettingsPanel> createState() => _CardSettingsPanelState();
}

class _CardSettingsPanelState extends State<CardSettingsPanel> {
  String _tab = 'card';
  late final _name = TextEditingController(text: '${_card['name'] ?? ''}');
  late final _icon = TextEditingController(text: '${_card['icon'] ?? ''}');
  late final _heading = TextEditingController(
    text: '${_card['heading'] ?? ''}',
  );

  DashboardEditor get editor => widget.editor;
  Map<String, Object?> get _card => cardAt(editor.doc, widget.at);
  String get _type => '${_card['type'] ?? 'tile'}';

  @override
  void dispose() {
    _name.dispose();
    _icon.dispose();
    _heading.dispose();
    super.dispose();
  }

  void _set(Map<String, Object?> next, {String? merge}) => editor.apply(
    replaceCard(editor.doc, widget.at, next),
    select: widget.at,
    merge: merge == null ? null : '${widget.at}:$merge',
  );

  Future<void> _pickEntity({required bool append}) async {
    final l = l10n(context);
    final c = widget.scope.manager;
    final picked = await showItemPicker(
      context,
      title: l.settingScreensaverCelestialEntityTitle,
      spec: entitySpec(context, c.commands, domains: cardEntityDomains(_type)),
      selected: append ? null : _card['entity'] as String?,
    );
    final id = picked?.id;
    if (id == null || !mounted) return;
    if (append) {
      final rows = [...(_card['entities'] as List? ?? const []), id];
      _set({..._card, 'entities': rows});
    } else {
      // A tile keeps only the features its new entity offers.
      var next = {..._card, 'entity': id};
      if (_type == 'tile') {
        final offered = tileFeaturesFor(id);
        final kept = [
          for (final f in (_card['features'] as List? ?? const []))
            if (f is Map && offered.contains(f['type'])) f,
        ];
        next = withField(next, 'features', kept);
      }
      _set(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final type = _type;
    final hasActions = const {
      'tile',
      'button',
      'light',
      'sensor',
      'thermostat',
    }.contains(type);
    return Material(
      color: scheme.surfaceContainerLow,
      elevation: 4,
      child: SafeArea(
        left: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      cardTypeName(context, type),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: l.commonClose,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (hasActions)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: 'card',
                      label: Text(l.nativeDashboardsCardTab),
                    ),
                    ButtonSegment(
                      value: 'actions',
                      label: Text(l.pluginActions),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
            Expanded(
              child: ListenableBuilder(
                listenable: editor,
                builder: (context, _) => ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: _tab == 'actions' && hasActions
                      ? _actions(context)
                      : _fields(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _fields(BuildContext context) {
    final l = l10n(context);
    final type = _type;
    final card = _card;
    final grid = DashboardCard.fromJson(card, '').grid;
    final entity = card['entity'] as String?;
    Widget gap() => const SizedBox(height: 16);
    return [
      if (type == 'heading') ...[
        LabeledField(
          label: l.nativeDashboardsHeading,
          child: TextField(
            controller: _heading,
            onChanged: (v) =>
                _set(withField(card, 'heading', v), merge: 'heading'),
          ),
        ),
        gap(),
      ],
      if (type != 'heading' && type != 'entities') ...[
        LabeledField(
          label: l.settingScreensaverCelestialEntityTitle,
          child: PickFieldBox(
            spec: entitySpec(
              context,
              widget.scope.manager.commands,
              domains: cardEntityDomains(type),
            ),
            value: entity ?? '',
            placeholder: l.entityPickerChoose,
            onTap: () => unawaited(_pickEntity(append: false)),
          ),
        ),
        gap(),
        LabeledField(
          label: l.calendarEditName,
          child: TextField(
            controller: _name,
            decoration: InputDecoration(hintText: l.nativeDashboardsFromEntity),
            onChanged: (v) =>
                _set(withField(card, 'name', v.trim()), merge: 'name'),
          ),
        ),
        gap(),
        if (type == 'tile' || type == 'button') ...[
          LabeledField(
            label: l.intercomCallButtonIcon,
            child: TextField(
              controller: _icon,
              decoration: InputDecoration(
                hintText: l.nativeDashboardsFromEntity,
                helperText: 'mdi:lightbulb',
              ),
              onChanged: (v) =>
                  _set(withField(card, 'icon', v.trim()), merge: 'icon'),
            ),
          ),
          gap(),
        ],
      ],
      if (type == 'entities') ...[
        LabeledField(
          label: l.settingScreensaverGlanceEntitiesTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row)
                  in (card['entities'] as List? ?? const []).indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(row is Map ? '${row['entity']}' : '$row'),
                  trailing: IconButton(
                    tooltip: l.commonRemove,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      final rows = [...(card['entities'] as List)]..removeAt(i);
                      _set({...card, 'entities': rows});
                    },
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => unawaited(_pickEntity(append: true)),
                  icon: const Icon(Icons.add),
                  label: Text(l.nativeDashboardsAddEntity),
                ),
              ),
            ],
          ),
        ),
        gap(),
      ],
      ..._features(context, card),
      LabeledField(
        label: l.nativeDashboardsSize,
        child: Column(
          children: [
            _Stepper(
              label: l.nativeDashboardsWidth,
              value: grid.columns,
              shown: '${grid.columns} / 12',
              min: 1,
              max: 12,
              onChanged: (v) => _set(withGrid(card, v, grid.rows)),
            ),
            _Stepper(
              label: l.nativeDashboardsRows,
              value: grid.rows,
              shown: '${grid.rows}',
              min: 1,
              max: 12,
              onChanged: (v) => _set(withGrid(card, grid.columns, v)),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _features(BuildContext context, Map<String, Object?> card) {
    final l = l10n(context);
    final type = card['type'];
    final offered = switch (type) {
      'tile' => tileFeaturesFor(card['entity'] as String?),
      'thermostat' => const ['climate-hvac-modes'],
      _ => const <String>[],
    };
    if (offered.isEmpty) return const [];
    final on = {
      for (final f in (card['features'] as List? ?? const []))
        if (f is Map) f['type'],
    };
    String name(String f) => switch (f) {
      'light-brightness' => l.nativeDashboardsLightBrightness,
      'cover-open-close' => l.nativeDashboardsCoverOpenClose,
      _ => l.nativeDashboardsHvacModes,
    };
    return [
      LabeledField(
        label: l.groundControlFeatures,
        child: Column(
          children: [
            for (final f in offered)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(name(f)),
                value: on.contains(f),
                onChanged: (yes) {
                  final kept = [
                    for (final x in (card['features'] as List? ?? const []))
                      if (!(x is Map && x['type'] == f)) x,
                    if (yes) {'type': f},
                  ];
                  _set(withField(card, 'features', kept));
                },
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _actions(BuildContext context) {
    final l = l10n(context);
    final card = _card;
    Widget action(String key, String label) {
      final own = card[key];
      final current = own is Map ? '${own['action']}' : 'default';
      const plain = {'default', 'toggle', 'more-info', 'none'};
      final custom = !plain.contains(current);
      return LabeledField(
        label: label,
        child: DropdownButtonFormField<String>(
          initialValue: custom ? 'custom' : current,
          items: [
            DropdownMenuItem(value: 'default', child: Text(l.fleetDefault)),
            DropdownMenuItem(
              value: 'toggle',
              child: Text(l.gestureToggleEntity),
            ),
            DropdownMenuItem(
              value: 'more-info',
              child: Text(l.nativeDashboardsMoreInfo),
            ),
            DropdownMenuItem(value: 'none', child: Text(l.fleetNothing)),
            // An action the editor does not build stays as it was.
            if (custom)
              DropdownMenuItem(
                value: 'custom',
                child: Text(l.nativeDashboardsCustomAction),
              ),
          ],
          onChanged: (v) {
            if (v == null || v == 'custom') return;
            _set(withField(card, key, v == 'default' ? null : {'action': v}));
          },
        ),
      );
    }

    return [
      action('tap_action', l.nativeDashboardsTap),
      const SizedBox(height: 16),
      action('hold_action', l.gestureHoldPress),
    ];
  }
}

/// A number with a step down and a step up.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.shown,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final String shown;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        onPressed: value > min ? () => onChanged(value - 1) : null,
        icon: const Icon(Icons.remove),
      ),
      SizedBox(
        width: 56,
        child: Text(
          shown,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      IconButton(
        onPressed: value < max ? () => onChanged(value + 1) : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}
