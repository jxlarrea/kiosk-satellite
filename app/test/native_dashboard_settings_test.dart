import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/native_dashboard/dashboards_settings.dart';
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
    expect(find.text('Dashboards and user interface'), findsOneWidget);
    await tester.tap(find.text('Native Dashboards').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    // With no dashboards yet the list says so and offers the two ways to
    // make one.
    expect(find.text('No native dashboards yet'), findsOneWidget);
    expect(find.text('New dashboard'), findsOneWidget);
    expect(find.text('Import from Home Assistant'), findsNothing);
    // Below the list, the User Interface entry, with its own hint rather
    // than the Home Assistant User Interface page's.
    expect(
      find.text('Skin, sizing, carousel, haptics and tap sounds'),
      findsOneWidget,
    );
    expect(
      find.text('Kiosk mode, dashboard carousel, haptics, tap sounds'),
      findsNothing,
    );
    expect(find.text('Enable haptics'), findsNothing);
    await tester.tap(find.text('User Interface').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    // The skin first, in its Skin group, then Sizing, then the haptics.
    final theme = tester.getTopLeft(
      find.text('How native dashboards look and sound.'),
    );
    final sizing = tester.getTopLeft(find.text('Sizing'));
    final haptics = tester.getTopLeft(find.text('Haptics'));
    expect(theme.dy, lessThan(sizing.dy));
    expect(sizing.dy, lessThan(haptics.dy));
    // The Dashboard carousel group between the two, off, with its
    // direction only once it is on.
    final carousel = tester.getTopLeft(find.text('Dashboard carousel'));
    expect(sizing.dy, lessThan(carousel.dy));
    expect(carousel.dy, lessThan(haptics.dy));
    expect(find.text('Enable dashboard carousel'), findsOneWidget);
    expect(find.text('Swipe direction'), findsNothing);
    expect(container.settings.get(defs.nativeDashboardsCarousel), isFalse);
    await tester.tap(find.text('Enable dashboard carousel'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(container.settings.get(defs.nativeDashboardsCarousel), isTrue);
    expect(find.text('Swipe direction'), findsOneWidget);
    expect(find.text('Horizontal'), findsOneWidget);
    await tester.tap(find.text('Enable dashboard carousel'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Swipe direction'), findsNothing);
    expect(find.text('UI scale'), findsOneWidget);
    expect(find.text('Text scale'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    // Skin, never Theme: theme is light and dark across the app.
    expect(find.text('Skin'), findsWidgets);
    expect(find.text('Theme'), findsNothing);
    // A background of the person's own sits with the skin, its color and
    // image rows only once they are chosen.
    final background = tester.getTopLeft(
      find.text(
        "What lies behind the cards: the skin's own, a color, a gradient or an image.",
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

  testWidgets('each dashboard shows its link and views, then a New row', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ks.browser.start_url': 'ks://dashboard/hall',
    });
    final container = AppContainer();
    await container.settings.init();
    container.nativeDashboards.dashboards.value = {
      'hall': NativeDashboard.fromJson(
        blankDashboard(title: 'Hall', path: 'hall'),
      ),
      'office': NativeDashboard.fromJson(
        blankDashboard(title: 'Office', path: 'office'),
      ),
    };
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Native Dashboards').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('ks://dashboard/hall · 1 view'), findsOneWidget);
    expect(find.text('ks://dashboard/office · 1 view'), findsOneWidget);
    // The start dashboard is Classic navigation's: no tag or Set as default
    // menu action here.
    expect(find.text('Start dashboard'), findsNothing);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    expect(find.text('Set as default'), findsNothing);
    expect(find.text('Copy link'), findsOneWidget);
    // Dismiss the popup menu before tapping New dashboard.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // The last row of the list makes a new one, after a name.
    final office = tester.getTopLeft(find.text('Office'));
    final add = tester.getTopLeft(find.text('New dashboard'));
    expect(add.dy, greaterThan(office.dy));
    await tester.tap(find.text('New dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Create'), findsOneWidget);
    expect(find.text('Blank'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('the hint of a shared subpage name follows its category', () {
    expect(
      defs.subpageHintFor('Native Dashboards', 'User Interface'),
      'Skin, sizing, carousel, haptics and tap sounds',
    );
    expect(
      defs.subpageHintFor('Home Assistant', 'User Interface'),
      'Kiosk mode, dashboard carousel, haptics, tap sounds',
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
      'gradient',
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

  testWidgets('Start from template wizard completes in two steps', (
    tester,
  ) async {
    TemplatePlan? settled;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                settled = await showDialog<TemplatePlan>(
                  context: context,
                  builder: (_) => const TemplateWizard(
                    choices: [
                      (
                        id: 'tablet',
                        name: 'Tablet (1920x1080)',
                        description: 'Overview',
                        preview: null,
                        skin: null,
                        template: {},
                        plugin: null,
                      ),
                    ],
                  ),
                );
              },
              child: const Text('Open wizard'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open wizard'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);
    await tester.tap(find.text('Tablet (1920x1080)'));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.text('Set as default dashboard'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Kitchen Wall');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(settled, (template: 'tablet', name: 'Kitchen Wall'));
  });

  test('every shipped language names the page', () {
    expect(
      lookupUiStrings(const Locale('es')).settingsMenuNativeDashboards,
      'Paneles nativos',
    );
    expect(
      lookupUiStrings(
        const Locale('it'),
      ).settingNativeDashboardsTapSoundSkinDescription,
      contains('plance native'),
    );
  });
}
