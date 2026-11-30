// Shared runtime for Saenggak's promo scenes.
//
// Every scene draws one frame on a 1080x1920 canvas from a time in seconds,
// with no timers and no randomness that is not seeded, so the same time
// always gives the same picture. Opened in a browser, a scene plays on its
// own; the renderer (../render.mjs) instead calls window.renderAt(t) frame by
// frame and reads the canvas.
//
// The look is hand drawn: outlines wobble a little and redraw 8 times a
// second ("boiling" lines), and a film grain sits over everything.

export const W = 1080;
export const H = 1920;
export const FPS = 30;

/** Where text may go: clear of the top bar and the caption and buttons that
 * Shorts, Reels and TikTok draw over the bottom and right of a video. */
export const SAFE = { top: 250, bottom: H - 440, left: 96, right: W - 150 };

export const SERIF = '"Noto Serif CJK KR", "Noto Serif KR", "Nanum Myeongjo", serif';
export const SANS = '"Noto Sans CJK KR", "Noto Sans KR", "NotoSansKR", sans-serif';

export const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const lerp = (a, b, k) => a + (b - a) * k;
/** 0 before [a], 1 after [b], eased between. */
export const span = (t, a, b) => ease(clamp((t - a) / (b - a)));
export const ease = (k) => (k < 0.5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2);
export const easeOut = (k) => 1 - Math.pow(1 - k, 3);

/** A seeded random source (mulberry32). */
export function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Mixes two '#rrggbb' colours. */
export function mix(c1, c2, k) {
  const a = parseInt(c1.slice(1), 16);
  const b = parseInt(c2.slice(1), 16);
  const ch = (x, s) => Math.round(lerp((x >> s) & 255, (b >> s) & 255, k));
  const r = ch(a, 16);
  const g = ch(a, 8);
  const bl = ch(a, 0);
  return `rgb(${r},${g},${bl})`;
}

/** Which of the 8-a-second line drawings is showing at [t]. */
export const boil = (t) => Math.floor(t * 8);

/** A wobbly line through [points], as a hand would draw it. */
export function sketch(ctx, points, t, { wobble = 3, seed = 1, close = false } = {}) {
  const r = rng(seed * 997 + boil(t) * 131);
  ctx.beginPath();
  points.forEach(([x, y], k) => {
    const jx = x + (r() - 0.5) * wobble;
    const jy = y + (r() - 0.5) * wobble;
    if (k === 0) ctx.moveTo(jx, jy);
    else ctx.lineTo(jx, jy);
  });
  if (close) ctx.closePath();
}

/** Points along a rectangle's edges, for sketch(). */
export function rectPoints(x, y, w, h, step = 40) {
  const pts = [];
  for (let i = 0; i <= w; i += step) pts.push([x + i, y]);
  for (let i = 0; i <= h; i += step) pts.push([x + w, y + i]);
  for (let i = w; i >= 0; i -= step) pts.push([x + i, y + h]);
  for (let i = h; i >= 0; i -= step) pts.push([x, y + i]);
  return pts;
}

// ---- Text ----

const problems = [];
/** Layout problems the renderer reports: text too wide, too many lines, outside the safe area. */
export function report(kind, detail) {
  if (!problems.some((p) => p.kind === kind && p.detail === detail)) problems.push({ kind, detail });
}

/**
 * Breaks [text] into lines no wider than [max]: at spaces where it can, and
 * between Hangul syllables where a word alone is too long.
 */
export function wrap(ctx, text, max) {
  const lines = [];
  for (const para of String(text).split('\n')) {
    let line = '';
    for (const word of para.split(/(\s+)/)) {
      const next = line + word;
      if (ctx.measureText(next.trim()).width <= max || line.trim() === '') {
        line = next;
        // A single word wider than the line: break inside it.
        while (ctx.measureText(line.trim()).width > max && line.trim().length > 1) {
          let cut = line.length - 1;
          while (cut > 1 && ctx.measureText(line.slice(0, cut).trim()).width > max) cut--;
          lines.push(line.slice(0, cut).trim());
          line = line.slice(cut);
        }
      } else {
        lines.push(line.trim());
        line = word.trimStart();
      }
    }
    if (line.trim()) lines.push(line.trim());
  }
  return lines;
}

/**
 * Writes [text] as if by hand: each character fades and settles in turn as
 * [k] goes from 0 to 1. Returns the height used. Reports text that needs
 * more than [maxLines] lines or leaves the safe area.
 */
export function handwrite(ctx, text, x, y, k, opts = {}) {
  const {
    size = 64,
    font = SERIF,
    weight = 500,
    color = '#2b2622',
    align = 'center',
    lineHeight = 1.55,
    maxWidth = SAFE.right - SAFE.left,
    maxLines = 4,
    glow = null,
    seed = 7,
    name = 'text',
  } = opts;
  ctx.save();
  ctx.font = `${weight} ${size}px ${font}`;
  ctx.textBaseline = 'alphabetic';
  // Centred text must fit on both sides of x, and the safe area is not centred.
  const room = align === 'center' ? Math.min(maxWidth, 2 * Math.min(x - SAFE.left, SAFE.right - x)) : maxWidth;
  const lines = wrap(ctx, text, room);
  if (lines.length > maxLines) report('too_many_lines', `${name}: ${lines.length} lines`);
  const total = lines.reduce((n, l) => n + [...l].length, 0) || 1;
  const r = rng(seed);
  let shown = k * (total + 6);
  let row = 0;
  for (const line of lines) {
    const chars = [...line];
    const width = ctx.measureText(line).width;
    let cx = align === 'center' ? x - width / 2 : x;
    const cy = y + row * size * lineHeight;
    if (cx < SAFE.left - 1 || cx + width > SAFE.right + 1 || cy - size < SAFE.top || cy > SAFE.bottom) {
      report('outside_safe_area', `${name}: "${line}"`);
    }
    for (const ch of chars) {
      const a = clamp(shown / 6);
      shown -= 1;
      const jx = (r() - 0.5) * 2;
      const jy = (r() - 0.5) * 3;
      if (a > 0) {
        ctx.globalAlpha = a;
        if (glow) {
          ctx.shadowColor = glow;
          ctx.shadowBlur = 24;
        }
        ctx.fillStyle = color;
        ctx.fillText(ch, cx + jx, cy + jy + (1 - easeOut(a)) * 14);
      }
      cx += ctx.measureText(ch).width;
    }
    row++;
  }
  ctx.restore();
  return lines.length * size * lineHeight;
}

// ---- Texture ----

let grainTiles = null;
/** Film grain: 6 seeded noise tiles, a different one each frame. */
export function grain(ctx, t, amount = 0.07) {
  if (!grainTiles) {
    grainTiles = [];
    for (let i = 0; i < 6; i++) {
      const c = document.createElement('canvas');
      c.width = 270;
      c.height = 480;
      const g = c.getContext('2d');
      const img = g.createImageData(c.width, c.height);
      const r = rng(4242 + i);
      for (let p = 0; p < img.data.length; p += 4) {
        const v = Math.floor(r() * 255);
        img.data[p] = img.data[p + 1] = img.data[p + 2] = v;
        img.data[p + 3] = 255;
      }
      g.putImageData(img, 0, 0);
      grainTiles.push(c);
    }
  }
  ctx.save();
  ctx.globalAlpha = amount;
  ctx.globalCompositeOperation = 'overlay';
  ctx.imageSmoothingEnabled = false;
  ctx.drawImage(grainTiles[Math.floor(t * FPS) % grainTiles.length], 0, 0, W, H);
  ctx.restore();
}

export function vignette(ctx, strength = 0.45) {
  const g = ctx.createRadialGradient(W / 2, H / 2, H * 0.25, W / 2, H / 2, H * 0.75);
  g.addColorStop(0, 'rgba(0,0,0,0)');
  g.addColorStop(1, `rgba(0,0,0,${strength})`);
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, W, H);
}

// ---- The closing card ----

/**
 * The last seconds of every scene: warm paper, the app's name, the line
 * people can say back, and where to get it. [k] runs from 0 to 1.
 */
export function endCard(ctx, t, k, data) {
  if (k <= 0) return;
  ctx.save();
  ctx.globalAlpha = k;
  ctx.fillStyle = '#f4efe6';
  ctx.fillRect(0, 0, W, H);
  ctx.strokeStyle = 'rgba(60,50,40,0.18)';
  ctx.lineWidth = 2;
  for (let i = 0; i < 18; i++) {
    sketch(ctx, [[120, 620 + i * 52], [W - 120, 620 + i * 52]], t, { wobble: 2, seed: 50 + i });
    ctx.stroke();
  }
  ctx.restore();
  const a = span(k, 0.2, 1);
  ctx.save();
  ctx.globalAlpha = a;
  ctx.fillStyle = '#c8452c';
  ctx.beginPath();
  ctx.arc(W / 2, 620, 10, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();
  handwrite(ctx, '생각', W / 2, 820, span(k, 0.15, 0.6), { size: 150, weight: 700, color: '#2b2622', name: 'end title', seed: 3 });
  handwrite(ctx, data.tagline || '하루 한 생각, 당신의 손으로', W / 2, 960, span(k, 0.35, 0.85), {
    size: 52,
    color: '#5a4f45',
    name: 'tagline',
    seed: 4,
  });
  ctx.save();
  ctx.globalAlpha = span(k, 0.6, 1);
  ctx.font = `500 40px ${SANS}`;
  ctx.textAlign = 'center';
  ctx.fillStyle = '#5a4f45';
  ctx.fillText(data.cta || 'App Store · Google Play에서 "생각"', W / 2, 1220);
  ctx.font = `700 44px ${SANS}`;
  ctx.fillStyle = '#2b2622';
  ctx.fillText('saenggak.app', W / 2, 1290);
  ctx.restore();
}

// ---- Wiring ----

/** Default words, so a scene opened by itself shows something. */
export const SAMPLE = {
  lines: ['퇴근길 버스 창에 비친 얼굴이', '오늘따라 조금 낯설었다.', '그래도 수고했다고, 말해 주고 싶었다.'],
  question: '오늘 나에게 해 주고 싶은 말은?',
  tagline: '하루 한 생각, 당신의 손으로',
};

/**
 * Makes [draw](ctx, t, data) the scene. Sets window.SCENE_DURATION,
 * window.renderAt(t) and window.ready, and plays it when opened directly.
 */
export function scene(duration, draw) {
  const canvas = document.querySelector('canvas');
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext('2d');
  const data = () => ({ ...SAMPLE, ...(window.DATA || {}) });
  window.SCENE_DURATION = duration;
  window.layoutProblems = problems;
  window.renderAt = (t) => {
    ctx.save();
    ctx.clearRect(0, 0, W, H);
    draw(ctx, t, data());
    ctx.restore();
  };
  window.ready = Promise.all([
    document.fonts.load(`500 64px ${SERIF}`, '생각한줄'),
    document.fonts.load(`700 64px ${SANS}`, '생각한줄'),
  ]).then(() => document.fonts.ready);
  if (!new URLSearchParams(location.search).has('capture')) {
    window.ready.then(() => {
      const start = performance.now();
      const tick = () => {
        window.renderAt(((performance.now() - start) / 1000) % duration);
        requestAnimationFrame(tick);
      };
      tick();
    });
  }
}

// ---- The words every scene tells ----

/** When the words appear, in seconds, for an 18-second scene. */
export const TIMING = { linesFrom: 1.6, perLine: 2.6, questionAt: 11.6, endAt: 14.6, length: 18 };

/**
 * The scene's lines one after another, then the day's question, in the
 * scene's own colours. [top] is where the first line sits.
 */
export function story(
  ctx,
  t,
  data,
  { color = '#2b2622', glow = null, top = 640, size = 62, label = '#8a7d70', maxWidth = SAFE.right - SAFE.left } = {},
) {
  const T = TIMING;
  const lines = (data.lines || []).slice(0, 4);
  if ((data.lines || []).length > 4) report('too_many_lines', `script: ${data.lines.length} lines`);
  const fadeLines = 1 - span(t, T.questionAt - 0.9, T.questionAt - 0.1);
  if (fadeLines > 0) {
    ctx.save();
    ctx.globalAlpha = fadeLines;
    let y = top;
    lines.forEach((line, i) => {
      const from = T.linesFrom + i * T.perLine;
      const h = handwrite(ctx, line, W / 2, y, span(t, from, from + T.perLine * 0.8), {
        size,
        color,
        glow,
        maxLines: 2,
        maxWidth,
        seed: 11 + i,
        name: `line ${i + 1}`,
      });
      y += h + size * 0.5;
    });
    if (y > SAFE.bottom) report('outside_safe_area', 'lines run past the safe area');
    ctx.restore();
  }
  if (data.question && t > T.questionAt - 0.2) {
    const out = 1 - span(t, T.endAt + 0.4, T.endAt + 1.0);
    ctx.save();
    ctx.globalAlpha = span(t, T.questionAt - 0.2, T.questionAt + 0.6) * out;
    ctx.font = `500 38px ${SANS}`;
    ctx.textAlign = 'center';
    ctx.fillStyle = label;
    ctx.fillText('오늘의 질문', W / 2, top + 40);
    ctx.restore();
    ctx.save();
    ctx.globalAlpha = out;
    handwrite(ctx, data.question, W / 2, top + 170, span(t, T.questionAt, T.questionAt + 2.2), {
      size: size + 8,
      weight: 600,
      color,
      glow,
      maxLines: 3,
      maxWidth,
      seed: 31,
      name: 'question',
    });
    ctx.restore();
  }
}
