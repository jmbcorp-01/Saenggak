import assert from 'node:assert/strict';
import { writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { keysFor, runDaily } from '../daily.mjs';

const report = (dir) => {
  for (const f of ['v.mp4', 'v-poster.jpg', 'v-frame-1.jpg', 'v-frame-2.jpg']) writeFileSync(path.join(dir, f), 'x');
  return {
    video: 'v.mp4',
    poster: 'v-poster.jpg',
    frames: ['v-frame-1.jpg', 'v-frame-2.jpg'],
    durationS: 18,
    width: 1080,
    height: 1920,
    hasAudio: true,
    bytes: 1,
    problems: [],
  };
};

test('renders each brief, uploads it under its own folder and reports back', async () => {
  const calls = [];
  const uploads = [];
  const invoke = async (p) => {
    calls.push(p);
    if (p.job === 'videoBriefs') return { briefs: [{ id: 'a1', template: 'rain-window', data: { lines: ['x', 'y'] } }] };
    return { saved: true, score: 91, auto: false };
  };
  const results = await runDaily({
    invoke,
    upload: async (file, key, type) => uploads.push([path.basename(file), key, type]),
    render: async (o) => report(o.outDir),
    count: 2,
    outDir: path.join(tmpdir(), `daily-${Date.now()}`),
    log: () => {},
  });
  assert.deepEqual(calls[0], { job: 'videoBriefs', count: 2 });
  assert.deepEqual(uploads[0], ['v.mp4', 'photos/promo/videos/a1/video.mp4', 'video/mp4']);
  assert.equal(uploads.length, 4);
  assert.deepEqual(calls[1].result, {
    id: 'a1',
    ...keysFor('a1', { frames: [1, 2] }),
    checks: { durationS: 18, width: 1080, height: 1920, hasAudio: true, bytes: 1, problems: [] },
  });
  assert.deepEqual(results, [{ id: 'a1', saved: true, score: 91, auto: false }]);
});

test('reports a failed render to the agent and goes on', async () => {
  const calls = [];
  const invoke = async (p) => {
    calls.push(p);
    return p.job === 'videoBriefs' ? { briefs: [{ id: 'b1', template: 'x' }, { id: 'b2', template: 'y' }] } : { saved: true };
  };
  let n = 0;
  const results = await runDaily({
    invoke,
    upload: async () => {},
    render: async (o) => {
      if (n++ === 0) throw new Error('chromium crashed');
      return report(o.outDir);
    },
    count: 2,
    outDir: path.join(tmpdir(), `daily-${Date.now()}-2`),
    log: () => {},
  });
  assert.deepEqual(calls[1], { job: 'videoRendered', result: { id: 'b1', error: 'chromium crashed' } });
  assert.equal(results[0].error, 'chromium crashed');
  assert.equal(results[1].saved, true);
});
