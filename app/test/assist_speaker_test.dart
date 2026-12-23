import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/ground_control/mine.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/voice/assist_view.dart';
import 'package:kiosk_satellite/ui/assist/assist_overlay.dart';
import 'package:kiosk_satellite/ui/recognition_card_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Appearance > Ground Control Voice Match: the name and the picture of the
/// person talking on the voice overlay.
void main() {
  late AppContainer c;

  Future<void> start(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    c = AppContainer();
    await c.settings.init();
    // A companion screen: this test starts no voice session.
    await c.settings.set(defs.voiceEnabled, true);
    await c.settings.set(defs.voiceCompanionMode, true);
    await c.settings.set(defs.groundControlEnabled, true);
    await c.settings.set(defs.voiceMatchEnabled, true);
    await c.settings.set(defs.haToken, 'tok');
    c.groundControl.haStateOf = (entity) async => {
      'attributes': {
        if (entity == 'person.ana') 'entity_picture': 'http://ha.local/ana.png',
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AssistOverlay(container: c)),
      ),
    );
  }

  Future<void> show(
    WidgetTester tester, {
    bool docked = false,
    String command = 'Turn on the lights',
    String speaker = 'Ana',
    String person = 'person.ana',
  }) async {
    c.voice.view.value = AssistView(
      phase: AssistPhase.listening,
      docked: docked,
      command: command,
      speaker: speaker,
      speakerColor: '#3366FF',
      speakerPerson: person,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> hide(WidgetTester tester) async {
    c.voice.view.value = AssistView.hidden;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> end(WidgetTester tester) async {
    await hide(tester);
    await tester.pumpWidget(const SizedBox());
    await c.settings.dispose();
  }

  final name = find.textContaining('Ana', findRichText: true);
  final disc = find.byType(PersonDisc);

  testWidgets('the name and the picture in their color, full screen and '
      'docked', (tester) async {
    await start(tester);
    for (final docked in [false, true]) {
      await show(tester, docked: docked);
      expect(name, findsOneWidget);
      final shown = tester.widget<PersonDisc>(disc);
      expect(shown.picture, 'http://ha.local/ana.png');
      expect(shown.token, 'tok');
      expect(shown.color, const Color(0xFF3366FF));
    }
    // Before anything is said the docked bubble shows them with Listening…
    await show(tester, docked: true, command: '');
    expect(disc, findsOneWidget);
    expect(name, findsOneWidget);
    await end(tester);
  });

  testWidgets('without a picture their initial shows', (tester) async {
    await start(tester);
    await show(tester, person: 'person.leo', speaker: 'Leo');
    expect(tester.widget<PersonDisc>(disc).picture, isNull);
    expect(find.text('L'), findsOneWidget);
    await hide(tester);
    // Not linked to a Home Assistant person at all.
    await show(tester, person: '');
    expect(find.text('A'), findsOneWidget);
    await end(tester);
  });

  testWidgets('each setting hides its part and Show who is talking both', (
    tester,
  ) async {
    await start(tester);
    await c.settings.set(defs.voiceShowSpeakerName, false);
    await show(tester);
    expect(disc, findsOneWidget);
    expect(name, findsNothing);
    await c.settings.set(defs.voiceShowSpeakerName, true);
    await c.settings.set(defs.voiceShowSpeakerPicture, false);
    await tester.pump();
    expect(disc, findsNothing);
    expect(name, findsOneWidget);
    await c.settings.set(defs.voiceShowSpeakerPicture, true);
    await hide(tester);
    await c.settings.set(defs.voiceMatchShowSpeaker, false);
    await show(tester);
    expect(disc, findsNothing);
    expect(name, findsNothing);
    expect(find.text('Turn on the lights'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a voice nobody enrolled shows neither', (tester) async {
    await start(tester);
    await show(tester, speaker: '', person: '');
    expect(disc, findsNothing);
    await end(tester);
  });

  test('both settings follow Show who is talking and are on by default', () {
    for (final def in [
      defs.voiceShowSpeakerName,
      defs.voiceShowSpeakerPicture,
    ]) {
      expect(def.defaultValue, isTrue);
      expect(def.section, 'Ground Control Voice Match');
      expect(def.subpage, 'Appearance');
      expect(def.groundControl, 'voice');
      expect(def.dependsOn, defs.voiceEnabled.key);
      expect(def.alsoDependsOn, defs.voiceMatchShowSpeaker.key);
    }
  });

  test('a speaker takes the color and the person of their user', () async {
    SharedPreferences.setMockInitialValues({});
    final c = AppContainer();
    await c.settings.init();
    c.groundControl.people = [
      {
        'id': 'g1',
        'name': 'Ana',
        'things': {'person': 'person.ana'},
      },
    ];
    // Without a user, Ground Control's own.
    final plain = c.voice.speakerProfile!('g1', 'Ana');
    expect(plain.color, isNull);
    expect(plain.person, thingsOf('g1', c.groundControl.people)['person']);
    await c.users.init();
    await c.settings.set(
      defs.usersDirectory,
      '[{"id":"u1","name":"Ana M","roleId":"admin","color":"51,102,255",'
      '"personEntity":"person.ana_m","groundControlId":"g1"}]',
    );
    await pumpEventQueue();
    final linked = c.voice.speakerProfile!('g1', 'Ana');
    expect(linked.color, '#3366ff');
    expect(linked.person, 'person.ana_m');
    await c.users.dispose();
    await c.settings.dispose();
  });
}
