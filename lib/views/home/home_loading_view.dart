import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

/// 首页数据加载动画视图（居中简约小人走动循环动画，无遮挡浮层）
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
      duration: const Duration(milliseconds: 900),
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
    final bodyColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;
    final backLimbColor = isDark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final groundColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              key: const ValueKey('home-loading-walker'),
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  size: Size(
                    widget.television ? 136 : 112,
                    widget.television ? 100 : 84,
                  ),
                  painter: _WalkingCharacterPainter(
                    progress: _controller.value,
                    bodyColor: bodyColor,
                    backLimbColor: backLimbColor,
                    accentColor: AppColors.hongguoRed,
                    accentLightColor: AppColors.hongguoRedLight,
                    groundColor: groundColor,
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

class _WalkingCharacterPainter extends CustomPainter {
  const _WalkingCharacterPainter({
    required this.progress,
    required this.bodyColor,
    required this.backLimbColor,
    required this.accentColor,
    required this.accentLightColor,
    required this.groundColor,
  });

  final double progress;
  final Color bodyColor;
  final Color backLimbColor;
  final Color accentColor;
  final Color accentLightColor;
  final Color groundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 84.0;
    final phase = progress * 2 * math.pi;
    final groundY = size.height - 10 * s;
    final centerX = size.width * 0.5;

    // 1. 地面与向后滑移的步频短线，呈现真实前行位移感
    final groundPaint = Paint()
      ..color = groundColor
      ..strokeWidth = 1.6 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(centerX - 42 * s, groundY),
      Offset(centerX + 42 * s, groundY),
      groundPaint,
    );

    final stepDashPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.45)
      ..strokeWidth = 2.0 * s
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final offset = (progress + i / 3.0) % 1.0;
      final dashX = centerX + 34 * s - offset * 68 * s;
      final alpha = math.sin(offset * math.pi).clamp(0.0, 1.0);
      stepDashPaint.color = accentColor.withValues(alpha: 0.55 * alpha);
      canvas.drawLine(
        Offset(dashX, groundY + 4.5 * s),
        Offset(dashX - 7 * s, groundY + 4.5 * s),
        stepDashPaint,
      );
    }

    // 2. 步态上下起伏 & 前倾重心
    final bounce = (1.0 - math.cos(phase * 2)) * 1.8 * s;
    final hip = Offset(centerX, groundY - 24 * s - bounce);
    final shoulder = Offset(centerX + 2.5 * s, hip.dy - 19 * s);
    final headCenter = Offset(shoulder.dx + 2 * s, shoulder.dy - 11.5 * s);

    // 脚下随起伏轻微缩放的投影
    final shadowScale = 1.0 - bounce / (12 * s);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centerX, groundY + 1.5 * s),
        width: 24 * s * shadowScale,
        height: 4.2 * s * shadowScale,
      ),
      Paint()..color = groundColor.withValues(alpha: 0.35),
    );

    void drawLeg(double legPhase, Color color) {
      final swing = math.sin(legPhase);
      final lift = math.max(0.0, -math.cos(legPhase));
      final knee = Offset(
        hip.dx + swing * 8.5 * s + lift * 3.0 * s,
        hip.dy + 12.0 * s - lift * 3.5 * s,
      );
      final footLift = math.max(0.0, math.sin(legPhase - 0.8));
      final foot = Offset(
        hip.dx + swing * 15.5 * s - (swing < 0 ? 2.0 * s : 0),
        (groundY - 1.5 * s - footLift * 6.5 * s).clamp(hip.dy + 14 * s, groundY - 1.2 * s),
      );
      final legPaint = Paint()
        ..color = color
        ..strokeWidth = 4.6 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(hip.dx, hip.dy)
        ..lineTo(knee.dx, knee.dy)
        ..lineTo(foot.dx, foot.dy);
      canvas.drawPath(path, legPaint);
      // 小红鞋尖点缀
      canvas.drawLine(
        foot,
        Offset(foot.dx + 4.5 * s, foot.dy),
        Paint()
          ..color = accentColor
          ..strokeWidth = 4.4 * s
          ..strokeCap = StrokeCap.round,
      );
    }

    void drawArm(double armPhase, Color color) {
      final swing = math.sin(armPhase);
      final elbow = Offset(
        shoulder.dx + swing * 7.5 * s,
        shoulder.dy + 9.5 * s,
      );
      final hand = Offset(
        elbow.dx + swing * 5.0 * s + 3.5 * s,
        elbow.dy + 7.5 * s - math.max(0.0, swing) * 2.5 * s,
      );
      final armPaint = Paint()
        ..color = color
        ..strokeWidth = 3.8 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..lineTo(elbow.dx, elbow.dy)
        ..lineTo(hand.dx, hand.dy);
      canvas.drawPath(path, armPaint);
    }

    // 后侧手脚（稍微减弱色阶体现前后层次）
    drawArm(phase, backLimbColor);
    drawLeg(phase + math.pi, backLimbColor);

    // 飘逸赤红小围巾（向后随步伐波动）
    final scarfWave = math.sin(phase * 2 - 0.6) * 3.5 * s;
    final scarfPath = Path()
      ..moveTo(shoulder.dx - 1 * s, shoulder.dy - 1 * s)
      ..quadraticBezierTo(
        shoulder.dx - 12 * s,
        shoulder.dy + 2 * s + scarfWave,
        shoulder.dx - 20 * s,
        shoulder.dy - 1.5 * s - scarfWave * 0.5,
      );
    canvas.drawPath(
      scarfPath,
      Paint()
        ..color = accentLightColor
        ..strokeWidth = 4.0 * s
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    // 躯干（微前倾活力赤红上衣）
    canvas.drawLine(
      shoulder,
      hip,
      Paint()
        ..color = accentColor
        ..strokeWidth = 7.4 * s
        ..strokeCap = StrokeCap.round,
    );

    // 头部与面朝右方的小眼睛
    canvas.drawCircle(
      headCenter,
      7.6 * s,
      Paint()..color = bodyColor,
    );
    canvas.drawCircle(
      Offset(headCenter.dx + 3.4 * s, headCenter.dy - 0.8 * s),
      1.2 * s,
      Paint()..color = accentColor,
    );
    // 头顶标志性赤红小帽檐
    final capPath = Path()
      ..moveTo(headCenter.dx - 6.8 * s, headCenter.dy - 3.5 * s)
      ..quadraticBezierTo(
        headCenter.dx,
        headCenter.dy - 11.0 * s,
        headCenter.dx + 7.5 * s,
        headCenter.dy - 3.2 * s,
      )
      ..lineTo(headCenter.dx + 10.5 * s, headCenter.dy - 2.6 * s)
      ..close();
    canvas.drawPath(capPath, Paint()..color = accentColor);

    // 前侧腿与手
    drawLeg(phase, bodyColor);
    drawArm(phase + math.pi, bodyColor);
  }

  @override
  bool shouldRepaint(covariant _WalkingCharacterPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.accentColor != accentColor;
}
