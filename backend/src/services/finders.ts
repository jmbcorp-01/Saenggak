import type { SocialTokens } from './meta.js';
import { usable } from './meta.js';
import type { ChannelFacts, FoundPlace, PlaceFinder } from './outreachPorts.js';

/**
 * Search APIs that find real places, with real numbers, for a persona's
 * keywords. Each one is used only when its key is in the social tokens
 * secret; without keys, Claude's suggestions are all there is.
 */

type Fetch = typeof fetch;

async function getJson(fetchFn: Fetch, url: string, headers: Record<string, string> = {}) {
  const res = await fetchFn(url, { headers, signal: AbortSignal.timeout(8_000) });
  const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok) {
    const err = body.error as { message?: string } | string | undefined;
    const msg = typeof err === 'string' ? err : (err?.message ?? (body.errorMessage as string | undefined));
    throw new Error(`${res.status} ${msg ?? 'search failed'}`);
  }
  return body;
}

/** 12만, 3.4천, 870: how a Korean admin reads a count at a glance. */
export function koreanCount(n: number): string {
  if (n >= 100_000_000) return `${(n / 100_000_000).toFixed(1).replace(/\.0$/, '')}억`;
  if (n >= 10_000) return `${(n / 10_000).toFixed(n >= 100_000 ? 0 : 1).replace(/\.0$/, '')}만`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(1).replace(/\.0$/, '')}천`;
  return String(n);
}

/** Korean YouTube channels for a keyword, with subscriber counts. 101 quota units a search. */
export class YouTubeFinder implements PlaceFinder {
  source = 'youtube' as const;
  constructor(
    private readonly key: string,
    private readonly fetchFn: Fetch = fetch,
  ) {}

  async find(keyword: string): Promise<FoundPlace[]> {
    const search = new URLSearchParams({
      part: 'snippet',
      type: 'channel',
      q: keyword,
      regionCode: 'KR',
      relevanceLanguage: 'ko',
      maxResults: '8',
      key: this.key,
    });
    const found = await getJson(this.fetchFn, `https://www.googleapis.com/youtube/v3/search?${search}`);
    const ids = ((found.items as { id?: { channelId?: string } }[] | undefined) ?? [])
      .map((i) => i.id?.channelId)
      .filter((id): id is string => typeof id === 'string');
    if (ids.length === 0) return [];
    const details = await getJson(
      this.fetchFn,
      `https://www.googleapis.com/youtube/v3/channels?${new URLSearchParams({ part: 'snippet,statistics', id: ids.join(','), key: this.key })}`,
    );
    type Channel = {
      id: string;
      snippet?: { title?: string; customUrl?: string; description?: string };
      statistics?: { subscriberCount?: string; hiddenSubscriberCount?: boolean; videoCount?: string };
    };
    return ((details.items as Channel[] | undefined) ?? []).flatMap((c): FoundPlace[] => {
      const name = c.snippet?.title?.trim();
      if (!name) return [];
      const subs = c.statistics?.hiddenSubscriberCount ? null : Number(c.statistics?.subscriberCount ?? NaN);
      const size = subs !== null && Number.isFinite(subs) ? subs : null;
      const handle = c.snippet?.customUrl;
      return [
        {
          kind: 'youtube',
          name: name.slice(0, 100),
          url: handle ? `https://www.youtube.com/${handle.startsWith('@') ? handle : `@${handle}`}` : `https://www.youtube.com/channel/${c.id}`,
          audience: size === null ? '' : `구독자 ${koreanCount(size)}명`,
          audienceSize: size,
          note: `"${keyword}" 검색 · 영상 ${c.statistics?.videoCount ?? '?'}개`,
          source: 'youtube',
          verified: true,
        },
      ];
    });
  }
}

/** Which channel a YouTube url points at, as a channels API filter. */
export function youtubeChannelFilter(url: string): Record<string, string> | null {
  let u: URL;
  try {
    u = new URL(url);
  } catch {
    return null;
  }
  if (!/(^|\.)youtube\.com$/.test(u.hostname)) return null;
  const [first, second] = u.pathname.split('/').filter(Boolean);
  if (first?.startsWith('@')) return { forHandle: decodeURIComponent(first) };
  if (first === 'channel' && second) return { id: second };
  return null;
}

/**
 * What a YouTube channel is about and its newest video titles, so an outreach
 * draft can name something real. 2 quota units.
 */
export async function youtubeChannelFacts(key: string, url: string, fetchFn: Fetch = fetch): Promise<ChannelFacts | null> {
  const filter = youtubeChannelFilter(url);
  if (!filter) return null;
  const ch = await getJson(
    fetchFn,
    `https://www.googleapis.com/youtube/v3/channels?${new URLSearchParams({ part: 'snippet,contentDetails', ...filter, key })}`,
  );
  type Channel = {
    snippet?: { title?: string; description?: string };
    contentDetails?: { relatedPlaylists?: { uploads?: string } };
  };
  const c = ((ch.items as Channel[] | undefined) ?? [])[0];
  if (!c?.snippet?.title) return null;
  const uploads = c.contentDetails?.relatedPlaylists?.uploads;
  let recentVideos: string[] = [];
  if (uploads) {
    const list = await getJson(
      fetchFn,
      `https://www.googleapis.com/youtube/v3/playlistItems?${new URLSearchParams({ part: 'snippet', playlistId: uploads, maxResults: '5', key })}`,
    );
    recentVideos = ((list.items as { snippet?: { title?: string } }[] | undefined) ?? [])
      .map((i) => i.snippet?.title?.trim() ?? '')
      .filter((t) => t && t !== 'Private video' && t !== 'Deleted video')
      .map((t) => t.slice(0, 100));
  }
  return {
    title: c.snippet.title.trim().slice(0, 100),
    description: (c.snippet.description ?? '').trim().slice(0, 500),
    recentVideos,
  };
}

const stripTags = (s: string) => s.replace(/<[^>]+>/g, '').replace(/&quot;/g, '"').replace(/&amp;/g, '&').trim();

/**
 * Naver cafes where a keyword is talked about: the cafe search API returns
 * articles, so cafes are ranked by how many of the top 100 articles they hold.
 * Uses NAVER API HUB (Naver Cloud Platform): Naver Developers stopped issuing
 * search API keys on 2026-07-31.
 */
export const NAVER_API_HUB = 'https://naverapihub.apigw.ntruss.com';

export class NaverCafeFinder implements PlaceFinder {
  source = 'naver' as const;
  constructor(
    private readonly clientId: string,
    private readonly clientSecret: string,
    private readonly fetchFn: Fetch = fetch,
  ) {}

  async find(keyword: string): Promise<FoundPlace[]> {
    const q = new URLSearchParams({ query: keyword, display: '100', sort: 'sim' });
    const out = await getJson(this.fetchFn, `${NAVER_API_HUB}/search/v1/cafearticle?${q}`, {
      'X-NCP-APIGW-API-KEY-ID': this.clientId,
      'X-NCP-APIGW-API-KEY': this.clientSecret,
    });
    const counts = new Map<string, { name: string; url: string; n: number }>();
    for (const item of (out.items as { cafename?: string; cafeurl?: string }[] | undefined) ?? []) {
      const url = item.cafeurl?.trim();
      const name = item.cafename ? stripTags(item.cafename) : '';
      if (!url || !name || !/^https?:\/\/cafe\.naver\.com\//.test(url)) continue;
      const entry = counts.get(url) ?? { name, url, n: 0 };
      entry.n++;
      counts.set(url, entry);
    }
    return [...counts.values()]
      .filter((c) => c.n >= 2)
      .sort((a, b) => b.n - a.n)
      .slice(0, 8)
      .map((c) => ({
        kind: 'cafe' as const,
        name: c.name.slice(0, 100),
        url: c.url,
        audience: `"${keyword}" 글 ${c.n}개 (검색 상위 100개 중)`,
        audienceSize: c.n,
        note: '카페 규칙과 홍보 게시판을 먼저 확인하세요.',
        source: 'naver' as const,
        verified: true,
      }));
  }
}

export function findersFrom(tokens: SocialTokens, fetchFn: Fetch = fetch): PlaceFinder[] {
  const list: PlaceFinder[] = [];
  if (usable(tokens.youtubeApiKey)) list.push(new YouTubeFinder(tokens.youtubeApiKey, fetchFn));
  if (usable(tokens.naverClientId) && usable(tokens.naverClientSecret)) {
    list.push(new NaverCafeFinder(tokens.naverClientId, tokens.naverClientSecret, fetchFn));
  }
  return list;
}

/** Reads a place's channel facts with whatever keys there are; null when it cannot. */
export function channelFactsFrom(tokens: SocialTokens, fetchFn: Fetch = fetch): (place: FoundPlace) => Promise<ChannelFacts | null> {
  return async (place) => {
    if (place.kind === 'youtube' && usable(tokens.youtubeApiKey)) {
      return youtubeChannelFacts(tokens.youtubeApiKey, place.url, fetchFn);
    }
    return null;
  };
}
