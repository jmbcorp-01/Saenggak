import { fileURLToPath } from 'node:url';
import type { RDSDataClient } from '@aws-sdk/client-rds-data';
import pg from 'pg';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { loadMigrations, migrate, type MigrationDb } from '../src/db/migrate.js';
import { AuroraGrowthRepository } from '../src/services/growthRepository.js';
import { DEFAULT_AUTO, type RenderChecks } from '../src/services/videoPorts.js';
import { AuroraVideoRepository } from '../src/services/videoRepository.js';
import { PgDataApi } from './pgDataApi.js';

/** The promo video queries against Postgres, through the Data API stand-in. */
const url = process.env.TEST_DATABASE_URL;
const ADMIN = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const PERSON = 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001';
const checks: RenderChecks = { durationS: 18, width: 1080, height: 1920, hasAudio: true, bytes: 9_000_000, problems: [] };
const script = { lines: ['퇴근길 버스 창가에', '빗방울을 세다가'], question: '오늘 나에게 해준 말은?', tagline: '하루 한 생각' };

describe.skipIf(!url)('AuroraVideoRepository on Postgres', () => {
  let client: pg.Client;
  let repo: AuroraVideoRepository;
  let growth: AuroraGrowthRepository;
  const sql = (text: string, values: unknown[] = []) => client.query(text, values);
  let n = 0;
  const add = (day: string) =>
    repo.addVideo({ day, template: 'rain-window', personaId: null, script, caption: '오늘의 생각을 손으로 #생각', linkCode: `v-test${n++}` });
  const render = (id: string) =>
    repo.markRendered(id, {
      videoKey: `photos/promo/videos/${id}/v.mp4`,
      posterKey: `photos/promo/videos/${id}/p.jpg`,
      frameKeys: [`photos/promo/videos/${id}/f1.jpg`],
      checks,
    });

  beforeAll(async () => {
    client = new pg.Client({ connectionString: url });
    await client.connect();
    const schema = `v_${Date.now()}_${Math.floor(Math.random() * 1e6)}`;
    await client.query(`CREATE SCHEMA ${schema}`);
    await client.query(`SET search_path TO ${schema}, public`);
    const db: MigrationDb = {
      begin: async () => (await client.query('BEGIN'), 'tx'),
      exec: async (s) => (await client.query({ text: s, rowMode: 'array' })).rows,
      commit: async () => void (await client.query('COMMIT')),
      rollback: async () => void (await client.query('ROLLBACK')),
    };
    await migrate(db, loadMigrations(fileURLToPath(new URL('../src/db/migrations', import.meta.url))));
    const api = new PgDataApi(client) as unknown as RDSDataClient;
    repo = new AuroraVideoRepository('arn:cluster', 'arn:secret', 'test', api);
    growth = new AuroraGrowthRepository('arn:cluster', 'arn:secret', 'test', api);
    for (const [k, id] of [ADMIN, PERSON].entries()) {
      expect(await growth.saveProfile(id, { handle: `p${k}`, displayName: `p${k}`, bio: '', locale: 'ko', timeZone: 'Asia/Seoul' })).toBe('ok');
    }
  });
  afterAll(async () => {
    await client?.end();
  });

  it('keeps a brief with its own link code, and renders it only once', async () => {
    const id = await add('2026-12-01');
    const [v] = await repo.videosForDay('2026-12-01');
    expect(v).toMatchObject({ id, status: 'brief', script, videoKey: null, frameKeys: [], score: null, auto: false, clicks: 0 });
    expect((await sql(`SELECT channel FROM link_codes WHERE code = $1`, [v!.linkCode])).rows[0].channel).toBe('video');

    expect(await render(id)).toBe(true);
    expect(await repo.markRendered(id, { error: 'again' })).toBe(false);
    const after = await repo.video(id);
    expect(after).toMatchObject({ status: 'rendered', checks, frameKeys: [`photos/promo/videos/${id}/f1.jpg`] });

    await repo.saveReview(id, { score: 88, blockers: [], parts: { hook: 8 }, notes: '좋아요' });
    expect((await repo.video(id))?.review).toEqual({ score: 88, blockers: [], parts: { hook: 8 }, notes: '좋아요' });
  });

  it('approves on its own at most perDay a day', async () => {
    const a = await add('2026-12-02');
    const b = await add('2026-12-02');
    await render(a);
    await render(b);
    expect(await repo.autoApprove(a, '2026-12-02T12:00:00Z', 1)).toBe(true);
    expect(await repo.autoApprove(b, '2026-12-02T12:00:00Z', 1)).toBe(false);
    expect(await repo.video(a)).toMatchObject({ status: 'approved', auto: true });
    expect(await repo.video(b)).toMatchObject({ status: 'rendered', auto: false });
    expect(await repo.autoApprove(b, '2026-12-02T12:00:00Z', 2)).toBe(true);
  });

  it('lets an admin approve, skip, mark and put back, and logs each', async () => {
    const id = await add('2026-12-03');
    const unrendered = await add('2026-12-03');
    expect(await repo.decide(unrendered, ADMIN, { approve: true, slot: '2026-12-03T12:00:00Z' })).toBe(false);
    await render(id);
    expect(await repo.decide(id, ADMIN, { approve: true, caption: '새 문구', slot: '2026-12-03T12:00:00Z' })).toBe(true);
    const v = await repo.video(id);
    expect(v).toMatchObject({ status: 'approved', caption: '새 문구', auto: false });
    expect(Date.parse(v!.scheduledFor!)).toBe(Date.parse('2026-12-03T12:00:00Z'));
    expect(await repo.decide(id, ADMIN, { approve: false, slot: '2026-12-03T12:00:00Z' })).toBe(true);
    expect(await repo.video(id)).toMatchObject({ status: 'skipped', scheduledFor: null, caption: '새 문구' });
    expect(await repo.mark(id, ADMIN, 'posted')).toBe(false);
    expect(await repo.mark(id, ADMIN, 'rendered')).toBe(true);
    expect(await repo.mark(id, ADMIN, 'posted')).toBe(true);
    expect((await repo.video(id))?.status).toBe('posted');
    const { rows } = await sql(`SELECT action FROM admin_actions WHERE target_id = $1 ORDER BY at`, [id]);
    expect(rows.map((r) => r.action)).toEqual(['video_approve', 'video_skip', 'video_rendered', 'video_posted']);
  });

  it('finds due videos, records posts, and lists by tab', async () => {
    const id = await add('2026-12-04');
    await render(id);
    await repo.decide(id, ADMIN, { approve: true, scheduledFor: '2020-01-01T00:00:00Z', slot: '2026-12-04T12:00:00Z' });
    expect((await repo.dueVideos(5)).map((v) => v.id)).toContain(id);
    // Taken by that run: one starting meanwhile does not get it again.
    expect((await repo.dueVideos(5)).map((v) => v.id)).not.toContain(id);
    await repo.saveVideoProgress(id, { youtube: 'yt1' });
    expect(await repo.video(id)).toMatchObject({ status: 'approved', posted: { youtube: 'yt1' } });
    await repo.markVideoPosted(id, { youtube: 'yt1' }, 'instagram: 400 bad');
    expect(await repo.video(id)).toMatchObject({ status: 'failed', posted: { youtube: 'yt1' }, error: 'instagram: 400 bad' });
    expect((await repo.dueVideos(5)).map((v) => v.id)).not.toContain(id);
    await repo.markVideoPosted(id, { youtube: 'yt1', instagram: 'ig1' }, null);
    expect(await repo.video(id)).toMatchObject({ status: 'posted', error: null });
    expect((await repo.videos(['posted'], 10)).map((v) => v.id)).toContain(id);
    expect((await repo.videos(['brief'], 10)).every((v) => v.status === 'brief')).toBe(true);
  });

  it('counts clicks and sign-ups through the video link, apart from other links', async () => {
    const id = await add('2026-12-05');
    const v = await repo.video(id);
    await growth.recordClick(v!.linkCode, 'ios');
    expect(await growth.recordSource(PERSON, v!.linkCode)).toBe('ok');
    expect(await repo.video(id)).toMatchObject({ clicks: 1, signups: 1 });
    const stats = await growth.linkStats(100);
    expect(stats.find((l) => l.code === v!.linkCode)).toBeUndefined();
    expect(stats.find((l) => l.code === '*' && l.channel === 'video')).toMatchObject({ clicks: 1, signups: 1 });
  });

  it('expires old briefs and undecided videos only', async () => {
    const old = await add('2020-01-01');
    const decided = await add('2020-01-01');
    await render(decided);
    await repo.decide(decided, ADMIN, { approve: false, slot: '2020-01-01T12:00:00Z' });
    const gone = await repo.expire(3);
    expect(gone).toContain(old);
    expect(gone).not.toContain(decided);
    expect((await repo.video(old))?.status).toBe('expired');
  });

  it('keeps auto-posting off until saved, and logs the change', async () => {
    expect(await repo.autoSettings()).toEqual(DEFAULT_AUTO);
    await repo.saveAutoSettings(ADMIN, { enabled: true, threshold: 90, perDay: 2, channels: ['youtube'] });
    expect(await repo.autoSettings()).toEqual({ enabled: true, threshold: 90, perDay: 2, channels: ['youtube'] });
    const { rows } = await sql(`SELECT action, note FROM admin_actions WHERE action LIKE 'video_auto%'`);
    expect(rows).toEqual([{ action: 'video_auto_on', note: '90점, 하루 2개, youtube' }]);
  });
});
