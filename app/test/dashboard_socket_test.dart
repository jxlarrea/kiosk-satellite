import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A Home Assistant end the test plays: what the socket sends lands in
/// [sent], and [reply] answers it.
class _FakeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final _in = StreamController<dynamic>();
  final _out = StreamController<dynamic>();
  final sent = <Map>[];

  _FakeChannel() {
    _out.stream.listen((m) => sent.add(jsonDecode('$m') as Map));
  }

  void reply(Map frame) => _in.add(jsonEncode(frame));

  @override
  Stream<dynamic> get stream => _in.stream;

  @override
  WebSocketSink get sink => _Sink(_out);

  @override
  Future<void> get ready => Future.value();

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

class _Sink implements WebSocketSink {
  _Sink(this._c);
  final StreamController<dynamic> _c;

  @override
  void add(dynamic data) => _c.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  Future<void> get done => Future.value();
}

void main() {
  test('a socket set up after it was wanted connects on reconnect', () async {
    var url = '';
    var token = '';
    final channels = <_FakeChannel>[];
    final socket = DashboardHaSocket(
      baseUrl: () => url,
      token: () => token,
      log: Logger(),
      onEntities: (_) {},
      channelFactory: (_) {
        final c = _FakeChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(socket.dispose);

    // Wanted before Home Assistant is set up: nothing to connect to.
    socket.watch({'light.desk'});
    await Future<void>.delayed(Duration.zero);
    expect(channels, isEmpty);

    // Set up now, as when the address and token are saved.
    url = 'http://ha.local:8123';
    token = 'secret';
    socket.reconnect();
    await Future<void>.delayed(Duration.zero);
    expect(channels, hasLength(1));
    final ha = channels.single;
    ha.reply({'type': 'auth_required'});
    await Future<void>.delayed(Duration.zero);
    expect(ha.sent.first, {'type': 'auth', 'access_token': 'secret'});
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
    expect(socket.connected.value, isTrue);
    expect(
      ha.sent
          .where((m) => m['type'] == 'subscribe_entities')
          .single['entity_ids'],
      ['light.desk'],
    );

    // A new token: the open connection goes and a new one authenticates
    // with it.
    token = 'other';
    socket.reconnect();
    await Future<void>.delayed(Duration.zero);
    expect(socket.connected.value, isFalse);
    expect(channels, hasLength(2));
    channels.last.reply({'type': 'auth_required'});
    await Future<void>.delayed(Duration.zero);
    expect(channels.last.sent.first['access_token'], 'other');
  });
}
