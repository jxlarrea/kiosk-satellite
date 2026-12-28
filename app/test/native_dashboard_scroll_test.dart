import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/holder_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/scrolling_cards.dart';
import 'package:kiosk_satellite/ui/theme.dart';

import 'native_dashboard_alarm_card_test.dart' show FakeAlarmSocket;

// Cards that scroll inside a card with a height of its own (issue #2180).
List<Map<String, Object?>> _headings(int count, [String name = 'Row']) => [
  for (var i = 0; i < count; i++) {'type': 'heading', 'heading': '$name $i'},
];

Map<String, Object?> _holder(
  String type,
  List<Map<String, Object?>> cards, {
  Object? scroll = true,
  Object? rows = 4,
  Map<String, Object?>? more,
}) => {
  'type': type,
  'cards': cards,
  'scroll': ?scroll,
  'grid_options': {'columns': 12, 'rows': rows},
  ...?more,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only a card with a height of its own scrolls', () {
    bool scrolls(Map<String, Object?> c) =>
        DashboardCard.fromJson(c, 'c').scrolls;
    for (final type in [
      'vertical-stack',
      'horizontal-stack',
      'grid',
      'swipe',
      'tabs',
    ]) {
      expect(scrolls(_holder(type, _headings(9))), isTrue, reason: type);
      // Off unless it is turned on, so a card made before stays as it was.
      expect(scrolls(_holder(type, _headings(9), scroll: null)), isFalse);
      expect(scrolls(_holder(type, _headings(9), scroll: 'yes')), isFalse);
      expect(scrolls(_holder(type, _headings(9), rows: 'auto')), isFalse);
    }
    expect(scrolls(_holder('popup', _headings(9))), isFalse);
    expect(scrolls(_holder('tile', const [])), isFalse);
  });

  group('on screen', () {
    late Directory dir;
    late NativeDashboardManager manager;
    final m = DashboardMetrics.of(ScreenClass.regular);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('native-dashboards-scroll');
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
    });

    tearDown(() async {
      manager.dispose();
      await dir.delete(recursive: true);
    });

    // The cards in a view that scrolls too, as on a dashboard.
    Future<void> pump(
      WidgetTester tester,
      List<Map<String, Object?>> cards, {
      String skin = 'default',
      Brightness brightness = Brightness.light,
      double below = 2000,
    }) async {
      final list = [
        for (final (i, c) in cards.indexed) DashboardCard.fromJson(c, 'c$i'),
      ];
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
                  m,
                );
                final packed = packCards(list, 400, m);
                return SingleChildScrollView(
                  key: const PageStorageKey('view'),
                  child: SizedBox(
                    width: 400,
                    height: packed.height + below,
                    child: PageDotsHost(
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
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final inner = find.descendant(
      of: find.byType(ScrollingCards),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    ScrollPosition card(WidgetTester tester) =>
        tester.state<ScrollableState>(inner.first).position;
    ScrollPosition view(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    final shapes = <String, Map<String, Object?>>{
      'stack': _holder('vertical-stack', _headings(20)),
      'framed stack': _holder(
        'vertical-stack',
        _headings(20),
        more: {'frame': true},
      ),
      'grid': _holder('grid', _headings(40), more: {'columns': 2}),
      'side by side': _holder('horizontal-stack', [
        {
          'type': 'tile',
          'grid_options': {'rows': 9},
        },
        {
          'type': 'tile',
          'grid_options': {'rows': 9},
        },
      ]),
      'swipe': _holder('swipe', [
        {'type': 'vertical-stack', 'cards': _headings(20)},
        {'type': 'vertical-stack', 'cards': _headings(20, 'Other')},
      ]),
      'tabs': _holder('tabs', [
        {'type': 'vertical-stack', 'cards': _headings(20), 'tab_name': 'A'},
        {
          'type': 'vertical-stack',
          'cards': _headings(20, 'Other'),
          'tab_name': 'B',
        },
      ]),
    };

    for (final MapEntry(key: name, value: config) in shapes.entries) {
      testWidgets('$name: a drag scrolls the card and not the view', (
        tester,
      ) async {
        await pump(tester, [config]);
        final size = tester.getSize(find.byKey(const ValueKey('c0')));
        expect(size.height, m.rowHeight * 4 + m.cardGap * 3);
        expect(card(tester).maxScrollExtent, greaterThan(50));
        await tester.drag(inner.first, const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(card(tester).pixels, greaterThan(50));
        expect(view(tester).pixels, 0);
        // At its end the card keeps the drag.
        card(tester).jumpTo(card(tester).maxScrollExtent);
        await tester.pump();
        await tester.drag(inner.first, const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(view(tester).pixels, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name: without Scroll the drag is the view\'s', (
        tester,
      ) async {
        await pump(tester, [
          {...config}..remove('scroll'),
        ]);
        expect(find.byType(ScrollingCards), findsNothing);
        await tester.dragFrom(const Offset(200, 180), const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(view(tester).pixels, greaterThan(50));
      });
    }

    testWidgets('the last card comes into sight and can be used', (
      tester,
    ) async {
      await pump(tester, [shapes['stack']!]);
      expect(find.text('Row 19').hitTestable(), findsNothing);
      card(tester).jumpTo(card(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Row 19').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.text('Row 19')).bottom,
        lessThan(tester.getRect(find.byKey(const ValueKey('c0'))).bottom + 1),
      );
    });

    testWidgets('cards that fit leave the drag to the view', (tester) async {
      for (final type in ['vertical-stack', 'grid', 'swipe', 'tabs']) {
        await tester.pumpWidget(const SizedBox());
        await pump(tester, [_holder(type, _headings(2))]);
        expect(card(tester).maxScrollExtent, 0, reason: type);
        await tester.dragFrom(const Offset(200, 180), const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(view(tester).pixels, greaterThan(50), reason: type);
      }
    });

    testWidgets('it follows a card that measures itself once drawn', (
      tester,
    ) async {
      final text = List.filled(400, 'words').join(' ');
      for (final type in ['vertical-stack', 'swipe', 'tabs']) {
        await tester.pumpWidget(const SizedBox());
        final config = {'type': 'markdown', 'content': '$type $text'};
        await pump(tester, [
          _holder(type, [config]),
        ]);
        final tall = measuredCardHeights.of(
          DashboardCard.fromJson(config, 'x'),
          400,
        );
        expect(tall, isNotNull, reason: type);
        final at = card(tester);
        expect(
          at.maxScrollExtent + at.viewportDimension,
          moreOrLessEquals(tall!, epsilon: 1),
          reason: type,
        );
      }
    });

    testWidgets('the row of tabs stays and each tab scrolls on its own', (
      tester,
    ) async {
      await pump(tester, [shapes['tabs']!]);
      final bar = tester.getRect(find.text('B'));
      card(tester).jumpTo(200);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('B')), bar);
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('Other 0').hitTestable(), findsOneWidget);
      expect(card(tester).pixels, 0);
    });

    testWidgets('a page still turns, and one being read is not turned away', (
      tester,
    ) async {
      await pump(tester, [
        {...shapes['swipe']!, 'autoplay': 5},
      ]);
      await tester.pump(const Duration(seconds: 4));
      await tester.drag(inner.first, const Offset(0, -60));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Other 0').hitTestable(), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Other 0').hitTestable(), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Other 0').hitTestable(), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the view keeps its own place', (tester) async {
      await pump(tester, [shapes['stack']!]);
      card(tester).jumpTo(130);
      view(tester).jumpTo(40);
      await tester.pumpAndSettle();
      // Built anew, as after another view was on screen.
      final bucket = PageStorage.of(tester.element(inner.first));
      expect(bucket, isNotNull);
      expect(card(tester).pixels, 130);
      expect(view(tester).pixels, 40);
    });

    testWidgets('draws in every skin and both themes', (tester) async {
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(const SizedBox());
          await pump(
            tester,
            shapes.values.toList(),
            skin: skin,
            brightness: brightness,
          );
          await tester.drag(inner.first, const Offset(0, -90));
          await tester.pumpAndSettle();
          view(tester).jumpTo(300);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$skin $brightness');
        }
      }
    });

    testWidgets('what is around a card is every scroller it is in', (
      tester,
    ) async {
      await pump(tester, [shapes['stack']!]);
      final around = scrollersAround(tester.element(find.text('Row 0')));
      expect(around.map((s) => s.position), [card(tester), view(tester)]);
    });
  });
}
