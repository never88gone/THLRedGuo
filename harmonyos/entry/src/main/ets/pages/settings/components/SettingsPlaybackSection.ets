import { AppColors } from '../../../common/AppColors';

@Component
export struct SettingsPlaybackSection {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop autoAdvance: boolean = true;
  @Prop selectedQuality: string = '1080P 超清';
  @Prop selectedSpeed: string = '1.0x (正常)';
  @Prop fillStyleLabel: string = '纯黑';
  @Prop danmakuEnabled: boolean = true;
  @Prop backgroundAudio: boolean = true;
  @Prop hardwareDecode: boolean = true;

  onOpenPlaybackSettings: () => void = () => {};
  onOpenFillStyleSettings: () => void = () => {};
  onToggleAutoAdvance: (isOn: boolean) => void = () => {};
  onToggleDanmaku: (isOn: boolean) => void = () => {};
  onToggleBackgroundAudio: (isOn: boolean) => void = () => {};
  onToggleHardwareDecode: (isOn: boolean) => void = () => {};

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
          Text(`默认 ${this.selectedQuality} · ${this.selectedSpeed} · 弹幕${this.danmakuEnabled ? '开' : '关'}`)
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
      .onClick(() => {
        this.onOpenFillStyleSettings();
      })

      Row() {
        Column({ space: 4 }) {
          Text('后台音频听剧')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('支持听剧模式及切后台保持短剧音频播放')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.backgroundAudio })
          .selectedColor(AppColors.hongguoRed)
          .onChange((isOn: boolean) => {
            this.onToggleBackgroundAudio(isOn);
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(AppColors.bgCard)

      Row() {
        Column({ space: 4 }) {
          Text('自动连播下一集')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('当前集播完后自动连播下一集或下一季')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.autoAdvance })
          .selectedColor(AppColors.hongguoRed)
          .onChange((isOn: boolean) => {
            this.onToggleAutoAdvance(isOn);
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(AppColors.bgCard)

      Row() {
        Column({ space: 4 }) {
          Text('短剧弹幕展示')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('在视频画面上方展示实时滚动弹幕并支持表情解析')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.danmakuEnabled })
          .selectedColor(AppColors.hongguoRed)
          .onChange((isOn: boolean) => {
            this.onToggleDanmaku(isOn);
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(AppColors.bgCard)

      Row() {
        Column({ space: 4 }) {
          Text('硬件加速解码')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('调用系统硬件解码器播放高清与超清片源')
            .fontSize(12)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.hardwareDecode })
          .selectedColor(AppColors.hongguoRed)
          .onChange((isOn: boolean) => {
            this.onToggleHardwareDecode(isOn);
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(AppColors.bgCard)
      .borderRadius({ bottomLeft: 12, bottomRight: 12 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
