import 'package:flutter/widgets.dart';

import '../../l10n/messages.dart';

/// A native dashboard command's error in the app's language: the fleet's
/// own (`fleet_<code>: ...`) named, anything else as it came. [leader] is
/// the fleet leader's name.
String dashboardErrorText(BuildContext context, String? error, String leader) {
  final l = l10n(context);
  final e = error ?? '';
  if (e.startsWith('fleet_unreachable')) {
    return l.nativeDashboardsFleetUnreachable(leader);
  }
  if (e.startsWith('fleet_changed')) return l.nativeDashboardsFleetChanged;
  if (e.startsWith('fleet_refused')) {
    return l.nativeDashboardsFleetRefused(leader);
  }
  return e.replaceFirst(RegExp(r'^fleet_[a-z]+: '), '');
}
