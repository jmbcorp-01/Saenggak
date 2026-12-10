import { describe, expect, it } from 'vitest';
import { foldQuotes, translateFeed } from '../src/posts/feed.js';
import { editPost, publishPost, publishQuote } from '../src/posts/publish.js';
import { compose } from '../src/push/messages.js';
import { checkQuote, quoteLift, quoteWeight, tidyQuote } from '../src/rules/quote.js';
import type { ContentFilter, FeedPost } from '../src/services/ports.js';
import { humanSession, MemoryRepo } from './helpers.js';

const TEXT = '요즘은 조용한 아침에 창문을 열고 바람 소리를 듣는 시간이 하루 중 가장 좋다. 그 짧은 순간이 나를 다시 사람으로 만든다.';
const LINE = '나도 오늘 그런 시간이 있었어요.';
const embedder = { embed: async () => Array(1024).fill(0.01) };

function setup(moderate: ContentFilter['moderate'] = async () => ({ allowed: true })) {
  const repo = new MemoryRepo();
  const seen: { text: string; quoting?: string }[] = [];
  const filter: ContentFilter = {
    moderate: async (text, opts) => {
      seen.push({ text, quoting: opts?.quoting });
      return moderate(text, opts);
    },
    moderateProfile: async () => true,
  };
  return { repo, seen, deps: { repo, filter, embedder } };
}

async function original(deps: ReturnType<typeof setup>['deps'], authorId = 'writer') {
  const r = await publishPost(deps, { authorId, text: TEXT, session: humanSession(TEXT) });
  if (r.kind !== 'published') throw new Error(r.kind);
  return r.postId;
}

const quote = (deps: ReturnType<typeof setup>['deps'], quoteOf: string, authorId = 'reader', text = LINE) =>
  publishQuote(deps, { authorId, text, session: humanSession(text), quoteOf });

describe('quote rules', () => {
  it('keeps one line', () => {
    expect(tidyQuote('  나도\n그랬어요   정말 \r\n ')).toBe('나도 그랬어요 정말');
  });

  it('needs 5 to 80 Korean characters and refuses a line copied from the post', () => {
    expect(checkQuote('좋아요', TEXT)).toBe('too_short');
    expect(checkQuote('가'.repeat(81), TEXT)).toBe('too_long');
    expect(checkQuote('가'.repeat(80), TEXT)).toBe('ok');
    expect(checkQuote('그 짧은 순간이 나를 다시', TEXT)).toBe('copied');
    expect(checkQuote('그짧은 순간이, 나를 다시!', TEXT)).toBe('copied');
    expect(checkQuote('......!!!!??', TEXT)).toBe('too_short');
    expect(checkQuote(LINE, TEXT)).toBe('ok');
  });

  it('fades by half a day, halves for each repeat and for mutual follows', () => {
    expect(quoteWeight({ hoursAgo: 0, earlierFromSamePerson: 0, mutual: false })).toBe(1);
    expect(quoteWeight({ hoursAgo: 24, earlierFromSamePerson: 0, mutual: false })).toBeCloseTo(0.5);
    expect(quoteWeight({ hoursAgo: 72, earlierFromSamePerson: 0, mutual: false })).toBeCloseTo(0.125);
    expect(quoteWeight({ hoursAgo: 0, earlierFromSamePerson: 2, mutual: false })).toBeCloseTo(0.25);
    expect(quoteWeight({ hoursAgo: 0, earlierFromSamePerson: 0, mutual: true })).toBeCloseTo(0.5);
  });

  it('lifts on a log scale', () => {
    const fresh = (n: number) => Array.from({ length: n }, () => ({ hoursAgo: 0, earlierFromSamePerson: 0, mutual: false }));
    expect(quoteLift([])).toBe(1);
    expect(quoteLift(fresh(1))).toBeCloseTo(1 + Math.log(2));
    // Each of the first ten quotes adds far more than each of the next ninety.
    const early = (quoteLift(fresh(10)) - quoteLift(fresh(1))) / 9;
    const late = (quoteLift(fresh(100)) - quoteLift(fresh(10))) / 90;
    expect(early).toBeGreaterThan(late * 5);
  });
});

describe('publishQuote', () => {
  it('saves a typed line on the post, judged as a reaction to it', async () => {
    const { repo, deps, seen } = setup();
    const id = await original(deps);
    const r = await quote(deps, id);
    expect(r.kind).toBe('quoted');
    const saved = repo.posts.at(-1)!;
    expect(saved).toMatchObject({ authorId: 'reader', body: LINE, quoteOf: id, status: 'published' });
    expect(saved.embedding).toBeUndefined();
    expect(seen.at(-1)).toEqual({ text: LINE, quoting: TEXT });
    if (r.kind === 'quoted') expect(repo.scores.get(r.postId)?.thought).toBeGreaterThanOrEqual(0);
  });

  it('is not a writing day or a post', async () => {
    const { repo, deps } = setup();
    const id = await original(deps);
    await quote(deps, id);
    expect(await repo.writingDays('reader')).toBe(0);
    expect((await repo.writerStats('reader')).posts).toBe(0);
  });

  it('refuses own posts, quotes of quotes, a second quote and missing posts', async () => {
    const { deps } = setup();
    const id = await original(deps);
    expect((await quote(deps, id, 'writer')).kind).toBe('self');
    const first = await quote(deps, id);
    expect((await quote(deps, id)).kind).toBe('already_quoted');
    if (first.kind !== 'quoted') throw new Error(first.kind);
    expect((await quote(deps, first.postId, 'third')).kind).toBe('not_quotable');
    expect((await quote(deps, '00000000-0000-4000-8000-999999999999')).kind).toBe('not_found');
  });

  it('checks the line before calling the filter', async () => {
    const { deps, seen } = setup();
    const id = await original(deps);
    const before = seen.length;
    expect(await quote(deps, id, 'reader', '좋아요')).toEqual({ kind: 'invalid_quote', verdict: 'too_short' });
    expect(await quote(deps, id, 'reader', '그 짧은 순간이 나를 다시')).toEqual({ kind: 'invalid_quote', verdict: 'copied' });
    const pasted = await publishQuote(deps, {
      authorId: 'reader',
      text: LINE,
      session: { events: [{ t: 0, i: [...LINE].length, d: 0, s: 'keyboard' }], rejectedPastes: 0 },
      quoteOf: id,
    });
    expect(pasted.kind).toBe('not_human');
    expect(seen.length).toBe(before);
  });

  it('keeps a blocked line as a blocked quote', async () => {
    const { repo, deps } = setup(async (_t, opts) => (opts?.quoting ? { allowed: false, reason: 'profanity' } : { allowed: true }));
    const id = await original(deps);
    const r = await quote(deps, id);
    expect(r).toMatchObject({ kind: 'blocked', reason: 'profanity' });
    expect(repo.posts.at(-1)).toMatchObject({ status: 'blocked', quoteOf: id });
    // Blocked lines don't stop a later quote.
    expect((await quote(deps, id)).kind).toBe('blocked');
  });

  it('cannot be edited', async () => {
    const { deps } = setup();
    const id = await original(deps);
    const r = await quote(deps, id);
    if (r.kind !== 'quoted') throw new Error(r.kind);
    const e = await editPost(deps, { authorId: 'reader', postId: r.postId, text: LINE, session: humanSession(LINE) });
    expect(e.kind).toBe('locked');
  });
});

const feedPost = (id: string, over: Partial<FeedPost> = {}): FeedPost => ({
  id,
  authorId: `a-${id}`,
  authorHandle: id,
  authorName: id,
  photoKey: null,
  body: `body ${id}`,
  lang: 'ko',
  typingMs: 1,
  empathyCount: 0,
  empathizedByMe: false,
  bookmarkedByMe: false,
  createdAt: '2026-12-10T00:00:00Z',
  editedAt: null,
  authorLevel: 1,
  authorLastPostAt: null,
  ...over,
});
const carried = (id: string, lang = 'ko') => ({
  id,
  authorId: `a-${id}`,
  authorHandle: id,
  authorName: id,
  photoKey: null,
  body: `body ${id}`,
  lang,
  createdAt: '2026-12-10T00:00:00Z',
});

describe('feed folding', () => {
  it('shows a post once: lines whose post is on the page, and repeat lines, are left out', () => {
    const page = [
      feedPost('q1', { kind: 'quote', quoteOf: carried('o1') }),
      feedPost('o1'),
      feedPost('q2', { kind: 'quote', quoteOf: carried('o2') }),
      feedPost('q3', { kind: 'quote', quoteOf: carried('o2') }),
      feedPost('q4', { kind: 'quote', quoteOf: null }),
    ];
    expect(foldQuotes(page).map((p) => p.id)).toEqual(['o1', 'q2', 'q4']);
  });

  it('translates the carried post too', async () => {
    const repo = new MemoryRepo();
    const calls: string[] = [];
    const translator = { translate: async (t: string) => (calls.push(t), `EN ${t}`) };
    const [p] = await translateFeed({ repo, translator }, [feedPost('q1', { kind: 'quote', quoteOf: carried('o1') })], 'en');
    expect(p!.translation).toEqual({ lang: 'en', body: 'EN body q1' });
    expect(p!.quoteOf?.translation).toEqual({ lang: 'en', body: 'EN body o1' });
    expect(calls).toHaveLength(2);
  });
});

describe('quote alerts', () => {
  it('tells the writer who passed their thought on', () => {
    const b = { userId: 'u', lang: 'ko', kind: 'quote' as const, count: 1, actorId: 'a', actorName: '서하', postId: 'p', excerpt: LINE };
    expect(compose(b)).toEqual({ title: '서하님이 내 생각을 퍼갔어요', body: LINE, data: { kind: 'quote', postId: 'p' } });
    expect(compose({ ...b, count: 3, lang: 'en' }).title).toBe('서하 and 2 others passed on your thought');
  });
});

describe('quote routes', () => {
  const U1 = '11111111-1111-4111-8111-111111111111';
  const U2 = '22222222-2222-4222-8222-222222222222';
  const event = (routeKey: string, over: Record<string, unknown> & { sub?: string } = {}) =>
    ({
      routeKey,
      requestContext: { authorizer: { jwt: { claims: { sub: over.sub ?? U1 }, scopes: [] } } },
      queryStringParameters: {},
      pathParameters: {},
      isBase64Encoded: false,
      ...over,
    }) as never;
  const parse = (r: unknown) => {
    const res = r as { statusCode: number; body?: string };
    return { status: res.statusCode, body: res.body ? JSON.parse(res.body) : null };
  };

  it('POST /posts with quoteOf saves a line once', async () => {
    const { writeHandler } = await import('../src/handlers/write.js');
    const { repo, deps } = setup();
    const write = writeHandler({ ...deps, photoChecker: { check: async () => ({ ok: true }) }, photoStore: { put: async () => {}, remove: async () => {} } });
    const id = await original(deps, U2);
    const body = JSON.stringify({ text: LINE, session: humanSession(LINE), quoteOf: id });
    const first = parse(await write(event('POST /posts', { body })));
    expect(first.status).toBe(201);
    expect(first.body).toMatchObject({ quote: true });
    expect(repo.actions.at(-1)).toEqual({ userId: U1, kind: 'post' });
    expect(parse(await write(event('POST /posts', { body }))).body).toEqual({ error: 'already_quoted' });
    expect(parse(await write(event('POST /posts', { body, sub: U2 }))).body).toEqual({ error: 'self' });
    const bad = JSON.stringify({ text: LINE, session: humanSession(LINE), quoteOf: 'nope' });
    expect(parse(await write(event('POST /posts', { body: bad }))).status).toBe(400);
    const short = JSON.stringify({ text: '좋아', session: humanSession('좋아'), quoteOf: id });
    expect(parse(await write(event('POST /posts', { body: short, sub: '33333333-3333-4333-8333-333333333333' }))).body).toEqual({
      error: 'invalid_quote',
      verdict: 'too_short',
    });
  });

  it('GET /posts/{id}/quotes lists the lines with photo links', async () => {
    const { apiHandler } = await import('../src/handlers/api.js');
    const { MemorySocial } = await import('./helpers.js');
    const repo = new MemoryRepo();
    const O = '33333333-3333-4333-8333-333333333333';
    repo.feedPosts = [feedPost('q1', { kind: 'quote', quoteOf: { ...carried(O), photoKey: 'photos/x.jpg' } })];
    const api = apiHandler({
      repo,
      social: new MemorySocial(),
      translator: { translate: async (t: string) => t },
      photoStore: { put: async () => {}, remove: async () => {} },
      users: { deleteUser: async () => {} },
      embedder,
    });
    const r = parse(await api(event('GET /posts/{id}/quotes', { pathParameters: { id: O }, queryStringParameters: { lang: 'ko' } })));
    expect(r.status).toBe(200);
    expect(r.body.items.map((p: { id: string }) => p.id)).toEqual(['q1']);
    expect(r.body.items[0].quoteOf.id).toBe(O);
    expect('photoUrl' in r.body.items[0].quoteOf).toBe(true);
    expect(parse(await api(event('GET /posts/{id}/quotes', { pathParameters: { id: 'x' } }))).status).toBe(400);
  });
});
