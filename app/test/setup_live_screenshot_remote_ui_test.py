"""Overview live screenshot and visibility hooks stay idle on wizard and login views."""
import base64
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
PNG = base64.b64decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='
)


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'

setup_needed = True
password_needed = True
valid_token = None
requests = []


def api(route):
    global password_needed, valid_token
    path = route.request.url.split('/api/', 1)[1]
    auth = route.request.headers.get('authorization')
    requests.append((path, auth))
    if path == 'setup/status':
        return route.fulfill(json={
            'setupNeeded': setup_needed,
            'passwordNeeded': password_needed,
            'language': 'en',
            'deviceName': 'Smart Clock',
            'languages': [{'value': 'en', 'label': 'English'}],
        })
    if path == 'setup/grants':
        return route.fulfill(json={'permissions': {}, 'grants': {}})
    if path == 'setup/password':
        password_needed = False
        valid_token = 'wizard-token'
        return route.fulfill(json={'token': valid_token})
    if not valid_token or auth != f'Bearer {valid_token}':
        return route.fulfill(status=401, json={'error': 'unauthorized'})
    if path == 'screenshot':
        return route.fulfill(body=PNG, content_type='image/png')
    if path == 'info':
        return route.fulfill(json={'name': 'Smart Clock', 'version': '2026.12.44', 'currentUrl': ''})
    if path == 'settings':
        return route.fulfill(json={'settings': [{'key': 'ui.language', 'value': 'en'}], 'subpageHints': {}})
    if path in ('console', 'logs'):
        return route.fulfill(json={'lines': []})
    return route.fulfill(json={'ok': True, 'data': {}})


def watch_views(page):
    page.evaluate("""() => {
        window.__viewChanges = [];
        for (const id of ['login', 'wizard', 'app']) {
            const el = document.getElementById(id);
            new MutationObserver(() => {
                if (!el.classList.contains('hidden')) window.__viewChanges.push(id);
            }).observe(el, { attributes: true, attributeFilter: ['class'] });
        }
    }""")


def bounce_visibility(page):
    page.evaluate("""() => {
        let hidden = true;
        Object.defineProperty(document, 'hidden', { configurable: true, get: () => hidden });
        document.dispatchEvent(new Event('visibilitychange'));
        hidden = false;
        document.dispatchEvent(new Event('visibilitychange'));
        delete document.hidden;
    }""")


try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])

        # 1. Setup wizard with ks_shot_live left on from a prior install (issue #2213).
        context = browser.new_context()
        context.add_init_script("localStorage.setItem('ks_shot_live', '1');")
        page = context.new_page()
        errors = []
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.route('**/api/**', api)
        page.goto(base + '/')
        expect(page.locator('#wizard')).to_be_visible()
        watch_views(page)
        requests.clear()

        pw = page.locator('#wzPassword')
        pw.click()
        pw.type('secret123')
        bounce_visibility(page)
        page.evaluate("location.hash = '#logs'")
        page.wait_for_timeout(5600)

        expect(page.locator('#wizard')).to_be_visible()
        expect(page.locator('#login')).to_be_hidden()
        assert page.evaluate('document.activeElement?.id') == 'wzPassword'
        expect(pw).to_have_value('secret123')
        assert page.evaluate('window.__viewChanges') == [], page.evaluate('window.__viewChanges')
        assert requests == [], requests

        # 2. Advancing to step 2 mints a session token and hidden Overview still does not poll screenshots.
        page.locator('#wizardNext').click()
        url_field = page.locator('#wzUrl')
        expect(url_field).to_be_visible()
        url_field.click()
        requests.clear()
        page.wait_for_timeout(5600)
        assert not [path for path, _ in requests if path == 'screenshot'], requests
        assert page.evaluate('document.activeElement?.id') == 'wzUrl'
        context.close()

        # 3. Configured device on the login view with ks_shot_live = '1' stays idle while logged out.
        setup_needed = False
        password_needed = False
        valid_token = 'app-token'
        login_ctx = browser.new_context()
        login_ctx.add_init_script("localStorage.setItem('ks_shot_live', '1');")
        login_page = login_ctx.new_page()
        login_page.on('pageerror', lambda e: errors.append(str(e)))
        login_page.route('**/api/**', api)
        login_page.goto(base + '/')
        expect(login_page.locator('#login')).to_be_visible()
        requests.clear()

        login_pw = login_page.locator('#password')
        login_pw.click()
        login_pw.type(' typing')
        bounce_visibility(login_page)
        login_page.wait_for_timeout(5600)
        assert requests == [], requests
        assert login_page.evaluate('document.activeElement?.id') == 'password'
        login_ctx.close()

        # 4. Once logged into the main app on Overview, live screenshot polling still runs every 5 seconds.
        app_ctx = browser.new_context()
        app_ctx.add_init_script(
            "localStorage.setItem('ks_shot_live', '1'); localStorage.setItem('ks_token', 'app-token');"
        )
        app_page = app_ctx.new_page()
        app_page.on('pageerror', lambda e: errors.append(str(e)))
        app_page.route('**/api/**', api)
        app_page.goto(base + '/')
        expect(app_page.locator('#app')).to_be_visible()
        expect(app_page.locator('#shotWrap img')).to_be_visible()
        requests.clear()
        app_page.wait_for_timeout(5600)
        assert [path for path, _ in requests if path == 'screenshot'], requests
        assert not errors, errors
        app_ctx.close()
        browser.close()
finally:
    server.shutdown()
print('Setup wizard and login live screenshot isolation checks passed')
