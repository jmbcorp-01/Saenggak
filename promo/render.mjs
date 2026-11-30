// Renders one promo scene to a vertical video.
//
//   node render.mjs --template dawn-window --data data.json --out out/ [--id name]
//
// Writes <id>.mp4 (1080x1920, 30 fps, H.264 with a soft generated pad, so no
// music licence is involved), <id>-poster.jpg, three sample frames for the
// review, and <id>.json: the length, size, layout problems the scene
// reported, and what ffprobe measured.

import { spawn } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const SCENES = path.join(here, 'scenes');
const FPS = 30;

/** The pad under each scene: a few soft sine voices, slowly breathing. */
export const PADS = {
  'dawn-window': [261.63, 329.63, 392.0, 493.88],
  'rain-window': [220.0, 261.63, 329.63, 392.0],
  'paper-boats': [293.66, 369.99, 440.0, 554.37],
  'night-lights': [196.0, 246.94, 293.66, 369.99],
};

export function listTemplates() {
  return Object.keys(PADS).filter((t) => existsSync(path.join(SCENES, `${t}.html`)));
}

function serve(dir) {
  const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.ttf': 'font/ttf', '.otf': 'font/otf' };
  const server = createServer((req, res) => {
    const url = decodeURIComponent((req.url ?? '/').split('?')[0]);
    const file = path.normalize(path.join(dir, url));
    if (!file.startsWith(dir) || !existsSync(file) || !statSync(file).isFile()) {
      res.writeHead(404).end();
      return;
    }
    res.writeHead(200, { 'content-type': types[path.extname(file)] ?? 'application/octet-stream' });
    createReadStream(file).pipe(res);
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

function run(cmd, args, { input } = {}) {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { stdio: [input ? 'pipe' : 'ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    p.stdout.on('data', (d) => (out += d));
    p.stderr.on('data', (d) => (err += d));
    p.on('error', reject);
    p.on('close', (code) => (code === 0 ? resolve(out) : reject(new Error(`${cmd} exited ${code}: ${err.slice(-800)}`))));
    if (input) input(p.stdin);
  });
}

function padFilter(notes, seconds) {
  const voices = notes
    .map((f, k) => `${(0.07 - k * 0.012).toFixed(3)}*sin(2*PI*${f}*t)*(0.6+0.4*sin(2*PI*${(0.07 + k * 0.03).toFixed(2)}*t+${k}))`)
    .join('+');
  return [
    `aevalsrc='${voices}':s=48000:d=${seconds}`,
    'lowpass=f=1800',
    'aecho=0.8:0.7:420|900:0.25|0.15',
    `afade=t=in:d=2,afade=t=out:st=${seconds - 2.5}:d=2.5`,
  ].join(',');
}

/**
 * Renders [template] with [data] into [outDir]. Returns the report.
 * [chromium] is Playwright's chromium export.
 */
export async function render({ chromium, template, data, outDir, id = template, seconds, stills: only }) {
  if (!PADS[template] || !existsSync(path.join(SCENES, `${template}.html`))) throw new Error(`unknown template ${template}`);
  mkdirSync(outDir, { recursive: true });
  const server = await serve(here);
  const port = server.address().port;
  const browser = await chromium.launch();
  const mp4 = path.join(outDir, `${id}.mp4`);
  try {
    const page = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
    const errors = [];
    page.on('pageerror', (e) => errors.push(String(e)));
    await page.addInitScript((d) => (window.DATA = d), data);
    await page.goto(`http://127.0.0.1:${port}/scenes/${template}.html?capture`);
    await page.waitForFunction(() => typeof window.renderAt === 'function' && window.ready);
    await page.evaluate(() => window.ready);
    if (errors.length) throw new Error(errors.join('\n'));
    const length = seconds ?? (await page.evaluate(() => window.SCENE_DURATION));
    const frames = Math.round(length * FPS);
    const grab = (t, quality = 0.92) =>
      page.evaluate(
        ([time, q]) => {
          window.renderAt(time);
          return document.querySelector('canvas').toDataURL('image/jpeg', q).split(',')[1];
        },
        [t, quality],
      );

    if (only) {
      // Stills alone, for a quick look.
      const files = [];
      for (const [k, t] of only.entries()) {
        const file = `${id}-still-${k + 1}.jpg`;
        writeFileSync(path.join(outDir, file), Buffer.from(await grab(t, 0.85), 'base64'));
        files.push(file);
      }
      return { id, template, stills: files, problems: await page.evaluate(() => window.layoutProblems) };
    }

    const ffmpeg = spawn(
      'ffmpeg',
      [
        '-y', '-loglevel', 'error',
        '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-',
        '-f', 'lavfi', '-i', padFilter(PADS[template], length),
        '-c:v', 'libx264', '-preset', 'medium', '-crf', '23', '-pix_fmt', 'yuv420p', '-r', String(FPS),
        '-c:a', 'aac', '-b:a', '128k', '-shortest', '-movflags', '+faststart',
        mp4,
      ],
      { stdio: ['pipe', 'ignore', 'pipe'] },
    );
    let ffErr = '';
    ffmpeg.stderr.on('data', (d) => (ffErr += d));
    const done = new Promise((resolve, reject) =>
      ffmpeg.on('close', (c) => (c === 0 ? resolve() : reject(new Error(`ffmpeg ${c}: ${ffErr.slice(-800)}`)))),
    );
    for (let f = 0; f < frames; f++) {
      const jpg = Buffer.from(await grab(f / FPS), 'base64');
      if (!ffmpeg.stdin.write(jpg)) await new Promise((r) => ffmpeg.stdin.once('drain', r));
    }
    ffmpeg.stdin.end();
    await done;

    // Stills: a poster from the middle of the words, and three for the review.
    const stills = { poster: 7.5, frames: [4.5, 12.8, length - 1] };
    writeFileSync(path.join(outDir, `${id}-poster.jpg`), Buffer.from(await grab(stills.poster, 0.88), 'base64'));
    const frameFiles = [];
    for (const [k, t] of stills.frames.entries()) {
      const file = `${id}-frame-${k + 1}.jpg`;
      writeFileSync(path.join(outDir, file), Buffer.from(await grab(t, 0.85), 'base64'));
      frameFiles.push(file);
    }
    const problems = await page.evaluate(() => window.layoutProblems);
    const probe = JSON.parse(
      await run('ffprobe', ['-v', 'error', '-print_format', 'json', '-show_entries', 'stream=codec_type,width,height,r_frame_rate:format=duration,size', mp4]),
    );
    const video = probe.streams.find((s) => s.codec_type === 'video');
    const report = {
      id,
      template,
      video: `${id}.mp4`,
      poster: `${id}-poster.jpg`,
      frames: frameFiles,
      durationS: Number(Number(probe.format.duration).toFixed(2)),
      width: video?.width ?? 0,
      height: video?.height ?? 0,
      hasAudio: probe.streams.some((s) => s.codec_type === 'audio'),
      bytes: Number(probe.format.size),
      problems,
    };
    writeFileSync(path.join(outDir, `${id}.json`), JSON.stringify(report, null, 2));
    return report;
  } finally {
    await browser.close();
    server.close();
  }
}

// ---- Command line ----

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const arg = (name, fallback) => {
    const i = process.argv.indexOf(`--${name}`);
    return i > 0 ? process.argv[i + 1] : fallback;
  };
  const { chromium } = await import('playwright');
  const template = arg('template', 'dawn-window');
  const dataFile = arg('data');
  const report = await render({
    chromium,
    template,
    data: dataFile ? JSON.parse(readFileSync(dataFile, 'utf8')) : {},
    outDir: path.resolve(arg('out', 'out')),
    id: arg('id', template),
    seconds: arg('seconds') ? Number(arg('seconds')) : undefined,
  });
  console.log(JSON.stringify(report, null, 2));
}
