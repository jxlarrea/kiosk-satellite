"""Users & Roles in the remote admin of a device without a screen (#2198):
the allowed users can be picked, with and without the Voice Match rows."""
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

english = {
    k: v for p in (APP / 'l10n/source').glob('*_en.arb')
    for k, v in json.loads(p.read_text()).items() if not k.startswith('@')
}
SECTION = dict(category='Users & Roles', section='Profile Switching on This Kiosk')
LANGUAGE = dict(key='ui.language', value='en', type='string', category='Device', hidden=True)
VOICE = dict(key='users.voice_switch', value='off', type='select', options=['off', 'auto'],
             title='Switch profile with Voice Match', **SECTION)
DRAWER = dict(key='users.show_in_drawer', value=True, type='boolean',
              title='Allow manual profile switching', **SECTION)

settings = []
status = {}
calls = []


def reset(rows, configured=True):
    settings[:] = [LANGUAGE, *rows]
    calls.clear()
    status.clear()
    status.update(
        multiUserConfigured=configured, activeUserId='u1', activeRoleId='admin', defaultProfile='guest',
        allowedProfiles=[],
        users=[
            dict(id='u1', name='Alexandra', color='72,130,132', roleId='household', effectiveRoleId='household'),
            dict(id='u2', name='Leo', color='76,111,165', roleId='household', effectiveRoleId='household'),
        ],
        guest=dict(id='guest', name='Guest', roleId='guest', effectiveRoleId='guest', isGuest=True),
        roles=[
            dict(id='household', name='Household', builtIn=True, permissions={}),
            dict(id='guest', name='Guest', builtIn=True, permissions={}),
        ],
        selectableIds=['u1', 'u2', 'guest'],
    )


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    body = route.request.post_data or ''
    if path == 'settings':
        return route.fulfill(json={'settings': settings, 'subpageHints': {}})
    if 'usersSetKioskProfiles' in path:
        sent = json.loads(body)
        calls.append(sent)
        status.update(sent)
        if 'allowedProfiles' in sent:
            status['selectableIds'] = [*sent['allowedProfiles'], 'guest']
        return route.fulfill(json={'ok': True, 'data': status})
    if 'usersStatus' in path:
        return route.fulfill(json={'ok': True, 'data': status})
    route.fulfill(json={'ok': True, 'data': {}})


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'


def open_users(browser, headless):
    page = browser.new_page(viewport={'width': 1200, 'height': 1000})
    page.errors = []
    page.on('pageerror', lambda error: page.errors.append(str(error)))
    html = (ROOT / 'index.html').read_text().replace(
        '<script type="module" src="static/main.js?v=__KSV__"></script>', '')
    page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
    page.route('**/static/catalogs.js', lambda route: route.fulfill(
        body='export const catalogs = ' + json.dumps({'en': english}) + ';',
        content_type='text/javascript'))
    page.route('**/api/**', api)
    page.goto(base + '/')
    page.evaluate("""async (headless) => {
        (await import('/static/headless.js')).applyHeadless(headless);
        (await import('/static/core.js')).showView('app');
        await (await import('/static/settings.js')).loadSettings();
        (await import('/static/tabs.js')).showTab('users');
        await (await import('/static/users.js')).refreshUsersPage();
    }""", headless)
    return page


try:
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=True, args=['--no-sandbox'])
        for name, headless, rows in (
            ('headless', True, []),
            ('headless_voice', True, [VOICE]),
            ('screen', False, [DRAWER, VOICE]),
        ):
            reset(rows)
            page = open_users(browser, headless)
            tab = page.locator('#tab-users')
            heading = tab.locator(':scope > h2.card-title', has_text='Profile Switching on This Kiosk')
            allowed = tab.locator('[data-users-kiosk="allowed"]')
            default = tab.locator('[data-users-kiosk="default"]')
            for row in (heading, allowed, default):
                expect(row).to_have_count(1)
                expect(row).to_be_visible()
            for row in rows:
                expect(tab.locator(f'[data-key="{row["key"]}"]')).to_be_visible()
            expect(allowed.locator('.desc')).to_have_text('All users')
            expect(tab.get_by_text('Nothing here.')).to_have_count(0)

            allowed.click()
            modal = page.locator('.modal-card')
            modal.locator('.row', has_text='All users').click()
            modal.locator('.row', has_text='Leo').click()
            modal.locator('.row', has_text='Guest').first.click()
            modal.get_by_role('button', name='Save', exact=True).click()
            expect(modal).to_have_count(0)
            assert calls == [{'allowedProfiles': ['u1']}], (name, calls)
            # Redrawn once, still in place.
            for row in (heading, allowed, default):
                expect(row).to_have_count(1)
            expect(allowed.locator('.desc')).to_have_text('Alexandra, Guest')

            default.locator('select').select_option('u1')
            expect(default.locator('select')).to_have_value('u1')
            assert calls[-1] == {'defaultProfile': 'u1'}, (name, calls)
            if SHOTS:
                page.screenshot(path=SHOTS / f'users_{name}.png', full_page=True)
            assert not page.errors, (name, page.errors)
            page.close()

        # Nothing to pick from until users are set up.
        for headless, rows in ((True, []), (True, [VOICE]), (False, [DRAWER])):
            reset(rows, configured=False)
            page = open_users(browser, headless)
            expect(page.locator('#tab-users [data-users-kiosk]')).to_have_count(0)
            expect(page.locator('#tab-users').get_by_text('Nothing here.')).to_have_count(0)
            expect(page.locator('#tab-users > h2.card-title', has_text='Users').first).to_be_visible()
            expect(page.locator('#tab-users > h2.card-title:visible', has_text='Profile Switching')).to_have_count(0)
            assert not page.errors, page.errors
            page.close()
        browser.close()
    print('headless allowed users remote UI: ok')
finally:
    server.shutdown()
