import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/json_worker.dart';
import '../voice/ha_socket.dart';

/// Single authenticated `/api/websocket` transport multiplexed across
/// `HomeAssistantManager` commands, `subscribeEntities` watchers and virtual
/// [HaSocket] clients (`VoiceManager`, `VoiceRequestsManager`,
/// `CalendarManager`, `MusicLibraryManager` and `AlarmManager`).
///
/// One TCP and TLS session, one sign-in handshake, strictly ascending message
/// IDs, a single shared heartbeat while subscriptions are active and background
/// JSON decoding for large frames.
class HaConnectionHub {
  HaConnectionHub({
    required this.baseUrl,
    required this.token,
    required this.heartbeatInterval,
    required this.pongTimeout,
    required this.connectTimeout,
  });

  final String Function() baseUrl;
  final String Function() token;
  final Duration Function() heartbeatInterval;
  final Duration Function() pongTimeout;
  final Duration Function() connectTimeout;

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _sub;
  Completer<void>? _connecting;
  Future<void>? _decoding;
  Timer? _heartbeat;
  Timer? _pongDeadline;

  String _connectedBase = '';
  String _connectedToken = '';
  String _connectingBase = '';
  String _connectingToken = '';
  int _generation = 0;
  int _nextId = 1;
  int connections = 0;

  final _pending = <int, Completer<Object?>>{};
  final _events = <int, void Function(Map<String, Object?> event)>{};
  final _dropListeners = <void Function(Object error)>{};

  bool get connected =>
      _channel != null &&
      _connecting == null &&
      _normalizedBase == _connectedBase &&
      token() == _connectedToken;

  String get _normalizedBase =>
      baseUrl().trim().replaceFirst(RegExp(r'/+$'), '');

  /// Creates an isolated [HaSocket] client handle backed by this hub. Closing
  /// the handle unsubscribes only its own subscriptions and leaves the shared
  /// transport running for every other consumer.
  HaSocket createClient() => _HubHaSocketClient(this);

  void addDropListener(void Function(Object error) listener) {
    _dropListeners.add(listener);
  }

  void removeDropListener(void Function(Object error) listener) {
    _dropListeners.remove(listener);
  }

  Future<void> ensure({Duration? timeout}) {
    final base = _normalizedBase;
    final key = token();
    if (base.isEmpty || key.isEmpty) {
      if (_channel != null || _connecting != null) {
        _drop(StateError('Home Assistant not configured'));
      }
      return Future<void>.error(StateError('Home Assistant not configured'));
    }
    if (_channel != null &&
        _connecting == null &&
        base == _connectedBase &&
        key == _connectedToken) {
      return Future<void>.value();
    }
    if (_connecting != null &&
        (base != _connectingBase || key != _connectingToken)) {
      _drop(StateError('Home Assistant settings changed'));
    } else if (_channel != null &&
        (base != _connectedBase || key != _connectedToken)) {
      _drop(StateError('Home Assistant settings changed'));
    }
    var attempt = _connecting;
    if (attempt == null) {
      attempt = Completer<void>();
      unawaited(attempt.future.catchError((Object _) {}));
      _connecting = attempt;
      _connectingBase = base;
      _connectingToken = key;
      unawaited(_connect(base, key, attempt));
    }
    final wait = attempt.future;
    return timeout != null ? wait.timeout(timeout) : wait;
  }

  Future<void> _connect(
    String base,
    String key,
    Completer<void> attempt,
  ) async {
    final ws = base
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    final generation = ++_generation;
    final configuredTimeout = connectTimeout();
    final deadline = configuredTimeout < const Duration(seconds: 10)
        ? configuredTimeout
        : const Duration(seconds: 10);
    WebSocketChannel? channel;
    StreamSubscription<Object?>? sub;
    final authed = Completer<void>();
    unawaited(authed.future.catchError((Object _) {}));

    void abortLocal() {
      if (sub != null) {
        unawaited(sub.cancel().catchError((Object _) {}));
      }
      if (channel != null) {
        unawaited(channel.sink.close().catchError((Object _) {}));
      }
    }

    try {
      channel = IOWebSocketChannel.connect(
        Uri.parse('$ws/api/websocket'),
        connectTimeout: deadline,
        customClient: HttpClient(),
      );
      unawaited(channel.ready.catchError((Object _) {}));
      final activeChannel = channel;
      sub = activeChannel.stream.listen(
        (raw) {
          if (generation != _generation || raw is! String) return;
          if (_decoding == null && raw.length < JsonWorker.offThreadFrom) {
            Map<String, Object?> msg;
            try {
              msg = (jsonDecode(raw) as Map).cast<String, Object?>();
            } catch (_) {
              return;
            }
            _handleFrame(activeChannel, generation, authed, key, msg);
            return;
          }
          late final Future<void> mine;
          mine = _decoding = (_decoding ?? Future<void>.value())
              .then((_) async {
                Object? decoded;
                try {
                  decoded = await JsonWorker.decode(raw);
                } catch (_) {
                  return;
                }
                if (generation != _generation || decoded is! Map) return;
                _handleFrame(
                  activeChannel,
                  generation,
                  authed,
                  key,
                  decoded.cast<String, Object?>(),
                );
              })
              .whenComplete(() {
                if (identical(_decoding, mine)) _decoding = null;
              });
        },
        onError: (Object e) {
          if (!authed.isCompleted) authed.completeError(e);
          if (generation == _generation) _drop(e);
        },
        onDone: () {
          final err = StateError('Home Assistant socket closed');
          if (!authed.isCompleted) authed.completeError(err);
          if (generation == _generation) _drop(err);
        },
        cancelOnError: true,
      );

      await Future.any<void>([
        activeChannel.ready.then((_) => authed.future),
        attempt.future,
      ]).timeout(deadline);

      if (generation != _generation || attempt.isCompleted) {
        abortLocal();
        return;
      }

      _channel = activeChannel;
      _sub = sub;
      _connectedBase = base;
      _connectedToken = key;
      _connecting = null;
      _connectingBase = '';
      _connectingToken = '';
      connections++;
      _syncHeartbeat();
      attempt.complete();
    } catch (e) {
      abortLocal();
      if (!attempt.isCompleted) attempt.completeError(e);
      if (generation == _generation) {
        _drop(e);
      }
    }
  }

  void _handleFrame(
    WebSocketChannel channel,
    int generation,
    Completer<void> authed,
    String key,
    Map<String, Object?> msg,
  ) {
    if (generation != _generation) return;
    switch (msg['type']) {
      case 'auth_required':
        channel.sink.add(jsonEncode({'type': 'auth', 'access_token': key}));
      case 'auth_ok':
        if (!authed.isCompleted) authed.complete();
      case 'auth_invalid':
        if (!authed.isCompleted) {
          authed.completeError(StateError('Home Assistant auth invalid'));
        }
      case 'pong':
        _pongDeadline?.cancel();
        _pongDeadline = null;
      case 'result':
        final id = msg['id'];
        final done = id is int ? _pending.remove(id) : null;
        if (done == null) return;
        if (msg['success'] == true) {
          done.complete(msg['result']);
        } else {
          _events.remove(id);
          _syncHeartbeat();
          final error = msg['error'];
          done.completeError(
            HaError(
              error is Map ? '${error['message'] ?? error}' : '$error',
              code: error is Map ? error['code']?.toString() : null,
              translationKey: error is Map
                  ? error['translation_key']?.toString()
                  : null,
              rawError: error,
            ),
          );
        }
      case 'event':
        final id = msg['id'];
        final event = msg['event'];
        if (id is int && event is Map) {
          _events[id]?.call(event.cast<String, Object?>());
        }
    }
  }

  void _syncHeartbeat() {
    if (_events.isEmpty || !connected) {
      _heartbeat?.cancel();
      _pongDeadline?.cancel();
      _heartbeat = _pongDeadline = null;
      return;
    }
    if (_heartbeat != null) return;
    _heartbeat = Timer.periodic(heartbeatInterval(), (_) {
      if (!connected || _events.isEmpty) {
        _syncHeartbeat();
        return;
      }
      final id = _nextId++;
      try {
        _channel!.sink.add(jsonEncode({'id': id, 'type': 'ping'}));
      } catch (e) {
        _drop(e);
        return;
      }
      _pongDeadline ??= Timer(pongTimeout(), () {
        _drop(StateError('Home Assistant ping timed out'));
      });
    });
  }

  /// Sends a single command and returns its result.
  Future<Object?> request(
    Map<String, Object?> command, {
    Duration timeout = const Duration(seconds: 10),
    Set<int>? ownerPending,
  }) async {
    await ensure(timeout: timeout);
    final channel = _channel;
    if (channel == null) {
      throw StateError('Home Assistant socket closed');
    }
    final id = _nextId++;
    final done = Completer<Object?>();
    _pending[id] = done;
    ownerPending?.add(id);
    channel.sink.add(jsonEncode({...command, 'id': id}));
    try {
      return await done.future.timeout(timeout);
    } finally {
      _pending.remove(id);
      ownerPending?.remove(id);
    }
  }

  /// Subscribes to an event stream and returns its subscription ID alongside
  /// an unsubscribe callback.
  Future<(int, void Function())> subscribeRaw(
    Map<String, Object?> command,
    void Function(Map<String, Object?> event) onEvent, {
    Duration timeout = const Duration(seconds: 10),
    Set<int>? ownerPending,
    Set<int>? ownerSubs,
  }) async {
    await ensure(timeout: timeout);
    final channel = _channel;
    if (channel == null) {
      throw StateError('Home Assistant socket closed');
    }
    final id = _nextId++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _events[id] = onEvent;
    ownerPending?.add(id);
    ownerSubs?.add(id);
    channel.sink.add(jsonEncode({...command, 'id': id}));
    try {
      await done.future.timeout(timeout);
    } catch (_) {
      _events.remove(id);
      ownerSubs?.remove(id);
      _syncHeartbeat();
      rethrow;
    } finally {
      _pending.remove(id);
      ownerPending?.remove(id);
    }
    _syncHeartbeat();
    return (
      id,
      () => unsubscribeById(id, ownerSubs: ownerSubs),
    );
  }

  /// Unsubscribes [id] without blocking on servers that ignore
  /// `unsubscribe_events`.
  void unsubscribeById(int id, {Set<int>? ownerSubs}) {
    ownerSubs?.remove(id);
    if (_events.remove(id) == null) return;
    _syncHeartbeat();
    if (connected) {
      final unsubId = _nextId++;
      try {
        _channel?.sink.add(
          jsonEncode({
            'id': unsubId,
            'type': 'unsubscribe_events',
            'subscription': id,
          }),
        );
      } catch (_) {}
    }
  }

  /// Drops an unauthenticated socket that stalled during sign-in.
  void dropIfConnecting() {
    if (_connecting != null) {
      _drop(TimeoutException('Home Assistant sign-in timed out'));
    }
  }

  void _drop(Object error) {
    _generation++;
    _heartbeat?.cancel();
    _pongDeadline?.cancel();
    _heartbeat = _pongDeadline = null;
    _decoding = null;
    final connecting = _connecting;
    _connecting = null;
    _connectingBase = '';
    _connectingToken = '';
    if (connecting != null && !connecting.isCompleted) {
      connecting.completeError(error);
    }
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    final channel = _channel;
    _channel = null;
    _connectedBase = '';
    _connectedToken = '';
    if (channel != null) {
      unawaited(channel.sink.close().catchError((Object _) {}));
    }
    final pending = _pending.values.toList();
    _pending.clear();
    _events.clear();
    for (final c in pending) {
      if (!c.isCompleted) c.completeError(error);
    }
    for (final listener in _dropListeners.toList()) {
      listener(error);
    }
  }

  /// Drops the active or in-flight connection when credentials changed, or
  /// unconditionally when [force] is true.
  Future<void> reset({bool force = false}) async {
    if (!force) {
      if (_channel == null && _connecting == null) return;
      final base = _normalizedBase;
      final key = token();
      if (base.isNotEmpty && key.isNotEmpty) {
        if (_connecting != null &&
            base == _connectingBase &&
            key == _connectingToken) {
          return;
        }
        if (_connecting == null &&
            _channel != null &&
            base == _connectedBase &&
            key == _connectedToken) {
          return;
        }
      }
    }
    _drop(StateError('Home Assistant settings changed'));
  }

  Future<void> close() async {
    _dropListeners.clear();
    _drop(StateError('closed'));
  }
}

class _HubHaSocketClient extends HaSocket {
  _HubHaSocketClient(this._hub)
    : super(baseUrl: _hub.baseUrl, token: _hub.token);

  final HaConnectionHub _hub;
  final _myPending = <int>{};
  final _mySubs = <int>{};

  @override
  bool get connected => _hub.connected;

  @override
  int get connections => _hub.connections;

  @override
  set connections(int value) {}

  @override
  Future<Object?> request(
    Map<String, Object?> command, {
    Duration timeout = const Duration(seconds: 10),
  }) => _hub.request(command, timeout: timeout, ownerPending: _myPending);

  @override
  Future<Future<void> Function()> subscribe(
    Map<String, Object?> command,
    void Function(Map<String, Object?> event) onEvent, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final (_, unsub) = await _hub.subscribeRaw(
      command,
      onEvent,
      timeout: timeout,
      ownerPending: _myPending,
      ownerSubs: _mySubs,
    );
    return () async => unsub();
  }

  @override
  Future<void> close() async {
    for (final id in _mySubs.toList()) {
      _hub.unsubscribeById(id, ownerSubs: _mySubs);
    }
    for (final id in _myPending.toList()) {
      final done = _hub._pending.remove(id);
      if (done != null && !done.isCompleted) {
        done.completeError(StateError('closed'));
      }
    }
    _myPending.clear();
  }
}
