import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { WebDavConfig } from '../../core/sync/WebDavClient';
import { WebDavSyncService } from '../../core/sync/WebDavSyncService';

@Entry
@Component
struct WebDavSyncPage {
  @State serverUrl: string = 'https://dav.jianguoyun.com/dav/';
  @State username: string = '';
  @State password: string = '';
  @State remotePath: string = 'thl_redlook/sync.json';
  @State encryptionPassword: string = '';
  @State lastSyncText: string = '尚未执行云同步';
  @State isBusy: boolean = false;

  aboutToAppear(): void {
    this.loadSavedConfig();
  }

  private async loadSavedConfig(): Promise<void> {
    const state = await WebDavSyncService.getInstance().loadState();
    this.serverUrl = state.config.serverUrl;
    this.username = state.config.username;
    this.password = state.config.password;
    this.remotePath = state.config.remotePath;
    this.encryptionPassword = state.config.encryptionPassword;
    if (state.lastSyncMs > 0) {
      const d = new Date(state.lastSyncMs);
      const stamp = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
      this.lastSyncText = `${stamp} · ${state.lastStatusText}`;
    } else {
      this.lastSyncText = state.lastStatusText;
    }
  }

  private currentConfig(): WebDavConfig {
    return {
      serverUrl: this.serverUrl.trim(),
      username: this.username.trim(),
      password: this.password,
      remotePath: this.remotePath.trim() || 'thl_redlook/sync.json',
      encryptionPassword: this.encryptionPassword
    };
  }

  private async saveOnly(): Promise<void> {
    const cur = await WebDavSyncService.getInstance().loadState();
    await WebDavSyncService.getInstance().saveState({
      config: this.currentConfig(),
      lastSyncMs: cur.lastSyncMs,
      lastStatusText: cur.lastStatusText
    });
    promptAction.showToast({ message: 'WebDAV 配置已保存' });
  }

  private async handleTestConnection(): Promise<void> {
    if (this.isBusy) return;
    this.isBusy = true;
    try {
      const cfg = this.currentConfig();
      await WebDavSyncService.getInstance().testConnection(cfg);
      await this.saveOnly();
      promptAction.showToast({ message: 'WebDAV 连接测试成功' });
    } catch (err) {
      const msg = err instanceof Error ? err.message : '连接失败';
      promptAction.showToast({ message: msg });
    } finally {
      this.isBusy = false;
    }
  }

  private async handleSyncNow(): Promise<void> {
    if (this.isBusy) return;
    const cfg = this.currentConfig();
    if (!cfg.serverUrl || !cfg.username || !cfg.password) {
      promptAction.showToast({ message: '请填写完整的 WebDAV 服务器地址、账号和应用密码' });
      return;
    }
    this.isBusy = true;
    try {
      const outcome = await WebDavSyncService.getInstance().syncNow(cfg);
      await this.loadSavedConfig();
      promptAction.showToast({
        message: `云同步完成：历史 ${outcome.historyCount} 条 · 追剧 ${outcome.favoritesCount} 部`
      });
    } catch (err) {
      const msg = err instanceof Error ? err.message : '同步失败，请检查配置';
      promptAction.showToast({ message: msg });
    } finally {
      this.isBusy = false;
    }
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
        .backgroundColor(AppColors.whiteAlpha10)
        .onClick(() => {
          router.back();
        })

        Text('WebDAV 云同步')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()

        Button('保存配置')
          .fontSize(12)
          .fontColor(AppColors.textPrimary)
          .backgroundColor(AppColors.whiteAlpha10)
          .borderRadius(14)
          .height(28)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            this.saveOnly();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            Text('跨端三向智能同步 (兼容 Flutter 版)')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)
            Text('采用 PBKDF2-SHA256 + AES-256-GCM 端到端加密与 30 天墓碑去重合并算法，可与桌面/Android Flutter 版双向无缝同步观看历史、追剧清单与偏好设置。')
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

          Column({ space: 12 }) {
            Text('服务器地址 (支持坚果云 / Alist)')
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

            Text('WebDAV 用户名')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.username, placeholder: '请输入邮箱或账号' })
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(8)
              .onChange((val: string) => {
                this.username = val;
              })

            Text('应用专用密码')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.password, placeholder: '请输入 WebDAV 授权应用密码' })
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

            Text('远端同步文件路径')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.remotePath, placeholder: 'thl_redlook/sync.json' })
              .height(42)
              .fontSize(13.5)
              .fontColor(AppColors.textPrimary)
              .placeholderColor(AppColors.textMuted)
              .backgroundColor(AppColors.bgDark)
              .borderRadius(8)
              .onChange((val: string) => {
                this.remotePath = val;
              })

            Text('端到端加密密码 (可选，强烈建议与 Flutter 端保持一致)')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
            TextInput({ text: this.encryptionPassword, placeholder: '留空则以明文 JSON 上传' })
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
                this.handleSyncNow();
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
    .backgroundColor(AppColors.bgDark)
  }
}
