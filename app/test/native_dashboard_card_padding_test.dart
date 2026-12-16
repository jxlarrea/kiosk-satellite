import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dial_cards.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// Every built-in card keeps the same room around what it shows, on its
/// four sides (issue #1972): the metrics' inset around a disc, a control
/// or a picture, and their pad around words and plain icons.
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

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-padding');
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
    manager.entities.applyCompressed({
      'a': {
        'light.desk': {
          's': 'on',
          'a': {
            'friendly_name': 'Desk lamp',
            'brightness': 150,
            'supported_color_modes': ['brightness'],
            'color_mode': 'brightness',
          },
        },
        'lock.door': {
          's': 'locked',
          'a': {'friendly_name': 'Door'},
        },
        'cover.blind': {
          's': 'open',
          'a': {'friendly_name': 'Blind', 'supported_features': 11},
        },
        'climate.room': {
          's': 'heat',
          'a': {
            'friendly_name': 'Room',
            'temperature': 21,
            'current_temperature': 20,
            'min_temp': 7,
            'max_temp': 35,
            'supported_features': 1,
          },
        },
        'sensor.temp': {
          's': '21.5',
          'a': {'friendly_name': 'Office', 'unit_of_measurement': '°C'},
        },
      },
    });
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  const classes = [ScreenClass.regular, ScreenClass.compact];

  /// Draws [config] alone, as tall as its content or its rows unless
  /// [height] is given, and returns its box.
  Future<Rect> pumpCard(
    WidgetTester tester,
    Map<String, Object?> config,
    DashboardMetrics m, {
    double width = 400,
    double? height,
  }) async {
    final card = DashboardCard.fromJson(config, 'card');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => Center(
            child: SizedBox(
              width: width,
              height:
                  height ??
                  (card.autoHeight
                      ? cardAutoHeight(card, width, m)
                      : card.grid.rows * m.rowHeight +
                            (card.grid.rows - 1) * m.gap),
              child: DashboardCardView(
                card: card,
                scope: CardScope(manager, DashboardTheme.of(context), m),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull, reason: '${config['type']}');
    return tester.getRect(find.byType(DashboardCardView));
  }

  Finder icon(String name) =>
      find.byWidgetPredicate((w) => w is MdiIcon && w.name == name);

  Matcher near(double v) => moreOrLessEquals(v, epsilon: .51);

  test('a disc one row tall is as far from the side as from the top', () {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      expect(m.inset, (m.rowHeight - m.disc) / 2, reason: '$c');
      expect(m.pad, greaterThan(m.inset), reason: '$c');
      // Text and icon scales leave both as they are.
      expect(m.withTextScale(1.5).pad, m.pad);
      expect(m.withIconScale(2).inset, m.inset);
      expect(m.withRadius(8).pad, m.pad);
      expect(m.editing.pad, m.pad);
    }
  });

  testWidgets("a tile's disc keeps the inset on every side", (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(
        tester,
        {'type': 'tile', 'entity': 'light.desk'},
        m,
        height: m.rowHeight,
      );
      final disc = tester.getRect(find.byType(CardDisc));
      expect(disc.left - card.left, near(m.inset), reason: '$c');
      expect(disc.top - card.top, near(m.inset), reason: '$c');
      expect(card.bottom - disc.bottom, near(m.inset), reason: '$c');
    }
  });

  testWidgets('a tile over its feature keeps the inset at the top, the sides '
      'and the bottom', (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(
        tester,
        {
          'type': 'tile',
          'entity': 'light.desk',
          'features': [
            {'type': 'light-brightness'},
          ],
        },
        m,
        height: 2 * m.rowHeight + m.gap,
      );
      final disc = tester.getRect(find.byType(CardDisc));
      expect(disc.left - card.left, near(m.inset), reason: '$c');
      expect(disc.top - card.top, near(m.inset), reason: '$c');
      final slider = tester.getRect(find.byType(FeatureSlider));
      expect(slider.left - card.left, near(m.inset), reason: '$c');
      expect(card.right - slider.right, near(m.inset), reason: '$c');
      expect(card.bottom - slider.bottom, near(m.inset), reason: '$c');
    }
  });

  testWidgets('a row of feature buttons starts and ends where a slider does', (
    tester,
  ) async {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final card = await pumpCard(
      tester,
      {
        'type': 'tile',
        'entity': 'lock.door',
        'features': [
          {'type': 'lock-commands'},
        ],
      },
      m,
      height: 2 * m.rowHeight + m.gap,
    );
    final buttons = find.byType(ModeButton);
    expect(buttons, findsNWidgets(2));
    final first = tester.getRect(buttons.first);
    final last = tester.getRect(buttons.last);
    expect(first.left - card.left, near(m.inset));
    expect(card.right - last.right, near(m.inset));
    expect(card.bottom - last.bottom, near(m.inset));
    expect(last.left - first.right, featureButtonGap);
  });

  testWidgets('a tile with no feature drawn keeps its disc in the middle', (
    tester,
  ) async {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final height = 2 * m.rowHeight + m.gap;
    final card = await pumpCard(
      tester,
      {'type': 'tile', 'entity': 'light.desk'},
      m,
      height: height,
    );
    final disc = tester.getRect(find.byType(CardDisc));
    expect(disc.center.dy, near(card.center.dy));
  });

  testWidgets('a cover card stands as a tile does, with its buttons the '
      'inset from the bottom', (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final plain = {'type': 'cover', 'entity': 'cover.blind'};
      expect(
        cardAutoHeight(DashboardCard.fromJson(plain, 'c'), 400, m),
        m.rowHeight,
        reason: '$c',
      );
      var card = await pumpCard(tester, plain, m);
      var disc = tester.getRect(find.byType(CardDisc));
      expect(disc.left - card.left, near(m.inset), reason: '$c');
      expect(disc.top - card.top, near(m.inset), reason: '$c');
      expect(card.bottom - disc.bottom, near(m.inset), reason: '$c');

      card = await pumpCard(tester, {
        ...plain,
        'show_buttons_control': true,
      }, m);
      disc = tester.getRect(find.byType(CardDisc));
      expect(disc.top - card.top, near(m.inset), reason: '$c');
      final stop = tester.getRect(
        find
            .ancestor(of: icon('mdi:stop'), matching: find.byType(Material))
            .first,
      );
      expect(card.bottom - stop.bottom, near(m.inset), reason: '$c');
      final open = tester.getRect(
        find
            .ancestor(
              of: find.byType(MdiIcon).at(1),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(open.left - card.left, near(m.inset), reason: '$c');
    }
  });

  testWidgets("a light card's slider and power button keep the inset", (
    tester,
  ) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(tester, {
        'type': 'light',
        'entity': 'light.desk',
      }, m);
      final power = tester.getRect(
        find
            .ancestor(of: icon('mdi:power'), matching: find.byType(Material))
            .first,
      );
      expect(power.top - card.top, near(m.inset), reason: '$c');
      expect(card.right - power.right, near(m.inset), reason: '$c');
      final slider = tester.getRect(
        find.byWidgetPredicate((w) => '${w.runtimeType}' == '_LightSlider'),
      );
      expect(slider.left - card.left, near(m.inset), reason: '$c');
      expect(card.right - slider.right, near(m.inset), reason: '$c');
      expect(card.bottom - slider.bottom, near(m.inset), reason: '$c');
      // Its plain icon stands where a card's words do.
      final lamp = tester.getRect(find.byType(MdiIcon).first);
      expect(lamp.left - card.left, near(m.pad), reason: '$c');
    }
  });

  testWidgets("a compact thermostat's disc keeps the inset", (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(
        tester,
        {'type': 'thermostat', 'entity': 'climate.room', 'layout': 'compact'},
        m,
        height: m.rowHeight,
      );
      final disc = tester.getRect(find.byType(CardDisc));
      expect(disc.left - card.left, near(m.inset), reason: '$c');
      expect(disc.top - card.top, near(m.inset), reason: '$c');
    }
  });

  testWidgets("an entities card's icon keeps the pad from the side and the "
      'top', (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(tester, {
        'type': 'entities',
        'entities': ['sensor.temp', 'lock.door'],
      }, m);
      final first = tester.getRect(find.byType(MdiIcon).first);
      expect(first.left - card.left, near(m.pad), reason: '$c');
      expect(first.top - card.top, near(m.pad), reason: '$c');
      final last = tester.getRect(find.byType(MdiIcon).last);
      expect(card.bottom - last.bottom, near(m.pad), reason: '$c');
      // The state at the other end keeps the same room.
      final state = tester.getRect(find.text('Locked'));
      expect(card.right - state.right, near(m.pad), reason: '$c');
    }
  });

  testWidgets('cards of words keep the pad from the side', (tester) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      for (final (config, text) in [
        (
          {'type': 'sensor', 'entity': 'sensor.temp', 'name': 'Reading'},
          'Reading',
        ),
        (
          {'type': 'statistic', 'entity': 'sensor.temp', 'name': 'Mean'},
          'Mean',
        ),
        ({'type': 'markdown', 'content': 'Words'}, 'Words'),
        ({'type': 'template', 'primary': 'Alone'}, 'Alone'),
        ({'type': 'clock', 'title': 'Clock', 'alignment': 'start'}, 'Clock'),
      ]) {
        final card = await pumpCard(
          tester,
          config,
          m,
          height: config['type'] == 'markdown' ? 120 : null,
        );
        final words = find.textContaining(text, findRichText: true);
        expect(words, findsWidgets, reason: '${config['type']} $c');
        expect(
          tester.getRect(words.first).left - card.left,
          near(m.pad),
          reason: '${config['type']} $c',
        );
      }
    }
  });

  testWidgets('a template card with an icon keeps the inset, as a tile', (
    tester,
  ) async {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final card = await pumpCard(
      tester,
      {'type': 'template', 'primary': 'Home', 'icon': 'mdi:home'},
      m,
      height: m.rowHeight,
    );
    final home = tester.getRect(
      find
          .ancestor(of: icon('mdi:home'), matching: find.byType(Container))
          .first,
    );
    expect(home.left - card.left, near(m.inset));
    expect(home.top - card.top, near(m.inset));
  });

  testWidgets("a mini graph's name and icon keep the pad from the corner", (
    tester,
  ) async {
    for (final c in classes) {
      final m = DashboardMetrics.of(c);
      final card = await pumpCard(tester, {
        'type': 'mini-graph',
        'entities': ['sensor.temp'],
        'name': 'Graph',
      }, m);
      final name = tester.getRect(find.text('Graph'));
      expect(name.left - card.left, near(m.pad), reason: '$c');
      final glyph = tester.getRect(find.byType(MdiIcon).first);
      expect(card.right - glyph.right, near(m.pad), reason: '$c');
      expect(glyph.top - card.top, near(m.pad), reason: '$c');
    }
  });

  testWidgets('a button beside its name keeps the pad from the side', (
    tester,
  ) async {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final card = await pumpCard(tester, {
      'type': 'button',
      'entity': 'light.desk',
      'layout': 'horizontal',
    }, m);
    expect(card.height, m.rowHeight);
    final glyph = tester.getRect(find.byType(MdiIcon));
    expect(glyph.left - card.left, near(m.pad));
    expect(glyph.center.dy, near(card.center.dy));
  });
}
