import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/ground_control/mine.dart'
    show Speaking, resolveMine;
import 'package:kiosk_satellite/managers/kiosk/kiosk_link.dart';
import 'package:kiosk_satellite/managers/kiosk/kiosk_manager.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/music_library/music_pick.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_conditions.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_users.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/managers/users/user_manager.dart';
import 'package:kiosk_satellite/managers/users/user_model.dart';
import 'package:kiosk_satellite/ui/calendar_editor.dart'
    show calendarCanDelete, calendarCanEdit;
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/profile_switcher_card.dart';
import 'package:kiosk_satellite/ui/profile_switcher.dart';
import 'package:kiosk_satellite/ui/users_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late CommandRegistry commands;
  late Logger log;
  late SettingsManager settings;

  Future<UserManager> bootUsers({
    List<Map<String, Object?>> gcPeople = const [],
    List<Map<String, Object?>> haStates = const [],
    List<MaUserRecord>? maUsers,
    Future<List<String>?> Function(String? userId)? fetchMaPlaylists,
    Future<String?> Function(String maUserId, String label)? createMaToken,
    HaAuthInfo? haAuthInfo,
    Duration idleUnit = const Duration(milliseconds: 40),
  }) async {
    SharedPreferences.setMockInitialValues({});
    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    if (maUsers != null || fetchMaPlaylists != null) {
      await settings.set(defs.sendspinMaUrl, 'https://192.168.1.20:8095');
      await settings.set(defs.sendspinMaToken, 'admin-ma-token');
    }
    final users = UserManager(
      bus,
      commands,
      log,
      settings,
      groundControlPeople: () => gcPeople,
      fetchHaStates: () async => haStates,
      fetchMaUsers: maUsers == null ? null : () async => maUsers,
      fetchMaPlaylists: fetchMaPlaylists,
      createMaToken: createMaToken,
      fetchHaAuthInfo: haAuthInfo == null ? null : () async => haAuthInfo,
      idleRevertUnit: idleUnit,
    );
    await users.init();
    return users;
  }

  group('UserManager roles and users', () {
    test('ships with Admin, Household, Restricted and Guest roles', () async {
      final users = await bootUsers();
      expect(
        users.roles.value.map((r) => r.id).toList(),
        ['admin', 'household', 'restricted', 'guest'],
      );
      expect(users.activeUser.value.id, defaultAdminUserId);
      expect(users.defaultUser.id, defaultAdminUserId);
      expect(users.multiUserConfigured, isTrue);
      expect(users.canAdminister, isTrue);

      // Sole admin user cannot be deleted or demoted to a non-admin role.
      final delSoleAdmin = await commands.execute('usersDeleteUser', {
        'id': defaultAdminUserId,
      });
      expect(delSoleAdmin.ok, isFalse);
      final demoteSoleAdmin = await commands.execute('usersSaveUser', {
        'id': defaultAdminUserId,
        'name': 'Admin',
        'roleId': 'household',
      });
      expect(demoteSoleAdmin.ok, isFalse);

      // Admin and Guest cannot be deleted.
      final delAdmin = await commands.execute('usersDeleteRole', {'id': 'admin'});
      expect(delAdmin.ok, isFalse);
      final delGuest = await commands.execute('usersDeleteRole', {'id': 'guest'});
      expect(delGuest.ok, isFalse);

      // Household and Restricted can be edited, renamed and deleted; custom
      // roles can be created.
      final addCustom = await commands.execute('usersSaveRole', {
        'name': 'Teenager',
        'permissions': {'cameras': false, 'intercom': true, 'apps': true},
      });
      expect(addCustom.ok, isTrue);
      expect(users.roles.value.any((r) => r.name == 'Teenager'), isTrue);

      final renameHousehold = await commands.execute('usersSaveRole', {
        'id': 'household',
        'name': 'Family',
        'permissions': {'cameras': true, 'unlockLockdown': true},
      });
      expect(renameHousehold.ok, isTrue);
      expect(users.roleById('household').name, 'Family');

      final delRestricted = await commands.execute('usersDeleteRole', {
        'id': 'restricted',
      });
      expect(delRestricted.ok, isTrue);
      expect(users.roles.value.any((r) => r.id == 'restricted'), isFalse);
      await users.dispose();
    });

    test('imports Home Assistant person entities and links Ground Control', () async {
      final users = await bootUsers(
        gcPeople: const [
          {
            'id': 'gc_alex',
            'name': 'Alex',
            'color': '#3B82F6',
            'things': {
              'person': 'person.alex',
              'calendar': 'calendar.alex',
              'todo_list': 'todo.alex',
              'playlist': 'Alex Mix',
            },
          },
          {
            'id': 'gc_sam',
            'name': 'sam',
          },
        ],
        haStates: const [
          {
            'entity_id': 'person.alex',
            'state': 'home',
            'attributes': {
              'friendly_name': 'Alex',
              'user_id': 'ha_user_1',
              'entity_picture': '/api/image/serve/alex.jpg',
            },
          },
          {
            'entity_id': 'person.sam',
            'state': 'away',
            'attributes': {
              'friendly_name': 'Sam',
              'user_id': 'ha_user_2',
            },
          },
        ],
      );
      await settings.set(defs.haUrl, 'http://ha.local:8123');
      await settings.set(defs.haToken, 'sys_tok');

      final imported = await commands.execute('usersImportHaPersons', const {});
      expect(imported.ok, isTrue);
      expect((imported.data as Map)['added'], 2);
      expect(users.users.value.length, 2);

      // First imported user becomes Admin when none existed; second becomes Household.
      final alex = users.users.value.firstWhere((u) => u.name == 'Alex');
      final sam = users.users.value.firstWhere((u) => u.name == 'Sam');
      expect(alex.roleId, adminRoleId);
      expect(alex.personEntity, 'person.alex');
      expect(alex.haUserId, 'ha_user_1');
      expect(alex.groundControlId, 'gc_alex');
      expect(alex.calendars, ['calendar.alex']);
      expect(alex.todoList, 'todo.alex');
      expect(alex.playlist, 'Alex Mix');
      expect(users.userForGroundControlId('gc_alex')?.id, alex.id);
      expect(sam.roleId, householdRoleId);
      expect(sam.groundControlId, 'gc_sam');
      expect(users.userForGroundControlId('gc_sam')?.id, sam.id);

      // Guest supports shared-session overrides (dashboard, HA/MA tokens and MA account)
      // while keeping its fixed Guest name, Guest role and no PIN, and cannot be deleted.
      final editGuest = await commands.execute('usersSaveUser', {
        'id': 'guest',
        'name': 'Visitor',
        'roleId': 'admin',
        'pin': '1234',
        'dashboard': 'ks://dashboard/guest-home',
        'musicAssistantUserId': 'ma_guest',
        'haToken': 'guest_ha_secret',
        'maToken': 'guest_ma_secret',
      });
      expect(editGuest.ok, isTrue);
      expect(users.guestUser.name, 'Guest');
      expect(users.guestUser.roleId, guestRoleId);
      expect(users.guestUser.dashboard, 'ks://dashboard/guest-home');
      expect(users.guestUser.musicAssistantUserId, 'ma_guest');
      expect(users.hasPin('guest'), isFalse);
      expect(users.haTokenOf('guest'), 'guest_ha_secret');
      expect(users.maTokenOf('guest'), 'guest_ma_secret');
      // Editing another user preserves Guest's saved HA and MA tokens.
      final touchSam = await commands.execute('usersSaveUser', {
        'id': sam.id,
        'name': sam.name,
        'roleId': sam.roleId,
        'maToken': 'sam_ma_secret',
      });
      expect(touchSam.ok, isTrue);
      expect(users.haTokenOf('guest'), 'guest_ha_secret');
      expect(users.maTokenOf('guest'), 'guest_ma_secret');

      final delGuest = await commands.execute('usersDeleteUser', {'id': 'guest'});
      expect(delGuest.ok, isFalse);
      await users.dispose();
    });

    test('protects secrets as write-only, enforces PIN on switch and reverts on idle', () async {
      final users = await bootUsers(idleUnit: const Duration(milliseconds: 30));
      await settings.set(defs.usersDefaultProfile, guestUserId);
      users.switchActiveUser(guestUserId);

      final saveAdmin = await commands.execute('usersSaveUser', {
        'name': 'Javier',
        'roleId': 'admin',
        'pin': '4242',
        'haToken': 'javier_ha_secret',
        'maToken': 'javier_ma_secret',
        'requirePinToSwitch': true,
      });
      expect(saveAdmin.ok, isTrue);
      final javier = users.users.value.firstWhere((u) => u.name == 'Javier');

      // Status reports boolean flags only, never the raw secrets.
      final status = (await commands.execute('usersStatus', const {})).data as Map;
      final userMeta = (status['users'] as List)
          .cast<Map>()
          .firstWhere((m) => m['id'] == javier.id);
      expect(userMeta['hasPin'], isTrue);
      expect(userMeta['hasHaToken'], isTrue);
      expect(userMeta['hasMaToken'], isTrue);
      expect(userMeta.containsKey('pin'), isFalse);
      expect(userMeta.containsKey('haToken'), isFalse);
      expect(userMeta.containsKey('maToken'), isFalse);

      // Switching without PIN or wrong PIN fails.
      final noPin = await commands.execute('usersSwitchActive', {'userId': javier.id});
      expect(noPin.ok, isFalse);
      expect(noPin.error, 'pin_required');

      final badPin = await commands.execute('usersSwitchActive', {
        'userId': javier.id,
        'pin': '0000',
      });
      expect(badPin.ok, isFalse);
      expect(badPin.error, 'wrong_pin');

      final okSwitch = await commands.execute('usersSwitchActive', {
        'userId': javier.id,
        'pin': '4242',
      });
      expect(okSwitch.ok, isTrue);
      expect(users.activeUser.value.id, javier.id);
      expect(users.canAdminister, isTrue);

      // Reverts back to Guest after 1 idle unit (1 minute setting = 30ms in test).
      await settings.set(defs.usersIdleRevertMinutes, '1');
      users.noteInteraction();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(users.activeUser.value.id, guestUserId);
      expect(users.canAdminister, isFalse);
      await users.dispose();
    });

    test(
      'lists Music Assistant users, mints personal MA tokens and auto-matches on HA import',
      () async {
        final mintedFor = <String>[];
        final users = await bootUsers(
          haStates: const [
            {
              'entity_id': 'person.maya',
              'attributes': {'friendly_name': 'Maya', 'user_id': 'ha_maya'},
            },
          ],
          maUsers: const [
            (
              userId: 'ma_xavier',
              username: 'xavier',
              displayName: 'Xavier',
              role: 'admin',
            ),
            (
              userId: 'ma_maya',
              username: 'maya',
              displayName: 'Maya',
              role: 'user',
            ),
          ],
          createMaToken: (maUserId, label) async {
            mintedFor.add('$maUserId:$label');
            return 'minted-jwt-$maUserId';
          },
        );

        final listRes = await commands.execute('usersMaUsers', const {});
        expect(listRes.ok, isTrue);
        final listData = listRes.data as Map;
        expect(listData['configured'], isTrue);
        expect(listData['canListUsers'], isTrue);
        expect((listData['users'] as List).length, 2);

        // Saving a user with musicAssistantUserId automatically mints their personal MA token.
        final saveRes = await commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'musicAssistantUserId': 'ma_xavier',
        });
        expect(saveRes.ok, isTrue);
        final xavier = users.users.value.firstWhere((u) => u.name == 'Xavier');
        expect(xavier.musicAssistantUserId, 'ma_xavier');
        expect(users.maTokenOf(xavier.id), 'minted-jwt-ma_xavier');

        // Importing person.maya matches ma_maya and mints her token automatically too.
        final impRes = await commands.execute('usersImportHaPersons', const {});
        expect(impRes.ok, isTrue);
        final maya = users.users.value.firstWhere((u) => u.name == 'Maya');
        expect(maya.musicAssistantUserId, 'ma_maya');
        expect(users.maTokenOf(maya.id), 'minted-jwt-ma_maya');
        expect(mintedFor.length, 2);

        // Clearing MA token via clearMaToken works cleanly.
        await commands.execute('usersSaveUser', {
          'id': xavier.id,
          'name': 'Xavier',
          'roleId': 'admin',
          'musicAssistantUserId': 'ma_xavier',
          'clearMaToken': true,
        });
        expect(users.hasMaToken(xavier.id), isFalse);
        await users.dispose();
      },
    );

    test('verifies personal PINs for Kiosk Mode and Lockdown Mode', () async {
      final users = await bootUsers();
      final kiosk = KioskManager(bus, commands, log, settings)..users = users;

      await commands.execute('usersSaveUser', {
        'name': 'Admin Owner',
        'roleId': 'admin',
        'pin': '1111',
      });
      await commands.execute('usersSaveUser', {
        'name': 'Family Member',
        'roleId': 'household',
        'pin': '2222',
      });
      await settings.set(defs.kioskPin, '9999');

      // Kiosk Mode requires Admin PIN or device PIN; Household PIN is refused.
      expect(kiosk.pinRequiredFor(lockdown: false), isTrue);
      expect(kiosk.verifyUnlockPin('2222', lockdown: false).ok, isFalse);
      final adminUnlock = kiosk.verifyUnlockPin('1111', lockdown: false);
      expect(adminUnlock.ok, isTrue);
      expect(adminUnlock.user?.name, 'Admin Owner');
      expect(kiosk.verifyUnlockPin('9999', lockdown: false).ok, isTrue);

      // Lockdown Mode allows Household role because unlockLockdown is true on Household.
      final memberLockdown = kiosk.verifyUnlockPin('2222', lockdown: true);
      expect(memberLockdown.ok, isTrue);
      expect(memberLockdown.user?.name, 'Family Member');
      await users.dispose();
    });
  });

  group('ks://profile links and KioskDrawer role filtering', () {
    test('parses ks://profile and ks://users links', () {
      expect(kioskLinkAction('ks://profile'), {'type': 'profile_switcher'});
      expect(kioskLinkAction('ks://users'), {'type': 'profile_switcher'});
      expect(kioskLinkAction('ks://profile/guest'), {
        'type': 'profile_switcher',
        'userId': 'guest',
      });
      expect(kioskLinkAction('ks://users/u_alex'), {
        'type': 'profile_switcher',
        'userId': 'u_alex',
      });
    });

    test('filters drawer items by active user role when multi-user is configured', () async {
      SharedPreferences.setMockInitialValues({});
      final c = AppContainer();
      await c.settings.init();
      await c.users.init();

      await c.commands.execute('usersSaveUser', {
        'name': 'Admin',
        'roleId': 'admin',
      });
      await c.commands.execute('usersSaveUser', {
        'name': 'Kid',
        'roleId': 'restricted',
      });
      final admin = c.users.users.value.firstWhere((u) => u.name == 'Admin');
      final kid = c.users.users.value.firstWhere((u) => u.name == 'Kid');

      // Starts on the seeded Admin user; switching to Guest hides Settings and Calendar when restricted.
      expect(c.users.activeUser.value.id, defaultAdminUserId);
      c.users.switchActiveUser(guestUserId);
      expect(c.users.activeUser.value.id, guestUserId);
      final guestItems = KioskDrawer.visibleItems(c, restricted: true);
      expect(guestItems, isNot(contains('settings')));
      expect(guestItems, isNot(contains('calendar')));
      expect(guestItems, contains('alarms'));

      // Under Restricted (Kid), Calendar is allowed while Settings stays hidden.
      c.users.switchActiveUser(kid.id, bypassPin: true);
      final kidItems = KioskDrawer.visibleItems(c, restricted: true);
      expect(kidItems, contains('calendar'));
      expect(kidItems, isNot(contains('settings')));

      // Under Admin, non-admin Quick Controls items remain allowed while Settings stays locked when restricted=true and opens when restricted=false.
      c.users.switchActiveUser(admin.id, bypassPin: true);
      final adminRestrictedItems = KioskDrawer.visibleItems(c, restricted: true);
      expect(adminRestrictedItems, contains('calendar'));
      expect(adminRestrictedItems, isNot(contains('settings')));
      final adminUnlockedItems = KioskDrawer.visibleItems(c, restricted: false);
      expect(adminUnlockedItems, contains('settings'));
      await c.users.dispose();
    });
  });

  testWidgets('ProfileSwitcherCard renders compact and chips layouts', (tester) async {
    final localBus = EventBus();
    final localLog = Logger();
    final localCommands = CommandRegistry(localLog);
    final fakeUsers = _FakeDashboardUsers();

    final dashManager = NativeDashboardManager(
      localBus,
      localCommands,
      localLog,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      socket: _NoopDashboardSocket(localLog),
    )..users = fakeUsers;

    final compactCard = DashboardCard.fromJson(
      const {'type': 'profile-switcher', 'name': 'Who is here'},
      '0',
    );
    final chipsCard = DashboardCard.fromJson(
      const {
        'type': 'profile-switcher',
        'layout': 'chips',
        'name': 'Active profile',
      },
      '1',
    );

    final metrics = DashboardMetrics.of(ScreenClass.regular);
    expect(cardAutoHeight(compactCard, 360, metrics), metrics.rowHeight);
    expect(compactCard.autoHeight, isTrue);
    expect(chipsCard.autoHeight, isTrue);

    for (final skin in const ['default', 'glass']) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) {
              final theme = DashboardTheme.of(context, id: skin);
              final skinMetrics = theme.cardRadius == null
                  ? metrics
                  : metrics.withRadius(theme.cardRadius!);
              final scope = CardScope(dashManager, theme, skinMetrics);
              return Scaffold(
                body: Column(
                  children: [
                    SizedBox(
                      width: 360,
                      height: skinMetrics.rowHeight,
                      child: ProfileSwitcherCard(
                        card: compactCard,
                        scope: scope,
                      ),
                    ),
                    SizedBox(
                      width: 480,
                      child: ProfileSwitcherCard(
                        card: chipsCard,
                        scope: scope,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('Who is here'), findsOneWidget);
      expect(find.text('Active profile'), findsOneWidget);
      expect(find.text('Alex'), findsWidgets);
      expect(find.text('Guest'), findsWidgets);
    }

    await tester.tap(find.text('Alex').first);
    await tester.pump();
    expect(fakeUsers.activeUser.name, 'Alex');
  });

  testWidgets(
    'Full-screen Profile Switcher handles PIN keypad and transition curtain',
    (tester) async {
      late AppContainer container;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        container = AppContainer();
        await container.settings.init();
        await container.settings.set(defs.usersIdleRevertMinutes, '0');
        await container.users.init();
        await container.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'pin': '4210',
          'requirePinToSwitch': true,
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Leo',
          'roleId': 'household',
          'requirePinToSwitch': false,
        });
      });
      addTearDown(() => tester.runAsync(() => container.users.dispose()));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showProfileSwitcherDialog(context, container),
                  child: const Text('Open Switcher'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Open switcher and pick unlocked Leo: curtain holds briefly then closes.
      await tester.tap(find.text('Open Switcher'));
      await tester.pumpAndSettle();
      expect(find.text("Who's using this kiosk?"), findsOneWidget);
      expect(find.text('Xavier'), findsOneWidget);
      expect(find.text('Leo'), findsOneWidget);

      await tester.tap(find.text('Leo'));
      await tester.pump();
      expect(container.users.activeUser.value.name, 'Leo');
      expect(find.text('Switching to Leo...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text("Who's using this kiosk?"), findsNothing);

      // 2. Open switcher and pick PIN-locked Xavier: inline touch keypad unlocks.
      await tester.tap(find.text('Open Switcher'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xavier'));
      await tester.pumpAndSettle();
      expect(find.text('Enter personal PIN to switch'), findsOneWidget);

      // Wrong 4-digit PIN shows Wrong PIN and stays on keypad.
      for (final d in ['1', '1', '1', '1']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      expect(find.text('Wrong PIN'), findsOneWidget);
      expect(container.users.activeUser.value.name, 'Leo');

      // Correct 4-digit PIN switches behind the opaque curtain and closes.
      for (final d in ['4', '2', '1', '0']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      expect(container.users.activeUser.value.name, 'Xavier');
      expect(find.text('Switching to Xavier...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Switching to Xavier...'), findsNothing);
    },
  );

  test(
    'saves personal calendar, to-do list and playlist and overrides Ground Control mine resolution',
    () async {
      final queriedPlaylistsFor = <String?>[];
      final gcPeople = const [
        {
          'id': 'gc_xavier',
          'name': 'Xavier',
          'things': {
            'person': 'person.xavier',
            'calendar': 'calendar.old_gc',
            'todo_list': 'todo.old_gc',
            'playlist': 'Old GC Mix',
          },
        },
      ];
      final users = await bootUsers(
        gcPeople: gcPeople,
        fetchMaPlaylists: (uid) async {
          queriedPlaylistsFor.add(uid);
          return const ['Xavier Favorites', 'Late Night Coding'];
        },
      );

      final saved = await commands.execute('usersSaveUser', {
        'name': 'Xavier',
        'roleId': 'admin',
        'personEntity': 'person.xavier',
        'groundControlId': 'gc_xavier',
        'calendar': 'calendar.xavier',
        'todoList': 'todo.xavier_tasks',
        'playlist': 'Xavier Favorites',
      });
      expect(saved.ok, isTrue);
      final xavier = users.users.value.firstWhere((u) => u.name == 'Xavier');
      expect(xavier.calendars, ['calendar.xavier']);
      expect(xavier.todoList, 'todo.xavier_tasks');
      expect(xavier.playlist, 'Xavier Favorites');
      expect(xavier.groundControlId, 'gc_xavier');

      // Status reports primary calendar and explicit Ground Control ID.
      final st = (saved.data as Map)['users'] as List;
      final meta = st.cast<Map>().firstWhere((m) => m['id'] == xavier.id);
      expect(meta['calendar'], 'calendar.xavier');
      expect(meta['resolvedGroundControlId'], 'gc_xavier');
      expect(meta.containsKey('autoMatchedGroundControlName'), isFalse);

      // Playlists endpoint returns Music Assistant playlists for the user.
      final plRes = await commands.execute('usersMaPlaylists', {
        'userId': xavier.id,
      });
      expect(plRes.ok, isTrue);
      expect((plRes.data as Map)['playlists'], [
        'Xavier Favorites',
        'Late Night Coding',
      ]);
      expect(queriedPlaylistsFor, [xavier.id]);

      // Users & Roles overrides stale Ground Control things in resolveMine.
      const speaker = Speaking(
        id: 'gc_xavier',
        name: 'Xavier',
        by: 'voice',
        things: {
          'person': 'person.xavier',
          'calendar': 'calendar.old_gc',
          'todo_list': 'todo.old_gc',
          'playlist': 'Old GC Mix',
        },
      );
      for (final (thing, expected) in const [
        ('calendar', 'calendar.xavier'),
        ('todo_list', 'todo.xavier_tasks'),
        ('playlist', 'Xavier Favorites'),
      ]) {
        final r = resolveMine(
          thing,
          speaker,
          gcPeople,
          override: (s) {
            final u = users.userForSpeaker(s);
            return u == null ? null : users.personalThingOf(u, thing);
          },
          othersHave: users.anyUserHasThing(thing),
        );
        expect(r['status'], 'own');
        expect(r[thing == 'playlist' ? 'query' : 'entity'], expected);
      }

      expect(users.thingsForGroundControlId('gc_xavier'), {
        'person': 'person.xavier',
        'calendar': 'calendar.xavier',
        'todo_list': 'todo.xavier_tasks',
        'playlist': 'Xavier Favorites',
      });
      await users.dispose();
    },
  );

  testWidgets('UserEditSubpage renders grouped sections and creates a user', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    await container.settings.set(defs.usersIdleRevertMinutes, '0');
    await container.users.init();
    addTearDown(() async {
      await container.users.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: UserEditSubpage(container: container),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Progressive disclosure: Music Assistant and Ground Control stay hidden until configured,
    // and Require PIN when switching manually stays hidden until a PIN is entered.
    expect(find.text('Music Assistant'), findsNothing);
    expect(find.text('Ground Control'), findsNothing);
    expect(find.text('Require PIN when switching manually'), findsNothing);

    await container.settings.set(defs.sendspinMaUrl, 'http://ma.local:8095');
    await container.settings.set(defs.sendspinMaToken, 'ma-token');
    await container.settings.set(defs.groundControlEnabled, true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: UserEditSubpage(container: container),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify all 7 feature-based section headings in order, with Ground Control after Music Assistant.
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Dashboards'), findsOneWidget);
    expect(find.text('Home Assistant'), findsOneWidget);
    expect(find.text('Calendar & To-do'), findsOneWidget);
    expect(find.text('Music Assistant'), findsOneWidget);
    expect(find.text('Ground Control'), findsOneWidget);

    final maDy = tester.getTopLeft(find.text('Music Assistant')).dy;
    final gcDy = tester.getTopLeft(find.text('Ground Control')).dy;
    expect(gcDy, greaterThan(maDy));

    // Enter name and tap Create user.
    await tester.enterText(find.byType(TextField).first, 'Maya');
    await tester.pump();
    await tester.tap(find.text('Create user').first);
    await tester.pumpAndSettle();

    expect(container.users.users.value.length, 2);
    final createdMaya = container.users.users.value.firstWhere(
      (u) => u.name == 'Maya',
    );
    expect(createdMaya.name, 'Maya');

    // Open UserEditSubpage for existing user with a PIN: no Save/Cancel buttons, summary shows only role + person, and edits auto-save live.
    await container.commands.execute('usersSaveUser', {
      'id': createdMaya.id,
      'name': 'Maya',
      'roleId': 'admin',
      'personEntity': 'person.maya',
      'calendar': 'calendar.maya',
      'todoList': 'todo.maya',
      'pin': '1234',
      'requirePinToSwitch': false,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: UserEditSubpage(
              container: container,
              userId: createdMaya.id,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Admin · person.maya'), findsOneWidget);

    // Toggle Require PIN when switching manually -> auto-saves immediately without clicking Save.
    await tester.tap(find.text('Require PIN when switching manually'));
    await tester.pumpAndSettle();
    expect(container.users.userById(createdMaya.id)!.requirePinToSwitch, isTrue);
  });

  testWidgets(
    'Import from Home Assistant dialog lets user confirm Admin role without alphabetical assumption on Echo Show 5',
    (tester) async {
      // Echo Show 5 landscape resolution (787x393) to verify fluid layout with zero overflow.
      tester.view.physicalSize = const Size(787, 393);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      await container.settings.set(defs.usersIdleRevertMinutes, '0');
      container.users.debugSetHaHooks(
        fetchHaStates: () async => const [
          {
            'entity_id': 'person.alice',
            'state': 'home',
            'attributes': {'friendly_name': 'Alice'},
          },
          {
            'entity_id': 'person.dima',
            'state': 'home',
            'attributes': {'friendly_name': 'Dima'},
          },
        ],
        fetchHaAuthInfo: () async =>
            (currentUserId: null, adminUserIds: const <String>{}),
      );
      await container.users.init();
      addTearDown(() async {
        await container.users.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: UsersSettingsPanel(container: container),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Import from Home Assistant'));
      await tester.tap(find.text('Import from Home Assistant'));
      await tester.pumpAndSettle();

      // With no HA token owner or HA admin match across multiple people, both start as Household,
      // the prompt asks to choose at least one Admin user and Import is disabled.
      expect(find.text('Choose at least one Admin user.'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Household'), findsNWidgets(2));
      final importBtnBefore = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Import'),
      );
      expect(importBtnBefore.onPressed, isNull);

      // Tap Dima's Household chip (the second row) to promote Dima to Admin.
      await tester.tap(find.widgetWithText(ActionChip, 'Household').at(1));
      await tester.pumpAndSettle();

      expect(find.text('Choose at least one Admin user.'), findsNothing);
      final importBtnAfter = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Import'),
      );
      expect(importBtnAfter.onPressed, isNotNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();

      final alice = container.users.users.value.firstWhere(
        (u) => u.name == 'Alice',
      );
      final dima = container.users.users.value.firstWhere(
        (u) => u.name == 'Dima',
      );
      expect(alice.roleId, householdRoleId);
      expect(dima.roleId, adminRoleId);
      expect(container.users.defaultUser.id, dima.id);
    },
  );

  test(
    'enforces switchProfiles permission defaults on Admin, Household, Guest and Restricted',
    () async {
      final users = await bootUsers();

      // Check seeded defaults: Admin, Household and Guest allow switching; Restricted disables it.
      expect(users.roleById('admin').permissions.switchProfiles, isTrue);
      expect(users.roleById('household').permissions.switchProfiles, isTrue);
      expect(users.roleById('guest').permissions.switchProfiles, isTrue);
      expect(users.roleById('restricted').permissions.switchProfiles, isFalse);

      await commands.execute('usersSaveUser', {
        'name': 'Xavier',
        'roleId': 'admin',
      });
      await commands.execute('usersSaveUser', {
        'name': 'Leo',
        'roleId': 'restricted',
      });
      final leo = users.users.value.firstWhere((u) => u.name == 'Leo');

      // Default active user is seeded Admin; switching to Guest keeps switchProfiles = true -> switcher is shown and openProfileSwitcher succeeds.
      expect(users.activeUser.value.id, defaultAdminUserId);
      expect(users.switchActiveUser(guestUserId), isNull);
      expect(users.activeUser.value.id, guestUserId);
      expect(users.activeCanSwitchProfiles, isTrue);
      expect(users.showSwitcherInMenus, isTrue);
      expect((await commands.execute('openProfileSwitcher', const {})).ok, isTrue);

      // Switching to Leo (Restricted, switchProfiles = false) hides the switcher and blocks openProfileSwitcher.
      expect(users.switchActiveUser(leo.id), isNull);
      expect(users.activeCanSwitchProfiles, isFalse);
      expect(users.showSwitcherInMenus, isFalse);
      expect(
        (await commands.execute('openProfileSwitcher', const {})).ok,
        isFalse,
      );

      // Guest role can also turn switchProfiles off for guest-only rooms.
      await commands.execute('usersSaveRole', {
        'id': 'guest',
        'name': 'Guest',
        'permissions': {'switchProfiles': false, 'dashboards': true},
      });
      expect(users.switchActiveUser(guestUserId), isNull);
      expect(users.activeCanSwitchProfiles, isFalse);
      expect(users.showSwitcherInMenus, isFalse);
      await users.dispose();
    },
  );

  testWidgets(
    'adapts UserEditSubpage, Profile Switcher PIN pad and Compass pill across S8, Echo Show 8, Echo Show 5 and phones without overflow',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;

      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      await container.settings.set(defs.usersIdleRevertMinutes, '0');
      await container.users.init();
      addTearDown(() async {
        await container.users.dispose();
      });

      await container.commands.execute('usersSaveUser', {
        'name': 'Xavier',
        'roleId': 'admin',
        'personEntity': 'person.xavier',
        'calendar': 'calendar.xavier_long_personal_calendar',
        'todoList': 'todo.xavier_long_personal_tasks',
        'pin': '2580',
        'requirePinToSwitch': true,
      });
      await container.commands.execute('usersSaveUser', {
        'name': 'Maya',
        'roleId': 'household',
      });
      final xavier = container.users.users.value.first;

      const targetSizes = <Size>[
        Size(1200, 800), // Samsung S8 landscape
        Size(800, 1200), // Samsung S8 portrait
        Size(960, 800), // Echo Show 8 landscape
        Size(800, 960), // Echo Show 8 portrait
        Size(787, 393), // Echo Show 5 landscape (ultra-short height)
        Size(393, 787), // Echo Show 5 portrait
        Size(360, 800), // Phone portrait
        Size(800, 360), // Phone landscape (ultra-short height)
      ];

      for (final sz in targetSizes) {
        tester.view.physicalSize = sz;

        // 1. UserEditSubpage + narrow Compass header row
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Kiosk Satellite',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        CompassProfileSwitcherPill(container: container),
                        const SizedBox(width: 8),
                        const Icon(Icons.lock_outline),
                        const SizedBox(width: 8),
                        const Icon(Icons.dark_mode_outlined),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: UserEditSubpage(
                        container: container,
                        userId: xavier.id,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Subpage at $sz');
      }

      // 2. Specifically verify full-screen Profile Switcher + side-by-side PIN pad on Echo Show 5 (787x393)
      tester.view.physicalSize = const Size(787, 393);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => showProfileSwitcherDialog(ctx, container),
                child: const Text('Open Switcher'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Switcher'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text("Who's using this kiosk?"), findsOneWidget);

      // Tap PIN-protected Xavier and confirm the side-by-side keypad fits inside 393px height so '0' is on-screen without scrolling.
      await tester.tap(find.text('Xavier'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final zeroBottom = tester.getBottomRight(find.text('0')).dy;
      expect(zeroBottom, lessThanOrEqualTo(393.0));

      // Close switcher cleanly.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
    },
  );

  test(
    'resolveMaTokenForPicker mints and caches token for picked Music Assistant user and reuses it on save',
    () async {
      final mintedCalls = <String>[];
      final users = await bootUsers(
        createMaToken: (maUserId, label) async {
          mintedCalls.add(maUserId);
          return 'tok_for_$maUserId';
        },
      );

      // Picking a Music Assistant user on an unsaved form resolves and caches their personal token.
      final tok1 = await users.resolveMaTokenForPicker(maUserId: 'ma_maya');
      expect(tok1, 'tok_for_ma_maya');
      final tok2 = await users.resolveMaTokenForPicker(maUserId: 'ma_maya');
      expect(tok2, 'tok_for_ma_maya');
      expect(mintedCalls, ['ma_maya']);

      // Manual token typed in the form takes precedence without minting.
      final manual = await users.resolveMaTokenForPicker(
        maUserId: 'ma_maya',
        maToken: 'manual_tok_override',
      );
      expect(manual, 'manual_tok_override');

      // Saving Maya reuses the cached minted token rather than minting a second one.
      final saved = await commands.execute('usersSaveUser', {
        'name': 'Maya',
        'roleId': 'household',
        'musicAssistantUserId': 'ma_maya',
        'playlist': 'Maya Morning',
      });
      expect(saved.ok, isTrue);
      expect(mintedCalls, ['ma_maya']);
      final maya = users.users.value.firstWhere((u) => u.name == 'Maya');
      expect(users.maTokenOf(maya.id), 'tok_for_ma_maya');

      // Invalid PINs are rejected cleanly.
      final badPin = await commands.execute('usersSaveUser', {
        'id': maya.id,
        'name': 'Maya',
        'pin': '12',
      });
      expect(badPin.ok, isFalse);
      expect(badPin.error, contains('4 to 8 digit PIN'));
    },
  );

  test(
    'Phase 2: effectiveStartUrl, effectiveHaWebToken, effectiveMaToken and active-user Calendar/To-do focus follow active user',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      await container.settings.set(defs.haUrl, 'http://ha.local:8123');
      await container.settings.set(defs.haToken, 'main_ha_token');
      await container.settings.set(
        defs.startUrl,
        'http://ha.local:8123/lovelace/default',
      );
      await container.settings.set(defs.sendspinMaUrl, 'http://ma.local:8095');
      await container.settings.set(defs.sendspinMaToken, 'main_ma_token');
      await container.settings.set(defs.usersIdleRevertMinutes, '0');
      await container.settings.set(
        defs.calendarCalendars,
        encodeCalendars([
          const CalendarSource(
            entity: 'calendar.family',
            name: 'Family',
            color: '72,130,132',
            on: true,
          ),
          const CalendarSource(
            entity: 'calendar.maya',
            name: 'Maya',
            color: '138,90,156',
            on: true,
          ),
        ]),
      );
      await container.users.init();
      await container.calendar.init();
      await container.todo.init();
      container.todo.feed(
        lists: const [
          TodoDirectoryEntry(entity: 'todo.shopping', name: 'Shopping'),
          TodoDirectoryEntry(entity: 'todo.maya', name: 'Maya Tasks'),
        ],
        items: const {},
      );
      addTearDown(() async {
        await container.todo.dispose();
        await container.calendar.dispose();
        await container.users.dispose();
      });

      // Initially Guest: falls back to main HA/MA tokens and default start URL.
      expect(container.effectiveHaWebToken, 'main_ha_token');
      expect(container.effectiveMaToken, 'main_ma_token');
      expect(
        container.effectiveStartUrl,
        'http://ha.local:8123/lovelace/default',
      );
      expect(container.calendar.focus.value.isEmpty, isTrue);

      // Save Maya with personal dashboard, HA token, MA token, calendar and to-do list, plus Alex without personal tokens.
      await container.commands.execute('usersSaveUser', {
        'name': 'Maya',
        'roleId': 'household',
        'dashboard': 'lovelace/maya',
        'haToken': 'maya_personal_ha_token',
        'maToken': 'maya_personal_ma_token',
        'calendar': 'calendar.maya',
        'todoList': 'todo.maya',
      });
      await container.commands.execute('usersSaveUser', {
        'name': 'Alex',
        'roleId': 'admin',
        'dashboard': 'ks://dashboard/alex-office',
      });
      final maya = container.users.users.value.firstWhere(
        (u) => u.name == 'Maya',
      );
      final alex = container.users.users.value.firstWhere(
        (u) => u.name == 'Alex',
      );

      // Switch to Maya: personal Lovelace dashboard URL, HA token, MA token, Calendar focus and To-do startList activate.
      expect(container.users.switchActiveUser(maya.id), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(container.effectiveStartUrl, 'http://ha.local:8123/lovelace/maya');
      expect(container.browser.startUrl, 'http://ha.local:8123/lovelace/maya');
      expect(container.effectiveHaWebToken, 'maya_personal_ha_token');
      expect(container.effectiveMaToken, 'maya_personal_ma_token');
      expect(container.calendar.focus.value.lead, 'calendar.maya');
      expect(container.calendar.focus.value.leadName, 'Maya');
      expect(container.calendar.focus.value.leadId, isNull);
      expect(container.todo.startList(), 'todo.maya');

      // Switch to Alex (Native Dashboard, no personal tokens): WebView token falls back to main HA token and MA token falls back to main MA token.
      expect(
        container.users.switchActiveUser(alex.id, bypassPin: true),
        isNull,
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.effectiveStartUrl, 'ks://dashboard/alex-office');
      expect(container.effectiveHaWebToken, 'main_ha_token');
      expect(container.effectiveMaToken, 'main_ma_token');
      expect(container.calendar.focus.value.isEmpty, isTrue);
    },
  );

  test(
    'Phase 2: Native Dashboard active_user and active_role visibility conditions and Preview-as overrides',
    () {
      final base = VisibilityInputs(
        state: (_) => null,
        width: 1200,
        now: DateTime(2026, 12, 19, 10),
        activeUserId: 'u_maya',
        activeRoleId: 'household',
      );
      expect(
        conditionMet({
          'condition': 'active_user',
          'users': ['u_maya'],
        }, base),
        isTrue,
      );
      expect(
        conditionMet({
          'condition': 'active_user',
          'users': ['u_alex', 'guest'],
        }, base),
        isFalse,
      );
      expect(
        conditionMet({
          'condition': 'active_role',
          'roles': ['admin'],
        }, base),
        isFalse,
      );
      expect(
        conditionMet({
          'condition': 'active_role',
          'roles': ['household', 'admin'],
        }, base),
        isTrue,
      );

      // Preview-as overrides activeUser and activeRole cleanly.
      const preview = VisibilityPreview(
        activeUser: 'u_alex',
        activeRole: 'admin',
      );
      final overridden = preview.apply(base);
      expect(
        conditionMet({
          'condition': 'active_user',
          'users': ['u_alex'],
        }, overridden),
        isTrue,
      );
      expect(
        conditionMet({
          'condition': 'active_role',
          'roles': ['admin'],
        }, overridden),
        isTrue,
      );
    },
  );

  test(
    'Phase 2: Ground Control Vision Match automatic switching, PIN protection, ask prompt, touch guard and departure revert',
    () async {
      final gcPeople = const [
        {'id': 'gc_maya', 'name': 'Maya'},
        {'id': 'gc_xavier', 'name': 'Xavier'},
        {'id': 'gc_leo', 'name': 'Leo'},
      ];
      final users = await bootUsers(
        gcPeople: gcPeople,
        idleUnit: const Duration(seconds: 60),
      );
      // Enable Camera + Ground Control Vision Match Face Recognition so users.vision_switch is visible.
      await settings.set(defs.cameraEnabled, true);
      await settings.set(defs.groundControlEnabled, true);
      await settings.set(defs.groundControlAddress, 'http://gc.local:8765');
      await settings.set(defs.visionMatchEnabled, true);
      await settings.set(defs.visionMatchFaceRecognition, true);
      await settings.set(defs.usersVisionSwitch, 'auto');
      await settings.set(defs.usersVisionSwitchPin, false);
      await settings.set(defs.usersDefaultProfile, guestUserId);
      users.switchActiveUser(guestUserId);

      final switchedEvents = <FaceProfileSwitched>[];
      final promptEvents = <FaceProfilePromptRequested>[];
      final sub1 = bus.on<FaceProfileSwitched>().listen(switchedEvents.add);
      final sub2 = bus.on<FaceProfilePromptRequested>().listen(
        promptEvents.add,
      );
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      await commands.execute('usersSaveUser', {
        'name': 'Xavier',
        'roleId': 'admin',
        'groundControlId': 'gc_xavier',
        'pin': '4210',
        'requirePinToSwitch': true,
      });
      await commands.execute('usersSaveUser', {
        'name': 'Maya',
        'roleId': 'household',
        'groundControlId': 'gc_maya',
        'requirePinToSwitch': false,
      });
      await commands.execute('usersSaveUser', {
        'name': 'Leo',
        'roleId': 'restricted',
        'groundControlId': 'gc_leo',
        'requirePinToSwitch': false,
      });

      // 1. Unlocked Maya arrives -> switches automatically and reverts on departure.
      bus.publish(const FaceArrived(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Maya');
      expect(switchedEvents.length, 1);
      expect(switchedEvents.single.name, 'Maya');

      bus.publish(const FaceLeft(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.isGuest, isTrue);

      // 2. PIN-protected Xavier arrives with usersVisionSwitchPin=false -> prompts instead of bypassing PIN.
      bus.publish(const FaceArrived(id: 'gc_xavier', name: 'Xavier'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.isGuest, isTrue);
      expect(promptEvents.length, 1);
      expect(promptEvents.single.name, 'Xavier');
      bus.publish(const FaceLeft(id: 'gc_xavier', name: 'Xavier'));
      await Future<void>.delayed(Duration.zero);

      // 3. Enable usersVisionSwitchPin=true -> PIN-protected Xavier switches automatically on arrival and reverts on FaceLeft!
      await settings.set(defs.usersVisionSwitchPin, true);
      bus.publish(const FaceArrived(id: 'gc_xavier', name: 'Xavier'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Xavier');

      bus.publish(const FaceLeft(id: 'gc_xavier', name: 'Xavier'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.isGuest, isTrue);

      // 4. Maya arrives, touches the screen and Leo walks past behind her -> anti-hijack guard keeps Maya active!
      bus.publish(const FaceArrived(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Maya');
      users.noteInteraction();
      bus.publish(const FaceArrived(id: 'gc_leo', name: 'Leo'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Maya');

      // 5. 'ask' mode emits prompt on live FaceInViewChanged (without requiring a new FaceArrived) and deduplicates consecutive frames.
      users.switchActiveUser('guest');
      await settings.set(defs.usersVisionSwitch, 'ask');
      await Future<void>.delayed(Duration.zero);
      promptEvents.clear();
      bus.publish(const FaceInViewChanged());
      await Future<void>.delayed(Duration.zero);
      bus.publish(const FaceInViewChanged(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      bus.publish(const FaceInViewChanged(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.isGuest, isTrue);
      expect(promptEvents.length, 1);
      expect(promptEvents.single.name, 'Maya');
      users.activateFromVisionPrompt(promptEvents.single.userId);
      expect(users.activeUser.value.name, 'Maya');

      // 6. Remote switch back to Guest while Maya is still in view immediately switches back when 'auto' mode is enabled.
      users.switchActiveUser('guest');
      await settings.set(defs.usersVisionSwitch, 'auto');
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Maya');

      // 6b. Manually switching away (including multi-hop Maya -> Leo -> Guest or Remote Admin switch)
      // while Maya remains continuously in camera view keeps Guest active until Maya leaves and re-enters.
      final leo = users.users.value.firstWhere((u) => u.name == 'Leo');
      users.switchActiveUser(leo.id, fromDeviceTouch: true);
      users.switchActiveUser('guest');
      bus.publish(const FaceInViewChanged(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.isGuest, isTrue);

      bus.publish(const FaceInViewChanged());
      await Future<void>.delayed(Duration.zero);
      bus.publish(const FaceInViewChanged(id: 'gc_maya', name: 'Maya'));
      await Future<void>.delayed(Duration.zero);
      expect(users.activeUser.value.name, 'Maya');

      // 7. CompassLayout.withPersonalDashboard swaps an explicit native_dashboard center to the active user's personal dashboard.
      const baseCompass = CompassLayout(
        center: CompassView('native_dashboard', path: 'home-small'),
        left: [CompassView.menu],
      );
      final guestCompass = baseCompass.withPersonalDashboard(
        nativePath: null,
        hasPersonalObjectOverride: false,
      );
      expect(guestCompass.center.path, 'home-small');
      final xavierCompass = baseCompass.withPersonalDashboard(
        nativePath: 'replace-test',
        hasPersonalObjectOverride: true,
      );
      expect(xavierCompass.center.kind, 'native_dashboard');
      expect(xavierCompass.center.path, 'replace-test');

      // 8. CompassLayout.whereSidesAllowed collapses disallowed views inward so menu moves from left[1] to left[0] with no empty slot.
      const twoLeft = CompassLayout(
        center: CompassView('native_dashboard', path: 'home-small'),
        left: [CompassView('app_launcher'), CompassView.menu],
      );
      final collapsed = twoLeft.whereSidesAllowed(
        (v) => v.isMenu || v.kind != 'app_launcher',
      );
      expect(collapsed.left, const [CompassView.menu]);
      expect(collapsed.slotOf(CompassView.menu), const CompassSlot(CompassArm.left, 0));
    },
  );

  group('Phase 3 voice routing, personal data privacy and getActiveUser', () {
    test(
      'enriches Voice Match speaking, extracts MusicPick playlist titles, switches profile by voice and selects HA voice tokens',
      () async {
        final users = await bootUsers(
          gcPeople: const [
            {'id': 'gc_xavier', 'name': 'Xavier'},
            {'id': 'gc_maya', 'name': 'Maya'},
          ],
        );
        await settings.set(defs.haToken, 'main_ha_token');

        final playlistPick = jsonEncode(
          MusicPick(
            source: 'ma',
            item: const LibraryItem(
              id: 'library://playlist/42',
              kind: LibraryKind.playlist,
              title: 'Xavier Focus Mix',
              raw: {'item_id': '42', 'uri': 'library://playlist/42'},
            ),
          ).toJson(),
        );

        await commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'groundControlId': 'gc_xavier',
          'personEntity': 'person.xavier',
          'calendars': ['calendar.xavier'],
          'todoList': 'todo.xavier',
          'playlist': playlistPick,
          'pin': '1234',
          'requirePinToSwitch': true,
          'haToken': 'xavier_ha_token',
        });
        await commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
          'groundControlId': 'gc_maya',
          'personEntity': 'person.maya',
          'calendars': ['calendar.maya'],
          'todoList': 'todo.maya',
          'playlist': 'Maya Chill',
          'haToken': 'maya_ha_token',
        });

        final xavier = users.users.value.firstWhere((u) => u.name == 'Xavier');
        final maya = users.users.value.firstWhere((u) => u.name == 'Maya');

        // MusicPick JSON yields both the decoded pick and the human playlist title.
        expect(users.personalPlaylistTitleOf(xavier), 'Xavier Focus Mix');
        expect(
          users.personalPlaylistPickOf(xavier)?.item?.id,
          'library://playlist/42',
        );
        expect(users.personalPlaylistTitleOf(maya), 'Maya Chill');
        expect(users.personalPlaylistPickOf(maya), isNull);

        // Voice Match recognized speaker gets enriched with Users & Roles fields.
        final enriched = users.effectiveSpeaking(
          const Speaking(id: 'gc_xavier', name: 'Xavier', by: 'voice'),
          voiceMatchActive: true,
        );
        expect(enriched, isNotNull);
        expect(enriched!.things['person'], 'person.xavier');
        expect(enriched.things['calendar'], 'calendar.xavier');
        expect(enriched.things['todo_list'], 'todo.xavier');
        expect(enriched.things['playlist'], 'Xavier Focus Mix');

        // When Voice Match is on and voice is unknown (null), do NOT guess active user.
        users.switchActiveUser(maya.id);
        expect(
          users.effectiveSpeaking(null, voiceMatchActive: true),
          isNull,
        );

        // When Voice Match is off, fall back to active non-Guest kiosk user.
        final fallback = users.effectiveSpeaking(
          null,
          voiceMatchActive: false,
        );
        expect(fallback, isNotNull);
        expect(fallback!.name, 'Maya');
        expect(fallback.by, 'active_user');
        expect(fallback.things['todo_list'], 'todo.maya');

        // Guest active with Voice Match off yields null so blueprints ask or list choices.
        users.switchActiveUser(guestUserId);
        expect(
          users.effectiveSpeaking(null, voiceMatchActive: false),
          isNull,
        );

        // Voice profile switching + HA voice token priority.
        await settings.set(defs.voiceEnabled, true);
        await settings.set(defs.groundControlEnabled, true);
        await settings.set(defs.voiceMatchEnabled, true);
        expect(users.effectiveHaVoiceToken(), 'main_ha_token');

        // Voice switch off -> active user stays Guest, but current speaker still supplies their HA token for the turn!
        bus.publish(
          const VoiceSpeakerChanged('Maya', id: 'gc_maya', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.isGuest, isTrue);
        expect(users.effectiveHaVoiceToken(), 'maya_ha_token');

        // A new unrecognized turn (empty name) clears the turn speaker token override.
        bus.publish(const VoiceSpeakerChanged(''));
        await Future<void>.delayed(Duration.zero);
        expect(users.effectiveHaVoiceToken(), 'main_ha_token');

        // Voice switch auto switches to non-PIN Maya, and blocks PIN-protected Xavier until usersVoiceSwitchPin is on.
        await settings.set(defs.usersVoiceSwitch, 'auto');
        bus.publish(
          const VoiceSpeakerChanged('Maya', id: 'gc_maya', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, maya.id);
        expect(users.effectiveHaVoiceToken(), 'maya_ha_token');

        bus.publish(
          const VoiceSpeakerChanged('Xavier', id: 'gc_xavier', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, maya.id);
        // Even without switching the UI profile to PIN-locked Xavier, Xavier's own voice turn uses his token.
        expect(users.effectiveHaVoiceToken(), 'xavier_ha_token');

        await settings.set(defs.usersVoiceSwitchPin, true);
        bus.publish(
          const VoiceSpeakerChanged('Xavier', id: 'gc_xavier', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, xavier.id);

        // getActiveUser returns safe public snapshot without secrets.
        final activeSnap =
            (await commands.execute('getActiveUser', const {})).data as Map;
        expect(activeSnap['id'], xavier.id);
        expect(activeSnap['name'], 'Xavier');
        expect(activeSnap['isGuest'], isFalse);
        expect(activeSnap['personEntity'], 'person.xavier');
        expect((activeSnap['role'] as Map)['id'], 'admin');
        expect(activeSnap.containsKey('pin'), isFalse);
        expect(activeSnap.containsKey('haToken'), isFalse);

        // In companion screen mode, CompanionSpeakerChanged switches profiles
        // with the same rules and arms idle revert without overriding the
        // local HA voice token, while local VoiceSpeakerChanged is ignored.
        users.switchActiveUser(guestUserId);
        await settings.set(defs.usersVoiceSwitchPin, false);
        // Outside companion mode, CompanionSpeakerChanged is ignored.
        bus.publish(
          const CompanionSpeakerChanged('Maya', id: 'gc_maya', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.isGuest, isTrue);

        await settings.set(defs.voiceCompanionMode, true);
        await Future<void>.delayed(Duration.zero);
        expect(users.effectiveHaVoiceToken(), 'main_ha_token');

        // Local VoiceSpeakerChanged is ignored while in companion screen mode.
        bus.publish(
          const VoiceSpeakerChanged('Maya', id: 'gc_maya', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.isGuest, isTrue);

        // CompanionSpeakerChanged switches to Maya, blocks PIN-locked Xavier
        // until usersVoiceSwitchPin is enabled, and reverts after idle timeout.
        bus.publish(
          const CompanionSpeakerChanged('Maya', id: 'gc_maya', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, maya.id);
        expect(users.effectiveHaVoiceToken(), 'maya_ha_token');

        bus.publish(
          const CompanionSpeakerChanged('Xavier', id: 'gc_xavier', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, maya.id);
        expect(users.effectiveHaVoiceToken(), 'maya_ha_token');

        await settings.set(defs.usersVoiceSwitchPin, true);
        bus.publish(
          const CompanionSpeakerChanged('Xavier', id: 'gc_xavier', by: 'voice'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(users.activeUser.value.id, xavier.id);

        await users.dispose();
      },
    );

    test(
      'keeps a users personal calendar and to-do list private per user while leaving unassigned and non-private items visible',
      () async {
        final users = await bootUsers();
        await commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'personEntity': 'person.xavier',
          'calendars': ['calendar.xavier_work'],
          'todoList': 'todo.xavier',
        });
        await commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
          'personEntity': 'person.maya',
          'calendars': ['calendar.maya'],
          'todoList': 'todo.maya',
        });
        final xavier = users.users.value.firstWhere((u) => u.name == 'Xavier');
        final maya = users.users.value.firstWhere((u) => u.name == 'Maya');

        const familyCal = CalendarSource(
          entity: 'calendar.family',
          name: 'Family',
          color: '59,130,246',
        );
        const xavierWorkCal = CalendarSource(
          entity: 'calendar.xavier_work',
          name: 'Xavier Work',
          color: '59,130,246',
        );
        const xavierPersonCal = CalendarSource(
          entity: 'calendar.xavier_personal',
          name: 'Xavier Personal',
          color: '59,130,246',
          person: 'person.xavier',
        );
        const mayaCal = CalendarSource(
          entity: 'calendar.maya',
          name: 'Maya',
          color: '236,72,153',
        );

        const shoppingTodo = TodoList(
          entity: 'todo.shopping',
          name: 'Shopping',
          color: '59,130,246',
        );
        const xavierTodo = TodoList(
          entity: 'todo.xavier',
          name: 'Xavier Tasks',
          color: '59,130,246',
        );
        const mayaTodo = TodoList(
          entity: 'todo.maya',
          name: 'Maya Tasks',
          color: '236,72,153',
        );

        bool calVisible(CalendarSource c) =>
            users.calendarVisibleToActiveUser(c.entity, person: c.person);
        bool todoVisible(TodoList l) =>
            users.todoListVisibleToActiveUser(l.entity, person: l.person);

        // Disabled by default -> Guest sees every calendar and to-do list.
        expect(calVisible(familyCal), isTrue);
        expect(calVisible(xavierWorkCal), isTrue);
        expect(calVisible(xavierPersonCal), isTrue);
        expect(calVisible(mayaCal), isTrue);
        expect(todoVisible(shoppingTodo), isTrue);
        expect(todoVisible(xavierTodo), isTrue);
        expect(todoVisible(mayaTodo), isTrue);

        // Xavier turns privacy on while Maya leaves hers off: Guest and Maya still see Maya's items, but not Xavier's.
        await commands.execute('usersSaveUser', {
          'id': xavier.id,
          'name': 'Xavier',
          'roleId': 'admin',
          'personEntity': 'person.xavier',
          'calendars': ['calendar.xavier_work'],
          'todoList': 'todo.xavier',
          'privateCalendarTodo': true,
        });
        expect(calVisible(familyCal), isTrue);
        expect(calVisible(xavierWorkCal), isFalse);
        expect(calVisible(xavierPersonCal), isFalse);
        expect(calVisible(mayaCal), isTrue);
        expect(todoVisible(shoppingTodo), isTrue);
        expect(todoVisible(xavierTodo), isFalse);
        expect(todoVisible(mayaTodo), isTrue);

        // Now Maya turns privacy on too: Guest sees only unassigned household items.
        await commands.execute('usersSaveUser', {
          'id': maya.id,
          'name': 'Maya',
          'roleId': 'household',
          'personEntity': 'person.maya',
          'calendars': ['calendar.maya'],
          'todoList': 'todo.maya',
          'privateCalendarTodo': true,
        });
        expect(calVisible(familyCal), isTrue);
        expect(calVisible(xavierWorkCal), isFalse);
        expect(calVisible(xavierPersonCal), isFalse);
        expect(calVisible(mayaCal), isFalse);
        expect(todoVisible(shoppingTodo), isTrue);
        expect(todoVisible(xavierTodo), isFalse);
        expect(todoVisible(mayaTodo), isFalse);

        // Xavier sees household items + both of his calendars (direct + person link) + his to-do list, not Maya's.
        users.switchActiveUser(xavier.id);
        expect(calVisible(familyCal), isTrue);
        expect(calVisible(xavierWorkCal), isTrue);
        expect(calVisible(xavierPersonCal), isTrue);
        expect(calVisible(mayaCal), isFalse);
        expect(todoVisible(shoppingTodo), isTrue);
        expect(todoVisible(xavierTodo), isTrue);
        expect(todoVisible(mayaTodo), isFalse);

        // Maya sees household items + her own calendar and to-do list, not Xavier's.
        users.switchActiveUser(maya.id);
        expect(calVisible(familyCal), isTrue);
        expect(calVisible(xavierWorkCal), isFalse);
        expect(calVisible(mayaCal), isTrue);
        expect(todoVisible(shoppingTodo), isTrue);
        expect(todoVisible(xavierTodo), isFalse);
        expect(todoVisible(mayaTodo), isTrue);

        await users.dispose();
      },
    );

    testWidgets(
      'KsEyebrow expands connected shade with other-users cluster and opens full-screen Profile Switcher across target sizes',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;

        SharedPreferences.setMockInitialValues({});
        final container = AppContainer();
        await container.settings.init();
        await container.settings.set(defs.usersIdleRevertMinutes, '0');
        await container.users.init();
        addTearDown(() async {
          await container.users.dispose();
        });

        Widget buildApp({bool allowSwitch = true, String? trail}) =>
            MaterialApp(
              home: KioskEyebrowProfileHost(
                container: container,
                child: Scaffold(
                  body: Stack(
                    children: [
                      Positioned(
                        top: 12,
                        left: 16,
                        child: KsEyebrow(
                          label: 'Calendar',
                          trail: trail,
                          compact: true,
                          allowProfileSwitch: allowSwitch,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );

        // Single-user mode: static eyebrow with no chevron button.
        tester.view.physicalSize = const Size(787, 393);
        await tester.pumpWidget(buildApp());
        expect(find.text('CALENDAR'), findsOneWidget);
        expect(find.byKey(const ValueKey('ks-eyebrow-switcher')), findsNothing);

        // Add household profiles so multi-user switching becomes available.
        await container.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'pin': '2468',
          'requirePinToSwitch': true,
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Leo',
          'roleId': 'restricted',
        });
        await tester.pump();
        expect(
          find.byKey(const ValueKey('ks-eyebrow-switcher')),
          findsOneWidget,
        );

        // Verify unfolding and collapsing across S8, Show 8, Show 5 and phones.
        const sizes = <Size>[
          Size(1200, 800),
          Size(960, 800),
          Size(787, 393),
          Size(360, 780),
          Size(780, 360),
        ];
        for (final size in sizes) {
          tester.view.physicalSize = size;
          await tester.pumpWidget(buildApp());
          await tester.pump();
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('ks-eyebrow-switcher')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('ks-eyebrow-open-switcher')),
            findsOneWidget,
          );
          expect(find.text('Admin'), findsOneWidget);
          expect(find.text('Switch user'), findsNothing);

          // Tapping outside collapses the shade cleanly.
          await tester.tapAt(Offset(size.width - 12, size.height - 12));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ks-eyebrow-open-switcher')),
            findsNothing,
          );
        }

        // Adding more users shows +N overflow in the cluster without overflow,
        // and tapping opens the full-screen Profile Switcher.
        await container.commands.execute('usersSaveUser', {
          'name': 'Sofia',
          'roleId': 'household',
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Nico',
          'roleId': 'household',
        });
        tester.view.physicalSize = const Size(787, 393);
        await tester.pumpWidget(buildApp());
        await tester.tap(find.byKey(const ValueKey('ks-eyebrow-switcher')));
        await tester.pumpAndSettle();
        expect(find.text('+4'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('ks-eyebrow-open-switcher')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ks-eyebrow-open-switcher')),
          findsNothing,
        );
        expect(find.text('Maya'), findsOneWidget);
        await tester.tap(find.text('Maya'));
        await tester.pumpAndSettle();
        expect(container.users.activeUser.value.name, 'Maya');

        // Sub-step trails and allowProfileSwitch=false keep the eyebrow static.
        await tester.pumpWidget(buildApp(trail: 'Set a timer'));
        await tester.pump();
        expect(find.byKey(const ValueKey('ks-eyebrow-switcher')), findsNothing);

        await tester.pumpWidget(buildApp(allowSwitch: false));
        await tester.pump();
        expect(find.byKey(const ValueKey('ks-eyebrow-switcher')), findsNothing);

        // Roles without switchProfiles also hide the chevron.
        final leo = container.users.users.value.firstWhere(
          (u) => u.name == 'Leo',
        );
        container.users.switchActiveUser(leo.id, bypassPin: true);
        await tester.pumpWidget(buildApp());
        await tester.pump();
        expect(find.byKey(const ValueKey('ks-eyebrow-switcher')), findsNothing);
      },
    );

    test(
      'resolves 3-state per-role feature overrides, libraryHidden and child capabilities live across users',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = AppContainer();
        await container.settings.init();
        await container.settings.set(defs.usersIdleRevertMinutes, '0');
        await container.settings.set(defs.librarySourcePicker, true);
        await container.settings.set(defs.librarySpeakerPill, true);
        await container.settings.set(defs.sendspinSpeakerPill, true);
        await container.settings.set(
          defs.libraryHidden,
          '{"ma":["category:audiobooks"]}',
        );
        await container.settings.set(defs.calendarAllowEdit, false);
        await container.settings.set(defs.calendarAllowDelete, false);
        await container.settings.set(defs.todoAllowEdit, true);
        await container.settings.set(defs.todoAllowDelete, false);
        await container.settings.set(
          defs.sendspinMaUrl,
          'http://192.168.1.20:8095',
        );
        await container.users.init();
        addTearDown(() async {
          await container.users.dispose();
        });

        await container.commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
        });
        await container.commands.execute('usersSaveUser', {
          'name': 'Kids',
          'roleId': 'restricted',
          'dashboard': 'ks://dashboard/kids',
        });

        // Admin role always keeps full access to everything.
        final saveAdmin = await container.commands.execute('usersSaveRole', {
          'id': 'admin',
          'name': 'Admin',
          'permissions': {'admin': false, 'calendarEdit': 'block'},
        });
        expect(saveAdmin.ok, isTrue);
        expect(container.users.roleById('admin').permissions, RolePermissions.all);

        // Customize Household: allow calendar editing and todo deleting, force
        // HA Kiosk Mode disabled, and allow Music Assistant web UI without
        // Music Library.
        final saveHousehold = await container.commands.execute(
          'usersSaveRole',
          {
            'id': 'household',
            'name': 'Household',
            'permissions': {
              'dashboards': true,
              'haKioskMode': 'disabled',
              'otherDashboards': true,
              'media': true,
              'musicLibrary': false,
              'musicAssistantWeb': true,
              'calendarTodo': true,
              'calendarEdit': 'allow',
              'todoDelete': 'allow',
              'alarmsTimers': true,
              'alarmsManage': true,
            },
          },
        );
        expect(saveHousehold.ok, isTrue);

        // Customize Restricted: force HA Kiosk Mode enabled, disallow other
        // dashboards, allow Music Library with blocked source/speaker pickers
        // and custom libraryHidden, disable MA web UI & alarm management.
        final saveRestricted = await container.commands.execute(
          'usersSaveRole',
          {
            'id': 'restricted',
            'name': 'Restricted',
            'permissions': {
              'dashboards': true,
              'haKioskMode': 'enabled',
              'otherDashboards': false,
              'media': true,
              'musicLibrary': true,
              'musicAssistantWeb': false,
              'librarySource': 'block',
              'librarySpeaker': 'block',
              'nowPlayingSpeaker': 'block',
              'libraryHidden':
                  '{"ma":["category:podcasts","category:radios"]}',
              'calendarTodo': true,
              'calendarEdit': 'block',
              'todoEdit': 'block',
              'todoDelete': 'block',
              'alarmsTimers': true,
              'alarmsManage': false,
            },
          },
        );
        expect(saveRestricted.ok, isTrue);

        final xavier = container.users.users.value.firstWhere(
          (u) => u.name == 'Xavier',
        );
        final maya = container.users.users.value.firstWhere(
          (u) => u.name == 'Maya',
        );
        final kids = container.users.users.value.firstWhere(
          (u) => u.name == 'Kids',
        );

        // Admin user can always do everything (even when calendar.allow_edit is
        // false on the kiosk).
        await container.settings.set(defs.librarySourcePicker, false);
        await container.settings.set(defs.haKioskMode, false);
        container.users.switchActiveUser(xavier.id, bypassPin: true);
        expect(container.users.canAdminister, isTrue);
        expect(container.users.canManageAlarms, isTrue);
        expect(container.users.canOpenMusicLibrary, isTrue);
        expect(container.users.canOpenMusicAssistantWeb, isTrue);
        expect(container.users.canAccessOtherDashboards, isTrue);
        expect(container.users.showLibrarySourcePicker, isTrue);
        expect(container.users.showLibrarySpeakerPill, isTrue);
        expect(container.musicLibrary.hidden['ma'], {'category:audiobooks'});
        expect(calendarCanEdit(container), isTrue);
        expect(calendarCanDelete(container), isTrue);
        expect(container.todo.allowEdit, isTrue);
        expect(container.todo.allowDelete, isTrue);
        await container.settings.set(defs.librarySourcePicker, true);

        // Household user: HA Kiosk Mode forced disabled, Music Assistant web UI
        // allowed while Music Library is off.
        await container.settings.set(defs.haKioskMode, true);
        container.users.switchActiveUser(maya.id, bypassPin: true);
        expect(container.users.canAdminister, isFalse);
        expect(container.users.effectiveHaKioskMode, isFalse);
        expect(container.users.canAccessOtherDashboards, isTrue);
        expect(container.users.canOpenMusicLibrary, isFalse);
        expect(container.users.canOpenMusicAssistantWeb, isTrue);
        expect(container.users.canManageAlarms, isTrue);
        expect(calendarCanEdit(container), isTrue);
        expect(calendarCanDelete(container), isFalse);
        expect(container.todo.allowEdit, isTrue);
        expect(container.todo.allowDelete, isTrue);
        final mayaItems = KioskDrawer.visibleItems(
          container,
          restricted: true,
        );
        expect(mayaItems.contains('music_assistant'), isTrue);
        expect(mayaItems.contains('music_library'), isFalse);
        // Enforced haKioskMode hides the ha_kiosk menu toggle for non-admins.
        expect(mayaItems.contains('ha_kiosk'), isFalse);

        // Restricted user: HA Kiosk Mode forced enabled, confined to personal
        // dashboard ks://dashboard/kids, Music Library allowed without MA web UI.
        await container.settings.set(defs.haKioskMode, false);
        container.users.switchActiveUser(kids.id, bypassPin: true);
        expect(container.users.effectiveHaKioskMode, isTrue);
        expect(container.users.canAccessOtherDashboards, isFalse);
        expect(
          container.users.allowsNativeDashboardPath(
            'kids',
            effectiveStartUrl: container.effectiveStartUrl,
          ),
          isTrue,
        );
        expect(
          container.users.allowsNativeDashboardPath(
            'parents',
            effectiveStartUrl: container.effectiveStartUrl,
          ),
          isFalse,
        );
        expect(
          container.users.allowsHaViewPath(
            'lovelace/0',
            effectiveStartUrl: container.effectiveStartUrl,
            effectiveHomeViewPath: null,
          ),
          isFalse,
        );
        expect(container.users.canManageAlarms, isFalse);
        expect(container.users.canOpenMusicLibrary, isTrue);
        expect(container.users.canOpenMusicAssistantWeb, isFalse);
        expect(container.users.showLibrarySourcePicker, isFalse);
        expect(container.users.showLibrarySpeakerPill, isFalse);
        expect(container.users.showNowPlayingSpeakerPill, isFalse);
        expect(
          container.musicLibrary.hidden['ma'],
          {'category:podcasts', 'category:radios'},
        );
        expect(calendarCanEdit(container), isFalse);
        expect(container.todo.allowEdit, isFalse);
        expect(container.todo.allowDelete, isFalse);
        final kidsItems = KioskDrawer.visibleItems(
          container,
          restricted: true,
        );
        expect(kidsItems.contains('music_assistant'), isFalse);
        expect(kidsItems.contains('ha_kiosk'), isFalse);
      },
    );

    testWidgets(
      'RoleEditSubpage hides admin permissions, hides dependent rows when master toggles turn off and auto-saves live',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;

        SharedPreferences.setMockInitialValues({});
        final container = AppContainer();
        await container.settings.init();
        await container.settings.set(defs.usersIdleRevertMinutes, '0');
        await container.users.init();
        addTearDown(() async {
          await container.users.dispose();
        });

        // Built-in Admin role page shows no permission rows at all.
        tester.view.physicalSize = const Size(1200, 800);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: RoleEditSubpage(
                  container: container,
                  roleId: 'admin',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Change music source'), findsNothing);
        expect(find.text('Switch profiles'), findsNothing);
        expect(find.text('Home Assistant Kiosk Mode'), findsNothing);

        const sizes = <Size>[
          Size(1200, 800),
          Size(960, 800),
          Size(787, 393),
          Size(360, 780),
        ];
        for (final size in sizes) {
          tester.view.physicalSize = size;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: RoleEditSubpage(
                    container: container,
                    roleId: 'household',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Home Assistant Kiosk Mode'), findsOneWidget);
          expect(find.text('Access other dashboards'), findsOneWidget);
          expect(find.text('Music Library'), findsOneWidget);
          expect(find.text('Music Assistant'), findsOneWidget);
          expect(find.text('Change music source'), findsOneWidget);
        }

        // Turning off Music Library hides its dependent rows and keeps Music
        // Assistant visible.
        tester.view.physicalSize = const Size(1200, 800);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: RoleEditSubpage(
                  container: container,
                  roleId: 'household',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Music Library'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Music Library'));
        await tester.pumpAndSettle();
        expect(
          container.users.roleById('household').permissions.musicLibrary,
          isFalse,
        );
        expect(find.text('Change music source'), findsNothing);
        expect(find.text('Change speaker in Music Library'), findsNothing);
        expect(find.text('Show lists and folders'), findsNothing);
        expect(find.text('Music Assistant'), findsOneWidget);
      },
    );

    test(
      'migrates legacy gesturesGlance and evaluates consolidated Vision Match and Voice Match permissions',
      () async {
        // Legacy role JSON with gesturesGlance: true migrates both gestures and
        // glanceActions to true when neither is present.
        final migrated = RolePermissions.fromJson(const {
          'admin': false,
          'gesturesGlance': true,
        }, fallback: RolePermissions.restrictedDefault);
        expect(migrated.gestures, isTrue);
        expect(migrated.glanceActions, isTrue);

        final users = await bootUsers(
          gcPeople: const [
            {'id': 'gc_xavier', 'name': 'Xavier'},
            {'id': 'gc_maya', 'name': 'Maya'},
            {'id': 'gc_leo', 'name': 'Leo'},
            {'id': 'gc_sam', 'name': 'Sam'},
          ],
        );
        await commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'groundControlId': 'gc_xavier',
        });
        await commands.execute('usersSaveUser', {
          'name': 'Maya',
          'roleId': 'household',
          'groundControlId': 'gc_maya',
        });
        await commands.execute('usersSaveUser', {
          'name': 'Leo',
          'roleId': 'restricted',
          'groundControlId': 'gc_leo',
        });
        await commands.execute('usersSaveUser', {
          'name': 'Sam',
          'roleId': 'household',
          'groundControlId': 'gc_sam',
        });

        final xavier = users.users.value.firstWhere((u) => u.name == 'Xavier');
        final maya = users.users.value.firstWhere((u) => u.name == 'Maya');
        final leo = users.users.value.firstWhere((u) => u.name == 'Leo');

        // Restrict this kiosk to Maya and Leo (Xavier stays allowed as Admin;
        // Sam is excluded on this kiosk).
        await commands.execute('usersSetKioskProfiles', {
          'allowedProfiles': [maya.id, leo.id],
        });
        expect(users.allowedGroundControlIdsOnKiosk, [
          'gc_xavier',
          'gc_maya',
          'gc_leo',
        ]);
        expect(users.anyAllowedUserInView({'gc_sam'}), isFalse);
        expect(users.anyAllowedUserInView({'gc_maya'}), isTrue);

        // Voice Match gate resolves exact allowed Ground Control IDs.
        final anyoneGate = users.resolveVoiceMatchGate('anyone');
        expect(anyoneGate.policy, 'anyone');
        expect(anyoneGate.people, isEmpty);
        final allowedGate = users.resolveVoiceMatchGate('allowed');
        expect(allowedGate.policy, 'people');
        expect(allowedGate.people, ['gc_xavier', 'gc_maya', 'gc_leo']);

        // Kiosk Mode admin check and Lockdown Mode unlock check.
        const faces = {
          'gc_sam': 'Sam',
          'gc_leo': 'Leo',
          'gc_maya': 'Maya',
        };
        expect(
          users.matchingFaceInView(faces, (_, r) => r.permissions.admin),
          isNull,
        );
        expect(
          users.matchingFaceInView(
            faces,
            (_, r) => r.permissions.admin || r.permissions.unlockLockdown,
          ),
          (id: 'gc_maya', name: 'Maya'),
        );
        expect(
          users.matchingFaceInView(
            {'gc_xavier': 'Xavier'},
            (_, r) => r.permissions.admin,
          ),
          (id: 'gc_xavier', name: 'Xavier'),
        );

        // Switch default idle state to Guest (gestures: false, glanceActions: false):
        // Face Recognition unlocks gestures and At a Glance taps only for
        // allowed users whose role grants them.
        await commands.execute('usersSetKioskProfiles', {
          'defaultProfile': guestUserId,
        });
        users.switchActiveUser(guestUserId);
        expect(users.activeUser.value.id, 'guest');
        expect(
          users.allowsFingerGestures(
            facesInView: {'gc_leo', 'gc_sam'},
            faceRecognitionActive: true,
          ),
          isFalse,
        );
        expect(
          users.allowsFingerGestures(
            facesInView: {'gc_maya'},
            faceRecognitionActive: true,
          ),
          isTrue,
        );
        expect(
          users.evaluateGlanceTap(
            facesInView: {'gc_leo', 'gc_maya'},
            atKiosk: 'gc_leo',
            faceRecognitionActive: true,
          ),
          (allowed: true, faceAllowedId: 'gc_maya'),
        );

        // Split gestures vs glanceActions on Household independently.
        await commands.execute('usersSaveRole', {
          'id': 'household',
          'name': 'Household',
          'permissions': {
            ...RolePermissions.householdDefault.toJson(),
            'gestures': true,
            'glanceActions': false,
          },
        });
        expect(
          users.allowsFingerGestures(
            facesInView: {'gc_maya'},
            faceRecognitionActive: true,
          ),
          isTrue,
        );
        expect(
          users.evaluateGlanceTap(
            facesInView: {'gc_maya'},
            atKiosk: 'gc_maya',
            faceRecognitionActive: true,
          ),
          (allowed: false, faceAllowedId: null),
        );

        // When Xavier is active, faceAllowedId is null because the active role
        // already allows At a Glance taps without Face Recognition unlocking it.
        await commands.execute('usersSwitchActive', {'userId': xavier.id});
        expect(
          users.evaluateGlanceTap(
            facesInView: {'gc_xavier'},
            atKiosk: 'gc_xavier',
            faceRecognitionActive: true,
          ),
          (allowed: true, faceAllowedId: null),
        );
        await users.dispose();
      },
    );

    test(
      'migrates legacy Kiosk Mode Allowed Actions, Allowed Apps and gesture/glance gates into Guest role and enforces Guest role when Kiosk Mode is on',
      () async {
        SharedPreferences.setMockInitialValues({
          'ks.launcher.apps': jsonEncode([
            {'package': 'com.spotify.music', 'label': 'Spotify'},
            {'package': 'com.netflix.mediaclient', 'label': 'Netflix'},
          ]),
          'ks.kiosk.enabled': true,
          'ks.kiosk.disable_gestures': true,
          'ks.kiosk.disable_glance_actions': false,
          'ks.kiosk.allow_calendar': true,
          'ks.kiosk.allow_camera': false,
          'ks.kiosk.allow_apps': true,
          'ks.kiosk.allowed_apps': jsonEncode(['com.spotify.music']),
          'ks.voice_match.policy': 'people',
          'ks.screensaver.face_who': 'people',
        });
        final log = Logger();
        final bus = EventBus();
        final commands = CommandRegistry(log);
        final settings = SettingsManager(bus, commands, log);
        await settings.init();
        final users = UserManager(bus, commands, log, settings);
        await users.init();

        expect(settings.get(defs.voiceMatchPolicy), 'allowed');
        expect(settings.get(defs.screensaverFaceWho), 'allowed');
        expect(
          users.resolveVoiceMatchGate(settings.get(defs.voiceMatchPolicy)),
          (policy: 'enrolled', people: const <String>[]),
        );
        expect(users.anyAllowedUserInView(const {'gc_xavier'}), isTrue);

        final guestPerms = users.roleById('guest').permissions;
        expect(guestPerms.gestures, isFalse);
        expect(guestPerms.glanceActions, isTrue);
        expect(guestPerms.calendarTodo, isTrue);
        expect(guestPerms.cameras, isFalse);
        expect(guestPerms.apps, isTrue);
        expect(guestPerms.allowedApps, ['com.spotify.music']);
        expect(guestPerms.allowsAppPackage('com.spotify.music'), isTrue);
        expect(guestPerms.allowsAppPackage('com.netflix.mediaclient'), isFalse);

        // Upgrade seeds default Admin user as default profile so all features
        // continue working out of the box, while switching to Guest enforces
        // the migrated Guest role permissions.
        expect(users.activeUser.value.id, defaultAdminUserId);
        expect(users.defaultUser.id, defaultAdminUserId);
        expect(users.canAdminister, isTrue);

        users.switchActiveUser(guestUserId);
        expect(users.rolePermissionsEnforced, isTrue);
        expect(users.canAdminister, isFalse);
        expect(
          users.allowsFingerGestures(
            facesInView: const {},
            faceRecognitionActive: false,
          ),
          isFalse,
        );

        // Switching back to Admin lifts role restrictions for non-settings features.
        users.switchActiveUser(defaultAdminUserId);
        expect(users.canAdminister, isTrue);
        expect(
          users.allowsFingerGestures(
            facesInView: const {},
            faceRecognitionActive: false,
          ),
          isTrue,
        );

        await users.dispose();
        await settings.dispose();
        await bus.dispose();
      },
    );

    test(
      'resolves Calendar and To-do person links from Users & Roles and tracks PIN-protected switch profiles',
      () async {
        final users = await bootUsers();
        expect(users.anyUserRequiresPinToSwitch, isFalse);

        await commands.execute('usersSaveUser', {
          'name': 'Xavier',
          'roleId': 'admin',
          'personEntity': 'person.xavier',
          'calendar': 'calendar.xavier',
          'todoList': 'todo.xavier',
          'pin': '4321',
          'requirePinToSwitch': true,
        });
        expect(users.anyUserRequiresPinToSwitch, isTrue);
        expect(
          users.resolvedPersonForCalendar('calendar.xavier'),
          'person.xavier',
        );
        expect(
          users.resolvedPersonForCalendar(
            'calendar.family',
            storedPerson: 'person.legacy',
          ),
          'person.legacy',
        );
        expect(users.resolvedPersonForTodo('todo.xavier'), 'person.xavier');
        expect(users.resolvedPersonForTodo('todo.groceries'), '');

        await users.dispose();
        await settings.dispose();
        await bus.dispose();
      },
    );

    test(
      'prefers Home Assistant token owner or HA admins over alphabetical order when importing persons',
      () async {
        // Dima is second alphabetically after Alice, and Dima owns the HA token.
        final users = await bootUsers(
          haStates: const [
            {
              'entity_id': 'person.alice',
              'state': 'home',
              'attributes': {'friendly_name': 'Alice', 'user_id': 'ha_alice'},
            },
            {
              'entity_id': 'person.dima',
              'state': 'home',
              'attributes': {'friendly_name': 'Dima', 'user_id': 'ha_dima'},
            },
          ],
          haAuthInfo: (
            currentUserId: 'ha_dima',
            adminUserIds: const {'ha_alice', 'ha_dima'},
          ),
        );

        final listed = await commands.execute('usersHaPersons', const {});
        expect(listed.ok, isTrue);
        final listData = listed.data as Map;
        expect(listData['needsAdmin'], isTrue);
        final listedPersons = (listData['persons'] as List).cast<Map>();
        expect(listedPersons[0]['entity'], 'person.alice');
        expect(listedPersons[0]['isHaAdmin'], isTrue);
        expect(listedPersons[0]['isTokenOwner'], isNull);
        expect(listedPersons[1]['entity'], 'person.dima');
        expect(listedPersons[1]['isHaAdmin'], isTrue);
        expect(listedPersons[1]['isTokenOwner'], isTrue);

        final imported = await commands.execute(
          'usersImportHaPersons',
          const {},
        );
        expect(imported.ok, isTrue);
        final alice = users.users.value.firstWhere((u) => u.name == 'Alice');
        final dima = users.users.value.firstWhere((u) => u.name == 'Dima');
        expect(alice.roleId, householdRoleId);
        expect(dima.roleId, adminRoleId);
        expect(users.defaultUser.id, dima.id);

        // Once a real Admin user exists, needsAdmin becomes false.
        final listedAfter = await commands.execute('usersHaPersons', const {});
        expect((listedAfter.data as Map)['needsAdmin'], isFalse);

        await users.dispose();
        await settings.dispose();
        await bus.dispose();

        // Dedicated kiosk token (not linked to any person.*) falls back to HA is_admin users
        // and honors explicit per-entity role overrides from the import dialog.
        final users2 = await bootUsers(
          haStates: const [
            {
              'entity_id': 'person.alice',
              'state': 'home',
              'attributes': {'friendly_name': 'Alice', 'user_id': 'ha_alice'},
            },
            {
              'entity_id': 'person.dima',
              'state': 'home',
              'attributes': {'friendly_name': 'Dima', 'user_id': 'ha_dima'},
            },
            {
              'entity_id': 'person.leo',
              'state': 'home',
              'attributes': {'friendly_name': 'Leo', 'user_id': 'ha_leo'},
            },
          ],
          haAuthInfo: (
            currentUserId: 'ha_kiosk_service',
            adminUserIds: const {'ha_kiosk_service', 'ha_dima'},
          ),
        );

        final imported2 = await commands.execute('usersImportHaPersons', {
          'entities': ['person.alice', 'person.dima', 'person.leo'],
          'roles': {
            'person.alice': 'household',
            'person.dima': 'admin',
            'person.leo': 'household',
          },
        });
        expect(imported2.ok, isTrue);
        expect(
          users2.users.value.firstWhere((u) => u.name == 'Alice').roleId,
          householdRoleId,
        );
        expect(
          users2.users.value.firstWhere((u) => u.name == 'Dima').roleId,
          adminRoleId,
        );
        expect(
          users2.users.value.firstWhere((u) => u.name == 'Leo').roleId,
          householdRoleId,
        );
        expect(
          users2.defaultUser.name,
          'Dima',
        );

        await users2.dispose();
        await settings.dispose();
        await bus.dispose();
      },
    );
  });
}

class _NoopDashboardSocket extends DashboardHaSocket {
  _NoopDashboardSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

class _FakeDashboardUsers extends ChangeNotifier implements DashboardUsers {
  static const alex = KioskUser(id: 'u_alex', name: 'Alex', roleId: 'admin');

  @override
  Listenable get changes => this;

  @override
  KioskUser activeUser = KioskUser.guest;

  @override
  KioskRole get activeRole => roleOf(activeUser);

  @override
  List<KioskUser> get selectableUsers => const [alex, KioskUser.guest];

  @override
  bool canSwitch = true;

  @override
  KioskRole roleOf(KioskUser user) =>
      user.isGuest ? KioskRole.builtInGuest : KioskRole.builtInAdmin;

  @override
  bool requiresPin(KioskUser user) => !user.isGuest;

  @override
  ({String url, Map<String, String> headers})? picture(String personEntity) =>
      null;

  @override
  void openSwitcher({String? userId}) {
    if (userId == alex.id) {
      activeUser = alex;
      notifyListeners();
    }
  }
}
