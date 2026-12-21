import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/compass/compass_stage.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _view(
  String path, {
  List<Object?>? visibility,
  int? ui,
  int lines = 0,
  List<Map<String, Object?>> cards = const [],
}) => {
  'path': path,
  'title': path.toUpperCase(),
  'visibility': ?visibility,
  'ui_scale': ?ui,
  'sections': [
    {
      'cards': [
        {'type': 'heading', 'heading': 'Heading $path'},
        ...cards,
        for (var i = 0; i < lines; i++)
          {'type': 'heading', 'heading': '$path line $i'},
      ],
    },
  ],
};

NativeDashboard _dashboard(String path, List<Map<String, Object?>> views) =>
    NativeDashboard.fromJson({
      'schema': 1,
      'id': path,
      'path': path,
      'title': path,
      'views': views,
    });

/// A view only another kiosk shows.
const _elsewhere = [
  {
    'condition': 'this_kiosk',
    'kiosks': ['other'],
  },
];

// Settings > Native Dashboards > User Interface > Dashboard carousel (issue
// #1911): a swipe slides a native dashboard to its next or previous view.
// The views themselves slide with the finger. In Compass a swipe past the
// first or the last view is Compass's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var stop = () {};
  const screen = Size(1200, 800);

  Future<(AppContainer, CompassController)> boot(
    WidgetTester tester, {
    String style = 'classic',
    String trigger = 'anywhere',
    bool carousel = true,
    bool vertical = false,
    Map<String, Object?>? layout,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': trigger,
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    final dashboards = c.nativeDashboards;
    dashboards.kioskId = 'here';
    dashboards.dashboards.value = {
      'nd': _dashboard('nd', [_view('a'), _view('b'), _view('c')]),
      'other': _dashboard('other', [_view('x'), _view('y')]),
      'loose': _dashboard('loose', [_view('p'), _view('q')]),
      'gated': _dashboard('gated', [
        _view('a'),
        _view('b', visibility: _elsewhere),
        _view('c'),
      ]),
      'tall': _dashboard('tall', [
        _view('top'),
        _view('long', lines: 40),
        _view('end'),
      ]),
      'scaled': _dashboard('scaled', [_view('plain'), _view('big', ui: 150)]),
      'cards': _dashboard('cards', [
        _view('first'),
        _view(
          'pages',
          cards: [
            {
              'type': 'swipe',
              'grid_options': {'columns': 12, 'rows': 2},
              'cards': [
                {'type': 'heading', 'heading': 'Page one'},
                {'type': 'heading', 'heading': 'Page two'},
              ],
            },
          ],
        ),
        _view(
          'tabs',
          cards: [
            {
              'type': 'tabs',
              'grid_options': {'columns': 12, 'rows': 3},
              'cards': [
                for (var i = 0; i < 30; i++)
                  {
                    'type': 'heading',
                    'heading': 'Tab body $i',
                    'tab_name': 'A long tab name $i',
                  },
              ],
            },
          ],
        ),
      ]),
    };
    // The app sets these two from the settings as it starts.
    dashboards.carousel.value = carousel;
    dashboards.carouselVertical.value = vertical;
    if (layout != null) {
      await c.settings.setFromJson(
        defs.navCompassLayout.key,
        jsonEncode(layout),
      );
    }
    final compass = CompassController(c)..start();
    var stopped = false;
    // A widget test ends with no timer left, so it stops Compass itself.
    stop = () {
      if (stopped) return;
      stopped = true;
      compass.dispose();
    };
    addTearDown(() async {
      stop();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });
    return (c, compass);
  }

  /// The kiosk screen's part of it: the Compass gesture layer over the
  /// dashboard opened over the kiosk.
  Future<void> pumpKiosk(
    WidgetTester tester,
    AppContainer c,
    CompassController compass,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        home: Scaffold(
          body: CompassGestureLayer(
            controller: compass,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NativeDashboardOverlay(container: c),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    // The first frame, then the views kept built beside the one on screen.
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  /// A widget test ends with no timer left: Compass stops, the dashboard
  /// goes and the wait before it would say Home Assistant is gone passes.
  void carouselTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        stop();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    // A Compass swipe's log line.
    await tester.pump(const Duration(milliseconds: 500));
  }

  const middle = Offset(600, 500);
  const left = Offset(-500, 0), right = Offset(500, 0);
  const up = Offset(0, -400), down = Offset(0, 400);

  Future<void> swipe(WidgetTester tester, Offset by, {Offset? from}) async {
    await tester.timedDragFrom(
      from ?? middle,
      by,
      const Duration(milliseconds: 300),
    );
    await settle(tester);
  }

  double leftOf(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dx;
  double topOf(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  test('the carousel is off by default, side by side when on', () {
    expect(defs.nativeDashboardsCarousel.defaultValue, isFalse);
    expect(defs.nativeDashboardsCarouselDirection.defaultValue, 'horizontal');
    expect(defs.nativeDashboardsCarouselDirection.options, [
      'horizontal',
      'vertical',
    ]);
    expect(
      defs.nativeDashboardsCarouselDirection.dependsOn,
      'dashboards.carousel',
    );
    for (final def in [
      defs.nativeDashboardsCarousel,
      defs.nativeDashboardsCarouselDirection,
    ]) {
      expect(def.category, 'Native Dashboards');
      expect(def.subpage, 'User Interface');
      expect(def.section, 'Dashboard carousel');
    }
  });

  carouselTest('the views either side: hidden ones are skipped, the one on '
      'screen keeps its place', (tester) async {
    final (c, _) = await boot(tester);
    final m = c.nativeDashboards;
    final nd = m.byPath('nd')!, gated = m.byPath('gated')!;
    String? next(NativeDashboard d, String at) =>
        m.carouselNeighbor(d, at, forward: true)?.path;
    String? before(NativeDashboard d, String at) =>
        m.carouselNeighbor(d, at, forward: false)?.path;
    expect(before(nd, 'a'), isNull);
    expect(next(nd, 'a'), 'b');
    expect(next(nd, 'c'), isNull);
    expect(before(nd, 'c'), 'b');
    expect(next(gated, 'a'), 'c');
    expect(before(gated, 'c'), 'a');
    // On the hidden view, as a link opens it, its neighbors are either
    // side of it.
    expect(next(gated, 'b'), 'c');
    expect(before(gated, 'b'), 'a');
  });

  carouselTest('the views slide with the finger, side by side', (tester) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('nd');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;
    expect(find.text('Heading a'), findsOneWidget);
    expect(find.text('Heading b'), findsNothing);
    final rest = leftOf(tester, 'Heading a');

    // Under the finger both views show, one view's width apart, moved as
    // far as the finger went.
    final finger = await tester.startGesture(middle);
    // The first stretch only tells a drag from a tap.
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(leftOf(tester, 'Heading a'), rest);
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    await finger.moveBy(const Offset(-200, 0));
    await tester.pump();
    expect(find.text('Heading a'), findsOneWidget);
    expect(find.text('Heading b'), findsOneWidget);
    final a = leftOf(tester, 'Heading a'), b = leftOf(tester, 'Heading b');
    expect(b - a, screen.width);
    expect(rest - a, 300);
    // No snapshot stage: this is not a Compass swipe.
    expect(compass.stage.value, isNull);
    expect(path.value, 'a');

    // Dragged back past where it started, nothing lies before the first
    // view and the dashboard stays put.
    await finger.moveBy(const Offset(530, 0));
    await tester.pump();
    expect(leftOf(tester, 'Heading a'), rest);
    expect(find.text('Heading b'), findsNothing);

    // Let go more than a third of the way: it lands on the next view.
    await finger.moveBy(const Offset(-650, 0));
    await tester.pump();
    await finger.up();
    await settle(tester);
    expect(path.value, 'b');
    expect(find.text('Heading a'), findsNothing);
    expect(leftOf(tester, 'Heading b'), rest);
  });

  carouselTest('a short drag slides back, a flick lands', (tester) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('nd');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;
    final rest = leftOf(tester, 'Heading a');

    final finger = await tester.startGesture(middle);
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(const Offset(-50, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await finger.up();
    await settle(tester);
    expect(path.value, 'a');
    expect(leftOf(tester, 'Heading a'), rest);
    expect(find.text('Heading b'), findsNothing);

    // A short, fast one.
    await tester.flingFrom(middle, const Offset(-120, 0), 2000);
    await settle(tester);
    expect(path.value, 'b');

    await swipe(tester, left);
    expect(path.value, 'c');
    // The last view: nothing further. Then back the other way.
    await swipe(tester, left);
    expect(path.value, 'c');
    await swipe(tester, right);
    expect(path.value, 'b');
    // Across the carousel's direction nothing moves.
    await swipe(tester, up);
    await swipe(tester, down);
    expect(path.value, 'b');
  });

  carouselTest('a view its conditions hide is passed over', (tester) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('gated');
    await pumpKiosk(tester, c, compass);
    await swipe(tester, left);
    expect(c.nativeDashboards.viewPath.value, 'c');
    await swipe(tester, right);
    expect(c.nativeDashboards.viewPath.value, 'a');
  });

  carouselTest('one under the other, the views slide up and down', (
    tester,
  ) async {
    final (c, compass) = await boot(tester, vertical: true);
    c.nativeDashboards.open('nd');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;
    final rest = topOf(tester, 'Heading a');

    await swipe(tester, left);
    expect(path.value, 'a');

    final finger = await tester.startGesture(middle);
    await finger.moveBy(const Offset(0, -30));
    await tester.pump();
    await finger.moveBy(const Offset(0, -100));
    await tester.pump();
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(
      topOf(tester, 'Heading b') - topOf(tester, 'Heading a'),
      screen.height,
    );
    expect(rest - topOf(tester, 'Heading a'), 300);
    await finger.up();
    await settle(tester);
    expect(path.value, 'b');
    await swipe(tester, down);
    expect(path.value, 'a');
  });

  carouselTest('one under the other, a view taller than the screen scrolls '
      'first and moves on at its end', (tester) async {
    final (c, compass) = await boot(tester, vertical: true);
    c.nativeDashboards.open('tall', view: 'long');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;
    ScrollPosition scroller() => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.text('Heading long'),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    // In the middle of the view the drag scrolls it.
    await swipe(tester, const Offset(0, -200));
    expect(scroller().pixels, greaterThan(0));
    expect(path.value, 'long');
    await swipe(tester, const Offset(0, 100));
    expect(path.value, 'long');
    // At its bottom the same drag shows the next view.
    scroller().jumpTo(scroller().maxScrollExtent);
    await tester.pump();
    await swipe(tester, up);
    expect(path.value, 'end');
    // Back. At its top, the view before it.
    await swipe(tester, down);
    expect(path.value, 'long');
    scroller().jumpTo(0);
    await tester.pump();
    await swipe(tester, down);
    expect(path.value, 'top');
  });

  carouselTest('a Swipe card and a row that scrolls keep their drags', (
    tester,
  ) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('cards', view: 'pages');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;

    // On the Swipe card the drag turns its page.
    expect(find.text('Page one').hitTestable(), findsOneWidget);
    await swipe(tester, left, from: tester.getCenter(find.text('Page one')));
    expect(path.value, 'pages');
    expect(find.text('Page two').hitTestable(), findsOneWidget);
    // Back on its first page, a drag toward the view before stays the
    // card's too.
    await swipe(tester, right, from: tester.getCenter(find.text('Page two')));
    expect(find.text('Page one').hitTestable(), findsOneWidget);
    await swipe(tester, right, from: tester.getCenter(find.text('Page one')));
    expect(path.value, 'pages');
    // Beside the card the same drag goes to the view before. The one the
    // other way goes to the view after.
    await swipe(tester, right, from: const Offset(600, 700));
    expect(path.value, 'first');
    await swipe(tester, left, from: const Offset(600, 700));
    await swipe(tester, left, from: const Offset(600, 700));
    expect(path.value, 'tabs');

    // On the Tabs card's row of tabs the drag scrolls the row.
    final tab = find.text('A long tab name 0');
    expect(tab.hitTestable(), findsOneWidget);
    final tabs = tester.getCenter(tab);
    await swipe(tester, const Offset(-300, 0), from: tabs);
    expect(path.value, 'tabs');
    expect(tab.hitTestable(), findsNothing);
    // Scrolled back to its start, the drag still belongs to the row.
    await swipe(tester, const Offset(300, 0), from: tabs);
    await swipe(tester, const Offset(300, 0), from: tabs);
    expect(tab.hitTestable(), findsOneWidget);
    await swipe(tester, const Offset(300, 0), from: tabs);
    expect(path.value, 'tabs');
    // Under the card the same drag goes to the view before.
    await swipe(tester, right, from: const Offset(600, 700));
    expect(path.value, 'pages');
  });

  carouselTest('a view at a scale of its own slides in once the one before '
      'it is out', (tester) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('scaled');
    await pumpKiosk(tester, c, compass);
    final path = c.nativeDashboards.viewPath;
    await swipe(tester, left);
    expect(path.value, 'big');
    expect(find.text('Heading big'), findsOneWidget);
    expect(find.text('Heading plain'), findsNothing);
    expect(tester.takeException(), isNull);
    await swipe(tester, right);
    expect(path.value, 'plain');
    expect(find.text('Heading plain'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  carouselTest('off, a drag on a native dashboard changes nothing', (
    tester,
  ) async {
    final (c, compass) = await boot(tester, carousel: false);
    c.nativeDashboards.open('nd');
    await pumpKiosk(tester, c, compass);
    final rest = leftOf(tester, 'Heading a');
    final finger = await tester.startGesture(middle);
    await finger.moveBy(const Offset(-300, 0));
    await tester.pump();
    expect(leftOf(tester, 'Heading a'), rest);
    expect(find.text('Heading b'), findsNothing);
    await finger.up();
    await settle(tester);
    expect(c.nativeDashboards.viewPath.value, 'a');

    // Turned on while the dashboard shows, the next drag slides it.
    c.nativeDashboards.carousel.value = true;
    await tester.pump();
    await tester.pump();
    await swipe(tester, left);
    expect(c.nativeDashboards.viewPath.value, 'b');
  });

  carouselTest('a Navigation button or a link ends a slide under way', (
    tester,
  ) async {
    final (c, compass) = await boot(tester);
    c.nativeDashboards.open('nd');
    await pumpKiosk(tester, c, compass);
    final rest = leftOf(tester, 'Heading a');
    final finger = await tester.startGesture(middle);
    await finger.moveBy(const Offset(-300, 0));
    await tester.pump();
    c.nativeDashboards.open('nd', view: 'c');
    await tester.pump();
    expect(find.text('Heading c'), findsOneWidget);
    expect(leftOf(tester, 'Heading c'), rest);
    expect(find.text('Heading a'), findsNothing);
    await finger.up();
    await settle(tester);
    expect(c.nativeDashboards.viewPath.value, 'c');
  });

  const centered = {
    'center': {'kind': 'native_dashboard', 'path': 'nd'},
    'down': [
      {'kind': 'native_dashboard', 'path': 'other'},
    ],
    'right': [
      {'kind': 'native_dashboard', 'path': 'gated'},
    ],
    'left': <Object?>[],
  };

  carouselTest('Compass: past the last view the swipe is Compass\'s and the '
      'swipe back meets the last view', (tester) async {
    final (c, compass) = await boot(
      tester,
      style: 'compass',
      vertical: true,
      layout: centered,
    );
    await compass.show(CompassSlot.center);
    await pumpKiosk(tester, c, compass);
    final dashboards = c.nativeDashboards;
    expect(dashboards.current.value?.path, 'nd');
    expect(dashboards.viewPath.value, 'a');

    // Inside the dashboard its own views slide and Compass stays put.
    final finger = await tester.startGesture(middle);
    await finger.moveBy(const Offset(0, -30));
    await tester.pump();
    await finger.moveBy(const Offset(0, -100));
    await tester.pump();
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(compass.stage.value, isNull);
    expect(find.text('Heading b'), findsOneWidget);
    await finger.up();
    await settle(tester);
    expect(dashboards.viewPath.value, 'b');
    expect(compass.current.value, CompassSlot.center);
    await swipe(tester, up);
    expect(dashboards.viewPath.value, 'c');
    expect(compass.current.value, CompassSlot.center);

    // One more: the Compass view below, on its first view.
    await swipe(tester, up);
    expect(compass.current.value, const CompassSlot(CompassArm.down));
    expect(dashboards.current.value?.path, 'other');
    expect(dashboards.viewPath.value, 'x');
    await swipe(tester, up);
    expect(dashboards.viewPath.value, 'y');
    // Nothing below it.
    await swipe(tester, up);
    expect(dashboards.current.value?.path, 'other');
    expect(dashboards.viewPath.value, 'y');

    // Back up: its first view, then the center where it was left.
    await swipe(tester, down);
    expect(dashboards.viewPath.value, 'x');
    await swipe(tester, down);
    expect(compass.current.value, CompassSlot.center);
    expect(dashboards.current.value?.path, 'nd');
    expect(dashboards.viewPath.value, 'c');
    await swipe(tester, down);
    expect(dashboards.viewPath.value, 'b');
  });

  carouselTest('Compass: across the carousel the swipe is Compass\'s from any '
      'view', (tester) async {
    final (c, compass) = await boot(
      tester,
      style: 'compass',
      vertical: true,
      layout: centered,
    );
    await compass.show(CompassSlot.center);
    await pumpKiosk(tester, c, compass);
    final dashboards = c.nativeDashboards;
    await swipe(tester, up);
    expect(dashboards.viewPath.value, 'b');

    await swipe(tester, left);
    expect(compass.current.value, const CompassSlot(CompassArm.right));
    expect(dashboards.current.value?.path, 'gated');
    expect(dashboards.viewPath.value, 'a');
    // Its hidden view is passed over.
    await swipe(tester, up);
    expect(dashboards.viewPath.value, 'c');
    // Back to the center, which opens on the view it starts on.
    await swipe(tester, right);
    expect(compass.current.value, CompassSlot.center);
    expect(dashboards.current.value?.path, 'nd');
    expect(dashboards.viewPath.value, 'a');
  });

  carouselTest('Compass: with the carousel off every swipe is Compass\'s', (
    tester,
  ) async {
    final (c, compass) = await boot(
      tester,
      style: 'compass',
      carousel: false,
      vertical: true,
      layout: centered,
    );
    await compass.show(CompassSlot.center);
    await pumpKiosk(tester, c, compass);
    await swipe(tester, up);
    expect(compass.current.value, const CompassSlot(CompassArm.down));
    expect(c.nativeDashboards.current.value?.path, 'other');
    await swipe(tester, down);
    expect(compass.current.value, CompassSlot.center);
    expect(c.nativeDashboards.viewPath.value, 'a');
  });

  carouselTest('Compass: a dashboard opened over the layout slides its own '
      'views and stays', (tester) async {
    final (c, compass) = await boot(tester, style: 'compass', layout: centered);
    await compass.show(CompassSlot.center);
    // A link opens another dashboard over the view in hand.
    c.nativeDashboards.open('loose');
    await pumpKiosk(tester, c, compass);
    final dashboards = c.nativeDashboards;
    expect(compass.swipeBlocker, 'native dashboard loose is open');
    await swipe(tester, left);
    expect(dashboards.viewPath.value, 'q');
    // Past its last view Compass does not move: the dashboard is in the way.
    await swipe(tester, left);
    expect(dashboards.current.value?.path, 'loose');
    expect(dashboards.viewPath.value, 'q');
    expect(compass.current.value, CompassSlot.center);
    await swipe(tester, right);
    expect(dashboards.viewPath.value, 'p');
  });

  carouselTest('Compass Screen edges mode: interior drags slide the dashboard '
      'carousel while inward edge pulls move Compass directly', (tester) async {
    final (c, compass) = await boot(
      tester,
      style: 'compass',
      trigger: 'edges',
      vertical: true,
      layout: centered,
    );
    await compass.show(CompassSlot.center);
    await pumpKiosk(tester, c, compass);
    final dashboards = c.nativeDashboards;
    expect(dashboards.current.value?.path, 'nd');
    expect(dashboards.viewPath.value, 'a');

    // Interior drag slides the dashboard's own carousel view a -> b.
    await swipe(tester, up);
    expect(dashboards.viewPath.value, 'b');
    expect(compass.current.value, CompassSlot.center);

    // Pulling up from the bottom edge moves Compass directly to down[0]
    // without forcing the user to step through view 'c' first.
    await swipe(tester, up, from: const Offset(600, 788));
    expect(compass.current.value, const CompassSlot(CompassArm.down));
    expect(dashboards.current.value?.path, 'other');
  });
}
