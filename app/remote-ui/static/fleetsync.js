import { fleetStatusText, profileName } from './fleet-messages.js';
import { fleetText, voiceText, t, navigationText, localizeSetting, pluginError } from './localization.js';
import { groundControlTag } from './ground_control.js';
import { watchUpdates } from './live.js';
import { cmd, state } from './core.js';
import { settingRow } from './rows.js';
import { SEARCH_CATEGORY_TABS, jumpToResult } from './search.js';
import { applySubpageView, currentPath, refreshNavigationText, setCurrentPath, showTab } from './tabs.js';
import { SUBPAGE_ICONS } from './icons.js';
import { banner, hintRow, messageBox, localizedMessageBox, modalShell, showToast } from './widgets.js';

/* ---- Fleet Management ----
   One kiosk leads, the others follow. Everything on this tab is drawn from
   the device's fleetStatus command (the same shape the device's own page
   draws) and redrawn on the fleetsync event the device pushes over the
   socket. An invitation is answered here, on Overview or on the kiosk
   screen. */

const DOCS_URL = 'https://kiosksatellite.com/docs/fleet/';

let status = null;
let busy = false;

const byKey = (key) => (state.settings || []).find((s) => s.key === key);

async function loadStatus() {
  try {
    const r = await cmd('fleetStatus');
    if (r.ok) { status = r.data; state.fleetSync = status; }
  } catch (_) {}
  return status;
}

/* ---- pieces ---- */

const titled = (title) => {
  const h = document.createElement('h2');
  h.className = 'card-title';
  h.textContent = title;
  const card = document.createElement('div');
  card.className = 'card';
  return [h, card];
};

function tag(text, kind = '') {
  const t = document.createElement('span');
  t.className = 'tag' + (kind ? ' ' + kind : '');
  t.textContent = text;
  return t;
}

// A row with a name and a description, nothing trailing yet.
function infoRow(name, desc) {
  const row = document.createElement('div');
  row.className = 'row';
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = name;
  info.querySelector('.desc').textContent = desc;
  row.appendChild(info);
  return row;
}

// A kiosk row: the name on its own line, the address and its tags on the
// second. The switcher's shape.
function kioskRow({ name, address, version, tags = [], dim = false }) {
  const row = document.createElement('div');
  row.className = 'row fleet-row' + (dim ? ' dim' : '');
  const info = document.createElement('div');
  info.className = 'info';
  const nameEl = document.createElement('div');
  nameEl.className = 'name';
  const nameText = document.createElement('span');
  nameText.textContent = name || address;
  nameEl.appendChild(nameText);
  const desc = document.createElement('div');
  desc.className = 'desc';
  if (address) {
    const ip = document.createElement('span');
    ip.textContent = address;
    desc.appendChild(ip);
  }
  if (version) desc.appendChild(tag(version, ''));
  for (const t of tags) desc.appendChild(t);
  info.append(nameEl, desc);
  row.appendChild(info);
  return row;
}

function button(label, cls, onClick) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = cls;
  b.textContent = label;
  b.style.flexShrink = '0';
  b.addEventListener('click', onClick);
  return b;
}

async function run(name, params = {}, { reload = true } = {}) {
  if (busy) return null;
  busy = true;
  let out;
  try { out = await cmd(name, params); }
  catch (_) { out = { ok: false, error: fleetText('The device did not answer.') }; }
  busy = false;
  if (!out.ok) showToast({ title: fleetText('Fleet Management'), message: fleetStatusText(out.error || ''), kind: 'error' });
  if (reload) { await loadStatus(); renderFleetPage({ fetch: false }); }
  return out;
}

// The overflow menu on a follower row: a popover under its button.
function popmenu(anchor, items) {
  document.querySelectorAll('.popmenu').forEach((m) => m.remove());
  const menu = document.createElement('div');
  menu.className = 'popmenu';
  for (const it of items) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = it.label;
    if (it.danger) b.classList.add('danger');
    b.addEventListener('click', () => { menu.remove(); it.run(); });
    menu.appendChild(b);
  }
  document.body.appendChild(menu);
  const r = anchor.getBoundingClientRect();
  const w = menu.offsetWidth;
  menu.style.top = `${r.bottom + window.scrollY + 4}px`;
  menu.style.left = `${Math.max(8, Math.min(r.right - w, window.innerWidth - w - 8)) + window.scrollX}px`;
  const close = (e) => {
    if (menu.contains(e.target)) return;
    menu.remove();
    document.removeEventListener('pointerdown', close, true);
  };
  setTimeout(() => document.addEventListener('pointerdown', close, true), 0);
}

const MORE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="6" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="12" cy="18" r="1.2"/></svg>';

/* ---- profiles: the picker, the editor, the exclusion picker ---- */

// The built-in Updates only profile syncs nothing: a kiosk on it keeps
// its settings and only gets updates pushed. Not editable, not deletable.
const UPDATES_ONLY = 'updates-only';
const builtIn = (p) => p.id === 'default' || p.id === UPDATES_ONLY;

const describe = (p) => p.id === UPDATES_ONLY ? fleetText('Nothing syncs. Only updates are pushed.') : t("fleetCategoriesSelectedOfTotalCredentialsCredentialsOfCredentialtotalExcluded", {selected: (p.categories || []).length, total: (status?.categories || []).length, credentials: (p.credentials || []).length, credentialTotal: (status?.credentials || []).length, excluded: (p.excluded || []).length});

// The glyph a profile's entry row and its page title share: registered by
// name, since the pages are made at runtime.
const PROFILE_ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/></svg>';

const modalHeading = (text) => {
  const h = document.createElement('h2');
  h.className = 'card-title';
  h.textContent = text;
  h.style.margin = '12px 0 4px';
  return h;
};

// Which profile a kiosk gets: one radio row per profile. Resolves to the
// profile id, null when cancelled.
function openProfilePicker({ who, selected = 'default', confirm = fleetText('Save') }) {
  return new Promise((resolve) => {
    const shell = modalShell({ title: t("fleetSyncToName", {name: who}), width: 480,
      onDismiss: () => { shell.close(); resolve(null); } });
    let picked = selected;
    for (const p of status?.profiles || []) {
      const row = document.createElement('label');
      row.className = 'row';
      const inp = document.createElement('input');
      inp.type = 'radio';
      inp.name = 'fleet-profile';
      inp.checked = p.id === picked;
      inp.addEventListener('change', () => { if (inp.checked) picked = p.id; });
      const info = document.createElement('div');
      info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = profileName(p);
      info.querySelector('.desc').textContent = describe(p);
      row.append(inp, info);
      shell.body.appendChild(row);
    }
    shell.foot.append(
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(confirm, 'btn-primary', () => { shell.close(); resolve(picked); }),
    );
  });
}

// The full path to a setting: category, page, title.
const settingPresentation = (e) => e.plugin
  ? { title: e.title || '', description: e.description || '' }
  : localizeSetting({...e, titleMessageId: byKey(e.key)?.titleMessageId, descriptionMessageId: byKey(e.key)?.descriptionMessageId});
const pathOf = (e) => [
  e.category && navigationText(e.category),
  e.subpage && (e.plugin ? e.subpage : navigationText(e.subpage)),
  settingPresentation(e).title,
].filter(Boolean).join(' \u2192 ');
// Category, then page, then title; a key the list does not know last.
const orderOf = (e, key) => (e ? `${e.category}\u0000${e.subpage || ''}\u0000${e.title}` : `~${key}`).toLowerCase();

let syncableCache = null;
async function syncable({ fresh = false } = {}) {
  if (syncableCache && !fresh) return syncableCache;
  try {
    const r = await cmd('fleetSyncable');
    if (r.ok) syncableCache = Object.fromEntries((r.data || []).map((e) => [e.key, e]));
  } catch (_) {}
  return syncableCache || {};
}

// A profile's name. Resolves to the trimmed name, null when cancelled.
function openNameModal({ title, initial = '' }) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 440, onDismiss: () => { shell.close(); resolve(null); } });
    const input = document.createElement('input');
    input.className = 'field';
    input.placeholder = fleetText('Black screens');
    input.value = initial;
    input.style.cssText = 'width:100%;';
    shell.body.appendChild(input);
    const done = () => {
      const name = input.value.trim();
      if (!name) { input.focus(); return; }
      shell.close(); resolve(name);
    };
    input.addEventListener('keydown', (e) => { if (e.key === 'Enter') done(); });
    shell.foot.append(
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(fleetText('Save'), 'btn-primary', done),
    );
    input.focus();
  });
}

const checkRow = (name, desc, checked, onChange) => {
  const row = document.createElement('label');
  row.className = 'row';
  const inp = document.createElement('input');
  inp.type = 'checkbox';
  inp.checked = checked;
  inp.addEventListener('change', () => onChange(inp.checked));
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = name;
  if (desc) info.querySelector('.desc').textContent = desc;
  else info.querySelector('.desc').remove();
  row.append(inp, info);
  return row;
};

const switchRow = (name, desc, on, set) => {
  const row = infoRow(name, desc);
  if (!desc) row.querySelector('.desc').remove();
  const lbl = document.createElement('label');
  lbl.className = 'switch';
  const cb = document.createElement('input');
  cb.type = 'checkbox';
  cb.checked = on;
  const slider = document.createElement('span');
  slider.className = 'slider';
  cb.addEventListener('change', () => set(cb.checked));
  lbl.append(cb, slider);
  row.appendChild(lbl);
  return row;
};

// The categories a profile syncs, one checkbox each with what stays per
// kiosk inside it. Resolves to the list, null when cancelled.
function openCategoriesModal(picked) {
  const chosen = new Set(picked);
  return new Promise((resolve) => {
    const shell = modalShell({ title: fleetText('Categories'), width: 560, onDismiss: () => { shell.close(); resolve(null); } });
    const cats = document.createElement('div');
    cats.className = 'fleet-cat';
    for (const cat of status?.categories || []) {
      const note = cat.note || '';
      cats.appendChild(checkRow(navigationText(cat.title),
        !note ? '' : cat.id === 'Kiosk' ? fleetText(note) : t("fleetNotSyncedNote", {note: fleetText(note)}),
        chosen.has(cat.id), (v) => { if (v) chosen.add(cat.id); else chosen.delete(cat.id); }));
    }
    shell.body.appendChild(cats);
    shell.foot.append(
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(fleetText('Save'), 'btn-primary', () => { shell.close(); resolve([...chosen]); }),
    );
  });
}

// Which credentials travel, one switch each. Resolves to the keys, null
// when cancelled.
function openCredentialsModal(picked) {
  const chosen = new Set(picked);
  return new Promise((resolve) => {
    const shell = modalShell({ title: fleetText('Synced Credentials'), width: 520, onDismiss: () => { shell.close(); resolve(null); } });
    for (const c of status?.credentials || []) {
      shell.body.appendChild(switchRow(fleetText(c.title), '', chosen.has(c.key),
        (v) => { if (v) chosen.add(c.key); else chosen.delete(c.key); }));
    }
    shell.foot.append(
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(fleetText('Save'), 'btn-primary', () => { shell.close(); resolve([...chosen]); }),
    );
  });
}

// Which of this kiosk's plugins a profile installs on its kiosks, one
// checkbox each. Resolves to the ids, null when cancelled.
function openPluginsModal(picked) {
  const chosen = new Set(picked);
  return new Promise((resolve) => {
    const shell = modalShell({ title: fleetText('Plugins'), width: 520, onDismiss: () => { shell.close(); resolve(null); } });
    shell.body.appendChild(hintRow(fleetText('Kiosks on this profile install these and take their settings from this kiosk.')));
    for (const pl of status?.plugins || []) {
      shell.body.appendChild(checkRow(pl.name, pl.version, chosen.has(pl.id),
        (v) => { if (v) chosen.add(pl.id); else chosen.delete(pl.id); }));
    }
    shell.foot.append(
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(fleetText('Save'), 'btn-primary', () => { shell.close(); resolve([...chosen]); }),
    );
  });
}

// The settings a profile leaves out whatever their category says, each
// with a way back in and a picker to add any other. Resolves to the keys,
// null when cancelled.
function openExcludedModal(excluded, plugins = []) {
  const chosen = new Set(excluded);
  const syncedPlugins = new Set(plugins);
  let first = true;
  return new Promise((resolve) => {
    const shell = modalShell({ title: fleetText('Excluded settings'), width: 560, onDismiss: () => { shell.close(); resolve(null); } });
    shell.body.appendChild(hintRow(fleetText('The settings on this list will not be synced to the followers.')));
    const list = document.createElement('div');
    shell.body.appendChild(list);
    const paint = async () => {
      const known = await syncable({ fresh: first });
      first = false;
      list.textContent = '';
      if (!chosen.size) list.appendChild(infoRow(fleetText('Nothing left out'), ''));
      const ordered = [...chosen].sort((a, b) => orderOf(known[a], a).localeCompare(orderOf(known[b], b)));
      for (const key of ordered) {
        const e = known[key];
        const row = infoRow(e ? pathOf(e) : key, e ? settingPresentation(e).description || '' : '');
        const x = document.createElement('button');
        x.type = 'button';
        x.className = 'icon-btn';
        x.title = fleetText('Sync it again');
        x.setAttribute('aria-label', fleetText('Sync it again'));
        x.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>';
        x.addEventListener('click', () => { chosen.delete(key); paint(); });
        row.appendChild(x);
        list.appendChild(row);
      }
    };
    paint();
    // Add a setting in the footer, on the left, where it stays in view
    // however long the list above grows.
    const add = button(fleetText('Add a setting'), 'btn-ghost', async () => {
      const key = await openExcludePicker(chosen, syncedPlugins);
      if (key) { chosen.add(key); paint(); }
    });
    add.style.marginRight = 'auto';
    shell.foot.append(
      add,
      button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }),
      button(fleetText('Save'), 'btn-primary', () => { shell.close(); resolve([...chosen]); }),
    );
  });
}

// Pick a setting to exclude: every syncable one not yet out, filtered by
// what is typed, each with its page. Resolves to the key, null when
// cancelled. Opened over the excluded modal, so it closes back onto it.
function openExcludePicker(already, syncedPlugins = new Set()) {
  return new Promise(async (resolve) => {
    const known = await syncable();
    const shell = modalShell({ title: fleetText('Exclude a setting'), width: 480,
      onDismiss: () => { shell.close(); resolve(null); } });
    const search = document.createElement('input');
    search.type = 'search';
    search.className = 'field';
    search.placeholder = fleetText('Search settings');
    search.style.cssText = 'width:100%; margin-bottom:8px;';
    shell.body.appendChild(search);
    const list = document.createElement('div');
    shell.body.appendChild(list);
    const paint = () => {
      const q = search.value.trim().toLowerCase();
      list.textContent = '';
      const rows = Object.values(known)
        .filter((e) => !already.has(e.key) && !e.hidden
          && (!e.plugin || syncedPlugins.has(e.plugin))
          && (!q || `${pathOf(e)} ${e.title} ${e.category} ${e.subpage || ''}`.toLowerCase().includes(q)))
        .sort((a, b) => orderOf(a, a.key).localeCompare(orderOf(b, b.key)));
      for (const e of rows.slice(0, 80)) {
        const row = infoRow(pathOf(e), settingPresentation(e).description || '');
        row.classList.add('fleet-row');
        row.tabIndex = 0;
        row.addEventListener('click', () => { shell.close(); resolve(e.key); });
        row.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') row.click(); });
        list.appendChild(row);
      }
      if (rows.length > 80) list.appendChild(hintRow(t("fleetCountMoreTypeToNarrowTheList", {count: rows.length - 80})));
    };
    search.addEventListener('input', paint);
    paint();
    shell.foot.appendChild(button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }));
    search.focus();
  });
}

/* ---- a profile's page ---- */

// The entry row on the Profiles card: the page's name and what it holds,
// the shape of every second-level entry.
function profileEntry(p) {
  const row = document.createElement('div');
  row.className = 'row subpage-entry';
  row.dataset.subpageEntry = p.name;
  SUBPAGE_ICONS[p.name] = PROFILE_ICON;
  const icon = document.createElement('span');
  icon.className = 'page-icon';
  icon.innerHTML = PROFILE_ICON;
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = profileName(p);
  info.querySelector('.desc').textContent = describe(p);
  const chev = document.createElement('span');
  chev.className = 'chev';
  chev.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 18 6-6-6-6"/></svg>';
  row.append(icon, info, chev);
  row.addEventListener('click', () => showTab(`fleet/${p.name}`));
  return row;
}

// A row that opens a modal: name, what it holds, a chevron.
function openerRow(name, desc, onOpen) {
  const row = infoRow(name, desc);
  row.classList.add('subpage-entry');
  const chev = document.createElement('span');
  chev.className = 'chev';
  chev.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 18 6-6-6-6"/></svg>';
  row.appendChild(chev);
  row.addEventListener('click', onOpen);
  return row;
}

async function saveProfile(profile) {
  const out = await run('fleetSetProfile', { profile }, { reload: false });
  await loadStatus();
  renderFleetPage({ fetch: false });
  return out;
}

// The page: the name, then what it syncs behind four rows, the kiosks on
// it, Duplicate and Delete. Everything saves on the spot.
function profilePanel(p) {
  const panel = document.createElement('div');
  panel.className = 'subpage';
  panel.dataset.subpage = p.name;
  panel.dataset.title = profileName(p);
  const fixed = builtIn(p);
  const cats = status?.categories || [];
  const creds = status?.credentials || [];
  const catNames = cats.filter((c) => (p.categories || []).includes(c.id)).map((c) => navigationText(fleetText(c.title)));
  const credNames = creds.filter((c) => (p.credentials || []).includes(c.key)).map((c) => navigationText(fleetText(c.title)));
  if (!fixed) {
    const card = document.createElement('div');
    card.className = 'card';
    const row = infoRow(fleetText('Name'), p.name);
    row.appendChild(button(fleetText('Rename'), 'btn-ghost', async () => {
      const name = await openNameModal({ title: fleetText('Rename profile'), initial: p.name });
      if (!name || name === p.name) return;
      const out = await saveProfile({ ...p, name });
      if (out?.ok) showTab(`fleet/${name}`);
    }));
    card.appendChild(row);
    panel.appendChild(card);
  }
  const [h1, card1] = titled(fleetText('What it syncs'));
  if (p.id === UPDATES_ONLY) {
    card1.appendChild(infoRow(fleetText('Nothing'),
      fleetText('Kiosks on this profile keep every setting of their own. The leader only pushes updates to them.')));
  } else {
    card1.appendChild(openerRow(fleetText('Categories'),
      catNames.length ? t("fleetSelectedOfTotalNames", {selected: catNames.length, total: cats.length, names: catNames.join(', ')}) : fleetText('None'),
      async () => {
        const picked = await openCategoriesModal(p.categories || []);
        if (picked) await saveProfile({ ...p, categories: picked });
      }));
    const installed = status?.plugins || [];
    const pluginNames = installed.filter((pl) => (p.plugins || []).includes(pl.id)).map((pl) => pl.name);
    const pluginDesc = !installed.length ? fleetText('No plugins installed on this kiosk')
      : pluginNames.length ? pluginNames.join(', ') : fleetText('None');
    card1.appendChild(installed.length
      ? openerRow(fleetText('Plugins'), pluginDesc, async () => {
        const picked = await openPluginsModal(p.plugins || []);
        if (picked) await saveProfile({ ...p, plugins: picked });
      })
      : infoRow(fleetText('Plugins'), pluginDesc));
    card1.appendChild(openerRow(fleetText('Credentials'), credNames.length ? credNames.join(', ') : fleetText('None travel'),
      async () => {
        const picked = await openCredentialsModal(p.credentials || []);
        if (picked) await saveProfile({ ...p, credentials: picked });
      }));
    card1.appendChild(switchRow(fleetText('Include the dashboard'), fleetText('The start page and the default dashboard.'),
      !!p.dashboard, (v) => saveProfile({ ...p, dashboard: v })));
    card1.appendChild(switchRow(t('fleetIncludeNativeDashboards'), t('fleetIncludeNativeDashboardsHint'),
      p.nativeDashboards !== false, (v) => saveProfile({ ...p, nativeDashboards: v })));
    const x = (p.excluded || []).length;
    card1.appendChild(openerRow(fleetText('Excluded settings'),
      x === 0 ? fleetText('None') : x === 1 ? fleetText('One setting left out') : t("fleetCountSettingsLeftOut", {count: x}),
      async () => {
        const picked = await openExcludedModal(p.excluded || [], p.plugins || []);
        if (picked) await saveProfile({ ...p, excluded: picked });
      }));
  }
  panel.append(h1, card1);
  const [h2, card2] = titled(fleetText('Kiosks'));
  const names = (status?.followers || []).filter((f) => f.profile === p.id).map((f) => f.name);
  if (!names.length) {
    card2.appendChild(infoRow(fleetText('No kiosks assigned'), fleetText('Assign this profile to a kiosk on the Fleet Management page.')));
  } else {
    for (const n of names) card2.appendChild(infoRow(n, ''));
  }
  panel.append(h2, card2);
  const card3 = document.createElement('div');
  card3.className = 'card';
  card3.style.marginTop = '16px';
  const dup = infoRow(fleetText('Duplicate'), fleetText('Clone this profile into a new one.'));
  dup.appendChild(button(fleetText('Duplicate'), 'btn-ghost', async () => {
    const name = await openNameModal({ title: fleetText('Duplicate profile'), initial: t("fleetNameCopy", {name: profileName(p)}) });
    if (!name) return;
    const out = await saveProfile({ ...p, id: '', name });
    if (out?.ok) showTab(`fleet/${name}`);
  }));
  card3.appendChild(dup);
  if (!fixed) {
    const del = infoRow(fleetText('Delete profile'), names.length ? fleetText('Kiosks on it get the Default profile.') : fleetText('No kiosk is on it.'));
    const b = button(fleetText('Delete'), 'btn-ghost', async () => {
      const pick = await localizedMessageBox({titleId:'fleetDeleteName', messageId:'fleetKiosksOnItGetTheDefaultProfile', values:() => ({name:profileName(p)}),
        buttons:[{id:'commonCancel', value:'Cancel'}, {id:'commonDelete', value:'Delete'}]});
      if (pick !== 'Delete') return;
      const out = await run('fleetDeleteProfile', { id: p.id }, { reload: false });
      if (out?.ok) { showTab('fleet'); await loadStatus(); renderFleetPage({ fetch: false }); }
    });
    b.style.color = 'var(--error)';
    del.appendChild(b);
    card3.appendChild(del);
  }
  panel.appendChild(card3);
  return panel;
}

/* ---- Add a kiosk ---- */

function openAddressDialog() {
  return new Promise((resolve) => {
    let closed = false;
    let pending = false;
    const finish = (value) => {
      if (closed) return;
      closed = true;
      shell.close();
      resolve(value);
    };
    const shell = modalShell({ title: fleetText('Add by IP'), width: 440,
      onDismiss: () => finish(null) });
    shell.body.appendChild(hintRow(fleetText('Enter the kiosk IP address and remote admin port.')));
    const field = (title, value, type) => {
      const label = document.createElement('label');
      label.style.cssText = 'display:block;margin:12px 0;';
      label.appendChild(document.createTextNode(fleetText(title)));
      const input = document.createElement('input');
      input.className = 'field';
      input.style.cssText = 'display:block;width:100%;margin-top:6px;';
      input.type = type;
      input.value = value;
      input.autocomplete = 'off';
      input.spellcheck = false;
      label.appendChild(input);
      shell.body.appendChild(label);
      return input;
    };
    const address = field('IP address', '', 'text');
    const port = field('Remote admin port', '2324', 'number');
    port.min = '1'; port.max = '65535'; port.step = '1';
    const error = document.createElement('div');
    error.setAttribute('role', 'alert');
    error.style.color = 'var(--error)';
    shell.body.appendChild(error);
    const find = button(fleetText('Find kiosk'), 'btn-primary', async () => {
      if (pending || closed) return;
      pending = true;
      find.disabled = address.disabled = port.disabled = true;
      find.textContent = fleetText('Finding kiosk…');
      error.textContent = '';
      try {
        const result = await cmd('fleetLookup', { address: address.value.trim(), port: port.value.trim() });
        if (closed) return;
        if (result.ok && result.data) { finish(result.data); return; }
        error.textContent = fleetStatusText(result.error || 'That kiosk did not answer');
      } catch (_) {
        if (!closed) error.textContent = fleetText('That kiosk did not answer');
      } finally {
        if (!closed) {
          pending = false;
          find.disabled = address.disabled = port.disabled = false;
          find.textContent = fleetText('Find kiosk');
        }
      }
    });
    for (const input of [address, port]) {
      input.addEventListener('keydown', (event) => {
        if (event.key === 'Enter') { event.preventDefault(); find.click(); }
      });
    }
    shell.foot.append(button(fleetText('Cancel'), 'btn-text', () => finish(null)), find);
    address.focus();
  });
}

function openAddDialog() {
  return new Promise((resolve) => {
    const shell = modalShell({ title: fleetText('Add a kiosk'), width: 440,
      onDismiss: () => { shell.close(); resolve(null); } });
    const looking = document.createElement('div');
    looking.className = 'hint-row';
    looking.textContent = fleetText('Looking for other kiosks…');
    shell.body.appendChild(looking);
    shell.foot.appendChild(button(fleetText('Add by IP'), 'btn-text', async () => {
      shell.close();
      resolve(await openAddressDialog());
    }));
    shell.foot.appendChild(button(fleetText('Cancel'), 'btn-text', () => { shell.close(); resolve(null); }));
    cmd('fleetCandidates').then((r) => {
      looking.remove();
      const list = r.ok ? (r.data || []) : [];
      if (!list.length) {
        shell.body.appendChild(hintRow(fleetText('No kiosks discovered. Use Add by IP to find one at a known address.')));
        return;
      }
      for (const k of list) {
        const taken = !!k.follows || k.leader === true || k.supported === false;
        const tags = [];
        if (k.follows) tags.push(tag(t("fleetFollowsName", {name: k.follows})));
        if (k.leader === true) tags.push(tag(fleetText('Leads a fleet')));
        // A build from before Fleet Management: same version name, no
        // fleet endpoints.
        if (k.supported === false) tags.push(tag(fleetText('No Fleet Management'), 'error'));
        const row = kioskRow({ name: k.name, address: k.address, version: k.version, tags, dim: taken });
        if (!taken) {
          row.tabIndex = 0;
          row.addEventListener('click', () => { shell.close(); resolve(k); });
          row.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); row.click(); } });
        }
        shell.body.appendChild(row);
      }
      shell.body.appendChild(hintRow(fleetText('Kiosks on this network that do not follow this one. Pick one to choose what it gets, then the invitation goes out. A kiosk on a build without Fleet Management joins once it runs one.')));
    }).catch(() => {
      looking.textContent = fleetText('The device did not answer.');
    });
  });
}

/* ---- the page ---- */

export async function renderFleetPage({ fetch = true } = {}) {
  const tab = document.getElementById('tab-fleet');
  if (!tab) return;
  if (fetch || !status) await loadStatus();
  applyManagedBanners();
  tab.innerHTML = '';
  if (!status) {
    tab.appendChild(hintRow(fleetText('The device did not answer.')));
    return;
  }
  const enabled = status.enabled === true;
  const leading = status.leader === true;
  const following = status.following;
  const invite = status.invite;

  if (!enabled) {
    const card = document.createElement('div');
    card.className = 'card';
    const row = infoRow(fleetText('Fleet Management needs the remote admin'),
      fleetText('Kiosks find each other through it. Turn on Remote management and Find other kiosks under Device, then come back.'));
    row.appendChild(button(fleetText('Open'), 'btn-ghost', () => showTab('device/Remote Administration')));
    card.appendChild(row);
    tab.appendChild(card);
  }

  if (invite?.leader) {
    const card = document.createElement('div');
    card.className = 'card';
    const l = invite.leader;
    const row = kioskRow({ name: t("fleetNameWantsToLeadThisKiosk", {name: l.name}), address: l.address, version: l.version, tags: [tag(fleetText('Leader'), 'device')] });
    const actions = document.createElement('div');
    actions.className = 'row-actions several';
    actions.append(
      button(fleetText('Decline'), 'btn-ghost', () => run('fleetDecline')),
      button(fleetText('Accept'), 'btn-primary', async () => {
        const out = await run('fleetAccept');
        if (out?.ok) showToast({ title: fleetText('Joined the fleet'), message: fleetText('Settings from the leader arrive shortly.'), kind: 'success' });
      }));
    row.appendChild(actions);
    card.appendChild(row);
    card.appendChild(hintRow(fleetText("Its settings replace this kiosk's in the categories it syncs, from now on. This kiosk keeps its name and identity.")));
    tab.appendChild(card);
  }

  // Lead this fleet: the definition's own row, disabled while following.
  {
    const card = document.createElement('div');
    card.className = 'card';
    const def = byKey('fleet.leader');
    if (def) {
      const row = settingRow(def);
      const input = row.querySelector('input');
      if (following || !enabled) {
        if (input) input.disabled = true;
        if (following) row.querySelector('.desc').textContent = fleetText('A kiosk that follows a leader cannot lead.');
        row.style.opacity = '.55';
      }
      card.appendChild(row);
    }
    tab.appendChild(card);
  }

  if (status.groundControl) {
    const [h, card] = titled(fleetText('Ground Control Fleet Sync'));
    card.dataset.searchId = 'x:fleet_ground_control';
    card.append(
      gcFleetRow(status.groundControl, 'sync', { leading, following: !!following }),
      gcFleetRow(status.groundControl, 'backups', { leading, following: !!following }),
    );
    tab.append(h, card);
  }

  if (enabled && leading) {
    // Followers.
    const [h, card] = titled(fleetText('Followers'));
    for (const f of status.followers || []) card.appendChild(followerRow(f));
    const add = infoRow(fleetText('Add a kiosk'), fleetText('Add a discovered kiosk or enter its IP address. The follower accepts the invitation on its screen or in its remote admin.'));
    add.appendChild(button(fleetText('Add'), 'btn-ghost', async () => {
      const k = await openAddDialog();
      if (!k) return;
      const profile = await openProfilePicker({ who: k.name, confirm: fleetText('Send invitation') });
      if (!profile) return;
      await run('fleetInvite', { id: k.id, profile,
        ...(k.manual ? { address: k.address, port: k.port } : {}) });
    }));
    card.appendChild(add);
    tab.append(h, card);

    // Profiles: one entry row each, its page parked on the tab.
    const [h2, card2] = titled(fleetText('Profiles'));
    for (const p of status.profiles || []) card2.appendChild(profileEntry(p));
    const addP = infoRow(fleetText('Add a profile'), fleetText('The collection of settings, credentials and exclusions to sync.'));
    addP.appendChild(button(fleetText('Add'), 'btn-ghost', async () => {
      const name = await openNameModal({ title: fleetText('New profile') });
      if (!name) return;
      const base = (status.profiles || []).find((p) => p.id === 'default') || {};
      const out = await saveProfile({ ...base, id: '', name });
      if (out?.ok) showTab(`fleet/${name}`);
    }));
    card2.appendChild(addP);
    const note = document.createElement('div');
    note.className = 'group-note';
    note.append(document.createTextNode(fleetText('Learn which settings sync and which do not in the ')));
    const link = document.createElement('a'); link.target = '_blank'; link.rel = 'noopener';
    note.append(link, document.createTextNode('.'));
    const a = note.querySelector('a');
    a.href = DOCS_URL;
    a.textContent = fleetText('Fleet Management documentation');
    tab.append(h2, card2, note);
    for (const p of status.profiles || []) tab.appendChild(profilePanel(p));

    // Updates.
    const [h3, card3] = titled(fleetText('Updates'));
    const upd = infoRow(fleetText('Update the fleet'), fleetText('Update the whole fleet to the Kiosk Satellite version running on the leader.'));
    upd.appendChild(button('Update', 'btn-primary', async () => {
      const out = await run('fleetUpdate', {}, { reload: false });
      if (!out?.ok) return;
      const data = out.data || {};
      const started = data.started || [];
      const skipped = data.skipped || {};
      const parts = [];
      if (started.length) parts.push(t("fleetNamesInstalling", {names: started.join(', ')}));
      if (data.self) parts.push(fleetText('This kiosk installs last.'));
      for (const [k, v] of Object.entries(skipped)) parts.push(`${k}: ${fleetStatusText(v)}.`);
      showToast({ title: started.length || data.self ? fleetText('Updating') : fleetText('Nothing to update'),
        message: parts.join(' '), kind: started.length || data.self ? 'success' : 'info' });
      await loadStatus();
      renderFleetPage({ fetch: false });
    }));
    card3.appendChild(upd);
    const auto = byKey('fleet.auto_update');
    if (auto) card3.appendChild(settingRow(auto));
    tab.append(h3, card3);
  }

  // The open page, if any, is rebuilt with the rest: reopen it or fall
  // back to the tab when it is gone (deleted, renamed).
  const slash = currentPath.indexOf('/');
  if (slash > 0 && currentPath.slice(0, slash) === 'fleet') {
    const sub = currentPath.slice(slash + 1);
    if (!applySubpageView('fleet', sub)) {
      setCurrentPath('fleet');
      showTab('fleet');
    }
    refreshNavigationText();
  }

  if (following) {
    const [h, card] = titled(fleetText('Leader'));
    const l = following.leader || {};
    const row = kioskRow({ name: l.name, address: l.address, version: l.version, tags: [tag(fleetText('Leader'), 'device')] });
    const st = document.createElement('span');
    st.className = 'fleet-status' + (following.dirty ? '' : ' ok');
    st.textContent = following.dirty ? fleetText('Changed here, waiting for the leader')
      : following.lastSyncAt ? t("fleetSyncedTime", {time: ago(following.lastSyncAt)}) : fleetText('Waiting for the first sync');
    row.appendChild(st);
    card.appendChild(row);
    const cats = following.syncedCategories || [];
    const creds = following.credentials || [];
    card.appendChild(infoRow(fleetText('Synced from the leader'),
      [cats.length ? cats.map(navigationText).join(', ') : fleetText('Nothing yet'), creds.length ? t("fleetWithTheNames", {names: creds.map(fleetText).join(', ')}) : fleetText('No credentials'), fleetText(following.dashboard ? fleetText('The dashboard') : fleetText('No dashboard')),
        ...((following.syncedPlugins || []).length ? [t('fleetPluginsNames', {names: following.syncedPlugins.join(', ')})] : [])].join('. ') + '.'));
    for (const e of following.pluginErrors || []) {
      card.appendChild(hintRow(t('fleetCouldNotInstallNameReason', {name: e.name, reason: pluginError(e.message)}), { warn: true }));
    }
    const leave = infoRow(fleetText('Leave the fleet'), fleetText('Stops the sync. Settings stay as they are.'));
    leave.appendChild(button(fleetText('Leave'), 'btn-ghost', async () => {
      const pick = await localizedMessageBox({titleId:'fleetLeaveTheFleetDetail',
        messageId:'fleetNameStopsPushingSettingsHereEverythingStaysAsIt', values:{name:l.name},
        buttons:[{id:'commonCancel', value:'Cancel'}, {id:'fleetLeave', value:'Leave'}]});
      if (pick !== 'Leave') return;
      await run('fleetLeave');
    }));
    card.appendChild(leave);
    tab.append(h, card);
  }
}

function followerRow(f) {
  const tags = [];
  if (f.profile !== 'default') tags.push(tag(f.profileName || fleetText('Profile'), 'device'));
  const row = kioskRow({ name: f.name, address: f.address, version: f.version, tags });
  row.classList.remove('fleet-row');
  if (f.phase === 'version') {
    const v = row.querySelector('.desc .tag');
    if (v) v.classList.add('error');
  }
  const st = document.createElement('span');
  st.className = 'fleet-status' + (f.tone === 'ok' ? ' ok' : f.tone === 'warn' ? ' warn' : '');
  st.textContent = fleetStatusText(f.status || '');
  const more = document.createElement('button');
  more.type = 'button';
  more.className = 'icon-btn';
  more.title = fleetText('More');
  more.setAttribute('aria-label', fleetText('More'));
  more.innerHTML = MORE;
  more.addEventListener('click', () => popmenu(more, [
    { label: fleetText('Profile'), run: async () => {
      const profile = await openProfilePicker({ who: f.name, selected: f.profile });
      if (!profile) return;
      await run('fleetAssignProfile', { id: f.id, profile });
    } },
    f.phase === 'declined' || f.phase === 'left'
      ? { label: fleetText('Invite again'), run: () => run('fleetInvite', { id: f.id, profile: f.profile }) }
      : { label: fleetText('Sync now'), run: () => run('fleetSyncNow', { id: f.id }) },
    { label: fleetText('Remove'), danger: true, run: async () => {
      const pick = await localizedMessageBox({titleId:'fleetRemoveName', messageId:'fleetItStopsFollowingThisKioskAndKeepsItsSettings', values:() => ({name:f.name}),
        buttons:[{id:'commonCancel', value:'Cancel'}, {id:'commonRemove', value:'Remove'}]});
      if (pick === 'Remove') await run('fleetRemove', { id: f.id });
    } },
  ]));
  // Two loose trailing controls overlap on a phone: one wrapper.
  const trail = document.createElement('div');
  trail.style.cssText = 'display:flex; align-items:center; gap:8px; flex:none; margin-left:auto;';
  trail.append(st, more);
  row.appendChild(trail);
  return row;
}

function ago(at) {
  const s = Math.round((Date.now() - at) / 1000);
  if (s < 60) return fleetText('just now');
  const m = Math.floor(s / 60);
  if (m < 60) return t("fleetCountMinAgo", {count: m});
  const h = Math.floor(m / 60);
  if (h < 48) return t("fleetCountHAgo", {count: h});
  return t("fleetCountDaysAgo", {count: Math.floor(h / 24)});
}

const CHEVRON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"'
  + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
  + '<path d="m9 18 6-6-6-6"/></svg>';

function gcConnectionState(gc) {
  const base = gc.baseUrl || '';
  const states = {
    connected: [voiceText('Connected'), 'ok', base],
    connecting: [voiceText('Connecting'), '', base],
    unreachable: [voiceText('Not reachable'), 'warn', base],
    waiting_ha: [voiceText('Waiting for Home Assistant'), 'warn', voiceText("Ground Control can't connect to Home Assistant. The kiosk keeps trying.")],
    refused: [voiceText('Sign-in refused'), 'warn', voiceText("Home Assistant refused this kiosk's token.")],
    pending: [voiceText('Waiting for approval'), 'warn', voiceText('Approve this kiosk on the Kiosks page of the Ground Control app.')],
    declined: [voiceText('Declined'), 'warn', voiceText('This kiosk was declined in the Ground Control app. Approve it on the Kiosks page.')],
    unsigned: [voiceText('Not accepted'), 'warn', voiceText("This build of Kiosk Satellite can't connect to Ground Control.")],
  };
  return states[gc.status] || [voiceText('Searching'), '', voiceText('Looking for Ground Control on the network.')];
}

function gcFleetRow(gc, kind, { leading = false, following = false } = {}) {
  const connected = gc.connected === true;
  const [connWord, connTone, connDetail] = gcConnectionState(gc);
  let title;
  let subtitle;
  let statusLabel;
  let tone = '';
  let targetKey;
  if (kind === 'sync') {
    title = voiceText('Settings Sync');
    targetKey = 'ground_control.fleet_sync';
    if (!gc.settingsSync) {
      subtitle = fleetText('Turned off in Ground Control settings.');
      statusLabel = t('groundControlValueOff', {}, 'Off');
    } else if (!connected) {
      subtitle = connDetail || voiceText('Looking for Ground Control on the network.');
      statusLabel = connWord;
      tone = connTone;
    } else {
      subtitle = leading
        ? fleetText('Syncing this fleet through Ground Control.')
        : following
        ? fleetText('Synced through Ground Control, even when the leader is offline.')
        : fleetText('Ready to sync through Ground Control.');
      statusLabel = voiceText('Connected');
      tone = 'ok';
    }
  } else {
    title = voiceText('Automatic Backups');
    targetKey = 'ground_control.fleet_backups';
    const lastBackupAt = Number(gc.lastBackupAt) || 0;
    if (!gc.automaticBackups) {
      subtitle = fleetText('Turned off in Ground Control settings.');
      statusLabel = t('groundControlValueOff', {}, 'Off');
    } else {
      subtitle = !connected && connDetail
        ? connDetail
        : fleetText('Settings, credentials and Native Dashboards.');
      if (lastBackupAt > 0) {
        statusLabel = t('fleetGcBackedUpTime', { time: ago(lastBackupAt) }, `Backed up ${ago(lastBackupAt)}`);
        tone = connected ? 'ok' : '';
      } else if (connected) {
        statusLabel = t('groundControlValueOn', {}, 'On');
        tone = 'ok';
      } else {
        statusLabel = connWord;
        tone = connTone;
      }
    }
  }
  const row = infoRow(title, subtitle);
  row.classList.add('setting-link');
  row.querySelector('.name').append(' ', groundControlTag('fleet'));
  const st = document.createElement('span');
  st.className = 'fleet-status' + (tone ? ' ' + tone : '');
  st.textContent = statusLabel;
  const chev = document.createElement('span');
  chev.className = 'chev';
  chev.innerHTML = CHEVRON;
  const trail = document.createElement('div');
  trail.style.cssText = 'display:flex; align-items:center; gap:6px; flex:none; margin-left:auto;';
  trail.append(st, chev);
  row.appendChild(trail);
  row.addEventListener('click', () => jumpToResult({
    tab: 'groundcontrol',
    key: targetKey,
    sub: 'Fleet Management',
  }));
  return row;
}

/* ---- the banner on a follower's synced categories ---- */

// A category the leader pushes says so at the top of its tab, both
// surfaces. The Web Content grants ride with Web Browsing, as on the device.
export function applyManagedBanners() {
  document.querySelectorAll('.fleet-banner').forEach((b) => b.remove());
  const following = status?.following;
  if (!following) return;
  const synced = new Set(following.syncedKeys || []);
  const tabs = new Set();
  if ((following.syncedPlugins || []).length) tabs.add('plugins');
  for (const s of state.settings || []) {
    if (!synced.has(s.key)) continue;
    const cat = s.category === 'Web Content' ? 'Browser' : s.category;
    const tab = SEARCH_CATEGORY_TABS[cat];
    if (tab) tabs.add(tab);
  }
  for (const tab of tabs) {
    const el = document.getElementById(`tab-${tab}`);
    if (!el) continue;
    const b = banner(t("fleetNameLeadsTheseSettingsAChangeHereIsReplaced", {name: following.leader?.name}),
      { className: 'fleet-banner' });
    el.prepend(b);
  }
}

/* ---- lifecycle ---- */

export function fleetShown() {
  renderFleetPage();
}

document.addEventListener('ks-event', (e) => {
  if (e.detail?.event !== 'fleetsync') return;
  loadStatus().then(() => {
    // Not under an open modal: a redraw would pull the rows from under it.
    if (document.querySelector('.modal-back')) { applyManagedBanners(); return; }
    renderFleetPage({ fetch: false });
  });
});

watchUpdates(['fleetsync'], (results) => {
  if (!document.querySelector('.modal-back')) return renderFleetPage({ fetch: !results });
}, { visible: () => currentPath.split('/')[0] === 'fleet' });

document.addEventListener('ks-plugins-rendered', () => applyManagedBanners());

document.addEventListener('ks-settings-cached', () => {
  applyManagedBanners();
  if (currentPath.split('/')[0] === 'fleet' && !document.querySelector('.modal-back')) renderFleetPage({fetch:false});
});
