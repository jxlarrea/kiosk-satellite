import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/voice_timers/voice_timer_manager.dart';
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/music_library_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/timers_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubQueueApi extends MusicAssistantApi {
  _StubQueueApi() : super(baseUrl: 'ma.local', token: 't');

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async => MusicAssistantResult.success(null, const {});
}

class _StubLibrarySource extends LibrarySource {
  static const _album = LibraryItem(
    id: 'library://album/1',
    kind: LibraryKind.album,
    title: 'Glass Harbor',
    subtitle: 'Juniper Lane',
    expandable: true,
    raw: {'year': 2024},
  );

  @override
  String get key => 'ma';

  @override
  bool get hasDiscover => true;

  @override
  List<LibraryCategory> get categories => const [
    LibraryCategory('albums', LibraryKind.album),
  ];

  @override
  Future<List<LibraryShelf>> discover() async => const [
    LibraryShelf(key: 'recent', items: [_album]),
  ];

  @override
  Future<LibraryDetail> open(LibraryItem item) async => const LibraryDetail(
    item: _album,
    year: 2024,
    tracks: [
      LibraryItem(
        id: 't1',
        kind: LibraryKind.track,
        title: 'Harbor Song',
        subtitle: 'Juniper Lane',
        durationMs: 180000,
      ),
    ],
  );

  @override
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    required String pick,
    LibraryItem? within,
  }) async => null;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel = MethodChannel('kiosk_satellite/background');
  const lockChannel = MethodChannel('kiosk_satellite/kiosk_lock');
  const freezeChannel = MethodChannel('kiosk_satellite/webview_freeze');

  setUpAll(() async {
    await UiStrings.ensureInitialized();
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  group('Camera views opened over a screensaver with Music Library in Compass', () {
    const right = CompassSlot(CompassArm.right);

    void runWithCompass({
      required Map<String, Object?> layout,
      required void Function(
        FakeAsync async,
        AppContainer c,
        CompassController compass,
        String viewId,
      )
      body,
    }) {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({
          'ks.ha.url': '',
          'ks.ha.token': '',
          'ks.screensaver.mode': 'clock',
          'ks.sendspin.fullscreen': true,
          'ks.sendspin.fullscreen_on_play': false,
        });
        final c = AppContainer();
        c.device.appVersion = 'test';
        for (final name in [
          'screenOn',
          'bringToFront',
          'hideOverlayPage',
          'keepScreenAwake',
          'setBrightness',
        ]) {
          c.commands.register(
            Command(
              name: name,
              description: 'stub',
              handler: (_) async => const CommandResult.ok(),
            ),
          );
        }
        c.commands
          ..register(
            Command(
              name: 'isScreenOn',
              description: 'stub',
              handler: (_) async => const CommandResult.ok(true),
            ),
          )
          ..register(
            Command(
              name: 'openMusicLibrary',
              description: 'stub',
              handler: (_) async {
                await c.commands.execute('stopScreensaver', const {});
                c.musicLibrary.visible.value = true;
                return const CommandResult.ok();
              },
            ),
          )
          ..register(
            Command(
              name: 'hideMusicLibrary',
              description: 'stub',
              handler: (_) async {
                c.musicLibrary.visible.value = false;
                return const CommandResult.ok();
              },
            ),
          )
          ..register(
            Command(
              name: 'showNowPlaying',
              description: 'stub',
              handler: (_) async => c.commands.execute('startScreensaver', {
                'nowPlaying': true,
              }),
            ),
          )
          ..register(
            Command(
              name: 'hideNowPlaying',
              description: 'stub',
              handler: (_) async {
                await c.screensaver.stop();
                return const CommandResult.ok();
              },
            ),
          );

        late CompassController compass;
        late String viewId;
        () async {
          await c.settings.init();
          await c.screensaver.init();
          await c.camera.init();
          c.camera.behindAnotherApp = () async => false;
          final src = await c.commands.execute('cameraPutSource', {
            'name': 'Front Door',
            'kind': 'whep',
            'whepUrl': 'http://192.168.1.10:1984/api/webrtc?src=front',
          });
          final camId = '${(src.data as Map)['id']}';
          final putView = await c.commands.execute('cameraPutView', {
            'name': 'Entry',
            'cameraIds': [camId],
          });
          viewId = '${(putView.data as Map)['id']}';
          await c.settings.setFromJson(
            defs.navCompassLayout.key,
            jsonEncode(layout),
          );
          await c.settings.setFromJson(defs.navCompassReturnMinutes.key, 1);
          compass = CompassController(c)..start();
          compass.behindAnotherApp = () async => false;
        }();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));

        body(async, c, compass, viewId);

        compass.dispose();
        c.camera.dispose();
        c.screensaver.dispose();
        c.settings.dispose();
        c.bus.dispose();
        c.log.dispose();
        async.flushMicrotasks();
      });
    }

    test('showCameraView stays open when dismissing Now Playing over Music Library', () {
      runWithCompass(
        layout: {
          'center': {'kind': 'music_library'},
          'right': [
            {'kind': 'now_playing'},
          ],
        },
        body: (async, c, compass, viewId) {
          expect(c.musicLibrary.visible.value, isTrue);
          expect(compass.current.value, CompassSlot.center);

          // Track plays and Now Playing takes over as the screensaver while
          // Music Library waits underneath.
          c.bus.publish(
            const SendspinNowPlayingChanged(active: true, playing: true),
          );
          async.flushMicrotasks();
          c.screensaver.start();
          async.elapse(const Duration(seconds: 1));
          expect(c.screensaver.nowPlayingShown, isTrue);
          expect(compass.current.value, right);
          expect(c.musicLibrary.visible.value, isTrue);

          // Remote Admin or Home Assistant opens a camera view over Now Playing.
          c.commands.execute('showCameraView', {'viewId': viewId});
          async.elapse(const Duration(seconds: 2));

          expect(c.screensaver.isActive, isFalse);
          expect(c.camera.activeViewId.value, viewId);
          expect(compass.current.value, CompassSlot.center);
          expect(c.musicLibrary.visible.value, isTrue);
        },
      );
    });

    test('showCameraView stays open when Return to center came due under a screensaver', () {
      runWithCompass(
        layout: {
          'center': {'kind': 'dashboard', 'path': ''},
          'right': [
            {'kind': 'music_library'},
          ],
        },
        body: (async, c, compass, viewId) {
          compass.show(right);
          async.elapse(const Duration(seconds: 1));
          expect(compass.current.value, right);
          expect(c.musicLibrary.visible.value, isTrue);

          // Screensaver starts and runs past nav.compass_return_minutes (1 min).
          c.screensaver.start();
          async.elapse(const Duration(minutes: 2));
          expect(c.screensaver.isActive, isTrue);

          // Opening a camera view wakes the screensaver without Return to
          // center closing the camera view.
          c.commands.execute('showCameraView', {'viewId': viewId});
          async.elapse(const Duration(seconds: 2));

          expect(c.screensaver.isActive, isFalse);
          expect(c.camera.activeViewId.value, viewId);
          expect(compass.current.value, CompassSlot.center);
          expect(c.musicLibrary.visible.value, isFalse);
        },
      );
    });

    test('showCameraView stays open when Return to center targets a Now Playing center', () {
      runWithCompass(
        layout: {
          'center': {'kind': 'now_playing'},
          'right': [
            {'kind': 'music_library'},
          ],
        },
        body: (async, c, compass, viewId) {
          c.bus.publish(
            const SendspinNowPlayingChanged(active: true, playing: true),
          );
          async.flushMicrotasks();
          compass.show(right);
          async.elapse(const Duration(seconds: 1));
          expect(compass.current.value, right);
          expect(c.musicLibrary.visible.value, isTrue);

          // Force a non-Now-Playing clock screensaver by stopping playback first.
          c.bus.publish(
            const SendspinNowPlayingChanged(active: false, playing: false),
          );
          async.flushMicrotasks();
          c.screensaver.start();
          async.elapse(const Duration(minutes: 2));
          expect(c.screensaver.isActive, isTrue);

          c.commands.execute('showCameraView', {'viewId': viewId});
          async.elapse(const Duration(seconds: 2));

          expect(c.screensaver.isActive, isFalse);
          expect(c.camera.activeViewId.value, viewId);
          expect(c.musicLibrary.visible.value, isFalse);
        },
      );
    });
  });

  testWidgets(
    'shared full-screen timers show over Music Library in Compass and Back uncovers the library intact',
    (tester) async {
      VoiceTimerManager.nearEnabled = false;
      tester.view.physicalSize = const Size(960, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'ks.sendspin.ma_url': 'ma.local:8095',
        'ks.sendspin.ma_token': 'secret',
        'ks.sendspin.client_id': 'tablet',
        'ks.timers.enabled': true,
        'ks.timers.display': 'view',
        'ks.timers.show_on_start': true,
        'ks.nav.compass_layout': jsonEncode({
          'center': {'kind': 'music_library'},
          'right': [
            {'kind': 'now_playing'},
          ],
        }),
      });

      final container = AppContainer();
      await container.settings.init();
      container.device.appVersion = 'test';
      container.jsApi = JsApiManager(
        container.bus,
        container.commands,
        container.log,
        container.device.appVersion,
      );
      for (final name in [
        'screenOn',
        'bringToFront',
        'stopScreensaver',
        'holdScreensaver',
        'voiceChime',
        'voiceStopSpeech',
        'voiceSpeakerDone',
      ]) {
        container.commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (_) async => const CommandResult.ok(),
          ),
        );
      }
      container.musicLibrary.sourceFactory = (_) => _StubLibrarySource();
      container.sendspin.apiFactory = ({required baseUrl, required token}) =>
          _StubQueueApi();
      await container.musicLibrary.init();
      await container.voiceTimers.init();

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
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        freezeChannel,
        (_) async => 1,
      );
      addTearDown(() async {
        container.voiceTimers.setShared(
          'kitchen',
          name: 'Kitchen',
          timers: const [],
          alerts: const [],
        );
        await tester.pumpWidget(const SizedBox.shrink());
        if (!activityAttached.isCompleted) activityAttached.complete(true);
        await tester.pump(const Duration(seconds: 3));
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
        await container.voiceTimers.dispose();
        await container.musicLibrary.dispose();
        await container.settings.dispose();
        await container.bus.dispose();
        await container.log.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          navigatorObservers: [kioskRouteObserver],
          home: KioskScreen(container: container, showMenuHint: false),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // Music Library is the Compass center and shows its shelf.
      expect(container.musicLibrary.visible.value, isTrue);
      expect(container.musicLibrary.compassView.value, isTrue);
      expect(find.text('Glass Harbor').hitTestable(), findsOneWidget);

      // Open an album so MusicLibraryScreen has internal back navigation state.
      await tester.tap(find.text('Glass Harbor'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Harbor Song').hitTestable(), findsOneWidget);

      // Another kiosk shares a running timer. Timers is not in the Compass layout.
      final now = DateTime.now().millisecondsSinceEpoch;
      container.voiceTimers.setShared(
        'kitchen',
        name: 'Kitchen',
        timers: [
          VoiceTimer(
            id: 'pasta',
            name: 'Pasta',
            totalSeconds: 300,
            startedAt: now,
            active: true,
            duration: 300,
          ),
        ],
        alerts: const [],
      );
      await tester.pump(const Duration(milliseconds: 400));

      // TimersOverlay is visible and hit-testable on top while MusicLibraryOverlay
      // steps offstage without closing or losing its opened album.
      expect(container.voiceTimers.visible.value, isTrue);
      expect(container.musicLibrary.visible.value, isTrue);
      expect(find.byType(TimersOverlay), findsOneWidget);
      expect(find.text('Pasta').hitTestable(), findsOneWidget);
      expect(find.text('Kitchen').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('timers-close')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byType(MusicLibraryScreen), findsNothing);
      expect(
        find.byType(MusicLibraryScreen, skipOffstage: false),
        findsOneWidget,
      );

      // Pressing Back closes TimersOverlay first without popping the album
      // inside Music Library or closing Music Library itself.
      container.bus.publish(const KioskBackPressed());
      await tester.pump(const Duration(milliseconds: 100));
      expect(container.voiceTimers.visible.value, isFalse);
      expect(container.musicLibrary.visible.value, isTrue);
      expect(find.text('Harbor Song').hitTestable(), findsOneWidget);
    },
  );
}
