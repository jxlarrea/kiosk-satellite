import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/native_dashboard/weather_glyphs.dart';

void main() {
  testWidgets('every weather condition draws, by day and by night', (
    tester,
  ) async {
    const conditions = [
      'sunny',
      'clear-night',
      'partlycloudy',
      'cloudy',
      'fog',
      'rainy',
      'pouring',
      'snowy',
      'snowy-rainy',
      'hail',
      'lightning',
      'lightning-rainy',
      'windy',
      'windy-variant',
      'exceptional',
      null,
    ];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(
          children: [
            for (final night in [false, true])
              for (final dark in [false, true])
                for (final c in conditions)
                  WeatherGlyph(
                    condition: c,
                    size: 32,
                    night: night,
                    dark: dark,
                  ),
          ],
        ),
      ),
    );
    expect(find.byType(WeatherGlyph), findsNWidgets(conditions.length * 4));
    expect(tester.takeException(), isNull);
  });

  // The sun, the moon, the raindrops and the warning sign are filled with a
  // gradient restated over the bounds of each shape, so that Impeller does
  // not draw it with the shader that breaks on a PowerVR Rogue GE8300 with
  // Android 10. The colors below are those of the gradient as it is
  // designed: corner to corner of the box around the sun and the moon, top
  // to bottom of a drop and of the triangle of the sign, and held past both
  // ends.
  testWidgets('gradient fills keep their direction and their ends', (
    tester,
  ) async {
    const sunTop = Color(0xFFFCD34D);
    const sunBottom = Color(0xFFF59E0B);
    const moonTop = Color(0xFFB4DDF2);
    const moonBottom = Color(0xFF6CB5DA);
    const blueTop = Color(0xFF60A5FA);
    const blueBottom = Color(0xFF2563EB);

    Future<Color Function(int x, int y)> draw(String condition) async {
      final recorder = ui.PictureRecorder();
      WeatherGlyphPainter(
        condition: condition,
      ).paint(Canvas(recorder), const Size.square(64));
      final image = await recorder.endRecording().toImage(64, 64);
      final ByteData bytes = (await image.toByteData())!;
      return (x, y) {
        final at = (y * 64 + x) * 4;
        return Color.fromARGB(
          bytes.getUint8(at + 3),
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      };
    }

    void near(Color drawn, Color from, Color to, double t) {
      final want = Color.lerp(from, to, t)!;
      for (final (a, b) in [
        (drawn.a, want.a),
        (drawn.r, want.r),
        (drawn.g, want.g),
        (drawn.b, want.b),
      ]) {
        expect((a - b).abs() * 255, lessThan(4), reason: '$drawn for $want');
      }
    }

    await tester.runAsync(() async {
      // The sun's box runs from 21.5 to 42.5 both ways.
      final sun = await draw('sunny');
      near(sun(27, 27), sunTop, sunBottom, 12 / 42);
      near(sun(37, 37), sunTop, sunBottom, 32 / 42);
      near(sun(27, 37), sunTop, sunBottom, .5);
      near(sun(37, 27), sunTop, sunBottom, .5);

      // The moon's box runs from 17 to 47 both ways.
      final moon = await draw('clear-night');
      near(moon(22, 30), moonTop, moonBottom, 19 / 60);
      near(moon(30, 42), moonTop, moonBottom, 39 / 60);

      // A drop runs from 44 to 50 and its round end reaches past 50.
      final rain = await draw('rainy');
      near(rain(23, 44), blueTop, blueBottom, .5 / 6);
      near(rain(22, 49), blueTop, blueBottom, 5.5 / 6);
      near(rain(22, 50), blueTop, blueBottom, 1);

      // The sign's triangle runs from 12 to 51 and its round corners reach
      // past both.
      final sign = await draw('exceptional');
      near(sign(32, 10), sunTop, sunBottom, 0);
      near(sign(20, 31), sunTop, sunBottom, 19.5 / 39);
      near(sign(20, 52), sunTop, sunBottom, 1);
    });
  });
}
