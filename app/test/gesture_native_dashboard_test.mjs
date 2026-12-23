import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// Go to a dashboard view in the remote admin's action chooser, which plugin
// action settings share, takes native dashboards too (issue #2101).
const source = readFileSync(new URL('../remote-ui/static/gestures.js', import.meta.url), 'utf8');
const between = (from, to) => {
  const start = source.indexOf(from);
  return source.slice(start, source.indexOf(to, start) + to.length).replaceAll('export ', '');
};
const code = between("const NATIVE_LINK = ", '\n}\n')
  + between('export function describeGestureAction(', '\n}\n')
  + between('export async function pickGestureAction(', '\n}\n');

function setup(path) {
  const asked = [];
  const lists = [];
  const context = vm.createContext({
    GESTURE_ACTION_GROUPS: [['Kiosk Satellite', [['navigate', 'Go to a dashboard view', 'grid']]]],
    isHeadless: () => false,
    gestureText: (text) => text,
    gestureListModal: async (_title, items) => { lists.push(items); return 'navigate'; },
    pickDashboard: async (options) => { asked.push(options); return path; },
    t: (_key, args) => `Go to ${args.value}`,
  });
  vm.runInContext(`${code}
globalThis.api = { pickGestureAction, describeGestureAction };`, context);
  return { ...context.api, asked, lists };
}

test('a native view is saved as the action its link runs', async () => {
  const s = setup('ks://dashboard/home/laundry');
  const picked = await s.pickGestureAction(null);
  assert.deepEqual({ ...picked }, { type: 'native_dashboard', path: 'home', view: 'laundry' });
  assert.equal(s.asked[0].native, true);
  assert.equal(s.describeGestureAction(picked), 'Go to home/laundry');
});

test('a native dashboard opened whole has no view', async () => {
  const picked = await setup('ks://dashboard/home').pickGestureAction(null);
  assert.deepEqual({ ...picked }, { type: 'native_dashboard', path: 'home' });
});

test('changing a native view starts on it', async () => {
  const s = setup(null);
  const current = { type: 'native_dashboard', path: 'home', view: 'laundry' };
  assert.equal(await s.pickGestureAction(current), null);
  assert.equal(s.asked[0].selected, 'ks://dashboard/home/laundry');
  assert.equal(s.lists[0].find((i) => i.value === 'navigate').selected, true);
});

test('a Home Assistant view is saved the way it was', async () => {
  const s = setup('lovelace/0');
  const picked = await s.pickGestureAction({ type: 'navigate', path: 'wall/clock' });
  assert.deepEqual({ ...picked }, { type: 'navigate', path: 'lovelace/0' });
  assert.equal(s.asked[0].selected, 'wall/clock');
});
