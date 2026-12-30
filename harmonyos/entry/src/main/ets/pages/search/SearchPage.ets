import router from '@ohos.router';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { DramaItem, getDramaContentTypeLabel } from '../../models/Drama';
import { CoreEngine } from '../../core/engine/CoreEngine';
import { LocalStore } from '../../core/store/LocalStore';
import { LayoutConfig } from '../../core/ui/LayoutConfig';

@Entry
@Component
export struct SearchPage {
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State searchText: string = '';
  @State searchResults: DramaItem[] = [];
  @State suggestions: string[] = [];
  @State recentSearches: string[] = [];
  @State isLoading: boolean = false;
  @State isLoadingMore: boolean = false;
  @State hasMore: boolean = true;
  @State currentPage: number = 1;
  @State hasSearched: boolean = false;

  private suggestTimer: number = -1;
  private hotKeywords: string[] = [
    '战神归来', '豪门千金', '重生逆袭', '顶级神医',
    '龙王赘婿', '闪婚娇妻', '奶爸无敌', '权倾天下'
  ];

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, Object>;
    if (params && params['keyword']) {
      this.searchText = params['keyword'] as string;
      this.doSearch(this.searchText);
    }
    this.loadRecentSearches();
    this.fetchSuggestions('');
  }

  aboutToDisappear(): void {
    if (this.suggestTimer !== -1) {
      clearTimeout(this.suggestTimer);
      this.suggestTimer = -1;
    }
  }

  async loadRecentSearches(): Promise<void> {
    this.recentSearches = await LocalStore.getInstance().getRecentSearches();
  }

  scheduleSuggestions(text: string): void {
    if (this.suggestTimer !== -1) {
      clearTimeout(this.suggestTimer);
    }
    this.suggestTimer = setTimeout(() => {
      this.fetchSuggestions(text);
    }, 280);
  }

  async fetchSuggestions(text: string): Promise<void> {
    try {
      const items = await CoreEngine.getInstance().getSearchSuggestions(text.trim());
      if (items.length > 0) {
        this.suggestions = items;
      } else if (!text.trim()) {
        this.suggestions = this.hotKeywords;
      } else {
        this.suggestions = [];
      }
    } catch (_) {
      if (!text.trim()) {
        this.suggestions = this.hotKeywords;
      }
    }
  }

  async doSearch(keyword: string, page: number = 1, append: boolean = false): Promise<void> {
    const query = keyword.trim();
    if (!query) return;

    if (append) {
      if (this.isLoadingMore || !this.hasMore || this.isLoading) return;
      this.isLoadingMore = true;
    } else {
      this.searchText = query;
      this.isLoading = true;
      this.hasSearched = true;
      this.currentPage = 1;
      this.hasMore = true;
      this.suggestions = [];
      await LocalStore.getInstance().saveRecentSearch(query);
      this.recentSearches = await LocalStore.getInstance().getRecentSearches();
    }

    try {
      const res = await CoreEngine.getInstance().searchDramas(query, page);
      if (append) {
        const seen = new Set(this.searchResults.map((d: DramaItem) => d.id));
        const nextItems = res.filter((d: DramaItem) => !seen.has(d.id));
        if (nextItems.length > 0) {
          this.searchResults.push(...nextItems);
          this.currentPage = page;
          this.hasMore = true;
        } else {
          this.hasMore = false;
        }
      } else {
        this.searchResults = res;
        this.hasMore = res.length > 0;
      }
    } finally {
      this.isLoading = false;
      this.isLoadingMore = false;
    }
  }

  async clearRecent(): Promise<void> {
    await LocalStore.getInstance().clearRecentSearches();
    this.recentSearches = [];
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

  build() {
    Column() {
      Row({ space: 10 }) {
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

        Row() {
          TextInput({ text: this.searchText, placeholder: '搜索短剧名称或主角...' })
            .placeholderColor(AppColors.textMuted)
            .fontSize(14)
            .fontColor(AppColors.textPrimary)
            .backgroundColor(AppColors.bgCard)
            .height(38)
            .layoutWeight(1)
            .onChange((value: string) => {
              this.searchText = value;
              if (!value) {
                this.hasSearched = false;
                this.searchResults = [];
              }
              if (!this.hasSearched || value.trim().length > 0) {
                this.scheduleSuggestions(value);
              }
            })
            .onSubmit(() => {
              this.doSearch(this.searchText);
            })

          if (this.searchText.length > 0) {
            Button('✕')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .backgroundColor(AppColors.transparent)
              .width(28)
              .height(28)
              .onClick(() => {
                this.searchText = '';
                this.hasSearched = false;
                this.searchResults = [];
                this.fetchSuggestions('');
              })
          }
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 6 })
        .backgroundColor(AppColors.bgCard)
        .borderRadius(AppDimensions.radiusLg)

        Button('搜索')
          .fontSize(14)
          .fontColor(AppColors.textPrimary)
          .backgroundColor(AppColors.hongguoRed)
          .height(36)
          .borderRadius(18)
          .onClick(() => {
            this.doSearch(this.searchText);
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 38, bottom: 10 })

      if (this.isLoading) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(44)
            .height(44)
            .color(AppColors.hongguoRed)
          Text('正在检索短剧库...')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.hasSearched) {
        if (this.searchResults.length === 0) {
          Column({ space: 10 }) {
            Text('🔍')
              .fontSize(40)
            Text('未找到相关短剧')
              .fontSize(14)
              .fontColor(AppColors.textSecondary)
            Text('请尝试换个关键词进行检索')
              .fontSize(12)
              .fontColor(AppColors.textMuted)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Grid() {
            ForEach(this.searchResults, (drama: DramaItem) => {
              GridItem() {
                Column({ space: 6 }) {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    Image(drama.coverUrl)
                      .width('100%')
                      .height('100%')
                      .borderRadius(AppDimensions.radiusMd)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(AppColors.bgCard)

                    if (drama.releaseStatus === 'upcoming') {
                      Text('待上线')
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(AppColors.white)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor(AppColors.hongguoRed)
                        .borderRadius({ topLeft: AppDimensions.radiusMd, bottomRight: 6 })
                        .position({ x: 0, y: 0 })
                    } else if (getDramaContentTypeLabel(drama)) {
                      Text(getDramaContentTypeLabel(drama))
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(drama.contentType === 1003 ? AppColors.hongguoGold : AppColors.white)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor('rgba(0, 0, 0, 0.72)')
                        .border({
                          width: 0.8,
                          color: drama.contentType === 1003 ? AppColors.hongguoAmber : AppColors.info
                        })
                        .borderRadius(6)
                        .position({ x: 6, y: 6 })
                    }

                    if (drama.remarks) {
                      Text(drama.remarks)
                        .fontSize(10)
                        .fontColor(AppColors.white)
                        .backgroundColor(AppColors.maskDark65)
                        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                        .borderRadius(4)
                        .margin(4)
                    }
                  }
                  .width('100%')
                  .aspectRatio(0.72)

                  Text(drama.title)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .onClick(() => {
                  this.openDramaDetail(drama);
                })
              }
              .width('100%')
            }, (drama: DramaItem) => drama.id)

            if (this.isLoadingMore) {
              GridItem() {
                Row({ space: 6 }) {
                  LoadingProgress().width(20).height(20).color(AppColors.hongguoRed)
                  Text('加载更多...').fontSize(12).fontColor(AppColors.textSecondary)
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding(12)
              }
              .columnStart(0)
              .columnEnd(Math.max(1, LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp) - 1))
            }
          }
          .columnsTemplate(LayoutConfig.getColumnsTemplate(LayoutConfig.getAccountColumns(this.effectiveLayoutMode, this.windowWidthVp)))
          .columnsGap(10)
          .rowsGap(14)
          .padding({ left: 16, right: 16, top: 8, bottom: 20 })
          .layoutWeight(1)
          .width('100%')
          .onReachEnd(() => {
            this.doSearch(this.searchText, this.currentPage + 1, true);
          })
        }
      } else {
        Scroll() {
          Column({ space: 20 }) {
            if (this.searchText.trim().length > 0 && this.suggestions.length > 0) {
              Column({ space: 6 }) {
                Text('搜索建议')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textSecondary)
                  .width('100%')

                ForEach(this.suggestions, (word: string) => {
                  Row({ space: 10 }) {
                    Image($r('app.media.ic_search'))
                      .width(16)
                      .height(16)
                      .fillColor(AppColors.textSecondary)
                    Text(word)
                      .fontSize(14)
                      .fontColor(AppColors.textPrimary)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ top: 10, bottom: 10 })
                  .border({ width: { bottom: 0.5 }, color: AppColors.divider })
                  .onClick(() => {
                    this.doSearch(word);
                  })
                }, (word: string) => word)
              }
              .width('100%')
            }

            if (this.recentSearches.length > 0) {
              Column({ space: 10 }) {
                Row() {
                  Text('最近搜索')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColors.textPrimary)

                  Blank()

                  Button('清空')
                    .fontSize(12)
                    .fontColor(AppColors.textMuted)
                    .backgroundColor(AppColors.transparent)
                    .onClick(() => {
                      this.clearRecent();
                    })
                }
                .width('100%')

                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.recentSearches, (kw: string) => {
                    Button(kw)
                      .fontSize(12)
                      .fontColor(AppColors.textSecondary)
                      .backgroundColor(AppColors.bgCard)
                      .height(30)
                      .padding({ left: 12, right: 12 })
                      .borderRadius(15)
                      .margin({ right: 8, bottom: 8 })
                      .onClick(() => {
                        this.doSearch(kw);
                      })
                  }, (kw: string) => kw)
                }
                .width('100%')
              }
              .width('100%')
            }

            Column({ space: 10 }) {
              Text('热门推荐')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)
                .width('100%')

              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.suggestions.length > 0 && !this.searchText.trim() ? this.suggestions : this.hotKeywords, (kw: string) => {
                  Button(kw)
                    .fontSize(12)
                    .fontColor(AppColors.textPrimary)
                    .backgroundColor(AppColors.bgCard)
                    .height(30)
                    .padding({ left: 12, right: 12 })
                    .borderRadius(15)
                    .margin({ right: 8, bottom: 8 })
                    .onClick(() => {
                      this.doSearch(kw);
                    })
                }, (kw: string) => `hot_${kw}`)
              }
              .width('100%')
            }
            .width('100%')
          }
          .padding(16)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
