import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import hilog from '@ohos.hilog';
import { AppColors } from '../../common/AppColors';
import { DramaItem, DramaDetail } from '../../models/Drama';
import { PlaybackState, DanmakuItem } from '../../models/Episode';
import { PlaybackPreferences } from '../../models/Preferences';
import { PlayerController } from '../../core/player/PlayerController';
import { CoreEngine } from '../../core/engine/CoreEngine';
import { LocalStore } from '../../core/store/LocalStore';
import { AccountService } from '../../core/account/AccountService';
import { DanmakuOverlayView } from '../player/components/DanmakuOverlayView';
import { TanghuluLoadingView } from '../../components/TanghuluLoadingView';

const TAG = 'VideoFeedPage';
const DOMAIN = 0x0000;

@Entry
@Component
export struct VideoFeedPage {
  @StorageProp('activeMainTab') @Watch('onTabActiveChange') activeMainTab: number = 0;
  @StorageProp('isIndexVisible') @Watch('onIndexVisibleChange') isIndexVisible: boolean = true;
  @StorageProp('isAppForeground') @Watch('onAppForegroundChange') isAppForeground: boolean = true;

  @State feedItems: DramaItem[] = [];
  @State currentIndex: number = 0;
  @State isLoading: boolean = true;
  @State isLoadingMore: boolean = false;
  @State hasMore: boolean = true;
  @State isBuffering: boolean = false;
  @State isPlaying: boolean = false;
  @State videoRatio: number = 9 / 16;
  @State progressMs: number = 0;
  @State durationMs: number = 0;
  @State favoritedMap: Record<string, boolean> = {};
  @State showPauseIcon: boolean = false;
  @State chromeVisible: boolean = true;
  @State danmakuEnabled: boolean = true;
  @State danmakuOpacity: number = 0.85;
  @State danmakuFontSize: number = 14;
  @State danmakuAreaRatio: number = 0.55;
  @State verticalEpisodeSwipe: boolean = true;
  @State danmakuItems: DanmakuItem[] = [];
  @State viewportWidthVp: number = 390;
  @State viewportHeightVp: number = 780;

  private swiperController: SwiperController = new SwiperController();
  private playerController: PlayerController = new PlayerController();
  private xComponentController: XComponentController = new XComponentController();
  private surfaceId: string = '';
  private currentPlayingDramaId: string = '';
  private loadingDramaId: string = '';
  private currentDanmakuId: string = '';
  private loadedDanmakuBuckets: Set<number> = new Set();
  private danmakuRetries: Map<number, number> = new Map();
  private feedPage: number = 1;
  private feedFetchPromise: Promise<void> | null = null;
  private hideChromeTimer: number = -1;
  private prefsListener = (prefs: PlaybackPreferences) => {
    this.danmakuEnabled = prefs.danmaku;
    this.danmakuOpacity = prefs.danmakuOpacity;
    this.danmakuFontSize = prefs.danmakuFontSize;
    this.danmakuAreaRatio = prefs.danmakuAreaRatio;
    this.verticalEpisodeSwipe = prefs.verticalEpisodeSwipe;
    this.playerController.setSpeed(prefs.speed);
  };

  aboutToAppear(): void {
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    this.danmakuEnabled = prefs.danmaku;
    this.danmakuOpacity = prefs.danmakuOpacity;
    this.danmakuFontSize = prefs.danmakuFontSize;
    this.danmakuAreaRatio = prefs.danmakuAreaRatio;
    this.verticalEpisodeSwipe = prefs.verticalEpisodeSwipe;
    LocalStore.getInstance().addPreferencesListener(this.prefsListener);
    this.initPlayer();
    if (this.activeMainTab === 1) {
      this.loadFeed();
    }
  }

  aboutToDisappear(): void {
    this.clearHideTimer();
    LocalStore.getInstance().removePreferencesListener(this.prefsListener);
    this.playerController.release();
  }

  onTabActiveChange(): void {
    if (this.activeMainTab === 1) {
      this.chromeVisible = true;
      if (this.feedItems.length === 0 && !this.feedFetchPromise) {
        this.loadFeed();
      }
      this.scheduleHideChrome();
    }
    this.syncPlaybackActive();
  }

  onIndexVisibleChange(): void {
    if (this.isIndexVisible && this.activeMainTab === 1) {
      this.chromeVisible = true;
    }
    this.syncPlaybackActive();
  }

  onAppForegroundChange(): void {
    this.syncPlaybackActive();
  }

  private isEffectivelyActive(): boolean {
    return this.activeMainTab === 1 && this.isAppForeground && this.isIndexVisible;
  }

  private syncPlaybackActive(): void {
    if (this.isEffectivelyActive()) {
      if (this.feedItems.length > 0 && this.surfaceId) {
        const current = this.feedItems[this.currentIndex];
        if (current && this.currentPlayingDramaId === current.id) {
          if (this.loadingDramaId !== current.id) {
            this.playerController.play();
            this.showPauseIcon = false;
          }
        } else {
          this.playItemAtIndex(this.currentIndex);
        }
      }
      this.scheduleHideChrome();
    } else {
      this.clearHideTimer();
      this.playerController.pause();
    }
  }

  private clearHideTimer(): void {
    if (this.hideChromeTimer !== -1) {
      clearTimeout(this.hideChromeTimer);
      this.hideChromeTimer = -1;
    }
  }

  private scheduleHideChrome(): void {
    this.clearHideTimer();
    if (!this.isPlaying || !this.isEffectivelyActive()) return;
    this.hideChromeTimer = setTimeout(() => {
      if (this.isPlaying && this.isEffectivelyActive()) {
        this.chromeVisible = false;
      }
    }, 4000);
  }

  initPlayer(): void {
    this.playerController.setListener((state: PlaybackState) => {
      this.isPlaying = state.isPlaying;
      this.isBuffering = state.isBuffering;
      this.progressMs = state.currentPosition;
      this.durationMs = state.duration;
      if (state.aspectRatio && state.aspectRatio > 0) {
        this.videoRatio = state.aspectRatio;
      }
      if (state.isPlaying && this.chromeVisible && this.hideChromeTimer === -1) {
        this.scheduleHideChrome();
      }
      if (this.danmakuEnabled && this.currentDanmakuId && state.duration > 0) {
        this.ensureDanmakuBucket(state.currentPosition, state.duration);
      }
    });

    this.playerController.setOnCompleted(() => {
      this.playNextVideo();
    });
  }

  private async ensureDanmakuBucket(posMs: number, durMs: number): Promise<void> {
    const bucket = Math.floor(posMs / 30000) * 30000;
    if (this.loadedDanmakuBuckets.has(bucket) || bucket >= durMs) return;
    this.loadedDanmakuBuckets.add(bucket);
    try {
      const res = await CoreEngine.getInstance().getDanmaku(this.currentDanmakuId, bucket, durMs);
      if (res.items.length > 0) {
        const existing = new Set(this.danmakuItems.map((d: DanmakuItem) => d.id));
        const merged = this.danmakuItems.slice();
        for (let i = 0; i < res.items.length; i++) {
          if (!existing.has(res.items[i].id)) {
            merged.push(res.items[i]);
          }
        }
        merged.sort((a: DanmakuItem, b: DanmakuItem) => a.timeMs - b.timeMs);
        this.danmakuItems = merged;
      }
    } catch (_) {
      const attempts = (this.danmakuRetries.get(bucket) || 0) + 1;
      if (attempts < 2) {
        this.danmakuRetries.set(bucket, attempts);
        this.loadedDanmakuBuckets.delete(bucket);
      }
    }
  }

  async loadFeed(): Promise<void> {
    if (this.feedFetchPromise) {
      await this.feedFetchPromise;
      return;
    }
    this.feedFetchPromise = this.performLoadFeed();
    try {
      await this.feedFetchPromise;
    } finally {
      this.feedFetchPromise = null;
    }
  }

  private async performLoadFeed(): Promise<void> {
    this.isLoading = true;
    this.feedPage = 1;
    try {
      this.feedItems = await CoreEngine.getInstance().getFeedDramas(1);
      const nextMap: Record<string, boolean> = {};
      for (let i = 0; i < this.feedItems.length; i++) {
        const item = this.feedItems[i];
        nextMap[item.id] = await LocalStore.getInstance().isFavorite(item.id);
      }
      this.favoritedMap = nextMap;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'loadFeed error: %{public}s', JSON.stringify(e));
    }
    this.isLoading = false;
    if (this.isEffectivelyActive() && this.surfaceId && this.feedItems.length > 0) {
      this.playItemAtIndex(this.currentIndex);
    }
  }

  async loadMoreFeed(): Promise<void> {
    if (this.isLoadingMore || !this.hasMore) return;
    this.isLoadingMore = true;
    try {
      this.feedPage += 1;
      const newItems = await CoreEngine.getInstance().getFeedDramas(this.feedPage);
      if (newItems && newItems.length > 0) {
        const nextMap: Record<string, boolean> = {};
        const oldKeys = Object.keys(this.favoritedMap);
        for (let k = 0; k < oldKeys.length; k++) {
          nextMap[oldKeys[k]] = this.favoritedMap[oldKeys[k]];
        }
        for (let i = 0; i < newItems.length; i++) {
          nextMap[newItems[i].id] = await LocalStore.getInstance().isFavorite(newItems[i].id);
        }
        this.favoritedMap = nextMap;
        this.feedItems.push(...newItems);
      } else {
        this.hasMore = false;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'loadMoreFeed error: %{public}s', JSON.stringify(e));
    } finally {
      this.isLoadingMore = false;
    }
  }

  playNextVideo(): void {
    const nextIndex = this.currentIndex + 1;
    if (nextIndex < this.feedItems.length) {
      this.swiperController.showNext();
      setTimeout(() => {
        if (this.currentIndex !== nextIndex) {
          this.currentIndex = nextIndex;
          this.playItemAtIndex(nextIndex);
        }
      }, 350);
    } else {
      this.loadMoreFeed().then(() => {
        if (this.currentIndex + 1 < this.feedItems.length) {
          this.swiperController.showNext();
        }
      });
    }
  }

  async playItemAtIndex(index: number): Promise<void> {
    if (!this.isEffectivelyActive()) return;
    if (index < 0 || index >= this.feedItems.length) return;
    const drama = this.feedItems[index];
    if (this.currentPlayingDramaId === drama.id && (this.isPlaying || this.loadingDramaId === drama.id)) {
      return;
    }
    this.currentPlayingDramaId = drama.id;
    this.loadingDramaId = drama.id;
    this.isBuffering = true;
    this.showPauseIcon = false;
    this.chromeVisible = true;
    this.progressMs = 0;
    this.durationMs = 0;
    this.danmakuItems = [];
    this.currentDanmakuId = '';
    this.loadedDanmakuBuckets.clear();
    this.danmakuRetries.clear();

    try {
      const detail: DramaDetail | null = await CoreEngine.getInstance().getDramaDetail(drama.id);
      if (!detail || detail.episodes.length === 0 || this.currentPlayingDramaId !== drama.id || !this.isEffectivelyActive()) {
        this.isBuffering = false;
        return;
      }
      const targetEp = detail.episodes[0];
      const prefs = LocalStore.getInstance().getPlaybackPreferences();
      const playResult = await CoreEngine.getInstance().resolvePlayback(
        targetEp.flag ?? 'hongguo',
        targetEp.rawUrl,
        prefs.quality,
        drama.id
      );
      if (playResult && playResult.url && this.currentPlayingDramaId === drama.id && this.isEffectivelyActive()) {
        this.currentDanmakuId = playResult.danmakuId || '';
        await this.playerController.loadMedia(drama.id, drama.title, 1, playResult, 0, prefs.speed);
        this.scheduleHideChrome();
      } else {
        this.isBuffering = false;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'playItemAtIndex error: %{public}s', JSON.stringify(e));
      this.isBuffering = false;
    } finally {
      if (this.loadingDramaId === drama.id) {
        this.loadingDramaId = '';
      }
    }
  }

  onSwiperChange(index: number): void {
    this.currentIndex = index;
    this.playItemAtIndex(index);
    if (index >= this.feedItems.length - 2 && !this.isLoadingMore && this.hasMore) {
      this.loadMoreFeed();
    }
  }

  handleSurfaceClick(): void {
    if (!this.chromeVisible) {
      this.chromeVisible = true;
      this.scheduleHideChrome();
      return;
    }
    this.togglePlayPause();
  }

  togglePlayPause(): void {
    if (this.isPlaying) {
      this.playerController.pause();
      this.showPauseIcon = true;
      this.chromeVisible = true;
      this.clearHideTimer();
    } else {
      this.playerController.play();
      this.showPauseIcon = false;
      this.scheduleHideChrome();
    }
  }

  async toggleFavorite(drama: DramaItem): Promise<void> {
    this.scheduleHideChrome();
    const nextState = await LocalStore.getInstance().toggleFavorite(drama);
    const nextMap: Record<string, boolean> = {};
    const keys = Object.keys(this.favoritedMap);
    for (let i = 0; i < keys.length; i++) {
      nextMap[keys[i]] = this.favoritedMap[keys[i]];
    }
    nextMap[drama.id] = nextState;
    this.favoritedMap = nextMap;
    if (AccountService.getInstance().isLoggedIn()) {
      AccountService.getInstance().syncCloudFavorite(drama.id, nextState);
    }
    promptAction.showToast({ message: nextState ? '已加入追剧列表' : '已取消追剧' });
  }

  openDramaDetail(drama: DramaItem): void {
    this.playerController.pause();
    router.pushUrl({
      url: 'pages/detail/DramaDetailPage',
      params: {
        dramaId: drama.id,
        dramaTitle: drama.title,
        coverUrl: drama.coverUrl,
        releaseStatus: drama.releaseStatus || '',
        onlineDate: drama.onlineDate || '',
        heat: drama.heat || '',
        contentType: drama.contentType || 0,
        itemType: drama.itemType || 1
      }
    });
  }

  openFullscreenPlayer(drama: DramaItem): void {
    this.playerController.pause();
    router.pushUrl({
      url: 'pages/player/PlayerPage',
      params: {
        dramaId: drama.id,
        dramaTitle: drama.title,
        coverUrl: drama.coverUrl,
        episodeIndex: 1,
        initialPosition: this.progressMs,
        contentType: drama.contentType || 0,
        itemType: drama.itemType || 1,
        initialFullscreen: true
      }
    });
  }

  private getSurfaceWidth(ratio: number): number {
    const vw = this.viewportWidthVp > 0 ? this.viewportWidthVp : 390;
    const vh = this.viewportHeightVp > 0 ? this.viewportHeightVp : 780;
    const r = ratio > 0 ? ratio : 9 / 16;
    return vw / vh > r ? vh * r : vw;
  }

  private getSurfaceHeight(ratio: number): number {
    const vw = this.viewportWidthVp > 0 ? this.viewportWidthVp : 390;
    const vh = this.viewportHeightVp > 0 ? this.viewportHeightVp : 780;
    const r = ratio > 0 ? ratio : 9 / 16;
    return vw / vh > r ? vh : vw / r;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.isLoading && this.feedItems.length === 0) {
        Column() {
          TanghuluLoadingView({ label: '正在加载精选短剧视频...' })
        }
        .justifyContent(FlexAlign.Center)
      } else if (this.feedItems.length === 0) {
        Column({ space: 12 }) {
          Text('暂时无法加载推荐视频')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('请检查网络连接或数据源状态后重试')
            .fontSize(12.5)
            .fontColor(AppColors.textSecondary)
          Button('重新加载')
            .fontSize(13)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.hongguoRed)
            .borderRadius(18)
            .height(36)
            .padding({ left: 22, right: 22 })
            .margin({ top: 4 })
            .onClick(() => {
              this.loadFeed();
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppColors.bgDark)
      } else {
        Swiper(this.swiperController) {
          ForEach(this.feedItems, (drama: DramaItem, index: number) => {
            Stack({ alignContent: Alignment.Center }) {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(AppColors.black)

              if (this.currentIndex === index) {
                Stack({ alignContent: Alignment.Center }) {
                  XComponent({
                    id: 'feedPlayerSurface',
                    type: 'surface',
                    controller: this.xComponentController
                  })
                    .onLoad(() => {
                      this.surfaceId = this.xComponentController.getXComponentSurfaceId();
                      this.playerController.setSurfaceId(this.surfaceId);
                      if (this.isEffectivelyActive()) {
                        this.playItemAtIndex(this.currentIndex);
                      }
                    })
                    .width(this.getSurfaceWidth(this.videoRatio > 0 ? this.videoRatio : 9 / 16))
                    .height(this.getSurfaceHeight(this.videoRatio > 0 ? this.videoRatio : 9 / 16))
                    .backgroundColor(AppColors.black)

                  DanmakuOverlayView({
                    isDanmakuEnabled: this.danmakuEnabled,
                    isPlaying: this.isPlaying,
                    speed: 1.0,
                    currentPositionMs: this.progressMs,
                    items: this.danmakuItems,
                    danmakuOpacity: this.danmakuOpacity,
                    danmakuFontSize: this.danmakuFontSize,
                    danmakuAreaRatio: this.danmakuAreaRatio,
                    topInsetVp: this.viewportWidthVp >= 680 || this.viewportHeightVp < 560 ? 14 : 38
                  })
                }
                .width('100%')
                .height('100%')
                .onClick(() => {
                  this.handleSurfaceClick();
                })
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  Image(drama.coverUrl)
                    .width(this.getSurfaceWidth(9 / 16))
                    .height(this.getSurfaceHeight(9 / 16))
                    .objectFit(ImageFit.Contain)
                }
                .width('100%')
                .height('100%')
              }

              if (this.currentIndex === index && this.isBuffering) {
                LoadingProgress()
                  .width(44)
                  .height(44)
                  .color(AppColors.hongguoRed)
                  .hitTestBehavior(HitTestMode.None)
              }

              if (this.currentIndex === index && this.showPauseIcon) {
                Button({ type: ButtonType.Circle }) {
                  Image($r('app.media.ic_play_arrow'))
                    .width(34)
                    .height(34)
                    .fillColor(AppColors.white)
                    .margin({ left: 3 })
                }
                .backgroundColor(AppColors.maskDark50)
                .width(64)
                .height(64)
                .onClick(() => {
                  this.togglePlayPause();
                })
              }

              if (this.chromeVisible) {
                Stack({ alignContent: Alignment.Bottom }) {
                  Column()
                    .width('100%')
                    .height(340)
                    .linearGradient({
                      direction: GradientDirection.Bottom,
                      colors: [[AppColors.transparent, 0.0], [AppColors.maskDark80, 1.0]]
                    })
                    .hitTestBehavior(HitTestMode.None)

                  Column() {
                    Row() {
                      Text('推荐')
                        .fontSize(20)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(AppColors.white)

                      Blank()

                      Text('上滑换剧')
                        .fontSize(12)
                        .fontColor(AppColors.whiteAlpha70)
                    }
                    .width('100%')
                    .padding({
                      left: 16,
                      right: 16,
                      top: this.viewportWidthVp >= 680 || this.viewportHeightVp < 560 ? 14 : 38,
                      bottom: 8
                    })
                    .hitTestBehavior(HitTestMode.None)

                    Blank()

                    Row({ space: 12 }) {
                      Column({ space: 8 }) {
                        Text(drama.title)
                          .fontSize(20)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(AppColors.white)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })

                        Row({ space: 6 }) {
                          Image($r('app.media.ic_play_circle_outline'))
                            .width(18)
                            .height(18)
                            .fillColor(AppColors.white)
                          Text(drama.remarks ? `第 1 集 · ${drama.remarks}` : '第 1 集')
                            .fontSize(14)
                            .fontColor(AppColors.white)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .padding({ top: 2, bottom: 2 })
                        .onClick(() => {
                          this.openDramaDetail(drama);
                        })

                        if (drama.intro && drama.intro.length > 0) {
                          Text(drama.intro)
                            .fontSize(13)
                            .fontColor(AppColors.whiteAlpha70)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .lineHeight(18)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Column({ space: 10 }) {
                        Column({ space: 2 }) {
                          Button({ type: ButtonType.Circle }) {
                            Image(this.favoritedMap[drama.id] ? $r('app.media.ic_favorite') : $r('app.media.ic_favorite_border'))
                              .width(24)
                              .height(24)
                              .fillColor(this.favoritedMap[drama.id] ? AppColors.hongguoRed : AppColors.white)
                          }
                          .width(46)
                          .height(46)
                          .backgroundColor(AppColors.feedActionBg)
                          .onClick(() => {
                            this.toggleFavorite(drama);
                          })
                          Text(this.favoritedMap[drama.id] ? '已追剧' : '追剧')
                            .fontSize(10.5)
                            .fontColor(AppColors.white)
                        }

                        Column({ space: 2 }) {
                          Button({ type: ButtonType.Circle }) {
                            Image($r('app.media.ic_fullscreen'))
                              .width(24)
                              .height(24)
                              .fillColor(AppColors.white)
                          }
                          .width(46)
                          .height(46)
                          .backgroundColor(AppColors.feedActionBg)
                          .onClick(() => {
                            this.openFullscreenPlayer(drama);
                          })
                          Text('全屏')
                            .fontSize(10.5)
                            .fontColor(AppColors.white)
                        }

                        Column({ space: 2 }) {
                          Button({ type: ButtonType.Circle }) {
                            Image($r('app.media.ic_episodes'))
                              .width(24)
                              .height(24)
                              .fillColor(AppColors.white)
                          }
                          .width(46)
                          .height(46)
                          .backgroundColor(AppColors.feedActionBg)
                          .onClick(() => {
                            this.openDramaDetail(drama);
                          })
                          Text('选集')
                            .fontSize(10.5)
                            .fontColor(AppColors.white)
                        }

                        Column({ space: 2 }) {
                          Button({ type: ButtonType.Circle }) {
                            Text(this.danmakuEnabled ? '弹' : '禁')
                              .fontSize(14)
                              .fontWeight(FontWeight.Bold)
                              .fontColor(this.danmakuEnabled ? AppColors.white : AppColors.textSecondary)
                          }
                          .width(46)
                          .height(46)
                          .backgroundColor(AppColors.feedActionBg)
                          .onClick(() => {
                            this.danmakuEnabled = !this.danmakuEnabled;
                            this.scheduleHideChrome();
                            promptAction.showToast({ message: this.danmakuEnabled ? '已开启弹幕' : '已关闭弹幕' });
                          })
                          Text('弹幕')
                            .fontSize(10.5)
                            .fontColor(AppColors.white)
                        }

                        Column({ space: 2 }) {
                          Button({ type: ButtonType.Circle }) {
                            Image($r('app.media.ic_info_outline'))
                              .width(24)
                              .height(24)
                              .fillColor(AppColors.white)
                          }
                          .width(46)
                          .height(46)
                          .backgroundColor(AppColors.feedActionBg)
                          .onClick(() => {
                            this.openDramaDetail(drama);
                          })
                          Text('详情')
                            .fontSize(10.5)
                            .fontColor(AppColors.white)
                        }
                      }
                      .alignItems(HorizontalAlign.Center)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Bottom)
                    .padding({ left: 16, right: 14, bottom: 14 })

                    if (this.currentIndex === index && this.durationMs > 0) {
                      Slider({
                        value: this.progressMs,
                        min: 0,
                        max: Math.max(1, this.durationMs),
                        style: SliderStyle.InSet
                      })
                        .blockColor(AppColors.white)
                        .trackColor(AppColors.whiteAlpha25)
                        .selectedColor(AppColors.hongguoRed)
                        .width('100%')
                        .height(16)
                        .padding({ left: 12, right: 12, bottom: 8 })
                        .onChange((value: number, mode: SliderChangeMode) => {
                          this.scheduleHideChrome();
                          if (mode === SliderChangeMode.End) {
                            this.playerController.seek(value);
                          }
                        })
                    }
                  }
                  .width('100%')
                  .height('100%')
                }
                .width('100%')
                .height('100%')
                .hitTestBehavior(HitTestMode.Transparent)
              }
            }
            .width('100%')
            .height('100%')
          }, (drama: DramaItem) => drama.id)
        }
        .vertical(true)
        .disableSwipe(!this.verticalEpisodeSwipe)
        .indicator(false)
        .loop(false)
        .width('100%')
        .height('100%')
        .onChange((index: number) => {
          this.onSwiperChange(index);
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.black)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w = Number(newVal.width || 0);
      const h = Number(newVal.height || 0);
      if (w > 0 && h > 0) {
        this.viewportWidthVp = w;
        this.viewportHeightVp = h;
      }
    })
  }
}
