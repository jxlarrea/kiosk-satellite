import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/intercom/intercom_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/entity_picker.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Answer automatically for and Always ring for (issue #2139) on the device's
// Intercom page. The calls themselves are in intercom_manager_test.dart.
void main() {
  setUp(PickCatalog.reset);

  test('the lists stay out of a new fleet profile with the answer mode', () {
    final keys = {
      defs.intercomAutoAnswerFor.key,
      defs.intercomAlwaysRingFor.key,
    };
    expect(defs.fleetDefaultExcluded, containsAll(keys));
    expect(defs.intercomAutoAnswerFor.perDevice, isFalse);
    expect(defs.intercomAlwaysRingFor.perDevice, isFalse);
    // A profile still on the list from before them moves to this one.
    final lists = [
      ...defs.fleetFormerDefaultExcluded,
      defs.fleetDefaultExcluded,
    ];
    final joinedAt = lists.indexWhere((list) => list.containsAll(keys));
    expect(joinedAt, greaterThan(0));
    expect(lists[joinedAt].difference(lists[joinedAt - 1]), keys);
  });

  Future<AppContainer> open(
    WidgetTester tester,
    Map<String, Object> prefs,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ks.intercom.enabled': true,
      ...prefs,
    });
    final container = AppContainer();
    await container.settings.init();
    container.commands.register(
      Command(
        name: 'intercomStatus',
        description: 'stub',
        handler: (_) async => const CommandResult.ok({
          'enabled': true,
          'available': true,
          'kiosks': [
            {
              'id': 'bedroom',
              'name': 'Bedroom',
              'address': '192.168.1.71',
              'status': 'offline',
              'statusText': 'Offline',
            },
            {
              'id': 'kitchen',
              'name': 'Kitchen',
              'address': '192.168.1.70',
              'status': 'ready',
              'statusText': 'Ready',
            },
          ],
        }),
      ),
    );
    // Tall enough that the page renders whole: off-screen rows do not exist.
    tester.view.physicalSize = const Size(900, 6000);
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
    return container;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Finder inPicker(String text) =>
      find.descendant(of: find.byType(ItemPicker), matching: find.text(text));

  testWidgets('Ring has Answer automatically for, with kiosks alone', (
    tester,
  ) async {
    final container = await open(tester, const {});
    expect(find.text('Answer automatically for'), findsOneWidget);
    expect(find.text('Always ring for'), findsNothing);
    expect(find.text('Answer with camera on'), findsNothing);
    await tester.tap(find.text('No kiosks picked'));
    await settle(tester);
    expect(inPicker('Kitchen'), findsOneWidget);
    expect(inPicker('Bedroom'), findsOneWidget);
    // A door phone answered on its own would open the microphone to
    // whoever is outside.
    expect(inPicker('Callers that are not kiosks'), findsNothing);
    await tester.tap(inPicker('Kitchen'));
    await settle(tester);
    await tester.tap(find.text('Done'));
    await settle(tester);
    final saved = IntercomCaller.parse(
      container.settings.get(defs.intercomAutoAnswerFor),
    ).single;
    expect((saved.id, saved.name), ('kitchen', 'Kitchen'));
    expect(container.settings.get(defs.intercomAlwaysRingFor), '[]');
    expect(find.text('No kiosks picked'), findsNothing);
    // The pick makes Answer with camera on mean something.
    expect(find.text('Answer with camera on'), findsOneWidget);
  });

  testWidgets('Answer automatically has Always ring for, with the callers '
      'that are not kiosks first', (tester) async {
    final container = await open(tester, const {
      'ks.intercom.answer_mode': 'auto',
    });
    expect(find.text('Always ring for'), findsOneWidget);
    expect(find.text('Answer automatically for'), findsNothing);
    await tester.tap(find.text('No callers picked'));
    await settle(tester);
    final others = inPicker('Callers that are not kiosks');
    expect(
      tester.getTopLeft(others).dy,
      lessThan(tester.getTopLeft(inPicker('Bedroom')).dy),
    );
    await tester.tap(others);
    await settle(tester);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(
      container.settings.get(defs.intercomAlwaysRingFor),
      '[{"id":"${defs.intercomNotKiosks}","name":""}]',
    );
    expect(find.text('Callers that are not kiosks'), findsOneWidget);
  });

  testWidgets('Do not disturb has neither', (tester) async {
    await open(tester, const {'ks.intercom.answer_mode': 'dnd'});
    expect(find.text('Answer mode'), findsOneWidget);
    expect(find.text('Always ring for'), findsNothing);
    expect(find.text('Answer automatically for'), findsNothing);
  });
}
