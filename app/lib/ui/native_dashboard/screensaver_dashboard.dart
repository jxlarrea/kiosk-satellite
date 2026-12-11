import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../managers/kiosk/kiosk_link.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/settings/definitions.dart' as defs;
import 'confirm_dialog.dart';
import 'more_info.dart';
import 'native_dashboard_overlay.dart';
import 'popup_card.dart';

/// The Native Dashboard screensaver: the view of the native dashboard its
/// setting links to, drawn by the kiosk with no WebView. Its states stay
/// live while it shows. Its cards take no touches: a touch anywhere
/// dismisses the screensaver, as on the other modes, unless it is
/// [interactive] (Double tap to dismiss). Black while the link names no
/// dashboard, such as one deleted since.
class NativeDashboardScreensaver extends StatefulWidget {
  const NativeDashboardScreensaver({
    super.key,
    required this.container,
    this.interactive = false,
  });

  final AppContainer container;

  /// Its cards take taps, and the more info dialog and popups they open
  /// show here, over the screensaver: the kiosk's own layers for them lie
  /// under it.
  final bool interactive;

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

  /// Rebuilt as the view picked changes while it shows.
  @override
  void didUpdateWidget(NativeDashboardScreensaver old) {
    super.didUpdateWidget(old);
    _publish();
  }

  @override
  void dispose() {
    final manager = widget.container.nativeDashboards;
    manager.dashboards.removeListener(_publish);
    // A dialog or popup opened on the screensaver goes with it, not onto
    // the dashboard under it.
    if (widget.interactive) {
      manager.answerConfirmation(false);
      manager.closeMoreInfo();
      manager.closePopup();
    }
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
        final screen = IgnorePointer(
          ignoring: !widget.interactive,
          child: DashboardUiScale(
            manager: manager,
            dashboard: dashboard,
            viewPath: manager.screensaverViewPath,
            child: NativeDashboardScreen(
              manager: manager,
              dashboard: dashboard,
              viewPath: manager.screensaverViewPath,
            ),
          ),
        );
        if (!widget.interactive) return screen;
        return Stack(
          fit: StackFit.expand,
          children: [
            screen,
            DashboardUiScale(
              manager: manager,
              child: NativePopupLayer(manager: manager),
            ),
            DashboardUiScale(
              manager: manager,
              child: NativeMoreInfoLayer(manager: manager),
            ),
            DashboardUiScale(
              manager: manager,
              child: NativeConfirmLayer(manager: manager),
            ),
          ],
        );
      },
    );
  }
}
