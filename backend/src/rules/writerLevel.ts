/**
 * Writer levels, shown on the avatar. A level needs both enough writing days
 * and enough published posts, so writing many posts on one day, or writing
 * one post a day for a long time, does not climb on its own.
 */

export interface LevelStep {
  level: number;
  days: number;
  posts: number;
}

/** 1 씨앗, 2 새싹, 3 줄기, 4 나무 (seal), 5 숲 (double seal). The app has the same table. */
export const LEVEL_STEPS: readonly LevelStep[] = [
  { level: 1, days: 0, posts: 0 },
  { level: 2, days: 7, posts: 10 },
  { level: 3, days: 30, posts: 40 },
  { level: 4, days: 100, posts: 150 },
  { level: 5, days: 365, posts: 500 },
];

export function writerLevel(writingDays: number, posts: number): number {
  let level = 1;
  for (const s of LEVEL_STEPS) if (writingDays >= s.days && posts >= s.posts) level = s.level;
  return level;
}
