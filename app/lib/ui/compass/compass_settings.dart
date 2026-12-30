import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../l10n/messages.dart';
import '../../managers/navigation/compass_layout.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../dashboard_view_picker.dart';
import '../kit.dart';
import 'compass_controller.dart';

/// Settings > Navigation's Compass layout editor. The remote admin draws the
/// same in compass.js.

// ── The layout editor ────────────────────────────────────────────────

const _sides = [
  CompassArm.up,
  CompassArm.right,
  CompassArm.down,
  CompassArm.left,
];

String _sideName(BuildContext context, CompassArm arm) {
  final s = l10n(context);
  return switch (arm) {
    CompassArm.up => s.compassSideUp,
    CompassArm.right => s.compassSideRight,
    CompassArm.down => s.compassSideDown,
    CompassArm.left => s.compassSideLeft,
    CompassArm.center => s.compassCenter,
  };
}

IconData _sideIcon(CompassArm arm) => switch (arm) {
  CompassArm.up => Icons.arrow_upward,
  CompassArm.right => Icons.arrow_forward,
  CompassArm.down => Icons.arrow_downward,
  CompassArm.left => Icons.arrow_back,
  CompassArm.center => Icons.adjust,
};

/// The views around the center: a map of the cross on a roomy pane, where
/// a tap picks a view and the bar under the map acts on it, and lists by
/// side on a narrow one.
class CompassLayoutEditor extends StatefulWidget {
  const CompassLayoutEditor({
    super.key,
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<CompassLayoutEditor> createState() => _CompassLayoutEditorState();
}

class _CompassLayoutEditorState extends State<CompassLayoutEditor> {
  AppContainer get c => widget.container;

  CompassSlot? _picked;

  CompassLayout get _layout =>
      CompassLayout.decode(c.settings.get(defs.navCompassLayout));

  @override
  void initState() {
    super.initState();
    // Dashboard views are shown by name.
    if (DashboardCatalog.current.value == null) {
      unawaited(DashboardCatalog.load(c));
    }
  }

  Future<void> _save(CompassLayout layout) async {
    await c.settings.setFromJson(defs.navCompassLayout.key, layout.encode());
    widget.onChanged();
    if (mounted) setState(() {});
  }

  String _label(CompassView view) => compassViewLabel(context, c, view);

  Future<void> _add(CompassArm arm) async {
    final strings = l10n(context);
    final layout = _layout;
    final view = await showCompassViewDialog(
      context,
      container: c,
      layout: layout,
      title: switch (arm) {
        CompassArm.up => strings.compassAddAbove,
        CompassArm.down => strings.compassAddBelow,
        CompassArm.left => strings.compassAddLeft,
        CompassArm.right => strings.compassAddRight,
        CompassArm.center => strings.compassChangeCenter,
      },
      confirm: strings.compassAddTile,
    );
    if (view == null) return;
    final side = [...layout.side(arm)];
    if (side.length >= compassSideLimit) return;
    side.add(view);
    _picked = CompassSlot(arm, side.length - 1);
    await _save(layout.withSide(arm, side));
  }

  Future<void> _replace(CompassSlot slot) async {
    final strings = l10n(context);
    final layout = _layout;
    final old = layout.viewAt(slot);
    if (old == null) return;
    final view = await showCompassViewDialog(
      context,
      container: c,
      layout: layout,
      replacing: old,
      title: slot.isCenter
          ? strings.compassChangeCenter
          : strings.compassReplaceTitle(_label(old)),
      confirm: strings.compassReplace,
    );
    if (view == null) return;
    if (slot.isCenter) {
      await _save(layout.copyWith(center: view));
      return;
    }
    final side = [...layout.side(slot.arm)];
    side[slot.index] = view;
    await _save(layout.withSide(slot.arm, side));
  }

  Future<void> _remove(CompassSlot slot) async {
    final layout = _layout;
    final side = [...layout.side(slot.arm)]..removeAt(slot.index);
    _picked = null;
    await _save(layout.withSide(slot.arm, side));
  }

  Future<void> _shift(CompassSlot slot, int by) async {
    final layout = _layout;
    final side = [...layout.side(slot.arm)];
    final to = slot.index + by;
    if (to < 0 || to >= side.length) return;
    final view = side.removeAt(slot.index);
    side.insert(to, view);
    _picked = CompassSlot(slot.arm, to);
    await _save(layout.withSide(slot.arm, side));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    // Names arrive with the dashboard list.
    valueListenable: DashboardCatalog.current,
    builder: (context, _, _) => LayoutBuilder(
      builder: (context, box) {
        final cell = (box.maxWidth - 32 - 4 * 8) / 5;
        return cell >= 64
            ? _map(context, cell.clamp(64, 112))
            : _lists(context);
      },
    ),
  );

  // ── Roomy: the map ──

  Widget _map(BuildContext context, double cell) {
    final strings = l10n(context);
    final theme = Theme.of(context);
    final layout = _layout;
    final picked = _picked != null && layout.viewAt(_picked!) != null
        ? _picked
        : null;
    // Room for the icon over a label of up to two lines.
    final height = (cell * 0.56).clamp(54.0, 62.0);
    const gap = 8.0;

    // Grid cell of each place: the center in column 2, row 2, the sides
    // running out from it.
    Widget? at(int col, int row) {
      if (col == 2 && row == 2) {
        return _tile(context, CompassSlot.center, layout.center, picked);
      }
      if (col == 2 || row == 2) {
        final arm = col == 2
            ? (row < 2 ? CompassArm.up : CompassArm.down)
            : (col < 2 ? CompassArm.left : CompassArm.right);
        final index = switch (arm) {
          CompassArm.up => 1 - row,
          CompassArm.down => row - 3,
          CompassArm.right => col - 3,
          CompassArm.left => 1 - col,
          CompassArm.center => 0,
        };
        final views = layout.side(arm);
        if (index < views.length) {
          return _tile(context, CompassSlot(arm, index), views[index], picked);
        }
        if (index == views.length && views.length < compassSideLimit) {
          return _addTile(context, arm);
        }
      }
      return null;
    }

    // How many views sit before and after the center on each arm.
    final before = (
      left: layout.side(CompassArm.left).length,
      top: layout.side(CompassArm.up).length,
    );
    final after = (
      left: layout.side(CompassArm.right).length,
      top: layout.side(CompassArm.down).length,
    );
    final width = 5 * cell + 4 * gap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.compassLayoutViewsHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: SizedBox(
              width: width,
              height: 5 * height + 4 * gap,
              child: Stack(
                children: [
                  // The two arms, behind the tiles. Each one ends at the
                  // last view on its side, short of the Add tile.
                  if (before.left + after.left > 0)
                    Positioned(
                      left: (2 - before.left) * (cell + gap) + cell / 2,
                      width: (before.left + after.left) * (cell + gap),
                      top: 2 * (height + gap) + height / 2 - 1,
                      height: 2,
                      child: ColoredBox(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  if (before.top + after.top > 0)
                    Positioned(
                      left: 2 * (cell + gap) + cell / 2 - 1,
                      width: 2,
                      top: (2 - before.top) * (height + gap) + height / 2,
                      height: (before.top + after.top) * (height + gap),
                      child: ColoredBox(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  for (var row = 0; row < 5; row++)
                    for (var col = 0; col < 5; col++)
                      if (at(col, row) case final tile?)
                        Positioned(
                          left: col * (cell + gap),
                          top: row * (height + gap),
                          width: cell,
                          height: height,
                          child: tile,
                        ),
                ],
              ),
            ),
          ),
          // What can be done with the picked view, only once one is.
          if (picked != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            _actionBar(context, layout, picked),
          ],
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    CompassSlot slot,
    CompassView view,
    CompassSlot? picked,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final center = slot.isCenter;
    final on = slot == picked;
    final available = compassKindConfigurable(c, view.kind);
    final fill = center ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final border = on
        ? BorderSide(color: scheme.tertiary, width: 2)
        : center
        ? BorderSide(color: scheme.primary, width: 2)
        : BorderSide(color: scheme.outlineVariant);
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _picked = on ? null : slot),
        child: Opacity(
          opacity: available ? 1 : 0.5,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  compassViewIcon(view),
                  size: 17,
                  color: center
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 2),
                Text(
                  _label(view),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _addTile(BuildContext context, CompassArm arm) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      // The card's own color.
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outline, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _add(arm),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add, size: 17, color: scheme.onSurfaceVariant),
            Text(
              l10n(context).compassAddTile,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionBar(
    BuildContext context,
    CompassLayout layout,
    CompassSlot slot,
  ) {
    final strings = l10n(context);
    final theme = Theme.of(context);
    final view = layout.viewAt(slot)!;
    final where = slot.isCenter
        ? strings.compassCenter
        : slot.index == 0
        ? strings.compassFirstView(_sideName(context, slot.arm))
        : strings.compassSecondView(_sideName(context, slot.arm));
    final side = slot.isCenter ? const <CompassView>[] : layout.side(slot.arm);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 160),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_label(view), style: theme.textTheme.titleSmall),
              Text(
                where,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (!slot.isCenter && slot.index > 0)
          OutlinedButton(
            onPressed: () => _shift(slot, -1),
            child: Text(strings.compassMoveIn),
          ),
        if (!slot.isCenter && slot.index < side.length - 1)
          OutlinedButton(
            onPressed: () => _shift(slot, 1),
            child: Text(strings.compassMoveOut),
          ),
        OutlinedButton(
          onPressed: () => _replace(slot),
          child: Text(strings.compassReplace),
        ),
        if (!slot.isCenter)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: () => _remove(slot),
            child: Text(strings.compassRemove),
          ),
      ],
    );
  }

  // ── Narrow: lists by side ──

  Widget _lists(BuildContext context) {
    final strings = l10n(context);
    final theme = Theme.of(context);
    final layout = _layout;
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Text(
          strings.compassLayoutViewsHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      ListTile(
        leading: Icon(compassViewIcon(layout.center)),
        title: Text(strings.compassCenter),
        subtitle: Text(_label(layout.center)),
        trailing: TextButton(
          onPressed: () => _replace(CompassSlot.center),
          child: Text(strings.compassChange),
        ),
      ),
    ];
    for (final arm in _sides) {
      final stored = layout.side(arm);
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
          child: Row(
            spacing: 8,
            children: [
              Icon(
                _sideIcon(arm),
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              Text(
                _sideName(context, arm).toUpperCase(),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      );
      for (final (i, view) in stored.indexed) {
        rows.add(
          ListTile(
            leading: Icon(compassViewIcon(view)),
            title: Text(_label(view)),
            onTap: () => _replace(CompassSlot(arm, i)),
            trailing: OrderActions(
              first: i == 0,
              last: i == stored.length - 1,
              onUp: () => _shift(CompassSlot(arm, i), -1),
              onDown: () => _shift(CompassSlot(arm, i), 1),
              onRemove: () => _remove(CompassSlot(arm, i)),
            ),
          ),
        );
      }
      if (stored.length < compassSideLimit) {
        rows.add(
          ListTile(
            leading: Icon(Icons.add, color: theme.colorScheme.secondary),
            title: Text(
              strings.compassAddView,
              style: TextStyle(
                color: theme.colorScheme.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: () => _add(arm),
          ),
        );
      }
    }
    rows.add(const SizedBox(height: 8));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

// ── Picking a view ───────────────────────────────────────────────────

/// Picks a view to place: one row per kind, with the dashboard field
/// under the dashboard row and the camera views under the camera row
/// when there is a choice. A kind the layout already holds, other than
/// the one being [replacing], and a kind with nothing set up on this
/// kiosk cannot be picked. Dashboard views are the exception: the layout
/// holds several, each one once. Null when cancelled.
Future<CompassView?> showCompassViewDialog(
  BuildContext context, {
  required AppContainer container,
  required CompassLayout layout,
  required String title,
  required String confirm,
  CompassView? replacing,
}) => showDialog<CompassView>(
  context: context,
  builder: (context) => _CompassViewDialog(
    container: container,
    layout: layout,
    title: title,
    confirm: confirm,
    replacing: replacing,
  ),
);

class _CompassViewDialog extends StatefulWidget {
  const _CompassViewDialog({
    required this.container,
    required this.layout,
    required this.title,
    required this.confirm,
    this.replacing,
  });

  final AppContainer container;
  final CompassLayout layout;
  final String title;
  final String confirm;
  final CompassView? replacing;

  @override
  State<_CompassViewDialog> createState() => _CompassViewDialogState();
}

class _CompassViewDialogState extends State<_CompassViewDialog> {
  AppContainer get c => widget.container;

  String? _kind;
  late String _path = _defaultDashboardPath();

  String _defaultDashboardPath() {
    if (widget.replacing?.isDashboard == true) {
      return widget.replacing!.path;
    }
    if (_home.isNotEmpty ||
        !c.settings.get(defs.startUrl).trim().startsWith('ks:')) {
      return '';
    }
    final first = DashboardCatalog.current.value
        ?.where((d) => !d.native)
        .firstOrNull;
    return first?.pathOf(first.views.firstOrNull) ?? '';
  }
  late String _camera = widget.replacing?.kind == 'camera'
      ? widget.replacing!.id
      : (compassCameraViews(c).where((v) => v.isDefault).firstOrNull?.id ??
            compassCameraViews(c).firstOrNull?.id ??
            '');

  /// Every native dashboard view path (`<dashboard>/<view>`), sorted by
  /// dashboard title then view order.
  List<String> get _nativeViews {
    final dashboards = c.nativeDashboards.dashboards.value.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return [
      for (final d in dashboards)
        if (d.views.isEmpty)
          d.path
        else
          for (final v in d.views) '${d.path}/${v.path}',
    ];
  }

  /// Canonical `<dashboard>/<view>` for [raw] (expanding a legacy bare
  /// `<dashboard>` entry to its first view), so placing `office` and
  /// `office/home` counts as the same view.
  String _canonicalNative(String raw) {
    if (raw.isEmpty) return '';
    final view = CompassView('native_dashboard', path: raw);
    if (view.nativeView != null) return raw;
    final d = c.nativeDashboards.byPath(view.nativeDashboard);
    final first = d?.views.firstOrNull?.path;
    return first == null ? raw : '${d!.path}/$first';
  }

  bool _nativeExists(CompassView view) {
    if (!view.isNative) return false;
    final d = c.nativeDashboards.byPath(view.nativeDashboard);
    if (d == null) return false;
    final sub = view.nativeView;
    return sub == null || d.views.any((v) => v.path == sub);
  }

  bool _layoutHoldsNative(String candidate, {CompassView? except}) {
    final want = _canonicalNative(candidate);
    if (want.isEmpty) return false;
    for (final slot in widget.layout.slots) {
      final placed = widget.layout.viewAt(slot);
      if (placed == null || !placed.isNative || placed == except) continue;
      if (_canonicalNative(placed.path) == want) return true;
    }
    return false;
  }

  /// The native dashboard view picked: the one being replaced while the kiosk
  /// still has it. Otherwise the first view the layout does not hold yet. One
  /// that is gone is not in the list to pick, so it would be saved again
  /// unseen (issue #1785).
  late String _native = _startNative();

  String _startNative() {
    final replacing = widget.replacing;
    if (replacing != null && replacing.isNative && _nativeExists(replacing)) {
      return replacing.path;
    }
    final views = _nativeViews;
    return views
            .where((p) => !_layoutHoldsNative(p, except: replacing))
            .firstOrNull ??
        views.firstOrNull ??
        '';
  }

  /// Whether the native dashboard view picked is in the layout already, in
  /// another place than the one being replaced.
  bool get _nativeTaken =>
      _native.isNotEmpty &&
      _layoutHoldsNative(_native, except: widget.replacing);

  List<({String id, String label})> get _pluginViews => [
    for (final v in c.pluginViews.enabledViews)
      (id: v.id, label: c.pluginViews.pickerLabel(v)),
  ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  late String _pluginView = _startPluginView();

  String _startPluginView() {
    final views = _pluginViews;
    final replacing = widget.replacing;
    if (replacing != null &&
        replacing.isPluginView &&
        views.any((v) => v.id == replacing.id)) {
      return replacing.id;
    }
    return views
            .where(
              (v) => !widget.layout.holds(
                CompassView('plugin_view', id: v.id),
              ),
            )
            .firstOrNull
            ?.id ??
        views.firstOrNull?.id ??
        '';
  }

  bool get _pluginViewTaken {
    final picked = CompassView('plugin_view', id: _pluginView);
    return picked != widget.replacing && widget.layout.holds(picked);
  }

  bool _taken(String kind) =>
      kind != 'dashboard' &&
      kind != 'native_dashboard' &&
      kind != 'plugin_view' &&
      kind != widget.replacing?.kind &&
      widget.layout.holds(CompassView(kind));

  /// The path the kiosk starts on, which a dashboard view without a path
  /// stands for.
  String get _home =>
      dashboardPathOfUrl(
        c.browser.pageStartUrl,
        c.homeAssistant.baseUrl,
        pages: c.homeAssistant.customPages,
      ) ??
      '';

  /// Whether the dashboard view picked is in the layout already, in
  /// another place than the one being replaced.
  bool get _pathTaken {
    String resolve(CompassView v) => v.path.isEmpty ? _home : v.path;
    final picked = _path.isEmpty ? _home : _path;
    final replacing = widget.replacing;
    return widget.layout.dashboards.any(
      (v) => v != replacing && resolve(v) == picked,
    );
  }

  @override
  void initState() {
    super.initState();
    final kind = widget.replacing?.kind;
    if (kind != null) _kind = kind;
  }

  String _kindLabel(String kind) {
    final strings = l10n(context);
    return switch (kind) {
      'dashboard' => strings.compassKindDashboard,
      'native_dashboard' => strings.compassKindNativeDashboard,
      'plugin_view' => strings.compassKindPluginView,
      'camera' => strings.drawerCameraView,
      _ => compassViewLabel(context, c, CompassView(kind, id: 'x')),
    };
  }

  CompassView? get _result => switch (_kind) {
    null => null,
    'dashboard' => _pathTaken ? null : CompassView('dashboard', path: _path),
    'camera' => _camera.isEmpty ? null : CompassView('camera', id: _camera),
    'native_dashboard' =>
      _native.isEmpty || _nativeTaken
          ? null
          : CompassView('native_dashboard', path: _native),
    'plugin_view' =>
      _pluginView.isEmpty || _pluginViewTaken
          ? null
          : CompassView('plugin_view', id: _pluginView),
    final kind => CompassView(kind),
  };

  Future<void> _pickDashboard() async {
    final controllerHome = dashboardPathOfUrl(
      c.browser.pageStartUrl,
      c.homeAssistant.baseUrl,
      pages: c.homeAssistant.customPages,
    );
    final picked = await showDashboardPicker(
      context,
      container: c,
      title: l10n(context).compassKindDashboard,
      selected: _path.isEmpty ? controllerHome : _path,
    );
    if (picked == null || !mounted) return;
    setState(() => _path = picked);
  }

  Future<void> _pickNativeDashboard() async {
    final picked = await showDashboardPicker(
      context,
      container: c,
      title: l10n(context).compassKindNativeDashboard,
      selected: _native.isEmpty ? null : 'ks://dashboard/$_native',
      nativeOnly: true,
    );
    if (picked == null || !mounted) return;
    final stripped = picked.startsWith('ks://dashboard/')
        ? picked.substring('ks://dashboard/'.length)
        : picked;
    if (stripped.isEmpty) return;
    setState(() => _native = stripped);
  }

  @override
  Widget build(BuildContext context) {
    final strings = l10n(context);
    final theme = Theme.of(context);
    final home = dashboardPathOfUrl(
      c.browser.pageStartUrl,
      c.homeAssistant.baseUrl,
      pages: c.homeAssistant.customPages,
    );
    final rows = <Widget>[];
    for (final kind in compassViewKinds) {
      final taken = _taken(kind);
      final ready = compassKindConfigurable(c, kind);
      final enabled = !taken && ready;
      rows.add(
        RadioListTile<String>(
          value: kind,
          enabled: enabled,
          secondary: Icon(compassViewIcon(CompassView(kind))),
          title: Text(_kindLabel(kind)),
          subtitle: taken
              ? Text(strings.compassKindTaken)
              : !ready
              ? Text(strings.compassKindUnavailable)
              : kind == 'dashboard'
              ? Text(
                  _kind == 'dashboard' && _pathTaken
                      ? strings.compassKindTaken
                      : strings.compassKindDashboardHint,
                )
              : kind == 'native_dashboard'
              ? Text(
                  _kind == 'native_dashboard' && _nativeTaken
                      ? strings.compassKindTaken
                      : strings.compassKindNativeDashboardHint,
                )
              : kind == 'plugin_view'
              ? Text(
                  _kind == 'plugin_view' && _pluginViewTaken
                      ? strings.compassKindTaken
                      : strings.compassKindPluginViewHint,
                )
              : null,
          // The dialog's own margin on the left. The icons sit further in,
          // clear of the edge and in line with the dashboard field's chevron.
          contentPadding: const EdgeInsets.fromLTRB(24, 0, 40, 0),
        ),
      );
      if (kind == 'dashboard' && _kind == 'dashboard') {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: DashboardField(
              container: c,
              value: _path.isEmpty ? (home ?? '') : _path,
              onTap: _pickDashboard,
            ),
          ),
        );
      }
      // Which native dashboard view, of the kiosk's.
      if (kind == 'native_dashboard' && _kind == 'native_dashboard') {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: DashboardField(
              container: c,
              value: _native.isEmpty ? '' : 'ks://dashboard/$_native',
              onTap: _pickNativeDashboard,
            ),
          ),
        );
      }
      final views = compassCameraViews(c);
      if (kind == 'camera' && _kind == 'camera' && views.length > 1) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: KsDropdown<String>(
              expand: true,
              value: views.any((v) => v.id == _camera) ? _camera : null,
              items: [
                for (final v in views)
                  DropdownMenuItem(value: v.id, child: Text(v.name)),
              ],
              onChanged: (v) => setState(() => _camera = v ?? _camera),
            ),
          ),
        );
      }
      if (kind == 'plugin_view' && _kind == 'plugin_view') {
        final pluginViews = _pluginViews;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: KsDropdown<String>(
              expand: true,
              value: pluginViews.any((v) => v.id == _pluginView)
                  ? _pluginView
                  : null,
              items: [
                for (final v in pluginViews)
                  DropdownMenuItem(value: v.id, child: Text(v.label)),
              ],
              onChanged: (v) => setState(() => _pluginView = v ?? _pluginView),
            ),
          ),
        );
      }
    }
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: 480,
        child: EdgeFade(
          child: SingleChildScrollView(
            child: RadioGroup<String>(
              groupValue: _kind,
              onChanged: (v) => setState(() => _kind = v),
              child: Column(mainAxisSize: MainAxisSize.min, children: rows),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.commonCancel),
        ),
        FilledButton(
          onPressed: _result == null
              ? null
              : () => Navigator.of(context).pop(_result),
          child: Text(widget.confirm),
        ),
      ],
      actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
      titleTextStyle: theme.textTheme.titleLarge,
    );
  }
}
