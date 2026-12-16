"""The remote admin's Up next widget editor: Show calendar events and Show to-do items, one of which always stays on."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
english = {
    k: v for p in (APP / 'l10n/source').glob('*_en.arb')
    for k, v in json.loads(p.read_text()).items() if not k.startswith('@')
}
# A widget saved before the switches existed: it has neither key.
initial = [{'position': 'top_right', 'type': 'calendar', 'config': {
    'color': '250,250,250', 'scale': 0, 'font': 'default', 'font_weight': 'default',
    'count': 2, 'days': 2, 'all_day': True, 'dots': False}}]
settings = [
    dict(key='ui.language', value='en', type='string', category='Device', hidden=True),
    dict(key='screensaver.widgets', value=json.dumps(initial), type='string', category='Screensaver',
         subpage='Widgets', title='screensaver.widgets', description=''),
]
requests = []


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
        page = browser.new_page(viewport={'width': 1200, 'height': 1500})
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
            (await import('/static/tabs.js')).showTab('screensaver', {refresh:false});
        }""")
        root = page.locator('#tab-screensaver')
        root.locator('[data-subpage-entry="Widgets"]').click()
        root.get_by_text('Up next', exact=True).click()
        modal = page.locator('.modal-back')

        def switch(name):
            return modal.locator('.row').filter(has=page.get_by_text(name, exact=True))

        events = switch('Show calendar events')
        todos = switch('Show to-do items')
        # The old widget lists events alone.
        assert events.locator('input').is_checked()
        assert not todos.locator('input').is_checked()
        expect(todos).to_contain_text('A line with how many items are due today and overdue.')
        expect(modal.get_by_text('Events shown', exact=True)).to_be_visible()
        # The last one on cannot go off alone: the other comes on.
        events.locator('.switch').click()
        assert not events.locator('input').is_checked()
        assert todos.locator('input').is_checked()
        todos.locator('.switch').click()
        assert events.locator('input').is_checked()
        assert not todos.locator('input').is_checked()
        # Both, saved with everything the widget already had.
        todos.locator('.switch').click()
        with page.expect_response('**/api/settings'):
            page.get_by_role('button', name='Save', exact=True).last.click()
        saved = json.loads(requests[-1]['screensaver.widgets'])
        assert saved == [{'position': 'top_right', 'type': 'calendar', 'config': {
            **initial[0]['config'], 'events': True, 'todos': True}}], saved
        assert not errors, errors
        browser.close()
    print('ok')
finally:
    server.shutdown()
