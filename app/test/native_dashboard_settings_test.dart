import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings > Native Dashboards, the first page of the Kiosk Satellite
/// group: how native dashboards answer a touch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the page opens the Kiosk Satellite group with its feedback', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // First under the Kiosk Satellite heading, before Navigation.
    final dashboards = tester.getTopLeft(find.text('Native Dashboards').first);
    final navigation = tester.getTopLeft(find.text('Navigation').first);
    expect(dashboards.dy, lessThan(navigation.dy));
    expect(find.text('Theme, haptics and tap sounds'), findsOneWidget);
    await tester.tap(find.text('Native Dashboards').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    // The page holds one entry: Theme, with its own hint rather than the
    // Home Assistant Theme page's.
    expect(find.text('Look, haptics and tap sounds'), findsOneWidget);
    expect(
      find.text('Match the app, or switch dark and light on a schedule'),
      findsNothing,
    );
    expect(find.text('Enable haptics'), findsNothing);
    await tester.tap(find.text('Theme').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    // The theme first, in a group of its own, then the haptics.
    final theme = tester.getTopLeft(
      find.text('How native dashboards look and sound.'),
    );
    final haptics = tester.getTopLeft(find.text('Haptics'));
    expect(theme.dy, lessThan(haptics.dy));
    expect(find.text('Default'), findsOneWidget);
    // A background of the person's own sits with the theme, its color and
    // image rows only once they are chosen.
    final background = tester.getTopLeft(
      find.text(
        "What lies behind the cards: the theme's own, a color or an image.",
      ),
    );
    expect(background.dy, lessThan(haptics.dy));
    expect(find.text('Background color'), findsNothing);
    expect(find.text('Background image'), findsNothing);
    for (final title in [
      'Enable haptics',
      'Vibration strength',
      'Play tap sounds',
      'Tap sound volume',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(tester.takeException(), isNull);
  });

  test('the hint of a shared subpage name follows its category', () {
    expect(
      defs.subpageHintFor('Native Dashboards', 'Theme'),
      'Look, haptics and tap sounds',
    );
    expect(
      defs.subpageHintFor('Home Assistant', 'Theme'),
      'Match the app, or switch dark and light on a schedule',
    );
  });

  test('an Image URL takes only a full web address', () {
    expect(defs.validateImageUrl(''), isNull);
    expect(defs.validateImageUrl('https://example.com/sky.jpg'), isNull);
    expect(defs.validateImageUrl('/sdcard/sky.jpg'), 'Enter a full image URL');
    expect(defs.validateImageUrl('https://'), 'Enter a full image URL');
    expect(defs.nativeDashboardsBackground.options, [
      'theme',
      'color',
      'image',
      'image_url',
    ]);
  });

  test('the feedback is on by default, at medium and half volume', () {
    expect(defs.nativeDashboardsHaptics.defaultValue, isTrue);
    expect(defs.nativeDashboardsHapticsStrength.defaultValue, 'medium');
    expect(defs.nativeDashboardsTapSound.defaultValue, isTrue);
    expect(defs.nativeDashboardsTapSoundVolume.defaultValue, 50);
  });

  test('every shipped language names the page', () {
    expect(
      lookupUiStrings(const Locale('es')).settingsMenuNativeDashboards,
      'Paneles nativos',
    );
    expect(
      lookupUiStrings(
        const Locale('it'),
      ).settingNativeDashboardsTapSoundDescription,
      contains('plance native'),
    );
  });
}
