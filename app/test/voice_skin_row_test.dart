import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/voice_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The skin rows open a dialog of their own instead of a menu, and used to
/// show the skin's name as plain text that nobody could tell was a choice.
void main() {
  for (final (name, size) in [
    ('a tablet', const Size(1280, 800)),
    ('a phone', const Size(390, 844)),
  ]) {
    testWidgets('the skin sits in a dropdown box on $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'ks.voice.skin': 'jarvis'});
      final c = AppContainer();
      await c.settings.init();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) =>
                  VoiceSkinRow(container: c, onChanged: () => setState(() {})),
            ),
          ),
        ),
      );
      final box = find.byType(ControlBox);
      expect(
        find.descendant(of: box, matching: find.text('Jarvis')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: box, matching: find.byIcon(Icons.arrow_drop_down)),
        findsOneWidget,
      );

      // The box opens the picker and shows what was picked.
      await tester.tap(box);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alexa'));
      await tester.pumpAndSettle();
      expect(c.settings.get(defs.voiceSkin), 'alexa');
      expect(
        find.descendant(of: box, matching: find.text('Alexa')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await c.settings.dispose();
    });
  }
}
