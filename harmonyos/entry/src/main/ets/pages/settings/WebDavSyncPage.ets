import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import {
  WebDavClient,
  WebDavConfig,
  DEFAULT_WEBDAV_FOLDER,
  DEFAULT_WEBDAV_FILE_NAME
} from '../../core/sync/WebDavClient';
import { WebDavSyncService, WebDavSyncMode } from '../../core/sync/WebDavSyncService';

@Entry
@Component
struct WebDavSyncPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State syncEnabled: boolean = false;
  @State serverUrl: string = 'https://dav.jianguoyun.com/dav/';
  @State username: string = '';
  @State password: string = '';
  @State remoteFolder: string = DEFAULT_WEBDAV_FOLDER;
  @State fileName: string = DEFAULT_WEBDAV_FILE_NAME;
  @State encryptionEnabled: boolean = false;
  @State encryptionPassword: string = '';
  @State lastSyncText: string = '尚未执行云同步';
  @State isBusy: boolean = false;
  @State isLoadingConfig: boolean = true;
  private suppressToggleEvent: boolean = false;

  private serviceListener = () => {
    this.syncRuntimeStatusOnly();
  };

  aboutToAppear(): void {
    WebDavSyncService.getInstance().addListener(this.serviceListener);
    this.loadSavedConfig();
  }

  aboutToDisappear(): void {
    WebDavSyncService.getInstance().removeListener(this.serviceListener);
  }

  private async syncRuntimeStatusOnly(): Promise<void> {
    const state = await WebDavSyncService.getInstance().loadState();
    const live = WebDavSyncService.getInstance().getLiveStatusText();
    this.suppressToggleEvent = true;
    this.syncEnabled = state.config.enabled;
    this.suppressToggleEvent = false;
    this.formatLastSyncText(state.lastSyncMs, live || state.lastStatusText);
  }

  private formatLastSyncText(lastSyncMs: number, statusText: string): void {
    if (lastSyncMs > 0) {
      const d = new Date(lastSyncMs);
      const stamp = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}:${String(d.getSeconds()).padStart(2, '0')}`;
      this.lastSyncText = `${stamp} · ${statusText}`;
    } else {
      this.lastSyncText = statusText || '尚未执行云同步';
    }
  }

  private async loadSavedConfig(): Promise<void> {
    try {
      const state = await WebDavSyncService.getInstance().loadState();
      this.suppressToggleEvent = true;
      this.syncEnabled = state.config.enabled;
      this.suppressToggleEvent = false;
      this.serverUrl = state.config.serverUrl;
      this.username = state.config.username;
      this.password = state.config.password;
      this.remoteFolder = state.config.remoteFolder || DEFAULT_WEBDAV_FOLDER;
      this.fileName = state.config.fileName || DEFAULT_WEBDAV_FILE_NAME;
      this.encryptionEnabled = state.config.encryptionEnabled;
      this.encryptionPassword = state.config.encryptionPassword;
      const live = WebDavSyncService.getInstance().getLiveStatusText();
      this.formatLastSyncText(state.lastSyncMs, live || state.lastStatusText);
    } finally {
      this.isLoadingConfig = false;
    }
  }

  private currentConfig(enabledOverride?: boolean): WebDavConfig {
    return {
      enabled: enabledOverride !== undefined ? enabledOverride : this.syncEnabled,
      serverUrl: this.serverUrl.trim(),
      username: this.username.trim(),
      password: this.password,
      remoteFolder: this.remoteFolder.trim() || DEFAULT_WEBDAV_FOLDER,
      fileName: this.fileName.trim() || DEFAULT_WEBDAV_FILE_NAME,
      encryptionEnabled: this.encryptionEnabled,
      encryptionPassword: this.encryptionPassword.trim()
    };
  }

  private async saveOnly(silent: boolean = false): Promise<boolean> {
    try {
      const cfg = this.currentConfig();
      const cur = await WebDavSyncService.getInstance().loadState();
      await WebDavSyncService.getInstance().saveState({
        config: cfg,
        lastSyncMs: cur.lastSyncMs,
        lastStatusText: cur.lastStatusText
      });
      if (!silent) {
        promptAction.showToast({ message: 'WebDAV 配置已保存' });
      }
      return true;
    } catch (err) {
      const msg = WebDavClient.formatErrorMessage(err as Object, '配置保存失败');
      promptAction.showToast({ message: msg });
      return false;
    }
  }

  private async handleToggleAutoSync(enabled: boolean): Promise<void> {
    if (this.suppressToggleEvent || this.isLoadingConfig || this.isBusy) {
      return;
    }
    if (enabled === this.syncEnabled) {
      return;
    }
    this.isBusy = true;
    try {
      const cfg = this.currentConfig(enabled);
      await WebDavSyncService.getInstance().setSyncEnabled(enabled, cfg);
      this.suppressToggleEvent = true;
      this.syncEnabled = enabled;
      this.suppressToggleEvent = false;
      await this.loadSavedConfig();
      if (enabled) {
        promptAction.showToast({ message: '已开启 WebDAV 自动同步' });
      } else {
        promptAction.showToast({ message: '已停用 WebDAV 自动同步' });
      }
    } catch (err) {
      this.suppressToggleEvent = true;
      this.syncEnabled = !enabled;
      this.suppressToggleEvent = false;
      const msg = WebDavClient.formatErrorMessage(err as Object, '开启同步失败');
      promptAction.showToast({ message: msg });
    } finally {
      this.isBusy = false;
    }
  }

  private async handleTestConnection(): Promise<void> {
    if (this.isBusy) return;
    this.isBusy = true;
    try {
      const cfg = this.currentConfig();
      await WebDavSyncService.getInstance().testConnection(cfg);
      await this.saveOnly(true);
      promptAction.showToast({ message: '连接成功，目录读写校验正常' });
    } catch (err) {
      const msg = WebDavClient.formatErrorMessage(err as Object, '连接失败');
      promptAction.showToast({ message: msg });
    } finally {
      this.isBusy = false;
    }
  }

  private async handleSyncNow(mode: WebDavSyncMode = 'merge'): Promise<void> {
    if (this.isBusy) return;
    const saved = await this.saveOnly(true);
    if (!saved) return;
    const cfg = this.currentConfig(mode === 'merge' ? true : this.syncEnabled);
    if (!WebDavSyncService.getInstance().isConfigComplete(cfg)) {
      promptAction.showToast({ message: '请填写完整的 WebDAV 服务器地址、账号和应用密码' });
      return;
    }
    this.isBusy = true;
    try {
      if (mode === 'merge' && !this.syncEnabled) {
        this.suppressToggleEvent = true;
        this.syncEnabled = true;
        this.suppressToggleEvent = false;
        const cur = await WebDavSyncService.getInstance().loadState();
        await WebDavSyncService.getInstance().saveState({
          config: cfg,
          lastSyncMs: cur.lastSyncMs,
          lastStatusText: cur.lastStatusText
        });
      }
      const outcome = await WebDavSyncService.getInstance().syncNow(cfg, mode);
      await this.loadSavedConfig();
      const actionLabel = mode === 'uploadOverwrite'
        ? '已覆盖云端'
        : (mode === 'downloadOverwrite' ? '已恢复到本地' : '云同步完成');
      promptAction.showToast({
        message: `${actionLabel}：历史 ${outcome.historyCount} 条 · 追剧 ${outcome.favoritesCount} 部`
      });
    } catch (err) {
      const msg = WebDavClient.formatErrorMessage(err as Object, '同步失败，请检查配置');
      await this.syncRuntimeStatusOnly();
      promptAction.showToast({ message: msg });
    } finally {
      this.isBusy = false;
    }
  }

  private confirmOverwrite(mode: WebDavSyncMode): void {
    const isUpload = mode === 'uploadOverwrite';
    promptAction.showDialog({
      title: isUpload ? '以本地覆盖云端' : '以云端覆盖本地',
      message: isUpload
        ? '将使用当前手机的本地观看历史、追剧与弹幕设置直接覆盖 WebDAV 云端备份，确认继续？'
        : '将使用 WebDAV 云端备份直接覆盖当前手机的本地观看历史与追剧记录，确认继续？',
      buttons: [
        { text: '取消', color: AppColors.textSecondaryDark },
        { text: '确认', color: AppColors.hongguoRed }
      ]
    }).then((res) => {
      if (res.index === 1) {
        this.handleSyncNow(mode);
      }
    }).catch(() => {});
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

        Text('WebDAV 云端同步')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()

        Button('保存配置')
          .fontSize(12)
          .fontColor(AppColors.textPrimary)
          .backgroundColor(AppColors.bgCard)
          .border({ width: 0.8, color: AppColors.divider })
          .borderRadius(14)
          .height(28)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            this.saveOnly(false);
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            Text('跨端双向云同步 (完全兼容电脑 / Flutter 版)')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text('默认目录与文件名与电脑端一致（/THLRedGuo/sync_v1.json），采用 PBKDF2-SHA256 + AES-256-GCM 加密，可与 Windows / macOS / Android / iOS 双向同步观看历史、追剧清单与弹幕设置。')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .lineHeight(18)
            Text(`最近状态：${this.lastSyncText}`)
              .fontSize(11.5)
              .fontColor(AppColors.hongguoRed)
              .margin({ top: 2 })
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)

          Row() {
            Column({ space: 4 }) {
              Text('启用 WebDAV 自动同步')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)
              Text(this.syncEnabled ? '已开启 · 启动、切回前台及进度变化时自动同步' : '已停用 · 仅手动点击时读写云端')
                .fontSize(11.5)
                .fontColor(AppColors.textSecondary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.syncEnabled })
              .selectedColor(AppColors.hongguoRed)
              .enabled(!this.isBusy && !this.isLoadingConfig)
              .onChange((isOn: boolean) => {
                this.handleToggleAutoSync(isOn);
              })
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)

          Column({ space: 12 }) {
            Row({ space: 8 }) {
              Button('坚果云模板')
                .fontSize(11.5)
                .height(30)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgDark)
                .borderRadius(15)
                .onClick(() => {
                  this.serverUrl = 'https://dav.jianguoyun.com/dav/';
                  if (!this.remoteFolder.trim()) {
                    this.remoteFolder = DEFAULT_WEBDAV_FOLDER;
                  }
                  promptAction.showToast({ message: '已填入坚果云地址，请使用坚果云“应用密码”' });
                })

              Button('Alist / NAS 模板')
                .fontSize(11.5)
                .height(30)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgDark)
                .borderRadius(15)
                .onClick(() => {
                  this.serverUrl = 'http://192.168.1.1:5244/dav';
                  if (!this.remoteFolder.trim()) {
                    this.remoteFolder = DEFAULT_WEBDAV_FOLDER;
                  }
                })
            }

            Text('WebDAV 服务器地址')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.serverUrl, placeholder: 'https://dav.jianguoyun.com/dav/' })
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(8)
              .onChange((val: string) => {
                this.serverUrl = val;
              })

            Text('用户名 / 邮箱')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.username, placeholder: '请输入 WebDAV 用户名或邮箱' })
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(8)
              .onChange((val: string) => {
                this.username = val;
              })

            Text('密码 / 应用专用密码')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.password, placeholder: '请输入 WebDAV 授权密码或应用密码' })
              .type(InputType.Password)
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(8)
              .onChange((val: string) => {
                this.password = val;
              })

            Row({ space: 10 }) {
              Column({ space: 6 }) {
                Text('远端目录')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
                TextInput({ text: this.remoteFolder, placeholder: DEFAULT_WEBDAV_FOLDER })
                  .height(42)
                  .fontSize(13.5)
                  .fontColor(AppColors.textPrimary)
                  .placeholderColor(AppColors.textMuted)
                  .backgroundColor(AppColors.bgDark)
                  .borderRadius(8)
                  .onChange((val: string) => {
                    this.remoteFolder = val;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 6 }) {
                Text('同步文件名')
                  .fontSize(12)
                  .fontColor(AppColors.textSecondary)
                TextInput({ text: this.fileName, placeholder: DEFAULT_WEBDAV_FILE_NAME })
                  .height(42)
                  .fontSize(13.5)
                  .fontColor(AppColors.textPrimary)
                  .placeholderColor(AppColors.textMuted)
                  .backgroundColor(AppColors.bgDark)
                  .borderRadius(8)
                  .onChange((val: string) => {
                    this.fileName = val;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            Row() {
              Column({ space: 2 }) {
                Text('端到端密码加密（AES-256-GCM）')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColors.textPrimary)
                Text('需与电脑端保持一致的开启状态和口令')
                  .fontSize(11)
                  .fontColor(AppColors.textSecondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.encryptionEnabled })
                .selectedColor(AppColors.hongguoRed)
                .onChange((isOn: boolean) => {
                  this.encryptionEnabled = isOn;
                })
            }
            .width('100%')
            .padding({ top: 4 })

            if (this.encryptionEnabled) {
              TextInput({ text: this.encryptionPassword, placeholder: '请输入端到端加密口令（多设备需一致）' })
                .type(InputType.Password)
                .height(42)
                .fontSize(13.5)
                .fontColor(AppColors.textPrimary)
                .placeholderColor(AppColors.textMuted)
                .backgroundColor(AppColors.bgDark)
                .borderRadius(8)
                .onChange((val: string) => {
                  this.encryptionPassword = val;
                })
            }
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 12 }) {
            Button(this.isBusy ? '检测中...' : '测试连接')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(22)
              .enabled(!this.isBusy)
              .onClick(() => {
                this.handleTestConnection();
              })

            Button(this.isBusy ? '同步中...' : '立即双向同步')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.white)
              .backgroundColor(AppColors.hongguoRed)
              .borderRadius(22)
              .enabled(!this.isBusy)
              .onClick(() => {
                this.handleSyncNow('merge');
              })
          }
          .width('100%')

          Row({ space: 12 }) {
            Button('本地覆盖云端')
              .layoutWeight(1)
              .height(40)
              .fontSize(13)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(20)
              .enabled(!this.isBusy)
              .onClick(() => {
                this.confirmOverwrite('uploadOverwrite');
              })

            Button('云端覆盖本地')
              .layoutWeight(1)
              .height(40)
              .fontSize(13)
              .fontColor(AppColors.textPrimary)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(20)
              .enabled(!this.isBusy)
              .onClick(() => {
                this.confirmOverwrite('downloadOverwrite');
              })
          }
          .width('100%')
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
  }
}
