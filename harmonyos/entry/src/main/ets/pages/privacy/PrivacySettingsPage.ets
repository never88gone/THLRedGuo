import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore } from '../../core/store/LocalStore';
import { PrivacyLockService } from '../../core/privacy/PrivacyLockService';

type PinModalMode = '' | 'setup_new' | 'setup_confirm' | 'verify_disable' | 'verify_old' | 'change_new' | 'change_confirm';

@Entry
@Component
struct PrivacySettingsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State privacyLockEnabled: boolean = false;
  @State hasPinConfigured: boolean = false;
  @State hideInRecents: boolean = true;
  @State lockOnBackground: boolean = true;
  @State pinModalMode: PinModalMode = '';
  @State pinInput: string = '';
  @State firstPinDraft: string = '';
  @State pinPromptError: string = '';

  aboutToAppear(): void {
    this.syncFromService();
  }

  onPageShow(): void {
    this.syncFromService();
  }

  private async syncFromService(): Promise<void> {
    const cfg = PrivacyLockService.getInstance().getConfig();
    this.privacyLockEnabled = cfg.enabled;
    this.hasPinConfigured = cfg.pinHash.length > 0;
    this.hideInRecents = cfg.hideInRecents;
    this.lockOnBackground = cfg.lockOnBackground;
  }

  private getModalTitle(): string {
    if (this.pinModalMode === 'setup_new' || this.pinModalMode === 'change_new') return '设置 4-6 位数字隐私锁';
    if (this.pinModalMode === 'setup_confirm' || this.pinModalMode === 'change_confirm') return '请再次输入以确认密码';
    if (this.pinModalMode === 'verify_disable') return '输入当前隐私密码以关闭锁';
    if (this.pinModalMode === 'verify_old') return '验证当前隐私密码';
    return '';
  }

  private handleTogglePrivacyLock(isOn: boolean): void {
    if (isOn === this.privacyLockEnabled) return;
    if (isOn) {
      this.pinInput = '';
      this.firstPinDraft = '';
      this.pinPromptError = '';
      this.pinModalMode = 'setup_new';
    } else {
      this.pinInput = '';
      this.pinPromptError = '';
      this.pinModalMode = 'verify_disable';
    }
  }

  private startChangePin(): void {
    this.pinInput = '';
    this.firstPinDraft = '';
    this.pinPromptError = '';
    this.pinModalMode = this.hasPinConfigured ? 'verify_old' : 'setup_new';
  }

  private async submitPinDraft(): Promise<void> {
    const pin = this.pinInput.trim();
    if (pin.length < 4 || pin.length > 6 || !/^\d+$/.test(pin)) {
      this.pinPromptError = '请输入 4 到 6 位纯数字密码';
      return;
    }

    if (this.pinModalMode === 'setup_new' || this.pinModalMode === 'change_new') {
      this.firstPinDraft = pin;
      this.pinInput = '';
      this.pinPromptError = '';
      this.pinModalMode = this.pinModalMode === 'setup_new' ? 'setup_confirm' : 'change_confirm';
      return;
    }

    if (this.pinModalMode === 'setup_confirm' || this.pinModalMode === 'change_confirm') {
      if (pin !== this.firstPinDraft) {
        this.pinPromptError = '两次输入的密码不一致，请重试';
        this.pinInput = '';
        return;
      }
      await PrivacyLockService.getInstance().setPinAndEnable(pin);
      this.pinModalMode = '';
      this.pinInput = '';
      this.firstPinDraft = '';
      this.pinPromptError = '';
      await this.syncFromService();
      promptAction.showToast({ message: '隐私数字锁已设置并启用' });
      return;
    }

    if (this.pinModalMode === 'verify_disable') {
      const ok = await PrivacyLockService.getInstance().verifyPin(pin);
      if (!ok) {
        this.pinPromptError = '密码错误，无法关闭隐私锁';
        this.pinInput = '';
        return;
      }
      await PrivacyLockService.getInstance().disableLock();
      this.pinModalMode = '';
      this.pinInput = '';
      this.pinPromptError = '';
      await this.syncFromService();
      promptAction.showToast({ message: '隐私锁已验证关闭' });
      return;
    }

    if (this.pinModalMode === 'verify_old') {
      const ok = await PrivacyLockService.getInstance().verifyPin(pin);
      if (!ok) {
        this.pinPromptError = '原密码错误，请重新输入';
        this.pinInput = '';
        return;
      }
      this.pinInput = '';
      this.pinPromptError = '';
      this.pinModalMode = 'change_new';
    }
  }

  private async handleToggleHideInRecents(isOn: boolean): Promise<void> {
    this.hideInRecents = isOn;
    await PrivacyLockService.getInstance().updateOptions(isOn, this.lockOnBackground);
    promptAction.showToast({
      message: isOn ? '已启用多任务后台隐私模糊防护' : '已关闭多任务隐私防护'
    });
  }

  private async handleToggleLockOnBackground(isOn: boolean): Promise<void> {
    this.lockOnBackground = isOn;
    await PrivacyLockService.getInstance().updateOptions(this.hideInRecents, isOn);
  }

  private clearHistoryData(): void {
    promptAction.showDialog({
      title: '清除历史数据',
      message: '确定要清除所有本地观看进度与搜索历史吗？',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '确认清除', color: AppColors.hongguoRed }
      ]
    }, async (err, data) => {
      if (!err && data.index === 1) {
        await LocalStore.getInstance().clearAllHistory();
        promptAction.showToast({ message: '本地历史记录已清空' });
      }
    });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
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

          Text('应用锁与隐私保护')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)
            .margin({ left: 12 })

          Blank()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 38, bottom: 12 })

        Scroll() {
          Column({ space: 16 }) {
            Column({ space: 12 }) {
              Row() {
                Column({ space: 4 }) {
                  Text('启用数字隐私锁')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColors.textPrimary)

                  Text(this.privacyLockEnabled ? '已设置 4-6 位 SHA-256 加密数字锁' : '开启后进入应用及切回前台需验证密码')
                    .fontSize(12)
                    .fontColor(AppColors.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.privacyLockEnabled })
                  .selectedColor(AppColors.hongguoRed)
                  .onChange((isOn: boolean) => {
                    this.handleTogglePrivacyLock(isOn);
                  })
              }
              .width('100%')

              if (this.privacyLockEnabled) {
                Divider()
                  .color(AppColors.divider)
                  .height(1)

                Row() {
                  Text('修改隐私锁密码')
                    .fontSize(14)
                    .fontColor(AppColors.textPrimary)

                  Blank()

                  Button('修改密码')
                    .fontSize(12)
                    .fontColor(AppColors.hongguoRed)
                    .backgroundColor(AppColors.hongguoRedAlpha10)
                    .border({ width: 0.8, color: AppColors.hongguoRedAlpha20 })
                    .borderRadius(14)
                    .height(28)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => {
                      this.startChangePin();
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(AppDimensions.paddingMd)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)

            Column({ space: 12 }) {
              Text('系统级隐私窗口防护')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)

              Row() {
                Column({ space: 2 }) {
                  Text('多任务列表隐私遮罩与防截屏')
                    .fontSize(14)
                    .fontColor(AppColors.textPrimary)
                  Text('调用系统 setWindowPrivacyMode，后台切换时自动隐藏内容')
                    .fontSize(12)
                    .fontColor(AppColors.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.hideInRecents })
                  .selectedColor(AppColors.hongguoRed)
                  .onChange((isOn: boolean) => {
                    this.handleToggleHideInRecents(isOn);
                  })
              }
              .width('100%')

              Divider()
                .color(AppColors.divider)
                .height(1)

              Row() {
                Column({ space: 2 }) {
                  Text('切后台立即重新锁定')
                    .fontSize(14)
                    .fontColor(AppColors.textPrimary)
                  Text('离开应用后再次返回需重新输入隐私密码')
                    .fontSize(12)
                    .fontColor(AppColors.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.lockOnBackground })
                  .selectedColor(AppColors.hongguoRed)
                  .onChange((isOn: boolean) => {
                    this.handleToggleLockOnBackground(isOn);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(AppDimensions.paddingMd)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
            .alignItems(HorizontalAlign.Start)

            Column({ space: 8 }) {
              Text('端侧本地隐私原则')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)

              Text('密码仅以不可逆加盐 SHA-256 摘要保存在本地沙箱 Preferences 中，绝不上传云端。')
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
                .lineHeight(18)
            }
            .width('100%')
            .padding(AppDimensions.paddingMd)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
            .alignItems(HorizontalAlign.Start)

            Row() {
              Column({ space: 4 }) {
                Text('清除本机观看与搜索历史')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColors.textPrimary)
                Text('一键清空本地保存的观看进度与搜索记录')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('清空 >')
                .fontSize(13)
                .fontColor(AppColors.hongguoRed)
            }
            .width('100%')
            .padding(AppDimensions.paddingMd)
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusMd)
            .onClick(() => {
              this.clearHistoryData();
            })
          }
          .padding({ left: 16, right: 16, top: 4, bottom: 40 })
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)

      if (this.pinModalMode !== '') {
        Column() {
          Column({ space: 14 }) {
            Text(this.getModalTitle())
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)

            TextInput({ text: this.pinInput, placeholder: '请输入 4-6 位数字密码' })
              .type(InputType.Password)
              .maxLength(6)
              .height(44)
              .fontSize(16)
              .textAlign(TextAlign.Center)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(10)
              .onChange((val: string) => {
                this.pinInput = val.replace(/\D/g, '').slice(0, 6);
                this.pinPromptError = '';
              })

            if (this.pinPromptError) {
              Text(this.pinPromptError)
                .fontSize(12)
                .fontColor(AppColors.error)
            }

            Row({ space: 12 }) {
              Button('取消')
                .layoutWeight(1)
                .height(40)
                .fontSize(14)
                .fontColor(AppColors.textSecondary)
                .backgroundColor(AppColors.bgElevated)
                .borderRadius(20)
                .onClick(() => {
                  this.pinModalMode = '';
                  this.pinInput = '';
                  this.firstPinDraft = '';
                  this.pinPromptError = '';
                  this.syncFromService();
                })

              Button('确认')
                .layoutWeight(1)
                .height(40)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .borderRadius(20)
                .onClick(() => {
                  this.submitPinDraft();
                })
            }
            .width('100%')
          }
          .width('86%')
          .padding(20)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(16)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppColors.maskDark80)
      }
    }
    .width('100%')
    .height('100%')
  }
}
