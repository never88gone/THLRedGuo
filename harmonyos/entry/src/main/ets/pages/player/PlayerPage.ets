import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import window from '@ohos.window';
import PiPWindow from '@ohos.PiPWindow';
import common from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { AppColors } from '../../common/AppColors';
import { DramaDetail, DramaItem, SeasonInfo } from '../../models/Drama';
import { PlaybackState, DanmakuItem, PlayResult } from '../../models/Episode';
import { CommentItem, CommentReplyItem } from '../../models/Comment';
import { PlayerFillStyleType, PlaybackPreferences } from '../../models/Preferences';
import { DownloadTask, DownloadStatus } from '../../models/Download';
import { PlayerController } from '../../core/player/PlayerController';
import { PlaybackPreloader } from '../../core/player/PlaybackPreloader';
import { CoreEngine } from '../../core/engine/CoreEngine';
import { LocalStore } from '../../core/store/LocalStore';
import { AccountService } from '../../core/account/AccountService';
import { DownloadManager } from '../../core/download/DownloadManager';
import { PlayerControlsView } from './components/PlayerControlsView';
import { PlayerMobilePanelView } from './components/PlayerMobilePanelView';
import { DanmakuOverlayView } from './components/DanmakuOverlayView';
import { RuntimeLogger } from '../../core/log/RuntimeLogger';
import { LayoutConfig } from '../../core/ui/LayoutConfig';
import { PrivacyLockService } from '../../core/privacy/PrivacyLockService';

const TAG = 'PlayerPage';
const DOMAIN = 0x0000;

@Entry
@Component
struct PlayerPage {
  @State dramaId: string = '';
  @State dramaTitle: string = '';
  @State coverUrl: string = '';
  @State currentEpisodeIndex: number = 1;
  @State contentType: number = 0;
  @State itemType: number = 1;
  @State initialPositionMs: number = 0;
  @State localFilePath: string = '';
  @State isOfflineMode: boolean = false;
  @State offlineTasks: DownloadTask[] = [];
  @State detail: DramaDetail | null = null;
  @State seasons: SeasonInfo[] = [];

  @State isPlaying: boolean = false;
  @State isBuffering: boolean = true;
  @State currentPosition: number = 0;
  @State duration: number = 0;
  @State speed: number = 1.0;
  @State selectedQuality: number = 1080;
  @State availableQualities: number[] = [1080, 720, 480];
  @State videoRatio: number = 9 / 16;
  @State showControls: boolean = true;
  @State @Watch('onFullscreenChange') isFullscreen: boolean = false;
  @State isAudioOnly: boolean = false;
  @State danmakuEnabled: boolean = true;
  @State danmakuOpacity: number = 0.85;
  @State danmakuFontSize: number = 14;
  @State danmakuAreaRatio: number = 0.55;
  @State fillStyle: PlayerFillStyleType = 'black';
  @State currentTab: number = 0;
  @State isFavorite: boolean = false;
  @State saveWarningText: string = '';
  @State isSeekDragging: boolean = false;
  @State seekPreviewMs: number = 0;
  @State seekDeltaSec: number = 0;

  @State danmakuItems: DanmakuItem[] = [];
  private danmakuId: string = '';
  private currentEpisodeId: string = '';
  private currentStreamUrl: string = '';
  private loadedDanmakuWindows: Set<number> = new Set();

  @State comments: CommentItem[] = [];
  @State totalComments: number = 0;
  @State isLoadingComments: boolean = false;
  @State hasMoreComments: boolean = false;
  private commentsCursor: string = '';
  @State selectedComment: CommentItem | null = null;
  @State replies: CommentReplyItem[] = [];
  @State isLoadingReplies: boolean = false;

  @StorageProp('isAppForeground') @Watch('onForegroundChange') isAppForeground: boolean = true;
  @StorageProp('effectiveLayoutMode') @Watch('onLayoutModeChange') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State pipEnabledPref: boolean = true;
  @State pipSupported: boolean = false;
  @State isPiPActive: boolean = false;
  @State cloudProgressFailureToast: boolean = false;
  @State verticalEpisodeSwipe: boolean = true;
  @State isVerticalSwiping: boolean = false;
  @State verticalSwipeOffsetY: number = 0;
  @State viewportWidthVp: number = 390;
  @State viewportHeightVp: number = 270;

  private playerController: PlayerController = new PlayerController();
  private xComponentController: XComponentController = new XComponentController();
  private pipController: PiPWindow.PiPController | null = null;
  private pipCreatingPromise: Promise<PiPWindow.PiPController | null> | null = null;
  private isPiPTransitioning: boolean = false;
  private lastPiPPlayingState: boolean | null = null;
  private videoWidthPx: number = 0;
  private videoHeightPx: number = 0;
  private bgPiPCheckTimer: number = -1;
  private surfaceId: string = '';
  private controlsTimer: number = -1;
  private warningTimer: number = -1;
  private lastSavedEpisode: number = -1;
  private lastSavedSecond: number = -1;
  private lastSavedAtMs: number = 0;
  private backgroundAudioPref: boolean = true;
  private quietEpisodeAdvance: boolean = false;
  private manualPaused: boolean = false;
  private seekDragStartMs: number = 0;
  private isDisappeared: boolean = false;
  private warnedCloudProgressThisEpisode: boolean = false;
  private maximizedByFullscreen: boolean = false;
  private wasMaximizedBeforeFullscreen: boolean = false;
  private retriedEpisodes: Set<number> = new Set();
  private danmakuRetries: Map<number, number> = new Map();
  private fullscreenGen: number = 0;
  private appliedSystemFullScreen: boolean | null = null;
  private prefsListener = (prefs: PlaybackPreferences) => {
    this.fillStyle = prefs.fillStyle;
    this.danmakuEnabled = prefs.danmaku;
    this.danmakuOpacity = prefs.danmakuOpacity;
    this.danmakuFontSize = prefs.danmakuFontSize;
    this.danmakuAreaRatio = prefs.danmakuAreaRatio;
    this.backgroundAudioPref = prefs.backgroundAudio;
    this.quietEpisodeAdvance = prefs.quietEpisodeAdvance;
    this.verticalEpisodeSwipe = prefs.verticalEpisodeSwipe;
    this.cloudProgressFailureToast = prefs.cloudProgressFailureToast;
    this.pipEnabledPref = prefs.pictureInPicture;
    this.playerController.setAutoAdvance(prefs.autoAdvance);
    if (!this.pipEnabledPref && this.isPiPActive && this.pipController) {
      this.pipController.stopPiP().catch(() => {});
    }
    this.syncPiPAutoStart();
  };

  aboutToAppear(): void {
    try {
      const prefs = LocalStore.getInstance().getPlaybackPreferences();
      this.speed = prefs.speed;
      this.selectedQuality = prefs.quality;
      this.danmakuEnabled = prefs.danmaku;
      this.danmakuOpacity = prefs.danmakuOpacity;
      this.danmakuFontSize = prefs.danmakuFontSize;
      this.danmakuAreaRatio = prefs.danmakuAreaRatio;
      this.fillStyle = prefs.fillStyle;
      this.backgroundAudioPref = prefs.backgroundAudio;
      this.quietEpisodeAdvance = prefs.quietEpisodeAdvance;
      this.verticalEpisodeSwipe = prefs.verticalEpisodeSwipe;
      this.cloudProgressFailureToast = prefs.cloudProgressFailureToast;
      this.pipEnabledPref = prefs.pictureInPicture;
      this.pipSupported = this.checkPiPSupport();
      this.playerController.setAutoAdvance(prefs.autoAdvance);
      LocalStore.getInstance().addPreferencesListener(this.prefsListener);

      const params = router.getParams() as Record<string, Object>;
      if (params) {
        this.dramaId = (params['dramaId'] as string) ?? '';
        this.dramaTitle = (params['dramaTitle'] as string) ?? '';
        this.currentEpisodeIndex = Number(params['episodeIndex'] || 1);
        this.coverUrl = (params['coverUrl'] as string) ?? '';
        this.initialPositionMs = Number(params['initialPosition'] || 0);
        this.contentType = Number(params['contentType'] || 0);
        this.itemType = Number(params['itemType'] || 1);
        this.isFullscreen = Boolean(params['initialFullscreen']);
        this.localFilePath = (params['localFilePath'] as string) ?? '';
        this.isOfflineMode = Boolean(this.localFilePath);
      }

      this.playerController.setListener((state: PlaybackState) => {
        this.isPlaying = state.isPlaying;
        this.isBuffering = state.isBuffering;
        this.currentPosition = state.currentPosition;
        this.duration = state.duration;
        this.speed = state.speed;
        if (state.videoWidth && state.videoWidth > 0 && state.videoHeight && state.videoHeight > 0) {
          this.videoWidthPx = state.videoWidth;
          this.videoHeightPx = state.videoHeight;
          this.syncPiPContentSize();
        }
        if (state.aspectRatio && state.aspectRatio > 0) {
          this.videoRatio = state.aspectRatio;
          if (this.isFullscreen) {
            this.applyFullscreenOrientation(true);
          }
        }
        if (this.lastPiPPlayingState !== state.isPlaying) {
          this.lastPiPPlayingState = state.isPlaying;
          this.syncPiPPlaybackStatus();
        }
        if (state.duration > 0) {
          this.syncPiPAutoStart();
        }

        if (this.danmakuEnabled && this.danmakuId && state.duration > 0) {
          this.ensureDanmakuWindow(state.currentPosition, state.duration);
        }

        if (this.dramaId && state.duration > 0) {
          this.saveWatchProgress(state.currentPosition, state.duration, false);
        }
      });

      this.playerController.setOnCompleted(() => {
        this.playNextEpisode();
      });

      this.playerController.setOnError((_msg: string) => {
        if (!this.isDisappeared && !this.isOfflineMode && this.currentStreamUrl && !this.retriedEpisodes.has(this.currentEpisodeIndex)) {
          this.retriedEpisodes.add(this.currentEpisodeIndex);
          this.retryAlternateStream();
        }
      });

      if (this.isOfflineMode) {
        this.loadOfflineEpisodes();
      } else {
        this.loadDetailAndSeasons();
        this.checkFavorite();
      }
      if (this.isFullscreen) {
        this.applySystemBars(true, true);
        this.applyFullscreenOrientation(true);
      }
      this.resetControlsTimer();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'aboutToAppear error: %{public}s', JSON.stringify(e));
    }
  }

  onLayoutModeChange(): void {
    this.pipSupported = this.checkPiPSupport();
    this.syncPiPAutoStart();
  }

  onFullscreenChange(): void {
    this.applySystemBars(this.isFullscreen, false);
    this.applyFullscreenOrientation(this.isFullscreen);
  }

  private checkPiPSupport(): boolean {
    if (this.effectiveLayoutMode === 'tv') {
      return false;
    }
    try {
      return PiPWindow.isPiPEnabled();
    } catch (_) {
      return false;
    }
  }

  private shouldAutoStartPiP(): boolean {
    return this.pipSupported &&
      this.pipEnabledPref &&
      !this.isAudioOnly &&
      !this.isDisappeared &&
      this.effectiveLayoutMode !== 'tv' &&
      this.duration > 0;
  }

  private syncPiPAutoStart(): void {
    if (!this.pipController) return;
    try {
      this.pipController.setAutoStartEnabled(this.shouldAutoStartPiP());
    } catch (_) {}
  }

  private syncPiPContentSize(): void {
    if (!this.pipController) return;
    const w = this.videoWidthPx > 0 ? Math.round(this.videoWidthPx) : 720;
    const h = this.videoHeightPx > 0 ? Math.round(this.videoHeightPx) : 1280;
    if (w <= 0 || h <= 0) return;
    try {
      this.pipController.updateContentSize(w, h);
    } catch (_) {}
  }

  private syncPiPPlaybackStatus(): void {
    if (!this.pipController) return;
    try {
      this.pipController.updatePiPControlStatus(
        PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE,
        this.isPlaying ? PiPWindow.PiPControlStatus.PLAY : PiPWindow.PiPControlStatus.PAUSE
      );
    } catch (_) {}
  }

  private async ensurePiPController(): Promise<PiPWindow.PiPController | null> {
    if (!this.pipSupported || this.isDisappeared) return null;
    if (this.pipController !== null) return this.pipController;
    if (this.pipCreatingPromise !== null) {
      return await this.pipCreatingPromise;
    }
    this.pipCreatingPromise = this.createPiPControllerInternal();
    try {
      return await this.pipCreatingPromise;
    } finally {
      this.pipCreatingPromise = null;
    }
  }

  private async createPiPControllerInternal(): Promise<PiPWindow.PiPController | null> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const w = this.videoWidthPx > 0 ? Math.round(this.videoWidthPx) : 720;
      const h = this.videoHeightPx > 0 ? Math.round(this.videoHeightPx) : 1280;
      const controller = await PiPWindow.create({
        context: ctx,
        componentController: this.xComponentController,
        templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY,
        contentWidth: w,
        contentHeight: h,
        controlGroups: [PiPWindow.VideoPlayControlGroup.VIDEO_PREVIOUS_NEXT]
      });
      if (this.isDisappeared) {
        return null;
      }
      controller.on('stateChange', (state: PiPWindow.PiPState, reason: string) => {
        if (this.isDisappeared) return;
        if (state === PiPWindow.PiPState.ABOUT_TO_START) {
          this.isPiPTransitioning = true;
        } else if (state === PiPWindow.PiPState.STARTED) {
          this.isPiPTransitioning = false;
          this.isPiPActive = true;
          this.showControls = false;
          this.syncPiPContentSize();
          this.syncPiPPlaybackStatus();
        } else if (state === PiPWindow.PiPState.ABOUT_TO_STOP) {
          this.isPiPTransitioning = false;
        } else if (state === PiPWindow.PiPState.ABOUT_TO_RESTORE) {
          this.isPiPTransitioning = false;
          this.isPiPActive = false;
          this.restoreMainWindowFromPiP();
        } else if (state === PiPWindow.PiPState.STOPPED || state === PiPWindow.PiPState.ERROR) {
          this.isPiPTransitioning = false;
          this.isPiPActive = false;
          if ((reason === 'panelActionDelete' || reason === 'dragDelete') &&
            !this.isAppForeground && !this.backgroundAudioPref && !this.isAudioOnly) {
            this.saveWatchProgress(this.currentPosition, this.duration, true);
            this.playerController.pause();
          }
        }
      });
      controller.on('controlEvent', (param: PiPWindow.ControlEventParam) => {
        if (this.isDisappeared) return;
        if (param.controlType === PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE) {
          if (param.status === PiPWindow.PiPControlStatus.PLAY) {
            this.manualPaused = false;
            this.playerController.play();
          } else if (param.status === PiPWindow.PiPControlStatus.PAUSE) {
            this.manualPaused = true;
            this.saveWatchProgress(this.currentPosition, this.duration, true);
            this.playerController.pause();
          } else {
            this.togglePlayPause();
          }
        } else if (param.controlType === PiPWindow.PiPControlType.VIDEO_PREVIOUS) {
          this.playPreviousEpisode();
        } else if (param.controlType === PiPWindow.PiPControlType.VIDEO_NEXT) {
          this.playNextEpisode();
        }
      });
      this.pipController = controller;
      this.syncPiPAutoStart();
      this.syncPiPPlaybackStatus();
      return controller;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'createPiPController failed: %{public}s', JSON.stringify(e));
      return null;
    }
  }

  private async minimizeMainWindowForPiP(): Promise<void> {
    if (this.isDisappeared || !this.isAppForeground) return;
    const ctx = getContext(this) as common.UIAbilityContext;
    const devType = LayoutConfig.getDeviceType();
    const mainWin = PrivacyLockService.getInstance().getMainWindow();
    if (devType === '2in1' || devType === 'tablet') {
      try {
        const win = mainWin || await window.getLastWindow(ctx);
        await win.minimize();
        return;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'mainWindow minimize failed on %{public}s: %{public}s', devType, JSON.stringify(e));
      }
    }
    try {
      await ctx.moveAbilityToBackground();
      return;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'moveAbilityToBackground failed: %{public}s', JSON.stringify(e));
    }
    if (mainWin) {
      try {
        await mainWin.minimize();
      } catch (_) {}
    }
  }

  private restoreMainWindowFromPiP(): void {
    const mainWin = PrivacyLockService.getInstance().getMainWindow();
    if (!mainWin) return;
    try {
      if (typeof mainWin.getWindowStatus === 'function' &&
        mainWin.getWindowStatus() === window.WindowStatusType.MINIMIZE &&
        typeof mainWin.restore === 'function') {
        mainWin.restore().catch(() => {});
      }
    } catch (_) {}
  }

  private async togglePictureInPicture(): Promise<void> {
    if (!this.pipSupported || !this.pipEnabledPref) {
      promptAction.showToast({ message: '当前未开启或设备暂不支持小窗播放' });
      return;
    }
    if (this.isAudioOnly) {
      promptAction.showToast({ message: '听剧模式下暂不支持开启视频小窗' });
      return;
    }
    const controller = await this.ensurePiPController();
    if (!controller) {
      promptAction.showToast({ message: '当前设备或系统暂不支持小窗播放' });
      return;
    }
    try {
      if (this.isPiPActive) {
        await controller.stopPiP();
      } else {
        this.isPiPTransitioning = true;
        this.syncPiPContentSize();
        this.syncPiPPlaybackStatus();
        if (!this.isPlaying && !this.manualPaused && this.duration > 0) {
          await this.playerController.play();
        }
        await controller.startPiP();
        await this.minimizeMainWindowForPiP();
      }
    } catch (e) {
      this.isPiPTransitioning = false;
      hilog.error(DOMAIN, TAG, 'togglePictureInPicture error: %{public}s', JSON.stringify(e));
      promptAction.showToast({ message: '开启小窗播放失败，请检查系统画中画权限' });
    }
  }

  private disposePiPController(): void {
    if (this.bgPiPCheckTimer !== -1) {
      clearTimeout(this.bgPiPCheckTimer);
      this.bgPiPCheckTimer = -1;
    }
    const controller = this.pipController;
    this.pipController = null;
    this.isPiPActive = false;
    this.isPiPTransitioning = false;
    if (!controller) return;
    try {
      controller.setAutoStartEnabled(false);
    } catch (_) {}
    try {
      controller.stopPiP().catch(() => {});
    } catch (_) {}
    try {
      controller.off('stateChange');
    } catch (_) {}
    try {
      controller.off('controlEvent');
    } catch (_) {}
  }

  private applyFullscreenOrientation(fullscreen: boolean): void {
    if (LayoutConfig.isNativeTabletOrDesktopDevice()) {
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      window.getLastWindow(ctx).then((win: window.Window) => {
        if (fullscreen && this.videoRatio > 1.05) {
          win.setPreferredOrientation(window.Orientation.LANDSCAPE).catch(() => {});
        } else {
          win.setPreferredOrientation(window.Orientation.PORTRAIT).catch(() => {});
        }
      }).catch(() => {});
    } catch (_) {}
  }

  private applySystemBars(fullscreen: boolean, force: boolean = false): void {
    if (!force && this.appliedSystemFullScreen === fullscreen) {
      return;
    }
    const gen = ++this.fullscreenGen;
    this.appliedSystemFullScreen = fullscreen;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      window.getLastWindow(ctx).then((win: window.Window) => {
        if (gen !== this.fullscreenGen) return;
        win.setWindowSystemBarEnable(fullscreen ? [] : ['status', 'navigation']).catch(() => {});
        try {
          if (typeof win.setWindowDecorVisible === 'function') {
            win.setWindowDecorVisible(false);
          }
        } catch (_) {}
        if (LayoutConfig.isTabletOrDesktopDevice(this.windowWidthVp)) {
          try {
            if (typeof win.setTitleAndDockHoverShown === 'function') {
              win.setTitleAndDockHoverShown(!fullscreen, !fullscreen);
            }
          } catch (_) {}
        }
        try {
          if (typeof win.getWindowStatus === 'function') {
            const winStatus = win.getWindowStatus();
            if (fullscreen) {
              if (winStatus === window.WindowStatusType.MAXIMIZE) {
                this.wasMaximizedBeforeFullscreen = true;
                this.maximizedByFullscreen = false;
                if (typeof win.maximize === 'function') {
                  win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE).catch(() => {});
                }
              } else if ((winStatus === window.WindowStatusType.FLOATING ||
                winStatus === window.WindowStatusType.SPLIT_SCREEN) &&
                typeof win.maximize === 'function') {
                this.wasMaximizedBeforeFullscreen = false;
                this.maximizedByFullscreen = true;
                win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE).catch(() => {});
              }
            } else {
              if (this.maximizedByFullscreen && typeof win.recover === 'function') {
                this.maximizedByFullscreen = false;
                win.recover().catch(() => {});
              } else if (this.wasMaximizedBeforeFullscreen && typeof win.maximize === 'function') {
                this.wasMaximizedBeforeFullscreen = false;
                win.maximize(window.MaximizePresentation.EXIT_IMMERSIVE).catch(() => {});
              }
            }
          }
        } catch (_) {}
      }).catch(() => {});
    } catch (_) {}
  }

  private saveWatchProgress(posMs: number, durMs: number, force: boolean): void {
    if (!this.dramaId || durMs <= 0) return;
    const secInt = Math.floor(Math.max(0, posMs) / 1000);
    const now = Date.now();
    if (!force) {
      if (secInt <= 0) return;
      if (this.lastSavedEpisode === this.currentEpisodeIndex && this.lastSavedSecond === secInt) {
        return;
      }
      if (this.lastSavedEpisode === this.currentEpisodeIndex && now - this.lastSavedAtMs < 5000) {
        return;
      }
    }
    this.lastSavedEpisode = this.currentEpisodeIndex;
    this.lastSavedSecond = secInt;
    this.lastSavedAtMs = now;
    this.persistProgress(posMs, durMs);
  }

  private loadOfflineEpisodes(): void {
    const all = DownloadManager.getInstance().getTasks();
    this.offlineTasks = all
      .filter((t: DownloadTask) => t.dramaId === this.dramaId && t.status === DownloadStatus.COMPLETED && !!t.localFilePath)
      .sort((a: DownloadTask, b: DownloadTask) => a.episodeIndex - b.episodeIndex);
  }

  onBackPress(): boolean {
    if (this.isFullscreen) {
      this.isFullscreen = false;
      return true;
    }
    return false;
  }

  onForegroundChange(): void {
    if (!this.isAppForeground) {
      this.saveWatchProgress(this.currentPosition, this.duration, true);
      if (this.bgPiPCheckTimer !== -1) {
        clearTimeout(this.bgPiPCheckTimer);
        this.bgPiPCheckTimer = -1;
      }
      if (!this.backgroundAudioPref && !this.isAudioOnly) {
        if (this.isPiPActive || this.isPiPTransitioning) {
          return;
        }
        if (this.shouldAutoStartPiP()) {
          this.bgPiPCheckTimer = setTimeout(() => {
            this.bgPiPCheckTimer = -1;
            if (!this.isAppForeground && !this.isPiPActive && !this.isPiPTransitioning &&
              !this.backgroundAudioPref && !this.isAudioOnly && !this.isDisappeared) {
              this.playerController.pause();
            }
          }, 650);
        } else {
          this.playerController.pause();
        }
      }
    } else {
      if (this.bgPiPCheckTimer !== -1) {
        clearTimeout(this.bgPiPCheckTimer);
        this.bgPiPCheckTimer = -1;
      }
      if (this.surfaceId) {
        try {
          const freshSurface = this.xComponentController.getXComponentSurfaceId();
          if (freshSurface) {
            this.surfaceId = freshSurface;
          }
        } catch (_) {}
        this.playerController.setSurfaceId(this.surfaceId);
      }
      if (!this.backgroundAudioPref && !this.manualPaused && !this.isPlaying && this.duration > 0) {
        this.playerController.play();
      }
      if (this.isFullscreen) {
        this.applySystemBars(true, true);
      }
    }
  }

  aboutToDisappear(): void {
    this.isDisappeared = true;
    this.saveWatchProgress(this.currentPosition, this.duration, true);
    this.disposePiPController();
    this.applySystemBars(false, true);
    this.applyFullscreenOrientation(false);
    LocalStore.getInstance().removePreferencesListener(this.prefsListener);
    if (this.controlsTimer !== -1) {
      clearTimeout(this.controlsTimer);
      this.controlsTimer = -1;
    }
    if (this.warningTimer !== -1) {
      clearTimeout(this.warningTimer);
      this.warningTimer = -1;
    }
    this.playerController.release();
  }

  private async persistProgress(posMs: number, durMs: number): Promise<void> {
    await LocalStore.getInstance().saveHistory({
      dramaId: this.dramaId,
      dramaTitle: this.dramaTitle,
      coverUrl: this.coverUrl || (this.detail?.coverUrl ?? ''),
      episodeIndex: this.currentEpisodeIndex,
      positionMs: posMs,
      durationMs: durMs,
      updatedAt: Date.now()
    });
    if (!this.isOfflineMode && AccountService.getInstance().isLoggedIn() && this.currentEpisodeId) {
      AccountService.getInstance().syncCloudProgress(
        this.dramaId,
        this.currentEpisodeId,
        this.currentEpisodeIndex,
        posMs,
        durMs
      ).then((ok: boolean) => {
        if (!ok) {
          RuntimeLogger.getInstance().warn(TAG, `cloud progress sync failed ep=${this.currentEpisodeIndex}`);
          if (this.cloudProgressFailureToast && !this.warnedCloudProgressThisEpisode) {
            this.warnedCloudProgressThisEpisode = true;
            this.showTransientWarning('云端进度同步暂未完成，已为您保存在本机');
          }
        } else {
          this.saveWarningText = '';
        }
      });
    }
  }

  private showTransientWarning(msg: string): void {
    this.saveWarningText = msg;
    if (this.warningTimer !== -1) {
      clearTimeout(this.warningTimer);
    }
    this.warningTimer = setTimeout(() => {
      this.saveWarningText = '';
    }, 3500);
  }

  async checkFavorite(): Promise<void> {
    if (this.dramaId) {
      this.isFavorite = await LocalStore.getInstance().isFavorite(this.dramaId);
    }
  }

  async toggleFavorite(): Promise<void> {
    if (!this.dramaId) return;
    const dramaItem: DramaItem = {
      id: this.dramaId,
      title: this.dramaTitle,
      coverUrl: this.coverUrl,
      remarks: this.detail?.remarks ?? '',
      intro: this.detail?.intro ?? '',
      episodeCount: this.detail?.episodeCount ?? 0,
      source: 'hongguo'
    };
    this.isFavorite = await LocalStore.getInstance().toggleFavorite(dramaItem);
    if (AccountService.getInstance().isLoggedIn()) {
      AccountService.getInstance().syncCloudFavorite(this.dramaId, this.isFavorite);
    }
    promptAction.showToast({ message: this.isFavorite ? '已加入追剧列表' : '已取消追剧' });
  }

  async loadDetailAndSeasons(): Promise<void> {
    if (!this.dramaId) return;
    this.detail = await CoreEngine.getInstance().getDramaDetail(this.dramaId, this.contentType, this.itemType);
    if (this.detail) {
      if (!this.coverUrl) this.coverUrl = this.detail.coverUrl;
      if (!this.dramaTitle) this.dramaTitle = this.detail.title;
      if (this.detail.contentType && this.detail.contentType > 0) this.contentType = this.detail.contentType;
      if (this.detail.itemType && this.detail.itemType > 0) this.itemType = this.detail.itemType;
    }
    const seasonList = await CoreEngine.getInstance().getSeriesSeasons(this.dramaId);
    this.seasons = seasonList.length > 1 ? seasonList : [];
  }

  switchSeasonInPlace(season: SeasonInfo): void {
    if (!season.dramaId || season.dramaId === this.dramaId) return;
    if (season.releaseStatus === 'upcoming' || season.playable === false) {
      promptAction.showToast({ message: `${season.seasonName}暂未上线` });
      return;
    }
    this.dramaId = season.dramaId;
    this.dramaTitle = '';
    this.coverUrl = season.coverUrl || '';
    this.detail = null;
    this.comments = [];
    this.totalComments = 0;
    this.commentsCursor = '';
    this.selectedComment = null;
    this.initialPositionMs = 0;
    this.currentEpisodeIndex = 1;
    this.checkFavorite();
    this.loadDetailAndSeasons().then(() => {
      this.startPlayback(1);
    });
  }

  async startPlayback(epIndex: number, avoidUrl: string = ''): Promise<void> {
    if (this.currentEpisodeIndex !== epIndex) {
      this.warnedCloudProgressThisEpisode = false;
      this.saveWarningText = '';
    }
    this.currentEpisodeIndex = epIndex;
    this.manualPaused = false;
    this.isBuffering = true;
    this.danmakuItems = [];
    this.loadedDanmakuWindows.clear();
    this.danmakuRetries.clear();
    this.danmakuId = '';
    const seekPos = this.initialPositionMs;
    this.initialPositionMs = 0;

    if (this.isOfflineMode && this.localFilePath) {
      const offlinePlay: PlayResult = {
        url: '',
        headers: {},
        localFilePath: this.localFilePath
      };
      await this.playerController.loadMedia(this.dramaId, this.dramaTitle, epIndex, offlinePlay, seekPos, this.speed);
      return;
    }

    const cachedDownload = DownloadManager.getInstance().getCompletedFileForEpisode(this.dramaId, epIndex);
    if (cachedDownload) {
      const offlinePlay: PlayResult = {
        url: '',
        headers: {},
        localFilePath: cachedDownload
      };
      await this.playerController.loadMedia(this.dramaId, this.dramaTitle, epIndex, offlinePlay, seekPos, this.speed);
      return;
    }

    try {
      if (!this.detail || this.detail.episodes.length === 0) {
        await this.loadDetailAndSeasons();
      }

      const targetEp = this.detail?.episodes.find(e => e.index === epIndex);
      if (!targetEp) {
        promptAction.showToast({ message: '未找到选集资源' });
        this.isBuffering = false;
        return;
      }

      const playResult = await PlaybackPreloader.getInstance().resolveOrGet(
        this.dramaId,
        epIndex,
        targetEp.flag ?? 'hongguo',
        targetEp.rawUrl,
        this.selectedQuality,
        avoidUrl,
        this.contentType || this.detail?.contentType || 0
      );
      if (playResult && playResult.url) {
        this.currentStreamUrl = playResult.url;
        this.currentEpisodeId = playResult.episodeId || targetEp.episodeId || '';
        this.danmakuId = playResult.danmakuId || '';
        if (playResult.qualities && playResult.qualities.length > 0) {
          this.availableQualities = playResult.qualities;
        }
        await this.playerController.loadMedia(
          this.dramaId,
          this.dramaTitle,
          epIndex,
          playResult,
          seekPos,
          this.speed
        );
        this.preloadNextEpisode(epIndex);
      } else {
        promptAction.showToast({ message: '视频源解析暂无直链，请稍后重试' });
        this.isBuffering = false;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'startPlayback error: %{public}s', JSON.stringify(e));
      this.isBuffering = false;
    }
  }

  private preloadNextEpisode(currentEpIndex: number): void {
    if (this.isOfflineMode || !this.detail || this.detail.episodes.length === 0) return;
    const nextEp = this.detail.episodes.find(e => e.index === currentEpIndex + 1);
    if (nextEp) {
      PlaybackPreloader.getInstance().preloadEpisode(
        this.dramaId,
        nextEp.index,
        nextEp.flag ?? 'hongguo',
        nextEp.rawUrl,
        this.selectedQuality
      );
    }
  }

  private seekByDelta(deltaMs: number): void {
    const dur = this.duration > 0 ? this.duration : 0;
    const target = dur > 0
      ? Math.max(0, Math.min(dur, this.currentPosition + deltaMs))
      : Math.max(0, this.currentPosition + deltaMs);
    this.currentPosition = target;
    this.playerController.seek(target);
    this.resetControlsTimer();
  }

  private async retryAlternateStream(): Promise<void> {
    const failedUrl = this.currentStreamUrl;
    this.currentStreamUrl = '';
    this.initialPositionMs = this.currentPosition;
    await this.startPlayback(this.currentEpisodeIndex, failedUrl);
  }

  private async ensureDanmakuWindow(posMs: number, durMs: number): Promise<void> {
    const bucket = Math.floor(posMs / 30000) * 30000;
    if (this.loadedDanmakuWindows.has(bucket) || bucket >= durMs) return;
    this.loadedDanmakuWindows.add(bucket);
    try {
      const page = await CoreEngine.getInstance().getDanmaku(this.danmakuId, bucket, durMs);
      if (page.items.length > 0) {
        const existing = new Set(this.danmakuItems.map((d: DanmakuItem) => d.id));
        const merged: DanmakuItem[] = this.danmakuItems.slice();
        for (let i = 0; i < page.items.length; i++) {
          if (!existing.has(page.items[i].id)) {
            merged.push(page.items[i]);
          }
        }
        merged.sort((a: DanmakuItem, b: DanmakuItem) => a.timeMs - b.timeMs);
        this.danmakuItems = merged;
      }
    } catch (_) {
      const attempts = (this.danmakuRetries.get(bucket) || 0) + 1;
      if (attempts < 2) {
        this.danmakuRetries.set(bucket, attempts);
        this.loadedDanmakuWindows.delete(bucket);
      }
    }
  }

  async loadComments(loadMore: boolean = false): Promise<void> {
    if (!this.dramaId || this.isLoadingComments) return;
    if (!loadMore && this.comments.length > 0) return;
    this.isLoadingComments = true;
    try {
      const res = await CoreEngine.getInstance().getDramaComments(
        this.dramaId,
        loadMore ? this.commentsCursor : '',
        20
      );
      if (loadMore) {
        this.comments = this.comments.concat(res.list);
      } else {
        this.comments = res.list;
      }
      this.totalComments = res.total;
      this.hasMoreComments = res.hasMore;
      this.commentsCursor = res.cursor;
    } finally {
      this.isLoadingComments = false;
    }
  }

  async openCommentReplies(comment: CommentItem): Promise<void> {
    this.selectedComment = comment;
    this.replies = [];
    this.isLoadingReplies = true;
    try {
      const res = await CoreEngine.getInstance().getCommentReplies(comment.id, this.dramaId, '', 20);
      this.replies = res.list;
    } finally {
      this.isLoadingReplies = false;
    }
  }

  playPreviousEpisode(): void {
    this.saveWatchProgress(this.currentPosition, this.duration, true);
    if (this.isOfflineMode) {
      const idx = this.offlineTasks.findIndex((t: DownloadTask) => t.episodeIndex === this.currentEpisodeIndex);
      if (idx > 0) {
        const prev = this.offlineTasks[idx - 1];
        this.localFilePath = prev.localFilePath || '';
        this.startPlayback(prev.episodeIndex);
      } else {
        promptAction.showToast({ message: '已是第一集已缓存分集' });
      }
      return;
    }
    if (this.currentEpisodeIndex > 1) {
      this.startPlayback(this.currentEpisodeIndex - 1);
    } else {
      promptAction.showToast({ message: '已经是第一集了' });
    }
  }

  playNextEpisode(): void {
    this.saveWatchProgress(this.currentPosition, this.duration, true);
    if (this.isOfflineMode) {
      const idx = this.offlineTasks.findIndex((t: DownloadTask) => t.episodeIndex === this.currentEpisodeIndex);
      if (idx >= 0 && idx + 1 < this.offlineTasks.length) {
        const next = this.offlineTasks[idx + 1];
        this.localFilePath = next.localFilePath || '';
        this.startPlayback(next.episodeIndex);
      } else {
        promptAction.showToast({ message: '已缓存分集全部播放完毕' });
      }
      return;
    }
    const total = this.detail?.episodes.length ?? 0;
    if (total > 0 && this.currentEpisodeIndex < total) {
      this.startPlayback(this.currentEpisodeIndex + 1);
      return;
    }
    if (this.seasons.length > 1) {
      const curIdx = this.seasons.findIndex((s: SeasonInfo) => s.dramaId === this.dramaId);
      if (curIdx >= 0 && curIdx + 1 < this.seasons.length) {
        const nextSeason = this.seasons[curIdx + 1];
        if (nextSeason.playable !== false && nextSeason.releaseStatus !== 'upcoming') {
          if (!this.quietEpisodeAdvance) {
            promptAction.showToast({ message: `自动连播 ${nextSeason.seasonName} 第1集` });
          }
          this.switchSeasonInPlace(nextSeason);
          return;
        }
      }
    }
    promptAction.showToast({ message: '已经是最后一集了' });
  }

  togglePlayPause(): void {
    if (this.isPlaying) {
      this.manualPaused = true;
      this.saveWatchProgress(this.currentPosition, this.duration, true);
      this.playerController.pause();
    } else {
      this.manualPaused = false;
      this.playerController.play();
    }
    this.resetControlsTimer();
  }

  cycleSpeed(): void {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    promptAction.showActionMenu({
      title: '选择播放倍速',
      buttons: [
        { text: '0.5x', color: AppColors.textPrimary },
        { text: '0.75x', color: AppColors.textPrimary },
        { text: '1.0x (正常)', color: AppColors.textPrimary },
        { text: '1.25x', color: AppColors.textPrimary },
        { text: '1.5x', color: AppColors.textPrimary },
        { text: '2.0x', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const nextSpeed = speeds[data.index];
        this.playerController.setSpeed(nextSpeed);
        promptAction.showToast({ message: `倍速已切换为 ${nextSpeed}x` });
        this.resetControlsTimer();
      }
    });
  }

  cycleQuality(): void {
    const list = this.availableQualities.length > 0 ? this.availableQualities : [1080, 720, 480];
    const buttons: Array<promptAction.Button> = [];
    for (let i = 0; i < Math.min(6, list.length); i++) {
      const q = list[i];
      buttons.push({
        text: q === this.selectedQuality ? `${q}P (当前)` : `${q}P`,
        color: q === this.selectedQuality ? AppColors.hongguoRed : AppColors.textPrimary
      });
    }
    promptAction.showActionMenu({
      title: '选择视频画质',
      buttons: buttons as [promptAction.Button]
    }, (err, data) => {
      if (!err) {
        const nextQ = list[data.index];
        if (nextQ && nextQ !== this.selectedQuality) {
          this.selectedQuality = nextQ;
          this.initialPositionMs = this.currentPosition;
          promptAction.showToast({ message: `正在切换画质至 ${nextQ}P` });
          this.startPlayback(this.currentEpisodeIndex);
          this.resetControlsTimer();
        }
      }
    });
  }

  private formatSeekClock(ms: number): string {
    const totalSec = Math.max(0, Math.floor(ms / 1000));
    const min = Math.floor(totalSec / 60);
    const sec = totalSec % 60;
    return `${String(min).padStart(2, '0')}:${String(sec).padStart(2, '0')}`;
  }

  downloadCurrentEpisode(): void {
    if (!this.detail) return;
    const ep = this.detail.episodes.find(e => e.index === this.currentEpisodeIndex);
    if (!ep) return;
    DownloadManager.getInstance().enqueue(
      this.detail.id,
      this.detail.title,
      this.detail.coverUrl,
      ep.index,
      ep.title,
      ep.rawUrl
    );
    promptAction.showToast({ message: `已将第 ${ep.index} 集加入离线下载` });
  }

  resetControlsTimer(): void {
    if (this.controlsTimer !== -1) {
      clearTimeout(this.controlsTimer);
      this.controlsTimer = -1;
    }
    this.showControls = true;
    this.controlsTimer = setTimeout(() => {
      if (this.isPlaying && !this.isBuffering && !this.isAudioOnly) {
        this.showControls = false;
      }
    }, 3500);
  }

  private getViewportBackgroundColor(): string {
    if (this.fillStyle === 'theme') return AppColors.bgDark;
    return AppColors.black;
  }

  private getQualityBadgeText(): string {
    if (this.selectedQuality <= 0) return '自动';
    return `${this.selectedQuality}P`;
  }

  private isWideSplitLayout(): boolean {
    return !this.isFullscreen &&
      this.windowWidthVp >= 640 &&
      LayoutConfig.isWideViewport(this.effectiveLayoutMode, this.windowWidthVp);
  }

  private getSidePanelWidth(): number {
    return Math.min(400, Math.max(300, Math.round(this.windowWidthVp * 0.34)));
  }

  private getEffectiveVideoRatio(): number {
    return this.videoRatio > 0 ? this.videoRatio : 9 / 16;
  }

  private getSurfaceWidth(): number {
    const vw = this.viewportWidthVp > 0 ? this.viewportWidthVp : 390;
    const vh = this.viewportHeightVp > 0 ? this.viewportHeightVp : 270;
    const r = this.getEffectiveVideoRatio();
    return vw / vh > r ? vh * r : vw;
  }

  private getSurfaceHeight(): number {
    const vw = this.viewportWidthVp > 0 ? this.viewportWidthVp : 390;
    const vh = this.viewportHeightVp > 0 ? this.viewportHeightVp : 270;
    const r = this.getEffectiveVideoRatio();
    return vw / vh > r ? vh : vw / r;
  }

  build() {
    Flex({
      direction: this.isWideSplitLayout() ? FlexDirection.Row : FlexDirection.Column
    }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.getViewportBackgroundColor())

        if (this.fillStyle === 'cover' && this.coverUrl) {
          Image(this.coverUrl)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .blur(38)
            .opacity(0.65)
            .hitTestBehavior(HitTestMode.None)

          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(AppColors.maskDark45)
            .hitTestBehavior(HitTestMode.None)
        }

        XComponent({
          id: 'playerSurface',
          type: 'surface',
          controller: this.xComponentController
        })
          .onLoad(() => {
            try {
              this.surfaceId = this.xComponentController.getXComponentSurfaceId();
              this.playerController.setSurfaceId(this.surfaceId);
              if (this.pipSupported && this.pipEnabledPref) {
                this.ensurePiPController();
              }
              this.startPlayback(this.currentEpisodeIndex);
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'XComponent onLoad error: %{public}s', JSON.stringify(e));
            }
          })
          .width(this.getSurfaceWidth())
          .height(this.getSurfaceHeight())
          .visibility(this.isAudioOnly ? Visibility.Hidden : Visibility.Visible)
          .opacity(this.isAudioOnly ? 0 : 1)
          .backgroundColor(AppColors.transparent)

        if (!this.isAudioOnly && !this.isPiPActive) {
          DanmakuOverlayView({
            isDanmakuEnabled: this.danmakuEnabled,
            isPlaying: this.isPlaying,
            speed: this.speed,
            currentPositionMs: this.currentPosition,
            items: this.danmakuItems,
            danmakuOpacity: this.danmakuOpacity,
            danmakuFontSize: this.danmakuFontSize,
            danmakuAreaRatio: this.danmakuAreaRatio,
            topInsetVp: (this.isFullscreen || LayoutConfig.isTabletOrDesktopDevice(this.windowWidthVp)) ? 12 : 38
          })
        }

        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(AppColors.transparent)
          .gesture(
            GestureGroup(
              GestureMode.Exclusive,
              TapGesture({ count: 2 }).onAction(() => {
                this.togglePlayPause();
              }),
              TapGesture({ count: 1 }).onAction(() => {
                this.showControls = !this.showControls;
                if (this.showControls) {
                  this.resetControlsTimer();
                }
              }),
              PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
                .onActionStart(() => {
                  if (this.duration > 0) {
                    this.isSeekDragging = true;
                    this.seekDragStartMs = this.currentPosition;
                    this.seekPreviewMs = this.currentPosition;
                    this.seekDeltaSec = 0;
                  }
                })
                .onActionUpdate((event: GestureEvent) => {
                  if (!this.isSeekDragging || this.duration <= 0) return;
                  const deltaMs = Math.round(event.offsetX * 180);
                  const targetMs = Math.max(0, Math.min(this.duration, this.seekDragStartMs + deltaMs));
                  this.seekPreviewMs = targetMs;
                  this.seekDeltaSec = Math.round((targetMs - this.seekDragStartMs) / 1000);
                })
                .onActionEnd(() => {
                  if (this.isSeekDragging) {
                    const target = this.seekPreviewMs;
                    this.isSeekDragging = false;
                    this.playerController.seek(target);
                    this.resetControlsTimer();
                  }
                })
                .onActionCancel(() => {
                  this.isSeekDragging = false;
                }),
              PanGesture({ direction: PanDirection.Vertical, distance: 10 })
                .onActionStart(() => {
                  if (this.verticalEpisodeSwipe) {
                    this.isVerticalSwiping = true;
                    this.verticalSwipeOffsetY = 0;
                  }
                })
                .onActionUpdate((event: GestureEvent) => {
                  if (!this.isVerticalSwiping || !this.verticalEpisodeSwipe) return;
                  this.verticalSwipeOffsetY = event.offsetY;
                })
                .onActionEnd(() => {
                  if (!this.isVerticalSwiping) return;
                  const deltaY = this.verticalSwipeOffsetY;
                  this.isVerticalSwiping = false;
                  this.verticalSwipeOffsetY = 0;
                  if (deltaY <= -55) {
                    this.playNextEpisode();
                  } else if (deltaY >= 55) {
                    this.playPreviousEpisode();
                  }
                })
                .onActionCancel(() => {
                  this.isVerticalSwiping = false;
                  this.verticalSwipeOffsetY = 0;
                })
            )
          )

        if (this.isVerticalSwiping && Math.abs(this.verticalSwipeOffsetY) >= 24) {
          Row({ space: 8 }) {
            Text(
              this.verticalSwipeOffsetY < 0
                ? (Math.abs(this.verticalSwipeOffsetY) >= 55 ? '↑ 松手播放下一集' : '↑ 继续上滑切换下一集')
                : (Math.abs(this.verticalSwipeOffsetY) >= 55 ? '↓ 松手播放上一集' : '↓ 继续下滑切换上一集')
            )
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.white)
          }
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(AppColors.maskDark80)
          .border({ width: 1, color: AppColors.whiteAlpha20 })
          .borderRadius(18)
          .zIndex(9)
          .hitTestBehavior(HitTestMode.None)
        }

        if (this.isSeekDragging) {
          Column({ space: 6 }) {
            Text(
              `${this.seekDeltaSec >= 0 ? '+' : ''}${this.seekDeltaSec}s`
            )
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.hongguoAmber)

            Text(`${this.formatSeekClock(this.seekPreviewMs)} / ${this.formatSeekClock(this.duration)}`)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.white)
          }
          .padding({ left: 18, right: 18, top: 10, bottom: 10 })
          .backgroundColor(AppColors.maskDark80)
          .border({ width: 1, color: AppColors.whiteAlpha12 })
          .borderRadius(12)
          .zIndex(9)
          .hitTestBehavior(HitTestMode.None)
        }

        if (this.isPiPActive && !this.isAudioOnly) {
          Column() {
            Column({ space: 10 }) {
              Text('正在小窗（画中画）中播放')
                .fontSize(14.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)

              Text(`${this.dramaTitle} · 第 ${this.currentEpisodeIndex} 集`)
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              Row({ space: 10 }) {
                Button('恢复主画面')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColors.white)
                  .backgroundColor(AppColors.hongguoRed)
                  .height(34)
                  .padding({ left: 16, right: 16 })
                  .borderRadius(17)
                  .onClick(() => {
                    this.togglePictureInPicture();
                  })

                Button('最小化窗口')
                  .fontSize(12.5)
                  .fontColor(AppColors.textPrimary)
                  .backgroundColor(AppColors.bgElevated)
                  .height(34)
                  .padding({ left: 14, right: 14 })
                  .borderRadius(17)
                  .onClick(() => {
                    this.minimizeMainWindowForPiP();
                  })
              }
              .margin({ top: 4 })
            }
            .padding(20)
            .backgroundColor(AppColors.bgCard)
            .border({ width: 1, color: AppColors.whiteAlpha12 })
            .borderRadius(16)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(AppColors.black)
          .zIndex(6)
        }

        if (this.isAudioOnly) {
          Column() {
            Column({ space: 10 }) {
              Text('🎧 后台听剧模式运行中')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)

              Text(`${this.dramaTitle} · 第 ${this.currentEpisodeIndex} 集`)
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              Button('恢复视频画面')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .height(34)
                .padding({ left: 18, right: 18 })
                .borderRadius(17)
                .onClick(() => {
                  this.isAudioOnly = false;
                  this.resetControlsTimer();
                })
            }
            .padding(20)
            .backgroundColor(AppColors.bgCard)
            .border({ width: 1, color: AppColors.whiteAlpha12 })
            .borderRadius(16)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(AppColors.black)
          .zIndex(5)
        }

        if (this.isBuffering && !this.isAudioOnly) {
          Column({ space: 8 }) {
            LoadingProgress()
              .width(42)
              .height(42)
              .color(AppColors.hongguoRed)
            Text('正在加载短剧视频...')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
          }
          .hitTestBehavior(HitTestMode.None)
        }

        if (this.saveWarningText) {
          Row({ space: 8 }) {
            Text(this.saveWarningText)
              .fontSize(11.5)
              .fontColor(AppColors.white)
              .layoutWeight(1)
            Text('✕')
              .fontSize(12)
              .fontColor(AppColors.whiteAlpha70)
              .onClick(() => {
                this.saveWarningText = '';
              })
          }
          .width('90%')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(AppColors.maskDark80)
          .borderRadius(10)
          .position({ x: '5%', y: 82 })
          .zIndex(8)
        }

        if (this.showControls && !this.isPiPActive) {
          PlayerControlsView({
            dramaTitle: this.dramaTitle,
            currentEpisodeIndex: this.currentEpisodeIndex,
            isPlaying: this.isPlaying,
            isBuffering: this.isBuffering,
            isFullscreen: this.isFullscreen,
            isAudioOnly: this.isAudioOnly,
            isOfflineMode: this.isOfflineMode,
            danmakuEnabled: this.danmakuEnabled,
            showPiPButton: this.pipSupported && this.pipEnabledPref && this.effectiveLayoutMode !== 'tv',
            isPiPActive: this.isPiPActive,
            qualityLabel: this.getQualityBadgeText(),
            speed: this.speed,
            currentPosition: this.currentPosition,
            duration: this.duration,
            onBack: () => {
              if (this.isFullscreen) {
                this.isFullscreen = false;
              } else {
                router.back();
              }
            },
            onPrevious: () => {
              this.playPreviousEpisode();
              this.resetControlsTimer();
            },
            onTogglePlay: () => {
              this.togglePlayPause();
              this.resetControlsTimer();
            },
            onNext: () => {
              this.playNextEpisode();
              this.resetControlsTimer();
            },
            onCycleSpeed: () => {
              this.cycleSpeed();
            },
            onCycleQuality: () => {
              this.cycleQuality();
            },
            onToggleDanmaku: () => {
              this.danmakuEnabled = !this.danmakuEnabled;
              promptAction.showToast({ message: this.danmakuEnabled ? '弹幕已开启' : '弹幕已关闭' });
              this.resetControlsTimer();
            },
            onToggleAudioOnly: () => {
              this.isAudioOnly = !this.isAudioOnly;
              if (this.isAudioOnly && this.isPiPActive && this.pipController) {
                this.pipController.stopPiP().catch(() => {});
              }
              this.syncPiPAutoStart();
              this.resetControlsTimer();
            },
            onToggleFullscreen: () => {
              this.isFullscreen = !this.isFullscreen;
              this.resetControlsTimer();
            },
            onTogglePiP: () => {
              this.togglePictureInPicture();
              this.resetControlsTimer();
            },
            onSeek: (value: number) => {
              this.currentPosition = value;
              this.playerController.seek(value);
              this.resetControlsTimer();
            },
            onOpenComments: () => {
              this.isFullscreen = false;
              this.currentTab = 2;
              this.loadComments(false);
            }
          })
        }
      }
      .width(this.isWideSplitLayout() ? 0 : '100%')
      .layoutWeight(this.isWideSplitLayout() ? 1 : 0)
      .height(this.isFullscreen || this.isWideSplitLayout() ? '100%' : 270)
      .clip(true)
      .backgroundColor(this.getViewportBackgroundColor())
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const w = Number(newVal.width);
        const h = Number(newVal.height);
        if (w > 0 && h > 0) {
          this.viewportWidthVp = w;
          this.viewportHeightVp = h;
        }
      })

      if (!this.isFullscreen && this.isOfflineMode) {
        Scroll() {
          Column({ space: 14 }) {
            Row({ space: 8 }) {
              Text('离线模式')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(6)
              Text(this.dramaTitle)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')

            Text(`正在播放本地缓存 · 第 ${this.currentEpisodeIndex} 集（已缓存 ${this.offlineTasks.length} 集）`)
              .fontSize(12.5)
              .fontColor(AppColors.textSecondary)
              .width('100%')

            if (this.offlineTasks.length > 0) {
              Grid() {
                ForEach(this.offlineTasks, (task: DownloadTask) => {
                  GridItem() {
                    Button(`${task.episodeIndex}`)
                      .width('100%')
                      .height(42)
                      .fontSize(13.5)
                      .fontWeight(task.episodeIndex === this.currentEpisodeIndex ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(task.episodeIndex === this.currentEpisodeIndex ? AppColors.white : AppColors.textPrimary)
                      .backgroundColor(task.episodeIndex === this.currentEpisodeIndex ? AppColors.hongguoRed : AppColors.bgCard)
                      .borderRadius(8)
                      .onClick(() => {
                        this.localFilePath = task.localFilePath || '';
                        this.startPlayback(task.episodeIndex);
                      })
                  }
                }, (task: DownloadTask) => task.id)
              }
              .columnsTemplate('1fr 1fr 1fr 1fr 1fr')
              .columnsGap(8)
              .rowsGap(8)
              .width('100%')
            }
          }
          .padding(16)
          .width('100%')
        }
        .align(Alignment.TopStart)
        .layoutWeight(this.isWideSplitLayout() ? 0 : 1)
        .width(this.isWideSplitLayout() ? this.getSidePanelWidth() : '100%')
        .height(this.isWideSplitLayout() ? '100%' : 0)
        .border({
          width: this.isWideSplitLayout() ? { left: 1 } : 0,
          color: AppColors.divider
        })
      } else if (!this.isFullscreen && !this.isOfflineMode) {
        Column() {
          PlayerMobilePanelView({
            currentTab: this.currentTab,
            isFavorite: this.isFavorite,
            currentEpisodeIndex: this.currentEpisodeIndex,
            detail: this.detail,
            seasons: this.seasons,
            coverUrl: this.coverUrl,
            dramaTitle: this.dramaTitle,
            comments: this.comments,
            totalComments: this.totalComments,
            isLoadingComments: this.isLoadingComments,
            hasMoreComments: this.hasMoreComments,
            selectedComment: this.selectedComment,
            replies: this.replies,
            isLoadingReplies: this.isLoadingReplies,
            onTabChange: (tab: number) => {
              this.currentTab = tab;
              if (tab === 2) {
                this.loadComments(false);
              }
            },
            onToggleFavorite: () => {
              this.toggleFavorite();
            },
            onSelectEpisode: (epIndex: number) => {
              this.startPlayback(epIndex);
            },
            onSelectSeason: (season: SeasonInfo) => {
              this.switchSeasonInPlace(season);
            },
            onDownloadCurrent: () => {
              this.downloadCurrentEpisode();
            },
            onLoadMoreComments: () => {
              this.loadComments(true);
            },
            onSelectComment: (comment: CommentItem) => {
              this.openCommentReplies(comment);
            },
            onBackToComments: () => {
              this.selectedComment = null;
            }
          })
        }
        .layoutWeight(this.isWideSplitLayout() ? 0 : 1)
        .width(this.isWideSplitLayout() ? this.getSidePanelWidth() : '100%')
        .height(this.isWideSplitLayout() ? '100%' : 0)
        .border({
          width: this.isWideSplitLayout() ? { left: 1 } : 0,
          color: AppColors.divider
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
    .focusable(true)
    .defaultFocus(true)
    .onKeyEvent((event: KeyEvent) => {
      if (event.type !== KeyType.Down) {
        return;
      }
      if (event.keyCode === KeyCode.KEYCODE_DPAD_UP || event.keyCode === KeyCode.KEYCODE_PAGE_UP) {
        this.playPreviousEpisode();
        this.resetControlsTimer();
      } else if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN || event.keyCode === KeyCode.KEYCODE_PAGE_DOWN) {
        this.playNextEpisode();
        this.resetControlsTimer();
      } else if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT) {
        this.seekByDelta(-5000);
      } else if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT) {
        this.seekByDelta(5000);
      } else if (event.keyCode === KeyCode.KEYCODE_SPACE ||
        event.keyCode === KeyCode.KEYCODE_ENTER ||
        event.keyCode === KeyCode.KEYCODE_DPAD_CENTER) {
        this.togglePlayPause();
      } else if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.isFullscreen) {
        this.isFullscreen = false;
      }
    })
  }
}
