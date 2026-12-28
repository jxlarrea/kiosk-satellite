import { isHeadless } from './headless.js';
import { haText, t } from './localization.js';
import { cmd, state } from './core.js';
import { watchUpdates } from './live.js';
import { orderable } from './orderable.js';
import { cameraAction, cameraIcon, cameraListRow } from './cameras.js';
import { cachedList, choiceBox, loadList, pickField, pickItem } from './entity_picker.js';
import { dashboardViewRow } from './dashboard_picker.js';
import {
  decodeLibraryHidden,
  encodeLibraryHidden,
  libraryHiddenText,
  openLibraryHiddenPicker,
} from './library_hidden.js';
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
import { queueScreenshotRefresh } from './ws.js';

/* ---- Users & Roles ----
   Mirrors Settings > Users & Roles (ui/users_settings.dart) 1-for-1: local
   users, Home Assistant / Music Assistant / Ground Control account links,
   personal calendar / to-do list / playlist associations on dedicated
   second-level User and Role subpages, customizable roles with per-feature
   3-state capability overrides and per-kiosk default and allowed profiles. */

const USER_ADD_SUBPAGE = '_add';
const ROLE_ADD_SUBPAGE = 'role__add';
const ROLE_SUBPAGE_PREFIX = 'role_';
const roleSubpageKey = (role) => (role ? `${ROLE_SUBPAGE_PREFIX}${role.id}` : ROLE_ADD_SUBPAGE);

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

const ICON_SWITCH_USER =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ' stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<rect x="7" y="3" width="14" height="14" rx="2"/>'
  + '<path d="M3 7v12a2 2 0 0 0 2 2h12"/>'
  + '<circle cx="14" cy="8" r="2"/>'
  + '<path d="M10 14c.8-1.4 2.2-2 4-2s3.2.6 4 2"/></svg>';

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
  if (p.pluginViews) parts.push(ut('usersPermPluginViewsShort', 'Plugin views'));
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
        if (ok) {
          queueScreenshotRefresh();
          shell.close();
        }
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
      paintOverviewActiveUser();
      queueScreenshotRefresh();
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

function preferredImportAdmins(list, needsAdmin) {
  if (!Array.isArray(list) || !list.length) return new Set();
  if (!needsAdmin) {
    return new Set(
      list.filter((p) => p.isTokenOwner || p.isHaAdmin).map((p) => p.entity),
    );
  }
  const tokenOwners = list.filter((p) => p.isTokenOwner).map((p) => p.entity);
  if (tokenOwners.length) return new Set(tokenOwners);
  const haAdmins = list.filter((p) => p.isHaAdmin).map((p) => p.entity);
  if (haAdmins.length) return new Set(haAdmins);
  if (list.length === 1) return new Set([list[0].entity]);
  return new Set();
}

async function openImportModal() {
  const r = await cmd('usersHaPersons', {}, { timeoutMs: 12000 }).catch(() => null);
  const persons = Array.isArray(r?.data?.persons) ? r.data.persons : [];
  const needsAdmin = !!r?.data?.needsAdmin;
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

  const rolesList = status?.roles || [];
  const adminRole = rolesList.find((x) => x.id === 'admin') || { id: 'admin', name: 'Admin' };
  const nonAdminRole = rolesList.find((x) => x.id === 'household')
    || rolesList.find((x) => x.id !== 'guest' && !x.permissions?.admin)
    || { id: 'household', name: 'Household' };
  const preferredAdmins = preferredImportAdmins(unlinked, needsAdmin);
  const selectedRoles = new Map(
    unlinked.map((p) => [p.entity, preferredAdmins.has(p.entity) ? adminRole.id : nonAdminRole.id]),
  );

  const shell = modalShell({
    title: ut('usersImportHa', 'Import from Home Assistant'),
    width: 520,
    onDismiss: () => shell.close(),
  });

  let importBtn = null;
  const warnRow = hintRow(
    ut('usersImportChooseAdmin', 'Choose at least one Admin user.'),
    { warn: true },
  );
  warnRow.style.margin = '12px 0 0';

  const rowRefs = new Map();
  const syncModalState = () => {
    const hasAdmin = [...selectedRoles.values()].includes(adminRole.id);
    const missingAdmin = needsAdmin && selectedRoles.size > 0 && !hasAdmin;
    warnRow.hidden = !missingAdmin;
    if (importBtn) {
      importBtn.disabled = selectedRoles.size === 0 || missingAdmin;
    }
    rowRefs.forEach((ref, entity) => {
      const roleId = selectedRoles.get(entity);
      const checked = !!roleId;
      const isAdmin = roleId === adminRole.id;
      ref.sw.input.checked = checked;
      ref.chip.hidden = !checked;
      ref.chip.textContent = `${isAdmin ? roleLabel(adminRole) : roleLabel(nonAdminRole)} \u25BE`;
      ref.chip.style.borderColor = isAdmin ? 'var(--primary)' : '';
      ref.chip.style.color = isAdmin ? 'var(--primary)' : '';
    });
  };

  unlinked.forEach((p) => {
    const chip = document.createElement('button');
    chip.type = 'button';
    chip.className = 'btn-ghost';
    chip.style.cssText = 'height:30px; width:auto; padding:0 12px; font-size:12px; border-radius:999px; flex-shrink:0;';
    chip.addEventListener('click', (ev) => {
      ev.stopPropagation();
      const cur = selectedRoles.get(p.entity);
      if (!cur) return;
      selectedRoles.set(p.entity, cur === adminRole.id ? nonAdminRole.id : adminRole.id);
      syncModalState();
    });

    const toggleRow = (checked) => {
      if (checked) {
        if (!selectedRoles.has(p.entity)) {
          selectedRoles.set(
            p.entity,
            preferredAdmins.has(p.entity) ? adminRole.id : nonAdminRole.id,
          );
        }
      } else {
        selectedRoles.delete(p.entity);
      }
      syncModalState();
    };

    const sw = switchControl(true, p.name || p.entity, (input) => toggleRow(input.checked));
    sw.el.addEventListener('click', (ev) => ev.stopPropagation());

    const subParts = [p.entity];
    if (p.maMatched) subParts.push('Music Assistant');
    if (p.groundControlId) subParts.push(ut('usersBadgeGroundControl', 'Ground Control'));
    const row = cameraListRow(p.name || p.entity, subParts.join(' · '), [chip, sw.el], {
      onClick: () => toggleRow(!selectedRoles.has(p.entity)),
    });
    row.classList.add('calendar-row');
    row.querySelector('.camera-row-main').prepend(
      avatarDisc({
        name: p.name || p.entity,
        color: p.color,
        personEntity: p.entity,
        picture: p.picture !== false,
      }),
    );
    rowRefs.set(p.entity, { sw, chip });
    shell.body.appendChild(row);
  });

  shell.body.appendChild(warnRow);

  const cancel = button(ut('commonCancel', 'Cancel'), 'btn-text', () => shell.close());
  importBtn = button(ut('usersImportAction', 'Import'), 'btn-primary', async () => {
    if (!selectedRoles.size) return;
    if (needsAdmin && ![...selectedRoles.values()].includes(adminRole.id)) return;
    importBtn.disabled = true;
    const ok = await exec('usersImportHaPersons', {
      entities: [...selectedRoles.keys()],
      roles: Object.fromEntries(selectedRoles),
    });
    if (ok) shell.close();
    else syncModalState();
  });
  shell.foot.append(cancel, importBtn);
  syncModalState();
}

/* ---- Second-level User Add / Edit Settings Subpage ---- */

function makeSubpageHeading(text) {
  const h = document.createElement('h2');
  h.className = 'card-title';
  h.textContent = text;
  return h;
}

function buildUserSubpagePanel(existing) {
  const isGuest = existing?.id === 'guest' || !!existing?.builtIn;
  const subKey = existing ? existing.id : USER_ADD_SUBPAGE;
  const pageTitle = isGuest
    ? userLabel(existing)
    : (existing ? existing.name : ut('usersAddUser', 'Add user'));
  SUBPAGE_ICONS[subKey] = existing ? ICON_PERSON : ICON_PERSON_ADD;

  const panel = document.createElement('div');
  panel.className = 'subpage users-subpage';
  panel.dataset.subpage = subKey;
  panel.dataset.title = pageTitle;

  const peopleSpec = domainEntitySpec('person');
  const calendarSpec = domainEntitySpec('calendar');
  const todoSpec = domainEntitySpec('todo');
  if (!isGuest) {
    loadList(peopleSpec).catch(() => null);
    loadList(calendarSpec).catch(() => null);
    loadList(todoSpec).catch(() => null);
  }

  const guestRole = (status?.roles || []).find((r) => r.id === 'guest');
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
  const matchUnlinkedGcId = (personEntity, friendlyName) => {
    const taken = new Set(
      (status?.users || [])
        .filter((u) => u && u.id !== existing?.id && u.groundControlId)
        .map((u) => String(u.groundControlId)),
    );
    const nameLower = String(friendlyName || '').trim().toLowerCase();
    const slugLower = String(personEntity || '').startsWith('person.')
      ? String(personEntity).slice('person.'.length).trim().toLowerCase()
      : '';
    if (!nameLower && !slugLower) return '';
    const match = gcPeople.find((g) => {
      const gid = String(g?.id || '').trim();
      if (!gid || taken.has(gid)) return false;
      const gName = String(g?.name || '').trim().toLowerCase();
      if (!gName) return false;
      return (nameLower && gName === nameLower) || (slugLower && gName === slugLower);
    });
    return match ? String(match.id) : '';
  };

  // Live Identity Banner elements
  const bannerAvatarHost = document.createElement('div');
  bannerAvatarHost.style.flex = 'none';
  const bannerTitle = document.createElement('div');
  bannerTitle.className = 'name';
  bannerTitle.style.cssText = 'font-size:17px;font-weight:600;';
  const bannerSummary = document.createElement('div');
  bannerSummary.className = 'desc';
  let gcSelectEl = null;

  const updatePreview = () => {
    if (isGuest) {
      bannerTitle.textContent = userLabel(existing);
      bannerAvatarHost.replaceChildren(avatarDisc(existing, 52));
      bannerSummary.textContent = ut(
        'usersGuestSubtitle',
        'Default profile for visitors and when the kiosk is idle',
      );
      return;
    }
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
    const badges = [];
    if (roleObj) badges.push(roleLabel(roleObj));
    if (draft.personEntity) badges.push(draft.personEntity);
    bannerSummary.textContent = badges.join(' · ');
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
      let payload;
      let nextTitle = pageTitle;
      if (isGuest) {
        payload = {
          id: 'guest',
          musicAssistantUserId: draft.musicAssistantUserId,
          dashboard: draft.dashboard.trim(),
          ...extra,
        };
      } else {
        const typedName = (nameInput?.value ?? draft.name).trim();
        if (!typedName) {
          nameFieldErr?.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: false });
        } else {
          nameFieldErr?.clear();
          lastSavedName = typedName;
        }
        const effectiveName = typedName || lastSavedName;
        if (!effectiveName) return false;
        nextTitle = effectiveName;
        payload = {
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
      }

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

      panel.dataset.title = nextTitle;
      if (r.data && Array.isArray(r.data.users)) {
        status = r.data;
        const updated = isGuest
          ? status.guest
          : status.users.find((u) => u.id === existing.id);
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

  if (isGuest) {
    const roleTag = document.createElement('span');
    roleTag.className = 'desc';
    roleTag.style.marginRight = '4px';
    roleTag.textContent = guestRole ? roleLabel(guestRole) : ut('usersRoleGuest', 'Guest');
    const guestRoleRow = cameraListRow(
      ut('usersFieldRole', 'Role'),
      ut('usersFieldRoleHint', 'Choose which views, menus and actions are available while this user is active.'),
      [roleTag, chevronSpan()],
      { onClick: () => guestRole && openRoleSubpage(guestRole) },
    );
    profileCard.appendChild(guestRoleRow);
    panel.appendChild(profileCard);
  } else {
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
    roles
      .filter((r) => !existing?.isSoleAdmin || r?.permissions?.admin)
      .forEach((r) => {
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
        ut('usersFieldRoleHint', 'Choose which views, menus and actions are available while this user is active.'),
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

    let pinSaved = !!existing?.hasPin;
    let syncReqPinVisibility = () => {};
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
            pinSaved = true;
            syncReqPinVisibility();
            saveLive({ pin: val });
          }
        : null,
      onClear: isEdit
        ? () => {
            pinFieldErr?.clear();
            pinSaved = false;
            syncReqPinVisibility();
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
    const reqPinRow = settingsControlRow(
      reqPinLabel,
      ut('usersRequirePinSwitchHint', "Ask for this user's PIN before activating their profile by touch."),
      reqPinSw.el,
    ).row;
    securityCard.appendChild(reqPinRow);
    syncReqPinVisibility = () => {
      const hasTypedPin = !!(pinSecret?.input?.value || '').trim();
      const activePin = (pinSaved && !pinSecret?.isCleared?.()) || hasTypedPin;
      reqPinRow.hidden = !activePin;
    };
    pinSecret.input.addEventListener('input', syncReqPinVisibility);
    pinSecret.input.addEventListener('change', syncReqPinVisibility);
    securityCard.addEventListener('click', () => setTimeout(syncReqPinVisibility, 0));
    syncReqPinVisibility();
    panel.appendChild(securityCard);
  }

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

  if (!isGuest) {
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
        if (draft.personEntity) {
          const entityItem = (cachedList(peopleSpec.key)?.items || []).find((i) => i.id === draft.personEntity);
          if (nameInput && !nameInput.value.trim() && entityItem?.name) {
            nameInput.value = entityItem.name;
            draft.name = entityItem.name;
            nameFieldErr?.clear();
          }
          if (!draft.groundControlId) {
            const matchedGc = matchUnlinkedGcId(draft.personEntity, entityItem?.name || draft.name);
            if (matchedGc) {
              draft.groundControlId = matchedGc;
              if (gcSelectEl) gcSelectEl.value = matchedGc;
            }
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
        ut('usersFieldHaPersonHint', "Used for this user's profile photo and Home Assistant identity."),
        personPick.el,
      ).row,
    );
  }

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
  let usePersonalHa = !!existing?.hasHaToken;
  const usePersonalHaLabel = ut('usersUsePersonalHaToken', 'Use personal access token');
  const usePersonalHaSw = switchControl(usePersonalHa, usePersonalHaLabel, (inp) => {
    usePersonalHa = inp.checked;
    haSecret.row.hidden = !usePersonalHa;
    if (!usePersonalHa) {
      haSecret.input.value = '';
      if (existing?.hasHaToken && isEdit) {
        saveLive({ clearHaToken: true });
      }
    }
  });
  haCard.appendChild(
    settingsControlRow(
      usePersonalHaLabel,
      ut(
        'usersUsePersonalHaTokenHint',
        'Sign into Home Assistant dashboards and voice commands as this user instead of the main kiosk account.',
      ),
      usePersonalHaSw.el,
    ).row,
  );
  haSecret.row.hidden = !usePersonalHa;
  haCard.appendChild(haSecret.row);
  panel.appendChild(haCard);

  // ---- Group 5: Calendar & To-do ----
  if (!isGuest) {
    panel.appendChild(makeSubpageHeading(ut('usersSectionCalendarTodo', 'Calendar & To-do')));
    const calTodoCard = document.createElement('div');
    calTodoCard.className = 'card';

    let syncPrivCalTodoVisibility = () => {};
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
        syncPrivCalTodoVisibility();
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
        syncPrivCalTodoVisibility();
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
      syncPrivCalTodoVisibility();
      saveLive();
    });
    const privCalTodoRow = settingsControlRow(
      privCalTodoLabel,
      ut(
        'usersKeepCalendarTodoPrivateHint',
        "Only show this user's personal calendar and to-do list while their profile is active. Unassigned calendars and lists stay visible to everyone.",
      ),
      privCalTodoSw.el,
    ).row;
    syncPrivCalTodoVisibility = () => {
      privCalTodoRow.hidden = !(draft.calendar || draft.todoList || draft.privateCalendarTodo);
    };
    syncPrivCalTodoVisibility();
    calTodoCard.appendChild(privCalTodoRow);
    panel.appendChild(calTodoCard);
  }

  // ---- Group 6: Music Assistant ----
  const showMaSection = !!(
    status?.maConfigured ||
    (Array.isArray(maUsersCache) && maUsersCache.length > 0) ||
    draft.musicAssistantUserId ||
    (!isGuest && draft.playlist) ||
    existing?.hasMaToken
  );
  const maHeading = makeSubpageHeading(ut('usersSectionMusicAssistant', 'Music Assistant'));
  maHeading.hidden = !showMaSection;
  panel.appendChild(maHeading);
  const maCard = document.createElement('div');
  maCard.className = 'card';
  maCard.hidden = !showMaSection;

  let playlistRowEl = null;
  if (!isGuest) {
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

    playlistRowEl = settingsControlRow(
      ut('usersFieldPlaylist', 'Personal playlist'),
      ut(
        'usersFieldPlaylistHint',
        'Played in Music Assistant when asking "play my playlist" by voice.',
      ),
      playlistWrap,
    ).row;
    maCard.appendChild(playlistRowEl);
  }

  let maUserRowEl = null;
  let useManualMaRowEl = null;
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
    noneOpt.textContent = ut('usersNotLinked', 'Not linked');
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
      if (!isGuest && nameInput && !nameInput.value.trim() && draft.musicAssistantUserId) {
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
        "Use this user's own Music Assistant library and history. A personal token is created automatically when the main token has admin access.",
      ),
      maSelect,
    ).row;
    const beforeNode = playlistRowEl || useManualMaRowEl || null;
    if (beforeNode) maCard.insertBefore(maUserRowEl, beforeNode);
    else maCard.prepend(maUserRowEl);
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
  let useManualMa = !!(existing?.hasMaToken && !draft.musicAssistantUserId);
  const useManualMaLabel = ut('usersUseManualMaToken', 'Use manual access token');
  const useManualMaSw = switchControl(useManualMa, useManualMaLabel, (inp) => {
    useManualMa = inp.checked;
    maSecret.row.hidden = !useManualMa;
    if (!useManualMa) {
      maSecret.input.value = '';
      if (existing?.hasMaToken && isEdit) {
        saveLive({ clearMaToken: true });
      }
    }
  });
  useManualMaRowEl = settingsControlRow(
    useManualMaLabel,
    ut(
      'usersUseManualMaTokenHint',
      'Paste a token manually if the main Music Assistant token does not have admin access to create one automatically.',
    ),
    useManualMaSw.el,
  ).row;
  maCard.appendChild(useManualMaRowEl);
  maSecret.row.hidden = !useManualMa;
  maCard.appendChild(maSecret.row);
  panel.appendChild(maCard);

  // ---- Group 7: Ground Control (Placed AFTER Music Assistant) ----
  const showGcSection = !isGuest && !!(status?.gcConfigured || gcPeople.length > 0 || draft.groundControlId);
  const gcHeading = makeSubpageHeading(ut('usersSectionGroundControl', 'Ground Control'));
  gcHeading.hidden = !showGcSection;
  panel.appendChild(gcHeading);
  const gcCard = document.createElement('div');
  gcCard.className = 'card';
  gcCard.hidden = !showGcSection;

  if (!isGuest) {
    const gcSelect = document.createElement('select');
    gcSelect.className = 'field users-row-control';
    gcSelectEl = gcSelect;
    const noneGcOpt = document.createElement('option');
    noneGcOpt.value = '';
    noneGcOpt.textContent = ut('usersNotLinked', 'Not linked');
    noneGcOpt.selected = !draft.groundControlId;
    gcSelect.appendChild(noneGcOpt);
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
    gcCard.appendChild(gcRowBuilt.row);
  }
  panel.appendChild(gcCard);

  // ---- Destructive Card (Existing users only, when another admin remains) ----
  if (!isGuest && existing && !existing.isSoleAdmin) {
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

/* ---- Second-level Role Add / Edit Settings Subpage ---- */

function defaultHouseholdRolePermissions() {
  return {
    admin: false,
    switchProfiles: true,
    unlockLockdown: true,
    dashboards: true,
    haKioskMode: 'default',
    otherDashboards: true,
    media: true,
    musicLibrary: true,
    musicAssistantWeb: true,
    librarySource: 'default',
    librarySpeaker: 'default',
    libraryHidden: null,
    nowPlayingSpeaker: 'default',
    alarmsTimers: true,
    alarmsManage: true,
    calendarTodo: true,
    calendarEdit: 'default',
    calendarDelete: 'default',
    todoEdit: 'default',
    todoDelete: 'default',
    cameras: true,
    intercom: true,
    apps: true,
    allowedApps: null,
    pluginViews: true,
    allowedPluginViews: null,
    controls: true,
    gestures: true,
    glanceActions: true,
  };
}

function normalizeRoleOverride(val) {
  if (val === 'allow' || val === true) return 'allow';
  if (val === 'block' || val === false) return 'block';
  return 'default';
}

function normalizeHaKioskOverride(val) {
  if (val === 'enabled' || val === true) return 'enabled';
  if (val === 'disabled' || val === false) return 'disabled';
  return 'default';
}

function buildRoleSubpagePanel(existing) {
  const isEdit = !!existing;
  const isAdminRole = existing?.id === 'admin';
  const isGuestRole = existing?.id === 'guest';
  const subKey = roleSubpageKey(existing);
  const pageTitle = existing ? roleLabel(existing) : ut('usersAddRole', 'Add role');
  SUBPAGE_ICONS[subKey] = isAdminRole ? ROLE_ICON_SHIELD : ROLE_ICON_BADGE;

  const panel = document.createElement('div');
  panel.className = 'subpage users-subpage';
  panel.dataset.subpage = subKey;
  panel.dataset.title = pageTitle;

  const base = defaultHouseholdRolePermissions();
  const src = existing?.permissions || {};
  const legacyGesturesGlance = typeof src.gesturesGlance === 'boolean' ? src.gesturesGlance : undefined;
  const perms = {
    ...base,
    ...src,
    haKioskMode: normalizeHaKioskOverride(src.haKioskMode),
    otherDashboards: src.otherDashboards !== undefined ? !!src.otherDashboards : base.otherDashboards,
    musicLibrary: src.musicLibrary !== undefined ? !!src.musicLibrary : base.musicLibrary,
    librarySource: normalizeRoleOverride(src.librarySource),
    librarySpeaker: normalizeRoleOverride(src.librarySpeaker),
    libraryHidden: typeof src.libraryHidden === 'string' && src.libraryHidden && src.libraryHidden !== 'default'
      ? src.libraryHidden
      : null,
    nowPlayingSpeaker: normalizeRoleOverride(src.nowPlayingSpeaker),
    calendarEdit: normalizeRoleOverride(src.calendarEdit),
    calendarDelete: normalizeRoleOverride(src.calendarDelete),
    todoEdit: normalizeRoleOverride(src.todoEdit),
    todoDelete: normalizeRoleOverride(src.todoDelete),
    allowedApps: Array.isArray(src.allowedApps)
      ? src.allowedApps.filter((p) => typeof p === 'string' && p.trim()).map((p) => p.trim())
      : null,
    pluginViews: src.pluginViews !== undefined ? !!src.pluginViews : base.pluginViews,
    allowedPluginViews: Array.isArray(src.allowedPluginViews)
      ? src.allowedPluginViews.filter((p) => typeof p === 'string' && p.trim() && p.includes('/')).map((p) => p.trim())
      : null,
    gestures: src.gestures !== undefined
      ? !!src.gestures
      : (legacyGesturesGlance !== undefined ? legacyGesturesGlance : base.gestures),
    glanceActions: src.glanceActions !== undefined
      ? !!src.glanceActions
      : (legacyGesturesGlance !== undefined ? legacyGesturesGlance : base.glanceActions),
  };
  if (isAdminRole) perms.admin = true;
  if (isGuestRole) perms.admin = false;
  let nonAdminSnapshot = perms.admin ? defaultHouseholdRolePermissions() : { ...perms };

  let saving = false;
  let lastSavedName = existing ? (isAdminRole ? 'Admin' : isGuestRole ? 'Guest' : (existing.name || '')) : '';
  let nameTimer = null;
  let liveChain = Promise.resolve();
  const saveButtons = [];
  const cancelButtons = [];
  let nameInput = null;
  let nameFieldErr = null;
  const syncers = [];

  const runSync = () => {
    syncers.forEach((fn) => fn());
  };

  const buildPayloadPermissions = () => {
    const adminOn = isAdminRole || !!perms.admin;
    if (adminOn) return { admin: true };
    return {
      admin: false,
      switchProfiles: !!perms.switchProfiles,
      unlockLockdown: !!perms.unlockLockdown,
      dashboards: !!perms.dashboards,
      haKioskMode: perms.haKioskMode,
      otherDashboards: !!perms.otherDashboards,
      media: !!perms.media,
      musicLibrary: !!perms.musicLibrary,
      musicAssistantWeb: !!perms.musicAssistantWeb,
      librarySource: perms.librarySource,
      librarySpeaker: perms.librarySpeaker,
      libraryHidden: perms.libraryHidden,
      nowPlayingSpeaker: perms.nowPlayingSpeaker,
      alarmsTimers: !!perms.alarmsTimers,
      alarmsManage: !!perms.alarmsManage,
      calendarTodo: !!perms.calendarTodo,
      calendarEdit: perms.calendarEdit,
      calendarDelete: perms.calendarDelete,
      todoEdit: perms.todoEdit,
      todoDelete: perms.todoDelete,
      cameras: !!perms.cameras,
      intercom: !!perms.intercom,
      apps: !!perms.apps,
      allowedApps: Array.isArray(perms.allowedApps) ? perms.allowedApps : null,
      pluginViews: !!perms.pluginViews,
      allowedPluginViews: Array.isArray(perms.allowedPluginViews) ? perms.allowedPluginViews : null,
      controls: !!perms.controls,
      gestures: !!perms.gestures,
      glanceActions: !!perms.glanceActions,
    };
  };

  const saveLive = () => {
    if (!isEdit || isAdminRole) return Promise.resolve(false);
    liveChain = liveChain.then(async () => {
      let effectiveName = lastSavedName;
      if (isGuestRole) {
        effectiveName = 'Guest';
      } else {
        const typed = (nameInput?.value ?? '').trim();
        if (!typed) {
          nameFieldErr?.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: false });
          return false;
        }
        nameFieldErr?.clear();
        lastSavedName = typed;
        effectiveName = typed;
      }

      const r = await cmd(
        'usersSaveRole',
        { id: existing.id, name: effectiveName, permissions: buildPayloadPermissions() },
        { timeoutMs: 12000 },
      ).catch((e) => ({ ok: false, error: String(e) }));
      if (!r?.ok) {
        showToast({
          title: ut('usersTitle', 'Users & Roles'),
          message: String(r?.error || ut('commonSaveFailed', 'Save failed')),
          kind: 'error',
        });
        return false;
      }
      if (!isGuestRole) {
        panel.dataset.title = effectiveName;
      }
      if (r.data && Array.isArray(r.data.roles)) {
        status = r.data;
        draw();
      } else {
        refreshNavigationText();
      }
      return true;
    });
    return liveChain;
  };

  const scheduleNameSave = (immediate = false) => {
    if (!isEdit || isAdminRole || isGuestRole) return;
    clearTimeout(nameTimer);
    if (immediate) {
      saveLive();
      return;
    }
    nameTimer = setTimeout(() => {
      if (panel.isConnected) saveLive();
    }, 450);
  };

  const submitCreate = async () => {
    if (saving || isEdit) return;
    const trimmed = (nameInput?.value || '').trim();
    nameFieldErr?.clear();
    if (!trimmed) {
      nameFieldErr?.show(ut('usersErrorNameRequired', 'Enter a name.'), { scroll: true });
      return;
    }
    saving = true;
    saveButtons.forEach((b) => { b.disabled = true; });
    cancelButtons.forEach((b) => { b.disabled = true; });

    const r = await cmd(
      'usersSaveRole',
      { name: trimmed, permissions: buildPayloadPermissions() },
      { timeoutMs: 12000 },
    ).catch((e) => ({ ok: false, error: String(e) }));
    saving = false;
    if (!r?.ok) {
      showToast({
        title: ut('usersTitle', 'Users & Roles'),
        message: String(r?.error || ut('commonSaveFailed', 'Save failed')),
        kind: 'error',
      });
      saveButtons.forEach((b) => { b.disabled = false; });
      cancelButtons.forEach((b) => { b.disabled = false; });
      return;
    }
    if (r.data && Array.isArray(r.data.roles)) {
      status = r.data;
    } else {
      await load();
    }
    setCurrentPath('users');
    showTab('users');
    draw({ forceSubpages: true });
  };

  const makeSwitchRow = ({ key, title, desc }) => {
    const sw = switchControl(false, title, (inp) => {
      if (key === 'admin') {
        if (inp.checked) {
          if (!perms.admin) nonAdminSnapshot = { ...perms };
          perms.admin = true;
        } else {
          Object.assign(perms, nonAdminSnapshot, { admin: false });
        }
      } else {
        perms[key] = inp.checked;
        if (!perms.admin) nonAdminSnapshot = { ...perms };
      }
      runSync();
      saveLive();
    });
    const row = cameraListRow(title, desc, [sw.el], {
      onClick: () => {
        if (sw.input.disabled) return;
        sw.input.checked = !sw.input.checked;
        sw.input.dispatchEvent(new Event('change'));
      },
    });
    syncers.push(() => {
      sw.input.checked = !!perms[key];
      sw.input.disabled = saving;
    });
    return row;
  };

  const makeSelectRow = ({ key, title, desc, options, normalize }) => {
    const sel = document.createElement('select');
    sel.className = 'field users-row-control';
    options.forEach(([val, label]) => {
      const opt = document.createElement('option');
      opt.value = val;
      opt.textContent = label;
      opt.selected = perms[key] === val;
      sel.appendChild(opt);
    });
    sel.addEventListener('change', () => {
      perms[key] = normalize(sel.value);
      if (!perms.admin) nonAdminSnapshot = { ...perms };
      saveLive();
    });
    const built = settingsControlRow(title, desc, sel);
    syncers.push(() => {
      sel.value = perms[key];
      sel.disabled = saving;
    });
    return built.row;
  };

  const overrideOptions = () => [
    ['default', ut('usersOverrideKioskSetting', 'Use kiosk setting')],
    ['allow', ut('usersOverrideAllow', 'Allow')],
    ['block', ut('usersOverrideBlock', 'Not allowed')],
  ];

  const haKioskOptions = () => [
    ['default', ut('usersOverrideKioskSetting', 'Use kiosk setting')],
    ['enabled', ut('usersOverrideEnabled', 'Enabled')],
    ['disabled', ut('usersOverrideDisabled', 'Disabled')],
  ];

  const makeLibraryHiddenRow = () => {
    const summaryText = () => {
      if (perms.libraryHidden == null) {
        return ut('usersOverrideKioskSetting', 'Use kiosk setting');
      }
      return libraryHiddenText(decodeLibraryHidden(perms.libraryHidden));
    };
    const kioskHiddenJson = () =>
      (state.settings || []).find((s) => s.key === 'library.hidden')?.value || '{}';

    const box = choiceBox(summaryText(), async () => {
      if (saving) return;
      const seed = decodeLibraryHidden(perms.libraryHidden ?? kioskHiddenJson());
      const picked = await openLibraryHiddenPicker(
        ut('usersPermLibraryHiddenTitle', 'Show lists and folders'),
        seed,
        {
          resetLabel: perms.libraryHidden != null
            ? ut('usersOverrideKioskSetting', 'Use kiosk setting')
            : null,
        },
      );
      if (!picked) return;
      perms.libraryHidden = picked === 'default' ? null : encodeLibraryHidden(picked);
      if (!perms.admin) nonAdminSnapshot = { ...perms };
      box.setText(summaryText());
      saveLive();
    });
    box.el.classList.add('users-row-control');
    const built = settingsControlRow(
      ut('usersPermLibraryHiddenTitle', 'Show lists and folders'),
      ut('usersPermLibraryHiddenDesc', 'Choose which lists and Browse folders appear in Music Library for this role.'),
      box.el,
    );
    syncers.push(() => {
      box.setText(summaryText());
      box.el.disabled = saving;
    });
    return built.row;
  };

  // ---- Section 1: Role ----
  panel.appendChild(makeSubpageHeading(ut('usersSectionRole', 'Role')));
  const roleCard = document.createElement('div');
  roleCard.className = 'card';

  nameInput = document.createElement('input');
  nameInput.type = 'text';
  nameInput.className = 'field users-row-control';
  nameInput.maxLength = 50;
  nameInput.value = existing ? roleLabel(existing) : '';
  nameInput.disabled = isAdminRole || isGuestRole;
  nameInput.addEventListener('input', () => {
    if (nameInput.value.trim()) nameFieldErr?.clear();
    scheduleNameSave(false);
  });
  nameInput.addEventListener('blur', () => scheduleNameSave(true));
  nameInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      e.preventDefault();
      if (isEdit) scheduleNameSave(true);
      else submitCreate();
    }
  });
  const nameHint = isAdminRole
    ? ut('usersRoleBuiltInAdminHint', 'Built-in administrator role')
    : isGuestRole
      ? ut('usersRoleBuiltInGuestHint', 'Built-in visitor role')
      : ut('usersRoleAutoSaveHint', 'Shown under each user assigned to this role.');
  const nameRowBuilt = settingsControlRow(ut('usersFieldRoleName', 'Role name'), nameHint, nameInput);
  roleCard.appendChild(nameRowBuilt.row);
  nameFieldErr = attachFieldError(nameRowBuilt.row, nameInput, { insideCard: true });

  if (isAdminRole) {
    const noteRow = document.createElement('div');
    noteRow.className = 'row';
    const noteDesc = document.createElement('div');
    noteDesc.className = 'desc';
    noteDesc.style.lineHeight = '1.5';
    noteDesc.textContent = ut(
      'usersAdminRoleFixedNote',
      'The built-in Admin role always has full access so you cannot lock yourself out of Settings.',
    );
    noteRow.appendChild(noteDesc);
    roleCard.appendChild(noteRow);
  }
  panel.appendChild(roleCard);

  // Built-in Admin role always has full access and shows no permission settings.
  if (!isAdminRole) {
    // ---- Section 2: General & Security ----
    panel.appendChild(makeSubpageHeading(ut('usersSectionGeneralSecurity', 'General & Security')));
    const genCard = document.createElement('div');
    genCard.className = 'card';
    const adminRow = !isGuestRole
      ? makeSwitchRow({
          key: 'admin',
          title: ut('usersPermAdminTitle', 'Administrative access'),
          desc: ut('usersPermAdminDesc', 'Open Settings, edit Native Dashboards and unlock Kiosk Mode.'),
        })
      : null;
    const genRestRows = [
      makeSwitchRow({
        key: 'switchProfiles',
        title: ut('usersPermSwitchProfilesTitle', 'Switch profiles'),
        desc: ut('usersPermSwitchProfilesDesc', 'Open the profile switcher and switch to another allowed user on this kiosk.'),
      }),
      makeSwitchRow({
        key: 'unlockLockdown',
        title: ut('usersPermLockdownTitle', 'Disable Lockdown Mode'),
        desc: ut('usersPermLockdownDesc', "Allow turning Lockdown Mode off with this role's PIN or profile."),
      }),
      makeSwitchRow({
        key: 'controls',
        title: ut('usersPermControlsTitle', 'Quick controls'),
        desc: ut('usersPermControlsDesc', 'Start the screensaver, toggle Hold Mode or Battery Saver, turn on Lockdown Mode and switch the theme.'),
      }),
      makeSwitchRow({
        key: 'gestures',
        title: ut('usersPermGesturesTitle', 'Gestures'),
        desc: ut('usersPermGesturesDesc', 'Run touch, clap and camera finger gestures.'),
      }),
      makeSwitchRow({
        key: 'glanceActions',
        title: ut('usersPermGlanceTitle', 'At a Glance actions'),
        desc: ut('usersPermGlanceDesc', "Run tap actions on entities in the screensaver's At a Glance row."),
      }),
    ];
    panel.appendChild(genCard);

    // Host holding all non-admin feature sections so turning Administrative
    // access ON hides them cleanly.
    const nonAdminHost = document.createElement('div');
    panel.appendChild(nonAdminHost);

    // ---- Section 3: Dashboards ----
    const dashHeading = makeSubpageHeading(ut('usersSectionDashboards', 'Dashboards'));
    const dashCard = document.createElement('div');
    dashCard.className = 'card';
    const dashMasterRow = makeSwitchRow({
      key: 'dashboards',
      title: ut('usersPermDashboardsTitle', 'Dashboards'),
      desc: ut('usersPermDashboardsDesc', 'View dashboards and return to the home dashboard.'),
    });
    const dashDepRows = [
      makeSelectRow({
        key: 'haKioskMode',
        title: ut('usersPermHaKioskTitle', 'Home Assistant Kiosk Mode'),
        desc: ut('usersPermHaKioskDesc', 'Hide the Home Assistant header and sidebar for this role, or follow the kiosk setting.'),
        options: haKioskOptions(),
        normalize: normalizeHaKioskOverride,
      }),
      makeSwitchRow({
        key: 'otherDashboards',
        title: ut('usersPermOtherDashboardsTitle', 'Access other dashboards'),
        desc: ut('usersPermOtherDashboardsDesc', "Navigate to dashboards other than this user's personal dashboard."),
      }),
    ];
    nonAdminHost.append(dashHeading, dashCard);

    // ---- Section 4: Media & Music ----
    const mediaHeading = makeSubpageHeading(ut('usersSectionMedia', 'Media & Music'));
    const mediaCard = document.createElement('div');
    mediaCard.className = 'card';
    const mediaMasterRow = makeSwitchRow({
      key: 'media',
      title: ut('usersPermMediaTitle', 'Media & Music'),
      desc: ut('usersPermMediaDesc', 'Open Now Playing and control media playback.'),
    });
    const musicLibRow = makeSwitchRow({
      key: 'musicLibrary',
      title: ut('usersPermMusicLibraryTitle', 'Music Library'),
      desc: ut('usersPermMusicLibraryDesc', 'Open the Music Library view.'),
    });
    const musicLibDepRows = [
      makeSelectRow({
        key: 'librarySource',
        title: ut('usersPermLibrarySourceTitle', 'Change music source'),
        desc: ut('usersPermLibrarySourceDesc', 'Allow switching between Music Assistant and other music sources in Music Library.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
      makeSelectRow({
        key: 'librarySpeaker',
        title: ut('usersPermLibrarySpeakerTitle', 'Change speaker in Music Library'),
        desc: ut('usersPermLibrarySpeakerDesc', 'Allow choosing which speaker Music Library plays on.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
      makeLibraryHiddenRow(),
    ];
    const maWebRow = makeSwitchRow({
      key: 'musicAssistantWeb',
      title: ut('usersPermMaWebTitle', 'Music Assistant'),
      desc: ut('usersPermMaWebDesc', 'Open the Music Assistant web interface.'),
    });
    const nowPlayingSpeakerRow = makeSelectRow({
      key: 'nowPlayingSpeaker',
      title: ut('usersPermNowPlayingSpeakerTitle', 'Change speaker and group on Now Playing'),
      desc: ut('usersPermNowPlayingSpeakerDesc', 'Allow changing the active speaker or speaker group from Now Playing.'),
      options: overrideOptions(),
      normalize: normalizeRoleOverride,
    });
    nonAdminHost.append(mediaHeading, mediaCard);

    // ---- Section 5: Calendar & To-do ----
    const calHeading = makeSubpageHeading(ut('usersSectionCalendarTodo', 'Calendar & To-do'));
    const calCard = document.createElement('div');
    calCard.className = 'card';
    const calMasterRow = makeSwitchRow({
      key: 'calendarTodo',
      title: ut('usersPermCalendarTodoTitle', 'Calendar & To-do'),
      desc: ut('usersPermCalendarTodoDesc', 'Open the Calendar and To-do views.'),
    });
    const calDepRows = [
      makeSelectRow({
        key: 'calendarEdit',
        title: ut('usersPermCalendarEditTitle', 'Add and edit calendar events'),
        desc: ut('usersPermCalendarEditDesc', 'Allow creating and editing events in the Calendar view.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
      makeSelectRow({
        key: 'calendarDelete',
        title: ut('usersPermCalendarDeleteTitle', 'Delete calendar events'),
        desc: ut('usersPermCalendarDeleteDesc', 'Allow deleting events in the Calendar view.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
      makeSelectRow({
        key: 'todoEdit',
        title: ut('usersPermTodoEditTitle', 'Add and edit to-do items'),
        desc: ut('usersPermTodoEditDesc', 'Allow adding and editing items in the To-do view.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
      makeSelectRow({
        key: 'todoDelete',
        title: ut('usersPermTodoDeleteTitle', 'Delete to-do items'),
        desc: ut('usersPermTodoDeleteDesc', 'Allow deleting items in the To-do view.'),
        options: overrideOptions(),
        normalize: normalizeRoleOverride,
      }),
    ];
    nonAdminHost.append(calHeading, calCard);

    // ---- Section 6: Alarms & Timers ----
    const alarmsHeading = makeSubpageHeading(ut('usersSectionAlarmsTimers', 'Alarms & Timers'));
    const alarmsCard = document.createElement('div');
    alarmsCard.className = 'card';
    const alarmsMasterRow = makeSwitchRow({
      key: 'alarmsTimers',
      title: ut('usersPermAlarmsTimersTitle', 'Alarms & Timers'),
      desc: ut('usersPermAlarmsTimersDesc', 'Open the Alarms and Timers views, run timers and stop or snooze ringing alerts.'),
    });
    const alarmsManageRow = makeSwitchRow({
      key: 'alarmsManage',
      title: ut('usersPermAlarmsManageTitle', 'Create, edit and delete alarms'),
      desc: ut('usersPermAlarmsManageDesc', 'Add, edit, toggle and delete alarms.'),
    });
    nonAdminHost.append(alarmsHeading, alarmsCard);

    // ---- Section 7: Cameras, Intercom & Apps ----
    const extraHeading = makeSubpageHeading(ut('usersSectionCamerasIntercomApps', 'Cameras, Intercom & Apps'));
    const extraCard = document.createElement('div');
    extraCard.className = 'card';
    const camerasRow = makeSwitchRow({
      key: 'cameras',
      title: ut('usersPermCamerasTitle', 'Camera Streams'),
      desc: ut('usersPermCamerasDesc', 'Open camera stream views.'),
    });
    const intercomRow = makeSwitchRow({
      key: 'intercom',
      title: ut('usersPermIntercomTitle', 'Intercom'),
      desc: ut('usersPermIntercomDesc', 'Place room-to-room intercom calls.'),
    });
    const appsMasterRow = makeSwitchRow({
      key: 'apps',
      title: ut('usersPermAppsTitle', 'App Launcher'),
      desc: ut('usersPermAppsDesc', 'Launch allowed Android apps.'),
    });
    const getConfiguredLauncherApps = () => {
      try {
        const enabled = (state.settings || []).find((o) => o.key === 'launcher.enabled')?.value === true;
        if (!enabled) return [];
        const raw = (state.settings || []).find((o) => o.key === 'launcher.apps')?.value || '[]';
        const parsed = JSON.parse(raw);
        return Array.isArray(parsed)
          ? parsed.filter((a) => a && typeof a.package === 'string' && a.package.trim())
          : [];
      } catch (_) {
        return [];
      }
    };
    const buildAllowedAppsRows = () => {
      const configured = getConfiguredLauncherApps();
      const allowAll = !Array.isArray(perms.allowedApps);
      const allTitle = ut('usersPermAllAppsTitle', 'Allow all launcher apps');
      const allSw = switchControl(allowAll, allTitle, (inp) => {
        if (inp.checked) {
          perms.allowedApps = null;
        } else {
          perms.allowedApps = configured.map((a) => a.package.trim());
        }
        nonAdminSnapshot = { ...perms };
        runSync();
        saveLive();
      });
      const out = [
        settingsControlRow(
          allTitle,
          ut('usersPermAllAppsDesc', 'Allow opening every app configured in Settings > App Launcher.'),
          allSw.el,
        ).row,
      ];
      if (!allowAll) {
        if (!configured.length) {
          const noteRow = document.createElement('div');
          noteRow.className = 'row';
          noteRow.style.cssText = 'font-size:13.5px;color:var(--muted);';
          noteRow.textContent = ut('usersPermAppsEmptyHint', 'Add apps in Settings > App Launcher first.');
          out.push(noteRow);
        } else {
          const allowedSet = new Set(perms.allowedApps);
          configured.forEach((app) => {
            const pkg = app.package.trim();
            const label = app.label || pkg;
            const sw = switchControl(allowedSet.has(pkg), label, (inp) => {
              const next = new Set(perms.allowedApps || []);
              if (inp.checked) next.add(pkg);
              else next.delete(pkg);
              perms.allowedApps = [
                ...configured.map((a) => a.package.trim()).filter((p) => next.has(p)),
                ...(perms.allowedApps || []).filter((p) => !configured.some((a) => a.package.trim() === p) && next.has(p)),
              ];
              nonAdminSnapshot = { ...perms };
              saveLive();
            });
            out.push(settingsControlRow(label, pkg, sw.el).row);
          });
        }
      }
      return out;
    };
    const pluginViewsMasterRow = makeSwitchRow({
      key: 'pluginViews',
      title: ut('usersPermPluginViewsTitle', 'Plugin views'),
      desc: ut('usersPermPluginViewsDesc', 'Open allowed full-screen plugin views.'),
    });
    let installedPluginViews = [];
    cmd('getPluginViews').then((r) => {
      installedPluginViews = r?.ok && Array.isArray(r.data)
        ? r.data.filter((v) => v && typeof v.id === 'string' && v.id.trim())
        : [];
      runSync();
    }).catch(() => {});
    const buildAllowedPluginViewsRows = () => {
      const configured = installedPluginViews;
      const allowAll = !Array.isArray(perms.allowedPluginViews);
      const allTitle = ut('usersPermAllPluginViewsTitle', 'Allow all plugin views');
      const allSw = switchControl(allowAll, allTitle, (inp) => {
        if (inp.checked) {
          perms.allowedPluginViews = null;
        } else {
          perms.allowedPluginViews = configured.map((v) => v.id.trim());
        }
        nonAdminSnapshot = { ...perms };
        runSync();
        saveLive();
      });
      const out = [
        settingsControlRow(
          allTitle,
          ut('usersPermAllPluginViewsDesc', 'Allow opening every view provided by installed plugins.'),
          allSw.el,
        ).row,
      ];
      if (!allowAll) {
        if (!configured.length) {
          const noteRow = document.createElement('div');
          noteRow.className = 'row';
          noteRow.style.cssText = 'font-size:13.5px;color:var(--muted);';
          noteRow.textContent = ut(
            'usersPermPluginViewsEmptyHint',
            'Install a plugin with views in Settings > Plugin Manager first.',
          );
          out.push(noteRow);
        } else {
          const allowedSet = new Set(perms.allowedPluginViews);
          configured.forEach((view) => {
            const id = view.id.trim();
            const label = view.title || view.label || id;
            const sub = view.pluginName || id;
            const sw = switchControl(allowedSet.has(id), label, (inp) => {
              const next = new Set(perms.allowedPluginViews || []);
              if (inp.checked) next.add(id);
              else next.delete(id);
              perms.allowedPluginViews = [
                ...configured.map((v) => v.id.trim()).filter((vid) => next.has(vid)),
                ...(perms.allowedPluginViews || []).filter(
                  (vid) => !configured.some((v) => v.id.trim() === vid) && next.has(vid),
                ),
              ];
              nonAdminSnapshot = { ...perms };
              saveLive();
            });
            out.push(settingsControlRow(label, sub, sw.el).row);
          });
        }
      }
      return out;
    };
    nonAdminHost.append(extraHeading, extraCard);

    syncers.push(() => {
      const adminOn = !!perms.admin;
      genCard.replaceChildren(
        ...(adminRow ? [adminRow] : []),
        ...(!adminOn ? genRestRows : []),
      );
      nonAdminHost.classList.toggle('hidden', adminOn);
      dashCard.replaceChildren(
        dashMasterRow,
        ...(perms.dashboards ? dashDepRows : []),
      );
      mediaCard.replaceChildren(
        mediaMasterRow,
        ...(perms.media
          ? [
              musicLibRow,
              ...(perms.musicLibrary ? musicLibDepRows : []),
              maWebRow,
              nowPlayingSpeakerRow,
            ]
          : []),
      );
      calCard.replaceChildren(
        calMasterRow,
        ...(perms.calendarTodo ? calDepRows : []),
      );
      alarmsCard.replaceChildren(
        alarmsMasterRow,
        ...(perms.alarmsTimers ? [alarmsManageRow] : []),
      );
      extraCard.replaceChildren(
        camerasRow,
        intercomRow,
        appsMasterRow,
        ...(perms.apps ? buildAllowedAppsRows() : []),
        pluginViewsMasterRow,
        ...(perms.pluginViews ? buildAllowedPluginViewsRows() : []),
      );
    });
  }

  // ---- Destructive Card (Existing removable roles only) ----
  if (existing?.removable) {
    const dangerCard = document.createElement('div');
    dangerCard.className = 'card';
    dangerCard.style.marginTop = '16px';
    const label = roleLabel(existing);
    const removeRow = cameraListRow(
      ut('usersRemoveRoleRow', 'Remove {name}', { name: label }),
      ut('usersRemoveRoleRowHint', 'Delete this role and move any assigned users to Guest.'),
      [],
      {
        onClick: async () => {
          if (saving) return;
          const confirmed = await confirmDestructive({
            title: ut('usersDeleteTitle', 'Remove {name}?', { name: label }),
            message: ut('usersDeleteRoleBody', 'Users assigned to {name} will move to the Guest role.', { name: label }),
            confirmLabel: ut('commonRemove', 'Remove'),
          });
          if (!confirmed) return;
          saving = true;
          const ok = await exec('usersDeleteRole', { id: existing.id });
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

  // ---- Bottom Action Bar (New roles only; existing roles auto-save live) ----
  if (!isEdit) {
    const bottomBar = document.createElement('div');
    bottomBar.style.cssText = 'display:flex;justify-content:flex-end;padding:16px 0 8px;';
    const actions = document.createElement('div');
    actions.className = 'users-profile-actions';
    const cancelBtn = button(ut('commonCancel', 'Cancel'), 'btn-text', () => {
      if (!saving) showTab('users');
    });
    const saveBtn = button(ut('usersCreateRole', 'Create role'), 'btn-primary', submitCreate);
    cancelButtons.push(cancelBtn);
    saveButtons.push(saveBtn);
    actions.append(cancelBtn, saveBtn);
    bottomBar.appendChild(actions);
    panel.appendChild(bottomBar);
  }

  runSync();
  return panel;
}

function openRoleSubpage(existing) {
  const tab = document.getElementById('tab-users');
  if (!tab) return;
  const subKey = roleSubpageKey(existing);
  tab.querySelectorAll(`:scope > .subpage.users-subpage[data-subpage="${CSS.escape(subKey)}"]`).forEach((n) => n.remove());
  tab.appendChild(buildRoleSubpagePanel(existing));
  showTab(`users/${subKey}`);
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
      ut('usersAllUsersHint', 'Make every configured user available on this kiosk.'),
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
  if (!user.isSoleAdmin) {
    actions.appendChild(cameraAction(t('commonRemove'), () => confirmDeleteUser(user), false, 'delete'));
  } else {
    actions.appendChild(chevronSpan());
  }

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
    onClick: () => openRoleSubpage(role),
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
  const roles = status?.roles || [];
  const validKeys = new Set([
    USER_ADD_SUBPAGE,
    ROLE_ADD_SUBPAGE,
    ...(status?.guest ? [status.guest.id] : []),
    ...users.map((u) => u.id),
    ...roles.map((r) => roleSubpageKey(r)),
  ]);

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
  if (status?.guest) {
    if (status.guest.id === openKey) {
      openPanel.dataset.title = userLabel(status.guest);
    } else {
      tab.appendChild(buildUserSubpagePanel(status.guest));
    }
  }

  if (openKey !== ROLE_ADD_SUBPAGE) {
    tab.appendChild(buildRoleSubpagePanel(null));
  }
  roles.forEach((r) => {
    const rKey = roleSubpageKey(r);
    if (rKey === openKey) {
      openPanel.dataset.title = roleLabel(r);
      return;
    }
    tab.appendChild(buildRoleSubpagePanel(r));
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

function buildActiveUserRow() {
  if (!status || isHeadless() || !status.multiUserConfigured) return null;
  const allUsers = [...(status.users || []), status.guest].filter(Boolean);
  const active = allUsers.find((u) => u.id === status.activeUserId) || status.guest;
  if (!active) return null;
  const activeRole = (status.roles || []).find((r) => r.id === status.activeRoleId);
  const actions = [];
  if ((status.selectableIds || []).length > 1) {
    // The label on a wide screen, an icon button on a phone.
    const label = ut('usersSwitchUser', 'Switch user');
    const wide = button(label, 'btn-ghost user-switch-label', openSwitchModal);
    wide.style.width = 'auto';
    const narrow = button('', 'icon-btn user-switch-icon', openSwitchModal);
    narrow.innerHTML = ICON_SWITCH_USER;
    narrow.title = label;
    narrow.setAttribute('aria-label', label);
    actions.push(wide, narrow);
  }
  const activeRow = cameraListRow(
    userLabel(active),
    `${ut('usersActiveNow', 'Active on this kiosk')} · ${roleLabel(activeRole)}`,
    actions,
  );
  activeRow.classList.add('calendar-row');
  activeRow.querySelector('.camera-row-main').prepend(avatarDisc(active));
  return activeRow;
}

export function paintOverviewActiveUser() {
  const card = document.getElementById('overviewActiveUserCard');
  if (!card) return;
  if (isHeadless() || !status?.multiUserConfigured) {
    card.classList.add('hidden');
    card.replaceChildren();
    return;
  }
  const row = buildActiveUserRow();
  if (!row) {
    card.classList.add('hidden');
    card.replaceChildren();
    return;
  }
  card.replaceChildren(row);
  card.classList.remove('hidden');
}

let overviewUsersWatching = false;
export async function refreshOverviewActiveUser() {
  await load();
  paintOverviewActiveUser();
}

export async function initOverviewActiveUser() {
  if (!overviewUsersWatching) {
    overviewUsersWatching = true;
    watchUpdates(
      ['users'],
      refreshOverviewActiveUser,
      { visible: () => !document.hidden && !!document.querySelector('#tab-dashboard.active') },
    );
  }
  await refreshOverviewActiveUser();
}

function draw({ forceSubpages = false } = {}) {
  paintOverviewActiveUser();
  const tab = document.getElementById('tab-users');
  if (!tab || !status) return;
  lastDrawnStatusJson = JSON.stringify(status);

  tab.querySelectorAll(':scope > .users-custom, :scope > .users-custom-host').forEach((n) => n.remove());
  // With no setting of its own on the page, as on a device without a screen,
  // the settings renderer left its "Nothing here." card.
  if (!tab.querySelector(':scope > .card [data-key]')) {
    tab.querySelectorAll(':scope > .card').forEach((n) => n.remove());
  }

  const topNodes = [];
  const allUsers = [...(status.users || []), status.guest].filter(Boolean);

  // 1. Active User Card
  const activeRow = buildActiveUserRow();
  if (activeRow) {
    const activeCard = document.createElement('div');
    activeCard.className = 'card users-custom';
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
    const guestRow = cameraListRow(
      userLabel(status.guest),
      ut('usersGuestSubtitle', 'Default profile for visitors and when the kiosk is idle'),
      [chevronSpan()],
      { onClick: () => openUserSubpage(status.guest) },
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
      'Create users from Home Assistant people and link matching Music Assistant and Ground Control accounts.',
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
    [chevronSpan()],
    { icon: 'add', onClick: () => openRoleSubpage(null) },
  );
  const addRoleIcon = addRoleRow.querySelector('.camera-row-icon');
  if (addRoleIcon) addRoleIcon.style.color = 'var(--primary)';
  rolesCard.appendChild(addRoleRow);
  topNodes.push(rolesCard);

  // 4. Profile Switching on This Kiosk Section
  // A device without a screen has no users.show_in_drawer row and only has
  // the Voice Match rows while Voice Match is on. With neither, the card is
  // built here: Voice Match answers the allowed users on those devices too.
  let thisKioskCard = tab.querySelector(
    '[data-key="users.show_in_drawer"], [data-key="users.voice_switch"]',
  )?.closest('.card');
  if (!thisKioskCard && isHeadless() && status.multiUserConfigured) {
    thisKioskCard = document.createElement('div');
    thisKioskCard.className = 'card users-custom';
    topNodes.push(
      makeHeading(ut('usersSectionThisKiosk', 'Profile Switching on This Kiosk')),
      thisKioskCard,
    );
  }

  putTop(tab, topNodes);

  const thisKioskHeading = thisKioskCard?.previousElementSibling;
  if (thisKioskCard) {
    if (!status.multiUserConfigured) {
      thisKioskCard.style.display = 'none';
      if (thisKioskHeading?.classList.contains('card-title')) {
        thisKioskHeading.style.display = 'none';
      }
      thisKioskCard.querySelectorAll('.users-kiosk-row').forEach((n) => n.remove());
    } else {
      thisKioskCard.style.display = '';
      if (thisKioskHeading?.classList.contains('card-title')) {
        thisKioskHeading.style.display = '';
        thisKioskHeading.textContent = ut('usersSectionThisKiosk', 'Profile Switching on This Kiosk');
      }
      const syncPinRows = () => {
        const anyPin = !!status?.anyPinSwitchUser;
        ['users.vision_switch_pin', 'users.voice_switch_pin'].forEach((k) => {
          const r = thisKioskCard.querySelector(`[data-key="${k}"]`);
          if (r) r.hidden = !anyPin;
        });
      };
      syncPinRows();
      if (!thisKioskCard.dataset.pinWatcher) {
        thisKioskCard.dataset.pinWatcher = '1';
        document.addEventListener('ks-settings', () => {
          if (thisKioskCard.isConnected) setTimeout(syncPinRows, 0);
        });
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

export async function openGuestRolePermissions() {
  if (!status) await load();
  showTab('users');
  draw();
  const guestRole = (status?.roles || []).find((r) => r.id === 'guest');
  if (guestRole) openRoleSubpage(guestRole);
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
