import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

// The entity picker's list, read out of the dashboard page (issue #1793).
const source = readFileSync(new URL(
  '../lib/managers/home_assistant/entity_list_script.dart', import.meta.url,
), 'utf8').split("r'''")[1].split("'''")[0];

// Home Assistant's formatting, reduced to what the list needs.
function formatEntityState(stateObj) {
  if (stateObj.state === 'unavailable') return 'Unavailable';
  const unit = stateObj.attributes.unit_of_measurement;
  return unit ? `${stateObj.state} ${unit}` : stateObj.state;
}

function run({ hass, shadow } = {}) {
  const window = shadow === undefined ? {} : { __ksWs: { shadow } };
  const document = {
    querySelector: (name) => (name === 'home-assistant' && hass ? { hass } : null),
  };
  return JSON.parse(runInNewContext(source, { window, document }));
}

const battery = {
  entity_id: 'sensor.tablet_battery',
  state: 'unavailable',
  attributes: { friendly_name: 'Tablet Battery', restored: true },
};
const sun = {
  entity_id: 'sun.sun',
  state: 'above_horizon',
  attributes: { friendly_name: 'Sun' },
};
const hass = () => ({
  language: 'de',
  states: { 'sensor.tablet_battery': battery, 'sun.sun': sun },
  entities: { 'sensor.tablet_battery': { device_id: 'tablet', hidden: false } },
  devices: { tablet: { area_id: 'hall' } },
  areas: { hall: { name: 'Hall' } },
  formatEntityState,
});

test('a page without hass answers null', () => {
  assert.equal(run(), null);
  assert.equal(run({ hass: { language: 'en' } }), null);
});

test('states come from hass when nothing filters the page', () => {
  const got = run({ hass: hass() });
  assert.equal(got.language, 'de');
  assert.deepEqual(got.entities, [
    {
      entity_id: 'sensor.tablet_battery',
      name: 'Tablet Battery',
      device: null,
      state: 'Unavailable',
      icon: null,
      device_class: null,
      unit: null,
      area: 'Hall',
      hidden: false,
    },
    {
      entity_id: 'sun.sun',
      name: 'Sun',
      device: null,
      state: 'above_horizon',
      icon: null,
      device_class: null,
      unit: null,
      area: null,
      hidden: false,
    },
  ]);
});

test('an entity the filter kept from the page reads as it is now', () => {
  const page = hass();
  const got = run({
    hass: page,
    shadow: {
      'sensor.tablet_battery': {
        s: '100',
        a: {
          friendly_name: 'Tablet Battery',
          unit_of_measurement: '%',
          device_class: 'battery',
        },
        lc: 1,
      },
      // A change that came before the full state: no state to take.
      'sun.sun': { a: { friendly_name: 'Sol' } },
    },
  });
  const byId = Object.fromEntries(got.entities.map((e) => [e.entity_id, e]));
  assert.deepEqual(byId['sensor.tablet_battery'], {
    entity_id: 'sensor.tablet_battery',
    name: 'Tablet Battery',
    device: null,
    state: '100 %',
    icon: null,
    device_class: 'battery',
    unit: '%',
    area: 'Hall',
    hidden: false,
  });
  assert.equal(byId['sun.sun'].state, 'above_horizon');
  assert.equal(byId['sun.sun'].name, 'Sun');
  // The page's own states are left as they were.
  assert.equal(page.states['sensor.tablet_battery'].state, 'unavailable');
});
