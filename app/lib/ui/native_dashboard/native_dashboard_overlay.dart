import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../kit.dart';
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
  Widget build(BuildContext context) =>
      ValueListenableBuilder<NativeDashboard?>(
        valueListenable: manager.home,
        builder: (context, dashboard, _) {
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
          return NativeDashboardScreen(
            manager: manager,
            dashboard: dashboard,
            viewPath: manager.homeViewPath,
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
        final scope = CardScope(widget.manager, theme, m);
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
                // A theme can keep the page's left edge clear (Notebook's
                // margin), and the cards lay out in what is left.
                final page = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (editor != null)
                      DashboardEditBar(
                        editor: editor,
                        manager: widget.manager,
                        view: view,
                        viewPath: widget.viewPath,
                        scope: scope,
                        onAdd: () => unawaited(_canvas.currentState?.add()),
                      )
                    else
                      _TopBar(
                        dashboard: dashboard,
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
                              view: view,
                              scope: scope,
                            )
                          : LayoutBuilder(
                              builder: (context, box) {
                                final layout = layoutView(
                                  view,
                                  box.maxWidth,
                                  m,
                                );
                                return EdgeFade(
                                  child: SingleChildScrollView(
                                    key: PageStorageKey(
                                      'native-dashboard-${dashboard.id}-${view.path}',
                                    ),
                                    padding: EdgeInsets.only(top: m.gap),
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
                              },
                            ),
                    ),
                  ],
                );
                final inset = theme.pageInset(size.width);
                return inset == 0
                    ? page
                    : Padding(
                        padding: EdgeInsets.only(left: inset),
                        child: page,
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

/// The view tabs, or the dashboard's title when it has one view, and the
/// close button.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.dashboard,
    required this.view,
    required this.viewPath,
    required this.onClose,
    required this.scope,
  });

  final NativeDashboard dashboard;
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
                          onSelectionChanged: (s) => viewPath.value = s.first,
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
