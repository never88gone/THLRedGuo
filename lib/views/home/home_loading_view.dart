import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/widgets.dart';

/// 首页数据加载动画视图（拟真短剧网格扫光骨架屏 + 居中律动胶囊徽章）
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
      duration: const Duration(milliseconds: 1450),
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
    final baseCardColor = isDark
        ? AppColors.darkCard
        : AppColors.lightSurface;
    final skeletonSurface = isDark
        ? AppColors.darkSurfaceHighest
        : AppColors.lightSurfaceHigh;
    final skeletonHighlight = isDark
        ? AppColors.darkBorder
        : AppColors.lightSurface;
    final skeletonBorder = isDark
        ? AppColors.darkBorderSubtle
        : AppColors.lightBorderSubtle;
    final badgeBg = isDark
        ? AppColors.darkSurfaceElevated.withValues(alpha: 0.94)
        : AppColors.lightSurface.withValues(alpha: 0.95);
    final badgeBorder = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorderSubtle;

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = widget.television
            ? 18.0
            : (constraints.maxWidth < 600 ? 16.0 : 24.0);
        final availableWidth = math.max(
          120.0,
          constraints.maxWidth - 2 * padding,
        );
        final columns = widget.television
            ? ((constraints.maxWidth - 36) / 150).floor().clamp(1, 8)
            : (availableWidth < 600
                  ? 3
                  : (availableWidth / 180).floor().clamp(4, 9));
        final spacing = widget.television
            ? 14.0
            : (availableWidth < 600 ? 10.0 : 18.0);
        final tileWidth = (availableWidth - (columns - 1) * spacing) / columns;
        final delegate = widget.television
            ? SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 14,
                crossAxisSpacing: spacing,
                mainAxisExtent: DramaTile.extentFor(context, tileWidth - 14) + 14,
              )
            : dramaGridDelegate(context, availableWidth);
        final itemCount = columns * 3;

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final sweep = -0.75 + t * 2.5;
            final pulseScale = 1.0 + 0.34 * t;
            final pulseOpacity = (1.0 - t).clamp(0.0, 1.0) * 0.38;
            final shuttlePos =
                0.5 - 0.5 * math.cos(t * 2 * math.pi); // 0 -> 1 -> 0

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. 底层扫光骨架网格（严密对齐真实短剧卡片比例）
                IgnorePointer(
                  child: ClipRect(
                    child: GridView.builder(
                      key: const ValueKey('home-loading-skeleton-grid'),
                      padding: EdgeInsets.fromLTRB(padding, 4, padding, 16),
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: delegate,
                      itemCount: itemCount,
                      itemBuilder: (_, index) {
                        final phase = (t + (index % columns) * 0.08 +
                                (index ~/ columns) * 0.12) %
                            1.0;
                        final breathe =
                            0.82 + 0.18 * math.sin(phase * math.pi);
                        return Opacity(
                          opacity: 0.72 * breathe,
                          child: _SkeletonDramaCard(
                            sweep: sweep,
                            cardColor: baseCardColor,
                            surfaceColor: skeletonSurface,
                            highlightColor: skeletonHighlight,
                            borderColor: skeletonBorder,
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // 2. 底部渐隐遮罩，增强居中加载提示层次感
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.14),
                        radius: 0.9,
                        colors: [
                          theme.scaffoldBackgroundColor.withValues(alpha: 0.56),
                          theme.scaffoldBackgroundColor.withValues(alpha: 0.12),
                          AppColors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. 居中悬浮品牌动效加载胶囊
                Align(
                  alignment: const Alignment(0, -0.14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Container(
                      key: const ValueKey('home-loading-card'),
                      constraints: const BoxConstraints(maxWidth: 280),
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: badgeBorder),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.hongguoRed.withValues(
                              alpha: isDark ? 0.16 : 0.09,
                            ),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                          BoxShadow(
                            color: AppColors.black.withValues(
                              alpha: isDark ? 0.45 : 0.08,
                            ),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 60,
                            height: 60,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Transform.scale(
                                  scale: pulseScale,
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.hongguoRed.withValues(
                                          alpha: pulseOpacity,
                                        ),
                                        width: 2.2,
                                      ),
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        AppColors.hongguoRedLight,
                                        AppColors.hongguoRed,
                                        AppColors.hongguoOrange,
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.hongguoRed.withValues(
                                          alpha: 0.35,
                                        ),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: List.generate(4, (barIndex) {
                                      final wave = math.sin(
                                        t * 2 * math.pi + barIndex * 0.9,
                                      );
                                      final barHeight = 8.0 + (wave + 1) * 5.0;
                                      return Container(
                                        width: 3,
                                        height: barHeight,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1.4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.white,
                                          borderRadius:
                                              BorderRadius.circular(2),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            widget.loadingMessage ?? '正在加载精选短剧...',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: widget.television ? 17 : 15,
                              fontWeight: FontWeight.w700,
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
                              fontSize: widget.television ? 14 : 12.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 14),
                          _ShuttleTrackBar(
                            progress: shuttlePos,
                            trackColor: skeletonSurface,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _SkeletonDramaCard extends StatelessWidget {
  const _SkeletonDramaCard({
    required this.sweep,
    required this.cardColor,
    required this.surfaceColor,
    required this.highlightColor,
    required this.borderColor,
  });

  final double sweep;
  final Color cardColor;
  final Color surfaceColor;
  final Color highlightColor;
  final Color borderColor;

  LinearGradient _shimmerGradient() {
    return LinearGradient(
      begin: Alignment(sweep - 0.65, -0.35),
      end: Alignment(sweep + 0.65, 0.35),
      colors: [surfaceColor, highlightColor, surfaceColor],
      stops: const [0.0, 0.5, 1.0],
    );
  }

  @override
  Widget build(BuildContext context) {
    final gradient = _shimmerGradient();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 0.8),
              gradient: gradient,
            ),
          ),
        ),
        const SizedBox(height: 8),
        FractionallySizedBox(
          widthFactor: 0.84,
          child: Container(
            height: 12,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              gradient: gradient,
            ),
          ),
        ),
        const SizedBox(height: 6),
        FractionallySizedBox(
          widthFactor: 0.48,
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              gradient: gradient,
            ),
          ),
        ),
      ],
    );
  }
}

class _ShuttleTrackBar extends StatelessWidget {
  const _ShuttleTrackBar({
    required this.progress,
    required this.trackColor,
  });

  final double progress;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    const trackWidth = 136.0;
    const indicatorWidth = 46.0;
    final left = (trackWidth - indicatorWidth) * progress.clamp(0.0, 1.0);
    return Container(
      width: trackWidth,
      height: 4,
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: 0,
            bottom: 0,
            width: indicatorWidth,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                gradient: const LinearGradient(
                  colors: [
                    AppColors.hongguoRed,
                    AppColors.hongguoRedLight,
                    AppColors.hongguoAmber,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
