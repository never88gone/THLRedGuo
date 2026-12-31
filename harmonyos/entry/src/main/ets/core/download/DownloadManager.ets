import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';
import { DownloadTask, DownloadStatus } from '../../models/Download';
import { LocalStore } from '../store/LocalStore';
import { StorageHelper } from '../storage/StorageHelper';
import { CoreEngine } from '../engine/CoreEngine';
import { CencDecryptor } from '../player/CencDecryptor';
import { HlsDownloadController, looksLikeHlsUrl, downloadHlsToFile } from './HlsDownloader';
import { RuntimeLogger } from '../log/RuntimeLogger';

const TAG = 'DownloadManager';
const DOMAIN = 0x0000;
const MAX_CONCURRENT_DOWNLOADS = 3;

export type DownloadListener = (tasks: DownloadTask[]) => void;

export class DownloadManager {
  private static instance: DownloadManager;
  private tasks: Map<string, DownloadTask> = new Map();
  private listeners: Set<DownloadListener> = new Set();
  private activeRequests: Map<string, http.HttpRequest> = new Map();
  private activeHlsControllers: Map<string, HlsDownloadController> = new Map();
  private activeWorkerIds: Set<string> = new Set();
  private workerTokens: Map<string, number> = new Map();
  private nextWorkerToken: number = 1;
  private pendingQueue: string[] = [];
  private rawUrlMap: Map<string, string> = new Map();
  private initialized: boolean = false;

  public static getInstance(): DownloadManager {
    if (!DownloadManager.instance) {
      DownloadManager.instance = new DownloadManager();
    }
    return DownloadManager.instance;
  }

  public async init(): Promise<void> {
    if (this.initialized) return;
    this.initialized = true;
    const saved = await LocalStore.getInstance().getSavedDownloadTasks();
    for (let i = 0; i < saved.length; i++) {
      const t = saved[i];
      if (t.status === DownloadStatus.DOWNLOADING || t.status === DownloadStatus.QUEUED) {
        t.status = DownloadStatus.PAUSED;
        t.speed = '已暂停';
      }
      if (t.status === DownloadStatus.COMPLETED && t.localFilePath) {
        try {
          if (!fs.accessSync(t.localFilePath)) {
            t.status = DownloadStatus.FAILED;
            t.errorMessage = '本地文件已移除';
          }
        } catch (_) {}
      }
      this.tasks.set(t.id, t);
    }
    this.notify();
  }

  public addListener(listener: DownloadListener): void {
    this.listeners.add(listener);
    listener(this.getTasks());
  }

  public removeListener(listener: DownloadListener): void {
    this.listeners.delete(listener);
  }

  public getTasks(): DownloadTask[] {
    const arr: DownloadTask[] = [];
    this.tasks.forEach((task: DownloadTask) => {
      arr.push({
        id: task.id,
        dramaId: task.dramaId,
        dramaTitle: task.dramaTitle,
        dramaCover: task.dramaCover,
        episodeIndex: task.episodeIndex,
        episodeTitle: task.episodeTitle,
        mediaUrl: task.mediaUrl,
        localFilePath: task.localFilePath,
        status: task.status,
        progress: task.progress,
        totalBytes: task.totalBytes,
        receivedBytes: task.receivedBytes,
        speed: task.speed,
        errorMessage: task.errorMessage
      });
    });
    return arr;
  }

  private getDiskFilePath(dramaId: string, episodeIndex: number): string {
    const ctx = LocalStore.getInstance().getContext();
    if (!ctx) return '';
    const downloadsDir = StorageHelper.getDownloadsDir(ctx);
    const safeDrama = dramaId.replace(/[^a-zA-Z0-9_]/g, '_');
    return `${downloadsDir}/${safeDrama}_ep${episodeIndex}.mp4`;
  }

  private hasValidDiskFile(path: string): boolean {
    if (!path) return false;
    try {
      if (fs.accessSync(path)) {
        const st = fs.statSync(path);
        return st.size > 1024;
      }
    } catch (_) {}
    return false;
  }

  public getCompletedFileForEpisode(dramaId: string, episodeIndex: number): string {
    const taskId = `${dramaId}_${episodeIndex}`;
    const task = this.tasks.get(taskId);
    if (task && task.status === DownloadStatus.COMPLETED && task.localFilePath && this.hasValidDiskFile(task.localFilePath)) {
      return task.localFilePath;
    }
    const diskPath = this.getDiskFilePath(dramaId, episodeIndex);
    if (this.hasValidDiskFile(diskPath)) {
      return diskPath;
    }
    return '';
  }

  public getEpisodeStatus(dramaId: string, episodeIndex: number): DownloadStatus {
    const taskId = `${dramaId}_${episodeIndex}`;
    const task = this.tasks.get(taskId);
    if (task) {
      if (task.status === DownloadStatus.COMPLETED && (!task.localFilePath || !this.hasValidDiskFile(task.localFilePath))) {
        return DownloadStatus.IDLE;
      }
      return task.status;
    }
    const diskPath = this.getDiskFilePath(dramaId, episodeIndex);
    if (this.hasValidDiskFile(diskPath)) {
      return DownloadStatus.COMPLETED;
    }
    return DownloadStatus.IDLE;
  }

  public enqueue(
    dramaId: string,
    dramaTitle: string,
    dramaCover: string,
    episodeIndex: number,
    episodeTitle: string,
    rawEpisodeUrl: string
  ): boolean {
    const taskId = `${dramaId}_${episodeIndex}`;
    const existing = this.tasks.get(taskId);
    if (existing && (
      existing.status === DownloadStatus.DOWNLOADING ||
      existing.status === DownloadStatus.QUEUED ||
      (existing.status === DownloadStatus.COMPLETED && existing.localFilePath && this.hasValidDiskFile(existing.localFilePath))
    )) {
      return false;
    }
    if (this.getCompletedFileForEpisode(dramaId, episodeIndex)) {
      return false;
    }

    const task: DownloadTask = {
      id: taskId,
      dramaId: dramaId,
      dramaTitle: dramaTitle,
      dramaCover: dramaCover,
      episodeIndex: episodeIndex,
      episodeTitle: episodeTitle,
      mediaUrl: rawEpisodeUrl,
      status: DownloadStatus.QUEUED,
      progress: 0,
      totalBytes: 0,
      receivedBytes: 0,
      speed: '排队等待...'
    };

    this.rawUrlMap.set(taskId, rawEpisodeUrl);
    this.tasks.set(taskId, task);
    if (this.pendingQueue.indexOf(taskId) < 0) {
      this.pendingQueue.push(taskId);
    }
    RuntimeLogger.getInstance().info('Downloader', `已入队 《${dramaTitle}》 第${episodeIndex}集`);
    this.notifyAndPersist();
    this.pumpQueue();
    return true;
  }

  private pumpQueue(): void {
    while (this.activeWorkerIds.size < MAX_CONCURRENT_DOWNLOADS && this.pendingQueue.length > 0) {
      const nextId = this.pendingQueue.shift() || '';
      if (!nextId) continue;
      if (this.activeWorkerIds.has(nextId)) continue;
      const task = this.tasks.get(nextId);
      if (!task || task.status !== DownloadStatus.QUEUED) continue;

      const token = this.nextWorkerToken++;
      this.workerTokens.set(nextId, token);
      task.status = DownloadStatus.DOWNLOADING;
      task.speed = '解析中...';
      this.activeWorkerIds.add(nextId);
      this.notify();
      this.startDownloadWorker(nextId, token).finally(() => {
        if (this.workerTokens.get(nextId) === token) {
          this.activeWorkerIds.delete(nextId);
        }
        this.pumpQueue();
      });
    }
  }

  private mergeArrayBufferChunks(chunks: ArrayBuffer[], totalBytes: number): ArrayBuffer {
    const out = new Uint8Array(totalBytes);
    let offset = 0;
    for (let i = 0; i < chunks.length; i++) {
      const part = new Uint8Array(chunks[i]);
      out.set(part, offset);
      offset += part.byteLength;
    }
    return out.buffer;
  }

  private async startDownloadWorker(taskId: string, token: number): Promise<void> {
    const task = this.tasks.get(taskId);
    if (!task || task.status !== DownloadStatus.DOWNLOADING) return;

    const ctx = LocalStore.getInstance().getContext();
    if (!ctx) {
      task.status = DownloadStatus.FAILED;
      task.errorMessage = '存储未就绪';
      this.notifyAndPersist();
      return;
    }

    try {
      const prefs = LocalStore.getInstance().getPlaybackPreferences();
      const rawUrl = this.rawUrlMap.get(taskId) || task.mediaUrl;
      const playResult = await CoreEngine.getInstance().resolvePlayback('hongguo', rawUrl, prefs.quality, task.dramaId);
      if (!this.tasks.has(taskId) || task.status !== DownloadStatus.DOWNLOADING) return;
      if (!playResult || !playResult.url) {
        task.status = DownloadStatus.FAILED;
        task.speed = '解析失败';
        task.errorMessage = '未获取到视频地址';
        this.notifyAndPersist();
        return;
      }

      const downloadsDir = StorageHelper.getDownloadsDir(ctx);
      const safeDrama = task.dramaId.replace(/[^a-zA-Z0-9_]/g, '_');
      const safeBaseName = `${safeDrama}_ep${task.episodeIndex}`;
      const targetPath = `${downloadsDir}/${safeBaseName}.mp4`;

      const reqHeaders: Record<string, string> = {};
      reqHeaders['User-Agent'] = 'com.phoenix.read/71332';
      if (playResult.headers) {
        const keys = Object.keys(playResult.headers);
        for (let i = 0; i < keys.length; i++) {
          reqHeaders[keys[i]] = playResult.headers[keys[i]];
        }
      }

      if (looksLikeHlsUrl(playResult.url, playResult.mimeType || '')) {
        await this.executeHlsDownload(taskId, task, playResult.url, reqHeaders, downloadsDir, safeBaseName, '');
        return;
      }

      const req = http.createHttp();
      this.activeRequests.set(taskId, req);

      task.speed = '连接中...';
      task.progress = 3;
      this.notify();

      const startTime = Date.now();
      let lastNotifyTime = 0;
      const chunks: ArrayBuffer[] = [];
      let receivedBytes = 0;
      let expectedBytes = 0;
      let contentType = '';

      req.on('headersReceive', (headerObj: Object) => {
        const raw = (headerObj || {}) as Record<string, Object>;
        const rhKeys = Object.keys(raw);
        for (let i = 0; i < rhKeys.length; i++) {
          const kLower = rhKeys[i].toLowerCase();
          if (kLower === 'content-type') {
            contentType = String(raw[rhKeys[i]] || '').toLowerCase();
          } else if (kLower === 'content-length') {
            const parsed = Number(raw[rhKeys[i]]);
            if (Number.isFinite(parsed) && parsed > 0) {
              expectedBytes = parsed;
              task.totalBytes = parsed;
            }
          }
        }
      });

      req.on('dataReceive', (chunk: ArrayBuffer) => {
        if (this.workerTokens.get(taskId) !== token || task.status !== DownloadStatus.DOWNLOADING) {
          return;
        }
        chunks.push(chunk);
        receivedBytes += chunk.byteLength;
        task.receivedBytes = receivedBytes;
        const now = Date.now();
        if (now - lastNotifyTime >= 250) {
          lastNotifyTime = now;
          const elapsedSec = Math.max(0.2, (now - startTime) / 1000);
          const speedKbps = Math.round((receivedBytes / 1024) / elapsedSec);
          const speedText = speedKbps >= 1024 ? `${(speedKbps / 1024).toFixed(1)} MB/s` : `${speedKbps} KB/s`;
          const maxDownloadPct = playResult.decryptionKey ? 82 : 95;
          if (expectedBytes > 0) {
            task.progress = Math.min(maxDownloadPct, Math.max(5, Math.round((receivedBytes / expectedBytes) * maxDownloadPct)));
          } else {
            task.progress = Math.min(maxDownloadPct, Math.max(8, task.progress));
          }
          task.speed = speedText;
          this.notify();
        }
      });

      let respCode = 0;
      try {
        respCode = await req.requestInStream(playResult.url, {
          method: http.RequestMethod.GET,
          header: reqHeaders,
          connectTimeout: 15000,
          readTimeout: 180000
        });
      } finally {
        try { req.off('headersReceive'); } catch (_) {}
        try { req.off('dataReceive'); } catch (_) {}
        if (this.activeRequests.get(taskId) === req) {
          this.activeRequests.delete(taskId);
        }
        try { req.destroy(); } catch (_) {}
      }

      if (!this.tasks.has(taskId) || task.status !== DownloadStatus.DOWNLOADING || this.workerTokens.get(taskId) !== token) {
        return;
      }

      if (respCode !== 200 || receivedBytes <= 0) {
        task.status = DownloadStatus.FAILED;
        task.progress = 0;
        task.speed = '下载失败';
        task.errorMessage = respCode !== 200 ? `HTTP ${respCode}` : '空响应';
        this.notifyAndPersist();
        return;
      }

      let arrayBuf = this.mergeArrayBufferChunks(chunks, receivedBytes);
      if (contentType.indexOf('mpegurl') >= 0 || this.looksLikeM3u8Buffer(arrayBuf)) {
        const text = this.decodeAsciiBuffer(arrayBuf);
        if (text.trimStart().startsWith('#EXTM3U')) {
          await this.executeHlsDownload(taskId, task, playResult.url, reqHeaders, downloadsDir, safeBaseName, text);
          return;
        }
      }
      const totalLen = arrayBuf.byteLength;
      const elapsedSec = Math.max(0.2, (Date.now() - startTime) / 1000);
      const speedKbps = Math.round((totalLen / 1024) / elapsedSec);
      task.totalBytes = totalLen;
      task.receivedBytes = totalLen;
      task.progress = playResult.decryptionKey ? 82 : 95;
      task.speed = playResult.decryptionKey
        ? '解密封装中...'
        : (speedKbps > 1024 ? `${(speedKbps / 1024).toFixed(1)} MB/s` : `${speedKbps} KB/s`);
      this.notify();

      if (playResult.decryptionKey) {
        arrayBuf = await CencDecryptor.decryptArrayBuffer(arrayBuf, playResult.decryptionKey);
      }
      if (!this.tasks.has(taskId) || task.status !== DownloadStatus.DOWNLOADING || this.workerTokens.get(taskId) !== token) {
        return;
      }

      const file = fs.openSync(targetPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, arrayBuf);
      fs.closeSync(file);

      task.localFilePath = targetPath;
      task.progress = 100;
      task.status = DownloadStatus.COMPLETED;
      task.speed = `${(totalLen / (1024 * 1024)).toFixed(1)} MB`;
      task.errorMessage = undefined;
      hilog.info(DOMAIN, TAG, 'Download completed: %{public}s (%{public}d bytes)', targetPath, totalLen);
      RuntimeLogger.getInstance().info('Downloader', `缓存完成 《${task.dramaTitle}》 第${task.episodeIndex}集 (${task.speed})`);
      this.notifyAndPersist();
    } catch (e) {
      if (this.workerTokens.get(taskId) !== token) {
        return;
      }
      this.activeRequests.delete(taskId);
      this.activeHlsControllers.delete(taskId);
      if (task.status === DownloadStatus.DOWNLOADING) {
        task.status = DownloadStatus.FAILED;
        task.progress = 0;
        task.speed = '下载失败';
        task.errorMessage = e instanceof Error ? e.message : '网络异常';
        RuntimeLogger.getInstance().error('Downloader', `缓存失败 《${task.dramaTitle}》 第${task.episodeIndex}集: ${task.errorMessage}`);
        this.notifyAndPersist();
      }
    }
  }

  private looksLikeM3u8Buffer(buf: ArrayBuffer): boolean {
    if (buf.byteLength < 7 || buf.byteLength > 2 * 1024 * 1024) return false;
    const head = new Uint8Array(buf, 0, Math.min(64, buf.byteLength));
    let s = '';
    for (let i = 0; i < head.length; i++) {
      s += String.fromCharCode(head[i]);
    }
    return s.trimStart().startsWith('#EXTM3U');
  }

  private decodeAsciiBuffer(buf: ArrayBuffer): string {
    const bytes = new Uint8Array(buf);
    let s = '';
    for (let i = 0; i < bytes.length; i++) {
      s += String.fromCharCode(bytes[i]);
    }
    return s;
  }

  private async executeHlsDownload(
    taskId: string,
    task: DownloadTask,
    playlistUrl: string,
    headers: Record<string, string>,
    downloadsDir: string,
    safeBaseName: string,
    initialPlaylistText: string
  ): Promise<void> {
    const controller = new HlsDownloadController();
    this.activeHlsControllers.set(taskId, controller);
    task.speed = '解析 HLS 清单...';
    task.progress = 5;
    this.notify();

    try {
      const result = await downloadHlsToFile(
        playlistUrl,
        headers,
        downloadsDir,
        safeBaseName,
        controller,
        (pct: number, received: number, estimatedTotal: number, speedText: string) => {
          if (task.status !== DownloadStatus.DOWNLOADING) return;
          task.progress = pct;
          task.receivedBytes = received;
          task.totalBytes = estimatedTotal;
          task.speed = speedText;
          this.notify();
        },
        initialPlaylistText
      );
      if (!this.tasks.has(taskId) || task.status !== DownloadStatus.DOWNLOADING) return;
      task.localFilePath = result.filePath;
      task.totalBytes = result.totalBytes;
      task.receivedBytes = result.totalBytes;
      task.progress = 100;
      task.status = DownloadStatus.COMPLETED;
      task.speed = `${(result.totalBytes / (1024 * 1024)).toFixed(1)} MB`;
      task.errorMessage = undefined;
      hilog.info(DOMAIN, TAG, 'HLS download completed: %{public}s (%{public}d bytes)', result.filePath, result.totalBytes);
      this.notifyAndPersist();
    } finally {
      this.activeHlsControllers.delete(taskId);
    }
  }

  public pause(taskId: string): void {
    this.pendingQueue = this.pendingQueue.filter((id: string) => id !== taskId);
    const task = this.tasks.get(taskId);
    if (task && (task.status === DownloadStatus.DOWNLOADING || task.status === DownloadStatus.QUEUED)) {
      this.workerTokens.set(taskId, this.nextWorkerToken++);
      this.activeWorkerIds.delete(taskId);
      task.status = DownloadStatus.PAUSED;
      task.speed = '已暂停';
      const active = this.activeRequests.get(taskId);
      if (active) {
        try { active.destroy(); } catch (_) {}
        this.activeRequests.delete(taskId);
      }
      const hls = this.activeHlsControllers.get(taskId);
      if (hls) {
        hls.cancel();
        this.activeHlsControllers.delete(taskId);
      }
      this.notifyAndPersist();
    }
  }

  public resume(taskId: string): void {
    const task = this.tasks.get(taskId);
    if (task && (task.status === DownloadStatus.PAUSED || task.status === DownloadStatus.FAILED)) {
      this.activeWorkerIds.delete(taskId);
      task.status = DownloadStatus.QUEUED;
      task.progress = 0;
      task.speed = '排队等待...';
      task.errorMessage = undefined;
      if (this.pendingQueue.indexOf(taskId) < 0) {
        this.pendingQueue.push(taskId);
      }
      this.notifyAndPersist();
      this.pumpQueue();
    }
  }

  public delete(taskId: string): void {
    this.pendingQueue = this.pendingQueue.filter((id: string) => id !== taskId);
    this.workerTokens.set(taskId, this.nextWorkerToken++);
    this.activeWorkerIds.delete(taskId);
    const task = this.tasks.get(taskId);
    const active = this.activeRequests.get(taskId);
    if (active) {
      try { active.destroy(); } catch (_) {}
      this.activeRequests.delete(taskId);
    }
    const hls = this.activeHlsControllers.get(taskId);
    if (hls) {
      hls.cancel();
      this.activeHlsControllers.delete(taskId);
    }
    if (task && task.localFilePath) {
      try {
        if (fs.accessSync(task.localFilePath)) {
          fs.unlinkSync(task.localFilePath);
        }
      } catch (_) {}
    }
    this.tasks.delete(taskId);
    this.rawUrlMap.delete(taskId);
    this.notifyAndPersist();
  }

  public deleteDrama(dramaId: string): void {
    const idsToDelete: string[] = [];
    this.tasks.forEach((task: DownloadTask) => {
      if (task.dramaId === dramaId) {
        idsToDelete.push(task.id);
      }
    });
    for (let i = 0; i < idsToDelete.length; i++) {
      this.delete(idsToDelete[i]);
    }
  }

  private notify(): void {
    const list = this.getTasks();
    this.listeners.forEach((listener: DownloadListener) => listener(list));
  }

  private notifyAndPersist(): void {
    const list = this.getTasks();
    this.listeners.forEach((listener: DownloadListener) => listener(list));
    LocalStore.getInstance().saveDownloadTasks(list);
  }
}
