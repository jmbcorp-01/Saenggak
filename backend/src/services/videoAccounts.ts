import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { call, INSTAGRAM_API, INSTAGRAM_FB_API, usable, type Fetch, type SocialTokens } from './meta.js';
import { GOOGLE_TOKEN, TIKTOK_API } from './videoPublishers.js';

/**
 * Connecting Saenggak's own YouTube, TikTok, Threads and Instagram accounts
 * from the admin console, so nobody copies tokens by hand:
 *   1. An admin pastes the app's id and secret (made once in Google Cloud,
 *      TikTok for Developers or Meta for Developers).
 *   2. 연결 sends them to sign in as the account and allow posting. They come
 *      back to /admin/connect/{channel}?code=…&state=…
 *   3. The console hands the code to the server, which swaps it for a token
 *      (a refresh token for Google and TikTok, a 60-day token for Meta that
 *      the weekly job renews) and keeps it in the SocialTokens secret, with
 *      the account's name.
 * The state is signed with the app's secret, names the admin who started and
 * lasts 15 minutes, so a code meant for someone else is never kept.
 */

export const ACCOUNT_CHANNELS = ['youtube', 'tiktok', 'threads', 'instagram'] as const;
export type AccountChannel = (typeof ACCOUNT_CHANNELS)[number];
export const isAccountChannel = (v: unknown): v is AccountChannel =>
  typeof v === 'string' && (ACCOUNT_CHANNELS as readonly string[]).includes(v);

export const GOOGLE_AUTH = 'https://accounts.google.com/o/oauth2/v2/auth';
export const YOUTUBE_SCOPES = [
  'https://www.googleapis.com/auth/youtube.upload',
  // Only to show which channel was connected.
  'https://www.googleapis.com/auth/youtube.readonly',
];
export const YOUTUBE_CHANNELS = 'https://www.googleapis.com/youtube/v3/channels';
export const TIKTOK_AUTH = 'https://www.tiktok.com/v2/auth/authorize/';
export const TIKTOK_SCOPES = ['user.info.basic', 'video.upload'];
// threads.net now redirects to threads.com without the path, so use threads.com directly.
export const THREADS_AUTH = 'https://www.threads.com/oauth/authorize';
export const THREADS_SCOPES = ['threads_basic', 'threads_content_publish'];
export const INSTAGRAM_AUTH = 'https://www.instagram.com/oauth/authorize';
export const INSTAGRAM_SCOPES = ['instagram_business_basic', 'instagram_business_content_publish'];
const META = {
  threads: {
    code: 'https://graph.threads.net/oauth/access_token',
    longLived: 'https://graph.threads.net/access_token',
    longGrant: 'th_exchange_token',
    me: 'https://graph.threads.net/v1.0/me',
  },
  instagram: {
    code: 'https://api.instagram.com/oauth/access_token',
    longLived: 'https://graph.instagram.com/access_token',
    longGrant: 'ig_exchange_token',
    me: 'https://graph.instagram.com/v23.0/me',
  },
} as const;

const STATE_TTL_MS = 15 * 60_000;

/** What the console shows for one account; never the secret or the token. */
export type AccountView = {
  channel: AccountChannel;
  /** The app's client id (YouTube), client key (TikTok) or app id (Meta); not a secret. */
  clientId: string | null;
  hasApp: boolean;
  connected: boolean;
  /** The channel's title, the TikTok display name or the Meta username, when known. */
  account: string | null;
  /** The address to register with Google or TikTok, exactly. */
  redirectUri: string;
};

type Keys = { id: keyof SocialTokens; secret: keyof SocialTokens; token: keyof SocialTokens; name: keyof SocialTokens; user?: keyof SocialTokens };
const keys: Record<AccountChannel, Keys> = {
  youtube: { id: 'youtubeClientId', secret: 'youtubeClientSecret', token: 'youtubeRefreshToken', name: 'youtubeAccountName' },
  tiktok: { id: 'tiktokClientKey', secret: 'tiktokClientSecret', token: 'tiktokRefreshToken', name: 'tiktokAccountName' },
  threads: { id: 'threadsAppId', secret: 'threadsAppSecret', token: 'threadsToken', name: 'threadsAccountName', user: 'threadsUserId' },
  instagram: { id: 'instagramAppId', secret: 'instagramAppSecret', token: 'instagramToken', name: 'instagramAccountName', user: 'instagramUserId' },
};

const isMeta = (c: AccountChannel): c is 'threads' | 'instagram' => c === 'threads' || c === 'instagram';

/** Whether posts can go there: Google and TikTok need the app too, to renew the token; Meta needs the user id. */
function signedIn(tokens: SocialTokens, k: Keys): boolean {
  if (k.user) return usable(tokens[k.token]) && usable(tokens[k.user]);
  return usable(tokens[k.id]) && usable(tokens[k.secret]) && usable(tokens[k.token]);
}

export const redirectUri = (site: string, channel: AccountChannel) => `${site.replace(/\/+$/, '')}/admin/connect/${channel}`;

export function accountView(tokens: SocialTokens, channel: AccountChannel, site: string): AccountView {
  const k = keys[channel];
  const id = tokens[k.id];
  const hasApp = usable(id) && usable(tokens[k.secret]);
  // Meta accounts set up by hand in the secret (no app here) still count.
  const connected = signedIn(tokens, k);
  return {
    channel,
    clientId: usable(id) ? id : null,
    hasApp,
    connected,
    account: connected ? (tokens[k.name] ?? null) : null,
    redirectUri: redirectUri(site, channel),
  };
}

/** Saving a different app forgets the old sign-in, which only that app can use. */
export function appPatch(tokens: SocialTokens, channel: AccountChannel, clientId: string, clientSecret: string): Partial<SocialTokens> {
  const k = keys[channel];
  const changed = tokens[k.id] !== clientId;
  return {
    [k.id]: clientId,
    [k.secret]: clientSecret,
    ...(changed ? forget(k) : {}),
  };
}

const forget = (k: Keys): Partial<SocialTokens> => ({
  [k.token]: '',
  [k.name]: '',
  ...(k.user ? { [k.user]: '' } : {}),
  ...(k.user === 'instagramUserId' ? { instagramApi: '' } : {}),
});

export const disconnectPatch = (channel: AccountChannel): Partial<SocialTokens> => forget(keys[channel]);

const b64 = (b: Buffer | string) => Buffer.from(b).toString('base64url');
const sign = (secret: string, body: string) => createHmac('sha256', secret).update(body).digest('base64url');

export function makeState(secret: string, channel: AccountChannel, admin: string, now: number): string {
  const body = b64(JSON.stringify({ c: channel, a: admin, e: now + STATE_TTL_MS, n: randomBytes(12).toString('base64url') }));
  return `${body}.${sign(secret, body)}`;
}

/** Whether [state] came from [makeState] for this channel and admin, and is still fresh. */
export function checkState(secret: string, state: string, channel: AccountChannel, admin: string, now: number): boolean {
  const [body, mac, extra] = state.split('.');
  if (!body || !mac || extra !== undefined) return false;
  const want = Buffer.from(sign(secret, body));
  const got = Buffer.from(mac);
  if (want.length !== got.length || !timingSafeEqual(want, got)) return false;
  try {
    const s = JSON.parse(Buffer.from(body, 'base64url').toString()) as { c?: string; a?: string; e?: number };
    return s.c === channel && s.a === admin && typeof s.e === 'number' && s.e > now;
  } catch {
    return false;
  }
}

/** Where 연결 sends the admin's browser, or null when the app's keys are missing. */
export function authorizeUrl(tokens: SocialTokens, channel: AccountChannel, site: string, admin: string, now: number): string | null {
  const k = keys[channel];
  const id = tokens[k.id];
  const secret = tokens[k.secret];
  if (!usable(id) || !usable(secret)) return null;
  const state = makeState(secret, channel, admin, now);
  const redirect_uri = redirectUri(site, channel);
  switch (channel) {
    case 'youtube':
      return `${GOOGLE_AUTH}?${new URLSearchParams({
        client_id: id,
        redirect_uri,
        response_type: 'code',
        scope: YOUTUBE_SCOPES.join(' '),
        // A refresh token every time, so a second 연결 replaces the first.
        access_type: 'offline',
        prompt: 'consent select_account',
        state,
      })}`;
    case 'tiktok':
      return `${TIKTOK_AUTH}?${new URLSearchParams({ client_key: id, redirect_uri, response_type: 'code', scope: TIKTOK_SCOPES.join(','), state })}`;
    case 'threads':
      return `${THREADS_AUTH}?${new URLSearchParams({ client_id: id, redirect_uri, response_type: 'code', scope: THREADS_SCOPES.join(','), state })}`;
    case 'instagram':
      return `${INSTAGRAM_AUTH}?${new URLSearchParams({
        client_id: id,
        redirect_uri,
        response_type: 'code',
        scope: INSTAGRAM_SCOPES.join(','),
        // Shows the sign-in even when another Instagram account is open in the browser.
        force_reauth: 'true',
        state,
      })}`;
  }
}

export class ConnectError extends Error {
  constructor(
    readonly code: 'no_app' | 'bad_state' | 'no_refresh_token' | 'exchange_failed' | 'bad_token',
    message: string = code,
  ) {
    super(message);
  }
}

/**
 * Swaps the code Google or TikTok sent back for a refresh token and the
 * account's name. Returns what to save in the secret.
 */
export async function finishConnect(
  tokens: SocialTokens,
  channel: AccountChannel,
  site: string,
  admin: string,
  code: string,
  state: string,
  now: number,
  fetchFn: Fetch = fetch,
): Promise<{ patch: Partial<SocialTokens>; account: string | null }> {
  const k = keys[channel];
  const id = tokens[k.id];
  const secret = tokens[k.secret];
  if (!usable(id) || !usable(secret)) throw new ConnectError('no_app');
  if (!checkState(secret, state, channel, admin, now)) throw new ConnectError('bad_state');

  if (isMeta(channel)) return finishMeta(channel, k, id, secret, redirectUri(site, channel), code, fetchFn);

  let r: Record<string, unknown>;
  try {
    r =
      channel === 'youtube'
        ? await call(fetchFn, GOOGLE_TOKEN, {
            client_id: id,
            client_secret: secret,
            code,
            grant_type: 'authorization_code',
            redirect_uri: redirectUri(site, channel),
          })
        : await call(fetchFn, `${TIKTOK_API}/oauth/token/`, {
            client_key: id,
            client_secret: secret,
            code,
            grant_type: 'authorization_code',
            redirect_uri: redirectUri(site, channel),
          });
  } catch (e) {
    throw new ConnectError('exchange_failed', e instanceof Error ? e.message : String(e));
  }
  // TikTok answers some failures with 200 and an error field.
  if (typeof r.error === 'string' && r.error && r.error !== 'ok') {
    throw new ConnectError('exchange_failed', `${r.error} ${String(r.error_description ?? '')}`.trim());
  }
  const refresh = r.refresh_token;
  const access = r.access_token;
  if (typeof refresh !== 'string' || !refresh) throw new ConnectError('no_refresh_token');

  const account = typeof access === 'string' ? await accountName(channel, access, fetchFn) : null;
  return { patch: { [k.token]: refresh, [k.name]: account ?? '' }, account };
}

/**
 * Meta gives a one-hour token and the user id for the code, then a 60-day
 * token for that one. The weekly job renews it from there.
 */
async function finishMeta(
  channel: 'threads' | 'instagram',
  k: Keys,
  id: string,
  secret: string,
  redirect: string,
  code: string,
  fetchFn: Fetch,
): Promise<{ patch: Partial<SocialTokens>; account: string | null }> {
  const m = META[channel];
  let long: string;
  let userId: string;
  try {
    // Instagram's code can arrive with "#_" on the end, which is not part of it.
    const res = await fetchFn(m.code, {
      method: 'POST',
      body: new URLSearchParams({
        client_id: id,
        client_secret: secret,
        code: code.replace(/#_$/, ''),
        grant_type: 'authorization_code',
        redirect_uri: redirect,
      }),
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      signal: AbortSignal.timeout(20_000),
    });
    const text = await res.text();
    const r = JSON.parse(text || '{}') as Record<string, unknown>;
    if (!res.ok) {
      const err = r.error as { message?: string } | string | undefined;
      throw new Error(`${res.status} ${typeof err === 'string' ? `${err} ${String(r.error_message ?? '')}` : (err?.message ?? 'request failed')}`);
    }
    // Instagram has answered both flat and inside data[0].
    const first = (Array.isArray(r.data) ? (r.data[0] as Record<string, unknown>) : r) ?? {};
    const short = first.access_token;
    // The user id is a number too big for JavaScript, so it is read from the text.
    userId = /"user_id"\s*:\s*"?(\d+)/.exec(text)?.[1] ?? '';
    if (typeof short !== 'string' || !short || !userId) throw new ConnectError('no_refresh_token');
    const l = await call(fetchFn, m.longLived, { grant_type: m.longGrant, client_secret: secret, access_token: short }, 'GET');
    if (typeof l.access_token !== 'string' || !l.access_token) throw new ConnectError('no_refresh_token');
    long = l.access_token;
  } catch (e) {
    if (e instanceof ConnectError) throw e;
    throw new ConnectError('exchange_failed', e instanceof Error ? e.message : String(e));
  }
  const account = await metaName(m.me, long, fetchFn);
  const host = channel === 'instagram' ? { instagramApi: '' } : {};
  return { patch: { [k.token]: long, [k.user!]: userId, [k.name]: account ?? '', ...host }, account };
}

async function metaName(me: string, token: string, fetchFn: Fetch): Promise<string | null> {
  try {
    const res = await fetchFn(`${me}?${new URLSearchParams({ fields: 'username', access_token: token })}`, {
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) return null;
    const j = (await res.json()) as { username?: string };
    return typeof j.username === 'string' && j.username ? j.username.slice(0, 100) : null;
  } catch {
    return null;
  }
}

/** The YouTube channel's title or the TikTok display name; null if it can't be read. */
async function accountName(channel: 'youtube' | 'tiktok', access: string, fetchFn: Fetch): Promise<string | null> {
  try {
    const url =
      channel === 'youtube'
        ? `${YOUTUBE_CHANNELS}?part=snippet&mine=true`
        : `${TIKTOK_API}/user/info/?fields=display_name`;
    const res = await fetchFn(url, { headers: { authorization: `Bearer ${access}` }, signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return null;
    const j = (await res.json()) as {
      items?: { snippet?: { title?: string } }[];
      data?: { user?: { display_name?: string } };
    };
    const name = channel === 'youtube' ? j.items?.[0]?.snippet?.title : j.data?.user?.display_name;
    return typeof name === 'string' && name ? name.slice(0, 100) : null;
  } catch {
    return null;
  }
}

async function getText(fetchFn: Fetch, url: string): Promise<string | null> {
  try {
    const res = await fetchFn(url, { signal: AbortSignal.timeout(15_000) });
    const text = await res.text();
    return res.ok ? text : null;
  } catch {
    return null;
  }
}

/**
 * New Meta apps connect Instagram through unified login, whose dashboard
 * hands out a system-user token that never expires. The admin pastes that
 * token; this finds the Instagram account it can post to and which Graph
 * host it belongs to. A token from Instagram login works too.
 */
export async function instagramTokenPatch(token: string, fetchFn: Fetch = fetch): Promise<Partial<SocialTokens>> {
  const q = (fields: string) => new URLSearchParams({ fields, access_token: token });
  // Ids are read from the text: Instagram's can be too big for a JavaScript number.
  const fb = await getText(fetchFn, `${INSTAGRAM_FB_API}/me/assigned_instagram_accounts?${q('id,username')}`);
  const fbId = fb ? /"id"\s*:\s*"?(\d+)/.exec(fb)?.[1] : undefined;
  if (fb && fbId) {
    const name = /"username"\s*:\s*"([^"]+)"/.exec(fb)?.[1] ?? '';
    return { instagramToken: token, instagramUserId: fbId, instagramAccountName: name, instagramApi: INSTAGRAM_FB_API };
  }
  const ig = await getText(fetchFn, `${INSTAGRAM_API}/me?${q('user_id,username')}`);
  const igId = ig ? /"user_id"\s*:\s*"?(\d+)/.exec(ig)?.[1] : undefined;
  if (ig && igId) {
    const name = /"username"\s*:\s*"([^"]+)"/.exec(ig)?.[1] ?? '';
    return { instagramToken: token, instagramUserId: igId, instagramAccountName: name, instagramApi: '' };
  }
  throw new ConnectError('bad_token', 'no instagram account for this token');
}
