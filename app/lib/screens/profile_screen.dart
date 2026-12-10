import 'package:material_ui/material_ui.dart';

import '../api/backend.dart';
import '../data/app_state.dart';
import '../l10n/l10n.dart';
import '../models/post.dart';
import '../models/profile.dart';
import '../core/nav.dart';
import '../theme/tokens.dart';
import '../widgets/reading_focus.dart';
import '../widgets/follow_reserve_ui.dart';
import '../widgets/post_actions.dart';
import '../widgets/post_tile.dart';
import '../widgets/writer_level_ui.dart';
import '../widgets/report_sheet.dart';
import '../widgets/symbol_mark.dart';
import 'photo_capture_screen.dart';
import 'profile_setup_screen.dart';
import 'settings_screen.dart';

/// Someone else's profile as its own page, with a back button.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.state, required this.userId});

  final AppState state;
  final String userId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: ProfileScreen(state: state, userId: userId),
  );
}

/// A writer's profile: photo, counts, follow progress or button, and posts.
/// Without [userId] (or with the reader's own id) it is the reader's own.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.state, this.userId});

  final AppState state;
  final String? userId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Profile? _other;
  List<Post> _otherPosts = const [];
  String? _error;
  bool _busy = false;

  bool get _isMe => widget.userId == null || widget.userId == widget.state.me?.id;

  @override
  void initState() {
    super.initState();
    if (!_isMe) _load();
  }

  Future<void> _load() async {
    final state = widget.state;
    try {
      final results = await Future.wait([
        state.backend.user(widget.userId!),
        state.backend.feed(lang: state.lang, authorId: widget.userId),
      ]);
      if (!mounted) return;
      setState(() {
        _other = results[0] as Profile;
        _otherPosts = (results[1] as FeedPage).items;
      });
    } catch (_) {
      if (mounted) setState(() => _error = t('프로필을 불러오지 못했어요.'));
    }
  }

  Future<void> _toggleFollow(Profile user) async {
    final state = widget.state;
    final action = followActionFor(user, state.me);
    if (action == FollowAction.reserve && !await confirmReserve(context, user, state.me)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final updated = switch (action) {
        FollowAction.follow => await state.setFollowing(user, true),
        FollowAction.unfollow => await state.setFollowing(user, false),
        FollowAction.reserve => await state.setReservation(user, true),
        FollowAction.cancelReservation => await state.setReservation(user, false),
      };
      if (!mounted) return;
      setState(() => _other = updated);
      final left = myDaysLeft(state.me);
      final note = switch (action) {
        FollowAction.reserve when updated.followedByMe => null,
        FollowAction.reserve when left > 0 => t('{0} 님을 예약했어요. 내가 {1}일 더 쓰면 바로 이어져요.', [user.displayName, left]),
        FollowAction.reserve => t('{0} 님을 예약했어요. 10일이 되면 바로 이어져요.', [user.displayName]),
        FollowAction.cancelReservation => t('팔로우 예약을 취소했어요.'),
        _ => null,
      };
      if (note != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(note)));
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.code == 'not_allowed' ? t('팔로우는 두 사람 모두 글을 쓴 날이 10일이 되면 열려요.') : t('팔로우하지 못했어요. 다시 시도해주세요.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAlerts(Profile user) async {
    final on = !user.alertsOn;
    try {
      final updated = await widget.state.setPostAlerts(user, on);
      if (!mounted) return;
      setState(() => _other = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            on ? t('@{0} 님이 새 생각을 남기면 알림으로 알려드릴게요.', [user.handle]) : t('@{0} 님의 새 생각 알림을 껐어요.', [user.handle]),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('알림을 바꾸지 못했어요.'))));
      }
    }
  }

  Future<void> _toggleBlock(Profile user) async {
    if (user.blockedByMe) {
      try {
        await widget.state.unblock(user.id);
      } catch (_) {}
      await _load();
      return;
    }
    if (await blockFlow(context, widget.state, userId: user.id, handle: user.handle)) await _load();
  }

  Future<void> _photoButton() async {
    if (widget.state.me?.photoUrl == null) return _takePhoto();
    final choice = await askPhotoChoice(context);
    if (!mounted) return;
    switch (choice) {
      case PhotoChoice.retake:
        await _takePhoto();
      case PhotoChoice.remove:
        await removeMyPhoto(context, widget.state);
      case null:
    }
  }

  Future<void> _takePhoto() async {
    final saved = await Navigator.of(
      context,
      rootNavigator: true,
    ).push<bool>(MaterialPageRoute(builder: (context) => PhotoCaptureScreen(state: widget.state)));
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('프로필 사진을 바꿨어요.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final profile = _isMe ? widget.state.me : _other;
        if (profile == null) {
          return Center(child: Text(_error ?? '', style: SgText.small));
        }
        final posts = _isMe ? widget.state.mine : _otherPosts;
        // Others' posts are kept in step with 공감 made from the feed.
        final shown = _isMe
            ? posts
            : [
                for (final p in posts)
                  [...widget.state.feed, ...widget.state.following].where((f) => f.id == p.id).firstOrNull ?? p,
              ];
        final received = shown.fold<int>(0, (s, p) => s + p.empathyCount);
        // The post under the reader's eye line comes forward as the list moves.
        return ReadingFocusScope(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              // Band, photo overlapping its lower edge, and the action button.
              SizedBox(
                height: 104 + 60,
                child: Stack(
                  children: [
                    Container(
                      height: 104,
                      decoration: BoxDecoration(color: SgColors.band),
                      alignment: Alignment.topRight,
                      clipBehavior: Clip.hardEdge,
                      child: SymbolMark(
                        size: 150,
                        strokeColor: SgColors.bandMark,
                        dotColor: SgColors.bandMark,
                        semanticLabel: null,
                      ),
                    ),
                    Positioned(
                      left: 16,
                      top: 104 - 44,
                      child: Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: SgColors.surface),
                        padding: const EdgeInsets.all(4),
                        child: Avatar(
                          seed: profile.id,
                          level: profile.level,
                          lastPostAt: profile.lastPostAt,
                          size: 80,
                          label: t('{0} 프로필 사진', [profile.displayName]),
                          photoUrl: profile.photoUrl,
                        ),
                      ),
                    ),
                    if (_isMe)
                      Positioned(
                        left: 16 + 88 - 34,
                        top: 104 + 44 - 30,
                        child: Material(
                          color: SgColors.ink,
                          shape: CircleBorder(side: BorderSide(color: SgColors.surface, width: 2)),
                          child: IconButton(
                            key: const Key('photo-button'),
                            onPressed: _photoButton,
                            tooltip: profile.photoUrl == null ? t('프로필 사진 찍기') : t('프로필 사진 다시 찍기'),
                            icon: Icon(Icons.photo_camera_outlined, size: 18, color: SgColors.onInk),
                            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                            padding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    if (_isMe)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IconButton(
                          tooltip: t('설정'),
                          icon: Icon(Icons.settings_outlined, color: SgColors.ink),
                          onPressed: () => pushPage<void>(context, (_) => SettingsScreen(state: widget.state)),
                        ),
                      ),
                    Positioned(
                      right: 16,
                      top: 104 + 6,
                      child: _isMe
                          ? OutlinedButton(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (context) => ProfileSetupScreen(
                                    state: widget.state,
                                    onDone: () => Navigator.of(context).pop(),
                                  ),
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: SgColors.ink,
                                side: BorderSide(color: SgColors.outline),
                                minimumSize: const Size(0, 40),
                                textStyle: SgText.label(size: 14),
                              ),
                              child: Text(t('프로필 수정')),
                            )
                          : Row(
                              children: [
                                // Alerts for new posts, only for people the reader follows. Off by default.
                                if (profile.followedByMe && !profile.blockedByMe)
                                  IconButton(
                                    key: const Key('post-alerts'),
                                    tooltip: profile.alertsOn ? t('새 생각 알림 끄기') : t('새 생각 알림 받기'),
                                    isSelected: profile.alertsOn,
                                    onPressed: () => _toggleAlerts(profile),
                                    icon: Icon(SgIcons.bell, color: SgColors.ink),
                                    selectedIcon: Icon(Icons.notifications_active_rounded, color: SgColors.accent),
                                    style: IconButton.styleFrom(
                                      side: BorderSide(color: SgColors.outline),
                                      minimumSize: const Size(40, 40),
                                    ),
                                  ),
                                if (profile.followedByMe && !profile.blockedByMe) const SizedBox(width: SgSpace.sm),
                                if (!profile.blockedByMe)
                                  FollowButton(
                                    profile: profile,
                                    me: widget.state.me,
                                    busy: _busy,
                                    onPressed: () => _toggleFollow(profile),
                                  ),
                                PopupMenuButton<String>(
                                  tooltip: t('더보기'),
                                  icon: const Icon(Icons.more_horiz),
                                  onSelected: (v) => v == 'report'
                                      ? reportFlow(context, widget.state, userId: profile.id, handle: profile.handle)
                                      : _toggleBlock(profile),
                                  itemBuilder: (_) => [
                                    PopupMenuItem(value: 'report', child: Text(t('신고'))),
                                    PopupMenuItem(
                                      value: 'block',
                                      child: Text(profile.blockedByMe ? t('차단 풀기') : t('차단')),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                    Text('@${profile.handle}', style: SgText.meta),
                    if (profile.bio.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(profile.bio, style: const TextStyle(fontSize: 15, height: 1.5)),
                    ],
                    const SizedBox(height: 10),
                    // Follow counts mean nothing until follow is open, so they are left out.
                    Text.rich(
                      TextSpan(
                        style: SgText.small,
                        children: [
                          if (profile.followUnlocked) ...[
                            _count('${profile.following}'),
                            TextSpan(text: t(' 팔로잉    ')),
                            _count('${profile.followers}'),
                            TextSpan(text: t(' 팔로워    ')),
                          ],
                          _count('$received'),
                          TextSpan(text: t(' 받은 공감')),
                        ],
                      ),
                    ),
                    if (_isMe && !profile.followUnlocked) ...[
                      const SizedBox(height: 14),
                      FollowProgress(
                        days: profile.writingDays,
                        total: profile.daysToFollow,
                        waiting: profile.waitingCount,
                      ),
                    ],
                    // Under the follow card, kept apart from it: follow counts
                    // writing days only, levels count days and posts together.
                    const SizedBox(height: 10),
                    LevelRow(profile: profile, onTap: () => showLevelGuide(context, profile)),
                    if (!_isMe &&
                        !profile.blockedByMe &&
                        !profile.followedByMe &&
                        !profile.canFollowWith(widget.state.me)) ...[
                      const SizedBox(height: 12),
                      FollowWhy(profile: profile, me: widget.state.me),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1),
              if (shown.isEmpty)
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(t('아직 쓴 글이 없어요.'), textAlign: TextAlign.center, style: SgText.small),
                ),
              for (final p in shown)
                ConnectedPostTile(key: ValueKey(p.id), state: widget.state, post: p, openAuthor: false),
            ],
          ),
        );
      },
    );
  }

  TextSpan _count(String n) => TextSpan(
    text: n,
    style: TextStyle(color: SgColors.ink, fontWeight: FontWeight.w700),
  );
}

/// "팔로우까지 3일" with one segment per writing day.
class FollowProgress extends StatelessWidget {
  const FollowProgress({super.key, required this.days, this.total = 10, this.waiting = 0});

  final int days;
  final int total;

  /// People who reserved a follow and wait for the reader's 10th day.
  final int waiting;

  @override
  Widget build(BuildContext context) {
    final done = days.clamp(0, total);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        border: Border.all(color: SgColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A people icon and one unbroken ink bar, so it does not read as the
          // level's red segments, which count other things.
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: SgColors.line, shape: BoxShape.circle),
                child: Icon(Icons.group_outlined, size: 16, color: SgColors.ink),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t('팔로우 열기 · {0}일 남았어요', [total - done]),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              Text('$done / $total', style: SgText.mono.copyWith(fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            label: t('{0}일 중 {1}일 작성', [total, done]),
            child: ClipRRect(
              key: const Key('follow-bar'),
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: total == 0 ? 1 : done / total,
                minHeight: 8,
                color: SgColors.ink,
                backgroundColor: SgColors.line,
              ),
            ),
          ),
          if (waiting > 0) ...[const SizedBox(height: 10), WaitingRow(count: waiting)],
          const SizedBox(height: 10),
          Text(
            waiting > 0
                ? t('글을 쓴 날이 {0}일이 되면 팔로우가 열리고, 기다리던 분들과 바로 이어져요. 연속이 아니어도 돼요.', [total])
                : t('글을 쓴 날이 {0}일이 되면 팔로우가 열려요. 연속이 아니어도 돼요.', [total]),
            style: SgText.small,
          ),
        ],
      ),
    );
  }
}
