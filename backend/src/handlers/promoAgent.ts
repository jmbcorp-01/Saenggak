import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { draftQuestions, pickCandidates, publishDue } from '../growth/agent.js';
import { briefVideos, publishDueVideos, recordRender, type RenderResult } from '../growth/videos.js';
import { ClaudeCopywriter } from '../services/copywriter.js';
import { AuroraGrowthRepository } from '../services/growthRepository.js';
import { publishersFrom, refreshTokens, TokenSecret } from '../services/meta.js';
import { S3PhotoStore } from '../services/photos.js';
import { AuroraVideoRepository } from '../services/videoRepository.js';
import { videoPublishersFrom } from '../services/videoPublishers.js';
import { ClaudeVideoWriter } from '../services/videoWriter.js';

/**
 * The promo agent, run by EventBridge Scheduler:
 *   { job: 'pick' }       07:00 in Korea: picks today's candidates and drafts captions
 *   { job: 'publish' }    hourly: posts approved items and videos whose time has come
 *   { job: 'questions' }  Mondays: drafts questions for the next two weeks
 *   { job: 'tokens' }     Sundays: refreshes the Threads and Instagram tokens
 * and by the daily render workflow (.github/workflows/promo-video.yml):
 *   { job: 'videoBriefs', count }       today's video scripts, written if missing
 *   { job: 'videoRendered', result }    one video rendered (or failed): saved, reviewed, scored
 */
export type Job = 'pick' | 'publish' | 'questions' | 'tokens' | 'videoBriefs' | 'videoRendered';

const s3 = new S3Client({});

async function readFrame(key: string): Promise<Uint8Array> {
  const out = await s3.send(new GetObjectCommand({ Bucket: process.env.PHOTO_BUCKET!, Key: key }));
  return out.Body!.transformToByteArray();
}

export async function handler(
  event: { job?: Job; count?: number; result?: RenderResult },
  context?: { getRemainingTimeInMillis(): number },
): Promise<Record<string, unknown>> {
  const store = new AuroraGrowthRepository();
  const videos = new AuroraVideoRepository();
  const cards = new S3PhotoStore();
  const tokens = new TokenSecret();
  switch (event.job) {
    case 'pick': {
      const picked = await pickCandidates({ store, copywriter: new ClaudeCopywriter(), cards });
      return { picked, expiredVideos: (await videos.expire(3)).length };
    }
    case 'publish': {
      const current = await tokens.read();
      const site = process.env.SITE_URL ?? '';
      const report = await publishDue({ store, cards, publishers: publishersFrom(current), site });
      const videoReport = await publishDueVideos({
        store: videos,
        publishers: videoPublishersFrom(current, async (patch) => tokens.write({ ...(await tokens.read()), ...patch })),
        settings: await videos.autoSettings(),
        site,
        timeLeft: context ? () => context.getRemainingTimeInMillis() : undefined,
      });
      return { ...report, videos: videoReport };
    }
    case 'questions':
      return { drafted: await draftQuestions({ store, copywriter: new ClaudeCopywriter() }, new Date()) };
    case 'tokens': {
      const current = await tokens.read();
      if (publishersFrom(current).length === 0) return { refreshed: false };
      await tokens.write(await refreshTokens(current));
      return { refreshed: true };
    }
    case 'videoBriefs': {
      const n = Number(event.count ?? 2);
      const count = Number.isInteger(n) ? Math.min(4, Math.max(1, n)) : 2;
      return { briefs: await briefVideos({ store: videos, writer: new ClaudeVideoWriter() }, new Date(), count) };
    }
    case 'videoRendered': {
      if (!event.result || typeof event.result.id !== 'string') throw new Error('no result');
      return recordRender({ store: videos, reviewer: new ClaudeVideoWriter(), readFrame }, event.result, new Date());
    }
  }
  throw new Error(`unknown job ${String(event.job)}`);
}
