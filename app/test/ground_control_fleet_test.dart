import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/fleet/fleet_dashboards.dart';
import 'package:kiosk_satellite/managers/fleet/fleet_sync_manager.dart';
import 'package:kiosk_satellite/managers/ground_control/ground_control_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDashboards implements FleetDashboardHost {
  final ValueNotifier<int> _changes = ValueNotifier<int>(0);
  final List<Map<String, Object?>> docs = [];
  String? token;
  FleetMark mark = const FleetMark('r1', 1);

  @override
  Listenable get fleetChanges => _changes;

  @override
  List<Map<String, Object?>> fleetDocuments() => List.unmodifiable(docs);

  @override
  FleetMark get fleetMark => mark;

  @override
  String? get fleetToken => token;

  @override
  Future<({List<Map<String, Object?>> own, bool behind})> applyFleet(
    List<Map<String, Object?>> incoming,
    String newToken, {
    FleetMark? at,
  }) async {
    docs
      ..clear()
      ..addAll(incoming);
    token = newToken;
    if (at != null) mark = at;
    return (own: const <Map<String, Object?>>[], behind: false);
  }

  @override
  Future<void> adoptMasterDashboards(
    List<Map<String, Object?>> incoming,
  ) async {
    token = null;
    docs
      ..clear()
      ..addAll(incoming);
    mark = FleetMark(mark.run, mark.n + 1);
  }

  @override
  Future<void> joinedFleet(
    Map<String, Object?> doc,
    String ownId, {
    FleetMark? at,
  }) async {}

  @override
  Future<FleetMark?> memberDelete(String id, String? base) async {
    docs.removeWhere((d) => d['id'] == id);
    return mark = FleetMark(mark.run, mark.n + 1);
  }

  @override
  Future<({Map<String, Object?> doc, FleetMark? at})> memberSave(
    Map<String, Object?> doc,
    String? base,
  ) async {
    docs.removeWhere((d) => d['id'] == doc['id']);
    docs.add(doc);
    mark = FleetMark(mark.run, mark.n + 1);
    return (doc: doc, at: mark);
  }

  @override
  Future<void> releaseFleet() async {
    token = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('leader syncs vault to Ground Control and converges offline dashboards', () async {
    SharedPreferences.setMockInitialValues({
      'ks.fleet.id': 'leader-30',
      'ks.fleet.leader': true,
      'ks.device.name': 'Living Room',
      'ks.ha.token': 'ha-good',
      'ks.ground_control.enabled': true,
      'ks.ground_control.fleet_enabled': true,
      'ks.ground_control.fleet_sync': true,
      'ks.screensaver.mode': 'immich',
      'ks.fleet.followers': jsonEncode([
        {
          'id': 'office-41',
          'name': 'Office Show',
          'address': '192.168.1.41',
          'port': 2324,
          'token': 'tok-41',
          'version': '2026.12.28',
        },
      ]),
    });

    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();

    commands.register(
      Command(
        name: 'fleet',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({'devices': []}),
      ),
    );
    commands.register(
      Command(
        name: 'getDeviceInfo',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'name': 'Living Room',
          'appVersion': '2026.12.28',
        }),
      ),
    );

    final dashboards = _FakeDashboards()
      ..docs.add({'id': 'home', 'path': 'home', 'title': 'Old Home'});

    Map<String, Object?>? lastLeaderSync;
    var syncCalls = 0;

    final fleet = FleetSyncManager(bus, commands, log, settings)
      ..dashboards = dashboards
      ..clientFactory = () => MockClient((req) async {
        expect(req.headers['X-Kiosk-Device'], 'leader-30');
        expect(req.headers['X-Kiosk-Ticket'], 'tkt-30');
        if (req.url.path == '/api/fleet/kiosk/leader/sync') {
          syncCalls++;
          lastLeaderSync =
              (jsonDecode(req.body) as Map).cast<String, Object?>();
          final profiles =
              (lastLeaderSync!['profile_payloads'] as Map)['default'] as Map;
          return http.Response(
            jsonEncode({
              'ok': true,
              'fleet_id': 'leader-30',
              'dashboards_at': {'run': 'gc', 'n': 2},
              if (syncCalls == 1)
                'newer_dashboards': {
                  'docs': [
                    {'id': 'home', 'path': 'home', 'title': 'Edited Offline'},
                  ],
                  'at': {'run': 'gc', 'n': 2},
                },
              'missing_blobs': <String>[],
              'followers': lastLeaderSync!['followers'],
              'follower_reports': {
                'office-41': {
                  'version': '2026.12.28',
                  'appliedRevision': profiles['revision'],
                  'dirty': false,
                  'reportedAt': DateTime.now().millisecondsSinceEpoch / 1000.0,
                },
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

    await fleet.init();
    addTearDown(() async {
      await fleet.dispose();
      await settings.dispose();
      await bus.dispose();
      await log.dispose();
    });

    bus.publish(
      const GroundControlServiceChanged(
        'http://gc.local:10900',
        ticket: 'tkt-30',
        deviceId: 'leader-30',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));

    expect(lastLeaderSync, isNotNull);
    expect(lastLeaderSync!['fleet_id'], 'leader-30');
    expect(
      (lastLeaderSync!['master_settings'] as Map)['screensaver.mode'],
      'immich',
    );
    expect(dashboards.docs.single['title'], 'Edited Offline');
    expect(fleet.followers.single.online, isTrue);
    expect(fleet.followers.single.error, isNull);
  });

  test('follower syncs settings, reverts drift and edits dashboards via Ground Control', () async {
    SharedPreferences.setMockInitialValues({
      'ks.fleet.id': 'office-41',
      'ks.device.name': 'Office Show',
      'ks.ha.token': 'ha-good',
      'ks.ground_control.enabled': true,
      'ks.ground_control.fleet_enabled': true,
      'ks.ground_control.fleet_sync': true,
      'ks.screensaver.mode': 'black',
    });

    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();

    commands.register(
      Command(
        name: 'fleet',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({'devices': []}),
      ),
    );
    commands.register(
      Command(
        name: 'getDeviceInfo',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'name': 'Office Show',
          'appVersion': '2026.12.28',
        }),
      ),
    );
    commands.register(
      Command(
        name: 'getUpdateStatus',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'currentVersion': '2026.12.28',
        }),
      ),
    );

    final dashboards = _FakeDashboards();
    Map<String, Object?>? savedDashboardReq;

    final fleet = FleetSyncManager(bus, commands, log, settings)
      ..dashboards = dashboards
      ..clientFactory = () => MockClient((req) async {
        if (req.url.path == '/api/fleet/kiosk/follower/status') {
          final body = (jsonDecode(req.body) as Map).cast<String, Object?>();
          final rep = (body['report'] as Map?) ?? const {};
          final needsApply =
              rep['dirty'] == true || rep['appliedRevision'] != 'rev-gc-1';
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'role': 'follower',
                'leader': {
                  'id': 'leader-30',
                  'name': 'Living Room',
                  'version': '2026.12.28',
                  'gc': true,
                },
                'roster': [
                  {
                    'id': 'leader-30',
                    'name': 'Living Room',
                    'version': '2026.12.28',
                    'address': '192.168.1.30',
                    'port': 2324,
                  },
                ],
                if (needsApply)
                  'apply': {
                    'revision': 'rev-gc-1',
                    'version': '2026.12.28',
                    'settings': {'screensaver.mode': 'clock'},
                    'plugins': const <Object?>[],
                    'dashboards': [
                      {'id': 'home', 'path': 'home', 'title': 'Fleet Home'},
                    ],
                    'dashboardToken': 'gc:office-41',
                    'dashboardsAt': {'run': 'gc', 'n': 1},
                  },
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/fleet/kiosk/dashboards' &&
            req.method == 'GET') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (req.url.path == '/api/fleet/kiosk/dashboards' &&
            req.method == 'POST') {
          savedDashboardReq =
              (jsonDecode(req.body) as Map).cast<String, Object?>();
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'doc': savedDashboardReq!['doc'],
                'at': {'run': 'gc', 'n': 2},
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

    await fleet.init();
    addTearDown(() async {
      await fleet.dispose();
      await settings.dispose();
      await bus.dispose();
      await log.dispose();
    });

    bus.publish(
      const GroundControlServiceChanged(
        'http://gc.local:10900',
        ticket: 'tkt-41',
        deviceId: 'office-41',
      ),
    );
    // SettingsManager.import holds importing=true for 1 second after apply.
    await Future<void>.delayed(const Duration(milliseconds: 1300));

    expect(settings.get(defs.screensaverMode), 'clock');
    expect(dashboards.docs.single['title'], 'Fleet Home');
    expect(fleet.following, isTrue);

    // Local edit on follower drifts and gets reverted automatically by Ground Control.
    await settings.set(defs.screensaverMode, 'black');
    expect(settings.get(defs.screensaverMode), 'black');
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    expect(settings.get(defs.screensaverMode), 'clock');

    // Native Dashboard reachability and save go straight through Ground Control.
    expect(await fleet.dashboardTransport.reachable('gc:office-41'), isTrue);
    final saved = await fleet.dashboardTransport.save(
      'gc:office-41',
      {'id': 'home', 'path': 'home', 'title': 'Edited On Follower'},
      'abc123def456',
    );
    expect(saved.doc['title'], 'Edited On Follower');
    expect(savedDashboardReq?['base'], 'abc123def456');
  });

  test('leader promotion adopts vault and superseded leader steps down cleanly', () async {
    SharedPreferences.setMockInitialValues({
      'ks.fleet.id': 'entrance-31',
      'ks.device.name': 'Entrance',
      'ks.ha.token': 'ha-good',
      'ks.ground_control.enabled': true,
      'ks.ground_control.fleet_enabled': true,
      'ks.ground_control.fleet_sync': true,
      'ks.screensaver.mode': 'black',
    });

    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();

    commands.register(
      Command(
        name: 'fleet',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({'devices': []}),
      ),
    );
    commands.register(
      Command(
        name: 'getDeviceInfo',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'name': 'Entrance',
          'appVersion': '2026.12.28',
        }),
      ),
    );
    commands.register(
      Command(
        name: 'getUpdateStatus',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'currentVersion': '2026.12.28',
        }),
      ),
    );

    var disbandPosts = 0;
    var gcDisbandPosts = 0;
    final fleet = FleetSyncManager(bus, commands, log, settings)
      ..clientFactory = () => MockClient((req) async {
        if (req.url.path == '/api/fleet/leave') {
          disbandPosts++;
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (req.url.path == '/api/fleet/kiosk/leader/disband') {
          gcDisbandPosts++;
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (req.url.path == '/api/fleet/kiosk/follower/status') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {'role': 'standalone'},
            }),
            200,
          );
        }
        if (req.url.path == '/api/fleet/kiosk/leader/promote') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'fleet_id': 'entrance-31',
                'ks_version': '2026.12.28',
                'auto_update': true,
                'master_settings': {'screensaver.mode': 'immich'},
                'profiles': [
                  {
                    'id': 'default',
                    'name': 'Default',
                    'categories': ['Screensaver'],
                  },
                ],
                'followers': [
                  {
                    'id': 'office-41',
                    'name': 'Office Show',
                    'address': '192.168.1.41',
                    'port': 2324,
                    'token': 'tok-41',
                    'version': '2026.12.28',
                  },
                ],
                'all_plugins': const <Object?>[],
                'wake_models': const <String, String>{},
                'dashboards': const <Object?>[],
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/fleet/kiosk/leader/sync') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'fleet_id': 'entrance-31',
              'missing_blobs': const <String>[],
              'followers': const <Object?>[],
              'follower_reports': const <String, Object?>{},
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

    await fleet.init();
    addTearDown(() async {
      await fleet.dispose();
      await settings.dispose();
      await bus.dispose();
      await log.dispose();
    });

    bus.publish(
      const GroundControlServiceChanged(
        'http://gc.local:10900',
        ticket: 'tkt-31',
        deviceId: 'entrance-31',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fleet.leading, isFalse);

    bus.publish(const GroundControlFleetEvent('fleet_promote'));
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(fleet.leading, isTrue);
    expect(settings.get(defs.screensaverMode), 'immich');
    expect(settings.get(defs.fleetAutoUpdate), isTrue);
    expect(fleet.followers.single.id, 'office-41');

    // Now simulate another kiosk superseding this leader: it steps down WITHOUT sending /api/fleet/leave or /api/fleet/kiosk/leader/disband.
    bus.publish(
      const GroundControlFleetEvent('fleet_step_down', {
        'leader_name': 'Kitchen',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fleet.leading, isFalse);
    expect(fleet.followers, isEmpty);
    expect(disbandPosts, 0);
    expect(gcDisbandPosts, 0);

    // Turning Lead this fleet back on and then off manually disbands this fleet on Ground Control.
    await settings.set(defs.fleetLeader, true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await settings.set(defs.fleetLeader, false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(gcDisbandPosts, 1);
  });

  test('GroundControlManager features include Fleet Management switches', () async {
    SharedPreferences.setMockInitialValues({
      'ks.fleet.id': 'tablet-5',
      'ks.device.name': 'Test S8',
      'ks.ground_control.enabled': true,
      'ks.ground_control.fleet_enabled': true,
      'ks.ground_control.fleet_sync': false,
      'ks.ground_control.fleet_backups': true,
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    final gc = GroundControlManager(bus, commands, log, settings);
    addTearDown(() async {
      await gc.dispose();
      await settings.dispose();
      await bus.dispose();
      await log.dispose();
    });

    expect(gc.features['fleet_management'], isTrue);
    expect(gc.features['settings_sync'], isFalse);
    expect(gc.features['automatic_backups'], isTrue);
  });

  test('fleetStatus exposes groundControl summary only when enabled', () async {
    SharedPreferences.setMockInitialValues({
      'ks.fleet.id': 'tablet-5',
      'ks.device.name': 'Test S8',
      'ks.ground_control.enabled': true,
      'ks.ground_control.fleet_enabled': false,
      'ks.ground_control.fleet_sync': true,
      'ks.ground_control.fleet_backups': true,
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    var gcStatus = 'connected';
    final fleet = FleetSyncManager(bus, commands, log, settings)
      ..groundControlDescribe = () => {
        'status': gcStatus,
        'baseUrl': 'http://192.168.0.40:10901',
        'appUrl': 'http://192.168.0.40:10901',
      };
    await fleet.init();
    addTearDown(() async {
      await fleet.dispose();
      await settings.dispose();
      await bus.dispose();
      await log.dispose();
    });

    expect(fleet.status()['groundControl'], isNull);

    final backupTime = DateTime.now().millisecondsSinceEpoch - 120000;
    await settings.set(defs.groundControlFleetEnabled, true);
    await settings.set(defs.groundControlLastBackupAt, backupTime);
    final gc = fleet.status()['groundControl'] as Map<String, Object?>?;
    expect(gc, isNotNull);
    expect(gc!['connected'], isTrue);
    expect(gc['status'], 'connected');
    expect(gc['baseUrl'], 'http://192.168.0.40:10901');
    expect(gc['settingsSync'], isTrue);
    expect(gc['automaticBackups'], isTrue);
    expect(gc['lastBackupAt'], backupTime);

    gcStatus = 'unreachable';
    expect(
      (fleet.status()['groundControl'] as Map<String, Object?>)['connected'],
      isFalse,
    );
  });
}
