import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Show TV and line-in and Show Bluetooth (issue #1807) sit on the Media
/// Player page itself, for a speaker followed elsewhere. The remote admin
/// draws the same (remote_browser_test.dart, remote_live_ui_test.py).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> open(WidgetTester tester, String source) async {
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.player_source': source,
      'ks.sendspin.player': source.isEmpty ? '' : '$source:p1',
      'ks.sendspin.player_name': source.isEmpty ? '' : 'Kitchen',
    });
    final container = AppContainer();
    await container.settings.init();
    // Tall enough that a page renders whole: off-screen rows do not exist.
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Media Player').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  SwitchListTile row(WidgetTester tester, String title) => tester.widget(
    find.ancestor(of: find.text(title), matching: find.byType(SwitchListTile)),
  );

  for (final source in ['ha', 'ma', 'sonos']) {
    testWidgets('both show for a speaker followed through $source', (
      tester,
    ) async {
      await open(tester, source);
      expect(row(tester, 'Show TV and line-in').value, isFalse);
      expect(row(tester, 'Show Bluetooth').value, isTrue);
    });
  }

  testWidgets('neither shows with this device as the source', (tester) async {
    await open(tester, '');
    expect(find.text('Show TV and line-in'), findsNothing);
    expect(find.text('Show Bluetooth'), findsNothing);
  });
}
