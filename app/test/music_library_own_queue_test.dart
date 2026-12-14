import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/music_library/music_library_manager.dart';
import 'package:kiosk_satellite/managers/sendspin/plugin_ma_socket.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Music Assistant that answers the active queue it is given, lists
/// this device behind a universal player and takes every play.
class _FakeMa extends MaPluginSocket {
  _FakeMa(
    this.activeQueue, {
    this.resolvedActiveQueue,
    this.customPlayers,
  }) : super(baseUrl: () => '', token: () => '', log: Logger());

  final Map<String, Object?> activeQueue;
  final Map<String, Object?>? resolvedActiveQueue;
  final List<Map<String, Object?>>? customPlayers;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(
    String owner,
    String command,
    Map<String, Object?> args,
  ) async {
    calls.add((command, args));
    return switch (command) {
      'player_queues/get_active_queue' =>
        resolvedActiveQueue != null && args['player_id'] != _client
            ? resolvedActiveQueue!
            : activeQueue,
      'players/all' => {
        'ok': true,
        'result':
            customPlayers ??
            [
              {'player_id': 'upkitchenspeaker', 'display_name': 'Kitchen'},
              {'player_id': 'up$_client', 'display_name': 'Kiosk'},
            ],
      },
      _ => {'ok': true, 'result': null},
    };
  }
}

const _client = '52232930f0e3f614d741b1a6189af85c';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<MusicLibraryManager> library(_FakeMa ma) async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    await settings.set(defs.sendspinEnabled, true);
    await settings.set(defs.sendspinClientId, _client);
    await settings.set(defs.sendspinMaUrl, 'http://ma.local:8095');
    await settings.set(defs.sendspinMaToken, 'token');
    return MusicLibraryManager(bus, commands, log, settings, ma: ma);
  }

  const track = LibraryItem(
    id: 'spotify://track/1',
    kind: LibraryKind.track,
    title: 'Espresso',
  );

  Future<String?> playHere(_FakeMa ma) async {
    final lib = await library(ma);
    return lib.sourceFor('ma')!.play(track, PlayMode.replace, pick: '');
  }

  Object? playedInto(_FakeMa ma) => ma.calls
      .firstWhere((c) => c.$1 == 'player_queues/play_media')
      .$2['queue_id'];

  test('this device plays into the queue it is active on', () async {
    final ma = _FakeMa({
      'ok': true,
      'result': {'queue_id': 'syncgroup_kitchen'},
    });
    expect(await playHere(ma), isNull);
    expect(playedInto(ma), 'syncgroup_kitchen');
    expect(ma.calls.map((c) => c.$1), isNot(contains('players/all')));
  });

  test('on another source, such as Spotify Connect, this device plays '
      'into its own queue', () async {
    // Music Assistant answers no active queue while the player is on a
    // source that is not a queue.
    final ma = _FakeMa({'ok': true, 'result': null});
    expect(await playHere(ma), isNull);
    expect(playedInto(ma), 'up$_client');
  });

    test(
      'without an answer from Music Assistant it asks for a speaker',
      () async {
        final ma = _FakeMa({'ok': false, 'error': 'connection_lost'});
        expect(await playHere(ma), 'no_speaker');
        expect(ma.calls.map((c) => c.$1), isNot(contains('players/all')));
      },
    );

    test(
      'a synced Music Assistant 2.11 pl player plays into its group queue',
      () async {
        final ma = _FakeMa(
          {'ok': true, 'result': null},
          resolvedActiveQueue: {
            'ok': true,
            'result': {'queue_id': 'syncgroup_whole_house'},
          },
          customPlayers: [
            {
              'player_id': 'pl8f12ab34cd56',
              'display_name': 'Kiosk',
              'output_protocols': [
                {'output_protocol_id': _client, 'protocol_domain': 'sendspin'},
              ],
            },
          ],
        );
        expect(await playHere(ma), isNull);
        expect(playedInto(ma), 'syncgroup_whole_house');
      },
    );
}
