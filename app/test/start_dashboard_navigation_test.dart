import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/home_assistant/custom_pages.dart';
import 'package:kiosk_satellite/ui/dashboard_view_picker.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/settings_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Classic navigation had a Default dashboard row on Settings > Navigation.
/// Compass is the only style now and picks a view on each tile of its
/// layout, so no page has the row, and a search for it lands on the
/// Compass layout.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> open(
    WidgetTester tester, {
    String style = 'compass',
    bool connected = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.nav.style': style,
    });
    final container = AppContainer();
    await container.settings.init();
    container.homeAssistant.connectionOk.value = connected;
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return container;
  }

  Future<void> tab(WidgetTester tester, String title) async {
    await tester.tap(find.text(title).first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  // A kiosk upgraded from Classic still has the old style stored.
  for (final style in ['compass', 'classic']) {
    testWidgets('Navigation has no Default dashboard row ($style stored)', (
      tester,
    ) async {
      await open(tester, style: style);
      await tab(tester, 'Navigation');
      expect(find.text('Default dashboard'), findsNothing);
      expect(find.text('Compass layout'), findsWidgets);
    });
  }

  testWidgets('Home Assistant no longer carries the Default dashboard', (
    tester,
  ) async {
    await open(tester);
    await tab(tester, 'Home Assistant');
    expect(find.text('Default dashboard'), findsNothing);
    expect(find.text('Custom Pages'), findsWidgets);
  });

  test('a native dashboard link is its own navigation path', () {
    expect(
      dashboardPathOfUrl('ks://dashboard/office/main/', 'http://ha.local:8123'),
      'ks://dashboard/office/main',
    );
    expect(
      viewPathUrl('http://ha.local:8123', 'ks://dashboard/office/main'),
      'ks://dashboard/office/main',
    );
    expect(
      viewPathUrl('http://ha.local:8123', 'lovelace/0'),
      'http://ha.local:8123/lovelace/0',
    );
  });

  test('a search for the Default dashboard lands on the Compass layout', () {
    final entry = handBuiltSearchEntries.firstWhere(
      (e) => e.title == 'Default dashboard',
    );
    expect(entry.category, 'Navigation');
    expect(entry.textCategory, 'Home Assistant');
    expect(entry.anchorId, 'nav.compass_layout');
  });
}
