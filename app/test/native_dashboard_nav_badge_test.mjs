import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The dialog of one Navigation button in the remote dashboard editor: its
// Badge entities, added from the picker and removed one at a time.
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

function load(picks) {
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
    entitySpec: (o) => o,
    pinnedItem: () => null,
    pickField: ({ value }) => ({ el: Object.assign(new Element('button'), { entity: value }) }),
    pickItems: async () => picks,
  });
  vm.runInContext(`${source}\nglobalThis.api = { editNavButton };`, context);
  return { ...context.api, shells };
}

const plain = (v) => JSON.parse(JSON.stringify(v));
const views = [['lights', 'Lights']];
const button = { icon: 'mdi:lightbulb', name: 'Lights', navigation_path: 'lights' };

async function edit(from, { picks = null, remove = null } = {}) {
  const { editNavButton, shells } = load(picks);
  const done = editNavButton(from, views);
  const shell = shells[0];
  const lines = () => all(shell.body).filter((n) => n.className === 'nds-badge-entity');
  const shown = lines().map((l) => l.children[0].entity);
  if (picks) await all(shell.body).find((n) => n.className.includes('nds-add-btn')).fire('click');
  if (remove != null) await lines()[remove].children[1].fire('click');
  await all(shell.foot).find((n) => n.textContent === 'commonSave').fire('click');
  return { next: plain(await done), shown };
}

test('a button without a badge is saved without one', async () => {
  const { next, shown } = await edit(button);
  assert.deepEqual(shown, []);
  assert.deepEqual(next, button);
});

test('entities picked for the badge are added once', async () => {
  const { next } = await edit({ ...button, badge_entities: ['light.a'] }, { picks: ['light.a', 'light.b'] });
  assert.deepEqual(next, { ...button, badge_entities: ['light.a', 'light.b'] });
});

test('the badge stays through an edit and goes with its last entity', async () => {
  // One id alone, as typed in the code editor.
  const kept = await edit({ ...button, badge_entities: 'light.a' });
  assert.deepEqual(kept.shown, ['light.a']);
  assert.deepEqual(kept.next, { ...button, badge_entities: ['light.a'] });
  const gone = await edit(kept.next, { remove: 0 });
  assert.deepEqual(gone.next, button);
});
