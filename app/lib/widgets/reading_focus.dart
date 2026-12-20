import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Marks a scrolling list of posts whose text should come forward as it
/// passes the reader's eye line. Post bodies outside such a list stay still.
class ReadingFocusScope extends InheritedWidget {
  const ReadingFocusScope({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ReadingFocusScope>() != null;

  @override
  bool updateShouldNotify(ReadingFocusScope oldWidget) => false;
}

/// How strongly the text under the eye line comes forward.
abstract final class ReadingFocusStyle {
  /// Off turns the effect off everywhere (for before/after recordings).
  static bool enabled = true;

  /// Where the eye rests on a phone: a little above the middle of the list.
  static const eyeLine = 0.36;

  /// Past this share of the list's height from the eye line, text is at rest.
  static const reach = 0.28;

  /// The text at the eye line is this much larger. Kept small, and drawn
  /// larger rather than laid out larger, so no line wraps differently and
  /// nothing around it moves.
  static const grow = 0.045;

  /// Text far from the eye line keeps this much of its strength. Kept at or
  /// above 0.6 so body text at rest still reads at 4.5:1 or better (WCAG
  /// 1.4.3) in both palettes: 0.6 of ink on white is about 4.6:1.
  static const restOpacity = 0.6;
}

/// Brings [child] forward while it sits at the reader's eye line in the
/// nearest scrolling list, and lets it fall back as it scrolls away.
///
/// Does nothing outside a [ReadingFocusScope], or when the device asks for
/// less motion.
class ReadingFocus extends StatefulWidget {
  const ReadingFocus({super.key, required this.child});

  final Widget child;

  @override
  State<ReadingFocus> createState() => _ReadingFocusState();
}

class _ReadingFocusState extends State<ReadingFocus> {
  ScrollPosition? _position;
  final _focus = ValueNotifier<double>(1);
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active =
        ReadingFocusStyle.enabled && ReadingFocusScope.of(context) && !MediaQuery.disableAnimationsOf(context);
    final position = active ? Scrollable.maybeOf(context)?.position : null;
    _active = active && position != null;
    if (position != _position) {
      _position?.removeListener(_scheduleMeasure);
      _position = position?..addListener(_scheduleMeasure);
    }
    if (_active) {
      _scheduleMeasure();
    } else {
      _focus.value = 1;
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_scheduleMeasure);
    _focus.dispose();
    super.dispose();
  }

  bool _measureScheduled = false;

  /// The list moves before it is laid out again, so the text is measured
  /// once the new frame's layout is done.
  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      _measure();
    });
  }

  void _measure() {
    if (!mounted || !_active) return;
    final box = context.findRenderObject() as RenderBox?;
    final list = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (box == null || list == null || !box.hasSize || !list.hasSize || !box.attached) return;
    final top = box.localToGlobal(Offset.zero, ancestor: list).dy;
    final bottom = top + box.size.height;
    final height = list.size.height;
    final eye = height * ReadingFocusStyle.eyeLine;
    // Zero while the eye line crosses the text; growing as it moves away.
    final away = eye < top ? top - eye : (eye > bottom ? eye - bottom : 0.0);
    final near = 1 - math.min(1.0, away.toDouble() / (height * ReadingFocusStyle.reach));
    _focus.value = Curves.easeInOut.transform(near.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return widget.child;
    return ValueListenableBuilder<double>(
      valueListenable: _focus,
      child: widget.child,
      builder: (context, f, child) => Opacity(
        opacity: ReadingFocusStyle.restOpacity + (1 - ReadingFocusStyle.restOpacity) * f,
        child: Transform.scale(scale: 1 + ReadingFocusStyle.grow * f, alignment: Alignment.topLeft, child: child),
      ),
    );
  }
}
