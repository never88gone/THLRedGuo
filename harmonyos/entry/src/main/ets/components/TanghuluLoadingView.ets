import { AppColors } from '../common/AppColors';

@Component
export struct TanghuluLoadingView {
  @Prop label: string = '正在加载短剧...';
  @State activeStep: number = 0;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.timerId = setInterval(() => {
      this.activeStep = (this.activeStep + 1) % 4;
    }, 240);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  @Builder
  Hawberry(index: number) {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width(this.activeStep === index ? 20 : 17)
        .height(this.activeStep === index ? 20 : 17)
        .borderRadius(10)
        .backgroundColor(index <= this.activeStep ? AppColors.hongguoRed : AppColors.bgElevated)
        .border({
          width: 1,
          color: index <= this.activeStep ? AppColors.hongguoGold : AppColors.whiteAlpha15
        })
        .shadow(index === this.activeStep ? { radius: 10, color: AppColors.hongguoRed } : { radius: 0, color: AppColors.transparent })

      Column()
        .width(4)
        .height(4)
        .borderRadius(2)
        .backgroundColor(index <= this.activeStep ? AppColors.whiteAlpha70 : AppColors.whiteAlpha15)
        .margin({ left: 4, top: 3 })
    }
    .width(22)
    .height(22)
  }

  build() {
    Column({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(2.5)
          .height(92)
          .borderRadius(1.25)
          .backgroundColor('#C8A464')

        Column({ space: 2 }) {
          this.Hawberry(0)
          this.Hawberry(1)
          this.Hawberry(2)
          this.Hawberry(3)
        }
        .margin({ bottom: 14 })
      }
      .width(36)
      .height(96)

      if (this.label) {
        Text(this.label)
          .fontSize(12)
          .fontColor(AppColors.textSecondary)
      }
    }
    .alignItems(HorizontalAlign.Center)
  }
}
