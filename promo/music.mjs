// The music under each promo video: a short, quiet piece written here in
// code, so every sound is our own and no licence is involved.
//
// Each scene has its own key, tempo, chords and lead (a soft piano or a music
// box). A deterministic melody is drawn from the chord tones, so the same
// scene always sounds the same. Laid out on the video's timing: a breath of
// pad, the melody while the lines appear, and a last held chord under the
// closing card.

const RATE = 48000;

/** Semitones from A4 to a frequency. */
const hz = (semi) => 440 * 2 ** (semi / 12);
/** 'C4', 'F#3', 'Bb4' to semitones from A4. */
function note(name) {
  const m = /^([A-G])([#b]?)(\d)$/.exec(name);
  if (!m) throw new Error(`bad note ${name}`);
  const base = { C: -9, D: -7, E: -5, F: -4, G: -2, A: 0, B: 2 }[m[1]];
  return base + (m[2] === '#' ? 1 : m[2] === 'b' ? -1 : 0) + (Number(m[3]) - 4) * 12;
}

/** Per scene: tempo, the lead's voice, four chords (low to high) and a motif seed. */
export const PIECES = {
  'dawn-window': {
    bpm: 72,
    lead: 'piano',
    chords: [
      ['C3', 'G3', 'E4', 'B4'],
      ['A2', 'E3', 'C4', 'G4'],
      ['F2', 'C3', 'A3', 'E4'],
      ['G2', 'D3', 'B3', 'D4'],
    ],
    end: ['C3', 'G3', 'E4', 'G4'],
    seed: 11,
  },
  'rain-window': {
    bpm: 66,
    lead: 'piano',
    chords: [
      ['A2', 'E3', 'C4', 'G4'],
      ['F2', 'C3', 'A3', 'E4'],
      ['C3', 'G3', 'E4', 'G4'],
      ['G2', 'D3', 'B3', 'D4'],
    ],
    end: ['F2', 'C3', 'A3', 'C4'],
    seed: 23,
  },
  'paper-boats': {
    bpm: 80,
    lead: 'musicbox',
    chords: [
      ['D3', 'A3', 'F#4', 'A4'],
      ['B2', 'F#3', 'D4', 'A4'],
      ['G2', 'D3', 'B3', 'F#4'],
      ['A2', 'E3', 'C#4', 'E4'],
    ],
    end: ['D3', 'A3', 'F#4', 'D5'],
    seed: 37,
  },
  'night-lights': {
    bpm: 64,
    lead: 'musicbox',
    chords: [
      ['G2', 'D3', 'B3', 'F#4'],
      ['E2', 'B2', 'G3', 'D4'],
      ['C3', 'G3', 'E4', 'G4'],
      ['D3', 'A3', 'F#4', 'A4'],
    ],
    end: ['G2', 'D3', 'B3', 'D4'],
    seed: 53,
  },
  'first-snow': {
    bpm: 60,
    lead: 'musicbox',
    chords: [
      ['E2', 'B2', 'G#3', 'D#4'],
      ['C#3', 'G#3', 'E4', 'B4'],
      ['A2', 'E3', 'C#4', 'G#4'],
      ['B2', 'F#3', 'D#4', 'F#4'],
    ],
    end: ['E3', 'B3', 'G#4', 'B4'],
    seed: 67,
  },
  'desk-lamp': {
    bpm: 70,
    lead: 'piano',
    chords: [
      ['F2', 'C3', 'A3', 'E4'],
      ['D2', 'A2', 'F3', 'C4'],
      ['Bb2', 'F3', 'D4', 'A4'],
      ['C3', 'G3', 'Bb3', 'E4'],
    ],
    end: ['F2', 'C3', 'A3', 'C4'],
    seed: 79,
  },
  'dusk-sea': {
    bpm: 62,
    lead: 'piano',
    chords: [
      ['Eb2', 'Bb2', 'G3', 'D4'],
      ['C3', 'G3', 'Eb4', 'Bb4'],
      ['Ab2', 'Eb3', 'C4', 'G4'],
      ['Bb2', 'F3', 'D4', 'F4'],
    ],
    end: ['Eb2', 'Bb2', 'G3', 'Bb3'],
    seed: 89,
  },
  'forest-light': {
    bpm: 76,
    lead: 'musicbox',
    chords: [
      ['A2', 'E3', 'C#4', 'G#4'],
      ['F#2', 'C#3', 'A3', 'E4'],
      ['D3', 'A3', 'F#4', 'A4'],
      ['E3', 'B3', 'G#4', 'B4'],
    ],
    end: ['A2', 'E3', 'C#4', 'E4'],
    seed: 97,
  },
};

function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Rhythms for one bar of four beats.
const RHYTHMS = [
  [1, 1, 2],
  [2, 1, 1],
  [1.5, 0.5, 2],
  [1, 0.5, 0.5, 2],
  [3, 1],
];

/** The melody: [start beat, length in beats, semitone] for each note. */
export function melody(piece, bars = 4) {
  const r = rng(piece.seed);
  const notes = [];
  let prev = null;
  for (let bar = 0; bar < bars; bar++) {
    // Chord tones and their octave above, in the lead's range.
    const tones = piece.chords[bar].slice(1).flatMap((n) => [note(n), note(n) + 12]).filter((s) => s >= -9 && s <= 12);
    const rhythm = bar === bars - 1 ? [2, 2] : RHYTHMS[Math.floor(r() * RHYTHMS.length)];
    let beat = bar * 4;
    for (const [k, len] of rhythm.entries()) {
      // Small steps sound calm: mostly the nearest chord tone that is not the
      // last note, now and then a leap. The last note lands on the home note.
      const near = (pool) => [...pool].sort((a, b) => Math.abs(a - (prev ?? 0)) - Math.abs(b - (prev ?? 0)));
      const choices = near(tones.filter((s) => s !== prev));
      let s = choices[r() < 0.8 ? Math.floor(r() * Math.min(2, choices.length)) : Math.floor(r() * choices.length)];
      if (bar === bars - 1 && k === rhythm.length - 1) {
        const root = note(piece.end[0]);
        s = near([root, root + 12, root + 24].filter((x) => x >= -9 && x <= 12))[0] ?? s;
      }
      notes.push([beat, len, s]);
      prev = s;
      beat += len;
    }
  }
  return notes;
}

/** Adds one struck note into [buf] at [at] seconds. */
function strike(buf, at, seconds, freq, gain, voice) {
  const start = Math.floor(at * RATE);
  const n = Math.min(buf.length - start, Math.floor((seconds + 2.5) * RATE));
  const partials =
    voice === 'musicbox'
      ? [
          [1, 1, 2.2],
          [2.76, 0.3, 5],
          [5.4, 0.12, 9],
        ]
      : [
          [1, 1, 1.4],
          [2, 0.45, 2.4],
          [3, 0.18, 3.6],
          [4, 0.08, 5],
          [5.02, 0.04, 6.5],
        ];
  for (let i = 0; i < n; i++) {
    const t = i / RATE;
    const attack = Math.min(1, t / (voice === 'musicbox' ? 0.002 : 0.006));
    // Damped when the note ends, the way a key is let go.
    const release = t > seconds ? Math.exp(-(t - seconds) * 6) : 1;
    let v = 0;
    for (const [ratio, amp, decay] of partials) v += amp * Math.sin(2 * Math.PI * freq * ratio * t) * Math.exp(-t * decay);
    buf[start + i] += v * gain * attack * release;
  }
}

/** Adds a soft, slowly swelling chord into [buf]. */
function pad(buf, at, seconds, freqs, gain) {
  const start = Math.floor(at * RATE);
  const n = Math.min(buf.length - start, Math.floor(seconds * RATE));
  const fade = Math.min(1.6, seconds / 3);
  for (let i = 0; i < n; i++) {
    const t = i / RATE;
    const env = Math.min(1, t / fade, (seconds - t) / fade);
    let v = 0;
    for (const [k, f] of freqs.entries()) {
      const wobble = 1 + 0.0015 * Math.sin(2 * Math.PI * (0.15 + k * 0.07) * t + k);
      v += (Math.sin(2 * Math.PI * f * wobble * t) + 0.25 * Math.sin(4 * Math.PI * f * wobble * t)) / (1 + k * 0.4);
    }
    buf[start + i] += v * gain * env * env;
  }
}

/** A small room: four combs and two all-passes (after Schroeder), wet only. */
function reverb(dry, spread) {
  const out = new Float32Array(dry.length);
  const combs = [1116, 1188, 1277, 1356].map((d) => ({ d: d + spread, buf: new Float32Array(d + spread), i: 0, lp: 0 }));
  for (let i = 0; i < dry.length; i++) {
    let s = 0;
    for (const c of combs) {
      const y = c.buf[c.i];
      c.lp = y * 0.6 + c.lp * 0.4;
      c.buf[c.i] = dry[i] + c.lp * 0.82;
      c.i = (c.i + 1) % c.d;
      s += y;
    }
    out[i] = s / 4;
  }
  for (const d of [556 + spread, 441 + spread]) {
    const buf = new Float32Array(d);
    let j = 0;
    for (let i = 0; i < out.length; i++) {
      const b = buf[j];
      const y = -out[i] + b;
      buf[j] = out[i] + b * 0.5;
      j = (j + 1) % d;
      out[i] = y;
    }
  }
  return out;
}

/** One-pole low-pass, to take the edge off. */
function soften(buf, cutoff) {
  const a = Math.exp((-2 * Math.PI * cutoff) / RATE);
  let y = 0;
  for (let i = 0; i < buf.length; i++) buf[i] = y = buf[i] * (1 - a) + y * a;
}

/**
 * The piece for [template], [seconds] long, laid out on the scene timing:
 * the pad from the start, the melody from [from] for four bars, then the
 * last chord until the end. Returns stereo samples, left and right.
 */
export function compose(template, seconds, { from = 1.2, endAt = 14.6 } = {}) {
  const piece = PIECES[template];
  if (!piece) throw new Error(`no music for ${template}`);
  const n = Math.floor(seconds * RATE);
  const lead = new Float32Array(n);
  const bed = new Float32Array(n);
  // Fit four bars between [from] and the closing card, near the scene's own tempo.
  const beat = Math.min(60 / piece.bpm, (endAt - from) / 16);

  pad(bed, 0, from + 0.6, piece.chords[0].map((x) => hz(note(x))), 0.05);
  for (const [bar, chord] of piece.chords.entries()) {
    const at = from + bar * 4 * beat;
    pad(bed, Math.max(0, at - 0.3), 4 * beat + 0.6, chord.map((x) => hz(note(x))), 0.05);
    // A low bass note struck on each bar.
    strike(lead, at, 4 * beat, hz(note(chord[0])), 0.11, 'piano');
  }
  const last = from + 16 * beat;
  pad(bed, last - 0.3, seconds - last + 0.3, piece.end.map((x) => hz(note(x))), 0.055);
  for (const [k, x] of piece.end.entries()) strike(lead, last + k * 0.09, seconds - last, hz(note(x)), 0.07, piece.lead);

  const up = piece.lead === 'musicbox' ? 12 : 0;
  for (const [b, len, s] of melody(piece)) {
    strike(lead, from + b * beat, len * beat, hz(s + up), piece.lead === 'musicbox' ? 0.16 : 0.2, piece.lead);
  }

  soften(bed, 1400);
  soften(lead, piece.lead === 'musicbox' ? 5200 : 3800);
  const mix = new Float32Array(n);
  for (let i = 0; i < n; i++) mix[i] = bed[i] + lead[i];
  const wetL = reverb(mix, 0);
  const wetR = reverb(mix, 23);
  const left = new Float32Array(n);
  const right = new Float32Array(n);
  let peak = 0;
  for (let i = 0; i < n; i++) {
    left[i] = mix[i] * 0.75 + wetL[i] * 0.45;
    right[i] = mix[i] * 0.75 + wetR[i] * 0.45;
    peak = Math.max(peak, Math.abs(left[i]), Math.abs(right[i]));
  }
  // Soft but clear on a phone: peaks at about -2 dB, faded in and out.
  const scale = peak > 0 ? 0.8 / peak : 0;
  const fadeIn = 1.0 * RATE;
  const fadeOut = 2.2 * RATE;
  for (let i = 0; i < n; i++) {
    const env = Math.min(1, i / fadeIn, (n - i) / fadeOut);
    left[i] *= scale * env;
    right[i] *= scale * env;
  }
  return { rate: RATE, left, right };
}

/** 16-bit stereo WAV bytes. */
export function wav({ rate, left, right }) {
  const n = left.length;
  const out = Buffer.alloc(44 + n * 4);
  out.write('RIFF', 0);
  out.writeUInt32LE(36 + n * 4, 4);
  out.write('WAVEfmt ', 8);
  out.writeUInt32LE(16, 16);
  out.writeUInt16LE(1, 20);
  out.writeUInt16LE(2, 22);
  out.writeUInt32LE(rate, 24);
  out.writeUInt32LE(rate * 4, 28);
  out.writeUInt16LE(4, 32);
  out.writeUInt16LE(16, 34);
  out.write('data', 36);
  out.writeUInt32LE(n * 4, 40);
  const clip = (v) => Math.round(Math.max(-1, Math.min(1, v)) * 32767);
  for (let i = 0; i < n; i++) {
    out.writeInt16LE(clip(left[i]), 44 + i * 4);
    out.writeInt16LE(clip(right[i]), 46 + i * 4);
  }
  return out;
}
