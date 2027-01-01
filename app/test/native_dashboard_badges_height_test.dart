import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/extra_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';

import 'native_dashboard_alarm_card_test.dart' show FakeAlarmSocket;

/// A Badges card sized to its content is as tall as the lines its badges
/// take once drawn, not as the lines badges of the usual width would
/// (issue #2273).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  final m = DashboardMetrics.of(ScreenClass.regular);

  void states(Map<String, String> values) => manager.entities.applyCompressed({
    'a': {
      for (final MapEntry(:key, :value) in values.entries)
        key: {
          's': value,
          'a': {'friendly_name': key.split('.').last},
        },
    },
  });

  setUp(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-badges');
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
    states({for (var i = 0; i < 12; i++) 'sensor.b$i': '${10 + i}'});
  });

  tearDown(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  // Eight short badges: 90 or so wide each, where the guess takes 170.
  Map<String, Object?> badges([Map<String, Object?> more = const {}]) => {
    'type': 'badges',
    'entities': [for (var i = 0; i < 8; i++) 'sensor.b$i'],
    ...more,
  };

  /// A dashboard with [header] over a section of [cards] as the kiosk
  /// shows it, on a screen [width] wide.
  Future<void> pump(
    WidgetTester tester, {
    List<Map<String, Object?>> header = const [],
    List<Map<String, Object?>> cards = const [
      {'type': 'heading', 'heading': 'Below'},
    ],
    double width = 1280,
    String skin = 'default',
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dashboard = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'b',
      'path': 'b',
      'title': 'B',
      'skin': skin,
      'views': [
        {
          'path': 'home',
          'max_columns': 1,
          if (header.isNotEmpty) 'header': {'cards': header},
          'sections': [
            {'cards': cards},
          ],
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: NativeDashboardScreen(
          key: ValueKey('$skin $brightness $width'),
          manager: manager,
          dashboard: dashboard,
          viewPath: ValueNotifier('home'),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  final card = find.byType(BadgesCard);
  Rect wrap(WidgetTester tester) =>
      tester.getRect(find.descendant(of: card, matching: find.byType(Wrap)));
  double tall(int lines) => lines * badgeHeight(m) + (lines - 1) * 8 + 4;

  /// The card is as tall as its badges take, with the room it keeps above
  /// and below them.
  void expectFits(WidgetTester tester, int lines, {String? reason}) {
    expect(tester.getSize(card).height, tall(lines), reason: reason);
    expect(wrap(tester).height, tall(lines) - 4, reason: reason);
  }

  testWidgets('badges that fit on one line take the room of one', (
    tester,
  ) async {
    final config = badges();
    expect(
      badgesHeight(DashboardCard.fromJson(config, 'c'), 1250, m),
      tall(2),
      reason: 'the guess takes two lines',
    );
    await pump(tester, header: [config]);
    expectFits(tester, 1);
    // Badges that need more lines still get them.
    await pump(
      tester,
      header: [
        badges({
          'entities': [for (var i = 0; i < 12; i++) 'sensor.b$i'],
        }),
      ],
      width: 800,
    );
    expectFits(tester, 2);
  });

  testWidgets('the card follows a state that needs another line', (
    tester,
  ) async {
    await pump(tester, header: [badges()]);
    expectFits(tester, 1);
    final below = tester.getTopLeft(find.text('Below')).dy;
    states({
      for (var i = 0; i < 8; i++) 'sensor.b$i': 'a much longer state $i',
    });
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expectFits(tester, 2);
    expect(tester.getTopLeft(find.text('Below')).dy, below + tall(2) - tall(1));
  });

  testWidgets('badges that are hidden have a height of their own', (
    tester,
  ) async {
    final config = badges({
      'entities': [
        for (var i = 0; i < 12; i++)
          {
            'entity': 'sensor.b$i',
            if (i > 3)
              'visibility': [
                {'condition': 'state', 'entity': 'sensor.b0', 'state': 'all'},
              ],
          },
      ],
    });
    await pump(tester, header: [config], width: 800);
    expectFits(tester, 1);
    // The editor's picture shows every badge, at the same width: what it
    // takes there leaves the card on screen as it is.
    final width = tester.getSize(card).width;
    final parsed = DashboardCard.fromJson(config, 'c');
    measuredCardHeights.report(parsed, width, tall(2));
    await tester.pump();
    await tester.pump();
    expectFits(tester, 1);
    expect(cardAutoHeight(parsed, width, m), tall(2));
    bool four(Object? v) => v == null;
    expect(cardAutoHeight(parsed, width, m, shows: four), tall(1));
    final stack = DashboardCard.fromJson({
      'type': 'vertical-stack',
      'cards': [config],
    }, 's');
    for (final type in ['vertical-stack', 'horizontal-stack', 'grid']) {
      final held = DashboardCard.fromJson({
        ...stack.config,
        'type': type,
        'columns': 1,
        'square': false,
      }, 's');
      expect(cardAutoHeight(held, width, m, shows: four), tall(1));
      expect(cardAutoHeight(held, width, m), tall(2));
    }
    states({'sensor.b0': 'all'});
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expectFits(tester, 2);
  });

  test('a stack in a stack takes no room for its hidden cards', () {
    DashboardCard nested(List<Map<String, Object?>> cards) =>
        DashboardCard.fromJson({
          'type': 'vertical-stack',
          'cards': [
            {'type': 'vertical-stack', 'cards': cards},
          ],
        }, 'n');
    const tile = {'type': 'tile', 'entity': 'sensor.b0'};
    final hidden = nested([
      tile,
      {
        ...tile,
        'visibility': [
          {'condition': 'state', 'entity': 'sensor.b0', 'state': 'all'},
        ],
      },
    ]);
    expect(
      cardAutoHeight(hidden, 400, m, shows: (v) => v == null),
      cardAutoHeight(nested([tile]), 400, m),
    );
    expect(
      cardAutoHeight(hidden, 400, m),
      cardAutoHeight(nested([tile, tile]), 400, m),
    );
  });

  testWidgets('a card with a height of its own keeps it', (tester) async {
    await pump(
      tester,
      header: [
        badges({
          'grid_options': {'rows': 3},
        }),
      ],
    );
    expect(tester.getSize(card).height, 3 * m.rowHeight + 2 * m.cardGap);
  });

  testWidgets('a card with no badges keeps its place', (tester) async {
    await pump(
      tester,
      header: [
        {'type': 'badges', 'entities': <Object?>[]},
      ],
    );
    expect(tester.getSize(card).height, tall(1));
  });

  testWidgets('badges with no background are as tall as a heading', (
    tester,
  ) async {
    await pump(
      tester,
      header: [
        badges({'show_background': false, 'show_name': true}),
      ],
    );
    expect(tester.getSize(card).height, m.headingHeight);
  });

  testWidgets('the cards under it in a stack close the gap, also beside a '
      'taller card', (tester) async {
    for (final rows in [1, 6]) {
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        width: 1400,
        cards: [
          {
            'type': 'vertical-stack',
            'grid_options': {'columns': 9},
            'cards': [
              // Settings of its own, so nothing measured it before.
              badges({'alignment': rows == 1 ? 'start' : 'end'}),
              {'type': 'heading', 'heading': 'Under'},
            ],
          },
          // With 6 it sets the height of their line, which then stays as it
          // is while the badges beside it take more or less.
          {
            'type': 'vertical-stack',
            'grid_options': {'columns': 3},
            'cards': [
              for (var i = 0; i < rows; i++)
                {'type': 'tile', 'entity': 'sensor.b0'},
            ],
          },
        ],
      );
      expectFits(tester, 1, reason: '$rows rows');
      final under = find.ancestor(
        of: find.text('Under'),
        matching: find.byType(DashboardCardView),
      );
      expect(
        tester.getTopLeft(under.first).dy - tester.getBottomLeft(card).dy,
        m.cardGap,
        reason: '$rows rows',
      );
      // Another line later on moves it down again.
      states({
        for (var i = 0; i < 8; i++) 'sensor.b$i': 'a much longer state $i',
      });
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
      expectFits(tester, 2, reason: '$rows rows, longer');
      expect(
        tester.getTopLeft(under.first).dy - tester.getBottomLeft(card).dy,
        m.cardGap,
        reason: '$rows rows, longer',
      );
      states({for (var i = 0; i < 8; i++) 'sensor.b$i': '2$i'});
    }
  });

  testWidgets('it fits in every skin and both themes', (tester) async {
    for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          header: [badges()],
          skin: skin,
          brightness: brightness,
        );
        expectFits(tester, 1, reason: '$skin $brightness');
        expect(tester.takeException(), isNull, reason: '$skin $brightness');
      }
    }
  });
}
