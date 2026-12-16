import { AuroraRepository } from './repository.js';
import {
  DEFAULT_AUTO,
  VIDEO_CHANNELS,
  type AutoSettings,
  type RenderChecks,
  type Video,
  type VideoDecision,
  type VideoReview,
  type VideoScript,
  type VideoStatus,
  type VideoStore,
} from './videoPorts.js';

const json = <T>(v: unknown, fallback: T): T => {
  try {
    const o: unknown = typeof v === 'string' ? JSON.parse(v) : v;
    return (o ?? fallback) as T;
  } catch {
    return fallback;
  }
};

const COLUMNS = `v.id::text, v.day::text, v.template, p.name AS persona_name, v.script::text, v.caption, v.status,
       v.video_key, v.poster_key, v.frame_keys::text, v.checks::text, v.score, v.review::text, v.auto, v.link_code,
       v.scheduled_for::text, v.posted::text, v.error, v.created_at::text,
       (SELECT count(*) FROM link_clicks c WHERE c.code = v.link_code) AS clicks,
       (SELECT count(*) FROM signup_sources s WHERE s.code = v.link_code) AS signups`;
const FROM = `promo_videos v LEFT JOIN personas p ON p.id = v.persona_id`;

/** How long a posting run holds the videos it took. Longer than the job may run (15 minutes). */
const CLAIM_MINUTES = 20;

const video = (r: Record<string, unknown>): Video => ({
  id: r.id as string,
  day: r.day as string,
  template: r.template as string,
  personaName: (r.persona_name as string | null) ?? null,
  script: json<VideoScript>(r.script, { lines: [], question: '', tagline: '' }),
  caption: r.caption as string,
  status: r.status as VideoStatus,
  videoKey: (r.video_key as string | null) ?? null,
  posterKey: (r.poster_key as string | null) ?? null,
  frameKeys: json<string[]>(r.frame_keys, []),
  checks: json<Partial<RenderChecks>>(r.checks, {}),
  score: r.score === null || r.score === undefined ? null : Number(r.score),
  review: json<VideoReview | null>(r.review, null),
  auto: Boolean(r.auto),
  linkCode: r.link_code as string,
  scheduledFor: (r.scheduled_for as string | null) ?? null,
  posted: json<Record<string, string>>(r.posted, {}),
  error: (r.error as string | null) ?? null,
  createdAt: r.created_at as string,
  clicks: Number(r.clicks),
  signups: Number(r.signups),
});

/** Cleans settings from the console or the table. */
export function cleanSettings(raw: unknown): AutoSettings {
  const o = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  const n = (v: unknown, lo: number, hi: number, d: number) => (Number.isInteger(v) ? Math.min(hi, Math.max(lo, v as number)) : d);
  return {
    enabled: o.enabled === true,
    threshold: n(o.threshold, 50, 100, DEFAULT_AUTO.threshold),
    perDay: n(o.perDay, 1, 5, DEFAULT_AUTO.perDay),
    channels: Array.isArray(o.channels)
      ? VIDEO_CHANNELS.filter((c) => (o.channels as unknown[]).includes(c))
      : [...DEFAULT_AUTO.channels],
  };
}

export class AuroraVideoRepository extends AuroraRepository implements VideoStore {
  async questionFor(day: string): Promise<string | null> {
    const [r] = await this.query(
      `SELECT text_ko FROM daily_questions WHERE day = CAST(:d AS date) ORDER BY status = 'approved' DESC LIMIT 1`,
      { d: day },
    );
    return (r?.text_ko as string | undefined) ?? null;
  }

  async activePersonas() {
    const rows = await this.query(
      `SELECT id::text, name, description, why FROM personas WHERE status = 'active' ORDER BY created_at LIMIT 20`,
    );
    return rows.map((r) => ({ id: r.id as string, name: r.name as string, description: r.description as string, why: r.why as string }));
  }

  async videosForDay(day: string): Promise<Video[]> {
    const rows = await this.query(`SELECT ${COLUMNS} FROM ${FROM} WHERE v.day = CAST(:d AS date) ORDER BY v.created_at`, { d: day });
    return rows.map(video);
  }

  async addVideo(v: { day: string; template: string; personaId: string | null; script: VideoScript; caption: string; linkCode: string }) {
    const [r] = await this.query(
      `WITH code AS (INSERT INTO link_codes (code, channel, label, persona_id)
                     VALUES (:code, 'video', 'promo video', CAST(:persona AS uuid)))
       INSERT INTO promo_videos (day, template, persona_id, script, caption, link_code)
       VALUES (CAST(:day AS date), :template, CAST(:persona AS uuid), CAST(:script AS jsonb), :caption, :code)
       RETURNING id::text`,
      {
        day: v.day,
        template: v.template,
        persona: v.personaId,
        script: JSON.stringify(v.script),
        caption: v.caption,
        code: v.linkCode,
      },
    );
    return r!.id as string;
  }

  async video(id: string): Promise<Video | null> {
    const [r] = await this.query(`SELECT ${COLUMNS} FROM ${FROM} WHERE v.id = :id::uuid`, { id });
    return r ? video(r) : null;
  }

  async markRendered(
    id: string,
    r: { videoKey: string; posterKey: string; frameKeys: string[]; checks: RenderChecks } | { error: string },
  ): Promise<boolean> {
    const rows =
      'error' in r
        ? await this.query(
            `UPDATE promo_videos SET status = 'failed', error = :err WHERE id = :id::uuid AND status = 'brief' RETURNING id`,
            { id, err: r.error },
          )
        : await this.query(
            `UPDATE promo_videos SET status = 'rendered', video_key = :v, poster_key = :p,
                    frame_keys = CAST(:f AS jsonb), checks = CAST(:c AS jsonb), error = NULL
             WHERE id = :id::uuid AND status = 'brief' RETURNING id`,
            { id, v: r.videoKey, p: r.posterKey, f: JSON.stringify(r.frameKeys), c: JSON.stringify(r.checks) },
          );
    return rows.length > 0;
  }

  async saveReview(id: string, review: VideoReview): Promise<void> {
    await this.query(`UPDATE promo_videos SET score = :s, review = CAST(:r AS jsonb) WHERE id = :id::uuid`, {
      id,
      s: review.score,
      r: JSON.stringify(review),
    });
  }

  async autoApprove(id: string, scheduledFor: string, perDay: number): Promise<boolean> {
    // One statement, so two renders finishing together cannot both slip under the limit.
    const rows = await this.query(
      `UPDATE promo_videos SET status = 'approved', auto = true, scheduled_for = CAST(:at AS timestamptz), decided_at = now()
       WHERE id = :id::uuid AND status = 'rendered'
         AND (SELECT count(*) FROM promo_videos x WHERE x.auto AND x.day = promo_videos.day) < :n
       RETURNING id`,
      { id, at: scheduledFor, n: perDay },
    );
    return rows.length > 0;
  }

  async videos(statuses: VideoStatus[], limit: number): Promise<Video[]> {
    const rows = await this.query(
      `SELECT ${COLUMNS} FROM ${FROM} WHERE v.status = ANY (string_to_array(:st, ','))
       ORDER BY v.day DESC, coalesce(v.score, -1) DESC, v.created_at DESC LIMIT :limit`,
      { st: statuses.join(','), limit },
    );
    return rows.map(video);
  }

  async decide(id: string, adminId: string, d: VideoDecision & { slot: string }): Promise<boolean> {
    const rows = await this.query(
      `WITH done AS (
         UPDATE promo_videos SET
           status = CASE WHEN :approve THEN 'approved' ELSE 'skipped' END,
           caption = coalesce(CAST(:caption AS text), caption),
           scheduled_for = CASE WHEN :approve THEN coalesce(CAST(:at AS timestamptz), CAST(:slot AS timestamptz)) END,
           auto = false, error = NULL, decided_by = :admin::uuid, decided_at = now()
         WHERE id = :id::uuid AND status IN ('rendered', 'approved', 'failed') AND video_key IS NOT NULL
         RETURNING id
       ), logged AS (
         INSERT INTO admin_actions (admin_id, action, target_id)
         SELECT :admin::uuid, CASE WHEN :approve THEN 'video_approve' ELSE 'video_skip' END, id FROM done
       )
       SELECT id::text FROM done`,
      { id, admin: adminId, approve: d.approve, caption: d.caption ?? null, at: d.scheduledFor ?? null, slot: d.slot },
    );
    return rows.length > 0;
  }

  async mark(id: string, adminId: string, status: 'posted' | 'rendered'): Promise<boolean> {
    const from = status === 'posted' ? `('rendered', 'approved', 'failed')` : `('approved', 'failed', 'skipped')`;
    const rows = await this.query(
      `WITH done AS (
         UPDATE promo_videos SET status = :s, decided_by = :admin::uuid, decided_at = now(),
                scheduled_for = CASE WHEN :s = 'rendered' THEN NULL ELSE scheduled_for END
         WHERE id = :id::uuid AND status IN ${from} AND video_key IS NOT NULL
         RETURNING id
       ), logged AS (
         INSERT INTO admin_actions (admin_id, action, target_id) SELECT :admin::uuid, 'video_' || :s, id FROM done
       )
       SELECT id::text FROM done`,
      { id, admin: adminId, s: status },
    );
    return rows.length > 0;
  }

  async dueVideos(limit: number): Promise<Video[]> {
    // Claims them: their time moves CLAIM_MINUTES ahead in the same statement, so a run
    // that starts meanwhile (the hourly job, [지금 올리기], a retry) does not take them too.
    const claimed = await this.query(
      `UPDATE promo_videos SET scheduled_for = now() + make_interval(mins => CAST(:mins AS int))
       WHERE id IN (
         SELECT id FROM promo_videos WHERE status = 'approved' AND scheduled_for <= now()
         ORDER BY scheduled_for LIMIT :limit FOR UPDATE SKIP LOCKED
       )
       RETURNING id::text`,
      { limit, mins: CLAIM_MINUTES },
    );
    if (claimed.length === 0) return [];
    const ids = claimed.map((r) => r.id as string);
    const rows = await this.query(
      `SELECT ${COLUMNS} FROM ${FROM} WHERE v.id = ANY(string_to_array(:ids, ',')::uuid[]) ORDER BY v.scheduled_for`,
      { ids: ids.join(',') },
    );
    return rows.map(video);
  }

  async saveVideoProgress(id: string, posted: Record<string, string>): Promise<void> {
    await this.query(`UPDATE promo_videos SET posted = CAST(:posted AS jsonb) WHERE id = :id::uuid AND status = 'approved'`, {
      id,
      posted: JSON.stringify(posted),
    });
  }

  async markVideoPosted(id: string, posted: Record<string, string>, error: string | null): Promise<void> {
    await this.query(
      `UPDATE promo_videos SET posted = CAST(:posted AS jsonb), error = :err,
              status = CASE WHEN CAST(:err AS text) IS NULL THEN 'posted' ELSE 'failed' END
       WHERE id = :id::uuid`,
      { id, posted: JSON.stringify(posted), err: error },
    );
  }

  async expire(days: number): Promise<string[]> {
    const rows = await this.query(
      `UPDATE promo_videos SET status = 'expired'
       WHERE status IN ('brief', 'rendered') AND day < (now() AT TIME ZONE 'Asia/Seoul')::date - CAST(:n AS int)
       RETURNING id::text`,
      { n: days },
    );
    return rows.map((r) => r.id as string);
  }

  async autoSettings(): Promise<AutoSettings> {
    const [r] = await this.query(`SELECT value::text FROM promo_settings WHERE key = 'video_auto'`);
    return r ? cleanSettings(json(r.value, {})) : { ...DEFAULT_AUTO };
  }

  async saveAutoSettings(adminId: string, s: AutoSettings): Promise<void> {
    await this.query(
      `WITH saved AS (
         INSERT INTO promo_settings (key, value, updated_by, updated_at)
         VALUES ('video_auto', CAST(:v AS jsonb), :admin::uuid, now())
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by, updated_at = now()
         RETURNING key
       )
       INSERT INTO admin_actions (admin_id, action, target_id, note)
       SELECT :admin::uuid, CASE WHEN :on THEN 'video_auto_on' ELSE 'video_auto_off' END, :admin::uuid, :note FROM saved`,
      { admin: adminId, v: JSON.stringify(s), on: s.enabled, note: `${s.threshold}점, 하루 ${s.perDay}개, ${s.channels.join(',')}` },
    );
  }
}
