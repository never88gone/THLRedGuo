import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

class FeedChromeVisibilityNotification extends Notification {
  const FeedChromeVisibilityNotification(this.visible);

  final bool visible;
}

class FeedPlayerOverlay extends StatefulWidget {
  const FeedPlayerOverlay({
    super.key,
    required this.title,
    required this.episodeText,
    required this.description,
    required this.playing,
    required this.enabled,
    required this.following,
    required this.danmakuEnabled,
    required this.position,
    this.positionStream,
    required this.duration,
    required this.onTogglePlayback,
    required this.onSeek,
    required this.onFavorite,
    required this.onEpisodes,
    required this.onDetail,
    required this.onDanmaku,
    required this.onSettings,
    this.onFullscreen,
    this.onSocial,
    this.isLiked = false,
    this.likeCount = 0,
    this.onLike,
    this.anchorName = '',
    this.isAnchorFollowed = false,
    this.onToggleFollowAnchor,
    this.onOpenAnchorDetail,
    this.feedActive = true,
    this.television = false,
  });

  final String title;
  final String episodeText;
  final String description;
  final bool playing;
  final bool enabled;
  final bool following;
  final bool danmakuEnabled;
  final Duration position;
  final Stream<Duration>? positionStream;
  final Duration duration;
  final VoidCallback onTogglePlayback;
  final ValueChanged<double> onSeek;
  final VoidCallback onFavorite;
  final VoidCallback onEpisodes;
  final VoidCallback onDetail;
  final VoidCallback onDanmaku;
  final VoidCallback onSettings;
  final VoidCallback? onFullscreen;
  final VoidCallback? onSocial;

  final bool isLiked;
  final int likeCount;
  final VoidCallback? onLike;
  final String anchorName;
  final bool isAnchorFollowed;
  final VoidCallback? onToggleFollowAnchor;
  final VoidCallback? onOpenAnchorDetail;
  final bool feedActive;
  final bool television;

  @override
  State<FeedPlayerOverlay> createState() => _FeedPlayerOverlayState();
}

class _FeedPlayerOverlayState extends State<FeedPlayerOverlay> {
  static const Duration _autoHideDelay = Duration(seconds: 4);

  bool _chromeVisible = true;
  int _focusedControlCount = 0;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _scheduleAutoHide();
  }

  @override
  void didUpdateWidget(covariant FeedPlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.feedActive) {
      _hideTimer?.cancel();
      _focusedControlCount = 0;
      return;
    }
    if (!widget.playing || !widget.enabled) {
      _hideTimer?.cancel();
      if (!_chromeVisible) {
        _setChromeVisible(true, restartTimer: false);
      }
    } else if (!oldWidget.playing ||
        !oldWidget.enabled ||
        !oldWidget.feedActive ||
        (_chromeVisible && (_hideTimer == null || !_hideTimer!.isActive))) {
      _scheduleAutoHide();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _hideTimer?.cancel();
    super.dispose();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || !widget.feedActive || _chromeVisible) return false;
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    final isNavOrActivate =
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA;
    if (!isNavOrActivate) return false;
    _setChromeVisible(true);
    return false;
  }

  void _onControlFocusChange(bool focused) {
    if (focused) {
      _focusedControlCount++;
      _bumpAutoHide();
    } else if (_focusedControlCount > 0) {
      _focusedControlCount--;
      if (_focusedControlCount == 0) {
        _scheduleAutoHide();
      }
    }
  }

  void _setChromeVisible(bool visible, {bool restartTimer = true}) {
    _hideTimer?.cancel();
    if (_chromeVisible != visible) {
      setState(() => _chromeVisible = visible);
      FeedChromeVisibilityNotification(visible).dispatch(context);
    }
    if (visible && restartTimer) {
      _scheduleAutoHide();
    }
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!widget.playing ||
        !widget.enabled ||
        !widget.feedActive ||
        (widget.television && _focusedControlCount > 0)) {
      return;
    }
    _hideTimer = Timer(_autoHideDelay, () {
      if (mounted &&
          widget.playing &&
          widget.enabled &&
          widget.feedActive &&
          !(widget.television && _focusedControlCount > 0) &&
          _chromeVisible) {
        _setChromeVisible(false, restartTimer: false);
      }
    });
  }

  void _bumpAutoHide() {
    if (!_chromeVisible) {
      _setChromeVisible(true);
    } else {
      _scheduleAutoHide();
    }
  }

  VoidCallback _wrapAction(VoidCallback action) {
    return () {
      _bumpAutoHide();
      action();
    };
  }

  void _handleSurfaceTap() {
    if (!_chromeVisible) {
      _setChromeVisible(true);
      return;
    }
    if (widget.enabled) {
      _bumpAutoHide();
      widget.onTogglePlayback();
    }
  }

  String _formatDuration(Duration value) {
    final total = value.inSeconds.clamp(0, 86400 * 10);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  Widget _action(
    String id,
    IconData icon,
    String label,
    VoidCallback action, {
    Color color = AppColors.white,
    String? subText,
    bool horizontal = false,
    bool compact = false,
  }) {
    if (horizontal) {
      return TvFocusableControl(
        key: ValueKey('feed-$id'),
        borderRadius: 12,
        borderWidth: 2.2,
        highContrast: true,
        ensureVisible: false,
        semanticLabel: label,
        onFocusChange: _onControlFocusChange,
        onTap: _wrapAction(action),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 11,
            vertical: compact ? 6 : 8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: compact ? 20 : 22, color: color),
              if (subText != null && subText.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final button = TvFocusHighlight(
      shape: BoxShape.circle,
      borderRadius: 12,
      borderWidth: 2.2,
      highContrast: true,
      ensureVisible: false,
      onFocusChange: _onControlFocusChange,
      child: IconButton(
        key: ValueKey('feed-$id'),
        tooltip: label,
        onPressed: _wrapAction(action),
        style: IconButton.styleFrom(
          foregroundColor: color,
          backgroundColor: AppColors.black33,
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(icon, size: 27, color: color),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          button,
          if (subText != null && subText.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subText,
              style: const TextStyle(
                color: AppColors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(color: AppColors.black, blurRadius: 4)],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnchorRow(String effectiveAnchor) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: TvFocusableControl(
          key: const ValueKey('feed-anchor-info'),
          borderRadius: 14,
          highContrast: true,
          semanticLabel: '查看作者详情',
          onFocusChange: _onControlFocusChange,
          onTap: widget.onOpenAnchorDetail == null
              ? null
              : _wrapAction(widget.onOpenAnchorDetail!),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.hongguoRed.withValues(alpha: 0.25),
                child: Text(
                  effectiveAnchor.substring(0, 1),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '@$effectiveAnchor',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    shadows: [Shadow(color: AppColors.black, blurRadius: 4)],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      if (widget.onToggleFollowAnchor != null) ...[
        const SizedBox(width: 10),
        TvFocusableControl(
          key: const ValueKey('feed-anchor-follow-btn'),
          borderRadius: 12,
          highContrast: true,
          ensureVisible: false,
          semanticLabel: widget.isAnchorFollowed ? '已关注' : '关注',
          onFocusChange: _onControlFocusChange,
          onTap: _wrapAction(widget.onToggleFollowAnchor!),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: widget.isAnchorFollowed
                  ? AppColors.white20
                  : AppColors.hongguoRed,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.isAnchorFollowed ? Icons.check : Icons.add,
                  size: 13,
                  color: AppColors.white,
                ),
                const SizedBox(width: 2),
                Text(
                  widget.isAnchorFollowed ? '已关注' : '关注',
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _buildEpisodeButton({required bool landscapeWide}) => TvFocusHighlight(
    borderRadius: 999,
    highContrast: true,
    ensureVisible: false,
    onFocusChange: _onControlFocusChange,
    child: TextButton.icon(
      key: const ValueKey('feed-current-episode'),
      onPressed: _wrapAction(widget.onEpisodes),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.white,
        backgroundColor: landscapeWide
            ? AppColors.white12
            : AppColors.transparent,
        padding: landscapeWide
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
            : EdgeInsets.zero,
        minimumSize: landscapeWide ? const Size(0, 32) : null,
        shape: const StadiumBorder(),
        side: landscapeWide
            ? const BorderSide(color: AppColors.white20, width: 0.6)
            : BorderSide.none,
        alignment: Alignment.centerLeft,
      ),
      icon: const Icon(Icons.play_circle_outline, size: 17),
      label: Text(
        widget.episodeText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
  );

  Widget _buildSeekBar(
    BuildContext context, {
    required bool landscapeWide,
    required double fallbackProgress,
  }) => RepaintBoundary(
    child: StreamBuilder<Duration>(
      stream: _chromeVisible ? widget.positionStream : null,
      initialData: widget.position,
      builder: (context, snapshot) {
        final currentPos = _chromeVisible
            ? (snapshot.data ?? widget.position)
            : widget.position;
        final sliderProgress = widget.duration.inMilliseconds > 0
            ? (currentPos.inMilliseconds / widget.duration.inMilliseconds)
                  .clamp(0.0, 1.0)
            : fallbackProgress;
        final slider = SliderTheme(
          data: SliderTheme.of(context).copyWith(
            thumbColor: AppColors.hongguoRed,
            activeTrackColor: AppColors.hongguoRed,
            inactiveTrackColor: AppColors.white24,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: landscapeWide ? 7 : 5,
            ),
            trackHeight: landscapeWide ? 4 : 2,
            trackShape: const RectangularSliderTrackShape(),
            overlayColor: AppColors.hongguoRed.withValues(alpha: 0.24),
            overlayShape: landscapeWide
                ? const RoundSliderOverlayShape(overlayRadius: 14)
                : SliderComponentShape.noOverlay,
          ),
          child: Slider(
            key: const ValueKey('feed-seek-slider'),
            value: sliderProgress,
            onChanged: widget.enabled
                ? (val) {
                    _bumpAutoHide();
                    widget.onSeek(val);
                  }
                : null,
          ),
        );
        if (!landscapeWide) return slider;
        const timeStyle = TextStyle(
          color: AppColors.white80,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          fontFeatures: [FontFeature.tabularFigures()],
          shadows: [Shadow(color: AppColors.black, blurRadius: 4)],
        );
        return Row(
          children: [
            Text(_formatDuration(currentPos), style: timeStyle),
            const SizedBox(width: 12),
            Expanded(
              child: TvFocusHighlight(
                borderRadius: 10,
                borderWidth: 2,
                highContrast: true,
                ensureVisible: false,
                onFocusChange: _onControlFocusChange,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: slider,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(_formatDuration(widget.duration), style: timeStyle),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isLandscapeWide =
          constraints.maxWidth >= 680 &&
          constraints.maxWidth > constraints.maxHeight;
      final compact = constraints.maxHeight < 480;
      final narrowWide = isLandscapeWide && constraints.maxWidth < 940;
      final useHorizontalActions = isLandscapeWide || compact;
      final compactAction = compact || narrowWide;
      final effectiveAnchor = widget.anchorName.isNotEmpty
          ? widget.anchorName
          : '精选短剧';
      final actions = [
        if (widget.onLike != null)
          _action(
            'like',
            widget.isLiked ? Icons.favorite : Icons.favorite_border,
            widget.isLiked ? '取消点赞' : '点赞',
            widget.onLike!,
            color: widget.isLiked ? AppColors.hongguoRed : AppColors.white,
            subText: widget.likeCount > 0 ? '${widget.likeCount}' : '点赞',
            horizontal: useHorizontalActions,
            compact: compactAction,
          )
        else if (widget.onSocial != null)
          _action(
            'social',
            Icons.favorite_border,
            '点赞与关注',
            widget.onSocial!,
            horizontal: useHorizontalActions,
            compact: compactAction,
          ),
        _action(
          'favorite',
          widget.following ? Icons.bookmark : Icons.bookmark_border,
          widget.following ? '已追剧' : '加入追剧',
          widget.onFavorite,
          subText: widget.following ? '已追剧' : '追剧',
          horizontal: useHorizontalActions,
          compact: compactAction,
        ),
        _action(
          'episodes',
          Icons.video_library_outlined,
          '选集',
          widget.onEpisodes,
          subText: '选集',
          horizontal: useHorizontalActions,
          compact: compactAction,
        ),
        if (widget.onFullscreen != null)
          _action(
            'fullscreen',
            Icons.fullscreen_rounded,
            '全屏播放',
            widget.onFullscreen!,
            subText: '全屏',
            horizontal: useHorizontalActions,
            compact: compactAction,
          ),
        _action(
          'danmaku',
          widget.danmakuEnabled ? Icons.subtitles : Icons.subtitles_off,
          widget.danmakuEnabled ? '关闭弹幕' : '开启弹幕',
          widget.onDanmaku,
          subText: '弹幕',
          horizontal: useHorizontalActions,
          compact: compactAction,
        ),
        _action(
          'detail',
          Icons.info_outline,
          '剧集详情',
          widget.onDetail,
          subText: '详情',
          horizontal: useHorizontalActions,
          compact: compactAction,
        ),
        _action(
          'settings',
          Icons.tune,
          '播放设置',
          widget.onSettings,
          subText: '设置',
          horizontal: useHorizontalActions,
          compact: compactAction,
        ),
      ];
      final progress = widget.duration.inMilliseconds > 0
          ? (widget.position.inMilliseconds / widget.duration.inMilliseconds)
                .clamp(0.0, 1.0)
          : 0.0;
      final bottomGradientHeight = isLandscapeWide
          ? (constraints.maxHeight * 0.42).clamp(180.0, 260.0)
          : 280.0;
      return Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            key: const ValueKey('feed-play-surface'),
            behavior: HitTestBehavior.opaque,
            onTap: _handleSurfaceTap,
            onDoubleTap: _chromeVisible && widget.enabled
                ? () {
                    _bumpAutoHide();
                    widget.onTogglePlayback();
                  }
                : null,
            child: Center(
              child: !widget.playing && widget.enabled
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: isLandscapeWide
                            ? AppColors.blackWithAlpha(0.45)
                            : AppColors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(isLandscapeWide ? 14 : 0),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 64,
                          color: AppColors.white80,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          if (isLandscapeWide)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 88,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _chromeVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.blackWithAlpha(0.65),
                          AppColors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bottomGradientHeight,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _chromeVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [AppColors.transparent, AppColors.black85],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedOpacity(
              opacity: _chromeVisible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: ExcludeFocus(
                excluding: !_chromeVisible || !widget.feedActive,
                child: IgnorePointer(
                  ignoring: !_chromeVisible || !widget.feedActive,
                  child: Padding(
                    padding: isLandscapeWide
                        ? EdgeInsets.fromLTRB(
                            narrowWide ? 20 : 28,
                            16,
                            narrowWide ? 20 : 28,
                            compact ? 10 : 18,
                          )
                        : compact
                        ? const EdgeInsets.fromLTRB(16, 12, 16, 10)
                        : const EdgeInsets.fromLTRB(16, 40, 16, 12),
                    child: isLandscapeWide
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 460,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 8,
                                            ),
                                            child: _buildAnchorRow(
                                              effectiveAnchor,
                                            ),
                                          ),
                                          Text(
                                            widget.title,
                                            key: const ValueKey('feed-title'),
                                            maxLines: compact ? 1 : 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: AppColors.white,
                                              fontSize: compact ? 18 : 22,
                                              fontWeight: FontWeight.w700,
                                              shadows: const [
                                                Shadow(
                                                  color: AppColors.black,
                                                  blurRadius: 8,
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          _buildEpisodeButton(
                                            landscapeWide: true,
                                          ),
                                          if (!compact &&
                                              widget.description.isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 8,
                                              ),
                                              child: Text(
                                                widget.description,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: AppColors.white70,
                                                  fontSize: 13,
                                                  height: 1.4,
                                                  shadows: [
                                                    Shadow(
                                                      color: AppColors.black,
                                                      blurRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 20),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppColors.blackWithAlpha(0.45),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: AppColors.white12,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: narrowWide ? 4 : 8,
                                        vertical: narrowWide ? 2 : 4,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: actions,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: compact ? 6 : 12),
                              _buildSeekBar(
                                context,
                                landscapeWide: true,
                                fallbackProgress: progress,
                              ),
                            ],
                          )
                        : compact
                        ? SingleChildScrollView(
                            physics: const ClampingScrollPhysics(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: _buildAnchorRow(effectiveAnchor),
                                ),
                                Text(
                                  widget.title,
                                  key: const ValueKey('feed-title'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _buildEpisodeButton(landscapeWide: false),
                                const SizedBox(height: 8),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.blackWithAlpha(0.45),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: AppColors.white12,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: actions,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _buildSeekBar(
                                  context,
                                  landscapeWide: false,
                                  fallbackProgress: progress,
                                ),
                              ],
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          child: _buildAnchorRow(
                                            effectiveAnchor,
                                          ),
                                        ),
                                        Text(
                                          widget.title,
                                          key: const ValueKey('feed-title'),
                                          maxLines: compact ? 1 : 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: AppColors.white,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        _buildEpisodeButton(
                                          landscapeWide: false,
                                        ),
                                        if (!compact &&
                                            widget.description.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            child: Text(
                                              widget.description,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: AppColors.white70,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: actions,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _buildSeekBar(
                                context,
                                landscapeWide: false,
                                fallbackProgress: progress,
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
