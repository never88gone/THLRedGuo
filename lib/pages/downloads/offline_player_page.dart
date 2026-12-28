import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/background_audio_service.dart';
import 'package:THLRedLook/core/player/carplay_bridge_service.dart';
import 'package:THLRedLook/core/player/encrypted_playback.dart';
import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/player/mpv_lifecycle_guard.dart';
import 'package:THLRedLook/core/player/pip_manager.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/player/player_pip_coordinator.dart';
import 'package:THLRedLook/utils/media/video_output_size.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/screen/app_orientation.dart';
import 'package:THLRedLook/utils/screen/screen_wake_controller.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/downloads/offline_episodes_sheet.dart';
import 'package:THLRedLook/views/downloads/offline_player_bottom_bar.dart';
import 'package:THLRedLook/views/downloads/offline_player_top_bar.dart';
import 'package:THLRedLook/views/player/desktop_pip_overlay.dart';
import 'package:THLRedLook/views/player/player_gesture_hud_overlay.dart';
import 'package:THLRedLook/views/player/player_pip_placeholder_view.dart';
import 'package:THLRedLook/views/player/player_speed_sheet_view.dart';
import 'package:THLRedLook/views/player/player_swipe_stage_view.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

class OfflinePlayerPage extends StatefulWidget {
  const OfflinePlayerPage({
    super.key,
    required this.drama,
    required this.completedJobs,
    required this.initialIndex,
    required this.repository,
    required this.store,
    @visibleForTesting this.player,
    @visibleForTesting this.videoBuilder,
  });

  final Drama drama;
  final List<DownloadJob> completedJobs;
  final int initialIndex;
  final AppRepository repository;
  final LocalStore store;
  final Player? player;
  final Widget Function(BuildContext context, Widget controls)? videoBuilder;

  @override
  State<OfflinePlayerPage> createState() => _OfflinePlayerPageState();
}

class _OfflinePlayerPageState extends State<OfflinePlayerPage>
    with WindowListener, WidgetsBindingObserver {
  final EncryptedPlayback _encryptedPlayback = EncryptedPlayback();
  final FocusNode _playerFocus = FocusNode();
  final GlobalKey _videoCaptureKey = GlobalKey();
  final GlobalKey _videoPaneKey = GlobalKey();
  late int _currentIndex;
  int _openedIndex = -1;
  int _loadTicket = 0;
  Player? _player;
  bool _ownsPlayer = false;
  VideoController? _video;
  PlayerInteractions? _interactions;
  PlayerPipCoordinator? _pipCoordinator;
  PlaybackPlan? _currentPlan;
  bool _closed = false;
  bool _playIntent = true;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  Timer? _hideControlsTimer;
  bool _controlsVisible = true;
  Offset? _lastDesktopHoverPosition;
  bool _isSeeking = false;
  double _seekPositionMs = 0;
  bool _isFullScreen = false;
  bool _enteredDesktopFullScreen = false;
  bool _rotating = false;
  int _fullscreenGeneration = 0;
  DateTime? _ignoreDesktopLeaveUntil;
  bool? _appliedSystemFullScreen;
  AppOrientationController? _orientationController;
  DateTime? _lastSavedWatchAt;
  int? _lastSavedEpisode;
  int? _lastSavedSecond;
  double _aspectRatio = 9 / 16;
  double _speed = 1.0;
  String? _loadError;
  bool _loading = true;
  bool _switchingEpisode = false;
  bool _hasOpenedOnce = false;
  int? _prewarmedNextIndex;
  bool _foreground = true;

  bool get _isDesktopHost =>
      !kIsWeb &&
      (Platform.isMacOS || Platform.isWindows || Platform.isLinux) &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  DownloadJob get _currentJob => widget.completedJobs[_currentIndex];

  bool get _pictureInPictureVisible => _pipCoordinator?.isVisible ?? false;
  bool get _pictureInPictureRequested => _pipCoordinator?.requested ?? false;
  bool get _canUsePictureInPicture {
    final coordinator = _pipCoordinator;
    if (coordinator == null) return false;
    return !AppLayout.isTelevision(context) && coordinator.canUse;
  }

  DramaDetail get _offlineDetail => DramaDetail(
    widget.drama,
    widget.completedJobs.map((j) => j.episode).toList(growable: false),
  );

  void _initPipCoordinator() {
    final player = _player;
    if (player == null) return;
    _pipCoordinator = PlayerPipCoordinator(
      getContext: () => context,
      isMounted: () => mounted,
      isClosed: () => _closed,
      getDetail: () => _offlineDetail,
      getCurrentIndex: () => _currentIndex,
      setCurrentIndex: (idx) {
        if (idx >= 0 && idx < widget.completedJobs.length) {
          _currentIndex = idx;
          _openedIndex = idx;
          _saveWatchProgress(force: true);
        }
      },
      getPlan: () => _currentPlan,
      getPlayer: () => player,
      getRequestedQuality: () => 0,
      getSpeed: () => _speed,
      getAspectRatio: () => _aspectRatio,
      getVideoPaneKey: () => _videoPaneKey,
      isFeed: false,
      isLocalOnly: true,
      getPlayIntent: () => _playIntent,
      getIsLoading: () => _loading,
      getError: () => _loadError,
      getOpenedIndex: () => _openedIndex,
      getLifecycleState: () => _lifecycleState,
      getStore: () => widget.store,
      getEncryptedPlayback: () => _encryptedPlayback,
      onStatusChanged: () {
        if (mounted && !_closed) setState(() {});
      },
      onEpisodeAdvanced: (_) {},
      onPlay: (idx, {position = 0.0}) async {
        if (idx >= 0 && idx < widget.completedJobs.length) {
          _switchEpisode(idx, resumePositionSeconds: position);
        }
      },
      onSeekTo: (target) async {
        await player.seek(target);
        _saveWatchProgress(force: true);
      },
      onDismissOverlays: () {
        _interactions?.cancel();
        if (!mounted || _closed) return;
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
        if (_controlsVisible) {
          setState(() => _controlsVisible = false);
        }
      },
      onNotice: (msg) {
        if (!mounted || _closed) return;
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(msg)));
      },
      onApplyLifecycleVisibility: ({pauseWhenHidden = true}) {
        if (_closed || !mounted) return;
        final visible =
            _lifecycleState == AppLifecycleState.resumed ||
            _lifecycleState == AppLifecycleState.inactive ||
            _pictureInPictureVisible;
        _foreground = visible;
        _syncPlaybackWakeLock();
        if (!visible &&
            pauseWhenHidden &&
            !_pictureInPictureVisible &&
            !widget.store.playbackPreferences.backgroundAudio) {
          unawaited(player.pause().catchError((Object _) {}));
        }
      },
    );
    _pipCoordinator!.configure();
  }

  Future<void> _enterPictureInPicture() async {
    final coordinator = _pipCoordinator;
    if (coordinator == null) return;
    await coordinator.enterPictureInPicture();
  }

  Future<void> _restoreFromPictureInPicture() async {
    final coordinator = _pipCoordinator;
    if (coordinator == null) return;
    await coordinator.restoreFromPictureInPicture();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CarPlayBridgeService.instance.registerInAppPauseCallback(this, () {
      final p = _player;
      if (mounted && p != null && p.state.playing) {
        unawaited(p.pause());
        _saveWatchProgress(force: true);
      }
    });
    unawaited(CarPlayBridgeService.instance.stopCarPlayPlayback());
    _currentIndex = widget.initialIndex.clamp(
      0,
      widget.completedJobs.length - 1,
    );
    _speed = widget.store.playbackPreferences.speed;
    if (_isDesktopHost && widget.videoBuilder == null) {
      windowManager.addListener(this);
      final gen = _fullscreenGeneration;
      unawaited(
        windowManager
            .isFullScreen()
            .then((full) {
              if (mounted &&
                  gen == _fullscreenGeneration &&
                  full &&
                  !_isFullScreen) {
                setState(() => _isFullScreen = true);
              }
            })
            .catchError((Object _) {}),
      );
    }
    final injectedPlayer = widget.player;
    if (widget.videoBuilder == null || injectedPlayer != null) {
      _ownsPlayer = injectedPlayer == null && widget.videoBuilder == null;
      if (injectedPlayer != null) {
        _player = injectedPlayer;
      } else if (Platform.isAndroid || Platform.isIOS) {
        _player = LunaExoPlayer();
      } else {
        final bufferBytes =
            widget.store.playbackPreferences.bufferSizeMb * 1024 * 1024;
        final native = MpvLifecycleGuard.createPlayer(
          configuration: PlayerConfiguration(
            bufferSize: bufferBytes,
            logLevel: MPVLogLevel.error,
          ),
        );
        _player = native;
        _video = VideoController(
          native,
          configuration: VideoControllerConfiguration(
            enableHardwareAcceleration: !Platform.isIOS,
            hwdec: Platform.isWindows ? 'auto-copy-safe' : 'auto-safe',
          ),
        );
      }
      if (widget.videoBuilder == null) {
        _videoParamsSub = _player!.stream.videoParams.listen(
          _syncVideoAspectRatio,
        );
        _playingSub = _player!.stream.playing.listen((playing) {
          if (!playing) {
            _hideControlsTimer?.cancel();
            _saveWatchProgress(force: true);
          } else if (_controlsVisible && !_isSeeking) {
            _startHideControlsTimer();
          }
          if (mounted) setState(() {});
          if (BackgroundAudioService.instance.isRunning) {
            unawaited(
              BackgroundAudioService.instance.update(
                isPlaying: playing,
                positionMs: _player?.state.position.inMilliseconds,
                durationMs: _player?.state.duration.inMilliseconds,
              ),
            );
          }
          _syncPlaybackWakeLock();
        });
        _initPlayback();
      } else {
        _loading = false;
      }
      BackgroundAudioService.instance.registerCallbacks(
        onTogglePlayback: () => unawaited(_player?.playOrPause()),
        onPrevious: () {
          if (_currentIndex > 0) _switchEpisode(_currentIndex - 1);
        },
        onNext: () {
          if (_currentIndex + 1 < widget.completedJobs.length) {
            _switchEpisode(_currentIndex + 1);
          }
        },
      );
      unawaited(
        BackgroundAudioService.instance.setPolicy(
          widget.store.playbackPreferences.backgroundAudio,
        ),
      );
      _interactions = PlayerInteractions(
        player: _player!,
        available: () =>
            mounted &&
            !_loading &&
            _loadError == null &&
            _player != null &&
            _player!.state.duration > Duration.zero,
        baseSpeed: () => _speed,
        canEpisodePrevious: () => _currentIndex > 0,
        canEpisodeNext: () => _currentIndex + 1 < widget.completedJobs.length,
        onTogglePlayback: () {
          final player = _player;
          if (player == null) return;
          player.playOrPause();
          _startHideControlsTimer();
        },
        onFullscreen: () => unawaited(_toggleFullScreen()),
        onDesktopFullscreen: _isDesktopHost
            ? () => unawaited(_toggleFullScreen())
            : null,
        onSpeedChanged: (nextSpeed) => unawaited(_applySpeed(nextSpeed)),
        onEpisode: (direction) {
          final next = _currentIndex + direction;
          if (next < 0) return '已是第一集';
          if (next >= widget.completedJobs.length) return '已是最后一集';
          _switchEpisode(next);
          return '播放第 ${widget.completedJobs[next].episode.number} 集';
        },
        onSeek: (target) async {
          final player = _player;
          if (player == null) return;
          await player.seek(target);
          _saveWatchProgress(force: true);
          if (mounted) {
            _startHideControlsTimer();
          }
        },
      );
      _interactions!.episodeSwipeNotifier.addListener(
        _handleEpisodeSwipeChanged,
      );
      _initPipCoordinator();
    } else {
      _loading = false;
    }
    _startHideControlsTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _orientationController = AppOrientationScope.maybeOf(context);
    _scheduleSystemUi();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.inactive) {
      final bgAudio = widget.store.playbackPreferences.backgroundAudio;
      if (!bgAudio &&
          (_pipCoordinator?.shouldAutoEnter ?? false) &&
          !_pictureInPictureVisible &&
          defaultTargetPlatform == TargetPlatform.android) {
        unawaited(_enterPictureInPicture());
      }
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = _pictureInPictureVisible;
      _syncPlaybackWakeLock();
      _saveWatchProgress(force: true);
      final bgAudio = widget.store.playbackPreferences.backgroundAudio;
      final playing = _player?.state.playing ?? false;
      if (_pictureInPictureVisible) {
        return;
      }
      if (!bgAudio && (_pipCoordinator?.shouldAutoEnter ?? false)) {
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          _pipCoordinator?.syncNativeConfig();
          return;
        }
        unawaited(_enterPictureInPicture());
        return;
      }
      if (bgAudio && playing) {
        unawaited(
          BackgroundAudioService.instance.start(
            title: widget.drama.title,
            episode: '第 ${_currentJob.episode.number} 集',
            isPlaying: true,
            positionMs: _player?.state.position.inMilliseconds,
            durationMs: _player?.state.duration.inMilliseconds,
          ),
        );
        return;
      }
      unawaited(
        _player?.pause().catchError((Object _) {}) ?? Future<void>.value(),
      );
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(BackgroundAudioService.instance.stop());
      _syncPlaybackWakeLock();
      _pipCoordinator?.syncNativeConfig();
      if (!_isDesktopHost && _isFullScreen) {
        _scheduleSystemUi(force: true);
      }
      if (Platform.isAndroid) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Future<void>.delayed(const Duration(milliseconds: 80), () {
            final player = _player;
            if (!mounted ||
                _loading ||
                _loadError != null ||
                player is! LunaExoPlayer ||
                player.state.playing) {
              return;
            }
            unawaited(player.refreshPausedFrame());
          });
        });
      }
    }
  }

  @override
  void didChangeMetrics() {
    if (!_isDesktopHost && _isFullScreen) {
      _scheduleSystemUi(force: true);
    }
  }

  void _saveWatchProgress({bool force = false}) {
    final player = _player;
    if (player == null || !mounted || _isSeeking) return;
    final durationMs = player.state.duration.inMilliseconds;
    if (durationMs <= 0) return;
    final totalSec = player.state.duration.inSeconds.toDouble();
    if (totalSec <= 0) return;
    final posSec = player.state.position.inSeconds.toDouble();
    final epNum = _currentJob.episode.number;
    final now = DateTime.now();
    final secInt = posSec.floor();
    if (!force) {
      if (_lastSavedEpisode == epNum && _lastSavedSecond == secInt) {
        return;
      }
      if (_lastSavedEpisode == epNum &&
          _lastSavedWatchAt != null &&
          now.difference(_lastSavedWatchAt!) < const Duration(seconds: 5)) {
        return;
      }
    }
    _lastSavedWatchAt = now;
    _lastSavedEpisode = epNum;
    _lastSavedSecond = secInt;
    widget.store.saveWatch(
      WatchEntry(
        drama: widget.drama,
        episode: epNum,
        position: posSec,
        duration: totalSec,
        updatedAt: now,
      ),
    );
  }

  Future<void> _initPlayback({double? resumePositionSeconds}) async {
    final player = _player;
    if (player == null) return;
    final ticket = ++_loadTicket;
    final job = _currentJob;
    _playIntent = true;
    setState(() {
      if (!_hasOpenedOnce) {
        _loading = true;
      }
      _loadError = null;
    });

    try {
      await _encryptedPlayback.cancel();
      if (!mounted || ticket != _loadTicket) return;
      final plan = await widget.repository.localPlayback(
        widget.drama,
        job.episode,
      );
      if (!mounted || ticket != _loadTicket) return;
      if (plan == null || !plan.local || plan.url.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _switchingEpisode = false;
            _loadError = '未找到已下载的离线视频文件';
          });
        }
        return;
      }

      var resolvedPlan = plan;
      if (resolvedPlan.decryptionKey.isNotEmpty &&
          (Platform.isAndroid || Platform.isIOS)) {
        resolvedPlan = await _encryptedPlayback.prepare(resolvedPlan);
        if (!mounted || ticket != _loadTicket) return;
      }

      final platform = player.platform;
      if (platform is NativePlayer) {
        final bufferMb = widget.store.playbackPreferences.bufferSizeMb;
        final maxBytes = '${bufferMb * 1024 * 1024}';
        final backBytes = '${(bufferMb ~/ 4).clamp(2, 64) * 1024 * 1024}';
        final cacheSecs =
            '${widget.store.playbackPreferences.cacheDurationSecs}';
        if (Platform.isWindows) {
          await platform.setProperty('vd-lavc-threads', '0');
          await platform.setProperty('framedrop', 'vo');
          await platform.setProperty('demuxer-max-bytes', maxBytes);
          await platform.setProperty('demuxer-max-back-bytes', backBytes);
          await platform.setProperty('demuxer-readahead-secs', cacheSecs);
        }
        await platform.setProperty(
          'demuxer-lavf-o',
          [
            'seg_max_retry=3',
            'strict=experimental',
            'allowed_extensions=ALL',
            'protocol_whitelist=[file,crypto,data]',
            if (resolvedPlan.decryptionKey.isNotEmpty)
              'decryption_key=${resolvedPlan.decryptionKey}',
          ].join(','),
        );
      }

      final watched = widget.store.watched(widget.drama.id);
      final resumeMs =
          resumePositionSeconds != null && resumePositionSeconds > 0
          ? (resumePositionSeconds * 1000).round()
          : (watched != null &&
                watched.episode == job.episode.number &&
                !watched.finished)
          ? (watched.position * 1000).toInt()
          : 0;

      _currentPlan = resolvedPlan;
      await player.open(
        Media(
          resolvedPlan.url,
          extras: {
            if (resolvedPlan.decryptionKey.isNotEmpty)
              'decryptionKey': resolvedPlan.decryptionKey,
          },
        ),
      );
      if (!mounted || ticket != _loadTicket) return;
      _syncVideoAspectRatio();
      if (resumeMs > 0) {
        await player.seek(Duration(milliseconds: resumeMs));
      }
      if (_speed != 1.0) {
        await player.setRate(_speed);
      }

      _completedSub?.cancel();
      _completedSub = player.stream.completed.listen((completed) {
        if (completed && mounted) {
          if (_currentIndex + 1 < widget.completedJobs.length) {
            _switchEpisode(_currentIndex + 1);
          }
        }
      });

      _positionSub?.cancel();
      _positionSub = player.stream.position.listen((pos) {
        _saveWatchProgress();
        _maybePrewarmNextOfflineEpisode(pos);
      });

      if (mounted) {
        _openedIndex = _currentIndex;
        setState(() {
          _loading = false;
          _switchingEpisode = false;
          _hasOpenedOnce = true;
        });
        _syncPlaybackWakeLock();
        _pipCoordinator?.syncNativeConfig();
        if (_pipCoordinator?.active == true) {
          _pipCoordinator?.syncSession();
        }
        if (BackgroundAudioService.instance.isRunning) {
          unawaited(
            BackgroundAudioService.instance.update(
              title: widget.drama.title,
              episode: '第 ${job.episode.number} 集',
              isPlaying: player.state.playing,
              positionMs: player.state.position.inMilliseconds,
              durationMs: player.state.duration.inMilliseconds,
            ),
          );
        }
      }
      _syncVideoAspectRatio();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _switchingEpisode = false;
          _loadError = '加载离线视频失败: $e';
        });
        _syncPlaybackWakeLock();
      }
    }
  }

  void _syncVideoAspectRatio([VideoParams? parameters]) {
    final player = _player;
    if (!mounted || player == null) return;
    double? nextRatio;
    final size = videoDisplaySize(parameters ?? player.state.videoParams);
    if (size != null && size.height > 0) {
      nextRatio = size.width / size.height;
    } else if (player is LunaExoPlayer) {
      final controller = player.controller;
      if (controller != null &&
          controller.value.isInitialized &&
          controller.value.size.height > 0) {
        final rawRatio = controller.value.aspectRatio;
        if (rawRatio.isFinite && rawRatio > 0) {
          nextRatio = rawRatio;
        }
      }
    }
    if (nextRatio == null) {
      final w = player.state.width ?? 0;
      final h = player.state.height ?? 0;
      if (w > 0 && h > 0) {
        nextRatio = w / h;
      }
    }
    if (nextRatio == null || !nextRatio.isFinite || nextRatio <= 0) return;
    final wasLandscape = _aspectRatio >= 1;
    final nowLandscape = nextRatio >= 1;
    _aspectRatio = nextRatio;
    if (_isFullScreen &&
        !_isDesktopHost &&
        !AppLayout.isTelevision(context) &&
        !AppDevice.isPadDevice &&
        !AppDevice.isMacOSHostedDevice &&
        wasLandscape != nowLandscape) {
      unawaited(
        (_orientationController?.setPlayback(
                  this,
                  fullscreen: true,
                  aspectRatio: _aspectRatio,
                ) ??
                SystemChrome.setPreferredOrientations(
                  AppOrientationController.orientations(
                    television: false,
                    fullscreen: true,
                    aspectRatio: _aspectRatio,
                  ),
                ))
            .catchError((Object _) {}),
      );
      _scheduleSystemUi(force: true);
    }
  }

  void _syncPlaybackWakeLock() {
    final shouldKeepAwake =
        mounted &&
        widget.videoBuilder == null &&
        _foreground &&
        !_loading &&
        _loadError == null &&
        (_player?.state.playing ?? false);
    ScreenWakeController.instance.setPlaybackAwakeSync(this, shouldKeepAwake);
    unawaited(
      ScreenWakeController.instance.setPlaybackAwake(this, shouldKeepAwake),
    );
  }

  void _maybePrewarmNextOfflineEpisode(Duration position) {
    if (!mounted || !Platform.isAndroid || _player is! LunaExoPlayer) {
      return;
    }
    final nextIndex = _currentIndex + 1;
    if (nextIndex >= widget.completedJobs.length ||
        _prewarmedNextIndex == nextIndex) {
      return;
    }
    final player = _player as LunaExoPlayer;
    final duration = player.state.duration;
    if (duration <= Duration.zero ||
        position < const Duration(milliseconds: 1200)) {
      return;
    }
    _prewarmedNextIndex = nextIndex;
    final nextJob = widget.completedJobs[nextIndex];
    unawaited(() async {
      try {
        final plan = await widget.repository.localPlayback(
          widget.drama,
          nextJob.episode,
        );
        if (!mounted ||
            _currentIndex + 1 != nextIndex ||
            plan == null ||
            !plan.local ||
            plan.decryptionKey.isNotEmpty ||
            plan.url.isEmpty) {
          return;
        }
        await player.prepareNext(Media(plan.url));
      } catch (_) {}
    }());
  }

  void _handleEpisodeSwipeChanged() {
    final swipe = _interactions?.episodeSwipeNotifier.value;
    if (swipe == null || !mounted) return;
    if ((swipe.dragging || swipe.offsetY != 0.0) && _controlsVisible) {
      _hideControlsTimer?.cancel();
      setState(() => _controlsVisible = false);
    }
  }

  void _switchEpisode(int index, {double? resumePositionSeconds}) {
    if (index < 0 || index >= widget.completedJobs.length) return;
    _saveWatchProgress(force: true);
    _prewarmedNextIndex = null;
    setState(() {
      _currentIndex = index;
      _switchingEpisode = true;
    });
    _initPlayback(resumePositionSeconds: resumePositionSeconds);
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _player?.state.playing == true && !_isSeeking) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _startHideControlsTimer();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _handleDesktopHover(PointerHoverEvent event) {
    final previous = _lastDesktopHoverPosition;
    if (previous != null && (event.position - previous).distanceSquared < 1.0) {
      return;
    }
    _lastDesktopHoverPosition = event.position;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _startHideControlsTimer();
  }

  void _handleDesktopEnter(PointerEnterEvent event) {
    _lastDesktopHoverPosition = event.position;
  }

  void _scheduleSystemUi({bool force = false}) {
    if (_isDesktopHost || AppDevice.isMacOSHostedDevice) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fullscreen = _isFullScreen;
      if (!force && _appliedSystemFullScreen == fullscreen) return;
      _appliedSystemFullScreen = fullscreen;
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ).catchError((Object _) {}),
      );
    });
  }

  @override
  void onWindowEnterFullScreen() {
    if (!mounted) return;
    _fullscreenGeneration++;
    _ignoreDesktopLeaveUntil = null;
    if (!_isFullScreen) {
      setState(() => _isFullScreen = true);
    }
  }

  @override
  void onWindowLeaveFullScreen() {
    if (!mounted) return;
    final guardUntil = _ignoreDesktopLeaveUntil;
    if (guardUntil != null && DateTime.now().isBefore(guardUntil)) {
      return;
    }
    _fullscreenGeneration++;
    setState(() {
      _isFullScreen = false;
      _enteredDesktopFullScreen = false;
    });
  }

  Future<void> _toggleFullScreen() async {
    if (_rotating) return;
    final target = !_isFullScreen;
    final previous = _isFullScreen;
    final previousEntered = _enteredDesktopFullScreen;
    final television = AppLayout.isTelevision(context);
    _fullscreenGeneration++;
    _rotating = true;
    setState(() {
      _isFullScreen = target;
      _controlsVisible = true;
      if (_isDesktopHost) {
        _enteredDesktopFullScreen = target;
      }
    });
    _startHideControlsTimer();
    try {
      if (_isDesktopHost) {
        try {
          if (target) {
            _ignoreDesktopLeaveUntil = DateTime.now().add(
              const Duration(milliseconds: 1200),
            );
          } else {
            _ignoreDesktopLeaveUntil = null;
          }
          final currentNative = await windowManager.isFullScreen();
          if (currentNative != target) {
            await windowManager.setFullScreen(target);
          }
          WindowsWindowTitleBar.syncWindowState();
        } on MissingPluginException {
          _ignoreDesktopLeaveUntil = null;
        }
      } else {
        if (!television &&
            !AppDevice.isPadDevice &&
            !AppDevice.isMacOSHostedDevice) {
          if (target) {
            await (_orientationController?.setPlayback(
                  this,
                  fullscreen: true,
                  aspectRatio: _aspectRatio,
                ) ??
                SystemChrome.setPreferredOrientations(
                  AppOrientationController.orientations(
                    television: false,
                    fullscreen: true,
                    aspectRatio: _aspectRatio,
                  ),
                ));
          } else {
            await (_orientationController?.releasePlayback(this) ??
                SystemChrome.setPreferredOrientations(
                  AppOrientationController.orientations(television: false),
                ));
          }
        }
        _scheduleSystemUi(force: true);
      }
    } catch (_) {
      _ignoreDesktopLeaveUntil = null;
      if (mounted) {
        setState(() {
          _isFullScreen = previous;
          _enteredDesktopFullScreen = previousEntered;
        });
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('无法切换全屏，请重试')));
      }
    } finally {
      _rotating = false;
      if (mounted && !AppLayout.isTelevision(context)) {
        _playerFocus.requestFocus();
      }
    }
  }

  void _showOfflineEpisodes() {
    _startHideControlsTimer();
    OfflineEpisodesSheet.show(
      context: context,
      completedJobs: widget.completedJobs,
      currentIndex: _currentIndex,
      onSelectEpisode: _switchEpisode,
    );
  }

  Future<void> _applySpeed(double speed) async {
    if (!mounted) return;
    setState(() => _speed = speed);
    final interactions = _interactions;
    if (interactions != null) {
      await interactions.applySpeed();
    } else {
      await _player?.setRate(speed);
    }
    unawaited(
      widget.store
          .setPlaybackPreferences(
            widget.store.playbackPreferences.copyWith(speed: speed),
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> _showSpeedSheet() async {
    _hideControlsTimer?.cancel();
    final chosen = await PlayerSpeedSheetView.show(
      context: context,
      currentSpeed: _speed,
      onSpeedSelected: (speed) => unawaited(_applySpeed(speed)),
    );
    if (chosen != null && chosen != _speed) {
      await _applySpeed(chosen);
    }
    if (mounted) {
      _startHideControlsTimer();
    }
  }

  @override
  void dispose() {
    final retainStream =
        Platform.isIOS &&
        _pictureInPictureVisible &&
        _currentPlan != null &&
        _encryptedPlayback.isStreamPlan(_currentPlan!);
    if (retainStream) {
      PipManager.instance.retainPlaybackResource(_encryptedPlayback.close);
    }
    _closed = true;
    _pipCoordinator?.syncNativeConfig(force: true);
    _pipCoordinator?.dispose();
    ScreenWakeController.instance.setPlaybackAwakeSync(this, false);
    unawaited(ScreenWakeController.instance.setPlaybackAwake(this, false));
    CarPlayBridgeService.instance.unregisterInAppPauseCallback(this);
    BackgroundAudioService.instance.unregisterCallbacks();
    unawaited(BackgroundAudioService.instance.stop(clearPolicy: true));
    _saveWatchProgress(force: true);
    _loadTicket++;
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _completedSub?.cancel();
    _positionSub?.cancel();
    _playingSub?.cancel();
    _videoParamsSub?.cancel();
    if (!retainStream) {
      unawaited(_encryptedPlayback.close());
    }
    if (_isDesktopHost) {
      if (widget.videoBuilder == null) {
        windowManager.removeListener(this);
      }
      if (_enteredDesktopFullScreen) {
        unawaited(
          windowManager
              .setFullScreen(false)
              .catchError((Object _) {})
              .whenComplete(WindowsWindowTitleBar.syncWindowState),
        );
      }
    } else if (_isFullScreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.edgeToEdge,
        ).catchError((Object _) {}),
      );
      final release = _orientationController?.releasePlayback(this);
      if (release != null) {
        unawaited(release.catchError((Object _) {}));
      } else if (!AppDevice.isTelevisionDevice &&
          !AppDevice.isMacOSHostedDevice) {
        unawaited(
          SystemChrome.setPreferredOrientations(
            AppOrientationController.orientations(television: false),
          ).catchError((Object _) {}),
        );
      }
    }
    _interactions?.episodeSwipeNotifier.removeListener(
      _handleEpisodeSwipeChanged,
    );
    _interactions?.dispose();
    _playerFocus.dispose();
    if (_ownsPlayer) {
      unawaited(MpvLifecycleGuard.disposePlayer(_player));
    }
    super.dispose();
  }

  Widget _buildBottomBar(BuildContext context) {
    final player = _player;
    if (player == null) {
      return OfflinePlayerBottomBar(
        currentPos: Duration.zero,
        totalDur: Duration.zero,
        isPlaying: false,
        isSeeking: _isSeeking,
        seekPositionMs: _seekPositionMs,
        isFullScreen: _isFullScreen,
        episodeCount: widget.completedJobs.length,
        onSeekStart: () {
          _isSeeking = true;
          _hideControlsTimer?.cancel();
        },
        onSeekChanged: (val) => setState(() => _seekPositionMs = val),
        onSeekEnd: (val) {
          player?.seek(Duration(milliseconds: val.toInt()));
          _isSeeking = false;
          _startHideControlsTimer();
        },
        onPlayPause: () {},
        onReplay10: () {},
        onForward10: () {},
        onShowEpisodes: _showOfflineEpisodes,
        onToggleFullScreen: _toggleFullScreen,
        speed: _speed,
        onShowSpeed: _showSpeedSheet,
      );
    }

    return StreamBuilder<bool>(
      stream: player.stream.playing,
      builder: (context, playingSnap) {
        final isPlaying = playingSnap.data ?? player.state.playing;
        return StreamBuilder<Duration>(
          stream: player.stream.duration,
          builder: (context, durSnapshot) {
            final totalDur = durSnapshot.data ?? player.state.duration;
            return StreamBuilder<Duration>(
              stream: (_controlsVisible || _isSeeking)
                  ? player.stream.position
                  : null,
              initialData: player.state.position,
              builder: (context, posSnapshot) {
                final currentPos = (_controlsVisible || _isSeeking)
                    ? (posSnapshot.data ?? player.state.position)
                    : player.state.position;
                return ListenableBuilder(
                  listenable: _interactions ?? const _NoopListenable(),
                  builder: (context, _) {
                    final gestureSeeking =
                        !_isSeeking && (_interactions?.isSeekActive ?? false);
                    final effectiveIsSeeking = _isSeeking || gestureSeeking;
                    final effectiveSeekMs = _isSeeking
                        ? _seekPositionMs
                        : (gestureSeeking
                              ? _interactions!.hudState.position.inMilliseconds
                                    .toDouble()
                              : 0.0);
                    return OfflinePlayerBottomBar(
                      currentPos: currentPos,
                      totalDur: totalDur,
                      isPlaying: isPlaying,
                      isSeeking: effectiveIsSeeking,
                      seekPositionMs: effectiveSeekMs,
                      isFullScreen: _isFullScreen,
                      episodeCount: widget.completedJobs.length,
                      onSeekStart: () {
                        _isSeeking = true;
                        _hideControlsTimer?.cancel();
                      },
                      onSeekChanged: (val) =>
                          setState(() => _seekPositionMs = val),
                      onSeekEnd: (val) {
                        player.seek(Duration(milliseconds: val.toInt()));
                        _isSeeking = false;
                        _startHideControlsTimer();
                      },
                      onPlayPause: () {
                        player.playOrPause();
                        _startHideControlsTimer();
                      },
                      onReplay10: () {
                        final target =
                            player.state.position - const Duration(seconds: 10);
                        player.seek(
                          target < Duration.zero ? Duration.zero : target,
                        );
                        _startHideControlsTimer();
                      },
                      onForward10: () {
                        final target =
                            player.state.position + const Duration(seconds: 10);
                        player.seek(
                          target > player.state.duration
                              ? player.state.duration
                              : target,
                        );
                        _startHideControlsTimer();
                      },
                      onShowEpisodes: _showOfflineEpisodes,
                      onToggleFullScreen: _toggleFullScreen,
                      speed: _speed,
                      onShowSpeed: _showSpeedSheet,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildGestureSurface(BuildContext context) {
    final interactions = _interactions;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Listener(
          key: const ValueKey('offline-player-gesture-surface'),
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && AppLayout.isDesktop(context)) {
              interactions?.handleScrollVolume(event.scrollDelta.dy);
            }
          },
          onPointerDown: (event) {
            _playerFocus.requestFocus();
            interactions?.pointerDown(
              event,
              swipeEnabled: !AppLayout.isTelevision(context),
              episodeSwipeEnabled:
                  widget.store.playbackPreferences.verticalEpisodeSwipe,
              allowMouseSeek: true,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
            );
          },
          onPointerMove: interactions?.pointerMove,
          onPointerUp: interactions?.pointerUp,
          onPointerCancel: interactions?.pointerCancel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _playerFocus.requestFocus();
              if (interactions?.suppressTap == true) return;
              _toggleControls();
            },
            onDoubleTap: interactions == null
                ? null
                : () {
                    _playerFocus.requestFocus();
                    if (interactions.available()) {
                      _player?.playOrPause();
                      _startHideControlsTimer();
                    }
                  },
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }

  Widget _buildFeedbackBanner(PlayerInteractions interactions) {
    return ListenableBuilder(
      listenable: interactions,
      builder: (context, _) {
        final msg = interactions.feedback;
        if (msg.isEmpty) return const SizedBox.shrink();
        return IgnorePointer(
          child: Align(
            alignment: const Alignment(0, -0.68),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.playerGestureHudBackground,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                msg,
                style: const TextStyle(color: AppColors.white, fontSize: 13),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildControls(BuildContext context) {
    final interactions = _interactions;
    final controls = AnimatedOpacity(
      opacity: _controlsVisible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 200),
      child: ExcludeFocus(
        excluding: !_controlsVisible || !AppLayout.isTelevision(context),
        child: IgnorePointer(
          ignoring: !_controlsVisible,
          child: Stack(
            fit: StackFit.expand,
            children: [
              OfflinePlayerTopBar(
                drama: widget.drama,
                episodeNumber: _currentJob.episode.number,
                onBack: () => Navigator.of(context).maybePop(),
                onPictureInPicture: _canUsePictureInPicture
                    ? () => unawaited(_enterPictureInPicture())
                    : null,
                pictureInPictureRequested: _pictureInPictureRequested,
              ),
              _buildBottomBar(context),
            ],
          ),
        ),
      ),
    );
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        _buildGestureSurface(context),
        controls,
        if (interactions != null) ...[
          PlayerGestureHudOverlay(interactions: interactions),
          _buildFeedbackBanner(interactions),
        ],
      ],
    );
    if (!_isDesktopHost) return stack;
    final hideDesktopCursor =
        _isFullScreen &&
        !_controlsVisible &&
        !_isSeeking &&
        !_loading &&
        _loadError == null &&
        (_player?.state.playing ?? false) &&
        !_pictureInPictureVisible;
    return MouseRegion(
      key: const ValueKey('offline-player-mouse-cursor-region'),
      cursor: hideDesktopCursor ? SystemMouseCursors.none : MouseCursor.defer,
      onEnter: _handleDesktopEnter,
      onHover: _handleDesktopHover,
      onExit: (_) => _lastDesktopHoverPosition = null,
      child: stack,
    );
  }

  Widget _wrapSwipeStage({required Widget child, GlobalKey? videoCaptureKey}) {
    final interactions = _interactions;
    if (interactions == null) return child;
    final episodes = widget.completedJobs
        .map((job) => job.episode)
        .toList(growable: false);
    return PlayerSwipeStageView(
      interactions: interactions,
      drama: widget.drama,
      episodes: episodes,
      currentIndex: _currentIndex,
      switchingEpisode: _switchingEpisode,
      loading: _loading,
      error: _loadError,
      repository: widget.repository,
      videoCaptureKey: videoCaptureKey,
      videoFit: widget.store.playbackPreferences.videoScaleMode.boxFit,
      videoAlignment: widget.store.playbackPreferences.videoScaleMode.alignment,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.videoBuilder != null
        ? Scaffold(
            backgroundColor: AppColors.black,
            body: _wrapSwipeStage(
              child: widget.videoBuilder!(context, _buildControls(context)),
            ),
          )
        : _buildVideoScaffold(context);

    final withKeys = _interactions == null
        ? child
        : Focus(
            focusNode: _playerFocus,
            autofocus: true,
            onKeyEvent: (_, event) {
              final focusedWidget =
                  FocusManager.instance.primaryFocus?.context?.widget;
              if (!_playerFocus.hasFocus || focusedWidget is EditableText) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape &&
                  _isDesktopHost) {
                if (_pictureInPictureVisible) {
                  unawaited(_restoreFromPictureInPicture());
                  return KeyEventResult.handled;
                }
                if (_isFullScreen) {
                  unawaited(_toggleFullScreen());
                  return KeyEventResult.handled;
                }
              }
              return _interactions!.key(event);
            },
            child: child,
          );

    final bindings = <ShortcutActivator, VoidCallback>{
      if (_isDesktopHost)
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_pictureInPictureVisible) {
            unawaited(_restoreFromPictureInPicture());
          } else if (_isFullScreen) {
            unawaited(_toggleFullScreen());
          } else {
            Navigator.of(context).maybePop();
          }
        },
      if (_isDesktopHost && _canUsePictureInPicture)
        const SingleActivator(LogicalKeyboardKey.keyP): () =>
            unawaited(_enterPictureInPicture()),
    };

    return CallbackShortcuts(bindings: bindings, child: withKeys);
  }

  Widget _buildVideoScaffold(BuildContext context) {
    final player = _player!;
    final pipVisible = _pictureInPictureVisible;
    final pipTitle =
        '${widget.drama.title} · 第 ${_currentJob.episode.number} 集 · 本地';

    return Scaffold(
      backgroundColor: AppColors.black,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(child: SizedBox.expand(key: _videoPaneKey)),
            ),
            _wrapSwipeStage(
              videoCaptureKey: _videoCaptureKey,
              child: RepaintBoundary(
                key: _videoCaptureKey,
                child: Center(
                  child: _loading
                      ? const CircularProgressIndicator(
                          color: AppColors.hongguoRed,
                        )
                      : _loadError != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.white54,
                                size: 48,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _loadError!,
                                style: const TextStyle(
                                  color: AppColors.white70,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: _initPlayback,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.hongguoRed,
                                ),
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        )
                      : player is LunaExoPlayer
                      ? LunaExoVideoView(
                          player: player,
                          fit: widget
                              .store
                              .playbackPreferences
                              .videoScaleMode
                              .boxFit,
                          alignment: widget
                              .store
                              .playbackPreferences
                              .videoScaleMode
                              .alignment,
                        )
                      : _video != null
                      ? Video(
                          controller: _video!,
                          fit: widget
                              .store
                              .playbackPreferences
                              .videoScaleMode
                              .boxFit,
                          alignment: widget
                              .store
                              .playbackPreferences
                              .videoScaleMode
                              .alignment,
                          controls: NoVideoControls,
                          wakelock: false,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            if (pipVisible && _isDesktopHost)
              DesktopPipOverlay(
                player: player,
                title: pipTitle,
                onRestore: _restoreFromPictureInPicture,
                onBack: () => Navigator.of(context).maybePop(),
                onTogglePlayback: () => unawaited(player.playOrPause()),
              )
            else if (pipVisible && defaultTargetPlatform == TargetPlatform.iOS)
              PlayerPipPlaceholderView(
                title: pipTitle,
                onBack: () => Navigator.of(context).maybePop(),
                onRestorePictureInPicture: _restoreFromPictureInPicture,
              )
            else if (!pipVisible) ...[
              _buildControls(context),
              StreamBuilder<bool>(
                stream: player.stream.playing,
                builder: (context, playingSnapshot) {
                  final isPlaying =
                      playingSnapshot.data ?? player.state.playing;
                  if (!isPlaying &&
                      !_controlsVisible &&
                      !_loading &&
                      _loadError == null) {
                    return Center(
                      child: IconButton(
                        iconSize: 64,
                        color: AppColors.white70,
                        icon: const Icon(Icons.play_circle_fill_rounded),
                        onPressed: () {
                          player.play();
                          _startHideControlsTimer();
                        },
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NoopListenable extends Listenable {
  const _NoopListenable();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
