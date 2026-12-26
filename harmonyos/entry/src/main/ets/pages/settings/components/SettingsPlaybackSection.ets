import { AppColors } from '../../../common/AppColors';

@Component
export struct SettingsPlaybackSection {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop autoAdvance: boolean = true;
  @Prop selectedQuality: string = '1080P 超清';
  @Prop selectedSpeed: string = '1.0x (正常)';
  @Prop fillStyleLabel: string = '纯黑';
  @Prop danmakuEnabled: boolean = true;

  onOpenPlaybackSettings: () => void = () => {};
  onOpenFillStyleSettings: () => void = () => {};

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
          Text(`默认 ${this.selectedQuality} · ${this.selectedSpeed} · 弹幕${this.danmakuEnabled ? '开启' : '关闭'}${this.autoAdvance ? ' · 自动连播' : ''}`)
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
      .borderRadius({ bottomLeft: 12, bottomRight: 12 })
      .onClick(() => {
        this.onOpenFillStyleSettings();
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
