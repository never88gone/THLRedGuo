import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import {
  AppTheme,
  THEME_DARK,
  THEME_LIGHT,
  THEME_SYSTEM,
  THEME_BRAND
} from '../../core/ui/AppTheme';

interface ThemeOption {
  key: string;
  title: string;
  subtitle: string;
  previewColor: string;
}

@Entry
@Component
struct ThemeSettingsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State selectedTheme: string = THEME_DARK;

  private readonly options: ThemeOption[] = [
    {
      key: THEME_SYSTEM,
      title: '跟随系统深浅色',
      subtitle: '随设备的深色或浅色系统外观自动切换界面视觉主题',
      previewColor: '#6B7280'
    },
    {
      key: THEME_DARK,
      title: '深色模式 (暗黑质感)',
      subtitle: '沉浸式暗黑背景，适合夜晚观剧，柔和护眼防眩光',
      previewColor: '#161619'
    },
    {
      key: THEME_LIGHT,
      title: '浅色模式 (明亮清新)',
      subtitle: '清爽明亮界面，适合白天或明亮环境下浏览与筛选短剧',
      previewColor: '#F4F5F7'
    },
    {
      key: THEME_BRAND,
      title: '红果品牌红主题',
      subtitle: '深邃暗红质感氛围，专为短剧追番场景打造的经典品牌配色',
      previewColor: '#D90922'
    }
  ];

  aboutToAppear(): void {
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    this.selectedTheme = prefs.themeMode || THEME_DARK;
  }

  private async selectTheme(themeKey: string): Promise<void> {
    if (this.selectedTheme === themeKey) {
      return;
    }
    this.selectedTheme = themeKey;
    const next = LocalStore.getInstance().getPlaybackPreferences();
    next.themeMode = themeKey;
    next.sourceUpdatedAt = Date.now();
    await LocalStore.getInstance().savePlaybackPreferences(next);
    AppTheme.apply(themeKey, true);
    promptAction.showToast({ message: `主题已应用：${themeKey}` });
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

        Text('外观与主题')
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
          Text('主题模式')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')

          ForEach(this.options, (item: ThemeOption) => {
            Row({ space: 12 }) {
              Column()
                .width(28)
                .height(28)
                .borderRadius(14)
                .backgroundColor(item.previewColor)
                .border({ width: 1, color: AppColors.divider })

              Column({ space: 4 }) {
                Text(item.title)
                  .fontSize(15)
                  .fontWeight(this.selectedTheme === item.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(AppColors.textPrimary)
                Text(item.subtitle)
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
                  .lineHeight(17)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Column() {
                if (this.selectedTheme === item.key) {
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
              .backgroundColor(this.selectedTheme === item.key ? AppColors.hongguoRed : AppColors.transparent)
              .border({
                width: this.selectedTheme === item.key ? 0 : 1.2,
                color: AppColors.textMuted
              })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
            .border({
              width: this.selectedTheme === item.key ? 1.2 : 0,
              color: this.selectedTheme === item.key ? AppColors.hongguoRed : AppColors.transparent
            })
            .onClick(() => {
              this.selectTheme(item.key);
            })
          }, (item: ThemeOption) => item.key)

          Text('品牌色彩')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.hongguoRed)
            .width('100%')
            .margin({ top: 4 })

          Row({ space: 12 }) {
            Column()
              .width(26)
              .height(26)
              .borderRadius(13)
              .backgroundColor(AppColors.hongguoRed)

            Column({ space: 4 }) {
              Text('品牌视觉色')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.textPrimary)
              Text('经典活力红 · 专为短剧打造的沉浸式主题强调色')
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text('✓')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.hongguoRed)
          }
          .width('100%')
          .padding(14)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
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
