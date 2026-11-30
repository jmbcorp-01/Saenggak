// A contact sheet of a scene at a few moments, for checking a template
// without rendering the whole video.
//
//   node preview.mjs --template rain-window --out sheet.jpg [--data data.json] [--at 2,5,9,13,17]

import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { render } from './render.mjs';

const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1] : fallback;
};
const { chromium } = await import('playwright');
const template = arg('template', 'dawn-window');
const at = arg('at', '2,5,9,13,17').split(',').map(Number);
const data = arg('data') ? JSON.parse(readFileSync(arg('data'), 'utf8')) : {};
const dir = mkdtempSync(path.join(tmpdir(), 'scene-'));
const report = await render({ chromium, template, data, outDir: dir, stills: at });
const inputs = report.stills.flatMap((f) => ['-i', path.join(dir, f)]);
const out = path.resolve(arg('out', `${template}-sheet.jpg`));
spawnSync('ffmpeg', ['-y', '-loglevel', 'error', ...inputs, '-filter_complex', `hstack=${at.length},scale=${400 * at.length}:-1`, out], { stdio: 'inherit' });
writeFileSync(out.replace(/\.jpg$/, '.json'), JSON.stringify(report.problems, null, 2));
console.log(out, report.problems);
