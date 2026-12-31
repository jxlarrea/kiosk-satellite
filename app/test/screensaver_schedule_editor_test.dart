import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('schedule editor saves and reopens each Now Playing override', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.schedule_enabled': true,
      'ks.screensaver.schedule':
          '[{"at":"19:00","mode":"clock","brightness":0.2,"motion":false}]',
    });
    final c = AppContainer();
    await c.settings.init();
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SubpageSettingsScreen(
          container: c,
          category: 'Screensaver',
          subpage: 'Scheduled Screensavers',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = find.descendant(
      of: find.widgetWithText(
        LabeledField,
        'Show Now Playing next to the screensaver',
      ),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    var previous = 'default';
    for (final choice in ['Off', 'On', 'Default']) {
      await tester.tap(find.widgetWithText(ListTile, '19:00'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButtonFormField<String>>(field).initialValue,
        previous,
      );
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final entry =
          (jsonDecode(c.settings.get(defs.screensaverSchedule)) as List).single
              as Map;
      expect(entry['now_playing'], choice == 'Default' ? null : choice == 'On');
      expect(entry['brightness'], 0.2);
      expect(entry['motion'], false);
      if (choice != 'Default') {
        expect(
          find.textContaining('Now Playing ${choice.toLowerCase()}'),
          findsOneWidget,
        );
      } else {
        expect(entry.containsKey('now_playing'), isFalse);
      }
      previous = choice.toLowerCase();
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('schedule editor manages Immich album override and Follow Immich '
      'Media setting', (tester) async {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.schedule_enabled': true,
      'ks.screensaver.immich_validated': true,
      'ks.screensaver.schedule': '[{"at":"08:00","mode":"immich"}]',
    });
    final c = AppContainer();
    await c.settings.init();
    c.commands.register(
      Command(
        name: 'immichAlbums',
        description: 'Fake Immich albums',
        handler: (_) async => const CommandResult.ok([
          {'id': 'bright', 'name': 'Bright', 'count': 18, 'shared': true},
          {'id': 'dim', 'name': 'Dim', 'count': 9, 'shared': true},
        ]),
      ),
    );
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: SubpageSettingsScreen(
          container: c,
          category: 'Screensaver',
          subpage: 'Scheduled Screensavers',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open the 08:00 Immich entry: Albums shows Default.
    await tester.tap(find.widgetWithText(ListTile, '08:00'));
    await tester.pumpAndSettle();
    final albumsField = find.widgetWithText(LabeledField, 'Albums');
    expect(albumsField, findsOneWidget);
    expect(
      find.descendant(of: albumsField, matching: find.text('Default')),
      findsOneWidget,
    );

    // Open picker, turn Follow Immich Media setting off, pick Bright.
    await tester.tap(
      find.descendant(of: albumsField, matching: find.byType(ControlBox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Follow Immich Media setting'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Bright'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: albumsField, matching: find.text('Bright')),
      findsOneWidget,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    var saved =
        (jsonDecode(c.settings.get(defs.screensaverSchedule)) as List).single
            as Map;
    expect(saved['immich_album'], [
      {'id': 'bright', 'name': 'Bright'},
    ]);
    expect(find.text('Immich Media · Bright'), findsOneWidget);

    // Reopen, uncheck Bright while keeping Follow off -> All media ([]).
    await tester.tap(find.widgetWithText(ListTile, '08:00'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: albumsField, matching: find.byType(ControlBox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Bright'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: albumsField, matching: find.text('All media')),
      findsOneWidget,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    saved =
        (jsonDecode(c.settings.get(defs.screensaverSchedule)) as List).single
            as Map;
    expect(saved['immich_album'], isEmpty);
    expect(find.text('Immich Media · All media'), findsOneWidget);

    // Reopen, turn Follow Immich Media setting back on -> removes immich_album.
    await tester.tap(find.widgetWithText(ListTile, '08:00'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: albumsField, matching: find.byType(ControlBox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Follow Immich Media setting'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    saved =
        (jsonDecode(c.settings.get(defs.screensaverSchedule)) as List).single
            as Map;
    expect(saved.containsKey('immich_album'), isFalse);

    // Switching mode away from Immich hides Albums and strips immich_album.
    await c.settings.set(
      defs.screensaverSchedule,
      jsonEncode([
        {
          'at': '08:00',
          'mode': 'immich',
          'immich_album': [
            {'id': 'dim', 'name': 'Dim'},
          ],
        },
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '08:00'));
    await tester.pumpAndSettle();
    final modeField = find.descendant(
      of: find.widgetWithText(LabeledField, 'Screensaver'),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await tester.tap(modeField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clock').last);
    await tester.pumpAndSettle();
    expect(albumsField, findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    saved =
        (jsonDecode(c.settings.get(defs.screensaverSchedule)) as List).single
            as Map;
    expect(saved['mode'], 'clock');
    expect(saved.containsKey('immich_album'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('schedule Immich album picker disables before validation and '
      'fits target screen sizes', (tester) async {
    for (final size in const [
      Size(1200, 800), // Samsung S8 landscape
      Size(960, 800), // Echo Show 8 landscape
      Size(787, 393), // Echo Show 5 landscape
      Size(360, 640), // Narrow portrait phone
      Size(640, 360), // Narrow landscape phone
    ]) {
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.schedule_enabled': true,
        'ks.screensaver.immich_validated': false,
        'ks.screensaver.schedule': '[{"at":"21:00","mode":"immich"}]',
      });
      final c = AppContainer();
      await c.settings.init();
      c.commands.register(
        Command(
          name: 'immichAlbums',
          description: 'Fake Immich albums',
          handler: (_) async => CommandResult.ok([
            for (var i = 1; i <= 8; i++)
              {'id': 'a-$i', 'name': 'Album $i', 'count': i * 5},
          ]),
        ),
      );
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: SubpageSettingsScreen(
            container: c,
            category: 'Screensaver',
            subpage: 'Scheduled Screensavers',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, '21:00'));
      await tester.pumpAndSettle();
      expect(
        find.text('Set up and validate Immich Media first.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await c.settings.set(defs.screensaverImmichValidated, true);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '21:00'));
      await tester.pumpAndSettle();
      final albumsBox = find.descendant(
        of: find.widgetWithText(LabeledField, 'Albums'),
        matching: find.byType(ControlBox),
      );
      await tester.ensureVisible(albumsBox);
      await tester.pumpAndSettle();
      await tester.tap(albumsBox);
      await tester.pumpAndSettle();

      expect(find.text('Follow Immich Media setting'), findsOneWidget);
      expect(
        tester.getRect(find.text('Save').last).bottom,
        lessThanOrEqualTo(size.height),
      );
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
