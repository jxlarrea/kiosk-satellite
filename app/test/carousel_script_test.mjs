import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

// The dashboard carousel and the Compass probe it asks about each touch, on
// a page with the few Home Assistant elements they look at.
const read = (name) => readFileSync(new URL(
  `../lib/managers/browser/${name}`, import.meta.url,
), 'utf8');
const probe = read('compass_page_script.dart')
  .match(/const compassPageScript = r'''([\s\S]*?)''';/)[1];
const carousel = read('carousel_script.dart')
  .match(/const dashboardCarouselScript = '''([\s\S]*?)''';/)[1];

const WIDTH = 1000;

function openPage({
  views = [{ path: 'a' }, { path: 'b' }, { path: 'c' }],
  path = '/home/a',
  edge = 0,
  overCards = false,
  user = 'me',
} = {}) {
  const listeners = {};
  const sent = [];
  const moves = [];

  class Element {
    constructor(localName, { cls = '', style = {}, computed = {}, wide = false } = {}) {
      this.localName = localName;
      this.cls = cls;
      this.style = { ...style };
      this.computed = computed;
      this.clientWidth = WIDTH;
      this.clientHeight = 100;
      this.scrollWidth = wide ? WIDTH * 2 : WIDTH;
      this.scrollHeight = 100;
      this.scrollLeft = 0;
      this.scrollTop = 0;
      this.children = [];
    }
    getAttribute(name) { return name === 'class' ? this.cls : null; }
    hasAttribute(name) { return name === 'class' && !!this.cls; }
    querySelector() { return null; }
    appendChild(child) { this.children.push(child); }
    remove() {}
    getClientRects() { return [{}]; }
    setPointerCapture() {}
  }

  const container = new Element('hui-view-container');
  const root = new Element('hui-root');
  root.lovelace = { config: { views } };
  root.hass = { user: { id: user } };
  root.shadowRoot = {
    querySelector: (q) => (q === 'hui-view-container' ? container : null),
  };
  const panel = (style, inner) => {
    const p = new Element('ha-panel-lovelace', { style });
    p.shadowRoot = { querySelector: () => inner };
    return p;
  };
  // The default dashboard waits hidden before the one on screen.
  const panels = [
    panel({ display: 'none' }, new Element('hui-root')),
    panel({}, root),
  ];
  const main = { shadowRoot: { querySelectorAll: () => panels } };
  const ha = { shadowRoot: { querySelector: () => main } };
  const body = new Element('body');
  const location = { pathname: path };
  const document = {
    body,
    documentElement: new Element('html'),
    scrollingElement: null,
    getElementById: () => null,
    createElement: (name) => new Element(name),
    querySelector: (q) => (q === 'home-assistant' ? ha : null),
  };
  const window = {
    __ksCompassEnabled: true,
    __ksCompassEdge: edge,
    __ksCarouselEnabled: true,
    __ksCarouselOverCards: overCards,
    innerWidth: WIDTH,
    innerHeight: 600,
    addEventListener: (type, fn) => (listeners[type] ??= []).push(fn),
    dispatchEvent: () => {},
    flutter_inappwebview: {
      callHandler: (name, arg) => {
        if (name === 'ksCompassTouch') sent.push(arg);
      },
    },
  };
  let clock = 0;
  const context = {
    window,
    document,
    location,
    Element,
    history: { pushState: (_, __, to) => { moves.push(to); location.pathname = to; } },
    CustomEvent: class {},
    MutationObserver: class { observe() {} disconnect() {} },
    performance: { now: () => clock },
    requestAnimationFrame: () => 0,
    // The commit's own steps run at once. Settling and rebuilds do not matter here.
    setTimeout: (fn, ms) => { if (ms === 110) fn(); return 1; },
    clearTimeout: () => {},
    getComputedStyle: (n) => ({
      touchAction: 'auto', overflowX: 'visible', overflowY: 'visible',
      display: 'block', visibility: 'visible', position: 'relative',
      ...n.computed,
    }),
    addEventListener: window.addEventListener,
  };
  runInNewContext(probe, context);
  runInNewContext(carousel, context);

  const fire = (type, event) => (listeners[type] ?? []).forEach((fn) => fn(event));

  /// One finger from x to x. Answers whether the view followed it.
  function swipe(from, to, { on = [], claimAt = null, steps = 8, fingers = 1 } = {}) {
    let stopped = 0;
    const base = (x) => ({
      pointerId: 1, pointerType: 'touch', isPrimary: true, defaultPrevented: false,
      touches: Array.from({ length: fingers }, () => ({ clientX: x, clientY: 300 })),
      changedTouches: [{ clientX: x, clientY: 300 }],
      timeStamp: clock,
      composedPath: () => [...on, container, root, panels[1]],
      stopPropagation: () => { stopped++; },
    });
    fire('pointerdown', base(from));
    fire('touchstart', base(from));
    // The browser captures every touch for what it landed on.
    fire('gotpointercapture', { ...base(from), composedPath: () => [on[0] ?? new Element('div')] });
    let followed = false;
    for (let i = 1; i <= steps; i++) {
      clock += 100;
      if (claimAt === i) on[0].setPointerCapture(1);
      fire('touchmove', base(from + (to - from) * i / steps));
      followed ||= window.__ksCarouselDragging === true;
    }
    const held = window.__ksCarouselDragging === true;
    fire('pointerup', base(to));
    fire('touchend', { ...base(to), touches: [] });
    return { followed, held, stopped };
  }
  return { swipe, sent, moves, window, location, Element };
}

test('a swipe moves one view and stops at both ends', () => {
  const first = openPage();
  assert.equal(first.swipe(300, 700).followed, false, 'nothing before the first view');
  assert.deepEqual({ ...first.sent.at(-1).carousel }, { p: false, n: true });
  assert.equal(first.swipe(700, 300).followed, true);
  assert.deepEqual(first.moves, ['/home/b']);

  const last = openPage({ path: '/home/c' });
  assert.equal(last.swipe(700, 300).followed, false, 'no wrap to the first view');
  assert.deepEqual({ ...last.sent.at(-1).carousel }, { p: true, n: false });
  assert.equal(last.swipe(300, 700).followed, true);
  assert.deepEqual(last.moves, ['/home/b']);
});

test('letting go short of a third of the screen slides back', () => {
  const page = openPage();
  assert.equal(page.swipe(700, 450).followed, true);
  assert.deepEqual(page.moves, []);
});

test('a swipe pulled in from the edge is left to Compass', () => {
  const page = openPage({ path: '/home/b', edge: 0.1 });
  assert.equal(page.swipe(950, 500).followed, false);
  assert.equal(page.swipe(50, 500).followed, false);
  assert.deepEqual(page.moves, []);
  // Outward from the same spot, or from anywhere else, it is the carousel's.
  assert.equal(page.swipe(880, 500).followed, true);
  assert.deepEqual(page.moves, ['/home/c']);
});

test('two fingers never slide a view', () => {
  const page = openPage();
  assert.equal(page.swipe(700, 300, { fingers: 2 }).followed, false);
  assert.deepEqual(page.moves, []);
});

test('Calendar Card Pro inside a Bubble Card pop-up keeps its swipes', () => {
  const page = openPage({ path: '/home/b' });
  const { Element } = page;
  const calendar = new Element('ha-card', {
    cls: 'calendar-card swipe-paging', computed: { touchAction: 'pan-y pinch-zoom' },
  });
  const popup = new Element('div', { cls: 'bubble-pop-up is-popup-opened' });
  for (const on of [[calendar], [popup], [calendar, popup]]) {
    assert.equal(page.swipe(700, 300, { on }).followed, false);
    assert.equal(page.sent.at(-1).h, true);
  }
  assert.deepEqual(page.moves, []);
});

test('a card that takes the touch mid swipe gets it back', () => {
  const page = openPage();
  const card = new page.Element('some-card');
  card.clientWidth = 300;
  card.scrollWidth = 300;
  const swipe = page.swipe(700, 300, { on: [card], claimAt: 4 });
  assert.equal(swipe.followed, true);
  assert.equal(swipe.held, false);
  assert.deepEqual(page.moves, []);
});

test('Capture swipe gestures over cards takes media and swipe cards but never a slider or a scroller', () => {
  const page = openPage({ path: '/home/b', overCards: true });
  const { Element } = page;
  const video = new Element('video');
  const taken = page.swipe(700, 300, { on: [video] });
  assert.equal(taken.followed, true);
  assert.ok(taken.stopped > 0, 'the card never sees the drag it lost');
  assert.equal(page.sent.at(-1).h, false);

  const again = openPage({ path: '/home/b', overCards: true });
  assert.equal(again.swipe(700, 300, { on: [new again.Element('swipe-card')] }).followed, true);
  for (const build of [
    (E) => [new E('ha-control-slider')],
    (E) => [new E('ha-dialog')],
    // Around an open Bubble Card pop-up.
    (E) => [new E('div', { cls: 'bubble-scroll-lock-layer is-active', computed: { touchAction: 'none' } })],
    (E) => [new E('div', { cls: 'bubble-backdrop is-visible' })],
    (E) => [new E('div', { computed: { overflowX: 'auto' }, wide: true })],
    (E) => [new E('video'), new E('div', { cls: 'my-slider' })],
  ]) {
    const kept = openPage({ path: '/home/b', overCards: true });
    const on = build(kept.Element);
    assert.equal(kept.swipe(700, 300, { on }).followed, false, on.at(-1).localName);
    assert.equal(kept.sent.at(-1).h, true);
  }
  const off = openPage({ path: '/home/b' });
  assert.equal(off.swipe(700, 300, { on: [new off.Element('swipe-card')] }).followed, false);
});

test('subviews and views hidden from the user are left out', () => {
  const views = [
    { path: 'a' },
    { path: 'theirs', visible: [{ user: 'someone' }] },
    { path: 'sub', subview: true },
    { path: 'mine', visible: [{ user: 'me' }] },
    { path: 'none', visible: false },
  ];
  const page = openPage({ views });
  page.swipe(700, 300);
  assert.deepEqual(page.moves, ['/home/mine']);
  const end = openPage({ views, path: '/home/mine' });
  end.swipe(700, 300);
  assert.deepEqual({ ...end.sent.at(-1).carousel }, { p: true, n: false });
  // On a subview the carousel has no place, so Compass hears of none.
  const sub = openPage({ views, path: '/home/sub' });
  sub.swipe(700, 300);
  assert.equal(sub.sent.at(-1).carousel, undefined);
  assert.deepEqual(sub.moves, []);
});

test('switched off it moves nothing and tells Compass nothing', () => {
  const page = openPage();
  page.window.__ksCarouselEnabled = false;
  assert.equal(page.swipe(700, 300).followed, false);
  assert.equal(page.sent.at(-1).carousel, undefined);
});
