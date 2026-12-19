import { orderable } from './orderable.js';
import { isHeadless } from './headless.js';
import { renderTlsSettings } from './tls.js';
import { renderDashboardList } from './native_dashboards.js';
import { localizeSetting, voiceText, esphomeError, esphomeDeviceIdentity, esphomeText, launcherText, kioskText, intercomText, intercomError, cameraText, cameraError, cameraResolutionNotice, screensaverText, deviceText, haText, screenAudioText, haConnectionError, settingsPageText, setupImportError, t } from './localization.js';
import { preserveDraft } from './drafts.js';
import { beginLiveRender, endLiveRender, watchUpdates } from './live.js';
import {
  appendAudioDeviceRows,
  micLevelRow,
  prependMasterVolumeRow,
  toggleRow,
  updateMicChannelRow,
} from './audio.js';
import { MIC_GROUP_NOTE, cameraAction, cameraIcon, exportFileName } from './cameras.js';
import { $, api, cacheSettings, cmd, depSatisfied, state, syncOffRows } from './core.js';
import { readOnlyRow, renderAnalyticsIntro, renderBatterySaverPage, renderUpdateHelper, renderUpdateSourceDocs } from './device.js';
import { adbHint, permissionSpecs } from './permissions.js';
import { renderServicePage } from './service.js';
import { renderShizukuPage } from './shizuku.js';
import { CATEGORY_TABS } from './gestures.js';
import { renderGroundControl } from './ground_control.js';
import {
  updateAdaptiveBrightnessRows,
  updateAdaptiveVolumeRows,
  updateCameraFacingsRow,
  updateCameraGrantNotice,
  updateCameraAnalysisNotice,
  updateCameraSnapshotPanel,
  updateClockNightRows,
  updateDimModeNotice,
  updateFaceRows,
  updateMotionCameraRows,
  updateNoCameraNotice,
  updateProximityRows,
  updateScreenOffAdminNotice,
  syncScreenOffAdminNotice,
} from './notices.js';
import {
  loadViewJump,
  updateAmbientDisplayNotice,
  updateAutoReloadOverlayNotice,
  updateBrightnessGrantNotices,
  updateImmichValidateRow,
  updatePlayerRow,
  updateSonosPage,
  updateMusicLibraryPage,
  updateMaValidateRow,
  updateSendspinPairingRow,
} from './panels.js';
import { applyManagedBanners, renderFleetPage } from './fleetsync.js';
import { decorateAnnouncementsPage, renderIntercomPage } from './intercom.js';
import { renderAlarmsPage } from './alarms.js';
import { renderCalendarPage } from './calendar.js';
import { refreshTodoPage, renderTodoPage } from './todo.js';
import { refreshUsersPage, renderUsersPage } from './users.js';
import { renderTimersPage } from './timers.js';
import { renderCustomPagesPage } from './custom_pages.js';
import { renderUrlFilterPage } from './url_filter.js';
import { renderPluginScreensaverEntry } from './plugins.js';
import { askImportOptions } from './pickers.js';
import { settingRow, syncGatedRows } from './rows.js';
import { applySubpageView, currentPath, setCurrentPath, showTab, subpageEntry, refreshNavigationText } from './tabs.js';
import { showScanDiagnostic, showWatchedEntities } from './views.js';
import {
  dashboardPathOfUrl,
  viewPathUrl,
  dashboardViewListRow,
  dashboardViewRow,
  loadDashboards,
  pickDashboard,
} from './dashboard_picker.js';
import { loadVsPermissions, renderVsControls } from './vs.js';
import { REALTIME_PROVIDER_SETTINGS, VS_SELECT_SETTINGS, renderNativeVs, vsMigrationNotice } from './vs_native.js';
import { mountWakeActivations } from './wake_activations.js';
import { banner, copyBox, hintRow, messageBox, showToast } from './widgets.js';

// A sound setting's row as a dropdown over the device's sounds folder,
// filled from the device's own listing so this page and the tablet always
// offer the same files: the notification chime and the intercom ring. The
// stored name stays on the list when its file has gone, marked, rather
// than silently reading as the built-in chime. Returns the refresh and
// the write, for a row that uploads into the same folder.
// The row under a sound select that puts a file from this computer into
// the folder, the remote's twin of the device's Add a sound. Same
// allowlist as notificationSoundExtensions in definitions.dart: what every
// supported Android decodes natively, no video containers. The accept list
// steers the chooser; the check here and the device's validator are what
// actually hold. The upload becomes the pick, as it does on the device.
export function attachSoundUpload(fileRow, { refresh, write }, { inline = false } = {}) {
  const SOUND_EXTENSIONS = ['mp3', 'ogg', 'oga', 'wav', 'flac', 'm4a', 'aac'];
  const addRow = inline ? document.createElement('div')
    : readOnlyRow(intercomText("Add a sound"),
      intercomText("Upload a sound file from this computer into the sounds folder."), '');
  if (inline) addRow.className = 'chime-upload';
  const upload = document.createElement('button');
  upload.className = 'btn-ghost';
  const uploadLabel = () => {
    if (inline) {
      upload.classList.add('chime-icon');
      upload.title = intercomText('Add a sound');
      upload.setAttribute('aria-label', upload.title);
      upload.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M11 16h2V8l3.5 3.5 1.42-1.42L12 4.17l-5.92 5.91 1.42 1.42L11 8v8zm-6 2v2h14v-2H5z"/></svg>';
    } else upload.textContent = intercomText("Upload");
  };
  uploadLabel();
  upload.style.cssText = 'flex-shrink:0;';
  const picker = document.createElement('input');
  picker.type = 'file'; picker.hidden = true;
  picker.accept = SOUND_EXTENSIONS.map((e) => `.${e}`).join(',');
  picker.addEventListener('change', async () => {
    const file = picker.files && picker.files[0];
    if (!file) return;
    const ext = (file.name.match(/\.([^.]+)$/) || [, ''])[1].toLowerCase();
    if (!SOUND_EXTENSIONS.includes(ext)) {
      picker.value = '';
      alert(intercomText("Not a supported sound: pick an MP3, OGG, WAV, FLAC, M4A or AAC file."));
      return;
    }
    upload.disabled = true;
    if (!inline) upload.textContent = intercomText("Uploading…");
    try {
      const q = `root=app&path=${encodeURIComponent(`sounds/${file.name}`)}`;
      const res = await api(`/api/files/upload?${q}`, { method: 'POST', body: file });
      const out = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(out.error || `HTTP ${res.status}`);
      await write(file.name);
      if (fileRow.dataset.key?.startsWith('voice_chimes.')) await cmd('getVoiceChimeDurations');
      await refresh();
    } catch (e) { alert(t('intercomUploadFailed', {error: intercomError(String(e.message || e))})); }
    picker.value = '';
    upload.disabled = false; uploadLabel();
  });
  upload.addEventListener('click', () => picker.click());
  addRow.append(upload, picker);
  if (inline) fileRow.querySelector('.chime-controls').appendChild(addRow);
  else fileRow.insertAdjacentElement('afterend', addRow);
  return addRow;
}

export function attachSoundSelect(row, setting) {
  row.querySelector('input')?.remove();
  const sel = document.createElement('select');
  const fill = (sounds) => {
    sel.innerHTML = '';
    const current = `${setting.value || ''}`;
    const names = [...sounds];
    if (current && !names.includes(current)) names.push(current);
    const builtIn = setting.key === 'intercom.ring_sound' ? intercomText("Built-in ring")
      : setting.key === 'alarms.tone' ? t('alarmsBuiltInTone') : intercomText("Built-in chime");
    [['', builtIn], ...names.map((n) => [n, n === current && !sounds.includes(n) ? t('intercomMissingFile', {file:n}) : n])]
      .forEach(([value, label]) => {
        const opt = document.createElement('option');
        opt.value = value; opt.textContent = label;
        opt.selected = value === current;
        sel.appendChild(opt);
      });
  };
  const refresh = async () => {
    let sounds = [];
    try { sounds = ((await cmd('listNotificationSounds')).data || {}).sounds || []; }
    catch (_) {}
    fill(sounds);
  };
  const write = async (name) => {
    const res = await api('/api/settings', {
      method: 'PATCH', body: JSON.stringify({ [setting.key]: name }),
    });
    const out = await res.json().catch(() => ({}));
    if (!res.ok || out.rejected?.includes(setting.key)) {
      throw new Error(out.errors?.[setting.key] || `HTTP ${res.status}`);
    }
    setting.value = name;
  };
  sel.addEventListener('change', async () => {
    try { await write(sel.value); }
    catch (e) { alert(t('intercomSaveFailed', {error: intercomError(String(e.message || e))})); await refresh(); }
  });
  fill([]);
  row.appendChild(sel);
  refresh();
  return { sel, refresh, write };
}

let chimePreview = null;
let chimePreviewBusy = false;
function paintChimePreview(button, playing) {
  button.title = voiceText(playing ? 'Stop' : 'Preview on kiosk');
  button.setAttribute('aria-label', button.title);
  button.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="'
    + (playing ? 'M6 6h12v12H6z' : 'M8 5v14l11-7z') + '"/></svg>';
}
function resetChimePreview() {
  if (chimePreview) paintChimePreview(chimePreview, false);
  chimePreview = null;
}
document.addEventListener('ks-event', ({detail}) => {
  if (detail?.event === 'sound-ended' && detail.data?.id === 'voice-preview') {
    resetChimePreview();
  }
});
document.addEventListener('ks-route', () => {
  if (chimePreview && (!chimePreview.isConnected || !chimePreview.getClientRects().length)) {
    resetChimePreview();
    cmd('stopSound', {id: 'voice-preview'}).catch(() => {});
  }
});

const liveSettings = new Map();
// Save handlers sometimes update the cache before the WebSocket echo.
// Compare with what was rendered so those echoes still update other rows.
const renderedSettings = new Map();
const layoutSettings = new Set([
  'ui.language',
  'launcher.auto_return', 'home.enabled',
  'browser.auto_reload_on_error', 'screensaver.dismiss_on_motion',
  'screensaver.dismiss_on_face', 'screensaver.dismiss_on_person', 'person.sensor',
  'screen.adaptive_brightness', 'screensaver.clock_night',
  'camera.rtsp.enabled', 'camera.rtsp.protocol', 'camera.onvif.port',
  'camera.rtsp.port', 'btproxy.nearby_sort', 'esphome.real_mac',
  'esphome.mac_override', 'esphome.node_name',
  'btproxy.connections', 'home.keep_pinning', 'browser.start_url',
]);
// Runtime state the device keeps in settings and no page draws. A wake word
// that wakes the screensaver writes the saved brightness; rebuilding the
// settings pages for that re-rendered whatever page was open, on every
// trigger.
// The rotation's view and page lists repaint in place on the ks-settings
// event (the rotation page below): a save echoed back from the device, or
// a change from another admin, never rebuilds the tab.
const rotationListSettings = new Set(['ha.rotation_dashboards', 'ha.rotation_urls']);
// The Dashboard View Rotation and Return to home cards draw these
// themselves and repaint in place when one changes (the HA tab below): the
// device's echo of every save there used to rebuild the whole tab.
const rotationCardSettings = new Set(['ha.rotation_enabled', 'ha.rotation_seconds',
  'ha.rotation_pause_seconds', 'ha.rotation_crossfade', 'ha.rotation_fade_seconds',
  'ha.return_home_enabled', 'ha.return_home_seconds']);
const runtimeStateSettings = new Set([
  'screensaver.saved_brightness', 'voice.timer_position', 'sendspin.player_pos',
  // The alarms and their ring state: the Alarms page redraws from the
  // alarms event, not from a settings rebuild.
  'alarms.list', 'alarms.runtime',
  // The Calendar page redraws its Calendars card itself.
  'calendar.calendars', 'calendar.hidden',
  // The To-do page redraws its Lists card itself.
  'todo.lists', 'todo.hidden', 'todo.sort', 'todo.show_completed', 'todo.last_list',
  // The Users & Roles page redraws its Users, Roles and This Kiosk rows from usersStatus.
  'users.directory', 'users.roles', 'users.pins', 'users.ha_tokens', 'users.ma_tokens',
  'users.default_profile', 'users.allowed_profiles',
]);
// The Announcements and Alarms text to speech rows and Voice Satellite's
// Play sounds on, each a picker that repaints itself (intercom.js,
// vs_native.js).
const ttsPickerSettings = new Set(['announcements', 'alarms', 'timers']
  .flatMap(prefix => ['engine', 'language', 'voice'].map(k => `${prefix}.tts_${k}`))
  .concat('voice.tts_output'));
let liveSettingsTimer = null;
let liveSettingsRendering = false;
let settingsRenders = 0;
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) flushSettingsUpdates();
});

// The snapshot the subscription answered with before the first render:
// the boot renders from it instead of reading the same schema again.
let pendingSnapshot = null;
export function applySettingsUpdate(message) {
  if (message.snapshot && message.subpageHints && !state.settings) {
    pendingSnapshot = { settings: message.settings, subpageHints: message.subpageHints };
  }
  for (const setting of message.settings || []) liveSettings.set(setting.key, setting);
  clearTimeout(liveSettingsTimer);
  liveSettingsTimer = setTimeout(flushSettingsUpdates, 0);
}
async function flushSettingsUpdates() {
  if (document.hidden || liveSettingsRendering || settingsRenders || !state.settings) return;
  const changed = [];
  for (const setting of state.settings) {
    const pending = liveSettings.get(setting.key);
    // Compare the same translated schema that the controls were built from.
    const update = pending && localizeSetting(pending);
    if (update && JSON.stringify(update) !== renderedSettings.get(setting.key)) {
      Object.assign(setting, update);
      changed.push(setting);
    }
  }
  liveSettings.clear();
  if (!changed.length) return;
  let rebuild = false;
  for (const setting of changed) {
    const rows = [...document.querySelectorAll(`[data-key="${setting.key}"]`)];
    const previous = JSON.parse(renderedSettings.get(setting.key) || '{}');
    renderedSettings.set(setting.key, JSON.stringify(setting));
    if (runtimeStateSettings.has(setting.key)) {
      if (setting.key === 'calendar.calendars') renderCalendarPage();
      if (setting.key === 'todo.lists' || setting.key === 'todo.hidden') refreshTodoPage();
      if (setting.key.startsWith('users.') && document.querySelector('#tab-users.active')) {
        refreshUsersPage();
      }
      continue;
    }
    const shapeChanged = JSON.stringify({ ...previous, value: null })
      !== JSON.stringify({ ...setting, value: null });
    const hasDependants = state.settings.some(s => s.dependsOn === setting.key || s.alsoDependsOn === setting.key);
    // Background listening, wake word arbitration and the stop word each
    // gate one row in their own card. Their live update can use the same
    // dependency placement as a local save.
    if (!shapeChanged && ['wake_word.background', 'voice.wake_arbitration', 'voice.stop_word',
      // The Timers page's switches, each gating rows of its own card, and
      // Show timers as, which swaps the Full screen view page for the Pills
      // one in place, as the Player pick swaps its pages.
      'voice.timers_share', 'timers.display', 'voice.timer_alert_pill', 'voice.timer_speak'].includes(setting.key) && rows.length
        && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row))) {
      continue;
    }
    // These controls only reveal one child and change the permission note.
    // Preserve their DOM nodes when the device echoes a local save too.
    if (!shapeChanged && ['screensaver.screen_off_minutes', 'screensaver.screen_off_black'].includes(setting.key)) {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        syncScreenOffAdminNotice();
        continue;
      }
    }
    // Use Home Assistant entity reveals one row in its own card (issue
    // #911): the device's echo of a local save, or a flip on the device,
    // places it in place rather than rebuilding the page.
    if (!shapeChanged && setting.key === 'screen.adaptive_use_entity') {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        updateAdaptiveBrightnessRows({ reprobe: true });
        continue;
      }
    }
    // Hang up call when pressing this button reveals Hang up button while
    // ringing in its own card (issue #991), Video calls reveals Video
    // quality and both Video calls and Answer mode gate Answer with camera
    // on, in place like the switches above.
    // Show progress bar reveals its color and transparency in the Immich
    // Slideshow card (issue #1522), and Fill the screen reveals Crop around
    // faces there (issue #1552), in place the same way.
    if (!shapeChanged && ['intercom.hangup_key', 'intercom.video', 'intercom.answer_mode',
      'screensaver.immich_progress_bar', 'screensaver.immich_fill',
      'users.vision_switch', 'users.vision_switch_pin',
      'users.show_in_drawer', 'users.idle_revert_minutes'].includes(setting.key)) {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        continue;
      }
    }
    // The same for the external motion sensor's switch (issue #973), which
    // also frees Dismiss on motion from the camera on the Screensaver tab.
    if (!shapeChanged && setting.key === 'motion.use_entity') {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        updateMotionCameraRows();
        continue;
      }
    }
    // The text to speech pickers repaint themselves, and the rows they
    // gate (the engine's Language and Voice, Play sounds on's Play as) come
    // and go in place, so a pick echoed back from the device does not
    // rebuild every page.
    if (!shapeChanged && ttsPickerSettings.has(setting.key)) {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        continue;
      }
    }
    // The Player source and pick swap whole pages (the Sendspin Player page
    // for the AirPlay one, or neither for the Local Media Session): the
    // rows repaint themselves and the pages come and go in place, so a
    // change echoed back from the device does not rebuild every tab.
    if (!shapeChanged && ['sendspin.player_source', 'sendspin.player'].includes(setting.key)
        && rows.length
        && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row))) {
      updatePlayerRow();
      continue;
    }
    // The wake word engine reveals Amazon's Wake word language in its own
    // card, in place like the text to speech pickers, and the language
    // only changes what the wake word selects offer: neither rebuilds the
    // page.
    if (!shapeChanged && ['voice.wake_word_engine', 'voice.amazon_locale'].includes(setting.key)) {
      const byKey = Object.fromEntries(state.settings.map(s => [s.key, s]));
      if ((!rows.length && !depSatisfied(setting, byKey)) || (rows.length
          && rows.every(row => row.updateSetting?.() && syncGatedRows(setting.key, row)))) {
        // A revealed language goes back by schema order, in front of
        // Sensitivity, past the wake word selects it decides: it belongs
        // right under the engine (vs_native.js).
        const engineRow = document.querySelector('[data-key="voice.wake_word_engine"]');
        const localeRow = document.querySelector('[data-key="voice.amazon_locale"]');
        if (engineRow && localeRow && engineRow.nextElementSibling !== localeRow) engineRow.after(localeRow);
        continue;
      }
    }
    // Voice Satellite's selects repaint themselves on the ks-settings event
    // below (vs_native.js): Home Assistant's mirrored selects and the
    // realtime choice have no row of their own to update.
    if (!shapeChanged && !hasDependants && VS_SELECT_SETTINGS.has(setting.key)) continue;
    // A realtime provider's settings are its row on the Realtime page and
    // its dialog, which repaint and read them themselves: a save or a new
    // model list never rebuilds the page.
    if (!hasDependants && REALTIME_PROVIDER_SETTINGS.has(setting.key)) continue;
    if (!shapeChanged && !hasDependants && rotationListSettings.has(setting.key)) continue;
    if (!shapeChanged && rotationCardSettings.has(setting.key)) continue;
    // The Custom Pages list repaints itself (custom_pages.js).
    if (!shapeChanged && setting.key === 'ha.custom_pages') continue;
    // So does the URL Filter (url_filter.js).
    if (!shapeChanged && setting.key === 'browser.url_filter') continue;
    // Only the choices of a dropdown moved (a provider's model list came
    // in): its row refreshes them in place rather than the page rebuilding
    // under whatever is being typed elsewhere on it.
    const choices = (s) => ({ ...s, value: null, options: null, optionLabels: null,
      englishOptionLabels: null });
    if (shapeChanged && !hasDependants && !layoutSettings.has(setting.key)
        && JSON.stringify(choices(previous)) === JSON.stringify(choices(setting))
        && rows.length && rows.every((row) => row.updateOptions?.())) {
      continue;
    }
    // Custom renderers own their controls and any stored picker state.
    // A replaced generic input cannot stand in for a custom picker.
    if (shapeChanged || hasDependants || layoutSettings.has(setting.key)) {
      rebuild = true;
    } else if (['sendspin.player', 'sendspin.player_name', 'sendspin.kept_for'].includes(setting.key)) {
      updatePlayerRow();
    } else if (!rows.length || rows.some(row => !row.updateSetting?.())) {
      rebuild = true;
    }
  }
  if (changed.some(s => s.key === 'device.name')) {
    document.dispatchEvent(new CustomEvent('ks-device-name', {
      detail: changed.find(s => s.key === 'device.name').value }));
  }
  // Pages that paint from the settings cache (the Overview's tiles)
  // repaint off this instead of re-reading the device.
  document.dispatchEvent(new CustomEvent('ks-settings', { detail: changed.map(s => s.key) }));
  syncOffRows();
  if (changed.some(s => s.key === 'sendspin.enabled' || s.key === 'sendspin.require_pairing')) {
    updateSendspinPairingRow();
  }
  if (!rebuild) return;
  liveSettingsRendering = true;
  const restoreDraft = preserveDraft();
  try {
    await loadSettings({ cached: true });
  } finally {
    restoreDraft();
    liveSettingsRendering = false;
    if (liveSettings.size) flushSettingsUpdates();
  }
}

// The cards of a tab, or with `subpage` of one of its second-level pages,
// from `list` (the visible settings by category). One UI shape, mirroring
// the device's settings panes: a small heading floats above each rounded
// card, and settings sharing a `section` get a card of their own (e.g. the
// motion controls under "Motion Detection"). A `subpage` goes one further
// and takes its settings off this page. Module scope so a single page can
// be drawn in place (syncSubpages) exactly as the full render draws it.
function renderCardsInto(target, cats, list, tab, { subpage = null } = {}) {
  for (const cat of cats) {
    const base = cat === cats[0] ? null : cat;
    let heading = base;
    let rows = [];
    // Whether the last thing emitted was a page entry. Each one is a
    // destination of its own, so it gets its own card: stacking unrelated
    // destinations in one card reads as a group of related settings.
    let entryRun = false;
    const flush = () => {
      if (!rows.length) return;
      // A page whose only group repeats its own title says it twice; the
      // page title already carries the name, so the heading goes.
      if (heading && !(heading === subpage && !target.children.length)) {
        const h = document.createElement('h2');
        h.className = 'card-title';
        h.textContent = settingsPageText(cat, heading);
        target.appendChild(h);
      }
      const card = document.createElement('div');
      card.className = 'card';
      rows.forEach((r) => card.appendChild(r));
      target.appendChild(card);
      rows = [];
    };
    const seen = new Set();
    (list[cat] || []).forEach((s) => {
      const sub = s.subpage || null;
      if (sub !== subpage) {
        // Off to its own page: the first setting of each subpage leaves
        // the entry row standing where the group used to be.
        if (sub && tab && !subpage && !seen.has(sub)) {
          seen.add(sub);
          flush();
          heading = null;
          entryRun = true;
          rows.push(subpageEntry(tab, sub));
        }
        return;
      }
      const want = s.section || base;
      if (entryRun || want !== heading) { flush(); entryRun = false; heading = want; }
      rows.push(settingRow(s));
    });
    flush();
  }
}

// How each generic tab was last rendered (its categories and render
// options), so syncSubpages draws a page the same way.
const renderedTabs = new Map();

// A flip that adds or takes away whole second-level pages, drawn in place
// instead of re-rendering every tab: picking another player under Player
// swaps the Sendspin Player page for the AirPlay one, and the full render
// that took (a fetch, every tab, every decorator) blanked the picker for
// seconds. `rows` are the settings whose presence changes, all on pages of
// one tab. A page left with nothing to show loses its entry row and panel,
// a page that comes back gets them where the full render puts them, and a
// page that stays is redrawn. False when the change is not of that shape
// (a page the tab builds by hand, a row on the tab itself), for the caller
// to fall back to the full render.
export function syncSubpages(rows) {
  const category = rows[0]?.category;
  const found = [...renderedTabs.entries()].find(([, r]) => r.cats.includes(category));
  if (!found) return false;
  const [tabId, { cats, opts }] = found;
  if (opts?.entryRoot) return false;
  const tabEl = document.getElementById(tabId);
  if (!tabEl) return false;
  const tab = tabId.replace(/^tab-/, '');
  const fixed = [...(opts?.handBuilt || []), ...(opts?.extra || [])];
  const subs = [...new Set(rows.map((o) => o.subpage || ''))];
  if (rows.some((o) => !cats.includes(o.category))) return false;
  if (subs.some((sub) => !sub || fixed.includes(sub))) return false;
  const all = state.settings || [];
  const byKey = Object.fromEntries(all.map((o) => [o.key, o]));
  const byCat = {};
  all.filter((o) => !o.hidden && depSatisfied(o, byKey))
    .forEach((o) => (byCat[o.category] ??= []).push(o));
  const entryOf = (sub) => [...tabEl.querySelectorAll(':scope > .card [data-subpage-entry]')]
    .find((e) => e.dataset.subpageEntry === sub);
  const panelOf = (sub) => [...tabEl.querySelectorAll(':scope > .subpage')]
    .find((p) => p.dataset.subpage === sub);
  // The order the full render emits the tab in: a marker per entry row and
  // per row on the tab itself.
  const order = [];
  for (const cat of cats) {
    for (const o of byCat[cat] || []) {
      const marker = o.subpage ? `sub:${o.subpage}` : `key:${o.key}`;
      if (!order.includes(marker)) order.push(marker);
    }
  }
  const onTab = (marker) => marker.startsWith('sub:')
    ? entryOf(marker.slice(4))?.closest('.card')
    : tabEl.querySelector(`:scope > .card [data-key="${CSS.escape(marker.slice(4))}"]`)?.closest('.card');
  // Where a new entry card goes: before the card of the next marker on
  // screen (and its heading), else after the card of the previous one.
  const placeFor = (sub) => {
    const at = order.indexOf(`sub:${sub}`);
    for (let i = at + 1; i < order.length; i++) {
      const card = onTab(order[i]);
      if (!card) continue;
      const heading = card.previousElementSibling;
      const target = heading?.matches('h2.card-title') ? heading : card;
      return (entry) => target.before(entry);
    }
    for (let i = at - 1; i >= 0; i--) {
      const card = onTab(order[i]);
      if (card) return (entry) => card.after(entry);
    }
    return null;
  };
  // Decide everything before touching the page, so a page that cannot be
  // placed leaves it as it was for the full render.
  const plan = subs.map((sub) => {
    const shown = cats.some((cat) => (byCat[cat] || []).some((o) => o.subpage === sub));
    const place = shown && !entryOf(sub) ? placeFor(sub) : null;
    return { sub, shown, place };
  });
  if (plan.some((p) => p.shown && !entryOf(p.sub) && !p.place)) return false;
  for (const { sub, shown, place } of plan) {
    const panel = panelOf(sub);
    const open = !!panel?.classList.contains('open');
    if (!shown) {
      entryOf(sub)?.closest('.card')?.remove();
      panel?.remove();
      // The page on screen went: back to its tab, with the tab's title
      // and address.
      if (open) showTab(tab, { push: false, refresh: false });
      continue;
    }
    const fresh = document.createElement('div');
    fresh.className = 'subpage';
    fresh.dataset.subpage = sub;
    renderCardsInto(fresh, cats, byCat, tab, { subpage: sub });
    fresh.classList.toggle('open', open);
    if (panel) panel.replaceWith(fresh); else tabEl.appendChild(fresh);
    if (place) {
      const card = document.createElement('div');
      card.className = 'card';
      card.appendChild(subpageEntry(tab, sub));
      place(card);
    }
  }
  return true;
}

export async function loadSettings(options = {}) {
  settingsRenders++;
  beginLiveRender();
  try { await renderSettings(options); }
  finally {
    settingsRenders--;
    endLiveRender();
    if (!settingsRenders && liveSettings.size) flushSettingsUpdates();
  }
}
async function renderSettings({ cached = false } = {}) {
  // A re-render rebuilds every row; without restoring scroll, flipping a
  // mid-page toggle that reveals dependants yanks the view back to the top.
  const scroller = document.scrollingElement || document.documentElement;
  const keepScroll = scroller.scrollTop;
  const snapshot = pendingSnapshot;
  pendingSnapshot = null;
  let [{ settings, subpageHints }, installerResult] = await Promise.all([
    cached ? { settings: state.settings, subpageHints: state.subpageHints }
      : snapshot || api('/api/settings').then((r) => r.json()),
    cached ? state.installerResult : cmd('getUpdateInstallerStatus').catch(() => null),
  ]);
  state.installerResult = installerResult;
  for (const setting of settings) {
    const update = liveSettings.get(setting.key);
    if (update) Object.assign(setting, update);
  }
  const helperStatus = installerResult?.ok ? installerResult.data : null;
  settings = cacheSettings(settings);
  renderedSettings.clear();
  for (const setting of settings) renderedSettings.set(setting.key, JSON.stringify(setting));
  refreshNavigationText();
  // Named once for every second-level page, including the ones with no
  // settings of their own (Voice Satellite's are live entity rows).
  state.subpageHints = subpageHints || {};

  // A setting can declare that it only means anything while another one is on
  // (dependsOn). The device hides those rows; so must we, or the two disagree
  // about the same device, and the remote copy is the one that gets believed
  // by whoever is not in the room. Transitive, matching the device: a row is
  // shown only if its dependency holds and that dependency is itself shown.
  const byKey = Object.fromEntries(settings.map((s) => [s.key, s]));
  // Mirrors SettingsManager.visible() (depSatisfied, core.js).
  const visible = (s) => !s.hidden && depSatisfied(s, byKey);

  // The Home Assistant Media mode only offers itself with HA connected.
  state.haConfigured = (byKey['ha.url']?.value || '') !== '' &&
    byKey['ha.token']?.value === '__set__';

  const byCat = {};
  settings.filter(visible).forEach((s) => (byCat[s.category] ??= []).push(s));


  // `handBuilt` names the second-level pages whose cards the caller supplies:
  // they still get their entry row and a panel, but nothing is rendered into
  // it. `extra` names pages no setting declares at all (Voice Satellite's
  // Appearance is nothing but live entity rows) — same deal, and their entry
  // rows follow the declared ones. Returns the panels by name to fill.
  const render = (root, cats, { handBuilt = [], extra = [], entryRoot = null } = {}) => {
    root.innerHTML = '';
    if (!cats.length) {
      root.innerHTML = '<div class="card"><div class="desc" style="color:var(--muted); padding:12px 0">Nothing here.</div></div>';
      return new Map();
    }
    // The tab these cards end up on: a second-level panel is its child, not
    // this root's (which may be a slice of the tab, e.g. the Home Assistant
    // settings between two hand-built cards).
    const tabEl = root.closest('.tab');
    const tab = tabEl ? tabEl.id.replace(/^tab-/, '') : null;
    renderCardsInto(root, cats, byCat, tab);
    // `entryRoot` gathers this tab's page entry rows somewhere else (the
    // Device page wants all of them together, just above the grants). It is
    // not this render's root, so it is cleared here, and the rows the
    // collapse already emitted inline move across in their original order —
    // ahead of the `extra` ones, which no setting declares.
    const entryTarget = entryRoot ? document.getElementById(entryRoot) : root;
    if (entryRoot && entryTarget) {
      entryTarget.innerHTML = '';
      root.querySelectorAll(':scope > .card').forEach((card) => {
        if (card.querySelector('[data-subpage-entry]')) entryTarget.appendChild(card);
      });
    }
    for (const sub of extra) {
      if (!entryTarget) break;
      const card = document.createElement('div');
      card.className = 'card';
      card.appendChild(subpageEntry(tab, sub));
      entryTarget.appendChild(card);
    }
    const panels = new Map();
    if (!tabEl) return panels;
    // Rebuilt with the tab, so a stale panel never survives a re-render.
    tabEl.querySelectorAll(':scope > .subpage').forEach((p) => p.remove());
    const subs = [];
    for (const cat of cats) {
      (byCat[cat] || []).forEach((s) => {
        if (s.subpage && !subs.includes(s.subpage)) subs.push(s.subpage);
      });
    }
    for (const sub of extra) if (!subs.includes(sub)) subs.push(sub);
    for (const sub of subs) {
      const panel = document.createElement('div');
      panel.className = 'subpage';
      panel.dataset.subpage = sub;
      if (!handBuilt.includes(sub) && !extra.includes(sub)) {
        renderCardsInto(panel, cats, byCat, tab, { subpage: sub });
      }
      tabEl.appendChild(panel);
      panels.set(sub, panel);
    }
    // Re-open the page the person is on, in the same breath as rebuilding
    // the panels. Nothing may paint in between: the tab is still marked
    // sub-open, and with no open panel the CSS hides every one of its
    // children, so the page would blank for as long as the re-render's
    // device probes take. If that page is gone (the setting that declared
    // it went away), this drops back to the tab rather than leaving it
    // marked open with nothing to show.
    const slash = currentPath.indexOf('/');
    const openSub = slash > 0 && currentPath.slice(0, slash) === tab
      ? currentPath.slice(slash + 1)
      : '';
    if (openSub || tabEl.classList.contains('sub-open')) {
      if (!applySubpageView(tab, openSub) && openSub) setCurrentPath(tab);
    }
    return panels;
  };

  // LED Control exists only where the device has lights to drive: its
  // settings come back hidden everywhere else.
  document.querySelector('#tabs button[data-tab="leds"]')?.classList.toggle('hidden',
    !settings.some((s) => s.category === 'LED Control' && !s.hidden));

  for (const [tabId, cats, opts] of CATEGORY_TABS) {
    if (tabId === 'tab-homeassistant') continue; // custom render below
    if (tabId === 'tab-voicesatellite') continue; // custom render below
    const helperPage = tabId === 'device-settings' && helperStatus?.nativeSilent === false;
    const tabOpts = tabId === 'device-settings' ? { ...opts, handBuilt: ['Shizuku'], extra: ['TLS', ...(helperPage ? ['Optional update helper'] : []), ...(opts?.extra || []).filter((page) => page !== 'WebView' || !isHeadless())] } : opts;
    const tabCats = cats.filter((c) => byCat[c]);
    renderedTabs.set(tabId, { cats: tabCats, opts: tabOpts });
    const panels = render(document.getElementById(tabId), tabCats, tabOpts);
    if (tabId === 'device-settings') {
      renderShizukuPage(panels.get('Shizuku'));
      const afterAdmin = document.querySelector('#device-pages [data-subpage-entry="Battery Saver Mode"]')
        || document.querySelector('#device-pages [data-subpage-entry="Remote Administration"]');
      const tlsEntry = document.querySelector('#device-pages [data-subpage-entry="TLS"]');
      if (afterAdmin && tlsEntry) afterAdmin.closest('.card').after(tlsEntry.closest('.card'));

      // Kiosk Satellite Analytics closes the Device page, after the grants,
      // as on the device: its entry row moves out of the gathered pages
      // into its own container, and its page opens with the intro.
      const analyticsRoot = document.getElementById('device-analytics');
      if (analyticsRoot) {
        analyticsRoot.innerHTML = '';
        const entry = document.querySelector(
          '#device-pages [data-subpage-entry="Kiosk Satellite Analytics"]');
        if (entry) analyticsRoot.appendChild(entry.closest('.card'));
      }
      renderAnalyticsIntro(panels.get('Kiosk Satellite Analytics'));
      renderBatterySaverPage(panels.get('Battery Saver Mode'));
      renderUpdateSourceDocs(panels.get('Updates'));
    }
    if (helperPage) renderUpdateHelper(panels.get('Optional update helper'), helperStatus);
    if (tabId === 'tab-browser') renderUrlFilterPage(panels.get('URL Filter'));
    if (tabId === 'tab-groundcontrol') renderGroundControl(document.getElementById(tabId));
    if (tabId === 'tab-screensaver') renderPluginScreensaverEntry(document.getElementById(tabId), byKey['screensaver.mode']?.value);
    if (tabId === 'tab-navigation') renderStartDashboard(document.getElementById(tabId), byKey);
    if (tabId === 'tab-nativedashboards') {
      renderDashboardList(document.getElementById(tabId));
      renderDashboardBackground(document.getElementById(tabId), byKey);
    }
  }

  // ── Required system permissions (Kiosk and Lockdown tabs) ────────────
  // Same shape as the Voice Satellite group: a row per grant with its
  // status, in its own card at the end of the tab. Unlike those, both of
  // these can be kicked off from here - the grant dialog or settings
  // screen opens on the device - so a Missing row carries a button.
  {
    const check = (cmd) => api('/api/commands/' + cmd,
      { method: 'POST', body: '{}' }).then((r) => r.json())
      .then((res) => res.data === true).catch(() => null);
    const pollOverlay = () => check('hasOverlayPermission');
    const pollGuard = () => check('hasUiGuard');
    const pollBattery = () => api('/api/commands/getSystemPermissions',
      { method: 'POST', body: '{}' }).then((r) => r.json())
      .then((res) => res.data ? res.data.batteryUnrestricted === true : null)
      .catch(() => null);
    const pollNotifications = () => api('/api/commands/getSystemPermissions',
      { method: 'POST', body: '{}' }).then((r) => r.json())
      .then((res) => res.data ? res.data.notificationAccess === true : null)
      .catch(() => null);
    const grantNotifications = () => api('/api/commands/requestOsPermissions',
      { method: 'POST',
        body: JSON.stringify({ which: ['notificationAccess'] }) });
    const grantBattery = () => api('/api/commands/requestOsPermissions',
      { method: 'POST',
        body: JSON.stringify({ which: ['batteryOptimizations'] }) });
    const grantOverlay = () => api('/api/commands/requestOsPermissions',
      { method: 'POST', body: JSON.stringify({ which: ['overlay'] }) });
    const openGuard = () => api('/api/commands/openUiGuardSettings',
      { method: 'POST', body: '{}' });
    const permRow = (name, held, missing, btnText, onClick, poll) => {
      const row = document.createElement('div');
      row.className = 'row';
      const info = document.createElement('div');
      info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = launcherText(kioskText(name));
      info.querySelector('.desc').textContent = kioskText("Checking...");
      row.appendChild(info);
      const state = document.createElement('span');
      state.style.whiteSpace = 'nowrap';
      row.appendChild(state);
      const render = (ok) => {
        info.querySelector('.desc').textContent =
          ok === null ? kioskText("Status unavailable.") : ok ? launcherText(kioskText(held)) : launcherText(kioskText(missing));
        state.textContent = ok === null ? '' : ok ? kioskText("Granted") : kioskText("Missing");
        state.style.color = ok ? 'var(--ok)' : 'var(--error)';
        row.querySelector('button')?.remove();
        if (ok !== false) return;
        const btn = document.createElement('button');
        btn.className = 'btn-ghost';
        btn.textContent = kioskText(btnText);
        btn.style.cssText = 'flex-shrink:0;';
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try { await onClick(); } catch (_) { }
          render(await poll());
        });
        row.appendChild(btn);
      };
      poll().then(render);
      watchUpdates(['service'], () => poll().then(render), { owner: row });
      return row;
    };
    const group = (tabId, rows) => {
      const tab = document.getElementById(tabId);
      const h = document.createElement('h2');
      h.className = 'card-title';
      h.textContent = kioskText("Required system permissions");
      const card = document.createElement('div');
      card.className = 'card';
      rows.forEach((r) => card.appendChild(r));
      tab.append(h, card);
      return [h, card];
    };
    group('tab-kiosk', [
      permRow('Display over other apps',
        'Kiosk Satellite can bring itself back in the foreground.',
        'Without this the kiosk cannot bring itself back. The grant '
          + 'screen appears on the tablet.',
        'Grant on device', grantOverlay, pollOverlay),
      permRow('System UI guard',
        'The notification shade and recents close on their own while '
          + 'the screen is protected.',
        'Without this the notification shade and recents stay reachable. '
          + 'Enable Kiosk Satellite under Accessibility on the tablet.',
        'Open settings on device', openGuard, pollGuard),
    ]);
    group('tab-lockdown', [
      permRow('Display over other apps',
        'The lockdown shield can cover the whole screen.',
        'Without this the shield only covers the app. The grant screen '
          + 'appears on the tablet.',
        'Grant on device', grantOverlay, pollOverlay),
      permRow('System UI guard',
        'The notification shade and recents close on their own while '
          + 'the screen is protected.',
        'Without this the notification shade and recents stay reachable. '
          + 'Enable Kiosk Satellite under Accessibility on the tablet.',
        'Open settings on device', openGuard, pollGuard),
    ]);
    // ── Display per app (issue #1942) ───────────────────────────────────
    // A row per launcher app with the display it opens on, in a card of
    // its own under the tab's first, mirroring the device's group. Default
    // follows Open apps in this display. There while a second display is
    // connected, which the device is asked each time the settings render
    // and each time the tab opens.
    {
      const tab = document.getElementById('tab-launcher');
      const heading = document.createElement('h2');
      heading.className = 'card-title';
      const card = document.createElement('div');
      card.className = 'card';
      tab.append(heading, card);
      const FOLLOW = 'follow';
      const setting = (key) => (state.settings || []).find((s) => s.key === key);
      const parsed = (key, empty) => {
        try { return JSON.parse(setting(key)?.value || '') || empty; } catch (_) { return empty; }
      };
      let displays = [];
      const paint = () => {
        heading.textContent = launcherText('Display per app');
        const apps = parsed('launcher.apps', [])
          .filter((a) => a && typeof a.package === 'string' && a.package);
        const picks = parsed('launcher.app_displays', {});
        const show = setting('launcher.enabled')?.value === true
          && displays.length > 1 && apps.length > 0;
        heading.classList.toggle('hidden', !show);
        card.classList.toggle('hidden', !show);
        card.replaceChildren();
        if (!show) return;
        card.appendChild(hintRow(launcherText('Default follows the display picked above.')));
        const own = displays.find((d) => d.key === '')?.name || 'Built-in Screen';
        for (const app of apps) {
          const pick = typeof picks[app.package] === 'string' ? picks[app.package] : null;
          const missing = !!pick && !displays.some((d) => d.key === pick);
          const row = document.createElement('div'); row.className = 'row';
          const info = document.createElement('div'); info.className = 'info';
          info.innerHTML = '<div class="name"></div><div class="desc"></div>';
          info.querySelector('.name').textContent = app.label || app.package;
          info.querySelector('.desc').textContent = missing
            ? launcherText('This display is not connected. Apps open on the kiosk display.')
            : app.package;
          const sel = document.createElement('select');
          const option = (value, label) => {
            const opt = document.createElement('option');
            opt.value = value; opt.textContent = label;
            sel.appendChild(opt);
          };
          option(FOLLOW, launcherText('Default'));
          option('d:', own);
          displays.filter((d) => d.key).forEach((d) => option('d:' + d.key, d.key));
          if (missing) option('d:' + pick, pick);
          sel.value = pick === null ? FOLLOW : 'd:' + pick;
          sel.setAttribute('aria-label', app.label || app.package);
          sel.addEventListener('change', async () => {
            const next = { ...parsed('launcher.app_displays', {}) };
            if (sel.value === FOLLOW) delete next[app.package];
            else next[app.package] = sel.value.slice(2);
            const value = JSON.stringify(next);
            try {
              const res = await api('/api/settings', { method: 'PATCH',
                body: JSON.stringify({ 'launcher.app_displays': value }) });
              const out = await res.json().catch(() => null);
              if (!res.ok || out?.ok !== true) throw new Error('refused');
              const saved = setting('launcher.app_displays');
              if (saved) saved.value = value;
            } catch (_) {
              showToast({ title: t('commonSaveFailed', {}, 'Could not save'), kind: 'error' });
            }
            paint();
          });
          row.append(info, sel);
          card.appendChild(row);
        }
      };
      const refresh = async () => {
        try {
          const r = await cmd('displays');
          if (r.ok && Array.isArray(r.data)) displays = r.data;
        } catch (_) { }
        if (card.isConnected) paint();
      };
      // The master switch and the apps change in place, with no re-render.
      const onSettings = () => {
        if (!card.isConnected) {
          document.removeEventListener('ks-settings', onSettings);
          return;
        }
        paint();
      };
      document.addEventListener('ks-settings', onSettings);
      tab.addEventListener('change', (e) => {
        if (e.target.closest?.('[data-key]')?.dataset.key === 'launcher.enabled') {
          setTimeout(paint, 50);
        }
      });
      const onRoute = () => {
        if (!card.isConnected) {
          document.removeEventListener('ks-route', onRoute);
          return;
        }
        if (tab.classList.contains('active')) refresh();
      };
      document.addEventListener('ks-route', onRoute);
      paint();
      refresh();
    }

    // The App Launcher's group answers for Return automatically alone
    // (issue #317), so it shows only while that switch is on, following
    // the toggles in place rather than through a re-render, the same as
    // the device page.
    {
      // Wait during media and calls reads other apps' media sessions (issue
      // #1055), which Android shows to no one without Notification access.
      const mediaRow = permRow('Notification access',
        'The kiosk stays away while video or music plays in another app.',
        'Without this the kiosk cannot tell when video or music is playing '
          + 'and comes back anyway. The grant screen appears on the tablet.',
        'Grant on device', grantNotifications, pollNotifications);
      const launcherGroup = group('tab-launcher', [
        permRow('Display over other apps',
          'Kiosk Satellite can bring itself back in the foreground and '
            + 'notice touches in the other app.',
          'Without this the kiosk cannot come back on its own, and touches '
            + 'in the other app go unseen. The grant screen appears on the '
            + 'tablet.',
          'Grant on device', grantOverlay, pollOverlay),
        permRow('Unrestricted battery',
          'Allows the process to run in the background without being '
            + 'paused or killed.',
          'Android may pause the app behind the other one, and a paused '
            + 'clock never brings the kiosk back. The grant dialog appears '
            + 'on the tablet.',
          'Grant on device', grantBattery, pollBattery),
        mediaRow,
      ]);
      const tab = document.getElementById('tab-launcher');
      const on = (key) => {
        const cb = tab.querySelector(
          `[data-key="${key}"] input[type="checkbox"]`);
        return !!cb && cb.checked;
      };
      const sync = () => {
        const show = on('launcher.enabled') && on('launcher.auto_return');
        launcherGroup.forEach((el) => el.classList.toggle('hidden', !show));
        mediaRow.classList.toggle('hidden', !on('launcher.auto_return_media'));
      };
      // Delegated: the auto-return row comes and goes with the master
      // switch (dependsOn), so a listener on the row itself would be lost.
      tab.addEventListener('change', (e) => {
        const key = e.target.closest?.('[data-key]')?.dataset.key;
        if (key === 'launcher.enabled' || key === 'launcher.auto_return'
          || key === 'launcher.auto_return_media') {
          setTimeout(sync, 50);
        }
      });
      sync();
    }

    // ── Home Launcher status (issue #219) ────────────────────────────────
    // The toggle above is intent; on devices without device ownership the
    // role itself needs a tap in a system dialog on the tablet. This row
    // tells the live state, offers to start the request, and explains a
    // crash-fuse self-disable. Mirrors the device page's Status card.
    {
      const tab = document.getElementById('tab-home');
      // On a device that cannot change its home screen every setting on this
      // tab is hidden and the generic renderer printed its "Nothing here."
      // placeholder; the status card below is the tab's real content.
      if (!tab.querySelector('[data-key]')) tab.innerHTML = '';
      const h = document.createElement('h2');
      h.className = 'card-title';
      h.textContent = kioskText("Status");
      const card = document.createElement('div');
      card.className = 'card';
      const row = document.createElement('div');
      row.className = 'row';
      const info = document.createElement('div');
      info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = kioskText('Home screen');
      info.querySelector('.desc').textContent = kioskText('Checking...');
      row.appendChild(info);
      const state = document.createElement('span');
      state.style.whiteSpace = 'nowrap';
      row.appendChild(state);
      card.appendChild(row);
      tab.append(h, card);
      const status = () => api('/api/commands/homeLauncherStatus',
        { method: 'POST', body: '{}' }).then((r) => r.json())
        .then((res) => res.data || null).catch(() => null);
      const render = (s) => {
        // The overview's Exit tile goes with the held role: killing the
        // home screen only has the system relaunch it, so the tile could
        // never deliver. Restart stays, it comes back by design.
        document.getElementById('tileExitApp')
          ?.classList.toggle('hidden', !!s && s.held === true);
        const desc = info.querySelector('.desc');
        row.querySelector('button')?.remove();
        state.textContent = '';
        if (!s) { desc.textContent = kioskText("Status unavailable."); return; }
        if (s.supported !== true) {
          desc.textContent = s.reason === 'fireos'
            ? kioskText("Fire OS does not allow replacing its launcher.")
            : kioskText("This device does not allow changing the home screen.");
          return;
        }
        if (s.held === true) {
          desc.textContent = kioskText("Kiosk Satellite is the home screen. The kiosk starts at boot and every home press returns to it.");
          state.textContent = kioskText("Active");
          state.style.color = 'var(--ok)';
          return;
        }
        if (s.enabled !== true) {
          desc.textContent = s.storedFuseReason
            ? kioskText("Turned off automatically after repeated failed starts; the previous launcher was restored. Turn the switch back on to try again.")
            : kioskText("Not the home screen.");
          return;
        }
        desc.textContent = kioskText("Waiting for a confirmation on the device: the system dialog or home settings open there.");
        state.textContent = kioskText("Not set");
        state.style.color = 'var(--error)';
        const btn = document.createElement('button');
        btn.className = 'btn-ghost';
        btn.textContent = kioskText("Set on device");
        btn.style.cssText = 'flex-shrink:0;';
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try {
            await api('/api/commands/acquireHomeRole',
              { method: 'POST', body: '{}' });
          } catch (_) { }
          // The confirmation happens on the tablet; keep re-reading until
          // the role lands so the row flips by itself.
          render(await status());
        });
        row.appendChild(btn);
      };
      status().then(render);
      watchUpdates(['home-role'], () => status().then(render), { owner: row });
      // The toggle flips the role machinery on the device; re-read once
      // it has had a beat to act. Delegated for the same reason as the
      // launcher group above.
      tab.addEventListener('change', (e) => {
        const key = e.target.closest?.('[data-key]')?.dataset.key;
        if (key === 'home.enabled' || key === 'home.keep_pinning') {
          setTimeout(() => status().then(render), 800);
        }
      });
    }
  }

  // ── Freshly generated encryption key ─────────────────────────────────
  // The key is written by the manager ~500ms after Enable ESPHome is
  // switched on, after the re-render this very code runs in, so the key
  // row would keep its placeholder and the page would read as if enabling
  // did nothing. Re-render shortly until the key shows up (bounded: the
  // key always exists once the manager has run).
  if (byKey['esphome.enabled']?.value === true &&
      !(byKey['btproxy.key']?.value) && !window.__esphomeKeyWait) {
    window.__esphomeKeyRetries = (window.__esphomeKeyRetries || 0) + 1;
    if (window.__esphomeKeyRetries <= 5) {
      window.__esphomeKeyWait = setTimeout(() => {
        window.__esphomeKeyWait = null;
        loadSettings();
      }, 1500);
    }
  } else if (byKey['btproxy.key']?.value) {
    window.__esphomeKeyRetries = 0;
  }

  // ── Real-MAC identity outcome ────────────────────────────────────────
  // What the switch actually did, right under it, mirroring the device
  // page; refreshed in place when the switch or the typed address changes
  // (see save() in rows.js), so the answer never waits for a reload.
  refreshRealMacNote();

  // ── ESPHome encryption key: the copy box ──────────────────────────────
  // The key is read back and pasted into Home Assistant, never typed: a
  // read-only box that copies the whole key on tap, mirroring the device
  // row. Double-clicking a bare key selected only part of it (a double
  // click stops at the +, / and = a base64 key is full of) and a partial
  // key pasted into Home Assistant fails with a generic "unable to
  // connect".
  {
    const row = document.querySelector('[data-key="btproxy.key"]');
    const input = row?.querySelector('input');
    if (input && !row.querySelector('.copy-box')) {
      input.replaceWith(copyBox(input.value, {
        placeholder: input.placeholder || 'Not set' }).el);
    }
  }

  // ── Notifications page (issue #320) ──────────────────────────────────
  // Mirror of the device's page: where notifications come from and a
  // button that sends one, above the sound and volume rows. The sound row
  // is a dropdown over the device's sounds folder, and the row under it
  // uploads a file from this computer into that folder the way the Files
  // tab uploads. Only while the page exists, which is the ESPHome master's
  // call (every row on it gates on it).
  {
    const root = document.getElementById('tab-esphome');
    const panel = root?.querySelector('.subpage[data-subpage="Notifications"]');
    if (panel) {
      const node = `${byKey['esphome.node_name']?.value || ''}`.trim();
      const action = node
        ? `esphome.${node.replace(/-/g, '_')}_notification`
        : 'esphome.<node name>_notification';
      const row = readOnlyRow(esphomeText('Test notification'),
        t('esphomeNotificationHelp', {action}), '');
      const test = document.createElement('button');
      test.className = 'btn-ghost';
      test.textContent = esphomeText('Test');
      test.style.cssText = 'flex-shrink:0;';
      test.addEventListener('click', async () => {
        test.disabled = true;
        try {
          await cmd('showNotification', {
            title: esphomeText('Test notification'),
            message: esphomeText('This is what a notification from Home Assistant looks and sounds like.'),
            type: 'info',
            icon: 'mdi:bell-ring',
          });
          test.textContent = esphomeText('Sent');
        } catch (_) { test.textContent = esphomeText('Failed'); }
        setTimeout(() => { test.textContent = esphomeText('Test'); test.disabled = false; }, 2000);
      });
      row.appendChild(test);
      const card = document.createElement('div');
      card.className = 'card';
      card.appendChild(row);
      panel.prepend(card);

      const fileRow = panel.querySelector('[data-key="notifications.chime_file"]');
      const setting = byKey['notifications.chime_file'];
      if (fileRow && setting) {
        const { refresh, write } = attachSoundSelect(fileRow, setting);

        attachSoundUpload(fileRow, { refresh, write });
      }
    }
  }

  // ── GPS Sensor page (issue #363) ──────────────────────────────────────
  // Mirror of the device's page: the Report location switch renders off
  // and disabled with the reason on a device without a GPS receiver; with
  // one, the last coordinates sit under the switch (the coordinates on
  // the right, accuracy and age under the name), refreshed while the page
  // is open, and the one grant the receiver needs closes the page. Only
  // while the page exists, which is the entities switch's call.
  {
    const root = document.getElementById('tab-esphome');
    const panel = root?.querySelector('.subpage[data-subpage="GPS Sensor"]');
    const row = panel?.querySelector('[data-key="location.enabled"]');
    if (panel && row) {
      const note = (text) => {
        const div = document.createElement('div');
        div.className = 'row location-note';
        div.style.cssText = 'font-size:12.5px; color:var(--muted);';
        div.textContent = text;
        return div;
      };
      const readFix = () => cmd('getLocation').then((r) => r.data || null)
        .catch(() => null);
      // [desc, value]: the words under the name and the coordinates on
      // the right.
      const fixText = (st) => {
        if (!st) return [esphomeText('Status unavailable.'), ''];
        if (!st.enabled) return [esphomeText('Off.'), ''];
        if (st.error) return [esphomeError(st.error), ''];
        const fix = st.fix;
        if (!fix) {
          return [esphomeText('Waiting for the first fix. A cold start under open sky '
            + 'can take a few minutes.'), ''];
        }
        const age = Math.max(0, Math.round((Date.now() - fix.time) / 1000));
        const ago = age < 60 ? t('esphomeSecondsAgo', {count: age}) : age < 3600
          ? t('esphomeMinutesAgo', {count: Math.round(age / 60)}) : t('esphomeHoursAgo', {count: Math.round(age / 3600)});
        const acc = fix.accuracy == null ? '' : `±${Math.round(fix.accuracy)} m, `;
        return [`${acc}${ago}`, `${fix.latitude.toFixed(5)}, ${fix.longitude.toFixed(5)}`];
      };
      const status = readOnlyRow(esphomeText('Last coordinates'), esphomeText('Checking...'), '');
      status.classList.add('location-status');
      row.insertAdjacentElement('afterend', status);
      const paintFix = async () => {
        if (!status.isConnected) { clearInterval(window.__locationTimer); return; }
        const [desc, value] = fixText(await readFix());
        status.querySelector('.desc').textContent = desc;
        status.lastElementChild.textContent = value;
      };
      if (window.__locationTimer) clearInterval(window.__locationTimer);
      watchUpdates(['location'], paintFix, { owner: status });
      paintFix();

      cmd('getLocationSupport')
        .then((res) => {
          if (!(res && res.data && res.data.supported === false)) return;
          const input = row.querySelector('.switch input');
          if (input) { input.checked = false; input.disabled = true; }
          status.remove();
          clearInterval(window.__locationTimer);
          row.insertAdjacentElement('afterend',
            note(esphomeText(res.data.hint || 'Not available on this device.')));
        })
        .catch(() => {});

      // Required system permissions: the location grant plus the
      // system-wide location switch, like the proxy's location row.
      const h = document.createElement('h2');
      h.className = 'card-title';
      h.textContent = esphomeText('Required system permissions');
      const permCard = document.createElement('div');
      permCard.className = 'card';
      const permRow = document.createElement('div');
      permRow.className = 'row';
      const info = document.createElement('div');
      info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = esphomeText('Location');
      info.querySelector('.desc').textContent = esphomeText('Checking...');
      permRow.appendChild(info);
      const stateEl = document.createElement('span');
      stateEl.style.whiteSpace = 'nowrap';
      permRow.appendChild(stateEl);
      permCard.appendChild(permRow);
      panel.append(h, permCard);
      const readPerm = () => cmd('getSystemPermissions')
        .then((r) => r.data || null).catch(() => null);
      const paintPerm = (p) => {
        const ok = p === null ? null
          : p.location === true && p.locationServicesOn === true;
        info.querySelector('.desc').textContent = ok === null
          ? esphomeText('Status unavailable.')
          : ok ? esphomeText('The location sensors can read the GPS receiver.')
          : p.location !== true && p.locationApproximate === true
            ? esphomeText('Only approximate location is allowed, and the GPS receiver needs precise location.')
          : p.location !== true
            ? esphomeText('Without this the GPS receiver cannot be read and the location sensors stay unknown.')
            : esphomeText('Location is off in the device settings, so the receiver delivers nothing.');
        stateEl.textContent = ok === null ? '' : ok ? esphomeText('Granted') : esphomeText('Missing');
        stateEl.style.color = ok ? 'var(--ok)' : 'var(--error)';
        permRow.querySelector('button')?.remove();
        if (ok !== false) return;
        const btn = document.createElement('button');
        btn.className = 'btn-ghost';
        btn.textContent = esphomeText('Grant on device');
        btn.style.cssText = 'flex-shrink:0;';
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try {
            // The device runs the whole flow: the dialog, then the
            // location settings screen when the system switch is off.
            await api('/api/commands/requestOsPermissions', { method: 'POST',
              body: JSON.stringify({ which: ['location'] }) });
          } catch (_) {}
          for (let i = 0; i < 30; i++) {
            await new Promise((r) => setTimeout(r, 2500));
            const now = await readPerm();
            if (now && now.location === true && now.locationServicesOn === true) {
              paintPerm(now);
              paintFix();
              return;
            }
          }
          btn.disabled = false;
        });
        permRow.appendChild(btn);
      };
      readPerm().then(paintPerm);
    }
  }

  updatePersonSensorRows();
  updateClockNightAdminRows();
  updateCelestialPermissionRows();
  updateWebGeolocationRows();
  updateRtspRows();
  updateOnvifEventsRows();
  updateCelestialLocationRow();

  // ── Bluetooth Proxy nearby devices ───────────────────────────────────
  // The live list the device shows under the lookup toggle, same data:
  // the btProxyNearby command's identified inventory. Only with the proxy
  // on; refreshes itself while the page is open (the timer is module-level
  // so a settings re-render replaces it instead of stacking another).
  // byKey, not the permissions block's on() helper: that one is const
  // inside a later block, and reaching for it from here is a
  // ReferenceError that kills everything loadSettings still had to do.
  // Value AND chain: btproxy.enabled keeps its stored true while the
  // ESPHome master is off, but its row (and everything riding it) is
  // gated away; the hand-built cards must follow the same rule or they
  // linger on a page whose settings rows have all vanished.
  if (byKey['btproxy.enabled']?.value === true &&
      depSatisfied(byKey['btproxy.enabled'], byKey)) {
    // No heading of its own: the lookup toggle's "Nearby devices" section
    // heading (from the definitions) already labels this stretch of the
    // page, and the list card slots in right under it. That heading is on
    // the Bluetooth Proxy page now, so the list goes there too rather than
    // stranding itself on the ESPHome page above.
    const root = document.getElementById('tab-esphome');
    const btPanel = root.querySelector('.subpage[data-subpage="Bluetooth Proxy"]');
    const card = document.createElement('div');
    card.className = 'card';
    card.id = 'btproxy-nearby-card';
    const empty = document.createElement('div');
    empty.className = 'desc';
    empty.textContent = esphomeText('Nothing heard yet.');
    card.appendChild(empty);
    (btPanel || root).appendChild(card);
    // Same ordering rules as the device list (sortNearbyJson in
    // ble_identity.dart); the sort select saves like any setting, and the
    // re-render plus the 15s poll both read its live value from the row.
    const nearbySort = (devices) => {
      const mode = document.querySelector(
        '[data-key="btproxy.nearby_sort"] select')?.value ||
        (state.settings || []).find((o) => o.key === 'btproxy.nearby_sort')
          ?.value || 'last_seen';
      const byMac = (a, b) => `${a.mac}`.localeCompare(`${b.mac}`);
      // Connected devices lead whatever the sort, mirroring the device
      // list: they can never fall past the display cap.
      if (devices.some((d) => d.connected)) {
        return [
          ...nearbySort(devices.filter((d) => d.connected)
            .map((d) => ({ ...d, connected: false }))).map(
            (d) => ({ ...d, connected: true })),
          ...nearbySort(devices.filter((d) => !d.connected)),
        ];
      }
      const out = [...devices];
      if (mode === 'name') {
        out.sort((a, b) => {
          const an = `${a.identity || ''}`.toLowerCase();
          const bn = `${b.identity || ''}`.toLowerCase();
          const au = an.startsWith('unknown'), bu = bn.startsWith('unknown');
          if (au !== bu) return au ? 1 : -1;
          return an.localeCompare(bn) || byMac(a, b);
        });
      } else if (mode === 'mac') {
        out.sort(byMac);
      } else if (mode === 'rssi') {
        out.sort((a, b) => ((b.rssi ?? -128) - (a.rssi ?? -128)) || byMac(a, b));
      } else {
        out.sort((a, b) =>
          `${b.last_seen}`.localeCompare(`${a.last_seen}`) || byMac(a, b));
      }
      return out;
    };
    const renderNearby = (devices) => {
      card.innerHTML = '';
      if (!devices.length) { card.appendChild(empty); return; }
      devices = nearbySort(devices);
      for (const d of devices.slice(0, 25)) {
        const row = document.createElement('div');
        row.className = 'row';
        const info = document.createElement('div');
        info.className = 'info';
        info.innerHTML = '<div class="name"></div><div class="desc"></div>';
        info.querySelector('.name').textContent =
          esphomeDeviceIdentity(d) +
          (d.rotating ? '  ' + esphomeText('(rotating address)') : '');
        if (d.connected) {
          // The devices this kiosk is actively serving a Home Assistant
          // connection for; accent, not a signal tier color.
          const link = document.createElement('span');
          link.style.cssText = 'background:var(--accent); ' +
            'color:var(--surface); border-radius:6px; padding:0 6px 1px; ' +
            'font-size:11.5px; margin-left:8px; white-space:nowrap';
          link.textContent = esphomeText('Connected');
          info.querySelector('.name').appendChild(link);
        }
        const seen = d.last_seen ? new Date(d.last_seen) : null;
        const age = seen ? Math.max(0, (Date.now() - seen) / 1000) : null;
        const ageText = age === null ? '' :
          age < 60 ? t('esphomeSecondsAgo', {count: Math.round(age)}) :
          age < 3600 ? t('esphomeMinutesAgo', {count: Math.round(age / 60)}) :
          t('esphomeHoursAgo', {count: Math.round(age / 3600)});
        // Same tiers as rssiTier in ble_identity.dart: -65 and up is
        // same-room, to -84 adjacent-room, below that edge of range.
        const rssi = d.rssi ?? -128;
        const tier = rssi >= -65 ? 'var(--ok)' :
          rssi >= -84 ? 'var(--warn)' : 'var(--error)';
        const desc = info.querySelector('.desc');
        desc.textContent = [
          d.mac,
          d.vendor && d.vendor !== d.identity ? d.vendor : null,
          '',
        ].filter((x) => x !== null).join('  ·  ');
        // A tag, not a dot: the number itself wears the tier color.
        // var(--surface) as the text keeps contrast in both themes (white
        // on the dark-toned light palette, near-black on the dark one).
        const tag = document.createElement('span');
        tag.style.cssText = `background:${tier}; color:var(--surface); ` +
          'border-radius:6px; padding:0 6px 1px; font-size:11.5px; ' +
          'white-space:nowrap';
        tag.textContent = `${d.rssi} dBm`;
        desc.appendChild(tag);
        desc.appendChild(document.createTextNode(`  ·  ${ageText}`));
        row.appendChild(info);
        card.appendChild(row);
      }
      if (devices.length > 25) {
        const more = document.createElement('div');
        more.className = 'desc';
        more.style.cssText = 'margin-top:8px';
        more.textContent = t('esphomeNearbyCount', {count: 25, total: devices.length});
        card.appendChild(more);
      }
    };
    const pollNearby = (results) => results?.btProxyNearby
      ? renderNearby(results.btProxyNearby.data?.devices || [])
      : api('/api/commands/btProxyNearby',
      { method: 'POST', body: '{}' }).then((r) => r.json())
      .then((res) => { if (document.getElementById('btproxy-nearby-card'))
        renderNearby(res.data?.devices || []); })
      .catch(() => {});

    // The connection budget under the toggle that spends it, mirroring
    // the device page: a hard Android-stack limit per proxy.
    if (byKey['btproxy.connections']?.value === true) {
      api('/api/commands/esphomeStatus', { method: 'POST', body: '{}' })
        .then((r) => r.json())
        .then((res) => {
          const slots = res.data?.connectionSlots || 0;
          const row = document.querySelector(
            '[data-key="btproxy.connections"]');
          if (!slots || !row) return;
          const note = document.createElement('div');
          note.style.cssText = 'display:flex; gap:8px; ' +
            'align-items:flex-start; margin:6px 0 10px; ' +
            'font-size:12.5px; color:var(--muted); line-height:1.5';
          note.innerHTML = '<svg width="15" height="15" ' +
            'viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
            'stroke-width="2" stroke-linecap="round" ' +
            'style="flex:none; margin-top:2px">' +
            '<circle cx="12" cy="12" r="9"/>' +
            '<path d="M12 8h.01M12 11.5V16"/></svg><span></span>';
          note.querySelector('span').textContent =
            t('esphomeSlots', {count: slots});
          row.insertAdjacentElement('afterend', note);
        })
        .catch(() => {});
    }
    if (window.__btNearbyTimer) clearInterval(window.__btNearbyTimer);
    watchUpdates(['bluetooth-nearby'], pollNearby, { owner: document.getElementById('btproxy-nearby-card') });
    // Flipping the sort re-orders the list now, not at the next poll.
    document.querySelector('[data-key="btproxy.nearby_sort"] select')
      ?.addEventListener('change', () => setTimeout(pollNearby, 50));
    pollNearby();

    // Required system permissions, the per-feature group the Voice
    // Satellite and Kiosk tabs carry. The grant dialog opens on the
    // device; the row polls until it lands, like the Kiosk rows.
    {
      const h = document.createElement('h2');
      h.className = 'card-title';
      h.textContent = esphomeText('Required system permissions');
      const permCard = document.createElement('div');
      permCard.className = 'card';
      // Two rows, two grants: the Bluetooth pair (a formality below
      // Android 12) and the location gate Android ties Bluetooth scanning
      // to on every version, beacons included (issues #240, #246).
      const makeRow = (name) => {
        const row = document.createElement('div');
        row.className = 'row';
        const info = document.createElement('div');
        info.className = 'info';
        info.innerHTML = '<div class="name"></div><div class="desc"></div>';
        info.querySelector('.name').textContent = name;
        info.querySelector('.desc').textContent = esphomeText('Checking...');
        row.appendChild(info);
        const stateEl = document.createElement('span');
        stateEl.style.whiteSpace = 'nowrap';
        row.appendChild(stateEl);
        permCard.appendChild(row);
        return { row, info, stateEl };
      };
      const pairRow = makeRow(esphomeText('Nearby devices'));
      const locRow = makeRow(esphomeText('Location'));
      // On the Bluetooth Proxy page, right above the Nearby devices group
      // whose list stays empty without them, the same place the device
      // page puts it. The page above is the fallback while the panel is
      // not there (the proxy row hidden).
      const nearbyHead = btPanel && [...btPanel.querySelectorAll('h2.card-title')]
        .find((x) => x.textContent === esphomeText('Nearby devices'));
      if (nearbyHead) {
        btPanel.insertBefore(h, nearbyHead);
        btPanel.insertBefore(permCard, nearbyHead);
      } else {
        (btPanel || root).append(h, permCard);
      }
      const readPerm = () => api('/api/commands/getSystemPermissions',
        { method: 'POST', body: '{}' }).then((r) => r.json())
        .then((res) => res.data || null).catch(() => null);
      const paintRow = ({ row, info, stateEl }, ok, held, missing) => {
        info.querySelector('.desc').textContent = ok === null
          ? esphomeText('Status unavailable.') : ok ? held : missing;
        stateEl.textContent = ok === null ? '' : ok ? esphomeText('Granted') : esphomeText('Missing');
        stateEl.style.color = ok ? 'var(--ok)' : 'var(--error)';
        row.querySelector('button')?.remove();
        if (ok !== false) return;
        const btn = document.createElement('button');
        btn.className = 'btn-ghost';
        btn.textContent = esphomeText('Grant on device');
        btn.style.cssText = 'flex-shrink:0;';
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try {
            // One request covers both rows: the device runs the whole
            // flow (pair dialog, location dialog, location settings
            // screen when the system switch is off).
            await api('/api/commands/requestOsPermissions', { method: 'POST',
              body: JSON.stringify(
                { which: ['bluetoothScan', 'bluetoothConnect'] }) });
          } catch (_) {}
          for (let i = 0; i < 30; i++) {
            await new Promise((r) => setTimeout(r, 2500));
            const now = await readPerm();
            if (now && now.bluetooth === true) { paint(now); return; }
          }
          btn.disabled = false;
        });
        row.appendChild(btn);
      };
      const paint = (perms) => {
        const p = perms === null ? null : perms;
        paintRow(pairRow, p === null ? null : p.bluetoothPair === true,
          esphomeText('The proxy can scan for nearby Bluetooth devices.'),
          esphomeText('Without this the proxy cannot scan for devices.'));
        paintRow(locRow,
          p === null ? null : p.location === true &&
            p.locationServicesOn !== false,
          esphomeText('Bluetooth scanning can hear beacons.'),
          p !== null && p.location === true
            ? esphomeText('Location is off in the device settings, so Bluetooth scanning finds nothing.')
            : esphomeText('Android only delivers Bluetooth scan results, beacons included, with Location granted. The proxy never reads the device position.'));
      };
      readPerm().then(paint);
    }
  }

  // ── Bluetooth adapter state ──────────────────────────────────────────
  // Whatever state the proxy itself is in, the tab reflects the device's
  // actual adapter: off means a notice above the Bluetooth Proxy section
  // and everything from there down inert until it comes back; the ESPHome
  // general rows above stay live (the entity server does not need the
  // radio). Module-level timer for the same reason as the nearby poll; a
  // settings re-render clears the markers, so the poll repaints.
  {
    const root = document.getElementById('tab-esphome');
    const paint = (on) => {
      root.querySelectorAll('.bt-inert')
        .forEach((el) => el.classList.remove('bt-inert'));
      const existing = root.querySelector('.bt-off-banner');
      if (on !== false) { existing?.remove(); return; }
      // Everything on the Bluetooth Proxy page; the ESPHome rows on the page
      // above stay live (the entity server does not need the radio).
      const panel = root.querySelector('.subpage[data-subpage="Bluetooth Proxy"]');
      if (!panel) { existing?.remove(); return; }
      panel.querySelectorAll(':scope > *').forEach((el) => {
        if (!el.classList.contains('bt-off-banner')) el.classList.add('bt-inert');
      });
      if (existing) return;
      panel.prepend(banner(
        esphomeText('Bluetooth is off. Turn it on to use the proxy.'),
        { className: 'bt-off-banner' }));
    };
    // A dead server right where its switch is, mirroring the device
    // page: without this the tab renders identically whether the server
    // runs or not (issue #240).
    const paintError = (message) => {
      let row = root.querySelector('.esphome-start-error');
      if (!message) { row?.remove(); return; }
      const text = t('esphomeStartFailed', {error: message});
      if (row) { row.querySelector('span').textContent = text; return; }
      row = document.createElement('div');
      row.className = 'esphome-start-error';
      row.style.cssText = 'display:flex; gap:8px; align-items:flex-start; ' +
        'margin:0 0 14px; font-size:13px; color:var(--error); line-height:1.5';
      row.innerHTML = '<svg width="15" height="15" viewBox="0 0 24 24" ' +
        'fill="none" stroke="currentColor" stroke-width="2" ' +
        'stroke-linecap="round" stroke-linejoin="round" ' +
        'style="flex:none; margin-top:2px">' +
        '<path d="M10.3 3.9 1.9 18a2 2 0 0 0 1.7 3h16.8a2 2 0 0 0 ' +
        '1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/>' +
        '<path d="M12 9v4M12 17h.01"/></svg><span></span>';
      row.querySelector('span').textContent = text;
      const firstCard = root.querySelector('.card');
      if (firstCard) firstCard.insertAdjacentElement('afterend', row);
      else root.appendChild(row);
    };
    // A pushed update carries both reads; only the first paint asks.
    const pollError = (results) => (results?.esphomeStatus
      ? Promise.resolve(results.esphomeStatus)
      : api('/api/commands/esphomeStatus', { method: 'POST', body: '{}' }).then((r) => r.json()))
      .then((res) => paintError(res.data?.startError || null))
      .catch(() => {});
    pollError();

    const poll = (results) => (results?.bluetoothAdapterOn
      ? Promise.resolve(results.bluetoothAdapterOn)
      : api('/api/commands/bluetoothAdapterOn', { method: 'POST', body: '{}' }).then((r) => r.json()))
      .then((res) => {
        if (res && res.data && typeof res.data.on === 'boolean') {
          paint(res.data.on);
        }
      })
      .catch(() => {});
    const startAdapterPoll = () => {
      if (window.__btAdapterTimer) clearInterval(window.__btAdapterTimer);
      watchUpdates(['bluetooth'], (results) => Promise.all([poll(results), pollError(results)]), { owner: root.querySelector('[data-key="btproxy.enabled"]') });
      poll();
    };
    // Scanning cannot work at all on this build (a Facebook Portal on
    // Android 9: no Bluetooth LE feature declared, so Android never starts
    // its GATT service): the master switch renders off and disabled with
    // the reason, mirroring the device page, and the adapter banner stays
    // away since no adapter state would change anything. The start-error
    // poll keeps running: the entity server is unaffected.
    api('/api/commands/getBleSupport', { method: 'POST', body: '{}' })
      .then((r) => r.json())
      .then((res) => {
        if (!(res && res.data && res.data.supported === false)) {
          startAdapterPoll();
          return;
        }
        const row = root.querySelector('[data-key="btproxy.enabled"]');
        const input = row?.querySelector('.switch input');
        if (input) { input.checked = false; input.disabled = true; }
        if (row && !root.querySelector('.ble-unsupported-note')) {
          const div = document.createElement('div');
          div.className = 'row ble-unsupported-note';
          div.style.cssText = 'font-size:12.5px; color:var(--muted);';
          div.textContent = esphomeText(res.data.hint || 'Not available on this device.');
          row.insertAdjacentElement('afterend', div);
        }
        if (window.__btAdapterTimer) clearInterval(window.__btAdapterTimer);
        watchUpdates(['bluetooth'], pollError, { owner: root.querySelector('[data-key="esphome.enabled"]') });
      })
      .catch(startAdapterPoll);
  }

  // ── Lockdown Mode note ────────────────────────────────────────────────
  // The gesture and toggle rows carry their own descriptions; this only
  // states what the rows cannot: the side effects. Last on the tab, under
  // the permissions group.
  {
    const note = document.createElement('div');
    note.className = 'group-note';
    note.textContent =
kioskText('Lockdown Mode makes the dashboard non-interactive, arms every ' +
      'Kiosk Mode protection without changing your Kiosk Mode settings, ' +
      'and mutes wake word detection while it is on. With the System UI ' +
      'guard enabled (above), the notification shade and recents are ' +
      'blocked too. Home Assistant gets a Lockdown mode switch over ' +
      'ESPHome.');
    document.getElementById('tab-lockdown').appendChild(note);
  }
  // The master fader tops the Audio Volume card, mirroring the device: the
  // live device volume, not a setting, so it is hand-built over the
  // getVolume/setVolume commands.
  prependMasterVolumeRow();

  // ── Screen & Audio hand-built rows ────────────────────────────────────
  // The capture-tuning card and the audio device pickers, mirroring the
  // device page: Audio Devices between the volume mixer and the Microphone
  // settings group.
  {
    const root = document.getElementById('tab-screenaudio');
    // The capture rows are on a second-level page now, so the card is found
    // inside its panel and the group's place on this page is the entry row.
    const micCard = [...root.querySelectorAll('.card')]
      .find((c) => c.querySelector('[data-key="audio.mic_gain_db"]'));
    const micEntry = root
      .querySelector('[data-subpage-entry="Microphone settings"]')
      ?.closest('.card');
    const wakeWordOn = byKey['wake_word.enabled']?.value !== false;
    if (micCard) {
      // The warning the device shows under the group's heading. Same words,
      // same place: between the heading and the card, not a row inside it.
      const note = document.createElement('div');
      note.style.cssText =
        'font-size:12.5px; color:var(--muted); margin:-6px 20px 10px';
      note.textContent = screenAudioText(MIC_GROUP_NOTE);
      micCard.before(note);
      // AGC hides the gain slider, but the row is built either way and
      // simply kept out of view, so flipping the switch can reveal it in
      // place instead of reloading the whole tab (see save()).
      if (!micCard.querySelector('[data-key="audio.mic_gain_db"]')) {
        const gain = (state.settings || [])
          .find((o) => o.key === 'audio.mic_gain_db');
        if (gain) {
          const gainRow = settingRow(gain);
          gainRow.style.display = 'none';
          micCard.appendChild(gainRow);
        }
      }
      // The capture channel of a multichannel microphone, then the live
      // capture level under the gain it verifies - mirroring the device's
      // Microphone settings rows in that order. Only with detection on:
      // with it off the device never opens the microphone.
      if (wakeWordOn) await updateMicChannelRow();
      if (wakeWordOn) micCard.appendChild(micLevelRow());
    }
    // Microphone / speaker pickers, hand-built because their options are
    // live hardware. Their own card so the mixer card stays a mixer.
    const devCard = document.createElement('div');
    devCard.className = 'card';
    await appendAudioDeviceRows(devCard, wakeWordOn);
    if (devCard.children.length) {
      const devHeading = document.createElement('h2');
      devHeading.className = 'card-title';
      devHeading.textContent = screenAudioText('Audio Devices');
      // Between the volume mixer and the row opening Microphone settings,
      // mirroring the device page.
      if (micEntry) micEntry.before(devHeading, devCard);
      else root.append(devHeading, devCard);
    }
  }
  updateBrightnessGrantNotices();
  updateAmbientDisplayNotice();
  // Awaited: the panels below read state.cameraPresent from it.
  await updateNoCameraNotice();
  await updateCameraFacingsRow();
  await updateCameraGrantNotice();
  updateCameraAnalysisNotice();
  updateCameraSnapshotPanel();
  updateMotionCameraRows();
  updateFaceRows();
  updateProximityRows();
  updateDimModeNotice();
  updateAdaptiveBrightnessRows();
  updateAdaptiveVolumeRows();
  updateClockNightRows();
  updateScreenOffAdminNotice();
  updateAutoReloadOverlayNotice();
  updateImmichValidateRow();
  updateMaValidateRow();
  updateSendspinPairingRow();
  updatePlayerRow();
  updateSonosPage();
  updateMusicLibraryPage();
  // The Fleet Management tab, hand-built from the fleetStatus command.
  await renderFleetPage();
  // The Intercom tab: the definition rows the generic renderer drew,
  // decorated from the intercomStatus command (the key box, the ring
  // sound picker, the live call and the roster).
  await renderIntercomPage();
  decorateAnnouncementsPage();
  // The Alarms tab: the list and the Set an alarm button over the
  // Defaults rows, from the alarmsStatus command, and the tone picker.
  await renderAlarmsPage();
  // The Calendar tab: Open on the kiosk and the Calendars card over the
  // Display and Kiosk rows.
  renderCalendarPage();
  // The To-do tab: the Lists card over the Display, Editing and Kiosk
  // rows.
  renderTodoPage();
  renderUsersPage();
  // The Timers tab: the timers themselves over the definition rows and
  // the Voice timers group under them.
  await renderTimersPage();

  const tlsPanel = document.querySelector('#tab-device .subpage[data-subpage="TLS"]');
  if (tlsPanel) renderTlsSettings(tlsPanel);

  // Mirror of the device's Access card, under the Remote Administration
  // group on the Device tab. Here the address is simply where this page
  // came from.
  {
    const tab = document.getElementById('tab-device');
    const root = tab.querySelector('.subpage[data-subpage="Remote Administration"]')
      || document.getElementById('device-settings');
    const heading = document.createElement('h2');
    heading.className = 'card-title';
    heading.textContent = deviceText('Access');
    const card = document.createElement('div');
    card.className = 'card';
    card.appendChild(readOnlyRow(deviceText('Admin address'),
      deviceText('Open this address in a browser on your computer.'),
      `${location.protocol}//${location.host}`));
    root.append(heading, card);
    // The same admin by name (issue #470), once the device says what it
    // answers to: the Hostname setting, or the device name as a DNS
    // label. With an imported certificate, the name it covers instead
    // (issue #833). Nothing while it has no name.
    cmd('fleet').then((r) => {
      const url = r?.ok ? r.data?.hostUrl : null;
      if (url && card.isConnected) {
        card.appendChild(readOnlyRow(deviceText('By name'),
          r.data.certificateName
            ? deviceText('The same address by the name on its certificate.')
            : deviceText('The same address by hostname, on networks that resolve .local names.'),
          url));
      }
    }).catch(() => {});
  }

  // ── Kiosk Satellite Service page ──────────────────────────────────────
  // Mirror of the device's page: the service's live status and what it is
  // running for above its one setting, the grants it needs below.
  {
    const panel = document.querySelector(
      '#tab-device > .subpage[data-subpage="Kiosk Satellite Service"]');
    if (panel) renderServicePage(panel);
  }

  // ── Permissions (issue #156) ──────────────────────────────────────────
  // The device's Settings -> Device group, mirrored. Three states, not the
  // two the per-feature groups use: a flat granted/missing list paints half
  // the rows red on any setup that does not use every feature, so a grant
  // nothing currently needs stays muted and merely informative while still
  // being grantable ahead of time. Granting happens on the tablet either
  // way - Android has no way to accept on someone's behalf - so each button
  // opens the dialog there and the row polls until it lands.
  {
    // Last on the page: this answers "what does the app use, and where do I
    // stand", which is a footnote to the settings above rather than one of
    // them. Its own container, cleared here, because render() only clears
    // the settings one.
    const root = document.getElementById('device-permissions');
    root.innerHTML = '';
    const on = (k) => byKey[k]?.value === true;
    const ROWS = permissionSpecs(on, (k) => byKey[k]?.value);

    const readAll = async () => {
      const out = {};
      try {
        const res = await cmd('getSystemPermissions');
        Object.assign(out, res.data || {});
      } catch (_) {}
      try {
        const g = await cmd('hasUiGuard');
        out.uiGuard = g.data === true;
      } catch (_) {}
      if (isHeadless()) {
        try {
          const b = await cmd('getHardwareButtons');
          out.hardwareButtons = b.data?.listening === true;
          out.hardwareButtonsOn = b.data?.switchedOn === true;
        } catch (_) {}
      }
      return out;
    };

    const heading = document.createElement('h2');
    heading.className = 'card-title';
    heading.textContent = deviceText('Permissions Manager');
    const card = document.createElement('div');
    card.className = 'card';
    root.append(heading, card);
    // The explanation reads as the group's first row rather than floating
    // text under the heading, matching the in-card notes elsewhere.
    const note = document.createElement('div');
    note.className = 'row';
    note.style.cssText = 'font-size:12.5px; color:var(--muted);';
    note.textContent =
      deviceText('Grants are given on the device, so each button opens an Android '
      + 'dialog or settings screen there. Some brands add their own battery '
      + 'or autostart manager on top, which Android cannot report.');
    card.appendChild(note);

    const rendered = ROWS.map((spec) => {
      const row = document.createElement('div');
      row.className = 'row';
      const info = document.createElement('div');
      info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = deviceText(spec.name);
      info.querySelector('.desc').textContent = deviceText('Checking...');
      row.appendChild(info);
      const state = document.createElement('span');
      state.style.whiteSpace = 'nowrap';
      row.appendChild(state);
      card.appendChild(row);
      return { spec, row, info, state };
    });

    const paint = (all) => {
      for (const { spec, row, info, state } of rendered) {
        const ok = all[spec.key] === true;
        const unknownState = all[spec.key] === undefined;
        // A spec text may be a function of the full payload (the Bluetooth
        // row words its "missing" by what actually blocks it).
        const text = (t) => deviceText(typeof t === 'function' ? t(all) : t);
        // The device has no screen for the grant: the adb command stands
        // in for the button, and the row is not an error nobody can fix.
        const noScreen = !ok && (isHeadless()
          ? !!spec.adb
          : spec.requestable && all[spec.requestable] === false);
        info.querySelector('.desc').textContent = unknownState
          ? deviceText('Status unavailable.')
          : noScreen ? deviceText(adbHint(spec, all))
          : text(ok ? spec.held : (spec.needed ? spec.missing : spec.idle));
        state.textContent = unknownState ? ''
          : ok ? deviceText('Granted') : noScreen ? deviceText('Not offered')
          : (spec.needed ? deviceText('Missing') : deviceText('Not granted'));
        state.style.color = ok ? 'var(--ok)'
          : spec.needed && !noScreen ? 'var(--error)' : 'var(--muted)';
        row.querySelector('button')?.remove();
        if (ok || unknownState || noScreen) continue;
        const btn = document.createElement('button');
        btn.className = 'btn-ghost';
        btn.textContent = spec.guard ? deviceText('Open settings on device') : deviceText('Grant on device');
        btn.style.cssText = 'flex-shrink:0;';
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try {
            if (spec.guard) {
              await api('/api/commands/openUiGuardSettings',
                { method: 'POST', body: '{}' });
            } else {
              // ask is one name or a list (the Bluetooth pair shares a row).
              await api('/api/commands/requestOsPermissions', { method: 'POST',
                body: JSON.stringify({ which: [].concat(spec.ask) }) });
            }
          } catch (_) {}
          // The grant happens on the tablet; keep re-reading until it lands
          // so the row flips by itself.
          paint(await readAll());
        });
        row.appendChild(btn);
      }
    };
    readAll().then(paint);
    watchUpdates(['service'], () => readAll().then(paint), { owner: card });
  }

  // ── Voice Satellite ───────────────────────────────────────────────────
  // Its own page under Home Assistant, gated the same way;
  // loadVsPermissions() appends the permissions card.
  {
    const root = document.getElementById('tab-voicesatellite');
    root.innerHTML = '';
    // The chime rows' sound pickers, uploads and previews, on either
    // runtime's Chimes page and, for the timer sound, on the Timers page.
    // A row is mounted once: the Timers page is drawn whatever this page
    // shows, so its row is mounted first and skipped after.
    const soundSelectors = [];
    const mountChimeRows = () => {
      for (const kind of ['wake', 'done', 'error', 'alert', 'announce']) {
        const key = `voice_chimes.${kind}`;
        const row = document.querySelector(`[data-key="${key}"]`);
        if (!row || !byKey[key] || row.classList.contains('chime-row')) continue;
        row.classList.add('chime-row');
        const sound = attachSoundSelect(row, byKey[key]);
        soundSelectors.push(sound);
        const controls = document.createElement('div');
        controls.className = 'chime-controls';
        const preview = document.createElement('button');
        preview.className = 'btn-ghost chime-icon';
        paintChimePreview(preview, false);
        preview.addEventListener('click', async () => {
          if (chimePreviewBusy) return;
          chimePreviewBusy = true;
          preview.disabled = true;
          const stop = chimePreview === preview;
          try {
            await cmd('stopSound', {id: 'voice-preview'});
            resetChimePreview();
            if (stop || !preview.isConnected) return;
            chimePreview = preview;
            paintChimePreview(preview, true);
            const result = await cmd('previewVoiceChime', {kind});
            if (!result.ok) throw new Error();
          } catch (_) {
            resetChimePreview();
            alert(voiceText('Could not play the sound.'));
          } finally {
            preview.disabled = false;
            chimePreviewBusy = false;
          }
        });
        controls.append(sound.sel, preview);
        row.appendChild(controls);
        attachSoundUpload(row, {
          write: sound.write,
          refresh: () => Promise.all(soundSelectors.map((selector) => selector.refresh())),
        }, {inline: true});
      }
    };
    mountChimeRows();
    let status = {};
    try {
      status = (await (await api('/api/commands/haStatus', { method: 'POST', body: '{}' })).json()).data || {};
    } catch (_) {}
    if (!status.connected) {
      const card = document.createElement('div');
      card.className = 'card';
      card.appendChild(readOnlyRow(voiceText('Home Assistant not connected'),
        voiceText('Validate the connection under Home Assistant Setup first.'), ''));
      root.appendChild(card);
    } else if (byKey['voice.runtime']?.value === 'native') {
      // Native: the kiosk is the satellite. The page is the settings plus
      // what renderNativeVs adds, the integration's live rows never show.
      render(root, ['Voice Satellite'].filter((c) => (byCat[c] || []).length));
      mountChimeRows();
      mountWakeActivations(root);
      renderNativeVs(root, byKey).catch((error) => console.warn('Voice Satellite page failed', error));
    } else if (!(byCat['Voice Satellite'] || []).length || !(await (async () => {
      try {
        const vs = await (await api('/api/commands/haDetectVoiceSatellite', { method: 'POST', body: '{}' })).json();
        return vs.ok && vs.data === true;
      } catch (_) { return false; }
    })())) {
      // Not installed: say what Voice Satellite is and hand over the HACS
      // button (default repository), mirroring the device page.
      const card = document.createElement('div');
      card.className = 'card';
      card.appendChild(readOnlyRow(voiceText('Voice Satellite is not installed in Home Assistant'),
        t('voiceInstallHelp'), ''));
      const wrap = document.createElement('div');
      wrap.style.cssText = 'padding:16px; text-align:center';
      const a = document.createElement('a');
      a.href = ((byKey['ha.url']?.value || '').trim().replace(/\/$/, '')) + '/hacs/repository/1159616380';
      a.target = '_blank';
      a.rel = 'noreferrer';
      const img = document.createElement('img');
      img.src = 'data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIGhlaWdodD0iNDAiIGFyaWEtbGFiZWw9Ik9wZW4gSEFDUyByZXBvc2l0b3J5IG9uIE15IEhvbWUgQXNzaXN0YW50IiBzdHlsZT0iYm9yZGVyLXJhZGl1czoyNHB4O3dpZHRoOmF1dG8iIHZpZXdCb3g9IjAgMCA2OTcgOTYiPjx0aXRsZT5PcGVuIEhBQ1MgcmVwb3NpdG9yeSBvbiBNeSBIb21lIEFzc2lzdGFudDwvdGl0bGU+PHJlY3Qgd2lkdGg9IjY5NyIgaGVpZ2h0PSI5NiIgZmlsbD0iIzE4YmNmMiIgcng9IjQ4Ii8+PHBhdGggZmlsbD0iI2ZmZiIgZD0iTTUzLjI3IDYwLjZjNi45NiAwIDExLjkyLTUuMDIgMTEuOTItMTIuMDkgMC03LjEtNC45Ni0xMi4xMy0xMi4wMi0xMi4xMy03LjA0IDAtMTIgNC45OS0xMiAxMi4xMyAwIDcuMDcgNC45OSAxMi4wOSAxMi4xIDEyLjA5bTAtNC4xOWMtNC4zNiAwLTcuNDEtMy4yOC03LjQxLTcuOSAwLTQuNjYgMy4wMi03Ljk0IDcuMzEtNy45NCA0LjMyIDAgNy4zMyAzLjI4IDcuMzMgNy45NCAwIDQuNjItMi45OCA3LjktNy4yMyA3LjltMTYuMzEgMy43OWg0LjU5di03Ljc3aDQuNDljNC43MiAwIDguMDctMy4yOSA4LjA3LTcuODcgMC00LjU5LTMuNDgtNy44OC04LjQ0LTcuODRsLTQuNjYuMDNoLTQuMDVabTguNjEtMTkuMjZjMi4yOC0uMDQgMy44OSAxLjQ3IDMuODkgMy42MiAwIDIuMTQtMS40OCAzLjY1LTMuNTIgMy42NWgtNC4zOXYtNy4yN1pNOTAuNDUgNjAuMmgxNC45OHYtNC4xOUg5NS4wNHYtNS42Nmg4Ljg0di00LjA5aC04Ljg0di01LjMyaDEwLjI1di00LjE5SDkwLjQ1Wm0yMC40IDAgNC41OS4wM1Y0NC4xMkwxMjcuMSA2MC4yaDQuNTZWMzYuNzVoLTQuNTZ2MTUuODFsLTExLjQ2LTE1LjgxaC00Ljc5Wm0zNS4yMSAwIDQuNTkuMDN2LTkuOTFoMTAuODV2OS44OGg0LjU5VjM2Ljc1aC00LjU5djkuMzVoLTEwLjg1di05LjM1bC00LjU5LS4wM1ptMjMuNTIgMGg0Ljg2bDEuOTctNS4xNmg5LjcybDEuOTcgNS4xNmg0Ljg2bC05LjI0LTIzLjQ1aC00LjlabTguMzctOS4yMSAzLjMyLTguNjUgMy4zMiA4LjY1Wm0yNy45OCA5LjYxYzQuODUgMCA4Ljg3LTIuODEgMTAuNTUtNi45M2wtNC4yNi0xLjU0Yy0xLjE3IDIuNTQtMy4zNSA0LjMyLTYuMjMgNC4zMi00LjE1IDAtNy4xLTMuMjktNy4xLTcuOTggMC00LjY1IDIuOTItNy45MyA3LTcuOTMgMi43OCAwIDUuMDkgMS42NCA2LjI3IDQuMTJsNC4yNS0xLjU4Yy0xLjcxLTMuOTktNS42OS02LjczLTEwLjUyLTYuNzMtNi44NyAwLTExLjY5IDUuMDItMTEuNjkgMTIuMTIgMCA3LjExIDQuODYgMTIuMTMgMTEuNzMgMTIuMTNtMjIuNDcgMGM1LjQ2IDAgOC41NS0yLjc1IDguNTUtNi45MyAwLTMuMTItMi4zMi01LjktNi4zNy02LjlMMjI3LjUgNDZjLTEuNzQtLjQ0LTIuODEtMS4yNC0yLjgxLTIuNzIgMC0xLjg0IDEuMzQtMi45NSAzLjU4LTIuOTUgMi4xOCAwIDMuNjUgMS4yNCA0LjE5IDIuNzVsNC40NS0xLjM3Yy0xLjI0LTMuMjktNC4wMi01LjM2LTguNTEtNS4zNi01LjM2IDAtOC40IDIuNjEtOC40IDcuMDMgMCAzLjQ5IDIuMzQgNS43IDUuNzkgNi41N2wzLjA1LjhjMi4wOC41MSAzLjMyIDEuNTQgMy4zMiAzLjAyIDAgMS43MS0xLjY1IDIuODgtNC4wMiAyLjg1LTIuMjUtLjA0LTMuNzYtMS4yOC00LjMzLTIuODJsLTQuNDggMS4zNGMuNjcgMi44OCA0LjMyIDUuNDYgOS4wNyA1LjQ2bTIxLjc4LS40aDQuNTl2LTguMzFoMy41Mmw0Ljc5IDguMzFoNS4xOWwtNS40My05LjExYzIuNzItMS4yMSA0LjQ5LTMuNjkgNC40OS02Ljc3IDAtNC40NS0zLjQ4LTcuNjQtOC40NC03LjZsLTQuNjYuMDNoLTQuMDVabTguNTEtMTkuMjZjMi4yOCAwIDMuODggMS4zNyAzLjg4IDMuMzggMCAxLjk4LTEuNiAzLjM4LTMuNjUgMy4zOGgtNC4xNXYtNi43NlptMTMuNzcgMTkuMjZoMTQuOTd2LTQuMTloLTEwLjM4di01LjY2aDguODR2LTQuMDloLTguODR2LTUuMzJoMTAuMjV2LTQuMTloLTE0Ljg0Wm0yMC40IDBoNC41OXYtNy43N2g0LjQ5YzQuNzIgMCA4LjA3LTMuMjkgOC4wNy03Ljg3IDAtNC41OS0zLjQ4LTcuODgtOC40NC03Ljg0bC00LjY2LjAzaC00LjA1Wm04LjYxLTE5LjI2YzIuMjgtLjA0IDMuODggMS40NyAzLjg4IDMuNjIgMCAyLjE0LTEuNDcgMy42NS0zLjUxIDMuNjVoLTQuMzl2LTcuMjdabTIyLjk4IDE5LjY2YzYuOTcgMCAxMS45Mi01LjAyIDExLjkyLTEyLjA5IDAtNy4xLTQuOTUtMTIuMTMtMTIuMDItMTIuMTMtNy4wNCAwLTEyIDQuOTktMTIgMTIuMTMgMCA3LjA3IDUgMTIuMDkgMTIuMSAxMi4wOW0wLTQuMTljLTQuMzYgMC03LjQxLTMuMjgtNy40MS03LjkgMC00LjY2IDMuMDItNy45NCA3LjMxLTcuOTQgNC4zMiAwIDcuMzMgMy4yOCA3LjMzIDcuOTQgMCA0LjYyLTIuOTggNy45LTcuMjMgNy45bTI0LjE5IDQuMTljNS40NiAwIDguNTQtMi43NSA4LjU0LTYuOTMgMC0zLjEyLTIuMzEtNS45LTYuMzctNi45bC0zLjA4LS43N2MtMS43NC0uNDQtMi44MS0xLjI0LTIuODEtMi43MiAwLTEuODQgMS4zNC0yLjk1IDMuNTgtMi45NSAyLjE4IDAgMy42NSAxLjI0IDQuMTkgMi43NWw0LjQ1LTEuMzdjLTEuMjQtMy4yOS00LjAyLTUuMzYtOC41LTUuMzYtNS4zNiAwLTguNDEgMi42MS04LjQxIDcuMDMgMCAzLjQ5IDIuMzQgNS43IDUuNzkgNi41N2wzLjA1LjhjMi4wOC41MSAzLjMyIDEuNTQgMy4zMiAzLjAyIDAgMS43MS0xLjY0IDIuODgtNC4wMiAyLjg1LTIuMjUtLjA0LTMuNzUtMS4yOC00LjMyLTIuODJsLTQuNDkgMS4zNGMuNjcgMi44OCA0LjMyIDUuNDYgOS4wOCA1LjQ2bTEzLjEzLS40aDQuNTlWMzYuNzVoLTQuNTlabTE1LjMxIDBoNC41OVY0MC45NGg3di00LjE5aC0xOC42M3Y0LjE5aDcuMDRabTI1Ljk5LjRjNi45NyAwIDExLjkzLTUuMDIgMTEuOTMtMTIuMDkgMC03LjEtNC45Ni0xMi4xMy0xMi4wMy0xMi4xMy03LjAzIDAtMTEuOTkgNC45OS0xMS45OSAxMi4xMyAwIDcuMDcgNC45OSAxMi4wOSAxMi4wOSAxMi4wOW0wLTQuMTljLTQuMzUgMC03LjQtMy4yOC03LjQtNy45IDAtNC42NiAzLjAxLTcuOTQgNy4zLTcuOTQgNC4zMiAwIDcuMzQgMy4yOCA3LjM0IDcuOTQgMCA0LjYyLTIuOTggNy45LTcuMjQgNy45bTE2LjMyIDMuNzloNC41OXYtOC4zMWgzLjUxbDQuOCA4LjMxaDUuMTlsLTUuNDMtOS4xMWMyLjcxLTEuMjEgNC40OS0zLjY5IDQuNDktNi43NyAwLTQuNDUtMy40OC03LjY0LTguNDQtNy42bC00LjY2LjAzaC00LjA1Wm04LjUxLTE5LjI2YzIuMjcgMCAzLjg4IDEuMzcgMy44OCAzLjM4IDAgMS45OC0xLjYxIDMuMzgtMy42NSAzLjM4aC00LjE1di02Ljc2Wm0xOS43NiAxOS4yNmg0LjU5di05LjkybDguMzEtMTMuNTNoLTUuMjNsLTUuMzkgOS4wMS01LjM2LTkuMDFoLTUuMjNsOC4zMSAxMy41N1ptMzUuNzEuNGM2Ljk3IDAgMTEuOTMtNS4wMiAxMS45My0xMi4wOSAwLTcuMS00Ljk2LTEyLjEzLTEyLjAzLTEyLjEzLTcuMDMgMC0xMS45OSA0Ljk5LTExLjk5IDEyLjEzIDAgNy4wNyA0Ljk5IDEyLjA5IDEyLjA5IDEyLjA5bTAtNC4xOWMtNC4zNSAwLTcuNC0zLjI4LTcuNC03LjkgMC00LjY2IDMuMDEtNy45NCA3LjMtNy45NCA0LjMyIDAgNy4zNCAzLjI4IDcuMzQgNy45NCAwIDQuNjItMi45OCA3LjktNy4yNCA3LjltMTYuMzIgMy43OSA0LjU5LjAzVjQ0LjEybDExLjY1IDE2LjA4aDQuNTZWMzYuNzVoLTQuNTZ2MTUuODFsLTExLjQ1LTE1LjgxaC00Ljc5WiIvPjxnIHN0eWxlPSJ0cmFuc2Zvcm06dHJhbnNsYXRlKDIwMHB4LDApIj48cmVjdCB3aWR0aD0iMTM3IiBoZWlnaHQ9IjY0IiB4PSIzNDQiIHk9IjE2IiBmaWxsPSIjZjJmNGY5IiByeD0iMzIiLz48cGF0aCBmaWxsPSIjMThiY2YyIiBkPSJNMzk0LjQxOSAzNy4wNDdWNjAuNWgtNC4yOTdWNDYuNzk3TDM4NC43MTYgNjAuNWgtNC4xNTdsLTUuMzQzLTEzLjU5NFY2MC41aC00LjE4OFYzNy4wNDdoNC4xODhsNy40MjIgMTguMzYgNy40ODQtMTguMzZ6bTkuMzY1IDAgNS4zNDQgOS44OSA1LjM0NC05Ljg5aDQuNzY2bC03Ljk2OSAxNC4xNFY2MC41aC00LjM5MXYtOS4zMTJsLTguMDMxLTE0LjE0MXpNNDU3IDYwYzAgMS42NS0xLjM1IDMtMyAzaC0yNGMtMS42NSAwLTMtMS4zNS0zLTN2LTljMC0xLjY1Ljk1LTMuOTUgMi4xMi01LjEybDEwLjc2LTEwLjc2YTMgMyAwIDAgMSA0LjI0IDBsMTAuNzYgMTAuNzZjMS4xNyAxLjE3IDIuMTIgMy40NyAyLjEyIDUuMTJ6Ii8+PHBhdGggZmlsbD0iI2YyZjRmOSIgc3Ryb2tlPSIjZjJmNGY5IiBkPSJNNDQyIDQ1LjVhMiAyIDAgMSAwIDAtNCAyIDIgMCAwIDAgMCA0WiIvPjxwYXRoIGZpbGw9IiNmMmY0ZjkiIHN0cm9rZT0iI2YyZjRmOSIgc3Ryb2tlLW1pdGVybGltaXQ9IjEwIiBkPSJNNDQ5LjUgNTMuNWEyIDIgMCAxIDAgMC00IDIgMiAwIDAgMCAwIDRaTTQzNC41IDU3LjVhMiAyIDAgMSAwIDAtNCAyIDIgMCAwIDAgMCA0WiIvPjxwYXRoIGZpbGw9Im5vbmUiIHN0cm9rZT0iI2YyZjRmOSIgc3Ryb2tlLW1pdGVybGltaXQ9IjEwIiBzdHJva2Utd2lkdGg9IjIuMjUiIGQ9Ik00NDIgNDMuNDhWNjNsLTcuNS03LjVNNDQ5LjUgNTEuNDZsLTcuNDEgNy40MSIvPjwvZz48L3N2Zz4=';
      img.height = 40;
      img.alt = voiceText('Open HACS repository');
      a.appendChild(img);
      wrap.appendChild(a);
      card.appendChild(wrap);
      const learn = document.createElement('div');
      learn.style.cssText = 'padding:16px; font-size:13.5px; color:var(--muted); text-align:center';
      learn.innerHTML =
        '<svg viewBox="0 0 24 24" style="width:15px;height:15px;vertical-align:-2px;margin-right:4px;fill:var(--primary)">' +
        '<path d="M12 0C5.37 0 0 5.37 0 12c0 5.31 3.435 9.795 8.205 11.385.6.105.825-.255.825-.57 0-.285-.015-1.23-.015-2.235-3.015.555-3.795-.735-4.035-1.41-.135-.345-.72-1.41-1.23-1.695-.42-.225-1.02-.78-.015-.795.945-.015 1.62.87 1.845 1.23 1.08 1.815 2.805 1.305 3.495.99.105-.78.42-1.305.765-1.605-2.67-.3-5.46-1.335-5.46-5.925 0-1.305.465-2.385 1.23-3.225-.12-.3-.54-1.53.12-3.18 0 0 1.005-.315 3.3 1.23.96-.27 1.98-.405 3-.405s2.04.135 3 .405c2.295-1.56 3.3-1.23 3.3-1.23.66 1.65.24 2.88.12 3.18.765.84 1.23 1.905 1.23 3.225 0 4.605-2.805 5.625-5.475 5.925.435.375.81 1.095.81 2.22 0 1.605-.015 2.895-.015 3.3 0 .315.225.69.825.57A12.02 12.02 0 0 0 24 12c0-6.63-5.37-12-12-12z"/></svg>' +
        '<a href="https://github.com/jxlarrea/voice-satellite-card-integration" target="_blank" rel="noreferrer" style="color:var(--primary)"></a>';
      learn.prepend(document.createTextNode(voiceText('Learn more about ')));
      learn.querySelector('a').textContent = voiceText('Voice Satellite on Github');
      card.appendChild(learn);
      root.appendChild(card);
    } else {
      // render() clears the container, so it goes first: it leaves the
      // General card's place empty, an entry row for each second-level page,
      // and the panels behind them. Appearance is listed by hand because no
      // setting declares it — its rows are all live entity controls, which
      // renderVsControls then puts into both panels.
      render(root, ['Voice Satellite'].filter((c) => (byCat[c] || []).length),
        { extra: ['Appearance'] });
      // Match the kiosk's page order: Wake Word, Appearance, Chimes.
      const appearanceEntry = root.querySelector('[data-subpage-entry="Appearance"]')?.closest('.card');
      const chimesEntry = root.querySelector('[data-subpage-entry="Chimes"]')?.closest('.card');
      if (appearanceEntry && chimesEntry) appearanceEntry.after(chimesEntry);
      // Wake word diagnostics stays where render() puts it, right under Wake
      // Word: its setting follows the Wake Word ones in the schema. (The
      // kiosk opens it from the tester's group, which is kiosk-only.)
      mountChimeRows();
      mountWakeActivations(root);
      // Still on the integration's engine: the way to native, on top.
      root.prepend(vsMigrationNotice());
      renderVsControls(root).catch((error) => console.warn('Voice Satellite controls failed', error));
    }
  }

  // ── Home Assistant ────────────────────────────────────────────
  // The connection card is the gate: base URL, token, a Validate row.
  // Everything else (the dashboard picker, kiosk mode, theme, Voice
  // Satellite) appears only after this run's connection check passed,
  // mirroring the device's settings page exactly.
  {
    const root = document.getElementById('tab-homeassistant');
    root.innerHTML = '';
    const ha = byCat['Home Assistant'] || [];
    const connCard = document.createElement('div');
    connCard.className = 'card';
    ha.filter((s) => s.key === 'ha.url' || s.key === 'ha.token')
      .forEach((s) => connCard.appendChild(settingRow(s)));
    const vrow = readOnlyRow(haText('Validate connection'), '', '');
    vrow.querySelector('span').remove();
    const vbtn = document.createElement('button');
    vbtn.className = 'btn-ghost';
    vbtn.textContent = haText('Validate');
    vrow.appendChild(vbtn);
    connCard.appendChild(vrow);
    // Secure context proxy, below Validate — hand-built here exactly like
    // the device's connection card: the switch derives its enabled state
    // from the URL scheme (https needs no proxy, so it sits disabled and
    // off; plain http enables it, validation turns it on with a modal).
    const spSetting = settings.find((s) => s.key === 'browser.secure_proxy');
    // A device without a screen has no page that needs a secure context.
    if (!isHeadless()) {
      const urlVal = (ha.find((s) => s.key === 'ha.url')?.value || '').trim();
      const spu = (() => { try { return new URL(urlVal); } catch (_) { return null; } })();
      const spHttp = spu && spu.protocol === 'http:'
        && spu.hostname !== 'localhost' && spu.hostname !== '127.0.0.1';
      const spRow = document.createElement('div');
      spRow.className = 'row';
      const spInfo = document.createElement('div');
      spInfo.className = 'info';
      spInfo.innerHTML = '<div class="name"></div><div class="desc"></div>';
      spInfo.querySelector('.name').textContent = haText('Secure context proxy');
      spInfo.querySelector('.desc').textContent =
        haText('Routes a plain http Home Assistant through a proxy inside the app '
        + 'so the browser unlocks the microphone and other https-only '
        + 'features. Available only for http URLs.');
      spRow.appendChild(spInfo);
      const spLbl = document.createElement('label');
      spLbl.className = 'switch';
      const spCb = document.createElement('input');
      spCb.type = 'checkbox';
      spCb.checked = spSetting?.value === true;
      spCb.disabled = !spHttp;
      if (!spHttp) spLbl.style.opacity = '.45';
      spCb.addEventListener('change', () => api('/api/settings', {
        method: 'PATCH',
        body: JSON.stringify({ 'browser.secure_proxy': spCb.checked }),
      }));
      const spSl = document.createElement('span');
      spSl.className = 'slider';
      spLbl.append(spCb, spSl);
      spRow.appendChild(spLbl);
      connCard.appendChild(spRow);
    }
    // Auto-login, with the connection it borrows the token from - the
    // same placement as the device's connection card.
    const alSetting = ha.find((s) => s.key === 'ha.auto_login');
    if (alSetting) connCard.appendChild(settingRow(alSetting));
    root.appendChild(connCard);
    const vdesc = vrow.querySelector('.desc');

    let status = {};
    try {
      status = (await (await api('/api/commands/haStatus', { method: 'POST', body: '{}' })).json()).data || {};
    } catch (_) {}
    state.haConnected = !!status.connected;
    // The Navigation tab's Default dashboard row waits on this.
    document.dispatchEvent(new CustomEvent('ks-ha-connected', { detail: state.haConnected }));
    vbtn.addEventListener('click', async () => {
      // A plain-http URL means the browser withholds the microphone and the
      // rest of the https-only surface from the dashboard. Tell the user the
      // secure context proxy is being turned on and why, then enable it.
      const urlSetting = ha.find((s) => s.key === 'ha.url');
      const proxySetting = settings.find((s) => s.key === 'browser.secure_proxy');
      const u = (() => {
        try { return new URL(urlSetting?.value || ''); } catch (_) { return null; }
      })();
      if (u && u.protocol === 'http:'
        && u.hostname !== 'localhost' && u.hostname !== '127.0.0.1'
        && proxySetting && proxySetting.value !== true) {
        await messageBox({
          title: haText('Secure context proxy'),
          message: haText('This Home Assistant URL uses plain http, and browsers '
            + 'block the microphone and other features on http pages. Kiosk '
            + 'Satellite will route the dashboard through a secure proxy '
            + 'inside the app so everything works. You may need to sign in '
            + 'to Home Assistant again on the tablet.'),
          buttons: [haText('OK')],
        });
        await api('/api/settings', { method: 'PATCH',
          body: JSON.stringify({ 'browser.secure_proxy': true }) });
      }
      vbtn.disabled = true; vbtn.textContent = haText('Checking\u2026');
      const out = await (await api('/api/commands/haCheckConnection', { method: 'POST', body: '{}' })).json().catch(() => ({}));
      vbtn.disabled = false; vbtn.textContent = haText('Validate');
      if (out.ok) { state.dashboardsCache = null; loadDashboards(); await loadSettings(); await loadVsPermissions(); loadViewJump(); }
      else vdesc.textContent = out.error ? haConnectionError(out.error) : haText('Could not connect.');
    });

    if (!state.haConnected) {
      vdesc.textContent = haText('Not validated yet. The settings below unlock once the connection checks out.');
    } else if (isHeadless()) {
      // Everything past the connection is the dashboard, which a device
      // without a screen does not have.
      vdesc.textContent = haText('Connected.');
    } else {
      vdesc.textContent = haText('Connected.');
      // The default dashboard is on the Navigation tab, under the Classic
      // style it belongs to (renderStartDashboard), as on the device.
      // The rest of the Home Assistant settings, through the same
      // section-aware renderer as every other tab. Almost all of them
      // declare a `subpage`, so what lands here is the row that opens each
      // second-level page; the groups named below keep their hand-built
      // cards (a live dashboard list, a cross-group disabled state,
      // telemetry under a toggle) and those go into their own panel.
      const HAND_BUILT_PAGES = ['Theme', 'Dashboard View Rotation',
        'Return to home dashboard view', 'Hold mode', 'Optimizations'];
      const rest = ha.filter((s) => s.key !== 'ha.url' && s.key !== 'ha.token'
        && s.key !== 'ha.auto_login');
      const restRoot = document.createElement('div');
      root.appendChild(restRoot);
      const savedHa = byCat['Home Assistant'];
      byCat['Home Assistant'] = rest;
      const haPanels = render(
        restRoot,
        ['Home Assistant'].filter((c) => (byCat[c] || []).length),
        { handBuilt: HAND_BUILT_PAGES, extra: ['Custom Pages'] });
      byCat['Home Assistant'] = savedHa;
      // Each hand-built group goes on the page its entry row opens. No
      // heading with it: the page title already carries the name.
      const panelFor = (sub) => haPanels.get(sub) || root;

      // Custom Pages, which no setting draws: its entry row opens the page,
      // first on the tab as on the device.
      {
        const entry = restRoot.querySelector('[data-subpage-entry="Custom Pages"]');
        if (entry) restRoot.prepend(entry.closest('.card'));
        renderCustomPagesPage(haPanels.get('Custom Pages'));
      }

      // Theme, hand-built: the toggles re-render only this card, showing
      // or hiding their dependent rows in place.
      {
        const thAuto = byKey['ha.theme_auto'];
        const thMatch = byKey['ha.theme_match_app'];
        if (thAuto) {
          const tcard = document.createElement('div');
          tcard.className = 'card';
          panelFor('Theme').appendChild(tcard);
          const renderThemeCard = () => {
            tcard.innerHTML = '';
            const themeToggle = (s) => toggleRow(s.title, s.description,
              s.value === true, async (on) => {
                s.value = on;
                await api('/api/settings', { method: 'PATCH',
                  body: JSON.stringify({ [s.key]: on }) });
                renderThemeCard();
              });
            // The pin from Home Assistant leads, matching the device:
            // Light or Dark outranks everything under it.
            if (byKey['ha.theme']) tcard.appendChild(settingRow(byKey['ha.theme']));
            // The mirror next: with it on, the schedule targets the app
            // theme and "Also switch the app theme" is redundant, so that
            // row hides (issue #92).
            if (thMatch) tcard.appendChild(themeToggle(thMatch));
            tcard.appendChild(themeToggle(thAuto));
            if (thAuto.value === true) {
              for (const k of ['ha.theme_dark_at', 'ha.theme_light_at']) {
                if (byKey[k]) tcard.appendChild(settingRow(byKey[k]));
              }
              if (thMatch?.value !== true && byKey['ha.theme_auto_app']) {
                tcard.appendChild(settingRow(byKey['ha.theme_auto_app']));
              }
            }
          };
          renderThemeCard();
        }
      }

      // Return-home card renderer, assigned further below; the rotation
      // toggle re-renders it in place (its disabled state gates on
      // rotation).
      let renderReturnCard = () => {};

      // Dashboard view rotation: the settings card, then Views to rotate
      // (the picked views and Add views) and External pages, each under its
      // own heading, mirroring the device. Selection entries are navigation
      // paths ("url_path/view-route").
      const rotEnabled = byKey['ha.rotation_enabled'];
      if (rotEnabled) {
        const rcard = document.createElement('div');
        rcard.className = 'card';
        panelFor('Dashboard View Rotation').appendChild(rcard);
        // Views to rotate and External pages: each its own heading and
        // card under the settings, the device's layout.
        const rlists = document.createElement('div');
        panelFor('Dashboard View Rotation').appendChild(rlists);
        // The card re-renders itself in place on toggle, like the Theme
        // and Return-home cards: the shared settingRow save would reload
        // the whole tab.
        // What the card shows, so a change made elsewhere (the device,
        // another admin) repaints it and the echo of its own save does not.
        const rotationKeys = ['ha.rotation_enabled', 'ha.rotation_seconds',
          'ha.rotation_pause_seconds', 'ha.rotation_crossfade', 'ha.rotation_fade_seconds'];
        const rotationShown = () => JSON.stringify(rotationKeys.map((k) => byKey[k]?.value));
        let shownRotation = '';
        const onRotationSettings = (e) => {
          if (!rcard.isConnected) {
            document.removeEventListener('ks-settings', onRotationSettings);
            return;
          }
          if (!(e.detail || []).some((k) => rotationKeys.includes(k))) return;
          if (rotationShown() === shownRotation) return;
          renderRotationCard();
          renderReturnCard();
        };
        document.addEventListener('ks-settings', onRotationSettings);
        const renderRotationCard = async () => {
        shownRotation = rotationShown();
        rcard.innerHTML = '';
        rlists.replaceChildren();
        const section = (title) => {
          const h = document.createElement('h2');
          h.className = 'card-title';
          h.textContent = title;
          const card = document.createElement('div');
          card.className = 'card';
          rlists.append(h, card);
          return card;
        };
        rcard.appendChild(toggleRow(rotEnabled.title, rotEnabled.description,
          rotEnabled.value === true, async (on) => {
            rotEnabled.value = on;
            // The device forces the return-home switch off the moment
            // rotation turns on (mutually exclusive); mirror it locally so
            // the card below re-renders right.
            if (on && byKey['ha.return_home_enabled']) {
              byKey['ha.return_home_enabled'].value = false;
            }
            await api('/api/settings', { method: 'PATCH',
              body: JSON.stringify({ 'ha.rotation_enabled': on }) });
            await renderRotationCard();
            renderReturnCard();
          }));
        if (rotEnabled.value === true) {
          // Seconds saved in place: the shared settingRow re-renders the
          // whole tab (and re-fetches every dashboard) on save, which reads
          // as a jarring reload here. A plain PATCH is enough.
          {
            const secRow = readOnlyRow(haText('Seconds per view'), '', '');
            secRow.querySelector('span').remove();
            const secInp = document.createElement('input');
            secInp.type = 'number';
            secInp.min = '5';
            secInp.value = byKey['ha.rotation_seconds']?.value ?? 30;
            secInp.style.cssText = 'width:90px; background:var(--surface-2);'
              + 'border:1px solid var(--border); border-radius:var(--radius-sm);'
              + 'color:var(--text); padding:9px 12px';
            secInp.addEventListener('change', () => {
              const v = Math.max(5, Number(secInp.value) || 30);
              secInp.value = v;
              if (byKey['ha.rotation_seconds']) byKey['ha.rotation_seconds'].value = v;
              shownRotation = rotationShown();
              api('/api/settings', { method: 'PATCH',
                body: JSON.stringify({ 'ha.rotation_seconds': v }) });
            });
            secRow.appendChild(secInp);
            rcard.appendChild(secRow);
          }
          // Pause-on-interaction, same in-place save.
          {
            const pRow = readOnlyRow(haText('Pause rotation on interaction (seconds)'),
              haText('Touch pauses rotation for this long; each touch restarts it. '
              + 'Voice interactions always pause until they end. 0 keeps rotating.'),
              '');
            pRow.querySelector('span').remove();
            const pInp = document.createElement('input');
            pInp.type = 'number';
            pInp.min = '0';
            pInp.value = byKey['ha.rotation_pause_seconds']?.value ?? 30;
            pInp.style.cssText = 'width:90px; background:var(--surface-2);'
              + 'border:1px solid var(--border); border-radius:var(--radius-sm);'
              + 'color:var(--text); padding:9px 12px';
            pInp.addEventListener('change', () => {
              const v = Math.max(0, Number(pInp.value) || 0);
              pInp.value = v;
              if (byKey['ha.rotation_pause_seconds']) byKey['ha.rotation_pause_seconds'].value = v;
              shownRotation = rotationShown();
              api('/api/settings', { method: 'PATCH',
                body: JSON.stringify({ 'ha.rotation_pause_seconds': v }) });
            });
            pRow.appendChild(pInp);
            rcard.appendChild(pRow);
          }
          // Crossfade toggle, saved in place like the numbers above.
          const rotFade = byKey['ha.rotation_crossfade'];
          if (rotFade) {
            const fadeDuration = byKey['ha.rotation_fade_seconds'];
            const fadeSettings = document.createElement('div');
            const renderFadeSettings = () => {
              fadeSettings.replaceChildren();
              if (rotFade.value === true && fadeDuration) {
                fadeSettings.appendChild(settingRow(fadeDuration));
              }
            };
            rcard.appendChild(toggleRow(rotFade.title, rotFade.description,
              rotFade.value === true, async (on) => {
                rotFade.value = on;
                shownRotation = rotationShown();
                await api('/api/settings', { method: 'PATCH',
                  body: JSON.stringify({ 'ha.rotation_crossfade': on }) });
                renderFadeSettings();
              }));
            renderFadeSettings();
            rcard.appendChild(fadeSettings);
          }
          // Both lists are in rotation order. With two or more rows, a row
          // reorders by a drag or by its arrows. A lone row gets only its
          // remove button. A mouse drags a row by any part of it. A finger
          // drags it by the handle, so a touch anywhere else on the row
          // still scrolls the page: the browser's own drag and drop never
          // starts from a touch. The other rows slide out of the way and
          // the drop saves the new order.
          const moved = (list, from, to) => {
            const next = list.slice();
            next.splice(to, 0, next.splice(from, 1)[0]);
            return next;
          };
          const orderHandle = () => {
            const handle = document.createElement('span');
            handle.className = 'camera-row-icon order-handle';
            handle.innerHTML = cameraIcon('drag');
            return handle;
          };
          const orderActions = (index, count, move, remove) => {
            const actions = document.createElement('div');
            actions.className = 'camera-row-actions';
            if (count > 1) {
              const up = cameraAction(t('commonMoveUp'), () => move(index, index - 1), false, 'up',
                index === 0);
              const down = cameraAction(t('commonMoveDown'), () => move(index, index + 1), false,
                'down', index === count - 1);
              // A phone hides the arrows and keeps the handle (app.css).
              up.classList.add('order-arrow');
              down.classList.add('order-arrow');
              actions.append(up, down);
            }
            actions.appendChild(cameraAction(haText('Remove'), remove, false, 'delete'));
            return actions;
          };

          // The picked views, then the row that opens the picker to add
          // more. Saved in place: no full re-render, the page stays put.
          let sel = [];
          try { sel = JSON.parse(byKey['ha.rotation_dashboards']?.value || '[]'); } catch (_) {}
          if (!Array.isArray(sel)) sel = [];
          const saveSel = (next) => { sel = next; return api('/api/settings',
            { method: 'PATCH',
              body: JSON.stringify({ 'ha.rotation_dashboards': JSON.stringify(next) }) }); };
          const rotDef = byKey['ha.rotation_dashboards'];
          const vlist = section(rotDef?.title || haText('Views to rotate'));
          const renderSel = () => {
            vlist.replaceChildren();
            // Drawn before the save lands, so a dropped row stays put.
            const move = async (from, to) => {
              const saving = saveSel(moved(sel, from, to));
              renderSel();
              await saving;
            };
            sel.forEach((path, index) => {
              const several = sel.length > 1;
              const actions = orderActions(index, sel.length, move, async () => {
                await saveSel(sel.filter((_, i) => i !== index));
                renderSel();
              });
              const handle = several ? orderHandle() : null;
              const row = dashboardViewListRow(path, actions, handle);
              if (several) orderable(row, handle, index, move);
              vlist.appendChild(row);
            });
            const add = document.createElement('button');
            add.className = 'dp-add-row';
            add.type = 'button';
            add.textContent = haText('Add views');
            add.addEventListener('click', async () => {
              const picked = await pickDashboard({
                title: rotDef?.title || haText('Views to rotate'),
                selected: sel,
                mode: 'several',
              });
              if (!picked) return;
              await saveSel(picked);
              renderSel();
            });
            vlist.appendChild(add);
          };
          renderSel();

          // External pages: shown in their own overlay during rotation, so
          // the dashboard (and Voice Satellite) stays loaded underneath.
          // The list re-renders itself in place on add/remove — no
          // loadSettings(), which would reload the whole tab.
          let urls = [];
          try { urls = JSON.parse(byKey['ha.rotation_urls']?.value || '[]'); } catch (_) {}
          if (!Array.isArray(urls)) urls = [];
          const saveUrls = (next) => { urls = next; return api('/api/settings',
            { method: 'PATCH',
              body: JSON.stringify({ 'ha.rotation_urls': JSON.stringify(next) }) }); };
          const ucard = section(haText('External pages'));
          const ulist = document.createElement('div');
          ucard.appendChild(ulist);
          const renderUrls = () => {
            ulist.innerHTML = '';
            const move = async (from, to) => {
              const saving = saveUrls(moved(urls, from, to));
              renderUrls();
              await saving;
            };
            urls.forEach((u, index) => {
              const row = readOnlyRow(u, '', '', false);
              row.classList.add('rotation-url-row');
              row.querySelector('span').remove();
              if (urls.length > 1) {
                const handle = orderHandle();
                row.prepend(handle);
                orderable(row, handle, index, move);
              }
              row.appendChild(orderActions(index, urls.length, move, async () => {
                await saveUrls(urls.filter((_, i) => i !== index));
                renderUrls();
              }));
              ulist.appendChild(row);
            });
          };
          renderUrls();
          // The field and its button are one control, so a phone row
          // keeps them side by side instead of stacking them over each other.
          const addRow = document.createElement('div');
          addRow.className = 'row rotation-url-add';
          const inp = document.createElement('input');
          inp.type = 'url';
          inp.className = 'field';
          inp.placeholder = 'https://example.com';
          const add = document.createElement('button');
          add.className = 'btn-ghost'; add.textContent = haText('Add');
          const doAdd = async () => {
            let v = inp.value.trim();
            if (!v) return;
            if (v.indexOf('://') === -1) v = 'https://' + v;
            inp.value = '';
            if (!urls.includes(v)) { await saveUrls(urls.concat(v)); renderUrls(); }
          };
          add.addEventListener('click', doAdd);
          inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') doAdd(); });
          // A change from the device or another admin repaints the lists
          // in place. The echo of this page's own save matches and is
          // skipped.
          const parse = (key) => {
            try {
              const v = JSON.parse(byKey[key]?.value || '[]');
              return Array.isArray(v) ? v : [];
            } catch (_) { return []; }
          };
          const onSettings = (e) => {
            if (!rlists.isConnected) {
              document.removeEventListener('ks-settings', onSettings);
              return;
            }
            const keys = e.detail || [];
            if (keys.includes('ha.rotation_dashboards')) {
              const next = parse('ha.rotation_dashboards');
              if (JSON.stringify(next) !== JSON.stringify(sel)) { sel = next; renderSel(); }
            }
            if (keys.includes('ha.rotation_urls')) {
              const next = parse('ha.rotation_urls');
              if (JSON.stringify(next) !== JSON.stringify(urls)) { urls = next; renderUrls(); }
            }
          };
          document.removeEventListener('ks-settings', rlists.onSettings || (() => {}));
          rlists.onSettings = onSettings;
          document.addEventListener('ks-settings', onSettings);
          const controls = document.createElement('div');
          controls.className = 'rotation-url-controls';
          controls.append(inp, add);
          addRow.appendChild(controls);
          ucard.appendChild(addRow);
        }
        };
        await renderRotationCard();
      }

      // Return to the dashboard (issue #83), mirroring the device: below
      // the rotation group it is mutually exclusive with. While rotation
      // is on the switch renders disabled with the reason (the manager
      // also forces the setting off the moment rotation turns on).
      {
        const rhEnabled = byKey['ha.return_home_enabled'];
        const rhSeconds = byKey['ha.return_home_seconds'];
        if (rhEnabled) {
          const hcard = document.createElement('div');
          hcard.className = 'card';
          panelFor('Return to home dashboard view').appendChild(hcard);
          // The card re-renders itself in place on toggle: the shared
          // settingRow's save would loadSettings() (the seconds row gates
          // on the switch), and on this tab that re-fetches every
          // dashboard — a full-page flash for one checkbox.
          const returnKeys = ['ha.return_home_enabled', 'ha.return_home_seconds',
            'ha.rotation_enabled', 'nav.style'];
          const returnShown = () => JSON.stringify(returnKeys.map((k) => byKey[k]?.value));
          let shownReturn = '';
          const onReturnSettings = (e) => {
            if (!hcard.isConnected) {
              document.removeEventListener('ks-settings', onReturnSettings);
              return;
            }
            if (!(e.detail || []).some((k) => returnKeys.includes(k))) return;
            if (returnShown() !== shownReturn) renderReturnCard();
          };
          document.addEventListener('ks-settings', onReturnSettings);
          renderReturnCard = () => {
            shownReturn = returnShown();
            hcard.innerHTML = '';
            if (byKey['ha.rotation_enabled']?.value === true) {
              hcard.appendChild(toggleRow(rhEnabled.title,
                haText('Turned off while Dashboard view rotation is on.'),
                false, null));
              return;
            }
            hcard.appendChild(toggleRow(rhEnabled.title,
              rhEnabled.description, rhEnabled.value === true,
              async (on) => {
                rhEnabled.value = on;
                await api('/api/settings', { method: 'PATCH',
                  body: JSON.stringify({ 'ha.return_home_enabled': on }) });
                renderReturnCard();
              }));
            // The target, so nobody has to guess which view "the
            // dashboard" means. Kept identical to the device's copy in
            // settings_screen.dart.
            let homePath = null;
            try {
              const u = new URL(byKey['browser.start_url']?.value || '');
              homePath = u.pathname.replace(/^\/+|\/+$/g, '') || null;
              // A hash in the start URL is a popup, which the return opens.
              if (homePath && u.hash) homePath += u.search + u.hash;
            } catch (_) {}
            const note = document.createElement('div');
            note.className = 'row';
            note.style.cssText = 'font-size:12.5px; color:var(--muted);';
            // Compass holds several dashboard views, each home to its own
            // place.
            note.textContent = byKey['nav.style']?.value === 'compass'
              ? t('haReturnCompass', {}, 'With Compass navigation, each dashboard view in the layout returns to the view picked for it after the timeout.')
              : homePath
                ? t('haReturnPath', {path: homePath})
                : haText('The configured dashboard has no view path to return to.');
            hcard.appendChild(note);
            if (rhEnabled.value === true && rhSeconds) {
              hcard.appendChild(settingRow(rhSeconds));
            }
          };
          renderReturnCard();
        }
      }

      // Hold mode (issue #266), mirroring the device: the toggle is the
      // live state (pin the current view; screensaver, rotation and the
      // return-home timer stand down), so this card is also the remote
      // release for a hold engaged at the wall.
      {
        const hm = byKey['ha.hold_mode'];
        const hr = byKey['ha.hold_release_minutes'];
        if (hm) {
          const hcard = document.createElement('div');
          hcard.className = 'card';
          panelFor('Hold mode').appendChild(hcard);
          hcard.appendChild(settingRow(hm));
          if (hr) hcard.appendChild(settingRow(hr));
          const hmenu = byKey['ha.hold_menu'];
          if (hmenu) hcard.appendChild(settingRow(hmenu));
        }
      }

      // Optimizations: the connection + performance toggles, hand-built last
      // so the update filter can show live telemetry beneath it. Re-renders
      // itself in place (no loadSettings, which would reload the whole tab).
      {
        const ds = byKey['browser.disable_suspend'];
        const fz = byKey['browser.freeze_on_screensaver'];
        const wf = byKey['browser.ws_filter'];
        const dc = byKey['browser.pause_dashboard_cameras'];
        if (ds || fz || wf || dc) {
          const ocard = document.createElement('div');
          ocard.className = 'card';
          panelFor('Optimizations').appendChild(ocard);
          if (state.optTimer) { clearInterval(state.optTimer); state.optTimer = null; }

          const optToggle = (s, onToggle) => {
            const row = readOnlyRow(s.title, s.description, '');
            row.querySelector('span').remove();
            const lbl = document.createElement('label'); lbl.className = 'switch';
            const cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = !!s.value;
            const sl = document.createElement('span'); sl.className = 'slider';
            lbl.append(cb, sl); row.appendChild(lbl);
            cb.addEventListener('change', async () => {
              s.value = cb.checked; // keep local state so the re-render agrees
              await api('/api/settings', { method: 'PATCH', body: JSON.stringify({ [s.key]: cb.checked }) });
              onToggle();
            });
            return row;
          };

          const renderOpt = () => {
            ocard.innerHTML = '';
            if (state.optTimer) { clearInterval(state.optTimer); state.optTimer = null; }
            if (ds) ocard.appendChild(optToggle(ds, renderOpt));
            if (fz) ocard.appendChild(optToggle(fz, (() => {
              // Freezing requires the suspend-disabling script; the device
              // enables it too, so reflect that in the local state.
              if (fz.value === true && ds) ds.value = true;
              renderOpt();
            })));
            if (dc) ocard.appendChild(optToggle(dc, renderOpt));
            if (wf) ocard.appendChild(optToggle(wf, renderOpt));
            if (wf && wf.value === true) {
              const tel = document.createElement('div');
              tel.className = 'row';
              const telemetryText = document.createElement('div');
              telemetryText.style.cssText = 'color:var(--muted); font-size:13px; line-height:1.5; padding:2px 0';
              telemetryText.textContent = haText('Waiting for the dashboard to load…');
              tel.appendChild(telemetryText);
              ocard.appendChild(tel);
              // Samples of the wrapper's cumulative counters, kept for the
              // last minute: the raw counters run since page load, and a
              // lifetime total ("206980 of 206980") reads as a bug.
              const hist = [];
              const poll = async (results) => {
                if (!document.getElementById('tab-homeassistant').classList.contains('active')) return;
                try {
                  const r = results?.evalJs || await (await api('/api/commands/evalJs', { method: 'POST',
                    body: JSON.stringify({ code: 'JSON.stringify(window.__ksWs ? window.__ksWs.stats() : null)' }) })).json();
                  let st = null;
                  try { st = JSON.parse(r.data); if (typeof st === 'string') st = JSON.parse(st); } catch (_) {}
                  // Something on the page subscribed to every entity change
                  // on its own. Those updates never reach this filter, and a
                  // stream that big is what gets a tablet dropped by Home
                  // Assistant for falling behind, so it is worth saying.
                  const raw = st && st.stateChangedSubs > 0
                    ? ' ' + t('haRawUpdates')
                    : '';
                  if (!st || !st.mode || st.mode === 'boot') {
                    hist.length = 0;
                    telemetryText.textContent = haText('Waiting for the dashboard to load…');
                    return;
                  }
                  // The person's own page under /local/: nothing of Home
                  // Assistant's to filter.
                  if (st.mode === 'custom-page') {
                    hist.length = 0;
                    telemetryText.textContent = haText('Not used on custom pages.');
                    return;
                  }
                  if (st.mode === 'passthrough') {
                    hist.length = 0;
                    const down = st.standDown;
                    if (down && down.reads != null && down.total != null) {
                      // Stood down on its own (issue #570): the dashboard,
                      // not the setting, is what decides here.
                      telemetryText.textContent = t('haThreshold', {count: String(down.reads)}) + raw;
                      return;
                    }
                    telemetryText.textContent = (st.runtimeAll
                      ? haText('This view reads all entity states, so its updates are not filtered.')
                      : haText("This view's entities can't be determined, so its updates are not filtered.")) + raw;
                    if (st.runtimeAll) {
                      const details = document.createElement('span');
                      details.style.cssText = 'color:var(--primary); text-decoration:underline; cursor:pointer;';
                      details.textContent = haText('Show scan details.');
                      details.addEventListener('click', showScanDiagnostic);
                      telemetryText.append(' ', details);
                    }
                    return;
                  }
                  const now = Date.now();
                  const total = st.cTotal || 0, fwd = st.cFwd || 0;
                  // A page reload resets the counters; discard stale history.
                  if (hist.length && total < hist[hist.length - 1].total) hist.length = 0;
                  hist.push({ now, total, fwd });
                  while (hist.length && now - hist[0].now > 60000) hist.shift();
                  const dTotal = hist.length > 1 ? total - hist[0].total : 0;
                  const dFwd = hist.length > 1 ? fwd - hist[0].fwd : 0;
                  const dropped = dTotal - dFwd;
                  const pct = dTotal > 0 ? Math.round(100 * dropped / dTotal) : null;
                  // The watched-entities count is a link: it opens a modal
                  // listing exactly which entities the filter is forwarding.
                  telemetryText.textContent = '';
                  const link = document.createElement('span');
                  link.textContent = t('haWatching', {count: String(st.allow)});
                  link.style.cssText = 'color:var(--primary); text-decoration:underline; cursor:pointer;';
                  link.addEventListener('click', showWatchedEntities);
                  const rest = document.createElement('span');
                  rest.textContent = (pct == null
                    ? ' ' + t('haNoUpdates')
                    : ' ' + t('haFiltered', {percent: String(pct), dropped: String(dropped), total: String(dTotal)})) + raw;
                  telemetryText.append(link, rest);
                } catch (_) {}
              };
              poll();
              watchUpdates(['filter'], poll, { owner: telemetryText });
            }
          };
          renderOpt();
        }
      }
    }
  }

  // Configuration backup, mirroring the device's Settings -> Device card:
  // export downloads the full config (settings incl. secrets + the page's
  // localStorage); import uploads one and applies it.
  {
    const host = $('#device-settings');
    const title = document.createElement('h2');
    title.className = 'card-title';
    title.textContent = deviceText('Configuration');
    host.appendChild(title);
    const card = document.createElement('div');
    card.className = 'card';
    host.appendChild(card);

    const mkRow = (label, desc, btnText, onClick) => {
      const row = readOnlyRow(label, desc, '');
      row.querySelector('span').remove();
      const btn = document.createElement('button');
      btn.className = 'btn-ghost'; btn.textContent = deviceText(btnText);
      btn.addEventListener('click', onClick);
      row.appendChild(btn);
      card.appendChild(row);
      return { row, desc: row.querySelector('.desc') };
    };

    mkRow(deviceText('Export configuration'),
      deviceText("Download every setting, the page's local storage and the native dashboards."),
      deviceText('Download'), async () => {
        const res = await api('/api/config/export');
        if (!res.ok) return;
        const config = await res.json();
        const blob = new Blob(
          [JSON.stringify(config, null, 2)],
          { type: 'application/json' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        // The device stamps its own name and clock into the export; use
        // those rather than this browser's, so a file downloaded from
        // across the house still says which tablet it came from and when
        // that tablet made it.
        a.download = exportFileName(config.deviceName, config.exportedAt);
        a.click();
        URL.revokeObjectURL(a.href);
      });

    const imp = mkRow(deviceText('Import configuration'),
      deviceText("Replace this device's settings from an exported file."),
      deviceText('Choose file\u2026'), () => file.click());
    const file = document.createElement('input');
    file.type = 'file';
    file.accept = '.json,application/json';
    file.style.display = 'none';
    // Inside the row, not after it, the card strips the divider off its
    // last child, and a trailing hidden input would steal that place.
    imp.row.appendChild(file);
    file.addEventListener('change', async () => {
      const f = file.files[0];
      file.value = '';
      if (!f) return;
      let config;
      try { config = JSON.parse(await f.text()); } catch (_) {
        imp.desc.textContent = deviceText('That file is not valid JSON.'); return;
      }
      const opts = await askImportOptions(
        String(config?.settings?.['device.name'] ?? ''),
        Array.isArray(config?.nativeDashboards) ? config.nativeDashboards.length : 0);
      if (!opts) return;
      const res = await api(
        `/api/config/import?adoptIdentity=${opts.adopt ? 1 : 0}&importLocalStorage=${opts.local ? 1 : 0}&importDashboards=${opts.dashboards ? 1 : 0}`,
        { method: 'POST', body: JSON.stringify(config) });
      const out = await res.json().catch(() => ({}));
      imp.desc.textContent = res.ok
        ? t('deviceAppliedReload', {count: String(out.data && out.data.applied)})
        : (setupImportError(out.error) || deviceText('Import failed.'));
      if (res.ok) setTimeout(() => location.reload(), 2500);
    });
  }

  // The permissions card lands last on the Voice Satellite tab, same as the
  // on-device settings screen.
  await loadVsPermissions();

  // The banner a follower's synced categories wear. Last, because the Voice
  // Satellite and Home Assistant sections above clear their tab roots after
  // renderFleetPage() has already put it there.
  applyManagedBanners();
  syncOffRows();

  // Counterpart to the capture at the top: put the view back where the
  // person was. One extra frame so late async renders have laid out.
  scroller.scrollTop = keepScroll;
  requestAnimationFrame(() => { scroller.scrollTop = keepScroll; });
}

// The real-MAC switch's status row and, where the hardware read failed, the
// field for typing the address in (issues #252, #300): with the address
// unreadable the flip is otherwise a silent no-op that renders identically
// to a working one. Drawn fresh on every call, from the device's answer,
// so save() can call it right after a flip and after each edit of the
// field. The field is a hidden definition, never in the generic render:
// offered only here, only while the hardware read failed, since anywhere
// else it would invite overriding a good address.
export async function refreshRealMacNote() {
  const row = document.querySelector('[data-key="esphome.real_mac"]');
  if (!row) return;
  for (const cls of ['real-mac-note', 'real-mac-field']) {
    row.parentNode.querySelector(`.${cls}`)?.remove();
  }
  const byKey = Object.fromEntries((state.settings || []).map((s) => [s.key, s]));
  const on = byKey['esphome.real_mac'];
  if (on?.value !== true || !depSatisfied(on, byKey)) return;
  let res;
  try { res = await cmd('esphomeStatus'); } catch { return; }
  // Stale by the time the device answered: the row was re-rendered or
  // a later call already drew the current answer.
  if (!row.isConnected || row.parentNode.querySelector('.real-mac-note')) return;
  const mac = res.data?.realMac || null;
  const source = res.data?.realMacSource || (mac ? 'hardware' : 'none');
  const note = document.createElement('div');
  note.className = 'real-mac-note';
  note.style.cssText = 'display:flex; gap:8px; ' +
    'align-items:flex-start; margin:6px 0 10px; ' +
    `font-size:12.5px; color:var(--${mac ? 'muted' : 'warn'}); ` +
    'line-height:1.5';
  note.innerHTML = mac
    ? '<svg width="15" height="15" viewBox="0 0 24 24" ' +
      'fill="none" stroke="currentColor" stroke-width="2" ' +
      'stroke-linecap="round" style="flex:none; margin-top:2px">' +
      '<circle cx="12" cy="12" r="9"/>' +
      '<path d="M12 8h.01M12 11.5V16"/></svg><span></span>'
    : '<svg width="15" height="15" viewBox="0 0 24 24" ' +
      'fill="none" stroke="currentColor" stroke-width="2" ' +
      'stroke-linecap="round" stroke-linejoin="round" ' +
      'style="flex:none; margin-top:2px">' +
      '<path d="M10.3 3.9 1.9 18a2 2 0 0 0 1.7 3h16.8a2 2 0 0 0 ' +
      '1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/>' +
      '<path d="M12 9v4M12 17h.01"/></svg><span></span>';
  note.querySelector('span').textContent = !mac
    ? esphomeText("Android will not reveal this device's hardware address.")
    : source === 'manual'
      ? t('esphomeMacManual', {mac})
      : t('esphomeMacHardware', {mac});
  row.insertAdjacentElement('afterend', note);
  const field = byKey['esphome.mac_override'];
  if (source !== 'hardware' && field) {
    // The device stores the canonical spelling; the field shows that, not
    // the dashes or bare digits that were typed.
    if (source === 'manual' && mac) field.value = mac;
    const fieldRow = settingRow(field);
    fieldRow.classList.add('real-mac-field');
    note.insertAdjacentElement('afterend', fieldRow);
  }
}

/* The Person Detection page (a person sensor the device itself runs,
   today the Meta Portal's), mirroring the device UI: the Occupancy row under Dismiss on person (Detected
   or Clear on the right, the age of the last heartbeat or why nothing is
   being read under the name), refreshed while the page is open, and the
   one grant the heartbeat needs closing the page. Only adb can give that
   grant, so the row shows the adb line with a copy box while it is
   missing, and a Restart button while it is granted but not in effect.
   The page's definitions are hidden where the device has no such
   sensor, so the page is simply absent there. Camera > Person Sensor
   (issue #734) carries the same rows under its own switch. Idempotent:
   either switch's save path re-runs it. */
const PERSON_SENSOR_PAGES = [
  { tab: 'tab-screensaver', subpage: 'Person Detection', key: 'screensaver.dismiss_on_person' },
  { tab: 'tab-camera', subpage: 'Person Sensor', key: 'person.sensor' },
];

// Where the Celestial sky's location source places it, or why it cannot,
// mirroring the device's CelestialLocationStatusRow: under the Location
// select for the GPS and the home zone, under the entity picker for an
// entity. Manual shows its own field.
export function updateCelestialLocationRow() {
  const panel = document.getElementById('tab-screensaver')
    ?.querySelector('.subpage[data-subpage="Celestial screensaver"]');
  if (!panel) return;
  for (const stale of panel.querySelectorAll('.celestial-location')) stale.remove();
  const source = (state.settings || [])
    .find((o) => o.key === 'screensaver.celestial_location')?.value;
  const key = source === 'ha_entity' ? 'screensaver.celestial_entity'
    : source === 'gps' || source === 'ha_home' ? 'screensaver.celestial_location' : null;
  const row = key && panel.querySelector(`[data-key="${key}"]`);
  if (!row) return;
  const status = readOnlyRow(screensaverText('Current location'),
    screensaverText('Checking...'), '', false);
  status.classList.add('celestial-location');
  row.insertAdjacentElement('afterend', status);
  // A GPS without a recent fix asks the receiver for one, which can take
  // up to half a minute.
  cmd('getCelestialLocation', { source }, { timeoutMs: 40000 })
    .then((r) => r.data || null)
    .catch(() => null)
    .then((st) => {
      if (!status.isConnected) return;
      status.querySelector('.desc').textContent = !st
        ? screensaverText('Status unavailable.')
        : st.available
          ? `${st.latitude.toFixed(4)}, ${st.longitude.toFixed(4)}`
          : screensaverText(st.message || 'Status unavailable.');
    });
}

/* A Required system permissions group holding the Location grant with
   the system location switch, mirroring the device's
   _LocationPermissionsTile: placed after `card`, tagged `cls` so the
   caller can clear it, with the lines of whatever reads the position.
   Grant on device runs the dialog on the tablet. */
function locationPermissionGroup(card, cls, { held, missing, onGranted }) {
  const h = document.createElement('h2');
  h.className = `card-title ${cls}`;
  h.textContent = screensaverText('Required system permissions');
  const permCard = document.createElement('div');
  permCard.className = `card ${cls}`;
  const permRow = document.createElement('div');
  permRow.className = 'row';
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = esphomeText('Location');
  info.querySelector('.desc').textContent = screensaverText('Checking...');
  permRow.appendChild(info);
  const stateEl = document.createElement('span');
  stateEl.style.whiteSpace = 'nowrap';
  permRow.appendChild(stateEl);
  permCard.appendChild(permRow);
  card.insertAdjacentElement('afterend', h);
  h.insertAdjacentElement('afterend', permCard);
  const readPerm = () => cmd('getSystemPermissions')
    .then((r) => r.data || null).catch(() => null);
  const paint = (p) => {
    const ok = p === null ? null
      : p.location === true && p.locationServicesOn === true;
    info.querySelector('.desc').textContent = ok === null
      ? screensaverText('Status unavailable.')
      : ok ? held
      : p.location !== true && p.locationApproximate === true
        ? esphomeText('Only approximate location is allowed, and the GPS receiver needs precise location.')
      : p.location !== true
        ? missing
        : esphomeText('Location is off in the device settings, so the receiver delivers nothing.');
    stateEl.textContent = ok === null ? '' : ok ? screensaverText('Granted') : screensaverText('Missing');
    stateEl.style.color = ok ? 'var(--ok)' : 'var(--error)';
    permRow.querySelector('button')?.remove();
    if (ok !== false) return;
    const btn = document.createElement('button');
    btn.className = 'btn-ghost';
    btn.textContent = screensaverText('Grant on device');
    btn.style.cssText = 'flex-shrink:0;';
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        // The device runs the whole flow: the dialog, then the location
        // settings screen when the system switch is off.
        await api('/api/commands/requestOsPermissions', { method: 'POST',
          body: JSON.stringify({ which: ['location'] }) });
      } catch (_) {}
      for (let i = 0; i < 30 && permCard.isConnected; i++) {
        await new Promise((r) => setTimeout(r, 2500));
        const now = await readPerm();
        if (now && now.location === true && now.locationServicesOn === true) {
          paint(now);
          onGranted?.();
          return;
        }
      }
      btn.disabled = false;
    });
    permRow.appendChild(btn);
  };
  readPerm().then((p) => { if (permCard.isConnected) paint(p); });
}

/* The Celestial screensaver's Required system permissions group while the
   GPS is the location source, mirroring the device's: the Location grant
   right after the group holding the Location select. The Current location
   row asks again once it is granted. */
export function updateCelestialPermissionRows() {
  const panel = document.getElementById('tab-screensaver')
    ?.querySelector('.subpage[data-subpage="Celestial screensaver"]');
  if (!panel) return;
  for (const stale of panel.querySelectorAll('.celestial-permission')) stale.remove();
  const byKey = Object.fromEntries((state.settings || []).map((s) => [s.key, s]));
  const source = byKey['screensaver.celestial_location'];
  if (!source || source.value !== 'gps' || !depSatisfied(source, byKey)) return;
  const card = panel.querySelector('[data-key="screensaver.celestial_location"]')?.closest('.card');
  if (!card) return;
  locationPermissionGroup(card, 'celestial-permission', {
    held: screensaverText('The sky can follow the GPS receiver.'),
    missing: screensaverText('Without this the GPS receiver cannot be read and the sky has no location.'),
    onGranted: updateCelestialLocationRow,
  });
}

/* Web Browsing's HTML5 Geolocation group (issue #1383), mirroring the
   device's page: the group closes the page, after the URL Filter, which
   the tab render appends last, and its Location grant follows while
   Enable geolocation access is on. */
export function updateWebGeolocationRows() {
  const tab = document.getElementById('tab-browser');
  if (!tab) return;
  for (const stale of tab.querySelectorAll('.web-geolocation-permission')) stale.remove();
  const row = tab.querySelector(':scope > .card [data-key="web.geolocation"]');
  const card = row?.closest('.card');
  if (!card) return;
  const heading = card.previousElementSibling;
  const filter = tab.querySelector(':scope > .card [data-subpage-entry="URL Filter"]')?.closest('.card');
  if (filter && heading?.matches('h2.card-title')) heading.before(filter);
  const byKey = Object.fromEntries((state.settings || []).map((s) => [s.key, s]));
  if (byKey['web.geolocation']?.value !== true) return;
  locationPermissionGroup(card, 'web-geolocation-permission', {
    held: settingsPageText('Browser', 'Pages can read the device location.'),
    missing: settingsPageText('Browser', 'Without this pages cannot read the device location.'),
  });
}

/* The Clock screensaver's Required system permissions group while Turn
   screen off at night really powers the panel off, mirroring the device's
   _NightScreenOffAdminTile: the Device admin grant, with Grant on device
   while it is missing. Idempotent: the Night mode switches' save path and
   their live updates re-run it. */
const CLOCK_NIGHT_ADMIN_KEYS = ['screensaver.clock_night', 'screensaver.clock_night_turn_off_minutes',
  'screensaver.clock_night_turn_off_black'];
export function updateClockNightAdminRows() {
  const panel = document.getElementById('tab-screensaver')
    ?.querySelector('.subpage[data-subpage="Clock screensaver"]');
  if (!panel) return;
  for (const stale of panel.querySelectorAll('.clock-night-admin')) stale.remove();
  const byKey = Object.fromEntries((state.settings || []).map((s) => [s.key, s]));
  const slider = byKey['screensaver.clock_night_turn_off_minutes'];
  if (!slider || !(Number(slider.value) > 0) || !depSatisfied(slider, byKey)
      || byKey['screensaver.clock_night_turn_off_black']?.value === true) return;
  const h = document.createElement('h2');
  h.className = 'card-title clock-night-admin';
  h.textContent = screensaverText('Required system permissions');
  const permCard = document.createElement('div');
  permCard.className = 'card clock-night-admin';
  const permRow = document.createElement('div');
  permRow.className = 'row';
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = screensaverText('Device admin');
  info.querySelector('.desc').textContent = screensaverText('Checking...');
  permRow.appendChild(info);
  const stateEl = document.createElement('span');
  stateEl.style.whiteSpace = 'nowrap';
  permRow.appendChild(stateEl);
  permCard.appendChild(permRow);
  panel.append(h, permCard);
  const readGranted = () => cmd('getSystemPermissions')
    .then((r) => (r.data ? !!r.data.deviceAdmin : null)).catch(() => null);
  const paint = (granted) => {
    info.querySelector('.desc').textContent = granted === null
      ? screensaverText('Status unavailable.')
      : granted ? deviceText('Allows the app to turn the screen off.')
      : screensaverText('Not granted, so the screen cannot turn off.');
    stateEl.textContent = granted === null ? '' : granted ? screensaverText('Granted') : screensaverText('Missing');
    stateEl.style.color = granted ? 'var(--ok)' : 'var(--error)';
    permRow.querySelector('button')?.remove();
    if (granted !== false) return;
    const btn = document.createElement('button');
    btn.className = 'btn-ghost';
    btn.textContent = screensaverText('Grant on device');
    btn.style.cssText = 'flex-shrink:0;';
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        await api('/api/commands/requestOsPermissions', { method: 'POST',
          body: JSON.stringify({ which: ['deviceAdmin'] }) });
      } catch (_) {}
      // Android's grant screen is on the tablet: watch for the answer.
      for (let i = 0; i < 30 && permCard.isConnected; i++) {
        await new Promise((r) => setTimeout(r, 2000));
        if (await readGranted()) { paint(true); return; }
      }
      btn.disabled = false;
    });
    permRow.appendChild(btn);
  };
  readGranted().then((granted) => { if (permCard.isConnected) paint(granted); });
}

document.addEventListener('ks-settings', (e) => {
  if ((e.detail || []).some((key) => CLOCK_NIGHT_ADMIN_KEYS.includes(key))) updateClockNightAdminRows();
  if ((e.detail || []).some((key) => key === 'screensaver.celestial_location'
      || key === 'screensaver.mode')) {
    updateCelestialPermissionRows();
  }
  if ((e.detail || []).includes('web.geolocation')) updateWebGeolocationRows();
});

export function updatePersonSensorRows() {
  PERSON_SENSOR_PAGES.forEach(personSensorPage);
}

function personSensorPage({ tab, subpage, key }) {
  const root = document.getElementById(tab);
  const panel = root?.querySelector(`.subpage[data-subpage="${subpage}"]`);
  if (!panel) return;
  for (const stale of panel.querySelectorAll('.person-status, .person-ai, .person-grant')) stale.remove();
  const row = panel.querySelector(`[data-key="${key}"]`);
  if (!row) return;
  const readStatus = () => cmd('getPersonSensor').then((r) => r.data || null)
    .catch(() => null);
  const ago = (ms) => {
    const age = Math.max(0, Math.round((Date.now() - ms) / 1000));
    return age < 60 ? t('screensaverDetectionSecondsAgo', {count: String(age)}) : age < 3600
      ? t('screensaverDetectionMinutesAgo', {count: String(Math.round(age / 60))}) : t('screensaverDetectionHoursAgo', {count: String(Math.round(age / 3600))});
  };
  // [desc, value]: the words under the name and who is in view.
  const statusText = (st) => {
    if (!st) return [screensaverText('Status unavailable.'), ''];
    if (!st.enabled) return [screensaverText('Off.'), ''];
    if (st.error) return [screensaverText(st.error), ''];
    if (!st.running) return [screensaverText('Starting...'), ''];
    const presence = st.present ? screensaverText('Detected') : t('screensaverDetectionClear');
    if (st.frames) return [t('screensaverDetectionPeopleInView', {count: String(st.people ?? 0)}), presence];
    if (!st.lastBeat) {
      return [screensaverText("Waiting for the first heartbeat. The sensor reports every 30 seconds while someone is in view."), t('screensaverDetectionClear')];
    }
    return [t('screensaverDetectionLastHeartbeat', {ago: ago(st.lastBeat)}), presence];
  };
  const status = readOnlyRow(screensaverText('Occupancy'), screensaverText('Checking...'), '');
  status.classList.add('person-status');
  row.insertAdjacentElement('afterend', status);

  // AI logging (issue #2015): whether the Portal's AI metrics frames lead,
  // with a button that opens Meta's AI service on the device while they
  // do not. Only while the tail is attached, as on the device.
  const ai = readOnlyRow(screensaverText('AI logging'), '', '', false);
  ai.classList.add('person-ai');
  ai.style.display = 'none';
  const aiOpen = document.createElement('button');
  aiOpen.className = 'btn-ghost';
  aiOpen.textContent = screensaverText('Open on device');
  aiOpen.style.cssText = 'flex-shrink:0;';
  aiOpen.addEventListener('click', async () => {
    aiOpen.disabled = true;
    try {
      await api('/api/commands/openPortalAiService', { method: 'POST', body: '{}' });
    } catch (_) {}
    aiOpen.disabled = false;
  });
  ai.lastElementChild.replaceWith(aiOpen);
  status.insertAdjacentElement('afterend', ai);
  const paintAi = (st) => {
    ai.style.display = !st || !st.enabled || !st.running ? 'none' : '';
    ai.querySelector('.desc').textContent = st && st.frames
      ? screensaverText('On. Presence updates within seconds and includes a people count.')
      : screensaverText("Turn on Enable AI logging in Meta's AI service for presence updates within seconds and a people count. It stays on after a restart.");
    aiOpen.style.display = st && st.frames ? 'none' : '';
  };

  // Required system permissions: the READ_LOGS grant.
  const h = document.createElement('h2');
  h.className = 'card-title person-grant';
  h.textContent = screensaverText('Required system permissions');
  const permCard = document.createElement('div');
  permCard.className = 'card person-grant';
  const permRow = document.createElement('div');
  permRow.className = 'row';
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = screensaverText('Log access');
  info.querySelector('.desc').textContent = screensaverText('Checking...');
  permRow.appendChild(info);
  const stateEl = document.createElement('span');
  stateEl.style.whiteSpace = 'nowrap';
  permRow.appendChild(stateEl);
  permCard.appendChild(permRow);
  const command = 'adb shell pm grant me.jxl.kiosk_satellite android.permission.READ_LOGS';
  const copy = copyBox(command);
  copy.el.classList.add('person-grant-command');
  // Full width and free to wrap, so the whole command reads on any screen.
  copy.el.style.cssText = 'margin:12px 16px; width:calc(100% - 32px); max-width:none;';
  panel.append(h, permCard);

  const paintPerm = (st) => {
    const access = st && st.logAccess ? st.logAccess : null;
    const ok = access === null ? null
      : access.granted === true && access.effective === true;
    info.querySelector('.desc').textContent = ok === null
      ? screensaverText('Status unavailable.')
      : ok ? screensaverText("The device's person sensor can be read.")
      : access.granted
        ? screensaverText('Granted. Restart Kiosk Satellite to apply it.')
        : screensaverText("This permission can only be granted via ADB. Below is the full command, ready to be copied. Restart Kiosk Satellite afterwards.");
    stateEl.textContent = ok === null ? '' : ok ? screensaverText('Granted') : screensaverText('Missing');
    stateEl.style.color = ok ? 'var(--ok)' : 'var(--error)';
    permRow.querySelector('button')?.remove();
    copy.el.remove();
    if (ok !== false) return;
    if (access.granted) {
      const btn = document.createElement('button');
      btn.className = 'btn-ghost';
      btn.textContent = screensaverText('Restart on device');
      btn.style.cssText = 'flex-shrink:0;';
      btn.addEventListener('click', async () => {
        btn.disabled = true;
        try {
          await api('/api/commands/restartApp', { method: 'POST', body: '{}' });
        } catch (_) {}
      });
      permRow.appendChild(btn);
    } else {
      permCard.appendChild(copy.el);
    }
  };
  const paint = async () => {
    if (!status.isConnected) return;
    const st = await readStatus();
    const [desc, value] = statusText(st);
    status.querySelector('.desc').textContent = desc;
    status.lastElementChild.textContent = value;
    paintAi(st);
    paintPerm(st);
  };
  watchUpdates(['person', 'service'], paint, { owner: status });
  paint();
}


/* Under the ONVIF motion events source (issue #1098), mirroring the
   device: picking a sensor does not turn it on, so say where to.
   Idempotent, so the save path re-runs it when any of its inputs flip. */
export function updateOnvifEventsRows() {
  const panel = document.querySelector('#tab-camera .subpage[data-subpage="RTSP & ONVIF Streaming"]');
  panel?.querySelector('.onvif-events-notice')?.remove();
  const anchor = panel?.querySelector('[data-key="camera.onvif.events_source"]');
  if (!anchor) return;
  const value = (key) => state.settings.find((s) => s.key === key)?.value;
  const text = value('camera.onvif.events_source') === 'camera'
    ? (!value('motion.sensor')
      ? 'The camera motion sensor is off. Turn it on in Camera > Motion Sensor.'
      : !value('camera.rtsp.analysis')
        ? 'Motion analysis while streaming is off, so the camera cannot detect motion while a viewer is connected.'
        : null)
    : value('camera.onvif.events_source') === 'person' && !value('person.sensor')
      ? 'The person sensor is off. Turn it on in Camera > Person Sensor.'
      : null;
  if (text) anchor.after(hintRow(cameraText(text), { warn: true, className: 'onvif-events-notice' }));
}

export function updateRtspRows() {
  clearInterval(window.__rtspTimer);
  const panel = document.querySelector('#tab-camera .subpage[data-subpage="RTSP & ONVIF Streaming"]');
  panel?.querySelectorAll('.rtsp-status').forEach((row) => row.remove());
  panel?.querySelector('.rtsp-resolution-notice')?.remove();
  const resolution = state.settings.find((s) => s.key === 'camera.rtsp.resolution');
  const resolutionRow = panel?.querySelector('[data-key="camera.rtsp.resolution"]');
  if (resolutionRow && resolution?.notice && state.settings.find((s) => s.key === 'camera.rtsp.enabled')?.value) {
    const notice = readOnlyRow(cameraText('Resolution support'), cameraResolutionNotice(resolution.notice), '');
    notice.lastElementChild.remove();
    notice.classList.add('rtsp-resolution-notice');
    resolutionRow.after(notice);
  }
  const protocol = state.settings.find((s) => s.key === 'camera.rtsp.protocol')?.value || 'rtsp';
  const onvif = protocol === 'onvif';
  const port = panel?.querySelector(`[data-key="${onvif ? 'camera.onvif.port' : 'camera.rtsp.port'}"]`);
  if (!port || !state.settings.find((s) => s.key === 'camera.rtsp.enabled')?.value) return;
  const urls = document.createElement('div');
  urls.className = 'rtsp-status rtsp-urls';
  port.after(urls);
  const group = (title) => {
    const heading = document.createElement('h2');
    heading.className = 'card-title rtsp-status';
    heading.textContent = title;
    const card = document.createElement('div');
    card.className = 'card rtsp-status';
    panel.append(heading, card);
    return card;
  };
  const status = readOnlyRow(cameraText('Checking...'), cameraText('Checking stream status...'), '');
  status.lastElementChild.remove();
  const icon = document.createElement('span');
  icon.className = 'rtsp-state-icon';
  icon.setAttribute('aria-hidden', 'true');
  status.prepend(icon);
  group(cameraText('Stream Status')).append(status);
  const clients = group(cameraText('Connected Clients'));
  let lastUrls = null;
  const clientRows = new Map();
  const duration = (seconds = 0) => {
    const s = Math.max(0, Math.floor(seconds));
    if (s < 60) return t('cameraDurationSeconds', {seconds: String(s)});
    if (s < 3600) return t('cameraDurationMinutes', {minutes: String(Math.floor(s / 60)), seconds: String(s % 60)});
    return t('cameraDurationHours', {hours: String(Math.floor(s / 3600)), minutes: String(Math.floor(s % 3600 / 60))});
  };
  const render = (st) => {
    const active = !!st?.encoding && st.clients > 0 && !st.error;
    icon.classList.toggle('active', active);
    status.querySelector('.name').textContent = !st ? cameraText('Unavailable')
      : st.error ? cameraText('Unavailable') : !st.listening ? cameraText('Stopped') : active ? cameraText('Streaming') : cameraText('Idle');
    status.querySelector('.desc').textContent = !st ? cameraText('Stream status unavailable.')
      : (st.error ? cameraError(String(st.error)) : null) || (!st.listening ? cameraText('Listener is stopped.')
        : active ? t(st.clients === 1 ? 'cameraViewer' : 'cameraViewers', {count: String(st.clients), resolution: st.resolution || ''})
        : cameraText('Ready. The encoder starts when a viewer connects.'));
    if (st?.resolutionFallback) {
      status.querySelector('.desc').textContent += ' ' + t('cameraFallback', {requested: st.requestedResolution, actual: st.captureResolution});
    }
    if (st?.audioEnabled) {
      status.querySelector('.desc').textContent += ' ' + (st.audioError ? t('cameraAudioError', {error: st.audioError})
        : st.audioSuspended ? t('cameraAudioPaused')
        : st.audioEncoding ? t('cameraAudioStreaming') : t('cameraAudioIdle'));
    }
    if (st?.onvifDiscoveryError) {
      status.querySelector('.desc').textContent += ' ' + t('cameraDiscoveryError', {error: st.onvifDiscoveryError});
    }
    const selectedUrls = (st?.protocol || 'rtsp') === protocol
      ? st?.[onvif ? 'onvifUrls' : 'urls'] : [];
    const addresses = (selectedUrls?.length ? selectedUrls : [''])
      .map((url) => [onvif ? cameraText('ONVIF URL') : cameraText('Stream URL'), url]);
    const signature = JSON.stringify(addresses);
    if (signature !== lastUrls) {
      lastUrls = signature;
      urls.replaceChildren(...addresses.map(([label, address]) => {
        const row = readOnlyRow(label, '', '');
        row.lastElementChild.replaceWith(copyBox(address, {
          placeholder: cameraText('Waiting for a network address'),
        }).el);
        return row;
      }));
    }
    const details = st?.clientDetails || [];
    const ids = new Set(details.map((client) => client.id));
    for (const [id, row] of clientRows) {
      if (!ids.has(id)) { row.remove(); clientRows.delete(id); }
    }
    clients.querySelector('.rtsp-empty')?.remove();
    if (!details.length) {
      const empty = readOnlyRow(st ? cameraText('No connected clients.') : cameraText('Client information unavailable.'), '', '');
      empty.classList.add('rtsp-empty');
      clients.append(empty);
    }
    for (const client of details) {
      let row = clientRows.get(client.id);
      if (!row) {
        row = readOnlyRow('', '', '');
        row.classList.add('rtsp-client');
        row.lastElementChild.remove();
        clientRows.set(client.id, row);
        clients.append(row);
      }
      row.querySelector('.name').textContent = client.ip;
      row.querySelector('.desc').textContent = [
        client.userAgent,
        t('cameraClientDetails', {status: cameraText(client.playing ? 'Streaming' : 'Connected'), transport: client.transport || 'TCP', port: String(client.port)}),
        t('cameraConnectedFor', {duration: duration(client.connectedSeconds)}),
      ].filter(Boolean).join('\n');
    }
  };
  let reading = false;
  const paint = async (results) => {
    if (!status.isConnected || reading) return;
    reading = true;
    try {
      const result = results?.getRtspStatus || await cmd('getRtspStatus');
      if (status.isConnected) render(result.ok ? result.data : null);
    } catch (_) {
      if (status.isConnected) render(null);
    } finally { reading = false; }
  };
  paint();
  watchUpdates(['rtsp'], paint, { owner: status });
}

// Settings > Native Dashboards > Theme: the background image is never
// typed. The row names the file, Browse uploads an image from this computer
// to the kiosk, which keeps it and makes it the background, and Clear lets
// it go. On the device the same row picks from the gallery.
function renderDashboardBackground(root, byKey) {
  const row = root?.querySelector('[data-key="dashboards.background_image"]');
  if (!row) return;
  row.querySelectorAll('input, textarea').forEach((e) => e.remove());
  row.querySelector('.dp-bg-image')?.remove();
  const value = String(byKey['dashboards.background_image']?.value || '');
  const box = document.createElement('div');
  box.className = 'dp-bg-image';
  const name = document.createElement('span');
  name.className = 'dp-bg-name';
  name.textContent = value ? value.split('/').pop() : t('screensaverNoPhoto');
  const picker = document.createElement('input');
  picker.type = 'file';
  picker.accept = 'image/*';
  picker.hidden = true;
  const browse = document.createElement('button');
  browse.type = 'button';
  browse.className = 'btn-text';
  browse.textContent = t('commonBrowse');
  browse.addEventListener('click', () => picker.click());
  picker.addEventListener('change', async () => {
    const file = picker.files?.[0];
    picker.value = '';
    if (!file) return;
    browse.disabled = true;
    browse.textContent = t('filesUploading');
    try {
      const res = await api(`/api/dashboards/background?name=${encodeURIComponent(file.name)}`,
        { method: 'POST', body: file });
      const out = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(out.error || `HTTP ${res.status}`);
      await loadSettings();
    } catch (e) {
      alert(`${t('filesUploadFailed')}: ${e.message || e}`);
      browse.disabled = false;
      browse.textContent = t('commonBrowse');
    }
  });
  box.append(name);
  if (value) {
    const clear = document.createElement('button');
    clear.type = 'button';
    clear.className = 'btn-text';
    clear.textContent = t('commonClear');
    clear.addEventListener('click', async () => {
      await api('/api/settings', { method: 'PATCH',
        body: JSON.stringify({ 'dashboards.background_image': '' }) });
      await loadSettings();
    });
    box.append(clear);
  }
  box.append(browse, picker);
  row.appendChild(box);
}

// Settings > Navigation: the Default dashboard row under the style cards
// while Classic is picked, as on the device (_StartDashboardRow). Its field
// opens the dashboard picker, the pick becomes the start URL and the kiosk
// goes there at once. Compass picks a view on each tile, so the row hides
// for it, and it needs a working Home Assistant connection to list the
// dashboards.
function renderStartDashboard(root, byKey) {
  const styleRow = root?.querySelector('[data-key="nav.style"]');
  if (!styleRow || isHeadless()) return;
  const holder = document.createElement('div');
  holder.dataset.searchId = 'x:dashboard_picker';
  styleRow.after(holder);
  const value = (key) => (state.settings || []).find((o) => o.key === key)?.value ?? byKey[key]?.value;
  const paint = () => {
    holder.replaceChildren();
    holder.hidden = value('nav.style') === 'compass' || !state.haConnected;
    if (holder.hidden) return;
    const rawBase = String(value('ha.url') || '').trim().replace(/\/$/, '');
    const startPath = dashboardPathOfUrl(value('browser.start_url') || '', rawBase) || '';
    holder.appendChild(dashboardViewRow({
      name: haText('Default dashboard'),
      desc: haText('The view the kiosk shows when it starts.'),
      value: startPath,
      native: true,
      onPick: async (path) => {
        const url = viewPathUrl(rawBase, path);
        await api('/api/settings', { method: 'PATCH',
          body: JSON.stringify({ 'browser.start_url': url }) });
        // A native dashboard needs no page: the start URL alone switches it.
        if (!url.startsWith('ks:')) {
          await api('/api/commands/loadUrl', { method: 'POST',
            body: JSON.stringify({ url }) });
        }
        await loadSettings();
      },
    }));
  };
  const onSettings = (e) => {
    if (!holder.isConnected) {
      document.removeEventListener('ks-settings', onSettings);
      return;
    }
    if ((e.detail || []).some((k) => ['nav.style', 'browser.start_url', 'ha.url'].includes(k))) paint();
  };
  document.addEventListener('ks-settings', onSettings);
  // The connection is checked while the Home Assistant tab renders, after
  // this one.
  const onConnected = () => {
    if (!holder.isConnected) {
      document.removeEventListener('ks-ha-connected', onConnected);
      return;
    }
    paint();
  };
  document.addEventListener('ks-ha-connected', onConnected);
  // The style cards save without a settings round trip.
  styleRow.addEventListener('click', () => setTimeout(paint, 0));
  paint();
}
