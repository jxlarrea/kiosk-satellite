import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL(
  '../lib/managers/browser/compass_page_script.dart', import.meta.url,
), 'utf8');
const script = source
  .match(/const compassPageScript = r'''([\s\S]*?)''';/)[1];

function probePage({
  docScrollTop = 0,
  docScrollHeight = 800,
  innerWidth = 1200,
  innerHeight = 800,
} = {}) {
  const listeners = {};
  const sent = [];
  class Element {
    constructor(localName, {
      cls = '',
      role = null,
      attrs = {},
      scrollWidth = 100,
      clientWidth = 100,
      scrollLeft = 0,
      overflowX = 'visible',
      scrollHeight = 100,
      clientHeight = 100,
      scrollTop = 0,
      overflowY = 'visible',
      touchAction = 'auto',
      display = 'block',
      visibility = 'visible',
      hidden = false,
      isContentEditable = false,
      shadowRoot = null,
      queryHit = null,
    } = {}) {
      this.localName = localName;
      this._attrs = { ...attrs };
      if (cls) this._attrs.class = cls;
      if (role) this._attrs.role = role;
      this.scrollWidth = scrollWidth;
      this.clientWidth = clientWidth;
      this.scrollLeft = scrollLeft;
      this._overflowX = overflowX;
      this.scrollHeight = scrollHeight;
      this.clientHeight = clientHeight;
      this.scrollTop = scrollTop;
      this._overflowY = overflowY;
      this._touchAction = touchAction;
      this._display = display;
      this._visibility = visibility;
      this.hidden = hidden;
      this.isContentEditable = isContentEditable;
      this.shadowRoot = shadowRoot;
      this._queryHit = queryHit;
    }

    hasAttribute(attr) {
      return Object.prototype.hasOwnProperty.call(this._attrs, attr);
    }

    getAttribute(attr) {
      return this.hasAttribute(attr) ? this._attrs[attr] : null;
    }

    querySelector() {
      return this._queryHit;
    }

    setPointerCapture() {}
  }

  const window = {
    __ksCompassEnabled: true,
    innerWidth,
    innerHeight,
    addEventListener: (type, fn) => { listeners[type] = fn; },
    flutter_inappwebview: {
      callHandler: (name, payload) => sent.push([name, { ...payload }]),
    },
  };
  const document = {
    scrollingElement: {
      scrollTop: docScrollTop,
      scrollHeight: docScrollHeight,
    },
  };
  runInNewContext(script, {
    window,
    document,
    Element,
    Promise,
    getComputedStyle: (el) => ({
      overflowX: el._overflowX ?? 'visible',
      overflowY: el._overflowY ?? 'visible',
      touchAction: el._touchAction ?? 'auto',
      display: el._display ?? 'block',
      visibility: el._visibility ?? 'visible',
    }),
  });
  const touch = (path, { defaultPrevented = false } = {}) => {
    listeners.touchstart({
      touches: [{}],
      defaultPrevented,
      composedPath: () => path,
    });
    return sent.at(-1)?.[1];
  };
  const endTouch = () => {
    listeners.touchend({ touches: [] });
  };
  return { Element, listeners, touch, endTouch, sent };
}

test('Vuetify horizontal slide groups and carousels claim sideways swipes without blocking vertical edges', () => {
  const { Element, touch, endTouch } = probePage();
  const card = new Element('div', { cls: 'v-card' });
  const shelf = new Element('div', {
    cls: 'v-slide-group v-slide-group--is-overflowing',
    overflowX: 'hidden',
  });
  assert.deepEqual(touch([card, shelf]), {
    h: true,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();

  for (const cls of ['album-carousel', 'embla__viewport', 'splide__track', 'flickity-viewport', 'swipe-wrap']) {
    assert.deepEqual(touch([card, new Element('div', { cls })]), {
      h: true,
      v: false,
      top: true,
      bottom: true,
    }, cls);
    endTouch();
  }
});

test('vertical Vuetify slide groups do not claim sideways swipes', () => {
  const { Element, touch, endTouch } = probePage();
  const item = new Element('div');
  const verticalGroup = new Element('div', {
    cls: 'v-slide-group v-slide-group--vertical',
  });
  assert.deepEqual(touch([item, verticalGroup]), {
    h: false,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();
});

test('Bubble Card background-sibling sliders claim sideways drags while Bubble Card switches stay swipeable', () => {
  const { Element, touch, endTouch } = probePage();
  const label = new Element('span', { cls: 'bubble-name' });
  const content = new Element('div', { cls: 'bubble-content-container' });
  const rangeFill = new Element('div', { cls: 'bubble-range-slider' });
  const sliderBubble = new Element('bubble-card', {
    shadowRoot: { querySelector: () => rangeFill },
  });
  assert.deepEqual(touch([label, content, sliderBubble]), {
    h: true,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();

  const hiddenRange = new Element('div', {
    cls: 'bubble-range-slider',
    display: 'none',
  });
  const switchBubble = new Element('bubble-card', {
    shadowRoot: { querySelector: () => hiddenRange },
  });
  assert.deepEqual(touch([label, content, switchBubble]), {
    h: false,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();
});

test('CSS touch-action claims the constrained axis on cards while ignoring manipulation and page shells', () => {
  const { Element, touch, endTouch } = probePage();
  const leaf = new Element('div');

  // Horizontal slider/carousel with touch-action: pan-y
  const panYCard = new Element('div', {
    touchAction: 'pan-y pinch-zoom',
    clientWidth: 320,
    clientHeight: 64,
  });
  assert.deepEqual(touch([leaf, panYCard]), {
    h: true,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();

  // Vertical slider with touch-action: pan-x
  const panXCard = new Element('div', {
    touchAction: 'pan-x',
    clientWidth: 64,
    clientHeight: 240,
  });
  assert.deepEqual(touch([leaf, panXCard]), {
    h: false,
    v: true,
    top: true,
    bottom: true,
  });
  endTouch();

  // 2D control with touch-action: none
  const noneCard = new Element('div', {
    touchAction: 'none',
    clientWidth: 200,
    clientHeight: 200,
  });
  assert.deepEqual(touch([leaf, noneCard]), {
    h: true,
    v: true,
    top: true,
    bottom: true,
  });
  endTouch();

  // Regular HA button/card with touch-action: manipulation and shell with pan-y
  const button = new Element('ha-card', { touchAction: 'manipulation' });
  const huiView = new Element('hui-view', {
    touchAction: 'pan-y',
    clientWidth: 1200,
    clientHeight: 744,
  });
  const fullWrap = new Element('div', {
    touchAction: 'pan-y',
    clientWidth: 1200,
    clientHeight: 760,
  });
  assert.deepEqual(touch([button, fullWrap, huiView]), {
    h: false,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();
});

test('HA color pickers, bar-card, noUiSlider, Bubble pop-ups and data-ks-no-swipe attributes claim touches', () => {
  const { Element, touch, endTouch } = probePage();
  const marker = new Element('div', { cls: 'marker' });

  for (const el of [
    new Element('ha-hs-color-picker'),
    new Element('ha-color-temp-picker'),
    new Element('bar-card'),
    new Element('sl-range'),
    new Element('div', { cls: 'noUi-base' }),
    new Element('div', { cls: 'bubble-pop-up' }),
  ]) {
    assert.deepEqual(touch([marker, el]), {
      h: true,
      v: true,
      top: true,
      bottom: true,
    }, el.localName + ':' + el.getAttribute('class'));
    endTouch();
  }

  // Axis-scoped data-ks-no-swipe="x" (e.g. for lovelace-swipe-navigation)
  const viewOptOutX = new Element('hui-view', {
    attrs: { 'data-ks-no-swipe': 'x' },
  });
  assert.deepEqual(touch([marker, viewOptOutX]), {
    h: true,
    v: false,
    top: true,
    bottom: true,
  });
  endTouch();

  const cardOptOut = new Element('hui-card', {
    attrs: { 'data-no-swipe': '' },
  });
  assert.deepEqual(touch([marker, cardOptOut]), {
    h: true,
    v: true,
    top: true,
    bottom: true,
  });
  endTouch();
});

test('pointerdown captures inner shadow targets before mutation and live touchmove/pointercapture upgrade hints', async () => {
  const { Element, listeners, sent } = probePage();
  const innerSlider = new Element('ha-control-slider');
  const hostCard = new Element('hui-tile-card');

  // 1. pointerdown sees innerSlider even if touchstart later only sees hostCard
  listeners.pointerdown({
    pointerId: 7,
    pointerType: 'touch',
    isPrimary: true,
    defaultPrevented: false,
    composedPath: () => [innerSlider, hostCard],
  });
  listeners.touchstart({
    touches: [{}],
    defaultPrevented: false,
    composedPath: () => [hostCard],
  });
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0][1], { h: true, v: true, top: true, bottom: true });
  listeners.pointerup({ pointerId: 7, pointerType: 'touch', isPrimary: true });

  // 2. Unknown custom card upgrades via preventDefault() on touchmove
  const plainDiv = new Element('div', { clientWidth: 240, clientHeight: 56 });
  listeners.pointerdown({
    pointerId: 8,
    pointerType: 'touch',
    isPrimary: true,
    defaultPrevented: false,
    composedPath: () => [plainDiv],
  });
  assert.deepEqual(sent.at(-1)[1], { h: false, v: false, top: true, bottom: true });

  listeners.touchmove({
    touches: [{}],
    defaultPrevented: true,
  });
  assert.deepEqual(sent.at(-1)[1], { h: true, v: true, top: true, bottom: true });
  listeners.touchend({ touches: [] });

  // 3. Unknown custom card upgrades via setPointerCapture. The capture the
  // browser gives every touch by itself claims nothing.
  listeners.pointerdown({
    pointerId: 9,
    pointerType: 'touch',
    isPrimary: true,
    defaultPrevented: false,
    composedPath: () => [plainDiv],
  });
  listeners.gotpointercapture?.({
    pointerId: 9,
    pointerType: 'touch',
    composedPath: () => [plainDiv],
  });
  assert.deepEqual(sent.at(-1)[1], { h: false, v: false, top: true, bottom: true });
  plainDiv.setPointerCapture(9);
  assert.deepEqual(sent.at(-1)[1], { h: true, v: true, top: true, bottom: true });
  listeners.touchend({ touches: [] });

  // 4. overflow-x: hidden JS drag-to-scroll strip upgrades when scrollLeft moves
  const jsStrip = new Element('div', {
    scrollWidth: 900,
    clientWidth: 300,
    overflowX: 'hidden',
    scrollLeft: 0,
  });
  listeners.pointerdown({
    pointerId: 10,
    pointerType: 'touch',
    isPrimary: true,
    defaultPrevented: false,
    composedPath: () => [jsStrip],
  });
  assert.deepEqual(sent.at(-1)[1], { h: false, v: false, top: true, bottom: true });
  jsStrip.scrollLeft = 12;
  listeners.touchmove({
    touches: [{}],
    defaultPrevented: false,
  });
  assert.deepEqual(sent.at(-1)[1], { h: true, v: false, top: true, bottom: true });
  listeners.touchend({ touches: [] });
});

test('CSS overflow-x scrollers and sliders still report their ownership', () => {
  const { Element, touch, endTouch } = probePage({ docScrollTop: 120, docScrollHeight: 1600 });
  const scroller = new Element('div', {
    scrollWidth: 900,
    clientWidth: 400,
    overflowX: 'auto',
  });
  assert.deepEqual(touch([scroller]), {
    h: true,
    v: false,
    top: false,
    bottom: false,
  });
  endTouch();

  const slider = new Element('div', { role: 'slider' });
  assert.deepEqual(touch([slider]), {
    h: true,
    v: true,
    top: false,
    bottom: false,
  });
  endTouch();
});
