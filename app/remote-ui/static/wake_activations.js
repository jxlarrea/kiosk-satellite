import { cameraAction, cameraListRow } from './cameras.js';
import { cmd, state } from './core.js';
import { watchUpdates } from './live.js';
import { deviceText, messageLanguage, voiceText } from './localization.js';
import { hintRow, modalShell, showToast } from './widgets.js';

/* ---- Wake word diagnostics ---- */
// The activations and near misses wake word diagnostics saved, as two groups
// under its switch, mirroring the device's page. Clips play here in the
// browser, not on the kiosk: whoever is reading this is usually not in the
// room.

let player = null; // { id, audio, url }

function stopPlayback() {
  if (!player) return;
  player.audio.pause();
  URL.revokeObjectURL(player.url);
  player = null;
}

function db(value) {
  return typeof value === 'number' ? `${value.toFixed(1)} dBFS` : '-∞ dBFS';
}

function stats(a) {
  return [
    typeof a.score === 'number' ? `${voiceText('Score')} ${a.score.toFixed(3)}` : null,
    typeof a.threshold === 'number' ? `${voiceText('Threshold')} ${a.threshold.toFixed(3)}` : null,
    `${voiceText('Peak level')} ${db(a.peakDb)}`,
    `${voiceText('Average level')} ${db(a.rmsDb)}`,
  ].filter(Boolean).join(' · ');
}

function when(a) {
  return new Date(a.at).toLocaleString(messageLanguage(), {
    weekday: 'short', month: 'short', day: 'numeric',
    hour: 'numeric', minute: '2-digit', second: '2-digit',
  });
}

async function clipUrl(a) {
  const r = await cmd('getWakeWordActivationAudio', { id: a.id });
  if (!r.ok) throw new Error(r.error || 'no clip');
  const bytes = Uint8Array.from(atob(r.data.base64), (c) => c.charCodeAt(0));
  return URL.createObjectURL(new Blob([bytes], { type: r.data.mimeType }));
}

// "office-tablet-hey-luna-20260926-124512.wav", "...-near-miss.wav" for a
// near miss: sorts by device, then word, then time in a downloads folder.
// The stop word's phrase ("ok-stop") already sets its clips apart.
function clipName(a) {
  const slug = (s) => String(s || '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  const at = new Date(a.at);
  const pad = (n) => String(n).padStart(2, '0');
  const stamp = `${at.getFullYear()}${pad(at.getMonth() + 1)}${pad(at.getDate())}-`
    + `${pad(at.getHours())}${pad(at.getMinutes())}${pad(at.getSeconds())}`;
  return [slug(state.device?.name) || 'kiosk', slug(a.wakeWord || a.engine), stamp,
    a.nearMiss ? 'near-miss' : ''].filter(Boolean).join('-') + '.wav';
}

async function download(a) {
  try {
    const url = await clipUrl(a);
    const link = document.createElement('a');
    link.href = url;
    link.download = clipName(a);
    document.body.appendChild(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
  } catch (_) {
    alert(voiceText('Download failed'));
  }
}

async function play(a, repaint) {
  const same = player && player.id === a.id;
  stopPlayback();
  repaint();
  if (same) return;
  try {
    const url = await clipUrl(a);
    const audio = new Audio(url);
    player = { id: a.id, audio, url };
    audio.addEventListener('ended', () => {
      if (player && player.audio === audio) { stopPlayback(); repaint(); }
    });
    repaint();
    await audio.play();
  } catch (_) {
    stopPlayback();
    repaint();
    alert(voiceText('Could not play the sound.'));
  }
}

/* ---- Submitting to improve KS-Wake ---- */
// The terms of the device's WakeSubmissionTermsDialog (wake_activations.dart):
// change both.
const TERMS = [
  ['<path d="M4 10v4M8 6v12M12 9v6M16 4v16M20 10v4"/>', 'What is sent',
    'The 3 second recording with everything the microphone heard, including voices. The wake word, its scores, the microphone settings, the device model, the app version and your language are sent with it.'],
  ['<path d="M12 3l7.5 3v5.5c0 4.5-3.2 8-7.5 9.5-4.3-1.5-7.5-5-7.5-9.5V6z"/>', 'Anonymous',
    "Your name, your kiosk's name, your accounts and your IP address are not stored. The IP address is only used to look up your country and region, which help with accents. A random ID that is only used for submissions shows which recordings came from the same kiosk."],
  ['<path d="M11 4l1.8 5.2L18 11l-5.2 1.8L11 18l-1.8-5.2L4 11l5.2-1.8zM19 15v5M16.5 17.5h5"/>', 'How it is used',
    'Recordings are used to improve wake words. They help validate the models. Some are also used to train improved versions of existing models.'],
  ['<circle cx="12" cy="12" r="9"/><path d="M14.8 9.6a3.7 3.7 0 1 0 0 4.8"/>', 'Ownership',
    'All wake word models remain the property of the author of Kiosk Satellite, including models improved with your recordings.'],
];

function acceptTerms() {
  return new Promise((resolve) => {
    const done = (ok) => { shell.close(); resolve(ok); };
    const shell = modalShell({ title: voiceText('Help improve KS-Wake'), width: 560 });
    const line = (cls, text) => {
      const p = document.createElement('p');
      p.className = cls;
      p.textContent = voiceText(text);
      return p;
    };
    shell.body.classList.add('submit-terms');
    shell.body.append(line('lead', 'Your recording goes to the author of Kiosk Satellite. Please read how it is used before you submit your first one.'));
    for (const [icon, title, text] of TERMS) {
      const section = document.createElement('section');
      section.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
        + ` stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icon}</svg><div><h4></h4></div>`;
      section.querySelector('h4').textContent = voiceText(title);
      section.lastElementChild.append(line('', text));
      shell.body.append(section);
    }
    shell.body.append(line('consent', 'Listen to each recording first. Only submit it if everyone you can hear agrees.'));
    for (const [text, cls, ok] of [[deviceText('Cancel'), 'btn-text', false], [voiceText('Accept and submit'), 'btn-primary', true]]) {
      const b = document.createElement('button');
      b.className = cls;
      b.textContent = text;
      b.addEventListener('click', () => done(ok));
      shell.foot.append(b);
    }
  });
}

const REASONS = {
  unreachable: 'Check the internet connection and try again.',
  too_many: 'Too many recordings were submitted. Try again later.',
  refused: 'The recording was not accepted.',
};
const sending = new Set();

async function submit(a, terms, repaint) {
  if (!terms.accepted) {
    if (!await acceptTerms()) return;
    terms.accepted = true;
  }
  sending.add(a.id);
  repaint();
  const r = await cmd('submitWakeWordRecording', { id: a.id, acceptTerms: true })
    .catch(() => ({ ok: false }));
  sending.delete(a.id);
  if (r.ok) a.submitted = true;
  repaint();
  showToast(r.ok
    ? { title: voiceText('Recording submitted'), message: voiceText('Thank you for helping improve KS-Wake.'), kind: 'success' }
    : { title: voiceText('Could not submit the recording.'), message: REASONS[r.error] ? voiceText(REASONS[r.error]) : '', kind: 'error' });
}

function submitButton(a, terms, repaint) {
  const label = a.submitted ? 'Submitted'
    : a.canSubmit ? 'Submit to improve KS-Wake' : 'Only KS-Wake recordings can be submitted.';
  const busy = sending.has(a.id);
  const button = cameraAction(voiceText(label), () => submit(a, terms, repaint), false,
    a.submitted ? 'cloudDone' : 'cloudUpload', a.submitted || !a.canSubmit || busy);
  if (a.submitted) button.classList.add('submitted');
  if (busy) {
    button.innerHTML = '<span class="fleet-spinner"></span>';
    button.setAttribute('aria-busy', 'true');
  }
  return button;
}

function row(a, terms, repaint) {
  const playing = player && player.id === a.id;
  const action = cameraAction(voiceText(playing ? 'Stop' : 'Play'),
    () => play(a, repaint), false, playing ? 'stop' : 'play');
  const save = cameraAction(voiceText('Download'), () => download(a), false, 'download');
  const r = cameraListRow(a.wakeWord || a.engine, '', [action, save, submitButton(a, terms, repaint)],
    { onClick: () => play(a, repaint) });
  // Date, then the numbers, then what vsWakeWord heard: one fact a line,
  // the same three lines the device shows.
  const desc = r.querySelector('.desc');
  desc.append(a.stop ? `${voiceText('Stop word')} · ${when(a)}` : when(a),
    document.createElement('br'), stats(a));
  if (a.clipped > 0) {
    const clipped = document.createElement('strong');
    clipped.style.color = 'var(--error)';
    clipped.textContent = '  ' + voiceText('Clipped');
    desc.append(clipped);
  }
  if (a.decoded) {
    const heard = document.createElement('span');
    heard.style.fontFamily = 'monospace';
    heard.textContent = `${voiceText('Heard')} [${a.decoded}]`;
    desc.append(document.createElement('br'), heard);
  }
  return r;
}

// Hung under the switch after every settings render. Follows the device: a
// new activation or near miss, the switch flipping, a clear.
export function mountWakeActivations(root) {
  const toggle = root.querySelector('[data-key="wake_word.diagnostics"]');
  const card = toggle?.closest('.card');
  if (!card) return;
  card.parentNode.querySelector(':scope > #wakeActivations')?.remove();
  const list = document.createElement('div');
  list.id = 'wakeActivations';
  card.after(list);

  let last = null;
  const terms = { accepted: false };
  const group = (title, entries, empty, repaint) => {
    const h = document.createElement('h2');
    h.className = 'card-title';
    h.textContent = voiceText(title);
    const c = document.createElement('div');
    c.className = 'card';
    if (!entries.length) c.appendChild(hintRow(voiceText(empty)));
    for (const a of entries) c.appendChild(row(a, terms, repaint));
    list.append(h, c);
  };
  const render = () => {
    list.innerHTML = '';
    if (!last || !last.enabled) return;
    if ([...(last.activations || []), ...(last.nearMisses || [])].some((a) => a.canSubmit)) {
      const hint = hintRow(voiceText('Submit false activations and missed wake words to help improve KS-Wake.'));
      hint.classList.add('page-hint');
      list.append(hint);
    }
    group('Activations', last.activations || [],
      'No wake word activations recorded yet.', render);
    group('Near misses', last.nearMisses || [],
      'No near misses recorded yet.', render);
  };
  const refresh = async () => {
    const r = await cmd('getWakeWordActivations');
    if (!r.ok) return;
    last = r.data;
    terms.accepted = last.termsAccepted === true;
    // The clip playing may have been pushed out of the ten.
    const kept = [...(last.activations || []), ...(last.nearMisses || [])];
    if (player && !kept.some((a) => a.id === player.id)) stopPlayback();
    render();
  };
  watchUpdates(['wakeword-activations'], refresh, { owner: list });
}
