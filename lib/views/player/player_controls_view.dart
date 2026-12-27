import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/views/player/player_bottom_bar_view.dart';
import 'package:THLRedLook/views/player/player_center_view.dart';
import 'package:THLRedLook/views/player/player_danmaku_button_view.dart';
import 'package:THLRedLook/views/player/player_gesture_hud_overlay.dart';
import 'package:THLRedLook/views/player/player_top_bar_view.dart';

/// 播放器主控制覆盖层（聚合手势、自动隐藏、顶栏、底栏、居中动作与弹幕）
class PlayerControls extends StatefulWidget {
  const PlayerControls({
    super.key,
    required this.player,
    required this.interactions,
    required this.enabled,
    required this.fullscreen,
    required this.showOnPlaybackReady,
    required this.onFullscreen,
    this.desktopFullscreen = false,
    this.onDesktopFullscreen,
    required this.onBack,
    required this.onPrevious,
    required this.onNext,
    required this.title,
    required this.onTogglePlayback,
    required this.onEpisodes,
    required this.onSpeed,
    required this.onQuality,
    required this.speed,
    required this.qualityLabel,
    required this.onFocusSurface,
    this.showDanmaku = false,
    this.danmakuEnabled = false,
    this.danmakuStatus = '',
    this.swipeEnabled = false,
    this.episodeSwipeEnabled = true,
    this.panelOpen = false,
    this.onSeek,
    this.onComments,
    this.onDanmaku,
    this.onDanmakuSettings,
    this.onRetryDanmaku,
    this.onPush,
    this.onCast,
    this.casting = false,
    this.onPictureInPicture,
    this.pictureInPictureRequested = false,
    this.playbackRequested,
    this.enhancement,
    this.backgroundAudio = false,
    this.onToggleBackgroundAudio,
    this.episodeTransition = true,
    this.switchingEpisode = false,
    this.showTopBar = true,
    this.safeTopBar,
    this.showEpisodesAction = false,
    this.onSynopsis,
    this.onDownload,
  });

  final Player player;
  final bool? playbackRequested;
  final PlayerInteractions interactions;
  final bool enabled;
  final bool fullscreen;
  final bool showOnPlaybackReady;
  final VoidCallback onFullscreen;
  final bool desktopFullscreen;
  final VoidCallback? onDesktopFullscreen;
  final VoidCallback onBack;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String title;
  final VoidCallback onTogglePlayback;
  final Future<void> Function() onEpisodes;
  final Future<void> Function() onSpeed;
  final Future<void> Function() onQuality;
  final double speed;
  final String qualityLabel;
  final VoidCallback onFocusSurface;
  final bool showDanmaku;
  final bool danmakuEnabled;
  final String danmakuStatus;
  final bool swipeEnabled;
  final bool episodeSwipeEnabled;
  final bool panelOpen;
  final Future<void> Function(Duration)? onSeek;
  final Future<void> Function()? onComments;
  final Future<void> Function()? onDanmaku;
  final Future<void> Function()? onDanmakuSettings;
  final Future<void> Function()? onRetryDanmaku;
  final Future<void> Function()? onPush;
  final Future<void> Function()? onCast;
  final bool casting;
  final Future<void> Function()? onPictureInPicture;
  final bool pictureInPictureRequested;
  final VideoEnhancementController? enhancement;
  final bool backgroundAudio;
  final VoidCallback? onToggleBackgroundAudio;
  final bool episodeTransition;
  final bool switchingEpisode;
  final bool showTopBar;
  final bool? safeTopBar;
  final bool showEpisodesAction;
  final Future<void> Function()? onSynopsis;
  final Future<void> Function()? onDownload;

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _hideTimer;
  Timer? _bufferingTimer;
  bool _visible = true;
  bool _showBuffering = false;
  double? _seekValue;
  Offset? _lastDesktopHoverPosition;

  @override
  void initState() {
    super.initState();
    final initialSwipe = widget.interactions.episodeSwipeNotifier.value;
    _visible =
        widget.showOnPlaybackReady &&
        !initialSwipe.dragging &&
        initialSwipe.offsetY == 0.0;
    for (final stream in [
      widget.player.stream.duration,
      widget.player.stream.playing,
      widget.player.stream.buffering,
      widget.player.stream.volume,
    ]) {
      _subscriptions.add(
        stream.listen((_) {
          _syncBufferingIndicator();
          if (mounted) setState(() {});
        }),
      );
    }
    _subscriptions.add(
      widget.player.stream.playing.listen((playing) {
        if (!mounted || !widget.enabled) return;
        if (!playing) {
          if (widget.showOnPlaybackReady && !widget.switchingEpisode) {
            _show();
          }
        } else {
          _scheduleHide();
        }
      }),
    );
    widget.interactions.episodeSwipeNotifier.addListener(_onEpisodeSwipe);
    _syncBufferingIndicator();
    _scheduleHide();
  }

  void _onEpisodeSwipe() {
    if (!mounted) return;
    final swipe = widget.interactions.episodeSwipeNotifier.value;
    if ((swipe.dragging || swipe.offsetY != 0.0) && _visible) {
      _hide();
    }
  }

  @override
  void didUpdateWidget(PlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.interactions, widget.interactions)) {
      oldWidget.interactions.episodeSwipeNotifier.removeListener(
        _onEpisodeSwipe,
      );
      widget.interactions.episodeSwipeNotifier.addListener(_onEpisodeSwipe);
    }
    if (!widget.showOnPlaybackReady && oldWidget.showOnPlaybackReady) {
      _hide();
    }
    if (widget.enabled != oldWidget.enabled ||
        widget.panelOpen != oldWidget.panelOpen ||
        widget.fullscreen != oldWidget.fullscreen ||
        widget.desktopFullscreen != oldWidget.desktopFullscreen) {
      _seekValue = null;
      if (widget.fullscreen != oldWidget.fullscreen ||
          widget.desktopFullscreen != oldWidget.desktopFullscreen) {
        if (widget.enabled) {
          _show();
        }
      } else if (widget.enabled && !oldWidget.enabled) {
        if (widget.showOnPlaybackReady) {
          _show();
        } else {
          _hide();
        }
      }
    }
    if (widget.enabled != oldWidget.enabled ||
        widget.switchingEpisode != oldWidget.switchingEpisode ||
        widget.episodeTransition != oldWidget.episodeTransition ||
        widget.player != oldWidget.player) {
      _syncBufferingIndicator();
    }
  }

  @override
  void dispose() {
    widget.interactions.episodeSwipeNotifier.removeListener(_onEpisodeSwipe);
    _hideTimer?.cancel();
    _bufferingTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  void _syncBufferingIndicator() {
    final shouldBuffer =
        widget.enabled &&
        widget.episodeTransition &&
        !widget.switchingEpisode &&
        widget.player.state.buffering;
    if (!shouldBuffer) {
      _bufferingTimer?.cancel();
      _bufferingTimer = null;
      if (_showBuffering && mounted) {
        setState(() => _showBuffering = false);
      } else {
        _showBuffering = false;
      }
      return;
    }
    if (_showBuffering || _bufferingTimer != null) return;
    _bufferingTimer = Timer(const Duration(milliseconds: 500), () {
      _bufferingTimer = null;
      if (!mounted) return;
      final active =
          widget.enabled &&
          widget.episodeTransition &&
          !widget.switchingEpisode &&
          widget.player.state.buffering;
      if (active && !_showBuffering) {
        setState(() => _showBuffering = true);
      }
    });
  }

  void _show() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _hide() {
    _hideTimer?.cancel();
    if (_visible) setState(() => _visible = false);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!widget.player.state.playing || widget.panelOpen) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted &&
          _visible &&
          widget.player.state.playing &&
          !widget.panelOpen) {
        setState(() => _visible = false);
      }
    });
  }

  void _toggleVisibility() {
    if (_visible) {
      _hideTimer?.cancel();
      setState(() => _visible = false);
    } else {
      _show();
    }
  }

  void _handleDesktopHover(PointerHoverEvent event) {
    if (!widget.enabled && !widget.fullscreen && !widget.desktopFullscreen) {
      return;
    }
    final previous = _lastDesktopHoverPosition;
    if (previous != null && (event.position - previous).distanceSquared < 1.0) {
      return;
    }
    _lastDesktopHoverPosition = event.position;
    if (!_visible) {
      _show();
    } else {
      _scheduleHide();
    }
  }

  void _handleDesktopEnter(PointerEnterEvent event) {
    _lastDesktopHoverPosition = event.position;
  }

  Future<void> _panel(Future<void> Function() open) async {
    _hideTimer?.cancel();
    widget.interactions.cancel();
    await open();
    if (mounted) _show();
  }

  Future<void> _seekTo(Duration duration) async {
    if (widget.onSeek != null) {
      await widget.onSeek!(duration);
    } else {
      await widget.player.seek(duration);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.player.state;
    final duration = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds / 1000
        : 0.0;
    final isDesktop = AppLayout.isDesktop(context);
    final isTelevision = AppLayout.isTelevision(context);
    final hideDesktopCursor =
        isDesktop &&
        (widget.fullscreen || widget.desktopFullscreen) &&
        !_visible &&
        widget.enabled &&
        !widget.panelOpen &&
        !widget.backgroundAudio &&
        state.playing;

    return Focus(
      autofocus: false,
      canRequestFocus: false,
      child: MouseRegion(
        key: const ValueKey('player-mouse-cursor-region'),
        cursor: hideDesktopCursor ? SystemMouseCursors.none : MouseCursor.defer,
        onEnter: isDesktop ? _handleDesktopEnter : null,
        onHover: isDesktop ? _handleDesktopHover : null,
        onExit: isDesktop ? (_) => _lastDesktopHoverPosition = null : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = widget.swipeEnabled && !widget.fullscreen;
            return Stack(
              fit: StackFit.expand,
              children: [
                Listener(
                  key: const ValueKey('player-gesture-surface'),
                  behavior: HitTestBehavior.opaque,
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent &&
                        AppLayout.isDesktop(context)) {
                      widget.interactions.handleScrollVolume(
                        event.scrollDelta.dy,
                      );
                    }
                  },
                  onPointerDown: (event) {
                    widget.onFocusSurface();
                    widget.interactions.pointerDown(
                      event,
                      swipeEnabled: widget.swipeEnabled,
                      episodeSwipeEnabled: widget.episodeSwipeEnabled,
                      width: constraints.maxWidth,
                      height: constraints.maxHeight,
                    );
                  },
                  onPointerMove: widget.interactions.pointerMove,
                  onPointerUp: widget.interactions.pointerUp,
                  onPointerCancel: widget.interactions.pointerCancel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      widget.onFocusSurface();
                      if (widget.interactions.suppressTap) return;
                      _toggleVisibility();
                    },
                    onDoubleTap: () {
                      widget.onFocusSurface();
                      if (widget.interactions.suppressTap) return;
                      widget.onTogglePlayback();
                      _show();
                    },
                    child: Semantics(
                      identifier: 'player-surface',
                      label: '显示或隐藏播放控制',
                      button: true,
                    ),
                  ),
                ),
                if (_showBuffering && widget.enabled)
                  Center(
                    child: Transform.translate(
                      offset: const Offset(0, -76),
                      child: const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          semanticsLabel: '正在缓冲',
                        ),
                      ),
                    ),
                  ),
                AnimatedOpacity(
                  opacity: _visible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  child: ExcludeFocus(
                    excluding: !_visible || !isTelevision,
                    child: IgnorePointer(
                      ignoring: !_visible,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    AppColors.playerMaskTop,
                                    AppColors.transparent,
                                    AppColors.playerMaskBottom,
                                  ],
                                  stops: [0.0, 0.45, 1.0],
                                ),
                              ),
                            ),
                          ),

                          // 顶部导航栏
                          if (widget.showTopBar)
                            PlayerTopBarView(
                              title: widget.title,
                              fullscreen: widget.fullscreen,
                              compact: compact,
                              applySafeArea: widget.safeTopBar,
                              onBack: widget.onBack,
                              onFullscreen:
                                  widget.desktopFullscreen &&
                                      widget.onDesktopFullscreen != null
                                  ? widget.onDesktopFullscreen!
                                  : widget.onFullscreen,
                              casting: widget.casting,
                              onSynopsis: widget.onSynopsis != null
                                  ? () => _panel(widget.onSynopsis!)
                                  : null,
                              onDownload: widget.onDownload != null
                                  ? () => _panel(widget.onDownload!)
                                  : null,
                              onCast: widget.onCast != null
                                  ? () => _panel(widget.onCast!)
                                  : null,
                            ),

                          // 中央大播放/切集控制
                          if (widget.enabled)
                            PlayerCenterView(
                              playing:
                                  widget.playbackRequested ?? state.playing,
                              showSkip: true,
                              onTogglePlayback: () {
                                widget.onTogglePlayback();
                                _show();
                              },
                              onPrevious: widget.onPrevious,
                              onNext: widget.onNext,
                            ),

                          // 右上方轻量弹幕开关（避让中央按键）
                          if (widget.showDanmaku)
                            PlayerDanmakuButtonView(
                              enabled: widget.enabled,
                              danmakuEnabled: widget.danmakuEnabled,
                              danmakuStatus: widget.danmakuStatus,
                              swipeEnabled: widget.swipeEnabled,
                              canRetry: widget.onRetryDanmaku != null,
                              onTap:
                                  widget.enabled &&
                                      (widget.onRetryDanmaku != null ||
                                          widget.onDanmaku != null)
                                  ? () => _panel(
                                      widget.onRetryDanmaku ??
                                          widget.onDanmaku!,
                                    )
                                  : null,
                              onSettings: widget.onDanmakuSettings != null
                                  ? () => _panel(widget.onDanmakuSettings!)
                                  : null,
                            ),

                          // 底部控制与进度条
                          AnimatedSlide(
                            offset: _visible
                                ? Offset.zero
                                : const Offset(0, 0.4),
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeInOut,
                            child: RepaintBoundary(
                              child: _PlayerProgressScope(
                                player: widget.player,
                                active: _visible || _seekValue != null,
                                builder: (context, position, buffered) =>
                                    PlayerBottomBarView(
                                      constraints: constraints,
                                      fullscreen: widget.fullscreen,
                                      swipeEnabled: widget.swipeEnabled,
                                      enabled: widget.enabled,
                                      speed: widget.speed,
                                      qualityLabel: widget.qualityLabel,
                                      duration: duration,
                                      position: position,
                                      buffered: buffered,
                                      seekValue: _seekValue,
                                      volume: state.volume,
                                      backgroundAudio: widget.backgroundAudio,
                                      onToggleBackgroundAudio:
                                          widget.onToggleBackgroundAudio,
                                      onDismiss: _hide,
                                      onVolumeChange: widget.enabled
                                          ? (val) {
                                              widget.interactions
                                                  .setVolumeDirect(val);
                                              _show();
                                            }
                                          : null,
                                      onToggleMute: widget.enabled
                                          ? () {
                                              widget.interactions.toggleMute();
                                              _show();
                                            }
                                          : null,
                                      onSpeed: () => _panel(widget.onSpeed),
                                      onQuality: () => _panel(widget.onQuality),
                                      onFullscreen: widget.onFullscreen,
                                      desktopFullscreen:
                                          widget.desktopFullscreen,
                                      onDesktopFullscreen:
                                          widget.onDesktopFullscreen,
                                      onEpisodes: () =>
                                          _panel(widget.onEpisodes),
                                      showEpisodes: widget.showEpisodesAction,
                                      onComments: widget.onComments != null
                                          ? () => _panel(widget.onComments!)
                                          : null,
                                      onPush: widget.onPush != null
                                          ? () => _panel(widget.onPush!)
                                          : null,
                                      onPictureInPicture:
                                          widget.onPictureInPicture != null
                                          ? () => _panel(
                                              widget.onPictureInPicture!,
                                            )
                                          : null,
                                      pictureInPictureRequested:
                                          widget.pictureInPictureRequested,
                                      onSeekStart: (_) {
                                        _hideTimer?.cancel();
                                      },
                                      onSeekChange: (val) {
                                        _hideTimer?.cancel();
                                        setState(() => _seekValue = val);
                                      },
                                      onSeekEnd: (val) {
                                        _seekTo(
                                          Duration(
                                            milliseconds: (val * 1000).toInt(),
                                          ),
                                        );
                                        setState(() => _seekValue = null);
                                        _scheduleHide();
                                      },
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                PlayerGestureHudOverlay(interactions: widget.interactions),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PlayerProgressScope extends StatefulWidget {
  const _PlayerProgressScope({
    required this.player,
    required this.active,
    required this.builder,
  });

  final Player player;
  final bool active;
  final Widget Function(
    BuildContext context,
    double positionSeconds,
    double bufferedSeconds,
  )
  builder;

  @override
  State<_PlayerProgressScope> createState() => _PlayerProgressScopeState();
}

class _PlayerProgressScopeState extends State<_PlayerProgressScope> {
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _bufferSub;
  late Duration _position;
  late Duration _buffer;

  @override
  void initState() {
    super.initState();
    _syncStreams();
  }

  @override
  void didUpdateWidget(covariant _PlayerProgressScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player) ||
        oldWidget.active != widget.active) {
      _cancelStreams();
      _syncStreams();
    }
  }

  void _syncStreams() {
    _position = widget.player.state.position;
    _buffer = widget.player.state.buffer;
    if (!widget.active) return;
    _positionSub = widget.player.stream.position.listen((value) {
      if (!mounted || value == _position) return;
      setState(() => _position = value);
    });
    _bufferSub = widget.player.stream.buffer.listen((value) {
      if (!mounted || value == _buffer) return;
      setState(() => _buffer = value);
    });
  }

  void _cancelStreams() {
    _positionSub?.cancel();
    _positionSub = null;
    _bufferSub?.cancel();
    _bufferSub = null;
  }

  @override
  void dispose() {
    _cancelStreams();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = _position.inMilliseconds > 0
        ? _position.inMilliseconds / 1000
        : 0.0;
    final buffered = _buffer.inMilliseconds > 0
        ? _buffer.inMilliseconds / 1000
        : 0.0;
    return widget.builder(context, position, buffered);
  }
}
