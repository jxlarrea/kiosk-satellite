"""The remote admin's Calendar page: Read only in a calendar's editor and the lock on its row."""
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
START = json.dumps([
    dict(entity='calendar.family', name='Family', color='72,130,132', on=True),
    dict(entity='calendar.school', name='School', color='76,111,165', person='person.leo', on=True),
])
settings = [
    dict(key='ui.language', value='en', type='string', category='Device', hidden=True),
    dict(key='calendar.calendars', value=START, type='string', category='Calendar', hidden=True),
    dict(key='calendar.hidden', value='[]', type='string', category='Calendar', hidden=True),
]
by_key = {s['key']: s for s in settings}
writes = []


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        if route.request.method == 'PATCH':
            values = route.request.post_data_json
            writes.append(values)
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
        for width in (1200, 390):
            by_key['calendar.calendars']['value'] = START
            writes.clear()
            page = browser.new_page(viewport={'width': width, 'height': 1200})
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
                (await import('/static/tabs.js')).showTab('calendar', {refresh:false});
            }""")
            root = page.locator('#tab-calendar')
            card = page.locator('.modal-card')

            def row(entity):
                return root.locator('.calendar-row').filter(has=page.get_by_text(entity, exact=True))

            def saved():
                return {c['entity']: c for c in json.loads(writes[-1]['calendar.calendars'])}

            # No calendar is read only at first: no lock on any row.
            expect(root.locator('.calendar-row')).to_have_count(2)
            expect(root.locator('.calendar-lock')).to_have_count(0)

            # The editor has the switch, off, under the colors.
            row('calendar.school').locator('.info').click()
            expect(card).to_be_visible()
            switch = card.locator('.calendar-readonly-row')
            expect(switch).to_contain_text('Read only')
            expect(switch).to_contain_text('Events cannot be added, changed or deleted from this kiosk.')
            assert not switch.locator('input').is_checked()
            switch.locator('.switch').click()
            card.get_by_role('button', name='Save', exact=True).click()
            page.wait_for_timeout(300)
            # Saved on that calendar alone, with the rest of it kept.
            assert saved()['calendar.school'] == dict(
                entity='calendar.school', name='School', color='76,111,165', person='person.leo',
                on=True, read_only=True), writes[-1]
            assert 'read_only' not in saved()['calendar.family'], writes[-1]
            expect(row('calendar.school').locator('.calendar-lock')).to_have_count(1)
            expect(row('calendar.school').locator('.calendar-lock')).to_have_attribute('title', 'Read only')
            expect(row('calendar.family').locator('.calendar-lock')).to_have_count(0)
            # The lock sits beside the switch without pushing it off the row.
            lock = row('calendar.school').locator('.calendar-lock').bounding_box()
            toggle = row('calendar.school').locator('.switch').bounding_box()
            assert lock['x'] + lock['width'] <= toggle['x'], (lock, toggle)
            assert toggle['x'] + toggle['width'] <= width, (toggle, width)

            # The row's own switch keeps it read only.
            row('calendar.school').locator('.switch').click()
            page.wait_for_timeout(300)
            assert saved()['calendar.school']['read_only'] is True, writes[-1]
            assert saved()['calendar.school']['on'] is False, writes[-1]

            # Cancel changes nothing.
            count = len(writes)
            row('calendar.school').locator('.info').click()
            assert card.locator('.calendar-readonly-row input').is_checked()
            card.locator('.calendar-readonly-row .switch').click()
            card.get_by_role('button', name='Cancel', exact=True).click()
            page.wait_for_timeout(200)
            assert len(writes) == count, writes
            expect(root.locator('.calendar-lock')).to_have_count(1)

            # Off again, the key goes and so does the lock.
            row('calendar.school').locator('.info').click()
            card.locator('.calendar-readonly-row .switch').click()
            card.get_by_role('button', name='Save', exact=True).click()
            page.wait_for_timeout(300)
            assert 'read_only' not in saved()['calendar.school'], writes[-1]
            expect(root.locator('.calendar-lock')).to_have_count(0)

            assert not errors, errors
            page.close()
        browser.close()
    print('calendar read only remote UI: ok')
finally:
    server.shutdown()
