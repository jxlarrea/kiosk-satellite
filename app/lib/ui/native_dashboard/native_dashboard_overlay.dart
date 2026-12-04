import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../kit.dart';
import 'dashboard_cards.dart';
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
  Widget build(BuildContext context) =>
      ValueListenableBuilder<NativeDashboard?>(
        valueListenable: container.nativeDashboards.current,
        builder: (context, dashboard, _) {
          if (dashboard == null) return const SizedBox.shrink();
          return Positioned.fill(
            child: NativeDashboardScreen(
              manager: container.nativeDashboards,
              dashboard: dashboard,
            ),
          );
        },
      );
}

class NativeDashboardScreen extends StatefulWidget {
  const NativeDashboardScreen({
    super.key,
    required this.manager,
    required this.dashboard,
  });

  final NativeDashboardManager manager;
  final NativeDashboard dashboard;

  @override
  State<NativeDashboardScreen> createState() => _NativeDashboardScreenState();
}

class _NativeDashboardScreenState extends State<NativeDashboardScreen> {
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
    final theme = DashboardTheme.of(context);
    final scope = CardScope(widget.manager, theme, m);
    return Material(
      color: theme.background,
      child: SafeArea(
        child: ValueListenableBuilder<String?>(
          valueListenable: widget.manager.viewPath,
          builder: (context, path, _) {
            final view = widget.dashboard.view(path);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(
                  dashboard: widget.dashboard,
                  view: view,
                  manager: widget.manager,
                  scope: scope,
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final layout = layoutView(view, box.maxWidth, m);
                      return EdgeFade(
                        child: SingleChildScrollView(
                          key: PageStorageKey(
                            'native-dashboard-${widget.dashboard.id}-${view.path}',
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
          },
        ),
      ),
    );
  }
}

/// The view tabs, or the dashboard's title when it has one view, and the
/// close button.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.dashboard,
    required this.view,
    required this.manager,
    required this.scope,
  });

  final NativeDashboard dashboard;
  final DashboardView view;
  final NativeDashboardManager manager;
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
                          onSelectionChanged: (s) =>
                              manager.viewPath.value = s.first,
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
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              iconSize: 28,
              color: t.muted,
              onPressed: manager.close,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}
