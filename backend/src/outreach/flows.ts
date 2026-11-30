import { newLinkCode } from '../growth/codes.js';
import {
  channelOf,
  type FoundPlace,
  type OutreachStore,
  type Persona,
  type PlaceFinder,
  type PlaceSource,
  type Strategist,
} from '../services/outreachPorts.js';

/** Keywords searched per run: each YouTube search costs 101 of 10,000 daily units. */
export const KEYWORDS_PER_RUN = 3;

export interface FindReport {
  added: number;
  /** How many each source found, before duplicates were dropped. */
  found: Partial<Record<PlaceSource, number>>;
  /** Sources that failed this time. */
  failed: PlaceSource[];
}

/**
 * Finds where a persona gathers: Claude's suggestions, plus every search API
 * that has a key, for the persona's first few keywords. A source that fails
 * is reported and the rest still count.
 */
export async function findPlaces(
  deps: { store: OutreachStore; strategist: Strategist; finders: PlaceFinder[] },
  persona: Persona,
): Promise<FindReport> {
  const keywords = persona.keywords.slice(0, KEYWORDS_PER_RUN);
  const jobs: { source: PlaceSource; run: Promise<FoundPlace[]> }[] = [
    { source: 'claude', run: deps.strategist.places(persona) },
    ...deps.finders.flatMap((f) => keywords.map((k) => ({ source: f.source, run: f.find(k) }))),
  ];
  const settled = await Promise.allSettled(jobs.map((j) => j.run));
  const found: FindReport['found'] = {};
  const failed = new Set<PlaceSource>();
  const places: FoundPlace[] = [];
  settled.forEach((r, k) => {
    const source = jobs[k]!.source;
    if (r.status === 'rejected') {
      console.error('place search failed', source, r.reason);
      failed.add(source);
      return;
    }
    found[source] = (found[source] ?? 0) + r.value.length;
    places.push(...r.value);
  });
  // Search results with real numbers go first, so they win a name clash.
  places.sort((a, b) => Number(b.verified) - Number(a.verified));
  const added = await deps.store.addPlaces(persona.id, places);
  return { added, found, failed: [...failed] };
}

export const LINK_MARK = '{link}';

/** Puts the invite link where Claude marked it, or at the end. */
export function withLink(message: string, link: string): string {
  if (message.includes(LINK_MARK)) return message.split(LINK_MARK).join(link);
  return `${message.trimEnd()}\n\n${link}`;
}

/**
 * Drafts the message for one place, with the place's own invite link so
 * sign-ups from it are counted. The admin edits, copies and sends it by hand.
 */
export async function draftOutreach(
  deps: { store: OutreachStore; strategist: Strategist; site: string },
  placeId: string,
): Promise<{ draft: string; link: string } | null> {
  const place = await deps.store.place(placeId);
  if (!place) return null;
  const persona = await deps.store.persona(place.personaId);
  if (!persona) return null;
  const message = await deps.strategist.outreach(persona, place);
  const code = place.linkCode ?? newLinkCode('o');
  const link = `${deps.site}/i/${code}`;
  const draft = withLink(message, link);
  const saved = await deps.store.saveDraft(place.id, draft, code, `${persona.name} · ${place.name}`, channelOf(place.kind));
  return { draft, link: `${deps.site}/i/${saved}` };
}
