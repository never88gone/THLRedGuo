import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { DownloadTask, DownloadStatus } from '../../models/Download';
import { DownloadManager } from '../../core/download/DownloadManager';
import { DownloadExporter, DownloadExportHandle, ExportDestination, ExportProgress } from '../../core/download/DownloadExporter';
import { LocalStore } from '../../core/store/LocalStore';
import { StorageHelper, formatStorageBytes } from '../../core/storage/StorageHelper';

interface DramaDownloadGroup {
  dramaId: string;
  dramaTitle: string;
  dramaCover: string;
  tasks: DownloadTask[];
  completedCount: number;
  downloadingCount: number;
  failedCount: number;
  totalBytes: number;
  avgProgress: number;
}

@Entry
@Component
export struct DownloadsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State showBackButton: boolean = false;
  @State tasks: DownloadTask[] = [];
  @State selectedTab: number = 0;
  @State searchKeyword: string = '';
  @State expandedDramaIds: Record<string, boolean> = {};
  @State freeSpaceText: string = '计算中...';
  @State downloadsUsedText: string = '0.0 MB';
  @State isExporting: boolean = false;
  @State exportProgress: ExportProgress = {
    currentIndex: 0,
    totalCount: 0,
    currentTitle: '',
    fraction: 0,
    statusText: ''
  };
  private exportHandle: DownloadExportHandle | null = null;

  private downloadListener = (newTasks: DownloadTask[]) => {
    this.tasks = [...newTasks];
    this.refreshStorageStats();
  };

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, Object> | undefined;
    this.showBackButton = Boolean(params && params['showBack']);
    DownloadManager.getInstance().init().then(() => {
      DownloadManager.getInstance().addListener(this.downloadListener);
      this.refreshStorageStats();
    });
  }

  onPageShow(): void {
    this.refreshStorageStats();
  }

  aboutToDisappear(): void {
    DownloadManager.getInstance().removeListener(this.downloadListener);
  }

  private refreshStorageStats(): void {
    const summary = StorageHelper.getSummary(LocalStore.getInstance().getContext());
    this.freeSpaceText = formatStorageBytes(summary.freeBytes);
    this.downloadsUsedText = formatStorageBytes(summary.downloadsBytes);
  }

  private getFilteredTasks(): DownloadTask[] {
    const kw = this.searchKeyword.trim().toLowerCase();
    return this.tasks.filter((t: DownloadTask) => {
      if (this.selectedTab === 1 && t.status !== DownloadStatus.COMPLETED) return false;
      if (
        this.selectedTab === 2 &&
        t.status !== DownloadStatus.DOWNLOADING &&
        t.status !== DownloadStatus.QUEUED &&
        t.status !== DownloadStatus.PAUSED
      ) {
        return false;
      }
      if (kw && t.dramaTitle.toLowerCase().indexOf(kw) < 0 && t.episodeTitle.toLowerCase().indexOf(kw) < 0) return false;
      return true;
    });
  }

  private getGroupedDramas(): DramaDownloadGroup[] {
    const filtered = this.getFilteredTasks();
    const map = new Map<string, DramaDownloadGroup>();
    for (let i = 0; i < filtered.length; i++) {
      const t = filtered[i];
      let group = map.get(t.dramaId);
      if (!group) {
        group = {
          dramaId: t.dramaId,
          dramaTitle: t.dramaTitle,
          dramaCover: t.dramaCover,
          tasks: [],
          completedCount: 0,
          downloadingCount: 0,
          failedCount: 0,
          totalBytes: 0,
          avgProgress: 0
        };
        map.set(t.dramaId, group);
      }
      group.tasks.push(t);
      if (t.status === DownloadStatus.COMPLETED) group.completedCount++;
      else if (t.status === DownloadStatus.DOWNLOADING || t.status === DownloadStatus.QUEUED) group.downloadingCount++;
      else if (t.status === DownloadStatus.FAILED) group.failedCount++;
      group.totalBytes += t.totalBytes || 0;
    }

    const groups: DramaDownloadGroup[] = [];
    map.forEach((g: DramaDownloadGroup) => {
      g.tasks.sort((a: DownloadTask, b: DownloadTask) => a.episodeIndex - b.episodeIndex);
      let sum = 0;
      for (let i = 0; i < g.tasks.length; i++) sum += g.tasks[i].progress;
      g.avgProgress = g.tasks.length > 0 ? Math.round(sum / g.tasks.length) : 0;
      groups.push(g);
    });
    return groups;
  }

  private toggleExpand(dramaId: string): void {
    const next: Record<string, boolean> = {};
    const keys = Object.keys(this.expandedDramaIds);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.expandedDramaIds[keys[i]];
    }
    next[dramaId] = !next[dramaId];
    this.expandedDramaIds = next;
  }

  private getGroupRenderKey(group: DramaDownloadGroup): string {
    const parts: string[] = [
      group.dramaId,
      String(group.completedCount),
      String(group.downloadingCount),
      String(group.failedCount),
      String(group.avgProgress),
      this.expandedDramaIds[group.dramaId] ? '1' : '0'
    ];
    for (let i = 0; i < group.tasks.length; i++) {
      const t = group.tasks[i];
      parts.push(`${t.episodeIndex}:${t.status}:${t.progress}:${t.speed}`);
    }
    return parts.join('|');
  }

  private async playOfflineTask(task: DownloadTask): Promise<void> {
    if (task.status !== DownloadStatus.COMPLETED || !task.localFilePath) {
      promptAction.showToast({ message: '该集尚未下载完成' });
      return;
    }
    let resumePosMs = 0;
    try {
      const history = await LocalStore.getInstance().getHistoryByDramaId(task.dramaId);
      if (history && history.episodeIndex === task.episodeIndex && history.positionMs > 1500) {
        resumePosMs = history.positionMs;
      }
    } catch (_) {}
    router.pushUrl({
      url: 'pages/player/PlayerPage',
      params: {
        dramaId: task.dramaId,
        dramaTitle: task.dramaTitle,
        coverUrl: task.dramaCover,
        episodeIndex: task.episodeIndex,
        initialPosition: resumePosMs,
        localFilePath: task.localFilePath,
        initialFullscreen: false
      }
    });
  }

  private playFirstCompleted(group: DramaDownloadGroup): void {
    const first = group.tasks.find((t: DownloadTask) => t.status === DownloadStatus.COMPLETED && !!t.localFilePath);
    if (first) {
      this.playOfflineTask(first);
    } else {
      promptAction.showToast({ message: '该剧暂无已下载完成的分集' });
    }
  }

  private promptExportTasks(tasks: DownloadTask[]): void {
    const completed = DownloadExporter.filterCompletedTasks(tasks);
    if (completed.length === 0) {
      promptAction.showToast({ message: '请选择已下载完成的视频进行导出' });
      return;
    }
    if (this.isExporting) {
      promptAction.showToast({ message: '正在执行导出任务，请稍候' });
      return;
    }
    promptAction.showActionMenu({
      title: `导出 ${completed.length} 集视频`,
      buttons: [
        { text: '导出到手机“文件”（指定保存位置）', color: AppColors.textPrimary },
        { text: '导出到应用共享文件夹', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const dest: ExportDestination = data.index === 0 ? 'systemFiles' : 'appDirectory';
        this.runExport(completed, dest);
      }
    });
  }

  private async runExport(tasks: DownloadTask[], destination: ExportDestination): Promise<void> {
    const ctx = LocalStore.getInstance().getContext();
    if (!ctx) {
      promptAction.showToast({ message: '导出环境尚未就绪' });
      return;
    }
    const handle = new DownloadExportHandle();
    this.exportHandle = handle;
    this.isExporting = true;
    this.exportProgress = {
      currentIndex: 0,
      totalCount: tasks.length,
      currentTitle: tasks[0]?.dramaTitle || '',
      fraction: 0,
      statusText: destination === 'systemFiles' ? '正在唤起系统文件保存器...' : '正在准备导出...'
    };
    try {
      const result = destination === 'systemFiles'
        ? await DownloadExporter.exportToSystemFiles(ctx, tasks, handle, (p: ExportProgress) => {
            this.exportProgress = p;
          })
        : await DownloadExporter.exportToAppDirectory(ctx, tasks, handle, (p: ExportProgress) => {
            this.exportProgress = p;
          });
      this.isExporting = false;
      this.exportHandle = null;
      if (result.cancelled) {
        promptAction.showToast({
          message: result.successCount > 0
            ? `已取消导出，已保留 ${result.successCount} 集文件`
            : '已取消视频导出'
        });
      } else if (result.errorMessage) {
        promptAction.showToast({
          message: `导出遇到问题（成功 ${result.successCount} 集）：${result.errorMessage}`
        });
      } else {
        promptAction.showToast({
          message: destination === 'systemFiles'
            ? `已成功导出 ${result.successCount} 集至手机“文件”`
            : `已导出 ${result.successCount} 集至 ${result.outputTarget}`
        });
      }
    } catch (_) {
      this.isExporting = false;
      this.exportHandle = null;
      promptAction.showToast({ message: '视频导出失败，请稍后重试' });
    }
  }

  private toggleTask(task: DownloadTask): void {
    if (task.status === DownloadStatus.DOWNLOADING || task.status === DownloadStatus.QUEUED) {
      DownloadManager.getInstance().pause(task.id);
    } else {
      DownloadManager.getInstance().resume(task.id);
    }
  }

  private deleteTask(task: DownloadTask): void {
    DownloadManager.getInstance().delete(task.id);
    promptAction.showToast({ message: '已删除下载任务与本地文件' });
  }

  private confirmDeleteGroup(group: DramaDownloadGroup): void {
    promptAction.showDialog({
      title: '删除合集缓存',
      message: `确定删除《${group.dramaTitle}》的 ${group.tasks.length} 集离线缓存吗？`,
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '删除', color: AppColors.hongguoRed }
      ]
    }, (err, data) => {
      if (!err && data.index === 1) {
        DownloadManager.getInstance().deleteDrama(group.dramaId);
        promptAction.showToast({ message: '已删除整部短剧缓存' });
      }
    });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
    Column() {
      Row() {
        if (this.showBackButton) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_arrow_back'))
              .width(22)
              .height(22)
              .fillColor(AppColors.textPrimary)
          }
          .backgroundColor(AppColors.transparent)
          .width(40)
          .height(40)
          .onClick(() => {
            router.back();
          })
        } else {
          Row().width(8)
        }

        Text('离线缓存')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)

        Blank()

        Text(`可用 ${this.freeSpaceText}`)
          .fontSize(11.5)
          .fontColor(AppColors.textSecondary)
      }
      .width('100%')
      .padding({ left: 14, right: 16, top: 38, bottom: 8 })

      Row({ space: 8 }) {
        TextInput({ text: this.searchKeyword, placeholder: '搜索已缓存短剧...' })
          .placeholderColor(AppColors.textMuted)
          .fontSize(13)
          .fontColor(AppColors.textPrimary)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(18)
          .height(34)
          .layoutWeight(1)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => {
            this.searchKeyword = v;
          })

        Text(`已占 ${this.downloadsUsedText}`)
          .fontSize(11)
          .fontColor(AppColors.hongguoGold)
          .backgroundColor(AppColors.bgCard)
          .borderRadius(14)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

      Row() {
        Button(`全部 (${this.tasks.length})`)
          .layoutWeight(1)
          .fontSize(13)
          .fontWeight(this.selectedTab === 0 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.selectedTab === 0 ? AppColors.hongguoRed : AppColors.textSecondary)
          .backgroundColor(AppColors.transparent)
          .onClick(() => {
            this.selectedTab = 0;
          })

        Button('下载中')
          .layoutWeight(1)
          .fontSize(13)
          .fontWeight(this.selectedTab === 2 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.selectedTab === 2 ? AppColors.hongguoRed : AppColors.textSecondary)
          .backgroundColor(AppColors.transparent)
          .onClick(() => {
            this.selectedTab = 2;
          })

        Button('已完成')
          .layoutWeight(1)
          .fontSize(13)
          .fontWeight(this.selectedTab === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.selectedTab === 1 ? AppColors.hongguoRed : AppColors.textSecondary)
          .backgroundColor(AppColors.transparent)
          .onClick(() => {
            this.selectedTab = 1;
          })
      }
      .width('100%')
      .border({ width: { bottom: 1 }, color: AppColors.divider })
      .padding({ bottom: 4 })

      if (this.getGroupedDramas().length === 0) {
        Column({ space: 10 }) {
          Text('📥')
            .fontSize(44)
          Text('暂无离线缓存任务')
            .fontSize(14)
            .fontColor(AppColors.textSecondary)
          Text('可在短剧详情页或播放器中点击「缓存」选择分集下载')
            .fontSize(12)
            .fontColor(AppColors.textMuted)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12 }) {
          ForEach(this.getGroupedDramas(), (group: DramaDownloadGroup) => {
            ListItem() {
              Column({ space: 10 }) {
                Row({ space: 12 }) {
                  Image(group.dramaCover)
                    .width(66)
                    .height(88)
                    .borderRadius(AppDimensions.radiusSm)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(AppColors.bgElevated)

                  Column({ space: 6 }) {
                    Row() {
                      Text(group.dramaTitle)
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(AppColors.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)

                      Text(this.expandedDramaIds[group.dramaId] ? '收起 ▲' : '分集 ▼')
                        .fontSize(11)
                        .fontColor(AppColors.textSecondary)
                    }
                    .width('100%')

                    Row({ space: 6 }) {
                      Text(`已缓存 ${group.completedCount}/${group.tasks.length} 集`)
                        .fontSize(11.5)
                        .fontColor(AppColors.hongguoGold)

                      if (group.downloadingCount > 0) {
                        Text(`${group.downloadingCount} 集下载中`)
                          .fontSize(10.5)
                          .fontColor(AppColors.white)
                          .backgroundColor(AppColors.hongguoRed)
                          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                          .borderRadius(6)
                      }
                      if (group.failedCount > 0) {
                        Text(`${group.failedCount} 集失败`)
                          .fontSize(10.5)
                          .fontColor(AppColors.error)
                      }
                    }

                    Progress({ value: group.avgProgress, total: 100, type: ProgressType.Linear })
                      .color(AppColors.hongguoRed)
                      .backgroundColor(AppColors.whiteAlpha15)
                      .width('100%')
                      .height(4)

                    Row({ space: 8 }) {
                      if (group.completedCount > 0) {
                        Button('▶ 离线播放')
                          .fontSize(11.5)
                          .fontColor(AppColors.white)
                          .backgroundColor(AppColors.hongguoRed)
                          .height(26)
                          .padding({ left: 10, right: 10 })
                          .borderRadius(13)
                          .onClick(() => {
                            this.playFirstCompleted(group);
                          })

                        Button('导出')
                          .fontSize(11.5)
                          .fontColor(AppColors.textPrimary)
                          .backgroundColor(AppColors.bgElevated)
                          .height(26)
                          .padding({ left: 10, right: 10 })
                          .borderRadius(13)
                          .onClick(() => {
                            this.promptExportTasks(group.tasks);
                          })
                      }

                      Blank()

                      Text(group.totalBytes > 0 ? formatStorageBytes(group.totalBytes) : '')
                        .fontSize(11)
                        .fontColor(AppColors.textMuted)

                      Button('删除')
                        .fontSize(11)
                        .fontColor(AppColors.textMuted)
                        .backgroundColor(AppColors.transparent)
                        .height(26)
                        .onClick(() => {
                          this.confirmDeleteGroup(group);
                        })
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .onClick(() => {
                  this.toggleExpand(group.dramaId);
                })

                if (this.expandedDramaIds[group.dramaId]) {
                  Column({ space: 8 }) {
                    ForEach(group.tasks, (task: DownloadTask) => {
                      Row({ space: 10 }) {
                        Column({ space: 3 }) {
                          Text(task.episodeTitle)
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(AppColors.textPrimary)
                          Text(task.status === DownloadStatus.COMPLETED
                            ? `已就绪 · ${task.speed}`
                            : (task.status === DownloadStatus.DOWNLOADING
                              ? `${task.progress}% · ${task.speed}`
                              : (task.status === DownloadStatus.QUEUED
                                ? '排队等待中'
                                : (task.status === DownloadStatus.PAUSED ? '已暂停' : (task.errorMessage || '下载失败')))))
                            .fontSize(11)
                            .fontColor(task.status === DownloadStatus.FAILED ? AppColors.error : AppColors.textSecondary)
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        if (task.status === DownloadStatus.COMPLETED) {
                          Button('播放')
                            .fontSize(11)
                            .fontColor(AppColors.white)
                            .backgroundColor(AppColors.hongguoRed)
                            .height(26)
                            .borderRadius(13)
                            .onClick(() => {
                              this.playOfflineTask(task);
                            })

                          Button('导出')
                            .fontSize(11)
                            .fontColor(AppColors.textPrimary)
                            .backgroundColor(AppColors.bgElevated)
                            .height(26)
                            .borderRadius(13)
                            .onClick(() => {
                              this.promptExportTasks([task]);
                            })
                        } else {
                          Button(task.status === DownloadStatus.DOWNLOADING || task.status === DownloadStatus.QUEUED ? '暂停' : '重试')
                            .fontSize(11)
                            .fontColor(AppColors.textPrimary)
                            .backgroundColor(AppColors.bgElevated)
                            .height(26)
                            .borderRadius(13)
                            .onClick(() => {
                              this.toggleTask(task);
                            })
                        }

                        Button('移除')
                          .fontSize(11)
                          .fontColor(AppColors.textMuted)
                          .backgroundColor(AppColors.transparent)
                          .height(26)
                          .onClick(() => {
                            this.deleteTask(task);
                          })
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .backgroundColor(AppColors.bgDark)
                      .borderRadius(AppDimensions.radiusSm)
                    }, (task: DownloadTask) => `${task.id}_${task.status}_${task.progress}_${task.speed}_${task.errorMessage || ''}`)
                  }
                  .width('100%')
                  .padding({ top: 6 })
                  .border({ width: { top: 0.8 }, color: AppColors.whiteAlpha08 })
                }
              }
              .width('100%')
              .padding(AppDimensions.paddingMd)
              .backgroundColor(AppColors.bgCard)
              .borderRadius(AppDimensions.radiusMd)
            }
          }, (group: DramaDownloadGroup) => this.getGroupRenderKey(group))
        }
        .layoutWeight(1)
        .width('100%')
        .padding(AppDimensions.paddingMd)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)

    if (this.isExporting) {
      Column() {
        Column({ space: 12 }) {
          Text('正在导出视频')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)

          if (this.exportProgress.currentTitle) {
            Text(this.exportProgress.currentTitle)
              .fontSize(12.5)
              .fontColor(AppColors.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }

          Progress({ value: Math.round(this.exportProgress.fraction * 100), total: 100, type: ProgressType.Linear })
            .color(AppColors.hongguoRed)
            .backgroundColor(AppColors.whiteAlpha15)
            .width('100%')
            .height(6)

          Text(this.exportProgress.statusText)
            .fontSize(12)
            .fontColor(AppColors.hongguoGold)

          Button('取消导出')
            .width('100%')
            .height(36)
            .fontSize(13)
            .fontColor(AppColors.textPrimary)
            .backgroundColor(AppColors.bgElevated)
            .borderRadius(18)
            .onClick(() => {
              this.exportHandle?.cancel();
            })
        }
        .width('82%')
        .padding(20)
        .backgroundColor(AppColors.bgCard)
        .borderRadius(16)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppColors.maskDark65)
      .justifyContent(FlexAlign.Center)
    }
    }
    .width('100%')
    .height('100%')
  }
}
