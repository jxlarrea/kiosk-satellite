import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../color_picker.dart';
import '../entity_picker.dart';
import '../ground_control_tag.dart';
import '../kit.dart';
import '../mdi_icon.dart';
import '../picker_dialog.dart';
import '../plugin_list_setting.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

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
    'mini-graph' => l.nativeDashboardsMiniGraph,
    'clock-weather' => l.nativeDashboardsClockWeather,
    'picture-entity' => l.nativeDashboardsCamera,
    'cover' => l.nativeDashboardsCover,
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
    'mini-graph' => l.nativeDashboardsMiniGraphHint,
    'clock-weather' => l.nativeDashboardsClockWeatherHint,
    'picture-entity' => l.nativeDashboardsCameraHint,
    'cover' => l.nativeDashboardsCoverHint,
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
  'mini-graph': 'mdi:chart-bell-curve-cumulative',
  'clock-weather': 'mdi:weather-partly-cloudy',
  'picture-entity': 'mdi:cctv',
  'cover': 'mdi:window-shutter',
};

/// The card types by kind, as the Add card picker groups them.
const cardTypeGroups = {
  'controls': ['tile', 'light', 'thermostat', 'cover', 'button'],
  'information': [
    'sensor',
    'entities',
    'mini-graph',
    'clock-weather',
    'picture-entity',
  ],
  'layout': ['heading'],
};

/// The Add card picker, in the frame and look of the entity and dashboard
/// pickers: a search, chips for each kind of card, and a tile for each
/// type with its icon, name and what it shows. The type, or null when
/// dismissed.
Future<String?> showCardPicker(BuildContext context) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (context) => PickerDialog<String>(
    title: l10n(context).nativeDashboardsAddCard,
    builder: (close) => _CardPicker(onPick: close),
  ),
);

class _CardPicker extends StatefulWidget {
  const _CardPicker({required this.onPick});

  final void Function(String?) onPick;

  @override
  State<_CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends State<_CardPicker> {
  final _search = TextEditingController();
  String _query = '';
  String? _group;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _groupName(BuildContext context, String key) {
    final l = l10n(context);
    return switch (key) {
      'controls' => l.nativeDashboardsControls,
      'information' => l.nativeDashboardsInformation,
      _ => l.nativeDashboardsLayout,
    };
  }

  Widget _searchBox(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide.none,
    );
    return SizedBox(
      height: 44,
      child: TextField(
        controller: _search,
        onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 14.5),
        decoration: InputDecoration(
          hintText: l10n(context).nativeDashboardsSearchCards,
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerHighest,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          prefixIcon: Icon(
            Icons.search,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).deleteButtonTooltip,
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                ),
          border: pill,
          enabledBorder: pill,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: scheme.primary, width: 1.5),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final shown = [
      for (final MapEntry(key: group, value: types) in cardTypeGroups.entries)
        if (_group == null || _group == group)
          for (final type in types)
            if (_query.isEmpty ||
                cardTypeName(context, type).toLowerCase().contains(_query) ||
                _cardTypeHint(context, type).toLowerCase().contains(_query))
              type,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 520;
        final title = Text(
          l.nativeDashboardsAddCard,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge,
        );
        Widget chip(String label, String? value) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(label),
            selected: _group == value,
            showCheckmark: false,
            onSelected: (_) => setState(() => _group = value),
          ),
        );
        return Padding(
          padding: wide ? EdgeInsets.zero : const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 16),
                    SizedBox(width: 300, child: _searchBox(context)),
                  ],
                )
              else ...[
                title,
                const SizedBox(height: 10),
                _searchBox(context),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    chip(haText(context, 'All'), null),
                    for (final group in cardTypeGroups.keys)
                      chip(_groupName(context, group), group),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 140,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _CardTypeTile(
                    type: shown[i],
                    onTap: () => widget.onPick(shown[i]),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => widget.onPick(null),
                  child: Text(l.commonCancel),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One card type in the Add card picker, as the dashboard picker's view
/// tiles: its icon in a rounded square, its name and what it shows.
class _CardTypeTile extends StatelessWidget {
  const _CardTypeTile({required this.type, required this.onTap});

  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(16);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: MdiIcon(
                  name: _cardTypeIcons[type]!,
                  size: 22,
                  color: scheme.onPrimaryContainer,
                  fallback: Icons.dashboard_outlined,
                ),
              ),
              // The name right under the icon, whatever the length of
              // what follows.
              const SizedBox(height: 12),
              Text(
                cardTypeName(context, type),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Flexible(
                child: Text(
                  _cardTypeHint(context, type),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar that floats at the bottom of a dashboard in edit mode, so the
/// top of the dashboard stays the user's: the view on screen when there are
/// several, Undo and Redo, Add card and Add section, and Done. On a narrow
/// screen the two Add buttons keep only their icons.
class DashboardEditBar extends StatelessWidget {
  const DashboardEditBar({
    super.key,
    required this.editor,
    required this.manager,
    required this.view,
    required this.viewPath,
    required this.compact,
    required this.onAddCard,
    required this.onAddSection,
    required this.onViewSettings,
    required this.onAddView,
  });

  final DashboardEditor editor;
  final NativeDashboardManager manager;
  final DashboardView view;
  final ValueNotifier<String?> viewPath;
  final bool compact;
  final VoidCallback onAddCard;
  final VoidCallback onAddSection;
  final VoidCallback onViewSettings;
  final VoidCallback onAddView;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final views = editor.dashboard.views;
    Widget rule() => Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: scheme.outlineVariant,
    );
    Widget add(IconData icon, String label, VoidCallback onTap) => compact
        ? IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon))
        : TextButton.icon(
            onPressed: onTap,
            icon: Icon(icon),
            label: Text(label),
          );
    return Material(
      elevation: 6,
      color: scheme.surfaceContainerHigh,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The view on screen: the other views to switch to, its
            // settings and Add view.
            ...[
              PopupMenuButton<String>(
                tooltip: l.libraryView,
                onSelected: (value) {
                  switch (value) {
                    case '\u0000settings':
                      onViewSettings();
                    case '\u0000add':
                      onAddView();
                    default:
                      editor.select(null);
                      viewPath.value = value;
                  }
                },
                itemBuilder: (context) => [
                  for (final v in views)
                    CheckedPopupMenuItem(
                      value: v.path,
                      checked: v.path == view.path,
                      child: Text(v.title),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: '\u0000settings',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.tune),
                      title: Text(l.nativeDashboardsViewSettings),
                    ),
                  ),
                  PopupMenuItem(
                    value: '\u0000add',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.add),
                      title: Text(l.compassAddView),
                    ),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: compact ? 90 : 180,
                        ),
                        child: Text(
                          view.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
              rule(),
            ],
            // What the visibility conditions show for someone else,
            // another time or another kiosk. Lit while it is in use.
            ValueListenableBuilder<VisibilityPreview?>(
              valueListenable: manager.preview,
              builder: (context, preview, _) {
                final on = preview != null && !preview.isEmpty;
                return IconButton(
                  tooltip: l.nativeDashboardsPreviewAs,
                  isSelected: on,
                  style: on
                      ? IconButton.styleFrom(
                          backgroundColor: scheme.secondaryContainer,
                          foregroundColor: scheme.onSecondaryContainer,
                        )
                      : null,
                  onPressed: () =>
                      unawaited(showPreviewAsDialog(context, manager)),
                  icon: const Icon(Icons.visibility_outlined),
                );
              },
            ),
            rule(),
            IconButton(
              tooltip: l.gestureUndo,
              onPressed: editor.canUndo ? editor.undo : null,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: l.nativeDashboardsRedo,
              onPressed: editor.canRedo ? editor.redo : null,
              icon: const Icon(Icons.redo),
            ),
            rule(),
            add(Icons.add_box_outlined, l.nativeDashboardsAddCard, onAddCard),
            add(
              Icons.dashboard_customize_outlined,
              l.nativeDashboardsAddSection,
              onAddSection,
            ),
            rule(),
            FilledButton(
              onPressed: () => unawaited(manager.finishEditing()),
              child: Text(l.dashboardPickerDone),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dashboard in edit mode: the view's cards, each picked by a tap
/// rather than run, with a toolbar on the one picked. As in Home
/// Assistant, the sections spread apart, each in a dashed outline with an
/// Add card slot at its end and a tab on its top right corner, whose handle
/// drags the section to another one's place and whose button opens its
/// settings. The edit bar floats at the bottom, and the settings of the
/// picked card or section open over the right side.
class DashboardEditCanvas extends StatefulWidget {
  const DashboardEditCanvas({
    super.key,
    required this.editor,
    required this.manager,
    required this.view,
    required this.viewPath,
    required this.scope,
    this.shows,
    this.onReport,
  });

  /// Drawn offscreen for the remote admin's editor: no edit bar, panels or
  /// scrolling, and where each part landed told to [onReport].
  bool get remote => onReport != null;
  final void Function(EditCanvasReport report)? onReport;

  final DashboardEditor editor;
  final NativeDashboardManager manager;
  final DashboardView view;
  final ValueNotifier<String?> viewPath;
  final CardScope scope;

  /// Whether a part with a `visibility` list shows now. Edit mode keeps
  /// hidden parts in place, dimmed.
  final bool Function(Object? visibility)? shows;

  @override
  State<DashboardEditCanvas> createState() => DashboardEditCanvasState();
}

class DashboardEditCanvasState extends State<DashboardEditCanvas> {
  /// Whether [card] at [at] is hidden now by its own conditions or its
  /// section's.
  bool _hiddenNow(DashboardCard card, CardAt at) {
    final shows = widget.shows;
    if (shows == null) return false;
    final view = widget.view;
    final section = switch (at.section) {
      headerSection => view.header,
      footerSection => view.footer,
      final i when i >= 0 && i < view.sections.length => view.sections[i],
      _ => null,
    };
    return !shows(card.config['visibility']) ||
        !shows(section?.raw['visibility']);
  }

  /// Whether the settings panel of the picked card or section is open.
  bool _settings = false;

  /// Whether the settings panel of the view on screen is open.
  bool _viewSettings = false;

  /// Whether the next frame scrolls the picked card or section into view,
  /// after an add or a copy that may land out of sight.
  bool _reveal = false;
  final _picked = GlobalKey();

  /// The section being dragged by its handle, by its place in the view,
  /// and where it would land now: a column, above a section or at the
  /// column's bottom.
  int? _dragging;
  ({int column, int? before})? _drop;

  /// The column gap being dragged to resize the columns beside it, the
  /// widths when it began and the share it has moved since.
  int? _resizing;
  List<double> _resizeFrom = const [];
  double _resized = 0;
  int _resizeId = 0;

  /// Where the finger holds the dragged section's outline, from its top
  /// left corner, and where it last touched a handle.
  Offset _grab = Offset.zero;
  Offset _downAt = Offset.zero;

  /// The view as laid out without a drag's preview, which a drag measures
  /// its columns and sections against, the room above it, and the
  /// outlines by each section's place.
  ViewLayout? _base;
  double _lift = 0;
  List<Rect> _outlines = const [];
  final _content = GlobalKey();
  final _scroll = ScrollController();

  /// Sideways, to the part of the dashboard under a settings panel.
  final _sideways = ScrollController();
  final _viewport = GlobalKey();

  DashboardEditor get editor => widget.editor;

  int get _viewIndex {
    final i = editor.dashboard.views.indexWhere(
      (v) => v.path == widget.view.path,
    );
    return i < 0 ? 0 : i;
  }

  /// Adds a card from the picker to [section] of the view (the picked
  /// card's or section's, else the last) and opens its settings.
  Future<void> add({int? section}) async {
    final type = await showCardPicker(context);
    if (type == null || !mounted) return;
    final v = _viewIndex;
    final sections = editor.dashboard.views[v].sections.length;
    final target =
        section ??
        editor.selected?.section ??
        editor.selectedSection ??
        (sections == 0 ? null : sections - 1);
    final made = addCard(editor.doc, v, target, newCard(type));
    editor.apply(made.doc, select: made.at);
    setState(() => _settings = _reveal = true);
  }

  /// Adds an empty section at the end of the view and picks it.
  /// Opens the settings of the view on screen.
  void openViewSettings() {
    editor.select(null);
    setState(() => _viewSettings = true);
  }

  /// Adds a view after the others, shows it and opens its settings to
  /// name it.
  void addNewView() {
    final title =
        '${l10n(context).libraryView} ${editor.dashboard.views.length + 1}';
    final made = addView(editor.doc, title);
    editor.apply(made.doc);
    widget.viewPath.value = made.path;
    openViewSettings();
  }

  Future<void> _removeView() async {
    final l = l10n(context);
    final sure = await showConfirmDialog(
      context,
      title: l.nativeDashboardsRemoveViewTitle,
      message: l.nativeDashboardsRemoveViewMessage,
      confirmLabel: l.commonRemove,
      destructive: true,
    );
    if (!sure || !mounted) return;
    final v = _viewIndex;
    final next = removeView(editor.doc, v);
    if (next == null) return;
    editor.apply(next);
    final views = editor.dashboard.views;
    widget.viewPath.value = views[v.clamp(0, views.length - 1)].path;
    setState(() => _viewSettings = false);
  }

  void _moveView(int by) {
    final next = moveView(editor.doc, _viewIndex, by);
    if (next != null) editor.apply(next);
  }

  /// The column each section stands in on screen and how many columns
  /// there are, to pin them when a section is placed by hand.
  ({List<int?> columns, int count}) _pins() {
    final base = _base;
    final view = editor.dashboard.views[_viewIndex];
    if (base == null) return (columns: const [], count: view.maxColumns);
    return (
      columns: List<int?>.from(base.sectionColumns),
      count: base.ownColumns ? view.maxColumns : base.columns,
    );
  }

  /// Adds an empty section at the bottom of [column] and picks it.
  void _addSectionTo(int column) {
    final pins = _pins();
    final made = addSectionTo(
      editor.doc,
      _viewIndex,
      column,
      columns: pins.columns,
      count: pins.count,
    );
    editor.apply(made.doc, section: made.section);
    setState(() {
      _settings = false;
      _reveal = true;
    });
  }

  /// Moves the gap after [column] by [dx], widening one neighbor and
  /// narrowing the other, never below [minOwnColumnWidth].
  void _resize(int column, double dx, double usable) {
    _resized += dx / usable;
    final from = _resizeFrom;
    if (column + 1 >= from.length) return;
    final least = (minOwnColumnWidth + 12) / usable;
    final pair = from[column] + from[column + 1];
    if (pair < 2 * least) return;
    final left = (from[column] + _resized).clamp(least, pair - least);
    final shares = [...from];
    shares[column] = left;
    shares[column + 1] = pair - left;
    editor.apply(
      withColumnWidths(editor.doc, _viewIndex, [
        for (final w in shares) (w * 100).round(),
      ]),
      merge: 'widths:$_resizeId',
    );
  }

  void addEmptySection() {
    final made = addSection(editor.doc, _viewIndex);
    editor.apply(made.doc, section: made.section);
    setState(() {
      _settings = false;
      _reveal = true;
    });
  }

  void _act(CardAt at, String action) {
    switch (action) {
      case 'settings':
        setState(() => _settings = _reveal = true);
      case 'up' || 'down':
        final moved = moveCard(editor.doc, at, action == 'up' ? -1 : 1);
        if (moved != null) editor.apply(moved.doc, select: moved.at);
      case 'duplicate':
        final copy = duplicateCard(editor.doc, at);
        editor.apply(copy.doc, select: copy.at);
        setState(() => _reveal = true);
      case 'remove':
        setState(() => _settings = false);
        editor.apply(removeCard(editor.doc, at));
    }
  }

  /// Opens the settings of the section at [section].
  void _editSection(int section) {
    editor.selectSection(section);
    setState(() => _settings = _reveal = true);
  }

  /// The view [doc] draws in edit mode: each section closes with an Add
  /// card slot, a card of its own the layout places like any other. So no
  /// section is empty, and the layout's sections line up with the view's.
  DashboardView _drawnView(Map<String, Object?> doc, int v) {
    final drawn = copyDashboardDoc(doc);
    final drawnView = ((drawn['views'] as List)[v] as Map);
    final sections = (drawnView['sections'] as List?) ?? const [];
    // The header and footer show in edit mode even when empty, with their
    // own slot, so cards can be added to them.
    for (final key in const ['header', 'footer']) {
      drawnView[key] ??= <String, Object?>{'cards': <Object?>[]};
    }
    for (final s in [drawnView['header'], ...sections, drawnView['footer']]) {
      (((s as Map)['cards'] ??= <Object?>[]) as List).add({
        'type': '_add',
        'grid_options': {'columns': 12, 'rows': 1},
      });
    }
    return NativeDashboard.fromJson(drawn).views[v];
  }

  /// Starts dragging the section at [section], grabbed at [global].
  void _dragStart(int section, Offset global) {
    final box = _content.currentContext?.findRenderObject() as RenderBox?;
    final at = _outlines.elementAtOrNull(section);
    setState(() {
      editor.select(null);
      _settings = false;
      _dragging = section;
      _drop = null;
      _grab = box == null || at == null
          ? Offset.zero
          : box.globalToLocal(global) - at.topLeft;
    });
  }

  /// Follows a dragged section: scrolls near the canvas's top and bottom
  /// edges, and finds where it lands: the column under the ghost, above
  /// the first of its sections lower than the ghost or at its bottom. The
  /// sections reflow to show it.
  void _dragUpdate(Offset global) {
    final from = _dragging;
    if (from == null) return;
    final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (viewport != null && _scroll.hasClients) {
      final y = viewport.globalToLocal(global).dy;
      final p = _scroll.position;
      final step = y < 64
          ? -14.0
          : y > viewport.size.height - 120
          ? 14.0
          : 0.0;
      if (step != 0) {
        _scroll.jumpTo((p.pixels + step).clamp(0.0, p.maxScrollExtent));
      }
    }
    final box = _content.currentContext?.findRenderObject() as RenderBox?;
    final base = _base;
    final size = _outlines.elementAtOrNull(from)?.size;
    if (box == null || base == null || size == null) return;
    // The point that decides: across the ghost's middle, near its top, in
    // the layout's own coordinates.
    final ghost = box.globalToLocal(global) - _grab;
    final probe =
        ghost + Offset(size.width / 2, math.min(size.height / 2, 60) - _lift);
    final column = base.columnAt(probe.dx);
    int? before;
    for (var i = 0; i < base.sections.length; i++) {
      if (i == from || base.sectionColumns[i] != column) continue;
      if (base.sections[i].center.dy > probe.dy) {
        before = i;
        break;
      }
    }
    final next = (column: column, before: before);
    if (next != _drop) setState(() => _drop = next);
  }

  /// Drops the dragged section where the sections show it.
  void _dragEnd() {
    final from = _dragging, drop = _drop;
    setState(() {
      _dragging = null;
      _drop = null;
    });
    if (from == null || drop == null) return;
    final pins = _pins();
    final placed = placeSection(
      editor.doc,
      _viewIndex,
      from,
      drop.column,
      drop.before,
      columns: pins.columns,
      count: pins.count,
    );
    editor.apply(placed.doc, section: placed.section);
  }

  List<(IconData, String, VoidCallback)> _cardTools(
    BuildContext context,
    CardAt at,
  ) {
    final l = l10n(context);
    return [
      (
        Icons.edit_outlined,
        l.nativeDashboardsCardSettings,
        () => _act(at, 'settings'),
      ),
      (Icons.arrow_upward, l.commonMoveUp, () => _act(at, 'up')),
      (Icons.arrow_downward, l.commonMoveDown, () => _act(at, 'down')),
      (
        Icons.content_copy_outlined,
        l.fleetDuplicate,
        () => _act(at, 'duplicate'),
      ),
      (Icons.delete_outline, l.commonRemove, () => _act(at, 'remove')),
    ];
  }

  @override
  void dispose() {
    _scroll.dispose();
    _sideways.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, m = scope.metrics;
    final scheme = Theme.of(context).colorScheme;
    final v = _viewIndex;
    // While a section is dragged the view shows it where it would land,
    // and each section keeps its own place in [order] for its widgets.
    final from = _dragging, drop = _drop;
    final count = editor.dashboard.views[v].sections.length;
    var order = List<int>.generate(count, (i) => i);
    var doc = editor.doc;
    if (from != null && drop != null) {
      final pins = _pins();
      final placed = placeSection(
        doc,
        v,
        from,
        drop.column,
        drop.before,
        columns: pins.columns,
        count: pins.count,
      );
      doc = placed.doc;
      order = placed.order;
    }
    final view = _drawnView(doc, v);
    final baseView = identical(doc, editor.doc)
        ? view
        : _drawnView(editor.doc, v);
    final cardAtOf = Map<DashboardCard, CardAt>.identity();
    final slotOf = Map<DashboardCard, int>.identity();
    for (final (si, s) in [
      (headerSection, view.header!),
      ...view.sections.indexed,
      (footerSection, view.footer!),
    ]) {
      for (final (ci, c) in s.cards.indexed) {
        if (ci == s.cards.length - 1) {
          slotOf[c] = si;
        } else {
          cardAtOf[c] = (view: v, section: si, card: ci);
        }
      }
    }
    // A section's own place, which its widgets keep so they glide during a
    // drag. The header and footer keep theirs.
    int own(int si) => si < 0 ? si : order[si];
    Key cardKey(DashboardCard c) {
      final si = slotOf[c] ?? cardAtOf[c]!.section;
      final ci = slotOf.containsKey(c) ? 'add' : '${cardAtOf[c]!.card}';
      return ValueKey('card-${own(si)}-$ci');
    }

    final selected = editor.selected;
    final pickedCard = selected != null && selected.view == v;
    final pickedSection = editor.selectedSection;
    // A picked card or section takes the panel from the view's settings.
    final viewPanel = _viewSettings && !pickedCard && pickedSection == null;
    final open =
        viewPanel || (_settings && (pickedCard || pickedSection != null));
    if (_reveal) {
      _reveal = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _picked.currentContext;
        if (target == null || !target.mounted) return;
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: .4,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      });
    }
    // Home Assistant's edit mode spreads the sections apart, each in a
    // dashed outline with a tab on its top right corner.
    final em = m.editing;
    final inset = em.editInset, tab = em.editTab;
    final outlineRadius = m.radius + inset;
    // Only a drag animates: other changes land at once.
    final glide = from != null
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 640;
        final panelWidth = narrow ? box.maxWidth : 420.0;
        // The dashboard keeps its full width under a settings panel, so it
        // looks as it will. The panel lies over its right side, and the
        // dashboard scrolls sideways to what is under it.
        final canvasWidth = box.maxWidth;
        final viewWidth = open && !narrow
            ? box.maxWidth - panelWidth
            : box.maxWidth;
        // The footer keeps clear of the columns' Add section slots.
        final belowColumns = m.rowHeight + inset + m.sectionGap;
        final layout = layoutView(
          view,
          canvasWidth,
          em,
          keepColumns: true,
          belowColumns: belowColumns,
        );
        _base = identical(view, baseView)
            ? layout
            : layoutView(
                baseView,
                canvasWidth,
                em,
                keepColumns: true,
                belowColumns: belowColumns,
              );
        // Room under the cards to scroll them clear of the floating bar,
        // and above them for the first sections' tabs.
        final barRoom = widget.remote ? 0.0 : 96.0;
        final lift = inset + tab;
        Rect down(Rect r) => r.shift(Offset(0, lift));
        Rect outline(Rect section) => down(section.inflate(inset));
        _lift = lift;
        // Each column ends with an Add section slot, so an empty column
        // shows where a section can go.
        final slotHeight = m.rowHeight;
        final slots = [
          for (var c = 0; c < layout.columns; c++)
            // As wide as the outlines, a usual gap under the last one.
            down(
              Rect.fromLTWH(
                layout.columnLefts[c] - inset,
                layout.columnBottoms[c] > 0
                    ? layout.columnBottoms[c] + inset + m.sectionGap
                    : -inset,
                layout.columnWidths[c] + 2 * inset,
                slotHeight,
              ),
            ),
        ];
        final contentHeight = math.max(
          layout.height + lift,
          slots.fold(0.0, (h, r) => math.max(h, r.bottom)) + m.padding,
        );
        final editView = editor.dashboard.views[v];
        final header = layout.header, footer = layout.footer;
        final gapTop = header == null ? 0.0 : outline(header).bottom + 4;
        final gapBottom = footer == null
            ? contentHeight
            : outline(footer).top - 4;
        final usable = layout.columnWidths.fold(0.0, (a, b) => a + b);
        final outlines = [for (final r in layout.sections) outline(r)];
        // The outlines by each section's own place, for a drag's start.
        _outlines = List.filled(outlines.length, Rect.zero);
        for (final (i, r) in outlines.indexed) {
          _outlines[order[i]] = r;
        }
        final onReport = widget.onReport;
        if (onReport != null) {
          // Where each part is, from the picture's top left corner.
          final top = m.edge(view, 'top');
          Rect at(Rect r) => r.shift(Offset(0, top));
          final gaps = <({Rect rect, int column})>[
            if (layout.ownColumns)
              for (var c = 0; c < layout.columns - 1; c++)
                (
                  rect: at(
                    Rect.fromLTRB(
                      layout.columnLefts[c] +
                          layout.columnWidths[c] +
                          em.columnGap / 2 -
                          10,
                      gapTop,
                      layout.columnLefts[c] +
                          layout.columnWidths[c] +
                          em.columnGap / 2 +
                          10,
                      gapBottom,
                    ),
                  ),
                  column: c,
                ),
          ];
          onReport(
            EditCanvasReport(
              height: top + contentHeight,
              cards: [
                for (final p in layout.cards)
                  if (cardAtOf[p.card] case final a?)
                    (
                      rect: at(down(p.rect)),
                      at: a,
                      type: p.card.type,
                      hidden: _hiddenNow(p.card, a),
                    ),
              ],
              addCard: [
                for (final p in layout.cards)
                  if (slotOf[p.card] case final si?)
                    (rect: at(down(p.rect)), section: si),
              ],
              sections: [
                for (final (i, r) in outlines.indexed)
                  (
                    outline: at(r),
                    tab: at(
                      Rect.fromLTWH(
                        r.right - outlineRadius - _tabWidth,
                        r.top - tab,
                        _tabWidth,
                        tab,
                      ),
                    ),
                    section: order[i],
                  ),
              ],
              addSection: [
                for (final (c, r) in slots.indexed) (rect: at(r), column: c),
              ],
              gaps: gaps,
              header: header == null ? null : at(outline(header)),
              footer: footer == null ? null : at(outline(footer)),
              sectionColumns: List<int?>.from(layout.sectionColumns),
              columnCount: layout.ownColumns
                  ? editView.maxColumns
                  : layout.columns,
              shares: editView.columnWidths,
              usable: usable,
            ),
          );
        }
        Rect? cardRect;
        if (pickedCard && from == null) {
          for (final p in layout.cards) {
            if (cardAtOf[p.card] == selected) cardRect = down(p.rect);
          }
        }
        return Stack(
          children: [
            Positioned(
              key: _viewport,
              left: 0,
              top: 0,
              bottom: 0,
              width: viewWidth,
              child: GestureDetector(
                // A tap on the page away from the cards lets go of the pick.
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  editor.select(null);
                  setState(() => _settings = _viewSettings = false);
                },
                child: view.sections.isEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: barRoom / 2),
                          child: Text(
                            l.nativeDashboardsEmptyView,
                            style: TextStyle(color: scope.theme.muted),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scroll,
                        padding: EdgeInsets.only(
                          top: m.edge(view, 'top'),
                          bottom: barRoom,
                        ),
                        child: SingleChildScrollView(
                          controller: _sideways,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            key: _content,
                            width: canvasWidth,
                            height: contentHeight,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // The header and footer: dashed bands across
                                // the full width, each named on its outline.
                                for (final (band, label) in [
                                  (layout.header, l.nativeDashboardsHeader),
                                  (layout.footer, l.nativeDashboardsFooter),
                                ])
                                  if (band != null)
                                    Positioned.fromRect(
                                      key: ValueKey('band-$label'),
                                      rect: outline(band),
                                      child: _BandOutline(
                                        label: label,
                                        radius: outlineRadius,
                                        color: scope.theme.muted.withValues(
                                          alpha: .55,
                                        ),
                                      ),
                                    ),
                                for (final (i, r) in outlines.indexed)
                                  AnimatedPositioned.fromRect(
                                    key: ValueKey('section-${order[i]}'),
                                    duration: glide,
                                    curve: Curves.easeOut,
                                    rect: r,
                                    child: KeyedSubtree(
                                      key: i == pickedSection ? _picked : null,
                                      child: _SectionOutline(
                                        radius: outlineRadius,
                                        // Where the dragged section lands
                                        // shows solid.
                                        color:
                                            i == pickedSection ||
                                                order[i] == from
                                            ? scheme.primary
                                            : scope.theme.muted.withValues(
                                                alpha: .55,
                                              ),
                                        solid:
                                            i == pickedSection ||
                                            order[i] == from,
                                      ),
                                    ),
                                  ),
                                for (final p in layout.cards)
                                  AnimatedPositioned.fromRect(
                                    key: cardKey(p.card),
                                    duration: glide,
                                    curve: Curves.easeOut,
                                    rect: down(p.rect),
                                    child: Opacity(
                                      opacity:
                                          from != null &&
                                              own(
                                                    slotOf[p.card] ??
                                                        cardAtOf[p.card]!
                                                            .section,
                                                  ) ==
                                                  from
                                          ? .35
                                          : 1,
                                      child: slotOf.containsKey(p.card)
                                          ? _AddSlot(
                                              scope: scope,
                                              onTap: () => unawaited(
                                                add(section: slotOf[p.card]),
                                              ),
                                            )
                                          : _EditableCard(
                                              key: cardAtOf[p.card] == selected
                                                  ? _picked
                                                  : null,
                                              card: p.card,
                                              at: cardAtOf[p.card]!,
                                              hidden: _hiddenNow(
                                                p.card,
                                                cardAtOf[p.card]!,
                                              ),
                                              selected:
                                                  cardAtOf[p.card] == selected,
                                              scope: scope,
                                              onTap: editor.select,
                                            ),
                                    ),
                                  ),
                                // Each section's tab, on its outline's top
                                // right corner: the handle that drags the
                                // section and the button for its settings.
                                for (final (i, r) in outlines.indexed)
                                  AnimatedPositioned(
                                    key: ValueKey('tab-${order[i]}'),
                                    duration: glide,
                                    curve: Curves.easeOut,
                                    right:
                                        canvasWidth - r.right + outlineRadius,
                                    top: r.top - tab,
                                    height: tab,
                                    child: _SectionTab(
                                      picked: i == pickedSection,
                                      onEdit: () => _editSection(i),
                                      feedback: _SectionGhost(
                                        size: r.size,
                                        radius: outlineRadius,
                                        color: scheme.primary,
                                      ),
                                      feedbackOffset: Offset(
                                        -(r.width - outlineRadius - _tabWidth),
                                        tab,
                                      ),
                                      section: i,
                                      onPointerDown: (p) => _downAt = p,
                                      onDragStart: () => _dragStart(i, _downAt),
                                      onDragUpdate: _dragUpdate,
                                      onDragEnd: _dragEnd,
                                    ),
                                  ),
                                for (final (c, r) in slots.indexed)
                                  Positioned.fromRect(
                                    key: ValueKey('column-slot-$c'),
                                    rect: r,
                                    child: _AddSectionSlot(
                                      scope: scope,
                                      radius: outlineRadius,
                                      onTap: () => _addSectionTo(c),
                                    ),
                                  ),
                                // The gaps between the view's own columns
                                // drag to resize the columns beside them.
                                if (layout.ownColumns && from == null)
                                  for (var c = 0; c < layout.columns - 1; c++)
                                    Positioned(
                                      key: ValueKey('column-gap-$c'),
                                      left:
                                          layout.columnLefts[c] +
                                          layout.columnWidths[c] +
                                          em.columnGap / 2 -
                                          10,
                                      width: 20,
                                      // Between the header and the footer,
                                      // which span the gap.
                                      top: gapTop,
                                      height: gapBottom - gapTop,
                                      child: _ColumnGap(
                                        active: _resizing == c,
                                        shares: (
                                          editView.columnWidths[c],
                                          editView.columnWidths[c + 1],
                                        ),
                                        onStart: () => setState(() {
                                          editor.select(null);
                                          _resizing = c;
                                          _resizeFrom = editView.columnWidths;
                                          _resized = 0;
                                          _resizeId++;
                                        }),
                                        onMove: (dx) => _resize(c, dx, usable),
                                        onEnd: () =>
                                            setState(() => _resizing = null),
                                      ),
                                    ),
                                if (cardRect != null)
                                  Positioned(
                                    // Over the card's top right corner, kept
                                    // on screen for a card at an edge.
                                    left: (cardRect.right - 8 - _toolbarWidth)
                                        .clamp(
                                          8.0,
                                          math.max(
                                            8.0,
                                            canvasWidth - _toolbarWidth - 8,
                                          ),
                                        ),
                                    top: cardRect.top - 20,
                                    child: _Toolbar(
                                      tools: _cardTools(context, selected!),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            if (!(open && narrow) && !widget.remote)
              Positioned(
                left: 0,
                width: viewWidth,
                bottom: 16,
                child: Center(
                  // Icons alone where the labels do not fit, and smaller
                  // rather than cut on the narrowest screens.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: DashboardEditBar(
                        editor: editor,
                        manager: widget.manager,
                        view: widget.view,
                        viewPath: widget.viewPath,
                        compact: viewWidth < 840,
                        onAddCard: () => unawaited(add()),
                        onAddSection: addEmptySection,
                        onViewSettings: openViewSettings,
                        onAddView: addNewView,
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
                child: viewPanel
                    ? ViewSettingsPanel(
                        key: ValueKey(('view', widget.view.path)),
                        editor: editor,
                        view: v,
                        onClose: () => setState(() => _viewSettings = false),
                        onMove: _moveView,
                        onRemove: () => unawaited(_removeView()),
                        manager: widget.manager,
                      )
                    : pickedCard
                    ? CardSettingsPanel(
                        key: ValueKey(selected),
                        editor: editor,
                        at: selected,
                        scope: scope,
                        onClose: () => setState(() => _settings = false),
                      )
                    : SectionSettingsPanel(
                        key: ValueKey(('section', pickedSection)),
                        editor: editor,
                        view: v,
                        section: pickedSection!,
                        onClose: () => setState(() => _settings = false),
                        manager: widget.manager,
                      ),
              ),
          ],
        );
      },
    );
  }
}

/// The width of a section's tab in edit mode: the drag handle and the
/// settings button.
const _tabWidth = 92.0;

/// Where the parts of a view in edit mode landed, for the remote admin's
/// editor to lay its clicks and drags over the picture: the cards and
/// their Add card slots, each section's outline and tab, the Add section
/// slot of each column, the gaps that resize the columns, the header and
/// footer bands, and what placing a section needs (the column each
/// section stands in, how many columns there are, their shares and the
/// width they share).
class EditCanvasReport {
  const EditCanvasReport({
    required this.height,
    required this.cards,
    required this.addCard,
    required this.sections,
    required this.addSection,
    required this.gaps,
    required this.header,
    required this.footer,
    required this.sectionColumns,
    required this.columnCount,
    required this.shares,
    required this.usable,
  });

  final double height;
  final List<({Rect rect, CardAt at, String type, bool hidden})> cards;
  final List<({Rect rect, int section})> addCard;
  final List<({Rect outline, Rect tab, int section})> sections;
  final List<({Rect rect, int column})> addSection;
  final List<({Rect rect, int column})> gaps;
  final Rect? header;
  final Rect? footer;
  final List<int?> sectionColumns;
  final int columnCount;
  final List<double> shares;
  final double usable;

  /// The same parts moved by [by], for a page margin a theme keeps.
  EditCanvasReport shifted(Offset by) => EditCanvasReport(
    height: height,
    cards: [
      for (final c in cards)
        (rect: c.rect.shift(by), at: c.at, type: c.type, hidden: c.hidden),
    ],
    addCard: [
      for (final a in addCard) (rect: a.rect.shift(by), section: a.section),
    ],
    sections: [
      for (final s in sections)
        (
          outline: s.outline.shift(by),
          tab: s.tab.shift(by),
          section: s.section,
        ),
    ],
    addSection: [
      for (final a in addSection) (rect: a.rect.shift(by), column: a.column),
    ],
    gaps: [for (final g in gaps) (rect: g.rect.shift(by), column: g.column)],
    header: header?.shift(by),
    footer: footer?.shift(by),
    sectionColumns: sectionColumns,
    columnCount: columnCount,
    shares: shares,
    usable: usable,
  );
}

/// A section's outline in edit mode: dashed, or solid when the section is
/// picked, or is the section being dragged, where it would land.
class _SectionOutline extends StatelessWidget {
  const _SectionOutline({
    required this.radius,
    required this.color,
    required this.solid,
  });

  final double radius;
  final Color color;
  final bool solid;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _DashedOutlinePainter(
        radius: radius,
        color: color,
        solid: solid,
      ),
      child: const SizedBox.expand(),
    ),
  );
}

class _DashedOutlinePainter extends CustomPainter {
  const _DashedOutlinePainter({
    required this.radius,
    required this.color,
    required this.solid,
  });

  final double radius;
  final Color color;
  final bool solid;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = solid ? 2.5 : 1.5;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(paint.strokeWidth / 2);
    final path = Path()..addRRect(rrect);
    if (solid) {
      canvas.drawPath(path, paint);
      return;
    }
    const dash = 7.0, space = 5.0;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + space) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutlinePainter old) =>
      old.radius != radius || old.color != color || old.solid != solid;
}

/// The tab on a section's top right corner in edit mode: the handle that
/// drags the section to another section's place, and the button that opens
/// its settings.
class _SectionTab extends StatelessWidget {
  const _SectionTab({
    required this.picked,
    required this.section,
    required this.onEdit,
    required this.feedback,
    required this.feedbackOffset,
    required this.onPointerDown,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final bool picked;
  final int section;
  final VoidCallback onEdit;
  final Widget feedback;

  /// Where [feedback] sits from the handle, so the ghost covers the
  /// section's outline as the drag starts.
  final Offset feedbackOffset;
  final ValueChanged<Offset> onPointerDown;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final fg = picked ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Material(
      color: picked ? scheme.primary : scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: SizedBox(
        width: _tabWidth,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Draggable<int>(
              data: section,
              feedback: Transform.translate(
                offset: feedbackOffset,
                child: feedback,
              ),
              onDragStarted: onDragStart,
              onDragUpdate: (d) => onDragUpdate(d.globalPosition),
              onDragEnd: (_) => onDragEnd(),
              child: Listener(
                onPointerDown: (e) => onPointerDown(e.position),
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Tooltip(
                    message: l.pluginDragToReorder,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(Icons.drag_indicator, color: fg, size: 22),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: l.nativeDashboardsSectionSettings,
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              color: fg,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
          ],
        ),
      ),
    );
  }
}

/// What follows the finger while a section is dragged: its outline, tinted.
class _SectionGhost extends StatelessWidget {
  const _SectionGhost({
    required this.size,
    required this.radius,
    required this.color,
  });

  final Size size;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: color, width: 2.5),
      ),
    ),
  );
}

/// The outline of a view's header or footer in edit mode: dashed, with its
/// name on the top edge.
class _BandOutline extends StatelessWidget {
  const _BandOutline({
    required this.label,
    required this.radius,
    required this.color,
  });

  final String label;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DashedOutlinePainter(
                radius: radius,
                color: color,
                solid: false,
              ),
            ),
          ),
          Positioned(
            left: radius,
            top: -10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The slot at the bottom of each column in edit mode: a dashed outline
/// with Add section in it.
class _AddSectionSlot extends StatelessWidget {
  const _AddSectionSlot({
    required this.scope,
    required this.radius,
    required this.onTap,
  });

  final CardScope scope;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: CustomPaint(
          painter: _DashedOutlinePainter(
            radius: radius,
            color: t.muted.withValues(alpha: .45),
            solid: false,
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, color: t.muted),
                const SizedBox(width: 8),
                Text(
                  l10n(context).nativeDashboardsAddSection,
                  style: TextStyle(color: t.muted, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The gap between two of a view's columns in edit mode: a grip at its
/// top, dragged sideways to move the gap, showing the two columns' shares
/// while it moves.
class _ColumnGap extends StatelessWidget {
  const _ColumnGap({
    required this.active,
    required this.shares,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });

  final bool active;
  final (double, double) shares;
  final VoidCallback onStart;
  final ValueChanged<double> onMove;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => onStart(),
        onHorizontalDragUpdate: (d) => onMove(d.delta.dx),
        onHorizontalDragEnd: (_) => onEnd(),
        onHorizontalDragCancel: onEnd,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            if (active)
              Positioned.fill(
                child: Center(
                  child: Container(width: 2, color: scheme.primary),
                ),
              ),
            Positioned(
              top: 8,
              child: Container(
                width: 8,
                height: 36,
                decoration: BoxDecoration(
                  color: active ? scheme.primary : scheme.outline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            if (active)
              Positioned(
                top: 50,
                child: OverflowBox(
                  maxWidth: 160,
                  child: Material(
                    color: scheme.inverseSurface,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        '${(shares.$1 * 100).round()}%  |  ${(shares.$2 * 100).round()}%',
                        style: TextStyle(
                          color: scheme.onInverseSurface,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The width of a picked card's toolbar: five compact buttons on a pill.
const _toolbarWidth = 5 * 40.0 + 8;

/// A row of small icon buttons on a raised pill, over a picked card.
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.tools});

  final List<(IconData, String, VoidCallback)> tools;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    borderRadius: BorderRadius.circular(100),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (icon, label, onTap) in tools)
            IconButton(
              tooltip: label,
              // A fixed size, so the toolbar's width is known to keep it
              // on screen.
              constraints: const BoxConstraints.tightFor(width: 40, height: 40),
              padding: EdgeInsets.zero,
              iconSize: 20,
              onPressed: onTap,
              icon: Icon(icon),
            ),
        ],
      ),
    ),
  );
}

/// A card in edit mode: drawn as on the dashboard but not run by a tap,
/// which picks it instead. The picked one wears an outline.
class _EditableCard extends StatelessWidget {
  const _EditableCard({
    super.key,
    required this.card,
    required this.at,
    required this.selected,
    required this.scope,
    required this.onTap,
    this.hidden = false,
  });

  final DashboardCard card;
  final CardAt at;
  final bool selected;

  /// Hidden now by visibility conditions: dimmed, with a chip saying so.
  final bool hidden;
  final CardScope scope;
  final ValueChanged<CardAt> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(at),
            child: IgnorePointer(
              child: Opacity(
                opacity: hidden ? .35 : 1,
                child: DashboardCardView(card: card, scope: scope),
              ),
            ),
          ),
        ),
        if (hidden)
          Positioned(
            top: 6,
            left: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.inverseSurface.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 13,
                      color: scheme.onInverseSurface,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n(context).nativeDashboardsHiddenNow,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onInverseSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (selected)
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
      ],
    );
  }
}

/// The slot that closes a section in edit mode: an outline with Add card
/// in it.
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

/// The settings of the card at [at], in groups that open one at a time: what
/// it shows (General), how it looks (Appearance), what is its own (the
/// entities, a graph, a forecast, a camera), its Features, its Actions and
/// its Size. Only the open group is built. Each change goes to the working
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
  /// The open group.
  String _open = 'general';
  late final _name = TextEditingController(text: '${_card['name'] ?? ''}');
  late final _heading = TextEditingController(
    text: '${_card['heading'] ?? ''}',
  );

  DashboardEditor get editor => widget.editor;
  Map<String, Object?> get _card => cardAt(editor.doc, widget.at);
  String get _type => '${_card['type'] ?? 'tile'}';

  @override
  void dispose() {
    _name.dispose();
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
    final type = _type;
    final hasActions = const {
      'tile',
      'button',
      'light',
      'sensor',
      'thermostat',
      'picture-entity',
    }.contains(type);
    // The groups this card has, each with the rows it builds when open.
    final groups = <(String, String, List<Widget> Function())>[
      ('general', l.voiceGeneral, () => _general(context)),
      if (const {
        'tile',
        'button',
        'picture-entity',
        'cover',
        'clock-weather',
      }.contains(type))
        ('appearance', l.esphomeAppearance, () => _appearance(context)),
      if (type == 'cover')
        ('controls', l.nativeDashboardsControls, () => _coverControls()),
      if (type == 'entities')
        ('entities', l.settingScreensaverGlanceEntitiesTitle, () => _rows()),
      if (type == 'mini-graph') ...[
        ('entities', l.settingScreensaverGlanceEntitiesTitle, () => _rows()),
        ('graph', l.nativeDashboardsGraph, () => _graph(context)),
      ],
      if (type == 'clock-weather')
        ('forecast', l.screensaverOverlayForecast, () => _forecast(context)),
      if (_offered(_card).isNotEmpty)
        ('features', l.groundControlFeatures, () => _features(context)),
      if (hasActions) ('actions', l.pluginActions, () => _actions(context)),
      (
        'visibility',
        l.screensaverOverlayVisibility,
        () => [
          VisibilityRows(
            conditions: _card['visibility'],
            manager: widget.scope.manager,
            onChanged: (list, {merge}) => _set(
              withField(_card, 'visibility', list.isEmpty ? null : list),
              merge: merge == null ? null : 'visibility:$merge',
            ),
          ),
        ],
      ),
      ('size', l.nativeDashboardsSize, () => _size(context)),
    ];
    return _PanelShell(
      title: cardTypeName(context, type),
      onClose: widget.onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            for (final (key, title, rows) in groups)
              _Group(
                title: title,
                open: _open == key,
                onToggle: () => setState(() => _open = _open == key ? '' : key),
                rows: rows,
              ),
          ],
        ),
      ),
    );
  }

  /// What the card shows: its entity and name, or a heading's text.
  List<Widget> _general(BuildContext context) {
    final l = l10n(context);
    final type = _type;
    final card = _card;
    final entity = card['entity'] as String?;
    return [
      if (type == 'heading') ...[
        _Row(
          title: l.nativeDashboardsHeading,
          child: TextField(
            controller: _heading,
            onChanged: (v) =>
                _set(withField(card, 'heading', v), merge: 'heading'),
          ),
        ),
        // Home Assistant's heading_style: a title, or a smaller subtitle
        // in the secondary text color.
        _Row(
          title: l.nativeDashboardsHeadingStyle,
          child: _Choice<String>(
            value: card['heading_style'] == 'subtitle' ? 'subtitle' : 'title',
            options: [
              ('title', l.nativeDashboardsHeadingStyleTitle),
              ('subtitle', l.nativeDashboardsHeadingStyleSubtitle),
            ],
            onChanged: (v) => _set(
              withField(card, 'heading_style', v == 'subtitle' ? v : null),
            ),
          ),
        ),
        _Row(
          title: l.nativeDashboardsAlignment,
          child: _Choice<String>(
            value: switch (card['alignment']) {
              'center' => 'center',
              'end' => 'end',
              _ => 'start',
            },
            options: [
              ('start', l.nativeDashboardsAlignLeft),
              ('center', l.nativeDashboardsAlignCenter),
              ('end', l.nativeDashboardsAlignRight),
            ],
            onChanged: (v) =>
                _set(withField(card, 'alignment', v == 'start' ? null : v)),
          ),
        ),
      ],
      if (!const {'heading', 'entities', 'mini-graph'}.contains(type))
        _Row(
          title: l.settingScreensaverCelestialEntityTitle,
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
      if (!const {'heading', 'entities', 'clock-weather'}.contains(type))
        _Row(
          title: l.calendarEditName,
          child: TextField(
            controller: _name,
            decoration: InputDecoration(hintText: l.nativeDashboardsFromEntity),
            onChanged: (v) =>
                _set(withField(card, 'name', v.trim()), merge: 'name'),
          ),
        ),
    ];
  }

  /// How the card looks: its icon and color, its layout, what shows.
  List<Widget> _appearance(BuildContext context) {
    final l = l10n(context);
    final type = _type;
    final card = _card;
    if (type == 'clock-weather') {
      // The clock's format as clock-weather-card's time_format, the
      // device's until set, and the weather now under it.
      final h24 = switch ('${card['time_format'] ?? ''}') {
        '24' => true,
        '12' => false,
        _ => MediaQuery.alwaysUse24HourFormatOf(context),
      };
      return [
        _SwitchRow(
          title: l.settingScreensaverClock24hTitle,
          value: h24,
          onChanged: (v) =>
              _set(withField(card, 'time_format', v ? '24' : '12')),
        ),
        if (!h24)
          _SwitchRow(
            title: l.settingScreensaverClockAmPmTitle,
            value: card['hide_am_pm'] != true,
            onChanged: (v) =>
                _set(withField(card, 'hide_am_pm', v ? null : true)),
          ),
        _SwitchRow(
          title: l.nativeDashboardsShowCurrentWeather,
          value: card['show_current'] == true,
          onChanged: (v) =>
              _set(withField(card, 'show_current', v ? true : null)),
        ),
      ];
    }
    if (type == 'picture-entity') {
      return [
        _SwitchRow(
          title: l.nativeDashboardsLiveVideo,
          value: card['camera_view'] == 'live',
          onChanged: (v) =>
              _set(withField(card, 'camera_view', v ? 'live' : null)),
        ),
        _Row(
          title: l.nativeDashboardsFit,
          child: _Choice<String>(
            value: switch (card['fit_mode']) {
              'contain' => 'contain',
              'fill' => 'fill',
              _ => 'cover',
            },
            options: [
              ('cover', l.nativeDashboardsFitCover),
              ('contain', l.nativeDashboardsFitContain),
              ('fill', l.nativeDashboardsFitFill),
            ],
            onChanged: (v) =>
                _set(withField(card, 'fit_mode', v == 'cover' ? null : v)),
          ),
        ),
        _SwitchRow(
          title: l.nativeDashboardsShowName,
          value: card['show_name'] != false,
          onChanged: (v) =>
              _set(withField(card, 'show_name', v ? null : false)),
        ),
        _SwitchRow(
          title: l.nativeDashboardsShowState,
          value: card['show_state'] != false,
          onChanged: (v) =>
              _set(withField(card, 'show_state', v ? null : false)),
        ),
      ];
    }
    return [
      IconField(
        value: card['icon'] as String?,
        placeholder: l.nativeDashboardsFromEntity,
        onChanged: (v) => _set(withField(card, 'icon', v)),
      ),
      IconColorField(
        value: card['color'] as String?,
        onChanged: (v) => _set(withField(card, 'color', v)),
      ),
      _Row(
        title: l.nativeDashboardsLayout,
        child: _Choice<bool>(
          value: switch (type) {
            'tile' => card['vertical'] == true,
            // A Mushroom cover card is horizontal unless it says vertical.
            'cover' => card['layout'] == 'vertical',
            _ => card['layout'] != 'horizontal',
          },
          options: [
            (true, l.nativeDashboardsVertical),
            (false, l.nativeDashboardsHorizontal),
          ],
          onChanged: (vertical) => _set(switch (type) {
            'tile' => withField(card, 'vertical', vertical ? true : null),
            'cover' => withField(card, 'layout', vertical ? 'vertical' : null),
            _ => withField(card, 'layout', vertical ? null : 'horizontal'),
          }),
        ),
      ),
      if (type == 'tile')
        // What shows under the name, as the tile's hide_state and
        // state_content.
        _Row(
          title: l.nativeDashboardsSecondaryInfo,
          child: KsDropdown<String>(
            expand: true,
            value: card['hide_state'] == true
                ? 'none'
                : card['state_content'] == 'last_changed'
                ? 'last_changed'
                : 'state',
            items: [
              DropdownMenuItem(
                value: 'state',
                child: Text(l.nativeDashboardsInfoState),
              ),
              DropdownMenuItem(
                value: 'last_changed',
                child: Text(l.nativeDashboardsInfoLastChanged),
              ),
              DropdownMenuItem(value: 'none', child: Text(l.fleetNone)),
            ],
            onChanged: (v) => _set(
              withField(
                withField(card, 'hide_state', v == 'none' ? true : null),
                'state_content',
                v == 'last_changed' ? 'last_changed' : null,
              ),
            ),
          ),
        ),
      if (type == 'cover')
        // mushroom-cover-card's secondary_info.
        _Row(
          title: l.nativeDashboardsSecondaryInfo,
          child: KsDropdown<String>(
            expand: true,
            value: switch (card['secondary_info']) {
              'none' => 'none',
              'last-changed' => 'last-changed',
              _ => 'state',
            },
            items: [
              DropdownMenuItem(
                value: 'state',
                child: Text(l.nativeDashboardsInfoState),
              ),
              DropdownMenuItem(
                value: 'last-changed',
                child: Text(l.nativeDashboardsInfoLastChanged),
              ),
              DropdownMenuItem(value: 'none', child: Text(l.fleetNone)),
            ],
            onChanged: (v) => _set(
              withField(card, 'secondary_info', v == 'state' ? null : v),
            ),
          ),
        ),
      if (type == 'button')
        _SwitchRow(
          title: l.nativeDashboardsShowState,
          value: card['show_state'] == true,
          onChanged: (v) =>
              _set(withField(card, 'show_state', v ? true : null)),
        ),
    ];
  }

  /// An Entities card's rows or a Mini graph's lines, each with a remove
  /// button, a graph's with its color, and Add entity.
  List<Widget> _rows() {
    final l = l10n(context);
    final card = _card;
    final graph = _type == 'mini-graph';
    return [
      for (final (i, row) in (card['entities'] as List? ?? const []).indexed)
        _Row(
          title: row is Map ? '${row['entity']}' : '$row',
          leading: graph
              ? _RowColor(
                  value: row is Map ? row['color'] as String? : null,
                  onChanged: (color) {
                    final rows = [...(card['entities'] as List)];
                    final own = rows[i] is Map
                        ? (rows[i] as Map).cast<String, Object?>()
                        : <String, Object?>{'entity': rows[i]};
                    rows[i] = withField(own, 'color', color);
                    _set({...card, 'entities': rows});
                  },
                )
              : null,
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
    ];
  }

  /// A Cover card's controls, as mushroom-cover-card's show switches.
  List<Widget> _coverControls() {
    final l = l10n(context);
    final card = _card;
    Widget control(String key, String title) => _SwitchRow(
      title: title,
      value: card[key] == true,
      onChanged: (v) => _set(withField(card, key, v ? true : null)),
    );
    return [
      control('show_buttons_control', l.nativeDashboardsCoverButtons),
      control('show_position_control', l.nativeDashboardsCoverPosition),
      control('show_tilt_position_control', l.nativeDashboardsCoverTilt),
    ];
  }

  /// A Mini graph's span, size, lines and what it shows.
  List<Widget> _graph(BuildContext context) {
    final l = l10n(context);
    final card = _card;
    int number(String key, int fallback) =>
        card[key] is int ? card[key] as int : fallback;
    final show = (card['show'] as Map?)?.cast<String, Object?>() ?? const {};
    return [
      _StepRow(
        title: l.nativeDashboardsHoursToShow,
        value: number('hours_to_show', 24),
        min: 1,
        max: 168,
        // mini-graph-card's defaults are left out.
        onChanged: (v) =>
            _set(withField(card, 'hours_to_show', v == 24 ? null : v)),
      ),
      _StepRow(
        title: l.nativeDashboardsGraphHeight,
        value: number('height', 150),
        min: 30,
        max: 300,
        step: 10,
        onChanged: (v) => _set(withField(card, 'height', v == 150 ? null : v)),
      ),
      _StepRow(
        title: l.nativeDashboardsLineWidth,
        value: number('line_width', 5),
        min: 1,
        max: 10,
        onChanged: (v) =>
            _set(withField(card, 'line_width', v == 5 ? null : v)),
      ),
      _StepRow(
        title: l.nativeDashboardsDecimals,
        value: number('decimals', -1),
        shown: card['decimals'] is int ? null : l.nativeDashboardsAuto,
        min: -1,
        max: 3,
        onChanged: (v) => _set(withField(card, 'decimals', v < 0 ? null : v)),
      ),
      _Row(
        title: l.nativeDashboardsAlignment,
        child: _Choice<String>(
          value: switch (card['align_state']) {
            'center' => 'center',
            'right' => 'right',
            _ => 'left',
          },
          options: [
            ('left', l.nativeDashboardsAlignLeft),
            ('center', l.nativeDashboardsAlignCenter),
            ('right', l.nativeDashboardsAlignRight),
          ],
          onChanged: (v) =>
              _set(withField(card, 'align_state', v == 'left' ? null : v)),
        ),
      ),
      // mini-graph-card's `show` switches.
      _Row(
        title: l.nativeDashboardsShow,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (key, label) in [
              ('name', l.calendarEditName),
              ('icon', l.intercomCallButtonIcon),
              ('state', l.nativeDashboardsInfoState),
              ('legend', l.nativeDashboardsLegend),
              ('fill', l.nativeDashboardsFill),
            ])
              FilterChip(
                label: Text(label),
                selected: show[key] != false,
                onSelected: (on) {
                  final next = {...show};
                  if (on) {
                    next.remove(key);
                  } else {
                    next[key] = false;
                  }
                  _set(withField(card, 'show', next.isEmpty ? null : next));
                },
              ),
          ],
        ),
      ),
      _SwitchRow(
        title: l.nativeDashboardsSmoothing,
        value: card['smoothing'] != false,
        onChanged: (v) => _set(withField(card, 'smoothing', v ? null : false)),
      ),
    ];
  }

  /// A Clock and weather card's days ahead and the sensor of its
  /// temperature now.
  List<Widget> _forecast(BuildContext context) {
    final l = l10n(context);
    final card = _card;
    final sensors = entitySpec(
      context,
      widget.scope.manager.commands,
      domains: const ['sensor'],
    );
    return [
      _StepRow(
        title: l.nativeDashboardsForecastDays,
        value: card['forecast_rows'] is int ? card['forecast_rows'] as int : 3,
        min: 1,
        max: 7,
        onChanged: (v) =>
            _set(withField(card, 'forecast_rows', v == 3 ? null : v)),
      ),
      _Row(
        title: l.nativeDashboardsTemperatureSensor,
        child: PickFieldBox(
          spec: sensors,
          value: card['temperature_sensor'] as String? ?? '',
          placeholder: l.entityPickerChoose,
          onTap: () async {
            final picked = await showItemPicker(
              context,
              title: l.nativeDashboardsTemperatureSensor,
              spec: sensors,
              selected: card['temperature_sensor'] as String?,
              allowClear: true,
            );
            if (picked == null || !mounted) return;
            _set(withField(_card, 'temperature_sensor', picked.id));
          },
        ),
      ),
    ];
  }

  /// The features a card's entity offers.
  List<String> _offered(Map<String, Object?> card) => switch (card['type']) {
    'tile' => tileFeaturesFor(card['entity'] as String?),
    'thermostat' => const ['climate-hvac-modes'],
    _ => const <String>[],
  };

  List<Widget> _features(BuildContext context) {
    final l = l10n(context);
    final card = _card;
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
      for (final f in _offered(card))
        _SwitchRow(
          title: name(f),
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
      return _Row(
        title: label,
        child: KsDropdown<String>(
          expand: true,
          value: custom ? 'custom' : current,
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
      action('hold_action', l.gestureHoldPress),
    ];
  }

  /// The card's width and rows on its section's grid.
  List<Widget> _size(BuildContext context) {
    final l = l10n(context);
    final card = _card;
    final grid = DashboardCard.fromJson(card, '').grid;
    return [
      _StepRow(
        title: l.nativeDashboardsWidth,
        value: grid.columns,
        shown: '${grid.columns} / 12',
        min: 1,
        max: 12,
        onChanged: (v) => _set(withGrid(card, v, grid.rows)),
      ),
      _StepRow(
        title: l.nativeDashboardsRows,
        value: grid.rows,
        min: 1,
        max: 12,
        onChanged: (v) => _set(withGrid(card, grid.columns, v)),
      ),
    ];
  }
}

/// A settings panel beside the dashboard: its title and close button over
/// a scrolling body.
class _PanelShell extends StatelessWidget {
  const _PanelShell({
    required this.title,
    required this.onClose,
    required this.child,
  });

  final String title;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      elevation: 4,
      child: SafeArea(
        left: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: l.commonClose,
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// A group of settings on one card: a header that opens and closes it, and
/// its rows, built only while open.
class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.open,
    required this.onToggle,
    required this.rows,
  });

  final String title;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> Function() rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.expand_more,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows(),
              ),
            ),
        ],
      ),
    );
  }
}

/// One setting: its title in the app's row style, and its control. A wide
/// control ([child], a field, a picker, a choice) sits under the title, a
/// small one ([trailing], a switch, a stepper) beside it.
class _Row extends StatelessWidget {
  const _Row({required this.title, this.child, this.trailing, this.leading});

  final String title;
  final Widget? child;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // One title style for every setting: the app's row title at the
    // panel's size.
    final style =
        (theme.listTileTheme.titleTextStyle ?? theme.textTheme.bodyLarge)
            ?.copyWith(fontSize: 15);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Text(
                    title,
                    style: style,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          if (child != null) ...[const SizedBox(height: 4), child!],
        ],
      ),
    );
  }
}

/// A setting that is on or off.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _Row(
    title: title,
    trailing: Switch(value: value, onChanged: onChanged),
  );
}

/// A number with a step down and a step up beside its title.
class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.shown,
    this.step = 1,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// The value as shown, when not the number itself.
  final String? shown;

  /// How far a press moves the value.
  final int step;

  @override
  Widget build(BuildContext context) => _Row(
    title: title,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: value > min
              ? () => onChanged(math.max(min, value - step))
              : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 52,
          child: Text(
            shown ?? '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          onPressed: value < max
              ? () => onChanged(math.min(max, value + step))
              : null,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

/// A choice among a few, as one segmented row across the panel.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    showSelectedIcon: false,
    segments: [
      for (final (v, label) in options)
        ButtonSegment(
          value: v,
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    selected: {value},
    onSelectionChanged: (v) => onChanged(v.first),
  );
}

/// The settings of the section at [section] of [view]: how many of the
/// view's columns it spans, and Duplicate and Remove. Each change goes to
/// the working copy at once.
class SectionSettingsPanel extends StatefulWidget {
  const SectionSettingsPanel({
    super.key,
    required this.editor,
    required this.view,
    required this.section,
    required this.onClose,
    required this.manager,
  });

  final DashboardEditor editor;
  final int view;
  final int section;
  final VoidCallback onClose;
  final NativeDashboardManager manager;

  @override
  State<SectionSettingsPanel> createState() => _SectionSettingsPanelState();
}

class _SectionSettingsPanelState extends State<SectionSettingsPanel> {
  /// The open group.
  String _open = 'size';

  DashboardEditor get editor => widget.editor;
  int get view => widget.view;
  int get section => widget.section;
  VoidCallback get onClose => widget.onClose;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return _PanelShell(
      title: l.nativeDashboardsSectionSettings,
      onClose: onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final views = editor.dashboard.views;
          if (view >= views.length || section >= views[view].sections.length) {
            return const SizedBox.shrink();
          }
          final max = views[view].maxColumns;
          final span = views[view].sections[section].columnSpan.clamp(1, max);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _Group(
                title: l.nativeDashboardsSize,
                open: _open == 'size',
                onToggle: () =>
                    setState(() => _open = _open == 'size' ? '' : 'size'),
                rows: () => [
                  _StepRow(
                    title: l.nativeDashboardsWidth,
                    value: span,
                    shown: '$span / $max',
                    min: 1,
                    max: max,
                    onChanged: (v) => editor.apply(
                      withSectionSpan(editor.doc, view, section, v),
                      section: section,
                    ),
                  ),
                  Text(
                    l.nativeDashboardsSectionWidthHint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              _Group(
                title: l.screensaverOverlayVisibility,
                open: _open == 'visibility',
                onToggle: () => setState(
                  () => _open = _open == 'visibility' ? '' : 'visibility',
                ),
                rows: () => [
                  VisibilityRows(
                    conditions: views[view].sections[section].raw['visibility'],
                    manager: widget.manager,
                    onChanged: (list, {merge}) => editor.apply(
                      withSectionField(
                        editor.doc,
                        view,
                        section,
                        'visibility',
                        list.isEmpty ? null : list,
                      ),
                      section: section,
                      merge: merge == null
                          ? null
                          : 'section$view/$section:visibility:$merge',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      final copy = duplicateSection(editor.doc, view, section);
                      editor.apply(copy.doc, section: copy.section);
                    },
                    icon: const Icon(Icons.content_copy_outlined),
                    label: Text(l.fleetDuplicate),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                    ),
                    onPressed: () async {
                      final sure = await showConfirmDialog(
                        context,
                        title: l.nativeDashboardsRemoveSectionTitle,
                        message: l.nativeDashboardsRemoveSectionMessage,
                        confirmLabel: l.commonRemove,
                        destructive: true,
                      );
                      if (!sure) return;
                      onClose();
                      editor.apply(removeSection(editor.doc, view, section));
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l.commonRemove),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The settings of the view at [view]: its name, icon and how many
/// sections it lays side by side at most, and its column widths. Move
/// left and Move right, which change its place among the view tabs, and
/// Remove at the end when there are other views. Each change goes to the working copy at once.
class ViewSettingsPanel extends StatefulWidget {
  const ViewSettingsPanel({
    super.key,
    required this.editor,
    required this.view,
    required this.onClose,
    required this.onMove,
    required this.onRemove,
    required this.manager,
  });

  final DashboardEditor editor;
  final int view;
  final VoidCallback onClose;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;
  final NativeDashboardManager manager;

  @override
  State<ViewSettingsPanel> createState() => _ViewSettingsPanelState();
}

class _ViewSettingsPanelState extends State<ViewSettingsPanel> {
  DashboardEditor get editor => widget.editor;
  Map<String, Object?> get _raw =>
      ((editor.doc['views'] as List)[widget.view] as Map)
          .cast<String, Object?>();
  late final _title = TextEditingController(text: '${_raw['title'] ?? ''}');

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _set(String key, Object? value, {String? merge}) => editor.apply(
    withViewField(editor.doc, widget.view, key, value),
    merge: merge == null ? null : 'view${widget.view}:$merge',
  );

  /// The room the view keeps from each edge of the screen, the usual room
  /// shown until the person sets it.
  List<Widget> _marginRows(BuildContext context, DashboardView view) {
    final l = l10n(context);
    final m = DashboardMetrics.of(screenClassOf(MediaQuery.sizeOf(context)));
    Widget side(String key, String title) {
      final value = m.edge(view, key).round();
      return _StepRow(
        title: title,
        value: value,
        min: 0,
        max: 200,
        step: 4,
        shown: '$value px',
        onChanged: (v) {
          final margins = {
            if (view.raw['margins'] case final Map old)
              ...old.cast<String, Object?>(),
            key: v,
          };
          _set('margins', margins, merge: 'margins');
        },
      );
    }

    return [
      side('top', l.nativeDashboardsMarginTop),
      side('left', l.nativeDashboardsMarginLeft),
      side('bottom', l.nativeDashboardsMarginBottom),
      side('right', l.nativeDashboardsMarginRight),
    ];
  }

  /// The open group.
  String _open = 'general';

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return _PanelShell(
      title: l.nativeDashboardsViewSettings,
      onClose: widget.onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final views = editor.dashboard.views;
          if (widget.view >= views.length) return const SizedBox.shrink();
          final view = views[widget.view];
          Widget group(
            String key,
            String title,
            List<Widget> Function() rows,
          ) => _Group(
            title: title,
            open: _open == key,
            onToggle: () => setState(() => _open = _open == key ? '' : key),
            rows: rows,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              group(
                'general',
                l.voiceGeneral,
                () => [
                  _Row(
                    title: l.calendarEditName,
                    child: TextField(
                      controller: _title,
                      onChanged: (v) => _set('title', v.trim(), merge: 'title'),
                    ),
                  ),
                  IconField(
                    value: view.icon,
                    onChanged: (v) => _set('icon', v),
                  ),
                ],
              ),
              group(
                'layout',
                l.nativeDashboardsLayout,
                () => [
                  _StepRow(
                    title: l.nativeDashboardsMaxSections,
                    value: view.maxColumns,
                    min: 1,
                    max: 4,
                    // Four is Home Assistant's default, left out.
                    onChanged: (n) => _set('max_columns', n == 4 ? null : n),
                  ),
                  if (view.maxColumns > 1)
                    ..._columnWidthRows(
                      context,
                      shares: view.columnWidths,
                      onChanged: (widths) => editor.apply(
                        widths == null
                            ? withViewField(
                                editor.doc,
                                widget.view,
                                'column_widths',
                                null,
                              )
                            : withColumnWidths(editor.doc, widget.view, widths),
                      ),
                    ),
                ],
              ),
              group(
                'margins',
                l.nativeDashboardsMargins,
                () => _marginRows(context, view),
              ),
              group(
                'visibility',
                l.screensaverOverlayVisibility,
                () => [
                  VisibilityRows(
                    conditions: view.raw['visibility'],
                    manager: widget.manager,
                    onChanged: (list, {merge}) => _set(
                      'visibility',
                      list.isEmpty ? null : list,
                      merge: merge == null ? null : 'visibility:$merge',
                    ),
                  ),
                ],
              ),
              // Moving and removing a view only mean something beside
              // other views.
              if (views.length > 1) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.view > 0
                          ? () => widget.onMove(-1)
                          : null,
                      icon: const Icon(Icons.arrow_back),
                      label: Text(l.nativeDashboardsMoveLeft),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.view < views.length - 1
                          ? () => widget.onMove(1)
                          : null,
                      icon: const Icon(Icons.arrow_forward),
                      label: Text(l.nativeDashboardsMoveRight),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      onPressed: widget.onRemove,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(l.commonRemove),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// An icon setting: the icon picked from Material Design Icons, or
/// [placeholder] when there is none, opening the app's icon picker. Clear
/// in the picker gives null.
class IconField extends StatelessWidget {
  const IconField({
    super.key,
    required this.value,
    required this.onChanged,
    this.placeholder,
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final String? placeholder;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return _Row(
      title: l.intercomCallButtonIcon,
      child: PickFieldBox(
        spec: pluginIconSpec(context),
        value: value ?? '',
        placeholder: placeholder ?? l.pluginChooseIcon,
        onTap: () async {
          final picked = await pickPluginIcon(
            context,
            title: l.intercomCallButtonIcon,
            value: value ?? '',
          );
          if (picked == null) return;
          onChanged(picked.isEmpty ? null : picked);
        },
      ),
    );
  }
}

/// An icon's color, as Home Assistant's tile `color` and Mushroom's
/// `icon_color`: one swatch that opens the app's color picker, and a clear
/// button back to Default, the state's own color. A picked color is written
/// as `#rrggbb`. A named color a card already has shows as it draws.
class IconColorField extends StatelessWidget {
  const IconColorField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final set = value != null && value!.isNotEmpty && value != 'state';
    final shown = !set
        ? null
        : value!.startsWith('#') && value!.length == 7
        ? Color(
            0xFF000000 | (int.tryParse(value!.substring(1), radix: 16) ?? 0),
          )
        : namedCardColors[value];
    String rgb(Color c) =>
        '${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()}';
    Future<void> pick() async {
      final picked = await pickColor(
        context,
        initial: rgb(shown ?? const Color(0xFF9E9E9E)),
        title: l.nativeDashboardsIconColor,
      );
      if (picked == null) return;
      final parts = picked.split(',').map(int.parse);
      onChanged(
        '#${parts.map((p) => p.toRadixString(16).padLeft(2, '0')).join()}',
      );
    }

    Widget circle({
      required bool picked,
      required String tooltip,
      required VoidCallback onTap,
      Color? fill,
      CustomPainter? painter,
      Widget? child,
    }) => Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: picked,
        label: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Container(
            width: 38,
            height: 38,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: picked ? scheme.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: CustomPaint(
              foregroundPainter: painter,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fill,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );

    return _Row(
      title: l.nativeDashboardsIconColor,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // No color of its own: the state's color.
          circle(
            picked: !set,
            tooltip: l.fleetDefault,
            onTap: () => onChanged(null),
            painter: const _SlashPainter(Color(0xFFE53935)),
          ),
          const SizedBox(width: 8),
          circle(
            picked: set,
            tooltip: l.nativeDashboardsIconColor,
            onTap: () => unawaited(pick()),
            fill: shown ?? scheme.surfaceContainerHighest,
            child: shown == null
                ? Icon(
                    Icons.palette_outlined,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// A red line across a circle, from its top right to its bottom left: no
/// color.
class _SlashPainter extends CustomPainter {
  const _SlashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    final d = r * .7071;
    canvas.drawLine(
      c + Offset(d, -d),
      c + Offset(-d, d),
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SlashPainter old) => old.color != color;
}

/// Each column's width in percent, with a step down and up that moves the
/// column's gap with its right neighbor (the last column's with its left),
/// and Equal widths, which gives null to clear them.
List<Widget> _columnWidthRows(
  BuildContext context, {
  required List<double> shares,
  required ValueChanged<List<int>?> onChanged,
}) {
  final l = l10n(context);
  // The least a column takes, in percent.
  const least = 10;
  // Whole percents adding up to 100.
  final pct = [for (final s in shares) (s * 100).round()];
  pct[pct.length - 1] += 100 - pct.fold(0, (a, b) => a + b);
  void step(int i, int to) {
    final j = i < pct.length - 1 ? i + 1 : i - 1;
    final next = [...pct];
    next[j] -= to - pct[i];
    next[i] = to;
    if (next[j] < least || next[i] < least) return;
    onChanged(next);
  }

  final equal = shares.every((s) => (s - 1 / shares.length).abs() < .005);
  return [
    for (var i = 0; i < pct.length; i++)
      _StepRow(
        title: l.nativeDashboardsColumnNumber('${i + 1}'),
        value: pct[i],
        shown: '${pct[i]}%',
        min: least,
        max: 100 - least * (pct.length - 1),
        onChanged: (v) => step(i, v),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 40),
        ),
        onPressed: equal ? null : () => onChanged(null),
        child: Text(l.nativeDashboardsEqualWidths),
      ),
    ),
  ];
}

/// A Mini graph entity's line color: a swatch that opens the color picker,
/// a long press back to the graph's own.
class _RowColor extends StatelessWidget {
  const _RowColor({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final shown = value != null && value!.startsWith('#') && value!.length == 7
        ? Color(
            0xFF000000 | (int.tryParse(value!.substring(1), radix: 16) ?? 0),
          )
        : namedCardColors[value];
    return Tooltip(
      message: l.calendarEditColor,
      child: InkResponse(
        radius: 20,
        onLongPress: () => onChanged(null),
        onTap: () async {
          final c = shown ?? const Color(0xFF3498DB);
          final picked = await pickColor(
            context,
            initial:
                '${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()}',
            title: l.calendarEditColor,
          );
          if (picked == null) return;
          onChanged(
            '#${picked.split(',').map((p) => int.parse(p).toRadixString(16).padLeft(2, '0')).join()}',
          );
        },
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: shown ?? scheme.surfaceContainerHighest,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: shown == null
              ? Icon(
                  Icons.palette_outlined,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                )
              : null,
        ),
      ),
    );
  }
}

/// The visibility conditions of a card, section or view, as Home
/// Assistant's `visibility` list: it shows when every one is met. Each
/// condition is a box with its settings, and Add condition offers the
/// types. [depth] counts the All of and Any of groups it sits in.
class VisibilityRows extends StatelessWidget {
  const VisibilityRows({
    super.key,
    required this.conditions,
    required this.onChanged,
    required this.manager,
    this.depth = 0,
  });

  final Object? conditions;

  /// The new list, empty when the last condition went.
  final void Function(List<Map<String, Object?>> list, {String? merge})
  onChanged;
  final NativeDashboardManager manager;
  final int depth;

  List<Map<String, Object?>> get _list => [
    if (conditions case final List list)
      for (final c in list)
        if (c is Map) c.cast<String, Object?>(),
  ];

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final list = _list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (depth == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l.nativeDashboardsVisibilityHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final (i, c) in list.indexed)
          _ConditionBox(
            // A new box when the type changes, so its fields start anew.
            key: ValueKey((i, c['condition'])),
            condition: c,
            manager: manager,
            depth: depth,
            onChanged: (next, {merge}) => onChanged(
              [...list]..[i] = next,
              merge: merge == null ? null : '$i:$merge',
            ),
            onRemove: () => onChanged([...list]..removeAt(i)),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PopupMenuButton<String>(
            tooltip: l.nativeDashboardsAddCondition,
            onSelected: (type) =>
                onChanged([...list, newVisibilityCondition(type, manager)]),
            itemBuilder: (context) => [
              for (final type in visibilityConditionTypes)
                // Groups nest two deep at most.
                if (depth < 2 || (type != 'and' && type != 'or'))
                  PopupMenuItem(
                    value: type,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(conditionTypeName(context, type)),
                        // Face Recognition comes from Ground Control.
                        if (type == 'person_at_kiosk') ...[
                          const SizedBox(width: 8),
                          const IgnorePointer(
                            child: GroundControlTag(feature: 'vision'),
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    l.nativeDashboardsAddCondition,
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A new condition of [type], as Home Assistant writes it, with the
/// kiosk's own types set to something that works at once.
Map<String, Object?> newVisibilityCondition(
  String type,
  NativeDashboardManager manager,
) => switch (type) {
  'screen' => {'condition': 'screen', 'media_query': ''},
  'this_kiosk' => {
    'condition': 'this_kiosk',
    'kiosks': [if (manager.kioskId.isNotEmpty) manager.kioskId],
  },
  'kiosk_state' => {
    'condition': 'kiosk_state',
    'state': ['timer_running'],
  },
  'and' || 'or' => {'condition': type, 'conditions': <Object?>[]},
  _ => {'condition': type},
};

/// A condition type's name in the editor.
String conditionTypeName(BuildContext context, String type) {
  final l = l10n(context);
  return switch (type) {
    'state' => l.nativeDashboardsConditionState,
    'numeric_state' => l.nativeDashboardsConditionNumericState,
    'screen' => l.nativeDashboardsConditionScreen,
    'time' => l.alarmsTime,
    'person_at_kiosk' => l.nativeDashboardsConditionPerson,
    'this_kiosk' => l.nativeDashboardsConditionKiosk,
    'kiosk_state' => l.nativeDashboardsConditionKioskState,
    'and' => l.nativeDashboardsConditionAnd,
    'or' => l.nativeDashboardsConditionOr,
    _ => type,
  };
}

/// One condition: its type and a remove button over its settings.
class _ConditionBox extends StatefulWidget {
  const _ConditionBox({
    super.key,
    required this.condition,
    required this.manager,
    required this.depth,
    required this.onChanged,
    required this.onRemove,
  });

  final Map<String, Object?> condition;
  final NativeDashboardManager manager;
  final int depth;
  final void Function(Map<String, Object?> next, {String? merge}) onChanged;
  final VoidCallback onRemove;

  @override
  State<_ConditionBox> createState() => _ConditionBoxState();
}

class _ConditionBoxState extends State<_ConditionBox> {
  Map<String, Object?> get c => widget.condition;

  late final _state = TextEditingController(
    text: '${c['state'] ?? c['state_not'] ?? ''}',
  );
  late final _above = TextEditingController(text: '${c['above'] ?? ''}');
  late final _below = TextEditingController(text: '${c['below'] ?? ''}');

  @override
  void dispose() {
    _state.dispose();
    _above.dispose();
    _below.dispose();
    super.dispose();
  }

  void _set(String key, Object? value, {String? merge}) =>
      widget.onChanged(withField(c, key, value), merge: merge);

  /// A number, an entity id to compare with, or nothing.
  Object? _bound(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return num.tryParse(t) ?? t;
  }

  Future<void> _pickEntity() async {
    final l = l10n(context);
    final picked = await showItemPicker(
      context,
      title: l.screensaverOverlayEntity,
      spec: entitySpec(context, widget.manager.commands),
      selected: c['entity'] as String?,
    );
    final id = picked?.id;
    if (id != null && mounted) _set('entity', id);
  }

  Future<void> _pickTime(String key) async {
    final now = TimeOfDay.now();
    final parts = '${c[key] ?? ''}'.split(':');
    final initial = parts.length >= 2
        ? TimeOfDay(
            hour: int.tryParse(parts[0]) ?? now.hour,
            minute: int.tryParse(parts[1]) ?? 0,
          )
        : now;
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    String two(int n) => '$n'.padLeft(2, '0');
    _set(key, '${two(picked.hour)}:${two(picked.minute)}:00');
  }

  /// Chips for a list of choices kept under [key], toggled one by one.
  Widget _chips(
    String key,
    List<(String, String)> options, {
    String? none,
    void Function(List<String> picked)? write,
    Iterable<String>? selected,
  }) {
    final picked = [
      ...?selected,
      if (selected == null) ...[
        if (c[key] case final List list)
          for (final x in list) '$x',
        if (c[key] case final String one) one,
      ],
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, label) in options)
              FilterChip(
                label: Text(label),
                selected: picked.contains(value),
                onSelected: (on) {
                  final next = [
                    for (final (v, _) in options)
                      if (v == value ? on : picked.contains(v)) v,
                  ];
                  if (write != null) {
                    write(next);
                  } else {
                    _set(key, next.isEmpty ? null : next);
                  }
                },
              ),
          ],
        ),
        if (none != null && picked.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              none,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _entityRow() {
    final l = l10n(context);
    return _Row(
      title: l.screensaverOverlayEntity,
      child: PickFieldBox(
        spec: entitySpec(context, widget.manager.commands),
        value: c['entity'] as String? ?? '',
        placeholder: l.entityPickerChoose,
        onTap: () => unawaited(_pickEntity()),
      ),
    );
  }

  List<Widget> _rows(BuildContext context) {
    final l = l10n(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    switch (c['condition']) {
      case 'state':
        final not = c.containsKey('state_not');
        final current = widget.manager.entities['${c['entity']}']?.state;
        return [
          _entityRow(),
          _Row(
            title: l.screensaverOverlayState,
            child: _Choice<bool>(
              value: not,
              options: [
                (false, l.nativeDashboardsStateIs),
                (true, l.nativeDashboardsStateIsNot),
              ],
              onChanged: (v) {
                final value = c[not ? 'state_not' : 'state'];
                final next = {...c}
                  ..remove('state')
                  ..remove('state_not');
                next[v ? 'state_not' : 'state'] = value ?? '';
                widget.onChanged(next);
              },
            ),
          ),
          TextField(
            controller: _state,
            decoration: InputDecoration(hintText: current),
            onChanged: (v) =>
                _set(not ? 'state_not' : 'state', v.trim(), merge: 'state'),
          ),
          const SizedBox(height: 6),
        ];
      case 'numeric_state':
        return [
          _entityRow(),
          _Row(
            title: l.nativeDashboardsAbove,
            child: TextField(
              controller: _above,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onChanged: (v) => _set('above', _bound(v), merge: 'above'),
            ),
          ),
          _Row(
            title: l.nativeDashboardsBelow,
            child: TextField(
              controller: _below,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onChanged: (v) => _set('below', _bound(v), merge: 'below'),
            ),
          ),
        ];
      case 'screen':
        final on = screenBreakpointsOf(c['media_query'] as String?);
        return [
          _chips(
            'media_query',
            [
              ('mobile', l.nativeDashboardsScreenMobile),
              ('tablet', l.nativeDashboardsScreenTablet),
              ('desktop', l.nativeDashboardsScreenDesktop),
              ('wide', l.nativeDashboardsScreenWide),
            ],
            selected: on,
            write: (picked) =>
                _set('media_query', mediaQueryOf(picked.toSet())),
          ),
        ];
      case 'time':
        String shown(String key) {
          final parts = '${c[key] ?? ''}'.split(':');
          return parts.length >= 2 ? '${parts[0]}:${parts[1]}' : '--:--';
        }
        Widget clock(String key, String title) => _Row(
          title: title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(
                onPressed: () => unawaited(_pickTime(key)),
                child: Text(shown(key)),
              ),
              if (c[key] != null)
                IconButton(
                  tooltip: l.commonRemove,
                  onPressed: () => _set(key, null),
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
        );
        return [
          clock('after', l.nativeDashboardsAfter),
          clock('before', l.nativeDashboardsBefore),
          _Row(
            title: l.nativeDashboardsDays,
            child: _chips('weekday', [
              for (final (i, key) in weekdayKeys.indexed)
                // 1 January 2024 was a Monday.
                (key, DateFormat.E(locale).format(DateTime(2024, 1, 1 + i))),
            ]),
          ),
        ];
      case 'person_at_kiosk':
        return [
          _chips('people', [
            for (final p in widget.manager.people()) (p.id, p.name),
          ], none: l.screensaverFaceWhoOptionAnyone),
        ];
      case 'this_kiosk':
        return [
          _chips('kiosks', [
            for (final k in widget.manager.kiosks())
              (
                k.id,
                k.id == widget.manager.kioskId && k.name.isEmpty
                    ? l.voiceThisKiosk
                    : k.name,
              ),
          ]),
        ];
      case 'kiosk_state':
        return [
          _chips('state', [
            ('timer_running', l.nativeDashboardsTimerRunning),
            ('alarm_ringing', l.nativeDashboardsAlarmRinging),
            ('ha_unreachable', l.nativeDashboardsHaUnreachable),
          ]),
        ];
      case 'and' || 'or':
        return [
          VisibilityRows(
            conditions: c['conditions'],
            manager: widget.manager,
            depth: widget.depth + 1,
            onChanged: (list, {merge}) =>
                _set('conditions', list, merge: merge),
          ),
        ];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        conditionTypeName(context, '${c['condition']}'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (c['condition'] == 'person_at_kiosk') ...[
                      const SizedBox(width: 8),
                      const GroundControlTag(feature: 'vision'),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: l.commonRemove,
                onPressed: widget.onRemove,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _rows(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview as: what the visibility conditions show for a chosen person,
/// time, screen size, kiosk or kiosk state, instead of the kiosk's own.
/// Each choice applies at once, and As it is keeps the kiosk's own.
Future<void> showPreviewAsDialog(
  BuildContext context,
  NativeDashboardManager manager,
) => showDialog<void>(
  context: context,
  builder: (context) => _PreviewAsDialog(manager: manager),
);

class _PreviewAsDialog extends StatelessWidget {
  const _PreviewAsDialog({required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ValueListenableBuilder<VisibilityPreview?>(
      valueListenable: manager.preview,
      builder: (context, preview, _) {
        final p = preview ?? const VisibilityPreview();
        void set({
          Object? people = _keep,
          Object? time = _keep,
          Object? screen = _keep,
          Object? kiosk = _keep,
          Object? states = _keep,
        }) {
          final next = VisibilityPreview(
            people: people == _keep ? p.people : people as Set<String>?,
            time: time == _keep ? p.time : time as DateTime?,
            screen: screen == _keep ? p.screen : screen as String?,
            kiosk: kiosk == _keep ? p.kiosk : kiosk as String?,
            states: states == _keep ? p.states : states as Set<String>?,
          );
          manager.preview.value = next.isEmpty ? null : next;
        }

        DropdownMenuItem<String> asItIs() =>
            DropdownMenuItem(value: '', child: Text(l.nativeDashboardsAsItIs));
        final now = DateTime.now();
        final time = p.time;
        // The kiosk's own states until a chip is touched.
        final states = p.states ?? manager.visibilityInputs(1280).kioskStates;
        return AlertDialog(
          title: Text(l.nativeDashboardsPreviewAs),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Row(
                    title: l.nativeDashboardsConditionPerson,
                    trailing: const GroundControlTag(feature: 'vision'),
                    child: KsDropdown<String>(
                      value: switch (p.people) {
                        null => '',
                        final Set<String> s when s.isEmpty => '\u0000nobody',
                        final s => s.first,
                      },
                      items: [
                        asItIs(),
                        DropdownMenuItem(
                          value: '\u0000nobody',
                          child: Text(l.nativeDashboardsNobody),
                        ),
                        for (final person in manager.people())
                          DropdownMenuItem(
                            value: person.id,
                            child: Text(person.name),
                          ),
                      ],
                      onChanged: (v) => set(
                        people: switch (v) {
                          null || '' => null,
                          '\u0000nobody' => <String>{},
                          final id => {id},
                        },
                      ),
                    ),
                  ),
                  _Row(
                    title: l.alarmsTime,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(time ?? now),
                            );
                            if (picked == null) return;
                            final day = time ?? now;
                            set(
                              time: DateTime(
                                day.year,
                                day.month,
                                day.day,
                                picked.hour,
                                picked.minute,
                              ),
                            );
                          },
                          child: Text(
                            time == null
                                ? l.nativeDashboardsAsItIs
                                : MaterialLocalizations.of(
                                    context,
                                  ).formatTimeOfDay(
                                    TimeOfDay.fromDateTime(time),
                                  ),
                          ),
                        ),
                        if (time != null)
                          IconButton(
                            tooltip: l.commonClear,
                            onPressed: () => set(time: null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                      ],
                    ),
                  ),
                  _Row(
                    title: l.nativeDashboardsDay,
                    child: KsDropdown<int>(
                      value: time?.weekday ?? 0,
                      items: [
                        DropdownMenuItem(
                          value: 0,
                          child: Text(l.nativeDashboardsAsItIs),
                        ),
                        for (var d = 1; d <= 7; d++)
                          DropdownMenuItem(
                            value: d,
                            // 1 January 2024 was a Monday.
                            child: Text(
                              DateFormat.EEEE(
                                locale,
                              ).format(DateTime(2024, 1, d)),
                            ),
                          ),
                      ],
                      onChanged: (d) {
                        final base = time ?? now;
                        if (d == null || d == 0) {
                          // The day as it is, at the time picked.
                          set(
                            time: time == null
                                ? null
                                : DateTime(
                                    now.year,
                                    now.month,
                                    now.day,
                                    base.hour,
                                    base.minute,
                                  ),
                          );
                          return;
                        }
                        final shift = (d - now.weekday) % 7;
                        final day = now.add(Duration(days: shift));
                        set(
                          time: DateTime(
                            day.year,
                            day.month,
                            day.day,
                            base.hour,
                            base.minute,
                          ),
                        );
                      },
                    ),
                  ),
                  _Row(
                    title: l.nativeDashboardsConditionScreen,
                    child: KsDropdown<String>(
                      value: p.screen ?? '',
                      items: [
                        asItIs(),
                        for (final (key, label) in [
                          ('mobile', l.nativeDashboardsScreenMobile),
                          ('tablet', l.nativeDashboardsScreenTablet),
                          ('desktop', l.nativeDashboardsScreenDesktop),
                          ('wide', l.nativeDashboardsScreenWide),
                        ])
                          DropdownMenuItem(value: key, child: Text(label)),
                      ],
                      onChanged: (v) =>
                          set(screen: v == null || v.isEmpty ? null : v),
                    ),
                  ),
                  if (manager.kiosks().length > 1)
                    _Row(
                      title: l.nativeDashboardsConditionKiosk,
                      child: KsDropdown<String>(
                        value: p.kiosk ?? '',
                        items: [
                          asItIs(),
                          for (final k in manager.kiosks())
                            DropdownMenuItem(
                              value: k.id,
                              child: Text(
                                k.name.isEmpty ? l.voiceThisKiosk : k.name,
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            set(kiosk: v == null || v.isEmpty ? null : v),
                      ),
                    ),
                  _Row(
                    title: l.nativeDashboardsConditionKioskState,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (key, label) in [
                          ('timer_running', l.nativeDashboardsTimerRunning),
                          ('alarm_ringing', l.nativeDashboardsAlarmRinging),
                          ('ha_unreachable', l.nativeDashboardsHaUnreachable),
                        ])
                          FilterChip(
                            label: Text(label),
                            selected: states.contains(key),
                            onSelected: (on) => set(
                              states: on
                                  ? {...states, key}
                                  : ({...states}..remove(key)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: preview == null
                  ? null
                  : () => manager.preview.value = null,
              child: Text(l.commonClear),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.dashboardPickerDone),
            ),
          ],
        );
      },
    );
  }
}

/// Marks a Preview as field left as it is.
const _keep = Object();
