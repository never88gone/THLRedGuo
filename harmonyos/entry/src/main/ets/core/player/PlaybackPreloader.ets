import { PlayResult } from '../../models/Episode';
import { CoreEngine } from '../engine/CoreEngine';
import { CencDecryptor } from './CencDecryptor';
import { DownloadManager } from '../download/DownloadManager';
import { LocalStore } from '../store/LocalStore';

interface CachedPlayEntry {
  result: PlayResult;
  expiresAtMs: number;
}

export class PlaybackPreloader {
  private static instance: PlaybackPreloader;
  private cache: Map<string, CachedPlayEntry> = new Map();
  private inFlight: Map<string, Promise<PlayResult | null>> = new Map();

  public static getInstance(): PlaybackPreloader {
    if (!PlaybackPreloader.instance) {
      PlaybackPreloader.instance = new PlaybackPreloader();
    }
    return PlaybackPreloader.instance;
  }

  private buildKey(dramaId: string, epIndex: number, quality: number): string {
    return `${dramaId}_${epIndex}_${quality}`;
  }

  private getValidCached(key: string): PlayResult | null {
    const entry = this.cache.get(key);
    if (!entry) return null;
    if (Date.now() < entry.expiresAtMs) {
      return entry.result;
    }
    this.cache.delete(key);
    return null;
  }

  public async resolveOrGet(
    dramaId: string,
    epIndex: number,
    flag: string,
    rawUrl: string,
    quality: number,
    avoidUrl: string = '',
    contentType: number = 0
  ): Promise<PlayResult | null> {
    const key = this.buildKey(dramaId, epIndex, quality);
    if (!avoidUrl) {
      const cached = this.getValidCached(key);
      if (cached) {
        return cached;
      }
      const existing = this.inFlight.get(key);
      if (existing) {
        return await existing;
      }
    } else {
      this.cache.delete(key);
    }

    const req = CoreEngine.getInstance().resolvePlayback(flag, rawUrl, quality, dramaId, avoidUrl, contentType);
    if (!avoidUrl) {
      this.inFlight.set(key, req);
    }
    try {
      const res = await req;
      if (res && res.url) {
        const expMs = res.expiresAt && res.expiresAt > 1000000000
          ? res.expiresAt * 1000 - 20000
          : Date.now() + 4 * 60 * 1000;
        if (this.cache.size >= 40) {
          const oldestKey = this.cache.keys().next().value as string | undefined;
          if (oldestKey) {
            this.cache.delete(oldestKey);
          }
        }
        this.cache.set(key, {
          result: res,
          expiresAtMs: expMs
        });
      }
      return res;
    } finally {
      if (!avoidUrl) {
        this.inFlight.delete(key);
      }
    }
  }

  public preloadEpisode(
    dramaId: string,
    epIndex: number,
    flag: string,
    rawUrl: string,
    quality: number
  ): void {
    if (!dramaId || !rawUrl) return;
    if (DownloadManager.getInstance().getCompletedFileForEpisode(dramaId, epIndex)) {
      return;
    }
    this.resolveOrGet(dramaId, epIndex, flag, rawUrl, quality).then((res: PlayResult | null) => {
      if (!res || !res.url) return;
      const ctx = LocalStore.getInstance().getContext();
      if (res.decryptionKey && ctx) {
        CencDecryptor.prepareLocalMedia(
          ctx,
          dramaId,
          epIndex,
          res.url,
          res.headers,
          res.decryptionKey
        ).catch(() => {});
      }
    }).catch(() => {});
  }
}
