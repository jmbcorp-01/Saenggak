import { fileURLToPath } from 'node:url';
import type { RDSDataClient } from '@aws-sdk/client-rds-data';
import pg from 'pg';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { loadMigrations, migrate, type MigrationDb } from '../src/db/migrate.js';
import { AuroraGrowthRepository } from '../src/services/growthRepository.js';
import type { FoundPlace, PersonaInput } from '../src/services/outreachPorts.js';
import { AuroraOutreachRepository } from '../src/services/outreachRepository.js';
import { PgDataApi } from './pgDataApi.js';

/** The outreach queries against Postgres, through the Data API stand-in. */
const url = process.env.TEST_DATABASE_URL;
const ADMIN = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const PEOPLE = Array.from({ length: 11 }, (_, k) => `aaaaaaaa-aaaa-4aaa-8aaa-${String(k).padStart(12, '0')}`);

const input: PersonaInput = {
  name: '20대 필사러',
  ageBand: '20대',
  gender: 'female',
  interests: ['필사', '독서, 산책'],
  description: '좋은 문장을 옮겨 적는 사람들',
  why: '손으로 쓰는 걸 좋아한다',
  keywords: ['필사', '오늘의문장'],
};

const found = (over: Partial<FoundPlace> = {}): FoundPlace => ({
  kind: 'cafe',
  name: '필사 모임',
  url: '',
  audience: '',
  audienceSize: null,
  note: 'Claude 제안',
  source: 'claude',
  verified: false,
  ...over,
});

describe.skipIf(!url)('AuroraOutreachRepository on Postgres', () => {
  let client: pg.Client;
  let repo: AuroraOutreachRepository;
  let growth: AuroraGrowthRepository;
  const sql = (text: string, values: unknown[] = []) => client.query(text, values);

  beforeAll(async () => {
    client = new pg.Client({ connectionString: url });
    await client.connect();
    const schema = `o_${Date.now()}_${Math.floor(Math.random() * 1e6)}`;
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
    repo = new AuroraOutreachRepository('arn:cluster', 'arn:secret', 'test', api);
    growth = new AuroraGrowthRepository('arn:cluster', 'arn:secret', 'test', api);
    for (const [k, id] of [ADMIN, ...PEOPLE].entries()) {
      expect(await growth.saveProfile(id, { handle: `p${k}`, displayName: `p${k}`, bio: '', locale: 'ko', timeZone: 'Asia/Seoul' })).toBe('ok');
      await sql(`UPDATE users SET created_at = now() - make_interval(days => $2) WHERE id = $1`, [id, 30 - k]);
    }
  });
  afterAll(async () => {
    await client?.end();
  });

  it('keeps who signs the drafts, and replaces it on a save', async () => {
    // Until one is saved, the company's own sender signs.
    expect(await repo.sender()).toEqual({ name: '서진호', role: '대표', company: 'JMB Corporation', email: 'support@saenggak.app' });
    await repo.saveSender(ADMIN, { name: '홍길동', role: '대표', company: 'JMB Corporation', email: 'hello@saenggak.app' });
    await repo.saveSender(ADMIN, { name: '홍길동', role: '대표이사', company: 'JMB Corporation', email: 'support@saenggak.app' });
    expect(await repo.sender()).toEqual({ name: '홍길동', role: '대표이사', company: 'JMB Corporation', email: 'support@saenggak.app' });
  });

  it('counts people and when the first goal was reached', async () => {
    const g = await repo.goals();
    expect(g.users).toBe(12);
    expect(g.reached[0]).not.toBeNull();
    expect(g.reached.slice(1)).toEqual([null, null, null]);
    // The 10th person joined 21 days ago.
    expect(Math.round((Date.now() - Date.parse(g.reached[0]!)) / 86_400_000)).toBe(21);
    expect(g.signups14).toBe(0);
  });

  it('keeps personas with their lists, and changes only what is sent', async () => {
    const [id] = await repo.addPersonas(ADMIN, [input], 'suggested');
    const p = await repo.persona(id!);
    expect(p).toMatchObject({ name: '20대 필사러', gender: 'female', interests: ['필사', '독서 산책'], keywords: ['필사', '오늘의문장'], status: 'suggested', places: 0 });
    expect(await repo.updatePersona(ADMIN, id!, { status: 'active' })).toBe(true);
    expect((await repo.persona(id!))?.name).toBe('20대 필사러');
    expect((await repo.personas(['active'])).map((x) => x.id)).toEqual([id]);
    expect(await repo.personas(['archived'])).toEqual([]);
    expect(await repo.personaNames()).toEqual(['20대 필사러']);
    const { rows } = await sql(`SELECT action FROM admin_actions ORDER BY at`);
    expect(rows.map((r) => r.action)).toEqual(['persona_add', 'persona_active']);
  });

  it('adds a place once, and lets a search with numbers confirm a guess', async () => {
    const [id] = await repo.addPersonas(ADMIN, [{ ...input, name: '30대 퇴근 기록러' }], 'active');
    expect(await repo.addPlaces(id!, [found(), found({ name: '필사 모임 ' .trim().toUpperCase() })])).toBe(1);
    expect(await repo.addPlaces(id!, [found({ url: 'https://cafe.naver.com/pilsa', audience: '글 12개', audienceSize: 12, source: 'naver', verified: true })])).toBe(0);
    const [place] = await repo.places(id!);
    expect(place).toMatchObject({ url: 'https://cafe.naver.com/pilsa', audienceSize: 12, verified: true, source: 'claude', status: 'new' });
    expect(await repo.addPlaces('99999999-9999-4999-8999-999999999999', [found()])).toBe(0);
  });

  it('gives a place its own link code on the first draft and counts sign-ups per persona', async () => {
    const [id] = await repo.addPersonas(ADMIN, [{ ...input, name: '대학생 글쓰기 동아리' }], 'active');
    await repo.addPlaces(id!, [found({ kind: 'community', name: '에브리타임' })]);
    const [place] = await repo.places(id!);
    expect(await repo.saveDraft(place!.id, '첫 초안', 'o-first1', '동아리 · 에브리타임', 'community')).toBe('o-first1');
    expect(await repo.saveDraft(place!.id, '다시 쓴 초안', 'o-second', '동아리 · 에브리타임', 'community')).toBe('o-first1');
    const after = await repo.place(place!.id);
    expect(after).toMatchObject({ draft: '다시 쓴 초안', linkCode: 'o-first1', status: 'drafted' });
    expect((await sql(`SELECT count(*)::int AS n FROM link_codes WHERE code = 'o-second'`)).rows[0].n).toBe(0);

    await growth.recordClick('o-first1', 'ios');
    await sql(`UPDATE users SET created_at = now() WHERE id = $1`, [PEOPLE[10]]);
    expect(await growth.recordSource(PEOPLE[10]!, 'O-FIRST1')).toBe('ok');
    expect(await repo.place(place!.id)).toMatchObject({ clicks: 1, signups: 1 });
    expect(await repo.persona(id!)).toMatchObject({ places: 1, clicks: 1, signups: 1, contacted: 0 });

    expect(await repo.updatePlace(ADMIN, place!.id, { status: 'contacted' })).toBe(true);
    const contacted = await repo.place(place!.id);
    expect(contacted?.contactedAt).not.toBeNull();
    expect((await repo.persona(id!))?.contacted).toBe(1);
    expect(await repo.updatePlace(ADMIN, '99999999-9999-4999-8999-999999999999', { status: 'skipped' })).toBe(false);

    // The link shows on the links page with its persona's label.
    expect((await growth.linkStats(100)).find((l) => l.code === 'o-first1')).toMatchObject({ channel: 'community', signups: 1 });
  });
});
