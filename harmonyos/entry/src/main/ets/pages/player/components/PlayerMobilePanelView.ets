import { AppColors } from '../../../common/AppColors';
import { AppDimensions } from '../../../common/AppDimensions';
import { EmojiHelper } from '../../../common/EmojiHelper';
import { DramaDetail, EpisodeInfo, SeasonInfo } from '../../../models/Drama';
import { CommentItem, CommentReplyItem } from '../../../models/Comment';

function formatCommentTime(ts: number): string {
  if (!ts) return '';
  const sec = ts > 1000000000000 ? Math.floor(ts / 1000) : ts;
  const now = Math.floor(Date.now() / 1000);
  const diff = Math.max(0, now - sec);
  if (diff < 60) return '刚刚';
  if (diff < 3600) return `${Math.floor(diff / 60)}分钟前`;
  if (diff < 86400) return `${Math.floor(diff / 3600)}小时前`;
  if (diff < 2592000) return `${Math.floor(diff / 86400)}天前`;
  const d = new Date(sec * 1000);
  const m = d.getMonth() + 1;
  const day = d.getDate();
  return `${m < 10 ? '0' + m : m}-${day < 10 ? '0' + day : day}`;
}

@Component
export struct PlayerMobilePanelView {
  @Prop currentTab: number = 0;
  @Prop isFavorite: boolean = false;
  @Prop currentEpisodeIndex: number = 1;
  @Prop detail: DramaDetail | null = null;
  @Prop seasons: SeasonInfo[] = [];
  @Prop coverUrl: string = '';
  @Prop dramaTitle: string = '';

  @Prop comments: CommentItem[] = [];
  @Prop totalComments: number = 0;
  @Prop isLoadingComments: boolean = false;
  @Prop hasMoreComments: boolean = false;
  @Prop selectedComment: CommentItem | null = null;
  @Prop replies: CommentReplyItem[] = [];
  @Prop isLoadingReplies: boolean = false;

  @State expandedCommentIds: Record<string, boolean> = {};

  onTabChange: (tab: number) => void = () => {};
  onToggleFavorite: () => void = () => {};
  onSelectEpisode: (epIndex: number) => void = () => {};
  onSelectSeason: (season: SeasonInfo) => void = () => {};
  onDownloadCurrent: () => void = () => {};
  onLoadMoreComments: () => void = () => {};
  onSelectComment: (comment: CommentItem) => void = () => {};
  onBackToComments: () => void = () => {};

  private toggleExpand(commentId: string): void {
    const next: Record<string, boolean> = {};
    const keys = Object.keys(this.expandedCommentIds);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.expandedCommentIds[keys[i]];
    }
    next[commentId] = !next[commentId];
    this.expandedCommentIds = next;
  }

  @Builder
  CommentRow(item: CommentItem) {
    Row({ space: 10 }) {
      if (item.userAvatar) {
        Image(item.userAvatar)
          .width(34)
          .height(34)
          .borderRadius(17)
          .objectFit(ImageFit.Cover)
          .backgroundColor(AppColors.bgElevated)
      } else {
        Column() {
          Text((item.userName || '剧')[0])
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(AppColors.hongguoRedDark)
        .justifyContent(FlexAlign.Center)
      }

      Column({ space: 4 }) {
        Row() {
          Text(item.userName)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textSecondary)
            .layoutWeight(1)

          Row({ space: 3 }) {
            Text('👍')
              .fontSize(11)
            Text(item.diggCount > 0 ? `${item.diggCount}` : '点赞')
              .fontSize(10.5)
              .fontColor(AppColors.textSecondary)
          }
        }
        .width('100%')

        Text(EmojiHelper.emojify(item.text))
          .fontSize(13)
          .fontColor(AppColors.textPrimary)
          .lineHeight(19)
          .maxLines(this.expandedCommentIds[item.id] ? 50 : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => {
            if (item.text.length > 50) {
              this.toggleExpand(item.id);
            }
          })

        Row() {
          Text(formatCommentTime(item.createTime))
            .fontSize(11)
            .fontColor(AppColors.textMuted)

          Blank()

          if (item.replyCount > 0) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 2 }) {
                Text(`${item.replyCount} 条回复`)
                  .fontSize(10.5)
                  .fontColor(AppColors.hongguoOrange)
                Text('›')
                  .fontSize(12)
                  .fontColor(AppColors.hongguoOrange)
              }
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            }
            .backgroundColor(AppColors.redAlpha12)
            .height(22)
            .onClick(() => {
              this.onSelectComment(item);
            })
          }
        }
        .width('100%')
        .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 8, bottom: 8 })
  }

  @Builder
  ReplyRow(reply: CommentReplyItem) {
    Row({ space: 10 }) {
      if (reply.userAvatar) {
        Image(reply.userAvatar)
          .width(28)
          .height(28)
          .borderRadius(14)
          .objectFit(ImageFit.Cover)
          .backgroundColor(AppColors.bgElevated)
      } else {
        Column() {
          Text((reply.userName || '剧')[0])
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(AppColors.bgElevated)
        .justifyContent(FlexAlign.Center)
      }

      Column({ space: 3 }) {
        Row() {
          Text(reply.userName)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textSecondary)

          if (reply.replyToUserName) {
            Text(' 回复 ')
              .fontSize(11)
              .fontColor(AppColors.textMuted)
            Text(`@${reply.replyToUserName}`)
              .fontSize(11.5)
              .fontColor(AppColors.hongguoGold)
          }

          Blank()

          if (reply.diggCount > 0) {
            Text(`👍 ${reply.diggCount}`)
              .fontSize(10)
              .fontColor(AppColors.textMuted)
          }
        }
        .width('100%')

        Text(EmojiHelper.emojify(reply.text))
          .fontSize(12.5)
          .fontColor(AppColors.textPrimary)
          .lineHeight(18)

        Text(formatCommentTime(reply.createTime))
          .fontSize(10)
          .fontColor(AppColors.textMuted)
          .margin({ top: 2 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 6, bottom: 6 })
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text(`选集${this.detail?.episodeCount ? ` (${this.detail.episodeCount})` : ''}`)
            .fontSize(13.5)
            .fontWeight(this.currentTab === 0 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.currentTab === 0 ? AppColors.textPrimary : AppColors.textSecondary)
          if (this.currentTab === 0) {
            Column()
              .width(22)
              .height(3)
              .backgroundColor(AppColors.hongguoRed)
              .borderRadius(1.5)
              .margin({ top: 4 })
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          this.onTabChange(0);
        })

        Column() {
          Text('简介')
            .fontSize(13.5)
            .fontWeight(this.currentTab === 1 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.currentTab === 1 ? AppColors.textPrimary : AppColors.textSecondary)
          if (this.currentTab === 1) {
            Column()
              .width(22)
              .height(3)
              .backgroundColor(AppColors.hongguoRed)
              .borderRadius(1.5)
              .margin({ top: 4 })
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          this.onTabChange(1);
        })

        Column() {
          Text(this.totalComments > 0 ? `评论 (${this.totalComments})` : '评论')
            .fontSize(13.5)
            .fontWeight(this.currentTab === 2 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.currentTab === 2 ? AppColors.textPrimary : AppColors.textSecondary)
          if (this.currentTab === 2) {
            Column()
              .width(22)
              .height(3)
              .backgroundColor(AppColors.hongguoRed)
              .borderRadius(1.5)
              .margin({ top: 4 })
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          this.onTabChange(2);
        })

        Button(this.isFavorite ? '已追剧' : '+ 追剧')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isFavorite ? AppColors.hongguoRed : AppColors.white)
          .backgroundColor(this.isFavorite ? AppColors.redAlpha15 : AppColors.hongguoRed)
          .border({ width: this.isFavorite ? 1 : 0, color: AppColors.hongguoRed })
          .height(26)
          .padding({ left: 10, right: 10 })
          .borderRadius(13)
          .onClick(() => {
            this.onToggleFavorite();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 14, top: 10, bottom: 8 })
      .border({ width: { bottom: 0.8 }, color: AppColors.whiteAlpha10 })

      if (this.currentTab === 0) {
        Column({ space: 8 }) {
          if (this.seasons.length > 1) {
            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.seasons, (season: SeasonInfo) => {
                  Button(season.seasonName)
                    .fontSize(11.5)
                    .fontColor(season.dramaId === this.detail?.id ? AppColors.white : AppColors.textSecondary)
                    .backgroundColor(season.dramaId === this.detail?.id ? AppColors.hongguoRed : AppColors.bgCard)
                    .height(28)
                    .padding({ left: 12, right: 12 })
                    .borderRadius(14)
                    .onClick(() => {
                      this.onSelectSeason(season);
                    })
                }, (season: SeasonInfo) => season.dramaId)
              }
              .padding({ left: 16, right: 16, top: 6 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .align(Alignment.Start)
            .width('100%')
          }

          Scroll() {
            Grid() {
              ForEach(this.detail?.episodes ?? [], (ep: EpisodeInfo) => {
                GridItem() {
                  Button(`${ep.index}`)
                    .width('100%')
                    .height(42)
                    .fontSize(13.5)
                    .fontWeight(this.currentEpisodeIndex === ep.index ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.currentEpisodeIndex === ep.index ? AppColors.white : AppColors.textPrimary)
                    .backgroundColor(this.currentEpisodeIndex === ep.index ? AppColors.hongguoRed : AppColors.bgCard)
                    .borderRadius(AppDimensions.radiusSm)
                    .onClick(() => {
                      this.onSelectEpisode(ep.index);
                    })
                }
              }, (ep: EpisodeInfo) => `p_ep_${ep.index}`)
            }
            .columnsTemplate('1fr 1fr 1fr 1fr 1fr')
            .columnsGap(8)
            .rowsGap(8)
            .width('100%')
            .padding(16)
          }
          .align(Alignment.TopStart)
          .layoutWeight(1)
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
      } else if (this.currentTab === 1) {
        Scroll() {
          Column({ space: 14 }) {
            Row({ space: 12 }) {
              if (this.coverUrl) {
                Image(this.coverUrl)
                  .width(68)
                  .height(92)
                  .borderRadius(AppDimensions.radiusSm)
                  .objectFit(ImageFit.Cover)
              }
              Column({ space: 6 }) {
                Text(this.dramaTitle)
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.textPrimary)
                  .maxLines(2)
                Text(this.detail?.remarks || `共 ${this.detail?.episodeCount ?? 0} 集`)
                  .fontSize(12)
                  .fontColor(AppColors.hongguoGold)
                Row({ space: 8 }) {
                  Button('⬇ 缓存当前集')
                    .fontSize(11.5)
                    .fontColor(AppColors.white)
                    .backgroundColor(AppColors.bgElevated)
                    .borderRadius(14)
                    .height(28)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => {
                      this.onDownloadCurrent();
                    })
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('剧情简介')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)
              Text(this.detail?.intro || '暂无详细介绍')
                .fontSize(13)
                .fontColor(AppColors.textSecondary)
                .lineHeight(20)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(AppDimensions.paddingMd)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
          }
          .padding(16)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
      } else {
        Column() {
          if (this.selectedComment !== null) {
            Row({ space: 8 }) {
              Button({ type: ButtonType.Circle }) {
                Text('←')
                  .fontSize(15)
                  .fontColor(AppColors.white)
              }
              .width(28)
              .height(28)
              .backgroundColor(AppColors.whiteAlpha10)
              .onClick(() => {
                this.onBackToComments();
              })

              Text(`回复详情 (${this.replies.length})`)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)

              Blank()
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })

            Scroll() {
              Column() {
                this.CommentRow(this.selectedComment)
              }
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 6 })
            }
            .constraintSize({ maxHeight: 140 })
            .border({ width: { bottom: 0.8 }, color: AppColors.whiteAlpha08 })

            if (this.isLoadingReplies && this.replies.length === 0) {
              Column({ space: 8 }) {
                LoadingProgress().width(28).height(28).color(AppColors.hongguoRed)
                Text('正在拉取回复...')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
            } else if (this.replies.length === 0) {
              Column() {
                Text('暂无更多回复')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: 6 }) {
                ForEach(this.replies, (rep: CommentReplyItem) => {
                  ListItem() {
                    this.ReplyRow(rep)
                  }
                }, (rep: CommentReplyItem) => rep.id)
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ left: 24, right: 16, top: 6, bottom: 16 })
            }
          } else {
            if (this.isLoadingComments && this.comments.length === 0) {
              Column({ space: 8 }) {
                LoadingProgress().width(28).height(28).color(AppColors.hongguoRed)
                Text('正在拉取热评...')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
            } else if (this.comments.length === 0) {
              Column({ space: 10 }) {
                Text('💬')
                  .fontSize(36)
                Text('暂无评论，快来抢首评吧~')
                  .fontSize(13)
                  .fontColor(AppColors.textSecondary)
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: 8 }) {
                ForEach(this.comments, (item: CommentItem) => {
                  ListItem() {
                    this.CommentRow(item)
                  }
                }, (item: CommentItem) => item.id)

                if (this.hasMoreComments) {
                  ListItem() {
                    Row() {
                      Button(this.isLoadingComments ? '正在加载...' : '加载更多评论')
                        .fontSize(11.5)
                        .fontColor(AppColors.textSecondary)
                        .backgroundColor(AppColors.transparent)
                        .onClick(() => {
                          this.onLoadMoreComments();
                        })
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding(8)
                  }
                }
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ left: 16, right: 16, top: 4, bottom: 16 })
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }
}
