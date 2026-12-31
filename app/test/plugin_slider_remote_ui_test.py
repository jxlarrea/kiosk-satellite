"""Move a plugin's number slider with the keyboard in a local browser fixture.

Run with Python 3 and Playwright's Chromium installed. No device is contacted.
"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1] / 'remote-ui'


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
plugin = {
    'id': 'hello-world', 'name': 'Hello World', 'version': '1.0.0', 'description': 'A floating greeting',
    'capabilities': [], 'enabled': True, 'running': True, 'commands': [],
    'settings': [{'key': 'volume', 'title': 'Volume', 'type': 'number', 'min': 0, 'max': 100, 'step': 1, 'default': 50},
                 {'key': 'loud', 'title': 'Loud', 'type': 'boolean', 'default': False}],
    'values': {'volume': 50, 'loud': False},
}
saves = []
held = []


def answer(route, ok=True):
    if ok:
        plugin['values'].update(route.request.post_data_json['values'])
        route.fulfill(json={'ok': True, 'data': [plugin]})
    else:
        route.fulfill(json={'ok': False, 'error': 'Not saved'})


def api(route):
    name = route.request.url.rsplit('/', 1)[-1]
    if name == 'configurePlugin':
        # Every save waits until the test answers it.
        saves.append(route.request.post_data_json['values'])
        held.append(route)
        return
    result = {'enabled': True, 'plugins': [plugin]} if name == 'getPluginState' else []
    route.fulfill(json={'ok': True, 'data': result})


try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport={'width': 1280, 'height': 900})
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        html = (ROOT / 'index.html').read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
        page.route('**/api/commands/*', api)
        page.goto(base + '/')
        page.evaluate("""async () => {
          (await import('/static/core.js')).showView('app');
          await (await import('/static/plugins.js')).loadPlugins();
          (await import('/static/tabs.js')).showTab('plugins/hello-world', {refresh: false});
        }""")
        slider = page.get_by_role('slider', name='Volume', exact=True)
        loud = page.get_by_role('checkbox', name='Loud', exact=True)

        def until(count):
            for _ in range(100):
                if len(saves) == count:
                    return
                page.wait_for_timeout(20)
            raise AssertionError(saves)

        slider.focus()
        for value in ('51', '52', '53'):
            page.keyboard.press('ArrowRight')
            page.wait_for_timeout(100)
            expect(slider).to_have_value(value)
            expect(slider).to_be_focused()
        # The other controls still wait for the save.
        expect(loud).to_be_disabled()
        assert saves == [{'volume': 51}], saves
        # The steps made during the save go out as one, and the first answer
        # does not move the slider back.
        answer(held.pop(0))
        until(2)
        assert saves == [{'volume': 51}, {'volume': 53}], saves
        expect(slider).to_have_value('53')
        answer(held.pop(0))
        expect(loud).to_be_enabled()
        expect(slider).to_have_value('53')
        expect(slider).to_be_focused()
        assert len(saves) == 2, saves
        # A failed save puts the saved value back.
        page.keyboard.press('ArrowRight')
        until(3)
        answer(held.pop(0), ok=False)
        expect(loud).to_be_enabled()
        expect(slider).to_have_value('53')
        expect(slider).to_be_focused()
        expect(page.locator('.plugin-range .desc')).to_have_text('53')
        assert len(saves) == 3, saves
        # A step made during a save that fails is still saved.
        page.keyboard.press('ArrowRight')
        until(4)
        page.keyboard.press('ArrowRight')
        answer(held.pop(0), ok=False)
        until(5)
        assert saves[-1] == {'volume': 55}, saves
        answer(held.pop(0))
        expect(loud).to_be_enabled()
        expect(slider).to_have_value('55')
        expect(slider).to_be_focused()
        # A value the plugin changes itself still shows.
        plugin['values']['volume'] = 20
        page.evaluate("async () => (await import('/static/plugins.js')).loadPlugins()")
        expect(slider).to_have_value('20')
        assert not errors, errors
        browser.close()
        print('PASS: slider focus, steps during a save, last value saved and a failed save.')
finally:
    server.shutdown()
    server.server_close()
