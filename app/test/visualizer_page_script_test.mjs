import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const dart = readFileSync(new URL('../lib/ui/visualizer/plugin_visualizer.dart', import.meta.url), 'utf8');
const script = dart.match(/const visualizerPageScript = '''([\s\S]*?)''';/)[1];

function page() {
  const window = {};
  new Function('window', script)(window);
  return window;
}

test('a handler set late still gets the last value', () => {
  const w = page();
  w.__ksVisualizer('stage', { width: 100 });
  w.__ksVisualizer('playing', true);
  const heard = [];
  w.ksVisualizer.onstage = (s) => heard.push(s.width);
  w.ksVisualizer.onplaying = (p) => heard.push(p);
  assert.deepEqual(heard, [100, true]);
  assert.equal(w.ksVisualizer.stage.width, 100);
});

test('the cover joins the song and stays through its changes', () => {
  const w = page();
  const heard = [];
  w.ksVisualizer.ontrack = (t) => heard.push([t.title, t.lyric, t.cover]);
  w.__ksVisualizer('track', { title: 'A', lyric: '' });
  w.__ksVisualizer('cover', 'data:x');
  w.__ksVisualizer('track', { title: 'A', lyric: 'La' });
  assert.deepEqual(heard, [['A', '', null], ['A', '', 'data:x'], ['A', 'La', 'data:x']]);
});

test('an old frame of sound is not repeated', () => {
  const w = page();
  w.__ksVisualizer('audio', { bass: 1 });
  let frames = 0;
  w.ksVisualizer.onaudio = () => { frames += 1; };
  assert.equal(frames, 0);
  w.__ksVisualizer('audio', { bass: 0 });
  assert.equal(frames, 1);
});
