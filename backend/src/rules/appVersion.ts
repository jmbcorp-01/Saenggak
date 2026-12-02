/**
 * Which app versions are current. An admin sets them on the console; the app
 * reads them at start:
 *   below `latest`   the feed shows a "new version" card (once per version)
 *   below `required` the app shows only an update screen
 * Empty means "no rule". iOS and Android are set apart, since their stores
 * release on different days.
 */
export type StoreVersions = { latest: string; required: string };
export type AppVersions = { ios: StoreVersions; android: StoreVersions };

export const NO_RULE: AppVersions = { ios: { latest: '', required: '' }, android: { latest: '', required: '' } };

const VERSION = /^\d{1,4}(\.\d{1,4}){0,2}$/;

/** "1.0.4" and the like: up to three numbers. Empty is allowed and means no rule. */
export const isVersion = (v: unknown): v is string => typeof v === 'string' && (v === '' || VERSION.test(v));

/** Negative when a is older than b, by number, so 1.0.10 is newer than 1.0.9. */
export function compareVersions(a: string, b: string): number {
  const pa = a.split('.').map(Number);
  const pb = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    const d = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (d !== 0) return d;
  }
  return 0;
}

function store(raw: unknown): StoreVersions | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const latest = typeof r.latest === 'string' ? r.latest.trim() : '';
  const required = typeof r.required === 'string' ? r.required.trim() : '';
  if (!isVersion(latest) || !isVersion(required)) return null;
  // A required version above the latest would ask for one that is not out.
  if (latest && required && compareVersions(required, latest) > 0) return null;
  return { latest, required };
}

/** The settings from a request or the database, or null when any part is wrong. */
export function cleanAppVersions(raw: unknown): AppVersions | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const ios = store(r.ios);
  const android = store(r.android);
  return ios && android ? { ios, android } : null;
}
