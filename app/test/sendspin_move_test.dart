import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/sendspin/ma_remote_player.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/sendspin_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Moving the followed player's music to another Music Assistant player
/// (issue #1857): what can move, the one transfer command it sends and
/// the followed player, which a move never changes.

const _players = [
  {
    'player_id': 'upstairs',
    'display_name': 'Upstairs',
    'available': true,
    'enabled': true,
  },
  {
    'player_id': 'patio',
    'display_name': 'Patio',
    'available': true,
    'enabled': true,
  },
  {
    'player_id': 'upabc123',
    'display_name': 'Wall Tablet',
    'available': true,
    'enabled': true,
  },
];

/// A Music Assistant that lists [_players], answers the active queue of
/// a player from [queues] and takes or refuses transfers.
class _Api extends MusicAssistantApi {
  _Api(this.server) : super(baseUrl: 'ma.local', token: 't');

  final _Server server;

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    server.calls.add((command, Map<String, Object?>.from(args)));
    switch (command) {
      case 'players/all':
        return const MusicAssistantResult.success(_players, {});
      case 'player_queues/get_active_queue':
        final queue = server.queues['${args['player_id']}'];
        return queue == null
            ? const MusicAssistantResult.failure('no player')
            : MusicAssistantResult.success({'queue_id': queue}, const {});
      case 'player_queues/transfer':
        final answer = server.transfers.isEmpty
            ? null
            : server.transfers.removeAt(0);
        return answer ?? const MusicAssistantResult.success(null, {});
    }
    return const MusicAssistantResult.success(null, {});
  }

  @override
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
  }) async => null;

  @override
  Future<Map<String, Object?>?> fetchActiveQueueTrack({
    required String playerId,
  }) async => null;

  @override
  Future<bool?> groupHolds(
    String groupId,
    String clientId, {
    String ownName = '',
  }) async => false;
}

class _Server {
  final calls = <(String, Map<String, Object?>)>[];

  /// The queue Music Assistant answers for a player id.
  final queues = <String, String>{'upstairs': 'upstairs'};

  /// What the next transfers answer, in order. Past the list they succeed.
  final transfers = <MusicAssistantResult>[];

  List<Map<String, Object?>> get sent => [
    for (final c in calls)
      if (c.$1 == 'player_queues/transfer') c.$2,
  ];
}

class _Remote extends MaRemotePlayer {
  _Remote({
    required super.baseUrl,
    required super.token,
    required super.playerId,
    required super.onSnapshot,
    required super.log,
    super.label,
    super.showInputs,
    super.showBluetooth,
  });

  @override
  void start() {}

  @override
  Future<void> stop() async {}
}

Map<String, Object?> _queue() => {
  'queue_id': 'upstairs',
  'state': 'playing',
  'elapsed_time': 12.5,
  'current_item': {
    'name': 'Phoenix - After Midnight',
    'duration': 188,
    'media_item': {
      'name': 'After Midnight',
      'duration': 188,
      'artists': [
        {'name': 'Phoenix'},
      ],
    },
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk_satellite/sendspin');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late SettingsManager settings;
  late SendspinManager sendspin;
  late _Server server;
  _Remote? remote;

  /// A kiosk that follows Upstairs, or with [player] empty its own player.
  Future<void> build({
    String player = 'ma:upstairs',
    bool playing = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.${defs.deviceName.key}': 'Wall Tablet',
      'ks.${defs.sendspinEnabled.key}': true,
      'ks.${defs.sendspinClientId.key}': 'abc123',
      'ks.${defs.sendspinMaUrl.key}': 'ma.local',
      'ks.${defs.sendspinMaToken.key}': 'token',
      'ks.${defs.sendspinPlayer.key}': player,
      if (player.isNotEmpty) 'ks.${defs.sendspinPlayerSource.key}': 'ma',
      if (player.isNotEmpty) 'ks.${defs.sendspinPlayerName.key}': 'Upstairs',
    });
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    sendspin = SendspinManager(bus, commands, log, settings);
    server = _Server();
    sendspin.apiFactory = ({required baseUrl, required token}) => _Api(server);
    remote = null;
    sendspin.remoteFactory =
        ({
          required baseUrl,
          required token,
          required playerId,
          required onSnapshot,
          required log,
          String label = 'remote player',
          bool showInputs = false,
          bool showBluetooth = true,
        }) {
          final made = _Remote(
            baseUrl: baseUrl,
            token: token,
            playerId: playerId,
            onSnapshot: onSnapshot,
            log: log,
            label: label,
            showInputs: showInputs,
            showBluetooth: showBluetooth,
          );
          if (label == 'remote player') remote = made;
          return made;
        };
    await sendspin.init();
    await Future<void>.delayed(Duration.zero);
    if (playing && player.isNotEmpty) {
      remote!.publishQueue(_queue());
      await Future<void>.delayed(Duration.zero);
    }
    server.calls.clear();
  }

  tearDown(() async {
    await sendspin.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('a followed Music Assistant player with a track can move', () async {
    await build();
    expect(sendspin.moveAvailable, isTrue);
  });

  test('nothing loaded has nothing to move', () async {
    await build(playing: false);
    expect(sendspin.moveAvailable, isFalse);
    expect(await sendspin.moveMusic('ma:patio'), isNotNull);
    expect(server.sent, isEmpty);
  });

  test('moves the active queue once and keeps the followed player', () async {
    await build();
    expect(await sendspin.moveMusic('ma:patio'), isNull);
    // One command, with auto_play left out so the music plays on only
    // if it was playing.
    expect(server.sent, [
      {'source_queue_id': 'upstairs', 'target_queue_id': 'patio'},
    ]);
    // Who is followed is not the move's to change.
    expect(settings.get(defs.sendspinPlayerSource), 'ma');
    expect(settings.get(defs.sendspinPlayer), 'ma:upstairs');
    expect(settings.get(defs.sendspinPlayerName), 'Upstairs');
  });

  test('a device on its own player stays on it', () async {
    await build(player: '');
    server.queues['abc123'] = 'upabc123';
    // Its own player with a track, as the native player reports one.
    sendspin.nowPlaying.value = const {'title': 'After Midnight'};
    expect(sendspin.moveAvailable, isTrue);
    expect(await sendspin.moveMusic('ma:patio'), isNull);
    expect(server.sent, [
      {'source_queue_id': 'upabc123', 'target_queue_id': 'patio'},
    ]);
    // Still its own player, so still a speaker in Music Assistant.
    expect(settings.get(defs.sendspinPlayerSource), '');
    expect(settings.get(defs.sendspinPlayer), '');
  });

  test('the queue of the group the player plays in is the one moved', () async {
    await build();
    server.queues['upstairs'] = 'all_upstairs';
    expect(await sendspin.moveMusic('ma:patio'), isNull);
    expect(server.sent.single['source_queue_id'], 'all_upstairs');
  });

  test('a refusal says why and is not sent again', () async {
    await build();
    server.transfers.add(
      const MusicAssistantResult.failure('Patio is not available'),
    );
    expect(await sendspin.moveMusic('ma:patio'), 'Patio is not available');
    expect(server.sent, hasLength(1));
    expect(settings.get(defs.sendspinPlayer), 'ma:upstairs');
  });

  test('the player the music is on already is no target', () async {
    await build();
    expect(await sendspin.moveMusic('ma:upstairs'), isNotNull);
    expect(server.sent, isEmpty);
  });

  test('only another Music Assistant player can take the music', () async {
    await build();
    expect(await sendspin.moveMusic('sonos:RINCON_1'), isNotNull);
    expect(await sendspin.moveMusic('ha:media_player.tv'), isNotNull);
    // This device's own player is offline while another is followed, and
    // a move does not go back to it.
    expect(await sendspin.moveMusic(''), isNotNull);
    expect(await sendspin.moveMusic('ma:upabc123'), isNotNull);
    expect(server.sent, isEmpty);
    expect(settings.get(defs.sendspinPlayer), 'ma:upstairs');
  });

  test('mediaPlayerMove takes the player by name or by id', () async {
    await build();
    var result = await sendspin.commands.execute('mediaPlayerMove', {
      'player': 'patio',
    });
    expect(result.ok, isTrue);
    expect(result.data, {
      'source': 'music_assistant',
      'id': 'patio',
      'name': 'Patio',
    });
    expect(settings.get(defs.sendspinPlayer), 'ma:upstairs');
    // Nobody of that name, no name at all and this device.
    for (final player in ['Garage', '', 'device']) {
      result = await sendspin.commands.execute('mediaPlayerMove', {
        'player': player,
      });
      expect(result.ok, isFalse, reason: player);
    }
    expect(server.sent, hasLength(1));
  });
}
