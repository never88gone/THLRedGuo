import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';
import { normalizeCoverUrl } from '../../common/CoverUtils';
import {
  base64ToBytes,
  detectImageExtension,
  isStandardImageBytes
} from '../../common/CoverDecoder';
import { CatPawJsRuntime } from './CatPawJsRuntime';
import { LocalStore } from '../store/LocalStore';
import { StorageHelper } from '../storage/StorageHelper';

const TAG = 'CoverCacheService';
const DOMAIN = 0x0000;
const MAX_CONCURRENT_COVERS = 8;
const MAX_COVER_FILES = 400;
const MAX_COVER_BYTES = 128 * 1024 * 1024;
const COVER_EXTENSIONS: string[] = ['.jpg', '.png', '.webp', '.gif', '.bmp', '.ico'];

interface CoverFileEntry {
  path: string;
  size: number;
  mtime: number;
}

function hashCoverKey(input: string): string {
  let h1 = 0x811c9dc5;
  let h2 = 0x01000193;
  for (let i = 0; i < input.length; i++) {
    const ch = input.charCodeAt(i);
    h1 ^= ch;
    h1 = Math.imul(h1, 0x01000193) >>> 0;
    h2 ^= (ch + i);
    h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`;
}

export class CoverCacheService {
  private static instance: CoverCacheService;
  private pendingCovers: Map<string, Promise<string>> = new Map();
  private activeDownloads: number = 0;
  private waiters: Array<() => void> = [];
  private lastPruneMs: number = 0;

  public static getInstance(): CoverCacheService {
    if (!CoverCacheService.instance) {
      CoverCacheService.instance = new CoverCacheService();
    }
    return CoverCacheService.instance;
  }

  public async resolveCover(rawUrl: string, force: boolean = false): Promise<string> {
    const coverUrl = normalizeCoverUrl(rawUrl);
    if (!coverUrl) return '';

    const runtime = CatPawJsRuntime.getInstance();
    if (!runtime.hasCoverFeature()) {
      return coverUrl;
    }

    const ctx = LocalStore.getInstance().getContext();
    if (!ctx) return coverUrl;

    const coversDir = StorageHelper.getCoversDir(ctx);
    const cacheKey = hashCoverKey(`hongguo|${coverUrl}`);

    if (!force) {
      const existingFile = this.findCachedCoverFile(coversDir, cacheKey);
      if (existingFile) {
        return `file://${existingFile}`;
      }
    }

    const pending = this.pendingCovers.get(cacheKey);
    if (pending) {
      return pending;
    }

    const task = this.fetchAndCacheCover(coversDir, cacheKey, coverUrl);
    this.pendingCovers.set(cacheKey, task);
    try {
      return await task;
    } finally {
      if (this.pendingCovers.get(cacheKey) === task) {
        this.pendingCovers.delete(cacheKey);
      }
    }
  }

  private findCachedCoverFile(coversDir: string, cacheKey: string): string {
    for (let i = 0; i < COVER_EXTENSIONS.length; i++) {
      const candidate = `${coversDir}/${cacheKey}${COVER_EXTENSIONS[i]}`;
      try {
        if (fs.accessSync(candidate)) {
          const stat = fs.statSync(candidate);
          if (stat.size > 16) {
            return candidate;
          }
        }
      } catch (_) {}
    }
    return '';
  }

  private async acquireSlot(): Promise<void> {
    if (this.activeDownloads < MAX_CONCURRENT_COVERS) {
      this.activeDownloads++;
      return;
    }
    await new Promise<void>((resolve) => {
      this.waiters.push(resolve);
    });
  }

  private releaseSlot(): void {
    if (this.waiters.length > 0) {
      const next = this.waiters.shift();
      if (next) next();
      return;
    }
    if (this.activeDownloads > 0) {
      this.activeDownloads--;
    }
  }

  private async fetchAndCacheCover(coversDir: string, cacheKey: string, coverUrl: string): Promise<string> {
    await this.acquireSlot();
    try {
      const runtime = CatPawJsRuntime.getInstance();
      const resolved = await runtime.resolveCoverHook(coverUrl);
      if (!resolved) {
        return coverUrl;
      }

      let imageBytes: Uint8Array | null = null;
      const blobId = String(resolved['blobId'] || '').trim();
      const rawData = String(resolved['data'] || '').trim();

      if (blobId) {
        imageBytes = runtime.takeBlob(blobId);
      } else if (rawData) {
        imageBytes = base64ToBytes(rawData);
      } else {
        const targetUrl = String(resolved['url'] || '').trim() || coverUrl;
        if (!targetUrl.startsWith('http://') && !targetUrl.startsWith('https://')) {
          return coverUrl;
        }
        const headers: Record<string, string> = {};
        const rawHeaders = (resolved['header'] || resolved['headers']) as Record<string, Object> | undefined;
        if (rawHeaders && typeof rawHeaders === 'object') {
          const keys = Object.keys(rawHeaders);
          for (let i = 0; i < keys.length; i++) {
            const k = keys[i].trim();
            if (k && rawHeaders[k] !== undefined && rawHeaders[k] !== null) {
              headers[k] = String(rawHeaders[k]);
            }
          }
        }
        const req = http.createHttp();
        try {
          const resp = await req.request(targetUrl, {
            method: http.RequestMethod.GET,
            header: headers,
            expectDataType: http.HttpDataType.ARRAY_BUFFER,
            connectTimeout: 10000,
            readTimeout: 15000
          });
          if (resp.responseCode >= 200 && resp.responseCode < 300 && resp.result instanceof ArrayBuffer) {
            imageBytes = new Uint8Array(resp.result as ArrayBuffer);
          }
        } finally {
          try { req.destroy(); } catch (_) {}
        }
      }

      if (!imageBytes || !isStandardImageBytes(imageBytes)) {
        return coverUrl;
      }

      const ext = detectImageExtension(imageBytes) || '.jpg';
      const targetPath = `${coversDir}/${cacheKey}${ext}`;
      const tempPath = `${targetPath}.${Date.now()}.part`;
      const outFile = fs.openSync(tempPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(outFile.fd, imageBytes.buffer.slice(imageBytes.byteOffset, imageBytes.byteOffset + imageBytes.byteLength));
      } finally {
        fs.closeSync(outFile);
      }
      try {
        if (fs.accessSync(targetPath)) {
          fs.unlinkSync(targetPath);
        }
      } catch (_) {}
      fs.renameSync(tempPath, targetPath);
      this.pruneCacheIfNeeded(coversDir);
      return `file://${targetPath}`;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'fetchAndCacheCover fallback: %{public}s', JSON.stringify(e));
      return coverUrl;
    } finally {
      this.releaseSlot();
    }
  }

  private pruneCacheIfNeeded(coversDir: string): void {
    const now = Date.now();
    if (now - this.lastPruneMs < 30000) return;
    this.lastPruneMs = now;
    try {
      const names = fs.listFileSync(coversDir);
      const entries: CoverFileEntry[] = [];
      let totalBytes = 0;
      for (let i = 0; i < names.length; i++) {
        const full = `${coversDir}/${names[i]}`;
        try {
          const stat = fs.statSync(full);
          if (names[i].endsWith('.part')) {
            if (now - stat.mtime * 1000 > 120000) {
              fs.unlinkSync(full);
            }
            continue;
          }
          entries.push({ path: full, size: stat.size, mtime: stat.mtime });
          totalBytes += stat.size;
        } catch (_) {}
      }
      if (entries.length <= MAX_COVER_FILES && totalBytes <= MAX_COVER_BYTES) {
        return;
      }
      entries.sort((a: CoverFileEntry, b: CoverFileEntry) => a.mtime - b.mtime);
      let remaining = entries.length;
      for (let i = 0; i < entries.length; i++) {
        if (remaining <= MAX_COVER_FILES && totalBytes <= MAX_COVER_BYTES) break;
        try {
          fs.unlinkSync(entries[i].path);
          remaining--;
          totalBytes -= entries[i].size;
        } catch (_) {}
      }
    } catch (_) {}
  }
}
