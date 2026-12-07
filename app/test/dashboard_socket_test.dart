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

  test('display precisions come on connect and again when the registry '
      'changes', () async {
    final channels = <_FakeChannel>[];
    final got = <Map<String, int>>[];
    final socket = DashboardHaSocket(
      baseUrl: () => 'http://ha.local:8123',
      token: () => 'secret',
      log: Logger(),
      onEntities: (_) {},
      onPrecisions: got.add,
      channelFactory: (_) {
        final c = _FakeChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(socket.dispose);
    socket.watch({'sensor.soil'});
    await Future<void>.delayed(Duration.zero);
    final ha = channels.single;
    ha.reply({'type': 'auth_required'});
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
    Map ask() => ha.sent.lastWhere(
      (m) => m['type'] == 'config/entity_registry/list_for_display',
    );
    final sub = ha.sent.singleWhere(
      (m) => m['event_type'] == 'entity_registry_updated',
    );
    void answer(Map asked, List rows) => ha.reply({
      'id': asked['id'],
      'type': 'result',
      'success': true,
      'result': {'entity_categories': {}, 'entities': rows},
    });
    answer(ask(), [
      {'ei': 'sensor.soil', 'dp': 1},
      {'ei': 'light.desk'},
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(got, [
      {'sensor.soil': 1},
    ]);

    // A change in the registry asks again, once for a run of changes.
    final before = ha.sent.length;
    for (var i = 0; i < 3; i++) {
      ha.reply({
        'id': sub['id'],
        'type': 'event',
        'event': {
          'event_type': 'entity_registry_updated',
          'data': {'action': 'update', 'entity_id': 'sensor.soil'},
        },
      });
    }
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    final asks = ha.sent
        .skip(before)
        .where((m) => m['type'] == 'config/entity_registry/list_for_display');
    expect(asks, hasLength(1));
    answer(asks.single, [
      {'ei': 'sensor.soil', 'dp': 2},
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(got.last, {'sensor.soil': 2});
  });

  test(
    'a large answer decoded off the UI thread keeps the frames in order',
    () async {
      final ha = _FakeChannel();
      final events = <Map>[];
      final socket = DashboardHaSocket(
        baseUrl: () => 'http://ha.local:8123',
        token: () => 't',
        log: Logger(),
        onEntities: events.add,
        channelFactory: (_) => ha,
      );
      final usual = DashboardHaSocket.offThreadFrom;
      addTearDown(() {
        DashboardHaSocket.offThreadFrom = usual;
        socket.dispose();
      });
      socket.watch({'light.desk'});
      ha.reply({'type': 'auth_required'});
      await Future<void>.delayed(Duration.zero);
      ha.reply({'type': 'auth_ok'});
      await Future<void>.delayed(Duration.zero);
      final sub = ha.sent.firstWhere((m) => m['type'] == 'subscribe_entities');

      // The states arrive as one large frame with a change right behind it.
      DashboardHaSocket.offThreadFrom = 200;
      ha.reply({
        'id': sub['id'],
        'type': 'event',
        'event': {
          'a': {
            'light.desk': {
              's': 'on',
              'a': {
                'friendly_name': 'Desk',
                'effect_list': List.filled(60, 'x'),
              },
            },
          },
        },
      });
      ha.reply({
        'id': sub['id'],
        'type': 'event',
        'event': {
          'c': {
            'light.desk': {
              '+': {'s': 'off'},
            },
          },
        },
      });
      for (var i = 0; i < 200 && events.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(events, hasLength(2));
      expect(events.first.keys, ['a']);
      expect(events.last.keys, ['c']);
    },
  );
}
