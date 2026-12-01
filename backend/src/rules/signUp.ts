/**
 * The rules a profile must meet. The app checks the same rules as the person
 * types (app/lib/core/sign_up_rules.dart); these are the ones that count.
 */

/** Lower-case letters, numbers and _, 3 to 20 of them. */
export const HANDLE = /^[a-z0-9_]{3,20}$/;
export const NAME_MAX = 30;
export const BIO_MAX = 160;

/** Why a profile cannot be saved, as the error code the app shows a message for. */
export type ProfileProblem = 'invalid_handle' | 'invalid_name' | 'bio_too_long';

/** Upper case is accepted and saved in lower case; anything else must already fit. */
export function normalizeHandle(raw: unknown): string {
  return typeof raw === 'string' ? raw.trim().toLowerCase() : '';
}

/**
 * Characters that take no space or show as blank: control and format
 * characters (zero-width spaces, direction marks) and the Hangul fillers, but
 * not the joiner that holds emoji like 👨‍👩‍👧 together.
 */
const INVISIBLE = /(?!\u200D)[\p{Cc}\p{Cf}\u115F\u1160\u3164\uFFA0\u2800]/u;
/** A letter, a number or an emoji: anything more than punctuation and symbols. */
const VISIBLE_WORD = /[\p{L}\p{N}\p{Extended_Pictographic}]/u;

/** Whether a display name can be shown: not blank, not posing as an @handle, not only symbols. */
export function nameOk(name: string): boolean {
  const length = [...name].length;
  if (length === 0 || length > NAME_MAX) return false;
  if (INVISIBLE.test(name)) return false;
  if (name.startsWith('@') || name.startsWith('＠')) return false;
  return VISIBLE_WORD.test(name);
}

export function profileProblem(p: { handle: string; displayName: string; bio: string }): ProfileProblem | undefined {
  if (!HANDLE.test(p.handle)) return 'invalid_handle';
  if (!nameOk(p.displayName)) return 'invalid_name';
  if ([...p.bio].length > BIO_MAX) return 'bio_too_long';
  return undefined;
}
