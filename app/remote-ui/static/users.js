import { isHeadless } from './headless.js';
import { haText, t } from './localization.js';
import { cmd } from './core.js';
import { watchUpdates } from './live.js';
import { orderable } from './orderable.js';
import { cameraAction, cameraIcon, cameraListRow } from './cameras.js';
import { cachedList, loadList, pickField, pickItem } from './entity_picker.js';
import { dashboardViewRow } from './dashboard_picker.js';
import { musicField, pickMusic } from './music_picker.js';
import { SUBPAGE_ICONS } from './icons.js';
import {
  applySubpageView,
  currentPath,
  refreshNavigationText,
  setCurrentPath,
  showTab,
} from './tabs.js';
import { hintRow, modalShell, parseRgb, pickColor, showToast } from './widgets.js';

/* ---- Users & Roles ----
   Mirrors Settings > Users & Roles (ui/users_settings.dart) 1-for-1: local
   users, Home Assistant / Music Assistant / Ground Control account links,
   personal calendar / to-do list / playlist associations on a dedicated
   second-level User Add / Edit subpage, customizable roles and per-kiosk
   default and allowed profile picks. */

const USER_ADD_SUBPAGE = '_add';

const PALETTE = [
  ['Teal', '72,130,132', 'calendarColorTeal'],
  ['Rust', '192,97,58', 'calendarColorRust'],
  ['Blue', '76,111,165', 'calendarColorBlue'],
  ['Plum', '138,90,156', 'calendarColorPlum'],
  ['Ochre', '168,122,31', 'calendarColorOchre'],
  ['Sage', '86,129,79', 'calendarColorSage'],
  ['Rose', '181,87,122', 'calendarColorRose'],
  ['Slate', '107,114,128', 'calendarColorSlate'],
];

const ROLE_ICON_SHIELD =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>';

const ROLE_ICON_BADGE =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<rect x="3" y="4" width="18" height="16" rx="2"/>'
  + '<circle cx="9" cy="10" r="2"/>'
  + '<path d="M15 8h2M15 12h2M7 16h10"/></svg>';

const ICON_CHEVRON =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="m9 18 6-6-6-6"/></svg>';

const ICON_LOCK =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<rect x="5" y="11" width="14" height="10" rx="2"/>'
  + '<path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>';

const ICON_PERSON =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<circle cx="12" cy="8" r="4"/>'
  + '<path d="M4 20c1.8-3.8 5-6 8-6s6.2 2.2 8 6"/></svg>';

const ICON_PERSON_ADD =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<circle cx="9" cy="8" r="4"/>'
  + '<path d="M2 20c1.6-3.6 4.4-6 7-6s5.4 2.4 7 6"/>'
  + '<path d="M19 8v6M16 11h6"/></svg>';

const ICON_PALETTE =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M12 22a10 10 0 1 1 10-10c0 2.5-2 3.5-4 3.5h-2a2 2 0 0 0-1.5 3.3A2 2 0 0 1 12 22z"/>'
  + '<circle cx="7.5" cy="10.5" r="1"/><circle cx="12" cy="7.5" r="1"/>'
  + '<circle cx="16.5" cy="10.5" r="1"/></svg>';

const ICON_TRASH =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M3 6h18M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2m3 0v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6h14"/></svg>';

let status = null;
let lastDrawnStatusJson = '';
let loading = null;
let watching = false;
let pointerDownInUsers = false;
let pendingDrawAfterPointer = false;
let maUsersCache = null;
let maUsersLoading = null;
const pictures = new Map();

function domainEntitySpec(domain) {
  return {
    key: `entities:${domain}`,
    loader: async () => {
      const r = await cmd('haListEntities', { domains: [domain], icons: true }, { timeoutMs: 15000 });
      if (!r?.ok || !Array.isArray(r.data)) return null;
      return {
        items: r.data.map((e) => ({
          id: String(e.entity_id),
          name: e.name || e.entity_id,
          context: e.device || null,
          sub: String(e.entity_id),
          subMono: true,
          state: e.state == null ? null : String(e.state),
          iconPath: e.icon_path || null,
          group: e.area || '',
          chip: e.domain_title || null,
          available: true,
          raw: e,
        })),
      };
    },
    searchHint: haText('Search entities'),
    noGroup: haText('No area'),
    chips: false,
    headings: true,
    byGroupName: true,
  };
}

async function loadMaUsers(force = false) {
  if (!force && Array.isArray(maUsersCache)) return maUsersCache;
  maUsersLoading ||= cmd('usersMaUsers', force ? { refresh: true } : {}, { timeoutMs: 10000 })
    .then((r) => {
      if (r?.ok && Array.isArray(r.data?.users)) {
        maUsersCache = r.data.users;
      }
      return maUsersCache || [];
    })
    .catch(() => maUsersCache || [])
    .finally(() => { maUsersLoading = null; });
  return maUsersLoading;
}

const ICON_CLOSE_20 =
  '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor"'
  + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M6 6l12 12M18 6L6 18"/></svg>';

function attachFieldError(anchorEl, inputEl) {
  let errNode = null;
  const clear = () => {
    if (errNode) {
      errNode.remove();
      errNode = null;
    }
    inputEl?.classList.remove('is-invalid');
    inputEl?.removeAttribute('aria-invalid');
  };
  inputEl?.addEventListener('input', clear);
  const show = (message, { scroll = true } = {}) => {
    clear();
    if (!message) return;
    errNode = hintRow(message, { warn: true, className: 'field-error' });
    anchorEl.after(errNode);
    inputEl?.classList.add('is-invalid');
    inputEl?.setAttribute('aria-invalid', 'true');
    if (scroll) {
      anchorEl.scrollIntoView({ behavior: 'smooth', block: 'center' });
      inputEl?.focus({ preventScroll: true });
    }
  };
  return { show, clear };
}

function maUserLabel(mu) {
  const display = String(mu?.displayName || '').trim();
  const username = String(mu?.username || '').trim();
  if (display && username && display !== username) return `${display} (${username})`;
  return display || username || String(mu?.userId || '');
}

function ut(id, fallback, params) {
  const val = t(id, params);
  return !val || val === id ? fallback : val;
}

function roleLabel(role) {
  if (!role) return '';
  if (role.id === 'admin' && role.name === 'Admin') return ut('usersRoleAdmin', 'Admin');
  if (role.id === 'household' && role.name === 'Household') return ut('usersRoleHousehold', 'Household');
  if (role.id === 'restricted' && role.name === 'Restricted') return ut('usersRoleRestricted', 'Restricted');
  if (role.id === 'guest' && role.name === 'Guest') return ut('usersRoleGuest', 'Guest');
  return role.name || role.id;
}

function userLabel(user) {
  if (!user) return '';
  if (user.id === 'guest' && user.name === 'Guest') return ut('usersGuestName', 'Guest');
  return user.name || user.id;
}

function personPicture(person) {
  if (!pictures.has(person)) {
    pictures.set(
      person,
      cmd('usersPersonPicture', { person }, { timeoutMs: 12000 })
        .then((r) => (r?.ok && r.data?.data ? `data:${r.data.type || 'image/jpeg'};base64,${r.data.data}` : null))
        .catch(() => null),
    );
  }
  return pictures.get(person);
}

function avatarDisc(user, size = null) {
  const disc = document.createElement('span');
  const [r, g, b] = parseRgb(user.color || '107,114,128');
  disc.className = 'calendar-avatar';
  disc.setAttribute('aria-hidden', 'true');
  const dim = (c) => Math.round(c * 0.82);
  disc.style.boxSizing = 'border-box';
  disc.style.border = `2px solid rgb(${r}, ${g}, ${b})`;
  disc.style.padding = '1.5px';
  disc.style.backgroundClip = 'content-box';
  disc.style.backgroundColor = `rgb(${dim(r)}, ${dim(g)}, ${dim(b)})`;
  if (size) {
    disc.style.width = `${size}px`;
    disc.style.height = `${size}px`;
    disc.style.fontSize = `${Math.round(size * 0.36)}px`;
  }
  if (user.id === 'guest') {
    disc.innerHTML = ICON_PERSON;
    const svg = disc.querySelector('svg');
    const iconPx = size ? Math.round(size * 0.46) : 17;
    if (svg) svg.style.cssText = `width:${iconPx}px;height:${iconPx}px;`;
    return disc;
  }
  const name = `${user.name || ''}`.trim();
  disc.textContent = name ? [...name][0].toUpperCase() : '?';
  if (user.personEntity && (user.picture !== false)) {
    personPicture(user.personEntity).then((src) => {
      if (!src || !disc.isConnected) return;
      disc.classList.add('todo-picture');
      const img = document.createElement('img');
      img.alt = '';
      img.src = src;
      img.style.borderRadius = '50%';
      disc.replaceChildren(img);
    });
  }
  return disc;
}

function roleSummary(role) {
  const p = role.permissions || {};
  if (p.admin) {
    return ut('usersPermSummaryAdmin', 'Full access to settings, dashboards and kiosk controls');
  }
  const parts = [];
  if (p.switchProfiles) parts.push(ut('usersPermSwitchProfilesShort', 'Switch profiles'));
  if (p.dashboards) parts.push(ut('usersPermDashboardsShort', 'Dashboards'));
  if (p.media) parts.push(ut('usersPermMediaShort', 'Media'));
  if (p.alarmsTimers) parts.push(ut('usersPermAlarmsTimersShort', 'Alarms & timers'));
  if (p.calendarTodo) parts.push(ut('usersPermCalendarTodoShort', 'Calendar & to-do'));
  if (p.cameras) parts.push(ut('usersPermCamerasShort', 'Cameras'));
  if (p.intercom) parts.push(ut('usersPermIntercomShort', 'Intercom'));
  if (p.apps) parts.push(ut('usersPermAppsShort', 'Apps'));
  if (p.unlockLockdown) parts.push(ut('usersPermLockdownShort', 'Unlock lockdown'));
  return parts.length ? parts.join(', ') : ut('usersPermSummaryNone', 'View only');
}

function userSubtitle(user) {
  const roles = status?.roles || [];
  const role = roles.find((r) => r.id === user.effectiveRoleId) || { id: user.roleId, name: user.roleName };
  const parts = [roleLabel(role)];
  if (user.personEntity) parts.push(user.personEntity);
  return parts.join(' · ');
}

function switchControl(checked, label, onChange, disabled = false) {
  const lbl = document.createElement('label');
  lbl.className = 'switch';
  const input = document.createElement('input');
  input.type = 'checkbox';
  input.checked = !!checked;
  input.disabled = !!disabled;
  if (label) input.setAttribute('aria-label', label);
  const slider = document.createElement('span');
  slider.className = 'slider';
  lbl.append(input, slider);
  if (onChange) input.addEventListener('change', () => onChange(input));
  return { el: lbl, input };
}

function formField(label, control, helper = '') {
  const wrap = document.createElement('div');
  wrap.className = 'form-field';
  const title = document.createElement('span');
  title.className = 'desc';
  title.textContent = label;
  wrap.append(title, control);
  if (helper) {
    const hint = document.createElement('span');
    hint.className = 'desc';
    hint.textContent = helper;
    wrap.appendChild(hint);
  }
  return wrap;
}

function button(label, cls, onClick) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = cls;
  b.textContent = label;
  b.addEventListener('click', onClick);
  return b;
}

function chevronSpan() {
  const span = document.createElement('span');
  span.className = 'camera-row-icon';
  span.style.cssText = 'width:40px;height:40px;display:inline-grid;place-items:center;margin:0;color:var(--muted);';
  span.innerHTML = ICON_CHEVRON;
  const svg = span.querySelector('svg');
  if (svg) svg.style.cssText = 'width:20px;height:20px;';
  return span;
}

function settingsControlRow(titleText, descText, controlEl, { badgeText = '' } = {}) {
  const row = document.createElement('div');
  row.className = 'row';
  const info = document.createElement('div');
  info.className = 'info';
  const nameLine = document.createElement('div');
  nameLine.className = 'name';
  if (badgeText) {
    nameLine.style.cssText = 'display:flex;align-items:center;gap:8px;flex-wrap:wrap;';
    const labelSpan = document.createElement('span');
    labelSpan.textContent = titleText;
    const badge = document.createElement('span');
    badge.className = 'users-saved-badge';
    badge.style.cssText =
      'font-size:11.5px;font-weight:600;padding:2px 8px;border-radius:999px;'
      + 'background:color-mix(in srgb, var(--primary) 16%, transparent);color:var(--primary);';
    badge.textContent = badgeText;
    nameLine.append(labelSpan, badge);
  } else {
    nameLine.textContent = titleText;
  }
  info.appendChild(nameLine);
  if (descText) {
    const desc = document.createElement('div');
    desc.className = 'desc';
    desc.textContent = descText;
    info.appendChild(desc);
  }
  row.append(info, controlEl);
  return { row, info, nameLine };
}

function secretSettingsRow({
  title,
  description,
  hasSaved,
  numeric = false,
  onCommit = null,
  onClear = null,
}) {
  let cleared = false;
  let currentlySaved = !!hasSaved;
  const wrap = document.createElement('div');
  wrap.className = 'users-row-control';
  wrap.style.cssText = 'display:flex;align-items:center;gap:8px;';

  const input = document.createElement('input');
  input.type = 'password';
  if (numeric) input.inputMode = 'numeric';
  input.className = 'field';
  input.style.cssText = 'flex:1;min-width:0;max-width:none;margin-bottom:0;';
  input.autocomplete = 'new-password';
  const savedHint = ut('usersSecretSetHint', 'Saved (leave blank to keep)');
  const emptyHint = ut('usersOptional', 'Optional');
  input.placeholder = currentlySaved ? savedHint : emptyHint;
  wrap.appendChild(input);

  const built = settingsControlRow(
    title,
    description,
    wrap,
    { badgeText: currentlySaved ? ut('usersSavedBadge', 'Saved') : '' },
  );

  let clearBtn = null;
  const syncSavedUi = (saved) => {
    currentlySaved = !!saved;
    input.placeholder = currentlySaved ? savedHint : emptyHint;
    const existingBadge = built.nameLine.querySelector('.users-saved-badge');
    if (currentlySaved && !existingBadge) {
      built.nameLine.style.cssText = 'display:flex;align-items:center;gap:8px;flex-wrap:wrap;';
      if (!built.nameLine.querySelector('span')) {
        const labelSpan = document.createElement('span');
        labelSpan.textContent = title;
        built.nameLine.replaceChildren(labelSpan);
      }
      const badge = document.createElement('span');
      badge.className = 'users-saved-badge';
      badge.style.cssText =
        'font-size:11.5px;font-weight:600;padding:2px 8px;border-radius:999px;'
        + 'background:color-mix(in srgb, var(--primary) 16%, transparent);color:var(--primary);';
      badge.textContent = ut('usersSavedBadge', 'Saved');
      built.nameLine.appendChild(badge);
    } else if (!currentlySaved && existingBadge) {
      existingBadge.remove();
    }
    if (currentlySaved && !clearBtn) {
      clearBtn = button(ut('usersClear', 'Clear'), 'btn-text', () => {
        cleared = true;
        input.value = '';
        syncSavedUi(false);
        onClear?.();
      });
      clearBtn.style.cssText = 'padding:0 10px;min-width:0;height:36px;flex:none;';
      wrap.appendChild(clearBtn);
    } else if (!currentlySaved && clearBtn) {
      clearBtn.remove();
      clearBtn = null;
    }
  };
  syncSavedUi(currentlySaved);

  if (onCommit) {
    input.addEventListener('change', () => onCommit(input.value));
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        onCommit(input.value);
      }
    });
  }

  return {
    row: built.row,
    input,
    markSaved: (saved) => {
      cleared = false;
      if (saved) input.value = '';
      syncSavedUi(saved);
    },
    isCleared: () => cleared && !input.value.trim(),
  };
}

function confirmDestructive({ title, message, confirmLabel }) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 420, onDismiss: () => { shell.close(); resolve(false); } });
    const p = document.createElement('p');
    p.style.cssText = 'margin:0;color:var(--muted);font-size:15px;line-height:1.5;white-space:pre-line;';
    p.textContent = message;
    shell.body.appendChild(p);
    const cancel = button(ut('commonCancel', 'Cancel'), 'btn-text', () => {
      shell.close();
      resolve(false);
    });
    const confirm = button(confirmLabel, 'btn-primary', () => {
      shell.close();
      resolve(true);
    });
    confirm.style.background = 'var(--error)';
    confirm.style.color = '#ffffff';
    shell.foot.append(cancel, confirm);
  });
}

async function exec(command, params = {}) {
  const r = await cmd(command, params, { timeoutMs: 12000 }).catch((e) => ({ ok: false, error: String(e) }));
  if (!r?.ok) {
    showToast({
      title: ut('usersTitle', 'Users & Roles'),
      message: String(r?.error || ut('commonSaveFailed', 'Save failed')),
      kind: 'error',
    });
    return null;
  }
  if (r.data && Array.isArray(r.data.users)) {
    status = r.data;
    draw();
  } else {
    await refreshUsersPage();
  }
  return r.data;
}

async function load() {
  loading ||= cmd('usersStatus', {}, { timeoutMs: 12000 })
    .catch(() => null)
    .finally(() => { loading = null; });
  const r = await loading;
  if (r?.ok && r.data) status = r.data;
  return status;
}

function putTop(tab, nodes) {
  const banners = tab.querySelectorAll(':scope > .fleet-banner');
  const after = banners.length ? banners[banners.length - 1] : null;
  if (after) after.after(...nodes);
  else tab.prepend(...nodes);
}

/* ---- Switch user (remote) ---- */

function openSwitchModal() {
  if (!status) return;
  const all = [...(status.users || []), status.guest].filter(Boolean);
  const selectableIds = new Set(status.selectableIds || all.map((u) => u.id));
  const list = all.filter((u) => selectableIds.has(u.id));
  const shell = modalShell({
    title: ut('usersSwitchUser', 'Switch user'),
    width: 420,
    onDismiss: () => shell.close(),
  });

  list.forEach((u) => {
    const active = u.id === status.activeUserId;
    const role = (status.roles || []).find((r) => r.id === u.effectiveRoleId);
    const trailing = [];
    if (active) {
      const badge = document.createElement('span');
      badge.style.cssText = 'font-size:13px;font-weight:600;color:var(--primary);padding:0 6px;';
      badge.textContent = '✓';
      trailing.push(badge);
    } else if (u.requiresPin) {
      const lock = document.createElement('span');
      lock.style.cssText = 'width:18px;height:18px;display:inline-flex;color:var(--muted);margin-right:4px;';
      lock.innerHTML = ICON_LOCK;
      trailing.push(lock);
    }
    const row = cameraListRow(userLabel(u), roleLabel(role), trailing, {
      onClick: async () => {
        if (active) {
          shell.close();
          return;
        }
        if (u.requiresPin) {
          shell.close();
          openPinPrompt(u);
          return;
        }
        const ok = await exec('usersSwitchActive', { userId: u.id });
        if (ok) shell.close();
      },
    });
    row.classList.add('calendar-row');
    row.querySelector('.camera-row-main').prepend(avatarDisc(u));
    shell.body.appendChild(row);
  });

  shell.foot.appendChild(button(ut('commonCancel', 'Cancel'), 'btn-text', () => shell.close()));
}

function openPinPrompt(user) {
  const shell = modalShell({
    title: userLabel(user),
    width: 380,
    onDismiss: () => shell.close(),
  });
  const form = document.createElement('div');
  form.className = 'modal-form';
  const input = document.createElement('input');
  input.type = 'password';
  input.inputMode = 'numeric';
  input.className = 'field';
  input.style.maxWidth = 'none';
  input.placeholder = ut('usersEnterPinPrompt', 'Enter personal PIN to switch');
  form.appendChild(formField(ut('usersFieldPin', 'Personal PIN'), input));
  shell.body.appendChild(form);

  const errEl = document.createElement('div');
  errEl.className = 'msg-error';
  errEl.style.flex = 'none';
  shell.card.insertBefore(errEl, shell.foot);

  const submit = async () => {
    errEl.textContent = '';
    const r = await cmd('usersSwitchActive', { userId: user.id, pin: input.value.trim() });
    if (r?.ok && r.data) {
      status = r.data;
      draw();
      shell.close();
    } else {
      errEl.textContent = ut('kioskWrongPin', 'Wrong PIN');
      input.select();
    }
  };
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') submit();
  });

  const cancel = button(ut('commonCancel', 'Cancel'), 'btn-text', () => shell.close());
  const unlock = button(ut('kioskUnlock', 'Unlock'), 'btn-primary', submit);
  shell.foot.append(cancel, unlock);
  setTimeout(() => input.focus(), 30);
}

/* ---- Import from Home Assistant ---- */

async function openImportModal() {
  const r = await cmd('usersHaPersons', {}, { timeoutMs: 12000 }).catch(() => null);
  const persons = Array.isArray(r?.data?.persons) ? r.data.persons : [];
  const unlinked = persons.filter((p) => !p.linkedUserId);
  if (!unlinked.length) {
    showToast({
      title: ut('usersImportHa', 'Import from Home Assistant'),
      message: persons.length
        ? ut('usersImportAllLinked', 'Every Home Assistant person is already linked to a user.')
        : ut('usersImportNone', 'No Home Assistant person entities found.'),
      kind: 'info',
    });
    return;
  }

  const selected = new Set(unlinked.map((p) => p.entity));
  const shell = modalShell({
    title: ut('usersImportHa', 'Import from Home Assistant'),
    width: 460,
    onDismiss: () => shell.close(),
  });

  let importBtn = null;
  unlinked.forEach((p) => {
    const sw = switchControl(true, p.name || p.entity, (input) => {
      if (input.checked) selected.add(p.entity);
      else selected.delete(p.entity);
      if (importBtn) importBtn.disabled = selected.size === 0;
    });
    const sub = p.groundControlId
      ? `${p.entity} · ${ut('usersBadgeGroundControl', 'Ground Control')}`
      : p.entity;
    const row = cameraListRow(p.name || p.entity, sub, [sw.el], {
      onClick: () => {
        sw.input.checked = !sw.input.checked;
        sw.input.dispatchEvent(new Event('change'));
      },
    });
    shell.body.appendChild(row);
  });

  const cancel = button(ut('commonCancel', 'Cancel'), 'btn-text', () => shell.close());
  importBtn = button(ut('usersImportAction', 'Import'), 'btn-primary', async () => {
    if (!selected.size) return;
    importBtn.disabled = true;
    const ok = await exec('usersImportHaPersons', { entities: [...selected] });
    if (ok) shell.close();
    else importBtn.disabled = false;
  });
  shell.foot.append(cancel, importBtn);
}

/* ---- Second-level User Add / Edit Settings Subpage ---- */

function makeSubpageHeading(text) {
  const h = document.createElement('h2');
  h.className = 'card-title';
  h.textContent = text;
  return h;
}

function buildUserSubpagePanel(existing) {
  const subKey = existing ? existing.id : USER_ADD_SUBPAGE;
  const pageTitle = existing ? existing.name : ut('usersAddUser', 'Add user');
  SUBPAGE_ICONS[subKey] = existing ? ICON_PERSON : ICON_PERSON_ADD;

  const panel = document.createElement('div');
  panel.className = 'subpage users-subpage';
  panel.dataset.subpage = subKey;
  panel.dataset.title = pageTitle;

  const peopleSpec = domainEntitySpec('person');
  const calendarSpec = domainEntitySpec('calendar');
  const todoSpec = domainEntitySpec('todo');
  loadList(peopleSpec).catch(() => null);
  loadList(calendarSpec).catch(() => null);
  loadList(todoSpec).catch(() => null);

  const roles = (status?.roles || []).filter((r) => r.id !== 'guest');
  const hasAdmin = (status?.users || []).some((u) => {
    const r = (status?.roles || []).find((x) => x.id === u.effectiveRoleId);
    return r?.permissions?.admin;
  });
  const defaultRoleId = hasAdmin ? 'household' : 'admin';
  const defaultColor = PALETTE[(status?.users?.length || 0) % PALETTE.length][1];
  const initialCalendar = existing?.calendar
    || (Array.isArray(existing?.calendars) && existing.calendars[0])
    || '';

  const draft = {
    name: existing?.name || '',
    roleId: existing?.roleId && roles.some((r) => r.id === existing.roleId)
      ? existing.roleId
      : (roles.find((r) => r.id === defaultRoleId)?.id || roles[0]?.id || 'admin'),
    color: (existing?.color || defaultColor).replace(/\s+/g, ''),
    personEntity: existing?.personEntity || '',
    calendar: initialCalendar,
    todoList: existing?.todoList || '',
    musicAssistantUserId: existing?.musicAssistantUserId || '',
    playlist: existing?.playlist || '',
    groundControlId: existing?.groundControlId || '',
    dashboard: existing?.dashboard || '',
    requirePinToSwitch: existing
      ? !!existing.requirePinToSwitch
      : defaultRoleId === 'admin',
    privateCalendarTodo: !!existing?.privateCalendarTodo,
  };

  let saving = false;
  const saveButtons = [];
  const cancelButtons = [];
  const closeSubpage = () => {
    if (saving) return;
    showTab('users');
  };

  const gcPeople = Array.isArray(status?.groundControlPeople) ? status.groundControlPeople : [];
  const resolveAutoGcName = () => {
    if (draft.groundControlId || !draft.personEntity) return '';
    const match = gcPeople.find((g) => g?.person && g.person === draft.personEntity);
    return match ? String(match.name || match.id || '').trim() : '';
  };

  // Live Identity Banner elements
  const bannerAvatarHost = document.createElement('div');
  bannerAvatarHost.style.flex = 'none';
  const bannerTitle = document.createElement('div');
  bannerTitle.className = 'name';
  bannerTitle.style.cssText = 'font-size:17px;font-weight:600;';
  const bannerSummary = document.createElement('div');
  bannerSummary.className = 'desc';
  let gcDescEl = null;

  const updatePreview = () => {
    const trimmed = draft.name.trim();
    bannerTitle.textContent = trimmed || ut('usersNewUserPlaceholder', 'New user');
    bannerAvatarHost.replaceChildren(
      avatarDisc(
        {
          id: existing?.id || 'preview',
          name: trimmed || '?',
          color: draft.color,
          personEntity: draft.personEntity,
          picture: !!draft.personEntity,
        },
        52,
      ),
    );
    const roleObj = roles.find((r) => r.id === draft.roleId) || roles[0];
    const autoGcName = resolveAutoGcName();
    const badges = [];
    if (roleObj) badges.push(roleLabel(roleObj));
    if (draft.personEntity) badges.push(draft.personEntity);
    bannerSummary.textContent = badges.join(' · ');

    if (gcDescEl) {
      const baseHint = ut(
        'usersFieldGroundControlHint',
        'Enrolled profile used by Voice Match and Vision Match to recognize this user.',
      );
      gcDescEl.textContent = autoGcName
        ? `${baseHint} ${ut('usersGroundControlMatchedTo', 'Matched automatically to {name}.', { name: autoGcName })}`
        : baseHint;
    }
  };

  const isEdit = !!existing;
  let lastSavedName = existing?.name || '';
  let nameTimer = null;
  let liveChain = Promise.resolve();

  let pinSecret = null;
  let haSecret = null;
  let maSecret = null;
  let nameInput = null;
  let nameFieldErr = null;
  let pinFieldErr = null;

  const saveLive = (extra = {}) => {
    if (!isEdit) return Promise.resolve(false);
    liveChain = liveChain.then(async () => {
      const typedName = (nameInput?.value ?? draft.name).trim();
      if (!typedName) {
        nameFieldErr?.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: false });
      } else {
        nameFieldErr?.clear();
        lastSavedName = typedName;
      }
      const effectiveName = typedName || lastSavedName;
      if (!effectiveName) return false;

      const payload = {
        id: existing.id,
        name: effectiveName,
        roleId: draft.roleId,
        color: parseRgb(draft.color).join(', '),
        personEntity: draft.personEntity,
        calendar: draft.calendar,
        todoList: draft.todoList,
        musicAssistantUserId: draft.musicAssistantUserId,
        playlist: draft.playlist.trim(),
        groundControlId: draft.groundControlId,
        dashboard: draft.dashboard.trim(),
        requirePinToSwitch: draft.requirePinToSwitch,
        privateCalendarTodo: draft.privateCalendarTodo,
        ...extra,
      };

      const r = await cmd('usersSaveUser', payload, { timeoutMs: 12000 })
        .catch((e) => ({ ok: false, error: String(e) }));
      if (!r?.ok) {
        const msg = String(r?.error || ut('commonSaveFailed', 'Save failed'));
        showToast({ title: ut('usersTitle', 'Users & Roles'), message: msg, kind: 'error' });
        return false;
      }
      if (payload.pin) pinSecret?.markSaved(true);
      else if (payload.clearPin) pinSecret?.markSaved(false);
      if (payload.haToken) haSecret?.markSaved(true);
      else if (payload.clearHaToken) haSecret?.markSaved(false);
      if (payload.maToken) maSecret?.markSaved(true);
      else if (payload.clearMaToken) maSecret?.markSaved(false);

      panel.dataset.title = effectiveName;
      if (r.data && Array.isArray(r.data.users)) {
        status = r.data;
        const updated = status.users.find((u) => u.id === existing.id);
        if (updated?.hasMaToken) maSecret?.markSaved(true);
        draw();
      } else {
        refreshNavigationText();
      }
      return true;
    });
    return liveChain;
  };

  const scheduleNameSave = (immediate = false) => {
    if (!isEdit) return;
    clearTimeout(nameTimer);
    if (immediate) {
      saveLive();
      return;
    }
    nameTimer = setTimeout(() => {
      if (panel.isConnected) saveLive();
    }, 450);
  };

  const submitSave = async () => {
    if (saving || isEdit) return;
    const trimmed = (nameInput?.value || draft.name).trim();
    const pinVal = (pinSecret?.input.value || '').trim();
    const badName = !trimmed;
    const badPin = pinVal.length > 0 && !/^\d{4,8}$/.test(pinVal);
    nameFieldErr?.clear();
    pinFieldErr?.clear();
    if (badName || badPin) {
      if (badName) {
        nameFieldErr?.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: true });
      }
      if (badPin) {
        pinFieldErr?.show(ut('usersErrorPinInvalid', 'Enter a 4 to 8 digit PIN.'), { scroll: !badName });
      }
      return;
    }
    saving = true;
    saveButtons.forEach((b) => { b.disabled = true; });
    cancelButtons.forEach((b) => { b.disabled = true; });

    const payload = {
      ...(existing ? { id: existing.id } : {}),
      name: trimmed,
      roleId: draft.roleId,
      color: parseRgb(draft.color).join(', '),
      personEntity: draft.personEntity,
      calendar: draft.calendar,
      todoList: draft.todoList,
      musicAssistantUserId: draft.musicAssistantUserId,
      playlist: draft.playlist.trim(),
      groundControlId: draft.groundControlId,
      dashboard: draft.dashboard.trim(),
      requirePinToSwitch: draft.requirePinToSwitch,
      privateCalendarTodo: draft.privateCalendarTodo,
    };
    if (pinVal) payload.pin = pinVal;
    else if (pinSecret?.isCleared()) payload.clearPin = true;
    if (haSecret?.input.value.trim()) payload.haToken = haSecret.input.value.trim();
    else if (haSecret?.isCleared()) payload.clearHaToken = true;
    if (maSecret?.input.value.trim()) payload.maToken = maSecret.input.value.trim();
    else if (maSecret?.isCleared()) payload.clearMaToken = true;

    const r = await cmd('usersSaveUser', payload, { timeoutMs: 12000 }).catch((e) => ({ ok: false, error: String(e) }));
    saving = false;
    if (!r?.ok) {
      const msg = String(r?.error || ut('commonSaveFailed', 'Save failed'));
      showToast({ title: ut('usersTitle', 'Users & Roles'), message: msg, kind: 'error' });
      saveButtons.forEach((b) => { b.disabled = false; });
      cancelButtons.forEach((b) => { b.disabled = false; });
      return;
    }
    if (r.data && Array.isArray(r.data.users)) {
      status = r.data;
    } else {
      await load();
    }
    setCurrentPath('users');
    showTab('users');
    draw({ forceSubpages: true });
  };

  const makeActionPair = () => {
    const bar = document.createElement('div');
    bar.className = 'users-profile-actions';
    const cancelBtn = button(ut('commonCancel', 'Cancel'), 'btn-text', closeSubpage);
    const saveBtn = button(
      existing ? ut('commonSave', 'Save') : ut('usersCreateUser', 'Create user'),
      'btn-primary',
      submitSave,
    );
    cancelButtons.push(cancelBtn);
    saveButtons.push(saveBtn);
    bar.append(cancelBtn, saveBtn);
    return bar;
  };

  // ---- Group 1: Profile ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionProfile', 'Profile')));
  const profileCard = document.createElement('div');
  profileCard.className = 'card';

  const bannerRow = document.createElement('div');
  bannerRow.className = 'row users-profile-banner';
  const bannerLeft = document.createElement('div');
  bannerLeft.className = 'users-profile-banner-main';
  const bannerInfo = document.createElement('div');
  bannerInfo.className = 'users-profile-banner-text';
  bannerInfo.append(bannerTitle, bannerSummary);
  bannerLeft.append(bannerAvatarHost, bannerInfo);
  if (isEdit) {
    bannerRow.appendChild(bannerLeft);
  } else {
    bannerRow.append(bannerLeft, makeActionPair());
  }
  profileCard.appendChild(bannerRow);

  nameInput = document.createElement('input');
  nameInput.type = 'text';
  nameInput.className = 'field users-row-control';
  nameInput.maxLength = 60;
  nameInput.value = draft.name;
  nameInput.placeholder = ut('usersFieldName', 'Name');
  nameInput.addEventListener('input', () => {
    draft.name = nameInput.value;
    updatePreview();
    scheduleNameSave(false);
  });
  nameInput.addEventListener('change', () => scheduleNameSave(true));
  nameInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && isEdit) {
      e.preventDefault();
      scheduleNameSave(true);
    }
  });
  const nameRowBuilt = settingsControlRow(
    ut('usersFieldName', 'Name'),
    ut('usersFieldNameHint', 'Shown on the profile switcher, menus and dashboard cards.'),
    nameInput,
  );
  profileCard.appendChild(nameRowBuilt.row);
  nameFieldErr = attachFieldError(nameRowBuilt.row, nameInput);

  const roleSelect = document.createElement('select');
  roleSelect.className = 'field users-row-control';
  roles.forEach((r) => {
    const opt = document.createElement('option');
    opt.value = r.id;
    opt.textContent = roleLabel(r);
    opt.selected = r.id === draft.roleId;
    roleSelect.appendChild(opt);
  });
  roleSelect.addEventListener('change', () => {
    draft.roleId = roleSelect.value;
    updatePreview();
    saveLive();
  });
  profileCard.appendChild(
    settingsControlRow(
      ut('usersFieldRole', 'Role'),
      ut('usersFieldRoleHint', 'Controls which kiosk features, menus and settings this user can open.'),
      roleSelect,
    ).row,
  );

  const swatches = document.createElement('div');
  swatches.className = 'calendar-swatches';
  swatches.setAttribute('role', 'radiogroup');
  swatches.setAttribute('aria-label', ut('usersFieldColor', 'Accent color'));
  const normRgb = (s) => parseRgb(s).join(',');
  const paintSwatches = () => {
    const current = normRgb(draft.color);
    for (const el of swatches.children) {
      const on = el.dataset.rgb
        ? normRgb(el.dataset.rgb) === current
        : !PALETTE.some(([, rgb]) => normRgb(rgb) === current);
      el.classList.toggle('on', on);
      el.setAttribute('aria-checked', on ? 'true' : 'false');
      if (!el.dataset.rgb) {
        el.style.background = on ? `rgb(${parseRgb(draft.color).join(', ')})` : '';
      }
    }
  };
  for (const [, rgb, labelId] of PALETTE) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'calendar-swatch';
    b.dataset.rgb = rgb;
    b.style.setProperty('--swatch', `rgb(${parseRgb(rgb).join(', ')})`);
    b.title = t(labelId);
    b.setAttribute('role', 'radio');
    b.setAttribute('aria-label', t(labelId));
    b.addEventListener('click', () => {
      draft.color = parseRgb(rgb).join(', ');
      paintSwatches();
      updatePreview();
      saveLive();
    });
    swatches.appendChild(b);
  }
  const customSwatch = document.createElement('button');
  customSwatch.type = 'button';
  customSwatch.className = 'calendar-swatch custom';
  customSwatch.title = t('calendarColorCustom');
  customSwatch.setAttribute('role', 'radio');
  customSwatch.setAttribute('aria-label', t('calendarColorCustom'));
  customSwatch.innerHTML = ICON_PALETTE;
  customSwatch.addEventListener('click', async () => {
    const picked = await pickColor({ title: t('calendarColorCustom'), rgb: draft.color });
    if (picked == null) return;
    draft.color = picked;
    paintSwatches();
    updatePreview();
    saveLive();
  });
  swatches.appendChild(customSwatch);
  paintSwatches();
  profileCard.appendChild(
    settingsControlRow(
      ut('usersFieldColor', 'Accent color'),
      ut('usersFieldColorHint', 'Used for the initial avatar when no Home Assistant photo is set.'),
      swatches,
    ).row,
  );
  panel.appendChild(profileCard);

  // ---- Group 2: Security ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionSecurity', 'Security')));
  const securityCard = document.createElement('div');
  securityCard.className = 'card';

  pinSecret = secretSettingsRow({
    title: ut('usersFieldPin', 'Personal PIN'),
    description: ut('usersFieldPinHint', '4 to 8 digits used to unlock this profile or approve protected actions.'),
    hasSaved: !!existing?.hasPin,
    numeric: true,
    onCommit: isEdit
      ? (raw) => {
          const val = String(raw || '').trim();
          pinFieldErr?.clear();
          if (!val) return;
          if (!/^\d{4,8}$/.test(val)) {
            pinFieldErr?.show(ut('usersErrorPinInvalid', 'Enter a 4 to 8 digit PIN.'), { scroll: false });
            return;
          }
          saveLive({ pin: val });
        }
      : null,
    onClear: isEdit
      ? () => {
          pinFieldErr?.clear();
          saveLive({ clearPin: true });
        }
      : null,
  });
  securityCard.appendChild(pinSecret.row);
  pinFieldErr = attachFieldError(pinSecret.row, pinSecret.input);

  const reqPinLabel = ut('usersRequirePinSwitch', 'Require PIN when switching manually');
  const reqPinSw = switchControl(draft.requirePinToSwitch, reqPinLabel, (inp) => {
    draft.requirePinToSwitch = inp.checked;
    saveLive();
  });
  securityCard.appendChild(
    settingsControlRow(
      reqPinLabel,
      ut('usersRequirePinSwitchHint', "Ask for this user's PIN before activating their profile by touch."),
      reqPinSw.el,
    ).row,
  );
  panel.appendChild(securityCard);

  // ---- Group 3: Dashboards ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionDashboards', 'Dashboards')));
  const dashCard = document.createElement('div');
  dashCard.className = 'card';
  dashCard.appendChild(
    dashboardViewRow({
      name: ut('usersFieldDashboard', 'Personal dashboard'),
      desc: ut('usersFieldDashboardDesc', 'Home Assistant view or Native Dashboard opened when this user becomes active.'),
      title: ut('usersPickDashboard', 'Choose dashboard'),
      placeholder: ut('usersFieldDashboardHint', 'Default kiosk dashboard'),
      value: draft.dashboard,
      native: true,
      allowClear: true,
      onPick: (picked) => {
        draft.dashboard = picked || '';
        saveLive();
      },
    }),
  );
  panel.appendChild(dashCard);

  // ---- Group 4: Home Assistant ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionHomeAssistant', 'Home Assistant')));
  const haCard = document.createElement('div');
  haCard.className = 'card';

  const personPick = pickField({
    spec: peopleSpec,
    value: draft.personEntity,
    placeholder: ut('usersNone', 'None'),
    onClick: async () => {
      const out = await pickItem({
        title: ut('usersPickHaPerson', 'Choose Home Assistant person'),
        spec: peopleSpec,
        selected: draft.personEntity || null,
        allowClear: true,
      });
      if (!out) return;
      draft.personEntity = out.id || '';
      personPick.setValue(draft.personEntity);
      if (!nameInput.value.trim() && draft.personEntity) {
        const entityItem = (cachedList(peopleSpec.key)?.items || []).find((i) => i.id === draft.personEntity);
        if (entityItem?.name) {
          nameInput.value = entityItem.name;
          draft.name = entityItem.name;
          nameFieldErr?.clear();
        }
      }
      updatePreview();
      saveLive();
    },
  });
  personPick.el.classList.add('users-row-control');
  haCard.appendChild(
    settingsControlRow(
      ut('usersFieldHaPerson', 'Home Assistant person'),
      ut('usersFieldHaPersonHint', "Supplies the user's avatar photo and Home Assistant identity."),
      personPick.el,
    ).row,
  );

  haSecret = secretSettingsRow({
    title: ut('usersFieldHaToken', 'Home Assistant access token'),
    description: ut(
      'usersFieldHaTokenHint',
      "Optional personal long-lived token used for this user's dashboard and voice commands.",
    ),
    hasSaved: !!existing?.hasHaToken,
    onCommit: isEdit
      ? (raw) => {
          const val = String(raw || '').trim();
          if (val) saveLive({ haToken: val });
        }
      : null,
    onClear: isEdit ? () => saveLive({ clearHaToken: true }) : null,
  });
  haCard.appendChild(haSecret.row);
  panel.appendChild(haCard);

  // ---- Group 5: Calendar & To-do ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionCalendarTodo', 'Calendar & To-do')));
  const calTodoCard = document.createElement('div');
  calTodoCard.className = 'card';

  const calendarPick = pickField({
    spec: calendarSpec,
    value: draft.calendar,
    placeholder: ut('usersNone', 'None'),
    onClick: async () => {
      const out = await pickItem({
        title: ut('usersPickCalendar', 'Choose calendar'),
        spec: calendarSpec,
        selected: draft.calendar || null,
        allowClear: true,
      });
      if (!out) return;
      draft.calendar = out.id || '';
      calendarPick.setValue(draft.calendar);
      updatePreview();
      saveLive();
    },
  });
  calendarPick.el.classList.add('users-row-control');
  calTodoCard.appendChild(
    settingsControlRow(
      ut('usersFieldCalendar', 'Personal calendar'),
      ut(
        'usersFieldCalendarHint',
        'Read and updated by voice commands like "what\'s on my calendar" and "add to my calendar".',
      ),
      calendarPick.el,
    ).row,
  );

  const todoPick = pickField({
    spec: todoSpec,
    value: draft.todoList,
    placeholder: ut('usersNone', 'None'),
    onClick: async () => {
      const out = await pickItem({
        title: ut('usersPickTodoList', 'Choose to-do list'),
        spec: todoSpec,
        selected: draft.todoList || null,
        allowClear: true,
      });
      if (!out) return;
      draft.todoList = out.id || '';
      todoPick.setValue(draft.todoList);
      updatePreview();
      saveLive();
    },
  });
  todoPick.el.classList.add('users-row-control');
  calTodoCard.appendChild(
    settingsControlRow(
      ut('usersFieldTodoList', 'Personal to-do list'),
      ut(
        'usersFieldTodoListHint',
        'Read and updated by voice commands like "add to my list" and "what\'s on my list".',
      ),
      todoPick.el,
    ).row,
  );
  const privCalTodoLabel = ut(
    'usersKeepCalendarTodoPrivate',
    'Keep personal calendar and to-do list private',
  );
  const privCalTodoSw = switchControl(draft.privateCalendarTodo, privCalTodoLabel, (inp) => {
    draft.privateCalendarTodo = inp.checked;
    saveLive();
  });
  calTodoCard.appendChild(
    settingsControlRow(
      privCalTodoLabel,
      ut(
        'usersKeepCalendarTodoPrivateHint',
        "Only show this user's personal calendar and to-do list while their profile is active. Unassigned calendars and lists stay visible to everyone.",
      ),
      privCalTodoSw.el,
    ).row,
  );
  panel.appendChild(calTodoCard);

  // ---- Group 6: Music Assistant ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionMusicAssistant', 'Music Assistant')));
  const maCard = document.createElement('div');
  maCard.className = 'card';

  const playlistWrap = document.createElement('div');
  playlistWrap.className = 'plugin-choice users-row-control users-picker-choice';
  const resolveMaPickerLabel = () => {
    const base = ut('librarySourceMa', 'Music Assistant');
    if (!draft.musicAssistantUserId) return base;
    const found = (maUsersCache || []).find((m) => String(m?.userId) === draft.musicAssistantUserId);
    const display = found ? maUserLabel(found) : '';
    return display ? `${base} · ${display}` : base;
  };
  let paintPlaylistField = () => {};
  const playlistField = musicField({
    onClick: async () => {
      if (saving) return;
      const picked = await pickMusic({
        playlistsOnly: true,
        initialTitle: draft.playlist,
        sourceLabel: resolveMaPickerLabel(),
        maScope: {
          userId: existing?.id || '',
          maUserId: draft.musicAssistantUserId,
          maToken: maSecret?.input.value.trim() || '',
          clearMaToken: !!maSecret?.isCleared(),
        },
      });
      if (!picked?.item?.title) return;
      draft.playlist = String(picked.item.title).trim();
      paintPlaylistField();
      saveLive();
    },
  });
  const playlistClearBtn = document.createElement('button');
  playlistClearBtn.type = 'button';
  playlistClearBtn.className = 'icon-btn';
  const clearText = ut('commonClear', 'Clear');
  playlistClearBtn.title = clearText;
  playlistClearBtn.setAttribute('aria-label', clearText);
  playlistClearBtn.innerHTML = ICON_CLOSE_20;
  playlistClearBtn.addEventListener('click', () => {
    draft.playlist = '';
    paintPlaylistField();
    saveLive();
  });
  paintPlaylistField = () => {
    const cur = draft.playlist.trim();
    playlistField.paint(cur || ut('usersNone', 'None'), !!cur);
    playlistClearBtn.hidden = !cur;
  };
  paintPlaylistField();
  playlistWrap.append(playlistField.el, playlistClearBtn);

  const playlistRowEl = settingsControlRow(
    ut('usersFieldPlaylist', 'Personal playlist'),
    ut(
      'usersFieldPlaylistHint',
      'Played in Music Assistant when asking "play my playlist" by voice.',
    ),
    playlistWrap,
  ).row;
  maCard.appendChild(playlistRowEl);

  let maUserRowEl = null;
  const paintMaUserRow = (maUsers) => {
    if (maUserRowEl) {
      maUserRowEl.remove();
      maUserRowEl = null;
    }
    if (!maUsers.length && !draft.musicAssistantUserId && !status?.maConfigured) return;
    const maSelect = document.createElement('select');
    maSelect.className = 'field users-row-control';
    const noneOpt = document.createElement('option');
    noneOpt.value = '';
    noneOpt.textContent = ut('usersNone', 'None');
    noneOpt.selected = !draft.musicAssistantUserId;
    maSelect.appendChild(noneOpt);
    maUsers.forEach((mu) => {
      if (!mu?.userId) return;
      const opt = document.createElement('option');
      opt.value = String(mu.userId);
      opt.textContent = maUserLabel(mu);
      opt.selected = String(mu.userId) === draft.musicAssistantUserId;
      maSelect.appendChild(opt);
    });
    maSelect.addEventListener('change', () => {
      draft.musicAssistantUserId = maSelect.value;
      if (!nameInput.value.trim() && draft.musicAssistantUserId) {
        const found = maUsers.find((m) => String(m.userId) === draft.musicAssistantUserId);
        if (found?.displayName) {
          nameInput.value = String(found.displayName);
          draft.name = String(found.displayName);
          nameFieldErr?.clear();
        }
      }
      updatePreview();
      saveLive();
    });
    maUserRowEl = settingsControlRow(
      ut('usersFieldMaUser', 'Music Assistant user'),
      ut(
        'usersFieldMaUserHint',
        'Creates a personal Music Assistant token automatically when the server token has admin access.',
      ),
      maSelect,
    ).row;
    maCard.insertBefore(maUserRowEl, playlistRowEl);
  };
  if (Array.isArray(maUsersCache)) {
    paintMaUserRow(maUsersCache);
  } else if (status?.maConfigured || draft.musicAssistantUserId) {
    paintMaUserRow([]);
    loadMaUsers().then((list) => {
      if (panel.isConnected) paintMaUserRow(list);
    });
  }

  maSecret = secretSettingsRow({
    title: ut('usersFieldMaToken', 'Music Assistant access token'),
    description: ut(
      'usersFieldMaTokenHint',
      'Optional manual token if the server token cannot create user tokens automatically.',
    ),
    hasSaved: !!existing?.hasMaToken,
    onCommit: isEdit
      ? (raw) => {
          const val = String(raw || '').trim();
          if (val) saveLive({ maToken: val });
        }
      : null,
    onClear: isEdit ? () => saveLive({ clearMaToken: true }) : null,
  });
  maCard.appendChild(maSecret.row);
  panel.appendChild(maCard);

  // ---- Group 7: Ground Control (Placed AFTER Music Assistant) ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionGroundControl', 'Ground Control')));
  const gcCard = document.createElement('div');
  gcCard.className = 'card';

  const gcSelect = document.createElement('select');
  gcSelect.className = 'field users-row-control';
  const autoOpt = document.createElement('option');
  autoOpt.value = '';
  autoOpt.textContent = ut('usersAutoMatchHa', 'Automatic (from Home Assistant person)');
  autoOpt.selected = !draft.groundControlId;
  gcSelect.appendChild(autoOpt);
  gcPeople.forEach((g) => {
    if (!g?.id) return;
    const opt = document.createElement('option');
    opt.value = String(g.id);
    opt.textContent = String(g.name || g.id);
    opt.selected = String(g.id) === draft.groundControlId;
    gcSelect.appendChild(opt);
  });
  gcSelect.addEventListener('change', () => {
    draft.groundControlId = gcSelect.value;
    updatePreview();
    saveLive();
  });
  const gcRowBuilt = settingsControlRow(
    ut('usersFieldGroundControl', 'Ground Control person'),
    ut(
      'usersFieldGroundControlHint',
      'Enrolled profile used by Voice Match and Vision Match to recognize this user.',
    ),
    gcSelect,
  );
  gcDescEl = gcRowBuilt.info.querySelector('.desc');
  gcCard.appendChild(gcRowBuilt.row);
  panel.appendChild(gcCard);

  // ---- Destructive Card (Existing users only) ----
  if (existing) {
    const dangerCard = document.createElement('div');
    dangerCard.className = 'card';
    dangerCard.style.marginTop = '16px';
    const removeRow = cameraListRow(
      ut('usersRemoveUserRow', 'Remove {name}', { name: existing.name }),
      ut('usersRemoveUserRowHint', 'Delete this user and clear their saved PIN and access tokens from this kiosk.'),
      [],
      {
        onClick: async () => {
          if (saving) return;
          const confirmed = await confirmDestructive({
            title: ut('usersDeleteTitle', 'Remove {name}?', { name: existing.name }),
            message: ut(
              'usersDeleteUserBody',
              'This removes {name} and their saved tokens and PIN from this kiosk.',
              { name: existing.name },
            ),
            confirmLabel: ut('commonRemove', 'Remove'),
          });
          if (!confirmed) return;
          saving = true;
          const ok = await exec('usersDeleteUser', { id: existing.id });
          saving = false;
          if (ok) {
            setCurrentPath('users');
            showTab('users');
          }
        },
      },
    );
    const trashIcon = document.createElement('span');
    trashIcon.className = 'camera-row-icon';
    trashIcon.style.color = 'var(--error)';
    trashIcon.innerHTML = ICON_TRASH;
    removeRow.querySelector('.camera-row-main').prepend(trashIcon);
    const removeName = removeRow.querySelector('.name');
    if (removeName) removeName.style.color = 'var(--error)';
    dangerCard.appendChild(removeRow);
    panel.appendChild(dangerCard);
  }

  // ---- Bottom Action Bar (New users only; existing users auto-save live) ----
  if (!isEdit) {
    const bottomBar = document.createElement('div');
    bottomBar.style.cssText = 'display:flex;justify-content:flex-end;padding:16px 0 8px;';
    bottomBar.appendChild(makeActionPair());
    panel.appendChild(bottomBar);
  }

  updatePreview();
  return panel;
}

function openUserSubpage(existing) {
  const tab = document.getElementById('tab-users');
  if (!tab) return;
  const subKey = existing ? existing.id : USER_ADD_SUBPAGE;
  tab.querySelectorAll(`:scope > .subpage.users-subpage[data-subpage="${CSS.escape(subKey)}"]`).forEach((n) => n.remove());
  tab.appendChild(buildUserSubpagePanel(existing));
  showTab(`users/${subKey}`);
}

/* ---- Add / Edit Role modal ---- */

const PERMISSION_ROWS = [
  ['admin', 'usersPermAdminTitle', 'Administrative access', 'usersPermAdminDesc', 'Open Settings, edit Native Dashboards and unlock Kiosk Mode.'],
  ['switchProfiles', 'usersPermSwitchProfilesTitle', 'Switch profiles', 'usersPermSwitchProfilesDesc', 'Open the profile switcher and switch to another allowed user on this kiosk.'],
  ['unlockLockdown', 'usersPermLockdownTitle', 'Disable Lockdown Mode', 'usersPermLockdownDesc', "Allow turning Lockdown Mode off with this role's PIN or profile."],
  ['dashboards', 'usersPermDashboardsTitle', 'Dashboards', 'usersPermDashboardsDesc', 'Return to the home dashboard and toggle Home Assistant sidebar.'],
  ['media', 'usersPermMediaTitle', 'Media & Music', 'usersPermMediaDesc', 'Open Music Library, Music Assistant, Now Playing and player controls.'],
  ['alarmsTimers', 'usersPermAlarmsTimersTitle', 'Alarms & Timers', 'usersPermAlarmsTimersDesc', 'View and manage alarms and timers.'],
  ['calendarTodo', 'usersPermCalendarTodoTitle', 'Calendar & To-do', 'usersPermCalendarTodoDesc', 'Open the Calendar and To-do views.'],
  ['cameras', 'usersPermCamerasTitle', 'Camera Streams', 'usersPermCamerasDesc', 'Open camera stream views.'],
  ['intercom', 'usersPermIntercomTitle', 'Intercom', 'usersPermIntercomDesc', 'Place room-to-room intercom calls.'],
  ['apps', 'usersPermAppsTitle', 'App Launcher', 'usersPermAppsDesc', 'Launch allowed Android apps.'],
  ['controls', 'usersPermControlsTitle', 'Quick controls', 'usersPermControlsDesc', 'Screensaver, Hold Mode, Battery Saver, Lockdown trigger and theme.'],
  ['gesturesGlance', 'usersPermGesturesGlanceTitle', 'Gestures & At a Glance actions', 'usersPermGesturesGlanceDesc', 'Allow gestures and At a Glance tap actions when Kiosk Mode disables them.'],
];

function openRoleModal(existing) {
  const isAdmin = existing?.id === 'admin';
  const isGuest = existing?.id === 'guest';
  const perms = existing?.permissions
    ? { ...existing.permissions }
    : {
        admin: false,
        switchProfiles: true,
        unlockLockdown: true,
        dashboards: true,
        media: true,
        alarmsTimers: true,
        calendarTodo: true,
        cameras: true,
        intercom: true,
        apps: true,
        controls: true,
        gesturesGlance: true,
      };

  const shell = modalShell({
    title: existing ? roleLabel(existing) : ut('usersAddRole', 'Add role'),
    width: 480,
    onDismiss: () => shell.close(),
  });
  shell.card.classList.add('calendar-editor');

  const form = document.createElement('div');
  form.className = 'modal-form';

  const nameInput = document.createElement('input');
  nameInput.type = 'text';
  nameInput.className = 'field';
  nameInput.style.maxWidth = 'none';
  nameInput.maxLength = 50;
  nameInput.value = existing ? roleLabel(existing) : '';
  nameInput.disabled = isAdmin || isGuest;
  const roleNameField = formField(ut('usersFieldRoleName', 'Role name'), nameInput);
  form.appendChild(roleNameField);
  const roleNameErr = attachFieldError(roleNameField, nameInput);

  if (isAdmin) {
    const note = document.createElement('div');
    note.style.cssText =
      'padding:14px;border-radius:14px;background:var(--surface-2);'
      + 'color:var(--muted);font-size:13.5px;line-height:1.5;';
    note.textContent = ut(
      'usersAdminRoleFixedNote',
      'The built-in Admin role always has full access so you cannot lock yourself out of Settings.',
    );
    form.appendChild(note);
  } else {
    const listWrap = document.createElement('div');
    const subInputs = [];
    PERMISSION_ROWS.forEach(([key, titleId, titleFallback, descId, descFallback]) => {
      if (key === 'admin' && isGuest) return;
      const titleText = ut(titleId, titleFallback);
      const descText = ut(descId, descFallback);
      const checked = key === 'admin' ? !!perms.admin : (!!perms.admin || !!perms[key]);
      const disabled = key !== 'admin' && !!perms.admin;
      const sw = switchControl(checked, titleText, (inp) => {
        perms[key] = inp.checked;
        if (key === 'admin') {
          subInputs.forEach(({ k, input }) => {
            input.checked = inp.checked ? true : !!perms[k];
            input.disabled = inp.checked;
          });
        }
      }, disabled);
      if (key !== 'admin') subInputs.push({ k: key, input: sw.input });
      const row = cameraListRow(titleText, descText, [sw.el], {
        onClick: () => {
          if (sw.input.disabled) return;
          sw.input.checked = !sw.input.checked;
          sw.input.dispatchEvent(new Event('change'));
        },
      });
      listWrap.appendChild(row);
    });
    form.appendChild(listWrap);
  }

  shell.body.appendChild(form);

  if (existing?.removable) {
    const removeBtn = button(ut('commonRemove', 'Remove'), 'btn-text danger', async () => {
      const label = roleLabel(existing);
      const confirmed = await confirmDestructive({
        title: ut('usersDeleteTitle', 'Remove {name}?', { name: label }),
        message: ut('usersDeleteRoleBody', 'Users assigned to {name} will move to the Guest role.', { name: label }),
        confirmLabel: ut('commonRemove', 'Remove'),
      });
      if (!confirmed) return;
      removeBtn.disabled = true;
      const ok = await exec('usersDeleteRole', { id: existing.id });
      if (ok) shell.close();
      else removeBtn.disabled = false;
    });
    shell.foot.appendChild(removeBtn);
  }

  const closeLabel = isAdmin ? ut('commonClose', 'Close') : ut('commonCancel', 'Cancel');
  shell.foot.appendChild(button(closeLabel, 'btn-text', () => shell.close()));

  if (!isAdmin) {
    const saveBtn = button(ut('commonSave', 'Save'), 'btn-primary', async () => {
      const trimmed = isGuest ? 'Guest' : nameInput.value.trim();
      roleNameErr.clear();
      if (!isGuest && !trimmed) {
        roleNameErr.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: true });
        return;
      }
      saveBtn.disabled = true;
      const payload = {
        ...(existing ? { id: existing.id } : {}),
        name: trimmed,
        permissions: perms,
      };
      const r = await cmd('usersSaveRole', payload, { timeoutMs: 12000 }).catch((e) => ({ ok: false, error: String(e) }));
      if (!r?.ok) {
        showToast({
          title: ut('usersTitle', 'Users & Roles'),
          message: String(r?.error || ut('commonSaveFailed', 'Save failed')),
          kind: 'error',
        });
        saveBtn.disabled = false;
        return;
      }
      if (r.data) {
        status = r.data;
        draw();
      } else {
        await refreshUsersPage();
      }
      shell.close();
    });
    shell.foot.appendChild(saveBtn);
  }

  if (!existing && window.matchMedia?.('(pointer: fine)').matches) {
    setTimeout(() => nameInput.focus(), 30);
  }
}

/* ---- Allowed users on this kiosk modal ---- */

function openAllowedModal() {
  if (!status) return;
  const allUsers = [...(status.users || []), status.guest].filter(Boolean);
  const stored = Array.isArray(status.allowedProfiles) ? status.allowedProfiles : [];
  let allowAll = stored.length === 0;
  const selected = new Set(allowAll ? allUsers.map((u) => u.id) : stored);

  const shell = modalShell({
    title: ut('usersAllowedOnKiosk', 'Allowed users on this kiosk'),
    width: 440,
    onDismiss: () => shell.close(),
  });

  const paintList = () => {
    shell.body.replaceChildren();
    const allSw = switchControl(allowAll, ut('usersAllUsers', 'All users'), (inp) => {
      allowAll = inp.checked;
      paintList();
    });
    const allRow = cameraListRow(
      ut('usersAllUsers', 'All users'),
      ut('usersAllUsersHint', 'Show every user in the household directory on this kiosk.'),
      [allSw.el],
      {
        onClick: () => {
          allSw.input.checked = !allSw.input.checked;
          allSw.input.dispatchEvent(new Event('change'));
        },
      },
    );
    shell.body.appendChild(allRow);

    if (!allowAll) {
      allUsers.forEach((u) => {
        const role = (status.roles || []).find((r) => r.id === u.effectiveRoleId);
        const isAdm = !!role?.permissions?.admin;
        const sw = switchControl(isAdm || selected.has(u.id), userLabel(u), (inp) => {
          if (inp.checked) selected.add(u.id);
          else selected.delete(u.id);
        }, isAdm);
        const row = cameraListRow(userLabel(u), roleLabel(role), [sw.el], {
          onClick: () => {
            if (sw.input.disabled) return;
            sw.input.checked = !sw.input.checked;
            sw.input.dispatchEvent(new Event('change'));
          },
        });
        row.classList.add('calendar-row');
        row.querySelector('.camera-row-main').prepend(avatarDisc(u));
        shell.body.appendChild(row);
      });
    }
  };
  paintList();

  const cancel = button(ut('commonCancel', 'Cancel'), 'btn-text', () => shell.close());
  const save = button(ut('commonSave', 'Save'), 'btn-primary', async () => {
    save.disabled = true;
    const ok = await exec('usersSetKioskProfiles', {
      allowedProfiles: allowAll ? [] : [...selected],
    });
    if (ok) shell.close();
    else save.disabled = false;
  });
  shell.foot.append(cancel, save);
}

/* ---- Confirmations from list rows ---- */

async function confirmDeleteUser(user) {
  const confirmed = await confirmDestructive({
    title: ut('usersDeleteTitle', 'Remove {name}?', { name: user.name }),
    message: ut(
      'usersDeleteUserBody',
      'This removes {name} and their saved tokens and PIN from this kiosk.',
      { name: user.name },
    ),
    confirmLabel: ut('commonRemove', 'Remove'),
  });
  if (confirmed) await exec('usersDeleteUser', { id: user.id });
}

async function confirmDeleteRole(role) {
  if (!role?.removable) return;
  const label = roleLabel(role);
  const confirmed = await confirmDestructive({
    title: ut('usersDeleteTitle', 'Remove {name}?', { name: label }),
    message: ut('usersDeleteRoleBody', 'Users assigned to {name} will move to the Guest role.', { name: label }),
    confirmLabel: ut('commonRemove', 'Remove'),
  });
  if (confirmed) await exec('usersDeleteRole', { id: role.id });
}

/* ---- Page renderer ---- */

function moveUser(from, to) {
  const list = [...(status?.users || [])];
  if (from < 0 || from >= list.length || to < 0 || to >= list.length || from === to) return;
  const [moved] = list.splice(from, 1);
  list.splice(to, 0, moved);
  exec('usersReorderUsers', { ids: list.map((u) => u.id) });
}

function buildUserRow(user, index, count) {
  const row = document.createElement('div');
  row.className = 'row camera-list-row calendar-row';
  const main = document.createElement('div');
  main.className = 'camera-row-main';

  let handle = null;
  if (count > 1) {
    handle = document.createElement('span');
    handle.className = 'camera-row-icon order-handle';
    handle.innerHTML = cameraIcon('drag');
    main.appendChild(handle);
  }
  main.appendChild(avatarDisc(user));

  const info = document.createElement('div');
  info.className = 'info';
  const nameLine = document.createElement('div');
  nameLine.className = 'name';
  nameLine.style.cssText = 'display:flex;align-items:center;gap:6px;';
  const nameSpan = document.createElement('span');
  nameSpan.textContent = user.name;
  nameLine.appendChild(nameSpan);
  if (user.hasPin) {
    const lock = document.createElement('span');
    lock.style.cssText = 'width:15px;height:15px;display:inline-flex;color:var(--muted);flex:none;';
    lock.innerHTML = ICON_LOCK;
    nameLine.appendChild(lock);
  }
  const desc = document.createElement('div');
  desc.className = 'desc';
  desc.textContent = userSubtitle(user);
  info.append(nameLine, desc);
  main.appendChild(info);

  const actions = document.createElement('div');
  actions.className = 'camera-row-actions';
  actions.addEventListener('click', (e) => e.stopPropagation());
  if (count > 1) {
    const up = cameraAction(t('commonMoveUp'), () => moveUser(index, index - 1), false, 'up', index === 0);
    const down = cameraAction(t('commonMoveDown'), () => moveUser(index, index + 1), false, 'down', index === count - 1);
    up.classList.add('order-arrow');
    down.classList.add('order-arrow');
    actions.append(up, down);
  }
  actions.appendChild(cameraAction(t('commonRemove'), () => confirmDeleteUser(user), false, 'delete'));

  row.append(main, actions);
  row.classList.add('camera-row-clickable');
  row.tabIndex = 0;
  let press = null;
  row.addEventListener('pointerdown', (e) => {
    press = { id: e.pointerId, x: e.clientX, y: e.clientY, travel: 0 };
  });
  row.addEventListener('pointermove', (e) => {
    if (!press || e.pointerId !== press.id) return;
    press.travel = Math.max(press.travel, Math.hypot(e.clientX - press.x, e.clientY - press.y));
  });
  row.addEventListener('click', (event) => {
    const dragged = press && press.travel > 6;
    press = null;
    if (event.target.closest('button, .order-handle, .switch')) return;
    if (!dragged || event.detail === 0) openUserSubpage(user);
  });
  row.addEventListener('keydown', (event) => {
    if ((event.key === 'Enter' || event.key === ' ') && event.target === row) {
      event.preventDefault();
      openUserSubpage(user);
    }
  });
  if (handle) orderable(row, handle, index, moveUser);
  return row;
}

function buildRoleRow(role) {
  const countSpan = document.createElement('span');
  countSpan.className = 'desc';
  countSpan.style.cssText = 'font-variant-numeric:tabular-nums;margin-right:2px;';
  countSpan.textContent = String(role.userCount ?? 0);

  const trailing = [countSpan];
  if (role.removable) {
    trailing.push(cameraAction(t('commonRemove'), () => confirmDeleteRole(role), false, 'delete'));
  } else {
    trailing.push(chevronSpan());
  }

  const row = cameraListRow(roleLabel(role), roleSummary(role), trailing, {
    onClick: () => openRoleModal(role),
  });
  const icon = document.createElement('span');
  icon.className = 'camera-row-icon';
  icon.innerHTML = role.id === 'admin' ? ROLE_ICON_SHIELD : ROLE_ICON_BADGE;
  row.querySelector('.camera-row-main').prepend(icon);
  return row;
}

function makeHeading(text) {
  const h = document.createElement('h2');
  h.className = 'card-title users-custom';
  h.textContent = text;
  return h;
}

function syncSubpages(tab, { force = false } = {}) {
  const openPanel = tab.querySelector(':scope > .subpage.users-subpage.open');
  const openKey = !force && openPanel ? openPanel.dataset.subpage : null;
  const users = status?.users || [];
  const validKeys = new Set([USER_ADD_SUBPAGE, ...users.map((u) => u.id)]);

  tab.querySelectorAll(':scope > .subpage.users-subpage').forEach((n) => {
    if (n.dataset.subpage === openKey && validKeys.has(openKey)) return;
    n.remove();
  });

  if (openKey !== USER_ADD_SUBPAGE) {
    tab.appendChild(buildUserSubpagePanel(null));
  }
  users.forEach((u) => {
    if (u.id === openKey) {
      openPanel.dataset.title = u.name;
      return;
    }
    tab.appendChild(buildUserSubpagePanel(u));
  });

  const slash = currentPath.indexOf('/');
  if (slash > 0 && currentPath.slice(0, slash) === 'users') {
    const sub = currentPath.slice(slash + 1);
    if (!applySubpageView('users', sub)) {
      setCurrentPath('users');
      showTab('users');
    } else {
      refreshNavigationText();
    }
  }
}

function draw({ forceSubpages = false } = {}) {
  const tab = document.getElementById('tab-users');
  if (!tab || !status) return;
  lastDrawnStatusJson = JSON.stringify(status);

  tab.querySelectorAll(':scope > .users-custom, :scope > .users-custom-host').forEach((n) => n.remove());

  const topNodes = [];
  const allUsers = [...(status.users || []), status.guest].filter(Boolean);
  const active = allUsers.find((u) => u.id === status.activeUserId) || status.guest;
  const activeRole = (status.roles || []).find((r) => r.id === status.activeRoleId);

  // 1. Active User Card
  if (!isHeadless() && active) {
    const activeCard = document.createElement('div');
    activeCard.className = 'card users-custom';
    const actions = [];
    if ((status.selectableIds || []).length > 1) {
      const switchBtn = button(ut('usersSwitchUser', 'Switch user'), 'btn-ghost', openSwitchModal);
      switchBtn.style.width = 'auto';
      actions.push(switchBtn);
    }
    const activeRow = cameraListRow(
      userLabel(active),
      `${ut('usersActiveNow', 'Active on this kiosk')} · ${roleLabel(activeRole)}`,
      actions,
    );
    activeRow.classList.add('calendar-row');
    activeRow.querySelector('.camera-row-main').prepend(avatarDisc(active));
    activeCard.appendChild(activeRow);
    topNodes.push(activeCard);
  }

  // 2. Users Section
  topNodes.push(makeHeading(ut('usersSectionUsers', 'Users')));
  const usersCard = document.createElement('div');
  usersCard.className = 'card users-custom';
  const users = status.users || [];
  users.forEach((u, idx) => {
    usersCard.appendChild(buildUserRow(u, idx, users.length));
  });

  if (status.guest) {
    const guestRole = (status.roles || []).find((r) => r.id === 'guest');
    const guestRow = cameraListRow(
      userLabel(status.guest),
      ut('usersGuestSubtitle', 'Built-in unlinked profile for visitors and idle kiosks'),
      [chevronSpan()],
      { onClick: () => guestRole && openRoleModal(guestRole) },
    );
    guestRow.classList.add('calendar-row');
    guestRow.querySelector('.camera-row-main').prepend(avatarDisc(status.guest));
    usersCard.appendChild(guestRow);
  }

  const addUserRow = cameraListRow(
    ut('usersAddUser', 'Add user'),
    ut(
      'usersAddUserHint',
      'Create a local user and link optional Home Assistant, Music Assistant or Ground Control accounts.',
    ),
    [chevronSpan()],
    { icon: 'add', onClick: () => openUserSubpage(null) },
  );
  const addUserIcon = addUserRow.querySelector('.camera-row-icon');
  if (addUserIcon) addUserIcon.style.color = 'var(--primary)';
  usersCard.appendChild(addUserRow);

  const importRow = cameraListRow(
    ut('usersImportHa', 'Import from Home Assistant'),
    ut(
      'usersImportHaHint',
      'Create users from Home Assistant person entities and match Ground Control automatically.',
    ),
    [],
    { icon: 'download', onClick: openImportModal },
  );
  usersCard.appendChild(importRow);
  topNodes.push(usersCard);

  // 3. Roles Section
  topNodes.push(makeHeading(ut('usersSectionRoles', 'Roles')));
  const rolesCard = document.createElement('div');
  rolesCard.className = 'card users-custom';
  (status.roles || []).forEach((role) => {
    rolesCard.appendChild(buildRoleRow(role));
  });
  const addRoleRow = cameraListRow(
    ut('usersAddRole', 'Add role'),
    ut('usersAddRoleHint', 'Create a custom role with its own permissions.'),
    [],
    { icon: 'add', onClick: () => openRoleModal(null) },
  );
  const addRoleIcon = addRoleRow.querySelector('.camera-row-icon');
  if (addRoleIcon) addRoleIcon.style.color = 'var(--primary)';
  rolesCard.appendChild(addRoleRow);
  topNodes.push(rolesCard);

  putTop(tab, topNodes);

  // 4. This Kiosk Section
  const drawerRow = tab.querySelector('[data-key="users.show_in_drawer"]');
  const thisKioskCard = drawerRow?.closest('.card');
  const thisKioskHeading = thisKioskCard?.previousElementSibling;
  if (thisKioskCard) {
    if (isHeadless()) {
      thisKioskCard.style.display = 'none';
      if (thisKioskHeading?.classList.contains('card-title')) {
        thisKioskHeading.style.display = 'none';
      }
      thisKioskCard.querySelectorAll('.users-kiosk-row').forEach((n) => n.remove());
    } else {
      thisKioskCard.style.display = '';
      if (thisKioskHeading?.classList.contains('card-title')) {
        thisKioskHeading.style.display = '';
      }

      let defaultRow = thisKioskCard.querySelector('.users-kiosk-row[data-users-kiosk="default"]');
      let defSelect = defaultRow?.querySelector('select');
      if (!defaultRow || !defSelect) {
        defaultRow?.remove();
        defaultRow = document.createElement('div');
        defaultRow.className = 'row users-kiosk-row';
        defaultRow.dataset.usersKiosk = 'default';
        const defInfo = document.createElement('div');
        defInfo.className = 'info';
        const defName = document.createElement('div');
        defName.className = 'name';
        defName.textContent = ut('usersDefaultOnKiosk', 'Default user on this kiosk');
        const defDesc = document.createElement('div');
        defDesc.className = 'desc';
        defDesc.textContent = ut(
          'usersDefaultOnKioskHint',
          'Active when the app starts and after an idle timeout.',
        );
        defInfo.append(defName, defDesc);

        defSelect = document.createElement('select');
        defSelect.className = 'field';
        defSelect.addEventListener('change', async () => {
          defSelect.disabled = true;
          await exec('usersSetKioskProfiles', { defaultProfile: defSelect.value });
          defSelect.disabled = false;
        });
        defaultRow.append(defInfo, defSelect);
      } else {
        defaultRow.querySelector('.name').textContent = ut('usersDefaultOnKiosk', 'Default user on this kiosk');
        defaultRow.querySelector('.desc').textContent = ut(
          'usersDefaultOnKioskHint',
          'Active when the app starts and after an idle timeout.',
        );
      }

      const wantOptions = allUsers.map((u) => `${u.id}:${userLabel(u)}`).join('|');
      const curOptions = [...defSelect.options].map((o) => `${o.value}:${o.textContent}`).join('|');
      if (wantOptions !== curOptions) {
        defSelect.replaceChildren();
        allUsers.forEach((u) => {
          const opt = document.createElement('option');
          opt.value = u.id;
          opt.textContent = userLabel(u);
          defSelect.appendChild(opt);
        });
      }
      if (defSelect.value !== status.defaultProfile) {
        defSelect.value = status.defaultProfile;
      }

      const storedAllowed = Array.isArray(status.allowedProfiles) ? status.allowedProfiles : [];
      const allowedSummary = storedAllowed.length === 0
        ? ut('usersAllUsers', 'All users')
        : allUsers
            .filter((u) => (status.selectableIds || []).includes(u.id))
            .map((u) => userLabel(u))
            .join(', ');

      let allowedRow = thisKioskCard.querySelector('.users-kiosk-row[data-users-kiosk="allowed"]');
      if (!allowedRow) {
        allowedRow = cameraListRow(
          ut('usersAllowedOnKiosk', 'Allowed users on this kiosk'),
          allowedSummary,
          [chevronSpan()],
          { onClick: openAllowedModal },
        );
        allowedRow.classList.add('users-kiosk-row');
        allowedRow.dataset.usersKiosk = 'allowed';
      } else {
        const nameEl = allowedRow.querySelector('.name');
        const descEl = allowedRow.querySelector('.desc');
        if (nameEl) nameEl.textContent = ut('usersAllowedOnKiosk', 'Allowed users on this kiosk');
        if (descEl) descEl.textContent = allowedSummary;
      }

      if (thisKioskCard.firstElementChild !== defaultRow) {
        thisKioskCard.prepend(defaultRow);
      }
      if (defaultRow.nextElementSibling !== allowedRow) {
        defaultRow.after(allowedRow);
      }
    }
  }

  syncSubpages(tab, { force: forceSubpages });
}

export async function refreshUsersPage() {
  const prevJson = lastDrawnStatusJson;
  await load();
  if (document.querySelector('#tab-users.active')) {
    loadList(domainEntitySpec('person')).catch(() => null);
    loadList(domainEntitySpec('calendar')).catch(() => null);
    loadList(domainEntitySpec('todo')).catch(() => null);
    if (status?.maConfigured) {
      loadMaUsers().catch(() => null);
    }
  }
  const tab = document.getElementById('tab-users');
  const alreadyMounted = !!tab?.querySelector(':scope > .users-custom');
  if (alreadyMounted && status && JSON.stringify(status) === prevJson) {
    return;
  }
  if (alreadyMounted && pointerDownInUsers) {
    pendingDrawAfterPointer = true;
    return;
  }
  draw();
}

export function renderUsersPage() {
  if (!watching) {
    watching = true;
    const clearPointer = () => {
      if (!pointerDownInUsers) return;
      pointerDownInUsers = false;
      if (pendingDrawAfterPointer) {
        pendingDrawAfterPointer = false;
        setTimeout(() => { if (!pointerDownInUsers) draw(); }, 0);
      }
    };
    document.addEventListener('pointerdown', (e) => {
      if (e.target?.closest?.('#tab-users')) pointerDownInUsers = true;
    }, true);
    document.addEventListener('pointerup', clearPointer, true);
    document.addEventListener('pointercancel', clearPointer, true);
    watchUpdates(
      ['users', 'ground-control'],
      refreshUsersPage,
      { visible: () => !!document.querySelector('#tab-users.active') },
    );
  }
  if (status) draw();
  else refreshUsersPage();
}
