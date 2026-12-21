import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/browser/render_scale_script.dart';
import 'package:kiosk_satellite/managers/browser/viewport_zoom_script.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/ui/render_scale.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/ui_scale.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The Render scale setting (issue #1846): a WebView laid out at a share of
// its slot and painted back up to fill it.
void main() {
  // The default test window: 800x600 logical at a devicePixelRatio of 3.
  const window = Size(800, 600);
  const probe = Key('probe');

  Future<void> pump(
    WidgetTester tester, {
    required double scale,
    required Widget child,
    double uiScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, c) => UiScaler(scale: uiScale, child: c!),
        home: Stack(
          fit: StackFit.expand,
          children: [
            UiScaleExempt(
              child: RenderScaleBox(scale: scale, child: child),
            ),
          ],
        ),
      ),
    );
  }

  group('the setting', () {
    test('is a percent from 50 to 100 that starts at the full resolution', () {
      const def = defs.browserRenderScale;
      expect(def.key, 'browser.render_scale');
      expect(def.defaultValue, 100);
      expect(def.min, 50);
      expect(def.max, 100);
      expect(def.step, 5);
      expect(def.unit, '%');
      expect(def.category, 'Browser');
    });

    test('sits right before Zoom level', () {
      final keys = [
        for (final def in defs.allSettings)
          if (def.category == 'Browser') def.key,
      ];
      final at = keys.indexOf(defs.browserRenderScale.key);
      expect(at, isNonNegative);
      expect(keys[at + 1], defs.browserZoom.key);
    });

    test('the factor never leaves the range', () {
      expect(renderScaleFactor(100), 1.0);
      expect(renderScaleFactor(75), 0.75);
      expect(renderScaleFactor(50), 0.5);
      expect(renderScaleFactor(10), 0.5);
      expect(renderScaleFactor(180), 1.0);
    });

    // The panel's resolution and its GPU are the device's own, as its zoom
    // level is.
    test('stays out of a new fleet profile', () {
      expect(defs.fleetDefaultExcluded, contains(defs.browserRenderScale.key));
      // A profile still on the list from before the setting moves to the
      // list that added it, which is that list plus the setting.
      final formers = defs.fleetFormerDefaultExcluded;
      final joinedAt = formers.indexWhere(
        (former) => former.contains(defs.browserRenderScale.key),
      );
      expect(joinedAt, greaterThan(0));
      expect(formers[joinedAt].difference(formers[joinedAt - 1]), {
        defs.browserRenderScale.key,
      });
    });
  });

  // The on device settings draw the row from the definition, as the remote
  // admin does: on the Web Browsing page, right above Zoom level.
  testWidgets('the Web Browsing page has the slider above Zoom level', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.browser.render_scale': 75,
    });
    final container = AppContainer();
    await container.settings.init();
    // Tall enough that the page renders whole: off-screen rows do not exist.
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Web Browsing').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Render scale'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Render scale')).dy,
      lessThan(tester.getTopLeft(find.text('Zoom level')).dy),
    );
    // Pull to refresh went with Classic navigation, so the row now follows
    // Auto-reload on error.
    expect(
      tester.getTopLeft(find.text('Render scale')).dy,
      greaterThan(tester.getTopLeft(find.text('Auto-reload on error')).dy),
    );
  });

  group('the box', () {
    testWidgets('1.0 leaves the child as it is', (tester) async {
      await pump(tester, scale: 1, child: const SizedBox.expand(key: probe));
      expect(tester.getSize(find.byKey(probe)), window);
      expect(
        find.descendant(
          of: find.byType(RenderScaleBox),
          matching: find.byType(FittedBox),
        ),
        findsNothing,
      );
    });

    testWidgets('the child is laid out at its share and fills the slot', (
      tester,
    ) async {
      for (final scale in [0.75, 0.5]) {
        await pump(
          tester,
          scale: scale,
          child: const SizedBox.expand(key: probe),
        );
        // The share of the slot plus one physical pixel.
        final size = tester.getSize(find.byKey(probe));
        expect(size.width, closeTo(800 * scale + 1 / 3, 0.001));
        expect(size.height, closeTo(600 * scale + 1 / 3, 0.001));
        // Painted from the slot's corner to just past its far edges.
        final rect = tester.getRect(find.byKey(probe));
        expect(rect.topLeft, Offset.zero);
        expect(rect.right, greaterThanOrEqualTo(window.width));
        expect(rect.right, lessThan(window.width + 1 / scale));
        expect(rect.bottom, greaterThanOrEqualTo(window.height));
        expect(rect.bottom, lessThan(window.height + 1 / scale));
      }
    });

    testWidgets('a slot with a fractional size is covered too', (tester) async {
      // A Galaxy Tab A9 is 600.94 x 1006.57 logical pixels.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600.94,
              height: 450.57,
              child: RenderScaleBox(
                scale: 0.65,
                child: SizedBox.expand(key: probe),
              ),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byKey(probe));
      expect(rect.right, greaterThanOrEqualTo(600.94));
      expect(rect.bottom, greaterThanOrEqualTo(450.57));
    });

    testWidgets('a touch lands on the page at its own coordinates', (
      tester,
    ) async {
      final hits = <Offset>[];
      await pump(
        tester,
        scale: 0.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => hits.add(d.localPosition),
          child: const SizedBox.expand(),
        ),
      );
      // The view is half the slot, so a point of the screen is at half its
      // coordinates in the view.
      await tester.tapAt(const Offset(400, 300));
      await tester.tapAt(Offset(window.width - 1, window.height - 1));
      expect(hits, hasLength(2));
      expect(hits[0].dx, closeTo(200, 0.5));
      expect(hits[0].dy, closeTo(150, 0.5));
      expect(hits[1].dx, closeTo(399.5, 0.5));
      expect(hits[1].dy, closeTo(299.5, 0.5));
    });

    testWidgets('the Scale UI factor does not reach the view', (tester) async {
      for (final uiScale in [0.5, 1.5]) {
        await pump(
          tester,
          scale: 0.5,
          uiScale: uiScale,
          child: const SizedBox.expand(key: probe),
        );
        final size = tester.getSize(find.byKey(probe));
        expect(size.width, closeTo(400 + 1 / 3, 0.01), reason: '$uiScale');
        expect(size.height, closeTo(300 + 1 / 3, 0.01), reason: '$uiScale');
      }
    });
  });

  group('the scripts', () {
    test('devicePixelRatio is multiplied by the factor', () {
      final js = renderScaleJs(0.75);
      expect(js, contains('var scale = 0.75;'));
      expect(js, contains("'devicePixelRatio'"));
      expect(js, contains('real.call(window) * scale'));
    });

    test('the viewport scale is the zoom level times the factor', () {
      final js = viewportZoomJs(zoom: 1.2, pinch: false, render: 0.75);
      expect(js, contains('var user = 1.2;'));
      expect(js, contains('var render = 0.75;'));
      expect(js, contains('user * render'));
    });

    test('a call without a factor is the zoom level alone', () {
      expect(
        viewportZoomJs(zoom: 0.8, pinch: false),
        contains('var render = 1.0;'),
      );
    });
  });
}
