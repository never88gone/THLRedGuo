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
    this.showGloss = true,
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
          LiquidGlassVariant.elevated => 1.0,
          LiquidGlassVariant.capsule => 1.0,
          LiquidGlassVariant.overlay => 0.9,
          LiquidGlassVariant.accent => 1.1,
          LiquidGlassVariant.surface => 0.85,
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
        blurRadius: isDark ? 28 : 22,
        spreadRadius: -2,
        offset: const Offset(0, 10),
      ),
    ],
    LiquidGlassVariant.capsule => [
      BoxShadow(
        color: isDark ? AppColors.glassShadowDark : AppColors.glassShadowLight,
        blurRadius: isDark ? 20 : 14,
        spreadRadius: -2,
        offset: const Offset(0, 6),
      ),
    ],
    LiquidGlassVariant.accent => const [
      BoxShadow(
        color: AppColors.shadowPillGlow,
        blurRadius: 14,
        spreadRadius: -2,
        offset: Offset(0, 4),
      ),
    ],
    LiquidGlassVariant.overlay => const [
      BoxShadow(
        color: AppColors.black38,
        blurRadius: 20,
        spreadRadius: -2,
        offset: Offset(0, 6),
      ),
    ],
    LiquidGlassVariant.surface => [
      BoxShadow(
        color: isDark ? AppColors.black30 : AppColors.glassShadowLight,
        blurRadius: isDark ? 16 : 12,
        spreadRadius: -2,
        offset: const Offset(0, 4),
      ),
    ],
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
    final warmColor = isDark
        ? AppColors.glassAmbientWarmDark
        : AppColors.glassAmbientWarmLight;
    final coolColor = isDark
        ? AppColors.glassAmbientCoolDark
        : AppColors.glassAmbientCoolLight;
    final softColor = isDark
        ? AppColors.glassAmbientSoftDark
        : AppColors.glassAmbientSoftLight;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(color: baseColor),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.88, -0.82),
                          radius: 0.95,
                          colors: [warmColor, AppColors.transparent],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.85, 0.65),
                          radius: 1.05,
                          colors: [coolColor, AppColors.transparent],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.2, -0.65),
                          radius: 0.8,
                          colors: [softColor, AppColors.transparent],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
