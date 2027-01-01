import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/logging.dart';
import '../dlna/upnp_xml.dart' show parseUpnpTime;
import 'remote_player.dart';
import 'sonos_client.dart';
import 'volume_ducker.dart';

/// The Now Playing surfaces following a Sonos speaker directly, over the
/// speaker's own local interface: no Home Assistant, no Music Assistant
/// in between. A room is picked; whatever group it plays in is followed,
/// so a regrouping from the Sonos app re-points the follower on its own.
///
/// Everything is polled: transport state and position from the group's
/// coordinator once a second while playing (every few seconds otherwise),
/// the play mode and the volume a little less often, the topology every
/// half minute. A speaker answers each call in milliseconds and polling
/// works across VLANs where the speaker could never reach an event
/// callback on the tablet.
class SonosPlayer implements RemotePlayer {
  SonosPlayer({
    required this.host,
    required this.uuid,
    required this.onSnapshot,
    required this.log,
    this.groupVolume = true,
    this.showInputs = false,
    this.showBluetooth = true,
    this.clientFactory = SonosClient.new,
  });

  /// Whether the volume slider sets the whole group's volume while the
  /// room plays in one or only the room's own.
  final bool groupVolume;

  /// Whether a TV or line-in input shows as a card named after it, or
  /// the room reads as idle while one plays.
  final bool showInputs;

  /// Whether the room's Bluetooth input shows (issue #1807). Off, the
  /// room reads as idle while it plays, so a kiosk paired with the
  /// speaker it follows does not bring the player up with its own sounds.
  final bool showBluetooth;

  static const _name = 'sendspin';

  /// The picked room's address and id.
  final String host;
  final String uuid;
  final void Function(Map<String, Object?>? snapshot) onSnapshot;
  final Logger log;

  @visibleForTesting
  final SonosClient Function(String host) clientFactory;

  @override
  String get playerId => uuid;

  @override
  bool queueEmpty = false;

  /// The speaker's queue is there to show only while it plays from it:
  /// a station, an input or an app's session plays outside it, and the
  /// panel would only say nothing is queued, so the toggle leaves the
  /// view with it.
  @override
  bool get hasQueue => _inQueue;

  /// Position is read from the speaker itself every second.
  @override
  bool get lyricsSynced => true;

  bool _running = false;
  Timer? _tick;
  int _ticks = 0;
  bool _sawPlayback = false;
  bool _playing = false;
  bool _shuffle = false;
  String _repeat = 'off';
  int? _volume;
  bool? _muted;
  Map<String, Object?>? _snapshot;

  /// Public artwork by track URI, for the streaming services whose art
  /// the speaker only proxies. The proxy fetches the image from the
  /// service itself and hangs when it cannot, which a speaker on a
  /// walled-off VLAN does often; the services answer the tablet
  /// directly, no key needed. Bounded: a queue's worth of tracks.
  static final Map<String, String?> _artCache = {};
  final Set<String> _artPending = {};

  /// A tablet kept off the internet cannot reach the services: after a
  /// few lookups in a row come back empty, the follower stops asking for
  /// a while and the speaker's proxy carries the art on its own.
  static int _artMisses = 0;
  static DateTime? _artHoldUntil;
  static const _artMissLimit = 3;
  static const _artHold = Duration(minutes: 15);

  /// The group the room plays in, as of the last topology read: the
  /// coordinator takes the transport, the queue and the group volume.
  SonosGroup? _group;
  int _topologyAt = 0;

  /// The room's own client and the coordinator's (the same one while the
  /// room plays alone), each kept for its connections.
  late final SonosClient _room = clientFactory(host);
  SonosClient? _leader;
  SonosClient get _coordinator {
    final leader = _group?.leader;
    if (leader == null || leader.host == host) return _room;
    if (_leader?.host != leader.host) {
      _leader?.close();
      _leader = clientFactory(leader.host);
    }
    return _leader!;
  }

  bool get _grouped => (_group?.members.length ?? 1) > 1;

  @override
  void start() {
    _running = true;
    unawaited(_poll());
  }

  @override
  Future<void> stop() async {
    _running = false;
    _tick?.cancel();
    _tick = null;
    _room.close();
    _leader?.close();
    _leader = null;
  }

  @override
  void reveal() {
    _sawPlayback = true;
    unawaited(_poll());
  }

  @override
  Future<void> refresh() => _poll();

  Future<void> _poll() async {
    if (!_running) return;
    _tick?.cancel();
    _tick = null;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_group == null || now - _topologyAt > 30000) {
        await _refreshTopology();
        _topologyAt = now;
      }
      final co = _coordinator;
      final transport = await co.transportInfo();
      final position = await co.positionInfo();
      // A station's name and logo live on the station, not the track:
      // the track metadata of a radio stream names the song (or the
      // stream file) and carries no art, while the media the speaker was
      // given (GetMediaInfo) is the station item with both. Read once
      // per stream.
      final trackUri = (position['TrackURI'] ?? '').trim();
      // The media the speaker was given, read once per track: whether it
      // plays from its queue (a station or a line-in does not, and then
      // there is nothing to skip to, whatever the track metadata says)
      // and, for a track with no art of its own, the station's name and
      // logo.
      if (trackUri.isNotEmpty && _mediaFor != trackUri) {
        _mediaFor = trackUri;
        _station = null;
        try {
          final media = await co.mediaInfo();
          final currentUri = (media['CurrentURI'] ?? '').trim();
          _inQueue = currentUri.startsWith('x-rincon-queue:');
          _appSession = appSession(currentUri);
          _onBluetooth = bluetooth(currentUri);
          // The station is read whatever the track carries: its logo
          // yields to the track's own art, its name stands in for a
          // track named after the stream file (issue #560).
          _station = stationFrom(media, co.host);
          // The item My Sonos would hold: the station the speaker was
          // given, or the track itself when it plays from the queue. An
          // app's session is the app's, and My Sonos cannot keep it.
          _item = _appSession
              ? null
              : _inQueue
              ? _FavoriteItem(
                  uri: trackUri,
                  metadata: position['TrackMetaData'] ?? '',
                )
              : _FavoriteItem(
                  uri: currentUri,
                  metadata: media['CurrentURIMetaData'] ?? '',
                );
          await _readFavorite(co);
        } catch (_) {
          // No media info: the next poll asks again.
          _mediaFor = '';
        }
        _actions = null;
        await _readActions(co);
      } else if (trackUri.isEmpty && _ticks % 5 == 0) {
        // A speaker gives up a station's track a while after it stops
        // and keeps the station it was given, which a play starts again.
        // The station names what the speaker holds then. A speaker left
        // with an empty queue has none.
        _mediaFor = '';
        try {
          final media = await co.mediaInfo();
          final currentUri = (media['CurrentURI'] ?? '').trim();
          _inQueue = currentUri.startsWith('x-rincon-queue:');
          _appSession = appSession(currentUri);
          _onBluetooth = bluetooth(currentUri);
          _station = stationFrom(media, co.host);
        } catch (_) {
          // No media info: what was read last stands.
        }
      }
      // The play mode and the volume change rarely and cost a call each:
      // read them at the start, then every few ticks.
      if (_ticks % 5 == 0) {
        final settings = await co.transportSettings();
        _shuffle = (settings['PlayMode'] ?? '').contains('SHUFFLE');
        _repeat = repeatOfMode(settings['PlayMode'] ?? '');
        if (_grouped && groupVolume) {
          _volume = await co.groupVolume();
          _muted = await co.groupMute();
        } else {
          _volume = await _room.volume();
          _muted = await _room.mute();
        }
        // A station's skips can run out partway through a song.
        await _readActions(co);
      }
      _ticks++;
      _publish(transport, position);
    } catch (e) {
      log.warn(_name, 'Sonos poll failed: $e');
      // Out of reach: nothing live to show. The topology is re-read on
      // the next round in case the coordinator changed under us.
      _group = null;
      _emit(null);
    }
    if (!_running) return;
    _tick = Timer(
      Duration(seconds: _playing ? 1 : 3),
      () => unawaited(_poll()),
    );
  }

  Future<void> _refreshTopology() async {
    final groups = await _room.zoneGroups();
    _household = groups;
    final mine = groups.where((g) => g.contains(uuid)).firstOrNull;
    if (mine != null && (mine.leader.uuid != _group?.leader.uuid)) {
      log.info(
        _name,
        'Sonos group: ${mine.name} (coordinator ${mine.leader.name})',
      );
    }
    _group = mine;
  }

  /// Every group of the household as of the last topology read, for the
  /// chip's menu: the rooms not in this one are the ones it could take.
  List<SonosGroup> _household = const [];

  /// Rooms join and leave over the speaker's own transport.
  @override
  bool get hasGrouping => true;

  @override
  Future<RemoteGroup?> fetchGroup() async {
    try {
      await _refreshTopology();
      _topologyAt = DateTime.now().millisecondsSinceEpoch;
    } catch (e) {
      log.warn(_name, 'Sonos topology read failed: $e');
      return null;
    }
    return groupFrom(_household, uuid);
  }

  /// [uuid]'s group out of the household's [groups]: its coordinator
  /// leads, the rooms with it are in, every room of the other groups
  /// could join. The coordinator is not listed: it is the menu's title.
  static RemoteGroup? groupFrom(List<SonosGroup> groups, String uuid) {
    final mine = groups.where((g) => g.contains(uuid)).firstOrNull;
    if (mine == null) return null;
    final leader = mine.leader;
    return RemoteGroup(
      selfId: uuid,
      leaderId: leader.uuid,
      leaderName: leader.name,
      members: RemoteGroup.ordered([
        for (final g in groups)
          for (final m in g.members)
            if (m.uuid != leader.uuid)
              GroupMember(id: m.uuid, name: m.name, inGroup: g == mine),
      ]),
    );
  }

  /// A room joins this group by pointing its transport at the coordinator
  /// and leaves by becoming a coordinator of its own (this room's own row
  /// unchecked is this room leaving); either way the topology is read
  /// back at once so the chip and the queue follow.
  @override
  Future<bool> setGrouped(String id, bool grouped) async {
    final leader = _group?.leader;
    if (leader == null) return false;
    SonosMember? room;
    for (final g in _household) {
      for (final m in g.members) {
        if (m.uuid == id) room = m;
      }
    }
    if (room == null) return false;
    final client = clientFactory(room.host);
    try {
      if (grouped) {
        await client.join(leader.uuid);
      } else {
        await client.leaveGroup();
      }
      await _refreshTopology();
      _topologyAt = DateTime.now().millisecondsSinceEpoch;
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos ${grouped ? 'join' : 'leave'} failed: $e');
      return false;
    } finally {
      client.close();
    }
  }

  void _publish(Map<String, String> transport, Map<String, String> position) {
    Map<String, Object?>? read({required bool sawPlayback}) => snapshotFrom(
      transport: transport,
      position: position,
      host: _coordinator.host,
      shuffle: _shuffle,
      repeat: _repeat,
      volume: _volume,
      muted: _muted,
      sawPlayback: sawPlayback,
      station: _station,
      inQueue: _inQueue,
      appSession: _appSession,
      onBluetooth: _onBluetooth,
      transportActions: _actions,
      favorite: _item == null ? null : _favoriteId != null,
      showInputs: showInputs,
      showBluetooth: showBluetooth,
    );
    var snap = read(sawPlayback: _sawPlayback);
    _playing = snap?['playing'] == true;
    if (_playing) _sawPlayback = true;
    queueEmpty = snap == null;
    // A stopped speaker's track or station before anything played here,
    // as after an app restart: a play starts it, so it is reported as
    // held. Held, it brings up no card and no view, and a dashboard's
    // player card shows it with its controls.
    if (snap == null && !_sawPlayback) {
      final held = read(sawPlayback: true);
      if (held != null) snap = {...held, 'held': true};
    }
    if (snap != null) _preferPublicArt(snap);
    // A poll that changed nothing stays quiet: the surfaces extrapolate
    // the position from the last report, and a fresh map every second
    // would rebuild the whole view (blur and all) under a finger. What
    // gets through: a new track, a state flip, a level change, and the
    // position when it has drifted from the extrapolation or the last
    // report is getting old.
    if (!_differs(_snapshot, snap)) return;
    _emit(snap);
  }

  /// The station the speaker plays and whether it plays from its queue
  /// or from an app's session, read from its media info for the track
  /// URI in [_mediaFor], and the item My Sonos would hold for it with
  /// the favorite's id when it does.
  SonosStation? _station;
  bool _inQueue = true;
  bool _appSession = false;

  /// Whether the media the speaker was given is its Bluetooth input.
  bool _onBluetooth = false;
  String _mediaFor = '';
  _FavoriteItem? _item;

  /// What the speaker allows on media that plays outside its queue and
  /// outside an app's session: null when it plays from either or did not
  /// answer.
  Set<String>? _actions;

  /// Ask the speaker what it allows on a station, which may or may not
  /// take skips (#1745).
  Future<void> _readActions(SonosClient co) async {
    if (_inQueue || _appSession || _mediaFor.isEmpty) return;
    try {
      _actions = await co.transportActions();
    } catch (_) {
      // No answer: the skips stay hidden.
      _actions = null;
    }
  }

  String? _favoriteId;

  /// Look the playing item up in My Sonos.
  Future<void> _readFavorite(SonosClient co) async {
    final item = _item;
    if (item == null || item.uri.isEmpty) {
      _favoriteId = null;
      return;
    }
    final favorites = await co.browseFavorites();
    _favoriteId = favorites
        .where((f) => sameItem(f['uri'] ?? '', item.uri))
        .map((f) => f['id'] ?? '')
        .where((id) => id.isNotEmpty)
        .firstOrNull;
  }

  /// Whether two Sonos resource URIs name the same item: the resource
  /// itself and the service (sid), the session and flag parameters
  /// aside, which the household rewrites between a favorite and a play.
  @visibleForTesting
  static bool sameItem(String a, String b) {
    String key(String uri) {
      final q = uri.indexOf('?');
      final path = (q < 0 ? uri : uri.substring(0, q)).toLowerCase();
      final sid = RegExp(r'[?&]sid=(\d+)').firstMatch(uri)?.group(1) ?? '';
      return '$path|$sid';
    }

    return a.isNotEmpty && key(a) == key(b);
  }

  /// My Sonos is the household's own library, and it cannot keep an
  /// app's session, so the heart leaves the view for one.
  @override
  bool get hasFavorites => !_appSession;

  /// Put the playing item in My Sonos or take it out, and republish
  /// with the heart as the household now has it.
  @override
  Future<bool> setFavorite(bool on) async {
    final item = _item;
    if (item == null || item.uri.isEmpty) return false;
    try {
      final co = _coordinator;
      if (on) {
        if (_favoriteId == null) {
          final snap = _snapshot ?? const <String, Object?>{};
          final meta = SonosClient.parseDidlItems(item.metadata).firstOrNull;
          await co.addFavorite(
            title: meta?['title'] ?? '${snap['album'] ?? snap['title'] ?? ''}',
            uri: item.uri,
            metadata: item.metadata,
            art: meta?['art'] ?? '',
            description: serviceName(item.uri),
          );
        }
      } else if (_favoriteId != null) {
        await co.removeFavorite(_favoriteId!);
      }
      await _readFavorite(co);
      final current = _snapshot;
      if (current != null) _emit({...current, 'favorite': _favoriteId != null});
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos favorite failed: $e');
      return false;
    }
  }

  /// The input a Sonos resource URI stands for, when it is one: the home
  /// theater input of a soundbar (HDMI ARC, optical), or a line-in. Null
  /// for anything that is music. Home Assistant passes the same URI on as
  /// a Sonos entity's media_content_id.
  static String? inputOf(String uri) {
    if (uri.startsWith('x-sonos-htastream:')) return 'TV';
    if (uri.startsWith('x-rincon-stream:')) return 'Line-in';
    return null;
  }

  /// Whether a Sonos resource URI is the speaker's Bluetooth input, as in
  /// `x-sonos-vli:RINCON_1:3,bluetooth:...`. It is a virtual line-in like
  /// an app's session, named for what feeds it after the comma.
  static bool bluetooth(String uri) => _bluetoothUri.hasMatch(uri);

  static final _bluetoothUri = RegExp(r'^x-sonos-vli:[^,]*,bluetooth(:|$)');

  /// Whether a Sonos resource URI is an app's session on the speaker:
  /// Spotify Connect or AirPlay, which the speaker plays as a virtual
  /// line-in. The app keeps the queue, and the speaker passes next and
  /// previous on to it.
  @visibleForTesting
  static bool appSession(String uri) => uri.startsWith('x-sonos-vli:');

  /// The service a Sonos resource URI plays from, as My Sonos names it
  /// under a favorite.
  @visibleForTesting
  static String serviceName(String uri) {
    final scheme = uri.split(':').first;
    return switch (scheme) {
      'x-sonosapi-radio' => 'Sonos Radio',
      'x-sonosapi-stream' => 'TuneIn',
      'x-sonos-spotify' => 'Spotify',
      'x-sonos-http' when uri.contains('DZR') => 'Deezer',
      'x-sonosapi-hls' => 'Apple Music',
      _ => '',
    };
  }

  /// A metadata field as it may be shown: trimmed, and empty when it is
  /// the stream's plumbing rather than words (a stream file name with its
  /// query string, an ad tag, a ZPSTR placeholder).
  @visibleForTesting
  static String displayText(String? raw) {
    final text = (raw ?? '').trim();
    return text.isEmpty || _streamPlumbing(text) ? '' : text;
  }

  /// The fields of a stream's song text in the tagged shape some services
  /// send, as "BR P|TYPE=SNG|TITLE Song|ARTIST Artist|ALBUM Album": each
  /// tag by its name. Null when the text is not in that shape.
  @visibleForTesting
  static Map<String, String>? streamTags(String text) {
    final parts = text.split('|');
    if (!parts.any((p) => p.trim().startsWith('TYPE='))) return null;
    final tags = <String, String>{};
    for (final part in parts) {
      final p = part.trim();
      final eq = p.indexOf('=');
      final space = p.indexOf(' ');
      final cut = eq > 0 && (space < 0 || eq < space) ? eq : space;
      if (cut <= 0) {
        if (p.isNotEmpty) tags[p] = '';
        continue;
      }
      tags[p.substring(0, cut)] = p.substring(cut + 1).trim();
    }
    return tags;
  }

  /// The station in a GetMediaInfo answer: the name and logo of the item
  /// the speaker was given to play, the logo made absolute on the
  /// speaker when it is a path. Null when the item carries neither.
  @visibleForTesting
  static SonosStation? stationFrom(Map<String, String> media, String host) {
    final item = SonosClient.parseDidlItems(
      media['CurrentURIMetaData'] ?? '',
    ).firstOrNull;
    if (item == null) return null;
    final name = item['title'] ?? '';
    final art = item['art'] ?? '';
    if (name.isEmpty && art.isEmpty) return null;
    return SonosStation(
      name: name,
      art: art.isEmpty
          ? null
          : art.startsWith('http')
          ? art
          : 'http://$host:${SonosClient.port}${art.startsWith('/') ? '' : '/'}$art',
    );
  }

  /// Swap the speaker's art proxy for the service's own image where one
  /// is known, or start finding it, after which the next poll picks it
  /// up (or this one is re-emitted when the answer lands).
  void _preferPublicArt(Map<String, Object?> snap) {
    final art = '${snap['artworkUrl'] ?? ''}';
    final uri = '${snap['trackUri'] ?? ''}';
    if (!art.contains('/getaa?') || uri.isEmpty) return;
    final lookup = publicArtLookup(uri);
    if (lookup == null) return;
    if (_artCache.containsKey(uri)) {
      final found = _artCache[uri];
      if (found != null) snap['artworkUrl'] = found;
      return;
    }
    final hold = _artHoldUntil;
    if (hold != null) {
      if (DateTime.now().isBefore(hold)) return;
      _artHoldUntil = null;
      _artMisses = 0;
    }
    if (!_artPending.add(uri)) return;
    unawaited(
      fetchPublicArt(lookup).then((found) {
        _artPending.remove(uri);
        if (found == null) {
          if (++_artMisses >= _artMissLimit) {
            _artHoldUntil = DateTime.now().add(_artHold);
            log.info(_name, 'public artwork out of reach; using the speaker');
          }
          // Not cached: the next look may be after the hold, with the
          // network back.
          return;
        }
        _artMisses = 0;
        if (_artCache.length > 200) _artCache.clear();
        _artCache[uri] = found;
        final current = _snapshot;
        if (current != null && current['trackUri'] == uri) {
          _emit({...current, 'artworkUrl': found});
        }
      }),
    );
  }

  /// The service and track id behind a Sonos track URI, for the services
  /// with a public cover lookup: Spotify (`x-sonos-spotify:spotify:track:id`)
  /// and Deezer (`dzrs.trk.id` inside a Sonos HTTP URI). Null otherwise.
  @visibleForTesting
  static (String service, String id)? publicArtLookup(String trackUri) {
    final decoded = Uri.decodeFull(Uri.decodeFull(trackUri));
    final spotify = RegExp(r'spotify:track:([A-Za-z0-9]+)').firstMatch(decoded);
    if (spotify != null) return ('spotify', spotify[1]!);
    final deezer = RegExp(r'dzrs\.trk\.(\d+)').firstMatch(decoded);
    if (deezer != null) return ('deezer', deezer[1]!);
    return null;
  }

  /// The cover's public URL for [lookup], or null when the service does
  /// not answer. Spotify's oEmbed hands back a 300 pixel thumbnail whose
  /// id names the size; the same id with the 640 marker is the full
  /// cover.
  static Future<String?> fetchPublicArt((String, String) lookup) async {
    final (service, id) = lookup;
    final url = switch (service) {
      'spotify' => 'https://open.spotify.com/oembed?url=spotify%3Atrack%3A$id',
      'deezer' => 'https://api.deezer.com/track/$id',
      _ => null,
    };
    if (url == null) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) return null;
      final body = jsonDecode(await response.transform(utf8.decoder).join());
      if (body is! Map) return null;
      if (service == 'spotify') {
        final thumb = '${body['thumbnail_url'] ?? ''}';
        if (thumb.isEmpty) return null;
        return thumb.replaceFirst('ab67616d00001e02', 'ab67616d0000b273');
      }
      final album = body['album'];
      if (album is! Map) return null;
      final cover = '${album['cover_xl'] ?? album['cover_big'] ?? ''}';
      return cover.isEmpty ? null : cover;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static const _stable = [
    'title',
    'artist',
    'album',
    'artworkUrl',
    'playing',
    'shuffle',
    'volume',
    'muted',
    'durationMs',
    'trackNumber',
    'stream',
    'favorite',
    'held',
  ];

  static bool _differs(Map<String, Object?>? old, Map<String, Object?>? now) {
    if (old == null || now == null) return old != now;
    for (final k in _stable) {
      if (old[k] != now[k]) return true;
    }
    // A station that runs out of skips drops next while the song plays.
    if ('${old['supportedCommands']}' != '${now['supportedCommands']}') {
      return true;
    }
    final oldPos = (old['positionMs'] as num?)?.toInt() ?? 0;
    final oldAt = (old['receivedAt'] as num?)?.toInt() ?? 0;
    final newPos = (now['positionMs'] as num?)?.toInt() ?? 0;
    final newAt = (now['receivedAt'] as num?)?.toInt() ?? 0;
    final elapsed = newAt - oldAt;
    if (elapsed > 10000) return true;
    final expected = now['playing'] == true ? oldPos + elapsed : oldPos;
    return (newPos - expected).abs() > 1500;
  }

  /// The Now Playing map for a transport and position answer: null with
  /// nothing to show. Playing and paused always show; a stopped speaker
  /// that still holds its last track shows only after playback was seen
  /// (or a reveal), so a stale track does not conjure a card at startup.
  @visibleForTesting
  static Map<String, Object?>? snapshotFrom({
    required Map<String, String> transport,
    required Map<String, String> position,
    required String host,
    bool shuffle = false,
    String repeat = 'off',
    int? volume,
    bool? muted,
    bool sawPlayback = false,
    SonosStation? station,
    bool inQueue = true,
    bool appSession = false,
    bool onBluetooth = false,
    Set<String>? transportActions,
    bool? favorite,
    bool showInputs = false,
    bool showBluetooth = true,
  }) {
    final state = transport['CurrentTransportState'] ?? '';
    final playing = state == 'PLAYING' || state == 'TRANSITIONING';
    final paused = state == 'PAUSED_PLAYBACK';
    if (!playing && !paused && !sawPlayback) return null;
    // A TV or line-in input: nothing to show but the input's name, and
    // by default not even that, so a soundbar under a television does
    // not hold the screensaver off with its own serial as the title.
    final input = inputOf(position['TrackURI'] ?? '');
    if (input != null) {
      if (!showInputs) return null;
      return {
        'trackUri': (position['TrackURI'] ?? '').trim(),
        'title': input,
        'positionMs': 0,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'playing': playing,
        'shuffle': false,
        'repeat': 'off',
        'trackNumber': 0,
        'stream': true,
        'supportedCommands': ['play', 'pause', 'stop', 'volume'],
        'volume': ?volume,
        'muted': ?muted,
      };
    }
    // The Bluetooth input, when it is not to show: idle like an input.
    // Named by the media the speaker was given or by the track itself.
    if (!showBluetooth &&
        (onBluetooth || bluetooth((position['TrackURI'] ?? '').trim()))) {
      return null;
    }
    final items = SonosClient.parseDidlItems(position['TrackMetaData'] ?? '');
    final item = items.isEmpty ? const <String, String>{} : items.first;
    // A radio stream names the station in the title and the song, when
    // the station sends one, in its own field. Any of them can carry the
    // stream's plumbing instead of words, and that is not shown.
    final stream = displayText(item['streamContent']);
    final isStream =
        (item['class'] ?? '').contains('audioBroadcast') ||
        (position['TrackDuration'] ?? '') == 'NOT_IMPLEMENTED';
    var title = displayText(item['title']);
    var artist = displayText(item['artist']);
    var album = displayText(item['album']);
    // The station's own name, over a track title that is the stream's
    // file name or nothing at all; failing that, the service the stream
    // plays from, so a station with no words at all still shows.
    if (title.isEmpty) title = (station?.name ?? '').trim();
    if (title.isEmpty && isStream) {
      final service = serviceName(position['TrackURI'] ?? '');
      title = service.isEmpty ? 'Radio' : service;
    }
    if (stream.isNotEmpty) {
      // SiriusXM and Apple Music radio tag each field (#1728). Otherwise
      // "Artist - Title" is the common shape and anything else is the title.
      final tags = streamTags(stream);
      final dash = tags == null ? stream.indexOf(' - ') : -1;
      final song = tags != null
          ? displayText(tags['TITLE'])
          : dash > 0
          ? displayText(stream.substring(dash + 3))
          : stream;
      if (song.isNotEmpty) {
        final record = displayText(tags?['ALBUM']);
        // A station that idents itself between songs is named once.
        album = record.isNotEmpty
            ? record
            : song == title
            ? ''
            : title;
        artist = tags != null
            ? displayText(tags['ARTIST'])
            : dash > 0
            ? displayText(stream.substring(0, dash))
            : '';
        title = song;
      }
    }
    if (title.isEmpty) return null;
    final duration = parseUpnpTime(position['TrackDuration'] ?? '');
    final elapsed = parseUpnpTime(position['RelTime'] ?? '');
    final durationMs = duration?.inMilliseconds ?? 0;
    final art = item['art'] ?? station?.art ?? '';
    final tracks = int.tryParse(position['Track'] ?? '') ?? 0;
    final trackUri = (position['TrackURI'] ?? '').trim();
    final skips = !isStream && (inQueue || appSession);
    return {
      if (trackUri.isNotEmpty) 'trackUri': trackUri,
      'title': title,
      if (artist.isNotEmpty) 'artist': artist,
      if (album.isNotEmpty) 'album': album,
      if (durationMs > 0) 'durationMs': durationMs,
      'positionMs': elapsed?.inMilliseconds ?? 0,
      'receivedAt': DateTime.now().millisecondsSinceEpoch,
      'playing': playing,
      'shuffle': shuffle,
      'repeat': repeat,
      'favorite': ?favorite,
      'trackNumber': tracks,
      'stream': isStream,
      // A stream that times its songs keeps its position and its lyrics.
      if (isStream && durationMs == 0) 'mediaType': 'radio',
      'supportedCommands': [
        'play',
        'pause',
        'stop',
        // A stream has nothing to skip to. Anything else played outside
        // the speaker's queue skips only when an app plays its own queue
        // through the speaker, or when the speaker says the station takes
        // a skip (a Spotify station does, Sonos Radio's Hit List does not).
        if (skips || (transportActions?.contains('Next') ?? false)) 'next',
        if (skips || (transportActions?.contains('Previous') ?? false))
          'previous',
        if (durationMs > 0) 'seek',
        'shuffle',
        'repeat',
        'volume',
      ],
      'volume': ?volume,
      'muted': ?muted,
      if (art.isNotEmpty)
        'artworkUrl': art.startsWith('http')
            ? art
            : 'http://$host:${SonosClient.port}${art.startsWith('/') ? '' : '/'}$art',
    };
  }

  @override
  Future<bool> control(String command) async {
    try {
      final co = _coordinator;
      switch (command) {
        case 'play':
          await co.play();
        case 'pause':
          try {
            await co.pause();
          } on SonosError catch (e) {
            // A radio stream has no pause; Sonos itself stops instead.
            if (e.code != 701) rethrow;
            await co.stop();
          }
        case 'stop':
          await co.stop();
        case 'next':
          await co.next();
        case 'previous':
          await co.previous();
        default:
          return false;
      }
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos $command failed: $e');
      return false;
    }
  }

  /// The repeat behind a Sonos play mode: 'one', 'all' or 'off'. The
  /// plain SHUFFLE mode repeats all; SHUFFLE_NOREPEAT does not.
  @visibleForTesting
  static String repeatOfMode(String mode) {
    if (mode.contains('REPEAT_ONE')) return 'one';
    if (mode == 'REPEAT_ALL' || mode == 'SHUFFLE') return 'all';
    return 'off';
  }

  /// The Sonos play mode for a shuffle and repeat pair.
  @visibleForTesting
  static String modeFor({required bool shuffle, required String repeat}) =>
      switch ((shuffle, repeat)) {
        (true, 'one') => 'SHUFFLE_REPEAT_ONE',
        (true, 'all') => 'SHUFFLE',
        (true, _) => 'SHUFFLE_NOREPEAT',
        (false, 'one') => 'REPEAT_ONE',
        (false, 'all') => 'REPEAT_ALL',
        (false, _) => 'NORMAL',
      };

  @override
  Future<bool> setShuffle(bool on) async {
    try {
      final co = _coordinator;
      final settings = await co.transportSettings();
      final repeat = repeatOfMode(settings['PlayMode'] ?? 'NORMAL');
      await co.setPlayMode(modeFor(shuffle: on, repeat: repeat));
      _shuffle = on;
      _repeat = repeat;
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos shuffle failed: $e');
      return false;
    }
  }

  @override
  Future<bool> setRepeat(String mode) async {
    try {
      final co = _coordinator;
      final settings = await co.transportSettings();
      final shuffle = (settings['PlayMode'] ?? '').contains('SHUFFLE');
      await co.setPlayMode(modeFor(shuffle: shuffle, repeat: mode));
      _shuffle = shuffle;
      _repeat = mode;
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos repeat failed: $e');
      return false;
    }
  }

  @override
  Future<bool> seek(int positionMs) async {
    try {
      await _coordinator.seekTime(Duration(milliseconds: positionMs));
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos seek failed: $e');
      return false;
    }
  }

  /// The rooms a voice turn lowers, id to host, as of the last topology
  /// read: the whole group with [groupVolume] on, this room otherwise.
  Map<String, String> get _duckingRooms => _grouped && groupVolume
      ? {for (final member in _group!.members) member.uuid: member.host}
      : {uuid: host};

  /// The ids of the rooms a voice turn lowers.
  Set<String> get duckingRooms => _duckingRooms.keys.toSet();

  /// Capture each affected room before ducking. Restoring a group slider
  /// after rounding its rooms down to zero would lose their balance.
  /// Each room can be asked for its level again: the volume here is
  /// polled too seldom to show one set during a voice turn.
  ///
  /// The rooms in [skip], by id, are left out: another kiosk lowers them
  /// for the same voice turn, and a level read here would be the lowered
  /// one (issue #1835).
  Future<List<DuckingVolume>?> captureDuckingVolumes({
    Set<String> skip = const {},
  }) async {
    if (groupVolume) await _refreshTopology();
    final rooms = _duckingRooms;
    final hosts = {
      for (final room in rooms.entries)
        if (!skip.contains(room.key)) room.value,
    };
    return Future.wait([
      for (final address in hosts)
        () async {
          Future<int?> read() async {
            final client = clientFactory(address);
            try {
              return await client.volume();
            } finally {
              client.close();
            }
          }

          final level = await read();
          if (level == null) throw StateError('Sonos room volume unavailable');
          return DuckingVolume(level, (percent) async {
            final client = clientFactory(address);
            try {
              await client.setVolume(percent);
              return true;
            } finally {
              client.close();
            }
          }, read: read);
        }(),
    ]);
  }

  /// The room's own volume or the group's when the room plays in one.
  /// A group write scales the rooms by the ratio of the last snapshot,
  /// so one is taken first: the rooms keep the balance they have now,
  /// not the one they had at the last group write.
  @override
  Future<bool> setVolume(int percent) async {
    try {
      if (_grouped && groupVolume) {
        final co = _coordinator;
        await co.snapshotGroupVolume();
        await co.setGroupVolume(percent);
      } else {
        await _room.setVolume(percent);
      }
      _volume = percent;
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos volume failed: $e');
      return false;
    }
  }

  /// Mute the room, or the group while the room plays in one.
  @override
  Future<bool> setMute(bool muted) async {
    try {
      if (_grouped && groupVolume) {
        await _coordinator.setGroupMute(muted);
      } else {
        await _room.setMute(muted);
      }
      _muted = muted;
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos mute failed: $e');
      return false;
    }
  }

  /// The group's queue, the playing item flagged by the transport's
  /// track number. A station, a line-in or an app's session plays
  /// outside the queue, and the panel shows that as nothing queued.
  @override
  Future<RemoteQueue?> fetchQueue() async {
    try {
      final co = _coordinator;
      final media = await co.mediaInfo();
      final inQueue = (media['CurrentURI'] ?? '').startsWith('x-rincon-queue:');
      // A station, a line-in or an app's session plays outside the
      // queue: the queue the speaker still holds is not what is
      // playing, so the panel says nothing is queued.
      if (!inQueue) return const RemoteQueue(items: [], upNext: 0);
      final (items, total) = await co.browseQueue();
      final current = _snapshot?['trackNumber'] as int? ?? 0;
      final rows = [
        for (final (i, it) in items.indexed)
          {
            'index': i,
            'id': '${i + 1}',
            'title': it['title'] ?? '',
            'artist': it['artist'] ?? '',
            'durationMs': ?parseUpnpTime(it['duration'] ?? '')?.inMilliseconds,
            'current': current == i + 1,
            'played': current > 0 && i + 1 < current,
            // The row's thumbnail: the service's own image where the
            // cover lookup has found it for this track, else the
            // speaker's art proxy, which the panel fetches on a short
            // leash since it can hang on an image it cannot reach.
            'artworkUrl': ?_queueArt(it, co.host),
          },
      ];
      return RemoteQueue(
        items: rows,
        upNext: current > 0 ? (total - current).clamp(0, total) : total,
      );
    } catch (e) {
      log.warn(_name, 'Sonos queue failed: $e');
      return null;
    }
  }

  String? _queueArt(Map<String, String> item, String host) {
    final uri = item['uri'] ?? '';
    final found = uri.isEmpty ? null : _artCache[uri];
    if (found != null) return found;
    final art = item['art'] ?? '';
    if (art.isEmpty) return null;
    return art.startsWith('http')
        ? art
        : 'http://$host:${SonosClient.port}${art.startsWith('/') ? '' : '/'}$art';
  }

  /// Jump the queue to the row [id], its 1-based track number. A speaker
  /// playing something else first switches back to its queue.
  @override
  Future<bool> playQueueItem(String id) async {
    final track = int.tryParse(id);
    if (track == null || track < 1) return false;
    try {
      final co = _coordinator;
      final media = await co.mediaInfo();
      if (!(media['CurrentURI'] ?? '').startsWith('x-rincon-queue:')) {
        await co.playQueue(_group?.leader.uuid ?? uuid);
      }
      await co.seekTrack(track);
      await co.play();
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos queue jump failed: $e');
      return false;
    }
  }

  /// Take the 1-based queue track [id] out of the queue.
  Future<bool> removeQueueTrack(String id) => _editQueue(
    'remove',
    (co) => co.call(SonosClient.avTransport, 'RemoveTrackFromQueue', {
      'InstanceID': '0',
      'ObjectID': 'Q:0/$id',
      'UpdateID': '0',
    }),
  );

  /// Move queue track [from] to position [to], both 1-based.
  Future<bool> moveQueueTrack(int from, int to) => _editQueue(
    'move',
    (co) => co.call(SonosClient.avTransport, 'ReorderTracksInQueue', {
      'InstanceID': '0',
      'StartingIndex': '$from',
      'NumberOfTracks': '1',
      // Sonos inserts before the given track, counted before the move.
      'InsertBefore': '${to > from ? to + 1 : to}',
      'UpdateID': '0',
    }),
  );

  Future<bool> clearQueueTracks() => _editQueue(
    'clear',
    (co) => co.call(SonosClient.avTransport, 'RemoveAllTracksFromQueue', {
      'InstanceID': '0',
    }),
  );

  Future<bool> _editQueue(
    String what,
    Future<Object?> Function(SonosClient co) edit,
  ) async {
    try {
      await edit(_coordinator);
      unawaited(_poll());
      return true;
    } catch (e) {
      log.warn(_name, 'Sonos queue $what failed: $e');
      return false;
    }
  }

  void _emit(Map<String, Object?>? snapshot) {
    _snapshot = snapshot;
    if (_running) onSnapshot(snapshot);
  }
}

/// Whether a metadata field is the stream's plumbing rather than words
/// for a person (issue #560): a URL, the file the station serves with its
/// query string and all ("LOS40.mp3?DIST=TuneIn&TGT=TuneIn..."), an ad
/// insertion session tag sent as the song ("...aw_0_1st.playerid=tunein&
/// amsparams=playerid:tunein;skey:..."), or the speaker's own placeholder
/// (ZPSTR_CONNECTING, ZPSTR_BUFFERING) while a stream starts.
bool _streamPlumbing(String text) {
  if (text.startsWith('ZPSTR_') || text.contains('://')) return true;
  final lower = text.toLowerCase();
  if (_adTags.any(lower.contains)) return true;
  // Words have spaces. Without any, a file extension (followed by a query
  // string or nothing) or a query string's own "a=b&c=d" shape is a name
  // no station meant anyone to read. A lone "=" stays: E=MC2 is a song.
  if (text.contains(RegExp(r'\s'))) return false;
  if (RegExp(r'\.[A-Za-z0-9]{2,4}(\?|$)').hasMatch(text)) return true;
  return text.contains('=') && (text.contains('&') || text.contains('?'));
}

const _adTags = ['playerid=', 'amsparams=', 'samparams=', 'aw_0_1st', 'skey:'];

/// The station a Sonos was given to play: its name and its logo, from the
/// speaker's media info.
class SonosStation {
  const SonosStation({required this.name, required this.art});

  final String name;
  final String? art;
}

/// The playing item as My Sonos would keep it: its resource URI and the
/// metadata document the speaker plays it from.
class _FavoriteItem {
  const _FavoriteItem({required this.uri, required this.metadata});

  final String uri;
  final String metadata;
}
