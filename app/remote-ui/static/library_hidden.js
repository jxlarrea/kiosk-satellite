/* Show lists and folders (library.hidden), mirroring the device's row in
   settings_screen.dart: how many are hidden at rest in a dropdown-style box
   that opens a dialog of what each music source lists, a box ticked per
   one shown. Stored as JSON, a source's key to the ids it hides: entries
   at the root of Browse by their own id, lists as category:<key>. */
import { deviceText, t } from './localization.js';
import { cmd } from './core.js';
import { modalShell } from './widgets.js';

export function decodeLibraryHidden(value) {
  const out = {};
  try {
    const map = JSON.parse(value || '{}');
    if (map && typeof map === 'object' && !Array.isArray(map)) {
      for (const [source, ids] of Object.entries(map)) {
        if (!Array.isArray(ids)) continue;
        const set = new Set(ids.filter((id) => typeof id === 'string' && id));
        if (set.size) out[source] = set;
      }
    }
  } catch (_) {}
  return out;
}

export function encodeLibraryHidden(hidden) {
  const out = {};
  for (const source of Object.keys(hidden).sort()) {
    const ids = [...hidden[source]].sort();
    if (ids.length) out[source] = ids;
  }
  return JSON.stringify(out);
}

// The row's value: All, or how many are hidden.
export function libraryHiddenText(hidden) {
  const count = Object.values(hidden).reduce((sum, ids) => sum + ids.size, 0);
  return count ? t('libraryHiddenCount', { count: String(count) }) : deviceText('All');
}

function sourceName(source) {
  if (source.name) return source.name;
  return t(source.source === 'ha' ? 'librarySourceHa'
    : source.source === 'sonos' ? 'librarySourceSonos' : 'librarySourceMa');
}

function categoryName(key) {
  const id = {
    artists: 'libraryArtists', albums: 'libraryAlbums', tracks: 'libraryTracks',
    genres: 'libraryGenres', playlists: 'libraryPlaylists', radios: 'libraryRadio',
    radio: 'libraryRadio', podcasts: 'libraryPodcasts', audiobooks: 'libraryAudiobooks',
    favorites: 'libraryFavorites', sonos_playlists: 'librarySonosPlaylists',
  }[key];
  return id ? t(id) : key;
}

// The dialog. Unticking one adds it to the source's set, which keeps what it
// holds for entries not listed now, such as another Home Assistant
// speaker's. Resolves to the new value, or null on cancel.
export function openLibraryHiddenPicker(title, hidden, { resetLabel = null } = {}) {
  return new Promise((resolve) => {
    const off = Object.fromEntries(Object.entries(hidden).map(([k, v]) => [k, new Set(v)]));
    const shell = modalShell({ title, width: 520, onDismiss: () => close(null) });
    const close = (val) => { shell.close(); resolve(val); };
    const loading = document.createElement('div');
    loading.className = 'fleet-looking';
    loading.innerHTML = '<div class="fleet-spinner"></div>';
    shell.body.appendChild(loading);

    const box = (source, id, name, where) => {
      const r = document.createElement('label');
      r.className = 'row';
      r.style.cursor = 'pointer';
      const info = document.createElement('div'); info.className = 'info';
      info.innerHTML = '<div class="name"></div><div class="desc"></div>';
      info.querySelector('.name').textContent = name;
      info.querySelector('.desc').textContent = where;
      const input = document.createElement('input');
      input.type = 'checkbox';
      input.checked = !off[source]?.has(id);
      input.addEventListener('change', () => {
        const ids = (off[source] ??= new Set());
        if (input.checked) ids.delete(id);
        else ids.add(id);
      });
      // The checkbox leads the row, the whole row toggles it.
      r.append(input, info);
      return r;
    };

    const fill = (sources) => {
      shell.body.replaceChildren();
      if (!sources.length) {
        const note = document.createElement('div');
        note.className = 'desc';
        note.textContent = t('libraryNoSource');
        shell.body.appendChild(note);
        return;
      }
      for (const source of sources) {
        const head = document.createElement('div');
        head.className = 'lib-hidden-head';
        head.textContent = [sourceName(source), source.speaker].filter(Boolean).join(' · ');
        shell.body.appendChild(head);
        if (source.error) {
          const note = document.createElement('div');
          note.className = 'desc';
          note.style.color = 'var(--muted)';
          note.textContent = t('libraryLoadFailed');
          shell.body.appendChild(note);
        }
        for (const key of source.categories || []) {
          shell.body.appendChild(box(source.source, `category:${key}`, categoryName(key), t('libraryLibrary')));
        }
        for (const entry of source.entries || []) {
          shell.body.appendChild(box(source.source, entry.id, entry.title, t('libraryBrowse')));
        }
      }
    };

    cmd('libraryHideable', {})
      .then((r) => {
        if (r && r.ok !== false) fill(r.data?.sources || []);
        else throw new Error(r?.error || '');
      })
      .catch(() => {
        const note = document.createElement('div');
        note.className = 'desc';
        note.textContent = t('libraryLoadFailed');
        shell.body.replaceChildren(note);
      });

    if (resetLabel) {
      const resetBtn = document.createElement('button');
      resetBtn.className = 'btn-text';
      resetBtn.textContent = resetLabel;
      resetBtn.addEventListener('click', () => close('default'));
      shell.foot.appendChild(resetBtn);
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
