import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The Voice Satellite status of the remote admin's Overview on a kiosk in
// companion screen mode, which runs no satellite of its own.
const overview = readFileSync(new URL('../remote-ui/static/overview.js', import.meta.url), 'utf8');
const paint = overview.slice(overview.indexOf('function paintNativeVoice('), overview.indexOf('function paintHealth('));
const companion = readFileSync(new URL('../remote-ui/static/companion.js', import.meta.url), 'utf8');
const linkText = companion.slice(companion.indexOf('export function linkText('), companion.indexOf('function row('))
  .replace('export ', '');

function tile({ companionMode = true, of, settings = {}, wake = null, voice = null } = {}) {
  const on = { 'voice.enabled': true, 'esphome.enabled': true, ...settings };
  const tiles = [];
  const context = vm.createContext({
    health: { companion: of === undefined ? null : { of } },
    settingOn: (key) => on[key] === true,
    companionScreenOn: () => on['voice.enabled'] === true && companionMode,
    paintTile: (...args) => tiles.push(args),
    voiceText: (text) => text,
    overviewText: (text) => text,
    overviewStatus: (text) => text,
    t: (id, params) => `${id} ${params.words}`,
  });
  vm.runInContext(linkText + '\n' + paint, context);
  context.paintNativeVoice(wake, voice);
  assert.equal(tiles.length, 1);
  return tiles[0];
}

test('a companion screen that shows its kiosk reads Companion screen, not Connected', () => {
  assert.deepEqual(tile({ of: { name: 'Kitchen', state: 'connected' } }), ['voice', 'on', 'Companion screen']);
});

test('a companion screen whose link is not up says why', () => {
  for (const [of, text] of [
    [{ name: 'Kitchen', state: 'connecting' }, 'Connecting'],
    [{ name: 'Kitchen', state: 'refused' }, 'Removed'],
    [{ name: 'Kitchen', state: 'idle' }, 'Not connected'],
    [null, 'Not paired'],
    [undefined, 'Not paired'],
  ]) {
    assert.deepEqual(tile({ of }), ['voice', 'warn', text]);
  }
});

test('Voice Satellite off reads Off on a companion screen too', () => {
  assert.deepEqual(tile({ of: { state: 'connected' }, settings: { 'voice.enabled': false } }), ['voice', '', 'Off']);
});

test('a kiosk with a satellite of its own keeps its wording', () => {
  const wake = { models: [{ wakeWord: 'Okay Nabu' }] };
  assert.deepEqual(tile({ companionMode: false, wake, voice: { subscribed: true, listening: true } }),
    ['voice', 'on', 'overviewListeningFor Okay Nabu']);
  assert.deepEqual(tile({ companionMode: false, wake, voice: { subscribed: false } }), ['voice', 'warn', 'Not added']);
});
