import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/human_check.dart';
import '../core/human_input_formatter.dart';
import '../core/quote_rules.dart';
import '../core/typing_session.dart';
import '../core/weighted_length.dart';
import '../data/app_state.dart';
import '../l10n/l10n.dart';
import '../models/post.dart';
import '../models/publish_outcome.dart';
import '../theme/tokens.dart';
import 'avatar.dart';

/// The 퍼가기 button beside 공감. It never shows a number: how many people
/// passed a post on is for its writer only (QUOTES.md).
class QuoteButton extends StatelessWidget {
  const QuoteButton({super.key, required this.done, this.onTap});

  /// The reader already passed this post on; a post is quoted once.
  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = done ? SgColors.accentText : SgColors.muted;
    return Semantics(
      button: !done && onTap != null,
      label: done ? t('이미 퍼감') : t('한 줄 덧붙여 퍼가기'),
      onTap: done ? null : onTap,
      child: ExcludeSemantics(
        child: IconButton(
          tooltip: done ? t('이미 퍼간 생각이에요.') : t('한 줄 덧붙여 퍼가기'),
          onPressed: done ? null : onTap,
          iconSize: 19,
          visualDensity: VisualDensity.compact,
          icon: Icon(SgIcons.quote, color: color),
          disabledColor: color,
        ),
      ),
    );
  }
}

/// The post a 퍼가기 line carries, as a small card under the line. A line
/// whose post was deleted, or is hidden from the reader, says so instead.
class QuotedCard extends StatelessWidget {
  const QuotedCard({super.key, required this.quoted, this.now, this.onTap, this.maxLines = 3});

  final QuotedPost? quoted;
  final DateTime? now;
  final VoidCallback? onTap;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final q = quoted;
    final box = BoxDecoration(
      color: SgColors.raised,
      borderRadius: BorderRadius.circular(SgRadius.md),
      border: Border.all(color: SgColors.outline),
    );
    if (q == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: SgSpace.md, vertical: SgSpace.md),
        decoration: box,
        child: Text(t('원글이 지워졌거나 볼 수 없어요.'), style: SgText.small),
      );
    }
    final ago = timeAgo(q.createdAt, now ?? DateTime.now());
    return Semantics(
      button: onTap != null,
      label: t('{0}님의 원글', [q.authorName]),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('quoted-${q.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(SgRadius.md),
          child: Ink(
            decoration: box,
            padding: const EdgeInsets.fromLTRB(SgSpace.md, 10, SgSpace.md, SgSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Avatar(seed: q.authorId, photoUrl: q.authorPhotoUrl, size: 22),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: q.authorName, style: SgText.name.copyWith(fontSize: 13.5)),
                            TextSpan(text: ' @${q.authorHandle} · $ago', style: SgText.small),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  q.translation ?? q.body,
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                  style: SgText.body.copyWith(fontSize: 14.5, height: 1.55),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "서하님 등이 한 줄을 덧붙였어요" under a post that people passed on, with
/// their faces. Names only, never a count.
class QuotedByRow extends StatelessWidget {
  const QuotedByRow({super.key, required this.quoters, this.onTap});

  final List<Quoter> quoters;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final first = quoters.first;
    final text = quoters.length > 1 ? t('{0}님 등이 한 줄을 덧붙였어요', [first.name]) : t('{0}님이 한 줄을 덧붙였어요', [first.name]);
    const face = 22.0;
    return Semantics(
      button: onTap != null,
      label: text,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: SgColors.band,
          borderRadius: BorderRadius.circular(SgRadius.md),
          child: InkWell(
            borderRadius: BorderRadius.circular(SgRadius.md),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: SgSpace.sm),
              child: Row(
                children: [
                  SizedBox(
                    width: face + (quoters.length - 1) * 15,
                    height: face,
                    child: Stack(
                      children: [
                        for (var i = quoters.length - 1; i >= 0; i--)
                          Positioned(
                            left: i * 15,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: SgColors.band, width: 2),
                              ),
                              child: Avatar(seed: quoters[i].id, photoUrl: quoters[i].photoUrl, size: face - 4),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SgSpace.sm),
                  Expanded(
                    child: Text(text, style: SgText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: SgColors.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// On the reader's own post: "퍼감 7", opening the post's own stats.
class MyQuoteCount extends StatelessWidget {
  const MyQuoteCount({super.key, required this.count, this.onTap});

  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: t('퍼감 {0}, 나에게만 보여요', [count]),
      onTap: onTap,
      child: ExcludeSemantics(
        child: TextButton.icon(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: SgColors.muted,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(44, 44),
            textStyle: SgText.label(size: 13, weight: FontWeight.w400),
          ),
          icon: Icon(SgIcons.quote, size: 17),
          label: Text('$count'),
        ),
      ),
    );
  }
}

/// Opens the 퍼가기 sheet for [target]. True when the line was saved.
Future<bool> showQuoteSheet(BuildContext context, AppState state, QuotedPost target) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => QuoteSheet(state: state, target: target),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t('퍼갔어요. 덧붙인 한 줄이 내 글로 올라갔어요.'))));
  }
  return saved == true;
}

/// "한 줄 덧붙여 퍼가기": one hand-typed line on someone's post. The line
/// becomes the reader's own post carrying the original (QUOTES.md).
class QuoteSheet extends StatefulWidget {
  const QuoteSheet({super.key, required this.state, required this.target, this.clock});

  final AppState state;

  /// The post being passed on. For a 퍼가기 line, the post it carries.
  final QuotedPost target;
  final DateTime Function()? clock;

  @override
  State<QuoteSheet> createState() => _QuoteSheetState();
}

class _QuoteSheetState extends State<QuoteSheet> {
  late final TypingSession _session = TypingSession(clock: widget.clock);
  late final HumanInputFormatter _formatter = HumanInputFormatter(
    session: _session,
    isVoiceActive: () => false,
    onRejected: () => _say(t('붙여넣기는 할 수 없어요. 한 글자씩 직접 써주세요.')),
  );
  final _controller = TextEditingController();
  bool _sending = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() => _problem = null));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _say(String message) => setState(() => _problem = message);

  QuoteVerdict get _verdict => QuoteRules.check(QuoteRules.tidy(_controller.text), widget.target.body);

  Future<void> _send() async {
    if (_sending || _verdict != QuoteVerdict.ok) return;
    if (!HumanCheck.evaluate(_session).passed) {
      _say(const Rejected(RejectReason.notHuman).message);
      return;
    }
    setState(() => _sending = true);
    Rejected? refused;
    try {
      refused = await widget.state.quote(widget.target.id, _controller.text, _session);
    } catch (_) {
      refused = const Rejected(RejectReason.network);
    }
    if (!mounted) return;
    if (refused == null) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _sending = false;
      _problem = refused!.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final target = widget.target;
    final line = QuoteRules.tidy(_controller.text);
    final units = WeightedLength.of(line);
    final verdict = _verdict;
    final en = state.lang == 'en';
    final counter = en ? '$units / ${QuoteRules.maxUnits}' : '${(units + 1) ~/ 2} / ${QuoteRules.maxUnits ~/ 2}';
    final hint = switch (verdict) {
      _ when units == 0 => t('한 줄이 있어야 퍼갈 수 있어요'),
      QuoteVerdict.tooShort => t('조금 더 써주세요'),
      QuoteVerdict.tooLong => t('한 줄로 줄여주세요'),
      QuoteVerdict.copied => t('원글을 옮겨 적은 줄은 안 돼요'),
      QuoteVerdict.ok => t('내 생각을 한 줄로'),
    };
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(SgSpace.lg + 2, 0, SgSpace.lg + 2, SgSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(t('한 줄 덧붙여 퍼가기'), textAlign: TextAlign.center, style: SgText.title.copyWith(fontSize: 17)),
              ),
              const SizedBox(height: SgSpace.lg),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Avatar(
                    seed: state.me?.id ?? '',
                    photoUrl: state.me?.photoUrl,
                    level: state.me?.level,
                    label: t('내 프로필 사진'),
                  ),
                  const SizedBox(width: SgSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Actions(
                          actions: {PasteTextIntent: DoNothingAction(consumesKey: true)},
                          child: TextField(
                            key: const Key('quote-line'),
                            controller: _controller,
                            autofocus: true,
                            readOnly: _sending,
                            minLines: 1,
                            maxLines: 4,
                            keyboardType: TextInputType.text,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _send(),
                            autocorrect: false,
                            enableSuggestions: false,
                            enableIMEPersonalizedLearning: false,
                            inputFormatters: [_formatter],
                            contextMenuBuilder: (context, editable) => AdaptiveTextSelectionToolbar.buttonItems(
                              anchors: editable.contextMenuAnchors,
                              buttonItems: editable.contextMenuButtonItems
                                  .where((i) => i.type != ContextMenuButtonType.paste)
                                  .toList(),
                            ),
                            style: TextStyle(fontSize: 17, height: 1.55, color: SgColors.ink),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              isDense: true,
                              hintText: t('이 생각에 한 줄을 덧붙여 주세요'),
                              hintStyle: TextStyle(fontSize: 17, color: SgColors.muted),
                            ),
                          ),
                        ),
                        const SizedBox(height: SgSpace.md),
                        QuotedCard(quoted: target, now: state.clock()),
                        const SizedBox(height: SgSpace.sm),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _problem ?? hint,
                                style: SgText.small.copyWith(
                                  color: _problem != null || verdict == QuoteVerdict.tooLong || verdict == QuoteVerdict.copied
                                      ? SgColors.accentText
                                      : SgColors.muted,
                                ),
                              ),
                            ),
                            Text(counter, style: SgText.mono.copyWith(fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SgSpace.lg),
              FilledButton(
                key: const Key('quote-send'),
                onPressed: verdict == QuoteVerdict.ok && !_sending ? _send : null,
                style: FilledButton.styleFrom(
                  backgroundColor: SgColors.accentFill,
                  foregroundColor: SgColors.onAccent,
                  disabledBackgroundColor: SgColors.line,
                  disabledForegroundColor: SgColors.muted,
                  minimumSize: const Size.fromHeight(50),
                  shape: const StadiumBorder(),
                  textStyle: SgText.label(size: 16),
                ),
                child: _sending
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: SgColors.onAccent),
                      )
                    : Text(t('퍼가기')),
              ),
              const SizedBox(height: SgSpace.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(SgIcons.lock, size: 14, color: SgColors.muted),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      t('퍼간 수는 {0}님에게만 보여요. 덧붙인 한 줄은 내 글로 피드에 올라가요.', [target.authorName]),
                      style: SgText.small,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
