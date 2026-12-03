import type { APIGatewayProxyResultV2 } from 'aws-lambda';
import { draftOutreach, findPlaces } from '../outreach/flows.js';
import {
  GOALS,
  PERSONA_STATUSES,
  PLACE_KINDS,
  PLACE_STATUSES,
  type ChannelFacts,
  type FoundPlace,
  type OutreachStore,
  type PersonaStatus,
  type PlaceFinder,
  type PlaceKind,
  type PlaceStatus,
  type Strategist,
} from '../services/outreachPorts.js';
import { usable, type SocialTokens } from '../services/meta.js';
import { cleanPersona, cleanSender, hashtagUrl, safeUrl } from '../services/strategist.js';
import { isUuid, json, parseBody, type Event } from './http.js';

export type OutreachDeps = {
  outreach: OutreachStore;
  strategist: Strategist;
  /** The search APIs that have keys. */
  finders: () => Promise<PlaceFinder[]>;
  /** https://saenggak.app */
  site: string;
  /** Reads what a place's channel actually has (recent videos), when a key allows. */
  channelFacts?: (place: FoundPlace) => Promise<ChannelFacts | null>;
  /** Where the search keys live (the social tokens secret). */
  tokens?: { read(): Promise<SocialTokens>; patch(p: Partial<SocialTokens>): Promise<SocialTokens> };
};

const SEARCH_KEYS = ['youtubeApiKey', 'naverClientId', 'naverClientSecret'] as const;

/** Which search APIs have keys, never the keys themselves. */
export const searchKeyView = (t: SocialTokens) => ({
  youtube: usable(t.youtubeApiKey),
  naver: usable(t.naverClientId) && usable(t.naverClientSecret),
});

const text = (v: unknown, max: number) => (typeof v === 'string' ? v.trim().slice(0, max) : undefined);

/**
 * The admin's outreach pages, inside the admin function (the admins check
 * has already passed):
 *   GET  /admin/goals                       users now, the pace, when each goal was reached
 *   GET  /admin/personas?status=            active and suggested by default, or archived, or all
 *   POST /admin/personas/suggest            { count? }  Claude suggests groups, as 'suggested'
 *   POST /admin/personas                    { name, ageBand, gender, interests[], description, why, keywords[] }
 *   PUT  /admin/personas/{id}               any of those, and { status }
 *   GET  /admin/personas/{id}/places        the persona with its places, and which search APIs are on
 *   POST /admin/personas/{id}/find          Claude and every search API with a key look for places
 *   POST /admin/personas/{id}/places        { kind, name, url?, audience?, note? }  added by hand
 *   PUT  /admin/places/{id}                 { status?, draft?, note? }
 *   POST /admin/places/{id}/draft           Claude drafts the message, with the place's own link
 *   GET  /admin/outreach-sender             { sender }: who signs the drafts, or null
 *   PUT  /admin/outreach-sender             { name, role, company?, email }
 *   GET  /admin/search-keys                 { youtube, naver }: which search APIs have keys
 *   PUT  /admin/search-keys                 { youtubeApiKey?, naverClientId?, naverClientSecret? }  "" forgets one
 * Returns null for any other route.
 */
export async function outreachRoutes(deps: OutreachDeps, event: Event, me: string): Promise<APIGatewayProxyResultV2 | null> {
  const id = event.pathParameters?.id;
  const store = deps.outreach;
  switch (event.routeKey) {
    case 'GET /admin/goals':
      return json(200, { goals: GOALS, ...(await store.goals()) });

    case 'GET /admin/personas': {
      const s = event.queryStringParameters?.status;
      const statuses: PersonaStatus[] =
        s === 'all' ? PERSONA_STATUSES : PERSONA_STATUSES.includes(s as PersonaStatus) ? [s as PersonaStatus] : ['active', 'suggested'];
      return json(200, { items: await store.personas(statuses) });
    }

    case 'POST /admin/personas/suggest': {
      const n = Number(parseBody(event)?.count ?? 4);
      const count = Number.isInteger(n) ? Math.min(6, Math.max(1, n)) : 4;
      const suggested = await deps.strategist.personas(count, await store.personaNames());
      const ids = await store.addPersonas(me, suggested, 'suggested');
      return json(200, { added: ids.length });
    }

    case 'POST /admin/personas': {
      const p = cleanPersona(parseBody(event) ?? {});
      if (!p) return json(400, { error: 'bad_request' });
      const [made] = await store.addPersonas(me, [p], 'active');
      return json(201, { id: made });
    }

    case 'PUT /admin/personas/{id}': {
      const b = parseBody(event);
      if (!isUuid(id) || !b) return json(400, { error: 'bad_request' });
      if (b.status !== undefined && !PERSONA_STATUSES.includes(b.status as PersonaStatus)) {
        return json(400, { error: 'bad_request' });
      }
      // Only the fields sent change; a full form sends them all.
      const full = b.name !== undefined ? cleanPersona(b) : undefined;
      if (full === null) return json(400, { error: 'bad_request' });
      const done = await store.updatePersona(me, id, { ...(full ?? {}), status: b.status as PersonaStatus | undefined });
      return done ? json(204, null) : json(404, { error: 'not_found' });
    }

    case 'GET /admin/personas/{id}/places': {
      if (!isUuid(id)) return json(400, { error: 'bad_request' });
      const [persona, places, finders] = await Promise.all([store.persona(id), store.places(id), deps.finders()]);
      if (!persona) return json(404, { error: 'not_found' });
      return json(200, { persona, places, finders: finders.map((f) => f.source) });
    }

    case 'POST /admin/personas/{id}/find': {
      if (!isUuid(id)) return json(400, { error: 'bad_request' });
      const persona = await store.persona(id);
      if (!persona) return json(404, { error: 'not_found' });
      const report = await findPlaces({ store, strategist: deps.strategist, finders: await deps.finders() }, persona);
      return json(200, report);
    }

    case 'POST /admin/personas/{id}/places': {
      const b = parseBody(event);
      const name = text(b?.name, 100)?.replace(/^#/, '');
      const kind = b?.kind as PlaceKind;
      if (!isUuid(id) || !name || !PLACE_KINDS.includes(kind)) return json(400, { error: 'bad_request' });
      const added = await store.addPlaces(id, [
        {
          kind,
          name,
          url: kind === 'hashtag' && !b?.url ? hashtagUrl(name) : safeUrl(b?.url),
          audience: text(b?.audience, 60) ?? '',
          audienceSize: null,
          note: text(b?.note, 300) ?? '',
          source: 'admin',
          verified: true,
        },
      ]);
      return added > 0 ? json(201, null) : json(409, { error: 'taken' });
    }

    case 'PUT /admin/places/{id}': {
      const b = parseBody(event);
      if (!isUuid(id) || !b) return json(400, { error: 'bad_request' });
      if (b.status !== undefined && !PLACE_STATUSES.includes(b.status as PlaceStatus)) return json(400, { error: 'bad_request' });
      const done = await store.updatePlace(me, id, {
        status: b.status as PlaceStatus | undefined,
        draft: text(b.draft, 2000),
        note: text(b.note, 300),
      });
      return done ? json(204, null) : json(404, { error: 'not_found' });
    }

    case 'POST /admin/places/{id}/draft': {
      if (!isUuid(id)) return json(400, { error: 'bad_request' });
      const out = await draftOutreach({ store, strategist: deps.strategist, site: deps.site, channelFacts: deps.channelFacts }, id);
      return out ? json(200, out) : json(404, { error: 'not_found' });
    }

    case 'GET /admin/outreach-sender':
      return json(200, { sender: await store.sender() });

    case 'PUT /admin/outreach-sender': {
      const sender = cleanSender(parseBody(event) ?? {});
      if (!sender) return json(400, { error: 'bad_request' });
      await store.saveSender(me, sender);
      return json(200, { sender });
    }

    case 'GET /admin/search-keys': {
      if (!deps.tokens) return json(503, { error: 'unavailable' });
      return json(200, searchKeyView(await deps.tokens.read()));
    }

    case 'PUT /admin/search-keys': {
      const b = parseBody(event);
      if (!deps.tokens || !b) return json(deps.tokens ? 400 : 503, { error: deps.tokens ? 'bad_request' : 'unavailable' });
      const patch: Partial<SocialTokens> = {};
      for (const k of SEARCH_KEYS) {
        const v = b[k];
        if (v === undefined) continue;
        if (typeof v !== 'string' || v.length > 200 || /\s/.test(v.trim())) return json(400, { error: 'bad_request' });
        patch[k] = v.trim() || undefined;
      }
      if (Object.keys(patch).length === 0) return json(400, { error: 'bad_request' });
      return json(200, searchKeyView(await deps.tokens.patch(patch)));
    }
  }
  return null;
}
