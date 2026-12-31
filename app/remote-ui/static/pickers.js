import { launcherText, launcherError } from './localization.js';
import { deviceText, screensaverText, immichError, t } from './localization.js';
import { cmd } from './core.js';
import { modalShell } from './widgets.js';
import { appSpec, pickItems } from './entity_picker.js';

function mediaPickerStatus(list, message) {
  const text = document.createElement('div');
  text.className = 'desc';
  text.style.color = 'var(--muted)';
  text.textContent = message;
  list.replaceChildren(text);
}

/* ---- Media browser (screensaver) ---- */
// A modal that walks the Home Assistant media tree over haBrowseMedia, the
// same command and the same shape the device's native picker uses. Resolves to
// the chosen media-source id, or null if cancelled.
// The two questions a configuration import must ask (issue #25): does this
// device become the backup's device (name + ESPHome identity) or stay itself,
// and does the page's saved data (which carries the Voice Satellite
// selection) come along. Resolves {adopt, local} or null on cancel. The
// checkbox default follows the choice until the user touches it.
// [dashboards] is how many native dashboards the file carries: with any,
// the dialog asks whether to import them, off until checked, with the
// warning that on a fleet member they reach the whole fleet.
export function askImportOptions(backupName, dashboards = 0) {
  return new Promise((resolve) => {
    const { back, body, foot } = modalShell({
      title: deviceText('Import configuration'),
      width: 460,
      onDismiss: () => close(null),
    });
    const close = (val) => { back.remove(); resolve(val); };

    let adopt = false;
    let local = false;
    let localTouched = false;
    let boards = false;
    const replaceLabel = backupName && backupName.trim()
      ? t('deviceReplaceNamed', {name: backupName.trim()}) : deviceText('Replace the original device');

    body.innerHTML = `
      <div style="font-size:13.5px; margin-bottom:12px">Replace this device's settings with the file's? The page may reload.</div>
      <label style="display:block; margin-bottom:8px"><input type="radio" name="impid"> Set up as new device<div class="desc" style="margin-left:22px">Assign its own name and ESPHome identity, so both devices are unique.</div></label>
      <label style="display:block; margin-bottom:12px"><input type="radio" name="impid"> <span id="impReplaceLbl"></span><div class="desc" style="margin-left:22px">Keeps the backup's name and ESPHome identity; the original device must stay offline.</div></label>
      <label style="display:block"><input type="checkbox" id="impLocal"> Restore Webview's local storage<div class="desc" style="margin-left:22px">Includes the Home Assistant signed in session and the Voice Satellite assist_satellite selection - two devices must not share one satellite.</div></label>${dashboards > 0 ? `
      <label style="display:block; margin-top:12px"><input type="checkbox" id="impBoards"> Import native dashboards<div class="desc" style="margin-left:22px; color:var(--error)">Replaces the dashboards with the same ID on this kiosk. If this kiosk is in a fleet that shares native dashboards, they are saved on the fleet leader and replace its dashboards on every kiosk in the fleet.</div></label>` : ''}`;
    const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      const node = walker.currentNode;
      const value = node.textContent.trim();
      if (value) node.textContent = node.textContent.replace(value, deviceText(value));
    }
    body.querySelector('#impReplaceLbl').textContent = replaceLabel;
    const radios = body.querySelectorAll('input[type=radio]');
    const localCb = body.querySelector('#impLocal');
    radios[0].checked = true;
    radios.forEach((r, i) => r.addEventListener('change', () => {
      adopt = i === 1;
      if (!localTouched) { local = adopt; localCb.checked = adopt; }
    }));
    localCb.addEventListener('change', () => {
      local = localCb.checked;
      localTouched = true;
    });
    body.querySelector('#impBoards')?.addEventListener('change', (e) => {
      boards = e.target.checked;
    });
    const cancel = document.createElement('button');
    cancel.className = 'btn-text';
    cancel.textContent = deviceText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const go = document.createElement('button');
    go.className = 'btn-primary';
    go.textContent = deviceText('Import');
    go.addEventListener('click', () => close({ adopt, local, dashboards: boards }));
    foot.append(cancel, go);
  });
}

export function openMediaBrowser() {
  return new Promise((resolve) => {
    const trail = [{ id: undefined, title: screensaverText('Media') }];

    const shell = modalShell({
      title: screensaverText('Media'),
      width: 520,
      onDismiss: () => close(null),
    });
    const close = (val) => { shell.close(); resolve(val); };

    // The breadcrumb trail stays visible above the scrolling list.
    const crumbs = document.createElement('div');
    crumbs.style.cssText =
      'flex:none; font-size:13px; color:var(--muted); margin-bottom:10px';
    shell.card.insertBefore(crumbs, shell.body);
    const list = shell.body;
    const foot = shell.foot;

    async function open(id, title, push) {
      if (push) trail.push({ id, title });
      crumbs.textContent = trail.map((c) => c.title).join('  ›  ');
      mediaPickerStatus(list, screensaverText('Loading…'));
      let node;
      try {
        const r = await cmd('haBrowseMedia', id ? { mediaContentId: id } : {});
        if (!r.ok) throw new Error(r.error || screensaverText('browse failed'));
        node = r.data;
      } catch (e) {
        list.textContent = '';
        const error = document.createElement('div');
        error.className = 'desc'; error.style.color = 'var(--error)';
        error.textContent = t('screensaverMediaBrowseError', {error: String(e)});
        list.appendChild(error);
        return;
      }
      list.innerHTML = '';
      for (const c of (node.children || [])) {
        const r = document.createElement('div'); r.className = 'row';
        const info = document.createElement('div'); info.className = 'info';
        const isCam = (c.media_content_id || '').startsWith('media-source://camera/');
        info.innerHTML = `<div class="name"></div><div class="desc"></div>`;
        info.querySelector('.name').textContent = c.title;
        info.querySelector('.desc').textContent =
          c.can_expand ? screensaverText('folder') : isCam ? screensaverText('camera') : (c.media_content_type || screensaverText('item'));
        r.appendChild(info);
        r.style.cursor = 'pointer';
        r.addEventListener('click', () => {
          if (c.can_expand) open(c.media_content_id, c.title, true);
          // HA's Immich source marks every photo can_play false, so a photo
          // is a pick as well.
          else if (c.can_play || c.media_class === 'image' || /^image\//.test(c.media_content_type || ''))
            close({ id: c.media_content_id, isFolder: false });
        });
        list.appendChild(r);
      }
      if (!node.children || !node.children.length)
        mediaPickerStatus(list, screensaverText('Nothing here.'));

      foot.innerHTML = '';
      const cancel = document.createElement('button');
      cancel.className = 'btn-text'; cancel.textContent = screensaverText('Cancel');
      cancel.addEventListener('click', () => close(null));
      const spacer = document.createElement('span'); spacer.className = 'spacer';
      foot.append(cancel, spacer);
      if (trail.length > 1 && node.can_expand) {
        const useFolder = document.createElement('button');
        useFolder.className = 'btn-ghost'; useFolder.textContent = screensaverText('Use this folder');
        // The id we browsed, not the one the folder reports about itself:
        // some media sources (the iCloud one) report an album under
        // their root id, which would cycle nothing.
        useFolder.addEventListener('click', () => close({ id: id || node.media_content_id, isFolder: true }));
        foot.appendChild(useFolder);
      }
    }
    open(undefined, screensaverText('Media'), false);
  });
}

// The launcher whitelist through the shared picker, which keeps the order
// the apps are arranged in (issue #1067). Resolves to the chosen
// [{package, label}] or null on cancel. The device's list comes first, so
// a failure says why. Saving rebuilds the value from that list, so labels
// refresh and uninstalled leftovers drop out, same as the on-device picker.
export async function openLauncherAppsPicker(current) {
  let apps = null;
  let failure = null;
  try {
    const r = await cmd('installedApps');
    if (!r.ok) throw new Error(r.error || launcherText('listing failed'));
    apps = Array.isArray(r.data) ? r.data : [];
  } catch (e) {
    failure = String(e);
  }
  if (failure !== null) {
    await new Promise((resolve) => {
      const shell = modalShell({
        title: launcherText('Apps'),
        width: 520,
        onDismiss: () => close(),
      });
      const message = document.createElement('div');
      message.className = 'desc';
      message.style.color = 'var(--error)';
      const paint = () => { message.textContent = t('launcherListError', {error: launcherError(failure)}); };
      const close = () => { document.removeEventListener('ks-settings-cached', paint); shell.close(); resolve(); };
      paint();
      document.addEventListener('ks-settings-cached', paint);
      shell.body.appendChild(message);
      const cancel = document.createElement('button');
      cancel.className = 'btn-text'; cancel.textContent = launcherText('Cancel');
      cancel.addEventListener('click', close);
      shell.foot.append(cancel);
    });
    return null;
  }
  const ids = await pickItems({ title: launcherText('Apps'), spec: appSpec(apps),
    selected: (current || []).map((a) => a.package) });
  if (!ids) return null;
  return ids.map((id) => apps.find((a) => String(a.package) === id)).filter(Boolean)
    .map((a) => ({ package: String(a.package), label: String(a.label) }));
}


/* ---- Wake to screensaver (issue #954) ---- */
// What can wake a dark panel back to the screensaver, in the device's
// order (wakeToScreensaverSources in definitions.dart).
export const WAKE_SOURCES = ['motion', 'face', 'proximity', 'person', 'power', 'touch'];

export function decodeWakeSources(value) {
  try {
    const list = JSON.parse(value || '[]');
    if (Array.isArray(list)) return new Set(list.filter((source) => WAKE_SOURCES.includes(source)));
  } catch (_) {}
  return new Set();
}

function wakeSourceLabel(source) {
  return {
    motion: screensaverText('Motion'),
    face: screensaverText('Face'),
    proximity: screensaverText('Proximity'),
    person: screensaverText('Person'),
    power: screensaverText('Power button'),
    touch: screensaverText('Touch'),
  }[source];
}

// The row's value: Off, All or the picks by name.
export function wakeSourcesText(picked) {
  if (!picked.size) return screensaverText('Off');
  if (picked.size === WAKE_SOURCES.length) return screensaverText('All');
  return WAKE_SOURCES.filter((source) => picked.has(source)).map(wakeSourceLabel).join(', ');
}

// The device's checkbox dialog. Resolves to the picked Set, or null on
// cancel. Touch is disabled, with what it needs as its hint, unless
// [touchReady].
export function openWakeSourcesPicker(title, current, touchReady) {
  return new Promise((resolve) => {
    const picked = new Set(current);
    const shell = modalShell({ title, width: 520, onDismiss: () => close(null) });
    const close = (val) => { shell.close(); resolve(val); };
    for (const source of WAKE_SOURCES) {
      const r = document.createElement('label');
      r.className = 'row';
      r.style.cursor = 'pointer';
      const info = document.createElement('div'); info.className = 'info';
      info.innerHTML = `<div class="name"></div>`;
      info.querySelector('.name').textContent = wakeSourceLabel(source);
      const box = document.createElement('input');
      box.type = 'checkbox';
      box.checked = picked.has(source);
      if (source === 'touch' && !touchReady) {
        box.disabled = true;
        r.style.cursor = 'default';
        box.style.opacity = '.45';
        info.querySelector('.name').style.opacity = '.45';
        const hint = document.createElement('div');
        hint.className = 'desc';
        hint.textContent = screensaverText('Requires both "Turn screen off after" and "Use a black screen instead."');
        info.appendChild(hint);
      }
      box.addEventListener('change', () => {
        if (box.checked) picked.add(source);
        else picked.delete(source);
      });
      // The checkbox leads the row, the whole row toggles it.
      r.append(box, info);
      shell.body.appendChild(r);
    }
    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = screensaverText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = screensaverText('Save');
    okBtn.addEventListener('click', () => close(picked));
    shell.foot.append(cancel, okBtn);
  });
}

/* ---- Show system toast notifications ---- */
// Where the app's toasts outside Settings come from, in the device's order
// (toastSources in definitions.dart). The setting stores the ones turned
// off.
export const TOAST_SOURCES = ['back', 'gestures', 'hold_mode', 'links', 'downloads', 'network',
  'updates', 'voice', 'timers', 'alarms', 'music_library', 'intercom', 'app_launcher', 'plugins'];

export function decodeToastsHidden(value) {
  try {
    const list = JSON.parse(value || '[]');
    if (Array.isArray(list)) return new Set(list.filter((source) => TOAST_SOURCES.includes(source)));
  } catch (_) {}
  return new Set();
}

function toastSourceLabel(source) {
  return deviceText({
    back: 'Back button hints',
    gestures: 'Gesture actions',
    hold_mode: 'Hold mode',
    links: 'Dashboard links',
    downloads: 'Downloads',
    network: 'Network status',
    updates: 'Update checks',
    voice: 'Voice Satellite notices',
    timers: 'Timers',
    alarms: 'Alarms',
    music_library: 'Music Library',
    intercom: 'Intercom',
    app_launcher: 'App Launcher',
    plugins: 'Plugin actions',
  }[source]);
}

// The row's value: All, None or the toasts shown by name.
export function toastsShownText(hidden) {
  if (!hidden.size) return deviceText('All');
  if (hidden.size === TOAST_SOURCES.length) return deviceText('None');
  return TOAST_SOURCES.filter((source) => !hidden.has(source)).map(toastSourceLabel).join(', ');
}

// The device's checkbox dialog, a box ticked per toast shown. Resolves to
// the Set turned off, or null on cancel.
export function openToastsPicker(title, hidden) {
  return new Promise((resolve) => {
    const off = new Set(hidden);
    const shell = modalShell({ title, width: 520, onDismiss: () => close(null) });
    const close = (val) => { shell.close(); resolve(val); };
    for (const source of TOAST_SOURCES) {
      const r = document.createElement('label');
      r.className = 'row';
      r.style.cursor = 'pointer';
      const info = document.createElement('div'); info.className = 'info';
      info.innerHTML = `<div class="name"></div>`;
      info.querySelector('.name').textContent = toastSourceLabel(source);
      const box = document.createElement('input');
      box.type = 'checkbox';
      box.checked = !off.has(source);
      box.addEventListener('change', () => {
        if (box.checked) off.delete(source);
        else off.add(source);
      });
      // The checkbox leads the row, the whole row toggles it.
      r.append(box, info);
      shell.body.appendChild(r);
    }
    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = deviceText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = deviceText('Save');
    okBtn.addEventListener('click', () => close(off));
    shell.foot.append(cancel, okBtn);
  });
}

// The struck-out eye a person hidden in Immich wears, the device's
// Icons.visibility_off_outlined traced in the page's stroke style.
const HIDDEN_ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"'
  + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
  + '<path d="M10.6 6.2A9.9 9.9 0 0 1 12 6c5 0 9 4.5 10 6a15.6 15.6 0 0 1-3.2 3.7"/>'
  + '<path d="M6.6 8.3C4.2 9.8 2.5 11.6 2 12c1 1.5 5 6 10 6 1.7 0 3.2-.5 4.5-1.2"/>'
  + '<path d="M9.9 9.9a3 3 0 0 0 4.2 4.2"/><path d="m3 3 18 18"/></svg>';

// The Immich album, people and tag pickers (issue #345): every name the
// server lists with a checkbox, resolving to the chosen [{id, name}] or
// null on cancel. Names only, no face thumbnails: the list is the same the
// device's picker shows. Saving rebuilds the value from the server's list,
// so renamed entries refresh and merged or deleted ones drop out.
export function openImmichNamesPicker({ title, command, current, none }) {
  return new Promise((resolve) => {
    const selected = new Set((current || []).map((n) => n.id));

    const shell = modalShell({
      title,
      width: 520,
      onDismiss: () => close(null),
    });
    const close = (val) => { shell.close(); resolve(val); };
    const list = shell.body;
    mediaPickerStatus(list, screensaverText('Loading…'));

    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = screensaverText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = screensaverText('Save'); okBtn.disabled = true;
    shell.foot.append(cancel, okBtn);

    (async () => {
      let options = [];
      try {
        const r = await cmd(command);
        if (!r.ok) throw new Error(r.error || screensaverText('listing failed'));
        options = r.data || [];
      } catch (e) {
        list.innerHTML = '';
        const err = document.createElement('div');
        err.className = 'desc'; err.style.color = 'var(--error)';
        err.textContent = t('screensaverMediaListError', {error: immichError(String(e.message || e))});
        list.appendChild(err);
        return;
      }
      list.innerHTML = '';
      if (!options.length) {
        const empty = document.createElement('div');
        empty.className = 'desc'; empty.style.color = 'var(--muted)';
        empty.textContent = none;
        list.appendChild(empty);
        return;
      }
      for (const option of options) {
        const r = document.createElement('label');
        r.className = 'row';
        r.style.cursor = 'pointer';
        const info = document.createElement('div'); info.className = 'info';
        const name = document.createElement('div'); name.className = 'name';
        name.textContent = option.name;
        info.appendChild(name);
        // Albums carry their size, which tells two similarly named ones
        // apart, and a person hidden in Immich says so under a struck-out
        // eye: the filter still works on them (issue #382).
        if (option.count != null) {
          const desc = document.createElement('div'); desc.className = 'desc';
          desc.textContent = t('screensaverMediaItems', {count: String(option.count)});
          info.appendChild(desc);
        } else if (option.hidden) {
          const desc = document.createElement('div');
          desc.className = 'desc with-icon';
          desc.innerHTML = HIDDEN_ICON + '<span></span>';
          desc.querySelector('span').textContent = screensaverText('Hidden');
          info.appendChild(desc);
        }
        const box = document.createElement('input');
        box.type = 'checkbox';
        box.checked = selected.has(option.id);
        box.addEventListener('change', () => {
          if (box.checked) selected.add(option.id);
          else selected.delete(option.id);
        });
        r.append(box, info);
        list.appendChild(r);
      }
      okBtn.disabled = false;
      okBtn.addEventListener('click', () => close(
        options.filter((o) => selected.has(o.id))
          .map((o) => ({ id: o.id, name: o.name })),
      ));
    })();
  });
}

export const IMMICH_SHARED_ALBUMS_ALL = 'all';

// Shared albums picker alongside All media (issue #2183): an All shared
// albums switch at the top and the server's shared:true albums below it.
// Resolves to 'all', a JSON string of [{id, name}] or null on cancel.
export function openImmichSharedAlbumsPicker({ title, current }) {
  return new Promise((resolve) => {
    let all = String(current || '').trim() === IMMICH_SHARED_ALBUMS_ALL;
    let parsed = [];
    if (!all) {
      try { parsed = JSON.parse(current || '[]') || []; } catch (_) {}
    }
    const selected = new Set(
      Array.isArray(parsed) ? parsed.map((n) => n && n.id).filter(Boolean) : [],
    );

    const shell = modalShell({
      title,
      width: 520,
      onDismiss: () => close(null),
    });
    const close = (val) => { shell.close(); resolve(val); };
    const list = shell.body;
    mediaPickerStatus(list, screensaverText('Loading…'));

    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = screensaverText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = screensaverText('Save'); okBtn.disabled = true;
    shell.foot.append(cancel, okBtn);

    (async () => {
      let options = [];
      try {
        const r = await cmd('immichAlbums');
        if (!r.ok) throw new Error(r.error || screensaverText('listing failed'));
        options = (r.data || []).filter((o) => o && o.shared === true);
      } catch (e) {
        list.innerHTML = '';
        const err = document.createElement('div');
        err.className = 'desc'; err.style.color = 'var(--error)';
        err.textContent = t('screensaverMediaListError', {error: immichError(String(e.message || e))});
        list.appendChild(err);
        return;
      }
      list.innerHTML = '';

      const allRow = document.createElement('div');
      allRow.className = 'row';
      const allInfo = document.createElement('div'); allInfo.className = 'info';
      const allName = document.createElement('div'); allName.className = 'name';
      allName.textContent = screensaverText('All shared albums');
      const allDesc = document.createElement('div'); allDesc.className = 'desc';
      allDesc.textContent = screensaverText('Include every shared album, including ones shared later.');
      allInfo.append(allName, allDesc);
      const sw = document.createElement('label'); sw.className = 'switch';
      const swInput = document.createElement('input');
      swInput.type = 'checkbox'; swInput.checked = all;
      const swSlider = document.createElement('span'); swSlider.className = 'slider';
      sw.append(swInput, swSlider);
      allRow.append(allInfo, sw);
      list.appendChild(allRow);

      const albumBoxes = [];
      if (!options.length) {
        const empty = document.createElement('div');
        empty.className = 'desc';
        empty.style.cssText = 'color:var(--muted); padding:10px 0 4px';
        empty.textContent = screensaverText('No shared albums yet.');
        list.appendChild(empty);
      } else {
        for (const option of options) {
          const r = document.createElement('label');
          r.className = 'row';
          const info = document.createElement('div'); info.className = 'info';
          const name = document.createElement('div'); name.className = 'name';
          name.textContent = option.name;
          info.appendChild(name);
          if (option.count != null) {
            const desc = document.createElement('div'); desc.className = 'desc';
            desc.textContent = t('screensaverMediaItems', {count: String(option.count)});
            info.appendChild(desc);
          }
          const box = document.createElement('input');
          box.type = 'checkbox';
          box.addEventListener('change', () => {
            if (box.checked) selected.add(option.id);
            else selected.delete(option.id);
          });
          r.append(box, info);
          list.appendChild(r);
          albumBoxes.push({ row: r, box, id: option.id });
        }
      }

      const syncBoxes = () => {
        for (const item of albumBoxes) {
          item.box.checked = all || selected.has(item.id);
          item.box.disabled = all;
          item.row.style.cursor = all ? 'default' : 'pointer';
          item.row.style.opacity = all ? '.55' : '';
        }
      };
      syncBoxes();
      swInput.addEventListener('change', () => {
        all = swInput.checked;
        syncBoxes();
      });

      okBtn.disabled = false;
      okBtn.addEventListener('click', () => close(
        all
          ? IMMICH_SHARED_ALBUMS_ALL
          : JSON.stringify(
              options.filter((o) => selected.has(o.id))
                .map((o) => ({ id: o.id, name: o.name })),
            ),
      ));
    })();
  });
}

// Per-entry Immich album override picker for Scheduled Screensavers: a
// Follow Immich Media setting switch at the top and every album from
// immichAlbums below it. Resolves to { albums: null } when following the
// global setting, { albums: [{id, name}] } ([] for All media) when
// overridden or null on cancel.
export function openImmichScheduleAlbumsPicker({ title, current }) {
  return new Promise((resolve) => {
    let follow = !Array.isArray(current);
    const selected = new Set(
      Array.isArray(current) ? current.map((n) => n && n.id).filter(Boolean) : [],
    );

    const shell = modalShell({
      title,
      width: 520,
      onDismiss: () => close(null),
    });
    const close = (val) => { shell.close(); resolve(val); };
    const list = shell.body;
    mediaPickerStatus(list, screensaverText('Loading…'));

    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = screensaverText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = screensaverText('Save'); okBtn.disabled = true;
    shell.foot.append(cancel, okBtn);

    (async () => {
      let options = [];
      try {
        const r = await cmd('immichAlbums');
        if (!r.ok) throw new Error(r.error || screensaverText('listing failed'));
        options = r.data || [];
      } catch (e) {
        list.innerHTML = '';
        const err = document.createElement('div');
        err.className = 'desc'; err.style.color = 'var(--error)';
        err.textContent = t('screensaverMediaListError', {error: immichError(String(e.message || e))});
        list.appendChild(err);
        return;
      }
      list.innerHTML = '';

      const followRow = document.createElement('div');
      followRow.className = 'row';
      const followInfo = document.createElement('div'); followInfo.className = 'info';
      const followName = document.createElement('div'); followName.className = 'name';
      followName.textContent = screensaverText('Follow Immich Media setting');
      const followDesc = document.createElement('div'); followDesc.className = 'desc';
      followDesc.textContent = screensaverText(
        'Use the media source chosen in Immich Media. Turn this off to pick albums for these hours or leave all unchecked for all media.',
      );
      followInfo.append(followName, followDesc);
      const sw = document.createElement('label'); sw.className = 'switch';
      const swInput = document.createElement('input');
      swInput.type = 'checkbox'; swInput.checked = follow;
      const swSlider = document.createElement('span'); swSlider.className = 'slider';
      sw.append(swInput, swSlider);
      followRow.append(followInfo, sw);
      list.appendChild(followRow);

      const albumBoxes = [];
      if (!options.length) {
        const empty = document.createElement('div');
        empty.className = 'desc';
        empty.style.cssText = 'color:var(--muted); padding:10px 0 4px';
        empty.textContent = screensaverText('No albums yet. Create one in Immich first.');
        list.appendChild(empty);
      } else {
        for (const option of options) {
          const r = document.createElement('label');
          r.className = 'row';
          const info = document.createElement('div'); info.className = 'info';
          const name = document.createElement('div'); name.className = 'name';
          name.textContent = option.name;
          info.appendChild(name);
          if (option.count != null) {
            const desc = document.createElement('div'); desc.className = 'desc';
            desc.textContent = t('screensaverMediaItems', {count: String(option.count)});
            info.appendChild(desc);
          }
          const box = document.createElement('input');
          box.type = 'checkbox';
          box.addEventListener('change', () => {
            if (box.checked) selected.add(option.id);
            else selected.delete(option.id);
          });
          r.append(box, info);
          list.appendChild(r);
          albumBoxes.push({ row: r, box, id: option.id });
        }
      }

      const syncBoxes = () => {
        for (const item of albumBoxes) {
          item.box.checked = !follow && selected.has(item.id);
          item.box.disabled = follow;
          item.row.style.cursor = follow ? 'default' : 'pointer';
          item.row.style.opacity = follow ? '.55' : '';
        }
      };
      syncBoxes();
      swInput.addEventListener('change', () => {
        follow = swInput.checked;
        syncBoxes();
      });

      okBtn.disabled = false;
      okBtn.addEventListener('click', () => close(
        follow
          ? { albums: null }
          : {
              albums: options.filter((o) => selected.has(o.id))
                .map((o) => ({ id: o.id, name: o.name })),
            },
      ));
    })();
  });
}
