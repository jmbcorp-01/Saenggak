import { describe, expect, it } from 'vitest';
import { adminHandler } from '../src/handlers/admin.js';
import type { Event } from '../src/handlers/http.js';
import type { SocialTokens } from '../src/services/meta.js';
import type { AdminRepository } from '../src/services/ports.js';
import type { GrowthAdmin } from '../src/services/growthPorts.js';
import type { VideoStore } from '../src/services/videoPorts.js';
import { INSTAGRAM_FB_API } from '../src/services/meta.js';
import {
  instagramTokenPatch,
  accountView,
  appPatch,
  authorizeUrl,
  checkState,
  finishConnect,
  makeState,
  redirectUri,
} from '../src/services/videoAccounts.js';

const ADMIN = '11111111-1111-4111-8111-111111111111';
const OTHER = '22222222-2222-4222-8222-222222222222';
const SITE = 'https://saenggak.app';
const NOW = Date.parse('2026-12-01T03:00:00Z');
const yt: SocialTokens = { youtubeClientId: 'yt-client-123.apps', youtubeClientSecret: 'yt-secret-456' };
const tk: SocialTokens = { tiktokClientKey: 'tk-key-123456', tiktokClientSecret: 'tk-secret-456' };
const th: SocialTokens = { threadsAppId: 'threads-app-123', threadsAppSecret: 'threads-secret-456' };
const ig: SocialTokens = { instagramAppId: 'insta-app-123', instagramAppSecret: 'insta-secret-456' };

/** Answers the token and profile calls the way Google and TikTok do. */
function fakeFetch(log: string[], over: { token?: Record<string, unknown>; status?: number } = {}) {
  return (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    log.push(`${init?.method ?? 'GET'} ${url.split('?')[0]} ${init?.body ? String(init.body) : ''}`.trim());
    if (url.includes('/token')) {
      return new Response(JSON.stringify(over.token ?? { access_token: 'access-1', refresh_token: 'refresh-123456789' }), {
        status: over.status ?? 200,
      });
    }
    if (url.includes('youtube/v3/channels')) return new Response(JSON.stringify({ items: [{ snippet: { title: '생각 채널' } }] }));
    if (url.includes('user/info')) return new Response(JSON.stringify({ data: { user: { display_name: 'saenggak.app' } } }));
    if (url.includes('/oauth/access_token')) {
      // A real id is too big for a JavaScript number, so it is written as Meta sends it.
      const body = '{"access_token":"short-token-1","user_id":17841400000000001}';
      // Instagram has answered inside data[0]; Threads flat.
      return new Response(url.includes('instagram') ? `{"data":[${body}]}` : body);
    }
    if (url.includes('.com/access_token') || url.includes('.net/access_token')) {
      return new Response(JSON.stringify({ access_token: 'long-token-123456789', expires_in: 5183944 }));
    }
    if (url.includes('/me?')) return new Response(JSON.stringify({ username: 'saenggak.app' }));
    return new Response('{}', { status: 404 });
  }) as typeof fetch;
}

describe('video account sign-in', () => {
  it('signs the state for one channel, one admin and 15 minutes', () => {
    const s = makeState('secret-abcdefgh', 'youtube', ADMIN, NOW);
    expect(checkState('secret-abcdefgh', s, 'youtube', ADMIN, NOW + 60_000)).toBe(true);
    expect(checkState('secret-abcdefgh', s, 'tiktok', ADMIN, NOW)).toBe(false);
    expect(checkState('secret-abcdefgh', s, 'youtube', OTHER, NOW)).toBe(false);
    expect(checkState('secret-abcdefgh', s, 'youtube', ADMIN, NOW + 16 * 60_000)).toBe(false);
    expect(checkState('another-secret', s, 'youtube', ADMIN, NOW)).toBe(false);
    expect(checkState('secret-abcdefgh', `${s}x`, 'youtube', ADMIN, NOW)).toBe(false);
    expect(checkState('secret-abcdefgh', 'garbage', 'youtube', ADMIN, NOW)).toBe(false);
  });

  it('sends YouTube to Google for an offline upload grant, and TikTok to TikTok', () => {
    const g = new URL(authorizeUrl(yt, 'youtube', SITE, ADMIN, NOW)!);
    expect(g.origin + g.pathname).toBe('https://accounts.google.com/o/oauth2/v2/auth');
    expect(g.searchParams.get('client_id')).toBe(yt.youtubeClientId);
    expect(g.searchParams.get('redirect_uri')).toBe('https://saenggak.app/admin/connect/youtube');
    expect(g.searchParams.get('access_type')).toBe('offline');
    expect(g.searchParams.get('scope')).toContain('youtube.upload');

    const t = new URL(authorizeUrl(tk, 'tiktok', SITE, ADMIN, NOW)!);
    expect(t.origin + t.pathname).toBe('https://www.tiktok.com/v2/auth/authorize/');
    expect(t.searchParams.get('client_key')).toBe(tk.tiktokClientKey);
    expect(t.searchParams.get('scope')).toBe('user.info.basic,video.upload');
    expect(redirectUri(`${SITE}/`, 'tiktok')).toBe('https://saenggak.app/admin/connect/tiktok');

    expect(authorizeUrl({}, 'youtube', SITE, ADMIN, NOW)).toBeNull();

    const r = new URL(authorizeUrl(th, 'threads', SITE, ADMIN, NOW)!);
    expect(r.origin + r.pathname).toBe('https://www.threads.com/oauth/authorize');
    expect(r.searchParams.get('scope')).toBe('threads_basic,threads_content_publish');
    expect(r.searchParams.get('redirect_uri')).toBe('https://saenggak.app/admin/connect/threads');
    const i = new URL(authorizeUrl(ig, 'instagram', SITE, ADMIN, NOW)!);
    expect(i.origin + i.pathname).toBe('https://www.instagram.com/oauth/authorize');
    expect(i.searchParams.get('client_id')).toBe(ig.instagramAppId);
    expect(i.searchParams.get('scope')).toBe('instagram_business_basic,instagram_business_content_publish');
  });

  it('keeps a 60-day Meta token, the user id and the username', async () => {
    const log: string[] = [];
    const ts = makeState(th.threadsAppSecret!, 'threads', ADMIN, NOW);
    const t = await finishConnect(th, 'threads', SITE, ADMIN, 'code-t', ts, NOW, fakeFetch(log));
    expect(t.patch).toEqual({ threadsToken: 'long-token-123456789', threadsUserId: '17841400000000001', threadsAccountName: 'saenggak.app' });
    expect(log[0]).toMatch(/^POST https:\/\/graph\.threads\.net\/oauth\/access_token .*grant_type=authorization_code/);
    expect(log[1]).toContain('GET https://graph.threads.net/access_token');

    const is = makeState(ig.instagramAppSecret!, 'instagram', ADMIN, NOW);
    const i = await finishConnect(ig, 'instagram', SITE, ADMIN, 'code-i#_', is, NOW, fakeFetch([]));
    expect(i.patch).toEqual({
      instagramToken: 'long-token-123456789',
      instagramUserId: '17841400000000001',
      instagramAccountName: 'saenggak.app',
      instagramApi: '',
    });
  });

  it('takes a pasted unified-login token and finds its Instagram account', async () => {
    const seen: string[] = [];
    const answer = (fb: string | null, ig: string | null) =>
      (async (input: string | URL | Request) => {
        const url = String(input);
        seen.push(url.split('?')[0]!);
        const body = url.includes('graph.facebook.com') ? fb : ig;
        return new Response(body ?? '{"error":{"message":"bad"}}', { status: body ? 200 : 400 });
      }) as typeof fetch;

    const fb = await instagramTokenPatch(
      'EAAsystemusertoken123',
      answer('{"data":[{"id":"17841400000000001","username":"saenggak80"}]}', null),
    );
    expect(fb).toEqual({
      instagramToken: 'EAAsystemusertoken123',
      instagramUserId: '17841400000000001',
      instagramAccountName: 'saenggak80',
      instagramApi: INSTAGRAM_FB_API,
    });
    expect(seen[0]).toBe('https://graph.facebook.com/v23.0/me/assigned_instagram_accounts');

    const ig = await instagramTokenPatch('IGAAinstagramtoken123', answer(null, '{"user_id":17841400000000002,"username":"saenggak80"}'));
    expect(ig).toMatchObject({ instagramUserId: '17841400000000002', instagramApi: '' });

    await expect(instagramTokenPatch('nothing-works-here-123', answer('{"data":[]}', null))).rejects.toThrow('no instagram account');
  });

  it('counts a Meta account set up by hand as connected, and forgets its user id on disconnect', () => {
    const byHand = { threadsUserId: '1234567890123', threadsToken: 'hand-made-token-123' };
    expect(accountView(byHand, 'threads', SITE)).toMatchObject({ hasApp: false, connected: true });
    expect(appPatch(byHand, 'threads', 'threads-app-123', 'threads-secret-456')).toMatchObject({ threadsToken: '', threadsUserId: '' });
  });

  it('keeps the refresh token and the channel name from a good code', async () => {
    const log: string[] = [];
    const state = makeState(yt.youtubeClientSecret!, 'youtube', ADMIN, NOW);
    const done = await finishConnect(yt, 'youtube', SITE, ADMIN, 'code-1', state, NOW, fakeFetch(log));
    expect(done.patch).toEqual({ youtubeRefreshToken: 'refresh-123456789', youtubeAccountName: '생각 채널' });
    expect(log[0]).toContain('grant_type=authorization_code');
    expect(log[0]).toContain(encodeURIComponent('https://saenggak.app/admin/connect/youtube'));

    const ts = makeState(tk.tiktokClientSecret!, 'tiktok', ADMIN, NOW);
    const t = await finishConnect(tk, 'tiktok', SITE, ADMIN, 'code-2', ts, NOW, fakeFetch([]));
    expect(t.patch).toEqual({ tiktokRefreshToken: 'refresh-123456789', tiktokAccountName: 'saenggak.app' });
  });

  it('refuses a stranger’s state, and says when no refresh token came back', async () => {
    const log: string[] = [];
    const theirs = makeState(yt.youtubeClientSecret!, 'youtube', OTHER, NOW);
    await expect(finishConnect(yt, 'youtube', SITE, ADMIN, 'c', theirs, NOW, fakeFetch(log))).rejects.toMatchObject({ code: 'bad_state' });
    expect(log).toEqual([]);

    const mine = makeState(yt.youtubeClientSecret!, 'youtube', ADMIN, NOW);
    await expect(
      finishConnect(yt, 'youtube', SITE, ADMIN, 'c', mine, NOW, fakeFetch([], { token: { access_token: 'a' } })),
    ).rejects.toMatchObject({ code: 'no_refresh_token' });
    await expect(
      finishConnect(yt, 'youtube', SITE, ADMIN, 'c', mine, NOW, fakeFetch([], { status: 400, token: { error: { message: 'bad' } } })),
    ).rejects.toMatchObject({ code: 'exchange_failed' });
  });

  it('forgets the sign-in when a different app is saved, never shows the secret', () => {
    const connected = { ...yt, youtubeRefreshToken: 'refresh-123456789', youtubeAccountName: '생각 채널' };
    expect(appPatch(connected, 'youtube', yt.youtubeClientId!, 'new-secret-123')).toEqual({
      youtubeClientId: yt.youtubeClientId,
      youtubeClientSecret: 'new-secret-123',
    });
    expect(appPatch(connected, 'youtube', 'other-client-1', 'new-secret-123')).toMatchObject({ youtubeRefreshToken: '' });
    const v = accountView(connected, 'youtube', SITE);
    expect(v).toEqual({
      channel: 'youtube',
      clientId: yt.youtubeClientId,
      hasApp: true,
      connected: true,
      account: '생각 채널',
      redirectUri: 'https://saenggak.app/admin/connect/youtube',
    });
    expect(JSON.stringify(v)).not.toContain('secret');
  });
});

describe('admin video account routes', () => {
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
  const make = (start: SocialTokens = {}) => {
    let secret: SocialTokens = { instagramToken: 'keep-this-token', ...start };
    const tokens = {
      read: async () => secret,
      patch: async (p: Partial<SocialTokens>) => (secret = { ...secret, ...p }),
    };
    const h = adminHandler({
      admin: {} as AdminRepository,
      photoStore: { put: async () => {}, remove: async () => {} },
      growth: {} as GrowthAdmin,
      pickNow: async () => 0,
      channels: async () => [],
      videos: {} as VideoStore,
      videoChannels: async () => [],
      tokens,
      site: SITE,
      fetchFn: fakeFetch([]),
      now: () => new Date(NOW),
    });
    return { h, secret: () => secret };
  };
  const ch = (channel: string, body?: unknown) => ({
    pathParameters: { channel },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });

  it('saves the app, signs in, and lists the account without its secret', async () => {
    const { h, secret } = make();
    const saved = parse(
      await h(event('PUT /admin/videos/accounts/{channel}/app', ch('youtube', { clientId: ' yt-client-123.apps ', clientSecret: 'yt-secret-456' }))),
    );
    expect(saved.status).toBe(200);
    expect(saved.body.account).toMatchObject({ hasApp: true, connected: false });
    expect(secret().instagramToken).toBe('keep-this-token');

    const start = parse(await h(event('POST /admin/videos/accounts/{channel}/start', ch('youtube'))));
    const state = new URL(start.body.url).searchParams.get('state');

    const done = parse(await h(event('POST /admin/videos/accounts/{channel}/finish', ch('youtube', { code: 'c-1', state }))));
    expect(done.status).toBe(200);
    expect(done.body.account).toMatchObject({ connected: true, account: '생각 채널' });
    expect(secret().youtubeRefreshToken).toBe('refresh-123456789');

    const list = parse(await h(event('GET /admin/videos/accounts')));
    expect(list.body.accounts.map((a: { channel: string; connected: boolean }) => [a.channel, a.connected])).toEqual([
      ['youtube', true],
      ['tiktok', false],
      ['threads', false],
      ['instagram', false],
    ]);
    expect(JSON.stringify(list.body)).not.toContain('yt-secret-456');
    expect(JSON.stringify(list.body)).not.toContain('refresh-123456789');

    const off = parse(await h(event('DELETE /admin/videos/accounts/{channel}', ch('youtube'))));
    expect(off.body.account).toMatchObject({ hasApp: true, connected: false });
    expect(secret().youtubeRefreshToken).toBe('');
  });

  it('turns away an unknown channel, a missing app and a bad state', async () => {
    const { h } = make();
    expect(parse(await h(event('POST /admin/videos/accounts/{channel}/start', ch('facebook')))).status).toBe(400);
    expect(parse(await h(event('POST /admin/videos/accounts/{channel}/start', ch('tiktok')))).body).toEqual({ error: 'no_app' });
    const { h: h2 } = make(tk);
    const bad = parse(await h2(event('POST /admin/videos/accounts/{channel}/finish', ch('tiktok', { code: 'c', state: 'x.y' }))));
    expect(bad).toMatchObject({ status: 409, body: { error: 'bad_state' } });
    expect(
      parse(await h2(event('PUT /admin/videos/accounts/{channel}/app', ch('tiktok', { clientId: 'short', clientSecret: 'x' })))).status,
    ).toBe(400);
  });
});
