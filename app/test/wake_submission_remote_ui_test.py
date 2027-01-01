"""Verify submitting wake word diagnostics recordings in the remote admin."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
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


log = {'enabled': True, 'termsAccepted': False, 'activations': [entry('a1'), entry('a2')],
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
        log['termsAccepted'] = True
        for a in log['activations']:
            if a['id'] == body['id']:
                a['submitted'] = True
        return route.fulfill(json={'ok': True})
    data = {'getWakeWordActivations': log, 'haStatus': {'connected': True}, 'listPlugins': [], 'listFiles': [],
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
        submit = page.get_by_role('button', name='Submit to improve KS-Wake', exact=True)
        expect(submit).to_have_count(2)
        expect(page.get_by_role('button', name='Only KS-Wake recordings can be submitted.', exact=True)).to_be_disabled()
        if SHOTS:
            page.screenshot(path=f'{SHOTS}/remote-list.png')

        # The first one asks. Cancel sends nothing and asks again next time.
        submit.first.click()
        modal = page.locator('.modal-card')
        expect(modal).to_contain_text('remain the property of the author of Kiosk Satellite')
        if SHOTS:
            page.screenshot(path=f'{SHOTS}/remote-terms.png')
            page.set_viewport_size({'width': 390, 'height': 760})
            page.screenshot(path=f'{SHOTS}/remote-terms-phone.png')
            page.set_viewport_size({'width': 1200, 'height': 900})
        modal.get_by_role('button', name='Cancel').click()
        expect(modal).to_have_count(0)
        assert sent == [], sent

        # A failure says why and leaves the button ready.
        failure = 'unreachable'
        submit.first.click()
        modal.get_by_role('button', name='Accept and submit').click()
        expect(page.locator('.toast')).to_contain_text('Check the internet connection and try again.')
        assert sent == [{'id': 'a1', 'acceptTerms': True}], sent
        expect(submit).to_have_count(2)

        # Accepted already: straight out, and it shows as submitted.
        failure = None
        submit.first.click()
        expect(page.locator('.toast')).to_contain_text('Recording submitted')
        expect(modal).to_have_count(0)
        done = page.get_by_role('button', name='Submitted', exact=True)
        expect(done).to_be_disabled()
        if SHOTS:
            page.screenshot(path=f'{SHOTS}/remote-done.png')

        # Still so after the page is opened again.
        page.evaluate('remount()')
        expect(done).to_have_count(1)
        submit.first.click()
        expect(done).to_have_count(2)
        assert sent[-1]['id'] == 'a2', sent
        assert not errors, errors
        browser.close()
finally:
    server.shutdown()
print('wake submission remote UI: ok')
