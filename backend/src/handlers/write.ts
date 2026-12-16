import { isLang } from '../posts/feed.js';
import { savePhoto, type PhotoDeps } from '../posts/photo.js';
import {
  editPost,
  ownFollowFields,
  publishPost,
  publishQuote,
  WRITES_PER_HOUR,
  type EditResult,
  type PublishDeps,
  type QuoteResult,
} from '../posts/publish.js';
import { DAYS_TO_FOLLOW } from '../rules/follow.js';
import { needsHumanCheck } from '../rules/risk.js';
import { normalizeHandle, profileProblem } from '../rules/signUp.js';
import { ClaudeContentFilter } from '../services/contentFilter.js';
import { TitanEmbedder } from '../services/embedder.js';
import { photoUrl, RekognitionPhotoChecker, S3PhotoStore } from '../services/photos.js';
import { AuroraRepository } from '../services/repository.js';
import { isUuid, json, parseBody, safely, userId, validTimeZone, type Event } from './http.js';


/**
 * Every route that calls the content filter:
 *   POST  /posts       { text, session, quoteOf? }  quoteOf makes it a 퍼가기 line (rules/quote.ts)
 *   PATCH /posts/{id}  { text, session }
 *   PUT   /me          { handle, displayName, bio, locale, timeZone }
 *   PUT   /me/photo    { jpeg: base64, source?: 'camera' | 'album' }  a camera photo must be one clear face
 *   DELETE /me/photo   back to the drawn avatar (no filter; here beside its PUT)
 * Posts run the full check: length, hand typing, content filter. The writer's
 * day comes from their profile's time zone; a localDate sent by older apps is ignored.
 */
export type WriteDeps = PublishDeps & PhotoDeps;

export const writeHandler = (deps: WriteDeps) =>
  safely(async (event: Event) => {
    const me = userId(event);
    // Taking one's own photo down is always allowed, suspended or not.
    if (event.routeKey === 'DELETE /me/photo') return removePhoto(deps, me);
    const posting = event.routeKey !== 'PUT /me' && event.routeKey !== 'PUT /me/photo';
    // Both lookups at once: they are independent and each is a database round trip.
    const [suspended, activity] = await Promise.all([
      deps.repo.isSuspended(me),
      posting ? deps.repo.activity(me) : null,
    ]);
    // Suspended people keep reading but cannot post, edit or change their profile.
    if (suspended) return json(403, { error: 'suspended' });
    if (event.routeKey === 'PUT /me') return saveProfile(deps, event);
    if (event.routeKey === 'PUT /me/photo') return putPhoto(deps, event);

    const body = parseBody(event);
    if (!body || typeof body.text !== 'string') return json(400, { error: 'bad_request' });
    const input = { authorId: me, text: body.text, session: body.session };
    // Posting that looks automated (bursts, or posts that keep scoring as
    // copied) waits for a passed typing check.
    if (activity && needsHumanCheck(activity)) return json(428, { error: 'human_check' });

    if (event.routeKey === 'POST /posts' && body.quoteOf !== undefined) {
      if (!isUuid(body.quoteOf)) return json(400, { error: 'bad_request' });
      return quoteResponse(deps, await publishQuote(deps, { ...input, quoteOf: body.quoteOf }), me);
    }

    let result: EditResult;
    if (event.routeKey === 'PATCH /posts/{id}') {
      const postId = event.pathParameters?.id;
      if (!isUuid(postId)) return json(400, { error: 'bad_request' });
      result = await editPost(deps, { ...input, postId });
    } else {
      result = await publishPost(deps, input);
    }

    switch (result.kind) {
      case 'invalid_length':
        return json(422, { error: 'invalid_length', verdict: result.verdict });
      case 'not_human':
        return json(422, { error: 'not_human', issues: result.issues });
      case 'blocked':
        return json(422, { error: 'blocked', reason: result.reason, followUnlocked: result.followUnlocked });
      case 'not_found':
        return json(404, { error: 'not_found' });
      case 'locked':
        return json(409, { error: 'locked' });
      case 'profile_required':
        return json(409, { error: 'profile_required' });
      case 'rate_limited':
        return json(429, { error: 'rate_limited' });
      case 'filter_unavailable':
        return json(503, { error: 'filter_unavailable' });
      case 'published':
        await deps.repo.recordAction(input.authorId, 'post');
        return json(event.routeKey === 'POST /posts' ? 201 : 200, {
          id: result.postId,
          typingMs: result.typingMs,
          similar: result.similar,
          firstPhrases: result.firstPhrases.map((p) => p.text),
          writingDays: result.writingDays,
          postCount: result.postCount,
          level: result.level,
          levelUp: result.levelUp,
          followUnlocked: result.followUnlocked,
        });
    }
  });

async function quoteResponse(deps: PublishDeps, result: QuoteResult, me: string) {
  switch (result.kind) {
    case 'invalid_quote':
      return json(422, { error: 'invalid_quote', verdict: result.verdict });
    case 'not_human':
      return json(422, { error: 'not_human', issues: result.issues });
    case 'blocked':
      return json(422, { error: 'blocked', reason: result.reason, followUnlocked: result.followUnlocked });
    case 'not_found':
      return json(404, { error: 'not_found' });
    case 'self':
      return json(400, { error: 'self' });
    case 'not_quotable':
      return json(400, { error: 'not_quotable' });
    case 'already_quoted':
      return json(409, { error: 'already_quoted' });
    case 'profile_required':
      return json(409, { error: 'profile_required' });
    case 'rate_limited':
      return json(429, { error: 'rate_limited' });
    case 'filter_unavailable':
      return json(503, { error: 'filter_unavailable' });
    case 'quoted':
      await deps.repo.recordAction(me, 'post');
      return json(201, { id: result.postId, typingMs: result.typingMs, quote: true });
  }
}

/** Name and bio are seen by everyone, so a change to them goes through the filter too. */
async function saveProfile({ repo, filter }: PublishDeps, event: Event) {
  const me = userId(event);
  const b = parseBody(event);
  const handle = normalizeHandle(b?.handle);
  const displayName = typeof b?.displayName === 'string' ? b.displayName.trim() : '';
  const bio = typeof b?.bio === 'string' ? b.bio.trim() : '';
  const locale = isLang(b?.locale) ? b.locale : 'en';
  const timeZone = typeof b?.timeZone === 'string' && validTimeZone(b.timeZone) ? b.timeZone : 'Asia/Seoul';
  const problem = profileProblem({ handle, displayName, bio });
  if (problem) return json(400, { error: problem });

  const current = await repo.profile(me, me);
  const textChanged = !current || current.displayName !== displayName || current.bio !== bio || current.handle !== handle;
  if (textChanged) {
    if (!(await repo.recordWrite(me, WRITES_PER_HOUR))) return json(429, { error: 'rate_limited' });
    const allowed = await filter.moderateProfile({ name: `${displayName} (@${handle})`, bio });
    if (!allowed) return json(422, { error: 'profile_blocked' });
  }

  const saved = await repo.saveProfile(me, { handle, displayName, bio, locale, timeZone });
  if (saved === 'handle_taken') return json(409, { error: 'handle_taken' });
  return json(200, await myProfile(repo, me));
}

async function myProfile(repo: PublishDeps['repo'], me: string) {
  const profile = await repo.profile(me, me);
  return {
    ...profile,
    photoUrl: photoUrl(profile?.photoKey),
    daysToFollow: DAYS_TO_FOLLOW,
    ...(profile ? await ownFollowFields(repo, profile) : {}),
    isMe: true,
  };
}

async function putPhoto(deps: WriteDeps, event: Event) {
  const me = userId(event);
  const body = parseBody(event);
  const result = await savePhoto(deps, me, body?.jpeg, body?.source === 'album' ? 'album' : 'camera');
  switch (result.kind) {
    case 'bad_image':
      return json(400, { error: 'bad_image' });
    case 'profile_required':
      return json(409, { error: 'profile_required' });
    case 'rate_limited':
      return json(429, { error: 'rate_limited' });
    case 'refused':
      return json(422, { error: 'photo_refused', problem: result.problem });
    case 'saved':
      return json(200, await myProfile(deps.repo, me));
  }
}

async function removePhoto(deps: WriteDeps, me: string) {
  const set = await deps.repo.setPhoto(me, null);
  if (!set) return json(409, { error: 'profile_required' });
  if (set.previous) await deps.photoStore.remove(set.previous);
  return json(200, await myProfile(deps.repo, me));
}

let live: WriteDeps | undefined;
export const handler = (event: Event) =>
  writeHandler(
    (live ??= {
      repo: new AuroraRepository(),
      filter: new ClaudeContentFilter(),
      embedder: new TitanEmbedder(),
      photoChecker: new RekognitionPhotoChecker(),
      photoStore: new S3PhotoStore(),
    }),
  )(event);
