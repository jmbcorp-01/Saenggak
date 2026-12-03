import { newLinkCode } from '../growth/codes.js';
import {
  channelOf,
  type ChannelFacts,
  type FoundPlace,
  type OutreachStore,
  type OutreachText,
  type Persona,
  type PlaceFinder,
  type PlaceKind,
  type PlaceSource,
  type Sender,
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

/** Kinds whose message goes to a person's inbox, so it is signed in full and says how to opt out. */
const DIRECT = new Set<PlaceKind>(['youtube', 'instagram', 'tiktok', 'media']);

/** Where we found the address, said plainly at the end of a direct message. */
function optOutLine(kind: PlaceKind): string {
  const where =
    kind === 'youtube' ? '채널 정보에 공개된 비즈니스 연락처로' : kind === 'media' ? '공개된 제보 연락처로' : '프로필에 공개된 비즈니스 연락처로';
  return `${where} 한 번만 보내드렸습니다. 원하지 않으시면 "수신 거부"라고만 회신해 주세요. 다시 연락드리지 않겠습니다.`;
}

/**
 * The whole draft: title, Claude's body with the link, then the signature and
 * opt-out line the code adds, so they are always exact.
 */
export function composeDraft(kind: PlaceKind, text: OutreachText, link: string, sender: Sender | null): string {
  const parts: string[] = [];
  if (text.subject) parts.push(`제목: ${text.subject}`);
  parts.push(withLink(text.message.trim(), link));
  if (DIRECT.has(kind)) {
    parts.push(
      sender
        ? `${sender.name} 드림\n${sender.role} · ${sender.company} (생각 Saenggak)\n${sender.email} · saenggak.app`
        : `생각(Saenggak) 팀 드림\nJMB Corporation · saenggak.app`,
    );
    parts.push(optOutLine(kind));
  } else if (kind !== 'hashtag' && sender) {
    parts.push(`생각을 만든 ${sender.company} ${sender.name} 드림`);
  }
  return parts.join('\n\n');
}

/**
 * Drafts the message for one place, with the place's own invite link so
 * sign-ups from it are counted. The admin edits, copies and sends it by hand.
 * When the channel can be read (a YouTube key is set), its recent videos go
 * to Claude so the message can name one; a failed read just leaves them out.
 */
export async function draftOutreach(
  deps: {
    store: OutreachStore;
    strategist: Strategist;
    site: string;
    channelFacts?: (place: FoundPlace) => Promise<ChannelFacts | null>;
  },
  placeId: string,
): Promise<{ draft: string; link: string } | null> {
  const place = await deps.store.place(placeId);
  if (!place) return null;
  const persona = await deps.store.persona(place.personaId);
  if (!persona) return null;
  const [sender, facts] = await Promise.all([
    deps.store.sender(),
    deps.channelFacts ? deps.channelFacts(place).catch(() => null) : Promise.resolve(null),
  ]);
  const text = await deps.strategist.outreach(persona, place, { facts, sender });
  const code = place.linkCode ?? newLinkCode('o');
  const link = `${deps.site}/i/${code}`;
  const draft = composeDraft(place.kind, text, link, sender);
  const saved = await deps.store.saveDraft(place.id, draft, code, `${persona.name} · ${place.name}`, channelOf(place.kind));
  return { draft, link: `${deps.site}/i/${saved}` };
}
