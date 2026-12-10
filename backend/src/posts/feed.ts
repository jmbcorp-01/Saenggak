import type { FeedPost, QuotedPost, Repository, Translator } from '../services/ports.js';

export const SUPPORTED_LANGS = ['ko', 'en'] as const;
export type Lang = (typeof SUPPORTED_LANGS)[number];

export function isLang(v: unknown): v is Lang {
  return typeof v === 'string' && (SUPPORTED_LANGS as readonly string[]).includes(v);
}

export interface TranslatedPost extends FeedPost {
  /** Present when the post was written in another language than the viewer's. */
  translation: { lang: Lang; body: string } | null;
}

/** The posts a page shows: each post, and the post each 퍼가기 line carries. */
function pieces(posts: FeedPost[]): { id: string; lang: string; body: string }[] {
  const out: { id: string; lang: string; body: string }[] = [];
  for (const p of posts) {
    out.push(p);
    if (p.quoteOf) out.push(p.quoteOf);
  }
  return out;
}

/**
 * Adds a translation to every post written in another language. Translations
 * are cached per post and language, so each post is translated once. Cached
 * ones are read for the whole page in one query, since every query is a round
 * trip to the database. A failed translation leaves the original text alone
 * instead of failing the feed.
 */
export async function translateFeed(
  deps: { repo: Repository; translator: Translator },
  posts: FeedPost[],
  viewerLang: Lang,
): Promise<TranslatedPost[]> {
  const foreign = [...new Set(pieces(posts).filter((p) => p.lang !== viewerLang).map((p) => p.id))];
  let cached = new Map<string, string>();
  if (foreign.length > 0) {
    try {
      cached = await deps.repo.cachedTranslations(foreign, viewerLang);
    } catch {
      // Translate afresh below; saving again is harmless.
    }
  }
  const translate = async (post: { id: string; lang: string; body: string }) => {
    if (post.lang === viewerLang) return null;
    try {
      let body = cached.get(post.id) ?? null;
      if (body === null) {
        body = await deps.translator.translate(post.body, post.lang, viewerLang);
        cached.set(post.id, body);
        await deps.repo.saveTranslation(post.id, viewerLang, body);
      }
      return { lang: viewerLang, body };
    } catch {
      return null;
    }
  };
  return Promise.all(
    posts.map(async (post): Promise<TranslatedPost> => {
      const translation = await translate(post);
      if (!post.quoteOf) return { ...post, translation };
      const quoted: QuotedPost = { ...post.quoteOf, translation: await translate(post.quoteOf) };
      return { ...post, translation, quoteOf: quoted };
    }),
  );
}

/**
 * Keeps a post from showing twice on a page (QUOTES.md): a 퍼가기 line whose
 * post is already on the page is left out, since that post shows who quoted
 * it, and of several lines on the same post only the first stays.
 */
export function foldQuotes<T extends { id: string; quoteOf?: { id: string } | null }>(posts: T[]): T[] {
  const onPage = new Set(posts.map((p) => p.id));
  const seen = new Set<string>();
  return posts.filter((p) => {
    const original = p.quoteOf?.id;
    if (!original) return true;
    if (onPage.has(original) || seen.has(original)) return false;
    seen.add(original);
    return true;
  });
}

/**
 * Keeps one writer from filling a page: past [perAuthor] posts, a writer's
 * further posts move to the end of the page, in order.
 */
export function spreadAuthors<T extends { authorId: string }>(posts: T[], perAuthor = 2): T[] {
  const seen = new Map<string, number>();
  const first: T[] = [];
  const later: T[] = [];
  for (const p of posts) {
    const n = (seen.get(p.authorId) ?? 0) + 1;
    seen.set(p.authorId, n);
    (n <= perAuthor ? first : later).push(p);
  }
  return [...first, ...later];
}
