import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Screensaver > Face Detection > Ground Control Vision Match: its own
/// group, there only with Face Recognition on Ground Control, with Detect
/// faces as Anyone or Allowed users on this kiosk and Only allowed users
/// dismiss it under it.
void main() {
  Future<void> open(WidgetTester tester, Map<String, Object> extra) async {
    SharedPreferences.setMockInitialValues({
      'ks.camera.enabled': true,
      'ks.ground_control.enabled': true,
      'ks.vision_match.enabled': true,
      'ks.vision_match.face_detection': true,
      'ks.screensaver.dismiss_on_face': true,
      ...extra,
    });
    final c = AppContainer();
    await c.settings.init();
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SubpageSettingsScreen(
          container: c,
          category: 'Screensaver',
          subpage: 'Face Detection',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// A row whose title carries the GC tag: the tag is part of the title's
  /// text, so the title is not the whole of it.
  Finder tagged(String title) => find.textContaining(
    RegExp('^${RegExp.escape(title)}'),
    findRichText: true,
  );

  testWidgets(
    'with Face Recognition on: the group, Detect faces and Only allowed users dismiss it',
    (tester) async {
      await open(tester, {
        'ks.vision_match.face_recognition': true,
        'ks.screensaver.face_who': 'allowed',
      });
      expect(find.text('Ground Control Vision Match'), findsOneWidget);
      expect(tagged('Detect faces'), findsWidgets);
      expect(find.text('Allowed users on this kiosk'), findsWidgets);
      expect(tagged('Only allowed users dismiss it'), findsWidgets);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('Anyone hides Only allowed users dismiss it', (tester) async {
    await open(tester, {'ks.vision_match.face_recognition': true});
    expect(tagged('Detect faces'), findsWidgets);
    expect(tagged('Only allowed users dismiss it'), findsNothing);
  });

  testWidgets('without Face Recognition the group only has Look for faces in '
      'the dark, which needs no names', (tester) async {
    await open(tester, {
      'ks.vision_match.face_recognition': false,
      'ks.screensaver.face_who': 'allowed',
      'ks.screensaver.face_light': true,
    });
    expect(find.text('Ground Control Vision Match'), findsOneWidget);
    expect(tagged('Look for faces in the dark'), findsWidgets);
    expect(tagged('Detect faces'), findsNothing);
    expect(tagged('Face light'), findsNothing);
    expect(tagged('Screen light brightness'), findsNothing);
  });

  testWidgets('without Face Detection on Ground Control the group is not '
      'there', (tester) async {
    await open(tester, {
      'ks.vision_match.face_detection': false,
      'ks.vision_match.face_recognition': true,
      'ks.screensaver.face_who': 'people',
      'ks.screensaver.face_dark_looks': true,
      'ks.screensaver.face_light': true,
    });
    expect(find.text('Ground Control Vision Match'), findsNothing);
    expect(tagged('Look for faces in the dark'), findsNothing);
    expect(find.text('Detect faces'), findsNothing);
    expect(tagged('Face light'), findsNothing);
  });

  testWidgets('Face light shows its light, brightness and fade once it is '
      'on, and the screen light rows go with the flashlight', (tester) async {
    await open(tester, {'ks.vision_match.face_recognition': true});
    expect(tagged('Face light'), findsWidgets);
    expect(find.text('Light'), findsNothing);
    expect(tagged('Screen light brightness'), findsNothing);
  });

  testWidgets('Face light on with the screen light', (tester) async {
    await open(tester, {
      'ks.vision_match.face_recognition': true,
      'ks.screensaver.face_light': true,
    });
    expect(find.text('Light'), findsOneWidget);
    expect(tagged('Screen light brightness'), findsWidgets);
    expect(tagged('Screen light fade-in'), findsWidgets);
  });

  testWidgets('Face light on with the flashlight', (tester) async {
    await open(tester, {
      'ks.vision_match.face_recognition': true,
      'ks.screensaver.face_light': true,
      'ks.screensaver.face_light_source': 'flashlight',
    });
    expect(find.text('Light'), findsOneWidget);
    expect(tagged('Screen light brightness'), findsNothing);
    expect(tagged('Screen light fade-in'), findsNothing);
  });
}
