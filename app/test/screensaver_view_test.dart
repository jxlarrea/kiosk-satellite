import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/browser/viewport_zoom_script.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screensaver's overlay announcements (ScreensaverViewChanged): the
/// browser's rendering freeze keys off them, and Dim must read as
/// "dashboard uncovered" or the freeze blanks the screen (issue #82).
/// Registry commands (setBrightness, keepScreenAwake, ...) are absent here
/// and fail soft, which is all these tests need.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late ScreensaverManager saver;
  late SettingsManager settings;
  late List<String?> views;

  Future<void> build(
    String mode, {
    Map<String, Object> extra = const {},
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.mode': mode,
      ...extra,
    });
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    saver = ScreensaverManager(bus, commands, log, settings);
    views = [];
    bus.on<ScreensaverViewChanged>().listen((e) => views.add(e.view));
  }

  test('dim runs with no overlay: the dashboard stays the display', () async {
    await build('dim');
    await saver.start();
    await pumpEventQueue();
    expect(saver.activeView.value, isNull);
    expect(views, [null]);
  });

  test('black covers the dashboard and uncovers it on stop', () async {
    await build('black');
    await saver.start();
    await pumpEventQueue();
    expect(saver.activeView.value, 'black');
    expect(views, ['black']);
    await saver.stop();
    await pumpEventQueue();
    expect(saver.activeView.value, isNull);
    expect(views, ['black', null]);
  });

  test('a content mode announces its own view', () async {
    await build('clock');
    await saver.start();
    await pumpEventQueue();
    expect(views, ['clock']);
  });

  // The Immich screensaver claims both bottom corners while a pair of
  // portrait photos shares the screen, so the corner widgets there stand
  // down instead of landing on the two metadata panels.
  test('claimed corners start empty and are released on stop', () async {
    await build('immich');
    expect(saver.claimedCorners.value, isEmpty);
    await saver.start();
    saver.claimedCorners.value = const {'bottom_left', 'bottom_right'};
    await saver.stop();
    await pumpEventQueue();
    expect(saver.claimedCorners.value, isEmpty);
  });

  // The website screensaver's double-tap option (discussion #248): single
  // taps fall through to the page, only a second tap inside the window
  // dismisses. The chain lives in the manager because one physical tap
  // reports twice — the kiosk screen's raw pointer Listener and the
  // WebView's JS bridge both land in notifyActivity — and the two paths
  // must share one count.
  group('slide navigation', () {
    test('no slideshow up: the buttons are a no-op', () async {
      await build('clock');
      await saver.start();
      await pumpEventQueue();
      expect(await saver.stepSlide(1), isFalse);
      expect(await saver.stepSlide(-1), isFalse);
    });

    test('a mounted slideshow is stepped, forward and back', () async {
      await build('local');
      await saver.start();
      await pumpEventQueue();
      final steps = <int>[];
      Future<void> navigator(int direction) async => steps.add(direction);
      saver.attachSlides(navigator);
      expect(await saver.stepSlide(1), isTrue);
      expect(await saver.stepSlide(-1), isTrue);
      expect(await saver.stepSlide(0), isFalse);
      expect(steps, [1, -1]);
    });

    test('the registry commands answer whether anything stepped', () async {
      await build('local');
      // The commands register in init(), which the other cases skip.
      await saver.init();
      await saver.start();
      await pumpEventQueue();
      final commands = saver.commands;
      expect(
        (await commands.execute('nextScreensaverSlide', const {})).data,
        isFalse,
      );
      final steps = <int>[];
      saver.attachSlides((d) async => steps.add(d));
      expect(
        (await commands.execute('nextScreensaverSlide', const {})).data,
        isTrue,
      );
      expect(
        (await commands.execute('previousScreensaverSlide', const {})).data,
        isTrue,
      );
      expect(steps, [1, -1]);
    });

    test('an unmounted slideshow stands down, and stop clears it', () async {
      await build('local');
      await saver.start();
      await pumpEventQueue();
      final steps = <int>[];
      Future<void> mine(int direction) async => steps.add(direction);
      Future<void> other(int direction) async => steps.add(direction * 10);
      saver.attachSlides(mine);
      // Detaching someone else's navigator leaves the live one in place.
      saver.detachSlides(other);
      expect(await saver.stepSlide(1), isTrue);
      saver.detachSlides(mine);
      expect(await saver.stepSlide(1), isFalse);
      expect(steps, [1]);

      saver.attachSlides(mine);
      await saver.stop();
      await pumpEventQueue();
      expect(await saver.stepSlide(1), isFalse);
      // Between screensavers nothing steps even with a stale navigator.
      saver.attachSlides(mine);
      expect(await saver.stepSlide(1), isFalse);
      expect(steps, [1]);
    });
  });

  group('double tap to dismiss', () {
    var now = DateTime(2026, 8, 19, 12);

    Future<void> buildDoubleTap() async {
      await build(
        'website',
        extra: {'ks.screensaver.website_double_tap': true},
      );
      now = DateTime(2026, 8, 19, 12);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      expect(saver.activeView.value, 'website');
    }

    test('a single tap leaves the screensaver up', () async {
      await buildDoubleTap();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'website');
    });

    test('a second tap inside the window dismisses', () async {
      await buildDoubleTap();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the JS bridge echo of a tap does not count', () async {
      // The WebView reports the same physical taps the raw Listener
      // already delivered, under its own source name; counting both
      // would turn every single tap into a double.
      await buildDoubleTap();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 200));
      saver.notifyActivity('touch_page');
      await pumpEventQueue();
      expect(saver.activeView.value, 'website');
    });

    test('a second finger landing at once is not a second tap', () async {
      // A pinch is two pointer downs a few milliseconds apart; the
      // debounce keeps it from reading as a double tap.
      await buildDoubleTap();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 40));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'website');
      // The chain the first finger opened still completes normally.
      now = now.add(const Duration(milliseconds: 260));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the bridge alone still dismisses when the gate is off', () async {
      await build('website');
      await saver.start();
      await pumpEventQueue();
      saver.notifyActivity('touch_page');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('a slow second tap starts a new chain instead', () async {
      await buildDoubleTap();
      saver.notifyActivity('touch');
      now = now.add(const Duration(seconds: 2));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'website');
      // ...which a prompt follow-up completes.
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('motion and voice still dismiss on the first report', () async {
      await buildDoubleTap();
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('other modes keep single-tap dismissal', () async {
      await build('black', extra: {'ks.screensaver.website_double_tap': true});
      await saver.start();
      await pumpEventQueue();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the toggle lives in the Website group, off by default', () {
      // Schema-driven surfaces (device, remote, search) all render from
      // the definition, so the gating is the feature's whole visibility.
      expect(defs.screensaverWebsiteDoubleTap.defaultValue, isFalse);
      expect(defs.screensaverWebsiteDoubleTap.section, 'Website screensaver');
      expect(defs.screensaverWebsiteDoubleTap.dependsOn, 'screensaver.mode');
      expect(defs.screensaverWebsiteDoubleTap.dependsOnValue, 'website');
    });

    // The Home Assistant Dashboard mode's own toggle (discussion #1069):
    // single taps reach the dashboard's cards, a double tap dismisses.
    Future<void> buildDashboard(Map<String, Object> extra) async {
      await build('dashboard', extra: extra);
      now = DateTime(2026, 10, 21, 12);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      expect(saver.activeView.value, 'dashboard');
    }

    test('the dashboard takes two taps with its toggle on', () async {
      await buildDashboard({'ks.screensaver.dashboard_double_tap': true});
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'dashboard');
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the dashboard keeps single-tap dismissal by default', () async {
      // The Website toggle is not the dashboard's.
      await buildDashboard({'ks.screensaver.website_double_tap': true});
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    // The Immich toggle (issue #1692): a photo frame that should not close
    // on a stray touch. The edge zones still step the slides.
    Future<void> buildImmich(Map<String, Object> extra) async {
      await build('immich', extra: extra);
      now = DateTime(2026, 12, 3, 12);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      expect(saver.activeView.value, 'immich');
    }

    test('Immich takes two taps with its toggle on', () async {
      await buildImmich({'ks.screensaver.immich_double_tap': true});
      saver.notifyActivity('touch');
      // The tap wrapper's echo of the same finger is not a second tap.
      saver.notifyActivity('tap');
      await pumpEventQueue();
      expect(saver.activeView.value, 'immich');
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('an Immich edge tap steps without opening a chain', () async {
      await buildImmich({'ks.screensaver.immich_double_tap': true});
      saver.markSlideTouch();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 300));
      saver.markSlideTouch();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'immich');
    });

    test('Immich keeps single-tap dismissal by default', () async {
      await buildImmich({'ks.screensaver.website_double_tap': true});
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('Immich still closes on motion with its toggle on', () async {
      await buildImmich({'ks.screensaver.immich_double_tap': true});
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the Immich toggle sits beside the edge taps, off by default', () {
      expect(defs.screensaverImmichDoubleTap.defaultValue, isFalse);
      expect(defs.screensaverImmichDoubleTap.section, 'Slideshow');
      expect(
        defs.screensaverImmichDoubleTap.subpage,
        defs.screensaverImmichEdgeTaps.subpage,
      );
      expect(
        defs.screensaverImmichDoubleTap.dependsOn,
        'screensaver.immich_validated',
      );
      final keys = defs.allSettings.map((d) => d.key).toList();
      expect(
        keys.indexOf(defs.screensaverImmichDoubleTap.key),
        keys.indexOf(defs.screensaverImmichEdgeTaps.key) + 1,
      );
    });

    // A plugin renderer published with touch (issue #1282): single taps
    // reach its view and a double tap closes it. Without touch it keeps
    // the single-tap dismissal every other mode has.
    const pluginMode = 'plugin:night_light:light';
    Future<void> buildPlugin({required bool touch, bool closes = false}) async {
      await build(pluginMode);
      saver.pluginTouch = (mode) => touch && mode == pluginMode;
      saver.pluginCloses = (mode) => closes && mode == pluginMode;
      now = DateTime(2026, 11, 3, 21);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
    }

    test('a touch plugin renderer takes two taps', () async {
      await buildPlugin(touch: true);
      saver.notifyActivity('touch');
      // The tap's echo from the gesture layer is not a second tap.
      saver.notifyActivity('tap');
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    // Two quick swipes through photos are not a double tap (discussion
    // #2128).
    test('a drag opens no double tap', () async {
      await buildPlugin(touch: true);
      for (var i = 0; i < 4; i++) {
        saver.notifyActivity('touch');
        now = now.add(const Duration(milliseconds: 60));
        saver.touchDragged();
        now = now.add(const Duration(milliseconds: 190));
      }
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
      // Two taps after the swipes still close it.
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 250));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('a plugin renderer that closes itself ignores every touch', () async {
      await buildPlugin(touch: true, closes: true);
      for (var i = 0; i < 4; i++) {
        saver.notifyActivity('touch');
        saver.notifyActivity('tap');
        now = now.add(const Duration(milliseconds: 250));
      }
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
      // stopScreensaver, which the plugin calls, ends it.
      await saver.stop();
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('a plugin renderer that closes itself still closes on motion, a key '
        'and back', () async {
      for (final source in ['motion', 'key', 'close']) {
        await buildPlugin(touch: true, closes: true);
        saver.notifyActivity(source);
        await pumpEventQueue();
        expect(saver.activeView.value, isNull, reason: source);
      }
    });

    test('a ring on a plugin renderer that closes itself ignores a double '
        'tap', () async {
      await buildPlugin(touch: true, closes: true);
      saver.alarmTakeover.value = 'ringing';
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 250));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
    });

    test('the slide actions reach the plugin on screen', () async {
      await buildPlugin(touch: true);
      final steps = <(String, int)>[];
      var takes = true;
      saver.pluginStep = (id, direction) {
        steps.add((id, direction));
        return takes;
      };
      expect(await saver.stepSlide(1), isTrue);
      expect(await saver.stepSlide(-1), isTrue);
      expect(steps, [('night_light', 1), ('night_light', -1)]);
      takes = false;
      expect(await saver.stepSlide(1), isFalse);
      // Nothing to step once it is gone.
      await saver.stop();
      steps.clear();
      expect(await saver.stepSlide(1), isFalse);
      expect(steps, isEmpty);
    });

    test('the slide actions leave a mode with no slides alone', () async {
      await build('clock');
      await saver.start();
      await pumpEventQueue();
      var asked = false;
      saver.pluginStep = (_, _) => asked = true;
      expect(await saver.stepSlide(1), isFalse);
      expect(asked, isFalse);
    });

    test('a touch plugin renderer still closes on motion', () async {
      await buildPlugin(touch: true);
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('a plugin renderer without touch closes on one tap', () async {
      await buildPlugin(touch: false);
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    // A ring showing on a plugin screensaver (issue #1794): the plugin
    // draws Snooze and Stop, so the double tap stays as the way out and
    // nothing else closes it.
    test('a ring on a touch plugin renderer closes on a double tap '
        'only', () async {
      await buildPlugin(touch: true);
      saver.alarmTakeover.value = 'ringing';
      for (final source in ['motion', 'face', 'key', 'screensaver_touch']) {
        saver.notifyActivity(source);
      }
      saver.notifyActivity('touch');
      saver.notifyActivity('tap');
      await pumpEventQueue();
      expect(saver.activeView.value, pluginMode);
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
      expect(saver.alarmTakeover.value, isNull);
    });

    test('a ring on Clock still ignores every tap', () async {
      await build('clock');
      now = DateTime(2026, 11, 3, 21);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      saver.alarmTakeover.value = 'ringing';
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.activeView.value, 'clock');
    });

    test('the dashboard toggle does not reach the website', () async {
      await build(
        'website',
        extra: {'ks.screensaver.dashboard_double_tap': true},
      );
      await saver.start();
      await pumpEventQueue();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('the dashboard toggle lives in its group, off by default', () {
      expect(defs.screensaverDashboardDoubleTap.defaultValue, isFalse);
      expect(
        defs.screensaverDashboardDoubleTap.section,
        'Home Assistant Dashboard screensaver',
      );
      expect(defs.screensaverDashboardDoubleTap.dependsOn, 'screensaver.mode');
      expect(defs.screensaverDashboardDoubleTap.dependsOnValue, 'dashboard');
    });

    // The mode's own header and sidebar choice (issue #1183) swaps in on
    // this signal and goes back to HA kiosk mode once it drops.
    test('the dashboard reports itself shown until the dismissal', () async {
      await buildDashboard(const {});
      expect(saver.dashboardShowing.value, isTrue);
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.dashboardShowing.value, isFalse);
    });

    test('other modes never report the dashboard shown', () async {
      await build('website');
      await saver.start();
      await pumpEventQueue();
      expect(saver.dashboardShowing.value, isFalse);
    });

    test('the override reveals its switches only when on', () async {
      await build('dashboard');
      expect(settings.visible(defs.screensaverDashboardKiosk), isTrue);
      expect(settings.visible(defs.screensaverDashboardHideHeader), isFalse);
      expect(settings.visible(defs.screensaverDashboardHideSidebar), isFalse);
      await settings.set(defs.screensaverDashboardKiosk, true);
      expect(settings.visible(defs.screensaverDashboardHideHeader), isTrue);
      expect(settings.visible(defs.screensaverDashboardHideSidebar), isTrue);
      // The switches go with the mode, through the override's own gate.
      await settings.set(defs.screensaverMode, 'clock');
      expect(settings.visible(defs.screensaverDashboardKiosk), isFalse);
      expect(settings.visible(defs.screensaverDashboardHideHeader), isFalse);
    });
  });

  // The Website screensaver's zoom level: a page built for a monitor lands
  // a little large on a wall tablet, so the group carries the same slider
  // the Browser page has, scaling this WebView alone.
  group('edge taps', () {
    // A tap on a slideshow's edge zone steps the deck instead of waking
    // (issue #453). The zone marks the touch on the pointer's way down;
    // the kiosk screen's raw Listener reports the same touch right after,
    // and that report must not dismiss.
    var now = DateTime(2026, 9, 5, 12);

    Future<void> buildSlideshow() async {
      await build('gallery');
      now = DateTime(2026, 9, 5, 12);
      saver.clock = () => now;
      await saver.start();
      await pumpEventQueue();
      expect(saver.activeView.value, 'gallery');
    }

    test('a marked touch leaves the screensaver up', () async {
      await buildSlideshow();
      saver.markSlideTouch();
      now = now.add(const Duration(milliseconds: 20));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, 'gallery');
    });

    test('the mark expires: a later touch dismisses', () async {
      await buildSlideshow();
      saver.markSlideTouch();
      now = now.add(const Duration(milliseconds: 400));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('an unmarked touch dismisses as before', () async {
      await buildSlideshow();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('motion and keys still dismiss under a mark', () async {
      await buildSlideshow();
      saver.markSlideTouch();
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.activeView.value, isNull);
    });

    test('one switch per slideshow mode, on by default', () {
      expect(slideEdgeTapDefs.keys, [
        'media',
        'local',
        'gallery',
        'url',
        'immich',
      ]);
      for (final def in slideEdgeTapDefs.values) {
        expect(def.defaultValue, isTrue, reason: def.key);
        expect(def.category, 'Screensaver', reason: def.key);
      }
      expect(
        defs.screensaverMediaEdgeTaps.dependsOn,
        'screensaver.media_is_folder',
      );
      expect(
        defs.screensaverImmichEdgeTaps.dependsOn,
        'screensaver.immich_validated',
      );
      expect(defs.screensaverLocalEdgeTaps.dependsOnValue, 'local');
      expect(defs.screensaverGalleryEdgeTaps.dependsOnValue, 'gallery');
    });

    test('the zones show for slideshows only, folders for HA Media', () async {
      await build('gallery');
      expect(slideEdgeTapsEnabled(settings, 'gallery'), isTrue);
      expect(slideEdgeTapsEnabled(settings, 'local'), isTrue);
      expect(slideEdgeTapsEnabled(settings, 'immich'), isTrue);
      expect(slideEdgeTapsEnabled(settings, 'clock'), isFalse);
      expect(slideEdgeTapsEnabled(settings, 'camera'), isFalse);
      expect(slideEdgeTapsEnabled(settings, 'website'), isFalse);
      // A single image, video or camera has nothing to step.
      expect(slideEdgeTapsEnabled(settings, 'media'), isFalse);
      await settings.set(defs.screensaverMediaIsFolder, true);
      expect(slideEdgeTapsEnabled(settings, 'media'), isTrue);
      await settings.set(defs.screensaverGalleryEdgeTaps, false);
      expect(slideEdgeTapsEnabled(settings, 'gallery'), isFalse);
    });
  });

  group('website zoom', () {
    test('the slider lives in the Website group, 1x by default', () {
      expect(defs.screensaverWebsiteZoom.defaultValue, 1);
      expect(defs.screensaverWebsiteZoom.min, 0.5);
      expect(defs.screensaverWebsiteZoom.max, 4);
      expect(defs.screensaverWebsiteZoom.unit, 'x');
      expect(defs.screensaverWebsiteZoom.section, 'Website screensaver');
      expect(defs.screensaverWebsiteZoom.dependsOn, 'screensaver.mode');
      expect(defs.screensaverWebsiteZoom.dependsOnValue, 'website');
      // Its own key: the dashboard's zoom must not reach the screensaver,
      // a dashboard at 1.5x wants its wall page at 1x.
      expect(defs.screensaverWebsiteZoom.key, isNot(defs.browserZoom.key));
    });

    test('the script pins the viewport to the level', () {
      final js = viewportZoomJs(zoom: 0.8, pinch: false);
      expect(js, contains("'initial-scale=' + z"));
      expect(js, contains('var user = 0.8;'));
      expect(js, contains("'user-scalable=no'"));
      expect(js, contains('if (false) {'));
      // The layout width is written out, never left to extend-to-zoom: a
      // television WebView fills a missing width with 980px and pins the
      // scale near 1, so nothing below 1x took effect on the NVIDIA Shield.
      expect(js, contains("'width=' + w"));
      expect(js, contains("addEventListener('resize'"));
    });

    test('pinch to zoom relaxes the clamp a frame later', () {
      final js = viewportZoomJs(zoom: 1.5, pinch: true);
      expect(js, contains('if (true) {'));
      expect(js, contains('requestAnimationFrame'));
      expect(js, contains("'user-scalable=yes'"));
    });

    // Issue #443: at 1x the script used to leave the page's own meta in
    // place, and HA's says user-scalable=no, so pinching only worked once
    // the slider left 1x. The restore path is for 1x with pinching off.
    test('1x still rewrites the meta when pinch to zoom is on', () {
      expect(
        viewportZoomJs(zoom: 1, pinch: true),
        contains('if (user === 1 && !true) {'),
      );
      expect(
        viewportZoomJs(zoom: 1, pinch: false),
        contains('if (user === 1 && !false) {'),
      );
    });
  });

  // The Clock screensaver's Night mode (issue #391): at or below the
  // threshold the digits take the night color, and they only give it back
  // a quarter above it, so a reading hovering on the line cannot flicker
  // the face.
  group('night mode', () {
    bool active(double? lux, {bool previous = false, bool enabled = true}) =>
        clockNightActive(
          previous: previous,
          enabled: enabled,
          lux: lux,
          threshold: 5,
        );

    test('a dark room turns the color on, at or below the threshold', () {
      expect(active(2), isTrue);
      expect(active(5), isTrue);
      expect(active(5, previous: true), isTrue);
    });

    test('a lit room turns it off', () {
      expect(active(50), isFalse);
      expect(active(50, previous: true), isFalse);
    });

    test('the band just above the threshold holds the last decision', () {
      expect(active(6), isFalse);
      expect(active(6, previous: true), isTrue);
      // A quarter above the threshold always releases.
      expect(active(6.3, previous: true), isFalse);
    });

    test('disabled or sensorless never claims the dark', () {
      expect(active(2, enabled: false), isFalse);
      expect(active(null), isFalse);
      expect(active(null, previous: true), isFalse);
    });

    test('the group lives on the Clock page, gated and off by default', () {
      // Schema-driven surfaces (device, remote, search) all render from
      // the definitions; the remote's syncGatedRows needs the gate and
      // its rows in one card, so all three share the section.
      expect(defs.screensaverClockNight.defaultValue, isFalse);
      expect(defs.screensaverClockNight.dependsOn, 'screensaver.mode');
      expect(defs.screensaverClockNight.dependsOnValue, 'clock');
      for (final def in [
        defs.screensaverClockNightLux,
        defs.screensaverClockNightColor,
        defs.screensaverClockNightBgColor,
      ]) {
        expect(def.section, defs.screensaverClockNight.section);
        expect(def.subpage, defs.screensaverClockNight.subpage);
        expect(def.dependsOn, defs.screensaverClockNight.key);
      }
      // Both UIs draw a color picker off the suffix alone.
      expect(defs.screensaverClockNightColor.key, endsWith('_color'));
      expect(defs.screensaverClockNightBgColor.key, endsWith('_color'));
      expect(defs.screensaverClockNightBgColor.defaultValue, '0,0,0');
      expect(defs.screensaverClockNightLux.defaultValue, 5);
      expect(defs.screensaverClockNightLux.min, 1);
      expect(defs.screensaverClockNightLux.max, 100);
    });
  });
}
