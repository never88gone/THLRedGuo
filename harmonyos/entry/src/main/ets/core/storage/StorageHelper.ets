import fs from '@ohos.file.fs';
import statvfs from '@ohos.file.statvfs';
import Context from '@ohos.app.ability.common';

export interface StorageSummary {
  freeBytes: number;
  downloadsBytes: number;
  cacheBytes: number;
  downloadsDir: string;
}

export function formatStorageBytes(bytes: number): string {
  if (bytes < 0) return '暂不可用';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export class StorageHelper {
  public static getDownloadsDir(ctx: Context.UIAbilityContext): string {
    const dir = `${ctx.filesDir}/downloads`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_) {}
    return dir;
  }

  public static getExportsDir(ctx: Context.UIAbilityContext): string {
    const dir = `${ctx.filesDir}/exports`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_) {}
    return dir;
  }

  public static getCoversDir(ctx: Context.UIAbilityContext): string {
    const dir = `${ctx.cacheDir}/covers`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_) {}
    return dir;
  }

  public static getDirectorySize(dirPath: string): number {
    let total = 0;
    try {
      if (!fs.accessSync(dirPath)) return 0;
      const entries = fs.listFileSync(dirPath);
      for (let i = 0; i < entries.length; i++) {
        const full = `${dirPath}/${entries[i]}`;
        try {
          const stat = fs.statSync(full);
          if (stat.isDirectory()) {
            total += StorageHelper.getDirectorySize(full);
          } else {
            total += stat.size;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return total;
  }

  public static getSummary(ctx: Context.UIAbilityContext | null): StorageSummary {
    if (!ctx) {
      return { freeBytes: -1, downloadsBytes: 0, cacheBytes: 0, downloadsDir: '' };
    }
    const downloadsDir = StorageHelper.getDownloadsDir(ctx);
    let freeBytes = -1;
    try {
      freeBytes = statvfs.getFreeSizeSync(ctx.filesDir);
    } catch (_) {}
    const downloadsBytes = StorageHelper.getDirectorySize(downloadsDir);
    const cacheBytes = StorageHelper.getDirectorySize(ctx.cacheDir);
    return {
      freeBytes,
      downloadsBytes,
      cacheBytes,
      downloadsDir
    };
  }

  public static clearCache(ctx: Context.UIAbilityContext | null): number {
    if (!ctx) return 0;
    const before = StorageHelper.getDirectorySize(ctx.cacheDir);
    StorageHelper.removeChildren(ctx.cacheDir);
    const after = StorageHelper.getDirectorySize(ctx.cacheDir);
    return Math.max(0, before - after);
  }

  private static removeChildren(dirPath: string): void {
    try {
      if (!fs.accessSync(dirPath)) return;
      const entries = fs.listFileSync(dirPath);
      for (let i = 0; i < entries.length; i++) {
        const full = `${dirPath}/${entries[i]}`;
        try {
          const stat = fs.statSync(full);
          if (stat.isDirectory()) {
            fs.rmdirSync(full);
          } else {
            fs.unlinkSync(full);
          }
        } catch (_) {}
      }
    } catch (_) {}
  }
}
