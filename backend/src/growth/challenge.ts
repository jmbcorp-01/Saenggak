/** "31일 한 줄 쓰기": the January 2027 writing challenge behind /challenge. */
export const CHALLENGE = {
  title: '31일 한 줄 쓰기',
  from: '2027-01-01',
  to: '2027-01-31',
  /** Counts visits that came without a channel's own code (migration 016). */
  code: 'ny31-web',
} as const;

/** Which day of the challenge a Korean calendar day is, from 1; 0 before it starts and null once it is over. */
export function challengeDay(day: string): number | null {
  if (day < CHALLENGE.from) return 0;
  if (day > CHALLENGE.to) return null;
  return Number(day.slice(8));
}
