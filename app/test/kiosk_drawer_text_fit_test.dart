import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/update/update_manager.dart';
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader(Ks.displayFont)
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  for (final (name, size, scale) in [
    ('a small landscape screen', const Size(960, 600), 1.0),
    ('a tablet', const Size(1280, 800), 1.0),
    ('a phone', const Size(400, 800), 1.0),
    ('a small landscape screen with large text', const Size(960, 600), 1.5),
    ('an Echo Show 5 with large text', const Size(786, 393), 1.5),
    ('a phone with large text', const Size(400, 800), 1.5),
    (
      'a small landscape screen with the largest text',
      const Size(960, 600),
      2.0,
    ),
    ('an Echo Show 5 with the largest text', const Size(786, 393), 2.0),
    ('a phone with the largest text', const Size(400, 800), 2.0),
  ]) {
    testWidgets('the text of Quick Controls fits on $name', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = AppContainer();
      await container.settings.init();
      container.device.appVersion = 'test';
      await container.settings.set(defs.deviceName, 'Office display');
      container.update.available.value = const UpdateInfo(
        version: '9.9.9',
        apkUrl: '',
        notes: '',
        releaseUrl: '',
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await container.settings.dispose();
        await container.bus.dispose();
        await container.log.dispose();
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: KioskDrawer(
              container: container,
              onClose: () {},
              onSettings: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      // The foot is a fixed height, so a button with too much padding of
      // its own clips the label instead of overflowing.
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Update available'),
          matching: find.byType(RichText),
        ),
      );
      expect(
        label.size.height,
        greaterThanOrEqualTo(label.getMinIntrinsicHeight(label.size.width)),
      );
      final icon = tester.getSize(find.byIcon(Icons.system_update_outlined));
      expect(icon.height, icon.width);
      // The names on the page cards fit without a break inside a word.
      for (final name in ['Settings', 'Alarms', 'Timers', 'Calendar']) {
        final card = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(name), matching: find.byType(RichText)),
        );
        expect(
          card.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(card.size.width),
          reason: name,
        );
      }
      // The section headings keep their distance from what they are over.
      final heading = tester.getRect(find.text('OPEN'));
      final below = tester.getRect(
        find
            .ancestor(
              of: find.text('Settings'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(below.top - heading.bottom, greaterThanOrEqualTo(11));
      // The header and the pills overflow when they are too short.
      expect(tester.takeException(), isNull);
    });
  }
}
