import { AppColors } from '../common/AppColors';
import { PrivacyLockService } from '../core/privacy/PrivacyLockService';
import { LocalStore } from '../core/store/LocalStore';
import { LayoutConfig } from '../core/ui/LayoutConfig';
import { AppTheme } from '../core/ui/AppTheme';
import { HomePage } from './home/HomePage';
import { VideoFeedPage } from './feed/VideoFeedPage';
import { AccountPage } from './account/AccountPage';
import { DownloadsPage } from './downloads/DownloadsPage';
import { SettingsPage } from './settings/SettingsPage';

@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  @StorageProp('isPrivacyLocked') isPrivacyLocked: boolean = false;
  @StorageProp('isAppForeground') isAppForeground: boolean = true;
  @StorageProp('hideInRecentsEnabled') hideInRecentsEnabled: boolean = false;
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State unlockPin: string = '';
  @State unlockError: string = '';
  private controller: TabsController = new TabsController();

  aboutToAppear(): void {
    AppStorage.setOrCreate<number>('activeMainTab', 0);
    AppStorage.setOrCreate<boolean>('isIndexVisible', true);
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    LayoutConfig.syncAppStorageLayout(prefs.displayMode);
    AppTheme.apply(prefs.themeMode);
  }

  onPageShow(): void {
    AppStorage.setOrCreate<boolean>('isIndexVisible', true);
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    LayoutConfig.syncAppStorageLayout(prefs.displayMode);
    AppTheme.apply(prefs.themeMode);
  }

  onPageHide(): void {
    AppStorage.setOrCreate<boolean>('isIndexVisible', false);
  }

  private isWideRail(): boolean {
    return this.effectiveLayoutMode === 'desktop' || this.effectiveLayoutMode === 'tv';
  }

  private selectTab(index: number): void {
    this.currentIndex = index;
    AppStorage.setOrCreate<number>('activeMainTab', index);
    this.controller.changeIndex(index);
  }

  private async tryUnlock(): Promise<void> {
    if (this.unlockPin.length < 4) {
      this.unlockError = '请输入完整的 4-6 位数字密码';
      return;
    }
    const ok = await PrivacyLockService.getInstance().unlockWithPin(this.unlockPin);
    if (ok) {
      this.unlockPin = '';
      this.unlockError = '';
    } else {
      this.unlockPin = '';
      this.unlockError = '密码验证失败，请重新输入';
    }
  }

  private pushDigit(digit: string): void {
    if (this.unlockPin.length >= 6) return;
    this.unlockPin += digit;
    this.unlockError = '';
    if (this.unlockPin.length >= 4) {
      PrivacyLockService.getInstance().unlockWithPin(this.unlockPin).then((ok: boolean) => {
        if (ok) {
          this.unlockPin = '';
          this.unlockError = '';
        }
      });
    }
  }

  @Builder
  KeypadButton(label: string, onTap: () => void) {
    Button(label)
      .width(72)
      .height(54)
      .fontSize(20)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppColors.textPrimary)
      .backgroundColor(AppColors.bgCard)
      .borderRadius(27)
      .onClick(() => {
        onTap();
      })
  }

  @Builder
  TabBuilder(title: string, index: number, defaultIcon: Resource, activeIcon: Resource) {
    Column({ space: 3 }) {
      Image(this.currentIndex === index ? activeIcon : defaultIcon)
        .width(this.currentIndex === index ? 24 : 22)
        .height(this.currentIndex === index ? 24 : 22)
        .fillColor(this.currentIndex === index ? AppColors.hongguoRed : AppColors.textSecondaryDark)

      Text(title)
        .fontSize(11)
        .fontWeight(this.currentIndex === index ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.currentIndex === index ? AppColors.hongguoRed : AppColors.textSecondaryDark)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppColors.bottomNavBg)
  }

  @Builder
  SideRailItem(title: string, index: number, defaultIcon: Resource, activeIcon: Resource) {
    Column({ space: 4 }) {
      Image(this.currentIndex === index ? activeIcon : defaultIcon)
        .width(22)
        .height(22)
        .fillColor(this.currentIndex === index ? AppColors.hongguoRed : AppColors.textSecondaryDark)

      Text(title)
        .fontSize(this.effectiveLayoutMode === 'tv' ? 13 : 11.5)
        .fontWeight(this.currentIndex === index ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.currentIndex === index ? AppColors.hongguoRed : AppColors.textSecondaryDark)
    }
    .width(68)
    .height(58)
    .justifyContent(FlexAlign.Center)
    .borderRadius(14)
    .backgroundColor(this.currentIndex === index ? AppColors.hongguoRedAlpha15 : AppColors.transparent)
    .border({
      width: this.currentIndex === index ? 1 : 0,
      color: AppColors.hongguoRedAlpha20
    })
    .onClick(() => {
      this.selectTab(index);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        if (this.isWideRail()) {
          Scroll() {
            Column({ space: 6 }) {
              Column({ space: 4 }) {
                Image($r('app.media.app_icon'))
                  .width(34)
                  .height(34)
                  .borderRadius(10)
                Text(this.effectiveLayoutMode === 'tv' ? 'TV版' : '桌面版')
                  .fontSize(10)
                  .fontColor(AppColors.textSecondary)
              }
              .padding({ top: 14, bottom: 6 })

              this.SideRailItem('发现', 0, $r('app.media.nav_explore'), $r('app.media.nav_explore_active'))
              this.SideRailItem('推荐', 1, $r('app.media.nav_recommend'), $r('app.media.nav_recommend_active'))
              this.SideRailItem('我的', 2, $r('app.media.nav_account'), $r('app.media.nav_account'))
              this.SideRailItem('下载', 3, $r('app.media.nav_download'), $r('app.media.nav_download_active'))
              this.SideRailItem('设置', 4, $r('app.media.nav_settings'), $r('app.media.nav_settings'))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ bottom: 12 })
          }
          .scrollBar(BarState.Off)
          .width(this.effectiveLayoutMode === 'tv' ? 92 : 82)
          .height('100%')
          .align(Alignment.Top)
          .backgroundColor(this.themeVersion >= 0 ? AppColors.bottomNavBg : AppColors.bottomNavBg)
          .border({ width: { right: 0.8 }, color: AppColors.bottomNavBorder })
        }

        Column() {
          Tabs({ barPosition: BarPosition.End, controller: this.controller }) {
            TabContent() {
              HomePage()
            }
            .tabBar(this.TabBuilder('发现', 0, $r('app.media.nav_explore'), $r('app.media.nav_explore_active')))

            TabContent() {
              VideoFeedPage()
            }
            .tabBar(this.TabBuilder('推荐', 1, $r('app.media.nav_recommend'), $r('app.media.nav_recommend_active')))

            TabContent() {
              AccountPage()
            }
            .tabBar(this.TabBuilder('我的', 2, $r('app.media.nav_account'), $r('app.media.nav_account')))

            TabContent() {
              DownloadsPage()
            }
            .tabBar(this.TabBuilder('下载', 3, $r('app.media.nav_download'), $r('app.media.nav_download_active')))

            TabContent() {
              SettingsPage()
            }
            .tabBar(this.TabBuilder('设置', 4, $r('app.media.nav_settings'), $r('app.media.nav_settings')))
          }
          .barHeight(this.isWideRail() ? 0 : 66)
          .barBackgroundColor(this.themeVersion >= 0 ? AppColors.bottomNavBg : AppColors.bottomNavBg)
          .scrollable(false)
          .animationDuration(200)
          .onChange((index: number) => {
            this.currentIndex = index;
            AppStorage.setOrCreate<number>('activeMainTab', index);
          })
        }
        .layoutWeight(1)
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const w = Number(newVal.width || 0);
        const h = Number(newVal.height || 0);
        if (w > 0 && h > 0) {
          const prefs = LocalStore.getInstance().getPlaybackPreferences();
          LayoutConfig.syncAppStorageLayout(prefs.displayMode, w, h);
        }
      })

      if (this.hideInRecentsEnabled && !this.isAppForeground && !this.isPrivacyLocked) {
        Column({ space: 10 }) {
          Text('糖葫芦Haw')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)
          Text('已启用后台隐私保护')
            .fontSize(13)
            .fontColor(AppColors.textSecondary)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppColors.bgDark)
      }

      if (this.isPrivacyLocked) {
        Column({ space: 20 }) {
          Column({ space: 8 }) {
            Text('应用已锁定')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text('请输入 4-6 位数字隐私密码解锁')
              .fontSize(13)
              .fontColor(AppColors.textSecondary)
          }
          .alignItems(HorizontalAlign.Center)

          Row({ space: 12 }) {
            ForEach([0, 1, 2, 3, 4, 5], (idx: number) => {
              Column()
                .width(14)
                .height(14)
                .borderRadius(7)
                .backgroundColor(idx < this.unlockPin.length ? AppColors.hongguoRed : AppColors.whiteAlpha20)
            }, (idx: number) => `pin_dot_${idx}`)
          }
          .padding({ top: 6, bottom: 6 })

          if (this.unlockError) {
            Text(this.unlockError)
              .fontSize(12.5)
              .fontColor(AppColors.error)
          }

          Column({ space: 12 }) {
            Row({ space: 16 }) {
              this.KeypadButton('1', () => this.pushDigit('1'))
              this.KeypadButton('2', () => this.pushDigit('2'))
              this.KeypadButton('3', () => this.pushDigit('3'))
            }
            Row({ space: 16 }) {
              this.KeypadButton('4', () => this.pushDigit('4'))
              this.KeypadButton('5', () => this.pushDigit('5'))
              this.KeypadButton('6', () => this.pushDigit('6'))
            }
            Row({ space: 16 }) {
              this.KeypadButton('7', () => this.pushDigit('7'))
              this.KeypadButton('8', () => this.pushDigit('8'))
              this.KeypadButton('9', () => this.pushDigit('9'))
            }
            Row({ space: 16 }) {
              Button('删除')
                .width(72)
                .height(54)
                .fontSize(14)
                .fontColor(AppColors.textSecondary)
                .backgroundColor(AppColors.transparent)
                .onClick(() => {
                  if (this.unlockPin.length > 0) {
                    this.unlockPin = this.unlockPin.slice(0, this.unlockPin.length - 1);
                    this.unlockError = '';
                  }
                })
              this.KeypadButton('0', () => this.pushDigit('0'))
              Button('解锁')
                .width(72)
                .height(54)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .borderRadius(27)
                .onClick(() => {
                  this.tryUnlock();
                })
            }
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppColors.bgDark)
      }
    }
    .width('100%')
    .height('100%')
  }
}
