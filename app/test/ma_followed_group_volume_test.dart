import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/sendspin/ma_remote_player.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/sendspin_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The volume slider, the mute button and the volume buttons for a
/// followed Music Assistant player that plays in a group. A speaker other
/// speakers were joined to stays a plain player there, and Music
/// Assistant's volume_set and volume_mute for a plain player reach that
/// player alone: muted from the kiosk, the rest of the group kept
/// playing. With Adjust the group volume on they go to the group's own
/// commands, which take a leader's or a member's id.

class _Api extends MusicAssistantApi {
  _Api() : super(baseUrl: 'ma.local', token: 'token');

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async => const MusicAssistantResult.success(null, {});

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
}

/// A follower that records what the manager asks of it.
class _Followed extends MaRemotePlayer {
  _Followed({
    required super.playerId,
    required super.onSnapshot,
    required super.log,
  }) : super(baseUrl: 'ma.local', token: 'token');

  final asked = <String>[];

  @override
  void start() {}

  @override
  Future<void> stop() async {}

  @override
  Future<bool> setVolume(int percent) async {
    asked.add('volume $percent');
    return true;
  }

  @override
  Future<bool> setMute(bool muted) async {
    asked.add('mute $muted');
    return true;
  }

  @override
  Future<bool> setGroupVolume(int percent) async {
    asked.add('group volume $percent');
    return true;
  }

  @override
  Future<bool> setGroupMute(bool muted) async {
    asked.add('group mute $muted');
    return true;
  }
}

Map<String, Object?> _player({
  List<String> members = const [],
  String? syncedTo,
}) => {
  'player_id': 'p1',
  'type': 'player',
  'available': true,
  'playback_state': 'playing',
  'active_source': 'p1',
  'current_media': {'uri': 'library://track/1', 'title': 'Hey Jude'},
  'volume_level': 35,
  'volume_muted': false,
  'group_members': members,
  'synced_to': syncedTo,
  'group_volume': 35,
  'group_volume_muted': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the manager', () {
    const channel = MethodChannel('kiosk_satellite/sendspin');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late EventBus bus;
    late SettingsManager settings;
    late SendspinManager manager;
    _Followed? followed;

    Future<void> boot({bool? groupVolume, String volumeKeys = 'off'}) async {
      SharedPreferences.setMockInitialValues({
        'ks.sendspin.enabled': true,
        'ks.sendspin.client_id': 'tablet',
        'ks.sendspin.ma_url': 'ma.local',
        'ks.sendspin.ma_token': 'token',
        'ks.sendspin.player': 'ma:p1',
        'ks.sendspin.player_source': 'ma',
        'ks.sendspin.player_name': 'Living Room',
        'ks.sendspin.lyrics': false,
        'ks.sendspin.ma_group_volume': ?groupVolume,
        'ks.sendspin.volume_keys': volumeKeys,
        'ks.audio.media_volume': 30,
      });
      followed = null;
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      manager = SendspinManager(bus, commands, log, settings);
      manager.apiFactory = ({required baseUrl, required token}) => _Api();
      manager.remoteFactory =
          ({
            required baseUrl,
            required token,
            required playerId,
            required onSnapshot,
            required log,
            String label = 'remote player',
            bool showInputs = false,
            bool showBluetooth = true,
          }) => followed = _Followed(
            playerId: playerId,
            onSnapshot: onSnapshot,
            log: log,
          );
      await manager.init();
      addTearDown(manager.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    /// The followed player's snapshot: its own level and mute, and its
    /// group's while it plays in one.
    void playing({
      int volume = 20,
      bool? muted = false,
      int? groupVolume,
      bool? groupMuted,
      bool held = false,
    }) => followed!.onSnapshot({
      'title': 'Song',
      'playing': !held,
      'held': ?(held ? true : null),
      'volume': volume,
      'muted': ?muted,
      'groupVolume': ?groupVolume,
      'groupMuted': ?groupMuted,
      'supportedCommands': ['play', 'pause', 'volume'],
    });

    test('the switch is on by default, for a Music Assistant player', () {
      expect(defs.sendspinMaGroupVolume.defaultValue, isTrue);
      expect(defs.sendspinMaGroupVolume.dependsOn, 'sendspin.player_source');
      expect(defs.sendspinMaGroupVolume.dependsOnValue, ['ma']);
      // On the main Media Player page, right above the volume buttons.
      expect(defs.sendspinMaGroupVolume.subpage, isNull);
      final keys = [for (final d in defs.allSettings) d.key];
      expect(
        keys.indexOf('sendspin.ma_group_volume'),
        keys.indexOf('sendspin.volume_keys') - 1,
      );
    });

    test('grouped, the slider shows and sets the group volume', () async {
      await boot();
      playing(groupVolume: 55, groupMuted: false);
      expect(manager.groupVolumeActive, isTrue);
      expect(manager.volumeLevel, 55);
      expect(await manager.setVolume(70), isTrue);
      expect(followed!.asked, ['group volume 70']);
    });

    test('grouped, mute mutes the group', () async {
      await boot();
      playing(groupVolume: 55, groupMuted: false);
      expect(manager.muted, isFalse);
      await manager.toggleMute();
      expect(followed!.asked, ['group mute true']);
      playing(muted: true, groupVolume: 55, groupMuted: true);
      expect(manager.muted, isTrue);
      await manager.toggleMute();
      expect(followed!.asked, ['group mute true', 'group mute false']);
    });

    test('the group mute shows for a speaker with no mute to report', () async {
      await boot();
      playing(muted: null, groupVolume: 55, groupMuted: true);
      expect(manager.muted, isTrue);
    });

    test('one speaker muted alone is unmuted with the group', () async {
      // What a mute from an older version left behind. Music Assistant
      // reports no group mute while only some speakers are muted.
      await boot();
      playing(muted: true, groupVolume: 55);
      expect(manager.muted, isTrue);
      await manager.toggleMute();
      expect(followed!.asked, ['group mute false']);
    });

    test('a track the player only holds takes the group volume too', () async {
      await boot();
      playing(groupVolume: 55, groupMuted: false, held: true);
      expect(manager.nowPlaying.value, isNull);
      expect(manager.volumeLevel, 55);
      await manager.setVolume(40);
      expect(followed!.asked, ['group volume 40']);
    });

    test('alone, the slider and mute are the player\'s own', () async {
      await boot();
      playing(groupVolume: 55, groupMuted: false);
      playing(volume: 20);
      expect(manager.groupVolumeActive, isFalse);
      expect(manager.volumeLevel, 20);
      await manager.setVolume(40);
      await manager.toggleMute();
      expect(followed!.asked, ['volume 40', 'mute true']);
    });

    test('with the switch off they stay on the followed player', () async {
      await boot(groupVolume: false);
      playing(groupVolume: 55, groupMuted: true);
      expect(manager.groupVolumeActive, isFalse);
      expect(manager.volumeLevel, 20);
      expect(manager.muted, isFalse);
      await manager.setVolume(40);
      await manager.toggleMute();
      expect(followed!.asked, ['volume 40', 'mute true']);
    });

    test('the volume buttons move the group', () async {
      await boot(volumeKeys: 'playing');
      playing(groupVolume: 55, groupMuted: false);
      bus.publish(const VolumeKeyPressed(direction: 'up'));
      await pumpEventQueue();
      expect(followed!.asked, ['group volume 60']);
      bus.publish(const VolumeKeyPressed(direction: 'mute'));
      await pumpEventQueue();
      expect(followed!.asked, ['group volume 60', 'group mute true']);
    });
  });

  group('the follower', () {
    late HttpServer server;
    late MaRemotePlayer remote;
    late List<Map<String, Object?>?> emitted;
    late List<String> sent;

    /// Follow p1 as a fake Music Assistant reports it, [leader] being the
    /// player it is synced to, and wait for its first snapshot.
    Future<void> follow(
      Map<String, Object?> player, {
      Map<String, Object?>? leader,
    }) async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((message) {
          final call = jsonDecode(message as String) as Map;
          final command = '${call['command']}';
          final args = (call['args'] as Map?) ?? const {};
          if (command.startsWith('players/cmd/')) {
            sent.add(
              '$command ${args['player_id']} '
              '${args['muted'] ?? args['volume_level']}',
            );
          }
          final Object? result = switch (command) {
            'players/get' when args['player_id'] == 'p1' => player,
            'players/get' when args['player_id'] == 'lead' => leader,
            'players/all' => [player, ?leader],
            _ => null,
          };
          socket.add(
            jsonEncode({'message_id': call['message_id'], 'result': result}),
          );
        });
      });
      final ready = Completer<void>();
      remote = MaRemotePlayer(
        baseUrl: 'http://127.0.0.1:${server.port}',
        token: 'test',
        playerId: 'p1',
        log: Logger(),
        onSnapshot: (snap) {
          emitted.add(snap);
          if (snap != null && !ready.isCompleted) ready.complete();
        },
      );
      remote.start();
      await ready.future.timeout(const Duration(seconds: 5));
    }

    setUp(() {
      // The widget binding answers every HTTP request itself: the fake
      // Music Assistant below needs a real loopback socket.
      HttpOverrides.global = null;
      emitted = [];
      sent = [];
    });

    tearDown(() async {
      await remote.stop();
      await server.close(force: true);
    });

    test('a player that leads a group carries and sets the group\'s', () async {
      await follow(_player(members: ['p1', 'p2']));
      expect(emitted.last!['groupVolume'], 35);
      expect(emitted.last!['groupMuted'], isFalse);
      expect(emitted.last!['groupOthers'], 1);
      expect(await remote.setGroupMute(true), isTrue);
      expect(sent, ['players/cmd/group_volume_mute p1 true']);
      // Shown at once, before the members report back.
      expect(emitted.last!['groupMuted'], isTrue);
      expect(await remote.setGroupVolume(50), isTrue);
      expect(sent.last, 'players/cmd/group_volume p1 50');
      expect(emitted.last!['groupVolume'], 50);
      // Its own mute still reaches it alone.
      expect(await remote.setMute(false), isTrue);
      expect(sent.last, 'players/cmd/volume_mute p1 false');
    });

    test('a player synced to another carries its leader\'s', () async {
      await follow(
        _player(syncedTo: 'lead'),
        leader: {
          'player_id': 'lead',
          'type': 'player',
          'volume_level': 50,
          'volume_muted': false,
          'group_members': ['lead', 'p1', 'p3'],
          'group_volume': 50,
          'group_volume_muted': false,
        },
      );
      expect(emitted.last!['groupVolume'], 50);
      expect(emitted.last!['volume'], 35);
      // The leader and the third speaker.
      expect(emitted.last!['groupOthers'], 2);
      // Music Assistant takes a member's id for its leader's.
      expect(await remote.setGroupMute(true), isTrue);
      expect(sent, ['players/cmd/group_volume_mute p1 true']);
    });

    test('a player on its own carries no group volume', () async {
      await follow(_player());
      expect(emitted.last!.containsKey('groupVolume'), isFalse);
      expect(emitted.last!.containsKey('groupMuted'), isFalse);
      expect(emitted.last!.containsKey('groupOthers'), isFalse);
    });
  });
}
