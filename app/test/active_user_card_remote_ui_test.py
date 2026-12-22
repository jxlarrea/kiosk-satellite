"""The remote admin's active user card: its text never runs under Switch user."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys
from threading import Thread

from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
# A folder to keep screenshots in, if one is given.
SHOTS = Path(sys.argv[1]) if len(sys.argv) > 1 else None


def strings(files):
    return {
        k: v for p in files for k, v in json.loads(p.read_text()).items() if not k.startswith('@')
    }


english = strings((APP / 'l10n/source').glob('*_en.arb'))
german = strings((APP / 'l10n/vendor/translations/de').glob('*_de.arb'))
settings = [dict(key='ui.language', value='en', type='string', category='Device', hidden=True)]
status = dict(
    multiUserConfigured=True, activeUserId='u1', activeRoleId='admin',
    users=[
        dict(id='u1', name='Alexandra', color='72,130,132', roleId='admin'),
        dict(id='u2', name='Leo', color='76,111,165', roleId='admin'),
    ],
    guest=dict(id='guest', name='Guest', roleId='guest'),
    roles=[dict(id='admin', name='Admin', builtIn=True), dict(id='guest', name='Guest', builtIn=True)],
    selectableIds=['u1', 'u2', 'guest'],
)


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        return route.fulfill(json={'settings': settings, 'subpageHints': {}})
    if 'usersStatus' in path or 'usersStatus' in (route.request.post_data or ''):
        return route.fulfill(json={'ok': True, 'data': status})
    route.fulfill(json={'ok': True, 'data': {}})


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
try:
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=True, args=['--no-sandbox'])
        for language in ('en', 'de'):
            settings[0]['value'] = language
            page = browser.new_page(viewport={'width': 1200, 'height': 900})
            errors = []
            page.on('pageerror', lambda error: errors.append(str(error)))
            html = (ROOT / 'index.html').read_text().replace(
                '<script type="module" src="static/main.js?v=__KSV__"></script>', '')
            page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
            page.route('**/static/catalogs.js', lambda route: route.fulfill(
                body='export const catalogs = ' + json.dumps({'en': english, 'de': german}) + ';',
                content_type='text/javascript'))
            page.route('**/api/**', api)
            page.goto(base + '/')
            page.evaluate("""async () => {
                (await import('/static/core.js')).showView('app');
                await (await import('/static/settings.js')).loadSettings();
                (await import('/static/tabs.js')).showTab('dashboard', {refresh:false});
                await (await import('/static/users.js')).refreshOverviewActiveUser();
            }""")
            label = (english if language == 'en' else german)['usersSwitchUser']
            card = page.locator('#overviewActiveUserCard')
            expect(card).to_be_visible()
            # The same card follows a resize: the label when wide, the icon on a phone.
            for width in (1200, 641, 640, 390, 320):
                page.set_viewport_size({'width': width, 'height': 900})
                narrow = width <= 640
                expect(card.locator('.user-switch-label')).to_be_visible(visible=not narrow)
                expect(card.locator('.user-switch-icon')).to_be_visible(visible=narrow)
                switch = card.get_by_role('button', name=label, exact=True)
                expect(switch).to_have_count(1)
                # The text itself, not only its box, ends before the button.
                right = card.evaluate("""(card) => Math.max(...['.name', '.desc'].map((s) => {
                    const range = document.createRange();
                    range.selectNodeContents(card.querySelector(s));
                    return range.getBoundingClientRect().right;
                }))""")
                box = switch.bounding_box()
                assert right <= box['x'], (language, width, right, box)
                bounds = card.bounding_box()
                assert box['x'] + box['width'] <= bounds['x'] + bounds['width'], (language, width, box)
                if SHOTS:
                    card.screenshot(path=SHOTS / f'active_user_{language}_{width}.png')
                switch.click()
                modal = page.locator('.modal-card')
                expect(modal).to_be_visible()
                modal.locator('.modal-foot button').click()
                expect(modal).to_have_count(0)
            assert not errors, errors
            page.close()
        browser.close()
    print('active user card remote UI: ok')
finally:
    server.shutdown()
