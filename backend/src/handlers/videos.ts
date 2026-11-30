import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { nextEveningSlot } from '../growth/codes.js';
import { photoUrl } from '../services/photos.js';
import { VIDEO_CHANNELS, type Video, type VideoStatus, type VideoStore } from '../services/videoPorts.js';
import { cleanSettings } from '../services/videoRepository.js';
import { isUuid, json, parseBody, type Event } from './http.js';

export type VideoDeps = {
  videos: VideoStore;
  /** Which of Saenggak's own accounts that take video are connected. */
  videoChannels: () => Promise<string[]>;
  now?: () => Date;
};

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
 *   GET  /admin/videos/settings         auto-posting settings and the connected accounts
 *   PUT  /admin/videos/settings         { enabled, threshold, perDay, channels }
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
  return null;
}
