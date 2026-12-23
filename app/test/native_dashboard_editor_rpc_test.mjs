import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../remote-ui/static/native_dashboard_editor.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

class ClassList {
  constructor(owner) { this.owner = owner; this.set = new Set(); }
  sync(cls) { this.set = new Set(String(cls || '').split(/\s+/).filter(Boolean)); }
  flush() { this.owner._cls = [...this.set].join(' '); }
  add(...names) { names.forEach((n) => this.set.add(n)); this.flush(); }
  remove(...names) { names.forEach((n) => this.set.delete(n)); this.flush(); }
  toggle(name, force) {
    const on = force === undefined ? !this.set.has(name) : !!force;
    if (on) this.set.add(name); else this.set.delete(name);
    this.flush();
    return on;
  }
  contains(name) { return this.set.has(name); }
}

class Element {
  constructor(tag, doc) {
    this.tag = tag;
    this.doc = doc;
    this.parent = null;
    this.children = [];
    this.listeners = {};
    this.style = {};
    this.dataset = {};
    this._cls = '';
    this.classList = new ClassList(this);
    this.textContent = '';
    this.value = '';
    this.options = [];
  }
  get className() { return this._cls; }
  set className(v) { this._cls = String(v || ''); this.classList.sync(this._cls); }
  append(...nodes) { nodes.forEach((n) => this.appendChild(n)); }
  appendChild(node) {
    if (typeof node === 'string') return node;
    if (node.parent) node.parent.children = node.parent.children.filter((c) => c !== node);
    node.parent = this;
    this.children.push(node);
    if (this.tag === 'select' && node.tag === 'option') this.options.push(node);
    return node;
  }
  replaceChildren(...nodes) {
    this.children.forEach((c) => { if (c && typeof c === 'object') c.parent = null; });
    this.children = [];
    this.options = [];
    this.append(...nodes);
  }
  remove() {
    if (this.parent) this.parent.children = this.parent.children.filter((c) => c !== this);
    this.parent = null;
  }
  contains(other) {
    for (let cur = other; cur; cur = cur.parent) if (cur === this) return true;
    return false;
  }
  setAttribute() {}
  getBoundingClientRect() { return { left: 0, top: 0, right: 800, bottom: 600, width: 800, height: 600 }; }
  get clientWidth() { return 1000; }
  querySelector() { return null; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  removeEventListener(name, fn) {
    this.listeners[name] = (this.listeners[name] || []).filter((f) => f !== fn);
  }
  fire(name, event = {}) {
    (this.listeners[name] || []).forEach((fn) => fn({
      type: name,
      target: this,
      button: 0,
      preventDefault() {},
      stopPropagation() {},
      ...event,
    }));
  }
  scrollIntoView() {}
}

function walk(node, out = []) {
  out.push(node);
  for (const child of node.children || []) if (child && typeof child === 'object') walk(child, out);
  return out;
}

function makePreview(rev, count = 2, tag = rev) {
  return {
    image: `img-${tag}`,
    format: 'jpeg',
    width: 1280,
    height: 800,
    ratio: 1,
    uiScale: 1,
    rev,
    failures: [],
    view: 'main',
    views: [{ path: 'main', title: 'Main' }],
    cards: Array.from({ length: count }, (_, i) => ({
      type: 'tile', view: 0, section: 0, card: i, x: 24, y: 24 + i * 64, w: 300, h: 56,
    })),
    addCard: [{ section: 0, x: 24, y: 200, w: 300, h: 56 }],
    sections: [{ section: 0, x: 16, y: 16, w: 316, h: 256, tab: { x: 260, y: 0, w: 56, h: 32 } }],
    addSection: [{ column: 0, x: 16, y: 280, w: 316, h: 56 }],
    gaps: [],
    docks: [],
    folded: [],
    sectionColumns: [0],
    columnCount: 1,
    shares: [1],
    usable: 1232,
  };
}

function setup() {
  const calls = [];
  const timers = new Map();
  let timerId = 0;
  let watchCallback = null;
  let panelOpts = null;
  let refreshes = 0;
  // Set by a test to hold the answer to a setting back.
  let hold = null;
  let revNum = 1;
  let doc = {
    id: 'home',
    path: 'home',
    title: 'Home',
    views: [{
      path: 'main',
      title: 'Main',
      sections: [{
        cards: [
          { type: 'tile', entity: 'light.a' },
          { type: 'tile', entity: 'light.b' },
        ],
      }],
    }],
  };

  const document = { activeElement: null };
  document.createElement = (tag) => new Element(tag, document);
  document.createElementNS = (_, tag) => new Element(tag, document);
  document.body = new Element('body', document);
  document.querySelector = () => null;
  document.addEventListener = () => {};
  document.removeEventListener = () => {};

  const winListeners = {};
  const window = {
    innerWidth: 1440,
    innerHeight: 900,
    devicePixelRatio: 1,
    addEventListener(name, fn) { (winListeners[name] ||= []).push(fn); },
    removeEventListener(name, fn) {
      winListeners[name] = (winListeners[name] || []).filter((f) => f !== fn);
    },
    fire(name, ev = {}) {
      (winListeners[name] || []).forEach((fn) => fn({ preventDefault() {}, stopPropagation() {}, ...ev }));
    },
  };

  class FakeImage {
    constructor() { this.src = ''; }
    async decode() {}
  }

  const context = vm.createContext({
    document,
    window,
    Image: FakeImage,
    ResizeObserver: class { observe() {} disconnect() {} },
    HTMLInputElement: class {},
    HTMLSelectElement: class {},
    HTMLTextAreaElement: class {},
    history: { state: null, pushState(st) { this.state = st; }, back() {} },
    location: { href: 'http://kiosk.local/' },
    setTimeout: (fn) => { const id = ++timerId; timers.set(id, fn); return id; },
    clearTimeout: (id) => timers.delete(id),
    haText: (s) => s,
    t: (k) => k,
    showToast: () => {},
    messageBox: async () => null,
    modalShell: () => ({ card: new Element('div', document), head: new Element('div', document), body: new Element('div', document), foot: new Element('div', document), back: new Element('div', document), close() {} }),
    settingsPanel: (opts) => {
      panelOpts = opts;
      return { root: new Element('aside', document), refresh: async () => { refreshes++; }, flush: () => Promise.resolve() };
    },
    codePanel: () => ({ root: new Element('aside', document), refresh: () => {}, flush: () => Promise.resolve(), leave: async () => true }),
    iconPaths: async () => [],
    watchUpdates: (_topics, fn) => { watchCallback = fn; return () => {}; },
    cmd: async (name, params) => {
      calls.push([name, JSON.parse(JSON.stringify(params || {}))]);
      if (name === 'dashboardGet') {
        return { ok: true, data: JSON.parse(JSON.stringify(doc)) };
      }
      if (name === 'dashboardPreview') {
        return { ok: true, data: makePreview(`rev-${revNum}`, doc.views[0].sections[0].cards.length) };
      }
      if (name === 'dashboardEdit') {
        revNum++;
        if (params.op === 'card.duplicate') {
          doc.views[0].sections[0].cards.push({ type: 'tile', entity: 'light.b' });
        } else if (params.op === 'doc') {
          doc = JSON.parse(JSON.stringify(params.doc));
        }
        const rev = `rev-${revNum}`;
        return {
          ok: true,
          data: {
            rev,
            doc: JSON.parse(JSON.stringify(doc)),
            ...(params.op === 'card.duplicate' ? { at: { view: 0, section: 0, card: 2 } } : {}),
            ...(params.preview ? { preview: makePreview(rev, doc.views[0].sections[0].cards.length) } : {}),
          },
        };
      }
      if (name === 'dashboardSetting') {
        await hold;
        if (params.rev !== `rev-${revNum}`) return { ok: false, error: `stale rev, now rev-${revNum}` };
        revNum++;
        doc.views[0].sections[0].cards[0].name = params.value;
        return {
          ok: true,
          data: {
            rev: `rev-${revNum}`,
            doc: JSON.parse(JSON.stringify(doc)),
            groups: [],
          },
        };
      }
      if (name === 'dashboardRev') {
        return { ok: true, data: { rev: `rev-${revNum}` } };
      }
      return { ok: true, data: {} };
    },
  });

  vm.runInContext(`${source}\nglobalThis.openDashboardEditor = openDashboardEditor;`, context);

  return {
    open: () => context.openDashboardEditor({ id: 'home', title: 'Home' }),
    calls,
    document,
    window,
    timers,
    getPanel: () => panelOpts,
    refreshes: () => refreshes,
    hold: (promise) => { hold = promise; },
    pushUpdate: (results) => watchCallback?.(results),
    setForeignChange: () => {
      revNum++;
      doc.views[0].sections[0].cards[0].name = 'From kiosk';
      return `rev-${revNum}`;
    },
  };
}

const flush = async () => {
  for (let i = 0; i < 6; i++) await new Promise((r) => setImmediate(r));
};

test('canvas edits and undo fetch the preview inline in one command', async () => {
  const env = setup();
  await env.open();
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardGet', 'dashboardPreview']);
  env.calls.length = 0;

  // Pick the first card and press Duplicate on its toolbar.
  const cards = walk(env.document.body).filter((n) => n.className.startsWith('nde-card'));
  assert.equal(cards.length, 2);
  cards[1].fire('click');
  const dup = walk(env.document.body).find((n) => n.title === 'fleetDuplicate');
  assert.ok(dup);
  dup.fire('click');
  await flush();

  // Only dashboardEdit ran, carrying preview inline; no separate dashboardPreview call.
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardEdit']);
  assert.ok(env.calls[0][1].preview);
  const img = walk(env.document.body).find((n) => n.className === 'nde-img');
  assert.equal(img.src, 'data:image/jpeg;base64,img-rev-2');

  // Undo also requests its preview inline in one round-trip.
  env.calls.length = 0;
  env.window.fire('keydown', { key: 'z', ctrlKey: true, target: env.document.body });
  await flush();
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardEdit']);
  assert.equal(env.calls[0][1].op, 'doc');
  assert.ok(env.calls[0][1].preview);
  assert.equal(img.src, 'data:image/jpeg;base64,img-rev-3');
});

test('panel setting changes render immediately and own save pushes skip dashboardRev', async () => {
  const env = setup();
  await env.open();
  const cards = walk(env.document.body).filter((n) => n.className.startsWith('nde-card'));
  cards[0].fire('dblclick');
  const panel = env.getPanel();
  assert.ok(panel);
  env.calls.length = 0;

  // Changing a setting starts dashboardPreview right away with no 120 ms timer wait.
  await panel.change({ id: 'name', merge: false }, 'Kitchen');
  await flush();
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardSetting', 'dashboardPreview']);

  // Live update carrying this page's own revision makes zero RPCs.
  env.calls.length = 0;
  await env.pushUpdate({ revs: { home: 'rev-2' } });
  await flush();
  assert.deepEqual(env.calls, []);

  // Live update carrying a foreign revision skips dashboardRev and pulls the new picture.
  const foreignRev = env.setForeignChange();
  await env.pushUpdate({ revs: { home: foreignRev } });
  await flush();
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardPreview', 'dashboardGet']);
});

test('a setting refused because the dashboard changed elsewhere is read again', async () => {
  const env = setup();
  await env.open();
  walk(env.document.body).filter((n) => n.className.startsWith('nde-card'))[0].fire('dblclick');
  const panel = env.getPanel();
  env.setForeignChange();
  const before = env.refreshes();
  assert.equal(await panel.change({ id: 'name' }, 'Kitchen'), null);
  assert.equal(env.refreshes(), before + 1);
  // The next one is made on the copy just read.
  assert.ok(await panel.change({ id: 'name' }, 'Kitchen'));
});

test('an edit waits for the setting before it', async () => {
  const env = setup();
  await env.open();
  const cards = walk(env.document.body).filter((n) => n.className.startsWith('nde-card'));
  cards[0].fire('dblclick');
  cards[0].fire('click');
  const duplicate = walk(env.document.body).find((n) => n.title === 'fleetDuplicate');
  env.calls.length = 0;
  let answer;
  env.hold(new Promise((resolve) => { answer = resolve; }));
  const saved = env.getPanel().change({ id: 'name' }, 'Kitchen');
  duplicate.fire('click');
  await flush();
  assert.deepEqual(env.calls.map(([n]) => n), ['dashboardSetting']);
  answer();
  await saved;
  await flush();
  const edit = env.calls.find(([n]) => n === 'dashboardEdit');
  assert.equal(edit[1].rev, 'rev-2');
});
