import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The dialog of one entity of a card's list in the remote dashboard
// editor's card settings: a row of an Entities card has Show name, as the
// kiosk's own dialog does (issue #1853).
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

// The module with the dialog's shell and the pickers stood in for. Each
// dialog opened is kept, with its body and its foot.
function load() {
  const shells = [];
  const context = vm.createContext({
    document: {
      createElement: (tag) => new Element(tag),
      createElementNS: (_, tag) => new Element(tag),
    },
    setTimeout: () => {},
    t: (key) => key,
    modalShell: (o) => {
      const shell = { ...o, body: new Element('div'), foot: new Element('div'), close() {} };
      shells.push(shell);
      return shell;
    },
    iconField: () => ({ el: new Element('button') }),
  });
  vm.runInContext(`${source}\nglobalThis.api = { editEntityRow };`, context);
  return { ...context.api, shells };
}

const plain = (v) => JSON.parse(JSON.stringify(v));
const titles = (shell) => all(shell.body).filter((n) => n.className === 'nds-row-title').map((n) => n.textContent);
const box = (shell) => all(shell.body).find((n) => n.tag === 'input' && n.type === 'checkbox');
const save = (shell) => all(shell.foot).find((n) => n.textContent === 'commonSave');

// Opens the dialog, flips Show name when [flip], and saves.
async function edit(entry, { flip = false, names = true } = {}) {
  const { editEntityRow, shells } = load();
  const done = editEntityRow(entry, { own: 'Pump', icons: true, colors: true, names });
  const shell = shells[0];
  const shown = box(shell);
  const was = shown?.checked;
  if (flip) {
    shown.checked = !shown.checked;
    await shown.fire('change');
  }
  await save(shell).fire('click');
  return { next: plain(await done), was, titles: titles(shell) };
}

test('a row of an Entities card has Show name under its name', async () => {
  const row = { entity: 'switch.pump', name: 'Garden' };
  const there = await edit(row);
  assert.deepEqual(there.titles.slice(0, 2), ['calendarEditName', 'nativeDashboardsShowName']);
  // On until turned off, and saving as it is writes nothing.
  assert.equal(there.was, true);
  assert.deepEqual(there.next, row);
  // Off writes show_name: false and keeps the row's own name.
  const hidden = await edit(row, { flip: true });
  assert.deepEqual(hidden.next, { ...row, show_name: false });
  // On again takes the key away.
  const back = await edit(hidden.next, { flip: true });
  assert.equal(back.was, false);
  assert.deepEqual(back.next, row);
});

test('a row that came with a name of no text reads as off', async () => {
  // As the kiosk's showsOwnName: Home Assistant writes name: "" for an
  // emptied Name field, and draws no name for it.
  const kept = await edit({ entity: 'switch.pump', name: '' });
  assert.equal(kept.was, false);
  assert.deepEqual(kept.next, { entity: 'switch.pump', show_name: false });
  const shown = await edit({ entity: 'switch.pump', name: '' }, { flip: true });
  assert.deepEqual(shown.next, { entity: 'switch.pump' });
});

test('the entities of other cards have no such switch', async () => {
  const row = { entity: 'switch.pump', name: 'Garden', show_name: true };
  const there = await edit(row, { names: false });
  assert.equal(there.was, undefined);
  assert.equal(there.titles.includes('nativeDashboardsShowName'), false);
  // A key the row already had stays as it is.
  assert.deepEqual(there.next, row);
});
