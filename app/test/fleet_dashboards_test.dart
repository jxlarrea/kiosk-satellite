import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/fleet/fleet_dashboards.dart';
import 'package:kiosk_satellite/managers/fleet/fleet_sync_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Native dashboards in Fleet Management: the leader pushes its set with a
/// member token, a follower's changes go to the leader first by revision,
/// its own dashboards join the fleet, and a kiosk the fleet stops sharing
/// with keeps what it had. The wire between the kiosks is a fake client.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager dashboards;
  late FleetSyncManager fleet;
  late SettingsManager settings;
  late CommandRegistry commands;
  late List<http.Request> sent;
  late Map<String, FutureOr<Object?> Function(http.Request)> answers;
  var built = false;

  Map<String, Object?> doc(String id, String title, String path) => {
    ...blankDashboard(title: title, path: path),
    'id': id,
  };

  Future<void> build({required bool leader}) async {
    SharedPreferences.setMockInitialValues({
      'ks.remote.enabled': true,
      'ks.remote.password': 'secret',
      'ks.remote.fleet_discovery': true,
      if (leader) ...{
        'ks.fleet.leader': true,
        'ks.fleet.followers': jsonEncode([
          {
            'id': 'bed',
            'name': 'Bedroom',
            'address': '192.168.1.71',
            'port': 2324,
            'token': 't',
          },
        ]),
      } else
        'ks.fleet.leader_info': jsonEncode({
          'id': 'lead',
          'name': 'Living Room',
          'address': '192.168.1.30',
          'port': 2324,
          'version': '2026.9.19',
        }),
    });
    final bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    commands
      ..register(
        Command(
          name: 'fleet',
          description: 'discovery stub',
          handler: (_) async => CommandResult.ok({
            'enabled': true,
            'listening': true,
            'devices': [
              {
                'id': leader ? 'me' : 'bed',
                'name': leader ? 'Living Room' : 'Bedroom',
                'version': '2026.9.19',
                'address': '192.168.1.30',
                'port': 2324,
                'self': true,
              },
            ],
          }),
        ),
      )
      ..register(
        Command(
          name: 'getUpdateStatus',
          description: 'update stub',
          handler: (_) async =>
              const CommandResult.ok({'currentVersion': '2026.9.19'}),
        ),
      )
      ..register(
        Command(
          name: 'issueFleetMemberToken',
          description: 'token stub',
          handler: (p) async => CommandResult.ok('member-${p['member']}'),
        ),
      );
    dir = await Directory.systemTemp.createTemp('fleet-dashboards');
    dashboards = NativeDashboardManager(
      bus,
      commands,
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _QuietSocket(log),
    );
    sent = [];
    answers = {};
    fleet = FleetSyncManager(bus, commands, log, settings)
      ..dashboards = dashboards
      ..clientFactory = () => MockClient((req) async {
        sent.add(req);
        final answer = answers['${req.method} ${req.url.path}'];
        if (answer == null) return http.Response('not found', 404);
        final out = await answer(req);
        if (out is http.Response) return out;
        return http.Response(jsonEncode(out), 200);
      });
    dashboards.fleetTransport = fleet.dashboardTransport;
    await dashboards.init();
    await fleet.init();
    built = true;
  }

  tearDown(() async {
    if (!built) return;
    built = false;
    await fleet.dispose();
    await dir.delete(recursive: true);
  });

  test('a profile shares native dashboards unless switched off', () {
    expect(
      SyncProfile.parse({'categories': <String>[]})!.nativeDashboards,
      isTrue,
    );
    expect(
      SyncProfile.parse({
        'categories': <String>[],
        'nativeDashboards': false,
      })!.nativeDashboards,
      isFalse,
    );
    expect(SyncProfile.updatesOnly.nativeDashboards, isFalse);
    expect(
      SyncProfile.parse(
        SyncProfile.initial.copyWith(nativeDashboards: false).toJson(),
      )!.nativeDashboards,
      isFalse,
    );
  });

  group('the leader', () {
    late List<Map<String, Object?>> pushes;

    Future<void> lead() async {
      await build(leader: true);
      pushes = [];
      answers['GET /api/fleet/status'] = (_) => {
        'id': 'bed',
        'version': '2026.9.19',
        'leaderId': 'me',
        'appliedRevision': pushes.isEmpty ? null : pushes.last['revision'],
      };
      answers['POST /api/fleet/apply'] = (req) {
        pushes.add((jsonDecode(req.body) as Map).cast<String, Object?>());
        return {
          'ok': true,
          'data': {'applied': 0},
        };
      };
    }

    test('pushes its dashboards with a member token, and again after a '
        'change', () async {
      await lead();
      await dashboards.put(doc('a', 'Home', 'home'));
      await commands.execute('fleetSyncNow', const {});
      expect(pushes, hasLength(1));
      expect(pushes.single['dashboardToken'], 'member-bed');
      expect(
        [for (final d in pushes.single['dashboards'] as List) (d as Map)['id']],
        ['a'],
      );
      // A dashboard saved on the leader goes out on its own.
      await dashboards.put(doc('b', 'Kitchen', 'kitchen'));
      final clock = Stopwatch()..start();
      while (pushes.length < 2 && clock.elapsed.inSeconds < 15) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(pushes, hasLength(2));
      expect(pushes.last['dashboards'] as List, hasLength(2));
    });

    test('a profile that does not share them sends none', () async {
      await lead();
      await commands.execute('fleetSetProfile', {
        'profile': SyncProfile.initial
            .copyWith(nativeDashboards: false)
            .toJson(),
      });
      await dashboards.put(doc('a', 'Home', 'home'));
      await commands.execute('fleetSyncNow', const {});
      expect(pushes.last.containsKey('dashboards'), isFalse);
      // And refuses the follower's changes.
      final r = await commands.execute('fleetDashboardSave', {
        'member': 'bed',
        'doc': doc('a', 'Home 2', 'home'),
        'base': NativeDashboardManager.dashboardRev(
          dashboards.dashboards.value['a']!,
        ),
      });
      expect(r.error, startsWith('fleet_refused'));
    });

    test('takes a member change on the stored revision only', () async {
      await lead();
      final stored = await dashboards.put(doc('a', 'Home', 'home'));
      final base = NativeDashboardManager.dashboardRev(stored);
      final r = await commands.execute('fleetDashboardSave', {
        'member': 'bed',
        'doc': doc('a', 'Home 2', 'home'),
        'base': base,
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(dashboards.dashboards.value['a']!.title, 'Home 2');
      // The same base again is a change made on an older copy.
      final stale = await commands.execute('fleetDashboardSave', {
        'member': 'bed',
        'doc': doc('a', 'Home 3', 'home'),
        'base': base,
      });
      expect(stale.error, startsWith('fleet_changed'));
      expect(dashboards.dashboards.value['a']!.title, 'Home 2');
      // A kiosk that is not in the fleet is refused.
      final stranger = await commands.execute('fleetDashboardSave', {
        'member': 'porch',
        'doc': doc('c', 'Porch', 'porch'),
      });
      expect(stranger.error, startsWith('fleet_refused'));
    });

    test(
      'a member dashboard whose id is taken joins under a new one',
      () async {
        await lead();
        await dashboards.put(doc('home', 'Home', 'home'));
        final r = await commands.execute('fleetDashboardSave', {
          'member': 'bed',
          'doc': doc('home', 'Their Home', 'home'),
        });
        expect(r.ok, isTrue, reason: r.error);
        final saved = (r.data as Map)['doc'] as Map;
        expect(saved['id'], isNot('home'));
        expect(dashboards.dashboards.value['home']!.title, 'Home');
        expect(dashboards.dashboards.value[saved['id']]!.title, 'Their Home');
      },
    );

    test('a member dashboard on a path in use joins on a free one', () async {
      await lead();
      await dashboards.put(doc('a', 'Home', 'home'));
      final r = await commands.execute('fleetDashboardSave', {
        'member': 'bed',
        'doc': doc('b', 'Home', 'home'),
      });
      expect(r.ok, isTrue, reason: r.error);
      final saved = (r.data as Map)['doc'] as Map;
      expect(saved['path'], isNot('home'));
      // Its id moves with its path, as a new dashboard's is its path.
      expect(saved['id'], saved['path']);
      expect(dashboards.dashboards.value[saved['id']]!.path, saved['path']);
    });

    test(
      'of two member changes at once, the second is told it changed',
      () async {
        await lead();
        final stored = await dashboards.put(doc('a', 'Home', 'home'));
        final base = NativeDashboardManager.dashboardRev(stored);
        final results = await Future.wait([
          for (final title in ['From the hall', 'From the den'])
            commands.execute('fleetDashboardSave', {
              'member': 'bed',
              'doc': doc('a', title, 'home'),
              'base': base,
            }),
        ]);
        expect(results.where((r) => r.ok), hasLength(1));
        expect(
          results.singleWhere((r) => !r.ok).error,
          startsWith('fleet_changed'),
        );
        expect(dashboards.dashboards.value['a']!.title, 'From the hall');
      },
    );

    test('a push says how new it is, next to the answers to members', () async {
      await lead();
      final stored = await dashboards.put(doc('a', 'Home', 'home'));
      await commands.execute('fleetSyncNow', const {});
      final before = FleetMark.parse(pushes.last['dashboardsAt'])!;
      final r = await commands.execute('fleetDashboardSave', {
        'member': 'bed',
        'doc': doc('a', 'Home 2', 'home'),
        'base': NativeDashboardManager.dashboardRev(stored),
      });
      final saved = FleetMark.parse((r.data as Map)['at'])!;
      expect(before.isBefore(saved), isTrue);
      final gone = await commands.execute('fleetDashboardDelete', {
        'member': 'bed',
        'id': 'a',
        'base': NativeDashboardManager.dashboardRev(
          dashboards.dashboards.value['a']!,
        ),
      });
      final deleted = FleetMark.parse((gone.data as Map)['at'])!;
      expect(saved.isBefore(deleted), isTrue);
      // The next push holds both.
      await commands.execute('fleetSyncNow', const {});
      final after = FleetMark.parse(pushes.last['dashboardsAt'])!;
      expect(after.isBefore(deleted), isFalse);
      // Another run of the leader counts anew: nothing to compare.
      expect(before.isBefore(const FleetMark('other', 1 << 40)), isFalse);
    });

    test('a member delete goes on the stored revision', () async {
      await lead();
      final stored = await dashboards.put(doc('a', 'Home', 'home'));
      final r = await commands.execute('fleetDashboardDelete', {
        'member': 'bed',
        'id': 'a',
        'base': NativeDashboardManager.dashboardRev(stored),
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(dashboards.dashboards.value, isEmpty);
    });
  });

  group('the follower', () {
    // What the leader holds, as the fake answers it.
    late Map<String, Map<String, Object?>> held;

    Future<void> follow() async {
      await build(leader: false);
      held = {};
      answers['GET /api/fleet/dashboards'] = (_) => {'ok': true};
      answers['POST /api/fleet/dashboards'] = (req) {
        final body = jsonDecode(req.body) as Map;
        final d = (body['doc'] as Map).cast<String, Object?>();
        held['${d['id']}'] = d;
        return {
          'ok': true,
          'data': {'doc': d},
        };
      };
      answers['POST /api/fleet/dashboards/delete'] = (req) {
        held.remove('${(jsonDecode(req.body) as Map)['id']}');
        return {'ok': true};
      };
    }

    Future<CommandResult> push(List<Map<String, Object?>>? docs) =>
        commands.execute('fleetApply', {
          'revision': 'r1',
          'version': '2026.9.19',
          'settings': const <String, Object?>{},
          if (docs != null) ...{'dashboards': docs, 'dashboardToken': 'tok'},
        });

    test(
      'takes the leader\'s set and sends its own dashboards to it',
      () async {
        await follow();
        // Two kiosks that each made a Home: same id, same path.
        await dashboards.put(doc('home', 'My Home', 'home'));
        await dashboards.put(doc('den', 'Den', 'den'));
        final r = await push([doc('home', 'Home', 'home')]);
        expect(r.ok, isTrue, reason: r.error);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final all = dashboards.dashboards.value;
        expect(all['home']!.title, 'Home');
        // Its own Home moved to a free id and path, then went to the
        // leader with the Den.
        final mine = all.values.singleWhere((d) => d.title == 'My Home');
        expect(mine.id, isNot('home'));
        expect(mine.path, mine.id);
        expect(held.keys.toSet(), {mine.id, 'den'});
        final upload = sent.firstWhere(
          (q) => q.url.path == '/api/fleet/dashboards' && q.method == 'POST',
        );
        expect(upload.headers['authorization'], 'Bearer tok');
        expect(dashboards.fromFleet(mine.id), isTrue);
        expect(dashboards.fromFleet('den'), isTrue);
        expect(dashboards.fleetLeader, 'Living Room');
      },
    );

    test('a change goes to the leader first, on the revision it was made '
        'on', () async {
      await follow();
      await push([doc('lead', 'Home', 'home')]);
      final base = NativeDashboardManager.dashboardRev(
        dashboards.dashboards.value['lead']!,
      );
      await dashboards.put(doc('lead', 'Home 2', 'home'));
      // Its set now differs from the one the leader pushed: the leader is
      // to push the whole set again, whatever it holds by then.
      expect(settings.get(defs.fleetAppliedRevision), '');
      final save = sent.lastWhere(
        (q) => q.url.path == '/api/fleet/dashboards' && q.method == 'POST',
      );
      expect((jsonDecode(save.body) as Map)['base'], base);
      expect(held['lead']!['title'], 'Home 2');
      expect(dashboards.dashboards.value['lead']!.title, 'Home 2');
      await dashboards.delete('lead');
      expect(held, isEmpty);
      expect(dashboards.dashboards.value, isEmpty);
    });

    test('nothing changes while the leader cannot be reached', () async {
      await follow();
      await push([doc('lead', 'Home', 'home')]);
      answers.remove('POST /api/fleet/dashboards');
      answers.remove('GET /api/fleet/dashboards');
      fleet.clientFactory = () =>
          MockClient((_) async => throw const SocketException('down'));
      await expectLater(
        dashboards.put(doc('lead', 'Home 2', 'home')),
        throwsA(
          isA<DashboardFleetException>().having(
            (e) => e.code,
            'code',
            'unreachable',
          ),
        ),
      );
      expect(dashboards.dashboards.value['lead']!.title, 'Home');
      expect((await dashboards.whyReadOnly())?.code, 'unreachable');
      final edit = await commands.execute('editNativeDashboard', {
        'path': 'home',
      });
      expect(edit.error, startsWith('fleet_unreachable'));
    });

    test(
      'the leader\'s word that the dashboard changed is passed on',
      () async {
        await follow();
        await push([doc('lead', 'Home', 'home')]);
        answers['POST /api/fleet/dashboards'] = (_) => http.Response(
          jsonEncode({
            'ok': false,
            'error': 'fleet_changed: the dashboard changed on another kiosk',
          }),
          409,
        );
        await expectLater(
          dashboards.put(doc('lead', 'Home 2', 'home')),
          throwsA(
            isA<DashboardFleetException>().having(
              (e) => e.code,
              'code',
              'changed',
            ),
          ),
        );
      },
    );

    test(
      'a push without dashboards, or leaving, keeps them as its own',
      () async {
        await follow();
        await push([doc('lead', 'Home', 'home')]);
        await push(null);
        expect(dashboards.fleetToken, isNull);
        expect(dashboards.dashboards.value.keys, ['lead']);
        // Its own now: saved here, nothing sent.
        final before = sent.length;
        await dashboards.put(doc('lead', 'Home 2', 'home'));
        expect(sent.length, before);
        expect(dashboards.dashboards.value['lead']!.title, 'Home 2');
        // Shared again: the copy changed here joins the fleet beside its
        // dashboard, under its own id.
        await push([doc('lead', 'Home', 'home')]);
        expect(dashboards.fleetToken, 'tok');
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(dashboards.dashboards.value.values.map((d) => d.title).toSet(), {
          'Home',
          'Home 2',
        });
        // Leaving keeps them as they are.
        await commands.execute('fleetLeave', const {});
        expect(dashboards.fleetToken, isNull);
        expect(dashboards.dashboards.value, hasLength(2));
      },
    );

    test(
      'a dashboard kept as it was is the same one when shared again',
      () async {
        await follow();
        await push([doc('lead', 'Home', 'home')]);
        await push(null);
        await push([doc('lead', 'Home', 'home')]);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(dashboards.dashboards.value.keys, ['lead']);
        expect(held, isEmpty);
      },
    );

    test('a dashboard the leader no longer holds goes', () async {
      await follow();
      await push([doc('a', 'Home', 'home'), doc('b', 'Kitchen', 'kitchen')]);
      await push([doc('a', 'Home', 'home')]);
      expect(dashboards.dashboards.value.keys, ['a']);
    });

    // A leader that counts its changes, as the real one does.
    group('a push put together before a change made here', () {
      late int count;
      Map<String, Object?> at([int? n]) => {'run': 'r', 'n': n ?? count};

      Future<CommandResult> pushAt(
        int n,
        List<Map<String, Object?>> docs, {
        String run = 'r',
      }) => commands.execute('fleetApply', {
        'revision': 'at-$n',
        'version': '2026.9.19',
        'settings': const <String, Object?>{},
        'dashboards': docs,
        'dashboardToken': 'tok',
        'dashboardsAt': {'run': run, 'n': n},
      });

      Future<void> counted() async {
        await follow();
        count = 1;
        final save = answers['POST /api/fleet/dashboards']!;
        answers['POST /api/fleet/dashboards'] = (req) {
          count++;
          final out = save(req) as Map;
          return {
            ...out,
            'data': {...out['data'] as Map, 'at': at()},
          };
        };
        final delete = answers['POST /api/fleet/dashboards/delete']!;
        answers['POST /api/fleet/dashboards/delete'] = (req) {
          count++;
          delete(req);
          return {
            'ok': true,
            'data': {'at': at()},
          };
        };
      }

      String title(String id) => dashboards.dashboards.value[id]!.title;

      test('does not undo it, and is asked for again', () async {
        await counted();
        await pushAt(1, [doc('a', 'One', 'home'), doc('b', 'Den', 'den')]);
        await dashboards.put(doc('a', 'Two', 'home'));
        await dashboards.put(doc('a', 'Three', 'home'));
        // Sent before the second save, with another kiosk's change to b.
        final r = await pushAt(2, [
          doc('a', 'Two', 'home'),
          doc('b', 'Den 2', 'den'),
        ]);
        expect(title('a'), 'Three');
        expect(title('b'), 'Den 2');
        expect((r.data as Map)['appliedRevision'], '');
        expect(settings.get(defs.fleetAppliedRevision), '');
        // The next change is made on the copy the leader holds.
        await dashboards.put(doc('a', 'Four', 'home'));
        expect(held['a']!['title'], 'Four');
        // The push that has them all is taken, as is any change after it.
        final whole = await pushAt(4, [
          doc('a', 'Four', 'home'),
          doc('b', 'Den 2', 'den'),
        ]);
        expect((whole.data as Map)['appliedRevision'], 'at-4');
        expect(settings.get(defs.fleetAppliedRevision), 'at-4');
        await pushAt(5, [doc('a', 'From the hall', 'home')]);
        expect(title('a'), 'From the hall');
        expect(dashboards.dashboards.value.keys, ['a']);
      });

      test(
        'keeps a new dashboard and does not bring back a deleted one',
        () async {
          await counted();
          await pushAt(1, [doc('a', 'Home', 'home')]);
          await dashboards.put(doc('new', 'New', 'new'));
          await dashboards.delete('a');
          final saves = sent.length;
          final r = await pushAt(1, [doc('a', 'Home', 'home')]);
          expect((r.data as Map)['appliedRevision'], '');
          expect(dashboards.dashboards.value.keys, ['new']);
          // The leader has it: it is not sent as one of this kiosk's own.
          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(sent.length, saves);
          expect(dashboards.fromFleet('new'), isTrue);
        },
      );

      test('counts for nothing after the leader started again', () async {
        await counted();
        await pushAt(1, [doc('a', 'One', 'home')]);
        await dashboards.put(doc('a', 'Two', 'home'));
        await pushAt(1, [doc('a', 'Leader', 'home')], run: 'again');
        expect(title('a'), 'Leader');
      });

      test(
        'an answer older than the last push leaves the push alone',
        () async {
          await counted();
          await pushAt(1, [doc('a', 'One', 'home')]);
          // Another kiosk changes it right after the leader took this one,
          // and that push lands before the answer does.
          answers['POST /api/fleet/dashboards'] = (req) =>
              Future<Map<String, Object?>>(() async {
                await pushAt(3, [doc('a', 'From the hall', 'home')]);
                return {
                  'ok': true,
                  'data': {
                    'doc': (jsonDecode(req.body) as Map)['doc'],
                    'at': at(2),
                  },
                };
              });
          final kept = await dashboards.put(doc('a', 'Two', 'home'));
          expect(kept.title, 'From the hall');
          expect(title('a'), 'From the hall');
        },
      );

      test(
        'one from a leader that does not count is taken as before',
        () async {
          await counted();
          await pushAt(1, [doc('a', 'One', 'home')]);
          await dashboards.put(doc('a', 'Two', 'home'));
          final r = await push([doc('a', 'Leader', 'home')]);
          expect(title('a'), 'Leader');
          expect((r.data as Map)['appliedRevision'], 'r1');
        },
      );
    });

    test('the fleet survives a restart', () async {
      await follow();
      await push([doc('lead', 'Home', 'home')]);
      final again = NativeDashboardManager(
        EventBus(),
        CommandRegistry(Logger()),
        Logger(),
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: _QuietSocket(Logger()),
      );
      await again.init();
      expect(again.fleetToken, 'tok');
      expect(again.fromFleet('lead'), isTrue);
    });
  });

  test('saving edits made while the dashboard changed elsewhere is refused, '
      'and the edits stay', () async {
    await build(leader: true);
    await dashboards.put(doc('a', 'Home', 'home'));
    expect(dashboards.edit('home'), isTrue);
    final editor = dashboards.editor.value!;
    editor.apply({...editor.doc, 'title': 'Edited'});
    // The remote admin saves meanwhile.
    await dashboards.put(doc('a', 'Remote', 'home'));
    await expectLater(
      dashboards.finishEditing(),
      throwsA(isA<DashboardFleetException>()),
    );
    expect(dashboards.editor.value, isNotNull);
    expect(dashboards.dashboards.value['a']!.title, 'Remote');
    dashboards.discardEditing();
    expect(dashboards.editor.value, isNull);
  });

  test('quick edits on a follower all stay while pushes come late', () async {
    final home = await Directory.systemTemp.createTemp('fleet-two');
    addTearDown(() => home.delete(recursive: true));
    Future<NativeDashboardManager> kiosk(String name) async {
      final own = await Directory('${home.path}/$name').create();
      final log = Logger();
      final m = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => own,
        socket: _QuietSocket(log),
      );
      await m.init();
      return m;
    }

    final leader = await kiosk('leader');
    final follower = await kiosk('follower');
    final random = math.Random(7);
    Future<void> wire() =>
        Future<void>.delayed(Duration(milliseconds: random.nextInt(12)));
    follower.fleetTransport = _Wire(leader, wire);
    Future<void> push() async {
      final docs = leader.fleetDocuments();
      final at = leader.fleetMark;
      await wire();
      await follower.applyFleet(docs, 'tok', at: at);
    }

    await leader.put(doc('a', 'Start', 'home'));
    await leader.put(doc('b', 'Den', 'den'));
    await push();
    var pushing = true;
    final pushes = () async {
      while (pushing) {
        await push();
      }
    }();
    String? title(NativeDashboardManager m, String id) =>
        m.dashboards.value[id]?.title;
    for (var i = 0; i < 60; i++) {
      // Refused when a late push had put the edit before it back.
      await follower.put(doc('a', 'Edit $i', 'home'));
      expect(title(follower, 'a'), 'Edit $i');
      expect(title(leader, 'a'), 'Edit $i');
      if (i % 7 == 0) await leader.put(doc('b', 'Den $i', 'den'));
      if (i == 20) await follower.put(doc('c', 'New', 'new'));
      if (i == 40) await follower.delete('c');
      if (i > 20 && i < 40) expect(title(follower, 'c'), 'New');
      if (i > 40) expect(title(follower, 'c'), isNull);
      await wire();
      expect(title(follower, 'a'), 'Edit $i');
    }
    pushing = false;
    await pushes;
    await push();
    expect(
      jsonEncode(follower.fleetDocuments()),
      jsonEncode(leader.fleetDocuments()),
    );
  });
}

/// A follower's way to a leader in the same test, as slow as [wait].
class _Wire implements DashboardFleetTransport {
  _Wire(this.leader, this.wait);

  final NativeDashboardManager leader;
  final Future<void> Function() wait;

  @override
  String get leaderName => 'Leader';

  Future<T> _call<T>(Future<T> Function() ask) async {
    await wait();
    final answer = await ask();
    await wait();
    return answer;
  }

  @override
  Future<({Map<String, Object?> doc, FleetMark? at})> save(
    String token,
    Map<String, Object?> doc,
    String? base,
  ) => _call(() => leader.memberSave(doc, base));

  @override
  Future<FleetMark?> delete(String token, String id, String? base) =>
      _call(() => leader.memberDelete(id, base));

  @override
  Future<bool> reachable(String token) async => true;
}

/// A Home Assistant socket that never connects.
class _QuietSocket extends DashboardHaSocket {
  _QuietSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}
