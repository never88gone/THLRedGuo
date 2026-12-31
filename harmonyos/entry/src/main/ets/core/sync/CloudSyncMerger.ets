import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { WatchHistoryItem } from '../store/LocalStore';
import { DramaItem } from '../../models/Drama';
import {
  SyncSnapshotPayload,
  WEBDAV_SYNC_FORMAT,
  WEBDAV_SYNC_VERSION,
  WEBDAV_MAX_HISTORY_COUNT,
  toCanonicalDramaId
} from './WebDavPayloadCodec';

const TOMBSTONE_TTL_MS: number = 30 * 24 * 60 * 60 * 1000;

function followStatusRank(status: string): number {
  if (status === 'watched') return 2;
  if (status === 'watching') return 1;
  return 0;
}

function mergeDramaMeta(existing: DramaItem | undefined, incoming: DramaItem): DramaItem {
  if (!existing) return incoming;
  return {
    id: incoming.id || existing.id,
    title: incoming.title && incoming.title !== '短剧' ? incoming.title : (existing.title || incoming.title),
    coverUrl: incoming.coverUrl || existing.coverUrl,
    remarks: incoming.remarks || existing.remarks,
    episodeCount: (incoming.episodeCount && incoming.episodeCount > 0) ? incoming.episodeCount : existing.episodeCount,
    intro: incoming.intro || existing.intro,
    tags: (incoming.tags && incoming.tags.length > 0) ? incoming.tags : existing.tags,
    category: incoming.category || existing.category,
    source: incoming.source || existing.source,
    author: incoming.author || existing.author,
    heat: incoming.heat || existing.heat,
    onlineDate: incoming.onlineDate || existing.onlineDate,
    releaseStatus: incoming.releaseStatus || existing.releaseStatus,
    onlineSubscribed: incoming.onlineSubscribed !== undefined ? incoming.onlineSubscribed : existing.onlineSubscribed,
    contentType: incoming.contentType || existing.contentType,
    itemType: incoming.itemType || existing.itemType
  };
}

export class CloudSyncMerger {
  private static normalizeFollows(items: string[], defaultSource: string): string[] {
    const out: string[] = [];
    const seen = new Set<string>();
    for (let i = 0; i < items.length; i++) {
      const id = toCanonicalDramaId(items[i], defaultSource);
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
    defaultSource: string,
    nowMs: number
  ): Record<string, number> {
    const cutoff = nowMs - TOMBSTONE_TTL_MS;
    const merged: Record<string, number> = {};
    const keysA = Object.keys(a);
    for (let i = 0; i < keysA.length; i++) {
      const k = toCanonicalDramaId(keysA[i], defaultSource);
      const ts = Number(a[keysA[i]] || 0);
      if (k && ts > cutoff) {
        if (merged[k] === undefined || ts > merged[k]) {
          merged[k] = ts;
        }
      }
    }
    const keysB = Object.keys(b);
    for (let i = 0; i < keysB.length; i++) {
      const k = toCanonicalDramaId(keysB[i], defaultSource);
      const ts = Number(b[keysB[i]] || 0);
      if (k && ts > cutoff && (merged[k] === undefined || ts > merged[k])) {
        merged[k] = ts;
      }
    }
    return merged;
  }

  public static async canonicalDigest(snapshot: SyncSnapshotPayload): Promise<string> {
    const defaultSource = snapshot.settings.source || 'hongguo';
    const historyRows = snapshot.history
      .slice(0, WEBDAV_MAX_HISTORY_COUNT)
      .slice()
      .sort((a: WatchHistoryItem, b: WatchHistoryItem) =>
        toCanonicalDramaId(a.dramaId, defaultSource).localeCompare(toCanonicalDramaId(b.dramaId, defaultSource))
      );
    const orderedDramas = snapshot.dramas
      .slice()
      .sort((a: DramaItem, b: DramaItem) =>
        toCanonicalDramaId(a.id, a.source || defaultSource).localeCompare(toCanonicalDramaId(b.id, b.source || defaultSource))
      );
    const delFollowKeys = Object.keys(snapshot.deletedFollows).sort();
    const delHistKeys = Object.keys(snapshot.deletedHistory).sort();
    const followKeys = Object.keys(snapshot.followStates).sort();

    const histDigest: Array<Record<string, Object>> = [];
    for (let i = 0; i < historyRows.length; i++) {
      const h = historyRows[i];
      histDigest.push({
        'id': toCanonicalDramaId(h.dramaId, defaultSource),
        'ep': h.episodeIndex,
        'pos': Math.round(h.positionMs / 1000.0),
        'dur': Math.round(h.durationMs / 1000.0),
        'ts': h.updatedAt
      });
    }
    const dramaDigest: string[] = [];
    for (let i = 0; i < orderedDramas.length; i++) {
      dramaDigest.push(toCanonicalDramaId(orderedDramas[i].id, orderedDramas[i].source || defaultSource));
    }
    const followsDigest: Record<string, string> = {};
    for (let i = 0; i < followKeys.length; i++) {
      followsDigest[followKeys[i]] = snapshot.followStates[followKeys[i]];
    }
    const dfDigest: Record<string, number> = {};
    for (let i = 0; i < delFollowKeys.length; i++) {
      dfDigest[delFollowKeys[i]] = snapshot.deletedFollows[delFollowKeys[i]];
    }
    const dhDigest: Record<string, number> = {};
    for (let i = 0; i < delHistKeys.length; i++) {
      dhDigest[delHistKeys[i]] = snapshot.deletedHistory[delHistKeys[i]];
    }
    const digestPayload = JSON.stringify({
      'history': histDigest,
      'dramas': dramaDigest,
      'follows': followsDigest,
      'deletedFollows': dfDigest,
      'deletedHistory': dhDigest,
      'source': defaultSource,
      'danmaku': Boolean(snapshot.settings.danmaku)
    });
    const sha256 = cryptoFramework.createMd('SHA256');
    await sha256.update({ data: new util.TextEncoder().encodeInto(digestPayload) });
    const mdBlob = await sha256.digest();
    const hexParts: string[] = [];
    for (let i = 0; i < mdBlob.data.length; i++) {
      hexParts.push(mdBlob.data[i].toString(16).padStart(2, '0'));
    }
    return hexParts.join('');
  }

  public static merge(
    local: SyncSnapshotPayload,
    remote: SyncSnapshotPayload | null,
    base: SyncSnapshotPayload | null,
    nowMs: number = Date.now()
  ): SyncSnapshotPayload {
    const defaultSource = local.settings.source || 'hongguo';
    const effectiveRemote: SyncSnapshotPayload = remote || {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: [],
      dramas: [],
      follows: [],
      followStates: {},
      deletedFollows: {},
      deletedHistory: {},
      settings: {
        source: defaultSource,
        danmaku: local.settings.danmaku,
        updatedAt: 0
      },
      meta: { device: '', updatedAtMs: 0 }
    };

    const deletedFollows = CloudSyncMerger.mergeTombstones(
      local.deletedFollows,
      effectiveRemote.deletedFollows,
      defaultSource,
      nowMs
    );
    const deletedHistory = CloudSyncMerger.mergeTombstones(
      local.deletedHistory,
      effectiveRemote.deletedHistory,
      defaultSource,
      nowMs
    );

    const localFollows = CloudSyncMerger.normalizeFollows(local.follows, defaultSource);
    const remoteFollows = CloudSyncMerger.normalizeFollows(effectiveRemote.follows, defaultSource);
    const localFollowSet = new Set<string>(localFollows);
    const remoteFollowSet = new Set<string>(remoteFollows);
    const baseFollowSet = new Set<string>(base ? CloudSyncMerger.normalizeFollows(base.follows, defaultSource) : []);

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

    const combinedFollows = CloudSyncMerger.normalizeFollows(localFollows.concat(remoteFollows), defaultSource);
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
    const deletedFollowKeys = Object.keys(deletedFollows);
    for (let i = 0; i < deletedFollowKeys.length; i++) {
      const k = deletedFollowKeys[i];
      if (!revivedFollowIds.has(k)) {
        finalDeletedFollows[k] = deletedFollows[k];
      }
    }

    // 历史记录合并（完全对齐 Flutter CloudSyncMerger：同剧取 updatedAt 最新，大于墓碑时间则复活清除墓碑）
    const finalDeletedHistory: Record<string, number> = {};
    const dhKeys = Object.keys(deletedHistory);
    for (let i = 0; i < dhKeys.length; i++) {
      finalDeletedHistory[dhKeys[i]] = deletedHistory[dhKeys[i]];
    }

    const historyMap = new Map<string, WatchHistoryItem>();
    const processHistoryItem = (item: WatchHistoryItem) => {
      const cid = toCanonicalDramaId(item.dramaId, defaultSource);
      if (!cid) return;
      const delTs = finalDeletedHistory[cid];
      const itemTs = item.updatedAt || 0;
      if (delTs !== undefined) {
        if (itemTs <= delTs) {
          return;
        }
        finalDeletedHistory[cid] = 0;
      }
      const existing = historyMap.get(cid);
      if (!existing || itemTs > (existing.updatedAt || 0)) {
        historyMap.set(cid, {
          dramaId: cid,
          dramaTitle: item.dramaTitle || existing?.dramaTitle || '短剧',
          coverUrl: item.coverUrl || existing?.coverUrl || '',
          episodeIndex: item.episodeIndex > 0 ? item.episodeIndex : (existing?.episodeIndex || 1),
          positionMs: item.positionMs >= 0 ? item.positionMs : (existing?.positionMs || 0),
          durationMs: item.durationMs >= 0 ? item.durationMs : (existing?.durationMs || 0),
          updatedAt: itemTs
        });
      }
    };

    for (let i = 0; i < local.history.length; i++) {
      processHistoryItem(local.history[i]);
    }
    for (let i = 0; i < effectiveRemote.history.length; i++) {
      processHistoryItem(effectiveRemote.history[i]);
    }

    const cleanedDeletedHistory: Record<string, number> = {};
    const rawDhKeys = Object.keys(finalDeletedHistory);
    for (let i = 0; i < rawDhKeys.length; i++) {
      const k = rawDhKeys[i];
      if (finalDeletedHistory[k] > 0) {
        cleanedDeletedHistory[k] = finalDeletedHistory[k];
      }
    }

    const mergedHistory: WatchHistoryItem[] = Array.from(historyMap.values()).sort(
      (a: WatchHistoryItem, b: WatchHistoryItem) => {
        const order = (b.updatedAt || 0) - (a.updatedAt || 0);
        return order !== 0 ? order : a.dramaId.localeCompare(b.dramaId);
      }
    );

    // 追剧元数据与状态合并
    const dramaMap = new Map<string, DramaItem>();
    for (let i = 0; i < local.dramas.length; i++) {
      const d = local.dramas[i];
      if (!d || !d.id) continue;
      const cid = toCanonicalDramaId(d.id, d.source || defaultSource);
      if (finalDeletedFollows[cid] !== undefined) continue;
      dramaMap.set(cid, mergeDramaMeta(dramaMap.get(cid), {
        id: cid,
        title: d.title,
        coverUrl: d.coverUrl,
        remarks: d.remarks,
        episodeCount: d.episodeCount,
        intro: d.intro,
        tags: d.tags,
        category: d.category,
        source: d.source || defaultSource,
        author: d.author,
        heat: d.heat,
        onlineDate: d.onlineDate,
        releaseStatus: d.releaseStatus,
        onlineSubscribed: d.onlineSubscribed,
        contentType: d.contentType,
        itemType: d.itemType
      }));
    }
    for (let i = 0; i < effectiveRemote.dramas.length; i++) {
      const d = effectiveRemote.dramas[i];
      if (!d || !d.id) continue;
      const cid = toCanonicalDramaId(d.id, d.source || defaultSource);
      if (finalDeletedFollows[cid] !== undefined) continue;
      dramaMap.set(cid, mergeDramaMeta(dramaMap.get(cid), {
        id: cid,
        title: d.title,
        coverUrl: d.coverUrl,
        remarks: d.remarks,
        episodeCount: d.episodeCount,
        intro: d.intro,
        tags: d.tags,
        category: d.category,
        source: d.source || defaultSource,
        author: d.author,
        heat: d.heat,
        onlineDate: d.onlineDate,
        releaseStatus: d.releaseStatus,
        onlineSubscribed: d.onlineSubscribed,
        contentType: d.contentType,
        itemType: d.itemType
      }));
    }

    const mergedDramas: DramaItem[] = Array.from(dramaMap.values());
    const finalFollowStates: Record<string, string> = {};
    for (let i = 0; i < mergedDramas.length; i++) {
      const cid = mergedDramas[i].id;
      const ls = local.followStates[cid] || '';
      const rs = effectiveRemote.followStates[cid] || '';
      if (ls && rs) {
        finalFollowStates[cid] = followStatusRank(ls) >= followStatusRank(rs) ? ls : rs;
      } else if (ls || rs) {
        finalFollowStates[cid] = ls || rs;
      } else {
        const hist = historyMap.get(cid);
        if (hist && hist.positionMs > 0) {
          const epTotal = mergedDramas[i].episodeCount || 0;
          const finished = hist.durationMs > 1000 && hist.positionMs >= hist.durationMs - 1000;
          finalFollowStates[cid] = (epTotal > 0 && finished && hist.episodeIndex >= epTotal) ? 'watched' : 'watching';
        } else {
          finalFollowStates[cid] = 'planned';
        }
      }
    }

    const mergedSettings = (remote && effectiveRemote.settings.updatedAt > local.settings.updatedAt)
      ? effectiveRemote.settings
      : local.settings;

    return {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: mergedHistory.slice(0, WEBDAV_MAX_HISTORY_COUNT),
      dramas: mergedDramas,
      follows: survivingFollows,
      followStates: finalFollowStates,
      deletedFollows: finalDeletedFollows,
      deletedHistory: cleanedDeletedHistory,
      settings: mergedSettings,
      meta: {
        device: local.meta.device,
        updatedAtMs: nowMs
      }
    };
  }
}
