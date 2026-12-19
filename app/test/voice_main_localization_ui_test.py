"""Voice Satellite main controls translate without losing live state or DOM identity."""
import copy
import json
import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
english = {k: v for p in (APP / 'l10n/source').glob('*.arb') for k, v in json.loads(p.read_text()).items() if not k.startswith('@')}
translated = {k: 'TEST ' + v for k, v in english.items()}
if os.environ.get('KS_TEST_SPANISH'):
    translated = {k: v for p in (APP.parents[1] / 'kiosk-satellite-localization/translations/es').glob('*.arb') for k, v in json.loads(p.read_text()).items() if not k.startswith('@')}
ids = json.loads((APP / 'l10n/voice_text.json').read_text())
mapping = json.loads((APP / 'l10n/settings.json').read_text())

def make_setting(key, value, typ='boolean', **extra):
    m = mapping[key]
    return dict(
        key=key,
        value=value,
        type=typ,
        category='Voice Satellite',
        title=english[m['title']],
        description=english[m['description']],
        titleMessageId=m['title'],
        descriptionMessageId=m['description'],
        **extra,
    )

settings = [
    dict(key='ui.language', value='es', type='string', category='Device', hidden=True),
    dict(key='ha.url', value='http://ha.example:8123', type='string', category='Home Assistant', title='Home Assistant URL', description=''),
    dict(key='esphome.enabled', value=True, type='boolean', category='ESPHome', hidden=True),
    dict(key='btproxy.key', value='test-key', type='string', category='ESPHome', hidden=True),
    dict(key='wake_word.enabled', value=True, type='boolean', category='Voice Satellite', hidden=True),
    make_setting('voice.enabled', True),
    make_setting('voice.mute', False, dependsOn='voice.enabled'),
    make_setting('wake_word.background', True, dependsOn='wake_word.enabled'),
    make_setting('wake_word.return_to_background', True, dependsOn='wake_word.background'),
]
auto_return = mapping['wake_word.return_to_background']
perms = dict(required=True, background=True, microphone=False, microphoneBlocked=True, displayOverOtherApps=False, notification=False, batteryUnrestricted=False)
voice_status = dict(subscribed=True, busy=False, listening=True, satelliteEntity='assist_satellite.kiosk')
commands = []
writes = []
settings_reads = 0

def api(route):
    global settings_reads
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        if route.request.method == 'GET':
            settings_reads += 1
            return route.fulfill(json=dict(settings=settings, subpageHints={}))
        values = route.request.post_data_json
        writes.append(copy.deepcopy(values))
        for key, value in values.items():
            next(s for s in settings if s['key'] == key)['value'] = value
        return route.fulfill(json=dict(ok=True))
    name = path.removeprefix('commands/')
    params = route.request.post_data_json or {}
    commands.append((name, params))
    result = {
        'voiceStatus': voice_status,
        'haStatus': dict(connected=True),
        'getSystemPermissions': perms,
        'getAudioDevices': dict(inputs=[], outputs=[]),
        'getBleSupport': dict(supported=True),
        'esphomeStatus': {},
        'bluetoothAdapterOn': dict(on=True),
        'hasDeviceCamera': False,
    }.get(name, {})
    route.fulfill(json=dict(ok=True, data=result))

class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_): pass

server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport=dict(width=1200, height=1400))
        errors = []
        page.on('pageerror', lambda e: errors.append(str(e)))
        html = (ROOT / 'index.html').read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', '')
        page.route(base + '/', lambda r: r.fulfill(body=html, content_type='text/html'))
        page.route('**/static/catalogs.js', lambda r: r.fulfill(body='export const catalogs = ' + json.dumps({'en': english, 'es': translated}) + ';', content_type='text/javascript'))
        page.route('**/api/**', api)
        page.goto(base + '/')
        page.evaluate("async()=>{const c=await import('/static/core.js');c.state.haConnected=true;c.showView('app');await(await import('/static/settings.js')).loadSettings();(await import('/static/tabs.js')).showTab('voicesatellite',{refresh:false});}")
        root = page.locator('#tab-voicesatellite')
        general = root.locator('#vsNativeCard')
        def label(en): return translated[ids[en]]
        def language(value):
            settings[0]['value'] = value
            page.evaluate("async s=>(await import('/static/settings.js')).applySettingsUpdate({settings:[s]})", copy.deepcopy(settings[0]))
            page.wait_for_function("async language=>(await import('/static/localization.js')).messageLanguage()===language", arg=value)
        return_row = general.locator('[data-key="wake_word.return_to_background"]')
        expect(return_row).to_contain_text(translated[auto_return['title']])
        expect(return_row).to_contain_text(translated[auto_return['description']])
        expect(return_row.locator('input')).to_be_checked()
        assert return_row.evaluate('(row) => row.previousElementSibling.dataset.key') == 'wake_word.background'
        expect(general).to_contain_text(label('Listening'))
        expect(general).to_contain_text('assist_satellite.kiosk')
        expect(root.locator('#permsCard')).to_contain_text(label('Blocked. Android will not ask again, so allow it in the app settings.'))
        expect(root.locator('#permsCard')).to_contain_text(label('Grant these on the device itself: swipe in from the left edge → Settings → Voice Satellite → Required system permissions.'))

        def push_setting(key, value):
            item = next(s for s in settings if s['key'] == key)
            item['value'] = value
            page.evaluate("""async setting => {
                const {applySettingsUpdate} = await import('/static/settings.js');
                await new Promise(resolve => {
                    document.addEventListener('ks-settings', () => setTimeout(resolve, 100), {once:true});
                    applySettingsUpdate({settings:[setting]});
                });
            }""", copy.deepcopy(item))

        for locale in ['en', 'es']:
            language(locale)
            expect(general.get_by_text('Listening' if locale == 'en' else label('Listening'), exact=True)).to_be_visible()
            expect(return_row).to_be_visible()
            general.evaluate('el => window.keptVoiceControls = el')
            page.locator('[data-key="ha.url"]').evaluate('el => window.keptHaControl = el')
            probes_before = len([c for c in commands if c[0] != 'voiceStatus'])
            with page.expect_response('**/api/settings'):
                general.locator('[data-key="wake_word.background"] label.switch').click()
            expect(return_row).to_be_hidden()
            push_setting('wake_word.background', False)
            assert page.evaluate('window.keptVoiceControls === document.querySelector("#vsNativeCard")')
            push_setting('wake_word.background', True)
            expect(return_row).to_be_visible()
            expect(general.locator('[data-key="wake_word.background"] input')).to_be_checked()
            assert return_row.evaluate('(row) => row.previousElementSibling.dataset.key') == 'wake_word.background'
            assert page.evaluate('window.keptVoiceControls === document.querySelector("#vsNativeCard")')
            assert page.locator('[data-key="ha.url"]').evaluate('el => el === window.keptHaControl')
            assert len([c for c in commands if c[0] != 'voiceStatus']) == probes_before
            push_setting('wake_word.background', False)
            with page.expect_response('**/api/settings'):
                general.locator('[data-key="wake_word.background"] label.switch').click()
            expect(return_row).to_be_visible()
            assert return_row.evaluate('(row) => row.previousElementSibling.dataset.key') == 'wake_word.background'
            push_setting('wake_word.background', True)
            assert page.evaluate('window.keptVoiceControls === document.querySelector("#vsNativeCard")')

        with page.expect_response('**/api/settings'):
            return_row.locator('label.switch').click()
        assert writes[-1] == {'wake_word.return_to_background': False}
        language('en')
        expect(return_row).to_contain_text(english[auto_return['title']])
        language('es')
        expect(return_row).to_contain_text(translated[auto_return['title']])
        page.set_viewport_size(dict(width=390, height=1000))
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
        assert settings_reads == 1, settings_reads
        assert not errors, errors
        browser.close()
    print('Voice Satellite main localization browser checks passed')
finally:
    server.shutdown()
