import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The remote admin's color picker took a color only from its sliders and
// swatches. A click on the preview now turns its values into a text field
// that takes a hex or RGB color (issue #1816).
const source = readFileSync(new URL('../remote-ui/static/widgets.js', import.meta.url), 'utf8');
const color = source
  .slice(source.indexOf('/* ---- Color ---- */'), source.indexOf('/* ---- Copyable value ---- */'))
  .replace(/^export /gm, '');

class Element {
  constructor(tag) {
    this.tag = tag; this.children = []; this.listeners = {}; this.style = { setProperty() {} };
    this.text = '';
    const names = new Set();
    this.classList = {
      add: (n) => names.add(n), remove: (n) => names.delete(n), contains: (n) => names.has(n),
    };
  }
  // Setting the text removes the children, as in a browser, and a field
  // removed while it has the focus is blurred.
  set textContent(value) {
    const gone = this.children;
    this.children = [];
    this.text = String(value);
    for (const child of gone) if (child.focused) { child.focused = false; child.fire('blur'); }
  }
  get textContent() { return this.text; }
  append(...nodes) { this.children.push(...nodes); }
  appendChild(node) { this.children.push(node); }
  setAttribute() {}
  remove() {}
  focus() { this.focused = true; }
  select() { this.selected = true; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name, event = {}) {
    const e = { type: name, prevented: false, preventDefault() { this.prevented = true; }, stopPropagation() {}, ...event };
    (this.listeners[name] || []).forEach((fn) => fn(e));
    return e;
  }
}

function context(extra = {}) {
  return vm.createContext({
    document: { createElement: (tag) => new Element(tag) },
    t: (key) => key,
    paintRange: () => {},
    ...extra,
  });
}

const parse = (() => {
  const ctx = context();
  vm.runInContext(`${color}\nglobalThis.parseColorEntry = parseColorEntry;`, ctx);
  return (text) => {
    const typed = ctx.parseColorEntry(text);
    return typed && [...typed.rgb, typed.opacity];
  };
})();

// Opens the picker on `rgb`. `alpha` gives it an Opacity slider.
async function open({ rgb = '0,0,0', alpha = null } = {}) {
  const shell = { back: new Element('div'), body: new Element('div'), foot: new Element('div') };
  let closed = false;
  shell.back.remove = () => { closed = true; };
  const ctx = context({
    modalShell: () => shell,
    cmd: async (name) => (name === 'colorRecents' ? { ok: true, data: [] } : { ok: true }),
  });
  vm.runInContext(`${color}\nglobalThis.pickColor = pickColor;`, ctx);
  const picked = ctx.pickColor({ title: 'Card background', rgb, alpha });
  await new Promise((resolve) => setImmediate(resolve));
  const preview = shell.body.children.find((n) => n.className === 'color-preview');
  const save = shell.foot.children.find((n) => n.textContent === 'commonSave');
  const field = () => preview.children.find((n) => n.className === 'color-entry');
  return {
    picked,
    preview,
    field,
    closed: () => closed,
    // Clicks the preview and types `text` into the field it shows.
    type(text) {
      if (!field()) preview.fire('click');
      field().value = text;
      field().fire('input');
    },
    key: (key) => field().fire('keydown', { key }),
    // A press on Save: the field loses its focus first unless Save kept it.
    save() {
      const input = field();
      if (input && !save.fire('mousedown').prevented) { input.focused = false; input.fire('blur'); }
      save.fire('click');
    },
    presets: () => shell.body.children.find((n) => n.className === 'color-presets').children,
  };
}

test('a typed color reads as hex or as RGB values', () => {
  assert.deepEqual(parse('#FFB347'), [255, 179, 71, null]);
  assert.deepEqual(parse('ffb347'), [255, 179, 71, null]);
  assert.deepEqual(parse(' #FB3 '), [255, 187, 51, null]);
  assert.deepEqual(parse('255, 179, 71'), [255, 179, 71, null]);
  assert.deepEqual(parse('255 179 71'), [255, 179, 71, null]);
  assert.deepEqual(parse('rgb(255,179,71)'), [255, 179, 71, null]);
  assert.deepEqual(parse('RGB(255 179 71)'), [255, 179, 71, null]);
});

test('a typed color can carry its opacity', () => {
  assert.deepEqual(parse('#FFB34780'), [255, 179, 71, 50]);
  assert.deepEqual(parse('#FB38'), [255, 187, 51, 53]);
  assert.deepEqual(parse('rgba(30, 136, 229, 0.4)'), [30, 136, 229, 40]);
  assert.deepEqual(parse('rgba(30, 136, 229, .4)'), [30, 136, 229, 40]);
  assert.deepEqual(parse('rgb(30 136 229 / 40%)'), [30, 136, 229, 40]);
  assert.deepEqual(parse('30, 136, 229, 40%'), [30, 136, 229, 40]);
  assert.deepEqual(parse('30, 136, 229 · 40%'), [30, 136, 229, 40]);
  assert.deepEqual(parse('30, 136, 229, 1'), [30, 136, 229, 100]);
  assert.deepEqual(parse('30, 136, 229, 0'), [30, 136, 229, 0]);
});

test('text that is not a color is refused', () => {
  for (const text of ['', '#', '#FFB34', '#GGB347', 'FFB3470', '256, 0, 0', '-1, 0, 0',
    '1.5, 0, 0', '255, 179', '1, 2, 3, 4, 5', 'red', 'rgb(255, 179, 71',
    '255, 179, 71, 128', '255, 179, 71, 101%', '255, 179, 71, half']) {
    assert.equal(parse(text), null, text);
  }
});

test('a click on the preview shows its values in a text field, selected', async () => {
  const picker = await open({ rgb: '30,136,229', alpha: 102 });
  assert.equal(picker.preview.textContent, '30, 136, 229 · 40%');
  picker.preview.fire('click');
  assert.equal(picker.field().value, '30, 136, 229, 40%');
  assert.ok(picker.field().focused);
  assert.ok(picker.field().selected);
  // A second click leaves the field as it is.
  picker.field().value = '#fff';
  picker.preview.fire('click');
  assert.equal(picker.field().value, '#fff');
});

test('Enter takes the typed color', async () => {
  const picker = await open();
  picker.type('#FFB347');
  assert.ok(picker.key('Enter').prevented);
  assert.equal(picker.field(), undefined);
  assert.equal(picker.preview.textContent, '255, 179, 71');
  picker.save();
  assert.equal(await picker.picked, '255,179,71');
});

test('a typed opacity is taken by a picker that has one', async () => {
  const picker = await open({ alpha: 255 });
  picker.type('rgba(30, 136, 229, 0.4)');
  picker.key('Enter');
  assert.equal(picker.preview.textContent, '30, 136, 229 · 40%');
  picker.save();
  assert.equal(await picker.picked, '30,136,229,102');
});

test('a typed opacity is left out by a picker that has none', async () => {
  const picker = await open();
  picker.type('#1E88E566');
  picker.key('Enter');
  assert.equal(picker.preview.textContent, '30, 136, 229');
  picker.save();
  assert.equal(await picker.picked, '30,136,229');
});

test('a color typed with no opacity leaves the opacity alone', async () => {
  const picker = await open({ rgb: '0,0,0', alpha: 102 });
  picker.type('#FFB347');
  picker.key('Enter');
  assert.equal(picker.preview.textContent, '255, 179, 71 · 40%');
});

test('Save takes what is in the field', async () => {
  const picker = await open();
  picker.type('255, 179, 71');
  picker.save();
  assert.equal(await picker.picked, '255,179,71');
});

test('text that is not a color stays in the field, marked, and Save waits', async () => {
  const picker = await open();
  picker.type('#FFB34');
  picker.key('Enter');
  assert.ok(picker.field().classList.contains('error'));
  assert.equal(picker.field().value, '#FFB34');
  picker.save();
  assert.equal(picker.closed(), false);
  assert.ok(picker.field().classList.contains('error'));
  // Typing clears the mark.
  picker.type('#FFB347');
  assert.equal(picker.field().classList.contains('error'), false);
  picker.save();
  assert.equal(await picker.picked, '255,179,71');
});

test('a click elsewhere takes a typed color and drops other text', async () => {
  const picker = await open();
  picker.type('#FFB347');
  picker.field().fire('blur');
  assert.equal(picker.field(), undefined);
  assert.equal(picker.preview.textContent, '255, 179, 71');
  picker.type('nothing');
  picker.field().fire('blur');
  assert.equal(picker.field(), undefined);
  assert.equal(picker.preview.textContent, '255, 179, 71');
});

test('Escape drops what was typed', async () => {
  const picker = await open({ rgb: '10,20,30' });
  picker.type('#FFB347');
  picker.key('Escape');
  assert.equal(picker.field(), undefined);
  assert.equal(picker.preview.textContent, '10, 20, 30');
  picker.save();
  assert.equal(await picker.picked, '10,20,30');
});
