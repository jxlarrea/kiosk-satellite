import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart';
import 'package:kiosk_satellite/managers/users/user_model.dart';
import 'package:kiosk_satellite/ui/dashboard_view_picker.dart';
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppContainer container;

  var batteryUnrestricted = true;
  var overlay = true;
  var overlayRequestable = true;

  Future<void> boot() async {
    SharedPreferences.setMockInitialValues({});
    container = AppContainer();
    await container.settings.init();
    await container.users.init();
    const channel = MethodChannel('kiosk_satellite/background');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'serviceStatus':
              return <String, Object?>{
                'running': true,
                'foreground': true,
                'types': ['specialUse'],
                'uptimeMs': 5000,
              };
            case 'isBatteryUnrestricted':
              return batteryUnrestricted;
            case 'canBringToFront':
              return overlay;
            case 'canRequestBringToFront':
              return overlayRequestable;
            case 'canRequestBatteryUnrestricted':
              return true;
            case 'hasAllFilesAccess':
            case 'hasUsageAccess':
              return true;
          }
          return null;
        });
    const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(perms, (call) async {
          if (call.method == 'checkServiceStatus') return 1;
          if (call.method == 'checkPermissionStatus') return 1;
          return null;
        });
    const brightness = MethodChannel('kiosk_satellite/brightness');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(brightness, (call) async => true);
    const sessions = MethodChannel('kiosk_satellite/media_sessions');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sessions, (call) async => true);
    const info = MethodChannel('dev.fluttercommunity.plus/device_info');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          info,
          (call) async => throw PlatformException(code: 'test'),
        );
    addTearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(perms, null);
      messenger.setMockMethodCallHandler(brightness, null);
      messenger.setMockMethodCallHandler(sessions, null);
      messenger.setMockMethodCallHandler(info, null);
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  testWidgets(
    'Welcome consolidates permissions at the end and Connect recommends admin token',
    (tester) async {
      await boot();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: SetupScreen(container: container)),
      );
      await settle(tester);

      expect(find.text('Welcome'), findsWidgets);
      expect(find.byType(EdgeFade), findsWidgets);
      expect(find.text('Remote administration'), findsWidgets);
      expect(find.text('Restore backup'), findsOneWidget);
      expect(find.text('Kiosk Satellite Service'), findsNothing);
      expect(find.text('Unrestricted battery'), findsNothing);

      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      await tester.tap(find.text('Next'));
      await settle(tester);
      expect(find.text('Connect to Home Assistant'), findsOneWidget);
      expect(
        find.textContaining(
          'An admin token is recommended for full functionality.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('the Welcome page names the device first, from the model', (
    tester,
  ) async {
    await boot();
    container.device.model = 'Amazon KFTUWI';
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SetupScreen(container: container)),
    );
    await settle(tester);

    final field = find.widgetWithText(TextField, 'Amazon KFTUWI');
    expect(field, findsOneWidget);
    final device = tester.getTopLeft(field);
    final remote = tester.getTopLeft(
      find.widgetWithText(SectionHeading, 'Remote administration'),
    );
    expect(device.dy, lessThan(remote.dy));

    await tester.enterText(field, ' Kitchen Tablet ');
    await tester.tap(find.byType(SwitchListTile));
    await settle(tester);
    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('Connect to Home Assistant'), findsOneWidget);
    expect(container.settings.get(deviceName), 'Kitchen Tablet');

    await tester.tap(find.text('Back'));
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Kitchen Tablet'), findsOneWidget);
  });

  testWidgets(
    'Users step supports optional HA person import, roles, default Guest and ADB hint',
    (tester) async {
      overlay = false;
      overlayRequestable = false;
      addTearDown(() {
        overlay = true;
        overlayRequestable = true;
      });
      await boot();
      final oldOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = oldOverrides);

      final server = await tester.runAsync(
        () => HttpServer.bind('127.0.0.1', 0),
      );
      server!.listen((request) async {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/api/states') {
          request.response.write(
            jsonEncode([
              {
                'entity_id': 'person.xavier',
                'state': 'home',
                'attributes': {'friendly_name': 'Xavier', 'user_id': 'ha-x'},
              },
              {
                'entity_id': 'person.maya',
                'state': 'home',
                'attributes': {'friendly_name': 'Maya', 'user_id': 'ha-m'},
              },
            ]),
          );
        } else {
          request.response.write('{}');
        }
        await request.response.close();
      });
      addTearDown(() => tester.runAsync(() => server.close(force: true)));

      DashboardCatalog.reset();
      container.commands
        ..register(
          Command(
            name: 'haListDashboards',
            description: 'test',
            handler: (_) async => CommandResult.ok([
              {'url_path': 'lovelace', 'title': 'Home'},
            ]),
          ),
        )
        ..register(
          Command(
            name: 'haListDashboardViews',
            description: 'test',
            handler: (_) async => CommandResult.ok([
              {'route': 'main', 'title': 'Main'},
            ]),
          ),
        );

      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: SetupScreen(container: container)),
      );
      await settle(tester);

      // Step 1: Welcome
      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      await tester.tap(find.text('Next'));
      await settle(tester);

      // Step 2: Connect
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'http://127.0.0.1:${server.port}');
      await tester.enterText(fields.at(1), 'secret-token');
      await tester.tap(find.text('Validate & continue'));
      await settle(tester);

      // Step 3: Users (starts unselected with Skip)
      expect(find.text('Who uses this kiosk?'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Xavier'), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);

      await tester.tap(find.text('Select all'));
      await settle(tester);
      expect(find.text('Next'), findsOneWidget);
      // Home Assistant names no admin here, so everyone starts as Household
      // and the step asks for an Admin before it lets you go on.
      expect(find.text('Admin'), findsNothing);
      expect(find.text('Household'), findsNWidgets(2));
      expect(find.text('Choose at least one Admin user.'), findsOneWidget);
      // A tap on a person's role chip makes them the Admin.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Xavier'),
          matching: find.byType(ActionChip),
        ),
      );
      await settle(tester);
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Household'), findsOneWidget);
      expect(find.text('Choose at least one Admin user.'), findsNothing);

      final defPicker = find.byType(DropdownButtonFormField<String>);
      await tester.tap(defPicker);
      await settle(tester);
      await tester.tap(find.text('Guest (restricted permissions)').last);
      await settle(tester);

      await tester.tap(find.text('Next'));
      await settle(tester);

      expect(container.users.users.value.map((u) => u.name).toList(), [
        'Maya',
        'Xavier',
      ]);
      expect(container.users.defaultUser.id, guestUserId);

      // Step 4: Dashboard -> Step 5: Voice -> Step 6: Permissions
      expect(find.text('Choose a dashboard'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await settle(tester);
      expect(find.text('Voice Satellite'), findsWidgets);
      await tester.tap(find.text('Next'));
      await settle(tester);

      expect(find.textContaining('SYSTEM_ALERT_WINDOW allow'), findsOneWidget);
    },
  );
}
