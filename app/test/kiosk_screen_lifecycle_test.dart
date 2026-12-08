import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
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
    // is under Compass, with the plugins' views kept as they move.
    expect(order(), ['player', 'opened', 'plugins']);
    expect(tester.state(layer), same(state));
    await tester.pump(const Duration(seconds: 2));
    container.nativeDashboards.current.value = null;
    await tester.pump();
    expect(order(), ['plugins', 'player', 'opened']);
    expect(tester.state(layer), same(state));
    expect(tester.takeException(), isNull);
  });
}
