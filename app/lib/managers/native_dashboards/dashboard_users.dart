import 'package:flutter/foundation.dart';

import '../users/user_model.dart';

/// The kiosk's users and active profile as a Native Dashboard's Profile
/// switcher card sees them.
abstract class DashboardUsers {
  Listenable get changes;

  KioskUser get activeUser;

  KioskRole get activeRole;

  List<KioskUser> get selectableUsers;

  bool get canSwitch;

  KioskRole roleOf(KioskUser user);

  bool requiresPin(KioskUser user);

  ({String url, Map<String, String> headers})? picture(String personEntity);

  void openSwitcher({String? userId});
}

const profileSwitcherLayouts = ['compact', 'chips'];

String profileSwitcherLayoutOf(Map<String, dynamic> card) {
  final layout = card['layout'];
  return profileSwitcherLayouts.contains(layout)
      ? layout as String
      : 'compact';
}

bool profileSwitcherShowsRole(Map<String, dynamic> card) =>
    card['show_role'] != false;
