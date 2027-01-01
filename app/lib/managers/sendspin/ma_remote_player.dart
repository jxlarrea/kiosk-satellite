import 'dart:async';
import 'dart:io';
import 'dart:math' show Random, max, min;

import 'package:flutter/foundation.dart'
    show ValueNotifier, listEquals, visibleForTesting;

import '../../core/logging.dart';
import 'music_assistant_api.dart';
import 'remote_player.dart';
import 'sonos_player.dart' show SonosPlayer;

/// The Now Playing surface following a player that is not this device
/// (issue #265): a wall tablet showing and controlling the kitchen Sonos
/// instead of its own speaker.
///
/// Where the local player learns about its track from the Sendspin stream
/// itself, a remote player has no stream here — everything comes from
/// Music Assistant's API over one long-lived socket: the active queue and
/// player metadata on connect, then queue and player events. External
/// sources such as Spotify Connect can supply a track without a queue. Transport
/// commands go back over the same socket as players/cmd calls.
///
/// Output is [onSnapshot]: the same map shape SendspinManager publishes
/// for the local player ('title', 'artist', 'album', 'durationMs',
/// 'positionMs', 'receivedAt', 'artworkUrl', 'playing',
/// 'supportedCommands'), or null when there is nothing to show — so the
/// floating card, the full-screen view and the screensaver takeover all
/// work unchanged.
class MaRemotePlayer implements RemotePlayer {
  MaRemotePlayer({
    required String baseUrl,
    required String token,
    required this.playerId,
    required this.onSnapshot,
    required this.log,
    this.label = 'remote player',
    this.ownName = '',
    this.includeIdleQueue = false,
    this.showInputs = false,
    this.showBluetooth = true,
  }) : _api = MusicAssistantApi(baseUrl: baseUrl, token: token);

  /// What the log calls this connection: the follower of a remote player,
  /// or the watcher that keeps the local player's queue state (shuffle,
  /// the queue panel) in step with Music Assistant.
  final String label;

  /// Optional fallback display name when [playerId] is a Sendspin protocol id
  /// whose Music Assistant player id has not been resolved yet.
  final String ownName;

  /// Whether an idle queue with a loaded current item still emits a paused
  /// snapshot before any playback has been seen. Enabled for the local
  /// player's queue watcher so Overview and dashboard media cards keep the
  /// queued track after a restart without raising the floating card.
  final bool includeIdleQueue;

  /// Whether a TV or line-in input shows as a card named for the input.
  /// Off, the room reads as idle while one plays, so a soundbar under a
  /// television does not hold the screensaver off.
  final bool showInputs;

  /// Whether the player's Bluetooth input shows (issue #1807). Off, the
  /// room reads as idle while it plays, so a kiosk paired with the
  /// speaker it follows does not bring the player up with its own sounds.
  final bool showBluetooth;

  /// The active sources Music Assistant gives a TV (HDMI or optical),
  /// line-in or phono input, with the names to show: `tv` and `line_in`
  /// from the Sonos provider, `hdmi`, `optical`, `line_in` and `phono_in`
  /// from the WiiM one. Matched by id, not by the source list's
  /// capabilities, since some providers list music sources such as
  /// Bluetooth with the same no-pause flags as an input.
  static const _inputs = {
    'tv': 'TV',
    'hdmi': 'TV',
    'optical': 'TV',
    'line_in': 'Line-in',
    'phono_in': 'Phono',
  };

  /// The input a player's active source is, by the name to show, or null
  /// for music. The Sonos provider names the speaker whose line-in plays
  /// after an `@`, as in `line_in@RINCON_1`.
  @visibleForTesting
  static String? inputOf(Object? activeSource) =>
      _inputs['${activeSource ?? ''}'.split('@').first];

  /// Whether a player plays its Bluetooth input. The WiiM provider's
  /// source is `bluetooth`. The Sonos provider has no source of its own
  /// for it and passes on what the speaker calls it, so the source's id
  /// and name are both read, and the speaker's own resource URI for it
  /// (`x-sonos-vli:RINCON_1:3,bluetooth:...`) on the media.
  @visibleForTesting
  static bool bluetoothOf(Map player, [Iterable<Map?> holders = const []]) {
    final source = '${player['active_source'] ?? ''}';
    if (source.toLowerCase().contains('bluetooth')) return true;
    final media = player['current_media'];
    if (media is Map && SonosPlayer.bluetooth('${media['uri'] ?? ''}')) {
      return true;
    }
    if (source.isEmpty) return false;
    for (final holder in [player, ...holders]) {
      if (holder?['source_list'] case final List sources) {
        for (final item in sources) {
          if (item is Map &&
              item['id'] == source &&
              '${item['name'] ?? ''}'.toLowerCase().contains('bluetooth')) {
            return true;
          }
        }
      }
    }
    return false;
  }

  static const _name = 'sendspin';

  /// Every transport the card can render. Not read from the player's own
  /// supported_features: transport acts on the queue, which Music
  /// Assistant drives for any player (a pause it cannot pass through
  /// becomes a stop server-side). Shuffle is the queue's, volume the
  /// player's; both are Music Assistant commands for any player.
  static const commands = [
    'play',
    'pause',
    'stop',
    'next',
    'previous',
    'seek',
    'shuffle',
    'repeat',
    'volume',
  ];

  /// The transport commands, the ones [control] can send.
  static const _transport = ['play', 'pause', 'stop', 'next', 'previous'];

  final MusicAssistantApi _api;
  final Logger log;
  @override
  final String playerId;
  final void Function(Map<String, Object?>? snapshot) onSnapshot;

  /// External sources can play without a Music Assistant queue.
  @override
  bool get hasQueue => !_usingPlayerMedia;

  @override
  Future<RemoteQueue?> fetchQueue() async => null;

  @override
  Future<bool> playQueueItem(String id) async => false;

  /// Music Assistant groups (syncs) players of one kind on command.
  @override
  bool get hasGrouping => true;

  /// The leader of the last group read, so a member is grouped under the
  /// player this one is actually synced to.
  String _leaderId = '';

  @override
  Future<RemoteGroup?> fetchGroup() async {
    final api = MusicAssistantApi(
      baseUrl: _api.baseUrl,
      token: _api.token,
      session: session,
    );
    final group = await api.fetchGroup(effectivePlayerId, ownName: ownName);
    if (group != null) {
      _leaderId = group.leaderId;
    } else {
      log.warn(_name, '$label group read failed: ${api.groupProblem}');
    }
    return group;
  }

  @override
  Future<bool> setGrouped(String id, bool grouped) async {
    final api = MusicAssistantApi(
      baseUrl: _api.baseUrl,
      token: _api.token,
      session: session,
    );
    final error = await api.setGrouped(
      leaderId: _leaderId.isNotEmpty ? _leaderId : effectivePlayerId,
      memberId: id,
      grouped: grouped,
    );
    if (error != null) {
      log.warn(_name, '$label ${grouped ? 'group' : 'ungroup'} $id: $error');
    }
    return error == null;
  }

  /// The queue's live elapsed time, read every few seconds while playing,
  /// keeps the position within a moment of the audio.
  @override
  bool get lyricsSynced => !_usingPlayerMedia || _playerPosition != null;

  bool _stopped = false;
  HttpClient? _client;
  WebSocket? _socket;
  MaSession? _session;
  bool _authenticated = false;
  Timer? _retry;
  int _attempts = 0;

  /// The authenticated WebSocket session when open, for sharing one-shot API
  /// calls without opening extra connections.
  MaSession? get session => _authenticated ? _session : null;

  /// The Music Assistant player id resolved for [playerId] when [playerId] is
  /// a Sendspin protocol id rather than a top-level player id.
  String _resolvedId = '';
  bool _resolvedAttempted = false;

  String get effectivePlayerId =>
      _resolvedId.isNotEmpty ? _resolvedId : playerId;

  String get ownerPlayerId => _ownerId;

  String get _queuePlayerId => _ownerId.isNotEmpty ? _ownerId : effectivePlayerId;

  bool _isStale(MaSession session) => _stopped || !identical(_session, session);

  /// The queue currently followed — a synced player's active queue is
  /// another player's, so it is whatever the last lookup answered, not
  /// [playerId].
  String _queueId = '';
  Object? _queue;
  Map? _player;
  bool _usingPlayerMedia = false;

  /// The player a protocol player plays for: the one that names it among
  /// its output protocols, a universal player wrapping a Sendspin client
  /// for one. Music Assistant lists the sources and what each can do only
  /// on that one, so the protocol player's own list is empty.
  String _ownerId = '';
  Map? _owner;

  /// The player a live source plays on while it is not this one or its
  /// owner: the group or the sync leader this player plays with. Music
  /// Assistant lists the source, and what it can do, on that player alone
  /// (issue #1393).
  String _sourceHolderId = '';
  Map? _sourceHolder;

  /// The server's provider names by instance id, read once a connection
  /// is up, for the audio quality to name its source.
  Map<String, String> _providerNames = const {};
  Timer? _refreshDebounce;

  /// Whether this session has seen the queue actually play. An idle queue
  /// still carries its last track, which must not conjure a card out of
  /// stale metadata at startup — but after playback (or an explicit
  /// [reveal]) the same idle state IS the paused card, because players
  /// without a native pause stop instead.
  bool _sawPlayback = false;

  /// Whether the server's last word on the queue was that it holds no
  /// track: a cleared queue, as opposed to a connection that dropped. The
  /// local player's watcher reads it to tell a stop from a pause, which
  /// the Sendspin stream alone cannot.
  @override
  bool queueEmpty = false;

  Map<String, Object?>? _snapshot;

  /// The player's volume as Music Assistant last reported it, 0 to 100,
  /// and whether it is muted: read with the queue on a refresh and
  /// pushed by player_updated.
  int? _volume;
  bool? _muted;

  /// The player whose group this one plays in (issue #867): the one it
  /// is synced to, itself while it leads others, empty while it plays
  /// alone. Its group volume and mute are Music Assistant's own: the
  /// loudest member's level, and muted only when every member is.
  String _groupLeader = '';
  int? _groupVolume;
  bool? _groupMuted;

  /// How many other speakers play with this one, or null while it plays
  /// alone or is a saved group itself, whose name says what it plays on.
  int? _groupOthers;

  /// The group volume, 0 to 100, while the player plays in a group; null
  /// while it plays alone or the server has not said.
  int? get groupVolume => _groupVolume;

  /// Whether the group the player plays in is muted, null as above.
  bool? get groupMuted => _groupMuted;

  @override
  void start() {
    unawaited(_connect());
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _retry?.cancel();
    _refreshDebounce?.cancel();
    await _close();
  }

  /// The "Show the Sendspin player" reveal with nothing on screen: surface
  /// the queue's last track as a paused card even before any playback has
  /// been seen, mirroring the local player's queue recovery (issue #178).
  @override
  void reveal() {
    _sawPlayback = true;
    unawaited(refresh());
  }

  /// Read the active queue and player metadata, including external sources.
  @override
  Future<void> refresh() async {
    final session = _session;
    if (session == null) return;
    Object? player;
    try {
      player = await session.send('players/get', {
        'player_id': effectivePlayerId,
      });
    } catch (e) {
      if (_isStale(session)) return;
      if (_resolvedId.isNotEmpty || _resolvedAttempted) {
        log.warn(_name, '$label player lookup failed: $e');
      }
    }
    if (_isStale(session)) return;
    if (player is! Map && _resolvedId.isEmpty && !_resolvedAttempted) {
      _resolvedAttempted = true;
      try {
        final players = await session.send('players/all', const {});
        if (players is List) {
          final found = MusicAssistantApi.ownPlayerId(
            {
              for (final p in players)
                if (p is Map) '${p['player_id'] ?? ''}': p,
            },
            playerId,
            ownName: ownName,
          );
          if (found.isNotEmpty && found != playerId) {
            _resolvedId = found;
            log.info(_name, '$label: resolved $playerId to $found');
            player = await session.send('players/get', {'player_id': found});
          }
        }
      } catch (e) {
        if (_isStale(session)) return;
        log.warn(_name, '$label player id resolution failed: $e');
      }
    }
    if (_isStale(session)) return;
    if (player is Map) {
      _player = player;
      _readVolume(player);
      _readMembers(player);
      await _readGroup(session, player);
      if (_isStale(session)) return;
      await _readOwner(session, player);
      if (_isStale(session)) return;
      await _readSourceHolder(session, player);
      if (_isStale(session)) return;
    }
    Object? queue;
    try {
      queue = await session.send('player_queues/get_active_queue', {
        'player_id': effectivePlayerId,
      });
      if (queue == null && _ownerId.isNotEmpty && !_isStale(session)) {
        queue = await session.send('player_queues/get_active_queue', {
          'player_id': _ownerId,
        });
      }
    } catch (e) {
      if (_isStale(session)) return;
      log.warn(_name, '$label queue lookup failed: $e');
    }
    if (_isStale(session)) return;
    publishQueue(queue);
  }

  /// Lightweight queue-only read for periodic playback timing checks. Player
  /// state changes already stream over player_updated events.
  Future<void> pollQueue() async {
    final session = _session;
    if (session == null) return;
    if (_player == null || _usingPlayerMedia) return refresh();
    Object? queue;
    try {
      queue = await session.send('player_queues/get_active_queue', {
        'player_id': effectivePlayerId,
      });
      if (queue == null && _ownerId.isNotEmpty && !_isStale(session)) {
        queue = await session.send('player_queues/get_active_queue', {
          'player_id': _ownerId,
        });
      }
    } catch (e) {
      if (_isStale(session)) return;
      log.warn(_name, '$label queue poll failed: $e');
      return;
    }
    if (_isStale(session)) return;
    publishQueue(queue);
  }

  /// Follow the player [player] plays for while it is a protocol player
  /// (see [_ownerId]), found once among all players and read again on
  /// every refresh after that.
  Future<void> _readOwner(MaSession session, Map player) async {
    if (player['type'] != 'protocol') {
      _ownerId = '';
      _owner = null;
      return;
    }
    try {
      if (_ownerId.isEmpty) {
        final players = await session.send('players/all', const {});
        _ownerId = players is List ? ownerOf(players, playerId) : '';
      }
      if (_ownerId.isEmpty || _isStale(session)) return;
      final owner = await session.send('players/get', {'player_id': _ownerId});
      _owner = owner is Map ? owner : null;
    } catch (e) {
      if (_isStale(session)) return;
      log.warn(_name, '$label owner lookup failed: $e');
    }
  }

  @visibleForTesting
  set ownerId(String id) => _ownerId = id;

  /// The id of the player holding the live source [player] plays, or
  /// empty when it holds the source itself, its owner does or it plays
  /// none. Music Assistant names it as the media's source.
  String _sourceHolderOf(Map player) {
    final media = player['current_media'];
    if (media is! Map || media['media_type'] != 'audio_source') return '';
    final id = '${media['source_id'] ?? ''}';
    return id == effectivePlayerId || id == playerId || id == _ownerId
        ? ''
        : id;
  }

  /// Follow the player that holds the live source [player] plays (see
  /// [_sourceHolderId]), read again on every refresh.
  Future<void> _readSourceHolder(MaSession session, Map player) async {
    final id = _sourceHolderOf(player);
    if (id != _sourceHolderId) {
      _sourceHolderId = id;
      _sourceHolder = null;
    }
    if (id.isEmpty) return;
    try {
      final holder = await session.send('players/get', {'player_id': id});
      _sourceHolder = holder is Map ? holder : null;
    } catch (e) {
      if (_isStale(session)) return;
      log.warn(_name, '$label source holder lookup failed: $e');
    }
  }

  /// The id of the player in [players] that plays through [protocolId] as
  /// one of its output protocols, or empty when none does.
  @visibleForTesting
  static String ownerOf(List players, String protocolId) {
    for (final p in players) {
      if (p is! Map || p['player_id'] == protocolId) continue;
      final protocols = p['output_protocols'];
      if (protocols is! List) continue;
      for (final o in protocols) {
        if (o is Map && o['output_protocol_id'] == protocolId) {
          return '${p['player_id'] ?? ''}';
        }
      }
    }
    return '';
  }

  void _readVolume(Object? player) {
    if (player is! Map) return;
    // A group player, such as a sync group, reports no level of its own,
    // only its group's (issue #1465). Music Assistant sends its volume
    // and mute commands on to the group commands.
    final group = player['type'] == 'group';
    final level =
        player['volume_level'] ?? (group ? player['group_volume'] : null);
    if (level is num) _volume = level.round().clamp(0, 100);
    final muted =
        player['volume_muted'] ?? (group ? player['group_volume_muted'] : null);
    if (muted is bool) _muted = muted;
  }

  /// The players Music Assistant last listed in this player's group.
  final members = ValueNotifier<List<String>>(const []);

  void _readMembers(Object? player) {
    final next = <String>[
      if (player is Map)
        for (final key in const ['group_members', 'static_group_members'])
          if (player[key] case final List listed)
            for (final m in listed) '$m',
    ];
    if (!listEquals(next, members.value)) members.value = next;
  }

  /// The leader of the group [player] plays in, or empty while it plays
  /// alone. A player that leads lists itself among its group members.
  String _leaderOf(Map player) {
    final synced = '${player['synced_to'] ?? ''}';
    if (synced.isNotEmpty) return synced;
    final members = player['group_members'];
    final self = effectivePlayerId;
    return members is List &&
            members.any((m) => '$m' != self && '$m' != playerId)
        ? self
        : '';
  }

  /// Follow the group volume of the group [player] plays in. A member
  /// reports only its own level, so the leader is asked for the group's.
  Future<void> _readGroup(MaSession session, Map player) async {
    _groupLeader = _leaderOf(player);
    Object? leader = player;
    if (_groupLeader.isEmpty) {
      leader = null;
    } else if (_groupLeader != effectivePlayerId && _groupLeader != playerId) {
      try {
        leader = await session.send('players/get', {'player_id': _groupLeader});
      } catch (e) {
        if (_isStale(session)) return;
        log.warn(_name, '$label group leader lookup failed: $e');
        leader = null;
      }
    }
    _readGroupVolume(leader);
  }

  void _readGroupVolume(Object? leader) {
    final level = leader is Map ? leader['group_volume'] : null;
    final muted = leader is Map ? leader['group_volume_muted'] : null;
    _groupVolume = level is num ? level.round().clamp(0, 100) : null;
    _groupMuted = muted is bool ? muted : null;
    _groupOthers = _othersIn(leader);
    // Music Assistant leaves the leader out of the group volume unless it
    // is a plain player, so a bare Sendspin player under a universal one
    // (type 'protocol') reports only the others: the loudest member and
    // muted only with everyone muted, the leader included, is the group's.
    if (leader is Map &&
        leader['type'] == 'protocol' &&
        leader['volume_control'] != 'none') {
      final own = leader['volume_level'];
      if (own is num && _groupVolume != null) {
        _groupVolume = max(_groupVolume!, own.round().clamp(0, 100));
      }
      if (_groupMuted == true && leader['volume_muted'] == false) {
        _groupMuted = false;
      }
    }
  }

  int? _othersIn(Object? leader) {
    if (leader is! Map || leader['type'] == 'group') return null;
    final members = leader['group_members'];
    final others = {
      _groupLeader,
      if (members is List)
        for (final m in members) '$m',
    }..removeAll({'', effectivePlayerId, playerId, _ownerId});
    return others.isEmpty ? null : others.length;
  }

  /// Set the volume of the group the player plays in (issue #867). Music
  /// Assistant moves every member from its own level, keeping the rooms'
  /// balance, the way its own group slider does, and takes a member's id
  /// for its leader's.
  Future<bool> setGroupVolume(int percent) async {
    final session = _session;
    if (session == null) return false;
    final level = percent.clamp(0, 100);
    try {
      await session.send('players/cmd/group_volume', {
        'player_id': effectivePlayerId,
        'volume_level': level,
      });
    } catch (e) {
      log.warn(_name, '$label group volume failed: $e');
      return false;
    }
    // The loudest member lands on the level asked for, so the group
    // volume is known before the members report back.
    if (_groupVolume != null) {
      _groupVolume = level;
      _reemit();
    }
    return true;
  }

  /// Mute or unmute every member of the group the player plays in.
  Future<bool> setGroupMute(bool muted) async {
    final session = _session;
    if (session == null) return false;
    try {
      await session.send('players/cmd/group_volume_mute', {
        'player_id': effectivePlayerId,
        'muted': muted,
      });
    } catch (e) {
      log.warn(_name, '$label group mute failed: $e');
      return false;
    }
    if (_groupMuted != null) {
      _groupMuted = muted;
      _reemit();
    }
    return true;
  }

  /// Publish the last snapshot again when the volume it carries changed.
  void _reemit() {
    final snap = _snapshot;
    if (snap == null) return;
    if (snap['volume'] != _volume ||
        snap['muted'] != _muted ||
        snap['groupVolume'] != _groupVolume ||
        snap['groupMuted'] != _groupMuted ||
        snap['groupOthers'] != _groupOthers) {
      _emit({...snap, 'volume': ?_volume, 'muted': ?_muted});
    }
  }

  /// Mute the followed player: a player command in Music Assistant,
  /// echoed back by player_updated. A speaker other speakers were joined
  /// to stays a plain player there, and this command reaches it alone:
  /// the rest of its group keeps playing. [setGroupMute] mutes them all.
  @override
  Future<bool> setMute(bool muted) async {
    final session = _session;
    if (session == null) return false;
    try {
      await session.send('players/cmd/volume_mute', {
        'player_id': effectivePlayerId,
        'muted': muted,
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote mute failed: $e');
      return false;
    }
  }

  /// Send a transport command for the followed player. False when the
  /// connection is down or the server refuses it.
  @override
  Future<bool> control(String command) async {
    final session = _session;
    if (session == null || !_transport.contains(command)) return false;
    try {
      await session.send('players/cmd/$command', {
        'player_id': _queuePlayerId,
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote $command failed: $e');
      return false;
    }
  }

  /// Shuffle the followed player's queue on or off: a queue setting in
  /// Music Assistant, not a player command, echoed back by queue_updated.
  @override
  Future<bool> setShuffle(bool on) async {
    final session = _session;
    if (session == null || !hasQueue || _queueId.isEmpty) return false;
    try {
      await session.send('player_queues/shuffle', {
        'queue_id': _queueId,
        'shuffle_enabled': on,
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote shuffle failed: $e');
      return false;
    }
  }

  /// Repeat the followed player's queue: off, one or all, a queue setting
  /// like shuffle, echoed back by queue_updated.
  @override
  Future<bool> setRepeat(String mode) async {
    final session = _session;
    if (session == null || !hasQueue || _queueId.isEmpty) return false;
    try {
      await session.send('player_queues/repeat', {
        'queue_id': _queueId,
        'repeat_mode': mode,
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote repeat failed: $e');
      return false;
    }
  }

  /// Music Assistant keeps a library the playing track can be marked a
  /// favorite in, for the local player and its own players alike.
  @override
  bool get hasFavorites => !_usingPlayerMedia;

  /// The manager marks the track through Music Assistant's own library;
  /// nothing to do here.
  @override
  Future<bool> setFavorite(bool on) async => false;

  /// Seek the followed player's queue: Music Assistant takes the position
  /// in whole seconds and answers with a queue_time_updated for the bar.
  @override
  Future<bool> seek(int positionMs) async {
    final session = _session;
    if (session == null) return false;
    try {
      await session.send('players/cmd/seek', {
        'player_id': _queuePlayerId,
        'position': (positionMs / 1000).round(),
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote seek failed: $e');
      return false;
    }
  }

  /// Set the followed player's volume: a player command in Music
  /// Assistant, echoed back by player_updated.
  @override
  Future<bool> setVolume(int percent) async {
    final session = _session;
    if (session == null) return false;
    try {
      await session.send('players/cmd/volume_set', {
        'player_id': effectivePlayerId,
        'volume_level': percent.clamp(0, 100),
      });
      return true;
    } catch (e) {
      log.warn(_name, 'remote volume failed: $e');
      return false;
    }
  }

  Future<void> _connect() async {
    if (_stopped) return;
    try {
      final client = MusicAssistantApi.newHttpClient();
      _client = client;
      final socket = await WebSocket.connect(
        _api.socketUri.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 15));
      if (_stopped) {
        await socket.close();
        client.close(force: true);
        return;
      }
      // Idle is this connection's normal state (nothing flows while no
      // music plays), so only the protocol's own ping can tell a quiet
      // socket from a dead one.
      socket.pingInterval = const Duration(seconds: 20);
      _socket = socket;
      final session = MaSession(socket, onEvent: handleEvent, onDone: _onDone);
      _session = session;
      await session.send('auth', {'token': _api.token});
      _authenticated = true;
      _attempts = 0;
      log.info(_name, '$label: following $playerId');
      await _readProviderNames(session);
      await refresh();
    } catch (e) {
      if (_stopped) return;
      log.warn(_name, '$label connect failed: $e');
      await _close();
      _scheduleRetry();
    }
  }

  Future<void> _readProviderNames(MaSession session) async {
    try {
      final providers = await session.send('providers', const {});
      if (providers is! List) return;
      _providerNames = {
        for (final p in providers.whereType<Map>())
          if ('${p['instance_id'] ?? ''}'.isNotEmpty &&
              '${p['name'] ?? ''}'.isNotEmpty)
            '${p['instance_id']}': '${p['name']}',
      };
    } catch (e) {
      if (_isStale(session)) return;
      log.warn(_name, '$label provider lookup failed: $e');
    }
  }

  void _onDone() {
    if (_stopped) return;
    log.info(_name, '$label connection closed');
    unawaited(_close());
    // Nothing live to show while disconnected; an empty card would lie.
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
    final client = _client;
    _socket = null;
    _session = null;
    _authenticated = false;
    _client = null;
    _player = null;
    _resolvedId = '';
    _resolvedAttempted = false;
    _owner = null;
    _ownerId = '';
    _sourceHolder = null;
    _sourceHolderId = '';
    _queue = null;
    _queueId = '';
    _groupLeader = '';
    _groupVolume = null;
    _groupMuted = null;
    _groupOthers = null;
    try {
      await socket?.close();
    } catch (_) {}
    client?.close(force: true);
  }

  @visibleForTesting
  void handleEvent(String event, String objectId, Object? data) {
    // The holder of a live source can also be the group leader, so its
    // update is kept here, ahead of the cases below.
    final holderUpdate =
        event == 'player_updated' &&
        objectId == _sourceHolderId &&
        _sourceHolderId.isNotEmpty &&
        data is Map;
    if (holderUpdate) _sourceHolder = data;
    switch (event) {
      case 'queue_updated' when objectId == _queueId && _queueId.isNotEmpty:
        // The event's payload is the full queue dict; no round trip.
        publishQueue(data);
      case 'queue_time_updated'
          when objectId == _queueId &&
              _queueId.isNotEmpty &&
              !_usingPlayerMedia:
        final snap = _snapshot;
        final elapsed = data as num?;
        if (snap != null && elapsed != null) {
          _emit({
            ...snap,
            'positionMs': (elapsed * 1000).round(),
            'receivedAt': DateTime.now().millisecondsSinceEpoch,
            // A time the server just measured, as opposed to a queue
            // dict's stamp-extrapolated one: the only kind the local
            // player's position re-base trusts.
            'timeFresh': true,
          });
        }
      case 'player_updated'
          when objectId == effectivePlayerId || objectId == playerId:
        // External sources report track changes here without queue events.
        // Publish their metadata now and refresh the queue for handoffs.
        if (data is Map) _player = data;
        _readVolume(data);
        _readMembers(data);
        // A leader carries its group's volume itself and a player left
        // alone has none; a member waits for the refresh below to ask its
        // leader.
        if (data is Map) {
          final leader = _leaderOf(data);
          if (leader.isEmpty ||
              leader == effectivePlayerId ||
              leader == playerId) {
            _groupLeader = leader;
            _readGroupVolume(leader.isEmpty ? null : data);
          }
        }
        if (_usingPlayerMedia ||
            _hasExternalSource ||
            _queue == null ||
            _radioQueueItem != null) {
          _publishSnapshot(preservePosition: true);
        } else {
          _reemit();
        }
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(
          const Duration(milliseconds: 400),
          () => unawaited(refresh()),
        );
      case 'player_updated'
          when objectId == _groupLeader && _groupLeader.isNotEmpty:
        // The leader's own update carries the group volume, moved from
        // another room or Music Assistant's own group slider.
        _readGroupVolume(data);
        _reemit();
      case 'player_updated' when objectId == _ownerId && _ownerId.isNotEmpty:
        // The owner's update carries the source list, what each source
        // can do included.
        if (data is Map) _owner = data;
        if (_usingPlayerMedia || _hasExternalSource) {
          _publishSnapshot(preservePosition: true);
        }
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(
          const Duration(milliseconds: 400),
          () => unawaited(refresh()),
        );
      case 'player_removed'
          when objectId == effectivePlayerId || objectId == playerId:
        _player = null;
        _queue = null;
        _queueId = '';
        _emit(null);
    }
    if (holderUpdate && (_usingPlayerMedia || _hasExternalSource)) {
      _publishSnapshot(preservePosition: true);
    }
  }

  /// Republish from a queue dict — the get_active_queue answer or a
  /// queue_updated event's payload, which are the same shape.
  @visibleForTesting
  void publishQueue(Object? queue) {
    _queue = queue;
    _queueId = queue is Map ? '${queue['queue_id'] ?? ''}' : '';
    _publishSnapshot();
  }

  void _publishSnapshot({bool preservePosition = false}) {
    final queue = _queue;
    final snap = queueTrackSnapshot(
      _hasExternalSource ||
              (queue is Map && queue['active'] == false && _playerMediaActive)
          ? null
          : queue,
      webBase: musicAssistantWebUrl(_api.baseUrl),
      currentMedia: _radioPlayerMedia,
      providerNames: _providerNames,
    );
    _usingPlayerMedia = snap == null;
    queueEmpty = queue is Map && snap == null;
    if (snap == null) {
      _publishPlayerMedia();
      return;
    }
    final playing = snap['state'] == 'playing';
    if (playing) _sawPlayback = true;
    final show =
        includeIdleQueue || playing || snap['state'] == 'paused' || _sawPlayback;
    if (!show) {
      _emit(null);
      return;
    }
    final previous = _snapshot;
    final keepPosition =
        preservePosition &&
        previous != null &&
        previous['queueItemId'] == snap['queueItemId'] &&
        previous['mediaUri'] == snap['mediaUri'] &&
        previous['playing'] == playing;
    final now = DateTime.now().millisecondsSinceEpoch;
    var positionMs = (snap['positionMs'] as num?)?.toInt() ?? 0;
    final measuredAt = (snap['positionAtMs'] as num?)?.toInt();
    final speed = (snap['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
    final durationMs = (snap['durationMs'] as num?)?.toInt() ?? 0;
    var timeFresh = true;
    if (playing && measuredAt != null) {
      final gapMs = now - measuredAt;
      // Music Assistant stores queue.elapsed_time as an anchor paired with
      // elapsed_time_last_updated and derives the live position from both.
      // When the server has not refreshed that anchor since playback started,
      // dropping the stamp resets the progress bar on every queue poll
      // (issue #2155). Only stamps from an unsynced clock are ignored and
      // only recently measured stamps count as fresh for local rebasing.
      if (gapMs >= -5000) {
        final deltaMs = gapMs > 0 && speed > 0 ? (gapMs * speed).round() : 0;
        final candidate = positionMs + deltaMs;
        final plausible = durationMs > 0
            ? candidate <= durationMs + 15000
            : gapMs <= 86400000;
        if (plausible) {
          positionMs = durationMs > 0 ? min(candidate, durationMs) : candidate;
          timeFresh = gapMs < 5000;
        } else {
          timeFresh = false;
        }
      } else {
        timeFresh = false;
      }
    }
    _emit({
      for (final e in snap.entries)
        if (e.key != 'state' &&
            e.key != 'positionAtMs' &&
            e.key != 'playbackSpeed')
          e.key: e.value,
      'positionMs': positionMs,
      'receivedAt': now,
      'playing': playing,
      'supportedCommands': commands,
      'volume': ?_volume,
      'muted': ?_muted,
      'timeFresh': timeFresh,
      if (keepPosition) ...{
        'positionMs': previous['positionMs'],
        'receivedAt': previous['receivedAt'],
        'timeFresh': false,
      },
    });
  }

  Map? get _radioQueueItem {
    final queue = _queue;
    if (queue is! Map) return null;
    final item = queue['current_item'];
    if (item is! Map) return null;
    final media = item['media_item'];
    return media is Map && media['media_type'] == 'radio' ? item : null;
  }

  /// Player metadata is a fallback for radio queues without stream metadata.
  /// Match the item before using it so a station change cannot reuse an old
  /// song. Ordinary tracks and their queue timing keep their existing path.
  Map? get _radioPlayerMedia {
    final item = _radioQueueItem;
    final current = _player?['current_media'];
    if (item == null || current is! Map) return null;
    final media = item['media_item'] as Map;
    final source = '${current['source_id'] ?? ''}';
    if (source.isNotEmpty && source != _queueId) return null;
    final itemId = '${item['queue_item_id'] ?? ''}';
    final currentId = '${current['queue_item_id'] ?? ''}';
    if (currentId.isNotEmpty) {
      return itemId.isNotEmpty && currentId == itemId ? current : null;
    }
    final uri = '${item['uri'] ?? media['uri'] ?? ''}';
    return uri.isNotEmpty && current['uri'] == uri ? current : null;
  }

  bool get _hasExternalSource {
    final source = '${_player?['active_source'] ?? ''}';
    // Group members and protocol players can report their own player id
    // while get_active_queue resolves the leader's or parent's queue.
    return source.isNotEmpty &&
        source != _queueId &&
        source != effectivePlayerId &&
        source != playerId &&
        (_ownerId.isEmpty || source != _ownerId) &&
        source != _player?['synced_to'] &&
        source != _player?['active_group'];
  }

  /// Whether [_player] actively plays or holds paused media outside the queue,
  /// so an inactive queue must yield to [_publishPlayerMedia].
  bool get _playerMediaActive {
    final player = _player;
    if (player == null || player['available'] == false) return false;
    final state = player['playback_state'] ?? player['state'];
    if (state != 'playing' && state != 'paused') return false;
    if (inputOf(player['active_source']) != null) return showInputs;
    if (!showBluetooth && bluetoothOf(player, [_owner, _sourceHolder])) {
      return false;
    }
    final media = player['current_media'];
    return media is Map && '${media['title'] ?? ''}'.trim().isNotEmpty;
  }

  /// The position and the time it was measured at, both from one place.
  /// The media's own pair comes first: MA puts the song's position there,
  /// while a synced group member's player-level time is the leader's
  /// stream clock, which runs from when the stream started.
  (num, Object?)? get _playerPosition {
    final player = _player;
    final media = player?['current_media'];
    for (final holder in [media, player]) {
      if (holder is Map && holder['elapsed_time'] is num) {
        return (
          holder['elapsed_time'] as num,
          holder['elapsed_time_last_updated'],
        );
      }
    }
    return null;
  }

  void _publishPlayerMedia() {
    final player = _player;
    final media = player?['current_media'];
    final state = player?['playback_state'] ?? player?['state'];
    final title = media is Map ? '${media['title'] ?? ''}'.trim() : '';
    final active = state == 'playing' || state == 'paused';
    // A TV or line-in input: nothing to show but the input's name, and
    // by default not even that.
    final input = player == null ? null : inputOf(player['active_source']);
    if (input != null &&
        showInputs &&
        active &&
        player!['available'] != false) {
      queueEmpty = false;
      _emit({
        'title': input,
        'positionMs': 0,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'playing': state == 'playing',
        'stream': true,
        'supportedCommands': ['stop', if (_volume != null) 'volume'],
        'volume': ?_volume,
        'muted': ?_muted,
      });
      return;
    }
    final bluetooth =
        player != null &&
        !showBluetooth &&
        bluetoothOf(player, [_owner, _sourceHolder]);
    final shown =
        player != null &&
        input == null &&
        !bluetooth &&
        player['available'] != false &&
        media is Map &&
        title.isNotEmpty;
    if (!shown || !active) {
      // A live source keeps the player while it is paused and between
      // two streams, where the player reads idle with the source's media
      // still on it. Nothing was cleared, so the local player's track
      // stays (issue #1393).
      final held = shown && media['media_type'] == 'audio_source';
      queueEmpty = player != null && !held;
      _emit(null);
      return;
    }
    queueEmpty = false;
    final playing = state == 'playing';
    final now = DateTime.now().millisecondsSinceEpoch;
    final (elapsed, measuredAt) = _playerPosition ?? (null, null);
    var position = ((elapsed ?? 0) * 1000).round();
    if (playing && elapsed != null && measuredAt is num) {
      position += max(0, now - (measuredAt * 1000).round());
    }
    // A radio stream's elapsed time is the station's, not the song's
    // (see queueTrackSnapshot): no duration, so no bar.
    final radio = media['media_type'] == 'radio';
    final duration = radio ? null : media['duration'];
    final durationMs = duration is num ? (duration * 1000).round() : 0;
    position = max(0, durationMs > 0 ? min(position, durationMs) : position);
    // A protocol player lists no sources of its own: its owner's list
    // says what the source can do. A source playing on a group or a sync
    // leader is listed there instead.
    Map? source;
    for (final holder in [player, _owner, _sourceHolder]) {
      if (holder?['source_list'] case final List sources) {
        for (final item in sources) {
          if (item is Map && item['id'] == player['active_source']) {
            source = item;
          }
        }
      }
      if (source != null) break;
    }
    _emit({
      'title': title,
      'artist': '${media['artist'] ?? ''}',
      'album': '${media['album'] ?? ''}',
      'artworkUrl': '${media['image_url'] ?? ''}',
      'durationMs': durationMs,
      'positionMs': position,
      'receivedAt': now,
      'playing': playing,
      'supportedCommands': [
        'stop',
        if (source?['can_play_pause'] == true) ...['play', 'pause'],
        if (source?['can_next_previous'] == true) ...['next', 'previous'],
        if (source?['can_seek'] == true) 'seek',
        if (_volume != null) 'volume',
      ],
      'volume': ?_volume,
      'muted': ?_muted,
      'timeFresh': elapsed != null,
      if (radio) 'mediaType': 'radio',
    });
  }

  void _emit(Map<String, Object?>? snapshot) {
    // Every snapshot carries the group volume as last read, whichever
    // path built it.
    if (snapshot != null) {
      snapshot = {
        for (final e in snapshot.entries)
          if (e.key != 'groupVolume' &&
              e.key != 'groupMuted' &&
              e.key != 'groupOthers')
            e.key: e.value,
        'groupVolume': ?_groupVolume,
        'groupMuted': ?_groupMuted,
        'groupOthers': ?_groupOthers,
      };
    }
    _snapshot = snapshot;
    if (!_stopped) onSnapshot(snapshot);
  }
}
