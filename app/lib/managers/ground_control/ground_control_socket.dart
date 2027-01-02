import 'dart:async';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A power loss can leave TCP open indefinitely. A missed pong closes
/// the stream so each client can handle the loss as it would a disconnect.
const groundControlPingInterval = Duration(seconds: 15);

Future<WebSocketChannel> openGroundControlSocket(
  Uri uri, {
  required Duration timeout,
}) async {
  final socket = IOWebSocketChannel.connect(
    uri,
    pingInterval: groundControlPingInterval,
    customClient: HttpClient(),
  );
  try {
    await socket.ready.timeout(timeout);
  } on TimeoutException {
    // A late upgrade would otherwise keep pinging after we gave up.
    unawaited(socket.sink.close());
    rethrow;
  }
  return socket;
}
