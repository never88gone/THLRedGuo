import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import {
  DISPLAY_MODE_AUTO,
  DISPLAY_MODE_MOBILE,
  DISPLAY_MODE_DESKTOP,
  DISPLAY_MODE_TV,
  LayoutConfig
} from '../../core/ui/LayoutConfig';

interface DisplayModeOption {
  key: string;
  title: string;
  subtitle: string;
}

@Entry
@Component
struct DisplayModePage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State selectedMode: string = DISPLAY_MODE_AUTO;

  private readonly options: DisplayModeOption[] = [
    {
      key: DISPLAY_MODE_AUTO,
      title: '自动识别设备 (推荐)',
      subtitle: '根据当前屏幕宽度、窗口比例及设备形态自动适配手机、平板、电脑或电视布局'
    },
    {
      key: DISPLAY_MODE_MOBILE,
      title: '手机竖屏版',
      subtitle: '采用底部导航栏与紧凑卡片网格，适合单手触控及竖屏浏览体验'
    },
    {
      key: DISPLAY_MODE_DESKTOP,
      title: '电脑 / 平板宽屏版',
      subtitle: '启用左侧边导航栏与多列海报瀑布流，适配键鼠滚轮及宽屏分栏播放'
    },
    {
      key: DISPLAY_MODE_TV,
      title: '电视大屏 / 遥控器版',
      subtitle: '放大焦点高亮与大尺寸海报网格，适配客厅大屏与方向键遥控操作'
    }
  ];

  aboutToAppear(): void {
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    this.selectedMode = LayoutConfig.normalizeDisplayMode(prefs.displayMode);
  }

  private async selectMode(modeKey: string): Promise<void> {
    if (this.selectedMode === modeKey) {
      return;
    }
    this.selectedMode = modeKey;
    const next = LocalStore.getInstance().getPlaybackPreferences();
    next.displayMode = modeKey;
    next.sourceUpdatedAt = Date.now();
    await LocalStore.getInstance().savePlaybackPreferences(next);
    LayoutConfig.syncAppStorageLayout(modeKey);
    promptAction.showToast({ message: `页面模式已切换为：${modeKey}` });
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

        Text('页面模式')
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
          Column({ space: 6 }) {
            Text('全平台界面呈现模式')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text('根据不同使用场景随时切换，支持在大屏电视遥控、桌面宽屏与移动手机间无缝流转。')
              .fontSize(12.5)
              .fontColor(AppColors.textSecondary)
              .lineHeight(18)
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)

          Text('选择界面呈现模式')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')

          ForEach(this.options, (item: DisplayModeOption) => {
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Text(item.title)
                  .fontSize(15)
                  .fontWeight(this.selectedMode === item.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(AppColors.textPrimary)
                Text(item.subtitle)
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
                  .lineHeight(17)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Column() {
                if (this.selectedMode === item.key) {
                  Text('✓')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColors.white)
                }
              }
              .width(22)
              .height(22)
              .borderRadius(11)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(this.selectedMode === item.key ? AppColors.hongguoRed : AppColors.transparent)
              .border({
                width: this.selectedMode === item.key ? 0 : 1.2,
                color: AppColors.textMuted
              })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
            .border({
              width: this.selectedMode === item.key ? 1.2 : 0,
              color: this.selectedMode === item.key ? AppColors.hongguoRed : AppColors.transparent
            })
            .onClick(() => {
              this.selectMode(item.key);
            })
          }, (item: DisplayModeOption) => item.key)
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
