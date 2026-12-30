import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../kiosk/kiosk_link.dart';
import '../navigation/compass_layout.dart';
import '../screensaver/screensaver_manager.dart' show parseScreensaverSchedule;
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';

/// The settings [dashboardPageNeeded] reads.
final dashboardPageKeys = {
  defs.navCompassLayout.key,
  defs.screensaverMode.key,
  defs.screensaverScheduleEnabled.key,
  defs.screensaverSchedule.key,
  defs.startUrl.key,
  defs.haRotationEnabled.key,
  defs.haRotationDashboards.key,
  defs.haRotationUrls.key,
};

/// Whether [url] is a `ks://dashboard` link to a native dashboard.
bool isNativeDashboardLink(String url) =>
    kioskLinkAction(url)?['type'] == 'native_dashboard';

/// The native dashboard target (`<path>` or `<path>/<view>`) in a
/// `ks://dashboard` link, null for any other URL.
String? nativeDashboardPath(String url) {
  final action = kioskLinkAction(url);
  if (action?['type'] != 'native_dashboard') return null;
  final dash = '${action!['path']}';
  final view = action['view'];
  return view is String && view.isNotEmpty ? '$dash/$view' : dash;
}

/// Whether view rotation has anything to show: it is on and lists at least
/// one view or page. Turned on with empty lists it never moves.
bool rotationHasSlots(SettingsManager settings) {
  if (!settings.get(defs.haRotationEnabled)) return false;
  bool listed(String raw) {
    try {
      final list = jsonDecode(raw);
      return list is List && list.any((e) => e is String && e.isNotEmpty);
    } on FormatException {
      return false;
    }
  }

  return listed(settings.get(defs.haRotationDashboards)) ||
      listed(settings.get(defs.haRotationUrls));
}

/// Whether the kiosk has a use for the dashboard page: a dashboard view in
/// the Compass layout, or the Home Assistant Dashboard screensaver (set, or
/// on the schedule). Without either the page is never loaded.
bool dashboardPageNeeded(
  SettingsManager settings, {
  String Function()? startUrlOverride,
}) {
  final start = startUrlOverride?.call().trim() ?? '';
  final defaultStart = settings.get(defs.startUrl);
  final effectiveStart = start.isNotEmpty ? start : defaultStart;
  // A native start dashboard is drawn by the app, so the view that
  // stands for the start dashboard needs no page.
  final layout = CompassLayout.decode(
    settings.get(defs.navCompassLayout),
  ).withPersonalDashboard(
    nativePath: nativeDashboardPath(effectiveStart),
    hasPersonalObjectOverride: start.isNotEmpty,
  );
  if (layout.dashboards.isNotEmpty) return true;
  if (rotationHasSlots(settings)) return true;
  if (settings.get(defs.screensaverMode) == 'dashboard') return true;
  if (!settings.get(defs.screensaverScheduleEnabled)) return false;
  return parseScreensaverSchedule(
    settings.get(defs.screensaverSchedule),
  ).any((entry) => entry['mode'] == 'dashboard');
}

/// Keeps [needed] on [dashboardPageNeeded] as the settings or active user
/// change.
List<StreamSubscription<Object?>> followDashboardPage(
  SettingsManager settings,
  EventBus bus,
  ValueNotifier<bool> needed, {
  String Function()? startUrlOverride,
}) {
  void sync() {
    needed.value = dashboardPageNeeded(
      settings,
      startUrlOverride: startUrlOverride,
    );
  }

  sync();
  return [
    bus.on<SettingChanged>().listen((e) {
      if (dashboardPageKeys.contains(e.key) || e.key == defs.haUrl.key) {
        sync();
      }
    }),
    bus.on<ActiveUserChanged>().listen((_) => sync()),
    bus.on<UsersDirectoryChanged>().listen((_) => sync()),
  ];
}
