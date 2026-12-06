import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';

Map<String, Object?> kioskDoc() => {
  'schema': 1,
  'id': 'kiosk',
  'path': 'kiosk',
  'title': 'Kiosk',
  'views': [
    {
      'path': 'home',
      'title': 'Home',
      'sections': [
        {
          'cards': [
            {
              'type': 'tile',
              'entity': 'light.office',
              // What the retired "Each kiosk picks" left on a card.
              'per_kiosk': ['entity'],
              'kiosk_values': {
                'b0b0': {'entity': 'light.hall'},
              },
            },
          ],
        },
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-follow');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<(NativeDashboardManager, EventBus, CommandRegistry)> start() async {
    final log = Logger();
    final bus = EventBus();
    final commands = CommandRegistry(log);
    final manager = NativeDashboardManager(
      bus,
      commands,
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _QuietSocket(log),
    );
    await manager.init();
    return (manager, bus, commands);
  }

  String stored() => dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.dashboard.json'))
      .single
      .readAsStringSync();

  test('the retired per-kiosk values are dropped once, on load', () async {
    final (first, _, _) = await start();
    await first.put(kioskDoc());
    expect(stored(), contains('kiosk_values'));

    final (manager, _, _) = await start();
    expect(stored(), isNot(contains('kiosk_values')));
    expect(stored(), isNot(contains('per_kiosk')));
    final card = manager
        .dashboards
        .value['kiosk']!
        .views
        .first
        .sections
        .first
        .cards
        .single;
    expect(card.entity, 'light.office');
    expect(
      withoutRetiredFields(manager.dashboards.value['kiosk']!.toJson()),
      isNull,
    );
  });

  test(
    'a saved dashboard tells the remote editor, which asks its rev',
    () async {
      final (manager, bus, commands) = await start();
      final topics = <String>[];
      final sub = bus.on<RemoteStatusChanged>().listen(
        (e) => topics.add(e.topic),
      );
      addTearDown(sub.cancel);
      final saved = await manager.put(kioskDoc());
      await pumpEventQueue();
      expect(topics, contains('dashboards'));

      final r = await commands.execute('dashboardRev', {'id': 'kiosk'});
      expect(
        (r.data as Map)['rev'],
        NativeDashboardManager.dashboardRev(saved),
      );
      final gone = await commands.execute('dashboardRev', {'id': 'nothing'});
      expect((gone.data as Map)['rev'], isNull);
    },
  );
}

/// A Home Assistant socket that never connects.
class _QuietSocket extends DashboardHaSocket {
  _QuietSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids) {}
}
