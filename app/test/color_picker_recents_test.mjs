import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The remote admin's color picker. Its recent colors dropped the opacity a
// color was saved with, so a see-through color came back fully opaque
// (issue #1786).
const source = readFileSync(new URL('../remote-ui/static/widgets.js', import.meta.url), 'utf8');
const color = source
  .slice(source.indexOf('/* ---- Color ---- */'), source.indexOf('/* ---- Copyable value ---- */'))
  .replace(/^export /gm, '');

class Element {
  constructor(tag) {
    this.tag = tag; this.children = []; this.listeners = {}; this.style = { setProperty() {} };
  }
  append(...nodes) { this.children.push(...nodes); }
  appendChild(node) { this.children.push(node); }
  setAttribute() {}
  remove() {}
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name) { (this.listeners[name] || []).forEach((fn) => fn({ type: name })); }
}

function all(node, out = []) {
  out.push(node);
  for (const child of node.children) all(child, out);
  return out;
}

// Opens the picker on `rgb` with the kiosk holding `recent`. `alpha` gives
// it an Opacity slider.
async function open({ recent, rgb = '0,0,0', alpha = null }) {
  const shell = { back: new Element('div'), body: new Element('div'), foot: new Element('div') };
  const sent = [];
  const context = vm.createContext({
    document: { createElement: (tag) => new Element(tag) },
    modalShell: () => shell,
    t: (key) => key,
    paintRange: () => {},
    cmd: async (name, args) => {
      sent.push([name, args]);
      return name === 'colorRecents' ? { ok: true, data: recent } : { ok: true };
    },
  });
  vm.runInContext(`${color}\nglobalThis.pickColor = pickColor;`, context);
  const picked = context.pickColor({ title: 'Card background', rgb, alpha });
  // The recent colors arrive after the dialog opens.
  await new Promise((resolve) => setImmediate(resolve));
  const nodes = () => all(shell.body);
  return {
    picked,
    sent,
    preview: () => nodes().find((n) => n.className === 'color-preview'),
    recents: () => {
      const rows = shell.body.children.filter((n) => n.className === 'color-presets');
      return rows.length > 1 ? rows[1].children : [];
    },
    save: () => shell.foot.children.find((n) => n.textContent === 'commonSave').fire('click'),
  };
}

test('a see-through recent color shows over a checkerboard with its opacity', async () => {
  const picker = await open({ recent: ['30,136,229,102', '255,0,0'], alpha: 255 });
  const [blue, red] = picker.recents();
  assert.equal(blue.title, '30, 136, 229 · 40%');
  assert.match(blue.style.background, /rgba\(30, 136, 229, 0\.4\)/);
  assert.match(blue.style.background, /repeating-conic-gradient/);
  assert.equal(red.title, '255, 0, 0');
  assert.equal(red.style.background, 'rgb(255, 0, 0)');
});

test('a recent color sets the opacity it was saved with', async () => {
  const picker = await open({ recent: ['30,136,229,102', '255,0,0'], alpha: 255 });
  const [blue, red] = picker.recents();
  blue.fire('click');
  assert.equal(picker.preview().textContent, '30, 136, 229 · 40%');
  // An opaque one sets it back to 100.
  red.fire('click');
  assert.equal(picker.preview().textContent, '255, 0, 0');
  blue.fire('click');
  picker.save();
  assert.equal(await picker.picked, '30,136,229,102');
});

test('a see-through color saved is remembered with its opacity', async () => {
  const picker = await open({ recent: [], rgb: '30,136,229', alpha: 102 });
  picker.save();
  assert.equal(await picker.picked, '30,136,229,102');
  assert.deepEqual(
    JSON.parse(JSON.stringify(picker.sent.filter(([name]) => name === 'colorRemember'))),
    [['colorRemember', { rgb: '30,136,229,102' }]],
  );
});

test('a picker with no opacity shows the recent colors opaque, each once', async () => {
  const picker = await open({ recent: ['30,136,229,102', '30,136,229', '255,0,0,0'] });
  const shown = picker.recents();
  assert.deepEqual(shown.map((b) => b.title), ['30, 136, 229', '255, 0, 0']);
  assert.equal(shown[0].style.background, 'rgb(30, 136, 229)');
  shown[0].fire('click');
  picker.save();
  assert.equal(await picker.picked, '30,136,229');
});
