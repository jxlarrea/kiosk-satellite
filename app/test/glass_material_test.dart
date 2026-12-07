import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/native_dashboard/glass_material.dart';

/// Lets the shaders load and the pictures be taken, which happens outside
/// the test's own clock.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
  }
}

Widget body() => GlassBody(
  radius: BorderRadius.circular(20),
  tint: const Color(0x6B1C1C1E),
  fallback: const BoxDecoration(color: Color(0xFF123456)),
  child: const SizedBox(width: 200, height: 120),
);

bool fallbackShown(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .any(
      (box) => box.decoration == const BoxDecoration(color: Color(0xFF123456)),
    );

void main() {
  testWidgets('a glass body with no scene above it is its fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: body()),
      ),
    );
    await settle(tester);
    expect(fallbackShown(tester), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene takes a sharp and a blurred picture of its source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GlassPlate? plate;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: true,
          child: Builder(
            builder: (context) {
              plate = GlassScene.maybeOf(context);
              return Stack(
                fit: StackFit.expand,
                children: [
                  const GlassSource(
                    child: ColoredBox(color: Color(0xFF204060)),
                  ),
                  Center(child: body()),
                ],
              );
            },
          ),
        ),
      ),
    );
    await settle(tester);
    // One pixel a point for the sharp one, an eighth of that each way for
    // the blurred one.
    expect(plate!.sharp!.width, 800);
    expect(plate!.sharp!.height, 480);
    expect(plate!.soft!.width, 100);
    expect(plate!.soft!.height, 60);
    // The body draws glass now, not its fallback.
    expect(fallbackShown(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene that is off takes no pictures', (tester) async {
    GlassPlate? plate;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: false,
          child: Builder(
            builder: (context) {
              plate = GlassScene.maybeOf(context);
              return Stack(
                children: [
                  const GlassSource(
                    child: ColoredBox(color: Color(0xFF204060)),
                  ),
                  body(),
                ],
              );
            },
          ),
        ),
      ),
    );
    await settle(tester);
    expect(plate, isNull);
    expect(fallbackShown(tester), isTrue);
  });

  testWidgets('glass over what is on screen looks through one picture of it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dialog = ValueNotifier(false);
    addTearDown(dialog.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const GlassStillSource(child: ColoredBox(color: Color(0xFF204060))),
            ValueListenableBuilder(
              valueListenable: dialog,
              builder: (context, open, _) => open
                  ? GlassStill(child: Center(child: body()))
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
    await settle(tester);
    // Nothing is drawn in glass until something comes up over the source.
    expect(find.byType(GlassBody), findsNothing);
    dialog.value = true;
    await settle(tester);
    expect(find.byType(GlassBody), findsOneWidget);
    expect(fallbackShown(tester), isFalse);
    expect(tester.takeException(), isNull);
  });
}
