import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import hilog from '@ohos.hilog';
import common from '@ohos.app.ability.common';
import { AppColors } from '../../common/AppColors';
import { DramaItem } from '../../models/Drama';
import { CategoryItem } from '../../models/Category';
import { CoreEngine } from '../../core/engine/CoreEngine';
import { LocalStore } from '../../core/store/LocalStore';
import { AppUpdateService } from '../../core/update/AppUpdateService';
import { HomeAppBarView } from './components/HomeAppBarView';
import { HomeSearchBarView } from './components/HomeSearchBarView';
import { HomeDramaCardView } from './components/HomeDramaCardView';
import { TanghuluLoadingView } from '../../components/TanghuluLoadingView';
import { LayoutConfig } from '../../core/ui/LayoutConfig';

const TAG = 'HomePage';
const DOMAIN = 0x0000;

@Entry
@Component
export struct HomePage {
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State categories: CategoryItem[] = [];
  @State selectedCategoryIndex: number = 0;
  @State dramas: DramaItem[] = [];
  @State isLoading: boolean = true;
  @State loadError: string = '';

  @State page: number = 1;
  @State isLoadingMore: boolean = false;
  @State hasMore: boolean = true;

  @State isSearchVisible: boolean = false;
  @State searchQuery: string = '';
  @State searchActiveKeyword: string = '';
  @State recentSearches: string[] = [];
  @State gridHeightVp: number = 0;
  private gridScroller: Scroller = new Scroller();
  private autoFillCount: number = 0;

  aboutToAppear(): void {
    this.initData();
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      AppUpdateService.getInstance().checkSilentOnStartup(ctx);
    } catch (_) {}
  }

  async initData(): Promise<void> {
    this.isLoading = true;
    this.loadError = '';
    this.recentSearches = await LocalStore.getInstance().getRecentSearches();
    try {
      this.categories = await CoreEngine.getInstance().getCategories();
    } catch (_) {}

    if (this.categories.length === 0) {
      this.categories = [
        { typeId: 'app:discover:all', typeName: '全部', isSelected: true },
        { typeId: 'app:discover:playlet', typeName: '真人剧', isSelected: false },
        { typeId: 'app:discover:motion_comic', typeName: '漫剧', isSelected: false },
        { typeId: 'app:discover:ai_playlet', typeName: 'AI剧', isSelected: false },
        { typeId: 'app:discover:subscribe', typeName: '新剧预约', isSelected: false }
      ];
    }
    await this.loadDramas(1, false);
  }

  private getLatestDiagnosticHint(): string {
    const logs = CoreEngine.getInstance().getNetworkDiagnostics();
    if (logs.length > 0) {
      const last = logs[logs.length - 1];
      if (!last.ok) {
        if (last.status > 0) {
          return `数据源请求异常（HTTP ${last.status}），请稍后重试或检查站源诊断`;
        }
        if (last.error) {
          return `网络连接异常：${last.error}`;
        }
      }
    }
    return '未能获取到短剧数据，请检查网络连接或数据源状态后重试';
  }

  async loadDramas(page: number = 1, isMore: boolean = false): Promise<void> {
    if (isMore) {
      if (this.isLoadingMore || !this.hasMore || this.isLoading) return;
      this.isLoadingMore = true;
    } else {
      this.isLoading = true;
      this.loadError = '';
      this.page = 1;
      this.hasMore = true;
      this.searchActiveKeyword = '';
    }

    try {
      const cat = this.categories[this.selectedCategoryIndex];
      const tid = cat ? cat.typeId : 'app:discover:all';
      hilog.info(DOMAIN, TAG, 'loadDramas: tid=%{public}s, page=%{public}d, isMore=%{public}s', tid, page, String(isMore));
      const results = await CoreEngine.getInstance().loadCategoryDramas(tid, page);

      if (isMore) {
        if (results && results.length > 0) {
          const existingIds = new Set(this.dramas.map((d: DramaItem) => d.id));
          const newItems = results.filter((d: DramaItem) => !existingIds.has(d.id));
          if (newItems.length > 0) {
            this.dramas.push(...newItems);
            this.page = page;
            this.hasMore = true;
          } else {
            this.hasMore = false;
          }
        } else {
          this.hasMore = false;
        }
      } else {
        this.dramas = results || [];
        this.page = 1;
        this.hasMore = results !== null && results.length > 0;
        if (this.dramas.length === 0) {
          this.loadError = this.getLatestDiagnosticHint();
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'loadDramas error: %{public}s', JSON.stringify(e));
      if (!isMore) {
        this.dramas = [];
        this.loadError = this.getLatestDiagnosticHint();
      }
      this.hasMore = false;
    } finally {
      this.isLoading = false;
      this.isLoadingMore = false;
      this.scheduleAutoFillIfNeeded(!isMore);
    }
  }

  private getTargetFillCount(): number {
    const cols = LayoutConfig.getHomeColumns(this.effectiveLayoutMode, this.windowWidthVp);
    const viewH = this.gridHeightVp > 0 ? this.gridHeightVp : 760;
    const estRowH = 210;
    const visibleRows = Math.max(2, Math.ceil(viewH / estRowH));
    return cols * (visibleRows + 1);
  }

  private scheduleAutoFillIfNeeded(resetCounter: boolean = false): void {
    if (resetCounter) {
      this.autoFillCount = 0;
    }
    if (!this.hasMore || this.isLoading || this.isLoadingMore) {
      return;
    }
    if (this.autoFillCount >= 4) {
      return;
    }
    const minItems = this.getTargetFillCount();
    if (this.dramas.length > 0 && this.dramas.length < minItems) {
      this.autoFillCount++;
      this.loadMore();
    }
  }

  async loadMore(): Promise<void> {
    if (this.isLoading || this.isLoadingMore || !this.hasMore) return;
    if (this.searchActiveKeyword) {
      await this.performSearch(this.searchActiveKeyword, this.page + 1, true);
    } else {
      await this.loadDramas(this.page + 1, true);
    }
  }

  async performSearch(query: string, page: number = 1, isMore: boolean = false): Promise<void> {
    const trimmed = query.trim();
    if (!trimmed) {
      this.searchActiveKeyword = '';
      this.loadDramas(1, false);
      return;
    }

    if (isMore) {
      if (this.isLoadingMore || !this.hasMore || this.isLoading) return;
      this.isLoadingMore = true;
    } else {
      this.isLoading = true;
      this.loadError = '';
      this.page = 1;
      this.hasMore = true;
      this.searchActiveKeyword = trimmed;
      await LocalStore.getInstance().saveRecentSearch(trimmed);
      this.recentSearches = await LocalStore.getInstance().getRecentSearches();
    }

    try {
      const results = await CoreEngine.getInstance().searchDramas(trimmed, page);
      if (isMore) {
        if (results && results.length > 0) {
          const existingIds = new Set(this.dramas.map((d: DramaItem) => d.id));
          const newItems = results.filter((d: DramaItem) => !existingIds.has(d.id));
          if (newItems.length > 0) {
            this.dramas.push(...newItems);
            this.page = page;
            this.hasMore = true;
          } else {
            this.hasMore = false;
          }
        } else {
          this.hasMore = false;
        }
      } else {
        this.dramas = results || [];
        this.page = 1;
        this.hasMore = results !== null && results.length > 0;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'search error: %{public}s', JSON.stringify(e));
      if (!isMore) {
        this.dramas = [];
      }
      this.hasMore = false;
    } finally {
      this.isLoading = false;
      this.isLoadingMore = false;
      this.scheduleAutoFillIfNeeded(!isMore);
    }
  }

  async clearRecentSearches(): Promise<void> {
    await LocalStore.getInstance().clearRecentSearches();
    this.recentSearches = [];
    promptAction.showToast({ message: '已清空最近搜索' });
  }

  openDramaDetail(drama: DramaItem): void {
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

  private getLoadingMessage(): string {
    if (this.searchActiveKeyword) {
      return '正在搜索相关短剧...';
    }
    const cat = this.categories[this.selectedCategoryIndex];
    if (cat && cat.typeName && this.selectedCategoryIndex > 0) {
      return `正在加载「${cat.typeName}」短剧...`;
    }
    return '正在加载精选短剧...';
  }

  private getLoadingHint(): string {
    if (this.categories.length === 0) {
      return '正在连接短剧数据源，请稍候片刻';
    }
    return '数据加载中，请稍候片刻';
  }

  build() {
    Column() {
      HomeAppBarView({
        isSearchVisible: this.isSearchVisible,
        onToggleSearch: () => {
          this.isSearchVisible = !this.isSearchVisible;
          if (!this.isSearchVisible && this.searchActiveKeyword) {
            this.searchQuery = '';
            this.searchActiveKeyword = '';
            this.page = 1;
            this.hasMore = true;
            this.loadDramas(1, false);
          }
        }
      })

      if (this.isSearchVisible) {
        HomeSearchBarView({
          searchQuery: this.searchQuery,
          recentSearches: this.recentSearches,
          onSearchChange: (val: string) => {
            this.searchQuery = val;
          },
          onSearchSubmit: (val: string) => {
            this.performSearch(val);
          },
          onClearQuery: () => {
            this.searchQuery = '';
          },
          onClearRecent: () => {
            this.clearRecentSearches();
          }
        })
      }

      if (this.searchActiveKeyword) {
        Row() {
          Text(`搜索结果：“${this.searchActiveKeyword}”`)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)

          Blank()

          Button('清除搜索')
            .fontSize(12)
            .fontColor(AppColors.hongguoRed)
            .backgroundColor(AppColors.transparent)
            .onClick(() => {
              this.searchQuery = '';
              this.searchActiveKeyword = '';
              this.dramas = [];
              this.page = 1;
              this.hasMore = true;
              this.loadDramas(1, false);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 6 })
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.categories, (item: CategoryItem, index: number) => {
              Button(item.typeName)
                .fontSize(13)
                .fontWeight(this.selectedCategoryIndex === index ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.selectedCategoryIndex === index ? AppColors.white : AppColors.textSecondary)
                .backgroundColor(this.selectedCategoryIndex === index ? AppColors.hongguoRed : AppColors.bgCard)
                .height(32)
                .padding({ left: 14, right: 14 })
                .borderRadius(16)
                .onClick(() => {
                  if (this.selectedCategoryIndex === index) return;
                  this.selectedCategoryIndex = index;
                  this.dramas = [];
                  this.page = 1;
                  this.hasMore = true;
                  this.loadDramas(1, false);
                })
            })
          }
          .justifyContent(FlexAlign.Start)
          .padding({ left: 16, right: 16, top: 4, bottom: 8 })
        }
        .align(Alignment.Start)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      if (this.isLoading && this.dramas.length === 0) {
        Column() {
          TanghuluLoadingView({
            label: this.getLoadingMessage(),
            hint: this.getLoadingHint()
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.dramas.length === 0) {
        Column({ space: 12 }) {
          Image(this.searchActiveKeyword ? $r('app.media.ic_search') : $r('app.media.ic_movie_filter'))
            .width(44)
            .height(44)
            .fillColor(AppColors.hongguoRed)

          Text(this.searchActiveKeyword ? '没有找到匹配的短剧' : '暂时无法加载')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)

          Text(this.searchActiveKeyword
            ? '可以换个搜索词，或清除搜索后重试'
            : (this.loadError || '未能获取到短剧数据，请检查网络连接或数据源状态后重试'))
            .fontSize(13)
            .fontColor(AppColors.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 28, right: 28 })

          Row({ space: 12 }) {
            Button('重新加载')
              .fontSize(13)
              .fontColor(AppColors.white)
              .backgroundColor(AppColors.hongguoRed)
              .borderRadius(18)
              .height(36)
              .padding({ left: 22, right: 22 })
              .onClick(() => {
                if (this.searchActiveKeyword) {
                  this.performSearch(this.searchActiveKeyword, 1, false);
                } else {
                  this.initData();
                }
              })

            if (!this.searchActiveKeyword) {
              Button('站源诊断')
                .fontSize(13)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgCard)
                .borderRadius(18)
                .height(36)
                .padding({ left: 18, right: 18 })
                .onClick(() => {
                  router.pushUrl({ url: 'pages/settings/SourceDiagnosticsPage' });
                })
            }
          }
          .margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Grid(this.gridScroller) {
          ForEach(this.dramas, (item: DramaItem) => {
            GridItem() {
              HomeDramaCardView({
                drama: item,
                onDramaClick: (d: DramaItem) => {
                  this.openDramaDetail(d);
                }
              })
            }
            .width('100%')
          }, (item: DramaItem) => item.id)

          if (this.isLoadingMore) {
            GridItem() {
              Row({ space: 8 }) {
                LoadingProgress()
                  .width(22)
                  .height(22)
                  .color(AppColors.hongguoRed)
                Text('正在加载更多短剧...')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 14, bottom: 20 })
            }
            .columnStart(0)
            .columnEnd(Math.max(1, LayoutConfig.getHomeColumns(this.effectiveLayoutMode, this.windowWidthVp) - 1))
          } else if (!this.hasMore && this.dramas.length > 0) {
            GridItem() {
              Row() {
                Text('已经到底啦')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 14, bottom: 20 })
            }
            .columnStart(0)
            .columnEnd(Math.max(1, LayoutConfig.getHomeColumns(this.effectiveLayoutMode, this.windowWidthVp) - 1))
          }
        }
        .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getHomeColumns(this.effectiveLayoutMode, this.windowWidthVp)))
        .columnsGap(this.windowWidthVp < 600 ? 10 : 14)
        .rowsGap(16)
        .padding({ left: 16, right: 16, top: 6, bottom: 16 })
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
        .width('100%')
        .onAreaChange((_oldVal: Area, newVal: Area) => {
          const h = Number(newVal.height || 0);
          if (h > 0 && Math.abs(h - this.gridHeightVp) > 8) {
            this.gridHeightVp = h;
            this.scheduleAutoFillIfNeeded(false);
          }
        })
        .onScrollIndex((_first: number, last: number) => {
          const cols = LayoutConfig.getHomeColumns(this.effectiveLayoutMode, this.windowWidthVp);
          if (this.hasMore && !this.isLoadingMore && this.dramas.length > 0 && last >= this.dramas.length - cols) {
            this.loadMore();
          }
        })
        .onReachEnd(() => {
          this.loadMore();
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
