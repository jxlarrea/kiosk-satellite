import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// Colors by state in the remote dashboard editor's card settings: a list
// of colors, each with the conditions it shows under, as the kiosk's own
// panel draws it (issue #1813). On a card that draws its entity's icon a
// rule gives an icon too.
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

function all(node, out = []) {
  out.push(node);
  for (const child of node.children || []) all(child, out);
  return out;
}

// The module with the pickers and the kiosk stood in for.
function load({ color = '0,200,83', picked = null } = {}) {
  const asked = [];
  const fields = [];
  const icons = [];
  const document = {
    createElement: (tag) => new Element(tag),
    createElementNS: (_, tag) => new Element(tag),
  };
  const context = vm.createContext({
    document,
    t: (key) => key,
    cmd: (name, params) => {
      asked.push([name, params]);
      return Promise.resolve({ ok: true, data: [['on', 'Open'], ['off', 'Closed']] });
    },
    entitySpec: (o) => o,
    pickField: (o) => { fields.push(o); const el = new Element('button'); el.field = o; return { el }; },
    pickEntity: async () => picked,
    pinnedItem: (p) => (p ? { id: '', ...p } : null),
    pickColor: async () => color,
    iconField: (o) => { icons.push(o); const el = new Element('button'); el.icon = o; return { el }; },
    groundControlTag: () => new Element('span'),
  });
  vm.runInContext(`${source}\nglobalThis.api = { colorRules, conditionsEditor };`, context);
  return { ...context.api, asked, fields, icons };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));
const plain = (v) => JSON.parse(JSON.stringify(v));
// A card whose rules give colors alone.
const colorsRow = (value) => ({
  id: 'color_rules',
  kind: 'color_rules',
  title: 'Colors by state',
  value,
  options: [['color', 'Icon color'], ['background_color', 'Background color']],
  shown: 'binary_sensor.window',
  placeholder: "The card's entity",
});
// A tile: its rules give an icon too.
const tileRow = (value) => ({
  ...colorsRow(value),
  title: 'Colors and icons by state',
  options: [['icon', 'Icon'], ['color', 'Icon color'], ['background_color', 'Background color']],
});
const closed = { conditions: [{ condition: 'state', state: 'off' }], background_color: '#00c853' };
const open = { conditions: [{ condition: 'state', state: 'on' }], color: 'amber' };

test('each rule is a box with its colors over its conditions', async () => {
  const { colorRules, asked, fields } = load();
  const wrap = colorRules({ ...colorsRow([closed, open]), rgbs: { amber: '255,193,7' } }, {}, () => {});
  await settle();
  const nodes = all(wrap);
  // Its own hint, not the one that says when a part shows.
  const notes = nodes.filter((n) => n.className === 'nds-note').map((n) => n.textContent);
  assert.deepEqual(notes, ['nativeDashboardsColorRulesHint']);
  const boxes = nodes.filter((n) => n.className.includes('nds-color-rule'));
  assert.equal(boxes.length, 2);
  // The colors a tile's rule can give, each with its title.
  const titles = all(boxes[0]).filter((n) => n.className === 'nds-row-title').map((n) => n.textContent);
  assert.deepEqual(titles.slice(0, 2), ['Icon color', 'Background color']);
  // A color a rule names shows by the RGB the kiosk gave for it.
  const dots = all(boxes[1]).filter((n) => n.className.startsWith('nds-dot'));
  assert.equal(dots[0].style.background, 'rgba(255,193,7, 1)');
  // A condition that names no entity says whose it is about, and its
  // states are that entity's.
  assert.deepEqual(fields.map((f) => f.placeholder), ["The card's entity", "The card's entity"]);
  assert.deepEqual(plain(asked), [
    ['dashboardEntityStates', { entity: 'binary_sensor.window' }],
    ['dashboardEntityStates', { entity: 'binary_sensor.window' }],
  ]);
});

test('a color, a condition and a rule each send the whole list', async () => {
  const { colorRules } = load({ color: '213,0,0' });
  const sent = [];
  const wrap = colorRules(colorsRow([closed, open]), {}, (v) => sent.push(plain(v)));
  await settle();
  const boxes = all(wrap).filter((n) => n.className.includes('nds-color-rule'));
  // The second rule's background color, picked.
  const colors = all(boxes[1]).filter((n) => n.className.startsWith('nds-color') && n.tag === 'button');
  const background = colors.filter((b) => b.title === 'Background color');
  assert.equal(background.length, 1);
  await background[0].fire('click');
  assert.deepEqual(sent.pop(), [closed, { ...open, background_color: '#d50000' }]);
  // Default takes the first rule's color away again.
  const none = all(boxes[0]).filter((n) => n.title === 'fleetDefault');
  assert.equal(none.length, 2);
  await none[1].fire('click');
  assert.deepEqual(sent.pop(), [{ conditions: closed.conditions }, open]);
  // The rule's own Remove, the first in its box.
  const remove = all(boxes[0]).filter((n) => n.title === 'commonRemove');
  assert.equal(remove.length, 2);
  await remove[0].fire('click');
  assert.deepEqual(sent.pop(), [open]);
  // Its condition's Remove leaves the rule with none, met whatever the state.
  await remove[1].fire('click');
  assert.deepEqual(sent.pop(), [{ background_color: '#00c853' }, open]);
  // Add color: a rule with a state condition the kiosk gives its state.
  const add = all(wrap).filter((n) => n.className.includes('nds-add-btn'));
  await add[add.length - 1].fire('click');
  assert.deepEqual(sent.pop(), [closed, open, { conditions: [{ condition: 'state' }] }]);
  assert.equal(sent.length, 0);
});

test('a rule gives an icon where the card draws one', async () => {
  const { colorRules, icons } = load();
  const sent = [];
  const running = { ...open, icon: 'mdi:window-open' };
  const wrap = colorRules(tileRow([closed, running]), {}, (v) => sent.push(plain(v)));
  await settle();
  const nodes = all(wrap);
  // The hint and the button name the icon too.
  const notes = nodes.filter((n) => n.className === 'nds-note').map((n) => n.textContent);
  assert.deepEqual(notes, ['nativeDashboardsColorIconRulesHint']);
  const add = nodes.filter((n) => n.className.includes('nds-add-btn'));
  assert.deepEqual(
    all(add[add.length - 1]).map((n) => n.textContent).filter(Boolean), ['nativeDashboardsAddColorOrIcon']);
  // The icon over the colors in each box, with the icon the rule has.
  const boxes = nodes.filter((n) => n.className.includes('nds-color-rule'));
  const titles = all(boxes[0]).filter((n) => n.className === 'nds-row-title').map((n) => n.textContent);
  assert.deepEqual(titles.slice(0, 3), ['Icon', 'Icon color', 'Background color']);
  assert.deepEqual(icons.map((i) => [i.value, i.title, i.placeholder]), [
    ['', 'Icon', 'fleetDefault'],
    ['mdi:window-open', 'Icon', 'fleetDefault'],
  ]);
  // An icon picked goes on its rule, and one taken away leaves the rest.
  icons[0].onPick('mdi:window-closed');
  assert.deepEqual(sent.pop(), [{ ...closed, icon: 'mdi:window-closed' }, running]);
  icons[1].onPick('');
  assert.deepEqual(sent.pop(), [closed, open]);
  // A card with no icon to give keeps its colors alone.
  const plainCard = load();
  plainCard.colorRules(colorsRow([closed]), {}, () => {});
  await settle();
  assert.equal(plainCard.icons.length, 0);
});

test('a condition names another entity and goes back to the card\'s own', async () => {
  const there = load({ picked: { id: 'binary_sensor.door' } });
  const sent = [];
  there.colorRules(colorsRow([closed]), {}, (v) => sent.push(plain(v)));
  await settle();
  assert.equal(there.fields[0].value, '');
  await there.fields[0].onClick();
  assert.deepEqual(sent.pop(), [{
    ...closed, conditions: [{ condition: 'state', state: 'off', entity: 'binary_sensor.door' }],
  }]);
  // With an entity named, its states are asked for and it can be cleared.
  const back = load({ picked: { id: null } });
  const named = { ...closed, conditions: [{ condition: 'state', entity: 'binary_sensor.door', state: 'off' }] };
  back.colorRules(colorsRow([named]), {}, (v) => sent.push(plain(v)));
  await settle();
  assert.deepEqual(plain(back.asked), [['dashboardEntityStates', { entity: 'binary_sensor.door' }]]);
  await back.fields[0].onClick();
  assert.deepEqual(sent.pop(), [closed]);
});

test('visibility conditions keep their hint and name their entity', async () => {
  const { conditionsEditor, asked, fields } = load();
  const wrap = conditionsEditor([{ condition: 'state' }], {}, () => {});
  await settle();
  const notes = all(wrap).filter((n) => n.className === 'nds-note').map((n) => n.textContent);
  assert.deepEqual(notes, ['nativeDashboardsVisibilityHint']);
  assert.equal(fields[0].placeholder, undefined);
  assert.equal(asked.length, 0);
});

test('flash and flash speed edit, preserve custom ms and clear cleanly', async () => {
  const { colorRules } = load();
  const sent = [];
  // Initially off: Flash dropdown shows, Flash speed is hidden.
  let wrap = colorRules(colorsRow([closed]), {}, (v) => sent.push(plain(v)));
  await settle();
  let box = all(wrap).filter((n) => n.className.includes('nds-color-rule'))[0];
  let titles = all(box).filter((n) => n.className === 'nds-row-title').map((n) => n.textContent);
  assert.ok(titles.includes('nativeDashboardsFlash'));
  assert.ok(!titles.includes('nativeDashboardsFlashSpeed'));

  let selects = all(box).filter((n) => n.tag === 'select');
  assert.equal(selects[0].value, '');
  selects[0].value = 'pulse';
  await selects[0].fire('change');
  const pulsed = sent.pop();
  assert.deepEqual(pulsed, [{ ...closed, flash: 'pulse' }]);

  // Once Flash is active, Flash speed shows defaulting to normal.
  wrap = colorRules(colorsRow(pulsed), {}, (v) => sent.push(plain(v)));
  await settle();
  box = all(wrap).filter((n) => n.className.includes('nds-color-rule'))[0];
  titles = all(box).filter((n) => n.className === 'nds-row-title').map((n) => n.textContent);
  assert.ok(titles.includes('nativeDashboardsFlashSpeed'));
  selects = all(box).filter((n) => n.tag === 'select');
  assert.equal(selects[0].value, 'pulse');
  assert.equal(selects[1].value, 'normal');

  selects[1].value = 'fast';
  await selects[1].fire('change');
  const fast = sent.pop();
  assert.deepEqual(fast, [{ ...closed, flash: 'pulse', flash_speed: 'fast' }]);

  // Handwritten millisecond speed stays in the dropdown and round-trips as a number.
  wrap = colorRules(colorsRow([{ ...closed, flash: 'blink', flash_speed: 750 }]), {}, (v) => sent.push(plain(v)));
  await settle();
  box = all(wrap).filter((n) => n.className.includes('nds-color-rule'))[0];
  selects = all(box).filter((n) => n.tag === 'select');
  assert.equal(selects[0].value, 'blink');
  assert.equal(selects[1].value, '750');

  // Turning Flash off drops both flash and flash_speed.
  selects[0].value = '';
  await selects[0].fire('change');
  assert.deepEqual(sent.pop(), [closed]);
});
