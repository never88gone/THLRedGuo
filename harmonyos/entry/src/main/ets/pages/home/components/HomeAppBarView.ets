import router from '@ohos.router';
import { AppColors } from '../../../common/AppColors';

@Component
export struct HomeAppBarView {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop isSearchVisible: boolean = false;
  onToggleSearch: () => void = () => {};

  build() {
    Row() {
      Row({ space: 6 }) {
        Image($r('app.media.ic_movie_filter'))
          .width(18)
          .height(18)
          .fillColor(this.themeVersion >= 0 ? AppColors.hongguoRed : AppColors.hongguoRed)

        Text('官方免费短剧')
          .fontSize(16)
          .fontWeight(FontWeight.Bolder)
          .fontColor(AppColors.textPrimary)

        Image($r('app.media.ic_expand_more'))
          .width(18)
          .height(18)
          .fillColor(AppColors.textSecondary)
      }
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(AppColors.darkSurfaceHighest70)
      .borderRadius(12)
      .onClick(() => {
        router.pushUrl({ url: 'pages/settings/SourceSwitcherPage' });
      })

      Blank()

      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_rankings'))
            .width(20)
            .height(20)
            .fillColor(AppColors.textPrimary)
        }
        .backgroundColor(AppColors.transparent)
        .width(36)
        .height(36)
        .onClick(() => {
          router.pushUrl({ url: 'pages/rankings/RankingsPage' });
        })

        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_search'))
            .width(20)
            .height(20)
            .fillColor(this.isSearchVisible ? AppColors.hongguoRed : AppColors.textPrimary)
        }
        .backgroundColor(this.isSearchVisible ? AppColors.redAlpha15 : AppColors.transparent)
        .width(36)
        .height(36)
        .onClick(() => {
          this.onToggleSearch();
        })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 38, bottom: 10 })
    .backgroundColor(AppColors.bgDark)
  }
}
