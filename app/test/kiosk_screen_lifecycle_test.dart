import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/plugin_overlay.dart';
import 'package:kiosk_satellite/ui/sendspin_player_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel = MethodChannel('kiosk_satellite/background');
  const lockChannel = MethodChannel('kiosk_satellite/kiosk_lock');

  setUpAll(() async {
    // Use the app's font metrics for the fixed-width drawer.
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  testWidgets('startup and route changes synchronize navigation capture', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    final captures = <bool>[];
    // Hold the native Activity handshake so the real screen can mount
    // without creating an Android WebView in the widget test.
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(lockChannel, (
      call,
    ) async {
      if (call.method == 'navCapture') captures.add(call.arguments as bool);
      return null;
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorKey: navigator,
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: container),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(captures, [false]);

    unawaited(
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(content: Text('Covering dialog')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(captures, [false, true]);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(captures, [false, true, false]);
  });

  testWidgets('the exit gesture opens the menu over an opened native '
      'dashboard', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => null,
    );
    addTearDown(() async {
      container.nativeDashboards.current.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: container),
      ),
    );
    // A dashboard opened over the kiosk, as Open on kiosk does.
    container.nativeDashboards.current.value = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'hall',
      'path': 'hall',
      'title': 'Hall',
      'views': [
        {
          'path': 'main',
          'title': 'Main',
          'sections': [
            {
              'cards': [
                {'type': 'heading', 'heading': 'Hall'},
              ],
            },
          ],
        },
      ],
    });
    await tester.pump();
    expect(find.text('Settings').hitTestable(), findsNothing);

    container.bus.publish(const KioskExitGesture());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The menu is in reach, not under the dashboard.
    expect(find.text('Settings').hitTestable(), findsOneWidget);
    // The browser's cover sync, set off by the dashboard, runs out.
    await tester.pump(const Duration(seconds: 2));
    // The dashboard closes before the test ends. Open with no Home
    // Assistant connection, it keeps the timer of the unreachable pill
    // waiting, and the teardown runs too late to cancel it.
    container.nativeDashboards.current.value = null;
    await tester.pump();
  });

  testWidgets('plugin overlays of the dashboard layer stay over an opened '
      'native dashboard (issue #1772)', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => null,
    );
    addTearDown(() async {
      container.nativeDashboards.current.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: container),
      ),
    );
    // The dashboard layer's overlays, whose state holds their views.
    final layer = find.descendant(
      of: find.byType(PluginOverlay),
      matching: find.byType(PluginNativeOverlays),
    );
    // The order things paint in, bottom first.
    List<String> order() {
      final out = <String>[];
      void visit(Element e) {
        final w = e.widget;
        if (w is PluginOverlay) {
          out.add('plugins');
        } else if (w is SendspinPlayerOverlay) {
          out.add('player');
        } else if (w is NativeDashboardOverlay) {
          out.add('opened');
        }
        e.visitChildren(visit);
      }

      tester.binding.rootElement!.visitChildren(visit);
      return out;
    }

    // Over the dashboard in the plane, under the floating player.
    expect(order(), ['plugins', 'player', 'opened']);
    final state = tester.state(layer);
    final playerState = tester.state(find.byType(SendspinPlayerOverlay));
    container.nativeDashboards.current.value = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'hall',
      'path': 'hall',
      'title': 'Hall',
      'views': [
        {
          'path': 'main',
          'title': 'Main',
          'sections': [
            {
              'cards': [
                {'type': 'heading', 'heading': 'Hall'},
              ],
            },
          ],
        },
      ],
    });
    await tester.pump();
    // Over the dashboard opened over the plane, as every native dashboard
    // is under Compass, with the plugins' views and the floating player kept
    // alive as they move (issues #1772, #2044).
    expect(order(), ['opened', 'plugins', 'player']);
    expect(tester.state(layer), same(state));
    expect(tester.state(find.byType(SendspinPlayerOverlay)), same(playerState));
    await tester.pump(const Duration(seconds: 2));
    container.nativeDashboards.current.value = null;
    await tester.pump();
    expect(order(), ['plugins', 'player', 'opened']);
    expect(tester.state(layer), same(state));
    expect(tester.state(find.byType(SendspinPlayerOverlay)), same(playerState));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the kiosk plane goes offstage with tickers stopped under all '
      'opaque screensavers once frozen', (tester) async {
    const freezeChannel = MethodChannel('kiosk_satellite/webview_freeze');
    tester.view.physicalSize = const Size(960, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ks.browser.freeze_on_screensaver': true,
    });
    final container = AppContainer();
    await container.settings.init();
    await container.browser.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      freezeChannel,
      (call) async => 1,
    );
    addTearDown(() async {
      container.screensaver.activeView.value = null;
      container.screensaver.dashboardShowing.value = false;
      container.bus.publish(const ScreensaverStateChanged(active: false));
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        freezeChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: container),
      ),
    );
    container.browser.onPageLoaded('http://ha.local:8123/lovelace/0');

    bool planeOffstage() => tester
        .widget<Offstage>(
          find
              .ancestor(
                of: find.byType(SendspinPlayerOverlay, skipOffstage: false),
                matching: find.byType(Offstage, skipOffstage: false),
              )
              .first,
        )
        .offstage;

    bool planeTickersEnabled() => TickerMode.valuesOf(
      tester.element(find.byType(SendspinPlayerOverlay, skipOffstage: false)),
    ).enabled;

    expect(planeOffstage(), isFalse);
    expect(planeTickersEnabled(), isTrue);

    // Before the 1-second freeze delay completes, the plane stays onstage so
    // fade-in never reveals a hole.
    container.screensaver.activeView.value = 'black';
    container.bus.publish(const ScreensaverViewChanged(view: 'black'));
    container.bus.publish(const ScreensaverStateChanged(active: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(container.browser.renderingFrozen, isFalse);
    expect(planeOffstage(), isFalse);

    // Once frozen, every opaque screensaver view takes the plane offstage and
    // mutes its tickers. Use non-network views here so widget teardown needs
    // no live timers or HTTP stubs.
    await tester.pump(const Duration(milliseconds: 800));
    expect(container.browser.renderingFrozen, isTrue);
    for (final view in [
      'black',
      'blank',
      'clock',
      'local',
      'native_dashboard',
    ]) {
      container.screensaver.activeView.value = view;
      await tester.pump();
      expect(planeOffstage(), isTrue, reason: 'offstage for $view');
      expect(planeTickersEnabled(), isFalse, reason: 'tickers for $view');
      // Return to black before checking the next view so ClockScreensaver's
      // timers unmount cleanly inside the loop.
      container.screensaver.activeView.value = 'black';
      await tester.pump();
    }

    // Dim and Home Assistant Dashboard modes show the page itself, so the
    // plane stays onstage even if another cover had frozen the browser.
    container.browser.setCovered('test', covered: true);
    await tester.pump(const Duration(seconds: 2));
    expect(container.browser.renderingFrozen, isTrue);
    for (final view in ['dim', 'dashboard']) {
      container.screensaver.activeView.value = view;
      container.screensaver.dashboardShowing.value = view == 'dashboard';
      await tester.pump();
      expect(planeOffstage(), isFalse, reason: 'onstage for $view');
      expect(planeTickersEnabled(), isTrue, reason: 'tickers for $view');
    }

    // Thawing puts the plane right back onstage before fade-out.
    container.screensaver.dashboardShowing.value = false;
    container.screensaver.activeView.value = 'black';
    container.browser.setCovered('test', covered: false);
    container.bus.publish(const ScreensaverStateChanged(active: false));
    await tester.pump();
    expect(container.browser.renderingFrozen, isFalse);
    expect(planeOffstage(), isFalse);
    expect(planeTickersEnabled(), isTrue);
    expect(tester.takeException(), isNull);
    await container.browser.dispose();
  });

  testWidgets('floating player stays visible and draggable over an opened '
      'native dashboard and hides while editing (issue #2044)', (tester) async {
    const freezeChannel = MethodChannel('kiosk_satellite/webview_freeze');
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ks.browser.freeze_on_screensaver': true,
      'ks.sendspin.show_player': true,
      'ks.nav.compass_layout':
          '{"center":{"kind":"native_dashboard","path":"hall"},'
          '"left":[{"kind":"menu"}]}',
    });
    final container = AppContainer();
    await container.settings.init();
    await container.browser.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      freezeChannel,
      (call) async => 1,
    );
    final hall = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'hall',
      'path': 'hall',
      'title': 'Hall',
      'views': [
        {
          'path': 'main',
          'title': 'Main',
          'sections': [
            {
              'cards': [
                {'type': 'heading', 'heading': 'Hall Heading'},
              ],
            },
          ],
        },
      ],
    });
    container.nativeDashboards.dashboards.value = {'hall': hall};
    container.nativeDashboards.open('hall');
    container.browser.setCovered('native dashboard', covered: true);

    addTearDown(() async {
      container.nativeDashboards.discardEditing();
      container.nativeDashboards.current.value = null;
      container.sendspin.nowPlaying.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        freezeChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: container),
      ),
    );
    container.browser.onPageLoaded('http://ha.local:8123/lovelace/0');
    await tester.pump(const Duration(seconds: 2));
    expect(container.browser.renderingFrozen, isTrue);

    container.sendspin.nowPlaying.value = const {
      'title': 'Punisher',
      'artist': 'Phoebe Bridgers',
      'playing': true,
      'durationMs': 189000,
      'positionMs': 15000,
    };
    await tester.pump();

    expect(find.text('Hall Heading'), findsOneWidget);
    expect(find.text('Punisher').hitTestable(), findsOneWidget);

    // Dragging the floating player repositions it without triggering a
    // Compass swipe away from the native dashboard.
    final beforePos = container.settings.get(defs.sendspinPlayerPos);
    await tester.timedDrag(
      find.text('Punisher'),
      const Offset(-240, -120),
      const Duration(milliseconds: 400),
    );
    await tester.pump();
    expect(container.settings.get(defs.sendspinPlayerPos), isNot(beforePos));
    expect(container.nativeDashboards.current.value?.path, 'hall');

    // Entering edit mode hides the floating player so it does not cover cards
    // being edited and leaving edit mode brings it back.
    expect(container.nativeDashboards.edit('hall'), isTrue);
    await tester.pump();
    expect(find.text('Punisher'), findsNothing);

    container.nativeDashboards.discardEditing();
    await tester.pump();
    expect(find.text('Punisher').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    container.sendspin.nowPlaying.value = null;
    container.nativeDashboards.current.value = null;
    container.browser.setCovered('native dashboard', covered: false);
    await tester.pump(const Duration(seconds: 6));
    await container.browser.dispose();
  });
}
