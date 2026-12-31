"""Voice Satellite subpage controls translate without changing names or wire values."""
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
opt_mapping = json.loads((APP / 'l10n/setting_options.json').read_text())

def make_setting(key, value, typ='boolean', **extra):
    m = mapping[key]
    item = dict(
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
    if key in opt_mapping:
        item['optionMessageIds'] = opt_mapping[key]
        item['optionLabels'] = {o: english[mid] for o, mid in opt_mapping[key].items()}
    return item

settings = [
    dict(key='ui.language', value='es', type='string', category='Device', hidden=True),
    dict(key='ha.url', value='http://ha.example:8123', type='string', category='Home Assistant', title='Home Assistant URL', description=''),
    dict(key='esphome.enabled', value=True, type='boolean', category='ESPHome', hidden=True),
    dict(key='btproxy.key', value='test-key', type='string', category='ESPHome', hidden=True),
    make_setting('voice.enabled', True),
    make_setting('voice.wake_word_engine', 'vswakeword', 'select', subpage='Wake Word', options=['vswakeword', 'microwakeword']),
    make_setting('voice.amazon_locale', 'en-US', 'select', subpage='Wake Word', options=['en-US']),
    make_setting('voice.wake_word_sensitivity', 'slightly', 'select', subpage='Wake Word', options=['slightly', 'moderately', 'very']),
    make_setting('voice.noise_gate', False, subpage='Wake Word'),
    make_setting('voice.stop_word', False, subpage='Wake Word'),
    make_setting('voice.skin', 'kiosk-satellite', 'select', subpage='Appearance', options=['kiosk-satellite', 'waveform']),
    make_setting('voice.theme', 'auto', 'select', subpage='Appearance', options=['auto', 'dark', 'light']),
    make_setting('voice.reactive_bar', True, subpage='Appearance'),
    dict(key='ground_control.enabled', value=True, type='boolean', category='Ground Control', title='Enable Ground Control', description=''),
    make_setting('voice_match.enabled', True) | dict(category='Ground Control', subpage='Voice Match'),
    make_setting('voice_match.show_speaker', True) | dict(category='Ground Control', subpage='Voice Match', section='Recognition', dependsOn='voice_match.enabled', dependsOnValue=True),
    make_setting('voice.text_scale', 100, 'number', subpage='Appearance', min=75, max=200, step=5, unit='%'),
    make_setting('voice.show_speaker_name', True, subpage='Appearance', section='Ground Control Voice Match', dependsOn='voice.enabled', dependsOnValue=True, alsoDependsOn='voice_match.show_speaker', alsoDependsOnValue=True, groundControl='voice'),
    make_setting('voice.show_speaker_picture', True, subpage='Appearance', section='Ground Control Voice Match', dependsOn='voice.enabled', dependsOnValue=True, alsoDependsOn='voice_match.show_speaker', alsoDependsOnValue=True, groundControl='voice'),
]

ha_selects = dict(
    pipeline=dict(available=True, state='preferred', options=['preferred', '<b>Original pipeline</b>']),
    pipeline_2=dict(available=True, state='Second voice', options=['Second voice']),
    vad_sensitivity=dict(available=True, state='default', options=['default', 'relaxed', 'aggressive']),
    wake_word=dict(available=True, state='Ok Nova', options=['Ok Nova', '<b>Original wake word</b>']),
    wake_word_2=dict(available=True, state='no_wake_word', options=['no_wake_word', 'Hey Jarvis']),
    stopWord='Ok Stop',
)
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
    if name == 'voiceSelectOption':
        ha_selects[params['key']]['state'] = params['option']
    result = {
        'voiceStatus': dict(subscribed=True, busy=False, listening=True, satelliteEntity='assist_satellite.kiosk'),
        'voiceHaSelects': ha_selects,
        'voiceSelectOption': {},
        'customWakeModels': dict(models=[], engine='vswakeword', managed=False),
        'haStatus': dict(connected=True),
        'getSystemPermissions': {},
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
        page.evaluate("async()=>{(await import('/static/core.js')).showView('app');await(await import('/static/settings.js')).loadSettings();(await import('/static/tabs.js')).showTab('voicesatellite',{refresh:false});}")
        root = page.locator('#tab-voicesatellite')
        def label(en): return translated[ids[en]]
        def row(en): return root.locator('.row').filter(has=page.get_by_text(label(en), exact=True))
        def language(value):
            settings[0]['value'] = value
            page.evaluate("async s=>(await import('/static/settings.js')).applySettingsUpdate({settings:[s]})", copy.deepcopy(settings[0]))
            page.wait_for_function("async language=>(await import('/static/localization.js')).messageLanguage()===language", arg=value)
        def sub(value): page.evaluate("async sub=>(await import('/static/tabs.js')).showTab('voicesatellite/'+sub,{refresh:false})", value)

        sens_title_es = translated[mapping['voice.wake_word_sensitivity']['title']]
        for query in [sens_title_es, 'Wake word sensitivity']:
            hits = page.evaluate("async query=>(await import('/static/search.js')).searchSettingsIndex(query)", query)
            hit = next(h for h in hits if h['tab'] == 'voicesatellite' and h.get('key') == 'voice.wake_word_sensitivity' and h['title'] == sens_title_es)
            assert page.evaluate("async entry=>!!(await import('/static/search.js')).findSearchAnchor(entry.tab,entry)", hit)
        for query in [label('Wake word 1'), 'Wake word 1']:
            hits = page.evaluate("async query=>(await import('/static/search.js')).searchSettingsIndex(query)", query)
            hit = next(h for h in hits if h['tab'] == 'voicesatellite' and h.get('sub') == 'Wake Word' and h['title'] == label('Wake word 1'))
            assert page.evaluate("async entry=>!!(await import('/static/search.js')).findSearchAnchor(entry.tab,entry)", hit)

        sub('Wake Word')
        expect(root.locator('[data-key="voice.wake_word_engine"]')).to_be_visible()
        expect(row('Wake word 1').locator('select option:checked')).to_have_text('Ok Nova')
        expect(row('Wake word 2').locator('select option:checked')).to_have_text(label('None'))
        expect(row('Stop word').locator('span').last).to_have_text('Ok Stop')
        assert row('Wake word 2').evaluate("(a,b)=>a.nextElementSibling===b", row('Stop word').element_handle())
        with page.expect_response('**/api/commands/voiceSelectOption'):
            row('Wake word 1').locator('select').select_option('<b>Original wake word</b>')
        assert ('voiceSelectOption', dict(key='wake_word', option='<b>Original wake word</b>')) in commands
        with page.expect_response('**/api/settings'):
            root.locator('[data-key="voice.wake_word_sensitivity"] select').select_option('very')
        assert writes[-1] == {'voice.wake_word_sensitivity': 'very'}
        for key in ['voice.noise_gate', 'voice.stop_word']:
            with page.expect_response('**/api/settings'):
                root.locator(f'[data-key="{key}"] label.switch').click()
            assert writes[-1] == {key: True}

        sub('Appearance')
        expect(root.locator('[data-key="voice.theme"] select option:checked')).to_have_text(translated[opt_mapping['voice.theme']['auto']])
        with page.expect_response('**/api/settings'):
            root.locator('[data-key="voice.theme"] select').select_option('dark')
        assert writes[-1] == {'voice.theme': 'dark'}
        with page.expect_response('**/api/settings'):
            root.locator('[data-key="voice.reactive_bar"] label.switch').click()
        assert writes[-1] == {'voice.reactive_bar': False}
        assert root.locator('b').count() == 0
        for key in ['voice.show_speaker_name', 'voice.show_speaker_picture']:
            expect(root.locator(f'[data-key="{key}"]')).to_be_visible()
        expect(root.locator('.subpage[data-subpage="Appearance"] h2', has_text='Ground Control Voice Match')).to_be_visible()
        with page.expect_response('**/api/settings'):
            root.locator('[data-key="voice.show_speaker_name"] label.switch').click()
        assert writes[-1] == {'voice.show_speaker_name': False}
        language('en')
        expect(root.get_by_text('Theme', exact=True)).to_be_visible()
        language('es')
        expect(root.locator('[data-key="voice.theme"]')).to_be_visible()
        page.set_viewport_size(dict(width=390, height=1000))
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
        assert settings_reads == 1, settings_reads
        assert not errors, errors
        browser.close()
    print('Voice Satellite remaining localization browser checks passed')
finally:
    server.shutdown()
