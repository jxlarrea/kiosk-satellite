import 'dart:async';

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

/// Whether the kiosk has a use for the dashboard page. Classic shows it
/// unless its start dashboard is a native one with no view rotation.
/// Compass needs it only for a dashboard view in its layout. Both need it
/// for the Home Assistant Dashboard screensaver (set, or on the schedule)
/// and Voice Satellite running in the dashboard. Without any of them the
/// page is never loaded.
bool dashboardPageNeeded(SettingsManager settings) {
  if (settings.get(defs.navStyle) != 'compass') {
    if (!isNativeDashboardLink(settings.get(defs.startUrl))) return true;
    if (settings.get(defs.haRotationEnabled)) return true;
  } else {
    // A native start dashboard is drawn by the app, so the view that
    // stands for the start dashboard needs no page.
    final layout = CompassLayout.decode(
      settings.get(defs.navCompassLayout),
    ).withNativeHome(nativeDashboardPath(settings.get(defs.startUrl)));
    if (layout.dashboards.isNotEmpty) return true;
  }
  if (settings.get(defs.voiceRuntime) == 'dashboard') return true;
  if (settings.get(defs.screensaverMode) == 'dashboard') return true;
  if (!settings.get(defs.screensaverScheduleEnabled)) return false;
  return parseScreensaverSchedule(
    settings.get(defs.screensaverSchedule),
  ).any((entry) => entry['mode'] == 'dashboard');
}

/// Keeps [needed] on [dashboardPageNeeded] as the settings change.
StreamSubscription<SettingChanged> followDashboardPage(
  SettingsManager settings,
  EventBus bus,
  ValueNotifier<bool> needed,
) {
  needed.value = dashboardPageNeeded(settings);
  return bus.on<SettingChanged>().listen((e) {
    if (dashboardPageKeys.contains(e.key)) {
      needed.value = dashboardPageNeeded(settings);
    }
  });
}
