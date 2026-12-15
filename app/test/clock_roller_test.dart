import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/clock_faces.dart';

void main() {
  group('flip clock colors', () {
    // The wall is its own picker now, not a shade derived from the cards:
    // the derived shade read as an unwanted gradient on OLED panels
    // (issue #391), and the defaults are that issue's reference look,
    // light digits on near-black cards over a pure black wall.
    test('the wall is a picked color with the OLED defaults', () {
      expect(defs.screensaverFlipBackdropColor.key, endsWith('_color'));
      expect(defs.screensaverFlipBackdropColor.defaultValue, '0,0,0');
      expect(
        defs.screensaverFlipBackdropColor.dependsOn,
        'screensaver.clock_style',
      );
      expect(defs.screensaverFlipBackdropColor.dependsOnValue, 'flip');
      expect(defs.screensaverFlipBgColor.defaultValue, '20,20,20');
      expect(defs.screensaverFlipDigitColor.defaultValue, '250,250,250');
    });
  });
  group('rollerProgress', () {
    test('minute and hour digits reflect elapsed fraction of their period', () {
      final p = rollerProgress(DateTime(2026, 7, 27, 9, 52, 30), true);
      // Hour tens: '0' holds from 00:00 to 10:00 in 24h mode.
      expect(p[0], closeTo((9 * 3600 + 52 * 60 + 30) / (10 * 3600), 1e-9));
      // Hour ones: 52m30s into its hour.
      expect(p[1], closeTo((52 * 60 + 30) / 3600, 1e-9));
      // Minute tens: 2m30s into its ten minutes.
      expect(p[2], closeTo((2 * 60 + 30) / 600, 1e-9));
      // Minute ones: half a minute in.
      expect(p[3], closeTo(0.5, 1e-9));
    });

    test('a digit that just changed starts at zero', () {
      final p = rollerProgress(DateTime(2026, 7, 27, 10, 0, 0), true);
      expect(p, everyElement(closeTo(0, 1e-9)));
    });

    test('a digit about to change approaches one', () {
      final p = rollerProgress(DateTime(2026, 7, 27, 9, 59, 59), true);
      // The coarsest wheel here is the minute-ones digit, whose last whole
      // second sits at 59/60.
      for (final v in p) {
        expect(v, greaterThan(0.98));
        expect(v, lessThan(1.0));
      }
    });

    test('24h hour tens knows its irregular late-night period', () {
      // '2' holds from 20:00 to 00:00 — a 4 hour period, not 10.
      final p = rollerProgress(DateTime(2026, 7, 27, 23, 0, 0), true);
      expect(p[0], closeTo(3 / 4, 1e-9));
    });

    test('12h hour tens follows the display digit, not the raw hour', () {
      // Displayed 09: its tens digit '0' has held since 01:00 and flips to
      // '1' at 10:00 — a 9 hour period, 8 hours in.
      final p = rollerProgress(DateTime(2026, 7, 27, 9, 0, 0), false);
      expect(p[0], closeTo(8 / 9, 1e-9));
      // 11:59 PM: the tens '1' holds through midnight (12 AM keeps it), so
      // it is nowhere near a change.
      final q = rollerProgress(DateTime(2026, 7, 27, 23, 59, 0), false);
      expect(q[0], lessThan(0.9));
    });
  });

  group('RollerClockFace drift timer', () {
    testWidgets('steps per physical pixel rather than per frame and pauses '
        'when TickerMode is muted', (tester) async {
      tester.view.physicalSize = const Size(960, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var builds = 0;
      final enabled = ValueNotifier<bool>(true);
      addTearDown(enabled.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: enabled,
            builder: (context, on, _) => TickerMode(
              enabled: on,
              child: RollerClockFace(
                use24h: true,
                digitColor: Colors.white,
                scale: 0.85,
                fontFamily: 'Rubik',
              ),
            ),
          ),
        ),
      );

      // Count Transform.translate offset changes across 60Hz pumps. On a
      // 480px panel at scale 0.85, travel is ~155px per 60s (~387ms per
      // physical pixel), so pumping five 16ms frames inside the same second
      // triggers zero extra drift rebuilds unless right on a minute edge.
      List<Offset> offsets() => tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(RollerClockFace),
              matching: find.byType(Transform),
            ),
          )
          .map((t) => Offset(t.transform.storage[12], t.transform.storage[13]))
          .toList();

      final initial = offsets();
      expect(initial, hasLength(4));

      // Muting TickerMode cancels the drift timer completely.
      enabled.value = false;
      await tester.pump();
      final mutedOffsets = offsets();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
        if (!listEquals(offsets(), mutedOffsets)) builds++;
      }
      expect(builds, 0);

      // Re-enabling TickerMode resumes drift updates.
      enabled.value = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(offsets(), isNot(equals(mutedOffsets)));

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
