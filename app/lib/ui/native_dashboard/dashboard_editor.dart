import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_gradient.dart';
import '../../managers/native_dashboards/dashboard_kiosks.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import '../color_picker.dart';
import '../entity_picker.dart';
import '../ground_control_tag.dart';
import '../kit.dart';
import '../mdi_icon.dart';
import '../picker_dialog.dart';
import '../plugin_list_setting.dart';
import '../toast.dart';
import '../profile_switcher.dart' show usersMsg;
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import 'dock_widgets.dart';
import 'fleet_errors.dart';
import 'gradient_field.dart';
import 'holder_cards.dart';
import 'kiosk_entity_field.dart';
import 'settings_schema.dart';

/// The native dashboard editor, on the device: the edit bar, the dashboard
/// with its cards picked by a tap and an Add card slot closing each
/// section, the card picker and a card's settings panel. Every change goes
/// to the [DashboardEditor]'s working copy, and Done saves it.

/// A card type's name, as the picker and the settings panel title say it.
String cardTypeName(BuildContext context, String type) {
  final l = l10n(context);
  return switch (type) {
    'vertical-stack' || 'horizontal-stack' => l.nativeDashboardsStack,
    'grid' => l.nativeDashboardsGrid,
    'tile' => l.nativeDashboardsTile,
    'light' => l.nativeDashboardsLightCard,
    'thermostat' => l.nativeDashboardsThermostat,
    'button' => l.gestureButton,
    'entities' => l.settingScreensaverGlanceEntitiesTitle,
    'sensor' => l.esphomeTypeSensorGroup,
    'statistic' => l.nativeDashboardsStatistic,
    'gauge' => l.nativeDashboardsGauge,
    'map' => l.nativeDashboardsMap,
    'separator' => l.nativeDashboardsSeparator,
    'pill' => l.nativeDashboardsPill,
    'popup' => l.nativeDashboardsPopup,
    'swipe' => l.nativeDashboardsSwipe,
    'tabs' => l.nativeDashboardsTabs,
    'heading' => l.nativeDashboardsHeading,
    'mini-graph' => l.nativeDashboardsMiniGraph,
    'clock-weather' => l.nativeDashboardsClockWeather,
    'picture-entity' => l.nativeDashboardsCamera,
    'cover' => l.nativeDashboardsCover,
    'vacuum' => l.nativeDashboardsVacuum,
    'fan' => l.nativeDashboardsFan,
    'navigation' => l.settingsMenuNavigation,
    'glance' => l.nativeDashboardsGlance,
    'picture' => l.nativeDashboardsPicture,
    'badges' => l.nativeDashboardsBadges,
    'clock' => l.nativeDashboardsDigitalClock,
    'mini-media-player' => l.nativeDashboardsMiniMediaPlayer,
    'timers' => l.voiceTimers,
    'time-alarm' => l.nativeDashboardsAlarmCard,
    'calendar' => l.calendarTitle,
    'todo' => l.todoTitle,
    'profile-switcher' => usersMsg(
      context,
      'usersCardTitle',
      'Profile switcher',
    ),
    'energy-flow' => l.nativeDashboardsEnergyFlow,
    'markdown' => l.nativeDashboardsMarkdown,
    'template' => l.nativeDashboardsTemplateCard,
    // A plugin's card by the name it gives.
    _ => dashboardPluginCards[type]?.name ?? type,
  };
}

String _cardTypeHint(BuildContext context, String type) {
  final l = l10n(context);
  return switch (type) {
    'vertical-stack' || 'horizontal-stack' => l.nativeDashboardsStackHint,
    'grid' => l.nativeDashboardsGridHint,
    'tile' => l.nativeDashboardsTileHint,
    'light' => l.nativeDashboardsLightHint,
    'thermostat' => l.nativeDashboardsThermostatHint,
    'button' => l.nativeDashboardsButtonHint,
    'entities' => l.nativeDashboardsEntitiesHint,
    'sensor' => l.nativeDashboardsSensorHint,
    'statistic' => l.nativeDashboardsStatisticHint,
    'gauge' => l.nativeDashboardsGaugeHint,
    'map' => l.nativeDashboardsMapHint,
    'separator' => l.nativeDashboardsSeparatorHint,
    'pill' => l.nativeDashboardsPillHint,
    'popup' => l.nativeDashboardsPopupHint,
    'swipe' => l.nativeDashboardsSwipeHint,
    'tabs' => l.nativeDashboardsTabsHint,
    'heading' => l.nativeDashboardsHeadingHint,
    'mini-graph' => l.nativeDashboardsMiniGraphKindsHint,
    'clock-weather' => l.nativeDashboardsClockWeatherHint,
    'picture-entity' => l.nativeDashboardsCameraHint,
    'cover' => l.nativeDashboardsCoverHint,
    'vacuum' => l.nativeDashboardsVacuumHint,
    'fan' => l.nativeDashboardsFanHint,
    'navigation' => l.nativeDashboardsNavigationHint,
    'glance' => l.nativeDashboardsGlanceHint,
    'picture' => l.nativeDashboardsPictureHint,
    'badges' => l.nativeDashboardsBadgesHint,
    'clock' => l.nativeDashboardsDigitalClockHint,
    'mini-media-player' => l.nativeDashboardsMiniMediaPlayerHint,
    'timers' => l.nativeDashboardsTimersHint,
    'time-alarm' => l.nativeDashboardsAlarmHint,
    'calendar' => l.nativeDashboardsCalendarHint,
    'todo' => l.nativeDashboardsTodoHint,
    'profile-switcher' => usersMsg(
      context,
      'usersCardHint',
      'Show the active user and switch profiles.',
    ),
    'energy-flow' => l.nativeDashboardsEnergyFlowHint,
    'markdown' => l.nativeDashboardsMarkdownHint,
    'template' => l.nativeDashboardsTemplateCardHint,
    _ => dashboardPluginCards[type]?.description ?? '',
  };
}

/// A card type's icon in the Add card picker.
String _cardTypeIcon(String type) =>
    _cardTypeIcons[type] ??
    dashboardPluginCards[type]?.icon ??
    'mdi:puzzle-outline';

const _cardTypeIcons = {
  'vertical-stack': 'mdi:view-agenda-outline',
  'horizontal-stack': 'mdi:view-agenda-outline',
  'grid': 'mdi:grid-large',
  'tile': 'mdi:card-outline',
  'light': 'mdi:lightbulb',
  'thermostat': 'mdi:thermostat',
  'button': 'mdi:gesture-tap-button',
  'entities': 'mdi:format-list-bulleted',
  'sensor': 'mdi:eye',
  'statistic': 'mdi:chart-box-outline',
  'gauge': 'mdi:gauge',
  'map': 'mdi:map-outline',
  'separator': 'mdi:minus',
  'pill': 'mdi:pill',
  'popup': 'mdi:dock-window',
  'swipe': 'mdi:gesture-swipe-horizontal',
  'tabs': 'mdi:tab',
  'heading': 'mdi:format-header-1',
  'mini-graph': 'mdi:chart-bell-curve-cumulative',
  'clock-weather': 'mdi:weather-partly-cloudy',
  'picture-entity': 'mdi:cctv',
  'cover': 'mdi:window-shutter',
  'vacuum': 'mdi:robot-vacuum',
  'fan': 'mdi:fan',
  'navigation': 'mdi:compass-outline',
  'glance': 'mdi:view-grid-outline',
  'picture': 'mdi:image-outline',
  'badges': 'mdi:tag-multiple-outline',
  'clock': 'mdi:clock-digital',
  'mini-media-player': 'mdi:music-box-outline',
  'timers': 'mdi:timer-outline',
  'time-alarm': 'mdi:alarm',
  'calendar': 'mdi:calendar',
  'todo': 'mdi:format-list-checks',
  'profile-switcher': 'mdi:account-switch-outline',
  'energy-flow': 'mdi:home-lightning-bolt-outline',
  'markdown': 'mdi:language-markdown-outline',
  'template': 'mdi:code-braces',
};

/// The card types by kind, as the Add card picker groups them.
const cardTypeGroups = {
  'controls': [
    'tile',
    'pill',
    'light',
    'thermostat',
    'cover',
    'fan',
    'vacuum',
    'button',
    'mini-media-player',
    'timers',
    'time-alarm',
    'profile-switcher',
  ],
  'information': [
    'sensor',
    'statistic',
    'gauge',
    'entities',
    'mini-graph',
    'clock-weather',
    'clock',
    'calendar',
    'todo',
    'energy-flow',
    'picture-entity',
    'glance',
    'badges',
    'map',
    'template',
  ],
  'layout': [
    'heading',
    'separator',
    'navigation',
    'picture',
    'markdown',
    'vertical-stack',
    'grid',
    'swipe',
    'tabs',
    'popup',
  ],
};

/// The Add card picker, in the frame and look of the entity and dashboard
/// pickers: a search, chips for each kind of card, and a tile for each
/// type with its icon, name and what it shows. The type, or null when
/// dismissed.
/// [inside] is the type of the card a new card goes into: the picker then
/// leaves out what may not go inside it ([fitsInside]).
Future<String?> showCardPicker(BuildContext context, {String? inside}) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PickerDialog<String>(
        title: l10n(context).nativeDashboardsAddCard,
        builder: (close) => _CardPicker(onPick: close, inside: inside),
      ),
    );

class _CardPicker extends StatefulWidget {
  const _CardPicker({required this.onPick, this.inside});

  final void Function(String?) onPick;
  final String? inside;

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
          for (final type in [
            ...types,
            // The cards plugins bring, after the app's own of their kind.
            for (final card in dashboardPluginCards.all)
              if (card.group == group) card.type,
          ])
            if ((widget.inside == null || fitsInside(widget.inside!, type)) &&
                (_query.isEmpty ||
                    cardTypeName(
                      context,
                      type,
                    ).toLowerCase().contains(_query) ||
                    _cardTypeHint(
                      context,
                      type,
                    ).toLowerCase().contains(_query)))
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
                  name: _cardTypeIcon(type),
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
/// top of the dashboard stays the user's: Dashboard settings, the view on
/// screen with its settings and Add view, Undo and Redo, one Add menu
/// (card, section, dock), and Done. On a narrow screen Add keeps only its
/// icon, and where the bar would shrink to fit Dashboard settings is in
/// the view menu instead.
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
    required this.onDashboardSettings,
    this.dashboardSettingsInMenu = false,
    this.onAddDock,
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
  final VoidCallback onDashboardSettings;

  /// Whether Dashboard settings is an item of the view menu rather than a
  /// button of its own, where the bar has no room for one more.
  final bool dashboardSettingsInMenu;
  final VoidCallback? onAddDock;

  /// Saves and leaves edit mode. A save that fails, such as while the
  /// fleet leader cannot be reached, keeps edit mode and its edits.
  Future<void> _done(BuildContext context) async {
    try {
      await manager.finishEditing();
    } on FormatException catch (e) {
      // Changed elsewhere meanwhile: saving would undo that, so the edits
      // go and the dashboard shows as it is now.
      if (e.message.startsWith('fleet_changed')) manager.discardEditing();
      if (!context.mounted) return;
      showToast(
        context,
        title: dashboardErrorText(
          context,
          e.message,
          manager.fleetLeader ?? '',
        ),
        kind: ToastKind.error,
      );
    }
  }

  /// Asks first, then leaves edit mode with every change made since it
  /// began undone. Nothing was saved yet, so the dashboard stays as it was.
  Future<void> _discard(BuildContext context) async {
    final l = l10n(context);
    final sure = await showConfirmDialog(
      context,
      title: l.nativeDashboardsDiscardTitle,
      message: l.nativeDashboardsDiscardRevertMessage,
      confirmLabel: l.nativeDashboardsDiscard,
      destructive: true,
    );
    if (sure) manager.discardEditing();
  }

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
    PopupMenuItem<VoidCallback> addItem(
      IconData icon,
      String label,
      VoidCallback onTap,
    ) => PopupMenuItem(
      value: onTap,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
      ),
    );
    return RepaintBoundary(
      child: Material(
        elevation: 6,
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The dashboard's own settings, before the view's.
              if (!dashboardSettingsInMenu) ...[
                IconButton(
                  tooltip: l.nativeDashboardsDashboardSettings,
                  onPressed: onDashboardSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
                rule(),
              ],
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
                      case '\u0000dashboard':
                        onDashboardSettings();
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
                    if (dashboardSettingsInMenu) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: '\u0000dashboard',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.settings_outlined),
                          title: Text(l.nativeDashboardsDashboardSettings),
                        ),
                      ),
                    ],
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
              // Every Add in one menu.
              PopupMenuButton<VoidCallback>(
                tooltip: l.commonAdd,
                onSelected: (action) => action(),
                itemBuilder: (context) => [
                  addItem(
                    Icons.add_box_outlined,
                    l.nativeDashboardsAddCard,
                    onAddCard,
                  ),
                  addItem(
                    Icons.dashboard_customize_outlined,
                    l.nativeDashboardsAddSection,
                    onAddSection,
                  ),
                  if (onAddDock case final dock?)
                    addItem(
                      Icons.view_sidebar_outlined,
                      l.nativeDashboardsAddDock,
                      dock,
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add, color: scheme.primary),
                      if (!compact) ...[
                        const SizedBox(width: 6),
                        Text(
                          l.commonAdd,
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      Icon(Icons.arrow_drop_down, color: scheme.primary),
                    ],
                  ),
                ),
              ),
              rule(),
              TextButton(
                onPressed: editor.changed
                    ? () => unawaited(_discard(context))
                    : null,
                child: Text(l.nativeDashboardsDiscard),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: () => unawaited(_done(context)),
                child: Text(l.dashboardPickerDone),
              ),
            ],
          ),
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
    if (dockOfSection(at.section) case final d?) {
      final docks = editor.dashboard.docks;
      return !shows(card.config['visibility']) ||
          (d < docks.length && !shows(docks[d].raw['visibility']));
    }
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

  /// Whether the settings panel of the dashboard itself is open.
  bool _dashboardSettings = false;

  /// Whether the next frame scrolls the picked card or section into view,
  /// after an add or a copy that may land out of sight.
  bool _reveal = false;
  final _picked = GlobalKey();

  /// The section being dragged by its handle, by its place in the view,
  /// and where it would land now: a column, above a section or at the
  /// column's bottom.
  int? _dragging;
  ({int column, int? before})? _drop;

  /// The card being dragged after a long press, and where it would land:
  /// a section, the header or the footer, before one of its cards or at
  /// its end.
  CardAt? _cardDragging;
  ({int section, int? before})? _cardDrop;

  /// The cards as laid out without a drag's preview, and the sections,
  /// header and footer a card can land in, which a card drag measures
  /// against.
  List<({Rect rect, CardAt at})> _baseCards = const [];
  List<({Rect rect, int section})> _landings = const [];

  /// The docks as laid out without a drag's preview, in the frame's own
  /// coordinates, where a dragged card can land too.
  List<DockPlacement> _baseDocks = const [];
  final _frame = GlobalKey();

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
    setState(() {
      _viewSettings = true;
      _dashboardSettings = false;
    });
  }

  /// Opens the settings of the dashboard itself.
  void openDashboardSettings() {
    editor.select(null);
    setState(() {
      _dashboardSettings = true;
      _viewSettings = false;
    });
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
    const addSlot = <String, Object?>{
      'type': '_add',
      'grid_options': <String, Object?>{'columns': 12, 'rows': 1},
    };
    Map<String, Object?> withAdd(Object? band) {
      final map = band is Map
          ? band.cast<String, Object?>()
          : const <String, Object?>{};
      final cards = (map['cards'] as List?) ?? const [];
      return {
        ...map,
        'cards': <Object?>[...cards, addSlot],
      };
    }

    final rawView = ((doc['views'] as List)[v] as Map).cast<String, Object?>();
    final sections = (rawView['sections'] as List?) ?? const [];
    return DashboardView.fromJson(
      {
        ...rawView,
        'header': withAdd(rawView['header']),
        'footer': withAdd(rawView['footer']),
        'sections': [for (final s in sections) withAdd(s)],
      },
      v,
      kiosk: editor.kiosk,
    );
  }

  /// Scrolls the canvas while a drag nears its top or bottom edge.
  void _edgeScroll(Offset global) {
    final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !_scroll.hasClients) return;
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

  void _cardDragStart(CardAt at) {
    editor.select(null);
    setState(() {
      _settings = false;
      _cardDragging = at;
      _cardDrop = null;
    });
  }

  /// Follows a dragged card: the section, header or footer under the
  /// finger, before the first of its cards the finger is above or left
  /// of, else at its end. The cards reflow to show it.
  void _cardDragUpdate(Offset global) {
    final from = _cardDragging;
    if (from == null) return;
    _edgeScroll(global);
    final frame = _frame.currentContext?.findRenderObject() as RenderBox?;
    final box = _content.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || frame == null) return;
    final next =
        dockLanding(frame.globalToLocal(global), from) ??
        cardLanding(box.globalToLocal(global), from);
    if (next != _cardDrop) setState(() => _cardDrop = next);
  }

  /// Where a card dragged from [from] lands with the finger at [p], in
  /// the canvas's own coordinates.
  ({int section, int? before})? cardLanding(Offset p, CardAt from) {
    int? into;
    for (final l in _landings) {
      if (l.rect.contains(p)) into = l.section;
    }
    if (into == null) return null;
    final cards = [
      for (final c in _baseCards)
        if (c.at.section == into && c.at != from) c,
    ]..sort((a, b) => a.at.card.compareTo(b.at.card));
    for (final c in cards) {
      if (p.dy < c.rect.top ||
          (p.dy <= c.rect.bottom && p.dx < c.rect.center.dx)) {
        return (section: into, before: c.at.card);
      }
    }
    return (section: into, before: null);
  }

  /// Where a card dragged from [from] lands in a dock with the finger at
  /// [p], in the frame's coordinates: before the first of its cards the
  /// finger is ahead of along the dock, else at its end. Null away from
  /// the docks.
  ({int section, int? before})? dockLanding(Offset p, CardAt from) {
    for (final d in _baseDocks) {
      if (!d.rect.contains(p)) continue;
      final into = dockSection(d.index);
      for (final c in d.cards) {
        final at = (view: from.view, section: into, card: c.card);
        if (at == from) continue;
        if (d.vertical ? p.dy < c.rect.center.dy : p.dx < c.rect.center.dx) {
          return (section: into, before: c.card);
        }
      }
      return (section: into, before: null);
    }
    return null;
  }

  /// Lists the docks that do not fit, behind the More button, to open
  /// one's settings.
  Future<void> _pickFolded(List<int> folded, List<DashboardDock> docks) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n(context).nativeDashboardsFoldedDocks),
        children: [
          for (final i in folded)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, i),
              child: Text(dockLabel(context, i, docks[i].edge)),
            ),
        ],
      ),
    );
    if (picked != null && mounted) _editDock(picked);
  }

  /// Opens the settings of the dock at [dock].
  void _editDock(int dock) {
    editor.selectDock(dock);
    setState(() => _settings = true);
  }

  /// Adds a dock on the first free edge, with a Navigation card, and opens
  /// its settings.
  void addNewDock() {
    final made = addDock(editor.doc, freeDockEdge(editor.doc));
    editor.apply(made.doc, dock: made.dock);
    setState(() => _settings = true);
  }

  /// Drops the dragged card where the cards show it, and picks it.
  void _cardDragEnd() {
    final from = _cardDragging, drop = _cardDrop;
    setState(() {
      _cardDragging = null;
      _cardDrop = null;
    });
    if (from == null || drop == null) return;
    final placed = placeCard(editor.doc, from, drop.section, drop.before);
    if (placed.at == from) return;
    editor.apply(placed.doc, select: placed.at);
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
    _edgeScroll(global);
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
      (
        Icons.arrow_upward,
        l.nativeDashboardsMoveToPrevious,
        () => _act(at, 'up'),
      ),
      (
        Icons.arrow_downward,
        l.nativeDashboardsMoveToNext,
        () => _act(at, 'down'),
      ),
      (
        Icons.content_copy_outlined,
        l.fleetDuplicate,
        () => _act(at, 'duplicate'),
      ),
      (Icons.delete_outline, l.commonRemove, () => _act(at, 'remove')),
    ];
  }

  @override
  void initState() {
    super.initState();
    measuredCardHeights.addListener(_measured);
  }

  /// A card sized by what it shows measured a new height: the canvas lays
  /// out again around it.
  void _measured() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    measuredCardHeights.removeListener(_measured);
    _scroll.dispose();
    _sideways.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageDotsHost(child: _canvas(context));

  Widget _canvas(BuildContext context) {
    final l = l10n(context);
    // The docks keep the usual room between cards. The view's cards take
    // its own, once the view drawn is known.
    final dockScope = widget.scope, dockMetrics = dockScope.metrics;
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
    // While a card is dragged the cards show it where it would land.
    final cardFrom = _cardDragging, cardDrop = _cardDrop;
    CardAt? landed;
    // Between the view and a dock the card is not shown moving, since it
    // would leave the widget it is dragged from: the place it lands on
    // shows solid instead.
    final crossing =
        cardFrom != null &&
        cardDrop != null &&
        (dockOfSection(cardFrom.section) == null) !=
            (dockOfSection(cardDrop.section) == null);
    if (cardFrom != null && cardDrop != null && !crossing) {
      final placed = placeCard(
        doc,
        cardFrom,
        cardDrop.section,
        cardDrop.before,
      );
      doc = placed.doc;
      landed = placed.at;
    }
    final view = _drawnView(doc, v);
    final baseView = identical(doc, editor.doc)
        ? view
        : _drawnView(editor.doc, v);
    final scope = dockScope.forView(view), m = scope.metrics;
    // Where each drawn card is, and which section each Add card slot
    // closes.
    ({Map<DashboardCard, CardAt> cards, Map<DashboardCard, int> slots}) places(
      DashboardView view,
    ) {
      final cards = Map<DashboardCard, CardAt>.identity();
      final slots = Map<DashboardCard, int>.identity();
      for (final (si, s) in [
        (headerSection, view.header!),
        ...view.sections.indexed,
        (footerSection, view.footer!),
      ]) {
        for (final (ci, c) in s.cards.indexed) {
          if (ci == s.cards.length - 1) {
            slots[c] = si;
          } else {
            cards[c] = (view: v, section: si, card: ci);
          }
        }
      }
      return (cards: cards, slots: slots);
    }

    final (cards: cardAtOf, slots: slotOf) = places(view);
    // A section's own place, which its widgets keep so they glide during a
    // drag. The header and footer keep theirs.
    int own(int si) => si < 0 ? si : order[si];
    Key cardKey(DashboardCard c) {
      if (slotOf[c] case final si?) return ValueKey('card-${own(si)}-add');
      var at = cardAtOf[c]!;
      if (cardFrom != null && landed != null) {
        at = cardBeforePlace(at, cardFrom, landed);
      }
      return ValueKey('card-${own(at.section)}-${at.card}');
    }

    final selected = editor.selected;
    final pickedCard = selected != null && selected.view == v;
    final pickedSection = editor.selectedSection;
    final pickedDock = editor.selectedDock;
    // A picked card, section or dock takes the panel from the view's
    // settings and the dashboard's.
    final unpicked = !pickedCard && pickedSection == null && pickedDock == null;
    final dashboardPanel = _dashboardSettings && unpicked;
    final viewPanel = _viewSettings && unpicked && !dashboardPanel;
    final open =
        dashboardPanel ||
        viewPanel ||
        (_settings &&
            (pickedCard || pickedSection != null || pickedDock != null));
    final dashboardNow = identical(doc, editor.doc)
        ? editor.dashboard
        : NativeDashboard.fromJson(doc, kiosk: editor.kiosk);
    final docksNow = dashboardNow.docks;
    if (_reveal) {
      _reveal = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _picked.currentContext;
        if (target == null || !target.mounted) return;
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: .4,
            // An Echo Show 5 draws the glide at a few frames a second:
            // there it jumps.
            duration: widget.manager.smallDevice
                ? Duration.zero
                : const Duration(milliseconds: 250),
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
    final glide = from != null || cardFrom != null
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 640;
        final panelWidth = narrow ? box.maxWidth : 420.0;
        // The docks take their edges first, each closing with its Add
        // card and settings buttons, and the view gets the room left.
        // The remote admin's picture draws the whole view, taller than the
        // screen, and the docks keep a screen's length.
        final shown = MediaQuery.sizeOf(context);
        final screen = screenClassOf(shown);
        final laid = Size(box.maxWidth, math.min(box.maxHeight, shown.height));
        final extra = box.maxHeight - laid.height;
        final docks = layoutDocks(
          docksNow,
          laid,
          screen,
          dockMetrics,
          dashboard: dashboardNow,
          endSlot: _dockEnd,
        ).taller(extra);
        _baseDocks = identical(docksNow, editor.dashboard.docks)
            ? docks.docks
            : layoutDocks(
                editor.dashboard.docks,
                laid,
                screen,
                dockMetrics,
                dashboard: editor.dashboard,
                endSlot: _dockEnd,
              ).taller(extra).docks;
        final free = docks.free;
        // The dashboard keeps its full width under a settings panel, so it
        // looks as it will. The panel lies over its right side, and the
        // dashboard scrolls sideways to what is under it.
        final canvasWidth = free.width;
        final viewWidth = open && !narrow
            ? box.maxWidth - panelWidth
            : box.maxWidth;
        final viewportWidth = math.max(
          0.0,
          math.min(free.right, viewWidth) - free.left,
        );
        // The footer keeps clear of the columns' Add section slots.
        final belowColumns = m.rowHeight + inset + m.sectionGap;
        // A view's own columns stay while the dashboard keeps them at this
        // width: a screen too narrow for them shows the columns the
        // dashboard falls back to, as it does out of edit mode.
        bool keeps(DashboardView v) => layoutView(v, canvasWidth, m).ownColumns;
        final layout = layoutView(
          view,
          canvasWidth,
          em,
          keepColumns: keeps(view),
          belowColumns: belowColumns,
        );
        _base = identical(view, baseView)
            ? layout
            : layoutView(
                baseView,
                canvasWidth,
                em,
                keepColumns: keeps(baseView),
                belowColumns: belowColumns,
              );
        // Room under the cards to scroll them clear of the floating bar,
        // and above them for the first sections' tabs.
        final barRoom = widget.remote ? 0.0 : 96.0;
        final lift = inset + tab;
        Rect down(Rect r) => r.shift(Offset(0, lift));
        Rect outline(Rect section) => down(section.inflate(inset));
        _lift = lift;
        final base = _base!;
        final basePlaces = identical(view, baseView)
            ? (cards: cardAtOf, slots: slotOf)
            : places(baseView);
        _baseCards = [
          for (final p in base.cards)
            if (basePlaces.cards[p.card] case final a?)
              (rect: down(p.rect), at: a),
        ];
        _landings = [
          if (base.header case final r?)
            (rect: outline(r), section: headerSection),
          for (final (i, r) in base.sections.indexed)
            (rect: outline(r), section: i),
          if (base.footer case final r?)
            (rect: outline(r), section: footerSection),
        ];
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
          Rect at(Rect r) => r.shift(Offset(free.left, free.top + top));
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
              height:
                  free.top + top + contentHeight + box.maxHeight - free.bottom,
              cards: [
                for (final p in layout.cards)
                  if (cardAtOf[p.card] case final a?)
                    (
                      rect: at(down(p.rect)),
                      at: a,
                      type: p.card.type,
                      hidden: _hiddenNow(p.card, a),
                    ),
                for (final d in docks.docks)
                  for (final c in d.cards)
                    (
                      rect: c.rect,
                      at: (
                        view: v,
                        section: dockSection(d.index),
                        card: c.card,
                      ),
                      type: d.dock.cards[c.card].type,
                      hidden: _hiddenNow(d.dock.cards[c.card], (
                        view: v,
                        section: dockSection(d.index),
                        card: c.card,
                      )),
                    ),
              ],
              addCard: [
                for (final p in layout.cards)
                  if (slotOf[p.card] case final si?)
                    (rect: at(down(p.rect)), section: si),
                for (final d in docks.docks)
                  if (d.end case final e?)
                    (
                      rect: _dockButtons(e, d.vertical).$1,
                      section: dockSection(d.index),
                    ),
              ],
              docks: [
                for (final d in docks.docks)
                  (
                    rect: d.rect,
                    settings: _dockButtons(d.end!, d.vertical).$2,
                    dock: d.index,
                    vertical: d.vertical,
                  ),
              ],
              more: [for (final d in docks.docks) ?d.more].firstOrNull,
              folded: [
                for (final i in docks.folded) (dock: i, edge: docksNow[i].edge),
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
        Rect? cardRect, dockCardRect;
        if (pickedCard && from == null && cardFrom == null) {
          for (final p in layout.cards) {
            if (cardAtOf[p.card] == selected) cardRect = down(p.rect);
          }
          for (final d in docks.docks) {
            for (final c in d.cards) {
              if ((view: v, section: dockSection(d.index), card: c.card) ==
                  selected) {
                dockCardRect = c.rect;
              }
            }
          }
        }
        // Where a card dragged between the view and a dock lands, shown
        // solid since the cards do not move to show it.
        final crossInto = crossing ? cardDrop.section : null;
        return Stack(
          key: _frame,
          children: [
            Positioned(
              key: _viewport,
              left: free.left,
              top: free.top,
              height: free.height,
              width: viewportWidth,
              child: GestureDetector(
                // A tap on the page away from the cards lets go of the pick.
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  editor.select(null);
                  setState(
                    () =>
                        _settings = _viewSettings = _dashboardSettings = false,
                  );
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
                          // Painted once and moved as a layer while it
                          // scrolls, outlines and all.
                          child: RepaintBoundary(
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
                                        key: i == pickedSection
                                            ? _picked
                                            : null,
                                        child: _SectionOutline(
                                          radius: outlineRadius,
                                          // Where the dragged section lands
                                          // shows solid.
                                          color:
                                              i == pickedSection ||
                                                  order[i] == from ||
                                                  i == crossInto
                                              ? scheme.primary
                                              : scope.theme.muted.withValues(
                                                  alpha: .55,
                                                ),
                                          solid:
                                              i == pickedSection ||
                                              order[i] == from ||
                                              i == crossInto,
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
                                            (landed != null &&
                                                    cardAtOf[p.card] ==
                                                        landed) ||
                                                (crossing &&
                                                    cardAtOf[p.card] ==
                                                        cardFrom) ||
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
                                            : _CardDrag(
                                                at: cardAtOf[p.card]!,
                                                size: p.rect.size,
                                                radius: m.radius,
                                                color: scheme.primary,
                                                onStart: _cardDragStart,
                                                onUpdate: _cardDragUpdate,
                                                onEnd: _cardDragEnd,
                                                child: _EditableCard(
                                                  key:
                                                      cardAtOf[p.card] ==
                                                          selected
                                                      ? _picked
                                                      : null,
                                                  card: p.drawn,
                                                  at: cardAtOf[p.card]!,
                                                  hidden: _hiddenNow(
                                                    p.card,
                                                    cardAtOf[p.card]!,
                                                  ),
                                                  selected:
                                                      cardAtOf[p.card] ==
                                                      selected,
                                                  scope: scope.forSection(
                                                    p.section,
                                                  ),
                                                  onTap: editor.select,
                                                ),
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
                                          -(r.width -
                                              outlineRadius -
                                              _tabWidth),
                                          tab,
                                        ),
                                        section: i,
                                        onPointerDown: (p) => _downAt = p,
                                        onDragStart: () =>
                                            _dragStart(i, _downAt),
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
                                          onMove: (dx) =>
                                              _resize(c, dx, usable),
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
            ),
            for (final d in docks.docks) ...[
              Positioned.fromRect(
                key: ValueKey('dock-outline-${d.dock.id}'),
                rect: d.rect.deflate(dockPadding(m) / 3),
                child: IgnorePointer(
                  child: _SectionOutline(
                    radius: m.radius + dockPadding(m) * 2 / 3,
                    color:
                        d.index == pickedDock ||
                            crossInto == dockSection(d.index)
                        ? scheme.primary
                        : scope.theme.muted.withValues(alpha: .55),
                    solid:
                        d.index == pickedDock ||
                        crossInto == dockSection(d.index),
                  ),
                ),
              ),
              for (final c in d.cards)
                () {
                  final at = (
                    view: v,
                    section: dockSection(d.index),
                    card: c.card,
                  );
                  final own = cardFrom != null && landed != null
                      ? cardBeforePlace(at, cardFrom, landed)
                      : at;
                  final card = d.dock.cards[c.card];
                  return AnimatedPositioned.fromRect(
                    key: ValueKey('dock-card-${own.section}-${own.card}'),
                    duration: glide,
                    curve: Curves.easeOut,
                    rect: c.rect,
                    child: Opacity(
                      opacity: at == landed || (crossing && at == cardFrom)
                          ? .35
                          : 1,
                      child: _CardDrag(
                        at: at,
                        size: c.rect.size,
                        radius: d.dock.flat ? 0 : m.radius,
                        color: scheme.primary,
                        onStart: _cardDragStart,
                        onUpdate: _cardDragUpdate,
                        onEnd: _cardDragEnd,
                        child: _EditableCard(
                          card: card,
                          at: at,
                          hidden: _hiddenNow(card, at),
                          selected: at == selected,
                          scope: dockScope.forDock(
                            d.dock,
                            vertical: d.vertical,
                          ),
                          onTap: editor.select,
                        ),
                      ),
                    ),
                  );
                }(),
              if (d.more case final r?)
                Positioned.fromRect(
                  rect: r,
                  child: DockMoreButton(
                    scope: dockScope.forDock(d.dock, vertical: d.vertical),
                    onTap: () => unawaited(_pickFolded(docks.folded, docksNow)),
                  ),
                ),
              if (d.end case final e?)
                for (final (r, icon, tip, onTap) in [
                  (
                    _dockButtons(e, d.vertical).$1,
                    Icons.add,
                    l.nativeDashboardsAddCard,
                    () => unawaited(add(section: dockSection(d.index))),
                  ),
                  (
                    _dockButtons(e, d.vertical).$2,
                    Icons.tune,
                    l.nativeDashboardsDockSettings,
                    () => _editDock(d.index),
                  ),
                ])
                  Positioned.fromRect(
                    rect: r,
                    child: _DockButton(
                      icon: icon,
                      tooltip: tip,
                      scope: scope,
                      onTap: onTap,
                    ),
                  ),
            ],
            if (dockCardRect != null)
              Positioned(
                left: (dockCardRect.right - 8 - _toolbarWidth).clamp(
                  8.0,
                  math.max(8.0, box.maxWidth - _toolbarWidth - 8),
                ),
                top: math.max(4.0, dockCardRect.top - 20),
                child: _Toolbar(tools: _cardTools(context, selected!)),
              ),
            if (!(open && narrow) && !widget.remote)
              Positioned(
                left: 0,
                width: viewWidth,
                bottom: 16 + box.maxHeight - free.bottom,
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
                        onDashboardSettings: openDashboardSettings,
                        // Under this width the bar already draws smaller
                        // than it is.
                        dashboardSettingsInMenu: viewWidth < 640,
                        onAddDock: addNewDock,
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
                child: dashboardPanel
                    ? DashboardSettingsPanel(
                        key: const ValueKey('dashboard'),
                        editor: editor,
                        onClose: () =>
                            setState(() => _dashboardSettings = false),
                        manager: widget.manager,
                      )
                    : viewPanel
                    ? ViewSettingsPanel(
                        key: ValueKey(('view', widget.view.path)),
                        editor: editor,
                        view: v,
                        onClose: () => setState(() => _viewSettings = false),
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
                    : pickedDock != null
                    ? DockSettingsPanel(
                        key: ValueKey(('dock', pickedDock)),
                        editor: editor,
                        dock: pickedDock,
                        onClose: () => setState(() => _settings = false),
                        manager: widget.manager,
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

/// The room at the end of a dock in edit mode for its Add card and
/// settings buttons, one after the other along the dock.
const _dockEnd = 88.0;

/// The Add card and the settings button in the end [e] of a dock.
(Rect, Rect) _dockButtons(Rect e, bool vertical) {
  if (vertical) {
    final h = (e.height - 8) / 2;
    return (
      Rect.fromLTWH(e.left, e.top, e.width, h),
      Rect.fromLTWH(e.left, e.bottom - h, e.width, h),
    );
  }
  final w = (e.width - 8) / 2;
  return (
    Rect.fromLTWH(e.left, e.top, w, e.height),
    Rect.fromLTWH(e.right - w, e.top, w, e.height),
  );
}

/// One of the buttons at the end of a dock in edit mode: an outline like
/// the Add card slots, with its icon.
class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.tooltip,
    required this.scope,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final CardScope scope;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final radius = BorderRadius.circular(scope.metrics.radius * .6);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: t.muted.withValues(alpha: .5), width: 1.5),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Center(child: Icon(icon, color: t.muted)),
        ),
      ),
    );
  }
}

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
    this.docks = const [],
    this.more,
    this.folded = const [],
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

  /// Each dock's band, its settings button, its place in the dashboard's
  /// docks and whether it runs down a side.
  final List<({Rect rect, Rect settings, int dock, bool vertical})> docks;

  /// The More button and the docks that do not fit behind it.
  final Rect? more;
  final List<({int dock, String edge})> folded;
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
    docks: [
      for (final d in docks)
        (
          rect: d.rect.shift(by),
          settings: d.settings.shift(by),
          dock: d.dock,
          vertical: d.vertical,
        ),
    ],
    more: more?.shift(by),
    folded: folded,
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

/// A card in edit mode that a long press lifts to drag elsewhere: a
/// tinted outline of it follows the finger. The card it is dragged from
/// is the one at [at] when the drag starts.
class _CardDrag extends StatelessWidget {
  const _CardDrag({
    required this.at,
    required this.size,
    required this.radius,
    required this.color,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.child,
  });

  final CardAt at;
  final Size size;
  final double radius;
  final Color color;
  final ValueChanged<CardAt> onStart;
  final ValueChanged<Offset> onUpdate;
  final VoidCallback onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) => LongPressDraggable<CardAt>(
    data: at,
    feedback: _SectionGhost(size: size, radius: radius, color: color),
    onDragStarted: () => onStart(at),
    onDragUpdate: (d) => onUpdate(d.globalPosition),
    onDragEnd: (_) => onEnd(),
    child: child,
  );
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
  // Its own layer: a button's ripple repaints the toolbar, not the whole
  // canvas under it, which took 21 ms a frame on an Echo Show 5. The edit
  // bar and settings panels have one too.
  Widget build(BuildContext context) => RepaintBoundary(
    child: Material(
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
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                onPressed: onTap,
                icon: Icon(icon),
              ),
          ],
        ),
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

  /// The card inside this one whose settings show, by its place in each
  /// holder on the way down: a stack's card, or a card in a stack on a
  /// tab. Empty for the card itself.
  List<int> _path = const [];

  /// The badge of a Badges card or the device of an Energy flow card
  /// whose settings show, by its place in the card's list. Null for the
  /// card.
  int? _badge;

  /// The settings of that badge or device, or null for the card's own and
  /// once the row is gone, as by Undo.
  ({List<SettingGroup> groups, String title, String back})? _row(
    BuildContext context,
  ) => switch (_badge) {
    final int badge => rowSettings(
      context,
      _card,
      badge,
      views: editor.dashboard.views,
      manager: widget.scope.manager,
    ),
    null => null,
  };

  DashboardEditor get editor => widget.editor;
  Map<String, Object?> get _picked => cardAt(editor.doc, widget.at);

  Map<String, Object?> get _card => cardInside(_picked, _path) ?? _picked;

  /// The type of the card that holds the one shown, null for the card
  /// itself.
  String? get _holder => _path.isEmpty
      ? null
      : '${cardInside(_picked, _path.sublist(0, _path.length - 1))?['type']}';

  String get _type => '${_card['type'] ?? 'tile'}';

  void _set(Map<String, Object?> next, {String? merge}) {
    final whole = cardInside(_picked, _path) == null
        ? next
        : withCardInside(_picked, _path, next);
    editor.apply(
      replaceCard(editor.doc, widget.at, whole),
      select: widget.at,
      merge: merge == null ? null : '${widget.at}:${_path.join('.')}:$merge',
    );
  }

  @override
  Widget build(BuildContext context) => _PanelShell(
    title: _row(context)?.title ?? cardTypeName(context, _type),
    onClose: widget.onClose,
    // Back from a badge to its card, and from a card inside to the card
    // that holds it.
    onBack: _badge != null
        ? () => setState(() {
            _open = _row(context)?.back ?? 'entities';
            _badge = null;
          })
        : _path.isEmpty
        ? null
        : () => setState(() {
            _path = _path.sublist(0, _path.length - 1);
            _open = 'cards';
          }),
    child: ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        // The card inside was removed meanwhile, as by Undo.
        if (cardInside(_picked, _path) == null) _path = const [];
        // The same for the badge or the device.
        final row = _row(context);
        if (row == null) _badge = null;
        final groups =
            row?.groups ??
            cardSettings(
              context,
              _card,
              h24: MediaQuery.alwaysUse24HourFormatOf(context),
              textScale:
                  heldTextScale(_picked, _path) ??
                  (widget.scope.metrics.textScale * 100).round(),
              iconScale: heldIconScale(_picked, _path) ?? 100,
              views: editor.dashboard.views,
              manager: widget.scope.manager,
              holder: _holder,
              hasHeading: swipeHasHeading(editor.doc, widget.at, _path),
            );
        // A card with no General group opens on its first.
        final open = _open == 'general' && groups.first.key != 'general'
            ? groups.first.key
            : _open;
        return _SchemaGroups(
          // A badge's rows are not the card's, nor another badge's.
          key: ValueKey('${_path.join('.')}:$_badge'),
          groups: groups,
          open: open,
          onToggle: (key) => setState(() => _open = _open == key ? '' : key),
          manager: widget.scope.manager,
          onChanged: (row, value, merge) =>
              _set(row.apply!(value), merge: merge ? row.id : null),
          onOpenCard: (i) => setState(() {
            _path = [..._path, i];
            _open = 'general';
          }),
          onOpenRow: (i) => setState(() {
            _badge = i;
            _open = 'general';
          }),
        );
      },
    ),
  );
}

/// The groups of a settings description, one open at a time, each row
/// drawn with the panel's own controls.
class _SchemaGroups extends StatelessWidget {
  const _SchemaGroups({
    super.key,
    required this.groups,
    required this.open,
    required this.onToggle,
    required this.manager,
    required this.onChanged,
    this.trailing = const [],
    this.onOpenCard,
    this.onOpenRow,
  });

  final List<SettingGroup> groups;
  final String open;
  final ValueChanged<String> onToggle;
  final NativeDashboardManager manager;
  final void Function(SettingRow row, Object? value, bool merge) onChanged;

  /// Opens one of a stack's cards, by its place in the stack.
  final ValueChanged<int>? onOpenCard;

  /// Opens the settings of one entity of an `entities` row that [opens]
  /// them, such as a badge, by its place in the list.
  final ValueChanged<int>? onOpenRow;

  /// What follows the groups, such as a section's Duplicate and Remove.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
    children: [
      for (final g in groups)
        _Group(
          title: g.title,
          open: open == g.key,
          onToggle: () => onToggle(g.key),
          rows: () => _rows(context, g.rows),
        ),
      ...trailing,
    ],
  );

  /// The rows, each row's own rows (its [SettingRow.parent]) indented
  /// under it behind a rule, so a feature's Style and Modes read as part
  /// of its switch.
  List<Widget> _rows(BuildContext context, List<SettingRow> rows) {
    final ids = {for (final r in rows) r.id};
    final rule = Theme.of(context).colorScheme.primary.withValues(alpha: .35);
    Widget one(SettingRow row) => _SchemaRow(
      key: ValueKey(row.id),
      row: row,
      manager: manager,
      onChanged: (value, {merge = false}) => onChanged(row, value, merge),
      onOpenCard: onOpenCard,
      onOpenRow: onOpenRow,
    );
    return [
      for (final row in rows)
        if (row.parent == null || !ids.contains(row.parent)) ...[
          one(row),
          if (rows.where((r) => r.parent == row.id).toList() case final own
              when own.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 4, bottom: 8),
              padding: const EdgeInsets.only(left: 14),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: rule, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final r in own) one(r)],
              ),
            ),
        ],
    ];
  }
}

/// A JSON object typed in, such as an action's data. Only a whole object
/// is sent, or null once the field is empty. Until then it says what is
/// wrong under the field.
class _JsonField extends StatefulWidget {
  const _JsonField({
    required this.value,
    required this.onChanged,
    this.placeholder,
  });

  final Map? value;
  final String? placeholder;
  final ValueChanged<Map<String, Object?>?> onChanged;

  @override
  State<_JsonField> createState() => _JsonFieldState();
}

class _JsonFieldState extends State<_JsonField> {
  late final _text = TextEditingController(
    text: widget.value == null ? '' : jsonEncode(widget.value),
  );
  bool _bad = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _typed(String v) {
    Map<String, Object?>? parsed;
    var bad = false;
    if (v.trim().isNotEmpty) {
      try {
        final o = jsonDecode(v);
        if (o is Map) {
          parsed = o.cast<String, Object?>();
        } else {
          bad = true;
        }
      } catch (_) {
        bad = true;
      }
    }
    if (bad != _bad) setState(() => _bad = bad);
    if (!bad) widget.onChanged(parsed);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    minLines: 1,
    maxLines: 4,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: TextInputType.multiline,
    style: const TextStyle(fontFamily: 'monospace'),
    decoration: InputDecoration(
      hintText: widget.placeholder,
      errorText: _bad ? l10n(context).nativeDashboardsActionDataInvalid : null,
    ),
    onChanged: _typed,
  );
}

/// The control for a card's Kiosk Satellite action: what it does, opening
/// the Gestures action chooser. Set by the kiosk screen, which has the app
/// the chooser needs.
Widget Function(
  BuildContext context,
  Map<String, Object?> value,
  ValueChanged<Map<String, Object?>> onPick,
)?
kioskActionField;

/// One row of a settings description, as the kiosk's panels draw it.
class _SchemaRow extends StatefulWidget {
  const _SchemaRow({
    super.key,
    required this.row,
    required this.manager,
    required this.onChanged,
    this.onOpenCard,
    this.onOpenRow,
  });

  final SettingRow row;
  final NativeDashboardManager manager;
  final void Function(Object? value, {bool merge}) onChanged;
  final ValueChanged<int>? onOpenCard;
  final ValueChanged<int>? onOpenRow;

  @override
  State<_SchemaRow> createState() => _SchemaRowState();
}

class _SchemaRowState extends State<_SchemaRow> {
  // A text row keeps its field while typing.
  late final _text = TextEditingController(text: '${widget.row.value ?? ''}');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Several entities at once for a list such as a Glance card's: the
  /// picks in the order they were checked.
  Future<List<String>> _pickMany() async {
    final row = widget.row;
    final picked = await showItemMultiPicker(
      context,
      title: row.title,
      spec: entitySpec(
        context,
        widget.manager.commands,
        domains: row.domains ?? const [],
      ),
    );
    if (picked == null || !mounted) return const [];
    return picked;
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final row = widget.row;
    void changed(Object? v) => widget.onChanged(v);
    final options = row.options;
    switch (row.kind) {
      case 'text':
        return _Row(
          title: row.title,
          child: TextField(
            controller: _text,
            decoration: InputDecoration(hintText: row.placeholder),
            onChanged: (v) => widget.onChanged(v, merge: row.merge),
          ),
        );
      // A Home Assistant template: several lines in a typewriter face,
      // with no autocorrect to change its words.
      case 'template':
        return _Row(
          title: row.title,
          child: TextField(
            controller: _text,
            minLines: 1,
            maxLines: 8,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.multiline,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            decoration: InputDecoration(hintText: row.placeholder),
            onChanged: (v) => widget.onChanged(v, merge: row.merge),
          ),
        );
      case 'entity':
        return KioskEntityField(
          title: row.title,
          manager: widget.manager,
          value: row.value as String?,
          kiosks: row.kiosks,
          domains: row.domains ?? const [],
          placeholder: row.placeholder,
          allowClear: row.allowClear,
          pinned: row.pinned,
          onChanged: changed,
          row: (trailing, child) =>
              _Row(title: row.title, trailing: trailing, child: child),
        );
      case 'service':
        // Home Assistant's own actions, under their integrations.
        final spec = serviceSpec(context, widget.manager.commands, all: true);
        return _Row(
          title: row.title,
          child: PickFieldBox(
            spec: spec,
            value: row.value as String? ?? '',
            placeholder: row.placeholder,
            onTap: () async {
              final picked = await showItemPicker(
                context,
                title: row.title,
                spec: spec,
                selected: '${row.value ?? ''}'.isEmpty ? null : '${row.value}',
              );
              if (picked?.id != null && mounted) changed(picked!.id);
            },
          ),
        );
      case 'kioskAction':
        final value = row.value is Map
            ? (row.value as Map).cast<String, Object?>()
            : const <String, Object?>{};
        return _Row(
          title: row.title,
          child:
              kioskActionField?.call(context, value, changed) ??
              const SizedBox.shrink(),
        );
      case 'json':
        return _Row(
          title: row.title,
          child: _JsonField(
            value: row.value is Map ? row.value as Map : null,
            placeholder: row.placeholder,
            onChanged: (v) => widget.onChanged(v, merge: row.merge),
          ),
        );
      case 'choice':
        return _Row(
          title: row.title,
          child: _Choice<String>(
            value: '${row.value}',
            options: options,
            onChanged: changed,
          ),
        );
      case 'select':
        return _Row(
          title: row.title,
          child: KsDropdown<String>(
            expand: true,
            value: '${row.value}',
            items: [
              for (final (v, label) in options)
                DropdownMenuItem(value: v, child: Text(label)),
            ],
            onChanged: changed,
          ),
        );
      case 'switch':
        return _SwitchRow(
          title: row.title,
          value: row.value == true,
          onChanged: changed,
        );
      case 'step':
        return StepRow(
          title: row.title,
          value: row.value as int,
          shown: row.shown,
          min: row.least,
          max: row.most,
          step: row.step,
          onChanged: changed,
        );
      case 'icon':
        return IconField(
          value: row.value as String?,
          placeholder: row.placeholder,
          onChanged: changed,
        );
      case 'color':
        return IconColorField(
          value: row.value as String?,
          title: row.title,
          onChanged: changed,
        );
      case 'gradient':
        return GradientField(
          value: '${row.value ?? defaultGradient}',
          dark: row.dark,
          onChanged: (v, {merge = false}) => widget.onChanged(v, merge: merge),
        );
      case 'chips':
        final on = {...(row.value as List? ?? const []).map((e) => '$e')};
        return _Row(
          title: row.title,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, label) in options)
                FilterChip(
                  label: Text(label),
                  selected: on.contains(key),
                  onSelected: (yes) => changed([
                    for (final (k, _) in options)
                      if (k == key ? yes : on.contains(k)) k,
                  ]),
                ),
            ],
          ),
        );
      case 'buttons':
        return _NavButtons(
          row: row,
          manager: widget.manager,
          onChanged: changed,
        );
      case 'views':
        return _ViewOrder(row: row, onChanged: changed);
      case 'cards':
        return _StackCards(
          row: row,
          onChanged: changed,
          onOpen: widget.onOpenCard,
        );
      case 'thresholds':
        return _Row(
          title: row.title,
          child: _Thresholds(row: row, onChanged: changed),
        );
      case 'entities':
        // An Entities card's rows or a Mini graph's lines, each with a
        // remove button, a graph's with its color, and Add entity.
        final list = [
          for (final e in row.value as List? ?? const [])
            (e as Map).cast<String, Object?>(),
        ];
        final scheme = Theme.of(context).colorScheme;
        bool perKiosk(Map<String, Object?> e) =>
            kioskEntitiesOf(e, 'entity') != null;
        String entityOf(Map<String, Object?> e) =>
            entryEntity(e, widget.manager.shownKiosk);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Dragged by the handle into another place, as the
            // Navigation card's buttons are.
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              // The index arrives adjusted for the removal.
              onReorderItem: (from, to) {
                final next = [...list];
                next.insert(to, next.removeAt(from));
                changed(next);
              },
              children: [
                for (final (i, e) in list.indexed)
                  InkWell(
                    key: ValueKey(i),
                    borderRadius: BorderRadius.circular(12),
                    // A tap renames it, and gives it an icon and color, or
                    // opens its own settings, as a badge's.
                    onTap: () async {
                      final open = widget.onOpenRow;
                      if (row.opens && open != null) return open(i);
                      final next = await showDialog<Map<String, Object?>>(
                        context: context,
                        builder: (_) => _EntityRowDialog(
                          entry: e,
                          manager: widget.manager,
                          title: l.settingScreensaverCelestialEntityTitle,
                          domains: row.domains ?? const [],
                          own: _entityName(row, '${e['entity']}'),
                          icons: row.rowIcons,
                          colors: row.colors && row.rowIcons,
                          names: row.rowNames,
                        ),
                      );
                      if (next == null) return;
                      changed([
                        for (final (j, x) in list.indexed) j == i ? next : x,
                      ]);
                    },
                    child: _Row(
                      // Its name, its own or the entity's, over its id.
                      title:
                          e['name'] as String? ?? _entityName(row, entityOf(e)),
                      subtitle: perKiosk(e)
                          ? l.nativeDashboardsPerKiosk
                          : (e['name'] as String? ??
                                    _entityName(row, '${e['entity']}')) ==
                                '${e['entity']}'
                          ? null
                          : '${e['entity']}',
                      subtitleIcon: perKiosk(e) ? Icons.devices : null,
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ReorderableDragStartListener(
                            index: i,
                            child: Icon(
                              Icons.drag_indicator,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (row.colors) ...[
                            const SizedBox(width: 8),
                            _RowColor(
                              value: e['color'] as String?,
                              onChanged: (color) => changed([
                                for (final (j, x) in list.indexed)
                                  j == i ? withField(x, 'color', color) : x,
                              ]),
                            ),
                          ],
                        ],
                      ),
                      trailing: IconButton(
                        tooltip: l.commonRemove,
                        icon: const Icon(Icons.close),
                        onPressed: () => changed([...list]..removeAt(i)),
                      ),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                // Several at once, added in the order they were checked.
                // Those already in the list keep their place and their
                // own name, icon and color.
                onPressed: () async {
                  final have = {for (final e in list) e['entity']};
                  final ids = [
                    for (final id in await _pickMany())
                      if (id.isNotEmpty && !have.contains(id)) id,
                  ];
                  if (ids.isNotEmpty) {
                    changed([
                      ...list,
                      for (final id in ids) {'entity': id},
                    ]);
                  }
                },
                icon: const Icon(Icons.add),
                label: Text(l.nativeDashboardsAddEntity),
              ),
            ),
          ],
        );
      // A plugin card's rows of its own fields, drawn and edited as a
      // plugin's own list setting is.
      case 'list':
        final spec = row.list;
        if (spec == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PluginListSetting(
            setting: spec,
            rows: [
              if (row.value case final List list) ...list.whereType<Map>(),
            ],
            services: PluginFieldServices(commands: widget.manager.commands),
            enabled: true,
            onChanged: changed,
          ),
        );
      case 'visibility':
        return VisibilityRows(
          conditions: row.value,
          manager: widget.manager,
          onChanged: (list, {merge}) =>
              widget.onChanged(list, merge: merge != null),
        );
      case 'color_rules':
        return _ColorRules(
          row: row,
          manager: widget.manager,
          onChanged: widget.onChanged,
        );
      case 'columns':
        final pct = [for (final v in row.value as List) (v as num).toInt()];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _columnWidthRows(
            context,
            shares: [for (final v in pct) v / 100],
            onChanged: (widths) => changed(widths ?? const <int>[]),
          ),
        );
      case 'note':
        return Text(
          row.title,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        );
    }
    return const SizedBox.shrink();
  }
}

/// An `entities` row's name for [id], from the names the kiosk sent with
/// it, else the id.
String _entityName(SettingRow row, String id) {
  for (final (v, name) in row.options) {
    if (v == id) return name;
  }
  return id;
}

/// A settings panel beside the dashboard: its title and close button over
/// a scrolling body.
class _PanelShell extends StatelessWidget {
  const _PanelShell({
    required this.title,
    required this.onClose,
    required this.child,
    this.onBack,
  });

  final String title;
  final VoidCallback onClose;
  final Widget child;

  /// Back to the panel this one opened from, as a stack's from one of its
  /// cards. No back button without it.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Material(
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
                    if (onBack != null)
                      IconButton(
                        tooltip: l.commonBack,
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back),
                      ),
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
  const _Row({
    required this.title,
    this.child,
    this.trailing,
    this.leading,
    this.subtitle,
    this.subtitleIcon,
  });

  final String title;

  /// A second, smaller line under the title, such as an entity's id, with
  /// [subtitleIcon] before it.
  final String? subtitle;
  final IconData? subtitleIcon;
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
                  child: subtitle == null
                      ? Text(
                          title,
                          style: style,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: style,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Row(
                              children: [
                                if (subtitleIcon != null) ...[
                                  Icon(
                                    subtitleIcon,
                                    size: 15,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 12.5,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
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

/// A number with a step down and a step up beside its title. A tap on the
/// number types it in place: Done or a tap anywhere else sets it, held to
/// [min] and [max], and anything but a number leaves the value as it was.
class StepRow extends StatefulWidget {
  const StepRow({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.shown,
    this.step = 1,
    this.wrap = false,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// Whether a step past [max] goes on from [min] and the other way, as an
  /// angle does.
  final bool wrap;

  /// The value as shown, when not the number itself.
  final String? shown;

  /// How far a press moves the value.
  final int step;

  @override
  State<StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<StepRow> {
  final _field = TextEditingController();
  final _focus = FocusNode();

  // Whether the number is being typed.
  bool _typing = false;

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  // The field in place of the number, with the number selected so the
  // first key replaces it.
  void _type() {
    final text = '${widget.value}';
    _field.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() => _typing = true);
    _focus.requestFocus();
  }

  void _done() {
    if (!_typing) return;
    final typed = int.tryParse(_field.text.trim());
    setState(() => _typing = false);
    if (typed == null) return;
    final next = typed.clamp(widget.min, widget.max);
    if (next != widget.value) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final min = widget.min, max = widget.max, step = widget.step;
    int moved(int by) => widget.wrap
        ? min + (value + by - min) % (max - min + 1)
        : (value + by).clamp(min, max);
    const style = TextStyle(fontWeight: FontWeight.w600);
    return _Row(
      title: widget.title,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: widget.wrap || value > min
                ? () => widget.onChanged(moved(-step))
                : null,
            icon: const Icon(Icons.remove),
          ),
          _typing
              ? SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _field,
                    focusNode: _focus,
                    textAlign: TextAlign.center,
                    style: style,
                    keyboardType: TextInputType.numberWithOptions(
                      signed: min < 0,
                    ),
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(min < 0 ? r'^-?\d*' : r'\d'),
                      ),
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                    onSubmitted: (_) => _done(),
                    onTapOutside: (_) => _done(),
                  ),
                )
              : InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: min < max ? _type : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 52,
                      minHeight: 40,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Center(
                        child: Text(
                          widget.shown ?? '$value',
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                      ),
                    ),
                  ),
                ),
          IconButton(
            onPressed: widget.wrap || value < max
                ? () => widget.onChanged(moved(step))
                : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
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

/// The settings of the dock at [dock]: its edge, its size and its
/// visibility, with Move earlier, Move later and Remove. Each change goes
/// to the working copy at once.
class DockSettingsPanel extends StatefulWidget {
  const DockSettingsPanel({
    super.key,
    required this.editor,
    required this.dock,
    required this.onClose,
    required this.manager,
  });

  final DashboardEditor editor;
  final int dock;
  final VoidCallback onClose;
  final NativeDashboardManager manager;

  @override
  State<DockSettingsPanel> createState() => _DockSettingsPanelState();
}

class _DockSettingsPanelState extends State<DockSettingsPanel> {
  /// The open group.
  String _open = 'general';

  DashboardEditor get editor => widget.editor;
  int get dock => widget.dock;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final screen = screenClassOf(MediaQuery.sizeOf(context));
    return _PanelShell(
      title: l.nativeDashboardsDock,
      onClose: widget.onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final docks = editor.dashboard.docks;
          if (dock >= docks.length) return const SizedBox.shrink();
          final rooms = dockRooms(
            docks,
            dock,
            MediaQuery.sizeOf(context),
            screen,
            DashboardMetrics.of(screen),
          );
          return _SchemaGroups(
            groups: dockSettings(
              context,
              dockAt(editor.doc, dock),
              screen,
              edges: (side) => rooms.margin(side).round(),
              cardGap: rooms.cardGap.round(),
            ),
            open: _open,
            onToggle: (key) => setState(() => _open = _open == key ? '' : key),
            manager: widget.manager,
            onChanged: (row, value, merge) => editor.apply(
              replaceDock(editor.doc, dock, row.apply!(value)),
              dock: dock,
              merge: merge ? 'dock$dock:${row.id}' : null,
            ),
            trailing: [
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  OutlinedButton.icon(
                    onPressed: dock == 0
                        ? null
                        : () {
                            final moved = moveDock(editor.doc, dock, -1);
                            if (moved != null) {
                              editor.apply(moved.doc, dock: moved.dock);
                            }
                          },
                    icon: const Icon(Icons.arrow_upward),
                    label: Text(l.nativeDashboardsMoveEarlier),
                  ),
                  OutlinedButton.icon(
                    onPressed: dock >= docks.length - 1
                        ? null
                        : () {
                            final moved = moveDock(editor.doc, dock, 1);
                            if (moved != null) {
                              editor.apply(moved.doc, dock: moved.dock);
                            }
                          },
                    icon: const Icon(Icons.arrow_downward),
                    label: Text(l.nativeDashboardsMoveLater),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                    ),
                    onPressed: () async {
                      final sure = await showConfirmDialog(
                        context,
                        title: l.nativeDashboardsRemoveDockTitle,
                        message: l.nativeDashboardsRemoveDockMessage,
                        confirmLabel: l.commonRemove,
                        destructive: true,
                      );
                      if (!sure) return;
                      editor.apply(removeDock(editor.doc, dock));
                      widget.onClose();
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
          final raw = views[view].sections[section].raw;
          return _SchemaGroups(
            groups: sectionSettings(
              context,
              views[view],
              raw,
              cardGap: DashboardMetrics.of(
                screenClassOf(MediaQuery.sizeOf(context)),
              ).forView(editor.dashboard, views[view]).cardGap.round(),
            ),
            open: _open,
            onToggle: (key) => setState(() => _open = _open == key ? '' : key),
            manager: widget.manager,
            onChanged: (row, value, merge) => editor.apply(
              replaceSection(editor.doc, view, section, row.apply!(value)),
              section: section,
              merge: merge ? 'section$view/$section:${row.id}' : null,
            ),
            trailing: [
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

/// The settings of the dashboard itself: the order of its views and the
/// view it goes back to when no one uses it. Each change goes to the
/// working copy at once.
class DashboardSettingsPanel extends StatefulWidget {
  const DashboardSettingsPanel({
    super.key,
    required this.editor,
    required this.onClose,
    required this.manager,
  });

  final DashboardEditor editor;
  final VoidCallback onClose;
  final NativeDashboardManager manager;

  @override
  State<DashboardSettingsPanel> createState() => _DashboardSettingsPanelState();
}

class _DashboardSettingsPanelState extends State<DashboardSettingsPanel> {
  DashboardEditor get editor => widget.editor;

  /// The open group: the first one the dashboard has.
  late String _open = editor.dashboard.views.length > 1
      ? 'order'
      : 'idle_return';

  @override
  Widget build(BuildContext context) {
    final m = DashboardMetrics.of(screenClassOf(MediaQuery.sizeOf(context)));
    return _PanelShell(
      title: l10n(context).nativeDashboardsDashboardSettings,
      onClose: widget.onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) => _SchemaGroups(
          groups: dashboardSettings(
            context,
            editor.dashboard,
            cardGap: m.cardGap.round(),
            sectionGap: m.columnGap.round(),
            gradientDark: gradientsDark(
              context,
              widget.manager.skinOf(editor.dashboard),
            ),
          ),
          open: _open,
          onToggle: (key) => setState(() => _open = _open == key ? '' : key),
          manager: widget.manager,
          onChanged: (row, value, merge) => editor.apply(
            row.applyDoc!(editor.doc, value),
            merge: merge ? 'dashboard:${row.id}' : null,
          ),
        ),
      ),
    );
  }
}

/// The settings of the view at [view]: its name, icon and how many
/// sections it lays side by side at most, its column widths, and Remove at
/// the end when there are other views. Each change goes to the working
/// copy at once.
class ViewSettingsPanel extends StatefulWidget {
  const ViewSettingsPanel({
    super.key,
    required this.editor,
    required this.view,
    required this.onClose,
    required this.onRemove,
    required this.manager,
  });

  final DashboardEditor editor;
  final int view;
  final VoidCallback onClose;
  final VoidCallback onRemove;
  final NativeDashboardManager manager;

  @override
  State<ViewSettingsPanel> createState() => _ViewSettingsPanelState();
}

class _ViewSettingsPanelState extends State<ViewSettingsPanel> {
  DashboardEditor get editor => widget.editor;

  /// The open group.
  String _open = 'general';

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final m = DashboardMetrics.of(screenClassOf(MediaQuery.sizeOf(context)));
    return _PanelShell(
      title: l.nativeDashboardsViewSettings,
      onClose: widget.onClose,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final views = editor.dashboard.views;
          if (widget.view >= views.length) return const SizedBox.shrink();
          final view = views[widget.view];
          return _SchemaGroups(
            groups: viewSettings(
              context,
              view,
              edges: (side) => m.edge(view, side).round(),
              cardGap: m.forView(editor.dashboard, null).cardGap.round(),
              sectionGap: m.forView(editor.dashboard, null).columnGap.round(),
              uiScale: (widget.manager.uiScale.value * 100).round(),
              textScale: (widget.manager.textScale.value * 100).round(),
              gradientDark: gradientsDark(
                context,
                widget.manager.skinOf(editor.dashboard),
              ),
            ),
            open: _open,
            onToggle: (key) => setState(() => _open = _open == key ? '' : key),
            manager: widget.manager,
            onChanged: (row, value, merge) => editor.apply(
              replaceView(editor.doc, widget.view, row.apply!(value)),
              merge: merge ? 'view${widget.view}:${row.id}' : null,
            ),
            trailing: [
              // Removing a view only means something beside other views.
              if (views.length > 1) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                    ),
                    onPressed: widget.onRemove,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l.commonRemove),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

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

/// A stack's cards, each named by its kind and what it shows: dragged by
/// the handle into another place, a tap to open its settings, a remove
/// button, then Add card.
class _StackCards extends StatelessWidget {
  const _StackCards({required this.row, required this.onChanged, this.onOpen});

  final SettingRow row;
  final ValueChanged<Object?> onChanged;
  final ValueChanged<int>? onOpen;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final list = [
      for (final c in row.value as List? ?? const [])
        (c as Map).cast<String, Object?>(),
    ];
    final labels = {for (final (k, v) in row.options) k: v};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          // The index arrives adjusted for the removal.
          onReorderItem: (from, to) {
            final next = [...list];
            next.insert(to, next.removeAt(from));
            onChanged(next);
          },
          children: [
            for (final (i, c) in list.indexed)
              Material(
                key: ValueKey(i),
                color: Colors.transparent,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: onOpen == null ? null : () => onOpen!(i),
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: Icon(
                          Icons.drag_indicator,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      MdiIcon(
                        name: _cardTypeIcon('${c['type'] ?? 'tile'}'),
                        size: 22,
                        color: scheme.onSurface,
                        fallback: Icons.dashboard_outlined,
                      ),
                    ],
                  ),
                  title: Text(
                    labels['$i'] ?? '${c['type']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: l.commonRemove,
                    icon: const Icon(Icons.close),
                    onPressed: () => onChanged([...list]..removeAt(i)),
                  ),
                ),
              ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () async {
              final type = await showCardPicker(context, inside: row.holder);
              if (type == null) return;
              onChanged([...list, newCard(type)]);
            },
            icon: const Icon(Icons.add),
            label: Text(l.nativeDashboardsAddCard),
          ),
        ),
      ],
    );
  }
}

/// A Mini graph's colors by value: each a color and the value it starts
/// at, with a remove button, then Add color. The value is typed in.
class _Thresholds extends StatelessWidget {
  const _Thresholds({required this.row, required this.onChanged});

  final SettingRow row;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final list = [
      for (final th in row.value as List? ?? const [])
        (th as Map).cast<String, Object?>(),
    ];
    String text(Object? v) => switch (v) {
      final num n when n == n.roundToDouble() => '${n.round()}',
      final num n => '$n',
      _ => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, th) in list.indexed)
          Padding(
            key: ValueKey(i),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                _RowColor(
                  value: th['color'] as String?,
                  onChanged: (c) => onChanged([
                    for (final (j, x) in list.indexed)
                      j == i ? withField(x, 'color', c) : x,
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    initialValue: text(th['value']),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(isDense: true),
                    onChanged: (v) {
                      final n = num.tryParse(v.trim());
                      if (n == null) return;
                      onChanged([
                        for (final (j, x) in list.indexed)
                          j == i ? withField(x, 'value', n) : x,
                      ]);
                    },
                  ),
                ),
                IconButton(
                  tooltip: l.commonRemove,
                  icon: const Icon(Icons.close),
                  onPressed: () => onChanged([...list]..removeAt(i)),
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () {
              // The next color starts above the highest so far.
              final top = list
                  .map((th) => th['value'])
                  .whereType<num>()
                  .fold<num>(0, (a, b) => b > a ? b : a);
              onChanged([
                ...list,
                {'value': list.isEmpty ? 0 : top + 1, 'color': '#3498db'},
              ]);
            },
            icon: const Icon(Icons.add),
            label: Text(l.nativeDashboardsAddColor),
          ),
        ),
      ],
    );
  }
}

/// A card's colors by state: each a box with the colors it gives, of the
/// row's [SettingRow.options], over the conditions it shows under, then
/// Add color. The first whose conditions are met gives the card each
/// color. Where the options have `icon` a box has an icon to give too, and
/// the row is the card's colors and icons by state.
class _ColorRules extends StatelessWidget {
  const _ColorRules({
    required this.row,
    required this.manager,
    required this.onChanged,
  });

  final SettingRow row;
  final NativeDashboardManager manager;
  final void Function(Object? value, {bool merge}) onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final rules = [
      for (final r in row.value as List? ?? const [])
        (r as Map).cast<String, Object?>(),
    ];
    final icons = rulesGiveIcon(row.options);
    void write(int i, Map<String, Object?> rule, {bool merge = false}) =>
        onChanged([
          for (final (j, x) in rules.indexed) j == i ? rule : x,
        ], merge: merge);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            icons
                ? l.nativeDashboardsColorIconRulesHint
                : l.nativeDashboardsColorRulesHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final (i, rule) in rules.indexed)
          Container(
            // New boxes when a rule comes or goes, so the fields of the
            // ones after it start from their own conditions.
            key: ValueKey((rules.length, i)),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: IconButton(
                    tooltip: l.commonRemove,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => onChanged([...rules]..removeAt(i)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: () {
                    final flash = switch (rule['flash']) {
                      'pulse' || 'blink' => rule['flash'] as String,
                      _ => '',
                    };
                    final customMs = switch (rule['flash_speed']) {
                      final num n when n.isFinite => n.round().clamp(
                        minFlashPeriodMs,
                        maxFlashPeriodMs,
                      ),
                      final String s => int.tryParse(
                        s.trim(),
                      )?.clamp(minFlashPeriodMs, maxFlashPeriodMs),
                      _ => null,
                    };
                    final speedValue = switch (rule['flash_speed']) {
                      'slow' || 'fast' => rule['flash_speed'] as String,
                      _
                          when customMs != null &&
                              customMs != normalFlashPeriodMs =>
                        '$customMs',
                      _ => 'normal',
                    };
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (key, title) in row.options)
                          if (key == 'icon')
                            IconField(
                              value: textOf(rule[key]),
                              placeholder: l.fleetDefault,
                              onChanged: (v) =>
                                  write(i, withField(rule, key, v)),
                            )
                          else
                            IconColorField(
                              value: rule[key] as String?,
                              title: title,
                              onChanged: (c) =>
                                  write(i, withField(rule, key, c)),
                            ),
                        _Row(
                          title: l.nativeDashboardsFlash,
                          child: KsDropdown<String>(
                            expand: true,
                            value: flash,
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(l.screensaverOff),
                              ),
                              DropdownMenuItem(
                                value: 'pulse',
                                child: Text(l.nativeDashboardsFlashPulse),
                              ),
                              DropdownMenuItem(
                                value: 'blink',
                                child: Text(l.nativeDashboardsFlashBlink),
                              ),
                            ],
                            onChanged: (v) => write(
                              i,
                              v == null || v.isEmpty
                                  ? withField(
                                      withField(rule, 'flash', null),
                                      'flash_speed',
                                      null,
                                    )
                                  : withField(rule, 'flash', v),
                            ),
                          ),
                        ),
                        if (flash.isNotEmpty)
                          _Row(
                            title: l.nativeDashboardsFlashSpeed,
                            child: KsDropdown<String>(
                              expand: true,
                              value: speedValue,
                              items: [
                                DropdownMenuItem(
                                  value: 'slow',
                                  child: Text(l.nativeDashboardsFlashSlow),
                                ),
                                DropdownMenuItem(
                                  value: 'normal',
                                  child: Text(l.nativeDashboardsFlashNormal),
                                ),
                                DropdownMenuItem(
                                  value: 'fast',
                                  child: Text(l.nativeDashboardsFlashFast),
                                ),
                                if (!const {
                                  'slow',
                                  'normal',
                                  'fast',
                                }.contains(speedValue))
                                  DropdownMenuItem(
                                    value: speedValue,
                                    child: Text('$speedValue ms'),
                                  ),
                              ],
                              onChanged: (v) => write(
                                i,
                                withField(
                                  rule,
                                  'flash_speed',
                                  normalizeFlashSpeed(v),
                                ),
                              ),
                            ),
                          ),
                        VisibilityRows(
                          conditions: rule['conditions'],
                          manager: manager,
                          hint: false,
                          // The entity they are about where they name none.
                          subject: row.shown,
                          ownEntity: row.placeholder,
                          onChanged: (list, {merge}) => write(
                            i,
                            withField(rule, 'conditions', list),
                            merge: merge != null,
                          ),
                        ),
                      ],
                    );
                  }(),
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            // The schema starts it under the state the entity has now.
            onPressed: () => onChanged([
              ...rules,
              {
                'conditions': [
                  {'condition': 'state'},
                ],
              },
            ]),
            icon: const Icon(Icons.add),
            label: Text(
              icons
                  ? l.nativeDashboardsAddColorOrIcon
                  : l.nativeDashboardsAddColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// The views of a dashboard in the order of their tabs, each with its icon
/// and name, dragged by the handle into another place. The view whose
/// settings are open is marked.
class _ViewOrder extends StatelessWidget {
  const _ViewOrder({required this.row, required this.onChanged});

  final SettingRow row;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = [
      for (final v in row.value as List? ?? const [])
        (v as Map).cast<String, Object?>(),
    ];
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      // The index arrives adjusted for the removal.
      onReorderItem: (from, to) {
        final next = [...list];
        next.insert(to, next.removeAt(from));
        onChanged(next);
      },
      children: [
        for (final (i, v) in list.indexed)
          Material(
            key: ValueKey(v['path']),
            color: v['path'] == row.shown
                ? scheme.secondaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: Icon(
                      Icons.drag_indicator,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  MdiIcon(
                    name: '${v['icon'] ?? 'mdi:view-dashboard-outline'}',
                    size: 22,
                    color: scheme.onSurface,
                    fallback: Icons.dashboard_outlined,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${v['title'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: v['path'] == row.shown
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A Navigation card's buttons: each with its icon in its color, its name
/// and where it goes, dragged by its handle to reorder, a tap to edit it
/// and a remove button, then Add button and, for buttons of its own, Use
/// the dashboard's views.
class _NavButtons extends StatelessWidget {
  const _NavButtons({
    required this.row,
    required this.manager,
    required this.onChanged,
  });

  final SettingRow row;
  final NativeDashboardManager manager;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final list = [
      for (final b in row.value as List? ?? const [])
        (b as Map).cast<String, Object?>(),
    ];
    String where(Map<String, Object?> b) {
      final path = '${b['navigation_path'] ?? ''}';
      for (final (v, title) in row.options) {
        if (v == path) return title;
      }
      return path;
    }

    Future<void> edit(int? i) async {
      final next = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _NavButtonDialog(
          button: i == null ? const {} : list[i],
          views: row.options,
          manager: manager,
        ),
      );
      if (next == null) return;
      onChanged(
        i == null
            ? [...list, next]
            : [for (final (j, b) in list.indexed) j == i ? next : b],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          // newIndex is already adjusted for the removal.
          onReorderItem: (from, to) {
            final next = [...list];
            next.insert(to, next.removeAt(from));
            onChanged(next);
          },
          children: [
            for (final (i, b) in list.indexed)
              Material(
                key: ValueKey(i),
                color: Colors.transparent,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => unawaited(edit(i)),
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: Icon(
                          Icons.drag_indicator,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      MdiIcon(
                        name: '${b['icon'] ?? 'mdi:circle-outline'}',
                        size: 24,
                        color:
                            settingColor(b['icon_color']) ?? scheme.onSurface,
                        fallback: Icons.circle_outlined,
                      ),
                    ],
                  ),
                  title: Text(
                    '${b['name'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    where(b),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: l.commonRemove,
                    icon: const Icon(Icons.close),
                    onPressed: () => onChanged([...list]..removeAt(i)),
                  ),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => unawaited(edit(null)),
              icon: const Icon(Icons.add),
              label: Text(l.nativeDashboardsAddButton),
            ),
            if (row.allowClear)
              TextButton.icon(
                onPressed: () => onChanged(null),
                icon: const Icon(Icons.restart_alt),
                label: Text(l.nativeDashboardsUseViews),
              ),
          ],
        ),
      ],
    );
  }
}

/// Edits one entity of a card's list: the name it shows in place of the
/// entity's own ([own], the field's hint), and where the card has them its
/// icon and icon color. Other keys of the entry, such as a tap action, stay.
class _EntityRowDialog extends StatefulWidget {
  const _EntityRowDialog({
    required this.entry,
    required this.manager,
    required this.title,
    required this.domains,
    required this.own,
    required this.icons,
    required this.colors,
    this.names = false,
  });

  final Map<String, Object?> entry;
  final NativeDashboardManager manager;

  /// The title of its Entity setting and the domains it offers.
  final String title;
  final List<String> domains;
  final String own;
  final bool icons;
  final bool colors;

  /// Whether the entity takes a Show name switch, as an Entities card's
  /// rows do.
  final bool names;

  @override
  State<_EntityRowDialog> createState() => _EntityRowDialogState();
}

class _EntityRowDialogState extends State<_EntityRowDialog> {
  late final _name = TextEditingController(
    text: widget.entry['name'] as String? ?? '',
  );
  late String? _icon = widget.entry['icon'] as String?;
  late String? _color = widget.entry['color'] as String?;
  late bool _shown = showsOwnName(widget.entry);

  /// The entry with the entity as picked here, one or one per kiosk.
  late Map<String, Object?> _entry = widget.entry;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final picks = kioskEntitiesOf(_entry, 'entity');
    final entity = '${_entry['entity'] ?? ''}';
    return AlertDialog(
      title: Text(l.nativeDashboardsEditEntity),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The entity to change, once the fleet has kiosks to pick
              // others for.
              if (picks != null || widget.manager.kiosks().length > 1)
                KioskEntityField(
                  title: widget.title,
                  manager: widget.manager,
                  value: entity,
                  kiosks: KioskEntities(
                    picks: picks?.picks,
                    others: picks?.others,
                  ),
                  domains: widget.domains,
                  entry: true,
                  onChanged: (v) =>
                      setState(() => _entry = withEntryEntity(_entry, v)),
                  row: (trailing, child) => _Row(
                    title: widget.title,
                    trailing: trailing,
                    child: child,
                  ),
                ),
              _Row(
                title: l.calendarEditName,
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(
                    hintText: picks != null
                        ? l.nativeDashboardsFromEntity
                        : entity == widget.entry['entity']
                        ? widget.own
                        : widget.manager.entities[entity]?.friendlyName ??
                              l.nativeDashboardsFromEntity,
                  ),
                ),
              ),
              if (widget.names)
                _SwitchRow(
                  title: l.nativeDashboardsShowName,
                  value: _shown,
                  onChanged: (v) => setState(() => _shown = v),
                ),
              if (widget.icons)
                IconField(
                  value: _icon,
                  onChanged: (v) => setState(() => _icon = v),
                ),
              if (widget.colors)
                IconColorField(
                  value: _color,
                  onChanged: (v) => setState(() => _color = v),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            var next = withField(_entry, 'name', name.isEmpty ? null : name);
            if (widget.icons) next = withField(next, 'icon', _icon);
            if (widget.colors) next = withField(next, 'color', _color);
            if (widget.names) next = withNameShown(next, _shown);
            Navigator.pop(context, next);
          },
          child: Text(l.commonSave),
        ),
      ],
    );
  }
}

/// Edits one Navigation button: its name, icon, icon color and where it
/// goes, a view of the dashboard or a link such as `ks://calendar`.
class _NavButtonDialog extends StatefulWidget {
  const _NavButtonDialog({
    required this.button,
    required this.views,
    required this.manager,
  });

  final NativeDashboardManager manager;
  final Map<String, Object?> button;
  final List<(String, String)> views;

  @override
  State<_NavButtonDialog> createState() => _NavButtonDialogState();
}

class _NavButtonDialogState extends State<_NavButtonDialog> {
  static const _link = '\u0000link';
  late final _name = TextEditingController(
    text: '${widget.button['name'] ?? ''}',
  );
  late final _url = TextEditingController(
    text: _isView ? '' : '${widget.button['navigation_path'] ?? ''}',
  );
  late String? _icon = widget.button['icon'] as String?;
  late String? _color = widget.button['icon_color'] as String?;
  late String _target = _isView
      ? '${widget.button['navigation_path']}'
      : widget.button.isEmpty && widget.views.isNotEmpty
      ? widget.views.first.$1
      : _link;

  bool get _isView =>
      widget.views.any((v) => v.$1 == widget.button['navigation_path']);

  /// The entities the button's badge counts.
  late List<String> _badge = badgeEntities(widget.button['badge_entities']);

  Future<void> _addBadge() async {
    final picked = await showItemMultiPicker(
      context,
      title: l10n(context).nativeDashboardsButtonBadge,
      spec: entitySpec(context, widget.manager.commands, domains: const []),
    );
    if (picked == null || !mounted) return;
    setState(() => _badge = {..._badge, ...picked}.toList());
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final path = _target == _link ? _url.text.trim() : _target;
    return AlertDialog(
      title: Text(l.nativeDashboardsEditButton),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Row(
                title: l.calendarEditName,
                child: TextField(
                  controller: _name,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconField(
                value: _icon,
                onChanged: (v) => setState(() => _icon = v),
              ),
              IconColorField(
                value: _color,
                onChanged: (v) => setState(() => _color = v),
              ),
              _Row(
                title: l.nativeDashboardsGoTo,
                child: KsDropdown<String>(
                  expand: true,
                  value: _target,
                  items: [
                    for (final (v, title) in widget.views)
                      DropdownMenuItem(value: v, child: Text(title)),
                    DropdownMenuItem(
                      value: _link,
                      child: Text(l.nativeDashboardsLink),
                    ),
                  ],
                  onChanged: (v) => setState(() => _target = v ?? _link),
                ),
              ),
              if (_target == _link)
                _Row(
                  title: l.nativeDashboardsLink,
                  child: TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      hintText: 'ks://calendar',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              _Row(
                title: l.nativeDashboardsButtonBadge,
                subtitle: l.nativeDashboardsButtonBadgeHint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final id in _badge)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.manager.entities[id]?.friendlyName ?? id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: l.commonRemove,
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(
                              () => _badge = [..._badge]..remove(id),
                            ),
                          ),
                        ],
                      ),
                    TextButton.icon(
                      onPressed: () => unawaited(_addBadge()),
                      icon: const Icon(Icons.add),
                      label: Text(l.nativeDashboardsAddEntity),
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
          onPressed: () => Navigator.pop(context),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: path.isEmpty
              ? null
              : () => Navigator.pop(context, {
                  'icon': _icon ?? 'mdi:circle-outline',
                  // A view's or a popup's button takes its name until
                  // named.
                  'name': _name.text.trim().isNotEmpty
                      ? _name.text.trim()
                      : navigationTargetName(
                          path,
                          widget.views
                                  .where((v) => v.$1 == path)
                                  .firstOrNull
                                  ?.$2 ??
                              '',
                        ),
                  'navigation_path': path,
                  'icon_color': ?_color,
                  if (_badge.isNotEmpty) 'badge_entities': _badge,
                }),
          child: Text(l.commonSave),
        ),
      ],
    );
  }
}

/// An icon's color, as Home Assistant's tile `color` and Mushroom's
/// `icon_color`: one swatch that opens the app's color picker, and a clear
/// button back to Default, the state's own color. A picked color is written
/// as `#rrggbb`, or `#rrggbbaa` with the opacity the picker sets. A named
/// color a card already has shows as it draws.
class IconColorField extends StatelessWidget {
  const IconColorField({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
  });

  final String? value;
  final ValueChanged<String?> onChanged;

  /// The row's title, Icon color when not set.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final title = this.title ?? l.nativeDashboardsIconColor;
    final set = value != null && value!.isNotEmpty && value != 'state';
    final shown = set ? settingColor(value) : null;
    String rgba(Color c) {
      final alpha = (c.a * 255).round();
      return '${(c.r * 255).round()},${(c.g * 255).round()},'
          '${(c.b * 255).round()}${alpha == 255 ? '' : ',$alpha'}';
    }

    Future<void> pick() async {
      final picked = await pickColor(
        context,
        initial: rgba(shown ?? const Color(0xFF9E9E9E)),
        title: title,
        offerOpacity: true,
      );
      if (picked == null || picked.isEmpty) return;
      final p = picked.split(',').map(int.parse).toList();
      onChanged(
        hexOfCardColor(
          Color.fromARGB(p.length > 3 ? p[3] : 255, p[0], p[1], p[2]),
        ),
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
      title: title,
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
            tooltip: title,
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
  void step(int i, int asked) {
    final j = i < pct.length - 1 ? i + 1 : i - 1;
    // A typed width takes no more than its neighbor can give.
    final to = math.min(asked, pct[i] + pct[j] - least);
    final next = [...pct];
    next[j] -= to - pct[i];
    next[i] = to;
    if (to == pct[i] || next[j] < least || next[i] < least) return;
    onChanged(next);
  }

  final equal = shares.every((s) => (s - 1 / shares.length).abs() < .005);
  return [
    for (var i = 0; i < pct.length; i++)
      StepRow(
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
    final shown = settingColor(value);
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
            offerDefault: shown != null,
          );
          if (picked == null) return;
          // Default: the state's color again.
          if (picked.isEmpty) return onChanged(null);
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
    this.hint = true,
    this.subject,
    this.ownEntity,
  });

  final Object? conditions;

  /// Whether the line that says when the part shows stands over them. The
  /// conditions of a color rule have their own.
  final bool hint;

  /// The entity a condition that names none is about, as a color rule's
  /// are about the card's own, and what its Entity field says then. With
  /// no [ownEntity] every condition names its entity.
  final String? subject;
  final String? ownEntity;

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
        if (depth == 0 && hint)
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
            subject: subject,
            ownEntity: ownEntity,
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
    'active_user' => l.usersConditionActiveUser,
    'active_role' => l.usersConditionActiveRole,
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
    this.subject,
    this.ownEntity,
  });

  final Map<String, Object?> condition;
  final NativeDashboardManager manager;
  final int depth;
  final String? subject;
  final String? ownEntity;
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

  /// Other state is picked: a field takes any state the list does not
  /// name.
  bool _other = false;

  /// The list's choice that shows the field.
  static const _otherState = '\u0000other';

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
      // Cleared, the condition is about the card's own entity again.
      allowClear: widget.ownEntity != null && c['entity'] != null,
    );
    if (picked == null || !mounted) return;
    final id = picked.id;
    if (id == null && widget.ownEntity == null) return;
    // Another entity has its own states to pick from.
    if (id != c['entity']) setState(() => _other = false);
    _set('entity', id);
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
        placeholder: widget.ownEntity ?? l.entityPickerChoose,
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
        final entity = '${c['entity'] ?? widget.subject ?? ''}';
        final current = widget.manager.entities[entity]?.state;
        final states = widget.manager.knownStates(entity);
        final picked = '${c[not ? 'state_not' : 'state'] ?? ''}';
        // A state the list does not name, typed or picked as Other state.
        final typed =
            states.isNotEmpty &&
            (_other ||
                (picked.isNotEmpty && !states.any((x) => x.$1 == picked)));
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
          // Picked from the states the entity can have where Home
          // Assistant names them, with Other state for one it does not
          // name, such as a template sensor's own. Typed where they are
          // free.
          if (states.isNotEmpty)
            KsDropdown<String>(
              expand: true,
              value: typed
                  ? _otherState
                  : picked.isEmpty
                  ? null
                  : picked,
              items: [
                for (final (state, word) in states)
                  DropdownMenuItem(value: state, child: Text(word)),
                DropdownMenuItem(
                  value: _otherState,
                  child: Text(l.nativeDashboardsOtherState),
                ),
              ],
              onChanged: (v) {
                if (v == null) return;
                if (v == _otherState) {
                  if (!typed) _state.clear();
                  setState(() => _other = true);
                  return;
                }
                setState(() => _other = false);
                _state.text = v;
                _set(not ? 'state_not' : 'state', v);
              },
            ),
          if (states.isEmpty || typed) ...[
            if (typed) const SizedBox(height: 6),
            TextField(
              controller: _state,
              autofocus: typed && picked.isEmpty,
              decoration: InputDecoration(hintText: current),
              onChanged: (v) =>
                  _set(not ? 'state_not' : 'state', v.trim(), merge: 'state'),
            ),
          ],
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
      case 'active_user':
        return [
          _chips('users', [
            for (final u in widget.manager.userList())
              (u.id, u.id == 'guest' ? l.usersGuestName : u.name),
          ], none: l.usersConditionAnyUser),
        ];
      case 'active_role':
        return [
          _chips('roles', [
            for (final r in widget.manager.roleList())
              (
                r.id,
                switch (r.id) {
                  'admin' when r.name == 'Admin' => l.usersRoleAdmin,
                  'household' when r.name == 'Household' =>
                    l.usersRoleHousehold,
                  'restricted' when r.name == 'Restricted' =>
                    l.usersRoleRestricted,
                  'guest' when r.name == 'Guest' => l.usersRoleGuest,
                  _ => r.name,
                },
              ),
          ], none: l.usersConditionAnyRole),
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
            ('timer_paused', l.nativeDashboardsTimerPaused),
            ('timer_ringing', l.nativeDashboardsTimerRinging),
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
            subject: widget.subject,
            ownEntity: widget.ownEntity,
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
          Object? activeUser = _keep,
          Object? activeRole = _keep,
          Object? time = _keep,
          Object? screen = _keep,
          Object? kiosk = _keep,
          Object? states = _keep,
        }) {
          final next = VisibilityPreview(
            people: people == _keep ? p.people : people as Set<String>?,
            activeUser: activeUser == _keep
                ? p.activeUser
                : activeUser as String?,
            activeRole: activeRole == _keep
                ? p.activeRole
                : activeRole as String?,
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
                    title: l.usersConditionActiveUser,
                    child: KsDropdown<String>(
                      value: p.activeUser ?? '',
                      items: [
                        asItIs(),
                        for (final u in manager.userList())
                          DropdownMenuItem(
                            value: u.id,
                            child: Text(
                              u.id == 'guest' ? l.usersGuestName : u.name,
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          set(activeUser: (v == null || v.isEmpty) ? null : v),
                    ),
                  ),
                  _Row(
                    title: l.usersConditionActiveRole,
                    child: KsDropdown<String>(
                      value: p.activeRole ?? '',
                      items: [
                        asItIs(),
                        for (final r in manager.roleList())
                          DropdownMenuItem(
                            value: r.id,
                            child: Text(switch (r.id) {
                              'admin' when r.name == 'Admin' =>
                                l.usersRoleAdmin,
                              'household' when r.name == 'Household' =>
                                l.usersRoleHousehold,
                              'restricted' when r.name == 'Restricted' =>
                                l.usersRoleRestricted,
                              'guest' when r.name == 'Guest' =>
                                l.usersRoleGuest,
                              _ => r.name,
                            }),
                          ),
                      ],
                      onChanged: (v) =>
                          set(activeRole: (v == null || v.isEmpty) ? null : v),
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
                          ('timer_paused', l.nativeDashboardsTimerPaused),
                          ('timer_ringing', l.nativeDashboardsTimerRinging),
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
