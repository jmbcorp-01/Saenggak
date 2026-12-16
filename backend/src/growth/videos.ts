import type {
  AutoSettings,
  RenderChecks,
  ScriptWriter,
  Video,
  VideoBrief,
  VideoPublisher,
  VideoReview,
  VideoReviewer,
  VideoStore,
} from '../services/videoPorts.js';
import { TEMPLATE_NAMES, TEMPLATES } from '../services/videoPorts.js';
import { koreaDay, newLinkCode, nextEveningSlot } from './codes.js';

/**
 * Promo videos, day by day:
 *   1. briefVideos (the morning render job asks): today's scripts, one per template in turn
 *   2. the renderer (promo/daily.mjs) turns each into video and uploads it
 *   3. recordRender: saves the result, reviews and scores it, and approves it on
 *      its own only when an admin turned that on and it passes the bar
 *   4. publishDueVideos (hourly): posts approved videos to the connected accounts
 * A video goes out only after an admin's approval or, with auto-posting on,
 * a passing score with no blockers.
 */

export const TAGLINE = '하루 한 생각, 당신의 손으로';
export const VIDEO_PREFIX = 'photos/promo/videos/';
const FALLBACK_QUESTION = '오늘 마음에 남은 한 장면은?';

/** Days since 2026-01-01, so templates and personas turn over day by day. */
const dayNumber = (day: string) => Math.floor((Date.parse(`${day}T00:00:00Z`) - Date.UTC(2026, 0, 1)) / 86_400_000);

export async function briefVideos(
  deps: { store: VideoStore; writer: ScriptWriter },
  now: Date,
  count: number,
): Promise<VideoBrief[]> {
  const day = koreaDay(now);
  const existing = await deps.store.videosForDay(day);
  const question = await deps.store.questionFor(day);
  const personas = await deps.store.activePersonas();
  const avoid = existing.flatMap((v) => v.script.lines);
  const base = dayNumber(day) * Math.max(1, count);
  for (let k = existing.length; k < count; k++) {
    const template = TEMPLATE_NAMES[(base + k) % TEMPLATE_NAMES.length]!;
    const persona = personas.length ? personas[(base + k) % personas.length]! : null;
    try {
      const s = await deps.writer.videoScript({ template, mood: TEMPLATES[template], question, persona, avoid: [...avoid] });
      if (s.lines.length < 2) throw new Error('script too short');
      avoid.push(...s.lines);
      await deps.store.addVideo({
        day,
        template,
        personaId: persona?.id ?? null,
        script: { lines: s.lines, question: question ?? (s.question || FALLBACK_QUESTION), tagline: TAGLINE },
        caption: s.caption,
        linkCode: newLinkCode('v'),
      });
    } catch (e) {
      console.error('video script failed', template, e);
    }
  }
  const all = await deps.store.videosForDay(day);
  return all.filter((v) => v.status === 'brief').map((v) => ({ id: v.id, template: v.template, data: v.script }));
}

const PART_WEIGHTS: Record<string, number> = { hook: 0.25, warmth: 0.25, clarity: 0.2, brand: 0.15, safety: 0.15 };

/** What keeps a video from going out on its own, from the renderer's measurements alone. */
export function checkBlockers(c: Partial<RenderChecks>): string[] {
  const out: string[] = [];
  if (!(Number(c.durationS) >= 10 && Number(c.durationS) <= 60)) out.push('length');
  if (c.width !== 1080 || c.height !== 1920) out.push('size');
  if (!c.hasAudio) out.push('audio');
  if (!(Number(c.bytes) > 0 && Number(c.bytes) < 100 * 1024 * 1024)) out.push('file_size');
  if ((c.problems ?? []).length > 0) out.push('layout');
  return out;
}

/**
 * The score out of 100: 20 for passing every automatic check, 80 from the
 * review's parts. Low safety or clarity blocks posting whatever the score.
 */
export function scoreVideo(checks: Partial<RenderChecks>, review: { parts: Record<string, number>; notes: string } | null): VideoReview {
  const blockers = checkBlockers(checks);
  if (!review) return { score: 0, blockers: [...blockers, 'review'], parts: {}, notes: '' };
  const weighted = Object.entries(PART_WEIGHTS).reduce((sum, [k, w]) => sum + (review.parts[k] ?? 0) * w, 0);
  if ((review.parts.safety ?? 0) < 7) blockers.push('safety');
  if ((review.parts.clarity ?? 0) < 5) blockers.push('readability');
  const score = Math.round((checkBlockers(checks).length === 0 ? 20 : 0) + (weighted / 10) * 80);
  return { score, blockers, parts: review.parts, notes: review.notes };
}

export type RenderResult =
  | { id: string; videoKey: string; posterKey: string; frameKeys: string[]; checks: RenderChecks }
  | { id: string; error: string };

/**
 * The renderer finished one video: saves it, reviews it, and approves it
 * for the next evening slot if auto-posting is on and it passes.
 */
export async function recordRender(
  deps: { store: VideoStore; reviewer: VideoReviewer; readFrame: (key: string) => Promise<Uint8Array> },
  r: RenderResult,
  now: Date,
): Promise<{ saved: boolean; score?: number; auto?: boolean }> {
  if ('error' in r) return { saved: await deps.store.markRendered(r.id, { error: r.error.slice(0, 500) }) };
  const keys = [r.videoKey, r.posterKey, ...r.frameKeys];
  if (!keys.every((k) => k.startsWith(`${VIDEO_PREFIX}${r.id}/`) && !k.includes('..'))) throw new Error('bad keys');
  const saved = await deps.store.markRendered(r.id, r);
  if (!saved) return { saved };
  const video = await deps.store.video(r.id);
  let review: { parts: Record<string, number>; notes: string } | null = null;
  try {
    const frames = await Promise.all(r.frameKeys.slice(0, 3).map(deps.readFrame));
    review = await deps.reviewer.review({ script: video!.script, caption: video!.caption, frames });
  } catch (e) {
    console.error('video review failed', r.id, e);
  }
  const scored = scoreVideo(r.checks, review);
  await deps.store.saveReview(r.id, scored);
  const settings = await deps.store.autoSettings();
  const auto =
    settings.enabled &&
    scored.blockers.length === 0 &&
    scored.score >= settings.threshold &&
    (await deps.store.autoApprove(r.id, nextEveningSlot(now).toISOString(), settings.perDay));
  return { saved, score: scored.score, auto };
}

export function videoCaption(v: Pick<Video, 'caption' | 'linkCode'>, site: string): string {
  return `${v.caption.trim()}\n\n${site}/i/${v.linkCode}`;
}

/**
 * An account can take minutes (Instagram and Threads process the video first), so one
 * is started only with this much of the job's time left.
 */
export const START_MARGIN_MS = 330_000;

/** A title for YouTube: the first line, marked as a Short. */
export function videoTitle(v: Pick<Video, 'script'>): string {
  const first = v.script.lines[0] ?? v.script.question;
  return `${first.slice(0, 80)} #shorts`;
}

/**
 * Every hour, and on [지금 올리기]: posts approved videos whose time has come to the
 * chosen, connected accounts. Each account's post is saved as soon as it is made, and no
 * account is started when too little time is left; a video cut short stays approved and
 * the next run posts only to the accounts it is missing. So a job that runs out of time,
 * or is run again, never posts the same video twice.
 */
export async function publishDueVideos(deps: {
  store: VideoStore;
  publishers: VideoPublisher[];
  settings: AutoSettings;
  /** https://saenggak.app */
  site: string;
  /** Milliseconds left to this run; no account is started with less than START_MARGIN_MS left. */
  timeLeft?: () => number;
}): Promise<{ posted: number; failed: number; waiting: number }> {
  const report = { posted: 0, failed: 0, waiting: 0 };
  const chosen = deps.publishers.filter((p) => deps.settings.channels.includes(p.channel));
  if (chosen.length === 0) {
    report.waiting = (await deps.store.dueVideos(5)).length;
    return report;
  }
  const due = await deps.store.dueVideos(5);
  for (const v of due) {
    if (!v.videoKey) continue;
    const posted = { ...v.posted };
    const errors: string[] = [];
    let cut = false;
    for (const p of chosen) {
      if (posted[p.channel]) continue;
      if (deps.timeLeft && deps.timeLeft() < START_MARGIN_MS) {
        cut = true;
        break;
      }
      try {
        posted[p.channel] = await p.publishVideo({
          videoUrl: `${deps.site}/${v.videoKey}`,
          caption: videoCaption(v, deps.site),
          title: videoTitle(v),
        });
        await deps.store.saveVideoProgress(v.id, posted);
      } catch (e) {
        console.error('video publish failed', p.channel, v.id, e);
        errors.push(`${p.channel}: ${e instanceof Error ? e.message : String(e)}`.slice(0, 300));
      }
    }
    if (cut) {
      // Left approved: the next run (after the claim runs out) posts the rest.
      console.log('video publish cut short', v.id, Object.keys(posted));
      report.waiting++;
      continue;
    }
    await deps.store.markVideoPosted(v.id, posted, errors.length ? errors.join('; ') : null);
    if (errors.length) report.failed++;
    else report.posted++;
  }
  return report;
}
