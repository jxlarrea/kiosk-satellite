import { isHeadless, tabHidden } from './headless.js';
import { navigationText, t, localizeNavigation, settingsPageText } from './localization.js';
import { readRoute, routeHash, routeSlug } from './routes.js';
import { loadCameras } from './cameras.js';
import { $, state } from './core.js';
import { loadAboutInfo, loadDeviceInfo } from './device.js';
import { loadFiles } from './files.js';
import { fleetShown } from './fleetsync.js';
import { intercomShown } from './intercom.js';
import { alarmsShown } from './alarms.js';
import { calendarShown } from './calendar.js';
import { refreshTodoPage } from './todo.js';
import { refreshUsersPage } from './users.js';
import { timersShown } from './timers.js';
import { loadGestures } from './gestures.js';
import { subpageIcon } from './icons.js';
import { loadLogs } from './logs.js';
import { loadPlugins } from './plugins.js';
import { overviewShown } from './overview.js';
import {
  updateAmbientDisplayNotice,
  updateBrightnessGrantNotices,
} from './panels.js';
import {
  SEARCH_CATEGORY_TABS, clearSearchReturnTab, searchReturnTab, subpageHint,
} from './search.js';

/* ---- Tabs ---- */
// Addressable, because this is a page in a browser and behaves like one: the
// tab lives in the URL, so a reload keeps you where you were, Back goes back,
// and #settings can be bookmarked or handed to someone. Everything is served
// from one root, so without this a reload always dumped you on the dashboard.
export const TABS = ['dashboard', 'nativedashboards', 'navigation', 'groundcontrol', 'users', 'homeassistant', 'esphome', 'voicesatellite', 'browser', 'kiosk', 'lockdown', 'home', 'launcher', 'screenaudio', 'screensaver',
  'camera', 'sendspin', 'cameras', 'dlna', 'intercom', 'alarms', 'calendar', 'todo', 'timers', 'files', 'gestures', 'leds', 'device', 'fleet', 'plugins', 'about', 'logs'];
// A page's title, by what is left on it on a device without a screen.
export function tabTitle(tab) {
  return isHeadless() && tab === 'screenaudio' ? 'Audio' : TAB_TITLES[tab];
}
// Old bookmarks from before the tabs were consolidated keep landing
// somewhere sensible.
export const LEGACY_TABS = { screen: 'screenaudio', audio: 'screenaudio', remote: 'device', console: 'logs', btproxy: 'esphome', mqtt: 'esphome' };
export const TAB_TITLES = {
  dashboard: 'Overview', nativedashboards: 'Native Dashboards', navigation: 'Navigation', groundcontrol: 'Ground Control', users: 'Users & Roles', browser: 'Web Browsing',
  kiosk: 'Kiosk Mode', lockdown: 'Lockdown Mode', launcher: 'App Launcher', home: 'Home Launcher', screenaudio: 'Screen & Audio', screensaver: 'Screensaver',
  camera: 'Camera',
  homeassistant: 'Home Assistant',
  voicesatellite: 'Voice Satellite',
  cameras: 'Camera Streams',
  sendspin: 'Media Player',
  dlna: 'DLNA Renderer', intercom: 'Intercom', alarms: 'Alarms', calendar: 'Calendar', todo: 'To-do', timers: 'Timers', esphome: 'ESPHome',
  files: 'File Manager', gestures: 'Gestures', leds: 'LED Control',
  device: 'Device', fleet: 'Fleet Management', plugins: 'Plugin Manager', about: 'About', logs: 'Logs',
};

// The row that opens a second-level page (One UI, and what the device does
// with the same `subpage` field). The page's panel is parked on the tab
// rather than inline, so opening it can hide the rest of the tab and the
// search can still find its rows under #tab-<name>. Module scope because
// the Voice Satellite page places entry rows of its own.
export function subpageEntry(tab, sub, { iconName = sub } = {}) {
  const row = document.createElement('div');
  row.className = 'row subpage-entry';
  row.dataset.subpageEntry = sub;
  // The page's glyph ahead of the name, the same one its title wears, so
  // the row and the page it opens answer to each other.
  const icon = subpageIcon(iconName);
  const info = document.createElement('div');
  info.className = 'info';
  const name = document.createElement('div');
  name.className = 'name';
  name.textContent = settingsPageText(tab, sub);
  const desc = document.createElement('div');
  desc.className = 'desc';
  const category = Object.keys(SEARCH_CATEGORY_TABS)
    .find((c) => SEARCH_CATEGORY_TABS[c] === tab);
  desc.textContent = settingsPageText(tab, subpageHint(category, sub));
  info.append(name, desc);
  const chev = document.createElement('span');
  chev.className = 'chev';
  chev.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"'
    + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
    + '<path d="m9 18 6-6-6-6"/></svg>';
  row.append(icon, info, chev);
  row.addEventListener('click', () => showTab(`${tab}/${sub}`));
  return row;
}

// Show (or leave) a tab's second-level page. Returns the subpage actually
// opened: a name with no panel behind it — a stale bookmark, or a hash typed
// before loadSettings() built the panels — falls back to the tab itself.
export function applySubpageView(tab, sub) {
  const tabEl = document.getElementById(`tab-${tab}`);
  if (!tabEl) return '';
  const panels = tabEl.querySelectorAll(':scope > .subpage');
  let shown = '';
  panels.forEach((p) => {
    const open = !!sub && (p.dataset.subpage === sub || routeSlug(p.dataset.subpage) === sub);
    p.classList.toggle('open', open);
    if (open) shown = p.dataset.subpage;
  });
  tabEl.classList.toggle('sub-open', !!shown);
  return shown;
}

// The tab the page is on, subpage included ('homeassistant/User Interface').
// Read back when a re-render has to restore the view, and by the search when
// it needs somewhere to return to.
export let currentPath = 'dashboard';

// Cross-module writes to an imported let are a TypeError under ES modules;
// the one outside writer (loadSettings retreating from a stale subpage)
// goes through this instead.
export function setCurrentPath(path) { currentPath = path; }

// The hash showTab last left in the address bar. Back fires both popstate
// and hashchange, and only the first of them has a page to change.
let routedHash = '';

// Back, Forward and an address typed by hand.
export function followRoute() {
  if (document.getElementById('app')?.classList.contains('hidden')) return;
  if (location.hash === routedHash) return;
  showTab(readRoute(), { push: false });
}

// Where the parent page was scrolled to when a second-level page opened over
// it. Coming back lands on the entry row that was tapped instead of at the
// top of a long page, which is where the browser would otherwise leave it:
// hiding the parent's cards collapses the page and the scroll goes with them.
export let subpageReturnScroll = 0;

export function showTab(name, { push = true, refresh = true } = {}) {
  // Picking a tab while searching leaves the search: clear the field so the
  // results do not linger under a pane the person just chose over them.
  const search = document.getElementById('settingsSearch');
  if (search && search.value && $('#sidebar').classList.contains('searching')) {
    search.value = '';
    $('#sidebar').classList.remove('searching');
    document.querySelector('.side-search')?.classList.remove('has-text');
    clearSearchReturnTab();
  }
  // A second-level page rides in the path after its tab, so it is addressable
  // like everything else here: reloadable, bookmarkable, and left by the
  // browser's own Back.
  const slash = name.indexOf('/');
  let sub = slash < 0 ? '' : name.slice(slash + 1);
  name = slash < 0 ? name : name.slice(0, slash);
  name = LEGACY_TABS[name] || name;
  // A page this device does not have: hidden for a device without a
  // screen, or by its own nav entry (LED Control without lights).
  const navHidden = document.querySelector(`#tabs button[data-tab="${name}"]`)
    ?.classList.contains('hidden');
  const tab = TABS.includes(name) && !tabHidden(name) && !navHidden ? name : 'dashboard';
  if (tab !== name) sub = '';
  document.querySelectorAll('#tabs button').forEach((b) =>
    b.classList.toggle('active', b.dataset.tab === tab));
  document.querySelectorAll('.tab').forEach((t) =>
    t.classList.toggle('active', t.id === `tab-${tab}`));
  // Captured before the view changes: opening a page hides the parent's
  // cards, which collapses the document and takes the scroll with it.
  const scroller = document.scrollingElement || document.documentElement;
  const wasTab = currentPath.split('/')[0];
  const wasSub = currentPath.slice(wasTab.length + 1);
  const sameTab = wasTab === tab;
  if (sameTab && !wasSub && sub) subpageReturnScroll = scroller.scrollTop;
  sub = applySubpageView(tab, sub);
  if (sub || !sameTab) {
    // A page opens at its top: a second-level page however far down its
    // entry row sat, and a freshly picked tab however far the last one was
    // scrolled (its content is gone, so the offset means nothing here).
    scroller.scrollTop = 0;
  } else if (wasSub) {
    const back = subpageReturnScroll;
    subpageReturnScroll = 0;
    // After the frame that puts the parent's cards back, or there is
    // nothing tall enough to scroll to yet.
    requestAnimationFrame(() => { scroller.scrollTop = back; });
  }
  currentPath = sub ? `${tab}/${sub}` : tab;
  const titleEl = $('#pageTitle');
  if (sub) {
    // Second level: the page wears the entry row's title behind a back
    // arrow, the shape the device's app bar takes.
    titleEl.textContent = ['plugins', 'fleet', 'users'].includes(tab) ? [...document.querySelectorAll(`#tab-${tab} > .subpage`)].find(p => p.dataset.subpage === sub)?.dataset.title || sub : settingsPageText(tab, sub);
    const back = document.createElement('button');
    back.type = 'button';
    back.className = 'title-back';
    back.setAttribute('aria-label', t('commonBack'));
    back.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"'
      + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      + '<path d="M19 12H5"/><path d="m12 19-7-7 7-7"/></svg>';
    back.addEventListener('click', () => showTab(tab));
    // Then the entry row's glyph, bare, the way a tab's title wears the
    // nav rail's.
    titleEl.prepend(back, subpageIcon(tab === 'plugins' ? 'Plugins' : sub));
  } else {
    // The nav rail's glyph, bare, same drawing, no disc.
    titleEl.textContent = navigationText(tabTitle(tab));
    const glyph = document.querySelector(`#tabs button[data-tab="${tab}"] svg`);
    if (glyph) titleEl.prepend(glyph.cloneNode(true));
  }
  const canonical = routeHash(currentPath);
  if (readRoute() !== canonical) {
    // pushState, never location.hash: Safari 27 reloads the whole page on
    // a fragment navigation. Back and Forward arrive through popstate.
    if (push) history.pushState(null, '', '#' + canonical);
    else history.replaceState(null, '', '#' + canonical);
  }
  routedHash = location.hash;
  document.dispatchEvent(new CustomEvent('ks-route'));
  // Nothing on the Overview is a setting: it is re-read on every visit.
  if (tab === 'dashboard' && !sameTab) overviewShown();
  if (tab === 'logs') loadLogs();
  if (tab === 'files') loadFiles();
  if (tab === 'gestures') loadGestures();
  if (tab === 'cameras') loadCameras();
  if (tab === 'device') loadDeviceInfo();
  // The fleet is other kiosks' state: re-read on every visit and polled
  // while the page stays open.
  if (tab === 'fleet') fleetShown();
  // The roster is other kiosks' state too: same treatment.
  if (tab === 'intercom') intercomShown();
  // The alarms move on the kiosk too (a ring, a snooze): re-read on a visit.
  if (tab === 'alarms') alarmsShown();
  if (tab === 'calendar') calendarShown();
  // The lists are Home Assistant's: read again on a visit.
  if (tab === 'todo') refreshTodoPage();
  if (tab === 'users' && (!sameTab || !sub)) refreshUsersPage();
  if (tab === 'timers') timersShown();
  if (tab === 'plugins' && refresh && !sameTab) loadPlugins();

  if (tab === 'about') loadAboutInfo();
  // Both notices track something changed on the tablet in Android's own
  // settings, so opening the tab is the moment to re-ask rather than
  // trusting whatever was true when the page loaded.
  if (tab === 'screenaudio') {
    updateBrightnessGrantNotices();
    updateAmbientDisplayNotice();
  }
}

// Mobile drawer: the hamburger toggles the nav in/out; the backdrop and picking
// a tab close it. On wide screens the nav is a normal bar and these are inert
// (the .open/.show styles live only inside the mobile media query).
export function setNav(open) {
  $('#sidebar').classList.toggle('open', open);
  $('#navBackdrop').classList.toggle('show', open);
  $('#navToggle').setAttribute('aria-expanded', open ? 'true' : 'false');
}
$('#navToggle').addEventListener('click', () =>
  setNav(!$('#tabs').classList.contains('open')));
$('#navBackdrop').addEventListener('click', () => setNav(false));

export function refreshNavigationText() {
  localizeNavigation();
  const title = document.getElementById('pageTitle');
  if (!title) return;
  if (searchReturnTab) {
    title.textContent = t('settingsSearchResults');
  } else if ((currentPath.startsWith('esphome/') || currentPath.startsWith('device/') || currentPath.startsWith('homeassistant/') || currentPath.startsWith('screenaudio/') || currentPath.startsWith('screensaver/') || currentPath.startsWith('fleet/') || currentPath.startsWith('users/') || currentPath.startsWith('about/'))) {
    for (const node of title.childNodes) {
      if (node.nodeType === Node.TEXT_NODE) {
        if (currentPath.startsWith('fleet/') || currentPath.startsWith('users/')) {
          const [subTab, subKey] = [currentPath.split('/')[0], currentPath.slice(currentPath.indexOf('/') + 1)];
          node.textContent = [...document.querySelectorAll(`#tab-${subTab} > .subpage`)].find(p => p.dataset.subpage === subKey)?.dataset.title || subKey;
        } else {
          node.textContent = settingsPageText(currentPath.split('/')[0], currentPath.slice(currentPath.indexOf('/') + 1));
        }
      }
    }
  } else if (!currentPath.includes('/')) {
    // Preserve the icon already attached by showTab.
    for (const node of title.childNodes) {
      if (node.nodeType === Node.TEXT_NODE) node.textContent = navigationText(tabTitle(currentPath));
    }
  }
  title.querySelector('.title-back')?.setAttribute('aria-label', t('commonBack'));
}

/* The nav's icon discs cycle the four brand accents down the list, so
   neighbors never share a color. Painted from the entries actually shown
   rather than fixed in the markup: a device without a screen hides whole
   pages and LED Control only shows where there are lights, and fixed
   colors left two neighbors alike. Overview starts the cycle on d4. */
function paintNavDiscs() {
  const shown = [...document.querySelectorAll('#tabs > button, #tabs .nav-group > button')]
    .filter((b) => getComputedStyle(b).display !== 'none');
  shown.forEach((button, i) => {
    const disc = button.querySelector('.disc');
    if (!disc) return;
    const want = `d${((i + 3) % 4) + 1}`;
    if (disc.classList.contains(want)) return;
    disc.classList.remove('d1', 'd2', 'd3', 'd4');
    disc.classList.add(want);
  });
}
{
  const nav = document.getElementById('tabs');
  if (nav) {
    paintNavDiscs();
    new MutationObserver(paintNavDiscs).observe(nav,
      { attributes: true, attributeFilter: ['class'], subtree: true });
    new MutationObserver(paintNavDiscs).observe(document.documentElement,
      { attributes: true, attributeFilter: ['data-headless'] });
  }
}
