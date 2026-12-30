// Settings > Navigation on the remote admin: the Classic and Compass cards
// and the Compass layout map, mirroring the device's compass_settings.dart.
// The layout is stored in nav.compass_layout (see compass_layout.dart):
// a center view and up to two views on each side. Dashboard views repeat,
// each path once, and every other kind goes in once.
import { t } from './localization.js';
import { cmd, state } from './core.js';
import { modalShell } from './widgets.js';
import { dashboardField, loadDashboards, cachedDashboards, matchDashboard } from './dashboard_picker.js';

const KINDS = ['dashboard', 'native_dashboard', 'menu', 'music_library', 'calendar', 'todo', 'alarms', 'timers',
  'now_playing', 'camera', 'app_launcher', 'intercom', 'plugin_view'];
// Kinds a layout holds several of, each path or id once.
const MANY = new Set(['dashboard', 'native_dashboard', 'plugin_view']);
const SIDE_LIMIT = 2;

// Stroke icons in the nav rail's style, one per kind.
const ICONS = {
  menu: '<path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1"/><circle cx="15" cy="6" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="18" r="2"/>',
  dashboard: '<path d="M3 11 12 4l9 7M5 10v10h14V10"/>',
  native_dashboard: '<rect x="3" y="3" width="8" height="10" rx="1.5"/><rect x="13" y="3" width="8" height="6" rx="1.5"/><rect x="3" y="15" width="8" height="6" rx="1.5"/><path d="M17 13v8M13 17h8"/>',
  music_library: '<path d="M9 18V5l11-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="17" cy="16" r="3"/>',
  calendar: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
  todo: '<path d="M3 6.5l1.5 1.5L7.5 5M3 12.5l1.5 1.5 3-3M3 18.5l1.5 1.5 3-3M11 7h10M11 13h10M11 19h10"/>',
  alarms: '<circle cx="12" cy="13" r="8"/><path d="M12 9v4l2 2M5 3 2 6M19 3l3 3"/>',
  timers: '<circle cx="12" cy="13" r="8"/><path d="M12 9v4l2.5 2M9.5 2h5M12 2v3"/>',
  now_playing: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3"/>',
  camera: '<path d="M3 7h12v10H3zM15 10l6-3v10l-6-3"/>',
  app_launcher: '<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>',
  intercom: '<rect x="6" y="3" width="12" height="18" rx="2"/><circle cx="12" cy="14" r="3"/><path d="M10 7h4"/>',
  plugin_view: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 9h18M9 9v11"/>',
  add: '<path d="M12 5v14M5 12h14"/>',
};

function icon(kind, size = 18) {
  const span = document.createElement('span');
  span.className = 'compass-icon';
  span.innerHTML = `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[kind] || ''}</svg>`;
  return span;
}

function setting(key) {
  return (state.settings || []).find((o) => o.key === key)?.value;
}

// ── The stored layout ────────────────────────────────────────────────

function readView(json) {
  if (!json || typeof json !== 'object' || !KINDS.includes(json.kind)) return null;
  if (json.kind === 'camera' && !json.id) return null;
  if (json.kind === 'plugin_view' && !(typeof json.id === 'string' && json.id.trim() && json.id.includes('/'))) return null;
  if (json.kind === 'native_dashboard' && !(typeof json.path === 'string' && json.path.trim())) return null;
  return {
    kind: json.kind,
    path: (json.kind === 'dashboard' || json.kind === 'native_dashboard') && typeof json.path === 'string' ? json.path.trim() : '',
    id: (json.kind === 'camera' || json.kind === 'plugin_view') ? String(json.id).trim() : '',
  };
}

// The same rules as CompassLayout.decode: each kind once and each
// dashboard view once, the center first, a side cut at the limit.
export function decodeLayout(raw) {
  const empty = { center: { kind: 'dashboard', path: '', id: '' }, up: [], right: [], down: [], left: [] };
  // Nothing stored yet: Home Assistant in the center and the Menu on its
  // left, as on the device.
  if (!raw || !String(raw).trim()) {
    return { ...empty, left: [{ kind: 'menu', path: '', id: '' }] };
  }
  let map;
  try { map = JSON.parse(raw); } catch (_) { return empty; }
  if (!map || typeof map !== 'object') return empty;
  const seen = new Set();
  const center = readView(map.center) || empty.center;
  seen.add(viewKey(center));
  const side = (list) => {
    const out = [];
    for (const item of Array.isArray(list) ? list : []) {
      const view = readView(item);
      if (!view || seen.has(viewKey(view))) continue;
      seen.add(viewKey(view));
      if (out.length < SIDE_LIMIT) out.push(view);
    }
    return out;
  };
  return { center, up: side(map.up), right: side(map.right), down: side(map.down), left: side(map.left) };
}

// What makes two views the same view (CompassView.key): a dashboard view
// is its path, every other kind the kind alone.
function viewKey(v) {
  if (v.kind === 'plugin_view') return `${v.kind}:${v.id}`;
  return MANY.has(v.kind) ? `${v.kind}:${v.path}` : v.kind;
}

function encodeView(v) {
  return {
    kind: v.kind,
    ...((v.kind === 'dashboard' || v.kind === 'native_dashboard') ? { path: v.path } : {}),
    ...((v.kind === 'camera' || v.kind === 'plugin_view') ? { id: v.id } : {}),
  };
}

function encodeLayout(l) {
  return JSON.stringify({
    center: encodeView(l.center),
    up: l.up.map(encodeView), right: l.right.map(encodeView),
    down: l.down.map(encodeView), left: l.left.map(encodeView),
  });
}

function allViews(l) {
  return [l.center, ...l.up, ...l.right, ...l.down, ...l.left];
}

// Whether a kind is placed. Dashboard views never count: the layout holds
// several.
function holds(l, kind) {
  return !MANY.has(kind) && allViews(l).some((v) => v.kind === kind);
}

// Whether the dashboard view at `path` is placed, in another place than
// the view being replaced. No path stands for the one the kiosk starts on.
function pathTaken(l, path, replacing) {
  const resolve = (p) => p || homePath();
  return allViews(l).some((v) => v.kind === 'dashboard'
    && !(replacing && replacing.kind === 'dashboard' && replacing.path === v.path)
    && resolve(v.path) === resolve(path));
}

// ── Names ────────────────────────────────────────────────────────────

// The camera views, asked of the kiosk once: the stored configuration
// carries credentials, so the settings list only says it is set. Only views
// with cameras count, as in the kiosk menu: an empty one shows nothing.
let cameraList = null;
let cameraLoad = null;
function loadCameraViews() {
  cameraLoad ||= cmd('cameraGetConfig').then((r) => {
    const views = r?.ok && Array.isArray(r.data?.views) ? r.data.views : [];
    cameraList = views.filter((v) => v && v.id && Array.isArray(v.cameraIds) && v.cameraIds.length > 0);
    return cameraList;
  }).catch(() => { cameraList = []; return cameraList; }).finally(() => { cameraLoad = null; });
  return cameraLoad;
}
function cameraViews() {
  return cameraList || [];
}

// The kiosk's native dashboards, asked once like the camera views.
let nativeList = null;
let nativeLoad = null;
function loadNativeDashboards() {
  nativeLoad ||= cmd('dashboardList').then((r) => {
    nativeList = (r?.ok && Array.isArray(r.data) ? r.data : [])
      .sort((a, b) => String(a.title).localeCompare(String(b.title)));
    return nativeList;
  }).catch(() => { nativeList = []; return nativeList; }).finally(() => { nativeLoad = null; });
  return nativeLoad;
}
function nativeDashboards() {
  return nativeList || [];
}

function nativeCatalogEntries() {
  const cached = typeof cachedDashboards === 'function' ? (cachedDashboards() || []).filter((d) => d.native) : [];
  if (cached.length) {
    return cached.map((d) => ({
      path: String(d.path || '').replace(/^ks:\/\/dashboard\//, ''),
      title: d.title,
      views: Array.isArray(d.views) ? d.views : [],
    }));
  }
  return nativeDashboards().map((d) => ({
    path: d.path,
    title: d.title,
    views: Array.isArray(d.viewPaths) ? d.viewPaths.map((route) => ({ route, title: route })) : [],
  }));
}

function canonicalNativePath(path) {
  if (!path) return '';
  if (path.includes('/')) return path;
  const d = nativeCatalogEntries().find((x) => x.path === path);
  const first = d?.views?.[0]?.route;
  return first ? `${path}/${first}` : path;
}

// Whether the native dashboard view at `path` is placed, in another place
// than the view being replaced.
function nativeTaken(l, path, replacing) {
  const want = canonicalNativePath(path);
  if (!want) return false;
  return allViews(l).some((v) => v.kind === 'native_dashboard'
    && !(replacing && replacing.kind === 'native_dashboard' && replacing.path === v.path)
    && canonicalNativePath(v.path) === want);
}

let pluginViewList = null;
let pluginViewLoad = null;
function loadPluginViews() {
  pluginViewLoad ||= cmd('getPluginViews').then((r) => {
    pluginViewList = (r?.ok && Array.isArray(r.data) ? r.data : [])
      .filter((v) => v && v.id && v.enabled)
      .sort((a, b) => String(a.label || a.title).localeCompare(String(b.label || b.title)));
    return pluginViewList;
  }).catch(() => { pluginViewList = []; return pluginViewList; }).finally(() => { pluginViewLoad = null; });
  return pluginViewLoad;
}
function pluginViews() {
  return pluginViewList || [];
}

function pluginViewTaken(l, id, replacing) {
  return allViews(l).some((v) => v.kind === 'plugin_view' && v.id === id
    && !(replacing && replacing.kind === 'plugin_view' && replacing.id === v.id));
}

function homePath() {
  const url = String(setting('browser.start_url') || '');
  const base = String(setting('ha.url') || '').replace(/\/+$/, '');
  if (!base || !url.startsWith(base + '/')) return '';
  return url.slice(base.length + 1).split(/[?#]/)[0].replace(/\/+$/, '');
}

function viewLabel(v) {
  switch (v.kind) {
    case 'menu': return t('compassQuickControlsView', {}, 'Quick Controls');
    case 'dashboard': {
      if (!v.path) return t('compassHomeDashboard', {}, 'Home Assistant');
      const m = matchDashboard(cachedDashboards(), v.path);
      if (!m) return v.path;
      if (!m.view || m.dashboard.app || m.dashboard.builtIn || (m.dashboard.views || []).length < 2) return m.dashboard.title;
      return m.view.title;
    }
    case 'music_library': return t('libraryTitle', {}, 'Music Library');
    case 'calendar': return t('calendarTitle', {}, 'Calendar');
    case 'todo': return t('todoTitle', {}, 'To-do');
    case 'alarms': return t('alarmsTitle', {}, 'Alarms');
    case 'timers': return t('voiceTimersViewTitle', {}, 'Timers');
    case 'now_playing': return t('drawerNowPlaying', {}, 'Now Playing');
    case 'camera': return cameraViews().find((c) => c.id === v.id)?.name || t('drawerCameraView', {}, 'Camera View');
    case 'app_launcher': return t('compassAppLauncher', {}, 'App Launcher');
    case 'intercom': return t('drawerIntercom', {}, 'Intercom');
    case 'native_dashboard': {
      const m = typeof matchDashboard === 'function'
        ? matchDashboard(typeof cachedDashboards === 'function' ? cachedDashboards() : null, `ks://dashboard/${v.path}`)
        : null;
      if (m) {
        if (!v.path.includes('/') || !m.view || (m.dashboard.views || []).length < 2) return m.dashboard.title;
        return m.view.title;
      }
      const slug = String(v.path || '').split('/')[0];
      return nativeDashboards().find((d) => d.path === slug)?.title
        || t('compassKindNativeDashboard', {}, 'Native dashboard');
    }
    case 'plugin_view': {
      const found = pluginViews().find((p) => p.id === v.id);
      return found?.label || found?.title || t('compassKindPluginView', {}, 'Plugin view');
    }
  }
  return v.kind;
}

function kindLabel(kind) {
  if (kind === 'dashboard') return t('compassKindDashboard', {}, 'Home Assistant dashboard');
  if (kind === 'camera') return t('drawerCameraView', {}, 'Camera View');
  if (kind === 'native_dashboard') return t('compassKindNativeDashboard', {}, 'Native dashboard');
  if (kind === 'plugin_view') return t('compassKindPluginView', {}, 'Plugin view');
  return viewLabel({ kind, path: '', id: '' });
}

// Whether a kind is set up on the kiosk, from the settings the remote has.
// The Music Library's sources are the device's to know, so it is offered.
function configurable(kind) {
  switch (kind) {
    case 'now_playing': return setting('sendspin.player_active') === true;
    case 'camera': return cameraViews().length > 0;
    case 'native_dashboard': return nativeDashboards().length > 0;
    case 'plugin_view': return pluginViews().length > 0;
    case 'app_launcher': {
      let apps = [];
      try { apps = JSON.parse(setting('launcher.apps') || '[]') || []; } catch (_) {}
      return setting('launcher.enabled') === true && apps.length > 0;
    }
    case 'intercom': return setting('intercom.enabled') === true;
    case 'timers': return setting('timers.enabled') !== false;
    default: return true;
  }
}

function sideName(arm) {
  return {
    up: t('compassSideUp', {}, 'Up'), right: t('compassSideRight', {}, 'Right'),
    down: t('compassSideDown', {}, 'Down'), left: t('compassSideLeft', {}, 'Left'),
  }[arm];
}

// ── The layout map ───────────────────────────────────────────────────

export function compassLayoutRow(row, s, save) {
  row.classList.add('compass-layout-row');
  row.replaceChildren();
  let picked = null; // { arm, index } or 'center'
  const layout = () => decodeLayout(setting(s.key) ?? s.value);
  const store = async (l) => { await save(encodeLayout(l)); render(); };

  const hint = document.createElement('div');
  hint.className = 'compass-hint';
  hint.textContent = t('compassLayoutViewsHint', {}, 'Up to two views on each side. Add several Home Assistant dashboard views and one of each other kind. Tap a view to change it, the center one too.');
  const map = document.createElement('div');
  map.className = 'compass-map';
  const bar = document.createElement('div');
  bar.className = 'compass-bar';
  row.append(hint, map, bar);

  const tile = (view, place, cls = '') => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = `compass-tile ${cls}`;
    b.style.gridColumn = String(place.col + 1);
    b.style.gridRow = String(place.row + 1);
    const label = document.createElement('span');
    label.textContent = view ? viewLabel(view) : t('compassAddTile', {}, 'Add');
    b.append(icon(view ? view.kind : 'add', 17), label);
    const unset = view && view.kind !== 'menu' && (!configurable(view.kind)
      || (view.kind === 'plugin_view' && !pluginViews().some((p) => p.id === view.id)));
    if (unset) b.classList.add('unset');
    return b;
  };

  const add = async (arm) => {
    const titles = {
      up: t('compassAddAbove', {}, 'Add a view above'), down: t('compassAddBelow', {}, 'Add a view below'),
      left: t('compassAddLeft', {}, 'Add a view on the left'), right: t('compassAddRight', {}, 'Add a view on the right'),
    };
    const l = layout();
    const view = await pickView({ title: titles[arm], confirm: t('compassAddTile', {}, 'Add'), layout: l });
    if (!view || l[arm].length >= SIDE_LIMIT) return;
    l[arm] = [...l[arm], view];
    picked = { arm, index: l[arm].length - 1 };
    await store(l);
  };

  const replace = async (place) => {
    const l = layout();
    const old = place === 'center' ? l.center : l[place.arm][place.index];
    const view = await pickView({
      title: place === 'center' ? t('compassChangeCenter', {}, 'Change the center view')
        : t('compassReplaceTitle', { name: viewLabel(old) }, `Replace ${viewLabel(old)}`),
      confirm: t('compassReplace', {}, 'Replace'), layout: l, replacing: old,
    });
    if (!view) return;
    if (place === 'center') l.center = view;
    else l[place.arm][place.index] = view;
    await store(l);
  };

  const render = () => {
    const l = layout();
    map.replaceChildren();
    // The two arms, as grid items under the tiles. Each one ends at the
    // last view on its side, short of the Add tile.
    const across = document.createElement('i');
    across.className = 'compass-line across';
    across.style.gridColumn = `${3 - l.left.length} / ${4 + l.right.length}`;
    across.style.setProperty('--span', String(l.left.length + l.right.length + 1));
    const down = document.createElement('i');
    down.className = 'compass-line down';
    down.style.gridRow = `${3 - l.up.length} / ${4 + l.down.length}`;
    map.append(across, down);
    // The center in column 2, row 2, the sides running out from it.
    const center = tile(l.center, { col: 2, row: 2 }, 'center');
    if (picked === 'center') center.classList.add('picked');
    center.addEventListener('click', () => { picked = picked === 'center' ? null : 'center'; render(); });
    map.appendChild(center);
    const places = {
      up: (i) => ({ col: 2, row: 1 - i }), down: (i) => ({ col: 2, row: 3 + i }),
      right: (i) => ({ col: 3 + i, row: 2 }), left: (i) => ({ col: 1 - i, row: 2 }),
    };
    for (const arm of ['up', 'right', 'down', 'left']) {
      l[arm].forEach((view, index) => {
        const b = tile(view, places[arm](index));
        if (picked && picked.arm === arm && picked.index === index) b.classList.add('picked');
        b.addEventListener('click', () => {
          picked = picked && picked.arm === arm && picked.index === index ? null : { arm, index };
          render();
        });
        map.appendChild(b);
      });
      if (l[arm].length < SIDE_LIMIT) {
        const b = tile(null, places[arm](l[arm].length), 'add');
        b.addEventListener('click', () => add(arm));
        map.appendChild(b);
      }
    }

    // The bar acts on the picked view.
    bar.replaceChildren();
    if (picked && picked !== 'center' && !l[picked.arm][picked.index]) picked = null;
    if (!picked) return;
    const view = picked === 'center' ? l.center : l[picked.arm][picked.index];
    const info = document.createElement('div');
    info.className = 'compass-bar-info';
    const n = document.createElement('div'); n.className = 'name'; n.textContent = viewLabel(view);
    const d = document.createElement('div'); d.className = 'desc';
    d.textContent = picked === 'center' ? t('compassCenter', {}, 'Center')
      : picked.index === 0 ? t('compassFirstView', { side: sideName(picked.arm) }, `${sideName(picked.arm)}, first view`)
        : t('compassSecondView', { side: sideName(picked.arm) }, `${sideName(picked.arm)}, second view`);
    info.append(n, d);
    bar.appendChild(info);
    const button = (label, cls, onClick) => {
      const b = document.createElement('button');
      b.type = 'button'; b.className = cls; b.textContent = label;
      b.addEventListener('click', onClick);
      bar.appendChild(b);
    };
    if (picked !== 'center') {
      const { arm, index } = picked;
      const shift = async (by) => {
        const next = layout();
        const side = [...next[arm]];
        const [moved] = side.splice(index, 1);
        side.splice(index + by, 0, moved);
        next[arm] = side;
        picked = { arm, index: index + by };
        await store(next);
      };
      if (index > 0) button(t('compassMoveIn', {}, 'Move in'), 'btn-ghost', () => shift(-1));
      if (index < l[arm].length - 1) button(t('compassMoveOut', {}, 'Move out'), 'btn-ghost', () => shift(1));
    }
    const place = picked;
    button(t('compassReplace', {}, 'Replace'), 'btn-ghost', () => replace(place));
    if (place !== 'center') {
      button(t('compassRemove', {}, 'Remove'), 'btn-ghost compass-remove', async () => {
        const next = layout();
        next[place.arm] = next[place.arm].filter((_, i) => i !== place.index);
        picked = null;
        await store(next);
      });
    }
  };

  row.updateSetting = () => { render(); return true; };
  if (!cachedDashboards()) loadDashboards().then(render).catch(() => {});
  loadCameraViews().then(render);
  loadNativeDashboards().then(render);
  loadPluginViews().then(render);
  render();
  return row;
}

// ── Picking a view ───────────────────────────────────────────────────

// One row per kind, the dashboard field under the dashboard row and the
// camera views under the camera row when there is a choice. A kind the
// layout holds (other than the one being replaced) or one not set up on
// the kiosk cannot be picked. Dashboard views are the exception: the
// layout holds several, each one once. Resolves to the view, or null.
function pickView({ title, confirm, layout, replacing = null }) {
  return new Promise((resolve) => {
    if (!cameraList) loadCameraViews().then(() => paint());
    if (!nativeList) loadNativeDashboards().then(() => { native = startNative(); paint(); });
    if (typeof cachedDashboards === 'function' && !cachedDashboards() && typeof loadDashboards === 'function') {
      loadDashboards().then(() => { native = startNative(); paint(); }).catch(() => {});
    }
    if (typeof loadPluginViews === 'function') {
      loadPluginViews().then(() => { pluginView = startPluginView(); paint(); });
    }
    let kind = replacing ? replacing.kind : null;
    const defaultHaPath = () => {
      if (replacing?.kind === 'dashboard') return replacing.path;
      const start = typeof setting === 'function' ? String(setting('browser.start_url') || '').trim() : '';
      if ((typeof homePath === 'function' && homePath()) || !start.startsWith('ks:')) return '';
      const first = (typeof cachedDashboards === 'function' ? cachedDashboards() : []).find((d) => !d.native);
      const v = first?.views?.[0];
      return first ? (v?.route ? `${first.url_path}/${v.route}` : first.url_path || '') : '';
    };
    let path = defaultHaPath();
    // The native dashboard view: the one replaced while the kiosk still has
    // it. Otherwise the first view not placed yet. One that is gone is not in
    // the list, so the list would show another one and the gone one would be
    // saved again (issue #1785).
    const nativeEntries = () => (typeof nativeCatalogEntries === 'function'
      ? nativeCatalogEntries()
      : nativeDashboards().map((d) => ({ path: d.path, title: d.title, views: [] })));
    const nativeOptions = () => {
      const out = [];
      for (const d of nativeEntries()) {
        if (d.views && d.views.length) {
          for (const v of d.views) out.push(`${d.path}/${v.route}`);
        } else {
          out.push(d.path);
        }
      }
      return out;
    };
    const nativeExists = (target) => {
      if (!target) return false;
      const entries = nativeEntries();
      const loaded = !!nativeList || (typeof cachedDashboards === 'function' && !!cachedDashboards());
      if (!loaded) return true;
      const [slug, view] = String(target).split('/');
      const d = entries.find((x) => x.path === slug);
      if (!d) return false;
      if (!view || !(d.views && d.views.length)) return true;
      return d.views.some((v) => v.route === view);
    };
    const startNative = () => {
      if (replacing?.kind === 'native_dashboard' && nativeExists(replacing.path)) {
        return replacing.path;
      }
      const opts = nativeOptions();
      return opts.find((p) => !nativeTaken(layout, p, replacing)) || opts[0] || '';
    };
    let native = startNative();
    const startPluginView = () => {
      const list = typeof pluginViews === 'function' ? pluginViews() : [];
      const taken = typeof pluginViewTaken === 'function' ? pluginViewTaken : () => false;
      const loadedList = typeof pluginViewList !== 'undefined' ? pluginViewList : null;
      if (replacing?.kind === 'plugin_view'
        && (!loadedList || list.some((p) => p.id === replacing.id))) return replacing.id;
      return (list.find((p) => !taken(layout, p.id, replacing)) || list[0])?.id || '';
    };
    let pluginView = startPluginView();
    const views = cameraViews();
    let camera = replacing?.kind === 'camera' ? replacing.id
      : (views.find((v) => v.isDefault)?.id || views[0]?.id || '');
    const done = (value) => { shell.close(); resolve(value); };
    const shell = modalShell({ title, width: 520, onDismiss: () => done(null) });
    const list = document.createElement('div');
    list.className = 'compass-kinds';
    shell.body.appendChild(list);
    const ok = document.createElement('button');
    ok.className = 'btn-primary'; ok.textContent = confirm;
    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = t('commonCancel', {}, 'Cancel');
    shell.foot.append(cancel, ok);
    cancel.addEventListener('click', () => done(null));
    const result = () => {
      if (kind === 'dashboard') return pathTaken(layout, path, replacing) ? null : { kind, path, id: '' };
      if (kind === 'camera') return camera ? { kind, path: '', id: camera } : null;
      if (kind === 'native_dashboard') {
        return native && !nativeTaken(layout, native, replacing) ? { kind, path: native, id: '' } : null;
      }
      if (kind === 'plugin_view') {
        return pluginView && !pluginViewTaken(layout, pluginView, replacing) ? { kind, path: '', id: pluginView } : null;
      }
      return kind ? { kind, path: '', id: '' } : null;
    };
    ok.addEventListener('click', () => { const r = result(); if (r) done(r); });
    const paint = () => {
      list.replaceChildren();
      for (const k of KINDS) {
        const taken = k !== replacing?.kind && holds(layout, k);
        const ready = configurable(k);
        const label = document.createElement('label');
        label.className = 'compass-kind' + (taken || !ready ? ' off' : '') + (kind === k ? ' on' : '');
        const input = document.createElement('input');
        input.type = 'radio'; input.name = 'compass-kind'; input.checked = kind === k;
        input.disabled = taken || !ready;
        input.addEventListener('change', () => { kind = k; paint(); });
        const text = document.createElement('span');
        text.className = 'compass-kind-text';
        const n = document.createElement('span'); n.className = 'name'; n.textContent = kindLabel(k);
        text.appendChild(n);
        const sub = taken ? t('compassKindTaken', {}, 'Already placed')
          : !ready ? t('compassKindUnavailable', {}, 'Not set up on this kiosk')
            : k === 'dashboard' ? (kind === 'dashboard' && pathTaken(layout, path, replacing)
              ? t('compassKindTaken', {}, 'Already placed')
              : t('compassKindDashboardHint', {}, 'Any view, Custom Pages and app pages'))
              : k === 'native_dashboard' ? (kind === 'native_dashboard' && nativeTaken(layout, native, replacing)
                ? t('compassKindTaken', {}, 'Already placed')
                : t('compassKindNativeDashboardHint', {}, 'As many as the layout has room for'))
              : k === 'plugin_view' ? (kind === 'plugin_view' && pluginViewTaken(layout, pluginView, replacing)
                ? t('compassKindTaken', {}, 'Already placed')
                : t('compassKindPluginViewHint', {}, 'Views from enabled plugins')) : '';
        if (sub) { const d = document.createElement('span'); d.className = 'desc'; d.textContent = sub; text.appendChild(d); }
        label.append(icon(k, 20), text, input);
        list.appendChild(label);
        if (k === 'dashboard' && kind === 'dashboard') {
          const holder = document.createElement('div');
          holder.className = 'compass-kind-extra';
          const field = dashboardField({
            value: path || homePath(),
            title: kindLabel('dashboard'),
            onPick: (p) => { path = p; paint(); },
          });
          holder.appendChild(field.el);
          list.appendChild(holder);
        }
        if (k === 'native_dashboard' && kind === 'native_dashboard') {
          const holder = document.createElement('div');
          holder.className = 'compass-kind-extra';
          const field = dashboardField({
            value: native ? `ks://dashboard/${native}` : '',
            title: kindLabel('native_dashboard'),
            native: 'only',
            onPick: (p) => { native = String(p || '').replace(/^ks:\/\/dashboard\//, ''); paint(); },
          });
          holder.appendChild(field.el);
          list.appendChild(holder);
        }
        if (k === 'camera' && kind === 'camera' && views.length > 1) {
          const holder = document.createElement('div');
          holder.className = 'compass-kind-extra';
          const select = document.createElement('select');
          select.className = 'field';
          for (const v of views) {
            const o = document.createElement('option');
            o.value = v.id; o.textContent = v.name || v.id; o.selected = v.id === camera;
            select.appendChild(o);
          }
          select.addEventListener('change', () => { camera = select.value; });
          holder.appendChild(select);
          list.appendChild(holder);
        }
        if (k === 'plugin_view' && kind === 'plugin_view') {
          const holder = document.createElement('div');
          holder.className = 'compass-kind-extra';
          const select = document.createElement('select');
          select.className = 'field';
          for (const pv of pluginViews()) {
            const o = document.createElement('option');
            o.value = pv.id; o.textContent = pv.label || pv.title || pv.id; o.selected = pv.id === pluginView;
            select.appendChild(o);
          }
          select.addEventListener('change', () => { pluginView = select.value; paint(); });
          holder.appendChild(select);
          list.appendChild(holder);
        }
      }
      ok.disabled = !result();
    };
    paint();
  });
}
