import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

/// 首页数据加载动画视图（无遮挡居中糖葫芦串逐颗点亮动画）
class HomeLoadingView extends StatefulWidget {
  const HomeLoadingView({
    super.key,
    this.loadingMessage,
    this.loadingHint,
    this.television = false,
  });

  final String? loadingMessage;
  final String? loadingHint;
  final bool television;

  @override
  State<HomeLoadingView> createState() => _HomeLoadingViewState();
}

class _HomeLoadingViewState extends State<HomeLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final stickColor = isDark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final unlitColor = isDark
        ? AppColors.darkSurfaceHighest
        : AppColors.lightSurfaceHigh;
    final unlitBorderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              key: const ValueKey('home-loading-hawthorn'),
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  size: Size(
                    widget.television ? 92 : 76,
                    widget.television ? 104 : 88,
                  ),
                  painter: _TanghuluPainter(
                    progress: _controller.value,
                    stickColor: stickColor,
                    unlitColor: unlitColor,
                    unlitBorderColor: unlitBorderColor,
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Text(
              widget.loadingMessage ?? '正在加载精选短剧...',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: widget.television ? 18 : 15,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.loadingHint ?? '正在连接短剧数据源，请稍候片刻',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: widget.television ? 14.5 : 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TanghuluPainter extends CustomPainter {
  const _TanghuluPainter({
    required this.progress,
    required this.stickColor,
    required this.unlitColor,
    required this.unlitBorderColor,
  });

  final double progress;
  final Color stickColor;
  final Color unlitColor;
  final Color unlitBorderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 88.0;
    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.rotate(0.20); // 微右倾，呈现手持糖葫芦的自然姿态

    // 1. 竹签（贯穿四颗山楂果并向下方延伸出手柄）
    final stickPaint = Paint()
      ..color = stickColor
      ..strokeWidth = 2.6 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(0, -39 * s),
      Offset(0, 39 * s),
      stickPaint,
    );

    // 2. 四颗糖葫芦果（从下到上序号 0..3，逐颗点亮后整体闪耀，循环末尾柔缓暗下）
    const count = 4;
    final centersY = [14.5 * s, 0.5 * s, -13.5 * s, -27.5 * s];
    final radius = 7.4 * s;

    // 末尾全亮保持与微淡出阶段 [0.80 -> 1.0]
    final fadeOut = progress > 0.86
        ? (1.0 - (progress - 0.86) / 0.14).clamp(0.0, 1.0)
        : 1.0;

    for (var i = 0; i < count; i++) {
      final start = i * 0.18;
      final raw = ((progress - start) / 0.16).clamp(0.0, 1.0);
      final lit = Curves.easeOutCubic.transform(raw) * fadeOut;
      final center = Offset(0, centersY[i]);

      // 点亮瞬间轻微回弹脉冲
      final pop = raw > 0 && raw < 1.0
          ? math.sin(raw * math.pi) * 0.16
          : 0.0;
      final r = radius * (1.0 + pop * fadeOut);

      // 柔和品牌赤红光晕
      if (lit > 0.05) {
        canvas.drawCircle(
          center,
          r * 1.48,
          Paint()
            ..color = AppColors.hongguoRed.withValues(alpha: 0.24 * lit)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * s),
        );
      }

      // 基础未点亮底圆
      canvas.drawCircle(center, r, Paint()..color = unlitColor);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = unlitBorderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * s,
      );

      // 点亮后的糖衣赤红渐变球体
      if (lit > 0.01) {
        final rect = Rect.fromCircle(center: center, radius: r);
        final litPaint = Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.32, -0.35),
            radius: 0.95,
            colors: [
              AppColors.hongguoRedLight.withValues(alpha: lit),
              AppColors.hongguoRed.withValues(alpha: lit),
              AppColors.hongguoOrange.withValues(alpha: lit),
            ],
            stops: const [0.0, 0.65, 1.0],
          ).createShader(rect);
        canvas.drawCircle(center, r, litPaint);

        // 晶莹糖衣高光点
        canvas.drawCircle(
          Offset(center.dx - r * 0.34, center.dy - r * 0.34),
          1.9 * s,
          Paint()..color = AppColors.white.withValues(alpha: 0.78 * lit),
        );
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TanghuluPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.stickColor != stickColor ||
      oldDelegate.unlitColor != unlitColor ||
      oldDelegate.unlitBorderColor != unlitBorderColor;
}
