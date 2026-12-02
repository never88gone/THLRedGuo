import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import {
  PlaybackPreferences,
  DEFAULT_PLAYBACK_PREFERENCES,
  PlayerFillStyleType,
  getFillStyleLabel
} from '../../models/Preferences';

interface FillStyleOption {
  style: PlayerFillStyleType;
  title: string;
  desc: string;
  icon: string;
}

@Entry
@Component
struct PlayerFillSettingsPage {
  @State prefs: PlaybackPreferences = DEFAULT_PLAYBACK_PREFERENCES;

  private readonly options: FillStyleOption[] = [
    { style: 'black', title: '纯黑', desc: '传统经典纯黑底色，沉浸式观影无视觉打扰', icon: '🌑' },
    { style: 'theme', title: '主题色', desc: '使用当前应用暖炭黑主题背景色一体融合', icon: '🎨' },
    { style: 'cover', title: '短剧海报氛围', desc: '提取当前短剧海报进行高斯模糊氛围填充，画面生动丰富', icon: '🖼️' }
  ];

  aboutToAppear(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
  }

  private async selectFillStyle(style: PlayerFillStyleType): Promise<void> {
    if (this.prefs.fillStyle === style) return;
    const next: PlaybackPreferences = {
      speed: this.prefs.speed,
      quality: this.prefs.quality,
      autoAdvance: this.prefs.autoAdvance,
      pictureInPicture: this.prefs.pictureInPicture,
      danmaku: this.prefs.danmaku,
      hardwareDecode: this.prefs.hardwareDecode,
      fillStyle: style,
      backgroundAudio: this.prefs.backgroundAudio,
      episodeTransition: this.prefs.episodeTransition,
      wifiOnlyDownload: this.prefs.wifiOnlyDownload,
      displayMode: this.prefs.displayMode,
      themeMode: this.prefs.themeMode
    };
    this.prefs = next;
    await LocalStore.getInstance().savePlaybackPreferences(next);
    promptAction.showToast({ message: `播放器填充样式已设为：${getFillStyleLabel(style)}` });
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

        Text('播放器填充样式')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 18 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.prefs.fillStyle === 'cover') {
              Column()
                .width('100%')
                .height('100%')
                .linearGradient({
                  direction: GradientDirection.RightBottom,
                  colors: [[AppColors.coverGlowTop, 0.0], [AppColors.coverGlowBottom, 1.0]]
                })
            } else {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(this.prefs.fillStyle === 'theme' ? AppColors.bgDark : AppColors.black)
            }

            Column({ space: 6 }) {
              Button({ type: ButtonType.Circle }) {
                Image($r('app.media.ic_play_arrow'))
                  .width(16)
                  .height(16)
                  .fillColor(AppColors.white)
                  .margin({ left: 2 })
              }
              .width(30)
              .height(30)
              .backgroundColor(AppColors.whiteAlpha20)

              Text('短剧画面')
                .fontSize(10)
                .fontColor(AppColors.whiteAlpha85)
            }
            .width(90)
            .height(156)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(10)
            .border({ width: 1, color: AppColors.whiteAlpha25 })

            Text(`效果预览 · ${getFillStyleLabel(this.prefs.fillStyle)}`)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.white)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(AppColors.maskDark65)
              .borderRadius(6)
              .position({ x: 10, y: 10 })
          }
          .width('100%')
          .height(180)
          .borderRadius(18)
          .clip(true)
          .border({ width: 1, color: AppColors.whiteAlpha20 })

          Text('留白填充样式')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')

          Column({ space: 10 }) {
            ForEach(this.options, (opt: FillStyleOption) => {
              Row({ space: 12 }) {
                Column() {
                  Text(opt.icon).fontSize(18)
                }
                .width(40)
                .height(40)
                .borderRadius(20)
                .backgroundColor(this.prefs.fillStyle === opt.style ? AppColors.hongguoRed : AppColors.bgElevated)
                .justifyContent(FlexAlign.Center)

                Column({ space: 3 }) {
                  Text(opt.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColors.textPrimary)
                  Text(opt.desc)
                    .fontSize(12)
                    .fontColor(AppColors.textSecondary)
                    .lineHeight(17)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(this.prefs.fillStyle === opt.style ? '✓' : '')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColors.hongguoRed)
              }
              .width('100%')
              .padding(AppDimensions.paddingMd)
              .backgroundColor(AppColors.bgCard)
              .border({
                width: this.prefs.fillStyle === opt.style ? 1.2 : 0,
                color: AppColors.hongguoRed
              })
              .borderRadius(AppDimensions.radiusMd)
              .onClick(() => {
                this.selectFillStyle(opt.style);
              })
            }, (opt: FillStyleOption) => opt.style)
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
