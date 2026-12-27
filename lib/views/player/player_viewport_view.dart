import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/danmaku/danmaku_controller.dart';
import 'package:THLRedLook/views/danmaku/danmaku_overlay.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/player/dual_player_controller.dart';
import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/player/playback_diagnostics.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/views/player/player_menu.dart';
import 'package:THLRedLook/pages/sources/sources_page.dart';
import 'package:THLRedLook/views/television/television_controls.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/player/desktop_pip_overlay.dart';
import 'package:THLRedLook/views/player/player_controls_view.dart';
import 'package:THLRedLook/views/player/player_loading_overlay_view.dart';
import 'package:THLRedLook/views/player/player_pip_placeholder_view.dart';
import 'package:THLRedLook/views/player/player_save_warning_banner.dart';
import 'package:THLRedLook/views/player/player_swipe_stage_view.dart';
import 'package:THLRedLook/views/sources/source_reset_guide_action.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';

/// 播放器画面视口组件（视频画面、手势、HUD、弹幕图层、加载中/错误兜底面板）
class PlayerViewportView extends StatelessWidget {
  const PlayerViewportView({
    super.key,
    required this.television,
    required this.fullscreen,
    required this.pictureInPictureVisible,
    this.pictureInPictureRequested = false,
    required this.mobile,
    required this.detail,
    required this.index,
    required this.plan,
    required this.loading,
    required this.loadingMessage,
    required this.error,
    required this.localFailure,
    required this.saveWarning,
    required this.player,
    this.dualPlayerPool,
    required this.playbackRequested,
    required this.videoController,
    required this.danmaku,
    required this.danmakuEnabled,
    this.danmakuStyle,
    required this.aspectRatio,
    required this.interactions,
    required this.enhancement,
    required this.enhancementForUi,
    required this.speed,
    required this.qualityLabel,
    required this.showControlsOnPlaybackReady,
    required this.panelOpen,
    required this.canUsePictureInPicture,
    required this.playerFocus,
    required this.videoPaneKey,
    required this.allowOnlineFallback,
    required this.localOnly,
    required this.isMediaIdNull,
    required this.repository,
    required this.store,
    this.videoBuilder,
    this.controlsOverlay,
    required this.onTogglePlayback,
    required this.onSeek,
    required this.onSeekTo,
    required this.onPlay,
    required this.onRotate,
    this.desktopFullscreen = false,
    this.onDesktopFullscreen,
    required this.onBack,
    required this.onRetry,
    required this.onSwitchOnline,
    required this.onSaveProgress,
    this.onDismissSaveWarning,
    required this.onOpenPanel,
    required this.onToggleDanmaku,
    this.onDanmakuSettings,
    required this.onRetryDanmaku,
    required this.onPushToDevice,
    this.onCast,
    this.casting = false,
    this.castOverlay,
    required this.onEnterPictureInPicture,
    this.onRestorePictureInPicture,
    required this.onTelevisionEpisodes,
    required this.onTelevisionSettings,
    this.onComments,
    this.onFetchDiagnostics,
    this.fillStyle,
    this.topPadding = 0.0,
    this.videoFit = BoxFit.contain,
    this.videoAlignment = Alignment.center,
    this.backgroundAudio = false,
    this.onToggleBackgroundAudio,
    this.listeningMode = false,
    this.listeningOverlay,
    this.onExitListeningMode,
    this.episodeTransition = true,
    this.videoCaptureKey,
    this.transitionSnapshot,
    this.transitionSnapshotVisible = false,
    this.transitionDirection = 1,
    this.switchingEpisode = false,
    this.switchingSlowHint = false,
    this.episodeSwipeEnabled = true,
    this.showTopBar = true,
    this.safeTopBar,
    this.showEpisodesAction = false,
    this.onSynopsis,
    this.onDownload,
    this.showSourceResetAction = false,
    this.onResetSource,
  });

  final double topPadding;
  final PlayerFillStyle? fillStyle;
  final BoxFit videoFit;
  final Alignment videoAlignment;
  final bool backgroundAudio;
  final bool listeningMode;
  final Widget? listeningOverlay;
  final VoidCallback? onExitListeningMode;
  final bool episodeTransition;
  final GlobalKey? videoCaptureKey;
  final ui.Image? transitionSnapshot;
  final bool transitionSnapshotVisible;
  final int transitionDirection;
  final bool switchingEpisode;
  final bool switchingSlowHint;
  final bool episodeSwipeEnabled;
  final bool showTopBar;
  final bool? safeTopBar;
  final bool showEpisodesAction;
  final Future<void> Function()? onSynopsis;
  final Future<void> Function()? onDownload;
  final VoidCallback? onToggleBackgroundAudio;
  final VoidCallback? onComments;
  final Future<PlaybackTechnicalDiagnostics?> Function()? onFetchDiagnostics;
  final bool television;
  final bool fullscreen;
  final bool desktopFullscreen;
  final VoidCallback? onDesktopFullscreen;
  final bool pictureInPictureVisible;
  final bool pictureInPictureRequested;
  final bool mobile;
  final DramaDetail detail;
  final int index;
  final PlaybackPlan? plan;
  final bool loading;
  final String loadingMessage;
  final String? error;
  final bool localFailure;
  final bool showSourceResetAction;
  final Future<void> Function()? onResetSource;
  final String? saveWarning;
  final Player player;
  final DualPlayerPool? dualPlayerPool;
  final bool playbackRequested;
  final VideoController? videoController;
  final DanmakuController danmaku;
  final bool danmakuEnabled;
  final DanmakuStyle? danmakuStyle;
  final double aspectRatio;
  final PlayerInteractions interactions;
  final VideoEnhancementController enhancement;
  final VideoEnhancementController? enhancementForUi;
  final double speed;
  final String qualityLabel;
  final bool showControlsOnPlaybackReady;
  final bool panelOpen;
  final bool canUsePictureInPicture;
  final FocusNode playerFocus;
  final Key videoPaneKey;
  final bool allowOnlineFallback;
  final bool localOnly;
  final bool isMediaIdNull;
  final AppRepository repository;
  final LocalStore store;
  final Widget Function(Widget child)? videoBuilder;
  final Widget? controlsOverlay;

  final VoidCallback onTogglePlayback;
  final void Function(int) onSeek;
  final Future<void> Function(Duration) onSeekTo;
  final Future<void> Function(int) onPlay;
  final VoidCallback onRotate;
  final VoidCallback onBack;
  final Future<void> Function() onRetry;
  final Future<void> Function() onSwitchOnline;
  final Future<void> Function() onSaveProgress;
  final VoidCallback? onDismissSaveWarning;
  final Future<void> Function(PlayerMenuSection) onOpenPanel;
  final Future<void> Function() onToggleDanmaku;
  final Future<void> Function()? onDanmakuSettings;
  final Future<void> Function() onRetryDanmaku;
  final Future<void> Function()? onPushToDevice;
  final Future<void> Function()? onCast;
  final bool casting;
  final Widget? castOverlay;
  final Future<void> Function()? onEnterPictureInPicture;
  final Future<void> Function()? onRestorePictureInPicture;
  final Future<void> Function(BuildContext) onTelevisionEpisodes;
  final Future<void> Function(BuildContext) onTelevisionSettings;

  @override
  Widget build(BuildContext context) {
    final videoTheme = television
        ? televisionTheme(AppTheme.dark)
        : AppTheme.dark;
    final isHongguo =
        detail.drama.source == 'hongguo' ||
        detail.drama.id.startsWith('hongguo:');
    final isVipEp = !isHongguo && detail.episodes[index].vip;
    final title =
        '${detail.drama.title} · 第 ${detail.episodes[index].number} 集${plan?.offline == true ? ' · 本地' : ''}${isVipEp ? ' · VIP 试看' : ''}${(plan?.routeIndex ?? 0) > 0 ? ' · 线路 ${plan!.routeIndex + 1}' : ''}';
    final hideOverlayForPictureInPicture = pictureInPictureVisible;
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);
    final showPipPlaceholder =
        hideOverlayForPictureInPicture && !isAndroid && !isDesktop;
    final Widget controls = showPipPlaceholder
        ? PlayerPipPlaceholderView(
            title: title,
            onBack: onBack,
            onRestorePictureInPicture: onRestorePictureInPicture,
          )
        : (hideOverlayForPictureInPicture && isDesktop)
        ? DesktopPipOverlay(
            player: player,
            title: title,
            onRestore: onRestorePictureInPicture,
            onBack: onBack,
            onTogglePlayback: onTogglePlayback,
          )
        : hideOverlayForPictureInPicture
        ? const SizedBox.shrink()
        : television
        ? TelevisionControls(
            player: player,
            title: title,
            enabled: !loading && error == null,
            showOnPlaybackReady: showControlsOnPlaybackReady,
            enhancement: enhancementForUi,
            onTogglePlayback: onTogglePlayback,
            onSeek: onSeek,
            onPrevious: index > 0 ? () => onPlay(index - 1) : null,
            onNext: index + 1 < detail.episodes.length
                ? () => onPlay(index + 1)
                : null,
            onEpisodes: () => onTelevisionEpisodes(context),
            onSettings: () => onTelevisionSettings(context),
            onBack: onBack,
            onFetchDiagnostics: onFetchDiagnostics,
          )
        : PlayerControls(
            player: player,
            playbackRequested: playbackRequested,
            interactions: interactions,
            enabled: !loading && error == null,
            enhancement: enhancementForUi,
            panelOpen: panelOpen,
            fullscreen: fullscreen,
            showTopBar: showTopBar,
            safeTopBar: safeTopBar,
            showEpisodesAction: showEpisodesAction,
            showOnPlaybackReady: showControlsOnPlaybackReady,
            title: title,
            onTogglePlayback: onTogglePlayback,
            swipeEnabled: mobile,
            episodeSwipeEnabled: episodeSwipeEnabled,
            onFullscreen: onRotate,
            desktopFullscreen: desktopFullscreen,
            onDesktopFullscreen: onDesktopFullscreen,
            onBack: onBack,
            onFocusSurface: playerFocus.requestFocus,
            onSeek: onSeekTo,
            speed: speed,
            qualityLabel: qualityLabel,
            showDanmaku: detail.drama.source == 'hongguo',
            danmakuEnabled: danmakuEnabled,
            danmakuStatus: danmaku.status,
            onEpisodes: () => onOpenPanel(PlayerMenuSection.episodes),
            onSynopsis: onSynopsis,
            onDownload: onDownload,
            onComments: onComments != null ? () async => onComments!() : null,
            onSpeed: () => onOpenPanel(PlayerMenuSection.speed),
            onQuality: () => onOpenPanel(PlayerMenuSection.quality),
            onDanmaku: detail.drama.source == 'hongguo'
                ? onToggleDanmaku
                : null,
            onDanmakuSettings: detail.drama.source == 'hongguo'
                ? onDanmakuSettings
                : null,
            onRetryDanmaku: danmaku.canRetry ? onRetryDanmaku : null,
            onPush: isMediaIdNull ? onPushToDevice : null,
            onCast: onCast,
            casting: casting,
            onPictureInPicture: canUsePictureInPicture
                ? onEnterPictureInPicture
                : null,
            pictureInPictureRequested: pictureInPictureRequested,
            onPrevious: index > 0 ? () => onPlay(index - 1) : null,
            onNext: index + 1 < detail.episodes.length
                ? () => onPlay(index + 1)
                : null,
            backgroundAudio: backgroundAudio,
            onToggleBackgroundAudio: onToggleBackgroundAudio,
            episodeTransition: episodeTransition,
            switchingEpisode: switchingEpisode,
          );

    final layeredControls = Stack(
      fit: StackFit.expand,
      children: [
        if (!hideOverlayForPictureInPicture) ...[
          RepaintBoundary(
            child: DanmakuOverlay(
              controller: danmaku,
              aspectRatio: aspectRatio,
              style: danmakuStyle ?? const DanmakuStyle(),
            ),
          ),
          ?controlsOverlay,
        ],
        if (hideOverlayForPictureInPicture)
          controls
        else if (controlsOverlay == null)
          RepaintBoundary(child: controls),
      ],
    );

    return Theme(
      data: videoTheme,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ratio = MediaQuery.devicePixelRatioOf(context);
          final pixels = Size(
            constraints.maxWidth * ratio,
            constraints.maxHeight * ratio,
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            enhancement.setViewport(
              pixels,
              television: television,
              pictureInPicture: hideOverlayForPictureInPicture && isDesktop,
            );
          });
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(child: SizedBox.expand(key: videoPaneKey)),
              ),
              // 0. 最底层托底背景（根据用户设置的播放器填充样式：纯黑 / 当前主题色 / 短剧海报氛围）
              RepaintBoundary(child: _buildFillBackground(context)),
              Positioned(
                top: topPadding,
                left: 0,
                right: 0,
                bottom: 0,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PlayerSwipeStageView(
                      interactions: interactions,
                      drama: detail.drama,
                      episodes: detail.episodes,
                      currentIndex: index,
                      switchingEpisode: switchingEpisode,
                      loading: loading,
                      error: error,
                      repository: repository,
                      videoCaptureKey: videoCaptureKey,
                      videoFit: videoFit,
                      videoAlignment: videoAlignment,
                      disabled: television || hideOverlayForPictureInPicture,
                      dualPool: dualPlayerPool,
                      slotBuilder: dualPlayerPool == null
                          ? null
                          : (context, slot, isActive) {
                              if (videoBuilder != null) {
                                return isActive
                                    ? videoBuilder!(layeredControls)
                                    : ColoredBox(
                                        key: ValueKey(
                                          'dual-slot-surface-${slot.id}',
                                        ),
                                        color: AppColors.black,
                                      );
                              }
                              final slotPlayer = slot.player;
                              final slotVideo = slot.video;
                              final surface = slotPlayer is LunaExoPlayer
                                  ? LunaExoVideoView(
                                      player: slotPlayer,
                                      fit: videoFit,
                                      alignment: videoAlignment,
                                    )
                                  : slotVideo != null
                                  ? Video(
                                      controller: slotVideo,
                                      fit: videoFit,
                                      alignment: videoAlignment,
                                      fill: AppColors.transparent,
                                      controls: null,
                                      wakelock: false,
                                    )
                                  : const SizedBox.shrink();
                              if (isActive && videoCaptureKey != null) {
                                return RepaintBoundary(
                                  key: videoCaptureKey,
                                  child: surface,
                                );
                              }
                              return surface;
                            },
                      activeOverlay:
                          dualPlayerPool != null &&
                              videoBuilder == null &&
                              !hideOverlayForPictureInPicture
                          ? RepaintBoundary(
                              child: DanmakuOverlay(
                                controller: danmaku,
                                aspectRatio: aspectRatio,
                                style: danmakuStyle ?? const DanmakuStyle(),
                              ),
                            )
                          : null,
                      child: videoBuilder != null
                          ? videoBuilder!(layeredControls)
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                RepaintBoundary(
                                  key: videoCaptureKey,
                                  child: player is LunaExoPlayer
                                      ? LunaExoVideoView(
                                          player: player as LunaExoPlayer,
                                          fit: videoFit,
                                          alignment: videoAlignment,
                                        )
                                      : videoController != null
                                      ? Video(
                                          controller: videoController!,
                                          fit: videoFit,
                                          alignment: videoAlignment,
                                          fill: AppColors.transparent,
                                          controls: null,
                                          wakelock: false,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                if (!hideOverlayForPictureInPicture)
                                  RepaintBoundary(
                                    child: DanmakuOverlay(
                                      controller: danmaku,
                                      aspectRatio: aspectRatio,
                                      style:
                                          danmakuStyle ?? const DanmakuStyle(),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    if (transitionSnapshot != null &&
                        dualPlayerPool?.transition == null &&
                        !hideOverlayForPictureInPicture)
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: transitionSnapshotVisible ? 1.0 : 0.0,
                          duration: Duration(
                            milliseconds: episodeTransition ? 220 : 120,
                          ),
                          curve: Curves.easeOutCubic,
                          child: AnimatedSlide(
                            offset:
                                !episodeTransition || transitionSnapshotVisible
                                ? Offset.zero
                                : Offset(
                                    0,
                                    transitionDirection >= 0 ? -0.04 : 0.04,
                                  ),
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: RawImage(
                              image: transitionSnapshot,
                              fit: videoFit,
                              alignment: videoAlignment,
                              width: double.infinity,
                              height: double.infinity,
                            ),
                          ),
                        ),
                      ),
                    if (switchingSlowHint &&
                        !loading &&
                        !hideOverlayForPictureInPicture &&
                        error == null)
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.blackWithAlpha(0.55),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Builder(
                                  builder: (context) {
                                    final episodeLabel =
                                        index >= 0 &&
                                            index < detail.episodes.length
                                        ? '第 ${detail.episodes[index].number} 集'
                                        : '';
                                    final hintText = transitionDirection < 0
                                        ? (episodeLabel.isEmpty
                                              ? '正在切换上一集…'
                                              : '正在切换上一集（$episodeLabel）…')
                                        : transitionDirection > 0
                                        ? (episodeLabel.isEmpty
                                              ? '正在切换下一集…'
                                              : '正在切换下一集（$episodeLabel）…')
                                        : (episodeLabel.isEmpty
                                              ? '正在重新加载…'
                                              : '正在重新加载$episodeLabel…');
                                    return Text(
                                      hintText,
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (videoBuilder == null) ...[
                      ?controlsOverlay,
                      if (hideOverlayForPictureInPicture)
                        controls
                      else if (controlsOverlay == null)
                        RepaintBoundary(child: controls),
                    ],
                    if (listeningMode &&
                        listeningOverlay != null &&
                        !hideOverlayForPictureInPicture &&
                        error == null)
                      Positioned.fill(child: listeningOverlay!),
                    if (casting &&
                        castOverlay != null &&
                        !hideOverlayForPictureInPicture &&
                        !loading &&
                        error == null)
                      Positioned.fill(child: castOverlay!),
                    if (loading &&
                        !listeningMode &&
                        !hideOverlayForPictureInPicture)
                      PlayerLoadingOverlayView(
                        drama: detail.drama,
                        repository: repository,
                        loadingMessage: loadingMessage,
                      ),
                    if (error != null && !hideOverlayForPictureInPicture)
                      ColoredBox(
                        color: AppColors.blackWithAlpha(0.9),
                        child: StatusPanel(
                          title: '暂时无法播放',
                          message: error!,
                          onRetry: onRetry,
                          action: localFailure ? '重试本地播放' : '重试播放',
                          secondaryAction: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (showSourceResetAction &&
                                  !localFailure &&
                                  !localOnly &&
                                  repository.supportsSourceManagement) ...[
                                const SourceResetHintBanner(),
                              ],
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (showSourceResetAction &&
                                      !localFailure &&
                                      !localOnly &&
                                      repository.supportsSourceManagement)
                                    SourceResetButton(
                                      repository: repository,
                                      store: store,
                                      compact: true,
                                      onBeforeNavigate: onResetSource,
                                    ),
                                  if (listeningMode &&
                                      onExitListeningMode != null)
                                    FilledButton.icon(
                                      key: const ValueKey(
                                        'listening-error-restore-video',
                                      ),
                                      onPressed: onExitListeningMode,
                                      icon: const Icon(
                                        Icons.ondemand_video_rounded,
                                      ),
                                      label: const Text('切回视频画面'),
                                    ),
                                  FilledButton.tonalIcon(
                                    onPressed: () =>
                                        DiaryService.showDiaryDialog(
                                          context,
                                          fetchDiagnostics: onFetchDiagnostics,
                                        ),
                                    icon: const Icon(
                                      Icons.receipt_long_rounded,
                                    ),
                                    label: const Text('查看播放日记'),
                                  ),
                                  if (localFailure && allowOnlineFallback)
                                    TextButton.icon(
                                      onPressed: onSwitchOnline,
                                      icon: const Icon(Icons.cloud_outlined),
                                      label: const Text('改为在线播放'),
                                    )
                                  else if (!localFailure &&
                                      !localOnly &&
                                      repository.supportsSourceManagement)
                                    SourceDiagnosticsButton(
                                      repository: repository,
                                      store: store,
                                      drama: detail.drama,
                                    ),
                                ],
                              ),
                            ],
                          ),
                          icon: Icons.play_disabled_rounded,
                        ),
                      ),
                  ],
                ),
              ),
              if ((loading || error != null) &&
                  !hideOverlayForPictureInPicture &&
                  (fullscreen || (safeTopBar ?? false)) &&
                  !television)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                      child: Row(
                        children: [
                          LiquidGlass(
                            variant: LiquidGlassVariant.overlay,
                            borderRadius: 999,
                            blurSigma: 14,
                            showShadow: false,
                            child: IconButton(
                              tooltip: fullscreen ? '退出全屏' : '返回',
                              constraints: const BoxConstraints.tightFor(
                                width: 40,
                                height: 40,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: fullscreen
                                  ? (desktopFullscreen &&
                                            onDesktopFullscreen != null
                                        ? onDesktopFullscreen
                                        : onRotate)
                                  : onBack,
                              icon: Icon(
                                fullscreen
                                    ? Icons.arrow_back_rounded
                                    : Icons.arrow_back_ios_new_rounded,
                                color: AppColors.white,
                                size: 20,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (error != null) ...[
                            if (onSynopsis != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: LiquidGlass(
                                  variant: LiquidGlassVariant.overlay,
                                  borderRadius: 999,
                                  blurSigma: 14,
                                  showShadow: false,
                                  child: IconButton(
                                    tooltip: '剧集简介',
                                    constraints: const BoxConstraints.tightFor(
                                      width: 40,
                                      height: 40,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: onSynopsis,
                                    icon: const Icon(
                                      Icons.info_outline_rounded,
                                      color: AppColors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            LiquidGlass(
                              variant: LiquidGlassVariant.overlay,
                              borderRadius: 999,
                              blurSigma: 14,
                              showShadow: false,
                              child: IconButton(
                                tooltip: '选集',
                                constraints: const BoxConstraints.tightFor(
                                  width: 40,
                                  height: 40,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: () =>
                                    onOpenPanel(PlayerMenuSection.episodes),
                                icon: const Icon(
                                  Icons.playlist_play_rounded,
                                  color: AppColors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              if (saveWarning != null && !hideOverlayForPictureInPicture)
                PlayerSaveWarningBanner(
                  message: saveWarning!,
                  onRetry: onSaveProgress,
                  onDismiss: onDismissSaveWarning,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFillBackground(BuildContext context) {
    if (pictureInPictureVisible) {
      return const ColoredBox(color: AppColors.black);
    }
    final effectiveStyle = fillStyle ?? store.playbackPreferences.fillStyle;
    switch (effectiveStyle) {
      case PlayerFillStyle.black:
        return const ColoredBox(
          key: ValueKey('player-fill-background-black'),
          color: AppColors.black,
        );
      case PlayerFillStyle.theme:
        final mode = store.themeMode;
        final isDark =
            mode == 'dark' ||
            (mode != 'light' &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark);
        final themeColor = isDark
            ? AppColors.darkBackground
            : AppColors.lightBackground;
        return ColoredBox(
          key: const ValueKey('player-fill-background-theme'),
          color: themeColor,
        );
      case PlayerFillStyle.cover:
        return KeyedSubtree(
          key: const ValueKey('player-fill-background-cover'),
          child: DramaBackdrop(
            drama: detail.drama,
            repository: repository,
            sigma: 32.0,
            dimColor: AppColors.blackWithAlpha(0.72),
          ),
        );
    }
  }
}
