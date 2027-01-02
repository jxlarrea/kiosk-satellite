"""Verify submitting wake word diagnostics recordings in the remote admin."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import base64
import json
import math
import os
import struct
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright, expect

APP = Path(__file__).resolve().parents[1]
ROOT = APP / 'remote-ui'
SHOTS = os.environ.get('KS_SHOTS')
english = {k: v for p in (APP / 'l10n/source').glob('*_en.arb')
           for k, v in json.loads(p.read_text()).items() if not k.startswith('@')}
settings = [
    dict(key='ui.language', value='en', type='select', category='Device', title='Language', description='', hidden=True),
    dict(key='wake_word.diagnostics', value=True, type='boolean', category='Voice Satellite',
         subpage='Wake word diagnostics', title='Enable wake word diagnostics', description='Records the last 10.'),
]


def entry(id, **extra):
    return dict(id=id, at='2027-01-01T12:00:00Z', wakeWord='Okay Nabu', engine='KS-Wake', score=0.91,
                threshold=0.65, durationMs=3000, peakDb=-8.1, rmsDb=-31.2, clipped=0, canSubmit=True, **extra)


def clip():
    # Quiet, with a loud second where the word is.
    pcm = b''.join(struct.pack('<h', int((12000 if 24000 < i < 40000 else 300) * math.sin(i / 7))) for i in range(48000))
    return base64.b64encode(bytes(44) + pcm).decode()


log = {'enabled': True, 'inProgram': False, 'activations': [entry('a1', word=[.5, .83]), entry('a2')],
       'nearMisses': [{**entry('n1', nearMiss=True), 'engine': 'vsWakeWord', 'canSubmit': False}]}
sent = []
failure = None


def api(route):
    path = route.request.url.split('/api/', 1)[1]
    if path == 'settings':
        return route.fulfill(json={'settings': settings, 'subpageHints': {}})
    name = path.removeprefix('commands/')
    body = route.request.post_data_json or {}
    if name == 'submitWakeWordRecording':
        sent.append(body)
        if failure:
            return route.fulfill(json={'ok': False, 'error': failure})
        for a in log['activations']:
            if a['id'] == body['id']:
                a['submitted'] = True
        return route.fulfill(json={'ok': True})
    if name == 'setWakeWordProgram':
        log['inProgram'] = body['joined']
        if body['joined']:
            # The device turns its diagnostics on. Leaving keeps them on.
            log['enabled'] = True
            settings[1]['value'] = True
        return route.fulfill(json={'ok': True})
    data = {'getWakeWordActivations': log, 'getWakeWordActivationAudio': {'mimeType': 'audio/wav', 'base64': clip()}, 'haStatus': {'connected': True}, 'listPlugins': [], 'listFiles': [],
            'getAudioDevices': {'inputs': [], 'outputs': []}}.get(name, {})
    route.fulfill(json={'ok': True, 'data': data})


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f'http://127.0.0.1:{server.server_port}'
try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=['--no-sandbox'])
        page = browser.new_page(viewport={'width': 1200, 'height': 900})
        page.set_default_timeout(10000)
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
          const { showView, state } = await import('/static/core.js');
          state.ws = { readyState: 1, send() {} };
          showView('app');
          await (await import('/static/settings.js')).loadSettings();
          (await import('/static/tabs.js')).showTab('voicesatellite', { refresh: false });
          const { mountWakeActivations } = await import('/static/wake_activations.js');
          window.remount = () => mountWakeActivations(document.querySelector('#tab-voicesatellite'));
        }""")
        page.evaluate("""async () => {
          (await import('/static/tabs.js')).applySubpageView('voicesatellite', 'Wake word diagnostics');
          remount();
        }""")
        rows = page.locator('#wakeActivations .camera-list-row')
        expect(rows).to_have_count(3)
        program = page.locator('.ks-program')
        modal = page.locator('.modal-card')
        submit = page.get_by_role('button', name='Submit to improve KS-Wake', exact=True)
        SIZES = {'wide': (1200, 900), 'show5': (960, 480), 'phone': (390, 844)}

        def shots(name):
            # Nothing may run out of the banner or the page at any size.
            for size, (w, h) in SIZES.items():
                page.set_viewport_size({'width': w, 'height': h})
                if SHOTS:
                    page.wait_for_timeout(500)
                over = page.evaluate("""() => [...document.querySelectorAll('.ks-program .copy, .ks-program .copy *')]
                  .filter((e) => { const r = e.getBoundingClientRect(), b = e.closest('.ks-program').getBoundingClientRect();
                    return r.width && (r.right > b.right + 1 || r.bottom > b.bottom + 1); }).map((e) => e.className || e.tagName)""")
                assert not over, (name, size, over)
                if SHOTS:
                    page.screenshot(path=f'{SHOTS}/remote-{name}-{size}.png')
            page.set_viewport_size({'width': 1200, 'height': 900})

        def refresh():
            page.evaluate('remount()')

        diagnostics = page.locator('[data-key="wake_word.diagnostics"] input[type=checkbox]')

        def push():
            page.evaluate("""async (s) => (await import('/static/settings.js'))
              .applySettingsUpdate({ settings: [s] })""", dict(settings[1]))

        # Outside the program there is a Join button and nothing to submit.
        expect(program).to_contain_text('Available for KS-Wake wake words only')
        expect(submit).to_have_count(0)
        shots('join')
        program.get_by_role('button', name='Join').click()
        expect(modal).to_contain_text('remain the property of the author of Kiosk Satellite')
        shots('terms')
        modal.get_by_role('button', name='Cancel').click()
        expect(modal).to_have_count(0)
        assert log['inProgram'] is False

        # Diagnostics are off by default. Joining turns them on.
        log['enabled'] = settings[1]['value'] = False
        push()
        refresh()
        expect(diagnostics).not_to_be_checked()
        expect(rows).to_have_count(0)
        program.get_by_role('button', name='Join').click()
        modal.get_by_role('button', name='Accept and join').click()
        for _ in range(50):
            if log['inProgram']:
                break
            page.wait_for_timeout(50)
        assert log['inProgram'] is True
        # The device says so over the live connection, which this test stubs.
        push()
        refresh()
        expect(diagnostics).to_be_checked()
        expect(rows).to_have_count(3)
        expect(program).to_contain_text('Thank you for taking part. Press')
        expect(program.get_by_role('button', name='Leave')).to_be_visible()
        expect(submit).to_have_count(2)
        expect(page.get_by_role('button', name='Only KS-Wake recordings can be submitted.', exact=True)).to_be_disabled()
        shots('joined')

        # The instructions show every time. Cancel sends nothing.
        submit.first.click()
        expect(modal).to_contain_text('Do not submit correct detections')
        expect(modal).not_to_contain_text('remain the property')
        expect(modal.locator('.clip > svg rect')).to_have_count(16)
        loud = modal.locator('.clip > svg .word').evaluate_all('(r) => r.map((e) => +e.getAttribute("height"))')
        assert loud and min(loud) > 20, loud
        shots('instructions')
        modal.get_by_role('button', name='Cancel').click()
        expect(modal).to_have_count(0)
        assert sent == [], sent

        # A failure says why and leaves the button ready.
        failure = 'unreachable'
        submit.first.click()
        modal.get_by_role('button', name='Submit', exact=True).click()
        expect(page.locator('.toast')).to_contain_text('Check the internet connection and try again.')
        assert sent == [{'id': 'a1'}], sent
        expect(submit).to_have_count(2)

        failure = None
        submit.first.click()
        modal.get_by_role('button', name='Submit', exact=True).click()
        expect(page.locator('.toast')).to_contain_text('Recording submitted')
        done = page.get_by_role('button', name='Submitted', exact=True)
        expect(done).to_be_disabled()

        # Still so after the page is opened again.
        refresh()
        expect(done).to_have_count(1)
        submit.first.click()
        modal.get_by_role('button', name='Submit', exact=True).click()
        expect(done).to_have_count(2)
        assert sent[-1]['id'] == 'a2', sent

        # With diagnostics off the program stays and says what to do.
        log['enabled'] = False
        refresh()
        expect(program).to_contain_text('Turn on wake word diagnostics below')
        expect(rows).to_have_count(0)
        shots('off')
        log['enabled'] = True
        refresh()
        program.get_by_role('button', name='Leave').click()
        for _ in range(50):
            if not log['inProgram']:
                break
            page.wait_for_timeout(50)
        assert log['inProgram'] is False
        refresh()
        expect(submit).to_have_count(0)
        expect(done).to_have_count(0)
        page.evaluate("document.documentElement.dataset.theme = 'dark'")
        log['inProgram'] = True
        refresh()
        submit_dark = page.get_by_role('button', name='Submitted', exact=True)
        expect(submit_dark).to_have_count(2)
        if SHOTS:
            page.screenshot(path=f'{SHOTS}/remote-dark.png')
        assert not errors, errors
        browser.close()
finally:
    server.shutdown()
print('wake submission remote UI: ok')
