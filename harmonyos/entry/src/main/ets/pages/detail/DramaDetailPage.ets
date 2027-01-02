import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import hilog from '@ohos.hilog';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { DramaDetail, EpisodeInfo, SeasonInfo, getDramaContentTypeLabel } from '../../models/Drama';
import { CoreEngine } from '../../core/engine/CoreEngine';
import { LocalStore, WatchHistoryItem } from '../../core/store/LocalStore';
import { AccountService } from '../../core/account/AccountService';
import { DownloadManager } from '../../core/download/DownloadManager';
import { DownloadStatus, DownloadTask } from '../../models/Download';
import { LayoutConfig } from '../../core/ui/LayoutConfig';

const EP_PAGE_SIZE = 30;
const MAX_BATCH_DOWNLOAD_COUNT = 500;

@Entry
@Component
struct DramaDetailPage {
  @State dramaId: string = '';
  @State dramaTitle: string = '';
  @State initialCoverUrl: string = '';
  @State initialReleaseStatus: string = '';
  @State initialOnlineDate: string = '';
  @State initialHeat: string = '';
  @State contentType: number = 0;
  @State itemType: number = 1;

  @State detail: DramaDetail | null = null;
  @State seasons: SeasonInfo[] = [];
  @State isFavorited: boolean = false;
  @State isSubscribed: boolean = false;
  @State isReserving: boolean = false;
  @State isLoading: boolean = true;
  @State isIntroExpanded: boolean = false;
  @State watchHistory: WatchHistoryItem | null = null;
  @State episodePage: number = 0;
  @State showDownloadPicker: boolean = false;
  @State selectedDownloadEps: number[] = [];
  @State downloadStatusMap: Record<string, number> = {};
  @State rangeNoticeText: string = '';
  @State rangeOverLimit: boolean = false;
  @State showRangeDialog: boolean = false;
  @State rangeStartText: string = '1';
  @State rangeEndText: string = '';
  @State rangeToLast: boolean = false;
  @State rangeErrorText: string = '';
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;

  private isWideMode(): boolean {
    return this.windowWidthVp >= 600 && LayoutConfig.isWideViewport(this.effectiveLayoutMode, this.windowWidthVp);
  }

  private getEpisodeGridColumns(): string {
    if (!this.isWideMode()) {
      return '1fr 1fr 1fr 1fr 1fr';
    }
    return LayoutConfig.getColumnsTemplate(this.windowWidthVp >= 1000 ? 10 : 8);
  }

  private downloadListener = (_tasks: DownloadTask[]) => {
    this.syncDownloadStatuses();
  };

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, Object>;
    if (params) {
      this.dramaId = (params['dramaId'] as string) ?? '';
      this.dramaTitle = (params['dramaTitle'] as string) ?? '';
      this.initialCoverUrl = (params['coverUrl'] as string) ?? '';
      this.initialReleaseStatus = (params['releaseStatus'] as string) ?? '';
      this.initialOnlineDate = (params['onlineDate'] as string) ?? '';
      this.initialHeat = (params['heat'] as string) ?? '';
      this.contentType = Number(params['contentType'] || 0);
      this.itemType = Number(params['itemType'] || 1);
    }
    DownloadManager.getInstance().init().then(() => {
      DownloadManager.getInstance().addListener(this.downloadListener);
      this.syncDownloadStatuses();
    });
    this.loadDetail();
  }

  aboutToDisappear(): void {
    DownloadManager.getInstance().removeListener(this.downloadListener);
  }

  private syncDownloadStatuses(): void {
    if (!this.dramaId || !this.detail) return;
    const next: Record<string, number> = {};
    for (let i = 0; i < this.detail.episodes.length; i++) {
      const idx = this.detail.episodes[i].index;
      next[String(idx)] = DownloadManager.getInstance().getEpisodeStatus(this.dramaId, idx);
    }
    this.downloadStatusMap = next;
  }

  private getEpDownloadStatus(epIndex: number): DownloadStatus {
    const val = this.downloadStatusMap[String(epIndex)];
    if (val !== undefined) return val as DownloadStatus;
    return this.dramaId ? DownloadManager.getInstance().getEpisodeStatus(this.dramaId, epIndex) : DownloadStatus.IDLE;
  }

  private isEpProtectedFromEnqueue(epIndex: number): boolean {
    const st = this.getEpDownloadStatus(epIndex);
    return st === DownloadStatus.COMPLETED || st === DownloadStatus.DOWNLOADING || st === DownloadStatus.QUEUED;
  }

  private getEpBadgeLabel(epIndex: number): string {
    const st = this.getEpDownloadStatus(epIndex);
    if (st === DownloadStatus.COMPLETED) return '已缓存';
    if (st === DownloadStatus.DOWNLOADING) return '下载中';
    if (st === DownloadStatus.QUEUED) return '排队中';
    return '';
  }

  onPageShow(): void {
    if (this.dramaId && !this.isLoading) {
      this.refreshLocalStates();
    }
  }

  async refreshLocalStates(): Promise<void> {
    this.isFavorited = await LocalStore.getInstance().isFavorite(this.dramaId);
    this.watchHistory = await LocalStore.getInstance().getHistoryByDramaId(this.dramaId);
  }

  async loadDetail(): Promise<void> {
    this.isLoading = true;
    this.episodePage = 0;
    this.showDownloadPicker = false;
    this.selectedDownloadEps = [];
    this.rangeNoticeText = '';
    this.rangeOverLimit = false;
    this.showRangeDialog = false;

    if (this.dramaId) {
      const loaded = await CoreEngine.getInstance().getDramaDetail(this.dramaId, this.contentType, this.itemType);
      this.detail = loaded;
      if (loaded) {
        if (loaded.contentType && loaded.contentType > 0) this.contentType = loaded.contentType;
        if (loaded.itemType && loaded.itemType > 0) this.itemType = loaded.itemType;
        this.isSubscribed = Boolean(loaded.onlineSubscribed);
      }
      await this.refreshLocalStates();
      if (!this.isSubscribed) {
        this.isSubscribed = await LocalStore.getInstance().isLocallySubscribed(this.dramaId);
      }
      if (AccountService.getInstance().isLoggedIn()) {
        AccountService.getInstance().getSocialDetail(this.dramaId).then((social) => {
          if (social) {
            this.isSubscribed = social.onlineSubscribed;
            if (social.contentType > 0) this.contentType = social.contentType;
            if (social.itemType > 0) this.itemType = social.itemType;
          }
        });
      }
      if (this.watchHistory && this.watchHistory.episodeIndex > 0) {
        this.episodePage = Math.floor((this.watchHistory.episodeIndex - 1) / EP_PAGE_SIZE);
      }
      this.syncDownloadStatuses();
      this.loadSeasons();
    }
    this.isLoading = false;
  }

  async loadSeasons(): Promise<void> {
    if (!this.dramaId) return;
    const list = await CoreEngine.getInstance().getSeriesSeasons(this.dramaId);
    if (list.length > 1) {
      this.seasons = list;
    } else if (this.detail) {
      this.seasons = [];
    }
  }

  switchSeasonInPlace(season: SeasonInfo): void {
    if (!season.dramaId || season.dramaId === this.dramaId) return;
    this.dramaId = season.dramaId;
    this.dramaTitle = '';
    this.initialCoverUrl = season.coverUrl || '';
    this.initialReleaseStatus = season.releaseStatus || '';
    this.initialOnlineDate = '';
    this.initialHeat = '';
    this.loadDetail();
  }

  isUpcomingDrama(): boolean {
    if (this.detail) {
      return this.detail.releaseStatus === 'upcoming' || (this.detail.episodes.length === 0 && this.initialReleaseStatus === 'upcoming');
    }
    return this.initialReleaseStatus === 'upcoming';
  }

  async toggleFavorite(): Promise<void> {
    if (!this.detail) return;
    this.isFavorited = await LocalStore.getInstance().toggleFavorite(this.detail);
    if (AccountService.getInstance().isLoggedIn()) {
      AccountService.getInstance().syncCloudFavorite(this.detail.id, this.isFavorited);
    }
    promptAction.showToast({ message: this.isFavorited ? '已加入追剧列表' : '已取消追剧' });
  }

  async toggleSubscribe(): Promise<void> {
    if (this.isReserving || !this.dramaId) return;
    this.isReserving = true;
    const nextState = !this.isSubscribed;
    try {
      const ok = await AccountService.getInstance().setSubscribe(
        this.dramaId,
        this.contentType || 1002,
        this.itemType || 1,
        nextState
      );
      if (ok) {
        this.isSubscribed = nextState;
        promptAction.showToast({ message: nextState ? '已预约，上线后将提醒追剧' : '已取消预约' });
      } else {
        promptAction.showToast({ message: '预约操作未完成，请稍后重试' });
      }
    } finally {
      this.isReserving = false;
    }
  }

  playEpisode(episodeIndex: number, resumePosMs: number = 0): void {
    if (!this.detail || this.detail.episodes.length === 0) return;
    try {
      router.pushUrl({
        url: 'pages/player/PlayerPage',
        params: {
          dramaId: this.detail.id,
          dramaTitle: this.detail.title,
          coverUrl: this.detail.coverUrl,
          episodeIndex: episodeIndex,
          initialPosition: resumePosMs,
          contentType: this.contentType || this.detail.contentType || 0,
          itemType: this.itemType || this.detail.itemType || 1
        }
      });
    } catch (e) {
      hilog.error(0x0000, 'DramaDetailPage', 'playEpisode error: %{public}s', JSON.stringify(e));
    }
  }

  toggleSelectDownloadEp(epIndex: number): void {
    if (this.isEpProtectedFromEnqueue(epIndex)) {
      const label = this.getEpBadgeLabel(epIndex);
      promptAction.showToast({ message: `第${epIndex}集${label}，已自动跳过` });
      return;
    }
    const idx = this.selectedDownloadEps.indexOf(epIndex);
    if (idx >= 0) {
      this.selectedDownloadEps = this.selectedDownloadEps.filter((n: number) => n !== epIndex);
    } else {
      if (this.selectedDownloadEps.length >= MAX_BATCH_DOWNLOAD_COUNT) {
        promptAction.showToast({ message: `一次最多加入 ${MAX_BATCH_DOWNLOAD_COUNT} 集，请分批下载` });
        return;
      }
      this.selectedDownloadEps = this.selectedDownloadEps.concat([epIndex]);
    }
  }

  selectAllAvailableForDownload(): void {
    if (!this.detail) return;
    const available: EpisodeInfo[] = [];
    for (let i = 0; i < this.detail.episodes.length; i++) {
      const ep = this.detail.episodes[i];
      if (!this.isEpProtectedFromEnqueue(ep.index)) {
        available.push(ep);
      }
    }
    if (available.length === 0) {
      promptAction.showToast({ message: '全部剧集均已缓存或已在下载队列中' });
      return;
    }
    const picked = available.slice(0, MAX_BATCH_DOWNLOAD_COUNT);
    this.selectedDownloadEps = picked.map((ep: EpisodeInfo) => ep.index);
    if (available.length > MAX_BATCH_DOWNLOAD_COUNT) {
      const firstEp = picked[0].index;
      const lastEp = picked[picked.length - 1].index;
      const nextEp = available[MAX_BATCH_DOWNLOAD_COUNT].index;
      this.rangeOverLimit = true;
      this.rangeNoticeText = `已选前 ${MAX_BATCH_DOWNLOAD_COUNT} 集（第 ${firstEp}–${lastEp} 集）；可使用「按范围选择」从第 ${nextEp} 集起分批下载`;
    } else {
      this.rangeOverLimit = false;
      this.rangeNoticeText = '';
    }
  }

  private getEpisodeBounds(): number[] {
    if (!this.detail || this.detail.episodes.length === 0) return [1, 1];
    let minEp = this.detail.episodes[0].index;
    let maxEp = this.detail.episodes[0].index;
    for (let i = 1; i < this.detail.episodes.length; i++) {
      const n = this.detail.episodes[i].index;
      if (n < minEp) minEp = n;
      if (n > maxEp) maxEp = n;
    }
    return [minEp, maxEp];
  }

  openRangeSelector(): void {
    if (!this.detail || this.detail.episodes.length === 0) return;
    let firstAvail = this.detail.episodes[0].index;
    let hasAvail = false;
    for (let i = 0; i < this.detail.episodes.length; i++) {
      if (!this.isEpProtectedFromEnqueue(this.detail.episodes[i].index)) {
        firstAvail = this.detail.episodes[i].index;
        hasAvail = true;
        break;
      }
    }
    if (!hasAvail) {
      promptAction.showToast({ message: '全部剧集均已缓存或已在下载队列中' });
      return;
    }
    this.rangeStartText = String(firstAvail);
    this.rangeEndText = '';
    this.rangeToLast = false;
    this.rangeErrorText = '';
    this.showRangeDialog = true;
  }

  private getRangePreviewText(): string {
    if (!this.detail || this.detail.episodes.length === 0) return '';
    const bounds = this.getEpisodeBounds();
    const start = Number(this.rangeStartText.trim());
    const end = this.rangeToLast ? bounds[1] : Number(this.rangeEndText.trim());
    if (!Number.isInteger(start) || !Number.isInteger(end) || start <= 0 || end <= 0 || start > end) {
      return '';
    }
    const inRange = this.detail.episodes.filter((ep: EpisodeInfo) => ep.index >= start && ep.index <= end);
    const available = inRange.filter((ep: EpisodeInfo) => !this.isEpProtectedFromEnqueue(ep.index));
    if (available.length === 0) return '';
    const skippedCount = inRange.length - available.length;
    const skippedText = skippedCount > 0 ? `，自动跳过 ${skippedCount} 集已下载` : '';
    const overLimit = available.length > MAX_BATCH_DOWNLOAD_COUNT;
    const firstPicked = available[0].index;
    const lastPicked = overLimit ? available[MAX_BATCH_DOWNLOAD_COUNT - 1].index : available[available.length - 1].index;
    const nextBatch = overLimit ? available[MAX_BATCH_DOWNLOAD_COUNT].index : 0;
    if (overLimit) {
      return `范围内共有 ${available.length} 集未下载${skippedText}；受单次最多 ${MAX_BATCH_DOWNLOAD_COUNT} 集限制，本次将先选第 ${firstPicked}–${lastPicked} 集，下批可从第 ${nextBatch} 集起继续。`;
    }
    return `即将选中第 ${firstPicked}–${lastPicked} 集（共 ${available.length} 集${skippedText}）`;
  }

  private applyRangeSelection(): void {
    if (!this.detail || this.detail.episodes.length === 0) return;
    const bounds = this.getEpisodeBounds();
    const start = Number(this.rangeStartText.trim());
    if (!Number.isInteger(start) || start <= 0) {
      this.rangeErrorText = '请输入有效的起始集数';
      return;
    }
    const end = this.rangeToLast ? bounds[1] : Number(this.rangeEndText.trim());
    if (!Number.isInteger(end) || end <= 0) {
      this.rangeErrorText = '请输入有效的结束集数，或开启「到最后一集」';
      return;
    }
    if (start > end) {
      this.rangeErrorText = '起始集不能大于结束集';
      return;
    }
    const inRange = this.detail.episodes.filter((ep: EpisodeInfo) => ep.index >= start && ep.index <= end);
    if (inRange.length === 0) {
      this.rangeErrorText = `第 ${start}–${end} 集范围内没有可选分集（共第 ${bounds[0]}–${bounds[1]} 集）`;
      return;
    }
    const available = inRange.filter((ep: EpisodeInfo) => !this.isEpProtectedFromEnqueue(ep.index));
    if (available.length === 0) {
      this.rangeErrorText = `第 ${start}–${end} 集均已下载或已在下载列表中`;
      return;
    }
    const skippedCount = inRange.length - available.length;
    const skippedHint = skippedCount > 0 ? `，已跳过 ${skippedCount} 集已下载/队列中` : '';
    const picked = available.slice(0, MAX_BATCH_DOWNLOAD_COUNT);
    const firstPicked = picked[0].index;
    const lastPicked = picked[picked.length - 1].index;
    const overLimit = available.length > MAX_BATCH_DOWNLOAD_COUNT;
    const nextStart = overLimit ? available[MAX_BATCH_DOWNLOAD_COUNT].index : 0;

    this.selectedDownloadEps = picked.map((ep: EpisodeInfo) => ep.index);
    this.rangeOverLimit = overLimit;
    this.rangeNoticeText = overLimit
      ? `所选范围共 ${available.length} 集未下载${skippedHint}，超过单次 ${MAX_BATCH_DOWNLOAD_COUNT} 集上限；已先选第 ${firstPicked}–${lastPicked} 集，加入下载后可再从第 ${nextStart} 集起选下一批。`
      : `已选中第 ${firstPicked}–${lastPicked} 集（共 ${picked.length} 集${skippedHint}）。`;
    const firstIdxInList = this.detail.episodes.findIndex((ep: EpisodeInfo) => ep.index === firstPicked);
    if (firstIdxInList >= 0) {
      this.episodePage = Math.floor(firstIdxInList / EP_PAGE_SIZE);
    }
    this.showRangeDialog = false;
  }

  commitDownloads(): void {
    if (!this.detail || this.selectedDownloadEps.length === 0) {
      promptAction.showToast({ message: '请先选择需要缓存的分集' });
      return;
    }
    let queued = 0;
    let skipped = 0;
    for (let i = 0; i < this.selectedDownloadEps.length; i++) {
      const epIdx = this.selectedDownloadEps[i];
      const ep = this.detail.episodes.find((e: EpisodeInfo) => e.index === epIdx);
      if (ep) {
        const added = DownloadManager.getInstance().enqueue(
          this.detail.id,
          this.detail.title,
          this.detail.coverUrl,
          ep.index,
          ep.title,
          ep.rawUrl
        );
        if (added) {
          queued++;
        } else {
          skipped++;
        }
      }
    }
    this.showDownloadPicker = false;
    this.selectedDownloadEps = [];
    this.rangeNoticeText = '';
    this.rangeOverLimit = false;
    this.syncDownloadStatuses();
    if (skipped > 0) {
      promptAction.showToast({ message: `已加入 ${queued} 集，跳过 ${skipped} 集已缓存/队列中剧集` });
    } else {
      promptAction.showToast({ message: `已添加 ${queued} 集至离线下载队列` });
    }
  }

  getTotalEpisodePages(): number {
    const total = this.detail ? this.detail.episodes.length : 0;
    return Math.max(1, Math.ceil(total / EP_PAGE_SIZE));
  }

  getPageIndices(): number[] {
    const count = this.getTotalEpisodePages();
    const list: number[] = [];
    for (let i = 0; i < count; i++) list.push(i);
    return list;
  }

  getPagedEpisodes(): EpisodeInfo[] {
    if (!this.detail) return [];
    const start = this.episodePage * EP_PAGE_SIZE;
    return this.detail.episodes.slice(start, start + EP_PAGE_SIZE);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(22)
            .height(22)
            .fillColor(AppColors.textPrimary)
        }
        .backgroundColor(AppColors.transparent)
        .width(40)
        .height(40)
        .onClick(() => {
          router.back();
        })

        Blank()

        if (!this.isUpcomingDrama() && this.detail && this.detail.episodes.length > 0) {
          Button(this.showDownloadPicker ? '取消缓存' : '⬇ 缓存')
            .fontSize(12.5)
            .fontColor(AppColors.textPrimary)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusLg)
            .height(34)
            .padding({ left: 12, right: 12 })
            .margin({ right: 8 })
            .onClick(() => {
              this.showDownloadPicker = !this.showDownloadPicker;
              this.selectedDownloadEps = [];
              this.rangeNoticeText = '';
              this.rangeOverLimit = false;
            })
        }

        Button(this.isFavorited ? '已追剧' : '+ 追剧')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isFavorited ? AppColors.hongguoRed : AppColors.white)
          .backgroundColor(this.isFavorited ? AppColors.redAlpha15 : AppColors.hongguoRed)
          .border({ width: this.isFavorited ? 1 : 0, color: AppColors.hongguoRed })
          .borderRadius(AppDimensions.radiusLg)
          .height(34)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            this.toggleFavorite();
          })
      }
      .width('100%')
      .padding({ left: AppDimensions.paddingMd, right: AppDimensions.paddingMd, top: 38, bottom: 8 })

      if (this.isLoading) {
        Column() {
          LoadingProgress()
            .width(48)
            .height(48)
            .color(AppColors.hongguoRed)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.detail) {
        Scroll() {
          Column() {
            Column({ space: 16 }) {
              Row({ space: 14 }) {
                Image(this.detail.coverUrl || this.initialCoverUrl)
                  .width(this.isWideMode() ? 140 : 110)
                  .height(this.isWideMode() ? 194 : 152)
                  .borderRadius(AppDimensions.radiusMd)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(AppColors.bgCard)

              Column({ space: 6 }) {
                Text(this.detail.title || this.dramaTitle)
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Row({ space: 6 }) {
                  if (this.isUpcomingDrama()) {
                    Text('即将上线')
                      .fontSize(11)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(AppColors.white)
                      .backgroundColor(AppColors.hongguoRed)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(4)
                  }
                  if (getDramaContentTypeLabel(this.detail)) {
                    Text(getDramaContentTypeLabel(this.detail))
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.detail.contentType === 1003 ? AppColors.hongguoGold : AppColors.white)
                      .backgroundColor('rgba(0, 0, 0, 0.72)')
                      .border({
                        width: 0.8,
                        color: this.detail.contentType === 1003 ? AppColors.hongguoAmber : AppColors.info
                      })
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(4)
                  } else if (this.detail.category) {
                    Text(this.detail.category)
                      .fontSize(10.5)
                      .fontColor(AppColors.textSecondary)
                      .backgroundColor(AppColors.bgCard)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(4)
                  }
                  if (this.detail.remarks || this.initialOnlineDate) {
                    Text(this.detail.remarks || this.initialOnlineDate)
                      .fontSize(12)
                      .fontColor(AppColors.hongguoGold)
                      .maxLines(1)
                  }
                }

                if (this.initialHeat) {
                  Text(this.initialHeat)
                    .fontSize(11.5)
                    .fontColor(AppColors.textSecondary)
                }

                if (this.detail.tags && this.detail.tags.length > 0) {
                  Row({ space: 6 }) {
                    ForEach(this.detail.tags.slice(0, 3), (tag: string) => {
                      Text(tag)
                        .fontSize(10.5)
                        .fontColor(AppColors.textSecondary)
                        .backgroundColor(AppColors.bgCard)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(4)
                    }, (tag: string) => tag)
                  }
                }

                Blank()

                if (this.isUpcomingDrama()) {
                  Button(this.isReserving ? '处理中...' : (this.isSubscribed ? '✓ 已预约上线' : '📅 立即预约'))
                    .width('100%')
                    .height(38)
                    .backgroundColor(this.isSubscribed ? AppColors.bgCard : AppColors.hongguoRed)
                    .border({ width: this.isSubscribed ? 1 : 0, color: AppColors.hongguoRed })
                    .fontColor(this.isSubscribed ? AppColors.hongguoRed : AppColors.white)
                    .borderRadius(AppDimensions.radiusLg)
                    .enabled(!this.isReserving)
                    .onClick(() => {
                      this.toggleSubscribe();
                    })
                } else {
                  Button(this.watchHistory
                    ? `▶ 继续观看 第${this.watchHistory.episodeIndex}集`
                    : '▶ 开始播放')
                    .width('100%')
                    .height(38)
                    .backgroundColor(AppColors.hongguoRed)
                    .fontColor(AppColors.white)
                    .borderRadius(AppDimensions.radiusLg)
                    .onClick(() => {
                      if (this.watchHistory) {
                        this.playEpisode(this.watchHistory.episodeIndex, this.watchHistory.positionMs);
                      } else {
                        this.playEpisode(1, 0);
                      }
                    })
                }
              }
              .layoutWeight(1)
              .height(this.isWideMode() ? 194 : 152)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            if (this.seasons.length > 1) {
              Column({ space: 8 }) {
                Text(`系列剧集（共 ${this.seasons.length} 季）`)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textPrimary)
                  .width('100%')

                Scroll() {
                  Row({ space: 8 }) {
                    ForEach(this.seasons, (season: SeasonInfo) => {
                      Button(season.releaseStatus === 'upcoming' ? `${season.seasonName} · 待上线` : season.seasonName)
                        .fontSize(12.5)
                        .fontWeight(season.dramaId === this.dramaId ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(season.dramaId === this.dramaId ? AppColors.white : AppColors.textSecondary)
                        .backgroundColor(season.dramaId === this.dramaId ? AppColors.hongguoRed : AppColors.bgCard)
                        .height(32)
                        .padding({ left: 14, right: 14 })
                        .borderRadius(16)
                        .onClick(() => {
                          this.switchSeasonInPlace(season);
                        })
                    }, (season: SeasonInfo) => season.dramaId)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .align(Alignment.Start)
                .width('100%')
              }
              .width('100%')
            }

            if (this.detail.intro) {
              Column({ space: 4 }) {
                Text('剧情简介')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textPrimary)

                Text(this.detail.intro)
                  .fontSize(12.5)
                  .fontColor(AppColors.textSecondary)
                  .lineHeight(18)
                  .maxLines(this.isIntroExpanded ? 12 : 3)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .onClick(() => {
                    this.isIntroExpanded = !this.isIntroExpanded;
                  })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(AppDimensions.paddingMd)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(AppDimensions.radiusMd)
            }

            if (this.isUpcomingDrama()) {
              Column({ space: 8 }) {
                Text('📅 该短剧即将上线')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textPrimary)
                Text('剧集尚未开播，点击上方「立即预约」即可在上线后第一时间追剧。')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .width('100%')
              .padding(20)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(AppDimensions.radiusMd)
            } else if (this.detail.episodes.length > 0) {
              Column({ space: 10 }) {
                Row({ space: 4 }) {
                  Text(this.showDownloadPicker ? `选择缓存（已选 ${this.selectedDownloadEps.length} 集）` : '选集')
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColors.textPrimary)

                  Blank()

                  if (this.showDownloadPicker) {
                    Button('全选')
                      .fontSize(12)
                      .fontColor(AppColors.hongguoGold)
                      .backgroundColor(AppColors.transparent)
                      .height(26)
                      .padding({ left: 6, right: 6 })
                      .onClick(() => {
                        this.selectAllAvailableForDownload();
                      })

                    Button('按范围选择')
                      .fontSize(12)
                      .fontColor(AppColors.hongguoRed)
                      .backgroundColor(AppColors.transparent)
                      .height(26)
                      .padding({ left: 6, right: 6 })
                      .onClick(() => {
                        this.openRangeSelector();
                      })

                    Button('清空')
                      .fontSize(12)
                      .fontColor(AppColors.textSecondary)
                      .backgroundColor(AppColors.transparent)
                      .height(26)
                      .padding({ left: 6, right: 4 })
                      .onClick(() => {
                        this.selectedDownloadEps = [];
                        this.rangeNoticeText = '';
                        this.rangeOverLimit = false;
                      })
                  } else {
                    Text(`共 ${this.detail.episodes.length} 集`)
                      .fontSize(12)
                      .fontColor(AppColors.textMuted)
                  }
                }
                .width('100%')

                if (this.showDownloadPicker && this.rangeNoticeText) {
                  Text(this.rangeNoticeText)
                    .fontSize(12)
                    .fontColor(this.rangeOverLimit ? AppColors.hongguoGold : AppColors.textPrimary)
                    .lineHeight(17)
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .backgroundColor(this.rangeOverLimit ? AppColors.goldAlpha15 : AppColors.bgCard)
                    .borderRadius(8)
                }

                if (this.getTotalEpisodePages() > 1) {
                  Scroll() {
                    Row({ space: 8 }) {
                      ForEach(this.getPageIndices(), (pageIdx: number) => {
                        Button(`${pageIdx * EP_PAGE_SIZE + 1}-${Math.min((pageIdx + 1) * EP_PAGE_SIZE, this.detail!.episodes.length)}`)
                          .fontSize(11.5)
                          .fontColor(this.episodePage === pageIdx ? AppColors.white : AppColors.textSecondary)
                          .backgroundColor(this.episodePage === pageIdx ? AppColors.hongguoRed : AppColors.bgCard)
                          .height(28)
                          .padding({ left: 10, right: 10 })
                          .borderRadius(14)
                          .onClick(() => {
                            this.episodePage = pageIdx;
                          })
                      }, (pageIdx: number) => `ep_pg_${pageIdx}`)
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .align(Alignment.Start)
                  .width('100%')
                }

                Grid() {
                  ForEach(this.getPagedEpisodes(), (ep: EpisodeInfo) => {
                    GridItem() {
                      Stack({ alignContent: Alignment.BottomEnd }) {
                        Button(`${ep.index}`)
                          .width('100%')
                          .height(44)
                          .fontSize(14)
                          .fontWeight(this.watchHistory?.episodeIndex === ep.index ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(
                            this.showDownloadPicker && this.selectedDownloadEps.indexOf(ep.index) >= 0
                              ? AppColors.white
                              : (this.isEpProtectedFromEnqueue(ep.index) && this.showDownloadPicker
                                ? AppColors.textMuted
                                : (this.watchHistory?.episodeIndex === ep.index ? AppColors.hongguoRed : AppColors.textPrimary))
                          )
                          .backgroundColor(
                            this.showDownloadPicker && this.selectedDownloadEps.indexOf(ep.index) >= 0
                              ? AppColors.hongguoRed
                              : AppColors.bgCard
                          )
                          .border({
                            width: this.watchHistory?.episodeIndex === ep.index ? 1 : 0,
                            color: AppColors.hongguoRed
                          })
                          .borderRadius(AppDimensions.radiusSm)
                          .onClick(() => {
                            if (this.showDownloadPicker) {
                              this.toggleSelectDownloadEp(ep.index);
                            } else {
                              this.playEpisode(ep.index, 0);
                            }
                          })

                        if (this.getEpBadgeLabel(ep.index)) {
                          Text(this.getEpBadgeLabel(ep.index))
                            .fontSize(8.5)
                            .fontColor(this.getEpDownloadStatus(ep.index) === DownloadStatus.COMPLETED ? AppColors.success : AppColors.hongguoAmber)
                            .padding({ left: 3, right: 3, top: 1, bottom: 1 })
                            .margin({ right: 2, bottom: 2 })
                        }
                      }
                      .width('100%')
                      .height(44)
                    }
                  }, (ep: EpisodeInfo) => `ep_${ep.index}_${this.downloadStatusMap[String(ep.index)] || 0}`)
                }
                .columnsTemplate(this.getEpisodeGridColumns())
                .columnsGap(8)
                .rowsGap(8)
                .width('100%')
              }
              .width('100%')
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 1120 })
          .padding(AppDimensions.paddingLg)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')

        if (this.showDownloadPicker) {
          Row({ space: 12 }) {
            Button('查看离线缓存')
              .layoutWeight(1)
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(21)
              .onClick(() => {
                router.pushUrl({ url: 'pages/downloads/DownloadsPage', params: { showBack: true } });
              })

            Button(`开始下载 (${this.selectedDownloadEps.length})`)
              .layoutWeight(1)
              .height(42)
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.white)
              .backgroundColor(this.selectedDownloadEps.length > 0 ? AppColors.hongguoRed : AppColors.textDisabled)
              .borderRadius(21)
              .enabled(this.selectedDownloadEps.length > 0)
              .onClick(() => {
                this.commitDownloads();
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 20 })
          .backgroundColor(AppColors.bottomNavBg)
        }
      } else {
        Column({ space: 12 }) {
          Text('暂未获取到剧集详情')
            .fontSize(14)
            .fontColor(AppColors.textSecondary)
          Button('重试')
            .fontSize(13)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.hongguoRed)
            .borderRadius(18)
            .onClick(() => {
              this.loadDetail();
            })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      }
      }
      .width('100%')
      .height('100%')

      if (this.showRangeDialog && this.detail) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(AppColors.maskDark65)
            .onClick(() => {
              this.showRangeDialog = false;
            })

          Column({ space: 12 }) {
            Text('按范围选择分集')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
              .width('100%')

            Text(`输入起止集数，系统将自动跳过已下载分集（共第 ${this.getEpisodeBounds()[0]}–${this.getEpisodeBounds()[1]} 集，单次最多选 ${MAX_BATCH_DOWNLOAD_COUNT} 集）`)
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .lineHeight(17)
              .width('100%')

            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text('起始集数')
                  .fontSize(11.5)
                  .fontColor(AppColors.textSecondary)
                TextInput({ text: this.rangeStartText, placeholder: '1' })
                  .type(InputType.Number)
                  .fontSize(14)
                  .fontColor(AppColors.textPrimary)
                  .backgroundColor(AppColors.bgCardHover)
                  .height(38)
                  .borderRadius(8)
                  .onChange((val: string) => {
                    this.rangeStartText = val;
                    this.rangeErrorText = '';
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 4 }) {
                Text('结束集数')
                  .fontSize(11.5)
                  .fontColor(AppColors.textSecondary)
                TextInput({
                  text: this.rangeToLast ? String(this.getEpisodeBounds()[1]) : this.rangeEndText,
                  placeholder: String(this.getEpisodeBounds()[1])
                })
                  .type(InputType.Number)
                  .enabled(!this.rangeToLast)
                  .fontSize(14)
                  .fontColor(this.rangeToLast ? AppColors.textMuted : AppColors.textPrimary)
                  .backgroundColor(AppColors.bgCardHover)
                  .height(38)
                  .borderRadius(8)
                  .onChange((val: string) => {
                    this.rangeEndText = val;
                    this.rangeErrorText = '';
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            Row() {
              Text(`到最后一集（第 ${this.getEpisodeBounds()[1]} 集）`)
                .fontSize(13)
                .fontColor(AppColors.textPrimary)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.rangeToLast })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => {
                  this.rangeToLast = isOn;
                  this.rangeErrorText = '';
                })
            }
            .width('100%')

            if (this.getRangePreviewText()) {
              Text(this.getRangePreviewText())
                .fontSize(12)
                .fontColor(AppColors.hongguoGold)
                .lineHeight(17)
                .width('100%')
                .padding(8)
                .backgroundColor(AppColors.goldAlpha15)
                .borderRadius(8)
            }

            if (this.rangeErrorText) {
              Text(this.rangeErrorText)
                .fontSize(12)
                .fontColor(AppColors.error)
                .width('100%')
            }

            Row({ space: 10 }) {
              Button('取消')
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .fontColor(AppColors.textSecondary)
                .backgroundColor(AppColors.bgCardHover)
                .borderRadius(19)
                .onClick(() => {
                  this.showRangeDialog = false;
                })

              Button('确认选择')
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .borderRadius(19)
                .onClick(() => {
                  this.applyRangeSelection();
                })
            }
            .width('100%')
            .margin({ top: 4 })
          }
          .width('88%')
          .constraintSize({ maxWidth: 420 })
          .padding(18)
          .backgroundColor(AppColors.bgDialog)
          .border({ width: 0.8, color: AppColors.whiteAlpha15 })
          .borderRadius(16)
        }
        .width('100%')
        .height('100%')
        .zIndex(20)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
