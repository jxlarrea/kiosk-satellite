import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Quick Controls under a TV remote: back opens it, the arrows walk its
/// controls and Select activates the one with the ring. By touch there is
/// no ring.
/// The card under the first quick control at the size of these tests.
const card = 'Alarms';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> open(WidgetTester tester, {Size? size}) async {
    SharedPreferences.setMockInitialValues({});
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.jsApi = JsApiManager(c.bus, c.commands, c.log, c.device.appVersion);
    final activityAttached = Completer<bool>();
    const background = MethodChannel('kiosk_satellite/background');
    const lock = MethodChannel('kiosk_satellite/kiosk');
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      background,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    messenger.setMockMethodCallHandler(lock, (_) async => null);
    tester.view.physicalSize = size ?? const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(background, null);
      messenger.setMockMethodCallHandler(lock, null);
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    addTearDown(() => activityAttached.complete(true));
    return c;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    // The page freeze under Quick Controls runs a second after it opens.
    await tester.pump(const Duration(seconds: 5));
  }

  /// The labels of the control that holds focus inside Quick Controls.
  List<String> focused(WidgetTester tester) {
    final node = tester.binding.focusManager.primaryFocus;
    final context = node?.context;
    if (context == null ||
        context.findAncestorWidgetOfExactType<KioskDrawer>() == null) {
      return const [];
    }
    return [
      for (final text
          in find
              .descendant(
                of: find.byElementPredicate((e) => identical(e, context)),
                matching: find.byType(Text),
              )
              .evaluate())
        (text.widget as Text).data ?? '',
    ];
  }

  /// Whether a focus ring is drawn on screen.
  bool ring() => find
      .byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            '${w.foregroundPainter}'.contains('RingPainter'),
      )
      .evaluate()
      .isNotEmpty;

  testWidgets('a remote walks Quick Controls and starts what it is on', (
    tester,
  ) async {
    final c = await open(tester);
    await back(tester);
    expect(find.byType(KioskDrawer), findsOneWidget);
    // Nothing says yet that a remote drives this kiosk.
    expect(ring(), isFalse);

    // The first press only shows where the arrows start.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(ring(), isTrue);
    final first = focused(tester);
    expect(first, isNotEmpty);

    await press(tester, LogicalKeyboardKey.arrowRight);
    final second = focused(tester);
    expect(second, isNot(first));
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(tester), first);

    // Down reaches the cards and then the foot of the page.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester), [card]);
    await press(tester, LogicalKeyboardKey.arrowDown);
    final foot = tester.binding.focusManager.primaryFocus;
    expect(
      find.descendant(
        of: find.byType(SegmentedButton<String>),
        matching: find.byElementPredicate((e) => identical(e, foot?.context)),
      ),
      findsOneWidget,
    );
    expect(ring(), isTrue);
    // The arrows stop at the edge of the view.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(tester.binding.focusManager.primaryFocus, foot);

    // Select picks the theme the ring is on.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.select);
    expect(c.settings.get(defs.uiTheme), 'dark');
    await close(tester);
  });

  testWidgets('opened with a remote, the first control has the ring', (
    tester,
  ) async {
    final c = await open(tester);
    c.kiosk.keysDriving.value = true;
    await back(tester);
    expect(ring(), isTrue);
    final first = focused(tester);
    expect(first, isNotEmpty);
    // So the first press moves.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(tester), isNot(first));

    // Focus lost to something else comes back with a press.
    tester.binding.focusManager.primaryFocus?.unfocus();
    tester.binding.focusManager.rootScope.requestScopeFocus();
    await tester.pump();
    expect(focused(tester), isEmpty);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester), isNotEmpty);
    await close(tester);
  });

  testWidgets('a touch puts the ring away and Select waits for it', (
    tester,
  ) async {
    final c = await open(tester);
    c.kiosk.keysDriving.value = true;
    await back(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester), [card]);
    // On the title, which does nothing.
    await tester.tap(find.text('Kiosk Satellite'));
    await tester.pump();
    expect(ring(), isFalse);

    // Alarms does not open from a control with no ring.
    await press(tester, LogicalKeyboardKey.select);
    expect(ring(), isTrue);
    expect(focused(tester), [card]);
    expect(find.byType(KioskDrawer), findsOneWidget);
    await close(tester);
  });
}
