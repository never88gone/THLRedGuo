import 'dart:io';

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

class OfflinePlayerBottomBar extends StatelessWidget {
  const OfflinePlayerBottomBar({
    super.key,
    required this.currentPos,
    required this.totalDur,
    required this.isPlaying,
    required this.isSeeking,
    required this.seekPositionMs,
    required this.isFullScreen,
    required this.episodeCount,
    required this.onSeekStart,
    required this.onSeekChanged,
    required this.onSeekEnd,
    required this.onPlayPause,
    required this.onReplay10,
    required this.onForward10,
    required this.onShowEpisodes,
    required this.onToggleFullScreen,
    this.speed = 1.0,
    this.onShowSpeed,
  });

  final Duration currentPos;
  final Duration totalDur;
  final bool isPlaying;
  final bool isSeeking;
  final double seekPositionMs;
  final bool isFullScreen;
  final int episodeCount;
  final VoidCallback onSeekStart;
  final ValueChanged<double> onSeekChanged;
  final ValueChanged<double> onSeekEnd;
  final VoidCallback onPlayPause;
  final VoidCallback onReplay10;
  final VoidCallback onForward10;
  final VoidCallback onShowEpisodes;
  final VoidCallback onToggleFullScreen;
  final double speed;
  final VoidCallback? onShowSpeed;

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = totalDur.inMilliseconds.toDouble();
    final currentMs = isSeeking
        ? seekPositionMs
        : currentPos.inMilliseconds.toDouble().clamp(0.0, totalMs > 0 ? totalMs : 0.0);

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [AppColors.black80, AppColors.transparent],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text(
                      _formatDuration(Duration(milliseconds: currentMs.toInt())),
                      style: const TextStyle(color: AppColors.white70, fontSize: 12),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: AppColors.hongguoRed,
                          inactiveTrackColor: AppColors.white24,
                          thumbColor: AppColors.hongguoRed,
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        ),
                        child: Slider(
                          value: totalMs > 0 ? currentMs.clamp(0.0, totalMs) : 0.0,
                          min: 0.0,
                          max: totalMs > 0 ? totalMs : 1.0,
                          onChangeStart: (_) => onSeekStart(),
                          onChanged: onSeekChanged,
                          onChangeEnd: onSeekEnd,
                        ),
                      ),
                    ),
                    Text(
                      _formatDuration(totalDur),
                      style: const TextStyle(color: AppColors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final desktop =
                        Platform.isMacOS ||
                        Platform.isWindows ||
                        Platform.isLinux;
                    final compact = constraints.maxWidth < 380;
                    final fullscreenLabel = isFullScreen
                        ? '退出全屏'
                        : (desktop ? '桌面全屏' : '全屏');
                    final fullscreenTooltip = isFullScreen
                        ? (desktop ? '退出桌面全屏' : '退出全屏')
                        : (desktop ? '桌面全屏' : '全屏播放');

                    return Row(
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: AppColors.white,
                                size: 30,
                              ),
                              onPressed: onPlayPause,
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.replay_10_rounded,
                                color: AppColors.white,
                              ),
                              tooltip: '后退 10 秒',
                              onPressed: onReplay10,
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.forward_10_rounded,
                                color: AppColors.white,
                              ),
                              tooltip: '快进 10 秒',
                              onPressed: onForward10,
                            ),
                          ],
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (episodeCount > 1)
                                    TextButton.icon(
                                      key: const ValueKey(
                                        'offline-episodes-btn',
                                      ),
                                      onPressed: onShowEpisodes,
                                      icon: const Icon(
                                        Icons.video_library_outlined,
                                        color: AppColors.white,
                                        size: 18,
                                      ),
                                      label: Text(
                                        '选集 ($episodeCount)',
                                        style: const TextStyle(
                                          color: AppColors.white,
                                        ),
                                      ),
                                    ),
                                  if (onShowSpeed != null)
                                    TextButton.icon(
                                      key: const ValueKey('offline-speed-btn'),
                                      onPressed: onShowSpeed,
                                      icon: Icon(
                                        Icons.speed_rounded,
                                        color: speed != 1.0
                                            ? AppColors.hongguoRed
                                            : AppColors.white,
                                        size: 18,
                                      ),
                                      label: Text(
                                        speed == 1.0 ? '倍速' : '${speed}x',
                                        style: TextStyle(
                                          color: speed != 1.0
                                              ? AppColors.hongguoRed
                                              : AppColors.white,
                                          fontWeight: speed != 1.0
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  Tooltip(
                                    message: fullscreenTooltip,
                                    child: TextButton.icon(
                                      key: const ValueKey(
                                        'offline-fullscreen-btn',
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppColors.white,
                                        backgroundColor: isFullScreen
                                            ? AppColors.hongguoRed.withValues(
                                                alpha: 0.85,
                                              )
                                            : AppColors.whiteWithAlpha(0.14),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: compact ? 8 : 12,
                                          vertical: 6,
                                        ),
                                        minimumSize: const Size(40, 36),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                        ),
                                      ),
                                      onPressed: onToggleFullScreen,
                                      icon: Icon(
                                        isFullScreen
                                            ? Icons.fullscreen_exit_rounded
                                            : Icons.fullscreen_rounded,
                                        size: 20,
                                      ),
                                      label: Text(
                                        fullscreenLabel,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
