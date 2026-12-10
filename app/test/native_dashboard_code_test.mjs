import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// The keys of the remote dashboard editor's code field, and the words of
// what the kiosk finds in typed code.
const source = readFileSync(new URL('../remote-ui/static/native_dashboard_code.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
  .replace(/^export /gm, '');

const context = vm.createContext({
  // The catalog's pattern with its values, or the English the kiosk sent.
  t: (id, values = {}, fallback = id) => (id === 'nativeDashboardsCodeUnknownKeySuggest'
    ? `Unknown key "${values.key}". Did you mean "${values.suggestion}"?` : fallback),
  messageBox: async () => null,
  document: {},
});
vm.runInContext(`${source}\nglobalThis.api = { codeKey, issueText, yamlTokens, keptIssues };`, context);
const { codeKey, issueText, yamlTokens, keptIssues } = context.api;

// A field's text with its caret (|) or its pick (from [ to ]).
function field(marked) {
  const start = marked.search(/[|[]/);
  const end = marked.includes(']') ? marked.indexOf(']') - 1 : start;
  return { value: marked.replace(/[|[\]]/g, ''), start, end };
}

function shown({ value, start, end }) {
  return start === end ? `${value.slice(0, start)}|${value.slice(start)}`
    : `${value.slice(0, start)}[${value.slice(start, end)}]${value.slice(end)}`;
}

const press = (marked, key, shift = false) => {
  const next = codeKey(field(marked), { key, shift });
  return next && shown(next);
};

test('Tab indents by two spaces at the caret', () => {
  assert.equal(press('type: tile\n|entity: light.a', 'Tab'), 'type: tile\n  |entity: light.a');
  assert.equal(press('a: 1|', 'Tab'), 'a: 1  |');
});

test('Tab and Shift+Tab move every picked line', () => {
  assert.equal(press('cards:\n[- type: tile\n  entity: a]\nb: 1', 'Tab'),
    'cards:\n  [- type: tile\n    entity: a]\nb: 1');
  assert.equal(press('cards:\n  [- type: tile\n    entity: a]\nb: 1', 'Tab', true),
    'cards:\n[- type: tile\n  entity: a]\nb: 1');
  // A line picked to its end, the break included, moves alone.
  assert.equal(press('[a: 1\n]b: 2', 'Tab'), '  [a: 1\n]b: 2');
  // An empty line gets no spaces of its own.
  assert.equal(press('[a:\n\n  b: 1]', 'Tab'), '  [a:\n\n    b: 1]');
});

test('Shift+Tab at the caret takes the line back, never past its start', () => {
  assert.equal(press('    a: |1', 'Tab', true), '  a: |1');
  assert.equal(press(' a|: 1', 'Tab', true), 'a|: 1');
  assert.equal(press('a|: 1', 'Tab', true), 'a|: 1');
});

test('Enter keeps the indent of the line', () => {
  assert.equal(press('  name: Desk|', 'Enter'), '  name: Desk\n  |');
  assert.equal(press('a: 1|\nb: 2', 'Enter'), 'a: 1\n|\nb: 2');
});

test('Enter goes deeper after a line that opens a list or an object', () => {
  assert.equal(press('tap_action:|', 'Enter'), 'tap_action:\n  |');
  // After a block's mark, which is the caret's own sign here.
  const block = '  content: |';
  assert.deepEqual(
    { ...codeKey({ value: block, start: block.length, end: block.length }, { key: 'Enter' }) },
    { value: '  content: |\n    ', start: block.length + 5, end: block.length + 5 },
  );
  // Under a dash, the keys line up with its first.
  assert.equal(press('cards:\n  - type: tile|', 'Enter'), 'cards:\n  - type: tile\n    |');
  assert.equal(press('  - tap_action:|', 'Enter'), '  - tap_action:\n      |');
});

test('other keys are the browser\'s', () => {
  assert.equal(codeKey(field('a|'), { key: 'a' }), null);
  assert.equal(codeKey(field('a|'), { key: 'Enter', shift: true }), null);
});

test('an issue reads in the app\'s language, or as the kiosk said it', () => {
  assert.equal(
    issueText({ code: 'unknownKeySuggest', message: 'x', args: { key: 'entitiy', suggestion: 'entity' } }),
    'Unknown key "entitiy". Did you mean "entity"?',
  );
  // A code with no words of its own in the catalog falls back to English.
  assert.equal(issueText({ code: 'expectText', message: '"name" must be text.', args: { key: 'name' } }),
    '"name" must be text.');
  // What the YAML reader or the dashboard said carries its own words.
  assert.equal(issueText({ code: 'syntax', message: 'Expected \':\'.', args: { detail: 'Expected \':\'.' } }),
    'Expected \':\'.');
  assert.equal(issueText({ code: 'model', message: 'Views missing.' }), 'Views missing.');
});

// A line's pieces as kind(text), plain text between underscores left out.
// An array of this realm, as the code runs in one of its own.
const colors = (yaml) => Array.from(yamlTokens(yaml), (line) => line.filter(([kind]) => kind).map(([kind, words]) => `${kind}(${words})`).join(' '));

test('the code is colored by what each piece is', () => {
  assert.deepEqual(colors('type: tile # a tile\nname: "Desk: lamp"\ncolumns: 4\nratio: -1.5e3\nvertical: true\nnothing:\nnone: null'), [
    'key(type) punct(:) com(# a tile)',
    'key(name) punct(:) str("Desk: lamp")',
    'key(columns) punct(:) num(4)',
    'key(ratio) punct(:) num(-1.5e3)',
    'key(vertical) punct(:) atom(true)',
    'key(nothing) punct(:)',
    'key(none) punct(:) atom(null)',
  ]);
});

test('lists, a value with a colon and a key in quotes', () => {
  assert.deepEqual(colors('cards:\n  - type: clock\n    show_date: false\n  - light.a\nicon: mdi:home\nurl: ks://dashboard/a\n"a key": \'it\'\'s\''), [
    'key(cards) punct(:)',
    'punct(-) key(type) punct(:)',
    'key(show_date) punct(:) atom(false)',
    'punct(-)',
    'key(icon) punct(:)',
    'key(url) punct(:)',
    'key("a key") punct(:) str(\'it\'\'s\')',
  ]);
});

test('the lines of a block are text, to the first line back out', () => {
  assert.deepEqual(colors('content: |-\n  # not a comment\n\n  key: not a key\nname: x\n- >\n  folded\n# a comment'), [
    'key(content) punct(:) punct(|-)',
    'str(  # not a comment)',
    'str()',
    'str(  key: not a key)',
    'key(name) punct(:)',
    'punct(-) punct(>)',
    'str(  folded)',
    'com(# a comment)',
  ]);
});

test('every letter typed is in the colored code, whatever it is', () => {
  for (const yaml of ['', '\n\n', 'a', ': :', '- - - x', '"open', 'a: "b" c # d', '\t# tab', 'key: [1, "a"] # c', 'x: |\n', '  \n   # c']) {
    assert.equal(yamlTokens(yaml).map((line) => line.map(([, words]) => words).join('')).join('\n'), yaml);
  }
});

test('what the dashboard already held is its unused lines or its other issues', () => {
  const { unused, earlier } = keptIssues([
    { code: 'unknownKey', kept: true },
    { code: 'emptyValue', kept: true },
    { code: 'missingKey', kept: true },
    { code: 'unknownValue', kept: true },
    { code: 'unknownColor' },
  ]);
  assert.deepEqual(Array.from(unused, (w) => w.code), ['unknownKey', 'emptyValue']);
  assert.deepEqual(Array.from(earlier, (w) => w.code), ['missingKey', 'unknownValue']);
  assert.equal(keptIssues(undefined).unused.length, 0);
});
