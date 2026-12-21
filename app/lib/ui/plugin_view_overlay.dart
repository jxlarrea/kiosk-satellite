import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

import '../app_container.dart';
import '../l10n/messages.dart';
import '../managers/plugins/plugin_manager.dart';
import '../managers/plugins/plugin_views.dart';
import '../managers/settings/definitions.dart' as defs;
import 'calendar_overlay.dart' show CalendarLayout, calendarGround, calendarLayout;
import 'compass/compass_center.dart';
import 'kit.dart';
import 'mdi_icon.dart';
import 'native_dashboard/dashboard_cards.dart' show CardScope;
import 'native_dashboard/dashboard_theme.dart';
import 'native_dashboard/template_view.dart';
import 'plugin_overlay.dart' show pluginOverlayTheme;
import 'ui_scale.dart' show UiScaleExempt, UiScaleScope;

/// Full-screen host shell for plugin views, rendering the shared ground,
/// eyebrow with user switching, optional mode tabs, header actions, sub-step
/// back button and Compass close button around either a native Android view
/// or a declarative JSON template view.
class PluginViewOverlay extends StatelessWidget {
  const PluginViewOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: container.pluginViews.activeViewId,
    builder: (context, viewId, _) {
      if (viewId == null) return const SizedBox.shrink();
      return Positioned.fill(
        child: PluginViewScreen(container: container, viewId: viewId),
      );
    },
  );
}

class PluginViewScreen extends StatefulWidget {
  const PluginViewScreen({
    super.key,
    required this.container,
    required this.viewId,
  });

  final AppContainer container;
  final String viewId;

  @override
  State<PluginViewScreen> createState() => _PluginViewScreenState();
}

class _PluginViewScreenState extends State<PluginViewScreen> {
  AppContainer get c => widget.container;
  PluginViewsManager get views => c.pluginViews;

  final _templateActions = TemplateViewActionController();
  late final Listenable _changes = Listenable.merge([
    views.revision,
    views.activeArgs,
    views.compassView,
    views.compassViewId,
    c.compassCenter,
    c.users.activeUser,
    c.users.revision,
    c.plugins.overlayEpoch,
  ]);

  @override
  void initState() {
    super.initState();
    _syncTemplateSocket();
  }

  @override
  void didUpdateWidget(PluginViewScreen old) {
    super.didUpdateWidget(old);
    if (old.viewId != widget.viewId) {
      _syncTemplateSocket();
    }
  }

  @override
  void dispose() {
    c.nativeDashboards.setPluginViewOpen(false);
    super.dispose();
  }

  void _syncTemplateSocket() {
    final spec = views.byId(widget.viewId);
    c.nativeDashboards.setPluginViewOpen(spec?.isTemplate ?? false);
  }

  String _layoutName(CalendarLayout layout) => switch (layout) {
    CalendarLayout.roomy => 'roomy',
    CalendarLayout.short => 'short',
    CalendarLayout.narrow => 'narrow',
  };

  Map<String, Object?> _userMap() {
    final active = c.users.activeUser.value;
    final role = c.users.activeRole;
    return {
      'id': active.id,
      'name': active.name,
      'isGuest': active.isGuest,
      'is_guest': active.isGuest,
      'color': active.color,
      'personEntity': active.personEntity,
      'person_entity': active.personEntity,
      'role': role.id,
      'roleName': role.name,
      'role_name': role.name,
      'isAdmin': role.permissions.admin,
      'is_admin': role.permissions.admin,
    };
  }

  Map<String, Object?> _pluginConfig(String pluginId) {
    final record = views.pluginRecord(pluginId);
    final values = record?['values'];
    if (values is Map) {
      return {for (final e in values.entries) '${e.key}': e.value};
    }
    return const {};
  }

  void _close() {
    compassClose(
      c,
      views.showingCompassView ? 'plugin_view' : null,
      views.hideView,
    );
  }

  Future<void> _back() async {
    if (await views.handleBack()) return;
    _close();
  }

  void _triggerHeaderAction(PluginViewSpec spec, String actionId) {
    if (spec.isTemplate) {
      if (_templateActions.trigger(actionId)) return;
      final record = views.pluginRecord(spec.pluginId);
      if (record?['running'] == true && record?['dataOnly'] != true) {
        unawaited(
          c.plugins.sendViewEvent(spec.pluginId, 'view.action', {
            'view': spec.key,
            'action': actionId,
          }),
        );
      }
      return;
    }
    final binding = views.nativeBinding(spec.pluginId, spec.key);
    if (binding != null) {
      unawaited(
        c.plugins.triggerNativeViewAction({
          'id': spec.pluginId,
          'session': binding.session,
          'key': spec.key,
          'generation': binding.generation,
          'action': actionId,
        }),
      );
    }
  }

  Future<bool> _handleTemplateAction(
    PluginViewSpec spec,
    Map<String, Object?> action, {
    String? entity,
  }) async {
    switch (action['action']) {
      case 'view-tab':
        final tab = '${action['tab'] ?? ''}'.trim();
        if (tab.isNotEmpty) views.selectTab(spec.id, tab);
        return true;
      case 'view-state':
        final rawVars = action['vars'];
        final vars = rawVars is Map
            ? {for (final e in rawVars.entries) '${e.key}': e.value}
            : (action['key'] is String
                  ? {'${action['key']}': action['value']}
                  : null);
        views.applyTemplateState(
          spec.id,
          vars: vars,
          merge: action['replace'] != true,
          trail: action.containsKey('trail') ? '${action['trail'] ?? ''}' : null,
          pushBack: action['back'] == true,
        );
        return true;
      case 'view-back':
        await _back();
        return true;
      case 'view-close':
        _close();
        return true;
      case 'plugin-command':
        final command = '${action['command'] ?? ''}'.trim();
        if (command.isEmpty) return true;
        final rawArgs = action['args'];
        final args = rawArgs is List
            ? [
                for (final x in rawArgs.take(8))
                  if (x != null && '$x'.isNotEmpty) '$x',
              ]
            : const <String>[];
        await c.commands.execute('runPluginCommand', {
          'id': spec.pluginId,
          'command': command,
          if (args.isNotEmpty) 'args': args,
        });
        return true;
    }
    return false;
  }

  int _headerHeightDp(CalendarLayout layout, bool hasTabs) {
    if (layout == CalendarLayout.narrow) {
      return hasTabs ? 96 : 52;
    }
    return layout == CalendarLayout.short ? 52 : 64;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ground = calendarGround(theme);
    return Material(
      color: ground,
      child: ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final spec = views.byId(widget.viewId);
          _syncTemplateSocket();
          if (spec == null) {
            return const SafeArea(child: SizedBox.expand());
          }
          final st = views.stateOf(spec);
          final size = MediaQuery.sizeOf(context);
          final layout = calendarLayout(size);
          final compact = layout != CalendarLayout.roomy;
          final narrow = layout == CalendarLayout.narrow;
          final tabs = st.effectiveTabs(spec);
          final actions = st.effectiveActions(spec);
          final headerHeight = _headerHeightDp(layout, tabs.isNotEmpty);
          final topPad = MediaQuery.paddingOf(context).top;
          final fullBleedInsetDp = spec.fullBleed
              ? (topPad + headerHeight + 8).ceil()
              : 0;

          final primaryAction = narrow
              ? (actions.where((a) => a.primary).firstOrNull ??
                    (actions.length == 1 ? actions.first : null))
              : null;
          final headerActions = [
            for (final a in actions)
              if (!identical(a, primaryAction)) a,
          ];

          final body = _buildBody(
            context,
            theme: theme,
            ground: ground,
            spec: spec,
            state: st,
            layout: layout,
            fullBleedInsetDp: fullBleedInsetDp,
          );

          if (spec.fullBleed) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(child: body),
                SafeArea(
                  child: Stack(
                    children: [
                      _buildFloatingHeader(
                        context,
                        spec: spec,
                        state: st,
                        tabs: tabs,
                        actions: headerActions,
                        compact: compact,
                        narrow: narrow,
                      ),
                      if (primaryAction != null)
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: _PrimaryFab(
                            action: primaryAction,
                            onPressed: () =>
                                _triggerHeaderAction(spec, primaryAction.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          }

          return SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: headerHeight.toDouble(),
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: body,
                ),
                _buildStandardHeader(
                  context,
                  spec: spec,
                  state: st,
                  tabs: tabs,
                  actions: headerActions,
                  compact: compact,
                  narrow: narrow,
                  headerHeight: headerHeight.toDouble(),
                ),
                if (primaryAction != null)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: _PrimaryFab(
                      action: primaryAction,
                      onPressed: () =>
                          _triggerHeaderAction(spec, primaryAction.id),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required ThemeData theme,
    required Color ground,
    required PluginViewSpec spec,
    required PluginViewRuntimeState state,
    required CalendarLayout layout,
    required int fullBleedInsetDp,
  }) {
    final layoutClass = _layoutName(layout);
    final user = _userMap();
    final args = views.activeArgs.value;

    if (spec.isTemplate) {
      final loaded = pluginViewTemplates[spec.id];
      if (loaded == null) {
        return const SizedBox.expand();
      }
      final dashTheme = DashboardTheme.kiosk(theme, ground: ground);
      final metrics = DashboardMetrics.of(
        screenClassOf(MediaQuery.sizeOf(context)),
      );
      final cardScope = CardScope(c.nativeDashboards, dashTheme, metrics);
      final viewInfo = <String, Object?>{
        'id': spec.id,
        'key': spec.key,
        'title': spec.title,
        'tab': state.activeTab,
        'trail': state.trail,
        'layout': layoutClass,
        'dark': dashTheme.dark,
        'full_bleed': spec.fullBleed,
        'fullBleed': spec.fullBleed,
        'header_inset': fullBleedInsetDp,
        'headerInset': fullBleedInsetDp,
        'args': args,
        'state': state.templateVars,
      };
      return TemplateCardView.standalone(
        key: ValueKey('tpl:${spec.id}'),
        template: loaded.template,
        scope: cardScope,
        asset: loaded.asset,
        config: _pluginConfig(spec.pluginId),
        plugin: spec.pluginId,
        locals: {
          'view': viewInfo,
          'user': user,
          'state': state.templateVars,
        },
        onAction: (action, {entity}) =>
            _handleTemplateAction(spec, action, entity: entity),
        actionController: _templateActions,
      );
    }

    final binding = views.nativeBinding(spec.pluginId, spec.key);
    if (binding == null) {
      return const SizedBox.expand();
    }
    return _NativePluginViewBody(
      key: ValueKey(
        'native:${spec.id}:${binding.session}:${binding.generation}@${c.plugins.overlayEpoch.value}',
      ),
      container: c,
      plugins: c.plugins,
      pluginId: spec.pluginId,
      session: binding.session,
      viewKey: spec.key,
      generation: binding.generation,
      hybrid: c.settings.get(defs.hybridPluginOverlays),
      layoutClass: layoutClass,
      fullBleed: spec.fullBleed,
      headerInsetDp: fullBleedInsetDp,
      activeTab: state.activeTab,
      user: user,
      args: args,
    );
  }

  Widget _buildStandardHeader(
    BuildContext context, {
    required PluginViewSpec spec,
    required PluginViewRuntimeState state,
    required List<PluginViewTab> tabs,
    required List<PluginViewAction> actions,
    required bool compact,
    required bool narrow,
    required double headerHeight,
  }) {
    final s = l10n(context);
    final eyebrow = KsEyebrow(
      label: spec.title,
      trail: state.trail.isEmpty ? null : state.trail,
      compact: compact,
    );
    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final action in actions) ...[
          _HeaderActionButton(
            action: action,
            compact: compact || narrow,
            iconOnly: narrow || (compact && actions.length > 1),
            onPressed: () => _triggerHeaderAction(spec, action.id),
          ),
          const SizedBox(width: 6),
        ],
        if (state.canGoBack)
          IconButton(
            key: const ValueKey('plugin-view-back'),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            iconSize: compact ? 24 : 26,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => unawaited(_back()),
          ),
        CompassCenterHides(
          container: c,
          kind: views.showingCompassView ? 'plugin_view' : null,
          child: IconButton(
            key: const ValueKey('plugin-view-close'),
            tooltip: s.commonClose,
            iconSize: compact ? 26 : 28,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            icon: const Icon(Icons.close_rounded),
            onPressed: _close,
          ),
        ),
      ],
    );

    if (narrow) {
      return Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: headerHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(
                  children: [
                    Expanded(child: eyebrow),
                    trailing,
                  ],
                ),
              ),
            ),
            if (tabs.isNotEmpty)
              SizedBox(
                height: 44,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _ModeTabBar(
                      tabs: tabs,
                      activeId: state.activeTab,
                      compact: true,
                      onSelect: (id) => views.selectTab(spec.id, id),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: headerHeight,
      child: Padding(
        padding: EdgeInsets.only(left: compact ? 16 : 28, right: 8),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(alignment: Alignment.centerLeft, child: eyebrow),
            if (tabs.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 180 : 230),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _ModeTabBar(
                    tabs: tabs,
                    activeId: state.activeTab,
                    compact: compact,
                    onSelect: (id) => views.selectTab(spec.id, id),
                  ),
                ),
              ),
            Align(alignment: Alignment.centerRight, child: trailing),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingHeader(
    BuildContext context, {
    required PluginViewSpec spec,
    required PluginViewRuntimeState state,
    required List<PluginViewTab> tabs,
    required List<PluginViewAction> actions,
    required bool compact,
    required bool narrow,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final pillFill = scheme.surfaceContainerHigh.withValues(alpha: 0.86);
    final pillBorder = Border.all(
      color: scheme.outlineVariant.withValues(alpha: 0.7),
    );

    Widget pill(Widget child, {EdgeInsetsGeometry? padding}) => DecoratedBox(
      decoration: BoxDecoration(
        color: pillFill,
        borderRadius: BorderRadius.circular(999),
        border: pillBorder,
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: child,
      ),
    );

    final eyebrowPill = pill(
      KsEyebrow(
        label: spec.title,
        trail: state.trail.isEmpty ? null : state.trail,
        compact: compact,
      ),
    );

    final rightControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final action in actions) ...[
          _HeaderActionButton(
            action: action,
            compact: compact || narrow,
            iconOnly: narrow || (compact && actions.length > 1),
            floatingFill: pillFill,
            floatingBorder: pillBorder,
            onPressed: () => _triggerHeaderAction(spec, action.id),
          ),
          const SizedBox(width: 6),
        ],
        if (state.canGoBack) ...[
          pill(
            IconButton(
              key: const ValueKey('plugin-view-back'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              iconSize: 22,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              color: scheme.onSurface,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => unawaited(_back()),
            ),
            padding: const EdgeInsets.all(3),
          ),
          const SizedBox(width: 6),
        ],
        CompassCenterHides(
          container: c,
          kind: views.showingCompassView ? 'plugin_view' : null,
          child: pill(
            IconButton(
              key: const ValueKey('plugin-view-close'),
              tooltip: s.commonClose,
              iconSize: 22,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              color: scheme.onSurface,
              icon: const Icon(Icons.close_rounded),
              onPressed: _close,
            ),
            padding: const EdgeInsets.all(3),
          ),
        ),
      ],
    );

    if (narrow) {
      return Positioned(
        top: 8,
        left: 12,
        right: 12,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                 Flexible(child: eyebrowPill),
                const Spacer(),
                rightControls,
              ],
            ),
            if (tabs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _ModeTabBar(
                    tabs: tabs,
                    activeId: state.activeTab,
                    compact: true,
                    floatingFill: pillFill,
                    floatingBorder: pillBorder,
                    onSelect: (id) => views.selectTab(spec.id, id),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Positioned(
      top: compact ? 8 : 14,
      left: compact ? 14 : 22,
      right: compact ? 10 : 16,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(alignment: Alignment.centerLeft, child: eyebrowPill),
          if (tabs.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 180 : 230),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _ModeTabBar(
                  tabs: tabs,
                  activeId: state.activeTab,
                  compact: compact,
                  floatingFill: pillFill,
                  floatingBorder: pillBorder,
                  onSelect: (id) => views.selectTab(spec.id, id),
                ),
              ),
            ),
          Align(alignment: Alignment.centerRight, child: rightControls),
        ],
      ),
    );
  }
}

class _ModeTabBar extends StatelessWidget {
  const _ModeTabBar({
    required this.tabs,
    required this.activeId,
    required this.compact,
    required this.onSelect,
    this.floatingFill,
    this.floatingBorder,
  });

  final List<PluginViewTab> tabs;
  final String activeId;
  final bool compact;
  final ValueChanged<String> onSelect;
  final Color? floatingFill;
  final BoxBorder? floatingBorder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: floatingFill ??
            (dark ? scheme.surfaceContainer : scheme.surfaceContainerHigh),
        borderRadius: BorderRadius.circular(999),
        border: floatingBorder ??
            (dark ? null : Border.all(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final tab in tabs)
              _ModeTabChip(
                tab: tab,
                selected: tab.id == activeId,
                compact: compact,
                onTap: () => onSelect(tab.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _ModeTabChip extends StatelessWidget {
  const _ModeTabChip({
    required this.tab,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final PluginViewTab tab;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tab.icon != null) ...[
                MdiIcon(
                  name: tab.icon!,
                  size: compact ? 16 : 18,
                  color: fg,
                  fallback: Icons.extension_outlined,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                tab.label,
                style: TextStyle(
                  fontSize: compact ? 13 : 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.action,
    required this.compact,
    required this.iconOnly,
    required this.onPressed,
    this.floatingFill,
    this.floatingBorder,
  });

  final PluginViewAction action;
  final bool compact;
  final bool iconOnly;
  final VoidCallback onPressed;
  final Color? floatingFill;
  final BoxBorder? floatingBorder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = action.primary;
    final bg = primary
        ? scheme.primary
        : (floatingFill ?? scheme.surfaceContainerHigh);
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    final border = primary
        ? null
        : (floatingBorder ?? Border.all(color: scheme.outlineVariant));

    if (iconOnly && action.icon != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: border,
        ),
        child: IconButton(
          tooltip: action.label,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
          icon: MdiIcon(
            name: action.icon!,
            size: 19,
            color: fg,
            fallback: Icons.extension_outlined,
          ),
        ),
      );
    }

    return Material(
      color: bg,
      shape: StadiumBorder(
        side: border is Border ? border.top : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 7 : 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (action.icon != null) ...[
                MdiIcon(
                  name: action.icon!,
                  size: compact ? 17 : 18,
                  color: fg,
                  fallback: Icons.extension_outlined,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                action.label,
                style: TextStyle(
                  fontSize: compact ? 13 : 13.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimaryFab extends StatelessWidget {
  const _PrimaryFab({
    required this.action,
    required this.onPressed,
  });

  final PluginViewAction action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FloatingActionButton.extended(
      heroTag: null,
      onPressed: onPressed,
      icon: action.icon != null
          ? MdiIcon(
              name: action.icon!,
              size: 20,
              color: scheme.onPrimaryContainer,
              fallback: Icons.add,
            )
          : const Icon(Icons.add),
      label: Text(action.label),
    );
  }
}

class _NativePluginViewBody extends StatefulWidget {
  const _NativePluginViewBody({
    super.key,
    required this.container,
    required this.plugins,
    required this.pluginId,
    required this.session,
    required this.viewKey,
    required this.generation,
    required this.hybrid,
    required this.layoutClass,
    required this.fullBleed,
    required this.headerInsetDp,
    required this.activeTab,
    required this.user,
    required this.args,
  });

  static const viewType = 'kiosk_satellite/plugin_view';

  final AppContainer container;
  final PluginManager plugins;
  final String pluginId;
  final String session;
  final String viewKey;
  final int generation;
  final bool hybrid;
  final String layoutClass;
  final bool fullBleed;
  final int headerInsetDp;
  final String activeTab;
  final Map<String, Object?> user;
  final List<String> args;

  @override
  State<_NativePluginViewBody> createState() => _NativePluginViewBodyState();
}

class _NativePluginViewBodyState extends State<_NativePluginViewBody> {
  static final _recognizers = <Factory<OneSequenceGestureRecognizer>>{
    Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
  };

  double? _viewScale;

  @override
  void didUpdateWidget(_NativePluginViewBody old) {
    super.didUpdateWidget(old);
    final layoutChanged =
        old.layoutClass != widget.layoutClass ||
        old.headerInsetDp != widget.headerInsetDp;
    final userChanged = !mapEquals(old.user, widget.user);
    if (layoutChanged || userChanged) {
      unawaited(
        widget.plugins.updateNativeViewContext({
          'id': widget.pluginId,
          'session': widget.session,
          'key': widget.viewKey,
          'generation': widget.generation,
          if (layoutChanged) 'layoutClass': widget.layoutClass,
          if (layoutChanged) 'headerInsetDp': widget.headerInsetDp,
          if (userChanged) 'user': widget.user,
        }),
      );
    }
  }

  Widget _platformView({
    required Key key,
    required Map<String, Object?> params,
  }) {
    if (!widget.hybrid) {
      return AndroidView(
        key: key,
        viewType: _NativePluginViewBody.viewType,
        creationParams: params,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: _recognizers,
      );
    }
    return PlatformViewLink(
      key: key,
      viewType: _NativePluginViewBody.viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: _recognizers,
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      ),
      onCreatePlatformView: (link) =>
          PlatformViewsService.initExpensiveAndroidView(
              id: link.id,
              viewType: link.viewType,
              layoutDirection:
                  Directionality.maybeOf(context) ?? TextDirection.ltr,
              creationParams: params,
              creationParamsCodec: const StandardMessageCodec(),
              onFocus: () => link.onFocusChanged(true),
            )
            ..addOnPlatformViewCreatedListener(link.onPlatformViewCreated)
            ..create(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = UiScaleScope.of(context);
    if (_viewScale != null && _viewScale != scale) {
      // Rebuild platform view with updated density when Scale UI changes.
      _viewScale = scale;
    } else {
      _viewScale ??= scale;
    }
    final theme = widget.plugins.overlayTheme(
      pluginOverlayTheme(Theme.of(context)),
    );
    final params = <String, Object?>{
      'id': widget.pluginId,
      'session': widget.session,
      'key': widget.viewKey,
      'generation': widget.generation,
      'scale': scale,
      'theme': theme,
      'layoutClass': widget.layoutClass,
      'fullBleed': widget.fullBleed,
      'headerInsetDp': widget.headerInsetDp,
      'activeTab': widget.activeTab,
      'user': widget.user,
      'args': widget.args,
    };
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.container.onNativePluginViewPointerDown?.call(),
      child: UiScaleExempt(
        child: _platformView(
          key: ValueKey('pv:${widget.pluginId}/${widget.viewKey}@$scale'),
          params: params,
        ),
      ),
    );
  }
}
