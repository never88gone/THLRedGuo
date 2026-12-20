import { WatchHistoryItem } from '../store/LocalStore';
import { DramaItem } from '../../models/Drama';
import { SyncSnapshotPayload, WEBDAV_SYNC_FORMAT, WEBDAV_SYNC_VERSION } from './WebDavPayloadCodec';

const TOMBSTONE_TTL_MS: number = 30 * 24 * 60 * 60 * 1000;

export class CloudSyncMerger {
  private static normalizeFollows(items: string[]): string[] {
    const out: string[] = [];
    const seen = new Set<string>();
    for (let i = 0; i < items.length; i++) {
      const id = String(items[i] || '').trim();
      if (id && !seen.has(id)) {
        seen.add(id);
        out.push(id);
      }
    }
    return out;
  }

  private static mergeTombstones(
    a: Record<string, number>,
    b: Record<string, number>,
    nowMs: number
  ): Record<string, number> {
    const cutoff = nowMs - TOMBSTONE_TTL_MS;
    const merged: Record<string, number> = {};
    const keysA = Object.keys(a);
    for (let i = 0; i < keysA.length; i++) {
      const k = keysA[i];
      const ts = Number(a[k] || 0);
      if (k && ts > cutoff) merged[k] = ts;
    }
    const keysB = Object.keys(b);
    for (let i = 0; i < keysB.length; i++) {
      const k = keysB[i];
      const ts = Number(b[k] || 0);
      if (k && ts > cutoff && (merged[k] === undefined || ts > merged[k])) {
        merged[k] = ts;
      }
    }
    return merged;
  }

  public static merge(
    local: SyncSnapshotPayload,
    remote: SyncSnapshotPayload | null,
    base: SyncSnapshotPayload | null,
    nowMs: number = Date.now()
  ): SyncSnapshotPayload {
    const effectiveRemote: SyncSnapshotPayload = remote || {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: [],
      dramas: [],
      follows: [],
      deletedFollows: {},
      deletedHistory: {},
      settings: {
        source: local.settings.source,
        danmaku: local.settings.danmaku,
        speed: local.settings.speed,
        quality: local.settings.quality,
        autoAdvance: local.settings.autoAdvance,
        verticalEpisodeSwipe: local.settings.verticalEpisodeSwipe,
        quietEpisodeAdvance: local.settings.quietEpisodeAdvance,
        updatedAt: 0
      },
      meta: { device: '', updatedAtMs: 0 }
    };

    const deletedFollows = CloudSyncMerger.mergeTombstones(
      local.deletedFollows,
      effectiveRemote.deletedFollows,
      nowMs
    );
    const deletedHistory = CloudSyncMerger.mergeTombstones(
      local.deletedHistory,
      effectiveRemote.deletedHistory,
      nowMs
    );

    const localFollows = CloudSyncMerger.normalizeFollows(local.follows);
    const remoteFollows = CloudSyncMerger.normalizeFollows(effectiveRemote.follows);
    const localFollowSet = new Set<string>(localFollows);
    const remoteFollowSet = new Set<string>(remoteFollows);
    const baseFollowSet = new Set<string>(base ? CloudSyncMerger.normalizeFollows(base.follows) : []);

    const localUpdatedAt = local.meta.updatedAtMs || nowMs;
    const remoteUpdatedAt = effectiveRemote.meta.updatedAtMs || nowMs;

    if (base) {
      const baseArr = Array.from(baseFollowSet);
      for (let i = 0; i < baseArr.length; i++) {
        const id = baseArr[i];
        if (!localFollowSet.has(id) && deletedFollows[id] === undefined) {
          deletedFollows[id] = localUpdatedAt;
        }
        if (remote && !remoteFollowSet.has(id) && deletedFollows[id] === undefined) {
          deletedFollows[id] = remoteUpdatedAt;
        }
      }
    }

    const combinedFollows = CloudSyncMerger.normalizeFollows(localFollows.concat(remoteFollows));
    const revivedFollowIds = new Set<string>();
    const survivingFollows: string[] = [];
    for (let i = 0; i < combinedFollows.length; i++) {
      const id = combinedFollows[i];
      const delTs = deletedFollows[id];
      if (delTs !== undefined) {
        if (base && !baseFollowSet.has(id)) {
          const inLocal = localFollowSet.has(id) && localUpdatedAt > delTs;
          const inRemote = remoteFollowSet.has(id) && remoteUpdatedAt > delTs;
          if (!inLocal && !inRemote) {
            continue;
          }
          revivedFollowIds.add(id);
        } else if (!base) {
          const reAddedLocal = localFollowSet.has(id) && localUpdatedAt > delTs;
          const reAddedRemote = remoteFollowSet.has(id) && remoteUpdatedAt > delTs;
          if (!reAddedLocal && !reAddedRemote) {
            continue;
          }
          revivedFollowIds.add(id);
        } else {
          continue;
        }
      }
      survivingFollows.push(id);
    }

    const finalDeletedFollows: Record<string, number> = {};
    const deletedKeys = Object.keys(deletedFollows);
    for (let i = 0; i < deletedKeys.length; i++) {
      const k = deletedKeys[i];
      if (!revivedFollowIds.has(k)) {
        finalDeletedFollows[k] = deletedFollows[k];
      }
    }

    const historyMap = new Map<string, WatchHistoryItem>();
    for (let i = 0; i < effectiveRemote.history.length; i++) {
      const h = effectiveRemote.history[i];
      if (h && h.dramaId) historyMap.set(h.dramaId, h);
    }
    for (let i = 0; i < local.history.length; i++) {
      const h = local.history[i];
      if (!h || !h.dramaId) continue;
      const cur = historyMap.get(h.dramaId);
      if (!cur || (h.updatedAt || 0) >= (cur.updatedAt || 0)) {
        historyMap.set(h.dramaId, h);
      }
    }
    const mergedHistory: WatchHistoryItem[] = [];
    historyMap.forEach((h: WatchHistoryItem, id: string) => {
      const delTs = deletedHistory[id];
      if (delTs !== undefined && delTs >= (h.updatedAt || 0)) {
        return;
      }
      mergedHistory.push(h);
    });
    mergedHistory.sort((a: WatchHistoryItem, b: WatchHistoryItem) => (b.updatedAt || 0) - (a.updatedAt || 0));

    const dramaMap = new Map<string, DramaItem>();
    for (let i = 0; i < effectiveRemote.dramas.length; i++) {
      const d = effectiveRemote.dramas[i];
      if (d && d.id) dramaMap.set(d.id, d);
    }
    for (let i = 0; i < local.dramas.length; i++) {
      const d = local.dramas[i];
      if (d && d.id) dramaMap.set(d.id, d);
    }
    const survivingDramaSet = new Set<string>(survivingFollows);
    const mergedDramas: DramaItem[] = [];
    dramaMap.forEach((d: DramaItem) => {
      if (survivingDramaSet.has(d.id) || finalDeletedFollows[d.id] === undefined) {
        mergedDramas.push(d);
      }
    });

    const mergedSettings = (remote && effectiveRemote.settings.updatedAt > local.settings.updatedAt)
      ? effectiveRemote.settings
      : local.settings;

    return {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: mergedHistory.slice(0, 200),
      dramas: mergedDramas,
      follows: survivingFollows,
      deletedFollows: finalDeletedFollows,
      deletedHistory: deletedHistory,
      settings: mergedSettings,
      meta: {
        device: local.meta.device,
        updatedAtMs: nowMs
      }
    };
  }
}
