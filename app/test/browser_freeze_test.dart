import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/browser/browser_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screensaver rendering freeze (browser.freeze_on_screensaver): the
/// state machinery that does not need a live WebView. The native visibility
/// switch itself (WebViewFreeze) is platform-channel work covered by the
/// on-device pass.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late SettingsManager settings;
  late BrowserManager browser;
  late CommandRegistry commands;

  Future<void> build(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    browser = BrowserManager(bus, commands, log, settings);
    await browser.init();
  }

  test(
    'enabling the freeze turns on Keep connected in the background',
    () async {
      await build({'ks.browser.disable_suspend': false});
      expect(settings.get(defs.disableSuspend), isFalse);
      await settings.set(defs.freezeOnScreensaver, true);
      await pumpEventQueue();
      expect(settings.get(defs.disableSuspend), isTrue);
    },
  );

  test('disabling the freeze leaves Keep connected alone', () async {
    await build({
      'ks.browser.disable_suspend': false,
      'ks.browser.freeze_on_screensaver': true,
    });
    await settings.set(defs.freezeOnScreensaver, false);
    await pumpEventQueue();
    expect(settings.get(defs.disableSuspend), isFalse);
  });

  test(
    'an already-on Keep connected is not re-set (no rebuild churn)',
    () async {
      await build({});
      var suspendChanges = 0;
      bus.on<SettingChanged>().listen((e) {
        if (e.key == defs.disableSuspend.key) suspendChanges++;
      });
      await settings.set(defs.freezeOnScreensaver, true);
      await pumpEventQueue();
      expect(settings.get(defs.disableSuspend), isTrue);
      expect(suspendChanges, 0);
    },
  );

  test(
    'screensaver events without a WebView never mark the page frozen',
    () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      bus.publish(const ScreensaverViewChanged(view: 'clock'));
      bus.publish(const ScreensaverStateChanged(active: true));
      // Past the paint delay: the freeze timer fires into a browser with no
      // page loaded and must leave the state alone.
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isFalse);
      bus.publish(const ScreensaverStateChanged(active: false));
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
    },
  );

  test('the screensaver alone does not freeze with the setting off', () async {
    await build({});
    bus.publish(const ScreensaverViewChanged(view: 'clock'));
    bus.publish(const ScreensaverStateChanged(active: true));
    await pumpEventQueue();
    expect(browser.renderingFrozen, isFalse);
  });

  // The native visibility switch, mocked at the platform channel: what the
  // Dart side actually asks of it per screensaver mode (issue #82).
  group('with a dashboard loaded', () {
    const channel = MethodChannel('kiosk_satellite/webview_freeze');
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return 1;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('dim shows no overlay and leaves the dashboard rendering', () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      bus.publish(const ScreensaverViewChanged(view: null));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isFalse);
      expect(calls, isEmpty);
    });

    test('a resume re-applies the wanted state, retrying until the '
        'dashboard is found', () async {
      // The Activity can be destroyed and re-created under the engine; a
      // thaw that ran against the dying one reached no window and the view
      // came back hidden. Every resume re-asks, and the platform view is
      // re-attached a beat after the resume, so a "not found" is retried.
      var answers = <int>[0, 1];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return answers.isEmpty ? 1 : answers.removeAt(0);
          });
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      expect(browser.renderingFrozen, isFalse);

      browser.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      // Asked twice: the first answer was "no dashboard", the second took.
      expect(calls.where((c) => c.method == 'setHidden'), hasLength(2));
      expect(calls.last.arguments['hidden'], isFalse);
      expect(browser.renderingFrozen, isFalse);

      // With the screensaver up, the resume re-hides instead.
      calls.clear();
      answers = [1];
      bus.publish(const ScreensaverViewChanged(view: 'clock'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
      calls.clear();
      browser.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls.single.arguments['hidden'], isTrue);
      expect(browser.renderingFrozen, isTrue);
    });

    test('a return without the input focus re-asserts too', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return 1;
          });
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      calls.clear();
      browser.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls.where((c) => c.method == 'setHidden'), isEmpty);
      // Android reports an Activity resumed under a focus-holding window
      // as inactive, never resumed (issue #560): the view is re-revealed
      // on that return like on any other.
      browser.didChangeAppLifecycleState(AppLifecycleState.inactive);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls.where((c) => c.method == 'setHidden'), hasLength(1));
      expect(calls.last.arguments['hidden'], isFalse);
    });

    test(
      'a thaw edge reveals even when the freeze never took by our books',
      () async {
        // The native side answered "no dashboard found" to the freeze, so
        // the Dart side never marked itself frozen. The native view can still
        // be hidden (it fell out of step through a rebuild or a navigation
        // while hidden), and with the flag false every path used to return
        // early, leaving a dashboard that never came back. The edge from
        // wanted to not wanted now asks the native side to reveal
        // regardless; on a visible view that is a no-op.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return call.arguments['hidden'] == true ? 0 : 1;
            });
        await build({'ks.browser.freeze_on_screensaver': true});
        browser.onPageLoaded('http://ha.local:8123/lovelace/0');
        bus.publish(const ScreensaverViewChanged(view: 'clock'));
        bus.publish(const ScreensaverStateChanged(active: true));
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(browser.renderingFrozen, isFalse);
        expect(calls.last.arguments['hidden'], isTrue);
        bus.publish(const ScreensaverStateChanged(active: false));
        await pumpEventQueue();
        expect(browser.renderingFrozen, isFalse);
        expect(calls.last.arguments['hidden'], isFalse);
        expect(calls.last.arguments['urlPrefix'], 'http://ha.local:8123');
      },
    );

    test(
      'a thaw with no dashboard origin to match still reveals every page',
      () async {
        await build({'ks.browser.freeze_on_screensaver': true});
        browser.onPageLoaded('http://ha.local:8123/lovelace/0');
        bus.publish(const ScreensaverViewChanged(view: 'clock'));
        bus.publish(const ScreensaverStateChanged(active: true));
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(browser.renderingFrozen, isTrue);
        // The page navigated somewhere with no origin while hidden.
        browser.onPageLoaded('about:blank');
        bus.publish(const ScreensaverStateChanged(active: false));
        await pumpEventQueue();
        expect(browser.renderingFrozen, isFalse);
        expect(calls.last.arguments['hidden'], isFalse);
        expect(calls.last.arguments['urlPrefix'], 'http');
      },
    );

    test('a covering mode freezes after the paint delay; a mid-session '
        'flip to dim thaws immediately', () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      bus.publish(const ScreensaverViewChanged(view: 'clock'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await pumpEventQueue();
      // Not yet: the overlay gets a beat to paint first.
      expect(browser.renderingFrozen, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
      expect(calls.last.arguments['hidden'], isTrue);

      // A schedule boundary swaps the clock for dim: the dashboard is the
      // display now, so it must come back without the paint delay.
      bus.publish(const ScreensaverViewChanged(view: null));
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
      expect(calls.last.arguments['hidden'], isFalse);
    });

    test('a cover that says it has painted freezes the page at once', () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      // Nothing covers the page: there is nothing to bring forward.
      browser.coverPainted();
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);

      // A camera view opens and slides in: the freeze waits its beat.
      browser.setCovered('camera view', covered: true);
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
      // All the way in, it hides the page already.
      browser.coverPainted();
      await pumpEventQueue();
      expect(browser.renderingFrozen, isTrue);
      expect(calls.last.arguments['hidden'], isTrue);

      browser.setCovered('camera view', covered: false);
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
      // Said again with the view gone, it freezes nothing.
      browser.coverPainted();
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
    });

    test('the Home Assistant Dashboard screensaver thaws the page under a '
        'Compass page, not under a camera view', () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      browser.setCovered('calendar', covered: true);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);

      // The calendar steps aside under it, so its cover no longer holds.
      bus.publish(const ScreensaverViewChanged(view: 'dashboard'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);

      // A camera view still draws over the page.
      browser.setCovered('camera view', covered: true);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
      browser.setCovered('camera view', covered: false);
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);

      // Over again: the calendar's cover holds once more.
      bus.publish(const ScreensaverStateChanged(active: false));
      bus.publish(const ScreensaverViewChanged(view: null));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
    });

    test('the Home Assistant Dashboard screensaver thaws the page under a '
        'native dashboard opened over it (issue #1746)', () async {
      await build({'ks.browser.freeze_on_screensaver': false});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      browser.setCovered('native dashboard', covered: true);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);

      // The dashboard steps aside under it, as the calendar does, so the
      // page is what shows.
      bus.publish(const ScreensaverViewChanged(view: 'dashboard'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);

      // Over again: the dashboard is back over the page.
      bus.publish(const ScreensaverStateChanged(active: false));
      bus.publish(const ScreensaverViewChanged(view: null));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
    });

    test('a Home Assistant page as the website screensaver is never frozen '
        'over', () async {
      // The native side hides by URL prefix, so it cannot tell the
      // screensaver's own page from the dashboard beneath it when both are
      // the same Home Assistant: freezing blanks the screensaver too, and
      // the panel shows black (discussion #225).
      await build({
        'ks.browser.freeze_on_screensaver': true,
        'ks.screensaver.website_url': 'http://ha.local:8123/wall-clock/0',
      });
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      bus.publish(const ScreensaverViewChanged(view: 'website'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isFalse);
      expect(calls, isEmpty);
    });

    test('a website screensaver on somebody else\'s site still freezes the '
        'dashboard', () async {
      await build({
        'ks.browser.freeze_on_screensaver': true,
        'ks.screensaver.website_url': 'https://example.com/wall',
      });
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      bus.publish(const ScreensaverViewChanged(view: 'website'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
      expect(calls.last.arguments['hidden'], isTrue);
    });

    test('an overlay page freezes the dashboard, and dismissing it thaws '
        'without the paint delay', () async {
      await build({});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      browser.showLinkOverlay('https://music.local:8095/');
      await pumpEventQueue();
      // The overlay gets the same beat to paint as a screensaver does.
      expect(browser.renderingFrozen, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);

      browser.dismissOverlay();
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
      expect(calls.last.arguments['hidden'], isFalse);
    });

    test('the screensaver takes over from a page someone left open, and '
        'the dashboard is what comes back', () async {
      await build({});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      browser.showLinkOverlay('https://music.local:8095/');
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);

      bus.publish(const ScreensaverStateChanged(active: true));
      await pumpEventQueue();
      expect(browser.overlayUrl.value, isNull);
      // The page is gone, so the dashboard is uncovered again; freezing it
      // is now the screensaver's own decision (its setting is off here).
      expect(browser.renderingFrozen, isFalse);
    });

    test('a rotation excursion is left alone: the rotation owns it', () async {
      await build({});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      await commands.execute('showOverlayPage', {
        'url': 'https://weather.example/',
      });
      bus.publish(const ScreensaverStateChanged(active: true));
      // Past the freeze's paint delay, so the excursion's own freeze lands
      // inside this test rather than in the next one.
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.overlayUrl.value, 'https://weather.example/');
      expect(browser.renderingFrozen, isTrue);
      browser.dismissOverlay();
      await pumpEventQueue();
    });

    test('an overlay on the dashboard origin leaves it rendering (the '
        'native side cannot tell the two views apart)', () async {
      await build({});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      browser.showLinkOverlay('http://ha.local:8123/map');
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isFalse);
      expect(calls, isEmpty);
    });

    test('the panel powering off thaws a frozen dashboard, and the panel '
        'lighting back up refreezes it', () async {
      await build({'ks.browser.freeze_on_screensaver': true});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      bus.publish(const ScreensaverViewChanged(view: 'clock'));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);

      // Screen off: a frozen (hidden) page inside an app with no resumed
      // Activity gets its timers and task queues suspended outright, which
      // kills the HA websocket and everything riding it (discussion #186).
      // The thaw costs nothing: a dark panel composites no frames.
      bus.publish(const ScreenStateChanged(on: false));
      await pumpEventQueue();
      expect(browser.renderingFrozen, isFalse);
      expect(calls.last.arguments['hidden'], isFalse);

      // Wake: the screensaver is still up, so the freeze returns (after
      // the usual paint beat).
      bus.publish(const ScreenStateChanged(on: true));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(browser.renderingFrozen, isTrue);
    });

    test(
      'Weather Mood painting follows confirmed freeze and screen state',
      () async {
        await build({'ks.browser.freeze_on_screensaver': true});
        final states = <bool>[];
        void changed() => states.add(browser.renderingFrozenState.value);
        browser.renderingFrozenState.addListener(changed);
        addTearDown(() => browser.renderingFrozenState.removeListener(changed));
        browser.onPageLoaded('http://ha.local:8123/lovelace/0');
        bus.publish(const ScreensaverViewChanged(view: 'weather_mood'));
        bus.publish(const ScreensaverStateChanged(active: true));
        expect(browser.renderingFrozenState.value, isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(states, [true]);
        bus.publish(const ScreenStateChanged(on: false));
        await pumpEventQueue();
        expect(states, [true, false]);
        bus.publish(const ScreenStateChanged(on: true));
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(states, [true, false, true]);
        await settings.set(defs.freezeOnScreensaver, false);
        await pumpEventQueue();
        expect(states, [true, false, true, false]);
      },
    );

    test('an overlay closing while its freeze runs leaves the dashboard '
        'showing', () async {
      await build({});
      browser.onPageLoaded('http://ha.local:8123/lovelace/0');
      // The Calendar closes while the native side is still hiding the
      // dashboard for it.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'setHidden' &&
                (call.arguments as Map)['hidden'] == true) {
              browser.setCovered('calendar', covered: false);
            }
            return 1;
          });
      browser.setCovered('calendar', covered: true);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      await pumpEventQueue();
      final hidden = [
        for (final c in calls)
          if (c.method == 'setHidden') (c.arguments as Map)['hidden'],
      ];
      expect(hidden.first, isTrue);
      expect(hidden.last, isFalse);
      expect(browser.renderingFrozen, isFalse);
    });
  });
}
