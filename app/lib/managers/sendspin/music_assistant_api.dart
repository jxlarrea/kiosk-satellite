import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/certificate_log.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'remote_player.dart';

/// The primary artist of a Sendspin slash-joined credit, or null when
/// [artist] offers no different name to retry a track lookup with.
String? lyricsRetryArtist(String artist) {
  if (!artist.contains('/')) return null;
  final primary = artist.split('/').first.trim();
  return primary.isEmpty || primary == artist.trim() ? null : primary;
}

/// The browsable web interface behind the configured server address, or
/// null when no address is set.
///
/// The same address the API uses, minus the protocol juggling: whatever the
/// user typed is a host they can also open in a WebView, so a missing scheme
/// becomes https (as with the API) and a websocket scheme is mapped back to
/// the http one it was derived from.
///
/// A non-empty [player] lands the interface on that player instead of
/// whichever one it showed last: Music Assistant's frontend routes in the
/// URL fragment, so the parameter goes after the hash (issue #265).
/// [fullscreen] opens Music Assistant's Now Playing view, using its last
/// selected player when no player is supplied.
String? musicAssistantWebUrl(
  String raw, {
  String player = '',
  bool fullscreen = false,
}) {
  final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (trimmed.isEmpty) return null;
  final withScheme = trimmed.startsWith('http') || trimmed.startsWith('ws')
      ? trimmed
      : 'https://$trimmed';
  final uri = Uri.tryParse(withScheme);
  if (uri == null || !uri.hasAuthority) return null;
  final base = uri
      .replace(
        scheme: switch (uri.scheme) {
          'ws' => 'http',
          'wss' => 'https',
          final other => other,
        },
      )
      .toString();
  if (player.trim().isEmpty && !fullscreen) return base;
  final target = player.trim().isEmpty ? 'true' : player.trim();
  return '$base/#/?player=${Uri.encodeComponent(target)}'
      '${fullscreen ? '&showFullscreenPlayer=true' : ''}';
}

/// The Music Assistant locale for an app [language], declared when signing
/// in so the server names its Discover rows, built-in playlists and genres
/// in that language (Music Assistant 2.10 and later). The server falls back
/// from a regional locale to its base language but not the other way, and
/// it ships Russian and Ukrainian only as ru_RU and uk_UA.
String musicAssistantLocale(String language) => switch (language) {
  'ru' => 'ru_RU',
  'uk' => 'uk_UA',
  final other => other.replaceAll('-', '_'),
};

/// The player the Music Assistant web interface should land on: the
/// followed remote player when one is picked, otherwise this device's own
/// player — provided it is enabled, since selecting a player that is not
/// registered does nothing. Empty means leave the interface on whatever
/// it showed last.
/// The followed player's name when it is a Music Assistant player, empty
/// otherwise: the web interface can only land on its own players.
String maFollowedPlayerName(SettingsManager settings) =>
    PlayerSource.parse(settings.get(defs.sendspinPlayer)).kind ==
        PlayerSourceKind.musicAssistant
    ? settings.get(defs.sendspinPlayerName)
    : '';

String maLandingPlayer({
  required String remotePlayerName,
  required String localPlayerName,
  required bool localPlayerEnabled,
}) {
  final remote = remotePlayerName.trim();
  if (remote.isNotEmpty) return remote;
  return localPlayerEnabled ? localPlayerName.trim() : '';
}

/// Whether [url] is a page on the Music Assistant server configured as
/// [serverAddress] — the test that decides whether a page gets handed this
/// device's Music Assistant token.
bool isMusicAssistantOrigin(String url, String serverAddress) {
  final server = musicAssistantWebUrl(serverAddress);
  if (server == null) return false;
  final a = Uri.tryParse(url);
  final b = Uri.parse(server);
  return a != null &&
      a.scheme == b.scheme &&
      a.host == b.host &&
      a.port == b.port;
}

/// A single request/response against Music Assistant's own API.
///
/// Separate from the Sendspin connection on purpose: Sendspin is the player
/// protocol and carries a track's title, artist and album and nothing more.
/// Anything richer — lyrics — lives behind this API, which has its own
/// address, its own token and its own scopes.
///
/// The protocol, as of Music Assistant 2.9: connect to `/ws`, the server
/// opens with an info frame, then every message is
/// `{message_id, command, args}` answered by `{message_id, result}` or
/// `{message_id, error_code, details}`. Authentication is a command like any
/// other (`auth` with a `token` arg) and must come first, since anything
/// with a required scope is refused until it lands.
class MusicAssistantApi {
  MusicAssistantApi({
    required this.baseUrl,
    required this.token,
    this.session,
    this.ownName = '',
  });

  final String baseUrl;
  final String token;

  /// An already-authenticated session to reuse before opening a one-shot socket.
  final MaSession? session;

  /// Local display name fallback when resolving this device's player id.
  final String ownName;

  /// A Music Assistant address is typically https with a self-signed
  /// certificate (the add-on generates its own), so a normal client refuses
  /// it. The user typed this address themselves, on their own network.
  static HttpClient newHttpClient() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..badCertificateCallback = (cert, host, _) => CertificateLog.dart(
      'music assistant',
      host,
      cert,
      'Music Assistant makes its own certificate',
    );

  /// `wss://host:8095/ws` from the address as typed, however it was typed.
  Uri get socketUri {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final withScheme = trimmed.startsWith('http') || trimmed.startsWith('ws')
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.parse(withScheme);
    return uri.replace(
      scheme: switch (uri.scheme) {
        'http' => 'ws',
        'ws' => 'ws',
        _ => 'wss',
      },
      path: '${uri.path.replaceAll(RegExp(r'/+$'), '')}/ws',
    );
  }

  /// Runs [command] over the shared [session] when one is live, otherwise
  /// opens, authenticates, runs [command] and closes a one-shot socket.
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (baseUrl.trim().isEmpty) {
      return const MusicAssistantResult.failure('No server address set.');
    }
    if (token.trim().isEmpty) {
      return const MusicAssistantResult.failure('No auth token set.');
    }
    final live = session;
    if (live != null && command != 'auth') {
      try {
        final result = await live.send(command, args, timeout: timeout);
        return MusicAssistantResult.success(result, live.serverInfo);
      } on MusicAssistantError catch (error) {
        if (error.code != null) {
          return MusicAssistantResult.failure(error.message);
        }
        // Connection closed under us: fall through to a fresh socket.
      } on TimeoutException {
        return const MusicAssistantResult.failure(
          'Music Assistant did not answer in time.',
        );
      } catch (_) {
        // Fall through to a fresh socket.
      }
    }
    final client = newHttpClient();
    WebSocket? socket;
    try {
      socket = await WebSocket.connect(
        socketUri.toString(),
        customClient: client,
      ).timeout(timeout);
      final session = MaSession(socket);
      await session.send('auth', {'token': token}, timeout: timeout);
      final result = command == 'auth'
          ? null
          : await session.send(command, args, timeout: timeout);
      return MusicAssistantResult.success(result, session.serverInfo);
    } on MusicAssistantError catch (error) {
      return MusicAssistantResult.failure(error.message);
    } on TimeoutException {
      return const MusicAssistantResult.failure(
        'Music Assistant did not answer in time.',
      );
    } on SocketException catch (error) {
      return MusicAssistantResult.failure(
        'Could not reach ${_describeHost()}: ${error.osError?.message ?? error.message}',
      );
    } on WebSocketException catch (error) {
      return MusicAssistantResult.failure(
        'Could not reach ${_describeHost()}: ${error.message}',
      );
    } catch (error) {
      return MusicAssistantResult.failure('$error');
    } finally {
      await socket?.close();
      client.close(force: true);
    }
  }

  String _describeHost() {
    final uri = socketUri;
    return '${uri.host}:${uri.port}';
  }

  /// The group [playerId] plays in and every player it could group with,
  /// from one read of the player list. Null when the server cannot be
  /// reached or knows no such player.
  Future<RemoteGroup?> fetchGroup(
    String playerId, {
    String ownName = '',
  }) async {
    groupProblem = null;
    final res = await call('players/all');
    final players = res.result;
    if (!res.ok || players is! List) {
      groupProblem = 'players/all: ${res.error ?? 'not a list'}';
      return null;
    }
    final group = groupFrom(players, playerId, ownName: ownName);
    if (group == null) {
      // What the server lists instead, so a log can say why the player
      // was not found: every id that shares the client id's start, or
      // the first few when none does.
      final ids = [
        for (final p in players)
          if (p is Map) '${p['player_id'] ?? ''}',
      ];
      final stem = playerId.length >= 6
          ? playerId.substring(0, 6).toLowerCase()
          : playerId.toLowerCase();
      final like = ids.where((id) => id.toLowerCase().contains(stem)).toList();
      groupProblem =
          'no player $playerId among ${ids.length}: '
          '${(like.isNotEmpty ? like : ids.take(8)).join(', ')}';
    }
    return group;
  }

  /// Why the last [fetchGroup] came back empty, for the log; null after
  /// one that answered.
  String? groupProblem;

  /// Whether [player] from a `players/all` answer stands for the Sendspin
  /// client [clientId]: its own id, a legacy id after a player merge or one
  /// of its attached protocols (`output_protocols` or `protocols`).
  static bool standsFor(Map<Object?, Object?> player, String clientId) {
    final wanted = clientId.toLowerCase();
    if (wanted.isEmpty) return false;
    if ('${player['player_id'] ?? ''}'.toLowerCase().contains(wanted)) {
      return true;
    }
    final legacy = player['legacy_ids'];
    if (legacy is List &&
        legacy.any((id) => '$id'.toLowerCase().contains(wanted))) {
      return true;
    }
    final outputs = player['output_protocols'];
    if (outputs is List &&
        outputs.any(
          (o) =>
              o is Map &&
              '${o['output_protocol_id'] ?? ''}'.toLowerCase() == wanted,
        )) {
      return true;
    }
    final protocols = player['protocols'];
    return protocols is List &&
        protocols.any(
          (p) =>
              p is Map && '${p['protocol_id'] ?? ''}'.toLowerCase() == wanted,
        );
  }

  /// Whether the group of [groupId] has the Sendspin client [clientId] in
  /// it. Null when the server cannot be reached or does not list [groupId].
  ///
  /// A playing sync group lists only its live members, so a member whose
  /// client is down is named only in the group's saved configuration. A
  /// token that cannot read the configuration gets the live list alone.
  Future<bool?> groupHolds(
    String groupId,
    String clientId, {
    String ownName = '',
  }) async {
    final res = await call('players/all');
    final players = res.result;
    if (!res.ok || players is! List) return null;
    final byId = <String, Map<Object?, Object?>>{
      for (final p in players)
        if (p is Map) '${p['player_id'] ?? ''}': p,
    };
    final group = byId[groupId];
    if (group == null) return null;
    final own = ownPlayerId(byId, clientId, ownName: ownName).toLowerCase();
    final wanted = clientId.toLowerCase();
    bool names(Object? members) =>
        members is List &&
        members.any((m) {
          final id = '$m'.toLowerCase();
          return id == wanted || (own.isNotEmpty && id == own);
        });
    if (names(group['group_members']) ||
        names(group['group_childs']) ||
        names(group['static_group_members'])) {
      return true;
    }
    if (group['type'] != 'group') return false;
    final config = await call(
      'config/players/get',
      args: {'player_id': groupId},
    );
    final saved = config.result;
    final values = saved is Map ? saved['values'] : null;
    final entry = values is Map ? values['group_members'] : null;
    return entry is Map && names(entry['value']);
  }

  /// Whether Music Assistant hides the player [p] in its own interface.
  static bool isHidden(Map<Object?, Object?> p) =>
      p['hidden'] == true || p['hide_in_ui'] == true;

  /// The id Music Assistant lists the player [playerId] under, out of the
  /// players [byId]: the id itself; a wrapper that [standsFor] it; a
  /// wrapper whose members name it; and last the player registered under
  /// [ownName], the name this device joined the server with. Empty when
  /// none fits.
  static String ownPlayerId(
    Map<String, Map<Object?, Object?>> byId,
    String playerId, {
    String ownName = '',
  }) {
    if (byId.containsKey(playerId)) return playerId;
    final wanted = playerId.toLowerCase();
    if (wanted.isNotEmpty) {
      for (final entry in byId.entries) {
        if (entry.key.toLowerCase().contains(wanted) ||
            standsFor(entry.value, playerId)) {
          return entry.key;
        }
      }
      for (final entry in byId.entries) {
        final p = entry.value;
        for (final key in [
          'static_group_members',
          'group_members',
          'group_childs',
        ]) {
          final members = p[key];
          if (members is List &&
              members.any((m) => '$m'.toLowerCase().contains(wanted))) {
            return entry.key;
          }
        }
      }
    }
    final name = ownName.trim().toLowerCase();
    if (name.isNotEmpty) {
      String nameOf(Map<Object?, Object?> p) =>
          '${p['display_name'] ?? p['name'] ?? ''}'.trim().toLowerCase();
      final named = byId.entries.where((e) => nameOf(e.value) == name);
      final shown = named.where((e) => !isHidden(e.value));
      final pick = shown.firstOrNull ?? named.firstOrNull;
      if (pick != null) return pick.key;
    }
    return '';
  }

  /// Put [memberId] in [leaderId]'s group, or take it out of whatever
  /// group it is in. Null when the server took it, its refusal otherwise.
  Future<String?> setGrouped({
    required String leaderId,
    required String memberId,
    required bool grouped,
  }) async {
    final res = grouped
        ? await call(
            'players/cmd/group',
            args: {'player_id': memberId, 'target_player': leaderId},
          )
        : await call('players/cmd/ungroup', args: {'player_id': memberId});
    return res.ok ? null : (res.error ?? 'refused');
  }

  /// [playerId]'s group out of a `players/all` answer: the player it is
  /// synced to leads, or it leads itself; the leader's children are in
  /// the group; every enabled, visible, plain player the leader can
  /// group with (by id, or by belonging to a provider the leader names)
  /// is a candidate. The leader is not listed: it is the menu's title. A bare
  /// Sendspin client id answers for the wrapper Music Assistant lists it
  /// under when the bare player is not in the list itself, found by
  /// [ownPlayerId].
  static RemoteGroup? groupFrom(
    List<Object?> players,
    String playerId, {
    String ownName = '',
  }) {
    final byId = <String, Map<Object?, Object?>>{
      for (final p in players)
        if (p is Map) '${p['player_id'] ?? ''}': p,
    };
    final myId = ownPlayerId(byId, playerId, ownName: ownName);
    final me = byId[myId];
    if (me == null) return null;
    final syncedTo = '${me['synced_to'] ?? ''}';
    final leaderId = syncedTo.isNotEmpty ? syncedTo : myId;
    final leader = byId[leaderId] ?? me;
    String nameOf(Map<Object?, Object?> p) =>
        '${p['display_name'] ?? p['name'] ?? p['player_id'] ?? ''}';
    // A player whose volume Music Assistant cannot set says so; an older
    // server that does not is taken at its reported level.
    int? volumeOf(Map<Object?, Object?> p) {
      final level = p['volume_level'];
      return p['volume_control'] == 'none' || level is! num
          ? null
          : level.round().clamp(0, 100);
    }

    final children = (leader['group_members'] ?? leader['group_childs']);
    final inGroup = {
      leaderId,
      if (children is List) ...children.map((c) => '$c'),
    };
    final canGroup = {
      if (leader['can_group_with'] is List)
        ...(leader['can_group_with'] as List).map((c) => '$c'),
    };
    final members = <GroupMember>[];
    for (final entry in byId.entries) {
      final id = entry.key;
      final p = entry.value;
      if (id == leaderId || id.isEmpty) continue;
      if (p['enabled'] == false || isHidden(p)) continue;
      if ('${p['type'] ?? ''}' == 'group') continue;
      final grouped = inGroup.contains(id);
      final candidate =
          canGroup.contains(id) || canGroup.contains('${p['provider'] ?? ''}');
      if (!grouped && !candidate) continue;
      members.add(
        GroupMember(
          id: id,
          name: nameOf(p),
          inGroup: grouped,
          available: p['available'] != false,
          volume: volumeOf(p),
        ),
      );
    }
    return RemoteGroup(
      selfId: myId,
      leaderId: leaderId,
      leaderName: nameOf(leader),
      members: RemoteGroup.ordered(members),
      leaderVolume: volumeOf(leader),
      leaderIsGroup: leader['type'] == 'group',
    );
  }

  /// The current track of the player's active queue, or null when there is
  /// no queue, the queue is empty, or the server cannot be reached.
  ///
  /// This exists for the "Show the Sendspin player" reveal (issue #178):
  /// the Sendspin connection itself announces nothing about a queue that is
  /// not playing, so after an app restart a paused queue is invisible to
  /// the player until someone presses play elsewhere. Music Assistant does
  /// know, and its player id for a Sendspin client is the client id this
  /// device connects with. The active queue is asked for (not the player's
  /// own) so a player synced into a group finds the group's queue.
  ///
  /// The map uses the same keys as Sendspin metadata ('title', 'artist',
  /// 'album', 'durationMs', 'positionMs', 'artworkUrl'), plus 'state' (the
  /// queue's playing/paused/idle) for the caller to decide with.
  Future<Map<String, Object?>?> fetchActiveQueueTrack({
    required String playerId,
  }) async {
    if (playerId.trim().isEmpty ||
        baseUrl.trim().isEmpty ||
        token.trim().isEmpty) {
      return null;
    }
    Future<Map<String, Object?>?> queryWith(MaSession s) async {
      Object? queue;
      try {
        queue = await s.send('player_queues/get_active_queue', {
          'player_id': playerId,
        });
      } catch (_) {}
      if (queue == null) {
        final players = await s.send('players/all', const {});
        if (players is List) {
          final resolved = ownPlayerId(
            {
              for (final p in players)
                if (p is Map) '${p['player_id'] ?? ''}': p,
            },
            playerId,
            ownName: ownName,
          );
          if (resolved.isNotEmpty && resolved != playerId) {
            queue = await s.send('player_queues/get_active_queue', {
              'player_id': resolved,
            });
          }
        }
      }
      return queueTrackSnapshot(queue, webBase: musicAssistantWebUrl(baseUrl));
    }

    final live = session;
    if (live != null) {
      try {
        return await queryWith(live);
      } catch (_) {
        // Fall through to a fresh socket.
      }
    }
    final client = newHttpClient();
    WebSocket? socket;
    try {
      socket = await WebSocket.connect(
        socketUri.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 15));
      final oneShot = MaSession(socket);
      await oneShot.send('auth', {'token': token});
      return await queryWith(oneShot);
    } catch (_) {
      return null;
    } finally {
      await socket?.close();
      client.close(force: true);
    }
  }

  /// The synced lyrics for a track, or null when there are none.
  ///
  /// Two calls on one connection: Sendspin only tells us what is playing by
  /// name, so the track has to be found in Music Assistant first
  /// (`music/track_by_name`), and the lyrics lookup wants that whole track
  /// object. Music Assistant asks its own metadata providers, so whatever
  /// the user configured there — LRCLIB and the rest — is what answers.
  ///
  /// Only the LRC half of the reply is used. The plain-text half cannot be
  /// followed along with, and a wall of untimed text is not what a
  /// now-playing screen is for.
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
  }) async {
    if (title.trim().isEmpty) return null;
    Future<String?> lookupWith(MaSession s) async {
      var track = await s.send('music/track_by_name', {
        'track_name': title,
        if (artist.isNotEmpty) 'artist_name': artist,
        if (album.isNotEmpty) 'album_name': album,
      });
      // Sendspin credits a multi-artist track as one slash-joined string
      // ("The Porter's Gate/Liz Vice"), which track_by_name does not match;
      // the primary artist alone does (issue #90). Retry only on a miss,
      // so an artist with a real slash in the name (AC/DC) still matches
      // whole on the first attempt.
      final primary = lyricsRetryArtist(artist);
      if (track == null && primary != null) {
        track = await s.send('music/track_by_name', {
          'track_name': title,
          'artist_name': primary,
          if (album.isNotEmpty) 'album_name': album,
        });
      }
      if (track == null) return null;
      // Generous: the lyrics answer rides Music Assistant's own provider
      // lookups (LRCLIB et al), measured north of 30s when a provider is
      // slow, and lyrics arriving late still beat lyrics never arriving
      // on a track that runs minutes.
      final result = await s.send('metadata/get_track_lyrics', {
        'track': track,
      }, timeout: const Duration(seconds: 45));
      // The reply is (plain lyrics, LRC lyrics).
      if (result is! List || result.length < 2) return null;
      final lrc = result[1];
      return lrc is String && lrc.trim().isNotEmpty ? lrc : null;
    }

    final live = session;
    if (live != null) {
      try {
        return await lookupWith(live);
      } on MusicAssistantError catch (error) {
        if (error.code != null) return null;
        // Connection closed: fall through to a fresh socket.
      } catch (_) {
        return null;
      }
    }
    final client = newHttpClient();
    WebSocket? socket;
    try {
      socket = await WebSocket.connect(
        socketUri.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 15));
      final oneShot = MaSession(socket);
      await oneShot.send('auth', {'token': token});
      return await lookupWith(oneShot);
    } catch (_) {
      return null;
    } finally {
      await socket?.close();
      client.close(force: true);
    }
  }
}

/// The current track of a Music Assistant queue dict, in the same key
/// shape as Sendspin metadata ('title', 'artist', 'album', 'durationMs',
/// 'positionMs', 'artworkUrl'), plus 'state' (the queue's
/// playing/paused/idle) and 'positionAtMs' (epoch ms the server measured
/// the position at) for the caller to decide with. Null when [queue] is
/// not a queue, has no current item, or the item has no name.
///
/// One parser for both queue sources: the one-shot
/// [MusicAssistantApi.fetchActiveQueueTrack] and the live queue_updated
/// events a remote-controlled player streams (issue #265) — the event's
/// data IS the queue dict.
/// [currentMedia] is an optional fallback already matched to this radio
/// queue item by the caller. Queue stream metadata takes precedence.
///
/// [providerNames] maps provider instance ids to the names the server
/// shows, so the audio quality can say where the stream comes from.
Map<String, Object?>? queueTrackSnapshot(
  Object? queue, {
  String? webBase,
  Map? currentMedia,
  Map<String, String> providerNames = const {},
}) {
  if (queue is! Map) return null;
  final item = queue['current_item'];
  if (item is! Map) return null;
  final media = item['media_item'] is Map
      ? (item['media_item'] as Map).cast<String, Object?>()
      : const <String, Object?>{};
  final details = item['streamdetails'];
  final stream = details is Map ? details['stream_metadata'] : null;
  // A radio queue item describes the station. Its stream describes the
  // current song. Use one song's metadata at a time so missing fields do
  // not pick up the previous song from a delayed player update.
  final live = stream is Map && stream.isNotEmpty ? stream : currentMedia;
  String liveText(String key) =>
      live?[key] is String ? (live![key] as String).trim() : '';
  // Music Assistant keeps a remix or live take's version apart from the
  // name ("Red", "Document One Remix") and streams the two joined, so the
  // queue's title reads the way the Sendspin metadata does and matches it.
  final name = '${media['name'] ?? ''}';
  final version = '${media['version'] ?? ''}'.trim();
  final title = liveText('title').isNotEmpty
      ? liveText('title')
      : name.isEmpty
      ? '${item['name'] ?? ''}'
      : (version.isEmpty || name.contains(version) ? name : '$name ($version)');
  if (title.trim().isEmpty) return null;
  // Sendspin credits multiple artists as one slash-joined string; the
  // recovered card reads the same as a live one.
  final itemArtist = ((media['artists'] as List?) ?? const [])
      .map((a) => a is Map ? '${a['name'] ?? ''}' : '')
      .where((s) => s.isNotEmpty)
      .join('/');
  final artist = liveText('artist').isNotEmpty
      ? liveText('artist')
      : itemArtist;
  final itemAlbum = media['album'] is Map
      ? '${(media['album'] as Map)['name'] ?? ''}'
      : '';
  final album = liveText('album').isNotEmpty ? liveText('album') : itemAlbum;
  final liveDuration = live?['duration'];
  final duration = liveDuration is num && liveDuration > 0
      ? liveDuration
      : (item['duration'] as num?) ?? (media['duration'] as num?);
  final corrected = queue['corrected_elapsed_time'] as num?;
  final elapsed = corrected ?? (queue['elapsed_time'] as num?);
  final measuredAt = corrected != null
      ? null
      : (queue['elapsed_time_last_updated'] as num?);
  final playbackSpeed = queue['playback_speed'] as num?;
  // A radio queue's elapsed time counts from the moment the station was
  // tuned in, not from the start of the song the stream metadata names,
  // and nothing in the queue says where that song is. A duration beside
  // it (a metadata lookup's, or a program length) would put a full bar
  // under every song: a station shows no duration, so the surfaces show
  // no progress.
  final radio = media['media_type'] == 'radio';
  return {
    'state': '${queue['state'] ?? ''}',
    'title': title,
    'mediaType': '${media['media_type'] ?? ''}',
    'mediaUri': '${media['uri'] ?? ''}',
    'chapters': media['metadata'] is Map
        ? (media['metadata'] as Map)['chapters']
        : null,
    if (artist.isNotEmpty) 'artist': artist,
    if (album.isNotEmpty) 'album': album,
    if (duration != null && !radio) 'durationMs': (duration * 1000).round(),
    'positionMs': ((elapsed ?? 0) * 1000).round(),
    if (measuredAt != null) 'positionAtMs': (measuredAt * 1000).round(),
    if (playbackSpeed != null && playbackSpeed > 0)
      'playbackSpeed': playbackSpeed.toDouble(),
    'shuffle': queue['shuffle_enabled'] == true,
    'repeat': repeatMode('${queue['repeat_mode'] ?? ''}'),
    // The queue's identity beside the track's, so a watcher can tell a
    // queue edit from a progress tick.
    'queueItemId': '${item['queue_item_id'] ?? ''}',
    'currentIndex': (queue['current_index'] as num?)?.toInt() ?? 0,
    'queueLength': (queue['items'] as num?)?.toInt() ?? 0,
    'audioQuality': audioQualityOf(details, providerNames),
    ...switch (liveText('image_url').isNotEmpty
        ? liveText('image_url')
        : queueImageUrl(item['image'], webBase)) {
      final url? => {'artworkUrl': url},
      null => const <String, Object?>{},
    },
  };
}

/// Formats that keep every bit of the source, as Music Assistant names
/// them in an audio format's content type.
const _losslessTypes = {
  'flac',
  'alac',
  'wav',
  'aiff',
  'wavpack',
  'ape',
  'dsf',
  'dff',
  'pcm',
  's16le',
  's24le',
  's32le',
  'f32le',
  'f64le',
};

/// Containers whose content type says less than the codec inside them.
const _containerTypes = {'ogg', 'm4a', 'mp4', 'm4b', 'mkv', 'webm'};

/// The audio format of a queue item's stream details, as the Now Playing
/// view's quality pills read it: 'codec' (upper case), 'sampleRate' (Hz),
/// 'bitDepth', 'bitRate' (kbps), 'lossless' and 'source' (the provider's
/// name), each present only when the server knows it. Null without a
/// format, which is the case until the stream starts.
Map<String, Object?>? audioQualityOf(
  Object? details,
  Map<String, String> providerNames,
) {
  if (details is! Map) return null;
  final format = details['audio_format'];
  if (format is! Map) return null;
  String text(String key) {
    final value = '${format[key] ?? ''}'.trim().toLowerCase();
    return value == 'unknown' ? '' : value;
  }

  final type = text('content_type');
  final codecType = text('codec_type');
  final lossless =
      _losslessTypes.contains(type) || _losslessTypes.contains(codecType);
  final codec = type.startsWith('pcm') || RegExp(r'^[sf]\d+le$').hasMatch(type)
      ? 'pcm'
      : (_containerTypes.contains(type) && codecType.isNotEmpty
            ? codecType
            : (type.isNotEmpty ? type : codecType));
  int? positive(String key) {
    final value = format[key];
    return value is num && value > 0 ? value.round() : null;
  }

  final provider = '${details['provider'] ?? ''}';
  final source = providerNames[provider];
  final quality = {
    if (codec.isNotEmpty) 'codec': codec.toUpperCase(),
    'sampleRate': ?positive('sample_rate'),
    'bitDepth': ?positive('bit_depth'),
    'bitRate': ?positive('bit_rate'),
    'lossless': lossless,
    if (source != null && source.isNotEmpty) 'source': source,
  };
  return quality.length > 1 ? quality : null;
}

/// A fetchable URL for a queue item's image: the server's image proxy
/// (rooted at [webBase]) via the image's deterministic proxy id, else the
/// path itself when it is a plain web URL. Null when there is no image to
/// offer.
///
/// The proxy comes first even for a streaming service's cover, so a kiosk
/// that reaches Music Assistant but not the internet still gets its
/// artwork, sized and cached by the server. [size] must be one the proxy
/// accepts: 0 (original), 80, 160, 256, 512 or 1024.
String? queueImageUrl(Object? image, String? webBase, {int size = 512}) {
  // A media item with no image of its own may carry a list of them in
  // its metadata, the way a radio station does: the thumbnail first,
  // else whichever comes first.
  if (image is List) {
    final images = image.whereType<Map>().toList();
    final thumb = images.where((i) => i['type'] == 'thumb').firstOrNull;
    return queueImageUrl(thumb ?? images.firstOrNull, webBase, size: size);
  }
  if (image is! Map) return null;
  final proxyId = '${image['proxy_id'] ?? ''}';
  if (proxyId.isNotEmpty && webBase != null) {
    return '$webBase/imageproxy/$proxyId?size=$size&fmt=jpg';
  }
  final path = '${image['path'] ?? ''}';
  if (image['remotely_accessible'] == true && path.startsWith('http')) {
    return path;
  }
  return null;
}

/// Request/response bookkeeping for one open connection, plus the events
/// Music Assistant pushes at every authenticated client.
///
/// Large results arrive chunked ({partial: true} frames carrying list
/// slices under the request's id, then a final frame with the tail);
/// [send] hands back the reassembled whole.
class MaSession {
  MaSession(this._socket, {this.onEvent, this.onDone}) {
    _socket.listen(
      (raw) {
        final decoded = jsonDecode('$raw');
        if (decoded is! Map) return;
        final message = decoded.cast<String, Object?>();
        if (message.containsKey('event')) {
          onEvent?.call(
            '${message['event']}',
            '${message['object_id'] ?? ''}',
            message['data'],
          );
          return;
        }
        final id = message['message_id'];
        if (id == null) {
          // The opening frame, which carries the server's identity.
          if (serverInfo.isEmpty) serverInfo = message;
          return;
        }
        if (message['partial'] == true) {
          final part = message['result'];
          _partials['$id'] = [
            ...?_partials['$id'],
            ...(part is List ? part : [part]),
          ];
          return;
        }
        final completer = _pending.remove('$id');
        final held = _partials.remove('$id');
        if (completer == null || completer.isCompleted) return;
        if (message.containsKey('error_code')) {
          completer.completeError(
            MusicAssistantError(
              '${message['details'] ?? message['error_code']}',
              code: message['error_code'],
            ),
          );
        } else {
          final result = message['result'];
          completer.complete(
            held == null
                ? result
                : [...held, ...(result is List ? result : const [])],
          );
        }
      },
      onDone: () {
        for (final completer in _pending.values) {
          if (!completer.isCompleted) {
            completer.completeError(
              const MusicAssistantError('the server closed the connection'),
            );
          }
        }
        _pending.clear();
        _partials.clear();
        onDone?.call();
      },
      onError: (Object _) {},
    );
  }

  final WebSocket _socket;

  /// A pushed event: name, the id of what it concerns, and its payload.
  final void Function(String event, String objectId, Object? data)? onEvent;

  /// The connection ended, however it ended (pending requests have already
  /// been failed).
  final void Function()? onDone;

  /// The server's opening frame (name, versions), once it has arrived.
  Map<String, Object?> serverInfo = const {};

  final _pending = <String, Completer<Object?>>{};
  final _partials = <String, List<Object?>>{};
  var _nextId = 0;

  Future<Object?> send(
    String command,
    Map<String, Object?> args, {
    Duration timeout = const Duration(seconds: 20),
  }) {
    final id = '${++_nextId}';
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _socket.add(
      jsonEncode({
        'message_id': id,
        'command': command,
        if (args.isNotEmpty) 'args': args,
      }),
    );
    return completer.future.timeout(timeout);
  }
}

class MusicAssistantResult {
  const MusicAssistantResult.success(this.result, this.serverInfo)
    : error = null;
  const MusicAssistantResult.failure(this.error)
    : result = null,
      serverInfo = const {};

  final Object? result;
  final Map<String, Object?> serverInfo;
  final String? error;

  bool get ok => error == null;
}

class MusicAssistantError implements Exception {
  const MusicAssistantError(this.message, {this.code});

  final String message;

  /// Music Assistant's error_code when the server refused the command,
  /// null when the connection failed.
  final Object? code;

  @override
  String toString() => message;
}

/// A repeat mode as the surfaces name it: 'off', 'one' or 'all', out of
/// Music Assistant's own words for it.
String repeatMode(String raw) => switch (raw.trim().toLowerCase()) {
  'one' || 'repeat_one' => 'one',
  'all' || 'repeat_all' => 'all',
  _ => 'off',
};
