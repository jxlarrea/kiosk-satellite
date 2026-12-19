import { deviceText, t } from './localization.js';
import { api, cmd, state } from './core.js';
import { cameraAction, cameraIcon } from './cameras.js';
import { entitySpec, pickField, pickItem } from './entity_picker.js';
import { orderable } from './orderable.js';
import { iconPaths, pickIcon } from './plugin_lists.js';
import { modalShell, parseRgb, pickColor, showToast } from './widgets.js';

/* ---- To-do ----
   Home Assistant's to-do lists on the kiosk. The generic renderer draws
   the Display, Editing and Kiosk cards from the definitions. This module
   puts the Lists card above them: every to-do list Home Assistant has, in
   the order the view shows them, each with its mark, name and entity, a
   handle to drag it by, a switch and a tap to edit its name, color, icon,
   person and Hide on this kiosk. What was changed lives in todo.lists and
   the lists hidden on this kiosk in todo.hidden. Mirrors the device's
   Settings > To-do. */

// The device's palette, in its order (calendar_model.dart).
const PALETTE = [
  ['72,130,132', 'calendarColorTeal'], ['192,97,58', 'calendarColorRust'],
  ['76,111,165', 'calendarColorBlue'], ['138,90,156', 'calendarColorPlum'],
  ['168,122,31', 'calendarColorOchre'], ['86,129,79', 'calendarColorSage'],
  ['181,87,122', 'calendarColorRose'], ['107,114,128', 'calendarColorSlate'],
];
const DEFAULT_ICON = 'mdi:format-list-checks';
const SVG = 'http://www.w3.org/2000/svg';

const byKey = (key) => (state.settings || []).find((s) => s.key === key);

// The lists as the kiosk resolves them, read with the todoLists command:
// Home Assistant's lists under what Settings changed about them.
let lists = null;
let loading = null;

function saved() {
  try {
    const list = JSON.parse(`${byKey('todo.lists')?.value ?? '[]'}`);
    return Array.isArray(list) ? list.filter((l) => `${l?.entity || ''}`.startsWith('todo.')) : [];
  } catch (_) {
    return [];
  }
}

// Every list in the order drawn, as todo.lists keeps it: what was changed
// about each and nothing else.
function sources() {
  const kept = new Map(saved().map((s) => [s.entity, s]));
  return (lists || []).map((l) => kept.get(l.entity) || { entity: l.entity, on: true });
}

async function save(order) {
  const value = JSON.stringify(order);
  try {
    const res = await api('/api/settings', { method: 'PATCH', body: JSON.stringify({ 'todo.lists': value }) });
    const result = await res.json().catch(() => ({}));
    if (!res.ok || result.ok === false || result.rejected?.includes('todo.lists')) {
      throw new Error(result.error || '');
    }
    const s = byKey('todo.lists');
    if (s) s.value = value;
    return true;
  } catch (e) {
    showToast({ title: t('commonSaveFailed'), message: String(e.message || e), kind: 'error' });
    return false;
  }
}

async function load() {
  loading ||= cmd('todoLists', {}, { timeoutMs: 12000 }).catch(() => null).finally(() => { loading = null; });
  const r = await loading;
  if (r?.ok && Array.isArray(r.data?.lists)) lists = r.data.lists;
  return lists;
}

function svgPath(d, size) {
  const svg = document.createElementNS(SVG, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('width', size);
  svg.setAttribute('height', size);
  svg.setAttribute('aria-hidden', 'true');
  const p = document.createElementNS(SVG, 'path');
  p.setAttribute('fill', 'currentColor');
  p.setAttribute('d', d);
  svg.appendChild(p);
  return svg;
}

// The people's pictures, read once each through the kiosk: this browser
// may not reach Home Assistant and has no token for it.
const pictures = new Map();

function personPicture(person) {
  if (!pictures.has(person)) {
    pictures.set(person, cmd('todoPicture', { person }, { timeoutMs: 12000 })
      .then((r) => (r?.ok && r.data?.data ? `data:${r.data.type || 'image/jpeg'};base64,${r.data.data}` : null))
      .catch(() => null));
  }
  return pictures.get(person);
}

// A list's mark: its person's picture or their initial on the list's
// color, or its icon on a tint of it, as the device draws it.
function mark(list) {
  const disc = document.createElement('span');
  const [r, g, b] = parseRgb(list.color);
  disc.setAttribute('aria-hidden', 'true');
  if (list.person) {
    disc.className = 'calendar-avatar';
    const dim = (c) => Math.round(c * 0.82);
    disc.style.background = `rgb(${dim(r)}, ${dim(g)}, ${dim(b)})`;
    const name = `${list.name || ''}`.trim();
    disc.textContent = name ? [...name][0].toUpperCase() : '?';
    // The person's picture, as the device draws it. The initial stays
    // when there is none.
    if (list.picture) {
      personPicture(list.person).then((src) => {
        if (!src) return;
        const img = document.createElement('img');
        img.alt = '';
        img.src = src;
        disc.classList.add('todo-picture');
        disc.replaceChildren(img);
      });
    }
    return disc;
  }
  disc.className = 'calendar-avatar todo-mark';
  disc.style.background = `rgba(${r}, ${g}, ${b}, .2)`;
  disc.style.color = `rgb(${r}, ${g}, ${b})`;
  iconPaths([list.icon || DEFAULT_ICON]).then(([d]) => { if (d) disc.replaceChildren(svgPath(d, 20)); })
    .catch(() => {});
  return disc;
}

function switchControl(checked, label, onChange) {
  const lbl = document.createElement('label');
  lbl.className = 'switch';
  const input = document.createElement('input');
  input.type = 'checkbox';
  input.checked = checked;
  input.setAttribute('aria-label', label);
  const slider = document.createElement('span');
  slider.className = 'slider';
  lbl.append(input, slider);
  input.addEventListener('change', () => onChange(input));
  return lbl;
}

function field(label, control, hint = '') {
  const wrap = document.createElement('div');
  wrap.className = 'form-field';
  const title = document.createElement('span');
  title.className = 'desc';
  title.textContent = label;
  wrap.append(title, control);
  if (hint) {
    const note = document.createElement('span');
    note.className = 'desc';
    note.textContent = hint;
    wrap.appendChild(note);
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

/* ---- the editor ----
   Name, color (the eight palette swatches and Custom), icon, person and
   Hide on this kiosk. Only what was changed is kept: Home Assistant's
   name and the palette's color for the list's place stay theirs to give. */
function openEditor(list) {
  const source = sources().find((s) => s.entity === list.entity) || { entity: list.entity, on: true };
  const draft = { color: list.color, icon: source.icon || '', person: source.person || '', hidden: !!list.hidden };
  const shell = modalShell({ title: list.name || list.entity, width: 460, onDismiss: () => shell.close() });
  const form = document.createElement('div');
  form.className = 'modal-form';

  const name = document.createElement('input');
  name.type = 'text';
  name.className = 'field';
  name.maxLength = 60;
  name.value = list.name || '';
  name.placeholder = list.haName || '';

  const swatches = document.createElement('div');
  swatches.className = 'calendar-swatches';
  swatches.setAttribute('role', 'radiogroup');
  swatches.setAttribute('aria-label', t('todoEditColor'));
  const paint = () => {
    for (const el of swatches.children) {
      const on = el.dataset.rgb ? el.dataset.rgb === draft.color
        : !PALETTE.some(([rgb]) => rgb === draft.color);
      el.classList.toggle('on', on);
      el.setAttribute('aria-checked', on ? 'true' : 'false');
      if (!el.dataset.rgb) el.style.background = on ? `rgb(${parseRgb(draft.color).join(', ')})` : '';
    }
    paintIcon();
  };
  for (const [rgb, id] of PALETTE) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'calendar-swatch';
    b.dataset.rgb = rgb;
    b.style.setProperty('--swatch', `rgb(${rgb.split(',').join(', ')})`);
    b.title = t(id);
    b.setAttribute('role', 'radio');
    b.setAttribute('aria-label', t(id));
    b.addEventListener('click', () => { draft.color = rgb; paint(); });
    swatches.appendChild(b);
  }
  const custom = document.createElement('button');
  custom.type = 'button';
  custom.className = 'calendar-swatch custom';
  custom.title = t('calendarColorCustom');
  custom.setAttribute('role', 'radio');
  custom.setAttribute('aria-label', t('calendarColorCustom'));
  custom.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 22a10 10 0 1 1 10-10c0 2.5-2 3.5-4 3.5h-2a2 2 0 0 0-1.5 3.3A2 2 0 0 1 12 22z"/><circle cx="7.5" cy="10.5" r="1"/><circle cx="12" cy="7.5" r="1"/><circle cx="16.5" cy="10.5" r="1"/></svg>';
  custom.addEventListener('click', async () => {
    const picked = await pickColor({ title: t('calendarColorCustom'), rgb: draft.color });
    if (picked == null) return;
    draft.color = picked;
    paint();
  });
  swatches.appendChild(custom);

  // The icon, in the list's color, for a list with no person.
  const icon = button('', 'btn-ghost todo-icon-pick', async () => {
    const picked = await pickIcon({ title: t('todoEditIcon'), value: draft.icon });
    if (picked == null) return;
    draft.icon = picked;
    paintIcon();
  });
  icon.setAttribute('aria-label', t('todoEditIcon'));
  function paintIcon() {
    icon.style.color = `rgb(${parseRgb(draft.color).join(', ')})`;
    iconPaths([draft.icon || DEFAULT_ICON]).then(([d]) => { if (d) icon.replaceChildren(svgPath(d, 22)); })
      .catch(() => {});
  }
  paint();

  // The person, picked from Home Assistant's people.
  const people = entitySpec({ domains: ['person'] });
  const person = pickField({
    spec: people,
    value: draft.person,
    placeholder: t('todoNone'),
    onClick: async () => {
      const out = await pickItem({ title: t('todoEditPerson'), spec: people,
        selected: draft.person || null, allowClear: true });
      if (!out) return;
      draft.person = out.id || '';
      person.setValue(draft.person);
    },
  });

  const hide = document.createElement('div');
  hide.className = 'row todo-hide-row';
  const hideInfo = document.createElement('div');
  hideInfo.className = 'info';
  hideInfo.innerHTML = '<div class="name"></div><div class="desc"></div>';
  hideInfo.querySelector('.name').textContent = t('todoEditHide');
  hideInfo.querySelector('.desc').textContent = t('todoEditHideHint');
  hide.append(hideInfo, switchControl(draft.hidden, t('todoEditHide'), (input) => { draft.hidden = input.checked; }));

  form.append(
    field(t('todoSortName'), name),
    field(t('todoEditColor'), swatches),
    field(t('todoEditIcon'), icon, t('todoEditIconHint')),
    field(t('todoEditPerson'), person.el, t('todoEditPersonHint')),
    hide,
  );
  shell.body.appendChild(form);

  const cancel = button(t('commonCancel'), 'btn-text', () => shell.close());
  const ok = button(t('commonSave'), 'btn-primary', async () => {
    ok.disabled = true;
    const typed = name.value.trim();
    const edited = { entity: list.entity, on: source.on !== false };
    if (typed && typed !== (list.haName || '')) edited.name = typed;
    // A color of its own, or the one it already had one saved for.
    if (draft.color !== list.color || source.color) edited.color = draft.color;
    if (draft.icon) edited.icon = draft.icon;
    if (draft.person) edited.person = draft.person;
    let done = await save(sources().map((s) => (s.entity === list.entity ? edited : s)));
    if (done && draft.hidden !== !!list.hidden) {
      const r = await cmd('todoSetHidden', { entity: list.entity, hidden: draft.hidden }).catch(() => null);
      done = !!r?.ok;
      if (!done) showToast({ title: t('commonSaveFailed'), kind: 'error' });
    }
    if (done) {
      shell.close();
      await load();
      renderTodoPage();
    } else {
      ok.disabled = false;
    }
  });
  shell.card.classList.add('calendar-editor');
  shell.foot.append(cancel, ok);
}

/* ---- the page ---- */

function listRow(list, index, count, move) {
  const row = document.createElement('div');
  row.className = 'row camera-list-row calendar-row todo-row';
  if (list.on === false || list.known === false) row.classList.add('todo-off');
  const main = document.createElement('div');
  main.className = 'camera-row-main';
  let handle = null;
  if (count > 1) {
    handle = document.createElement('span');
    handle.className = 'camera-row-icon order-handle';
    handle.innerHTML = cameraIcon('drag');
    main.appendChild(handle);
  }
  main.appendChild(mark(list));
  const info = document.createElement('div');
  info.className = 'info';
  const name = document.createElement('div');
  name.className = 'name';
  name.textContent = list.name || list.entity;
  const desc = document.createElement('div');
  desc.className = 'desc';
  desc.textContent = list.known === false ? t('todoNotInHa')
    : list.hidden ? t('todoHiddenHere')
    : list.person ? `${list.entity} · ${list.personName || list.person}` : list.entity;
  info.append(name, desc);
  main.appendChild(info);

  const actions = document.createElement('div');
  actions.className = 'camera-row-actions';
  actions.addEventListener('click', (event) => event.stopPropagation());
  if (count > 1) {
    const up = cameraAction(t('commonMoveUp'), () => move(index, index - 1), false, 'up', index === 0);
    const down = cameraAction(t('commonMoveDown'), () => move(index, index + 1), false, 'down',
      index === count - 1);
    // A phone hides the arrows and keeps the handle (app.css).
    up.classList.add('order-arrow');
    down.classList.add('order-arrow');
    actions.append(up, down);
  }
  actions.appendChild(switchControl(list.on !== false, t('todoShowList', { name: list.name || list.entity }),
    async (input) => {
      input.disabled = true;
      const order = sources().map((s) => (s.entity === list.entity ? { ...s, on: input.checked } : s));
      if (await save(order)) {
        list.on = input.checked;
        renderTodoPage();
      } else {
        input.checked = !input.checked;
      }
      input.disabled = false;
    }));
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
    if (!dragged || event.detail === 0) openEditor(list);
  });
  row.addEventListener('keydown', (event) => {
    if (event.key === 'Enter' && event.target === row) openEditor(list);
  });
  if (handle) orderable(row, handle, index, move);
  return row;
}

// Above the definition rows, under any fleet banner.
function putTop(tab, nodes) {
  const banners = tab.querySelectorAll(':scope > .fleet-banner');
  const after = banners.length ? banners[banners.length - 1] : null;
  if (after) after.after(...nodes); else tab.prepend(...nodes);
}

/* ---- The Calendar's pick of lists (calendar.todo_lists) ----
   The to-do lists the Calendar view shows with Show to-do lists on,
   mirroring the device's row in calendar_settings.dart: every list at rest
   in a dropdown-style box that opens a dialog with a checkbox for each
   list this kiosk shows. Stored as a JSON list of entity ids, empty for
   every list. */

const shownLists = () => (lists || []).filter((l) => l.on !== false && !l.hidden && l.known !== false);

export function decodeTodoPick(value) {
  try {
    const raw = JSON.parse(value || '[]');
    return Array.isArray(raw) ? raw.filter((id) => typeof id === 'string' && id.startsWith('todo.')) : [];
  } catch (_) {
    return [];
  }
}

// The lists the calendar keeps: its pick of the ones shown, or all of them
// with none picked or none of the pick left.
function keptLists(pick) {
  const all = shownLists();
  if (!pick.length) return all;
  const kept = all.filter((l) => pick.includes(l.entity));
  return kept.length ? kept : all;
}

// The row's value: All lists, or the names of the ones picked.
export function calendarTodoText(value) {
  const pick = decodeTodoPick(value);
  if (!pick.length) return t('calendarTodoAllLists');
  // Until the lists are read there are no names to show.
  if (!lists) return String(pick.length);
  const kept = keptLists(pick);
  return kept.length === shownLists().length
    ? t('calendarTodoAllLists')
    : kept.map((l) => l.name).join(', ');
}

export const loadTodoLists = load;

// The dialog. Resolves to the value to store, or null on cancel. Every
// list ticked stores no pick, so a list added later shows too.
export function openCalendarTodoPicker(title, value) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 440, onDismiss: () => close(null) });
    const close = (val) => { shell.close(); resolve(val); };
    const loadingEl = document.createElement('div');
    loadingEl.className = 'fleet-looking';
    loadingEl.innerHTML = '<div class="fleet-spinner"></div>';
    shell.body.appendChild(loadingEl);
    const cancel = document.createElement('button');
    cancel.className = 'btn-text'; cancel.textContent = deviceText('Cancel');
    cancel.addEventListener('click', () => close(null));
    const okBtn = document.createElement('button');
    okBtn.className = 'btn-primary'; okBtn.textContent = deviceText('Save');
    okBtn.disabled = true;
    shell.foot.append(cancel, okBtn);

    load().then(() => {
      const all = shownLists();
      if (!all.length) {
        const note = document.createElement('div');
        note.className = 'desc';
        note.textContent = t('todoNoLists');
        shell.body.replaceChildren(note);
        return;
      }
      const picked = new Set(keptLists(decodeTodoPick(value)).map((l) => l.entity));
      // Save is off with none ticked: the calendar would show them all.
      const sync = () => { okBtn.disabled = picked.size === 0; };
      shell.body.replaceChildren(...all.map((list) => {
        const r = document.createElement('label');
        r.className = 'row';
        r.style.cursor = 'pointer';
        const info = document.createElement('div'); info.className = 'info';
        info.innerHTML = '<div class="name"></div><div class="desc"></div>';
        info.querySelector('.name').textContent = list.name;
        info.querySelector('.desc').textContent = list.entity;
        const input = document.createElement('input');
        input.type = 'checkbox';
        input.checked = picked.has(list.entity);
        input.addEventListener('change', () => {
          if (input.checked) picked.add(list.entity);
          else picked.delete(list.entity);
          sync();
        });
        // The checkbox leads the row, the whole row toggles it.
        r.append(input, info);
        return r;
      }));
      sync();
      okBtn.addEventListener('click', () => close(JSON.stringify(
        picked.size === all.length ? [] : all.filter((l) => picked.has(l.entity)).map((l) => l.entity),
      )));
    });
  });
}

export function renderTodoPage() {
  const tab = document.getElementById('tab-todo');
  if (!tab) return;
  tab.querySelectorAll('.todo-built').forEach((n) => n.remove());

  const heading = document.createElement('h2');
  heading.className = 'card-title todo-built';
  heading.textContent = t('todoLists');
  const card = document.createElement('div');
  card.className = 'card todo-built';

  if (!lists) {
    const row = document.createElement('div');
    row.className = 'row';
    row.innerHTML = '<div class="info"><div class="desc"></div></div>';
    row.querySelector('.desc').textContent = t('commonLoading');
    card.appendChild(row);
    load().then((got) => {
      if (got) renderTodoPage();
      else row.querySelector('.desc').textContent = t('todoNoLists');
    });
  } else if (!lists.length) {
    const row = document.createElement('div');
    row.className = 'row';
    row.innerHTML = '<div class="info"><div class="name"></div><div class="desc"></div></div>';
    row.querySelector('.name').textContent = t('todoNoLists');
    row.querySelector('.desc').textContent = t('todoNoListsHint');
    card.appendChild(row);
  } else {
    // Drawn before the save lands, so a dropped row stays put.
    const move = async (from, to) => {
      if (to < 0 || to >= lists.length || from === to) return;
      const order = sources();
      order.splice(to, 0, order.splice(from, 1)[0]);
      lists.splice(to, 0, lists.splice(from, 1)[0]);
      const saving = save(order);
      renderTodoPage();
      if (!(await saving)) {
        await load();
        renderTodoPage();
      }
    };
    lists.forEach((list, index) => card.appendChild(listRow(list, index, lists.length, move)));
  }
  putTop(tab, [heading, card]);
  tab.append(...voiceCards());
}

// The lists by voice live in Home Assistant (the blueprint), so this group
// only points at the guide. Last on the page, as on the device and as
// Voice Calendar on the Calendar page.
const VOICE_DOCS_URL = 'https://kiosksatellite.com/docs/todo/#managing-lists-by-voice';

function voiceCards() {
  const heading = document.createElement('h2');
  heading.className = 'card-title todo-built';
  heading.textContent = t('todoVoiceSection');
  const card = document.createElement('div');
  card.className = 'card todo-built';
  const row = document.createElement('div');
  row.className = 'row';
  row.dataset.searchId = 'x:todo_voice';
  const info = document.createElement('div');
  info.className = 'info';
  info.innerHTML = '<div class="name"></div><div class="desc"></div>';
  info.querySelector('.name').textContent = t('todoVoiceManage');
  info.querySelector('.desc').textContent = t('todoVoiceHint');
  const link = document.createElement('a');
  link.className = 'btn-ghost';
  link.textContent = deviceText('Open guide');
  link.href = VOICE_DOCS_URL;
  link.target = '_blank';
  link.rel = 'noreferrer';
  row.append(info, link);
  card.appendChild(row);
  return [heading, card];
}

// The lists changed on the kiosk or from another page: read them again.
export async function refreshTodoPage() {
  if (!document.getElementById('tab-todo')) return;
  await load();
  renderTodoPage();
}
