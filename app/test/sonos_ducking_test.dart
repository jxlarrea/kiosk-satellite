import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/sendspin/sonos_client.dart';
import 'package:kiosk_satellite/managers/sendspin/sonos_player.dart';
import 'package:kiosk_satellite/managers/sendspin/volume_ducker.dart';

class _Client extends SonosClient {
  _Client(super.host, this.levels);
  final Map<String, int?> levels;
  @override
  Future<int?> volume() async => levels[host];
  @override
  Future<void> setVolume(int level) async {
    levels[host] = level;
  }

  @override
  Future<List<SonosGroup>> zoneGroups() async => const [
    SonosGroup(
      coordinator: 'a',
      members: [
        SonosMember(uuid: 'a', host: 'a.local', name: 'A'),
        SonosMember(uuid: 'b', host: 'b.local', name: 'B'),
      ],
    ),
  ];
}

void main() {
  for (final grouped in [true, false]) {
    test(
      'Sonos restores individual levels with group volume $grouped',
      () async {
        final levels = <String, int?>{'a.local': 7, 'b.local': 43};
        final player = SonosPlayer(
          host: 'b.local',
          uuid: 'b',
          onSnapshot: (_) {},
          log: Logger(),
          groupVolume: grouped,
          clientFactory: (host) => _Client(host, levels),
        );
        final ducker = VolumeDucker(
          capture: player.captureDuckingVolumes,
          onError: (error) => fail('$error'),
        );
        await ducker.update(active: true, factor: 0);
        expect(levels, {'a.local': grouped ? 0 : 7, 'b.local': 0});
        await ducker.close();
        expect(levels, {'a.local': 7, 'b.local': 43});
        await player.stop();
      },
    );
  }

  test('a room set during the turn keeps its level (issue #1768)', () async {
    final levels = <String, int?>{'a.local': 40, 'b.local': 60};
    final player = SonosPlayer(
      host: 'b.local',
      uuid: 'b',
      onSnapshot: (_) {},
      log: Logger(),
      clientFactory: (host) => _Client(host, levels),
    );
    final ducker = VolumeDucker(
      capture: player.captureDuckingVolumes,
      onError: (error) => fail('$error'),
    );
    await ducker.update(active: true, factor: .1);
    expect(levels, {'a.local': 4, 'b.local': 6});
    levels['a.local'] = 20;
    await ducker.update(active: false, factor: .1);
    expect(levels, {'a.local': 20, 'b.local': 60});
    await ducker.close();
    await player.stop();
  });

  test('a room another kiosk lowers is left out (issue #1835)', () async {
    final levels = <String, int?>{'a.local': 15, 'b.local': 15};
    SonosPlayer follower() => SonosPlayer(
      host: 'b.local',
      uuid: 'b',
      onSnapshot: (_) {},
      log: Logger(),
      clientFactory: (host) => _Client(host, levels),
    );
    final kiosk = follower();
    final companion = follower();
    final kioskDucker = VolumeDucker(
      capture: kiosk.captureDuckingVolumes,
      onError: (error) => fail('$error'),
    );
    await kioskDucker.update(active: true, factor: .1);
    expect(levels, {'a.local': 2, 'b.local': 2});
    expect(kiosk.duckingRooms, {'a', 'b'});

    // The companion screen holds the same turn. Reading the rooms now it
    // would take 2 for their level, lower them to 0 and end the turn on 2.
    final companionDucker = VolumeDucker(
      capture: () => companion.captureDuckingVolumes(skip: kiosk.duckingRooms),
      onError: (error) => fail('$error'),
    );
    await companionDucker.update(active: true, factor: .1);
    expect(levels, {'a.local': 2, 'b.local': 2});

    // Whichever lets go first, the rooms end where they began.
    await kioskDucker.update(active: false, factor: .1);
    await companionDucker.update(active: false, factor: .1);
    expect(levels, {'a.local': 15, 'b.local': 15});
    await kioskDucker.close();
    await companionDucker.close();
    await kiosk.stop();
    await companion.stop();
  });

  test('only the rooms another kiosk lowers are left out', () async {
    final levels = <String, int?>{'a.local': 40, 'b.local': 60};
    final player = SonosPlayer(
      host: 'b.local',
      uuid: 'b',
      onSnapshot: (_) {},
      log: Logger(),
      clientFactory: (host) => _Client(host, levels),
    );
    // Before the group is read the room stands for itself.
    expect(player.duckingRooms, {'b'});
    final ducker = VolumeDucker(
      capture: () => player.captureDuckingVolumes(skip: {'a'}),
      onError: (error) => fail('$error'),
    );
    await ducker.update(active: true, factor: .1);
    expect(levels, {'a.local': 40, 'b.local': 6});
    await ducker.close();
    expect(levels, {'a.local': 40, 'b.local': 60});
    await player.stop();
  });

  test('an unreadable room prevents partial group ducking', () async {
    final levels = <String, int?>{'a.local': 7, 'b.local': null};
    final errors = <Object>[];
    final player = SonosPlayer(
      host: 'b.local',
      uuid: 'b',
      onSnapshot: (_) {},
      log: Logger(),
      clientFactory: (host) => _Client(host, levels),
    );
    final ducker = VolumeDucker(
      capture: player.captureDuckingVolumes,
      onError: errors.add,
    );
    await ducker.update(active: true, factor: .1);
    expect(errors, hasLength(1));
    expect(levels, {'a.local': 7, 'b.local': null});
    await ducker.close();
    await player.stop();
  });
}
