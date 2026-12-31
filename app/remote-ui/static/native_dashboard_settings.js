import { t } from './localization.js';
import { cmd } from './core.js';
import { ENTITY_ICONS, cachedList, entitySpec, loadList, onListLoaded, pickEntity, pickField, pickItem, pickItems, pickedOf, pinnedItem, serviceSpec } from './entity_picker.js';
import { groundControlTag } from './ground_control.js';
import { actionField, iconField, iconPaths, listSetting } from './plugin_lists.js';
import { orderable } from './orderable.js';
import { modalShell, pickColor, timeBox } from './widgets.js';
import { CODE_ICON } from './native_dashboard_code.js';

/* The settings panels of the remote dashboard editor. The kiosk describes
   a card's, section's or view's settings (dashboardSettings): groups of
   rows, each with its kind, title, value and choices. This draws them as
   the kiosk's panels do and hands each change back by the row's id, and
   the kiosk applies it with the same code its own panels use. */

const SVG = 'http://www.w3.org/2000/svg';
const CLOSE = 'M19,6.41L17.59,5L12,10.59L6.41,5L5,6.41L10.59,12L5,17.59L6.41,19L12,13.41L17.59,19L19,17.59L13.41,12L19,6.41Z';
const CHEVRON = 'M7.41,8.58L12,13.17L16.59,8.58L18,10L12,16L6,10L7.41,8.58Z';
const PLUS = 'M19,13H13V19H11V13H5V11H11V5H13V11H19V13Z';
const PALETTE = 'M17.5,12A1.5,1.5 0 0,1 16,10.5A1.5,1.5 0 0,1 17.5,9A1.5,1.5 0 0,1 19,10.5A1.5,1.5 0 0,1 17.5,12M14.5,8A1.5,1.5 0 0,1 13,6.5A1.5,1.5 0 0,1 14.5,5A1.5,1.5 0 0,1 16,6.5A1.5,1.5 0 0,1 14.5,8M9.5,8A1.5,1.5 0 0,1 8,6.5A1.5,1.5 0 0,1 9.5,5A1.5,1.5 0 0,1 11,6.5A1.5,1.5 0 0,1 9.5,8M6.5,12A1.5,1.5 0 0,1 5,10.5A1.5,1.5 0 0,1 6.5,9A1.5,1.5 0 0,1 8,10.5A1.5,1.5 0 0,1 6.5,12M12,3A9,9 0 0,0 3,12A9,9 0 0,0 12,21A1.5,1.5 0 0,0 13.5,19.5C13.5,19.11 13.35,18.76 13.11,18.5C12.88,18.23 12.73,17.88 12.73,17.5A1.5,1.5 0 0,1 14.23,16H16A5,5 0 0,0 21,11C21,6.58 16.97,3 12,3Z';
const TUNE = 'M3,17V19H9V17H3M3,5V7H13V5H3M13,21V19H21V17H13V15H11V21H13M7,9V11H3V13H7V15H9V9H7M21,13V11H11V13H21M15,9H17V7H21V5H17V3H15V9Z';
const MINUS = 'M19,13H5V11H19V13Z';
const DELETE = 'M9,3V4H4V6H5V19A2,2 0 0,0 7,21H17A2,2 0 0,0 19,19V6H20V4H15V3H9M7,6H17V19H7V6M9,8V17H11V8H9M13,8V17H15V8H13Z';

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

// One setting: its title, a small control beside it or a wide one under it.
function rowShell(title, { child = null, trailing = null, leading = null, tag = null } = {}) {
  const row = el('div', 'nds-row');
  const head = el('div', 'nds-row-head');
  if (leading) head.appendChild(leading);
  const name = el('span', 'nds-row-title', title);
  head.appendChild(name);
  if (tag) head.appendChild(groundControlTag(tag));
  if (trailing) head.appendChild(trailing);
  row.appendChild(head);
  if (child) row.appendChild(child);
  return row;
}

function segments(options, value, onPick) {
  const seg = el('div', 'seg nds-seg');
  options.forEach(([v, label]) => {
    const b = el('button', v === value ? 'active' : '', label);
    b.type = 'button';
    b.addEventListener('click', () => { if (v !== value) onPick(v); });
    seg.appendChild(b);
  });
  return seg;
}

function toggle(on, onChange) {
  const lbl = el('label', 'switch');
  const cb = el('input');
  cb.type = 'checkbox';
  cb.checked = !!on;
  cb.addEventListener('change', () => onChange(cb.checked));
  lbl.append(cb, el('span', 'slider'));
  return lbl;
}

// A number with a step down and a step up. The number is a field: typed
// in place, it is set on Enter or when the field is left, held to min and
// max, and anything but a number puts the value back. A press or a typed
// number shows at once and gives onChange the number it leaves, so fast
// presses add up. `now` is a number already ahead of the saved `value`,
// and set() shows another without a change. With `wrap` a step past max
// goes on from min and the other way, as an angle does.
function stepper(value, { min, max, step = 1, shown = null, now = null, wrap = false }, onChange) {
  const box = el('div', 'nds-step');
  let cur = now ?? value;
  const input = el('input', 'nds-step-value');
  input.type = 'text';
  input.inputMode = min < 0 ? 'text' : 'numeric';
  input.autocomplete = 'off';
  // The kiosk's label for the saved value, such as "30 s", "3 / 12" or
  // Off. A number ahead of it takes its place in a label that starts with
  // it and shows bare in one that does not.
  const label = () => {
    if (cur === value || shown == null) return shown ?? String(cur);
    return shown.startsWith(String(value)) ? String(cur) + shown.slice(String(value).length) : String(cur);
  };
  const paint = () => {
    input.value = document.activeElement === input ? String(cur) : label();
    // As wide as its label, a long word such as Never too.
    input.style.width = `${Math.max(5, label().length * 1.2 + 1.5)}ch`;
    down.disabled = !wrap && cur <= min;
    up.disabled = !wrap && cur >= max;
  };
  const to = (next) => {
    const n = Math.min(max, Math.max(min, next));
    const changed = n !== cur;
    cur = n;
    if (changed) onChange(n);
    paint();
  };
  const by = (d) => to(wrap ? min + (((cur + d - min) % (max - min + 1)) + max - min + 1) % (max - min + 1) : cur + d);
  // What the field says, when it is a whole number.
  const typed = () => {
    const text = input.value.trim();
    if (/^-?\d+$/.test(text)) to(Number(text));
  };
  const down = iconButton(MINUS, '−', () => { typed(); by(-step); });
  const up = iconButton(PLUS, '+', () => { typed(); by(step); });
  input.addEventListener('focus', () => { input.value = String(cur); input.select(); });
  input.addEventListener('blur', () => { typed(); input.value = label(); });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); typed(); paint(); input.select(); }
    else if (e.key === 'Escape') { input.value = String(cur); input.blur(); }
    else if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      e.preventDefault();
      typed();
      by(e.key === 'ArrowUp' ? step : -step);
      input.select();
    }
  });
  box.append(down, input, up);
  paint();
  return { el: box, set: (n) => { cur = n; paint(); } };
}

function chips(options, on, onChange) {
  const wrap = el('div', 'nds-chips');
  options.forEach(([key, label]) => {
    const c = el('button', 'ep-chip' + (on.has(key) ? ' active' : ''), label);
    c.type = 'button';
    c.addEventListener('click', () => {
      const next = options.map(([k]) => k).filter((k) => (k === key ? !on.has(k) : on.has(k)));
      onChange(next);
    });
    wrap.appendChild(c);
  });
  return wrap;
}

// [pinned]: a choice besides the entities that the empty value stands for,
// listed first in the picker (This kiosk's player of a Mini media player).
function entityField({ value, placeholder, domains, title, allowClear, pinned, onPick }) {
  const lead = pinnedItem(pinned);
  return pickField({
    spec: entitySpec({ domains: domains || [] }),
    value: value || '',
    placeholder,
    empty: lead,
    onClick: async () => {
      const picked = await pickEntity({ title, selected: value || null, domains: domains || [], allowClear,
        pinned: lead });
      if (picked) onPick(picked.id || null);
    },
  }).el;
}

/* ------------------------------------------------------------- per kiosk */

// An entity picked per kiosk, as the kiosk keeps it (dashboard_kiosks.dart):
// the picks stand beside the entity in kiosk_entities, by the setting's key
// and then by the kiosk's fleet id, and others: false says the kiosks with
// no pick show nothing. The kiosk writes a card's picks itself. An entry of
// a list is sent whole, so the same is done here.
const KIOSKS_KEY = 'kiosk_entities';
const DEVICES = 'M4,6H22V4H4C2.9,4 2,4.9 2,6V17H0V20H14V17H4V6M23,8H17A1,1 0 0,0 16,9V19A1,1 0 0,0 17,20H23A1,1 0 0,0 24,19V9A1,1 0 0,0 23,8M22,17H18V10H22V17Z';
const TABLET = 'M21,4H3C1.9,4 1,4.9 1,6V18C1,19.1 1.9,20 3,20H21C22.1,20 23,19.1 23,18V6C23,4.9 22.1,4 21,4M19,18H5V6H19V18Z';
const KIOSK_ROWS = 6;

// The picks of an entry of a list and what the kiosks with none show, null
// for nothing. Null while it has one entity for every kiosk.
export function entryPicks(entry) {
  const own = entry[KIOSKS_KEY]?.entity;
  if (!own || typeof own !== 'object') return null;
  const picks = Object.fromEntries(Object.entries(own).filter(([id, v]) => id !== 'others' && typeof v === 'string'));
  return { picks, others: own.others === false ? null : entry.entity || null };
}

// The entry with [value] as its entity: an entity ID, or the picks and what
// the other kiosks show. An entry is its entity: with none it keeps the one
// it had.
export function withEntryEntity(entry, value) {
  if (!value || typeof value !== 'object') return value ? { ...entry, entity: value } : entry;
  const { picks, others } = value;
  const next = { ...entry };
  const rest = { ...entry[KIOSKS_KEY] };
  delete rest.entity;
  if (picks) {
    const shown = Object.values(picks).filter(Boolean);
    next.entity = others || (shown.includes(entry.entity) ? entry.entity : shown[0]) || entry.entity;
    rest.entity = { ...picks, ...(others ? {} : { others: false }) };
  } else if (others) {
    next.entity = others;
  }
  if (Object.keys(rest).length) next[KIOSKS_KEY] = rest; else delete next[KIOSKS_KEY];
  return next;
}

// The one entity a setting goes back to when Per kiosk is turned off: what
// the other kiosks show, else what [kiosk] shows, else the first pick.
export const sharedEntity = ({ picks, others }, kiosk) =>
  others || picks[kiosk] || Object.values(picks).find(Boolean) || null;

// The entity to name an entry by: what it shows on [kiosk], else the first
// pick.
export function entryEntity(entry, kiosk) {
  const own = entryPicks(entry);
  return own ? sharedEntity({ picks: own.picks, others: own.picks[kiosk] || own.others }, kiosk) || entry.entity : entry.entity;
}

// An Entity setting: one field, with Per kiosk beside its title once the
// fleet has other kiosks, and a row for each of them while it is on.
// [kiosks] is what the setting has per kiosk ({picks, others, hides}), null
// for a setting without it. [fleet] is the panel's kiosks and kioskId, and
// [keep] remembers the open list of a long fleet. onPick gets an entity ID,
// null, or {picks, others}.
export function entityRow({ title, value, kiosks, fleet, keep = {}, entry = false, onPick, ...field }) {
  const known = fleet?.kiosks || [];
  const picks = kiosks?.picks || null;
  let trailing = null;
  if (kiosks && (known.length > 1 || picks)) {
    trailing = el('button', 'nds-per-kiosk' + (picks ? ' on' : ''));
    trailing.type = 'button';
    trailing.setAttribute('aria-pressed', String(!!picks));
    const chip = el('span');
    chip.append(icon(DEVICES, 18), el('span', null, t('nativeDashboardsPerKiosk')));
    trailing.appendChild(chip);
    trailing.addEventListener('click', async () => {
      if (picks) {
        onPick({ picks: null, others: sharedEntity(kiosks, fleet.kioskId) });
        return;
      }
      trailing.disabled = true;
      trailing.classList.add('on');
      // An entity of one kiosk, such as its battery, is each kiosk's own.
      let own = {};
      if (value) {
        try { own = (await cmd('dashboardOwnEntities', { entity: value })).data || {}; } catch (_) { own = {}; }
      }
      onPick(Object.keys(own).length ? { picks: own, others: null } : { picks: {}, others: value || null });
    });
  }
  if (!picks) {
    return rowShell(title, { trailing, child: entityField({ value, title, onPick, ...field }) });
  }

  const lead = pinnedItem(field.pinned);
  const spec = entitySpec({ domains: field.domains || [] });
  const others = kiosks.others || null;
  const empty = !others && !lead;
  const wrap = el('div', 'nds-kiosks');
  const pick = (name, selected, allowClear) =>
    pickEntity({ title: name, selected, domains: field.domains || [], allowClear, pinned: lead });

  // [id] is the entity, '' for the pinned choice and null for none.
  const kioskRow = (name, id, bare, unset, onClick) => {
    const row = el('button', 'nds-kiosk' + (id == null ? ' unset' : ''));
    row.type = 'button';
    const paint = () => {
      const { item, state, missing } = id === '' ? { item: lead } : pickedOf(spec, id);
      const mark = el('span', 'dp-field-icon' + (missing ? ' error' : id == null ? '' : ' primary'));
      mark.appendChild(icon(id == null ? bare : missing ? ENTITY_ICONS.warn : item?.iconPath || ENTITY_ICONS.generic, 22));
      const text = el('span', 'nds-kiosk-text');
      text.append(el('span', 'nds-kiosk-name', name), el('span', 'nds-kiosk-entity', id == null ? unset : item?.name || id));
      const chev = el('span', 'dp-field-chev nds-kiosk-chev');
      chev.appendChild(icon(CHEVRON));
      row.classList.toggle('missing', !!missing);
      row.replaceChildren(mark, text, ...(state ? [el('span', 'ep-field-state', state)] : []), chev);
    };
    onListLoaded(spec.key, row, paint);
    paint();
    row.addEventListener('click', onClick);
    return row;
  };

  // The kiosks with an entity of their own lead once some are folded.
  const has = (k) => Object.hasOwn(picks, k.id);
  const sorted = known.length <= KIOSK_ROWS ? known : [...known.filter(has), ...known.filter((k) => !has(k))];
  const shown = keep.all ? sorted : sorted.slice(0, KIOSK_ROWS);
  const rowOf = (k) => {
    const name = k.name || t('voiceThisKiosk');
    return kioskRow(name, has(k) ? picks[k.id] : null, TABLET,
      empty ? t('screensaverOverlayNotSet') : t('nativeDashboardsSameAsOtherKiosks'), async () => {
        const out = await pick(name, has(k) ? picks[k.id] : null, has(k));
        if (!out) return;
        const next = { ...picks };
        if (out.id == null) delete next[k.id]; else next[k.id] = out.id;
        onPick({ picks: next, others });
      });
  };
  wrap.append(...shown.map(rowOf));
  if (sorted.length > shown.length) {
    const more = el('button', 'btn-text nds-kiosk-more', t('nativeDashboardsShowMoreKiosks', { count: String(sorted.length - shown.length) }));
    more.type = 'button';
    more.addEventListener('click', () => {
      keep.all = true;
      more.replaceWith(...sorted.slice(shown.length).map(rowOf));
    });
    wrap.appendChild(more);
  }
  wrap.appendChild(kioskRow(t('nativeDashboardsOtherKiosks'), others ?? (lead ? '' : null), DEVICES, t('screensaverOverlayNotSet'), async () => {
    const out = await pick(t('nativeDashboardsOtherKiosks'), others, !!others && !lead);
    if (out) onPick({ picks, others: out.id || null });
  }));
  if (empty && (entry || kiosks.hides)) {
    wrap.appendChild(el('div', 'nds-note', t(entry ? 'nativeDashboardsKioskEntityHidden' : 'nativeDashboardsKioskCardHidden')));
  }
  if (!cachedList(spec.key)) loadList(spec);
  return rowShell(title, { trailing, child: wrap });
}

// "r,g,b" or "r,g,b,a" from the picker as a card writes it: #rrggbb, or
// #rrggbbaa when it is not fully opaque.
const hex = (rgb) => {
  const parts = rgb.split(',').map(Number);
  if (parts.length > 3 && parts[3] >= 255) parts.length = 3;
  return '#' + parts.map((n) => n.toString(16).padStart(2, '0')).join('');
};
// The "r,g,b" of a #rrggbb or #rrggbbaa color, and its alpha from 0 to 255.
const rgbOf = (value) => (/^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(value || '')
  ? [1, 3, 5].map((i) => parseInt(value.slice(i, i + 2), 16)).join(',') : null);
const alphaOf = (value) => (/^#[0-9a-f]{8}$/i.test(value || '') ? parseInt(value.slice(7, 9), 16) : 255);

// Default (a slashed circle) or a color: a circle that opens the color picker.
function colorField(row, onChange) {
  const wrap = el('div', 'nds-colors');
  const set = !!row.value && row.value !== 'state';
  const none = el('button', 'nds-color nds-default' + (set ? '' : ' picked'));
  none.type = 'button';
  none.title = t('fleetDefault');
  none.addEventListener('click', () => onChange(null));
  const mine = el('button', 'nds-color' + (set ? ' picked' : ''));
  mine.type = 'button';
  const title = row.title || t('nativeDashboardsIconColor');
  mine.title = title;
  const rgb = row.rgb || rgbOf(row.value);
  const alpha = alphaOf(row.value);
  const dot = el('span', 'nds-dot');
  if (rgb) dot.style.background = `rgba(${rgb}, ${alpha / 255})`;
  else dot.classList.add('empty');
  mine.appendChild(dot);
  mine.addEventListener('click', async () => {
    const picked = await pickColor({ title, rgb: rgb || '158,158,158', alpha });
    if (picked) onChange(hex(picked));
  });
  wrap.append(none, mine);
  return wrap;
}

/* -------------------------------------------------------------- gradient */

// Where the center of a radial gradient can be, as CSS writes it.
const CENTERS = [
  ['top left', 'screensaverMediaTopLeft'],
  ['top', 'nativeDashboardsMarginTop'],
  ['top right', 'screensaverMediaTopRight'],
  ['left', 'nativeDashboardsMarginLeft'],
  ['center', 'nativeDashboardsAlignCenter'],
  ['right', 'nativeDashboardsMarginRight'],
  ['bottom left', 'screensaverMediaBottomLeft'],
  ['bottom', 'nativeDashboardsMarginBottom'],
  ['bottom right', 'screensaverMediaBottomRight'],
];

const gradientCss = (g) => (g.shape === 'radial'
  ? `radial-gradient(circle at ${g.center}, ${g.colors.join(', ')})`
  : `linear-gradient(${g.angle}deg, ${g.colors.join(', ')})`);

// Picks a dashboard's gradient as the kiosk does: a grid of the ready-made
// ones, then Custom with its shape, its angle or center, its colors and the
// CSS of it all. [info] is what the kiosk makes of the gradient that is set
// (dashboardGradient), and check() asks it about another, since only the
// kiosk reads CSS. change() gets a name or CSS the kiosk draws. [keep] holds
// what the field needs back when it is drawn again: the text as typed and
// the gradient Custom had. pend() gets what sends the text at once, while
// some is typed and not sent.
export function gradientField({ info, keep, check, change, pend = () => {} }) {
  // Changed elsewhere, such as by Undo: what was typed is about another.
  if (keep.value !== info.value) Object.assign(keep, { value: info.value, text: null, bad: false });
  let now = info;
  const wrap = el('div', 'nds-gradient');
  const grid = el('div', 'nds-gradient-grid');
  const controls = el('div');
  const area = el('textarea', 'field nds-json');
  area.rows = 6;
  area.spellcheck = false;
  const error = el('div', 'nds-error', t('nativeDashboardsGradientInvalid'));
  const note = el('div', 'nds-note');
  const code = el('div', 'nds-json-box');
  code.append(area, error, note);
  const css = rowShell(t('nativeDashboardsGradientCss'), { child: code });
  wrap.append(grid, controls, css);

  const take = (next) => {
    now = next;
    Object.assign(keep, { info: next, value: next.value, bad: false });
  };
  // A change made with the controls. The kiosk need not be asked.
  const set = (simple, redraw = true) => {
    const text = gradientCss(simple);
    take({ ...now, value: text, css: text, custom: true, valid: true, layers: 1, simple });
    keep.text = null;
    if (redraw) draw(); else area.value = text;
    change(text);
  };
  const pick = (id) => {
    if (now.value === id) return;
    if (now.custom) keep.before = now.value;
    take({ ...now, value: id, custom: false });
    keep.text = null;
    draw();
    change(id);
  };
  const own = async () => {
    if (now.custom) return;
    const start = keep.before || (await check(now.value))?.start;
    const next = start ? await check(start) : null;
    if (!next?.valid) return;
    take(next);
    keep.text = null;
    draw();
    change(next.value);
  };

  let timer = null;
  const typed = async () => {
    clearTimeout(timer);
    pend(null);
    const text = area.value;
    const next = await check(text);
    // Typed on since: the later text is read in its turn.
    if (!next || area.value !== text) return;
    keep.bad = !next.valid;
    if (next.valid && next.custom && next.value !== now.value) {
      take(next);
      change(next.value);
    }
    draw();
  };
  area.addEventListener('input', () => {
    keep.text = area.value;
    clearTimeout(timer);
    pend(typed);
    timer = setTimeout(typed, 400);
  });

  function tile(name, on, onClick, background) {
    const b = el('button', 'nds-gradient-tile' + (on ? ' picked' : ''));
    b.type = 'button';
    b.setAttribute('aria-pressed', String(on));
    const swatch = el('span', 'nds-gradient-swatch' + (background ? '' : ' own'));
    if (background) swatch.style.background = background;
    else swatch.appendChild(icon(TUNE, 22));
    b.append(swatch, el('span', 'nds-gradient-name', name));
    b.addEventListener('click', onClick);
    return b;
  }

  function colorRows(g) {
    const list = el('div', 'nds-entities');
    g.colors.forEach((color, i) => {
      const colors = (next) => set({ ...g, colors: next });
      const handle = el('span', 'nds-nav-handle order-handle');
      handle.appendChild(icon(DRAG));
      const dot = el('button', 'nds-color');
      dot.type = 'button';
      dot.title = t('calendarEditColor');
      const fill = el('span', 'nds-dot');
      fill.style.background = color;
      dot.appendChild(fill);
      dot.addEventListener('click', async () => {
        const picked = await pickColor({ title: t('calendarEditColor'), rgb: rgbOf(color), alpha: alphaOf(color) });
        if (picked) colors(g.colors.map((c, j) => (j === i ? hex(picked) : c)));
      });
      const row = el('div', 'nds-gradient-color');
      const remove = iconButton(CLOSE, t('commonRemove'), () => colors(g.colors.filter((_, j) => j !== i)));
      remove.disabled = g.colors.length < 3;
      row.append(handle, dot, el('span', 'nds-row-title', color.toUpperCase()), remove);
      orderable(row, handle, i, (from, to) => {
        const next = [...g.colors];
        next.splice(to, 0, next.splice(from, 1)[0]);
        colors(next);
      });
      list.appendChild(row);
    });
    if (g.colors.length < 6) {
      const add = el('button', 'btn-text nds-add-btn');
      add.type = 'button';
      add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddColor')));
      add.addEventListener('click', () => set({ ...g, colors: [...g.colors, g.colors.at(-1)] }));
      list.appendChild(add);
    }
    return list;
  }

  function draw() {
    grid.replaceChildren(
      ...now.presets.map(([id, name, look]) => tile(name, now.value === id, () => pick(id), look)),
      tile(t('calendarColorCustom'), now.custom, own, null),
    );
    controls.replaceChildren();
    css.hidden = !now.custom;
    if (!now.custom) return;
    const text = keep.text ?? now.value;
    if (area.value !== text) area.value = text;
    error.hidden = !keep.bad;
    note.hidden = !!keep.bad || !!now.simple;
    note.textContent = t(now.layers > 1 ? 'nativeDashboardsGradientLayers' : 'nativeDashboardsGradientTextOnly');
    if (keep.bad || !now.simple) return;
    const g = now.simple;
    controls.appendChild(rowShell(t('nativeDashboardsGradientShape'), {
      trailing: segments([['linear', t('nativeDashboardsGradientLinear')], ['radial', t('nativeDashboardsGradientRadial')]],
        g.shape, (shape) => set({ ...g, shape })),
    }));
    if (g.shape === 'radial') {
      const at = el('select', 'field');
      CENTERS.forEach(([v, id]) => { const o = el('option', null, t(id)); o.value = v; at.appendChild(o); });
      at.value = g.center;
      at.addEventListener('change', () => set({ ...g, center: at.value }));
      controls.appendChild(rowShell(t('nativeDashboardsGradientCenter'), { child: at }));
    } else {
      controls.appendChild(rowShell(t('nativeDashboardsGradientAngle'), {
        // The rest stays as it is, so the button pressed is still there
        // for the next press.
        trailing: stepper(g.angle, { min: 0, max: 359, step: 15, shown: `${g.angle}°`, wrap: true },
          (angle) => { g.angle = angle; set(g, false); }).el,
      }));
    }
    controls.appendChild(rowShell(t('nativeDashboardsGradientColors'), { child: colorRows(g) }));
  }

  draw();
  return wrap;
}

/* ------------------------------------------------------------ visibility */

// Home Assistant's screen sizes, as its visibility editor writes them.
const BREAKPOINTS = [
  ['mobile', '(max-width: 767px)', 'nativeDashboardsScreenMobile'],
  ['tablet', '(min-width: 768px) and (max-width: 1023px)', 'nativeDashboardsScreenTablet'],
  ['desktop', '(min-width: 1024px) and (max-width: 1279px)', 'nativeDashboardsScreenDesktop'],
  ['wide', '(min-width: 1280px)', 'nativeDashboardsScreenWide'],
];
const CONDITIONS = [
  ['state', 'nativeDashboardsConditionState'],
  ['numeric_state', 'nativeDashboardsConditionNumericState'],
  ['screen', 'nativeDashboardsConditionScreen'],
  ['time', 'alarmsTime'],
  ['person_at_kiosk', 'nativeDashboardsConditionPerson'],
  ['active_user', 'usersConditionActiveUser'],
  ['active_role', 'usersConditionActiveRole'],
  ['this_kiosk', 'nativeDashboardsConditionKiosk'],
  ['kiosk_state', 'nativeDashboardsConditionKioskState'],
  ['and', 'nativeDashboardsConditionAnd'],
  ['or', 'nativeDashboardsConditionOr'],
];
const WEEKDAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

function conditionName(type) {
  const found = CONDITIONS.find(([k]) => k === type);
  return found ? t(found[1]) : type;
}

function newCondition(type, extras) {
  switch (type) {
    case 'screen': return { condition: 'screen', media_query: '' };
    case 'this_kiosk': return { condition: 'this_kiosk', kiosks: extras.kioskId ? [extras.kioskId] : [] };
    case 'kiosk_state': return { condition: 'kiosk_state', state: ['timer_running'] };
    case 'and': case 'or': return { condition: type, conditions: [] };
    default: return { condition: type };
  }
}

const withKey = (c, key, value) => {
  const next = { ...c };
  if (value == null || value === '' || (Array.isArray(value) && !value.length)) delete next[key];
  else next[key] = value;
  return next;
};

// The visibility conditions of a part: a box per condition, Add condition
// below. [depth] counts the All of and Any of groups it sits in. The
// conditions of a color rule (extras.ownEntity) have their own hint, and
// one that names no entity is about extras.subject.
function conditionsEditor(list, extras, onChange, depth = 0) {
  const wrap = el('div', 'nds-conditions');
  if (depth === 0 && !extras.rule) wrap.appendChild(el('div', 'nds-note', t('nativeDashboardsVisibilityHint')));
  list.forEach((c, i) => {
    const set = (next) => onChange(list.map((x, j) => (j === i ? next : x)));
    const box = el('div', 'nds-condition');
    const head = el('div', 'nds-row-head');
    head.appendChild(el('span', 'nds-condition-title', conditionName(c.condition)));
    if (c.condition === 'person_at_kiosk') head.appendChild(groundControlTag('vision'));
    head.appendChild(iconButton(DELETE, t('commonRemove'), () => onChange(list.filter((_, j) => j !== i))));
    box.appendChild(head);
    box.append(...conditionRows(c, set, extras, depth));
    wrap.appendChild(box);
  });
  // Add condition: a menu of the types, groups two deep at most.
  const add = el('div', 'nds-add');
  const button = el('button', 'btn-text nds-add-btn');
  button.type = 'button';
  button.append(icon(PLUS), el('span', null, t('nativeDashboardsAddCondition')));
  const menu = el('div', 'nd-menu nds-menu');
  menu.hidden = true;
  CONDITIONS.filter(([k]) => depth < 2 || (k !== 'and' && k !== 'or')).forEach(([k]) => {
    const item = el('button', 'nd-menu-item', conditionName(k));
    item.type = 'button';
    item.addEventListener('click', () => { menu.hidden = true; onChange([...list, newCondition(k, extras)]); });
    menu.appendChild(item);
  });
  button.addEventListener('click', (e) => { e.stopPropagation(); menu.hidden = !menu.hidden; });
  add.append(button, menu);
  wrap.appendChild(add);
  return wrap;
}

function conditionRows(c, set, extras, depth) {
  const rows = [];
  const text = (title, key, { numeric = false } = {}) => {
    const input = el('input', 'field');
    input.type = 'text';
    if (numeric) input.inputMode = 'decimal';
    input.value = c[key] ?? '';
    input.addEventListener('change', () => {
      const raw = input.value.trim();
      const num = numeric && raw !== '' && !Number.isNaN(Number(raw)) ? Number(raw) : raw;
      set(withKey(c, key, num));
    });
    return rowShell(title, { child: input });
  };
  // Cleared, a color rule's condition is about the card's own entity again.
  const entity = () => rowShell(t('screensaverOverlayEntity'), {
    child: entityField({
      value: c.entity, title: t('screensaverOverlayEntity'), placeholder: extras.ownEntity || undefined,
      allowClear: !!extras.ownEntity && !!c.entity, onPick: (id) => set(withKey(c, 'entity', id)),
    }),
  });
  switch (c.condition) {
    case 'state': {
      const not = 'state_not' in c;
      rows.push(entity(), rowShell(t('screensaverOverlayState'), {
        child: segments([['is', t('nativeDashboardsStateIs')], ['not', t('nativeDashboardsStateIsNot')]], not ? 'not' : 'is', (v) => {
          const value = c[not ? 'state_not' : 'state'] ?? '';
          const next = { ...c };
          delete next.state; delete next.state_not;
          next[v === 'not' ? 'state_not' : 'state'] = value;
          set(next);
        }),
      }));
      // Picked from the states the entity can have where Home Assistant
      // names them (the kiosk knows), with Other state for one it does not
      // name, such as a template sensor's own. Typed where they are free.
      const key = not ? 'state_not' : 'state';
      const picked = c[key] ?? '';
      const slot = el('div', 'nds-state-pick');
      const field = (value) => {
        const input = el('input', 'field');
        input.type = 'text';
        input.value = value;
        input.addEventListener('change', () => set({ ...c, [key]: input.value.trim() }));
        return input;
      };
      slot.replaceChildren(field(picked));
      const about = c.entity || extras.subject;
      if (about) {
        cmd('dashboardEntityStates', { entity: about }).then((r) => {
          const states = r?.ok && Array.isArray(r.data) ? r.data : [];
          if (!states.length) return;
          const OTHER = '\u0000other';
          const select = el('select', 'field');
          if (!picked) {
            const none = el('option', null, '');
            none.value = '';
            select.appendChild(none);
          }
          [...states, [OTHER, t('nativeDashboardsOtherState')]].forEach(([v, label]) => {
            const o = el('option', null, label);
            o.value = v;
            select.appendChild(o);
          });
          const listed = !picked || states.some(([v]) => v === picked);
          select.value = listed ? picked : OTHER;
          const show = (other, value) => {
            if (!other) { slot.replaceChildren(select); return; }
            const input = field(value);
            slot.replaceChildren(select, input);
            return input;
          };
          select.addEventListener('change', () => {
            if (select.value === OTHER) { show(true, '')?.focus(); return; }
            if (select.value) set({ ...c, [key]: select.value });
          });
          // A state typed before, which the list does not name.
          show(!listed, picked);
        }).catch(() => {});
      }
      rows.push(slot);
      break;
    }
    case 'numeric_state':
      rows.push(entity(), text(t('nativeDashboardsAbove'), 'above', { numeric: true }), text(t('nativeDashboardsBelow'), 'below', { numeric: true }));
      break;
    case 'screen': {
      const on = new Set(String(c.media_query || '').split(',').map((p) => p.trim())
        .map((q) => BREAKPOINTS.find(([, query]) => query === q)?.[0]).filter(Boolean));
      rows.push(chips(BREAKPOINTS.map(([k, , id]) => [k, t(id)]), on, (picked) =>
        set({ ...c, media_query: BREAKPOINTS.filter(([k]) => picked.includes(k)).map(([, q]) => q).join(', ') })));
      break;
    }
    case 'time': {
      const clock = (key, title) => {
        const shown = String(c[key] || '').split(':').slice(0, 2).join(':');
        const box = timeBox({ title, value: shown, onPick: (v) => set({ ...c, [key]: `${v}:00` }) });
        const trailing = el('div', 'nds-inline');
        trailing.appendChild(box.el);
        if (c[key]) trailing.appendChild(iconButton(CLOSE, t('commonRemove'), () => set(withKey(c, key, null))));
        return rowShell(title, { trailing });
      };
      const lang = document.documentElement.lang || undefined;
      const fmt = new Intl.DateTimeFormat(lang, { weekday: 'short' });
      // 1 January 2024 was a Monday.
      const days = WEEKDAYS.map((k, i) => [k, fmt.format(new Date(2024, 0, 1 + i))]);
      rows.push(clock('after', t('nativeDashboardsAfter')), clock('before', t('nativeDashboardsBefore')),
        rowShell(t('nativeDashboardsDays'), { child: chips(days, new Set(c.weekday || []), (picked) => set(withKey(c, 'weekday', picked))) }));
      break;
    }
    case 'person_at_kiosk': {
      const people = (extras.people || []).map((p) => [p.id, p.name]);
      const on = new Set(c.people || []);
      rows.push(chips(people, on, (picked) => set(withKey(c, 'people', picked))));
      if (!on.size) rows.push(el('div', 'nds-note', t('screensaverFaceWhoOptionAnyone')));
      break;
    }
    case 'active_user': {
      const users = (extras.users || []).map((u) => [u.id, u.id === 'guest' ? t('usersGuestName') : u.name]);
      const on = new Set(c.users || []);
      rows.push(chips(users, on, (picked) => set(withKey(c, 'users', picked))));
      if (!on.size) rows.push(el('div', 'nds-note', t('usersConditionAnyUser')));
      break;
    }
    case 'active_role': {
      const roleLabel = (r) => {
        if (r.id === 'admin' && r.name === 'Admin') return t('usersRoleAdmin');
        if (r.id === 'household' && r.name === 'Household') return t('usersRoleHousehold');
        if (r.id === 'restricted' && r.name === 'Restricted') return t('usersRoleRestricted');
        if (r.id === 'guest' && r.name === 'Guest') return t('usersRoleGuest');
        return r.name;
      };
      const roles = (extras.roles || []).map((r) => [r.id, roleLabel(r)]);
      const on = new Set(c.roles || []);
      rows.push(chips(roles, on, (picked) => set(withKey(c, 'roles', picked))));
      if (!on.size) rows.push(el('div', 'nds-note', t('usersConditionAnyRole')));
      break;
    }
    case 'this_kiosk':
      rows.push(chips((extras.kiosks || []).map((k) => [k.id, k.name || t('voiceThisKiosk')]), new Set(c.kiosks || []),
        (picked) => set(withKey(c, 'kiosks', picked))));
      break;
    case 'kiosk_state':
      rows.push(chips([
        ['timer_running', t('nativeDashboardsTimerRunning')],
        ['timer_paused', t('nativeDashboardsTimerPaused')],
        ['timer_ringing', t('nativeDashboardsTimerRinging')],
        ['alarm_ringing', t('nativeDashboardsAlarmRinging')],
        ['ha_unreachable', t('nativeDashboardsHaUnreachable')],
      ], new Set(c.state || []), (picked) => set(withKey(c, 'state', picked))));
      break;
    case 'and': case 'or':
      rows.push(conditionsEditor(c.conditions || [], extras, (list) => set({ ...c, conditions: list }), depth + 1));
      break;
  }
  return rows;
}

/* ------------------------------------------------------------ the panel */

/// A panel of settings over the right side of the editor. [load] asks the
/// kiosk for the description, [change](row, value) applies one change and
/// resolves to the new description (or null). [actions] are buttons under
/// the groups, such as a section's Duplicate and Remove.
// [onOpenCard] opens one of a stack's cards by its place, [onOpenRow] the
// settings of one entity of a list whose entities have their own, as a
// Badges card's badges, [onBack] goes back from one to its card,
// [pickCard] picks a card to add to a stack, [open] is the group to open
// first, and [onCode] opens the part in the code editor.
export function settingsPanel({
  load, change, onClose, actions = [], onOpenCard = null, onOpenRow = null, onBack = null, pickCard = null,
  open = null, onCode = null,
}) {
  const root = el('aside', 'nds');
  const head = el('div', 'nds-head');
  const title = el('div', 'nds-title');
  if (onBack) head.append(iconButton(BACK, t('commonBack'), () => onBack()));
  head.append(title);
  if (onCode) head.append(iconButton(CODE_ICON, t('nativeDashboardsEditCode'), () => onCode()));
  head.append(iconButton(CLOSE, t('commonClose'), () => onClose()));
  const body = el('div', 'nds-body');
  root.append(head, body);
  const st = { data: null, open };
  // Names typed but not sent yet, by row, so closing sends them first.
  const typing = new Map();
  // A JSON field's own text, by row, kept while it still says the same.
  const jsonText = new Map();
  // What a gradient's field keeps when it is drawn again, by row.
  const gradients = new Map();
  // The same for the rows of an entity picked per kiosk.
  const opened = new Map();

  function paint() {
    const data = st.data;
    if (!data) return;
    title.textContent = data.title;
    const groups = data.groups || [];
    if (st.open == null) st.open = groups[0]?.key ?? '';
    // Keeps the field being typed in across a repaint: the same field of
    // its row, as a row such as a list of buttons holds several, with its
    // selection. A field that lost its place would leave the next key
    // typed to the page.
    const fields = (row) => [...row.querySelectorAll('input, textarea, select')];
    const focused = body.querySelector('input:focus, textarea:focus, select:focus');
    const focusRowEl = focused?.closest('[data-row]');
    const focusRow = focusRowEl?.dataset.row;
    const focusIndex = focusRowEl ? fields(focusRowEl).indexOf(focused) : -1;
    let caret = null;
    try { caret = focused ? [focused.selectionStart, focused.selectionEnd] : null; } catch (_) {}
    const top = body.scrollTop;
    const parts = groups.map((g) => {
      const card = el('div', 'nds-group' + (st.open === g.key ? ' open' : ''));
      const header = el('button', 'nds-group-head');
      header.type = 'button';
      header.append(el('span', null, g.title), icon(CHEVRON));
      header.addEventListener('click', () => { st.open = st.open === g.key ? '' : g.key; paint(); });
      card.appendChild(header);
      if (st.open === g.key) {
        const rows = el('div', 'nds-rows');
        // A row's own rows (its parent) sit indented under it behind a
        // rule, so a feature's Style and Modes read as part of its switch.
        const ids = new Set(g.rows.map((r) => r.id));
        const node = (row) => { const n = rowFor(row, data); n.dataset.row = row.id; return n; };
        g.rows.forEach((row) => {
          if (row.parent && ids.has(row.parent)) return;
          rows.appendChild(node(row));
          const own = g.rows.filter((r) => r.parent === row.id);
          if (own.length) {
            const sub = el('div', 'nds-sub');
            own.forEach((r) => sub.appendChild(node(r)));
            rows.appendChild(sub);
          }
        });
        card.appendChild(rows);
      }
      return card;
    });
    body.replaceChildren(...parts);
    if (actions.length) {
      const bar = el('div', 'nds-actions');
      bar.append(...actions.map((a) => a()));
      body.appendChild(bar);
    }
    body.scrollTop = top;
    if (focusRow) {
      const row = body.querySelector(`[data-row="${CSS.escape(focusRow)}"]`);
      const again = row ? fields(row)[Math.max(focusIndex, 0)] : null;
      if (again) {
        again.focus({ preventScroll: true });
        // Number fields and dropdowns have no selection to put back.
        try { if (caret?.[0] != null) again.setSelectionRange(caret[0], caret[1] ?? caret[0]); } catch (_) {}
      }
    }
  }

  // A number pressed or typed, by row, ahead of the kiosk's. It goes as
  // one change after a short pause and after the change before it has come
  // back, so a fast press is never made on a value the kiosk has replaced.
  const held = new Map();
  let sent = Promise.resolve();
  function hold(row, value) {
    clearTimeout(held.get(row.id)?.timer);
    const entry = { value };
    entry.now = () => {
      clearTimeout(entry.timer);
      if (typing.get(row.id) === entry.now) typing.delete(row.id);
      sent = sent.then(async () => {
        // Pressed again since: the later number goes in its place.
        if (held.get(row.id) !== entry) return;
        // A change that fails, as with the kiosk gone, is not saved and
        // does not keep the next one from going.
        let next = null;
        try { next = await change(row, entry.value); } catch (_) { next = null; }
        if (held.get(row.id) === entry) held.delete(row.id);
        if (next) st.data = { ...st.data, ...next };
        // Drawn again when it did not save too, back on the saved number,
        // but not under a press: the next number held draws it.
        if (!held.size && !queued) paint();
      });
      return sent;
    };
    entry.timer = setTimeout(entry.now, 250);
    held.set(row.id, entry);
    typing.set(row.id, entry.now);
  }

  // Any other change goes after the ones before it have come back, so a
  // quick second pick is made on what the first one saved.
  let queued = 0;
  function set(row, value) {
    // A number still held goes first.
    for (const h of [...held.values()]) h.now();
    queued++;
    sent = sent.then(async () => {
      let next = null;
      try { next = await change(row, value); } catch (_) { next = null; }
      queued--;
      if (next) st.data = { ...st.data, ...next };
      // One that was not saved goes back to the saved value, but what was
      // typed stays to be put right. The last change on its way draws.
      const typed = ['text', 'template', 'json'].includes(row.kind);
      if (!queued && !typing.size && (next || !typed)) paint();
    });
    return sent;
  }

  function rowFor(row, data) {
    const send = (v) => set(row, v);
    switch (row.kind) {
      case 'text': {
        const input = el('input', 'field');
        input.type = 'text';
        input.value = row.value ?? '';
        if (row.placeholder) input.placeholder = row.placeholder;
        let timer = null;
        const now = () => { clearTimeout(timer); typing.delete(row.id); return send(input.value); };
        input.addEventListener('input', () => {
          clearTimeout(timer);
          typing.set(row.id, now);
          timer = setTimeout(now, 400);
        });
        return rowShell(row.title, { child: input });
      }
      // A Home Assistant template: several lines in a typewriter face.
      case 'template': {
        const area = el('textarea', 'field nds-json nds-template');
        area.rows = Math.min(8, Math.max(2, String(row.value ?? '').split('\n').length));
        area.spellcheck = false;
        area.value = row.value ?? '';
        if (row.placeholder) area.placeholder = row.placeholder;
        let timer = null;
        const now = () => { clearTimeout(timer); typing.delete(row.id); return send(area.value); };
        area.addEventListener('input', () => {
          clearTimeout(timer);
          typing.set(row.id, now);
          timer = setTimeout(now, 600);
        });
        return rowShell(row.title, { child: area });
      }
      case 'entity':
        if (!opened.has(row.id)) opened.set(row.id, {});
        return entityRow({
          title: row.title, value: row.value, kiosks: row.kiosks, fleet: data, keep: opened.get(row.id),
          placeholder: row.placeholder, domains: row.domains, allowClear: row.allowClear, pinned: row.pinned, onPick: send,
        });
      case 'service': {
        // Home Assistant's own actions, under their integrations.
        const field = pickField({
          spec: serviceSpec({ all: true }), value: row.value || '', placeholder: row.placeholder,
          onClick: async () => {
            const out = await pickItem({ title: row.title, spec: serviceSpec({ all: true }), selected: row.value || null });
            if (out?.id) send(out.id);
          },
        });
        return rowShell(row.title, { child: field.el });
      }
      // A card's Kiosk Satellite action, from the Gestures chooser.
      case 'kioskAction':
        return rowShell(row.title, {
          child: actionField({ value: row.value || {}, required: true, onPick: send }).el,
        });
      case 'json': {
        // Only a whole object is sent, or null once the field is empty.
        const area = el('textarea', 'field nds-json');
        area.rows = 3;
        area.spellcheck = false;
        if (row.placeholder) area.placeholder = row.placeholder;
        const shown = row.value ? JSON.stringify(row.value) : '';
        const own = jsonText.get(row.id);
        let same = false;
        try { same = own != null && JSON.stringify(own.trim() ? JSON.parse(own) : null) === JSON.stringify(row.value ?? null); } catch (_) { same = false; }
        area.value = same ? own : shown;
        const error = el('div', 'nds-error', t('nativeDashboardsActionDataInvalid'));
        error.hidden = true;
        let timer = null;
        const now = () => {
          clearTimeout(timer);
          typing.delete(row.id);
          const text = area.value;
          let parsed = null;
          if (text.trim()) {
            try { parsed = JSON.parse(text); } catch (_) { parsed = undefined; }
            if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) parsed = undefined;
          }
          error.hidden = parsed !== undefined;
          if (parsed === undefined) return Promise.resolve();
          jsonText.set(row.id, text);
          return send(parsed);
        };
        area.addEventListener('input', () => {
          clearTimeout(timer);
          typing.set(row.id, now);
          timer = setTimeout(now, 400);
        });
        const box = el('div', 'nds-json-box');
        box.append(area, error);
        return rowShell(row.title, { child: box });
      }
      case 'choice':
        return rowShell(row.title, { child: segments(row.options, row.value, send) });
      case 'select': {
        const s = el('select', 'field');
        row.options.forEach(([v, label]) => { const o = el('option', null, label); o.value = v; s.appendChild(o); });
        s.value = row.value;
        s.addEventListener('change', () => send(s.value));
        return rowShell(row.title, { child: s });
      }
      case 'switch':
        return rowShell(row.title, { trailing: toggle(row.value, send) });
      case 'step':
        return rowShell(row.title, {
          trailing: stepper(row.value, { ...row, now: held.get(row.id)?.value }, (v) => hold(row, v)).el,
        });
      case 'icon':
        return rowShell(row.title, {
          child: iconField({
            value: row.value || '',
            title: row.title,
            placeholder: row.placeholder || t('nativeDashboardsFromEntity'),
            onPick: (picked) => send(picked || null),
          }).el,
        });
      case 'color':
        return rowShell(row.title, { trailing: colorField(row, send) });
      case 'gradient': {
        const keep = gradients.get(row.id) || {};
        gradients.set(row.id, keep);
        return gradientField({
          info: held.has(row.id) && keep.info ? keep.info : row.gradient,
          keep,
          check: async (gradient) => {
            const r = await cmd('dashboardGradient', { gradient, dark: row.gradient.dark });
            return r?.ok ? r.data : null;
          },
          change: (v) => hold(row, v),
          // Closing sends the text and the change it makes.
          pend: (now) => {
            if (!now) { typing.delete(row.id); return; }
            typing.set(row.id, async () => { await now(); await held.get(row.id)?.now(); });
          },
        });
      }
      case 'chips':
        return rowShell(row.title, { child: chips(row.options, new Set(row.value || []), send) });
      // A plugin card's rows of its own fields, drawn and edited as a
      // plugin's own list setting is.
      case 'list': {
        if (!row.list) return el('div');
        const wrap = el('div', 'nds-list');
        wrap.appendChild(listSetting({ setting: row.list, rows: row.value || [], showTitle: true, onChange: send }));
        return wrap;
      }
      case 'entities': {
        const list = row.value || [];
        const wrap = el('div', 'nds-entities');
        list.forEach((e, i) => {
          // Dragged by the handle into another place, as the Navigation
          // card's buttons are.
          const handle = el('span', 'nds-nav-handle order-handle');
          handle.appendChild(icon(DRAG));
          const leading = el('span', 'nds-nav-lead');
          leading.appendChild(handle);
          if (row.colors) {
            leading.appendChild(colorDot(e.color, (color) =>
              send(list.map((x, j) => (j === i ? withKey(x, 'color', color) : x)))));
          }
          // Its name, its own or the entity's, over its id, as on the kiosk.
          // One picked per kiosk goes by what this kiosk shows.
          const nameOf = (id) => (row.options || []).find(([v]) => v === id)?.[1] ?? id;
          const own = nameOf(e.entity);
          const per = !!entryPicks(e);
          const name = e.name || nameOf(entryEntity(e, data.kioskId));
          const shell = rowShell('', {
            leading,
            trailing: iconButton(CLOSE, t('commonRemove'), () => send(list.filter((_, j) => j !== i))),
          });
          const text = el('span', 'nds-nav-text nds-entity-text');
          text.append(el('span', null, name));
          if (per) {
            const where = el('span', 'nds-nav-where nds-nav-per-kiosk');
            where.append(icon(DEVICES, 15), el('span', null, t('nativeDashboardsPerKiosk')));
            text.append(where);
          } else if (name !== e.entity) text.append(el('span', 'nds-nav-where', e.entity));
          shell.querySelector('.nds-row-title').replaceWith(text);
          // A click renames it, and gives it an icon and color. Not the
          // release of a drag, the handle or the color.
          shell.classList.add('nds-nav-row');
          let down = null;
          shell.addEventListener('pointerdown', (ev) => { down = [ev.clientX, ev.clientY]; });
          shell.addEventListener('click', async (ev) => {
            const moved = down && Math.hypot(ev.clientX - down[0], ev.clientY - down[1]) > 4;
            if (moved || ev.target.closest('button, .order-handle, .nds-color, .nds-colors')) return;
            // A badge opens its own settings, as on the kiosk.
            if (row.opens && onOpenRow) { onOpenRow(i); return; }
            const next = await editEntityRow(e, {
              own, icons: row.rowIcons !== false, colors: !!row.colors && row.rowIcons !== false,
              names: !!row.rowNames, fleet: data, domains: row.domains,
            });
            if (next) send(list.map((x, j) => (j === i ? next : x)));
          });
          orderable(shell, handle, i, (from, to) => {
            const next = [...list];
            next.splice(to, 0, next.splice(from, 1)[0]);
            send(next);
          });
          wrap.appendChild(shell);
        });
        const add = el('button', 'btn-text nds-add-btn');
        add.type = 'button';
        add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddEntity')));
        // Several at once, added in the order they were checked. Those
        // already in the list keep their place and their own look.
        add.addEventListener('click', async () => {
          const ids = await pickItems({ title: row.title, spec: entitySpec({ domains: row.domains || [] }) });
          const have = new Set(list.map((e) => e.entity));
          const fresh = (ids || []).filter((id) => id && !have.has(id));
          if (fresh.length) send([...list, ...fresh.map((entity) => ({ entity }))]);
        });
        wrap.appendChild(add);
        return wrap;
      }
      case 'buttons':
        return navButtons(row, send);
      case 'views':
        return viewOrder(row, send);
      case 'thresholds':
        return rowShell(row.title, { child: thresholds(row, send) });
      case 'cards':
        return stackCards(row, send, onOpenCard, pickCard);
      case 'visibility':
        return conditionsEditor(row.value || [], data, send);
      case 'color_rules':
        return colorRules(row, data, send);
      case 'columns':
        return columnsEditor(row.value, held.get(row.id)?.value, (v) => hold(row, v), () => send([]));
      case 'note':
        return el('div', 'nds-note', row.title);
    }
    return el('div');
  }

  load().then((data) => { if (data) { st.data = data; paint(); } });
  return {
    root,
    refresh: async () => { const data = await load(); if (data) { st.data = data; paint(); } },
    // Sends what is still being typed.
    flush: () => Promise.all([...typing.values()].map((f) => f())),
  };
}

/* ------------------------------------------------------------ navigation */

const BACK = 'M20,11V13H8L13.5,18.5L12.08,19.92L4.16,12L12.08,4.08L13.5,5.5L8,11H20Z';
const DRAG = 'M7,19V17H9V19H7M11,19V17H13V19H11M15,19V17H17V19H15M7,15V13H9V15H7M11,15V13H13V15H11M15,15V13H17V15H15M7,11V9H9V11H7M11,11V9H13V11H11M15,11V9H17V11H15M7,7V5H9V7H7M11,7V5H13V7H11M15,7V5H17V7H15Z';
const RESET = 'M12,4C14.1,4 16.1,4.8 17.6,6.3C20.7,9.4 20.7,14.5 17.6,17.6C15.8,19.5 13.3,20.2 10.9,19.9L11.4,17.9C13.1,18.1 14.9,17.5 16.2,16.2C18.5,13.9 18.5,10.1 16.2,7.7C15.1,6.6 13.5,6 12,6V10.6L7,5.6L12,0.6V4M6.3,17.6C3.7,15 3.3,11 5.1,7.9L6.6,9.4C5.5,11.6 5.9,14.4 7.8,16.2C8.3,16.7 8.9,17.1 9.6,17.4L9,19.4C8,19 7.1,18.4 6.3,17.6Z';

// A Navigation card's buttons, as the kiosk's panel lists them: each with
// its icon in its color, its name and where it goes, dragged to reorder, a
// click to edit it and a remove button, then Add button and, for buttons of
// its own, Use the dashboard's views.
function navButtons(row, send) {
  const list = row.value || [];
  const views = row.options || [];
  const where = (b) => views.find(([v]) => v === b.navigation_path)?.[1] ?? b.navigation_path ?? '';
  const wrap = el('div', 'nds-entities');
  const edit = async (i) => {
    const next = await editNavButton(i == null ? {} : list[i], views);
    if (next) send(i == null ? [...list, next] : list.map((b, j) => (j === i ? next : b)));
  };
  list.forEach((b, i) => {
    const handle = el('span', 'nds-nav-handle order-handle');
    handle.appendChild(icon(DRAG));
    const glyph = el('span', 'nds-nav-icon');
    if (b.icon_color) glyph.style.color = colorCss(b.icon_color);
    iconPaths([b.icon]).then(([path]) => { if (path) glyph.replaceChildren(icon(path, 22)); });
    const text = el('span', 'nds-nav-text');
    text.append(el('span', null, b.name || ''), el('span', 'nds-nav-where', where(b)));
    const lead = el('span', 'nds-nav-lead');
    lead.append(handle, glyph);
    const shell = el('div', 'nds-row nds-nav-row');
    const head = el('div', 'nds-row-head');
    head.append(lead, text, iconButton(CLOSE, t('commonRemove'), () => send(list.filter((_, j) => j !== i))));
    shell.appendChild(head);
    // A click edits the button, not the release of a drag.
    let down = null;
    shell.addEventListener('pointerdown', (e) => { down = [e.clientX, e.clientY]; });
    shell.addEventListener('click', (e) => {
      const moved = down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 4;
      if (!moved && !e.target.closest('button, .order-handle')) edit(i);
    });
    orderable(shell, handle, i, (from, to) => {
      const next = [...list];
      next.splice(to, 0, next.splice(from, 1)[0]);
      send(next);
    });
    wrap.appendChild(shell);
  });
  const add = el('button', 'btn-text nds-add-btn');
  add.type = 'button';
  add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddButton')));
  add.addEventListener('click', () => edit(null));
  wrap.appendChild(add);
  if (row.allowClear) {
    const reset = el('button', 'btn-text nds-add-btn');
    reset.type = 'button';
    reset.append(icon(RESET), el('span', null, t('nativeDashboardsUseViews')));
    reset.addEventListener('click', () => send(null));
    wrap.appendChild(reset);
  }
  return wrap;
}

// A stack's cards, as the kiosk's panel lists them: each named by its kind
// and what it shows, dragged to reorder, a click to open its settings, a
// remove button, then Add card, which sends the new card by its kind.
function stackCards(row, send, onOpen, pickCard) {
  const list = row.value || [];
  const labels = new Map((row.options || []).map(([k, v]) => [k, v]));
  const wrap = el('div', 'nds-entities');
  list.forEach((c, i) => {
    const handle = el('span', 'nds-nav-handle order-handle');
    handle.appendChild(icon(DRAG));
    const lead = el('span', 'nds-nav-lead');
    lead.append(handle);
    const shell = el('div', 'nds-row nds-nav-row');
    const head = el('div', 'nds-row-head');
    const text = el('span', 'nds-nav-text');
    text.append(el('span', null, labels.get(String(i)) || c.type || ''));
    head.append(lead, text, iconButton(CLOSE, t('commonRemove'), () => send(list.filter((_, j) => j !== i))));
    shell.appendChild(head);
    // A click opens it, not the release of a drag.
    let down = null;
    shell.addEventListener('pointerdown', (e) => { down = [e.clientX, e.clientY]; });
    shell.addEventListener('click', (e) => {
      const moved = down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 4;
      if (!moved && !e.target.closest('button, .order-handle') && onOpen) onOpen(i);
    });
    orderable(shell, handle, i, (from, to) => {
      const next = [...list];
      next.splice(to, 0, next.splice(from, 1)[0]);
      send(next);
    });
    wrap.appendChild(shell);
  });
  if (pickCard) {
    const add = el('button', 'btn-text nds-add-btn');
    add.type = 'button';
    add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddCard')));
    add.addEventListener('click', async () => {
      const type = await pickCard(row.holder);
      if (type) send([...list, { type }]);
    });
    wrap.appendChild(add);
  }
  return wrap;
}

// A Mini graph's colors by value, as the kiosk's panel lists them: each a
// color and the value it starts at, with a remove button, then Add color.
function thresholds(row, send) {
  const list = row.value || [];
  const wrap = el('div', 'nds-entities');
  list.forEach((th, i) => {
    const line = el('div', 'nds-row-head nds-threshold');
    const value = el('input', 'field');
    value.type = 'number';
    value.step = 'any';
    value.value = th.value ?? '';
    value.addEventListener('change', () => {
      const n = Number(value.value);
      if (value.value.trim() === '' || !Number.isFinite(n)) { value.value = th.value ?? ''; return; }
      send(list.map((x, j) => (j === i ? { ...x, value: n } : x)));
    });
    line.append(
      colorDot(th.color, (color) => send(list.map((x, j) => (j === i ? withKey(x, 'color', color) : x))), row.rgbs?.[th.color]),
      value,
      iconButton(CLOSE, t('commonRemove'), () => send(list.filter((_, j) => j !== i))),
    );
    wrap.appendChild(line);
  });
  const add = el('button', 'btn-text nds-add-btn');
  add.type = 'button';
  add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddColor')));
  // The next color starts above the highest so far.
  add.addEventListener('click', () => {
    const top = list.reduce((a, th) => (typeof th.value === 'number' && th.value > a ? th.value : a), 0);
    send([...list, { value: list.length ? top + 1 : 0, color: '#3498db' }]);
  });
  wrap.appendChild(add);
  return wrap;
}

// A card's colors by state, as the kiosk's panel lists them: each a box
// with the colors it gives, of the row's options, over the conditions it
// shows under, then Add color. The kiosk starts a new one under the state
// the card's entity has now. Where the options have icon a box has an icon
// to give too, and the row is the card's colors and icons by state.
function colorRules(row, data, send) {
  const rules = row.value || [];
  const icons = (row.options || []).some(([key]) => key === 'icon');
  const extras = { ...data, rule: true, subject: row.shown || null, ownEntity: row.placeholder || null };
  const wrap = el('div', 'nds-conditions');
  wrap.appendChild(el('div', 'nds-note',
    t(icons ? 'nativeDashboardsColorIconRulesHint' : 'nativeDashboardsColorRulesHint')));
  rules.forEach((rule, i) => {
    const set = (next) => send(rules.map((x, j) => (j === i ? next : x)));
    const box = el('div', 'nds-condition nds-color-rule');
    const head = el('div', 'nds-row-head');
    head.append(el('span', 'nds-condition-title'),
      iconButton(DELETE, t('commonRemove'), () => send(rules.filter((_, j) => j !== i))));
    box.appendChild(head);
    (row.options || []).forEach(([key, title]) => {
      const value = rule[key] || null;
      if (key === 'icon') {
        box.appendChild(rowShell(title, {
          child: iconField({
            value: value || '',
            title,
            placeholder: t('fleetDefault'),
            onPick: (picked) => set(withKey(rule, key, picked || null)),
          }).el,
        }));
        return;
      }
      box.appendChild(rowShell(title, {
        trailing: colorField({ value, title, rgb: row.rgbs?.[value] }, (c) => set(withKey(rule, key, c))),
      }));
    });
    const flash = rule.flash === 'pulse' || rule.flash === 'blink' ? rule.flash : '';
    const flashSelect = el('select', 'field');
    [
      ['', t('screensaverOff')],
      ['pulse', t('nativeDashboardsFlashPulse')],
      ['blink', t('nativeDashboardsFlashBlink')],
    ].forEach(([v, label]) => {
      const o = el('option', null, label);
      o.value = v;
      flashSelect.appendChild(o);
    });
    flashSelect.value = flash;
    flashSelect.addEventListener('change', () => {
      const next = flashSelect.value;
      set(next ? withKey(rule, 'flash', next) : withKey(withKey(rule, 'flash', null), 'flash_speed', null));
    });
    box.appendChild(rowShell(t('nativeDashboardsFlash'), { child: flashSelect }));
    if (flash) {
      const rawSpeed = rule.flash_speed;
      const parsedMs = typeof rawSpeed === 'number' && Number.isFinite(rawSpeed)
        ? Math.min(10000, Math.max(400, Math.round(rawSpeed)))
        : typeof rawSpeed === 'string' && /^\d+$/.test(rawSpeed.trim())
          ? Math.min(10000, Math.max(400, Number(rawSpeed.trim())))
          : null;
      const speedValue = rawSpeed === 'slow' || rawSpeed === 'fast'
        ? rawSpeed
        : parsedMs !== null && parsedMs !== 1000
          ? String(parsedMs)
          : 'normal';
      const speedSelect = el('select', 'field');
      const speedOpts = [
        ['slow', t('nativeDashboardsFlashSlow')],
        ['normal', t('nativeDashboardsFlashNormal')],
        ['fast', t('nativeDashboardsFlashFast')],
      ];
      if (speedValue !== 'slow' && speedValue !== 'normal' && speedValue !== 'fast') {
        speedOpts.push([speedValue, `${speedValue} ms`]);
      }
      speedOpts.forEach(([v, label]) => {
        const o = el('option', null, label);
        o.value = v;
        speedSelect.appendChild(o);
      });
      speedSelect.value = speedValue;
      speedSelect.addEventListener('change', () => {
        const picked = speedSelect.value;
        const stored = picked === 'normal'
          ? null
          : /^\d+$/.test(picked)
            ? Number(picked)
            : picked;
        set(withKey(rule, 'flash_speed', stored));
      });
      box.appendChild(rowShell(t('nativeDashboardsFlashSpeed'), { child: speedSelect }));
    }
    box.appendChild(conditionsEditor(rule.conditions || [], extras, (list) => set(withKey(rule, 'conditions', list))));
    wrap.appendChild(box);
  });
  const add = el('button', 'btn-text nds-add-btn');
  add.type = 'button';
  add.append(icon(PLUS), el('span', null,
    t(icons ? 'nativeDashboardsAddColorOrIcon' : 'nativeDashboardsAddColor')));
  add.addEventListener('click', () => send([...rules, { conditions: [{ condition: 'state' }] }]));
  const adder = el('div', 'nds-add');
  adder.appendChild(add);
  wrap.appendChild(adder);
  return wrap;
}

// A dashboard's views in the order of their tabs, as the kiosk's panel
// lists them: each with its icon and name, dragged into another place. The
// view whose settings are open is marked.
function viewOrder(row, send) {
  const list = row.value || [];
  const wrap = el('div', 'nds-entities');
  list.forEach((v, i) => {
    const handle = el('span', 'nds-nav-handle order-handle');
    handle.appendChild(icon(DRAG));
    const glyph = el('span', 'nds-nav-icon');
    iconPaths([v.icon]).then(([path]) => { if (path) glyph.replaceChildren(icon(path, 22)); });
    const lead = el('span', 'nds-nav-lead');
    lead.append(handle, glyph);
    const shell = el('div', 'nds-row nds-view-row' + (v.path === row.shown ? ' here' : ''));
    const head = el('div', 'nds-row-head');
    const text = el('span', 'nds-nav-text');
    text.append(el('span', null, v.title || ''));
    head.append(lead, text);
    shell.appendChild(head);
    orderable(shell, handle, i, (from, to) => {
      const next = [...list];
      next.splice(to, 0, next.splice(from, 1)[0]);
      send(next);
    });
    wrap.appendChild(shell);
  });
  return wrap;
}

// A #rrggbb color for CSS, nothing for another kind.
function colorCss(value) {
  const rgb = rgbOf(value);
  return rgb ? `rgb(${rgb})` : '';
}

// Edits one Navigation button: its name, icon, icon color and where it
// goes, a view of the dashboard or a link such as ks://calendar. The
// button, or null when cancelled.
function editNavButton(button, views) {
  return new Promise((resolve) => {
    const LINK = '\u0000link';
    const isView = views.some(([v]) => v === button.navigation_path);
    const st = {
      icon: button.icon || '',
      color: button.icon_color || null,
      target: isView ? button.navigation_path : (!button.navigation_path && views.length ? views[0][0] : LINK),
      badge: [button.badge_entities || []].flat().filter((id) => typeof id === 'string'),
    };
    const shell = modalShell({ title: t('nativeDashboardsEditButton'), width: 460, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const name = el('input', 'field');
    name.type = 'text';
    name.value = button.name || '';
    const iconBox = iconField({ value: st.icon, title: t('intercomCallButtonIcon'), onPick: (v) => { st.icon = v; } }).el;
    const colorBox = el('div');
    const paintColor = () => colorBox.replaceChildren(colorField({ value: st.color }, (v) => { st.color = v; paintColor(); }));
    paintColor();
    const target = el('select', 'field');
    [...views, [LINK, t('nativeDashboardsLink')]].forEach(([v, label]) => {
      const o = el('option', null, label);
      o.value = v;
      target.appendChild(o);
    });
    target.value = st.target;
    const url = el('input', 'field');
    url.type = 'url';
    url.placeholder = 'ks://calendar';
    url.value = isView ? '' : button.navigation_path || '';
    const urlRow = rowShell(t('nativeDashboardsLink'), { child: url });
    const paintTarget = () => { urlRow.style.display = target.value === LINK ? '' : 'none'; };
    target.addEventListener('change', () => { st.target = target.value; paintTarget(); });
    paintTarget();
    // The entities whose count of those on is the button's badge.
    const badgeBox = el('div');
    const paintBadge = () => {
      const add = el('button', 'btn-text nds-add-btn');
      add.type = 'button';
      add.append(icon(PLUS), el('span', null, t('nativeDashboardsAddEntity')));
      add.addEventListener('click', async () => {
        const ids = await pickItems({ title: t('nativeDashboardsButtonBadge'), spec: entitySpec({ domains: [] }) });
        if (!ids) return;
        st.badge = [...new Set([...st.badge, ...ids])];
        paintBadge();
      });
      badgeBox.replaceChildren(...st.badge.map((id) => {
        const line = el('div', 'nds-badge-entity');
        const put = (next) => { st.badge = [...new Set(st.badge.map((x) => (x === id ? next : x)).filter(Boolean))]; paintBadge(); };
        line.append(
          entityField({ value: id, title: t('nativeDashboardsButtonBadge'), onPick: put }),
          iconButton(CLOSE, t('commonRemove'), () => put(null)),
        );
        return line;
      }), add);
    };
    paintBadge();
    shell.body.append(
      rowShell(t('calendarEditName'), { child: name }),
      rowShell(t('intercomCallButtonIcon'), { child: iconBox }),
      rowShell(t('nativeDashboardsIconColor'), { trailing: colorBox }),
      rowShell(t('nativeDashboardsGoTo'), { child: target }),
      urlRow,
      rowShell(t('nativeDashboardsButtonBadge'), { child: badgeBox }),
      el('div', 'nds-note', t('nativeDashboardsButtonBadgeHint')),
    );
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    const save = el('button', 'btn-primary', t('commonSave'));
    save.type = 'button';
    save.addEventListener('click', () => {
      const path = st.target === LINK ? url.value.trim() : st.target;
      if (!path) { url.focus(); return; }
      // A view's or a popup's button takes its name until named, a popup's
      // without the "Popup · " before it.
      const label = views.find(([v]) => v === path)?.[1] ?? '';
      const named = name.value.trim() || (path.startsWith('#') && label.includes(' · ') ? label.slice(label.indexOf(' · ') + 3) : label);
      done({
        icon: st.icon || 'mdi:circle-outline',
        name: named,
        navigation_path: path,
        ...(st.color ? { icon_color: st.color } : {}),
        ...(st.badge.length ? { badge_entities: st.badge } : {}),
      });
    });
    shell.foot.append(cancel, save);
    setTimeout(() => name.focus(), 0);
  });
}

// One entity of a card's list, as the kiosk's dialog edits it: the name it
// shows in place of the entity's own (the field's hint), and where the card
// has them its icon and icon color. A row of an Entities card has Show
// name too: off writes show_name: false and keeps the name, and a name of
// no text reads as off, as the kiosk's showsOwnName. Other keys of the
// entry stay.
function editEntityRow(entry, { own, icons, colors, names = false, fleet = null, domains = [] }) {
  return new Promise((resolve) => {
    const st = {
      icon: entry.icon || '',
      color: entry.color || null,
      shown: entry.show_name !== false && !(typeof entry.name === 'string' && !entry.name.trim()),
    };
    const shell = modalShell({ title: t('nativeDashboardsEditEntity'), width: 460, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    const name = el('input', 'field');
    name.type = 'text';
    name.value = entry.name || '';
    // The entity to change, once the fleet has kiosks to pick others for.
    let now = entry;
    const entityBox = el('div');
    const keep = {};
    const paintEntity = () => {
      const per = entryPicks(now);
      name.placeholder = per ? t('nativeDashboardsFromEntity')
        : now.entity === entry.entity ? own : pickedOf(entitySpec(), now.entity).item?.name || now.entity;
      if (!per && !((fleet?.kiosks || []).length > 1)) return;
      entityBox.replaceChildren(entityRow({
        title: t('settingScreensaverCelestialEntityTitle'), value: now.entity, kiosks: per || {}, fleet, keep, domains,
        entry: true, onPick: (v) => { now = withEntryEntity(now, v); paintEntity(); },
      }));
    };
    paintEntity();
    shell.body.append(entityBox, rowShell(t('calendarEditName'), { child: name }));
    if (names) {
      shell.body.append(rowShell(t('nativeDashboardsShowName'), {
        trailing: toggle(st.shown, (v) => { st.shown = v; }),
      }));
    }
    if (icons) {
      const iconBox = iconField({ value: st.icon, title: t('intercomCallButtonIcon'), onPick: (v) => { st.icon = v; } }).el;
      shell.body.append(rowShell(t('intercomCallButtonIcon'), { child: iconBox }));
    }
    if (colors) {
      const colorBox = el('div');
      const paintColor = () => colorBox.replaceChildren(colorField({ value: st.color }, (v) => { st.color = v; paintColor(); }));
      paintColor();
      shell.body.append(rowShell(t('nativeDashboardsIconColor'), { trailing: colorBox }));
    }
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    const save = el('button', 'btn-primary', t('commonSave'));
    save.type = 'button';
    save.addEventListener('click', () => {
      const next = { ...now };
      const named = name.value.trim();
      if (named) next.name = named; else delete next.name;
      if (icons) { if (st.icon) next.icon = st.icon; else delete next.icon; }
      if (colors) { if (st.color) next.color = st.color; else delete next.color; }
      if (names) { if (st.shown) delete next.show_name; else next.show_name = false; }
      done(next);
    });
    shell.foot.append(cancel, save);
    setTimeout(() => name.focus(), 0);
  });
}

// A Mini graph line's color: a swatch that opens the color picker.
// A color the kiosk names, such as amber, comes with its RGB in [named].
function colorDot(value, onChange, named) {
  const b = el('button', 'nds-color');
  b.type = 'button';
  b.title = t('nativeDashboardsIconColor');
  const dot = el('span', 'nds-dot');
  const rgb = rgbOf(value) || named || null;
  // No color of its own: a plain dot with a palette, as on the kiosk.
  if (rgb) dot.style.background = `rgb(${rgb})`;
  else { dot.classList.add('unset'); dot.appendChild(icon(PALETTE, 15)); }
  b.appendChild(dot);
  b.addEventListener('click', async (e) => {
    e.stopPropagation();
    const picked = await pickColor({
      title: t('nativeDashboardsIconColor'), rgb: rgb || '52,152,219', offerDefault: !!rgb,
    });
    // Default: the state's color again.
    if (picked === '') onChange(null);
    else if (picked) onChange(hex(picked));
  });
  return b;
}

// Each column's share in whole percents adding up to 100, no column under
// 10, and Equal widths, as on the kiosk. `ahead` is the shares pressed or
// typed that the kiosk does not have yet.
function columnsEditor(saved, ahead, onChange, onEqual) {
  const least = 10;
  const wrap = el('div', 'nds-columns');
  let pct = [...(ahead || saved)];
  const steppers = [];
  const step = (i, asked) => {
    const j = i < pct.length - 1 ? i + 1 : i - 1;
    // A typed width takes no more than its neighbor can give.
    const to = Math.min(asked, pct[i] + pct[j] - least);
    const next = [...pct];
    next[j] -= to - pct[i];
    next[i] = to;
    if (to !== pct[i] && next[j] >= least && next[i] >= least) { pct = next; onChange(next); }
    // Its neighbor's share moved with it.
    steppers.forEach((s, k) => s.set(pct[k]));
  };
  saved.forEach((v, i) => {
    const s = stepper(v, { min: least, max: 100 - least * (saved.length - 1), shown: `${v}%`, now: pct[i] }, (to) => step(i, to));
    steppers.push(s);
    wrap.appendChild(rowShell(t('nativeDashboardsColumnNumber', { number: String(i + 1) }), { trailing: s.el }));
  });
  const equal = pct.every((v) => Math.abs(v - 100 / pct.length) < 1);
  const b = el('button', 'btn-text', t('nativeDashboardsEqualWidths'));
  b.type = 'button';
  b.disabled = equal;
  b.addEventListener('click', () => onEqual());
  wrap.appendChild(b);
  return wrap;
}

