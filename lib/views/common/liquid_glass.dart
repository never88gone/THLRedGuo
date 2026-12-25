import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

enum LiquidGlassVariant { surface, elevated, capsule, overlay, accent }

class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.variant = LiquidGlassVariant.surface,
    this.borderRadius = 20,
    this.customBorderRadius,
    this.padding,
    this.margin,
    this.blurSigma,
    this.enableBlur = true,
    this.showGloss = false,
    this.showShadow = true,
    this.borderWidth,
    this.borderColor,
    this.tintColor,
    this.width,
    this.height,
    this.alignment,
  });

  final Widget child;
  final LiquidGlassVariant variant;
  final double borderRadius;
  final BorderRadius? customBorderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? blurSigma;
  final bool enableBlur;
  final bool showGloss;
  final bool showShadow;
  final double? borderWidth;
  final Color? borderColor;
  final Color? tintColor;
  final double? width;
  final double? height;
  final AlignmentGeometry? alignment;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedRadius =
        customBorderRadius ?? BorderRadius.circular(borderRadius);
    final sigma =
        blurSigma ??
        switch (variant) {
          LiquidGlassVariant.elevated => 24.0,
          LiquidGlassVariant.capsule => 20.0,
          LiquidGlassVariant.overlay => 22.0,
          LiquidGlassVariant.accent => 18.0,
          LiquidGlassVariant.surface => 16.0,
        };
    final effectiveBorderWidth =
        borderWidth ??
        switch (variant) {
          LiquidGlassVariant.elevated => 0.7,
          LiquidGlassVariant.capsule => 0.65,
          LiquidGlassVariant.overlay => 0.65,
          LiquidGlassVariant.accent => 0.7,
          LiquidGlassVariant.surface => 0.6,
        };

    final fillGradient = _fillGradient(isDark);
    final rimColors = _rimColors(isDark);
    final glossColor = _glossColor(isDark);
    final shadows = showShadow ? _shadows(isDark) : const <BoxShadow>[];

    Widget glassBody = CustomPaint(
      foregroundPainter: _LiquidGlassRimPainter(
        borderRadius: resolvedRadius,
        borderWidth: effectiveBorderWidth,
        rimColors: borderColor != null
            ? [borderColor!, borderColor!.withValues(alpha: 0.45), borderColor!]
            : rimColors,
        glossColor: showGloss ? glossColor : AppColors.transparent,
      ),
      child: Container(
        width: width,
        height: height,
        alignment: alignment,
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: resolvedRadius,
          gradient: tintColor == null ? fillGradient : null,
          color: tintColor,
        ),
        child: child,
      ),
    );

    if (enableBlur && sigma > 0) {
      glassBody = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: glassBody,
      );
    }

    Widget result = ClipRRect(borderRadius: resolvedRadius, child: glassBody);

    if (shadows.isNotEmpty) {
      result = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: resolvedRadius,
          boxShadow: shadows,
        ),
        child: result,
      );
    }

    if (margin != null) {
      result = Padding(padding: margin!, child: result);
    }
    return result;
  }

  LinearGradient _fillGradient(bool isDark) {
    final (top, bottom) = switch (variant) {
      LiquidGlassVariant.elevated =>
        isDark
            ? (
                AppColors.glassElevatedDarkTop,
                AppColors.glassElevatedDarkBottom,
              )
            : (
                AppColors.glassElevatedLightTop,
                AppColors.glassElevatedLightBottom,
              ),
      LiquidGlassVariant.capsule =>
        isDark
            ? (AppColors.glassCapsuleDarkTop, AppColors.glassCapsuleDarkBottom)
            : (
                AppColors.glassCapsuleLightTop,
                AppColors.glassCapsuleLightBottom,
              ),
      LiquidGlassVariant.overlay => (
        AppColors.glassOverlayTop,
        AppColors.glassOverlayBottom,
      ),
      LiquidGlassVariant.accent =>
        isDark
            ? (AppColors.glassAccentTop, AppColors.glassAccentBottom)
            : (AppColors.glassAccentLightTop, AppColors.glassAccentLightBottom),
      LiquidGlassVariant.surface =>
        isDark
            ? (AppColors.glassSurfaceDarkTop, AppColors.glassSurfaceDarkBottom)
            : (
                AppColors.glassSurfaceLightTop,
                AppColors.glassSurfaceLightBottom,
              ),
    };
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [top, bottom],
    );
  }

  List<Color> _rimColors(bool isDark) => switch (variant) {
    LiquidGlassVariant.overlay => const [
      AppColors.glassRimOverlayTop,
      AppColors.glassRimOverlayMid,
      AppColors.glassRimOverlayBottom,
    ],
    LiquidGlassVariant.accent => const [
      AppColors.glassRimAccentTop,
      AppColors.glassRimAccentBottom,
      AppColors.glassRimAccentTop,
    ],
    _ =>
      isDark
          ? const [
              AppColors.glassRimDarkTop,
              AppColors.glassRimDarkMid,
              AppColors.glassRimDarkBottom,
            ]
          : const [
              AppColors.glassRimLightTop,
              AppColors.glassRimLightMid,
              AppColors.glassRimLightBottom,
            ],
  };

  Color _glossColor(bool isDark) => switch (variant) {
    LiquidGlassVariant.overlay => AppColors.glassGlossOverlay,
    LiquidGlassVariant.accent => AppColors.glassGlossDark,
    _ => isDark ? AppColors.glassGlossDark : AppColors.glassGlossLight,
  };

  List<BoxShadow> _shadows(bool isDark) => switch (variant) {
    LiquidGlassVariant.elevated => [
      BoxShadow(
        color: isDark ? AppColors.glassShadowDark : AppColors.glassShadowLight,
        blurRadius: isDark ? 20 : 18,
        spreadRadius: -4,
        offset: const Offset(0, 8),
      ),
    ],
    LiquidGlassVariant.capsule => [
      BoxShadow(
        color: isDark ? AppColors.glassShadowDark : AppColors.glassShadowLight,
        blurRadius: isDark ? 14 : 12,
        spreadRadius: -4,
        offset: const Offset(0, 4),
      ),
    ],
    LiquidGlassVariant.accent => const [],
    LiquidGlassVariant.overlay => const [
      BoxShadow(
        color: AppColors.black25,
        blurRadius: 16,
        spreadRadius: -4,
        offset: Offset(0, 4),
      ),
    ],
    LiquidGlassVariant.surface => const [],
  };
}

class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.borderWidth,
    required this.rimColors,
    required this.glossColor,
  });

  final BorderRadius borderRadius;
  final double borderWidth;
  final List<Color> rimColors;
  final Color glossColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final inset = borderWidth / 2;
    final rrect = borderRadius.toRRect(rect).deflate(inset);

    if (glossColor.a > 0 && size.height > 12) {
      final glossHeight = (size.height * 0.42).clamp(6.0, 26.0);
      final glossRect = Rect.fromLTWH(0, 0, size.width, glossHeight);
      final glossPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [glossColor, glossColor.withValues(alpha: 0)],
        ).createShader(glossRect);
      canvas.save();
      canvas.clipRRect(borderRadius.toRRect(rect));
      canvas.drawRect(glossRect, glossPaint);
      canvas.restore();
    }

    if (borderWidth > 0) {
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: rimColors,
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.borderWidth != borderWidth ||
      oldDelegate.glossColor != glossColor ||
      oldDelegate.rimColors != rimColors;
}

class LiquidGlassAmbientBackdrop extends StatelessWidget {
  const LiquidGlassAmbientBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? AppColors.glassAmbientBaseDark
        : AppColors.glassAmbientBaseLight;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(color: baseColor),
          ),
        ),
        child,
      ],
    );
  }
}

Future<T?> showLiquidGlassModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: AppColors.transparent,
    elevation: 0,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: LiquidGlass(
        variant: LiquidGlassVariant.elevated,
        customBorderRadius: const BorderRadius.vertical(
          top: Radius.circular(28),
        ),
        child: builder(ctx),
      ),
    ),
  );
}
