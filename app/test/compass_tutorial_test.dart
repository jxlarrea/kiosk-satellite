import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/compass/compass_tutorial_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget host({
    required VoidCallback onDismiss,
    required VoidCallback onOpenQuickControls,
    bool animate = false,
    ThemeMode mode = ThemeMode.dark,
  }) => MaterialApp(
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: mode,
    home: Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.blueGrey),
          CompassTutorialOverlay(
            onDismiss: onDismiss,
            onOpenQuickControls: onOpenQuickControls,
            animateInTests: animate,
          ),
        ],
      ),
    ),
  );

  testWidgets('renders cleanly across S8, Echo Show 5 and Phone with animation', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1.0;

    for (final size in const [
      Size(1200, 800), // Samsung S8
      Size(960, 800), // Echo Show 8
      Size(800, 600), // Compact landscape / scaled tablet
      Size(787, 393), // Echo Show 5 (short side-by-side layout)
      Size(390, 780), // Phone portrait
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        host(onDismiss: () {}, onOpenQuickControls: () {}, animate: true),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 1400));
      expect(find.text('Swipe right to open Quick Controls'), findsOneWidget);
      expect(find.text('Open Quick Controls'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'overflow at $size');
    }
  });

  testWidgets('Got it dismisses and Open Quick Controls or swipe right opens menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var dismissed = 0;
    var opened = 0;

    await tester.pumpWidget(
      host(
        onDismiss: () => dismissed++,
        onOpenQuickControls: () => opened++,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
    expect(opened, 0);

    // Re-mount and tap Open Quick Controls
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      host(
        onDismiss: () => dismissed++,
        onOpenQuickControls: () => opened++,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Quick Controls'));
    await tester.pumpAndSettle();
    expect(opened, 1);

    // Re-mount and drag right across the tutorial overlay
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      host(
        onDismiss: () => dismissed++,
        onOpenQuickControls: () => opened++,
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CompassTutorialOverlay),
      const Offset(140, 0),
    );
    await tester.pumpAndSettle();
    expect(opened, 2);
  });
}
