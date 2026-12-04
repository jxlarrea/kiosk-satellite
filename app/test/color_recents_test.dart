import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/color_recents.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('keeps the last colors, newest first and each once', () async {
    expect(await ColorRecents.load(), isEmpty);
    await ColorRecents.remember('255,0,0');
    await ColorRecents.remember('0, 128, 0');
    await ColorRecents.remember('255,0,0');
    expect(await ColorRecents.load(), ['255,0,0', '0,128,0']);
  });

  test('keeps only the newest eight', () async {
    for (var i = 0; i < 10; i++) {
      await ColorRecents.remember('$i,$i,$i');
    }
    final recent = await ColorRecents.load();
    expect(recent.length, ColorRecents.size);
    expect(recent.first, '9,9,9');
    expect(recent.last, '2,2,2');
  });

  test('reads a color as whole channels from 0 to 255', () {
    expect(normalRgb('300, -4, 12'), '255,0,12');
    expect(normalRgb('nope'), '250,250,250');
  });
}
