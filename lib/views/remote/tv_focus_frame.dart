import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

BoxDecoration _buildTvFocusDecoration(
  BuildContext context, {
  required BoxShape shape,
  required double borderRadius,
  required double borderWidth,
  required bool highContrast,
  Color? focusColor,
}) {
  final scheme = Theme.of(context).colorScheme;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final ringColor =
      focusColor ??
      (highContrast
          ? (isDark ? AppColors.white : AppColors.black85)
          : scheme.primary);

  return BoxDecoration(
    shape: shape,
    borderRadius: shape == BoxShape.circle
        ? null
        : BorderRadius.circular(borderRadius),
    color: ringColor.withValues(alpha: highContrast ? 0.14 : 0.10),
    border: Border.all(color: ringColor, width: borderWidth),
    boxShadow: [
      BoxShadow(
        color: scheme.primary.withValues(alpha: 0.32),
        blurRadius: 8,
      ),
    ],
  );
}

void _scrollFocusedIntoView(BuildContext context, bool Function() stillFocused) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted || !stillFocused()) return;
    if (Scrollable.maybeOf(context) == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  });
}

class TvFocusHighlight extends StatefulWidget {
  const TvFocusHighlight({
    super.key,
    required this.child,
    this.borderRadius = 12,
    this.shape = BoxShape.rectangle,
    this.borderWidth = 3,
    this.highContrast = false,
    this.ensureVisible = true,
    this.focusColor,
    this.onFocusChange,
  });

  final Widget child;
  final double borderRadius;
  final BoxShape shape;
  final double borderWidth;
  final bool highContrast;
  final bool ensureVisible;
  final Color? focusColor;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<TvFocusHighlight> createState() => _TvFocusHighlightState();
}

class _TvFocusHighlightState extends State<TvFocusHighlight> {
  bool _focused = false;

  void _handleFocusChange(bool focused) {
    if (_focused != focused) {
      setState(() => _focused = focused);
    }
    widget.onFocusChange?.call(focused);
    if (focused && widget.ensureVisible) {
      _scrollFocusedIntoView(context, () => mounted && _focused);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      descendantsAreFocusable: true,
      onFocusChange: _handleFocusChange,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (_focused)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: _buildTvFocusDecoration(
                    context,
                    shape: widget.shape,
                    borderRadius: widget.borderRadius,
                    borderWidth: widget.borderWidth,
                    highContrast: widget.highContrast,
                    focusColor: widget.focusColor,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class TvFocusableControl extends StatefulWidget {
  const TvFocusableControl({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.borderRadius = 12,
    this.shape = BoxShape.rectangle,
    this.borderWidth = 3,
    this.highContrast = false,
    this.ensureVisible = true,
    this.focusColor,
    this.semanticLabel,
    this.onFocusChange,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final double borderRadius;
  final BoxShape shape;
  final double borderWidth;
  final bool highContrast;
  final bool ensureVisible;
  final Color? focusColor;
  final String? semanticLabel;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<TvFocusableControl> createState() => _TvFocusableControlState();
}

class _TvFocusableControlState extends State<TvFocusableControl> {
  bool _focused = false;

  void _handleFocusChange(bool focused) {
    if (_focused != focused) {
      setState(() => _focused = focused);
    }
    widget.onFocusChange?.call(focused);
    if (focused && widget.ensureVisible) {
      _scrollFocusedIntoView(context, () => mounted && _focused);
    }
  }

  @override
  Widget build(BuildContext context) {
    final interactive =
        widget.enabled && (widget.onTap != null || widget.onLongPress != null);

    Widget content = Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        if (_focused)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: _buildTvFocusDecoration(
                  context,
                  shape: widget.shape,
                  borderRadius: widget.borderRadius,
                  borderWidth: widget.borderWidth,
                  highContrast: widget.highContrast,
                  focusColor: widget.focusColor,
                ),
              ),
            ),
          ),
      ],
    );

    content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? widget.onTap : null,
      onLongPress: widget.enabled ? widget.onLongPress : null,
      child: content,
    );

    if (widget.semanticLabel != null) {
      content = Semantics(
        button: true,
        enabled: interactive,
        focused: _focused,
        label: widget.semanticLabel,
        child: content,
      );
    }

    return FocusableActionDetector(
      enabled: interactive,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: _handleFocusChange,
      mouseCursor: interactive
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (widget.enabled) {
              widget.onTap?.call();
            }
            return null;
          },
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) {
            if (widget.enabled) {
              widget.onTap?.call();
            }
            return null;
          },
        ),
      },
      child: content,
    );
  }
}
