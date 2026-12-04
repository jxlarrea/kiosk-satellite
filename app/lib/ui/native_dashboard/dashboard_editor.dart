import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../color_picker.dart';
import '../entity_picker.dart';
import '../kit.dart';
import '../mdi_icon.dart';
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
  });

  final DashboardEditor editor;
  final NativeDashboardManager manager;
  final DashboardView view;
  final ValueNotifier<String?> viewPath;
  final CardScope scope;

  @override
  State<DashboardEditCanvas> createState() => DashboardEditCanvasState();
}

class DashboardEditCanvasState extends State<DashboardEditCanvas> {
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

  void _removeView() {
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
        setState(() => _settings = true);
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
    setState(() => _settings = true);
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
        final canvasWidth = open && !narrow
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
        const barRoom = 96.0;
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
              width: canvasWidth,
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
                          padding: const EdgeInsets.only(bottom: barRoom / 2),
                          child: Text(
                            l.nativeDashboardsEmptyView,
                            style: TextStyle(color: scope.theme.muted),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scroll,
                        padding: EdgeInsets.only(top: m.gap, bottom: barRoom),
                        child: SizedBox(
                          key: _content,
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
                                          i == pickedSection || order[i] == from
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
                                                      cardAtOf[p.card]!.section,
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
                                  right: canvasWidth - r.right + outlineRadius,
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
            if (!(open && narrow))
              Positioned(
                left: 0,
                width: canvasWidth,
                bottom: 16,
                child: Center(
                  child: DashboardEditBar(
                    editor: editor,
                    manager: widget.manager,
                    view: widget.view,
                    viewPath: widget.viewPath,
                    compact: canvasWidth < 600,
                    onAddCard: () => unawaited(add()),
                    onAddSection: addEmptySection,
                    onViewSettings: openViewSettings,
                    onAddView: addNewView,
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
                        onRemove: _removeView,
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
  });

  final DashboardCard card;
  final CardAt at;
  final bool selected;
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
              child: DashboardCardView(card: card, scope: scope),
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
        // Home Assistant's heading_style: a title, or a smaller subtitle
        // in the secondary text color.
        LabeledField(
          label: l.nativeDashboardsHeadingStyle,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'title',
                label: Text(l.nativeDashboardsHeadingStyleTitle),
              ),
              ButtonSegment(
                value: 'subtitle',
                label: Text(l.nativeDashboardsHeadingStyleSubtitle),
              ),
            ],
            selected: {
              card['heading_style'] == 'subtitle' ? 'subtitle' : 'title',
            },
            onSelectionChanged: (s) => _set(
              withField(
                card,
                'heading_style',
                s.first == 'subtitle' ? 'subtitle' : null,
              ),
            ),
          ),
        ),
        gap(),
        // Where the heading sits in its row, written only when it is not
        // the start.
        LabeledField(
          label: l.nativeDashboardsAlignment,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'start',
                label: Text(l.nativeDashboardsAlignLeft),
              ),
              ButtonSegment(
                value: 'center',
                label: Text(l.nativeDashboardsAlignCenter),
              ),
              ButtonSegment(
                value: 'end',
                label: Text(l.nativeDashboardsAlignRight),
              ),
            ],
            selected: {
              switch (card['alignment']) {
                'center' => 'center',
                'end' => 'end',
                _ => 'start',
              },
            },
            onSelectionChanged: (s) => _set(
              withField(card, 'alignment', s.first == 'start' ? null : s.first),
            ),
          ),
        ),
        gap(),
      ],
      if (!const {'heading', 'entities', 'mini-graph'}.contains(type)) ...[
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
      ],
      if (!const {'heading', 'entities', 'clock-weather'}.contains(type)) ...[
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
          IconField(
            value: card['icon'] as String?,
            placeholder: l.nativeDashboardsFromEntity,
            onChanged: (v) => _set(withField(card, 'icon', v)),
          ),
          gap(),
          IconColorField(
            value: card['color'] as String?,
            onChanged: (v) => _set(withField(card, 'color', v)),
          ),
          gap(),
          _LayoutChoice(
            vertical: type == 'tile'
                ? card['vertical'] == true
                : card['layout'] != 'horizontal',
            onChanged: (vertical) => _set(
              type == 'tile'
                  ? withField(card, 'vertical', vertical ? true : null)
                  : withField(card, 'layout', vertical ? null : 'horizontal'),
            ),
          ),
          gap(),
        ],
        if (type == 'tile') ...[
          // What shows under the name, as the tile's hide_state and
          // state_content.
          LabeledField(
            label: l.nativeDashboardsSecondaryInfo,
            child: DropdownButtonFormField<String>(
              initialValue: card['hide_state'] == true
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
          gap(),
        ],
        if (type == 'button') ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.nativeDashboardsShowState),
            value: card['show_state'] == true,
            onChanged: (v) =>
                _set(withField(card, 'show_state', v ? true : null)),
          ),
          gap(),
        ],
      ],
      if (type == 'entities' || type == 'mini-graph') ...[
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
                  // A graph's line color for each entity.
                  leading: type == 'mini-graph'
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
      if (type == 'mini-graph') ...[
        _Stepper(
          label: l.nativeDashboardsHoursToShow,
          value: card['hours_to_show'] is int
              ? card['hours_to_show'] as int
              : 24,
          shown: '${card['hours_to_show'] is int ? card['hours_to_show'] : 24}',
          min: 1,
          max: 168,
          // mini-graph-card's default of 24 is left out.
          onChanged: (v) =>
              _set(withField(card, 'hours_to_show', v == 24 ? null : v)),
        ),
        _Stepper(
          label: l.nativeDashboardsGraphHeight,
          value: card['height'] is int ? card['height'] as int : 150,
          shown: '${card['height'] is int ? card['height'] : 150}',
          min: 30,
          max: 300,
          step: 10,
          // mini-graph-card's default of 150 is left out.
          onChanged: (v) =>
              _set(withField(card, 'height', v == 150 ? null : v)),
        ),
        _Stepper(
          label: l.nativeDashboardsLineWidth,
          value: card['line_width'] is int ? card['line_width'] as int : 5,
          shown: '${card['line_width'] is int ? card['line_width'] : 5}',
          min: 1,
          max: 10,
          onChanged: (v) =>
              _set(withField(card, 'line_width', v == 5 ? null : v)),
        ),
        _Stepper(
          label: l.nativeDashboardsDecimals,
          value: card['decimals'] is int ? card['decimals'] as int : -1,
          shown: card['decimals'] is int
              ? '${card['decimals']}'
              : l.nativeDashboardsAuto,
          min: -1,
          max: 3,
          onChanged: (v) => _set(withField(card, 'decimals', v < 0 ? null : v)),
        ),
        gap(),
        LabeledField(
          label: l.nativeDashboardsAlignment,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'left',
                label: Text(l.nativeDashboardsAlignLeft),
              ),
              ButtonSegment(
                value: 'center',
                label: Text(l.nativeDashboardsAlignCenter),
              ),
              ButtonSegment(
                value: 'right',
                label: Text(l.nativeDashboardsAlignRight),
              ),
            ],
            selected: {
              switch (card['align_state']) {
                'center' => 'center',
                'right' => 'right',
                _ => 'left',
              },
            },
            onSelectionChanged: (v) => _set(
              withField(
                card,
                'align_state',
                v.first == 'left' ? null : v.first,
              ),
            ),
          ),
        ),
        gap(),
        // mini-graph-card's `show` switches, and smoothing.
        LabeledField(
          label: l.nativeDashboardsShow,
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
                  selected:
                      !(card['show'] is Map &&
                          (card['show'] as Map)[key] == false),
                  onSelected: (on) {
                    final show = {
                      ...((card['show'] as Map?) ?? const {})
                          .cast<String, Object?>(),
                    };
                    if (on) {
                      show.remove(key);
                    } else {
                      show[key] = false;
                    }
                    _set(withField(card, 'show', show.isEmpty ? null : show));
                  },
                ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.nativeDashboardsSmoothing),
          value: card['smoothing'] != false,
          onChanged: (v) =>
              _set(withField(card, 'smoothing', v ? null : false)),
        ),
        gap(),
      ],
      if (type == 'clock-weather') ...[
        _Stepper(
          label: l.nativeDashboardsForecastDays,
          value: card['forecast_rows'] is int
              ? card['forecast_rows'] as int
              : 3,
          shown: '${card['forecast_rows'] is int ? card['forecast_rows'] : 3}',
          min: 1,
          max: 7,
          onChanged: (v) =>
              _set(withField(card, 'forecast_rows', v == 3 ? null : v)),
        ),
        gap(),
        // The temperature now from a sensor rather than the forecast.
        LabeledField(
          label: l.nativeDashboardsTemperatureSensor,
          child: PickFieldBox(
            spec: entitySpec(
              context,
              widget.scope.manager.commands,
              domains: const ['sensor'],
            ),
            value: card['temperature_sensor'] as String? ?? '',
            placeholder: l.entityPickerChoose,
            onTap: () async {
              final picked = await showItemPicker(
                context,
                title: l.nativeDashboardsTemperatureSensor,
                spec: entitySpec(
                  context,
                  widget.scope.manager.commands,
                  domains: const ['sensor'],
                ),
                selected: card['temperature_sensor'] as String?,
                allowClear: true,
              );
              if (picked == null || !mounted) return;
              _set(withField(_card, 'temperature_sensor', picked.id));
            },
          ),
        ),
        gap(),
      ],
      if (type == 'picture-entity') ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.nativeDashboardsLiveVideo),
          value: card['camera_view'] == 'live',
          onChanged: (v) =>
              _set(withField(card, 'camera_view', v ? 'live' : null)),
        ),
        LabeledField(
          label: l.nativeDashboardsFit,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'cover',
                label: Text(l.nativeDashboardsFitCover),
              ),
              ButtonSegment(
                value: 'contain',
                label: Text(l.nativeDashboardsFitContain),
              ),
              ButtonSegment(
                value: 'fill',
                label: Text(l.nativeDashboardsFitFill),
              ),
            ],
            selected: {
              switch (card['fit_mode']) {
                'contain' => 'contain',
                'fill' => 'fill',
                _ => 'cover',
              },
            },
            onSelectionChanged: (v) => _set(
              withField(card, 'fit_mode', v.first == 'cover' ? null : v.first),
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.nativeDashboardsShowName),
          value: card['show_name'] != false,
          onChanged: (v) =>
              _set(withField(card, 'show_name', v ? null : false)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.nativeDashboardsShowState),
          value: card['show_state'] != false,
          onChanged: (v) =>
              _set(withField(card, 'show_state', v ? null : false)),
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

/// The settings of the section at [section] of [view]: how many of the
/// view's columns it spans, and Duplicate and Remove. Each change goes to
/// the working copy at once.
class SectionSettingsPanel extends StatelessWidget {
  const SectionSettingsPanel({
    super.key,
    required this.editor,
    required this.view,
    required this.section,
    required this.onClose,
  });

  final DashboardEditor editor;
  final int view;
  final int section;
  final VoidCallback onClose;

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
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.nativeDashboardsSectionSettings,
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
            Expanded(
              child: ListenableBuilder(
                listenable: editor,
                builder: (context, _) {
                  final views = editor.dashboard.views;
                  if (view >= views.length ||
                      section >= views[view].sections.length) {
                    return const SizedBox.shrink();
                  }
                  final max = views[view].maxColumns;
                  final span = views[view].sections[section].columnSpan.clamp(
                    1,
                    max,
                  );
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      LabeledField(
                        label: l.nativeDashboardsSize,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Stepper(
                              label: l.nativeDashboardsWidth,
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
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              final copy = duplicateSection(
                                editor.doc,
                                view,
                                section,
                              );
                              editor.apply(copy.doc, section: copy.section);
                            },
                            icon: const Icon(Icons.content_copy_outlined),
                            label: Text(l.fleetDuplicate),
                          ),
                          const SizedBox(width: 12),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: scheme.error,
                            ),
                            onPressed: () {
                              onClose();
                              editor.apply(
                                removeSection(editor.doc, view, section),
                              );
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
            ),
          ],
        ),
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
  });

  final DashboardEditor editor;
  final int view;
  final VoidCallback onClose;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;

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
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.nativeDashboardsViewSettings,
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
            Expanded(
              child: ListenableBuilder(
                listenable: editor,
                builder: (context, _) {
                  final views = editor.dashboard.views;
                  if (widget.view >= views.length) {
                    return const SizedBox.shrink();
                  }
                  final view = views[widget.view];
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      LabeledField(
                        label: l.calendarEditName,
                        child: TextField(
                          controller: _title,
                          onChanged: (v) =>
                              _set('title', v.trim(), merge: 'title'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      IconField(
                        value: view.icon,
                        onChanged: (v) => _set('icon', v),
                      ),
                      const SizedBox(height: 16),
                      _Stepper(
                        label: l.nativeDashboardsMaxSections,
                        value: view.maxColumns,
                        shown: '${view.maxColumns}',
                        min: 1,
                        max: 4,
                        // Four is Home Assistant's default, left out.
                        onChanged: (n) =>
                            _set('max_columns', n == 4 ? null : n),
                      ),
                      if (view.maxColumns > 1) ...[
                        const SizedBox(height: 16),
                        _ColumnWidths(
                          shares: view.columnWidths,
                          onChanged: (widths) => editor.apply(
                            widths == null
                                ? withViewField(
                                    editor.doc,
                                    widget.view,
                                    'column_widths',
                                    null,
                                  )
                                : withColumnWidths(
                                    editor.doc,
                                    widget.view,
                                    widths,
                                  ),
                          ),
                        ),
                      ],
                      // Moving and removing a view only mean something
                      // beside other views.
                      if (views.length > 1) ...[
                        const SizedBox(height: 24),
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
            ),
          ],
        ),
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
    return LabeledField(
      label: l.intercomCallButtonIcon,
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

    return LabeledField(
      label: l.nativeDashboardsIconColor,
      child: Row(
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
class _ColumnWidths extends StatelessWidget {
  const _ColumnWidths({required this.shares, required this.onChanged});

  final List<double> shares;
  final ValueChanged<List<int>?> onChanged;

  /// The least a column takes, in percent.
  static const least = 10;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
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
    return LabeledField(
      label: l.nativeDashboardsColumnWidths,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < pct.length; i++)
            _Stepper(
              label: l.nativeDashboardsColumnNumber('${i + 1}'),
              value: pct[i],
              shown: '${pct[i]}%',
              min: least,
              max: 100 - least * (pct.length - 1),
              onChanged: (v) => step(i, v),
            ),
          // Flush with the labels above it.
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 40),
            ),
            onPressed: equal ? null : () => onChanged(null),
            child: Text(l.nativeDashboardsEqualWidths),
          ),
        ],
      ),
    );
  }
}

/// Vertical or Horizontal, for a card's layout.
class _LayoutChoice extends StatelessWidget {
  const _LayoutChoice({required this.vertical, required this.onChanged});

  final bool vertical;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return LabeledField(
      label: l.nativeDashboardsLayout,
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: true, label: Text(l.nativeDashboardsVertical)),
          ButtonSegment(
            value: false,
            label: Text(l.nativeDashboardsHorizontal),
          ),
        ],
        selected: {vertical},
        onSelectionChanged: (v) => onChanged(v.first),
      ),
    );
  }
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

/// A number with a step down and a step up.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.shown,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
  });

  final String label;
  final int value;
  final String shown;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// How far a press moves the value.
  final int step;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        onPressed: value > min
            ? () => onChanged(math.max(min, value - step))
            : null,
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
        onPressed: value < max
            ? () => onChanged(math.min(max, value + step))
            : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}
