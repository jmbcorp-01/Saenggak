import '../l10n/l10n.dart';

/// One step of the writer levels shown on the avatar. A level needs both the
/// writing days and the published posts; the server has the same table
/// (backend/src/rules/writerLevel.ts) and sends each writer's level.
class LevelStep {
  const LevelStep(this.level, this.days, this.posts, this.name);

  final int level;
  final int days;
  final int posts;

  /// Korean source text; translate with [t].
  final String name;
}

const levelSteps = <LevelStep>[
  LevelStep(1, 0, 0, '씨앗'),
  LevelStep(2, 7, 10, '새싹'),
  LevelStep(3, 30, 40, '줄기'),
  LevelStep(4, 100, 150, '나무'),
  LevelStep(5, 365, 500, '숲'),
];

/// From this level the avatar carries the seal; at the top one it is doubled.
const sealLevel = 4;
const maxLevel = 5;

int writerLevel(int writingDays, int posts) {
  var level = 1;
  for (final s in levelSteps) {
    if (writingDays >= s.days && posts >= s.posts) level = s.level;
  }
  return level;
}

LevelStep levelStep(int level) => levelSteps[(level.clamp(1, maxLevel)) - 1];

String levelName(int level) => t(levelStep(level).name);

/// What the avatar's ring says about the writer's last post, from the
/// reader's own day and week.
enum RecentWriting { today, thisWeek, none }

RecentWriting recentWriting(DateTime? lastPostAt, DateTime now) {
  if (lastPostAt == null) return RecentWriting.none;
  final last = lastPostAt.toLocal();
  final local = now.toLocal();
  final today = DateTime(local.year, local.month, local.day);
  if (!last.isBefore(today)) return RecentWriting.today;
  if (!last.isBefore(today.subtract(const Duration(days: 6)))) return RecentWriting.thisWeek;
  return RecentWriting.none;
}

/// "오늘 글을 썼어요" and the like, or null when the ring is off.
String? recentWritingText(RecentWriting r) => switch (r) {
  RecentWriting.today => t('오늘 글을 썼어요'),
  RecentWriting.thisWeek => t('이번 주에 썼어요'),
  RecentWriting.none => null,
};

/// What is left before the next level, as "나무까지 36일 · 38편 남았어요",
/// or null at the top level.
String? nextLevelText(int writingDays, int posts) {
  final level = writerLevel(writingDays, posts);
  if (level >= maxLevel) return null;
  final next = levelStep(level + 1);
  final days = (next.days - writingDays).clamp(0, 1 << 30);
  final left = (next.posts - posts).clamp(0, 1 << 30);
  final name = t(next.name);
  if (days > 0 && left > 0) return t('{0}까지 {1}일 · {2}편 남았어요', [name, days, left]);
  // The count goes first so English can pick "1 more post" or "2 more posts".
  if (days > 0) return t('{1}까지 {0}일 남았어요', [days, name]);
  return t('{1}까지 {0}편 남았어요', [left, name]);
}
