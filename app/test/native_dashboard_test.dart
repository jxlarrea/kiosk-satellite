import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The office panel of the Echo Show 5, as a native dashboard.
Map<String, Object?> officeDoc() => {
  'schema': 1,
  'id': 'office',
  'path': 'office',
  'title': 'Office',
  'views': [
    {
      'path': 'main',
      'title': 'Office',
      'max_columns': 2,
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Lights'},
            {
              'type': 'button',
              'name': 'Bright',
              'icon': 'mdi:lightbulb-group',
              'tap_action': {
                'action': 'perform-action',
                'perform_action': 'script.scene_office_showcase',
              },
              'grid_options': {'columns': 4, 'rows': 2},
            },
            {
              'type': 'tile',
              'entity': 'light.office_cove_lights',
              'name': 'Cove',
              'features': [
                {'type': 'light-brightness'},
              ],
              'grid_options': {'columns': 12},
            },
          ],
        },
        {
          'cards': [
            {'type': 'heading', 'heading': 'Covers'},
            {
              'type': 'tile',
              'entity': 'cover.office_curtains',
              'name': 'Curtains',
              'features': [
                {'type': 'cover-open-close'},
              ],
              'grid_options': {'columns': 12},
            },
          ],
        },
      ],
    },
  ],
};

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];
  Set<String> watched = const {};

  @override
  void watch(Set<String> ids) => watched = ids;

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add('$domain.$service ${target?['entity_id'] ?? ''}'.trim());
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the model', () {
    test('reads a dashboard and the sizes Home Assistant gives each card', () {
      final d = NativeDashboard.fromJson(officeDoc());
      expect(d.path, 'office');
      final view = d.view(null);
      expect(view.maxColumns, 2);
      final cards = view.sections.first.cards;
      expect(cards[0].grid, (columns: 12, rows: 1));
      expect(cards[1].grid, (columns: 4, rows: 2));
      // A tile with one feature row is two rows high.
      expect(cards[2].grid, (columns: 12, rows: 2));
      expect(view.entityIds, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
    });

    test('refuses what it cannot draw', () {
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'schema': 99}),
        throwsFormatException,
      );
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'path': 'Not ok'}),
        throwsFormatException,
      );
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'views': []}),
        throwsFormatException,
      );
    });
  });

  group('the entity store', () {
    test('applies Home Assistant compressed state messages', () {
      final store = EntityStore();
      store.applyCompressed({
        'a': {
          'light.a': {
            's': 'on',
            'a': {'brightness': 128, 'friendly_name': 'A'},
            'lc': 1700000000.0,
          },
        },
      });
      expect(store['light.a']!.state, 'on');
      store.applyCompressed({
        'c': {
          'light.a': {
            '+': {
              's': 'off',
              'a': {'color_mode': 'brightness'},
            },
            '-': {
              'a': ['brightness'],
            },
          },
        },
      });
      final a = store['light.a']!;
      expect(a.state, 'off');
      expect(a.attributes.containsKey('brightness'), isFalse);
      expect(a.attributes['color_mode'], 'brightness');
      expect(a.friendlyName, 'A');
      store.applyCompressed({
        'r': ['light.a'],
      });
      expect(store['light.a'], isNull);
    });

    test('paints the cache only until Home Assistant confirms a state', () {
      final store = EntityStore()
        ..seed({
          'light.a': {'s': 'on', 'a': <String, Object?>{}},
        });
      expect(store['light.a']!.confirmed, isFalse);
      store.applyCompressed({
        'a': {
          'light.a': {'s': 'off', 'a': <String, Object?>{}},
        },
      });
      store.seed({
        'light.a': {'s': 'on', 'a': <String, Object?>{}},
      });
      expect(store['light.a']!.state, 'off');
      expect(store.snapshot(['light.a']).keys, ['light.a']);
    });
  });

  group('the layout', () {
    final view = NativeDashboard.fromJson(officeDoc()).view(null);

    test('fits two section columns on a tablet and one on a phone', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      expect(layoutView(view, 1280, m).columns, 2);
      expect(layoutView(view, 390, m).columns, 1);
    });

    test('places cards inside their section without overlap', () {
      final layout = layoutView(
        view,
        1280,
        DashboardMetrics.of(ScreenClass.regular),
      );
      final rects = layout.cards.map((p) => p.rect).toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(
            rects[i].overlaps(rects[j]),
            isFalse,
            reason: '$i and $j overlap',
          );
        }
      }
      // The heading row is shorter than a card row.
      expect(rects[0].height, 40);
      expect(rects[1].height, 56 * 2 + 8);
    });
  });

  test('stops drawing under a screensaver that covers it', () {
    expect(screensaverHidesDashboard(null), isFalse);
    expect(screensaverHidesDashboard('dim'), isFalse);
    expect(screensaverHidesDashboard('dashboard'), isFalse);
    for (final view in [
      'clock',
      'black',
      'blank',
      'media',
      'website',
      'weather_mood',
    ]) {
      expect(screensaverHidesDashboard(view), isTrue, reason: view);
    }
  });

  group('the screen', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('native-dashboards');
      final log = Logger();
      socket = _FakeSocket(log);
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket,
      );
      await manager.init();
      await manager.put(officeDoc());
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    testWidgets('draws the cards with their live states and runs taps', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      expect(manager.open('office'), isTrue);
      expect(socket.watched, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
      manager.entities.applyCompressed({
        'a': {
          'light.office_cove_lights': {
            's': 'on',
            'a': {'brightness': 204},
          },
          'cover.office_curtains': {'s': 'closed', 'a': <String, Object?>{}},
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            children: [
              NativeDashboardScreen(
                manager: manager,
                dashboard: manager.current.value!,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('Cove'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
      await tester.tap(find.text('Cove'));
      await tester.tap(find.text('Bright'));
      await tester.tap(find.bySemanticsLabel('Close').first);
      expect(socket.calls, [
        'homeassistant.toggle light.office_cove_lights',
        'script.scene_office_showcase',
        'cover.close_cover cover.office_curtains',
      ]);
      expect(tester.takeException(), isNull);
    });

    test('a ks://dashboard start URL makes it the start dashboard', () {
      manager.setHomeLink('ks://dashboard/office/main');
      expect(manager.home.value?.id, 'office');
      expect(manager.homeViewPath.value, 'main');
      expect(socket.watched, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
      manager.setHomeLink('ks://dashboard/missing');
      expect(manager.home.value, isNull);
      expect(manager.homeLinked, isTrue);
      manager.setHomeLink('https://ha.example/lovelace/0');
      expect(manager.homeLinked, isFalse);
      expect(socket.watched, isEmpty);
    });

    testWidgets('fits an Echo Show 5 and a phone', (tester) async {
      manager.open('office');
      for (final size in const [Size(787, 393), Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Stack(
              children: [
                NativeDashboardScreen(
                  manager: manager,
                  dashboard: manager.current.value!,
                  viewPath: manager.viewPath,
                  onClose: manager.close,
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size');
      }
      tester.view.reset();
    });
  });
}
