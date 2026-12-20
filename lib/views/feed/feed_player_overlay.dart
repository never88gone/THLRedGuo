import 'dart:async';

import 'package:flutter/material.dart';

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

  @override
  State<FeedPlayerOverlay> createState() => _FeedPlayerOverlayState();
}

class _FeedPlayerOverlayState extends State<FeedPlayerOverlay> {
  static const Duration _autoHideDelay = Duration(seconds: 4);

  bool _chromeVisible = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _scheduleAutoHide();
  }

  @override
  void didUpdateWidget(covariant FeedPlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.playing || !widget.enabled) {
      _hideTimer?.cancel();
      if (!_chromeVisible) {
        _setChromeVisible(true, restartTimer: false);
      }
    } else if (!oldWidget.playing ||
        !oldWidget.enabled ||
        (_chromeVisible && (_hideTimer == null || !_hideTimer!.isActive))) {
      _scheduleAutoHide();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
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
    if (!widget.playing || !widget.enabled) return;
    _hideTimer = Timer(_autoHideDelay, () {
      if (mounted && widget.playing && widget.enabled && _chromeVisible) {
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

  Widget _action(
    String id,
    IconData icon,
    String label,
    VoidCallback action, {
    Color color = AppColors.white,
    String? subText,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxHeight < 480;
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
          )
        else if (widget.onSocial != null)
          _action('social', Icons.favorite_border, '点赞与关注', widget.onSocial!),
        _action(
          'favorite',
          widget.following ? Icons.bookmark : Icons.bookmark_border,
          widget.following ? '已追剧' : '加入追剧',
          widget.onFavorite,
          subText: widget.following ? '已追剧' : '追剧',
        ),
        _action(
          'episodes',
          Icons.video_library_outlined,
          '选集',
          widget.onEpisodes,
          subText: '选集',
        ),
        if (widget.onFullscreen != null)
          _action(
            'fullscreen',
            Icons.fullscreen_rounded,
            '全屏播放',
            widget.onFullscreen!,
            subText: '全屏',
          ),
        _action(
          'danmaku',
          widget.danmakuEnabled ? Icons.subtitles : Icons.subtitles_off,
          widget.danmakuEnabled ? '关闭弹幕' : '开启弹幕',
          widget.onDanmaku,
          subText: '弹幕',
        ),
        _action(
          'detail',
          Icons.info_outline,
          '剧集详情',
          widget.onDetail,
          subText: '详情',
        ),
        _action(
          'settings',
          Icons.tune,
          '播放设置',
          widget.onSettings,
          subText: '设置',
        ),
      ];
      final progress = widget.duration.inMilliseconds > 0
          ? (widget.position.inMilliseconds / widget.duration.inMilliseconds)
                .clamp(0.0, 1.0)
          : 0.0;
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
                  ? const Icon(
                      Icons.play_arrow_rounded,
                      size: 76,
                      color: AppColors.white70,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 280,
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
              child: IgnorePointer(
                ignoring: !_chromeVisible,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 40, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TvFocusableControl(
                                        key: const ValueKey('feed-anchor-info'),
                                        borderRadius: 14,
                                        highContrast: true,
                                        semanticLabel: '查看作者详情',
                                        onTap: widget.onOpenAnchorDetail == null
                                            ? null
                                            : _wrapAction(
                                                widget.onOpenAnchorDetail!,
                                              ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CircleAvatar(
                                              radius: 14,
                                              backgroundColor: AppColors
                                                  .hongguoRed
                                                  .withValues(alpha: 0.2),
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
                                            Text(
                                              '@$effectiveAnchor',
                                              style: const TextStyle(
                                                color: AppColors.white,
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (widget.onToggleFollowAnchor !=
                                          null) ...[
                                        const SizedBox(width: 8),
                                        TvFocusHighlight(
                                          borderRadius: 12,
                                          highContrast: true,
                                          child: InkWell(
                                            key: const ValueKey(
                                              'feed-anchor-follow-btn',
                                            ),
                                            onTap: _wrapAction(
                                              widget.onToggleFollowAnchor!,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: widget.isAnchorFollowed
                                                    ? AppColors.white20
                                                    : AppColors.hongguoRed,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    widget.isAnchorFollowed
                                                        ? Icons.check
                                                        : Icons.add,
                                                    size: 13,
                                                    color: AppColors.white,
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Text(
                                                    widget.isAnchorFollowed
                                                        ? '已关注'
                                                        : '关注',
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
                                        ),
                                      ],
                                    ],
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
                                TextButton.icon(
                                  key: const ValueKey('feed-current-episode'),
                                  onPressed: _wrapAction(widget.onEpisodes),
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.white,
                                    padding: EdgeInsets.zero,
                                    alignment: Alignment.centerLeft,
                                  ),
                                  icon: const Icon(
                                    Icons.play_circle_outline,
                                    size: 18,
                                  ),
                                  label: Text(
                                    widget.episodeText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (!compact && widget.description.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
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
                      RepaintBoundary(
                        child: StreamBuilder<Duration>(
                          stream: _chromeVisible ? widget.positionStream : null,
                          initialData: widget.position,
                          builder: (context, snapshot) {
                            final currentPos = _chromeVisible
                                ? (snapshot.data ?? widget.position)
                                : widget.position;
                            final sliderProgress =
                                widget.duration.inMilliseconds > 0
                                ? (currentPos.inMilliseconds /
                                          widget.duration.inMilliseconds)
                                      .clamp(0.0, 1.0)
                                : progress;
                            return SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                thumbColor: AppColors.hongguoRed,
                                activeTrackColor: AppColors.hongguoRed,
                                inactiveTrackColor: AppColors.white24,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5,
                                ),
                                trackHeight: 2,
                                trackShape: const RectangularSliderTrackShape(),
                                overlayShape: SliderComponentShape.noOverlay,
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
                          },
                        ),
                      ),
                    ],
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
