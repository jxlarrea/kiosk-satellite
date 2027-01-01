import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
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

  /// The server hangs up.
  void closeNow() => unawaited(_in.close());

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

  /// A socket on Home Assistant ends the test plays, one per connection.
  (DashboardHaSocket, List<_FakeChannel>) haSocket() {
    final channels = <_FakeChannel>[];
    final socket = DashboardHaSocket(
      baseUrl: () => 'http://ha.local:8123',
      token: () => 'secret',
      log: Logger(),
      onEntities: (_) {},
      channelFactory: (_) {
        final c = _FakeChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(socket.dispose);
    return (socket, channels);
  }

  /// Lets [ha] sign the socket in.
  Future<void> signIn(_FakeChannel ha) async {
    ha.reply({'type': 'auth_required'});
    await Future<void>.delayed(Duration.zero);
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
  }

  test('a dashboard with no entity keeps the connection open for its '
      'buttons, and lets it go when it closes', () async {
    final (socket, channels) = haSocket();
    socket.watch(const {}, keepOpen: true);
    await Future<void>.delayed(Duration.zero);
    expect(socket.running, isTrue);
    final ha = channels.single;
    await signIn(ha);
    expect(socket.connected.value, isTrue);
    // No entity to subscribe to: Home Assistant is not asked for every one.
    expect(ha.sent.where((m) => m['type'] == 'subscribe_entities'), isEmpty);

    // A button's call goes over it.
    final call = socket.callService(
      'script',
      'turn_on',
      target: {'entity_id': 'script.movie'},
    );
    await Future<void>.delayed(Duration.zero);
    final sent = ha.sent.last;
    expect(sent['type'], 'call_service');
    ha.reply({'id': sent['id'], 'type': 'result', 'success': true});
    expect(await call, isTrue);
    // A one-off ask such as reading templates leaves it open.
    socket.close();
    expect(socket.running, isTrue);

    // The dashboard closes: nothing wants it.
    socket.watch(const {});
    expect(socket.running, isFalse);
    expect(socket.connected.value, isFalse);
  });

  test('a call with the connection closed opens it, then lets it go', () async {
    final (socket, channels) = haSocket();
    final call = socket.callService(
      'light',
      'toggle',
      target: {'entity_id': 'light.desk'},
    );
    await Future<void>.delayed(Duration.zero);
    final ha = channels.single;
    await signIn(ha);
    await Future<void>.delayed(Duration.zero);
    final sent = ha.sent.last;
    expect(sent['type'], 'call_service');
    ha.reply({'id': sent['id'], 'type': 'result', 'success': true});
    expect(await call, isTrue);
    expect(socket.running, isFalse);
  });

  test('display precisions come for the sensors on screen, on connect, as '
      'views change and when their registry entry changes', () async {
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
    socket.watch({'sensor.soil', 'light.desk'});
    await Future<void>.delayed(Duration.zero);
    final ha = channels.single;
    ha.reply({'type': 'auth_required'});
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
    List<Map> asks() => [
      for (final m in ha.sent)
        if (m['type'] == 'config/entity_registry/get_entries') m,
    ];
    // Only the sensors on screen, never the whole registry.
    expect(
      ha.sent.where(
        (m) => m['type'] == 'config/entity_registry/list_for_display',
      ),
      isEmpty,
    );
    expect(asks().single['entity_ids'], ['sensor.soil']);
    final sub = ha.sent.singleWhere(
      (m) => m['event_type'] == 'entity_registry_updated',
    );
    void answer(Map asked, Map<String, Object?> entries) => ha.reply({
      'id': asked['id'],
      'type': 'result',
      'success': true,
      'result': entries,
    });
    answer(asks().single, {
      'sensor.soil': {
        'entity_id': 'sensor.soil',
        'options': {
          'sensor': {'suggested_display_precision': 2, 'display_precision': 1},
        },
      },
    });
    await Future<void>.delayed(Duration.zero);
    // The one a person set wins over the integration's suggestion.
    expect(got.last, {'sensor.soil': 1});

    // A view with another sensor asks about that one alone.
    socket.watch({'sensor.soil', 'sensor.power', 'light.desk'});
    await Future<void>.delayed(Duration.zero);
    expect(asks().last['entity_ids'], ['sensor.power']);
    answer(asks().last, {
      'sensor.power': {
        'options': {
          'sensor': {'suggested_display_precision': 0},
        },
      },
    });
    await Future<void>.delayed(Duration.zero);
    expect(got.last, {'sensor.soil': 1, 'sensor.power': 0});

    // A change in the registry asks again for that sensor, once for a run
    // of changes. Entities not on screen are left alone.
    final before = asks().length;
    for (final id in ['sensor.soil', 'sensor.soil', 'sensor.elsewhere']) {
      ha.reply({
        'id': sub['id'],
        'type': 'event',
        'event': {
          'event_type': 'entity_registry_updated',
          'data': {'action': 'update', 'entity_id': id},
        },
      });
    }
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(asks().length, before + 1);
    expect(asks().last['entity_ids'], ['sensor.soil']);
    // Its precision was cleared in Home Assistant.
    answer(asks().last, {
      'sensor.soil': {
        'options': {'sensor': <String, Object?>{}},
      },
    });
    await Future<void>.delayed(Duration.zero);
    expect(got.last, {'sensor.power': 0});
  });

  test("each entity on screen is asked for its own name, and a changed or "
      'cleared name is told once (#1875)', () async {
    final channels = <_FakeChannel>[];
    final got = <Map<String, String?>>[];
    final precisions = <Map<String, int>>[];
    final socket = DashboardHaSocket(
      baseUrl: () => 'http://ha.local:8123',
      token: () => 'secret',
      log: Logger(),
      onEntities: (_) {},
      onPrecisions: precisions.add,
      onNames: got.add,
      channelFactory: (_) {
        final c = _FakeChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(socket.dispose);
    socket.watch({'sensor.freezer_power', 'light.freezer', 'light.yaml'});
    await Future<void>.delayed(Duration.zero);
    final ha = channels.single;
    ha.reply({'type': 'auth_required'});
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
    List<Map> asks() => [
      for (final m in ha.sent)
        if (m['type'] == 'config/entity_registry/get_entries') m,
    ];
    void answer(Map asked, Map<String, Object?> entries) => ha.reply({
      'id': asked['id'],
      'type': 'result',
      'success': true,
      'result': entries,
    });
    // Every entity on screen in one ask, never the whole registry.
    expect(asks().single['entity_ids'], [
      'light.freezer',
      'light.yaml',
      'sensor.freezer_power',
    ]);
    expect(
      ha.sent.where(
        (m) =>
            m['type'] == 'config/entity_registry/list_for_display' ||
            m['type'] == 'config/device_registry/list',
      ),
      isEmpty,
    );
    answer(asks().single, {
      // The integration's name, with a precision in the same entry.
      'sensor.freezer_power': {
        'name': null,
        'original_name': 'Power',
        'options': {
          'sensor': {'suggested_display_precision': 1},
        },
      },
      // The device's main entity: no name of its own.
      'light.freezer': {'name': null, 'original_name': null},
      // Not in the registry.
      'light.yaml': null,
    });
    await Future<void>.delayed(Duration.zero);
    expect(got.single, {
      'sensor.freezer_power': 'Power',
      'light.freezer': null,
      'light.yaml': null,
    });
    expect(precisions.single, {'sensor.freezer_power': 1});

    // A person renames the sensor: asked again, and only it is told.
    final sub = ha.sent.singleWhere(
      (m) => m['event_type'] == 'entity_registry_updated',
    );
    void changed(String id) => ha.reply({
      'id': sub['id'],
      'type': 'event',
      'event': {
        'event_type': 'entity_registry_updated',
        'data': {'action': 'update', 'entity_id': id},
      },
    });
    changed('sensor.freezer_power');
    changed('light.freezer');
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(asks().last['entity_ids'], [
      'sensor.freezer_power',
      'light.freezer',
    ]);
    answer(asks().last, {
      'sensor.freezer_power': {
        'name': 'Freezer draw',
        'original_name': 'Power',
        'options': {
          'sensor': {'suggested_display_precision': 1},
        },
      },
      'light.freezer': {'name': null, 'original_name': null},
    });
    await Future<void>.delayed(Duration.zero);
    expect(got, hasLength(2));
    expect(got.last, {'sensor.freezer_power': 'Freezer draw'});
    // The precision did not change: not told again.
    expect(precisions, hasLength(1));

    // A name set to nothing in Home Assistant leaves the entity with its
    // device's name, as a null says.
    changed('sensor.freezer_power');
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    answer(asks().last, {
      'sensor.freezer_power': {'name': '', 'original_name': 'Power'},
    });
    await Future<void>.delayed(Duration.zero);
    expect(got.last, {'sensor.freezer_power': null});
  });

  test("an older Home Assistant's entity that carries its device's name "
      'has it taken off, with the device registry read once (#1875)', () async {
    final channels = <_FakeChannel>[];
    final got = <Map<String, String?>>[];
    final socket = DashboardHaSocket(
      baseUrl: () => 'http://ha.local:8123',
      token: () => 'secret',
      log: Logger(),
      onEntities: (_) {},
      onNames: got.add,
      channelFactory: (_) {
        final c = _FakeChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(socket.dispose);
    socket.watch({'sensor.kitchen_light_power'});
    await Future<void>.delayed(Duration.zero);
    final ha = channels.single;
    ha.reply({'type': 'auth_required'});
    ha.reply({'type': 'auth_ok'});
    await Future<void>.delayed(Duration.zero);
    List<Map> sent(String type) => [
      for (final m in ha.sent)
        if (m['type'] == type) m,
    ];
    void answer(Map asked, Object? result) => ha.reply({
      'id': asked['id'],
      'type': 'result',
      'success': true,
      'result': result,
    });
    // Before 2026.6 the registry says which kind the entity is and gives
    // its name with the device's in front.
    answer(sent('config/entity_registry/get_entries').single, {
      'sensor.kitchen_light_power': {
        'device_id': 'dev1',
        'has_entity_name': false,
        'name': null,
        'original_name': 'Kitchen Light power',
      },
    });
    await Future<void>.delayed(Duration.zero);
    // Only now is the device registry read, for the device's name.
    answer(sent('config/device_registry/list').single, [
      {'id': 'dev1', 'name': 'ZB-01', 'name_by_user': 'Kitchen Light'},
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(got.single, {'sensor.kitchen_light_power': 'Power'});

    // Another such entity on the same connection: not read again.
    socket.watch({'sensor.kitchen_light_power', 'sensor.kitchen_light_lqi'});
    await Future<void>.delayed(Duration.zero);
    answer(sent('config/entity_registry/get_entries').last, {
      'sensor.kitchen_light_lqi': {
        'device_id': 'dev1',
        'has_entity_name': false,
        'name': null,
        'original_name': 'Kitchen Light LQI',
      },
    });
    await Future<void>.delayed(Duration.zero);
    expect(sent('config/device_registry/list'), hasLength(1));
    expect(got.last, {'sensor.kitchen_light_lqi': 'LQI'});
  });

  test(
    'a connection that fails says why in the log, once per reason',
    () async {
      final log = Logger();
      final channels = <_FakeChannel>[];
      var refuse = true;
      final socket = DashboardHaSocket(
        baseUrl: () => 'http://ha.local:8123',
        token: () => 'secret',
        log: log,
        onEntities: (_) {},
        channelFactory: (_) {
          if (refuse) {
            throw const SocketException(
              'Connection refused (OS Error: Connection refused, errno = 111)',
            );
          }
          final c = _FakeChannel();
          channels.add(c);
          return c;
        },
      );
      addTearDown(socket.dispose);
      List<String> warnings() => [
        for (final e in log.recent)
          if (e.level == LogLevel.warn &&
              e.message.contains('could not connect'))
            e.message,
      ];
      socket.watch({'light.desk'});
      await Future<void>.delayed(Duration.zero);
      expect(socket.failure.value, contains('Connection refused'));
      expect(warnings().single, contains('ws://ha.local:8123/api/websocket'));
      // The same reason on the next try is not logged again.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(warnings(), hasLength(1));
      // A server that hangs up before signing in, as a proxy that passes no
      // WebSockets on, is another reason.
      refuse = false;
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      channels.last.closeNow();
      await Future<void>.delayed(Duration.zero);
      expect(socket.failure.value, 'closed before signing in');
      expect(warnings(), hasLength(2));
      // Once in, nothing is wrong any more.
      await Future<void>.delayed(const Duration(milliseconds: 4100));
      channels.last.reply({'type': 'auth_required'});
      channels.last.reply({'type': 'auth_ok'});
      await Future<void>.delayed(Duration.zero);
      expect(socket.connected.value, isTrue);
      expect(socket.failure.value, isNull);
    },
  );

  // A weather entity that is not loaded yet after Home Assistant restarted
  // (issue #2271).
  test('a subscription refused for now is asked for again', () {
    fakeAsync((async) {
      final channels = <_FakeChannel>[];
      final socket = DashboardHaSocket(
        baseUrl: () => 'http://ha.local:8123',
        token: () => 'secret',
        log: Logger(),
        onEntities: (_) {},
        channelFactory: (_) {
          final c = _FakeChannel();
          channels.add(c);
          return c;
        },
      );
      void signIn() {
        async.flushMicrotasks();
        channels.last.reply({'type': 'auth_required'});
        channels.last.reply({'type': 'auth_ok'});
        async.flushMicrotasks();
      }

      List<Map> asks() => [
        for (final m in channels.last.sent)
          if (m['type'] == 'weather/subscribe_forecast') m,
      ];
      void refuse() {
        channels.last.reply({
          'id': asks().last['id'],
          'type': 'result',
          'success': false,
          'error': {
            'code': 'invalid_entity_id',
            'message': 'Weather entity not found: weather.home',
          },
        });
        async.flushMicrotasks();
      }

      final codes = <String?>[];
      final events = <Map>[];
      late final int handle;
      handle = socket.subscribe(
        {'type': 'weather/subscribe_forecast', 'entity_id': 'weather.home'},
        events.add,
        onError: (error, [code]) {
          expect(error, 'Weather entity not found: weather.home');
          codes.add(code);
          socket.askAgain(handle);
        },
      );
      signIn();
      expect(asks(), hasLength(1));

      // Each wait is twice the one before, up to a minute.
      for (final (i, wait) in [2, 4, 8, 16, 32, 60, 60].indexed) {
        refuse();
        async.elapse(Duration(seconds: wait, milliseconds: -1));
        expect(asks(), hasLength(i + 1), reason: '$wait s');
        async.elapse(const Duration(milliseconds: 1));
        expect(asks(), hasLength(i + 2), reason: '$wait s');
      }
      expect(codes.toSet(), {'invalid_entity_id'});

      // A reconnect during a wait asks at once, only once, and the waits
      // start over.
      refuse();
      socket.reconnect();
      signIn();
      expect(channels, hasLength(2));
      expect(asks(), hasLength(1));
      async.elapse(const Duration(minutes: 2));
      expect(asks(), hasLength(1));
      refuse();
      async.elapse(const Duration(seconds: 2));
      expect(asks(), hasLength(2));

      // The entity is there: its events arrive and nothing more is asked.
      final id = asks().last['id'];
      channels.last.reply({'id': id, 'type': 'result', 'success': true});
      channels.last.reply({
        'id': id,
        'type': 'event',
        'event': {'type': 'daily', 'forecast': []},
      });
      async.elapse(const Duration(minutes: 2));
      expect(events, hasLength(1));
      expect(asks(), hasLength(2));

      // One let go during its wait is not asked for again.
      socket.askAgain(handle);
      socket.unsubscribe(handle);
      async.elapse(const Duration(minutes: 2));
      expect(asks(), hasLength(2));
      socket.dispose();
      async.flushMicrotasks();
    });
  });
}
