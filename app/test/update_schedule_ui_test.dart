import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings > Device > Updates shows Check for updates and Check on app
/// start under the update source (#1967), where the remote admin draws
/// them too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  testWidgets('the schedule rows follow the update source', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await settle(tester);
    await tester.tap(find.text('Device').first);
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Updates'));
    await settle(tester);

    final source = find.text(defs.updateSource.title);
    final interval = find.text(defs.updateCheckInterval.title);
    final onStart = find.text(defs.updateCheckOnStart.title);
    expect(interval, findsOneWidget);
    expect(onStart, findsOneWidget);
    expect(find.text(defs.updateCheckInterval.description), findsOneWidget);
    expect(find.text(defs.updateCheckOnStart.description), findsOneWidget);
    expect(find.text('Every 12 hours'), findsOneWidget);
    expect(
      tester.getTopLeft(interval).dy,
      greaterThan(tester.getTopLeft(source).dy),
    );
    expect(
      tester.getTopLeft(onStart).dy,
      greaterThan(tester.getTopLeft(interval).dy),
    );
    expect(
      tester.getTopLeft(onStart).dy,
      lessThan(tester.getTopLeft(find.text('Custom repository guide')).dy),
    );

    // The switch is on until someone opts out.
    final row = find.ancestor(of: onStart, matching: find.byType(ListTile));
    final toggle = find.descendant(
      of: row.first,
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await settle(tester);
    expect(container.settings.get(defs.updateCheckOnStart), isFalse);

    // The picker offers the four schedules and stores the hours.
    await tester.tap(find.text('Every 12 hours'));
    await settle(tester);
    for (final label in defs.updateCheckInterval.optionLabels!.values) {
      expect(find.text(label), findsWidgets);
    }
    await tester.tap(find.text('Once a week').last);
    await settle(tester);
    expect(container.settings.get(defs.updateCheckInterval), '168');
    expect(
      defs.updateCheckIntervalOf(
        container.settings.get(defs.updateCheckInterval),
      ),
      const Duration(days: 7),
    );
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
  });
}
