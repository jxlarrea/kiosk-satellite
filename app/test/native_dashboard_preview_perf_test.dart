import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/theme.dart';

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'home',
  'path': 'home',
  'title': 'Home',
  'views': [
    {
      'path': 'main',
      'title': 'Main',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Lights'},
            {'type': 'tile', 'entity': 'light.a', 'name': 'Lamp A'},
            {'type': 'tile', 'entity': 'light.b', 'name': 'Lamp B'},
            {'type': 'tile', 'entity': 'light.c', 'name': 'Lamp C'},
            {'type': 'button', 'entity': 'switch.fan', 'name': 'Fan'},
          ],
        },
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late EventBus bus;
  late NativeDashboardManager manager;
  late CommandRegistry commands;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-preview');
    final log = Logger();
    bus = EventBus();
    commands = CommandRegistry(log);
    manager = NativeDashboardManager(
      bus,
      commands,
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _FakeSocket(log),
    );
    await manager.init();
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> mountHost(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => manager.put(_doc()));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Stack(
          children: [
            DashboardPreviewHost(manager: manager, commands: commands),
          ],
        ),
      ),
    );
  }

  Future<Map<String, Object?>> runOk(
    WidgetTester tester,
    String name,
    Map<String, Object?> params,
  ) async {
    final r = (await tester.runAsync(
      () => commands.execute(name, {'id': 'home', ...params}),
    ))!;
    expect(r.ok, isTrue, reason: '${r.error}');
    return (r.data as Map).cast<String, Object?>();
  }

  testWidgets(
    'warm edits return an inline preview and rebuild only the changed card',
    (tester) async {
      await mountHost(tester);
      DashboardCardView.debugSubtreeBuilds = 0;

      // Warm up the preview session.
      final initial = await runOk(tester, 'dashboardPreview', {'ratio': 1});
      expect((initial['cards'] as List).length, 5);
      expect(DashboardCardView.debugSubtreeBuilds, 5);

      // Edit one card through dashboardEdit with inline preview requested.
      DashboardCardView.debugSubtreeBuilds = 0;
      final revs = <Map<String, Object?>>[];
      final sub = bus.on<RemoteStatusChanged>().listen((e) {
        if (e.topic == 'dashboards' && e.results != null) {
          revs.add(e.results!);
        }
      });
      addTearDown(sub.cancel);

      final edited = await runOk(tester, 'dashboardEdit', {
        'rev': initial['rev'],
        'op': 'card.set',
        'at': {'view': 0, 'section': 0, 'card': 1},
        'card': {'type': 'tile', 'entity': 'light.a', 'name': 'Desk Lamp'},
        'preview': {'ratio': 1},
      });
      final preview = (edited['preview'] as Map).cast<String, Object?>();
      expect(preview['rev'], edited['rev']);
      expect((preview['cards'] as List).length, 5);
      final timing = (preview['timing'] as Map).cast<String, Object?>();
      expect(timing['fresh'], isFalse);
      // Only the edited card rebuilt its subtree; the other four kept theirs.
      expect(DashboardCardView.debugSubtreeBuilds, 1);

      await tester.runAsync(pumpEventQueue);
      expect(revs, isNotEmpty);
      expect((revs.last['revs'] as Map)['home'], edited['rev']);

      // Change one setting through dashboardSetting with inline preview.
      DashboardCardView.debugSubtreeBuilds = 0;
      final setRes = await runOk(tester, 'dashboardSetting', {
        'rev': edited['rev'],
        'target': 'card',
        'at': {'view': 0, 'section': 0, 'card': 2},
        'row': 'name',
        'value': 'Floor Lamp',
        'preview': {'ratio': 1},
      });
      final setPreview = (setRes['preview'] as Map).cast<String, Object?>();
      expect(setPreview['rev'], setRes['rev']);
      expect(DashboardCardView.debugSubtreeBuilds, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'views that grow taller than the screen resize the preview surface cleanly',
    (tester) async {
      await mountHost(tester);
      final short = await runOk(tester, 'dashboardPreview', {
        'width': 800,
        'height': 260,
        'ratio': 1,
      });
      expect((short['height'] as num).toDouble(), greaterThanOrEqualTo(260));

      var rev = short['rev'];
      for (var i = 0; i < 6; i++) {
        final r = await runOk(tester, 'dashboardEdit', {
          'rev': rev,
          'op': 'card.add',
          'view': 0,
          'section': 0,
          'type': 'tile',
        });
        rev = r['rev'];
      }
      final tall = await runOk(tester, 'dashboardPreview', {
        'width': 800,
        'height': 260,
        'ratio': 1,
      });
      expect(
        (tall['height'] as num).toDouble(),
        greaterThan((short['height'] as num).toDouble()),
      );
      expect((tall['cards'] as List).length, 11);
      expect(tester.takeException(), isNull);
    },
  );
}
