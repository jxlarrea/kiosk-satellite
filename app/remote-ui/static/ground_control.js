/* The Ground Control page's status rows under its switch, as on the device
   (ground_control_settings.dart): found or not, signed in or not, who is
   enrolled, Open for the Ground Control app and its version, architecture
   and whether it runs on the CPU or on a GPU with CUDA, OpenVINO or Vulkan. */

import { t, voiceText } from './localization.js';
import { cmd, state } from './core.js';
import { readOnlyRow } from './device.js';
import { watchUpdates } from './live.js';
import { messageBox } from './widgets.js';

// As GroundControlManager.runsOn: what the GPU is used through, and CUDA for
// a Ground Control from before the OpenVINO and Vulkan images, which only
// says whether the speaker model is on a GPU.
function runsOn(install) {
  if (typeof install.gpu !== 'string') return install.onGpu === true ? 'CUDA' : 'CPU';
  if (!install.gpu) return 'CPU';
  return { cuda: 'CUDA', openvino: 'OpenVINO', vulkan: 'Vulkan' }[install.gpu] || install.gpu;
}

function statusWord(row, text, color) {
  const span = row.lastElementChild;
  span.textContent = text;
  span.style.cssText = `white-space:nowrap; font-weight:500; color:${color}`;
}

async function paint(tab) {
  const gen = (tab._gcGen || 0) + 1;
  tab._gcGen = gen;
  const enabledRow = tab.querySelector('[data-key="ground_control.enabled"]');
  // Under the switch and the address it uses, as on the device.
  const anchorRow = tab.querySelector('[data-key="ground_control.address"]') || enabledRow;
  let status = {};
  try {
    const r = await cmd('groundControlStatus', {});
    if (r.ok) status = r.data || {};
  } catch (_) {}
  if (tab._gcGen !== gen) return;
  tab.querySelectorAll('.gc-status').forEach((r) => r.remove());
  if (!enabledRow || status.enabled !== true) return;
  const names = (status.people || []).map((p) => `${p.name || ''}`).filter(Boolean);
  const states = {
    connected: ['Connected', 'var(--primary)', names.length ? names.join(', ') : voiceText('Nobody is enrolled yet.')],
    connecting: ['Connecting', 'var(--muted)', status.baseUrl || ''],
    unreachable: ['Not reachable', 'var(--warn)', status.baseUrl || ''],
    waiting_ha: ['Waiting for Home Assistant', 'var(--warn)', voiceText("Ground Control can't connect to Home Assistant. The kiosk keeps trying.")],
    refused: ['Sign-in refused', 'var(--warn)', voiceText("Home Assistant refused this kiosk's token.")],
    pending: ['Waiting for approval', 'var(--warn)', voiceText('Approve this kiosk on the Kiosks page of the Ground Control app.')],
    declined: ['Declined', 'var(--warn)', voiceText('This kiosk was declined in the Ground Control app. Approve it on the Kiosks page.')],
    unsigned: ['Not accepted', 'var(--warn)', voiceText("This build of Kiosk Satellite can't connect to Ground Control.")],
  };
  const [word, color, detail] = states[status.status]
    || ['Searching', 'var(--muted)', voiceText('Looking for Ground Control on the network.')];
  const row = readOnlyRow(voiceText('Ground Control'), detail, '', false);
  statusWord(row, voiceText(word), color);
  row.classList.add('gc-status');
  anchorRow.after(row);
  if (!status.appUrl) return;
  const app = readOnlyRow(voiceText('Ground Control app'), voiceText('People, enrollment, sessions and settings.'), '', false);
  app.classList.add('gc-status');
  const open = document.createElement('button');
  open.type = 'button';
  open.className = 'btn-ghost';
  open.textContent = voiceText('Open');
  open.style.flexShrink = '0';
  open.addEventListener('click', () => window.open(status.appUrl, '_blank', 'noopener'));
  app.appendChild(open);
  row.after(app);
  // What the service said about itself when the kiosk connected. An older
  // Ground Control only gives its version.
  const install = status.install || {};
  const values = [];
  if (status.version) values.push(['Version', status.version]);
  if (install.arch) values.push(['Architecture', install.arch]);
  if (install.install) values.push(['Runs on', runsOn(install)]);
  let last = app;
  for (const [title, text] of values) {
    const info = readOnlyRow(voiceText(title), '', text, false);
    info.lastElementChild.style.color = 'var(--muted)';
    info.classList.add('gc-status');
    last.after(info);
    last = info;
  }
}

/* Called after every render of the Ground Control tab. */
export function renderGroundControl(tab) {
  if (!tab) return;
  paint(tab);
  if (!tab._gcWatch) {
    tab._gcWatch = watchUpdates(['ground-control'], () => paint(tab), { owner: tab });
  }
}

/* ---- The GC tag on settings outside Ground Control ---- */

// MDI face-recognition, account-voice and hub, the icons of Vision Match,
// Voice Match and Fleet Management.
const FACE_ICON = 'M9,11.75A1.25,1.25 0 0,0 7.75,13A1.25,1.25 0 0,0 9,14.25A1.25,1.25 0 0,0 10.25,13A1.25,1.25 0 0,0 9,11.75M15,11.75A1.25,1.25 0 0,0 13.75,13A1.25,1.25 0 0,0 15,14.25A1.25,1.25 0 0,0 16.25,13A1.25,1.25 0 0,0 15,11.75M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2M12,20A8,8 0 0,1 4,12C3.97,11.71 3.97,11.43 4,11.14C6.38,10.1 8.27,8.17 9.26,5.77C11.13,8.42 14.17,10 17.42,10C18.18,10 18.93,9.91 19.67,9.74C20.92,14 18.5,18.43 14.26,19.67C13.5,19.89 12.76,20 12,20M0,2A2,2 0 0,1 2,0H6V2H2V6H0V2M24,22A2,2 0 0,1 22,24H18V22H22V18H24V22M2,24A2,2 0 0,1 0,22V18H2V22H6V24H2M22,0A2,2 0 0,1 24,2V6H22V2H18V0H22Z';
const VOICE_ICON = 'M9,5A4,4 0 0,1 13,9A4,4 0 0,1 9,13A4,4 0 0,1 5,9A4,4 0 0,1 9,5M9,15C11.67,15 17,16.34 17,19V21H1V19C1,16.34 6.33,15 9,15M16.76,5.36C18.78,7.56 18.78,10.61 16.76,12.63L15.08,10.94C15.92,9.76 15.92,8.23 15.08,7.05L16.76,5.36M20.07,2C24,6.05 23.97,12.11 20.07,16L18.44,14.37C21.21,11.19 21.21,6.65 18.44,3.63L20.07,2Z';
const FLEET_ICON = 'M17,16l-4-4V8.82C14.16,8.4,15,7.3,15,6c0-1.66-1.34-3-3-3S9,4.34,9,6c0,1.3,0.84,2.4,2,2.82V12l-4,4H3v5h5v-3.05l4-4.2l4,4.2V21h5v-5H17z';

// The tag after the title of a setting that only works with Ground Control,
// in its feature's icon (vision, voice or fleet). A click says what it means.
// Mirrors the device's GroundControlTag.
export function groundControlTag(feature) {
  const tag = document.createElement('button');
  tag.type = 'button';
  tag.className = 'gc-tag';
  tag.setAttribute('aria-label', t('groundControlTagHint', {}, 'A Ground Control setting. Learn more'));
  const icon = feature === 'voice' ? VOICE_ICON : feature === 'fleet' ? FLEET_ICON : FACE_ICON;
  tag.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${icon}"/></svg><span>GC</span>`;
  tag.addEventListener('click', (e) => {
    e.preventDefault();
    e.stopPropagation();
    messageBox({
      title: () => t('groundControlTagTitle', {}, 'A Ground Control setting'),
      message: () => (feature === 'voice'
        ? t('groundControlTagVoice', {}, 'This setting needs Kiosk Satellite Ground Control and Voice Match.')
        : feature === 'fleet'
        ? t('groundControlTagFleet', {}, 'This setting needs Kiosk Satellite Ground Control and Fleet Management.')
        : t('groundControlTagVision', {}, 'This setting needs Kiosk Satellite Ground Control and Face Recognition.')),
      buttons: ['Close'],
      buttonText: () => t('commonClose', {}, 'Close'),
    });
  });
  return tag;
}

// A Ground Control setting's value in a few words, for its row under
// Vision Match > Used in other settings. The device's groundControlValueText.
export function groundControlValueText(key) {
  const s = (state.settings || []).find((o) => o.key === key);
  if (!s) return '';
  if (typeof s.value === 'boolean') {
    return s.value ? t('groundControlValueOn', {}, 'On') : t('groundControlValueOff', {}, 'Off');
  }
  return s.optionLabels?.[s.value] || String(s.value ?? '');
}
