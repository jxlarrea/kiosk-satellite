import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

// The Render scale setting's two scripts (issue #1846): devicePixelRatio
// reporting the factor, and the viewport scale that takes it in.

const read = (name) => readFileSync(new URL(
  `../lib/managers/browser/${name}`, import.meta.url,
), 'utf8');
const ratioTemplate = read('render_scale_script.dart')
  .match(/String renderScaleJs\(double scale\) =>\s*'''([\s\S]*?)''';/)[1];
const zoomTemplate = read('viewport_zoom_script.dart')
  .match(/return '''([\s\S]*?)''';/)[1];

function ratioPage(window, scale) {
  runInNewContext(ratioTemplate.replaceAll('$scale', String(scale)), {
    window,
    Object,
  });
  return window;
}

test('devicePixelRatio reports the screen ratio times the factor', () => {
  let real = 2;
  const window = {};
  Object.defineProperty(window, 'devicePixelRatio', {
    configurable: true,
    enumerable: true,
    get: () => real,
    set: () => {},
  });
  ratioPage(window, 0.75);
  assert.equal(window.devicePixelRatio, 1.5);
  // It follows the screen: the real ratio is read on every call.
  real = 3;
  assert.equal(window.devicePixelRatio, 2.25);
});

test('the ratio is found on the prototype too', () => {
  class Window {
    get devicePixelRatio() { return 2; }
  }
  const window = new Window();
  ratioPage(window, 0.5);
  assert.equal(window.devicePixelRatio, 1);
});

test('a second run in the same frame does not multiply twice', () => {
  const window = {};
  Object.defineProperty(window, 'devicePixelRatio', {
    configurable: true,
    get: () => 2,
  });
  ratioPage(window, 0.5);
  ratioPage(window, 0.5);
  assert.equal(window.devicePixelRatio, 1);
});

test('a page that assigns the ratio keeps its own value', () => {
  const window = {};
  Object.defineProperty(window, 'devicePixelRatio', {
    configurable: true,
    get: () => 2,
  });
  ratioPage(window, 0.5);
  window.devicePixelRatio = 4;
  assert.equal(window.devicePixelRatio, 4);
});

test('a window without the attribute is left alone', () => {
  const window = {};
  ratioPage(window, 0.5);
  assert.equal(window.devicePixelRatio, undefined);
  assert.equal(window.__ksRenderScale, undefined);
});

// A document with the viewport metas of [contents] in a view [visible] CSS
// pixels wide at scale 1.
function zoomPage(contents, visible) {
  const metas = [];
  const meta = (content) => {
    const attrs = new Map(content === null ? [] : [['content', content]]);
    const m = {
      name: 'viewport',
      hasAttribute: (k) => attrs.has(k),
      getAttribute: (k) => (attrs.has(k) ? attrs.get(k) : null),
      setAttribute: (k, v) => attrs.set(k, String(v)),
      removeAttribute: (k) => attrs.delete(k),
      remove: () => metas.splice(metas.indexOf(m), 1),
    };
    return m;
  };
  for (const content of contents) metas.push(meta(content));
  const window = {
    visualViewport: { width: visible, scale: 1 },
    innerWidth: visible,
    addEventListener() {},
  };
  const document = {
    querySelectorAll: () => [...metas],
    createElement: () => meta(null),
    head: { appendChild: (m) => metas.push(m) },
  };
  const run = ({ zoom = 1, pinch = false, render = 1 }) => {
    runInNewContext(
      zoomTemplate
        .replaceAll('$zoom', String(zoom))
        .replaceAll('$render', String(render))
        .replaceAll('$pinch', String(pinch)),
      { window, document, requestAnimationFrame: (fn) => fn(), Math },
    );
    return metas.length ? metas[metas.length - 1].getAttribute('content') : null;
  };
  return { run, metas, window };
}

const keys = (content) => Object.fromEntries(
  content.split(',').map((part) => part.trim().split('=')),
);

const ha = 'width=device-width, initial-scale=1, viewport-fit=cover';

test('a page at the device width keeps its layout width', () => {
  // A 1204 px wide slot at a render scale of 75% is a 903 px wide view.
  const page = zoomPage([ha], 903);
  const content = keys(page.run({ render: 0.75 }));
  assert.equal(content.width, '1204');
  assert.equal(content['initial-scale'], '0.75');
  assert.equal(content['minimum-scale'], '0.75');
  assert.equal(content['maximum-scale'], '0.75');
  assert.equal(content['viewport-fit'], 'cover');
});

test('the zoom level and the factor multiply', () => {
  // 1.2x on a 1204 px slot is a 1003 px layout, at any render scale.
  const page = zoomPage([ha], 602);
  const content = keys(page.run({ zoom: 1.2, render: 0.5 }));
  assert.equal(content['initial-scale'], '0.6');
  assert.equal(content.width, '1003');
});

test('a meta with a scale and no width counts as the device width', () => {
  const page = zoomPage(['initial-scale=1'], 903);
  assert.equal(keys(page.run({ render: 0.75 })).width, '1204');
});

test('a page with a fixed width is left to the WebView', () => {
  const page = zoomPage(['width=1024'], 903);
  assert.equal(page.run({ render: 0.75 }), 'width=1024');
});

test('a page with no viewport meta gets none', () => {
  const page = zoomPage([], 903);
  assert.equal(page.run({ render: 0.75 }), null);
  assert.equal(page.metas.length, 0);
});

test('with a zoom level a fixed width is rewritten, as without the factor', () => {
  const page = zoomPage(['width=1024'], 903);
  const content = keys(page.run({ zoom: 0.8, render: 0.75 }));
  assert.equal(content['initial-scale'], '0.6');
  assert.equal(content.width, '1505');
});

test('a second run reads the page\'s own meta, not the rewritten one', () => {
  const page = zoomPage([ha], 903);
  page.run({ render: 0.75 });
  const content = keys(page.run({ render: 0.75 }));
  assert.equal(content.width, '1204');
  assert.equal(content['viewport-fit'], 'cover');
});

test('the full resolution at 1x puts the page\'s meta back', () => {
  const page = zoomPage([ha], 903);
  page.run({ render: 0.75 });
  assert.equal(page.run({}), ha);
  assert.equal(page.window.__ksZoomApply, null);
});

test('without the factor the zoom level works as before', () => {
  const page = zoomPage([ha], 1204);
  const content = keys(page.run({ zoom: 0.8 }));
  assert.equal(content['initial-scale'], '0.8');
  assert.equal(content.width, '1505');
});

test('pinch to zoom relaxes the clamp at the scaled level', () => {
  const page = zoomPage([ha], 903);
  const content = keys(page.run({ pinch: true, render: 0.75 }));
  assert.equal(content['initial-scale'], '0.75');
  assert.equal(content['user-scalable'], 'yes');
});
