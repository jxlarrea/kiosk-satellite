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

  Future<MusicLibraryManager> library(
    _FakeMa ma, {
    Logger? logger,
    String Function()? ownMaPlayerId,
    String localName = '',
  }) async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final log = logger ?? Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    await settings.set(defs.sendspinEnabled, true);
    await settings.set(defs.sendspinClientId, _client);
    await settings.set(defs.sendspinMaUrl, 'http://ma.local:8095');
    await settings.set(defs.sendspinMaToken, 'token');
    if (localName.isNotEmpty) {
      await settings.set(defs.sendspinLocalPlayerName, localName);
    }
    final lib = MusicLibraryManager(
      bus,
      commands,
      log,
      settings,
      ma: ma,
      ownMaPlayerId: ownMaPlayerId,
    );
    await lib.init();
    lib.visible.value = true;
    return lib;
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

  test('without an answer from Music Assistant it asks for a speaker', () async {
    final log = Logger();
    final ma = _FakeMa({
      'ok': false,
      'error': {'code': 'connection_lost', 'message': 'socket closed'},
    });
    final lib = await library(ma, logger: log);
    expect(await lib.play(track, PlayMode.replace), 'no_speaker');
    expect(ma.calls.map((c) => c.$1), isNot(contains('players/all')));
    final messages = [for (final e in log.recent) '${e.tag}: ${e.message}'];
    expect(
      messages,
      contains(
        'library: own player queue lookup failed for $_client: '
        'connection_lost (socket closed)',
      ),
    );
    expect(
      messages,
      contains('library: play spotify://track/1 on this device: no_speaker'),
    );
  });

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

  test(
    'a player-filtered Music Assistant 2.11 token resolves the pl player '
    'after get_active_queue refuses the raw protocol id',
    () async {
      final log = Logger();
      final ma = _FakeMa(
        {
          'ok': false,
          'error': {
            'code': '20',
            'message': 'kiosk does not have access to player $_client',
          },
        },
        resolvedActiveQueue: {
          'ok': true,
          'result': {'queue_id': 'pl8f12ab34cd56'},
        },
        customPlayers: [
          {
            'player_id': 'pl8f12ab34cd56',
            'display_name': 'Echo Show 5',
            'protocols': [
              {'protocol_id': _client, 'domain': 'sendspin'},
            ],
          },
        ],
      );
      final lib = await library(ma, logger: log, localName: 'Echo Show 5');
      expect(await lib.play(track, PlayMode.replace), isNull);
      expect(playedInto(ma), 'pl8f12ab34cd56');

      final messages = [for (final e in log.recent) '${e.tag}: ${e.message}'];
      expect(
        messages,
        contains(
          'library: active queue lookup for $_client refused '
          '(20 (kiosk does not have access to player $_client)), '
          'resolving via players/all',
        ),
      );
      expect(
        messages,
        contains('library: play track replace on this device'),
      );

      // Subsequent plays reuse the cached pl player id directly.
      ma.calls.clear();
      expect(await lib.play(track, PlayMode.replace), isNull);
      expect(ma.calls.map((c) => c.$1), isNot(contains('players/all')));
      expect(
        ma.calls.firstWhere((c) => c.$1 == 'player_queues/get_active_queue').$2,
        {'player_id': 'pl8f12ab34cd56'},
      );
    },
  );

  test(
    'reuses SendspinManager resolved player id without probing the raw '
    'Sendspin client id',
    () async {
      final ma = _FakeMa(
        {'ok': false, 'error': 'unexpected_raw_client_probe'},
        resolvedActiveQueue: {
          'ok': true,
          'result': {'queue_id': 'pl8f12ab34cd56'},
        },
      );
      final lib = await library(ma, ownMaPlayerId: () => 'pl8f12ab34cd56');
      expect(await lib.play(track, PlayMode.replace), isNull);
      expect(playedInto(ma), 'pl8f12ab34cd56');
      expect(ma.calls.map((c) => c.$1), isNot(contains('players/all')));
      expect(
        ma.calls.firstWhere((c) => c.$1 == 'player_queues/get_active_queue').$2,
        {'player_id': 'pl8f12ab34cd56'},
      );
    },
  );

  test(
    'logs the listed players when this device cannot be matched in '
    'Music Assistant',
    () async {
      final log = Logger();
      final ma = _FakeMa(
        {'ok': true, 'result': null},
        customPlayers: [
          {'player_id': 'pl_kitchen', 'display_name': 'Kitchen'},
          {'player_id': 'pl_patio', 'display_name': 'Patio'},
        ],
      );
      final lib = await library(ma, logger: log, localName: 'Echo Show 5');
      expect(await lib.play(track, PlayMode.replace), 'no_speaker');

      final messages = [for (final e in log.recent) '${e.tag}: ${e.message}'];
      expect(
        messages,
        contains(
          'library: own player not found in Music Assistant for '
          'clientId=$_client localName="Echo Show 5" among 2 player(s): '
          'pl_kitchen (Kitchen), pl_patio (Patio)',
        ),
      );
      expect(
        messages,
        contains('library: play spotify://track/1 on this device: no_speaker'),
      );
    },
  );
}
