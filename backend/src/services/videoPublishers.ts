import { call, INSTAGRAM_API, instagramApiOf, THREADS_API, usable, wait, type Fetch, type SocialTokens } from './meta.js';
import type { VideoPublisher } from './videoPorts.js';

/**
 * Saenggak's own video accounts. Each takes a public video address and
 * returns the id of the new post. A channel without its keys is not used.
 *   Instagram Reels and Threads: Meta fetches the video from its address.
 *   YouTube Shorts: the video is uploaded (a vertical video under 60 s is a Short).
 *   TikTok: the video goes to the account's inbox as a draft; someone
 *   finishes posting it in the TikTok app, as TikTok asks of apps not yet audited.
 */

type Video = { videoUrl: string; caption: string; title: string };

/** Meta processes a video before it can be published: waits for FINISHED. */
async function waitForContainer(fetchFn: Fetch, url: string, token: string, field: 'status' | 'status_code', pause: number) {
  for (let k = 0; k < 24; k++) {
    await wait(pause);
    const r = await call(fetchFn, url, { fields: field, access_token: token }, 'GET');
    const s = String(r[field] ?? '');
    if (s === 'FINISHED') return;
    if (s === 'ERROR' || s === 'EXPIRED') throw new Error(`video processing ${s.toLowerCase()}`);
  }
  throw new Error('video processing timed out');
}

export class InstagramReelsPublisher implements VideoPublisher {
  channel = 'instagram';
  constructor(
    private readonly userId: string,
    private readonly token: string,
    private readonly fetchFn: Fetch = fetch,
    private readonly pause = 10_000,
    private readonly api = INSTAGRAM_API,
  ) {}

  async publishVideo(v: Video): Promise<string> {
    const container = await call(this.fetchFn, `${this.api}/${this.userId}/media`, {
      media_type: 'REELS',
      video_url: v.videoUrl,
      caption: v.caption,
      share_to_feed: 'true',
      access_token: this.token,
    });
    await waitForContainer(this.fetchFn, `${this.api}/${String(container.id)}`, this.token, 'status_code', this.pause);
    const done = await call(this.fetchFn, `${this.api}/${this.userId}/media_publish`, {
      creation_id: String(container.id),
      access_token: this.token,
    });
    return String(done.id);
  }
}

export class ThreadsVideoPublisher implements VideoPublisher {
  channel = 'threads';
  constructor(
    private readonly userId: string,
    private readonly token: string,
    private readonly fetchFn: Fetch = fetch,
    private readonly pause = 10_000,
  ) {}

  async publishVideo(v: Video): Promise<string> {
    const container = await call(this.fetchFn, `${THREADS_API}/${this.userId}/threads`, {
      media_type: 'VIDEO',
      video_url: v.videoUrl,
      text: v.caption.slice(0, 500),
      access_token: this.token,
    });
    await waitForContainer(this.fetchFn, `${THREADS_API}/${String(container.id)}`, this.token, 'status', this.pause);
    const done = await call(this.fetchFn, `${THREADS_API}/${this.userId}/threads_publish`, {
      creation_id: String(container.id),
      access_token: this.token,
    });
    return String(done.id);
  }
}

async function download(fetchFn: Fetch, url: string): Promise<Uint8Array<ArrayBuffer>> {
  const res = await fetchFn(url, { signal: AbortSignal.timeout(60_000) });
  if (!res.ok) throw new Error(`${res.status} video not found`);
  return new Uint8Array(await res.arrayBuffer());
}

async function jsonOf(res: Response): Promise<Record<string, unknown>> {
  return (await res.json().catch(() => ({}))) as Record<string, unknown>;
}

export const GOOGLE_TOKEN = 'https://oauth2.googleapis.com/token';
export const YOUTUBE_UPLOAD = 'https://www.googleapis.com/upload/youtube/v3/videos';

export class YouTubePublisher implements VideoPublisher {
  channel = 'youtube';
  constructor(
    private readonly clientId: string,
    private readonly clientSecret: string,
    private readonly refreshToken: string,
    private readonly fetchFn: Fetch = fetch,
  ) {}

  private async accessToken(): Promise<string> {
    const r = await call(this.fetchFn, GOOGLE_TOKEN, {
      client_id: this.clientId,
      client_secret: this.clientSecret,
      refresh_token: this.refreshToken,
      grant_type: 'refresh_token',
    });
    if (typeof r.access_token !== 'string') throw new Error('youtube sign-in failed');
    return r.access_token;
  }

  async publishVideo(v: Video): Promise<string> {
    const [token, bytes] = await Promise.all([this.accessToken(), download(this.fetchFn, v.videoUrl)]);
    const start = await this.fetchFn(`${YOUTUBE_UPLOAD}?uploadType=resumable&part=snippet,status`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`,
        'content-type': 'application/json; charset=UTF-8',
        'x-upload-content-type': 'video/mp4',
        'x-upload-content-length': String(bytes.length),
      },
      body: JSON.stringify({
        snippet: { title: v.title.slice(0, 100), description: v.caption.slice(0, 4900), categoryId: '22', defaultLanguage: 'ko' },
        status: { privacyStatus: 'public', selfDeclaredMadeForKids: false },
      }),
      signal: AbortSignal.timeout(20_000),
    });
    const location = start.headers.get('location');
    if (!start.ok || !location) throw new Error(`${start.status} youtube upload refused`);
    const put = await this.fetchFn(location, {
      method: 'PUT',
      headers: { 'content-type': 'video/mp4', 'content-length': String(bytes.length) },
      body: bytes,
      signal: AbortSignal.timeout(120_000),
    });
    const done = await jsonOf(put);
    if (!put.ok || typeof done.id !== 'string') throw new Error(`${put.status} youtube upload failed`);
    return done.id;
  }
}

export const TIKTOK_API = 'https://open.tiktokapis.com/v2';
const TIKTOK_STATUS_CHECKS = 8;
const TIKTOK_STATUS_WAIT_MS = 5_000;

export class TikTokInboxPublisher implements VideoPublisher {
  channel = 'tiktok';
  constructor(
    private readonly clientKey: string,
    private readonly clientSecret: string,
    private readonly refreshToken: string,
    /** TikTok may hand back a new refresh token; it must be kept for next time. */
    private readonly saveRefreshToken: (token: string) => Promise<void>,
    private readonly fetchFn: Fetch = fetch,
    /** Waits between status checks; tests skip the wait. */
    private readonly sleep: (ms: number) => Promise<void> = (ms) => new Promise((r) => setTimeout(r, ms)),
  ) {}

  private async accessToken(): Promise<string> {
    const r = await call(this.fetchFn, `${TIKTOK_API}/oauth/token/`, {
      client_key: this.clientKey,
      client_secret: this.clientSecret,
      grant_type: 'refresh_token',
      refresh_token: this.refreshToken,
    });
    if (typeof r.access_token !== 'string') throw new Error('tiktok sign-in failed');
    if (typeof r.refresh_token === 'string' && r.refresh_token !== this.refreshToken) {
      await this.saveRefreshToken(r.refresh_token);
    }
    return r.access_token;
  }

  async publishVideo(v: Video): Promise<string> {
    const [token, bytes] = await Promise.all([this.accessToken(), download(this.fetchFn, v.videoUrl)]);
    const init = await this.fetchFn(`${TIKTOK_API}/post/publish/inbox/video/init/`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json; charset=UTF-8' },
      body: JSON.stringify({
        source_info: { source: 'FILE_UPLOAD', video_size: bytes.length, chunk_size: bytes.length, total_chunk_count: 1 },
      }),
      signal: AbortSignal.timeout(20_000),
    });
    const body = await jsonOf(init);
    const data = (body.data ?? {}) as { publish_id?: string; upload_url?: string };
    if (!init.ok || !data.publish_id || !data.upload_url) {
      const err = body.error as { message?: string } | undefined;
      throw new Error(`${init.status} ${err?.message ?? 'tiktok upload refused'}`);
    }
    const put = await this.fetchFn(data.upload_url, {
      method: 'PUT',
      headers: {
        'content-type': 'video/mp4',
        'content-length': String(bytes.length),
        'content-range': `bytes 0-${bytes.length - 1}/${bytes.length}`,
      },
      body: bytes,
      signal: AbortSignal.timeout(120_000),
    });
    if (!put.ok) throw new Error(`${put.status} tiktok upload failed`);
    await this.waitForInbox(token, data.publish_id);
    return data.publish_id;
  }

  /**
   * TikTok takes the file and then processes it on its own. Only after that
   * does the draft reach the account's inbox, so a failure there (a format it
   * won't take, an account it won't send to) would otherwise go unseen.
   * Checks for about 40 seconds (the job stops starting accounts near its end);
   * a video still processing then is left to finish.
   */
  private async waitForInbox(token: string, publishId: string): Promise<void> {
    for (let i = 0; i < TIKTOK_STATUS_CHECKS; i++) {
      await this.sleep(TIKTOK_STATUS_WAIT_MS);
      const d = await this.fetchStatus(token, publishId);
      if (d.status === 'FAILED') throw new Error(`tiktok processing failed: ${d.failReason ?? 'unknown'}`);
      if (d.status === 'SEND_TO_USER_INBOX' || d.status === 'PUBLISH_COMPLETE') return;
    }
  }

  private async fetchStatus(token: string, publishId: string): Promise<TikTokPostStatus> {
    const res = await this.fetchFn(`${TIKTOK_API}/post/publish/status/fetch/`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json; charset=UTF-8' },
      body: JSON.stringify({ publish_id: publishId }),
      signal: AbortSignal.timeout(15_000),
    });
    const body = await jsonOf(res);
    const err = body.error as { code?: string; message?: string } | undefined;
    if (!res.ok || (err?.code && err.code !== 'ok')) {
      throw new Error(`${res.status} tiktok status ${err?.code ?? ''} ${err?.message ?? ''}`.trim());
    }
    const d = (body.data ?? {}) as { status?: string; fail_reason?: string };
    return { status: d.status ?? 'UNKNOWN', ...(d.fail_reason ? { failReason: d.fail_reason } : {}) };
  }

  /** Asks TikTok where an earlier upload is now: processing, in the inbox, posted or failed. */
  async postStatus(publishId: string): Promise<TikTokPostStatus> {
    return this.fetchStatus(await this.accessToken(), publishId);
  }
}

export type TikTokPostStatus = { status: string; failReason?: string };

/** The video accounts that have their keys. */
export function videoPublishersFrom(
  tokens: SocialTokens,
  /** Saves changed keys back to the secret, over whatever it holds then. */
  saveTokens: (patch: Partial<SocialTokens>) => Promise<void>,
  fetchFn: Fetch = fetch,
): VideoPublisher[] {
  const list: VideoPublisher[] = [];
  if (usable(tokens.youtubeClientId) && usable(tokens.youtubeClientSecret) && usable(tokens.youtubeRefreshToken)) {
    list.push(new YouTubePublisher(tokens.youtubeClientId, tokens.youtubeClientSecret, tokens.youtubeRefreshToken, fetchFn));
  }
  if (usable(tokens.instagramUserId) && usable(tokens.instagramToken)) {
    list.push(new InstagramReelsPublisher(tokens.instagramUserId, tokens.instagramToken, fetchFn, undefined, instagramApiOf(tokens)));
  }
  if (usable(tokens.tiktokClientKey) && usable(tokens.tiktokClientSecret) && usable(tokens.tiktokRefreshToken)) {
    list.push(
      new TikTokInboxPublisher(
        tokens.tiktokClientKey,
        tokens.tiktokClientSecret,
        tokens.tiktokRefreshToken,
        (t) => saveTokens({ tiktokRefreshToken: t }),
        fetchFn,
      ),
    );
  }
  if (usable(tokens.threadsUserId) && usable(tokens.threadsToken)) {
    list.push(new ThreadsVideoPublisher(tokens.threadsUserId, tokens.threadsToken, fetchFn));
  }
  return list;
}
