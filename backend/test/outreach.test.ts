import { describe, expect, it } from 'vitest';
import { adminHandler } from '../src/handlers/admin.js';
import type { Event } from '../src/handlers/http.js';
import { composeDraft, draftOutreach, findPlaces, withLink } from '../src/outreach/flows.js';
import { channelFactsFrom, koreanCount, NaverCafeFinder, YouTubeFinder, findersFrom, youtubeChannelFacts, youtubeChannelFilter } from '../src/services/finders.js';
import type {
  FoundPlace,
  OutreachStore,
  Persona,
  PersonaInput,
  Place,
  PlaceFinder,
  Sender,
  Strategist,
} from '../src/services/outreachPorts.js';
import { channelOf } from '../src/services/outreachPorts.js';
import { cleanPersona, plainSubject, safeUrl } from '../src/services/strategist.js';
import type { AdminRepository } from '../src/services/ports.js';
import type { GrowthAdmin } from '../src/services/growthPorts.js';

const ADMIN = '11111111-1111-4111-8111-111111111111';
const PERSONA = '44444444-4444-4444-8444-444444444444';
const PLACE = '55555555-5555-4555-8555-555555555555';

const input: PersonaInput = {
  name: '20대 필사러',
  ageBand: '20대',
  gender: 'female',
  interests: ['필사', '독서'],
  description: '좋은 문장을 손으로 옮겨 적는 사람들',
  why: '직접 쓰는 글을 좋아한다',
  keywords: ['필사', '오늘의문장', '감성글귀', '하루기록'],
};

const persona = (over: Partial<Persona> = {}): Persona => ({
  ...input,
  id: PERSONA,
  status: 'active',
  createdAt: '2026-11-30',
  places: 0,
  contacted: 0,
  clicks: 0,
  signups: 0,
  active7: 0,
  ...over,
});

const found = (over: Partial<FoundPlace> = {}): FoundPlace => ({
  kind: 'hashtag',
  name: '필사',
  url: '',
  audience: '',
  audienceSize: null,
  note: '',
  source: 'claude',
  verified: false,
  ...over,
});

function fakeStore() {
  const log: string[] = [];
  const places: Place[] = [];
  const personas: Persona[] = [persona()];
  let sender: Sender | null = null;
  const store: OutreachStore = {
    goals: async () => ({ users: 42, active7: 12, signups14: 20, reached: ['2026-11-01', null, null, null] }),
    personas: async (st) => (log.push(`personas ${st.join(',')}`), personas),
    persona: async (id) => personas.find((p) => p.id === id) ?? null,
    personaNames: async () => personas.map((p) => p.name),
    addPersonas: async (_a, items, status) => (log.push(`add ${items.length} ${status}`), items.map((_, k) => `id-${k}`)),
    updatePersona: async (_a, id, p) => (log.push(`update ${id} ${p.status ?? '-'} ${p.name ?? '-'}`), id === PERSONA),
    places: async () => places,
    place: async (id) => places.find((p) => p.id === id) ?? null,
    addPlaces: async (pid, items) => {
      log.push(`places ${pid} ${items.map((i) => `${i.source}:${i.name}`).join(',')}`);
      let n = 0;
      for (const i of items) {
        if (places.some((p) => p.kind === i.kind && p.name.toLowerCase() === i.name.toLowerCase())) continue;
        places.push({
          ...i,
          id: n === 0 && places.length === 0 ? PLACE : `p-${places.length}`,
          personaId: pid,
          status: 'new',
          draft: '',
          linkCode: null,
          contactedAt: null,
          createdAt: '',
          clicks: 0,
          signups: 0,
        });
        n++;
      }
      return n;
    },
    updatePlace: async (_a, id, p) => (log.push(`place ${id} ${p.status ?? '-'}`), id === PLACE),
    saveDraft: async (id, draft, code, label, channel) => {
      log.push(`draft ${id} ${code.slice(0, 2)} ${label} ${channel}`);
      const p = places.find((x) => x.id === id)!;
      p.draft = draft;
      p.linkCode ??= code;
      return p.linkCode;
    },
    sender: async () => sender,
    saveSender: async (_a, x) => {
      log.push(`sender ${x.name}`);
      sender = x;
    },
  };
  return { store, log, places };
}

const strategist = (over: Partial<Strategist> = {}): Strategist => ({
  personas: async (n) => Array.from({ length: n }, (_, k) => ({ ...input, name: `묶음 ${k}` })),
  places: async () => [found(), found({ kind: 'cafe', name: '필사하는 사람들' })],
  outreach: async () => ({ subject: '필사 카페에 인사드려요', message: '안녕하세요, 생각 팀이에요. {link} 에서 써 보세요.' }),
  ...over,
});

const finder = (source: 'youtube' | 'naver', result: FoundPlace[] | Error): PlaceFinder => ({
  source,
  find: async () => {
    if (result instanceof Error) throw result;
    return result;
  },
});

const event = (routeKey: string, over: Partial<Event> = {}): Event =>
  ({
    routeKey,
    requestContext: { authorizer: { jwt: { claims: { sub: ADMIN, 'cognito:groups': '[admins]' }, scopes: [] } } },
    queryStringParameters: {},
    pathParameters: {},
    isBase64Encoded: false,
    ...over,
  }) as unknown as Event;

const parse = (r: unknown) => {
  const res = r as { statusCode: number; body?: string };
  return { status: res.statusCode, body: res.body ? JSON.parse(res.body) : null };
};

function handler(over: { strategist?: Strategist; finders?: PlaceFinder[]; secret?: Record<string, unknown> } = {}) {
  const s = fakeStore();
  const secret: Record<string, unknown> = over.secret ?? { threadsToken: 'keep-this-token' };
  const h = adminHandler({
    admin: {} as AdminRepository,
    photoStore: { put: async () => {}, remove: async () => {} },
    growth: {} as GrowthAdmin,
    pickNow: async () => 0,
    channels: async () => [],
    outreach: s.store,
    strategist: over.strategist ?? strategist(),
    finders: async () => over.finders ?? [],
    site: 'https://saenggak.app',
    tokens: {
      read: async () => ({ ...secret }),
      patch: async (p) => {
        Object.assign(secret, p);
        for (const k of Object.keys(secret)) if (secret[k] === undefined) delete secret[k];
        return { ...secret };
      },
    },
  });
  return { h, secret, ...s };
}

describe('outreach flows', () => {
  it('puts the link where Claude marked it, or at the end', () => {
    expect(withLink('여기 {link} 에서', 'https://x/i/o-abc')).toBe('여기 https://x/i/o-abc 에서');
    expect(withLink('링크 없이 끝', 'L')).toBe('링크 없이 끝\n\nL');
  });

  it('adds places from Claude and every search API, and reports a failed one', async () => {
    const { store, log } = fakeStore();
    const report = await findPlaces(
      {
        store,
        strategist: strategist(),
        finders: [
          finder('youtube', [found({ kind: 'youtube', name: '필사 채널', source: 'youtube', verified: true })]),
          finder('naver', new Error('401')),
        ],
      },
      persona(),
    );
    expect(report.found).toEqual({ claude: 2, youtube: 3 });
    expect(report.failed).toEqual(['naver']);
    // One YouTube channel found for each of the first three keywords, the same one: added once.
    expect(report.added).toBe(3);
    // Verified places go first, so they win a clash with a guess.
    expect(log.at(-1)).toMatch(/^places .* youtube:필사 채널/);
  });

  it('still adds search results when Claude is down', async () => {
    const { store } = fakeStore();
    const report = await findPlaces(
      {
        store,
        strategist: strategist({ places: async () => Promise.reject(new Error('down')) }),
        finders: [finder('youtube', [found({ kind: 'youtube', name: 'a', source: 'youtube', verified: true })])],
      },
      persona(),
    );
    expect(report.failed).toEqual(['claude']);
    expect(report.added).toBe(1);
  });

  it('drafts with the place’s own link, and keeps the first link on a redraft', async () => {
    const { store, places, log } = fakeStore();
    await store.addPlaces(PERSONA, [found({ kind: 'cafe', name: '필사 카페' })]);
    const first = await draftOutreach({ store, strategist: strategist(), site: 'https://saenggak.app' }, PLACE);
    expect(first?.link).toMatch(/^https:\/\/saenggak\.app\/i\/o-[a-z2-9]{6}$/);
    expect(first?.draft).toContain(first!.link);
    expect(log.at(-1)).toBe(`draft ${PLACE} o- 20대 필사러 · 필사 카페 community`);
    const again = await draftOutreach({ store, strategist: strategist(), site: 'https://saenggak.app' }, PLACE);
    expect(again?.link).toBe(first?.link);
    expect(places[0]!.linkCode).toBe(first!.link.split('/').at(-1));
    expect(await draftOutreach({ store, strategist: strategist(), site: '' }, 'nope')).toBeNull();
  });

  it('keeps the subject a plain hello, without a pitch tag', () => {
    expect(plainSubject("[제휴 문의] '시 필사' 영상 잘 봤습니다")).toBe("'시 필사' 영상 잘 봤습니다");
    expect(plainSubject('  [기사 제안]  손으로 쓰는 일기 앱')).toBe('손으로 쓰는 일기 앱');
    expect(plainSubject("'시 필사' 영상 잘 봤습니다")).toBe("'시 필사' 영상 잘 봤습니다");
  });

  it('signs a direct message in code and says how to opt out', () => {
    const me = { name: '홍길동', role: '대표', company: 'JMB Corporation', email: 'hello@saenggak.app' };
    const text = { subject: "'시 필사' 영상 잘 봤습니다, 새로 시작한 작은 앱에서 인사드려요", message: '필사하는 밤님, 안녕하세요. {link}' };
    const d = composeDraft('youtube', text, 'https://saenggak.app/i/o-abc', me);
    expect(d).toBe(
      [
        "제목: '시 필사' 영상 잘 봤습니다, 새로 시작한 작은 앱에서 인사드려요",
        '필사하는 밤님, 안녕하세요. https://saenggak.app/i/o-abc',
        '홍길동 드림\n대표 · JMB Corporation (생각 Saenggak)\nhello@saenggak.app · saenggak.app',
        '채널 정보에 공개된 비즈니스 연락처로 한 번만 보내드렸습니다. 원하지 않으시면 "수신 거부"라고만 회신해 주세요. 다시 연락드리지 않겠습니다.',
      ].join('\n\n'),
    );
    // Without a sender it still says who it is from and how to opt out.
    expect(composeDraft('instagram', text, 'L', null)).toContain('JMB Corporation · saenggak.app\n\n프로필에 공개된');
    // A board post gets a one-line sign-off, a hashtag caption nothing extra.
    expect(composeDraft('cafe', { subject: '글 제목', message: '본문 {link}' }, 'L', me)).toBe(
      '제목: 글 제목\n\n본문 L\n\n생각을 만든 JMB Corporation 홍길동 드림',
    );
    expect(composeDraft('hashtag', { subject: '', message: '캡션 {link} #필사' }, 'L', me)).toBe('캡션 L #필사');
  });

  it('gives Claude the channel’s real videos and the sender, and drafts even when the read fails', async () => {
    const { store } = fakeStore();
    await store.addPlaces(PERSONA, [found({ kind: 'youtube', name: '필사하는 밤', url: 'https://www.youtube.com/@pilsa' })]);
    await store.saveSender('a', { name: '홍길동', role: '대표', company: 'JMB Corporation', email: 'hello@saenggak.app' });
    const seen: unknown[] = [];
    const s = strategist({
      outreach: async (_p, _pl, extra) => (seen.push(extra), { subject: 's', message: 'm {link}' }),
    });
    const facts = { title: '필사하는 밤', description: '매일 밤 시를 옮겨 씁니다', recentVideos: ['윤동주 시 필사'] };
    const d = await draftOutreach({ store, strategist: s, site: 'https://saenggak.app', channelFacts: async () => facts }, PLACE);
    expect(seen[0]).toEqual({ facts, sender: expect.objectContaining({ name: '홍길동' }) });
    expect(d?.draft).toContain('홍길동 드림');
    await draftOutreach(
      { store, strategist: s, site: 'https://saenggak.app', channelFacts: async () => Promise.reject(new Error('403')) },
      PLACE,
    );
    expect(seen[1]).toEqual(expect.objectContaining({ facts: null }));
  });

  it('counts each kind of place under a link channel', () => {
    expect(channelOf('hashtag')).toBe('instagram');
    expect(channelOf('cafe')).toBe('community');
    expect(channelOf('media')).toBe('press');
    expect(channelOf('youtube')).toBe('youtube');
  });
});

describe('cleaning what Claude or a form sends', () => {
  it('needs a name, and keeps fields short', () => {
    expect(cleanPersona({ name: '  ' })).toBeNull();
    const p = cleanPersona({ name: 'a', gender: 'robot', keywords: ['#필사', 3, ''], interests: 'x' })!;
    expect(p.gender).toBe('any');
    expect(p.keywords).toEqual(['필사']);
    expect(p.interests).toEqual([]);
  });

  it('keeps only web addresses', () => {
    expect(safeUrl('javascript:alert(1)')).toBe('');
    expect(safeUrl('not a url')).toBe('');
    expect(safeUrl('https://cafe.naver.com/abc')).toBe('https://cafe.naver.com/abc');
  });
});

describe('search APIs', () => {
  const reply = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

  it('reads counts the Korean way', () => {
    expect(koreanCount(870)).toBe('870');
    expect(koreanCount(3400)).toBe('3.4천');
    expect(koreanCount(12_300)).toBe('1.2만');
    expect(koreanCount(123_000)).toBe('12만');
    expect(koreanCount(250_000_000)).toBe('2.5억');
  });

  it('finds YouTube channels with subscriber counts', async () => {
    const urls: string[] = [];
    const f = new YouTubeFinder('key-123456789', async (u) => {
      urls.push(String(u));
      return String(u).includes('/search?')
        ? reply({ items: [{ id: { channelId: 'UC1' } }, { id: { channelId: 'UC2' } }] })
        : reply({
            items: [
              { id: 'UC1', snippet: { title: '필사하는 밤', customUrl: '@pilsa' }, statistics: { subscriberCount: '123000', videoCount: '40' } },
              { id: 'UC2', snippet: { title: '숨긴 채널' }, statistics: { hiddenSubscriberCount: true } },
            ],
          });
    });
    const out = await f.find('필사');
    expect(urls[0]).toContain('regionCode=KR');
    expect(urls[1]).toContain('id=UC1%2CUC2');
    expect(out).toEqual([
      expect.objectContaining({ name: '필사하는 밤', url: 'https://www.youtube.com/@pilsa', audience: '구독자 12만명', audienceSize: 123000, verified: true }),
      expect.objectContaining({ name: '숨긴 채널', url: 'https://www.youtube.com/channel/UC2', audience: '', audienceSize: null }),
    ]);
  });

  it('reads a YouTube channel’s description and newest video titles', async () => {
    expect(youtubeChannelFilter('https://www.youtube.com/@pilsa')).toEqual({ forHandle: '@pilsa' });
    expect(youtubeChannelFilter('https://www.youtube.com/channel/UC1')).toEqual({ id: 'UC1' });
    expect(youtubeChannelFilter('https://evil.example/@pilsa')).toBeNull();
    expect(youtubeChannelFilter('not a url')).toBeNull();
    const urls: string[] = [];
    const facts = await youtubeChannelFacts('key-123456789', 'https://www.youtube.com/@pilsa', async (u) => {
      urls.push(String(u));
      return String(u).includes('/channels?')
        ? reply({ items: [{ snippet: { title: '필사하는 밤', description: '매일 밤 시를 옮겨 씁니다' }, contentDetails: { relatedPlaylists: { uploads: 'UU1' } } }] })
        : reply({ items: [{ snippet: { title: '윤동주 시 필사' } }, { snippet: { title: 'Private video' } }, { snippet: { title: '첫눈 오는 밤' } }] });
    });
    expect(urls[0]).toContain('forHandle=%40pilsa');
    expect(urls[1]).toContain('playlistId=UU1');
    expect(facts).toEqual({ title: '필사하는 밤', description: '매일 밤 시를 옮겨 씁니다', recentVideos: ['윤동주 시 필사', '첫눈 오는 밤'] });
    // Without a key, or for a place that is not a YouTube channel, nothing is read.
    const none = channelFactsFrom({}, async () => {
      throw new Error('should not fetch');
    });
    expect(await none(found({ kind: 'youtube', url: 'https://www.youtube.com/@pilsa' }))).toBeNull();
  });

  it('ranks Naver cafes by how many matching articles they hold', async () => {
    let headers: Record<string, string> = {};
    let url = '';
    const items = [
      ...Array(5).fill({ cafename: '<b>필사</b> 모임', cafeurl: 'https://cafe.naver.com/pilsa' }),
      ...Array(2).fill({ cafename: '책 읽는 밤', cafeurl: 'https://cafe.naver.com/books' }),
      { cafename: '한 번', cafeurl: 'https://cafe.naver.com/once' },
      { cafename: '엉뚱한 곳', cafeurl: 'https://evil.example/x' },
    ];
    const f = new NaverCafeFinder('id-123456789', 'secret-12345', async (u, init) => {
      url = String(u);
      headers = (init?.headers ?? {}) as Record<string, string>;
      return reply({ items });
    });
    const out = await f.find('필사');
    expect(url).toMatch(/^https:\/\/naverapihub\.apigw\.ntruss\.com\/search\/v1\/cafearticle\?query=/);
    expect(headers['X-NCP-APIGW-API-KEY-ID']).toBe('id-123456789');
    expect(headers['X-NCP-APIGW-API-KEY']).toBe('secret-12345');
    expect(out.map((c) => [c.name, c.audienceSize])).toEqual([
      ['필사 모임', 5],
      ['책 읽는 밤', 2],
    ]);
  });

  it('a failed search says why', async () => {
    const f = new YouTubeFinder('key-123456789', async () => reply({ error: { message: 'quotaExceeded' } }, 403));
    await expect(f.find('x')).rejects.toThrow('403 quotaExceeded');
    const n = new NaverCafeFinder('id-123456789', 'secret-12345', async () =>
      reply({ errorCode: 'SE02', errorMessage: 'Invalid display value' }, 400),
    );
    await expect(n.find('x')).rejects.toThrow('400 Invalid display value');
  });

  it('uses only the APIs that have keys', () => {
    expect(findersFrom({}).length).toBe(0);
    expect(findersFrom({ youtubeApiKey: 'REPLACE' }).length).toBe(0);
    expect(findersFrom({ youtubeApiKey: 'AIzaSy-real-key', naverClientId: 'abcdefghij', naverClientSecret: 'abcdefghij' }).map((f) => f.source)).toEqual([
      'youtube',
      'naver',
    ]);
  });
});

describe('outreach routes', () => {
  it('shows the goals with the pace', async () => {
    const { h } = handler();
    const r = parse(await h(event('GET /admin/goals')));
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ goals: [10, 100, 1000, 10000], users: 42, active7: 12, signups14: 20, reached: ['2026-11-01', null, null, null] });
  });

  it('lists active and suggested personas by default', async () => {
    const { h, log } = handler();
    await h(event('GET /admin/personas'));
    await h(event('GET /admin/personas', { queryStringParameters: { status: 'archived' } }));
    await h(event('GET /admin/personas', { queryStringParameters: { status: 'all' } }));
    expect(log).toEqual(['personas active,suggested', 'personas archived', 'personas suggested,active,archived']);
  });

  it('asks Claude for a capped number of personas, kept as suggestions', async () => {
    const { h, log } = handler();
    const r = parse(await h(event('POST /admin/personas/suggest', { body: JSON.stringify({ count: 50 }) })));
    expect(r.body).toEqual({ added: 6 });
    expect(log).toEqual(['add 6 suggested']);
  });

  it('adds a persona by hand as active, and refuses one without a name', async () => {
    const { h, log } = handler();
    expect(parse(await h(event('POST /admin/personas', { body: JSON.stringify(input) }))).status).toBe(201);
    expect(parse(await h(event('POST /admin/personas', { body: JSON.stringify({ name: '' }) }))).status).toBe(400);
    expect(log).toEqual(['add 1 active']);
  });

  it('changes a persona’s status alone, or the whole form', async () => {
    const { h, log } = handler();
    const put = (body: unknown, id = PERSONA) =>
      h(event('PUT /admin/personas/{id}', { pathParameters: { id }, body: JSON.stringify(body) }));
    expect(parse(await put({ status: 'active' })).status).toBe(204);
    expect(parse(await put({ status: 'gone' })).status).toBe(400);
    expect(parse(await put({ ...input, name: '새 이름' })).status).toBe(204);
    expect(parse(await put({ status: 'archived' }, '99999999-9999-4999-8999-999999999999')).status).toBe(404);
    expect(log).toEqual([`update ${PERSONA} active -`, `update ${PERSONA} - 새 이름`, 'update 99999999-9999-4999-8999-999999999999 archived -']);
  });

  it('finds places and lists them with the search APIs that are on', async () => {
    const yt = finder('youtube', [found({ kind: 'youtube', name: 'c', source: 'youtube', verified: true })]);
    const { h } = handler({ finders: [yt] });
    const run = parse(await h(event('POST /admin/personas/{id}/find', { pathParameters: { id: PERSONA } })));
    expect(run.body).toEqual({ added: 3, found: { claude: 2, youtube: 3 }, failed: [] });
    const list = parse(await h(event('GET /admin/personas/{id}/places', { pathParameters: { id: PERSONA } })));
    expect(list.body.finders).toEqual(['youtube']);
    expect(list.body.places).toHaveLength(3);
    expect(list.body.persona.name).toBe('20대 필사러');
    expect(parse(await h(event('POST /admin/personas/{id}/find', { pathParameters: { id: 'nope' } }))).status).toBe(400);
  });

  it('adds a place by hand, with a hashtag’s address filled in and only safe links', async () => {
    const { h, places } = handler();
    const add = (body: unknown) =>
      h(event('POST /admin/personas/{id}/places', { pathParameters: { id: PERSONA }, body: JSON.stringify(body) }));
    expect(parse(await add({ kind: 'hashtag', name: '#오늘의문장' })).status).toBe(201);
    expect(parse(await add({ kind: 'cafe', name: '카페', url: 'javascript:x' })).status).toBe(201);
    expect(parse(await add({ kind: 'cafe', name: '카페' })).status).toBe(409);
    expect(parse(await add({ kind: 'spaceship', name: 'x' })).status).toBe(400);
    expect(places.map((p) => [p.name, p.url, p.source])).toEqual([
      ['오늘의문장', 'https://www.instagram.com/explore/tags/%EC%98%A4%EB%8A%98%EC%9D%98%EB%AC%B8%EC%9E%A5/', 'admin'],
      ['카페', '', 'admin'],
    ]);
  });

  it('marks a place and drafts its message', async () => {
    const { h, store } = handler();
    await store.addPlaces(PERSONA, [found({ kind: 'cafe', name: '필사 카페' })]);
    const put = (body: unknown) => h(event('PUT /admin/places/{id}', { pathParameters: { id: PLACE }, body: JSON.stringify(body) }));
    expect(parse(await put({ status: 'contacted' })).status).toBe(204);
    expect(parse(await put({ status: 'spam' })).status).toBe(400);
    const d = parse(await h(event('POST /admin/places/{id}/draft', { pathParameters: { id: PLACE } })));
    expect(d.status).toBe(200);
    expect(d.body.draft).toContain(d.body.link);
  });

  it('keeps everyone outside the admins group out', async () => {
    const { h } = handler();
    const e = event('GET /admin/goals');
    (e.requestContext.authorizer.jwt.claims as Record<string, unknown>)['cognito:groups'] = '[]';
    expect(parse(await h(e)).status).toBe(403);
  });
});

describe('outreach sender', () => {
  it('saves who signs the drafts and turns away a bad one', async () => {
    const { h, log } = handler();
    expect(parse(await h(event('GET /admin/outreach-sender'))).body).toEqual({ sender: null });
    const put = (body: unknown) => h(event('PUT /admin/outreach-sender', { body: JSON.stringify(body) }));
    for (const bad of [{}, { name: '홍길동', role: '대표', email: 'not-an-email' }, { name: '', role: '대표', email: 'a@b.co' }]) {
      expect(parse(await put(bad)).status).toBe(400);
    }
    const ok = parse(await put({ name: ' 홍길동 ', role: '대표', email: 'hello@saenggak.app' }));
    expect(ok.body.sender).toEqual({ name: '홍길동', role: '대표', company: 'JMB Corporation', email: 'hello@saenggak.app' });
    expect(log.at(-1)).toBe('sender 홍길동');
    expect(parse(await h(event('GET /admin/outreach-sender'))).body.sender.name).toBe('홍길동');
  });
});

describe('search keys', () => {
  it('saves keys, shows only which are on, and keeps the rest of the secret', async () => {
    const { h, secret } = handler();
    expect(parse(await h(event('GET /admin/search-keys'))).body).toEqual({ youtube: false, naver: false });
    const put = parse(
      await h(event('PUT /admin/search-keys', { body: JSON.stringify({ youtubeApiKey: ' AIzaSyTESTKEY123 ' }) })),
    );
    expect(put).toEqual({ status: 200, body: { youtube: true, naver: false } });
    expect(secret).toEqual({ threadsToken: 'keep-this-token', youtubeApiKey: 'AIzaSyTESTKEY123' });
    await h(
      event('PUT /admin/search-keys', {
        body: JSON.stringify({ naverClientId: 'naverClientId01', naverClientSecret: 'abcdef1234' }),
      }),
    );
    expect(parse(await h(event('GET /admin/search-keys'))).body).toEqual({ youtube: true, naver: true });
    const cleared = parse(await h(event('PUT /admin/search-keys', { body: JSON.stringify({ youtubeApiKey: '' }) })));
    expect(cleared.body).toEqual({ youtube: false, naver: true });
    expect(secret.youtubeApiKey).toBeUndefined();
  });

  it('turns away bad input', async () => {
    const { h, secret } = handler();
    for (const body of [{}, { youtubeApiKey: 3 }, { naverClientId: 'has space' }, { youtubeApiKey: 'x'.repeat(201) }]) {
      expect(parse(await h(event('PUT /admin/search-keys', { body: JSON.stringify(body) }))).status).toBe(400);
    }
    expect(secret).toEqual({ threadsToken: 'keep-this-token' });
  });
});
