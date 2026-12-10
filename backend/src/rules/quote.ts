/**
 * 퍼가기 (quote) rules: one typed line on someone else's post. See QUOTES.md
 * at the repository root for the whole policy. Kept identical to
 * app/lib/core/quote_rules.dart.
 */
import { weightedLength } from './weightedLength.js';

/** 5 to 80 Korean characters, or 10 to 160 Latin ones (weighted units). */
export const QUOTE_MIN_UNITS = 10;
export const QUOTE_MAX_UNITS = 160;

/** The line as kept: one line, inner runs of spaces cut to one. */
export function tidyQuote(text: string): string {
  return text.replace(/[\r\n\t　 ]+/g, ' ').trim();
}

export type QuoteVerdict = 'ok' | 'too_short' | 'too_long' | 'copied';

/** Letters and digits only, lowercased, for the copy check. */
function bare(text: string): string {
  return text.toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
}

/** Checks a tidied line against the post it quotes. A line copied out of that post is refused. */
export function checkQuote(line: string, original: string): QuoteVerdict {
  const units = weightedLength(line);
  if (units < QUOTE_MIN_UNITS) return 'too_short';
  if (units > QUOTE_MAX_UNITS) return 'too_long';
  const b = bare(line);
  // Only marks: nothing was said.
  if (b.length === 0) return 'too_short';
  if (bare(original).includes(b)) return 'copied';
  return 'ok';
}

// ---- How quotes lift a post in 추천 ----

/** A quote's pull halves every this many hours. */
export const QUOTE_HALF_LIFE_HOURS = 24;
/** Earlier quotes by the same person of the same writer, within this window, weaken the next one. */
export const QUOTE_REPEAT_WINDOW_DAYS = 7;
/** Each earlier quote in the window halves the next one. */
export const QUOTE_REPEAT_FACTOR = 0.5;
/** Quotes between two people who follow each other count half. */
export const QUOTE_MUTUAL_FACTOR = 0.5;
/** w in 1 + w x ln(1 + sum of weights). */
export const QUOTE_LIFT_WEIGHT = 1;

export interface QuoteFacts {
  hoursAgo: number;
  /** Quotes the same person made of the same writer in the window before this one. */
  earlierFromSamePerson: number;
  /** The quoter and the writer follow each other. */
  mutual: boolean;
}

export function quoteWeight(f: QuoteFacts): number {
  return (
    Math.pow(0.5, Math.max(0, f.hoursAgo) / QUOTE_HALF_LIFE_HOURS) *
    Math.pow(QUOTE_REPEAT_FACTOR, Math.max(0, f.earlierFromSamePerson)) *
    (f.mutual ? QUOTE_MUTUAL_FACTOR : 1)
  );
}

/** The factor a post's 추천 score is multiplied by. Log scale, so many quotes add little more. */
export function quoteLift(quotes: QuoteFacts[]): number {
  const sum = quotes.reduce((n, q) => n + quoteWeight(q), 0);
  return 1 + QUOTE_LIFT_WEIGHT * Math.log(1 + sum);
}
