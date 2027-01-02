import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/json_worker.dart';

/// One authenticated Home Assistant websocket for the native voice
/// satellite: registry lookups, the chat log, related searches, pipeline
/// runs. Connected on first use and again after a drop; nothing reconnects
/// on its own, the next request does. Pings find a connection that died
/// with the Wi-Fi, so it drops instead of looking connected forever.
class HaSocket {
  HaSocket({required this.baseUrl, required this.token});

  /// Read on every connect, so a changed address or token is picked up.
  final String Function() baseUrl;
  final String Function() token;

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _sub;
  Future<void>? _connecting;
  Future<void>? _decoding;
  int _nextId = 1;
  final _pending = <int, Completer<Object?>>{};
  final _events = <int, void Function(Map<String, Object?> event)>{};

  bool get connected => _channel != null && _connecting == null;

  /// Home Assistant's version from `auth_ok`, empty before the first connect.
  String haVersion = '';

  /// Home Assistant 2026.8 added `media_source/search_media`.
  bool get supportsMediaSourceSearch =>
      haVersion.isEmpty || supportsMediaSourceSearchVersion(haVersion);

  static bool supportsMediaSourceSearchVersion(String version) {
    final m = RegExp(r'^(\d+)\.(\d+)\b').firstMatch(version.trim());
    if (m == null) return true;
    final year = int.tryParse(m.group(1)!);
    final month = int.tryParse(m.group(2)!);
    if (year == null || month == null) return true;
    return year > 2026 || (year == 2026 && month >= 8);
  }

  /// Counts the connections made. A subscription lives only as long as its
  /// connection, so a holder compares this to tell it has to subscribe
  /// again.
  int connections = 0;

  Future<void> _ensure() {
    if (_channel != null && _connecting == null) return Future.value();
    return _connecting ??= _connect().whenComplete(() => _connecting = null);
  }

  Future<void> _connect() async {
    final base = baseUrl().trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty || token().isEmpty) {
      throw StateError('Home Assistant not configured');
    }
    final ws = base
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    final channel = IOWebSocketChannel.connect(
      Uri.parse('$ws/api/websocket'),
      pingInterval: const Duration(seconds: 20),
      connectTimeout: const Duration(seconds: 10),
      customClient: HttpClient(),
    );
    // A connect that fails otherwise surfaces as an uncaught error.
    await channel.ready;
    final authed = Completer<void>();
    _channel = channel;
    _sub = channel.stream.listen(
      (raw) {
        if (raw is! String) return;
        void handle(Map<String, Object?> msg) {
          switch (msg['type']) {
            case 'auth_required':
              channel.sink.add(
                jsonEncode({'type': 'auth', 'access_token': token()}),
              );
            case 'auth_ok':
              haVersion = '${msg['ha_version'] ?? ''}';
              if (!authed.isCompleted) authed.complete();
            case 'auth_invalid':
              if (!authed.isCompleted) {
                authed.completeError(
                  StateError('Home Assistant auth invalid'),
                );
              }
            case 'result':
              final id = msg['id'];
              final done = id is int ? _pending.remove(id) : null;
              if (done == null) return;
              if (msg['success'] == true) {
                done.complete(msg['result']);
              } else {
                _events.remove(id);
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

        if (_decoding == null && raw.length < JsonWorker.offThreadFrom) {
          try {
            handle((jsonDecode(raw) as Map).cast<String, Object?>());
          } catch (_) {}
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
              if (!identical(_channel, channel) || decoded is! Map) return;
              handle(decoded.cast<String, Object?>());
            })
            .whenComplete(() {
              if (identical(_decoding, mine)) _decoding = null;
            });
      },
      onError: (Object e) => _drop(e),
      onDone: () => _drop(StateError('Home Assistant socket closed')),
      cancelOnError: true,
    );
    try {
      await authed.future.timeout(const Duration(seconds: 10));
    } catch (e) {
      // Not authed is not connected: the next request starts over.
      _drop(e);
      rethrow;
    }
    connections++;
  }

  void _drop(Object error) {
    _decoding = null;
    _sub?.cancel();
    _sub = null;
    final channel = _channel;
    _channel = null;
    unawaited(channel?.sink.close() ?? Future.value());
    for (final pending in _pending.values) {
      if (!pending.isCompleted) pending.completeError(error);
    }
    _pending.clear();
    _events.clear();
  }

  /// One command and its result.
  Future<Object?> request(
    Map<String, Object?> command, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await _ensure();
    final id = _nextId++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _channel!.sink.add(jsonEncode({...command, 'id': id}));
    try {
      return await done.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  /// A subscription: [onEvent] gets every event until the returned function
  /// unsubscribes (or the socket drops).
  Future<Future<void> Function()> subscribe(
    Map<String, Object?> command,
    void Function(Map<String, Object?> event) onEvent, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await _ensure();
    final id = _nextId++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _events[id] = onEvent;
    _channel!.sink.add(jsonEncode({...command, 'id': id}));
    try {
      await done.future.timeout(timeout);
    } catch (_) {
      _events.remove(id);
      rethrow;
    } finally {
      _pending.remove(id);
    }
    return () async {
      if (_events.remove(id) == null) return;
      try {
        await request({'type': 'unsubscribe_events', 'subscription': id});
      } catch (_) {}
    };
  }

  Future<void> close() async => _drop(StateError('closed'));
}

/// Home Assistant's answer to a command that it ran and refused, as opposed
/// to a command that never reached it.
class HaError extends StateError {
  HaError(super.message, {this.code, this.translationKey, this.rawError});

  /// Home Assistant's error code, such as `service_validation_error`.
  final String? code;

  /// What the error is about when Home Assistant names it, such as
  /// `timer_not_found`.
  final String? translationKey;

  /// Raw error payload returned by Home Assistant.
  final Object? rawError;
}
