import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import { StorageHelper, formatStorageBytes } from '../../core/storage/StorageHelper';

@Entry
@Component
struct StorageSettingsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State freeText: string = '计算中...';
  @State downloadsText: string = '0.0 MB';
  @State coversCacheText: string = '0 B';
  @State tempCacheText: string = '0 B';
  @State exportsText: string = '0 B';
  @State cacheText: string = '0.0 MB';
  @State downloadsDir: string = '';
  @State isClearing: boolean = false;

  aboutToAppear(): void {
    this.refreshStats();
  }

  onPageShow(): void {
    this.refreshStats();
  }

  private refreshStats(): void {
    const summary = StorageHelper.getSummary(LocalStore.getInstance().getContext());
    this.freeText = formatStorageBytes(summary.freeBytes);
    this.downloadsText = formatStorageBytes(summary.downloadsBytes);
    this.coversCacheText = formatStorageBytes(summary.coversCacheBytes);
    this.tempCacheText = formatStorageBytes(summary.tempCacheBytes);
    this.exportsText = formatStorageBytes(summary.exportsBytes);
    this.cacheText = formatStorageBytes(summary.cacheBytes);
    this.downloadsDir = summary.downloadsDir || '应用专属沙盒目录';
  }

  private handleClearCoverCache(): void {
    promptAction.showDialog({
      title: '清理图片与封面缓存？',
      message: '仅清理本地缓存的短剧封面与网络图片，浏览时会自动按需重新缓存，不影响已下载视频与观影记录。',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '仅清理图片', color: AppColors.hongguoRed }
      ]
    }, (err, data) => {
      if (!err && data.index === 1) {
        this.isClearing = true;
        const freed = StorageHelper.clearCoverCache(LocalStore.getInstance().getContext());
        this.refreshStats();
        this.isClearing = false;
        promptAction.showToast({
          message: freed > 0 ? `已清理图片缓存，释放 ${formatStorageBytes(freed)}` : '图片缓存已清空'
        });
      }
    });
  }

  private handleClearCache(): void {
    promptAction.showDialog({
      title: '清理应用缓存？',
      message: '仅清理可重新生成的海报缓存与临时解码文件，已下载短剧、追剧与观看历史不受影响。',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '立即清理', color: AppColors.hongguoRed }
      ]
    }, (err, data) => {
      if (!err && data.index === 1) {
        this.isClearing = true;
        const freed = StorageHelper.clearCache(LocalStore.getInstance().getContext());
        this.refreshStats();
        this.isClearing = false;
        promptAction.showToast({
          message: freed > 0 ? `清理成功，已释放 ${formatStorageBytes(freed)}` : '缓存已清理完毕'
        });
      }
    });
  }

  build() {
    Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(20)
            .height(20)
            .fillColor(AppColors.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .onClick(() => {
          router.back();
        })

        Text('存储空间与缓存')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 10 }) {
            Row() {
              Text('机身可用剩余空间')
                .fontSize(14)
                .fontColor(AppColors.textSecondary)
              Blank()
              Text(this.freeText)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.success)
            }
            .width('100%')

            Row() {
              Text('离线下载占用')
                .fontSize(14)
                .fontColor(AppColors.textSecondary)
              Blank()
              Text(this.downloadsText)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.textPrimary)
            }
            .width('100%')

            Row() {
              Text('临时与图片缓存总计')
                .fontSize(14)
                .fontColor(AppColors.textSecondary)
              Blank()
              Text(this.cacheText)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.hongguoGold)
            }
            .width('100%')

            Row() {
              Text('图片与封面缓存')
                .fontSize(13)
                .fontColor(AppColors.textMuted)
              Blank()
              Text(this.coversCacheText)
                .fontSize(13)
                .fontColor(AppColors.textSecondary)
            }
            .width('100%')

            Row() {
              Text('其他临时解码缓存')
                .fontSize(13)
                .fontColor(AppColors.textMuted)
              Blank()
              Text(this.tempCacheText)
                .fontSize(13)
                .fontColor(AppColors.textSecondary)
            }
            .width('100%')

            Row() {
              Text('导出共享文件夹')
                .fontSize(13)
                .fontColor(AppColors.textMuted)
              Blank()
              Text(this.exportsText)
                .fontSize(13)
                .fontColor(AppColors.textSecondary)
            }
            .width('100%')
          }
          .width('100%')
          .padding(AppDimensions.paddingLg)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)

          Column({ space: 6 }) {
            Text('下载保存位置')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text(this.downloadsDir)
              .fontSize(11.5)
              .fontColor(AppColors.textSecondary)
              .lineHeight(17)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)

          Button(this.isClearing ? '正在清理...' : `清理图片与封面缓存 (${this.coversCacheText})`)
            .width('100%')
            .height(44)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.hongguoRed)
            .backgroundColor(AppColors.bgCard)
            .border({ width: 1, color: AppColors.hongguoRed })
            .borderRadius(22)
            .enabled(!this.isClearing)
            .onClick(() => {
              this.handleClearCoverCache();
            })

          Button(this.isClearing ? '正在清理...' : `清理全部临时缓存 (${this.cacheText})`)
            .width('100%')
            .height(44)
            .fontSize(14.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.hongguoRed)
            .borderRadius(22)
            .enabled(!this.isClearing)
            .onClick(() => {
              this.handleClearCache();
            })

          Button('管理离线缓存短剧')
            .width('100%')
            .height(44)
            .fontSize(14.5)
            .fontColor(AppColors.textPrimary)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(22)
            .onClick(() => {
              router.pushUrl({ url: 'pages/downloads/DownloadsPage', params: { showBack: true } });
            })
        }
        .padding(AppDimensions.paddingMd)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
