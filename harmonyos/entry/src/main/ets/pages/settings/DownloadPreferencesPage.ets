import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import {
  PlaybackPreferences,
  DEFAULT_PLAYBACK_PREFERENCES,
  getQualityLabel
} from '../../models/Preferences';

@Entry
@Component
struct DownloadPreferencesPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State prefs: PlaybackPreferences = DEFAULT_PLAYBACK_PREFERENCES;

  aboutToAppear(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
  }

  onPageShow(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
  }

  private async toggleWifiOnly(isOn: boolean): Promise<void> {
    const next = LocalStore.getInstance().getPlaybackPreferences();
    next.wifiOnlyDownload = isOn;
    next.sourceUpdatedAt = Date.now();
    this.prefs = next;
    await LocalStore.getInstance().savePlaybackPreferences(next);
  }

  private chooseQuality(): void {
    promptAction.showActionMenu({
      title: '默认下载清晰度',
      buttons: [
        { text: '自动（优先原画）', color: AppColors.textPrimary },
        { text: '1080P 超清', color: AppColors.textPrimary },
        { text: '720P 高清', color: AppColors.textPrimary },
        { text: '480P 标清', color: AppColors.textPrimary }
      ]
    }, async (err, data) => {
      if (!err) {
        const vals = [0, 1080, 720, 480];
        const next = LocalStore.getInstance().getPlaybackPreferences();
        next.quality = vals[data.index];
        next.sourceUpdatedAt = Date.now();
        this.prefs = next;
        await LocalStore.getInstance().savePlaybackPreferences(next);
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

        Text('离线下载偏好')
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
          Text('网络与画质策略')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')

          Column({ space: 1 }) {
            Row() {
              Column({ space: 4 }) {
                Text('默认首选清晰度')
                  .fontSize(15)
                  .fontColor(AppColors.textPrimary)
                Text(`当前：${getQualityLabel(this.prefs.quality)}（不可用时自动回退可用画质）`)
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
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ topLeft: 12, topRight: 12 })
            .onClick(() => {
              this.chooseQuality();
            })

            Row() {
              Column({ space: 4 }) {
                Text('仅在 Wi-Fi 网络下下载')
                  .fontSize(15)
                  .fontColor(AppColors.textPrimary)
                Text('开启后在移动流量环境下暂停新增或恢复离线缓存任务')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.prefs.wifiOnlyDownload })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => {
                  this.toggleWifiOnly(isOn);
                })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ bottomLeft: 12, bottomRight: 12 })
          }
          .width('100%')

          Column({ space: 8 }) {
            Text('说明')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text('下载偏好将保存在本地配置中，并在剧集详情页单集缓存与批量离线队列中自动生效。')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .lineHeight(18)
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)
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
