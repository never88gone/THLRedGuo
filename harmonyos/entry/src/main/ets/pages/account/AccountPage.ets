import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { DramaItem } from '../../models/Drama';
import {
  UserProfile,
  LikedVideoItem,
  AnchorItem,
  CloudWatchEntry,
  SubscribeDramaItem
} from '../../models/Account';
import { WatchHistoryItem, LocalStore } from '../../core/store/LocalStore';
import { AccountService } from '../../core/account/AccountService';
import { LayoutConfig } from '../../core/ui/LayoutConfig';

interface TabDef {
  index: number;
  label: string;
}

@Entry
@Component
export struct AccountPage {
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;
  @StorageProp('activeMainTab') @Watch('onActiveTabOrSyncChange') activeMainTab: number = 0;
  @StorageProp('webDavSyncVersion') @Watch('onActiveTabOrSyncChange') webDavSyncVersion: number = 0;
  @State user: UserProfile = {
    userId: '',
    nickname: '未登录用户',
    avatarUrl: '',
    isLoggedIn: false
  };

  @State currentTab: number = 0;
  @State historyList: WatchHistoryItem[] = [];
  @State favoriteList: DramaItem[] = [];
  @State cloudFavorites: CloudWatchEntry[] = [];
  @State cloudHistory: CloudWatchEntry[] = [];
  @State likedVideos: LikedVideoItem[] = [];
  @State anchorsList: AnchorItem[] = [];
  @State subscribeList: SubscribeDramaItem[] = [];
  @State mutatingReserve: boolean = false;
  @State isRefreshing: boolean = false;
  @State isLoadingTab: boolean = false;
  @State errorMessage: string = '';

  aboutToAppear(): void {
    this.refreshAllData();
  }

  onPageShow(): void {
    this.refreshAllData();
  }

  onActiveTabOrSyncChange(): void {
    if (this.activeMainTab === 2) {
      this.refreshAllData();
    }
  }

  getTabDefs(): TabDef[] {
    const tabs: TabDef[] = [
      { index: 0, label: '追剧' },
      { index: 1, label: '历史记录' }
    ];
    if (this.user.isLoggedIn) {
      tabs.push({ index: 2, label: '点赞视频' });
      tabs.push({ index: 3, label: '关注主播' });
      tabs.push({ index: 4, label: '我的预约' });
    }
    return tabs;
  }

  async refreshAllData(): Promise<void> {
    this.isRefreshing = true;
    try {
      this.user = AccountService.getInstance().getCurrentUser();
      if (!this.user.isLoggedIn && this.currentTab >= 2) {
        this.currentTab = 0;
      }
      this.historyList = await LocalStore.getInstance().getHistory();
      this.favoriteList = await LocalStore.getInstance().getFavorites();
      await this.loadActiveTabData();
    } finally {
      this.isRefreshing = false;
    }
  }

  private normalizeDramaId(id: string): string {
    return String(id || '').replace(/^hongguo:/, '');
  }

  private getLocalWatchEpisode(dramaId: string): number {
    const target = this.normalizeDramaId(dramaId);
    for (let i = 0; i < this.historyList.length; i++) {
      if (this.normalizeDramaId(this.historyList[i].dramaId) === target) {
        return this.historyList[i].episodeIndex > 0 ? this.historyList[i].episodeIndex : 0;
      }
    }
    return 0;
  }

  private mergeCloudHistoryWithLocal(cloud: CloudWatchEntry[], local: WatchHistoryItem[]): CloudWatchEntry[] {
    const mergedMap: Map<string, CloudWatchEntry> = new Map();
    for (let i = 0; i < cloud.length; i++) {
      const c = cloud[i];
      const key = this.normalizeDramaId(c.dramaId);
      if (!key) continue;
      mergedMap.set(key, {
        dramaId: c.dramaId,
        dramaTitle: c.dramaTitle,
        coverUrl: c.coverUrl,
        episodeIndex: c.episodeIndex,
        episodes: c.episodes,
        positionMs: c.positionMs,
        durationMs: c.durationMs,
        updatedAt: c.updatedAt
      });
    }
    for (let i = 0; i < local.length; i++) {
      const l = local[i];
      const key = this.normalizeDramaId(l.dramaId);
      if (!key) continue;
      const existing = mergedMap.get(key);
      if (!existing) {
        mergedMap.set(key, {
          dramaId: l.dramaId,
          dramaTitle: l.dramaTitle,
          coverUrl: l.coverUrl,
          episodeIndex: l.episodeIndex,
          episodes: 0,
          positionMs: l.positionMs,
          durationMs: l.durationMs,
          updatedAt: l.updatedAt
        });
      } else {
        const useLocalEp = existing.episodeIndex <= 0 || l.updatedAt > existing.updatedAt;
        mergedMap.set(key, {
          dramaId: existing.dramaId || l.dramaId,
          dramaTitle: existing.dramaTitle || l.dramaTitle,
          coverUrl: existing.coverUrl || l.coverUrl,
          episodeIndex: useLocalEp && l.episodeIndex > 0 ? l.episodeIndex : existing.episodeIndex,
          episodes: existing.episodes,
          positionMs: useLocalEp ? l.positionMs : existing.positionMs,
          durationMs: useLocalEp ? l.durationMs : existing.durationMs,
          updatedAt: Math.max(existing.updatedAt || 0, l.updatedAt || 0)
        });
      }
    }
    return Array.from(mergedMap.values()).sort((a: CloudWatchEntry, b: CloudWatchEntry) => (b.updatedAt || 0) - (a.updatedAt || 0));
  }

  async loadActiveTabData(): Promise<void> {
    this.isLoadingTab = true;
    this.errorMessage = '';
    const tab = this.currentTab;
    try {
      this.historyList = await LocalStore.getInstance().getHistory();
      if (tab === 0) {
        this.favoriteList = await LocalStore.getInstance().getFavorites();
        if (this.user.isLoggedIn) {
          const cloud = await AccountService.getInstance().getCloudLibrary(false);
          const enriched: CloudWatchEntry[] = [];
          for (let i = 0; i < cloud.length; i++) {
            const c = cloud[i];
            const localEp = this.getLocalWatchEpisode(c.dramaId);
            enriched.push({
              dramaId: c.dramaId,
              dramaTitle: c.dramaTitle,
              coverUrl: c.coverUrl,
              episodeIndex: c.episodeIndex > 0 ? c.episodeIndex : localEp,
              episodes: c.episodes,
              positionMs: c.positionMs,
              durationMs: c.durationMs,
              updatedAt: c.updatedAt
            });
          }
          this.cloudFavorites = enriched;
        }
      } else if (tab === 1) {
        if (this.user.isLoggedIn) {
          const cloud = await AccountService.getInstance().getCloudLibrary(true);
          this.cloudHistory = this.mergeCloudHistoryWithLocal(cloud, this.historyList);
        }
      } else if (tab === 2 && this.user.isLoggedIn) {
        const page = await AccountService.getInstance().getLikedVideos(0, 30);
        this.likedVideos = page.items;
      } else if (tab === 3 && this.user.isLoggedIn) {
        const page = await AccountService.getInstance().getFollowingCreators(0, 30);
        this.anchorsList = page.creators;
      } else if (tab === 4 && this.user.isLoggedIn) {
        const page = await AccountService.getInstance().getSubscribeList(0, 50);
        this.subscribeList = page.items;
      }
    } catch (_) {
      this.errorMessage = '数据获取失败，请重试';
    } finally {
      this.isLoadingTab = false;
    }
  }

  private switchTab(index: number): void {
    if (this.currentTab === index) {
      return;
    }
    this.currentTab = index;
    this.loadActiveTabData();
  }

  goToLogin(): void {
    promptAction.showDialog({
      title: '账号登录提示',
      message: '登录后将使用短剧平台的接口数据同步追剧与观看记录，原有本地记录会保留，退出账号后继续使用。\n\n是否确认登录？',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '确认登录', color: AppColors.hongguoRed }
      ]
    }).then(res => {
      if (res.index === 1) {
        router.pushUrl({ url: 'pages/account/LoginPage' });
      }
    });
  }

  async logout(): Promise<void> {
    promptAction.showDialog({
      title: '退出红果账号？',
      message: '本机追剧、历史和播放进度会保留。',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '退出登录', color: AppColors.hongguoRed }
      ]
    }).then(async res => {
      if (res.index === 1) {
        await AccountService.getInstance().logout();
        this.user = AccountService.getInstance().getCurrentUser();
        this.currentTab = 0;
        this.cloudFavorites = [];
        this.cloudHistory = [];
        this.likedVideos = [];
        this.anchorsList = [];
        this.subscribeList = [];
        promptAction.showToast({ message: '已退出登录' });
        this.refreshAllData();
      }
    });
  }

  playFromHistory(dramaId: string, dramaTitle: string, coverUrl: string, episodeIndex: number): void {
    router.pushUrl({
      url: 'pages/player/PlayerPage',
      params: {
        dramaId: dramaId,
        dramaTitle: dramaTitle,
        coverUrl: coverUrl,
        episodeIndex: episodeIndex
      }
    });
  }

  async cancelSubscription(item: SubscribeDramaItem): Promise<void> {
    if (this.mutatingReserve || !item.id) return;
    promptAction.showDialog({
      title: '取消预约该短剧？',
      message: `确认取消预约《${item.title}》吗？`,
      buttons: [
        { text: '再想想', color: AppColors.textSecondary },
        { text: '取消预约', color: AppColors.hongguoRed }
      ]
    }).then(async (res) => {
      if (res.index !== 1) return;
      this.mutatingReserve = true;
      try {
        const itemId = item.itemId || item.id;
        let ok = await AccountService.getInstance().setSubscribe(
          item.id,
          item.contentType || 1002,
          item.itemType || 1,
          false,
          itemId
        );
        if (!ok && !item.isOnline && itemId !== item.id) {
          ok = await AccountService.getInstance().setSubscribe(
            item.id,
            item.contentType || 1002,
            item.itemType || 1,
            false,
            ''
          );
        }
        if (!ok) {
          promptAction.showToast({ message: '官方未能取消预约，请稍后重试' });
          return;
        }
        this.subscribeList = this.subscribeList.filter((s: SubscribeDramaItem) => s.id !== item.id && s.itemId !== item.id);
        promptAction.showToast({ message: '已取消预约' });
      } finally {
        this.mutatingReserve = false;
      }
    });
  }

  openDramaDetail(id: string, title: string, coverUrl: string, contentType: number = 0, itemType: number = 1): void {
    router.pushUrl({
      url: 'pages/detail/DramaDetailPage',
      params: {
        dramaId: id,
        dramaTitle: title,
        coverUrl: coverUrl,
        contentType: contentType,
        itemType: itemType
      }
    });
  }

  openAnchorDetail(anchor: AnchorItem): void {
    router.pushUrl({
      url: 'pages/anchor/AnchorDetailPage',
      params: {
        id: anchor.id,
        name: anchor.name,
        avatar: anchor.avatar,
        bio: anchor.bio,
        worksCount: anchor.worksCount,
        isFollowed: anchor.isFollowed,
        relativeType: anchor.relativeType
      }
    });
  }

  async removeHistory(dramaId: string): Promise<void> {
    await LocalStore.getInstance().removeHistory(dramaId);
    this.historyList = await LocalStore.getInstance().getHistory();
    promptAction.showToast({ message: '已移除观看记录' });
  }

  confirmClearAllHistory(): void {
    promptAction.showDialog({
      title: '清空观看历史？',
      message: '将移除本机保存的所有观看记录与续播进度。',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '清空', color: AppColors.hongguoRed }
      ]
    }).then((res) => {
      if (res.index === 1) {
        this.clearAllHistory();
      }
    });
  }

  async clearAllHistory(): Promise<void> {
    await LocalStore.getInstance().clearWatchHistoryOnly();
    this.historyList = [];
    this.cloudHistory = [];
    promptAction.showToast({ message: '已清空历史记录' });
  }

  async removeFavorite(dramaId: string): Promise<void> {
    await LocalStore.getInstance().toggleFavorite({
      id: dramaId,
      title: '',
      coverUrl: '',
      remarks: '',
      intro: '',
      episodeCount: 0,
      source: 'hongguo'
    });
    this.favoriteList = await LocalStore.getInstance().getFavorites();
    promptAction.showToast({ message: '已取消追剧' });
  }

  private getHeaderTopPadding(): number {
    return LayoutConfig.isWideViewport(this.effectiveLayoutMode, this.windowWidthVp) ? 14 : 38;
  }

  private getSectionLabel(): string {
    if (this.currentTab === 0) {
      return this.user.isLoggedIn ? '红果账号 · 追剧' : '本地追剧列表';
    }
    if (this.currentTab === 1) {
      return this.user.isLoggedIn ? '红果账号 · 历史记录' : '观看历史';
    }
    if (this.currentTab === 2) {
      return '红果账号 · 点赞视频';
    }
    if (this.currentTab === 3) {
      return '红果账号 · 关注主播';
    }
    return '红果账号 · 我的预约';
  }

  private getSectionCountText(): string {
    if (this.currentTab === 0) {
      const count = this.user.isLoggedIn && this.cloudFavorites.length > 0
        ? this.cloudFavorites.length
        : this.favoriteList.length;
      return count > 0 ? `共 ${count} 部` : '';
    }
    if (this.currentTab === 1) {
      const count = this.user.isLoggedIn && this.cloudHistory.length > 0
        ? this.cloudHistory.length
        : this.historyList.length;
      return count > 0 ? `${count} 条记录` : '';
    }
    if (this.currentTab === 2) {
      return this.likedVideos.length > 0 ? `${this.likedVideos.length} 个视频` : '';
    }
    if (this.currentTab === 3) {
      return this.anchorsList.length > 0 ? `${this.anchorsList.length} 位主播` : '';
    }
    return this.subscribeList.length > 0 ? `${this.subscribeList.length} 部预约` : '';
  }

  @Builder
  AccountHeader() {
    if (this.user.isLoggedIn) {
      Column() {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.user.avatarUrl) {
              Image(this.user.avatarUrl)
                .width(42)
                .height(42)
                .borderRadius(21)
                .objectFit(ImageFit.Cover)
            } else {
              Circle({ width: 42, height: 42 })
                .fill(AppColors.hongguoRedAlpha15)
              Image($r('app.media.nav_account'))
                .width(20)
                .height(20)
                .fillColor(AppColors.hongguoRed)
            }
          }
          .width(42)
          .height(42)
          .border({ width: 1.5, color: AppColors.hongguoRed })
          .borderRadius(21)

          Column({ space: 4 }) {
            Text(this.user.nickname || '红果剧友')
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Row({ space: 5 }) {
              Circle({ width: 5, height: 5 })
                .fill(AppColors.success)
              Text('红果账号已同步')
                .fontSize(10.5)
                .fontColor(AppColors.hongguoRed)
                .fontWeight(FontWeight.Medium)
            }
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .backgroundColor(AppColors.hongguoRedAlpha10)
            .borderRadius(6)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('退出登录')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
            .backgroundColor(AppColors.bgElevated)
            .border({ width: 0.8, color: AppColors.divider })
            .height(32)
            .borderRadius(16)
            .padding({ left: 12, right: 12 })
            .onClick(() => {
              this.logout();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 10, bottom: 10 })
        .backgroundColor(AppColors.bgCard)
        .borderRadius(14)
        .border({ width: 0.8, color: AppColors.divider })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.getHeaderTopPadding(), bottom: 10 })
    } else {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          Text('我的')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)

          Text(`追剧 ${this.favoriteList.length} · 历史 ${this.historyList.length}`)
            .fontSize(11)
            .fontColor(AppColors.textSecondary)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(AppColors.bgCard)
            .borderRadius(10)
            .border({ width: 0.8, color: AppColors.divider })

          Blank()

          Button({ type: ButtonType.Capsule }) {
            Row({ space: 5 }) {
              Image($r('app.media.nav_account'))
                .width(14)
                .height(14)
                .fillColor(AppColors.white)
              Text('登录')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.white)
            }
            .padding({ left: 14, right: 14 })
          }
          .backgroundColor(AppColors.hongguoRed)
          .height(34)
          .onClick(() => {
            this.goToLogin();
          })
        }
        .width('100%')

        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            Circle({ width: 40, height: 40 })
              .fill(AppColors.hongguoRedAlpha10)
              .stroke(AppColors.hongguoRedAlpha20)
              .strokeWidth(0.8)
            Image($r('app.media.nav_account'))
              .width(20)
              .height(20)
              .fillColor(AppColors.hongguoRed)
          }
          .width(40)
          .height(40)

          Column({ space: 3 }) {
            Text('点击登录红果账号')
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.textPrimary)
            Text('同步多端追剧清单、观看进度、点赞与预约')
              .fontSize(11.5)
              .fontColor(AppColors.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Image($r('app.media.ic_arrow_forward'))
            .width(16)
            .height(16)
            .fillColor(AppColors.textSecondary)
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 11, bottom: 11 })
        .backgroundColor(AppColors.bgCard)
        .borderRadius(14)
        .border({ width: 0.8, color: AppColors.divider })
        .onClick(() => {
          this.goToLogin();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.getHeaderTopPadding(), bottom: 10 })
    }
  }

  @Builder
  SegmentTabButton(tab: TabDef, expand: boolean) {
    Button({ type: ButtonType.Capsule }) {
      Text(tab.label)
        .fontSize(this.currentTab === tab.index ? 13 : 12.5)
        .fontWeight(this.currentTab === tab.index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.currentTab === tab.index ? AppColors.hongguoRed : AppColors.textSecondary)
        .maxLines(1)
    }
    .layoutWeight(expand ? 1 : 0)
    .height(32)
    .padding(expand ? { left: 8, right: 8 } : { left: 14, right: 14 })
    .backgroundColor(this.currentTab === tab.index ? AppColors.hongguoRedAlpha15 : AppColors.transparent)
    .border({
      width: 0.8,
      color: this.currentTab === tab.index ? AppColors.hongguoRedAlpha20 : AppColors.transparent
    })
    .onClick(() => {
      this.switchTab(tab.index);
    })
  }

  @Builder
  AccountToolbar(showTabs: boolean) {
    Row({ space: 8 }) {
      if (showTabs) {
        if (this.getTabDefs().length <= 2) {
          Row({ space: 4 }) {
            ForEach(this.getTabDefs(), (tab: TabDef) => {
              this.SegmentTabButton(tab, true)
            }, (tab: TabDef) => `${tab.index}_${this.currentTab === tab.index ? '1' : '0'}`)
          }
          .layoutWeight(1)
          .height(38)
          .padding(3)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(19)
          .border({ width: 0.8, color: AppColors.divider })
        } else {
          Scroll() {
            Row({ space: 4 }) {
              ForEach(this.getTabDefs(), (tab: TabDef) => {
                this.SegmentTabButton(tab, false)
              }, (tab: TabDef) => `${tab.index}_${this.currentTab === tab.index ? '1' : '0'}`)
            }
            .padding(3)
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
          .height(38)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(19)
          .border({ width: 0.8, color: AppColors.divider })
        }
      } else {
        Text(this.getSectionLabel())
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)

        if (this.getSectionCountText()) {
          Text(this.getSectionCountText())
            .fontSize(11.5)
            .fontColor(AppColors.textSecondary)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(AppColors.bgCard)
            .borderRadius(10)
            .border({ width: 0.8, color: AppColors.divider })
        }

        Blank()
      }

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(16)
          .fontColor([AppColors.textPrimary])
      }
      .width(36)
      .height(36)
      .backgroundColor(AppColors.bgCard)
      .border({ width: 0.8, color: AppColors.divider })
      .onClick(() => {
        this.refreshAllData();
      })

      if (this.currentTab === 1 && (this.cloudHistory.length > 0 || this.historyList.length > 0)) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 4 }) {
            Image($r('app.media.ic_delete'))
              .width(14)
              .height(14)
              .fillColor(AppColors.textSecondary)
            Text('清空')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
          }
          .padding({ left: 10, right: 11 })
        }
        .height(36)
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .onClick(() => {
          this.confirmClearAllHistory();
        })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 2, bottom: 8 })
  }

  @Builder
  WideTabSidebar() {
    Column({ space: 4 }) {
      ForEach(this.getTabDefs(), (tab: TabDef) => {
        Row({ space: 8 }) {
          Column()
            .width(3)
            .height(16)
            .borderRadius(1.5)
            .backgroundColor(this.currentTab === tab.index ? AppColors.hongguoRed : AppColors.transparent)

          Text(tab.label)
            .fontSize(13.5)
            .fontWeight(this.currentTab === tab.index ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.currentTab === tab.index ? AppColors.hongguoRed : AppColors.textSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .height(40)
        .padding({ left: 10, right: 10 })
        .borderRadius(10)
        .backgroundColor(this.currentTab === tab.index ? AppColors.hongguoRedAlpha15 : AppColors.transparent)
        .border({
          width: 0.8,
          color: this.currentTab === tab.index ? AppColors.hongguoRedAlpha20 : AppColors.transparent
        })
        .onClick(() => {
          this.switchTab(tab.index);
        })
      }, (tab: TabDef) => `${tab.index}_${this.currentTab === tab.index ? '1' : '0'}`)
    }
    .width(156)
    .height('100%')
    .padding({ left: 12, right: 8, top: 4 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  PosterThumb(coverUrl: string, badgeText: string, badgeBg: string) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Image(coverUrl)
        .width('100%')
        .height('100%')
        .borderRadius(AppDimensions.radiusMd)
        .objectFit(ImageFit.Cover)
        .backgroundColor(AppColors.bgCardHover)

      if (badgeText) {
        Text(badgeText)
          .fontSize(10)
          .fontColor(AppColors.white)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(badgeBg)
          .borderRadius({ topLeft: 6, bottomRight: AppDimensions.radiusMd })
          .maxLines(1)
      }
    }
    .width('100%')
    .aspectRatio(0.72)
  }

  @Builder
  EmptyStateView(iconRes: Resource, title: string, subtitle: string) {
    Column({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle({ width: 68, height: 68 })
          .fill(AppColors.hongguoRedAlpha10)
          .stroke(AppColors.hongguoRedAlpha20)
          .strokeWidth(0.8)
        Image(iconRes)
          .width(30)
          .height(30)
          .fillColor(AppColors.hongguoRed)
      }
      .width(68)
      .height(68)

      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColors.textPrimary)

      Text(subtitle)
        .fontSize(12)
        .fontColor(AppColors.textSecondary)
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })

      Button('刷新试试')
        .fontSize(12)
        .fontColor(AppColors.textPrimary)
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .height(32)
        .borderRadius(16)
        .padding({ left: 16, right: 16 })
        .margin({ top: 4 })
        .onClick(() => {
          this.refreshAllData();
        })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  AccountContentArea() {
    Column() {
      if (!LayoutConfig.isWideViewport(this.effectiveLayoutMode, this.windowWidthVp)) {
        Row({ space: 8 }) {
          Text(this.getSectionLabel())
            .fontSize(12.5)
            .fontColor(AppColors.textSecondary)
            .fontWeight(FontWeight.Medium)

          if (this.getSectionCountText()) {
            Text(this.getSectionCountText())
              .fontSize(11)
              .fontColor(AppColors.textSecondary)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .backgroundColor(AppColors.bgCard)
              .borderRadius(8)
              .border({ width: 0.8, color: AppColors.divider })
          }

          Blank()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 0, bottom: 8 })
      }

      if (this.isLoadingTab) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(36)
            .height(36)
            .color(AppColors.hongguoRed)
          Text('正在读取账号数据...')
            .fontSize(13)
            .fontColor(AppColors.textSecondary)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.errorMessage) {
        Column({ space: 12 }) {
          Text(this.errorMessage)
            .fontSize(13.5)
            .fontColor(AppColors.textSecondary)
          Button('重新加载')
            .fontSize(12.5)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.hongguoRed)
            .height(34)
            .borderRadius(17)
            .padding({ left: 18, right: 18 })
            .onClick(() => {
              this.loadActiveTabData();
            })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.currentTab === 0) {
        if (this.user.isLoggedIn && this.cloudFavorites.length > 0) {
          Grid() {
            ForEach(this.cloudFavorites, (entry: CloudWatchEntry) => {
              GridItem() {
                Column() {
                  this.PosterThumb(
                    entry.coverUrl,
                    entry.episodes > 0 ? `全${entry.episodes}集` : '',
                    AppColors.maskDark65
                  )

                  Text(entry.dramaTitle)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6, bottom: 2 })
                    .width('100%')

                  Text(entry.episodeIndex > 0 ? `看到第 ${entry.episodeIndex} 集` : '账号追剧')
                    .fontSize(11)
                    .fontColor(AppColors.hongguoRed)
                    .width('100%')
                }
                .width('100%')
                .onClick(() => {
                  this.openDramaDetail(entry.dramaId, entry.dramaTitle, entry.coverUrl);
                })
              }
            }, (entry: CloudWatchEntry) => `${entry.dramaId}_${entry.episodeIndex}`)
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(12)
          .rowsGap(14)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        } else if (this.favoriteList.length > 0) {
          Grid() {
            ForEach(this.favoriteList, (drama: DramaItem) => {
              GridItem() {
                Column() {
                  this.PosterThumb(
                    drama.coverUrl,
                    drama.remarks || '',
                    AppColors.maskDark65
                  )

                  Text(drama.title)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6, bottom: 2 })
                    .width('100%')

                  Row() {
                    Text(this.getLocalWatchEpisode(drama.id) > 0 ? `看到第 ${this.getLocalWatchEpisode(drama.id)} 集` : '已收藏')
                      .fontSize(11)
                      .fontColor(this.getLocalWatchEpisode(drama.id) > 0 ? AppColors.hongguoRed : AppColors.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)

                    Text('取消')
                      .fontSize(10.5)
                      .fontColor(AppColors.textSecondary)
                      .padding({ left: 6, right: 4, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(AppColors.bgCard)
                      .onClick(() => {
                        this.removeFavorite(drama.id);
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .onClick(() => {
                  this.openDramaDetail(drama.id, drama.title, drama.coverUrl, drama.contentType || 0, drama.itemType || 1);
                })
              }
            }, (drama: DramaItem) => `${drama.id}_${this.getLocalWatchEpisode(drama.id)}`)
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(12)
          .rowsGap(14)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        } else {
          this.EmptyStateView(
            $r('app.media.ic_movie_filter'),
            '暂无追剧记录',
            '快去发现精彩短剧，在详情页点击「追剧」即可收藏'
          )
        }
      } else if (this.currentTab === 1) {
        if (this.user.isLoggedIn && this.cloudHistory.length > 0) {
          Grid() {
            ForEach(this.cloudHistory, (entry: CloudWatchEntry) => {
              GridItem() {
                Column() {
                  this.PosterThumb(
                    entry.coverUrl,
                    `第 ${entry.episodeIndex > 0 ? entry.episodeIndex : 1} 集`,
                    AppColors.hongguoRed
                  )

                  Text(entry.dramaTitle)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6, bottom: 2 })
                    .width('100%')

                  Text('继续观看')
                    .fontSize(11)
                    .fontColor(AppColors.hongguoRed)
                    .width('100%')
                }
                .width('100%')
                .onClick(() => {
                  this.playFromHistory(entry.dramaId, entry.dramaTitle, entry.coverUrl, entry.episodeIndex);
                })
              }
            }, (entry: CloudWatchEntry) => `${entry.dramaId}_${entry.episodeIndex}_${entry.updatedAt || 0}`)
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(12)
          .rowsGap(14)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        } else if (this.historyList.length > 0) {
          Grid() {
            ForEach(this.historyList, (item: WatchHistoryItem) => {
              GridItem() {
                Column() {
                  this.PosterThumb(
                    item.coverUrl,
                    `第 ${item.episodeIndex > 0 ? item.episodeIndex : 1} 集`,
                    AppColors.hongguoRed
                  )

                  Text(item.dramaTitle)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6, bottom: 2 })
                    .width('100%')

                  Row() {
                    Text('继续观看')
                      .fontSize(11)
                      .fontColor(AppColors.hongguoRed)
                      .layoutWeight(1)

                    Text('移除')
                      .fontSize(10.5)
                      .fontColor(AppColors.textSecondary)
                      .padding({ left: 6, right: 4, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(AppColors.bgCard)
                      .onClick(() => {
                        this.removeHistory(item.dramaId);
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .onClick(() => {
                  this.playFromHistory(item.dramaId, item.dramaTitle, item.coverUrl, item.episodeIndex);
                })
              }
            }, (item: WatchHistoryItem) => `${item.dramaId}_${item.episodeIndex}_${item.updatedAt}`)
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(12)
          .rowsGap(14)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        } else {
          this.EmptyStateView(
            $r('app.media.ic_history'),
            '暂无观看历史',
            '您看过的剧集与上次播放进度会自动记录在这里'
          )
        }
      } else if (this.currentTab === 2) {
        if (this.likedVideos.length === 0) {
          this.EmptyStateView(
            $r('app.media.ic_favorite_border'),
            '暂无点赞的视频',
            '在播放器中点击喜欢，点赞过的视频会汇总展示在这里'
          )
        } else {
          Grid() {
            ForEach(this.likedVideos, (row: LikedVideoItem) => {
              GridItem() {
                Column() {
                  this.PosterThumb(
                    row.cover,
                    row.kind === 'series' ? '合集' : (row.episode ? `第${row.episode}集` : '单集'),
                    AppColors.hongguoRed
                  )

                  Text(row.title)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6, bottom: 2 })
                    .width('100%')

                  Text(
                    row.kind === 'series'
                      ? '已点赞合集'
                      : (row.episode ? `已点赞 · 第 ${row.episode} 集` : '已点赞视频')
                  )
                    .fontSize(11)
                    .fontColor(AppColors.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .width('100%')
                .onClick(() => {
                  const targetId = row.seriesId || row.id;
                  this.openDramaDetail(targetId, row.title, row.cover);
                })
              }
            }, (row: LikedVideoItem) => `${row.id}_${row.episode || 0}`)
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(12)
          .rowsGap(14)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        }
      } else if (this.currentTab === 3) {
        if (this.anchorsList.length === 0) {
          this.EmptyStateView(
            $r('app.media.nav_account'),
            '暂无关注的主播',
            '关注心仪的主播后，最新更新的短剧会同步展示在这里'
          )
        } else {
          List({ space: 10 }) {
            ForEach(this.anchorsList, (anchor: AnchorItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (anchor.avatar) {
                      Image(anchor.avatar)
                        .width(44)
                        .height(44)
                        .borderRadius(22)
                        .objectFit(ImageFit.Cover)
                    } else {
                      Circle({ width: 44, height: 44 })
                        .fill(AppColors.hongguoRedAlpha10)
                      Image($r('app.media.nav_account'))
                        .width(20)
                        .height(20)
                        .fillColor(AppColors.hongguoRed)
                    }
                  }
                  .width(44)
                  .height(44)

                  Column({ space: 3 }) {
                    Text(anchor.name)
                      .fontSize(14.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(AppColors.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    if (anchor.bio) {
                      Text(anchor.bio)
                        .fontSize(11.5)
                        .fontColor(AppColors.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    } else if (anchor.worksCount && anchor.worksCount > 0) {
                      Text(`作品 ${anchor.worksCount} 部`)
                        .fontSize(11)
                        .fontColor(AppColors.hongguoRed)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Image($r('app.media.ic_arrow_forward'))
                    .width(16)
                    .height(16)
                    .fillColor(AppColors.textSecondary)
                }
                .width('100%')
                .padding({ left: 14, right: 12, top: 12, bottom: 12 })
                .backgroundColor(AppColors.bgCard)
                .borderRadius(12)
                .border({ width: 0.8, color: AppColors.divider })
                .onClick(() => {
                  this.openAnchorDetail(anchor);
                })
              }
            }, (anchor: AnchorItem) => anchor.id)
          }
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        }
      } else if (this.currentTab === 4) {
        if (this.subscribeList.length === 0) {
          this.EmptyStateView(
            $r('app.media.ic_rankings'),
            '暂无预约短剧',
            '在新剧预约详情页点击「立即预约」，开播后将同步到这里'
          )
        } else {
          List({ space: 10 }) {
            ForEach(this.subscribeList, (item: SubscribeDramaItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  Image(item.coverUrl)
                    .width(64)
                    .height(86)
                    .borderRadius(AppDimensions.radiusMd)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(AppColors.bgCardHover)

                  Column({ space: 5 }) {
                    Row({ space: 6 }) {
                      Text(item.isOnline ? '已上线' : '待上线')
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(AppColors.white)
                        .backgroundColor(item.isOnline ? AppColors.success : AppColors.hongguoRed)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(4)

                      Text(item.title)
                        .fontSize(14.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(AppColors.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                    }
                    .width('100%')

                    if (item.onlineDate || item.heat) {
                      Text(item.onlineDate ? `${item.onlineDate}${item.heat ? ` · ${item.heat}` : ''}` : item.heat)
                        .fontSize(11.5)
                        .fontColor(AppColors.hongguoGold)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }

                    if (item.intro) {
                      Text(item.intro)
                        .fontSize(11.5)
                        .fontColor(AppColors.textSecondary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Button('取消预约')
                    .fontSize(11.5)
                    .fontColor(AppColors.textSecondary)
                    .backgroundColor(AppColors.bgElevated)
                    .border({ width: 0.8, color: AppColors.divider })
                    .height(30)
                    .padding({ left: 10, right: 10 })
                    .borderRadius(15)
                    .enabled(!this.mutatingReserve)
                    .onClick(() => {
                      this.cancelSubscription(item);
                    })
                }
                .width('100%')
                .padding(12)
                .backgroundColor(AppColors.bgCard)
                .borderRadius(12)
                .border({ width: 0.8, color: AppColors.divider })
                .onClick(() => {
                  this.openDramaDetail(item.id, item.title, item.coverUrl, item.contentType || 1002, item.itemType || 1);
                })
              }
            }, (item: SubscribeDramaItem) => `${item.id}_${item.itemId || ''}`)
          }
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
        }
      }
    }
    .layoutWeight(1)
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      this.AccountHeader()

      if (LayoutConfig.isWideViewport(this.effectiveLayoutMode, this.windowWidthVp)) {
        this.AccountToolbar(false)
        Row() {
          this.WideTabSidebar()
          Column()
            .width(0.8)
            .height('100%')
            .backgroundColor(AppColors.divider)
          this.AccountContentArea()
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        this.AccountToolbar(true)
        this.AccountContentArea()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
