import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/holder_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_card.dart';
import 'package:kiosk_satellite/ui/theme.dart';

import 'native_dashboard_alarm_card_test.dart' show FakeAlarmSocket;

// The page dots of a Swipe card in the heading above it (issue #2110).
Map<String, Object?> _heading(String text, [Map<String, Object?>? more]) => {
  'type': 'heading',
  'heading': text,
  ...?more,
};

Map<String, Object?> _swipe({
  int pages = 2,
  Object? at = 'heading',
  Map<String, Object?>? more,
}) => {
  'type': 'swipe',
  'dots_position': ?at,
  'cards': [for (var i = 0; i < pages; i++) _heading('Page ${i + 1}')],
  ...?more,
};

List<DashboardCard> _cards(List<Map<String, Object?>> cards) => [
  for (final (i, c) in cards.indexed) DashboardCard.fromJson(c, 'c$i'),
];

const _off = [
  {'condition': 'state', 'entity': 'light.a', 'state': 'off'},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('which heading', () {
    // Each heading's Swipe card and whether each card has its dots in one.
    List<Object?> links(List<Map<String, Object?>> cards) => [
      for (final c in linkPageDots(_cards(cards)))
        c.type == 'heading' ? c.dotsOf?.id : c.dotsInHeading,
    ];

    test('the closest one before the card', () {
      expect(links([_heading('A'), _heading('B'), _swipe()]), [
        null,
        'c2',
        true,
      ]);
      // Another card between them does not matter.
      expect(
        links([
          _heading('A'),
          {'type': 'tile'},
          _swipe(),
        ]),
        ['c2', false, true],
      );
    });

    test('none before it: the dots stay under the cards', () {
      expect(links([_swipe(), _heading('A')]), [false, null]);
    });

    test('a heading takes the dots of the first card only', () {
      expect(links([_heading('A'), _swipe(), _swipe()]), ['c1', true, false]);
      expect(links([_heading('A'), _swipe(at: null), _swipe()]), [
        'c2',
        false,
        true,
      ]);
    });

    test('only for a card that asks and shows its dots', () {
      for (final swipe in [
        _swipe(at: null),
        _swipe(at: 'below'),
        _swipe(at: 7),
        _swipe(more: {'show_dots': false}),
      ]) {
        expect(links([_heading('A'), swipe]), [null, false]);
      }
    });

    test('the same cards give the same copies', () {
      final cards = _cards([_heading('A'), _swipe()]);
      final a = linkPageDots(cards), b = linkPageDots(cards);
      expect(identical(a[0], b[0]) && identical(a[1], b[1]), isTrue);
      expect(identical(a[0].config, cards[0].config), isTrue);
    });

    test('the editor knows whether there is one', () {
      final doc = <String, Object?>{
        'docks': [
          {
            'cards': [_heading('D'), _swipe()],
          },
        ],
        'views': [
          {
            'header': {
              'cards': [_heading('H'), _swipe(at: null)],
            },
            'sections': [
              {
                'cards': [
                  _swipe(),
                  _heading('A'),
                  _swipe(),
                  _swipe(),
                  {
                    'type': 'popup',
                    'cards': [_heading('P'), _swipe()],
                  },
                  {
                    'type': 'tabs',
                    'cards': [_heading('T'), _swipe()],
                  },
                ],
              },
            ],
          },
        ],
      };
      bool has(int section, int card, [List<int> path = const []]) =>
          swipeHasHeading(doc, (view: 0, section: section, card: card), path);
      expect(has(0, 0), isFalse);
      expect(has(0, 2), isTrue);
      expect(has(0, 3), isFalse);
      expect(has(0, 4, [1]), isTrue);
      expect(has(0, 5, [1]), isFalse);
      // Whatever it is set to now.
      expect(has(headerSection, 1), isTrue);
      expect(has(dockSection(0), 1), isFalse);
    });
  });

  test('the card is shorter by its row of dots', () {
    for (final screen in ScreenClass.values) {
      final m = DashboardMetrics.of(screen);
      ({double height, List<CardPlacement> cards}) lay(
        Map<String, Object?> swipe,
      ) => packCards(_cards([_heading('A'), swipe]), 400, m);
      final below = lay(_swipe(at: null)), above = lay(_swipe());
      expect(below.height - above.height, 18);
      // As tall as with the dots off.
      expect(above.height, lay(_swipe(more: {'show_dots': false})).height);
      expect(above.cards[1].rect.top, below.cards[1].rect.top);
      // The card of the document and the one drawn.
      expect(above.cards[1].card.dotsInHeading, isFalse);
      expect(above.cards[1].drawn.dotsInHeading, isTrue);
    }
    // With the heading hidden the dots are back under the cards.
    final m = DashboardMetrics.of(ScreenClass.regular);
    final alone = packCards(
      _cards([
        _heading('A', {'visibility': _off}),
        _swipe(),
      ]),
      400,
      m,
      shows: (v) => v == null,
    );
    expect(alone.cards.single.drawn.dotsInHeading, isFalse);
  });

  group('drawn', () {
    late Directory dir;
    late NativeDashboardManager manager;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('page-dots');
      final log = Logger();
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: FakeAlarmSocket(log),
      );
      await manager.init();
      manager.entities.applyCompressed({
        'a': {
          'light.a': {
            's': 'on',
            'a': {'friendly_name': 'A'},
          },
          'light.b': {
            's': 'off',
            'a': {'friendly_name': 'B'},
          },
        },
      });
    });

    tearDown(() async {
      manager.dispose();
      await dir.delete(recursive: true);
    });

    Future<void> pump(
      WidgetTester tester,
      List<Map<String, Object?>> cards, {
      String skin = 'default',
      Brightness brightness = Brightness.light,
      double width = 400,
    }) async {
      final list = _cards(cards);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final scope = CardScope(
                  manager,
                  DashboardTheme.of(context, id: skin),
                  DashboardMetrics.of(ScreenClass.regular),
                );
                final packed = packCards(list, width, scope.metrics);
                return PageDotsHost(
                  child: SizedBox(
                    width: width,
                    height: packed.height,
                    child: Stack(
                      children: [
                        for (final p in packed.cards)
                          Positioned.fromRect(
                            rect: p.rect,
                            child: DashboardCardView(
                              key: ValueKey(p.card.id),
                              card: p.drawn,
                              scope: scope,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder dots(String id) => find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.byType(AnimatedContainer),
    );
    // The place of the long dot, the page that shows.
    Future<int> longOne(WidgetTester tester, String id) async {
      await tester.pumpAndSettle();
      final wide = [for (final e in dots(id).evaluate()) e.size!.width > 10];
      expect(wide.where((w) => w).length, 1);
      return wide.indexOf(true);
    }

    testWidgets('a tap and a swipe keep the heading and the card together', (
      tester,
    ) async {
      for (final loop in [false, true]) {
        await tester.pumpWidget(const SizedBox());
        await pump(tester, [
          _heading('Hall'),
          _swipe(pages: 3, more: {'loop': loop}),
        ]);
        expect(dots('c0'), findsNWidgets(3));
        expect(dots('c1'), findsNothing);
        expect(await longOne(tester, 'c0'), 0);
        await tester.tap(dots('c0').at(1));
        expect(await longOne(tester, 'c0'), 1);
        expect(find.text('Page 2').hitTestable(), findsOneWidget);
        await tester.drag(find.byType(PageView), const Offset(-300, 0));
        expect(await longOne(tester, 'c0'), 2);
        expect(find.text('Page 3').hitTestable(), findsOneWidget);
        // Past the end: around with Loop pages, nowhere without.
        await tester.drag(find.byType(PageView), const Offset(-300, 0));
        expect(await longOne(tester, 'c0'), loop ? 0 : 2);
      }
    });

    testWidgets('dots under the cards still turn them', (tester) async {
      await pump(tester, [_heading('Hall'), _swipe(at: null)]);
      expect(dots('c0'), findsNothing);
      expect(dots('c1'), findsNWidgets(2));
      // In the middle of the card, as before.
      final row = tester
          .getRect(dots('c1').first)
          .expandToInclude(tester.getRect(dots('c1').last));
      expect(row.center.dx, 200);
      await tester.tap(dots('c1').at(1));
      expect(await longOne(tester, 'c1'), 1);
    });

    testWidgets('one page has no dots and more than 8 show a number', (
      tester,
    ) async {
      await pump(tester, [_heading('Hall'), _swipe(pages: 1)]);
      expect(dots('c0'), findsNothing);
      await pump(tester, [_heading('Hall'), _swipe(pages: 8)]);
      expect(dots('c0'), findsNWidgets(8));
      await pump(tester, [_heading('Hall'), _swipe(pages: 12)]);
      expect(dots('c0'), findsNothing);
      expect(find.text('1 / 12'), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 12'), findsOneWidget);
    });

    testWidgets('a page that hides takes its dot away', (tester) async {
      void lamp(String state) => manager.entities.applyCompressed({
        'c': {
          'light.a': {
            '+': {'s': state},
          },
        },
      });
      for (final at in ['heading', 'below']) {
        for (final loop in [false, true]) {
          lamp('on');
          await tester.pumpWidget(const SizedBox());
          await pump(tester, [
            _heading('Hall'),
            {
              'type': 'swipe',
              'dots_position': at,
              'loop': loop,
              'cards': [
                _heading('One'),
                _heading('Two'),
                _heading('Three', {
                  'visibility': [
                    {'condition': 'state', 'entity': 'light.a', 'state': 'on'},
                  ],
                }),
              ],
            },
          ]);
          final where = at == 'heading' ? 'c0' : 'c1';
          await tester.tap(dots(where).at(2));
          expect(await longOne(tester, where), 2);
          lamp('off');
          await tester.pumpAndSettle();
          expect(dots(where), findsNWidgets(2));
          final page = await longOne(tester, where);
          expect(
            find.text(['One', 'Two'][page]).hitTestable(),
            findsOneWidget,
            reason: '$at, loop $loop: the dot at $page is the page that shows',
          );
        }
      }
    });

    testWidgets('on a real dashboard and in its popup', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, Object?> swipe(String name) => {
        'type': 'swipe',
        'dots_position': 'heading',
        'cards': [_heading('$name 1'), _heading('$name 2')],
      };
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': 'dots',
          'path': 'dots',
          'title': 'Dots',
          'views': [
            {
              'path': 'home',
              'sections': [
                {
                  'cards': [
                    _heading('Hall'),
                    swipe('View'),
                    {
                      'type': 'popup',
                      'name': 'Lights',
                      'hash': 'lights',
                      'cards': [_heading('Stairs'), swipe('Sheet')],
                    },
                  ],
                },
              ],
            },
          ],
        }),
      );
      expect(manager.open('dots'), isTrue);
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
              NativePopupLayer(manager: manager),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The dots of the heading with this text, on its line.
      Future<void> turns(String heading, String name) async {
        final card = find.ancestor(
          of: find.text(heading),
          matching: find.byType(DashboardCardView),
        );
        final found = find.descendant(
          of: card.first,
          matching: find.byType(AnimatedContainer),
        );
        expect(found, findsNWidgets(2));
        expect(find.text('$name 1').hitTestable(), findsOneWidget);
        await tester.tap(found.at(1));
        await tester.pumpAndSettle();
        expect(find.text('$name 2').hitTestable(), findsOneWidget);
        expect(find.text('$name 1').hitTestable(), findsNothing);
      }

      await turns('Hall', 'View');
      expect(manager.openPopup('lights'), isTrue);
      await tester.pumpAndSettle();
      await turns('Stairs', 'Sheet');
      expect(tester.takeException(), isNull);
      manager.closePopup();
      await tester.pumpAndSettle();
      // The view under it keeps the page it was on.
      expect(find.text('View 2').hitTestable(), findsOneWidget);
      manager.close();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('fits on every skin in both themes, after the count', (
      tester,
    ) async {
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final b in Brightness.values) {
          for (final info in [null, 'count', 'entities']) {
            for (final align in [null, 'center', 'end']) {
              await pump(
                tester,
                [
                  _heading('Hallway, stairs and wardrobe on the ground floor', {
                    'info': ?info,
                    'alignment': ?align,
                    'entities': [
                      for (var i = 0; i < 9; i++) ...['light.a', 'light.b'],
                    ],
                  }),
                  _swipe(pages: 4),
                ],
                skin: skin,
                brightness: b,
                width: 300,
              );
              final reason = '$skin $b $info $align';
              expect(tester.takeException(), isNull, reason: reason);
              expect(dots('c0'), findsNWidgets(4), reason: reason);
              // The dots stay whole, 4 px from the heading's right edge.
              expect(
                tester.getRect(dots('c0').last).right,
                296,
                reason: reason,
              );
            }
          }
        }
      }
    });
  });

  test('the document keeps the setting', () {
    final d = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'x',
      'path': 'x',
      'views': [
        {
          'path': 'a',
          'sections': [
            {
              'cards': [_heading('A'), _swipe()],
            },
          ],
        },
      ],
    });
    expect(jsonEncode(d.toJson()), contains('"dots_position":"heading"'));
  });
}
