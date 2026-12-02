import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../assets/camera-view/camera-view.js', import.meta.url), 'utf8');

// Lifts one top-level function out of the page script; the page itself
// needs a DOM and the app bridge to run.
function lift(name) {
  const start = source.indexOf(`function ${name}(`);
  assert.notEqual(start, -1, `${name} is defined`);
  return source.slice(start, source.indexOf('\n}\n', start) + 3);
}

function helpers(allowH265) {
  const logged = [];
  const context = vm.createContext({
    ALLOW_H265: allowH265,
    log: (message, level) => logged.push({ message, level }),
  });
  vm.runInContext(lift('sanitizeAnswer') + lift('decodeHint'), context);
  return { logged, sanitizeAnswer: context.sanitizeAnswer, decodeHint: context.decodeHint };
}

// The answer Go2RTC 1.9.14 returns for a `candidates:` entry written
// "192.168.3.70:8555?transport=tcp" (issue #543).
const answer = [
  'v=0',
  'o=- 1 1 IN IP4 0.0.0.0',
  'm=video 9 UDP/TLS/RTP/SAVPF 96',
  'a=candidate:3042148898 1 tcp 1671430142 192.168.3.70 8555?transport=tcp typ host tcptype passive',
  'a=candidate:144765890 1 udp 2130706429 192.168.3.70 8555?transport=tcp typ host',
  'a=candidate:144765890 1 udp 2130706431 192.168.3.70 8555 typ host ufrag iyvJVMNhGpfueJhT',
  'a=candidate:3042148898 1 tcp 1671430143 192.168.3.70 8555 typ host tcptype passive ufrag iyvJVMNhGpfueJhT',
  'a=candidate:1611365382 1 udp 1694498815 181.198.245.170 51354 typ srflx raddr 0.0.0.0 rport 51354 ufrag iyvJVMNhGpfueJhT',
  'a=end-of-candidates',
  '',
].join('\r\n');

test('sanitizeAnswer drops candidates whose port the SDP parser refuses', () => {
  const { sanitizeAnswer, logged } = helpers(false);
  const lines = sanitizeAnswer(answer, 'cam').split('\r\n');
  assert.deepEqual(lines.filter((line) => line.includes('?transport')), []);
  assert.equal(lines.filter((line) => line.startsWith('a=candidate:')).length, 3);
  assert.equal(lines[0], 'v=0');
  assert.equal(lines.at(-2), 'a=end-of-candidates');
  assert.equal(lines.at(-1), '');
  assert.equal(logged.length, 2);
  assert.equal(logged[0].level, 'warn');
  assert.match(logged[0].message, /^cam: dropped an ICE candidate with port "8555\?transport=tcp"/);
  assert.match(logged[0].message, /Go2RTC config/);
});

test('sanitizeAnswer leaves a clean answer alone', () => {
  const { sanitizeAnswer, logged } = helpers(false);
  const clean = answer.split('\r\n').filter((line) => !line.includes('?transport')).join('\r\n');
  assert.equal(sanitizeAnswer(clean, 'cam'), clean);
  assert.equal(sanitizeAnswer(clean.replace(/\r\n/g, '\n'), 'cam'), clean);
  assert.equal(logged.length, 0);
});

test('sanitizeAnswer treats an out-of-range port as malformed', () => {
  const { sanitizeAnswer } = helpers(false);
  const line = 'a=candidate:1 1 udp 1 192.168.3.70 65536 typ host';
  assert.equal(sanitizeAnswer(`v=0\r\n${line}\r\n`, 'cam'), 'v=0\r\n');
  assert.equal(sanitizeAnswer(`v=0\r\n${line.replace('65536', '65535')}\r\n`, 'cam'),
    `v=0\r\n${line.replace('65536', '65535')}\r\n`);
});

test('decodeHint names the Allow H.265 setting only when it let H.265 through', () => {
  assert.match(helpers(true).decodeHint('H.265'), /turn off Allow H.265 streams/);
  assert.equal(helpers(true).decodeHint('H.264'), '');
  assert.equal(helpers(false).decodeHint('H.265'), '');
});

test('the page sanitizes every answer and watches MSE decoding', () => {
  assert.match(source, /sdp: sanitizeAnswer\(signaling\.answer, cameraId\)/);
  assert.match(source, /watching = true;[\s\S]{0,80}watchMseDecode\(\);/);
  // "playing over MSE" means frames decoded, not bytes received.
  assert.match(source, /session\.undecoded = null;[\s\S]{0,200}playing over MSE/);
  assert.doesNotMatch(source, /session\.queue\.push\(event\.data\);[\s\S]{0,300}playing over MSE/);
  // A media decode error and an append refused over one both name the codec.
  assert.equal((source.match(/failedToDecode\(detail\);/g) || []).length, 2);
  // Both watchdogs share the parking logic so a codec neither transport
  // decodes stops the switching loop.
  assert.equal((source.match(/undecodable\((codec|label)\);/g) || []).length, 2);
});

function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

// Run the real session lifecycle with a fake clock and controllable peers.
function playbackHarness({ transports = ['webrtc'], handler = () => undefined,
  snapshot = false } = {}) {
  let now = 0, nextId = 0;
  const timers = new Map(), sessions = new Map(), statuses = new Map();
  const peers = [], logged = [], calls = [];
  const pendingPlay = deferred();
  const video = {
    src: '', srcObject: null,
    play: () => pendingPlay.promise,
    pause() { pendingPlay.reject(new Error('AbortError')); },
    removeAttribute() {}, load() {}, remove() {},
  };
  // The tile keeps what the page puts in it, and a picture decodes on the
  // next turn like a real one.
  const shown = [];
  const classes = new Set();
  const tile = {
    querySelector: (selector) => selector === 'video' ? video : null,
    insertBefore(child) { child.parentElement = tile; shown.push(child); },
    classList: { add: (name) => classes.add(name), remove: (name) => classes.delete(name) },
  };
  class Picture {
    set src(url) {
      this.url = url;
      Promise.resolve().then(() => {
        this.naturalWidth = 640;
        this.naturalHeight = 360;
        this.onload?.();
      });
    }
    get src() { return this.url; }
    remove() { shown.splice(shown.indexOf(this), 1); this.parentElement = null; }
  }
  class Peer {
    constructor() {
      this.connectionState = 'new';
      this.iceConnectionState = 'new';
      this.iceGatheringState = 'complete';
      this.stats = new Map();
      this.remoteDescriptions = [];
      peers.push(this);
    }
    addTransceiver() { return {}; }
    async createOffer() { return { type: 'offer', sdp: 'offer' }; }
    async setLocalDescription(offer) { this.localDescription = offer; }
    async setRemoteDescription(answer) { this.remoteDescriptions.push(answer); }
    getStats() { return Promise.resolve(this.stats); }
    getReceivers() { return []; }
    close() { this.connectionState = 'closed'; this.onconnectionstatechange?.(); }
    connect() { this.connectionState = 'connected'; this.onconnectionstatechange(); }
    track() { this.ontrack({ streams: [{ getTracks: () => [] }] }); }
  }
  const schedule = (callback, delay, interval = 0) => {
    timers.set(++nextId, { at: now + delay, callback, interval });
    return nextId;
  };
  const context = vm.createContext({
    CFG: { cameras: [{ id: 'cam', transports, snapshot }] }, sessions,
    Image: Picture, performance: { now: () => now },
    window: { RTCPeerConnection: Peer }, RTCPeerConnection: Peer,
    document: { readyState: 'complete', querySelector: () => tile },
    CSS: { escape: (value) => value },
    setTimeout: (callback, delay) => schedule(callback, delay),
    setInterval: (callback, delay) => schedule(callback, delay, delay),
    clearTimeout: (id) => timers.delete(id), clearInterval: (id) => timers.delete(id),
    bridge: (name, value) => {
      calls.push({ name, value });
      return handler(name, value) ?? Promise.resolve(
        name === 'cameraOffer' ? { ok: true, answer: 'v=0\r\n' }
          : name === 'cameraSnapshot' ? { ok: true, url: `snap${calls.length}` } : null);
    },
    log: (message, level) => logged.push({ message, level }),
    setStatus: (id, message) => statuses.set(id, message),
    audioFor: () => false,
  });
  const constants = source.slice(source.indexOf('const DISCONNECT_GRACE_MS'),
    source.indexOf('// Sound is opt-in'));
  vm.runInContext(constants + ['viewStatus', 'codecLabel', 'decodeHint',
    'signalingFailure', 'sanitizeAnswer', 'waitForIce', 'waitForHlsLibrary',
    'showSnapshot', 'hideSnapshot', 'stop', 'start']
    .map(lift).join('\n'), context);
  const flush = async () => { for (let i = 0; i < 20; i++) await Promise.resolve(); };
  async function advance(ms) {
    const end = now + ms;
    await flush();
    for (;;) {
      const next = [...timers.entries()].filter(([, timer]) => timer.at <= end)
        .sort((a, b) => a[1].at - b[1].at)[0];
      if (!next) break;
      const [id, timer] = next;
      now = timer.at;
      if (timer.interval) timer.at += timer.interval;
      else timers.delete(id);
      timer.callback();
      await flush();
    }
    now = end;
  }
  context.start('cam', false);
  return { context, peers, sessions, statuses, logged, calls, timers, flush, advance,
    video, pendingPlay, shown, classes };
}

function videoStats(framesDecoded, packetsReceived = 10) {
  return new Map([
    ['codec', { type: 'codec', id: 'codec', mimeType: 'video/H264' }],
    ['video', { type: 'inbound-rtp', kind: 'video', codecId: 'codec',
      framesDecoded, packetsReceived, framesReceived: framesDecoded,
      frameWidth: 1280, frameHeight: 960 }],
  ]);
}

test('HLS fallback times out WebRTC without waiting for play to settle', async () => {
  const h = playbackHarness({ transports: ['hls', 'webrtc', 'mjpeg'] });
  await h.advance(2000);
  const pc = h.peers[0];
  pc.track();
  assert.equal(h.statuses.get('cam').id, 'cameraViewerConnecting');
  await h.advance(9999);
  assert.equal(pc.connectionState, 'new');
  await h.advance(1);
  assert.equal(pc.connectionState, 'closed');
  assert.match(h.logged.at(-1).message, /WebRTC connect timeout.*connection=new/);
  assert.equal(h.logged.at(-1).level, 'warn');
  assert.equal(h.statuses.get('cam').id, 'cameraViewerConnectionRetry');
  await h.advance(4000);
  assert.equal(h.peers.length, 2);
});

test('connected peers receiving no video time out and eventually switch transport', async () => {
  const h = playbackHarness({ transports: ['webrtc', 'hls'] });
  await h.flush();
  for (const delay of [2000, 4000, 8000]) {
    h.peers.at(-1).connect();
    await h.advance(10000);
    assert.equal(h.sessions.get('cam').pc, null);
    if (delay !== 8000) await h.advance(delay);
  }
  assert.equal(h.sessions.get('cam').modeIndex, 1);
  assert.equal(h.logged.filter(({ message }) => /WebRTC connect timeout/.test(message)).length, 3);
  assert.match(h.logged.at(-1).message, /switching to HLS/);
});

test('decoded video cancels startup timeout and clears connection status', async () => {
  const h = playbackHarness();
  await h.flush();
  const pc = h.peers[0];
  pc.connect();
  assert.equal(h.statuses.get('cam').id, 'cameraViewerConnecting');
  pc.stats = videoStats(1);
  await h.advance(2500);
  assert.equal(h.statuses.get('cam'), '');
  assert.equal(h.calls.filter(({ name }) => name === 'cameraPlaying').length, 1);
  await h.advance(30000);
  assert.equal(pc.connectionState, 'connected');
  assert.equal(h.timers.size, 0);
});

test('startup timeout preserves codec diagnostics and transport fallback', async () => {
  const h = playbackHarness({ transports: ['webrtc', 'hls'] });
  await h.flush();
  h.peers[0].stats = videoStats(0);
  h.peers[0].connect();
  await h.advance(10000);
  assert.equal(h.sessions.get('cam').modeIndex, 1);
  assert.ok(h.logged.some(({ message }) => /H.264 stream connected.*decoded 0 frames/.test(message)));
});

test('video playback starting between stats polls cancels the deadline', async () => {
  const h = playbackHarness();
  await h.flush();
  const pc = h.peers[0];
  pc.track();
  pc.connect();
  await h.advance(9999);
  h.video.videoWidth = 1280;
  h.pendingPlay.resolve();
  await h.advance(1);
  assert.equal(pc.connectionState, 'connected');
  assert.equal(h.statuses.get('cam'), '');
  assert.equal(h.logged.length, 0);
});

test('audio playback without a video picture does not cancel the deadline', async () => {
  const h = playbackHarness();
  await h.flush();
  h.peers[0].track();
  h.pendingPlay.resolve();
  await h.advance(10000);
  assert.equal(h.peers[0].connectionState, 'closed');
  assert.match(h.logged.at(-1).message, /WebRTC connect timeout/);
});

for (const stage of ['cameraRtcConfig', 'cameraOffer']) {
  test(`a stalled ${stage} is bounded and its late result cannot affect the retry`, async () => {
    const pending = deferred();
    let requests = 0;
    const h = playbackHarness({ handler: (name) => {
      if (name === stage && ++requests === 1) return pending.promise;
    } });
    await h.advance(12000);
    const replacement = h.sessions.get('cam').pc;
    assert.ok(replacement);
    const count = h.peers.length;
    pending.resolve({ ok: true, answer: 'v=0\r\n' });
    await h.flush();
    assert.equal(h.peers.length, count);
    assert.equal(h.sessions.get('cam').pc, replacement);
    assert.equal(replacement.remoteDescriptions.length, 1);
    if (stage === 'cameraOffer') assert.equal(h.peers[0].remoteDescriptions.length, 0);
  });
}

test('a late signaling rejection cannot close a replacement peer', async () => {
  const pending = deferred();
  let offers = 0;
  const h = playbackHarness({ handler: (name) => {
    if (name === 'cameraOffer' && ++offers === 1) return pending.promise;
  } });
  await h.advance(12000);
  const replacement = h.sessions.get('cam').pc;
  pending.reject(new Error('old offer failed'));
  await h.flush();
  assert.equal(h.sessions.get('cam').pc, replacement);
  assert.equal(replacement.connectionState, 'new');
  assert.equal(h.logged.some(({ message }) => /old offer failed/.test(message)), false);
});

test('late stats from an abandoned peer cannot report playback or cancel the new watchdog', async () => {
  const h = playbackHarness();
  await h.flush();
  const pending = deferred();
  const old = h.peers[0];
  old.getStats = () => pending.promise;
  old.connect();
  await h.advance(12000);
  const replacement = h.sessions.get('cam').pc;
  pending.resolve(videoStats(1));
  await h.flush();
  assert.equal(h.calls.some(({ name }) => name === 'cameraPlaying'), false);
  await h.advance(10000);
  assert.equal(replacement.connectionState, 'closed');
});

test('closing during startup cancels timers and ignores the pending play rejection', async () => {
  const h = playbackHarness();
  await h.flush();
  h.peers[0].track();
  h.context.stop('cam');
  await h.advance(60000);
  assert.equal(h.timers.size, 0);
  assert.equal(h.peers.length, 1);
  assert.equal(h.logged.length, 0);
});

// The bootstrap appends the page script, which runs as soon as it loads
// and can beat the deferred hls.js on a slow start (issue #643).
function hlsWait(win) {
  const listeners = [];
  const context = vm.createContext({
    window: win,
    document: { readyState: win.readyState },
    addEventListener: (name, handler) => listeners.push({ name, handler }),
  });
  vm.runInContext(lift('waitForHlsLibrary'), context);
  return { listeners, wait: context.waitForHlsLibrary };
}

test('waitForHlsLibrary resolves at once when the library is there', async () => {
  const { listeners, wait } = hlsWait({ Hls: {}, readyState: 'interactive' });
  await wait();
  assert.equal(listeners.length, 0);
});

test('waitForHlsLibrary resolves at once once the page has loaded', async () => {
  const { listeners, wait } = hlsWait({ readyState: 'complete' });
  await wait();
  assert.equal(listeners.length, 0);
});

test('waitForHlsLibrary waits for the load event while parsing is over but the library is not', async () => {
  const { listeners, wait } = hlsWait({ readyState: 'interactive' });
  let settled = false;
  const pending = wait().then(() => { settled = true; });
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(settled, false);
  assert.equal(listeners.length, 1);
  assert.equal(listeners[0].name, 'load');
  listeners[0].handler();
  await pending;
  assert.equal(settled, true);
});

// Snapshot while connecting (issue #1663).
test('a camera without a snapshot source never asks for one', async () => {
  const h = playbackHarness();
  await h.flush();
  assert.equal(h.calls.filter(({ name }) => name === 'cameraSnapshot').length, 0);
  assert.equal(h.shown.length, 0);
});

test('the snapshot shows while connecting and goes at the first frame', async () => {
  const h = playbackHarness({ snapshot: true });
  await h.flush();
  const asked = h.calls.find(({ name }) => name === 'cameraSnapshot').value;
  assert.equal(asked.cameraId, 'cam');
  assert.equal(asked.fullscreen, false);
  assert.equal(h.shown.length, 1);
  assert.equal(h.shown[0].className, 'snapshot');
  assert.ok(h.classes.has('has-snapshot'));
  const pc = h.peers[0];
  pc.connect();
  pc.stats = videoStats(1);
  await h.advance(2500);
  assert.equal(h.shown.length, 0);
  assert.ok(!h.classes.has('has-snapshot'));
  assert.ok(h.logged.some(({ message }) => /snapshot hidden/.test(message)));
});

test('a snapshot that arrives after the first frame is not shown', async () => {
  let answer;
  const h = playbackHarness({
    snapshot: true,
    handler: (name) => name === 'cameraSnapshot'
      ? new Promise((resolve) => { answer = resolve; }) : undefined,
  });
  await h.flush();
  const pc = h.peers[0];
  pc.connect();
  pc.stats = videoStats(1);
  await h.advance(2500);
  answer({ ok: true, url: 'late' });
  await h.flush();
  assert.equal(h.shown.length, 0);
});

test('a dropped stream shows a fresh snapshot until it is back', async () => {
  const h = playbackHarness({ snapshot: true });
  await h.flush();
  const pc = h.peers[0];
  pc.connect();
  pc.stats = videoStats(1);
  await h.advance(2500);
  assert.equal(h.shown.length, 0);
  // Past the refresh window, so the reconnect asks again.
  await h.advance(20000);
  pc.connectionState = 'failed';
  pc.onconnectionstatechange();
  await h.flush();
  const asked = h.calls.filter(({ name }) => name === 'cameraSnapshot');
  assert.equal(asked.length, 2);
  assert.equal(h.shown.length, 1);
  // The next attempt plays: the snapshot gives way again.
  await h.advance(2000);
  const next = h.peers.at(-1);
  assert.notEqual(next, pc);
  next.connect();
  next.stats = videoStats(1);
  await h.advance(2500);
  assert.equal(h.shown.length, 0);
});

test('retries close together reuse the snapshot they already asked for', async () => {
  const h = playbackHarness({ snapshot: true });
  await h.flush();
  h.peers[0].connectionState = 'failed';
  h.peers[0].onconnectionstatechange();
  await h.flush();
  assert.equal(h.calls.filter(({ name }) => name === 'cameraSnapshot').length, 1);
  assert.equal(h.shown.length, 1);
});

test('stopping a camera removes its snapshot', async () => {
  const h = playbackHarness({ snapshot: true });
  await h.flush();
  assert.equal(h.shown.length, 1);
  h.context.stop('cam');
  assert.equal(h.shown.length, 0);
  assert.ok(!h.classes.has('has-snapshot'));
});

// The page's tap handling with a fake clock: a lone tap that does not
// expand a camera says how to close the view, and a grid says it on its
// own whenever it shows (issue #1686).
function tapHarness({ cameras = 1, focused = null, scale = 1, interactive = true } = {}) {
  const start = source.indexOf("grid.addEventListener('click',");
  assert.notEqual(start, -1, 'the grid listens for clicks');
  const listener = source.slice(start, source.indexOf('\n});\n', start) + 5);
  let now = 0, nextId = 0;
  const timers = new Map(), calls = [];
  const hintClasses = new Set();
  const hint = {
    textContent: '',
    classList: { add: (name) => hintClasses.add(name), remove: (name) => hintClasses.delete(name) },
  };
  let click = null;
  const context = vm.createContext({
    CFG: {
      interactive,
      cameras: Array.from({ length: cameras }, (_, i) => ({ id: `cam${i}` })),
    },
    grid: { addEventListener: (name, handler) => { if (name === 'click') click = handler; } },
    document: { getElementById: (id) => id === 'hint' ? hint : null },
    performance: { now: () => now },
    setTimeout: (handler, ms) => { const id = ++nextId; timers.set(id, { at: now + ms, handler }); return id; },
    clearTimeout: (id) => timers.delete(id),
    bridge: (name, value) => calls.push(value ? `${name} ${value.cameraId}` : name),
    shutdown: () => {},
    applyLayout: () => {},
    syncPeers: () => {},
    statusText: (message) => `text ${message.id}`,
    viewStatus: (id) => ({ id, values: {} }),
  });
  vm.runInContext(`
    let focusId = ${JSON.stringify(focused)};
    let lastTap = null, tapTimer = null, hintTimer = null, closing = false;
    let gestureTravel = 0;
    const zoom = { scale: ${scale} };
    const DOUBLE_TAP_MS = 350, HINT_MS = 3000, GRID_HINT_MS = 2000, ZOOM_SLOP = 8;
    function resetZoom() { zoom.scale = 1; }
    ${lift('clearPendingTap')}${lift('showHint')}${lift('gridHint')}${lift('hideHint')}
    ${lift('closeView')}${lift('setFocus')}
    ${listener}`, context);
  // Fire due timers in order at their own time, so a timer one sets is
  // due from then rather than from the end of the step.
  const advance = (ms) => {
    const end = now + ms;
    for (;;) {
      const due = [...timers].filter(([, timer]) => timer.at <= end)
        .sort((a, b) => a[1].at - b[1].at)[0];
      if (!due) break;
      timers.delete(due[0]);
      now = due[1].at;
      due[1].handler();
    }
    now = end;
  };
  const tap = (cameraId = 'cam0') =>
    click({ target: { closest: () => ({ dataset: { id: cameraId } }) } });
  const doubleTap = (cameraId = 'cam0') => { tap(cameraId); advance(100); tap(cameraId); };
  return {
    advance, tap, doubleTap, calls, hint, context,
    open: () => vm.runInContext('gridHint()', context),
    shown: () => hintClasses.has('shown'),
  };
}

test('a lone tap on a one-camera view shows the hint for 3 seconds', () => {
  const h = tapHarness();
  h.open();
  assert.ok(!h.shown(), 'a one-camera view opens without it');
  h.tap();
  assert.ok(!h.shown(), 'not before the double tap window has passed');
  h.advance(350);
  assert.ok(h.shown());
  assert.equal(h.hint.textContent, 'text cameraViewerDoubleTapHint');
  h.advance(2999);
  assert.ok(h.shown());
  h.advance(1);
  assert.ok(!h.shown());
  assert.deepEqual(h.calls, []);
});

test('another tap while the hint shows keeps it up for 3 more seconds', () => {
  const h = tapHarness();
  h.tap();
  h.advance(2000);
  h.tap();
  h.advance(2500);
  assert.ok(h.shown());
  h.advance(1000);
  assert.ok(!h.shown());
});

test('a double tap closes the view without a hint', () => {
  const h = tapHarness();
  h.doubleTap();
  h.advance(5000);
  assert.ok(!h.shown());
  assert.deepEqual(h.calls, ['cameraClose']);
});

test('a double tap while the hint shows closes the view and hides it', () => {
  const h = tapHarness();
  h.tap();
  h.advance(1000);
  assert.ok(h.shown());
  h.doubleTap();
  assert.ok(!h.shown());
  assert.deepEqual(h.calls, ['cameraClose']);
});

test('a grid shows the hint for 2 seconds when it opens', () => {
  const h = tapHarness({ cameras: 2 });
  h.open();
  assert.ok(h.shown());
  h.advance(1999);
  assert.ok(h.shown());
  h.advance(1);
  assert.ok(!h.shown());
});

test('a view that opens on an expanded camera or as a screensaver shows no hint', () => {
  for (const options of [{ cameras: 2, focused: 'cam1' }, { cameras: 2, interactive: false }]) {
    const h = tapHarness(options);
    h.open();
    assert.ok(!h.shown());
  }
});

test('a tap that expands a camera hides the grid hint', () => {
  const h = tapHarness({ cameras: 2 });
  h.open();
  h.tap('cam1');
  h.advance(350);
  assert.ok(!h.shown());
  assert.deepEqual(h.calls, ['cameraFocus cam1']);
});

test('a lone tap on an expanded camera shows the hint for 3 seconds', () => {
  const h = tapHarness({ cameras: 2, focused: 'cam1' });
  h.tap('cam1');
  h.advance(350);
  assert.ok(h.shown());
  h.advance(3000);
  assert.ok(!h.shown());
  assert.deepEqual(h.calls, []);
});

test('going back to the grid shows the hint for 2 seconds', () => {
  const h = tapHarness({ cameras: 2, focused: 'cam1' });
  h.doubleTap('cam1');
  assert.ok(h.shown());
  assert.deepEqual(h.calls, ['cameraFocus ']);
  h.advance(2000);
  assert.ok(!h.shown());
  // Back, the edge swipe and Home Assistant reach the page through the
  // app, which also echoes the page's own changes back unchanged.
  vm.runInContext("setFocus('cam0', false)", h.context);
  vm.runInContext('setFocus(null, false)', h.context);
  assert.ok(h.shown());
  h.advance(2000);
  vm.runInContext('setFocus(null, false)', h.context);
  assert.ok(!h.shown(), 'an echo of the same focus shows nothing');
});

test('no hint on a zoomed picture, where a double tap resets the zoom', () => {
  for (const options of [{ scale: 2 }, { cameras: 2, focused: 'cam1', scale: 2 }]) {
    const h = tapHarness(options);
    h.tap(options.focused || 'cam0');
    h.advance(5000);
    assert.ok(!h.shown());
  }
});

test('the page shows the grid hint once it has laid out', () => {
  assert.match(source, /\napplyLayout\(\);\nsyncPeers\(\);\ngridHint\(\);\n$/);
});
