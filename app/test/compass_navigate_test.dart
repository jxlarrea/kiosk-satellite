import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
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

  void withCompass(
    Map<String, Object?> layout,
    void Function(FakeAsync async, AppContainer c, CompassController compass)
    body, {
    String style = 'compass',
  }) {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'http://ha.test:8123',
        'ks.ha.token': 'token',
        'ks.browser.start_url': 'http://ha.test:8123/lovelace/home',
        'ks.screensaver.mode': 'clock',
      });
      location = 'http://ha.test:8123/lovelace/home';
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
            return const CommandResult.ok('navigated');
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
        await c.settings.setFromJson(defs.navStyle.key, style);
        compass = CompassController(c)..start();
        compass.behindAnotherApp = () async => false;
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

    test('Classic leaves it to the command', () {
      withCompass(pageCenter, style: 'classic', (async, c, compass) {
        c.voiceTimers.visible.value = true;
        expect(navigate(async, c, 'lovelace/garden'), isNull);
        expect(c.voiceTimers.visible.value, isTrue);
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
  });
}
