import { haText, t } from './localization.js';
import { api, cmd, state } from './core.js';
import { messageBox, modalShell, showToast } from './widgets.js';

/* Settings > Native Dashboards, the device's NativeDashboardsPanel
   (dashboards_settings.dart) in the browser: the dashboards on this kiosk,
   each with its link and a menu, and the ways to make one, blank, from
   Home Assistant's areas or imported from a Home Assistant dashboard. The
   Theme entry from the definitions follows it. */

// The one-color Kiosk Satellite mark, for a dashboard without an icon.
const KS_MARK = 'M42.4 3.1 A12.4 12.4 0 0 1 57.6 3.1 L90.6 26.8 A12.4 12.4 0 0 1 96 37 V83.8 A12.4 12.4 0 0 1 83.6 96.2 H16.4 A12.4 12.4 0 0 1 4 83.8 V37 A12.4 12.4 0 0 1 9.4 26.8 Z M26.8 51.7 A4.3 4.3 0 0 1 35.4 51.7 V69.7 A4.3 4.3 0 0 1 26.8 69.7 Z M39.4 54 A4.3 4.3 0 0 1 48 54 V67.4 A4.3 4.3 0 0 1 39.4 67.4 Z M52 43.7 A4.3 4.3 0 0 1 60.6 43.7 V77.7 A4.3 4.3 0 0 1 52 77.7 Z M64.6 53.7 A4.3 4.3 0 0 1 73.2 53.7 V67.7 A4.3 4.3 0 0 1 64.6 67.7 Z';
const SVG = 'http://www.w3.org/2000/svg';

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
}

function icon(path, viewBox = '0 0 24 24', evenodd = false) {
  const svg = document.createElementNS(SVG, 'svg');
  svg.setAttribute('viewBox', viewBox);
  svg.setAttribute('aria-hidden', 'true');
  const p = document.createElementNS(SVG, 'path');
  p.setAttribute('fill', 'currentColor');
  if (evenodd) p.setAttribute('fill-rule', 'evenodd');
  p.setAttribute('d', path);
  svg.appendChild(p);
  return svg;
}

function button(label, cls, onClick) {
  const b = el('button', cls, label);
  b.type = 'button';
  b.addEventListener('click', onClick);
  return b;
}

// The path of the native dashboard the kiosk starts on, or null.
function startPath() {
  const url = String((state.settings || []).find((s) => s.key === 'browser.start_url')?.value || '');
  const m = /^ks:\/\/dashboard\/([a-z0-9-]+)/i.exec(url.trim());
  return m ? m[1].toLowerCase() : null;
}

const viewCount = (n) => (n === 1 ? haText('1 view') : t('dashboardPickerViewCount', { count: String(n) }));

// One menu open at a time, closed by the next click anywhere.
let openMenu = null;
function closeMenu() { openMenu?.remove(); openMenu = null; }
document.addEventListener('click', (e) => { if (openMenu && !openMenu.contains(e.target)) closeMenu(); }, true);

function showMenu(anchor, items) {
  closeMenu();
  const menu = el('div', 'nd-menu');
  menu.setAttribute('role', 'menu');
  items.forEach(([label, action, danger]) => {
    const b = button(label, 'nd-menu-item' + (danger ? ' danger' : ''), () => { closeMenu(); action(); });
    b.setAttribute('role', 'menuitem');
    menu.appendChild(b);
  });
  const r = anchor.getBoundingClientRect();
  menu.style.top = `${r.bottom + window.scrollY + 4}px`;
  menu.style.left = `${Math.max(8, r.right + window.scrollX - 220)}px`;
  document.body.appendChild(menu);
  openMenu = menu;
}

// A name, or null when cancelled.
function askName(title, initial) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 440, onDismiss: () => done(null) });
    const field = el('input', 'nd-input');
    field.type = 'text';
    field.value = initial;
    field.setAttribute('aria-label', t('calendarEditName'));
    shell.body.appendChild(field);
    const done = (v) => { shell.close(); resolve(v && v.trim() ? v.trim() : null); };
    shell.foot.append(button(t('commonCancel'), 'btn-text', () => done(null)),
      button(t('commonSave'), 'btn-primary', () => done(field.value)));
    field.addEventListener('keydown', (e) => { if (e.key === 'Enter') done(field.value); });
    setTimeout(() => field.focus(), 0);
  });
}

// New dashboard: a name, blank or generated from the areas picked.
function newDashboard() {
  return new Promise((resolve) => {
    const shell = modalShell({ title: t('nativeDashboardsNew'), width: 480, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const name = el('input', 'nd-input');
    name.type = 'text';
    name.placeholder = t('calendarEditName');
    name.setAttribute('aria-label', t('calendarEditName'));
    const from = el('div', 'nd-choices');
    from.setAttribute('role', 'radiogroup');
    from.setAttribute('aria-label', t('nativeDashboardsStartFrom'));
    let mode = 'blank';
    let areas = null;
    const picked = new Set();
    const areaBox = el('div', 'nd-areas');
    const create = button(t('nativeDashboardsCreate'), 'btn-primary', () => done({
      title: name.value.trim(), from: mode,
      ...(mode === 'areas' ? { areas: areas.filter((a) => picked.has(a.id)).map((a) => a.id) } : {}),
      sensors_title: t('nativeDashboardsSensors'),
    }));
    const refresh = () => {
      create.disabled = !name.value.trim() || (mode === 'areas' && !picked.size);
    };
    const paintAreas = () => {
      areaBox.replaceChildren();
      if (mode !== 'areas') return;
      if (areas === null) { areaBox.appendChild(el('div', 'nd-note', '…')); return; }
      if (areas === false) { areaBox.appendChild(el('div', 'nd-note', haText('Could not reach Home Assistant'))); return; }
      if (!areas.length) { areaBox.appendChild(el('div', 'nd-note', t('nativeDashboardsNoAreas'))); return; }
      areas.forEach((a) => {
        const label = el('label', 'nd-area');
        const box = el('input');
        box.type = 'checkbox';
        box.checked = picked.has(a.id);
        box.addEventListener('change', () => { box.checked ? picked.add(a.id) : picked.delete(a.id); refresh(); });
        label.append(box, el('span', 'nd-area-name', a.name), el('span', 'nd-note', String(a.count)));
        areaBox.appendChild(label);
      });
      areaBox.appendChild(el('div', 'nd-note', t('nativeDashboardsAreasHelp')));
    };
    [['blank', 'nativeDashboardsBlank', 'nativeDashboardsBlankHint'],
      ['areas', 'nativeDashboardsAreas', 'nativeDashboardsAreasHint']].forEach(([value, title, hint]) => {
      const label = el('label', 'nd-choice');
      const radio = el('input');
      radio.type = 'radio';
      radio.name = 'nd-from';
      radio.value = value;
      radio.checked = value === mode;
      radio.addEventListener('change', async () => {
        mode = value;
        refresh();
        paintAreas();
        if (value === 'areas' && areas === null) {
          try {
            const r = await cmd('dashboardAreas', {});
            areas = r?.ok ? (r.data?.areas || []) : false;
          } catch (_) { areas = false; }
          if (areas) areas.forEach((a) => picked.add(a.id));
          paintAreas();
          refresh();
        }
      });
      const text = el('span', 'nd-choice-text');
      text.append(el('span', 'nd-choice-title', t(title)), el('span', 'nd-note', t(hint)));
      label.append(radio, text);
      from.appendChild(label);
    });
    name.addEventListener('input', refresh);
    shell.body.append(name, el('div', 'nd-label', t('nativeDashboardsStartFrom')), from, areaBox);
    shell.foot.append(button(t('commonCancel'), 'btn-text', () => done(null)), create);
    refresh();
    setTimeout(() => name.focus(), 0);
  });
}

// Import from Home Assistant: one of its dashboards and the copy's name.
function importDashboard() {
  return new Promise(async (resolve) => {
    const shell = modalShell({ title: t('nativeDashboardsImport'), width: 480, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const go = button(t('commonImport'), 'btn-primary', () => done({ url_path: picked, title: name.value.trim() }));
    go.disabled = true;
    shell.foot.append(button(t('commonCancel'), 'btn-text', () => done(null)), go);
    shell.body.appendChild(el('div', 'nd-note', '…'));
    let picked = null;
    const name = el('input', 'nd-input');
    name.type = 'text';
    name.setAttribute('aria-label', t('calendarEditName'));
    name.addEventListener('input', () => { go.disabled = !picked || !name.value.trim(); });
    let list = null;
    try {
      const r = await cmd('haListDashboards', {});
      if (r?.ok && Array.isArray(r.data)) {
        list = r.data.filter((d) => !d.native && !d.app && !d.builtIn && !d.custom);
      }
    } catch (_) {}
    shell.body.replaceChildren();
    if (!list) { shell.body.appendChild(el('div', 'nd-note', haText('Could not reach Home Assistant'))); return; }
    shell.body.appendChild(el('div', 'nd-label', t('nativeDashboardsPickDashboard')));
    const choices = el('div', 'nd-choices');
    list.forEach((d) => {
      const label = el('label', 'nd-choice');
      const radio = el('input');
      radio.type = 'radio';
      radio.name = 'nd-import';
      radio.addEventListener('change', () => {
        picked = d.url_path;
        name.value = d.title || d.url_path;
        go.disabled = !name.value.trim();
      });
      const text = el('span', 'nd-choice-text');
      text.append(el('span', 'nd-choice-title', d.title || d.url_path), el('span', 'nd-note', `/${d.url_path}`));
      label.append(radio, text);
      choices.appendChild(label);
    });
    shell.body.append(choices, el('div', 'nd-label', t('calendarEditName')), name);
  });
}

async function act(d, action, repaint) {
  const link = `ks://dashboard/${d.path}`;
  switch (action) {
    case 'open':
      await cmd('openNativeDashboard', { path: d.path });
      break;
    case 'link':
      try { await navigator.clipboard.writeText(link); showToast({ title: t('nativeDashboardsLinkCopied'), message: link, kind: 'success' }); }
      catch (_) { showToast({ title: link }); }
      break;
    case 'duplicate': {
      const title = await askName(t('fleetDuplicate'), `${d.title} 2`);
      if (title) await cmd('dashboardDuplicate', { id: d.id, title });
      break;
    }
    case 'start':
      await api('/api/settings', { method: 'PATCH', body: JSON.stringify({ 'browser.start_url': link }) });
      (state.settings || []).forEach((s) => { if (s.key === 'browser.start_url') s.value = link; });
      break;
    case 'rename': {
      const title = await askName(t('fleetRename'), d.title);
      if (title && title !== d.title) await cmd('dashboardRename', { id: d.id, title });
      break;
    }
    case 'delete': {
      const yes = await messageBox({
        title: t('nativeDashboardsDeleteTitle', { name: d.title }),
        message: t('nativeDashboardsDeleteText'),
        buttons: [t('commonCancel'), t('commonDelete')],
        buttonText: (x) => x,
      });
      if (yes === t('commonDelete')) await cmd('dashboardDelete', { id: d.id });
      break;
    }
  }
  repaint();
}

// The dashboard list at the top of the Native Dashboards page.
export function renderDashboardList(root) {
  if (!root) return;
  root.querySelector('.nd-panel')?.remove();
  const panel = el('div', 'nd-panel');
  root.prepend(panel);
  const paint = async () => {
    let list = [];
    const icons = {};
    try {
      const [own, listed] = await Promise.all([
        cmd('dashboardList', {}),
        cmd('haListDashboards', { icons: true }).catch(() => null),
      ]);
      list = own?.ok && Array.isArray(own.data) ? own.data : [];
      (listed?.data || []).filter((x) => x.native)
        .forEach((x) => { icons[String(x.url_path).replace('ks://dashboard/', '')] = x.icon_path; });
    } catch (_) {}
    list.sort((a, b) => String(a.title).localeCompare(String(b.title)));
    const start = startPath();
    const card = el('div', 'card');
    if (!list.length) {
      const empty = el('div', 'nd-empty');
      empty.append(el('div', 'nd-empty-title', t('nativeDashboardsEmptyTitle')),
        el('div', 'nd-note', t('nativeDashboardsEmptyText')));
      card.appendChild(empty);
    }
    list.forEach((d) => {
      const row = el('div', 'row nd-row');
      const disc = el('span', 'nd-icon');
      disc.appendChild(icons[d.path] ? icon(icons[d.path]) : icon(KS_MARK, '-6 -6 112 112', true));
      const info = el('div', 'info');
      const name = el('div', 'name');
      name.append(d.title);
      if (d.path === start) name.appendChild(el('span', 'nd-chip', t('nativeDashboardsStart')));
      info.append(name, el('div', 'desc', `ks://dashboard/${d.path} · ${viewCount(d.views || 0)}`));
      const more = button('', 'icon-btn nd-more', (e) => {
        e.stopPropagation();
        showMenu(more, [
          [t('kioskOpen'), () => act(d, 'open', paint)],
          [t('nativeDashboardsCopyLink'), () => act(d, 'link', paint)],
          [t('fleetDuplicate'), () => act(d, 'duplicate', paint)],
          ...(d.path === start ? [] : [[t('nativeDashboardsStart'), () => act(d, 'start', paint)]]),
          [t('fleetRename'), () => act(d, 'rename', paint)],
          [t('commonDelete'), () => act(d, 'delete', paint), true],
        ]);
      });
      more.setAttribute('aria-label', d.title);
      more.appendChild(icon('M12,16A2,2 0 0,1 14,18A2,2 0 0,1 12,20A2,2 0 0,1 10,18A2,2 0 0,1 12,16M12,10A2,2 0 0,1 14,12A2,2 0 0,1 12,14A2,2 0 0,1 10,12A2,2 0 0,1 12,10M12,4A2,2 0 0,1 14,6A2,2 0 0,1 12,8A2,2 0 0,1 10,6A2,2 0 0,1 12,4Z'));
      row.append(disc, info, more);
      card.appendChild(row);
    });
    const actions = el('div', 'nd-actions');
    actions.append(
      button(t('nativeDashboardsNew'), 'btn-primary', async () => {
        const made = await newDashboard();
        if (made) { await cmd('dashboardCreate', made); paint(); }
      }),
      button(t('nativeDashboardsImport'), 'btn-ghost', async () => {
        const picked = await importDashboard();
        if (!picked) return;
        const r = await cmd('dashboardImport', picked).catch(() => null);
        if (!r?.ok) {
          showToast({ title: r?.error === 'builds its own views' ? t('nativeDashboardsOwnViews') : haText('Could not reach Home Assistant'), kind: 'error' });
          return;
        }
        paint();
        const missing = Object.keys(r.data?.unsupported || {});
        if (missing.length) {
          await messageBox({ title: picked.title, message: t('nativeDashboardsUnsupported', { types: missing.join(', ') }),
            buttons: [t('commonOk')], buttonText: (x) => x });
        }
      }),
    );
    panel.replaceChildren(el('h2', 'card-title', haText('Dashboards')), card, actions);
  };
  paint();
}
