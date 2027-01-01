import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random, max;
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart'
    show Uint8List, ValueNotifier, mapEquals, setEquals, visibleForTesting;
import 'package:flutter/services.dart';

import '../../core/certificate_log.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/logging.dart';
import '../../core/manager.dart';
import '../airplay/airplay_manager.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../analytics/usage_counters.dart';
import 'airplay_player.dart';
import 'plugin_player.dart';
import '../plugins/plugin_players.dart';
import 'ha_remote_player.dart';
import 'artwork_cache.dart';
import 'queue_artwork_cache.dart';
import 'lrclib.dart';
import 'lyrics.dart';
import 'ma_remote_player.dart';
import 'music_assistant_api.dart';
import 'player_handoff.dart';
import 'remote_player.dart';
import 'session_player.dart';
import 'sonos_client.dart';
import 'sonos_player.dart';
import 'svg_artwork.dart';
import 'visualizer_manager.dart' show MusicOrigin;
import 'volume_ducker.dart';

/// The device as a synchronized Sendspin audio player.
///
/// The actual player — WebSocket protocol, clock sync, decoders, the
/// timing-critical AudioTrack pipeline — lives in Kotlin (SendspinBridge and
/// the sendspin/ package): audio scheduling at millisecond precision has no
/// business crossing a platform channel per chunk. This manager owns the
/// lifecycle (settings in, state out) and translates player activity into
/// the same app-wide events every other feature speaks:
///
///  - [VoiceInteractionChanged] (reason 'media') announces local playback.
///    Screensavers allow music to keep playing behind the configured view.
///  - Status/discovery commands for the settings surfaces.
class SendspinManager extends Manager {
  SendspinManager(super.bus, super.commands, super.log, this._settings);

  final SettingsManager _settings;

  static const _channel = MethodChannel('kiosk_satellite/sendspin');

  @override
  String get name => 'sendspin';

  Timer? _restartDebounce;

  /// A setting the client was started with changed since the debounced
  /// sync last ran.
  bool _restartPending = false;

  /// Serialises start/stop so a settings burst cannot interleave two
  /// client lifecycles.
  Future<void> _transition = Future.value();

  bool _running = false;
  bool _playing = false;
  Map<String, Object?> _status = const {};

  /// What Music Assistant knows this device as: the id of the player that
  /// stands for it there and the server's identity. Resolved after the
  /// player connects.
  Map<String, Object?> _maIdentity = const {};
  String _maIdentityKey = '';
  int _maIdentityRun = 0;
  String _playerSent = '';

  /// Cached Music Assistant player id discovered for this device via
  /// `players/all` even while the local Sendspin session is offline.
  String _knownOwnMaPlayerId = '';

  /// The Music Assistant player id resolved for this device, or empty when
  /// not resolved yet.
  String get resolvedOwnMaPlayerId {
    final resolved = '${_maIdentity['playerId'] ?? ''}'.trim();
    if (resolved.isNotEmpty) return resolved;
    return _knownOwnMaPlayerId;
  }

  /// The Music Assistant player id for this device when resolved, falling back
  /// to the Sendspin client id before resolution or on older servers.
  String get _localMaPlayerId {
    final resolved = resolvedOwnMaPlayerId;
    if (resolved.isNotEmpty) return resolved;
    return _settings.get(defs.sendspinClientId).trim();
  }

  /// Whether this device's own Sendspin player is playing, whichever player
  /// the Now Playing surfaces follow. The status lights read it.
  final localPlaying = ValueNotifier<bool>(false);

  /// Live now-playing snapshot for the floating player overlay: the merged
  /// status plus 'playing' and 'receivedAt' (epoch ms of the last metadata
  /// update, for on-screen position extrapolation). Null when idle.
  final nowPlaying = ValueNotifier<Map<String, Object?>?>(null);

  /// The track the player holds while connected, playing or not: the one
  /// a play would start, as the Overview names it. Set even before
  /// anything played this session, when [nowPlaying] stays empty so no
  /// card or view comes up by itself. A dashboard's player card shows it.
  final queued = ValueNotifier<Map<String, Object?>?>(null);

  /// Whether the full-screen Now Playing view has something to show: the
  /// track is playing, or paused under the view's media controls and
  /// still inside the paused hold. The screensaver slot renders the view
  /// on this, never on the raw playing flag.
  final fullscreenActive = ValueNotifier<bool>(false);

  /// How the Now Playing view is drawn, published by the view after each
  /// frame that changes it and cleared when it goes. Plugins read it
  /// through navigation.view (issue #1893).
  final fullscreenLayout = ValueNotifier<NowPlayingLayout?>(null);

  /// The Now Playing view's queue panel: the items from the playing one
  /// on, fetched while sendspin.fullscreen_queue is on. The panel takes
  /// the lyrics' place while it is.
  final queueItems = ValueNotifier<List<Map<String, Object?>>>(const []);

  /// How many items follow the playing one, from the server's own count:
  /// the number beside the panel's Up next heading.
  final queueUpNext = ValueNotifier<int>(0);

  /// Whether the queue panel is on: the persisted setting behind the
  /// view's queue button, for a source that has a queue to show. A
  /// followed player without one leaves the slot to the lyrics and the
  /// setting waits for a source that can use it.
  bool get queueOpen =>
      _settings.get(defs.sendspinFullscreenQueue) && queueAvailable;

  /// What reads [queueItems] besides the Now Playing view's panel, such
  /// as a native dashboard card that lists the queue.
  final _queueHolders = <Object>{};

  /// Whether to keep [queueItems] fetched: for the panel, or while
  /// something holds it.
  bool get _queueWanted =>
      queueOpen || (_queueHolders.isNotEmpty && queueAvailable);

  /// Keeps the queue fetched for [holder] until [releaseQueue], with the
  /// panel off.
  void holdQueue(Object holder) {
    final first = _queueHolders.isEmpty;
    _queueHolders.add(holder);
    if (first && !queueOpen && queueAvailable) unawaited(refreshQueue());
  }

  void releaseQueue(Object holder) {
    if (!_queueHolders.remove(holder)) return;
    if (_queueHolders.isEmpty && !queueOpen) queueItems.value = const [];
  }

  /// The queue as it is now: the kept one while the panel or a holder
  /// keeps it fetched, else fetched once and not kept.
  Future<({List<Map<String, Object?>> items, int upNext})> readQueue() async {
    if (!queueAvailable) {
      return (items: const <Map<String, Object?>>[], upNext: 0);
    }
    if (!_queueWanted) {
      await refreshQueue();
      final read = (items: queueItems.value, upNext: queueUpNext.value);
      if (!_queueWanted) queueItems.value = const [];
      return read;
    }
    return (items: queueItems.value, upNext: queueUpNext.value);
  }

  String _queueId = '';

  /// Whether the playing track is a favorite in Music Assistant: null
  /// while unknown (no server configured, nothing playing, or the lookup
  /// still out). The Now Playing view's heart reads and flips it.
  final favorite = ValueNotifier<bool?>(null);

  /// The Music Assistant item behind [favorite]: uri, media_type,
  /// item_id and provider, what the add and remove commands need.
  Map<String, Object?>? _favoriteItem;

  /// The track the favorite and queue lookups belong to, so an answer
  /// arriving after the song changed is dropped.
  String _trackKey = '';

  /// True from a lyrics lookup starting to its answer: the view holds
  /// its panel layout through it rather than dropping to the plain look
  /// for the beat the fetch takes.
  final lyricsPending = ValueNotifier<bool>(false);

  /// The local player's queue, watched over the Music Assistant socket:
  /// the Sendspin server pushes no controller state when the queue is
  /// shuffled or edited from elsewhere, so shuffle and the queue panel
  /// would otherwise only catch up at the next track. The same follower
  /// class as the remote player's, pointed at this device's own player,
  /// Its snapshots also supply chapter metadata for the audible book.
  MaRemotePlayer? _watcher;
  String _watcherKey = '';
  String _watchSig = '';
  Map<String, Object?>? _localQueueSnapshot;

  /// The Sendspin controller commands kept off the local player's
  /// controls, the engine's included (see [withheldCommands]).
  Set<String> _withheld = const {};

  /// Each Sendspin controller command and what the watcher's snapshot
  /// calls the ability it needs.
  static const _commandAbility = {
    'play': 'play',
    'pause': 'pause',
    'stop': 'stop',
    'next': 'next',
    'previous': 'previous',
    'seek': 'seek',
    'seek_relative': 'seek',
    'repeat_off': 'repeat',
    'repeat_one': 'repeat',
    'repeat_all': 'repeat',
    'shuffle': 'shuffle',
    'unshuffle': 'shuffle',
  };

  /// The abilities Music Assistant's Sendspin controller applies to the
  /// queue alone.
  static const _queueAbilities = {'seek', 'repeat', 'shuffle'};

  /// The Sendspin controller commands to keep off the local player's
  /// controls. Music Assistant advertises the same full set to every
  /// Sendspin controller whatever plays, so a source with no controls,
  /// like its AirPlay Receiver, showed buttons that only raised errors.
  /// The watcher's [snapshot] says what the source can do. Seek, repeat
  /// and shuffle act on a queue there, so they also go while the source
  /// plays without one ([queue] false). No snapshot withholds nothing and
  /// the server's list stands.
  @visibleForTesting
  static Set<String> withheldCommands(
    Map<String, Object?>? snapshot, {
    required bool queue,
  }) {
    final allowed = snapshot?['supportedCommands'];
    if (allowed is! List) return const {};
    return {
      for (final e in _commandAbility.entries)
        if (!allowed.contains(e.value) ||
            (!queue && _queueAbilities.contains(e.value)))
          e.key,
    };
  }

  /// [commands] without the withheld ones.
  List<Object?> _offered(Object? commands) => [
    if (commands is List)
      for (final c in commands)
        if (!_withheld.contains(c)) c,
  ];

  /// Work the withheld commands out again and tell the engine, which
  /// keeps them off the media session and refuses them.
  void _syncWithheld() {
    final watcher = _watcher;
    final next = _remote == null && watcher != null
        ? withheldCommands(_localQueueSnapshot, queue: watcher.hasQueue)
        : const <String>{};
    if (setEquals(next, _withheld)) return;
    _withheld = next;
    unawaited(_pushWithheld(next.toList()));
    // The card's list was cut by the last set. The engine's own list
    // brings back what this one gives back.
    final shown = nowPlaying.value;
    if (_remote == null && shown != null) {
      _setNowPlaying({
        ...shown,
        'supportedCommands': ?_status['supportedCommands'],
      });
    }
  }

  Future<void> _pushWithheld(List<String> commands) async {
    try {
      await _channel.invokeMethod<bool>('withholdCommands', {
        'commands': commands,
      });
    } catch (e) {
      log.warn(name, 'withholding commands failed: $e');
    }
  }

  /// When the local player last sent a seek or a previous, epoch ms: the
  /// re-base stands down for a moment after it.
  int _seekSentAt = 0;

  /// When the position was last taken from the server's queue time, epoch
  /// ms: for a while after it the engine's own position pushes are set
  /// aside, since the engine's extrapolation is what went wrong.
  int _maPositionAt = 0;

  /// Asks the watcher for the queue every few seconds while the local
  /// player plays: the server sends no time events of its own, and its
  /// queue's elapsed time is the one reading that matches the audio.
  Timer? _queuePoll;

  /// A track paused while the full-screen view is up, with its media
  /// controls, keeps the view, paused with its play button, for as long
  /// as the floating card keeps its paused look
  /// (sendspin.paused_hide_minutes): the person who pressed pause on that
  /// screen is not done with it. It ends when the view is dismissed, when
  /// playback resumes, and when the time runs out, and a pause landing
  /// while the view is not showing never arms it: otherwise a paused
  /// track owned the screensaver slot and the view kept coming back at
  /// every idle timeout.
  bool _pausedHold = false;

  /// Whether the Now Playing view is on screen, as the screensaver reports
  /// it. It can be up with "Now Playing" instead of the screensaver off
  /// when someone opened it.
  bool _viewOnScreen = false;
  Timer? _pausedHoldTimer;

  /// True while any non-media interaction (voice, announcement, timer) is
  /// in progress: the floating player hides and playback ducks.
  final voiceActive = ValueNotifier<bool>(false);

  /// The floating card's visibility override: null follows the
  /// `sendspin.show_player` setting, true is an explicit reveal (the menu
  /// entry or a gesture, which works even while that setting is off), false
  /// an explicit dismissal (a fling, the paused-hide timer, the menu's
  /// Hide). The overlay owns the transitions back to null — a dismissal
  /// ends when playback next starts, everything resets when the session
  /// ends; it lives here so the kiosk menu can read the card's state and
  /// flip it.
  final cardOverride = ValueNotifier<bool?>(null);

  /// Whether the floating card is on screen (ignoring the momentary hide
  /// during voice interactions): what the kiosk menu's show/hide entry
  /// keys its label and action on.
  bool get cardShown =>
      nowPlaying.value != null &&
      (cardOverride.value ?? _settings.get(defs.sendspinShowPlayer));
  final _voiceReasons = <String>{};
  VolumeDucker? _remoteDucker;
  Map<String, Object?>? _remoteVolumeSnapshot;

  /// On a companion screen, the [duckTargets] of the kiosk it shows. Set
  /// by the container.
  Set<String> Function()? companionDucks;
  final _retiringRemotes = <Future<void>>{};

  Timer? _idleGrace;

  /// Runs while a cleared queue waits to take the track off the card (see
  /// [_syncClearedDrop]). Shorter than the pause grace above, so a track
  /// that goes never shows as paused first.
  Timer? _clearedGrace;
  @visibleForTesting
  static Duration clearedGraceTime = const Duration(seconds: 2);

  /// The 'playing' flag as published to the UI. Lags reality through the
  /// grace window: at the instant playback stops, a pause and a track
  /// change are indistinguishable (both are a stream/end), so the UI keeps
  /// its playing look until the gap proves persistent.
  bool _uiPlaying = false;

  /// Whether any audio has played this session. Music Assistant reports a
  /// merely-stopped queue with its last track's metadata, which is
  /// indistinguishable from a pause; requiring a prior playing state keeps
  /// the boot sequence from conjuring a paused card out of stale metadata.
  bool _sawPlayback = false;

  /// The current track's synced lyrics, empty when there are none, the
  /// feature is off, or the lookup has not finished. The full-screen player
  /// follows it; nothing else does.
  final lyrics = ValueNotifier<List<LyricLine>>(const []);

  /// The track the lyrics in [lyrics] belong to, so a reply that arrives
  /// after the song has already changed can be discarded.
  String _lyricsKey = '';

  /// Whether the local player's queue is on a radio station. Kept through a
  /// title change the queue has not caught up with and through a gap in the
  /// watcher's connection, so lyrics do not flash up in between.
  bool _localRadio = false;

  /// When the song on screen came up, in epoch milliseconds.
  int _trackSince = 0;

  /// Whether a radio station plays. Only a source that says so counts: the
  /// local player needs the Music Assistant connection for it.
  bool get _onRadio => _remote == null
      ? _localRadio
      : nowPlaying.value?['mediaType'] == 'radio';

  /// When the station's current song came up, null off the radio. A station
  /// reports the time since it was tuned in, so this is the closest there
  /// is to a position in the song (discussion #2277).
  int? get radioSongSince => _onRadio ? _trackSince : null;

  /// Builds the Music Assistant client. Swapped in tests; production always
  /// hands back a real one.
  @visibleForTesting
  MusicAssistantApi Function({required String baseUrl, required String token})
  apiFactory = MusicAssistantApi.new;

  /// Builds the LRCLIB client. Swapped in tests so no lookup leaves the
  /// machine.
  @visibleForTesting
  LrclibApi Function() lrclibFactory = LrclibApi.new;

  /// Cover art bytes for a URL, accepting a bad TLS certificate only for
  /// the configured Sendspin server's host or the Music Assistant
  /// server's (its image proxy is self-signed, and a remote player's
  /// artwork comes from the Music Assistant address, which need not be
  /// the Sendspin one). The device's Now Playing surfaces and the remote
  /// admin's card load through here; a browser would refuse the proxy's
  /// certificate outright and show nothing. Injectable for tests.
  late Future<Uint8List?> Function(String url) artworkFetcher = fetchArtwork;

  final _covers = ArtworkCache();

  QueueArtworkCache queueArtworkCache = QueueArtworkCache();

  Future<Uint8List?> loadArtwork(String url) =>
      _covers.load(url, artworkFetcher);

  /// The local stream's cover URL, as the server's metadata names it.
  String _sessionArtUrl = '';

  /// Covers the server sends as bytes on the Sendspin artwork role. A
  /// kiosk on a VLAN without internet cannot load a radio stream's or a
  /// streaming service's cover from its own CDN, and a frame needs no
  /// download, so it comes first. The URL is the fallback for a track the
  /// server sends no frame for. One source per track: with a frame, the URL
  /// is never fetched, and the frame stays on the native side until shown.
  static const artworkFrameScheme = 'sendspin-artwork:';

  /// Frame numbers start over with each run, and the queue's thumbnail
  /// cache keeps what it draws on disk, so each key names its run too.
  static final _artRun = DateTime.now().millisecondsSinceEpoch.toRadixString(
    36,
  );

  /// The frame the native side holds, 0 when there is none.
  int _artFrameSeq = 0;

  /// The artwork URL that frame belongs to, null while it waits for its
  /// track: Music Assistant sends a track's frame just before its metadata.
  String? _artFrameFor;

  /// What the card shows for [_sessionArtUrl]: its frame, the URL itself,
  /// or the previous track's cover while a frame may still come.
  String? _sessionArtShown;

  /// Whether [_sessionArtUrl] itself loaded, which a late frame leaves be.
  bool _sessionArtLoaded = false;

  /// A progress update can bring a track's URL before its frame: how long
  /// the URL waits for one before it is fetched instead.
  Timer? _artFrameWait;
  static const _artFrameWaitTime = Duration(seconds: 2);

  /// A wait ran out with no frame since the server connected: it does not
  /// send them, so its URLs load at once.
  bool _artFramesUnsent = false;

  void _onArtworkChanged(int seq) {
    if (seq == 0) {
      log.debug(name, 'cover frame cleared');
      _artFrameSeq = 0;
      _artFrameFor = null;
      return;
    }
    // A frame while the current URL has none of its own is that track's.
    // Otherwise it is the next track's, whose metadata follows.
    final current = _sessionArtUrl.isNotEmpty && _artFrameFor != _sessionArtUrl;
    log.debug(
      name,
      'cover frame $seq arrived for the ${current ? 'current' : 'next'} track',
    );
    _artFramesUnsent = false;
    _artFrameSeq = seq;
    _artFrameFor = current ? _sessionArtUrl : null;
    if (current && !_sessionArtLoaded) _showSessionArt(publish: true);
  }

  /// A new cover URL from the server's metadata, empty for a track without.
  void _onSessionArtUrl(String url) {
    _sessionArtUrl = url;
    _sessionArtLoaded = false;
    _artFrameWait?.cancel();
    _artFrameWait = null;
    if (url.isEmpty) {
      _sessionArtShown = null;
      return;
    }
    if (_artFrameSeq != 0 && _artFrameFor == null) _artFrameFor = url;
    if (_artFrameFor == url || _artFramesUnsent) return _showSessionArt();
    _artFrameWait = Timer(_artFrameWaitTime, () {
      _artFrameWait = null;
      if (_artFrameSeq == 0) _artFramesUnsent = true;
      if (_sessionArtUrl == url) _showSessionArt(publish: true);
    });
  }

  /// Show the current track's frame, or its URL when it has none.
  void _showSessionArt({bool publish = false}) {
    final frame = _artFrameSeq != 0 && _artFrameFor == _sessionArtUrl;
    final shown = frame
        ? '$artworkFrameScheme$_artRun-$_artFrameSeq'
        : _sessionArtUrl;
    _artFrameWait?.cancel();
    _artFrameWait = null;
    if (shown == _sessionArtShown) return;
    _sessionArtShown = shown;
    if (frame) log.info(name, 'cover frame $_artFrameSeq for $_sessionArtUrl');
    _status = {..._status, 'artworkUrl': shown};
    if (publish && _remote == null) _publishNowPlaying();
    unawaited(_pushSessionArtwork(_sessionArtUrl, shown));
  }

  /// The shown frame could not be read: the native side keeps only the
  /// newest one and the server sent another before this one was fetched,
  /// or a new session started. The card showed its placeholder for the
  /// whole track (issue #1393). A newer frame no track has claimed is the
  /// same cover sent again, so it is shown. Otherwise the URL is.
  void _onFrameLost(String url, String source) {
    final seq = int.tryParse(source.split('-').last) ?? 0;
    if (_artFrameSeq != 0 && _artFrameSeq != seq && _artFrameFor == null) {
      _artFrameFor = url;
    } else {
      _artFrameSeq = 0;
      _artFrameFor = null;
    }
    log.info(
      name,
      'cover frame $seq was replaced before it was read; showing '
      '${_artFrameFor == url ? 'frame $_artFrameSeq' : 'the cover URL'}',
    );
    _showSessionArt(publish: true);
  }

  /// Hand the local stream's cover to the native media session, which
  /// cannot fetch it itself: the Music Assistant image proxy is often
  /// self-signed, and [fetchArtwork] knows which hosts to trust.
  Future<void> _pushSessionArtwork(String url, String source) async {
    final bytes = await loadArtwork(source);
    if (url != _sessionArtUrl || source != _sessionArtShown) return;
    if (source != url && (bytes == null || bytes.isEmpty)) {
      return _onFrameLost(url, source);
    }
    if (source == url && bytes != null) _sessionArtLoaded = true;
    try {
      await _channel.invokeMethod('setArtwork', {'url': url, 'bytes': bytes});
    } catch (e) {
      log.warn(name, 'media session artwork failed: $e');
    }
  }

  Future<Uint8List?> fetchArtwork(
    String url, {
    Duration timeout = const Duration(seconds: 12),
    Future<void>? cancelled,
  }) async {
    if (url.isEmpty) return null;
    // Another app's cover, kept by the media session bridge.
    if (url.startsWith('mediasession:')) return SessionPlayer.artwork(url);
    // An AirPlay sender's, kept by the receiver.
    if (url.startsWith(AirPlayPlayer.artworkScheme)) {
      return AirPlayManager.artworkFor(url);
    }
    // A plugin player's, sent as bytes and kept by the plugin bridge.
    if (PluginRemotePlayer.artworkPick(url) case final pick?) {
      return PluginPlayers.artwork(pick, PluginRemotePlayer.artworkId(url));
    }
    // A Sendspin server's cover frame, held by the native engine.
    if (url.startsWith(artworkFrameScheme)) {
      final seq = int.tryParse(url.split('-').last) ?? 0;
      try {
        return await _channel.invokeMethod<Uint8List>('artworkFrame', {
          'seq': seq,
        });
      } catch (_) {
        return null;
      }
    }
    HttpClient? client;
    try {
      final serverHost = Uri.parse(
        'ws://${_settings.get(defs.sendspinServer).trim()}',
      ).host;
      final maHost =
          Uri.tryParse(
            musicAssistantWebUrl(_settings.get(defs.sendspinMaUrl)) ?? '',
          )?.host ??
          '';
      client = HttpClient()
        ..badCertificateCallback = (cert, host, port) => CertificateLog.dart(
          'sendspin artwork',
          host,
          cert,
          host.isNotEmpty && (host == serverHost || host == maHost)
              ? 'it is the Sendspin or Music Assistant host'
              : null,
        );
      final http = client;
      Future<Uint8List?> download() async {
        final request = await http.getUrl(Uri.parse(url));
        final response = await request.close();
        if (response.statusCode != 200) return null;
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          bytes.add(part);
        }
        final data = bytes.takeBytes();
        // A station logo is often an SVG, which no cover surface can
        // decode, so it is drawn into a PNG once here (issue #1496).
        return isSvgArtwork(data) ? await svgArtworkToPng(data) : data;
      }

      // Bound the whole transfer, including a proxy that trickles bytes.
      // Withdrawing the last visible queue row also closes the socket.
      return await Future.any<Uint8List?>([
        download(),
        if (cancelled != null) cancelled.then<Uint8List?>((_) => null),
      ]).timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// The shown track's artwork URL: the followed player's while there is
  /// one, else the local stream's.
  String get _shownArtworkUrl =>
      '${(_remote == null ? _status : (nowPlaying.value ?? const {}))['artworkUrl'] ?? ''}';

  /// Builds the remote-player follower (issue #265). Swapped in tests so a
  /// manager test never opens a socket.
  @visibleForTesting
  MaRemotePlayer Function({
    required String baseUrl,
    required String token,
    required String playerId,
    required void Function(Map<String, Object?>?) onSnapshot,
    required Logger log,
    String label,
    bool showInputs,
    bool showBluetooth,
  })
  remoteFactory = MaRemotePlayer.new;

  /// Builds the Home Assistant follower. Swapped in tests for the same
  /// reason.
  @visibleForTesting
  RemotePlayer Function({
    required String baseUrl,
    required String token,
    required String entityId,
    required void Function(Map<String, Object?>?) onSnapshot,
    required Logger log,
    bool showInputs,
    bool showBluetooth,
  })
  haRemoteFactory = HaRemotePlayer.new;

  /// Builds the Sonos follower. Swapped in tests for the same reason.
  @visibleForTesting
  RemotePlayer Function({
    required String host,
    required String uuid,
    required void Function(Map<String, Object?>?) onSnapshot,
    required Logger log,
    bool groupVolume,
    bool showInputs,
    bool showBluetooth,
  })
  sonosRemoteFactory = SonosPlayer.new;

  /// Builds the media session follower. Swapped in tests so a manager
  /// test never reaches the platform channel.
  @visibleForTesting
  RemotePlayer Function({
    required String package,
    required void Function(Map<String, Object?>?) onSnapshot,
    required Logger log,
  })
  sessionRemoteFactory = SessionPlayer.new;

  /// Live while another player is followed instead of this device's own
  /// (sendspin.player): it feeds [nowPlaying] and takes the transport
  /// commands; the local player never runs in that mode.
  RemotePlayer? _remote;

  /// Pairing token and paired-server state of the local Sendspin player,
  /// surfaced on the Sendspin Player settings page and the `sendspinPairing`
  /// admin command.
  final pairing = ValueNotifier<SendspinPairingInfo>(
    const SendspinPairingInfo(),
  );
  String _pairingToken = '';
  bool _hasPairingRecord = false;
  String _liveIdentityState = '';
  bool _restoreIdentityPending = false;

  void _loadStoredIdentityState(String raw) {
    if (raw.isEmpty) {
      _pairingToken = '';
      _hasPairingRecord = false;
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final tok = decoded['pairingToken'];
        if (tok is String) _pairingToken = tok;
        _hasPairingRecord = decoded['hasPairingRecord'] == true;
      }
    } catch (_) {}
  }

  void _updatePairingNotifier() {
    final connected = _running && _status['connected'] == true;
    final paired = connected && _status['paired'] == true;
    final serverName = connected ? '${_status['serverName'] ?? ''}' : '';
    pairing.value = SendspinPairingInfo(
      pairingToken: _pairingToken,
      paired: paired,
      hasPairingRecord: _hasPairingRecord,
      serverName: serverName,
    );
  }

  /// The followed player's display name, empty for this device's own.
  /// The Now Playing view's chip: it names the pick, whether or not the
  /// follower is connected at the moment.
  String get followedPlayerName => _remotePicked ? _pickedName : '';

  /// The pick's stored name, or for a media session followed as "any
  /// app" the app that plays right now, and for the AirPlay receiver the
  /// sender playing to it.
  String get _pickedName {
    final remote = _remote;
    if (remote is AirPlayPlayer && remote.clientName.isNotEmpty) {
      return remote.clientName;
    }
    if (remote is PluginRemotePlayer && remote.name != null) {
      return remote.name!;
    }
    if (remote is SessionPlayer &&
        remote.package == SessionPlayer.anyApp &&
        remote.appName.isNotEmpty) {
      return remote.appName;
    }
    return _settings.get(defs.sendspinPlayerName);
  }

  /// What the Now Playing chip calls the player: the followed one by
  /// name, or this device's own player by the name Music Assistant knows
  /// it under, the device's name failing that.
  String get playerChipName {
    if (_remotePicked) return _pickedName;
    final own = _settings.get(defs.sendspinLocalPlayerName).trim();
    return own.isNotEmpty ? own : _settings.get(defs.deviceName);
  }

  /// What the ESPHome media sensors show (issue #741): the shown
  /// player's state and track, and the player by its chip name. The
  /// source is empty while there is no player to follow at all.
  Map<String, String> get mediaSummary {
    final now = nowPlaying.value;
    return {
      'state': now == null
          ? 'idle'
          : (now['playing'] == true ? 'playing' : 'paused'),
      'title': '${now?['title'] ?? ''}',
      'artist': '${now?['artist'] ?? ''}',
      'source': _settings.get(defs.sendspinPlayerActive) ? playerChipName : '',
    };
  }

  Map<String, String>? _lastMediaSummary;

  /// Tells the bus when [mediaSummary] moved. Called on every snapshot
  /// and setting change, so it drops the ones that change nothing it
  /// shows (a position tick, an unrelated setting).
  void _publishMediaSummary() {
    final summary = mediaSummary;
    if (mapEquals(summary, _lastMediaSummary)) return;
    _lastMediaSummary = summary;
    bus.publish(MediaSummaryChanged(summary));
  }

  /// Whether the chip's menu can put other players in the shown player's
  /// group: a followed Music Assistant player or Sonos room says so
  /// itself; this device's own player groups through Music Assistant, so
  /// it needs that connection.
  bool get groupAvailable {
    final remote = _remote;
    if (remote != null) return remote.hasGrouping;
    return _remotePicked
        ? false
        : _maConfigured &&
              _settings.get(defs.sendspinClientId).trim().isNotEmpty;
  }

  /// The shown player's group and its candidates, for the chip's menu,
  /// down to the speakers the pill is set to offer.
  Future<RemoteGroup?> fetchGroup() async =>
      (await _fetchGroup())?.allowing(_pillAllowed());

  /// The ids [defs.sendspinSpeakerPillPlayers] lets the menu offer, for
  /// the source the menu reads from: a followed Sonos room lists Sonos
  /// rooms, every other menu Music Assistant players. Picks made under
  /// the other source are kept but do not count, so switching sources
  /// never empties the menu.
  Set<String> _pillAllowed() {
    final prefix = _source.kind == PlayerSourceKind.sonos ? 'sonos:' : 'ma:';
    return {
      for (final id in defs.decodeSpeakerPillPlayers(
        _settings.get(defs.sendspinSpeakerPillPlayers),
      ))
        if (id.startsWith(prefix)) id.substring(prefix.length),
    };
  }

  Future<RemoteGroup?> _fetchGroup() async {
    final remote = _remote;
    if (remote != null) return remote.fetchGroup();
    if (!groupAvailable) return null;
    final api = _api();
    var group = await api.fetchGroup(
      _settings.get(defs.sendspinClientId).trim(),
      ownName: _settings.get(defs.sendspinLocalPlayerName),
    );
    if (group == null) {
      // The last resort: the queue Music Assistant answers for the
      // client id is the queue of whatever player stands for this device
      // there, a wrapper included, and a queue's id is its player's.
      final queueId = await _ownQueueId();
      if (queueId.isNotEmpty) {
        log.info(name, 'group read: ${api.groupProblem}; trying $queueId');
        group = await api.fetchGroup(
          queueId,
          ownName: _settings.get(defs.sendspinLocalPlayerName),
        );
      }
    }
    if (group == null) {
      log.warn(name, 'group read failed: ${api.groupProblem}');
    }
    // Titled the way the chip names this device while it leads, not the
    // way Music Assistant happens to; another leader keeps its name.
    return group == null || !group.leads
        ? group
        : RemoteGroup(
            selfId: group.selfId,
            leaderId: group.leaderId,
            leaderName: playerChipName,
            members: group.members,
            leaderVolume: group.leaderVolume,
            leaderIsGroup: group.leaderIsGroup,
          );
  }

  /// Put [id] in the shown player's group or take it out. This device's
  /// own player is grouped under whichever player it is synced to, read
  /// from the group first.
  Future<bool> setGrouped(String id, bool grouped) async {
    final remote = _remote;
    if (remote != null) return remote.setGrouped(id, grouped);
    if (!groupAvailable) return false;
    final self = _localMaPlayerId;
    final group = await fetchGroup();
    final leader = group?.leaderId ?? self;
    final error = await _api().setGrouped(
      leaderId: leader,
      memberId: id,
      grouped: grouped,
    );
    if (error != null) {
      log.warn(
        name,
        '${grouped ? 'group' : 'ungroup'} $id under $leader: $error',
      );
      return false;
    }
    log.info(name, '${grouped ? 'grouped' : 'ungrouped'} $id under $leader');
    return true;
  }

  /// Set one group member's own volume, from its slider in the group
  /// menu (issue #867). Only Music Assistant reports the members' levels
  /// the menu shows, so only its players get here.
  Future<bool> setMemberVolume(String id, int percent) async {
    if (!_maConfigured) return false;
    final res = await _api().call(
      'players/cmd/volume_set',
      args: {'player_id': id, 'volume_level': percent.clamp(0, 100)},
    );
    if (!res.ok) log.warn(name, 'volume of $id: ${res.error}');
    return res.ok;
  }

  /// Whether the playing track can be marked a favorite: Music
  /// Assistant's library, for the local player and its own players.
  bool get favoriteAvailable =>
      _remote == null ? _maConfigured : _remote!.hasFavorites;

  /// Whether the Now Playing view can list a queue: Music Assistant holds
  /// one for the local player and for any player it drives, a Sonos has
  /// its own, a Home Assistant player has none.
  bool get queueAvailable =>
      _remote == null ? _maConfigured : _remote!.hasQueue;

  /// Whether lyrics can follow the music for the current source. A
  /// followed Sonos takes them from Music Assistant, so it needs the
  /// connection and its own switch on.
  bool get lyricsAvailable {
    if (!_settings.get(defs.sendspinLyricsEnabled)) return false;
    if (_onRadio && _settings.get(defs.sendspinLyricsHideRadio)) return false;
    // Music Assistant as the source needs its connection; LRCLIB needs
    // nothing beyond the track's name.
    if (_settings.get(defs.sendspinLyricsSource) == 'ma' && !_maConfigured) {
      return false;
    }
    final remote = _remote;
    return remote == null || remote.lyricsSynced;
  }

  /// Whether the Now Playing view can set the volume: always for the
  /// local player (the device's media volume) and for a followed player
  /// that reports volume among its commands.
  bool get volumeAvailable =>
      _deviceVolume ||
      ((_followedTrack?['supportedCommands'] as List?)?.contains('volume') ??
          false);

  /// The player's track: the one on show, or the one it only holds while
  /// nothing plays. It carries the group volume.
  Map<String, Object?>? get _followedTrack => nowPlaying.value ?? queued.value;

  /// Whether the shown player plays out of this device, so its volume is
  /// the device's media volume: the local player, another app's media
  /// session or an AirPlay sender.
  bool get _deviceVolume =>
      _remote == null ||
      _remote is SessionPlayer ||
      _remote is AirPlayPlayer ||
      _remote is PluginRemotePlayer;

  /// Where the shown player's sound is made: by a player of this kiosk, by
  /// a plugin's player, which may use the kiosk's audio output or not, or
  /// somewhere the kiosk cannot measure it, such as another speaker or
  /// another app.
  MusicOrigin get musicOrigin => switch (_remote) {
    null || AirPlayPlayer() => MusicOrigin.kiosk,
    PluginRemotePlayer() => MusicOrigin.plugin,
    _ => MusicOrigin.elsewhere,
  };

  /// The Music Assistant connection the group volume goes through, with
  /// the player's own switch on: the queue watcher, which follows this
  /// device's player there, or the follower of a Music Assistant player.
  MaRemotePlayer? get _groupPlayer => switch (_remote) {
    null => _settings.get(defs.sendspinGroupVolume) ? _watcher : null,
    final MaRemotePlayer remote =>
      _settings.get(defs.sendspinMaGroupVolume) ? remote : null,
    _ => null,
  };

  /// Whether the view's volume slider and mute act on the whole group
  /// the shown player plays in: the local player (issue #867) or a
  /// followed Music Assistant player, grouped in Music Assistant, with
  /// its switch on. A speaker other speakers were joined to stays a plain
  /// player there, so its own volume and mute would reach it alone.
  bool get groupVolumeActive =>
      _groupPlayer != null && _followedTrack?['groupVolume'] is num;

  /// The volume the view's slider shows, 0 to 100: the media volume
  /// setting locally, the followed player's last report otherwise, or
  /// the level the volume keys just asked for while the player has yet
  /// to report it back. Null while unknown.
  int? get volumeLevel =>
      _volumeTarget ??
      (groupVolumeActive
          ? (_followedTrack!['groupVolume'] as num).toInt()
          : _localMaster
          ? (_status['volume'] as num?)?.toInt()
          : _deviceVolume
          ? _settings.get(defs.mediaVolume).toInt()
          : (_followedTrack?['volume'] as num?)?.toInt());

  /// Whether the local player's volume is this device's master volume
  /// rather than the media fader (issue #1267). The native side then
  /// reports the master in its volume events.
  bool get _localMaster =>
      _remote == null && _running && _settings.get(defs.sendspinMasterVolume);

  /// Whether the volume keys can steer something other than the device's
  /// own volume: a followed player that takes a volume (issue #544) or
  /// the Music Assistant group the local player plays in (issue #1032).
  bool get _volumeKeysSteer =>
      groupVolumeActive || (!_deviceVolume && volumeAvailable);

  /// Whether the hardware volume keys should steer the followed player
  /// or this device's group, given whether the Now Playing view is on
  /// screen: the setting's mode, while there is something to steer. The
  /// kiosk screen, which knows what is on screen, pushes the answer to
  /// the native side.
  bool volumeKeysWanted({required bool viewShown}) {
    if (!_volumeKeysSteer) return false;
    return switch (_settings.get(defs.sendspinVolumeKeys)) {
      'now_playing' => viewShown,
      'playing' => viewShown || nowPlaying.value?['playing'] == true,
      _ => false,
    };
  }

  /// Bumped on every volume key press the player took, so the Now
  /// Playing view can show its slider for a moment as the level moves.
  final volumeNudge = ValueNotifier<int>(0);

  /// The level the last key press asked for, standing in for the
  /// player's report until it arrives (or for three seconds): presses
  /// stack on each other instead of on a stale report.
  int? _volumeTarget;
  Timer? _volumeTargetHold;
  bool _volumeSending = false;
  bool _volumeDirty = false;

  /// A volume key press (issue #544): move the followed player's volume,
  /// or the group's, by [delta] percent. Presses arriving while a command is out are
  /// folded into one trailing command at the latest target, so a held
  /// key, which repeats many times a second, sends the player one
  /// request at a time rather than a flood.
  Future<void> nudgeVolume(int delta) async {
    if (!_volumeKeysSteer) return;
    final base = volumeLevel;
    if (base == null) return;
    _volumeTarget = (base + delta).clamp(0, 100);
    _volumeTargetHold?.cancel();
    _volumeTargetHold = Timer(const Duration(seconds: 3), () {
      _volumeTargetHold = null;
      _volumeTarget = null;
    });
    volumeNudge.value++;
    if (_volumeSending) {
      _volumeDirty = true;
      return;
    }
    _volumeSending = true;
    try {
      do {
        _volumeDirty = false;
        final target = _volumeTarget;
        if (target == null) break;
        await setVolume(target);
      } while (_volumeDirty);
    } finally {
      _volumeSending = false;
    }
  }

  void _onVolumeKey(String direction) {
    switch (direction) {
      case 'up':
        unawaited(nudgeVolume(_settings.get(defs.sendspinVolumeKeyStep)));
      case 'down':
        unawaited(nudgeVolume(-_settings.get(defs.sendspinVolumeKeyStep)));
      case 'mute':
        if (!_volumeKeysSteer) return;
        volumeNudge.value++;
        unawaited(toggleMute());
    }
  }

  /// What [_syncRemote] last built a follower for, so an unrelated
  /// settings burst does not tear a healthy connection down.
  String _remoteKey = '';

  /// One queue recovery in flight at a time (see [_recoverQueue]).
  bool _recovering = false;

  /// Ask Music Assistant for the playing track's lyrics.
  ///
  /// One lookup per track, not per metadata update: Sendspin sends progress
  /// constantly and only the title/artist pair matters here. A track with no
  /// lyrics is remembered as such by its key, so it is not asked for again
  /// every few seconds for the length of the song.
  Future<void> _refreshLyrics() async {
    // No lyrics for a followed player whose position is too coarse to
    // sing along with: lyrics that lag the music are worse than none.
    final remote = _remote;
    if (!_settings.get(defs.sendspinLyrics) || !lyricsAvailable) {
      if (lyrics.value.isNotEmpty) lyrics.value = const [];
      _lyricsKey = '';
      lyricsPending.value = false;
      return;
    }
    // The local player's track lives in the merged status; a followed
    // player's in its snapshot.
    final track = remote == null ? _status : (nowPlaying.value ?? const {});
    final title = '${track['title'] ?? ''}';
    final artist = '${track['artist'] ?? ''}';
    final key = '$artist|$title';
    if (key == _lyricsKey) return;
    _lyricsKey = key;
    lyrics.value = const [];
    if (title.isEmpty) return;
    lyricsPending.value = true;
    Future<String?> askMusicAssistant() {
      if (!_maConfigured) return Future.value(null);
      return _api().fetchLyrics(
        title: title,
        artist: artist,
        album: '${track['album'] ?? ''}',
      );
    }

    String? lrc;
    var source = 'Music Assistant';
    if (_settings.get(defs.sendspinLyricsSource) == 'ma') {
      lrc = await askMusicAssistant();
    } else {
      source = 'LRCLIB';
      final durationMs = (track['durationMs'] as num?)?.toInt() ?? 0;
      try {
        lrc = await lrclibFactory().fetchSyncedLyrics(
          title: title,
          artist: artist,
          durationSeconds: durationMs > 0 ? (durationMs / 1000).round() : null,
        );
      } on LrclibUnreachable catch (e) {
        // A device kept off the internet, or an outage: Music Assistant
        // steps in when the fallback is on and a connection exists. A
        // track LRCLIB simply has no lyrics for stays without them.
        if (_lyricsKey != key) return;
        if (_settings.get(defs.sendspinLyricsFallback) && _maConfigured) {
          log.info(name, '${e.reason}; asking Music Assistant');
          source = 'Music Assistant';
          lrc = await askMusicAssistant();
        } else {
          log.warn(name, '$e');
        }
      }
    }
    // The song may have moved on while the lookup was out.
    if (_lyricsKey != key) return;
    final parsed = parseLrc(lrc);
    log.info(
      name,
      parsed.isEmpty
          ? 'no synced lyrics for $artist - $title'
          : 'lyrics for $artist - $title (${parsed.length} lines, $source)',
    );
    lyrics.value = parsed;
    lyricsPending.value = false;
  }

  void _setNowPlaying(Map<String, Object?>? value) {
    if (_remote == null && value != null) {
      // Sendspin omits chapters and the source's audio format. Match the
      // queue to the audible title so both survive progress deltas and
      // leave with the track.
      final queue = _localQueueSnapshot;
      final matches = queue != null && queue['title'] == value['title'];
      // The engine's progress for a radio station counts from the moment
      // it was tuned in, while the duration Music Assistant sends with a
      // recognized song is that song's: a bar that sits full under every
      // song. The queue knows the item is a station; no duration, no bar.
      final radio = matches && queue['mediaType'] == 'radio';
      value = {
        for (final e in value.entries)
          if (e.key != 'durationMs' || !radio) e.key: e.value,
        'mediaType': matches ? queue['mediaType'] : null,
        'mediaUri': matches ? queue['mediaUri'] : null,
        'chapters': matches ? queue['chapters'] : null,
        'audioQuality': matches ? queue['audioQuality'] : null,
        if (value['supportedCommands'] != null)
          'supportedCommands': _offered(value['supportedCommands']),
        // The group this device plays in, whatever the track.
        'groupVolume': queue?['groupVolume'],
        'groupMuted': queue?['groupMuted'],
        'groupOthers': queue?['groupOthers'],
      };
    }
    final wasPlaying = nowPlaying.value?['playing'] == true;
    final wasShowing = fullscreenActive.value;
    nowPlaying.value = value;
    final playing = value?['playing'] == true;
    if (playing || value == null) {
      _endPausedHold();
    } else if (wasPlaying &&
        wasShowing &&
        _viewOnScreen &&
        _settings.get(defs.sendspinFullscreenControls)) {
      // A pause landing under the controls of a view that is on screen
      // (after the track-change grace has ruled out a song boundary):
      // hold the view.
      _pausedHold = true;
      _pausedHoldTimer?.cancel();
      _pausedHoldTimer = Timer(
        Duration(
          minutes: _settings.get(defs.sendspinPausedHideMinutes).toInt(),
        ),
        () {
          _pausedHoldTimer = null;
          if (!_pausedHold) return;
          _pausedHold = false;
          _publishShowing();
        },
      );
    }
    final showing = playing || (value != null && _pausedHold);
    if (wasShowing != showing || wasPlaying != playing) {
      fullscreenActive.value = showing;
      bus.publish(SendspinNowPlayingChanged(active: showing, playing: playing));
    }
    if (wasPlaying != playing) _playerChanged();
  }

  /// The kiosk menu's Now Playing entry: bring the view up now. A playing
  /// track takes the screensaver slot on its own; a paused one is held,
  /// the way a pause made on the view holds it, so the view opens paused
  /// with its play button instead of the regular screensaver. The
  /// screensaver start itself goes through the same command the menu's
  /// Start Screensaver uses, with every refusal that has, marked as a
  /// session for the view so it ends when the view does.
  Future<void> showFullscreen() async {
    if (nowPlaying.value == null && _remote == null && queued.value != null) {
      _uiPlaying = false;
      _setNowPlaying({..._status, 'playing': false});
    } else if (nowPlaying.value == null && queued.value != null) {
      // A followed player's held track: show it paused, and have the
      // follower report it as on show from here on.
      _setNowPlaying({
        for (final e in queued.value!.entries)
          if (e.key != 'held') e.key: e.value,
      });
      queued.value = null;
      _remote?.reveal();
    }
    final now = nowPlaying.value;
    if (now == null) return;
    if (now['playing'] != true &&
        _settings.get(defs.sendspinFullscreenControls)) {
      _pausedHold = true;
      _pausedHoldTimer?.cancel();
      _pausedHoldTimer = Timer(
        Duration(
          minutes: _settings.get(defs.sendspinPausedHideMinutes).toInt(),
        ),
        () {
          _pausedHoldTimer = null;
          if (!_pausedHold) return;
          _pausedHold = false;
          _publishShowing();
        },
      );
      _publishShowing();
      // The takeover flag rides the bus to the screensaver; let it land
      // before the session starts.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await commands.execute('startScreensaver', const {'nowPlaying': true});
  }

  /// Nothing to show any more: take the paused track off the card and
  /// the view, and forget its metadata so the next native event does not
  /// bring it back as a paused card.
  void _dropStoppedTrack() {
    _idleGrace?.cancel();
    _idleGrace = null;
    _uiPlaying = false;
    _endPausedHold();
    _status = {
      for (final e in _status.entries)
        if (!const {
          'title',
          'artist',
          'album',
          'artworkUrl',
          'positionMs',
          'durationMs',
        }.contains(e.key))
          e.key: e.value,
    };
    queued.value = null;
    _setNowPlaying(null);
  }

  void _endPausedHold() {
    _pausedHold = false;
    _pausedHoldTimer?.cancel();
    _pausedHoldTimer = null;
  }

  /// Re-derive the showing flag after the hold ends on its own, or the
  /// controls are switched off under a held pause.
  void _publishShowing() {
    final playing = nowPlaying.value?['playing'] == true;
    final showing = playing || (nowPlaying.value != null && _pausedHold);
    if (fullscreenActive.value == showing) return;
    fullscreenActive.value = showing;
    bus.publish(SendspinNowPlayingChanged(active: showing, playing: playing));
  }

  void _publishNowPlaying() {
    final connected = _status['connected'] == true;
    final hasTrack = _status['title'] != null;
    final queuedCommands =
        _status['supportedCommands'] ??
        _localQueueSnapshot?['supportedCommands'];
    queued.value = connected && hasTrack
        ? {
            ..._status,
            if (queuedCommands != null)
              'supportedCommands': _offered(queuedCommands),
            'groupVolume': _localQueueSnapshot?['groupVolume'],
            'groupMuted': _localQueueSnapshot?['groupMuted'],
            'groupOthers': _localQueueSnapshot?['groupOthers'],
            'playing': _playing,
          }
        : null;
    if (_playing) {
      _idleGrace?.cancel();
      _idleGrace = null;
      _uiPlaying = true;
      _sawPlayback = true;
      _setNowPlaying({..._status, 'playing': true});
      return;
    }
    if (nowPlaying.value == null) {
      // Nothing shown yet: a track paused MID-SESSION still gets a card,
      // so playback paused elsewhere is resumable here. Requires having
      // actually played first — see _sawPlayback.
      if (connected && hasTrack && _sawPlayback) {
        _uiPlaying = false;
        _setNowPlaying({..._status, 'playing': false});
      }
      return;
    }
    // Something is on screen and playback just is not running: hold the
    // current look through a grace period. Track changes rebuild the
    // stream (a moment of "not playing" between stream/end and the next
    // stream/start); without the hold every song change flashed the
    // dashboard through the now-playing screensaver and the card.
    _setNowPlaying({..._status, 'playing': _uiPlaying});
    _idleGrace ??= Timer(const Duration(milliseconds: 2500), () {
      _idleGrace = null;
      if (_playing) return;
      _uiPlaying = false;
      final conn = _status['connected'] == true;
      final track = _status['title'] != null;
      if (conn && track) {
        // A real pause: the card stays, paused, ready to resume.
        _setNowPlaying({..._status, 'playing': false});
      } else {
        _setNowPlaying(null);
      }
    });
  }

  void _remoteMediaChanged() => bus.publish(const RemoteStatusChanged('media'));

  @override
  Future<void> init() async {
    _liveIdentityState = _settings.get(defs.sendspinIdentityState);
    _loadStoredIdentityState(_liveIdentityState);
    _updatePairingNotifier();
    // A restart in the middle of a lend: the feature holding the player
    // starts over, so the kiosk goes back to its own player first.
    await handoff.recover();
    nowPlaying.addListener(_remoteMediaChanged);
    queued.addListener(_remoteMediaChanged);
    nowPlaying.addListener(_onTrackChanged);
    nowPlaying.addListener(_publishMediaSummary);
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      final map = args is Map
          ? args.cast<String, Object?>()
          : const <String, Object?>{};
      switch (call.method) {
        case 'stateChanged':
          // A new connection may be to a server that sends frames.
          // It also holds no frame yet, whatever the last one left.
          if (map['connected'] == true && _status['connected'] != true) {
            _artFramesUnsent = false;
            _artFrameSeq = 0;
            _artFrameFor = null;
          }
          if (map.containsKey('hasPairingRecord')) {
            _hasPairingRecord = map['hasPairingRecord'] == true;
          }
          _status = {..._status, ...map};
          _updatePairingNotifier();
          _remoteMediaChanged();
          _playerChanged();
          log.info(
            name,
            'state: connected=${map['connected']} '
            'paired=${map['paired'] == true} '
            'server=${map['serverName']} synced=${map['synced']}',
          );
        case 'identityChanged':
          final nextState = '${map['identityState'] ?? ''}';
          if (map.containsKey('hasPairingRecord')) {
            _hasPairingRecord = map['hasPairingRecord'] == true;
          }
          final tok = '${map['pairingToken'] ?? ''}';
          if (tok.isNotEmpty) _pairingToken = tok;
          if (nextState.isNotEmpty && nextState != _liveIdentityState) {
            _liveIdentityState = nextState;
            unawaited(_settings.set(defs.sendspinIdentityState, nextState));
          }
          _updatePairingNotifier();
          _remoteMediaChanged();
        case 'metadataChanged':
          final title = map['title'];
          final track = title is String && title.isNotEmpty && title != 'null';
          // The card's cover is whatever stands for the URL: its frame,
          // the URL itself or, for a moment, the cover before.
          var art = '${map['artworkUrl'] ?? ''}';
          if (art == 'null') art = '';
          if (art.isNotEmpty ? art != _sessionArtUrl : track) {
            _onSessionArtUrl(art);
          }
          // A progress-only update carries no title, and the server may
          // send literal "null" strings: absent fields must not clobber
          // what an earlier message established. A message with a title
          // is the whole track, as the engine keeps it, so a track with no
          // album or cover clears the one before's.
          // The engine's own position stands aside for a while after
          // the server's queue time was taken instead (see
          // _rebaseFromQueue): its extrapolation is the thing that
          // drifts, and every push would drag the bar back to it.
          if (track && title != _status['title']) _maPositionAt = 0;
          if (track) {
            _status = {
              for (final e in _status.entries)
                if (!const {'artist', 'album', 'artworkUrl'}.contains(e.key))
                  e.key: e.value,
            };
          }
          // A paused queue has no more progress polls. Keep its corrected
          // position until playback resumes or a different item arrives.
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final engineTime =
              _maPositionAt == 0 ||
              (_playing && nowMs - _maPositionAt > 20000);
          final posOnly =
              !track &&
              map.containsKey('positionMs') &&
              map.keys.every((k) => k == 'positionMs');
          _status = {
            ..._status,
            for (final e in map.entries)
              if (e.value != null &&
                  '${e.value}' != 'null' &&
                  '${e.value}'.isNotEmpty &&
                  e.key != 'artworkUrl' &&
                  (e.key != 'positionMs' || engineTime))
                e.key: e.value,
            if (map.containsKey('artworkUrl') && _sessionArtShown != null)
              'artworkUrl': _sessionArtShown,
            if (engineTime || map.containsKey('title')) 'receivedAt': nowMs,
          };
          // Steady-state 5 s engine position ticks that agree with the live
          // wall-clock extrapolation already shown on screen do not need to
          // re-broadcast a cloned nowPlaying snapshot to every UI and remote
          // listener.
          if (posOnly && _remote == null && _playing && nowPlaying.value != null) {
            if (!engineTime) return null;
            final shown = nowPlaying.value!;
            final shownPos = (shown['positionMs'] as num?)?.toInt();
            final shownAt = (shown['receivedAt'] as num?)?.toInt();
            final incomingPos = (_status['positionMs'] as num?)?.toInt();
            if (shown['playing'] == true &&
                incomingPos != null &&
                shownPos != null &&
                shownAt != null &&
                (incomingPos - (shownPos + (nowMs - shownAt))).abs() < 400) {
              return null;
            }
          }
        case 'artworkChanged':
          _onArtworkChanged((map['seq'] as num?)?.toInt() ?? 0);
        case 'volumeChanged':
          _status = {..._status, ...map}..remove('master');
          // A server-commanded media volume applied natively; persist it
          // into the media fader setting so the slider, the ESPHome entity
          // and the next app start all agree. Equality-guarded: the echo
          // of our own setting push must not ping-pong.
          // A master level (issue #1267) is the device's, not the media
          // fader's, and stays out of the setting.
          final vol = (map['volume'] as num?)?.toInt();
          if (vol != null &&
              map['master'] != true &&
              vol != _settings.get(defs.mediaVolume).toInt()) {
            unawaited(_settings.set(defs.mediaVolume, vol));
          }
        case 'controllerChanged':
          // The Sendspin server's controller state does not follow a
          // shuffle set elsewhere; with the queue watcher up, its word on
          // shuffle is the live one.
          _status = {
            ..._status,
            for (final e in map.entries)
              if (e.key != 'shuffle' || _watcher == null) e.key: e.value,
          };
          // The repeat mode the server reports back after a press is the
          // one the view's toggle settles on.
          if (map['repeat'] is String &&
              _remote == null &&
              nowPlaying.value != null &&
              nowPlaying.value!['repeat'] != map['repeat']) {
            nowPlaying.value = {...nowPlaying.value!, 'repeat': map['repeat']};
          }
        case 'playingChanged':
          final playing = map['playing'] == true;
          if (playing != _playing) {
            _playing = playing;
            localPlaying.value = playing;
            // The position stood still while nothing played, and the
            // native side reports playing once the music starts, so it
            // runs on from here rather than from when it was stamped.
            if (playing) {
              _status = {
                ..._status,
                'receivedAt': DateTime.now().millisecondsSinceEpoch,
              };
            }
            _syncQueuePoll();
            _syncClearedDrop();
            if (!playing) unawaited(_watcher?.refresh());
            // Announce local playback outside full-screen player mode.
            // Screensavers allow this music behind their configured view.
            // A stop always releases any previously announced interaction.
            if (!_settings.get(defs.sendspinFullscreen)) {
              bus.publish(
                VoiceInteractionChanged(
                  active: playing,
                  reason: 'media',
                  source: InteractionSource.sendspin,
                ),
              );
            } else if (!playing) {
              bus.publish(
                const VoiceInteractionChanged(
                  active: false,
                  reason: 'media',
                  source: InteractionSource.sendspin,
                ),
              );
            }
          }
      }
      // With a remote player followed, the local stream's metadata stays
      // off screen: the side effects above (volume, ducking and local
      // playback notifications) still count, but the
      // card belongs to the remote snapshot.
      if (_remote == null) {
        _publishNowPlaying();
        unawaited(_refreshLyrics());
      }
      return null;
    });

    // Voice interactions (anything but media, which is playback itself,
    // ours included): hide the floating player and duck the audio so the
    // microphone hears the person, not the song.
    // The view leaving the screen ends a held pause: nobody is looking at
    // the paused track any more, and the regular screensaver should have
    // the slot back at the next idle timeout.
    bus.on<FullscreenViewChanged>().listen((e) {
      if (e.view == 'nowPlaying') _viewOnScreen = e.shown;
    });
    bus.on<ScreensaverStateChanged>().listen((e) {
      if (!e.active) _viewOnScreen = false;
      if (!e.active && _pausedHold) {
        _endPausedHold();
        _publishShowing();
      }
    });
    // The hardware volume keys, while the native side routes them here
    // (issue #544).
    bus.on<VolumeKeyPressed>().listen((e) => _onVolumeKey(e.direction));
    bus.on<VoiceInteractionChanged>().listen((e) {
      // The settings screen holds the screensaver, not the music.
      if (e.reason == 'media' ||
          e.reason == VoiceInteractionChanged.settingsReason) {
        return;
      }
      if (e.active) {
        _voiceReasons.add(e.reason);
      } else {
        _voiceReasons.remove(e.reason);
      }
      _syncVoiceActive();
    });

    // The AirPlay receiver's sessions, for its follower while it is the
    // pick.
    bus.on<AirPlaySessionChanged>().listen((e) {
      final remote = _remote;
      if (remote is AirPlayPlayer) remote.handle(e.session);
    });
    AirPlayManager.albumCoverAdded.addListener(_onAirPlayCover);

    // A plugin player's states and queue changes, for its follower while
    // it is the pick.
    bus.on<PluginPlayerStateChanged>().listen((e) {
      final remote = _remote;
      if (remote is PluginRemotePlayer && remote.pick == e.pick) {
        remote.handle(e.state);
      }
    });
    bus.on<PluginPlayerQueueChanged>().listen((e) {
      final remote = _remote;
      if (remote is PluginRemotePlayer &&
          remote.pick == e.pick &&
          _queueWanted) {
        unawaited(refreshQueue());
      }
    });

    // The "Show the Sendspin player" gesture with nothing on screen to
    // show: the queue may still exist server-side, invisible to this app
    // since it restarted (issue #178) — go look for it.
    bus.on<SendspinShowPlayerRequested>().listen((_) {
      unawaited(_recoverQueue());
    });

    bus.on<SettingChanged>().listen((e) {
      // The source sensor names the player, and a rename or the player
      // surface going away moves it without a snapshot.
      _publishMediaSummary();
      if (e.key == defs.sendspinClientId.key ||
          e.key == defs.sendspinMaUrl.key ||
          e.key == defs.sendspinMaToken.key) {
        _knownOwnMaPlayerId = '';
        _maIdentity = const {};
      }
      if (e.key == defs.sendspinEnabled.key ||
          e.key == defs.sendspinClientId.key ||
          e.key == defs.sendspinLocalPlayerName.key ||
          e.key == defs.sendspinMaUrl.key ||
          e.key == defs.sendspinMaToken.key) {
        _playerChanged();
      }
      if (e.key == defs.sendspinDuckPercent.key) _syncDucking();
      // The card-surface flag rides the settings that decide it.
      if (e.key == defs.sendspinPlayer.key ||
          e.key == defs.sendspinPlayerSource.key ||
          e.key == defs.sendspinEnabled.key) {
        _syncFlags();
      }
      // The source filters the pick: a pick from another source or any
      // pick once the source is this device again, is stale.
      if (e.key == defs.sendspinPlayerSource.key) {
        unawaited(_reconcilePick());
      }
      // This device's own players belong to the device source: a pick of
      // a plugin player, the AirPlay receiver or the Local Media Session
      // puts the source on this device, whoever set the pick.
      if (e.key == defs.sendspinPlayer.key &&
          _deviceOnly(_source.kind) &&
          _settings.get(defs.sendspinPlayerSource).isNotEmpty) {
        log.info(name, '${_source.value} plays on this device: source set');
        unawaited(_settings.set(defs.sendspinPlayerSource, ''));
      }
      // The lyrics toggle flipping mid-track (the Now Playing view's
      // button, or either settings surface): fetch for the track already
      // playing, or clear what is up. The per-track fetch below only
      // runs at track changes.
      if (e.key == defs.sendspinLyrics.key) {
        unawaited(_refreshLyrics());
      }
      // The Lyrics page: the master switch, the radio switch, the source or
      // the fallback changing re-asks for the playing track.
      if (e.key == defs.sendspinLyricsEnabled.key ||
          e.key == defs.sendspinLyricsHideRadio.key ||
          e.key == defs.sendspinLyricsSource.key ||
          e.key == defs.sendspinLyricsFallback.key) {
        _lyricsKey = '';
        unawaited(_refreshLyrics());
      }
      // The queue panel switching on (the view's button, or either
      // settings surface) fetches the queue; off drops it.
      if (e.key == defs.sendspinFullscreenQueue.key) {
        if (e.value == true) {
          unawaited(refreshQueue());
        } else if (_queueHolders.isEmpty) {
          queueItems.value = const [];
        }
      }
      // The controls going away take a held pause with them: the view
      // has no play button to hold the screen for any more.
      if (e.key == defs.sendspinFullscreenControls.key &&
          e.value != true &&
          _pausedHold) {
        _endPausedHold();
        _publishShowing();
      }
      // The remote follower has its own lifecycle, deliberately not tied
      // to the local player's enable switch: following a remote player is
      // what the device does INSTEAD of being a player.
      if (e.key == defs.sendspinPlayer.key ||
          e.key == defs.sendspinPlayerSource.key ||
          e.key == defs.sendspinMaUrl.key ||
          e.key == defs.sendspinMaToken.key ||
          e.key == defs.sendspinSonosHosts.key ||
          e.key == defs.sendspinSonosGroupVolume.key ||
          e.key == defs.sendspinShowInputs.key ||
          e.key == defs.sendspinShowBluetooth.key ||
          e.key == defs.haUrl.key ||
          e.key == defs.haToken.key) {
        _syncRemote();
        _syncWatcher();
      }
      // Only connection-shaping settings restart the client; the UI-only
      // ones (card visibility, size, position, fullscreen mode) must not
      // interrupt playback when toggled.
      // The sync offset applies live inside the running player: a slider
      // being tuned by ear must not restart the music it is tuned against.
      if (e.key == defs.sendspinSyncOffset.key) {
        unawaited(
          _channel
              .invokeMethod('setSyncOffset', {
                'ms': _settings.get(defs.sendspinSyncOffset).toInt(),
              })
              .catchError((_) {}),
        );
        return;
      }
      // Which fader the server's volume moves applies live as well, so
      // flipping it never interrupts the music.
      if (e.key == defs.sendspinMasterVolume.key) {
        _localMuteLevel = null;
        unawaited(
          _channel
              .invokeMethod('setMasterVolume', {
                'enabled': _settings.get(defs.sendspinMasterVolume),
              })
              .catchError((_) {}),
        );
        return;
      }
      if (e.key == defs.sendspinRequirePairing.key) {
        unawaited(
          _channel
              .invokeMethod('setRequirePairing', {
                'enabled': _settings.get(defs.sendspinRequirePairing),
              })
              .catchError((_) {}),
        );
        return;
      }
      if (e.key == defs.sendspinIdentityState.key) {
        final next = '${e.value ?? ''}';
        if (next == _liveIdentityState) return;
        _liveIdentityState = next;
        _loadStoredIdentityState(next);
        _restoreIdentityPending = next.isNotEmpty;
        _updatePairingNotifier();
        _remoteMediaChanged();
      }
      const uiOnly = [
        'sendspin.show_player',
        'sendspin.player_size',
        'sendspin.player_pos',
        'sendspin.fullscreen',
        'sendspin.fullscreen_controls',
        'sendspin.fullscreen_text_scale',
        'sendspin.fullscreen_button_scale',
        'sendspin.fullscreen_layout',
        'sendspin.fullscreen_split',
        'sendspin.fullscreen_photo_fill',
        'sendspin.fullscreen_override_brightness',
        'sendspin.fullscreen_split_hide_art',
        'sendspin.fullscreen_split_hide_lyrics',
        // Where the dashboard lands after Now Playing: read at the
        // screensaver's edges by the Home Assistant manager.
        'sendspin.fullscreen_return',
        'sendspin.fullscreen_return_view',
        'sendspin.fullscreen_queue',
        'sendspin.fullscreen_volume',
        'sendspin.fullscreen_double_tap',
        'sendspin.fullscreen_close_button',
        'sendspin.fullscreen_on_play',
        'sendspin.fullscreen_shortcut',
        'sendspin.fullscreen_motion',
        'sendspin.duck_percent',
        'sendspin.paused_hide_minutes',
        'sendspin.dismiss_keeps_playing',
        // The lyric system lives on the Dart side and reads both of these
        // live (the fetch checks the toggle per track, the view reads the
        // offset every tick). An offset being tuned by ear must not restart
        // the music it is tuned against.
        'sendspin.lyrics',
        'sendspin.lyrics_offset',
        // What Now Playing draws, and nothing the player does.
        'sendspin.visualizer',
        'sendspin.visualizer_style',
        'sendspin.visualizer_colors',
        'sendspin.visualizer_color',
        'sendspin.visualizer_intensity',
        'sendspin.visualizer_show_art',
        'sendspin.visualizer_button',
        'sendspin.visualizer_microphone',
        // Menu entries the kiosk drawer draws, and nothing the player does.
        'sendspin.ma_shortcut',
        'sendspin.ma_auto_close',
        'sendspin.ma_hide_close',
        'sendspin.ma_zoom',
        'sendspin.player_shortcut',
        // Where the hardware volume keys go and how far they step: read
        // per press, nothing the audio client holds.
        'sendspin.volume_keys',
        'sendspin.volume_key_step',
        // The follower's display name and the bookkeeping flag: neither
        // touches the audio client. The pick itself (sendspin.player)
        // is deliberately NOT here — it decides whether the local player
        // runs at all, so it goes through the restart below.
        'sendspin.player_name',
        'sendspin.sonos_hosts',
        'sendspin.sonos_group_volume',
        'sendspin.group_volume',
        'sendspin.ma_group_volume',
        'sendspin.show_inputs',
        'sendspin.show_bluetooth',
        'sendspin.speaker_pill',
        'sendspin.speaker_pill_players',
        'sendspin.queue_art',
        'sendspin.lyrics_enabled',
        'sendspin.lyrics_source',
        'sendspin.lyrics_fallback_ma',
        'sendspin.lyrics_hide_radio',
        'sendspin.player_active',
        'sendspin.kept_for',
        'sendspin.local_player_name',
        // Who the player is lent to. The pick the lend changes restarts
        // the client on its own when it has to; saving the lend must not,
        // or an alarm's music on this device lands while it reconnects.
        'sendspin.handoff',
      ];
      final relevant =
          e.key.startsWith('sendspin.') &&
              (e.key != defs.sendspinClientId.key || e.value == '') &&
              !uiOnly.contains(e.key) ||
          e.key == defs.deviceName.key;
      if (!relevant) return;
      // A new pick decides whether the client runs. Only a setting the
      // client was started with needs it restarted.
      if (e.key != defs.sendspinPlayer.key &&
          e.key != defs.sendspinPlayerSource.key) {
        _restartPending = true;
      }
      _restartDebounce?.cancel();
      _restartDebounce = Timer(const Duration(seconds: 1), () {
        final restart = _restartPending;
        _restartPending = false;
        _transition = _transition.then((_) => _syncLocal(restart: restart));
      });
    });

    commands.register(
      Command(
        name: 'mediaBorrow',
        description:
            'Lend the followed player to a feature: Now Playing follows '
            'the player given until mediaReturn with the same owner puts '
            'the one before back.',
        params: const {
          'owner': 'who borrows it, alarm for one',
          'player':
              "the player pick: '' for this device, else ma:, ha: or "
              'sonos: and its id',
          'name': 'the player name',
        },
        handler: (p) async {
          final owner = '${p['owner'] ?? ''}'.trim();
          if (owner.isEmpty) return const CommandResult.fail('no owner');
          final player = '${p['player'] ?? ''}'.trim();
          if (player.isEmpty && !_settings.get(defs.sendspinEnabled)) {
            return const CommandResult.fail(
              'this device has no Sendspin player',
            );
          }
          await handoff.borrow(owner, player, '${p['name'] ?? ''}');
          _syncVoiceActive();
          log.info(
            name,
            'player lent to $owner: ${player.isEmpty ? 'this device' : player}',
          );
          return const CommandResult.ok();
        },
      ),
    );
    commands.register(
      Command(
        name: 'mediaReturn',
        description:
            'Give back a player lent by mediaBorrow: the last owner out '
            'puts the player followed before back, unless keep is true.',
        params: const {
          'owner': 'who borrowed it',
          'keep':
              'true to end the lend while keeping the lent player followed',
        },
        handler: (p) async {
          final owner = '${p['owner'] ?? ''}'.trim();
          if (!handoff.owners.contains(owner)) return const CommandResult.ok();
          final keep = p['keep'] == true;
          await handoff.giveBack(owner, keep: keep);
          _syncVoiceActive();
          log.info(
            name,
            keep
                ? 'player lend ended by $owner (kept)'
                : 'player given back by $owner',
          );
          return const CommandResult.ok();
        },
      ),
    );
    commands.register(
      Command(
        name: 'albumArtCacheStats',
        description: 'Disk space used by cached queue artwork thumbnails.',
        handler: (_) async => CommandResult.ok(await queueArtworkCache.stats()),
      ),
    );
    commands.register(
      Command(
        name: 'clearAlbumArtCache',
        description: 'Clear queue artwork thumbnails from disk and memory.',
        handler: (_) async {
          await queueArtworkCache.clear();
          return CommandResult.ok(await queueArtworkCache.stats());
        },
      ),
    );

    commands.register(
      Command(
        name: 'sendspinPlayer',
        description:
            'The local Sendspin player: whether it is on and connected, its '
            'client id and name and the Music Assistant player and server '
            'it maps to.',
        handler: (_) async => CommandResult.ok(playerIdentity),
      ),
    );

    commands.register(
      Command(
        name: 'sendspinPairing',
        description:
            'The local Sendspin player pairing token and whether a server is '
            'paired with this device.',
        handler: (_) async => CommandResult.ok(pairing.value.toJson()),
      ),
    );

    commands.register(
      Command(
        name: 'sendspinStatus',
        description:
            'The Sendspin player status: connection, server, playback state, '
            'current track and volume.',
        handler: (_) async {
          // The cached snapshot lags fields only re-sent on events (sync
          // state); the bridge computes them live.
          var live = const <String, Object?>{};
          try {
            live = ((await _channel.invokeMethod<Map>('getStatus')) ?? const {})
                .cast<String, Object?>();
          } catch (_) {}
          final localCommands = _remote == null
              ? (live['supportedCommands'] ??
                    _status['supportedCommands'] ??
                    _localQueueSnapshot?['supportedCommands'])
              : null;
          return CommandResult.ok({
            'enabled': _settings.get(defs.sendspinEnabled),
            'running': _running,
            // The shown player's: the followed one while there is one.
            'playing': _remote == null
                ? _playing
                : nowPlaying.value?['playing'] == true,
            'fullscreenActive': fullscreenActive.value,
            if (_remote != null)
              'remotePlayer': _settings.get(defs.sendspinPlayerName),
            ..._status,
            for (final e in live.entries)
              if (!const {'title', 'artist', 'album'}.contains(e.key) ||
                  (_playing && e.value != null))
                e.key: e.value,
            if (localCommands != null)
              'supportedCommands': _offered(localCommands),
            // A followed player's track over the local client's, which
            // sits idle while another player is controlled: the shown
            // surfaces play from the snapshot, so the status says what
            // they show rather than an empty local queue.
            if (_remote != null)
              for (final e in (nowPlaying.value ?? const {}).entries)
                if (const {
                  'title',
                  'artist',
                  'album',
                  'artworkUrl',
                  'positionMs',
                  'durationMs',
                  'receivedAt',
                  'supportedCommands',
                  'shuffle',
                }.contains(e.key))
                  e.key: e.value,
            if (_remote != null && nowPlaying.value != null)
              'playbackState': nowPlaying.value!['playing'] == true
                  ? 'playing'
                  : 'paused',
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'sendspinArtwork',
        description:
            'The shown track\'s cover art, fetched by the device (which '
            'trusts the Sendspin and Music Assistant hosts a browser would '
            'not), as base64 with its URL. Fails with no track or no art.',
        handler: (_) async {
          final url = _shownArtworkUrl;
          if (url.isEmpty) return const CommandResult.fail('no artwork');
          final bytes = await loadArtwork(url);
          if (bytes == null || bytes.isEmpty) {
            return const CommandResult.fail('artwork could not be fetched');
          }
          return CommandResult.ok({'url': url, 'data': base64Encode(bytes)});
        },
      ),
    );

    commands.register(
      Command(
        name: 'showNowPlaying',
        description:
            'Bring the full-screen Now Playing view up now, paused with its '
            'play button when the music is. Nothing happens with no track '
            'loaded.',
        handler: (_) async {
          if (nowPlaying.value == null && queued.value == null) {
            return const CommandResult.fail('nothing to show');
          }
          await showFullscreen();
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'hideNowPlaying',
        description:
            'Dismiss the full-screen Now Playing view without stopping music '
            'or changing its saved settings.',
        handler: (_) async {
          if (_viewOnScreen) {
            return commands.execute('stopScreensaver', const {});
          }
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'sendspinControl',
        description:
            'Send a transport command to the Sendspin group this player '
            'belongs to or to the followed player when one is set (play, '
            'pause, toggle, next, previous). Toggle pauses a playing '
            'player and plays a paused one.',
        params: const {'command': 'play | pause | toggle | next | previous'},
        handler: (p) async {
          final ok = await control('${p['command'] ?? ''}');
          return ok
              ? const CommandResult.ok()
              : const CommandResult.fail('command not supported or not sent');
        },
      ),
    );

    commands.register(
      Command(
        name: 'mediaPlayerState',
        description:
            'What the followed player is doing: state (playing, paused or '
            'idle), title, artist and source, the player or app by name.',
        handler: (_) async => CommandResult.ok(mediaSummary),
      ),
    );

    commands.register(
      Command(
        name: 'mediaQueue',
        description:
            'The followed player\'s queue: list answers the playing track '
            'and the next ones, clear empties it.',
        params: const {
          'action': 'list | clear',
          'limit': 'up next, default 10',
        },
        handler: (p) async {
          if (!queueAvailable) {
            return const CommandResult.fail('the player has no queue');
          }
          if (p['action'] == 'clear') {
            return await clearQueue()
                ? const CommandResult.ok()
                : const CommandResult.fail('the queue could not be cleared');
          }
          await refreshQueue();
          final rows = queueItems.value;
          final at = rows.indexWhere((r) => r['current'] == true);
          final limit = (p['limit'] as num?)?.toInt() ?? 10;
          Map<String, Object?> brief(Map<String, Object?> r) => {
            'title': r['title'],
            if ('${r['artist'] ?? ''}'.isNotEmpty) 'artist': r['artist'],
          };
          final next = rows.sublist(at + 1);
          return CommandResult.ok({
            if (at >= 0) 'current': brief(rows[at]),
            'upNext': [for (final r in next.take(limit)) brief(r)],
            'upNextCount': next.length,
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'mediaVolume',
        description:
            'Set the followed player\'s volume to level (0 to 100), or move '
            'it by delta.',
        params: const {'level': '0 to 100', 'delta': 'a step up or down'},
        handler: (p) async {
          if (!volumeAvailable) {
            return const CommandResult.fail('the player takes no volume');
          }
          final level = p['level'];
          final delta = p['delta'];
          final base = volumeLevel;
          final target = level is num
              ? level.round()
              : delta is num && base != null
              ? base + delta.round()
              : null;
          if (target == null) {
            return const CommandResult.fail('level or delta is required');
          }
          final clamped = target.clamp(0, 100);
          return await setVolume(clamped)
              ? CommandResult.ok({'volume': clamped})
              : const CommandResult.fail('the volume could not be set');
        },
      ),
    );

    commands.register(
      Command(
        name: 'sendspinDiscover',
        description:
            'Scan the network for Sendspin servers (mDNS). Returns name, '
            'host, port and url per server found.',
        params: const {'timeoutMs': 'scan duration, default 3000'},
        handler: (p) async {
          try {
            final found = await _channel.invokeMethod<List<Object?>>(
              'discover',
              {'timeoutMs': (p['timeoutMs'] as num?)?.toInt() ?? 3000},
            );
            return CommandResult.ok(found ?? const []);
          } catch (e) {
            return CommandResult.fail('discovery failed: $e');
          }
        },
      ),
    );

    commands.register(
      Command(
        name: 'maValidate',
        description:
            "Check the Music Assistant address and token by opening its API "
            'and authenticating. Reports the server version on success.',
        handler: (_) async {
          final api = MusicAssistantApi(
            baseUrl: _settings.get(defs.sendspinMaUrl),
            token: _settings.get(defs.sendspinMaToken),
          );
          // 'auth' alone: it is the whole question being asked, and it needs
          // no scope, so a read-only token validates as happily as an admin
          // one.
          final result = await api.call('auth');
          if (!result.ok) {
            log.warn(
              name,
              'Music Assistant validation failed: ${result.error}',
            );
            return CommandResult.fail(result.error!);
          }
          final info = result.serverInfo;
          return CommandResult.ok({
            'version': info['server_version'],
            'schemaVersion': info['schema_version'],
            'name': info['name'],
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'mediaPlayers',
        description:
            'The players the Now Playing surfaces can follow, grouped by '
            'source: Music Assistant players, Home Assistant media players, '
            'Sonos rooms. Returns id, name, group and availability per '
            'player and a note per group that could not be listed. A player '
            'hidden in Music Assistant has hidden true. With '
            'source set, only that group. With speakers true, the Home '
            'Assistant group keeps Music Assistant\'s own entities, for '
            'pickers that play sounds on a player. With rooms true, the '
            'Sonos group lists every room on its own instead of one row '
            'per group, the way the speaker selection pill lists them. '
            'The device group lists the players running plugins add to this '
            'device\'s own.',
        params: const {
          'source': 'ma | ha | sonos | device, default all',
          'speakers': 'true to keep Music Assistant entities in ha',
          'rooms': 'true to list every Sonos room on its own',
        },
        handler: (p) async {
          final only = '${p['source'] ?? ''}'.trim();
          bool want(String group) => only.isEmpty || only == group;
          final players = <Map<String, Object?>>[
            // This device's players that running plugins offer.
            if (want('device'))
              for (final info in PluginPlayers.published.value.values)
                {
                  'id': info.pick,
                  'name': info.name,
                  'group': 'device',
                  'available': true,
                },
          ];
          final notes = <String, String>{};
          if (!want('ma')) {
            // Skipped.
          } else if (_maConfigured) {
            try {
              players.addAll(await _maPlayers());
            } catch (e) {
              notes['ma'] = '$e';
            }
          } else {
            notes['ma'] = 'Set up Music Assistant to list its players.';
          }
          final haUrl = defs.normalizeBaseUrl(_settings.get(defs.haUrl));
          final haToken = _settings.get(defs.haToken).trim();
          if (!want('ha')) {
            // Skipped.
          } else if (haUrl.isEmpty || haToken.isEmpty) {
            notes['ha'] = 'Connect Home Assistant to list its media players.';
          } else {
            try {
              players.addAll(
                await _haPlayers(
                  haUrl,
                  haToken,
                  withMusicAssistant: p['speakers'] == true,
                ),
              );
            } catch (e) {
              notes['ha'] = 'Home Assistant did not answer: $e';
            }
          }
          if (want('sonos')) {
            // The rooms of the speakers the Sonos page knows; the search
            // there finds new ones.
            final sonos = await _sonosPlayers(
              discover: false,
              rooms: p['rooms'] == true,
            );
            if (sonos.isEmpty) {
              notes['sonos'] =
                  'No Sonos speakers known yet. Find or add one on the '
                  'Sonos page.';
            }
            players.addAll(sonos);
          }
          return CommandResult.ok({'players': players, 'notes': notes});
        },
      ),
    );

    commands.register(
      Command(
        name: 'mediaPlayerSet',
        description:
            'Follow a player: the source (device, home_assistant, '
            'music_assistant or sonos) and the player by name or id, the '
            'way the Media Player page picks one. The device source puts '
            'this device back on its own Sendspin player, with player '
            'media_session on whichever app plays on the device, with '
            'player airplay on its AirPlay receiver, or with a plugin '
            'player\'s id or name on that player.',
        params: const {
          'source': 'device | home_assistant | music_assistant | sonos',
          'player': 'the player name, or its id',
        },
        handler: (p) async {
          final source = sourceKey('${p['source'] ?? ''}');
          if (source == null) return const CommandResult.fail('unknown source');
          if (source.isEmpty) {
            final player = '${p['player'] ?? ''}';
            final session = isLocalSessionName(player);
            final airplay = player.trim().toLowerCase() == airplayPick;
            final plugin = pluginPlayerNamed(player);
            // A plugin player named by its pick while its plugin is not
            // running: the pick stays and plays once the plugin publishes it.
            final unpublished =
                plugin == null && PluginPlayers.parse(player.trim()) != null;
            final (pick, id, name) = session
                ? (localSessionPick, 'media_session', localSessionName)
                : airplay
                ? (airplayPick, airplayPick, airplayName)
                : plugin != null
                ? (plugin.pick, plugin.pick, plugin.name)
                : unpublished
                ? (
                    player.trim(),
                    player.trim(),
                    _settings.get(defs.sendspinPlayer) == player.trim()
                        ? _settings.get(defs.sendspinPlayerName)
                        : player.trim(),
                  )
                : ('', '', '');
            await _settings.set(defs.sendspinPlayerSource, '');
            await Future<void>.delayed(Duration.zero);
            await _settings.set(defs.sendspinPlayer, pick);
            await _settings.set(defs.sendspinPlayerName, name);
            return CommandResult.ok({
              'source': 'device',
              'id': id,
              'name': name,
            });
          }
          final wanted = '${p['player'] ?? ''}'.trim();
          if (wanted.isEmpty) return const CommandResult.fail('no player');
          final listed = await commands.execute('mediaPlayers', {
            'source': source,
          });
          final rows = ((listed.data as Map?)?['players'] as List? ?? const [])
              .whereType<Map>()
              .toList();
          final match = pickPlayer(rows, wanted);
          if (match == null) {
            return CommandResult.fail('no $wanted among the $source players');
          }
          final id = '${match['id']}';
          final name = '${match['name']}';
          // The source first, so the pick that follows is one of its own
          // and the reconcile that trails a source change has nothing to
          // clear.
          await _settings.set(defs.sendspinPlayerSource, source);
          await Future<void>.delayed(Duration.zero);
          await _settings.set(defs.sendspinPlayer, id);
          await _settings.set(defs.sendspinPlayerName, name);
          await _settings.set(defs.sendspinPlayerActive, true);
          return CommandResult.ok({
            'source': sourceLabel(source),
            'id': id.substring(id.indexOf(':') + 1),
            'name': name,
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'mediaPlayerMove',
        description:
            'Move the music of the followed player to another Music '
            'Assistant player. The queue keeps its place and plays on only '
            'if it was playing. The followed player stays the same. Works '
            'while the followed player is a Music Assistant player or this '
            'device\'s own with something in its queue.',
        params: const {'player': 'the Music Assistant player, by name or id'},
        handler: (p) async {
          final wanted = '${p['player'] ?? ''}'.trim();
          if (wanted.isEmpty) return const CommandResult.fail('no player');
          final listed = await commands.execute('mediaPlayers', const {
            'source': 'ma',
          });
          final data = (listed.data as Map?) ?? const {};
          final rows = (data['players'] as List? ?? const [])
              .whereType<Map>()
              .toList();
          final match = pickPlayer(rows, wanted);
          if (match == null) {
            final note = (data['notes'] as Map?)?['ma'];
            return CommandResult.fail(
              note is String && rows.isEmpty
                  ? note
                  : 'no $wanted among the ma players',
            );
          }
          final id = '${match['id']}';
          final error = await moveMusic(id);
          if (error != null) return CommandResult.fail(error);
          return CommandResult.ok({
            'source': sourceLabel('ma'),
            'id': id.substring(id.indexOf(':') + 1),
            'name': '${match['name']}',
          });
        },
      ),
    );

    commands.register(
      Command(
        name: 'sonosSpeakers',
        description:
            'The Sonos speakers this device knows, by room: id, name and '
            'address. With discover, a search on the network first.',
        params: const {'discover': 'true to search the network first'},
        handler: (p) async {
          if (p['discover'] == true) {
            await _sonosPlayers(discover: true);
          }
          return CommandResult.ok(_sonosSpeakerRows());
        },
      ),
    );

    commands.register(
      Command(
        name: 'sonosForget',
        description:
            'Forget a Sonos speaker the device knows, by id, with the rest '
            'of its household. The pick is cleared if it was one of them.',
        params: const {'id': 'the speaker id (RINCON_...)'},
        handler: (p) async {
          final id = '${p['id'] ?? ''}'.trim();
          final hosts = _sonosHosts;
          if (!hosts.containsKey(id)) {
            return const CommandResult.fail('unknown');
          }
          // The whole household goes, the mirror of Add: any room left
          // behind would list the household again on the next read and
          // bring the forgotten one back with it.
          final gone = {id};
          try {
            final groups = await _sonosGroupsAt(hosts[id]!['host'] ?? '');
            for (final g in groups) {
              for (final m in g.members) {
                gone.add(m.uuid);
              }
            }
          } catch (_) {
            // A speaker that does not answer is forgotten on its own.
          }
          hosts.removeWhere((uuid, _) => gone.contains(uuid));
          await _settings.set(defs.sendspinSonosHosts, jsonEncode(hosts));
          // A forgotten room that was the pick leaves nothing to follow:
          // the pick goes with it, so the Player row asks again instead
          // of naming a speaker the page no longer lists.
          final picked = _source;
          if (picked.kind == PlayerSourceKind.sonos &&
              gone.contains(picked.id)) {
            await _settings.set(defs.sendspinPlayer, '');
            await _settings.set(defs.sendspinPlayerName, '');
          }
          return CommandResult.ok(_sonosSpeakerRows());
        },
      ),
    );

    commands.register(
      Command(
        name: 'sonosAdd',
        description:
            'Remember a Sonos speaker by address, for a speaker discovery '
            'cannot reach (another VLAN) and list the rooms of its '
            'household.',
        params: const {'host': 'the speaker address, without a port'},
        handler: (p) async {
          final host = '${p['host'] ?? ''}'.trim().replaceAll(
            RegExp(r'^https?://|[:/].*$'),
            '',
          );
          if (host.isEmpty) return const CommandResult.fail('no address');
          try {
            final groups = await _sonosGroupsAt(host);
            if (groups.isEmpty) {
              return const CommandResult.fail('The speaker listed no rooms.');
            }
            await _rememberSonos(groups);
            return CommandResult.ok(_sonosRows(groups));
          } catch (e) {
            log.warn(name, 'Sonos at $host: $e');
            return CommandResult.fail('No Sonos answered at $host.');
          }
        },
      ),
    );

    _syncFlags();
    _transition = _transition.then((_) => _syncLocal());
    _syncRemote();
  }

  /// Whether anything that ducks the music is going on: a voice turn,
  /// an announcement, an alarm ringing its tone. A ringing alarm whose
  /// music this is does not duck it: the player is lent to the alarm
  /// then, and the music is what rings.
  void _syncVoiceActive() {
    final active = _duckReasons.isNotEmpty;
    if (active == voiceActive.value) {
      // Another holder joined a companion session: the speaker left to
      // the kiosk this screen shows is lowered here from now on.
      if (active) {
        unawaited(
          _remoteDucker?.update(
            active: true,
            factor: _settings.get(defs.sendspinDuckPercent) / 100.0,
          ),
        );
      }
      return;
    }
    voiceActive.value = active;
    _syncDucking();
  }

  /// What holds the music down now.
  Iterable<String> get _duckReasons {
    final alarmMusic = handoff.owners.contains('alarm');
    return _voiceReasons.where((r) => !(alarmMusic && r == 'alarm'));
  }

  /// The followed player's level as a voice turn would lower it, or null
  /// when the player reports none or takes no volume.
  int? get _remoteDuckLevel {
    final snapshot = _remoteVolumeSnapshot;
    final volume = snapshot?['volume'];
    final supported = snapshot?['supportedCommands'];
    if (volume is! num || supported is! List || !supported.contains('volume')) {
      return null;
    }
    return volume.round().clamp(0, 100);
  }

  /// The speakers a voice turn on this kiosk lowers, for the companion
  /// screens that hold the same turn: each Sonos room as `sonos:<id>`, a
  /// Home Assistant or Music Assistant player as the pick is stored.
  /// Empty for this device's own players and while nothing is lowered.
  List<String> get duckTargets {
    final remote = _remote;
    final source = _source;
    if (remote == null ||
        source.isLocal ||
        _deviceOnly(source.kind) ||
        _remoteDuckLevel == null) {
      return const [];
    }
    if (remote is SonosPlayer) {
      return [for (final room in remote.duckingRooms) 'sonos:$room'];
    }
    return [source.value];
  }

  /// The speakers left to the kiosk this companion screen shows, which
  /// lowers them itself for the turn held here. Lowered here as well,
  /// the level captured would be the one that kiosk had lowered already
  /// and the turn would end on it (issue #1835). Empty once anything
  /// else holds the music down, such as a timer ringing here.
  Set<String> get _leftToKiosk {
    if (_duckReasons.any((r) => r != VoiceInteractionChanged.companionReason)) {
      return const {};
    }
    return companionDucks?.call() ?? const {};
  }

  /// Lends the followed player to an alarm and takes it back.
  late final handoff = PlayerHandoff(
    read: () => (
      source: _settings.get(defs.sendspinPlayerSource),
      player: _settings.get(defs.sendspinPlayer),
      name: _settings.get(defs.sendspinPlayerName),
    ),
    follow: _follow,
    load: () => _settings.get(defs.sendspinHandoff),
    save: (json) => _settings.set(defs.sendspinHandoff, json),
  );

  /// Follow [p] the way the Media Player page picks one: the source first,
  /// so the pick that follows is one of its own and the reconcile that
  /// trails a source change has nothing to clear.
  Future<void> _follow(FollowedPlayer p) async {
    await _settings.set(defs.sendspinPlayerSource, p.source);
    await Future<void>.delayed(Duration.zero);
    await _settings.set(defs.sendspinPlayer, p.player);
    await _settings.set(defs.sendspinPlayerName, p.name);
    if (p.source.isNotEmpty) {
      await _settings.set(defs.sendspinPlayerActive, true);
    }
  }

  /// The player the surfaces are set to follow.
  PlayerSource get _source =>
      PlayerSource.parse(_settings.get(defs.sendspinPlayer));

  /// The Sonos speakers this device knows: id to host and room name.
  Map<String, Map<String, String>> get _sonosHosts {
    try {
      final decoded = jsonDecode(_settings.get(defs.sendspinSonosHosts));
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is Map)
            '${e.key}': {
              'host': '${(e.value as Map)['host'] ?? ''}',
              'name': '${(e.value as Map)['name'] ?? ''}',
            },
      };
    } catch (_) {
      return {};
    }
  }

  /// Remember every room of the households in [groups], so the picker
  /// lists them without a search next time and a followed room keeps
  /// its address.
  Future<void> _rememberSonos(List<SonosGroup> groups) async {
    final hosts = _sonosHosts;
    for (final g in groups) {
      for (final m in g.members) {
        hosts[m.uuid] = {'host': m.host, 'name': m.name};
      }
    }
    final encoded = jsonEncode(hosts);
    if (encoded != _settings.get(defs.sendspinSonosHosts)) {
      await _settings.set(defs.sendspinSonosHosts, encoded);
    }
  }

  /// Picker rows for [groups]: one per group, named the way the Sonos
  /// app names it, its coordinator's room the pick.
  static List<Map<String, Object?>> _sonosRows(List<SonosGroup> groups) =>
      [
        for (final g in groups)
          {
            'id': 'sonos:${g.leader.uuid}',
            'name': g.name,
            'sub': g.leader.host,
            'group': 'sonos',
            'available': true,
          },
      ]..sort(
        (a, b) => '${a['name']}'.toLowerCase().compareTo(
          '${b['name']}'.toLowerCase(),
        ),
      );

  /// Picker rows for every room of [groups] on its own, the rows the
  /// speaker selection pill's menu shows for a followed Sonos room.
  static List<Map<String, Object?>> _sonosRoomRows(List<SonosGroup> groups) =>
      [
        for (final g in groups)
          for (final m in g.members)
            {
              'id': 'sonos:${m.uuid}',
              'name': m.name,
              'sub': m.host,
              'group': 'sonos',
              'available': true,
            },
      ]..sort(
        (a, b) => '${a['name']}'.toLowerCase().compareTo(
          '${b['name']}'.toLowerCase(),
        ),
      );

  /// The Sonos groups on the network: the households of every speaker
  /// this device knows, plus, with [discover], whatever answers a
  /// multicast search on the tablet's own VLAN. One topology read per
  /// household answers for all its rooms. With [rooms], a row per room
  /// instead of per group.
  Future<List<Map<String, Object?>>> _sonosPlayers({
    required bool discover,
    bool rooms = false,
  }) async {
    final hosts = <String>{
      for (final h in _sonosHosts.values)
        if (h['host']!.isNotEmpty) h['host']!,
    };
    if (discover) hosts.addAll(await SonosClient.discover());
    final seen = <String>{};
    final groups = <SonosGroup>[];
    for (final host in hosts) {
      if (seen.contains(host)) continue;
      try {
        final found = await _sonosGroupsAt(host);
        for (final g in found) {
          for (final m in g.members) {
            seen.add(m.host);
          }
          if (!groups.any((x) => x.leader.uuid == g.leader.uuid)) {
            groups.add(g);
          }
        }
      } catch (e) {
        log.warn(name, 'Sonos at $host did not answer: $e');
      }
    }
    if (groups.isNotEmpty) await _rememberSonos(groups);
    return rooms ? _sonosRoomRows(groups) : _sonosRows(groups);
  }

  /// Another source is picked, whether or not a player of it is yet, or
  /// its system reachable: the device is a remote control from the
  /// source pick on.
  bool get _remotePicked =>
      _settings.get(defs.sendspinPlayerSource).isNotEmpty || !_source.isLocal;

  /// A remote pick means the device is a remote control, not a player:
  /// the local client stays down so Music Assistant shows this device
  /// offline rather than as a speaker nobody should queue to. The exception
  /// is a followed group this device is in, which needs it to play.
  bool get _localWanted =>
      _settings.get(defs.sendspinEnabled) && (!_remotePicked || _keptForPick);

  /// Whether the last read found this device in the followed player's group.
  bool get _keptForPick {
    final kept = _settings.get(defs.sendspinKeptFor);
    return kept.isNotEmpty && kept == _source.value;
  }

  /// Bring the local client in line with the pick. [restart] also restarts
  /// a client that keeps running, for a setting it was started with.
  Future<void> _syncLocal({bool restart = false}) async {
    await _readGroupHold();
    final want = _localWanted;
    if (restart || !want) await _stop();
    if (want && !_running) await _start();
  }

  /// Ask Music Assistant whether the followed player's group has this
  /// device in it. No answer keeps what was known for this pick.
  Future<void> _readGroupHold() async {
    final source = _source;
    final clientId = _settings.get(defs.sendspinClientId).trim();
    var kept = '';
    if (source.kind == PlayerSourceKind.musicAssistant &&
        source.id.isNotEmpty &&
        _settings.get(defs.sendspinEnabled) &&
        _maConfigured &&
        clientId.isNotEmpty) {
      final holds = await _api().groupHolds(
        source.id,
        clientId,
        ownName: _settings.get(defs.sendspinLocalPlayerName),
      );
      if (holds == null) {
        log.warn(name, 'no group read for ${source.value}');
        return;
      }
      if (holds) kept = source.value;
    }
    if (kept == _settings.get(defs.sendspinKeptFor)) return;
    if (kept.isNotEmpty) {
      log.info(name, 'this device is in $kept: the player stays on');
    }
    await _settings.set(defs.sendspinKeptFor, kept);
  }

  /// Keep the pick of the source: a source switched back to this device
  /// drops the pick, a source switched to another system drops a pick
  /// that belongs elsewhere.
  Future<void> _reconcilePick() async {
    final sourceKey = _settings.get(defs.sendspinPlayerSource);
    final picked = _source;
    final kind = switch (sourceKey) {
      'ha' => PlayerSourceKind.homeAssistant,
      'ma' => PlayerSourceKind.musicAssistant,
      'sonos' => PlayerSourceKind.sonos,
      _ => PlayerSourceKind.local,
    };
    if (picked.isLocal || picked.kind == kind) return;
    // This device's other players: the apps playing on it and the
    // AirPlay receiver.
    if (kind == PlayerSourceKind.local && _deviceOnly(picked.kind)) {
      return;
    }
    await _settings.set(defs.sendspinPlayer, '');
    await _settings.set(defs.sendspinPlayerName, '');
  }

  /// Whether [kind] is one of this device's own players other than the
  /// Sendspin player, which only the device source offers.
  static bool _deviceOnly(PlayerSourceKind kind) =>
      kind == PlayerSourceKind.plugin ||
      kind == PlayerSourceKind.airplay ||
      kind == PlayerSourceKind.mediaSession;

  /// One topology read from the speaker at [host], its connections
  /// dropped after.
  static Future<List<SonosGroup>> _sonosGroupsAt(String host) async {
    final client = SonosClient(host);
    try {
      return await client.zoneGroups();
    } finally {
      client.close();
    }
  }

  /// The known speakers by room, for the Sonos page.
  List<Map<String, Object?>> _sonosSpeakerRows() =>
      [
        for (final e in _sonosHosts.entries)
          {'id': e.key, 'name': e.value['name'], 'host': e.value['host']},
      ]..sort(
        (a, b) => '${a['name']}'.toLowerCase().compareTo(
          '${b['name']}'.toLowerCase(),
        ),
      );

  /// The source key behind a name an action or automation uses: the
  /// setting's own keys, the readable forms and a few spellings people
  /// reach for. Empty is this device; null is nothing known.
  static String? sourceKey(String name) {
    final n = name.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    return switch (n) {
      '' || 'device' || 'this_device' || 'local' || 'sendspin' => '',
      'ha' || 'home_assistant' || 'homeassistant' => 'ha',
      'ma' || 'music_assistant' || 'musicassistant' => 'ma',
      'sonos' => 'sonos',
      _ => null,
    };
  }

  /// The readable form of a source key, what the actions answer with.
  static String sourceLabel(String key) => switch (key) {
    'ha' => 'home_assistant',
    'ma' => 'music_assistant',
    'sonos' => 'sonos',
    _ => 'device',
  };

  /// The pick that follows whichever app plays on this device: the device
  /// source's other player beside its own Sendspin one.
  static const localSessionPick = 'session:${SessionPlayer.anyApp}';

  /// What the pick is called where it is stored and shown.
  static const localSessionName = 'Local Media Session';

  /// The pick that plays what an iPhone, iPad or Mac sends to this
  /// device's AirPlay receiver: the device source's third player.
  static const airplayPick = 'airplay';

  /// What that pick is called, a name no language translates.
  static const airplayName = 'AirPlay';

  /// The running plugin player [name] names: its pick, the name the
  /// picker shows or its own title, case aside.
  static PluginPlayerInfo? pluginPlayerNamed(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    final players = PluginPlayers.published.value.values;
    return players
            .where(
              (p) =>
                  p.pick.toLowerCase() == n ||
                  p.pick.substring(PluginPlayers.prefix.length).toLowerCase() ==
                      n,
            )
            .firstOrNull ??
        players.where((p) => p.name.toLowerCase() == n).firstOrNull ??
        players.where((p) => p.title.toLowerCase() == n).firstOrNull;
  }

  /// Whether an action's player names the local media session rather
  /// than the Sendspin player.
  static bool isLocalSessionName(String name) {
    final n = name.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    return n == 'media_session' ||
        n == 'local_media_session' ||
        n == 'session' ||
        n == localSessionPick;
  }

  /// The row of [rows] (mediaPlayers answers) that [wanted] names: its id
  /// with or without the source prefix, or its name, case aside. Two
  /// players of one name: the available one, else the first.
  static Map<String, Object?>? pickPlayer(List<Map> rows, String wanted) {
    final w = wanted.trim().toLowerCase();
    Map<String, Object?>? cast(Map? m) => m?.cast<String, Object?>();
    for (final r in rows) {
      final id = '${r['id']}';
      final bare = id.substring(id.indexOf(':') + 1);
      if (id.toLowerCase() == w || bare.toLowerCase() == w) return cast(r);
    }
    final named = rows.where((r) => '${r['name']}'.toLowerCase() == w);
    return cast(
      named.where((r) => r['available'] != false).firstOrNull ??
          named.firstOrNull,
    );
  }

  /// Music Assistant's players, for the picker. This device's own player
  /// has no business in the list: "This device" already is that choice,
  /// and picking it remotely would take offline the very player being
  /// followed. Music Assistant knows it by the Sendspin client id, bare or
  /// behind a universal player: [MusicAssistantApi.standsFor]. The players
  /// Music Assistant hides stay in, marked: voice requests, moves and
  /// automations name their player out of this list, so each picker leaves
  /// them out itself (issue #2184).
  Future<List<Map<String, Object?>>> _maPlayers() async {
    final result = await _api().call('players/all');
    if (!result.ok) throw StateError(result.error ?? 'no answer');
    final selfId = _settings.get(defs.sendspinClientId).trim();
    final all = ((result.result as List?) ?? const []).whereType<Map>();
    for (final p in all) {
      if (MusicAssistantApi.standsFor(p, selfId)) {
        final ownId = '${p['player_id'] ?? ''}'.trim();
        if (ownId.isNotEmpty) _knownOwnMaPlayerId = ownId;
        break;
      }
    }
    return all
        .where((p) => p['enabled'] != false)
        .where((p) => !MusicAssistantApi.standsFor(p, selfId))
        .map(
          (p) => <String, Object?>{
            'id': 'ma:${p['player_id'] ?? ''}',
            'name': '${p['display_name'] ?? p['name'] ?? p['player_id']}',
            'group': 'ma',
            'available': p['available'] == true,
            if (MusicAssistantApi.isHidden(p)) 'hidden': true,
          },
        )
        .toList()
      ..sort(
        (a, b) => '${a['name']}'.toLowerCase().compareTo(
          '${b['name']}'.toLowerCase(),
        ),
      );
  }

  /// Home Assistant's media players, for the picker, every one of them
  /// treated alike. This device's own entities stay out: the Voice
  /// Satellite player and the Music Assistant wrapper of the local
  /// player both wear the device's name.
  Future<List<Map<String, Object?>>> _haPlayers(
    String baseUrl,
    String token, {
    bool withMusicAssistant = false,
  }) async {
    final own = {
      _settings.get(defs.deviceName).trim().toLowerCase(),
      _settings.get(defs.sendspinLocalPlayerName).trim().toLowerCase(),
    }..remove('');
    final players = await HaRemotePlayer.listMediaPlayers(
      baseUrl: baseUrl,
      token: token,
      withMusicAssistant: withMusicAssistant,
    );
    return [
      for (final p in players)
        if (!own.contains('${p['name']}'.toLowerCase()))
          {
            'id': 'ha:${p['id']}',
            'name': p['name'],
            'sub': p['id'],
            'group': 'ha',
            'available': p['available'],
          },
    ];
  }

  /// Keep the card-surface flag (sendspin.player_active) true whenever the
  /// card has a source — the local player enabled, or a remote player
  /// followed — so the player-UI settings rows can gate on one key.
  void _syncFlags() {
    final active = _settings.get(defs.sendspinEnabled) || _remotePicked;
    if (_settings.get(defs.sendspinPlayerActive) != active) {
      unawaited(_settings.set(defs.sendspinPlayerActive, active));
    }
  }

  void _syncDucking() {
    final factor = _settings.get(defs.sendspinDuckPercent) / 100.0;
    // Keep the local engine's gain in sync even while it is offline so
    // selecting this device in the middle of a voice turn starts quietly.
    unawaited(
      _channel
          .invokeMethod('duck', {'factor': voiceActive.value ? factor : 1.0})
          .catchError((_) {}),
    );
    unawaited(_remoteDucker?.update(active: voiceActive.value, factor: factor));
    // The AirPlay receiver plays out of this device like the local player
    // and ducks on the same factor, whether or not a sender plays.
    unawaited(AirPlayManager.duck(voiceActive.value ? factor : 1.0));
    // And so does every plugin player's output.
    unawaited(PluginPlayers.duck(voiceActive.value ? factor : 1.0));
  }

  Future<void> _retireRemote(RemotePlayer remote, VolumeDucker? ducker) async {
    try {
      await ducker?.close();
    } finally {
      try {
        await remote.stop();
      } catch (error) {
        log.warn(name, 'old player connection could not close: $error');
      }
    }
  }

  /// Bring the remote follower in line with the settings: build one when a
  /// player is picked (and the server is configured), tear it down when
  /// the pick is cleared, rebuild it when the pick or the credentials
  /// change — and never touch a healthy one otherwise.
  void _syncRemote() {
    final source = _source;
    final maUrl = _settings.get(defs.sendspinMaUrl).trim();
    final maToken = _settings.get(defs.sendspinMaToken).trim();
    final haUrl = defs.normalizeBaseUrl(_settings.get(defs.haUrl));
    final haToken = _settings.get(defs.haToken).trim();
    final sonosHost = _sonosHosts[source.id]?['host'] ?? '';
    final want = switch (source.kind) {
      PlayerSourceKind.local => false,
      PlayerSourceKind.musicAssistant =>
        source.id.isNotEmpty && maUrl.isNotEmpty && maToken.isNotEmpty,
      PlayerSourceKind.homeAssistant =>
        source.id.isNotEmpty && haUrl.isNotEmpty && haToken.isNotEmpty,
      PlayerSourceKind.sonos => source.id.isNotEmpty && sonosHost.isNotEmpty,
      PlayerSourceKind.mediaSession => source.id.isNotEmpty,
      PlayerSourceKind.airplay => true,
      PlayerSourceKind.plugin => PluginPlayers.parse(source.value) != null,
    };
    final showInputs = _settings.get(defs.sendspinShowInputs);
    final showBluetooth = _settings.get(defs.sendspinShowBluetooth);
    final key = want
        ? switch (source.kind) {
            PlayerSourceKind.musicAssistant =>
              'ma|${source.id}|$maUrl|$maToken|$showInputs|$showBluetooth',
            PlayerSourceKind.homeAssistant =>
              'ha|${source.id}|$haUrl|$haToken|$showInputs|$showBluetooth',
            PlayerSourceKind.sonos =>
              'sonos|${source.id}|$sonosHost|'
                  '${_settings.get(defs.sendspinSonosGroupVolume)}|$showInputs|$showBluetooth',
            PlayerSourceKind.mediaSession => 'session|${source.id}',
            PlayerSourceKind.airplay => 'airplay',
            PlayerSourceKind.plugin => source.value,
            _ => '',
          }
        : '';
    if (key == _remoteKey) return;
    _remoteKey = key;
    final old = _remote;
    final oldDucker = _remoteDucker;
    _remote = null;
    _remoteDucker = null;
    _remoteVolumeSnapshot = null;
    if (old != null) {
      final retiring = _retireRemote(old, oldDucker);
      _retiringRemotes.add(retiring);
      unawaited(retiring.whenComplete(() => _retiringRemotes.remove(retiring)));
      // Whatever the remote showed is over; the local player's own state
      // repopulates the card (or clears it) through the normal path.
      _setNowPlaying(null);
      _publishNowPlaying();
    }
    if (!want) return;
    // The local card hands the screen over to the remote one.
    _setNowPlaying(null);
    queued.value = null;
    lyrics.value = const [];
    _lyricsKey = '';
    late final RemotePlayer remote;
    void snapshot(Map<String, Object?>? value) {
      if (identical(_remote, remote)) _onRemoteSnapshot(value);
    }

    remote = switch (source.kind) {
      PlayerSourceKind.homeAssistant => haRemoteFactory(
        baseUrl: haUrl,
        token: haToken,
        entityId: source.id,
        onSnapshot: snapshot,
        log: log,
        showInputs: showInputs,
        showBluetooth: showBluetooth,
      ),
      PlayerSourceKind.sonos => sonosRemoteFactory(
        host: sonosHost,
        uuid: source.id,
        onSnapshot: snapshot,
        log: log,
        groupVolume: _settings.get(defs.sendspinSonosGroupVolume),
        showInputs: showInputs,
        showBluetooth: showBluetooth,
      ),
      PlayerSourceKind.mediaSession => sessionRemoteFactory(
        package: source.id,
        onSnapshot: snapshot,
        log: log,
      ),
      PlayerSourceKind.airplay => AirPlayPlayer(onSnapshot: snapshot),
      PlayerSourceKind.plugin => PluginRemotePlayer(
        pick: source.value,
        onSnapshot: snapshot,
        onUnavailable: _publishMediaSummary,
      ),
      _ => remoteFactory(
        baseUrl: maUrl,
        token: maToken,
        playerId: source.id,
        onSnapshot: snapshot,
        log: log,
        showInputs: showInputs,
        showBluetooth: showBluetooth,
      ),
    };
    _remote = remote;
    // A group edited in Music Assistant may take this device in or out.
    if (remote is MaRemotePlayer) {
      remote.members.addListener(() {
        if (!identical(_remote, remote)) return;
        _transition = _transition.then((_) => _syncLocal());
      });
    }
    _remoteDucker = VolumeDucker(
      capture: () async {
        final volume = _remoteDuckLevel;
        if (volume == null) return null;
        final left = _leftToKiosk;
        if (remote is SonosPlayer) {
          final skip = {
            for (final target in left)
              if (target.startsWith('sonos:')) target.substring(6),
          };
          // Every room is that kiosk's: nothing to read.
          if (skip.containsAll(remote.duckingRooms)) return null;
          return remote.captureDuckingVolumes(skip: skip);
        }
        if (left.contains(source.value)) return null;
        return [DuckingVolume(volume, remote.setVolume)];
      },
      onError: (error) =>
          log.warn(name, 'voice volume adjustment failed: $error'),
    );
    void start() {
      if (!identical(_remote, remote)) return;
      remote.start();
      _syncDucking();
    }

    // A replacement may point at the same speaker with new settings.
    // Finish restoring it before the replacement captures its volume.
    if (_retiringRemotes.isEmpty) {
      start();
    } else {
      unawaited(Future.wait(_retiringRemotes.toList()).then((_) => start()));
    }
    log.info(name, 'following player ${source.value}');
  }

  void _onRemoteSnapshot(Map<String, Object?>? snapshot) {
    // A follower being torn down may answer one last time.
    if (_remote == null) return;
    _remoteVolumeSnapshot = snapshot;
    // A level set by someone else during a voice turn, such as a voice
    // command for this speaker's volume, stays at the end of the turn.
    if (snapshot?['volume'] case final num volume) {
      _remoteDucker?.report(volume.round().clamp(0, 100));
    }
    unawaited(
      _remoteDucker?.update(
        active: voiceActive.value,
        factor: _settings.get(defs.sendspinDuckPercent) / 100.0,
      ),
    );
    // A source that keeps its own favorites says so in the snapshot; the
    // heart follows it rather than Music Assistant's library.
    if (_remote is SonosPlayer) {
      favorite.value = snapshot?['favorite'] as bool?;
    }
    final normalVolume = _remoteDucker?.volume;
    final shown = snapshot == null || normalVolume == null
        ? snapshot
        : {...snapshot, 'volume': normalVolume};
    // A track the player only holds, with nothing played yet: the one a
    // play would start, so it goes where the local player's waiting track
    // goes and no card or view comes up. Whichever gets the track is set
    // first, so a surface that reads both never sees neither.
    if (shown?['held'] == true) {
      queued.value = shown;
      _setNowPlaying(null);
    } else {
      _setNowPlaying(shown);
      queued.value = null;
    }
    _syncQueuePoll();
    unawaited(_refreshLyrics());
  }

  /// An album cover came in after the panel listed the queue: list it
  /// again, now with that album's rows drawn.
  void _onAirPlayCover() {
    if (_remote is AirPlayPlayer && _queueWanted) unawaited(refreshQueue());
  }

  @override
  Future<void> dispose() async {
    AirPlayManager.albumCoverAdded.removeListener(_onAirPlayCover);
    nowPlaying.removeListener(_remoteMediaChanged);
    queued.removeListener(_remoteMediaChanged);
    nowPlaying.removeListener(_publishMediaSummary);
    _restartDebounce?.cancel();
    _pausedHoldTimer?.cancel();
    _queuePoll?.cancel();
    _clearedGrace?.cancel();
    final watcher = _watcher;
    _watcher = null;
    await watcher?.stop();
    final remote = _remote;
    final ducker = _remoteDucker;
    _remote = null;
    _remoteDucker = null;
    if (remote != null) await _retireRemote(remote, ducker);
    await Future.wait(_retiringRemotes.toList());
    await _stop();
  }

  /// Bring back a queue this app session has never seen (issue #178).
  ///
  /// On connect the Sendspin server announces nothing about a queue that is
  /// not playing, so after an app restart a paused Music Assistant queue is
  /// invisible here: [nowPlaying] stays null and the reveal gesture has no
  /// card to reveal, even though the queue sits in Music Assistant ready to
  /// resume. Music Assistant does know, so when the reveal fires with
  /// nothing to show, ask it for this player's active queue and surface a
  /// paused card from the answer. Play on that card goes through the normal
  /// control channel, and live metadata takes over from there.
  ///
  /// A playing queue is left alone: its metadata is already streaming in,
  /// and a card conjured a moment earlier would only fight it.
  Future<void> _recoverQueue() async {
    // Following a remote player: its follower already holds the live
    // queue, so the reveal just asks it to surface a paused one.
    if (_remote case final remote?) {
      if (nowPlaying.value == null) remote.reveal();
      return;
    }
    if (nowPlaying.value != null || _playing || _recovering || !_running) {
      return;
    }
    _recovering = true;
    try {
      final track = await _api().fetchActiveQueueTrack(
        playerId: _localMaPlayerId,
      );
      // The world may have moved on while Music Assistant was answering.
      if (nowPlaying.value != null || _playing || !_running) return;
      if (track == null) {
        log.info(name, 'show player: no queue to recover from Music Assistant');
        return;
      }
      if (track['state'] == 'playing') return;
      _localQueueSnapshot = track;
      _localRadio = track['mediaType'] == 'radio';
      _status = {
        ..._status,
        for (final e in track.entries)
          if (e.key != 'state' &&
              e.key != 'positionAtMs' &&
              e.key != 'playbackSpeed')
            e.key: e.value,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
      };
      _uiPlaying = false;
      _publishNowPlaying();
      _setNowPlaying({..._status, 'playing': false});
      log.info(
        name,
        'recovered the paused queue from Music Assistant: '
        '${track['artist'] ?? '?'} - ${track['title']}',
      );
      unawaited(_refreshLyrics());
    } finally {
      _recovering = false;
    }
  }

  /// Group transport control (the controller role). False when the server
  /// does not support the command or nothing is connected. With a remote
  /// player followed, the command goes to Music Assistant for that player
  /// instead of into the local Sendspin group. `toggle` pauses what plays
  /// and plays what does not (issue #843), read from the same state the
  /// Now Playing button reads.
  Future<bool> control(String command) async {
    if (command == 'toggle') {
      command =
          (_remote == null ? _playing : nowPlaying.value?['playing'] == true)
          ? 'pause'
          : 'play';
    }
    if (_remote case final remote?) return remote.control(command);
    if (command == 'previous') _jumpSent();
    // While the local stream is stopped, a Sendspin protocol player behind a
    // Music Assistant universal player is not attached to the idle queue yet,
    // so Sendspin's own controller command is ignored on the server.
    if (!_playing &&
        _status['playbackState'] != 'playing' &&
        _watcher?.session != null) {
      if (await _watcher!.control(command)) return true;
    }
    var ok = false;
    try {
      ok =
          await _channel.invokeMethod<bool>('control', {'command': command}) ??
          false;
    } catch (e) {
      log.warn(name, 'control $command failed: $e');
    }
    if (!ok &&
        !_playing &&
        _maConfigured &&
        _localMaPlayerId.isNotEmpty &&
        const {'play', 'pause', 'stop', 'next', 'previous'}.contains(command)) {
      final res = await _api().call(
        'players/cmd/$command',
        args: {'player_id': _localMaPlayerId},
      );
      ok = res.ok;
    }
    return ok;
  }

  /// The local player asked the server to jump within the track. The
  /// engine adopts the new position itself and its pushes carry it, so
  /// they count again even right after a queue time was taken, and the
  /// queue's own time stands aside until it has caught up.
  void _jumpSent() {
    _seekSentAt = DateTime.now().millisecondsSinceEpoch;
    _maPositionAt = 0;
  }

  bool get _maConfigured =>
      _settings.get(defs.sendspinMaUrl).trim().isNotEmpty &&
      _settings.get(defs.sendspinMaToken).trim().isNotEmpty;

  MusicAssistantApi _api() {
    if (!identical(apiFactory, MusicAssistantApi.new)) {
      return apiFactory(
        baseUrl: _settings.get(defs.sendspinMaUrl),
        token: _settings.get(defs.sendspinMaToken),
      );
    }
    final active = _remote is MaRemotePlayer
        ? _remote as MaRemotePlayer
        : _watcher;
    return MusicAssistantApi(
      baseUrl: _settings.get(defs.sendspinMaUrl),
      token: _settings.get(defs.sendspinMaToken),
      session: active?.session,
      ownName: _settings.get(defs.sendspinLocalPlayerName),
    );
  }

  /// The local player as plugins see it, through `getSendspinPlayer` and
  /// the `sendspin.player` event. The Music Assistant fields are empty
  /// until the player connects and the server names it. Playing is the
  /// shown player's, the followed one while there is one, so it matches
  /// what sendspinControl acts on.
  Map<String, Object?> get playerIdentity {
    final ma = _maConfigured ? _maIdentity : const <String, Object?>{};
    final connected = _running && _status['connected'] == true;
    return {
      'enabled': _settings.get(defs.sendspinEnabled),
      'running': _running,
      'connected': connected,
      'paired': connected && _status['paired'] == true,
      'playing': nowPlaying.value?['playing'] == true,
      'clientId': _settings.get(defs.sendspinClientId),
      'playerName': _settings.get(defs.sendspinLocalPlayerName),
      'serverName': connected ? '${_status['serverName'] ?? ''}' : '',
      'maConfigured': _maConfigured,
      'maPlayerId': '${ma['playerId'] ?? ''}',
      'maServerId': '${ma['serverId'] ?? ''}',
      'maServerName': '${ma['serverName'] ?? ''}',
      'maServerVersion': '${ma['serverVersion'] ?? ''}',
    };
  }

  /// Tell plugins when [playerIdentity] changed.
  void _playerChanged() {
    _syncMaIdentity();
    final player = playerIdentity;
    final signature = jsonEncode(player);
    if (signature == _playerSent) return;
    _playerSent = signature;
    bus.publish(SendspinPlayerChanged(player));
  }

  /// Ask Music Assistant which player stands for this device, once per
  /// connection to a server with a given address, token and client id.
  void _syncMaIdentity() {
    final clientId = _settings.get(defs.sendspinClientId).trim();
    final connected = _running && _status['connected'] == true;
    final key = connected && _maConfigured && clientId.isNotEmpty
        ? '${_settings.get(defs.sendspinMaUrl)}|'
              '${_settings.get(defs.sendspinMaToken)}|$clientId|'
              '${_status['serverName'] ?? ''}'
        : '';
    if (key == _maIdentityKey) return;
    _maIdentityKey = key;
    final run = ++_maIdentityRun;
    if (!_maConfigured) _maIdentity = const {};
    if (key.isNotEmpty) unawaited(_resolveMaIdentity(run, clientId));
  }

  /// Music Assistant may list a player a moment after it connects, so a
  /// miss is asked again twice.
  Future<void> _resolveMaIdentity(int run, String clientId) async {
    for (final wait in const [0, 3, 10]) {
      if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
      if (run != _maIdentityRun) return;
      final res = await _api().call('players/all');
      final players = res.result;
      var playerId = res.ok && players is List
          ? MusicAssistantApi.ownPlayerId(
              {
                for (final p in players)
                  if (p is Map) '${p['player_id'] ?? ''}': p,
              },
              clientId,
              ownName: _settings.get(defs.sendspinLocalPlayerName),
            )
          : '';
      // The queue Music Assistant answers for the client id is the queue
      // of the player that stands for this device, and shares its id.
      if (playerId.isEmpty && res.ok) playerId = await _ownQueueId();
      if (run != _maIdentityRun) return;
      final info = res.serverInfo;
      _maIdentity = res.ok
          ? {
              'playerId': playerId,
              'serverId': '${info['server_id'] ?? ''}',
              'serverName': '${info['name'] ?? ''}',
              'serverVersion': '${info['server_version'] ?? ''}',
            }
          : const {};
      if (playerId.isNotEmpty) _knownOwnMaPlayerId = playerId;
      _playerChanged();
      _syncWatcher();
      if (playerId.isNotEmpty) return;
    }
  }

  /// Resolve this device's Music Assistant player id via `players/all` when
  /// the bare Sendspin client id is only a protocol id on the server.
  Future<String> _resolveOwnMaPlayerId() async {
    final self = _settings.get(defs.sendspinClientId).trim();
    if (self.isEmpty || !_maConfigured) return '';
    final res = await _api().call('players/all');
    final players = res.result;
    if (!res.ok || players is! List) return '';
    final found = MusicAssistantApi.ownPlayerId(
      {
        for (final p in players)
          if (p is Map) '${p['player_id'] ?? ''}': p,
      },
      self,
      ownName: _settings.get(defs.sendspinLocalPlayerName),
    );
    if (found.isNotEmpty) _knownOwnMaPlayerId = found;
    return found;
  }

  /// The id of the queue Music Assistant answers for this device's player,
  /// which is the id of the player that stands for it there; empty when there
  /// is none to ask or no answer.
  Future<String> _ownQueueId() async {
    final self = _localMaPlayerId;
    if (self.isEmpty || !_maConfigured) return '';
    final res = await _api().call(
      'player_queues/get_active_queue',
      args: {'player_id': self},
    );
    final queue = res.result;
    if (res.ok && queue is Map) return '${queue['queue_id'] ?? ''}';
    if (self == _settings.get(defs.sendspinClientId).trim()) {
      final resolved = await _resolveOwnMaPlayerId();
      if (resolved.isNotEmpty && resolved != self) {
        final retry = await _api().call(
          'player_queues/get_active_queue',
          args: {'player_id': resolved},
        );
        final retryQueue = retry.result;
        if (retry.ok && retryQueue is Map) {
          return '${retryQueue['queue_id'] ?? ''}';
        }
      }
    }
    return '';
  }

  /// The queue Music Assistant is playing on the shown player: the
  /// followed one, or this device's own.
  Future<Map<String, Object?>?> _activeQueue() async {
    if (_remote case final remote? when !remote.hasQueue) return null;
    final String playerId = switch (_remote) {
      final MaRemotePlayer ma => ma.effectivePlayerId,
      final remote? => remote.playerId,
      null => _localMaPlayerId,
    };
    if (playerId.isEmpty || !_maConfigured) return null;
    final res = await _api().call(
      'player_queues/get_active_queue',
      args: {'player_id': playerId},
    );
    final queue = res.result;
    if (res.ok && queue is Map) return queue.cast<String, Object?>();
    if (_remote == null &&
        playerId == _settings.get(defs.sendspinClientId).trim()) {
      final resolved = await _resolveOwnMaPlayerId();
      if (resolved.isNotEmpty && resolved != playerId) {
        final retry = await _api().call(
          'player_queues/get_active_queue',
          args: {'player_id': resolved},
        );
        final retryQueue = retry.result;
        if (retry.ok && retryQueue is Map) {
          return retryQueue.cast<String, Object?>();
        }
      }
    }
    return null;
  }

  /// Start, restart or stop the queue watcher to match the moment: the
  /// local player running with a Music Assistant server configured and no
  /// remote player followed (the follower already carries that queue).
  void _syncWatcher() {
    final clientId = _settings.get(defs.sendspinClientId).trim();
    final targetId = _localMaPlayerId;
    final want =
        _remote == null && _running && _maConfigured && targetId.isNotEmpty;
    final prefix = want
        ? '${_settings.get(defs.sendspinMaUrl)}|'
              '${_settings.get(defs.sendspinMaToken)}|'
        : '';
    final key = want ? '$prefix$targetId' : '';
    if (key == _watcherKey && (want == (_watcher != null))) return;
    // Keep an open watcher that already resolved the same player id itself.
    if (want &&
        _watcher != null &&
        _watcherKey.startsWith(prefix) &&
        (_watcher!.effectivePlayerId == targetId ||
            _watcher!.ownerPlayerId == targetId)) {
      _watcherKey = key;
      return;
    }
    _watcherKey = key;
    final old = _watcher;
    _watcher = null;
    _watchSig = '';
    _localQueueSnapshot = null;
    _localRadio = false;
    _syncClearedDrop();
    _syncWithheld();
    if (old != null) unawaited(old.stop());
    _syncQueuePoll();
    if (!want) return;
    final resolvedTarget = targetId.isNotEmpty ? targetId : clientId;
    final built = identical(remoteFactory, MaRemotePlayer.new)
        ? MaRemotePlayer(
            baseUrl: _settings.get(defs.sendspinMaUrl),
            token: _settings.get(defs.sendspinMaToken),
            playerId: resolvedTarget,
            ownName: _settings.get(defs.sendspinLocalPlayerName),
            includeIdleQueue: true,
            onSnapshot: _onWatchSnapshot,
            log: log,
            label: 'queue watcher',
          )
        : remoteFactory(
            baseUrl: _settings.get(defs.sendspinMaUrl),
            token: _settings.get(defs.sendspinMaToken),
            playerId: resolvedTarget,
            onSnapshot: _onWatchSnapshot,
            log: log,
            label: 'queue watcher',
          );
    _watcher = built..start();
    _syncQueuePoll();
  }

  /// Whether the queue fields merged onto [nowPlaying] by [_setNowPlaying]
  /// changed between [previous] and [next].
  static bool _watchFieldsChanged(
    Map<String, Object?>? previous,
    Map<String, Object?>? next,
  ) {
    if (identical(previous, next)) return false;
    if (previous == null || next == null) return true;
    for (final key in const [
      'title',
      'mediaType',
      'mediaUri',
      'groupVolume',
      'groupMuted',
      'groupOthers',
    ]) {
      if (previous[key] != next[key]) return true;
    }
    final prevQuality = previous['audioQuality'];
    final nextQuality = next['audioQuality'];
    if (prevQuality is Map && nextQuality is Map) {
      if (!mapEquals(prevQuality, nextQuality)) return true;
    } else if (prevQuality != nextQuality) {
      return true;
    }
    if (jsonEncode(previous['chapters']) != jsonEncode(next['chapters'])) {
      return true;
    }
    return false;
  }

  /// Keeps the group of a track that only waits as Music Assistant last
  /// told it: speakers join and leave with nothing playing too.
  void _syncQueuedGroup() {
    final track = queued.value;
    if (_remote != null || track == null) return;
    const keys = ['groupVolume', 'groupMuted', 'groupOthers'];
    final queue = _localQueueSnapshot;
    if (keys.every((k) => track[k] == queue?[k])) return;
    queued.value = {...track, for (final k in keys) k: queue?[k]};
  }

  /// A queue snapshot supplies chapter metadata and playback position.
  /// Shuffle and repeat follow the queue too. An edit refreshes the panel.
  void _onWatchSnapshot(Map<String, Object?>? snapshot) {
    if (_watcher == null) return;
    final previous = _localQueueSnapshot;
    _localQueueSnapshot = snapshot;
    final wasRadio = _localRadio;
    if (snapshot != null) _localRadio = snapshot['mediaType'] == 'radio';
    final beforeWithheld = _withheld;
    _syncWithheld();
    if (_remote == null &&
        nowPlaying.value != null &&
        identical(beforeWithheld, _withheld) &&
        _watchFieldsChanged(previous, snapshot)) {
      _setNowPlaying(nowPlaying.value);
    }
    if (_remote == null && wasRadio != _localRadio) {
      unawaited(_refreshLyrics());
    }
    _syncQueuedGroup();
    _syncClearedDrop();
    if (snapshot == null) return;
    _rebaseFromQueue(snapshot);
    final shuffle = snapshot['shuffle'] == true;
    if (shuffle != (_status['shuffle'] == true)) {
      _status = {..._status, 'shuffle': shuffle};
      if (_remote == null && nowPlaying.value != null) {
        nowPlaying.value = {...nowPlaying.value!, 'shuffle': shuffle};
      }
    }
    // Repeat rides the same queue word, for the same reason.
    final repeat = '${snapshot['repeat'] ?? 'off'}';
    if (repeat != '${_status['repeat'] ?? 'off'}') {
      _status = {..._status, 'repeat': repeat};
      if (_remote == null && nowPlaying.value != null) {
        nowPlaying.value = {...nowPlaying.value!, 'repeat': repeat};
      }
    }
    if (_remote == null && !_playing && snapshot['playing'] != true) {
      final title = '${snapshot['title'] ?? ''}'.trim();
      if (title.isNotEmpty) {
        final sameTrack =
            _status['title'] == title &&
            '${_status['artist'] ?? ''}' == '${snapshot['artist'] ?? ''}';
        final keepSessionArt = sameTrack && _sessionArtShown != null;
        final posChanged =
            snapshot['timeFresh'] == true &&
            snapshot['positionMs'] is num &&
            (_status['positionMs'] == null ||
                ((snapshot['positionMs'] as num).toInt() -
                            ((_status['positionMs'] as num?)?.toInt() ?? 0))
                        .abs() >=
                    1000);
        if (!sameTrack || _status['title'] == null || posChanged) {
          _status = {
            for (final e in _status.entries)
              if (!const {
                'title',
                'artist',
                'album',
                'artworkUrl',
                'positionMs',
                'durationMs',
              }.contains(e.key))
                e.key: e.value,
            'title': title,
            if ('${snapshot['artist'] ?? ''}'.isNotEmpty)
              'artist': snapshot['artist'],
            if ('${snapshot['album'] ?? ''}'.isNotEmpty)
              'album': snapshot['album'],
            if (keepSessionArt)
              'artworkUrl': _sessionArtShown
            else if ('${snapshot['artworkUrl'] ?? ''}'.isNotEmpty)
              'artworkUrl': snapshot['artworkUrl'],
            if (snapshot['positionMs'] is num)
              'positionMs': (snapshot['positionMs'] as num).toInt(),
            if (snapshot['durationMs'] is num)
              'durationMs': (snapshot['durationMs'] as num).toInt(),
            'receivedAt':
                (snapshot['receivedAt'] as num?)?.toInt() ??
                DateTime.now().millisecondsSinceEpoch,
          };
          if (snapshot['positionMs'] is num) {
            _maPositionAt = DateTime.now().millisecondsSinceEpoch;
          }
          _publishNowPlaying();
          unawaited(_refreshLyrics());
        }
      }
    }
    final sig =
        '${snapshot['queueItemId']}|${snapshot['currentIndex']}|'
        '${snapshot['queueLength']}|$shuffle';
    if (sig != _watchSig) {
      final first = _watchSig.isEmpty;
      _watchSig = sig;
      if (!first && _queueWanted) unawaited(refreshQueue());
    }
  }

  /// Whether Music Assistant says nothing is left to play while the
  /// local stream is stopped with a track still on the card.
  bool get _queueCleared =>
      _remote == null &&
      _watcher?.queueEmpty == true &&
      !_playing &&
      (nowPlaying.value != null || queued.value != null);

  /// The queue cleared in Music Assistant: the stream merely ended, which
  /// read as a pause, and the last track sat on the card and the view
  /// with controls that had nothing left to act on. The track goes once
  /// that has held for [clearedGraceTime]. A player also reads idle with
  /// no queue for a moment while a stream starts or the source changes,
  /// and dropping the track then took a playing track's title and cover
  /// off the card until the next track (issue #1393).
  void _syncClearedDrop() {
    if (!_queueCleared) {
      _clearedGrace?.cancel();
      _clearedGrace = null;
      return;
    }
    _clearedGrace ??= Timer(clearedGraceTime, () {
      _clearedGrace = null;
      if (!_queueCleared) return;
      log.info(name, 'queue cleared in Music Assistant; track dropped');
      _dropStoppedTrack();
    });
  }

  /// Keep the queue poll running exactly while the local player plays
  /// with the watcher up or a followed Music Assistant player plays: the
  /// server sends no time events for a queue of its own accord and the
  /// queue's live elapsed time is what keeps the bar and the lyrics on
  /// the audio either way.
  int _queuePollSeconds = 0;

  void _syncQueuePoll() {
    final remote = _remote;
    final want = remote == null
        ? _watcher != null && _playing
        : remote is MaRemotePlayer && nowPlaying.value?['playing'] == true;
    final periodSeconds = remote == null ? 15 : 5;
    if (want && _queuePoll != null && _queuePollSeconds == periodSeconds) {
      return;
    }
    if (!want && _queuePoll == null) return;
    _queuePoll?.cancel();
    _queuePoll = null;
    _queuePollSeconds = 0;
    if (!want) return;
    _queuePollSeconds = periodSeconds;
    _queuePoll = Timer.periodic(Duration(seconds: periodSeconds), (_) {
      final target = _remote ?? _watcher;
      if (target is MaRemotePlayer) {
        unawaited(target.pollQueue());
      } else {
        unawaited(target?.refresh());
      }
    });
  }

  /// The server's queue time as the position's authority for the local
  /// player. The engine extrapolates from the last metadata progress
  /// report, and Music Assistant leaves that report behind after a queue
  /// jump or a seek (or freezes it), so the engine can run a whole minute
  /// ahead of the audio or stand still. The watcher reads the queue's
  /// live elapsed time every few seconds; when it disagrees with what is
  /// on screen by more than a moment, for the same track and playback
  /// state, the position is re-based on it here and in the
  /// engine's pushes alike, so the two cannot ping-pong.
  void _rebaseFromQueue(Map<String, Object?> snapshot) {
    if (_remote != null || _playing != (snapshot['playing'] == true)) return;
    if (snapshot['timeFresh'] != true) return;
    if ('${snapshot['title'] ?? ''}' != '${_status['title'] ?? ''}') return;
    // Our own seek is in flight for a moment: the server's next time
    // reports may still describe the place it left.
    if (_playing &&
        DateTime.now().millisecondsSinceEpoch - _seekSentAt < 4000) {
      return;
    }
    final maPos = (snapshot['positionMs'] as num?)?.toInt();
    final maAt = (snapshot['receivedAt'] as num?)?.toInt();
    final ourPos = (_status['positionMs'] as num?)?.toInt();
    final ourAt = (_status['receivedAt'] as num?)?.toInt();
    if (maPos == null || maAt == null || ourPos == null || ourAt == null) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final maNow = maPos + (_playing ? now - maAt : 0);
    final ourNow = ourPos + (_playing ? now - ourAt : 0);
    if ((maNow - ourNow).abs() < 2500) return;
    log.info(
      name,
      'position re-based on Music Assistant: '
      '${ourNow ~/ 1000}s to ${maNow ~/ 1000}s',
    );
    _status = {..._status, 'positionMs': maNow, 'receivedAt': now};
    _maPositionAt = now;
    _publishNowPlaying();
    unawaited(
      _channel
          .invokeMethod('rebasePosition', {'positionMs': maNow})
          .catchError((_) => null),
    );
  }

  /// The track on screen changed (or went away): re-read the queue
  /// panel's listing.
  void _onTrackChanged() {
    final now = nowPlaying.value;
    final key = now == null
        ? ''
        : '${now['artist'] ?? ''}|${now['title'] ?? ''}';
    if (key == _trackKey) return;
    _trackKey = key;
    _trackSince = DateTime.now().millisecondsSinceEpoch;
    if (now == null) {
      favorite.value = null;
      _favoriteItem = null;
      queueItems.value = const [];
      return;
    }
    unawaited(_refreshFavorite());
    if (_queueWanted) unawaited(refreshQueue());
  }

  Future<void> _refreshFavorite() async {
    final key = _trackKey;
    // A Sonos carries the heart in its own snapshot.
    if (_remote is SonosPlayer) return;
    favorite.value = null;
    _favoriteItem = null;
    if (!favoriteAvailable || key == '|') return;
    final title = '${nowPlaying.value?['title'] ?? ''}';
    // Music Assistant's queue can lag the Sendspin metadata by a beat at
    // a track boundary: an item that is not the one on screen gets one
    // more look after a moment.
    for (var attempt = 0; attempt < 2; attempt++) {
      final queue = await _activeQueue();
      if (_trackKey != key) return;
      final media = (queue?['current_item'] as Map?)?['media_item'];
      final uri = media is Map ? '${media['uri'] ?? ''}' : '';
      final name = media is Map ? '${media['name'] ?? ''}' : '';
      if (uri.isNotEmpty && (name == title || attempt == 1)) {
        await _resolveFavorite(uri, key);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      if (_trackKey != key) return;
    }
  }

  /// Read the item's library state: the library copy when it has one
  /// (favorites always do), the provider item otherwise.
  Future<void> _resolveFavorite(String uri, String key) async {
    final res = await _api().call('music/item_by_uri', args: {'uri': uri});
    final item = res.result;
    if (_trackKey != key || !res.ok || item is! Map) return;
    _favoriteItem = {
      'uri': uri,
      'media_type': item['media_type'],
      'item_id': item['item_id'],
      'provider': item['provider'],
    };
    favorite.value = item['favorite'] == true;
  }

  /// Flip the playing track's favorite in Music Assistant: the Now
  /// Playing view's heart. Optimistic on screen, re-read from the server
  /// after, and put back on a refusal.
  Future<bool> toggleFavorite() async {
    if (_remote case final remote? when remote is SonosPlayer) {
      final current = favorite.value;
      if (current == null) return false;
      favorite.value = !current;
      final ok = await remote.setFavorite(!current);
      if (!ok) favorite.value = current;
      return ok;
    }
    final item = _favoriteItem;
    final current = favorite.value;
    if (item == null || current == null) return false;
    final key = _trackKey;
    favorite.value = !current;
    final res = current
        ? await _api().call(
            'music/favorites/remove_item',
            args: {
              'media_type': item['media_type'],
              'library_item_id': item['item_id'],
            },
          )
        : await _api().call(
            'music/favorites/add_item',
            args: {'item': item['uri']},
          );
    if (_trackKey != key) return res.ok;
    if (!res.ok) {
      log.warn(name, 'favorite toggle failed: ${res.error}');
      favorite.value = current;
      return false;
    }
    await _resolveFavorite('${item['uri']}', key);
    return true;
  }

  /// The view's queue button: flip the persisted panel setting, taking
  /// the lyrics down with it when it goes up, since the two share one
  /// slot. The setting's own change handler fetches the queue.
  Future<void> toggleQueue() async {
    final on = !queueOpen;
    // The incoming panel goes up before the other comes down, so the
    // layout never passes through the plain look between them.
    await _settings.set(defs.sendspinFullscreenQueue, on);
    if (on && _settings.get(defs.sendspinLyrics)) {
      await _settings.set(defs.sendspinLyrics, false);
    }
  }

  /// The view's lyrics button: the mirror of [toggleQueue].
  Future<void> toggleLyrics() async {
    final on = !_settings.get(defs.sendspinLyrics);
    await _settings.set(defs.sendspinLyrics, on);
    if (on && queueOpen) {
      await _settings.set(defs.sendspinFullscreenQueue, false);
    }
  }

  /// Fetch the queue from the playing item on: title, artist, duration
  /// and the queue index of each, the playing one flagged.
  Future<void> refreshQueue() async {
    // A source with a queue of its own (a Sonos) answers for itself.
    if (_remote case final remote?) {
      final key = _trackKey;
      final own = await remote.fetchQueue();
      if (_trackKey != key) return;
      if (own != null) {
        queueItems.value = own.items;
        queueUpNext.value = own.upNext;
        return;
      }
    }
    if (!_maConfigured) {
      queueItems.value = const [];
      return;
    }
    final key = _trackKey;
    final queue = await _activeQueue();
    if (queue == null) {
      queueItems.value = const [];
      return;
    }
    final queueId = '${queue['queue_id'] ?? ''}';
    final index = (queue['current_index'] as num?)?.toInt() ?? 0;
    final currentId =
        '${(queue['current_item'] as Map?)?['queue_item_id'] ?? ''}';
    // The whole queue, what came before included: the panel lists the
    // played items faded above the playing one, the way Music Assistant
    // does. Capped where a queue is longer than anyone scrolls.
    final res = await _api().call(
      'player_queues/items',
      args: {'queue_id': queueId, 'limit': 500, 'offset': 0},
    );
    final items = res.result;
    if (_trackKey != key || !res.ok || items is! List) return;
    _queueId = queueId;
    // Music Assistant leaves every item's own index at zero here: the
    // position comes from the offset, the identity from the item id.
    final rows = [
      for (final (i, it) in items.indexed)
        if (it is Map)
          _queueRow(
            it,
            i,
            index,
            currentId,
            musicAssistantWebUrl(_settings.get(defs.sendspinMaUrl)),
          ),
    ];
    // A radio's queue item carries no image, in Music Assistant's own
    // queue as much as here; the cover the stream sends for it does
    // reach the view, so the playing row borrows that one.
    final cover = '${nowPlaying.value?['artworkUrl'] ?? ''}';
    if (cover.isNotEmpty) {
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (row['current'] == true && row['artworkUrl'] == null) {
          rows[i] = {...row, 'artworkUrl': cover};
        }
      }
    }
    queueItems.value = rows;
    final total = (queue['items'] as num?)?.toInt() ?? items.length;
    queueUpNext.value = max(0, total - index - 1);
  }

  @visibleForTesting
  static Map<String, Object?> queueRow(
    Map it,
    int index,
    int currentIndex,
    String currentId,
    String? webBase,
  ) => _queueRow(it, index, currentIndex, currentId, webBase);

  static Map<String, Object?> _queueRow(
    Map it,
    int index,
    int currentIndex,
    String currentId,
    String? webBase,
  ) {
    final media = it['media_item'] is Map
        ? (it['media_item'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final artist = ((media['artists'] as List?) ?? const [])
        .map((a) => a is Map ? '${a['name'] ?? ''}' : '')
        .where((s) => s.isNotEmpty)
        .join('/');
    final duration = (it['duration'] as num?) ?? (media['duration'] as num?);
    final id = '${it['queue_item_id'] ?? ''}';
    return {
      'index': index,
      'id': id,
      'title': '${media['name'] ?? it['name'] ?? ''}',
      'artist': artist,
      if (duration != null) 'durationMs': (duration * 1000).round(),
      'current': id.isNotEmpty && id == currentId,
      'played': index < currentIndex,
      // A row's thumbnail: the item's own image, small, through the
      // server's proxy.
      ...switch (queueImageUrl(
        it['image'] ??
            media['image'] ??
            (media['metadata'] is Map
                ? (media['metadata'] as Map)['images']
                : null),
        webBase,
        size: 160,
      )) {
        final url? => {'artworkUrl': url},
        null => const <String, Object?>{},
      },
    };
  }

  /// Jump the queue to the item [queueItemId]: a tap on a row of the
  /// queue panel. The id, not the position: Music Assistant takes either,
  /// and the id survives a shuffle between the fetch and the tap.
  Future<bool> playQueueItem(String queueItemId) async {
    if (_remote case final remote?) {
      if (await remote.playQueueItem(queueItemId)) return true;
    }
    if (_queueId.isEmpty || queueItemId.isEmpty) return false;
    final res = await _api().call(
      'player_queues/play_index',
      args: {'queue_id': _queueId, 'index': queueItemId},
    );
    if (!res.ok) log.warn(name, 'play queue item failed: ${res.error}');
    return res.ok;
  }

  /// Whether the shown queue can be changed from the library: reordered,
  /// trimmed and cleared. Music Assistant's queues can (this device's own
  /// and any player it drives), and so can a Sonos's own.
  bool get queueEditable {
    if (!queueAvailable) return false;
    final remote = _remote;
    return remote == null ||
        remote is MaRemotePlayer ||
        remote is SonosPlayer ||
        remote is PluginRemotePlayer;
  }

  /// Take the item [id] out of the queue.
  Future<bool> removeQueueItem(String id) async {
    if (_remote case final PluginRemotePlayer plugin) {
      return _edited(PluginPlayers.editQueue(plugin.pick, 'remove', item: id));
    }
    if (_remote case final SonosPlayer sonos) {
      return _edited(sonos.removeQueueTrack(id));
    }
    return _edited(
      _queueCommand('player_queues/delete_item', {'item_id_or_index': id}),
    );
  }

  /// Counts a queue edit that went through, for usage analytics.
  Future<bool> _edited(Future<bool> edit) async {
    final ok = await edit;
    if (ok) unawaited(UsageCounters.bump(_settings, 'queue_edits'));
    return ok;
  }

  /// Move the item [id] from [from] to [to], both positions in the queue
  /// as [queueItems] lists it. Music Assistant counts the move as a shift
  /// from where it is; a Sonos by track number.
  Future<bool> moveQueueItem(String id, int from, int to) async {
    if (from == to) return true;
    if (_remote case final PluginRemotePlayer plugin) {
      return _edited(
        PluginPlayers.editQueue(plugin.pick, 'move', item: id, to: to),
      );
    }
    if (_remote case final SonosPlayer sonos) {
      return _edited(sonos.moveQueueTrack(from + 1, to + 1));
    }
    return _edited(
      _queueCommand('player_queues/move_item', {
        'queue_item_id': id,
        'pos_shift': to - from,
      }),
    );
  }

  /// Move the item [id] right after the playing one. Music Assistant does
  /// that on a shift of zero; a Sonos is given the position.
  Future<bool> playQueueItemNext(String id) async {
    if (_remote case final PluginRemotePlayer plugin) {
      final rows = queueItems.value;
      final from = rows.indexWhere((r) => r['id'] == id);
      final current = rows.indexWhere((r) => r['current'] == true);
      if (from < 0) return false;
      // Right after the playing one, counted in the queue as it is now.
      final to = from < current ? current : current + 1;
      return _edited(
        PluginPlayers.editQueue(plugin.pick, 'move', item: id, to: to),
      );
    }
    if (_remote case final SonosPlayer sonos) {
      final rows = queueItems.value;
      final from = rows.indexWhere((r) => r['id'] == id);
      final current = rows.indexWhere((r) => r['current'] == true);
      if (from < 0) return false;
      return _edited(
        sonos.moveQueueTrack(from + 1, current < 0 ? 1 : current + 2),
      );
    }
    return _edited(
      _queueCommand('player_queues/move_item', {
        'queue_item_id': id,
        'pos_shift': 0,
      }),
    );
  }

  /// Empty the queue.
  Future<bool> clearQueue() async {
    if (_remote case final PluginRemotePlayer plugin) {
      return _edited(PluginPlayers.editQueue(plugin.pick, 'clear'));
    }
    if (_remote case final SonosPlayer sonos) {
      return _edited(sonos.clearQueueTracks());
    }
    return _edited(_queueCommand('player_queues/clear', const {}));
  }

  Future<bool> _queueCommand(String command, Map<String, Object?> args) async {
    if (_queueId.isEmpty) await refreshQueue();
    if (_queueId.isEmpty || !_maConfigured) return false;
    final res = await _api().call(
      command,
      args: {'queue_id': _queueId, ...args},
    );
    if (!res.ok) log.warn(name, '$command failed: ${res.error}');
    return res.ok;
  }

  // ── Moving the music ──────────────────────────────────────────────

  /// Whether the shown player's music can move to another Music
  /// Assistant player (issue #1857): the queue is Music Assistant's, on a
  /// followed Music Assistant player or this device's own, and holds a
  /// track.
  bool get moveAvailable {
    if (!_maConfigured) return false;
    if (nowPlaying.value == null && queueItems.value.isEmpty) return false;
    final remote = _remote;
    if (remote != null) return remote is MaRemotePlayer;
    return !_remotePicked &&
        _settings.get(defs.sendspinClientId).trim().isNotEmpty;
  }

  /// Whether the Music Assistant player [playerId] is this device's own,
  /// by resolved player id or by embedding the Sendspin client id.
  /// It is no place to move the music to: either the music is on it, or
  /// this device follows another player and its own is offline.
  bool isOwnPlayer(String playerId) {
    final target = playerId.trim().toLowerCase();
    if (target.isEmpty) return false;
    final resolved = _localMaPlayerId.toLowerCase();
    if (resolved.isNotEmpty && target == resolved) return true;
    final self = _settings.get(defs.sendspinClientId).trim().toLowerCase();
    return self.isNotEmpty && target.contains(self);
  }

  bool _moving = false;

  /// Move the shown player's queue to the Music Assistant player [pick],
  /// `ma:` and its id (issue #1857). The queue keeps its place and plays
  /// on only if it was playing, which is what Music Assistant does when
  /// the command leaves auto_play out.
  ///
  /// The followed player stays the one it was. Following the player the
  /// music went to would take a device that plays on its own player out
  /// of Music Assistant, where it is offline while it follows another,
  /// and a move is no reason for a speaker to stop being one.
  ///
  /// Answers null once the music moved, else why it did not. Sent once:
  /// a move that got no answer may have gone through.
  Future<String?> moveMusic(String pick) async {
    final target = PlayerSource.parse(pick);
    if (target.kind != PlayerSourceKind.musicAssistant || target.id.isEmpty) {
      return 'Only a Music Assistant player can take the music.';
    }
    if (isOwnPlayer(target.id)) {
      return 'The music cannot move to this device from here.';
    }
    if (!moveAvailable) return 'Nothing from Music Assistant to move.';
    if (_moving) return 'Another move is still running.';
    _moving = true;
    try {
      final from = '${(await _activeQueue())?['queue_id'] ?? ''}';
      if (from.isEmpty) return 'Music Assistant has no queue for this player.';
      if (from == target.id) return 'The music already plays there.';
      final res = await _api().call(
        'player_queues/transfer',
        args: {'source_queue_id': from, 'target_queue_id': target.id},
        // A target that was off is switched on first, which takes a while.
        timeout: const Duration(seconds: 30),
      );
      if (res.ok) {
        log.info(name, 'moved the queue of $from to $pick');
      } else {
        log.warn(name, 'move of $from to $pick: ${res.error}');
      }
      return res.error;
    } finally {
      _moving = false;
    }
  }

  /// Shuffle the queue on or off: the Now Playing view's shuffle toggle.
  /// Locally the controller role's shuffle and unshuffle commands; for a
  /// followed player its own system's queue setting.
  /// Repeat the shown player's queue: off, one or all. A followed
  /// player's own command; the local player's server takes it as a
  /// transport command named after the mode.
  Future<bool> setRepeat(String mode) async {
    if (_remote case final remote?) return remote.setRepeat(mode);
    return control('repeat_$mode');
  }

  Future<bool> setShuffle(bool on) async {
    if (_remote case final remote?) return remote.setShuffle(on);
    return control(on ? 'shuffle' : 'unshuffle');
  }

  /// Set the volume, 0 to 100: the followed player's own or this
  /// device's media volume for the local player. A level set by hand
  /// ends a local mute.
  Future<bool> setVolume(int percent) async {
    if (groupVolumeActive) return _groupPlayer!.setGroupVolume(percent);
    if (_remote case final remote? when !_deviceVolume) {
      return _remoteDucker?.setVolume(
            percent.clamp(0, 100),
            remote.setVolume,
          ) ??
          remote.setVolume(percent);
    }
    _localMuteLevel = null;
    return _setLocalVolume(percent.clamp(0, 100));
  }

  /// The local player's level: the master volume with
  /// [defs.sendspinMasterVolume] on, the media fader otherwise.
  Future<bool> _setLocalVolume(int percent) async {
    if (_localMaster) {
      final r = await commands.execute('setVolume', {'percent': percent});
      return r.ok;
    }
    await _settings.set(defs.mediaVolume, percent);
    return true;
  }

  /// The media volume before a local mute, so the unmute can put it back;
  /// null while not muted. The local player has no mute of its own, so
  /// zero volume stands in for it.
  int? _localMuteLevel;

  /// Whether the shown player is muted: its group's word while the mute
  /// acts on the group, the followed player's own or the local stand-in.
  bool get muted {
    if (groupVolumeActive) {
      final track = _followedTrack;
      // Music Assistant reports no group mute while only some speakers
      // are muted: a followed speaker's own stands in.
      final own = _remote == null ? null : track?['muted'];
      return (track?['groupMuted'] ?? own) == true;
    }
    if (_deviceVolume) return _localMuteLevel != null;
    return _followedTrack?['muted'] == true;
  }

  /// Mute or unmute the shown player: the view's speaker button beside
  /// the volume slider.
  Future<bool> toggleMute() => setMuted(!muted);

  /// Mute or unmute the shown player, whatever it last reported: a
  /// second call before the player reports the first still lands.
  Future<bool> setMuted(bool on) async {
    if (groupVolumeActive) return _groupPlayer!.setGroupMute(on);
    if (_remote case final remote? when !_deviceVolume) {
      return remote.setMute(on);
    }
    final level = _localMuteLevel;
    if (!on) {
      if (level == null) return true;
      _localMuteLevel = null;
      return _setLocalVolume(level);
    }
    if (level != null) return true;
    final current = _localMaster
        ? volumeLevel
        : _settings.get(defs.mediaVolume).toInt();
    if (current == null) return false;
    _localMuteLevel = current;
    return _setLocalVolume(0);
  }

  /// Where a seek to [positionMs] lands. Music Assistant seeks its queue
  /// in whole seconds and drops the fraction of the local player's
  /// milliseconds, so a local seek goes whole and the bar shows the place
  /// the music plays from.
  int seekTarget(int positionMs) =>
      _remote == null ? positionMs ~/ 1000 * 1000 : positionMs;

  /// Jump the playing track to [positionMs]: the Now Playing view's
  /// progress bar. Locally the controller role's seek command, which the
  /// server advertises like any other; for a followed player Music
  /// Assistant's own seek, in whole seconds.
  Future<bool> seek(int positionMs) async {
    if (_remote case final remote?) return remote.seek(positionMs);
    _jumpSent();
    try {
      return await _channel.invokeMethod<bool>('control', {
            'command': 'seek',
            'value': seekTarget(positionMs),
          }) ??
          false;
    } catch (e) {
      log.warn(name, 'seek failed: $e');
      return false;
    }
  }

  Future<void> _start() async {
    // The player name is the same identity everything else shows: the
    // device name setting, or the hardware model via getDeviceInfo.
    var playerName = _settings.get(defs.deviceName).trim();
    if (playerName.isEmpty) {
      final info = await commands.execute('getDeviceInfo', const {});
      final data = info.data;
      if (info.ok && data is Map) playerName = '${data['name'] ?? 'Kiosk'}';
    }
    // Remembered for the Music Assistant shortcut, which lands the web
    // interface on this player by this name (issue #265).
    if (_settings.get(defs.sendspinLocalPlayerName) != playerName) {
      unawaited(_settings.set(defs.sendspinLocalPlayerName, playerName));
    }
    // Checked at every start, not just boot: an identity-shedding import
    // (restore as a new device) clears the id, and the next start must
    // come up as a fresh player rather than reuse the cleared value.
    var clientId = _settings.get(defs.sendspinClientId);
    final storedIdentity = _settings.get(defs.sendspinIdentityState);
    final resetIdentity = clientId.isEmpty;
    final restoreIdentity =
        !resetIdentity && _restoreIdentityPending && storedIdentity.isNotEmpty;
    _restoreIdentityPending = false;
    if (resetIdentity) {
      _pairingToken = '';
      _hasPairingRecord = false;
      if (storedIdentity.isNotEmpty) {
        _liveIdentityState = '';
        await _settings.set(defs.sendspinIdentityState, '');
      }
      final rng = Random.secure();
      clientId = List.generate(
        32,
        (_) => rng.nextInt(16).toRadixString(16),
      ).join();
      await _settings.set(defs.sendspinClientId, clientId);
    }
    try {
      final started = await _channel.invokeMethod<Object?>('start', {
        'serverUrl': _settings.get(defs.sendspinServer).trim(),
        'playerName': playerName,
        'clientId': clientId,
        'resetIdentity': resetIdentity,
        'restoreIdentity': restoreIdentity,
        'identityState': resetIdentity ? '' : storedIdentity,
        'preferredCodec': _settings.get(defs.sendspinCodec),
        'syncOffsetMs': _settings.get(defs.sendspinSyncOffset).toInt(),
        'masterVolume': _settings.get(defs.sendspinMasterVolume),
        'requirePairing': _settings.get(defs.sendspinRequirePairing),
      });
      String? startedId;
      if (started is String) {
        startedId = started;
      } else if (started is Map) {
        startedId = '${started['clientId'] ?? ''}';
        final tok = '${started['pairingToken'] ?? ''}';
        if (tok.isNotEmpty) _pairingToken = tok;
        if (started.containsKey('hasPairingRecord')) {
          _hasPairingRecord = started['hasPairingRecord'] == true;
        }
        final snap = '${started['identityState'] ?? ''}';
        if (snap.isNotEmpty && snap != _liveIdentityState) {
          _liveIdentityState = snap;
          await _settings.set(defs.sendspinIdentityState, snap);
        }
      }
      if (startedId != null && startedId.isNotEmpty && startedId != clientId) {
        await _settings.set(defs.sendspinClientId, startedId);
      }
      _running = true;
      _updatePairingNotifier();
      log.info(name, 'player started as "$playerName"');
      _playerChanged();
      _syncWatcher();
      _remoteMediaChanged();
    } catch (e) {
      log.warn(name, 'start failed: $e');
    }
  }

  Future<void> _stop() async {
    if (!_running) return;
    _running = false;
    _syncWatcher();
    _remoteMediaChanged();
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      log.warn(name, 'stop failed: $e');
    }
    if (_playing) {
      _playing = false;
      localPlaying.value = false;
      bus.publish(
        const VoiceInteractionChanged(
          active: false,
          reason: 'media',
          source: InteractionSource.sendspin,
        ),
      );
    }
    _status = const {};
    _updatePairingNotifier();
    _playerChanged();
    _idleGrace?.cancel();
    _idleGrace = null;
    _uiPlaying = false;
    // A remote follower owns the card; a local restart must not blank it.
    if (_remote == null) {
      queued.value = null;
      _setNowPlaying(null);
    }
  }
}

class SendspinPairingInfo {
  const SendspinPairingInfo({
    this.pairingToken = '',
    this.paired = false,
    this.hasPairingRecord = false,
    this.serverName = '',
  });

  final String pairingToken;
  final bool paired;
  final bool hasPairingRecord;
  final String serverName;

  Map<String, Object?> toJson() => {
    'pairingToken': pairingToken,
    'paired': paired,
    'hasPairingRecord': hasPairingRecord,
    'serverName': serverName,
  };

  @override
  bool operator ==(Object other) =>
      other is SendspinPairingInfo &&
      other.pairingToken == pairingToken &&
      other.paired == paired &&
      other.hasPairingRecord == hasPairingRecord &&
      other.serverName == serverName;

  @override
  int get hashCode =>
      Object.hash(pairingToken, paired, hasPairingRecord, serverName);
}
