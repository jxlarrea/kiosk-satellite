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

/// The Sendspin server announces nothing on connect about a queue that is
/// not playing, so after an app restart a paused Music Assistant queue is
/// invisible to the app and the "Show the Sendspin player" gesture had
/// nothing to reveal (issue #178). These cover the recovery: the reveal
/// asks Music Assistant for the player's active queue and surfaces a
/// paused card from the answer.
class _FakeApi extends MusicAssistantApi {
  _FakeApi(this.track) : super(baseUrl: 'ma.local', token: 't');

  final Map<String, Object?>? track;
  int calls = 0;
  final List<(String, Map<String, Object?>)> sent = [];

  /// The queue lookup the recovered card triggers must never open a
  /// real socket from a test.
  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    sent.add((command, args));
    if (command.startsWith('players/cmd/')) {
      return const MusicAssistantResult.success(null, {});
    }
    return const MusicAssistantResult.failure('offline');
  }

  @override
  Future<Map<String, Object?>?> fetchActiveQueueTrack({
    required String playerId,
  }) async {
    calls++;
    return track;
  }
}

class _IdleRemote extends MaRemotePlayer {
  _IdleRemote({
    required super.baseUrl,
    required super.token,
    required super.playerId,
    required super.onSnapshot,
    required super.log,
    super.label,
  });

  @override
  void start() {}

  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk_satellite/sendspin');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late EventBus bus;
  late SendspinManager sendspin;
  late SettingsManager settings;
  late _FakeApi api;
  _IdleRemote? watcher;

  Future<void> build(Map<String, Object?>? track) async {
    watcher = null;
    SharedPreferences.setMockInitialValues({
      'ks.${defs.sendspinEnabled.key}': true,
      'ks.${defs.sendspinClientId.key}': 'abc123',
      'ks.${defs.sendspinMaUrl.key}': 'ma.local',
      'ks.${defs.sendspinMaToken.key}': 'token',
    });
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    sendspin = SendspinManager(bus, commands, log, settings);
    api = _FakeApi(track);
    sendspin.apiFactory = ({required baseUrl, required token}) => api;
    // The queue watcher the local player brings up with a server
    // configured must not open a socket from a test either.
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
        }) => watcher = _IdleRemote(
          baseUrl: baseUrl,
          token: token,
          playerId: playerId,
          onSnapshot: onSnapshot,
          log: log,
          label: label,
        );
    await sendspin.init();
    // Let the queued _start transition finish so _running is true.
    await Future<void>.delayed(Duration.zero);
  }

  tearDown(() async {
    await sendspin.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> reveal() async {
    bus.publish(const SendspinShowPlayerRequested());
    // The recovery awaits the API; two turns settle it.
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  test(
    'hiding Now Playing dismisses its view without stopping playback or changing preferences',
    () async {
      // The view can be up with "Now Playing" instead of the screensaver
      // off when someone opened it, so only the view on screen counts.
      await build(null);
      await settings.set(defs.sendspinFullscreen, false);
      var dismissed = 0;
      sendspin.commands.register(
        Command(
          name: 'stopScreensaver',
          description: 'test',
          handler: (_) async {
            dismissed++;
            return const CommandResult.ok();
          },
        ),
      );
      sendspin.nowPlaying.value = {'playing': true, 'title': 'Test'};
      sendspin.fullscreenActive.value = true;
      expect((await sendspin.commands.execute('hideNowPlaying', {})).ok, true);
      expect(dismissed, 0);
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(Duration.zero);
      expect((await sendspin.commands.execute('hideNowPlaying', {})).ok, true);
      expect(dismissed, 0);
      bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: true));
      await Future<void>.delayed(Duration.zero);
      expect((await sendspin.commands.execute('hideNowPlaying', {})).ok, true);
      expect(dismissed, 1);
      expect(sendspin.nowPlaying.value?['playing'], true);
      expect(settings.get(defs.sendspinFullscreen), false);
      bus.publish(
        const FullscreenViewChanged(view: 'nowPlaying', shown: false),
      );
      await Future<void>.delayed(Duration.zero);
      await sendspin.commands.execute('hideNowPlaying', {});
      expect(dismissed, 1);
    },
  );

  test('the reveal recovers a paused queue as a paused card', () async {
    await build({
      'state': 'paused',
      'title': 'First Time',
      'artist': 'Lucy Dacus',
      'album': 'Home Video',
      'durationMs': 254000,
      'positionMs': 12000,
    });
    expect(sendspin.nowPlaying.value, isNull);

    await reveal();

    final now = sendspin.nowPlaying.value;
    expect(now, isNotNull);
    expect(now!['playing'], isFalse);
    expect(now['title'], 'First Time');
    expect(now['artist'], 'Lucy Dacus');
    expect(now['positionMs'], 12000);
    // The queue's transport state is bookkeeping, not card content.
    expect(now.containsKey('state'), isFalse);
  });

  test('no queue in Music Assistant leaves nothing on screen', () async {
    await build(null);

    await reveal();

    expect(sendspin.nowPlaying.value, isNull);
    expect(api.calls, 1);
  });

  test('a playing queue is left to its own metadata', () async {
    await build({'state': 'playing', 'title': 'First Time'});

    await reveal();

    expect(sendspin.nowPlaying.value, isNull);
  });

  test('a card already on screen asks Music Assistant nothing', () async {
    await build({'state': 'paused', 'title': 'First Time'});
    await reveal();
    expect(api.calls, 1);

    await reveal();

    // The second reveal is the overlay's own business (un-dismissing);
    // no new lookup happens while a card exists.
    expect(api.calls, 1);
  });

  test('cardShown follows the override over the show_player setting', () async {
    await build({'state': 'paused', 'title': 'First Time'});
    // Nothing on screen yet: hidden whatever the setting says.
    expect(sendspin.cardShown, isFalse);

    await reveal();
    // A card with the default setting (show_player on) and no override.
    expect(sendspin.cardShown, isTrue);

    // The kiosk menu's Hide: override false wins over the setting.
    sendspin.cardOverride.value = false;
    expect(sendspin.cardShown, isFalse);

    // An explicit reveal wins over a switched-off setting (issue #257).
    await settings.set(defs.sendspinShowPlayer, false);
    sendspin.cardOverride.value = true;
    expect(sendspin.cardShown, isTrue);
    sendspin.cardOverride.value = null;
    expect(sendspin.cardShown, isFalse);
  });

  test(
    'queue watcher includes an idle inactive queue on startup without raising a follower card',
    () async {
      final watcherSnapshots = <Map<String, Object?>?>[];
      final followerSnapshots = <Map<String, Object?>?>[];
      final log = Logger();
      final w = MaRemotePlayer(
        baseUrl: 'http://ma.local:8095',
        token: 't',
        playerId: 'up387c03bd',
        includeIdleQueue: true,
        onSnapshot: watcherSnapshots.add,
        log: log,
        label: 'queue watcher',
      );
      final f = MaRemotePlayer(
        baseUrl: 'http://ma.local:8095',
        token: 't',
        playerId: 'up387c03bd',
        onSnapshot: followerSnapshots.add,
        log: log,
      );
      addTearDown(() async {
        await w.stop();
        await f.stop();
      });

      final idleQueue = {
        'queue_id': 'up387c03bd',
        'state': 'idle',
        'active': false,
        'elapsed_time': 84.4,
        'current_item': {
          'queue_item_id': 'item1',
          'duration': 391,
          'media_item': {
            'name': 'Night Shift',
            'duration': 391,
            'artists': [
              {'name': 'Lucy Dacus'},
            ],
            'album': {'name': 'Historian'},
          },
          'image': {
            'path': 'https://img.example/cover.jpg',
            'remotely_accessible': true,
            'proxy_id': 'cover1',
          },
        },
      };
      final idlePlayer = {
        'player_id': 'up387c03bd',
        'available': true,
        'playback_state': 'idle',
        'active_source': null,
        'current_media': null,
      };
      w.handleEvent('player_updated', 'up387c03bd', idlePlayer);
      w.publishQueue(idleQueue);
      f.handleEvent('player_updated', 'up387c03bd', idlePlayer);
      f.publishQueue(idleQueue);

      expect(watcherSnapshots.last, isNotNull);
      expect(watcherSnapshots.last!['title'], 'Night Shift');
      expect(watcherSnapshots.last!['artist'], 'Lucy Dacus');
      expect(watcherSnapshots.last!['album'], 'Historian');
      expect(watcherSnapshots.last!['positionMs'], 84400);
      expect(watcherSnapshots.last!['playing'], isFalse);
      expect(w.queueEmpty, isFalse);

      // A regular remote follower still keeps an idle queue off screen at startup.
      expect(followerSnapshots.last, isNull);
    },
  );

  test(
    'app restart populates queued and sendspinStatus from the Music Assistant queue while keeping nowPlaying null',
    () async {
      await build(null);
      SendspinManager.clearedGraceTime = const Duration(milliseconds: 20);
      addTearDown(
        () => SendspinManager.clearedGraceTime = const Duration(seconds: 2),
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getStatus') {
          return <String, Object?>{
            'connected': true,
            'paired': true,
            'hasPairingRecord': true,
            'serverName': 'Music Assistant',
            'playbackState': 'stopped',
            'title': null,
            'artist': null,
            'album': null,
            'supportedCommands': const ['play', 'pause', 'next', 'previous'],
          };
        }
        if (call.method == 'control') return false;
        return null;
      });
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );

      await fromNative('stateChanged', {
        'connected': true,
        'paired': true,
        'serverName': 'Music Assistant',
        'playbackState': 'stopped',
      });
      await fromNative('metadataChanged', {
        'title': '',
        'artist': '',
        'album': '',
        'artworkUrl': '',
      });

      expect(watcher, isNotNull);
      watcher!.onSnapshot({
        'title': 'Night Shift',
        'artist': 'Lucy Dacus',
        'album': 'Historian',
        'artworkUrl': 'http://ma.local:8095/imageproxy/cover1?size=512&fmt=jpg',
        'positionMs': 84000,
        'durationMs': 391000,
        'receivedAt': 1000,
        'playing': false,
        'timeFresh': true,
        'supportedCommands': MaRemotePlayer.commands,
        'shuffle': false,
        'repeat': 'off',
      });

      // Floating card and fullscreen view stay off until playback or reveal.
      expect(sendspin.nowPlaying.value, isNull);

      // Native dashboard media card reads queued.
      final q = sendspin.queued.value;
      expect(q, isNotNull);
      expect(q!['title'], 'Night Shift');
      expect(q['artist'], 'Lucy Dacus');
      expect(q['album'], 'Historian');
      expect(q['positionMs'], 84000);
      expect(q['durationMs'], 391000);
      expect(q['playing'], isFalse);
      expect(q['supportedCommands'], contains('play'));

      // Remote Admin Overview reads sendspinStatus, even when native getStatus has null title.
      final status =
          (await sendspin.commands.execute('sendspinStatus', const {})).data
              as Map;
      expect(status['title'], 'Night Shift');
      expect(status['artist'], 'Lucy Dacus');
      expect(status['album'], 'Historian');
      expect(status['positionMs'], 84000);
      expect(status['durationMs'], 391000);
      expect(status['playing'], isFalse);

      // Pressing Play while idle falls back to Music Assistant players/cmd/play.
      expect(await sendspin.control('play'), isTrue);
      expect(
        api.sent.any(
          (c) => c.$1 == 'players/cmd/play' && c.$2['player_id'] == 'abc123',
        ),
        isTrue,
      );

      // Clearing the queue in Music Assistant clears queued and sendspinStatus.
      watcher!.queueEmpty = true;
      watcher!.onSnapshot(null);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sendspin.queued.value, isNull);
      final cleared =
          (await sendspin.commands.execute('sendspinStatus', const {})).data
              as Map;
      expect(cleared['title'], isNull);
    },
  );
}
