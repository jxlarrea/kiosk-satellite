"""Remote Admin Scheduled Screensavers Immich album override picker test."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
english = {
    k: v
    for p in (APP / 'l10n/source').glob('*_en.arb')
    for k, v in json.loads(p.read_text()).items()
    if not k.startswith('@')
}

settings = []


def add_setting(key, value, kind='boolean', subpage=None, **extra):
    settings.append(
        dict(
            key=key,
            value=value,
            type=kind,
            category='Screensaver',
            title=key,
            description='',
            **({'subpage': subpage} if subpage else {}),
            **extra,
        )
    )


add_setting('ui.language', 'en', 'select', hidden=True)
add_setting('screensaver.enabled', True)
add_setting(
    'screensaver.mode',
    'clock',
    'select',
    options=['clock', 'immich'],
    optionLabels={'clock': 'Clock', 'immich': 'Immich Media'},
    optionMessageIds={
        'clock': 'screensaverModeClock',
        'immich': 'screensaverModeImmich',
    },
)
add_setting('screensaver.immich_validated', False, hidden=True)
add_setting('screensaver.schedule_enabled', True, subpage='Scheduled Screensavers')
add_setting(
    'screensaver.schedule',
    json.dumps([{'at': '08:00', 'mode': 'immich'}]),
    'string',
    'Scheduled Screensavers',
)

requests = []
albums = [
    {'id': 'bright', 'name': 'Bright', 'count': 24, 'shared': True},
    {'id': 'dim', 'name': 'Dim', 'count': 12, 'shared': True},
]


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        if route.request.method == 'PATCH':
            values = route.request.post_data_json
            requests.append(values)
            for item in settings:
                if item['key'] in values:
                    item['value'] = values[item['key']]
            return route.fulfill(json={'ok': True})
        return route.fulfill(json={'settings': settings, 'subpageHints': {}})
    name = path.removeprefix('commands/')
    data = {
        'immichAlbums': albums,
        'listPlugins': [],
        'listFiles': [],
        'mediaPlayers': {'players': []},
        'getAudioDevices': {'inputs': [], 'outputs': []},
        'getSystemPermissions': {'deviceAdmin': True},
    }.get(name, {})
    route.fulfill(json={'ok': True, 'data': data})


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'

try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport={'width': 1200, 'height': 800})
        errors = []
        page.on('pageerror', lambda err: errors.append(str(err)))
        html = (
            (ROOT / 'index.html')
            .read_text()
            .replace('<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        )
        page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
        page.route(
            '**/static/catalogs.js',
            lambda route: route.fulfill(
                body='export const catalogs = ' + json.dumps({'en': english}) + ';',
                content_type='text/javascript',
            ),
        )
        page.route('**/api/**', api)
        page.goto(base + '/')
        page.evaluate(
            """async () => {
            (await import('/static/core.js')).showView('app');
            await (await import('/static/settings.js')).loadSettings();
            (await import('/static/tabs.js')).showTab('screensaver', {refresh: false});
        }"""
        )
        root = page.locator('#tab-screensaver')
        root.locator('[data-subpage-entry="Scheduled Screensavers"]').click()

        # Before validation, Albums is disabled with helper guidance.
        root.get_by_text('08:00', exact=True).click()
        album_field = page.locator('.modal-form .form-field').filter(has_text='Albums')
        expect(album_field).to_be_visible()
        expect(album_field.locator('button')).to_be_disabled()
        expect(
            album_field.get_by_text('Set up and validate Immich Media first.', exact=True)
        ).to_be_visible()
        page.get_by_role('button', name='Cancel', exact=True).click()

        # Mark Immich validated and reload settings.
        next(i for i in settings if i['key'] == 'screensaver.immich_validated')['value'] = True
        page.evaluate(
            """async () => {
            await (await import('/static/settings.js')).loadSettings();
            (await import('/static/tabs.js')).showTab('screensaver', {refresh: false});
        }"""
        )
        root.locator('[data-subpage-entry="Scheduled Screensavers"]').click()
        root.get_by_text('08:00', exact=True).click()

        album_field = page.locator('.modal-form .form-field').filter(has_text='Albums')
        expect(album_field.locator('button')).to_be_enabled()
        expect(album_field.locator('button')).to_contain_text('Default')

        # Open picker, turn off Follow Immich Media setting and select Bright.
        album_field.locator('button').click()
        picker = page.locator('.modal-back').last
        expect(
            picker.get_by_text('Follow Immich Media setting', exact=True)
        ).to_be_visible()
        picker.locator('label.switch').click()
        picker.locator('label.row').filter(has_text='Bright').locator('input').check()
        picker.get_by_role('button', name='Save', exact=True).click()

        expect(album_field.locator('button')).to_contain_text('Bright')
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).click()

        saved = json.loads(requests[-1]['screensaver.schedule'])
        assert saved == [
            {
                'at': '08:00',
                'mode': 'immich',
                'immich_album': [{'id': 'bright', 'name': 'Bright'}],
            }
        ], saved
        expect(root.get_by_text('Immich Media · Bright', exact=True)).to_be_visible()

        # Uncheck Bright while leaving Follow off -> All media ([]).
        root.get_by_text('08:00', exact=True).click()
        album_field = page.locator('.modal-form .form-field').filter(has_text='Albums')
        album_field.locator('button').click()
        picker = page.locator('.modal-back').last
        picker.locator('label.row').filter(has_text='Bright').locator('input').uncheck()
        picker.get_by_role('button', name='Save', exact=True).click()
        expect(album_field.locator('button')).to_contain_text('All media')
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).click()

        saved = json.loads(requests[-1]['screensaver.schedule'])
        assert saved == [{'at': '08:00', 'mode': 'immich', 'immich_album': []}], saved
        expect(root.get_by_text('Immich Media · All media', exact=True)).to_be_visible()

        # Turn Follow Immich Media setting back on -> removes immich_album.
        root.get_by_text('08:00', exact=True).click()
        album_field = page.locator('.modal-form .form-field').filter(has_text='Albums')
        album_field.locator('button').click()
        picker = page.locator('.modal-back').last
        picker.locator('label.switch').click()
        picker.get_by_role('button', name='Save', exact=True).click()
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).click()

        saved = json.loads(requests[-1]['screensaver.schedule'])
        assert saved == [{'at': '08:00', 'mode': 'immich'}], saved

        # Responsive check on Echo Show 5 (787x393) and narrow phone (360x640).
        for width, height in [(787, 393), (360, 640)]:
            page.set_viewport_size({'width': width, 'height': height})
            root.get_by_text('08:00', exact=True).click()
            album_field = page.locator('.modal-form .form-field').filter(has_text='Albums')
            album_field.locator('button').click()
            picker = page.locator('.modal-back').last
            save_box = picker.get_by_role('button', name='Save', exact=True).bounding_box()
            assert save_box is not None and save_box['y'] + save_box['height'] <= height, (
                width,
                height,
                save_box,
            )
            picker.get_by_role('button', name='Cancel', exact=True).click()
            page.get_by_role('button', name='Cancel', exact=True).click()

        assert not errors, errors
        browser.close()
finally:
    server.shutdown()

print('Remote Admin scheduled Immich album checks passed')
