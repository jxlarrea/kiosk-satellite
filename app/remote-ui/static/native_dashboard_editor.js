import { haText, t } from './localization.js';
import { cmd } from './core.js';
import { messageBox, modalShell, showToast } from './widgets.js';
import { settingsPanel } from './native_dashboard_settings.js';
import { codePanel } from './native_dashboard_code.js';
import { iconPaths } from './plugin_lists.js';
import { watchUpdates } from './live.js';

/* The native dashboard editor in the browser. The kiosk draws the view in
   edit mode offscreen (dashboardPreview), the same canvas its own editor
   shows with the dashed outlines, tabs, Add card and Add section slots,
   header and footer and column grips, and says where each of those
   landed. This page lays its clicks and drags over that picture and
   changes the dashboard through dashboardEdit, the same edits the kiosk's
   own editor makes. Each edit is saved at once and shows on the kiosk too.
   Undo and Redo walk the edits made on this page. The dashboard, a view
   or a card also opens as code (native_dashboard_code.js), which is saved
   only when asked and once the kiosk has checked and drawn it. */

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
  edit: 'M20.71,7.04C21.1,6.65 21.1,6 20.71,5.63L18.37,3.29C18,2.9 17.35,2.9 16.96,3.29L15.12,5.12L18.87,8.87M3,17.25V21H6.75L17.81,9.93L14.06,6.18L3,17.25Z',
  tune: 'M3,17V19H9V17H3M3,5V7H13V5H3M13,21V19H21V17H13V15H11V21H13M7,9V11H3V13H7V15H9V9H7M21,13V11H11V13H21M15,9H17V7H21V5H17V3H15V9Z',
  plus: 'M19,13H13V19H11V13H5V11H11V5H13V11H19V13Z',
  chevron: 'M7.41,8.58L12,13.17L16.59,8.58L18,10L12,16L6,10L7.41,8.58Z',
  dock: 'M19,3H5C3.89,3 3,3.89 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V5C21,3.89 20.1,3 19,3M19,19H9V5H19V19M7,19H5V5H7V19Z',
  cog: 'M12,8A4,4 0 0,1 16,12A4,4 0 0,1 12,16A4,4 0 0,1 8,12A4,4 0 0,1 12,8M12,10A2,2 0 0,0 10,12A2,2 0 0,0 12,14A2,2 0 0,0 14,12A2,2 0 0,0 12,10M10,22C9.75,22 9.54,21.82 9.5,21.58L9.13,18.93C8.5,18.68 7.96,18.34 7.44,17.94L4.95,18.95C4.73,19.03 4.46,18.95 4.34,18.73L2.34,15.27C2.21,15.05 2.27,14.78 2.46,14.63L4.57,12.97L4.5,12L4.57,11L2.46,9.37C2.27,9.22 2.21,8.95 2.34,8.73L4.34,5.27C4.46,5.05 4.73,4.96 4.95,5.05L7.44,6.05C7.96,5.66 8.5,5.32 9.13,5.07L9.5,2.42C9.54,2.18 9.75,2 10,2H14C14.25,2 14.46,2.18 14.5,2.42L14.87,5.07C15.5,5.32 16.04,5.66 16.56,6.05L19.05,5.05C19.27,4.96 19.54,5.05 19.66,5.27L21.66,8.73C21.79,8.95 21.73,9.22 21.54,9.37L19.43,11L19.5,12L19.43,13L21.54,14.63C21.73,14.78 21.79,15.05 21.66,15.27L19.66,18.73C19.54,18.95 19.27,19.04 19.05,18.95L16.56,17.95C16.04,18.34 15.5,18.68 14.87,18.93L14.5,21.58C14.46,21.82 14.25,22 14,22H10M11.25,4L10.88,6.61C9.68,6.86 8.62,7.5 7.85,8.39L5.44,7.35L4.69,8.65L6.8,10.2C6.4,11.37 6.4,12.64 6.8,13.8L4.68,15.36L5.43,16.66L7.86,15.62C8.63,16.5 9.68,17.14 10.87,17.38L11.24,20H12.76L13.13,17.39C14.32,17.14 15.37,16.5 16.14,15.62L18.57,16.66L19.32,15.36L17.2,13.81C17.6,12.64 17.6,11.37 17.2,10.2L19.31,8.65L18.56,7.35L16.15,8.39C15.38,7.5 14.32,6.86 13.12,6.62L12.75,4H11.25Z',
  devices: 'M3 6H21V4H3C1.9 4 1 4.9 1 6V18C1 19.1 1.9 20 3 20H7V18H3V6M13 12H9V13.78C8.39 14.33 8 15.11 8 16C8 16.89 8.39 17.67 9 18.22V20H13V18.22C13.61 17.67 14 16.88 14 16S13.61 14.33 13 13.78V12M11 17.5C10.17 17.5 9.5 16.83 9.5 16S10.17 14.5 11 14.5 12.5 15.17 12.5 16 11.83 17.5 11 17.5M22 8H16C15.5 8 15 8.5 15 9V19C15 19.5 15.5 20 16 20H22C22.5 20 23 19.5 23 19V9C23 8.5 22.5 8 22 8M21 18H17V10H21V18Z',
  check: 'M21,7L9,19L3.5,13.5L4.91,12.09L9,16.17L19.59,5.59L21,7Z',
  themeAuto: 'M14.3,16L13.6,14H10.4L9.7,16H7.8L11,7H13L16.2,16H14.3M20,8.69V4H15.31L12,0.69L8.69,4H4V8.69L0.69,12L4,15.31V20H8.69L12,23.31L15.31,20H20V15.31L23.31,12L20,8.69M10.85,12.65H13.15L12,9L10.85,12.65Z',
  themeLight: 'M3.55 19.09L4.96 20.5L6.76 18.71L5.34 17.29M12 6C8.69 6 6 8.69 6 12S8.69 18 12 18 18 15.31 18 12C18 8.68 15.31 6 12 6M20 13H23V11H20M17.24 18.71L19.04 20.5L20.45 19.09L18.66 17.29M20.45 5L19.04 3.6L17.24 5.39L18.66 6.81M13 1H11V4H13M6.76 5.39L4.96 3.6L3.55 5L5.34 6.81L6.76 5.39M1 13H4V11H1M13 20H11V23H13',
  themeDark: 'M17.75,4.09L15.22,6.03L16.13,9.09L13.5,7.28L10.87,9.09L11.78,6.03L9.25,4.09L12.44,4L13.5,1L14.56,4L17.75,4.09M21.25,11L19.61,12.25L20.2,14.23L18.5,13.06L16.8,14.23L17.39,12.25L15.75,11L17.81,10.95L18.5,9L19.19,10.95L21.25,11M18.97,15.95C19.8,15.87 20.69,17.05 20.16,17.8C19.84,18.25 19.5,18.67 19.08,19.07C15.17,23 8.84,23 4.94,19.07C1.03,15.17 1.03,8.83 4.94,4.93C5.34,4.53 5.76,4.17 6.21,3.85C6.96,3.32 8.14,4.21 8.06,5.04C7.79,7.9 8.75,10.87 10.95,13.06C13.14,15.26 16.1,16.22 18.97,15.95M17.33,17.97C14.5,17.81 11.7,16.64 9.53,14.5C7.36,12.31 6.2,9.5 6.04,6.68C3.23,9.82 3.34,14.64 6.35,17.66C9.37,20.67 14.19,20.78 17.33,17.97Z',
};

// The card types by kind, as the kiosk's Add card picker groups them, with
// their names, what they show and their icons.
const CARD_GROUPS = [
  ['controls', 'nativeDashboardsControls', ['tile', 'pill', 'light', 'thermostat', 'cover', 'fan', 'vacuum', 'button', 'mini-media-player', 'timers', 'time-alarm', 'profile-switcher']],
  ['information', 'nativeDashboardsInformation', ['sensor', 'statistic', 'gauge', 'entities', 'mini-graph', 'clock-weather', 'clock', 'calendar', 'todo', 'energy-flow', 'picture-entity', 'glance', 'badges', 'map', 'template']],
  ['layout', 'nativeDashboardsLayout', ['heading', 'separator', 'navigation', 'picture', 'markdown', 'vertical-stack', 'grid', 'swipe', 'tabs', 'popup']],
];
const CARD_TEXT = {
  'vertical-stack': ['nativeDashboardsStack', 'nativeDashboardsStackHint'],
  grid: ['nativeDashboardsGrid', 'nativeDashboardsGridHint'],
  tile: ['nativeDashboardsTile', 'nativeDashboardsTileHint'],
  light: ['nativeDashboardsLightCard', 'nativeDashboardsLightHint'],
  thermostat: ['nativeDashboardsThermostat', 'nativeDashboardsThermostatHint'],
  cover: ['nativeDashboardsCover', 'nativeDashboardsCoverHint'],
  fan: ['nativeDashboardsFan', 'nativeDashboardsFanHint'],
  vacuum: ['nativeDashboardsVacuum', 'nativeDashboardsVacuumHint'],
  button: ['gestureButton', 'nativeDashboardsButtonHint'],
  sensor: ['esphomeTypeSensorGroup', 'nativeDashboardsSensorHint'],
  statistic: ['nativeDashboardsStatistic', 'nativeDashboardsStatisticHint'],
  gauge: ['nativeDashboardsGauge', 'nativeDashboardsGaugeHint'],
  map: ['nativeDashboardsMap', 'nativeDashboardsMapHint'],
  separator: ['nativeDashboardsSeparator', 'nativeDashboardsSeparatorHint'],
  pill: ['nativeDashboardsPill', 'nativeDashboardsPillHint'],
  popup: ['nativeDashboardsPopup', 'nativeDashboardsPopupHint'],
  swipe: ['nativeDashboardsSwipe', 'nativeDashboardsSwipeHint'],
  tabs: ['nativeDashboardsTabs', 'nativeDashboardsTabsHint'],
  entities: ['settingScreensaverGlanceEntitiesTitle', 'nativeDashboardsEntitiesHint'],
  'mini-graph': ['nativeDashboardsMiniGraph', 'nativeDashboardsMiniGraphKindsHint'],
  'clock-weather': ['nativeDashboardsClockWeather', 'nativeDashboardsClockWeatherHint'],
  clock: ['nativeDashboardsDigitalClock', 'nativeDashboardsDigitalClockHint'],
  'mini-media-player': ['nativeDashboardsMiniMediaPlayer', 'nativeDashboardsMiniMediaPlayerHint'],
  timers: ['voiceTimers', 'nativeDashboardsTimersHint'],
  'time-alarm': ['nativeDashboardsAlarmCard', 'nativeDashboardsAlarmHint'],
  calendar: ['calendarTitle', 'nativeDashboardsCalendarHint'],
  todo: ['todoTitle', 'nativeDashboardsTodoHint'],
  'profile-switcher': ['usersCardTitle', 'usersCardHint'],
  'energy-flow': ['nativeDashboardsEnergyFlow', 'nativeDashboardsEnergyFlowHint'],
  'picture-entity': ['nativeDashboardsCamera', 'nativeDashboardsCameraHint'],
  heading: ['nativeDashboardsHeading', 'nativeDashboardsHeadingHint'],
  navigation: ['settingsMenuNavigation', 'nativeDashboardsNavigationHint'],
  glance: ['nativeDashboardsGlance', 'nativeDashboardsGlanceHint'],
  picture: ['nativeDashboardsPicture', 'nativeDashboardsPictureHint'],
  badges: ['nativeDashboardsBadges', 'nativeDashboardsBadgesHint'],
  markdown: ['nativeDashboardsMarkdown', 'nativeDashboardsMarkdownHint'],
  template: ['nativeDashboardsTemplateCard', 'nativeDashboardsTemplateCardHint'],
};
const CARD_ICONS = {
  grid: 'M4,2H20A2,2 0 0,1 22,4V20A2,2 0 0,1 20,22H4C2.92,22 2,21.1 2,20V4A2,2 0 0,1 4,2M4,4V11H11V4H4M4,20H11V13H4V20M20,20V13H13V20H20M20,4H13V11H20V4Z',
  statistic: 'M9 17H7V10H9V17M13 17H11V7H13V17M17 17H15V13H17V17M19 19H5V5H19V19.1M19 3H5C3.9 3 3 3.9 3 5V19C3 20.1 3.9 21 5 21H19C20.1 21 21 20.1 21 19V5C21 3.9 20.1 3 19 3Z',
  map: 'M20.5,3L20.34,3.03L15,5.1L9,3L3.36,4.9C3.15,4.97 3,5.15 3,5.38V20.5A0.5,0.5 0 0,0 3.5,21L3.66,20.97L9,18.9L15,21L20.64,19.1C20.85,19.03 21,18.85 21,18.62V3.5A0.5,0.5 0 0,0 20.5,3M10,5.47L14,6.87V18.53L10,17.13V5.47M5,6.46L8,5.45V17.15L5,18.31V6.46M19,17.54L16,18.55V6.86L19,5.7V17.54Z',
  separator: 'M19,13H5V11H19V13Z',
  pill: 'M4.22,11.29L11.29,4.22C13.64,1.88 17.43,1.88 19.78,4.22C22.12,6.56 22.12,10.36 19.78,12.71L12.71,19.78C10.36,22.12 6.56,22.12 4.22,19.78C1.88,17.43 1.88,13.64 4.22,11.29M5.64,12.71C4.59,13.75 4.24,15.24 4.6,16.57L10.59,10.59L14.83,14.83L18.36,11.29C19.93,9.73 19.93,7.2 18.36,5.64C16.8,4.07 14.27,4.07 12.71,5.64L5.64,12.71Z',
  popup: 'M18 18V20H4A2 2 0 0 1 2 18V8H4V18M22 6V14A2 2 0 0 1 20 16H8A2 2 0 0 1 6 14V6A2 2 0 0 1 8 4H20A2 2 0 0 1 22 6M20 6H8V14H20Z',
  swipe: 'M6,1L3,4L6,7V5H9V7L12,4L9,1V3H6V1M11,8A1,1 0 0,0 10,9V19L6.8,17.28H6.58C6.3,17.28 6.03,17.39 5.84,17.6L5.1,18.37L10,22.57C10.26,22.85 10.62,23 11,23H17.5A1.5,1.5 0 0,0 19,21.5V17.14C19,16.56 18.68,16.03 18.15,15.79L13.21,13.6L12,13.47V9A1,1 0 0,0 11,8Z',
  tabs: 'M21,3H3A2,2 0 0,0 1,5V19A2,2 0 0,0 3,21H21A2,2 0 0,0 23,19V5A2,2 0 0,0 21,3M21,19H3V5H13V9H21V19Z',
  gauge: 'M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12A10,10 0 0,0 12,2M12,4A8,8 0 0,1 20,12C20,14.4 19,16.5 17.3,18C15.9,16.7 14,16 12,16C10,16 8.2,16.7 6.7,18C5,16.5 4,14.4 4,12A8,8 0 0,1 12,4M14,5.89C13.62,5.9 13.26,6.15 13.1,6.54L11.81,9.77L11.71,10C11,10.13 10.41,10.6 10.14,11.26C9.73,12.29 10.23,13.45 11.26,13.86C12.29,14.27 13.45,13.77 13.86,12.74C14.12,12.08 14,11.32 13.57,10.76L13.67,10.5L14.96,7.29L14.97,7.26C15.17,6.75 14.92,6.17 14.41,5.96C14.28,5.91 14.15,5.89 14,5.89M10,6A1,1 0 0,0 9,7A1,1 0 0,0 10,8A1,1 0 0,0 11,7A1,1 0 0,0 10,6M7,9A1,1 0 0,0 6,10A1,1 0 0,0 7,11A1,1 0 0,0 8,10A1,1 0 0,0 7,9M17,9A1,1 0 0,0 16,10A1,1 0 0,0 17,11A1,1 0 0,0 18,10A1,1 0 0,0 17,9Z',
  'vertical-stack': 'M21 13H3A1 1 0 0 0 2 14V20A1 1 0 0 0 3 21H21A1 1 0 0 0 22 20V14A1 1 0 0 0 21 13M20 19H4V15H20M21 3H3A1 1 0 0 0 2 4V10A1 1 0 0 0 3 11H21A1 1 0 0 0 22 10V4A1 1 0 0 0 21 3M20 9H4V5H20Z',
  'tile': 'M20,20H4A2,2 0 0,1 2,18V6A2,2 0 0,1 4,4H20A2,2 0 0,1 22,6V18A2,2 0 0,1 20,20M4,6V18H20V6H4Z',
  'light': 'M12,2A7,7 0 0,0 5,9C5,11.38 6.19,13.47 8,14.74V17A1,1 0 0,0 9,18H15A1,1 0 0,0 16,17V14.74C17.81,13.47 19,11.38 19,9A7,7 0 0,0 12,2M9,21A1,1 0 0,0 10,22H14A1,1 0 0,0 15,21V20H9V21Z',
  'thermostat': 'M16.95,16.95L14.83,14.83C15.55,14.1 16,13.1 16,12C16,11.26 15.79,10.57 15.43,10L17.6,7.81C18.5,9 19,10.43 19,12C19,13.93 18.22,15.68 16.95,16.95M12,5C13.57,5 15,5.5 16.19,6.4L14,8.56C13.43,8.21 12.74,8 12,8A4,4 0 0,0 8,12C8,13.1 8.45,14.1 9.17,14.83L7.05,16.95C5.78,15.68 5,13.93 5,12A7,7 0 0,1 12,5M12,2A10,10 0 0,0 2,12A10,10 0 0,0 12,22A10,10 0 0,0 22,12C22,6.47 17.5,2 12,2Z',
  'button': 'M13 5C15.21 5 17 6.79 17 9C17 10.5 16.2 11.77 15 12.46V11.24C15.61 10.69 16 9.89 16 9C16 7.34 14.66 6 13 6S10 7.34 10 9C10 9.89 10.39 10.69 11 11.24V12.46C9.8 11.77 9 10.5 9 9C9 6.79 10.79 5 13 5M20 20.5C19.97 21.32 19.32 21.97 18.5 22H13C12.62 22 12.26 21.85 12 21.57L8 17.37L8.74 16.6C8.93 16.39 9.2 16.28 9.5 16.28H9.7L12 18V9C12 8.45 12.45 8 13 8S14 8.45 14 9V13.47L15.21 13.6L19.15 15.79C19.68 16.03 20 16.56 20 17.14V20.5M20 2H4C2.9 2 2 2.9 2 4V12C2 13.11 2.9 14 4 14H8V12L4 12L4 4H20L20 12H18V14H20V13.96L20.04 14C21.13 14 22 13.09 22 12V4C22 2.9 21.11 2 20 2Z',
  'entities': 'M7,5H21V7H7V5M7,13V11H21V13H7M4,4.5A1.5,1.5 0 0,1 5.5,6A1.5,1.5 0 0,1 4,7.5A1.5,1.5 0 0,1 2.5,6A1.5,1.5 0 0,1 4,4.5M4,10.5A1.5,1.5 0 0,1 5.5,12A1.5,1.5 0 0,1 4,13.5A1.5,1.5 0 0,1 2.5,12A1.5,1.5 0 0,1 4,10.5M7,19V17H21V19H7M4,16.5A1.5,1.5 0 0,1 5.5,18A1.5,1.5 0 0,1 4,19.5A1.5,1.5 0 0,1 2.5,18A1.5,1.5 0 0,1 4,16.5Z',
  'sensor': 'M12,9A3,3 0 0,0 9,12A3,3 0 0,0 12,15A3,3 0 0,0 15,12A3,3 0 0,0 12,9M12,17A5,5 0 0,1 7,12A5,5 0 0,1 12,7A5,5 0 0,1 17,12A5,5 0 0,1 12,17M12,4.5C7,4.5 2.73,7.61 1,12C2.73,16.39 7,19.5 12,19.5C17,19.5 21.27,16.39 23,12C21.27,7.61 17,4.5 12,4.5Z',
  'heading': 'M3,4H5V10H9V4H11V18H9V12H5V18H3V4M14,18V16H16V6.31L13.5,7.75V5.44L16,4H18V16H20V18H14Z',
  'mini-graph': 'M4 19V20H22V22H2V2H4V17C7 17 10 15 12.1 11.4C15.1 6.4 18.4 4 22 4V6C19.2 6 16.5 8.1 13.9 12.5C11.3 16.6 7.7 19 4 19Z',
  clock: 'M2,6A2,2 0 0,0 0,8V16A2,2 0 0,0 2,18H22A2,2 0 0,0 24,16V8A2,2 0 0,0 22,6M2,8H22V16H2M3,9V10.5H6.25L3,15H4.75L8,10.5V9M9.25,9V10.5H10.75V9M12,9V10.5H13.5V15H15V9M17,9A1,1 0 0,0 16,10V14A1,1 0 0,0 17,15H20A1,1 0 0,0 21,14V10A1,1 0 0,0 20,9M17.5,10.5H19.5V13.5H17.5M9.25,13.5V15H10.75V13.5',
  'mini-media-player': 'M16,9H13V14.5A2.5,2.5 0 0,1 10.5,17A2.5,2.5 0 0,1 8,14.5A2.5,2.5 0 0,1 10.5,12C11.07,12 11.58,12.19 12,12.5V7H16V9M19,3A2,2 0 0,1 21,5V19A2,2 0 0,1 19,21H5A2,2 0 0,1 3,19V5A2,2 0 0,1 5,3H19M5,5V19H19V5H5Z',
  timers: 'M12,20A7,7 0 0,1 5,13A7,7 0 0,1 12,6A7,7 0 0,1 19,13A7,7 0 0,1 12,20M19.03,7.39L20.45,5.97C20,5.46 19.55,5 19.04,4.56L17.62,6C16.07,4.74 14.12,4 12,4A9,9 0 0,0 3,13A9,9 0 0,0 12,22C17,22 21,17.97 21,13C21,10.88 20.26,8.93 19.03,7.39M11,14H13V8H11M15,1H9V3H15V1Z',
  'time-alarm': 'M12,20A7,7 0 0,1 5,13A7,7 0 0,1 12,6A7,7 0 0,1 19,13A7,7 0 0,1 12,20M12,4A9,9 0 0,0 3,13A9,9 0 0,0 12,22A9,9 0 0,0 21,13A9,9 0 0,0 12,4M12.5,8H11V14L15.75,16.85L16.5,15.62L12.5,13.25V8M7.88,3.39L6.6,1.86L2,5.71L3.29,7.24L7.88,3.39M22,5.72L17.4,1.86L16.11,3.39L20.71,7.25L22,5.72Z',
  calendar: 'M19,19H5V8H19M16,1V3H8V1H6V3H5C3.89,3 3,3.89 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V5C21,3.89 20.1,3 19,3H18V1M17,12H12V17H17V12Z',
  todo: 'M3,5H9V11H3V5M5,7V9H7V7H5M11,7H21V9H11V7M11,15H21V17H11V15M5,20L1.5,16.5L2.91,15.09L5,17.17L9.59,12.59L11,14L5,20Z',
  'profile-switcher': 'M12,4A4,4 0 0,1 16,8A4,4 0 0,1 12,12A4,4 0 0,1 8,8A4,4 0 0,1 12,4M12,14C16.42,14 20,15.79 20,18V20H4V18C4,15.79 7.58,14 12,14Z',
  'energy-flow': 'M5 20V12H2L12 3L22 12H19V20H5M12 5.69L7 10.19V18H17V10.19L12 5.69M11.5 18V14H9L12.5 7V11H15L11.5 18Z',
  'clock-weather': 'M12.74,5.47C15.1,6.5 16.35,9.03 15.92,11.46C17.19,12.56 18,14.19 18,16V16.17C18.31,16.06 18.65,16 19,16A3,3 0 0,1 22,19A3,3 0 0,1 19,22H6A4,4 0 0,1 2,18A4,4 0 0,1 6,14H6.27C5,12.45 4.6,10.24 5.5,8.26C6.72,5.5 9.97,4.24 12.74,5.47M11.93,7.3C10.16,6.5 8.09,7.31 7.31,9.07C6.85,10.09 6.93,11.22 7.41,12.13C8.5,10.83 10.16,10 12,10C12.7,10 13.38,10.12 14,10.34C13.94,9.06 13.18,7.86 11.93,7.3M13.55,3.64C13,3.4 12.45,3.23 11.88,3.12L14.37,1.82L15.27,4.71C14.76,4.29 14.19,3.93 13.55,3.64M6.09,4.44C5.6,4.79 5.17,5.19 4.8,5.63L4.91,2.82L7.87,3.5C7.25,3.71 6.65,4.03 6.09,4.44M18,9.71C17.91,9.12 17.78,8.55 17.59,8L19.97,9.5L17.92,11.73C18.03,11.08 18.05,10.4 18,9.71M3.04,11.3C3.11,11.9 3.24,12.47 3.43,13L1.06,11.5L3.1,9.28C3,9.93 2.97,10.61 3.04,11.3M19,18H16V16A4,4 0 0,0 12,12A4,4 0 0,0 8,16H6A2,2 0 0,0 4,18A2,2 0 0,0 6,20H19A1,1 0 0,0 20,19A1,1 0 0,0 19,18Z',
  'picture-entity': 'M6.03 12.03L8.03 15.5L5.5 18.68L2 12.62L6.03 12.03M17 18V15.29C17.88 14.9 18.5 14.03 18.5 13C18.5 12.43 18.3 11.9 17.97 11.5L19.94 10.35C20.95 9.76 21.3 8.47 20.71 7.46L19.33 5.06C18.74 4.05 17.45 3.7 16.44 4.28L8.31 9C7.36 9.53 7.03 10.75 7.58 11.71L9.08 14.31C9.63 15.26 10.86 15.59 11.81 15.04L13.69 13.96C13.94 14.55 14.41 15.03 15 15.29V18C15 19.1 15.9 20 17 20H22V18H17Z',
  'cover': 'M3 4H21V8H19V20H17V8H7V20H5V8H3V4M8 9H16V11H8V9M8 12H16V14H8V12M8 15H16V17H8V15M8 18H16V20H8V18Z',
  fan: 'M12,11A1,1 0 0,0 11,12A1,1 0 0,0 12,13A1,1 0 0,0 13,12A1,1 0 0,0 12,11M12.5,2C17,2 17.11,5.57 14.75,6.75C13.76,7.24 13.32,8.29 13.13,9.22C13.61,9.42 14.03,9.73 14.35,10.13C18.05,8.13 22.03,8.92 22.03,12.5C22.03,17 18.46,17.1 17.28,14.73C16.78,13.74 15.72,13.3 14.79,13.11C14.59,13.59 14.28,14 13.88,14.34C15.87,18.03 15.08,22 11.5,22C7,22 6.91,18.42 9.27,17.24C10.25,16.75 10.69,15.71 10.89,14.79C10.4,14.59 9.97,14.27 9.65,13.87C5.96,15.85 2,15.07 2,11.5C2,7 5.56,6.89 6.74,9.26C7.24,10.25 8.29,10.68 9.22,10.87C9.41,10.39 9.73,9.97 10.14,9.65C8.15,5.96 8.94,2 12.5,2Z',
  'vacuum': 'M12,2C14.65,2 17.19,3.06 19.07,4.93L17.65,6.35C16.15,4.85 14.12,4 12,4C9.88,4 7.84,4.84 6.35,6.35L4.93,4.93C6.81,3.06 9.35,2 12,2M3.66,6.5L5.11,7.94C4.39,9.17 4,10.57 4,12A8,8 0 0,0 12,20A8,8 0 0,0 20,12C20,10.57 19.61,9.17 18.88,7.94L20.34,6.5C21.42,8.12 22,10.04 22,12A10,10 0 0,1 12,22A10,10 0 0,1 2,12C2,10.04 2.58,8.12 3.66,6.5M12,6A6,6 0 0,1 18,12C18,13.59 17.37,15.12 16.24,16.24L14.83,14.83C14.08,15.58 13.06,16 12,16C10.94,16 9.92,15.58 9.17,14.83L7.76,16.24C6.63,15.12 6,13.59 6,12A6,6 0 0,1 12,6M12,8A1,1 0 0,0 11,9A1,1 0 0,0 12,10A1,1 0 0,0 13,9A1,1 0 0,0 12,8Z',
  'navigation': 'M7,17L10.2,10.2L17,7L13.8,13.8L7,17M12,11.1A0.9,0.9 0 0,0 11.1,12A0.9,0.9 0 0,0 12,12.9A0.9,0.9 0 0,0 12.9,12A0.9,0.9 0 0,0 12,11.1M12,2A10,10 0 0,1 22,12A10,10 0 0,1 12,22A10,10 0 0,1 2,12A10,10 0 0,1 12,2M12,4A8,8 0 0,0 4,12A8,8 0 0,0 12,20A8,8 0 0,0 20,12A8,8 0 0,0 12,4Z',
  'glance': 'M3 11H11V3H3M5 5H9V9H5M13 21H21V13H13M15 15H19V19H15M3 21H11V13H3M5 15H9V19H5M13 3V11H21V3M19 9H15V5H19Z',
  'picture': 'M19,19H5V5H19M19,3H5A2,2 0 0,0 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V5A2,2 0 0,0 19,3M13.96,12.29L11.21,15.83L9.25,13.47L6.5,17H17.5L13.96,12.29Z',
  'badges': 'M6.5 10C7.3 10 8 9.3 8 8.5S7.3 7 6.5 7 5 7.7 5 8.5 5.7 10 6.5 10M9 6L16 13L11 18L4 11V6H9M9 4H4C2.9 4 2 4.9 2 6V11C2 11.6 2.2 12.1 2.6 12.4L9.6 19.4C9.9 19.8 10.4 20 11 20S12.1 19.8 12.4 19.4L17.4 14.4C17.8 14 18 13.5 18 13C18 12.4 17.8 11.9 17.4 11.6L10.4 4.6C10.1 4.2 9.6 4 9 4M13.5 5.7L14.5 4.7L21.4 11.6C21.8 12 22 12.5 22 13S21.8 14.1 21.4 14.4L16 19.8L15 18.8L20.7 13L13.5 5.7Z',
  'markdown': 'M20.56 18H3.44C2.65 18 2 17.37 2 16.59V7.41C2 6.63 2.65 6 3.44 6H20.56C21.35 6 22 6.63 22 7.41V16.59C22 17.37 21.35 18 20.56 18M3.44 6.94C3.18 6.94 2.96 7.15 2.96 7.41V16.6C2.96 16.85 3.18 17.06 3.44 17.06H20.56C20.82 17.06 21.04 16.85 21.04 16.6V7.41C21.04 7.15 20.82 6.94 20.56 6.94H3.44M4.89 15.19V8.81H6.81L8.73 11.16L10.65 8.81H12.58V15.19H10.65V11.53L8.73 13.88L6.81 11.53V15.19H4.89M16.9 15.19L14 12.09H15.94V8.81H17.86V12.09H19.79L16.9 15.19',
  'template': 'M8,3A2,2 0 0,0 6,5V9A2,2 0 0,1 4,11H3V13H4A2,2 0 0,1 6,15V19A2,2 0 0,0 8,21H10V19H8V14A2,2 0 0,0 6,12A2,2 0 0,0 8,10V5H10V3M16,3A2,2 0 0,1 18,5V9A2,2 0 0,0 20,11H21V13H20A2,2 0 0,0 18,15V19A2,2 0 0,1 16,21H14V19H16V14A2,2 0 0,1 18,12A2,2 0 0,1 16,10V5H14V3H16Z',
};

// Sizes to edit at, in logical pixels. This kiosk asks the kiosk for its own.
// The sizes the picture can be drawn at: this kiosk's own, the ten
// devices Kiosk Satellite runs on most (from its analytics, December 2026,
// every model of a device counted together, in logical pixels as the
// dashboard lays out), a phone, and one of your own.
const DEVICES = [
  ['echo-show-5', 'Echo Show 5', 787, 393],
  ['echo-show-8', 'Echo Show 8', 961, 600],
  ['fire-hd-10', 'Fire HD 10', 1280, 800],
  ['portal', 'Portal', 1280, 800],
  ['portal-go', 'Portal Go', 1280, 800],
  ['fire-hd-8', 'Fire HD 8', 961, 600],
  ['galaxy-tab-a11-plus', 'Galaxy Tab A11+', 1280, 800],
  ['galaxy-tab-a9-plus', 'Galaxy Tab A9+', 1280, 800],
  ['galaxy-tab-a8', 'Galaxy Tab A8', 1280, 800],
  ['portal-plus', 'Portal+', 1920, 1080],
  ['lenovo-starview', 'Lenovo StarView', 787, 492],
];
// Each with its name and its logical size: the Viewport button shows the
// name alone and its list the size beside it.
const SIZES = [
  ['kiosk', () => t('voiceThisKiosk'), null],
  ...DEVICES.map(([k, name, w, h]) => [k, () => name, [w, h]]),
  ['phone', () => t('nativeDashboardsScreenMobile'), [390, 844]],
  ['custom', () => t('calendarColorCustom'), 'custom'],
];

// The narrowest a column with a width of its own may be, as on the kiosk.
const MIN_COLUMN = 240;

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

// A dropdown with its name before it, such as Viewport: This kiosk.
// Opens a menu under the button [b] on a click, filled by [fill], and
// closes it on a pick, a click anywhere else or Escape. The menu lines up
// with the button's left edge, or with its right one when [right], and
// scrolls where the window is too short for it.
function attachMenu(b, fill, { right = false, width = 220 } = {}) {
  b.setAttribute('aria-haspopup', 'menu');
  let menu = null;
  const shut = () => {
    menu?.remove();
    menu = null;
    b.setAttribute('aria-expanded', 'false');
    document.removeEventListener('click', away, true);
    document.removeEventListener('keydown', esc, true);
  };
  const away = (e) => { if (menu && !menu.contains(e.target) && !b.contains(e.target)) shut(); };
  const esc = (e) => { if (e.key === 'Escape') { e.stopPropagation(); shut(); } };
  b.addEventListener('click', (e) => {
    e.stopPropagation();
    if (menu) { shut(); return; }
    menu = el('div', 'nd-menu nde-menu');
    menu.setAttribute('role', 'menu');
    fill(menu, shut);
    const r = b.getBoundingClientRect();
    const left = right ? r.right - width : r.left;
    menu.style.position = 'fixed';
    menu.style.width = `${width}px`;
    menu.style.top = `${r.bottom + 6}px`;
    menu.style.left = `${Math.max(8, Math.min(left, window.innerWidth - width - 8))}px`;
    menu.style.maxHeight = `${Math.max(132, window.innerHeight - r.bottom - 14)}px`;
    document.body.appendChild(menu);
    b.setAttribute('aria-expanded', 'true');
    document.addEventListener('click', away, true);
    document.addEventListener('keydown', esc, true);
  });
}

// A button that opens a menu of [icon, label, action] items under it.
function menuButton(path, label, items) {
  const b = el('button', 'btn-text nde-text-btn nde-menu-btn');
  b.type = 'button';
  b.append(icon(path), el('span', null, label), icon(ICONS.chevron));
  attachMenu(b, (menu, shut) => {
    items.forEach(([p, text, action]) => {
      const item = el('button', 'nd-menu-item nde-menu-item');
      item.type = 'button';
      item.setAttribute('role', 'menuitem');
      item.append(icon(p), el('span', null, text));
      item.addEventListener('click', (ev) => { ev.stopPropagation(); shut(); action(); });
      menu.appendChild(item);
    });
  }, { right: true });
  return b;
}

// A button that opens a list of [value, name, detail] choices under it,
// the picked one checked and a choice's detail, such as a screen's size,
// at its end. With [text] the button reads its icon and that text, else
// its icon alone with [label] and the pick as its tooltip.
function pickButton({ path, label, text, said, choices, value, onPick, width = 220 }) {
  const b = el('button', text == null ? 'icon-btn nde-icon-btn' : 'nde-chip');
  b.type = 'button';
  const name = `${label}: ${said ?? text}`;
  b.title = name;
  b.setAttribute('aria-label', name);
  b.appendChild(icon(path));
  if (text != null) b.append(el('span', null, text), icon(ICONS.chevron));
  attachMenu(b, (menu, shut) => {
    choices.forEach(([v, choice, detail]) => {
      const item = el('button', 'nd-menu-item nde-menu-item nde-pick' + (v === value ? ' picked' : ''));
      item.type = 'button';
      item.setAttribute('role', 'menuitemradio');
      item.setAttribute('aria-checked', v === value ? 'true' : 'false');
      item.append(icon(ICONS.check), el('span', null, choice));
      if (detail) item.appendChild(el('span', 'nde-pick-detail', detail));
      item.addEventListener('click', (ev) => { ev.stopPropagation(); shut(); onPick(v); });
      menu.appendChild(item);
    });
  }, { width });
  return b;
}


function select(options, value, onChange, label) {
  const s = el('select', 'field nde-select');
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

// The cards of the dashboard's dock i are addressed as section -10 - i.
const dockOf = (section) => (section <= -10 ? -10 - section : null);

const sameAt = (a, b) => a && b && a.view === b.view && a.section === b.section && a.card === b.card;

// The card of [doc] at [at], or undefined.
function cardAt(doc, at) {
  const dock = dockOf(at.section);
  if (dock != null) return doc?.docks?.[dock]?.cards?.[at.card];
  const view = doc?.views?.[at.view];
  if (at.section < 0) return view?.[at.section === -1 ? 'header' : 'footer']?.cards?.[at.card];
  return view?.sections?.[at.section]?.cards?.[at.card];
}

// One of the docks that do not fit, as the kiosk's list behind More
// names them, or null when dismissed.
function pickFolded(folded) {
  const EDGES = {
    left: 'nativeDashboardsMarginLeft',
    right: 'nativeDashboardsMarginRight',
    top: 'nativeDashboardsMarginTop',
    bottom: 'nativeDashboardsMarginBottom',
  };
  return new Promise((resolve) => {
    const shell = modalShell({ title: t('nativeDashboardsFoldedDocks'), width: 380, onDismiss: () => done(null) });
    const done = (v) => { shell.close(); resolve(v); };
    for (const f of folded) {
      const b = el('button', 'btn-ghost nde-folded', `${t('nativeDashboardsDock')} ${f.dock + 1} · ${t(EDGES[f.edge] || EDGES.left)}`);
      b.type = 'button';
      b.addEventListener('click', () => done(f.dock));
      shell.body.appendChild(b);
    }
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    shell.foot.appendChild(cancel);
  });
}

// A width and height, or null when cancelled.
function askSize(w, h) {
  return new Promise((resolve) => {
    const shell = modalShell({ title: t('calendarColorCustom'), width: 400, onDismiss: () => done(null) });
    const field = (label, value) => {
      const wrap = el('label', 'nde-field');
      wrap.appendChild(el('span', null, label));
      const input = el('input', 'field');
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
    // Sizes are logical, which a screen's pixel count is not: the kiosk's
    // own size in both, so a Smart Clock's 800 × 480 reads as 533 × 320.
    const note = el('p', 'nde-size-note', t('nativeDashboardsSizeHint'));
    shell.body.appendChild(note);
    cmd('getDeviceDetails').then((r) => {
      const sc = r?.data?.screen;
      if (!(sc?.width > 0 && sc?.height > 0 && sc?.density > 0)) return;
      note.textContent += ` ${t('nativeDashboardsSizeThisKiosk', {
        size: `${Math.round(sc.width / sc.density)} × ${Math.round(sc.height / sc.density)}`,
        pixels: `${sc.width} × ${sc.height} px @${+sc.density.toFixed(2)}x`,
      })}`;
    }).catch(() => {});
    const done = (v) => { shell.close(); resolve(v); };
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    const save = el('button', 'btn-primary', t('commonSave'));
    save.type = 'button';
    save.addEventListener('click', () => {
      const a = Number(width.value), b = Number(height.value);
      done(a >= 240 && b >= 240 ? [a, b] : null);
    });
    shell.foot.append(cancel, save);
    setTimeout(() => width.focus(), 0);
  });
}

/// The Add card picker, in the frame and look of the entity and dashboard
/// pickers: a search, chips for each kind of card and a tile for each
/// type. The type, or null when dismissed.
// [inside] is the type of the card a new card goes into: the picker then
// leaves out what may not go inside it, as the kiosk's fitsInside does.
const HOLDERS = ['vertical-stack', 'horizontal-stack', 'grid', 'popup', 'swipe', 'tabs'];
function fitsInside(holder, type) {
  if (holder === 'vertical-stack' || holder === 'horizontal-stack' || holder === 'grid') return !HOLDERS.includes(type);
  return type !== 'popup';
}
export async function pickCardType({ inside = null } = {}) {
  // The cards the kiosk's plugins bring join their kinds, after the app's.
  const r = await cmd('dashboardPluginCards').catch(() => null);
  const plugin = r?.ok && Array.isArray(r.data) ? r.data : [];
  const glyphs = await iconPaths(plugin.map((c) => c.icon || 'mdi:puzzle-outline'));
  const own = new Map(plugin.map((c, i) => [c.type, { ...c, path: glyphs[i] }]));
  return new Promise((resolve) => {
    const shell = modalShell({ title: '', width: 760, onDismiss: () => done(null) });
    shell.card.classList.add('dash-picker-card');
    shell.head.remove();
    shell.body.classList.remove('edge-fade');
    shell.back.classList.add('dash-picker-back');
    const done = (v) => { shell.close(); resolve(v); };
    const st = { query: '', group: null };
    const root = el('div', 'dp cp');
    const head = el('div', 'dp-head');
    const bar = el('div', 'dp-bar');
    const heading = el('div', 'dp-heading');
    heading.appendChild(el('div', 'dp-name modal-title', t('nativeDashboardsAddCard')));
    bar.appendChild(heading);
    const search = el('input', 'dp-search');
    search.type = 'search';
    search.autocomplete = 'off';
    search.placeholder = t('nativeDashboardsSearchCards');
    search.addEventListener('input', () => { st.query = search.value.trim().toLowerCase(); paint(); });
    head.append(bar, search);
    const chips = el('div', 'ep-chips');
    const grid = el('div', 'cp-grid');
    root.append(head, chips, grid);
    shell.body.appendChild(root);
    const cancel = el('button', 'btn-text', t('commonCancel'));
    cancel.type = 'button';
    cancel.addEventListener('click', () => done(null));
    shell.foot.appendChild(cancel);
    function paint() {
      chips.replaceChildren(...[[null, haText('All')], ...CARD_GROUPS.map(([k, id]) => [k, t(id)])].map(([k, label]) => {
        const c = el('button', 'ep-chip' + (st.group === k ? ' active' : ''), label);
        c.type = 'button';
        c.addEventListener('click', () => { st.group = k; paint(); });
        return c;
      }));
      const tiles = [];
      for (const [group, , types] of CARD_GROUPS) {
        if (st.group && st.group !== group) continue;
        for (const type of [...types, ...plugin.filter((c) => c.group === group).map((c) => c.type)]) {
          if (inside && !fitsInside(inside, type)) continue;
          const mine = own.get(type);
          const [nameId, hintId] = CARD_TEXT[type] || [];
          const name = mine ? mine.name : t(nameId), hint = mine ? mine.description || '' : t(hintId);
          if (st.query && !name.toLowerCase().includes(st.query) && !hint.toLowerCase().includes(st.query)) continue;
          const b = el('button', 'dp-tile cp-tile');
          b.type = 'button';
          const square = el('span', 'cp-square');
          const glyph = mine ? mine.path : CARD_ICONS[type];
          if (glyph) square.appendChild(icon(glyph));
          const text = el('span', 'dp-text');
          text.append(el('span', 'dp-title', name), el('span', 'cp-hint', hint));
          b.append(square, text);
          b.addEventListener('click', () => done(type));
          tiles.push(b);
        }
      }
      grid.replaceChildren(...tiles);
    }
    paint();
    setTimeout(() => search.focus(), 0);
  });
}

/// Opens the editor over the page for the dashboard [d] ({id, title}).
// A native dashboard command's error in the app's language: the fleet's
// own (fleet_<code>: ...) named, anything else as it came. [leader] is the
// fleet leader's name.
export function dashboardError(error, leader) {
  const e = String(error || 'error');
  if (e.startsWith('fleet_unreachable')) return t('nativeDashboardsFleetUnreachable', { leader: leader || '' });
  if (e.startsWith('fleet_changed')) return t('nativeDashboardsFleetChanged');
  if (e.startsWith('fleet_refused')) return t('nativeDashboardsFleetRefused', { leader: leader || '' });
  if (e.startsWith('kiosk_editing')) return t('nativeDashboardsKioskEditing', { name: e.replace(/^kiosk_editing: ?/, '') });
  return e.replace(/^fleet_[a-z]+: /, '');
}

const fleetChanged = (r) => String(r?.error || '').startsWith('fleet_changed');
// Changed elsewhere, on this kiosk or another of the fleet: the editor takes
// the kiosk's copy and draws it.
const changedElsewhere = (r) => String(r?.error || '').startsWith('stale rev') || fleetChanged(r);

export async function openDashboardEditor(d, { onClose } = {}) {
  const say = (r) => showToast({ title: dashboardError(r?.error, d.leader), kind: 'error' });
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
    panel: null,
    drawTimer: null,
    lastSetting: null,
    start: null,
    // Every revision this page saved or opened at, and whether the
    // dashboard changed elsewhere during this edit session.
    mine: new Set(),
    foreign: false,
  };

  const root = el('div', 'nde');
  root.setAttribute('role', 'dialog');
  root.setAttribute('aria-label', d.title);
  const bar = el('div', 'nde-bar');
  const body = el('div', 'nde-body');
  const stage = el('div', 'nde-stage');
  const img = el('img', 'nde-img');
  img.alt = d.title;
  img.draggable = false;
  const layer = el('div', 'nde-layer');
  stage.append(img, layer);
  // Hidden until the first picture arrives, so no broken image or empty
  // frame shows.
  stage.classList.add('waiting');
  const status = el('div', 'nde-status');
  body.append(stage, status);
  const main = el('div', 'nde-main');
  const side = el('div', 'nde-side');
  main.append(body, side);
  root.append(bar, main);
  document.body.appendChild(root);
  document.body.classList.add('nde-open');

  // Saves on their way to the kiosk.
  const saving = new Set();
  const track = (promise) => {
    saving.add(promise);
    promise.finally(() => saving.delete(promise));
    return promise;
  };
  // Closing a tab or reloading while a save is on its way asks first.
  const onUnload = (e) => {
    if (!saving.size) return;
    e.preventDefault();
    e.returnValue = '';
  };
  window.addEventListener('beforeunload', onUnload);

  // The editor takes a place in the browser's history, so Back closes it
  // instead of changing the page behind it.
  const marker = `nde-${Date.now()}`;
  history.pushState({ nde: marker }, '', location.href);
  const onPop = () => close({ fromHistory: true });
  window.addEventListener('popstate', onPop);

  let closing = false;
  async function close({ fromHistory = false } = {}) {
    if (closing) return;
    // Code typed and not saved is asked about first. Back had already
    // left the editor's place in the history, so staying takes it again.
    if (s.panel?.code && !(await s.panel.leave())) {
      if (fromHistory) history.pushState({ nde: marker }, '', location.href);
      return;
    }
    if (closing) return;
    closing = true;
    window.removeEventListener('popstate', onPop);
    // What is still being typed or saved reaches the kiosk first.
    await s.panel?.flush?.();
    await Promise.allSettled([...saving]);
    window.removeEventListener('beforeunload', onUnload);
    if (!fromHistory && history.state?.nde === marker) history.back();
    root.remove();
    document.body.classList.remove('nde-open');
    window.removeEventListener('keydown', onKey);
    window.removeEventListener('pointerup', released);
    window.removeEventListener('pointercancel', released);
    stopFollow?.();
    resize.disconnect();
    onClose?.();
  }
  // No key removes a card: a field the panel draws again loses its focus to
  // the page, and a Backspace typed into it would take the card away.
  const typing = (target) => target instanceof HTMLInputElement
    || target instanceof HTMLSelectElement
    || target instanceof HTMLTextAreaElement
    || target?.isContentEditable;
  const onKey = (e) => {
    if (document.querySelector('.modal-back')) return;
    if (typing(e.target)) return;
    if (e.key === 'Escape') { if (s.selected) { s.selected = null; paintLayer(); } else close(); }
    if (s.panel?.code) return;
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'z') { e.preventDefault(); e.shiftKey ? redo() : undo(); }
  };
  window.addEventListener('keydown', onKey);

  const viewIndex = () => {
    const views = s.doc?.views || [];
    const i = views.findIndex((v) => (v.path ?? '') === s.view);
    return i < 0 ? 0 : i;
  };

  // The logical size the dashboard was made on, when it says.
  const createdSize = () => {
    const c = s.doc?.created_size;
    return c && c.width > 0 && c.height > 0 ? [Math.round(c.width), Math.round(c.height)] : null;
  };
  // The sizes the menu offers: the one it was made on first, when known.
  const sizes = () => {
    const made = createdSize();
    return made ? [['created', () => t('nativeDashboardsCreatedOn'), made], ...SIZES] : SIZES;
  };
  const sized = (size) => `${size[0]} × ${size[1]}`;

  // The size asked of the kiosk, or null for its own.
  const sizeAsked = () => {
    if (s.size === 'kiosk') return null;
    if (s.size === 'created') return createdSize();
    if (s.size === 'custom') return s.custom;
    return SIZES.find(([k]) => k === s.size)?.[2] || null;
  };

  function paintBar() {
    const views = (s.preview?.views || []).map((v) => [v.path, v.title]);
    const closeBtn = iconButton(ICONS.close, t('commonClose'), () => close());
    const title = el('div', 'nde-title', d.title);
    // The views, then Add view under a rule.
    const ADD_VIEW = '\u0000add';
    const viewSel = select([...views, ['\u0000rule', '──────────'], [ADD_VIEW, `+ ${t('compassAddView')}`]],
      s.view || '', (v) => {
        if (v === ADD_VIEW) { viewSel.value = s.view || ''; newView(); return; }
        s.view = v; s.selected = null;
        // The view's settings follow to the new view. A card's or a
        // section's belong to the view left behind and close. A dock's
        // and the dashboard's stay, as they are the same on every view.
        if (s.panel?.kind === 'view') openPanel({ kind: 'view' });
        else if (s.panel && s.panel.kind !== 'dock' && s.panel.kind !== 'dashboard') closePanel();
        render();
      }, t('libraryView'));
    [...viewSel.options].find((o) => o.value === '\u0000rule').disabled = true;
    const viewSettings = iconButton(ICONS.tune, t('nativeDashboardsViewSettings'), () => openPanel({ kind: 'view' }));
    // The dashboard's own settings, right after its name.
    const dashboardSettings = iconButton(ICONS.cog, t('nativeDashboardsDashboardSettings'),
      () => openPanel({ kind: 'dashboard' }));
    // The size the picture is drawn at: the button names it and the list
    // has each size beside its name. The size it was made on and a custom
    // one have no name of their own, so the button reads their size.
    const sizeNow = sizes().find(([k]) => k === s.size);
    const sizeBtn = pickButton({
      path: ICONS.devices,
      label: t('nativeDashboardsViewport'),
      text: s.size === 'custom' ? sized(s.custom)
        : s.size === 'created' && createdSize() ? sized(createdSize())
          : sizeNow?.[1]() ?? t('voiceThisKiosk'),
      choices: sizes().map(([k, name, size]) => [k, name(),
        Array.isArray(size) ? sized(size) : k === 'custom' && s.size === 'custom' ? sized(s.custom) : '']),
      value: s.size,
      width: 300,
      onPick: async (v) => {
        if (v === 'custom') {
          const picked = await askSize(...s.custom);
          if (!picked) return;
          s.custom = picked;
        }
        s.size = v;
        render();
      },
    });
    // Light or dark, or as the kiosk is: the icon says which.
    const themes = [
      ['', t('haThemeAuto'), ICONS.themeAuto],
      ['light', t('deviceThemeLight'), ICONS.themeLight],
      ['dark', t('deviceThemeDark'), ICONS.themeDark],
    ];
    const themeNow = themes.find(([k]) => k === (s.dark || '')) || themes[0];
    const themeBtn = pickButton({
      path: themeNow[2],
      label: t('settingsMenuTheme'),
      said: themeNow[1],
      choices: themes.map(([k, name]) => [k, name]),
      value: themeNow[0],
      // The ready-made gradients of an open panel follow the theme too.
      onPick: (v) => { s.dark = v; render(); if (!s.panel?.code) s.panel?.refresh?.(); },
    });
    // While code is open the picture is only looked at: an edit under it
    // would leave the code about a dashboard that has moved on.
    const coding = !!s.panel?.code;
    viewSel.disabled = coding && s.panel.kind !== 'dashboard';
    viewSettings.disabled = coding;
    dashboardSettings.disabled = coding;
    const undoBtn = iconButton(ICONS.undo, t('gestureUndo'), undo);
    undoBtn.disabled = coding || !s.undo.length;
    const redoBtn = iconButton(ICONS.redo, t('nativeDashboardsRedo'), redo);
    redoBtn.disabled = coding || !s.redo.length;
    // Every Add in one menu.
    const addBtn = menuButton(ICONS.plus, t('commonAdd'), [
      [ICONS.addCard, t('nativeDashboardsAddCard'), () => addCard()],
      [ICONS.addSection, t('nativeDashboardsAddSection'), addSection],
      [ICONS.dock, t('nativeDashboardsAddDock'), newDock],
    ]);
    // Every change is saved as it is made: Discard changes puts the
    // dashboard back as it was when the editor opened.
    addBtn.disabled = coding;
    const discardBtn = el('button', 'btn-text nde-discard', t('nativeDashboardsDiscard'));
    discardBtn.type = 'button';
    discardBtn.disabled = coding || !s.start || (!s.foreign && JSON.stringify(s.doc) === JSON.stringify(s.start));
    discardBtn.addEventListener('click', () => discard());
    const done = el('button', 'btn-primary nde-done', t('dashboardPickerDone'));
    done.type = 'button';
    done.addEventListener('click', () => close());
    const left = el('div', 'nde-bar-group');
    left.append(closeBtn, title, dashboardSettings, el('span', 'nde-rule'), viewSel, viewSettings,
      el('span', 'nde-rule'), sizeBtn, themeBtn, el('span', 'nde-spinner'));
    const right = el('div', 'nde-bar-group');
    right.append(undoBtn, redoBtn, el('span', 'nde-rule'), addBtn, el('span', 'nde-rule'), discardBtn, done);
    bar.replaceChildren(left, right);
  }

  // Sizes the picture to the room the page has, at most its real size.
  const fit = () => {
    const p = s.preview;
    if (!p) return 1;
    const room = body.clientWidth - 48;
    // At the kiosk's UI scale the picture is laid out smaller and drawn
    // larger: the frame is the screen's size, and every place in it too.
    const ui = p.uiScale || 1;
    const scale = Math.min(1, room / (p.width * ui)) * ui;
    stage.style.width = `${p.width * scale}px`;
    stage.style.height = `${p.height * scale}px`;
    return scale;
  };
  const resize = new ResizeObserver(() => paintLayer());
  resize.observe(body);

  const place = (node, r, k) => {
    node.style.left = `${r.x * k}px`;
    node.style.top = `${r.y * k}px`;
    node.style.width = `${r.w * k}px`;
    node.style.height = `${r.h * k}px`;
  };

  // The clicks, picks, toolbars and drags over the picture.
  function paintLayer() {
    const p = s.preview;
    if (!p) { layer.replaceChildren(); return; }
    const k = fit();
    const v = viewIndex();
    const parts = [];
    // With code open the picture takes no clicks, and the card the code
    // is about keeps its ring while the picture is the stored one.
    if (s.panel?.code) {
      const at = s.panel.kind === 'card' && !p.draft ? s.panel.at : null;
      const c = at && (p.cards || []).find((o) => sameAt({ view: o.view, section: o.section, card: o.card }, at));
      if (c) { const ring = el('div', 'nde-ring'); place(ring, c, k); parts.push(ring); }
      layer.replaceChildren(...parts);
      return;
    }
    for (const slot of p.addCard || []) {
      const b = el('button', 'nde-slot');
      b.type = 'button';
      b.setAttribute('aria-label', t('nativeDashboardsAddCard'));
      place(b, slot, k);
      b.addEventListener('click', (e) => { e.stopPropagation(); addCard(slot.section); });
      parts.push(b);
    }
    for (const slot of p.addSection || []) {
      const b = el('button', 'nde-slot');
      b.type = 'button';
      b.setAttribute('aria-label', t('nativeDashboardsAddSection'));
      place(b, slot, k);
      b.addEventListener('click', (e) => {
        e.stopPropagation();
        edit('section.addTo', { view: v, column: slot.column, columns: p.sectionColumns, count: p.columnCount });
      });
      parts.push(b);
    }
    for (const sec of p.sections || []) {
      const picked = s.selected?.kind === 'section' && s.selected.section === sec.section;
      if (picked) {
        const ring = el('div', 'nde-ring');
        place(ring, sec, k);
        parts.push(ring);
      }
      // The tab: its left half drags the section, its right half picks it.
      const handle = el('div', 'nde-handle');
      handle.title = t('pluginDragToReorder');
      place(handle, { x: sec.tab.x, y: sec.tab.y, w: sec.tab.w / 2, h: sec.tab.h }, k);
      handle.addEventListener('pointerdown', (e) => dragSection(e, sec, k));
      const pick = el('button', 'nde-tab-edit');
      pick.type = 'button';
      pick.title = t('nativeDashboardsSectionSettings');
      place(pick, { x: sec.tab.x + sec.tab.w / 2, y: sec.tab.y, w: sec.tab.w / 2, h: sec.tab.h }, k);
      pick.addEventListener('click', (e) => {
        e.stopPropagation();
        s.selected = { kind: 'section', view: v, section: sec.section };
        openPanel({ kind: 'section', view: v, section: sec.section });
        paintLayer();
      });
      parts.push(handle, pick);
    }
    for (const dk of p.docks || []) {
      if (s.selected?.kind === 'dock' && s.selected.dock === dk.dock) {
        const ring = el('div', 'nde-ring');
        place(ring, dk, k);
        parts.push(ring);
      }
      const b = el('button', 'nde-slot');
      b.type = 'button';
      b.setAttribute('aria-label', t('nativeDashboardsDockSettings'));
      b.title = t('nativeDashboardsDockSettings');
      place(b, dk.settings, k);
      b.addEventListener('click', (e) => {
        e.stopPropagation();
        s.selected = { kind: 'dock', dock: dk.dock };
        openPanel({ kind: 'dock', dock: dk.dock });
        paintLayer();
      });
      parts.push(b);
    }
    // The docks that do not fit, behind More on the last one.
    if (p.more && (p.folded || []).length) {
      const b = el('button', 'nde-slot');
      b.type = 'button';
      b.title = t('nativeDashboardsFoldedDocks');
      b.setAttribute('aria-label', t('nativeDashboardsFoldedDocks'));
      place(b, p.more, k);
      b.addEventListener('click', async (e) => {
        e.stopPropagation();
        const dock = await pickFolded(p.folded);
        if (dock == null) return;
        s.selected = { kind: 'dock', dock };
        openPanel({ kind: 'dock', dock });
        paintLayer();
      });
      parts.push(b);
    }
    for (const c of p.cards || []) {
      const box = el('div', 'nde-card');
      const at = { view: c.view, section: c.section, card: c.card };
      const picked = s.selected?.kind === 'card' && sameAt(s.selected.at, at);
      if (picked) box.classList.add('selected');
      place(box, c, k);
      box.addEventListener('pointerdown', (e) => dragCard(e, c, k));
      box.addEventListener('click', (e) => {
        e.stopPropagation();
        if (s.dragged) { s.dragged = false; return; }
        s.selected = { kind: 'card', at };
        // An open card panel follows the pick.
        if (s.panel?.kind === 'card') openPanel({ kind: 'card', at });
        paintLayer();
      });
      box.addEventListener('dblclick', (e) => {
        e.stopPropagation();
        openPanel({ kind: 'card', at });
      });
      parts.push(box);
      if (picked) parts.push(cardTools(c, k));
    }
    for (const g of p.gaps || []) {
      const grip = el('div', 'nde-gap');
      place(grip, g, k);
      grip.addEventListener('pointerdown', (e) => dragGap(e, g, k));
      parts.push(grip);
    }
    layer.replaceChildren(...parts);
    // After an edit, the part it landed on comes into sight.
    if (s.reveal) {
      s.reveal = false;
      layer.querySelector('.selected, .nde-ring')?.scrollIntoView({ block: 'center', behavior: 'smooth' });
    }
  }

  // Drags a section by its handle: a ghost follows the pointer, a bar
  // shows where it lands, and the drop places it there.
  function dragSection(e, sec, k) {
    e.preventDefault();
    e.stopPropagation();
    const p = s.preview;
    const v = viewIndex();
    const box = stage.getBoundingClientRect();
    const ghost = el('div', 'nde-ghost');
    place(ghost, sec, k);
    const mark = el('div', 'nde-mark');
    mark.hidden = true;
    layer.append(ghost, mark);
    const grabX = e.clientX - box.left - sec.x * k, grabY = e.clientY - box.top - sec.y * k;
    let drop = null;
    const move = (ev) => {
      const x = (ev.clientX - box.left) / k, y = (ev.clientY - box.top) / k;
      ghost.style.left = `${ev.clientX - box.left - grabX}px`;
      ghost.style.top = `${ev.clientY - box.top - grabY}px`;
      const column = (p.addSection || []).find((c) => x >= c.x && x <= c.x + c.w)?.column;
      if (column == null) { drop = null; mark.hidden = true; return; }
      const col = p.addSection.find((c) => c.column === column);
      const inColumn = p.sections.filter((o) => o.section !== sec.section && p.sectionColumns[o.section] === column);
      const before = inColumn.find((o) => o.y + o.h / 2 > y);
      drop = { column, before: before ? before.section : null };
      const lineY = before ? before.y - 12 : (inColumn.length ? inColumn[inColumn.length - 1].y + inColumn[inColumn.length - 1].h + 6 : col.y - 6);
      place(mark, { x: col.x, y: lineY, w: col.w, h: 4 }, k);
      mark.hidden = false;
    };
    const up = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
      ghost.remove();
      mark.remove();
      if (drop) {
        edit('section.place', {
          view: v, section: sec.section, column: drop.column, before: drop.before,
          columns: p.sectionColumns, count: p.columnCount,
        });
      }
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
  }

  // Drags a card once the pointer moves past a few pixels: a ghost
  // follows it, a bar shows where it lands (before a card, or at the end
  // of a section, the header or the footer), and the drop places it there.
  function dragCard(e, c, k) {
    if (e.button !== 0) return;
    e.preventDefault();
    const p = s.preview;
    const box = stage.getBoundingClientRect();
    const from = { view: c.view, section: c.section, card: c.card };
    const startX = e.clientX, startY = e.clientY;
    const grabX = startX - box.left - c.x * k, grabY = startY - box.top - c.y * k;
    const landings = [
      ...(p.header ? [{ ...p.header, section: -1 }] : []),
      ...(p.sections || []).map((o) => ({ ...o, section: o.section })),
      ...(p.footer ? [{ ...p.footer, section: -2 }] : []),
      ...(p.docks || []).map((o) => ({ ...o, dock: true })),
    ];
    let ghost = null, mark = null, drop = null;
    const move = (ev) => {
      if (!ghost) {
        if (Math.hypot(ev.clientX - startX, ev.clientY - startY) < 6) return;
        ghost = el('div', 'nde-ghost nde-card-ghost');
        place(ghost, c, k);
        mark = el('div', 'nde-mark');
        mark.hidden = true;
        layer.append(ghost, mark);
      }
      const x = (ev.clientX - box.left) / k, y = (ev.clientY - box.top) / k;
      ghost.style.left = `${ev.clientX - box.left - grabX}px`;
      ghost.style.top = `${ev.clientY - box.top - grabY}px`;
      const into = landings.findLast((l) => x >= l.x && x <= l.x + l.w && y >= l.y && y <= l.y + l.h);
      if (!into) { drop = null; mark.hidden = true; return; }
      const cards = (p.cards || [])
        .filter((o) => o.section === into.section && !sameAt(o, from))
        .sort((a, b) => a.card - b.card);
      // Along a dock, before the first card the pointer is ahead of.
      const before = into.dock
        ? cards.find((o) => (into.vertical ? y < o.y + o.h / 2 : x < o.x + o.w / 2))
        : cards.find((o) => y < o.y || (y <= o.y + o.h && x < o.x + o.w / 2));
      drop = { section: into.section, before: before ? before.card : null };
      const slot = (p.addCard || []).find((a) => a.section === into.section);
      if (into.dock && into.vertical) {
        const r = before || slot;
        place(mark, { x: r.x, y: r.y - 6, w: r.w, h: 4 }, k);
      } else if (into.dock) {
        const r = before || slot;
        place(mark, { x: r.x - 6, y: r.y, w: 4, h: r.h }, k);
      } else if (before) {
        place(mark, { x: before.x - 8, y: before.y, w: 4, h: before.h }, k);
      } else {
        // At the end: over the section's Add card slot, or under its last
        // card.
        const last = cards[cards.length - 1];
        const r = slot || (last && { x: into.x, y: last.y + last.h + 4, w: into.w });
        place(mark, { x: r.x, y: r.y - 6, w: r.w, h: 4 }, k);
      }
      mark.hidden = false;
    };
    const up = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
      if (!ghost) return;
      ghost.remove();
      mark.remove();
      // The click that follows the drop does not pick the card.
      s.dragged = true;
      setTimeout(() => { s.dragged = false; }, 0);
      if (!drop) return;
      const same = drop.section === from.section
        && (drop.before === from.card || drop.before === from.card + 1
          || (drop.before == null && !(p.cards || []).some((o) => o.section === from.section && o.card > from.card)));
      if (!same) edit('card.place', { at: from, section: drop.section, before: drop.before });
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
  }

  // Drags the gap after a column to share the width between it and the
  // next, no column narrower than the kiosk allows.
  function dragGap(e, g, k) {
    e.preventDefault();
    e.stopPropagation();
    const p = s.preview;
    const v = viewIndex();
    const startX = e.clientX;
    const line = el('div', 'nde-gap-line');
    place(line, g, k);
    layer.appendChild(line);
    const shares = [...p.shares];
    const min = MIN_COLUMN / p.usable;
    let next = shares;
    const move = (ev) => {
      const dx = (ev.clientX - startX) / k / p.usable;
      const a = shares[g.column], b = shares[g.column + 1];
      const d = Math.max(min - a, Math.min(b - min, dx));
      next = [...shares];
      next[g.column] = a + d;
      next[g.column + 1] = b - d;
      line.style.left = `${(g.x + d * p.usable) * k}px`;
    };
    const up = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
      line.remove();
      if (next !== shares) {
        edit('view.columns', { view: v, widths: next.map((x) => Math.round(x * 1000) / 10) });
      }
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
  }

  function toolbar(r, k, buttons) {
    const tools = el('div', 'nde-tools');
    tools.append(...buttons);
    tools.addEventListener('click', (e) => e.stopPropagation());
    // Over the part's top right corner, kept inside the picture.
    const width = buttons.length * 40 + 8;
    const left = Math.max(0, Math.min(r.x * k + r.w * k - width - 8, stage.clientWidth - width));
    tools.style.left = `${left}px`;
    tools.style.top = `${Math.max(0, r.y * k - 22)}px`;
    return tools;
  }

  function cardTools(c, k) {
    const at = { view: c.view, section: c.section, card: c.card };
    return toolbar(c, k, [
      iconButton(ICONS.edit, t('nativeDashboardsCardSettings'), () => openPanel({ kind: 'card', at })),
      iconButton(ICONS.up, t('nativeDashboardsMoveToPrevious'), () => edit('card.move', { at, by: -1 })),
      iconButton(ICONS.down, t('nativeDashboardsMoveToNext'), () => edit('card.move', { at, by: 1 })),
      iconButton(ICONS.copy, t('fleetDuplicate'), () => edit('card.duplicate', { at })),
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
    if (sel.kind === 'dock') {
      const yes = await messageBox({
        title: t('nativeDashboardsRemoveDockTitle'),
        message: t('nativeDashboardsRemoveDockMessage'),
        buttons: [t('commonCancel'), t('commonRemove')],
        buttonText: (x) => x,
      });
      if (yes !== t('commonRemove')) return;
      closePanel();
      await edit('dock.remove', { dock: sel.dock });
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

  // A card at the end of [section], or of the picked card's or section's.
  async function addCard(section) {
    const type = await pickCardType();
    if (!type) return;
    const sel = s.selected;
    // As on the kiosk: the slot's section, the picked one, or the last.
    const count = s.doc?.views?.[viewIndex()]?.sections?.length || 0;
    const target = section ?? (sel?.kind === 'card' ? sel.at.section
      : sel?.kind === 'section' ? sel.section : count ? count - 1 : null);
    await edit('card.add', { view: viewIndex(), section: target, type });
  }

  // An empty section at the end of the view, with its Add card slot.
  const addSection = () => edit('section.add', { view: viewIndex() });

  // One edit, saved and drawn on the kiosk in one trip.
  async function edit(op, args, { withPreview = true } = {}) {
    if (s.busy) return null;
    s.busy = true;
    // A setting on its way back has the revision this edit is made on.
    await Promise.allSettled([...saving]);
    const before = s.doc;
    const ticket = withPreview ? ++s.asked : s.asked;
    if (withPreview) {
      status.textContent = '';
      root.classList.add('loading');
    }
    try {
      const r = await track(cmd('dashboardEdit', {
        id: s.id,
        rev: s.rev,
        op,
        ...args,
        ...(withPreview ? { preview: pictureParams() } : {}),
      }));
      if (!r?.ok) {
        if (withPreview && ticket === s.asked) root.classList.remove('loading');
        // Changed elsewhere: take the kiosk's copy and draw it.
        if (changedElsewhere(r)) { if (fleetChanged(r)) say(r); await load(); return null; }
        say(r);
        return null;
      }
      s.undo.push(before);
      s.redo = [];
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.mine.add(s.rev);
      s.reveal = true;
      if (r.data.at) s.selected = { kind: 'card', at: r.data.at };
      else if (r.data.dock != null) s.selected = { kind: 'dock', dock: r.data.dock };
      else if (r.data.section != null) s.selected = { kind: 'section', view: viewIndex(), section: r.data.section };
      else s.selected = null;
      afterEdit();
      if (withPreview) {
        if (r.data.preview) {
          if (ticket === s.asked) root.classList.remove('loading');
          await showPicture(r.data.preview, ticket);
        } else if (!r.data.previewSuperseded) {
          await render();
        } else if (ticket === s.asked) {
          root.classList.remove('loading');
          paintBar();
        }
      } else {
        paintBar();
      }
      return r.data;
    } finally {
      s.busy = false;
    }
  }

  async function swap(from, to) {
    if (s.busy) return;
    s.busy = true;
    await Promise.allSettled([...saving]);
    const doc = from.pop();
    if (!doc) { s.busy = false; return; }
    const ticket = ++s.asked;
    status.textContent = '';
    root.classList.add('loading');
    try {
      const r = await cmd('dashboardEdit', { id: s.id, rev: s.rev, op: 'doc', doc, preview: pictureParams() });
      if (!r?.ok) {
        if (ticket === s.asked) root.classList.remove('loading');
        from.push(doc);
        say(r);
        return;
      }
      to.push(s.doc);
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.mine.add(s.rev);
      s.selected = null;
      afterEdit();
      if (r.data.preview) {
        if (ticket === s.asked) root.classList.remove('loading');
        await showPicture(r.data.preview, ticket);
      } else if (!r.data.previewSuperseded) {
        await render();
      } else if (ticket === s.asked) {
        root.classList.remove('loading');
        paintBar();
      }
    } finally {
      s.busy = false;
    }
  }
  const undo = () => swap(s.undo, s.redo);
  const redo = () => swap(s.redo, s.undo);

  // Asks first, then saves the dashboard as it was when the editor opened
  // and closes the editor.
  async function discard() {
    const refuse = () => showToast({ title: t('nativeDashboardsDiscardChangedElsewhere'), kind: 'error' });
    if (s.foreign) { refuse(); return; }
    const yes = await messageBox({
      title: t('nativeDashboardsDiscardTitle'),
      message: t('nativeDashboardsDiscardRevertMessage'),
      buttons: [t('commonCancel'), t('nativeDashboardsDiscard')],
      buttonText: (x) => x,
    });
    if (yes !== t('nativeDashboardsDiscard') || !s.start) return;
    // A name still being typed is saved first, so nothing lands after.
    await s.panel?.flush?.();
    await Promise.allSettled([...saving]);
    if (s.busy) return;
    s.busy = true;
    try {
      const r = await track(cmd('dashboardEdit', { id: s.id, rev: s.rev, op: 'doc', doc: s.start }));
      if (!r?.ok) {
        // Changed elsewhere since the last change made here: the kiosk
        // refuses the old copy, and this page takes the new one.
        if (changedElsewhere(r)) { await load(); refuse(); return; }
        say(r);
        return;
      }
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.undo = [];
      s.redo = [];
    } finally {
      s.busy = false;
    }
    close();
  }

  // The part a panel is about, as the kiosk's commands name it.
  function target(p) {
    if (p.kind === 'card') {
      return {
        target: 'card', at: p.at,
        ...(p.child != null ? { child: p.child } : {}),
        ...(p.badge != null ? { badge: p.badge } : {}),
      };
    }
    if (p.kind === 'section') return { target: 'section', view: p.view, section: p.section };
    if (p.kind === 'dashboard') return { target: 'dashboard' };
    const size = sizeAsked();
    if (p.kind === 'dock') return { target: 'dock', dock: p.dock, ...(size ? { width: size[0], height: size[1] } : {}) };
    return { target: 'view', view: viewIndex(), ...(size ? { width: size[0], height: size[1] } : {}) };
  }

  // The group of a card's settings that lists the rows which open settings
  // of their own: a Badges card's entities, an Energy flow card's devices.
  function rowsGroup(p) {
    const view = s.doc?.views?.[p.at?.view];
    const dock = dockOf(p.at?.section);
    let card = dock != null
      ? (s.doc?.docks || [])[dock]?.cards?.[p.at.card]
      : p.at?.section < 0
        ? view?.[p.at.section === -1 ? 'header' : 'footer']?.cards?.[p.at.card]
        : view?.sections?.[p.at?.section]?.cards?.[p.at?.card];
    for (const i of [].concat(p.child ?? [])) card = card?.cards?.[i];
    return card?.type === 'energy-flow' ? 'devices' : 'entities';
  }

  // Opens the settings of a card, a section, a dock, the view on screen or
  // the dashboard itself beside the picture, in place of any other.
  function openPanel(p) {
    s.panel?.root.remove();
    const panel = settingsPanel({
      load: async () => {
        const r = await cmd('dashboardSettings', { id: s.id, ...target(p), ...(s.dark ? { dark: s.dark === 'dark' } : {}) });
        return r?.ok ? r.data : null;
      },
      change: (row, value) => setting(p, row, value),
      onClose: closePanel,
      actions: panelActions(p),
      // The cards a card holds open in the same panel, one level further
      // down each time, with a way back up.
      onOpenCard: (i) => openPanel({ ...p, child: [...(p.child || []), i] }),
      // A badge of a Badges card or a device of an Energy flow card, with
      // Back to the card's list.
      onOpenRow: (i) => openPanel({ ...p, badge: i, open: null }),
      onBack: p.badge != null
        ? () => openPanel({ ...p, badge: null, open: rowsGroup(p) })
        : p.child?.length
          ? () => openPanel({ ...p, child: p.child.length > 1 ? p.child.slice(0, -1) : null, open: 'cards' })
          : null,
      pickCard: (holder) => pickCardType({ inside: holder }),
      open: p.open ?? null,
      // The dashboard, a view or a card as code. A badge and a section
      // are edited in the code of the card and the view they are part of.
      onCode: ['dashboard', 'view', 'card'].includes(p.kind) && p.badge == null ? () => openCode(p) : null,
    });
    s.panel = { ...p, root: panel.root, refresh: panel.refresh, flush: panel.flush };
    side.replaceChildren(panel.root);
    root.classList.add('with-panel');
    root.classList.remove('coding');
    paintBar();
    paintLayer();
  }

  function closePanel() {
    const coded = s.panel?.code;
    s.panel = null;
    side.replaceChildren();
    root.classList.remove('with-panel', 'coding');
    // A picture of code that was not saved gives way to the stored one.
    if (coded && s.preview?.draft) render();
    else { paintBar(); paintLayer(); }
  }

  // What the code editor's commands are about: the dashboard, the view on
  // screen or a card, as the kiosk names them.
  function codeTarget(p) {
    if (p.kind === 'card') return { scope: 'card', at: p.at, ...(p.child != null ? { child: p.child } : {}) };
    if (p.kind === 'view') return { scope: 'view', view: p.view };
    return { scope: 'dashboard' };
  }

  // Opens the part a settings panel is about as code, in its place. What
  // is typed stays in the panel until Save: the kiosk checks it, draws it
  // off screen and only then stores it, as one step for Undo.
  async function openCode(from) {
    await s.panel?.flush?.();
    await Promise.allSettled([...saving]);
    // A view is held by its place, so the code stays about the same view
    // when its path is typed anew.
    const p = from.kind === 'view' ? { kind: 'view', view: viewIndex() } : { ...from, open: null };
    const target = codeTarget(p);
    s.panel?.root.remove();
    const panel = codePanel({
      title: t(p.kind === 'card' ? 'nativeDashboardsCodeCard'
        : p.kind === 'view' ? 'nativeDashboardsCodeView' : 'nativeDashboardsCodeDashboard'),
      load: async () => {
        const r = await cmd('dashboardCode', { id: s.id, ...target });
        if (!r?.ok) { say(r); return null; }
        return r.data;
      },
      check: async (yaml) => {
        const r = await cmd('dashboardCodeCheck', { id: s.id, ...target, yaml });
        return r?.ok ? r.data : null;
      },
      preview: (yaml) => renderDraft(target, yaml),
      save: (yaml) => saveCode(target, yaml),
      onBack: () => openPanel(from.kind === 'view' ? { kind: 'view' } : from),
      onClose: closePanel,
    });
    s.panel = { ...p, code: true, root: panel.root, refresh: panel.refresh, flush: panel.flush, leave: panel.leave };
    s.selected = null;
    side.replaceChildren(panel.root);
    root.classList.add('with-panel', 'coding');
    paintBar();
    paintLayer();
  }

  // Saves typed code on the kiosk. What it refuses comes back as errors,
  // and a dashboard changed elsewhere meanwhile as stale.
  async function saveCode(target, yaml) {
    if (s.busy) return null;
    s.busy = true;
    const before = s.doc;
    try {
      const r = await track(cmd('dashboardCodeSave', { id: s.id, rev: s.rev, ...target, yaml }));
      if (!r?.ok) {
        if (changedElsewhere(r)) { if (fleetChanged(r)) say(r); return { stale: true }; }
        say(r);
        return null;
      }
      if (!r.data.saved) return r.data;
      s.undo.push(before);
      s.redo = [];
      s.doc = r.data.doc;
      s.rev = r.data.rev;
      s.mine.add(s.rev);
      if (target.scope === 'view' && r.data.view != null) s.view = r.data.view;
      showToast({ title: t('nativeDashboardsCodeSaved') });
      // Not awaited: the panel has its answer, and the picture follows.
      render();
      return r.data;
    } finally {
      s.busy = false;
    }
  }

  // After an edit elsewhere, the panel reads its part again, or closes
  // when the part is gone.
  async function afterEdit() {
    const p = s.panel;
    if (!p) return;
    // The dashboard is never gone while its editor is open.
    if (p.kind === 'dashboard') { await p.refresh(); return; }
    const view = s.doc?.views?.[p.kind === 'view' || p.kind === 'dock' ? viewIndex() : p.view ?? p.at?.view];
    const docks = s.doc?.docks || [];
    const cardOf = (at) => {
      const dock = dockOf(at.section);
      if (dock != null) return docks[dock]?.cards?.[at.card];
      return at.section < 0
        ? view[at.section === -1 ? 'header' : 'footer']?.cards?.[at.card]
        : view.sections?.[at.section]?.cards?.[at.card];
    };
    const gone = !view
      || (p.kind === 'section' && !view.sections?.[p.section])
      || (p.kind === 'dock' && !docks[p.dock])
      || (p.kind === 'card' && !cardOf(p.at));
    if (gone) { closePanel(); return; }
    // A badge removed meanwhile, as by Undo: back to its card.
    if (p.kind === 'card' && p.badge != null) {
      let card = cardOf(p.at);
      for (const i of [].concat(p.child ?? [])) card = card?.cards?.[i];
      const rows = card?.type === 'energy-flow' ? card?.devices : card?.entities;
      if (!rows?.[p.badge]) { openPanel({ ...p, badge: null, open: rowsGroup(p) }); return; }
    }
    await p.refresh();
  }

  // The buttons under a panel's groups: a section's Duplicate and Remove,
  // and a view's Remove beside other views.
  function panelActions(p) {
    const button = (label, onClick, danger = false) => () => {
      const b = el('button', 'btn-ghost' + (danger ? ' danger' : ''), label);
      b.type = 'button';
      b.addEventListener('click', onClick);
      return b;
    };
    if (p.kind === 'section') {
      return [
        button(t('fleetDuplicate'), () => edit('section.duplicate', { view: p.view, section: p.section })),
        button(t('commonRemove'), () => removeSelected(), true),
      ];
    }
    if (p.kind === 'dock') {
      const count = s.doc?.docks?.length || 0;
      return [
        ...(p.dock > 0 ? [button(t('nativeDashboardsMoveEarlier'), () => edit('dock.move', { dock: p.dock, by: -1 }))] : []),
        ...(p.dock < count - 1 ? [button(t('nativeDashboardsMoveLater'), () => edit('dock.move', { dock: p.dock, by: 1 }))] : []),
        button(t('commonRemove'), () => removeSelected(), true),
      ];
    }
    if (p.kind === 'view' && (s.doc?.views?.length || 0) > 1) {
      const v = viewIndex();
      return [
        button(t('commonRemove'), async () => {
          const yes = await messageBox({
            title: t('nativeDashboardsRemoveViewTitle'),
            message: t('nativeDashboardsRemoveViewMessage'),
            buttons: [t('commonCancel'), t('commonRemove')],
            buttonText: (x) => x,
          });
          if (yes !== t('commonRemove')) return;
          const views = s.doc.views;
          s.view = (views[v + 1] || views[v - 1])?.path ?? null;
          closePanel();
          await edit('view.remove', { view: v });
        }, true),
      ];
    }
    return [];
  }

  // A dock on the first free edge with a Navigation card, its settings
  // open, as on the kiosk.
  async function newDock() {
    const made = await edit('dock.add', {});
    if (made?.dock != null) openPanel({ kind: 'dock', dock: made.dock });
  }

  // A view after the others, shown with its settings open, as on the
  // kiosk.
  async function newView() {
    const count = s.doc?.views?.length || 0;
    const made = await edit('view.add', { title: `${t('libraryView')} ${count + 1}` }, { withPreview: false });
    if (!made?.path) return;
    s.view = made.path;
    await render();
    openPanel({ kind: 'view' });
  }

  // One setting changed in a panel: saved on the kiosk, one undo step (a
  // name typed is one step) and the picture drawn right away.
  async function setting(p, row, value) {
    const before = s.doc;
    const r = await track(cmd('dashboardSetting', { id: s.id, rev: s.rev, ...target(p), ...(s.dark ? { dark: s.dark === 'dark' } : {}), row: row.id, value }));
    if (!r?.ok) {
      // The panel shows what the kiosk holds, not the change it refused.
      if (changedElsewhere(r)) { if (fleetChanged(r)) say(r); await load(); await afterEdit(); return null; }
      say(r);
      return null;
    }
    const now = Date.now();
    const folds = row.merge && s.lastSetting && s.lastSetting.row === row.id && now - s.lastSetting.at < 3000;
    if (!folds) { s.undo.push(before); s.redo = []; }
    s.lastSetting = { row: row.id, at: now };
    s.doc = r.data.doc;
    s.rev = r.data.rev;
    s.mine.add(s.rev);
    clearTimeout(s.drawTimer);
    render();
    return r.data.groups ? { groups: r.data.groups } : null;
  }

  // Asks the kiosk for the picture, sharp for this screen. Only the newest
  // of overlapping asks is drawn.
  // What a picture is asked with: the view, the size and the theme.
  function pictureParams() {
    const size = sizeAsked();
    const params = { id: s.id, view: s.view || undefined, ratio: Math.min(2, Math.max(1, window.devicePixelRatio || 1)) };
    if (size) { params.width = size[0]; params.height = size[1]; }
    if (s.dark) params.dark = s.dark === 'dark';
    return params;
  }

  // Draws typed code without saving it: the picture shows it, marked as
  // not saved, and takes no clicks. Answers with what the kiosk could not
  // draw.
  async function renderDraft(target, yaml) {
    const ticket = ++s.asked;
    status.textContent = '';
    root.classList.add('loading');
    const r = await cmd('dashboardPreview', { ...pictureParams(), ...target, yaml }).catch(() => null);
    if (ticket !== s.asked) return null;
    root.classList.remove('loading');
    if (!r?.ok) {
      if (r?.error !== 'superseded') status.textContent = t('nativeDashboardsPreviewFailed');
      return null;
    }
    const next = new Image();
    next.src = `data:image/${r.data.format || 'png'};base64,${r.data.image}`;
    try { await next.decode(); } catch (_) {}
    if (ticket !== s.asked) return null;
    s.preview = r.data;
    img.src = next.src;
    stage.classList.remove('waiting');
    status.textContent = t('nativeDashboardsCodeDraft');
    paintLayer();
    return { ok: true, failures: r.data.failures || [] };
  }

  // The new picture shows once decoded, so the old one never blinks out.
  async function showPicture(data, ticket) {
    const next = new Image();
    next.src = `data:image/${data.format || 'png'};base64,${data.image}`;
    try { await next.decode(); } catch (_) {}
    if (ticket !== s.asked) return;
    s.preview = data;
    s.view = data.view;
    img.src = next.src;
    stage.classList.remove('waiting');
    paintBar();
    paintLayer();
  }

  async function render() {
    paintBar();
    const ticket = ++s.asked;
    status.textContent = '';
    root.classList.add('loading');
    const params = pictureParams();
    // A picture that fails is asked for twice more before the page says
    // so: a busy kiosk can miss one, and the editor is empty without it.
    let r = null;
    for (let tries = 0; tries < 3; tries++) {
      if (tries) await new Promise((done) => setTimeout(done, 800));
      if (ticket !== s.asked) return;
      r = await cmd('dashboardPreview', params).catch(() => null);
      if (r?.ok || r?.error === 'superseded') break;
    }
    if (ticket !== s.asked) return;
    root.classList.remove('loading');
    if (!r?.ok) {
      if (r?.error === 'superseded') return;
      status.textContent = t('nativeDashboardsPreviewFailed');
      return;
    }
    if (s.rev == null) {
      s.rev = r.data.rev;
      s.mine.add(s.rev);
    } else if (r.data.rev !== s.rev) {
      // The picture may show an edit of this page still on its way back.
      if (saving.size) await Promise.allSettled([...saving]);
      if (ticket !== s.asked) return;
      if (r.data.rev !== s.rev && !s.mine.has(r.data.rev)) {
        // Saved elsewhere since: this page's copy follows.
        const g = await cmd('dashboardGet', { id: s.id });
        if (g?.ok) { s.doc = g.data; s.rev = r.data.rev; s.mine.add(s.rev); changedHere(); }
      }
    }
    await showPicture(r.data, ticket);
  }

  // The dashboard changed elsewhere during this edit session, on this
  // kiosk or another of the fleet. Undo, Redo and Discard put back whole
  // copies made before that change and would undo it too, so they go.
  function changedHere() {
    s.foreign = true;
    s.undo = [];
    s.redo = [];
  }

  async function load() {
    const g = await cmd('dashboardGet', { id: s.id });
    if (!g?.ok) { showToast({ title: g?.error || 'error', kind: 'error' }); close(); return; }
    if (s.start) changedHere();
    s.doc = g.data;
    s.rev = null;
    s.selected = null;
    // What Discard changes goes back to: the dashboard as the editor
    // opened it.
    if (!s.start) s.start = g.data;
    // The editor opens at the size the dashboard was made on.
    if (!s.sized) {
      s.sized = true;
      if (createdSize()) s.size = 'created';
    }
    await render();
  }

  // Live follow: the kiosk says when a dashboard is saved, with each
  // dashboard's revision, and a change made elsewhere, on the kiosk or
  // another kiosk of the fleet, is drawn here at once. A change of this
  // page is already in s.mine and costs no command. A press held down, as
  // in a drag, and a change of this page on its way are waited out first.
  // Hoisted, as close() may run before this point is reached.
  var pressed = false, waiting = false, pendingRevs = null;
  function released() {
    if (!pressed) return;
    pressed = false;
    if (waiting) follow();
  }
  root.addEventListener('pointerdown', () => { pressed = true; }, true);
  window.addEventListener('pointerup', released);
  window.addEventListener('pointercancel', released);
  const later = () => {
    waiting = true;
    if (!pressed) setTimeout(() => { if (waiting) follow(); }, 300);
  };
  async function follow(results) {
    if (results?.revs) pendingRevs = results.revs;
    waiting = false;
    if (closing || s.rev == null) return;
    const known = pendingRevs && Object.prototype.hasOwnProperty.call(pendingRevs, s.id)
      ? pendingRevs[s.id]
      : undefined;
    if (known !== undefined && (known == null || known === s.rev || s.mine.has(known))) {
      pendingRevs = null;
      return;
    }
    if (pressed || s.busy || saving.size) { later(); return; }
    pendingRevs = null;
    const rev = known !== undefined
      ? known
      : (await cmd('dashboardRev', { id: s.id }).catch(() => null))?.data?.rev ?? null;
    if (closing || rev == null || rev === s.rev || s.mine.has(rev)) return;
    if (pressed || s.busy || saving.size) { later(); return; }
    const before = s.doc;
    // The picture comes with the revision it shows, and a copy saved
    // elsewhere is taken with it.
    await render();
    if (closing || s.doc === before) return;
    // Code open on the dashboard follows, or says it changed.
    if (s.panel?.code) { afterEdit(); return; }
    // The pick stays while the card in its place is the same card, of the
    // same type for the same entity, as when only its settings changed.
    // The open panel reads its part again, or closes when the part is gone.
    const pick = s.selected;
    const was = pick?.kind === 'card' ? cardAt(before, pick.at) : null;
    const now = pick?.kind === 'card' ? cardAt(s.doc, pick.at) : null;
    if (was && (!now || now.type !== was.type || now.entity !== was.entity)) {
      // Moved, as when a card was added before it: the pick and its panel
      // go with it when one card of the picture is exactly it.
      const same = (s.preview?.cards || [])
        .map((c) => ({ view: c.view, section: c.section, card: c.card }))
        .filter((at) => JSON.stringify(cardAt(s.doc, at)) === JSON.stringify(was));
      const panelOnPick = s.panel?.kind === 'card' && sameAt(s.panel.at, pick.at);
      if (same.length === 1) {
        s.selected = { kind: 'card', at: same[0] };
        if (panelOnPick) openPanel({ kind: 'card', at: same[0] });
      } else {
        s.selected = null;
        if (panelOnPick) closePanel();
      }
      paintLayer();
      if (same.length === 1) return;
    }
    afterEdit();
  }
  // Declared before any close can run: close() ends the watch.
  var stopFollow = watchUpdates(['dashboards'], follow, { owner: root });

  // A click on the page away from the parts lets the pick go.
  body.addEventListener('click', () => { if (s.selected) { s.selected = null; paintLayer(); } });
  paintBar();
  await load();
}
