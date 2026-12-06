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
}
