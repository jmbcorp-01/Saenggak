import { describe, expect, it } from 'vitest';
import { adminHandler } from '../src/handlers/admin.js';
import type { Event } from '../src/handlers/http.js';
import { briefVideos, checkBlockers, publishDueVideos, recordRender, scoreVideo, videoCaption, videoTitle } from '../src/growth/videos.js';
import type { AdminRepository } from '../src/services/ports.js';
import type { GrowthAdmin } from '../src/services/growthPorts.js';
import { DEFAULT_AUTO, type AutoSettings, type RenderChecks, type Video, type VideoPublisher, type VideoStore } from '../src/services/videoPorts.js';
import { cleanSettings } from '../src/services/videoRepository.js';
import {
  InstagramReelsPublisher,
  TikTokInboxPublisher,
  videoPublishersFrom,
  YouTubePublisher,
} from '../src/services/videoPublishers.js';

const ADMIN = '11111111-1111-4111-8111-111111111111';
const VID = '66666666-6666-4666-8666-666666666666';
const good: RenderChecks = { durationS: 18, width: 1080, height: 1920, hasAudio: true, bytes: 9_000_000, problems: [] };
const parts = { hook: 9, warmth: 9, clarity: 9, brand: 9, safety: 10 };

const video = (over: Partial<Video> = {}): Video => ({
  id: VID,
  day: '2026-12-01',
  template: 'rain-window',
  personaName: null,
  script: { lines: ['퇴근길 버스 창가에', '빗방울을 세다가'], question: '오늘 나에게 해준 말은?', tagline: '하루 한 생각' },
  caption: '오늘의 생각을 손으로 남겨 보세요 #생각',
  status: 'rendered',
  videoKey: `photos/promo/videos/${VID}/v.mp4`,
  posterKey: `photos/promo/videos/${VID}/p.jpg`,
  frameKeys: [],
  checks: good,
  score: null,
  review: null,
  auto: false,
  linkCode: 'v-abc123',
  scheduledFor: null,
  posted: {},
  error: null,
  createdAt: '2026-12-01T00:00:00Z',
  clicks: 0,
  signups: 0,
  ...over,
});

function fakeStore(over: { videos?: Video[]; settings?: AutoSettings; approve?: boolean } = {}) {
  const log: unknown[][] = [];
  let videos = over.videos ?? [];
  const store: VideoStore = {
    questionFor: async () => '오늘 마음에 남은 말은?',
    activePersonas: async () => [{ id: 'p1', name: '퇴근길 직장인', description: '', why: '' }],
    videosForDay: async () => videos,
    addVideo: async (v) => {
      log.push(['add', v.template, v.personaId, v.linkCode]);
      videos = [...videos, video({ id: `n${videos.length}`, status: 'brief', template: v.template, script: v.script })];
      return `n${videos.length}`;
    },
    video: async (id) => videos.find((v) => v.id === id) ?? video({ id }),
    markRendered: async (id, r) => (log.push(['rendered', id, 'error' in r ? r.error : r.videoKey]), true),
    saveReview: async (id, r) => void log.push(['review', id, r.score, r.blockers]),
    autoApprove: async (id, at, n) => (log.push(['auto', id, at, n]), over.approve ?? true),
    videos: async (st) => (log.push(['list', st]), videos),
    decide: async (id, admin, d) => (log.push(['decide', id, admin, d]), true),
    mark: async (id, admin, s) => (log.push(['mark', id, s]), true),
    dueVideos: async () => videos,
    saveVideoProgress: async (id, posted) => void log.push(['progress', id, { ...posted }]),
    markVideoPosted: async (id, posted, error) => void log.push(['posted', id, posted, error]),
    expire: async () => [],
    autoSettings: async () => over.settings ?? DEFAULT_AUTO,
    saveAutoSettings: async (admin, s) => void log.push(['settings', s]),
  };
  return { store, log };
}

describe('scoring', () => {
  it('blocks a video the renderer measured wrong', () => {
    expect(checkBlockers(good)).toEqual([]);
    expect(checkBlockers({ ...good, durationS: 75, width: 720, hasAudio: false, problems: [{ kind: 'too_many_lines', detail: '' }] })).toEqual([
      'length',
      'size',
      'audio',
      'layout',
    ]);
    expect(checkBlockers({})).toEqual(['length', 'size', 'audio', 'file_size']);
  });

  it('gives 20 for the checks and 80 from the review', () => {
    expect(scoreVideo(good, { parts, notes: '' })).toMatchObject({ score: 93, blockers: [] });
    expect(scoreVideo({ ...good, hasAudio: false }, { parts, notes: '' })).toMatchObject({ score: 73, blockers: ['audio'] });
    expect(scoreVideo(good, null)).toMatchObject({ score: 0, blockers: ['review'] });
  });

  it('blocks low safety or readability whatever the score', () => {
    const s = scoreVideo(good, { parts: { ...parts, safety: 6, clarity: 4 }, notes: '' });
    expect(s.blockers).toEqual(['safety', 'readability']);
  });
});

describe('briefVideos', () => {
  it('writes the missing scripts for today with the day question and its own link', async () => {
    const { store, log } = fakeStore();
    const seen: unknown[] = [];
    const briefs = await briefVideos(
      {
        store,
        writer: {
          videoScript: async (i) => (seen.push(i), { lines: ['한 줄', '두 줄', '세 줄'], question: '무시됨', caption: '캡션 #생각' }),
        },
      },
      new Date('2026-12-01T00:00:00Z'),
      2,
    );
    expect(briefs).toHaveLength(2);
    expect(briefs[0]!.data).toEqual({ lines: ['한 줄', '두 줄', '세 줄'], question: '오늘 마음에 남은 말은?', tagline: '하루 한 생각, 당신의 손으로' });
    expect(log.filter((l) => l[0] === 'add')).toHaveLength(2);
    expect(String(log[0]![3])).toMatch(/^v-/);
    // Two different templates, and the first script's lines are avoided by the second.
    expect(new Set(briefs.map((b) => b.template)).size).toBe(2);
    expect((seen[1] as { avoid: string[] }).avoid).toEqual(['한 줄', '두 줄', '세 줄']);
  });

  it('writes nothing more once today has its videos, and skips a script too short', async () => {
    const { store, log } = fakeStore({ videos: [video({ status: 'rendered' })] });
    const briefs = await briefVideos(
      { store, writer: { videoScript: async () => ({ lines: ['한 줄'], question: '', caption: '' }) } },
      new Date('2026-12-01T00:00:00Z'),
      2,
    );
    expect(briefs).toEqual([]);
    expect(log.filter((l) => l[0] === 'add')).toHaveLength(0);
  });
});

describe('recordRender', () => {
  const result = {
    id: VID,
    videoKey: `photos/promo/videos/${VID}/v.mp4`,
    posterKey: `photos/promo/videos/${VID}/p.jpg`,
    frameKeys: [`photos/promo/videos/${VID}/f1.jpg`],
    checks: good,
  };
  const reviewer = { review: async () => ({ parts, notes: '좋아요' }) };
  const readFrame = async () => new Uint8Array([1]);
  const now = new Date('2026-11-30T19:40:00Z');

  it('saves and scores, and leaves it for an admin while auto-posting is off', async () => {
    const { store, log } = fakeStore();
    expect(await recordRender({ store, reviewer, readFrame }, result, now)).toEqual({ saved: true, score: 93, auto: false });
    expect(log.map((l) => l[0])).toEqual(['rendered', 'review']);
  });

  it('approves for the next evening when auto-posting is on and it passes', async () => {
    const { store, log } = fakeStore({ settings: { ...DEFAULT_AUTO, enabled: true, threshold: 90 } });
    expect(await recordRender({ store, reviewer, readFrame }, result, now)).toMatchObject({ auto: true });
    expect(log.find((l) => l[0] === 'auto')).toEqual(['auto', VID, '2026-12-01T12:00:00.000Z', 1]);
  });

  it('does not approve below the bar or with a blocker', async () => {
    const low = fakeStore({ settings: { ...DEFAULT_AUTO, enabled: true, threshold: 95 } });
    expect(await recordRender({ store: low.store, reviewer, readFrame }, result, now)).toMatchObject({ auto: false });
    const blocked = fakeStore({ settings: { ...DEFAULT_AUTO, enabled: true, threshold: 50 } });
    const quiet = { ...result, checks: { ...good, hasAudio: false } };
    expect(await recordRender({ store: blocked.store, reviewer, readFrame }, quiet, now)).toMatchObject({ auto: false });
    const failing = fakeStore({ settings: { ...DEFAULT_AUTO, enabled: true, threshold: 50 } });
    const broken = { review: async () => Promise.reject(new Error('down')) };
    expect(await recordRender({ store: failing.store, reviewer: broken, readFrame }, result, now)).toEqual({ saved: true, score: 0, auto: false });
  });

  it('refuses keys outside the video folder, and records a failed render', async () => {
    const { store, log } = fakeStore();
    await expect(recordRender({ store, reviewer, readFrame }, { ...result, videoKey: 'photos/other.mp4' }, now)).rejects.toThrow('bad keys');
    await expect(
      recordRender({ store, reviewer, readFrame }, { ...result, posterKey: `photos/promo/videos/${VID}/../x.jpg` }, now),
    ).rejects.toThrow('bad keys');
    expect(await recordRender({ store, reviewer, readFrame }, { id: VID, error: 'ffmpeg died' }, now)).toEqual({ saved: true });
    expect(log).toEqual([['rendered', VID, 'ffmpeg died']]);
  });
});

describe('publishDueVideos', () => {
  const pub = (channel: string, fail = false): VideoPublisher & { calls: unknown[] } => {
    const calls: unknown[] = [];
    return {
      channel,
      calls,
      publishVideo: async (p) => {
        calls.push(p);
        if (fail) throw new Error('nope');
        return `${channel}-1`;
      },
    };
  };

  it('posts to the chosen accounts with the video link and a Shorts title', async () => {
    const { store, log } = fakeStore({ videos: [video({ status: 'approved' })] });
    const yt = pub('youtube');
    const ig = pub('instagram');
    const report = await publishDueVideos({ store, publishers: [yt, ig], settings: { ...DEFAULT_AUTO, channels: ['youtube'] }, site: 'https://saenggak.app' });
    expect(report).toEqual({ posted: 1, failed: 0, waiting: 0 });
    expect(ig.calls).toEqual([]);
    expect(yt.calls[0]).toEqual({
      videoUrl: `https://saenggak.app/photos/promo/videos/${VID}/v.mp4`,
      caption: '오늘의 생각을 손으로 남겨 보세요 #생각\n\nhttps://saenggak.app/i/v-abc123',
      title: '퇴근길 버스 창가에 #shorts',
    });
    expect(log.at(-1)).toEqual(['posted', VID, { youtube: 'youtube-1' }, null]);
  });

  it('keeps what went out and does not post it twice', async () => {
    const { store, log } = fakeStore({ videos: [video({ status: 'approved', posted: { youtube: 'old' } })] });
    const yt = pub('youtube');
    const ig = pub('instagram', true);
    const report = await publishDueVideos({ store, publishers: [yt, ig], settings: DEFAULT_AUTO, site: 'https://saenggak.app' });
    expect(report).toEqual({ posted: 0, failed: 1, waiting: 0 });
    expect(yt.calls).toEqual([]);
    expect(log.at(-1)).toEqual(['posted', VID, { youtube: 'old' }, 'instagram: nope']);
  });

  it('saves each account as soon as it takes the video', async () => {
    const { store, log } = fakeStore({ videos: [video({ status: 'approved' })] });
    await publishDueVideos({ store, publishers: [pub('youtube'), pub('tiktok')], settings: DEFAULT_AUTO, site: 'https://saenggak.app' });
    expect(log.filter((l) => l[0] === 'progress')).toEqual([
      ['progress', VID, { youtube: 'youtube-1' }],
      ['progress', VID, { youtube: 'youtube-1', tiktok: 'tiktok-1' }],
    ]);
  });

  it('starts no account near the end of the run and leaves the video for the next one', async () => {
    const { store, log } = fakeStore({ videos: [video({ status: 'approved' })] });
    const yt = pub('youtube');
    const tt = pub('tiktok');
    let left = 400_000;
    const ytSlow: VideoPublisher = { channel: 'youtube', publishVideo: async (p) => ((left = 100_000), yt.publishVideo(p)) };
    const report = await publishDueVideos({
      store,
      publishers: [ytSlow, tt],
      settings: DEFAULT_AUTO,
      site: 'https://saenggak.app',
      timeLeft: () => left,
    });
    expect(report).toEqual({ posted: 0, failed: 0, waiting: 1 });
    expect(tt.calls).toEqual([]);
    expect(log.some((l) => l[0] === 'posted')).toBe(false);
    expect(log.filter((l) => l[0] === 'progress')).toEqual([['progress', VID, { youtube: 'youtube-1' }]]);
  });

  it('waits when no chosen account is connected', async () => {
    const { store } = fakeStore({ videos: [video({ status: 'approved' })] });
    expect(await publishDueVideos({ store, publishers: [], settings: DEFAULT_AUTO, site: '' })).toEqual({ posted: 0, failed: 0, waiting: 1 });
  });

  it('builds captions and titles', () => {
    expect(videoCaption({ caption: ' 안녕 ', linkCode: 'v-1' }, 'https://s.app')).toBe('안녕\n\nhttps://s.app/i/v-1');
    expect(videoTitle({ script: { lines: [], question: '오늘은?', tagline: '' } })).toBe('오늘은? #shorts');
  });
});

describe('cleanSettings', () => {
  it('clamps numbers and keeps known channels only', () => {
    expect(cleanSettings({ enabled: true, threshold: 10, perDay: 9, channels: ['tiktok', 'myspace', 'youtube'] })).toEqual({
      enabled: true,
      threshold: 50,
      perDay: 5,
      channels: ['youtube', 'tiktok'],
    });
    expect(cleanSettings({ enabled: 'yes', threshold: 87.5 })).toEqual({ ...DEFAULT_AUTO, enabled: false });
    expect(cleanSettings(null)).toEqual(DEFAULT_AUTO);
  });
});

type Call = { url: string; init?: RequestInit };
function fakeFetch(answers: ((c: Call) => Response | undefined)[]) {
  const calls: Call[] = [];
  const fn = (async (url: string, init?: RequestInit) => {
    const c = { url: String(url), init };
    calls.push(c);
    for (const a of answers) {
      const r = a(c);
      if (r) return r;
    }
    return new Response('{}', { status: 404 });
  }) as typeof fetch;
  return { fn, calls };
}
const ok = (body: unknown, headers: Record<string, string> = {}) => new Response(JSON.stringify(body), { status: 200, headers });
const form = (c: Call) => new URLSearchParams(String(c.init?.body ?? ''));

describe('video publishers', () => {
  it('Instagram makes a Reel, waits for it, then publishes', async () => {
    let checks = 0;
    const { fn, calls } = fakeFetch([
      (c) => (c.url.endsWith('/ig1/media') ? ok({ id: 'c1' }) : undefined),
      (c) => (c.url.includes('/c1?') ? ok({ status_code: ++checks < 2 ? 'IN_PROGRESS' : 'FINISHED' }) : undefined),
      (c) => (c.url.endsWith('/media_publish') ? ok({ id: 'reel1' }) : undefined),
    ]);
    const p = new InstagramReelsPublisher('ig1', 'token-123456789', fn, 0);
    expect(await p.publishVideo({ videoUrl: 'https://s.app/v.mp4', caption: '캡션', title: 't' })).toBe('reel1');
    expect(Object.fromEntries(form(calls[0]!))).toMatchObject({ media_type: 'REELS', video_url: 'https://s.app/v.mp4', caption: '캡션' });
    expect(checks).toBe(2);
  });

  it('Instagram stops when Meta cannot process the video', async () => {
    const { fn } = fakeFetch([
      (c) => (c.url.endsWith('/ig1/media') ? ok({ id: 'c1' }) : undefined),
      (c) => (c.url.includes('/c1?') ? ok({ status_code: 'ERROR' }) : undefined),
    ]);
    const p = new InstagramReelsPublisher('ig1', 'token-123456789', fn, 0);
    await expect(p.publishVideo({ videoUrl: 'u', caption: 'c', title: 't' })).rejects.toThrow('video processing error');
  });

  it('YouTube signs in with the refresh token and uploads the file', async () => {
    const { fn, calls } = fakeFetch([
      (c) => (c.url === 'https://oauth2.googleapis.com/token' ? ok({ access_token: 'at' }) : undefined),
      (c) => (c.url === 'https://s.app/v.mp4' ? new Response(new Uint8Array([1, 2, 3])) : undefined),
      (c) => (c.url.startsWith('https://www.googleapis.com/upload') ? ok({}, { location: 'https://upload/session' }) : undefined),
      (c) => (c.url === 'https://upload/session' ? ok({ id: 'yt1' }) : undefined),
    ]);
    const p = new YouTubePublisher('client-id-123', 'client-secret', 'refresh-token', fn);
    expect(await p.publishVideo({ videoUrl: 'https://s.app/v.mp4', caption: '캡션', title: '제목 #shorts' })).toBe('yt1');
    const start = calls.find((c) => c.url.startsWith('https://www.googleapis.com/upload'))!;
    expect(JSON.parse(String(start.init?.body))).toMatchObject({ snippet: { title: '제목 #shorts' }, status: { privacyStatus: 'public' } });
    expect((start.init?.headers as Record<string, string>)['x-upload-content-length']).toBe('3');
  });

  it('TikTok sends a draft to the inbox and keeps a new refresh token', async () => {
    const saved: string[] = [];
    const { fn, calls } = fakeFetch([
      (c) => (c.url.endsWith('/oauth/token/') ? ok({ access_token: 'at', refresh_token: 'rt-new' }) : undefined),
      (c) => (c.url === 'https://s.app/v.mp4' ? new Response(new Uint8Array([1, 2, 3, 4])) : undefined),
      (c) => (c.url.endsWith('/inbox/video/init/') ? ok({ data: { publish_id: 'pub1', upload_url: 'https://tt/up' } }) : undefined),
      (c) => (c.url === 'https://tt/up' ? new Response(null, { status: 201 }) : undefined),
      (c) => (c.url.endsWith('/status/fetch/') ? ok({ data: { status: 'SEND_TO_USER_INBOX' }, error: { code: 'ok' } }) : undefined),
    ]);
    const p = new TikTokInboxPublisher('key-123456789', 'secret-123456', 'rt-old', async (t) => void saved.push(t), fn, async () => {});
    expect(await p.publishVideo({ videoUrl: 'https://s.app/v.mp4', caption: 'c', title: 't' })).toBe('pub1');
    expect(saved).toEqual(['rt-new']);
    const put = calls.find((c) => c.url === 'https://tt/up')!;
    expect((put.init?.headers as Record<string, string>)['content-range']).toBe('bytes 0-3/4');
    const status = calls.find((c) => c.url.endsWith('/status/fetch/'))!;
    expect(JSON.parse(String(status.init?.body))).toEqual({ publish_id: 'pub1' });
  });

  it('TikTok reports why its own processing failed', async () => {
    let checks = 0;
    const { fn } = fakeFetch([
      (c) => (c.url.endsWith('/oauth/token/') ? ok({ access_token: 'at', refresh_token: 'rt-old' }) : undefined),
      (c) => (c.url === 'https://s.app/v.mp4' ? new Response(new Uint8Array([1, 2])) : undefined),
      (c) => (c.url.endsWith('/inbox/video/init/') ? ok({ data: { publish_id: 'pub2', upload_url: 'https://tt/up' } }) : undefined),
      (c) => (c.url === 'https://tt/up' ? new Response(null, { status: 201 }) : undefined),
      (c) =>
        c.url.endsWith('/status/fetch/')
          ? ok({ data: ++checks < 2 ? { status: 'PROCESSING_UPLOAD' } : { status: 'FAILED', fail_reason: 'file_format_check_failed' } })
          : undefined,
    ]);
    const p = new TikTokInboxPublisher('key-123456789', 'secret-123456', 'rt-old', async () => {}, fn, async () => {});
    await expect(p.publishVideo({ videoUrl: 'https://s.app/v.mp4', caption: 'c', title: 't' })).rejects.toThrow(
      'tiktok processing failed: file_format_check_failed',
    );
    expect(checks).toBe(2);
  });

  it('TikTok leaves a video still processing to finish', async () => {
    let checks = 0;
    const { fn } = fakeFetch([
      (c) => (c.url.endsWith('/oauth/token/') ? ok({ access_token: 'at' }) : undefined),
      (c) => (c.url === 'https://s.app/v.mp4' ? new Response(new Uint8Array([1])) : undefined),
      (c) => (c.url.endsWith('/inbox/video/init/') ? ok({ data: { publish_id: 'pub3', upload_url: 'https://tt/up' } }) : undefined),
      (c) => (c.url === 'https://tt/up' ? new Response(null, { status: 201 }) : undefined),
      (c) => (c.url.endsWith('/status/fetch/') ? (checks++, ok({ data: { status: 'PROCESSING_DOWNLOAD' } })) : undefined),
    ]);
    const p = new TikTokInboxPublisher('key-123456789', 'secret-123456', 'rt-old', async () => {}, fn, async () => {});
    expect(await p.publishVideo({ videoUrl: 'https://s.app/v.mp4', caption: 'c', title: 't' })).toBe('pub3');
    expect(checks).toBe(8);
  });

  it('uses only the accounts with their keys', () => {
    expect(videoPublishersFrom({}, async () => {})).toEqual([]);
    const list = videoPublishersFrom(
      {
        youtubeClientId: 'client-id-123',
        youtubeClientSecret: 'client-secret',
        youtubeRefreshToken: 'refresh-token',
        tiktokClientKey: 'REPLACE_ME_PLEASE',
        threadsUserId: 'threads-user-1',
        threadsToken: 'threads-token-1',
      },
      async () => {},
    );
    expect(list.map((p) => p.channel)).toEqual(['youtube', 'threads']);
  });
});

describe('admin video routes', () => {
  it('asks TikTok where an uploaded video is now', async () => {
    const s = fakeStore({ videos: [video({ status: 'posted', posted: { tiktok: 'pub9' } }), video({ id: '77777777-7777-4777-8777-777777777777' })] });
    const { fn, calls } = fakeFetch([
      (c) => (c.url.endsWith('/oauth/token/') ? ok({ access_token: 'at-1', refresh_token: 'refresh-token-1' }) : undefined),
      (c) => (c.url.endsWith('/status/fetch/') ? ok({ data: { status: 'FAILED', fail_reason: 'duration_check_failed' } }) : undefined),
    ]);
    const stored = { tiktokClientKey: 'key-123456789', tiktokClientSecret: 'secret-123456', tiktokRefreshToken: 'refresh-token-1' };
    const h = adminHandler({
      admin: {} as AdminRepository,
      photoStore: { put: async () => {}, remove: async () => {} },
      growth: {} as GrowthAdmin,
      pickNow: async () => 0,
      channels: async () => [],
      videos: s.store,
      videoChannels: async () => ['tiktok'],
      tokens: { read: async () => stored, patch: async () => stored },
      fetchFn: fn,
    });
    const r = parse(await h(event('GET /admin/videos/{id}/tiktok', { pathParameters: { id: VID } })));
    expect(r).toEqual({ status: 200, body: { status: 'FAILED', failReason: 'duration_check_failed' } });
    expect(JSON.parse(String(calls.at(-1)!.init?.body))).toEqual({ publish_id: 'pub9' });
    const none = parse(await h(event('GET /admin/videos/{id}/tiktok', { pathParameters: { id: '77777777-7777-4777-8777-777777777777' } })));
    expect(none.status).toBe(404);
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
  const make = () => {
    process.env.PHOTO_BASE_URL = 'https://saenggak.app';
    const s = fakeStore({ videos: [video()] });
    const h = adminHandler({
      admin: {} as AdminRepository,
      photoStore: { put: async () => {}, remove: async () => {} },
      growth: {} as GrowthAdmin,
      pickNow: async () => 0,
      channels: async () => [],
      videos: s.store,
      videoChannels: async () => ['youtube'],
      now: () => new Date('2026-11-30T03:00:00Z'),
    });
    return { h, log: s.log };
  };
  const body = (b: unknown) => ({ body: JSON.stringify(b) });

  it('lists a tab with public addresses, the accounts and the settings', async () => {
    const { h, log } = make();
    const r = parse(await h(event('GET /admin/videos', { queryStringParameters: { tab: 'scheduled' } })));
    expect(r.status).toBe(200);
    expect(r.body.items[0].videoUrl).toBe(`https://saenggak.app/photos/promo/videos/${VID}/v.mp4`);
    expect(r.body.channels).toEqual(['youtube']);
    expect(r.body.settings.enabled).toBe(false);
    expect(log[0]).toEqual(['list', ['approved', 'failed']]);
    expect(parse(await h(event('GET /admin/videos', { queryStringParameters: { tab: 'x' } }))).status).toBe(400);
  });

  it('approves for tonight unless another time is given', async () => {
    const { h, log } = make();
    const r = await h(event('POST /admin/videos/{id}/decision', { pathParameters: { id: VID }, ...body({ approve: true, caption: ' 새 문구 ' }) }));
    expect(parse(r).status).toBe(204);
    expect(log.at(-1)).toEqual(['decide', VID, ADMIN, { approve: true, caption: '새 문구', scheduledFor: undefined, slot: '2026-11-30T12:00:00.000Z' }]);
    expect(parse(await h(event('POST /admin/videos/{id}/decision', { pathParameters: { id: 'x' }, ...body({ approve: true }) }))).status).toBe(400);
    expect(parse(await h(event('POST /admin/videos/{id}/decision', { pathParameters: { id: VID }, ...body({ approve: true, caption: ' ' }) }))).status).toBe(400);
  });

  it('marks posted by hand, and saves settings cleaned', async () => {
    const { h, log } = make();
    expect(parse(await h(event('POST /admin/videos/{id}/mark', { pathParameters: { id: VID }, ...body({ status: 'posted' }) }))).status).toBe(204);
    expect(parse(await h(event('POST /admin/videos/{id}/mark', { pathParameters: { id: VID }, ...body({ status: 'approved' }) }))).status).toBe(400);
    const r = parse(await h(event('PUT /admin/videos/settings', body({ enabled: true, threshold: 200, perDay: 1, channels: ['youtube'] }))));
    expect(r.body.settings).toEqual({ enabled: true, threshold: 100, perDay: 1, channels: ['youtube'] });
    expect(log.at(-1)).toEqual(['settings', r.body.settings]);
    expect(parse(await h(event('PUT /admin/videos/settings', body({ threshold: 90 })))).status).toBe(400);
    const g = parse(await h(event('GET /admin/videos/settings')));
    expect(g.body).toMatchObject({ channels: ['youtube'], allChannels: ['youtube', 'instagram', 'tiktok', 'threads'] });
  });

  it('is closed to people who are not admins', async () => {
    const { h } = make();
    const e = event('GET /admin/videos');
    (e.requestContext.authorizer.jwt.claims as Record<string, unknown>)['cognito:groups'] = '[]';
    expect(parse(await h(e)).status).toBe(403);
  });

  it('posts one now: approves it for this moment and starts the publish job', async () => {
    const s = fakeStore({ videos: [video()] });
    let started = 0;
    const base = {
      admin: {} as AdminRepository,
      photoStore: { put: async () => {}, remove: async () => {} },
      growth: {} as GrowthAdmin,
      pickNow: async () => 0,
      channels: async () => [],
      videos: s.store,
      now: () => new Date('2026-12-01T08:00:00Z'),
      publishNow: async () => void started++,
    };
    const h = adminHandler({ ...base, videoChannels: async () => ['youtube'] });
    const r = parse(await h(event('POST /admin/videos/{id}/publish', { pathParameters: { id: VID } })));
    expect(r).toEqual({ status: 202, body: { channels: ['youtube'] } });
    expect(started).toBe(1);
    expect(s.log.find((l) => l[0] === 'decide')?.[3]).toMatchObject({ approve: true, scheduledFor: '2026-12-01T08:00:00.000Z' });

    const none = adminHandler({ ...base, videoChannels: async () => [] });
    const r2 = parse(await none(event('POST /admin/videos/{id}/publish', { pathParameters: { id: VID } })));
    expect(r2).toEqual({ status: 409, body: { error: 'no_channel' } });
    expect(started).toBe(1);
  });
});
