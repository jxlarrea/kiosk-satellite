import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/touch_activity_listener.dart';

void main() {
  testWidgets('a finger reports once, and once more when it drags', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      TouchActivityListener(
        onTouch: () => log.add('touch'),
        onDrag: () => log.add('drag'),
        child: const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    // A tap that wobbles is still a tap.
    var finger = await tester.startGesture(const Offset(200, 200));
    await finger.moveBy(const Offset(8, 4));
    await finger.up();
    expect(log, ['touch']);
    log.clear();

    finger = await tester.startGesture(const Offset(200, 200));
    for (var i = 0; i < 5; i++) {
      await finger.moveBy(const Offset(12, 0));
    }
    await finger.up();
    expect(log, ['touch', 'drag']);
    log.clear();

    // Each finger counts from where it came down.
    final first = await tester.startGesture(const Offset(100, 100), pointer: 7);
    final second = await tester.startGesture(
      const Offset(400, 400),
      pointer: 8,
    );
    await second.moveBy(const Offset(0, 30));
    await first.moveBy(const Offset(2, 0));
    await first.up();
    await second.cancel();
    expect(log, ['touch', 'touch', 'drag']);
  });
}
