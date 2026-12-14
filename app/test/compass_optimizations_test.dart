import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/compass/compass_stage.dart';
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ui.Image> _solidImage([int w = 64, int h = 40]) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  return recorder.endRecording().toImage(w, h);
}

NativeDashboard _native(String path, List<String> views) =>
    NativeDashboard.fromJson({
      'schema': 1,
      'id': path,
      'path': path,
      'title': path,
      'views': [
        for (final v in views)
          {
            'path': v,
            'title': v,
            'sections': [
              {
                'cards': [
                  {'type': 'heading', 'heading': '$path:$v'},
                ],
              },
            ],
          },
      ],
    });

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  test('keepsPlaneOut covers every opaque Compass view and flushes freeze', () async {
    const channel = MethodChannel('kiosk_satellite/webview_freeze');
    final hiddenCalls = <bool>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'setHidden') {
        hiddenCalls.add((call.arguments as Map)['hidden'] == true);
      }
      return 1;
    });
    SharedPreferences.setMockInitialValues({});
    final c = AppContainer();
    await c.settings.init();
    await c.browser.init();
    c.device.appVersion = 'test';
    c.browser.onPageLoaded('http://ha.local:8123/lovelace/0');
    final compass = CompassController(c)..start();
    addTearDown(() async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      compass.dispose();
      await c.browser.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    for (final kind in const [
      'menu',
      'music_library',
      'calendar',
      'native_dashboard',
      'alarms',
      'timers',
      'app_launcher',
      'intercom',
      'camera',
    ]) {
      expect(
        compass.keepsPlaneOut(CompassView(kind, path: 'p', id: 'cam')),
        isTrue,
        reason: kind,
      );
    }
    expect(compass.keepsPlaneOut(CompassView.home), isFalse);

    // Alarms, timers, launcher and intercom freeze the page, and thaw under
    // the Home Assistant Dashboard screensaver.
    await c.settings.setFromJson(
      defs.navCompassLayout.key,
      jsonEncode({
        'center': {'kind': 'dashboard', 'path': ''},
        'right': [
          {'kind': 'timers'},
        ],
      }),
    );
    await c.settings.setFromJson(defs.navStyle.key, 'compass');
    c.commands.register(
      Command(
        name: 'openTimers',
        description: 'stub',
        handler: (_) async {
          c.voiceTimers.visible.value = true;
          return const CommandResult.ok();
        },
      ),
    );
    c.commands.register(
      Command(
        name: 'hideTimers',
        description: 'stub',
        handler: (_) async {
          c.voiceTimers.visible.value = false;
          return const CommandResult.ok();
        },
      ),
    );

    // Simulating a swipe landing: planeCovered is true before settlePlane().
    await compass.coverPlane(true);
    await compass.show(const CompassSlot(CompassArm.right));
    // Flushed immediately by settlePlane without waiting for the 1s beat.
    await pumpEventQueue();
    expect(compass.planeCovered.value, isTrue);
    expect(c.browser.renderingFrozen, isTrue);
    expect(hiddenCalls, contains(true));

    // Under the Home Assistant Dashboard screensaver, timers step aside and
    // the page thaws immediately.
    c.bus.publish(const ScreensaverViewChanged(view: 'dashboard'));
    c.bus.publish(const ScreensaverStateChanged(active: true));
    await pumpEventQueue();
    expect(c.browser.renderingFrozen, isFalse);
  });

  test('startup navigates to a non-default dashboard center and opens a '
      'native center immediately', () async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.test:8123',
      'ks.ha.token': 'token',
      'ks.browser.start_url': 'http://ha.test:8123/lovelace/home',
      'ks.nav.style': 'compass',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'timers'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {
      'wall': _native('wall', ['main']),
    };
    final compass = CompassController(c)..start();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    // Native center is already open before any timer elapses.
    expect(c.nativeDashboards.current.value?.path, 'wall');
    expect(c.nativeDashboards.compassKeptPaths.value, ['wall']);
  });

  testWidgets('Compass keeps placed Native Dashboards warm offstage and '
      'drops unplaced ones', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ks.nav.style': 'compass',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'timers'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.memoryGiB = 4;
    c.nativeDashboards.dashboards.value = {
      'wall': _native('wall', ['a', 'b']),
      'loose': _native('loose', ['p']),
    };
    c.commands.register(
      Command(
        name: 'openTimers',
        description: 'stub',
        handler: (_) async {
          c.voiceTimers.visible.value = true;
          return const CommandResult.ok();
        },
      ),
    );
    c.commands.register(
      Command(
        name: 'hideTimers',
        description: 'stub',
        handler: (_) async {
          c.voiceTimers.visible.value = false;
          return const CommandResult.ok();
        },
      ),
    );
    final compass = CompassController(c)..start();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        home: Scaffold(
          body: Stack(children: [NativeDashboardOverlay(container: c)]),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final wallScreenFinder = find.byType(
      NativeDashboardScreen,
      skipOffstage: false,
    );
    expect(wallScreenFinder, findsOneWidget);
    final initialState = tester.state(wallScreenFinder);

    // Move to Timers: wall goes offstage with its exact State preserved.
    await compass.show(const CompassSlot(CompassArm.right));
    await tester.pump();
    expect(c.nativeDashboards.current.value, isNull);
    expect(find.byType(NativeDashboardScreen), findsNothing);
    expect(wallScreenFinder, findsOneWidget);
    expect(tester.state(wallScreenFinder), same(initialState));

    // Return to center: reuses the warm NativeDashboardScreen without rebuild.
    await compass.show(CompassSlot.center);
    await tester.pump();
    expect(find.byType(NativeDashboardScreen), findsOneWidget);
    expect(tester.state(find.byType(NativeDashboardScreen)), same(initialState));

    // An unplaced dashboard opened by a link is dropped as soon as it closes.
    c.nativeDashboards.open('loose');
    await tester.pump();
    expect(wallScreenFinder, findsNWidgets(2));
    c.nativeDashboards.close();
    await tester.pump(const Duration(milliseconds: 50));
    expect(wallScreenFinder, findsOneWidget);

    // Switching to Classic drops offstage Compass warm dashboards.
    await c.settings.setFromJson(defs.navStyle.key, 'classic');
    await tester.pump();
    await tester.pump();
    expect(wallScreenFinder, findsNothing);

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('fast flicks await an in-flight snapshot and chained swipes '
      'interrupt the post-motion tail', (tester) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.style': 'compass',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'calendar'},
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {
      'wall': _native('wall', ['a']),
    };
    for (final (open, hide, notifier) in [
      ('openCalendar', 'hideCalendar', c.calendar.visible),
      ('openAlarms', 'hideAlarms', c.alarms.visible),
    ]) {
      c.commands.register(
        Command(
          name: open,
          description: open,
          handler: (_) async {
            notifier.value = true;
            return const CommandResult.ok();
          },
        ),
      );
      c.commands.register(
        Command(
          name: hide,
          description: hide,
          handler: (_) async {
            notifier.value = false;
            return const CommandResult.ok();
          },
        ),
      );
    }

    final compass = CompassController(c)..start();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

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
                const ColoredBox(color: Color(0xFF222222)),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    var sawReadyInMotion = false;
    void watchStage() {
      final s = compass.stage.value;
      if (s != null) {
        s.addListener(() {
          if (s.ready && s.progress > 0 && s.progress < 1) {
            sawReadyInMotion = true;
          }
        });
      }
    }

    compass.stage.addListener(watchStage);

    // 1. Fast 40ms flick: finger lifts before the 55ms capture finishes, yet
    // the stage awaits the snapshot and animates smoothly to right[0].
    compass.captureOverride = ({required int width}) async {
      await Future<void>.delayed(const Duration(milliseconds: 55));
      return shot!.clone();
    };
    await tester.timedDragFrom(
      const Offset(700, 300),
      const Offset(-220, 0),
      const Duration(milliseconds: 40),
      frequency: 120,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 35));
    }
    expect(sawReadyInMotion, isTrue);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 2. Chained back-to-back swipe: start right[0] -> center, and before the
    // reveal tail ends (at 280ms), immediately swipe center -> left[0] (menu).
    await tester.timedDragFrom(
      const Offset(250, 300),
      const Offset(500, 0),
      const Duration(milliseconds: 120),
    );
    await tester.pump(const Duration(milliseconds: 260));
    await tester.timedDragFrom(
      const Offset(250, 300),
      const Offset(500, 0),
      const Duration(milliseconds: 120),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));
    expect(compass.menuVisible.value, isTrue);

    compass.stage.removeListener(watchStage);
    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('KioskScreen skips mounting the Classic drawer while Compass '
      'is enabled and restores it in Classic', (tester) async {
    const backgroundChannel = MethodChannel('kiosk_satellite/background');
    const lockChannel = MethodChannel('kiosk_satellite/kiosk_lock');
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (_) async => null,
    );

    SharedPreferences.setMockInitialValues({'ks.nav.style': 'compass'});
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.jsApi = JsApiManager(c.bus, c.commands, c.log, c.device.appVersion);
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
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        navigatorObservers: [kioskRouteObserver],
        home: KioskScreen(container: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Under Compass (with Menu closed), zero KioskDrawer widgets are built.
    expect(find.byType(KioskDrawer, skipOffstage: false), findsNothing);

    // Switching to Classic mounts the side drawer pane again.
    await c.settings.setFromJson(defs.navStyle.key, 'classic');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KioskDrawer, skipOffstage: false), findsOneWidget);
  });
}
