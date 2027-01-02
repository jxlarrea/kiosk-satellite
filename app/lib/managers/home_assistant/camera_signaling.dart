import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/logging.dart';

/// Home Assistant's WebRTC signaling for camera entities, over one
/// websocket every camera connection shares.
///
/// A camera asks two things of Home Assistant before it plays: the ICE
/// servers to use, with the data channel its offer has to carry if it
/// needs one (`camera/webrtc/get_client_config`), and the answer to
/// its offer (`camera/webrtc/offer`, HA 2024.11+, issue #124). Each used
/// to open a websocket of its own, so a grid of four cameras made eight
/// TLS handshakes and signed in eight times, and on a slow kiosk those
/// took longer than the rest of the connection together. Here the first
/// camera opens the socket and signs in, and the others, a camera
/// expanded to full screen and every retry ride it. It closes once no
/// camera has used it for [idleClose].
///
/// The ICE servers are also remembered for [configFor], so a camera opened
/// again does not wait for them.
class HaCameraSignaling {
  HaCameraSignaling({
    required this.baseUrl,
    required this.token,
    required this.log,
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _channelFactory =
           channelFactory ??
           ((uri) => IOWebSocketChannel.connect(
             uri,
             // A socket that died without a word is found within the
             // minute, not by the next camera's offer timing out.
             pingInterval: const Duration(seconds: 20),
             connectTimeout: const Duration(seconds: 10),
             customClient: HttpClient(),
           ));

  final String Function() baseUrl;
  final String Function() token;
  final Logger log;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  /// How long the socket stays open with no camera using it.
  @visibleForTesting
  static Duration idleClose = const Duration(seconds: 30);

  /// How long a camera's ICE servers are remembered. Home Assistant Cloud
  /// hands out TURN logins that expire, so not for long.
  @visibleForTesting
  static Duration configFor = const Duration(minutes: 5);

  static const _commandTimeout = Duration(seconds: 10);
  static const _answerTimeout = Duration(seconds: 15);

  _Link? _link;
  final _configs = <String, ({DateTime at, Map<String, Object?>? config})>{};

  /// The RTCConfiguration Home Assistant asks WebRTC clients to use for
  /// [entityId]: ICE servers, which matter beyond the LAN (cloud TURN).
  /// Null when it has none, and the caller streams with the defaults,
  /// which is what a LAN needs. Throws when Home Assistant cannot be asked.
  ///
  /// It also carries `dataChannel`, the name of the data channel Home
  /// Assistant asks the client to open, for the cameras that need one. A
  /// Google Nest camera does: Google refuses an offer without it.
  Future<Map<String, Object?>?> clientConfig(String entityId) async {
    final key = '${baseUrl()} $entityId';
    final cached = _configs[key];
    if (cached != null && DateTime.now().difference(cached.at) < configFor) {
      return cached.config;
    }
    final link = _use();
    try {
      final result = await link
          .command({
            'type': 'camera/webrtc/get_client_config',
            'entity_id': entityId,
          })
          .timeout(_commandTimeout);
      final configuration = result is Map ? result['configuration'] : null;
      final channel = switch (result is Map ? result['dataChannel'] : null) {
        final String name when name.isNotEmpty => name,
        _ => null,
      };
      final config = configuration is Map || channel != null
          ? <String, Object?>{
              if (configuration is Map)
                ...configuration.cast<String, Object?>(),
              'dataChannel': ?channel,
            }
          : null;
      _configs[key] = (at: DateTime.now(), config: config);
      return config;
    } finally {
      _release(link);
    }
  }

  /// Negotiates a WebRTC stream for [entityId]: sends [offer] and answers
  /// with the camera's SDP answer.
  ///
  /// The offer carries its ICE candidates, so nothing is trickled to Home
  /// Assistant. Its side is trickled: the answer arrives as an event and
  /// the backend's candidates keep arriving after it, so the session stays
  /// open for the stream's lifetime passing them to [onCandidate], and the
  /// caller must close it when the stream ends. Closing it also tells
  /// Home Assistant to end the stream on its side.
  Future<({HaWebRtcSession session, String answer})> offer({
    required String entityId,
    required String offer,
    required void Function(Map<String, Object?> candidate) onCandidate,
  }) async {
    final link = _use();
    final answer = Completer<String>();
    late final HaWebRtcSession session;
    int? id;
    session = HaWebRtcSession._(() {
      final sent = id;
      if (sent != null) link.unsubscribe(sent);
      _release(link);
    });
    try {
      id = await link.subscribe(
        {'type': 'camera/webrtc/offer', 'entity_id': entityId, 'offer': offer},
        onEvent: (event) {
          switch ('${event['type']}') {
            case 'answer':
              if (!answer.isCompleted) answer.complete('${event['answer']}');
            case 'candidate':
              final candidate = event['candidate'];
              if (candidate is Map && !session.isClosed) {
                onCandidate(candidate.cast<String, Object?>());
              }
            case 'error':
              final error = StateError('${event['code']}: ${event['message']}');
              if (!answer.isCompleted) {
                answer.completeError(error);
              } else {
                log.warn('ha', 'webrtc $entityId: ${error.message}');
              }
          }
        },
        onError: (error) {
          if (!answer.isCompleted) answer.completeError(error);
        },
        onClosed: () {
          if (!answer.isCompleted) {
            answer.completeError(StateError('signaling socket closed'));
          }
          session._markClosed();
        },
      );
      final sdp = await answer.future.timeout(_answerTimeout);
      return (session: session, answer: sdp);
    } catch (_) {
      // The failure is the caller's to hear once, here.
      unawaited(answer.future.then<void>((_) {}, onError: (Object _) {}));
      await session.close();
      rethrow;
    }
  }

  /// Closes the socket, ending every stream Home Assistant holds for it.
  void close() {
    _link?.close();
    _link = null;
    _configs.clear();
  }

  /// The socket in use, opened and signing in when there is none, or when
  /// the server or the token changed since it was opened.
  _Link _use() {
    final url = _socketUrl(baseUrl()), secret = token();
    var link = _link;
    if (link == null ||
        link.closed ||
        link.url != url ||
        link.token != secret) {
      // The old one keeps serving the streams it carries, and closes with
      // the last of them.
      link?.retire();
      link = _link = _Link(url, secret, _channelFactory, log);
    }
    link.users++;
    link.idle?.cancel();
    link.idle = null;
    return link;
  }

  void _release(_Link link) {
    if (link.users > 0) link.users--;
    if (link.users > 0 || link.closed) return;
    if (link.retired) {
      link.close();
      return;
    }
    link.idle?.cancel();
    link.idle = Timer(idleClose, () {
      if (link.users > 0) return;
      link.close();
      if (identical(_link, link)) _link = null;
    });
  }

  static String _socketUrl(String base) {
    final ws = base
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    return '$ws/api/websocket';
  }
}

/// One camera's signaling with Home Assistant, open for as long as its
/// stream plays.
class HaWebRtcSession {
  HaWebRtcSession._(this._onClose);

  final void Function() _onClose;
  bool _closed = false;
  bool _released = false;

  bool get isClosed => _closed;

  void _markClosed() => _closed = true;

  Future<void> close() async {
    _closed = true;
    if (_released) return;
    _released = true;
    _onClose();
  }
}

/// One signed in websocket and what waits on it.
class _Link {
  _Link(
    this.url,
    this.token,
    WebSocketChannel Function(Uri uri) connect,
    this._log,
  ) {
    try {
      final channel = _channel = connect(Uri.parse(url));
      // A failed connect also fails `ready`. The stream below reports it,
      // so the future must not surface it again as an uncaught error.
      unawaited(channel.ready.catchError((Object _) {}));
      channel.stream.listen(
        _onMessage,
        onError: (Object e) => _lost(e),
        onDone: () => _lost(StateError('signaling socket closed')),
        cancelOnError: true,
      );
      // A server that takes the connection and then says nothing must not
      // hold a camera's offer forever.
      _signIn = Timer(_signInTimeout, () {
        if (!_signedIn.isCompleted) {
          _lost(TimeoutException('no sign in from Home Assistant'));
        }
      });
    } catch (e) {
      _lost(e);
    }
  }

  static const _signInTimeout = Duration(seconds: 15);

  final String url;
  final String token;
  final Logger _log;

  WebSocketChannel? _channel;
  final _signedIn = Completer<void>();
  final _results = <int, Completer<Object?>>{};
  final _subscriptions =
      <
        int,
        ({
          void Function(Map<String, Object?> event) onEvent,
          void Function(Object error) onError,
          void Function() onClosed,
        })
      >{};
  int _nextId = 1;
  Timer? _signIn;

  /// How many cameras are asking or streaming through it.
  int users = 0;
  Timer? idle;
  bool closed = false;

  /// Replaced by a newer socket: it closes with its last stream.
  bool retired = false;

  void retire() {
    retired = true;
    if (users == 0) close();
  }

  /// Sends [body] once signed in and answers with its result.
  Future<Object?> command(Map<String, Object?> body) async {
    await _ready();
    final id = _nextId++;
    final result = _results[id] = Completer<Object?>();
    _send({'id': id, ...body});
    try {
      return await result.future;
    } finally {
      _results.remove(id);
    }
  }

  /// Sends [body] once signed in and passes each event it brings to
  /// [onEvent], until [unsubscribe]. Answers with its id. A refusal goes
  /// to [onError], and the socket going away to [onClosed].
  Future<int> subscribe(
    Map<String, Object?> body, {
    required void Function(Map<String, Object?> event) onEvent,
    required void Function(Object error) onError,
    required void Function() onClosed,
  }) async {
    await _ready();
    final id = _nextId++;
    _subscriptions[id] = (
      onEvent: onEvent,
      onError: onError,
      onClosed: onClosed,
    );
    _send({'id': id, ...body});
    return id;
  }

  /// Ends subscription [id], which also ends the camera's stream on Home
  /// Assistant's side.
  void unsubscribe(int id) {
    if (_subscriptions.remove(id) == null || closed) return;
    _send({'id': _nextId++, 'type': 'unsubscribe_events', 'subscription': id});
  }

  Future<void> _ready() {
    if (closed) return Future.error(StateError('signaling socket closed'));
    return _signedIn.future;
  }

  void _send(Map<String, Object?> message) {
    try {
      _channel?.sink.add(jsonEncode(message));
    } catch (e) {
      _lost(e);
    }
  }

  void _onMessage(Object? raw) {
    try {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      switch (msg['type']) {
        case 'auth_required':
          _send({'type': 'auth', 'access_token': token});
        case 'auth_ok':
          _signIn?.cancel();
          if (!_signedIn.isCompleted) _signedIn.complete();
        case 'auth_invalid':
          _lost(StateError('auth invalid'));
        case 'result':
          final id = msg['id'];
          final ok = msg['success'] == true;
          final result = _results[id];
          if (result != null && !result.isCompleted) {
            if (ok) {
              result.complete(msg['result']);
            } else {
              result.completeError(StateError('${msg['error']}'));
            }
          } else if (!ok) {
            _subscriptions[id]?.onError(StateError('${msg['error']}'));
          }
        case 'event':
          final event = msg['event'];
          if (event is Map) {
            _subscriptions[msg['id']]?.onEvent(event.cast<String, Object?>());
          }
      }
    } catch (e) {
      _log.warn('ha', 'camera signaling frame ignored: $e');
    }
  }

  /// The socket is gone: everything waiting on it hears so, once.
  void _lost(Object error) {
    if (closed) return;
    closed = true;
    idle?.cancel();
    _signIn?.cancel();
    if (!_signedIn.isCompleted) {
      // Nobody may be waiting yet, and that is not an error of its own.
      unawaited(_signedIn.future.then<void>((_) {}, onError: (Object _) {}));
      _signedIn.completeError(error);
    }
    for (final result in _results.values.toList()) {
      if (!result.isCompleted) result.completeError(error);
    }
    final subscriptions = _subscriptions.values.toList();
    _subscriptions.clear();
    for (final subscription in subscriptions) {
      subscription.onClosed();
    }
    unawaited(_channel?.sink.close().catchError((Object _) {}));
  }

  void close() => _lost(StateError('signaling socket closed'));
}
