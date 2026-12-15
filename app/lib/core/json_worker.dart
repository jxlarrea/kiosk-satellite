import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

/// Background JSON parser for large payloads such as Home Assistant entity
/// registries, state dumps and translation catalogs.
///
/// Small frames decode synchronously on the caller's isolate because crossing
/// an isolate boundary would cost more than parsing a few kilobytes. Large
/// frames share one warm background isolate and use one-shot reply ports so
/// no receive port or timer stays open on the main isolate while idle.
class JsonWorker {
  JsonWorker._();

  /// Payloads at or above this many code units decode on the worker isolate.
  static int offThreadFrom = 32 * 1024;

  static SendPort? _workerPort;
  static Future<SendPort>? _spawning;

  /// Parses [raw], staying synchronous below [offThreadFrom] and offloading
  /// larger strings to the shared worker isolate.
  static Future<Object?> decode(String raw, {int? threshold}) {
    final limit = threshold ?? offThreadFrom;
    if (raw.length < limit) {
      return Future<Object?>.sync(() => jsonDecode(raw));
    }
    return _decodeOnWorker(raw);
  }

  static Future<Object?> _decodeOnWorker(String raw) async {
    final port = _workerPort ?? await (_spawning ??= _spawn());
    final done = Completer<Object?>();
    final reply = RawReceivePort();
    reply.handler = (Object? response) {
      reply.close();
      if (response is (bool, Object?)) {
        final (ok, payload) = response;
        if (ok) {
          done.complete(payload);
        } else {
          done.completeError(FormatException('$payload'));
        }
      } else {
        done.completeError(const FormatException('Invalid JSON worker reply'));
      }
    };
    port.send((reply.sendPort, raw));
    return done.future;
  }

  static Future<SendPort> _spawn() async {
    final ready = Completer<SendPort>();
    final init = RawReceivePort();
    init.handler = (Object? message) {
      init.close();
      if (message is SendPort) {
        _workerPort = message;
        ready.complete(message);
      } else {
        ready.completeError(StateError('Failed to start JSON worker: $message'));
      }
    };
    try {
      await Isolate.spawn(
        _workerMain,
        init.sendPort,
        debugName: 'ks-json',
        errorsAreFatal: false,
      );
      return await ready.future;
    } catch (e) {
      init.close();
      rethrow;
    } finally {
      _spawning = null;
    }
  }

  static void _workerMain(SendPort initPort) {
    final inbox = ReceivePort();
    initPort.send(inbox.sendPort);
    inbox.listen((Object? message) {
      if (message is! (SendPort, String)) return;
      final (replyPort, raw) = message;
      try {
        replyPort.send((true, jsonDecode(raw)));
      } catch (e) {
        replyPort.send((false, '$e'));
      }
    });
  }
}
