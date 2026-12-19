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
  defs.navStyle.key,
  defs.navCompassLayout.key,
  defs.screensaverMode.key,
  defs.screensaverScheduleEnabled.key,
  defs.screensaverSchedule.key,
  defs.voiceRuntime.key,
  defs.startUrl.key,
  defs.haRotationEnabled.key,
  defs.haRotationDashboards.key,
  defs.haRotationUrls.key,
};

/// Whether [url] is a `ks://dashboard` link to a native dashboard.
bool isNativeDashboardLink(String url) =>
    kioskLinkAction(url)?['type'] == 'native_dashboard';

/// The native dashboard's path in a `ks://dashboard` link, null for any
/// other URL.
String? nativeDashboardPath(String url) {
  final action = kioskLinkAction(url);
  return action?['type'] == 'native_dashboard' ? '${action!['path']}' : null;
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

/// Whether the kiosk has a use for the dashboard page. Classic shows it
/// unless its start dashboard is a native one with no view rotation that
/// has anything to rotate through.
/// Compass needs it only for a dashboard view in its layout. Both need it
/// for the Home Assistant Dashboard screensaver (set, or on the schedule)
/// and Voice Satellite running in the dashboard. Without any of them the
/// page is never loaded.
bool dashboardPageNeeded(
  SettingsManager settings, {
  String Function()? startUrlOverride,
}) {
  final start = startUrlOverride?.call().trim() ?? '';
  final defaultStart = settings.get(defs.startUrl);
  final effectiveStart = start.isNotEmpty ? start : defaultStart;
  if (settings.get(defs.navStyle) != 'compass') {
    if (!isNativeDashboardLink(effectiveStart)) return true;
    if (rotationHasSlots(settings)) return true;
  } else {
    // A native start dashboard is drawn by the app, so the view that
    // stands for the start dashboard needs no page.
    final layout = CompassLayout.decode(
      settings.get(defs.navCompassLayout),
    ).withPersonalDashboard(
      nativePath: nativeDashboardPath(effectiveStart),
      hasPersonalObjectOverride:
          start.isNotEmpty && start != defaultStart.trim(),
    );
    if (layout.dashboards.isNotEmpty) return true;
  }
  if (settings.get(defs.voiceRuntime) == 'dashboard') return true;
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
