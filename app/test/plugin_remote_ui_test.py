"""Exercise plugin navigation and repository previews in a local browser fixture.

Run with Python 3 and Playwright's Chromium installed. No device is contacted.
"""
import base64
import copy
import json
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
    'id': 'hello-world', 'name': 'Hello World', 'version': '1.0.0',
    'description': 'A floating greeting', 'author': 'Example', 'license': 'Apache-2.0',
    'capabilities': ['overlay'], 'enabled': True, 'running': True,
    'settings': [{'key': 'message', 'title': 'Greeting', 'type': 'string', 'default': 'Hello'}, {'key': 'entity', 'title': 'Home Assistant entity', 'type': 'entity', 'default': ''}],
    'commands': [{'id': 'show', 'title': 'Show window'}], 'values': {'message': 'Hello'},
}
plugin['settings'][0]['group'] = 'Chart demo'
plugin['settings'][1]['group'] = 'Home Assistant demo'
plugin['settings'].append({'key': 'diagnostic', 'title': 'Enable diagnostic', 'type': 'boolean', 'default': False, 'group': 'Shizuku demo'})
plugin['settings'].append({'key': 'token', 'title': 'API token', 'type': 'secret', 'default': '', 'group': 'Shizuku demo'})
plugin['values']['token'] = '__set__'
plugin['groups'] = [
    {'title': 'Chart demo', 'charts': ['demo'], 'readingsTitle': 'Chart readings', 'readings': ['sensor.wave']},
    {'title': 'Home Assistant demo', 'readingsTitle': 'Home Assistant readings', 'readings': ['text_sensor.ha_state']},
    {'title': 'Shizuku demo', 'readingsTitle': 'Shizuku readings', 'readings': ['text_sensor.shizuku_status']},
]
charts = [{'key': 'demo', 'title': 'Activity chart', 'type': 'line', 'timestamps': [1000, 2000], 'series': [{'name': 'Wave', 'values': [1, 2]}]}]
readings = [
    {'type': 'sensor', 'key': 'wave', 'name': 'Wave reading', 'state': 2},
    {'type': 'text_sensor', 'key': 'ha_state', 'name': 'HA reading', 'state': 'on'},
    {'type': 'text_sensor', 'key': 'shizuku_status', 'name': 'Shizuku reading', 'state': 'Ready'},
]
installed = [copy.deepcopy(plugin)]
requests = []
compatible = True
plugins_enabled = True
update_available = False
held = []
delay_preview = False
delay_zip = False
# The preview declares device.owner, so the review shows its notice.
owner_preview = False
# Whether the kiosk holds Display over other apps.
overlay_granted = False
# What the host reports for the plugin's storage. None until the plugin asks for it.
storage = {'exists': False, 'bytes': 0, 'files': 0}
preview = {
    'previewId': 'reviewed-token', 'repository': 'https://github.com/example/hello',
    'manifest': plugin, 'compatible': True,
    'readmeBaseUrl': 'https://raw.githubusercontent.com/example/hello/' + 'a' * 40 + '/',
    'readme': '# Reviewed README\n\n**Bold greeting**\n\n[Guide](docs/guide.md)\n\n'
              '<script>window.readmeExecuted = true</script>\n'
              '<img src="javascript:alert(1)" onerror="window.readmeExecuted = true">\n'
              '[Unsafe](javascript:alert(1))',
}


def api(route):
    global installed, plugins_enabled, overlay_granted
    name = route.request.url.rsplit('/', 1)[-1]
    params = route.request.post_data_json or {}
    requests.append((name, params))
    if name == 'getPluginState':
        result = {'enabled': plugins_enabled, 'plugins': installed}
    elif name == 'setPluginsEnabled':
        plugins_enabled = params['enabled']
        for item in installed:
            item['running'] = plugins_enabled and item['enabled']
        result = {'enabled': plugins_enabled, 'plugins': installed}
    elif name == 'previewPluginRepository':
        result = {**preview, 'compatible': compatible, 'compatibilityError': 'Unsupported SDK' if not compatible else ''}
        if owner_preview:
            result['manifest'] = {**plugin, 'capabilities': [*plugin.get('capabilities', []), 'device.owner', 'overlay.system']}
        if delay_preview:
            held.append((route, result))
            return
    elif name == 'installPlugin':
        assert params == {'data': base64.b64encode(b'development package').decode(), 'trusted': True}
        installed = [{**copy.deepcopy(plugin), 'enabled': False}]
        result = installed
        if delay_zip:
            held.append((route, result))
            return
    elif name == 'getSystemPermissions':
        result = {'displayOverOtherApps': overlay_granted}
    elif name == 'requestOsPermissions':
        assert params == {'which': ['overlay']}
        overlay_granted = True
        result = {}
    elif name == 'getPluginStorage':
        assert params == {'id': 'hello-world'}
        result = storage
    elif name == 'clearPluginStorage':
        assert params == {'id': 'hello-world'}
        storage.update(bytes=0, files=0)
        result = storage
    elif name == 'getPluginCharts':
        result = charts
    elif name == 'getPluginStatusTiles':
        result = [{'key': 'webview', 'title': 'WebView responsiveness', 'level': 'on', 'text': 'smooth',
                   'pluginId': 'hello-world', 'pluginName': 'Hello World'}] if plugins_enabled and installed and installed[0]['running'] else []
    elif name == 'getPluginReadings':
        result = readings
    elif name == 'haListEntities':
        result = [{'entity_id': 'sensor.room', 'name': 'Room temperature', 'state': '21 °C', 'domain': 'sensor'},
                  {'entity_id': 'light.porch', 'name': 'Porch light', 'state': 'On', 'domain': 'light'},
                  {'entity_id': 'light.art', 'name': 'Art lights', 'state': 'Off', 'domain': 'light', 'hidden': True}]
    elif name == 'checkPluginUpdate':
        assert params == {'id': 'hello-world'}
        result = {**preview, 'installedVersion': installed[0]['version'], 'updateAvailable': update_available, 'compatible': compatible, 'compatibilityError': 'Unsupported SDK' if not compatible else ''}
    elif name == 'installPluginRepository':
        assert params == {'previewId': 'reviewed-token', 'trusted': True}
        installed = [{**copy.deepcopy(plugin), 'enabled': installed[0]['enabled'] if installed else False, 'source': preview}]
        result = installed
    else:
        if name in ('enablePlugin', 'disablePlugin'):
            installed[0]['enabled'] = name == 'enablePlugin'
        elif name == 'configurePlugin':
            # A patch writes over the saved values, like the host.
            installed[0]['values'] = {**(installed[0]['values'] if params.get('patch') else {}), **params['values']}
            # The host lists a saved secret as __set__, never its value.
            if installed[0]['values'].get('token'):
                installed[0]['values']['token'] = '__set__'
        elif name == 'removePlugin':
            installed = []
        result = installed
    route.fulfill(json={'ok': True, 'data': result})


try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport={'width': 1440, 'height': 1100})
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        # Load the real DOM and modules without bootstrapping unrelated services.
        html = (ROOT / 'index.html').read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        page.route(base + '/', lambda route: route.fulfill(body=html, content_type='text/html'))
        page.route('**/api/commands/*', api)
        page.goto(base + '/')
        page.evaluate("""async () => {
          (await import('/static/core.js')).showView('app');
          await (await import('/static/plugins.js')).loadPlugins();
          (await import('/static/tabs.js')).showTab('plugins', {refresh: false});
        }""")
        root = page.locator('#tab-plugins')
        row = root.locator('.subpage-entry[data-subpage-entry="hello-world"]')
        expect(row.get_by_text('Hello World', exact=True)).to_be_visible()
        expect(root.get_by_role('button', name='Save settings')).not_to_be_visible()
        master = root.get_by_role('checkbox', name='Enable Plugins', exact=True)
        expect(master).to_be_checked()
        expect(root.get_by_text('Plugins add additional community developed features to Kiosk Satellite.', exact=True)).to_be_visible()
        expect(root.get_by_text('Plugins add optional features', exact=False)).to_have_count(0)
        warning = root.locator('.plugin-install-warning')
        assert warning.bounding_box()['y'] > root.get_by_role('button', name='Add plugin', exact=True).bounding_box()['y']
        expect(page.locator('#pageTitle')).to_contain_text('Plugin Manager')
        expect(page.locator('#tabs button[data-tab=plugins] .nav-title')).to_have_text('Plugin Manager')
        colors = [page.locator(f'#tabs button[data-tab={tab}] .disc').evaluate('(el) => getComputedStyle(el).backgroundColor') for tab in ['fleet', 'files', 'plugins', 'logs', 'about']]
        assert all(a != b for a, b in zip(colors, colors[1:])), 'Adjacent menu icons repeat a color'
        assert colors[0] == colors[4], 'Menu colors should continue the four-color cycle'
        before_master = root.locator('.plugin-master-switch').bounding_box()
        root.locator('.plugin-master-switch').click()
        expect(master).not_to_be_checked()
        expect(row).to_have_count(0)
        expect(root.get_by_text('Add plugin', exact=True)).to_have_count(0)
        expect(root.get_by_text('Developer Tools', exact=True)).to_have_count(0)
        expect(root.locator('.plugin-install-warning')).to_have_count(0)
        assert root.locator('.plugin-master-switch').bounding_box() == before_master
        assert installed[0]['enabled'] is True and installed[0]['running'] is False
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('plugins/hello-world', {refresh:false})")
        expect(page.locator('#pageTitle')).to_contain_text('Plugin Manager')
        expect(root.get_by_role('button', name='Show window')).to_have_count(0)
        assert page.url.endswith('#plugins')
        root.locator('.plugin-master-switch').click()
        expect(master).to_be_checked()
        expect(row.get_by_role('checkbox')).to_be_checked()
        expect(row.get_by_role('checkbox')).to_be_enabled()
        row.locator('label.switch').click()
        expect(row.get_by_role('checkbox')).not_to_be_checked()
        assert page.url.endswith('#plugins')
        row.get_by_text('Hello World', exact=True).click()
        expect(root.get_by_role('button', name='Configure Show window', exact=True)).to_be_enabled()
        expect(root.get_by_role('button', name='Uninstall Hello World')).not_to_be_visible()
        expect(page.locator('#pageTitle')).to_contain_text('Hello World')
        expect(root.get_by_text('Shizuku reading', exact=True)).to_be_visible(timeout=10000)
        ordered = ['Chart demo', 'Greeting', 'Activity chart', 'Chart readings', 'Wave reading', 'Home Assistant demo', 'Home Assistant entity', 'Home Assistant readings', 'HA reading', 'Shizuku demo', 'Enable diagnostic', 'API token', 'Shizuku readings', 'Shizuku reading']
        positions = [root.get_by_text(label, exact=True).bounding_box()['y'] for label in ordered]
        assert positions == sorted(positions), 'Demo settings and output are out of order'
        page.screenshot(path='/tmp/kiosk-plugin-grouped-demo.png', full_page=True)
        expect(root.locator('.plugin-readings[data-plugin-group="Home Assistant demo"]')).not_to_contain_text('Wave reading')
        expect(root.locator('.plugin-charts[data-plugin-group="Chart demo"] .card-title')).to_have_count(0)
        # A running plugin's status tile sits on the Overview after the built-in tiles, names its plugin and opens its page.
        page.evaluate("async () => { const o = await import('/static/overview.js'); await o.initOverview(); (await import('/static/tabs.js')).showTab('dashboard', {refresh:false}); }")
        tile = page.locator('#statusGrid .status.plugin')
        expect(tile).to_have_count(1)
        expect(tile.locator('.s-name')).to_have_text('WebView responsiveness')
        expect(tile.locator('.s-sub')).to_have_text('smooth')
        expect(tile.locator('.s-from')).to_have_text('Hello World plugin')
        expect(tile.locator('.dot')).to_have_class('dot on')
        # The fixture has no stats history, so the CPU, RAM and Temp tiles are built but hidden.
        statuses = page.locator('#statusGrid .status').evaluate_all('(els) => els.map((el) => el.dataset.status)')
        assert statuses == ['ha', 'voice', 'esphome', 'media', 'service', 'update', 'cpu', 'memory', 'temp', 'plugin:hello-world:webview'], statuses
        expect(page.locator('#statusGrid .status:visible')).to_have_count(7)
        assert tile.bounding_box()['y'] >= page.locator('#statusGrid [data-status="update"]').bounding_box()['y']
        tile.click()
        expect(page.locator('#pageTitle')).to_contain_text('Hello World')
        installed[0]['running'] = False
        page.evaluate("async () => { const o = await import('/static/overview.js'); await o.refreshHealth(); }")
        expect(page.locator('#statusGrid .status.plugin')).to_have_count(0)
        installed[0]['running'] = True
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('plugins/hello-world', {refresh:false})")
        # The entity field opens the entity picker; Clear empties it.
        field = root.locator('[data-plugin-setting="entity"] .ep-field, .row:has-text("Home Assistant entity") .ep-field').first
        field.click()
        modal = page.locator('.dash-picker-card')
        modal.locator('.dp-search').fill('room')
        expect(modal.get_by_text('Porch light', exact=True)).to_have_count(0)
        # Entities Home Assistant hides stay out of a setting that does not ask for them.
        modal.locator('.dp-search').fill('art')
        expect(modal.get_by_text('Art lights', exact=True)).to_have_count(0)
        modal.locator('.dp-search').fill('room')
        modal.get_by_text('Room temperature', exact=True).click()
        expect(field).to_contain_text('Room temperature')
        assert installed[0]['values']['entity'] == 'sensor.room'
        field.click()
        page.locator('.dash-picker-card').get_by_role('button', name='Clear', exact=True).click()
        expect(field).not_to_contain_text('Room temperature')
        assert installed[0]['values']['entity'] == ''
        # A picker that asks for hidden entities lists them with the hidden mark.
        page.evaluate("async () => { const p = await import('/static/entity_picker.js');"
                      " p.pickItem({ title: 'Hidden', spec: p.entitySpec({ includeHidden: true }) }); }")
        modal = page.locator('.dash-picker-card')
        expect(modal.get_by_text('Art lights', exact=True)).to_have_count(1)
        expect(modal.locator('.ep-row:has-text("Art lights") .ep-hidden svg')).to_have_count(1)
        expect(modal.locator('.ep-hidden')).to_have_count(1)
        modal.get_by_role('button', name='Cancel', exact=True).click()
        expect(modal).to_have_count(0)
        root.get_by_role('textbox', name='Greeting').fill('Changed on the subpage')
        root.get_by_role('textbox', name='Greeting').press('Tab')
        expect(root.get_by_role('button', name='Save settings')).to_have_count(0)
        expect(root.get_by_role('textbox', name='Greeting')).to_have_value('Changed on the subpage')
        # A saved secret shows only a placeholder. Typing replaces it and
        # other edits leave it out. The eye shows only what is typed.
        token = root.get_by_label('API token', exact=True)
        expect(token).to_have_attribute('type', 'password')
        expect(token).to_have_value('')
        expect(token).to_have_attribute('placeholder', '•••••• (set)')
        configured = lambda: [r for r in requests if r[0] == 'configurePlugin'][-1][1]['values']
        assert configured() == {'message': 'Changed on the subpage'}
        assert [r for r in requests if r[0] == 'configurePlugin'][-1][1]['patch'] is True
        expect(root.locator('.plugin-secret').get_by_role('button', name='Clear')).to_have_count(0)
        reveal = root.locator('.plugin-secret').get_by_role('button', name='Show password')
        expect(reveal).to_be_hidden()
        token.fill('rotated')
        expect(reveal).to_be_visible()
        reveal.click()
        expect(token).to_have_attribute('type', 'text')
        hide = root.locator('.plugin-secret').get_by_role('button', name='Hide password')
        expect(hide).to_be_visible()
        field_box, button_box = token.bounding_box(), hide.bounding_box()
        assert field_box['x'] < button_box['x'] and button_box['x'] + button_box['width'] <= field_box['x'] + field_box['width'], (field_box, button_box)
        hide.click()
        expect(token).to_have_attribute('type', 'password')
        token.press('Enter')
        expect(root.get_by_label('API token', exact=True)).to_have_value('')
        expect(root.get_by_label('API token', exact=True)).to_have_attribute('placeholder', '•••••• (set)')
        assert configured()['token'] == 'rotated'
        expect(root.locator('.plugin-secret').get_by_role('button', name='Show password')).to_be_hidden()
        assert page.url.endswith('#plugins/hello-world')
        # The open page checks in so the plugin knows, and leaving it says so.
        page_checks = lambda: [r[1] for r in requests if r[0] == 'setPluginPageOpen']
        assert page_checks() and page_checks()[-1]['id'] == 'hello-world' and 'open' not in page_checks()[-1], page_checks()
        # Storage shows while the plugin keeps files, read while the page is open.
        storage_card = root.locator('.subpage[data-subpage="hello-world"] .card:has([data-search-id="plugin:hello-world:storage"])')
        expect(storage_card).to_be_hidden()
        storage.update(exists=True, bytes=3 * 1024 * 1024, files=4)
        expect(storage_card).to_contain_text('3.0 MB', timeout=10000)
        expect(root.get_by_text('Files the plugin downloaded or saved on this kiosk.', exact=False)).to_be_visible()
        clear = storage_card.get_by_role('button', name='Clear', exact=True)
        clear.click()
        page.locator('.modal-card').get_by_role('button', name='Cancel', exact=True).click()
        assert not [r for r in requests if r[0] == 'clearPluginStorage']
        clear.click()
        expect(page.locator('.modal-card')).to_contain_text('Clear plugin files?')
        page.locator('.modal-card').get_by_role('button', name='Clear', exact=True).click()
        # With nothing left to clear the card goes away.
        expect(storage_card).to_be_hidden()
        assert [r for r in requests if r[0] == 'clearPluginStorage'] == [('clearPluginStorage', {'id': 'hello-world'})]
        page.locator('#pageTitle').get_by_role('button', name='Back').click()
        expect(row).to_be_visible()
        for _ in range(20):
            if page_checks()[-1].get('open') is False: break
            page.wait_for_timeout(100)
        assert page_checks()[-1] == {**page_checks()[0], 'open': False}, page_checks()
        row.locator('label.switch').click()
        expect(row.get_by_role('checkbox')).to_be_checked()
        expect(root.get_by_role('button', name='Add plugin')).to_be_enabled()
        page.screenshot(path='/tmp/kiosk-plugins-restyled.png', full_page=True)
        expect(root.get_by_text('Refresh', exact=True)).to_have_count(0)
        expect(root.get_by_text('Developer Tools', exact=True)).to_be_visible()
        expect(root.get_by_role('button', name='Install from ZIP')).to_be_enabled()
        expect(root.locator('.hint-row.warn')).to_contain_text('expose private information')
        def choose_zip(content=b'development package'):
            with page.expect_file_chooser() as chooser:
                root.get_by_role('button', name='Install from ZIP', exact=True).click()
            chooser.value.set_files({'name': 'development.zip', 'mimeType': 'application/zip', 'buffer': content})
        zip_before = row.bounding_box()
        choose_zip()
        modal = page.locator('.modal-card')
        expect(modal.get_by_text('development.zip', exact=True)).to_be_visible()
        modal.get_by_role('button', name='Cancel').click()
        assert not any(name == 'installPlugin' for name, _ in requests)
        choose_zip(b'x' * (4 * 1024 * 1024 + 1))
        expect(page.get_by_text('Plugin ZIP must be at most 4 MB', exact=True)).to_be_visible()
        assert not any(name == 'installPlugin' for name, _ in requests)
        delay_zip = True
        choose_zip()
        modal.get_by_role('button', name='Trust and install').click()
        expect(root.get_by_role('button', name='Install from ZIP')).to_have_class('icon-btn plugin-busy')
        assert row.bounding_box() == zip_before, 'ZIP installation moved the installed plugin row'
        page.wait_for_timeout(100)
        assert held, 'ZIP upload was not made'
        route, response = held.pop()
        route.fulfill(json={'ok': True, 'data': response})
        delay_zip = False
        expect(row.get_by_role('checkbox')).not_to_be_checked()
        expect(root.get_by_role('button', name='Install from ZIP')).to_be_enabled()
        def open_preview():
            root.get_by_role('button', name='Add plugin', exact=True).click()
            modal = page.locator('.modal-card')
            modal.get_by_role('textbox', name='Repository URL').fill('https://github.com/example/hello')
            modal.get_by_role('button', name='Preview', exact=True).click()
        delay_preview = True
        before = row.bounding_box()
        open_preview()
        expect(root.get_by_role('button', name='Add plugin')).to_have_class('icon-btn plugin-busy')
        assert row.bounding_box() == before, 'Loading moved the installed plugin row'
        expect(root.get_by_text('Working…', exact=True)).to_have_count(0)
        page.wait_for_timeout(100)
        assert held, 'Preview request was not made'
        route, response = held.pop()
        route.fulfill(json={'ok': True, 'data': response})
        delay_preview = False
        modal = page.locator('.modal-card')
        expect(modal.get_by_role('heading', name='Reviewed README')).to_be_visible()
        assert not any(name == 'installPluginRepository' for name, _ in requests)
        assert page.evaluate('window.readmeExecuted') is None
        expect(modal.locator('script,[onerror]')).to_have_count(0)
        expect(modal.get_by_role('link', name='Guide')).to_have_attribute('href', 'https://github.com/example/hello/blob/' + 'a' * 40 + '/docs/guide.md')
        modal.get_by_role('button', name='Cancel').click()
        assert not any(name == 'installPluginRepository' for name, _ in requests)
        owner_notice = "This plugin can change Android settings through Kiosk Satellite's device owner access."
        expect(modal.get_by_text(owner_notice, exact=True)).to_have_count(0)
        owner_preview = True
        open_preview()
        expect(modal.get_by_text(owner_notice, exact=True)).to_be_visible()
        expect(modal.locator('.plugin-review-notice.device-owner + .system-overlay')).to_contain_text('This plugin can show its overlays over other apps.')
        expect(modal.locator('.plugin-review-notice.system-overlay + .plugin-review-notice')).to_contain_text('expose private information')
        modal.get_by_role('button', name='Cancel').click()
        owner_preview = False
        compatible = False
        open_preview()
        expect(modal.get_by_role('button', name='Trust and install')).to_be_disabled()
        modal.get_by_role('button', name='Cancel').click()
        compatible = True
        open_preview()
        modal.get_by_role('button', name='Trust and install').click()
        expect(row.get_by_role('checkbox')).not_to_be_checked()
        check = row.get_by_role('button', name='Check for updates for Hello World')
        check.click()
        expect(page.get_by_text('No updates available.', exact=True)).to_be_visible()
        assert page.url.endswith('#plugins')
        update_available = True
        installs_before = sum(name == 'installPluginRepository' for name, _ in requests)
        check.click()
        # The version chip shows the installed version and the release's.
        expect(modal.locator('.plugin-review-chip').first).to_contain_text('1.0.0 → 1.0.0')
        modal.get_by_role('button', name='Cancel', exact=True).click()
        assert sum(name == 'installPluginRepository' for name, _ in requests) == installs_before
        compatible = False
        check.click()
        expect(modal.get_by_role('button', name='Trust and update')).to_be_disabled()
        modal.get_by_role('button', name='Cancel', exact=True).click()
        compatible = True
        row.locator('label.switch').click()
        expect(row.get_by_role('checkbox')).to_be_checked()
        check.click()
        plugin['capabilities'].append('overlay.system')
        modal.get_by_role('button', name='Trust and update').click()
        expect(row.get_by_role('checkbox')).to_be_checked()
        assert sum(name == 'installPluginRepository' for name, _ in requests) == installs_before + 1
        assert row.locator(':scope > :first-child').get_attribute('class') == 'switch'
        row.get_by_role('button', name='About Hello World').click()
        expect(modal.get_by_role('heading', name='Reviewed README')).to_be_visible()
        assert page.url.endswith('#plugins'), 'Info opened the plugin settings'
        expect(modal.locator('script,[onerror]')).to_have_count(0)
        modal.get_by_role('button', name='Close', exact=True).click()
        row.get_by_text('Hello World', exact=True).click()
        expect(root.locator('.plugin-readme')).to_have_count(0)
        permission = root.locator('.plugin-overlay-permission')
        expect(permission).to_contain_text('Without this the plugin cannot show its overlays over other apps.')
        expect(permission).to_contain_text('Missing')
        page.set_viewport_size({'width': 390, 'height': 844})
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        permission.get_by_role('button', name='Grant on device').click()
        expect(permission).to_contain_text('Granted')
        expect(permission.get_by_role('button')).to_have_count(0)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.locator('#pageTitle').get_by_role('button', name='Back').click()
        expect(row).to_be_visible()
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        toggle_bounds = row.locator('label.switch').bounding_box()
        title_bounds = row.locator('.info').bounding_box()
        about_bounds = row.get_by_role('button', name='About Hello World').bounding_box()
        delete_bounds = row.get_by_role('button', name='Uninstall Hello World').bounding_box()
        row_bounds = row.bounding_box()
        # On a phone the name and repository keep the row beside the switch
        # and the buttons take a line of their own under them.
        assert toggle_bounds['x'] < title_bounds['x'] and about_bounds['x'] < delete_bounds['x']
        assert title_bounds['width'] > row_bounds['width'] * 0.55, (title_bounds, row_bounds)
        assert delete_bounds['y'] >= title_bounds['y'] + title_bounds['height'] - 1, (delete_bounds, title_bounds)
        page.screenshot(path='/tmp/kiosk-plugin-row-mobile.png', full_page=True)
        row.get_by_role('button', name='About Hello World').click()
        expect(modal.get_by_role('heading', name='Reviewed README')).to_be_visible()
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        modal.get_by_role('button', name='Close', exact=True).click()
        row.get_by_role('button', name='Uninstall Hello World').click()
        modal.get_by_role('button', name='Uninstall', exact=True).click()
        expect(root.get_by_text('No plugins installed. Add a repository to get started.')).to_be_visible()
        assert page.url.endswith('#plugins')
        assert not errors, errors
        page.screenshot(path='/tmp/kiosk-plugins-empty.png', full_page=True)
        browser.close()
        print('PASS: repository review, cancel, compatibility, trust, sanitized README, entry controls, subpages, storage and mobile layout.')
finally:
    server.shutdown()
    server.server_close()
