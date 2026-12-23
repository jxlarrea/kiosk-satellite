import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The gradient of a dashboard's background in the remote admin: the
// ready-made ones, the controls of a custom one and its CSS, which only the
// kiosk reads.
const source = readFileSync(new URL('../remote-ui/static/native_dashboard_settings.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

class Element {
  constructor(tag) {
    this.tag = tag; this.children = []; this.listeners = {};
    this.style = {}; this.dataset = {}; this.className = ''; this.value = '';
    this.classList = { add: (c) => { this.className += ` ${c}`; }, remove() {}, toggle() {} };
  }
  append(...nodes) { this.children.push(...nodes); }
  appendChild(node) { this.children.push(node); }
  replaceChildren(...nodes) { this.children = nodes; }
  setAttribute() {}
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name, event = {}) {
    return Promise.all((this.listeners[name] || [])
      .map((fn) => fn({ type: name, preventDefault() {}, stopPropagation() {}, ...event })));
  }
  focus() {}
}

const all = (node, out = []) => {
  if (node.hidden) return out;
  out.push(node);
  for (const child of node.children || []) all(child, out);
  return out;
};

const PRESETS = [['aurora', 'Aurora', 'radial-gradient(red, blue)'], ['slate', 'Slate', 'linear-gradient(160deg, #444c57, #1c2026)']];
// What the kiosk answers for a gradient.
function kiosk(value) {
  const preset = PRESETS.find(([id]) => id === value);
  const css = preset?.[2] ?? value.trim().replace(/;$/, '');
  const one = css.match(/^linear-gradient\((\d+)deg, ([^()]+)\)$/);
  const valid = /^(linear|radial)-gradient\(/.test(css);
  return {
    value: preset ? value : css, valid, custom: !preset, dark: true, css, presets: PRESETS,
    layers: css.split('-gradient(').length - 1,
    ...(one ? { simple: { shape: 'linear', angle: Number(one[1]), center: 'top right', colors: one[2].split(', ') } } : {}),
    start: one ? css : 'linear-gradient(160deg, #26364f, #0c121d)',
  };
}

function open(value, keep = {}, picked = null) {
  const timers = [];
  const context = vm.createContext({
    document: {
      createElement: (tag) => new Element(tag),
      createElementNS: (_, tag) => new Element(tag),
    },
    setTimeout: (fn) => timers.push(fn),
    clearTimeout: () => { timers.length = 0; },
    t: (key) => key,
    orderable: (row, handle, index, move) => { row.move = move; },
    pickColor: async () => picked,
  });
  vm.runInContext(`${source}\nglobalThis.api = { gradientField };`, context);
  const sent = [];
  let pending = null;
  const root = context.api.gradientField({
    info: kiosk(value), keep,
    check: async (g) => kiosk(g),
    change: (v) => sent.push(v),
    pend: (fn) => { pending = fn; },
  });
  const nodes = () => all(root);
  const named = (text) => nodes().find((n) => n.textContent === text);
  return {
    root, sent, keep, nodes, named,
    pending: () => pending,
    area: () => nodes().find((n) => n.tag === 'textarea'),
    tile: (name) => nodes().find((n) => n.className.startsWith('nds-gradient-tile') && n.children[1].textContent === name),
    colors: () => nodes().filter((n) => n.className.startsWith('nds-gradient-color')),
    async type(text) {
      const area = nodes().find((n) => n.tag === 'textarea');
      area.value = text;
      await area.fire('input');
      await timers.pop()();
    },
  };
}

test('a ready-made gradient is picked by name', async () => {
  const f = open('aurora');
  assert.match(f.tile('Aurora').className, /picked/);
  assert.equal(f.tile('Aurora').children[0].style.background, 'radial-gradient(red, blue)');
  // Nothing else shows until Custom.
  assert.equal(f.area(), undefined);
  await f.tile('Slate').fire('click');
  assert.deepEqual(f.sent, ['slate']);
  assert.match(f.tile('Slate').className, /picked/);
  await f.tile('Slate').fire('click');
  assert.deepEqual(f.sent, ['slate']);
});

test('Custom starts from the gradient on screen and its controls write CSS', async () => {
  const f = open('slate', {}, '255,0,0,128');
  await f.tile('calendarColorCustom').fire('click');
  assert.deepEqual(f.sent, ['linear-gradient(160deg, #444c57, #1c2026)']);
  // An angle goes on past a full turn.
  const more = f.nodes().find((n) => n.title === '+');
  for (let i = 0; i < 14; i++) await more.fire('click');
  assert.equal(f.sent.at(-1), 'linear-gradient(10deg, #444c57, #1c2026)');
  assert.equal(f.area().value, f.sent.at(-1));
  // Two colors are the least and six the most.
  assert.ok(f.colors().every((row) => row.children[3].disabled));
  const add = () => f.nodes().find((n) => n.className.includes('nds-add-btn'));
  for (let i = 0; i < 4; i++) await add().fire('click');
  assert.equal(f.colors().length, 6);
  assert.equal(add(), undefined);
  for (let i = 0; i < 4; i++) await f.colors()[5 - i].children[3].fire('click');
  assert.equal(f.sent.at(-1), 'linear-gradient(10deg, #444c57, #1c2026)');
  await f.colors()[0].children[1].fire('click');
  assert.equal(f.sent.at(-1), 'linear-gradient(10deg, #ff000080, #1c2026)');
  f.colors()[0].move(0, 1);
  assert.equal(f.sent.at(-1), 'linear-gradient(10deg, #1c2026, #ff000080)');
  await f.named('nativeDashboardsGradientRadial').fire('click');
  assert.equal(f.sent.at(-1), 'radial-gradient(circle at top right, #1c2026, #ff000080)');
  assert.equal(f.named('nativeDashboardsGradientAngle'), undefined);
  const at = f.nodes().find((n) => n.tag === 'select');
  at.value = 'bottom';
  await at.fire('change');
  assert.equal(f.sent.at(-1), 'radial-gradient(circle at bottom, #1c2026, #ff000080)');

  // Back from a ready-made one, Custom has the gradient it had.
  await f.tile('Aurora').fire('click');
  await f.tile('calendarColorCustom').fire('click');
  assert.equal(f.sent.at(-1), 'radial-gradient(circle at bottom, #1c2026, #ff000080)');
});

test('typed CSS is sent once the kiosk reads it', async () => {
  const f = open('linear-gradient(10deg, #111111, #222222)');
  await f.type('conic-gradient(red, blue)');
  assert.deepEqual(f.sent, []);
  assert.ok(f.named('nativeDashboardsGradientInvalid'));
  assert.equal(f.named('nativeDashboardsGradientShape'), undefined);
  assert.equal(f.area().value, 'conic-gradient(red, blue)');

  const layered = 'radial-gradient(red, transparent), linear-gradient(red, blue)';
  await f.type(`${layered};`);
  assert.deepEqual(f.sent, [layered]);
  assert.equal(f.named('nativeDashboardsGradientInvalid'), undefined);
  assert.ok(f.named('nativeDashboardsGradientLayers'));
  assert.equal(f.named('nativeDashboardsGradientShape'), undefined);
  assert.equal(f.pending(), null);

  // Drawn again with the kiosk's answer, the text stays as typed. Another
  // gradient, as after Undo, takes its place.
  assert.equal(open(layered, f.keep).area().value, `${layered};`);
  const undone = open('linear-gradient(10deg, #111111, #222222)', f.keep);
  assert.equal(undone.area().value, 'linear-gradient(10deg, #111111, #222222)');
  await undone.type('linear-gradient(red 20%, blue)');
  assert.ok(undone.named('nativeDashboardsGradientTextOnly'));
});
