import { deviceText, setupText, setupImportError, themeLabel, messageLanguage, setLanguagePreference, t } from './localization.js';
import { WIZ_OPTIONAL, wizard } from './app.js';
import { $, THEME_ICONS, api, cmd, saveToken, showView, state } from './core.js';
import { readOnlyRow } from './device.js';
import { applyHeadless, isHeadless } from './headless.js';
import { adbHint, permissionSpecs } from './permissions.js';
import { askImportOptions } from './pickers.js';
import { dashboardPicker, loadDashboards } from './dashboard_picker.js';
import { createHaClientCertSection } from './ha_client_cert.js';

export function wizFail(title, hint) {
  const err = new Error(title);
  err.hint = hint;
  return err;
}

export function showImportPending(language) {
  if (language !== undefined) setLanguagePreference(language);
  if (document.getElementById('importPending')) return;
  const ov = document.createElement('div');
  ov.id = 'importPending';
  ov.style.cssText = 'position:fixed; inset:0; background:var(--bg);'
    + 'z-index:1200; display:grid; place-items:center; padding:24px; text-align:center';
  ov.innerHTML = '<div style="max-width:440px">'
    + '<h2 style="font-size:21px; font-weight:700; margin-bottom:10px"></h2>'
    + '<div class="import-pending-help" style="font-size:14px; line-height:1.6; color:var(--muted)"></div></div>';
  const paint = () => {
    ov.querySelector('h2').textContent = t('setupFinishOnDevice');
    ov.querySelector('.import-pending-help').textContent = t('setupFinishOnDeviceHelp');
  };
  paint();
  document.body.appendChild(ov);
  const poll = setInterval(async () => {
    try {
      const setup = await (await fetch('api/setup/status')).json();
      if (setup.language !== undefined) setLanguagePreference(setup.language);
      paint();
      if (!setup.setupNeeded) { clearInterval(poll); location.reload(); }
    } catch (_) { /* device may be busy applying */ }
  }, 2000);
}

export function wizConnectFail(error) {
  if (error === 'client certificate required') {
    return wizFail(t('setupClientCertRequired'),
      t('setupClientCertRequiredHelp'));
  }
  if (error === 'client certificate expired') {
    return wizFail(t('setupClientCertExpired'),
      t('setupClientCertExpiredHelp'));
  }
  if (error === 'client certificate rejected') {
    return wizFail(t('setupClientCertRejected'),
      t('setupClientCertRejectedHelp'));
  }
  if (error.includes('invalid token')) {
    return wizFail(t('setupInvalidToken'),
      t('setupInvalidTokenHelp'));
  }
  if (error.startsWith('unreachable')) {
    return wizFail(t('setupUnreachable'),
      t('setupUnreachableHelp'));
  }
  if (error.startsWith('HTTP')) {
    return wizFail(t('setupUnexpectedResponse', { error }),
      t('setupUnexpectedResponseHelp'));
  }
  return wizFail(t('setupCannotConnect'), error);
}

export function wizardShowError(e) {
  const box = $('#wizardError');
  box.innerHTML =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="9"/><path d="M12 8v4m0 4h.01"/></svg>' +
    '<span><b></b><span class="hint"></span></span>';
  box.querySelector('b').textContent = e.message || String(e);
  box.querySelector('.hint').textContent = e.hint || '';
}

export function wizardApplyTheme(theme) {
  document.documentElement.dataset.theme = theme;
  const btn = $('#wizardThemeBtn');
  btn.innerHTML = THEME_ICONS[theme];
  btn.title = themeLabel(theme);
  btn.setAttribute('aria-label', btn.title);
}

export function wizardShow() {
  wizardApplyTheme('light');
  showView('wizard');
  wizardRender();
}

$('#wizardThemeBtn').addEventListener('click', () => {
  const next =
    document.documentElement.dataset.theme === 'light' ? 'dark' : 'light';
  localStorage.setItem('ks_theme', next);
  wizardApplyTheme(next);
});

export function wizardRender() {
  const s = wizard.steps[wizard.i];
  const rail = $('#wizardStepsRail');
  rail.innerHTML = '';
  wizard.steps.forEach((step, n) => {
    const row = document.createElement('div');
    const done = n < wizard.i;
    row.className = 'wizard-step' +
      (n === wizard.i ? ' now' : '') + (done ? ' done' : '');
    const disc = document.createElement('span');
    disc.className = 'stepdisc';
    disc.textContent = done ? '\u2713' : String(n + 1);
    const text = document.createElement('span');
    text.className = 'nav-text';
    text.innerHTML = '<span class="nav-title"></span><span class="nav-sub"></span>';
    text.querySelector('.nav-title').textContent = step.railTitle;
    text.querySelector('.nav-sub').textContent = step.railSub;
    row.append(disc, text);
    rail.appendChild(row);
  });
  const brand = $('#wizardBrandTitle');
  brand.textContent = '';
  t('setupTitle').split('\n').forEach((line, n) => {
    if (n > 0) brand.appendChild(document.createElement('br'));
    brand.appendChild(document.createTextNode(line));
  });
  $('#wizardError').textContent = '';
  const nav = $('.wizard-nav');
  if (nav) {
    let counter = document.getElementById('wizardStepCount');
    if (!counter) {
      counter = document.createElement('span');
      counter.id = 'wizardStepCount';
      counter.style.cssText = 'margin-right:auto; color:var(--muted); font-size:13px;';
      nav.prepend(counter);
    }
    counter.textContent = t('setupStepProgress', {
      current: wizard.i + 1,
      total: wizard.steps.length,
    });
  }
  $('#wizardBack').textContent = t('commonBack');
  $('#wizardBack').classList.toggle('hidden', wizard.i === 0);
  const nextLabel = typeof s.nextLabel === 'function' ? s.nextLabel() : s.nextLabel;
  $('#wizardNext').textContent = nextLabel || t('commonNext');
  $('#wizardNext').disabled = typeof s.canNext === 'function' ? !s.canNext() : false;
  $('#wizardTitle').textContent = s.title;
  $('#wizardLead').textContent = s.lead;
  const body = $('#wizardBody');
  body.innerHTML = '';
  s.body(body);
}

export function wizardHeading(body, text) {
  const h = document.createElement('h2');
  h.className = 'card-title';
  h.textContent = text;
  body.appendChild(h);
  return h;
}

export function wizardCard(body, rows = false) {
  const card = document.createElement('div');
  card.className = rows ? 'card rows' : 'card';
  body.appendChild(card);
  return card;
}

export function wizardField(body, id, type, placeholder) {
  const f = document.createElement('input');
  f.className = 'field'; f.id = id; f.type = type;
  f.placeholder = placeholder; f.autocomplete = 'off';
  body.appendChild(f);
  return f;
}

export function wizardHint(body, text) {
  const hint = document.createElement('div');
  hint.style.cssText = 'display:flex; gap:10px; align-items:flex-start; '
    + 'color:var(--muted); font-size:13px; font-weight:600; '
    + 'line-height:1.5; padding:0 6px 14px;';
  hint.innerHTML = '<svg viewBox="0 0 24 24" width="18" height="18" '
    + 'fill="none" stroke="currentColor" stroke-width="2" '
    + 'stroke-linecap="round" style="flex:none; margin-top:1px" '
    + 'aria-hidden="true"><circle cx="12" cy="12" r="9"/>'
    + '<path d="M12 8h.01M12 12v4"/></svg>';
  const hintText = document.createElement('span');
  hintText.textContent = text;
  hint.appendChild(hintText);
  body.appendChild(hint);
  return hint;
}

export function wizardToggleRow(label, desc, on, locked, onClick) {
  const row = readOnlyRow(label, desc, '');
  row.querySelector('span').remove();
  const lbl = document.createElement('label');
  lbl.className = 'switch';
  const input = document.createElement('input');
  input.type = 'checkbox';
  input.checked = on;
  input.disabled = !!locked;
  if (!locked) input.addEventListener('change', onClick);
  const slider = document.createElement('span');
  slider.className = 'slider';
  lbl.append(input, slider);
  row.appendChild(lbl);
  return row;
}

export function wizardRestoreCard(b) {
  const card = wizardCard(b, true);
  const row = readOnlyRow(t('setupRestore'),
    setupText("Import a configuration exported from Kiosk Satellite and skip the rest of this wizard."), '');
  row.querySelector('span').remove();
  const file = document.createElement('input');
  file.type = 'file';
  file.accept = '.json,application/json';
  file.hidden = true;
  const btn = document.createElement('button');
  btn.className = 'btn-ghost';
  btn.textContent = t('commonImport');
  btn.style.cssText = 'flex-shrink:0;';
  btn.addEventListener('click', () => file.click());
  file.addEventListener('change', () => wizardRestore(file, btn));
  row.append(btn, file);
  card.appendChild(row);
}

export async function wizardRestore(file, btn) {
  const f = file.files && file.files[0];
  file.value = '';
  if (!f) return;
  let config;
  try {
    config = JSON.parse(await f.text());
  } catch (_) {
    wizardShowError(wizFail(setupText("Not a backup file"), setupText("That file is not valid JSON.")));
    return;
  }
  if (!config || config.kind !== 'kiosk-satellite-config') {
    wizardShowError(wizFail(setupText("Not a backup file"),
      setupText("Export a configuration from the Settings tab of a set-up Kiosk Satellite.")));
    return;
  }
  if (config.settings) {
    delete config.settings['remote.password'];
    delete config.settings['remote.enabled'];
  }
  const opts = await askImportOptions(
    config.settings && config.settings['device.name'],
    Array.isArray(config.nativeDashboards) ? config.nativeDashboards.length : 0);
  if (!opts) return;
  btn.disabled = true;
  btn.textContent = setupText("Importing…");
  try {
    if (!state.token || wizard.needPassword) {
      const password = $('#wzPassword') ? $('#wzPassword').value : '';
      if (password.length < 4) {
        throw wizFail(setupText("Set the admin password first"),
          setupText("Type an admin password above (at least 4 characters), then import the backup."));
      }
      const res = await fetch('api/setup/password', { method: 'POST', body: JSON.stringify({ password }) });
      const out = await res.json();
      if (!res.ok) throw wizFail(setupText("Could not set the password"), out.error || '');
      saveToken(out.token);
    }
    const res = await api(
      `/api/config/import?adoptIdentity=${opts.adopt ? 1 : 0}&importLocalStorage=${opts.local ? 1 : 0}&importDashboards=${opts.dashboards ? 1 : 0}`,
      { method: 'POST', body: JSON.stringify(config) });
    const out = await res.json();
    if (!res.ok) throw wizFail(setupText("Import failed"), out.error ? setupImportError(out.error) : setupText("The file could not be applied."));
    if (out.data && out.data.pendingSetup) {
      showImportPending();
      return;
    }
    location.reload();
  } catch (e) {
    wizardShowError(e);
    btn.disabled = false;
    btn.textContent = t('commonImport');
  }
}

/* ---- Step 3: Home Assistant Users ---- */

const wizPictures = new Map();

function wizParseRgb(rgb) {
  const parts = String(rgb || '72,130,132').split(',').map((n) => parseInt(n.trim(), 10));
  if (parts.length === 3 && parts.every((n) => Number.isFinite(n))) return parts;
  return [72, 130, 132];
}

function wizPersonPicture(person) {
  if (!wizPictures.has(person)) {
    wizPictures.set(
      person,
      cmd('usersPersonPicture', { person }, { timeoutMs: 12000 })
        .then((r) => (r?.ok && r.data?.data ? `data:${r.data.type || 'image/jpeg'};base64,${r.data.data}` : null))
        .catch(() => null),
    );
  }
  return wizPictures.get(person);
}

function wizPersonAvatar(person) {
  const disc = document.createElement('span');
  const [r, g, b] = wizParseRgb(person.color);
  const dim = (c) => Math.round(c * 0.82);
  disc.className = 'calendar-avatar';
  disc.setAttribute('aria-hidden', 'true');
  disc.style.cssText = `box-sizing:border-box; width:38px; height:38px; font-size:14px; flex:none; `
    + `border:2px solid rgb(${r},${g},${b}); padding:1.5px; background-clip:content-box; `
    + `background-color:rgb(${dim(r)},${dim(g)},${dim(b)});`;
  const name = `${person.name || person.entity || ''}`.trim();
  disc.textContent = name ? [...name][0].toUpperCase() : '?';
  if (person.entity && person.picture) {
    wizPersonPicture(person.entity).then((src) => {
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

function wizPreferredAdmins(list) {
  if (!Array.isArray(list) || !list.length) return new Set();
  const tokenOwners = list.filter((p) => p.isTokenOwner).map((p) => p.entity);
  if (tokenOwners.length) return new Set(tokenOwners);
  const haAdmins = list.filter((p) => p.isHaAdmin).map((p) => p.entity);
  if (haAdmins.length) return new Set(haAdmins);
  if (list.length === 1) return new Set([list[0].entity]);
  return new Set();
}

function wizSyncDefaultProfile() {
  if (wizard.defaultProfile === 'guest') return;
  const sel = wizard.selectedPersons || {};
  const selectedKeys = Object.keys(sel);
  if (!selectedKeys.length) {
    wizard.defaultProfile = 'u_admin';
    return;
  }
  if (sel[wizard.defaultProfile]) return;
  const list = wizard.haPersons || [];
  const tokenAdmin = list.find((p) => p.isTokenOwner && sel[p.entity] === 'admin')?.entity;
  const firstAdmin = selectedKeys.find((k) => sel[k] === 'admin');
  wizard.defaultProfile = tokenAdmin || firstAdmin || selectedKeys[0];
}

async function wizardLoadHaPersons() {
  wizard.personsLoaded = false;
  const r = await cmd('usersHaPersons', {}).catch(() => null);
  wizard.personsLoaded = true;
  const list = Array.isArray(r?.data?.persons) ? r.data.persons : [];
  wizard.haPersons = list.filter((p) => p && typeof p.entity === 'string' && p.entity.trim());
  wizard.selectedPersons = wizard.selectedPersons || {};
  const valid = new Set(wizard.haPersons.map((p) => p.entity));
  for (const k of Object.keys(wizard.selectedPersons)) {
    if (!valid.has(k)) delete wizard.selectedPersons[k];
  }
  wizSyncDefaultProfile();
  if (wizard.steps[wizard.i]?.id === 'users') wizardRender();
}

function wizTogglePerson(entity) {
  wizard.selectedPersons = wizard.selectedPersons || {};
  if (wizard.selectedPersons[entity]) {
    delete wizard.selectedPersons[entity];
    wizSyncDefaultProfile();
  } else {
    const preferred = wizPreferredAdmins(wizard.haPersons || []);
    const role = preferred.has(entity) ? 'admin' : 'household';
    const hadAdmin = Object.values(wizard.selectedPersons).includes('admin');
    wizard.selectedPersons[entity] = role;
    if (role === 'admin' && (!hadAdmin || wizard.defaultProfile === 'u_admin')) {
      wizard.defaultProfile = entity;
    } else {
      wizSyncDefaultProfile();
    }
  }
  wizardRender();
}

function wizTogglePersonRole(entity) {
  const current = wizard.selectedPersons?.[entity];
  if (!current) return;
  const next = current === 'admin' ? 'household' : 'admin';
  wizard.selectedPersons[entity] = next;
  if (next === 'admin' && wizard.defaultProfile !== 'guest'
      && wizard.selectedPersons[wizard.defaultProfile] !== 'admin') {
    wizard.defaultProfile = entity;
  }
  wizardRender();
}

function wizToggleSelectAllPersons() {
  wizard.selectedPersons = wizard.selectedPersons || {};
  const list = wizard.haPersons || [];
  const allSelected = list.length > 0 && list.every((p) => !!wizard.selectedPersons[p.entity]);
  if (allSelected) {
    wizard.selectedPersons = {};
    wizard.defaultProfile = 'u_admin';
  } else {
    const preferred = wizPreferredAdmins(list);
    list.forEach((p) => {
      if (!wizard.selectedPersons[p.entity]) {
        wizard.selectedPersons[p.entity] = preferred.has(p.entity) ? 'admin' : 'household';
      }
    });
    if (wizard.defaultProfile !== 'guest') {
      wizard.defaultProfile = 'u_admin';
      wizSyncDefaultProfile();
    }
  }
  wizardRender();
}

/* ---- Step 5: Voice Satellite ---- */

const WIZ_ENGINES = [
  ['ks_wake', 'KS-Wake'], ['vswakeword', 'vsWakeWord'], ['microwakeword', 'microWakeWord'], ['openwakeword', 'openWakeWord'],
];

async function wizardLoadVoice() {
  const pipelines = await cmd('voicePipelines', {}).catch(() => null);
  wizard.voiceLoaded = true;
  wizard.pipelines = pipelines?.ok ? pipelines.data?.pipelines || [] : [];
  wizard.preferredPipeline = pipelines?.ok ? pipelines.data?.preferred || null : null;
  await wizardLoadWakeWords();
}

async function wizardLoadWakeWords() {
  const r = await cmd('voiceWakeWordChoices', { engine: wizard.engine }).catch(() => null);
  wizard.wakeWords = r?.ok && Array.isArray(r.data) ? r.data : [];
  if (!wizard.wakeWords.some((w) => w.id === wizard.wakeWord)) wizard.wakeWord = wizard.wakeWords[0]?.id || '';
  wizardRender();
}

function wizardSelectField(card, title, desc, options, value, onChange) {
  const label = document.createElement('label');
  label.className = 'form-field';
  if (card.childElementCount) label.style.marginTop = '18px';
  const name = document.createElement('span');
  name.textContent = title;
  const select = document.createElement('select');
  select.className = 'field';
  select.style.marginBottom = '0';
  for (const [v, text] of options) {
    const option = document.createElement('option');
    option.value = v;
    option.textContent = text;
    select.appendChild(option);
  }
  select.value = value;
  select.addEventListener('change', () => onChange(select.value));
  label.append(name, select);
  if (desc) {
    const help = document.createElement('div');
    help.className = 'desc';
    help.style.marginTop = '8px';
    help.textContent = desc;
    card.append(label, help);
  } else {
    card.append(label);
  }
}

function wizardVoiceBasics(b) {
  const card = wizardCard(b);
  if (!wizard.voiceLoaded) {
    const wait = document.createElement('div');
    wait.style.cssText = 'padding:24px; text-align:center; color:var(--muted)';
    wait.textContent = '…';
    card.appendChild(wait);
    return;
  }
  const preferred = setupText('Preferred');
  wizardSelectField(card, setupText('Assistant'), setupText('The Assist pipeline that answers the wake word.'),
    [['preferred', wizard.preferredPipeline ? `${preferred} (${wizard.preferredPipeline})` : preferred],
      ...wizard.pipelines.map((name) => [name, name])],
    wizard.pipeline, (v) => { wizard.pipeline = v; });
  wizardSelectField(card, setupText('Wake word engine'), setupText('The engine that listens for the wake word.'),
    WIZ_ENGINES, wizard.engine, (v) => {
      wizard.engine = v;
      wizardLoadWakeWords();
    });
  wizardSelectField(card, setupText('Wake word'), setupText('The word that starts a voice command.'),
    wizard.wakeWords.map((w) => [w.id, w.phrase]), wizard.wakeWord, (v) => { wizard.wakeWord = v; });
}

function wizardLanguageRow(body) {
  const card = wizardCard(body);
  const label = document.createElement('label');
  label.className = 'form-field';
  const title = document.createElement('span');
  title.textContent = t('settingUiLanguageTitle');
  const select = document.createElement('select');
  select.id = 'wzLanguage';
  select.className = 'field';
  select.style.marginBottom = '0';
  for (const language of wizard.languages || []) {
    const option = document.createElement('option');
    option.value = language.value;
    option.textContent = language.label;
    select.appendChild(option);
  }
  select.value = messageLanguage();
  label.append(title, select);
  const help = document.createElement('div');
  help.className = 'desc';
  help.style.marginTop = '8px';
  help.textContent = t('settingUiLanguageDescription');
  card.append(label, help);
  select.addEventListener('change', async () => {
    const previous = messageLanguage();
    select.disabled = true;
    const next = $('#wizardNext');
    const wasDisabled = next.disabled;
    next.disabled = true;
    try {
      const res = await fetch('api/setup/language', {
        method: 'POST', headers: {'Content-Type':'application/json',
          ...(state.token ? {Authorization: 'Bearer ' + state.token} : {})},
        body: JSON.stringify({language: select.value}),
      });
      if (!res.ok) throw new Error(t('commonSaveFailed'));
      const result = await res.json();
      const drafts = ['wzDeviceName', 'wzPassword'].map(id => [id, document.getElementById(id)?.value]);
      setLanguagePreference(result.language);
      wizard.steps = wizardSteps();
      wizardRender();
      for (const [id, value] of drafts) {
        if (value !== undefined && document.getElementById(id)) document.getElementById(id).value = value;
      }
      wizardApplyTheme(document.documentElement.dataset.theme || 'light');
      $('#wzLanguage')?.focus({preventScroll:true});
    } catch (_) {
      select.value = previous;
      wizardShowError(new Error(t('commonSaveFailed')));
    } finally {
      select.disabled = false;
      next.disabled = wasDisabled;
    }
  });
}

function wizardHeadlessGrants(b) {
  const lead = document.createElement('div');
  lead.style.cssText = 'color:var(--muted); font-size:13px; line-height:1.5; padding:0 6px 14px;';
  lead.textContent = setupText('This device has no screen, so Android cannot ask for these on it. Give each one over adb, then finish here.');
  b.appendChild(lead);
  const list = wizardCard(b, true);
  const spans = {};
  const descs = {};
  const wantedKeys = wizard.voice
    ? ['microphone', 'batteryUnrestricted', 'hardwareButtons']
    : ['batteryUnrestricted', 'hardwareButtons'];
  const specs = permissionSpecs((k) => k !== 'btproxy.enabled' && k !== 'location.enabled', () => 'native', true)
    .filter((spec) => wantedKeys.includes(spec.key));
  for (const spec of specs) {
    const row = readOnlyRow(deviceText(spec.name), deviceText(adbHint(spec)), '\u2026');
    row.querySelector('.desc').style.userSelect = 'all';
    spans[spec.key] = row.querySelector('span');
    descs[spec.key] = [spec, row.querySelector('.desc')];
    list.appendChild(row);
  }
  const refresh = async () => {
    const p = {};
    try { Object.assign(p, (await cmd('getSystemPermissions')).data || {}); } catch (_) {}
    try {
      const b = (await cmd('getHardwareButtons')).data;
      p.hardwareButtons = b?.listening === true;
      p.hardwareButtonsOn = b?.switchedOn === true;
    } catch (_) {}
    for (const [spec, desc] of Object.values(descs)) desc.textContent = deviceText(adbHint(spec, p));
    for (const [key, span] of Object.entries(spans)) {
      const ok = p[key] === true;
      span.textContent = ok ? setupText('Granted') : setupText('Not granted');
      span.style.cssText = 'white-space:nowrap; color:' + (ok ? 'var(--ok)' : 'var(--error)');
    }
  };
  refresh();
  const timer = setInterval(() => {
    if (!list.isConnected) { clearInterval(timer); return; }
    refresh();
  }, 3000);
}

export function wizardSteps() {
  const steps = [];
  steps.push({
    id: 'welcome',
    railTitle: t('setupWelcome'), railSub: t('setupRemoteHeading'),
    title: t('remoteWelcomeTitle'),
    lead: wizard.needPassword
      ? t('remoteWelcomePassword')
      : t('remoteWelcomeReady'),
    body: (b) => {
      wizardLanguageRow(b);
      const dev = wizardCard(b);
      const nameField = wizardField(dev, 'wzDeviceName', 'text', t('settingDeviceNameTitle'));
      nameField.value = wizard.deviceName || '';
      const note = document.createElement('div');
      note.style.cssText = 'color:var(--muted); font-size:12.5px; line-height:1.5; margin-top:-4px';
      note.textContent = t('setupDeviceNameHelp');
      dev.appendChild(note);
      wizardHeading(b, t('setupRemoteHeading'));
      wizardField(wizardCard(b), 'wzPassword', 'password', wizard.needPassword
        ? t('remoteInitialPassword')
        : t('remoteNewPassword'));
      wizardHeading(b, t('setupRestoreHeading'));
      wizardRestoreCard(b);
    },
    next: async () => {
      const password = $('#wzPassword').value;
      const deviceName = $('#wzDeviceName').value.trim();
      wizard.deviceName = deviceName;
      if (!wizard.needPassword && !password) {
        await api('/api/settings', { method: 'PATCH',
          body: JSON.stringify({ 'device.name': deviceName }) });
        return;
      }
      if (password.length < 4) throw wizFail(t('setupPasswordShort'), t('setupPasswordMinimum'));
      const body = JSON.stringify({ password, deviceName });
      const res = wizard.needPassword
        ? await fetch('api/setup/password', { method: 'POST', body })
        : await api('/api/setup/password', { method: 'POST', body });
      const out = await res.json();
      if (!res.ok) {
        if (res.status === 403) {
          setTimeout(() => location.reload(), 2500);
          throw wizFail(setupText("A password is already set"),
            setupText("Log in with the password set on the tablet to continue here. Reloading…"));
        }
        throw wizFail(setupText("Could not set the password"), out.error || '');
      }
      saveToken(out.token);
    },
  });

  steps.push({
    id: 'connect',
    railTitle: t('setupConnect'), railSub: t('setupConnectSummary'),
    title: t('setupConnectHeading'),
    lead: t('setupConnectLead'),
    nextLabel: t('setupValidateContinue'),
    body: (b) => {
      const card = wizardCard(b);
      const urlField = wizardField(card, 'wzUrl', 'url', 'https://homeassistant.local:8123');
      if (wizard.haUrlDraft) urlField.value = wizard.haUrlDraft;
      urlField.addEventListener('input', () => { wizard.haUrlDraft = urlField.value; });
      const tokenField = wizardField(card, 'wzToken', 'password', t('settingHaTokenTitle'));
      tokenField.style.marginBottom = '0';
      if (wizard.haTokenDraft) tokenField.value = wizard.haTokenDraft;
      tokenField.addEventListener('input', () => { wizard.haTokenDraft = tokenField.value; });
      const help = document.createElement('div');
      help.className = 'desc';
      help.style.marginTop = '8px';
      help.textContent = t('setupTokenHelp');
      card.appendChild(help);
      const certSection = createHaClientCertSection({
        isSetup: true,
        getUrl: () => urlField.value,
      });
      if (wizard.forceShowClientCert) certSection.revealForError();
      urlField.addEventListener('input', () => certSection.updateUrl());
      wizard._certSection = certSection;
      b.appendChild(certSection.el);
    },
    next: async () => {
      const url = $('#wzUrl').value.trim(), token = $('#wzToken').value.trim();
      wizard.haUrlDraft = url;
      wizard.haTokenDraft = token;
      if (!url) throw wizFail(t('setupEnterBaseUrl'),
        t('setupBaseUrlHelp'));
      if (!token) throw wizFail(t('setupEnterToken'),
        t('setupEnterTokenHelp'));
      const patch = await api('/api/settings', { method: 'PATCH',
        body: JSON.stringify({ 'ha.url': url, 'ha.token': token }) });
      const pout = await patch.json();
      if ((pout.rejected || []).includes('ha.url')) {
        throw wizFail(t('setupInvalidBaseUrl'),
          t('baseUrlPath'));
      }
      const check = await (await api('/api/commands/haCheckConnection', { method: 'POST', body: '{}' })).json();
      if (!check.ok) {
        if (String(check.error || '').startsWith('client certificate ')) {
          wizard.forceShowClientCert = true;
          wizard._certSection?.revealForError();
        }
        throw wizConnectFail(check.error || '');
      }
      wizard.base = url.replace(/\/$/, '');
      const personsPromise = wizardLoadHaPersons();
      if (isHeadless()) {
        await personsPromise;
        return;
      }
      try {
        const wu = new URL(url);
        if (wu.protocol === 'http:'
          && wu.hostname !== 'localhost' && wu.hostname !== '127.0.0.1') {
          await api('/api/settings', { method: 'PATCH',
            body: JSON.stringify({ 'browser.secure_proxy': true }) });
        }
      } catch (_) {}
      const [dashboards] = await Promise.all([loadDashboards(), personsPromise]);
      const first = dashboards?.[0];
      wizard.dashboardPath ??= first
        ? (first.views.length ? `${first.path}/${first.views[0].route}` : first.path)
        : null;
    },
  });

  steps.push({
    id: 'users',
    railTitle: t('setupUsers'), railSub: t('setupUsersSummary'),
    title: t('setupUsersHeading'),
    lead: t('setupUsersLead'),
    nextLabel: () => Object.keys(wizard.selectedPersons || {}).length === 0
      ? t('commonSkip')
      : t('commonNext'),
    canNext: () => {
      const sel = wizard.selectedPersons || {};
      const keys = Object.keys(sel);
      return keys.length === 0 || Object.values(sel).includes('admin');
    },
    body: (b) => {
      if (wizard.personsLoaded === undefined) {
        wizardLoadHaPersons();
      }
      if (!wizard.personsLoaded) {
        const card = wizardCard(b);
        const wait = document.createElement('div');
        wait.style.cssText = 'padding:24px; text-align:center; color:var(--muted)';
        wait.textContent = '…';
        card.appendChild(wait);
        return;
      }
      const list = wizard.haPersons || [];
      if (!list.length) {
        const card = wizardCard(b, true);
        const row = readOnlyRow(t('setupUsersNone'), '', '');
        row.querySelector('span')?.remove();
        card.appendChild(row);
        return;
      }
      wizard.selectedPersons = wizard.selectedPersons || {};
      const selectedKeys = Object.keys(wizard.selectedPersons);
      const allSelected = list.every((p) => !!wizard.selectedPersons[p.entity]);

      const headRow = document.createElement('div');
      headRow.style.cssText = 'display:flex; align-items:center; justify-content:space-between; margin:6px 20px 10px;';
      const h = document.createElement('h2');
      h.className = 'card-title';
      h.style.margin = '0';
      h.textContent = t('setupUsersHaPeople');
      const allBtn = document.createElement('button');
      allBtn.type = 'button';
      allBtn.className = 'btn-text';
      allBtn.style.cssText = 'padding:4px 8px; font-size:13px;';
      allBtn.textContent = allSelected ? t('commonClearAll') : t('commonSelectAll');
      allBtn.addEventListener('click', wizToggleSelectAllPersons);
      headRow.append(h, allBtn);
      b.appendChild(headRow);

      const card = wizardCard(b, true);
      for (const person of list) {
        const role = wizard.selectedPersons[person.entity];
        const checked = !!role;
        const isAdmin = role === 'admin';
        const sub = checked && person.maMatched
          ? `${person.entity} · Music Assistant`
          : person.entity;
        const row = readOnlyRow(person.name || person.entity, sub, '');
        row.querySelector('span')?.remove();
        row.style.cursor = 'pointer';

        const leftWrap = document.createElement('div');
        leftWrap.style.cssText = 'display:flex; align-items:center; gap:12px; min-width:0; flex:1;';
        const textCol = row.firstElementChild;
        leftWrap.append(wizPersonAvatar(person), textCol);
        row.prepend(leftWrap);

        const controls = document.createElement('div');
        controls.style.cssText = 'display:flex; align-items:center; gap:10px; flex-shrink:0;';

        if (checked) {
          const chip = document.createElement('button');
          chip.type = 'button';
          chip.className = 'btn-ghost';
          chip.style.cssText = 'height:30px; padding:0 12px; font-size:12px; border-radius:999px;'
            + (isAdmin ? ' border-color:var(--primary); color:var(--primary);' : '');
          chip.textContent = `${isAdmin ? t('usersRoleAdmin') : t('usersRoleHousehold')} \u25BE`;
          chip.addEventListener('click', (ev) => {
            ev.stopPropagation();
            wizTogglePersonRole(person.entity);
          });
          controls.appendChild(chip);
        }

        const sw = document.createElement('label');
        sw.className = 'switch';
        sw.addEventListener('click', (ev) => ev.stopPropagation());
        const input = document.createElement('input');
        input.type = 'checkbox';
        input.checked = checked;
        input.addEventListener('change', () => wizTogglePerson(person.entity));
        const slider = document.createElement('span');
        slider.className = 'slider';
        sw.append(input, slider);
        controls.appendChild(sw);

        row.appendChild(controls);
        row.addEventListener('click', () => wizTogglePerson(person.entity));
        card.appendChild(row);
      }

      if (!selectedKeys.length) {
        wizardHint(b, t('setupUsersSkipHint'));
      } else {
        if (!Object.values(wizard.selectedPersons).includes('admin')) {
          const warn = wizardHint(b, t('usersImportChooseAdmin'));
          warn.style.color = 'var(--error)';
          warn.style.paddingTop = '4px';
        }
        wizardHeading(b, t('setupUsersDefaultHeading'));
        const defCard = wizardCard(b);
        const options = [
          ...selectedKeys.map((entity) => {
            const person = list.find((p) => p.entity === entity);
            const roleLabel = wizard.selectedPersons[entity] === 'admin'
              ? t('usersRoleAdmin')
              : t('usersRoleHousehold');
            return [entity, `${person?.name || entity} (${roleLabel})`];
          }),
          ['guest', t('setupUsersGuestOption')],
        ];
        const currentDef = (wizard.defaultProfile === 'guest' || wizard.selectedPersons[wizard.defaultProfile])
          ? wizard.defaultProfile
          : selectedKeys[0];
        wizardSelectField(
          defCard,
          t('usersDefaultOnKiosk'),
          t('setupUsersDefaultHelp'),
          options,
          currentDef,
          (v) => { wizard.defaultProfile = v; },
        );
      }
    },
    next: async () => {
      const selected = wizard.selectedPersons || {};
      const keys = Object.keys(selected);
      if (keys.length && !Object.values(selected).includes('admin')) {
        throw wizFail(t('usersImportChooseAdmin'), '');
      }
      await cmd('usersImportHaPersons', {
        replaceSetup: true,
        entities: keys,
        roles: selected,
        defaultProfile: wizard.defaultProfile || 'u_admin',
      });
    },
  });

  if (!isHeadless()) steps.push({
    id: 'dashboard',
    railTitle: t('setupDashboard'), railSub: t('setupDashboardSummary'),
    title: setupText('Choose a dashboard'),
    lead: t('setupDashboardHelp'),
    body: (b) => {
      const card = wizardCard(b);
      card.appendChild(dashboardPicker({
        value: wizard.dashboardPath,
        native: true,
        onPick: (path) => { wizard.dashboardPath = path; },
      }));
      wizardHint(b, t('setupDashboardCompassHint'));
    },
    next: async () => {
      if (!wizard.dashboardPath) throw wizFail(setupText('Select a dashboard'),
        setupText('Choose the dashboard the kiosk will display. You can change it later in Settings.'));
    },
  });

  steps.push({
    id: 'voice',
    railTitle: 'Voice Satellite',
    railSub: isHeadless() ? t('setupVoiceHeadlessSummary') : t('setupRecommendedSummary'),
    title: 'Voice Satellite',
    lead: setupText('Turn this kiosk into a voice assistant for Home Assistant. Everything can be changed later.'),
    body: (b) => {
      const toggleRow = wizardToggleRow;
      const voice = wizardCard(b, true);
      voice.appendChild(toggleRow(setupText('Enable Voice Satellite'),
        setupText('Turns this kiosk into a voice assistant for Home Assistant through its ESPHome server.'),
        wizard.voice, false, () => { wizard.voice = !wizard.voice; wizardRender(); }));
      if (wizard.voice) {
        if (wizard.voiceLoaded === undefined) {
          wizard.voiceLoaded = false;
          wizardLoadVoice();
        }
        wizardVoiceBasics(b);
        wizardHint(b, setupText('After setup, add this kiosk in Home Assistant under Settings, Devices & services, where it shows up as discovered. If Home Assistant had it before, it asks there for the new Encryption key from the ESPHome page.'));
      }
      if (isHeadless()) return;

      wizardHeading(b, t('setupKioskDefaultsHeading'));
      const activeRec = WIZ_OPTIONAL.filter(([key]) => wizard.voice || key !== 'wake_word.background');
      const enabledCount = activeRec.filter(([key]) => wizard.rec[key]).length;
      const all = enabledCount === activeRec.length;

      const defaultsCard = wizardCard(b, true);
      defaultsCard.appendChild(toggleRow(
        setupText('Apply recommended kiosk settings'),
        setupText('Start on boot, keep screen on and optimize Home Assistant playback and background power.'),
        all,
        false,
        () => {
          const next = !all;
          activeRec.forEach(([k]) => { wizard.rec[k] = next; });
          wizardRender();
        },
      ));

      const disclose = readOnlyRow(
        t('setupCustomizeRecommended', { enabled: enabledCount, total: activeRec.length }),
        '',
        wizard.customizeOpen ? '\u25B4' : '\u25BE',
      );
      disclose.style.cursor = 'pointer';
      const titleEl = disclose.querySelector('.name');
      if (titleEl) {
        titleEl.style.color = 'var(--primary)';
        titleEl.style.fontWeight = '600';
        titleEl.style.fontSize = '13.5px';
      }
      disclose.addEventListener('click', () => {
        wizard.customizeOpen = !wizard.customizeOpen;
        wizardRender();
      });
      defaultsCard.appendChild(disclose);

      if (wizard.customizeOpen) {
        activeRec.forEach(([key, label]) => {
          defaultsCard.appendChild(toggleRow(setupText(label), '', wizard.rec[key], false, () => {
            wizard.rec[key] = !wizard.rec[key];
            wizardRender();
          }));
        });
      }
    },
    next: async () => {},
  });

  steps.push({
    id: 'permissions',
    railTitle: t('setupPermissions'), railSub: t('setupPermissionsSummary'),
    title: t('setupPermissions'),
    lead: setupText("Android asks for these on the tablet itself. Walk over and accept the prompts, then finish here."),
    nextLabel: t('commonFinish'),
    body: (b) => {
      if (isHeadless()) {
        wizardHeadlessGrants(b);
        return;
      }
      const background = wizard.voice && wizard.rec['wake_word.background'];
      const bootStart = wizard.rec['kiosk.start_on_boot'];
      const list = wizardCard(b, true);
      const statusSpans = {};
      const rowDescs = {};
      const addRow = (key, name, desc) => {
        const defaultDesc = setupText(desc);
        const row = readOnlyRow(setupText(name), defaultDesc, '\u2026');
        statusSpans[key] = row.querySelector('span');
        rowDescs[key] = { el: row.querySelector('.desc'), defaultDesc };
        list.appendChild(row);
      };
      if (wizard.voice) {
        addRow('microphone', "Microphone",
          "Voice Satellite and the intercom need microphone access");
      }
      addRow('notification', "Notifications",
        background
          ? "Allows the Kiosk Satellite Service's ongoing notification, which says what it is keeping alive and when the kiosk is listening."
          : "Allows the Kiosk Satellite Service's ongoing notification, which says what it is keeping alive.");
      addRow('batteryUnrestricted', "Unrestricted battery",
        "Allows the Kiosk Satellite Service to run in the background without being paused or killed.");
      addRow('displayOverOtherApps', "Display over other apps",
        bootStart
          ? "Lets Kiosk Satellite come back after a crash and start when your device boots."
          : "Lets Kiosk Satellite come back on screen after a crash.");
      addRow('writeSettings', "Screen brightness",
        "Allows Kiosk Satellite to set the panel's actual brightness (modify system settings).");
      addRow('deviceAdmin', "Screen control",
        "Allows Kiosk Satellite to turn the screen off on request (device admin).");

      const ADB = {
        batteryUnrestricted: ['batteryRequestable', "This device has no settings screen for it. Grant it over adb: adb shell dumpsys deviceidle whitelist +me.jxl.kiosk_satellite"],
        displayOverOtherApps: ['overlayRequestable', "This device has no settings screen for it. Grant it over adb: adb shell appops set me.jxl.kiosk_satellite SYSTEM_ALERT_WINDOW allow"],
        writeSettings: ['writeSettingsRequestable', "This device has no settings screen for it. Grant it over adb: adb shell appops set me.jxl.kiosk_satellite WRITE_SETTINGS allow"],
        deviceAdmin: ['deviceAdminRequestable', "This device has no settings screen for it. Grant it over adb: adb shell dpm set-active-admin me.jxl.kiosk_satellite/.KioskAdminReceiver"],
      };

      const refreshStatus = async () => {
        try {
          const res = await (await api('/api/commands/getSystemPermissions', { method: 'POST', body: '{}' })).json();
          const p = res.data || {};
          for (const [key, span] of Object.entries(statusSpans)) {
            const ok = !!p[key];
            const adbRule = !ok && ADB[key] && p[ADB[key][0]] === false ? ADB[key][1] : null;
            if (rowDescs[key]?.el) {
              rowDescs[key].el.textContent = adbRule ? setupText(adbRule) : rowDescs[key].defaultDesc;
            }
            span.textContent = ok
              ? setupText("Granted")
              : adbRule
                ? setupText("Not offered")
                : setupText("Not granted");
            span.style.cssText = 'white-space:nowrap; color:'
              + (ok ? 'var(--ok)' : adbRule ? 'var(--muted)' : 'var(--error)');
          }
          return p;
        } catch (_) { return null; }
      };
      refreshStatus();

      const btn = document.createElement('button');
      btn.className = 'btn-ghost';
      btn.style.cssText = 'padding:12px 24px; margin:2px 0 12px';
      btn.textContent = setupText("Grant permissions on the device");
      btn.addEventListener('click', async () => {
        btn.disabled = true;
        btn.style.opacity = '.6';
        btn.textContent = setupText("Requesting on the device…");
        const which = [
          ...(wizard.voice ? ['microphone'] : []),
          'batteryOptimizations',
          'notifications',
          'overlay',
          'writeSettings',
          'deviceAdmin',
        ];
        await api('/api/commands/requestOsPermissions', { method: 'POST',
          body: JSON.stringify({ which }) });
        btn.textContent = setupText("Permissions requested on the device");
        for (let i = 0; i < 20; i++) {
          const p = await refreshStatus();
          if (p && Object.keys(statusSpans).every((k) => !!p[k])) break;
          await new Promise((r) => setTimeout(r, 2500));
        }
      });
      b.appendChild(btn);
    },
    next: async () => {
      const chosen = isHeadless() ? {} : { ...wizard.rec };
      if (!wizard.voice) delete chosen['wake_word.background'];
      if (wizard.voice) {
        chosen['esphome.enabled'] = true;
        const phrase = wizard.wakeWords.find((w) => w.id === wizard.wakeWord)?.phrase;
        chosen['voice.wake_word_engine'] = wizard.engine;
        chosen['voice.wake_words'] = JSON.stringify([wizard.wakeWord]);
        chosen['voice.pending_selects'] = JSON.stringify(
          phrase ? { pipeline: wizard.pipeline, wake_word: phrase } : { pipeline: wizard.pipeline });
        chosen['voice.enabled'] = true;
      }
      if (!isHeadless() && wizard.dashboardPath?.startsWith('ks://dashboard/')) {
        const nativeTarget = wizard.dashboardPath.slice('ks://dashboard/'.length).replace(/^\/+|\/+$/g, '').trim();
        if (nativeTarget) {
          chosen['nav.compass_layout'] = JSON.stringify({
            center: { kind: 'native_dashboard', path: nativeTarget },
            left: [{ kind: 'menu' }],
          });
        }
      }
      await api('/api/settings', { method: 'PATCH', body: JSON.stringify(chosen) });
      const startUrl = isHeadless()
        ? `${wizard.base}/`
        : wizard.dashboardPath.startsWith('ks://dashboard/')
          ? wizard.dashboardPath
          : `${wizard.base}/${wizard.dashboardPath}`;
      await api('/api/settings', { method: 'PATCH',
        body: JSON.stringify({ 'browser.start_url': startUrl }) });
      location.reload();
    },
  });
  return steps;
}

export async function startWizard({ needPassword }) {
  wizard.needPassword = needPassword;
  $('#wizard').dataset.needPassword = needPassword ? '1' : '0';
  try {
    const setup = await (await fetch('api/setup/status')).json();
    applyHeadless(setup?.headless);
    wizard.deviceName = setup?.deviceName || '';
    wizard.languages = setup?.languages || [{value:'en', label:'English'}, {value:'es', label:'Español'}];
    setLanguagePreference(setup?.language);
  } catch (_) { wizard.deviceName = ''; }
  wizard.i = 0;
  wizard.steps = wizardSteps();
  wizardShow();
}

$('#wizardNext').addEventListener('click', async () => {
  const btn = $('#wizardNext');
  const step = wizard.steps[wizard.i];
  btn.disabled = true;
  try {
    await step.next();
    if (wizard.i < wizard.steps.length - 1) { wizard.i++; wizardRender(); }
  } catch (e) {
    wizardShowError(e);
  } finally {
    btn.disabled = false;
  }
});
$('#wizardBack').addEventListener('click', () => {
  wizard.i = Math.max(0, wizard.i - 1);
  wizardRender();
});
