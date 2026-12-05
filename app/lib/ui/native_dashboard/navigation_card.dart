import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'settings_schema.dart';

/// One button of a Navigation card: its icon, its name, where it goes (a
/// view path of the dashboard or a `ks://` link, as a `navigate` action's
/// `navigation_path`) and its icon's color, null for the theme's.
typedef NavigationButton = ({
  String icon,
  String name,
  String path,
  String? color,
});

/// The buttons of a Navigation card [card] on [dashboard]: its own
/// `buttons`, or a button for each view of the dashboard. A button for a
/// view its conditions hide is left out.
List<NavigationButton> navigationButtons(
  DashboardCard card,
  NativeDashboard? dashboard,
  bool Function(Object? visibility) shows,
) {
  final views = dashboard?.views ?? const <DashboardView>[];
  bool hidden(String path) =>
      views.any((v) => v.path == path && !shows(v.raw['visibility']));
  final own = card.config['buttons'];
  if (own is List && own.isNotEmpty) {
    return [
      for (final b in own)
        if (b is Map && !hidden('${b['navigation_path'] ?? ''}'))
          (
            icon: '${b['icon'] ?? 'mdi:circle-outline'}',
            name: '${b['name'] ?? ''}',
            path: '${b['navigation_path'] ?? ''}',
            color: b['icon_color'] as String?,
          ),
    ];
  }
  return [
    for (final v in views)
      if (shows(v.raw['visibility']))
        (
          icon: v.icon ?? 'mdi:view-dashboard-outline',
          name: v.title,
          path: v.path,
          color: null,
        ),
  ];
}

/// Buttons for the views of the dashboard it is on, or for its own
/// `buttons`, made for docks: down a rail when it is taller than wide,
/// along a bar when it is wider. The view on screen is lit. A Kiosk
/// Satellite card, not one of Home Assistant's.
class NavigationCard extends StatelessWidget {
  const NavigationCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final names = card.config['show_name'] != false;
    final viewPath = scope.viewPath;
    final width = MediaQuery.sizeOf(context).width;
    return CardShell(
      scope: scope,
      child: ListenableBuilder(
        listenable: viewPath ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) {
          final inputs = scope.manager.visibilityInputs(width);
          final buttons = navigationButtons(
            card,
            scope.dashboard,
            (v) => visibilityMet(v, inputs),
          );
          final current = viewPath?.value ?? scope.dashboard?.views.first.path;
          return LayoutBuilder(
            builder: (context, box) {
              final vertical = box.maxHeight > box.maxWidth;
              final pad = m.gap * .75;
              Widget button(NavigationButton b) {
                final on = b.path == current;
                final color = on ? t.text : t.muted;
                final own = settingColor(b.color);
                return Material(
                  color: on
                      ? t.primary.withValues(alpha: t.dark ? .22 : .14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: b.path.isEmpty
                        ? null
                        : scope.tapped(
                            () => scope.manager.runAction({
                              'action': 'navigate',
                              'navigation_path': b.path,
                            }),
                          ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      // Smaller rather than cut in a short bar.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            MdiIcon(
                              name: b.icon,
                              size: m.rowHeight < 56 ? 22 : 24,
                              color: own ?? (on ? t.primary : color),
                              fallback: Icons.circle_outlined,
                            ),
                            if (names && b.name.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                b.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: m.rowHeight < 56 ? 11 : 12,
                                  fontWeight: on
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: color,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }

              if (vertical) {
                final each = names ? (m.rowHeight < 56 ? 56.0 : 64.0) : 48.0;
                return ListView(
                  padding: EdgeInsets.all(pad),
                  children: [
                    for (final b in buttons)
                      Padding(
                        padding: EdgeInsets.only(bottom: pad / 2),
                        child: SizedBox(height: each, child: button(b)),
                      ),
                  ],
                );
              }
              return Padding(
                padding: EdgeInsets.all(pad),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final b in buttons)
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: SizedBox(
                            height: double.infinity,
                            width: double.infinity,
                            child: button(b),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
