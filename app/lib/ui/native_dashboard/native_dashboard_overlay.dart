import 'dart:async';

import 'dashboard_skins.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../app_container.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../l10n/messages.dart';
import '../theme.dart';
import '../toast.dart';
import 'dashboard_cards.dart';
import 'dashboard_editor.dart';
import 'dashboard_layout.dart';
import 'dock_widgets.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'skins_worn.dart';
import 'texture_view.dart';

/// Whether the screensaver's view [view] covers a native dashboard, which
/// then stops drawing and animating until it ends. Dim only lowers the
/// backlight and Home Assistant Dashboard mode shows the page itself, so the
/// dashboard stays visible under both.
bool screensaverHidesDashboard(String? view) =>
    view != null && view != 'dim' && view != 'dashboard';

/// A native dashboard over the kiosk, shown while
/// [NativeDashboardManager.current] holds one. Opened by a `ks://dashboard`
/// link or the `openNativeDashboard` command.
class NativeDashboardOverlay extends StatelessWidget {
  const NativeDashboardOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      container.nativeDashboards.current,
      container.nativeDashboards.editor,
      container.nativeDashboards.compassPath,
    ]),
    builder: (context, _) {
      final dashboard = container.nativeDashboards.current.value;
      if (dashboard == null) return const SizedBox.shrink();
      return Positioned.fill(
        child: DashboardUiScale(
          manager: container.nativeDashboards,
          dashboard: dashboard,
          viewPath: container.nativeDashboards.viewPath,
          child: NativeDashboardScreen(
            manager: container.nativeDashboards,
            dashboard: dashboard,
            viewPath: container.nativeDashboards.viewPath,
            // As a Compass view it is left with a swipe. Another one
            // opened over that view blocks the swipe, so it keeps its
            // close button.
            onClose:
                dashboard.path == container.nativeDashboards.compassPath.value
                ? null
                : container.nativeDashboards.close,
            editor: container.nativeDashboards.editor.value,
          ),
        ),
      );
    },
  );
}

/// The start dashboard, drawn where the page would be when the start URL is
/// a `ks://dashboard` link, so the kiosk makes no WebView for it. It has no
/// close button: it is the kiosk's home.
class NativeDashboardHome extends StatelessWidget {
  const NativeDashboardHome({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      manager.home,
      manager.current,
      manager.editor,
    ]),
    builder: (context, _) {
      final dashboard = manager.home.value;
      if (dashboard == null) {
        if (!manager.homeMissing) return const SizedBox.shrink();
        // The link names no stored dashboard: say so rather than show
        // a blank screen.
        final scheme = Theme.of(context).colorScheme;
        return ColoredBox(
          color: scheme.surface,
          child: Center(
            child: Icon(
              Icons.dashboard_outlined,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      }
      // Edit mode on the start dashboard draws here, where it is.
      final editor = manager.editingHome ? manager.editor.value : null;
      return DashboardUiScale(
        manager: manager,
        dashboard: dashboard,
        viewPath: manager.homeViewPath,
        child: NativeDashboardScreen(
          manager: manager,
          dashboard: dashboard,
          viewPath: manager.homeViewPath,
          editor: editor?.dashboard.id == dashboard.id ? editor : null,
        ),
      );
    },
  );
}

/// [child] at the UI scale of the view it shows: the view's own, else the
/// one under Settings > Native Dashboards. It is laid out as on a screen
/// that many times smaller, so the columns and the docks follow, and drawn
/// that many times larger, touches included.
class DashboardUiScale extends StatefulWidget {
  const DashboardUiScale({
    super.key,
    required this.manager,
    required this.child,
    this.dashboard,
    this.viewPath,
  });

  final NativeDashboardManager manager;
  final Widget child;

  /// The dashboard [child] draws and the path of its view on screen. Left
  /// out by what lies over a dashboard, a popup, a more info dialog and a
  /// question, which take the scale of the view on screen
  /// ([NativeDashboardManager.viewOnScreen]).
  final NativeDashboard? dashboard;
  final ValueListenable<String?>? viewPath;

  @override
  State<DashboardUiScale> createState() => _DashboardUiScaleState();
}

class _DashboardUiScaleState extends State<DashboardUiScale> {
  late double _scale = _read();

  /// Keeps [DashboardUiScale.child] as built when a view switch moves it
  /// into or out of the box that scales it, so the dashboard's kept views
  /// and an open settings panel stay.
  final _child = GlobalKey();

  double _read() {
    final m = widget.manager;
    return m.uiScaleOf(
      widget.dashboard == null
          ? m.viewOnScreen
          : m.shownView(widget.dashboard, widget.viewPath),
    );
  }

  void _moved() {
    if (!mounted || _read() == _scale) return;
    // Heard while the frame builds, as when a screensaver sets its view:
    // taken once the frame is done.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _moved());
      return;
    }
    setState(() => _scale = _read());
  }

  @override
  void initState() {
    super.initState();
    widget.manager.scaleChanges.addListener(_moved);
  }

  @override
  void didUpdateWidget(DashboardUiScale old) {
    super.didUpdateWidget(old);
    if (old.manager != widget.manager) {
      old.manager.scaleChanges.removeListener(_moved);
      widget.manager.scaleChanges.addListener(_moved);
    }
    _scale = _read();
  }

  @override
  void dispose() {
    widget.manager.scaleChanges.removeListener(_moved);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = _scale;
    final child = KeyedSubtree(key: _child, child: widget.child);
    if (scale == 1) return DashboardScaleScope(scale: 1, child: child);
    final mq = MediaQuery.of(context);
    return DashboardScaleScope(
      scale: scale,
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: box.biggest / scale,
            child: MediaQuery(
              data: mq.copyWith(
                size: mq.size / scale,
                padding: mq.padding / scale,
                viewPadding: mq.viewPadding / scale,
                viewInsets: mq.viewInsets / scale,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class NativeDashboardScreen extends StatefulWidget {
  const NativeDashboardScreen({
    super.key,
    required this.manager,
    required this.dashboard,
    required this.viewPath,
    this.onClose,
    this.editor,
  });

  final NativeDashboardManager manager;
  final NativeDashboard dashboard;

  /// The working copy while the dashboard is in edit mode, which it then
  /// draws with the edit bar and its cards picked by a tap.
  final DashboardEditor? editor;

  /// The view on screen: the opened dashboard's or the start dashboard's.
  final ValueNotifier<String?> viewPath;

  /// Closes it. Null for the start dashboard, which has no close button.
  /// A dashboard with [NativeDashboard.closeButton] off draws none either.
  final VoidCallback? onClose;

  @override
  State<NativeDashboardScreen> createState() => _NativeDashboardScreenState();
}

class _NativeDashboardScreenState extends State<NativeDashboardScreen> {
  final _canvas = GlobalKey<DashboardEditCanvasState>();

  /// The views kept built, the one on screen last: a switch to one of them
  /// shows it at once, its cards as they were, with nothing to load again.
  final _kept = <String>[];
  bool _warmed = false;

  /// Each kept view's cards as last built, and what they were built from.
  /// A view switch reuses them as they are, so Flutter rebuilds none of
  /// their cards: only which view is offstage changes.
  final _bodies = <String, (Object, Widget, NativeDashboard)>{};

  /// The UI scale and the Text scale [view] is drawn at.
  (double, double) _scalesOf(DashboardView view) =>
      (widget.manager.uiScaleOf(view), widget.manager.textScaleOf(view));

  /// The scales of the view last on screen, and whether the views kept
  /// built at the scales of the one that just took its place wait a frame
  /// to be built.
  (double, double)? _scales;
  bool _settling = false;

  /// The skin the screen is drawn in: its dashboard's own, else the one of
  /// Settings. Counted among the skins worn while the screen is up, so
  /// what the skin keeps in memory stays for it and goes after it.
  late String _skin = _skinNow;

  String get _skinNow =>
      (widget.editor?.dashboard ?? widget.dashboard).skin ??
      widget.manager.themeId.value;

  /// Follows a change of the skin of Settings or of the dashboard's own,
  /// as it is picked in the editor too.
  void _reskin() {
    final next = _skinNow;
    if (next == _skin) return;
    skinsWorn
      ..wear(next)
      ..shed(_skin);
    _skin = next;
    if (mounted) setState(() {});
  }

  /// The views to keep built with [current] on screen: the ones visited,
  /// and after the first frame the others in the dashboard's order, as
  /// many as the device's memory allows
  /// ([NativeDashboardManager.viewsToKeep]).
  List<String> _keep(NativeDashboard d, String current) {
    final limit = widget.manager.viewsToKeep.clamp(1, 8);
    final paths = {for (final v in d.views) v.path};
    _kept
      ..removeWhere((p) => !paths.contains(p) || p == current)
      ..add(current);
    while (_kept.length > limit) {
      _kept.removeAt(0);
    }
    if (!_warmed) {
      _warmed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          for (final v in d.views) {
            if (_kept.length >= limit) break;
            if (!_kept.contains(v.path)) _kept.insert(0, v.path);
          }
        });
      });
    }
    final kept = {..._kept};
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.manager.keepViews(d.id, kept);
    });
    return List.of(_kept);
  }

  @override
  void didUpdateWidget(NativeDashboardScreen old) {
    super.didUpdateWidget(old);
    if (old.manager != widget.manager) {
      old.manager.themeId.removeListener(_reskin);
      widget.manager.themeId.addListener(_reskin);
    }
    if (old.editor != widget.editor) {
      old.editor?.removeListener(_reskin);
      widget.editor?.addListener(_reskin);
    }
    // Another dashboard, or the same one saved with another skin.
    final skin = _skinNow;
    if (skin != _skin) {
      skinsWorn
        ..wear(skin)
        ..shed(_skin);
      _skin = skin;
    }
    // Another dashboard: its own views, warmed again.
    if (old.dashboard.id != widget.dashboard.id) {
      widget.manager.forgetViews(old.dashboard.id);
      _kept.clear();
      _bodies.clear();
      _warmed = false;
      _scales = null;
    }
  }

  @override
  void dispose() {
    measuredCardHeights.removeListener(_measured);
    widget.manager.themeId.removeListener(_reskin);
    widget.editor?.removeListener(_reskin);
    skinsWorn.shed(_skin);
    widget.manager.forgetViews(widget.dashboard.id);
    super.dispose();
  }

  /// A card sized by what it shows measured a new height: the views lay
  /// out again around it.
  void _measured() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    measuredCardHeights.addListener(_measured);
    skinsWorn.wear(_skin);
    widget.manager.themeId.addListener(_reskin);
    widget.editor?.addListener(_reskin);
    // How long the open took to reach the screen, for the baseline.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final opened = widget.manager.openedAt;
      if (opened == null) return;
      final painted = widget.manager.entities.states.length;
      widget.manager.log.info(
        'dashboards',
        'First frame of ${widget.dashboard.title} ${opened.elapsedMilliseconds} ms after it opened, $painted states ready',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.manager.themeId,
        // A plugin skin that loads, changes or goes.
        dashboardSkins,
        widget.manager.background,
        widget.manager.backgroundFetch,
        widget.manager.textScale,
      ]),
      builder: (context, _) {
        final theme = DashboardTheme.of(context, id: _skin);
        // A theme can round its cards its own way (Home Assistant's
        // ha-card radius).
        final cardRadius = theme.cardRadius;
        final page = Material(
          // The backdrop under it draws the background.
          color: Colors.transparent,
          // On glass every text carries a faint shadow, so it reads on every
          // part of the gradient.
          textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: theme.text,
            shadows: theme.textShadows,
            fontFamily: theme.fontFamily,
          ),
          child: SafeArea(
            // Home Assistant's words and display precisions come after the
            // states, and the words change with the app's language: every
            // card reads them.
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.viewPath,
                widget.manager.words,
                widget.manager.precisions,
                ?widget.editor,
              ]),
              builder: (context, _) {
                final editor = widget.editor;
                final dashboard = editor?.dashboard ?? widget.dashboard;
                final path = widget.viewPath.value;
                final view = dashboard.view(path);
                // The text at the view's own Text scale, else the one of
                // Settings.
                final m = DashboardMetrics.of(
                  screen,
                ).withTextScale(widget.manager.textScaleOf(view));
                final scope = CardScope(
                  widget.manager,
                  theme,
                  cardRadius == null ? m : m.withRadius(cardRadius),
                ).on(dashboard, widget.viewPath);
                // Visibility conditions re-check as what they read changes.
                return ListenableBuilder(
                  listenable: widget.manager.visibilityChanges(dashboard, view),
                  builder: (context, _) {
                    final inputs = widget.manager.visibilityInputs(size.width);
                    bool shows(Object? visibility) =>
                        visibilityMet(visibility, inputs);
                    // A theme can keep the page's left edge clear (Notebook's
                    // margin), and the cards lay out in what is left.
                    // The dashboard's top is its own, with no bar: a title
                    // is a Heading card, and views open from links.
                    final column = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: editor != null
                              ? DashboardEditCanvas(
                                  key: _canvas,
                                  editor: editor,
                                  manager: widget.manager,
                                  view: view,
                                  viewPath: widget.viewPath,
                                  scope: scope,
                                  shows: shows,
                                )
                              : LayoutBuilder(
                                  builder: (context, outer) {
                                    // The docks take their edges first, and
                                    // the view gets the room left.
                                    final docks = layoutDocks(
                                      dashboard.docks,
                                      outer.biggest,
                                      screen,
                                      scope.metrics,
                                      shows: shows,
                                    );
                                    final box = BoxConstraints.tight(
                                      docks.free.size,
                                    );
                                    Widget docked(Widget child) => Stack(
                                      children: [
                                        Positioned.fromRect(
                                          rect: docks.free,
                                          child: child,
                                        ),
                                        // Docks that do not fit, behind More
                                        // on the last one.
                                        for (final d in docks.docks)
                                          if (d.more case final r?)
                                            Positioned.fromRect(
                                              rect: r,
                                              child: DockMoreButton(
                                                scope: d.dock.flat
                                                    ? scope.square
                                                    : scope,
                                                onTap: () => unawaited(
                                                  showFoldedDocks(
                                                    context,
                                                    folded: [
                                                      for (final i
                                                          in docks.folded)
                                                        dashboard.docks[i],
                                                    ],
                                                    scope: scope,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        for (final d in docks.docks)
                                          for (final c in d.cards)
                                            Positioned.fromRect(
                                              key: ValueKey(
                                                'dock-${d.dock.id}-${c.card}',
                                              ),
                                              rect: c.rect,
                                              // Nothing scrolls in a dock,
                                              // so its taps forgive more.
                                              child: withTapSlop(
                                                context,
                                                24,
                                                DashboardCardView(
                                                  card: d.dock.cards[c.card],
                                                  scope: d.dock.flat
                                                      ? scope.square
                                                      : scope,
                                                ),
                                              ),
                                            ),
                                      ],
                                    );
                                    // A view first shown at scales of
                                    // its own builds alone: the others at
                                    // its scales come a frame later.
                                    final scales = _scalesOf(view);
                                    if (_scales != null &&
                                        _scales != scales &&
                                        !_settling) {
                                      _settling = true;
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (!mounted) return;
                                            setState(() => _settling = false);
                                          });
                                    }
                                    _scales = scales;
                                    // No fade at the edges: the cards end
                                    // where the screen does.
                                    Widget body(DashboardView v) {
                                      final kept = _bodies[v.path];
                                      if (v.path != view.path) {
                                        // A view at other scales than the
                                        // one on screen is laid out and
                                        // built at its own size, so only
                                        // while it shows. Until then it
                                        // keeps the cards it last showed.
                                        if (_scalesOf(v) != scales) {
                                          if (kept != null &&
                                              identical(kept.$3, dashboard)) {
                                            return kept.$2;
                                          }
                                          _bodies.remove(v.path);
                                          return const SizedBox.shrink();
                                        }
                                        if (kept == null && _settling) {
                                          return const SizedBox.shrink();
                                        }
                                      }
                                      final layout = layoutView(
                                        v,
                                        box.maxWidth,
                                        m,
                                        shows: shows,
                                      );
                                      // The same dashboard, theme, words,
                                      // width and cards in the same places:
                                      // the cards as they were built.
                                      final made = (
                                        dashboard,
                                        _skin,
                                        dashboardSkins.version,
                                        Theme.of(context).brightness,
                                        cardRadius,
                                        m.name,
                                        widget.manager.words.value,
                                        widget.manager.precisions.value,
                                        box.maxWidth,
                                        layout.height,
                                        _Placements(layout.cards),
                                      );
                                      if (kept != null && kept.$1 == made) {
                                        return kept.$2;
                                      }
                                      final built = SingleChildScrollView(
                                        key: PageStorageKey(
                                          'native-dashboard-${dashboard.id}-${v.path}',
                                        ),
                                        padding: EdgeInsets.only(
                                          top: m.edge(v, 'top'),
                                        ),
                                        // Moved as one painted layer while
                                        // it scrolls.
                                        child: RepaintBoundary(
                                          child: SizedBox(
                                            height: layout.height,
                                            child: Stack(
                                              children: [
                                                for (final p in layout.cards)
                                                  Positioned.fromRect(
                                                    rect: p.rect,
                                                    child: DashboardCardView(
                                                      key: ValueKey(p.card.id),
                                                      card: p.card,
                                                      scope: scope,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                      _bodies[v.path] = (
                                        made,
                                        built,
                                        dashboard,
                                      );
                                      return built;
                                    }

                                    // Flutter's own tap tolerance, not
                                    // Android's 8 dp, past which a tap
                                    // that slid a little lit its button
                                    // and did nothing. The views kept
                                    // built wait offstage, still and with
                                    // their video stopped.
                                    final keep = _keep(dashboard, view.path);
                                    _bodies.removeWhere(
                                      (p, _) => !keep.contains(p),
                                    );
                                    return withTapSlop(
                                      context,
                                      kTouchSlop,
                                      docked(
                                        Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            for (final p in keep)
                                              KeyedSubtree(
                                                key: ValueKey('view-$p'),
                                                child: Offstage(
                                                  offstage: p != view.path,
                                                  child: TickerMode(
                                                    enabled: p == view.path,
                                                    child: body(
                                                      dashboard.view(p),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                    // A dashboard opened over the kiosk: a small close button
                    // in the corner rather than a bar, unless its settings
                    // turn the button off.
                    final page =
                        editor == null &&
                            widget.onClose != null &&
                            dashboard.closeButton
                        ? Stack(
                            children: [
                              Positioned.fill(child: column),
                              Positioned(
                                top: 6,
                                right: 8,
                                child: _CloseButton(
                                  scope: scope,
                                  onClose: widget.onClose!,
                                ),
                              ),
                            ],
                          )
                        : column;
                    final inset = theme.pageInset(size.width);
                    return inset == 0
                        ? page
                        : Padding(
                            padding: EdgeInsets.only(left: inset),
                            child: page,
                          );
                  },
                );
              },
            ),
          ),
        );
        // Glass cards look through pictures of the backdrop, and the more
        // info dialog's glass through a picture of all of it.
        final layers = GlassStillSource(
          child: GlassScene(
            enabled: theme.glass,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GlassSource(
                  // The view on screen can have a background of its own,
                  // and so can its dashboard, as it is being edited too.
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      widget.viewPath,
                      ?widget.editor,
                    ]),
                    builder: (context, _) {
                      final dashboard =
                          widget.editor?.dashboard ?? widget.dashboard;
                      return DashboardBackdrop.of(
                        theme: theme,
                        dashboard: dashboard,
                        view: dashboard.view(widget.viewPath.value),
                        settings: widget.manager.background.value,
                        fetch: widget.manager.backgroundFetch.value,
                        image: widget.manager.haImage,
                      );
                    },
                  ),
                ),
                page,
                if (widget.editor == null)
                  HaUnreachablePill(
                    manager: widget.manager,
                    // Opened over the kiosk, it covers the kiosk's own network
                    // pill, so it says when the network is gone too.
                    network:
                        widget.manager.current.value?.id == widget.dashboard.id,
                  ),
              ],
            ),
          ),
        );
        // Glass's switches take their dark look so they read
        // on its background.
        return Theme(
          data: dashboardMaterialTheme(
            theme.glass ? buildTheme(Brightness.dark) : Theme.of(context),
            theme,
          ),
          child: layers,
        );
      },
    );
  }
}

/// A pill over the bottom of a native dashboard while Home Assistant
/// cannot be reached, as Home Assistant's own dashboards show one: the
/// states on screen are the last ones it sent and taps reach nothing. With
/// [network], it also says when the network itself is gone, for a
/// dashboard that covers the kiosk's own network pill. Both follow
/// Settings' Network status toasts.
class HaUnreachablePill extends StatelessWidget {
  const HaUnreachablePill({
    super.key,
    required this.manager,
    this.network = false,
  });

  final NativeDashboardManager manager;
  final bool network;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([manager.haUnreachable, manager.networkUp]),
    builder: (context, _) {
      final offline = !manager.networkUp.value;
      final shown =
          toastShown('network') &&
          (offline ? network : manager.haUnreachable.value);
      final colors = Theme.of(context).colorScheme;
      return IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedSlide(
            offset: shown ? Offset.zero : const Offset(0, 1.6),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Padding(
                padding: const EdgeInsets.all(Ks.inset),
                child: Material(
                  color: colors.inverseSurface,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(Ks.radiusControl),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          offline ? Icons.wifi_off : Icons.cloud_off_outlined,
                          size: 18,
                          color: colors.onInverseSurface,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            offline
                                ? l10n(context).offlineLost
                                : l10n(context).nativeDashboardsHaUnreachable,
                            style: TextStyle(
                              fontSize: 15,
                              color: colors.onInverseSurface,
                            ),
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
      );
    },
  );
}

/// The close button of a one view dashboard opened over the kiosk, on a
/// disc of the theme's card color so it reads over whatever is under it.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.scope, required this.onClose});

  final CardScope scope;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    return Material(
      color: t.card.withValues(alpha: .85),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        color: t.muted,
        onPressed: onClose,
        icon: const Icon(Icons.close),
      ),
    );
  }
}

/// [child] with taps that keep counting until the finger slides [slop]
/// logical pixels, or the platform's own tolerance where that is more.
/// Android's is about 8 dp, so a quick tap that slides a little lit its
/// button and went nowhere.
Widget withTapSlop(BuildContext context, double slop, Widget child) {
  final media = MediaQuery.of(context);
  final own = media.gestureSettings.touchSlop ?? 0;
  if (own >= slop) return child;
  return MediaQuery(
    data: media.copyWith(
      gestureSettings: DeviceGestureSettings(touchSlop: slop),
    ),
    child: child,
  );
}

/// A view's cards and where they go, equal when every card is the same
/// card in the same place: a view whose layout did not change keeps its
/// built cards.
class _Placements {
  const _Placements(this.cards);

  final List<CardPlacement> cards;

  @override
  bool operator ==(Object other) {
    if (other is! _Placements || other.cards.length != cards.length) {
      return false;
    }
    for (var i = 0; i < cards.length; i++) {
      final a = cards[i], b = other.cards[i];
      if (!identical(a.card, b.card) || a.rect != b.rect) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final c in cards) Object.hash(identityHashCode(c.card), c.rect),
  ]);
}
