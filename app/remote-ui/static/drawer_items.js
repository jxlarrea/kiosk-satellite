// Drawer menu items (issue #1194): which rows the kiosk menu shows and in
// what order. The same model as managers/kiosk/drawer_items.dart: the
// setting holds {shown, hidden}, a row in neither is new and takes its
// default, and the picker lists every row the menu can show.
import { t } from './localization.js';
import { cmd } from './core.js';
import { pickItems } from './entity_picker.js';

export const DRAWER_ITEM_ORDER = [
  'settings', 'ha_kiosk', 'camera', 'intercom', 'alarms',
  'timers', 'calendar', 'todo', 'music_library', 'music_assistant', 'player', 'now_playing',
  'screensaver', 'lockdown', 'hold', 'battery_saver', 'apps', 'reload', 'clear_cache', 'restart',
  'exit', 'theme',
];

const OFF_BY_DEFAULT = new Set(['lockdown', 'hold', 'battery_saver', 'player', 'now_playing']);

// The device's names for the rows, the drawer's own where it has one.
const NAMES = {
  dashboard: 'drawerDashboard',
  settings: 'commonSettings',
  ha_kiosk: 'drawerHaKiosk',
  camera: 'drawerCameraView',
  intercom: 'drawerIntercom',
  alarms: 'alarmsTitle',
  timers: 'voiceTimersViewTitle',
  calendar: 'calendarTitle',
  todo: 'todoTitle',
  music_library: 'libraryTitle',
  music_assistant: 'drawerMusicAssistant',
  player: 'settingKioskAllowSendspinPlayerTitle',
  now_playing: 'drawerNowPlaying',
  screensaver: 'drawerScreensaver',
  lockdown: 'drawerLockdown',
  hold: 'settingKioskAllowHoldTitle',
  battery_saver: 'settingKioskAllowBatterySaverTitle',
  apps: 'drawerApps',
  reload: 'drawerReload',
  clear_cache: 'drawerClearCache',
  restart: 'drawerRestartDevice',
  exit: 'drawerExitApplication',
  theme: 'settingKioskAllowThemeTitle',
};

// The device picker's MDI icons, as path data.
const ICONS = {
  dashboard: 'M19,5V7H15V5H19M9,5V11H5V5H9M19,13V19H15V13H19M9,17V19H5V17H9M21,3H13V9H21V3M11,3H3V13H11V3M21,11H13V21H21V11M11,15H3V21H11V15Z',
  settings: 'M12,8A4,4 0 0,1 16,12A4,4 0 0,1 12,16A4,4 0 0,1 8,12A4,4 0 0,1 12,8M12,10A2,2 0 0,0 10,12A2,2 0 0,0 12,14A2,2 0 0,0 14,12A2,2 0 0,0 12,10M10,22C9.75,22 9.54,21.82 9.5,21.58L9.13,18.93C8.5,18.68 7.96,18.34 7.44,17.94L4.95,18.95C4.73,19.03 4.46,18.95 4.34,18.73L2.34,15.27C2.21,15.05 2.27,14.78 2.46,14.63L4.57,12.97L4.5,12L4.57,11L2.46,9.37C2.27,9.22 2.21,8.95 2.34,8.73L4.34,5.27C4.46,5.05 4.73,4.96 4.95,5.05L7.44,6.05C7.96,5.66 8.5,5.32 9.13,5.07L9.5,2.42C9.54,2.18 9.75,2 10,2H14C14.25,2 14.46,2.18 14.5,2.42L14.87,5.07C15.5,5.32 16.04,5.66 16.56,6.05L19.05,5.05C19.27,4.96 19.54,5.05 19.66,5.27L21.66,8.73C21.79,8.95 21.73,9.22 21.54,9.37L19.43,11L19.5,12L19.43,13L21.54,14.63C21.73,14.78 21.79,15.05 21.66,15.27L19.66,18.73C19.54,18.95 19.27,19.04 19.05,18.95L16.56,17.95C16.04,18.34 15.5,18.68 14.87,18.93L14.5,21.58C14.46,21.82 14.25,22 14,22H10M11.25,4L10.88,6.61C9.68,6.86 8.62,7.5 7.85,8.39L5.44,7.35L4.69,8.65L6.8,10.2C6.4,11.37 6.4,12.64 6.8,13.8L4.68,15.36L5.43,16.66L7.86,15.62C8.63,16.5 9.68,17.14 10.87,17.38L11.24,20H12.76L13.13,17.39C14.32,17.14 15.37,16.5 16.14,15.62L18.57,16.66L19.32,15.36L17.2,13.81C17.6,12.64 17.6,11.37 17.2,10.2L19.31,8.65L18.56,7.35L16.15,8.39C15.38,7.5 14.32,6.86 13.12,6.62L12.75,4H11.25Z',
  ha_kiosk: 'M5,5H10V7H7V10H5V5M14,5H19V10H17V7H14V5M17,14H19V19H14V17H17V14M10,17V19H5V14H7V17H10Z',
  camera: 'M15,8V16H5V8H15M16,6H4A1,1 0 0,0 3,7V17A1,1 0 0,0 4,18H16A1,1 0 0,0 17,17V13.5L21,17.5V6.5L17,10.5V7A1,1 0 0,0 16,6Z',
  intercom: 'M19.1,8.7C20.9,10.5 20.9,13.3 19.1,15.2L20.1,16.2C22.6,13.9 22.6,10.1 20.1,7.7L19.1,8.7M18,9.8L17,10.8C17.5,11.5 17.5,12.4 17,13.1L18,14.1C19.2,12.9 19.2,11.1 18,9.8M14,1H4A2,2 0 0,0 2,3V21A2,2 0 0,0 4,23H14A2,2 0 0,0 16,21V3A2,2 0 0,0 14,1M14,20H4V4H14V20Z',
  alarms: 'M12,20A7,7 0 0,1 5,13A7,7 0 0,1 12,6A7,7 0 0,1 19,13A7,7 0 0,1 12,20M12,4A9,9 0 0,0 3,13A9,9 0 0,0 12,22A9,9 0 0,0 21,13A9,9 0 0,0 12,4M12.5,8H11V14L15.75,16.85L16.5,15.62L12.5,13.25V8M7.88,3.39L6.6,1.86L2,5.71L3.29,7.24L7.88,3.39M22,5.72L17.4,1.86L16.11,3.39L20.71,7.25L22,5.72Z',
  timers: 'M12,20A7,7 0 0,1 5,13A7,7 0 0,1 12,6A7,7 0 0,1 19,13A7,7 0 0,1 12,20M19.03,7.39L20.45,5.97C20,5.46 19.55,5 19.04,4.56L17.62,6C16.07,4.74 14.12,4 12,4A9,9 0 0,0 3,13A9,9 0 0,0 12,22C17,22 21,17.97 21,13C21,10.88 20.26,8.93 19.03,7.39M11,14H13V8H11M15,1H9V3H15V1Z',
  calendar: 'M7 11H9V13H7V11M21 5V19C21 20.11 20.11 21 19 21H5C3.89 21 3 20.1 3 19V5C3 3.9 3.9 3 5 3H6V1H8V3H16V1H18V3H19C20.11 3 21 3.9 21 5M5 7H19V5H5V7M19 19V9H5V19H19M15 13V11H17V13H15M11 13V11H13V13H11M7 15H9V17H7V15M15 17V15H17V17H15M11 17V15H13V17H11Z',
  todo: 'M3,5H9V11H3V5M5,7V9H7V7H5M11,7H21V9H11V7M11,15H21V17H11V15M5,20L1.5,16.5L2.91,15.09L5,17.17L9.59,12.59L11,14L5,20Z',
  music_library: 'M20,2H8A2,2 0 0,0 6,4V16A2,2 0 0,0 8,18H20A2,2 0 0,0 22,16V4A2,2 0 0,0 20,2M20,16H8V4H20M12.5,15A2.5,2.5 0 0,0 15,12.5V7H18V5H14V10.5C13.58,10.19 13.07,10 12.5,10A2.5,2.5 0 0,0 10,12.5A2.5,2.5 0 0,0 12.5,15M4,6H2V20A2,2 0 0,0 4,22H18V20H4',
  music_assistant: 'M21,3V15.5A3.5,3.5 0 0,1 17.5,19A3.5,3.5 0 0,1 14,15.5A3.5,3.5 0 0,1 17.5,12C18.04,12 18.55,12.12 19,12.34V6.47L9,8.6V17.5A3.5,3.5 0 0,1 5.5,21A3.5,3.5 0 0,1 2,17.5A3.5,3.5 0 0,1 5.5,14C6.04,14 6.55,14.12 7,14.34V6L21,3Z',
  player: 'M12,20C7.59,20 4,16.41 4,12C4,7.59 7.59,4 12,4C16.41,4 20,7.59 20,12C20,16.41 16.41,20 12,20M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2M10,16.5L16,12L10,7.5V16.5Z',
  now_playing: 'M12,11A1,1 0 0,0 11,12A1,1 0 0,0 12,13A1,1 0 0,0 13,12A1,1 0 0,0 12,11M12,16.5C9.5,16.5 7.5,14.5 7.5,12C7.5,9.5 9.5,7.5 12,7.5C14.5,7.5 16.5,9.5 16.5,12C16.5,14.5 14.5,16.5 12,16.5M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2Z',
  screensaver: 'M17.75,4.09L15.22,6.03L16.13,9.09L13.5,7.28L10.87,9.09L11.78,6.03L9.25,4.09L12.44,4L13.5,1L14.56,4L17.75,4.09M21.25,11L19.61,12.25L20.2,14.23L18.5,13.06L16.8,14.23L17.39,12.25L15.75,11L17.81,10.95L18.5,9L19.19,10.95L21.25,11M18.97,15.95C19.8,15.87 20.69,17.05 20.16,17.8C19.84,18.25 19.5,18.67 19.08,19.07C15.17,23 8.84,23 4.94,19.07C1.03,15.17 1.03,8.83 4.94,4.93C5.34,4.53 5.76,4.17 6.21,3.85C6.96,3.32 8.14,4.21 8.06,5.04C7.79,7.9 8.75,10.87 10.95,13.06C13.14,15.26 16.1,16.22 18.97,15.95M17.33,17.97C14.5,17.81 11.7,16.64 9.53,14.5C7.36,12.31 6.2,9.5 6.04,6.68C3.23,9.82 3.34,14.64 6.35,17.66C9.37,20.67 14.19,20.78 17.33,17.97Z',
  lockdown: 'M12,17C10.89,17 10,16.1 10,15C10,13.89 10.89,13 12,13A2,2 0 0,1 14,15A2,2 0 0,1 12,17M18,20V10H6V20H18M18,8A2,2 0 0,1 20,10V20A2,2 0 0,1 18,22H6C4.89,22 4,21.1 4,20V10C4,8.89 4.89,8 6,8H7V6A5,5 0 0,1 12,1A5,5 0 0,1 17,6V8H18M12,3A3,3 0 0,0 9,6V8H15V6A3,3 0 0,0 12,3Z',
  hold: 'M13,16V8H15V16H13M9,16V8H11V16H9M12,2A10,10 0 0,1 22,12A10,10 0 0,1 12,22A10,10 0 0,1 2,12A10,10 0 0,1 12,2M12,4A8,8 0 0,0 4,12A8,8 0 0,0 12,20A8,8 0 0,0 20,12A8,8 0 0,0 12,4Z',
  battery_saver: 'M16.67,4C17.4,4 18,4.6 18,5.33V20.67A1.33,1.33 0 0,1 16.67,22H7.33C6.6,22 6,21.4 6,20.67V5.33A1.33,1.33 0 0,1 7.33,4H9V2H15V4H16.67M16,14V12H13V9H11V12H8V14H11V17H13V14H16Z',
  apps: 'M16,20H20V16H16M16,14H20V10H16M10,8H14V4H10M16,8H20V4H16M10,14H14V10H10M4,14H8V10H4M4,20H8V16H4M10,20H14V16H10M4,8H8V4H4V8Z',
  reload: 'M17.65,6.35C16.2,4.9 14.21,4 12,4A8,8 0 0,0 4,12A8,8 0 0,0 12,20C15.73,20 18.84,17.45 19.73,14H17.65C16.83,16.33 14.61,18 12,18A6,6 0 0,1 6,12A6,6 0 0,1 12,6C13.66,6 15.14,6.69 16.22,7.78L13,11H20V4L17.65,6.35Z',
  clear_cache: 'M19.36,2.72L20.78,4.14L15.06,9.85C16.13,11.39 16.28,13.24 15.38,14.44L9.06,8.12C10.26,7.22 12.11,7.37 13.65,8.44L19.36,2.72M5.93,17.57C3.92,15.56 2.69,13.16 2.35,10.92L7.23,8.83L14.67,16.27L12.58,21.15C10.34,20.81 7.94,19.58 5.93,17.57Z',
  restart: 'M12,4C14.1,4 16.1,4.8 17.6,6.3C20.7,9.4 20.7,14.5 17.6,17.6C15.8,19.5 13.3,20.2 10.9,19.9L11.4,17.9C13.1,18.1 14.9,17.5 16.2,16.2C18.5,13.9 18.5,10.1 16.2,7.7C15.1,6.6 13.5,6 12,6V10.6L7,5.6L12,0.6V4M6.3,17.6C3.7,15 3.3,11 5.1,7.9L6.6,9.4C5.5,11.6 5.9,14.4 7.8,16.2C8.3,16.7 8.9,17.1 9.6,17.4L9,19.4C8,19 7.1,18.4 6.3,17.6Z',
  exit: 'M16.56,5.44L15.11,6.89C16.84,7.94 18,9.83 18,12A6,6 0 0,1 12,18A6,6 0 0,1 6,12C6,9.83 7.16,7.94 8.88,6.88L7.44,5.44C5.36,6.88 4,9.28 4,12A8,8 0 0,0 12,20A8,8 0 0,0 20,12C20,9.28 18.64,6.88 16.56,5.44M13,3H11V13H13',
  theme: 'M7.5,2C5.71,3.15 4.5,5.18 4.5,7.5C4.5,9.82 5.71,11.85 7.53,13C4.46,13 2,10.54 2,7.5A5.5,5.5 0 0,1 7.5,2M19.07,3.5L20.5,4.93L4.93,20.5L3.5,19.07L19.07,3.5M12.89,5.93L11.41,5L9.97,6L10.39,4.3L9,3.24L10.75,3.12L11.33,1.47L12,3.1L13.73,3.13L12.38,4.26L12.89,5.93M9.59,9.54L8.43,8.81L7.31,9.59L7.65,8.27L6.56,7.44L7.92,7.35L8.37,6.06L8.88,7.33L10.24,7.36L9.19,8.23L9.59,9.54M19,13.5A5.5,5.5 0 0,1 13.5,19C12.28,19 11.15,18.6 10.24,17.93L17.93,10.24C18.6,11.15 19,12.28 19,13.5M14.6,20.08L17.37,18.93L17.13,22.28L14.6,20.08M18.93,17.38L20.08,14.61L22.28,17.15L18.93,17.38M20.08,12.42L18.94,9.64L22.28,9.88L20.08,12.42M9.63,18.93L12.4,20.08L9.87,22.27L9.63,18.93Z',
  plugin: 'M22,13.5C22,15.26 20.7,16.72 19,16.96V20A2,2 0 0,1 17,22H13.2V21.7A2.7,2.7 0 0,0 10.5,19C9,19 7.8,20.21 7.8,21.7V22H4A2,2 0 0,1 2,20V16.2H2.3C3.79,16.2 5,15 5,13.5C5,12 3.79,10.8 2.3,10.8H2V7A2,2 0 0,1 4,5H7.04C7.28,3.3 8.74,2 10.5,2C12.26,2 13.72,3.3 13.96,5H17A2,2 0 0,1 19,7V10.04C20.7,10.28 22,11.74 22,13.5M17,15H18.5A1.5,1.5 0 0,0 20,13.5A1.5,1.5 0 0,0 18.5,12H17V7H12V5.5A1.5,1.5 0 0,0 10.5,4A1.5,1.5 0 0,0 9,5.5V7H4V9.12C5.76,9.8 7,11.5 7,13.5C7,15.5 5.75,17.2 4,17.88V20H6.12C6.8,18.25 8.5,17 10.5,17C12.5,17 14.2,18.25 14.88,20H17V15Z',
};

const pluginItem = (pluginId, command) => `plugin:${pluginId}/${command}`;
const isPluginItem = (id) => id.startsWith('plugin:');
const pluginViewItem = (viewId) => `plugin_view:${viewId}`;
const isPluginViewItem = (id) => id.startsWith('plugin_view:');

export function decodeDrawerItems(raw) {
  try {
    const map = raw ? JSON.parse(raw) : null;
    const ids = (list) => (Array.isArray(list) ? list : []).filter((id) => typeof id === 'string' && id);
    const shown = [...new Set(ids(map?.shown))];
    const hidden = new Set(ids(map?.hidden).filter((id) => !shown.includes(id)));
    return { shown, hidden };
  } catch (_) {
    return { shown: [], hidden: new Set() };
  }
}

function shows(items, id) {
  return items.shown.includes(id) || (!items.hidden.has(id) && !OFF_BY_DEFAULT.has(id));
}

function insertAtDefault(rows, id) {
  if (isPluginItem(id)) {
    let i = 0;
    while (i < rows.length && isPluginItem(rows[i])) i++;
    rows.splice(i, 0, id);
    return;
  }
  if (isPluginViewItem(id)) {
    let last = -1;
    for (let i = 0; i < rows.length; i++) {
      if (isPluginViewItem(rows[i])) last = i;
    }
    if (last >= 0) { rows.splice(last + 1, 0, id); return; }
    const appsAt = rows.indexOf('apps');
    if (appsAt >= 0) { rows.splice(appsAt + 1, 0, id); return; }
    const footAt = rows.findIndex((r) => r === 'reload' || r === 'clear_cache' || r === 'restart' || r === 'exit' || r === 'theme');
    rows.splice(footAt >= 0 ? footAt : rows.length, 0, id);
    return;
  }
  for (let i = DRAWER_ITEM_ORDER.indexOf(id) - 1; i >= 0; i--) {
    const before = rows.indexOf(DRAWER_ITEM_ORDER[i]);
    if (before >= 0) { rows.splice(before + 1, 0, id); return; }
  }
  rows.unshift(id);
}

// The rows of [available] the menu shows, in menu order.
function arrange(items, available) {
  const pool = new Set(available);
  const out = items.shown.filter((id) => pool.has(id));
  const order = [
    ...available.filter(isPluginItem),
    ...available.filter(isPluginViewItem),
    ...DRAWER_ITEM_ORDER.filter((id) => pool.has(id)),
  ];
  for (const id of order) {
    if (!out.includes(id) && shows(items, id)) insertAtDefault(out, id);
  }
  return out;
}

// The plugin actions that asked for the drawer, running or not, as the
// device lists them. A stopped plugin keeps its place while it is stopped.
async function pluginActions() {
  try {
    const r = await cmd('getPluginActions');
    return r?.ok && Array.isArray(r.data) ? r.data.filter((a) => a.drawer === true) : [];
  } catch (_) {
    return [];
  }
}

async function pluginViews() {
  try {
    const r = await cmd('getPluginViews');
    return r?.ok && Array.isArray(r.data) ? r.data.filter((v) => v.quickControls !== false) : [];
  } catch (_) {
    return [];
  }
}

// The names of the built-in rows on, for the row's summary.
export function drawerItemsText(raw) {
  return arrange(decodeDrawerItems(raw), DRAWER_ITEM_ORDER).map((id) => t(NAMES[id])).join(', ');
}

// The picker over every row, the rows on picked in menu order. Resolves to
// the value to save, or null on cancel. [remoteOn] is the device's Remote
// administration switch: while it is off the menu keeps Settings anyway.
export async function openDrawerItemsPicker(raw, remoteOn) {
  const items = decodeDrawerItems(raw);
  const [actions, views] = await Promise.all([pluginActions(), pluginViews()]);
  const all = [
    ...actions.map((a) => pluginItem(a.pluginId, a.command)),
    ...views.map((v) => pluginViewItem(v.id)),
    ...DRAWER_ITEM_ORDER,
  ];
  const spec = {
    key: 'drawer_items',
    loader: async () => ({
      items: [
        ...actions.map((a) => ({
          id: pluginItem(a.pluginId, a.command),
          name: t('drawerPluginAction', { pluginName: String(a.pluginName), actionTitle: String(a.title) }),
          iconPath: ICONS.plugin, group: '', available: a.available === true, raw: a,
        })),
        ...views.map((v) => ({
          id: pluginViewItem(v.id),
          name: String(v.label || v.title || v.id),
          sub: String(v.pluginName || ''),
          iconPath: ICONS.plugin, group: '', available: v.available === true, raw: v,
        })),
        ...DRAWER_ITEM_ORDER.map((id) => ({
          id,
          name: t(NAMES[id]),
          sub: id === 'settings' && !remoteOn ? t('drawerItemsSettingsKept') : null,
          iconPath: ICONS[id], group: '', available: true, raw: {},
        })),
      ],
      notes: {},
    }),
    searchHint: t('drawerItemsSearch'),
    noGroup: '', chips: false, headings: false, byGroupName: false, keep: null,
  };
  const ids = await pickItems({ title: t('settingUiDrawerItemsTitle'), spec, selected: arrange(items, all) });
  if (!ids) return null;
  // Only what was listed is kept, so an action its plugin dropped goes too.
  const hidden = all.filter((id) => !ids.includes(id)).sort();
  return JSON.stringify({ shown: ids, hidden });
}
