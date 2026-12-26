import 'package:flutter/foundation.dart';
// The library's own messages come in on the one event channel the plugin
// listens to. A second listener on that channel would take it over, and the
// plugin exports neither this class nor another way to them.
// ignore: implementation_imports
import 'package:flutter_webrtc/src/native/event_channel.dart';

import '../../core/logging.dart';

/// Brings the errors of the WebRTC library into the app log. They say why
/// the hardware decoder did not open or fell behind, which the name of the
/// decoder in use does not (issue #2158). The library does not say which
/// camera an error belongs to.
///
/// They are debug lines: the library also calls it an error when a decoder
/// is stopped as a view closes, or when the device has no echo canceller.
/// The warning is the camera's own line, which names both decoders.
///
/// The same message is logged once a minute and at most [perMinute]
/// messages are: some errors come with every frame, and the log keeps 500
/// lines.
class WebRtcErrorLog {
  WebRtcErrorLog(this.log, {this.perMinute = 20, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static WebRtcErrorLog? _shared;

  /// Listens for as long as the app runs, once however often it is called.
  static void listen(Logger log) {
    final shared = _shared;
    if (shared != null) {
      shared.log = log;
      return;
    }
    final errors = _shared = WebRtcErrorLog(log);
    FlutterWebRTCEventChannel.instance.handleEvents.stream.listen((event) {
      if (event['onLogData'] case {'data': final String message}) {
        errors.add(message);
      }
    });
  }

  Logger log;
  final int perMinute;
  final DateTime Function() _now;
  int _minute = -1;
  final _logged = <String>{};

  @visibleForTesting
  void add(String message) {
    // An exception comes as three messages: what failed, the exception and
    // its stack trace, which starts with the exception again.
    if (message.contains('\n\tat ')) return;
    final line = message.trim();
    if (line.isEmpty) return;
    final minute = _now().millisecondsSinceEpoch ~/ 60000;
    if (minute != _minute) {
      _minute = minute;
      _logged.clear();
    }
    if (_logged.length >= perMinute || !_logged.add(line)) return;
    log.debug('camera', 'WebRTC library: $line');
  }
}
