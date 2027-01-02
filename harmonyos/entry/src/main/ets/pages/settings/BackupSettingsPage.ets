import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import picker from '@ohos.file.picker';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import Context from '@ohos.app.ability.common';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { LocalStore, LocalBackupStats } from '../../core/store/LocalStore';
import { WebDavSyncService } from '../../core/sync/WebDavSyncService';
import { RuntimeLogger } from '../../core/log/RuntimeLogger';

@Entry
@Component
struct BackupSettingsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State stats: LocalBackupStats = {
    historyCount: 0,
    favoritesCount: 0,
    subscriptionsCount: 0,
    searchesCount: 0,
    downloadsCount: 0,
    lastBackupTimeMs: 0
  };
  @State webDavStatus: string = '未配置 WebDAV 云同步';
  @State isWorking: boolean = false;
  @StorageProp('webDavSyncVersion') @Watch('onWebDavSyncChange') webDavSyncVersion: number = 0;

  aboutToAppear(): void {
    this.refreshOverview();
  }

  onPageShow(): void {
    this.refreshOverview();
  }

  onWebDavSyncChange(): void {
    this.refreshOverview();
  }

  private async refreshOverview(): Promise<void> {
    this.stats = await LocalStore.getInstance().getBackupStats();
    const dav = await WebDavSyncService.getInstance().loadState();
    if (dav.lastSyncMs > 0 || dav.config.enabled) {
      this.webDavStatus = dav.lastStatusText;
    } else if (dav.config.username) {
      this.webDavStatus = `已配置账号 (${dav.config.username})`;
    } else {
      this.webDavStatus = '未配置 WebDAV 云同步';
    }
  }

  private formatTimestamp(ts: number): string {
    if (!ts) return '暂无导出记录';
    const d = new Date(ts);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  }

  private async exportToClipboard(): Promise<void> {
    if (this.isWorking) return;
    this.isWorking = true;
    try {
      const jsonStr = await LocalStore.getInstance().exportBackupJson();
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, jsonStr);
      pasteboard.getSystemPasteboard().setDataSync(pasteData);
      await LocalStore.getInstance().markLocalBackupTime();
      await this.refreshOverview();
      RuntimeLogger.getInstance().info('Backup', `已导出配置快照到剪贴板 (${jsonStr.length} 字符)`);
      promptAction.showToast({ message: '完整 JSON 备份已复制到剪贴板' });
    } catch (_) {
      promptAction.showToast({ message: '导出至剪贴板失败' });
    } finally {
      this.isWorking = false;
    }
  }

  private async exportToFile(): Promise<void> {
    const ctx = LocalStore.getInstance().getContext() as Context.UIAbilityContext | null;
    if (!ctx || this.isWorking) return;
    this.isWorking = true;
    try {
      const jsonStr = await LocalStore.getInstance().exportBackupJson();
      const docPicker = new picker.DocumentViewPicker(ctx);
      const saveOpts = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [`THLRedLook_Backup_${Date.now()}.json`];
      saveOpts.fileSuffixChoices = ['.json'];
      const uris = await docPicker.save(saveOpts);
      if (!uris || uris.length === 0) {
        return;
      }
      const bytes = new util.TextEncoder().encodeInto(jsonStr);
      const f = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(f.fd, bytes.buffer);
      } finally {
        fs.closeSync(f);
      }
      await LocalStore.getInstance().markLocalBackupTime();
      await this.refreshOverview();
      RuntimeLogger.getInstance().info('Backup', '已导出完整 JSON 备份文件到系统存储');
      promptAction.showToast({ message: 'JSON 备份文件已保存' });
    } catch (_) {
      promptAction.showToast({ message: '导出备份文件已取消或失败' });
    } finally {
      this.isWorking = false;
    }
  }

  private async applyRestoreJson(raw: string): Promise<void> {
    const res = await LocalStore.getInstance().importBackupJson(raw);
    await this.refreshOverview();
    RuntimeLogger.getInstance().info(
      'Backup',
      `恢复本地备份成功: 历史 ${res.historyCount} 条 · 收藏 ${res.favoritesCount} 部`
    );
    promptAction.showToast({
      message: `恢复成功：历史 ${res.historyCount} 条 · 收藏 ${res.favoritesCount} 部`
    });
  }

  private async restoreFromClipboard(): Promise<void> {
    if (this.isWorking) return;
    this.isWorking = true;
    try {
      const pasteData = await pasteboard.getSystemPasteboard().getData();
      const raw = pasteData.getPrimaryText() || '';
      if (!raw.trim() || raw.trim().charAt(0) !== '{') {
        promptAction.showToast({ message: '剪贴板中未检测到有效的 JSON 备份数据' });
        return;
      }
      await this.applyRestoreJson(raw);
    } catch (_) {
      promptAction.showToast({ message: '解析剪贴板备份数据失败' });
    } finally {
      this.isWorking = false;
    }
  }

  private async restoreFromFile(): Promise<void> {
    const ctx = LocalStore.getInstance().getContext() as Context.UIAbilityContext | null;
    if (!ctx || this.isWorking) return;
    this.isWorking = true;
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const selectOpts = new picker.DocumentSelectOptions();
      selectOpts.maxSelectNumber = 1;
      selectOpts.fileSuffixFilters = ['.json'];
      const uris = await docPicker.select(selectOpts);
      if (!uris || uris.length === 0) {
        return;
      }
      const f = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      let raw = '';
      try {
        const chunks: Uint8Array[] = [];
        let total = 0;
        const buf = new ArrayBuffer(65536);
        let readLen = fs.readSync(f.fd, buf);
        while (readLen > 0) {
          const part = new Uint8Array(buf.slice(0, readLen));
          chunks.push(part);
          total += readLen;
          readLen = fs.readSync(f.fd, buf);
        }
        const combined = new Uint8Array(total);
        let offset = 0;
        for (let i = 0; i < chunks.length; i++) {
          combined.set(chunks[i], offset);
          offset += chunks[i].length;
        }
        raw = util.TextDecoder.create('utf-8').decodeToString(combined);
      } finally {
        fs.closeSync(f);
      }
      await this.applyRestoreJson(raw);
    } catch (_) {
      promptAction.showToast({ message: '读取或解析 JSON 备份文件失败' });
    } finally {
      this.isWorking = false;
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
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .onClick(() => {
          router.back();
        })

        Text('备份、恢复与云同步')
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
          Column({ space: 8 }) {
            Text('本地数据实时统计')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)

            Text(`观看历史: ${this.stats.historyCount} 条 · 追剧收藏: ${this.stats.favoritesCount} 部 · 预约: ${this.stats.subscriptionsCount} 部 · 离线缓存: ${this.stats.downloadsCount} 集`)
              .fontSize(12.5)
              .fontColor(AppColors.hongguoRed)
              .lineHeight(18)

            Text('说明：本地备份与 WebDAV 仅含本地记录，不含红果账号云端历史与追剧；已支持导入安卓 / iOS / 桌面端备份 JSON。')
              .fontSize(11.5)
              .fontColor(AppColors.textSecondary)
              .lineHeight(17)

            Text(`最近本地导出: ${this.formatTimestamp(this.stats.lastBackupTimeMs)}`)
              .fontSize(11.5)
              .fontColor(AppColors.textSecondary)
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)

          Row() {
            Column({ space: 4 }) {
              Text('WebDAV 云端同步 (坚果云 / Alist)')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColors.textPrimary)
              Text(this.webDavStatus)
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text('配置 ›')
              .fontSize(13)
              .fontColor(AppColors.hongguoRed)
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .onClick(() => {
            router.pushUrl({ url: 'pages/settings/WebDavSyncPage' });
          })

          Column({ space: 10 }) {
            Text('导出本地配置与数据快照')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)

            Text('导出所有观看历史、追剧收藏、预约与播放器偏好设置，便于离线留存或跨设备迁移。')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .lineHeight(18)

            Row({ space: 10 }) {
              Button('保存 JSON 文件')
                .layoutWeight(1)
                .height(40)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColors.white)
                .backgroundColor(AppColors.hongguoRed)
                .borderRadius(20)
                .enabled(!this.isWorking)
                .onClick(() => {
                  this.exportToFile();
                })

              Button('复制 JSON 到剪贴板')
                .layoutWeight(1)
                .height(40)
                .fontSize(13.5)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgElevated)
                .border({ width: 0.8, color: AppColors.divider })
                .borderRadius(20)
                .enabled(!this.isWorking)
                .onClick(() => {
                  this.exportToClipboard();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 10 }) {
            Text('从备份恢复 (增量合并)')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColors.textPrimary)

            Text('选择先前导出的 .json 文件（含安卓 / iOS / 桌面端导出的备份）或直接从剪贴板导入，按更新时间与当前本地记录自动合并，不会丢失已有进度。')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .lineHeight(18)

            Row({ space: 10 }) {
              Button('选择备份文件')
                .layoutWeight(1)
                .height(40)
                .fontSize(13.5)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgElevated)
                .border({ width: 0.8, color: AppColors.divider })
                .borderRadius(20)
                .enabled(!this.isWorking)
                .onClick(() => {
                  this.restoreFromFile();
                })

              Button('从剪贴板导入')
                .layoutWeight(1)
                .height(40)
                .fontSize(13.5)
                .fontColor(AppColors.textPrimary)
                .backgroundColor(AppColors.bgElevated)
                .border({ width: 0.8, color: AppColors.divider })
                .borderRadius(20)
                .enabled(!this.isWorking)
                .onClick(() => {
                  this.restoreFromClipboard();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(AppDimensions.paddingMd)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(AppDimensions.radiusMd)
          .alignItems(HorizontalAlign.Start)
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
