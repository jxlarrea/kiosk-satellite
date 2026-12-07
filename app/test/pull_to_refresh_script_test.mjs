import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL(
  '../lib/managers/browser/pull_to_refresh_script.dart', import.meta.url,
), 'utf8');
const script = source
  .match(/const pullToRefreshProbeScript = '''([\s\S]*?)''';/)[1]
  .replace(/\\\$/g, '$');

// Runs the probe against a window that records its listeners and the pulls
// it reports to the app. Elements carry the two things the probe reads: a
// scroll position and a computed style.
function page({ scrollLock = false } = {}) {
  const listeners = {};
  const pulls = [];
  class Element {
    constructor({ touchAction = 'auto', overflowY = 'visible', scrollTop = 0 } = {}) {
      this.computed = { touchAction, overflowY, overflowX: 'visible' };
      this.scrollTop = scrollTop;
      this.style = {};
      this.firstChild = { style: {} };
    }
    setAttribute() {}
    appendChild() {}
  }
  const root = new Element();
  const window = {
    flutter_inappwebview: {
      callHandler: (name) => {
        pulls.push(name);
        return { then() {} };
      },
    },
  };
  if (scrollLock) window.__ksScrollLockState = { on: true };
  runInNewContext(script, {
    window,
    document: {
      scrollingElement: root,
      documentElement: root,
      body: root,
      head: root,
      getElementById: () => null,
      createElement: () => new Element(),
    },
    addEventListener: (type, fn) => { listeners[type] = fn; },
    getComputedStyle: (el) => el.computed,
    setTimeout: () => 0,
    Element,
  });
  // A finger lands on the first element of `path` (deepest first), moves
  // 300 px down and lifts.
  const dragDown = (path) => {
    const at = (y) => ({
      touches: [{ clientX: 100, clientY: y }],
      composedPath: () => [...path, root],
    });
    listeners.touchstart(at(100));
    listeners.touchmove(at(250));
    listeners.touchmove(at(400));
    listeners.touchend();
    return pulls.length;
  };
  return { dragDown, Element };
}

test('a drag down on a page at its top is a pull', () => {
  const { dragDown, Element } = page();
  assert.equal(dragDown([new Element(), new Element()]), 1);
});

test('a drag below the top of a scroller is not a pull', () => {
  const { dragDown, Element } = page();
  const list = new Element({ overflowY: 'auto', scrollTop: 120 });
  assert.equal(dragDown([new Element(), list]), 0);
});

test('a drag on a map canvas is not a pull', () => {
  const { dragDown, Element } = page();
  const canvas = new Element({ touchAction: 'none' });
  const container = new Element({ touchAction: 'none' });
  assert.equal(dragDown([canvas, container, new Element()]), 0);
});

test('a drag inside an element that takes drags is not a pull', () => {
  const { dragDown, Element } = page();
  const map = new Element({ touchAction: 'pinch-zoom' });
  assert.equal(dragDown([new Element(), new Element(), map]), 0);
});

test('touch-action decides by whether the browser pans on a drag down', () => {
  const pans = {
    auto: true,
    manipulation: true,
    'pan-y': true,
    'pan-x pan-y': true,
    'pan-y pinch-zoom': true,
    'pan-up': true,
    'pan-x pan-up': true,
    none: false,
    'pan-x': false,
    'pinch-zoom': false,
    'pan-down': false,
    'pan-x pan-down': false,
  };
  for (const [touchAction, pull] of Object.entries(pans)) {
    const { dragDown, Element } = page();
    assert.equal(dragDown([new Element({ touchAction })]), pull ? 1 : 0, touchAction);
  }
});

test('a scroller pans whatever is set above it', () => {
  const { dragDown, Element } = page();
  const list = new Element({ overflowY: 'auto' });
  const wrapper = new Element({ touchAction: 'none' });
  assert.equal(dragDown([new Element(), list, wrapper]), 1);
});

test('a scroller that takes drags itself is not pulled', () => {
  const { dragDown, Element } = page();
  const list = new Element({ overflowY: 'scroll', touchAction: 'none' });
  assert.equal(dragDown([new Element(), list]), 0);
});

test('the scroll lock leaves pulls alone', () => {
  const { dragDown, Element } = page({ scrollLock: true });
  const locked = () => new Element({ touchAction: 'pinch-zoom' });
  assert.equal(dragDown([locked(), locked(), locked()]), 1);
});
