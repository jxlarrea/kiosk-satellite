"""Verify the remote admin's brightness controls below 1% (issue #2274)."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
english = {k: v for p in (APP / 'l10n/source').glob('*_en.arb')
           for k, v in json.loads(p.read_text()).items() if not k.startswith('@')}
settings = []


def setting(key, value, kind='number', category='Screensaver', **extra):
    settings.append(dict(key=key, value=value, type=kind, category=category,
                         title=key, description='', **extra))


level = dict(min=0, max=1, step=0.01, unit='%')
setting('ui.language', 'en', 'select', hidden=True)
setting('wake_word.enabled', True, 'boolean', hidden=True)
setting('screen.default_brightness', 0.5, category='Screen & Audio', section='Screen', **level)
setting('screen.adaptive_brightness', True, 'boolean', 'Screen & Audio', subpage='Adaptive brightness')
for key, value in {'min_brightness': 0.15, 'max_brightness': 0.8, 'dark_lux': 5, 'bright_lux': 300}.items():
    setting(f'screen.adaptive_{key}', value, category='Screen & Audio',
            subpage='Adaptive brightness', section='Brightness curve')
for key, value in {'point2_position': 1 / 3, 'point2_level': 1 / 3,
                   'point3_position': 2 / 3, 'point3_level': 2 / 3}.items():
    setting(f'screen.adaptive_{key}', value, category='Screen & Audio', hidden=True)
setting('screen.adaptive_inverted', False, 'boolean', 'Screen & Audio', hidden=True)
setting('screensaver.mode', 'clock', 'select', options=['clock'], optionLabels={'clock': 'Clock'})
setting('screensaver.brightness_level', 0.004, **level)
setting('screensaver.schedule_enabled', True, 'boolean', subpage='Scheduled Screensavers')
setting('screensaver.schedule', json.dumps([{'at': '19:00', 'mode': 'clock', 'brightness': 0.008}]),
        'string', subpage='Scheduled Screensavers')
patches, commands = [], []


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        if route.request.method == 'PATCH':
            values = route.request.post_data_json
            patches.append(values)
            for item in settings:
                if item['key'] in values:
                    item['value'] = values[item['key']]
            return route.fulfill(json={'ok': True})
        return route.fulfill(json={'settings': settings, 'subpageHints': {}})
    name = path.removeprefix('commands/')
    commands.append((name, route.request.post_data_json or {}))
    data = {'listPlugins': [], 'listFiles': [], 'mediaPlayers': {'players': []},
            'getAudioDevices': {'inputs': [], 'outputs': []},
            'getSystemPermissions': {'writeSettings': True}}.get(name, {})
    route.fulfill(json={'ok': True, 'data': data})


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


def move(slider, stop):
    slider.evaluate("""(el, v) => { el.value = v;
      el.dispatchEvent(new Event('input')); el.dispatchEvent(new Event('change')); }""", str(stop))


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport={'width': 1200, 'height': 1400})
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        html = (ROOT / 'index.html').read_text().replace(
            '<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
        page.route('**/static/catalogs.js', lambda route: route.fulfill(
            body='export const catalogs = ' + json.dumps({'en': english}) + ';',
            content_type='text/javascript'))
        page.route('**/api/**', api)
        page.goto(base + '/')
        page.evaluate("""async () => {
          (await import('/static/core.js')).showView('app');
          await (await import('/static/settings.js')).loadSettings();
          window.showTab = (await import('/static/tabs.js')).showTab;
          window.showBrightness = (await import('/static/ws.js')).showBrightness;
          showTab('screensaver', {refresh: false});
        }""")

        # A settings slider: a stored 0.4% reads as such, and moves by stops.
        root = page.locator('#tab-screensaver')
        row = root.locator('[data-key="screensaver.brightness_level"]')
        slider = row.locator('input[type="range"]')
        expect(row.locator('.slider-value')).to_have_text('0.4%')
        expect(slider).to_have_value('1')
        for stop, value, text in [(2, 0.008, '0.8%'), (3, 0.01, '1%'), (0, 0, '0%'), (102, 1, '100%')]:
            with page.expect_response('**/api/settings'):
                move(slider, stop)
            assert patches[-1] == {'screensaver.brightness_level': value}, patches[-1]
            expect(row.locator('.slider-value')).to_have_text(text)

        # A schedule entry's own level.
        root.locator('[data-subpage-entry="Scheduled Screensavers"]').click()
        expect(root.get_by_text('0.8%', exact=False)).to_be_visible()
        root.get_by_text('19:00', exact=True).click()
        entry = page.locator('.modal-form input[type="range"][max="102"]')
        expect(entry).to_have_value('2')
        move(entry, 1)
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).click()
        assert json.loads(patches[-1]['screensaver.schedule'])[0]['brightness'] == 0.004, patches[-1]

        # The Overview slider, a readout of the panel too: raw 1 of 255.
        page.evaluate('showBrightness(1 / 255)')
        overview = page.locator('#brightness')
        expect(overview).to_have_value('1')
        expect(page.locator('#brightnessValue')).to_have_text('0.4%')
        move(overview, 2)
        page.wait_for_timeout(100)
        assert ('setBrightness', {'level': 0.008}) in commands, commands
        page.evaluate('showBrightness(1)')
        expect(overview).to_have_value('102')

        # The curve: a typed 0.4% is kept, also when the point only moves
        # along the light scale.
        page.evaluate("showTab('screenaudio', {refresh: false})")
        root = page.locator('#tab-screenaudio')
        root.locator('[data-subpage-entry="Adaptive brightness"]').click()
        root.get_by_text('5 lx', exact=True).click()
        page.locator('.modal-form input').nth(1).fill('0.4')
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).click()
        assert patches[-1]['screen.adaptive_min_brightness'] == 0.004, patches[-1]
        expect(root.get_by_text('0.4%', exact=True)).to_be_visible()
        handle = root.locator('[data-key="screen.adaptive_min_brightness"] .curve-handle').first
        with page.expect_response('**/api/settings'):
            handle.press('ArrowRight')
        assert patches[-1]['screen.adaptive_dark_lux'] > 5, patches[-1]
        assert patches[-1]['screen.adaptive_min_brightness'] == 0.004, patches[-1]
        assert not errors, errors
        browser.close()
finally:
    server.shutdown()
print('ok')
