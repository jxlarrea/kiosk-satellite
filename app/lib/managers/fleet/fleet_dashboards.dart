import 'package:flutter/foundation.dart';

/// Native dashboards in Fleet Management, the two ends of it.
///
/// The leader keeps the master copy of every native dashboard and pushes
/// the full set to each follower whose profile shares them, with a token
/// that opens only its own dashboard endpoints. A follower changes a
/// dashboard by sending it there first, by rev, and keeps it once the
/// leader took it. Nothing is queued: while the leader cannot be reached
/// the fleet's dashboards cannot be changed. A kiosk that leaves, or whose
/// profile stops sharing them, keeps them as its own.

/// What the fleet asks of the native dashboards, on either end.
abstract interface class FleetDashboardHost {
  /// The leader: every dashboard it holds, as documents.
  List<Map<String, Object?>> fleetDocuments();

  /// The leader: fires after a dashboard is saved or deleted.
  Listenable get fleetChanges;

  /// The leader: a member's change, made on revision [base] of the stored
  /// dashboard (null for a new one). Throws [DashboardFleetException].
  Future<Map<String, Object?>> memberSave(
    Map<String, Object?> doc,
    String? base,
  );

  /// The leader: a member's delete. Throws [DashboardFleetException].
  Future<void> memberDelete(String id, String? base);

  /// The follower: the leader's set and the token for its endpoints. The
  /// dashboards this kiosk had of its own come back, to send to the leader.
  Future<List<Map<String, Object?>>> applyFleet(
    List<Map<String, Object?>> docs,
    String token,
  );

  /// The follower: a dashboard of its own, [ownId] here, that the leader
  /// now holds as [doc], under a new id when its own was taken.
  Future<void> joinedFleet(Map<String, Object?> doc, String ownId);

  /// The follower: the fleet no longer shares dashboards with this kiosk.
  /// They stay, as its own.
  Future<void> releaseFleet();

  /// The follower's token for the leader, or null when the fleet shares
  /// no dashboards with it.
  String? get fleetToken;
}

/// How a follower reaches its leader's dashboard endpoints.
abstract interface class DashboardFleetTransport {
  /// The leader's name, for messages.
  String get leaderName;

  /// Saves [doc] on the leader, made on revision [base]. The dashboard as
  /// the leader stored it. Throws [DashboardFleetException].
  Future<Map<String, Object?>> save(
    String token,
    Map<String, Object?> doc,
    String? base,
  );

  /// Deletes a dashboard on the leader. Throws [DashboardFleetException].
  Future<void> delete(String token, String id, String? base);

  /// Whether the leader answers now.
  Future<bool> reachable(String token);
}

/// Why the fleet refused a change. [code] is `unreachable` (the leader did
/// not answer), `changed` (the dashboard changed on another kiosk since it
/// was read), `refused` (the leader no longer takes this kiosk's changes)
/// or `invalid` (anything else, in [detail]). The message starts with
/// `fleet_<code>:`, which is what a command error carries and what both
/// editors read to say it in the app's language.
class DashboardFleetException extends FormatException {
  const DashboardFleetException(this.code, this.detail, {this.leader = ''})
    : super('fleet_$code: $detail');

  final String code;
  final String detail;
  final String leader;

  @override
  String toString() => message;
}
