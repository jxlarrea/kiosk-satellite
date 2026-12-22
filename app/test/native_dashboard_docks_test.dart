import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/navigation_card.dart';

void main() {
  NativeDashboard dashboard(List<Map<String, Object?>> docks) =>
      NativeDashboard.fromJson({
        'schema': 1,
        'id': 'home',
        'path': 'home',
        'views': [
          {'path': 'main', 'title': 'Main', 'icon': 'mdi:home'},
          {
            'path': 'away',
            'title': 'Away',
            'visibility': [
              {
                'condition': 'kiosk_state',
                'state': ['alarm_ringing'],
              },
            ],
          },
        ],
        'docks': docks,
      });

  Map<String, Object?> dock(String edge, {num? size, int cards = 1}) => {
    'edge': edge,
    'size': ?size,
    'cards': [
      for (var i = 0; i < cards; i++) {'type': 'navigation'},
    ],
  };

  const tablet = Size(1280, 800);
  final m = DashboardMetrics.of(ScreenClass.regular);

  test('each dock takes its edge from the room the ones before it left', () {
    final d = dashboard([dock('left'), dock('top'), dock('left', size: 60)]);
    final l = layoutDocks(d.docks, tablet, ScreenClass.regular, m);
    expect(l.docks.map((p) => p.rect).toList(), [
      const Rect.fromLTWH(0, 0, 100, 800),
      const Rect.fromLTWH(100, 0, 1180, 80),
      const Rect.fromLTWH(100, 80, 60, 720),
    ]);
    expect(l.free, const Rect.fromLTRB(160, 80, 1280, 800));
  });

  test('docks take at most 40% and a phone moves side docks down', () {
    final d = dashboard([
      dock('left', size: 300),
      dock('right', size: 300),
      dock('bottom'),
    ]);
    final l = layoutDocks(d.docks, tablet, ScreenClass.regular, m);
    // The right dock would pass 40% of the width and folds into More,
    // at the end of the last dock.
    expect(l.docks.map((p) => p.index), [0, 2]);
    expect(l.folded, [1]);
    expect(l.docks.first.more, isNull);
    final more = l.docks.last.more!;
    expect(more.right, closeTo(1280 - dockPadding(m), .01));
    expect(l.docks.last.cards.single.rect.right, lessThan(more.left));
    final phone = layoutDocks(
      dashboard([dock('left')]).docks,
      const Size(390, 844),
      ScreenClass.phone,
      m,
    );
    expect(phone.docks.single.edge, 'bottom');
    expect(phone.free.bottom, 844 - 66);
  });

  test('a first dock past the cap shrinks to it', () {
    final l = layoutDocks(
      dashboard([dock('left', size: 700)]).docks,
      tablet,
      ScreenClass.regular,
      m,
    );
    expect(l.docks.single.rect.width, 512);
    expect(l.folded, isEmpty);
  });

  test('cards take their own length and Navigation the rest', () {
    DashboardCard card(Map<String, Object?> c) =>
        DashboardCard.fromJson(c, 'x');
    final button = card({'type': 'button'});
    final nav = card({'type': 'navigation'});
    final buttonTall = buttonHeight(button, m);
    // Down a side: a button's content height, Navigation what is left.
    expect(dockCardLengths([button, nav], 600, 10, side: true, m: m), [
      buttonTall,
      600 - 10 - buttonTall,
    ]);
    // Fixed rows still size a card that turned Fit to content off.
    final fixedButton = card({
      'type': 'button',
      'grid_options': {'columns': 3, 'rows': 2},
    });
    expect(dockCardLengths([fixedButton, nav], 600, 10, side: true, m: m), [
      2 * m.rowHeight + m.gap,
      600 - 10 - (2 * m.rowHeight + m.gap),
    ]);
    // Along a bar: a button's 3 of 12 columns.
    expect(dockCardLengths([button, nav], 1010, 10, side: false, m: m), [
      250,
      750,
    ]);
    // Too long together: all shrink by the same share.
    final big = card({
      'type': 'button',
      'grid_options': {'columns': 12, 'rows': 6},
    });
    final both = dockCardLengths([big, big], 400, 0, side: true, m: m);
    expect(both[0], closeTo(200, .01));
    expect(both[1], closeTo(200, .01));
  });

  test('cards share a dock and edit mode keeps room for its buttons', () {
    final d = dashboard([dock('bottom', cards: 2)]);
    final view = layoutDocks(d.docks, tablet, ScreenClass.regular, m);
    final cards = view.docks.single.cards;
    expect(cards.length, 2);
    // Two Navigation cards share the bar.
    expect(cards.first.rect.width, closeTo(cards.last.rect.width, .01));
    expect(cards.last.rect.right, closeTo(1280 - dockPadding(m), .01));
    final edit = layoutDocks(
      d.docks,
      tablet,
      ScreenClass.regular,
      m,
      endSlot: 88,
    );
    final end = edit.docks.single.end!;
    expect(end.width, 88);
    expect(edit.docks.single.cards.last.rect.right, lessThan(end.left));
  });

  test('cards that leave room stand where the dock aligns them', () {
    // A Navigation card half as wide as its bar.
    Map<String, Object?> bar(String edge, [String? alignment]) => {
      'edge': edge,
      'alignment': ?alignment,
      'cards': [
        {
          'type': 'navigation',
          'grid_options': {'columns': 6, 'rows': 2},
        },
      ],
    };
    Rect card(Map<String, Object?> dock, {double endSlot = 0}) => layoutDocks(
      dashboard([dock]).docks,
      tablet,
      ScreenClass.regular,
      m,
      endSlot: endSlot,
    ).docks.single.cards.single.rect;
    final p = dockPadding(m);
    // At the start unless it says otherwise, as before.
    final start = card(bar('bottom'));
    expect(start.left, p);
    expect(start.width, closeTo((1280 - 2 * p) / 2, .01));
    expect(card(bar('bottom', 'start')), start);
    expect(card(bar('bottom', 'nowhere')), start);
    // In the middle of the screen's edge, or against its end.
    final center = card(bar('bottom', 'center'));
    expect(center.center.dx, closeTo(640, .01));
    expect(center.size, start.size);
    expect(card(bar('bottom', 'end')).right, closeTo(1280 - p, .01));
    // Down a rail: its top, its middle or its bottom.
    expect(card(bar('left')).top, p);
    expect(card(bar('left', 'center')).center.dy, closeTo(400, .01));
    expect(card(bar('left', 'end')).bottom, closeTo(800 - p, .01));
    // In edit mode the cards stay clear of the dock's buttons.
    final edit = layoutDocks(
      dashboard([bar('bottom', 'end')]).docks,
      tablet,
      ScreenClass.regular,
      m,
      endSlot: 88,
    ).docks.single;
    expect(edit.cards.single.rect.right, closeTo(edit.end!.left - p, .01));
    expect(
      card(bar('bottom', 'center'), endSlot: 88).center.dx,
      closeTo(640, .01),
    );
    // A card that fills its dock has nowhere to go.
    final full = dashboard([
      {...dock('bottom'), 'alignment': 'center'},
    ]);
    expect(
      layoutDocks(
        full.docks,
        tablet,
        ScreenClass.regular,
        m,
      ).docks.single.cards.single.rect,
      layoutDocks(
        dashboard([dock('bottom')]).docks,
        tablet,
        ScreenClass.regular,
        m,
      ).docks.single.cards.single.rect,
    );
  });

  test('a dock its conditions hide is left out', () {
    final d = dashboard([
      {
        ...dock('left'),
        'visibility': [
          {
            'condition': 'kiosk_state',
            'state': ['timer_running'],
          },
        ],
      },
    ]);
    final l = layoutDocks(
      d.docks,
      tablet,
      ScreenClass.regular,
      m,
      shows: (v) => v == null,
    );
    expect(l.docks, isEmpty);
    expect(l.free, Offset.zero & tablet);
  });

  test('a Navigation card shows the views its conditions show', () {
    final d = dashboard([dock('left')]);
    final card = d.docks.single.cards.single;
    expect(navigationButtons(card, d, (v) => v == null), [
      (
        icon: 'mdi:home',
        name: 'Main',
        path: 'main',
        color: null,
        badge: const <String>[],
      ),
    ]);
    final own = DashboardCard.fromJson({
      'type': 'navigation',
      'buttons': [
        {
          'icon': 'mdi:calendar',
          'name': 'Calendar',
          'navigation_path': 'ks://calendar',
        },
      ],
    }, 'x');
    expect(navigationButtons(own, d, (_) => true).single.path, 'ks://calendar');
  });

  test('a flat dock fills its band with its cards', () {
    final d = dashboard([
      {...dock('bottom', cards: 2), 'style': 'flat'},
    ]);
    final l = layoutDocks(d.docks, tablet, ScreenClass.regular, m);
    final cards = l.docks.single.cards;
    expect(cards.first.rect, const Rect.fromLTWH(0, 720, 640, 80));
    expect(cards.last.rect, const Rect.fromLTWH(640, 720, 640, 80));
  });

  test('a dock reads its margins and the room between its cards', () {
    DashboardDock read(Map<String, Object?> more) =>
        DashboardDock.fromJson({...dock('left'), ...more}, 0);
    expect(read({}).margin('left'), isNull);
    expect(read({}).cardSpacing, isNull);
    final own = read({
      'margins': {'left': 4, 'top': 0, 'right': 20.5},
      'spacing': {'cards': 2},
    });
    expect(own.margin('left'), 4);
    expect(own.margin('top'), 0);
    expect(own.margin('right'), 20.5);
    expect(own.margin('bottom'), isNull);
    expect(own.cardSpacing, 2);
    // Held to 0 to 64, and nothing but a number is a room.
    expect(
      read({
        'margins': {'left': 900},
      }).margin('left'),
      64,
    );
    expect(
      read({
        'margins': {'left': -1},
      }).margin('left'),
      isNull,
    );
    expect(
      read({
        'margins': {'left': '4'},
      }).margin('left'),
      isNull,
    );
    expect(read({'margins': 4}).margin('left'), isNull);
    expect(
      read({
        'spacing': {'cards': 900},
      }).cardSpacing,
      64,
    );
    expect(
      read({
        'spacing': {'sections': 8},
      }).cardSpacing,
      isNull,
    );
  });

  test('a floating dock keeps its own margins and room between cards', () {
    DocksLayout laid(Map<String, Object?> more, {String edge = 'left'}) =>
        layoutDocks(
          dashboard([
            {...dock(edge, cards: 2), ...more},
          ]).docks,
          tablet,
          ScreenClass.regular,
          m,
        );
    double between(DockPlacement d) => d.vertical
        ? d.cards[1].rect.top - d.cards[0].rect.bottom
        : d.cards[1].rect.left - d.cards[0].rect.right;
    // The usual room: 12 from the screen's edges, 6 toward the view and
    // 12 between its cards.
    final usual = laid({}).docks.single;
    expect(usual.rect, const Rect.fromLTWH(0, 0, 100, 800));
    expect(usual.inner, const Rect.fromLTRB(12, 12, 94, 788));
    expect(
      [
        for (final s in ['top', 'left', 'bottom', 'right']) usual.margin(s),
      ],
      [12, 12, 12, 6],
    );
    expect(between(usual), closeTo(12, .01));
    expect(usual.cards.first.rect.topLeft, const Offset(12, 12));

    // Its own on three sides, the usual one on the fourth.
    final own = laid({
      'margins': {'left': 4, 'top': 0, 'right': 20},
      'spacing': {'cards': 2},
    }).docks.single;
    // The dock takes the room it took: the margins are inside it.
    expect(own.rect, usual.rect);
    expect(own.inner, const Rect.fromLTRB(4, 0, 80, 788));
    expect(between(own), closeTo(2, .01));
    expect(own.cards.first.rect.topLeft, const Offset(4, 0));
    expect(own.cards.first.rect.width, 76);
    expect(own.cards.last.rect.bottom, closeTo(788, .01));

    // No room at all: the cards fill the dock and touch.
    final none = laid({
      'margins': {'left': 0, 'top': 0, 'right': 0, 'bottom': 0},
      'spacing': {'cards': 0},
    }).docks.single;
    expect(none.inner, none.rect);
    expect(between(none), closeTo(0, .01));

    // A bar along the bottom the same way.
    final bar = laid({
      'margins': {'bottom': 0, 'left': 40},
      'spacing': {'cards': 30},
    }, edge: 'bottom').docks.single;
    expect(bar.rect, const Rect.fromLTWH(0, 720, 1280, 80));
    expect(bar.inner, const Rect.fromLTRB(40, 726, 1268, 800));
    expect(between(bar), closeTo(30, .01));

    // A flat dock's cards fill it whatever it says.
    final flat = laid({
      'style': 'flat',
      'margins': {'left': 20, 'top': 20},
      'spacing': {'cards': 20},
    }).docks.single;
    expect(flat.inner, flat.rect);
    expect(between(flat), 0);

    // Margins wider than the dock leave its cards a strip of it.
    final slim = laid({
      'size': 40,
      'margins': {'left': 30, 'right': 30},
    }).docks.single;
    expect(slim.rect.width, 40);
    expect(slim.inner.width, closeTo(16, .01));
    expect(slim.inner.left, closeTo(12, .01));
    // With More and in edit mode the cards and the buttons still fit.
    final editing = layoutDocks(
      dashboard([
        {
          ...dock('left', cards: 2),
          'spacing': {'cards': 0},
        },
      ]).docks,
      tablet,
      ScreenClass.regular,
      m,
      endSlot: 96,
    ).docks.single;
    expect(between(editing), closeTo(0, .01));
    expect(editing.cards.last.rect.bottom, lessThan(editing.end!.top));
  });

  test("a dock's settings start at the room it keeps where it stands", () {
    final d = dashboard([
      dock('left'),
      dock('top'),
      {
        ...dock('bottom'),
        'margins': {'bottom': 2},
        'spacing': {'cards': 4},
      },
      dock('right', size: 600),
    ]);
    List<double> rooms(int i) {
      final r = dockRooms(d.docks, i, tablet, ScreenClass.regular, m);
      return [
        for (final s in ['top', 'left', 'bottom', 'right']) r.margin(s),
        r.cardGap,
      ];
    }

    // Alone on its edge: half the room toward the view.
    expect(rooms(0), [12, 12, 12, 6, 12]);
    // Beside the left dock: half the room toward it too.
    expect(rooms(1), [12, 6, 6, 12, 12]);
    // Its own where it says, the usual room elsewhere.
    expect(rooms(2), [6, 6, 2, 12, 4]);
    // Folded into More: as if it stood alone on its edge.
    expect(rooms(3), [12, 6, 12, 12, 12]);
    final compact = DashboardMetrics.of(ScreenClass.compact);
    final small = dockRooms(
      d.docks,
      0,
      const Size(960, 480),
      ScreenClass.compact,
      compact,
    );
    expect((small.margin('left'), small.margin('right')), (9, 4.5));
    expect(small.cardGap, 9);
  });

  test('own buttons keep their colors and drop hidden views', () {
    final d = dashboard([dock('left')]);
    final card = DashboardCard.fromJson({
      'type': 'navigation',
      'buttons': [
        {
          'icon': 'mdi:home',
          'name': 'Main',
          'navigation_path': 'main',
          'icon_color': '#ff0000',
        },
        {'icon': 'mdi:run', 'name': 'Away', 'navigation_path': 'away'},
      ],
    }, 'x');
    expect(navigationButtons(card, d, (v) => v == null), [
      (
        icon: 'mdi:home',
        name: 'Main',
        path: 'main',
        color: '#ff0000',
        badge: const <String>[],
      ),
    ]);
  });

  test('the views kept built follow the device memory', () {
    const gib = 1024 * 1024 * 1024;
    // What Android reports for a 1, 2, 3, 4 and 8 GB device.
    expect(NativeDashboardManager.viewsToKeepFor(.9 * gib), 3);
    expect(NativeDashboardManager.viewsToKeepFor(1.8 * gib), 4);
    expect(NativeDashboardManager.viewsToKeepFor(2.8 * gib), 6);
    expect(NativeDashboardManager.viewsToKeepFor(3.7 * gib), 8);
    expect(NativeDashboardManager.viewsToKeepFor(7.6 * gib), 8);
    expect(NativeDashboardManager.viewsToKeepFor(null), 2);
  });

  test('Navigation and vertical Tile fit their content in a side dock '
      '(#2033)', () {
    final d = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'home',
      'path': 'home',
      'views': [
        {'path': 'home', 'title': 'Home', 'icon': 'mdi:home'},
        {'path': 'boiler', 'title': 'Caldaia', 'icon': 'mdi:water-boiler'},
      ],
      'docks': [
        {
          'edge': 'left',
          'alignment': 'center',
          'spacing': {'cards': 9},
          'cards': [
            {
              'type': 'navigation',
              'icon_size': 26,
              'grid_options': {'columns': 12},
            },
            {
              'type': 'tile',
              'entity': 'input_boolean.non_disturbare',
              'name': 'DND',
              'icon': 'mdi:minus-circle',
              'vertical': true,
              'hide_state': true,
              'grid_options': {'columns': 12},
            },
          ],
        },
      ],
    });
    for (final (size, screen) in [
      (tablet, ScreenClass.regular),
      (const Size(960, 480), ScreenClass.compact),
    ]) {
      final metrics = DashboardMetrics.of(screen);
      final laid = layoutDocks(
        d.docks,
        size,
        screen,
        metrics,
        dashboard: d,
      ).docks.single;
      final navRect = laid.cards[0].rect;
      final tileRect = laid.cards[1].rect;
      // Navigation fits two buttons: taller than 2 rows, shorter than 3.
      expect(
        navRect.height,
        greaterThan(2 * metrics.rowHeight + metrics.gap),
        reason: '$screen',
      );
      expect(
        navRect.height,
        lessThan(3 * metrics.rowHeight + 2 * metrics.gap),
        reason: '$screen',
      );
      // Vertical Tile fits icon and label: taller than 1 row, shorter than 2.
      expect(
        tileRect.height,
        greaterThan(metrics.rowHeight),
        reason: '$screen',
      );
      expect(
        tileRect.height,
        lessThan(2 * metrics.rowHeight + metrics.gap),
        reason: '$screen',
      );
      // Centered together in the dock.
      final middle = (navRect.top + tileRect.bottom) / 2;
      expect(middle, closeTo(size.height / 2, 1), reason: '$screen');
    }
  });
}
