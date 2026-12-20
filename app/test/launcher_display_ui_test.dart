import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/launcher/app_launcher_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Open apps in this display and the Display per app group on the App
/// Launcher page (issue #1942): the row with the device's displays, what
/// it says while the saved one is not connected, a row per app with its
/// display and the page without any of it on a kiosk with one display.
/// The page asks the platform for the displays each time it opens.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk_satellite/background');

  Map<String, Object> display(String key, String name, int id) => {
    'key': key,
    'name': name,
    'id': id,
    'width': 1920,
    'height': 1080,
    'default': key.isEmpty,
  };
  final builtIn = display('', 'Built-in Screen', 0);
  final monitor = display('CX101', 'CX101', 12);
  final keypad = display('Keypad', 'Keypad', 13);

  const twoApps =
      '[{"package":"com.a","label":"Alpha"},{"package":"com.b","label":"Beta"}]';

  late AppContainer container;
  late List<Map<String, Object>> connected;

  Future<void> open(
    WidgetTester tester,
    Map<String, Object> prefs, {
    required List<Map<String, Object>> displays,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.launcher.enabled': true,
      'ks.launcher.apps': twoApps,
      ...prefs,
    });
    connected = displays;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'listDisplays' ? connected : null,
    );
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      defs.deviceHiddenKeys.remove(defs.launcherDisplay.key);
    });
    container = AppContainer();
    await container.settings.init();
    container.homeAssistant.connectionOk.value = true;
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(
      find.text('App Launcher'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('App Launcher'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('the row lists the displays under Wait during media and calls', (
    tester,
  ) async {
    await open(tester, {
      'ks.launcher.auto_return': true,
    }, displays: [builtIn, monitor]);
    expect(find.text('Open apps in this display'), findsOneWidget);
    expect(find.text('The display where apps open.'), findsOneWidget);
    expect(
      top(tester, 'Open apps in this display'),
      greaterThan(top(tester, 'Wait during media and calls')),
    );
    expect(
      top(tester, 'Open apps in this display'),
      lessThan(top(tester, 'Show in Quick Controls')),
    );
  });

  testWidgets('the row shows the saved display', (tester) async {
    await open(
      tester,
      {'ks.launcher.display': 'CX101'},
      displays: [builtIn, monitor],
    );
    expect(find.text('CX101'), findsOneWidget);
    expect(find.text(defs.launcherDisplayMissingNotice), findsNothing);
  });

  testWidgets('a saved display that is not among the connected ones says so', (
    tester,
  ) async {
    await open(
      tester,
      {'ks.launcher.display': 'CX101'},
      displays: [builtIn, keypad],
    );
    expect(find.text('CX101'), findsOneWidget);
    expect(find.text(defs.launcherDisplayMissingNotice), findsOneWidget);
    expect(find.text('The display where apps open.'), findsNothing);
  });

  testWidgets('Display per app is a group of its own with a row per app', (
    tester,
  ) async {
    await open(
      tester,
      {'ks.launcher.app_displays': '{"com.b":"CX101"}'},
      displays: [builtIn, monitor],
    );
    expect(find.text('Display per app'), findsOneWidget);
    expect(
      find.text('Default follows the display picked above.'),
      findsOneWidget,
    );
    // After the first group, the hint first, then the apps in order.
    expect(
      top(tester, 'Display per app'),
      greaterThan(top(tester, 'Show in Quick Controls')),
    );
    expect(
      top(tester, 'Alpha'),
      greaterThan(top(tester, 'Default follows the display picked above.')),
    );
    expect(top(tester, 'Beta'), greaterThan(top(tester, 'Alpha')));
    expect(find.text('com.a'), findsOneWidget);
    // Alpha follows the setting, Beta has the monitor.
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('CX101'), findsOneWidget);
  });

  testWidgets('picking a display for an app saves it, and Default clears it', (
    tester,
  ) async {
    await open(tester, {}, displays: [builtIn, monitor]);
    await tester.tap(find.text('Default').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CX101').last);
    await tester.pumpAndSettle();
    expect(container.launcher.appDisplays, {'com.a': 'CX101'});

    await tester.tap(find.text('CX101').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Built-in Screen').last);
    await tester.pumpAndSettle();
    expect(container.launcher.appDisplays, {'com.a': ''});

    await tester.tap(find.text('Built-in Screen').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default').last);
    await tester.pumpAndSettle();
    expect(container.launcher.appDisplays, isEmpty);
  });

  testWidgets('an app on a display that is not connected says so', (
    tester,
  ) async {
    await open(
      tester,
      {'ks.launcher.app_displays': '{"com.a":"Keypad"}'},
      displays: [builtIn, monitor],
    );
    expect(find.text('Keypad'), findsOneWidget);
    expect(find.text(defs.launcherDisplayMissingNotice), findsOneWidget);
    expect(find.text('com.a'), findsNothing);
  });

  testWidgets('with one display the page has neither, whatever is saved', (
    tester,
  ) async {
    await open(
      tester,
      {
        'ks.launcher.display': 'CX101',
        'ks.launcher.app_displays': '{"com.a":"CX101"}',
      },
      displays: [builtIn],
    );
    expect(find.text('Apps'), findsOneWidget);
    expect(find.text('Open apps in this display'), findsNothing);
    expect(find.text('Display per app'), findsNothing);
  });

  testWidgets('the group needs apps picked', (tester) async {
    await open(
      tester,
      {'ks.launcher.apps': '[]'},
      displays: [builtIn, monitor],
    );
    expect(find.text('Open apps in this display'), findsOneWidget);
    expect(find.text('Display per app'), findsNothing);
  });

  testWidgets('a display plugged in while the page is open shows both', (
    tester,
  ) async {
    await open(tester, {}, displays: [builtIn]);
    expect(find.text('Open apps in this display'), findsNothing);
    connected = [builtIn, monitor];
    await container.launcher.refreshDisplays();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Open apps in this display'), findsOneWidget);
    expect(find.text('Display per app'), findsOneWidget);
  });

  test('the platform list decodes to displays', () {
    expect(decodeLauncherDisplays([builtIn, monitor]).last.key, 'CX101');
  });
}
