import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/post_pages.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import 'symbol_mark.dart';
import 'pressable.dart';

/// The shape of an exported card, matched to where it will be posted, so
/// Instagram and the like show the whole card instead of cutting its sides.
enum ShareCardFormat {
  /// 9:16, 1080 x 1920: Instagram, Facebook and KakaoTalk stories.
  story(9 / 16, '스토리'),

  /// 4:5, 1080 x 1350: an Instagram feed post at its tallest.
  feed(4 / 5, '피드'),

  /// 1:1, 1080 x 1080: feeds and messengers.
  square(1, '정사각');

  const ShareCardFormat(this.aspectRatio, this.label);

  /// Width over height.
  final double aspectRatio;

  /// The Korean label, translated with t().
  final String label;
}

/// A card of one thought, for sharing outside the app: the words as
/// typed, who wrote them (or no one, for anonymous sharing), how long the
/// typing took, and the 생각 mark. The same card is used by writers sharing
/// their own post and by admins posting to Saenggak's own accounts.
class ShareCard extends StatelessWidget {
  const ShareCard({
    super.key,
    required this.body,
    required this.typingTime,
    this.authorName,
    this.similarPeople = 0,
    this.lang = 'ko',
    this.format = ShareCardFormat.square,
    this.page = 1,
    this.pageCount = 1,
  });

  /// The words on this card: the whole post, or one page of a long one.
  final String body;

  /// Which card this is, from 1, when a long post is shared as [pageCount]
  /// cards. A "1/2" mark shows in the corner then.
  final int page;
  final int pageCount;
  final Duration typingTime;
  final ShareCardFormat format;

  /// Null for a card without a name.
  final String? authorName;

  /// Shown when three or more others had a similar thought.
  final int similarPeople;
  final String lang;

  /// Always light: a card is a picture, not part of the screen's theme. Red
  /// is kept to the mark, so nothing on the card pulls the eye from the words.
  static const _paper = Color(0xFFFBF8F3);
  static const _ink = Color(0xFF151515);
  static const _muted = Color(0xFF6B6B6B);
  static const _accent = Color(0xFFB8361F);

  @override
  Widget build(BuildContext context) {
    final ko = lang == 'ko';
    final minutes = typingTime.inSeconds < 60 ? 1 : typingTime.inMinutes;
    final by = authorName == null
        ? (ko ? '어느 생각러의 생각' : 'A thought from Saenggak')
        : (ko ? '$authorName님의 생각' : 'A thought by $authorName');
    final typed = ko ? '직접 타이핑 $minutes분' : 'Typed by hand in $minutes min';
    return AspectRatio(
      aspectRatio: format.aspectRatio,
      child: LayoutBuilder(
        builder: (context, box) {
          // Everything scales with the card, so the 1080 px export matches the preview.
          final u = box.maxWidth / 360;
          // A story's top and bottom sit under Instagram's own bars (the
          // profile row and the reply box), so its content keeps clear of them.
          final story = format == ShareCardFormat.story;
          return Container(
            color: _paper,
            // The top keeps the same room as the sides and more, so the mark
            // never looks pressed against the edge.
            padding: EdgeInsets.fromLTRB(30 * u, (story ? 104 : 44) * u, 30 * u, (story ? 110 : 26) * u),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SymbolMark(size: 26 * u, strokeColor: _accent, dotColor: _ink, semanticLabel: null),
                    SizedBox(width: 8 * u),
                    Text(
                      '생각',
                      style: TextStyle(
                        fontFamily: SgFonts.sans,
                        fontSize: 17 * u,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                        letterSpacing: -0.4,
                      ),
                    ),
                    if (pageCount > 1) ...[
                      const Spacer(),
                      Text(
                        '$page/$pageCount',
                        key: const Key('share-card-page'),
                        style: TextStyle(
                          fontFamily: SgFonts.mono,
                          fontSize: 13 * u,
                          fontWeight: FontWeight.w500,
                          color: _muted,
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: 18 * u),
                Expanded(
                  // The words keep their width and shrink to fit, so a long
                  // thought never runs into the lines under it.
                  child: LayoutBuilder(
                    // Left-aligned at full width: a post of short lines starts at
                    // the same edge as the mark instead of floating in the middle.
                    builder: (context, area) => Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: area.maxWidth,
                          child: Text(
                            body,
                            key: const Key('share-card-body'),
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              fontFamily: SgFonts.sans,
                              fontFamilyFallback: SgFonts.sansFallback,
                              fontSize: (body.characters.length > 80 ? 17 : 19) * u,
                              height: 1.7,
                              color: _ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 14 * u),
                if (page < pageCount) ...[
                  Text(
                    ko ? '다음 장에 이어져요 →' : 'Continued on the next card →',
                    style: TextStyle(fontFamily: SgFonts.sans, fontSize: 12.5 * u, color: _muted),
                  ),
                  SizedBox(height: 6 * u),
                ],
                if (similarPeople >= 3) ...[
                  Text(
                    ko ? '비슷한 생각을 한 사람 $similarPeople명' : '$similarPeople others had a similar thought',
                    style: TextStyle(
                      fontFamily: SgFonts.sans,
                      fontSize: 12.5 * u,
                      color: _ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: 6 * u),
                ],
                Text(
                  '$by · $typed',
                  style: TextStyle(fontFamily: SgFonts.sans, fontSize: 12.5 * u, color: _muted),
                ),
                SizedBox(height: 2 * u),
                Text(
                  ko ? '사람이 직접 쓴 생각만 · saenggak.app' : 'Only hand-typed thoughts · saenggak.app',
                  style: TextStyle(fontFamily: SgFonts.sans, fontSize: 12.5 * u, color: _muted),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The card inside [key]'s boundary as a PNG, [pixels] wide.
Future<Uint8List> captureCard(GlobalKey key, {double pixels = 1080}) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: pixels / boundary.size.width);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Opens the device's share sheet with the cards, in order, and a line of
/// text. Where there is no share sheet, the text is copied instead. Returns
/// false then.
Future<bool> shareCard(BuildContext context, List<Uint8List> pngs, String text) async {
  final box = context.findRenderObject() as RenderBox?;
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [
          for (var i = 0; i < pngs.length; i++)
            XFile.fromData(
              pngs[i],
              mimeType: 'image/png',
              name: pngs.length == 1 ? 'saenggak.png' : 'saenggak-${i + 1}.png',
            ),
        ],
        text: text,
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    return result.status != ShareResultStatus.unavailable;
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }
}

/// The writer's own share sheet for a post they just wrote or one of theirs.
class ShareCardSheet extends StatefulWidget {
  const ShareCardSheet({
    super.key,
    required this.body,
    required this.typingTime,
    required this.authorName,
    required this.inviteUrl,
    this.similarPeople = 0,
    this.lang = 'ko',
  });

  final String body;
  final Duration typingTime;
  final String authorName;

  /// The writer's invite link, so people who see the card can join.
  final Future<String?> inviteUrl;
  final int similarPeople;
  final String lang;

  @override
  State<ShareCardSheet> createState() => _ShareCardSheetState();
}

class _ShareCardSheetState extends State<ShareCardSheet> {
  /// A long post is shared as two cards; short ones as one.
  late final List<String> _pages = PostPages.split(widget.body);
  late final _cards = [for (final _ in _pages) GlobalKey()];
  int _page = 0;
  bool _withName = true;
  ShareCardFormat _format = ShareCardFormat.story;
  bool _busy = false;

  Future<void> _share(BuildContext buttonContext) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pngs = [for (final card in _cards) await captureCard(card)];
      final url = await widget.inviteUrl;
      final text = t('생각에서 직접 쓴 생각이에요. {0}', [url ?? 'https://saenggak.app']);
      if (!buttonContext.mounted) return;
      final shared = await shareCard(buttonContext, pngs, text);
      if (!shared) messenger.showSnackBar(SnackBar(content: Text(t('공유할 수 없어 초대 링크를 복사했어요.'))));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(t('카드를 만들지 못했어요. 다시 시도해주세요.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatHint(ShareCardFormat f) => switch (f) {
    ShareCardFormat.story => t('인스타그램·카카오톡 스토리 (9:16)'),
    ShareCardFormat.feed => t('인스타그램 피드 (4:5)'),
    ShareCardFormat.square => t('피드·메신저 (1:1)'),
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('공유 카드'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(t('인스타그램 스토리나 메신저에 올려 보세요. 카드에 내 초대 링크가 함께 가요.'), style: SgText.small),
            const SizedBox(height: 16),
            SegmentedButton<ShareCardFormat>(
              key: const Key('share-card-format'),
              showSelectedIcon: false,
              segments: [
                for (final f in ShareCardFormat.values)
                  ButtonSegment(value: f, label: Text(t(f.label)), tooltip: _formatHint(f)),
              ],
              selected: {_format},
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
            const SizedBox(height: 12),
            Center(
              child: ConstrainedBox(
                // A tall story card is previewed smaller, so the button stays on screen.
                constraints: BoxConstraints(maxWidth: (_format.aspectRatio * 440).clamp(0, 340).toDouble()),
                child: _CardPages(
                  page: _page,
                  onPage: (p) => setState(() => _page = p),
                  cards: [
                    for (var i = 0; i < _pages.length; i++)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: RepaintBoundary(
                          key: _cards[i],
                          child: ShareCard(
                            body: _pages[i],
                            typingTime: widget.typingTime,
                            authorName: _withName ? widget.authorName : null,
                            similarPeople: widget.similarPeople,
                            lang: widget.lang,
                            format: _format,
                            page: i + 1,
                            pageCount: _pages.length,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_pages.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  t('글이 길어서 카드 {0}장으로 나눠 함께 공유돼요. 옆으로 밀어 확인해 보세요.', [_pages.length]),
                  key: const Key('share-card-pages-note'),
                  textAlign: TextAlign.center,
                  style: SgText.small,
                ),
              ),
            SwitchListTile(
              key: const Key('share-card-name'),
              contentPadding: EdgeInsets.zero,
              title: Text(t('내 닉네임 넣기')),
              value: _withName,
              onChanged: (v) => setState(() => _withName = v),
            ),
            Builder(
              builder: (buttonContext) => FilledButton.icon(
                key: const Key('share-card-send'),
                onPressed: _busy ? null : () => _share(buttonContext),
                icon: const Icon(Icons.ios_share),
                label: Text(t('카드 공유하기')),
                style: FilledButton.styleFrom(
                  backgroundColor: SgColors.ink,
                  foregroundColor: SgColors.onInk,
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The cards of a long post side by side, one in view at a time: swipe or
/// tap a dot to move. Every card stays painted, off to the side, so each can
/// be captured for sharing.
class _CardPages extends StatelessWidget {
  const _CardPages({required this.cards, required this.page, required this.onPage});

  final List<Widget> cards;
  final int page;
  final ValueChanged<int> onPage;

  Widget _slide(int i) => AnimatedSlide(
    key: ValueKey('share-card-page-$i'),
    duration: SgMotion.medium,
    curve: SgMotion.ease,
    offset: Offset((i - page) * 1.06, 0),
    child: cards[i],
  );

  @override
  Widget build(BuildContext context) {
    if (cards.length == 1) return cards.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -100 && page < cards.length - 1) onPage(page + 1);
            if (v > 100 && page > 0) onPage(page - 1);
          },
          child: ClipRect(
            child: Stack(
              children: [
                // The first card sets the size; the rest lie on top of it.
                for (var i = 0; i < cards.length; i++)
                  if (i == 0) _slide(i) else Positioned.fill(child: _slide(i)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < cards.length; i++)
              Semantics(
                button: true,
                label: t('{0}장 중 {1}장', [cards.length, i + 1]),
                selected: i == page,
                child: KeyFocus(
                  onTap: () => onPage(i),
                  child: GestureDetector(
                    key: Key('share-card-dot-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onPage(i),
                    // A 44px touch area around the small dot.
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: SgMotion.medium,
                          width: i == page ? 18 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == page ? SgColors.muted : SgColors.line,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Opens [ShareCardSheet] from the bottom.
Future<void> openShareCard(
  BuildContext context, {
  required String body,
  required Duration typingTime,
  required String authorName,
  required Future<String?> inviteUrl,
  int similarPeople = 0,
  String lang = 'ko',
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true,
  builder: (_) => ShareCardSheet(
    body: body,
    typingTime: typingTime,
    authorName: authorName,
    inviteUrl: inviteUrl,
    similarPeople: similarPeople,
    lang: lang,
  ),
);
