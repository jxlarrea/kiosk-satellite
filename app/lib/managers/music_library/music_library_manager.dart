import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:flutter/foundation.dart';

import '../../core/certificate_log.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../analytics/usage_counters.dart';
import '../ground_control/mine.dart' show Speaking;
import '../sendspin/artwork_cache.dart';
import '../sendspin/music_assistant_api.dart'
    show MusicAssistantApi, musicAssistantLocale, musicAssistantWebUrl;
import '../sendspin/plugin_ma_socket.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../voice/ha_socket.dart';
import 'ha_library_source.dart';
import 'library_hidden.dart';
import 'library_model.dart';
import 'ma_library_source.dart';
import 'music_pick.dart';
import 'music_requests.dart';
import 'plugin_library_source.dart';
import '../plugins/plugin_players.dart';
import 'sonos_library_source.dart';

/// What a source lists that Show lists and folders can hide: its lists'
/// keys and the entries at the root of Browse. [speaker] names the Home
/// Assistant speaker whose root it is. [error] says why nothing came.
class HideableSource {
  const HideableSource({
    required this.key,
    this.speaker = '',
    this.categories = const [],
    this.entries = const [],
    this.error,
  });

  final String key;
  final String speaker;
  final List<String> categories;
  final List<LibraryItem> entries;
  final String? error;
}

/// A saved pick playing for an owner.
class _PickPlay {
  _PickPlay(this.source, this.speaker);

  final LibrarySource source;
  final String speaker;
  SpeakerState? before;

  /// Raises the volume while the pick eases in.
  Timer? ramp;

  /// True once playback was sent to the speaker.
  bool played = false;

  /// True when an end requested keeping the music playing.
  bool keep = false;
}

/// A speaker the library can play on: a row of the Speakers sheet.
class LibrarySpeaker {
  const LibrarySpeaker({
    required this.pick,
    required this.name,
    this.available = true,
    this.self = false,
    this.hidden = false,
  });

  /// The player pick it writes: '' for this device, else `ma:`, `ha:` or
  /// `sonos:` and the player's id.
  final String pick;
  final String name;
  final bool available;

  /// This device's own player.
  final bool self;

  /// Hidden in Music Assistant.
  final bool hidden;
}

/// The Music Library: a full screen overlay that browses Music Assistant,
/// a Home Assistant speaker's media or a Sonos household and plays on the
/// player Now Playing follows. Picking a speaker here picks the followed
/// player, so the floating player and Now Playing move with it.
class MusicLibraryManager extends Manager {
  MusicLibraryManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    MaPluginSocket? ma,
    HaSocket? ha,
    ValueListenable<Map<String, Object?>?>? nowPlaying,
    Future<Uint8List?> Function(String url)? playerArtwork,
    String Function()? ownMaPlayerId,
    this.activeMaToken,
  }) : // A named parameter cannot be private.
       // ignore: prefer_initializing_formals
       _nowPlaying = nowPlaying,
       // ignore: prefer_initializing_formals
       _playerArtwork = playerArtwork,
       // ignore: prefer_initializing_formals
       _ownMaPlayerId = ownMaPlayerId,
       _ha =
           ha ??
           HaSocket(
             baseUrl: () => _settings.get(defs.haUrl),
             token: () => _settings.get(defs.haToken),
           ) {
    _ma =
        ma ??
        MaPluginSocket(
          baseUrl: () => _settings.get(defs.sendspinMaUrl),
          token: () => _effectiveMaToken,
          log: log,
          maxResult: 0,
          locale: () => musicAssistantLocale(_settings.get(defs.uiLanguage)),
        );
  }

  final SettingsManager _settings;
  late final MaPluginSocket _ma;
  final HaSocket _ha;

  /// Active user's personal Music Assistant token when set; empty falls back
  /// to `sendspin.ma_token`.
  String Function()? activeMaToken;
  String _lastEffectiveMaToken = '';

  String get _effectiveMaToken {
    final override = activeMaToken?.call().trim() ?? '';
    return override.isNotEmpty
        ? override
        : _settings.get(defs.sendspinMaToken).trim();
  }

  /// What the followed player plays, to tell when a play has started.
  final ValueListenable<Map<String, Object?>?>? _nowPlaying;

  /// Loads a cover the player holds rather than a server serves: the
  /// Sendspin artwork frame, another app's media session or an AirPlay
  /// sender's. The floating player shows the playing track's cover by one
  /// of those addresses.
  final Future<Uint8List?> Function(String url)? _playerArtwork;

  /// This device's Music Assistant player id when SendspinManager already
  /// resolved it.
  final String Function()? _ownMaPlayerId;

  /// What a play from the library is starting, from the tap until the
  /// player reports something new, so the screen answers the tap at once
  /// instead of after the server has loaded the music.
  final starting = ValueNotifier<LibraryItem?>(null);
  String _startedFrom = '';
  Timer? _startTimeout;

  static String _trackKey(Map<String, Object?>? now) =>
      '${now?['title'] ?? ''}|${now?['artist'] ?? ''}|${now?['playing']}';

  void _begin(LibraryItem item) {
    _startedFrom = _trackKey(_nowPlaying?.value);
    starting.value = item;
    _startTimeout?.cancel();
    // A player that never says anything new still lets go.
    _startTimeout = Timer(const Duration(seconds: 15), _settle);
  }

  void _settle() {
    _startTimeout?.cancel();
    _startTimeout = null;
    starting.value = null;
  }

  /// A new track, or the same one starting to play, ends the wait.
  void _onNowPlaying() {
    if (starting.value == null) return;
    if (_trackKey(_nowPlaying?.value) != _startedFrom) _settle();
  }

  @override
  String get name => 'library';

  /// The overlay is up.
  final visible = ValueNotifier<bool>(false);

  /// True while Compass shows this as the view in hand. Compass then
  /// decides when it goes (Return to center), so its own idle close stands
  /// down, and the screensaver starts over it as over a dashboard.
  final compassView = ValueNotifier<bool>(false);

  /// The content each library page last showed, by its page key. The
  /// library screen is built fresh on every open, so without these a
  /// reopened library showed a spinner where its shelves had been until
  /// Music Assistant answered again. It draws these at once and swaps in
  /// the fresh copy when it lands.
  final shownPages = <String, Object>{};

  /// Bumped when an open arrives while it is already up.
  final reopened = ValueNotifier<int>(0);

  /// The source on screen; its sources come and go with their settings.
  final source = ValueNotifier<LibrarySource?>(null);

  /// Requests from the Kiosk Satellite music script.
  late final requests = MusicRequests(_settings, this, commands);

  /// Set by the open library: steps back out of an opened album or
  /// folder and answers true, or answers false at the top, where back
  /// closes the library.
  bool Function()? backHandler;

  /// The player pick, mirrored from the followed player setting.
  final pick = ValueNotifier<String>('');
  final pickName = ValueNotifier<String>('');

  final _sources = <String, LibrarySource>{};
  final _subs = <StreamSubscription<Object?>>[];
  final _art = ArtworkCache(maxBytes: 24 << 20, maxEntries: 400);

  @override
  Future<void> init() async {
    _lastEffectiveMaToken = _effectiveMaToken;
    _readPick();
    _registerCommands();
    _nowPlaying?.addListener(_onNowPlaying);
    _subs
      ..add(
        bus.on<SettingChanged>().listen((e) {
          final key = e.key;
          if (key == defs.sendspinPlayer.key ||
              key == defs.sendspinPlayerName.key) {
            _readPick();
          } else if (key == defs.sendspinMaUrl.key ||
              key == defs.sendspinMaToken.key ||
              key == defs.uiLanguage.key) {
            if (key != defs.uiLanguage.key) _cachedOwnPlayerId = '';
            _lastEffectiveMaToken = _effectiveMaToken;
            shownPages.clear();
            _ma.restart();
            _drop('ma');
          } else if (key == defs.haUrl.key || key == defs.haToken.key) {
            unawaited(_ha.close());
            _drop('ha');
          } else if (key == defs.sendspinSonosHosts.key) {
            _drop('sonos');
          } else if (key == defs.librarySource.key) {
            _pickSource();
          }
        }),
      )
      ..add(
        bus.on<ActiveUserChanged>().listen((_) => _syncActiveMaToken()),
      )
      ..add(
        bus.on<UsersDirectoryChanged>().listen((_) => _syncActiveMaToken()),
      )
      ..add(
        // The library holds the screensaver, so one starting now was asked
        // for. Now Playing comes up over the library and goes back to it;
        // anything else replaces it. A Compass view stays under the
        // screensaver, as a dashboard does.
        bus.on<ScreensaverStateChanged>().listen((e) {
          if (e.active && !e.nowPlaying && !compassView.value) {
            visible.value = false;
          }
        }),
      );
    visible.addListener(_onVisible);
    compassView.addListener(_syncHold);
    PluginPlayers.published.addListener(_onPluginPlayers);
  }

  /// A plugin started or stopped offering a library: a source that went
  /// away closes, and one may now be there for an empty library.
  void _onPluginPlayers() {
    final have = available;
    for (final key in _sources.keys.toList()) {
      if (PluginPlayers.isPick(key) && !have.contains(key)) _drop(key);
    }
    if (source.value == null && have.isNotEmpty) _pickSource();
  }

  @override
  Future<void> dispose() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    visible.removeListener(_onVisible);
    compassView.removeListener(_syncHold);
    PluginPlayers.published.removeListener(_onPluginPlayers);
    _nowPlaying?.removeListener(_onNowPlaying);
    _startTimeout?.cancel();
    starting.dispose();
    for (final s in _sources.values) {
      s.dispose();
    }
    _sources.clear();
    _pickerHa?.dispose();
    _ma.dispose();
    _http.close(force: true);
    await _ha.close();
    visible.dispose();
    compassView.dispose();
    reopened.dispose();
    source.dispose();
    pick.dispose();
    pickName.dispose();
  }

  /// Browsing is not idle time: the screensaver waits while the library
  /// is up, and the library's own idle timer closes it.
  void _onVisible() {
    if (visible.value) _pickSource();
    _syncHold();
  }

  bool _held = false;

  void _syncHold() {
    final held = visible.value && !compassView.value;
    if (held == _held) return;
    _held = held;
    unawaited(
      commands.execute('holdScreensaver', {'holder': 'library', 'held': held}),
    );
  }

  void _readPick() {
    final p = _settings.get(defs.sendspinPlayer).trim();
    // A session or AirPlay pick plays on this device but is no speaker
    // the library can send music to.
    pick.value = p.startsWith('session:') || p == 'airplay' ? '' : p;
    pickName.value = _settings.get(defs.sendspinPlayerName);
    final ha = _sources['ha'];
    if (ha is HaLibrarySource) unawaited(ha.follow(pick.value));
  }

  /// Whether the followed player is one of [key]'s speakers. This
  /// device's own player counts for Music Assistant while Sendspin is on.
  bool pickIn(String key) {
    final p = pick.value;
    // A plugin's library plays on that plugin's own player alone.
    if (PluginPlayers.isPick(key)) return p == key;
    if (p.isEmpty) {
      return key == 'ma' &&
          _settings.get(defs.sendspinEnabled) &&
          _settings.get(defs.sendspinClientId).trim().isNotEmpty;
    }
    return p.startsWith('$key:');
  }

  void _syncActiveMaToken() {
    final next = _effectiveMaToken;
    if (next == _lastEffectiveMaToken) return;
    _lastEffectiveMaToken = next;
    shownPages.clear();
    _ma.restart();
    _drop('ma');
    if (visible.value) _pickSource();
  }

  bool get maConfigured =>
      _settings.get(defs.sendspinMaUrl).trim().isNotEmpty &&
      _effectiveMaToken.isNotEmpty;

  bool get haConfigured =>
      _settings.get(defs.haUrl).trim().isNotEmpty &&
      _settings.get(defs.haToken).trim().isNotEmpty;

  Map<String, String> get _sonosHosts {
    try {
      final raw = jsonDecode(_settings.get(defs.sendspinSonosHosts));
      if (raw is! Map) return const {};
      return {
        for (final e in raw.entries)
          if (e.value is Map) '${e.key}': '${(e.value as Map)['host'] ?? ''}',
      };
    } catch (_) {
      return const {};
    }
  }

  /// The sources set up on this device, in the order the picker lists
  /// them.
  List<String> get available => [
    if (maConfigured) 'ma',
    if (haConfigured) 'ha',
    if (_sonosHosts.isNotEmpty) 'sonos',
    // The libraries running plugins offer, keyed by their player's pick.
    for (final player in PluginPlayers.published.value.values)
      if (player.library) player.pick,
  ];

  void _drop(String key) {
    _sources.remove(key)?.dispose();
    if (key == 'ha') {
      _pickerHa?.dispose();
      _pickerHa = null;
    }
    if (source.value?.key == key) _pickSource();
  }

  /// The source on screen: the one the library was left on, else the
  /// kind of player Now Playing follows, else the first one set up.
  void _pickSource() {
    final have = available;
    if (have.isEmpty) {
      source.value = null;
      return;
    }
    final saved = _settings.get(defs.librarySource);
    final followed = PluginPlayers.isPick(pick.value)
        ? pick.value
        : pick.value.contains(':')
        ? pick.value.substring(0, pick.value.indexOf(':'))
        : '';
    final key = have.contains(saved)
        ? saved
        : have.contains(followed)
        ? followed
        : have.first;
    final next = _sources.putIfAbsent(key, () => _build(key));
    if (!identical(source.value, next)) source.value = next;
  }

  /// Builds a source by key. Swapped in tests so no source opens a socket.
  @visibleForTesting
  LibrarySource Function(String key)? sourceFactory;

  LibrarySource _build(String key) =>
      (sourceFactory?.call(key) ?? _create(key))..hidden = () => hiddenIn(key);

  LibrarySource _create(String key) => switch (key) {
    _ when PluginPlayers.isPick(key) => PluginLibrarySource(key),
    'ha' => HaLibrarySource(
      request: (command) =>
          _ha.request(command, timeout: const Duration(seconds: 20)),
      baseUrl: () => defs.normalizeBaseUrl(_settings.get(defs.haUrl)),
      supportsMediaSourceSearch: () => _ha.supportsMediaSourceSearch,
    )..follow(pick.value),
    'sonos' => SonosLibrarySource(hosts: () => _sonosHosts),
    _ => MaLibrarySource(
      call: (command, args) => _ma.call('library', command, args),
      webBase: () => musicAssistantWebUrl(_settings.get(defs.sendspinMaUrl)),
      ownQueueId: _ownQueueId,
      preferences: () => _ma.userPreferences,
      playlistNewestFirst: () =>
          _settings.get(defs.libraryPlaylistOrder) == 'newest',
    ),
  };

  /// Optional per-role override returning the active role's `library.hidden`
  /// JSON when set.
  String Function()? hiddenOverride;

  /// What the owner (or active role) hid from the library: each source's key
  /// to the ids it leaves out (library_hidden.dart).
  Map<String, Set<String>> get hidden =>
      decodeLibraryHidden(hiddenOverride?.call() ?? _settings.get(defs.libraryHidden));

  /// The ids [key]'s source leaves out.
  Set<String> hiddenIn(String key) => hidden[key] ?? const {};

  Future<void> setHidden(Map<String, Iterable<String>> hidden) =>
      _settings.set(defs.libraryHidden, encodeLibraryHidden(hidden));

  /// What each source set up lists and the owner can hide, for Show
  /// lists and folders: its lists and the entries at the root of Browse,
  /// hidden ones included. A Home Assistant speaker's root is its own, so
  /// it is the followed speaker's, else the first one's.
  Future<List<HideableSource>> hideable() =>
      Future.wait([for (final key in available) _hideable(key)]);

  Future<HideableSource> _hideable(String key) async {
    var src = sourceFor(key);
    if (src == null) return HideableSource(key: key, error: 'no_source');
    LibrarySource? own;
    var speaker = '';
    var categories = const <LibraryCategory>[];
    var entries = const <LibraryItem>[];
    Object? error;
    try {
      if (key == 'ha') {
        final (speakers, _) = await this.speakers('ha');
        final followed = speakers.where((s) => s.pick == pick.value);
        final pickHa = (followed.isNotEmpty ? followed : speakers).firstOrNull;
        if (pickHa != null) {
          speaker = pickHa.name;
          final ha = own = _build('ha');
          if (ha is HaLibrarySource) await ha.follow(pickHa.pick);
          src = ha;
        }
      }
      try {
        categories = await src.listedCategories();
      } catch (e) {
        error = e;
      }
      if (src.hasBrowse) {
        try {
          entries = (await src.browseFolder(null)).items;
        } catch (e) {
          error ??= e;
        }
      }
    } catch (e) {
      error = e;
    } finally {
      own?.dispose();
    }
    return HideableSource(
      key: key,
      speaker: speaker,
      categories: [for (final c in categories) c.key],
      entries: entries,
      error: error == null ? null : '$error',
    );
  }

  Future<void> setSource(String key) => _settings.set(defs.librarySource, key);

  /// The order [category] was left in, if [source] sorts at all: one of
  /// its sorts, else the first.
  LibrarySort? sortFor(LibrarySource source, LibraryCategory category) {
    if (source.sorts.isEmpty) return null;
    final name = _savedSorts()[category.key];
    return source.sorts.where((s) => s.name == name).firstOrNull ??
        source.sorts.first;
  }

  Future<void> setSort(LibraryCategory category, LibrarySort sort) =>
      _settings.set(
        defs.librarySort,
        jsonEncode({..._savedSorts(), category.key: sort.name}),
      );

  Map<String, Object?> _savedSorts() {
    try {
      final saved = jsonDecode(_settings.get(defs.librarySort));
      return saved is Map ? saved.cast<String, Object?>() : const {};
    } on FormatException {
      return const {};
    }
  }

  /// Artists lists only the artists credited on an album.
  bool get albumArtists => _settings.get(defs.libraryAlbumArtists);

  Future<void> setAlbumArtists(bool on) =>
      _settings.set(defs.libraryAlbumArtists, on);

  /// The source [key] names, built if need be, without changing the one
  /// on screen. Null when it is not set up.
  LibrarySource? sourceFor(String key) => available.contains(key)
      ? _sources.putIfAbsent(key, () => _build(key))
      : null;

  /// Where the next open lands: a search, or one of the source's lists.
  /// The screen takes it as it opens.
  ({String? query, String? category})? opening;

  Future<void> openAt({String? query, String? category}) async {
    opening = (query: query, category: category);
    await open();
  }

  String _cachedOwnClientId = '';
  String _cachedOwnPlayerId = '';

  static const _maTransportErrors = {
    'not_configured',
    'unreachable',
    'connection_lost',
    'timeout',
    'auth_invalid',
    'session_ended',
  };

  static String _maErrorSummary(Map<String, Object?> res) {
    final err = res['error'];
    if (err is Map) {
      final code = '${err['code'] ?? ''}'.trim();
      final msg = '${err['message'] ?? ''}'.trim();
      if (code.isNotEmpty && msg.isNotEmpty) return '$code ($msg)';
      if (code.isNotEmpty) return code;
      if (msg.isNotEmpty) return msg;
    }
    return '${err ?? 'unknown'}';
  }

  static bool _isMaTransportError(Map<String, Object?> res) {
    final err = res['error'];
    final code = err is Map ? '${err['code'] ?? ''}' : '$err';
    return _maTransportErrors.contains(code);
  }

  /// The queue of this device's own Sendspin player in Music Assistant:
  /// the one it plays from, a group's included. Music Assistant answers
  /// none while the player is on another source, such as Spotify Connect,
  /// so then it is the player's own queue, whose id is the player's.
  Future<String> _ownQueueId() async {
    final self = _settings.get(defs.sendspinClientId).trim();
    final enabled = _settings.get(defs.sendspinEnabled);
    if (self.isEmpty || !enabled) {
      log.warn(
        name,
        'own player queue unavailable: '
        'sendspinEnabled=$enabled, hasClientId=${self.isNotEmpty}',
      );
      return '';
    }
    if (_cachedOwnClientId != self) {
      _cachedOwnClientId = self;
      _cachedOwnPlayerId = '';
    }
    if (_cachedOwnPlayerId.isEmpty) {
      final shared = (_ownMaPlayerId?.call() ?? '').trim();
      if (shared.isNotEmpty && shared != self) {
        _cachedOwnPlayerId = shared;
      }
    }
    final resolvedBefore = _cachedOwnPlayerId.isNotEmpty;
    final target = resolvedBefore ? _cachedOwnPlayerId : self;
    final res = await _ma.call('library', 'player_queues/get_active_queue', {
      'player_id': target,
    });
    if (res['ok'] == true) {
      final queue = res['result'];
      if (queue is Map) {
        final queueId = '${queue['queue_id'] ?? ''}'.trim();
        if (queueId.isNotEmpty) return queueId;
      }
      if (resolvedBefore) return _cachedOwnPlayerId;
    } else if (_isMaTransportError(res)) {
      log.warn(
        name,
        'own player queue lookup failed for $target: ${_maErrorSummary(res)}',
      );
      return '';
    } else {
      // Music Assistant refused the lookup for target (for example
      // InsufficientPermissions when a user player_filter is active and
      // target is the raw Sendspin protocol id rather than the pl... player
      // id). Fall through to players/all to resolve this device's player id.
      log.info(
        name,
        'active queue lookup for $target refused '
        '(${_maErrorSummary(res)}), resolving via players/all',
      );
      _cachedOwnPlayerId = '';
    }
    final listed = await _ma.call('library', 'players/all', const {});
    final players = listed['result'];
    if (listed['ok'] != true || players is! List) {
      log.warn(
        name,
        'own player lookup via players/all failed: ${_maErrorSummary(listed)}',
      );
      return '';
    }
    final byId = <String, Map<Object?, Object?>>{
      for (final p in players)
        if (p is Map) '${p['player_id'] ?? ''}': p,
    };
    final localName = _settings.get(defs.sendspinLocalPlayerName);
    final own = MusicAssistantApi.ownPlayerId(
      byId,
      self,
      ownName: localName,
    );
    if (own.isEmpty) {
      final sample = byId.entries
          .take(8)
          .map((e) {
            final playerName =
                '${e.value['display_name'] ?? e.value['name'] ?? ''}'.trim();
            return playerName.isEmpty ? e.key : '${e.key} ($playerName)';
          })
          .join(', ');
      log.warn(
        name,
        'own player not found in Music Assistant for clientId=$self '
        'localName="$localName" among ${byId.length} player(s)'
        '${sample.isEmpty ? '' : ': $sample'}',
      );
      return '';
    }
    _cachedOwnPlayerId = own;
    if (own != self) {
      final retry = await _ma.call(
        'library',
        'player_queues/get_active_queue',
        {'player_id': own},
      );
      if (retry['ok'] == true) {
        final active = retry['result'];
        if (active is Map) {
          final queueId = '${active['queue_id'] ?? ''}'.trim();
          if (queueId.isNotEmpty) return queueId;
        }
      } else {
        log.warn(
          name,
          'active queue lookup for resolved player $own failed: '
          '${_maErrorSummary(retry)}',
        );
      }
    }
    return own;
  }

  /// The speakers of [key]'s source, this device's own player first
  /// where it is one of them.
  Future<(List<LibrarySpeaker>, String?)> speakers(String key) async {
    // A plugin's library has one speaker: the plugin's own player.
    if (PluginPlayers.isPick(key)) {
      final player = PluginPlayers.published.value[key];
      return (
        [if (player != null) LibrarySpeaker(pick: key, name: player.name)],
        null,
      );
    }
    final listed = await commands.execute('mediaPlayers', {
      'source': key,
      if (key == 'sonos') 'rooms': false,
    });
    final data = listed.data;
    final rows = (data is Map ? data['players'] as List? : null) ?? const [];
    final notes = data is Map ? data['notes'] : null;
    final self =
        key == 'ma' &&
        _settings.get(defs.sendspinEnabled) &&
        _settings.get(defs.sendspinClientId).trim().isNotEmpty;
    final speakers = [
      for (final r in rows.whereType<Map>())
        LibrarySpeaker(
          pick: '${r['id']}',
          name: '${r['name']}',
          available: r['available'] != false,
          hidden: r['hidden'] == true,
        ),
    ];
    return (
      [
        if (self)
          LibrarySpeaker(
            pick: '',
            name: _settings.get(defs.sendspinLocalPlayerName).trim().isEmpty
                ? _settings.get(defs.deviceName)
                : _settings.get(defs.sendspinLocalPlayerName),
            self: true,
          ),
        // The ones that can play first, each group in the listed order.
        ...speakers.where((s) => s.available),
        ...speakers.where((s) => !s.available),
      ],
      notes is Map ? notes[key] as String? : null,
    );
  }

  /// Follow [speaker]: the player Now Playing, the floating player and
  /// every play from here land on.
  Future<bool> follow(LibrarySpeaker speaker) async {
    // A plugin player is one of this device's own.
    final key =
        speaker.pick.contains(':') && !PluginPlayers.isPick(speaker.pick)
        ? speaker.pick.substring(0, speaker.pick.indexOf(':'))
        : 'device';
    final result = await commands.execute('mediaPlayerSet', {
      'source': key,
      'player': speaker.pick,
    });
    if (!result.ok) log.warn(name, 'follow ${speaker.pick}: ${result.error}');
    return result.ok;
  }

  /// Play [item] on the followed speaker. Answers null, 'no_speaker' when
  /// one of this source must be picked first, or the error.
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    LibraryItem? within,
  }) async {
    final src = source.value;
    if (src == null) return 'no_source';
    final target = pick.value.isEmpty ? 'this device' : pick.value;
    if (!pickIn(src.key)) {
      log.warn(
        name,
        'play ${item.id} on $target (${src.key}): no_speaker '
        '(followed=${_settings.get(defs.sendspinPlayer)}, '
        'sendspinEnabled=${_settings.get(defs.sendspinEnabled)}, '
        'hasClientId=${_settings.get(defs.sendspinClientId).trim().isNotEmpty})',
      );
      return 'no_speaker';
    }
    // Queuing changes nothing that plays, so only a play waits.
    final changes = mode != PlayMode.next && mode != PlayMode.add;
    if (changes) _begin(item);
    final error = await src.play(item, mode, pick: pick.value, within: within);
    if (error != null && changes) _settle();
    if (error != null && pick.value.isEmpty) _cachedOwnPlayerId = '';
    if (error == null) {
      // A play by the source it came from. Play next and Add to queue
      // change nothing that plays, so they count apart.
      unawaited(
        UsageCounters.bump(
          _settings,
          changes
              ? 'library_plays_${PluginPlayers.isPick(src.key) ? 'plugin' : src.key}'
              : 'library_queue_adds',
        ),
      );
      log.info(name, 'play ${item.kind.name} ${mode.name} on $target');
    } else {
      log.warn(name, 'play ${item.id} on $target: $error');
    }
    return error;
  }

  // ── Saved picks ───────────────────────────────────────────────────

  /// Saved picks playing now, by owner: the source, the speaker and how
  /// the speaker was set before, to put back.
  final _picks = <String, _PickPlay>{};

  /// Whether [owner] has a pick playing.
  bool pickPlaying(String owner) => _picks.containsKey(owner);

  /// The source a picker works with: the shared one, except Home
  /// Assistant, whose media tree belongs to a speaker. The picker's own
  /// copy follows the speaker picked there, so the library's stays on
  /// the followed one.
  /// Resolves a personal Music Assistant token when the music picker is
  /// scoped to a specific Kiosk Satellite user or Music Assistant user.
  Future<String?> Function({
    String? userId,
    String? maUserId,
    String? maToken,
    bool clearMaToken,
  })?
  maTokenForPicker;

  /// Resolves the personal playlist `MusicPick` and user-scoped Music
  /// Assistant `LibrarySource` for a voice request's [speaking] identity.
  Future<({MusicPick? playlistPick, LibrarySource? maSource})> Function(
    Speaking? speaking,
  )?
  resolveSpeakerMusic;

  /// A Music Assistant library source authenticated with [maToken] rather
  /// than the shared server token, or null when Music Assistant's server
  /// URL or [maToken] is empty.
  LibrarySource? maSourceForToken(String maToken) {
    final baseUrl = _settings.get(defs.sendspinMaUrl).trim();
    final tok = maToken.trim();
    if (baseUrl.isEmpty || tok.isEmpty) return null;
    final api = MusicAssistantApi(baseUrl: baseUrl, token: tok);
    return MaLibrarySource(
      call: (command, args) async {
        final res = await api.call(
          command,
          args: args,
          timeout: const Duration(seconds: 15),
        );
        if (res.ok) return {'ok': true, 'result': res.result};
        return {
          'ok': false,
          'error': {'message': res.error ?? 'Music Assistant request failed'},
        };
      },
      webBase: () => musicAssistantWebUrl(_settings.get(defs.sendspinMaUrl)),
      ownQueueId: _ownQueueId,
      playlistNewestFirst: () =>
          _settings.get(defs.libraryPlaylistOrder) == 'newest',
    );
  }

  /// Resolves a Music Assistant library source scoped to [userId],
  /// [maUserId] or [maToken], falling back to the shared Music Assistant
  /// picker source when no personal token applies.
  Future<LibrarySource?> scopedMaPickerSource({
    String? userId,
    String? maUserId,
    String? maToken,
    bool clearMaToken = false,
  }) async {
    final tok = await maTokenForPicker?.call(
      userId: userId,
      maUserId: maUserId,
      maToken: maToken,
      clearMaToken: clearMaToken,
    );
    if (tok != null && tok.isNotEmpty) {
      final scoped = maSourceForToken(tok);
      if (scoped != null) return scoped;
    }
    return pickerSource('ma', '');
  }

  LibrarySource? pickerSource(String key, String speaker) {
    if (key != 'ha') return sourceFor(key);
    if (!available.contains('ha')) return null;
    // Every entry: what the library hides stays pickable and searchable.
    final ha = _pickerHa ??= (_build('ha')..hidden = () => const {});
    if (ha is HaLibrarySource) unawaited(ha.follow(speaker));
    return ha;
  }

  LibrarySource? _pickerHa;

  /// The lists the music picker offers out of [all]. Genres stay in the
  /// library: a genre opens on shelves, which the picker does not draw.
  static List<LibraryCategory> pickerCategories(List<LibraryCategory> all) => [
    for (final c in all)
      if (c.kind != LibraryKind.genre) c,
  ];

  /// The list a random pick draws from in [src], null where it has none.
  static LibraryCategory? randomCategory(LibrarySource src, RandomPick r) {
    final keys = switch (r) {
      RandomPick.tracks => const ['tracks'],
      RandomPick.favorites =>
        src.key == 'sonos' ? const ['favorites'] : const ['tracks'],
      RandomPick.playlists => const ['playlists', 'sonos_playlists'],
      RandomPick.albums => const ['albums'],
      RandomPick.radio => const ['radios', 'radio'],
    };
    return src.categories.where((c) => keys.contains(c.key)).firstOrNull;
  }

  /// The random picks [src] can draw, in the order the picker lists them.
  static List<RandomPick> randomPicks(LibrarySource src) => [
    for (final r in RandomPick.values)
      if (randomCategory(src, r) != null &&
          (r != RandomPick.favorites || src.hasFavorites || src.key == 'sonos'))
        r,
  ];

  Future<LibraryItem?> _draw(LibrarySource src, RandomPick r) async {
    final category = randomCategory(src, r);
    if (category == null) return null;
    return src.randomItem(
      category,
      favorites: r == RandomPick.favorites && src.key != 'sonos',
    );
  }

  /// Play [pick] for [owner]: lend its speaker the followed player, set
  /// its shuffle, repeat and [volume], play it and wait until the speaker
  /// says it plays. Answers null, or what went wrong, with everything put
  /// back already.
  ///
  /// This device's own player takes a few seconds to come up in Music
  /// Assistant after the switch, so a play there is tried again until
  /// [settle] runs out. Another speaker gets one try.
  Future<String?> startPick(
    MusicPick pick, {
    required String owner,
    String? userId,
    int? volume,
    bool repeat = false,
    Duration ease = Duration.zero,
    Duration settle = const Duration(seconds: 20),
    Duration confirm = const Duration(seconds: 15),
  }) async {
    if (_picks.containsKey(owner)) await endPick(owner);
    final trimmedUser = (userId ?? '').trim();
    final src = (pick.source == 'ma' && trimmedUser.isNotEmpty)
        ? await scopedMaPickerSource(userId: trimmedUser)
        : pickerSource(pick.source, pick.speaker);
    if (src == null) return 'no_source';
    // Registered before the first wait, so a newer start or an end for
    // the same owner can tell this one is no longer theirs.
    final play = _PickPlay(src, pick.speaker);
    _picks[owner] = play;
    bool current() => identical(_picks[owner], play);
    // Not current any more: started over, the newer start owns it, or
    // ended while this one came up, whatever this one did is undone.
    Future<String> gone() async {
      if (_picks[owner] == null) {
        await _release(owner, play, stop: !play.keep);
      }
      return 'replaced';
    }

    final lent = await commands.execute('mediaBorrow', {
      'owner': owner,
      'player': pick.speaker,
      'name': pick.speakerName,
    });
    if (!current()) return gone();
    if (!lent.ok) {
      _picks.remove(owner);
      return lent.error ?? 'no_speaker';
    }
    final speaker = pick.speaker.isEmpty ? 'this device' : pick.speaker;
    try {
      final item = pick.item ?? await _draw(src, pick.random!);
      if (item == null) throw const LibraryError('nothing to play');
      final until = DateTime.now().add(settle);
      final retry = pick.speaker.isEmpty;
      String? error;
      while (true) {
        play.before ??= await _step<SpeakerState?>(
          src.speakerState(pick.speaker),
        );
        await _step(
          src.setPlayModes(
            pick.speaker,
            shuffle: pick.shuffle && pick.canShuffle,
            repeat: repeat ? 'all' : null,
          ),
        );
        if (volume != null) {
          // Easing in starts quiet; the ramp takes it up once it plays.
          await _step(
            src.setSpeakerVolume(
              pick.speaker,
              ease > Duration.zero ? _easeFloor : volume,
            ),
          );
        }
        play.played = true;
        try {
          error = await src
              .play(item, PlayMode.replace, pick: pick.speaker)
              .timeout(const Duration(seconds: 30));
        } catch (e) {
          error = '$e';
        }
        // Only this device's own player is worth the wait: another
        // speaker that refuses now is off or out of reach.
        if (!current()) return gone();
        if (error == null || !retry || DateTime.now().isAfter(until)) break;
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!current()) return gone();
      }
      if (error != null) throw LibraryError(error);
      final started = await _started(confirm);
      // Ended or started over while it came up: whoever did that owns the
      // speaker now.
      if (!current()) return gone();
      if (!started) {
        throw const LibraryError('the speaker did not start playing');
      }
      if (volume != null && ease > Duration.zero) {
        _ramp(play, volume, ease);
      }
      log.info(
        name,
        '$owner plays ${item.kind.name} "${item.title}" on $speaker'
        '${pick.shuffle && pick.canShuffle ? ', shuffled' : ''}',
      );
      return null;
    } catch (e) {
      if (!current()) return gone();
      log.warn(name, '$owner could not play on $speaker: $e');
      await endPick(owner);
      return '$e';
    }
  }

  /// [owner]'s pick is over: stop it, put the speaker's shuffle, repeat
  /// and volume back and give the followed player back. With [stop] false,
  /// the music keeps playing on its speaker, its shuffle, repeat and
  /// volume go back and Now Playing stays on that speaker.
  Future<void> endPick(String owner, {bool stop = true}) async {
    final play = _picks.remove(owner);
    final keep = !stop && (play == null || play.played);
    if (play != null) play.keep = keep;
    await _release(owner, play, stop: !keep);
  }

  Future<void> _release(
    String owner,
    _PickPlay? play, {
    bool stop = true,
  }) async {
    if (play != null) {
      play.ramp?.cancel();
      final src = play.source;
      if (stop) {
        // Out of the queue too, and gone from the player before it goes
        // back: a paused track left behind would bring Now Playing and the
        // floating player up the moment the alarm lets go.
        await _step(src.clearSpeaker(play.speaker));
        await _cleared(const Duration(seconds: 3));
      }
      final before = play.before;
      if (before != null) {
        await _step(
          src.setPlayModes(
            play.speaker,
            shuffle: before.shuffle,
            repeat: before.repeat,
          ),
        );
        if (before.volume != null) {
          await _step(src.setSpeakerVolume(play.speaker, before.volume!));
        }
      }
    }
    await commands.execute('mediaReturn', {
      'owner': owner,
      if (!stop) 'keep': true,
    });
  }

  /// Where an eased in pick starts, out of 100.
  static const _easeFloor = 2;

  /// Take the speaker from [_easeFloor] to [target] over [over], a step a
  /// second, the way the alarm tone eases in.
  void _ramp(_PickPlay play, int target, Duration over) {
    final started = DateTime.now();
    var last = _easeFloor;
    play.ramp = Timer.periodic(const Duration(seconds: 1), (timer) {
      final t =
          DateTime.now().difference(started).inMilliseconds /
          over.inMilliseconds;
      final level = t >= 1
          ? target
          : (_easeFloor + (target - _easeFloor) * t).round();
      if (t >= 1) timer.cancel();
      if (level == last) return;
      last = level;
      unawaited(_step(play.source.setSpeakerVolume(play.speaker, level)));
    });
  }

  /// One step of a pick's play, bounded, and quiet about a speaker that
  /// does not answer: the steps after it still run.
  Future<T?> _step<T>(Future<T> step) async {
    try {
      return await step.timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Until the followed player, the lent speaker still, shows no track,
  /// at most [within].
  Future<void> _cleared(Duration within) async {
    final now = _nowPlaying;
    if (now == null) return;
    bool empty() => '${now.value?['title'] ?? ''}'.isEmpty;
    if (empty()) return;
    final done = Completer<void>();
    void check() {
      if (empty() && !done.isCompleted) done.complete();
    }

    now.addListener(check);
    try {
      await done.future.timeout(within, onTimeout: () {});
    } finally {
      now.removeListener(check);
    }
  }

  /// Whether the followed player, the lent speaker now, says it plays
  /// within [within].
  Future<bool> _started(Duration within) async {
    final now = _nowPlaying;
    if (now == null) return true;
    bool playing() => now.value?['playing'] == true;
    if (playing()) return true;
    final done = Completer<bool>();
    void check() {
      if (playing() && !done.isCompleted) done.complete(true);
    }

    now.addListener(check);
    try {
      return await done.future.timeout(within, onTimeout: () => playing());
    } finally {
      now.removeListener(check);
    }
  }

  /// Covers handed to the remote admin, the only ones it may fetch
  /// through the device.
  final _handedArt = <String>{};

  Map<String, Object?> itemJson(LibraryItem item, String source) {
    for (final url in [item.art, item.artDark]) {
      if (url == null || url.isEmpty) continue;
      _handedArt.add(url);
      if (_handedArt.length > 3000) _handedArt.remove(_handedArt.first);
    }
    return libraryItemToJson(item, source);
  }

  bool _hasMaUserScope(Map<String, Object?> p) =>
      '${p['maUserId'] ?? ''}'.trim().isNotEmpty ||
      '${p['maUser'] ?? ''}'.trim().isNotEmpty ||
      '${p['maToken'] ?? ''}'.trim().isNotEmpty;

  Future<LibrarySource?> _resolvePickerSource(
    Map<String, Object?> p,
    String key,
    String speaker,
  ) async {
    if (key == 'ma' && _hasMaUserScope(p)) {
      return scopedMaPickerSource(
        userId: '${p['maUser'] ?? ''}',
        maUserId: '${p['maUserId'] ?? ''}',
        maToken: '${p['maToken'] ?? ''}',
        clearMaToken: p['clearMaToken'] == true,
      );
    }
    final src = pickerSource(key, speaker);
    if (src is HaLibrarySource) await src.ready;
    return src;
  }

  Future<CommandResult> _pickerCall(
    Map<String, Object?> p,
    Future<Map<String, Object?>> Function(LibrarySource src, String key) run,
  ) async {
    final key = '${p['source'] ?? ''}';
    final src = await _resolvePickerSource(p, key, '${p['speaker'] ?? ''}');
    if (src == null) return const CommandResult.fail('no_source');
    try {
      return CommandResult.ok(await run(src, key));
    } on LibraryError catch (e) {
      return CommandResult.fail(e.message);
    } catch (e) {
      return CommandResult.fail('$e');
    }
  }

  /// Counts a search someone typed, for usage analytics.
  void noteSearch() =>
      unawaited(UsageCounters.bump(_settings, 'library_searches'));

  Future<void> open() async {
    unawaited(UsageCounters.bump(_settings, 'library_opens'));
    await commands.execute('screenOn', const {});
    await commands.execute('bringToFront', const {});
    await commands.execute('stopScreensaver', const {});
    if (visible.value) reopened.value++;
    visible.value = true;
  }

  /// Now Playing over the library, from its player bar: closing it comes
  /// back here.
  Future<void> showNowPlaying() async {
    await commands.execute('showNowPlaying', const {});
  }

  /// A cover's bytes. Music Assistant's image proxy is often self-signed,
  /// Home Assistant's thumbnails need the token, a Sonos serves plain
  /// HTTP.
  Future<Uint8List?> loadArt(String url) => _art.load(url, _fetchArt);

  /// A cover already loaded, for drawing it in the first frame.
  Uint8List? cachedArt(String url) => _art.peek(url);

  /// One client for every cover, so a page of them reuses a few kept-alive
  /// connections instead of a TLS handshake each.
  late final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 20)
    ..maxConnectionsPerHost = 6
    ..badCertificateCallback = (cert, host, port) {
      final maHost =
          Uri.tryParse(
            musicAssistantWebUrl(_settings.get(defs.sendspinMaUrl)) ?? '',
          )?.host ??
          '';
      return CertificateLog.dart(
        'library artwork',
        host,
        cert,
        host.isNotEmpty && host == maHost
            ? 'it is the Music Assistant host'
            : null,
      );
    };

  Future<Uint8List?> _fetchArt(String url) async {
    // A provider logo comes inline.
    if (url.startsWith('data:')) {
      try {
        return UriData.parse(url).contentAsBytes();
      } on FormatException {
        return null;
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) {
      // No host to fetch from: a cover the player itself holds.
      final player = _playerArtwork;
      return player == null ? null : await player(url);
    }
    final haBase = Uri.tryParse(
      defs.normalizeBaseUrl(_settings.get(defs.haUrl)),
    );
    final toHa =
        haBase != null &&
        haBase.host.isNotEmpty &&
        uri.host == haBase.host &&
        uri.port == haBase.port &&
        uri.path.startsWith('/api/');
    try {
      return await () async {
        final request = await _http.getUrl(uri);
        if (toHa) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer ${_settings.get(defs.haToken).trim()}',
          );
        }
        final response = await request.close();
        if (response.statusCode != 200) {
          await response.drain<void>();
          return null;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          bytes.add(part);
        }
        return bytes.takeBytes();
      }().timeout(const Duration(seconds: 15));
    } catch (_) {
      return null;
    }
  }

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'openMusicLibrary',
          description:
              'Open the Music Library on the kiosk: browse Music Assistant, '
              'a Home Assistant speaker or a Sonos household and play on a '
              'speaker.',
          handler: (_) async {
            if (available.isEmpty) {
              return const CommandResult.fail(
                'no music source is set up: Music Assistant, Home Assistant '
                'or a Sonos speaker',
              );
            }
            await open();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'musicLibraryVoiceRequest',
          description:
              'What the Kiosk Satellite music script asks for, answered in '
              'the shape the script hands back to the LLM.',
          params: const {
            'action':
                'play, show, now_playing, pause, resume, next, previous, '
                'volume, volume_up, volume_down, queue, clear_queue or '
                'speakers',
            'query': 'What to play or search for',
            'kind':
                'track, album, artist, playlist, radio, podcast or '
                'audiobook',
            'artist': 'Whose, when the user says',
            'mode': 'replace, next, add or radio',
            'speaker': 'A speaker the user names',
            'level': 'Volume, 0 to 100',
          },
          // The voice requests manager logs each one with its outcome.
          quiet: true,
          handler: (p) async => CommandResult.ok(await requests.handle(p)),
        ),
      )
      ..register(
        Command(
          name: 'musicPickStart',
          description:
              'Play a saved music pick (as the music picker makes it) for '
              'an owner: its speaker is lent the followed player until '
              'musicPickStop. Fails, with everything put back, when the '
              'speaker does not start playing.',
          params: const {
            'pick': 'the pick: source, item or random, shuffle, speaker',
            'owner': 'who plays it, preview for the picker',
            'userId': 'optional Kiosk Satellite user ID for personal MA token',
            'volume': 'the speaker volume while it plays, 0 to 100',
            'repeat': 'true to repeat it until stopped',
            'easeMs':
                'start quiet and rise to the volume over this many '
                'milliseconds',
          },
          handler: (p) async {
            final pick = MusicPick.fromJson(p['pick']);
            if (pick == null) return const CommandResult.fail('no pick');
            final owner = '${p['owner'] ?? 'preview'}';
            final userId = '${p['userId'] ?? ''}'.trim();
            final volume = p['volume'];
            final ease = p['easeMs'];
            final error = await startPick(
              pick,
              owner: owner,
              userId: userId.isEmpty ? null : userId,
              volume: volume is num ? volume.round() : null,
              repeat: p['repeat'] == true,
              ease: Duration(
                milliseconds: ease is num ? ease.round().clamp(0, 600000) : 0,
              ),
            );
            return error == null
                ? const CommandResult.ok()
                : CommandResult.fail(error);
          },
        ),
      )
      ..register(
        Command(
          name: 'musicPickStop',
          description:
              'Stop what musicPickStart plays for an owner and give the '
              'followed player back. With keepPlaying true, the music stays '
              'playing on its speaker, its volume and modes go back and Now '
              'Playing keeps following that speaker.',
          params: const {
            'owner': 'who plays it',
            'keepPlaying':
                'true to leave the music playing and keep following its speaker',
          },
          handler: (p) async {
            await endPick(
              '${p['owner'] ?? 'preview'}',
              stop: p['keepPlaying'] != true,
            );
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'libraryPickerSource',
          description:
              'What the music picker shows for a source: the sources set '
              'up, its lists, random picks, whether it searches and its '
              'speakers.',
          params: const {
            'source': 'ma, ha or sonos; the first set up when left out',
            'speaker': 'the speaker picked, for a Home Assistant tree',
            'maUser': 'optional Kiosk Satellite user id for personal MA scope',
            'maUserId': 'optional Music Assistant user_id for personal MA scope',
            'maToken': 'optional unsaved Music Assistant personal token',
            'clearMaToken': 'true when the saved MA token was cleared in UI',
          },
          secretParams: const {'maToken'},
          handler: (p) async {
            final scopedMa = _hasMaUserScope(p);
            final have = available;
            if (have.isEmpty && !scopedMa) {
              return const CommandResult.fail('no_source');
            }
            final want = '${p['source'] ?? ''}';
            final key = scopedMa && (want.isEmpty || want == 'ma')
                ? 'ma'
                : (have.contains(want) ? want : have.first);
            final src = await _resolvePickerSource(
              p,
              key,
              '${p['speaker'] ?? ''}',
            );
            if (src == null) return const CommandResult.fail('no_source');
            final sources = have.contains(key) ? have : [key, ...have];
            final (speakers, note) = have.contains(key)
                ? await this.speakers(key)
                : (const <LibrarySpeaker>[], null);
            // Every list: what the library hides stays pickable.
            final cats = pickerCategories(await src.listedCategories());
            return CommandResult.ok({
              'sources': sources,
              // The names of the sources plugin players offer, which the
              // picker cannot translate.
              'names': {
                for (final k in have)
                  if (PluginPlayers.published.value[k] case final player?)
                    k: player.name,
              },
              'source': key,
              'followed': pick.value,
              'categories': [
                for (final c in cats) {'key': c.key, 'kind': c.kind.name},
              ],
              'random': [
                for (final r in randomPicks(src))
                  if (cats.any((c) => c.key == randomCategory(src, r)?.key))
                    r.name,
              ],
              'search': src.hasSearch,
              // A tree of its own to walk: a Home Assistant speaker's or a
              // plugin's.
              'browse': key == 'ha' || PluginPlayers.isPick(key),
              'speakers': [
                for (final s in speakers)
                  {
                    'pick': s.pick,
                    'name': s.name,
                    'available': s.available,
                    'self': s.self,
                  },
              ],
              'note': ?note,
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'libraryPickerList',
          description: 'A page of one of a source\'s lists, for the picker.',
          params: const {
            'source': 'ma, ha or sonos',
            'category': 'the list key',
            'offset': 'where the page starts',
            'maUser': 'optional Kiosk Satellite user id for personal MA scope',
            'maUserId': 'optional Music Assistant user_id for personal MA scope',
            'maToken': 'optional unsaved Music Assistant personal token',
            'clearMaToken': 'true when the saved MA token was cleared in UI',
          },
          secretParams: const {'maToken'},
          handler: (p) => _pickerCall(p, (src, key) async {
            final category = src.categories
                .where((c) => c.key == '${p['category']}')
                .firstOrNull;
            if (category == null) return {'items': const [], 'more': false};
            final offset = p['offset'];
            final page = await src.list(
              category,
              offset: offset is num ? offset.toInt() : 0,
              sort: sortFor(src, category),
            );
            return {
              'items': [for (final i in page.items) itemJson(i, key)],
              'more': page.more,
            };
          }),
        ),
      )
      ..register(
        Command(
          name: 'libraryPickerSearch',
          description: 'Search a source, for the picker.',
          params: const {
            'source': 'ma, ha or sonos',
            'query': 'what to find',
            'maUser': 'optional Kiosk Satellite user id for personal MA scope',
            'maUserId': 'optional Music Assistant user_id for personal MA scope',
            'maToken': 'optional unsaved Music Assistant personal token',
            'clearMaToken': 'true when the saved MA token was cleared in UI',
          },
          secretParams: const {'maToken'},
          handler: (p) => _pickerCall(p, (src, key) async {
            final shelves = await src.search('${p['query'] ?? ''}');
            return {
              'items': [
                for (final shelf in shelves)
                  for (final i in shelf.items) itemJson(i, key),
              ],
            };
          }),
        ),
      )
      ..register(
        Command(
          name: 'libraryPickerOpen',
          description:
              'An album, playlist, artist or folder opened in the picker: '
              'its tracks or children.',
          params: const {'source': 'ma, ha or sonos', 'item': 'the entry'},
          handler: (p) => _pickerCall(p, (src, key) async {
            final item = libraryItemFromJson(p['item']);
            if (item == null) throw const LibraryError('no item');
            if (item.kind == LibraryKind.folder) {
              final page = await src.browse(item);
              return {
                'items': [for (final i in page.items) itemJson(i, key)],
              };
            }
            final detail = await src.open(item);
            return {
              'item': itemJson(detail.item, key),
              'items': [for (final i in detail.tracks) itemJson(i, key)],
            };
          }),
        ),
      )
      ..register(
        Command(
          name: 'libraryPickerBrowse',
          description: 'The root of a Home Assistant speaker\'s media tree.',
          params: const {'source': 'ha', 'speaker': 'the speaker picked'},
          handler: (p) => _pickerCall(p, (src, key) async {
            final page = await src.browseFolder(null);
            return {
              'items': [for (final i in page.items) itemJson(i, key)],
            };
          }),
        ),
      )
      ..register(
        Command(
          name: 'libraryArt',
          description:
              'A cover the picker listed, fetched by the device, as '
              'base64.',
          params: const {'url': 'the cover address'},
          quiet: true,
          handler: (p) async {
            final url = '${p['url'] ?? ''}';
            if (!_handedArt.contains(url)) {
              return const CommandResult.fail('unknown cover');
            }
            final bytes = await loadArt(url);
            if (bytes == null) return const CommandResult.fail('no cover');
            return CommandResult.ok({'data': base64Encode(bytes)});
          },
        ),
      )
      ..register(
        Command(
          name: 'libraryHideable',
          description:
              'What each music source lists for Show lists and folders: its '
              'lists and the entries at the root of Browse, hidden ones '
              'included.',
          handler: (_) async => CommandResult.ok({
            'sources': [
              for (final h in await hideable())
                {
                  'source': h.key,
                  // A plugin player's library, by the name its player shows.
                  'name': ?PluginPlayers.published.value[h.key]?.name,
                  if (h.speaker.isNotEmpty) 'speaker': h.speaker,
                  'categories': h.categories,
                  'entries': [
                    for (final i in h.entries)
                      {'id': i.id, 'title': i.title, 'kind': i.kind.name},
                  ],
                  'error': ?h.error,
                },
            ],
          }),
        ),
      )
      ..register(
        Command(
          name: 'hideMusicLibrary',
          description: 'Close the Music Library.',
          handler: (_) async {
            visible.value = false;
            return const CommandResult.ok();
          },
        ),
      );
  }
}
