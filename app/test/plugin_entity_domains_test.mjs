import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

// The entity domains a plugin's entity setting or list field offers in the
// remote admin's picker: `domains`, as a native dashboard card's entity
// setting names them, or the `domain` older manifests name.
const source = readFileSync(new URL('../remote-ui/static/plugin_lists.js', import.meta.url), 'utf8');
const body = source.match(/export function entityDomains\(field\) \{[\s\S]*?\n\}/);
assert.ok(body, 'entityDomains is in plugin_lists.js');
const entityDomains = new Function(`${body[0].replace('export ', '')}; return entityDomains;`)();

test('an entity setting names the domains its picker offers', () => {
  assert.deepEqual(entityDomains({ type: 'entity' }), []);
  assert.deepEqual(entityDomains({ domains: ['binary_sensor', 'lock'] }), ['binary_sensor', 'lock']);
  assert.deepEqual(entityDomains({ domain: 'light' }), ['light']);
  assert.deepEqual(entityDomains({ domain: ['scene', 'script'] }), ['scene', 'script']);
  assert.deepEqual(entityDomains({ domain: 'light', domains: ['lock'] }), ['lock']);
});

test('the settings page and the list rows both read them', () => {
  const plugins = readFileSync(new URL('../remote-ui/static/plugins.js', import.meta.url), 'utf8');
  assert.match(plugins, /entitySpec\(\{ domains: entityDomains\(setting\)/);
  assert.match(source, /entitySpec\(\{ domains: entityDomains\(field\)/);
});
