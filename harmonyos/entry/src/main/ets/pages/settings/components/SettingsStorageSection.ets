import { AppColors } from '../../../common/AppColors';

@Component
export struct SettingsStorageSection {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop wifiOnlyDownload: boolean = true;
  @Prop qualityLabel: string = '1080P 超清';
  @Prop storageSubtitle: string = '计算中...';
  onOpenDownloadPreferences: () => void = () => {};
  onShowDownloads: () => void = () => {};
  onOpenStorageSettings: () => void = () => {};

  build() {
    Column({ space: 1 }) {
      Text('离线与存储')
        .fontSize(13)
        .fontColor(this.themeVersion >= 0 ? AppColors.hongguoRed : AppColors.hongguoRed)
        .fontWeight(FontWeight.Bold)
        .padding({ left: 4, bottom: 6 })

      Row() {
        Column({ space: 4 }) {
          Text('离线下载偏好')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text(`${this.wifiOnlyDownload ? '仅 Wi-Fi 下载' : '允许移动网络下载'} · 默认 ${this.qualityLabel}`)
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
        this.onOpenDownloadPreferences();
      })

      Row() {
        Column({ space: 4 }) {
          Text('存储空间与缓存管理')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text(this.storageSubtitle)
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
        this.onOpenStorageSettings();
      })

      Row() {
        Column({ space: 4 }) {
          Text('离线下载管理')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.textPrimary)
          Text('进入离线缓存合集查看已下载短剧')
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
        this.onShowDownloads();
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
