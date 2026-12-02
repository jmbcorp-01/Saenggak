import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { nextEveningSlot } from '../growth/codes.js';
import { photoUrl } from '../services/photos.js';
import { VIDEO_CHANNELS, type Video, type VideoStatus, type VideoStore } from '../services/videoPorts.js';
import { cleanSettings } from '../services/videoRepository.js';
import { TikTokInboxPublisher, videoPublishersFrom } from '../services/videoPublishers.js';
import type { Fetch, SocialTokens } from '../services/meta.js';
import {
  accountView,
  ACCOUNT_CHANNELS,
  appPatch,
  authorizeUrl,
  ConnectError,
  disconnectPatch,
  finishConnect,
  isAccountChannel,
  instagramTokenPatch,
} from '../services/videoAccounts.js';
import { isUuid, json, parseBody, type Event } from './http.js';

export type VideoDeps = {
  videos: VideoStore;
  /** Which of Saenggak's own accounts that take video are connected. */
  videoChannels: () => Promise<string[]>;
  now?: () => Date;
  /** The SocialTokens secret, for connecting the YouTube and TikTok accounts. */
  tokens?: { read(): Promise<SocialTokens>; patch(p: Partial<SocialTokens>): Promise<SocialTokens> };
  /** The site's address, for the sign-in's return address. */
  site?: string;
  fetchFn?: Fetch;
  /** Starts the publish job now, without waiting for it (the hourly job does the same). */
  publishNow?: () => Promise<void>;
};

const clean = (v: unknown, max: number) => (typeof v === 'string' ? v.trim().slice(0, max) : '');

const TABS: Record<string, VideoStatus[]> = {
  review: ['rendered'],
  scheduled: ['approved', 'failed'],
  done: ['posted', 'skipped', 'expired'],
};

const withUrls = (v: Video) => ({
  ...v,
  videoUrl: photoUrl(v.videoKey),
  posterUrl: photoUrl(v.posterKey),
  frameUrls: v.frameKeys.map((k) => photoUrl(k)),
});

/**
 * The admin's promo video pages (the admins check has already passed):
 *   GET  /admin/videos?tab=review|scheduled|done
 *   POST /admin/videos/{id}/decision    { approve, caption?, scheduledFor? }  approve for a time, or skip
 *   POST /admin/videos/{id}/mark        { status: 'posted' | 'rendered' }  posted by hand, or back to review
 *   POST /admin/videos/{id}/publish     { caption? }  approve for now and start posting to the chosen, connected accounts
 *   GET  /admin/videos/{id}/tiktok      where TikTok has the video now: { status, failReason? }
 *   GET  /admin/videos/settings         auto-posting settings and the connected accounts
 *   PUT  /admin/videos/settings         { enabled, threshold, perDay, channels }
 *   GET    /admin/videos/accounts                      YouTube and TikTok: app saved, connected, account name
 *   PUT    /admin/videos/accounts/{channel}/app        { clientId, clientSecret }  the app made in Google Cloud or TikTok
 *   PUT    /admin/videos/accounts/instagram/token      { token }  a token pasted from Meta's dashboard (unified login)
 *   POST   /admin/videos/accounts/{channel}/start      where to send the browser to sign in as the account
 *   POST   /admin/videos/accounts/{channel}/finish     { code, state }  what came back; keeps the refresh token
 *   DELETE /admin/videos/accounts/{channel}            forgets the sign-in
 * Returns null for any other route.
 */
export async function videoRoutes(deps: VideoDeps, event: Event, me: string): Promise<APIGatewayProxyResultV2 | null> {
  const id = event.pathParameters?.id;
  const now = deps.now?.() ?? new Date();
  switch (event.routeKey) {
    case 'GET /admin/videos': {
      const statuses = TABS[event.queryStringParameters?.tab ?? 'review'];
      if (!statuses) return json(400, { error: 'bad_request' });
      const [items, channels, settings] = await Promise.all([
        deps.videos.videos(statuses, 40),
        deps.videoChannels(),
        deps.videos.autoSettings(),
      ]);
      return json(200, { items: items.map(withUrls), channels, settings });
    }

    case 'POST /admin/videos/{id}/decision': {
      const b = parseBody(event);
      if (!isUuid(id) || typeof b?.approve !== 'boolean') return json(400, { error: 'bad_request' });
      const at = typeof b.scheduledFor === 'string' && !Number.isNaN(Date.parse(b.scheduledFor)) ? b.scheduledFor : undefined;
      const caption = typeof b.caption === 'string' ? b.caption.trim().slice(0, 600) : undefined;
      if (caption === '') return json(400, { error: 'bad_request' });
      const done = await deps.videos.decide(id, me, {
        approve: b.approve,
        caption,
        scheduledFor: at,
        slot: nextEveningSlot(now).toISOString(),
      });
      return done ? json(204, null) : json(404, { error: 'not_found' });
    }

    case 'POST /admin/videos/{id}/mark': {
      const status = parseBody(event)?.status;
      if (!isUuid(id) || (status !== 'posted' && status !== 'rendered')) return json(400, { error: 'bad_request' });
      return (await deps.videos.mark(id, me, status)) ? json(204, null) : json(404, { error: 'not_found' });
    }

    case 'GET /admin/videos/{id}/tiktok': {
      if (!isUuid(id)) return json(400, { error: 'bad_request' });
      const v = await deps.videos.video(id);
      const publishId = v?.posted.tiktok;
      if (!v || !publishId) return json(404, { error: 'not_found' });
      if (!deps.tokens) return json(503, { error: 'unavailable' });
      const tokens = deps.tokens;
      const tiktok = videoPublishersFrom(await tokens.read(), async (p) => void (await tokens.patch(p)), deps.fetchFn).find(
        (p): p is TikTokInboxPublisher => p instanceof TikTokInboxPublisher,
      );
      if (!tiktok) return json(409, { error: 'no_channel' });
      try {
        return json(200, await tiktok.postStatus(publishId));
      } catch (e) {
        console.error('tiktok status failed', id, e);
        return json(502, { error: 'tiktok_failed', detail: (e instanceof Error ? e.message : String(e)).slice(0, 200) });
      }
    }

    case 'POST /admin/videos/{id}/publish': {
      if (!isUuid(id)) return json(400, { error: 'bad_request' });
      if (!deps.publishNow) return json(503, { error: 'unavailable' });
      const [settings, connected] = await Promise.all([deps.videos.autoSettings(), deps.videoChannels()]);
      const targets = settings.channels.filter((c) => connected.includes(c));
      if (targets.length === 0) return json(409, { error: 'no_channel' });
      const at = now.toISOString();
      const b = parseBody(event);
      const caption = typeof b?.caption === 'string' ? b.caption.trim().slice(0, 600) || undefined : undefined;
      const done = await deps.videos.decide(id, me, { approve: true, caption, scheduledFor: at, slot: at });
      if (!done) return json(404, { error: 'not_found' });
      await deps.publishNow();
      return json(202, { channels: targets });
    }

    case 'GET /admin/videos/settings': {
      const [settings, channels] = await Promise.all([deps.videos.autoSettings(), deps.videoChannels()]);
      return json(200, { settings, channels, allChannels: VIDEO_CHANNELS });
    }

    case 'PUT /admin/videos/settings': {
      const b = parseBody(event);
      if (!b || typeof b.enabled !== 'boolean') return json(400, { error: 'bad_request' });
      const settings = cleanSettings(b);
      await deps.videos.saveAutoSettings(me, settings);
      return json(200, { settings });
    }
  }
  if (event.routeKey.includes(' /admin/videos/accounts')) {
    return accountRoutes(deps, event, me, now);
  }
  return null;
}

async function accountRoutes(deps: VideoDeps, event: Event, me: string, now: Date): Promise<APIGatewayProxyResultV2> {
  const { tokens } = deps;
  const site = deps.site ?? '';
  if (!tokens || !site) return json(503, { error: 'unavailable' });
  if (event.routeKey === 'GET /admin/videos/accounts') {
    const t = await tokens.read();
    return json(200, { accounts: ACCOUNT_CHANNELS.map((c) => accountView(t, c, site)) });
  }
  const channel = event.pathParameters?.channel;
  if (!isAccountChannel(channel)) return json(400, { error: 'bad_request' });
  switch (event.routeKey) {
    case 'PUT /admin/videos/accounts/{channel}/app': {
      const b = parseBody(event);
      const clientId = clean(b?.clientId, 300);
      const clientSecret = clean(b?.clientSecret, 300);
      if (clientId.length < 8 || clientSecret.length < 8 || /\s/.test(clientId + clientSecret)) {
        return json(400, { error: 'bad_request' });
      }
      const next = await tokens.patch(appPatch(await tokens.read(), channel, clientId, clientSecret));
      console.log('video account app saved', channel, 'by', me);
      return json(200, { account: accountView(next, channel, site) });
    }

    case 'PUT /admin/videos/accounts/{channel}/token': {
      const token = clean(parseBody(event)?.token, 1000);
      if (channel !== 'instagram' || token.length < 20 || /\s/.test(token)) return json(400, { error: 'bad_request' });
      try {
        const next = await tokens.patch(await instagramTokenPatch(token, deps.fetchFn));
        console.log('video account token saved', channel, 'by', me);
        return json(200, { account: accountView(next, channel, site) });
      } catch (e) {
        if (!(e instanceof ConnectError)) throw e;
        return json(409, { error: e.code });
      }
    }

    case 'POST /admin/videos/accounts/{channel}/start': {
      const url = authorizeUrl(await tokens.read(), channel, site, me, now.getTime());
      return url ? json(200, { url }) : json(409, { error: 'no_app' });
    }

    case 'POST /admin/videos/accounts/{channel}/finish': {
      const b = parseBody(event);
      const code = clean(b?.code, 2000);
      const state = clean(b?.state, 1000);
      if (!code || !state) return json(400, { error: 'bad_request' });
      try {
        const done = await finishConnect(await tokens.read(), channel, site, me, code, state, now.getTime(), deps.fetchFn);
        const next = await tokens.patch(done.patch);
        console.log('video account connected', channel, 'by', me);
        return json(200, { account: accountView(next, channel, site) });
      } catch (e) {
        if (!(e instanceof ConnectError)) throw e;
        console.error('video account connect failed', channel, e.code, e.message);
        return json(e.code === 'exchange_failed' ? 502 : 409, { error: e.code, detail: e.message.slice(0, 200) });
      }
    }

    case 'DELETE /admin/videos/accounts/{channel}': {
      const next = await tokens.patch(disconnectPatch(channel));
      console.log('video account disconnected', channel, 'by', me);
      return json(200, { account: accountView(next, channel, site) });
    }
  }
  return json(404, { error: 'not_found' });
}
