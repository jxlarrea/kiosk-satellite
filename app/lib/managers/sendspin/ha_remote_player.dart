import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random, min;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/logging.dart';
import '../voice/ha_socket.dart';
import 'music_assistant_api.dart' show repeatMode;
import 'remote_player.dart';
import 'sonos_player.dart' show SonosPlayer;

/// The Now Playing surfaces following a Home Assistant media_player
/// entity: any player Home Assistant can drive, treated alike.
///
/// One websocket to Home Assistant carries everything: `subscribe_entities`
/// for the one entity (the full state on subscribe, then diffs as the
/// player changes) and `call_service` for the transport, shuffle, seek and
/// volume. Track, artwork, position and the supported buttons all come
/// from the entity's attributes, so a Sonos, a Chromecast and a receiver
/// look the same here. The one thing read per integration is a Sonos
/// entity's input, which only its media_content_id names.
///
/// Position is the entity's last reported position plus the wall time
/// since Home Assistant stamped it, which the integrations refresh on
/// every transport event. The surfaces extrapolate from 'receivedAt' the
/// way they do for every source.
class HaRemotePlayer implements RemotePlayer {
  HaRemotePlayer({
    required this.baseUrl,
    required this.token,
    required this.entityId,
    required this.onSnapshot,
    required this.log,
    this.showInputs = false,
    this.showBluetooth = true,
  });

  /// Whether a Sonos entity's TV or line-in input shows as a card named
  /// for the input. Off, the entity reads as idle while one plays.
  final bool showInputs;

  /// Whether the entity's Bluetooth input shows (issue #1807). Off, the
  /// entity reads as idle while it plays, so a kiosk paired with the
  /// speaker it follows does not bring the player up with its own sounds.
  final bool showBluetooth;

  static const _name = 'sendspin';

  /// Home Assistant's media_player supported_features bits.
  static const featurePause = 1;
  static const featureSeek = 2;
  static const featureVolumeSet = 4;
  static const featureVolumeMute = 8;
  static const featurePrevious = 16;
  static const featureNext = 32;
  static const featureTurnOn = 128;
  static const featureTurnOff = 256;
  static const featureVolumeStep = 1024;
  static const featureSelectSource = 2048;
  static const featureStop = 4096;
  static const featurePlay = 16384;
  static const featureShuffle = 32768;
  static const featureRepeatSet = 262144;

  final String baseUrl;
  final String token;
  final String entityId;
  final void Function(Map<String, Object?>? snapshot) onSnapshot;
  final Logger log;

  @override
  String get playerId => entityId;

  @override
  bool queueEmpty = false;

  /// Home Assistant's media_player model has no queue of its own.
  @override
  bool get hasQueue => false;

  @override
  Future<RemoteQueue?> fetchQueue() async => null;

  @override
  Future<bool> playQueueItem(String id) async => false;

  /// Grouping stays with the integration behind the entity; the kiosk
  /// leaves it alone.
  @override
  bool get hasGrouping => false;

  @override
  Future<RemoteGroup?> fetchGroup() async => null;

  @override
  Future<bool> setGrouped(String id, bool grouped) async => false;

  @override
  bool get lyricsSynced => true;

  bool _stopped = false;
  WebSocket? _socket;
  Timer? _retry;
  int _attempts = 0;
  int _nextId = 1;
  final _pending = <int, Completer<Object?>>{};

  /// The entity's state and attributes as last merged: a diff carries only
  /// what changed, so the whole is kept here.
  String _state = '';
  Map<String, Object?> _attributes = const {};
  bool _sawPlayback = false;
  Map<String, Object?>? _snapshot;

  @override
  void start() {
    unawaited(_connect());
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _retry?.cancel();
    await _close();
  }

  @override
  void reveal() {
    _sawPlayback = true;
    _publish();
  }

  @override
  Future<void> refresh() async {
    // The subscription pushes every change; nothing to poll for.
    _publish();
  }

  @override
  Future<bool> control(String command) async {
    final service = switch (command) {
      'play' => 'media_play',
      'pause' => 'media_pause',
      'stop' => 'media_stop',
      'next' => 'media_next_track',
      'previous' => 'media_previous_track',
      _ => null,
    };
    if (service == null) return false;
    return _callService(service);
  }

  @override
  Future<bool> setShuffle(bool on) =>
      _callService('shuffle_set', {'shuffle': on});

  @override
  Future<bool> setRepeat(String mode) =>
      _callService('repeat_set', {'repeat': mode});

  /// No library of its own to favorite into.
  @override
  bool get hasFavorites => false;

  @override
  Future<bool> setFavorite(bool on) async => false;

  @override
  Future<bool> seek(int positionMs) =>
      _callService('media_seek', {'seek_position': positionMs / 1000});

  @override
  Future<bool> setVolume(int percent) => _callService('volume_set', {
    'volume_level': (percent.clamp(0, 100)) / 100,
  });

  @override
  Future<bool> setMute(bool muted) =>
      _callService('volume_mute', {'is_volume_muted': muted});

  Future<bool> _callService(
    String service, [
    Map<String, Object?> data = const {},
  ]) async {
    try {
      await _send({
        'type': 'call_service',
        'domain': 'media_player',
        'service': service,
        'service_data': data,
        'target': {'entity_id': entityId},
      });
      return true;
    } catch (e) {
      log.warn(_name, 'Home Assistant $service failed: $e');
      return false;
    }
  }

  Future<Object?> _send(Map<String, Object?> command) {
    final socket = _socket;
    if (socket == null) return Future.error(StateError('not connected'));
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    socket.add(jsonEncode({'id': id, ...command}));
    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('Home Assistant did not answer');
      },
    );
  }

  Future<void> _connect() async {
    if (_stopped) return;
    final wsBase = baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    try {
      final socket = await WebSocket.connect(
        '$wsBase/api/websocket',
        customClient: HttpClient(),
      ).timeout(const Duration(seconds: 15));
      if (_stopped) {
        await socket.close();
        return;
      }
      socket.pingInterval = const Duration(seconds: 20);
      _socket = socket;
      socket.listen(
        (raw) => handleFrame(raw is String ? raw : '$raw'),
        onError: (Object e) => log.warn(_name, 'Home Assistant socket: $e'),
        onDone: _onDone,
        cancelOnError: true,
      );
    } catch (e) {
      log.warn(_name, 'Home Assistant follower connect failed: $e');
      await _close();
      _scheduleRetry();
    }
  }

  /// One websocket frame from Home Assistant: the auth handshake, the
  /// subscription's state events and the answers to sent commands.
  @visibleForTesting
  void handleFrame(String raw) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'auth_required':
        _socket?.add(jsonEncode({'type': 'auth', 'access_token': token}));
      case 'auth_ok':
        _attempts = 0;
        log.info(_name, 'following Home Assistant player $entityId');
        unawaited(
          _send({
            'type': 'subscribe_entities',
            'entity_ids': [entityId],
          }).catchError((Object e) {
            log.warn(_name, 'Home Assistant subscribe failed: $e');
            return null;
          }),
        );
      case 'auth_invalid':
        log.warn(_name, 'Home Assistant follower rejected: bad token');
        unawaited(_close());
        _emit(null);
      case 'result':
        final id = msg['id'];
        final completer = id is int ? _pending.remove(id) : null;
        if (completer == null) return;
        if (msg['success'] == true) {
          completer.complete(msg['result']);
        } else {
          final error = msg['error'];
          completer.completeError(
            StateError(error is Map ? '${error['message']}' : '$error'),
          );
        }
      case 'event':
        handleEntityEvent(msg['event']);
    }
  }

  /// The compressed `subscribe_entities` payload: `a` carries the whole
  /// state once, `c` a diff with `+` for what changed and `-` for
  /// attributes that went away.
  @visibleForTesting
  void handleEntityEvent(Object? event) {
    if (event is! Map) return;
    final added = event['a'];
    if (added is Map && added[entityId] is Map) {
      final value = added[entityId] as Map;
      _state = '${value['s'] ?? ''}';
      _attributes = value['a'] is Map
          ? (value['a'] as Map).cast<String, Object?>()
          : const {};
    }
    final changed = event['c'];
    if (changed is Map && changed[entityId] is Map) {
      final diff = changed[entityId] as Map;
      final plus = diff['+'];
      final minus = diff['-'];
      var attrs = Map<String, Object?>.of(_attributes);
      if (minus is Map && minus['a'] is List) {
        for (final key in minus['a'] as List) {
          attrs.remove('$key');
        }
      }
      if (plus is Map) {
        if (plus.containsKey('s')) _state = '${plus['s'] ?? ''}';
        if (plus['a'] is Map) {
          attrs = {...attrs, ...(plus['a'] as Map).cast<String, Object?>()};
        }
      }
      _attributes = attrs;
    }
    _publish();
  }

  void _publish() {
    final snap = snapshotFrom(
      state: _state,
      attributes: _attributes,
      baseUrl: baseUrl,
      sawPlayback: _sawPlayback,
      showInputs: showInputs,
      showBluetooth: showBluetooth,
    );
    if (snap?['playing'] == true) _sawPlayback = true;
    queueEmpty = _state.isNotEmpty && snap == null;
    _emit(snap);
  }

  /// The Now Playing map for an entity state: null with nothing to show.
  /// Playing and paused always show; an idle player that still carries
  /// its last track shows only after playback was seen (or a reveal), so
  /// stale metadata at startup does not conjure a card. A native
  /// dashboard's Mini media player card reads its own entity with it too,
  /// as one that saw playback, since it shows an idle player's track.
  static Map<String, Object?>? snapshotFrom({
    required String state,
    required Map<String, Object?> attributes,
    required String baseUrl,
    bool sawPlayback = false,
    bool showInputs = false,
    bool showBluetooth = true,
  }) {
    final playing = state == 'playing' || state == 'buffering';
    final paused = state == 'paused';
    final features = switch (attributes['supported_features']) {
      final num n => n.toInt(),
      _ => 0,
    };
    bool has(int bit) => features & bit != 0;
    final contentId = '${attributes['media_content_id'] ?? ''}'.trim();
    final volume = switch (attributes['volume_level']) {
      final num n => n.toDouble(),
      _ => null,
    };
    // A Sonos entity's TV or line-in input, which Home Assistant passes
    // on as the speaker's own resource URI: nothing to show but the
    // input's name, and by default not even that.
    final input = SonosPlayer.inputOf(contentId);
    if (input != null) {
      if (!showInputs || (!playing && !paused)) return null;
      return {
        'title': input,
        'positionMs': 0,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'playing': playing,
        'stream': true,
        'supportedCommands': [
          if (has(featurePlay)) 'play',
          if (has(featurePause)) 'pause',
          if (has(featureStop)) 'stop',
          if (has(featureVolumeSet)) 'volume',
        ],
        if (volume != null) 'volume': (volume * 100).round(),
        if (attributes['is_volume_muted'] is bool)
          'muted': attributes['is_volume_muted'],
      };
    }
    // The Bluetooth input, when it is not to show: idle like an input.
    if (!showBluetooth && bluetoothOf(attributes)) return null;
    final mediaTitle = '${attributes['media_title'] ?? ''}'.trim();
    final appName = '${attributes['app_name'] ?? ''}'.trim();
    final title = mediaTitle.isNotEmpty
        ? mediaTitle
        : ((playing || paused) ? appName : '');
    if (title.isEmpty) return null;
    if (!playing && !paused) {
      if (state != 'idle' && state != 'on') return null;
      if (!sawPlayback) return null;
    }
    final commands = <String>[
      if (has(featurePlay)) 'play',
      if (has(featurePause)) 'pause',
      if (has(featureStop)) 'stop',
      if (has(featureNext)) 'next',
      if (has(featurePrevious)) 'previous',
      if (has(featureSeek)) 'seek',
      if (has(featureShuffle)) 'shuffle',
      if (has(featureRepeatSet)) 'repeat',
      if (has(featureVolumeSet)) 'volume',
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    final duration = switch (attributes['media_duration']) {
      final num n => n.toDouble(),
      _ => null,
    };
    var position = switch (attributes['media_position']) {
      final num n => n.toDouble(),
      _ => 0.0,
    };
    final updatedAt = attributes['media_position_updated_at'];
    if (playing && updatedAt is String) {
      final stamp = DateTime.tryParse(updatedAt);
      if (stamp != null) {
        final elapsed = (now - stamp.millisecondsSinceEpoch) / 1000;
        if (elapsed > 0) position += elapsed;
      }
    }
    // A live stream has no track position, and a duration beside one
    // (a song the station recognized, a program length) would put a full
    // bar under every song. Home Assistant's own word for a live stream
    // is the 'channel' content type and Music Assistant names the media
    // type in its item URIs ('library://radio/28'). An integration that
    // stopped tracking the position leaves the last report under a stale
    // stamp, so the extrapolation runs on past the end of the track it
    // claims to describe: the same tell, a few seconds late.
    final radio =
        attributes['media_content_type'] == 'channel' ||
        isRadioUri('${attributes['media_content_id'] ?? ''}');
    final live =
        radio ||
        (playing &&
            duration != null &&
            duration > 0 &&
            position > duration + 5);
    if (duration != null && duration > 0 && position > duration) {
      position = duration;
    }
    final artist = '${attributes['media_artist'] ?? ''}'.trim();
    final album = '${attributes['media_album_name'] ?? ''}'.trim();
    final picture = '${attributes['entity_picture'] ?? ''}'.trim();
    return {
      'title': title,
      if (artist.isNotEmpty) 'artist': artist,
      if (album.isNotEmpty) 'album': album,
      if (duration != null && duration > 0 && !live)
        'durationMs': (duration * 1000).round(),
      'positionMs': (position * 1000).round(),
      'receivedAt': now,
      'playing': playing,
      if (radio) 'mediaType': 'radio',
      'shuffle': attributes['shuffle'] == true,
      'repeat': repeatMode('${attributes['repeat'] ?? ''}'),
      'supportedCommands': commands,
      if (volume != null) 'volume': (volume * 100).round(),
      if (attributes['is_volume_muted'] is bool)
        'muted': attributes['is_volume_muted'],
      if (picture.isNotEmpty)
        'artworkUrl': picture.startsWith('http')
            ? picture
            : '$baseUrl${picture.startsWith('/') ? '' : '/'}$picture',
    };
  }

  /// Whether an entity plays its Bluetooth input: a Sonos by its resource
  /// URI (`x-sonos-vli:RINCON_1:3,bluetooth:...`), any other player by a
  /// selected source named Bluetooth.
  @visibleForTesting
  static bool bluetoothOf(Map<String, Object?> attributes) =>
      SonosPlayer.bluetooth('${attributes['media_content_id'] ?? ''}'.trim()) ||
      '${attributes['source'] ?? ''}'.trim().toLowerCase() == 'bluetooth';

  /// Whether a media_content_id is a Music Assistant radio item:
  /// `provider://radio/id`, whatever the provider.
  @visibleForTesting
  static bool isRadioUri(String uri) => _radioUri.hasMatch(uri);

  static final _radioUri = RegExp(r'^[a-z0-9_\-]+://radio/');

  void _onDone() {
    if (_stopped) return;
    log.info(_name, 'Home Assistant follower connection closed');
    unawaited(_close());
    _emit(null);
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_stopped || _retry != null) return;
    final delay = min(30, 3 * (1 << min(_attempts, 4))) + Random().nextInt(3);
    _attempts++;
    _retry = Timer(Duration(seconds: delay), () {
      _retry = null;
      unawaited(_connect());
    });
  }

  Future<void> _close() async {
    final socket = _socket;
    _socket = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('connection closed'));
    }
    _pending.clear();
    try {
      await socket?.close();
    } catch (_) {}
  }

  void _emit(Map<String, Object?>? snapshot) {
    _snapshot = snapshot;
    if (!_stopped) onSnapshot(snapshot);
  }

  /// The last published snapshot, for tests.
  @visibleForTesting
  Map<String, Object?>? get snapshot => _snapshot;

  /// Every media_player entity Home Assistant has, for the player picker:
  /// id, friendly name and availability. One websocket get_states; the
  /// list is the whole instance, so it is fetched when the picker opens
  /// rather than kept. Not the REST /api/states: it fails with HTTP 500
  /// for every caller when any one entity holds an attribute that does not
  /// serialize, where the websocket leaves that entity out (issue #1705).
  static Future<List<Map<String, Object?>>> listMediaPlayers({
    required String baseUrl,
    required String token,
    bool withMusicAssistant = false,
  }) async {
    final socket = HaSocket(baseUrl: () => baseUrl, token: () => token);
    try {
      final decoded = await socket
          .request({'type': 'get_states'})
          .timeout(const Duration(seconds: 15));
      if (decoded is! List) return const [];
      final players = <Map<String, Object?>>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = '${item['entity_id'] ?? ''}';
        if (!id.startsWith('media_player.')) continue;
        final attrs = item['attributes'] is Map
            ? (item['attributes'] as Map)
            : const {};
        // Music Assistant's own entities are its players seen through
        // Home Assistant: they only know what Music Assistant plays, and
        // the Music Assistant source lists the same players itself. A
        // speaker for sounds keeps them: any of them can play a file.
        if (!withMusicAssistant && attrs.containsKey('mass_player_type')) {
          continue;
        }
        players.add({
          'id': id,
          'name': '${attrs['friendly_name'] ?? id}',
          'available': '${item['state']}' != 'unavailable',
        });
      }
      players.sort(
        (a, b) => '${a['name']}'.toLowerCase().compareTo(
          '${b['name']}'.toLowerCase(),
        ),
      );
      return players;
    } finally {
      unawaited(socket.close());
    }
  }
}
