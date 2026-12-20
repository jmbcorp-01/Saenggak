import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/profile.dart';
import '../theme/tokens.dart';
import 'post_tile.dart' show Avatar;

/// 팔로우 예약: following opens when both people have written on 10 days.
/// Before that the button reserves the follow instead of sitting greyed out.
/// See FOLLOW.md at the repository root.

/// What the follow button on someone's profile does now.
enum FollowAction { follow, unfollow, reserve, cancelReservation }

FollowAction followActionFor(Profile user, Profile? me) {
  if (user.followedByMe) return FollowAction.unfollow;
  if (user.reservedByMe) return FollowAction.cancelReservation;
  return user.canFollowWith(me) ? FollowAction.follow : FollowAction.reserve;
}

/// Days the reader still needs before following opens for them, or 0.
int myDaysLeft(Profile? me) => me == null || me.followUnlocked ? 0 : (me.daysToFollow - me.writingDays).clamp(1, me.daysToFollow);

/// Days [user] still needs, or 0.
int theirDaysLeft(Profile user) => user.followUnlocked ? 0 : (user.daysToFollow - user.writingDays).clamp(1, user.daysToFollow);

class FollowButton extends StatelessWidget {
  const FollowButton({super.key, required this.profile, required this.me, required this.busy, required this.onPressed});

  final Profile profile;
  final Profile? me;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final action = followActionFor(profile, me);
    final label = SgText.label(size: 14, weight: FontWeight.w700);
    final onTap = busy ? null : onPressed;
    switch (action) {
      case FollowAction.unfollow:
        return OutlinedButton(
          key: const Key('follow'),
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: SgColors.ink,
            side: BorderSide(color: SgColors.outline),
            textStyle: label,
          ),
          child: Text(t('팔로잉')),
        );
      case FollowAction.follow:
        return OutlinedButton(
          key: const Key('follow'),
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            backgroundColor: SgColors.ink,
            foregroundColor: SgColors.onInk,
            side: BorderSide.none,
            textStyle: label,
          ),
          child: Text(t('팔로우')),
        );
      case FollowAction.reserve:
      case FollowAction.cancelReservation:
        final reserved = action == FollowAction.cancelReservation;
        final left = myDaysLeft(me);
        return OutlinedButton.icon(
          key: const Key('follow'),
          onPressed: onTap,
          icon: Icon(reserved ? SgIcons.check : Icons.schedule_rounded, size: 16),
          style: OutlinedButton.styleFrom(
            foregroundColor: SgColors.accentText,
            side: BorderSide(color: SgColors.accent, width: reserved ? 1 : 1.5),
            textStyle: label,
          ),
          label: Text(
            reserved
                ? t('예약했어요')
                : left > 0
                ? t('팔로우 예약 · {0}일 남음', [left])
                : t('팔로우 예약'),
          ),
        );
    }
  }
}

/// Under someone's profile when the two cannot follow each other yet: why,
/// and how far along the one who is short is.
class FollowWhy extends StatelessWidget {
  const FollowWhy({super.key, required this.profile, required this.me});

  final Profile profile;
  final Profile? me;

  @override
  Widget build(BuildContext context) {
    final mine = myDaysLeft(me);
    final theirs = theirDaysLeft(profile);
    final name = profile.displayName;
    final String text;
    final int days;
    final int total;
    if (mine > 0) {
      days = me!.writingDays;
      total = me!.daysToFollow;
      text = profile.reservedByMe
          ? t('예약해 두었어요. 내가 {0}일 더 쓰면 팔로우가 열리고, 그때 바로 이어져요.', [mine])
          : t('내가 {0}일 더 쓰면 팔로우가 열려요. 지금 예약해 두면 그때 바로 이어져요.', [mine]);
    } else {
      days = profile.writingDays;
      total = profile.daysToFollow;
      text = profile.reservedByMe
          ? t('예약해 두었어요. {0} 님이 {1}일 더 쓰면 자동으로 팔로우돼요.', [name, theirs])
          : t('{0} 님은 아직 쓴 날이 {1}일이에요. 10일이 되면 바로 이어져요.', [name, profile.writingDays]);
    }
    return Container(
      key: const Key('follow-why'),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(color: SgColors.band, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.5))),
          const SizedBox(width: 10),
          Text('${days.clamp(0, total)}/$total', style: SgText.mono.copyWith(fontSize: 12.5, color: SgColors.muted)),
        ],
      ),
    );
  }
}

/// On the reader's own follow card: how many people reserved a follow and
/// wait for the reader's 10th day. Only ever shown to the reader.
class WaitingRow extends StatelessWidget {
  const WaitingRow({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('waiting-count'),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(color: SgColors.band, borderRadius: BorderRadius.circular(10)),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: SgColors.accent, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            t('{0}명이 내 팔로우를 기다리고 있어요', [count]),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// Asks before reserving. True when the reader chose to reserve.
Future<bool> confirmReserve(BuildContext context, Profile user, Profile? me) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => ReserveSheet(user: user, me: me),
  );
  return ok == true;
}

class ReserveSheet extends StatelessWidget {
  const ReserveSheet({super.key, required this.user, required this.me});

  final Profile user;
  final Profile? me;

  @override
  Widget build(BuildContext context) {
    final mine = myDaysLeft(me);
    final theirs = theirDaysLeft(user);
    final name = user.displayName;
    final String why;
    if (mine > 0 && theirs > 0) {
      why = t('팔로우는 두 사람 모두 글을 쓴 날이 10일이 되면 열려요. 두 분 모두 10일이 되면 자동으로 팔로우되고, 두 분께 알려드려요.');
    } else if (mine > 0) {
      why = t('팔로우는 두 사람 모두 글을 쓴 날이 10일이 되면 열려요. 내가 {0}일 더 쓰면 자동으로 팔로우되고, 두 분께 알려드려요.', [mine]);
    } else {
      why = t('팔로우는 두 사람 모두 글을 쓴 날이 10일이 되면 열려요. {0} 님이 {1}일 더 쓰면 자동으로 팔로우되고, 두 분께 알려드려요.', [
        name,
        theirs,
      ]);
    }
    // The bar shows whoever is short; the other person when both are.
    final who = theirs > 0 || me == null ? user : me!;
    final done = who.writingDays.clamp(0, who.daysToFollow);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SgSpace.lg, 0, SgSpace.lg, SgSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('{0} 님을 팔로우 예약할까요?', [name]), style: SgText.title),
            const SizedBox(height: 6),
            Text(why, style: SgText.small.copyWith(fontSize: 14.5, height: 1.6)),
            const SizedBox(height: SgSpace.lg),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                border: Border.all(color: SgColors.line),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Avatar(seed: who.id, photoUrl: who.photoUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(who.id == me?.id ? t('나') : who.displayName, style: SgText.name),
                        Text(
                          t('쓴 날 {0} / {1}', [done, who.daysToFollow]),
                          style: SgText.mono.copyWith(fontSize: 12.5, color: SgColors.muted),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: who.daysToFollow == 0 ? 1 : done / who.daysToFollow,
                            minHeight: 6,
                            color: SgColors.ink,
                            backgroundColor: SgColors.line,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SgSpace.lg),
            FilledButton(
              key: const Key('reserve-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: SgColors.accentFill,
                foregroundColor: SgColors.onAccent,
                minimumSize: const Size.fromHeight(50),
                shape: const StadiumBorder(),
                textStyle: SgText.label(size: 16),
              ),
              child: Text(t('팔로우 예약하기')),
            ),
            const SizedBox(height: SgSpace.sm),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: const StadiumBorder(),
                foregroundColor: SgColors.muted,
                side: BorderSide(color: SgColors.outline),
              ),
              child: Text(t('취소')),
            ),
            const SizedBox(height: SgSpace.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(SgIcons.lock, size: 14, color: SgColors.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t('예약은 언제든 취소할 수 있어요. {0} 님에게는 누가 예약했는지 보이지 않고, 기다리는 사람 수만 보여요.', [name]),
                    style: SgText.small.copyWith(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
