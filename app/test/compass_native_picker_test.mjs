import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The Compass view picker of the remote admin. Replacing a native dashboard
// view whose dashboard was deleted started on the deleted path. That path
// is not in the list, so the list showed another dashboard and Replace
// saved the deleted one again (issue #1785).
const source = readFileSync(new URL('../remote-ui/static/compass.js', import.meta.url), 'utf8');
const start = source.indexOf('function pickView(');
const pickView = source.slice(start, source.indexOf('\n}\n', start) + 2);

class Element {
  constructor(tag) { this.tag = tag; this.children = []; this.listeners = {}; }
  append(...nodes) { this.children.push(...nodes); }
  appendChild(node) { this.children.push(node); }
  replaceChildren() { this.children = []; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name) { (this.listeners[name] || []).forEach((fn) => fn({ type: name })); }
}

function all(node, out = []) {
  out.push(node);
  for (const child of node.children) all(child, out);
  return out;
}

// Opens the picker over `layout` to replace `replacing`, with `natives` as
// the kiosk's native dashboards, loaded already or still on the way.
function open({ natives, catalog = null, layout, replacing, loaded = true }) {
  const shell = { body: new Element('div'), foot: new Element('div'), close() {} };
  let arrive = null;
  let lastField = null;
  const context = vm.createContext({
    KINDS: ['dashboard', 'native_dashboard', 'menu'],
    document: { createElement: (tag) => new Element(tag) },
    modalShell: () => shell,
    t: (_key, _args, english) => english,
    icon: () => new Element('svg'),
    kindLabel: (kind) => kind,
    holds: () => false,
    configurable: () => true,
    pathTaken: () => false,
    homePath: () => '',
    cachedDashboards: () => (loaded ? catalog : null),
    loadDashboards: () => Promise.resolve(catalog),
    dashboardField: (opts) => {
      const el = new Element('div');
      el.fieldOpts = opts;
      lastField = opts;
      return { el };
    },
    cameraList: [],
    cameraViews: () => [],
    loadCameraViews: async () => [],
    nativeList: loaded ? natives : null,
    nativeDashboards: () => context.nativeList || [],
    loadNativeDashboards: () => new Promise((resolve) => {
      arrive = () => { context.nativeList = natives; resolve(natives); };
    }),
    nativeTaken: (l, path, old) => [l.center, ...l.up, ...l.right, ...l.down, ...l.left]
      .some((v) => v.kind === 'native_dashboard' && v.path === path
        && !(old && old.kind === 'native_dashboard' && old.path === v.path)),
  });
  vm.runInContext(`${pickView}\nglobalThis.pickView = pickView;`, context);
  const picked = context.pickView({ title: 'Change the center view', confirm: 'Replace', layout, replacing });
  return {
    picked,
    arrive: () => arrive(),
    choose: (val) => lastField?.onPick(val),
    replace: () => shell.foot.children.find((b) => b.className === 'btn-primary').fire('click'),
    shown: () => all(shell.body).filter((n) => n.fieldOpts).map((n) => n.fieldOpts.value),
  };
}

const gone = { kind: 'native_dashboard', path: 'testing', id: '' };
const layoutWith = (center) => ({ center, up: [], right: [], down: [], left: [{ kind: 'menu', path: '', id: '' }] });
const stockPot = [{ path: 'stock-pot', title: 'Stock Pot Native' }];

test('replacing a deleted native dashboard starts on one the kiosk has', async () => {
  const picker = open({ natives: stockPot, layout: layoutWith(gone), replacing: gone });
  assert.deepEqual(picker.shown(), ['ks://dashboard/stock-pot']);
  picker.replace();
  assert.deepEqual({ ...(await picker.picked) }, { kind: 'native_dashboard', path: 'stock-pot', id: '' });
});

test('a deleted one gives way once the dashboards arrive', async () => {
  const picker = open({ natives: stockPot, layout: layoutWith(gone), replacing: gone, loaded: false });
  picker.arrive();
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(picker.shown(), ['ks://dashboard/stock-pot']);
  picker.replace();
  assert.equal((await picker.picked).path, 'stock-pot');
});

test('a native dashboard the kiosk still has stays picked and picking a view stores dashboard/view', async () => {
  const kept = { kind: 'native_dashboard', path: 'office', id: '' };
  const natives = [{ path: 'home', title: 'Home' }, { path: 'office', title: 'Office' }];
  for (const loaded of [true, false]) {
    const picker = open({ natives, layout: layoutWith(kept), replacing: kept, loaded });
    if (!loaded) {
      picker.arrive();
      await new Promise((resolve) => setImmediate(resolve));
    }
    assert.deepEqual(picker.shown(), ['ks://dashboard/office']);
    picker.choose('ks://dashboard/office/kitchen');
    assert.deepEqual(picker.shown(), ['ks://dashboard/office/kitchen']);
    picker.replace();
    assert.equal((await picker.picked).path, 'office/kitchen');
  }
});

test('compassLayoutRow loads plugin views on mount so placed tiles show titles without unset', async () => {
  const rowStart = source.indexOf('export function compassLayoutRow(');
  const rowBody = source
    .slice(rowStart, source.indexOf('\n}\n\n// ── Picking a view', rowStart) + 2)
    .replace('export function ', 'function ');
  let viewsLoaded = false;
  const list = [
    { id: 'hello-world/hello-board', title: 'Hello Board', label: 'Hello Board', enabled: true },
    { id: 'hello-world/hello-canvas', title: 'Hello Canvas', label: 'Hello Canvas', enabled: true },
  ];
  const makeEl = (tag) => {
    const el = new Element(tag);
    el.style = { setProperty() {} };
    el.classList = {
      _set: new Set(),
      add(...c) { c.forEach((x) => this._set.add(x)); },
      contains(x) { return this._set.has(x); },
    };
    return el;
  };
  const layoutJson = JSON.stringify({
    center: { kind: 'dashboard', path: '' },
    up: [{ kind: 'plugin_view', id: 'hello-world/hello-canvas' }],
    right: [{ kind: 'plugin_view', id: 'hello-world/hello-board' }],
    down: [],
    left: [{ kind: 'menu' }],
  });
  const ctx = vm.createContext({
    SIDE_LIMIT: 2,
    document: { createElement: makeEl },
    t: (_k, _a, en) => en,
    icon: () => makeEl('span'),
    setting: () => layoutJson,
    decodeLayout: (raw) => {
      const m = JSON.parse(raw);
      return {
        center: { kind: 'dashboard', path: '', id: '' },
        up: m.up.map((v) => ({ kind: v.kind, path: '', id: v.id || '' })),
        right: m.right.map((v) => ({ kind: v.kind, path: '', id: v.id || '' })),
        down: [],
        left: [{ kind: 'menu', path: '', id: '' }],
      };
    },
    encodeLayout: (l) => JSON.stringify(l),
    viewLabel: (v) => {
      if (v.kind === 'plugin_view') {
        const p = (viewsLoaded ? list : []).find((x) => x.id === v.id);
        return p?.label || p?.title || 'Plugin view';
      }
      return v.kind;
    },
    configurable: (kind) => kind === 'plugin_view' ? (viewsLoaded && list.length > 0) : true,
    pluginViews: () => (viewsLoaded ? list : []),
    sideName: (a) => a,
    pickView: async () => null,
    cachedDashboards: () => [],
    loadDashboards: async () => [],
    loadCameraViews: async () => [],
    loadNativeDashboards: async () => [],
    loadPluginViews: async () => { viewsLoaded = true; return list; },
  });
  vm.runInContext(`${rowBody}\nglobalThis.compassLayoutRow = compassLayoutRow;`, ctx);
  const hostRow = makeEl('div');
  ctx.compassLayoutRow(hostRow, { key: 'nav.compass_layout', value: layoutJson }, async () => {});
  await new Promise((resolve) => setImmediate(resolve));

  const tiles = all(hostRow).filter((n) => n.tag === 'button' && String(n.className || '').includes('compass-tile'));
  const pluginTiles = tiles
    .map((b) => ({
      label: b.children.find((c) => c.tag === 'span' && c.textContent)?.textContent,
      unset: b.classList.contains('unset'),
    }))
    .filter((t) => t.label === 'Hello Board' || t.label === 'Hello Canvas');
  assert.deepEqual(pluginTiles, [
    { label: 'Hello Canvas', unset: false },
    { label: 'Hello Board', unset: false },
  ]);
});
