import 'dart:convert';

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

/// A Music Assistant that lists this device under a universal player
/// wrapping its Sendspin client id.
class _FakeApi extends MusicAssistantApi {
  _FakeApi() : super(baseUrl: 'ma.local', token: 't');

  static final calls = <String>[];
  static var listed = true;

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(command);
    return MusicAssistantResult.success(
      switch (command) {
        'players/all' => [
          {'player_id': 'other', 'name': 'Office'},
          if (listed) {'player_id': 'up_abc123', 'name': 'Kitchen Tablet'},
        ],
        _ => null,
      },
      const {'server_id': 'srv1', 'server_version': '2.10.2', 'name': 'Home'},
    );
  }
}

class _FakeRemote extends MaRemotePlayer {
  _FakeRemote({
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

/// What plugins read and hear of the local player (issue #1053): its
/// Sendspin identity and the Music Assistant player that stands for it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/sendspin');
  late EventBus bus;
  late SettingsManager settings;
  late SendspinManager sendspin;
  late CommandRegistry commands;
  late List<Map<String, Object?>> events;
  _FakeRemote? remote;

  Future<void> fromNative(String method, Map<String, Object?> args) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, args),
            ),
            (_) {},
          );

  Future<void> build(Map<String, Object> prefs) async {
    _FakeApi.calls.clear();
    _FakeApi.listed = true;
    remote = null;
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.enabled': true,
      'ks.sendspin.client_id': 'abc123',
      'ks.device.name': 'Kitchen Tablet',
      ...prefs,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    sendspin = SendspinManager(bus, commands, log, settings);
    sendspin.apiFactory = ({required baseUrl, required token}) => _FakeApi();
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
        }) => remote = _FakeRemote(
          baseUrl: baseUrl,
          token: token,
          playerId: playerId,
          onSnapshot: onSnapshot,
          log: log,
          label: label,
        );
    events = [];
    bus.on<SendspinPlayerChanged>().listen((e) => events.add(e.player));
    await sendspin.init();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    addTearDown(sendspin.dispose);
  }

  test('a connected player names its Music Assistant player', () async {
    await build({
      'ks.sendspin.ma_url': 'ma.local',
      'ks.sendspin.ma_token': 'token',
    });
    expect(events.last, containsPair('running', true));
    expect(events.last, containsPair('connected', false));
    expect(_FakeApi.calls, isNot(contains('players/all')));
    await fromNative('stateChanged', {
      'connected': true,
      'serverName': 'Music Assistant',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, {
      'enabled': true,
      'running': true,
      'connected': true,
      'paired': false,
      'playing': false,
      'clientId': 'abc123',
      'playerName': 'Kitchen Tablet',
      'serverName': 'Music Assistant',
      'maConfigured': true,
      'maPlayerId': 'up_abc123',
      'maServerId': 'srv1',
      'maServerName': 'Home',
      'maServerVersion': '2.10.2',
    });
    final read = await commands.execute('sendspinPlayer', const {});
    expect(read.data, events.last);
    // A repeated state report asks Music Assistant nothing new.
    final asked = _FakeApi.calls.where((c) => c == 'players/all').length;
    await fromNative('stateChanged', {'connected': true});
    expect(_FakeApi.calls.where((c) => c == 'players/all').length, asked);
    // Disconnected: the server name goes, Music Assistant still knows the
    // player.
    final before = events.length;
    await fromNative('stateChanged', {'connected': false});
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(before + 1));
    expect(events.last, containsPair('connected', false));
    expect(events.last, containsPair('serverName', ''));
    expect(events.last, containsPair('maPlayerId', 'up_abc123'));
  });

  test('without Music Assistant the identity is Sendspin only', () async {
    await build(const {});
    await fromNative('stateChanged', {
      'connected': true,
      'serverName': 'Music Assistant',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, containsPair('connected', true));
    expect(events.last, containsPair('maConfigured', false));
    expect(events.last, containsPair('maPlayerId', ''));
    expect(_FakeApi.calls, isEmpty);
  });

  test('playing follows the local player', () async {
    await build(const {});
    await fromNative('stateChanged', {'connected': true});
    await fromNative('metadataChanged', {'title': 'Song'});
    await fromNative('playingChanged', {'playing': true});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, containsPair('playing', true));
    final read = await commands.execute('sendspinPlayer', const {});
    expect((read.data as Map)['playing'], isTrue);
    // A pause is heard once the track-change grace has ruled out a song
    // boundary.
    await fromNative('playingChanged', {'playing': false});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, containsPair('playing', true));
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    expect(events.last, containsPair('playing', false));
  });

  test('playing follows the followed player', () async {
    await build({
      'ks.sendspin.ma_url': 'ma.local',
      'ks.sendspin.ma_token': 'token',
      'ks.sendspin.player': 'ma:p1',
      'ks.sendspin.player_source': 'ma',
      'ks.sendspin.player_name': 'Kitchen',
    });
    expect(remote, isNotNull);
    expect(remote!.playerId, 'p1');
    remote!.onSnapshot({'title': 'Song', 'playing': true});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, containsPair('playing', true));
    remote!.onSnapshot({'title': 'Song', 'playing': false});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.last, containsPair('playing', false));
  });

  test('turning the player off is heard', () async {
    await build(const {});
    await settings.set(defs.sendspinEnabled, false);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(events.last, containsPair('enabled', false));
    expect(events.last, containsPair('running', false));
  });

  test('adopts the native X25519 clientId and resolves a 2.11 pl player', () async {
    const x25519Id = '9kT7xV1_mP3qR8wN2zL5aB4cD6eF0gH1iJ2kL3mN4oP';
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.enabled': true,
      'ks.device.name': 'Kitchen Tablet',
      'ks.sendspin.ma_url': 'ma.local',
      'ks.sendspin.ma_token': 'token',
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var startCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        startCalls++;
        expect((call.arguments as Map)['resetIdentity'], isTrue);
        return x25519Id;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    sendspin = SendspinManager(bus, commands, log, settings);
    sendspin.apiFactory = ({required baseUrl, required token}) =>
        _PlFakeApi(x25519Id);
    _FakeRemote? watcher;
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
        }) => watcher = _FakeRemote(
          baseUrl: baseUrl,
          token: token,
          playerId: playerId,
          onSnapshot: onSnapshot,
          log: log,
          label: label,
        );
    await sendspin.init();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    addTearDown(sendspin.dispose);

    expect(settings.get(defs.sendspinClientId), x25519Id);
    expect(startCalls, 1);

    await fromNative('stateChanged', {
      'connected': true,
      'serverName': 'Music Assistant',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(sendspin.isOwnPlayer('pl8f12ab34cd56'), isTrue);
    expect(watcher?.playerId, 'pl8f12ab34cd56');

    // Unchanged 5s queue watcher snapshots do not re-emit nowPlaying.
    await fromNative('metadataChanged', {'title': 'Song', 'artist': 'Band'});
    await fromNative('playingChanged', {'playing': true});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    var notifications = 0;
    sendspin.nowPlaying.addListener(() => notifications++);
    watcher!.onSnapshot({
      'title': 'Song',
      'playing': true,
      'mediaType': 'track',
      'mediaUri': 'library://track/1',
      'positionMs': 1000,
      'receivedAt': DateTime.now().millisecondsSinceEpoch,
    });
    expect(notifications, 1);
    watcher!.onSnapshot({
      'title': 'Song',
      'playing': true,
      'mediaType': 'track',
      'mediaUri': 'library://track/1',
      'positionMs': 1200,
      'receivedAt': DateTime.now().millisecondsSinceEpoch,
    });
    expect(notifications, 1);
  });

  test(
    'pairing token, live requirePairing and backup identity restore stay per device',
    () async {
      expect(defs.sendspinRequirePairing.perDevice, isTrue);
      expect(defs.sendspinIdentityState.perDevice, isTrue);
      expect(defs.sendspinIdentityState.secret, isTrue);
      expect(defs.sendspinIdentityState.hidden, isTrue);

      const x25519Id = 'xlF3zmGt5Iwp0or7_vJci7nhlzPVg6n9vOS2Yocvpw4';
      final spToken = 'SP:${'B' * 104}';
      final snapJson = jsonEncode({
        'blobs': {'keypair': '01' * 32, 'pairing_psk': '02' * 32},
        'hasPairingRecord': false,
        'pairingToken': spToken,
      });

      SharedPreferences.setMockInitialValues({
        'ks.sendspin.enabled': true,
        'ks.device.name': 'Tablet',
      });
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'start') {
          final args = (call.arguments as Map).cast<String, Object?>();
          if (args['restoreIdentity'] == true) {
            return {
              'clientId': 'restored_x25519_client_id_from_backup_00001',
              'pairingToken': 'SP:${'R' * 104}',
              'paired': false,
              'hasPairingRecord': true,
              'identityState': args['identityState'],
            };
          }
          return {
            'clientId': x25519Id,
            'pairingToken': spToken,
            'paired': false,
            'hasPairingRecord': false,
            'identityState': snapJson,
          };
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      sendspin = SendspinManager(bus, commands, log, settings);
      await sendspin.init();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      addTearDown(sendspin.dispose);

      // Native start map populates sendspinPairing and secret identity state,
      // while keeping pairingToken out of plugin-visible sendspinPlayer.
      final pairingCmd = await commands.execute('sendspinPairing', const {});
      expect(pairingCmd.ok, isTrue);
      expect((pairingCmd.data as Map)['pairingToken'], spToken);
      expect((pairingCmd.data as Map)['paired'], isFalse);
      expect(sendspin.playerIdentity.containsKey('pairingToken'), isFalse);
      expect(sendspin.playerIdentity['paired'], isFalse);
      expect(settings.get(defs.sendspinIdentityState), snapJson);

      // Plain settings export omits secret identity state; full config export keeps it.
      expect(
        settings.export().containsKey(defs.sendspinIdentityState.key),
        isFalse,
      );
      final exported = await commands.execute('exportConfig', {
        'dashboards': false,
      });
      expect(exported.ok, isTrue);
      final exportedSettings =
          ((exported.data as Map)['settings'] as Map).cast<String, Object?>();
      expect(exportedSettings[defs.sendspinIdentityState.key], snapJson);

      // Live paired state updates both pairing notifier and sendspinPlayer.
      await fromNative('stateChanged', {
        'connected': true,
        'paired': true,
        'hasPairingRecord': true,
        'serverName': 'Home Music',
      });
      expect(sendspin.pairing.value.paired, isTrue);
      expect(sendspin.pairing.value.serverName, 'Home Music');
      expect(sendspin.playerIdentity['paired'], isTrue);

      // Toggling sendspin.require_pairing calls setRequirePairing live without restarting.
      final startsBeforeToggle =
          calls.where((c) => c.method == 'start').length;
      await settings.set(defs.sendspinRequirePairing, true);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        calls.where((c) => c.method == 'setRequirePairing').single.arguments,
        {'enabled': true},
      );
      expect(
        calls.where((c) => c.method == 'start').length,
        startsBeforeToggle,
      );

      // Replacement-device import (adoptIdentity: true) restores the backup's
      // cryptographic identity and restarts the player with restoreIdentity: true.
      final backupToken = 'SP:${'R' * 104}';
      final backupSnap = jsonEncode({
        'blobs': {
          'keypair': 'aa' * 32,
          'pairing_psk': 'bb' * 32,
          'rec_0': 'cc' * 64,
        },
        'hasPairingRecord': true,
        'pairingToken': backupToken,
      });
      final imported = await commands.execute('importConfig', {
        'config': {
          'kind': 'kiosk-satellite-config',
          'version': 1,
          'settings': {
            'sendspin.client_id': 'restored_x25519_client_id_from_backup_00001',
            'sendspin.identity_state': backupSnap,
            'sendspin.require_pairing': true,
          },
        },
        'adoptIdentity': true,
        'importLocalStorage': false,
      });
      expect(imported.ok, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final lastStart =
          (calls.where((c) => c.method == 'start').last.arguments as Map)
              .cast<String, Object?>();
      expect(lastStart['restoreIdentity'], isTrue);
      expect(lastStart['identityState'], backupSnap);
      expect(lastStart['requirePairing'], isTrue);
      expect(sendspin.pairing.value.pairingToken, backupToken);
      expect(sendspin.pairing.value.hasPairingRecord, isTrue);
    },
  );
}

class _PlFakeApi extends MusicAssistantApi {
  _PlFakeApi(this.clientId) : super(baseUrl: 'ma.local', token: 't');

  final String clientId;

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async => MusicAssistantResult.success(
    switch (command) {
      'players/all' => [
        {
          'player_id': 'pl8f12ab34cd56',
          'name': 'Kitchen Tablet',
          'output_protocols': [
            {'output_protocol_id': clientId, 'protocol_domain': 'sendspin'},
          ],
        },
      ],
      _ => null,
    },
    const {'server_id': 'srv1', 'server_version': '2.11.0', 'name': 'Home'},
  );
}
