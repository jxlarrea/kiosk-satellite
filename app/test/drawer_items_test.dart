import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/kiosk/drawer_items.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/entity_picker.dart';
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Drawer menu items (issue #1194): one list decides which rows the kiosk
// menu shows and in what order.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  group('the list', () {
    test('empty is the defaults, in the default order', () {
      expect(drawerItemOrder, containsAllInOrder(['reload', 'clear_cache']));
      expect(drawerItemsOffByDefault, isNot(contains('reload')));
      expect(drawerItemsOffByDefault, isNot(contains('clear_cache')));
      final rows = DrawerItems.decode('').arrange(drawerItemOrder);
      expect(rows, [
        for (final id in drawerItemOrder)
          if (!drawerItemsOffByDefault.contains(id)) id,
      ]);
    });

    test('the chosen order holds and hidden rows stay out', () {
      const items = DrawerItems(
        shown: ['apps', 'alarms'],
        hidden: {'settings', 'clear_cache'},
      );
      final rows = items.arrange(drawerItemOrder);
      expect(rows.indexOf('apps'), lessThan(rows.indexOf('alarms')));
      expect(rows, isNot(contains('settings')));
      expect(rows, isNot(contains('clear_cache')));
      // A row in neither list is new and takes its default place: right
      // after the closest row ahead of it by default.
      expect(rows.indexOf('timers'), rows.indexOf('alarms') + 1);
      // Off by default stays off until picked.
      expect(rows, isNot(contains('lockdown')));
    });

    test('forced rows come back at their default place', () {
      final items = DrawerItems(
        shown: const ['alarms', 'apps'],
        hidden: {
          for (final id in drawerItemOrder)
            if (id != 'alarms' && id != 'apps') id,
        },
      );
      expect(items.arrange(drawerItemOrder, forced: {'settings'}), [
        'settings',
        'alarms',
        'apps',
      ]);
    });

    test('new plugin actions lead the menu in their own order', () {
      final first = drawerPluginItem('a', 'one');
      final second = drawerPluginItem('b', 'two');
      const items = DrawerItems(shown: ['settings']);
      expect(items.arrange([first, second, ...drawerItemOrder]).take(3), [
        first,
        second,
        'settings',
      ]);
      // Turned off, a plugin action stays off.
      final off = DrawerItems(shown: const ['settings'], hidden: {first});
      expect(off.arrange([first, ...drawerItemOrder]), isNot(contains(first)));
    });

    test('a legacy switch turns one row on or off', () {
      final items = DrawerItems(
        shown: const ['apps', 'alarms'],
        hidden: {
          for (final id in drawerItemOrder)
            if (id != 'alarms' && id != 'apps') id,
        },
      );
      final on = items.withItem('lockdown', true);
      expect(on.shown, ['apps', 'alarms', 'lockdown']);
      expect(on.hidden, isNot(contains('lockdown')));
      final off = on.withItem('alarms', false);
      expect(off.shown, ['apps', 'lockdown']);
      expect(off.hidden, contains('alarms'));
    });

    test('a removed plugin leaves the list', () {
      final keep = drawerPluginItem('b', 'two');
      final items = DrawerItems(
        shown: [drawerPluginItem('a', 'one'), 'alarms', keep],
        hidden: {drawerPluginItem('a', 'off'), drawerPluginItem('ab', 'x')},
      ).withoutPlugin('a');
      expect(items.shown, ['alarms', keep]);
      // Only that plugin's rows: one whose id starts the same stays.
      expect(items.hidden, {drawerPluginItem('ab', 'x')});
    });

    test('anything unreadable is the defaults', () {
      expect(DrawerItems.decode('nope').shown, isEmpty);
      expect(DrawerItems.decode('[1, 2]').hidden, isEmpty);
      final round = DrawerItems.decode(
        const DrawerItems(shown: ['apps'], hidden: {'exit'}).encode(),
      );
      expect(round.shown, ['apps']);
      expect(round.hidden, {'exit'});
    });
  });

  group('the settings', () {
    test('an upgrade seeds the list from the old switches', () async {
      SharedPreferences.setMockInitialValues({
        'ks.lockdown.menu': true,
        'ks.alarms.menu': false,
        'ks.ha.hold_menu': true,
      });
      final container = AppContainer();
      await container.settings.init();
      addTearDown(container.settings.dispose);
      final items = DrawerItems.decode(
        container.settings.get(defs.uiDrawerItems),
      );
      expect(items.shows('lockdown'), isTrue);
      expect(items.shows('hold'), isTrue);
      expect(items.shows('alarms'), isFalse);
      // The switches that were left alone keep their old defaults.
      expect(items.shows('screensaver'), isTrue);
      expect(items.shows('player'), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('ks.lockdown.menu'), isNull);
      expect(prefs.get('ks.alarms.menu'), isNull);
    });

    test('the links hold no value of their own', () async {
      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      addTearDown(container.settings.dispose);
      final links = defs.allSettings.where((d) => d.linksTo != null).toList();
      // The old per-row switches, plus Compass's Menu items row, which
      // only leads to the same list. Other links, such as Ground Control's
      // Voice Match row, open a page of their own.
      final drawerLinks = links
          .where((d) => d.linksTo == defs.uiDrawerItems.key)
          .toList();
      expect({
        for (final d in drawerLinks)
          if (d.key != defs.navCompassMenuItems.key) d.key,
      }, drawerItemLinks.keys.toSet());
      final export = container.settings.export();
      for (final d in links) {
        expect(export.containsKey(d.key), isFalse, reason: d.key);
      }
      final described = container.settings.describe().firstWhere(
        (d) => d['key'] == 'alarms.menu',
      );
      expect(described['linksTo'], 'ui.drawer_items');
    });

    test('a backup from before still turns rows on and off', () async {
      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      addTearDown(container.settings.dispose);
      await container.settings.import({
        'lockdown.menu': true,
        'screensaver.menu': false,
      });
      final items = DrawerItems.decode(
        container.settings.get(defs.uiDrawerItems),
      );
      expect(items.shows('lockdown'), isTrue);
      expect(items.shows('screensaver'), isFalse);
      // A batch that carries the list itself is not overridden by them.
      await container.settings.import({
        'ui.drawer_items': jsonEncode({
          'shown': ['dashboard'],
          'hidden': <String>[],
        }),
        'lockdown.menu': true,
        'screensaver.menu': true,
      });
      final batch = DrawerItems.decode(
        container.settings.get(defs.uiDrawerItems),
      );
      expect(batch.shown, ['dashboard']);
      expect(batch.shows('lockdown'), isFalse);
    });
  });

  test('removing a plugin prunes it and a stopped one stays listed', () async {
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    addTearDown(container.settings.dispose);
    final action = drawerPluginItem('hello', 'scan');
    await container.settings.set(
      defs.uiDrawerItems,
      DrawerItems(shown: [action, 'dashboard']).encode(),
    );
    container.plugins.installed.value = [
      {
        'id': 'hello',
        'name': 'Hello',
        'running': false,
        'commands': [
          {'id': 'scan', 'title': 'Scan'},
        ],
        'actionOptions': {
          'scan': {'drawer': true},
        },
      },
    ];
    // Stopped: out of the menu, still in the picker's list.
    expect(container.plugins.drawerActions, isEmpty);
    expect(drawerPluginActions(container).single['command'], 'scan');
    container.plugins.onRemoved!('hello');
    await Future<void>.delayed(Duration.zero);
    expect(
      DrawerItems.decode(container.settings.get(defs.uiDrawerItems)).shown,
      ['dashboard'],
    );
  });

  testWidgets('the drawer draws the list in its order', (tester) async {
    SharedPreferences.setMockInitialValues({
      'ks.ui.drawer_items': jsonEncode({
        'shown': ['todo', 'calendar', 'alarms', 'settings'],
        'hidden': ['theme', 'apps', 'screensaver', 'clear_cache'],
      }),
    });
    final container = AppContainer();
    await container.settings.init();
    container.device.appVersion = 'test';
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> pumpDrawer({bool restricted = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: KioskDrawer(
              container: container,
              onClose: () {},
              onSettings: () {},
              restricted: restricted,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    int orderScore(String text) {
      final pos = tester.getTopLeft(find.text(text));
      return pos.dy.round() * 10000 + pos.dx.round();
    }

    await pumpDrawer();
    expect(orderScore('To-do'), lessThan(orderScore('Calendar')));
    expect(orderScore('Calendar'), lessThan(orderScore('Alarms')));
    expect(find.text('Start Screensaver'), findsNothing);
    expect(find.text('Clear web cache'), findsNothing);

    // Settings may go only while the remote admin can lead back in.
    await container.settings.setFromJson(
      defs.uiDrawerItems.key,
      jsonEncode({
        'shown': ['alarms'],
        'hidden': ['settings'],
      }),
    );
    await container.settings.set(defs.remoteEnabled, true);
    await pumpDrawer();
    expect(find.text('Settings'), findsNothing);
    await container.settings.set(defs.remoteEnabled, false);
    await pumpDrawer();
    expect(find.text('Settings'), findsOneWidget);

    // Quick Controls keeps role permissions on top of the list.
    await container.settings.set(defs.usersDefaultProfile, 'guest');
    await container.users.init();
    addTearDown(container.users.dispose);
    await container.commands.execute('usersSaveRole', {
      'id': 'guest',
      'name': 'Guest',
      'permissions': {'alarmsTimers': false},
    });
    await container.settings.setFromJson(
      defs.uiDrawerItems.key,
      jsonEncode({
        'shown': ['alarms'],
        'hidden': ['settings'],
      }),
    );
    await pumpDrawer(restricted: true);
    expect(find.text('Alarms'), findsNothing);
    expect(find.text('Settings'), findsNothing);
    expect(
      KioskDrawer.visibleItems(container, restricted: true),
      isNot(contains('alarms')),
    );
  });

  testWidgets(
    'Reload page and Clear web cache show only when Compass holds a HA dashboard',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'ks.browser.start_url': 'http://ha.local:8123/lovelace/0',
        'ks.users.idle_revert_minutes': '0',
      });
      final container = AppContainer();
      await container.settings.init();
      await container.users.init();
      container.device.appVersion = 'test';
      final executed = <String>[];
      var dashboardReturns = 0;
      container.commands
        ..register(
          Command(
            name: 'reload',
            description: 'test reload',
            handler: (_) async {
              executed.add('reload');
              return const CommandResult.ok();
            },
          ),
        )
        ..register(
          Command(
            name: 'clearWebCache',
            description: 'test clearWebCache',
            handler: (_) async {
              executed.add('clearWebCache');
              return const CommandResult.ok();
            },
          ),
        );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await container.users.dispose();
        await container.settings.dispose();
        await container.bus.dispose();
        await container.log.dispose();
      });
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late BuildContext hostContext;
      Future<void> pumpDrawer({bool restricted = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (context) {
                hostContext = context;
                return Scaffold(
                  body: KioskDrawer(
                    container: container,
                    onClose: () {},
                    onSettings: () {},
                    onDashboardAction: () async {
                      dashboardReturns++;
                    },
                    restricted: restricted,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
      }

      // Default layout holds Home Assistant in the center: both entries show,
      // and the picker lists both.
      await pumpDrawer();
      final picked = (await drawerItemSpec(hostContext, container).loader())!;
      expect(
        picked.items.map((i) => (i.id, i.name)),
        containsAll([
          ('reload', 'Reload page'),
          ('clear_cache', 'Clear web cache'),
        ]),
      );
      expect(find.text('Reload page'), findsOneWidget);
      expect(find.text('Clear web cache'), findsOneWidget);

      await tester.tap(find.text('Reload page'));
      await tester.pump();
      expect(dashboardReturns, 1);
      expect(executed, ['reload']);

      await tester.tap(find.text('Clear web cache'));
      await tester.pump();
      expect(dashboardReturns, 2);
      expect(executed, ['reload', 'clearWebCache']);

      // Locked kiosk with Guest role (dashboards allowed): Reload page stays
      // available while Clear web cache stays behind unlock/admin.
      container.users.switchActiveUser('guest');
      await pumpDrawer(restricted: true);
      expect(find.text('Reload page'), findsOneWidget);
      expect(find.text('Clear web cache'), findsNothing);

      // Revoking Dashboards on Guest also hides Reload page while locked.
      await container.commands.execute('usersSaveRole', {
        'id': 'guest',
        'name': 'Guest',
        'permissions': {'dashboards': false},
      });
      await pumpDrawer(restricted: true);
      expect(find.text('Reload page'), findsNothing);

      await container.commands.execute('usersSaveRole', {
        'id': 'guest',
        'name': 'Guest',
        'permissions': {'dashboards': true},
      });

      // Layout with only a Native Dashboard and no HA dashboard view: neither
      // Reload page nor Clear web cache shows in Quick Controls, even unlocked.
      await container.settings.setFromJson(
        defs.navCompassLayout.key,
        const CompassLayout(
          center: CompassView('native_dashboard', path: 'home-small'),
          up: [CompassView('calendar')],
          left: [CompassView.menu],
        ).encode(),
      );
      await pumpDrawer();
      expect(find.text('Reload page'), findsNothing);
      expect(find.text('Clear web cache'), findsNothing);
      expect(
        KioskDrawer.visibleItems(container, restricted: false),
        isNot(anyOf(contains('reload'), contains('clear_cache'))),
      );

      // Adding a HA dashboard view to a side arm brings both back.
      await container.settings.setFromJson(
        defs.navCompassLayout.key,
        const CompassLayout(
          center: CompassView('native_dashboard', path: 'home-small'),
          right: [CompassView('dashboard', path: 'lovelace/kitchen')],
          left: [CompassView.menu],
        ).encode(),
      );
      await pumpDrawer();
      expect(find.text('Reload page'), findsOneWidget);
      expect(find.text('Clear web cache'), findsOneWidget);

      // Default center with a native start URL also has no HA dashboard view.
      await container.settings.setFromJson(defs.navCompassLayout.key, '');
      await container.settings.set(defs.startUrl, 'ks://dashboard/home-small');
      await pumpDrawer();
      expect(find.text('Reload page'), findsNothing);
      expect(find.text('Clear web cache'), findsNothing);
    },
  );
}
