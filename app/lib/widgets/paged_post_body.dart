import 'package:material_ui/material_ui.dart';

import '../core/post_pages.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import 'post_body.dart';
import 'reading_focus.dart';

/// A post's text, shown as two pages to swipe between when it is long (see
/// [PostPages]), with dots and "1/2" under it so the second page is never
/// missed. Short posts show as a plain [PostBody].
class PagedPostBody extends StatefulWidget {
  const PagedPostBody(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<PagedPostBody> createState() => _PagedPostBodyState();
}

class _PagedPostBodyState extends State<PagedPostBody> {
  int _page = 0;
  int _direction = 1;

  @override
  void didUpdateWidget(PagedPostBody old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _page = 0;
  }

  void _go(int page, int count) {
    if (page < 0 || page >= count || page == _page) return;
    setState(() {
      _direction = page > _page ? 1 : -1;
      _page = page;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = PostPages.split(widget.text);
    // Only the words come forward at the reader's eye line; the page bar's
    // small grey "1/2" would fade below readable contrast.
    if (pages.length == 1) return ReadingFocus(child: PostBody(widget.text, style: widget.style));
    final page = _page.clamp(0, pages.length - 1);
    final last = page == pages.length - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ReadingFocus(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v < -100) _go(page + 1, pages.length);
              if (v > 100) _go(page - 1, pages.length);
            },
            child: AnimatedSize(
              duration: SgMotion.medium,
              curve: SgMotion.ease,
              alignment: Alignment.topLeft,
              child: ClipRect(
                child: AnimatedSwitcher(
                  duration: SgMotion.medium,
                  switchInCurve: SgMotion.ease,
                  switchOutCurve: SgMotion.ease,
                  layoutBuilder: (current, previous) =>
                      Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
                  transitionBuilder: (child, animation) {
                    final incoming = child.key == ValueKey(page);
                    final from = Offset(incoming ? 0.25 * _direction : -0.25 * _direction, 0);
                    return SlideTransition(
                      position: Tween(begin: from, end: Offset.zero).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    );
                  },
                  child: Semantics(
                    key: ValueKey(page),
                    label: t('{0}장 중 {1}장', [pages.length, page + 1]),
                    child: PostBody(pages[page], style: widget.style),
                  ),
                ),
              ),
            ),
          ),
        ),
        _PageBar(
          page: page,
          count: pages.length,
          onPrev: page > 0 ? () => _go(page - 1, pages.length) : null,
          onNext: !last ? () => _go(page + 1, pages.length) : null,
        ),
      ],
    );
  }
}

/// ●○ 1/2 with ‹ › to turn the page; the arrow that leads nowhere fades.
class _PageBar extends StatelessWidget {
  const _PageBar({required this.page, required this.count, this.onPrev, this.onNext});

  final int page;
  final int count;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        key: const Key('post-pages'),
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: SgMotion.medium,
              margin: const EdgeInsets.only(right: 5),
              width: i == page ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == page ? SgColors.muted : SgColors.line,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 4),
          Text('${page + 1}/$count', style: SgText.mono),
          const Spacer(),
          _Arrow(key: const Key('post-pages-prev'), icon: Icons.chevron_left, label: t('이전 장'), onTap: onPrev),
          _Arrow(key: const Key('post-pages-next'), icon: Icons.chevron_right, label: t('다음 장'), onTap: onNext),
        ],
      ),
    );
  }
}

/// A small arrow that turns the page. Words are left out on purpose: the
/// dots and arrows say enough, and the label is for screen readers.
class _Arrow extends StatelessWidget {
  const _Arrow({super.key, required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    icon: Icon(icon, size: 22),
    color: SgColors.muted,
    disabledColor: SgColors.line,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    padding: EdgeInsets.zero,
  );
}
