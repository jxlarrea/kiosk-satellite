import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../managers/kiosk/kiosk_link.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/settings/definitions.dart' as defs;
import 'native_dashboard_overlay.dart';

/// The Native Dashboard screensaver: the view of the native dashboard its
/// setting links to, drawn by the kiosk with no WebView. Its states stay
/// live while it shows. Its cards take no touches: a touch anywhere
/// dismisses the screensaver, as on the other modes. Black while the link
/// names no dashboard, such as one deleted since.
class NativeDashboardScreensaver extends StatefulWidget {
  const NativeDashboardScreensaver({super.key, required this.container});

  final AppContainer container;

  @override
  State<NativeDashboardScreensaver> createState() =>
      _NativeDashboardScreensaverState();
}

class _NativeDashboardScreensaverState
    extends State<NativeDashboardScreensaver> {
  /// The dashboard and view the setting links to, or null.
  (NativeDashboard, String?)? _linked() {
    final link = kioskLinkAction(
      widget.container.settings.get(defs.screensaverNativeDashboard),
    );
    if (link?['type'] != 'native_dashboard') return null;
    final d = widget.container.nativeDashboards.byPath('${link!['path']}');
    if (d == null) return null;
    final view = link['view'] as String?;
    // A view gone from the dashboard gives way to its first.
    return (d, d.views.any((v) => v.path == view) ? view : d.views.first.path);
  }

  void _publish() {
    final linked = _linked();
    final manager = widget.container.nativeDashboards;
    manager.screensaverViewPath.value = linked?.$2;
    manager.screensaver.value = linked?.$1;
  }

  @override
  void initState() {
    super.initState();
    widget.container.nativeDashboards.dashboards.addListener(_publish);
    _publish();
  }

  @override
  void dispose() {
    final manager = widget.container.nativeDashboards;
    manager.dashboards.removeListener(_publish);
    manager.screensaver.value = null;
    manager.screensaverViewPath.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.container.nativeDashboards;
    return ValueListenableBuilder<NativeDashboard?>(
      valueListenable: manager.screensaver,
      builder: (context, dashboard, _) {
        if (dashboard == null) return const ColoredBox(color: Colors.black);
        return IgnorePointer(
          child: DashboardUiScale(
            manager: manager,
            child: NativeDashboardScreen(
              manager: manager,
              dashboard: dashboard,
              viewPath: manager.screensaverViewPath,
            ),
          ),
        );
      },
    );
  }
}
