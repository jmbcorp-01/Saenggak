import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/links.dart';
import '../core/nav.dart';
import '../data/app_state.dart';
import '../l10n/l10n.dart';
import '../models/post.dart';
import 'ask_note.dart';
import '../screens/compose_screen.dart';
import '../screens/profile_screen.dart';
import '../theme/tokens.dart';
import '../screens/post_screen.dart';
import '../screens/quotes_screen.dart';
import 'post_tile.dart';
import 'quote_ui.dart';
import 'report_sheet.dart';
import 'share_card.dart';

/// A [PostTile] wired to the app: 공감, the author's profile, edit and delete.
class ConnectedPostTile extends StatelessWidget {
  const ConnectedPostTile({super.key, required this.state, required this.post, this.openAuthor = true});

  final AppState state;
  final Post post;

  /// False on the author's own profile page, where the link would go nowhere.
  final bool openAuthor;

  @override
  Widget build(BuildContext context) {
    return PostTile(
      post: post,
      now: state.clock(),
      onEmpathy: () => state.toggleEmpathy(post),
      onOpenAuthor: openAuthor
          ? () => pushPage<void>(context, (_) => ProfilePage(state: state, userId: post.authorId))
          : null,
      onEdit: () => pushModal<void>(context, (_) => ComposeScreen(state: state, editing: post)),
      onDelete: () => confirmDelete(context, state, post),
      onAdminRemove: (state.me?.isAdmin ?? false) ? () => _adminRemove(context) : null,
      onReport: () => reportFlow(context, state, userId: post.authorId, handle: post.authorHandle, postId: post.id),
      onBlock: () => blockFlow(context, state, userId: post.authorId, handle: post.authorHandle),
      onBookmark: () => _bookmark(context),
      onCopyLink: () => _copyLink(context),
      onShareCard: () => openShareCard(
        context,
        body: post.body,
        typingTime: post.typingTime,
        authorName: post.authorName,
        inviteUrl: state.inviteUrl(),
        lang: state.lang,
      ),
      onShareExclude: (state.sharing?.shareOk ?? false) ? () => _shareExclude(context) : null,
      onQuote: _quoteTarget == null ? null : () => showQuoteSheet(context, state, _quoteTarget!),
      onOpenQuoted: post.quoteOf == null
          ? null
          : () => pushPage<void>(context, (_) => PostScreen(state: state, postId: post.quoteOf!.id)),
      onOpenQuotes: post.quotedBy.isNotEmpty || (post.quoteCount ?? 0) > 0
          ? () => pushPage<void>(context, (_) => QuotesScreen(state: state, post: post))
          : null,
    );
  }

  /// What the 퍼가기 button passes on: this post, or the post a line carries.
  /// Nothing for the reader's own posts, or a line carrying one of them.
  QuotedPost? get _quoteTarget {
    final myId = state.me?.id;
    if (post.isMine) return null;
    if (post.isQuote) {
      final o = post.quoteOf;
      return o == null || o.authorId == myId ? null : o;
    }
    return QuotedPost.of(post);
  }

  Future<void> _shareExclude(BuildContext context) async {
    final exclude = !post.shareExcluded;
    try {
      await state.setPostSharing(post, excluded: exclude);
      if (context.mounted) {
        _say(context, exclude ? t('이 글은 생각 공식 계정에 소개되지 않아요.') : t('이 글도 생각 공식 계정에 소개될 수 있어요.'));
      }
    } catch (_) {
      if (context.mounted) _say(context, t('바꾸지 못했어요. 다시 시도해주세요.'));
    }
  }

  void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _bookmark(BuildContext context) async {
    final saving = !post.bookmarked;
    try {
      await state.toggleBookmark(post);
      if (context.mounted) _say(context, saving ? t('저장했어요. 설정의 저장한 글에서 볼 수 있어요.') : t('저장을 취소했어요.'));
    } catch (_) {
      if (context.mounted) _say(context, t('저장하지 못했어요. 다시 시도해주세요.'));
    }
  }

  Future<void> _copyLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: postLink(post.id).toString()));
    if (context.mounted) _say(context, t('링크를 복사했어요.'));
  }

  Future<void> _adminRemove(BuildContext context) async {
    final note = await askNote(context, title: t('이 글을 내릴까요?'), action: t('내리기'));
    if (note == null || !context.mounted) return;
    try {
      await state.adminRemove(post, note);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('글을 내렸어요.'))));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('글을 내리지 못했어요.'))));
      }
    }
  }
}

Future<void> confirmDelete(BuildContext context, AppState state, Post post) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t('이 글을 삭제할까요?')),
      content: Text(t('삭제한 글은 되돌릴 수 없어요. 받은 공감과 처음 쓴 표현 기록도 함께 사라져요.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('취소'))),
        TextButton(
          key: const Key('confirm-delete'),
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(foregroundColor: SgColors.accentText),
          child: Text(t('삭제')),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  try {
    await state.delete(post);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('삭제하지 못했어요. 다시 시도해주세요.'))));
    }
  }
}
