import { api, cmd, state } from './core.js';
import { readOnlyRow } from './device.js';
import { SUBPAGE_ICONS } from './icons.js';
import { modalShell } from './widgets.js';

/* A choice made by its looks (a voice skin, a visualizer): the current
   one's name in a dropdown's box, opening a grid of every one as a picture,
   the device's picker. Keeps the row's own (localized) title and option
   labels and its key. `missing` is the label of a plugin's that is not
   installed, in the kiosk's language through `text`. A picture comes from
   the address `source` gives or, without one, from `command`. */
export function pictureRow(row, key, current, { missing, text, source, command }) {
  const title = row.querySelector('.name')?.textContent || '';
  const desc = row.querySelector('.desc')?.textContent || '';
  // A plugin's skin reads as the plugin's name. One no longer installed
  // says so in the kiosk's language.
  const skinName = (id, label) => id.startsWith('plugin:') && label === missing
    ? text(missing) : label;
  let skins = [...(row.querySelector('select')?.options || [])]
    .map((o) => ({ id: o.value, name: skinName(o.value, o.textContent) }));
  if (!skins.length) return row;
  const builtIn = skins.filter((k) => !k.id.startsWith('plugin:'));
  const stored = () => (state.settings || []).find((s) => s.key === key);
  const nameOf = (id) => skins.find((k) => k.id === id)?.name
    || skinName(id, `${stored()?.optionLabels?.[id] || id}`);
  // Plugins come and go while the page is open: the list is read again
  // each time the picker opens. Built-in skins keep their localized names.
  const refresh = async () => {
    try {
      const data = await api('/api/settings').then((r) => r.json());
      const def = (data.settings || []).find((x) => x.key === key);
      if (!Array.isArray(def?.options)) return;
      skins = [...builtIn, ...def.options.filter((id) => `${id}`.startsWith('plugin:'))
        .map((id) => ({ id, name: skinName(id, `${def.optionLabels?.[id] || id}`) }))];
      current = `${def.value ?? current}`;
      box.textContent = nameOf(current);
    } catch (_) {}
  };
  const picker = readOnlyRow(title, desc, '', false);
  picker.dataset.key = key;
  picker.style.cursor = 'pointer';
  const box = document.createElement('button');
  box.type = 'button';
  box.className = 'select-box';
  box.textContent = nameOf(current);
  box.setAttribute('aria-haspopup', 'dialog');
  picker.lastElementChild.replaceWith(box);
  const open = async () => {
    await refresh();
    const picked = await openPicker(title, skins, current, source, command);
    if (!picked || picked === current) return;
    current = picked;
    box.textContent = nameOf(picked);
    api('/api/settings', { method: 'PATCH', body: JSON.stringify({ [key]: picked }) })
      .catch(() => null);
  };
  // The box's own clicks and keys arrive here too.
  picker.addEventListener('click', open);
  picker.updateSetting = () => {
    current = `${stored()?.value ?? current}`;
    box.textContent = nameOf(current);
    return true;
  };
  row.replaceWith(picker);
  return picker;
}

function openPicker(title, skins, current, source, command) {
  return new Promise((resolve) => {
    const shell = modalShell({ title, width: 640, onDismiss: () => close(null) });
    const close = (id) => { shell.close(); resolve(id); };
    shell.foot.remove();
    const grid = document.createElement('div');
    grid.style.cssText = 'display:grid; grid-template-columns:repeat(auto-fill, minmax(170px, 1fr)); gap:14px; padding:4px 2px';
    for (const skin of skins) {
      const tile = document.createElement('button');
      tile.type = 'button';
      tile.style.cssText = 'display:flex; flex-direction:column; gap:6px; padding:0; border:0; background:none; color:inherit; text-align:start; cursor:pointer; font:inherit';
      const picked = skin.id === current;
      const frame = `display:block; width:100%; aspect-ratio:16/10; border-radius:12px; box-sizing:border-box; border:${picked ? '3px solid var(--primary)' : '1px solid var(--divider)'}`;
      let img;
      if (!source || skin.id.startsWith('plugin:')) {
        // The kiosk sends it. The plugin mark stands in for a plugin that
        // ships none.
        img = document.createElement('div');
        img.innerHTML = SUBPAGE_ICONS.Plugins;
        img.style.cssText = `${frame}; display:flex; align-items:center; justify-content:center; background:var(--surface-2); color:var(--muted); overflow:hidden`;
        const glyph = img.firstElementChild;
        glyph.setAttribute('width', '40');
        glyph.setAttribute('height', '40');
        const box = img;
        cmd(...command(skin.id), { timeoutMs: 15000 })
          .then((r) => {
            if (!r?.ok || !r.data?.data) return;
            const picture = document.createElement('img');
            picture.src = `data:${r.data.mime};base64,${r.data.data}`;
            picture.alt = skin.name;
            picture.style.cssText = 'display:block; width:100%; height:100%; object-fit:cover';
            box.replaceChildren(picture);
          }).catch(() => null);
      } else {
        img = document.createElement('img');
        img.src = source(skin.id);
        img.alt = skin.name;
        img.loading = 'lazy';
        img.style.cssText = `${frame}; object-fit:cover`;
      }
      const name = document.createElement('div');
      name.textContent = skin.name;
      name.style.cssText = 'font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis';
      tile.append(img, name);
      tile.addEventListener('click', () => close(skin.id));
      grid.appendChild(tile);
    }
    shell.body.appendChild(grid);
  });
}
