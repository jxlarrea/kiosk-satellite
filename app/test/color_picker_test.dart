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
}
