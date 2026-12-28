import { AppColors } from '../../../common/AppColors';

function formatTime(ms: number): string {
  const totalSeconds = Math.max(0, Math.floor(ms / 1000));
  const m = Math.floor(totalSeconds / 60);
  const s = totalSeconds % 60;
  const mm = m < 10 ? `0${m}` : `${m}`;
  const ss = s < 10 ? `0${s}` : `${s}`;
  return `${mm}:${ss}`;
}

@Component
export struct PlayerControlsView {
  @Prop dramaTitle: string = '';
  @Prop currentEpisodeIndex: number = 1;
  @Prop isPlaying: boolean = false;
  @Prop isBuffering: boolean = false;
  @Prop isFullscreen: boolean = false;
  @Prop isAudioOnly: boolean = false;
  @Prop isOfflineMode: boolean = false;
  @Prop danmakuEnabled: boolean = true;
  @Prop showPiPButton: boolean = false;
  @Prop isPiPActive: boolean = false;
  @Prop qualityLabel: string = '1080P';
  @Prop speed: number = 1.0;
  @Prop currentPosition: number = 0;
  @Prop duration: number = 0;
  @State isSliderInteracting: boolean = false;
  @State sliderDraftMs: number = 0;

  onBack: () => void = () => {};
  onPrevious: () => void = () => {};
  onTogglePlay: () => void = () => {};
  onNext: () => void = () => {};
  onCycleSpeed: () => void = () => {};
  onCycleQuality: () => void = () => {};
  onToggleDanmaku: () => void = () => {};
  onToggleAudioOnly: () => void = () => {};
  onToggleFullscreen: () => void = () => {};
  onTogglePiP: () => void = () => {};
  onSeek: (val: number) => void = () => {};
  onOpenComments: () => void = () => {};

  build() {
    Column() {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(20)
            .height(20)
            .fillColor(AppColors.white)
        }
        .backgroundColor(AppColors.maskDark45)
        .border({ width: 0.8, color: AppColors.whiteAlpha20 })
        .width(36)
        .height(36)
        .onClick(() => {
          this.onBack();
        })

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.dramaTitle || '正在播放')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.isOfflineMode) {
              Text('离线')
                .fontSize(10)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(4)
            }
          }
          .width('100%')

          Text(`第 ${this.currentEpisodeIndex} 集${this.isAudioOnly ? ' · 听剧模式' : ''}`)
            .fontSize(11)
            .fontColor(AppColors.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.showPiPButton && !this.isAudioOnly) {
          Button() {
            Row({ space: 4 }) {
              Image($r('app.media.ic_pip'))
                .width(16)
                .height(16)
                .fillColor(this.isPiPActive ? AppColors.white : AppColors.white)
              Text(this.isPiPActive ? '还原' : '小窗')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.white)
            }
          }
          .backgroundColor(this.isPiPActive ? AppColors.hongguoRed : AppColors.maskDark45)
          .border({ width: 0.8, color: this.isPiPActive ? AppColors.hongguoRed : AppColors.whiteAlpha20 })
          .height(32)
          .padding({ left: 10, right: 10 })
          .borderRadius(16)
          .onClick(() => {
            this.onTogglePiP();
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.isFullscreen ? 14 : 38, bottom: 8 })
      .backgroundColor(AppColors.maskDark45)

      Blank()

      if (!this.isBuffering && !this.isAudioOnly) {
        Row({ space: 24 }) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_skip_previous'))
              .width(22)
              .height(22)
              .fillColor(AppColors.white)
          }
          .backgroundColor(AppColors.glassSurface)
          .border({ width: 1.0, color: AppColors.whiteAlpha25 })
          .width(42)
          .height(42)
          .shadow({ radius: 12, color: AppColors.maskDark50 })
          .onClick(() => {
            this.onPrevious();
          })

          Button({ type: ButtonType.Circle }) {
            Image(this.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play_arrow'))
              .width(30)
              .height(30)
              .fillColor(AppColors.white)
              .margin(this.isPlaying ? { left: 0 } : { left: 2 })
          }
          .backgroundColor(this.isPlaying ? AppColors.glassSurfaceStrong : AppColors.hongguoRed)
          .border({ width: 1.5, color: this.isPlaying ? AppColors.whiteAlpha35 : AppColors.whiteAlpha45 })
          .width(56)
          .height(56)
          .shadow({ radius: 18, color: this.isPlaying ? AppColors.maskDark65 : AppColors.redAlpha15 })
          .onClick(() => {
            this.onTogglePlay();
          })

          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_skip_next'))
              .width(22)
              .height(22)
              .fillColor(AppColors.white)
          }
          .backgroundColor(AppColors.glassSurface)
          .border({ width: 1.0, color: AppColors.whiteAlpha25 })
          .width(42)
          .height(42)
          .shadow({ radius: 12, color: AppColors.maskDark50 })
          .onClick(() => {
            this.onNext();
          })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }

      Blank()

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Button(this.isAudioOnly ? '视频' : '听剧')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isAudioOnly ? AppColors.hongguoGold : AppColors.white)
            .backgroundColor(AppColors.glassSurface)
            .border({ width: 0.8, color: this.isAudioOnly ? AppColors.hongguoGold : AppColors.whiteAlpha20 })
            .height(26)
            .padding({ left: 8, right: 8 })
            .borderRadius(13)
            .onClick(() => {
              this.onToggleAudioOnly();
            })

          if (!this.isOfflineMode) {
            Button(this.danmakuEnabled ? '弹幕开' : '弹幕关')
              .fontSize(11)
              .fontColor(this.danmakuEnabled ? AppColors.white : AppColors.textSecondary)
              .backgroundColor(AppColors.glassSurface)
              .border({ width: 0.8, color: AppColors.whiteAlpha20 })
              .height(26)
              .padding({ left: 8, right: 8 })
              .borderRadius(13)
              .onClick(() => {
                this.onToggleDanmaku();
              })
          }

          Blank()

          if (!this.isOfflineMode) {
            Button('评论')
              .fontSize(11)
              .fontColor(AppColors.white)
              .backgroundColor(AppColors.glassSurface)
              .border({ width: 0.8, color: AppColors.whiteAlpha20 })
              .height(26)
              .padding({ left: 8, right: 8 })
              .borderRadius(13)
              .onClick(() => {
                this.onOpenComments();
              })

            Button(this.qualityLabel)
              .fontSize(11)
              .fontColor(AppColors.white)
              .backgroundColor(AppColors.glassSurface)
              .border({ width: 0.8, color: AppColors.whiteAlpha20 })
              .height(26)
              .padding({ left: 8, right: 8 })
              .borderRadius(13)
              .onClick(() => {
                this.onCycleQuality();
              })
          }

          Button(`${this.speed}x`)
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.glassSurface)
            .border({ width: 0.8, color: AppColors.whiteAlpha20 })
            .height(26)
            .padding({ left: 8, right: 8 })
            .borderRadius(13)
            .onClick(() => {
              this.onCycleSpeed();
            })

          Button({ type: ButtonType.Circle }) {
            Image(this.isFullscreen ? $r('app.media.ic_fullscreen_exit') : $r('app.media.ic_fullscreen'))
              .width(18)
              .height(18)
              .fillColor(AppColors.white)
          }
          .backgroundColor(AppColors.glassSurface)
          .border({ width: 0.8, color: AppColors.whiteAlpha20 })
          .width(34)
          .height(34)
          .onClick(() => {
            this.onToggleFullscreen();
          })
        }
        .width('100%')
        .padding({ left: 12, right: 12 })

        Row({ space: 8 }) {
          Text(formatTime(this.isSliderInteracting ? this.sliderDraftMs : this.currentPosition))
            .fontSize(11)
            .fontColor(AppColors.white)
            .width(40)
            .textAlign(TextAlign.End)

          Slider({
            value: this.isSliderInteracting ? this.sliderDraftMs : this.currentPosition,
            min: 0,
            max: Math.max(1, this.duration),
            style: SliderStyle.OutSet
          })
            .blockColor(AppColors.hongguoRed)
            .trackColor(AppColors.whiteAlpha25)
            .selectedColor(AppColors.hongguoRed)
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                this.isSliderInteracting = true;
                this.sliderDraftMs = value;
              } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.isSliderInteracting = false;
                this.sliderDraftMs = value;
                this.onSeek(value);
              }
            })

          Text(formatTime(this.duration))
            .fontSize(11)
            .fontColor(AppColors.whiteAlpha70)
            .width(40)
        }
        .width('100%')
        .padding({ left: 14, right: 14, bottom: 8 })
      }
      .width('100%')
      .backgroundColor(AppColors.maskDark45)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
