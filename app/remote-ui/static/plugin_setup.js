import { deviceText, pluginError, pluginText, t } from './localization.js';
import { cmd } from './core.js';
import { loadList, pickField, pickItem } from './entity_picker.js';
import { copyText, messageBox, modalShell, showToast } from './widgets.js';

/* Settings page buttons and plugin choices, the browser's side of
   plugin_setup.dart. The host owns each run: Start asks the plugin to work,
   the plugin reports progress or an outcome, and this page paints what the
   host says. Questions a plugin asks during a run started here open as a
   dialog. A row carries its run target in data-setup-target and its plugin
   in data-setup-plugin, so rows in a list row editor follow along too.
   Choice lists can be large, so the page asks only for those whose
   revision changed. */

const REFRESH = 'M21 12a9 9 0 1 1-2.64-6.36M21 3v6h-6';
const OPEN_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 3h6v6M21 3 10 14M10 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-5"/></svg>';
const COPY_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h9"/></svg>';
const CHECK_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
const states = new Map();
const choiceLists = new Map();
const asked = new Set();

// Validates a run's optional http or https link before anything touches href or the clipboard.
export function setupLink(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const value = raw.url;
  if (typeof value !== 'string' || !value || value.length > 2000 || /[\u0000-\u0020]/.test(value)) return null;
  const schemeEnd = value.indexOf('://');
  if (schemeEnd <= 0) return null;
  const authority = value.slice(schemeEnd + 3).split(/[/?#]/, 1)[0];
  if (!authority || authority.includes('@')) return null;
  let parsed;
  try { parsed = new URL(value); } catch (_) { return null; }
  if ((parsed.protocol !== 'http:' && parsed.protocol !== 'https:')
    || parsed.username || parsed.password || !parsed.hostname) return null;
  if (parsed.port) {
    const port = Number(parsed.port);
    if (!Number.isInteger(port) || port < 1 || port > 65535) return null;
  }
  const rawLabel = typeof raw.label === 'string' && !/[\u0000-\u001f]/.test(raw.label) ? raw.label.trim() : '';
  return { href: parsed.href, url: value, label: rawLabel.slice(0, 40) };
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function info(title, description = '') {
  const node = element('div', undefined, 'info'); node.append(element('div', title, 'name'));
  if (description) node.append(element('div', description, 'desc'));
  return node;
}

const pageOf = (id) => [...document.querySelectorAll('#tab-plugins > .subpage')].find((el) => el.dataset.subpage === id);
const runOf = (id, target) => states.get(id)?.runs?.[target] || null;

async function start(plugin, target, key, settled) {
  // A text field saves as it loses focus, so the plugin sees it first.
  await settled();
  const result = await cmd('runPluginSetup', { id: plugin.id, target, key }, { timeoutMs: 15000 });
  if (!result.ok) {
    showToast({ title: pluginText('Plugin'), message: pluginError(result.error), kind: 'error' });
    return;
  }
  await refreshPluginSetup(plugin.id);
}

async function cancel(plugin, target) {
  const run = runOf(plugin.id, target);
  if (!run) return;
  await cmd('cancelPluginSetup', { id: plugin.id, run: run.run }, { timeoutMs: 15000 });
  await refreshPluginSetup(plugin.id);
}

// A manifest button: the title and description, the run's progress or
// outcome below, and the button, which reads Cancel while it runs.
export function setupButtonRow(plugin, button, settled) {
  const target = `button:${button.id}`;
  const row = element('div', undefined, 'row plugin-setup-row');
  row.dataset.searchId = `plugin:${plugin.id}:button:${button.id}`;
  row.dataset.setupTarget = target;
  row.dataset.setupPlugin = plugin.id;
  const text = info(button.title, button.description || '');
  text.append(element('div', undefined, 'desc plugin-setup-status'));
  const link = element('div', undefined, 'plugin-setup-link'); link.hidden = true;
  text.append(link);
  const press = element('button', button.label, 'btn-ghost plugin-setup-start'); press.type = 'button';
  press.dataset.label = button.label;
  press.onclick = async () => {
    if (row.dataset.running === 'true') { await cancel(plugin, target); return; }
    const confirm = button.confirm;
    if (confirm) {
      const answer = await messageBox({ title: confirm.title, message: confirm.message,
        buttons: ['Cancel', confirm.confirmLabel], buttonText: (label) => (label === 'Cancel' ? pluginText('Cancel') : label) });
      if (answer !== confirm.confirmLabel) return;
    }
    await start(plugin, 'button', button.id, settled);
  };
  row.append(text, press);
  paint(row, plugin.id, plugin.running === true);
  if (!states.has(plugin.id)) refreshPluginSetup(plugin.id);
  return row;
}

// The picked choice by its label and Refresh beside it, which spins and
// cancels while the plugin looks. [setting] needs only a key, a title and
// the optional emptyText the plugin's manifest gives it,
// and a list row field passes its dotted path as the key, such as
// panels.tiles.sensor.
export function choiceControl(plugin, setting, value, settled, onPick) {
  const spec = choiceSpec(plugin.id, setting.key, setting.emptyText);
  let picked = value;
  const open = plugin.running === true || !!value;
  const field = pickField({
    spec, value, placeholder: deviceText('Not set'), enabled: open && !choicesOff(plugin.id, setting.key),
    onClick: async () => {
      const out = await pickItem({ title: setting.title, spec, selected: picked || null, allowClear: true });
      if (!out || (out.id ?? '') === picked) return;
      picked = out.id ?? '';
      await onPick(picked, field.el);
      field.setValue(picked);
    },
  });
  const target = `choices:${setting.key}`;
  const refresh = element('button', undefined, 'icon-btn plugin-setup-start'); refresh.type = 'button';
  refresh.title = pluginText('Refresh'); refresh.setAttribute('aria-label', refresh.title);
  // Only application-owned SVG paths reach innerHTML.
  refresh.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="${REFRESH}"/></svg>`;
  const control = element('div', undefined, 'plugin-choice');
  control.append(field.el, refresh);
  const status = element('div', undefined, 'desc plugin-setup-status');
  const link = element('div', undefined, 'plugin-setup-link'); link.hidden = true;
  const missing = element('div', pluginText('This choice is no longer listed.'), 'desc dp-missing'); missing.hidden = true;
  field.el.addEventListener('dp-painted', (event) => { missing.hidden = !event.detail.missing; });
  // The field painted once before the listener, with the list it already had.
  field.repaint();
  return {
    control,
    // Placed under the row's name and description.
    lines: [missing, status, link],
    attach(row) {
      row.dataset.setupTarget = target;
      row.dataset.setupPlugin = plugin.id;
      row.choicesSwitched = (off) => field.setEnabled(open && !off);
      if (setting.emptyText) row.dataset.choicesEmpty = setting.emptyText;
      refresh.onclick = async () => {
        if (row.dataset.running === 'true') await cancel(plugin, target);
        else await start(plugin, 'choices', setting.key, settled);
      };
      paint(row, plugin.id, plugin.running === true);
      if (!states.has(plugin.id)) refreshPluginSetup(plugin.id);
    },
  };
}

// A choice shows its label, with its detail below and its value on the
// right, the way an entity shows its state, and its category as a chip. A
// plain choice with only a label shows its ID below instead. Groups head
// their choices in the order they first appear, once any choice has one.
const rich = (choice) => ['group', 'value', 'category', 'icon'].some((field) => choice[field]);

// What a choices setting says before the plugin lists any: the plugin's own
// words from the manifest, else that it has none yet.
const emptyText = (text) => text || pluginText('No choices yet. Refresh to look for them.');

export function choiceSpec(id, key, empty) {
  const choices = () => states.get(id)?.choices?.[key];
  return {
    key: `pluginChoices:${id}:${key}`,
    loader: async () => {
      // Nothing listed yet is an empty list, not a source that failed, so
      // the picker says so instead of blaming Home Assistant.
      const list = choices() || [];
      return { items: list.map((choice) => ({ id: choice.id, name: choice.label,
        sub: choice.detail || (choice.label === choice.id || rich(choice) ? '' : choice.id),
        subMono: !choice.detail, state: choice.value || null, chip: choice.category || null,
        group: choice.group || '', iconPath: choice.iconPath || null,
        available: true })), notes: {} };
    },
    searchHint: pluginText('Search'),
    noGroup: '', chips: true, byGroupName: false, keep: null,
    emptyText: emptyText(empty),
    get headings() { return !!choices()?.some((choice) => choice.group); },
  };
}

// The label of the choice [value] at [key], once the plugin lists it.
export function choiceLabel(id, key, value) {
  return states.get(id)?.choices?.[key]?.find((choice) => choice.id === value)?.label ?? null;
}

// Reads a plugin's choices for a page that only shows their labels.
export function watchPluginSetup(id) {
  if (!states.has(id)) refreshPluginSetup(id);
}

// Whether the plugin turned the choices at [key] off, such as while its
// device cannot be reached.
function choicesOff(id, key) {
  return !!states.get(id)?.choicesOff?.includes(key);
}

function paint(row, id, running) {
  const state = states.get(id) || {};
  const target = row.dataset.setupTarget;
  const run = state.runs?.[target] || null;
  const busy = run?.state === 'running';
  const off = target.startsWith('choices:') && choicesOff(id, target.slice('choices:'.length));
  row.choicesSwitched?.(off);
  row.dataset.running = String(busy);
  const start = row.querySelector('.plugin-setup-start');
  if (start) {
    start.dataset.pluginDisabled = String(!running || off);
    start.disabled = !running || (off && !busy);
    if (start.dataset.label) {
      start.textContent = busy ? pluginText('Cancel') : start.dataset.label;
      start.classList.toggle('plugin-setup-running', busy);
    } else {
      start.classList.toggle('plugin-setup-spinning', busy);
      start.title = pluginText(busy ? 'Cancel' : 'Refresh');
      start.setAttribute('aria-label', start.title);
    }
  }
  const status = row.querySelector('.plugin-setup-status');
  if (!status) return;
  let text = run?.code === 'timeout' ? pluginText('The plugin did not answer in time.') : (run?.message || '');
  if (!text && running && target.startsWith('choices:') && !state.choices?.[target.slice('choices:'.length)]?.length) {
    text = emptyText(row.dataset.choicesEmpty);
  }
  if (status.textContent !== text) status.textContent = text;
  status.hidden = !text;
  status.classList.toggle('error', run?.state === 'error');
  paintLink(row.querySelector('.plugin-setup-link'), run?.code === 'timeout' ? null : setupLink(run?.link));
}

function paintLink(actions, link) {
  if (!actions) return;
  if (!link) {
    if (!actions.hidden) {
      actions.hidden = true;
      delete actions.dataset.rawUrl;
    }
    return;
  }
  if (!actions.firstElementChild) {
    const open = element('a', undefined, 'btn-ghost plugin-setup-open');
    open.target = '_blank';
    open.rel = 'noopener noreferrer';
    open.innerHTML = OPEN_SVG;
    open.append(element('span', undefined, 'plugin-setup-link-label'));
    const copy = element('button', undefined, 'btn-ghost plugin-setup-copy');
    copy.type = 'button';
    const icon = element('span', undefined, 'plugin-setup-copy-icon');
    icon.innerHTML = COPY_SVG;
    copy.append(icon, element('span', undefined, 'plugin-setup-link-label'));
    let reset = 0;
    copy.resetDone = () => {
      clearTimeout(reset);
      reset = 0;
      icon.innerHTML = COPY_SVG;
      copy.classList.remove('done');
    };
    copy.onclick = async () => {
      const value = actions.dataset.rawUrl || '';
      if (!value) return;
      const ok = await copyText(value);
      icon.innerHTML = ok ? CHECK_SVG : COPY_SVG;
      copy.classList.toggle('done', ok);
      showToast({
        title: t(ok ? 'logsCopied' : 'logsCopyFailed'),
        message: ok ? '' : t('remoteCopyHelp'),
        kind: ok ? 'success' : 'error',
        duration: 2000,
      });
      clearTimeout(reset);
      reset = setTimeout(() => copy.resetDone(), 2000);
    };
    actions.append(open, copy);
  }
  const [open, copy] = actions.children;
  if (actions.dataset.rawUrl !== link.url) {
    actions.dataset.rawUrl = link.url;
    open.href = link.href;
    open.title = link.url;
    copy.resetDone?.();
  }
  const openLabel = link.label || pluginText('Open link');
  const openText = open.querySelector('.plugin-setup-link-label');
  if (openText.textContent !== openLabel) openText.textContent = openLabel;
  const copyLabel = pluginText('Copy link');
  const copyTextEl = copy.querySelector('.plugin-setup-link-label');
  if (copyTextEl.textContent !== copyLabel) copyTextEl.textContent = copyLabel;
  actions.hidden = false;
}

// Reads one plugin's runs and choices and paints its open page. The lists
// already held stay unless their revision changed.
export async function refreshPluginSetup(id) {
  const held = states.get(id);
  const result = await cmd('getPluginSetup', held ? { id, choiceRevisions: held.choiceRevisions || {} } : { id },
    { timeoutMs: 5000 }).catch(() => null);
  if (!result?.ok) return;
  const data = result.data || {};
  const revisions = data.choiceRevisions || {};
  const sent = data.choices || {};
  const choices = {};
  const kept = {};
  for (const [key, revision] of Object.entries(revisions)) {
    const list = key in sent ? sent[key] : states.get(id)?.choices?.[key];
    if (list) { choices[key] = list; kept[key] = revision; }
  }
  states.set(id, { runs: data.runs || {}, choiceRevisions: kept, choices, choicesOff: data.choicesOff || [] });
  applyPluginSetup(id);
}

export function applyPluginSetup(id) {
  const page = pageOf(id);
  const state = states.get(id) || { runs: {}, choices: {} };
  const running = page?.dataset.pluginRunning === 'true';
  for (const row of document.querySelectorAll(`[data-setup-plugin="${id}"]`)) paint(row, id, running);
  for (const key of Object.keys(state.choices || {})) {
    const listKey = `${id}:${key}`;
    const revision = String(state.choiceRevisions?.[key]);
    if (choiceLists.get(listKey) === revision) continue;
    choiceLists.set(listKey, revision);
    loadList(choiceSpec(id, key));
  }
  for (const run of Object.values(state.runs || {})) {
    if (run.origin !== 'remote' || !run.confirm) continue;
    const question = `${run.run}/${run.confirm.title}/${run.confirm.message}`;
    if (asked.has(question)) continue;
    asked.add(question);
    ask(id, run.run, run.confirm);
  }
}

// The plugin's question. It closes without an answer once the run moves on.
function ask(id, run, confirm) {
  const shell = modalShell({ title: confirm.title });
  const message = element('p', confirm.message);
  message.style.cssText = 'margin:0; color:var(--muted); font-size:15px; line-height:1.5; white-space:pre-line;';
  shell.body.append(message);
  let open = true;
  const answer = async (accepted) => {
    if (!open) return;
    open = false; shell.close();
    await cmd('answerPluginSetup', { id, run, accepted }, { timeoutMs: 15000 });
    await refreshPluginSetup(id);
  };
  const no = element('button', pluginText('Cancel'), 'btn-text'); no.type = 'button'; no.onclick = () => answer(false);
  const yes = element('button', confirm.confirmLabel, 'btn-primary'); yes.type = 'button'; yes.onclick = () => answer(true);
  shell.foot.append(no, yes);
  const watch = setInterval(() => {
    const current = Object.values(states.get(id)?.runs || {}).find((entry) => entry.run === run);
    if (!open || !current?.confirm) { clearInterval(watch); if (open) { open = false; shell.close(); } }
  }, 500);
}
