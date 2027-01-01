import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/json_worker.dart';
import '../../core/logging.dart';
import '../home_assistant/entity_list.dart';

/// The native dashboards' own Home Assistant connection. It subscribes to
/// the entities of what is on screen, calls services for the cards and
/// fetches Home Assistant's state words in the app's language.
///
/// Kept apart from the plugin socket: that one caps messages at 32 KB for
/// plugins, and the registries a dashboard reads run past that.
class DashboardHaSocket {
  DashboardHaSocket({
    required this.baseUrl,
    required this.token,
    required this.log,
    required this.onEntities,
    this.onTranslations,
    this.onPrecisions,
    this.onNames,
    this.language,
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _channelFactory =
           channelFactory ??
           ((uri) => IOWebSocketChannel.connect(
             uri,
             // A network that goes quiet, as when the access point dies,
             // closes the connection within two pings: about 20 seconds.
             pingInterval: const Duration(seconds: 10),
             connectTimeout: const Duration(seconds: 10),
           ));

  final String Function() baseUrl;
  final String Function() token;
  final Logger log;

  /// Each `subscribe_entities` event, compressed as Home Assistant sends it.
  final void Function(Map event) onEntities;

  /// The domains whose service names the more info dialog shows, and
  /// the dialog that asks for an alarm's or a lock's code.
  static const serviceDomains = {
    'alarm_control_panel',
    'light',
    'cover',
    'lock',
    'climate',
    'switch',
    'fan',
    'homeassistant',
    'input_boolean',
    'scene',
    'script',
    'button',
    'input_button',
    'automation',
    'vacuum',
  };

  /// Whether a `services` translation key is a name the dialog shows: the
  /// name of a service or of one of its fields, in [serviceDomains]. The
  /// descriptions and every other integration's services are left out.
  @visibleForTesting
  static bool keepServiceWord(String key) {
    final parts = key.split('.');
    if (parts.length < 5 || parts.last != 'name') return false;
    if (!serviceDomains.contains(parts[1])) return false;
    return parts.length == 5 || (parts.length == 7 && parts[4] == 'fields');
  }

  /// Home Assistant's `entity_component` words, keyed as it keys them
  /// (`component.light.entity_component._.state.on`).
  final void Function(Map<String, String> words)? onTranslations;

  /// Each entity's display precision from Home Assistant's entity
  /// registry: the one set on the entity, else the integration's
  /// suggestion. Entities with neither are absent.
  final void Function(Map<String, int> precisions)? onPrecisions;

  /// The own names of the entities just read from Home Assistant's entity
  /// registry: the one a person gave the entity, else the integration's.
  /// That is "Power" for the entity whose `friendly_name` is "Freezer
  /// Power". Null for an entity with no name of its own, as a device's
  /// main entity. Only the entities whose name is new or changed are in
  /// it.
  final void Function(Map<String, String?> names)? onNames;

  /// The app's language, for the state words.
  final String Function()? language;

  final WebSocketChannel Function(Uri uri) _channelFactory;

  /// True while authenticated.
  final connected = ValueNotifier<bool>(false);

  /// Why the last attempt to connect failed, as the error said it, or null
  /// once a connection opens. The Overview shows it beside Connecting.
  final failure = ValueNotifier<String?>(null);

  /// Notes why an attempt to reach [at] failed: in the log once and again
  /// only when the reason changes, so a connection that keeps failing the
  /// same way says so once, not on every retry.
  void _failed(String at, Object error) {
    var reason = '$error'.split('\n').first.trim();
    // The channel wraps the socket's own error.
    reason = reason.replaceFirst(RegExp(r'^WebSocketChannelException:\s*'), '');
    if (reason.isEmpty) reason = error.runtimeType.toString();
    if (failure.value == reason) return;
    failure.value = reason;
    log.warn(
      'dashboards',
      'Native dashboards could not connect to Home Assistant at $at: $reason',
    );
  }

  /// From this many characters on, a frame is decoded off the UI thread.
  @visibleForTesting
  static int offThreadFrom = 64 * 1024;

  /// The large frame being decoded and the frames waiting behind it.
  Future<void>? _decoding;

  // Shared warm isolate so large frames do not pay isolate spawn overhead.
  static Future<Object?> _decodeOffThread(String raw) =>
      JsonWorker.decode(raw, threshold: 0);

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _listener;
  int _nextId = 1;
  int _generation = 0;
  final _pending = <int, Completer<Map>>{};
  Set<String> _wanted = const {};
  int? _entitySub;

  /// The subscription to entity registry changes, which can change a
  /// display precision or a name.
  int? _registrySub;
  Timer? _precisionsSoon;

  /// The display precisions known, by sensor, and the names as last told
  /// to [onNames], by entity. Then the entities already asked about on
  /// this connection and those whose registry entry changed since.
  final _precisions = <String, int>{};
  final _names = <String, String?>{};
  final _precisionsAsked = <String>{};
  final _precisionsDue = <String>{};
  Set<String> _subscribed = const {};
  bool _running = false;

  /// Whether the connection stays open with no entity watched, as while a
  /// native dashboard is on screen: a button on it can call a service.
  bool _keepOpen = false;

  /// Nothing wants the connection: no entity, no subscription, and no
  /// dashboard on screen that keeps it.
  bool get _idle => _wanted.isEmpty && _subs.isEmpty && !_keepOpen;
  Timer? _retry;
  int _retrySeconds = 1;
  String? _wordsLanguage;

  /// Subscriptions besides the entities', by handle: the message that
  /// opens each and what its events go to. Sent again on every connect.
  final _subs = <int, (Map<String, Object?>, void Function(Map event))>{};

  /// What a subscription does when Home Assistant refuses it, as for a
  /// template with a syntax error, by handle.
  final _subErrors = <int, void Function(String error, [String? code])>{};

  /// The id each open subscription has on this connection, by handle.
  final _subIds = <int, int>{};
  int _nextHandle = 1;

  /// The wait before each refused subscription [askAgain] asks for, by
  /// handle, and how many times it was asked again on this connection.
  final _askAgain = <int, Timer>{};
  final _askedAgain = <int, int>{};

  /// Keeps the connection open and subscribed to [ids]. An empty set
  /// closes it, unless a subscription such as a card's template is open
  /// or [keepOpen] holds it, as while a native dashboard is on screen.
  void watch(Set<String> ids, {bool keepOpen = false}) {
    final released = _keepOpen && !keepOpen;
    _keepOpen = keepOpen;
    // The same entities as now: the subscription stands, and Home
    // Assistant is not asked to send every state again.
    if (_running && setEquals(_wanted, ids) && !released) return;
    _wanted = Set.unmodifiable(ids);
    if (_idle) {
      stop();
      return;
    }
    if (!_running) {
      _running = true;
      unawaited(_connect());
    } else if (connected.value) {
      _subscribe();
      _askPrecisions();
    }
  }

  /// Opens the connection for a one-off ask, waiting at most [timeout]
  /// for it. True once it is open.
  Future<bool> open({Duration timeout = const Duration(seconds: 10)}) async {
    if (connected.value) return true;
    if (!_running) {
      _running = true;
      unawaited(_connect());
    }
    final done = Completer<bool>();
    void follow() {
      if (connected.value && !done.isCompleted) done.complete(true);
    }

    connected.addListener(follow);
    final timer = Timer(timeout, () {
      if (!done.isCompleted) done.complete(false);
    });
    try {
      return await done.future;
    } finally {
      timer.cancel();
      connected.removeListener(follow);
    }
  }

  /// Closes a connection [open] made when no entities are watched.
  void close() {
    if (_wanted.isEmpty && !_keepOpen) stop();
  }

  void stop() {
    _running = false;
    _retry?.cancel();
    _drop();
  }

  /// Whether a connection is wanted, open or not.
  bool get running => _running;

  /// Tries again now rather than after the wait between attempts, as when
  /// the network comes back.
  void retryNow() {
    if (!_running || connected.value) return;
    _retry?.cancel();
    _retrySeconds = 1;
    _drop();
    unawaited(_connect());
  }

  /// Connects again from scratch, as after the Home Assistant address or
  /// token changed, when something is wanted. The connection open with the
  /// old ones goes, and a connection that could not start for want of
  /// them starts now.
  void reconnect() {
    if (_idle) return;
    _retry?.cancel();
    _drop();
    _retrySeconds = 1;
    _running = true;
    unawaited(_connect());
  }

  /// Sends [message] and answers with its `result` frame, or null when the
  /// connection is not open or the call times out.
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final channel = _channel;
    if (channel == null || !connected.value) return null;
    final id = _nextId++;
    final done = Completer<Map>();
    _pending[id] = done;
    channel.sink.add(jsonEncode({...message, 'id': id}));
    try {
      return await done.future.timeout(timeout);
    } on TimeoutException {
      _pending.remove(id);
      return null;
    }
  }

  /// Runs `domain.service` and answers whether Home Assistant accepted it.
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    // Closed with nothing watched: open it for this call, then let it go.
    final opened = !_running;
    if (opened) await open();
    final result = await call({
      'type': 'call_service',
      'domain': domain,
      'service': service,
      'service_data': data,
      'target': ?target,
    });
    if (opened) close();
    final ok = result?['success'] == true;
    if (!ok) {
      log.warn(
        'dashboards',
        result == null || result['error'] == 'disconnected'
            ? 'Home Assistant could not be reached for $domain.$service'
            : 'Home Assistant refused $domain.$service: ${result['error']}',
      );
    }
    return ok;
  }

  Future<void> _connect() async {
    final base = baseUrl().trim().replaceFirst(RegExp(r'/+$'), '');
    final key = token().trim();
    if (!_running) return;
    if (base.isEmpty || key.isEmpty) {
      log.warn(
        'dashboards',
        'No Home Assistant connection set up for native dashboards',
      );
      return;
    }
    final generation = ++_generation;
    final ws = base
        .replaceFirst(RegExp('^https://'), 'wss://')
        .replaceFirst(RegExp('^http://'), 'ws://');
    final WebSocketChannel channel;
    final at = '$ws/api/websocket';
    try {
      channel = _channelFactory(Uri.parse(at));
    } catch (e) {
      _failed(at, e);
      _reconnectSoon();
      return;
    }
    _channel = channel;
    void lost([Object? error]) {
      if (generation != _generation) return;
      if (connected.value) {
        log.warn(
          'dashboards',
          'Home Assistant connection for native dashboards lost, reconnecting',
        );
      } else {
        // Closed before Home Assistant let it in: the handshake failed, or
        // the server hung up, as a proxy that does not pass WebSockets on.
        final code = channel.closeCode;
        _failed(
          at,
          error ??
              (code == null
                  ? 'closed before signing in'
                  : 'closed before signing in, code $code'
                        '${channel.closeReason == null || channel.closeReason!.isEmpty ? '' : ' (${channel.closeReason})'}'),
        );
      }
      _drop();
      _reconnectSoon();
    }

    void handle(Object? decoded) {
      for (final frame in decoded is List ? decoded : [decoded]) {
        if (frame is Map) _onFrame(channel, frame, key);
      }
    }

    _listener = channel.stream.listen(
      (raw) {
        if (generation != _generation || raw is! String) return;
        if (raw.length < offThreadFrom && _decoding == null) {
          Object? decoded;
          try {
            decoded = jsonDecode(raw);
          } catch (_) {
            return;
          }
          handle(decoded);
          return;
        }
        // A large answer, as the entity registry of a big Home Assistant
        // or a day of a busy sensor's history, is decoded on a background
        // isolate: here it would hold up the frame on screen. The frames
        // that come after it wait their turn, so all of them are still
        // handled in the order they came.
        if (_decoding == null && raw.length < offThreadFrom) {
          Object? decoded;
          try {
            decoded = jsonDecode(raw);
          } catch (_) {
            return;
          }
          if (generation == _generation) handle(decoded);
          return;
        }
        late final Future<void> mine;
        mine = _decoding = (_decoding ?? Future<void>.value())
            .then((_) async {
              Object? decoded;
              try {
                decoded = raw.length < offThreadFrom
                    ? jsonDecode(raw)
                    : await _decodeOffThread(raw);
              } catch (_) {
                return;
              }
              if (generation == _generation) handle(decoded);
            })
            .whenComplete(() {
              if (identical(_decoding, mine)) _decoding = null;
            });
      },
      onError: (Object e) => lost(e),
      onDone: lost,
      cancelOnError: true,
    );
    unawaited(channel.ready.then<void>((_) {}, onError: (Object e) => lost(e)));
  }

  void _onFrame(WebSocketChannel channel, Map frame, String key) {
    switch (frame['type']) {
      case 'auth_required':
        channel.sink.add(jsonEncode({'type': 'auth', 'access_token': key}));
      case 'auth_ok':
        connected.value = true;
        failure.value = null;
        _retrySeconds = 1;
        log.info(
          'dashboards',
          'Home Assistant connection for native dashboards open',
        );
        _subscribe();
        unawaited(_fetchWords());
        _watchPrecisions();
        for (final handle in _subs.keys) {
          _open(handle);
        }
      case 'auth_invalid':
        log.warn(
          'dashboards',
          'Home Assistant refused the token for native dashboards',
        );
        failure.value = 'auth_invalid: Home Assistant refused the token';
        _running = false;
        _drop();
      case 'result':
        final id = frame['id'];
        if (id is int) _pending.remove(id)?.complete(frame);
        // A subscription Home Assistant refused, as a template that does
        // not parse.
        if (id is int && frame['success'] == false) {
          for (final e in _subIds.entries) {
            if (e.value != id) continue;
            final error = frame['error'];
            _subErrors[e.key]?.call(
              error is Map ? '${error['message'] ?? error['code']}' : '$error',
              error is Map ? error['code']?.toString() : null,
            );
            break;
          }
        }
      case 'event':
        if (frame['id'] == _entitySub && frame['event'] is Map) {
          onEntities(frame['event'] as Map);
        } else if (frame['id'] == _registrySub) {
          // An entity on screen whose entry changed, perhaps its name or
          // its Display precision. A run of changes, as while an
          // integration loads, asks once.
          if (frame['event'] case {
            'data': {'entity_id': final String id},
          } when _wanted.contains(id) && _inRegistryAsk(id)) {
            _precisionsDue.add(id);
            _precisionsSoon?.cancel();
            _precisionsSoon = Timer(const Duration(seconds: 2), () {
              final due = _precisionsDue.toList();
              _precisionsDue.clear();
              unawaited(_fetchPrecisions(due));
            });
          }
        } else if (frame['event'] is Map) {
          for (final e in _subIds.entries) {
            if (e.value == frame['id']) {
              _subs[e.key]?.$2(frame['event'] as Map);
              break;
            }
          }
        }
    }
  }

  void _subscribe() {
    // No entities wanted, as while a template is read: no subscription,
    // since an empty list would ask Home Assistant for every entity.
    if (_wanted.isEmpty) return;
    if (setEquals(_subscribed, _wanted) && _entitySub != null) return;
    final old = _entitySub;
    final channel = _channel;
    if (channel == null) return;
    final id = _nextId++;
    _entitySub = id;
    _subscribed = _wanted;
    channel.sink.add(
      jsonEncode({
        'id': id,
        'type': 'subscribe_entities',
        'entity_ids': _wanted.toList()..sort(),
      }),
    );
    if (old != null) {
      channel.sink.add(
        jsonEncode({
          'id': _nextId++,
          'type': 'unsubscribe_events',
          'subscription': old,
        }),
      );
    }
  }

  /// Opens a subscription with [message], such as
  /// `weather/subscribe_forecast`, whose events go to [onEvent], now when
  /// connected and again on every reconnect. [onError] hears why Home
  /// Assistant refused it, with its error code. Answers a handle for
  /// [unsubscribe]. The connection opens for it when nothing else holds it
  /// open.
  int subscribe(
    Map<String, Object?> message,
    void Function(Map event) onEvent, {
    void Function(String error, [String? code])? onError,
  }) {
    final handle = _nextHandle++;
    _subs[handle] = (message, onEvent);
    if (onError != null) _subErrors[handle] = onError;
    if (connected.value) {
      _open(handle);
    } else if (!_running) {
      _running = true;
      unawaited(_connect());
    }
    return handle;
  }

  /// Opens the subscription [handle] again after a wait, for one Home
  /// Assistant refused for now, as for an entity that is not loaded yet.
  /// The wait doubles each time, from 2 seconds to a minute. A reconnect
  /// asks at once and starts the waits over.
  void askAgain(int handle) {
    if (!connected.value || !_subs.containsKey(handle)) return;
    final asked = _askedAgain[handle] ?? 0;
    _askedAgain[handle] = asked + 1;
    _askAgain[handle]?.cancel();
    _askAgain[handle] = Timer(
      Duration(seconds: asked < 5 ? 2 << asked : 60),
      () {
        _askAgain.remove(handle);
        _open(handle);
      },
    );
  }

  /// Closes the subscription [subscribe] answered [handle] for, and the
  /// connection with the last one when no entities are watched.
  void unsubscribe(int handle) {
    _subs.remove(handle);
    _subErrors.remove(handle);
    _askAgain.remove(handle)?.cancel();
    _askedAgain.remove(handle);
    final id = _subIds.remove(handle);
    final channel = _channel;
    if (id != null && channel != null && connected.value) {
      channel.sink.add(
        jsonEncode({
          'id': _nextId++,
          'type': 'unsubscribe_events',
          'subscription': id,
        }),
      );
    }
    if (_idle && _running) stop();
  }

  void _open(int handle) {
    final sub = _subs[handle];
    final channel = _channel;
    if (sub == null || channel == null) return;
    final id = _nextId++;
    _subIds[handle] = id;
    channel.sink.add(jsonEncode({...sub.$1, 'id': id}));
  }

  /// Fetches Home Assistant's words again when the app's language changed
  /// since the last fetch. Until the connection opens there is nothing to
  /// do: it fetches them as it connects.
  Future<void> refreshWords() async {
    if (connected.value) await _fetchWords();
  }

  Future<void> _fetchWords() async {
    final lang = language?.call() ?? 'en';
    if (onTranslations == null || _wordsLanguage == lang) return;
    // State and attribute names, and the names of services and their
    // fields, for the more info dialog's controls.
    final words = <String, String>{};
    final watch = Stopwatch()..start();
    for (final category in const ['entity_component', 'services']) {
      final result = await call({
        'type': 'frontend/get_translations',
        'language': lang,
        'category': category,
        // Every integration's services, descriptions included, run to
        // megabytes: only the domains the dialog names are asked for.
        if (category == 'services') 'integration': serviceDomains.toList(),
      });
      final resources = result?['result'];
      if (resources is! Map || resources['resources'] is! Map) {
        log.warn(
          'dashboards',
          'Home Assistant gave no $category words in $lang: ${result?['error'] ?? 'no answer'}',
        );
        return;
      }
      for (final e in (resources['resources'] as Map).entries) {
        final key = '${e.key}';
        if (category == 'services' && !keepServiceWord(key)) continue;
        words[key] = '${e.value}';
      }
    }
    _wordsLanguage = lang;
    log.info(
      'dashboards',
      'Home Assistant words in $lang: ${words.length} in ${watch.elapsedMilliseconds} ms',
    );
    onTranslations!(words);
  }

  /// Fetches the names and the display precisions of the entities on
  /// screen now, of those that come on screen later and of those whose
  /// registry entry changes.
  void _watchPrecisions() {
    final channel = _channel;
    if ((onPrecisions == null && onNames == null) || channel == null) return;
    _precisionsAsked.clear();
    _deviceNames = null;
    _askPrecisions();
    final id = _nextId++;
    _registrySub = id;
    channel.sink.add(
      jsonEncode({
        'id': id,
        'type': 'subscribe_events',
        'event_type': 'entity_registry_updated',
      }),
    );
  }

  /// Only a sensor has a display precision in Home Assistant.
  static bool _hasPrecision(String id) => id.startsWith('sensor.');

  /// Whether [id]'s registry entry is read: every entity's for its name,
  /// and a sensor's alone when only the precisions are wanted.
  bool _inRegistryAsk(String id) =>
      onNames != null || (onPrecisions != null && _hasPrecision(id));

  /// Whether registry [entry] is of an entity that may carry its device's
  /// name in its own, which Home Assistant takes off itself since 2026.6.
  static bool _carriesDevice(Object? entry) =>
      entry is Map &&
      entry['has_entity_name'] == false &&
      entry['device_id'] is String;

  /// The devices' names by id, read once a connection and only for an
  /// entity on screen that may carry its device's name in its own
  /// ([_carriesDevice]). Null until read. A Home Assistant from 2026.12 on
  /// never has such an entry, so the device registry is not read there.
  Map<String, String>? _deviceNames;

  Future<void> _fetchDeviceNames() async {
    final result = await call({'type': 'config/device_registry/list'});
    final devices = result?['result'];
    if (devices is! List) return;
    _deviceNames = {
      for (final d in devices)
        if (d is Map && d['id'] is String)
          if (d['name_by_user'] ?? d['name'] case final Object name)
            d['id'] as String: '$name',
    };
  }

  /// Asks for the registry entry of the entities on screen not asked
  /// about yet on this connection.
  void _askPrecisions() {
    if (!connected.value) return;
    final ids = [
      for (final id in _wanted)
        if (_inRegistryAsk(id) && !_precisionsAsked.contains(id)) id,
    ]..sort();
    if (ids.isEmpty) return;
    _precisionsAsked.addAll(ids);
    unawaited(_fetchPrecisions(ids));
  }

  /// The registry entries of [ids] only, a few KB, where the whole
  /// registry for display runs past a megabyte in a big home. The one a
  /// person set wins over the integration's suggestion, as in Home
  /// Assistant's own frontend.
  Future<void> _fetchPrecisions(List<String> ids) async {
    if (ids.isEmpty) return;
    final result = await call({
      'type': 'config/entity_registry/get_entries',
      'entity_ids': ids,
    });
    final entries = result?['result'];
    if (entries is! Map) {
      // Asked again on the next view or connection.
      _precisionsAsked.removeAll(ids);
      return;
    }
    var changed = false;
    if (onNames != null &&
        _deviceNames == null &&
        entries.values.any(_carriesDevice)) {
      await _fetchDeviceNames();
    }
    final renamed = <String, String?>{};
    for (final id in ids) {
      final entry = entries[id];
      final own = entry is Map
          ? entityOwnName(
              name: entry['name'],
              originalName: entry['original_name'],
              carriesDevice: _carriesDevice(entry),
              deviceName: _deviceNames?[entry['device_id']],
            )
          : null;
      if (!_names.containsKey(id) || _names[id] != own) {
        _names[id] = own;
        renamed[id] = own;
      }
      if (!_hasPrecision(id)) continue;
      final precision = switch (entries[id]) {
        {'options': {'sensor': final Map sensor}} =>
          sensor['display_precision'] ?? sensor['suggested_display_precision'],
        _ => null,
      };
      if (precision is int) {
        if (_precisions[id] != precision) {
          _precisions[id] = precision;
          changed = true;
        }
      } else if (_precisions.remove(id) != null) {
        changed = true;
      }
    }
    if (changed) onPrecisions?.call(Map.unmodifiable(_precisions));
    if (renamed.isNotEmpty) onNames?.call(renamed);
  }

  void _drop() {
    _generation++;
    _precisionsSoon?.cancel();
    _precisionsDue.clear();
    _registrySub = null;
    unawaited(_listener?.cancel());
    _listener = null;
    unawaited(_channel?.sink.close());
    _channel = null;
    _entitySub = null;
    _subIds.clear();
    for (final wait in _askAgain.values) {
      wait.cancel();
    }
    _askAgain.clear();
    _askedAgain.clear();
    _subscribed = const {};
    connected.value = false;
    for (final p in _pending.values) {
      if (!p.isCompleted) {
        p.complete(const {'success': false, 'error': 'disconnected'});
      }
    }
    _pending.clear();
  }

  void _reconnectSoon() {
    if (!_running) return;
    _retry?.cancel();
    _retry = Timer(
      Duration(seconds: _retrySeconds),
      () => unawaited(_connect()),
    );
    // At most 10 seconds apart: a Home Assistant that restarts is back
    // within a minute, and its dashboards should follow it at once.
    _retrySeconds = (_retrySeconds * 2).clamp(1, 10);
  }

  void dispose() {
    stop();
    connected.dispose();
    failure.dispose();
  }
}
