import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/ui/build_failure.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The commands behind the remote admin's code editor, run as the remote
/// admin runs them: the code a part opens with, the check, and a save
/// that stores nothing the kiosk could not draw.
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
            {'type': 'tile', 'entity': 'light.a'},
          ],
        },
      ],
    },
    {'path': 'energy', 'title': 'Energy', 'sections': <Object?>[]},
  ],
};

const _tile = {
  'scope': 'card',
  'at': {'view': 0, 'section': 0, 'card': 1},
};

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  late CommandRegistry commands;

  // One manager and one registry for every test: the host registers its
  // commands once for the life of the app.
  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-code');
    final log = Logger();
    commands = CommandRegistry(log);
    manager = NativeDashboardManager(
      EventBus(),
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

  Future<void> host(WidgetTester tester) async {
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

  Future<CommandResult> run(
    WidgetTester tester,
    String name,
    Map<String, Object?> params,
  ) async => (await tester.runAsync(
    () => commands.execute(name, {'id': 'home', ...params}),
  ))!;

  Map<String, Object?> data(CommandResult r) {
    expect(r.ok, isTrue, reason: '${r.error}');
    return (r.data as Map).cast<String, Object?>();
  }

  Object? storedTile() =>
      ((((manager.dashboards.value['home']!.toJson()['views'] as List).first
                          as Map)['sections']
                      as List)
                  .first
              as Map)['cards']
          .last;

  testWidgets('a card opens as code and saves what is typed', (tester) async {
    await host(tester);
    final code = data(await run(tester, 'dashboardCode', _tile));
    expect(code['yaml'], 'type: tile\nentity: light.a\n');
    final rev = code['rev'];

    final checked = data(
      await run(tester, 'dashboardCodeCheck', {
        ..._tile,
        'yaml': 'type: tile\nentitiy: light.a\n',
      }),
    );
    expect((checked['errors'] as List).single, containsPair('line', 2));
    expect(storedTile(), {'type': 'tile', 'entity': 'light.a'});

    final saved = data(
      await run(tester, 'dashboardCodeSave', {
        ..._tile,
        'rev': rev,
        'yaml': 'entity: light.desk\ntype: tile\nname: Desk\n',
      }),
    );
    expect(saved['saved'], isTrue);
    expect(saved['rev'], isNot(rev));
    // The code reads back as it was stored.
    expect(saved['yaml'], 'entity: light.desk\ntype: tile\nname: Desk\n');
    expect(storedTile(), {
      'entity': 'light.desk',
      'type': 'tile',
      'name': 'Desk',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('code with an error is not saved', (tester) async {
    await host(tester);
    final rev = data(await run(tester, 'dashboardCode', _tile))['rev'];
    final refused = data(
      await run(tester, 'dashboardCodeSave', {
        ..._tile,
        'rev': rev,
        'yaml': 'type: tile\nentity: 5\n',
      }),
    );
    expect(refused['saved'], isFalse);
    expect(
      (refused['errors'] as List).single,
      containsPair('code', 'expectText'),
    );
    expect(storedTile(), {'type': 'tile', 'entity': 'light.a'});
  });

  testWidgets('code made on an older revision is refused', (tester) async {
    await host(tester);
    final r = await run(tester, 'dashboardCodeSave', {
      ..._tile,
      'rev': 'somethingelse',
      'yaml': 'type: tile\nentity: light.b\n',
    });
    expect(r.ok, isFalse);
    expect(r.error, startsWith('stale rev'));
    expect(storedTile(), {'type': 'tile', 'entity': 'light.a'});
  });

  testWidgets('a view and the dashboard save too', (tester) async {
    await host(tester);
    var rev = data(
      await run(tester, 'dashboardCode', {'scope': 'view', 'view': 1}),
    )['rev'];
    final view = data(
      await run(tester, 'dashboardCodeSave', {
        'scope': 'view',
        'view': 1,
        'rev': rev,
        'yaml':
            'path: power\ntitle: Power\nsections:\n'
            '  - cards:\n      - type: clock\n',
      }),
    );
    expect(view['saved'], isTrue);
    // The view's new path, for the editor to stay on it.
    expect(view['view'], 'power');
    rev = view['rev'];
    final code =
        data(await run(tester, 'dashboardCode', {'scope': 'dashboard'}))['yaml']
            as String;
    expect(code, startsWith('title: Home\nviews:\n'));
    final whole = data(
      await run(tester, 'dashboardCodeSave', {
        'scope': 'dashboard',
        'rev': rev,
        'yaml': code.replaceFirst('title: Home', 'title: House'),
      }),
    );
    expect(whole['saved'], isTrue);
    final stored = manager.dashboards.value['home']!;
    expect(stored.title, 'House');
    expect(stored.id, 'home');
    expect([for (final v in stored.views) v.path], ['main', 'power']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('code the kiosk cannot draw is not saved', (tester) async {
    // A plugin's card whose template cannot be built.
    final card = PluginCard(
      type: 'plugin:test/broken',
      name: 'Broken',
      template: const {'type': 'spacer', 'size': -5},
    );
    dashboardPluginCards.replaceAll({card.type: card});
    addTearDown(() => dashboardPluginCards.replaceAll(const {}));
    // As in the app, where a part that fails to build is told about.
    final builder = ErrorWidget.builder;
    ErrorWidget.builder = BuildFailure.builder;
    await host(tester);
    final rev = data(await run(tester, 'dashboardCode', _tile))['rev'];
    final refused = data(
      await run(tester, 'dashboardCodeSave', {
        ..._tile,
        'rev': rev,
        'yaml': 'type: plugin:test/broken\n',
      }),
    );
    // The build failed off screen, as it would have on screen.
    final thrown = tester.takeException();
    ErrorWidget.builder = builder;
    expect(thrown, isNotNull);
    expect(refused['saved'], isFalse);
    final error = (refused['errors'] as List).single as Map;
    expect(error['code'], 'drawFailedCard');
    expect((error['args'] as Map)['type'], 'plugin:test/broken');
    expect(storedTile(), {'type': 'tile', 'entity': 'light.a'});
    ErrorWidget.builder = builder;
  });

  testWidgets('a part that is not there', (tester) async {
    await host(tester);
    expect(
      (await run(tester, 'dashboardCode', {'scope': 'view', 'view': 7})).error,
      'no such part',
    );
    expect(
      (await run(tester, 'dashboardCodeCheck', {
        'scope': 'card',
        'at': {'view': 0, 'section': 0, 'card': 9},
        'yaml': 'type: tile\n',
      })).error,
      'no such part',
    );
    expect(
      (await commands.execute('dashboardCode', {'id': 'gone', ..._tile})).error,
      'no such dashboard',
    );
  });
}
