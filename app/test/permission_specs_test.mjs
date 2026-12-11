import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The one list of grants the remote admin's Permissions Manager and the
// Overview's Needs attention card read. Its `needed` has to answer what
// SettingsManager.wakeWordInUse answers on the device.
const source = readFileSync(new URL('../remote-ui/static/permissions.js', import.meta.url), 'utf8')
  .replace(/^import .*;$/m, '').replace(/export /g, '');

function specs(settings, { headless = false } = {}) {
  const context = vm.createContext({ isHeadless: () => headless });
  vm.runInContext(source, context);
  const all = { 'wake_word.enabled': true, 'wake_word.background': true, 'voice.runtime': 'native', ...settings };
  const list = context.permissionSpecs((key) => all[key] === true, (key) => all[key]);
  return Object.fromEntries(list.map((spec) => [spec.key, spec.needed]));
}

test('a kiosk that runs Voice Satellite needs the microphone', () => {
  const needed = specs({ 'voice.enabled': true });
  assert.equal(needed.microphone, true);
  assert.equal(needed.displayOverOtherApps, true);
});

test('a companion screen does not need the microphone or the grants of background listening', () => {
  const needed = specs({ 'voice.enabled': true, 'voice.companion_mode': true });
  assert.equal(needed.microphone, false);
  assert.equal(needed.displayOverOtherApps, false);
  // What every install needs stays needed.
  assert.equal(needed.batteryUnrestricted, true);
  assert.equal(needed.notification, true);
});

test('companion screen mode left on with Voice Satellite off changes nothing', () => {
  assert.equal(specs({ 'voice.enabled': false, 'voice.companion_mode': true }).microphone, false);
});

test('a dashboard runtime listens whatever companion screen mode says', () => {
  const needed = specs({ 'voice.runtime': 'dashboard', 'voice.enabled': true, 'voice.companion_mode': true });
  assert.equal(needed.microphone, true);
});

test('a device without a screen is never a companion screen', () => {
  const needed = specs({ 'voice.enabled': true, 'voice.companion_mode': true }, { headless: true });
  assert.equal(needed.microphone, true);
});

test('wake word detection off needs no microphone', () => {
  assert.equal(specs({ 'voice.enabled': true, 'wake_word.enabled': false }).microphone, false);
});
