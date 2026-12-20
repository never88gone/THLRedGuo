import deviceInfo from '@ohos.deviceInfo';
import { Constants } from '../../common/Constants';
import { LocalStore } from '../store/LocalStore';
import { RuntimeLogger } from '../log/RuntimeLogger';
import { DramaItem } from '../../models/Drama';
import { WebDavClient, WebDavConfig } from './WebDavClient';
import {
  WebDavPayloadCodec,
  SyncSnapshotPayload,
  WEBDAV_SYNC_FORMAT,
  WEBDAV_SYNC_VERSION
} from './WebDavPayloadCodec';
import { CloudSyncMerger } from './CloudSyncMerger';

export interface WebDavStoredState {
  config: WebDavConfig;
  lastSyncMs: number;
  lastStatusText: string;
}

export interface WebDavSyncOutcome {
  historyCount: number;
  favoritesCount: number;
  followsCount: number;
  hadRemote: boolean;
  syncedAtMs: number;
}

export class WebDavSyncService {
  private static instance: WebDavSyncService;
  private client: WebDavClient = new WebDavClient();

  public static getInstance(): WebDavSyncService {
    if (!WebDavSyncService.instance) {
      WebDavSyncService.instance = new WebDavSyncService();
    }
    return WebDavSyncService.instance;
  }

  public async loadState(): Promise<WebDavStoredState> {
    const raw = await LocalStore.getInstance().getString(Constants.KEY_WEBDAV_CONFIG, '');
    const defaultCfg: WebDavConfig = {
      serverUrl: 'https://dav.jianguoyun.com/dav/',
      username: '',
      password: '',
      remotePath: 'thl_redlook/sync.json',
      encryptionPassword: ''
    };
    if (!raw) {
      return { config: defaultCfg, lastSyncMs: 0, lastStatusText: '尚未同步' };
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const cfgRaw = (parsed['config'] || parsed) as Record<string, Object>;
      return {
        config: {
          serverUrl: String(cfgRaw['serverUrl'] || defaultCfg.serverUrl),
          username: String(cfgRaw['username'] || ''),
          password: String(cfgRaw['password'] || ''),
          remotePath: String(cfgRaw['remotePath'] || defaultCfg.remotePath),
          encryptionPassword: String(cfgRaw['encryptionPassword'] || '')
        },
        lastSyncMs: Number(parsed['lastSyncMs'] || 0),
        lastStatusText: String(parsed['lastStatusText'] || '已配置')
      };
    } catch {
      return { config: defaultCfg, lastSyncMs: 0, lastStatusText: '尚未同步' };
    }
  }

  public async saveState(state: WebDavStoredState): Promise<void> {
    await LocalStore.getInstance().putString(Constants.KEY_WEBDAV_CONFIG, JSON.stringify(state));
  }

  public async testConnection(config: WebDavConfig): Promise<void> {
    await this.client.testConnection(config);
    RuntimeLogger.getInstance().info('WebDavSync', `WebDAV 连通性测试成功: ${config.serverUrl}`);
  }

  private async buildLocalSnapshot(nowMs: number): Promise<SyncSnapshotPayload> {
    const store = LocalStore.getInstance();
    const prefs = store.getPlaybackPreferences();
    const favs = await store.getFavorites();
    const subs = await store.getLocalSubscriptions();
    const followSet = new Set<string>(subs);
    for (let i = 0; i < favs.length; i++) {
      if (favs[i].id) followSet.add(favs[i].id);
    }
    return {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: await store.getHistory(),
      dramas: favs,
      follows: Array.from(followSet),
      deletedFollows: await store.getDeletedFollows(),
      deletedHistory: await store.getDeletedHistory(),
      settings: {
        source: await store.getActiveSource(),
        danmaku: prefs.danmaku,
        speed: prefs.speed,
        quality: prefs.quality,
        autoAdvance: prefs.autoAdvance,
        verticalEpisodeSwipe: prefs.verticalEpisodeSwipe,
        quietEpisodeAdvance: prefs.quietEpisodeAdvance,
        updatedAt: prefs.sourceUpdatedAt || nowMs
      },
      meta: {
        device: deviceInfo.marketName || 'HarmonyOS',
        updatedAtMs: nowMs
      }
    };
  }

  private async loadBaseSnapshot(): Promise<SyncSnapshotPayload | null> {
    const raw = await LocalStore.getInstance().getString(Constants.KEY_WEBDAV_LAST_SYNC, '');
    if (!raw) return null;
    try {
      return JSON.parse(raw) as SyncSnapshotPayload;
    } catch {
      return null;
    }
  }

  private async applyMergedSnapshot(merged: SyncSnapshotPayload): Promise<void> {
    const store = LocalStore.getInstance();
    await store.replaceWatchHistory(merged.history);

    const followSet = new Set<string>(merged.follows);
    const filteredDramas: DramaItem[] = [];
    const seenDramaIds = new Set<string>();
    for (let i = 0; i < merged.dramas.length; i++) {
      const d = merged.dramas[i];
      if (!d || !d.id) continue;
      if (followSet.size === 0 || followSet.has(d.id)) {
        if (!seenDramaIds.has(d.id)) {
          seenDramaIds.add(d.id);
          filteredDramas.push(d);
        }
      }
    }
    await store.replaceFavorites(filteredDramas);
    await store.replaceLocalSubscriptions(merged.follows);
    await store.saveDeletedFollows(merged.deletedFollows);
    await store.saveDeletedHistory(merged.deletedHistory);

    const prefs = store.getPlaybackPreferences();
    if (merged.settings.updatedAt > prefs.sourceUpdatedAt) {
      prefs.danmaku = merged.settings.danmaku;
      if (merged.settings.speed > 0) prefs.speed = merged.settings.speed;
      prefs.quality = merged.settings.quality;
      prefs.autoAdvance = merged.settings.autoAdvance;
      prefs.verticalEpisodeSwipe = merged.settings.verticalEpisodeSwipe;
      prefs.quietEpisodeAdvance = merged.settings.quietEpisodeAdvance;
      prefs.sourceUpdatedAt = merged.settings.updatedAt;
      await store.savePlaybackPreferences(prefs);
    }

    await store.putString(Constants.KEY_WEBDAV_LAST_SYNC, JSON.stringify(merged));
  }

  public async syncNow(config: WebDavConfig): Promise<WebDavSyncOutcome> {
    const nowMs = Date.now();
    const localSnapshot = await this.buildLocalSnapshot(nowMs);
    const baseSnapshot = await this.loadBaseSnapshot();

    const remoteRaw = await this.client.getRemoteText(config);
    let remoteSnapshot: SyncSnapshotPayload | null = null;
    if (remoteRaw && remoteRaw.trim().length > 0) {
      remoteSnapshot = await WebDavPayloadCodec.decodeSnapshot(remoteRaw, config.encryptionPassword);
    }

    const merged = CloudSyncMerger.merge(localSnapshot, remoteSnapshot, baseSnapshot, nowMs);
    const encoded = await WebDavPayloadCodec.encodeSnapshot(merged, config.encryptionPassword);
    await this.client.putRemoteText(config, encoded);
    await this.applyMergedSnapshot(merged);

    const statusText = `同步完成 · 历史 ${merged.history.length} · 追剧 ${merged.dramas.length}`;
    await this.saveState({
      config: config,
      lastSyncMs: nowMs,
      lastStatusText: statusText
    });
    RuntimeLogger.getInstance().info('WebDavSync', statusText);
    return {
      historyCount: merged.history.length,
      favoritesCount: merged.dramas.length,
      followsCount: merged.follows.length,
      hadRemote: Boolean(remoteSnapshot),
      syncedAtMs: nowMs
    };
  }
}
