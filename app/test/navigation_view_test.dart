import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/dlna/dlna_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/navigation_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The view plugins hear as navigation.view and the views layer of plugin
// overlays (issue #1366).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppContainer c;
  late CompassController compass;
  late NavigationViewTracker tracker;
  late List<NavigationViewChanged> published;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    compass = CompassController(c)..start();
    published = [];
    c.bus.on<NavigationViewChanged>().listen(published.add);
    tracker = NavigationViewTracker(c, compass)..start();
  });

  tearDown(() async {
    tracker.dispose();
    compass.dispose();
    await c.settings.dispose();
    await c.bus.dispose();
    await c.log.dispose();
  });

  Map<String, Object?> now() => tracker.view.value.toJson();

  test('names the topmost page and publishes each change once', () async {
    expect(now(), {
      'mode': 'compass',
      'view': 'dashboard',
      'type': 'webview',
      'id': null,
      'dialog': null,
      'nowPlayingLayout': null,
      'nowPlayingPanel': null,
      'nowPlayingSide': null,
      'nowPlayingControls': null,
    });
    expect(tracker.viewsLayerHidden.value, isFalse);

    c.browser.overlayUrl.value = 'https://example.com';
    expect(now()['view'], 'overlay_page');
    expect(now()['type'], isNull);
    c.calendar.visible.value = true;
    expect(now()['view'], 'calendar');
    expect(now()['type'], isNull);
    // A camera view comes up over the calendar.
    c.camera.activeViewId.value = 'a1';
    expect(now(), {
      'mode': 'compass',
      'view': 'camera',
      'type': null,
      'id': 'a1',
      'dialog': null,
      'nowPlayingLayout': null,
      'nowPlayingPanel': null,
      'nowPlayingSide': null,
      'nowPlayingControls': null,
    });
    expect(tracker.viewsLayerHidden.value, isFalse);
    c.camera.activeViewId.value = null;
    c.calendar.visible.value = false;
    c.browser.overlayUrl.value = null;
    await Future<void>.delayed(Duration.zero);
    expect(published.map((e) => e.view), [
      'overlay_page',
      'calendar',
      'camera',
      'calendar',
      'overlay_page',
      'dashboard',
    ]);
  });

  test('names a native dashboard\'s more info dialog and popup', () async {
    final dashboards = c.nativeDashboards;
    dashboards.popup.value = DashboardCard.fromJson({
      'type': 'popup',
      'hash': '#garage',
    }, '');
    expect(now()['dialog'], 'popup');
    // A more info dialog opened from the popup shows over it.
    dashboards.moreInfo.value = 'cover.garage';
    expect(now()['dialog'], 'more_info');
    // A page over the dashboard covers them.
    c.calendar.visible.value = true;
    expect(now()['view'], 'calendar');
    expect(now()['dialog'], isNull);
    c.calendar.visible.value = false;
    expect(now()['dialog'], 'more_info');
    dashboards.moreInfo.value = null;
    expect(now()['dialog'], 'popup');
    // The question an action asks shows over the popup it was run from.
    unawaited(
      dashboards.runAction({'action': 'more-info', 'confirmation': true}),
    );
    expect(now()['dialog'], 'confirmation');
    dashboards.answerConfirmation(false);
    expect(now()['dialog'], 'popup');
    dashboards.popup.value = null;
    expect(now()['dialog'], isNull);
    await Future<void>.delayed(Duration.zero);
    expect(
      [for (final e in published) e.dialog ?? e.view],
      [
        'popup',
        'more_info',
        'calendar',
        'more_info',
        'popup',
        'confirmation',
        'popup',
        'dashboard',
      ],
    );
  });

  // Plugins read how Now Playing is drawn (issue #1893).
  test('names Now Playing with how it is drawn', () async {
    await c.settings.set(defs.sendspinFullscreen, true);
    await c.screensaver.init();
    addTearDown(c.screensaver.dispose);
    c.bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
    await Future<void>.delayed(Duration.zero);
    await c.screensaver.start();
    await Future<void>.delayed(Duration.zero);
    expect(c.screensaver.nowPlayingShown, isTrue);
    // Up before the view's first frame reports how it is drawn.
    expect(now()['view'], 'now_playing');
    expect(now()['nowPlayingLayout'], isNull);

    const lyrics = NowPlayingLayout(
      layout: 'vertical',
      panel: 'lyrics',
      controls: true,
    );
    c.sendspin.fullscreenLayout.value = lyrics;
    expect(now(), {
      'mode': 'compass',
      'view': 'now_playing',
      'type': null,
      'id': null,
      'dialog': null,
      'nowPlayingLayout': 'vertical',
      'nowPlayingPanel': 'lyrics',
      'nowPlayingSide': null,
      'nowPlayingControls': true,
    });
    c.sendspin.fullscreenLayout.value = const NowPlayingLayout(
      layout: 'vertical',
      panel: 'queue',
      controls: true,
    );
    expect(now()['nowPlayingPanel'], 'queue');
    // A view over Now Playing leaves it out.
    c.camera.activeViewId.value = 'a1';
    expect(now()['view'], 'camera');
    expect(now()['nowPlayingPanel'], isNull);
    c.camera.activeViewId.value = null;
    await Future<void>.delayed(Duration.zero);
    expect(
      [for (final e in published) (e.view, e.nowPlaying?.panel)],
      [
        ('now_playing', null),
        ('now_playing', 'lyrics'),
        ('now_playing', 'queue'),
        ('camera', null),
        ('now_playing', 'queue'),
      ],
    );
  });

  test('the views layer stands down under Quick Controls and a swipe', () async {
    expect(now()['mode'], 'compass');
    compass.menuVisible.value = true;
    expect(now()['view'], 'menu');
    expect(tracker.viewsLayerHidden.value, isTrue);
    compass.menuVisible.value = false;
    expect(now()['view'], 'dashboard');
    expect(tracker.viewsLayerHidden.value, isFalse);

    compass.menuVisible.value = true;
    expect(now()['view'], 'menu');
    expect(tracker.viewsLayerHidden.value, isTrue);
    // A page opened from Quick Controls comes up over it.
    c.alarms.visible.value = true;
    expect(now()['view'], 'alarms');
    expect(tracker.viewsLayerHidden.value, isFalse);

    compass.overlaysHidden.value = true;
    expect(tracker.viewsLayerHidden.value, isTrue);
    compass.overlaysHidden.value = false;
    expect(tracker.viewsLayerHidden.value, isFalse);

    c.dlna.media.value = const DlnaMedia(
      uri: 'http://example.test/movie.mkv',
      kind: 'video',
      metadata: '',
    );
    c.dlna.transportState.value = 'PLAYING';
    expect(tracker.viewsLayerHidden.value, isTrue);
    c.dlna.stopPlayback();
    expect(tracker.viewsLayerHidden.value, isFalse);
  });

  test('non-Compass overlays report above the active Compass page', () async {
    // Music Library is the active Compass page and Timers opens over it.
    c.musicLibrary.compassView.value = true;
    c.musicLibrary.visible.value = true;
    expect(now()['view'], 'music_library');

    c.voiceTimers.visible.value = true;
    expect(now()['view'], 'timers');

    c.voiceTimers.visible.value = false;
    expect(now()['view'], 'music_library');

    // Timers is the active Compass page and Alarms opens over it.
    c.musicLibrary.visible.value = false;
    c.musicLibrary.compassView.value = false;
    c.voiceTimers.compassView.value = true;
    c.voiceTimers.visible.value = true;
    expect(now()['view'], 'timers');

    c.alarms.visible.value = true;
    expect(now()['view'], 'alarms');

    c.alarms.visible.value = false;
    expect(now()['view'], 'timers');

    // Outside Compass, Timers also sits above Music Library.
    c.voiceTimers.compassView.value = false;
    c.voiceTimers.visible.value = false;
    c.musicLibrary.visible.value = true;
    expect(now()['view'], 'music_library');
    c.voiceTimers.visible.value = true;
    expect(now()['view'], 'timers');
  });

  // Plugins tell a native dashboard from the WebView page (issue #2192).
  test('distinguishes native and webview dashboards', () async {
    final hall = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'hall',
      'title': 'Hall',
      'path': 'hall',
      'views': [
        {
          'title': 'Main',
          'path': 'main',
          'sections': [
            {
              'cards': [
                {'type': 'popup', 'hash': '#door'},
              ],
            },
          ],
        },
      ],
    });
    final office = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'office',
      'title': 'Office',
      'path': 'office',
      'views': [
        {'title': 'Main', 'path': 'main', 'sections': const []},
      ],
    });
    final dashboards = c.nativeDashboards;
    dashboards.dashboards.value = {'hall': hall, 'office': office};

    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'webview');

    // A popup link opened over the WebView page keeps type on webview.
    expect(dashboards.openPopupLink('hall#door'), isNull);
    expect(now()['type'], 'webview');
    expect(now()['dialog'], 'popup');
    dashboards.closePopup();
    expect(now()['dialog'], isNull);

    // Opening a native dashboard over the page reports type: native.
    expect(dashboards.open('hall'), isTrue);
    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'native');

    // Switching to another native dashboard stays on type: native without
    // firing another navigation.view event.
    final countBeforeSwitch = published.length;
    expect(dashboards.open('office'), isTrue);
    expect(now()['type'], 'native');
    expect(published.length, countBeforeSwitch);

    // A full-screen page over the native dashboard clears type, and closing
    // it brings type: native back.
    c.calendar.visible.value = true;
    expect(now()['view'], 'calendar');
    expect(now()['type'], isNull);
    c.calendar.visible.value = false;
    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'native');

    // Closing the native dashboard returns to the WebView page.
    dashboards.close();
    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'webview');

    // A native start dashboard drawn in place also reports type: native.
    dashboards.setHomeLink('ks://dashboard/hall');
    expect(dashboards.current.value, isNull);
    expect(dashboards.home.value, same(hall));
    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'native');

    dashboards.setHomeLink('http://ha.local:8123/lovelace/0');
    expect(now()['type'], 'webview');

    // Under Compass, a ks://dashboard start URL opens as the center native
    // dashboard and reports type: native as well.
    dashboards.homeInPlace = () => false;
    await c.settings.set(defs.startUrl, 'ks://dashboard/hall');
    await Future<void>.delayed(Duration.zero);
    expect(dashboards.current.value?.path, 'hall');
    expect(now()['view'], 'dashboard');
    expect(now()['type'], 'native');
  });
}
