import {
  ExecuteStatementCommand,
  RDSDataClient,
  type Field,
  type SqlParameter,
} from '@aws-sdk/client-rds-data';
import type { Phrase } from '../rules/phrases.js';
import type {
  FeedOptions,
  FeedPost,
  FollowResult,
  ReserveResult,
  NewPost,
  PostState,
  PostUpdate,
  Profile,
  QuotedPost,
  QuoteTarget,
  Quoter,
  ProfileInput,
  Repository,
  ThoughtScores,
  UserHit,
  WriterStats,
} from './ports.js';
import { LOW_THOUGHT_SCORE } from '../rules/thoughtScore.js';
import { writerLevel } from '../rules/writerLevel.js';
import {
  QUOTE_HALF_LIFE_HOURS,
  QUOTE_LIFT_WEIGHT,
  QUOTE_MUTUAL_FACTOR,
  QUOTE_REPEAT_FACTOR,
  QUOTE_REPEAT_WINDOW_DAYS,
} from '../rules/quote.js';
import type { ActionKind, Activity } from '../rules/risk.js';

type Param = string | number | boolean | null;

function toParam(name: string, value: Param): SqlParameter {
  if (value === null) return { name, value: { isNull: true } };
  if (typeof value === 'number') {
    return Number.isInteger(value)
      ? { name, value: { longValue: value } }
      : { name, value: { doubleValue: value } };
  }
  if (typeof value === 'boolean') return { name, value: { booleanValue: value } };
  return { name, value: { stringValue: value } };
}

function fieldValue(f: Field | undefined): unknown {
  if (!f || f.isNull) return null;
  return f.stringValue ?? f.longValue ?? f.doubleValue ?? f.booleanValue ?? null;
}

/** The columns every feed-shaped list reads, with :v as the viewer. */
const FEED_COLUMNS = `p.id::text, p.author_id::text, u.handle, u.display_name, u.photo_key,
       p.body, p.lang, p.typing_ms, p.created_at::text, p.edited_at::text,
       (SELECT count(*) FROM empathies e WHERE e.post_id = p.id) AS empathy_count,
       EXISTS (SELECT 1 FROM empathies e WHERE e.post_id = p.id AND e.user_id = :v::uuid) AS mine,
       EXISTS (SELECT 1 FROM bookmarks s WHERE s.post_id = p.id AND s.user_id = :v::uuid) AS saved,
       (p.author_id = :v::uuid AND p.share_excluded) AS share_excluded,
       ws.days AS author_days, ws.posts AS author_posts, ws.last_post_at::text AS author_last_post_at,
       p.kind, qo.o_id, qo.o_author_id, qo.o_handle, qo.o_name, qo.o_photo_key, qo.o_body, qo.o_lang, qo.o_created_at,
       qb.quoted_by,
       EXISTS (SELECT 1 FROM posts mq WHERE mq.quote_of = p.id AND mq.author_id = :v::uuid
               AND mq.kind = 'quote' AND mq.status = 'published') AS quoted_by_me,
       CASE WHEN p.author_id = :v::uuid THEN
         (SELECT count(*) FROM posts cq WHERE cq.quote_of = p.id AND cq.kind = 'quote' AND cq.status = 'published') END AS quote_count,
       CASE WHEN p.author_id = :v::uuid THEN
         (SELECT count(*) FROM posts cq WHERE cq.quote_of = p.id AND cq.kind = 'quote' AND cq.status = 'published'
            AND cq.created_at > now() - interval '1 day') END AS quotes_last_day`;

/** No block either way between the viewer :v and the person [who]. */
const notBlockedWith = (who: string) => `NOT EXISTS (SELECT 1 FROM blocks b
         WHERE (b.blocker_id = :v::uuid AND b.blocked_id = ${who}) OR (b.blocker_id = ${who} AND b.blocked_id = :v::uuid))`;

/**
 * For FEED_COLUMNS: the post a 퍼가기 line carries, as qo (empty when it is
 * gone or hidden from the viewer), and up to three people who quoted the
 * post, as qb, people the viewer follows first. Goes after AUTHOR_STATS.
 */
const QUOTE_JOINS = `LEFT JOIN LATERAL (
         SELECT o.id::text AS o_id, o.author_id::text AS o_author_id, ou.handle AS o_handle, ou.display_name AS o_name,
                ou.photo_key AS o_photo_key, o.body AS o_body, o.lang AS o_lang, o.created_at::text AS o_created_at
         FROM posts o JOIN users ou ON ou.id = o.author_id
         WHERE o.id = p.quote_of AND o.status = 'published' AND ou.suspended_at IS NULL AND ${notBlockedWith('o.author_id')}) qo ON true
       LEFT JOIN LATERAL (
         SELECT json_agg(json_build_object('id', x.author_id, 'handle', x.handle, 'name', x.display_name, 'photoKey', x.photo_key))::text AS quoted_by
         FROM (
           SELECT q.author_id::text AS author_id, qu.handle, qu.display_name, qu.photo_key
           FROM posts q JOIN users qu ON qu.id = q.author_id
           WHERE q.quote_of = p.id AND q.kind = 'quote' AND q.status = 'published' AND qu.suspended_at IS NULL
             AND ${notBlockedWith('q.author_id')}
           ORDER BY EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = :v::uuid AND f.followee_id = q.author_id) DESC,
                    q.created_at DESC
           LIMIT 3) x) qb ON true`;

/**
 * The author's writing days, published posts and last post as ws, for the
 * avatar's level and ring. Goes after the users join; uses posts_author_idx.
 */
const AUTHOR_STATS = `LEFT JOIN LATERAL (
         SELECT count(DISTINCT q.local_date) AS days, count(*) AS posts, max(q.created_at) AS last_post_at
         FROM posts q WHERE q.author_id = p.author_id AND q.status = 'published' AND q.kind = 'post') ws ON true
       ${QUOTE_JOINS}`;

/** Published, by someone not suspended, and no block either way with the viewer :v. */
const VISIBLE = `p.status = 'published' AND u.suspended_at IS NULL
         AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = :v::uuid AND b.blocked_id = p.author_id)
                                                 OR (b.blocker_id = p.author_id AND b.blocked_id = :v::uuid))`;

function quotedPost(r: Record<string, unknown>): QuotedPost | null {
  if (r.o_id === null || r.o_id === undefined) return null;
  return {
    id: r.o_id as string,
    authorId: r.o_author_id as string,
    authorHandle: r.o_handle as string,
    authorName: r.o_name as string,
    photoKey: (r.o_photo_key as string | null) ?? null,
    body: r.o_body as string,
    lang: r.o_lang as string,
    createdAt: r.o_created_at as string,
  };
}

function quoters(raw: unknown): Quoter[] {
  if (typeof raw !== 'string') return [];
  try {
    const list = JSON.parse(raw) as Quoter[];
    return Array.isArray(list) ? list.map((q) => ({ id: q.id, handle: q.handle, name: q.name, photoKey: q.photoKey ?? null })) : [];
  } catch {
    return [];
  }
}

function feedPost(r: Record<string, unknown>): FeedPost {
  const by = quoters(r.quoted_by);
  return {
    id: r.id as string,
    authorId: r.author_id as string,
    authorHandle: r.handle as string,
    authorName: r.display_name as string,
    photoKey: (r.photo_key as string | null) ?? null,
    body: r.body as string,
    lang: r.lang as string,
    typingMs: Number(r.typing_ms),
    empathyCount: Number(r.empathy_count),
    empathizedByMe: Boolean(r.mine),
    bookmarkedByMe: Boolean(r.saved),
    createdAt: r.created_at as string,
    editedAt: (r.edited_at as string | null) ?? null,
    // Only ever true on the reader's own posts.
    ...(r.share_excluded ? { shareExcluded: true } : {}),
    authorLevel: writerLevel(Number(r.author_days ?? 0), Number(r.author_posts ?? 0)),
    authorLastPostAt: (r.author_last_post_at as string | null) ?? null,
    ...(r.kind === 'quote' ? { kind: 'quote' as const, quoteOf: quotedPost(r) } : {}),
    ...(by.length > 0 ? { quotedBy: by } : {}),
    ...(r.quoted_by_me ? { quotedByMe: true } : {}),
    ...(r.quote_count !== null && r.quote_count !== undefined
      ? { quoteCount: Number(r.quote_count), quotesLastDay: Number(r.quotes_last_day ?? 0) }
      : {}),
  };
}

/** Aurora PostgreSQL through the RDS Data API (no connection pool in Lambda). */
/** How much more a writer whose photo is their own camera-taken face weighs in 추천. */
export const FACE_PHOTO_LIFT = 1.15;

export class AuroraRepository implements Repository {
  constructor(
    private readonly resourceArn = process.env.DB_CLUSTER_ARN!,
    private readonly secretArn = process.env.DB_SECRET_ARN!,
    private readonly database = process.env.DB_NAME ?? 'saenggak',
    private readonly client = new RDSDataClient({}),
  ) {}

  protected async query(sql: string, params: Record<string, Param> = {}): Promise<Record<string, unknown>[]> {
    const out = await this.client.send(
      new ExecuteStatementCommand({
        resourceArn: this.resourceArn,
        secretArn: this.secretArn,
        database: this.database,
        sql,
        parameters: Object.entries(params).map(([k, v]) => toParam(k, v)),
        includeResultMetadata: true,
      }),
    );
    const names = (out.columnMetadata ?? []).map((c) => c.name ?? '');
    return (out.records ?? []).map((row) =>
      Object.fromEntries(row.map((f, k) => [names[k] ?? String(k), fieldValue(f)])),
    );
  }

  async insertPost(p: NewPost): Promise<string> {
    // One statement, so a post never exists without its typing session.
    const rows = await this.query(
      `WITH post AS (
         INSERT INTO posts (author_id, body, lang, typing_ms, local_date, status, blocked_reason, embedding, kind, quote_of)
         VALUES (:author::uuid, :body, :lang, :typing, :day::date, :status, :reason,
                 CAST(CAST(:emb AS text) AS vector),
                 CASE WHEN CAST(:quote AS text) IS NULL THEN 'post' ELSE 'quote' END, CAST(:quote AS uuid))
         RETURNING id
       ), s AS (
         INSERT INTO typing_sessions (post_id, session, issues)
         SELECT id, :session::jsonb, string_to_array(:issues, ',') FROM post
       )
       SELECT id::text FROM post`,
      {
        author: p.authorId,
        body: p.body,
        lang: p.lang,
        typing: p.typingMs,
        day: p.localDate,
        status: p.status,
        reason: p.blockedReason ?? null,
        emb: p.embedding ? JSON.stringify(p.embedding) : null,
        session: JSON.stringify(p.session),
        issues: p.issues.join(','),
        quote: p.quoteOf ?? null,
      },
    );
    return rows[0]?.id as string;
  }

  async localDate(authorId: string): Promise<string | null> {
    const rows = await this.query(
      `SELECT to_char(now() AT TIME ZONE time_zone, 'YYYY-MM-DD') AS d FROM users WHERE id = :a::uuid`,
      { a: authorId },
    );
    return (rows[0]?.d as string | undefined) ?? null;
  }

  async recordWrite(authorId: string, limit: number): Promise<boolean> {
    const rows = await this.query(
      `INSERT INTO write_log (author_id)
       SELECT :a::uuid
       WHERE (SELECT count(*) FROM write_log
              WHERE author_id = :a::uuid AND at > now() - interval '1 hour') < :lim
       RETURNING 1 AS ok`,
      { a: authorId, lim: limit },
    );
    return rows.length > 0;
  }

  async countSimilarAuthors(postId: string, embedding: number[], maxDistance: number): Promise<number> {
    const rows = await this.query(
      // ORDER BY distance with LIMIT lets the HNSW index do the search; a plain
      // distance filter would scan every post.
      `SELECT count(DISTINCT near.author_id) AS n
       FROM (
         SELECT p.author_id, p.embedding <=> :emb::vector AS dist
         FROM posts p
         WHERE p.status = 'published' AND p.id <> :id::uuid
         ORDER BY p.embedding <=> :emb::vector
         LIMIT 500
       ) near, posts me
       WHERE me.id = :id::uuid AND near.author_id <> me.author_id AND near.dist <= :maxd`,
      { id: postId, emb: JSON.stringify(embedding), maxd: maxDistance },
    );
    return Number(rows[0]?.n ?? 0);
  }

  async claimPhrases(postId: string, authorId: string, phrases: Phrase[]): Promise<Phrase[]> {
    if (phrases.length === 0) return [];
    const rows = await this.query(
      `INSERT INTO phrase_firsts (phrase_key, post_id, author_id, shown_text)
       SELECT x.key, :post::uuid, :author::uuid, x.text
       FROM jsonb_to_recordset(:items::jsonb) AS x(key text, text text)
       ON CONFLICT (phrase_key) DO NOTHING
       RETURNING phrase_key`,
      { post: postId, author: authorId, items: JSON.stringify(phrases.map(({ key, text }) => ({ key, text }))) },
    );
    const won = new Set(rows.map((r) => r.phrase_key as string));
    return phrases.filter((p) => won.has(p.key));
  }

  async hasPublished(n: number): Promise<boolean> {
    const rows = await this.query(
      `SELECT count(*) AS c FROM (SELECT 1 FROM posts WHERE status = 'published' AND kind = 'post' LIMIT :n) x`,
      { n },
    );
    return Number(rows[0]?.c ?? 0) >= n;
  }

  async writingDays(authorId: string): Promise<number> {
    const rows = await this.query(`SELECT days FROM writing_days WHERE author_id = :a::uuid`, { a: authorId });
    return Number(rows[0]?.days ?? 0);
  }

  async writerStats(authorId: string, excludePostId?: string): Promise<WriterStats> {
    const rows = await this.query(
      `SELECT count(DISTINCT local_date) AS days, count(*) AS posts FROM posts
       WHERE author_id = :a::uuid AND status = 'published' AND kind = 'post'
         AND (CAST(:x AS text) IS NULL OR id <> CAST(:x AS uuid))`,
      { a: authorId, x: excludePostId ?? null },
    );
    return { writingDays: Number(rows[0]?.days ?? 0), posts: Number(rows[0]?.posts ?? 0) };
  }

  async recentBlocks(authorId: string, windowDays: number): Promise<number> {
    const rows = await this.query(
      `SELECT count(*) AS n FROM posts
       WHERE author_id = :a::uuid AND status = 'blocked'
         AND blocked_reason IS DISTINCT FROM 'classifier_declined'
         AND created_at > now() - make_interval(days => CAST(:d AS integer))`,
      { a: authorId, d: windowDays },
    );
    return Number(rows[0]?.n ?? 0);
  }

  async writingDaysSinceLoss(authorId: string): Promise<number | null> {
    const rows = await this.query(
      `SELECT l.lost_at IS NOT NULL AS lost,
              (SELECT count(DISTINCT local_date) FROM posts
                WHERE author_id = :a::uuid AND status = 'published' AND kind = 'post' AND created_at > l.lost_at) AS days
       FROM (SELECT max(lost_at) AS lost_at FROM follow_losses WHERE author_id = :a::uuid) l`,
      { a: authorId },
    );
    return rows[0]?.lost ? Number(rows[0]?.days ?? 0) : null;
  }

  async setFollowUnlocked(authorId: string, unlocked: boolean, recordLoss = false): Promise<void> {
    const changed = await this.query(
      `UPDATE users SET follow_unlocked = :u
       WHERE id = :a::uuid AND follow_unlocked <> :u RETURNING id`,
      { a: authorId, u: unlocked },
    );
    if (changed.length === 0) return;
    if (!unlocked && recordLoss) {
      await this.query(`INSERT INTO follow_losses (author_id) VALUES (:a::uuid)`, { a: authorId });
    }
    await this.query(
      `UPDATE follows SET hidden = :h WHERE follower_id = :a::uuid OR followee_id = :a::uuid`,
      { a: authorId, h: !unlocked },
    );
  }

  async toggleEmpathy(postId: string, userId: string) {
    const removed = await this.query(
      `DELETE FROM empathies WHERE post_id = :p::uuid AND user_id = :u::uuid RETURNING post_id`,
      { p: postId, u: userId },
    );
    if (removed.length === 0) {
      // ON CONFLICT: a double tap can send two requests at once; both end empathized.
      const added = await this.query(
        `WITH target AS (
           SELECT id FROM posts WHERE id = :p::uuid AND status = 'published' AND author_id <> :u::uuid
             AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = :u::uuid AND b.blocked_id = posts.author_id) OR (b.blocker_id = posts.author_id AND b.blocked_id = :u::uuid))
         ), ins AS (
           INSERT INTO empathies (post_id, user_id) SELECT id, :u::uuid FROM target
           ON CONFLICT DO NOTHING
         )
         SELECT 1 AS ok FROM target`,
        { p: postId, u: userId },
      );
      if (added.length === 0) return null;
    }
    const rows = await this.query(`SELECT count(*) AS n FROM empathies WHERE post_id = :p::uuid`, { p: postId });
    return { empathized: removed.length === 0, count: Number(rows[0]?.n ?? 0) };
  }

  async feed(viewerId: string, opts: FeedOptions): Promise<FeedPost[]> {
    if (opts.ranked) return this.rankedFeed(viewerId, opts);
    const rows = await this.query(
      `SELECT ${FEED_COLUMNS}
       FROM posts p JOIN users u ON u.id = p.author_id ${AUTHOR_STATS}
       ${opts.saved ? 'JOIN bookmarks bm ON bm.post_id = p.id AND bm.user_id = :v::uuid' : ''}
       WHERE ${VISIBLE}
         AND (CAST(:before AS text) IS NULL OR ${opts.saved ? 'bm.created_at' : 'p.created_at'} < CAST(:before AS timestamptz))
         AND (NOT :following OR EXISTS (
               SELECT 1 FROM follows f
               WHERE f.follower_id = :v::uuid AND f.followee_id = p.author_id AND NOT f.hidden))
         AND (CAST(:author AS text) IS NULL OR p.author_id = CAST(:author AS uuid))
       ORDER BY ${opts.saved ? 'bm.created_at' : 'p.created_at'} DESC
       LIMIT :limit`,
      { v: viewerId, before: opts.before ?? null, following: opts.following, author: opts.authorId ?? null, limit: opts.limit },
    );
    return rows.map(feedPost);
  }

  /**
   * The 추천 order. Each post of the last 30 days gets
   *   (0.5 + thought score) x (1 + ln(1 + 공감)) / (hours + 2)^1.2 x (1 + 0.5 x taste) x face
   * where taste is how close the post is in meaning to what the reader gave
   * 공감 to in the last 30 days, and face is FACE_PHOTO_LIFT when the writer's
   * photo is their own face taken with the camera, else 1. A post without a
   * score counts as 50. Then times the 퍼가기 lift, 1 + w x ln(1 + sum of
   * quote weights), each weight fading by half every day and weakened when
   * the same person keeps quoting the same writer or the two follow each
   * other (rules/quote.ts, QUOTES.md).
   */
  private async rankedFeed(viewerId: string, opts: FeedOptions): Promise<FeedPost[]> {
    const rows = await this.query(
      `WITH taste AS (
         SELECT avg(p2.embedding) AS c
         FROM empathies e JOIN posts p2 ON p2.id = e.post_id
         WHERE e.user_id = :v::uuid AND e.created_at > now() - interval '30 days' AND p2.embedding IS NOT NULL
       )
       SELECT ${FEED_COLUMNS}
       FROM posts p JOIN users u ON u.id = p.author_id ${AUTHOR_STATS} CROSS JOIN taste
       LEFT JOIN LATERAL (
         SELECT sum(
                  power(0.5, extract(epoch FROM now() - q.created_at) / 3600 / ${QUOTE_HALF_LIFE_HOURS})
                  * power(${QUOTE_REPEAT_FACTOR}, (
                      SELECT count(*) FROM posts q2 JOIN posts o2 ON o2.id = q2.quote_of
                      WHERE q2.kind = 'quote' AND q2.status = 'published' AND q2.author_id = q.author_id
                        AND o2.author_id = p.author_id AND q2.created_at < q.created_at
                        AND q2.created_at > q.created_at - interval '${QUOTE_REPEAT_WINDOW_DAYS} days'))
                  * (CASE WHEN EXISTS (SELECT 1 FROM follows f1 WHERE f1.follower_id = q.author_id AND f1.followee_id = p.author_id)
                           AND EXISTS (SELECT 1 FROM follows f2 WHERE f2.follower_id = p.author_id AND f2.followee_id = q.author_id)
                          THEN ${QUOTE_MUTUAL_FACTOR} ELSE 1 END)) AS w
         FROM posts q
         WHERE q.quote_of = p.id AND q.kind = 'quote' AND q.status = 'published'
           AND q.created_at > now() - interval '30 days') qs ON true
       WHERE ${VISIBLE} AND p.created_at > now() - interval '30 days'
       ORDER BY
         (0.5 + coalesce(p.thought_score, 50) / 100.0)
         * (1 + ln(1 + (SELECT count(*) FROM empathies e WHERE e.post_id = p.id)))
         / power(extract(epoch FROM now() - p.created_at) / 3600 + 2, 1.2)
         * (1 + 0.5 * greatest(0, 1 - coalesce(p.embedding <=> taste.c, 1)))
         * (CASE WHEN u.photo_face THEN ${FACE_PHOTO_LIFT} ELSE 1 END)
         * (1 + ${QUOTE_LIFT_WEIGHT} * ln(1 + coalesce(qs.w, 0)))
         DESC,
         p.created_at DESC
       LIMIT :limit OFFSET :offset`,
      { v: viewerId, limit: opts.limit, offset: opts.offset ?? 0 },
    );
    return rows.map(feedPost);
  }

  async post(viewerId: string, postId: string): Promise<FeedPost | null> {
    const rows = await this.query(
      `SELECT ${FEED_COLUMNS}
       FROM posts p JOIN users u ON u.id = p.author_id ${AUTHOR_STATS}
       WHERE ${VISIBLE} AND p.id = :p::uuid`,
      { v: viewerId, p: postId },
    );
    return rows[0] ? feedPost(rows[0]) : null;
  }

  async setBookmark(userId: string, postId: string, saved: boolean): Promise<boolean> {
    if (!saved) {
      await this.query(`DELETE FROM bookmarks WHERE user_id = :u::uuid AND post_id = :p::uuid`, { u: userId, p: postId });
      return true;
    }
    const rows = await this.query(
      `INSERT INTO bookmarks (user_id, post_id)
       SELECT :u::uuid, id FROM posts WHERE id = :p::uuid AND status = 'published'
       ON CONFLICT DO NOTHING
       RETURNING 1 AS ok`,
      { u: userId, p: postId },
    );
    if (rows.length > 0) return true;
    // Already saved, or no such post.
    const existing = await this.query(`SELECT 1 FROM bookmarks WHERE user_id = :u::uuid AND post_id = :p::uuid`, {
      u: userId,
      p: postId,
    });
    return existing.length > 0;
  }

  async findUsers(viewerId: string, query: string, limit: number): Promise<UserHit[]> {
    const q = query.trim().replace(/^@/, '').toLowerCase();
    const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    const rows = await this.query(
      `SELECT u.id::text, u.handle, u.display_name, u.bio, u.photo_key
       FROM users u
       WHERE u.suspended_at IS NULL
         AND (lower(u.handle) LIKE :like OR lower(u.display_name) LIKE :like)
         AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = :v::uuid AND b.blocked_id = u.id)
                                                 OR (b.blocker_id = u.id AND b.blocked_id = :v::uuid))
       ORDER BY lower(u.handle) = :q DESC, lower(u.handle) LIKE :prefix DESC,
                (SELECT count(*) FROM follows f WHERE f.followee_id = u.id AND NOT f.hidden) DESC, u.handle
       LIMIT :limit`,
      { v: viewerId, q, like, prefix: `${q}%`, limit },
    );
    return rows.map((r) => ({
      id: r.id as string,
      handle: r.handle as string,
      displayName: r.display_name as string,
      bio: r.bio as string,
      photoKey: (r.photo_key as string | null) ?? null,
    }));
  }

  async searchPosts(viewerId: string, embedding: number[], maxDistance: number, limit: number): Promise<FeedPost[]> {
    const rows = await this.query(
      // Nearest first with LIMIT so the HNSW index does the search, then the distance cut.
      `SELECT * FROM (
         SELECT ${FEED_COLUMNS}, p.embedding <=> CAST(CAST(:emb AS text) AS vector) AS distance
         FROM posts p JOIN users u ON u.id = p.author_id ${AUTHOR_STATS}
         WHERE ${VISIBLE} AND p.embedding IS NOT NULL
         ORDER BY p.embedding <=> CAST(CAST(:emb AS text) AS vector)
         LIMIT :limit
       ) hits WHERE distance <= :max ORDER BY distance`,
      { v: viewerId, emb: JSON.stringify(embedding), max: maxDistance, limit },
    );
    return rows.map(feedPost);
  }

  async setThoughtScores(postId: string, sc: ThoughtScores): Promise<void> {
    await this.query(
      `UPDATE posts SET process_score = :pr, content_score = :co, thought_score = :th WHERE id = :p::uuid`,
      { p: postId, pr: sc.process, co: sc.content, th: sc.thought },
    );
  }

  async activity(userId: string): Promise<Activity> {
    const [counts, user] = await Promise.all([
      this.query(
        `SELECT kind, count(*) FILTER (WHERE at > now() - interval '10 minutes') AS m10, count(*) AS h1
         FROM action_log WHERE user_id = :u::uuid AND at > now() - interval '1 hour'
         GROUP BY kind`,
        { u: userId },
      ),
      this.query(
        `SELECT extract(epoch FROM now() - u.created_at) / 3600 AS age,
                extract(epoch FROM now() - u.human_checked_at) / 3600 AS since_check,
                (SELECT count(*) FROM (
                   SELECT thought_score FROM posts
                   WHERE author_id = u.id AND status = 'published' AND thought_score IS NOT NULL
                   ORDER BY created_at DESC LIMIT 5) last5
                 WHERE thought_score < :low) AS low
         FROM users u WHERE u.id = :u::uuid`,
        { u: userId, low: LOW_THOUGHT_SCORE },
      ),
    ]);
    const last10m: Activity['last10m'] = {};
    const lastHour: Activity['lastHour'] = {};
    for (const r of counts) {
      const k = r.kind as ActionKind;
      last10m[k] = Number(r.m10);
      lastHour[k] = Number(r.h1);
    }
    const u = user[0];
    return {
      last10m,
      lastHour,
      accountAgeHours: u ? Number(u.age) : 0,
      lowScorePosts: u ? Number(u.low) : 0,
      hoursSinceCheck: u && u.since_check !== null ? Number(u.since_check) : null,
    };
  }

  async recordAction(userId: string, kind: ActionKind): Promise<void> {
    await this.query(`INSERT INTO action_log (user_id, kind) VALUES (:u::uuid, :k)`, { u: userId, k: kind });
  }

  async setHumanChecked(userId: string): Promise<void> {
    await this.query(`UPDATE users SET human_checked_at = now() WHERE id = :u::uuid`, { u: userId });
    await this.query(`DELETE FROM action_log WHERE user_id = :u::uuid AND kind = 'check_failed'`, { u: userId });
  }

  async exportData(userId: string): Promise<Record<string, unknown> | null> {
    const profile = await this.query(
      `SELECT handle, display_name, bio, locale, time_zone, created_at::text,
              share_ok, share_anonymous, invite_code,
              (SELECT row_to_json(x)::text FROM (SELECT code, channel, created_at FROM signup_sources
                                                 WHERE user_id = users.id) x) AS signup_source
       FROM users WHERE id = :u::uuid`,
      { u: userId },
    );
    if (profile.length === 0) return null;
    const [posts, empathies, following, bookmarks, blocks] = await Promise.all([
      this.query(
        `SELECT id::text, body, lang, typing_ms, local_date::text, status, kind, quote_of::text,
                created_at::text, edited_at::text
         FROM posts WHERE author_id = :u::uuid ORDER BY created_at`,
        { u: userId },
      ),
      this.query(`SELECT post_id::text, created_at::text FROM empathies WHERE user_id = :u::uuid ORDER BY created_at`, {
        u: userId,
      }),
      this.query(
        `SELECT u.handle, f.created_at::text FROM follows f JOIN users u ON u.id = f.followee_id
         WHERE f.follower_id = :u::uuid ORDER BY f.created_at`,
        { u: userId },
      ),
      this.query(`SELECT post_id::text, created_at::text FROM bookmarks WHERE user_id = :u::uuid ORDER BY created_at`, {
        u: userId,
      }),
      this.query(
        `SELECT u.handle, b.created_at::text FROM blocks b JOIN users u ON u.id = b.blocked_id
         WHERE b.blocker_id = :u::uuid ORDER BY b.created_at`,
        { u: userId },
      ),
    ]);
    return { exportedAt: new Date().toISOString(), profile: profile[0], posts, empathies, following, bookmarks, blocks };
  }

  async cachedTranslations(postIds: string[], lang: string): Promise<Map<string, string>> {
    if (postIds.length === 0) return new Map();
    const rows = await this.query(
      `SELECT post_id::text AS id, body FROM translations
        WHERE post_id = ANY(string_to_array(:ids, ',')::uuid[]) AND target_lang = :l`,
      { ids: postIds.join(','), l: lang },
    );
    return new Map(rows.map((r) => [r.id as string, r.body as string]));
  }

  async saveTranslation(postId: string, lang: string, body: string): Promise<void> {
    await this.query(
      `INSERT INTO translations (post_id, target_lang, body) VALUES (:p::uuid, :l, :b)
       ON CONFLICT (post_id, target_lang) DO NOTHING`,
      { p: postId, l: lang, b: body },
    );
  }

  async postState(postId: string): Promise<PostState | null> {
    const rows = await this.query(
      `SELECT author_id::text, body, status, kind, (SELECT count(*) FROM empathies e WHERE e.post_id = p.id) AS n
       FROM posts p WHERE id = :p::uuid AND status <> 'deleted'`,
      { p: postId },
    );
    const r = rows[0];
    if (!r) return null;
    return {
      authorId: r.author_id as string,
      body: r.body as string,
      status: r.status as PostState['status'],
      empathyCount: Number(r.n),
      kind: r.kind === 'quote' ? 'quote' : 'post',
    };
  }

  async quoteTarget(viewerId: string, postId: string): Promise<QuoteTarget | null> {
    const rows = await this.query(
      `SELECT p.author_id::text, p.body, p.kind,
              EXISTS (SELECT 1 FROM posts mq WHERE mq.quote_of = p.id AND mq.author_id = :v::uuid
                      AND mq.kind = 'quote' AND mq.status = 'published') AS mine
       FROM posts p JOIN users u ON u.id = p.author_id
       WHERE ${VISIBLE} AND p.id = :p::uuid`,
      { v: viewerId, p: postId },
    );
    const r = rows[0];
    if (!r) return null;
    return {
      authorId: r.author_id as string,
      body: r.body as string,
      kind: r.kind === 'quote' ? 'quote' : 'post',
      quotedByMe: Boolean(r.mine),
    };
  }

  async quotes(viewerId: string, postId: string, opts: { before?: string; limit: number }): Promise<FeedPost[]> {
    const rows = await this.query(
      `SELECT ${FEED_COLUMNS}
       FROM posts p JOIN users u ON u.id = p.author_id ${AUTHOR_STATS}
       WHERE ${VISIBLE} AND p.kind = 'quote' AND p.quote_of = :p::uuid
         AND (CAST(:before AS text) IS NULL OR p.created_at < CAST(:before AS timestamptz))
       ORDER BY p.created_at DESC
       LIMIT :limit`,
      { v: viewerId, p: postId, before: opts.before ?? null, limit: opts.limit },
    );
    return rows.map(feedPost);
  }

  async updatePost(postId: string, authorId: string, u: PostUpdate): Promise<boolean> {
    // One statement, so a 공감 arriving mid-edit either blocks the edit or comes after it.
    const rows = await this.query(
      `WITH updated AS (
         UPDATE posts SET body = :body, lang = :lang, typing_ms = typing_ms + CAST(:typing AS integer),
                embedding = :emb::vector, edited_at = now()
         WHERE id = :p::uuid AND author_id = :a::uuid AND status = 'published'
           AND NOT EXISTS (SELECT 1 FROM empathies e WHERE e.post_id = posts.id)
         RETURNING id
       ), t AS (
         DELETE FROM translations WHERE post_id IN (SELECT id FROM updated)
       ), f AS (
         DELETE FROM phrase_firsts WHERE post_id IN (SELECT id FROM updated)
       ), s AS (
         UPDATE typing_sessions SET session = :session::jsonb WHERE post_id IN (SELECT id FROM updated)
       )
       SELECT id::text FROM updated`,
      {
        p: postId,
        a: authorId,
        body: u.body,
        lang: u.lang,
        typing: u.typingMs,
        emb: JSON.stringify(u.embedding),
        session: JSON.stringify(u.session),
      },
    );
    return rows.length > 0;
  }

  async deletePost(postId: string, authorId: string): Promise<boolean> {
    const rows = await this.query(
      `DELETE FROM posts WHERE id = :p::uuid AND author_id = :a::uuid AND status = 'published' RETURNING id`,
      { p: postId, a: authorId },
    );
    return rows.length > 0;
  }

  async deleteAccount(userId: string): Promise<{ photoKey: string | null } | false> {
    // One statement: foreign keys are checked at its end, after every row is gone.
    const rows = await this.query(
      `WITH me AS (SELECT id, photo_key FROM users WHERE id = :u::uuid FOR UPDATE),
       mine AS (SELECT id FROM posts WHERE author_id IN (SELECT id FROM me)),
       e AS (DELETE FROM empathies WHERE user_id IN (SELECT id FROM me) OR post_id IN (SELECT id FROM mine)),
       f AS (DELETE FROM follows WHERE follower_id IN (SELECT id FROM me) OR followee_id IN (SELECT id FROM me)),
       fr AS (DELETE FROM follow_reservations WHERE follower_id IN (SELECT id FROM me) OR followee_id IN (SELECT id FROM me)),
       ph AS (DELETE FROM phrase_firsts WHERE author_id IN (SELECT id FROM me)),
       t AS (DELETE FROM translations WHERE post_id IN (SELECT id FROM mine)),
       s AS (DELETE FROM typing_sessions WHERE post_id IN (SELECT id FROM mine)),
       l AS (DELETE FROM follow_losses WHERE author_id IN (SELECT id FROM me)),
       w AS (DELETE FROM write_log WHERE author_id IN (SELECT id FROM me)),
       al AS (DELETE FROM action_log WHERE user_id IN (SELECT id FROM me)),
       bm AS (DELETE FROM bookmarks WHERE user_id IN (SELECT id FROM me) OR post_id IN (SELECT id FROM mine)),
       p AS (DELETE FROM posts WHERE id IN (SELECT id FROM mine)),
       u AS (DELETE FROM users WHERE id IN (SELECT id FROM me))
       SELECT photo_key FROM me`,
      { u: userId },
    );
    if (rows.length === 0) return false;
    return { photoKey: (rows[0]!.photo_key as string | null) ?? null };
  }

  async isSuspended(userId: string): Promise<boolean> {
    const rows = await this.query(`SELECT suspended_at IS NOT NULL AS s FROM users WHERE id = :u::uuid`, { u: userId });
    return Boolean(rows[0]?.s);
  }

  async setPhoto(userId: string, photoKey: string | null, face = false): Promise<{ previous: string | null } | null> {
    const rows = await this.query(
      `UPDATE users u SET photo_key = :k, photo_face = :f
       FROM (SELECT id, photo_key FROM users WHERE id = :u::uuid FOR UPDATE) old
       WHERE u.id = old.id
       RETURNING old.photo_key AS previous`,
      { u: userId, k: photoKey, f: photoKey !== null && face },
    );
    if (rows.length === 0) return null;
    return { previous: (rows[0]!.previous as string | null) ?? null };
  }

  async saveProfile(userId: string, i: ProfileInput): Promise<'ok' | 'handle_taken'> {
    const taken = await this.query(
      `SELECT 1 FROM users WHERE lower(handle) = lower(:h) AND id <> :u::uuid`,
      { h: i.handle, u: userId },
    );
    if (taken.length > 0) return 'handle_taken';
    try {
      await this.query(
        `INSERT INTO users (id, handle, display_name, bio, locale, time_zone)
         VALUES (:u::uuid, :h, :n, :b, :l, :tz)
         ON CONFLICT (id) DO UPDATE SET handle = EXCLUDED.handle, display_name = EXCLUDED.display_name,
           bio = EXCLUDED.bio, locale = EXCLUDED.locale, time_zone = EXCLUDED.time_zone`,
        { u: userId, h: i.handle, n: i.displayName, b: i.bio, l: i.locale, tz: i.timeZone },
      );
    } catch (e) {
      // Another sign-up took the handle between the check and the insert.
      if (/users_handle|duplicate key/i.test(String(e))) return 'handle_taken';
      throw e;
    }
    return 'ok';
  }

  async profile(
    userId: string,
    viewerId: string,
  ): Promise<(Profile & { followedByMe: boolean; blockedByMe?: boolean; alertsByMe?: boolean; reservedByMe?: boolean; waitingCount?: number }) | null> {
    const rows = await this.query(
      `SELECT u.id::text, u.handle, u.display_name, u.bio, u.photo_key, u.locale, u.time_zone, u.follow_unlocked,
              coalesce(w.days, 0) AS days, coalesce(w.posts, 0) AS posts, w.last_post_at::text AS last_post_at,
              (SELECT count(*) FROM follows f WHERE f.followee_id = u.id AND NOT f.hidden) AS followers,
              (SELECT count(*) FROM follows f WHERE f.follower_id = u.id AND NOT f.hidden) AS following,
              EXISTS (SELECT 1 FROM follows f
                      WHERE f.follower_id = :v::uuid AND f.followee_id = u.id AND NOT f.hidden) AS mine,
              EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = :v::uuid AND f.followee_id = u.id
                      AND NOT f.hidden AND f.alerts_since IS NOT NULL) AS alerts,
              EXISTS (SELECT 1 FROM blocks b WHERE b.blocker_id = :v::uuid AND b.blocked_id = u.id) AS blocked,
              EXISTS (SELECT 1 FROM follow_reservations r
                      WHERE r.follower_id = :v::uuid AND r.followee_id = u.id) AS reserved,
              CASE WHEN u.id = :v::uuid THEN (
                SELECT count(*) FROM follow_reservations r
                WHERE r.followee_id = u.id
                  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = u.id AND b.blocked_id = r.follower_id)
                                                        OR (b.blocker_id = r.follower_id AND b.blocked_id = u.id))
              ) END AS waiting
       FROM users u LEFT JOIN LATERAL (
         SELECT count(DISTINCT q.local_date) AS days, count(*) AS posts, max(q.created_at) AS last_post_at
         FROM posts q WHERE q.author_id = u.id AND q.status = 'published' AND q.kind = 'post') w ON true
       WHERE u.id = :u::uuid`,
      { u: userId, v: viewerId },
    );
    const r = rows[0];
    if (!r) return null;
    return {
      id: r.id as string,
      handle: r.handle as string,
      displayName: r.display_name as string,
      bio: r.bio as string,
      photoKey: (r.photo_key as string | null) ?? null,
      locale: r.locale as string,
      timeZone: r.time_zone as string,
      writingDays: Number(r.days),
      postCount: Number(r.posts),
      level: writerLevel(Number(r.days), Number(r.posts)),
      lastPostAt: (r.last_post_at as string | null) ?? null,
      followUnlocked: Boolean(r.follow_unlocked),
      followers: Number(r.followers),
      following: Number(r.following),
      followedByMe: Boolean(r.mine),
      blockedByMe: Boolean(r.blocked),
      alertsByMe: Boolean(r.alerts),
      reservedByMe: Boolean(r.reserved),
      ...(r.waiting === null || r.waiting === undefined ? {} : { waitingCount: Number(r.waiting) }),
    };
  }

  async reserveFollow(followerId: string, followeeId: string): Promise<ReserveResult> {
    if (followerId === followeeId) return 'self';
    const followed = await this.follow(followerId, followeeId);
    if (followed === 'ok') return 'followed';
    if (followed !== 'not_allowed') return followed;
    // Not allowed yet: either side short of 10 days, or a block between them.
    const rows = await this.query(
      `INSERT INTO follow_reservations (follower_id, followee_id)
       SELECT :a::uuid, :b::uuid
       WHERE NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = :a::uuid AND b.blocked_id = :b::uuid)
                                                OR (b.blocker_id = :b::uuid AND b.blocked_id = :a::uuid))
       ON CONFLICT (follower_id, followee_id) DO UPDATE SET created_at = follow_reservations.created_at
       RETURNING 1 AS ok`,
      { a: followerId, b: followeeId },
    );
    return rows.length > 0 ? 'reserved' : 'not_allowed';
  }

  async cancelReservation(followerId: string, followeeId: string): Promise<void> {
    await this.query(`DELETE FROM follow_reservations WHERE follower_id = :a::uuid AND followee_id = :b::uuid`, {
      a: followerId,
      b: followeeId,
    });
  }

  async fulfillReservations(userId: string): Promise<number> {
    // Every reservation to or from this person where both sides can follow now.
    const rows = await this.query(
      `WITH due AS (
         DELETE FROM follow_reservations r
         USING users a, users b
         WHERE (r.follower_id = :u::uuid OR r.followee_id = :u::uuid)
           AND a.id = r.follower_id AND b.id = r.followee_id
           AND a.follow_unlocked AND b.follow_unlocked
           AND NOT EXISTS (SELECT 1 FROM blocks k WHERE (k.blocker_id = r.follower_id AND k.blocked_id = r.followee_id)
                                                   OR (k.blocker_id = r.followee_id AND k.blocked_id = r.follower_id))
         RETURNING r.follower_id, r.followee_id
       )
       INSERT INTO follows (follower_id, followee_id, reserved)
       SELECT follower_id, followee_id, true FROM due
       ON CONFLICT DO NOTHING
       RETURNING 1 AS ok`,
      { u: userId },
    );
    return rows.length;
  }

  async follow(followerId: string, followeeId: string): Promise<FollowResult> {
    if (followerId === followeeId) return 'self';
    const rows = await this.query(
      `SELECT id::text, follow_unlocked,
              EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id = :a::uuid AND b.blocked_id = :b::uuid)
                                              OR (b.blocker_id = :b::uuid AND b.blocked_id = :a::uuid)) AS blocked
       FROM users WHERE id IN (:a::uuid, :b::uuid)`,
      { a: followerId, b: followeeId },
    );
    const followee = rows.find((r) => r.id === followeeId);
    const follower = rows.find((r) => r.id === followerId);
    if (!followee) return 'not_found';
    if (!follower?.follow_unlocked || !followee.follow_unlocked || followee.blocked) return 'not_allowed';
    await this.query(
      `INSERT INTO follows (follower_id, followee_id) VALUES (:a::uuid, :b::uuid) ON CONFLICT DO NOTHING`,
      { a: followerId, b: followeeId },
    );
    return 'ok';
  }

  async setPostAlerts(followerId: string, followeeId: string, on: boolean): Promise<boolean> {
    // Turning it on again keeps the original start, so nothing is announced twice.
    const rows = await this.query(
      `UPDATE follows SET alerts_since = CASE WHEN :on THEN coalesce(alerts_since, now()) ELSE NULL END
       WHERE follower_id = :a::uuid AND followee_id = :b::uuid AND NOT hidden
       RETURNING 1 AS ok`,
      { a: followerId, b: followeeId, on },
    );
    return rows.length > 0;
  }

  async unfollow(followerId: string, followeeId: string): Promise<void> {
    await this.query(
      `WITH r AS (DELETE FROM follow_reservations WHERE follower_id = :a::uuid AND followee_id = :b::uuid)
       DELETE FROM follows WHERE follower_id = :a::uuid AND followee_id = :b::uuid`,
      { a: followerId, b: followeeId },
    );
  }
}
