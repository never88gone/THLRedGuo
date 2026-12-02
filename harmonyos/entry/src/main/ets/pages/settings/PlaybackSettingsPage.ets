import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import {
  PlaybackPreferences,
  DEFAULT_PLAYBACK_PREFERENCES,
  getFillStyleLabel,
  getQualityLabel,
  getSpeedLabel
} from '../../models/Preferences';

@Entry
@Component
struct PlaybackSettingsPage {
  @State prefs: PlaybackPreferences = DEFAULT_PLAYBACK_PREFERENCES;

  aboutToAppear(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
  }

  onPageShow(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
  }

  private async updatePrefs(next: PlaybackPreferences): Promise<void> {
    this.prefs = next;
    await LocalStore.getInstance().savePlaybackPreferences(next);
  }

  private cloneWithQuality(q: number): PlaybackPreferences {
    return {
      speed: this.prefs.speed,
      quality: q,
      autoAdvance: this.prefs.autoAdvance,
      pictureInPicture: this.prefs.pictureInPicture,
      danmaku: this.prefs.danmaku,
      hardwareDecode: this.prefs.hardwareDecode,
      fillStyle: this.prefs.fillStyle,
      backgroundAudio: this.prefs.backgroundAudio,
      episodeTransition: this.prefs.episodeTransition,
      wifiOnlyDownload: this.prefs.wifiOnlyDownload,
      displayMode: this.prefs.displayMode,
      themeMode: this.prefs.themeMode
    };
  }

  private cloneWithSpeed(s: number): PlaybackPreferences {
    return {
      speed: s,
      quality: this.prefs.quality,
      autoAdvance: this.prefs.autoAdvance,
      pictureInPicture: this.prefs.pictureInPicture,
      danmaku: this.prefs.danmaku,
      hardwareDecode: this.prefs.hardwareDecode,
      fillStyle: this.prefs.fillStyle,
      backgroundAudio: this.prefs.backgroundAudio,
      episodeTransition: this.prefs.episodeTransition,
      wifiOnlyDownload: this.prefs.wifiOnlyDownload,
      displayMode: this.prefs.displayMode,
      themeMode: this.prefs.themeMode
    };
  }

  private cloneWithFlag(field: string, val: boolean): PlaybackPreferences {
    return {
      speed: this.prefs.speed,
      quality: this.prefs.quality,
      autoAdvance: field === 'autoAdvance' ? val : this.prefs.autoAdvance,
      pictureInPicture: field === 'pictureInPicture' ? val : this.prefs.pictureInPicture,
      danmaku: field === 'danmaku' ? val : this.prefs.danmaku,
      hardwareDecode: field === 'hardwareDecode' ? val : this.prefs.hardwareDecode,
      fillStyle: this.prefs.fillStyle,
      backgroundAudio: field === 'backgroundAudio' ? val : this.prefs.backgroundAudio,
      episodeTransition: field === 'episodeTransition' ? val : this.prefs.episodeTransition,
      wifiOnlyDownload: this.prefs.wifiOnlyDownload,
      displayMode: this.prefs.displayMode,
      themeMode: this.prefs.themeMode
    };
  }

  private chooseQuality(): void {
    promptAction.showActionMenu({
      title: '默认起播画质',
      buttons: [
        { text: '自动（优先原画）', color: AppColors.textPrimary },
        { text: '1080P 超清', color: AppColors.textPrimary },
        { text: '720P 高清', color: AppColors.textPrimary },
        { text: '480P 标清', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const vals = [0, 1080, 720, 480];
        this.updatePrefs(this.cloneWithQuality(vals[data.index]));
      }
    });
  }

  private chooseSpeed(): void {
    promptAction.showActionMenu({
      title: '默认播放倍速',
      buttons: [
        { text: '0.75x', color: AppColors.textPrimary },
        { text: '1.0x (正常)', color: AppColors.textPrimary },
        { text: '1.25x', color: AppColors.textPrimary },
        { text: '1.5x', color: AppColors.textPrimary },
        { text: '2.0x', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const vals = [0.75, 1.0, 1.25, 1.5, 2.0];
        this.updatePrefs(this.cloneWithSpeed(vals[data.index]));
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
            .fillColor(AppColors.white)
        }
        .width(36)
        .height(36)
        .backgroundColor(AppColors.whiteAlpha10)
        .onClick(() => {
          router.back();
        })

        Text('播放设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 12 }) {
          Text('基础播放偏好')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')

          Column({ space: 1 }) {
            Row() {
              Column({ space: 4 }) {
                Text('默认起播画质').fontSize(15).fontColor(AppColors.textPrimary)
                Text(getQualityLabel(this.prefs.quality)).fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text('>').fontSize(14).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ topLeft: 12, topRight: 12 })
            .onClick(() => this.chooseQuality())

            Row() {
              Column({ space: 4 }) {
                Text('默认播放倍速').fontSize(15).fontColor(AppColors.textPrimary)
                Text(getSpeedLabel(this.prefs.speed)).fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text('>').fontSize(14).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .onClick(() => this.chooseSpeed())

            Row() {
              Column({ space: 4 }) {
                Text('播放器填充样式').fontSize(15).fontColor(AppColors.textPrimary)
                Text(`留白区域：${getFillStyleLabel(this.prefs.fillStyle)}`).fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text('>').fontSize(14).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ bottomLeft: 12, bottomRight: 12 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/settings/PlayerFillSettingsPage' });
            })
          }
          .width('100%')

          Text('连播与体验增强')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')
            .margin({ top: 6 })

          Column({ space: 1 }) {
            Row() {
              Column({ space: 4 }) {
                Text('自动连播下一集 / 下一季').fontSize(15).fontColor(AppColors.textPrimary)
                Text('播完当前集自动切换下一集，多季剧集自动衔接').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.autoAdvance })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('autoAdvance', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ topLeft: 12, topRight: 12 })

            Row() {
              Column({ space: 4 }) {
                Text('后台音频听剧').fontSize(15).fontColor(AppColors.textPrimary)
                Text('切出应用或开启听剧模式时继续播放短剧声音').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.backgroundAudio })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('backgroundAudio', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)

            Row() {
              Column({ space: 4 }) {
                Text('短剧实时弹幕').fontSize(15).fontColor(AppColors.textPrimary)
                Text('在播放画面上方展示滚动弹幕并解析表情').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.danmaku })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('danmaku', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)

            Row() {
              Column({ space: 4 }) {
                Text('切集过渡动效').fontSize(15).fontColor(AppColors.textPrimary)
                Text('切换选集时启用平滑视觉过渡效果').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.episodeTransition })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('episodeTransition', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)

            Row() {
              Column({ space: 4 }) {
                Text('硬件加速解码').fontSize(15).fontColor(AppColors.textPrimary)
                Text('优先调用鸿蒙 AVPlayer 硬件解码器播放').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.hardwareDecode })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('hardwareDecode', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ bottomLeft: 12, bottomRight: 12 })
          }
          .width('100%')
        }
        .padding(AppDimensions.paddingMd)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bgDark)
  }
}
