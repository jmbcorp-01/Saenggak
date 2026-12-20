import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// A surface that answers the pointer: a soft background under the mouse, a
/// deeper one while pressed, and a slight shrink for small targets. Used for
/// timeline rows, menu items and panel entries in place of ripples.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = BorderRadius.zero,
    this.pressScale = 1.0,
    this.hoverColor,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Gives a firm tick on phones before it runs.
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;

  /// Below 1 for buttons and icons, which shrink a little while held.
  final double pressScale;
  final Color? hoverColor;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false;
  bool _down = false;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  void _setDown(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final color = !_enabled
        ? Colors.transparent
        : _down
        ? SgColors.pressed
        : _hover
        ? (widget.hoverColor ?? SgColors.hover)
        : Colors.transparent;
    Widget child = AnimatedContainer(
      duration: SgMotion.fast,
      curve: SgMotion.ease,
      decoration: BoxDecoration(color: color, borderRadius: widget.borderRadius),
      child: widget.child,
    );
    if (widget.pressScale != 1.0) {
      child = AnimatedScale(
        scale: _down ? widget.pressScale : 1.0,
        duration: SgMotion.fast,
        curve: SgMotion.ease,
        child: child,
      );
    }
    return Semantics(
      button: widget.onTap != null && widget.semanticLabel != null,
      label: widget.semanticLabel,
      child: KeyFocus(
        onTap: widget.onTap,
        borderRadius: widget.borderRadius,
        child: MouseRegion(
          cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _down = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.onTap == null ? null : (_) => _setDown(true),
            onTapUp: widget.onTap == null ? null : (_) => _setDown(false),
            onTapCancel: () => _setDown(false),
            onTap: widget.onTap,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    _setDown(false);
                    HapticFeedback.mediumImpact();
                    widget.onLongPress!();
                  },
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Lets a tap target be reached with Tab and pressed with Enter or Space, and
/// draws a clear ring around it while the keyboard is on it. For targets built
/// from a bare [GestureDetector], which the keyboard cannot reach by itself.
class KeyFocus extends StatefulWidget {
  const KeyFocus({super.key, required this.child, this.onTap, this.borderRadius = BorderRadius.zero});

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;

  static const _keys = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  @override
  State<KeyFocus> createState() => _KeyFocusState();
}

class _KeyFocusState extends State<KeyFocus> {
  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return FocusableActionDetector(
      enabled: onTap != null,
      shortcuts: KeyFocus._keys,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (v) {
        if (_ring != v) setState(() => _ring = v);
      },
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: _ring ? Border.all(color: SgColors.ink, width: 2) : null,
        ),
        child: widget.child,
      ),
    );
  }
}
