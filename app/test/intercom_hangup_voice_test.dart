import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Hang up call by saying (issue #1976): the stop word, the wake word or
// either ends an intercom call. The call side is in
// intercom_manager_test.dart and the listening side in wake_word_test.dart.
void main() {
  group('the setting', () {
    test('is off until someone picks a word', () {
      final def = defs.intercomHangupVoice;
      expect(def.defaultValue, 'off');
      expect(def.options, ['off', 'stop_word', 'wake_word', 'both']);
      expect(def.section, 'Talk');
      expect(def.dependsOn, defs.intercomEnabled.key);
    });

    test('warns that a conversation sets the words off', () {
      final hint = defs.intercomHangupVoice.description;
      expect(hint, contains('most likely trigger'));
      expect(hint, contains('regular conversation'));
      expect(hint, contains('end the call'));
      expect(hint, contains('Only enable if truly needed'));
    });

    test('stays out of a new fleet profile and can be added back', () {
      final def = defs.intercomHangupVoice;
      expect(def.perDevice, isFalse);
      expect(defs.fleetDefaultExcluded, contains(def.key));
      // A profile still on the list from before the setting moves to the
      // list that added it, which is that list plus the setting.
      final lists = [
        ...defs.fleetFormerDefaultExcluded,
        defs.fleetDefaultExcluded,
      ];
      final joinedAt = lists.indexWhere((list) => list.contains(def.key));
      expect(joinedAt, greaterThan(0));
      expect(lists[joinedAt].difference(lists[joinedAt - 1]), {def.key});
    });
  });

  // The on device settings draw the row from the definition, as the remote
  // admin does: on the Intercom page under Talk, after the hang up button.
  testWidgets('the Intercom page has the row under the hang up button', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'ks.intercom.enabled': true});
    final container = AppContainer();
    await container.settings.init();
    // Tall enough that the page renders whole: off-screen rows do not exist.
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Intercom').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Hang up call by saying'), findsOneWidget);
    expect(
      find.textContaining('will most likely trigger during a regular'),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('Hang up call by saying')).dy,
      greaterThan(
        tester
            .getTopLeft(find.text('Hang up call when pressing this button'))
            .dy,
      ),
    );
  });
}
