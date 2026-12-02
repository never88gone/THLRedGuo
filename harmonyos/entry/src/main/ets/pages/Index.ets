import { AppColors } from '../common/AppColors';
import { HomePage } from './home/HomePage';
import { VideoFeedPage } from './feed/VideoFeedPage';
import { AccountPage } from './account/AccountPage';
import { DownloadsPage } from './downloads/DownloadsPage';
import { SettingsPage } from './settings/SettingsPage';

@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  private controller: TabsController = new TabsController();

  aboutToAppear(): void {
    AppStorage.setOrCreate<number>('activeMainTab', 0);
    AppStorage.setOrCreate<boolean>('isIndexVisible', true);
  }

  onPageShow(): void {
    AppStorage.setOrCreate<boolean>('isIndexVisible', true);
  }

  onPageHide(): void {
    AppStorage.setOrCreate<boolean>('isIndexVisible', false);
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

  build() {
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
      .barHeight(66)
      .barBackgroundColor(AppColors.bottomNavBg)
      .animationDuration(200)
      .onChange((index: number) => {
        this.currentIndex = index;
        AppStorage.setOrCreate<number>('activeMainTab', index);
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bgDark)
  }
}
