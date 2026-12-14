import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

// Home Assistant's light or dark set on this device only (issue #1101).
const source = readFileSync(new URL(
  '../lib/managers/browser/color_scheme_script.dart', import.meta.url,
), 'utf8');
const template = source
  .match(/String haColorSchemeJs\(\{required bool\? dark\}\) =>\s*'''([\s\S]*?)''';/)[1]
  .replace(/\\\\/g, '\\');

// A stand-in for the OS answer to prefers-color-scheme, which can flip.
function nativeLists(osDark) {
  const lists = [];
  const matchMedia = (query) => {
    const list = new EventTarget();
    list.media = query;
    const want = /dark/i.test(query);
    Object.defineProperty(list, 'matches', {
      get: () => /prefers-color-scheme/.test(query) && osDark.value === want,
    });
    lists.push(list);
    return list;
  };
  const flip = (next) => {
    osDark.value = next;
    for (const list of lists) list.dispatchEvent(new Event('change'));
  };
  return { matchMedia, flip };
}

// Home Assistant's element class, reduced to the theme step: it records
// what each apply saw, and keeps the profile's choice in hass.selectedTheme.
function haElement(selectedTheme) {
  class HomeAssistant {
    constructor() {
      this.hass = { selectedTheme, themes: {} };
      this.applied = [];
    }
    _applyTheme(darkPreferred) {
      const theme = this.hass.selectedTheme;
      const dark = theme?.dark === undefined ? darkPreferred : theme.dark;
      this.applied.push({ darkPreferred, sawDark: theme?.dark, dark });
      // HA replaces hass while applying, as _updateHass does.
      this.hass = { ...this.hass, themes: { darkMode: dark } };
    }
  }
  return HomeAssistant;
}

// Home Assistant's loading screen, reduced to what the script touches: its
// inline style and the <source> that picks the footer logo.
function launchScreen() {
  const props = new Map();
  const source = { media: '(prefers-color-scheme: dark)' };
  return {
    source,
    style: {
      setProperty: (name, value, priority) => props.set(name, [value, priority]),
      removeProperty: (name) => props.delete(name),
    },
    props,
    querySelectorAll: (sel) => (sel === 'source[media]' ? [source] : []),
  };
}

// [launch] 'parsed' has the loading screen in the document when the script
// runs, 'later' adds it with parse(), as a document-start script sees it.
async function page({
  dark, ha = true, profile = { theme: 'default' }, os = false,
  launch = 'none', readyState = 'loading',
}) {
  const osDark = { value: os };
  const { matchMedia, flip } = nativeLists(osDark);
  const HomeAssistant = haElement(profile);
  const el = ha ? new HomeAssistant() : null;
  let defined;
  const customElements = {
    whenDefined: () => new Promise((resolve) => { defined = resolve; }),
    get: () => HomeAssistant,
  };
  const screen = launchScreen();
  let inDocument = launch === 'parsed';
  const observers = [];
  class MutationObserver {
    constructor(callback) { this.callback = callback; }
    observe() { observers.push(this); }
    disconnect() { observers.splice(observers.indexOf(this), 1); }
  }
  const window = { matchMedia, customElements, MutationObserver };
  const loaded = [];
  const document = {
    readyState,
    querySelector: (sel) => (sel === 'home-assistant' ? el : null),
    getElementById: (id) => (id === 'ha-launch-screen' && inDocument ? screen : null),
    addEventListener: (type, fn) => { if (type === 'DOMContentLoaded') loaded.push(fn); },
  };
  const run = (value) => runInNewContext(
    template.replace("${dark ?? 'null'}", String(value)),
    { window, document, customElements, EventTarget, Event, MutationObserver },
  );
  run(dark);
  // The element gets defined after the document-start script ran.
  defined?.();
  await new Promise((resolve) => setTimeout(resolve, 0));
  // The parser adds the loading screen, or takes it out as the frontend does.
  const parse = (present = true) => {
    inDocument = present;
    for (const observer of [...observers]) observer.callback([]);
  };
  const finish = () => { for (const fn of loaded) fn(); };
  return { window, el, flip, run, screen, parse, finish, observers };
}

test('a Home Assistant page answers with the kiosk state', async () => {
  const { window } = await page({ dark: true, os: false });
  assert.equal(window.matchMedia('(prefers-color-scheme: dark)').matches, true);
  assert.equal(window.matchMedia('(prefers-color-scheme: light)').matches, false);
});

test('other pages and queries keep the real answer', async () => {
  const other = await page({ dark: true, ha: false, os: false });
  assert.equal(other.window.matchMedia('(prefers-color-scheme: dark)').matches, false);
  const { window } = await page({ dark: true });
  assert.equal(window.matchMedia('(max-width: 600px)').matches, false);
});

test('null leaves the answer and its changes to the device', async () => {
  const { window, flip } = await page({ dark: null, os: false });
  const list = window.matchMedia('(prefers-color-scheme: dark)');
  const seen = [];
  list.addEventListener('change', (e) => seen.push(e.matches));
  assert.equal(list.matches, false);
  flip(true);
  assert.equal(list.matches, true);
  assert.deepEqual(seen, [true]);
});

test('the device flipping is ignored while the kiosk sets the scheme', async () => {
  const { window, flip } = await page({ dark: false, os: false });
  const list = window.matchMedia('(prefers-color-scheme: dark)');
  let fired = 0;
  list.addEventListener('change', () => fired++);
  flip(true);
  assert.equal(list.matches, false);
  assert.equal(fired, 0);
});

test('a profile set to Light renders dark without being changed', async () => {
  const profile = { theme: 'default', dark: false };
  const { el } = await page({ dark: true, profile });
  el._applyTheme(false);
  assert.deepEqual(el.applied, [{ darkPreferred: true, sawDark: undefined, dark: true }]);
  // The profile choice is back on the hass the element now holds.
  assert.equal(el.hass.selectedTheme, profile);
  assert.deepEqual(profile, { theme: 'default', dark: false });
});

test('with no kiosk state the profile choice holds', async () => {
  const { el } = await page({ dark: null, profile: { theme: 'default', dark: false } });
  el._applyTheme(true);
  assert.deepEqual(el.applied, [{ darkPreferred: true, sawDark: false, dark: false }]);
});

test('a live switch re-renders and fires change', async () => {
  const { window, el } = await page({
    dark: true, profile: { theme: 'default', dark: false }, os: true,
  });
  const list = window.matchMedia('(prefers-color-scheme: dark)');
  const seen = [];
  list.addEventListener('change', (e) => seen.push(e.matches));
  window.__ksHaScheme(false);
  assert.deepEqual(seen, [false]);
  assert.equal(el.applied.at(-1).dark, false);
  // Back to Home Assistant: the profile says Light again, whatever the OS.
  window.__ksHaScheme(null);
  assert.deepEqual(seen, [false, true]);
  assert.equal(el.applied.at(-1).dark, false);
  assert.equal(el.applied.at(-1).sawDark, false);
});

test('the same state again stays quiet', async () => {
  const { window, el } = await page({ dark: true });
  window.__ksHaScheme(true);
  assert.equal(el.applied.length, 0);
});

test('a second run keeps the first install', async () => {
  const { window, run } = await page({ dark: true });
  const set = window.__ksHaScheme;
  const matchMedia = window.matchMedia;
  run(false);
  assert.equal(window.__ksHaScheme, set);
  assert.equal(window.matchMedia, matchMedia);
});

// The loading screen is plain CSS, so it is set directly (issue #1931).
const darkColors = {
  'background-color': ['var(--primary-background-color, #111111)', 'important'],
  color: ['var(--primary-text-color, #e1e1e1)', 'important'],
};
const lightColors = {
  'background-color': ['var(--primary-background-color, #fafafa)', 'important'],
  color: ['var(--primary-text-color, #212121)', 'important'],
};

test('the loading screen turns dark as soon as it is parsed', async () => {
  const { screen, parse } = await page({ dark: true, os: false, launch: 'later' });
  assert.equal(screen.props.size, 0);
  parse();
  assert.deepEqual(Object.fromEntries(screen.props), darkColors);
  // The footer logo's dark version, whatever the device says.
  assert.equal(screen.source.media, '(min-width: 0px)');
});

test('the loading screen turns light on a dark device', async () => {
  const { screen, parse } = await page({ dark: false, os: true, launch: 'later' });
  parse();
  assert.deepEqual(Object.fromEntries(screen.props), lightColors);
  assert.equal(screen.source.media, '(max-width: -1px)');
});

test('with no kiosk state the loading screen is left alone', async () => {
  const { screen, parse, finish } = await page({ dark: null, launch: 'later' });
  parse();
  finish();
  assert.equal(screen.props.size, 0);
  assert.equal(screen.source.media, '(prefers-color-scheme: dark)');
  assert.equal(screen.source.__ksMedia, undefined);
});

test('a live switch reaches the loading screen', async () => {
  const { window, screen } = await page({ dark: true, launch: 'parsed' });
  assert.deepEqual(Object.fromEntries(screen.props), darkColors);
  window.__ksHaScheme(false);
  assert.deepEqual(Object.fromEntries(screen.props), lightColors);
  assert.equal(screen.source.media, '(max-width: -1px)');
  // Back to Home Assistant: its own CSS decides again.
  window.__ksHaScheme(null);
  assert.equal(screen.props.size, 0);
  assert.equal(screen.source.media, '(prefers-color-scheme: dark)');
  window.__ksHaScheme(true);
  assert.deepEqual(Object.fromEntries(screen.props), darkColors);
  assert.equal(screen.source.media, '(min-width: 0px)');
});

test('the parser is watched only until the document is parsed', async () => {
  const { observers, finish, screen, parse } = await page({ dark: true, launch: 'later' });
  assert.equal(observers.length, 1);
  finish();
  assert.equal(observers.length, 0);
  // A page with no loading screen was never touched.
  assert.equal(screen.props.size, 0);
  parse();
  assert.equal(screen.props.size, 0);
});

test('a script that runs late still sets the loading screen', async () => {
  const { observers, screen } = await page({
    dark: true, launch: 'parsed', readyState: 'interactive',
  });
  assert.equal(observers.length, 0);
  assert.deepEqual(Object.fromEntries(screen.props), darkColors);
});

test('a switch after the frontend removed the loading screen is harmless', async () => {
  const { window, parse, screen } = await page({ dark: true, launch: 'parsed' });
  parse(false);
  window.__ksHaScheme(false);
  assert.deepEqual(Object.fromEntries(screen.props), darkColors);
});
