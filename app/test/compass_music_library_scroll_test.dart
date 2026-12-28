import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/compass/compass_stage.dart';
import 'package:kiosk_satellite/ui/compass/compass_touch_claims.dart';
import 'package:kiosk_satellite/ui/music_library_overlay.dart';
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

NativeDashboard _native(String path) => NativeDashboard.fromJson({
  'schema': 1,
  'id': path,
  'path': path,
  'title': path,
  'views': [
    {
      'path': 'main',
      'title': 'main',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': path},
          ],
        },
      ],
    },
  ],
});

class _FakeLibrarySource extends LibrarySource {
  _FakeLibrarySource(this.shelves);

  final List<LibraryShelf> shelves;

  @override
  String get key => 'ma';

  @override
  bool get hasDiscover => true;

  @override
  Future<List<LibraryShelf>> discover() async => shelves;

  @override
  Future<LibraryDetail> open(LibraryItem item) async =>
      LibraryDetail(item: item);

  @override
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    required String pick,
    LibraryItem? within,
  }) async => null;
}

void _stubOverlayCommands(AppContainer c) {
  for (final (open, hide, notifier) in [
    ('openMusicLibrary', 'hideMusicLibrary', c.musicLibrary.visible),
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  testWidgets('Music Library horizontal artwork shelves keep brisk flicks and '
      'edge drags on Echo Show 5 while non-scrolling areas still swipe Compass', (
    tester,
  ) async {
    // Echo Show 5 logical viewport (787x393).
    tester.view.physicalSize = const Size(787, 393);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.media.sendspin.ma_url': 'http://ma.local:8095',
      'ks.media.sendspin.ma_token': 'token',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'left': [
          {'kind': 'music_library'},
        ],
        'right': [
          {'kind': 'calendar'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final shelves = [
      LibraryShelf(
        title: 'Overflowing Strip',
        items: [
          for (var i = 0; i < 16; i++)
            LibraryItem(
              id: 'album-$i',
              kind: LibraryKind.album,
              title: 'Album $i',
              subtitle: 'Artist $i',
              expandable: true,
            ),
        ],
      ),
      const LibraryShelf(
        title: 'Short Strip',
        items: [
          LibraryItem(
            id: 'short-0',
            kind: LibraryKind.album,
            title: 'Single Pick',
            subtitle: 'Solo',
            expandable: true,
          ),
        ],
      ),
    ];
    c.musicLibrary.source.value = _FakeLibrarySource(shelves);
    c.musicLibrary.shownPages['ma:discover'] = shelves;

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    var customTouchSlop = kTouchSlop;
    late StateSetter setSlop;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          setSlop = setState;
          return MaterialApp(
            theme: buildTheme(Brightness.dark),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: appSupportedLocales,
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  gestureSettings: DeviceGestureSettings(
                    touchSlop: customTouchSlop,
                  ),
                ),
                child: child!,
              );
            },
            home: Scaffold(
              body: CompassGestureLayer(
                controller: compass,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MusicLibraryOverlay(container: c),
                    CompassStageView(controller: compass),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pump();

    await compass.show(const CompassSlot(CompassArm.left, 0));
    await tester.pump();
    await tester.pump();
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));
    expect(c.musicLibrary.visible.value, isTrue);

    final albumCard = find.text('Album 1');
    expect(albumCard, findsOneWidget);
    final shelfCenter = tester.getCenter(albumCard);
    final shelfScrollable = tester.state<ScrollableState>(
      find.ancestor(of: albumCard, matching: find.byType(Scrollable)).first,
    );

    var stageTriggered = false;
    void watchStage() {
      if (compass.stage.value != null) stageTriggered = true;
    }

    compass.stage.addListener(watchStage);

    // 1. Brisk 60Hz flick right-to-left (-260px in 100ms) scrolls the shelf
    // without triggering Compass navigation back to center.
    await tester.timedDragFrom(
      shelfCenter,
      const Offset(-260, 0),
      const Duration(milliseconds: 100),
      frequency: 60,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(stageTriggered, isFalse);
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));
    expect(c.musicLibrary.visible.value, isTrue);
    expect(shelfScrollable.position.pixels, greaterThan(100));

    // 2. Dragging back left-to-right past pixels == 0 clamps at the left edge
    // without bouncing or leaving Music Library.
    shelfScrollable.position.jumpTo(0);
    await tester.pump();
    await tester.timedDragFrom(
      Offset(260, shelfCenter.dy),
      const Offset(280, 0),
      const Duration(milliseconds: 180),
      frequency: 60,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(stageTriggered, isFalse);
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));

    // 3. Even if the device reports a higher touchSlop (26dp > 24dp), flicking
    // the horizontal artwork strip still scrolls the strip instead of Compass.
    setSlop(() => customTouchSlop = 26);
    await tester.pump();
    await tester.timedDragFrom(
      Offset(500, shelfCenter.dy),
      const Offset(-280, 0),
      const Duration(milliseconds: 100),
      frequency: 60,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(stageTriggered, isFalse);
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));
    expect(shelfScrollable.position.pixels, greaterThan(100));

    setSlop(() => customTouchSlop = kTouchSlop);
    await tester.pump();

    // 4. Swiping horizontally on a non-overflowing shelf ("Short Strip") or
    // header area still moves Compass back to center.
    await tester.ensureVisible(find.text('Single Pick'));
    await tester.pump();
    final shortCard = tester.getCenter(find.text('Single Pick'));
    await tester.timedDragFrom(
      Offset(500, shortCard.dy),
      const Offset(-320, 0),
      const Duration(milliseconds: 120),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(stageTriggered, isTrue);
    expect(compass.current.value, CompassSlot.center);

    compass.stage.removeListener(watchStage);
    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Music Library player bar sliders claim touches under Compass', (
    tester,
  ) async {
    // Roomy tablet resolution (1200x800) shows both seek and volume sliders.
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.media.sendspin.ma_url': 'http://ma.local:8095',
      'ks.media.sendspin.ma_token': 'token',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'left': [
          {'kind': 'music_library'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final shelves = [
      const LibraryShelf(
        title: 'Picks',
        items: [
          LibraryItem(
            id: 'a1',
            kind: LibraryKind.album,
            title: 'Blue Train',
            expandable: true,
          ),
        ],
      ),
    ];
    c.musicLibrary.source.value = _FakeLibrarySource(shelves);
    c.musicLibrary.shownPages['ma:discover'] = shelves;
    c.sendspin.nowPlaying.value = {
      'title': 'Blue Train',
      'artist': 'John Coltrane',
      'playing': true,
      'durationMs': 180000,
      'positionMs': 30000,
      'volume': 40,
      'supportedCommands': ['play', 'pause', 'seek', 'volume'],
    };

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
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
                MusicLibraryOverlay(container: c),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await compass.show(const CompassSlot(CompassArm.left, 0));
    await tester.pump();
    await tester.pump();

    final sliders = find.byType(Slider);
    expect(sliders, findsWidgets);

    var stageTriggered = false;
    void watchStage() {
      if (compass.stage.value != null) stageTriggered = true;
    }

    compass.stage.addListener(watchStage);

    for (var i = 0; i < sliders.evaluate().length; i++) {
      final center = tester.getCenter(sliders.at(i));
      await tester.timedDragFrom(
        center,
        const Offset(-80, 0),
        const Duration(milliseconds: 100),
        frequency: 60,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(stageTriggered, isFalse);
      expect(compass.current.value, const CompassSlot(CompassArm.left, 0));
    }

    compass.stage.removeListener(watchStage);
    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a dashboard card that scrolls keeps pulls past its top and '
      'bottom from Compass while it has something to scroll', (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'up': [
          {'kind': 'calendar'},
        ],
        'down': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    final rows = ValueNotifier(50);
    addTearDown(rows.dispose);
    final scrollCtrl = ScrollController();
    addTearDown(scrollCtrl.dispose);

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
                ValueListenableBuilder(
                  valueListenable: rows,
                  builder: (_, count, _) => CompassKeepsScroll(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      itemCount: count,
                      itemExtent: 60,
                      itemBuilder: (_, i) => Text('Row $i'),
                    ),
                  ),
                ),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Future<void> pull(double from, double by) async {
      await tester.timedDragFrom(
        Offset(480, from),
        Offset(0, by),
        const Duration(milliseconds: 110),
        frequency: 60,
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
    }

    await pull(200, 360);
    expect(compass.current.value, CompassSlot.center);
    scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
    await tester.pump();
    await pull(600, -360);
    expect(compass.current.value, CompassSlot.center);

    // Cards that all fit leave the swipe to Compass.
    rows.value = 2;
    await tester.pump();
    await pull(200, 360);
    expect(compass.current.value, const CompassSlot(CompassArm.up, 0));

    await tester.pumpWidget(const SizedBox());
    compass.dispose();
    disposed = true;
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('vertical ListView keeps brisk mid-list flicks while still '
      'handing off top and bottom edge pulls to Compass', (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'up': [
          {'kind': 'calendar'},
        ],
        'down': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    final scrollCtrl = ScrollController();
    addTearDown(scrollCtrl.dispose);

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
                ListView.builder(
                  controller: scrollCtrl,
                  itemCount: 50,
                  itemExtent: 60,
                  itemBuilder: (_, i) => Text('Row $i'),
                ),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 1. At top (pixels == 0), brisk flick up (scrolling down into the list)
    // stays in the list instead of triggering CompassMove.down.
    await tester.timedDragFrom(
      const Offset(480, 500),
      const Offset(0, -320),
      const Duration(milliseconds: 90),
      frequency: 60,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);
    expect(scrollCtrl.offset, greaterThan(200));

    // 2. In the middle of the list, brisk flick down (scrolling back up)
    // stays in the list instead of triggering CompassMove.up.
    scrollCtrl.jumpTo(900);
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(480, 300),
      const Offset(0, 320),
      const Duration(milliseconds: 90),
      frequency: 60,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);
    expect(scrollCtrl.offset, lessThan(800));

    // 3. Back at top (pixels == 0), pulling down moves Compass to up[0].
    scrollCtrl.jumpTo(0);
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(480, 200),
      const Offset(0, 360),
      const Duration(milliseconds: 110),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.up, 0));

    // 4. Return to center, jump to bottom, and pull up to reach down[0].
    await compass.show(CompassSlot.center);
    scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(480, 600),
      const Offset(0, -360),
      const Duration(milliseconds: 110),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.down, 0));

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('WebView live hint upgrade cancels an uncommitted Compass swipe '
      'and markNativeViewTouch survives pointer-down reset', (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.ha.url': 'http://ha.local:8123',
      'ks.browser.start_url': 'http://ha.local:8123/lovelace/0',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'dashboard', 'path': ''},
        'right': [
          {'kind': 'calendar'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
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
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) => compass.markNativeViewTouch(),
                  child: const ColoredBox(color: Color(0xFF111111)),
                ),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Start a touch on the dashboard: child Listener marks native touch first,
    // then CompassGestureLayer._onDown runs without wiping that timestamp.
    final downAt = DateTime.now();
    final finger = await tester.startGesture(const Offset(700, 400));
    expect(compass.expectsPageHintSince(downAt), isTrue);

    // Initial touchstart probe saw an unlabelled custom card (h: false), then
    // the finger crossed 24px and started an uncommitted Compass stage.
    compass.pageTouched({'h': false, 'v': false, 'top': true, 'bottom': true});
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(compass.stage.value, isNotNull);

    // On touchmove the custom slider called preventDefault() / pointer capture
    // and upgraded the hint to h: true: Compass cancels immediately and keeps
    // the dashboard in place even when the finger continues dragging across.
    compass.pageTouched({'h': true, 'v': true, 'top': true, 'bottom': true});
    await finger.moveBy(const Offset(-450, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await finger.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.stage.value, isNull);
    expect(compass.current.value, CompassSlot.center);

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Screen edges mode leaves interior Music Library drags alone, '
      'always navigates on inward edge pulls, respects nav.compass_edge_width '
      'and supports two-finger parallel swipes while ignoring pinch gestures', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(787, 393);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.media.sendspin.ma_url': 'http://ma.local:8095',
      'ks.media.sendspin.ma_token': 'token',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'left': [
          {'kind': 'calendar'},
        ],
        'right': [
          {'kind': 'music_library'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);
    expect(c.settings.get(defs.navCompassTrigger), 'edges');
    expect(c.settings.get(defs.navCompassEdgeWidth), 96);
    expect(
      defs.navCompassEdgeWidth.defaultValue,
      (defs.navCompassEdgeWidth.min! + defs.navCompassEdgeWidth.max!) / 2,
    );

    final shelves = [
      LibraryShelf(
        title: 'Discover Strip',
        items: [
          for (var i = 0; i < 16; i++)
            LibraryItem(
              id: 'album-$i',
              kind: LibraryKind.album,
              title: 'Album $i',
              subtitle: 'Artist $i',
              expandable: true,
            ),
        ],
      ),
    ];
    c.musicLibrary.source.value = _FakeLibrarySource(shelves);
    c.musicLibrary.shownPages['ma:discover'] = shelves;

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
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
                MusicLibraryOverlay(container: c),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Open Music Library on right[0]; pulling inward from the left edge
    // (CompassMove.left) returns to center.
    await compass.show(const CompassSlot(CompassArm.right, 0));
    await tester.pump();
    await tester.pump();
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    final albumCard = find.text('Album 1');
    expect(albumCard, findsOneWidget);
    final shelfY = tester.getCenter(albumCard).dy;

    // 1. Interior one-finger drag right across the overflowing shelf does not
    // move Compass (starts at x = 140, outside the 96px left edge).
    await tester.timedDragFrom(
      Offset(140, shelfY),
      const Offset(420, 0),
      const Duration(milliseconds: 140),
      frequency: 60,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 2. Outward drag starting inside the left edge (x = 18 dragging left)
    // scrolls the shelf instead of triggering Compass.
    await tester.timedDragFrom(
      Offset(18, shelfY),
      const Offset(-260, 0),
      const Duration(milliseconds: 110),
      frequency: 60,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 3. Inward pull from the left edge (x = 14 dragging right directly over
    // the overflowing artwork shelf) unconditionally returns to center.
    await tester.timedDragFrom(
      Offset(14, shelfY),
      const Offset(360, 0),
      const Duration(milliseconds: 120),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);

    // 4. Starting at x = 124 is outside the 96px default, then widening Edge
    // swipe width to 148px for a recessed wall mount lets x = 124 pull left[0].
    await tester.timedDragFrom(
      const Offset(124, 200),
      const Offset(360, 0),
      const Duration(milliseconds: 120),
      frequency: 60,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);

    await c.settings.setFromJson(defs.navCompassEdgeWidth.key, 148);
    await tester.timedDragFrom(
      const Offset(124, 200),
      const Offset(360, 0),
      const Duration(milliseconds: 120),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));

    // 5. Return to Music Library (right[0]): a two-finger pinch/spread in the
    // center of the screen is ignored, while a two-finger parallel swipe right
    // anywhere on screen navigates back to center cleanly (even when one
    // finger lifts slightly before the other).
    await compass.show(const CompassSlot(CompassArm.right, 0));
    await tester.pump();
    await tester.pump();

    final pinchA = await tester.startGesture(const Offset(340, 200));
    final pinchB = await tester.startGesture(const Offset(440, 200));
    for (var i = 0; i < 6; i++) {
      await pinchA.moveBy(const Offset(-16, 0));
      await pinchB.moveBy(const Offset(24, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNull);
    await pinchA.up();
    await pinchB.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // Resting one finger while dragging a second finger is also ignored.
    final anchor = await tester.startGesture(const Offset(220, 200));
    final slider = await tester.startGesture(const Offset(420, 200));
    for (var i = 0; i < 6; i++) {
      await slider.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNull);
    await anchor.up();
    await slider.up();
    await tester.pump(const Duration(milliseconds: 40));

    // Two-finger parallel swipe right from the middle of Music Library, with
    // staggered finger release.
    final f1 = await tester.startGesture(Offset(320, shelfY - 18));
    final f2 = await tester.startGesture(Offset(360, shelfY + 18));
    for (var i = 0; i < 8; i++) {
      await f1.moveBy(const Offset(45, 1));
      await f2.moveBy(const Offset(45, -1));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNotNull);
    await f1.up();
    await f2.moveBy(const Offset(10, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await f2.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);

    // 6. Disabling Enable two-finger swipe turns off two-finger navigation
    // while keeping one-finger edge pulls active.
    await compass.show(const CompassSlot(CompassArm.right, 0));
    await c.settings.setFromJson(defs.navCompassTwoFinger.key, false);
    await tester.pump();

    final off1 = await tester.startGesture(Offset(320, shelfY - 18));
    final off2 = await tester.startGesture(Offset(360, shelfY + 18));
    for (var i = 0; i < 8; i++) {
      await off1.moveBy(const Offset(45, 0));
      await off2.moveBy(const Offset(45, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNull);
    await off1.up();
    await off2.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 7. Setting Swipe trigger to Two-finger swipe only ignores one-finger
    // inward edge pulls completely and activates two-finger swipes even when
    // nav.compass_two_finger was previously toggled off.
    await c.settings.setFromJson(defs.navCompassTrigger.key, 'two_finger');
    await tester.pump();

    await tester.timedDragFrom(
      Offset(14, shelfY),
      const Offset(360, 0),
      const Duration(milliseconds: 120),
      frequency: 60,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    final only1 = await tester.startGesture(Offset(320, shelfY - 18));
    final only2 = await tester.startGesture(Offset(360, shelfY + 18));
    for (var i = 0; i < 8; i++) {
      await only1.moveBy(const Offset(45, 0));
      await only2.moveBy(const Offset(45, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNotNull);
    await only1.up();
    await only2.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, CompassSlot.center);

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Native Dashboard Heading cards and empty areas swipe reliably '
      'in Anywhere mode, and inward edge swipes bypass claimed cards and page '
      'hints in Screen edges mode', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    final tallDashboard = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'home-small',
      'path': 'home-small',
      'title': 'Home Small',
      'views': [
        {
          'path': 'main',
          'title': 'Main',
          'sections': [
            {
              'cards': [
                {'type': 'heading', 'heading': 'Control Climatico'},
                for (var i = 0; i < 22; i++)
                  {'type': 'heading', 'heading': 'Row Heading $i'},
              ],
            },
            {
              'cards': [
                {'type': 'heading', 'heading': 'Media Column'},
              ],
            },
          ],
        },
      ],
    });

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'home-small'},
        'right': [
          {'kind': 'calendar'},
        ],
        'left': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'home-small': tallDashboard};
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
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
                NativeDashboardOverlay(container: c),
                // Simulate a CompassClaimTouches card placed right against the
                // left bezel so Screen edges mode can prove bezel pulls still
                // work over claimed cards.
                const Positioned(
                  left: 0,
                  top: 340,
                  width: 120,
                  height: 120,
                  child: CompassClaimTouches(
                    child: ColoredBox(color: Color(0x01000000)),
                  ),
                ),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 1. In Anywhere mode, swiping horizontally over a non-tappable Heading
    // card inside a vertically scrollable column (even with slight vertical
    // drift that scrolls SingleChildScrollView by a few pixels) reliably
    // triggers Compass horizontal navigation.
    final headingPos = tester.getCenter(find.text('Control Climatico'));
    await tester.timedDragFrom(
      headingPos,
      const Offset(-460, -14),
      const Duration(milliseconds: 140),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 2. Return to center and swipe horizontally from empty background space
    // below the second column's card: triggers Compass cleanly.
    await compass.show(CompassSlot.center);
    await tester.pump();
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(850, 620),
      const Offset(-460, -12),
      const Duration(milliseconds: 140),
      frequency: 60,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 3. Switch to Screen edges mode: pulling inward from the left bezel
    // directly over a CompassClaimTouches widget (and even if a page hint
    // tries to claim h: true mid-drag) unconditionally navigates to left[0].
    await compass.show(CompassSlot.center);
    await c.settings.setFromJson(defs.navCompassTrigger.key, 'edges');
    await tester.pump();

    final edgeFinger = await tester.startGesture(const Offset(12, 400));
    for (var i = 0; i < 4; i++) {
      await edgeFinger.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(compass.stage.value, isNotNull);
    compass.pageTouched({'h': true, 'v': true, 'top': true, 'bottom': true});
    for (var i = 0; i < 8; i++) {
      await edgeFinger.moveBy(const Offset(45, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await edgeFinger.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.left, 0));

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
