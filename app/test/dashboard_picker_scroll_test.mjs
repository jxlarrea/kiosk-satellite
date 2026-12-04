import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// Ticking a view in the several picker (Views to rotate) redraws the
// picker. The views pane, the search results and the narrow list must stay
// where they were scrolled, or a long list of views jumps back to the top
// on every pick (issue #1694). Another dashboard still opens at the top.
const raw = readFileSync(new URL('../remote-ui/static/dashboard_picker.js', import.meta.url), 'utf8');
const KS_NATIVE_ICON = raw.match(/const KS_NATIVE_ICON = '([^']+)'/)[1];
const source = raw
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

class Element {
  constructor(tag) {
    this.tag = tag;
    this.children = [];
    this.className = '';
    this.style = {};
    this.listeners = {};
    this.scrollTop = 0;
    this.textContent = '';
    const self = this;
    this.classList = {
      add(c) { if (!self.classes().includes(c)) self.className = `${self.className} ${c}`.trim(); },
      remove(c) { self.className = self.classes().filter((x) => x !== c).join(' '); },
      toggle(c, on) { if (on ?? !self.classes().includes(c)) this.add(c); else this.remove(c); },
      contains(c) { return self.classes().includes(c); },
    };
  }
  classes() { return this.className.split(' ').filter(Boolean); }
  append(...nodes) { nodes.forEach((n) => this.appendChild(n)); }
  appendChild(node) {
    if (typeof node === 'string') node = Object.assign(new Element('#text'), { textContent: node });
    this.children.push(node);
    return node;
  }
  replaceChildren(...nodes) { this.children = []; this.append(...nodes); }
  remove() {}
  setAttribute(name, value) { if (name === 'd') this.d = value; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  click() { (this.listeners.click || []).forEach((fn) => fn({ target: this })); }
  get isConnected() { return true; }
  querySelectorAll(sel) {
    const cls = sel.slice(1);
    const out = [];
    const walk = (n) => n.children.forEach((c) => { if (c.classList.contains(cls)) out.push(c); walk(c); });
    walk(this);
    return out;
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
}

const views = Array.from({ length: 54 }, (_, i) => ({ route: `page${i}`, title: `Page ${i}` }));

const HOME_AND_CAMS = [{ url_path: 'home', title: 'Home' }, { url_path: 'cams', title: 'Cameras' }];

async function open({ wide = true, dashboards = HOME_AND_CAMS, native = false } = {}) {
  let resized = null;
  const root = { picker: null };
  const context = vm.createContext({
    document: { createElement: (tag) => new Element(tag), createElementNS: (_, tag) => new Element(tag) },
    ResizeObserver: class { constructor(fn) { resized = fn; } observe() {} disconnect() {} },
    haText: (text) => text,
    t: (_, args) => `${args.count}`,
    api: () => null,
    state: { settings: [] },
    cmd: async (name) => (name === 'haListDashboards'
      ? { ok: true, data: dashboards }
      : { ok: true, data: views }),
    modalShell: () => null,
    queueEdgeFades: () => {},
  });
  vm.runInContext(`${source}\nglobalThis.loadDashboards = loadDashboards;\nglobalThis.buildPicker = buildPicker;`, context);
  await context.loadDashboards();
  root.picker = context.buildPicker({ title: 'Views to rotate', mode: 'several', refresh: false,
    native });
  if (!wide) {
    root.picker.root.clientWidth = 400;
    resized();
  }
  return root.picker;
}

const content = (picker) => picker.root.querySelector('.dp-content');
const count = (picker) => picker.root.querySelector('.dp-count').textContent;

test('a pick keeps the views pane where it was scrolled', async () => {
  const picker = await open();
  content(picker).querySelector('.dp-dashes').scrollTop = 80;
  content(picker).querySelector('.dp-views').scrollTop = 1500;
  content(picker).querySelectorAll('.dp-tile')[40].click();
  assert.equal(count(picker), '1');
  assert.equal(content(picker).querySelector('.dp-views').scrollTop, 1500);
  assert.equal(content(picker).querySelector('.dp-dashes').scrollTop, 80);
  assert.ok(content(picker).querySelectorAll('.dp-tile')[40].classList.contains('picked'));

  content(picker).querySelectorAll('.dp-tile')[40].click();
  assert.equal(count(picker), '0');
  assert.equal(content(picker).querySelector('.dp-views').scrollTop, 1500);
});

test('another dashboard opens at the top', async () => {
  const picker = await open();
  content(picker).querySelector('.dp-views').scrollTop = 1500;
  content(picker).querySelectorAll('.dp-dash')[1].click();
  assert.equal(content(picker).querySelector('.dp-views').scrollTop, 0);
});

test('a pick keeps the search results where they were scrolled', async () => {
  const picker = await open();
  const search = picker.root.querySelector('.dp-search');
  search.value = 'page';
  search.listeners.input.forEach((fn) => fn());
  content(picker).querySelector('.dp-list').scrollTop = 3000;
  content(picker).querySelectorAll('.dp-row')[70].click();
  assert.equal(count(picker), '1');
  assert.equal(content(picker).querySelector('.dp-list').scrollTop, 3000);
});

test('a pick keeps a narrow list of views where it was scrolled', async () => {
  const picker = await open({ wide: false });
  content(picker).querySelectorAll('.dp-dash')[0].click();
  content(picker).querySelector('.dp-list').scrollTop = 900;
  content(picker).querySelectorAll('.dp-row')[30].click();
  assert.equal(count(picker), '1');
  assert.equal(content(picker).querySelector('.dp-list').scrollTop, 900);
});

// The dashboards list under headings, native dashboards first, and a native
// dashboard's ks:// link prints with no leading slash.
const MIXED = [
  { url_path: 'ks://dashboard/office', title: 'Office', native: true, icon_path: 'M1' },
  { url_path: 'ks://dashboard/hall', title: 'Hall', native: true },
  { url_path: 'home', title: 'Home' },
  { url_path: 'music', title: 'Music', app: true },
  { url_path: 'energy', title: 'Energy', builtIn: true },
  { url_path: 'local', title: 'Custom Pages', custom: true },
];
const texts = (node) => [node.textContent, ...node.children.flatMap(texts)].filter(Boolean);

for (const wide of [true, false]) {
  test(`the dashboards sit under headings, native first (${wide ? 'wide' : 'narrow'})`, async () => {
    const picker = await open({ wide, dashboards: MIXED, native: true });
    const heads = content(picker).querySelectorAll('.dp-subhead').map((h) => h.textContent);
    assert.deepEqual(heads, ['Native dashboards', 'HA dashboards', 'Ingress pages',
      'HA Pages', 'Custom Pages']);
    const rows = content(picker).querySelectorAll('.dp-dash');
    assert.ok(texts(rows[0]).includes('Office'));
    // A native dashboard shows its own icon. Without one it gets the Kiosk
    // Satellite glyph, drawn like every other icon.
    const paths = (row) => row.children[0].children[0].children.map((c) => c.d);
    assert.deepEqual(paths(rows[0]), ['M1']);
    assert.deepEqual(paths(rows[1]), [KS_NATIVE_ICON]);
    if (!wide) rows[0].click();
    // Office's view has no icon, so it takes the dashboard's, not a letter.
    const square = content(picker).querySelector(wide ? '.dp-views' : '.dp-list').querySelector('.dp-square');
    assert.equal(square.children[0].children[0].d, 'M1');
    const all = texts(picker.root);
    assert.ok(all.includes('ks://dashboard/office'));
    assert.ok(!all.includes('/ks://dashboard/office'));
  });
}

test('a picker that takes no native dashboards leaves them out', async () => {
  const picker = await open({ dashboards: MIXED });
  const heads = content(picker).querySelectorAll('.dp-subhead').map((h) => h.textContent);
  assert.equal(heads[0], 'HA dashboards');
});
