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

export function profileProblem(p: { handle: string; displayName: string; bio: string }): ProfileProblem | undefined {
  if (!HANDLE.test(p.handle)) return 'invalid_handle';
  const nameLength = [...p.displayName].length;
  if (nameLength === 0 || nameLength > NAME_MAX) return 'invalid_name';
  if ([...p.bio].length > BIO_MAX) return 'bio_too_long';
  return undefined;
}
