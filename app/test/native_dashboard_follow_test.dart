import 'dart:convert';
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
    // A file as a version that still had them wrote it.
    File(
      '${dir.path}/kiosk.dashboard.json',
    ).writeAsStringSync(jsonEncode(kioskDoc()));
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

  test('a save drops the retired per-kiosk values too', () async {
    // As a dashboard from an old file or backup comes in: no restart
    // between it and what is stored.
    final (manager, _, _) = await start();
    final saved = await manager.put(kioskDoc());
    expect(stored(), isNot(contains('kiosk_values')));
    expect(stored(), isNot(contains('per_kiosk')));
    expect(
      saved.views.first.sections.first.cards.single.entity,
      'light.office',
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

  /// A manager on its own socket, which has no Home Assistant to reach.
  Future<NativeDashboardManager> startOwnSocket({
    String language = 'en',
  }) async {
    final log = Logger();
    final manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => language,
      directory: () async => dir,
    );
    await manager.init();
    addTearDown(manager.dispose);
    return manager;
  }

  Future<void> written(String file) async {
    for (var i = 0; i < 100; i++) {
      if (File('${dir.path}/$file').existsSync()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('$file was not written');
  }

  test("Home Assistant's words and precisions are kept for the next "
      'start and the same ones change nothing', () async {
    final first = await startOwnSocket();
    expect(first.words.value, isEmpty);
    first.socket.onTranslations!({'component.light.state.on': 'On'});
    first.socket.onPrecisions!({'sensor.soil': 1});
    await written('ha_words.json');
    await pumpEventQueue();

    // The next start has them before Home Assistant answers.
    final next = await startOwnSocket();
    expect(next.words.value, {'component.light.state.on': 'On'});
    expect(next.precisions.value, {'sensor.soil': 1});
    var changes = 0;
    next.words.addListener(() => changes++);
    next.precisions.addListener(() => changes++);
    // Home Assistant answers with what was kept: no card draws again.
    next.socket.onTranslations!({'component.light.state.on': 'On'});
    next.socket.onPrecisions!({'sensor.soil': 1});
    expect(changes, 0);
    next.socket.onTranslations!({'component.light.state.on': 'Lit'});
    next.socket.onPrecisions!({'sensor.soil': 2});
    expect(changes, 2);
    expect(next.words.value, {'component.light.state.on': 'Lit'});

    // Words kept in another language are not shown in this one.
    final spanish = await startOwnSocket(language: 'es');
    expect(spanish.words.value, isEmpty);
    expect(spanish.precisions.value, isNotEmpty);
  });

  test('the state cache keeps only what a stored dashboard shows', () async {
    File('${dir.path}/state_cache.json').writeAsStringSync(
      jsonEncode({
        'light.office': {'s': 'off', 'a': <String, Object?>{}},
        // A card removed since and a template's last result.
        'light.gone': {'s': 'on', 'a': <String, Object?>{}},
        'template:abc': 'Hello',
      }),
    );
    final manager = await startOwnSocket();
    await manager.put(kioskDoc());
    expect(manager.open('kiosk'), isTrue);
    // Painted from the cache until Home Assistant confirms it.
    expect(manager.entities['light.office']?.state, 'off');
    manager.socket.onEntities({
      'a': {
        'light.office': {'s': 'on', 'a': <String, Object?>{}},
      },
    });
    await manager.saveStateCache();
    final file = File('${dir.path}/state_cache.json');
    final kept = jsonDecode(file.readAsStringSync()) as Map;
    expect(kept.keys, unorderedEquals(['light.office', 'template:abc']));
    expect((kept['light.office'] as Map)['s'], 'on');

    // The same states are not written again.
    file.deleteSync();
    await manager.saveStateCache();
    expect(file.existsSync(), isFalse);
    manager.socket.onEntities({
      'c': {
        'light.office': {
          '+': {'s': 'off'},
        },
      },
    });
    await manager.saveStateCache();
    expect(file.existsSync(), isTrue);
  });
}

/// A Home Assistant socket that never connects.
class _QuietSocket extends DashboardHaSocket {
  _QuietSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}
