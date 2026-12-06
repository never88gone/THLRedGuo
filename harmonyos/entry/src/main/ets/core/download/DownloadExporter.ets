import picker from '@ohos.file.picker';
import fs from '@ohos.file.fs';
import Context from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { DownloadTask, DownloadStatus } from '../../models/Download';
import { StorageHelper } from '../storage/StorageHelper';

const TAG = 'DownloadExporter';
const DOMAIN = 0x0000;

export type ExportDestination = 'systemFiles' | 'appDirectory';

export interface ExportProgress {
  currentIndex: number;
  totalCount: number;
  currentTitle: string;
  fraction: number;
  statusText: string;
}

export interface ExportResult {
  successCount: number;
  failureCount: number;
  cancelled: boolean;
  outputTarget: string;
  errorMessage?: string;
}

export type ExportProgressCallback = (progress: ExportProgress) => void;

export class DownloadExportHandle {
  public cancelled: boolean = false;

  public cancel(): void {
    this.cancelled = true;
  }
}

function sanitizeFileName(raw: string): string {
  const cleaned = raw.replace(/[\\/:*?"<>|]/g, '_').replace(/\s+/g, ' ').trim();
  return cleaned.length > 0 ? cleaned.slice(0, 60) : '短剧视频';
}

function getSourceExtension(filePath: string): string {
  const lower = filePath.toLowerCase();
  if (lower.endsWith('.ts')) return '.ts';
  return '.mp4';
}

function buildExportFileName(task: DownloadTask, ext: string): string {
  const drama = sanitizeFileName(task.dramaTitle);
  const epNum = String(task.episodeIndex).padStart(2, '0');
  return `${drama}_第${epNum}集${ext}`;
}

function copyFileStreamed(
  srcPath: string,
  destPathOrUri: string,
  handle: DownloadExportHandle,
  onChunk?: (copied: number, total: number) => void
): void {
  const stat = fs.statSync(srcPath);
  const total = Math.max(1, stat.size);
  const srcFile = fs.openSync(srcPath, fs.OpenMode.READ_ONLY);
  const destFile = fs.openSync(
    destPathOrUri,
    destPathOrUri.startsWith('file://') || destPathOrUri.startsWith('datashare://')
      ? (fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
      : (fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
  );
  const buffer = new ArrayBuffer(256 * 1024);
  let copied = 0;
  try {
    let bytesRead = fs.readSync(srcFile.fd, buffer);
    while (bytesRead > 0) {
      if (handle.cancelled) {
        break;
      }
      fs.writeSync(destFile.fd, buffer, { length: bytesRead });
      copied += bytesRead;
      if (onChunk) {
        onChunk(copied, total);
      }
      bytesRead = fs.readSync(srcFile.fd, buffer);
    }
  } finally {
    try { fs.closeSync(srcFile); } catch (_) {}
    try { fs.closeSync(destFile); } catch (_) {}
  }
}

export class DownloadExporter {
  public static filterCompletedTasks(tasks: DownloadTask[]): DownloadTask[] {
    const valid: DownloadTask[] = [];
    for (let i = 0; i < tasks.length; i++) {
      const t = tasks[i];
      if (t.status === DownloadStatus.COMPLETED && t.localFilePath) {
        try {
          if (fs.accessSync(t.localFilePath)) {
            valid.push(t);
          }
        } catch (_) {}
      }
    }
    valid.sort((a: DownloadTask, b: DownloadTask) => a.episodeIndex - b.episodeIndex);
    return valid;
  }

  public static async exportToSystemFiles(
    ctx: Context.UIAbilityContext,
    tasks: DownloadTask[],
    handle: DownloadExportHandle,
    onProgress: ExportProgressCallback
  ): Promise<ExportResult> {
    const completed = DownloadExporter.filterCompletedTasks(tasks);
    if (completed.length === 0) {
      return {
        successCount: 0,
        failureCount: 0,
        cancelled: false,
        outputTarget: '手机“文件”',
        errorMessage: '未找到已下载完成的本地视频文件'
      };
    }

    const fileNames: string[] = [];
    for (let i = 0; i < completed.length; i++) {
      const ext = getSourceExtension(completed[i].localFilePath || '');
      fileNames.push(buildExportFileName(completed[i], ext));
    }

    let uris: string[] = [];
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = fileNames;
      saveOptions.fileSuffixChoices = ['.mp4', '.ts'];
      uris = await docPicker.save(saveOptions);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'DocumentViewPicker save failed: %{public}s', JSON.stringify(e));
      return {
        successCount: 0,
        failureCount: completed.length,
        cancelled: false,
        outputTarget: '手机“文件”',
        errorMessage: '无法打开系统文件保存选择器'
      };
    }

    if (!uris || uris.length === 0) {
      return {
        successCount: 0,
        failureCount: 0,
        cancelled: true,
        outputTarget: '手机“文件”'
      };
    }

    let successCount = 0;
    let failureCount = 0;
    let lastError = '';
    const total = Math.min(completed.length, uris.length);

    for (let i = 0; i < total; i++) {
      if (handle.cancelled) {
        return {
          successCount: successCount,
          failureCount: failureCount,
          cancelled: true,
          outputTarget: '手机“文件”'
        };
      }
      const task = completed[i];
      const srcPath = task.localFilePath || '';
      const destUri = uris[i];
      onProgress({
        currentIndex: i + 1,
        totalCount: total,
        currentTitle: `${task.dramaTitle} · ${task.episodeTitle}`,
        fraction: i / total,
        statusText: `正在保存第 ${i + 1}/${total} 集到系统“文件”...`
      });
      try {
        copyFileStreamed(srcPath, destUri, handle, (copied: number, size: number) => {
          onProgress({
            currentIndex: i + 1,
            totalCount: total,
            currentTitle: `${task.dramaTitle} · ${task.episodeTitle}`,
            fraction: (i + copied / size) / total,
            statusText: `正在保存第 ${i + 1}/${total} 集 (${Math.round((copied / size) * 100)}%)`
          });
        });
        if (!handle.cancelled) {
          successCount++;
        }
      } catch (e) {
        failureCount++;
        lastError = e instanceof Error ? e.message : '写入目标文件失败';
        hilog.error(DOMAIN, TAG, 'exportToSystemFiles write error: %{public}s', JSON.stringify(e));
      }
    }

    onProgress({
      currentIndex: total,
      totalCount: total,
      currentTitle: '',
      fraction: 1,
      statusText: '全部导出完成！已保存至手机“文件”'
    });

    return {
      successCount: successCount,
      failureCount: failureCount,
      cancelled: handle.cancelled,
      outputTarget: '手机“文件”',
      errorMessage: failureCount > 0 ? lastError : undefined
    };
  }

  public static async exportToAppDirectory(
    ctx: Context.UIAbilityContext,
    tasks: DownloadTask[],
    handle: DownloadExportHandle,
    onProgress: ExportProgressCallback
  ): Promise<ExportResult> {
    const completed = DownloadExporter.filterCompletedTasks(tasks);
    if (completed.length === 0) {
      return {
        successCount: 0,
        failureCount: 0,
        cancelled: false,
        outputTarget: '',
        errorMessage: '未找到已下载完成的本地视频文件'
      };
    }

    const baseDir = StorageHelper.getExportsDir(ctx);
    const subDirName = sanitizeFileName(completed[0].dramaTitle);
    const targetDir = `${baseDir}/${subDirName}`;
    try {
      if (!fs.accessSync(targetDir)) {
        fs.mkdirSync(targetDir, true);
      }
    } catch (_) {}

    let successCount = 0;
    let failureCount = 0;
    let lastError = '';
    const total = completed.length;

    for (let i = 0; i < total; i++) {
      if (handle.cancelled) {
        return {
          successCount: successCount,
          failureCount: failureCount,
          cancelled: true,
          outputTarget: targetDir
        };
      }
      const task = completed[i];
      const srcPath = task.localFilePath || '';
      const ext = getSourceExtension(srcPath);
      const destPath = `${targetDir}/${buildExportFileName(task, ext)}`;
      onProgress({
        currentIndex: i + 1,
        totalCount: total,
        currentTitle: `${task.dramaTitle} · ${task.episodeTitle}`,
        fraction: i / total,
        statusText: `正在导出第 ${i + 1}/${total} 集...`
      });
      try {
        copyFileStreamed(srcPath, destPath, handle);
        if (!handle.cancelled) {
          successCount++;
        }
      } catch (e) {
        failureCount++;
        lastError = e instanceof Error ? e.message : '复制文件失败';
      }
    }

    onProgress({
      currentIndex: total,
      totalCount: total,
      currentTitle: '',
      fraction: 1,
      statusText: '全部导出完成！普通播放器可直接播放'
    });

    return {
      successCount: successCount,
      failureCount: failureCount,
      cancelled: handle.cancelled,
      outputTarget: targetDir,
      errorMessage: failureCount > 0 ? lastError : undefined
    };
  }
}
