import { AppColors } from '../../../common/AppColors';
import { AppDimensions } from '../../../common/AppDimensions';
import { DramaItem, getDramaContentTypeLabel } from '../../../models/Drama';

@Component
export struct HomeDramaCardView {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @Prop drama: DramaItem = { id: '', title: '', coverUrl: '', remarks: '' };
  onDramaClick: (drama: DramaItem) => void = () => {};

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(this.drama.coverUrl)
          .width('100%')
          .height('100%')
          .borderRadius(AppDimensions.radiusMd)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.themeVersion >= 0 ? AppColors.bgCardHover : AppColors.bgCardHover)

        if (this.drama.releaseStatus === 'upcoming') {
          Text('待上线')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(AppColors.hongguoRed)
            .borderRadius({ topLeft: AppDimensions.radiusMd, bottomRight: 6 })
            .position({ x: 0, y: 0 })
        } else if (getDramaContentTypeLabel(this.drama)) {
          Text(getDramaContentTypeLabel(this.drama))
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.drama.contentType === 1003 ? AppColors.hongguoGold : AppColors.white)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor('rgba(0, 0, 0, 0.72)')
            .border({
              width: 0.8,
              color: this.drama.contentType === 1003 ? AppColors.hongguoAmber : AppColors.info
            })
            .borderRadius(6)
            .position({ x: 6, y: 6 })
        }

        if (this.drama.remarks) {
          Text(this.drama.remarks)
            .fontSize(10)
            .fontColor(AppColors.white)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(AppColors.maskDark65)
            .borderRadius({ topLeft: 4, bottomRight: AppDimensions.radiusMd })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .aspectRatio(0.72)

      Text(this.drama.title)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 6, bottom: 2 })
        .width('100%')

      if (this.drama.heat || this.drama.intro) {
        Text(this.drama.heat ? this.drama.heat : (this.drama.intro || ''))
          .fontSize(11)
          .fontColor(this.drama.releaseStatus === 'upcoming' ? AppColors.hongguoGold : AppColors.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .onClick(() => {
      this.onDramaClick(this.drama);
    })
  }
}
