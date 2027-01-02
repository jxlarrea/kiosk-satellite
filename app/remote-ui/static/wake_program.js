import { cameraAction, cameraIcon } from './cameras.js';
import { cmd } from './core.js';
import { deviceText, t, voiceText } from './localization.js';
import { modalShell } from './widgets.js';

/* ---- KS-Wake Improvement Program ---- */
// The banner over the wake word diagnostics switch and its two dialogs,
// mirroring the device's (wake_program.dart): change both.

const CHECK = '<circle cx="12" cy="12" r="9"/><path d="m8 12.3 2.8 2.8L16 9.6"/>';
const svg = (path) => '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"'
  + ` stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text) e.textContent = text;
  return e;
}

// The four bars of the mark (branding/mark.svg), at its proportions, as a
// wake word standing out of quiet room noise. Height and color.
const WORD = [[81.5], [150], [252, '#18bcf2'], [209, '#f2b705'], [404, '#3fbf5f'], [214, '#e8604c']];
const WIDE = [...WORD, [135], [175], [81.5]];
const SMALL = [...WORD, [110]];

function bars(list, pitch, cls) {
  const k = pitch / 119.5;
  const w = 81.5 * k;
  const tall = 404 * k;
  const width = (list.length - 1) * pitch + w;
  return `<svg class="${cls}" width="${width.toFixed(1)}" height="${tall.toFixed(1)}" aria-hidden="true">`
    + list.map(([h, color = '#3a5b5e'], i) => `<rect x="${(i * pitch).toFixed(1)}" y="${((tall - h * k) / 2).toFixed(1)}"`
      + ` width="${w.toFixed(1)}" height="${(h * k).toFixed(1)}" rx="${(w / 2).toFixed(1)}" fill="${color}"`
      + ` style="animation-delay:${i * 30}ms"/>`).join('') + '</svg>';
}

// KS-Wake in bold, wherever a language puts it in the name.
function programName() {
  const h = el('h2');
  const [before, ...after] = voiceText('KS-Wake Improvement Program').split('KS-Wake');
  h.append(before, el('b', '', 'KS-Wake'), after.join('KS-Wake'));
  return h;
}

// The sentence with the submit button's own icon in it.
function howTo() {
  const p = el('p', 'body');
  const [before, after] = t('voiceProgramHowTo', { icon: '\n' }).split('\n');
  const icon = el('span', 'glyph');
  icon.innerHTML = cameraIcon('cloudUpload');
  icon.setAttribute('role', 'img');
  icon.setAttribute('aria-label', voiceText('Submit to improve KS-Wake'));
  p.append(before, icon, after || '');
  return p;
}

function kind(title, text) {
  const p = el('p');
  p.append(el('b', '', voiceText(title)), voiceText(text));
  return p;
}

// Redrawn only when it says something else, so an update of the recordings
// neither drops the focus nor replays the bars.
export function drawProgram(root, { joined, diagnostics }) {
  const shown = JSON.stringify([joined, !!diagnostics, voiceText('Join'), voiceText('Joined')]);
  if (root.dataset.shown === shown) return;
  const rises = root.dataset.joined === 'false' && joined;
  const focused = root.contains(document.activeElement);
  root.dataset.shown = shown;
  root.dataset.joined = String(!!joined);
  const box = el('section', `ks-program${rises ? ' rise' : ''}`);
  const copy = el('div', 'copy');
  copy.append(programName());
  const actions = el('div', 'actions');
  const button = el('button', joined ? 'leave' : 'join', voiceText(joined ? 'Leave' : 'Join'));
  button.type = 'button';
  const change = async (to) => {
    button.disabled = true;
    await cmd('setWakeWordProgram', { joined: to }).catch(() => ({ ok: false }));
    button.disabled = false;
  };
  actions.append(button);
  if (joined) {
    button.addEventListener('click', () => change(false));
    const mark = el('span', 'joined');
    mark.innerHTML = svg(CHECK);
    mark.append(voiceText('Joined'));
    actions.append(mark);
    if (diagnostics) {
      const kinds = el('div', 'kinds');
      kinds.append(kind('False positives', 'The kiosk activated but nobody said the wake word.'),
        kind('Near misses', 'Someone said the wake word but the kiosk did not activate.'));
      copy.append(howTo(), kinds);
    } else {
      copy.append(el('p', 'body', voiceText('Thank you for taking part. Turn on wake word diagnostics below to record activations and near misses. You can then submit them from this page.')));
    }
  } else {
    button.addEventListener('click', async () => { if (await acceptTerms()) await change(true); });
    copy.append(el('p', 'body', voiceText('Help improve KS-Wake by submitting recordings of false positives and near misses. Submissions are anonymous and only the wake word recordings you manually choose are sent. Available for KS-Wake wake words only.')));
  }
  actions.insertAdjacentHTML('beforeend', bars(SMALL, 15, 'art small'));
  copy.append(actions);
  box.append(copy);
  box.insertAdjacentHTML('beforeend', bars(WIDE, 29, 'art wide'));
  root.replaceChildren(box);
  if (focused) button.focus();
}

const TERMS = [
  ['<path d="M4 10v4M8 6v12M12 9v6M16 4v16M20 10v4"/>', 'What is sent',
    'Only the recordings you submit. Each one is 3 seconds long and has everything the microphone heard, including voices. The wake word, its scores, the microphone settings, the device model, the app version and your language are sent with it.'],
  ['<path d="M12 3l7.5 3v5.5c0 4.5-3.2 8-7.5 9.5-4.3-1.5-7.5-5-7.5-9.5V6z"/>', 'Anonymous',
    "Your name, your kiosk's name, your accounts and your IP address are not stored. The IP address is only used to look up your country and region, which help with accents. A random ID that is only used for submissions shows which recordings came from the same kiosk."],
  ['<path d="M11 4l1.8 5.2L18 11l-5.2 1.8L11 18l-1.8-5.2L4 11l5.2-1.8zM19 15v5M16.5 17.5h5"/>', 'How it is used',
    'Recordings are used to improve wake words. They help validate the models. Some are also used to train improved versions of existing models.'],
  ['<circle cx="12" cy="12" r="9"/><path d="M14.8 9.6a3.7 3.7 0 1 0 0 4.8"/>', 'Ownership',
    'All wake word models remain the property of the author of Kiosk Satellite, including models improved with your recordings.'],
];
const RULES = [
  [CHECK, 'Submit false positives', 'The kiosk activated but nobody said the wake word.', 'yes'],
  [CHECK, 'Submit near misses too', 'Someone said the wake word but the kiosk did not activate. These help just as much.', 'yes'],
  ['<circle cx="12" cy="12" r="9"/><path d="m9 9 6 6m0-6-6 6"/>', 'Do not submit correct detections', 'Someone said the wake word and the kiosk activated as it should.', 'no'],
];

// A dialog of points with Cancel and one way on. Resolves to whether it was
// taken.
function ask(title, confirm, build) {
  return new Promise((resolve) => {
    const shell = modalShell({ title: voiceText(title), width: 560 });
    const done = (ok) => { shell.close(); resolve(ok); };
    shell.body.classList.add('program-dialog');
    build(shell.body);
    for (const [text, cls, ok] of [[deviceText('Cancel'), 'btn-text', false], [voiceText(confirm), 'btn-primary', true]]) {
      const b = el('button', cls, text);
      b.addEventListener('click', () => done(ok));
      shell.foot.append(b);
    }
  });
}

function points(list) {
  return list.map(([icon, title, text, cls = '']) => {
    const section = el('section', cls);
    section.innerHTML = svg(icon);
    const words = el('div');
    words.append(el('h4', '', voiceText(title)), el('p', '', voiceText(text)));
    section.append(words);
    return section;
  });
}

function acceptTerms() {
  return ask('Join the KS-Wake Improvement Program', 'Accept and join', (body) => body.append(
    el('p', '', voiceText('Recordings you submit go to the author of Kiosk Satellite. Please read how they are used before you join.')),
    ...points(TERMS),
    el('p', 'strong', voiceText('Joining turns on wake word diagnostics. You can leave at any time. Recordings you already submitted are kept.'))));
}

// How loud the clip is along its length, as the device's pcm16Outline.
function levels(bytes, count) {
  const samples = new Int16Array(bytes.buffer.slice(44, 44 + ((bytes.length - 44) & ~1)));
  const rms = Array.from({ length: count }, (_, i) => {
    const part = samples.subarray(Math.floor(samples.length * i / count), Math.floor(samples.length * (i + 1) / count));
    return part.length ? Math.sqrt(part.reduce((sum, v) => sum + v * v, 0) / part.length) : 0;
  });
  const loudest = Math.max(...rms);
  return rms.map((v) => (loudest > 0 ? Math.sqrt(v / loudest) : 0));
}

function clipBars(bytes, word) {
  return levels(bytes, 16).map((level, i) => {
    const h = 4 + 28 * level;
    const at = (i + .5) / 16;
    return `<rect x="${i * 8}" y="${((32 - h) / 2).toFixed(1)}" width="4" height="${h.toFixed(1)}" rx="2"`
      + `${word && at >= word[0] && at <= word[1] ? ' class="word"' : ''}/>`;
  }).join('');
}

// What to submit and what not, with the recording itself to listen to,
// before each submission.
export function confirmSubmission(a, { when, bytes, play, playing }) {
  return ask('Submit this recording?', 'Submit', (body) => {
    const clip = el('div', 'clip');
    const draw = () => {
      const on = playing();
      const b = cameraAction(voiceText(on ? 'Stop' : 'Play'), play, false, on ? 'stop' : 'play');
      clip.firstElementChild?.replaceWith(b);
      return b;
    };
    const words = el('div', 'words');
    words.append(el('b', '', a.wakeWord || a.engine),
      el('span', '', `${voiceText(a.nearMiss ? 'Near miss' : 'Activation')} · ${when}`));
    const wave = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    wave.setAttribute('width', '124');
    wave.setAttribute('height', '32');
    wave.setAttribute('aria-hidden', 'true');
    clip.append(draw(), words, wave);
    bytes.then((b) => { wave.innerHTML = clipBars(b, a.word); }, () => {});
    // The clip ends on its own, and the row under the dialog plays it too.
    let was = playing();
    const timer = setInterval(() => {
      if (!clip.isConnected) { clearInterval(timer); return; }
      if (playing() !== was) { was = !was; draw(); }
    }, 100);
    body.append(clip, ...points(RULES),
      el('p', 'strong', voiceText('Listen to the recording first. Only submit it if everyone you can hear agrees.')));
  });
}
