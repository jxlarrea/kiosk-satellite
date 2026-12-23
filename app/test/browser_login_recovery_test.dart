import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/browser/browser_manager.dart';
import 'package:kiosk_satellite/managers/browser/login_page.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A page that records the addresses it was asked to load.
class _Page extends Fake implements PlatformInAppWebViewController {
  final List<String> loads = [];
  final List<String> scripts = [];

  @override
  int getViewId() => 1;

  @override
  Future<WebUri?> getUrl() async => null;

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    scripts.add(source);
    return null;
  }

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    loads.add(urlRequest.url.toString());
  }
}

/// The login page the frontend at [origin] sends [page] to.
String login(String page, {String origin = 'http://127.0.0.1:2325'}) =>
    '$origin/auth/authorize?response_type=code'
    '&redirect_uri=${Uri.encodeComponent(page)}'
    '&client_id=${Uri.encodeComponent('$origin/')}'
    '&state=abc%3D&code_challenge=xyz&code_challenge_method=S256';

/// The dashboard on Home Assistant's login page (issue #2095): the kiosk
/// signs in by itself, but the login form never reads the session it
/// stores, so nothing took the page away from there until a restart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isHaLoginPage', () {
    test("the frontend's own redirect is one", () {
      // The address from the issue.
      expect(
        isHaLoginPage(
          'http://127.0.0.1:2325/auth/authorize?response_type=code&'
          'redirect_uri=http%3A%2F%2F127.0.0.1%3A2325%2Fdashboard-kiosk%2F0'
          '%3Fauth_callback%3D1&client_id=http%3A%2F%2F127.0.0.1%3A2325%2F&'
          'state=eyJoYXNz&code_challenge=ssPA&code_challenge_method=S256',
        ),
        isTrue,
      );
    });

    test('other pages are not', () {
      for (final url in [
        '',
        'about:blank',
        'chrome-error://chromewebdata/',
        'http://127.0.0.1:2325/dashboard-kiosk/0',
        'http://127.0.0.1:2325/auth/authorize',
        'http://127.0.0.1:2325/auth/authorize?redirect_uri=',
        'http://127.0.0.1:2325/auth/authorize?redirect_uri=%zz',
        'http://127.0.0.1:2325/auth/authorize?redirect_uri=%FF',
        'http://127.0.0.1:2325/lovelace/0?next=/auth/authorize',
        // Another app that signs in with Home Assistant.
        login('http://192.168.1.10:8095/?auth_callback=1'),
        login('homeassistant://auth-callback'),
      ]) {
        expect(isHaLoginPage(url), isFalse, reason: url);
        expect(haLoginReturnUrl(url), isNull, reason: url);
      }
    });
  });

  group('haLoginReturnUrl', () {
    test('is the page without what the login adds', () {
      expect(
        haLoginReturnUrl(login('http://127.0.0.1:2325/a/0?auth_callback=1')),
        'http://127.0.0.1:2325/a/0',
      );
      expect(
        haLoginReturnUrl(
          login(
            'http://127.0.0.1:2325/a/b%20c?kiosk&x=1%262&state=q&code=1'
            '&auth_callback=1',
          ),
        ),
        'http://127.0.0.1:2325/a/b%20c?kiosk&x=1%262',
      );
    });

    test('is never the login page itself', () {
      expect(
        haLoginReturnUrl(
          login('http://127.0.0.1:2325/auth/authorize?auth_callback=1'),
        ),
        isNull,
      );
    });
  });

  group('recovery', () {
    const start = 'http://192.168.1.10:8123/dashboard-kiosk/0';
    const proxiedStart = 'http://127.0.0.1:2325/dashboard-kiosk/0';

    late BrowserManager browser;
    late SettingsManager settings;
    late EventBus bus;
    late CommandRegistry commands;
    late Logger log;
    late _Page page;
    late String state;
    late String probe;

    Future<void> build({
      Map<String, Object> extra = const {},
      bool proxy = true,
    }) async {
      SharedPreferences.setMockInitialValues({
        'ks.browser.start_url': start,
        'ks.ha.url': 'http://192.168.1.10:8123',
        'ks.ha.token': 'llat',
        ...extra,
      });
      bus = EventBus();
      log = Logger();
      commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      await settings.set(defs.haToken, extra['ks.ha.token'] ?? 'llat');
      browser = BrowserManager(bus, commands, log, settings);
      if (proxy) {
        browser.urlMapper = (url) => url.replaceFirst(
          'http://192.168.1.10:8123',
          'http://127.0.0.1:2325',
        );
      }
      await browser.init();
      browser
        ..javaScriptTimeout = const Duration(milliseconds: 20)
        ..loginRetryWaits = const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 200),
        ]
        ..loginActivityHold = const Duration(milliseconds: 100);
      state = 'present';
      probe = 'other';
      browser.evalOverride = (source) async {
        if (source.contains('__ksStoredSession')) return state;
        if (source.contains('chrome-error')) return probe;
        return null;
      };
      page = _Page();
      browser.attach(InAppWebViewController.fromPlatform(platform: page));
    }

    tearDown(() async {
      await browser.dispose();
      await bus.dispose();
    });

    Future<void> wait(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    List<String> warnings() => [
      for (final e in log.recent)
        if (e.message.contains('login page')) e.message,
    ];

    test('loads the dashboard again', () async {
      await build();
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      expect(page.loads, isEmpty);
      await wait(80);
      expect(page.loads, [proxiedStart]);
      // Compass knows the start page by its own address.
      expect(browser.lastPageLoad, start);
      expect(warnings().single, contains('did not use its stored session'));
      // Nothing more once the dashboard is up.
      browser.onPageLoaded(proxiedStart);
      await wait(300);
      expect(page.loads, hasLength(1));
    });

    test('goes back to the view that was open', () async {
      await build();
      browser.onPageLoaded(
        login('http://127.0.0.1:2325/lights/2?auth_callback=1'),
      );
      await wait(80);
      expect(page.loads, ['http://127.0.0.1:2325/lights/2']);
    });

    test('works without the secure context proxy', () async {
      await build(proxy: false);
      browser.onPageLoaded(
        login('$start?auth_callback=1', origin: 'http://192.168.1.10:8123'),
      );
      await wait(80);
      expect(page.loads, [start]);
    });

    test('a refused token waits longer after every try', () async {
      await build();
      state = 'refused';
      final at = login('$proxiedStart?auth_callback=1');
      browser.onPageLoaded(at);
      await wait(80);
      expect(page.loads, hasLength(1));
      expect(warnings().single, contains('refused the access token'));
      // The dashboard loads and comes straight back: that load does not
      // start the waits over.
      browser.onPageLoaded(proxiedStart);
      browser.onPageLoaded(at);
      await wait(80);
      expect(page.loads, hasLength(1));
      await wait(200);
      expect(page.loads, hasLength(2));
      // The last wait repeats.
      browser.onPageLoaded(at);
      await wait(280);
      expect(page.loads, hasLength(3));
    });

    test('a dashboard that connected starts the waits over', () async {
      await build();
      final at = login('$proxiedStart?auth_callback=1');
      browser.onPageLoaded(at);
      await wait(80);
      browser.onPageLoaded(proxiedStart);
      probe = 'connected';
      await browser.checkDashboardHealth();
      browser.onPageLoaded(at);
      await wait(80);
      expect(page.loads, hasLength(2));
    });

    test('a login being done by hand is left alone', () async {
      await build();
      state = 'busy';
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(180);
      expect(page.loads, isEmpty);
      // They walked away.
      state = 'present';
      await wait(150);
      expect(page.loads, [proxiedStart]);
    });

    test('a login page reloaded while a retry waits is watched too', () async {
      await build();
      final at = login('$proxiedStart?auth_callback=1');
      browser.onPageLoaded(at);
      browser.onPageLoaded(at);
      await wait(80);
      expect(page.scripts.where((s) => s == loginActivityScript), hasLength(2));
      // Still one retry.
      expect(page.loads, [proxiedStart]);
    });

    test('a login page that does not answer is loaded again', () async {
      await build();
      browser.evalOverride = (_) => Completer<Object?>().future;
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(150);
      expect(page.loads, [proxiedStart]);
      expect(warnings().single, contains('not known'));
    });

    test('stays away with Log in automatically off', () async {
      await build(extra: {'ks.ha.auto_login': false});
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(150);
      expect(page.loads, isEmpty);
    });

    test('turned off while a retry waits, it does nothing', () async {
      await build();
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await settings.set(defs.haAutoLogin, false);
      await wait(150);
      expect(page.loads, isEmpty);
    });

    test('stays away without a token', () async {
      await build(extra: {'ks.ha.token': ''});
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(150);
      expect(page.loads, isEmpty);
    });

    test("the active user's own token counts", () async {
      await build(extra: {'ks.ha.token': ''});
      browser.haTokenOverride = () => 'personal';
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(80);
      expect(page.loads, [proxiedStart]);
    });

    test("another server's login page is not touched", () async {
      await build();
      browser.onPageLoaded(
        login(
          'https://other.example/home?auth_callback=1',
          origin: 'https://other.example',
        ),
      );
      await wait(150);
      expect(page.loads, isEmpty);
    });

    test('a page loaded meanwhile is not taken away', () async {
      await build();
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await browser.loadUrl('http://192.168.1.10:8123/lights/0');
      await wait(150);
      expect(page.loads, ['http://127.0.0.1:2325/lights/0']);
    });

    test('a login page that failed to load has its own retry', () async {
      await build();
      await browser.onHttpError(502);
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await wait(150);
      expect(page.loads, isEmpty);
      expect(browser.loadFailed.value, isTrue);
    });

    test('the health check picks up a login page nobody watches', () async {
      await build();
      // Seen in the history only, with no finished load.
      browser.onUrlChanged(login('$proxiedStart?auth_callback=1'));
      await wait(80);
      expect(page.loads, isEmpty);
      await browser.checkDashboardHealth();
      await wait(80);
      expect(page.loads, [proxiedStart]);
    });

    test('Retry opens the dashboard and not the login page', () async {
      await build(extra: {'ks.ha.auto_login': false});
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      await browser.retryLoad();
      expect(page.loads, [proxiedStart]);
    });

    test('Retry on any other page still opens that page', () async {
      await build();
      browser.onPageLoaded('http://127.0.0.1:2325/lights/2');
      await browser.retryLoad();
      expect(page.loads, ['http://127.0.0.1:2325/lights/2']);
    });

    test('a closed dashboard page ends the retry', () async {
      await build();
      browser.onPageLoaded(login('$proxiedStart?auth_callback=1'));
      browser.pageNeeded.value = false;
      unawaited(browser.detach());
      await wait(150);
      expect(page.loads, isEmpty);
    });
  });
}
