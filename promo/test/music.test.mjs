import assert from 'node:assert/strict';
import { readdirSync } from 'node:fs';
import { test } from 'node:test';
import { compose, melody, PIECES, wav } from '../music.mjs';

test('every scene has its own piece', () => {
  const scenes = readdirSync(new URL('../scenes', import.meta.url)).filter((f) => f.endsWith('.html')).map((f) => f.slice(0, -5));
  assert.deepEqual(Object.keys(PIECES).sort(), scenes.sort());
});

test('a piece is the same every time, the right length, and never clips', () => {
  const a = compose('night-lights', 4);
  const b = compose('night-lights', 4);
  assert.equal(a.left.length, 4 * 48000);
  assert.deepEqual(a.left.slice(60000, 60100), b.left.slice(60000, 60100));
  const peak = a.left.reduce((m, v) => Math.max(m, Math.abs(v)), 0);
  assert.ok(peak > 0.1 && peak <= 0.81, `peak ${peak}`);
  assert.equal(wav(a).length, 44 + 4 * 48000 * 4);
});

test('the melody fills four bars, moves, and comes home', () => {
  for (const [name, piece] of Object.entries(PIECES)) {
    const m = melody(piece);
    const last = m.at(-1);
    assert.equal(last[0] + last[1], 16, name);
    for (let k = 1; k < m.length; k++) assert.notEqual(m[k][2], m[k - 1][2], `${name} repeats a note`);
  }
});
