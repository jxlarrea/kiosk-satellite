import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// Per kiosk in the remote dashboard editor's card settings: a row for each
// kiosk of the fleet in place of the one entity, as on the kiosk.
const source = readFileSync(new URL('../remote-ui/static/native_dashboard_settings.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

class Element {
  constructor(tag) {
    this.tag = tag; this.children = []; this.listeners = {}; this.attributes = {};
    this.style = {}; this.dataset = {}; this.className = '';
    this.classList = { add: (c) => { this.className += ` ${c}`; }, remove() {}, toggle() {} };
  }
  append(...nodes) { nodes.forEach((n) => this.appendChild(n)); }
  appendChild(node) { node.parent = this; this.children.push(node); }
  replaceChildren(...nodes) { this.children = nodes; }
  replaceWith(...nodes) { this.parent.children.splice(this.parent.children.indexOf(this), 1, ...nodes); }
  setAttribute(name, value) { this.attributes[name] = value; }
  addEventListener(name, fn) { (this.listeners[name] ||= []).push(fn); }
  fire(name) { return Promise.all((this.listeners[name] || []).map((fn) => fn({ stopPropagation() {} }))); }
}

function all(node, out = []) {
  out.push(node);
  for (const child of node.children || []) all(child, out);
  return out;
}

const NAMES = { 'sensor.kitchen': 'Kitchen', 'sensor.bedroom': 'Bedroom' };

function load({ own = {} } = {}) {
  const asked = [];
  const context = vm.createContext({
    document: { createElement: (tag) => new Element(tag), createElementNS: (_, tag) => new Element(tag) },
    t: (key, v) => (v?.count ? `${key} ${v.count}` : key),
    cmd: async (name, params) => ({ ok: true, data: name === 'dashboardOwnEntities' ? own[params.entity] || {} : null }),
    ENTITY_ICONS: { generic: '', warn: '' },
    entitySpec: () => ({ key: 'entities' }),
    cachedList: () => [],
    loadList: () => {},
    onListLoaded: () => {},
    pinnedItem: (p) => (p ? { id: '', name: p.name } : null),
    pickedOf: (_, id) => ({ item: NAMES[id] ? { name: NAMES[id] } : null, state: null, missing: false }),
    pickField: () => ({ el: new Element('field') }),
    pickEntity: async (o) => { asked.push(o); return context.answer; },
  });
  vm.runInContext(`${source}\nglobalThis.api = { entityRow, withEntryEntity, entryPicks, entryEntity, sharedEntity };`, context);
  return { ...context.api, asked, context };
}

const plain = (v) => JSON.parse(JSON.stringify(v ?? null));
const fleet = (n = 3) => ({
  kiosks: Array.from({ length: n }, (_, i) => ({ id: `k${i}`, name: i ? `Kiosk ${i}` : '' })), kioskId: 'k0',
});
const byClass = (row, cls) => all(row).filter((n) => n.className.split(' ').includes(cls));
const texts = (row, cls) => byClass(row, cls).map((n) => n.textContent);
const button = (row) => byClass(row, 'nds-per-kiosk')[0];

test('Per kiosk shows only with other kiosks, and off keeps the one field', () => {
  const { entityRow } = load();
  const row = (kiosks, n) => entityRow({ title: 'Entity', value: 'sensor.kitchen', kiosks, fleet: fleet(n), onPick() {} });
  assert.equal(button(row({}, 1)), undefined);
  assert.equal(button(row(undefined, 3)), undefined);
  assert.ok(button(row({ picks: {} }, 1)));
  const off = row({}, 3);
  assert.ok(button(off));
  assert.equal(byClass(off, 'nds-kiosk').length, 0);
  assert.equal(all(off).filter((n) => n.tag === 'field').length, 1);
});

test('turning it on moves the entity to the other kiosks', async () => {
  const { entityRow } = load();
  const sent = [];
  const row = entityRow({ title: 'Entity', value: 'sensor.kitchen', kiosks: {}, fleet: fleet(), onPick: (v) => sent.push(plain(v)) });
  await button(row).fire('click');
  assert.deepEqual(sent, [{ picks: {}, others: 'sensor.kitchen' }]);
});

test('turning it on for the entity of a kiosk fills in every kiosk', async () => {
  const own = { k0: 'sensor.a_battery', k1: 'sensor.b_battery' };
  const { entityRow } = load({ own: { 'sensor.a_battery': own } });
  const sent = [];
  const row = entityRow({ title: 'Entity', value: 'sensor.a_battery', kiosks: {}, fleet: fleet(), onPick: (v) => sent.push(plain(v)) });
  await button(row).fire('click');
  assert.deepEqual(sent, [{ picks: own, others: null }]);
});

test('each kiosk has a row that opens the picker with its name', async () => {
  const { entityRow, asked, context } = load();
  const sent = [];
  const row = entityRow({
    title: 'Entity', value: 'sensor.kitchen', kiosks: { picks: { k1: 'sensor.bedroom' }, others: 'sensor.kitchen', hides: true },
    fleet: fleet(), onPick: (v) => sent.push(plain(v)),
  });
  assert.deepEqual(texts(row, 'nds-kiosk-name'), ['voiceThisKiosk', 'Kiosk 1', 'Kiosk 2', 'nativeDashboardsOtherKiosks']);
  assert.deepEqual(texts(row, 'nds-kiosk-entity'), [
    'nativeDashboardsSameAsOtherKiosks', 'Bedroom', 'nativeDashboardsSameAsOtherKiosks', 'Kitchen']);
  assert.equal(byClass(row, 'nds-note').length, 0);
  const rows = byClass(row, 'nds-kiosk');

  context.answer = { id: 'sensor.x' };
  await rows[2].fire('click');
  assert.equal(asked[0].title, 'Kiosk 2');
  assert.equal(asked[0].allowClear, false);
  assert.deepEqual(sent.pop(), { picks: { k1: 'sensor.bedroom', k2: 'sensor.x' }, others: 'sensor.kitchen' });

  context.answer = { id: null };
  await rows[1].fire('click');
  assert.equal(asked[1].allowClear, true);
  assert.deepEqual(sent.pop(), { picks: {}, others: 'sensor.kitchen' });
  await rows[3].fire('click');
  assert.deepEqual(sent.pop(), { picks: { k1: 'sensor.bedroom' }, others: null });
  await button(row).fire('click');
  assert.deepEqual(sent.pop(), { picks: null, others: 'sensor.kitchen' });
});

test('with nothing for the other kiosks the card is said to be hidden', () => {
  const { entityRow } = load();
  const row = (more) => entityRow({
    title: 'Entity', value: 'sensor.bedroom', kiosks: { picks: { k1: 'sensor.bedroom' }, ...more.kiosks }, fleet: fleet(), onPick() {}, ...more.row,
  });
  assert.deepEqual(texts(row({ kiosks: { hides: true } }), 'nds-note'), ['nativeDashboardsKioskCardHidden']);
  assert.deepEqual(texts(row({ row: { entry: true } }), 'nds-note'), ['nativeDashboardsKioskEntityHidden']);
  assert.deepEqual(texts(row({}), 'nds-note'), []);
  assert.equal(texts(row({}), 'nds-kiosk-entity').at(-1), 'screensaverOverlayNotSet');
  // This kiosk's player is what the others show with none picked.
  const player = row({ row: { pinned: { name: 'Own player' } } });
  assert.equal(texts(player, 'nds-kiosk-entity').at(-1), 'Own player');
});

test('a long fleet leads with the kiosks that are set and folds the rest', async () => {
  const { entityRow } = load();
  const keep = {};
  const row = () => entityRow({
    title: 'Entity', value: 'sensor.kitchen', kiosks: { picks: { k8: 'sensor.bedroom' }, others: 'sensor.kitchen' }, fleet: fleet(10), keep, onPick() {},
  });
  const folded = row();
  assert.equal(byClass(folded, 'nds-kiosk').length, 7);
  assert.equal(texts(folded, 'nds-kiosk-name')[0], 'Kiosk 8');
  const more = byClass(folded, 'nds-kiosk-more')[0];
  assert.equal(more.textContent, 'nativeDashboardsShowMoreKiosks 4');
  await more.fire('click');
  assert.equal(byClass(folded, 'nds-kiosk').length, 11);
  assert.equal(texts(folded, 'nds-kiosk-name').at(-1), 'nativeDashboardsOtherKiosks');
  // Still open once the panel draws again.
  assert.equal(byClass(row(), 'nds-kiosk').length, 11);
});

test('an entry of a list keeps its picks beside its entity', () => {
  const { withEntryEntity, entryPicks, entryEntity } = load();
  const entry = { entity: 'sensor.a', name: 'Temp' };
  const on = plain(withEntryEntity(entry, { picks: { k1: 'sensor.b' }, others: 'sensor.a' }));
  assert.deepEqual(on, { entity: 'sensor.a', name: 'Temp', kiosk_entities: { entity: { k1: 'sensor.b' } } });
  const none = plain(withEntryEntity(on, { picks: { k1: 'sensor.b' }, others: null }));
  assert.deepEqual(none, { entity: 'sensor.b', name: 'Temp', kiosk_entities: { entity: { k1: 'sensor.b', others: false } } });
  assert.deepEqual(plain(entryPicks(none)), { picks: { k1: 'sensor.b' }, others: null });
  assert.deepEqual(plain(withEntryEntity(none, { picks: null, others: 'sensor.b' })), { entity: 'sensor.b', name: 'Temp' });
  assert.equal(entryPicks(entry), null);
  assert.equal(entryEntity(on, 'k1'), 'sensor.b');
  assert.equal(entryEntity(on, 'k2'), 'sensor.a');
  assert.equal(entryEntity(none, 'k2'), 'sensor.b');
  // An entry stays an entity with everything cleared.
  assert.equal(withEntryEntity(entry, { picks: {}, others: null }).entity, 'sensor.a');
});
