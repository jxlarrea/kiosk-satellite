"""The remote admin's Calendar page: Show to-do lists and the Lists row that picks which lists the calendar shows."""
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
settings = [
    dict(key='ui.language', value='en', type='string', category='Device', hidden=True),
    dict(key='calendar.calendars', value='[]', type='string', category='Calendar', hidden=True),
    dict(key='calendar.hidden', value='[]', type='string', category='Calendar', hidden=True),
    dict(key='calendar.show_todo', value=False, type='boolean', category='Calendar', section='To-do',
         title='Show to-do lists', description='Adds the to-do lists to the calendar.'),
    dict(key='calendar.todo_lists', value='[]', type='string', category='Calendar', section='To-do',
         title='Lists', description='The to-do lists the calendar shows.', dependsOn='calendar.show_todo'),
]
by_key = {s['key']: s for s in settings}
# Packing is turned off in Settings > To-do and Work is hidden on this kiosk: neither is offered.
lists = [
    dict(entity='todo.groceries', name='Groceries', color='72,130,132', on=True, hidden=False, known=True),
    dict(entity='todo.chores', name='Chores', color='86,129,79', on=True, hidden=False, known=True),
    dict(entity='todo.leo', name='Leo', color='168,122,31', on=True, hidden=False, known=True),
    dict(entity='todo.packing', name='Packing', color='86,129,79', on=False, hidden=False, known=True),
    dict(entity='todo.work', name='Work', color='86,129,79', on=True, hidden=True, known=True),
]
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
    if path == 'commands/todoLists':
        return route.fulfill(json={'ok': True, 'data': {'lists': lists}})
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
            by_key['calendar.show_todo']['value'] = False
            by_key['calendar.todo_lists']['value'] = '[]'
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

            def row(name):
                return root.locator('.row').filter(has=page.get_by_text(name, exact=True))

            # The group is named as the To-do page is. Off, Lists does not show.
            expect(root.get_by_text('To-do', exact=True)).to_be_visible()
            show = row('Show to-do lists')
            expect(show).to_contain_text('Adds the to-do lists to the calendar.')
            assert not show.locator('input').is_checked()
            expect(row('Lists')).to_have_count(0)
            show.locator('.switch').click()
            page.wait_for_timeout(300)
            assert writes[-1] == {'calendar.show_todo': True}, writes
            pick = row('Lists')
            expect(pick).to_contain_text('The to-do lists the calendar shows.')
            expect(pick).to_contain_text('All lists')

            # The dialog has a box for each list this kiosk shows, all ticked.
            pick.locator('button').click()
            card = page.locator('.modal-card')
            expect(card).to_be_visible()
            boxes = card.locator('.row')
            expect(boxes).to_have_count(3)
            for i, name in enumerate(('Groceries', 'Chores', 'Leo')):
                expect(boxes.nth(i)).to_contain_text(name)
                assert boxes.nth(i).locator('input').is_checked()
            expect(card).not_to_contain_text('Packing')
            expect(card).not_to_contain_text('Work')
            save = card.get_by_role('button', name='Save', exact=True)
            # None ticked would be every list again, so Save waits for one.
            for i in range(3):
                boxes.nth(i).locator('input').uncheck()
            assert save.is_disabled()
            boxes.nth(0).locator('input').check()
            boxes.nth(2).locator('input').check()
            assert save.is_enabled()
            save.click()
            page.wait_for_timeout(300)
            assert json.loads(writes[-1]['calendar.todo_lists']) == ['todo.groceries', 'todo.leo'], writes[-1]
            expect(pick).to_contain_text('Groceries, Leo')

            # Every list ticked stores no pick, so a list added later shows too.
            pick.locator('button').click()
            boxes = page.locator('.modal-card .row')
            assert not boxes.nth(1).locator('input').is_checked()
            boxes.nth(1).locator('input').check()
            page.locator('.modal-card').get_by_role('button', name='Save', exact=True).click()
            page.wait_for_timeout(300)
            assert json.loads(writes[-1]['calendar.todo_lists']) == [], writes[-1]
            expect(pick).to_contain_text('All lists')

            # Cancel changes nothing.
            count = len(writes)
            pick.locator('button').click()
            page.locator('.modal-card .row').nth(0).locator('input').uncheck()
            page.locator('.modal-card').get_by_role('button', name='Cancel', exact=True).click()
            page.wait_for_timeout(200)
            assert len(writes) == count, writes
            assert not errors, errors
            page.close()
        browser.close()
    print('ok')
finally:
    server.shutdown()
