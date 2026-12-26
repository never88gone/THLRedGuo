import { AppColors } from '../../../common/AppColors';

@Component
export struct SettingsPrivacySection {
  @StorageProp('themeVersion') themeVersion: number = 0;
  onShowPrivacyLock: () => void = () => {};

  build() {
    Column({ space: 1 }) {
      Text('隐私与安全')
        .fontSize(13)
        .fontColor(this.themeVersion >= 0 ? AppColors.hongguoRed : AppColors.hongguoRed)
        .fontWeight(FontWeight.Bold)
        .padding({ left: 4, bottom: 6 })

      Row() {
        Column({ space: 4 }) {
          Text('手势密码与隐私短剧库')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('隐私密码锁 · 后台防护与本机历史清理')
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
      .borderRadius(12)
      .onClick(() => {
        this.onShowPrivacyLock();
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
