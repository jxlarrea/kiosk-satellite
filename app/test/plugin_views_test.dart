import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/kiosk/drawer_items.dart';
import 'package:kiosk_satellite/managers/kiosk/kiosk_link.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/plugins/plugin_views.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/users/user_model.dart';
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/navigation_view.dart';
import 'package:kiosk_satellite/ui/plugin_view_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> demoInstalledPlugin({
    String id = 'hello-world',
    String name = 'Hello World',
    bool enabled = true,
    bool running = true,
  }) => {
    'id': id,
    'name': name,
    'enabled': enabled,
    'running': running,
    'values': {
      'viewHeadline': 'Kitchen Hub',
      'viewTargetSpeed': 75,
    },
    'views': [
      {
        'key': 'hello-board',
        'title': 'Hello Board',
        'icon': 'mdi:view-dashboard-outline',
        'layout': 'standard',
        'quickControls': true,
        'tabs': [
          {'id': 'overview', 'label': 'Overview'},
          {'id': 'tasks', 'label': 'Tasks'},
        ],
        'actions': [
          {'id': 'add', 'label': 'Add item', 'icon': 'mdi:plus', 'primary': true},
        ],
      },
      {
        'key': 'hello-template',
        'title': 'Hello Pulse',
        'icon': 'mdi:pulse',
        'layout': 'standard',
        'template': 'views/hello-template.json',
        'quickControls': true,
        'tabs': [
          {'id': 'summary', 'label': 'Summary'},
          {'id': 'metrics', 'label': 'Metrics'},
        ],
        'actions': [
          {'id': 'pin', 'label': 'Pin', 'icon': 'mdi:pin', 'primary': true},
          {'id': 'reset', 'label': 'Reset', 'icon': 'mdi:refresh'},
        ],
      },
      {
        'key': 'hello-canvas',
        'title': 'Hello Canvas',
        'icon': 'mdi:palette-outline',
        'layout': 'full_bleed',
        'template': 'views/hello-canvas.json',
        'quickControls': false,
      },
    ],
  };

  group('CompassLayout plugin_view slots', () {
    test('allows multiple distinct plugin views and deduplicates repeats', () {
      final raw = jsonEncode({
        'center': {'kind': 'plugin_view', 'id': 'hello-world/hello-board'},
        'right': [
          {'kind': 'plugin_view', 'id': 'hello-world/hello-board'},
          {'kind': 'plugin_view', 'id': 'hello-world/hello-template'},
        ],
        'up': [
          {'kind': 'plugin_view', 'id': 'hello-world/hello-canvas'},
          {'kind': 'plugin_view', 'id': ''},
        ],
      });
      final layout = CompassLayout.decode(raw);
      expect(layout.center.isPluginView, isTrue);
      expect(layout.center.id, 'hello-world/hello-board');
      expect(layout.right.map((v) => v.id), ['hello-world/hello-template']);
      expect(layout.up.map((v) => v.id), ['hello-world/hello-canvas']);

      final roundTrip = CompassLayout.decode(layout.encode());
      expect(roundTrip.encode(), layout.encode());

      // Stepping outward along right skips an unavailable slot and lands on an available one.
      final rightTwo = CompassLayout.decode(
        jsonEncode({
          'center': {'kind': 'dashboard'},
          'right': [
            {'kind': 'plugin_view', 'id': 'hello-world/hello-board'},
            {'kind': 'plugin_view', 'id': 'hello-world/hello-template'},
          ],
        }),
      );
      final landed = rightTwo.step(
        CompassSlot.center,
        CompassMove.right,
        available: (view) => view.id == 'hello-world/hello-template',
      );
      expect(landed, const CompassSlot(CompassArm.right, 1));
    });
  });

  group('RolePermissions plugin views', () {
    test('defaults and per-view allowlist round-trip', () {
      const roles = KioskRole.defaultRoles;
      final byId = {for (final r in roles) r.id: r};
      expect(byId[adminRoleId]!.permissions.pluginViews, isTrue);
      expect(byId[householdRoleId]!.permissions.pluginViews, isTrue);
      expect(byId[restrictedRoleId]!.permissions.pluginViews, isFalse);
      expect(byId[guestRoleId]!.permissions.pluginViews, isFalse);

      expect(
        byId[householdRoleId]!.permissions.allowsPluginView(
          'hello-world/hello-board',
        ),
        isTrue,
      );
      expect(
        byId[guestRoleId]!.permissions.allowsPluginView(
          'hello-world/hello-board',
        ),
        isFalse,
      );

      const scoped = RolePermissions(
        pluginViews: true,
        allowedPluginViews: ['hello-world/hello-template'],
      );
      final decoded = RolePermissions.fromJson(scoped.toJson());
      expect(decoded.pluginViews, isTrue);
      expect(decoded.allowsPluginView('hello-world/hello-template'), isTrue);
      expect(decoded.allowsPluginView('hello-world/hello-board'), isFalse);
    });
  });

  group('kioskLinkAction ks://view links', () {
    test('parses view id, path arguments and close', () {
      expect(kioskLinkAction('ks://view/hello-world/hello-board'), {
        'type': 'plugin_view',
        'id': 'hello-world/hello-board',
      });
      expect(
        kioskLinkAction('ks://view/hello-world/hello-board/tasks/Morning%20Run'),
        {
          'type': 'plugin_view',
          'id': 'hello-world/hello-board',
          'args': ['tasks', 'Morning Run'],
        },
      );
      expect(kioskLinkAction('ks://view/close'), {
        'type': 'plugin_view',
        'mode': 'hide',
      });
      expect(kioskLinkAction('ks://view'), isNull);
      expect(kioskLinkAction('ks://view/hello-world'), isNull);
      expect(
        kioskLinkAction('ks://view/hello-world/hello-board/1/2/3/4/5/6/7/8/9'),
        isNull,
      );
    });
  });

  group('DrawerItems plugin views', () {
    test('appends quick-controls plugin views and respects custom ordering', () {
      final pool = [
        ...drawerItemOrder,
        drawerPluginViewItem('hello-world/hello-board'),
        drawerPluginViewItem('hello-world/hello-template'),
      ];
      final defaults = DrawerItems.decode('').arrange(pool);
      expect(
        defaults,
        containsAll([
          'plugin_view:hello-world/hello-board',
          'plugin_view:hello-world/hello-template',
        ]),
      );

      final custom = DrawerItems(
        shown: const [
          'plugin_view:hello-world/hello-template',
          'settings',
          'apps',
        ],
      ).encode();
      final decoded = DrawerItems.decode(custom);
      final ordered = decoded.arrange(pool);
      expect(ordered.first, 'plugin_view:hello-world/hello-template');
      expect(ordered, contains('plugin_view:hello-world/hello-board'));
      expect(drawerPluginViewId(ordered.first), 'hello-world/hello-template');

      final cleaned = decoded.withoutPlugin('hello-world');
      expect(cleaned.shown, isNot(contains('plugin_view:hello-world/hello-template')));
    });
  });

  group('PluginViewOverlay & standalone template views', () {
    Future<AppContainer> createContainer() async {
      SharedPreferences.setMockInitialValues({});
      final c = AppContainer();
      await c.settings.init();
      await c.users.init();
      c.device.appVersion = 'test';
      c.plugins.enabled.value = true;
      c.plugins.installed.value = [demoInstalledPlugin()];
      c.pluginViews.setNativeViews('hello-world', 'sess-1', [
        {'key': 'hello-board', 'generation': 1, 'session': 'sess-1'},
      ]);
      pluginViewTemplates.replaceAll({
        'hello-world/hello-template': PluginViewTemplate(
          id: 'hello-world/hello-template',
          pluginId: 'hello-world',
          template: {
            'actions': {
              'pin': {
                'action': 'view-state',
                'vars': {'pinned': 'Pinned now'},
              },
              'reset': {
                'action': 'view-state',
                'replace': true,
                'vars': <String, Object?>{},
              },
            },
            'type': 'scroll',
            'direction': 'vertical',
            'padding': 16,
            'gap': 12,
            'children': [
              {
                'type': 'text',
                'text':
                    "='Headline=' + config.viewHeadline + ' | User=' + user.name + ' | Tab=' + view.tab + ' | Layout=' + view.layout",
              },
              {
                'visible': '=state.pinned != null',
                'type': 'text',
                'text': '=state.pinned',
              },
              {
                'type': 'grid',
                'min_tile_width': 220,
                'gap': 10,
                'children': [
                  {
                    'type': 'box',
                    'padding': 12,
                    'tap': {
                      'action': 'view-state',
                      'trail': 'Solar detail',
                      'back': true,
                      'vars': {'sub': 'solar'},
                    },
                    'child': {'type': 'text', 'text': 'Open solar sub-step'},
                  },
                  {
                    'type': 'box',
                    'padding': 12,
                    'child': {
                      'type': 'text',
                      'text': "='Sub=' + (state.sub ?? 'none')",
                    },
                  },
                ],
              },
            ],
          },
        ),
        'hello-world/hello-canvas': const PluginViewTemplate(
          id: 'hello-world/hello-canvas',
          pluginId: 'hello-world',
          template: {
            'type': 'box',
            'padding': 20,
            'child': {
              'type': 'text',
              'text':
                  "='Bleed=' + view.fullBleed + ' | Inset=' + view.headerInset",
            },
          },
        ),
      });
      return c;
    }

    Future<void> disposeContainer(AppContainer c) async {
      pluginViewTemplates.replaceAll(const {});
      await c.nativeDashboards.dispose();
      await c.users.dispose();
      c.pluginViews.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    }

    Widget wrap(AppContainer c, {Brightness brightness = Brightness.dark}) =>
        MaterialApp(
          theme: buildTheme(brightness),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          home: Scaffold(
            body: Stack(children: [PluginViewOverlay(container: c)]),
          ),
        );

    Future<void> place(AppContainer c, Map<String, Object?> layout) =>
        c.settings.setFromJson(defs.navCompassLayout.key, jsonEncode(layout));

    // Read as a plugin does, with no kiosk screen up.
    Future<Map<String, bool>> placed(AppContainer c) async {
      final result = await c.commands.execute('getPluginViews', const {});
      return {
        for (final view in (result.data! as List).cast<Map>())
          view['key'] as String: view['inCompass'] as bool,
      };
    }

    test('getPluginViews says which views the Compass layout holds', () async {
      final c = await createContainer();
      addTearDown(() => disposeContainer(c));
      expect(await placed(c), {
        'hello-board': false,
        'hello-template': false,
        'hello-canvas': false,
      });

      await place(c, {
        'center': {'kind': 'plugin_view', 'id': 'hello-world/hello-canvas'},
        'right': [
          {'kind': 'plugin_view', 'id': 'hello-world/hello-board'},
        ],
      });
      expect(await placed(c), {
        'hello-board': true,
        'hello-template': false,
        'hello-canvas': true,
      });

      await place(c, {
        'center': {'kind': 'dashboard', 'path': ''},
      });
      expect((await placed(c)).values, everyElement(isFalse));
    });

    test('a side view the active role cannot open is not in Compass', () async {
      final c = await createContainer();
      addTearDown(() => disposeContainer(c));
      await place(c, {
        'center': {'kind': 'dashboard', 'path': ''},
        'right': [
          {'kind': 'plugin_view', 'id': 'hello-world/hello-board'},
        ],
      });
      expect((await placed(c))['hello-board'], isTrue);

      // Kiosk Mode with nobody signed in is the Guest role, which has no
      // plugin views.
      await c.settings.set(defs.kioskEnabled, true);
      c.users.activeUser.value = KioskUser.guest;
      expect(c.users.canAdminister, isFalse);
      expect((await placed(c))['hello-board'], isFalse);
    });

    test('navigation.view follows Compass to a plugin view and away', () async {
      final c = await createContainer();
      addTearDown(() => disposeContainer(c));
      await place(c, {
        'center': {'kind': 'plugin_view', 'id': 'hello-world/hello-canvas'},
        'right': [
          {'kind': 'plugin_view', 'id': 'hello-world/hello-template'},
          {'kind': 'dashboard', 'path': ''},
        ],
      });
      final compass = CompassController(c)..start();
      final tracker = NavigationViewTracker(c, compass)..start();
      addTearDown(() {
        tracker.dispose();
        compass.dispose();
      });
      await compass.show(CompassSlot.center);
      final seen = <(String, String?)>[];
      final sub = c.bus.on<NavigationViewChanged>().listen(
        (e) => seen.add((e.view, e.id)),
      );
      addTearDown(sub.cancel);

      await compass.show(const CompassSlot(CompassArm.right));
      await compass.show(const CompassSlot(CompassArm.right, 1));
      await compass.show(CompassSlot.center);
      await pumpEventQueue();
      expect(seen, [
        ('plugin_view', 'hello-world/hello-template'),
        ('dashboard', null),
        ('plugin_view', 'hello-world/hello-canvas'),
      ]);
    });

    testWidgets(
      'renders standard chrome, tabs, header actions, sub-step trail and Back across tablet, short and phone sizes',
      (tester) async {
        final c = await createContainer();
        addTearDown(() => disposeContainer(c));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1200, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        c.pluginViews.showView('hello-world/hello-template');
        await tester.pumpWidget(wrap(c));
        await tester.pumpAndSettle();

        expect(find.text('HELLO PULSE'), findsOneWidget);
        expect(
          find.textContaining(
            'Headline=Kitchen Hub | User=Admin | Tab=summary | Layout=roomy',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('plugin-view-back')), findsNothing);
        expect(find.byKey(const ValueKey('plugin-view-close')), findsOneWidget);

        // Switch mode tab via header tab chip.
        await tester.tap(find.text('Metrics'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Tab=metrics'), findsOneWidget);

        // Trigger header action bound to root template actions.
        await tester.tap(find.text('Pin'));
        await tester.pumpAndSettle();
        expect(find.text('Pinned now'), findsOneWidget);

        // Drill into sub-step: trail appears in eyebrow and Back button mounts.
        await tester.tap(find.text('Open solar sub-step'));
        await tester.pumpAndSettle();
        expect(find.text('SOLAR DETAIL'), findsOneWidget);
        expect(find.text('Sub=solar'), findsOneWidget);
        expect(find.byKey(const ValueKey('plugin-view-back')), findsOneWidget);

        // Tap Back button: pops sub-step without closing the view.
        await tester.tap(find.byKey(const ValueKey('plugin-view-back')));
        await tester.pumpAndSettle();
        expect(find.text('SOLAR DETAIL'), findsNothing);
        expect(find.text('Sub=none'), findsOneWidget);
        expect(c.pluginViews.activeViewId.value, 'hello-world/hello-template');

        // Echo Show 5 short landscape (787x393) -> layout=short.
        tester.view.physicalSize = const Size(787, 393);
        await tester.pumpAndSettle();
        expect(find.textContaining('Layout=short'), findsOneWidget);

        // Narrow portrait phone (390x844) -> layout=narrow and primary action moves to FAB.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.textContaining('Layout=narrow'), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'full-bleed layout exposes non-zero headerInset and Compass center hides Close only for the center view',
      (tester) async {
        final c = await createContainer();
        final compass = CompassController(c)..start();
        addTearDown(() => disposeContainer(c));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1200, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await c.settings.setFromJson(
          defs.navCompassLayout.key,
          jsonEncode({
            'center': {
              'kind': 'plugin_view',
              'id': 'hello-world/hello-canvas',
            },
            'left': [
              {'kind': 'menu'},
            ],
          }),
        );
        await tester.pump();

        await tester.pumpWidget(wrap(c, brightness: Brightness.light));
        await tester.pumpAndSettle();

        expect(c.pluginViews.activeViewId.value, 'hello-world/hello-canvas');
        expect(find.textContaining('Bleed=true | Inset='), findsOneWidget);
        expect(find.textContaining('Inset=0'), findsNothing);
        // At Compass center, Close button is hidden.
        expect(find.byKey(const ValueKey('plugin-view-close')), findsNothing);

        // Opening a different plugin view on top of a plugin_view center keeps its Close button!
        c.pluginViews.showView('hello-world/hello-template');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('plugin-view-close')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        compass.dispose();
      },
    );
  });
}
