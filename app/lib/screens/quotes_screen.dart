import 'package:material_ui/material_ui.dart';

import '../core/nav.dart';
import '../core/typing_session.dart';
import '../data/app_state.dart';
import '../l10n/l10n.dart';
import '../models/post.dart';
import '../theme/tokens.dart';
import '../widgets/post_tile.dart';
import 'post_screen.dart';

/// The lines people added when they passed [post] on. On the reader's own
/// post it opens with the post's numbers, which only its writer sees
/// (QUOTES.md): 공감, 퍼감 (and how many today) and typing time.
class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key, required this.state, required this.post});

  final AppState state;
  final Post post;

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> {
  List<Post>? _lines;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final lines = await widget.state.loadQuotes(widget.post.id);
      if (mounted) setState(() => _lines = lines);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final now = widget.state.clock();
    final lines = _lines;
    return Scaffold(
      appBar: AppBar(title: Text(post.isMine ? t('내 글') : t('덧붙인 한 줄'))),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(SgSpace.lg, SgSpace.md, SgSpace.lg, SgSpace.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(seed: post.authorId, photoUrl: post.authorPhotoUrl, level: post.authorLevel),
                const SizedBox(width: SgSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: post.authorName, style: SgText.name),
                            TextSpan(text: ' @${post.authorHandle} · ${timeAgo(post.createdAt, now)}', style: SgText.meta),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(post.translation ?? post.body, style: SgText.body),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (post.isMine) _MyNumbers(post: post),
          Padding(
            padding: const EdgeInsets.fromLTRB(SgSpace.lg, SgSpace.lg, SgSpace.lg, SgSpace.xs),
            child: Semantics(header: true, child: Text(t('이 생각에 덧붙인 한 줄'), style: SgText.small)),
          ),
          if (lines == null && !_failed)
            const Padding(padding: EdgeInsets.all(SgSpace.xl), child: Center(child: CircularProgressIndicator()))
          else if (_failed)
            Padding(
              padding: const EdgeInsets.all(SgSpace.xl),
              child: Center(child: Text(t('불러오지 못했어요. 잠시 후 다시 시도해주세요.'), style: SgText.small)),
            )
          else if (lines!.isEmpty)
            Padding(
              padding: const EdgeInsets.all(SgSpace.xl),
              child: Center(child: Text(t('아직 덧붙인 한 줄이 없어요.'), style: SgText.small)),
            )
          else
            for (final line in lines)
              InkWell(
                key: ValueKey('line-${line.id}'),
                onTap: () => pushPage<void>(context, (_) => PostScreen(state: widget.state, postId: line.id)),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: SgSpace.lg, vertical: SgSpace.md),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: SgColors.line))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Avatar(seed: line.authorId, photoUrl: line.authorPhotoUrl, level: line.authorLevel),
                      const SizedBox(width: SgSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.translation ?? line.body, style: SgText.body),
                            const SizedBox(height: 2),
                            Text('${line.authorName} · ${timeAgo(line.createdAt, now)}', style: SgText.small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: SgSpace.xxl),
        ],
      ),
    );
  }
}

/// 공감, 퍼감 and typing time, marked as seen by the writer alone.
class _MyNumbers extends StatelessWidget {
  const _MyNumbers({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final today = post.quotesLastDay ?? 0;
    Widget cell(Widget icon, String label, Widget value) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(SgSpace.md, 10, SgSpace.md, SgSpace.md),
        decoration: BoxDecoration(
          color: SgColors.surface,
          borderRadius: BorderRadius.circular(SgRadius.md),
          border: Border.all(color: SgColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [icon, const SizedBox(width: 5), Flexible(child: Text(label, style: SgText.small))]),
            const SizedBox(height: 4),
            value,
          ],
        ),
      ),
    );
    final big = SgText.title.copyWith(fontSize: 24);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: SgSpace.lg),
      padding: const EdgeInsets.all(SgSpace.md + 2),
      decoration: BoxDecoration(
        color: SgColors.raised,
        borderRadius: BorderRadius.circular(SgRadius.lg),
        border: Border.all(color: SgColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(SgIcons.lock, size: 13, color: SgColors.muted),
              const SizedBox(width: 5),
              Text(t('나에게만 보여요'), style: SgText.small),
            ],
          ),
          const SizedBox(height: SgSpace.sm + 2),
          Row(
            children: [
              cell(EmpathyIcon(active: false, color: SgColors.muted), t('공감'), Text('${post.empathyCount}', style: big)),
              const SizedBox(width: SgSpace.sm),
              cell(
                Icon(SgIcons.quote, size: 15, color: SgColors.muted),
                t('퍼감'),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${post.quoteCount ?? 0}', key: const Key('my-quote-count'), style: big),
                    if (today > 0) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          t('오늘 +{0}', [today]),
                          style: SgText.small.copyWith(color: SgColors.accentText),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SgSpace.sm),
              cell(
                Icon(SgIcons.keyboard, size: 15, color: SgColors.muted),
                t('쓴 시간'),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    formatTypingDuration(post.typingTime),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SgText.mono.copyWith(fontSize: 16, color: SgColors.ink),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
