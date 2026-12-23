import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The numbers of the remote dashboard editor's settings. They only moved
// by their step buttons, one press a save, and a fast press was made on a
// value the kiosk had already replaced (issue #1789).
const source = readFileSync(new URL('../remote-ui/static/native_dashboard_settings.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

class Element {
  constructor(tag, doc) {
    this.tag = tag; this.doc = doc; this.children = []; this.listeners = {};
    this.style = {}; this.dataset = {}; this.className = ''; this.value = '';
    this.classList = { add() {}, remove() {}, toggle() {} };
  }
  append(...nodes) { this.children.push(...nodes); }
  appendChild(node) { this.children.push(node); }
  replaceChildren(...nodes) { this.children = nodes; }
  setAttribute() {}
  querySelector() { return null; }
  querySelectorAll() { return []; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name, event = {}) {
    (this.listeners[name] || []).forEach((fn) => fn({ type: name, preventDefault() {}, stopPropagation() {}, ...event }));
  }
  select() {}
  focus() { this.doc.activeElement = this; this.fire('focus'); }
  blur() { if (this.doc.activeElement === this) this.doc.activeElement = null; this.fire('blur'); }
  // The field as someone uses it.
  enter(text, key = 'Enter') { this.focus(); this.value = text; this.fire('keydown', { key }); }
}

function all(node, out = []) {
  out.push(node);
  for (const child of node.children || []) all(child, out);
  return out;
}

// The module with timers that run when told to.
function load() {
  const timers = new Map();
  let ids = 0;
  const document = { activeElement: null };
  document.createElement = (tag) => new Element(tag, document);
  document.createElementNS = (_, tag) => new Element(tag, document);
  const context = vm.createContext({
    document,
    t: (key) => key,
    CSS: { escape: (s) => s },
    setTimeout: (fn) => { timers.set(++ids, fn); return ids; },
    clearTimeout: (id) => timers.delete(id),
  });
  vm.runInContext(`${source}\nglobalThis.api = { stepper, columnsEditor, settingsPanel };`, context);
  return {
    ...context.api,
    // Runs the pauses that are up.
    tick: () => { const due = [...timers.values()]; timers.clear(); due.forEach((fn) => fn()); },
  };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));
const parts = (root) => {
  const nodes = all(root);
  return {
    field: nodes.find((n) => n.className === 'nds-step-value'),
    down: nodes.find((n) => n.title === '−'),
    up: nodes.find((n) => n.title === '+'),
  };
};

test('fast presses add up and show at once', () => {
  const { stepper } = load();
  const got = [];
  const s = stepper(58, { min: 0, max: 60, shown: '58 s' }, (v) => got.push(v));
  const { field, up, down } = parts(s.el);
  assert.equal(field.value, '58 s');
  up.fire('click');
  up.fire('click');
  assert.deepEqual(got, [59, 60]);
  assert.equal(field.value, '60 s');
  assert.equal(up.disabled, true);
  // No change past the most.
  up.fire('click');
  assert.deepEqual(got, [59, 60]);
  down.fire('click');
  assert.equal(field.value, '59 s');
  assert.equal(up.disabled, false);
});

test('a number is typed in place and held to the bounds', () => {
  const { stepper } = load();
  const got = [];
  const s = stepper(0, { min: 0, max: 60, shown: 'Off' }, (v) => got.push(v));
  const { field } = parts(s.el);
  assert.equal(field.value, 'Off');
  // The bare number while it is typed.
  field.focus();
  assert.equal(field.value, '0');
  field.enter('45');
  assert.deepEqual(got, [45]);
  assert.equal(field.value, '45');
  field.enter('999');
  assert.deepEqual(got, [45, 60]);
  assert.equal(field.value, '60');
  // Not a number: the value stays, and so does one typed twice.
  field.enter('abc');
  field.enter('2.5');
  field.enter('');
  field.enter('60');
  assert.deepEqual(got, [45, 60]);
  // Escape puts the number back and leaving the field sets what it says.
  field.enter('7', 'Escape');
  assert.deepEqual(got, [45, 60]);
  field.focus();
  field.value = '30';
  field.blur();
  assert.deepEqual(got, [45, 60, 30]);
  // The arrow keys step.
  field.enter('30', 'ArrowUp');
  assert.deepEqual(got, [45, 60, 30, 31]);
});

test('a label keeps its words around a number ahead of the saved one', () => {
  const { stepper } = load();
  const width = stepper(3, { min: 1, max: 12, shown: '3 / 12' }, () => {});
  parts(width.el).up.fire('click');
  assert.equal(parts(width.el).field.value, '4 / 12');
  // A label that does not say the number gives way to it.
  const decimals = stepper(-1, { min: -1, max: 3, shown: 'Auto' }, () => {});
  parts(decimals.el).up.fire('click');
  assert.equal(parts(decimals.el).field.value, '0');
});

test('a typed column width takes no more than its neighbor can give', () => {
  const { columnsEditor } = load();
  // Copied out of the module's own realm.
  const got = [];
  const wrap = columnsEditor([50, 50], null, (v) => got.push([...v]), () => got.push('equal'));
  const fields = all(wrap).filter((n) => n.className === 'nds-step-value');
  assert.deepEqual(fields.map((f) => f.value), ['50%', '50%']);
  fields[0].enter('99');
  assert.deepEqual(got, [[90, 10]]);
  fields[0].blur();
  assert.deepEqual(fields.map((f) => f.value), ['90%', '10%']);
  // The next press starts from there.
  all(wrap).filter((n) => n.title === '+')[1].fire('click');
  assert.deepEqual(got, [[90, 10], [89, 11]]);
});

// A panel on one Swipe card: its auto advance and a switch.
async function panel() {
  const mod = load();
  const sent = [];
  let saved = 20;
  const groups = () => [{
    key: 'general',
    title: 'General',
    rows: [
      { id: 'autoplay', kind: 'step', title: 'Auto advance', value: saved, shown: `${saved} s`, min: 0, max: 60 },
      { id: 'show_dots', kind: 'switch', title: 'Dots', value: true },
    ],
  }];
  const p = mod.settingsPanel({
    load: async () => ({ title: 'Swipe', groups: groups() }),
    // Each change waits for the test to let the kiosk answer.
    change: (row, value) => new Promise((resolve, reject) => {
      sent.push({
        row: row.id,
        value,
        answer: (ok = true) => {
          if (ok && row.id === 'autoplay') saved = value;
          resolve(ok ? { groups: groups() } : null);
        },
        // The kiosk went away before it answered.
        drop: () => reject(new Error('Device disconnected')),
      });
    }),
    onClose: () => {},
  });
  await settle();
  return { ...mod, p, sent, at: () => parts(p.root) };
}

test('fast presses reach the kiosk as one change', async () => {
  const { p, sent, at, tick } = await panel();
  at().up.fire('click');
  at().up.fire('click');
  at().up.fire('click');
  assert.equal(at().field.value, '23 s');
  assert.equal(sent.length, 0);
  tick();
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [23]);
  // Pressed on while that one is on its way: the next waits for it.
  at().up.fire('click');
  at().up.fire('click');
  tick();
  await settle();
  assert.equal(sent.length, 1);
  assert.equal(at().field.value, '25 s');
  sent[0].answer();
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [23, 25]);
  sent[1].answer();
  await settle();
  assert.equal(at().field.value, '25 s');
  assert.equal(p.root != null, true);
});

test('a held number goes before another change and when the panel closes', async () => {
  const { p, sent, at } = await panel();
  at().field.enter('45');
  assert.equal(sent.length, 0);
  // The switch waits for the number.
  const dots = all(p.root).find((n) => n.type === 'checkbox');
  dots.checked = false;
  dots.fire('change');
  await settle();
  assert.deepEqual(sent.map((c) => [c.row, c.value]), [['autoplay', 45]]);
  sent[0].answer();
  await settle();
  assert.deepEqual(sent.map((c) => [c.row, c.value]), [['autoplay', 45], ['show_dots', false]]);
  sent[1].answer();
  await settle();
  // Closing sends what is held at once.
  at().down.fire('click');
  const flushed = p.flush();
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [45, false, 44]);
  sent[2].answer();
  await flushed;
});

test('a number that did not save goes back to the saved one', async () => {
  const { sent, at, tick } = await panel();
  at().up.fire('click');
  tick();
  await settle();
  sent[0].answer(false);
  await settle();
  assert.equal(at().field.value, '20 s');
});

test('a change lost with the kiosk gone does not hold up the next', async () => {
  const { sent, at, tick } = await panel();
  at().up.fire('click');
  tick();
  await settle();
  sent[0].drop();
  await settle();
  assert.equal(at().field.value, '20 s');
  at().field.enter('33');
  tick();
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [21, 33]);
  sent[1].answer();
  await settle();
  assert.equal(at().field.value, '33 s');
});

test('quick picks go one after the other and the panel ends on the last', async () => {
  const { p, sent } = await panel();
  const dots = () => all(p.root).find((n) => n.type === 'checkbox');
  const first = dots();
  for (const on of [false, true, false]) { first.checked = on; first.fire('change'); }
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [false]);
  sent[0].answer();
  await settle();
  // Not drawn between them, so the switch does not jump back.
  assert.equal(dots(), first);
  sent[1].answer();
  await settle();
  sent[2].answer();
  await settle();
  assert.deepEqual(sent.map((c) => c.value), [false, true, false]);
  assert.notEqual(dots(), first);
});

test('a pick that was not saved goes back to the saved value', async () => {
  const { p, sent } = await panel();
  const dots = () => all(p.root).find((n) => n.type === 'checkbox');
  for (const answer of [() => sent.at(-1).answer(false), () => sent.at(-1).drop()]) {
    dots().checked = false;
    dots().fire('change');
    await settle();
    answer();
    await settle();
    assert.equal(dots().checked, true);
  }
  assert.equal(sent.length, 2);
});
