import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/browser/dashboard_page.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A command that asks for a dashboard takes Compass to it (issue #1909).
// haNavigate only moved the page under the view on screen, the Timers view
// say, and the way back to the center moved it off the view again. A native
// dashboard the layout does not hold opened under that view and was not
// seen either.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const up = CompassSlot(CompassArm.up);
  const right = CompassSlot(CompassArm.right);
  const down = CompassSlot(CompassArm.down);

  NativeDashboard native(String path) => NativeDashboard.fromJson({
    'schema': 1,
    'id': path,
    'path': path,
    'title': path,
    'views': [
      for (final view in const ['home', 'lights'])
        {
          'path': view,
          'title': view,
          'sections': [
            {
              'cards': [
                {'type': 'heading', 'heading': view},
              ],
            },
          ],
        },
    ],
  });

  // The page stands in as the path it is on. Home Assistant's own pages
  // answer the soft navigation, any other site refuses it.
  late String location;

  // The soft navigations and the full loads the page was asked for.
  late List<String> moves;
  late List<String> loads;

  void withCompass(
    Map<String, Object?> layout,
    void Function(FakeAsync async, AppContainer c, CompassController compass)
    body, {
    String style = 'compass',
    String start = 'http://ha.test:8123/lovelace/home',
    // Where Home Assistant takes a start URL that names no view.
    String? opensOn,
  }) {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'http://ha.test:8123',
        'ks.ha.token': 'token',
        'ks.browser.start_url': start,
        'ks.screensaver.mode': 'clock',
      });
      location = opensOn ?? start;
      moves = [];
      loads = [];
      final c = AppContainer();
      c.device.appVersion = 'test';
      void stand(String name, ValueNotifier<bool> page, bool up) {
        c.commands.register(
          Command(
            name: name,
            description: name,
            handler: (_) async {
              page.value = up;
              return const CommandResult.ok();
            },
          ),
        );
      }

      stand('openAlarms', c.alarms.visible, true);
      stand('hideAlarms', c.alarms.visible, false);
      stand('openTimers', c.voiceTimers.visible, true);
      stand('hideTimers', c.voiceTimers.visible, false);
      stand('openCalendar', c.calendar.visible, true);
      stand('hideCalendar', c.calendar.visible, false);
      c.commands.register(
        Command(
          name: 'evalJs',
          description: 'the page',
          handler: (p) async {
            final code = '${p['code']}';
            if (!code.contains('pushState')) {
              return const CommandResult.ok('false');
            }
            if (!location.startsWith('http://ha.test:8123/')) {
              return const CommandResult.ok('off-origin');
            }
            final path = RegExp(
              r"var path = '/' \+ \x22([^\x22]*)\x22",
            ).firstMatch(code)!.group(1)!;
            if (location == 'http://ha.test:8123/$path') {
              return const CommandResult.ok('already');
            }
            location = 'http://ha.test:8123/$path';
            moves.add(path);
            c.browser.onUrlChanged(location);
            return const CommandResult.ok('navigated');
          },
        ),
      );
      // BrowserManager.loadUrl, and Home Assistant taking the start URL to
      // the view it opens on.
      c.commands.register(
        Command(
          name: 'loadUrl',
          description: 'a full load',
          handler: (p) async {
            final url = '${p['url']}';
            loads.add(url);
            c.browser.notePageLoad(url);
            location = url == start ? opensOn ?? start : url;
            c.browser.onUrlChanged(location);
            return const CommandResult.ok();
          },
        ),
      );
      c.nativeDashboards.dashboards.value = {
        for (final path in const ['wall', 'office', 'xavier', 'maya'])
          path: native(path),
      };
      late CompassController compass;
      () async {
        await c.settings.init();
        await c.users.init();
        await c.screensaver.init();
        await c.settings.setFromJson(
          defs.navCompassLayout.key,
          jsonEncode(layout),
        );
        compass = CompassController(c)..start();
        compass.behindAnotherApp = () async => false;
        // The WebView opens on the start URL.
        c.browser.notePageLoad(c.browser.pageStartUrl);
        c.browser.onUrlChanged(location);
      }();
      async.flushMicrotasks();
      // The center opens a second after the start.
      async.elapse(const Duration(seconds: 2));
      expect(compass.current.value, CompassSlot.center);

      body(async, c, compass);

      compass.dispose();
      c.users.dispose();
      c.screensaver.dispose();
      c.settings.dispose();
      c.bus.dispose();
      c.log.dispose();
      async.flushMicrotasks();
    });
  }

  /// haNavigate's turn at Compass, and what it answered.
  String? navigate(FakeAsync async, AppContainer c, String path) {
    String? answer = 'pending';
    c.homeAssistant.compassNavigate!(path).then((moved) => answer = moved);
    async.flushMicrotasks();
    expect(answer, isNot('pending'));
    return answer;
  }

  void goTo(FakeAsync async, CompassController compass, CompassSlot slot) {
    compass.show(slot);
    async.elapse(const Duration(seconds: 2));
    expect(compass.current.value, slot);
  }

  const pageCenter = {
    'center': {'kind': 'dashboard', 'path': ''},
    'up': [
      {'kind': 'dashboard', 'path': 'lovelace/lights'},
    ],
    'right': [
      {'kind': 'timers'},
    ],
    'down': [
      {'kind': 'native_dashboard', 'path': 'wall'},
    ],
  };

  group('haNavigate', () {
    test('from the Timers view lands on the view that holds the path', () {
      withCompass(pageCenter, (async, c, compass) {
        goTo(async, compass, right);
        expect(c.voiceTimers.visible.value, isTrue);

        expect(navigate(async, c, 'lovelace/lights'), 'navigated');
        expect(compass.current.value, up);
        expect(c.voiceTimers.visible.value, isFalse);
        expect(location, 'http://ha.test:8123/lovelace/lights');
        // Nothing takes the page back afterwards.
        async.elapse(const Duration(seconds: 5));
        expect(compass.current.value, up);
        expect(location, 'http://ha.test:8123/lovelace/lights');
      });
    });

    test('a path the layout does not hold shows in the center', () {
      withCompass(pageCenter, (async, c, compass) {
        goTo(async, compass, right);

        expect(navigate(async, c, 'lovelace/garden'), 'navigated');
        expect(compass.current.value, CompassSlot.center);
        expect(c.voiceTimers.visible.value, isFalse);
        async.elapse(const Duration(seconds: 5));
        expect(compass.current.value, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/garden');
      });
    });

    test('with another view in the center it shows in the first dashboard '
        'view', () {
      withCompass(
        {
          'center': {'kind': 'alarms'},
          'right': [
            {'kind': 'timers'},
          ],
          'down': [
            {'kind': 'dashboard', 'path': 'lovelace/home'},
          ],
        },
        (async, c, compass) {
          expect(c.alarms.visible.value, isTrue);

          expect(navigate(async, c, 'lovelace/garden'), 'navigated');
          expect(compass.current.value, down);
          expect(c.alarms.visible.value, isFalse);
          async.elapse(const Duration(seconds: 5));
          expect(compass.current.value, down);
          expect(c.alarms.visible.value, isFalse);
          expect(location, 'http://ha.test:8123/lovelace/garden');
        },
      );
    });

    test('a page already on the view still closes the view over it', () {
      withCompass(pageCenter, (async, c, compass) {
        goTo(async, compass, right);

        expect(navigate(async, c, 'lovelace/home'), 'already');
        expect(compass.current.value, CompassSlot.center);
        expect(c.voiceTimers.visible.value, isFalse);
      });
    });

    test('a page that does not move leaves the view up', () {
      withCompass(pageCenter, (async, c, compass) {
        goTo(async, compass, right);
        location = 'https://elsewhere.lan/';

        expect(navigate(async, c, 'lovelace/lights'), 'off-origin');
        expect(compass.current.value, right);
        expect(c.voiceTimers.visible.value, isTrue);
        async.elapse(const Duration(seconds: 5));
        expect(compass.current.value, right);
        expect(c.voiceTimers.visible.value, isTrue);
      });
    });

    test('from a native dashboard view the dashboard closes and the page '
        'stays', () {
      withCompass(pageCenter, (async, c, compass) {
        goTo(async, compass, down);
        expect(c.nativeDashboards.current.value?.path, 'wall');

        expect(navigate(async, c, 'lovelace/garden'), 'navigated');
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value, isNull);
        async.elapse(const Duration(seconds: 5));
        expect(compass.current.value, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/garden');
      });
    });

    test('on a dashboard view the pages opened over it close', () {
      withCompass(
        {
          'center': {'kind': 'dashboard', 'path': ''},
        },
        (async, c, compass) {
          // Neither is a view of the layout: a link opened them.
          c.nativeDashboards.open('office');
          c.voiceTimers.visible.value = true;
          async.elapse(const Duration(seconds: 1));
          expect(compass.current.value, CompassSlot.center);

          expect(navigate(async, c, 'lovelace/garden'), 'navigated');
          expect(compass.current.value, CompassSlot.center);
          expect(c.nativeDashboards.current.value, isNull);
          expect(c.voiceTimers.visible.value, isFalse);
        },
      );
    });

    test('on the dashboard view with nothing over it the command moves the '
        'page', () {
      withCompass(pageCenter, (async, c, compass) {
        expect(navigate(async, c, 'lovelace/garden'), isNull);
        expect(location, 'http://ha.test:8123/lovelace/home');
        // The view's own path and one under it are that view's too.
        expect(navigate(async, c, 'lovelace/home'), isNull);
      });
    });

    test('a layout with no dashboard view leaves it to the command', () {
      withCompass(
        {
          'center': {'kind': 'alarms'},
          'right': [
            {'kind': 'timers'},
          ],
        },
        (async, c, compass) {
          expect(navigate(async, c, 'lovelace/garden'), isNull);
          expect(c.alarms.visible.value, isTrue);
        },
      );
    });
  });

  // Going back to a dashboard view from a view that is not one leaves the
  // page where it was (issue #2071). It went to the start URL each time: a
  // page reached through Home Assistant's sidebar was lost after a look at
  // Quick Controls, a start URL with no dashboard in it loaded in full and
  // one with a dashboard and no view waited 2.5 seconds for a view change.
  group('the page a dashboard view was left with', () {
    const left = CompassSlot(CompassArm.left);
    const pageAndMenu = {
      'center': {'kind': 'dashboard', 'path': ''},
      'up': [
        {'kind': 'dashboard', 'path': 'lovelace/lights'},
      ],
      'right': [
        {'kind': 'timers'},
      ],
      'left': [
        {'kind': 'menu'},
      ],
    };

    /// The page went somewhere by itself: the sidebar, a card.
    void wander(FakeAsync async, AppContainer c, String path) {
      location = 'http://ha.test:8123/$path';
      c.browser.onUrlChanged(location);
      async.flushMicrotasks();
    }

    void menuAndBack(FakeAsync async, CompassController compass) {
      compass.goMenu();
      async.elapse(const Duration(seconds: 2));
      expect(compass.current.value, left);
      expect(compass.menuVisible.value, isTrue);
      compass.goCenter();
      async.elapse(const Duration(seconds: 2));
      expect(compass.current.value, CompassSlot.center);
      expect(compass.menuVisible.value, isFalse);
    }

    test('stays after Quick Controls', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'history');
        expect(compass.current.value, CompassSlot.center);

        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/history');
        // Again, as often as it takes.
        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/history');
        expect(moves, isEmpty);
        expect(loads, isEmpty);
      });
    });

    test('stays after the Timers view and its timed return', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'lovelace/garden');

        goTo(async, compass, right);
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/garden');

        // Return to center, five minutes after the last touch.
        goTo(async, compass, right);
        async.elapse(const Duration(minutes: 6));
        expect(compass.current.value, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/garden');
        expect(moves, isEmpty);
        expect(loads, isEmpty);
      });
    });

    test('a page that never left the start view is not moved either', () {
      withCompass(pageAndMenu, (async, c, compass) {
        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/lovelace/home');
        expect(moves, isEmpty);
        expect(loads, isEmpty);
        expect(compass.landingMs, -1);
      });
    });

    test('a start URL with no dashboard in it is not loaded again', () {
      withCompass(
        pageAndMenu,
        start: 'http://ha.test:8123',
        opensOn: 'http://ha.test:8123/lovelace/home',
        (async, c, compass) {
          menuAndBack(async, compass);
          expect(loads, isEmpty);
          expect(location, 'http://ha.test:8123/lovelace/home');

          wander(async, c, 'dashboard-mine/0');
          menuAndBack(async, compass);
          goTo(async, compass, right);
          goTo(async, compass, CompassSlot.center);
          expect(loads, isEmpty);
          expect(moves, isEmpty);
          expect(location, 'http://ha.test:8123/dashboard-mine/0');
        },
      );
    });

    test('a start URL with a dashboard and no view is not navigated to '
        'again', () {
      withCompass(
        pageAndMenu,
        start: 'http://ha.test:8123/dashboard-mine',
        opensOn: 'http://ha.test:8123/dashboard-mine/0',
        (async, c, compass) {
          menuAndBack(async, compass);
          goTo(async, compass, right);
          goTo(async, compass, CompassSlot.center);
          expect(moves, isEmpty);
          expect(loads, isEmpty);
          expect(location, 'http://ha.test:8123/dashboard-mine/0');
        },
      );
    });

    test('from another dashboard view the home view shows its own page', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'history');

        goTo(async, compass, up);
        expect(location, 'http://ha.test:8123/lovelace/lights');
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');

        // And the other way around.
        goTo(async, compass, up);
        wander(async, c, 'lovelace/garden');
        expect(compass.current.value, up);
        goTo(async, compass, right);
        goTo(async, compass, up);
        expect(location, 'http://ha.test:8123/lovelace/garden');
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');
        goTo(async, compass, up);
        expect(location, 'http://ha.test:8123/lovelace/lights');
      });
    });

    test('from another dashboard view a start URL with no dashboard loads', () {
      withCompass(
        pageAndMenu,
        start: 'http://ha.test:8123',
        opensOn: 'http://ha.test:8123/lovelace/home',
        (async, c, compass) {
          goTo(async, compass, up);
          expect(location, 'http://ha.test:8123/lovelace/lights');
          goTo(async, compass, CompassSlot.center);
          expect(loads, ['http://ha.test:8123']);
          expect(location, 'http://ha.test:8123/lovelace/home');

          // Home again, the next look at Quick Controls loads nothing.
          menuAndBack(async, compass);
          expect(loads, ['http://ha.test:8123']);
        },
      );
    });

    test('a page that went to a path another place holds makes that place '
        'the one on screen', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'lovelace/lights');
        expect(compass.current.value, up);

        // It is that view's page: the center shows its own.
        goTo(async, compass, right);
        goTo(async, compass, up);
        expect(location, 'http://ha.test:8123/lovelace/lights');
        expect(moves, isEmpty);
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    test('a page moved under the Timers view to a path another place holds '
        'is not the center\'s', () {
      withCompass(pageAndMenu, (async, c, compass) {
        goTo(async, compass, right);
        // A rotation, say. Compass follows the page on dashboard views only.
        wander(async, c, 'lovelace/lights');
        expect(compass.current.value, right);

        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    test('haNavigate to a path the layout does not hold stays in the '
        'center', () {
      withCompass(pageAndMenu, (async, c, compass) {
        goTo(async, compass, right);
        expect(navigate(async, c, 'lovelace/garden'), 'navigated');
        expect(compass.current.value, CompassSlot.center);

        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/lovelace/garden');

        // On the view that holds the path it is that view's page.
        expect(navigate(async, c, 'lovelace/lights'), 'navigated');
        expect(compass.current.value, up);
        goTo(async, compass, right);
        goTo(async, compass, up);
        expect(location, 'http://ha.test:8123/lovelace/lights');
        expect(moves, ['lovelace/garden', 'lovelace/lights']);
      });
    });

    test('a new start URL is where the home view goes next', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'history');
        c.settings.set(defs.startUrl, 'http://ha.test:8123/lovelace/other');
        async.flushMicrotasks();

        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/lovelace/other');
        menuAndBack(async, compass);
        expect(moves, ['lovelace/other']);
      });
    });

    test('a page the app loaded on the dashboard view stays, one loaded '
        'under another view does not', () {
      withCompass(pageAndMenu, (async, c, compass) {
        // The loadUrl command, from Home Assistant or a plugin.
        c.commands.execute('loadUrl', {
          'url': 'http://ha.test:8123/energy?period=week',
        });
        async.flushMicrotasks();
        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/energy?period=week');

        goTo(async, compass, right);
        c.commands.execute('loadUrl', {'url': 'http://ha.test:8123/logbook'});
        async.flushMicrotasks();
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    test('the start URL loaded under another view is the home view\'s '
        'page', () {
      withCompass(
        pageAndMenu,
        start: 'http://ha.test:8123',
        opensOn: 'http://ha.test:8123/lovelace/home',
        (async, c, compass) {
          wander(async, c, 'history');
          goTo(async, compass, right);
          // The Load start URL button in Home Assistant.
          c.commands.execute('loadUrl', {'url': 'http://ha.test:8123'});
          async.flushMicrotasks();
          expect(loads, hasLength(1));

          goTo(async, compass, CompassSlot.center);
          expect(loads, hasLength(1));
          expect(location, 'http://ha.test:8123/lovelace/home');
        },
      );
    });

    test('a page that failed to load, or with nothing loaded, is asked '
        'for again', () {
      withCompass(pageAndMenu, (async, c, compass) {
        wander(async, c, 'history');
        c.browser.loadFailed.value = true;
        menuAndBack(async, compass);
        expect(location, 'http://ha.test:8123/lovelace/home');
        c.browser.loadFailed.value = false;
      });
    });

    test('a page on another site that refuses the move is asked again', () {
      withCompass(pageAndMenu, (async, c, compass) {
        goTo(async, compass, up);
        // The page left Home Assistant while the Timers were up.
        goTo(async, compass, right);
        location = 'https://elsewhere.lan/';
        c.browser.onUrlChanged(location);
        async.flushMicrotasks();
        goTo(async, compass, CompassSlot.center);
        expect(location, 'https://elsewhere.lan/');

        // Back on Home Assistant, the center still wants its own page.
        wander(async, c, 'lovelace/lights');
        goTo(async, compass, right);
        goTo(async, compass, CompassSlot.center);
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });
  });

  group('a native dashboard opened from another view', () {
    const nativeCenter = {
      'center': {'kind': 'native_dashboard', 'path': 'wall'},
      'right': [
        {'kind': 'timers'},
      ],
    };

    test('one the layout holds is the view on screen at once, on the view '
        'asked for', () {
      withCompass(nativeCenter, (async, c, compass) {
        expect(c.nativeDashboards.current.value?.path, 'wall');
        goTo(async, compass, right);
        expect(c.nativeDashboards.current.value, isNull);

        // A ks://dashboard/wall/lights link, or the Dashboard view select.
        expect(c.nativeDashboards.open('wall', view: 'lights'), isTrue);
        async.elapse(const Duration(milliseconds: 20));
        expect(compass.current.value, CompassSlot.center);
        expect(c.voiceTimers.visible.value, isFalse);
        expect(c.nativeDashboards.current.value?.path, 'wall');
        expect(c.nativeDashboards.viewPath.value, 'lights');
        async.elapse(const Duration(seconds: 5));
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.viewPath.value, 'lights');
      });
    });

    test('one the layout does not hold closes the view it opened under', () {
      withCompass(nativeCenter, (async, c, compass) {
        goTo(async, compass, right);

        expect(c.nativeDashboards.open('office'), isTrue);
        async.elapse(const Duration(milliseconds: 20));
        expect(c.voiceTimers.visible.value, isFalse);
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value?.path, 'office');
        async.elapse(const Duration(seconds: 5));
        expect(c.nativeDashboards.current.value?.path, 'office');

        // Closed, the kiosk is on the center.
        c.nativeDashboards.close();
        async.elapse(const Duration(seconds: 1));
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value?.path, 'wall');
        expect(c.voiceTimers.visible.value, isFalse);
      });
    });

    test('under the center it closes the center, which comes back after', () {
      withCompass(
        {
          'center': {'kind': 'calendar'},
        },
        (async, c, compass) {
          expect(c.calendar.visible.value, isTrue);

          c.nativeDashboards.open('office');
          async.elapse(const Duration(milliseconds: 20));
          expect(c.calendar.visible.value, isFalse);
          expect(c.nativeDashboards.current.value?.path, 'office');
          async.elapse(const Duration(seconds: 5));
          expect(c.calendar.visible.value, isFalse);
          expect(c.nativeDashboards.current.value?.path, 'office');

          // A ks://calendar link on that dashboard opens the calendar
          // over it, and it stays.
          c.commands.execute('openCalendar', const {});
          async.elapse(const Duration(seconds: 5));
          expect(c.calendar.visible.value, isTrue);
          expect(c.nativeDashboards.current.value?.path, 'office');
          c.commands.execute('hideCalendar', const {});
          async.elapse(const Duration(seconds: 1));
          expect(c.nativeDashboards.current.value?.path, 'office');

          c.nativeDashboards.close();
          async.elapse(const Duration(seconds: 1));
          expect(c.calendar.visible.value, isTrue);
          expect(compass.current.value, CompassSlot.center);
        },
      );
    });

    test('over a dashboard view it changes nothing', () {
      withCompass(pageCenter, (async, c, compass) {
        c.nativeDashboards.open('office');
        async.elapse(const Duration(seconds: 2));
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value?.path, 'office');
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    test('a view that opens over one keeps the screen', () {
      withCompass(nativeCenter, (async, c, compass) {
        // A timer finished, or a ks://timers link on the dashboard.
        c.commands.execute('openTimers', const {});
        async.elapse(const Duration(seconds: 2));
        expect(compass.current.value, right);
        expect(c.voiceTimers.visible.value, isTrue);
        expect(c.nativeDashboards.current.value, isNull);
        async.elapse(const Duration(seconds: 5));
        expect(c.voiceTimers.visible.value, isTrue);
      });
    });
  });

  group('active user switches', () {
    final multiUserLayout = {
      'center': {'kind': 'native_dashboard', 'path': 'wall'},
      'up': [
        {'kind': 'menu'},
      ],
      'right': [
        {'kind': 'calendar'},
      ],
      'down': [
        {'kind': 'timers'},
      ],
    };

    void seedUsers(FakeAsync async, AppContainer c) {
      () async {
        await c.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'dashboard': 'ks://dashboard/xavier',
        });
        await c.commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
          'dashboard': 'ks://dashboard/maya',
        });
      }();
      async.flushMicrotasks();
    }

    test('stays on Quick Controls and Compass side arms across user switches', () {
      withCompass(multiUserLayout, (async, c, compass) {
        seedUsers(async, c);
        c.users.switchActiveUser('guest', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));

        // Open Quick Controls as Guest, then switch to Xavier (who has a
        // personal dashboard). Quick Controls stays open in place.
        compass.goMenu();
        async.flushMicrotasks();
        expect(compass.current.value, up);
        expect(compass.menuVisible.value, isTrue);

        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(compass.current.value, up);
        expect(compass.menuVisible.value, isTrue);

        // Move to Calendar as Xavier, then switch to Maya (who also has a
        // different personal dashboard). Calendar stays open in place.
        compass.show(right);
        async.elapse(const Duration(milliseconds: 200));
        expect(compass.current.value, right);
        expect(c.calendar.visible.value, isTrue);

        c.users.switchActiveUser('u_maya', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(compass.current.value, right);
        expect(c.calendar.visible.value, isTrue);

        // Going back to center afterward lands on Maya's personal dashboard.
        compass.goCenter();
        async.elapse(const Duration(milliseconds: 200));
        expect(compass.current.value, CompassSlot.center);
        expect(c.calendar.visible.value, isFalse);
        expect(c.nativeDashboards.current.value?.path, 'maya');
      });
    });

    test('returns to home only when the new role forbids the current view', () {
      withCompass(multiUserLayout, (async, c, compass) {
        seedUsers(async, c);
        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));

        compass.show(right);
        async.elapse(const Duration(milliseconds: 200));
        expect(compass.current.value, right);
        expect(c.calendar.visible.value, isTrue);

        // Guest's default role does not permit Calendar & To-do, so reverting
        // to Guest leaves Calendar and lands on Guest's center dashboard.
        c.users.switchActiveUser('guest', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(compass.current.value, CompassSlot.center);
        expect(c.calendar.visible.value, isFalse);
        expect(c.nativeDashboards.current.value?.path, 'wall');
      });
    });

    test('keeps allowed overlays open over center while updating center underneath', () {
      withCompass(
        {
          'center': {'kind': 'native_dashboard', 'path': 'wall'},
        },
        (async, c, compass) {
          seedUsers(async, c);
          c.users.switchActiveUser('u_maya', bypassPin: true);
          async.elapse(const Duration(milliseconds: 200));
          expect(c.nativeDashboards.current.value?.path, 'maya');

          // Open Calendar as a link overlay over the center (Calendar is not a
          // Compass arm in this layout), then switch to Xavier.
          c.commands.execute('openCalendar', const {});
          async.elapse(const Duration(milliseconds: 500));
          expect(compass.current.value, CompassSlot.center);
          expect(c.calendar.visible.value, isTrue);

          c.users.switchActiveUser('u_xavier', bypassPin: true);
          async.elapse(const Duration(milliseconds: 500));
          expect(c.calendar.visible.value, isTrue);
          expect(c.nativeDashboards.current.value?.path, 'xavier');
        },
      );
    });

    test('swaps center dashboard in place when viewing center', () {
      withCompass(multiUserLayout, (async, c, compass) {
        seedUsers(async, c);
        c.users.switchActiveUser('guest', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value?.path, 'wall');

        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));
        expect(compass.current.value, CompassSlot.center);
        expect(c.nativeDashboards.current.value?.path, 'xavier');
      });
    });

    const pageLayout = {
      'center': {'kind': 'dashboard', 'path': ''},
      'right': [
        {'kind': 'calendar'},
      ],
    };

    void seedPageUsers(FakeAsync async, AppContainer c) {
      () async {
        await c.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
        });
        await c.commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
          'dashboard': 'lovelace/maya',
        });
      }();
      async.flushMicrotasks();
    }

    void wander(FakeAsync async, AppContainer c, String path) {
      location = 'http://ha.test:8123/$path';
      c.browser.onUrlChanged(location);
      async.flushMicrotasks();
    }

    test('a user sent home by their role does not get the page the user '
        'before them left there', () {
      withCompass(pageLayout, (async, c, compass) {
        seedPageUsers(async, c);
        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));
        wander(async, c, 'config/dashboard');

        compass.show(right);
        async.elapse(const Duration(milliseconds: 200));
        expect(c.calendar.visible.value, isTrue);

        // Guest may not see the calendar and goes to the home view.
        c.users.switchActiveUser('guest', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(compass.current.value, CompassSlot.center);
        expect(c.calendar.visible.value, isFalse);
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    test('a user with a dashboard of their own gets it in the home view, '
        'on the spot and after the calendar', () {
      withCompass(pageLayout, (async, c, compass) {
        seedPageUsers(async, c);
        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 200));
        wander(async, c, 'history');

        c.users.switchActiveUser('u_maya', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(location, 'http://ha.test:8123/lovelace/maya');

        wander(async, c, 'lovelace/garden');
        compass.show(right);
        async.elapse(const Duration(milliseconds: 200));
        c.users.switchActiveUser('u_xavier', bypassPin: true);
        async.elapse(const Duration(milliseconds: 500));
        expect(compass.current.value, right);
        compass.goCenter();
        async.elapse(const Duration(milliseconds: 500));
        expect(location, 'http://ha.test:8123/lovelace/home');
      });
    });

    testWidgets(
      'invalidates cached Compass snapshots on user switch and theme changes, ignoring pre-switch in-flight captures',
      (tester) async {
        Future<ui.Image> makeImage() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          canvas.drawRect(
            const Rect.fromLTWH(0, 0, 8, 8),
            Paint()..color = const Color(0xFF488284),
          );
          final picture = recorder.endRecording();
          final img = await picture.toImage(8, 8);
          picture.dispose();
          return img;
        }

        final shot = await tester.runAsync(makeImage);
        addTearDown(() => shot?.dispose());

        SharedPreferences.setMockInitialValues({
          'ks.nav.style': 'compass',
          'ks.nav.compass_layout': jsonEncode(multiUserLayout),
          'ks.users.idle_revert_minutes': '0',
        });
        final c = AppContainer();
        await c.settings.init();
        await c.users.init();
        var compassDisposed = false;
        final compass = CompassController(c)..start();
        addTearDown(() async {
          if (!compassDisposed) compass.dispose();
          await c.users.dispose();
        });

        await c.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
        });
        await c.commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
        });

        const calendarView = CompassView('calendar');
        const menuView = CompassView('menu');
        compass.captureOverride = ({required width}) async => shot!.clone();

        c.users.switchActiveUser('u_xavier', bypassPin: true);
        await tester.pump();

        // Populate snapshots under Xavier.
        (await compass.capture(calendarView, width: 320))?.dispose();
        (await compass.capture(menuView, width: 320))?.dispose();
        expect(compass.shotOf(calendarView), isNotNull);
        expect(compass.shotOf(menuView), isNotNull);

        // Start an in-flight capture right before switching to Maya.
        final pending = Completer<ui.Image?>();
        compass.captureOverride = ({required width}) => pending.future;
        final inFlight = compass.capture(calendarView, width: 320);

        // Switch user: all cached snapshots clear immediately.
        c.users.switchActiveUser('u_maya', bypassPin: true);
        await tester.pump();
        expect(compass.shotOf(calendarView), isNull);
        expect(compass.shotOf(menuView), isNull);

        // When the pre-switch capture resolves later, it must NOT repopulate
        // the cache with Xavier's stale frame.
        pending.complete(shot!.clone());
        (await inFlight)?.dispose();
        expect(compass.shotOf(calendarView), isNull);

        // Populate snapshots again under Maya, then switch ui.theme to light.
        compass.captureOverride = ({required width}) async => shot.clone();
        (await compass.capture(calendarView, width: 320))?.dispose();
        (await compass.capture(menuView, width: 320))?.dispose();
        expect(compass.shotOf(calendarView), isNotNull);
        expect(compass.shotOf(menuView), isNotNull);

        await c.settings.set(defs.uiTheme, 'light');
        await tester.pump();
        expect(compass.shotOf(calendarView), isNull);
        expect(compass.shotOf(menuView), isNull);

        // System / Home Assistant ThemeStateChanged events also clear shots.
        (await compass.capture(menuView, width: 320))?.dispose();
        expect(compass.shotOf(menuView), isNotNull);
        c.bus.publish(
          const ThemeStateChanged({
            'app': {'mode': 'system', 'dark': true},
          }),
        );
        await tester.pump();
        expect(compass.shotOf(menuView), isNull);

        compassDisposed = true;
        compass.dispose();
      },
    );

    test(
      'Compass center native dashboard wins over stale browser.start_url '
      'under Kiosk Mode with Access other dashboards off (#2243)',
      () {
        withCompass(
          {
            'center': {'kind': 'native_dashboard', 'path': 'wall'},
            'right': [
              {'kind': 'dashboard', 'path': ''},
            ],
            'left': [
              {'kind': 'menu'},
            ],
          },
          (async, c, compass) {
            () async {
              await c.settings.set(defs.kioskEnabled, true);
              await c.commands.execute('usersSaveRole', {
                'id': 'guest',
                'name': 'Guest',
                'permissions': {'dashboards': true, 'otherDashboards': false},
              });
              c.users.switchActiveUser('guest', bypassPin: true);
            }();
            async.elapse(const Duration(seconds: 2));

            // Even though browser.start_url still holds http://ha.test:8123/lovelace/home,
            // the Compass center native dashboard is the kiosk's home dashboard.
            expect(c.effectiveStartUrl, 'ks://dashboard/wall');
            expect(c.effectiveRoleDashboardUrl, 'ks://dashboard/wall');
            expect(compass.current.value, CompassSlot.center);
            expect(c.nativeDashboards.current.value?.path, 'wall');
            // The secondary HA dashboard on the right arm collapses while
            // Access other dashboards is off, while pageStartUrl keeps the
            // stored web URL for background consumers.
            expect(compass.layout.right, isEmpty);
            expect(c.browser.pageStartUrl, 'http://ha.test:8123/lovelace/home');
          },
        );
      },
    );

    test(
      'non-dashboard center and zero-dashboard Compass layouts resolve '
      'role permissions and Go to dashboard cleanly',
      () {
        // 1. Non-dashboard center (calendar) with a native dashboard on a side
        // arm: the first dashboard slot in the layout is the home dashboard.
        withCompass(
          {
            'center': {'kind': 'calendar'},
            'right': [
              {'kind': 'native_dashboard', 'path': 'wall'},
              {'kind': 'dashboard', 'path': 'lovelace/extra'},
            ],
          },
          (async, c, compass) {
            () async {
              await c.settings.set(defs.kioskEnabled, true);
              await c.commands.execute('usersSaveRole', {
                'id': 'guest',
                'name': 'Guest',
                'permissions': {
                  'calendarTodo': true,
                  'dashboards': true,
                  'otherDashboards': false,
                },
              });
              c.users.switchActiveUser('guest', bypassPin: true);
            }();
            async.elapse(const Duration(milliseconds: 500));

            expect(compass.current.value, CompassSlot.center);
            expect(c.calendar.visible.value, isTrue);
            expect(c.effectiveStartUrl, 'ks://dashboard/wall');
            expect(c.effectiveRoleDashboardUrl, 'ks://dashboard/wall');
            expect(compass.layout.right, [
              const CompassView('native_dashboard', path: 'wall'),
            ]);
          },
        );

        // 2. Zero-dashboard Compass layout: no WebView is needed, no stale
        // browser.start_url dashboard is granted when otherDashboards is off
        // and onLoadStartWithoutDashboard returns to the Compass center.
        withCompass(
          {
            'center': {'kind': 'calendar'},
            'left': [
              {'kind': 'menu'},
            ],
          },
          (async, c, compass) {
            late List<StreamSubscription<Object?>> pageSubs;
            () async {
              pageSubs = followDashboardPage(
                c.settings,
                c.bus,
                c.browser.pageNeeded,
                startUrlOverride: () =>
                    c.users.activeUser.value.dashboard.trim().isEmpty
                    ? ''
                    : c.effectiveStartUrl,
              );
              await c.settings.set(defs.kioskEnabled, true);
              await c.commands.execute('usersSaveRole', {
                'id': 'guest',
                'name': 'Guest',
                'permissions': {
                  'calendarTodo': true,
                  'dashboards': true,
                  'otherDashboards': false,
                },
              });
              c.users.switchActiveUser('guest', bypassPin: true);
            }();
            async.elapse(const Duration(milliseconds: 500));

            expect(c.browser.pageNeeded.value, isFalse);
            expect(c.effectiveRoleDashboardUrl, isEmpty);
            expect(
              c.users.allowsHaViewPath(
                'lovelace/home',
                effectiveStartUrl: c.effectiveRoleDashboardUrl,
                effectiveHomeViewPath: c.homeAssistant.viewPathOfUrl(
                  c.effectiveRoleDashboardUrl,
                ),
              ),
              isFalse,
            );

            compass.menuVisible.value = true;
            compass.current.value = const CompassSlot(CompassArm.left);
            async.flushMicrotasks();
            var closedToCenter = false;
            () async {
              closedToCenter =
                  await c.browser.onLoadStartWithoutDashboard!();
            }();
            async.elapse(const Duration(milliseconds: 200));
            expect(closedToCenter, isTrue);
            expect(compass.current.value, CompassSlot.center);
            expect(c.calendar.visible.value, isTrue);
            for (final sub in pageSubs) {
              sub.cancel();
            }
          },
        );
      },
    );

    test('loadStartUrl opens a native Compass home dashboard view', () async {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'http://ha.test:8123',
        'ks.browser.start_url': 'http://ha.test:8123/lovelace/home',
        'ks.nav.compass_layout': jsonEncode({
          'center': {'kind': 'native_dashboard', 'path': 'wall/lights'},
        }),
      });
      final c = AppContainer();
      await c.settings.init();
      await c.users.init();
      await c.browser.init();
      String? openedPath;
      String? openedView;
      c.commands.register(
        Command(
          name: 'openNativeDashboard',
          description: 'open native dashboard',
          handler: (p) async {
            openedPath = '${p['path']}';
            openedView = p['view'] as String?;
            return const CommandResult.ok();
          },
        ),
      );
      final r = await c.commands.execute('loadStartUrl', const {});
      expect(r.ok, isTrue);
      expect(openedPath, 'wall');
      expect(openedView, 'lights');
      await c.browser.dispose();
      await c.users.dispose();
      await c.settings.dispose();
    });

    test(
      'Compass opens a chosen native dashboard view, switches between views '
      'of the same native dashboard and handles haNavigate ks://dashboard links',
      () {
        withCompass(
          {
            'center': {'kind': 'native_dashboard', 'path': 'wall/lights'},
            'right': [
              {'kind': 'native_dashboard', 'path': 'wall/home'},
            ],
            'up': [
              {'kind': 'calendar'},
            ],
          },
          (async, c, compass) {
            async.elapse(const Duration(milliseconds: 200));

            // Starts on the chosen lights view rather than wall's first view.
            expect(c.effectiveStartUrl, 'ks://dashboard/wall/lights');
            expect(compass.current.value, CompassSlot.center);
            expect(c.nativeDashboards.current.value?.path, 'wall');
            expect(c.nativeDashboards.viewPath.value, 'lights');
            expect(c.nativeDashboards.compassPath.value, 'wall');
            expect(c.nativeDashboards.compassViewPath.value, 'lights');

            // Swiping to the right slot switches the same native dashboard to home.
            unawaited(compass.show(right));
            async.elapse(const Duration(milliseconds: 200));
            expect(compass.current.value, right);
            expect(c.nativeDashboards.current.value?.path, 'wall');
            expect(c.nativeDashboards.viewPath.value, 'home');
            expect(c.nativeDashboards.compassViewPath.value, 'home');

            // Swiping back to center returns to lights.
            unawaited(compass.show(CompassSlot.center));
            async.elapse(const Duration(milliseconds: 200));
            expect(compass.current.value, CompassSlot.center);
            expect(c.nativeDashboards.viewPath.value, 'lights');

            // From Calendar, haNavigate with a ks://dashboard/<path>/<view>
            // link closes Calendar and lands on the matching Compass slot.
            unawaited(compass.show(up));
            async.elapse(const Duration(milliseconds: 200));
            expect(compass.current.value, up);
            expect(c.calendar.visible.value, isTrue);

            CommandResult? navResult;
            () async {
              await c.homeAssistant.init();
              c.commands.register(
                Command(
                  name: 'openNativeDashboard',
                  description: 'openNativeDashboard',
                  handler: (p) async => c.nativeDashboards.open(
                        '${p['path']}',
                        view: p['view'] as String?,
                      )
                      ? const CommandResult.ok()
                      : const CommandResult.fail('no such dashboard'),
                ),
              );
              navResult = await c.commands.execute('haNavigate', {
                'path': 'ks://dashboard/wall/home',
              });
            }();
            async.elapse(const Duration(milliseconds: 500));
            expect(navResult?.ok, isTrue);
            expect(navResult?.data, 'navigated');
            expect(c.calendar.visible.value, isFalse);
            expect(compass.current.value, right);
            expect(c.nativeDashboards.current.value?.path, 'wall');
            expect(c.nativeDashboards.viewPath.value, 'home');
            unawaited(c.homeAssistant.dispose());
          },
        );
      },
    );
  });
}
