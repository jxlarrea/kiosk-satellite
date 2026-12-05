import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/browser/browser_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A native start dashboard (a ks://dashboard start URL) with the dashboard
/// page still in use, for a Compass dashboard view, view rotation, the
/// dashboard screensaver or Voice Satellite. Asking a ks:// link for its
/// origin threw while the WebView was built, which left the kiosk with no
/// WebView and the watchdog restarting it over and over.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BrowserManager browser;

  Future<void> build(String start) async {
    SharedPreferences.setMockInitialValues({
      'ks.browser.start_url': start,
      'ks.ha.url': 'http://192.168.1.10:8123',
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    browser = BrowserManager(bus, commands, log, settings);
    await browser.init();
  }

  tearDown(() async => browser.dispose());

  test('a ks://dashboard link is not a custom page', () async {
    await build('ks://dashboard/home/home');
    expect(browser.isCustomPage('ks://dashboard/home/home'), isFalse);
    expect(browser.isCustomPage('ks://calendar'), isFalse);
  });

  test('the page opens on Home Assistant under a native start', () async {
    await build('ks://dashboard/home/home');
    expect(browser.pageStartUrl, 'http://192.168.1.10:8123/');
  });

  test('any other start URL is the page start as it is', () async {
    await build('http://192.168.1.10:8123/lovelace/home');
    expect(browser.pageStartUrl, 'http://192.168.1.10:8123/lovelace/home');
  });
}
