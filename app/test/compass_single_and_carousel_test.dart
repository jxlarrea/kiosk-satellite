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
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

NativeDashboard _native(String path, List<String> views) =>
    NativeDashboard.fromJson({
      'schema': 1,
      'id': path,
      'path': path,
      'title': path,
      'views': [
        for (final view in views)
          {'path': view, 'title': view, 'sections': const []},
      ],
    });

const _page = {'kind': 'dashboard', 'path': 'home/0'};
const _wall = {'kind': 'native_dashboard', 'path': 'wall'};
const _right = [
  {'kind': 'native_dashboard', 'path': 'side'},
];

/// What the page says about a touch on a view of a carousel.
Map<String, Object?> _hint({bool? p, bool? n, bool h = false}) => {
  'h': h,
  'v': false,
  'top': true,
  'bottom': true,
  if (p != null) 'carousel': {'p': p, 'n': n},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Run at the end of a test body: the framework looks for pending timers
  // before the tear downs run.
  var close = () {};

  Future<(AppContainer, CompassController)> pump(
    WidgetTester tester,
    Map<String, Object?> layout, {
    Map<String, Object> settings = const {},
  }) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_layout': jsonEncode(layout),
      // Off, or a layout without Quick Controls gets one.
      'ks.remote.enabled': true,
      ...settings,
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {
      'wall': _native('wall', ['one', 'two']),
      'side': _native('side', ['main']),
    };
    c.nativeDashboards.carousel.value = c.settings.get(
      defs.nativeDashboardsCarousel,
    );
    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => null;
    var closed = false;
    close = () {
      if (closed) return;
      closed = true;
      compass.dispose();
    };
    addTearDown(() async {
      close();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        home: CompassGestureLayer(
          controller: compass,
          child: const ColoredBox(color: Color(0xFF222222)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));
    return (c, compass);
  }

  /// Drags from [from] by [by] and answers whether Compass took it: the
  /// slot it goes to, `bounce`, or null.
  Future<Object?> drag(
    WidgetTester tester,
    CompassController compass,
    Offset from,
    Offset by, {
    Map<String, Object?>? hint,
  }) async {
    final g = await tester.startGesture(from);
    if (hint != null) compass.pageTouched(hint);
    for (var i = 0; i < 5; i++) {
      await g.moveBy(by / 5);
      await tester.pump(const Duration(milliseconds: 16));
    }
    final stage = compass.stage.value;
    final took = stage == null
        ? null
        : stage.bounce
        ? 'bounce'
        : '${stage.target}';
    await g.moveBy(-by * .95);
    await tester.pump(const Duration(milliseconds: 300));
    await g.up();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    return took;
  }

  const middle = Offset(500, 300);
  const left = Offset(-200, 0);
  const right = Offset(200, 0);

  for (final trigger in ['edges', 'anywhere', 'two_finger']) {
    testWidgets('one view in the layout takes no touch with $trigger', (
      tester,
    ) async {
      final (c, compass) = await pump(
        tester,
        {'center': _wall},
        settings: {'ks.nav.compass_trigger': trigger},
      );
      expect(compass.layout.slots, hasLength(1));
      expect(compass.swipes.value, isFalse);
      expect(compass.pageEdge, 0);
      expect(await drag(tester, compass, const Offset(4, 300), right), isNull);
      expect(await drag(tester, compass, const Offset(996, 300), left), isNull);
      expect(await drag(tester, compass, middle, left), isNull);

      final one = await tester.startGesture(const Offset(400, 300), pointer: 7);
      final two = await tester.startGesture(const Offset(600, 300), pointer: 8);
      for (var i = 0; i < 5; i++) {
        await one.moveBy(const Offset(-40, 0));
        await two.moveBy(const Offset(-40, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(compass.stage.value, isNull);
      await one.up();
      await two.up();

      // A view added at run time brings the swipes back.
      await c.settings.set(
        defs.navCompassLayout,
        jsonEncode({'center': _wall, 'right': _right}),
      );
      await tester.pump();
      expect(compass.swipes.value, isTrue);
      await tester.pumpWidget(const SizedBox());
      close();
    });
  }

  testWidgets('with the carousel off a swipe away from the edges stays with '
      'the view', (tester) async {
    final (_, compass) = await pump(tester, {'center': _wall, 'right': _right});
    expect(await drag(tester, compass, middle, left), isNull);
    expect(
      await drag(tester, compass, const Offset(996, 300), left),
      'right[0]',
    );
    await tester.pumpWidget(const SizedBox());
    close();
  });

  testWidgets('a swipe past the last view of a native dashboard moves on from '
      'anywhere with the edges as the trigger', (tester) async {
    final (c, compass) = await pump(
      tester,
      {'center': _wall, 'right': _right},
      settings: {'ks.dashboards.carousel': true},
    );
    // On the first view: the next one is the carousel's, the one before is
    // past the start, where the layout holds nothing.
    expect(await drag(tester, compass, middle, left), isNull);
    expect(await drag(tester, compass, middle, right), 'bounce');
    // Across the carousel's direction only the edges move Compass.
    expect(await drag(tester, compass, middle, const Offset(0, -200)), isNull);
    c.nativeDashboards.carouselShow('wall', 'two');
    expect(await drag(tester, compass, middle, left), 'right[0]');
    expect(await drag(tester, compass, middle, right), isNull);
    await tester.pumpWidget(const SizedBox());
    close();
  });

  for (final trigger in ['edges', 'anywhere']) {
    testWidgets('the page says when a swipe is past its carousel with '
        '$trigger', (tester) async {
      final (_, compass) = await pump(
        tester,
        {'center': _page, 'right': _right},
        settings: {
          'ks.nav.compass_trigger': trigger,
          'ks.ha.dashboard_carousel': true,
        },
      );
      expect(compass.pageEdge, trigger == 'edges' ? closeTo(.096, .001) : 0);
      expect(compass.currentView.isDashboard, isTrue);
      final first = _hint(p: false, n: true);
      final last = _hint(p: true, n: false);
      expect(await drag(tester, compass, middle, left, hint: first), isNull);
      expect(await drag(tester, compass, middle, right, hint: first), 'bounce');
      expect(await drag(tester, compass, middle, right, hint: last), isNull);
      expect(await drag(tester, compass, middle, left, hint: last), 'right[0]');
      // A card that keeps its swipes keeps them at the last view too.
      expect(
        await drag(
          tester,
          compass,
          middle,
          left,
          hint: _hint(p: true, n: false, h: true),
        ),
        isNull,
      );
      // A page with no carousel of its own, such as History.
      expect(
        await drag(tester, compass, middle, left, hint: _hint()),
        trigger == 'edges' ? isNull : 'right[0]',
      );
      await tester.pumpWidget(const SizedBox());
      close();
    });
  }

  testWidgets('the edge still moves Compass from any view of the carousel', (
    tester,
  ) async {
    final (_, compass) = await pump(
      tester,
      {'center': _page, 'right': _right},
      settings: {'ks.ha.dashboard_carousel': true},
    );
    expect(
      await drag(
        tester,
        compass,
        const Offset(996, 300),
        left,
        hint: _hint(p: false, n: true),
      ),
      'right[0]',
    );
    await tester.pumpWidget(const SizedBox());
    close();
  });

  testWidgets('coming back past the end opens a page dashboard on its last '
      'view', (tester) async {
    final (c, compass) = await pump(tester, {'center': _page});
    const page = CompassView('dashboard', path: 'home/0');
    expect(compass.carouselEntry(page, CompassMove.left), isNull);
    await c.settings.set(defs.haDashboardCarousel, true);
    expect(compass.carouselEntry(page, CompassMove.left), isNotNull);
    expect(compass.carouselEntry(page, CompassMove.right), isNull);
    expect(compass.carouselEntry(page, CompassMove.up), isNull);
    await tester.pumpWidget(const SizedBox());
    close();
  });

  test('the carousel settings outlive a start', () async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.dashboard_carousel': true,
      'ks.ha.carousel_over_cards': true,
    });
    final c = AppContainer();
    await c.settings.init();
    addTearDown(() async {
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });
    expect(c.settings.get(defs.haDashboardCarousel), isTrue);
    expect(c.settings.get(defs.haCarouselOverCards), isTrue);
    expect(defs.haDashboardCarousel.defaultValue, isFalse);
    expect(defs.haCarouselOverCards.dependsOn, defs.haDashboardCarousel.key);
  });
}
