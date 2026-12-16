"""The remote admin's To-do page: every Home Assistant to-do list in order, a switch, a handle and arrows, and an editor with Hide on this kiosk."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
english = {k:v for p in (APP/'l10n/source').glob('*_en.arb') for k,v in json.loads(p.read_text()).items() if not k.startswith('@')}
saved = [{'entity':'todo.leo_s_tasks','name':'Leo','person':'person.leo','color':'76,111,165','on':True},
         {'entity':'todo.chores','icon':'mdi:broom','on':True}]
settings = [dict(key='ui.language',value='en',type='string',category='Device',hidden=True),
            dict(key='todo.lists',value=json.dumps(saved),type='string',category='To-do',hidden=True),
            dict(key='todo.hidden',value='["todo.groceries"]',type='string',category='To-do',hidden=True)]
def lists():
    kept = {s['entity']: s for s in json.loads(settings[1]['value'])}
    hidden = set(json.loads(settings[2]['value']))
    home = {'todo.leo_s_tasks':"Leo's tasks",'todo.chores':'Chores','todo.groceries':'Groceries','todo.gone':None}
    order = list(kept) + [e for e in ('todo.groceries',) if e not in kept]
    out = []
    for e in order:
        s = kept.get(e, {})
        row = dict(entity=e, name=s.get('name') or home.get(e) or e, color=s.get('color') or '72,130,132',
                   on=s.get('on', True), hidden=e in hidden, known=home.get(e) is not None, features=127)
        if home.get(e): row['haName'] = home[e]
        if s.get('icon'): row['icon'] = s['icon']
        if s.get('person'): row.update(person=s['person'], personName='Leo M.', picture=True)
        out.append(row)
    return out
writes = []; commands = []; pictures = []
def api(route):
    path = route.request.url.split('/api/',1)[1]
    if path == 'settings':
        if route.request.method == 'PATCH':
            values = route.request.post_data_json; writes.append(values)
            for item in settings:
                if item['key'] in values: item['value'] = values[item['key']]
            return route.fulfill(json={'ok':True})
        return route.fulfill(json={'settings':settings,'subpageHints':{}})
    if path == 'commands/todoLists':
        return route.fulfill(json={'ok':True,'data':{'lists':lists()}})
    if path == 'commands/todoSetHidden':
        body = route.request.post_data_json; commands.append(body)
        hidden = set(json.loads(settings[2]['value']))
        (hidden.add if body['hidden'] else hidden.discard)(body['entity'])
        settings[2]['value'] = json.dumps(sorted(hidden))
        return route.fulfill(json={'ok':True})
    if path == 'commands/todoPicture':
        pictures.append(route.request.post_data_json)
        return route.fulfill(json={'ok':True,'data':{'type':'image/png','data':'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='}})
    if path == 'commands/searchIcons':
        return route.fulfill(json={'ok':True,'data':[{'name':n,'path':'M3 3h18v18H3z'} for n in route.request.post_data_json.get('names', [])]})
    route.fulfill(json={'ok':True,'data':{}})
class Handler(SimpleHTTPRequestHandler):
    def log_message(self,*_): pass
server = ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(ROOT)))
Thread(target=server.serve_forever,daemon=True).start(); base = f'http://127.0.0.1:{server.server_port}'
try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True,args=['--no-sandbox'])
        for width in (1100, 390):
            settings[1]['value'] = json.dumps(saved); settings[2]['value'] = '["todo.groceries"]'
            writes.clear(); commands.clear()
            page = browser.new_page(viewport={'width':width,'height':900})
            errors = []; page.on('pageerror',lambda e: errors.append(str(e)))
            html = (ROOT/'index.html').read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>','')
            page.route(base+'/',lambda route: route.fulfill(body=html,content_type='text/html'))
            page.route('**/static/catalogs.js',lambda route: route.fulfill(body='export const catalogs = '+json.dumps({'en':english})+';',content_type='text/javascript'))
            page.route('**/api/**',api); page.goto(base+'/')
            page.evaluate("""async()=>{
              await (await import('/static/settings.js')).loadSettings();
              document.querySelectorAll('.tab').forEach((t) => { t.style.display = t.id === 'tab-todo' ? 'block' : 'none'; });
              document.getElementById('app')?.classList.remove('hidden');
              for (let el = document.getElementById('tab-todo'); el; el = el.parentElement) el.classList.remove('hidden');
              (await import('/static/todo.js')).renderTodoPage();
            }""")
            rows = page.locator('#tab-todo .todo-row')
            expect(rows).to_have_count(3)
            # The sidebar can open the page: a tab the list does not hold never shows.
            assert page.evaluate("async()=>(await import('/static/tabs.js')).TABS.includes('todo')")
            # The saved lists first, then the one Home Assistant has that Settings does not know yet.
            expect(rows.nth(0)).to_contain_text('Leo')
            expect(rows.nth(0)).to_contain_text('todo.leo_s_tasks · Leo M.')
            # A list with a person wears their picture, read through the kiosk. The others keep their icon.
            expect(rows.nth(0).locator('.calendar-avatar img')).to_have_count(1)
            assert rows.nth(0).locator('.calendar-avatar img').get_attribute('src').startswith('data:image/png;base64,')
            assert pictures[0] == {'person': 'person.leo'}, pictures
            assert rows.nth(1).locator('.calendar-avatar img').count() == 0
            expect(rows.nth(1)).to_contain_text('todo.chores')
            expect(rows.nth(2)).to_contain_text('Groceries')
            expect(rows.nth(2)).to_contain_text('Hidden on this kiosk')
            assert page.locator('#tab-todo .group-note').count() == 0
            # Voice To-do is last on the page and opens the guide.
            voice = page.locator('#tab-todo [data-search-id="x:todo_voice"]')
            expect(voice).to_contain_text('Manage to-do lists using Voice Satellite')
            expect(voice).to_contain_text('Needs the Kiosk Satellite to-do blueprint and an LLM conversation agent in Home Assistant.')
            assert voice.locator('a').get_attribute('href') == 'https://kiosksatellite.com/docs/todo/#managing-lists-by-voice'
            assert page.locator('#tab-todo > *').last.evaluate("(el) => !!el.querySelector('[data-search-id=\"x:todo_voice\"]')")
            # A phone keeps the handle and drops the arrows.
            assert page.locator('#tab-todo .order-handle').count() == 3
            assert page.locator('#tab-todo .order-arrow').first.is_visible() == (width > 640)
            # The switch goes to every kiosk with the list: todo.lists, each list as little as it needs.
            rows.nth(1).locator('.switch').click()
            page.wait_for_timeout(200)
            assert json.loads(writes[-1]['todo.lists']) == [saved[0], {'entity':'todo.chores','icon':'mdi:broom','on':False}, {'entity':'todo.groceries','on':True}], writes[-1]
            expect(page.locator('#tab-todo .todo-row.todo-off')).to_have_count(1)
            if width > 640:
                # Move down: the order of the page is the order saved.
                page.locator('#tab-todo .todo-row').nth(0).locator('.order-arrow').nth(1).click()
                page.wait_for_timeout(200)
                assert [l['entity'] for l in json.loads(writes[-1]['todo.lists'])] == ['todo.chores','todo.leo_s_tasks','todo.groceries']
                expect(page.locator('#tab-todo .todo-row').nth(1)).to_contain_text('Leo')
            # A tap opens the editor: name, color, icon, person and Hide on this kiosk.
            page.locator('#tab-todo .todo-row', has_text='Groceries').locator('.name').click()
            card = page.locator('.modal-card')
            expect(card).to_be_visible()
            for text in ('Name', 'Color', 'Icon', 'For a list with no person', 'Person', 'Shows their picture', 'Hide on this kiosk', 'Stays on the other kiosks'):
                expect(card).to_contain_text(text)
            assert card.locator('input.field').input_value() == 'Groceries'
            assert card.locator('.todo-hide-row input').is_checked()
            # A color of its own and no longer hidden here: the list keeps what was changed, the kiosk shows it again.
            card.locator('.calendar-swatch').nth(1).click()
            card.locator('.todo-hide-row .switch').click()
            card.locator('.btn-primary').click()
            page.wait_for_timeout(300)
            last = [l for l in json.loads(writes[-1]['todo.lists']) if l['entity'] == 'todo.groceries'][0]
            assert last == {'entity':'todo.groceries','on':True,'color':'192,97,58'}, last
            assert commands == [{'entity':'todo.groceries','hidden':False}], commands
            expect(page.locator('#tab-todo .todo-row', has_text='Groceries')).to_contain_text('todo.groceries')
            assert not errors, errors
            page.close()
        browser.close()
    print('ok')
finally:
    server.shutdown()
