import { t } from './localization.js';
import { cmd } from './core.js';
import { messageBox, modalShell, showToast } from './widgets.js';

/* The native dashboard editor in the browser. The kiosk draws the view
   offscreen (dashboardPreview) at the size picked here and says where
   every card and section is; this page lays its outlines, picks and
   toolbars over that picture and changes the dashboard through
   dashboardEdit, the same edits the kiosk's own editor makes. Each edit
   is saved at once and shows on the kiosk too. Undo and Redo walk the
   edits made on this page. */

const SVG = 'http://www.w3.org/2000/svg';
const ICONS = {
  close: 'M19,6.41L17.59,5L12,10.59L6.41,5L5,6.41L10.59,12L5,17.59L6.41,19L12,13.41L17.59,19L19,17.59L13.41,12L19,6.41Z',
  undo: 'M12.5,8C9.85,8 7.45,9 5.6,10.6L2,7V16H11L7.38,12.38C8.77,11.22 10.54,10.5 12.5,10.5C16.04,10.5 19.05,12.81 20.1,16L22.47,15.22C21.08,11.03 17.15,8 12.5,8Z',
  redo: 'M18.4,10.6C16.55,9 14.15,8 11.5,8C6.85,8 2.92,11.03 1.54,15.22L3.9,16C4.95,12.81 7.95,10.5 11.5,10.5C13.45,10.5 15.23,11.22 16.62,12.38L13,16H22V7L18.4,10.6Z',
  up: 'M13,20H11V8L5.5,13.5L4.08,12.08L12,4.16L19.92,12.08L18.5,13.5L13,8V20Z',
  down: 'M11,4H13V16L18.5,10.5L19.92,11.92L12,19.84L4.08,11.92L5.5,10.5L11,16V4Z',
  copy: 'M19,21H8V7H19M19,5H8A2,2 0 0,0 6,7V21A2,2 0 0,0 8,23H19A2,2 0 0,0 21,21V7A2,2 0 0,0 19,5M16,1H4A2,2 0 0,0 2,3V17H4V3H16V1Z',
  remove: 'M9,3V4H4V6H5V19A2,2 0 0,0 7,21H17A2,2 0 0,0 19,19V6H20V4H15V3H9M7,6H17V19H7V6M9,8V17H11V8H9M13,8V17H15V8H13Z',
  addCard: 'M17,13H13V17H11V13H7V11H11V7H13V11H17M19,3H5C3.89,3 3,3.89 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V5C21,3.89 20.1,3 19,3Z',
  addSection: 'M3,3H11V11H3V3M13,3H21V11H13V3M3,13H11V21H3V13M18,13H16V16H13V18H16V21H18V18H21V16H18V13Z',
  wider: 'M9,11H15V8L19,12L15,16V13H9V16L5,12L9,8V11M2,20V4H4V20H2M20,20V4H22V20H20Z',
  narrower: 'M5,11H9V8L13,12L9,16V13H5V11M19,13H15V16L11,12L15,8V11H19V13M2,20V4H4V20H2M20,20V4H22V20H20Z',
  hidden: 'M11.83,9L15,12.16C15,12.11 15,12.05 15,12A3,3 0 0,0 12,9C11.94,9 11.89,9 11.83,9M7.53,9.8L9.08,11.35C9.03,11.56 9,11.77 9,12A3,3 0 0,0 12,15C12.22,15 12.44,14.97 12.65,14.92L14.2,16.47C13.53,16.8 12.79,17 12,17A5,5 0 0,1 7,12C7,11.21 7.2,10.47 7.53,9.8M2,4.27L4.28,6.55L4.73,7C3.08,8.3 1.78,10 1,12C2.73,16.39 7,19.5 12,19.5C13.55,19.5 15.03,19.2 16.38,18.66L16.81,19.08L19.73,22L21,20.73L3.27,3M12,7A5,5 0 0,1 17,12C17,12.64 16.87,13.26 16.64,13.82L19.57,16.75C21.07,15.5 22.27,13.86 23,12C21.27,7.61 17,4.5 12,4.5C10.6,4.5 9.26,4.75 8,5.2L10.17,7.35C10.74,7.13 11.35,7 12,7Z',
};

// The card types the editor adds, in the order of the kiosk's picker.
const CARD_TYPES = [
  ['tile', 'nativeDashboardsTile'],
  ['cover', 'nativeDashboardsCover'],
  ['light', 'nativeDashboardsLightCard'],
  ['thermostat', 'nativeDashboardsThermostat'],
  ['button', 'gestureButton'],
  ['entities', 'settingScreensaverGlanceEntitiesTitle'],
  ['sensor', 'esphomeTypeSensorGroup'],
  ['mini-graph', 'nativeDashboardsMiniGraph'],
  ['clock-weather', 'nativeDashboardsClockWeather'],
  ['picture-entity', 'nativeDashboardsCamera'],
  ['heading', 'nativeDashboardsHeading'],
];

// Sizes to edit at, in logical pixels. This kiosk asks the kiosk for its own.
const SIZES = [
  ['kiosk', () => t('voiceThisKiosk'), null],
  ['tablet', () => `${t('nativeDashboardsScreenTablet')} · 1280 × 800`, [1280, 800]],
  ['show5', () => 'Echo Show 5 · 787 × 393', [787, 393]],
  ['phone', () => `${t('nativeDashboardsScreenMobile')} · 390 × 844`, [390, 844]],
  ['custom', () => t('calendarColorCustom'), 'custom'],
];

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
}

function icon(path) {
  const svg = document.createElementNS(SVG, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('aria-hidden', 'true');
  const p = document.createElementNS(SVG, 'path');
  p.setAttribute('fill', 'currentColor');
  p.setAttribute('d', path);
  svg.appendChild(p);
  return svg;
}

function iconButton(path, label, onClick, cls = 'icon-btn nde-icon-btn') {
  const b = el('button', cls);
  b.type = 'button';
  b.title = label;
  b.setAttribute('aria-label', label);
  b.appendChild(icon(path));
  b.addEventListener('click', (e) => { e.stopPropagation(); onClick(); });
  return b;
}

function textButton(path, label, onClick, cls = 'btn-text nde-text-btn') {
  const b = el('button', cls);
  b.type = 'button';
  if (path) b.appendChild(icon(path));
  b.appendChild(el('span', null, label));
  b.addEventListener('click', (e) => { e.stopPropagation(); onClick(); });
  return b;
}

function select(options, value, onChange, label) {
  const s = el('select', 'nde-select');
  s.setAttribute('aria-label', label);
  options.forEach(([v, text]) => {
    const o = el('option', null, text);
    o.value = v;
    s.appendChild(o);
  });
  s.value = value;
  s.addEventListener('change', () => onChange(s.value));
  return s;
}

const sameAt = (a, b) => a && b && a.view === b.view && a.section === b.section && a.card === b.card;

// A width and height, or null when cancelled.
function askSize(w, h) {
  return new Promise((resolve) => {
    const shell = modalShell({ title: t('calendarColorCustom'), width: 400, onDismiss: () => done(null) });
    const field = (label, value) => {
      const wrap = el('label', 'nde-field');
      wrap.appendChild(el('span', null, label));
      const input = el('input', 'nd-input');
      input.type = 'number';
      input.min = '240';
      input.max = '3840';
      input.value = String(Math.round(value));
      wrap.appendChild(input);
      shell.body.appendChild(wrap);
      return input;
    };
    const width = field(t('nativeDashboardsWidth'), w);
    const height = field(t('nativeDashboardsHeight'), h);
    const done = (v) => { shell.close(); resolve(v); };
    const ok = () => {
      const a = Number(width.value), b = Number(height.value);
      done(a >= 240 && b >= 240 ? [a, b] : null);
    };
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    const save = el('button', 'btn-primary', t('commonSave'));
    save.type = 'button';
    save.addEventListener('click', ok);
    shell.foot.append(cancel, save);
    setTimeout(() => width.focus(), 0);
  });
}

// The card type to add, or null.
function askCardType() {
  return new Promise((resolve) => {
    const shell = modalShell({ title: t('nativeDashboardsAddCard'), width: 420, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const list = el('div', 'nde-type-list');
    CARD_TYPES.forEach(([type, id]) => {
      const b = el('button', 'nde-type', t(id));
      b.type = 'button';
      b.addEventListener('click', () => done(type));
      list.appendChild(b);
    });
    shell.body.appendChild(list);
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    shell.foot.appendChild(cancel);
  });
}

/// Opens the editor over the page for the dashboard [d] ({id, title}).
export async function openDashboardEditor(d, { onClose } = {}) {
  const s = {
    id: d.id,
    doc: null,
    rev: null,
    view: null,
    size: 'kiosk',
    custom: [1280, 800],
    dark: '',
    preview: null,
    selected: null,
    undo: [],
    redo: [],
    busy: false,
    reveal: false,
    asked: 0,
  };

  const root = el('div', 'nde');
  root.setAttribute('role', 'dialog');
  root.setAttribute('aria-label', d.title);
  const bar = el('div', 'nde-bar');
  const body = el('div', 'nde-body');
  const stage = el('div', 'nde-stage');
  const img = el('img', 'nde-img');
  img.alt = d.title;
  const layer = el('div', 'nde-layer');
  stage.append(img, layer);
  const status = el('div', 'nde-status');
  body.append(stage, status);
  root.append(bar, body);
  document.body.appendChild(root);
  document.body.classList.add('nde-open');

  const close = () => {
    root.remove();
    document.body.classList.remove('nde-open');
    window.removeEventListener('keydown', onKey);
    resize.disconnect();
    onClose?.();
  };
  const onKey = (e) => {
    if (e.target instanceof HTMLInputElement || e.target instanceof HTMLSelectElement) return;
    if (e.key === 'Escape') { if (s.selected) { s.selected = null; paintLayer(); } else close(); }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'z') { e.preventDefault(); e.shiftKey ? redo() : undo(); }
    if ((e.key === 'Delete' || e.key === 'Backspace') && s.selected?.kind === 'card') { e.preventDefault(); removeSelected(); }
  };
  window.addEventListener('keydown', onKey);

  const viewIndex = () => {
    const views = s.doc?.views || [];
    const i = views.findIndex((v) => (v.path ?? '') === s.view);
    return i < 0 ? 0 : i;
  };

  // The size asked of the kiosk, or null for its own.
  const sizeAsked = () => {
    if (s.size === 'kiosk') return null;
    if (s.size === 'custom') return s.custom;
    return SIZES.find(([k]) => k === s.size)?.[2] || null;
  };

  // Draws the bar again after anything it shows changed.
  function paintBar() {
    const views = (s.preview?.views || []).map((v) => [v.path, v.title]);
    const closeBtn = iconButton(ICONS.close, t('commonClose'), close);
    const title = el('div', 'nde-title', d.title);
    const viewSel = select(views, s.view || '', (v) => { s.view = v; s.selected = null; render(); }, t('libraryView'));
    if (views.length < 2) viewSel.disabled = true;
    const sizeSel = select(SIZES.map(([k, label]) => [k, label()]), s.size, async (v) => {
      if (v === 'custom') {
        const picked = await askSize(...s.custom);
        if (!picked) { sizeSel.value = s.size; return; }
        s.custom = picked;
      }
      s.size = v;
      render();
    }, t('nativeDashboardsSize'));
    const themeSel = select([
      ['', t('nativeDashboardsAsItIs')],
      ['light', t('deviceThemeLight')],
      ['dark', t('deviceThemeDark')],
    ], s.dark, (v) => { s.dark = v; render(); }, t('settingsMenuTheme'));
    const undoBtn = iconButton(ICONS.undo, t('gestureUndo'), undo);
    undoBtn.disabled = !s.undo.length;
    const redoBtn = iconButton(ICONS.redo, t('nativeDashboardsRedo'), redo);
    redoBtn.disabled = !s.redo.length;
    const addCardBtn = textButton(ICONS.addCard, t('nativeDashboardsAddCard'), addCard);
    const addSectionBtn = textButton(ICONS.addSection, t('nativeDashboardsAddSection'), addSection);
    const done = el('button', 'btn-primary nde-done', t('dashboardPickerDone'));
    done.type = 'button';
    done.addEventListener('click', close);
    const left = el('div', 'nde-bar-group');
    left.append(closeBtn, title, viewSel, sizeSel, themeSel);
    const right = el('div', 'nde-bar-group');
    right.append(undoBtn, redoBtn, el('span', 'nde-rule'), addCardBtn, addSectionBtn, el('span', 'nde-rule'), done);
    bar.replaceChildren(left, right);
  }

  // Sizes the picture to the room the page has, at most its real size.
  const fit = () => {
    const p = s.preview;
    if (!p) return 1;
    const room = body.clientWidth - 48;
    const scale = Math.min(1, room / p.width);
    stage.style.width = `${p.width * scale}px`;
    stage.style.height = `${p.height * scale}px`;
    return scale;
  };
  const resize = new ResizeObserver(() => paintLayer());
  resize.observe(body);

  // The outlines, picks and toolbars over the picture.
  function paintLayer() {
    const p = s.preview;
    if (!p) { layer.replaceChildren(); return; }
    const k = fit();
    const place = (node, r) => {
      node.style.left = `${r.x * k}px`;
      node.style.top = `${r.y * k}px`;
      node.style.width = `${r.w * k}px`;
      node.style.height = `${r.h * k}px`;
    };
    const parts = [];
    const v = viewIndex();
    for (const sec of p.sections || []) {
      const box = el('div', 'nde-section');
      const picked = s.selected?.kind === 'section' && s.selected.section === sec.section;
      if (picked) box.classList.add('selected');
      place(box, { x: sec.x - 6, y: sec.y - 6, w: sec.w + 12, h: sec.h + 12 });
      box.addEventListener('click', (e) => {
        e.stopPropagation();
        s.selected = { kind: 'section', view: v, section: sec.section };
        paintLayer();
      });
      parts.push(box);
      if (picked) parts.push(sectionTools(sec, k));
    }
    for (const c of p.cards || []) {
      const box = el('div', 'nde-card');
      const at = { view: c.view, section: c.section, card: c.card };
      const picked = s.selected?.kind === 'card' && sameAt(s.selected.at, at);
      if (picked) box.classList.add('selected');
      if (c.hidden) {
        box.classList.add('hidden');
        const chip = el('span', 'nde-chip');
        chip.append(icon(ICONS.hidden), el('span', null, t('nativeDashboardsHiddenNow')));
        box.appendChild(chip);
      }
      place(box, c);
      box.addEventListener('click', (e) => {
        e.stopPropagation();
        s.selected = { kind: 'card', at };
        paintLayer();
      });
      parts.push(box);
      if (picked) parts.push(cardTools(c, k));
    }
    layer.replaceChildren(...parts);
    // After an edit, the part it landed on comes into sight.
    if (s.reveal) {
      s.reveal = false;
      layer.querySelector('.selected')?.scrollIntoView({ block: 'center', behavior: 'smooth' });
    }
  }

  function toolbar(r, k, buttons) {
    const tools = el('div', 'nde-tools');
    tools.append(...buttons);
    tools.addEventListener('click', (e) => e.stopPropagation());
    // Above the part, kept inside the picture.
    const width = buttons.length * 40 + 8;
    const left = Math.max(0, Math.min(r.x * k + r.w * k - width, stage.clientWidth - width));
    const top = r.y * k - 48 < 0 ? r.y * k + 6 : r.y * k - 48;
    tools.style.left = `${left}px`;
    tools.style.top = `${top}px`;
    return tools;
  }

  function cardTools(c, k) {
    const at = { view: c.view, section: c.section, card: c.card };
    return toolbar(c, k, [
      iconButton(ICONS.up, t('commonMoveUp'), () => edit('card.move', { at, by: -1 })),
      iconButton(ICONS.down, t('commonMoveDown'), () => edit('card.move', { at, by: 1 })),
      iconButton(ICONS.copy, t('fleetDuplicate'), () => edit('card.duplicate', { at })),
      iconButton(ICONS.remove, t('commonRemove'), removeSelected),
    ]);
  }

  function sectionTools(sec, k) {
    const view = viewIndex();
    const raw = s.doc.views[view].sections?.[sec.section] || {};
    const span = Number(raw.column_span) || 1;
    const max = Math.min(Number(s.doc.views[view].max_columns) || 4, 4);
    const narrower = iconButton(ICONS.narrower, `${t('nativeDashboardsWidth')} −`,
      () => edit('section.span', { view, section: sec.section, span: span - 1 }));
    narrower.disabled = span <= 1;
    const wider = iconButton(ICONS.wider, `${t('nativeDashboardsWidth')} +`,
      () => edit('section.span', { view, section: sec.section, span: span + 1 }));
    wider.disabled = span >= max;
    return toolbar(sec, k, [
      narrower,
      wider,
      iconButton(ICONS.copy, t('fleetDuplicate'), () => edit('section.duplicate', { view, section: sec.section })),
      iconButton(ICONS.remove, t('commonRemove'), removeSelected),
    ]);
  }

  async function removeSelected() {
    const sel = s.selected;
    if (!sel) return;
    if (sel.kind === 'card') {
      await edit('card.remove', { at: sel.at });
      return;
    }
    const yes = await messageBox({
      title: t('nativeDashboardsRemoveSectionTitle'),
      message: t('nativeDashboardsRemoveSectionMessage'),
      buttons: [t('commonCancel'), t('commonRemove')],
      buttonText: (x) => x,
    });
    if (yes === t('commonRemove')) await edit('section.remove', { view: sel.view, section: sel.section });
  }

  async function addCard() {
    const type = await askCardType();
    if (!type) return;
    const sel = s.selected;
    const section = sel?.kind === 'card' ? sel.at.section : sel?.kind === 'section' ? sel.section : null;
    await edit('card.add', { view: viewIndex(), section, type });
  }

  // A new section comes with its first card, picked here: the picture
  // shows cards, so an empty section would not show.
  async function addSection() {
    const type = await askCardType();
    if (!type) return;
    const made = await edit('section.add', { view: viewIndex() }, { paint: false });
    if (made?.section == null) return;
    await edit('card.add', { view: viewIndex(), section: made.section, type }, { step: false });
  }

  // One edit, saved on the kiosk, then drawn again. [step] false folds it
  // into the edit before it, for Undo.
  async function edit(op, args, { step = true, paint = true } = {}) {
    if (s.busy) return null;
    s.busy = true;
    const before = s.doc;
    try {
      const r = await cmd('dashboardEdit', { id: s.id, rev: s.rev, op, ...args });
      if (!r?.ok) {
        // Changed elsewhere: take the kiosk's copy and draw it.
        if (String(r?.error || '').startsWith('stale rev')) {
          await load();
          return null;
        }
        showToast({ title: r?.error || 'error', kind: 'error' });
        return null;
      }
      if (step) { s.undo.push(before); s.redo = []; }
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.reveal = true;
      if (r.data.at) s.selected = { kind: 'card', at: r.data.at };
      else if (r.data.section != null) s.selected = { kind: 'section', view: viewIndex(), section: r.data.section };
      else if (op.endsWith('.remove')) s.selected = null;
      if (paint) await render();
      return r.data;
    } finally {
      s.busy = false;
    }
  }

  async function swap(from, to) {
    const doc = from.pop();
    if (!doc || s.busy) return;
    s.busy = true;
    try {
      const r = await cmd('dashboardEdit', { id: s.id, rev: s.rev, op: 'doc', doc });
      if (!r?.ok) { from.push(doc); showToast({ title: r?.error || 'error', kind: 'error' }); return; }
      to.push(s.doc);
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.selected = null;
      await render();
    } finally {
      s.busy = false;
    }
  }
  const undo = () => swap(s.undo, s.redo);
  const redo = () => swap(s.redo, s.undo);

  // Asks the kiosk for the picture. Only the newest of overlapping asks
  // is drawn.
  async function render() {
    paintBar();
    const ticket = ++s.asked;
    status.textContent = '';
    stage.classList.add('loading');
    const size = sizeAsked();
    const params = { id: s.id, view: s.view || undefined };
    if (size) { params.width = size[0]; params.height = size[1]; }
    if (s.dark) params.dark = s.dark === 'dark';
    const r = await cmd('dashboardPreview', params).catch(() => null);
    if (ticket !== s.asked) return;
    stage.classList.remove('loading');
    if (!r?.ok) {
      if (r?.error === 'superseded') return;
      status.textContent = t('nativeDashboardsPreviewFailed');
      return;
    }
    s.preview = r.data;
    s.view = r.data.view;
    if (s.rev == null) {
      s.rev = r.data.rev;
    } else if (r.data.rev !== s.rev) {
      // Saved elsewhere since: this page's copy follows.
      const g = await cmd('dashboardGet', { id: s.id });
      if (g?.ok) { s.doc = g.data; s.rev = r.data.rev; }
    }
    img.src = `data:image/png;base64,${r.data.image}`;
    paintBar();
    paintLayer();
  }

  async function load() {
    const g = await cmd('dashboardGet', { id: s.id });
    if (!g?.ok) { showToast({ title: g?.error || 'error', kind: 'error' }); close(); return; }
    s.doc = g.data;
    s.rev = null;
    s.selected = null;
    await render();
  }

  // A click on the page away from the parts lets the pick go.
  body.addEventListener('click', () => { if (s.selected) { s.selected = null; paintLayer(); } });
  paintBar();
  await load();
}
