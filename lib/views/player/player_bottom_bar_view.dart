import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/utils/theme/app_shadows.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

/// 播放器底部控制层（进度条、清晰度、倍速、音量、画中画、全屏）
class PlayerBottomBarView extends StatelessWidget {
  const PlayerBottomBarView({
    super.key,
    required this.constraints,
    required this.fullscreen,
    required this.swipeEnabled,
    required this.enabled,
    required this.speed,
    required this.qualityLabel,
    required this.duration,
    required this.position,
    required this.buffered,
    required this.seekValue,
    required this.onSpeed,
    required this.onQuality,
    this.onFullscreen,
    this.desktopFullscreen = false,
    this.onDesktopFullscreen,
    required this.onSeekStart,
    required this.onSeekChange,
    required this.onSeekEnd,
    this.volume = 100.0,
    this.onVolumeChange,
    this.onToggleMute,
    this.showVolumeControl,
    this.onEpisodes,
    this.onComments,
    this.onPush,
    this.onPictureInPicture,
    this.pictureInPictureRequested = false,
    this.backgroundAudio = false,
    this.onToggleBackgroundAudio,
    this.onDismiss,
    this.showEpisodes = false,
  });

  final BoxConstraints constraints;
  final bool fullscreen;
  final bool swipeEnabled;
  final bool enabled;
  final bool pictureInPictureRequested;
  final bool backgroundAudio;
  final VoidCallback? onToggleBackgroundAudio;
  final VoidCallback? onFullscreen;
  final bool desktopFullscreen;
  final VoidCallback? onDesktopFullscreen;
  final VoidCallback? onDismiss;
  final double speed;
  final String qualityLabel;
  final double duration;
  final double position;
  final double buffered;
  final double? seekValue;
  final double volume;
  final ValueChanged<double>? onVolumeChange;
  final VoidCallback? onToggleMute;
  final bool? showVolumeControl;
  final VoidCallback onSpeed;
  final VoidCallback onQuality;
  final ValueChanged<double> onSeekStart;
  final ValueChanged<double> onSeekChange;
  final ValueChanged<double> onSeekEnd;
  final VoidCallback? onEpisodes;
  final bool showEpisodes;
  final VoidCallback? onComments;
  final VoidCallback? onPush;
  final VoidCallback? onPictureInPicture;

  Widget _toolButton({
    required BuildContext context,
    Key? key,
    required String tooltip,
    required Widget child,
    required VoidCallback? onPressed,
    double visualWidth = 36,
    bool selected = false,
    bool compact = false,
  }) {
    final isEnabled = onPressed != null;
    final foreground = selected
        ? AppColors.white
        : AppColors.whiteWithAlpha(isEnabled ? 0.92 : 0.36);
    final effectiveVisualWidth = compact && visualWidth > 44
        ? visualWidth - 4
        : visualWidth;
    final targetWidth = compact
        ? (effectiveVisualWidth < 40 ? 42.0 : effectiveVisualWidth + 4)
        : (effectiveVisualWidth < 40 ? 48.0 : effectiveVisualWidth + 8);

    return Tooltip(
      message: tooltip,
      child: TvFocusableControl(
        key: key,
        enabled: isEnabled,
        borderRadius: 18,
        highContrast: true,
        borderWidth: 2.5,
        semanticLabel: tooltip,
        onTap: onPressed,
        child: SizedBox(
          width: targetWidth,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: effectiveVisualWidth,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: selected
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.hongguoRedLight,
                          AppColors.hongguoRed,
                        ],
                      )
                    : const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.glassOverlayTop,
                          AppColors.glassOverlayBottom,
                        ],
                      ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected
                      ? AppColors.glassRimAccentTop
                      : AppColors.glassRimOverlayTop,
                  width: 0.9,
                ),
                boxShadow: selected ? AppShadows.pillGlow : null,
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: foreground, size: 20),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13.5,
                    height: 1,
                    fontWeight: FontWeight.w700,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _desktopVolumeControl(BuildContext context) {
    final isMuted = volume <= 0;
    final IconData volumeIcon;
    if (isMuted) {
      volumeIcon = Icons.volume_off_rounded;
    } else if (volume < 30) {
      volumeIcon = Icons.volume_mute_rounded;
    } else if (volume < 70) {
      volumeIcon = Icons.volume_down_rounded;
    } else {
      volumeIcon = Icons.volume_up_rounded;
    }

    final isEnabled = enabled && (onVolumeChange != null || onToggleMute != null);

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent && isEnabled && onVolumeChange != null) {
          final delta = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
          onVolumeChange!((volume + delta).clamp(0.0, 100.0));
        }
      },
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: AppColors.black25,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.white15, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: isMuted ? '取消静音 (M)' : '静音 (M)',
              child: TvFocusableControl(
                key: const ValueKey('player-volume-button'),
                enabled: isEnabled,
                borderRadius: 16,
                highContrast: true,
                borderWidth: 2.5,
                semanticLabel: isMuted ? '取消静音' : '静音',
                onTap: enabled ? onToggleMute : null,
                child: SizedBox(
                  width: 32,
                  height: 36,
                  child: Center(
                    child: Icon(
                      volumeIcon,
                      size: 20,
                      color: AppColors.whiteWithAlpha(isEnabled ? 0.92 : 0.36),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 76,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: AppColors.hongguoRed,
                  inactiveTrackColor: AppColors.playerProgressInactive,
                  thumbColor: AppColors.white,
                  overlayColor: AppColors.hongguoRedWithAlpha(0.2),
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                ),
                child: Slider(
                  key: const ValueKey('player-volume-slider'),
                  value: volume.clamp(0.0, 100.0),
                  min: 0.0,
                  max: 100.0,
                  semanticFormatterCallback: (val) => '音量 ${val.round()}%',
                  onChanged: enabled ? onVolumeChange : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _clusteredToolRow(List<Widget> tools, {bool desktop = false}) {
    if (tools.isEmpty) return const SizedBox.shrink();
    if (desktop || tools.length <= 5) {
      return Align(
        alignment: Alignment.centerRight,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (int i = 0; i < tools.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                tools[i],
              ],
            ],
          ),
        ),
      );
    }
    final leftCount = tools.length ~/ 2;
    return LayoutBuilder(
      builder: (context, rowConstraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: rowConstraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: tools.take(leftCount).toList(),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: tools.skip(leftCount).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _progressRow(BuildContext context) {
    final effectivePosition = seekValue ?? position;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                formatPosition(effectivePosition),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                textAlign: TextAlign.end,
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: AppColors.hongguoRed,
                  inactiveTrackColor: AppColors.playerProgressInactive,
                  secondaryActiveTrackColor: AppColors.playerProgressBuffered,
                  thumbColor: AppColors.hongguoRed,
                  overlayColor: AppColors.hongguoRedWithAlpha(0.2),
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                ),
                child: Slider(
                  key: const ValueKey('player-progress'),
                  value: effectivePosition.clamp(0, duration > 0 ? duration : 1),
                  max: duration > 0 ? duration : 1,
                  secondaryTrackValue: buffered.clamp(0, duration > 0 ? duration : 1),
                  semanticFormatterCallback: formatPosition,
                  onChangeStart: enabled && duration > 0 ? onSeekStart : null,
                  onChangeEnd: enabled && duration > 0 ? onSeekEnd : null,
                  onChanged: enabled && duration > 0 ? onSeekChange : null,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                formatPosition(duration),
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.whiteWithAlpha(0.75),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = constraints.maxWidth;
    final compact = width < 430;
    final isDesktop = showVolumeControl ?? AppLayout.isDesktop(context);
    final showSpeedQuality = swipeEnabled || width >= 540;

    final tools = [
      if (showSpeedQuality) ...[
        _toolButton(
          context: context,
          key: const ValueKey('player-speed'),
          tooltip: '倍速',
          onPressed: enabled ? onSpeed : null,
          visualWidth: 50,
          compact: compact,
          child: Text('${speed}x'),
        ),
        _toolButton(
          context: context,
          key: const ValueKey('player-quality'),
          tooltip: '清晰度',
          onPressed: enabled ? onQuality : null,
          visualWidth: 52,
          compact: compact,
          child: Text(qualityLabel),
        ),
      ],
      if (onComments != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-comments'),
          tooltip: '评论',
          onPressed: enabled ? onComments : null,
          compact: compact,
          child: const Icon(Icons.chat_bubble_outline_rounded),
        ),
      if (isDesktop) _desktopVolumeControl(context),
      if (onPictureInPicture != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-picture-in-picture'),
          tooltip: pictureInPictureRequested ? '正在启动画中画' : '画中画',
          onPressed: (enabled && !pictureInPictureRequested)
              ? onPictureInPicture
              : null,
          compact: compact,
          child: pictureInPictureRequested
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.white,
                  ),
                )
              : const Icon(Icons.picture_in_picture_alt_rounded),
        ),
      if ((fullscreen || showEpisodes) && onEpisodes != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-episodes'),
          tooltip: '选集',
          onPressed: enabled ? onEpisodes : null,
          visualWidth: 46,
          compact: compact,
          child: const Text('选集'),
        ),
      if (onToggleBackgroundAudio != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-background-audio'),
          tooltip: backgroundAudio ? '切回视频画面' : '后台听剧模式',
          onPressed: enabled ? onToggleBackgroundAudio : null,
          compact: compact,
          child: Icon(
            backgroundAudio
                ? Icons.headphones_rounded
                : Icons.headphones_outlined,
            color: backgroundAudio ? AppColors.hongguoRed : null,
          ),
        ),
      if (onFullscreen != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-fullscreen'),
          tooltip: isDesktop
              ? (fullscreen ? '退出窗口全屏' : '窗口全屏')
              : (fullscreen ? '退出全屏' : '全屏播放'),
          onPressed: enabled ? onFullscreen : null,
          compact: compact,
          child: Icon(
            fullscreen
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
          ),
        ),
      if (onDesktopFullscreen != null)
        _toolButton(
          context: context,
          key: const ValueKey('player-desktop-fullscreen'),
          tooltip: desktopFullscreen ? '退出桌面全屏' : '桌面全屏',
          selected: desktopFullscreen,
          visualWidth: 88,
          onPressed: enabled ? onDesktopFullscreen : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                desktopFullscreen
                    ? Icons.close_fullscreen_rounded
                    : Icons.open_in_full_rounded,
                size: 15,
              ),
              const SizedBox(width: 4),
              Text(
                desktopFullscreen ? '退出全屏' : '桌面全屏',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
    ];

    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: _clusteredToolRow(tools, desktop: isDesktop),
        ),
        _progressRow(context),
      ],
    );

    if (onDismiss != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 120) {
            onDismiss!();
          }
        },
        onVerticalDragUpdate: (details) {
          if (details.delta.dy > 8) {
            onDismiss!();
          }
        },
        child: content,
      );
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        top: false,
        left: fullscreen,
        right: fullscreen,
        bottom: true,
        minimum: EdgeInsets.only(bottom: fullscreen ? 14.0 : 4.0),
        child: content,
      ),
    );
  }
}
