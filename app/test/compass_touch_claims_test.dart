import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/compass/compass_touch_claims.dart';

// A plugin overlay marks its own touches, so a drag on its slider is never
// taken for a Compass swipe. A touch beside it stays free.
void main() {
  testWidgets('a touch on the marked widget is claimed, one beside it is not', (
    tester,
  ) async {
    final seen = <int, bool>{};
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Listener(
          // An ancestor, like the Compass gesture layer: it hears the
          // touch after the marked widget did.
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) =>
              seen[e.pointer] = CompassTouchClaims.claimed(e.pointer),
          child: Stack(
            children: [
              const SizedBox.expand(),
              Positioned(
                left: 0,
                top: 0,
                width: 100,
                height: 100,
                child: CompassClaimTouches(
                  child: Container(color: const Color(0xFF000000)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final on = await tester.startGesture(const Offset(50, 50));
    final off = await tester.startGesture(const Offset(300, 300));
    expect(seen.values.toList(), [true, false]);
    await on.up();
    await off.up();
    // Lifted: the mark goes with it.
    expect(seen.keys.every((p) => !CompassTouchClaims.claimed(p)), isTrue);
  });

  // A dial on a native dashboard claims a touch on its ring only: a swipe
  // across its middle still moves Compass.
  testWidgets('with where, only a touch where it says is claimed', (
    tester,
  ) async {
    final seen = <bool>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => seen.add(CompassTouchClaims.claimed(e.pointer)),
          child: Align(
            alignment: Alignment.topLeft,
            child: CompassClaimTouches(
              where: (at) => at.dx < 50,
              child: Container(
                width: 100,
                height: 100,
                color: const Color(0xFF000000),
              ),
            ),
          ),
        ),
      ),
    );

    final left = await tester.startGesture(const Offset(20, 50));
    final right = await tester.startGesture(const Offset(80, 50));
    expect(seen, [true, false]);
    await left.up();
    await right.up();
  });
}
