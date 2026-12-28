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

/// How far the leader's dashboards had come: [n] goes up with every change
/// it stores, within one [run] of its app. A push and the answer to a
/// member's change each carry one, so the member can tell a push that was
/// put together before its change, which would undo it.
class FleetMark {
  const FleetMark(this.run, this.n);

  final String run;
  final int n;

  /// Whether this is known to be older than [other]. Marks of two runs say
  /// nothing about each other.
  bool isBefore(FleetMark other) => run == other.run && n < other.n;

  Map<String, Object?> toJson() => {'run': run, 'n': n};

  /// Null for a leader on an older version, which sends none.
  static FleetMark? parse(Object? raw) => switch (raw) {
    {'run': final String run, 'n': final num n} => FleetMark(run, n.toInt()),
    _ => null,
  };
}

/// What the fleet asks of the native dashboards, on either end.
abstract interface class FleetDashboardHost {
  /// The leader: every dashboard it holds, as documents.
  List<Map<String, Object?>> fleetDocuments();

  /// The leader: fires after a dashboard is saved or deleted.
  Listenable get fleetChanges;

  /// The leader: how far [fleetDocuments] has come.
  FleetMark get fleetMark;

  /// The leader: a member's change, made on revision [base] of the stored
  /// dashboard (null for a new one), and the mark it was stored at. Throws
  /// [DashboardFleetException].
  Future<({Map<String, Object?> doc, FleetMark? at})> memberSave(
    Map<String, Object?> doc,
    String? base,
  );

  /// The leader: a member's delete, and its mark. Throws
  /// [DashboardFleetException].
  Future<FleetMark?> memberDelete(String id, String? base);

  /// The follower: the leader's set as it was at [at] and the token for its
  /// endpoints. `own` is the dashboards this kiosk had of its own, to send
  /// to the leader. `behind` says part of the set was skipped because this
  /// kiosk changed it since: the leader is to push again.
  Future<({List<Map<String, Object?>> own, bool behind})> applyFleet(
    List<Map<String, Object?>> docs,
    String token, {
    FleetMark? at,
  });

  /// The follower: a dashboard of its own, [ownId] here, that the leader
  /// now holds as [doc], under a new id when its own was taken.
  Future<void> joinedFleet(
    Map<String, Object?> doc,
    String ownId, {
    FleetMark? at,
  });

  /// The follower: the fleet no longer shares dashboards with this kiosk.
  /// They stay, as its own.
  Future<void> releaseFleet();

  /// Replaces this leader's local master dashboards with [docs] stored in
  /// Ground Control (after offline follower edits or leader promotion).
  Future<void> adoptMasterDashboards(List<Map<String, Object?>> docs);

  /// The follower's token for the leader, or null when the fleet shares
  /// no dashboards with it.
  String? get fleetToken;
}

/// How a follower reaches its leader's dashboard endpoints.
abstract interface class DashboardFleetTransport {
  /// The leader's name, for messages.
  String get leaderName;

  /// Saves [doc] on the leader, made on revision [base]. The dashboard as
  /// the leader stored it, and when. Throws [DashboardFleetException].
  Future<({Map<String, Object?> doc, FleetMark? at})> save(
    String token,
    Map<String, Object?> doc,
    String? base,
  );

  /// Deletes a dashboard on the leader. Throws [DashboardFleetException].
  Future<FleetMark?> delete(String token, String id, String? base);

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
