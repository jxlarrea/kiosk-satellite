import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/color_recents.dart';
import 'package:kiosk_satellite/ui/color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Issue #1786: the color picker's recent colors dropped the opacity a color
// was saved with, so a see-through color came back fully opaque.
void main() {
  // Opens the picker on [initial] and gives what it answers.
  Future<Future<String?>> open(
    WidgetTester tester, {
    required String initial,
    required bool offerOpacity,
  }) async {
    late Future<String?> picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => picked = pickColor(
                context,
                initial: initial,
                title: 'Card background',
                offerOpacity: offerOpacity,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('a recent color sets the opacity it was saved with', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'color_picker.recent': ['30,136,229,102', '255,0,0'],
    });
    final picked = await open(tester, initial: '0,0,0', offerOpacity: true);

    expect(find.byTooltip('30, 136, 229 · 40%'), findsOneWidget);
    await tester.tap(find.byTooltip('30, 136, 229 · 40%'));
    await tester.pump();
    expect(find.text('30, 136, 229 · 40%'), findsOneWidget);

    // An opaque one sets it back to 100.
    await tester.tap(find.byTooltip('255, 0, 0'));
    await tester.pump();
    expect(find.text('255, 0, 0'), findsOneWidget);

    await tester.tap(find.byTooltip('30, 136, 229 · 40%'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await picked, '30,136,229,102');
  });

  testWidgets('a see-through color saved goes in the recent colors', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final picked = await open(
      tester,
      initial: '30,136,229,102',
      offerOpacity: true,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await picked, '30,136,229,102');
    expect(await ColorRecents.load(), ['30,136,229,102']);
  });

  testWidgets('a picker with no opacity shows the recent colors opaque', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'color_picker.recent': ['30,136,229,102', '30,136,229'],
    });
    final picked = await open(tester, initial: '0,0,0', offerOpacity: false);

    expect(find.byTooltip('30, 136, 229'), findsOneWidget);
    expect(find.byTooltip('30, 136, 229 · 40%'), findsNothing);
    await tester.tap(find.byTooltip('30, 136, 229'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await picked, '30,136,229');
  });

  // Issue #1816: the picker took a color only from its sliders and
  // swatches. A tap on the preview turns its values into a text field that
  // takes a hex or RGB color.
  group('a typed color', () {
    List<int?>? parse(String text) {
      final typed = parseColorEntry(text);
      return typed == null ? null : [typed.r, typed.g, typed.b, typed.opacity];
    }

    // Taps the preview and types [text] into the field it shows.
    Future<void> type(WidgetTester tester, String text) async {
      if (find.byType(TextField).evaluate().isEmpty) {
        await tester.tap(find.textContaining(RegExp(r'^\d+, \d+, \d+')));
        await tester.pump();
      }
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    Future<void> enter(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    bool marked(WidgetTester tester) =>
        tester
            .widget<TextField>(find.byType(TextField))
            .decoration
            ?.focusedBorder !=
        null;

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('reads as hex or as RGB values', () {
      expect(parse('#FFB347'), [255, 179, 71, null]);
      expect(parse('ffb347'), [255, 179, 71, null]);
      expect(parse(' #FB3 '), [255, 187, 51, null]);
      expect(parse('255, 179, 71'), [255, 179, 71, null]);
      expect(parse('255 179 71'), [255, 179, 71, null]);
      expect(parse('rgb(255,179,71)'), [255, 179, 71, null]);
      expect(parse('RGB(255 179 71)'), [255, 179, 71, null]);
    });

    test('can carry its opacity', () {
      expect(parse('#FFB34780'), [255, 179, 71, 50]);
      expect(parse('#FB38'), [255, 187, 51, 53]);
      expect(parse('rgba(30, 136, 229, 0.4)'), [30, 136, 229, 40]);
      expect(parse('rgba(30, 136, 229, .4)'), [30, 136, 229, 40]);
      expect(parse('rgb(30 136 229 / 40%)'), [30, 136, 229, 40]);
      expect(parse('30, 136, 229, 40%'), [30, 136, 229, 40]);
      expect(parse('30, 136, 229 · 40%'), [30, 136, 229, 40]);
      expect(parse('30, 136, 229, 1'), [30, 136, 229, 100]);
      expect(parse('30, 136, 229, 0'), [30, 136, 229, 0]);
    });

    test('is refused when it is not a color', () {
      for (final text in [
        '',
        '#',
        '#FFB34',
        '#GGB347',
        'FFB3470',
        '256, 0, 0',
        '-1, 0, 0',
        '1.5, 0, 0',
        '255, 179',
        '1, 2, 3, 4, 5',
        'red',
        'rgb(255, 179, 71',
        '255, 179, 71, 128',
        '255, 179, 71, 101%',
        '255, 179, 71, half',
      ]) {
        expect(parse(text), isNull, reason: text);
      }
    });

    testWidgets('a tap on the preview shows its values in a text field', (
      tester,
    ) async {
      await open(tester, initial: '30,136,229,102', offerOpacity: true);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('30, 136, 229 · 40%'));
      await tester.pump();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '30, 136, 229, 40%');
      // All of it is selected, so typing replaces it.
      expect(field.controller!.selection.start, 0);
      expect(field.controller!.selection.end, 17);
      expect(find.text('30, 136, 229 · 40%'), findsNothing);
    });

    testWidgets('Done takes the typed color', (tester) async {
      final picked = await open(tester, initial: '0,0,0', offerOpacity: false);
      await type(tester, '#FFB347');
      await enter(tester);

      expect(find.byType(TextField), findsNothing);
      expect(find.text('255, 179, 71'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '255,179,71');
    });

    testWidgets('a typed opacity is taken by a picker that has one', (
      tester,
    ) async {
      final picked = await open(tester, initial: '0,0,0', offerOpacity: true);
      await type(tester, 'rgba(30, 136, 229, 0.4)');
      await enter(tester);

      expect(find.text('30, 136, 229 · 40%'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '30,136,229,102');
    });

    testWidgets('a typed opacity is left out by a picker that has none', (
      tester,
    ) async {
      final picked = await open(tester, initial: '0,0,0', offerOpacity: false);
      await type(tester, '#1E88E566');
      await enter(tester);

      expect(find.text('30, 136, 229'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '30,136,229');
    });

    testWidgets('a color typed with no opacity leaves the opacity alone', (
      tester,
    ) async {
      await open(tester, initial: '0,0,0,102', offerOpacity: true);
      await type(tester, '#FFB347');
      await enter(tester);
      expect(find.text('255, 179, 71 · 40%'), findsOneWidget);
    });

    testWidgets('Save takes what is in the field', (tester) async {
      final picked = await open(tester, initial: '0,0,0', offerOpacity: false);
      await type(tester, '255, 179, 71');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '255,179,71');
    });

    testWidgets('text that is not a color stays, marked, and Save waits', (
      tester,
    ) async {
      final picked = await open(tester, initial: '0,0,0', offerOpacity: false);
      await type(tester, '#FFB34');
      expect(marked(tester), isFalse);
      await enter(tester);
      expect(marked(tester), isTrue);
      expect(find.text('#FFB34'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Card background'), findsOneWidget);
      expect(marked(tester), isTrue);

      // Typing clears the mark.
      await type(tester, '#FFB347');
      expect(marked(tester), isFalse);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '255,179,71');
    });

    testWidgets('a tap elsewhere takes a typed color and drops other text', (
      tester,
    ) async {
      await open(tester, initial: '0,0,0', offerOpacity: false);
      await type(tester, '#FFB347');
      await tester.tap(find.text('Card background'));
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('255, 179, 71'), findsOneWidget);

      await type(tester, 'nothing');
      await tester.tap(find.text('Card background'));
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('255, 179, 71'), findsOneWidget);
    });

    testWidgets('the field stays in view over a keyboard on a small screen', (
      tester,
    ) async {
      // An Echo Show 5 with its keyboard up.
      tester.view.physicalSize = const Size(787, 393);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'color_picker.recent': ['30,136,229,102', '255,0,0'],
      });
      final picked = await open(tester, initial: '0,0,0', offerOpacity: true);
      await tester.tap(find.text('0, 0, 0'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 190);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // All of the field shows in the part of the body left on screen,
      // which the title gave its place to.
      final body = tester.getRect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final field = tester.getRect(find.byType(TextField));
      expect(body.bottom, lessThanOrEqualTo(203));
      expect(field.top, greaterThanOrEqualTo(body.top));
      expect(field.bottom, lessThanOrEqualTo(body.bottom));
      expect(find.text('Card background'), findsNothing);

      // The field keeps what is typed while the keyboard comes and goes.
      await tester.enterText(find.byType(TextField), '#FFB347');
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.text('Card background'), findsOneWidget);
      expect(find.text('#FFB347'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await picked, '255,179,71');
    });
  });
}
