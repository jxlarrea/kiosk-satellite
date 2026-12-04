import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../theme.dart';
import 'dashboard_cards.dart';
import 'dashboard_editor.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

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
    ]),
    builder: (context, _) {
      final dashboard = container.nativeDashboards.current.value;
      if (dashboard == null) return const SizedBox.shrink();
      return Positioned.fill(
        child: NativeDashboardScreen(
          manager: container.nativeDashboards,
          dashboard: dashboard,
          viewPath: container.nativeDashboards.viewPath,
          onClose: container.nativeDashboards.close,
          editor: container.nativeDashboards.editor.value,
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
        if (!manager.homeLinked) return const SizedBox.shrink();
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
      return NativeDashboardScreen(
        manager: manager,
        dashboard: dashboard,
        viewPath: manager.homeViewPath,
        editor: editor?.dashboard.id == dashboard.id ? editor : null,
      );
    },
  );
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
  final VoidCallback? onClose;

  @override
  State<NativeDashboardScreen> createState() => _NativeDashboardScreenState();
}

class _NativeDashboardScreenState extends State<NativeDashboardScreen> {
  final _canvas = GlobalKey<DashboardEditCanvasState>();

  @override
  void initState() {
    super.initState();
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
    final m = DashboardMetrics.of(screen);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.manager.themeId,
        widget.manager.background,
      ]),
      builder: (context, _) {
        final theme = DashboardTheme.of(
          context,
          id: widget.manager.themeId.value,
        );
        // A theme can round its cards its own way (Home Assistant's
        // ha-card radius).
        final cardRadius = theme.cardRadius;
        final scope = CardScope(
          widget.manager,
          theme,
          cardRadius == null ? m : m.withRadius(cardRadius),
        );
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
            // Home Assistant's words come after the states and change with the
            // app's language: every card reads them.
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.viewPath,
                widget.manager.words,
                ?widget.editor,
              ]),
              builder: (context, _) {
                final editor = widget.editor;
                final dashboard = editor?.dashboard ?? widget.dashboard;
                final path = widget.viewPath.value;
                final view = dashboard.view(path);
                // Visibility conditions re-check as what they read changes.
                return ListenableBuilder(
                  listenable: widget.manager.visibilityChanges(dashboard, view),
                  builder: (context, _) {
                    final inputs = widget.manager.visibilityInputs(size.width);
                    bool shows(Object? visibility) =>
                        visibilityMet(visibility, inputs);
                    // A view hidden by its conditions leaves the tabs, though the
                    // one on screen stays.
                    final views = [
                      for (final v in dashboard.views)
                        if (v.path == view.path || shows(v.raw['visibility']))
                          v,
                    ];
                    // A theme can keep the page's left edge clear (Notebook's
                    // margin), and the cards lay out in what is left.
                    // The dashboard's top is its own: a title is a Heading card.
                    // Only several views bring a row of tabs, and edit mode keeps
                    // its bar at the bottom.
                    final tabs = editor == null && views.length > 1;
                    final column = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (tabs)
                          _TopBar(
                            views: views,
                            view: view,
                            viewPath: widget.viewPath,
                            onClose: widget.onClose,
                            scope: scope,
                          ),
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
                                  builder: (context, box) {
                                    final layout = layoutView(
                                      view,
                                      box.maxWidth,
                                      m,
                                      shows: shows,
                                    );
                                    // No fade at the edges: the cards end
                                    // where the screen does.
                                    return SingleChildScrollView(
                                      key: PageStorageKey(
                                        'native-dashboard-${dashboard.id}-${view.path}',
                                      ),
                                      padding: EdgeInsets.only(
                                        top: m.edge(view, 'top'),
                                      ),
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
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                    // One view opened over the kiosk: a small close button in
                    // the corner rather than a bar.
                    final page =
                        editor == null && !tabs && widget.onClose != null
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
        final layers = Stack(
          fit: StackFit.expand,
          children: [
            DashboardBackdrop(
              theme: theme,
              own: widget.manager.background.value,
            ),
            page,
          ],
        );
        // Glass's view tabs and switches take their dark look so they read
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

/// The view tabs of a dashboard with several, and the close button.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.views,
    required this.view,
    required this.viewPath,
    required this.onClose,
    required this.scope,
  });

  /// The views in the tabs: those their conditions show.
  final List<DashboardView> views;
  final DashboardView view;
  final ValueNotifier<String?> viewPath;
  final VoidCallback? onClose;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics, t = scope.theme;
    return Padding(
      padding: EdgeInsets.fromLTRB(m.padding, m.gap, 8, 0),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      for (final v in views)
                        ButtonSegment(value: v.path, label: Text(v.title)),
                    ],
                    selected: {view.path},
                    onSelectionChanged: (s) => viewPath.value = s.first,
                  ),
                ),
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                iconSize: 28,
                color: t.muted,
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      ),
    );
  }
}
