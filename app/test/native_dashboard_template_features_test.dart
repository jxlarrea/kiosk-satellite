import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/template_expr.dart';
import 'package:kiosk_satellite/ui/native_dashboard/vector_view.dart';
import 'package:kiosk_satellite/ui/theme.dart';

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}

class _Names implements TemplateScope {
  const _Names(this.names);
  final Map<String, Object?> names;

  @override
  Object? name(String name) => names[name];

  @override
  Object? call(String fn, List<Object?> args) =>
      basicTemplateFunction(fn, args);
}

/// Plugin template helpers and multi-stop gradients (#2234).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('template-features-test-');
    final log = Logger();
    manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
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

  tearDown(() => dashboardPluginCards.replaceAll(const {}));

  Future<ByteData> rasterize(
    WidgetTester tester,
    GlobalKey key,
    Widget child,
  ) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(key: key, child: child),
        ),
      ),
    );
    await tester.pump();
    return (await tester.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!;
    }))!;
  }

  Color pixelAt(ByteData rgba, int width, int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(
      rgba.getUint8(i + 3),
      rgba.getUint8(i),
      rgba.getUint8(i + 1),
      rgba.getUint8(i + 2),
    );
  }

  testWidgets('vector gradients render 3+ colors evenly or with explicit stops', (
    tester,
  ) async {
    const w = 200, h = 40;
    final key = GlobalKey();

    // 3 colors without stops: evenly spread at 0.0, 0.5 and 1.0 without
    // failing dart:ui Gradient.linear validation.
    final even = await rasterize(
      tester,
      key,
      SizedBox(
        width: w.toDouble(),
        height: h.toDouble(),
        child: VectorView(
          block: {
            'type': 'vector',
            'view_box': [w, h],
            'ops': [
              {
                'type': 'rect',
                'x': 0,
                'y': 0,
                'w': w,
                'h': h,
                'fill': {
                  'gradient': {
                    'type': 'linear',
                    'x1': 0,
                    'y1': 0,
                    'x2': w,
                    'y2': 0,
                    'colors': ['#16a34a', '#f59e0b', '#ef4444'],
                  },
                },
              },
            ],
          },
          scope: const _Names({}),
          run: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final evenLeft = pixelAt(even, w, 2, 20);
    final evenMid = pixelAt(even, w, 100, 20);
    final evenRight = pixelAt(even, w, 197, 20);
    // Left is green-dominant, middle is amber (red+green > blue), right is red-dominant.
    expect((evenLeft.g * 255).round(), greaterThan((evenLeft.r * 255).round()));
    expect((evenMid.r * 255).round(), greaterThan(200));
    expect((evenMid.g * 255).round(), greaterThan(120));
    expect((evenMid.b * 255).round(), lessThan(40));
    expect((evenRight.r * 255).round(), greaterThan(200));
    expect((evenRight.g * 255).round(), lessThan(100));

    // 3 colors with stops [0.4, 0.7, 1]: x=60 (0.30) is still solid green,
    // while in the evenly spread gradient x=60 was already blending toward amber.
    final stopped = await rasterize(
      tester,
      key,
      SizedBox(
        width: w.toDouble(),
        height: h.toDouble(),
        child: VectorView(
          block: {
            'type': 'vector',
            'view_box': [w, h],
            'ops': [
              {
                'type': 'rect',
                'x': 0,
                'y': 0,
                'w': w,
                'h': h,
                'fill': {
                  'gradient': {
                    'type': 'linear',
                    'x1': 0,
                    'y1': 0,
                    'x2': w,
                    'y2': 0,
                    'colors': ['#16a34a', '#f59e0b', '#ef4444'],
                    'stops': [0.4, '=mid_stop', 1],
                  },
                },
              },
              {
                'type': 'circle',
                'cx': 20,
                'cy': 20,
                'r': 10,
                'fill': {
                  'gradient': {
                    'type': 'radial',
                    'cx': 20,
                    'cy': 20,
                    'r': 10,
                    'colors': ['#16a34a', '#f59e0b', '#ef4444', '#7f1d1d'],
                  },
                },
              },
            ],
          },
          scope: const _Names({'mid_stop': 0.7}),
          run: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final at30Even = pixelAt(even, w, 60, 20);
    final at30Stopped = pixelAt(stopped, w, 60, 20);
    expect(
      (at30Stopped.r * 255).round(),
      lessThan((at30Even.r * 255).round() - 60),
    );
    expect((at30Stopped.r * 255).round(), closeTo(0x16, 4));
    expect((at30Stopped.g * 255).round(), closeTo(0xa3, 4));
  });

  testWidgets(
    'template card supports sort, replace, minutes_since and multi-stop box gradients',
    (tester) async {
      final now = DateTime.now();
      double epochSeconds(Duration ago) =>
          now.subtract(ago).millisecondsSinceEpoch / 1000;
      manager.entities.applyCompressed({
        'a': {
          'sensor.kitchen_temp': {
            's': '23.4',
            'a': {'friendly_name': 'Kitchen'},
            'lc': epochSeconds(const Duration(minutes: 42, seconds: 15)),
          },
          'sensor.bedroom_temp': {
            's': '18.9',
            'a': {'friendly_name': 'Bedroom'},
            'lc': epochSeconds(const Duration(hours: 3, minutes: 10)),
          },
          'sensor.office_temp': {
            's': '20.5',
            'a': {'friendly_name': 'Office'},
            'lc': epochSeconds(const Duration(days: 2, hours: 1)),
          },
        },
      });

      const type = 'plugin:test-climate/mosaic';
      dashboardPluginCards.replaceAll({
        type: PluginCard(
          type: type,
          name: 'Climate Mosaic',
          settings: const [],
          template: {
            'type': 'column',
            'gap': 6,
            'children': [
              {
                'type': 'box',
                'height': 12,
                'radius': 6,
                'fill': {
                  'gradient': {
                    'type': 'linear',
                    'begin': 'left',
                    'end': 'right',
                    'colors': ['#16a34a', '#f59e0b', '#ef4444'],
                    'stops': [0.4, 0.7, 1],
                  },
                },
              },
              {
                'type': 'repeat',
                'direction': 'wrap',
                'gap': 8,
                'items': '=sort(config.rooms, r => state(r.sensor))',
                'as': 'room',
                'template': {
                  'type': 'text',
                  'text':
                      "=room.name + ' ' + replace(fixed(num(state(room.sensor)), 1), '.', ',') + ' (' + minutes_since(entity(room.sensor).last_changed) + 'm)'",
                },
              },
              {
                'type': 'text',
                'text':
                    "='h:' + hours_since(entity('sensor.bedroom_temp').last_changed) + ' d:' + days_since(entity('sensor.office_temp').last_changed)",
              },
            ],
          },
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 480,
                height: 220,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({
                    'type': type,
                    'rooms': [
                      {'name': 'Kitchen', 'sensor': 'sensor.kitchen_temp'},
                      {'name': 'Bedroom', 'sensor': 'sensor.bedroom_temp'},
                      {'name': 'Office', 'sensor': 'sensor.office_temp'},
                    ],
                  }, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'default'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Verify BoxDecoration received the 3-stop LinearGradient.
      final decorated = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.gradient is LinearGradient)
          .map((d) => d.gradient! as LinearGradient)
          .where((g) => g.colors.length == 3)
          .single;
      expect(decorated.stops, [0.4, 0.7, 1.0]);

      // Verify repeat order follows sorted temperatures (18.9 -> 20.5 -> 23.4)
      // with pt-PT comma decimals and minutes_since / hours_since / days_since.
      List<String> renderedLines() => [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.data != null) t.data!,
      ];
      final initialLines = renderedLines();
      expect(initialLines, hasLength(4));
      expect(initialLines[0], 'Bedroom 18,9 (190m)');
      expect(initialLines[1], startsWith('Office 20,5 ('));
      expect(initialLines[2], 'Kitchen 23,4 (42m)');
      expect(initialLines[3], 'h:3 d:2');

      // Updating an entity watched inside sort() re-sorts the card live.
      manager.entities.applyCompressed({
        'c': {
          'sensor.kitchen_temp': {
            '+': {
              's': '17.2',
              'lc': epochSeconds(const Duration(minutes: 1, seconds: 5)),
            },
          },
        },
      });
      await tester.pump();
      final updatedLines = renderedLines();
      expect(updatedLines[0], 'Kitchen 17,2 (1m)');
      expect(updatedLines[1], 'Bedroom 18,9 (190m)');
      expect(updatedLines[2], startsWith('Office 20,5 ('));
    },
  );

  group("a popup action's let (#2261)", () {
    final row = {
      'type': 'text',
      'text': "='Row ' + item.title",
      'tap': {
        'action': 'popup',
        'let': {
          'picked': '=item',
          'at': '=index',
          'heading': "=(at + 1) + '. ' + picked.title",
          'tint': "=alpha('#ff0000', .5)",
          'none': '=1 / 0',
          'mode': 'details',
        },
      },
    };
    final popup = {
      'type': 'column',
      'children': [
        {
          'type': 'text',
          'text':
              "=picked == null ? 'All of them' : heading + ': ' + picked.body",
        },
        {'type': 'text', 'text': "='mode ' + (mode ?? 'none')"},
        {
          'type': 'text',
          'text': "='now first: ' + data.items[0].title",
          'color': '=tint',
        },
      ],
    };

    Future<PluginCard> pumpCard(
      WidgetTester tester,
      Map<String, Object?> template, {
      List<Map<String, Object?>> items = const [],
    }) async {
      final card = PluginCard.fromManifest(
        'news',
        {
          'key': 'list',
          'name': 'News',
          'popup': {'template': 'cards/details.json'},
        },
        template,
        popupTemplate: popup,
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      pluginCardData.set('news', {'items': items});
      addTearDown(() {
        manager.closePopup();
        pluginCardData.set('news', const {});
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (c) => Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 400,
                      height: 200,
                      child: DashboardCardView(
                        card: DashboardCard.fromJson({
                          'type': card.type,
                        }, 'card'),
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(c),
                          DashboardMetrics.of(ScreenClass.regular),
                        ),
                      ),
                    ),
                  ),
                  NativePopupLayer(manager: manager),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return card;
    }

    const items = [
      {'title': 'Bins', 'body': 'Out tonight'},
      {'title': 'Pool', 'body': 'Closed'},
    ];

    testWidgets('gives the popup the row that was tapped', (tester) async {
      final card = await pumpCard(tester, {
        'type': 'column',
        'children': [
          {'type': 'repeat', 'items': '=data.items', 'template': row},
          {
            'type': 'text',
            'text': 'Plain',
            'tap': {'action': 'popup'},
          },
        ],
      }, items: items);

      await tester.tap(find.text('Row Pool'));
      await tester.pumpAndSettle();
      expect(find.text('2. Pool: Closed'), findsOneWidget);
      expect(find.text('mode details'), findsOneWidget);
      final tinted = tester.widget<Text>(find.text('now first: Bins'));
      expect(tinted.style!.color!.a, closeTo(.5, .01));

      // The list moves on: the popup keeps the row, and its live data
      // still follows the plugin.
      pluginCardData.set('news', {
        'items': [
          {'title': 'Post', 'body': 'Here'},
          ...items,
        ],
      });
      await tester.pumpAndSettle();
      expect(find.text('now first: Post'), findsOneWidget);
      expect(find.text('2. Pool: Closed'), findsOneWidget);
      manager.closePopup();
      await tester.pumpAndSettle();

      // Another row, then none: nothing stays from the time before.
      await tester.tap(find.text('Row Post'));
      await tester.pumpAndSettle();
      expect(find.text('1. Post: Here'), findsOneWidget);
      manager.closePopup();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plain'));
      await tester.pumpAndSettle();
      expect(find.text('All of them'), findsOneWidget);
      expect(find.text('mode none'), findsOneWidget);
      manager.closePopup();
      await tester.pumpAndSettle();
      expect(manager.openCardPopup({'type': card.type}), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('All of them'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('works from a hit in a drawing', (tester) async {
      await pumpCard(tester, {
        'type': 'vector',
        'width': 400,
        'height': 200,
        'view_box': [400, 200],
        'ops': [
          {
            'type': 'repeat',
            'items': '=data.items',
            'ops': [
              {
                'type': 'hit',
                'x': 0,
                'y': '=index * 100',
                'w': 400,
                'h': 100,
                'tap': row['tap'],
              },
            ],
          },
        ],
      }, items: items);
      await tester.tapAt(const Offset(200, 150));
      await tester.pumpAndSettle();
      expect(find.text('2. Pool: Closed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('let names values for a popup action alone', () {
    const scope = _Names({'item': 'x'});
    expect(
      resolveTemplateAction({
        'action': 'popup',
        'let': {
          'a': '=item',
          'b': "=a + '!'",
          'c': {
            'deep': ['=b', 1],
          },
        },
        'confirmation': {'text': "='Open ' + b"},
      }, scope),
      {
        'action': 'popup',
        'let': {
          'a': 'x',
          'b': 'x!',
          'c': {
            'deep': ['x!', 1],
          },
        },
        'confirmation': {'text': 'Open x!'},
      },
    );
    expect(
      resolveTemplateAction({
        'action': 'navigate',
        'navigation_path': '=a',
        'let': {'a': '=item'},
      }, scope),
      {
        'action': 'navigate',
        'navigation_path': null,
        'let': {'a': 'x'},
      },
    );
  });
}
