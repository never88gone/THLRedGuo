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
  @StorageProp('themeVersion') themeVersion: number = 0;
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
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
    const next = LocalStore.getInstance().getPlaybackPreferences();
    next.quality = q;
    next.sourceUpdatedAt = Date.now();
    return next;
  }

  private cloneWithSpeed(s: number): PlaybackPreferences {
    const next = LocalStore.getInstance().getPlaybackPreferences();
    next.speed = s;
    next.sourceUpdatedAt = Date.now();
    return next;
  }

  private cloneWithFlag(field: string, val: boolean): PlaybackPreferences {
    const next = LocalStore.getInstance().getPlaybackPreferences();
    if (field === 'autoAdvance') next.autoAdvance = val;
    if (field === 'pictureInPicture') next.pictureInPicture = val;
    if (field === 'danmaku') next.danmaku = val;
    if (field === 'hardwareDecode') next.hardwareDecode = val;
    if (field === 'backgroundAudio') next.backgroundAudio = val;
    if (field === 'episodeTransition') next.episodeTransition = val;
    if (field === 'verticalEpisodeSwipe') next.verticalEpisodeSwipe = val;
    if (field === 'quietEpisodeAdvance') next.quietEpisodeAdvance = val;
    if (field === 'cloudProgressFailureToast') next.cloudProgressFailureToast = val;
    next.sourceUpdatedAt = Date.now();
    return next;
  }

  private chooseDanmakuOpacity(): void {
    promptAction.showActionMenu({
      title: '弹幕透明度',
      buttons: [
        { text: '50% (柔和)', color: AppColors.textPrimary },
        { text: '75% (推荐)', color: AppColors.textPrimary },
        { text: '85% (清晰)', color: AppColors.textPrimary },
        { text: '100% (不透明)', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const vals = [0.5, 0.75, 0.85, 1.0];
        const next = LocalStore.getInstance().getPlaybackPreferences();
        next.danmakuOpacity = vals[data.index];
        next.sourceUpdatedAt = Date.now();
        this.updatePrefs(next);
      }
    });
  }

  private chooseDanmakuSize(): void {
    promptAction.showActionMenu({
      title: '弹幕字号',
      buttons: [
        { text: '小号 (12px)', color: AppColors.textPrimary },
        { text: '标准 (14px)', color: AppColors.textPrimary },
        { text: '大号 (16px)', color: AppColors.textPrimary },
        { text: '特大 (18px)', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const vals = [12, 14, 16, 18];
        const next = LocalStore.getInstance().getPlaybackPreferences();
        next.danmakuFontSize = vals[data.index];
        next.sourceUpdatedAt = Date.now();
        this.updatePrefs(next);
      }
    });
  }

  private chooseDanmakuArea(): void {
    promptAction.showActionMenu({
      title: '弹幕显示区域',
      buttons: [
        { text: '顶部 1/3', color: AppColors.textPrimary },
        { text: '半屏 (推荐)', color: AppColors.textPrimary },
        { text: '全屏区域', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const vals = [0.35, 0.55, 0.9];
        const next = LocalStore.getInstance().getPlaybackPreferences();
        next.danmakuAreaRatio = vals[data.index];
        next.sourceUpdatedAt = Date.now();
        this.updatePrefs(next);
      }
    });
  }

  private getDanmakuAreaLabel(): string {
    if (this.prefs.danmakuAreaRatio <= 0.4) return '顶部 1/3';
    if (this.prefs.danmakuAreaRatio >= 0.8) return '全屏区域';
    return '半屏';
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
            .fillColor(AppColors.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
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

            if (this.effectiveLayoutMode !== 'tv') {
              Row() {
                Column({ space: 4 }) {
                  Text('小窗播放（画中画）').fontSize(15).fontColor(AppColors.textPrimary)
                  Text(this.prefs.pictureInPicture ? '已开启，播放时支持悬浮小窗及切出应用自动进入小窗' : '关闭后播放器隐藏小窗入口且不自动开启画中画')
                    .fontSize(12)
                    .fontColor(AppColors.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.prefs.pictureInPicture })
                  .selectedColor(AppColors.hongguoRed)
                  .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('pictureInPicture', isOn)))
              }
              .width('100%')
              .padding(14)
              .backgroundColor(AppColors.bgCard)
            }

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
                Text('推荐/播放页上下滑动切集').fontSize(15).fontColor(AppColors.textPrimary)
                Text('关闭后可锁定当前剧集，防止误滑切换下一集').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.verticalEpisodeSwipe })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('verticalEpisodeSwipe', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)

            Row() {
              Column({ space: 4 }) {
                Text('静默连播下一集').fontSize(15).fontColor(AppColors.textPrimary)
                Text('自动连播切换时不弹出轻提示，减少遮挡').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.quietEpisodeAdvance })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('quietEpisodeAdvance', isOn)))
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)

            Row() {
              Column({ space: 4 }) {
                Text('云端进度同步失败提示').fontSize(15).fontColor(AppColors.textPrimary)
                Text('进度默认已保存在本机，关闭后云端同步未完成不再弹提示').fontSize(12).fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.prefs.cloudProgressFailureToast })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => this.updatePrefs(this.cloneWithFlag('cloudProgressFailureToast', isOn)))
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

          Text('弹幕显示样式')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')
            .margin({ top: 6 })

          Column({ space: 1 }) {
            Row() {
              Text('弹幕透明度').fontSize(15).fontColor(AppColors.textPrimary).layoutWeight(1)
              Text(`${Math.round(this.prefs.danmakuOpacity * 100)}% ›`).fontSize(13).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ topLeft: 12, topRight: 12 })
            .onClick(() => this.chooseDanmakuOpacity())

            Row() {
              Text('弹幕字号').fontSize(15).fontColor(AppColors.textPrimary).layoutWeight(1)
              Text(`${this.prefs.danmakuFontSize}px ›`).fontSize(13).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .onClick(() => this.chooseDanmakuSize())

            Row() {
              Text('显示区域').fontSize(15).fontColor(AppColors.textPrimary).layoutWeight(1)
              Text(`${this.getDanmakuAreaLabel()} ›`).fontSize(13).fontColor(AppColors.textSecondary)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius({ bottomLeft: 12, bottomRight: 12 })
            .onClick(() => this.chooseDanmakuArea())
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
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
