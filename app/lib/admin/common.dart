import 'package:material_ui/material_ui.dart';

import '../api/backend.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';

export '../widgets/ask_note.dart';

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

String failure(Object e) =>
    e is ApiException && e.code == 'forbidden' ? t('관리자 권한이 없어요. 다시 로그인해 보세요.') : t('처리하지 못했어요. 다시 시도해주세요.');

/// Month/day and time, in the viewer's time zone.
String stamp(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}.${two(l.month)}.${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// What an entry in the admin log means, in words.
String auditActionName(String a) => switch (a) {
  'remove_post' => t('글 내림'),
  'restore_post' => t('글 되살림'),
  'publish' => t('검토 후 올림'),
  'keep_blocked' => t('검토 후 차단 유지'),
  'resolve_report' => t('신고 처리'),
  'suspend' => t('정지'),
  'unsuspend' => t('정지 풀기'),
  'remove_photo' => t('사진 지움'),
  'promo_approve' => t('홍보 승인'),
  'promo_skip' => t('홍보 건너뜀'),
  'promo_posted' => t('홍보 직접 올림'),
  'promo_withdrawn' => t('홍보 내림'),
  'link_code' => t('유입 링크 만듦'),
  'question_approved' => t('질문 승인'),
  'question_draft' => t('질문 초안 저장'),
  'persona_add' => t('홍보 대상 묶음 추가'),
  'persona_active' => t('홍보 대상 묶음 사용'),
  'persona_suggested' => t('홍보 대상 묶음 편집'),
  'persona_archived' => t('홍보 대상 묶음 보관'),
  _ when a.startsWith('place_') => t('홍보 장소 상태 바꿈'),
  'video_approve' => t('홍보 영상 승인'),
  'video_skip' => t('홍보 영상 건너뜀'),
  'video_posted' => t('홍보 영상 직접 올림'),
  'video_rendered' => t('홍보 영상 검토로 되돌림'),
  'video_auto_on' => t('영상 자동 게시 켬'),
  'app_version' => t('앱 버전 변경'),
  'video_auto_off' => t('영상 자동 게시 설정'),
  _ => a,
};

/// A spinner, an error with a retry, or a quiet empty line.
class LoadState extends StatelessWidget {
  const LoadState({super.key, this.error, this.empty, this.onRetry});

  final String? error;
  final String? empty;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (empty != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: Center(child: Text(empty!, style: SgText.small)),
      );
    }
    if (error == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 64),
      child: Column(
        children: [
          Text(error!, style: SgText.small),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(t('다시 불러오기'))),
          ],
        ],
      ),
    );
  }
}

/// A page's title row: what it is, a line on what it is for, and its actions.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: SgColors.ink),
                ),
                if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle!, style: SgText.small)],
              ],
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: 8), a],
        ],
      ),
    );
  }
}

/// A bordered block on a page.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(20)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: SgColors.raised,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: SgColors.line),
      borderRadius: BorderRadius.circular(SgRadius.md),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// A small coloured label for a state.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: strong ? SgColors.accent.withValues(alpha: 0.14) : SgColors.band,
      borderRadius: BorderRadius.circular(SgRadius.pill),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, color: strong ? SgColors.accentText : SgColors.muted, fontWeight: FontWeight.w600),
    ),
  );
}

/// The bar that shows over a list while rows are ticked.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.count, required this.onClear, required this.actions});

  final int count;
  final VoidCallback onClear;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: SgMotion.fast,
    child: count == 0
        ? const SizedBox(width: double.infinity)
        : Container(
            margin: const EdgeInsets.fromLTRB(32, 0, 32, 12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(color: SgColors.band, borderRadius: BorderRadius.circular(SgRadius.md)),
            child: Row(
              children: [
                Text(t('{0}개 선택', [count]), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                TextButton(onPressed: onClear, child: Text(t('선택 해제'))),
                const Spacer(),
                for (final a in actions) ...[const SizedBox(width: 8), a],
              ],
            ),
          ),
  );
}

/// How long a suspension lasts, and why.
typedef Suspension = ({String reason, int? days});

/// Asks how long to suspend [handle] for and why. Null when cancelled.
Future<Suspension?> askSuspension(BuildContext context, String handle) {
  final reason = TextEditingController();
  int? days = 7;
  return showDialog<Suspension>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(t('@{0} 정지', [handle])),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('정지하면 글을 쓸 수 없고, 쓴 글이 피드에서 숨겨져요.'), style: SgText.small),
              const SizedBox(height: 16),
              SegmentedButton<int?>(
                key: const Key('suspend-days'),
                segments: [
                  ButtonSegment(value: 1, label: Text(t('1일'))),
                  ButtonSegment(value: 7, label: Text(t('7일'))),
                  ButtonSegment(value: 30, label: Text(t('30일'))),
                  ButtonSegment(value: null, label: Text(t('풀 때까지'))),
                ],
                selected: {days},
                onSelectionChanged: (s) => setState(() => days = s.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reason,
                autofocus: true,
                maxLength: 200,
                decoration: InputDecoration(labelText: t('사유 (기록용)')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('취소'))),
          FilledButton(
            key: const Key('suspend-confirm'),
            onPressed: () => Navigator.pop(context, (reason: reason.text.trim(), days: days)),
            child: Text(t('정지')),
          ),
        ],
      ),
    ),
  );
}
