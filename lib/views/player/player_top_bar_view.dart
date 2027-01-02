import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/liquid_glass.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

/// 播放器顶部应用与返回栏（符合手机端与桌面端交互规范）
class PlayerTopBarView extends StatelessWidget {
  const PlayerTopBarView({
    super.key,
    required this.title,
    required this.fullscreen,
    required this.compact,
    required this.onBack,
    required this.onFullscreen,
    this.onCast,
    this.casting = false,
    this.onSynopsis,
    this.onDownload,
    this.applySafeArea,
  });

  final String title;
  final bool fullscreen;
  final bool compact;
  final VoidCallback onBack;
  final VoidCallback onFullscreen;
  final VoidCallback? onCast;
  final bool casting;
  final VoidCallback? onSynopsis;
  final VoidCallback? onDownload;
  final bool? applySafeArea;

  Widget _iconButton({
    Key? key,
    required String tooltip,
    required VoidCallback onPressed,
    required IconData icon,
    bool highlighted = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: LiquidGlass(
      variant: highlighted
          ? LiquidGlassVariant.accent
          : LiquidGlassVariant.overlay,
      borderRadius: 999,
      blurSigma: 14,
      showShadow: false,
      tintColor: highlighted ? AppColors.hongguoRed : null,
      borderColor: highlighted ? AppColors.transparent : null,
      child: IconButton(
        key: key,
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.white, size: 20),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final useSafeArea = applySafeArea ?? fullscreen;
    final mediaPadding = useSafeArea
        ? MediaQuery.paddingOf(context)
        : EdgeInsets.zero;
    final topPadding = mediaPadding.top;
    final double extraTop = topPadding > 0
        ? (topPadding + (compact ? 4.0 : 8.0))
        : (compact ? 8.0 : 8.0);
    final double leftPadding = mediaPadding.left + 8.0;
    final double rightPadding =
        mediaPadding.right +
        8.0 +
        WindowsWindowTitleBar.topRightInsetOf(context);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(
          top: extraTop,
          left: leftPadding,
          right: rightPadding,
        ),
        child: Row(
          children: [
            _iconButton(
              tooltip: fullscreen ? '退出全屏' : '返回',
              onPressed: fullscreen ? onFullscreen : onBack,
              icon: fullscreen
                  ? Icons.arrow_back_rounded
                  : Icons.arrow_back_ios_new_rounded,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.white,
                  shadows: [Shadow(blurRadius: 6, color: AppColors.black)],
                ),
              ),
            ),
            if (onSynopsis != null)
              _iconButton(
                key: const ValueKey('player-synopsis-button'),
                tooltip: '剧集简介',
                onPressed: onSynopsis!,
                icon: Icons.info_outline_rounded,
              ),
            if (onDownload != null)
              _iconButton(
                key: const ValueKey('player-download-button'),
                tooltip: '下载选集',
                onPressed: onDownload!,
                icon: Icons.download_rounded,
              ),
            if (onCast != null)
              _iconButton(
                key: const ValueKey('player-cast-button'),
                tooltip: casting ? '正在投屏' : '投屏',
                onPressed: onCast!,
                highlighted: casting,
                icon: casting
                    ? Icons.cast_connected_rounded
                    : Icons.cast_rounded,
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
