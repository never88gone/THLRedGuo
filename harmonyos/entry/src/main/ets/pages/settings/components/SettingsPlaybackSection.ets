import { AppColors } from '../../../common/AppColors';

@Component
export struct SettingsPlaybackSection {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop autoAdvance: boolean = true;
  @Prop selectedQuality: string = '1080P 超清';
  @Prop selectedSpeed: string = '1.0x (正常)';
  @Prop fillStyleLabel: string = '纯黑';
  @Prop danmakuEnabled: boolean = true;
  @Prop pictureInPicture: boolean = true;
  @Prop isTvMode: boolean = false;

  onOpenPlaybackSettings: () => void = () => {};
  onOpenFillStyleSettings: () => void = () => {};
  onTogglePictureInPicture: (isOn: boolean) => void = () => {};

  build() {
    Column({ space: 1 }) {
      Text('短剧播放')
        .fontSize(13)
        .fontColor(this.themeVersion >= 0 ? AppColors.hongguoRed : AppColors.hongguoRed)
        .fontWeight(FontWeight.Bold)
        .padding({ left: 4, bottom: 6 })

      Row() {
        Column({ space: 4 }) {
          Text('播放设置')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text(`默认 ${this.selectedQuality} · ${this.selectedSpeed} · 弹幕${this.danmakuEnabled ? '开启' : '关闭'}${this.autoAdvance ? ' · 自动连播' : ''}${this.pictureInPicture && !this.isTvMode ? ' · 小窗开启' : ''}`)
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('>')
          .fontSize(14)
          .fontColor(AppColors.textSecondary)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(AppColors.bgCard)
      .borderRadius({ topLeft: 12, topRight: 12 })
      .onClick(() => {
        this.onOpenPlaybackSettings();
      })

      Row() {
        Column({ space: 4 }) {
          Text('播放器填充样式')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text(`当前样式：${this.fillStyleLabel}（支持纯黑 / 主题色 / 海报氛围）`)
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('>')
          .fontSize(14)
          .fontColor(AppColors.textSecondary)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(AppColors.bgCard)
      .borderRadius(this.isTvMode ? { bottomLeft: 12, bottomRight: 12 } : 0)
      .onClick(() => {
        this.onOpenFillStyleSettings();
      })

      if (!this.isTvMode) {
        Row() {
          Column({ space: 4 }) {
            Text('小窗播放（画中画）')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.textPrimary)
            Text(this.pictureInPicture ? '已开启（切出应用或点击播放器小窗按钮悬浮播放）' : '已关闭（开启后支持悬浮小窗与切出应用自动小窗）')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.pictureInPicture })
            .selectedColor(AppColors.hongguoRed)
            .onChange((isOn: boolean) => {
              this.onTogglePictureInPicture(isOn);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor(AppColors.bgCard)
        .borderRadius({ bottomLeft: 12, bottomRight: 12 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
