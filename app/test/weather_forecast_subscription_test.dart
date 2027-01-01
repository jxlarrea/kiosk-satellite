import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_manager.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Weather widget's high and low come from the daily forecast, asked
/// for over the entity subscription's own socket (issue #1262). Home
/// Assistant rejects an id lower than one it already saw, so the forecast
/// must not push the translation lookups or the pings below it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The state read before the socket opens is a real request: the test
  // binding answers 400 to every one otherwise.
  setUpAll(() => HttpOverrides.global = null);

  setUp(() {
    GlanceSubscription.heartbeat = const Duration(milliseconds: 50);
    GlanceSubscription.pongTimeout = const Duration(milliseconds: 200);
  });
  tearDown(() {
    GlanceSubscription.heartbeat = const Duration(seconds: 30);
    GlanceSubscription.pongTimeout = const Duration(seconds: 10);
  });

  test('delivers the daily forecast with ids that only go up', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final ids = <int>[];
    final rejected = <String>[];
    var pongs = 0;
    server.listen((request) async {
      // The entity's state is read first, for the forecasts it has.
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        expect(request.uri.path, '/api/states/weather.home');
        request.response.write(
          jsonEncode({
            'state': 'rainy',
            'attributes': {'supported_features': 3},
          }),
        );
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        final type = '${msg['type']}';
        if (type == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final id = msg['id'] as int;
        if (ids.isNotEmpty && id <= ids.last) rejected.add('$type $id');
        ids.add(id);
        Map<String, Object?> result(Object? value) => {
          'id': id,
          'type': 'result',
          'success': true,
          'result': value,
        };
        switch (type) {
          case 'subscribe_entities':
            socket.add(jsonEncode(result(null)));
            socket.add(
              jsonEncode({
                'id': id,
                'type': 'event',
                'event': {
                  'a': {
                    'weather.home': {
                      's': 'rainy',
                      'a': {'temperature': 28},
                    },
                  },
                },
              }),
            );
          case 'weather/subscribe_forecast':
            expect(msg['entity_id'], 'weather.home');
            expect(msg['forecast_type'], 'daily');
            socket.add(jsonEncode(result(null)));
            socket.add(
              jsonEncode({
                'id': id,
                'type': 'event',
                'event': {
                  'type': 'daily',
                  'forecast': [
                    {
                      'datetime': DateTime.now().toUtc().toIso8601String(),
                      'condition': 'pouring',
                      'temperature': 31.6,
                      'templow': 24.4,
                    },
                  ],
                },
              }),
            );
          case 'frontend/get_user_data':
            socket.add(jsonEncode(result({'value': 'fr'})));
          case 'frontend/get_translations':
            socket.add(jsonEncode(result({'resources': {}})));
          case 'ping':
            pongs++;
            socket.add(jsonEncode({'id': id, 'type': 'pong'}));
        }
      });
    });
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://127.0.0.1:${server.port}',
      'ks.ha.token': 'token',
    });
    final bus = EventBus();
    final log = Logger();
    final settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    final ha = HomeAssistantManager(bus, CommandRegistry(log), log, settings);

    final states = <String>[];
    final forecast = Completer<Object?>();
    final live = await ha.subscribeEntities(
      ['weather.home'],
      (id, state) => states.add('${state['state']}'),
      translationDomain: 'weather',
      onTranslations: (_) {},
      forecastEntity: 'weather.home',
      onForecast: forecast.complete,
    );
    addTearDown(() => live?.close());
    final daily = parseForecast(
      await forecast.future.timeout(const Duration(seconds: 2)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(states, ['rainy']);
    expect(daily.values.single.high, 31.6);
    expect(daily.values.single.low, 24.4);
    expect(rejected, isEmpty);
    expect(pongs, greaterThan(1));
    expect(live!.isClosed, false);
  });

  // The National Weather Service's entities have an hourly and a twice
  // daily forecast and no daily one, so Home Assistant refused the
  // subscription and the widgets drew no forecast (issue #1823).
  test('an entity with no daily forecast gives its twice daily one', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final ids = <int>[];
    final rejected = <String>[];
    final asked = <String>[];
    final today = DateTime.now();
    String at(int hour) => DateTime(
      today.year,
      today.month,
      today.day,
      hour,
    ).toUtc().toIso8601String();
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.write(
          jsonEncode({
            'state': 'sunny',
            'attributes': {'supported_features': 6},
          }),
        );
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        final type = '${msg['type']}';
        if (type == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final id = msg['id'] as int;
        if (ids.isNotEmpty && id <= ids.last) rejected.add('$type $id');
        ids.add(id);
        if (type == 'ping') {
          socket.add(jsonEncode({'id': id, 'type': 'pong'}));
          return;
        }
        if (type != 'weather/subscribe_forecast') {
          socket.add(
            jsonEncode({
              'id': id,
              'type': 'result',
              'success': true,
              'result': null,
            }),
          );
          return;
        }
        asked.add('${msg['forecast_type']}');
        // Home Assistant's answer to a type the entity lacks.
        if (msg['forecast_type'] != 'twice_daily') {
          socket.add(
            jsonEncode({
              'id': id,
              'type': 'result',
              'success': false,
              'error': {
                'code': 'forecast_not_supported',
                'message':
                    'The weather entity does not support forecast type: daily',
              },
            }),
          );
          return;
        }
        socket.add(
          jsonEncode({
            'id': id,
            'type': 'result',
            'success': true,
            'result': null,
          }),
        );
        socket.add(
          jsonEncode({
            'id': id,
            'type': 'event',
            'event': {
              'type': 'twice_daily',
              'forecast': [
                {
                  'datetime': at(6),
                  'is_daytime': true,
                  'condition': 'sunny',
                  'temperature': 52,
                },
                {
                  'datetime': at(18),
                  'is_daytime': false,
                  'condition': 'clear-night',
                  'temperature': 35,
                },
              ],
            },
          }),
        );
      });
    });
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://127.0.0.1:${server.port}',
      'ks.ha.token': 'token',
    });
    final bus = EventBus();
    final log = Logger();
    final settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    final ha = HomeAssistantManager(bus, CommandRegistry(log), log, settings);

    final forecast = Completer<Object?>();
    final live = await ha.subscribeEntities(
      ['weather.knyc'],
      (_, _) {},
      forecastEntity: 'weather.knyc',
      onForecast: forecast.complete,
    );
    addTearDown(() => live?.close());
    final daily = parseForecast(
      await forecast.future.timeout(const Duration(seconds: 2)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(asked, ['twice_daily']);
    final day = daily[DateTime(today.year, today.month, today.day)]!;
    expect(day.condition, 'sunny');
    expect(day.high, 52);
    expect(day.low, 35);
    expect(daily, hasLength(1));
    expect(rejected, isEmpty);
    expect(live!.isClosed, false);
  });

  // Home Assistant restarted: the weather entity has no state to read its
  // forecasts from and its subscription is refused, until it is loaded
  // (issue #2271).
  test('the forecast comes once the entity is loaded', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final asked = <String>[];
    var loaded = false;
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'auth_required'}));
      socket.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        final type = '${msg['type']}';
        if (type == 'auth') {
          socket.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        final id = msg['id'] as int;
        if (type == 'ping') {
          socket.add(jsonEncode({'id': id, 'type': 'pong'}));
          return;
        }
        final kind = msg['forecast_type'];
        if (kind != null) asked.add('$kind');
        final code = kind == null || (loaded && kind == 'twice_daily')
            ? null
            : loaded
            ? 'forecast_not_supported'
            : 'invalid_entity_id';
        socket.add(
          jsonEncode({
            'id': id,
            'type': 'result',
            'success': code == null,
            'result': null,
            if (code != null) 'error': {'code': code, 'message': code},
          }),
        );
        if (kind == null || code != null) {
          // Loaded right after the first refusal.
          if (kind != null) loaded = true;
          return;
        }
        final today = DateTime.now();
        socket.add(
          jsonEncode({
            'id': id,
            'type': 'event',
            'event': {
              'type': kind,
              'forecast': [
                {
                  'datetime': DateTime(
                    today.year,
                    today.month,
                    today.day,
                    6,
                  ).toUtc().toIso8601String(),
                  'is_daytime': true,
                  'condition': 'sunny',
                  'temperature': 52,
                },
              ],
            },
          }),
        );
      });
    });
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://127.0.0.1:${server.port}',
      'ks.ha.token': 'token',
    });
    final bus = EventBus();
    final log = Logger();
    final settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    final ha = HomeAssistantManager(bus, CommandRegistry(log), log, settings);

    final forecast = Completer<Object?>();
    final live = await ha.subscribeEntities(
      ['weather.late'],
      (_, _) {},
      forecastEntity: 'weather.late',
      onForecast: forecast.complete,
    );
    addTearDown(() => live?.close());
    final daily = parseForecast(
      await forecast.future.timeout(const Duration(seconds: 5)),
    );
    expect(asked, ['daily', 'daily', 'twice_daily']);
    expect(daily.values.single.high, 52);
    expect(live!.isClosed, false);
  });
}
