import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../compass/compass_touch_claims.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_calendar.dart';
import '../../managers/native_dashboards/dashboard_todo.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_popup.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import '../mdi_icon.dart';
import 'alarm_card.dart';
import 'calendar_card.dart';
import 'todo_card.dart';
import 'profile_switcher_card.dart';
import 'camera_card.dart';
import 'card_picture.dart';
import 'clock_card.dart';
import 'cover_card.dart';
import 'dashboard_flash.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import 'entity_readings.dart';
import 'pill_card.dart';
import 'gauge_card.dart';
import 'map_card.dart';
import 'holder_cards.dart';
import 'popup_card.dart';
import 'popup_geometry.dart';
import 'scrolling_cards.dart';
import 'separator_card.dart';
import 'vacuum_card.dart';
import 'fan_card.dart';
import 'graph_cards.dart';
import 'more_info.dart';
import 'navigation_card.dart';
import 'dial_cards.dart';
import 'energy_flow_card.dart';
import 'extra_cards.dart';
import 'glass_material.dart';
import 'light_card.dart';
import 'media_card.dart';
import 'skin_material.dart';
import 'statistic_card.dart';
import 'template_cards.dart';
import 'template_view.dart';
import 'tile_features.dart';
import 'timers_card.dart';
import 'wood_material.dart';

export 'dashboard_flash.dart';

/// Resolved background flash parameters carried by [CardScope] to [CardShell].
typedef CardBackgroundFlash = ({
  FlashSpec spec,
  Color color,
  DashboardTheme alertTheme,
  bool samePolarity,
});

/// What a card needs from around it.
class CardScope {
  const CardScope(
    this.manager,
    this.theme,
    this.metrics, {
    this.preview = false,
    this.dashboard,
    this.viewPath,
    this.verticalDock,
    this.transition,
    this.backgroundFlash,
  });
  final NativeDashboardManager manager;
  final DashboardTheme theme;
  final DashboardMetrics metrics;

  /// Active background flash layer for this card's own [CardShell], or null
  /// when the card's background is steady.
  final CardBackgroundFlash? backgroundFlash;

  /// Whether the dock this card stands in runs down a side (`true`) or
  /// along the top or bottom (`false`). Null outside a dock.
  final bool? verticalDock;

  /// The seconds a light takes to change from this card: its `transition`,
  /// else that of the card that holds it. Null for the usual
  /// [lightTransitionDefault].
  final num? transition;

  /// Runs [action] as [NativeDashboardManager.runAction] does, for this
  /// card: a light it toggles or calls fades over the card's
  /// [transition], and so do the controls of the more info it opens.
  Future<bool> run(Map<String, Object?> action, {String? entity}) =>
      manager.runAction(action, entity: entity, transition: transition);

  /// This scope with [theme] in place of its own, as for a card of its own
  /// background color.
  CardScope withTheme(
    DashboardTheme theme, {
    CardBackgroundFlash? backgroundFlash,
    bool keepFlash = true,
  }) => CardScope(
    manager,
    theme,
    metrics,
    preview: preview,
    dashboard: dashboard,
    viewPath: viewPath,
    verticalDock: verticalDock,
    transition: transition,
    backgroundFlash:
        backgroundFlash ?? (keepFlash ? this.backgroundFlash : null),
  );

  /// This scope without an inherited [backgroundFlash], so child cards inside
  /// a stack, swipe or tabs holder never inherit their parent's flash.
  CardScope withoutBackgroundFlash() => backgroundFlash == null
      ? this
      : CardScope(
          manager,
          theme,
          metrics,
          preview: preview,
          dashboard: dashboard,
          viewPath: viewPath,
          verticalDock: verticalDock,
          transition: transition,
        );

  /// The dashboard the cards are on, and its view on screen, for the
  /// Navigation card.
  final NativeDashboard? dashboard;
  final ValueListenable<String?>? viewPath;

  /// What a card with no name of its own calls [state]'s entity: Home
  /// Assistant's full name, or the entity's own on a dashboard with Short
  /// entity names on ([NativeDashboard.shortNames]). Null with no state.
  String? nameOf(EntityState? state) => state == null
      ? null
      : (dashboard?.shortNames ?? false)
      ? state.shortName
      : state.friendlyName;

  /// The type scale every card draws its words in, so a name or a state
  /// reads alike from card to card: [titleText] for a card's name or
  /// title, [bodyText] for an entity's name in a list, [captionText] for
  /// small labels such as chips, badges and dropdowns, [secondaryText] for
  /// states and second lines, and [valueText] for a reading shown large.
  TextStyle get titleText => TextStyle(
    fontSize: metrics.name,
    fontWeight: theme.linen ? FontWeight.w700 : FontWeight.w600,
    color: theme.text,
  );
  TextStyle get bodyText => TextStyle(
    fontSize: metrics.name,
    fontWeight: FontWeight.w500,
    color: theme.text,
  );
  TextStyle get captionText => TextStyle(
    fontSize: metrics.state,
    fontWeight: FontWeight.w600,
    color: theme.text,
  );
  TextStyle get secondaryText => TextStyle(
    fontSize: metrics.state,
    fontWeight: theme.linen ? FontWeight.w500 : null,
    color: theme.muted,
  );
  TextStyle get valueText => TextStyle(
    fontSize: metrics.title * 1.3,
    fontWeight: FontWeight.w500,
    color: theme.text,
  );

  /// This scope for [card]: with the card's own Text scale and its own
  /// `transition` when it has them, which the cards it holds then take
  /// too.
  CardScope forCard(DashboardCard card) {
    final own = metrics.forCard(card);
    final fade = lightTransitionOf(card.config['transition']) ?? transition;
    return identical(own, metrics) && fade == transition
        ? this
        : CardScope(
            manager,
            theme,
            own,
            preview: preview,
            dashboard: dashboard,
            viewPath: viewPath,
            verticalDock: verticalDock,
            transition: fade,
          );
  }

  /// This scope for the cards of [view]: with the room between cards and
  /// between sections the view or its dashboard sets
  /// ([DashboardMetrics.forView]). The docks keep this scope as it is.
  CardScope forView(DashboardView? view) {
    final own = metrics.forView(dashboard, view);
    return identical(own, metrics)
        ? this
        : CardScope(
            manager,
            theme,
            own,
            preview: preview,
            dashboard: dashboard,
            viewPath: viewPath,
            verticalDock: verticalDock,
            transition: transition,
          );
  }

  /// This scope for the cards of [section]: with the room between cards
  /// the section sets, else this scope, which is its view's.
  CardScope forSection(DashboardSection? section) {
    final own = metrics.forSection(section);
    return identical(own, metrics)
        ? this
        : CardScope(
            manager,
            theme,
            own,
            preview: preview,
            dashboard: dashboard,
            viewPath: viewPath,
            verticalDock: verticalDock,
            transition: transition,
          );
  }

  /// This scope for the cards of [dock]: square for a flat dock, and for
  /// a floating one with the room between cards the dock sets, which the
  /// stacks in it keep too.
  CardScope forDock(DashboardDock dock, {bool? vertical}) {
    final next = vertical ?? verticalDock;
    if (dock.flat) {
      return CardScope(
        manager,
        theme,
        metrics.withRadius(0),
        preview: preview,
        dashboard: dashboard,
        viewPath: viewPath,
        verticalDock: next,
        transition: transition,
      );
    }
    final own = metrics.withSpacing(cards: dock.cardSpacing);
    return identical(own, metrics) && next == verticalDock
        ? this
        : CardScope(
            manager,
            theme,
            own,
            preview: preview,
            dashboard: dashboard,
            viewPath: viewPath,
            verticalDock: next,
            transition: transition,
          );
  }

  /// This scope in a dock oriented per [vertical], keeping its radius.
  CardScope inDock({required bool vertical}) => vertical == verticalDock
      ? this
      : CardScope(
          manager,
          theme,
          metrics,
          preview: preview,
          dashboard: dashboard,
          viewPath: viewPath,
          verticalDock: vertical,
          transition: transition,
        );

  /// This scope with square cards, for a flat dock.
  CardScope get square => CardScope(
    manager,
    theme,
    metrics.withRadius(0),
    preview: preview,
    dashboard: dashboard,
    viewPath: viewPath,
    verticalDock: verticalDock,
    transition: transition,
  );

  /// This scope on [dashboard], showing the view at [viewPath].
  CardScope on(NativeDashboard dashboard, ValueListenable<String?> viewPath) =>
      CardScope(
        manager,
        theme,
        metrics,
        preview: preview,
        dashboard: dashboard,
        viewPath: viewPath,
        verticalDock: verticalDock,
        transition: transition,
      );

  /// Drawn offscreen for the remote admin's editor: a still picture, no
  /// video and nothing that runs.
  final bool preview;

  /// The colors and the icon [card]'s color rules give the row about
  /// [entity] now, on a card whose rules color its rows. None on another
  /// card.
  RuledColors rowColors(
    BuildContext context,
    DashboardCard card,
    String? entity,
  ) => card.rulesColorRows && card.colorRules.isNotEmpty
      ? ruledColors(
          card.colorRules,
          entity,
          manager.visibilityInputs(MediaQuery.sizeOf(context).width),
        )
      : unruled;

  /// The haptics and the theme's sound for a touch, as Settings > Native
  /// Dashboards asks.
  void feedback(TouchFeedback kind) =>
      manager.feedback(kind, sound: theme.tapSound);

  /// [action] with a tap's feedback first, or null for none.
  VoidCallback? tapped(VoidCallback? action) => action == null
      ? null
      : () {
          feedback(TouchFeedback.tap);
          action();
        };
}

/// Gives a tick each time a dragged value crosses a tenth, as a dimmer's
/// detents would.
class StepTicks {
  StepTicks(this.onTick, {this.steps = 10});

  final VoidCallback onTick;
  final int steps;
  int? _last;
  bool _ticked = false;

  /// [value] from 0 to 1 as the finger moves.
  void move(double value) {
    final step = (value * steps).floor();
    if (_last != null && step != _last) {
      _ticked = true;
      onTick();
    }
    _last = step;
  }

  /// The finger lifted: the next drag starts fresh. True when this one
  /// crossed a step, false for a touch that stayed put, which then deserves
  /// a tap's feedback instead.
  bool end() {
    final ticked = _ticked;
    _last = null;
    _ticked = false;
    return ticked;
  }
}

/// Deep structural equality for parsed dashboard JSON values.
bool _jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !_jsonEquals(e.value, b[e.key])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

bool _sameDashboardForCards(NativeDashboard? a, NativeDashboard? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a.shortNames != b.shortNames ||
      popupDefaultsKey(a) != popupDefaultsKey(b) ||
      a.spacing('cards') != b.spacing('cards') ||
      a.spacing('sections') != b.spacing('sections') ||
      a.views.length != b.views.length) {
    return false;
  }
  for (var i = 0; i < a.views.length; i++) {
    final va = a.views[i], vb = b.views[i];
    if (va.path != vb.path ||
        va.title != vb.title ||
        va.icon != vb.icon ||
        !_jsonEquals(va.raw['visibility'], vb.raw['visibility'])) {
      return false;
    }
  }
  return true;
}

bool _sameCardScope(CardScope a, CardScope b) =>
    identical(a, b) ||
    (identical(a.manager, b.manager) &&
        a.preview == b.preview &&
        a.verticalDock == b.verticalDock &&
        a.transition == b.transition &&
        a.backgroundFlash == b.backgroundFlash &&
        identical(a.viewPath, b.viewPath) &&
        a.theme == b.theme &&
        a.metrics == b.metrics &&
        _sameDashboardForCards(a.dashboard, b.dashboard));

bool _sameCard(DashboardCard a, DashboardCard b) =>
    identical(a, b) ||
    (a.id == b.id &&
        a.ruled == b.ruled &&
        a.baseBackground == b.baseBackground &&
        a.dotsInHeading == b.dotsInHeading &&
        _sameDotsOf(a.dotsOf, b.dotsOf) &&
        _jsonEquals(a.config, b.config));

bool _sameDotsOf(DashboardCard? a, DashboardCard? b) =>
    identical(a, b) || (a != null && b != null && _sameCard(a, b));

/// One card of a native dashboard, by its type. Types this app does not
/// draw yet show their type name, so nothing on a dashboard goes missing
/// without a trace.
class DashboardCardView extends StatefulWidget {
  const DashboardCardView({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  /// Incremented each time a card builds a fresh widget subtree, for tests.
  @visibleForTesting
  static int debugSubtreeBuilds = 0;

  @override
  State<DashboardCardView> createState() => _DashboardCardViewState();
}

class _DashboardCardViewState extends State<DashboardCardView> {
  Widget? _built;
  PluginCard? _pluginCard;
  Map<String, String>? _words;
  Map<String, int>? _precisions;

  PluginCard? _currentPlugin(DashboardCard card) =>
      isPluginCardType(card.type) ? dashboardPluginCards[card.type] : null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  void didUpdateWidget(DashboardCardView old) {
    super.didUpdateWidget(old);
    final plugin = _currentPlugin(widget.card);
    final m = widget.scope.manager;
    if (!identical(plugin, _pluginCard) ||
        !identical(m.words.value, _words) ||
        !identical(m.precisions.value, _precisions) ||
        !_sameCard(old.card, widget.card) ||
        !_sameCardScope(old.scope, widget.scope)) {
      _built = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final m = widget.scope.manager;
    final plugin = _currentPlugin(card);
    if (!identical(plugin, _pluginCard) ||
        !identical(m.words.value, _words) ||
        !identical(m.precisions.value, _precisions)) {
      _built = null;
    }
    if (_built case final kept?) return kept;
    _pluginCard = plugin;
    _words = m.words.value;
    _precisions = m.precisions.value;
    DashboardCardView.debugSubtreeBuilds++;
    // A card of its own Text scale draws its words at it.
    final scope = widget.scope.forCard(card).withoutBackgroundFlash();
    // Its color rules pick its colors first, as what they read changes.
    if (card.ruled == null && card.colorRules.isNotEmpty) {
      return _built = _ColorRuled(card: card, scope: scope);
    }
    // Inside a stack drawn as one card, the stack's card is behind it.
    final framed = context.getInheritedWidgetOfExactType<_InFrame>() != null;
    final bare = card.bare && !framed;
    final bgSpec = scope.preview || bare ? null : card.ruled?.backgroundFlash;
    Widget view;
    if (bgSpec != null) {
      final baseColor = scope.theme.namedColor(card.baseBackground);
      final baseTheme = baseColor != null
          ? scope.theme.onCard(baseColor)
          : framed
          ? scope.theme
          : scope.theme.forCards;
      final alertColor =
          scope.theme.namedColor(card.ruled?.background) ??
          baseColor ??
          scope.theme.primary;
      final alertTheme = scope.theme.onCard(alertColor);
      final samePolarity =
          baseTheme.dark == alertTheme.dark || scope.theme.glass;
      if (bgSpec.style == FlashStyle.blink && !samePolarity) {
        view = FlashBlinkStepBuilder(
          periodMs: bgSpec.periodMs,
          preview: scope.preview,
          builder: (context, on) => _byType(
            card,
            scope.withTheme(on ? alertTheme : baseTheme, keepFlash: false),
          ),
        );
      } else {
        view = _byType(
          card,
          scope.withTheme(
            baseTheme.overFlashingCard(),
            backgroundFlash: (
              spec: bgSpec,
              color: alertColor,
              alertTheme: alertTheme,
              samePolarity: samePolarity,
            ),
          ),
        );
      }
    } else {
      // A card of its own background color draws on a theme made for it, and
      // one with no background on the page's.
      final color = bare
          ? null
          : scope.theme.namedColor(card.config['background_color']);
      final theme = bare
          ? scope.theme.bare
          : color != null
          ? scope.theme.onCard(color)
          : framed
          ? scope.theme
          : scope.theme.forCards;
      view = _byType(
        card,
        identical(theme, scope.theme) ? scope : scope.withTheme(theme),
      );
    }
    if (bare) view = _InFrame(corners: true, child: view);
    // The page dots of the Swipe card under it, whatever draws the heading.
    if (card.dotsOf case final swipe?) {
      view = HeadingPageDots(swipe: swipe, scope: scope, child: view);
    }
    // A touch on the card is where a popup set to open next to what
    // opened it goes.
    return _built = Listener(
      onPointerDown: _touched,
      child: RepaintBoundary(
        // A Wood card is cut from its own place on the sheet.
        child: scope.theme.wood && !bare
            ? WoodGrain.of(card.id, child: view)
            : view,
      ),
    );
  }

  void _touched(PointerDownEvent touch) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    notePopupAnchor(box.localToGlobal(Offset.zero) & box.size, touch);
  }

  Widget _byType(DashboardCard card, CardScope scope) {
    // A plugin skin's own look for this type of card, drawn from its
    // template with the card's tap and hold kept.
    final skin = scope.theme.skin;
    final template = skin?.cards[card.type];
    if (template != null) {
      return TemplateCardView(
        template: template,
        card: card,
        scope: scope,
        asset: skin!.asset,
        plugin: skin.plugin,
      );
    }
    // A card a plugin brings, drawn from its template.
    if (isPluginCardType(card.type)) {
      final plugin = dashboardPluginCards[card.type];
      if (plugin != null) {
        // In its own popup the card draws its popup template.
        final popup = card.config[pluginPopupKey] == true ? plugin.popup : null;
        return TemplateCardView(
          template: popup?.template ?? plugin.template,
          card: card,
          scope: scope,
          asset: plugin.asset,
          config: plugin.withDefaults(card.config),
          plugin: pluginOf(card.type),
          // What the action that opened the popup gave it.
          locals: switch (card.config[pluginPopupLetKey]) {
            final Map<String, Object?> let when popup != null => let,
            _ => null,
          },
        );
      }
    }
    return _builtIn(card, scope);
  }

  Widget _builtIn(DashboardCard card, CardScope scope) => switch (card.type) {
    'vertical-stack' ||
    'horizontal-stack' ||
    'grid' => StackCard(card: card, scope: scope),
    'heading' => _HeadingCard(card, scope),
    'button' => _ButtonCard(card, scope),
    'sensor' => _SensorCard(card, scope),
    'statistic' => StatisticCard(card: card, scope: scope),
    'gauge' => GaugeCard(card: card, scope: scope),
    'map' => MapCard(card: card, scope: scope),
    'separator' => SeparatorCard(card: card, scope: scope),
    'pill' => PillCard(card: card, scope: scope),
    'popup' => PopupPlaceholder(card: card, scope: scope),
    'swipe' => SwipeCard(card: card, scope: scope),
    'tabs' => TabsCard(card: card, scope: scope),
    'entities' => _EntitiesCard(card, scope),
    'tile' => _TileCard(card, scope),
    'light' => LightCard(card: card, scope: scope),
    'thermostat' => ThermostatCard(card: card, scope: scope),
    'mini-graph' => MiniGraphCard(card: card, scope: scope),
    'clock-weather' => ClockWeatherCard(card: card, scope: scope),
    'picture-entity' => CameraCard(card: card, scope: scope),
    'cover' => CoverCard(card: card, scope: scope),
    'vacuum' => VacuumCard(card: card, scope: scope),
    'fan' => FanCard(card: card, scope: scope),
    'navigation' => NavigationCard(card: card, scope: scope),
    'glance' => GlanceCard(card: card, scope: scope),
    'picture' => PictureCard(card: card, scope: scope),
    // A badge of its own background color starts over from the theme the
    // card was given, not from one made for the card's own color.
    'badges' => BadgesCard(card: card, scope: scope, plain: widget.scope.theme),
    'clock' => DigitalClockCard(card: card, scope: scope),
    'mini-media-player' => MiniMediaPlayerCard(card: card, scope: scope),
    'timers' => TimersCard(card: card, scope: scope),
    'time-alarm' => AlarmCard(card: card, scope: scope),
    'calendar' => CalendarCard(card: card, scope: scope),
    'todo' => TodoCard(card: card, scope: scope),
    'profile-switcher' => ProfileSwitcherCard(card: card, scope: scope),
    'energy-flow' => EnergyFlowCard(card: card, scope: scope),
    'markdown' => MarkdownCard(card: card, scope: scope),
    'template' => TemplateCard(card: card, scope: scope),
    _ => CardShell(
      scope: scope,
      child: Center(
        child: Text(card.type, style: TextStyle(color: scope.theme.muted)),
      ),
    ),
  };
}

/// A card with color rules: drawn wearing the colors and the icon they
/// give now, and again when what they read changes. A card whose rules
/// color its rows is drawn as it is, and each row asks
/// [CardScope.rowColors].
class _ColorRuled extends StatefulWidget {
  const _ColorRuled({required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<_ColorRuled> createState() => _ColorRuledState();
}

class _ColorRuledState extends State<_ColorRuled> {
  Listenable? _changes;
  double _width = 0;

  /// The card wearing the colors it was last given, kept while they stay
  /// the same so what it holds is not made again.
  DashboardCard? _worn;
  List<RuledColors>? _rowRuled;

  List<RuledColors> _evalRows(VisibilityInputs inputs) => [
    for (final row in widget.card.entityRows)
      ruledColors(widget.card.colorRules, row['entity'] as String?, inputs),
  ];

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(_ColorRuled old) {
    super.didUpdateWidget(old);
    if (!identical(old.card, widget.card) ||
        !identical(old.scope.manager, widget.scope.manager)) {
      _unbind();
      _worn = null;
      _rowRuled = null;
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  void _bind() {
    _changes = widget.scope.manager.colorRuleChanges(widget.card)
      ..addListener(_onChanged);
  }

  void _unbind() {
    _changes?.removeListener(_onChanged);
    _changes = null;
  }

  void _onChanged() {
    if (!mounted) return;
    final card = widget.card;
    final inputs = widget.scope.manager.visibilityInputs(_width);
    if (card.rulesColorRows) {
      final nextRows = _evalRows(inputs);
      if (listEquals(_rowRuled, nextRows)) return;
      setState(() {
        _rowRuled = nextRows;
        _worn = card.withRuled(unruled);
      });
      return;
    }
    final next = ruledColors(
      card.colorRules,
      card.entity,
      inputs,
      hasIcon: cardDrawsRuledIcon(card.config),
    );
    if (_worn?.ruled == next) return;
    setState(() => _worn = card.withRuled(next));
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card, scope = widget.scope;
    _width = MediaQuery.sizeOf(context).width;
    final inputs = scope.manager.visibilityInputs(_width);
    if (card.rulesColorRows) {
      _rowRuled ??= _evalRows(inputs);
      final worn = _worn ??= card.withRuled(unruled);
      return DashboardCardView(card: worn, scope: scope);
    }
    final colors = ruledColors(
      card.colorRules,
      card.entity,
      inputs,
      hasIcon: cardDrawsRuledIcon(card.config),
    );
    final worn = _worn?.ruled == colors
        ? _worn!
        : _worn = card.withRuled(colors);
    return DashboardCardView(card: worn, scope: scope);
  }
}

/// The room between the buttons of a row of controls, such as a tile's
/// feature. The row's ends keep none, so they stand where a slider's do.
const featureButtonGap = 6.0;

/// The card's box: the theme's surface, hairline and corners.
class CardShell extends StatelessWidget {
  const CardShell({
    super.key,
    required this.scope,
    required this.child,
    this.on = false,
    this.unavailable = false,
    this.clip = true,
  });
  final CardScope scope;
  final Widget child;

  /// What the card is about is on, or cannot be reached: a plugin skin's
  /// material can look different then.
  final bool on;
  final bool unavailable;

  /// Whether to clip [child] to the card's shape, as [CardClip] does. Cards whose
  /// content stays inside their inset and use local ink shapes skip this so
  /// child repaint boundaries do not push a composited clip layer each frame.
  final bool clip;

  static Widget _withFlashLayer(Widget child, Widget flashLayer) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(child: IgnorePointer(child: flashLayer)),
      child,
    ],
  );

  @override
  Widget build(BuildContext context) {
    // Inside a stack drawn as one card, the stack's card is behind it. A
    // card with its background off keeps the skin's corners, for what
    // reaches its edges, such as a sky, a cover or the ink of a tap.
    final frame = context.getInheritedWidgetOfExactType<_InFrame>();
    if (frame != null) {
      return frame.corners && clip
          ? ClipRRect(
              borderRadius: BorderRadius.circular(scope.metrics.radius),
              child: child,
            )
          : child;
    }
    final bgFlash = scope.backgroundFlash;
    final radius = scope.metrics.radius;
    // A plugin skin draws the card in its own material.
    final material = scope.theme.skin?.material;
    if (material != null) {
      SkinMaterialPainter.small = scope.manager.smallDevice;
      return SkinCardShell(
        skin: scope.theme.id,
        material: material,
        radius: radius,
        on: on,
        unavailable: unavailable,
        blur: !scope.manager.smallDevice,
        smooth: !scope.manager.smallDevice,
        fill: scope.theme.ownFill,
        child: bgFlash == null
            ? child
            : _withFlashLayer(
                child,
                FlashSlot(
                  spec: bgFlash.spec,
                  preview: scope.preview,
                  pulseFloor: 0,
                  blinkOff: 0,
                  child: ColoredBox(
                    color: bgFlash.color.withValues(
                      alpha:
                          bgFlash.color.a * (bgFlash.samePolarity ? .55 : .36),
                    ),
                  ),
                ),
              ),
      );
    }
    // Glass cards bend and frost what lies behind them. Where they cannot,
    // they are the tinted card below.
    if (scope.theme.glass) {
      final borderRadius = BorderRadius.circular(radius);
      return GlassBody(
        radius: borderRadius,
        tint: scope.theme.card,
        fallback: scope.theme.cardDecoration(radius),
        child: GlassFrame(
          radius: borderRadius,
          child: bgFlash == null
              ? child
              : _withFlashLayer(
                  child,
                  ClipRRect(
                    borderRadius: borderRadius,
                    child: FlashSlot(
                      spec: bgFlash.spec,
                      preview: scope.preview,
                      pulseFloor: 0,
                      blinkOff: 0,
                      child: ColoredBox(
                        color: bgFlash.color.withValues(
                          alpha: bgFlash.color.a * .46,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      );
    }
    // Wood cards are panels cut from one sheet, and a card's own color
    // stains its panel.
    if (scope.theme.wood) {
      return WoodBody(
        dark: !scope.theme.daylight,
        radius: BorderRadius.circular(radius),
        stain: scope.theme.ownFill,
        child: bgFlash == null
            ? child
            : _withFlashLayer(
                child,
                FlashSlot(
                  spec: bgFlash.spec,
                  preview: scope.preview,
                  pulseFloor: 0,
                  blinkOff: 0,
                  child: ColoredBox(
                    color: bgFlash.color.withValues(
                      alpha:
                          bgFlash.color.a *
                          (bgFlash.samePolarity ? WoodBody.stainStrength : .38),
                    ),
                  ),
                ),
              ),
      );
    }
    final inner = clip ? CardClip(scope: scope, child: child) : child;
    // Notebook cards are drawn by hand in ink over the page, and a card's
    // own color is marker inside the ink.
    final t = scope.theme;
    if (t.sketch) {
      final paperIsLight = t.background.computeLuminance() > .4;
      return CustomPaint(
        painter: t.card.a == 0
            ? null
            : SketchFillPainter(color: t.card, paperIsLight: paperIsLight),
        foregroundPainter: SketchBoxPainter(color: t.cardBorder),
        child: bgFlash == null
            ? inner
            : _withFlashLayer(
                inner,
                FlashSlot(
                  spec: bgFlash.spec,
                  preview: scope.preview,
                  pulseFloor: 0,
                  blinkOff: 0,
                  child: CustomPaint(
                    painter: SketchFillPainter(
                      color: bgFlash.samePolarity
                          ? bgFlash.color
                          : bgFlash.color.withValues(
                              alpha: bgFlash.color.a * .58,
                            ),
                      paperIsLight: paperIsLight,
                    ),
                  ),
                ),
              ),
      );
    }
    return DecoratedBox(
      decoration: t.cardDecoration(radius),
      child: bgFlash == null
          ? inner
          : _withFlashLayer(
              inner,
              FlashSlot(
                spec: bgFlash.spec,
                preview: scope.preview,
                pulseFloor: 0,
                blinkOff: 0,
                child: DecoratedBox(
                  decoration: bgFlash.samePolarity
                      ? bgFlash.alertTheme.cardDecoration(radius)
                      : BoxDecoration(
                          color: bgFlash.color.withValues(
                            alpha: bgFlash.color.a * .36,
                          ),
                          borderRadius: BorderRadius.circular(radius),
                          border: Border.all(
                            color: bgFlash.color.withValues(
                              alpha: bgFlash.color.a * .85,
                            ),
                            width: 1.5,
                          ),
                        ),
                ),
              ),
            ),
    );
  }
}

/// Clips [child], as large as its card, to the card's shape: its rounded
/// corners, or on Notebook the inside of its ink outline, which is square.
/// A card with no ink of its own keeps the rounded corners there too.
class CardClip extends StatelessWidget {
  const CardClip({super.key, required this.scope, required this.child});

  final CardScope scope;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inked =
        scope.theme.sketch &&
        context.getInheritedWidgetOfExactType<_InFrame>() == null;
    return inked
        ? ClipPath(clipper: const SketchBoxClipper(), child: child)
        : ClipRRect(
            borderRadius: BorderRadius.circular(scope.metrics.radius),
            child: child,
          );
  }
}

/// Whether a card rounds its own corners rather than standing inside a
/// framed stack whose outer card already clips it.
bool cardRoundsOwnCorners(BuildContext context) {
  final frame = context.getInheritedWidgetOfExactType<_InFrame>();
  return frame == null || frame.corners;
}

/// Marks the cards of a stack drawn as one card: each leaves out the card
/// behind it, as the stack's frame is. A card with Show card background
/// off leaves its own out the same way.
class _InFrame extends InheritedWidget {
  const _InFrame({this.corners = false, required super.child});

  /// Whether the card rounds its own corners, as nothing around it does.
  final bool corners;

  @override
  bool updateShouldNotify(_InFrame oldWidget) => false;
}

/// Home Assistant's vertical-stack and horizontal-stack: its cards one
/// under the other or side by side, where [stackLayout] puts them. With
/// `frame`, they stand inside one card with no gaps, as the popular
/// stack-in-card draws them. With a height of its own and `scroll`, cards
/// that do not fit scroll inside it. The editor shows every card of it, a
/// dashboard only those whose visibility conditions are met.
class StackCard extends StatelessWidget {
  const StackCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) => ShownCardsBuilder(
    card: card,
    scope: scope,
    builder: (context, shows) =>
        LayoutBuilder(builder: (context, box) => _build(box, shows)),
  );

  Widget _build(BoxConstraints box, bool Function(Object? visibility)? shows) {
    ({double height, Widget child}) cards() {
      final laid = stackLayout(card, box.maxWidth, scope.metrics, shows: shows);
      return (
        height: laid.height,
        child: Stack(
          children: [
            for (final (c, at) in laid.cards)
              Positioned.fromRect(
                rect: at,
                // Inside one card a heading lines up with the cards'
                // words, not with the frame's edge: its own room at its
                // sides makes up the rest of the cards' padding.
                child: card.framed && c.type == 'heading'
                    ? Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: scope.metrics.pad - _headingSide,
                        ),
                        child: DashboardCardView(card: c, scope: scope),
                      )
                    : DashboardCardView(card: c, scope: scope),
              ),
          ],
        ),
      );
    }

    final body = card.scrolls
        ? ScrollingCards(
            place: card.id,
            sides: card.framed ? 0 : scope.metrics.sectionGap,
            builder: cards,
          )
        : cards().child;
    if (!card.framed) return body;
    return CardShell(
      scope: scope,
      child: _InFrame(child: body),
    );
  }
}

/// Rebuilds [builder] when [entity] changes, and only then.
class _Watch extends StatelessWidget {
  const _Watch(this.scope, this.entity, this.builder);
  final CardScope scope;
  final String? entity;
  final Widget Function(BuildContext, EntityState?) builder;

  @override
  Widget build(BuildContext context) {
    final id = entity;
    if (id == null) return builder(context, null);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, state, _) => builder(context, state),
    );
  }
}

/// [s]'s picture, such as a person's photo, a camera's still or a media
/// player's cover, or null when it has none.
String? entityPictureOf(EntityState? s) =>
    switch (s?.attributes['entity_picture']) {
      final String p when p.trim().isNotEmpty => p,
      _ => null,
    };

/// An entity's picture in a circle [size] wide, in place of its icon, as
/// Home Assistant shows a person's photo. It loads through Home Assistant
/// with the kiosk's sign-in, and [fallback] shows while it loads or when it
/// cannot.
class EntityPicture extends StatelessWidget {
  const EntityPicture({
    super.key,
    required this.scope,
    required this.picture,
    required this.size,
    required this.fallback,
  });

  final CardScope scope;
  final String picture;
  final double size;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final at = scope.manager.haImage(picture);
    if (at == null) return fallback;
    final image = SizedBox.square(
      dimension: size,
      child: CardPicture(
        url: at.uri.toString(),
        headers: at.headers,
        errorBuilder: (_, _, _) => Center(child: fallback),
      ),
    );
    return scope.theme.linen
        ? ClipRRect(
            borderRadius: BorderRadius.circular(size * linenChipRound),
            child: image,
          )
        : ClipOval(child: image);
  }
}

/// Whether [s] is an input select or a select: one of its options is
/// picked from a list.
bool isSelectEntity(EntityState? s) =>
    s?.domain == 'input_select' || s?.domain == 'select';

/// The options of an input select or a select, in Home Assistant's order.
List<String> selectOptions(EntityState? s) => [
  if (s?.attributes['options'] case final List list)
    for (final o in list) '$o',
];

/// Picks [option] of the input select or select [s] in Home Assistant.
void pickSelectOption(CardScope scope, EntityState s, String option) {
  if (option == s.state) return;
  scope.feedback(TouchFeedback.tap);
  unawaited(
    scope.run({
      'action': 'perform-action',
      'perform_action': '${s.domain}.select_option',
      'target': {'entity_id': s.entityId},
      'data': {'option': option},
    }),
  );
}

/// The pencil beside a value a tap edits, on a card that asks for it with
/// `show_edit_icon`.
class EditIcon extends StatelessWidget {
  const EditIcon(this.scope, {super.key});
  final CardScope scope;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: MdiIcon(
      name: 'mdi:pencil-outline',
      size: 18,
      color: scope.theme.muted,
      fallback: Icons.edit_outlined,
    ),
  );
}

/// The words under a card's name: the state in Home Assistant's words, with
/// a light's brightness or a cover's position when it has one. A Tile's or a
/// Button's `state_content` picks what a light that is on shows (#2118):
/// `state` for On or `color_temp_kelvin`, which is the brightness while the
/// light shows a color.
String stateText(CardScope scope, EntityState? s, {Object? content}) {
  if (s == null) return '';
  // A text shows as it is, never as a word of Home Assistant's: "radio_bob"
  // stays that. A password shows as dots, and as many for any.
  if ((s.domain == 'input_text' || s.domain == 'text') && !s.unavailable) {
    final text = typedText(s);
    return s.attributes['mode'] == 'password' && text.isNotEmpty
        ? '\u2022' * 8
        : text;
  }
  final word = scope.manager.stateWord(
    s.domain,
    s.state,
    deviceClass: s.deviceClass,
  );
  final unit = s.attributes['unit_of_measurement'];
  if (s.domain == 'light' && s.state == 'on' && content != 'state') {
    final kelvin = s.attributes['color_temp_kelvin'];
    if (content == 'color_temp_kelvin' &&
        s.attributes['color_mode'] == 'color_temp' &&
        kelvin is num) {
      return '${kelvin.round()} K';
    }
    if (s.attributes['brightness'] case final num b) {
      return '${(b / 2.55).round()}%';
    }
  }
  // A fan's speed while it runs, as Home Assistant's tile shows it.
  if (s.domain == 'fan' && s.state == 'on' && fanHasSpeed(s)) {
    final speed = fanPercentage(s);
    if (speed != null && speed > 0) return '${speed.round()}%';
  }
  if (s.domain == 'cover' &&
      s.attributes['current_position'] is num &&
      s.state == 'open') {
    return '$word, ${s.attributes['current_position']}%';
  }
  // Home Assistant keeps the unit of a sensor that is unavailable.
  if (unit is String && unit.isNotEmpty && !s.unavailable) {
    return '${stateNumber(scope, s)} $unit';
  }
  return word;
}

final _decimalFormats = <(String?, int), NumberFormat>{};

/// Formats [value] with [decimals] places in the current locale, reusing the
/// parsed [NumberFormat] across rebuilds.
String formatDecimal(double value, int decimals) {
  final clamped = decimals.clamp(0, 10);
  final key = (Intl.defaultLocale, clamped);
  final fmt = _decimalFormats[key] ??= NumberFormat.decimalPatternDigits(
    decimalDigits: clamped,
  );
  if (_decimalFormats.length > 64) {
    _decimalFormats
      ..clear()
      ..[key] = fmt;
  }
  return fmt.format(value);
}

/// A numeric state as Home Assistant shows it: with the entity's display
/// precision when it has one, else as many decimals as it came with, in
/// the app's number format. A state that is not a number comes back as
/// it is.
String stateNumber(CardScope scope, EntityState s, {int? decimals}) {
  final v = double.tryParse(s.state);
  if (v == null || !v.isFinite) return s.state;
  final digits = decimals ?? scope.manager.precisions.value[s.entityId];
  if (digits != null) {
    return formatDecimal(v, digits);
  }
  final dot = s.state.indexOf('.');
  final given = dot < 0 ? 0 : s.state.length - dot - 1;
  return formatDecimal(v, given);
}

/// The action a tap runs: the card's `tap_action`, else a toggle for what
/// can be toggled or run, the Calendar view for a Calendar card and more
/// info for the rest. A Camera card opens full screen on its own.
Map<String, Object?>? tapAction(DashboardCard card, String? entity) {
  final own = card.config['tap_action'];
  if (own is Map) return own.cast<String, Object?>();
  return switch (defaultTapKind(card.type, entity)) {
    null || 'fullscreen' => null,
    'more-info' => const {'action': 'more-info'},
    // A text or a number, asked for under the card's name.
    'edit' => {'action': 'edit-value', 'title': ?card.name},
    // The Calendar view, on the view the card names.
    'calendar' => {
      'action': 'navigate',
      'navigation_path': calendarCardLink(card.config),
    },
    // The To-do view, on the card's list.
    'todo' => {
      'action': 'navigate',
      'navigation_path': todoCardLink(card.config),
    },
    // The Now Playing view of the kiosk's own player.
    'now-playing' => const {'action': 'player', 'command': 'now_playing'},
    // Its plugin's popup, with the card's settings. The card drawn in
    // that popup has none to open.
    'popup' =>
      card.config[pluginPopupKey] == true
          ? null
          : {'action': 'popup', 'card': card.config},
    // A script or scene runs and a button is pressed through the toggle.
    _ => const {'action': 'toggle'},
  };
}

/// The action a hold runs: the card's `hold_action`, else more info, as in
/// Home Assistant.
Map<String, Object?>? holdAction(DashboardCard card, String? entity) {
  final own = card.config['hold_action'];
  if (own is Map) return own.cast<String, Object?>();
  return defaultHoldKind(card.type, entity) == null
      ? null
      : const {'action': 'more-info'};
}

/// [action] as a gesture callback, or null when there is none to run.
VoidCallback? runCardAction(
  CardScope scope,
  Map<String, Object?>? action,
  String? id,
) {
  if (action == null || action['action'] == 'none') return null;
  return () {
    scope.feedback(TouchFeedback.tap);
    unawaited(scope.run(action, entity: id));
  };
}

/// [icon], a card's icon at an Icon scale of its own, as a child of a
/// column: drawn smaller in a column too short or too narrow for it, so a
/// large icon never runs past a card of few rows.
Widget iconInColumn(Widget icon) => Flexible(
  child: FittedBox(fit: BoxFit.scaleDown, child: icon),
);

/// The size an icon asked for at [want] is drawn at in a row [height]
/// tall and [width] wide: no taller than the row and no wider than half
/// of it, so the words beside it keep room.
double iconInRow(double want, double height, double width) =>
    math.max(0, math.min(want, math.min(height, width / 2)));

class CardDisc extends StatelessWidget {
  const CardDisc({
    super.key,
    required this.scope,
    required this.icon,
    required this.color,
    required this.active,
    this.size,
    this.flash,
  });
  final CardScope scope;
  final String icon;
  final Color color;
  final bool active;

  /// Its width and height, the usual disc's by default.
  final double? size;

  /// Optional flash effect applied to this disc.
  final FlashSpec? flash;

  @override
  Widget build(BuildContext context) {
    final d = size ?? scope.metrics.disc;
    final t = scope.theme, ctl = t.controls;
    Widget built;
    // Linen's is a rounded square, raised on a card in the skin's color and
    // flat on one of its own color, with a light tint of the color when lit.
    if (t.linen) {
      built = Container(
        width: d,
        height: d,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? t.soft(color) : t.box,
          borderRadius: BorderRadius.circular(d * linenChipRound),
          boxShadow: t.lifted ? t.linenShadow : null,
        ),
        child: MdiIcon(
          name: icon,
          size: d * .53,
          color: active ? color : t.text,
          fallback: Icons.circle_outlined,
        ),
      );
    } else {
      final discFill = t.sketch
          ? (active ? ctl.onFill(color) : null)
          : active
          ? t.soft(color)
          : t.inactive != null
          ? t.soft(t.inactive!)
          : t.box;
      built = Container(
        width: d,
        height: d,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          // Notebook discs are an ink circle, highlighted when lit. Glass discs
          // wear a subtle vertical top sheen and crisp specular ring.
          color: t.glass ? null : discFill,
          gradient: t.glass && discFill != null
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.alphaBlend(const Color(0x1EFFFFFF), discFill),
                    discFill,
                  ],
                )
              : null,
          border: t.glass
              ? Border.all(
                  color: Colors.white.withValues(alpha: active ? .44 : .30),
                  width: 1.05,
                )
              : t.sketch
              ? Border.all(color: ctl.rim ?? t.text, width: ctl.rimWidth)
              : null,
        ),
        child: MdiIcon(
          name: icon,
          size: d * .6,
          color: t.glass || t.sketch
              ? t.text
              : active
              ? color
              : t.inactive ?? t.muted,
          fallback: Icons.circle_outlined,
        ),
      );
    }
    return FlashSlot(spec: flash, preview: scope.preview, child: built);
  }
}

/// How round the corners of Linen's icon chips are, as a share of their
/// size.
const linenChipRound = .35;

/// The room a square Tile or Button card keeps around what it shows.
double squareEdge(DashboardMetrics m) => m.rowHeight < 56 ? 10 : 12;

/// The least height of a square Tile or Button card: two rows of the grid.
double squareHeight(DashboardMetrics m) => 2 * m.rowHeight + m.cardGap;

/// What a square Tile or Button card shows: its icon at the top left, its
/// corner at the top right and its name over its state at the bottom left.
/// It takes no touches but the corner's, so the card under it gets them.
class _SquareFace extends StatelessWidget {
  const _SquareFace({
    required this.scope,
    required this.icon,
    required this.name,
    required this.info,
    this.corner,
  });

  final CardScope scope;
  final Widget? icon;
  final Widget? name;
  final Widget? info;
  final Widget? corner;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(squareEdge(scope.metrics)),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The icon gives up its size in a card too short for it.
        Flexible(
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (icon case final icon?)
                  Flexible(
                    child: IgnorePointer(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: icon,
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                // Left out of a card too narrow for both, as a quarter of a
                // phone's screen, where the icon says more.
                if (corner case final corner?
                    when icon == null ||
                        box.maxWidth >= scope.metrics.disc * 1.6)
                  corner,
              ],
            ),
          ),
        ),
        if (name != null || info != null)
          IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(
                left: 2,
                right: 2,
                top: scope.metrics.gap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [?name, ?info],
              ),
            ),
          ),
      ],
    ),
  );
}

/// The top right corner of a square Tile card, from its `corner`: an icon
/// alone (`icon`), the icon of another entity in its state's color
/// (`entity`), a button that runs an action (`button`) or a switch
/// (`switch`), each for `corner_entity` or the card's own entity.
class _TileCorner extends StatelessWidget {
  const _TileCorner(this.card, this.scope);

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final kind = card.config['corner'];
    final t = scope.theme, m = scope.metrics, size = m.disc;
    final own = switch (textOf(card.config['corner_icon'])?.trim()) {
      final String name when name.isNotEmpty => name,
      _ => null,
    };
    final glyph = m.rowHeight < 56 ? 18.0 : 20.0;
    if (kind == 'icon') {
      return IgnorePointer(
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: MdiIcon(
              name: own ?? 'mdi:chevron-right',
              size: glyph,
              color: t.muted.withValues(alpha: t.muted.a * .8),
              fallback: Icons.chevron_right,
            ),
          ),
        ),
      );
    }
    final id = textOf(card.config['corner_entity']) ?? card.entity;
    return _Watch(scope, id, (context, s) {
      final on = entityIsActive(s);
      final down = s == null || s.unavailable;
      final label = scope.nameOf(s) ?? id ?? '';
      final action = card.config['corner_action'];
      VoidCallback? run(Map<String, Object?> usual) => runCardAction(
        scope,
        action is Map ? action.cast<String, Object?>() : usual,
        id,
      );
      if (kind == 'switch') {
        return SizedBox(
          height: size,
          child: Center(
            child: DashboardSwitch(
              scope: scope,
              value: on,
              accent: t.domainColor(s),
              onChanged: down
                  ? null
                  : (_) => runCardAction(scope, const {
                      'action': 'toggle',
                    }, id)?.call(),
            ),
          ),
        );
      }
      if (kind == 'entity') {
        return Semantics(
          button: true,
          label: label,
          child: InkResponse(
            radius: size / 2,
            onTap: run(const {'action': 'more-info'}),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: MdiIcon(
                  name:
                      own ??
                      s?.icon ??
                      domainIcon(s, fallbackDomain: id?.split('.').first),
                  size: glyph,
                  color: down
                      ? t.muted.withValues(alpha: t.muted.a * .5)
                      : on || wearsStateColor(s)
                      ? t.domainColor(s)
                      : t.muted,
                  fallback: Icons.circle_outlined,
                ),
              ),
            ),
          ),
        );
      }
      final ctl = t.controls, box = Size.square(size);
      final accent = t.domainColor(s);
      // A lock's button shows what a tap does to it. A lock counts as on
      // while it is unlocked, so its button is filled then.
      final icon =
          own ??
          switch (s?.domain) {
            'lock' =>
              s?.state == 'locked' ? 'mdi:lock-open-variant' : 'mdi:lock',
            'media_player' => on ? 'mdi:pause' : 'mdi:play',
            'cover' => on ? 'mdi:arrow-down' : 'mdi:arrow-up',
            'script' || 'scene' || 'button' || 'input_button' => 'mdi:play',
            _ => 'mdi:power',
          };
      final tap = run(const {'action': 'toggle'});
      return Semantics(
        button: true,
        toggled: on,
        label: label,
        child: SizedBox.square(
          dimension: size,
          child: LiftedControl(
            theme: t,
            corners: ctl.corners(box),
            child: Material(
              color: ctl.fillFor(on, accent),

              shape: ctl.shape(box, on: on, accent: accent),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: down && action is! Map ? null : tap,
                child: Center(
                  child: MdiIcon(
                    name: icon,
                    size: glyph,
                    color: on ? ctl.onIcon(accent) : ctl.icon,
                    fallback: Icons.power_settings_new,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// The height of a Tile card sized to its content at [width], as its icon,
/// lines and feature rows stand.
double tileCardHeight(DashboardCard card, double width, DashboardMetrics m) {
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final vertical = card.config['vertical'] == true || card.squareTile;
  final features = [
    if (card.config['features'] case final List list)
      for (final f in list)
        if (f is Map && _TileCard._drawn.contains(f['type'])) f,
  ].take(maxTileFeatures).length;
  final inline = card.featuresInline && features > 0;
  final runs = const {
    'script',
    'scene',
    'button',
    'input_button',
  }.contains(card.entity?.split('.').first);
  final hasName = showsOwnName(card.config);
  final hasInfo =
      !runs &&
      card.config['hide_state'] != true &&
      (!card.showsTextField ||
          const {
            'last_changed',
            'entities',
          }.contains(card.config['state_content']));
  var disc = m.disc * m.iconScale;
  if (disc > m.disc) {
    final room = vertical ? width - 2 * m.inset : (width - 2 * m.inset) / 2;
    disc = math.max(m.disc, math.min(disc, room));
  }
  if (card.squareTile) {
    final lines =
        (hasName ? m.name * 1.25 : 0.0) + (hasInfo ? m.state * 1.25 : 0.0);
    final pad = squareEdge(m);
    return math.max(
          squareHeight(m),
          2 * pad + disc + (lines > 0 ? m.gap + lines : 0.0),
        ) +
        features * (m.featureHeight + pad);
  }
  if (!vertical) {
    final head = math.max(m.rowHeight, disc + 2 * m.inset);
    if (inline) return head;
    return head + features * (m.featureHeight + m.inset);
  }
  final lines =
      (hasName ? m.name * 1.25 : 0.0) + (hasInfo ? m.state * 1.25 : 0.0);
  final head = 2 * m.inset + disc + (lines > 0 ? m.gap + lines : 0.0);
  return head + features * (m.featureHeight + m.inset);
}

class _TileCard extends StatelessWidget {
  const _TileCard(this.card, this.scope);
  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) => _Watch(scope, card.entity, (
    context,
    s,
  ) {
    final m = scope.metrics, t = scope.theme;
    final own = t.namedColor(card.config['color']);
    final color = own ?? t.domainColor(s);
    // A script, scene or button runs rather than stays on: with a color
    // of its own its icon wears it, as a Mushroom template card's does,
    // and it shows no state.
    final runs = const {
      'script',
      'scene',
      'button',
      'input_button',
    }.contains(card.entity?.split('.').first);
    // A lock wears its state's color, locked or not: green locked, red
    // unlocked, as Home Assistant's tile. A battery wears its level's.
    final active =
        entityIsActive(s) || (runs && own != null) || wearsStateColor(s);
    final features = [
      if (card.config['features'] case final List list)
        for (final f in list)
          if (f is Map && _drawn.contains(f['type'])) f.cast<String, Object?>(),
    ].take(maxTileFeatures).toList();
    // The first feature beside the name, as Home Assistant's
    // features_position: inline, the others left out as it does.
    final inline = card.featuresInline && features.isNotEmpty;
    // What shows under the name, as Home Assistant's tile `hide_state`
    // and `state_content`: the state, when it last changed, or nothing. For
    // a light it can name what its state shows too.
    // A Text input field has the text already.
    final state =
        runs || card.config['hide_state'] == true || card.showsTextField
        ? ''
        : stateText(scope, s, content: card.config['state_content']);
    final readings = card.config['state_content'] == 'entities';
    final Widget? info =
        (runs && !readings) || card.config['hide_state'] == true
        ? null
        : card.config['state_content'] == 'entities'
        ? EntityReadings(
            scope: scope,
            rows: card.config['state_entities'],
            dot: textOf(card.config['dot_entity']),
            style: scope.secondaryText,
          )
        : card.config['state_content'] == 'last_changed'
        ? (s?.lastChanged == null
              ? null
              : ChangedAgoBuilder(
                  since: s?.lastChanged,
                  preview: scope.preview,
                  builder: (context, ago) => Text(
                    ago,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.secondaryText,
                  ),
                ))
        : state.isEmpty
        ? null
        : Text(
            state,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: scope.secondaryText,
          );
    // Show entity picture: a person's photo in place of the icon, as Home
    // Assistant's tile, unless the card has an icon of its own.
    final picture =
        card.config['show_entity_picture'] == true && card.icon == null
        ? entityPictureOf(s)
        : null;
    // The icon's disc, or the picture in its place, [size] across.
    Widget discAt(double size) {
      final icon = CardDisc(
        scope: scope,
        icon:
            card.icon ??
            s?.icon ??
            domainIcon(s, fallbackDomain: card.entity?.split('.').first),
        color: color,
        // A color rule's color shows whatever the state.
        active: active || card.holdsColor,
        size: size,
      );
      final shown = picture == null
          ? icon
          : EntityPicture(
              scope: scope,
              picture: picture,
              size: size,
              fallback: icon,
            );
      return FlashSlot(
        spec: card.ruled?.iconFlash,
        preview: scope.preview,
        child: shown,
      );
    }

    // The card's own Icon scale: the disc at it, and never past the room
    // the card's rows leave it.
    final scaled = m.iconScale != 1;
    final want = m.disc * m.iconScale;
    // No name with Show name off or a `name` of no text, as Home
    // Assistant's tile draws `name: ""`: the state stands alone.
    final name = !showsOwnName(card.config)
        ? null
        : Text(
            card.name ?? scope.nameOf(s) ?? card.entity ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: scope.titleText,
          );
    final auto = card.autoHeight;
    // A vertical tile stacks its icon over its name, centered across
    // the card, as Home Assistant's tile with `vertical`.
    Widget row(double size) => Row(
      children: [
        discAt(size),
        SizedBox(width: m.inset),
        Expanded(
          child: Column(
            mainAxisSize: auto ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [?name, ?info],
          ),
        ),
      ],
    );
    final square = card.squareTile;
    final vertical = card.config['vertical'] == true && !square;
    final around = square ? squareEdge(m) : m.inset;
    final Widget top = square
        ? _SquareFace(
            scope: scope,
            icon: discAt(want),
            name: name,
            info: info,
            corner:
                const {
                  'icon',
                  'entity',
                  'button',
                  'switch',
                }.contains(card.config['corner'])
                ? _TileCorner(card, scope)
                : null,
          )
        : vertical
        ? Container(
            width: double.infinity,
            // A scaled disc keeps a little room from the card's edges.
            padding: !auto && scaled
                ? EdgeInsets.symmetric(vertical: m.gap / 2)
                : null,
            child: Column(
              mainAxisSize: auto ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (scaled)
                  auto
                      ? FittedBox(fit: BoxFit.scaleDown, child: discAt(want))
                      : iconInColumn(discAt(want))
                else
                  discAt(m.disc),
                if (name != null || info != null) SizedBox(height: m.gap),
                if (name != null)
                  DefaultTextStyle.merge(
                    textAlign: TextAlign.center,
                    child: name,
                  ),
                if (info != null)
                  DefaultTextStyle.merge(
                    textAlign: TextAlign.center,
                    child: info,
                  ),
              ],
            ),
          )
        : scaled
        ? LayoutBuilder(
            builder: (context, box) => row(
              auto
                  ? math.max(0, math.min(want, box.maxWidth / 2))
                  : iconInRow(want, box.maxHeight - m.gap, box.maxWidth),
            ),
          )
        : row(m.disc);
    final stack = Stack(
      children: [
        Positioned.fill(
          child: InkWell(
            onTap: runCardAction(
              scope,
              tapAction(card, card.entity),
              card.entity,
            ),
            onLongPress: runCardAction(
              scope,
              holdAction(card, card.entity),
              card.entity,
            ),
          ),
        ),
        if (inline)
          // The name keeps three fifths of the row, so a longer
          // one still reads beside the bar.
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: auto ? m.rowHeight : 0),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: auto ? m.inset : 0),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: IgnorePointer(
                      child: Padding(
                        padding: EdgeInsets.only(left: m.inset),
                        child: top,
                      ),
                    ),
                  ),
                  SizedBox(width: m.gap),
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: EdgeInsets.only(right: m.inset),
                      child: SizedBox(
                        height: m.featureHeight,
                        child: _feature(features.first, s, color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (auto)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (square)
                LayoutBuilder(
                  builder: (context, box) => SizedBox(
                    height:
                        tileCardHeight(card, box.maxWidth, m) -
                        features.length * (m.featureHeight + around),
                    child: top,
                  ),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: vertical ? 0 : m.rowHeight,
                  ),
                  child: IgnorePointer(
                    child: Padding(
                      padding: EdgeInsets.all(m.inset),
                      child: top,
                    ),
                  ),
                ),
              for (final f in features)
                Padding(
                  padding: EdgeInsets.fromLTRB(around, 0, around, around),
                  child: SizedBox(
                    height: m.featureHeight,
                    child: _feature(f, s, color),
                  ),
                ),
            ],
          )
        else
          Column(
            children: [
              Expanded(
                child: square
                    ? top
                    : IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: m.inset),
                          // Over its features the disc keeps the card's
                          // inset from the top, as it does from the side:
                          // the row stands at the top of the room it has,
                          // one row of the grid tall, or as tall as its
                          // two lines at a larger Text scale. A stacked
                          // tile and a disc at its own Icon scale take the
                          // whole room.
                          child: features.isEmpty || vertical || scaled
                              ? top
                              : Align(
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: math.max(
                                        m.rowHeight,
                                        (m.name + m.state) * 1.5,
                                      ),
                                    ),
                                    child: top,
                                  ),
                                ),
                        ),
                      ),
              ),
              for (final f in features)
                Padding(
                  padding: EdgeInsets.fromLTRB(around, 0, around, around),
                  child: SizedBox(
                    height: m.featureHeight,
                    child: _feature(f, s, color),
                  ),
                ),
            ],
          ),
      ],
    );
    return CardShell(
      scope: scope,
      on: active,
      unavailable: s?.unavailable ?? false,
      child: Opacity(
        opacity: s == null || s.unavailable ? .5 : 1,
        child: Material(
          type: MaterialType.transparency,
          // The ink lies under the whole card, so a press lights the
          // card behind its feature rows too. The rows sit above it and
          // take their own taps, and the name lets taps through.
          child: auto && !square ? reportCardHeight(card, stack) : stack,
        ),
      ),
    );
  });

  static const _drawn = {
    'light-brightness',
    'cover-open-close',
    'select-options',
    'fan-speed',
    ...tileFeatureWidgets,
  };

  Widget _feature(Map<String, Object?> feature, EntityState? s, Color color) =>
      switch (feature['type']) {
        final String type when tileFeatureWidgets.contains(type) => tileFeature(
          scope,
          feature,
          card.entity,
          s,
          color,
          name: card.name,
        ),
        // Home Assistant's select options: the option now, which opens the
        // list of the others.
        'select-options' => ModeDropdown(
          scope: scope,
          modes: selectOptions(s),
          // Empty while none is picked, as Home Assistant's is.
          current: s?.pickedOption,
          label: (o) => o,
          title: null,
          featureIcon: 'mdi:format-list-bulleted',
          onPick: (o) => s == null ? null : pickSelectOption(scope, s, o),
          enabled: s != null && !s.unavailable,
        ),
        'light-brightness' => BrightnessFeature(
          scope: scope,
          entity: card.entity,
          state: s,
          color: color,
        ),
        'fan-speed' => FanSpeedFeature(
          scope: scope,
          entity: card.entity,
          state: s,
          color: color,
        ),
        _ => _CoverFeature(
          scope: scope,
          feature: feature,
          entity: card.entity,
          state: s,
          color: color,
        ),
      };
}

/// Light brightness: drag or tap along the bar, the light getting one call
/// when the finger lifts.
class BrightnessFeature extends StatelessWidget {
  const BrightnessFeature({
    super.key,
    required this.scope,
    required this.entity,
    required this.state,
    required this.color,
  });
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;

  double get _value {
    final s = state;
    if (s == null || s.state != 'on') return 0;
    final b = s.attributes['brightness'];
    return b is num ? (b / 255).clamp(0, 1).toDouble() : 1;
  }

  @override
  Widget build(BuildContext context) => FeatureSlider(
    scope: scope,
    value: _value,
    color: color,
    onSet: (fraction) {
      final id = entity;
      if (id == null) return;
      final pct = (fraction * 100).round().clamp(0, 100);
      unawaited(
        scope.run({
          'action': 'perform-action',
          'perform_action': pct == 0 ? 'light.turn_off' : 'light.turn_on',
          'target': {'entity_id': id},
          if (pct > 0) 'data': {'brightness_pct': pct},
        }),
      );
    },
  );
}

/// Fan speed, as Home Assistant's fan-speed feature: a button for off and
/// one for each speed while the fan has four or fewer, the one it runs at
/// filled, and a bar to drag for a fan with more. A fan that takes no
/// speed has off and on. A fan that runs in a preset mode, such as auto,
/// reports no speed, and none is filled. With [bar] it is a bar whatever
/// the number of speeds, for a row too narrow for the buttons.
class FanSpeedFeature extends StatelessWidget {
  const FanSpeedFeature({
    super.key,
    required this.scope,
    required this.entity,
    required this.state,
    required this.color,
    this.bar = false,
  });
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;
  final bool bar;

  void _set(int percentage) {
    final s = state;
    if (s == null) return;
    unawaited(scope.run(fanSpeedAction(s, percentage)));
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final count = fanSpeedCount(s);
    final now = fanPercentage(s);
    final down = s == null || s.unavailable || entity == null;
    if (bar || count > 4) {
      return FeatureSlider(
        scope: scope,
        value: (now ?? 0) / 100,
        // On in a preset mode that reports no speed.
        unset: now == null,
        enabled: !down,
        color: color,
        // To the nearest of the fan's own speeds.
        onSet: (fraction) => _set(fanSpeedAt(s, fraction)),
      );
    }
    final speeds = fanSpeeds(count);
    // None is picked while the fan runs at no speed of its own, as in a
    // preset mode.
    final current = down || now == null ? -1 : fanSpeedIndex(now, count);
    return Row(
      spacing: featureButtonGap,
      children: [
        for (final (i, percentage) in speeds.indexed)
          Expanded(
            child: ModeButton(
              key: ValueKey('fan-speed-$percentage'),
              scope: scope,
              icon: i == 0
                  ? 'mdi:fan-off'
                  : count == 1
                  ? 'mdi:fan'
                  : i <= 3
                  ? 'mdi:fan-speed-$i'
                  : 'mdi:fan-plus',
              label: i == 0
                  ? scope.manager.stateWord('fan', 'off')
                  : count == 1
                  ? scope.manager.stateWord('fan', 'on')
                  : '$percentage%',
              on: i == current,
              // Off is muted, as a thermostat's.
              color: i == 0 ? scope.theme.muted : color,
              onTap: down ? null : scope.tapped(() => _set(percentage)),
            ),
          ),
      ],
    );
  }
}

/// A bar a card's control sets by a drag or a tap, in the theme's control
/// look: a track, a fill in the color of what it drives and a knob. The
/// bar follows the finger, with a tick each tenth, and [onSet] gets the
/// fraction once when the finger lifts.
class FeatureSlider extends StatefulWidget {
  const FeatureSlider({
    super.key,
    required this.scope,
    required this.value,
    required this.color,
    required this.onSet,
    this.gradient,
    this.unset = false,
    this.enabled = true,
    this.showValue = false,
    this.describe,
  });
  final CardScope scope;

  /// From 0 to 1.
  final double value;

  /// What a screen reader says for a value from 0 to 1, a percent of the
  /// bar unless set, such as the volume a part of the range sets.
  final String Function(double value)? describe;
  final Color color;
  final ValueChanged<double> onSet;

  /// The colors along the bar, such as a light's color temperatures from
  /// warm to cool. The bar then shows them in place of a fill, with a
  /// knob at the value.
  final List<Color>? gradient;

  /// Whether the value is not known, as a light's color temperature while
  /// it shows a color: the bar then has no fill and no knob.
  final bool unset;

  /// Whether a drag or a tap sets the bar.
  final bool enabled;

  /// Whether the value stands at the end of the bar in every skin. Linen
  /// always writes it there.
  final bool showValue;

  @override
  State<FeatureSlider> createState() => _FeatureSliderState();
}

/// Where a slider's last drag or tap ended, shown in place of the state
/// until Home Assistant reports the change, so the bar does not jump back
/// to the old value and then on to the new one. The state taking any
/// other value ends it, as does no change within 5 s, as when a fan
/// rounds the pick to the speed it already runs at.
class SentLevel {
  double? _sent;
  double? _from;
  Timer? _expiry;

  /// Holds [fraction], sent with the state at [live]. A pick the state is
  /// already at changes nothing to wait for. [expired] rebuilds the bar
  /// once the hold runs out.
  void sent(double fraction, double live, VoidCallback expired) {
    clear();
    if ((live - fraction).abs() < .02) return;
    _sent = fraction;
    _from = live;
    _expiry = Timer(const Duration(seconds: 5), () {
      _sent = null;
      expired();
    });
  }

  /// What the bar shows with the state at [live].
  double of(double live) {
    final s = _sent;
    if (s != null && ((live - s).abs() < .02 || live != _from)) clear();
    return _sent ?? live;
  }

  bool get held => _sent != null;

  void clear() {
    _expiry?.cancel();
    _expiry = null;
    _sent = null;
  }
}

class _FeatureSliderState extends State<FeatureSlider> {
  double? _dragging;
  final _held = SentLevel();
  late final _ticks = StepTicks(
    () => widget.scope.feedback(TouchFeedback.tick),
  );

  @override
  void dispose() {
    _held.clear();
    super.dispose();
  }

  void _drag(double v) {
    _ticks.move(v);
    setState(() => _dragging = v);
  }

  void _set(double fraction) {
    setState(() {
      _dragging = null;
      _held.sent(fraction, widget.value, () {
        if (mounted) setState(() {});
      });
    });
    widget.onSet(fraction);
  }

  static Color _inkOn(Color fill) => fill.computeLuminance() > .3
      ? const Color(0xDE000000)
      : const Color(0xFFFFFFFF);

  /// The bar clipped to its corners, over a shadow where the skin lifts
  /// its controls.
  Widget _raised(BorderRadius corners, Widget bar) => LiftedControl(
    theme: widget.scope.theme,
    corners: corners,
    child: ClipRRect(borderRadius: corners, child: bar),
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.scope.theme, ctl = t.controls;
    final value = _dragging ?? _held.of(widget.value);
    final gradient = widget.gradient;
    // A value not known shows once a finger gives the bar one.
    final shown = _dragging != null || _held.held || !widget.unset;
    // How much of the bar's end its value takes with the handle clear of it.
    final valueRoom = 12 + widget.scope.metrics.state * 2.3;
    // A drag on the slider moves it, never a Compass swipe. Isolated in its
    // own repaint boundary so dragging only repaints the slider bar.
    return RepaintBoundary(
      child: CompassClaimTouches(
        child: LayoutBuilder(
        builder: (context, box) {
          double at(Offset p) => (p.dx / box.maxWidth).clamp(0, 1).toDouble();
          // Past there the value stands on the fill, before the handle.
          final rest = box.maxWidth * (1 - value);
          final onFill = widget.showValue && rest < valueRoom;
          return Semantics(
            slider: true,
            value: widget.describe?.call(value) ?? '${(value * 100).round()}%',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: !widget.enabled
                  ? null
                  : (d) => _drag(at(d.localPosition)),
              onHorizontalDragUpdate: !widget.enabled
                  ? null
                  : (d) => _drag(at(d.localPosition)),
              onHorizontalDragEnd: !widget.enabled
                  ? null
                  : (_) {
                      _ticks.end();
                      _set(_dragging ?? value);
                    },
              onTapUp: !widget.enabled
                  ? null
                  : (d) {
                      widget.scope.feedback(TouchFeedback.tap);
                      _set(at(d.localPosition));
                    },
              child: _raised(
                ctl.corners(box.biggest),
                Stack(
                  children: [
                    Positioned.fill(
                      child: gradient == null
                          ? ColoredBox(color: ctl.track)
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: gradient),
                              ),
                            ),
                    ),
                    if (gradient == null && !shown)
                      const SizedBox.shrink()
                    else if (gradient == null)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: box.maxWidth * value,
                        child: ColoredBox(color: ctl.sliderFill(widget.color)),
                      ),
                    if (shown)
                      Positioned(
                        left: (box.maxWidth * value - 10).clamp(
                          6,
                          box.maxWidth - 10,
                        ),
                        top: gradient == null ? 9 : 6,
                        bottom: gradient == null ? 9 : 6,
                        width: gradient == null ? 4 : 5,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            // White with a dark edge reads on every color
                            // of a gradient.
                            color: gradient == null
                                ? ctl.knob(widget.color)
                                : const Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.circular(2.5),
                            border: gradient == null
                                ? null
                                : Border.all(
                                    color: const Color(0x8A000000),
                                    width: 1,
                                  ),
                          ),
                        ),
                      ),
                    // The rim on top, so the fill stays inside it.
                    if (ctl.rim != null)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: ctl.shape(box.biggest),
                          ),
                        ),
                      ),
                    // Linen writes the value at the end of a bar with room
                    // for it.
                    if ((t.linen || widget.showValue) &&
                        gradient == null &&
                        shown &&
                        box.maxWidth >= 84)
                      Positioned(
                        right: onFill ? math.max(10, rest + 10) + 6 : 12,
                        top: 0,
                        bottom: 0,
                        child: ExcludeSemantics(
                          child: Center(
                            child: Text(
                              widget.describe?.call(value) ??
                                  '${(value * 100).round()}%',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: widget.scope.metrics.state,
                                fontWeight: FontWeight.w600,
                                color: t.linen
                                    ? t.muted
                                    : onFill
                                    ? _inkOn(
                                        Color.alphaBlend(
                                          ctl.sliderFill(widget.color),
                                          (t.dialog ?? t.card).withValues(
                                            alpha: 1,
                                          ),
                                        ),
                                      )
                                    : t.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }
}

/// Cover open and close: open, stop and close side by side. Open and
/// Close ask first when the [feature]'s `confirmation` says so.
class _CoverFeature extends StatelessWidget {
  const _CoverFeature({
    required this.scope,
    required this.feature,
    required this.entity,
    required this.state,
    required this.color,
  });
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ctl = scope.theme.controls;
    // As tall as the feature row: the corners follow its height.
    final size = Size.square(scope.metrics.featureHeight);
    final shape = ctl.shape(size);
    Widget button(String icon, String service, String label) => Expanded(
      child: LiftedControl(
        theme: scope.theme,
        corners: ctl.corners(size),
        child: Material(
          color: ctl.fill,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: entity == null
                ? null
                : scope.tapped(
                    () => unawaited(
                      scope.run({
                        'action': 'perform-action',
                        'perform_action': 'cover.$service',
                        'target': {'entity_id': entity},
                        'confirmation': ?coverConfirmation(
                          feature['confirmation'],
                          service,
                        ),
                      }),
                    ),
                  ),
            child: Semantics(
              button: true,
              label: label,
              child: Center(
                child: MdiIcon(
                  name: icon,
                  size: 22,
                  color: ctl.icon,
                  fallback: Icons.circle_outlined,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      spacing: featureButtonGap,
      children: [
        button('mdi:arrow-up', 'open_cover', 'Open'),
        button('mdi:stop', 'stop_cover', 'Stop'),
        button('mdi:arrow-down', 'close_cover', 'Close'),
      ],
    );
  }
}

/// The height of a Button card sized to its content: its icon over its
/// name with room around them, as a Mushroom template card stands, a line
/// more with its state, or one row for the horizontal layout.
double buttonHeight(DashboardCard card, DashboardMetrics m, [double? width]) {
  final shown = card.config['show_icon'] != false;
  final usual = m.disc * .7;
  final horizontal = card.config['layout'] == 'horizontal';
  if (card.squareTile) {
    final lines =
        (card.config['show_name'] == false ? 0.0 : m.name * 1.25) +
        (card.config['show_state'] == true ? m.state * 1.25 : 0.0);
    return math.max(
      squareHeight(m),
      2 * squareEdge(m) +
          (shown ? math.max(m.disc, m.disc * m.iconScale) : 0) +
          (lines > 0 ? m.gap + lines : 0),
    );
  }
  // The icon as the card draws it. A larger one is held to the card's
  // width, half of it beside the name, so a narrow card does not grow for
  // an icon it cannot draw.
  var icon = buttonIconSize(m);
  if (width != null && icon > usual) {
    final room = horizontal ? (width - 2 * m.pad) / 2 : width - 2 * m.inset;
    icon = math.max(usual, math.min(icon, room));
  }
  if (horizontal) {
    return math.max(m.rowHeight, shown ? icon + 2 * m.inset + m.gap : 0);
  }
  final base = m.rowHeight < 56 ? 72.0 : 84.0;
  final state = card.config['show_state'] == true ? m.state * 1.5 : 0;
  final hidden = shown ? 0 : usual + m.gap;
  final name = card.config['show_name'] == false ? m.name * 1.3 : 0;
  // What the card's own Icon scale adds to its icon, or takes from it.
  final scaled = shown ? icon - usual : 0;
  return math.max(m.rowHeight, base + state - hidden - name + scaled);
}

/// A Button card's icon: seven tenths of a disc, at the card's own Icon
/// scale.
double buttonIconSize(DashboardMetrics m) => m.disc * .7 * m.iconScale;

class _ButtonCard extends StatelessWidget {
  const _ButtonCard(this.card, this.scope);
  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) => _Watch(scope, card.entity, (
    context,
    s,
  ) {
    final m = scope.metrics, t = scope.theme;
    final color = t.namedColor(card.config['color']) ?? t.domainColor(s);
    // Home Assistant's button `show_icon`, `show_name` and
    // `show_state`, and a Mushroom template card's `layout`. A light's state
    // takes a Tile's `state_content`.
    final square = card.squareTile;
    final horizontal = card.config['layout'] == 'horizontal' || square;
    // Linen's icon beside a name stands in a chip, as a tile's does.
    final chip = square || (horizontal && t.linen);
    // The card's own Icon scale: the icon at it, and never past the room
    // a card of set rows leaves it.
    final scaled = m.iconScale != 1;
    final shown = card.config['show_icon'] != false;
    final iconName =
        card.icon ??
        s?.icon ??
        domainIcon(s, fallbackDomain: card.entity?.split('.').first);
    Widget iconAt(double size) => FlashSlot(
      spec: card.ruled?.iconFlash,
      preview: scope.preview,
      child: chip
          ? CardDisc(
              scope: scope,
              icon: iconName,
              color: color,
              active: true,
              size: size,
            )
          : MdiIcon(
              name: iconName,
              size: size,
              color: color,
              fallback: Icons.touch_app_outlined,
            ),
    );
    final iconSize = chip ? m.disc * m.iconScale : buttonIconSize(m);
    final nameWidget = card.config['show_name'] == false
        ? null
        : Text(
            card.name ?? scope.nameOf(s) ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: horizontal ? TextAlign.start : TextAlign.center,
            style: scope.titleText,
          );
    final stateWidget = card.config['show_state'] == true && s != null
        ? Text(
            stateText(scope, s, content: card.config['state_content']),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: scope.secondaryText,
          )
        : null;
    Widget row(double size) => Row(
      children: [
        if (shown) iconAt(size),
        if (shown && (nameWidget != null || stateWidget != null))
          SizedBox(width: m.inset),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [?nameWidget, ?stateWidget],
          ),
        ),
      ],
    );
    // A plain icon beside the name keeps the room words keep from the
    // card's side. Under its icon the name is centered in the card, so
    // the room around them is what the card has left, and never less
    // than a gap.
    final around = square
        ? EdgeInsets.zero
        : chip
        ? EdgeInsets.symmetric(horizontal: m.inset)
        : horizontal
        ? EdgeInsets.symmetric(horizontal: m.pad, vertical: m.inset)
        : EdgeInsets.symmetric(horizontal: m.inset, vertical: m.gap);
    return CardShell(
      scope: scope,
      on: entityIsActive(s),
      unavailable: s?.unavailable ?? false,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: runCardAction(
            scope,
            tapAction(card, card.entity),
            card.entity,
          ),
          onLongPress: runCardAction(
            scope,
            holdAction(card, card.entity),
            card.entity,
          ),
          child: Padding(
            padding: around,
            child: square
                ? _SquareFace(
                    scope: scope,
                    icon: shown ? iconAt(iconSize) : null,
                    name: nameWidget,
                    info: stateWidget,
                  )
                : horizontal
                ? scaled && shown
                      ? LayoutBuilder(
                          builder: (context, box) => row(
                            iconInRow(iconSize, box.maxHeight, box.maxWidth),
                          ),
                        )
                      : row(iconSize)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (shown && scaled)
                        iconInColumn(iconAt(buttonIconSize(m)))
                      else if (shown)
                        iconAt(buttonIconSize(m)),
                      if (shown && nameWidget != null)
                        SizedBox(height: m.gap + 4),
                      ?nameWidget,
                      ?stateWidget,
                    ],
                  ),
          ),
        ),
      ),
    );
  });
}

/// The room a heading keeps at its sides.
const _headingSide = 4.0;

class _HeadingCard extends StatelessWidget {
  const _HeadingCard(this.card, this.scope);
  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    // Home Assistant's heading_style: a subtitle is smaller, medium weight
    // and in the secondary text color.
    final subtitle = card.config['heading_style'] == 'subtitle';
    final align = card.config['alignment'];
    // Both are bold on Linen.
    final linen = scope.theme.linen;
    final size = scope.metrics.title * (subtitle ? .8 : 1);
    final color = scope.theme.headingColor(subtitle: subtitle);
    final text = '${card.config['heading'] ?? ''}';
    // Home Assistant's icon: before the text, a little larger than it and
    // in its color.
    final icon = switch (textOf(card.config['icon'])?.trim()) {
      final String name when name.isNotEmpty => name,
      _ => null,
    };
    final words = Align(
      alignment: align == 'center'
          ? Alignment.center
          : align == 'end'
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _headingSide),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              MdiIcon(
                name: icon,
                size: size * 1.15,
                color: color,
                fallback: Icons.circle_outlined,
              ),
              if (text.isNotEmpty) SizedBox(width: size * .45),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: size,
                  fontWeight: linen
                      ? FontWeight.w700
                      : subtitle
                      ? FontWeight.w500
                      : FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // Its entities' readings, or how many of them are on, at its end.
    final info = card.config['info'];
    if (info != 'entities' && info != 'count') return words;
    final gap = scope.metrics.gap;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(child: words),
          SizedBox(width: gap),
          ConstrainedBox(
            // Never wider than the heading, which page dots can narrow.
            constraints: BoxConstraints(
              maxWidth: math.max(
                0,
                math.min(
                  MediaQuery.sizeOf(context).width / 2,
                  box.maxWidth - gap,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(right: _headingSide),
              child: EntityReadings(
                scope: scope,
                rows: card.config['entities'],
                count: info == 'count',
                dot: textOf(card.config['dot_entity']),
                style: scope.secondaryText.copyWith(
                  fontSize: scope.metrics.state + .5,
                  color: scope.theme.wood
                      ? scope.theme.text
                      : scope.theme.muted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorCard extends StatelessWidget {
  const _SensorCard(this.card, this.scope);
  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) => _Watch(scope, card.entity, (
    context,
    s,
  ) {
    final m = scope.metrics, t = scope.theme;
    final unit = s?.attributes['unit_of_measurement'];
    return CardShell(
      scope: scope,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: runCardAction(
            scope,
            tapAction(card, card.entity),
            card.entity,
          ),
          onLongPress: runCardAction(
            scope,
            holdAction(card, card.entity),
            card.entity,
          ),
          child: Padding(
            padding: EdgeInsets.all(m.pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  card.name ?? scope.nameOf(s) ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scope.secondaryText,
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: s == null
                            ? ''
                            : s.unavailable
                            ? stateText(scope, s)
                            : stateNumber(scope, s),
                        style: TextStyle(
                          fontSize: m.title * 1.3,
                          fontWeight: FontWeight.w500,
                          color: t.text,
                        ),
                      ),
                      if (unit is String && !(s?.unavailable ?? true))
                        TextSpan(text: ' $unit', style: scope.secondaryText),
                    ],
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  });
}

/// An Entities card's height with no rows of its own: its title, if it
/// has one, over a line for each entity, as Home Assistant sizes it.
double entitiesHeight(DashboardCard card, DashboardMetrics m) {
  final title = card.config['title'];
  return 2 * entitiesEdge(m) +
      (title is String && title.trim().isNotEmpty ? m.rowHeight - m.gap : 0) +
      math.max(1, card.entityRows.length) * entityLineHeight(m);
}

/// The room an Entities card keeps over its first line and under its
/// last: with what a line leaves around its icon, the icon stands as far
/// from the card's top as from its side.
double entitiesEdge(DashboardMetrics m) =>
    math.max(0, m.pad - (entityLineHeight(m) - _entityIcon * m.iconScale) / 2);

/// An Entities card's icon, and the picture that can stand in its place.
const _entityIcon = 24.0;
const _entityPicture = 30.0;

/// One entity's line in an Entities card: tall enough for its icon, or
/// the picture in its place, at the card's own Icon scale.
double entityLineHeight(DashboardMetrics m) =>
    math.max(m.rowHeight * .9, _entityPicture * m.iconScale + m.gap);

class _EntitiesCard extends StatelessWidget {
  const _EntitiesCard(this.card, this.scope);
  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics, t = scope.theme;
    final title = card.config['title'];
    // The card's own Icon scale. In a card of set rows an icon is never
    // taller than its line.
    final scaled = m.iconScale != 1;
    Widget fit(Widget icon) =>
        scaled ? FittedBox(fit: BoxFit.scaleDown, child: icon) : icon;
    return CardShell(
      scope: scope,
      clip: false,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: m.pad,
          vertical: entitiesEdge(m),
        ),
        child: Column(
          children: [
            if (title is String && title.trim().isNotEmpty)
              SizedBox(
                height: m.rowHeight - m.gap,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(title, style: scope.titleText),
                ),
              ),
            for (final row in card.entityRows)
              Expanded(
                child: _Watch(scope, row['entity'] as String, (context, s) {
                  final toggle = const {
                    'light',
                    'switch',
                    'input_boolean',
                    'fan',
                  }.contains(s?.domain);
                  final id = row['entity'] as String;
                  // What the card's color rules give this row.
                  final ruled = scope.rowColors(context, card, id);
                  Widget line(double width) => Row(
                    children: [
                      // The icon and name open more info, as a row does in
                      // Home Assistant. The switch toggles.
                      Expanded(
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: runCardAction(scope, const {
                              'action': 'more-info',
                            }, id),
                            child: Row(
                              children: [
                                // A person's photo in place of the icon,
                                // as Home Assistant's row shows it, unless
                                // the row has an icon of its own or a
                                // color rule gives it one.
                                if (row['icon'] == null &&
                                    ruled.icon == null &&
                                    entityPictureOf(s) != null)
                                  fit(
                                    FlashSlot(
                                      spec: ruled.iconFlash,
                                      preview: scope.preview,
                                      child: EntityPicture(
                                        scope: scope,
                                        picture: entityPictureOf(s)!,
                                        size: _entityPicture * m.iconScale,
                                        fallback: MdiIcon(
                                          name: s?.icon ?? domainIcon(s),
                                          size: _entityIcon * m.iconScale,
                                          color: rowIconColor(
                                            t,
                                            card.config,
                                            row,
                                            s,
                                            ruled: ruled.color,
                                          ),
                                          fallback: Icons.circle_outlined,
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  fit(
                                    FlashSlot(
                                      spec: ruled.iconFlash,
                                      preview: scope.preview,
                                      child: MdiIcon(
                                        name:
                                            ruled.icon ??
                                            textOf(row['icon']) ??
                                            s?.icon ??
                                            domainIcon(s),
                                        size: _entityIcon * m.iconScale,
                                        color: rowIconColor(
                                          t,
                                          card.config,
                                          row,
                                          s,
                                          ruled: ruled.color,
                                        ),
                                        fallback: Icons.circle_outlined,
                                      ),
                                    ),
                                  ),
                                SizedBox(width: m.inset),
                                Expanded(
                                  // No name with the row's Show name
                                  // off: its icon and its state stay.
                                  child: Text(
                                    !showsOwnName(row)
                                        ? ''
                                        : textOf(row['name']) ??
                                              scope.nameOf(s) ??
                                              '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: scope.bodyText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (toggle)
                        DashboardSwitch(
                          scope: scope,
                          value: entityIsActive(s),
                          onChanged: s == null || s.unavailable
                              ? null
                              : (_) {
                                  scope.feedback(TouchFeedback.tap);
                                  unawaited(
                                    scope.run(const {
                                      'action': 'toggle',
                                    }, entity: s.entityId),
                                  );
                                },
                        )
                      // An input select's option, picked from its list, as
                      // Home Assistant's row does.
                      else if (isSelectEntity(s) && selectOptions(s).isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: _RowSelect(scope: scope, state: s!),
                        )
                      // A text or a number, typed into a dialog.
                      else if (s != null &&
                          takesTypedValue(id) &&
                          s.state != 'unavailable')
                        ConstrainedBox(
                          // Under half the row, so the name keeps room on
                          // a narrow card.
                          constraints: BoxConstraints(
                            maxWidth: math.min(220, width * .46),
                          ),
                          child: _RowValue(
                            scope: scope,
                            state: s,
                            name: textOf(row['name']),
                            pencil: card.config['show_edit_icon'] == true,
                          ),
                        )
                      else
                        Text(stateText(scope, s), style: scope.secondaryText),
                    ],
                  );
                  return takesTypedValue(id)
                      ? LayoutBuilder(
                          builder: (context, box) => line(box.maxWidth),
                        )
                      : line(0);
                }),
              ),
          ],
        ),
      ),
    );
  }
}

/// An Entities card row's input select: its option now and a drop arrow,
/// which open the list of its options.
class _RowSelect extends StatelessWidget {
  const _RowSelect({required this.scope, required this.state});

  final CardScope scope;
  final EntityState state;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final options = selectOptions(state);
    final option = state.pickedOption;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: state.unavailable
          ? null
          : () async {
              final picked = await showSkinMenu(
                context,
                scope,
                options: options,
                current: option,
              );
              if (picked != null) pickSelectOption(scope, state, picked);
            },
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                // With none picked, Home Assistant's word for the state.
                option ?? stateText(scope, state),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scope.secondaryText.copyWith(
                  color: option == null ? t.muted : t.text,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down, color: t.muted),
          ],
        ),
      ),
    );
  }
}

/// An Entities card row's text or number, which a tap edits. [name] is the
/// row's own, null for the entity's.
class _RowValue extends StatelessWidget {
  const _RowValue({
    required this.scope,
    required this.state,
    required this.name,
    required this.pencil,
  });

  final CardScope scope;
  final EntityState state;
  final String? name;
  final bool pencil;

  @override
  Widget build(BuildContext context) {
    final text = stateText(scope, state);
    return InkWell(
      key: ValueKey('row-value-${state.entityId}'),
      borderRadius: BorderRadius.circular(8),
      onTap: runCardAction(scope, {
        'action': 'edit-value',
        'title': ?name,
      }, state.entityId),
      child: ConstrainedBox(
        // Wide enough to touch with one letter in it.
        constraints: BoxConstraints(
          minWidth: 48,
          minHeight: math.min(44, scope.metrics.rowHeight),
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  text.isEmpty
                      ? l10n(context).nativeDashboardsValueEmpty
                      : text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scope.secondaryText.copyWith(
                    color: text.isEmpty ? null : scope.theme.text,
                  ),
                ),
              ),
              if (pencil) EditIcon(scope),
            ],
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
const drawnCardTypes = nativeCardTypes;

/// A switch drawn in the dashboard theme's own way, never the app's: Home
/// Assistant's slim switch (a thin track with a round knob over it) in the
/// Default theme, a frosted one on Glass and an ink one on Notebook, with a
/// highlighter stroke in its track when on.
class DashboardSwitch extends StatelessWidget {
  const DashboardSwitch({
    super.key,
    required this.scope,
    required this.value,
    required this.onChanged,
    this.accent,
  });

  final CardScope scope;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// The color it lights up in, the theme's primary color by default.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final on = onChanged;
    return Semantics(
      toggled: value,
      enabled: on != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on == null ? null : () => on(!value),
        child: Opacity(
          opacity: on == null ? .4 : 1,
          child: SizedBox(
            width: 48,
            height: 40,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: value ? 1 : 0),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              builder: (context, at, _) => CustomPaint(
                painter: _SwitchPainter(
                  at: at,
                  theme: t,
                  accent: accent ?? t.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  const _SwitchPainter({
    required this.at,
    required this.theme,
    required this.accent,
  });

  /// Where the knob is: 0 off, 1 on.
  final double at;
  final DashboardTheme theme;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final t = theme, c = size.center(Offset.zero);
    if (t.sketch) {
      // Notebook: an ink outline, a highlighter stroke in it when on, and
      // an ink knob, hollow when off.
      final track = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 38, height: 18),
        const Radius.circular(9),
      );
      if (at > 0) {
        canvas.drawRRect(
          track,
          Paint()
            ..color = Color.lerp(
              const Color(0x00000000),
              t.controls.onFill(accent),
              at,
            )!,
        );
      }
      final ink = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = t.text;
      canvas.drawRRect(track, ink);
      final x = c.dx - 10 + 20 * at;
      final knob = Offset(x, c.dy);
      canvas.drawCircle(knob, 5.5, Paint()..color = t.background);
      if (at > .5) canvas.drawCircle(knob, 5.5, Paint()..color = t.text);
      canvas.drawCircle(knob, 5.5, ink);
      return;
    }
    if (t.wood) {
      // Wood: a groove cut into the panel, inlaid in the entity's color
      // when on, with an ivory knob that slides in it.
      final ctl = t.controls;
      final track = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 38, height: 18),
        const Radius.circular(9),
      );
      canvas.drawRRect(
        track,
        Paint()..color = Color.lerp(ctl.track, ctl.onFill(accent), at)!,
      );
      canvas.drawRRect(
        track.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ctl.rim ?? t.cardBorder,
      );
      final knob = Offset(c.dx - 10 + 20 * at, c.dy);
      canvas.drawCircle(
        knob.translate(0, 1),
        7,
        Paint()..color = Colors.black.withValues(alpha: .3),
      );
      canvas.drawCircle(knob, 7, Paint()..color = ctl.knob(accent));
      return;
    }
    if (t.linen) {
      // Linen: a wide track that turns the color of the lettering when on,
      // with a flat knob inside it.
      final ctl = t.controls;
      final track = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 42, height: 24),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        track,
        Paint()..color = Color.lerp(ctl.track, ctl.onFill(accent), at)!,
      );
      if (at < 1) {
        canvas.drawRRect(
          track.deflate(.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = t.text.withValues(alpha: .14 * (1 - at)),
        );
      }
      canvas.drawCircle(
        Offset(c.dx - 9 + 18 * at, c.dy),
        8.5,
        Paint()
          ..color = Color.lerp(
            Color.lerp(ctl.track, t.text, .3),
            ctl.onIcon(accent),
            at,
          )!,
      );
      return;
    }
    // Home Assistant's slim switch, frosted on Glass.
    final off = t.glass
        ? Colors.white.withValues(alpha: .28)
        : t.muted.withValues(alpha: .38);
    final onTrack = accent.withValues(alpha: t.glass ? .6 : .5);
    final track = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: 34, height: 14),
      const Radius.circular(7),
    );
    canvas.drawRRect(track, Paint()..color = Color.lerp(off, onTrack, at)!);
    final knob = Offset(c.dx - 10 + 20 * at, c.dy);
    final rest = t.glass
        ? Colors.white
        : (t.dark ? const Color(0xFFBDBDBD) : const Color(0xFFFAFAFA));
    final shadowCenter = knob.translate(0, 1);
    canvas.drawCircle(
      shadowCenter,
      12.4,
      Paint()
        ..shader = ui.Gradient.radial(
          shadowCenter,
          12.4,
          const [
            Color(0x47000000),
            Color(0x3D000000),
            Color(0x18000000),
            Color(0x00000000),
          ],
          const [0, .68, .86, 1],
        ),
    );
    canvas.drawCircle(
      knob,
      10,
      Paint()..color = Color.lerp(rest, t.glass ? Colors.white : accent, at)!,
    );
  }

  @override
  bool shouldRepaint(_SwitchPainter old) =>
      old.at != at || old.accent != accent || old.theme != theme;
}

/// A checkbox in the skin's own look, as [DashboardSwitch] is a switch in
/// it: Home Assistant's box that fills with a tick on Default, a frosted
/// box on Glass, an ink box ticked by hand on Notebook and a square cut
/// into the panel on Wood. A plugin's skin gives it the corners, the rim
/// and the colors of its controls. It is [size] wide and tall, and
/// without [onChanged] it only shows its value.
class DashboardCheckbox extends StatelessWidget {
  const DashboardCheckbox({
    super.key,
    required this.scope,
    required this.value,
    required this.onChanged,
    this.accent,
    this.size,
  });

  final CardScope scope;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// The color it is ticked in, the theme's primary color by default.
  final Color? accent;

  /// Its width and height, an icon's by default.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final on = onChanged;
    final side = size ?? scope.metrics.disc * .6;
    final box = SizedBox.square(
      dimension: side,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value ? 1 : 0),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        builder: (context, at, _) => CustomPaint(
          painter: _CheckboxPainter(
            at: at,
            theme: t,
            accent: accent ?? t.primary,
          ),
        ),
      ),
    );
    return Semantics(
      checked: value,
      enabled: on != null,
      // With nothing to change, a touch goes to what the box sits in.
      child: on == null
          ? box
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => on(!value),
              child: box,
            ),
    );
  }
}

class _CheckboxPainter extends CustomPainter {
  const _CheckboxPainter({
    required this.at,
    required this.theme,
    required this.accent,
  });

  /// How far it is ticked: 0 empty, 1 ticked.
  final double at;
  final DashboardTheme theme;
  final Color accent;

  /// The tick as far as [at] has drawn it, in a box of [r]: [over] lets
  /// its long stroke run out past the box's corner, as a pen's does.
  void _tick(Canvas canvas, Rect r, Color color, {double over = 0}) {
    if (at <= 0) return;
    final w = r.width;
    final p0 = Offset(r.left + w * .24, r.top + w * .53);
    final p1 = Offset(r.left + w * .43, r.top + w * .72);
    final p2 = Offset(r.left + w * (.78 + over), r.top + w * (.30 - over * 1.2));
    final path = Path()..moveTo(p0.dx, p0.dy);
    if (at >= 1) {
      path
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy);
    } else {
      final d1 = (p1 - p0).distance;
      final d2 = (p2 - p1).distance;
      final reach = (d1 + d2) * at;
      if (reach <= d1) {
        final end = Offset.lerp(p0, p1, d1 > 0 ? reach / d1 : 0)!;
        path.lineTo(end.dx, end.dy);
      } else {
        final end = Offset.lerp(p1, p2, d2 > 0 ? (reach - d1) / d2 : 0)!;
        path
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(end.dx, end.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, w * .12)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = theme, ctl = t.controls;
    // The box, with room around it for its rim and a pen's tick.
    final r = (Offset.zero & size).deflate(size.shortestSide * .1);
    if (t.sketch) {
      // Notebook: an ink box, a highlighter stroke in it when ticked and
      // a tick drawn by hand that runs out past its corner.
      final box = RRect.fromRectAndRadius(r, const Radius.circular(2));
      if (at > 0) {
        canvas.drawRRect(
          box,
          Paint()
            ..color = Color.lerp(
              const Color(0x00000000),
              ctl.onFill(accent),
              at,
            )!,
        );
      }
      canvas.drawRRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = t.text,
      );
      _tick(canvas, r, t.text, over: .14);
      return;
    }
    if (t.wood) {
      // Wood: a square cut into the panel, inlaid in the entity's color
      // when ticked, with an ivory tick.
      final box = RRect.fromRectAndRadius(r, Radius.circular(r.width * .2));
      canvas.drawRRect(
        box,
        Paint()..color = Color.lerp(ctl.track, ctl.onFill(accent), at)!,
      );
      canvas.drawRRect(
        box.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ctl.rim ?? t.cardBorder,
      );
      _tick(canvas, r, ctl.knob(accent));
      return;
    }
    // Home Assistant's box, frosted on Glass. A skin's own controls give
    // it their corners, short of a circle, and their rim.
    final own = t.ownControls;
    final radius = own == null
        ? r.width * .16
        : math.min(own.corners(r.size).topLeft.x, r.width * .3);
    final box = RRect.fromRectAndRadius(r, Radius.circular(radius));
    final rest = t.glass ? Colors.white.withValues(alpha: .16) : own?.fill;
    final filled = t.glass ? accent.withValues(alpha: .7) : ctl.onFill(accent);
    final fill = Color.lerp(rest ?? filled.withValues(alpha: 0), filled, at)!;
    canvas.drawRRect(box, Paint()..color = fill);
    final rim = t.glass
        ? Colors.white.withValues(alpha: .5)
        : own?.rim ?? t.muted;
    final width = math.max(1.5, r.width * .09);
    canvas.drawRRect(
      box.deflate(width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = Color.lerp(rim, t.glass ? Colors.white : filled, at)!,
    );
    // On Glass the tick is the one of white and black that shows on the
    // color it is ticked in, which is white itself by default.
    _tick(
      canvas,
      r,
      !t.glass
          ? ctl.onIcon(accent)
          : accent.computeLuminance() > .6
          ? const Color(0xDD000000)
          : Colors.white,
    );
  }

  @override
  bool shouldRepaint(_CheckboxPainter old) =>
      old.at != at || old.accent != accent || old.theme != theme;
}

/// Opens [options] in a list beside the widget of [context], drawn in the
/// dashboard skin's own material: glass on Glass, a sheet of paper on
/// Notebook and a card elsewhere, as the more info dialog is. The one
/// [current] is checked. Resolves to the option picked, or null when the
/// list is dismissed.
///
/// The list is a page over the whole kiosk, so it would stay when the
/// dashboard under it closes. It goes, with no option picked, when the
/// manager says what it was opened over changed or is covered
/// ([NativeDashboardManager.closeOptionList]), and when the widget of
/// [context] is gone, as its card is once a condition hides it.
///
/// The list lines up with the left edge of the widget, or with its right
/// edge with [alignRight], for a button at the right end of a card.
Future<String?> showSkinMenu(
  BuildContext context,
  CardScope scope, {
  required List<String> options,
  String? current,
  String Function(String option)? label,
  String? Function(String option)? icon,
  bool alignRight = false,
}) {
  final box = context.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null || options.isEmpty) {
    return Future.value();
  }
  final anchor = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return showOverDashboard<String>(
    context,
    scope.manager,
    (_) => _SkinMenu(
      scope: scope,
      anchor: anchor,
      options: options,
      current: current,
      label: label ?? (o) => o,
      icon: icon,
      alignRight: alignRight,
    ),
  );
}

/// Shows what [builder] draws over the dashboard for the widget of
/// [context], such as its list of options, until a tap outside it. It goes
/// with that widget and whenever the dashboard is covered or changes.
Future<T?> showOverDashboard<T>(
  BuildContext context,
  NativeDashboardManager manager,
  WidgetBuilder builder, {
  Color barrierColor = Colors.transparent,
}) {
  final navigator = Navigator.of(context);
  final route = PageRouteBuilder<T>(
    opaque: false,
    barrierDismissible: true,
    barrierColor: barrierColor,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: const Duration(milliseconds: 120),
    reverseTransitionDuration: const Duration(milliseconds: 90),
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  void close() {
    if (!route.isActive || !navigator.mounted) return;
    navigator.removeRoute(route);
  }

  // After each frame the kiosk draws: a list has nothing to stand beside
  // once the widget that opened it is gone.
  void watch(Duration _) {
    if (!route.isActive) return;
    if (!context.mounted) return close();
    WidgetsBinding.instance.addPostFrameCallback(watch);
  }

  final picked = navigator.push<T>(route);
  manager.optionListOpened(close);
  WidgetsBinding.instance.addPostFrameCallback(watch);
  return picked.whenComplete(() => manager.optionListClosed(close));
}

class _SkinMenu extends StatelessWidget {
  const _SkinMenu({
    required this.scope,
    required this.anchor,
    required this.options,
    required this.current,
    required this.label,
    required this.icon,
    required this.alignRight,
  });

  final CardScope scope;
  final Rect anchor;
  final List<String> options;
  final String? current;
  final String Function(String option) label;
  final String? Function(String option)? icon;
  final bool alignRight;

  static const _row = 48.0;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final radius = BorderRadius.circular(
      t.sketch
          ? 6
          : t.wood
          ? 12
          : 16,
    );
    // Glass in the cards' own tint, as the list opens from one. Other
    // skins in the dialog's color, always solid: a Notebook card has no
    // fill of its own, and the list covers what is under it.
    final own = t.dialog ?? t.card;
    final panelColor = t.glass
        ? t.card
        : own.a < 1
        ? Color.alphaBlend(
            own,
            t.dark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF),
          )
        : own;
    final width = math.min(
      math.max(anchor.width, 200.0),
      math.min(360.0, screen.width - 16),
    );
    final left = (alignRight ? anchor.right - width : anchor.left).clamp(
      8.0,
      screen.width - width - 8,
    );
    // Under the anchor when it fits, else over it when it fits there.
    // On a short screen such as an Echo Show 5 where neither side alone can
    // hold a menu, let it overlap the anchor so the whole list still fits.
    final below = screen.height - pad.bottom - anchor.bottom - 8;
    final above = anchor.top - pad.top - 8;
    final avail = math.max(0.0, screen.height - pad.top - pad.bottom - 16);
    final full = options.length * _row + 12;
    final under =
        below >= full || (above < full && (below >= 240 || below >= above));
    final side = under ? below : above;
    final overlay = side < full && side < 240 && avail > side;
    final height = math.min(full, overlay ? avail : side);
    final top = overlay
        ? (anchor.center.dy - height / 2)
              .clamp(
                pad.top + 8.0,
                math.max(
                  pad.top + 8.0,
                  screen.height - pad.bottom - 8.0 - height,
                ),
              )
              .toDouble()
        : (under ? anchor.bottom + 4 : anchor.top - 4 - height);
    final text = TextStyle(
      fontSize: 15,
      color: t.text,
      shadows: t.textShadows,
      fontFamily: t.fontFamily,
    );
    final list = ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      shrinkWrap: true,
      children: [
        for (final o in options)
          InkWell(
            onTap: () => Navigator.of(context).pop(o),
            child: SizedBox(
              height: _row,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    if (icon?.call(o) case final name?) ...[
                      MdiIcon(
                        name: name,
                        size: 20,
                        color: t.muted,
                        fallback: Icons.circle_outlined,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        label(o),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.copyWith(
                          fontWeight: o == current
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (o == current)
                      Icon(Icons.check, size: 20, color: t.primary),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    Widget panel = Material(
      // On glass the pane under it carries the color and the rim.
      // On wood the panel under it is the surface, with its own shadow.
      color: t.glass || t.wood ? Colors.transparent : panelColor,
      elevation: t.glass || t.sketch || t.wood ? 0 : 8,
      shadowColor: Colors.black45,
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: list,
    );
    if (t.glass) {
      panel = GlassStill(
        child: GlassBody(
          radius: radius,
          tint: panelColor,
          fallback: BoxDecoration(
            color: panelColor,
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: .22)),
          ),
          child: panel,
        ),
      );
    }
    if (t.sketch) {
      panel = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: panel,
      );
    }
    if (t.wood) {
      panel = WoodBody(
        dark: !t.daylight,
        radius: radius,
        raised: 2,
        child: panel,
      );
    }
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: panel,
        ),
      ],
    );
  }
}
