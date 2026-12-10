import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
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
    // Down a side: a button's two rows, Navigation what is left.
    expect(dockCardLengths([button, nav], 600, 10, side: true, m: m), [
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
      (icon: 'mdi:home', name: 'Main', path: 'main', color: null),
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
      (icon: 'mdi:home', name: 'Main', path: 'main', color: '#ff0000'),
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
}
