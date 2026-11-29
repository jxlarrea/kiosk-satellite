import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/ground_control/ground_control_manager.dart';

/// The typed Ground Control address becomes the base URL the kiosk
/// connects to. A typed port wins, even 80 or 443. A URL without a port
/// uses its scheme's default and a bare host uses 10900.
void main() {
  String n(String typed) => GroundControlManager.normalizeAddress(typed);

  test('a bare host falls back to 10900', () {
    expect(n('192.168.1.10'), 'http://192.168.1.10:10900');
    expect(n('gc.local'), 'http://gc.local:10900');
    expect(n('  gc.local/  '), 'http://gc.local:10900');
  });

  test('a URL without a port uses its scheme default', () {
    expect(n('https://gc.example.com'), 'https://gc.example.com:443');
    expect(n('https://gc.example.com/'), 'https://gc.example.com:443');
    expect(n('HTTPS://gc.example.com'), 'https://gc.example.com:443');
    expect(n('http://192.168.1.10'), 'http://192.168.1.10:80');
    expect(n('  http://gc.local/  '), 'http://gc.local:80');
  });

  test('a typed port is kept, including the scheme default', () {
    expect(n('192.168.1.10:10900'), 'http://192.168.1.10:10900');
    expect(n('https://gc.example.com:443'), 'https://gc.example.com:443');
    expect(n('https://gc.example.com:443/'), 'https://gc.example.com:443');
    expect(n('http://gc.example.com:80'), 'http://gc.example.com:80');
    expect(n('gc.local:80'), 'http://gc.local:80');
    expect(n('https://gc.example.com:8443'), 'https://gc.example.com:8443');
    expect(n('http://gc.local:443'), 'http://gc.local:443');
  });

  test('IPv6 addresses keep their brackets', () {
    expect(n('[fd00::5]'), 'http://[fd00::5]:10900');
    expect(n('[fd00::5]:10900'), 'http://[fd00::5]:10900');
    expect(n('[fd00::5]:80'), 'http://[fd00::5]:80');
    expect(n('http://[fd00::5]:10900'), 'http://[fd00::5]:10900');
    expect(n('https://[fd00::5]:443'), 'https://[fd00::5]:443');
    expect(n('https://[fd00::5]'), 'https://[fd00::5]:443');
    expect(n('http://[fd00::5]'), 'http://[fd00::5]:80');
  });

  test('a bare IPv6 address gets brackets', () {
    expect(n('fd00::5'), 'http://[fd00::5]:10900');
    expect(
      n('fe80::1ff:fe23:4567:890a'),
      'http://[fe80::1ff:fe23:4567:890a]:10900',
    );
  });

  test('the base URL turns into the right socket URL', () {
    for (final (typed, ws) in [
      ('https://gc.example.com:443', 'wss://gc.example.com/api/kiosk'),
      ('https://gc.example.com', 'wss://gc.example.com/api/kiosk'),
      ('http://gc.example.com:80', 'ws://gc.example.com/api/kiosk'),
      ('[fd00::5]', 'ws://[fd00::5]:10900/api/kiosk'),
    ]) {
      final base = Uri.parse(n(typed));
      final uri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '/api/kiosk',
      );
      expect(uri.toString(), ws);
    }
  });
}
