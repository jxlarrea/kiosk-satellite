import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Adjust the group volume for a followed Music Assistant player sits on
/// the Media Player page itself, only with Music Assistant as the source.
/// The remote admin draws its rows from the same definitions.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const help =
      'While the followed player plays in a group, the volume slider sets '
      "the whole group's volume. Off, only that player's.";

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

  testWidgets('shows, switched on, for a Music Assistant player', (
    tester,
  ) async {
    await open(tester, 'ma');
    final row = tester.widget<SwitchListTile>(
      find.ancestor(of: find.text(help), matching: find.byType(SwitchListTile)),
    );
    expect(row.value, isTrue);
    expect(
      find.descendant(
        of: find.byWidget(row),
        matching: find.text('Adjust the group volume'),
      ),
      findsOneWidget,
    );
    // Right above the volume buttons.
    expect(
      tester.getTopLeft(find.text(help)).dy,
      lessThan(
        tester.getTopLeft(find.text('Volume buttons control the player')).dy,
      ),
    );
  });

  for (final source in ['', 'ha', 'sonos']) {
    testWidgets('does not show with the source "$source"', (tester) async {
      await open(tester, source);
      expect(find.text(help), findsNothing);
    });
  }
}
