"""Exercise Device Shizuku controls in the real Remote Admin shell."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1] / 'remote-ui'
class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_): pass
server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
state = dict(status='unavailable', available=False, granted=False)
requests = []
polls = 0
saves = []

def api(route):
    global polls
    name = route.request.url.rsplit('/', 1)[-1]
    if name == 'getShizukuState':
        polls += 1
        data = state
    elif name == 'requestShizukuPermission':
        requests.append((name, route.request.post_data_json))
        data = state
    elif name == 'runShizukuAction':
        args = route.request.post_data_json
        requests.append((name, args))
        data = dict(exitCode=0, stdout='uid=2000(shell)', timedOut=False) if args['action'] == 'identity' else dict(results=[dict(key='writeSettings', ok=False, error='Android rejected the request')])
    else: data = {}
    route.fulfill(json=dict(ok=True, data=data))

try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport=dict(width=1100, height=1200))
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        html = (ROOT / 'index.html').read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        page.route(base+'/', lambda route: route.fulfill(body=html, content_type='text/html'))
        page.route('**/api/commands/*', api)
        def save(route):
            if route.request.method == 'PATCH':
                saves.append(route.request.post_data_json)
            route.fulfill(json=dict(ok=True))
        page.route('**/api/settings', save)
        page.goto(base+'/')
        page.evaluate("""async () => {
          const core = await import('/static/core.js');
          core.showView('app');
          core.state.settings = [{key:'shizuku.install_updates', type:'boolean', value:false, category:'Device', subpage:'Shizuku', section:'Shizuku', title:'Install updates through Shizuku', description:'Install Kiosk Satellite updates without on-device confirmation. Shizuku must be running and authorized.'}];
          const panel = document.createElement('div');
          panel.className = 'subpage'; panel.dataset.subpage = 'Shizuku';
          document.querySelector('#tab-device').append(panel);
          (await import('/static/shizuku.js')).renderShizukuPage(panel);
          (await import('/static/tabs.js')).showTab('device/Shizuku', {refresh:false});
        }""")
        root = page.locator('#tab-device [data-subpage="Shizuku"]')
        expect(root.locator('[data-connection] .desc')).to_have_text('Start Shizuku on this device.')
        expect(root.get_by_role('button', name='Test', exact=True)).to_be_disabled()
        assert requests == []
        toggle = root.locator('[data-key="shizuku.install_updates"] input')
        expect(toggle).not_to_be_checked()
        assert root.locator('[data-key="shizuku.install_updates"]').evaluate("el => el.closest('.card').previousElementSibling.querySelector('[data-connection]') !== null")
        root.locator('[data-key="shizuku.install_updates"] label.switch').click()
        expect(toggle).to_be_checked()
        page.wait_for_function("async () => (await import('/static/core.js')).state.settings[0].value === true")
        assert saves == [{'shizuku.install_updates': True}], saves
        page.evaluate("async () => (await import('/static/shizuku.js')).renderShizukuPage(document.querySelector('#tab-device [data-subpage=Shizuku]'))")
        expect(root.locator('[data-key="shizuku.install_updates"] input')).to_be_checked()
        expect(root.locator('[data-shizuku-action]')).to_have_count(16)
        expect(root.get_by_text('Grant all permissions', exact=True)).to_be_visible()
        for name in ['Microphone', 'Camera', 'Nearby devices', 'Notifications', 'System UI guard', 'Device admin', 'Notification access', 'Location']:
            expect(root.get_by_text(name, exact=True)).to_have_count(1)
        state = dict(status='permission_required', available=True, granted=False)
        page.evaluate("async () => (await import('/static/live.js')).receiveUpdate('shizuku')")
        grant = root.locator('[data-shizuku-action="permission"]')
        expect(grant).to_be_enabled()
        grant.click()
        expect(root.locator('[data-connection] .desc')).to_contain_text('Grant access')
        assert requests == [('requestShizukuPermission', {})]
        state = dict(status='ready', available=True, granted=True, uid=2000)
        page.evaluate("async () => (await import('/static/live.js')).receiveUpdate('shizuku')")
        expect(root.locator('[data-connection] .desc')).to_have_text('Connected with shell access')
        expect(grant).to_be_hidden()
        root.get_by_role('button', name='Test', exact=True).click()
        expect(page.get_by_text('Shizuku successfully ran a command with shell access.', exact=True)).to_be_visible()
        page.get_by_role('button', name='OK', exact=True).click()
        root.locator('[data-shizuku-action="writeSettings"]').click()
        expect(page.get_by_text('Modify system settings: Android rejected the request', exact=True)).to_be_visible()
        page.get_by_role('button', name='OK', exact=True).click()
        assert requests[-1] == ('runShizukuAction', {'action':'writeSettings'})
        for width, theme in [(1100, 'light'), (390, 'dark')]:
            page.set_viewport_size(dict(width=width, height=1300))
            page.evaluate('(theme) => document.documentElement.dataset.theme = theme', theme)
            page.evaluate("document.querySelector('#sidebar').classList.remove('open')")
            page.wait_for_timeout(300)
            assert root.locator('[data-shizuku-action=identity]').evaluate("el => getComputedStyle(el).borderRadius") != '0px'
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            page.screenshot(path=f'/tmp/kiosk-shizuku-device-{theme}.png', full_page=True)
        # Without a screen nobody can answer the prompt: the adb command stands in for the button.
        command = 'adb shell pm grant me.jxl.kiosk_satellite moe.shizuku.manager.permission.API_V23'
        no_screen = 'This device has no screen. Grant access over adb with this command, then start Shizuku again.'
        update = "async () => (await import('/static/live.js')).receiveUpdate('shizuku')"
        rerender = "async (on) => { (await import('/static/headless.js')).applyHeadless(on); (await import('/static/shizuku.js')).renderShizukuPage(document.querySelector('#tab-device [data-subpage=Shizuku]')); }"
        box = root.locator('.shizuku-grant-command')
        expect(box).to_have_count(0)
        asked = len(requests)
        for status in ['permission_required', 'denied']:
            state = dict(status=status, available=True, granted=False)
            page.evaluate(rerender, True)
            expect(root.locator('[data-connection] .desc')).to_have_text(no_screen)
            expect(grant).to_be_hidden()
            expect(box).to_have_count(1)
            expect(box.locator('.copy-value')).to_have_text(command)
        page.evaluate(update)
        expect(box).to_have_count(1)
        assert box.bounding_box()['y'] > root.locator('[data-connection] .desc').bounding_box()['y'], 'The command belongs under its text'
        assert box.evaluate('el => el.scrollHeight <= el.clientHeight + 1'), 'The command is cut off'
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.screenshot(path='/tmp/kiosk-shizuku-headless-390.png')
        assert '#devices-without-a-screen' in root.locator('.plugin-guide-row').get_attribute('href')
        page.set_viewport_size(dict(width=1100, height=1300))
        page.evaluate("document.documentElement.dataset.theme = 'light'")
        page.screenshot(path='/tmp/kiosk-shizuku-headless-1100.png')
        state = dict(status='ready', available=True, granted=True, uid=2000)
        page.evaluate(update)
        expect(box).to_have_count(0)
        expect(root.locator('[data-connection] .desc')).to_have_text('Connected with shell access')
        assert len(requests) == asked
        # The plugin's own card carries the same command.
        plugin_card = page.evaluate('''async () => {
          const { updatePluginShizuku } = await import('/static/plugins.js');
          const card = document.createElement('div');
          card.innerHTML = '<div class="row"><div class="info"><div class="desc"></div></div><button></button></div>';
          const read = () => ({ desc: card.querySelector('.desc').textContent, button: card.querySelector('.row > button').style.display, command: card.querySelector('.shizuku-grant-command .copy-value')?.textContent ?? null });
          updatePluginShizuku(card, { status: 'permission_required' });
          const missing = read();
          updatePluginShizuku(card, { status: 'ready', uid: 0 });
          return [missing, read()];
        }''')
        assert plugin_card == [dict(desc=no_screen, button='none', command=command), dict(desc='Connected with root access', button='none', command=None)], plugin_card
        page.evaluate(rerender, False)
        state = dict(status='unavailable', available=False, granted=False)
        page.evaluate(update)
        expect(root.locator('[data-connection] .desc')).to_have_text('Start Shizuku on this device.')
        assert root.locator('.plugin-guide-row').get_attribute('href') == 'https://shizuku.rikka.app/guide/setup/'
        expect(root.get_by_role('button', name='Test', exact=True)).to_be_disabled()
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('device', {refresh:false})")
        page.wait_for_timeout(300)
        before = polls
        page.wait_for_timeout(1700)
        assert polls == before
        assert errors == [], errors
        browser.close()
        print('Shizuku Device UI: connection, explicit actions, failures, layouts and subscriptions passed')
finally:
    server.shutdown()
