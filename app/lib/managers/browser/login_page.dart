/// Home Assistant's login page in the dashboard WebView (issue #2095).
///
/// The frontend goes to `/auth/authorize` when it finds no stored session
/// or Home Assistant refuses the one it has. The login form never reads a
/// session stored after that, so the page stays there until something
/// loads a dashboard address again.
library;

const _loginPath = '/auth/authorize';

/// What the frontend adds to the address it wants to come back to.
const _callbackParams = {'auth_callback', 'code', 'state', 'storeToken'};

/// Whether [url] is the login page the Home Assistant frontend sent this
/// page to. A login that leads back to another server, such as an app that
/// signs in with Home Assistant, is not: that page is somebody's login in
/// progress and not a dashboard that lost its session.
bool isHaLoginPage(String url) => _returnUri(url) != null;

/// The page the login on [url] leads back to, or null when [url] is not
/// Home Assistant's login page or the way back is the login page itself.
String? haLoginReturnUrl(String url) {
  final back = _returnUri(url);
  if (back == null || back.path == _loginPath) return null;
  final query = [
    for (final pair in back.query.split('&'))
      if (pair.isNotEmpty && !_callbackParams.contains(pair.split('=').first))
        pair,
  ].join('&');
  return Uri(
    scheme: back.scheme,
    host: back.host,
    port: back.hasPort ? back.port : null,
    path: back.path,
    query: query.isEmpty ? null : query,
  ).toString();
}

Uri? _returnUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.path != _loginPath) return null;
  if (!uri.isScheme('http') && !uri.isScheme('https')) return null;
  final String? target;
  try {
    target = uri.queryParameters['redirect_uri'];
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  final back = target == null ? null : Uri.tryParse(target);
  if (back == null || back.host.isEmpty) return null;
  final same =
      back.scheme == uri.scheme &&
      back.host == uri.host &&
      back.port == uri.port;
  return same ? back : null;
}

/// Runs in the login page: remembers when someone last touched it or typed
/// in it, so a login being done by hand is not taken away.
const loginActivityScript = '''
(function () {
  if (window.__ksLoginActivity !== undefined) return;
  window.__ksLoginActivity = 0;
  ['pointerdown', 'touchstart', 'keydown', 'input'].forEach(function (type) {
    window.addEventListener(type, function (e) {
      if (e.isTrusted) window.__ksLoginActivity = Date.now();
    }, { capture: true, passive: true });
  });
})();
''';

/// Evaluates to `busy` when someone used the login page within [hold].
/// Otherwise what the auto-login script found in the page's storage before
/// it stored the session again: `refused`, `missing` or `present` (see
/// buildHaAutoLoginScript), or `unknown`.
String loginStateJs(Duration hold) =>
    '''
(function () {
  var at = window.__ksLoginActivity || 0;
  if (at && Date.now() - at < ${hold.inMilliseconds}) return 'busy';
  return window.__ksStoredSession || 'unknown';
})()
''';
