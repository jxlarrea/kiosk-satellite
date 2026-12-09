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
    expect(normalColor('300, -4, 12'), '255,0,12');
    expect(normalColor('nope'), '250,250,250');
    expect(normalColor('1,2,3,4,5'), '250,250,250');
  });

  // Issue #1786: a color saved see-through came back fully opaque.
  test('keeps the opacity a color was saved with', () async {
    await ColorRecents.remember('30,136,229,102');
    await ColorRecents.remember('30,136,229');
    await ColorRecents.remember('30, 136, 229, 300');
    expect(await ColorRecents.load(), ['30,136,229', '30,136,229,102']);
    await ColorRecents.remember('30,136,229,102');
    expect(await ColorRecents.load(), ['30,136,229,102', '30,136,229']);
  });

  test('shows each color once to a picker with no opacity', () {
    expect(
      ColorRecents.opaque([
        '30,136,229,102',
        '255,0,0',
        '30,136,229',
        '0,0,0,0',
      ]),
      ['30,136,229', '255,0,0', '0,0,0'],
    );
  });
}
