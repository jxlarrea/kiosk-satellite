import { t } from './localization.js';
import { messageBox } from './widgets.js';

/* The code editor of the remote dashboard editor: a dashboard, one of its
   views or one of its cards as YAML. The kiosk writes the YAML from the
   stored document each time the editor opens, checks what is typed as it
   is typed, and saves only code that passes its check and that it could
   draw. Nothing typed here is stored as text, so the code read next time
   is the kiosk's own writing of what it understood. */

const SVG = 'http://www.w3.org/2000/svg';
const CLOSE = 'M19,6.41L17.59,5L12,10.59L6.41,5L5,6.41L10.59,12L5,17.59L6.41,19L12,13.41L17.59,19L19,17.59L13.41,12L19,6.41Z';
const BACK = 'M20,11V13H8L13.5,18.5L12.08,19.92L4.16,12L12.08,4.08L13.5,5.5L8,11H20Z';
const ERROR = 'M13,13H11V7H13M13,17H11V15H13M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2Z';
const WARNING = 'M13,14H11V10H13M13,18H11V16H13M1,21H23L12,2L1,21Z';
const INFO = 'M11,9H13V7H11M12,20C7.59,20 4,16.41 4,12C4,7.59 7.59,4 12,4C16.41,4 20,7.59 20,12C20,16.41 16.41,20 12,20M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2M11,17H13V11H11V17Z';
const CHEVRON = 'M7.41,8.58L12,13.17L16.59,8.58L18,10L12,16L6,10L7.41,8.58Z';
const CHECK = 'M12,2A10,10 0 0,1 22,12A10,10 0 0,1 12,22A10,10 0 0,1 2,12A10,10 0 0,1 12,2M11,16.5L18,9.5L16.59,8.09L11,13.67L7.91,10.59L6.5,12L11,16.5Z';

/// The icon of the button that opens the editor.
export const CODE_ICON = 'M14.6,16.6L19.2,12L14.6,7.4L16,6L22,12L16,18L14.6,16.6M9.4,16.6L4.8,12L9.4,7.4L8,6L2,12L8,18L9.4,16.6Z';

// What the kiosk found, by its code, in the app's language. A code not
// listed here carries its own words: what the YAML reader or the dashboard
// itself said.
const ISSUES = {
  tooLarge: 'nativeDashboardsCodeTooLarge',
  tooDeep: 'nativeDashboardsCodeTooDeep',
  alias: 'nativeDashboardsCodeAlias',
  keyNotText: 'nativeDashboardsCodeKeyNotText',
  badNumber: 'nativeDashboardsCodeBadNumber',
  unknownKey: 'nativeDashboardsCodeUnknownKey',
  unknownKeySuggest: 'nativeDashboardsCodeUnknownKeySuggest',
  unknownCardType: 'nativeDashboardsCodeUnknownCardType',
  cannotHold: 'nativeDashboardsCodeCannotHold',
  expectText: 'nativeDashboardsCodeExpectText',
  expectNumber: 'nativeDashboardsCodeExpectNumber',
  expectWhole: 'nativeDashboardsCodeExpectWhole',
  expectFlag: 'nativeDashboardsCodeExpectFlag',
  expectList: 'nativeDashboardsCodeExpectList',
  expectMap: 'nativeDashboardsCodeExpectMap',
  wrongValue: 'nativeDashboardsCodeWrongValue',
  emptyValue: 'nativeDashboardsCodeEmptyValue',
  emptyEntry: 'nativeDashboardsCodeEmptyEntry',
  unknownValue: 'nativeDashboardsCodeUnknownValue',
  rootNotMap: 'nativeDashboardsCodeRootNotMap',
  entryNotMap: 'nativeDashboardsCodeEntryNotMap',
  readOnlyKey: 'nativeDashboardsCodeReadOnlyKey',
  badPath: 'nativeDashboardsCodeBadPath',
  repeatedViewPath: 'nativeDashboardsCodeRepeatedViewPath',
  retiredKey: 'nativeDashboardsCodeRetiredKey',
  outOfRange: 'nativeDashboardsCodeOutOfRange',
  tooSmall: 'nativeDashboardsCodeTooSmall',
  missingKey: 'nativeDashboardsCodeMissingKey',
  badEntity: 'nativeDashboardsCodeBadEntity',
  unknownEntity: 'nativeDashboardsCodeUnknownEntity',
  wrongDomain: 'nativeDashboardsCodeWrongDomain',
  badService: 'nativeDashboardsCodeBadService',
  badTime: 'nativeDashboardsCodeBadTime',
  badBound: 'nativeDashboardsCodeBadBound',
  badGradient: 'nativeDashboardsCodeBadGradient',
  unknownColor: 'nativeDashboardsCodeUnknownColor',
  badIcon: 'nativeDashboardsCodeBadIcon',
  badMediaQuery: 'nativeDashboardsCodeBadMediaQuery',
  unknownView: 'nativeDashboardsCodeUnknownView',
  unknownPopup: 'nativeDashboardsCodeUnknownPopup',
  stillUsed: 'nativeDashboardsCodeStillUsed',
  linksStop: 'nativeDashboardsCodeLinksStop',
  duplicateId: 'nativeDashboardsCodeDuplicateId',
  drawFailed: 'nativeDashboardsCodeDrawFailed',
  drawFailedCard: 'nativeDashboardsCodeDrawFailedCard',
};

/// What the dashboard already held that only takes room: a key the app does
// not read, or one with no value. Anything else it already held is an
// issue it already had.
const UNUSED = new Set(['unknownKey', 'unknownKeySuggest', 'emptyValue', 'emptyEntry']);

/// The issues about what the dashboard already held before anything was
/// typed, in two lists: its unused lines, and its other issues.
export function keptIssues(warnings) {
  const kept = (warnings || []).filter((w) => w.kept);
  return { unused: kept.filter((w) => UNUSED.has(w.code)), earlier: kept.filter((w) => !UNUSED.has(w.code)) };
}

// What an issue the kiosk found says, in the app's language.
export function issueText(issue) {
  const id = ISSUES[issue.code];
  return id ? t(id, issue.args || {}, issue.message) : issue.args?.detail || issue.message || '';
}

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
}

function icon(path, size = 20) {
  const svg = document.createElementNS(SVG, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('width', String(size));
  svg.setAttribute('height', String(size));
  svg.setAttribute('aria-hidden', 'true');
  const p = document.createElementNS(SVG, 'path');
  p.setAttribute('fill', 'currentColor');
  p.setAttribute('d', path);
  svg.appendChild(p);
  return svg;
}

function iconButton(path, label, onClick) {
  const b = el('button', 'icon-btn nds-icon-btn');
  b.type = 'button';
  b.title = label;
  b.setAttribute('aria-label', label);
  b.appendChild(icon(path));
  b.addEventListener('click', (e) => { e.stopPropagation(); onClick(); });
  return b;
}

/// YAML as its lines, each a list of [kind, text] pieces, for the colors
/// of the code field. The kinds are key, str (text in quotes and the lines
/// of a block), num, atom (true, false and null), com (a comment) and
/// punct (dashes, colons and a block's mark). Anything else has no kind.
/// It reads a line at a time and never refuses one: text that is not
/// YAML yet is colored as far as it goes.
export function yamlTokens(text) {
  const out = [];
  // The indent of the line that opened a block of text, or -1.
  let block = -1;
  for (const line of text.split('\n')) {
    const indent = line.match(/^ */)[0].length;
    if (block >= 0) {
      if (!line.trim() || indent > block) { out.push([['str', line]]); continue; }
      block = -1;
    }
    const pieces = [];
    let rest = line;
    const take = (kind, n) => {
      if (n <= 0) return;
      pieces.push([kind, rest.slice(0, n)]);
      rest = rest.slice(n);
    };
    take('', indent);
    let m;
    while ((m = rest.match(/^-(\s+|$)/))) { take('punct', 1); take('', m[0].length - 1); }
    m = rest.match(/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^\s#'"[\]{},&*!|>%@`][^#]*?)(\s*):(?=\s|$)/);
    if (m) {
      take('key', m[1].length);
      take('', m[2].length);
      take('punct', 1);
      take('', rest.match(/^\s*/)[0].length);
    }
    if (rest.startsWith('#')) { take('com', rest.length); out.push(pieces); continue; }
    // Text in quotes, then what follows it on the line.
    m = rest.match(/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*')/);
    if (m) take('str', m[1].length);
    const note = rest.search(m ? /\s*#/ : /\s#/);
    const value = note < 0 ? rest : rest.slice(0, note);
    const said = value.trim();
    if (!m && /^[|>](?:[+-]?\d?|\d[+-]?)$/.test(said)) {
      take('punct', value.length);
      block = indent;
    } else {
      take(m ? '' : /^(?:true|false|null|~)$/i.test(said) ? 'atom'
        : /^[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?$/i.test(said) ? 'num' : '', value.length);
    }
    if (rest) {
      take('', rest.match(/^\s*/)[0].length);
      take('com', rest.length);
    }
    out.push(pieces);
  }
  return out;
}

/// A key typed in the code field: what the field holds after it, or null
/// to let the browser handle the key. Tab indents by two spaces, a line or
/// every line picked, and Shift+Tab takes them back. Enter keeps the
/// line's indent, two spaces deeper after a line that opens a list or an
/// object.
export function codeKey({ value, start, end }, { key, shift = false }) {
  if (key === 'Tab') {
    const from = value.lastIndexOf('\n', start - 1) + 1;
    if (start === end && !shift) {
      return { value: value.slice(0, start) + '  ' + value.slice(end), start: start + 2, end: start + 2 };
    }
    // Whole lines, from the first picked to the last.
    const stop = end > start && value[end - 1] === '\n' ? end - 1 : end;
    const lines = value.slice(from, stop).split('\n');
    let first = 0, all = 0;
    const next = lines.map((line, i) => {
      if (!shift) {
        const d = line.length ? 2 : 0;
        if (i === 0) first = d;
        all += d;
        return line.length ? '  ' + line : line;
      }
      const d = line.startsWith('  ') ? 2 : line.startsWith(' ') ? 1 : 0;
      if (i === 0) first = -d;
      all -= d;
      return line.slice(d);
    });
    return {
      value: value.slice(0, from) + next.join('\n') + value.slice(stop),
      start: Math.max(from, start + first),
      end: Math.max(from, end + all),
    };
  }
  if (key === 'Enter' && !shift) {
    const from = value.lastIndexOf('\n', start - 1) + 1;
    const line = value.slice(from, start);
    let indent = line.match(/^ */)[0];
    const said = line.trim();
    // A dash's own keys line up under its first.
    if (/^- \S/.test(said) && !/:$/.test(said)) indent += '  ';
    else if (/:$/.test(said) || /: [|>][+-]?$/.test(said)) indent += said.startsWith('- ') ? '    ' : '  ';
    const at = start + 1 + indent.length;
    return { value: value.slice(0, start) + '\n' + indent + value.slice(end), start: at, end: at };
  }
  return null;
}

/// The code editor as a panel beside the picture. [title] names what it
/// is open on. [load] asks the kiosk for the code ({yaml}), [check](yaml)
/// for what is wrong with it ({errors, warnings}), [preview](yaml) draws
/// it without saving ({ok, failures}), and [save](yaml) saves it
/// ({saved, yaml, errors, warnings, stale}). [onBack] goes back to the
/// settings it was opened from and [onClose] closes the panel, both only
/// once [leave] has asked about code not saved.
export function codePanel({ title, load, check, preview, save, onBack, onClose }) {
  const root = el('aside', 'nds ndc');
  const head = el('div', 'nds-head');
  const body = el('div', 'ndc-body');
  const st = {
    stored: null,
    errors: [],
    warnings: [],
    // The text the list of issues is about, or null while it is not known.
    checked: null,
    busy: false,
    stale: false,
    ticket: 0,
    // Which of the two lists of what the dashboard already held are open.
    open: { unused: false, earlier: false },
  };

  // The colors of the code, drawn under the field. The field's own text
  // is clear, so its caret and its selection are the browser's.
  const paint = el('pre', 'ndc-paint');
  paint.setAttribute('aria-hidden', 'true');
  const painted = el('div', 'ndc-painted');
  paint.appendChild(painted);
  const text = el('textarea', 'ndc-text');
  text.spellcheck = false;
  text.wrap = 'off';
  text.setAttribute('autocapitalize', 'off');
  text.setAttribute('autocomplete', 'off');
  text.setAttribute('autocorrect', 'off');
  text.setAttribute('aria-label', title);
  const gutter = el('div', 'ndc-gutter');
  gutter.setAttribute('aria-hidden', 'true');
  const edit = el('div', 'ndc-edit');
  edit.append(paint, text);
  const field = el('div', 'ndc-field');
  field.append(gutter, edit);
  const banner = el('div', 'ndc-banner');
  banner.hidden = true;
  const issues = el('div', 'ndc-issues');
  issues.setAttribute('role', 'status');
  const note = el('div', 'nds-note ndc-note', t('nativeDashboardsCodeNote'));
  const foot = el('div', 'ndc-foot');
  const previewBtn = el('button', 'btn-ghost', t('nativeDashboardsCodePreview'));
  previewBtn.type = 'button';
  const saveBtn = el('button', 'btn-primary', t('commonSave'));
  saveBtn.type = 'button';
  foot.append(previewBtn, saveBtn);
  body.append(field, banner, issues, note);

  const dirty = () => st.stored != null && text.value !== st.stored;

  /// Asks before code that is not saved is left behind. True to go on.
  async function leave() {
    if (!dirty()) return true;
    const yes = await messageBox({
      title: t('nativeDashboardsCodeDiscardTitle'),
      message: t('nativeDashboardsCodeDiscardMessage'),
      buttons: [t('commonCancel'), t('nativeDashboardsDiscard')],
      buttonText: (x) => x,
    });
    return yes === t('nativeDashboardsDiscard');
  }

  if (onBack) head.append(iconButton(BACK, t('commonBack'), async () => { if (await leave()) onBack(); }));
  head.append(el('div', 'nds-title', title), iconButton(CLOSE, t('commonClose'), async () => { if (await leave()) onClose(); }));
  root.append(head, body, foot);

  // The picture follows the field's scroll. It is moved, not scrolled:
  // the field's scroll bars take room the picture does not have.
  function follow() {
    gutter.scrollTop = text.scrollTop;
    painted.style.transform = `translate(${-text.scrollLeft}px, ${-text.scrollTop}px)`;
  }

  // The line numbers and the colored code, with a mark on each line
  // something is wrong with. What the dashboard already held is marked
  // only while it is listed.
  function paintCode() {
    const marks = new Map();
    const listed = (w) => !w.kept || st.open[UNUSED.has(w.code) ? 'unused' : 'earlier'];
    for (const w of st.warnings) if (w.line && listed(w)) marks.set(w.line, w.kept ? 'kept' : 'warning');
    for (const e of st.errors) if (e.line) marks.set(e.line, 'error');
    const numbers = [];
    const rows = [];
    yamlTokens(text.value).forEach((pieces, i) => {
      const mark = marks.has(i + 1) ? ` ${marks.get(i + 1)}` : '';
      numbers.push(el('div', 'ndc-line' + mark, String(i + 1)));
      const row = el('div', 'ndc-row' + mark);
      for (const [kind, words] of pieces) {
        row.appendChild(kind ? el('span', `ndc-${kind}`, words) : document.createTextNode(words));
      }
      rows.push(row);
    });
    gutter.replaceChildren(...numbers);
    painted.replaceChildren(...rows);
    follow();
  }

  function go(line, column) {
    if (!line) { text.focus(); return; }
    const lines = text.value.split('\n');
    let at = 0;
    for (let i = 0; i < Math.min(line - 1, lines.length); i++) at += lines[i].length + 1;
    const length = (lines[line - 1] || '').length;
    const from = at + Math.min(Math.max((column || 1) - 1, 0), length);
    text.focus();
    text.setSelectionRange(from, at + length);
    // The line comes into sight, a few lines from the top.
    const height = parseFloat(getComputedStyle(text).lineHeight) || 20;
    const top = (line - 1) * height;
    if (top < text.scrollTop || top > text.scrollTop + text.clientHeight - height * 2) {
      text.scrollTop = Math.max(0, top - height * 3);
    }
  }

  function paintIssues() {
    const rows = [];
    const row = (issue, kind) => {
      const b = el('button', `ndc-issue ${kind}`);
      b.type = 'button';
      b.appendChild(icon(kind === 'error' ? ERROR : kind === 'kept' ? INFO : WARNING, 18));
      const words = el('span', 'ndc-issue-text');
      if (issue.line) words.appendChild(el('span', 'ndc-issue-line', t('nativeDashboardsCodeLine', { line: issue.line })));
      words.appendChild(document.createTextNode(issueText(issue)));
      b.appendChild(words);
      b.addEventListener('click', () => go(issue.line, issue.column));
      return b;
    };
    for (const e of st.errors) rows.push(row(e, 'error'));
    for (const w of st.warnings) if (!w.kept) rows.push(row(w, 'warning'));
    const kept = keptIssues(st.warnings);
    // Said only when there is nothing at all to say: beside a count of
    // unused lines it would read as two answers.
    if (!rows.length && !kept.unused.length && !kept.earlier.length && st.checked != null && st.checked === text.value) {
      const fine = el('div', 'ndc-fine');
      fine.append(icon(CHECK, 18), el('span', null, t('nativeDashboardsCodeNoProblems')));
      rows.push(fine);
    }
    // What the dashboard already held before anything was typed: a line
    // for its unused lines and one for its other issues, each with a
    // count and opened to list them. Nobody typed them, so they are no
    // alarm, and they never stop a save.
    const group = (list, id, key) => {
      if (!list.length) return;
      const head = el('button', 'ndc-kept' + (st.open[key] ? ' open' : ''));
      head.type = 'button';
      head.setAttribute('aria-expanded', String(!!st.open[key]));
      head.append(icon(CHEVRON, 18), el('span', null, t(id, { count: list.length })));
      head.addEventListener('click', () => { st.open[key] = !st.open[key]; paintIssues(); });
      rows.push(head);
      if (st.open[key]) for (const w of list) rows.push(row(w, 'kept'));
    };
    group(kept.unused, 'nativeDashboardsCodeUnused', 'unused');
    group(kept.earlier, 'nativeDashboardsCodeEarlier', 'earlier');
    issues.replaceChildren(...rows);
    paintCode();
    paintButtons();
  }

  function paintButtons() {
    const known = st.checked === text.value;
    const blocked = st.busy || st.stale || st.stored == null || (known && st.errors.length > 0);
    previewBtn.disabled = blocked;
    saveBtn.disabled = blocked || !dirty();
  }

  function paintBanner() {
    banner.hidden = !st.stale;
    if (!st.stale) return;
    const reloadBtn = el('button', 'btn-text', t('nativeDashboardsCodeReload'));
    reloadBtn.type = 'button';
    reloadBtn.addEventListener('click', async () => { if (await leave()) reload(); });
    banner.replaceChildren(el('span', null, t('nativeDashboardsCodeChanged')), reloadBtn);
  }

  // Asks the kiosk what is wrong with the code as it stands. Only the
  // answer about the newest text is shown.
  let timer = null;
  async function checkNow() {
    clearTimeout(timer);
    const yaml = text.value;
    const ticket = ++st.ticket;
    const r = await check(yaml).catch(() => null);
    if (ticket !== st.ticket || yaml !== text.value) return;
    if (!r) return;
    st.errors = r.errors || [];
    st.warnings = r.warnings || [];
    st.checked = yaml;
    paintIssues();
  }
  const checkSoon = () => { clearTimeout(timer); timer = setTimeout(checkNow, 450); };

  function typed() {
    // What was found is about the text before this change.
    if (st.checked !== text.value) {
      st.errors = st.errors.filter((e) => !e.line);
      st.warnings = [];
      st.checked = null;
    }
    paintIssues();
    checkSoon();
  }

  text.addEventListener('input', typed);
  text.addEventListener('scroll', follow);
  text.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
      e.preventDefault();
      if (!saveBtn.disabled) saveNow();
      return;
    }
    // Escape lets Tab move on to the buttons again.
    if (e.key === 'Escape') { text.blur(); return; }
    if (e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
    const next = codeKey(
      { value: text.value, start: text.selectionStart, end: text.selectionEnd },
      { key: e.key, shift: e.shiftKey },
    );
    if (!next) return;
    e.preventDefault();
    // Typed through the browser, so its own Undo takes the change back.
    const from = commonStart(text.value, next.value);
    const tail = commonEnd(text.value, next.value, from);
    text.setSelectionRange(from, text.value.length - tail);
    const put = next.value.slice(from, next.value.length - tail);
    if (!document.execCommand?.('insertText', false, put)) {
      text.value = next.value;
      typed();
    }
    text.setSelectionRange(next.start, next.end);
  });

  async function busy(work) {
    if (st.busy) return;
    st.busy = true;
    root.classList.add('busy');
    paintButtons();
    try { await work(); } finally {
      st.busy = false;
      root.classList.remove('busy');
      paintButtons();
    }
  }

  // What the kiosk could not draw goes with the errors, with no line.
  const drawn = (failures) => (failures || []).map((f) => ({
    code: f.type ? 'drawFailedCard' : 'drawFailed',
    message: f.message,
    args: { type: f.type || '', detail: f.message || '' },
  }));

  previewBtn.addEventListener('click', () => busy(async () => {
    await checkNow();
    if (st.errors.length) return;
    const r = await preview(text.value);
    if (r?.failures?.length) { st.errors = drawn(r.failures); paintIssues(); }
  }));

  const saveNow = () => busy(async () => {
    const yaml = text.value;
    const r = await save(yaml);
    if (!r) return;
    if (r.stale) { st.stale = true; paintBanner(); return; }
    st.errors = r.errors || [];
    st.warnings = r.warnings || [];
    st.checked = yaml;
    if (r.saved) {
      // The code as the kiosk wrote it from what it stored.
      st.stored = r.yaml ?? yaml;
      text.value = st.stored;
      st.checked = st.stored;
    }
    paintIssues();
  });
  saveBtn.addEventListener('click', saveNow);

  async function reload() {
    const r = await load().catch(() => null);
    if (!r) return false;
    st.stored = r.yaml;
    st.stale = false;
    text.value = r.yaml;
    st.errors = [];
    st.warnings = [];
    st.checked = null;
    paintBanner();
    paintIssues();
    checkNow();
    return true;
  }

  text.disabled = true;
  paintIssues();
  reload().then((ok) => {
    text.disabled = !ok;
    if (ok) { text.focus(); text.setSelectionRange(0, 0); text.scrollTop = 0; }
  });

  return {
    root,
    dirty,
    leave,
    // The dashboard changed elsewhere: code nobody touched follows, and
    // code being typed says so and waits.
    refresh: async () => {
      if (st.busy) return;
      if (dirty()) { st.stale = true; paintBanner(); paintButtons(); return; }
      await reload();
    },
    flush: () => Promise.resolve(),
  };
}

function commonStart(a, b) {
  let i = 0;
  const n = Math.min(a.length, b.length);
  while (i < n && a[i] === b[i]) i++;
  return i;
}

function commonEnd(a, b, from) {
  let i = 0;
  const n = Math.min(a.length, b.length) - from;
  while (i < n && a[a.length - 1 - i] === b[b.length - 1 - i]) i++;
  return i;
}
