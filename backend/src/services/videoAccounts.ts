import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { call, usable, type Fetch, type SocialTokens } from './meta.js';
import { GOOGLE_TOKEN, TIKTOK_API } from './videoPublishers.js';

/**
 * Connecting Saenggak's own YouTube and TikTok accounts from the admin
 * console, so nobody copies tokens by hand:
 *   1. An admin pastes the app's client id and secret (made once in Google
 *      Cloud or TikTok for Developers).
 *   2. 연결 sends them to Google or TikTok to sign in as the account and allow
 *      uploads. They come back to /admin/connect/{channel}?code=…&state=…
 *   3. The console hands the code to the server, which swaps it for a refresh
 *      token and keeps it in the SocialTokens secret, with the account's name.
 * The state is signed with the app's secret, names the admin who started and
 * lasts 15 minutes, so a code meant for someone else is never kept.
 */

export const ACCOUNT_CHANNELS = ['youtube', 'tiktok'] as const;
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

const STATE_TTL_MS = 15 * 60_000;

/** What the console shows for one account; never the secret or the token. */
export type AccountView = {
  channel: AccountChannel;
  /** The app's client id (YouTube) or client key (TikTok); not a secret. */
  clientId: string | null;
  hasApp: boolean;
  connected: boolean;
  /** The channel's title or the TikTok display name, when known. */
  account: string | null;
  /** The address to register with Google or TikTok, exactly. */
  redirectUri: string;
};

const keys = {
  youtube: { id: 'youtubeClientId', secret: 'youtubeClientSecret', token: 'youtubeRefreshToken', name: 'youtubeAccountName' },
  tiktok: { id: 'tiktokClientKey', secret: 'tiktokClientSecret', token: 'tiktokRefreshToken', name: 'tiktokAccountName' },
} as const satisfies Record<AccountChannel, Record<string, keyof SocialTokens>>;

export const redirectUri = (site: string, channel: AccountChannel) => `${site.replace(/\/+$/, '')}/admin/connect/${channel}`;

export function accountView(tokens: SocialTokens, channel: AccountChannel, site: string): AccountView {
  const k = keys[channel];
  const id = tokens[k.id];
  const hasApp = usable(id) && usable(tokens[k.secret]);
  const connected = hasApp && usable(tokens[k.token]);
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
    ...(changed ? { [k.token]: '', [k.name]: '' } : {}),
  };
}

export const disconnectPatch = (channel: AccountChannel): Partial<SocialTokens> => ({
  [keys[channel].token]: '',
  [keys[channel].name]: '',
});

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
  const q =
    channel === 'youtube'
      ? new URLSearchParams({
          client_id: id,
          redirect_uri: redirectUri(site, channel),
          response_type: 'code',
          scope: YOUTUBE_SCOPES.join(' '),
          // A refresh token every time, so a second 연결 replaces the first.
          access_type: 'offline',
          prompt: 'consent select_account',
          state,
        })
      : new URLSearchParams({
          client_key: id,
          redirect_uri: redirectUri(site, channel),
          response_type: 'code',
          scope: TIKTOK_SCOPES.join(','),
          state,
        });
  return `${channel === 'youtube' ? GOOGLE_AUTH : TIKTOK_AUTH}?${q}`;
}

export class ConnectError extends Error {
  constructor(readonly code: 'no_app' | 'bad_state' | 'no_refresh_token' | 'exchange_failed', message: string = code) {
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

/** The YouTube channel's title or the TikTok display name; null if it can't be read. */
async function accountName(channel: AccountChannel, access: string, fetchFn: Fetch): Promise<string | null> {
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
