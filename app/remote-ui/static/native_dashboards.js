import { haText, t } from './localization.js';
import { api, cmd } from './core.js';
import { INTRO_INFO_ICON, copyText, hintRow, introRow, messageBox, modalShell, showToast } from './widgets.js';
import { dashboardError, openDashboardEditor } from './native_dashboard_editor.js';

/* Settings > Native Dashboards, the device's NativeDashboardsPanel
   (dashboards_settings.dart) in the browser: the dashboards on this kiosk,
   each with its link and a menu, and a row at the end that makes a new
   one. The Theme entry from the definitions follows it. */

// The one-color Kiosk Satellite mark, for a dashboard without an icon.
const KS_MARK = 'M42.4 3.1 A12.4 12.4 0 0 1 57.6 3.1 L90.6 26.8 A12.4 12.4 0 0 1 96 37 V83.8 A12.4 12.4 0 0 1 83.6 96.2 H16.4 A12.4 12.4 0 0 1 4 83.8 V37 A12.4 12.4 0 0 1 9.4 26.8 Z M26.8 51.7 A4.3 4.3 0 0 1 35.4 51.7 V69.7 A4.3 4.3 0 0 1 26.8 69.7 Z M39.4 54 A4.3 4.3 0 0 1 48 54 V67.4 A4.3 4.3 0 0 1 39.4 67.4 Z M52 43.7 A4.3 4.3 0 0 1 60.6 43.7 V77.7 A4.3 4.3 0 0 1 52 77.7 Z M64.6 53.7 A4.3 4.3 0 0 1 73.2 53.7 V67.7 A4.3 4.3 0 0 1 64.6 67.7 Z';
// mdi:plus and mdi:dots-vertical.
const PLUS = 'M19,13H13V19H11V13H5V11H11V5H13V11H19V13Z';
// mdi:view-dashboard-variant-outline, for Start from template.
// mdi:puzzle-outline, beside the plugin that offers a template.
const PUZZLE = 'M22,13.5C22,15.26 20.7,16.72 19,16.96V20A2,2 0 0,1 17,22H13.2V21.7A2.7,2.7 0 0,0 10.5,19C9,19 7.8,20.21 7.8,21.7V22H4A2,2 0 0,1 2,20V16.2H2.3C3.79,16.2 5,15 5,13.5C5,12 3.79,10.8 2.3,10.8H2V7A2,2 0 0,1 4,5H7.04C7.28,3.3 8.74,2 10.5,2C12.26,2 13.72,3.3 13.96,5H17A2,2 0 0,1 19,7V10.04C20.7,10.28 22,11.74 22,13.5M17,15H18.5A1.5,1.5 0 0,0 20,13.5A1.5,1.5 0 0,0 18.5,12H17V7H12V5.5A1.5,1.5 0 0,0 10.5,4A1.5,1.5 0 0,0 9,5.5V7H4V9.12C5.76,9.8 7,11.5 7,13.5C7,15.5 5.75,17.2 4,17.88V20H6.12C6.8,18.25 8.5,17 10.5,17C12.5,17 14.2,18.25 14.88,20H17V15Z';
const TEMPLATE = 'M2 5V19H22V5H2M20 12H16V7H20V12M14 10H10V7H14V10M10 12H14V17H10V12M4 7H8V17H4V7M16 17V14H20V17H16Z';
const EDIT = 'M14.06,9L15,9.94L5.92,19H5V18.08L14.06,9M17.66,3C17.41,3 17.15,3.1 16.96,3.29L15.13,5.12L18.88,8.87L20.71,7.04C21.1,6.65 21.1,6 20.71,5.63L18.37,3.29C18.17,3.09 17.92,3 17.66,3M14.06,6.19L3,17.25V21H6.75L17.81,9.94L14.06,6.19Z';
const IMPORT = 'M14,2L20,8V20A2,2 0 0,1 18,22H6A2,2 0 0,1 4,20V4A2,2 0 0,1 6,2H14M18,20V9H13V4H6V20H18M12,12L16,16H13.5V19H10.5V16H8L12,12Z';
const DOTS = 'M12,16A2,2 0 0,1 14,18A2,2 0 0,1 12,20A2,2 0 0,1 10,18A2,2 0 0,1 12,16M12,10A2,2 0 0,1 14,12A2,2 0 0,1 12,14A2,2 0 0,1 10,12A2,2 0 0,1 12,10M12,4A2,2 0 0,1 14,6A2,2 0 0,1 12,8A2,2 0 0,1 10,6A2,2 0 0,1 12,4Z';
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

// A name, or null when cancelled or left empty.
function askName(title, initial, confirm) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 440, onDismiss: () => done(null) });
    const field = el('input', 'nd-input');
    field.type = 'text';
    field.value = initial;
    field.placeholder = t('calendarEditName');
    field.setAttribute('aria-label', t('calendarEditName'));
    shell.body.appendChild(field);
    const done = (v) => { shell.close(); resolve(v && v.trim() ? v.trim() : null); };
    // A dashboard needs a name: the button waits for one.
    const ok = button(confirm, 'btn-primary', () => { if (field.value.trim()) done(field.value); });
    const sync = () => { ok.disabled = !field.value.trim(); };
    field.addEventListener('input', sync);
    sync();
    shell.foot.append(button(t('commonCancel'), 'btn-text', () => done(null)), ok);
    field.addEventListener('keydown', (e) => { if (e.key === 'Enter' && field.value.trim()) done(field.value); });
    setTimeout(() => field.focus(), 0);
  });
}

// Start from template, the device's TemplateWizard: choose a template
// among [choices] ({id, name, description, preview, plugin}), name the
// dashboard, then what to do once it is made. Resolves to {template, name,
// setDefault, edit}, or null when cancelled.
function templateWizard(choices) {
  return new Promise((resolve) => {
    const shell = modalShell({ title: '', width: 560, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const st = { step: 0, template: null, name: '', setDefault: true, edit: true };
    const head = (title) => {
      shell.head.replaceChildren(
        el('div', 'nd-wizard-step', t('faceEnrollStepOf', { step: String(st.step + 1), total: '3' })),
        document.createTextNode(title));
    };
    const go = (step) => { st.step = step; paint(); };
    function paint() {
      shell.body.replaceChildren();
      shell.foot.replaceChildren();
      if (st.step === 0) {
        head(t('nativeDashboardsChooseTemplate'));
        choices.forEach((c, i) => {
          // Built-in first, then what plugins offer, each under its heading.
          if (i === 0 || !choices[i - 1].plugin !== !c.plugin) {
            shell.body.appendChild(el('div', 'nd-template-heading',
              t(c.plugin ? 'nativeDashboardsTemplatesPlugins' : 'nativeDashboardsTemplatesBuiltIn')));
          }
          const row = el('button', 'row nd-row nd-template' + (st.template === c.id ? ' picked' : ''));
          row.type = 'button';
          const pic = el('span', 'nd-template-pic');
          if (c.preview) {
            const img = el('img');
            img.src = `data:image;base64,${c.preview}`;
            img.alt = '';
            pic.appendChild(img);
          } else {
            pic.appendChild(icon(TEMPLATE));
          }
          const info = el('div', 'info');
          info.append(el('div', 'name', c.name), el('div', 'desc', c.description || ''));
          if (c.plugin) {
            const from = el('div', 'nd-template-plugin');
            from.append(icon(PUZZLE), el('span', '', t('nativeDashboardsTemplateFromPlugin', { plugin: c.plugin })));
            info.appendChild(from);
          }
          row.append(pic, info);
          row.addEventListener('click', () => { st.template = c.id; go(1); });
          shell.body.appendChild(row);
        });
        shell.foot.append(button(t('commonCancel'), 'btn-text', () => done(null)));
        return;
      }
      if (st.step === 1) {
        head(t('nativeDashboardsNameStep'));
        const field = el('input', 'nd-input');
        field.type = 'text';
        field.value = st.name;
        field.placeholder = t('calendarEditName');
        field.setAttribute('aria-label', t('calendarEditName'));
        shell.body.appendChild(field);
        const next = button(t('commonNext'), 'btn-primary', () => { if (st.name) go(2); });
        const sync = () => { st.name = field.value.trim(); next.disabled = !st.name; };
        field.addEventListener('input', sync);
        field.addEventListener('keydown', (e) => { if (e.key === 'Enter' && st.name) go(2); });
        sync();
        shell.foot.append(button(t('commonBack'), 'btn-text', () => go(0)), next);
        setTimeout(() => field.focus(), 0);
        return;
      }
      head(t('nativeDashboardsAfterCreating'));
      const check = (label, key) => {
        const row = el('label', 'row nd-check');
        const box = el('input');
        box.type = 'checkbox';
        box.checked = st[key];
        box.addEventListener('change', () => { st[key] = box.checked; });
        const info = el('div', 'info');
        info.appendChild(el('div', 'name', label));
        row.append(box, info);
        return row;
      };
      shell.body.append(check(t('nativeDashboardsSetDefaultCheck'), 'setDefault'),
        check(t('nativeDashboardsEditCheck'), 'edit'));
      shell.foot.append(button(t('commonBack'), 'btn-text', () => go(1)),
        button(t('nativeDashboardsCreate'), 'btn-primary', () => done({
          template: st.template, name: st.name, setDefault: st.setDefault, edit: st.edit,
        })));
    }
    paint();
  });
}

// Makes [d] the dashboard the kiosk shows, and shows it there.
async function setDefault(d) {
  const r = await cmd('setDefaultNativeDashboard', { path: d.path });
  if (r?.ok) {
    showToast({ title: t('nativeDashboardsDefaultSet', { name: d.title }), kind: 'success' });
  } else if (r?.error === 'compass_full') {
    showToast({ title: t('nativeDashboardsCompassFull'), kind: 'error' });
  } else {
    failed(r, d.leader);
  }
  return !!r?.ok;
}

// Says why a command failed, when it did.
function failed(r, leader) {
  if (!r || r.ok) return;
  showToast({ title: dashboardError(r.error, leader), kind: 'error' });
}

// Null when the dashboards can be changed now, else the failed answer:
// the fleet's change only while its leader answers.
async function blocked() {
  const r = await cmd('dashboardEditable', {});
  return r?.ok ? null : r;
}

// The skin a new dashboard was made with, offered while another is worn.
async function offerSkin(data) {
  if (!data?.skin) return;
  const yes = await messageBox({
    title: t('nativeDashboardsUseTemplateSkin', { skin: data.skinName || '' }),
    message: t('nativeDashboardsUseTemplateSkinText'),
    buttons: [t('commonCancel'), t('nativeDashboardsUseSkin')],
    buttonText: (x) => x,
  });
  if (yes === t('nativeDashboardsUseSkin')) {
    await api('/api/settings', { method: 'PATCH', body: JSON.stringify({ 'dashboards.theme': data.skin }) });
  }
}

// Export as file: whether the entity IDs go along, then a download.
async function exportFile(d) {
  const pick = await messageBox({
    title: t('nativeDashboardsExportTitle'),
    message: t('nativeDashboardsExportText'),
    buttons: [t('commonCancel'), t('nativeDashboardsExportLeaveOut'), t('nativeDashboardsExportInclude')],
    buttonText: (x) => x,
  });
  if (pick !== t('nativeDashboardsExportInclude') && pick !== t('nativeDashboardsExportLeaveOut')) return;
  const r = await cmd('dashboardExport', { id: d.id, entityIds: pick === t('nativeDashboardsExportInclude') });
  if (!r?.ok) { failed(r, d.leader); return; }
  const blob = new Blob([JSON.stringify(r.data.file, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = r.data.name || `${d.path}.ksdashboard.json`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  showToast({ title: t('nativeDashboardsExported'), kind: 'success' });
}

// Import from file: the file, whether to keep its entity IDs when it has
// them, the name, then the plugins it needs and the skin it was made with.
function pickFile() {
  return new Promise((resolve) => {
    // In the page while it is open: a detached input can lose its change
    // event, and the pick with it.
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = '.json,application/json';
    input.hidden = true;
    document.body.appendChild(input);
    const done = (file) => { input.remove(); resolve(file); };
    input.addEventListener('change', () => done(input.files?.[0] || null));
    input.addEventListener('cancel', () => done(null));
    input.click();
  });
}

// Import from file, or with [into] Replace from file: the file takes the
// place of that dashboard's views, cards and docks once confirmed, and the
// dashboard keeps its name and link, as on the kiosk.
async function importFile(leader, into = null) {
  const picked = await pickFile();
  if (!picked) return false;
  let file = null;
  try { file = JSON.parse(await picked.text()); } catch (_) { file = null; }
  if (!file || file.format !== 'kiosk-satellite-dashboard') {
    showToast({ title: t('nativeDashboardsImportBadFile'), kind: 'error' });
    return false;
  }
  if (into) {
    const yes = await messageBox({
      title: t('nativeDashboardsReplaceTitle', { name: into.title }),
      message: t('nativeDashboardsReplaceText'),
      buttons: [t('commonCancel'), t('nativeDashboardsReplace')],
      buttonText: (x) => x,
    });
    if (yes !== t('nativeDashboardsReplace')) return false;
  }
  let entityIds = false;
  if (file.entities === true) {
    const pick = await messageBox({
      title: t('nativeDashboardsImportTitle'),
      message: t('nativeDashboardsImportText'),
      buttons: [t('commonCancel'), t('nativeDashboardsImportPick'), t('nativeDashboardsImportUse')],
      buttonText: (x) => x,
    });
    if (pick !== t('nativeDashboardsImportUse') && pick !== t('nativeDashboardsImportPick')) return false;
    entityIds = pick === t('nativeDashboardsImportUse');
  }
  const title = into
    ? into.title
    : await askName(t('nativeDashboardsImport'), String(file.dashboard?.title || ''), t('nativeDashboardsCreate'));
  if (!title) return false;
  const r = await cmd('dashboardImport', { file, title, entityIds, ...(into ? { id: into.id } : {}) });
  if (!r?.ok) {
    const e = String(r?.error || '');
    if (e === 'bad_file') showToast({ title: t('nativeDashboardsImportBadFile'), kind: 'error' });
    else if (e === 'newer_file') showToast({ title: t('nativeDashboardsImportNewerFile'), kind: 'error' });
    else failed(r, leader);
    return false;
  }
  if (into) showToast({ title: t('nativeDashboardsReplaced'), kind: 'success' });
  const missing = r.data?.missingPlugins || [];
  if (missing.length) {
    showToast({ title: t('nativeDashboardsImportMissingPlugins', { plugins: missing.join(', ') }), kind: 'warning' });
  }
  await offerSkin(r.data);
  return true;
}

async function act(d, action, repaint) {
  const link = `ks://dashboard/${d.path}`;
  if (action === 'edit' || action === 'editKiosk') {
    const why = await blocked();
    if (why) { failed(why, d.leader || ''); return; }
  }
  switch (action) {
    // The row: on the kiosk's screen, said here as the kiosk may be out
    // of sight.
    case 'open': {
      const r = await cmd('openNativeDashboard', { path: d.path });
      if (!r?.ok) { failed(r, d.leader); break; }
      await messageBox({
        title: t('nativeDashboardsOpenedTitle'),
        message: t('nativeDashboardsOpenedText', { name: d.title }),
        buttons: [t('commonOk')],
        buttonText: (x) => x,
      });
      break;
    }
    case 'default':
      await setDefault(d);
      break;
    // The editor here, over the page, with the kiosk drawing the view.
    case 'edit':
      await openDashboardEditor(d);
      break;
    // Edit mode on the kiosk's own screen.
    case 'editKiosk':
      failed(await cmd('editNativeDashboard', { path: d.path }), d.leader);
      break;
    case 'export':
      await exportFile(d);
      break;
    case 'replace':
      await importFile(d.leader || '', d);
      break;
    // copyText and not navigator.clipboard, which a page on plain http does
    // not have. Nothing is awaited before it, so the click still counts as
    // the gesture its execCommand fallback needs.
    case 'link':
      if (await copyText(link)) {
        showToast({ title: t('nativeDashboardsLinkCopied'), message: link, kind: 'success' });
      } else {
        showToast({ title: t('logsCopyFailed'), message: link, kind: 'error' });
      }
      break;
    case 'duplicate': {
      const title = await askName(t('fleetDuplicate'), `${d.title} 2`, t('commonSave'));
      if (title) failed(await cmd('dashboardDuplicate', { id: d.id, title }), d.leader);
      break;
    }
    case 'rename': {
      const title = await askName(t('fleetRename'), d.title, t('commonSave'));
      if (title && title !== d.title) failed(await cmd('dashboardRename', { id: d.id, title }), d.leader);
      break;
    }
    case 'delete': {
      const yes = await messageBox({
        title: t('nativeDashboardsDeleteTitle', { name: d.title }),
        message: t('nativeDashboardsDeleteText'),
        buttons: [t('commonCancel'), t('commonDelete')],
        buttonText: (x) => x,
      });
      if (yes === t('commonDelete')) failed(await cmd('dashboardDelete', { id: d.id }), d.leader);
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
    const card = el('div', 'card');
    // The fleet's dashboards change through its leader.
    const leader = list.find((d) => d.leader)?.leader;
    if (leader) {
      const note = hintRow(t('nativeDashboardsFleetShared'), { warn: true });
      note.classList.add('divided');
      card.appendChild(note);
    }
    if (!list.length) {
      const empty = el('div', 'nd-empty');
      empty.append(el('div', 'nd-empty-title', t('nativeDashboardsEmptyTitle')),
        el('div', 'nd-note', t('nativeDashboardsEmptyText')));
      card.appendChild(empty);
    }
    list.forEach((d) => {
      // The row opens the dashboard on the kiosk, as on the device.
      const row = el('div', 'row nd-row nd-open');
      row.tabIndex = 0;
      row.setAttribute('role', 'button');
      row.addEventListener('click', () => act(d, 'open', paint));
      row.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); act(d, 'open', paint); }
      });
      const disc = el('span', 'nd-icon');
      disc.appendChild(icons[d.path] ? icon(icons[d.path]) : icon(KS_MARK, '-6 -6 112 112', true));
      const info = el('div', 'info');
      info.append(el('div', 'name', d.title),
        el('div', 'desc', `ks://dashboard/${d.path} · ${viewCount(d.views || 0)}`));
      // Edits here, in the remote admin.
      const edit = button('', 'icon-btn nd-more', (e) => {
        e.stopPropagation();
        act(d, 'edit', paint);
      });
      edit.setAttribute('aria-label', t('commonEdit'));
      edit.title = t('commonEdit');
      edit.appendChild(icon(EDIT));
      const more = button('', 'icon-btn nd-more', (e) => {
        e.stopPropagation();
        showMenu(more, [
          [t('nativeDashboardsSetAsDefault'), () => act(d, 'default', paint)],
          [t('nativeDashboardsEditOnKiosk'), () => act(d, 'editKiosk', paint)],
          [t('nativeDashboardsCopyLink'), () => act(d, 'link', paint)],
          [t('nativeDashboardsExport'), () => act(d, 'export', paint)],
          [t('nativeDashboardsReplaceFromFile'), () => act(d, 'replace', paint)],
          [t('fleetDuplicate'), () => act(d, 'duplicate', paint)],
          [t('fleetRename'), () => act(d, 'rename', paint)],
          [t('commonDelete'), () => act(d, 'delete', paint), true],
        ]);
      });
      more.setAttribute('aria-label', d.title);
      more.appendChild(icon(DOTS));
      row.append(disc, info, edit, more);
      card.appendChild(row);
    });
    // The last row makes a new dashboard.
    const add = el('button', 'row nd-row nd-add');
    add.type = 'button';
    const plus = el('span', 'nd-icon');
    plus.appendChild(icon(PLUS));
    const label = el('div', 'info');
    label.append(el('div', 'name', t('nativeDashboardsNew')), el('div', 'desc', t('nativeDashboardsNewHint')));
    add.append(plus, label);
    add.addEventListener('click', async () => {
      const title = await askName(t('nativeDashboardsNew'), '', t('nativeDashboardsCreate'));
      if (title) { failed(await cmd('dashboardCreate', { title }), leader); paint(); }
    });
    card.appendChild(add);
    // And one filled with Home Assistant's entities for this kiosk's screen.
    const tpl = el('button', 'row nd-row nd-add');
    tpl.type = 'button';
    const tplIcon = el('span', 'nd-icon');
    tplIcon.appendChild(icon(TEMPLATE));
    const tplLabel = el('div', 'info');
    tplLabel.append(el('div', 'name', t('nativeDashboardsFromTemplate')), el('div', 'desc', t('nativeDashboardsFromTemplateEntitiesHint')));
    tpl.append(tplIcon, tplLabel);
    tpl.addEventListener('click', async () => {
      const list = await cmd('dashboardTemplates');
      const choices = list?.ok && Array.isArray(list.data) ? list.data : [];
      if (!choices.length) { failed(list, leader); return; }
      const plan = await templateWizard(choices);
      if (!plan) return;
      const r = await cmd('dashboardFromTemplate', { title: plan.name, template: plan.template });
      failed(r, leader);
      if (!r?.ok) { paint(); return; }
      // The skin the template is made for, when another one is worn.
      await offerSkin(r.data);
      const made = { id: r.data.id, path: r.data.path, title: plan.name, leader };
      if (plan.setDefault) await setDefault(made);
      paint();
      if (plan.edit) await openDashboardEditor(made);
    });
    card.appendChild(tpl);
    // And one from a file someone exported.
    const imp = el('button', 'row nd-row nd-add');
    imp.type = 'button';
    const impIcon = el('span', 'nd-icon');
    impIcon.appendChild(icon(IMPORT));
    const impLabel = el('div', 'info');
    impLabel.append(el('div', 'name', t('nativeDashboardsImport')), el('div', 'desc', t('nativeDashboardsImportFileHint')));
    imp.append(impIcon, impLabel);
    imp.addEventListener('click', async () => {
      if (await importFile(leader)) paint();
    });
    card.appendChild(imp);
    // What native dashboards are, said once at the top.
    const intro = el('div', 'card nd-intro');
    intro.appendChild(introRow(INTRO_INFO_ICON, '', t('nativeDashboardsIntro')));
    panel.replaceChildren(intro, el('h2', 'card-title', haText('Dashboards')), card);
  };
  paint();
}
