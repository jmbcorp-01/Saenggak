import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/profile.dart';
import '../models/writer_level.dart';
import '../theme/tokens.dart';
import 'avatar.dart';

/// The level row on a profile, under the follow card. It is the only way into
/// the level guide: tapping an avatar or a name always opens the profile.
class LevelRow extends StatelessWidget {
  const LevelRow({super.key, required this.profile, required this.onTap});

  final Profile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final level = profile.level ?? writerLevel(profile.writingDays, profile.postCount);
    final recent = recentWritingText(recentWriting(profile.lastPostAt, DateTime.now()));
    // On one's own profile below the top: "내 단계: 씨앗 → 새싹" with the
    // same red segments as the guide, so it never reads as the follow card.
    final next = profile.isMe && level < maxLevel ? levelStep(level + 1) : null;
    final title = next != null
        ? t('내 단계: {0} → {1}', [levelName(level), t(next.name)])
        : recent == null
        ? levelName(level)
        : '${levelName(level)} · $recent';
    final detail = next != null
        ? [
            t('쓴 날 {0}/{1}', [profile.writingDays.clamp(0, next.days), next.days]),
            t('쓴 글 {0}/{1}', [profile.postCount.clamp(0, next.posts), next.posts]),
            ?recent,
          ].join(' · ')
        : profile.isMe
        ? t('가장 높은 단계예요')
        : levelDescription(level);
    // The bar follows whichever of the two is further from done.
    final ratio = next == null
        ? 0.0
        : math.min(
            next.days == 0 ? 1.0 : profile.writingDays / next.days,
            next.posts == 0 ? 1.0 : profile.postCount / next.posts,
          ).clamp(0.0, 1.0);
    return Semantics(
      button: true,
      label: '${t('단계')}: $title. $detail',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('level-row'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Ink(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                border: Border.all(color: SgColors.outline),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Avatar(seed: profile.id, level: level, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(fontSize: 14, fontWeight: next != null ? FontWeight.w700 : FontWeight.w500),
                        ),
                        if (next != null) ...[
                          const SizedBox(height: 8),
                          LevelSegments(key: const Key('level-bar'), filled: (ratio * 10).floor()),
                          const SizedBox(height: 6),
                        ] else
                          const SizedBox(height: 2),
                        Text(detail, style: SgText.small),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: SgColors.muted, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "100일 동안 150편 넘게 쓴 사람이에요" for someone else's level.
String levelDescription(int level) {
  if (level <= 1) return t('이제 막 쓰기 시작했어요');
  final s = levelStep(level);
  return t('{0}일 동안 {1}편 넘게 쓴 사람이에요', [s.days, s.posts]);
}

/// The level guide: every level, the seal and the ring. On the reader's own
/// profile it also shows what is left before the next level.
Future<void> showLevelGuide(BuildContext context, Profile profile) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
        child: LevelGuide(profile: profile),
      ),
    ),
  ),
);

class LevelGuide extends StatelessWidget {
  const LevelGuide({super.key, required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final level = profile.level ?? writerLevel(profile.writingDays, profile.postCount);
    final next = level < maxLevel ? levelStep(level + 1) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Avatar(
              seed: profile.id,
              photoUrl: profile.photoUrl,
              level: level,
              lastPostAt: profile.lastPostAt,
              size: 64,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile.isMe ? t('지금 단계') : t('{0}님의 단계', [profile.displayName]), style: SgText.small),
                  Text(levelName(level), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
        if (profile.isMe && next != null) ...[
          const SizedBox(height: 16),
          Text(
            next.level >= sealLevel && level < sealLevel
                ? t('{0}까지 두 가지를 채우면 도장을 받아요', [t(next.name)])
                : t('{0}까지 두 가지를 모두 채워야 해요', [t(next.name)]),
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 10),
          LevelProgress(label: t('쓴 날'), done: profile.writingDays, total: next.days),
          const SizedBox(height: 10),
          LevelProgress(label: t('쓴 글'), done: profile.postCount, total: next.posts),
        ],
        const SizedBox(height: 18),
        Text(t('단계'), style: SgText.small.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        for (final s in levelSteps)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Avatar(seed: profile.id, level: s.level, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t(s.name), style: const TextStyle(fontSize: 14)),
                      Text(_stepText(s), style: SgText.small),
                    ],
                  ),
                ),
                if (s.level < level) Icon(Icons.check, size: 18, color: SgColors.accent),
                if (s.level == level)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(
                      border: Border.all(color: SgColors.accent),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      t('지금'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SgColors.accentText),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Text(t('테두리'), style: SgText.small.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        Text(
          t('글을 쓴 기록으로 보여요. 오늘 글을 쓰면 진한 테두리, 이번 주에 썼으면 옅은 점선이에요. 앱을 연 시간은 보이지 않아요.'),
          style: SgText.small.copyWith(height: 1.55),
        ),
        const SizedBox(height: 10),
        Text(
          t('단계는 글을 쓴 날과 쓴 글 수를 둘 다 채워야 올라가요. 하루에 몰아 쓰는 것만으로는 올라가지 않아요.'),
          style: SgText.small.copyWith(height: 1.55),
        ),
      ],
    );
  }

  String _stepText(LevelStep s) {
    if (s.level == 1) return t('처음 쓴 날');
    final base = t('{0}일 · {1}편', [s.days, s.posts]);
    if (s.level == sealLevel) return '$base · ${t('도장')}';
    if (s.level == maxLevel) return '$base · ${t('두 겹 도장')}';
    return base;
  }
}

/// "쓴 날  64 / 100" with ten segments.
class LevelProgress extends StatelessWidget {
  const LevelProgress({super.key, required this.label, required this.done, required this.total});

  final String label;
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final shown = done.clamp(0, total);
    final on = total == 0 ? 10 : (shown * 10 / total).floor();
    return Semantics(
      label: t('{0} {1} / {2}', [label, shown, total]),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: const TextStyle(fontSize: 13.5)),
                Text('$shown / $total', style: SgText.mono.copyWith(fontSize: 13)),
              ],
            ),
            const SizedBox(height: 6),
            LevelSegments(filled: on),
          ],
        ),
      ),
    );
  }
}

/// Ten red segments: the level's own bar, used nowhere else.
class LevelSegments extends StatelessWidget {
  const LevelSegments({super.key, required this.filled});

  final int filled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < 10; i++)
        Expanded(
          child: Container(
            height: 6,
            margin: EdgeInsets.only(right: i == 9 ? 0 : 4),
            decoration: BoxDecoration(
              color: i < filled ? SgColors.accent : SgColors.line,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
    ],
  );
}

/// Shown over the result screen when a post raised the writer level.
Future<void> showLevelUp(
  BuildContext context, {
  required String seed,
  required int level,
  required int writingDays,
  required int posts,
  required VoidCallback onGuide,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: .6, end: 1),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Opacity(
              opacity: v.clamp(0, 1).toDouble(),
              child: Transform.scale(scale: v, child: child),
            ),
            child: Avatar(seed: seed, level: level, lastPostAt: DateTime.now(), size: 120),
          ),
          const SizedBox(height: 22),
          Text(
            level >= sealLevel ? t('도장을 받았어요') : t('새 획이 생겼어요'),
            style: TextStyle(fontSize: 13, color: SgColors.accentText, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 6),
          Text(
            switch (level) {
              2 => t('새싹이 되었어요'),
              3 => t('줄기가 되었어요'),
              4 => t('나무가 되었어요'),
              _ => t('숲이 되었어요'),
            },
            key: const Key('level-up-title'),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            [
              t('{0}일 동안 {1}편을 썼어요.', [writingDays, posts]),
              if (level < maxLevel)
                t('다음은 {0}, {1}일 · {2}편이에요.', [
                  t(levelStep(level + 1).name),
                  levelStep(level + 1).days,
                  levelStep(level + 1).posts,
                ]),
            ].join('\n'),
            textAlign: TextAlign.center,
            style: SgText.meta.copyWith(height: 1.6),
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    onGuide();
                  },
                  child: Text(t('단계 안내')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(backgroundColor: SgColors.ink, foregroundColor: SgColors.onInk),
                  child: Text(t('확인')),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ),
);

/// Whether the one-time "아바타가 자라요" card was closed on this device.
class LevelIntroSeen extends ValueNotifier<bool> {
  LevelIntroSeen._() : super(true);

  static final instance = LevelIntroSeen._();
  static const _storage = FlutterSecureStorage();
  static const _key = 'level_intro_seen';

  /// Starts hidden, and shows the card only once storage says it was never closed.
  Future<void> load() async {
    try {
      value = await _storage.read(key: _key) == '1';
    } catch (_) {}
  }

  void close() {
    value = true;
    _storage.write(key: _key, value: '1').catchError((_) {});
  }
}

/// The one-time card at the top of the feed after this ships.
class LevelIntroCard extends StatelessWidget {
  const LevelIntroCard({super.key, required this.seed, required this.onOpen});

  final String seed;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('level-intro'),
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
    decoration: BoxDecoration(
      border: Border.all(color: SgColors.outline),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(t('이제 아바타가 자라요'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: t('닫기'),
              icon: Icon(Icons.close, size: 18, color: SgColors.muted),
              onPressed: LevelIntroSeen.instance.close,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(
            t('글을 쓴 날과 글 수가 쌓이면 획이 늘고, 100일이 되면 도장을 받아요. 오늘 글을 쓰면 테두리가 생겨요.'),
            style: SgText.small.copyWith(height: 1.55),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final s in levelSteps)
                Column(
                  children: [
                    Avatar(seed: seed, level: s.level, size: 40),
                    const SizedBox(height: 4),
                    Text(t(s.name), style: SgText.small.copyWith(fontSize: 11.5)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: LevelIntroSeen.instance.close, child: Text(t('나중에'))),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    LevelIntroSeen.instance.close();
                    onOpen();
                  },
                  style: FilledButton.styleFrom(backgroundColor: SgColors.ink, foregroundColor: SgColors.onInk),
                  child: Text(t('내 단계 보기')),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
