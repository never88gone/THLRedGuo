import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { QRLoginState } from '../../models/Account';
import { AccountService } from '../../core/account/AccountService';

@Entry
@Component
export struct LoginPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State selectedTab: number = 0;
  @State qrState: QRLoginState | null = null;
  @State isLoadingQr: boolean = false;
  @State qrHint: string = '使用红果短剧 App 扫描下方二维码';
  private pollTimer: number = -1;

  @State phoneNumber: string = '';
  @State smsCode: string = '';
  @State countdown: number = 0;
  @State isSubmitting: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.refreshQrCode();
  }

  aboutToDisappear(): void {
    this.stopPolling();
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  stopPolling(): void {
    if (this.pollTimer !== -1) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  startPolling(): void {
    this.stopPolling();
    this.pollTimer = setInterval(async () => {
      if (this.qrState && this.qrState.token && this.qrState.status !== 'expired') {
        const status = await AccountService.getInstance().checkQrStatus(this.qrState.token);
        if (status === 'confirmed') {
          this.stopPolling();
          promptAction.showToast({ message: '登录成功！' });
          router.back();
        } else if (status === 'scanned') {
          this.qrHint = '已扫码，请在手机红果 App 上确认登录';
          this.qrState = {
            token: this.qrState.token,
            qrCodeUrl: this.qrState.qrCodeUrl,
            status: 'scanned'
          };
        } else if (status === 'expired') {
          this.stopPolling();
          this.qrHint = '二维码已过期，请点击刷新';
          this.qrState = {
            token: this.qrState.token,
            qrCodeUrl: this.qrState.qrCodeUrl,
            status: 'expired'
          };
        }
      }
    }, 2200);
  }

  async refreshQrCode(): Promise<void> {
    this.stopPolling();
    this.isLoadingQr = true;
    this.qrHint = '正在获取官方安全二维码...';
    try {
      const state = await AccountService.getInstance().requestQrCode();
      this.qrState = state;
      if (state.token && state.qrCodeUrl) {
        this.qrHint = '使用红果短剧 App 扫描下方二维码';
        this.startPolling();
      } else {
        this.qrHint = '获取二维码失败，请点击重试';
      }
    } catch (_) {
      this.qrHint = '获取二维码失败，请检查网络';
      promptAction.showToast({ message: '获取二维码失败' });
    }
    this.isLoadingQr = false;
  }

  async sendSmsCode(): Promise<void> {
    if (this.countdown > 0 || this.isSubmitting) return;
    if (!/^1\d{10}$/.test(this.phoneNumber.trim())) {
      promptAction.showToast({ message: '请输入正确的11位手机号' });
      return;
    }

    this.isSubmitting = true;
    try {
      const res = await AccountService.getInstance().sendSmsCode(this.phoneNumber.trim());
      promptAction.showToast({ message: res.message });
      if (res.ok) {
        this.countdown = res.retryAfter > 0 ? res.retryAfter : 60;
        if (this.timer !== -1) clearInterval(this.timer);
        this.timer = setInterval(() => {
          this.countdown--;
          if (this.countdown <= 0) {
            clearInterval(this.timer);
            this.timer = -1;
          }
        }, 1000);
      }
    } finally {
      this.isSubmitting = false;
    }
  }

  async doPhoneLogin(): Promise<void> {
    if (this.isSubmitting) return;
    if (!/^1\d{10}$/.test(this.phoneNumber.trim())) {
      promptAction.showToast({ message: '请输入正确的11位手机号' });
      return;
    }
    if (!this.smsCode.trim()) {
      promptAction.showToast({ message: '请输入短信验证码' });
      return;
    }

    this.isSubmitting = true;
    try {
      const res = await AccountService.getInstance().loginWithPhone(
        this.phoneNumber.trim(),
        this.smsCode.trim()
      );
      promptAction.showToast({ message: res.message });
      if (res.ok) {
        router.back();
      }
    } finally {
      this.isSubmitting = false;
    }
  }

  build() {
    Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(22)
            .height(22)
            .fillColor(AppColors.textPrimary)
        }
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .width(36)
        .height(36)
        .onClick(() => {
          router.back();
        })

        Blank()

        Text('登录官方账号')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)

        Blank()

        Row().width(40).height(40)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Row() {
        Button('扫码登录')
          .layoutWeight(1)
          .fontSize(14)
          .fontWeight(this.selectedTab === 0 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.selectedTab === 0 ? AppColors.hongguoRed : AppColors.textSecondary)
          .backgroundColor(AppColors.transparent)
          .onClick(() => {
            this.selectedTab = 0;
          })

        Button('短信登录')
          .layoutWeight(1)
          .fontSize(14)
          .fontWeight(this.selectedTab === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.selectedTab === 1 ? AppColors.hongguoRed : AppColors.textSecondary)
          .backgroundColor(AppColors.transparent)
          .onClick(() => {
            this.selectedTab = 1;
          })
      }
      .width('80%')
      .margin({ top: 12, bottom: 20 })
      .border({ width: { bottom: 1 }, color: AppColors.divider })

      if (this.selectedTab === 0) {
        Column({ space: 16 }) {
          Text(this.qrHint)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.qrState?.status === 'scanned' ? AppColors.success : AppColors.textPrimary)

          Column() {
            if (this.isLoadingQr) {
              LoadingProgress()
                .width(48)
                .height(48)
                .color(AppColors.hongguoRed)
            } else if (this.qrState && this.qrState.qrCodeUrl) {
              Stack({ alignContent: Alignment.Center }) {
                QRCode(this.qrState.qrCodeUrl)
                  .width(184)
                  .height(184)
                  .color(AppColors.black)
                  .backgroundColor(AppColors.white)
                  .padding(8)
                  .borderRadius(AppDimensions.radiusMd)

                if (this.qrState.status === 'expired') {
                  Column({ space: 8 }) {
                    Text('二维码已过期')
                      .fontSize(14)
                      .fontColor(AppColors.white)
                    Button('点击刷新')
                      .fontSize(12)
                      .fontColor(AppColors.white)
                      .backgroundColor(AppColors.hongguoRed)
                      .height(30)
                      .onClick(() => {
                        this.refreshQrCode();
                      })
                  }
                  .width(184)
                  .height(184)
                  .backgroundColor(AppColors.maskDark80)
                  .borderRadius(AppDimensions.radiusMd)
                  .justifyContent(FlexAlign.Center)
                }
              }
            } else {
              Column({ space: 8 }) {
                Text('二维码加载失败')
                  .fontSize(14)
                  .fontColor(AppColors.textSecondary)
                Button('点击重试')
                  .fontSize(12)
                  .fontColor(AppColors.hongguoRed)
                  .backgroundColor(AppColors.transparent)
                  .onClick(() => {
                    this.refreshQrCode();
                  })
              }
              .width(184)
              .height(184)
              .justifyContent(FlexAlign.Center)
            }
          }
          .width(216)
          .height(216)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusLg)
          .justifyContent(FlexAlign.Center)

          Button('刷新二维码')
            .fontSize(12.5)
            .fontColor(AppColors.textSecondary)
            .backgroundColor(AppColors.bgCard)
            .height(34)
            .padding({ left: 18, right: 18 })
            .borderRadius(17)
            .onClick(() => {
              this.refreshQrCode();
            })

          Text('登录凭据仅保存在本机安全存储中，绝不上传至任何第三方服务器')
            .fontSize(11)
            .fontColor(AppColors.textMuted)
            .textAlign(TextAlign.Center)
            .margin({ top: 8 })
        }
        .width('100%')
        .padding(AppDimensions.paddingLg)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Column({ space: 16 }) {
          Row({ space: 8 }) {
            Text('+86')
              .fontSize(14)
              .fontColor(AppColors.textSecondary)
              .padding({ left: 12, right: 6 })

            TextInput({ placeholder: '请输入11位手机号', text: this.phoneNumber })
              .placeholderColor(AppColors.textMuted)
              .fontSize(14)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.transparent)
              .type(InputType.PhoneNumber)
              .layoutWeight(1)
              .onChange((v: string) => {
                this.phoneNumber = v;
              })
          }
          .width('100%')
          .height(48)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)

          Row({ space: 8 }) {
            TextInput({ placeholder: '请输入短信验证码', text: this.smsCode })
              .placeholderColor(AppColors.textMuted)
              .fontSize(14)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.transparent)
              .type(InputType.Number)
              .layoutWeight(1)
              .padding({ left: 12 })
              .onChange((v: string) => {
                this.smsCode = v;
              })

            Button(this.countdown > 0 ? `${this.countdown}s` : '获取验证码')
              .fontSize(12)
              .fontColor(this.countdown > 0 ? AppColors.textMuted : AppColors.hongguoRed)
              .backgroundColor(AppColors.transparent)
              .enabled(this.countdown === 0 && !this.isSubmitting)
              .onClick(() => {
                this.sendSmsCode();
              })
          }
          .width('100%')
          .height(48)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)

          Button(this.isSubmitting ? '处理中...' : '登录')
            .width('100%')
            .height(46)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.white)
            .backgroundColor(AppColors.hongguoRed)
            .borderRadius(23)
            .enabled(!this.isSubmitting)
            .onClick(() => {
              this.doPhoneLogin();
            })

          Text('如上游触发安全人机验证，推荐切换「扫码登录」完成快捷授权。')
            .fontSize(11.5)
            .fontColor(AppColors.textMuted)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding(AppDimensions.paddingLg)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
