import { setLanguagePreference } from './localization.js';
import { readRoute, routeHash } from './routes.js';
import { installFromLink, loadPlugins } from './plugins.js';
import { api, showView } from './core.js';
import { refreshUpdateBadge } from './device.js';
import { initFleet } from './fleet.js';
import { isHeadless } from './headless.js';
import { loadConsole } from './logs.js';
import { initOverview } from './overview.js';
import { loadScreenshot, loadViewJump } from './panels.js';
import { loadSettings } from './settings.js';
import { currentPath, showTab } from './tabs.js';
import { showImportPending, startWizard } from './wizard.js';
import { applyInfo, connectWs, socketSettled } from './ws.js';

/* ---- Boot ---- */
export async function start() {
  // An unconfigured device continues into the wizard, not the app - the
  // login (with the password the device wizard set) was just the door.
  //
  // Asked fresh on every entry rather than latched once at boot. A 401
  // anywhere in the wizard logs the page out, and the login that follows
  // came back through here: with a one-shot flag that second pass fell
  // through and opened the full settings UI of a device nobody had set up.
  let setup = null;
  try { setup = await (await fetch('api/setup/status')).json(); } catch (_) {}
  if (setup?.language !== undefined) setLanguagePreference(setup.language);
  if (setup?.setupNeeded) {
    if (setup.importPending) { showImportPending(setup.language); return; }
    startWizard({ needPassword: false });
    return;
  }
  // The socket first, and the reads behind the splash through it: with
  // the socket opened last, every panel read its state over HTTP while
  // rendering and then again when the connection's handshake re-entered
  // it, which looked like polling on every load. A socket that cannot
  // open within a moment leaves the HTTP path in place for this boot; the
  // reconnect loop keeps trying behind the page.
  connectWs();
  await socketSettled();
  // Build the whole app behind the splash and reveal it ready: quick-control
  // tiles, brightness, settings and panels all populated. Showing it earlier
  // put a page of dead buttons and a parked slider on screen first.
  const info = await (await api('/api/info')).json();
  applyInfo(info, info.currentUrl);
  refreshUpdateBadge();
  await loadSettings();
  await loadConsole();
  await initOverview();
  if (!isHeadless()) loadViewJump();
  // Whatever the URL asked for, now that the panels it needs exist.
  const asked = readRoute();
  if (asked?.split('/')[0] === 'plugins') await loadPlugins();
  showTab(asked || 'dashboard', { push: false, refresh: false });
  // A second-level page this device does not have (gated away, or another
  // kiosk's URL brought here by the switcher) landed on its tab: the
  // address says so too, or a reload would repeat the fallback.
  if (asked && asked !== currentPath) {
    history.replaceState(null, '', '#' + routeHash(currentPath));
  }
  showView('app');
  initFleet();
  // A plugin install link from kiosksatellite.com, once the app is up.
  installFromLink();
  // Nothing to capture on a device without a screen.
  if (isHeadless()) return;
  // The screenshot is the one thing not worth holding the splash for: the
  // tablet reads back and encodes its screen, and the panel has its own
  // placeholder. It lands into the visible page.
  loadScreenshot();
  // No auto-refresh by default: each capture makes the tablet read back
  // and encode its screen, and an admin tab left open would otherwise poll
  // the device forever. One shot on load plus Refresh is the deal, which
  // is also why the capture can afford to be high-quality. Live is the
  // Overview's explicit opt-in, and only while the page is in view.
}
/* ---- Onboarding wizard ----------------------------------------------
   The remote twin of the device's five-step setup. An unconfigured device
   serves this passwordless; minting the admin password is the first step
   (skipped when the device wizard already set one, then it appears after
   login instead). */
export const WIZ_OPTIONAL = [
  ['browser.auto_reload_on_error', 'Auto-reload on error'],
  ['browser.pull_to_refresh', 'Pull to refresh'],
  ['browser.pull_to_refresh_clear_cache', 'Clear cache when pulling to refresh'],
  ['browser.allow_mixed_content', 'Allow mixed content'],
  ['browser.ignore_ssl_errors', 'Ignore SSL errors'],
  ['web.autoplay', 'Autoplay audio and video'],
  ['kiosk.start_on_boot', 'Start on boot'],
  ['screen.keep_on', 'Keep screen on'],
  ['wake_word.background', 'Keep listening in the background'],
  ['remote.enabled', 'Remote management'],
  ['browser.disable_suspend', 'Keep connected in the background'],
  ['browser.freeze_on_screensaver', 'Pause dashboard during screensaver'],
  ['browser.pause_dashboard_cameras', 'Pause HA dashboard camera streams during screensaver'],
  ['browser.ws_filter', 'Filter dashboard updates'],
];
export const wizard = {
  steps: [], i: 0, needPassword: false,
  // Step 4: the kiosk as its own voice satellite, on unless turned off.
  voice: true,
  // The Voice Satellite step: undefined until read, false while reading.
  voiceLoaded: undefined,
  pipelines: [], preferredPipeline: null, pipeline: 'preferred',
  engine: 'vswakeword', wakeWords: [], wakeWord: 'ok_nabu',
  rec: Object.fromEntries(WIZ_OPTIONAL.map(([k]) => [k, true])),
  dashboards: [], dashboard: null, dashboardView: '', dashboardViews: null,
};
