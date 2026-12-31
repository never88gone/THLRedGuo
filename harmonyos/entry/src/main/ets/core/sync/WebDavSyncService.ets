import deviceInfo from '@ohos.deviceInfo';
import { Constants } from '../../common/Constants';
import { LocalStore, WatchHistoryItem } from '../store/LocalStore';
import { RuntimeLogger } from '../log/RuntimeLogger';
import { DramaItem } from '../../models/Drama';
import {
  WebDavClient,
  WebDavConfig,
  WebDavSyncError,
  DEFAULT_WEBDAV_FOLDER,
  DEFAULT_WEBDAV_FILE_NAME
} from './WebDavClient';
import {
  WebDavPayloadCodec,
  SyncSnapshotPayload,
  WEBDAV_SYNC_FORMAT,
  WEBDAV_SYNC_VERSION,
  WEBDAV_MAX_HISTORY_COUNT,
  toCanonicalDramaId,
  toLocalDramaId
} from './WebDavPayloadCodec';
import { CloudSyncMerger } from './CloudSyncMerger';

export type WebDavSyncMode = 'merge' | 'uploadOverwrite' | 'downloadOverwrite';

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

export type WebDavStateListener = () => void;

export class WebDavSyncService {
  private static instance: WebDavSyncService;
  private client: WebDavClient = new WebDavClient();
  private initialized: boolean = false;
  private syncing: boolean = false;
  private syncPending: boolean = false;
  private debounceTimer: number = -1;
  private listeners: Set<WebDavStateListener> = new Set();
  private liveStatusText: string = '';

  public static getInstance(): WebDavSyncService {
    if (!WebDavSyncService.instance) {
      WebDavSyncService.instance = new WebDavSyncService();
    }
    return WebDavSyncService.instance;
  }

  public isSyncingNow(): boolean {
    return this.syncing;
  }

  public getLiveStatusText(): string {
    return this.liveStatusText;
  }

  public addListener(listener: WebDavStateListener): void {
    this.listeners.add(listener);
  }

  public removeListener(listener: WebDavStateListener): void {
    this.listeners.delete(listener);
  }

  private notifyListeners(): void {
    const nextVer = (AppStorage.get<number>('webDavSyncVersion') || 0) + 1;
    AppStorage.setOrCreate<number>('webDavSyncVersion', nextVer);
    this.listeners.forEach((fn: WebDavStateListener) => {
      try {
        fn();
      } catch (_) {}
    });
  }

  public isConfigComplete(config: WebDavConfig): boolean {
    return Boolean(
      config.serverUrl &&
      config.serverUrl.trim().length > 0 &&
      config.username &&
      config.username.trim().length > 0 &&
      config.password &&
      config.password.length > 0
    );
  }

  public getEffectiveEncryptionPassword(config: WebDavConfig): string {
    return config.encryptionEnabled ? config.encryptionPassword.trim() : '';
  }

  public async initialize(): Promise<void> {
    if (this.initialized) return;
    this.initialized = true;
    LocalStore.getInstance().setSyncMutationListener(() => {
      this.scheduleSync();
    });
    const state = await this.loadState();
    if (state.config.enabled && this.isConfigComplete(state.config)) {
      setTimeout(() => {
        this.triggerAutoSync();
      }, 1100);
    }
  }

  public onAppForeground(): void {
    this.triggerAutoSync();
  }

  private triggerAutoSync(): void {
    this.loadState().then((state: WebDavStoredState) => {
      if (state.config.enabled && this.isConfigComplete(state.config)) {
        this.syncNow(state.config, 'merge').catch((err: Object) => {
          const msg = WebDavClient.formatErrorMessage(err, '自动同步失败');
          RuntimeLogger.getInstance().warn('WebDavSync', `自动同步失败: ${msg}`);
        });
      }
    }).catch(() => {});
  }

  public scheduleSync(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    this.debounceTimer = setTimeout(() => {
      this.debounceTimer = -1;
      this.triggerAutoSync();
    }, 2000);
  }

  public async loadState(): Promise<WebDavStoredState> {
    const raw = await LocalStore.getInstance().getString(Constants.KEY_WEBDAV_CONFIG, '');
    const defaultCfg: WebDavConfig = {
      enabled: false,
      serverUrl: 'https://dav.jianguoyun.com/dav/',
      username: '',
      password: '',
      remoteFolder: DEFAULT_WEBDAV_FOLDER,
      fileName: DEFAULT_WEBDAV_FILE_NAME,
      encryptionEnabled: false,
      encryptionPassword: ''
    };
    if (!raw) {
      return { config: defaultCfg, lastSyncMs: 0, lastStatusText: '未开启' };
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const cfgRaw = (parsed['config'] || parsed) as Record<string, Object>;
      const legacyRemotePath = String(cfgRaw['remotePath'] || '');
      let folder = cfgRaw['remoteFolder'] !== undefined ? String(cfgRaw['remoteFolder']) : '';
      let fileName = cfgRaw['fileName'] !== undefined ? String(cfgRaw['fileName']) : '';
      if (!folder && !fileName) {
        if (legacyRemotePath) {
          const split = WebDavClient.splitLegacyRemotePath(legacyRemotePath);
          folder = split[0];
          fileName = split[1];
        } else {
          folder = DEFAULT_WEBDAV_FOLDER;
          fileName = DEFAULT_WEBDAV_FILE_NAME;
        }
      } else {
        folder = folder.trim() ? folder : DEFAULT_WEBDAV_FOLDER;
        fileName = fileName.trim() ? fileName : DEFAULT_WEBDAV_FILE_NAME;
      }
      const encPass = String(cfgRaw['encryptionPassword'] || '');
      const encEnabled = cfgRaw['encryptionEnabled'] !== undefined
        ? Boolean(cfgRaw['encryptionEnabled'])
        : Boolean(encPass.trim().length > 0);
      return {
        config: {
          enabled: Boolean(cfgRaw['enabled']),
          serverUrl: String(cfgRaw['serverUrl'] || defaultCfg.serverUrl),
          username: String(cfgRaw['username'] || ''),
          password: String(cfgRaw['password'] || ''),
          remoteFolder: folder,
          fileName: fileName,
          encryptionEnabled: encEnabled,
          encryptionPassword: encPass
        },
        lastSyncMs: Number(parsed['lastSyncMs'] || 0),
        lastStatusText: String(parsed['lastStatusText'] || (Boolean(cfgRaw['enabled']) ? '就绪' : '已配置'))
      };
    } catch {
      return { config: defaultCfg, lastSyncMs: 0, lastStatusText: '未开启' };
    }
  }

  public async saveState(state: WebDavStoredState): Promise<void> {
    const normalizedFolder = state.config.remoteFolder.trim() || DEFAULT_WEBDAV_FOLDER;
    const normalizedFile = state.config.fileName.trim()
      ? WebDavClient.validateFileName(state.config.fileName)
      : DEFAULT_WEBDAV_FILE_NAME;
    const normalizedUrl = state.config.serverUrl.trim()
      ? WebDavClient.validateAndNormalizeBaseUrl(state.config.serverUrl)
      : '';
    if (normalizedFolder && normalizedFolder !== '/') {
      WebDavClient.normalizeFolderSegments(normalizedFolder);
    }
    if (state.config.encryptionEnabled && !state.config.encryptionPassword.trim()) {
      throw new WebDavSyncError('已开启端到端加密，请输入加密口令', 'CONFIG_INCOMPLETE');
    }
    const cleanState: WebDavStoredState = {
      config: {
        enabled: state.config.enabled,
        serverUrl: normalizedUrl,
        username: state.config.username.trim(),
        password: state.config.password,
        remoteFolder: normalizedFolder,
        fileName: normalizedFile,
        encryptionEnabled: state.config.encryptionEnabled,
        encryptionPassword: state.config.encryptionPassword.trim()
      },
      lastSyncMs: state.lastSyncMs,
      lastStatusText: state.lastStatusText
    };
    await LocalStore.getInstance().putString(Constants.KEY_WEBDAV_CONFIG, JSON.stringify(cleanState));
    this.notifyListeners();
  }

  public async setSyncEnabled(enabled: boolean, draftConfig?: WebDavConfig): Promise<WebDavSyncOutcome | null> {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    this.syncPending = false;
    const cur = await this.loadState();
    const cfg: WebDavConfig = draftConfig ? {
      enabled: enabled,
      serverUrl: draftConfig.serverUrl,
      username: draftConfig.username,
      password: draftConfig.password,
      remoteFolder: draftConfig.remoteFolder,
      fileName: draftConfig.fileName,
      encryptionEnabled: draftConfig.encryptionEnabled,
      encryptionPassword: draftConfig.encryptionPassword
    } : {
      enabled: enabled,
      serverUrl: cur.config.serverUrl,
      username: cur.config.username,
      password: cur.config.password,
      remoteFolder: cur.config.remoteFolder,
      fileName: cur.config.fileName,
      encryptionEnabled: cur.config.encryptionEnabled,
      encryptionPassword: cur.config.encryptionPassword
    };

    if (!enabled) {
      cfg.enabled = false;
      this.liveStatusText = '已停用';
      await this.saveState({
        config: cfg,
        lastSyncMs: cur.lastSyncMs,
        lastStatusText: '已停用'
      });
      return null;
    }

    if (!this.isConfigComplete(cfg)) {
      throw new WebDavSyncError('请先填写完整的 WebDAV 服务器地址、用户名和应用密码', 'CONFIG_INCOMPLETE');
    }
    await this.saveState({
      config: cfg,
      lastSyncMs: cur.lastSyncMs,
      lastStatusText: '正在同步...'
    });
    return await this.syncNow(cfg, 'merge');
  }

  public async testConnection(config: WebDavConfig): Promise<void> {
    if (!this.isConfigComplete(config)) {
      throw new WebDavSyncError('请填写完整的 WebDAV 服务器地址、账号和密码', 'CONFIG_INCOMPLETE');
    }
    await this.client.testConnection(config);
    RuntimeLogger.getInstance().info('WebDavSync', `WebDAV 连通性测试成功: ${config.serverUrl}`);
  }

  private deriveFollowStatus(drama: DramaItem, historyMap: Map<string, WatchHistoryItem>): string {
    const cid = toCanonicalDramaId(drama.id, drama.source || 'hongguo');
    const hist = historyMap.get(cid);
    if (hist && hist.positionMs > 0) {
      const epTotal = drama.episodeCount || 0;
      const finished = hist.durationMs > 1000 && hist.positionMs >= hist.durationMs - 1000;
      return (epTotal > 0 && finished && hist.episodeIndex >= epTotal) ? 'watched' : 'watching';
    }
    return 'planned';
  }

  private async buildLocalSnapshot(nowMs: number): Promise<SyncSnapshotPayload> {
    const store = LocalStore.getInstance();
    const prefs = store.getPlaybackPreferences();
    const activeSource = await store.getActiveSource();
    const favs = await store.getFavorites();
    const localHistory = await store.getHistory();
    const savedFollowStates = await store.getFollowStates();
    const deletedFollowsRaw = await store.getDeletedFollows();
    const deletedHistoryRaw = await store.getDeletedHistory();

    const history: WatchHistoryItem[] = [];
    const historyMap = new Map<string, WatchHistoryItem>();
    for (let i = 0; i < localHistory.length; i++) {
      const h = localHistory[i];
      if (!h || !h.dramaId) continue;
      const cid = toCanonicalDramaId(h.dramaId, activeSource);
      const item: WatchHistoryItem = {
        dramaId: cid,
        dramaTitle: h.dramaTitle,
        coverUrl: h.coverUrl,
        episodeIndex: h.episodeIndex,
        positionMs: h.positionMs,
        durationMs: h.durationMs,
        updatedAt: h.updatedAt
      };
      history.push(item);
      historyMap.set(cid, item);
    }

    const dramas: DramaItem[] = [];
    const follows: string[] = [];
    const followStates: Record<string, string> = {};
    for (let i = 0; i < favs.length; i++) {
      const d = favs[i];
      if (!d || !d.id) continue;
      const src = d.source || activeSource;
      const cid = toCanonicalDramaId(d.id, src);
      const canonicalDrama: DramaItem = {
        id: cid,
        title: d.title,
        coverUrl: d.coverUrl,
        remarks: d.remarks,
        episodeCount: d.episodeCount,
        intro: d.intro,
        tags: d.tags,
        category: d.category,
        source: src,
        author: d.author,
        heat: d.heat,
        onlineDate: d.onlineDate,
        releaseStatus: d.releaseStatus,
        onlineSubscribed: d.onlineSubscribed,
        contentType: d.contentType,
        itemType: d.itemType
      };
      dramas.push(canonicalDrama);
      if (follows.indexOf(cid) < 0) {
        follows.push(cid);
      }
      const existingStatus = savedFollowStates[cid] || savedFollowStates[toLocalDramaId(cid)] || '';
      followStates[cid] = existingStatus || this.deriveFollowStatus(canonicalDrama, historyMap);
    }

    const deletedFollows: Record<string, number> = {};
    const dfKeys = Object.keys(deletedFollowsRaw);
    for (let i = 0; i < dfKeys.length; i++) {
      const cid = toCanonicalDramaId(dfKeys[i], activeSource);
      if (cid && deletedFollowsRaw[dfKeys[i]] > 0) {
        deletedFollows[cid] = deletedFollowsRaw[dfKeys[i]];
      }
    }

    const deletedHistory: Record<string, number> = {};
    const dhKeys = Object.keys(deletedHistoryRaw);
    for (let i = 0; i < dhKeys.length; i++) {
      const cid = toCanonicalDramaId(dhKeys[i], activeSource);
      if (cid && deletedHistoryRaw[dhKeys[i]] > 0) {
        deletedHistory[cid] = deletedHistoryRaw[dhKeys[i]];
      }
    }

    return {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: false,
      history: history,
      dramas: dramas,
      follows: follows,
      followStates: followStates,
      deletedFollows: deletedFollows,
      deletedHistory: deletedHistory,
      settings: {
        source: activeSource,
        danmaku: prefs.danmaku,
        updatedAt: prefs.sourceUpdatedAt || 0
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
      const parsed = JSON.parse(raw) as SyncSnapshotPayload;
      if (!parsed.followStates) {
        parsed.followStates = {};
      }
      return parsed;
    } catch {
      return null;
    }
  }

  private async applyMergedSnapshot(merged: SyncSnapshotPayload, applyRemoteSettings: boolean = true): Promise<void> {
    const store = LocalStore.getInstance();
    const localHistory: WatchHistoryItem[] = [];
    for (let i = 0; i < merged.history.length; i++) {
      const h = merged.history[i];
      const localId = toLocalDramaId(h.dramaId);
      if (!localId) continue;
      localHistory.push({
        dramaId: localId,
        dramaTitle: h.dramaTitle,
        coverUrl: h.coverUrl,
        episodeIndex: h.episodeIndex,
        positionMs: h.positionMs,
        durationMs: h.durationMs,
        updatedAt: h.updatedAt
      });
    }
    await store.replaceWatchHistory(localHistory);

    const localDramas: DramaItem[] = [];
    const seenDramaIds = new Set<string>();
    const localFollowStates: Record<string, string> = {};
    for (let i = 0; i < merged.dramas.length; i++) {
      const d = merged.dramas[i];
      if (!d || !d.id) continue;
      const localId = toLocalDramaId(d.id);
      if (!localId || seenDramaIds.has(localId)) continue;
      seenDramaIds.add(localId);
      localDramas.push({
        id: localId,
        title: d.title,
        coverUrl: d.coverUrl,
        remarks: d.remarks,
        episodeCount: d.episodeCount,
        intro: d.intro,
        tags: d.tags,
        category: d.category,
        source: d.source || Constants.OFFICIAL_SOURCE_ID,
        author: d.author,
        heat: d.heat,
        onlineDate: d.onlineDate,
        releaseStatus: d.releaseStatus,
        onlineSubscribed: d.onlineSubscribed,
        contentType: d.contentType,
        itemType: d.itemType
      });
      const st = merged.followStates[d.id] || merged.followStates[localId] || 'planned';
      localFollowStates[localId] = st;
    }
    await store.replaceFavorites(localDramas);
    await store.replaceFollowStates(localFollowStates);

    const localDeletedFollows: Record<string, number> = {};
    const dfKeys = Object.keys(merged.deletedFollows);
    for (let i = 0; i < dfKeys.length; i++) {
      const localId = toLocalDramaId(dfKeys[i]);
      if (localId && merged.deletedFollows[dfKeys[i]] > 0) {
        localDeletedFollows[localId] = merged.deletedFollows[dfKeys[i]];
      }
    }
    await store.saveDeletedFollows(localDeletedFollows);

    const localDeletedHistory: Record<string, number> = {};
    const dhKeys = Object.keys(merged.deletedHistory);
    for (let i = 0; i < dhKeys.length; i++) {
      const localId = toLocalDramaId(dhKeys[i]);
      if (localId && merged.deletedHistory[dhKeys[i]] > 0) {
        localDeletedHistory[localId] = merged.deletedHistory[dhKeys[i]];
      }
    }
    await store.saveDeletedHistory(localDeletedHistory);

    if (applyRemoteSettings) {
      const prefs = store.getPlaybackPreferences();
      if (merged.settings.updatedAt > (prefs.sourceUpdatedAt || 0)) {
        prefs.danmaku = merged.settings.danmaku;
        prefs.sourceUpdatedAt = merged.settings.updatedAt;
        await store.savePlaybackPreferences(prefs, true);
      }
    }

    await store.putString(Constants.KEY_WEBDAV_LAST_SYNC, JSON.stringify(merged));
  }

  public async syncNow(config: WebDavConfig, mode: WebDavSyncMode = 'merge'): Promise<WebDavSyncOutcome> {
    if (!this.isConfigComplete(config)) {
      throw new WebDavSyncError('WebDAV 连接参数不完整', 'CONFIG_INCOMPLETE');
    }
    if (this.syncing) {
      if (mode === 'merge') {
        this.syncPending = true;
      }
      throw new WebDavSyncError('正在同步中，请稍候', 'SYNC_IN_PROGRESS');
    }
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }

    this.syncing = true;
    this.liveStatusText = mode === 'uploadOverwrite'
      ? '正在上传覆盖云端...'
      : (mode === 'downloadOverwrite' ? '正在拉取云端覆盖本地...' : '正在同步...');
    this.notifyListeners();

    try {
      let outcome: WebDavSyncOutcome;
      if (mode === 'uploadOverwrite') {
        outcome = await this.performUploadOverwrite(config);
      } else if (mode === 'downloadOverwrite') {
        outcome = await this.performDownloadOverwrite(config);
      } else {
        outcome = await this.performBidirectionalMerge(config, 1);
      }
      return outcome;
    } catch (err) {
      const msg = WebDavClient.formatErrorMessage(err as Object, '同步失败，请检查配置');
      const cur = await this.loadState();
      const errStatus = `WebDAV 同步失败：${msg}`;
      this.liveStatusText = errStatus;
      await this.saveState({
        config: config,
        lastSyncMs: cur.lastSyncMs,
        lastStatusText: errStatus
      }).catch(() => {});
      throw (err instanceof Error ? err : new WebDavSyncError(msg, 'NETWORK_ERROR'));
    } finally {
      this.syncing = false;
      this.notifyListeners();
      if (this.syncPending) {
        this.syncPending = false;
        this.triggerAutoSync();
      }
    }
  }

  private async performUploadOverwrite(config: WebDavConfig): Promise<WebDavSyncOutcome> {
    const nowMs = Date.now();
    const passphrase = this.getEffectiveEncryptionPassword(config);
    await this.client.ensureDirectory(config);
    const localSnapshot = await this.buildLocalSnapshot(nowMs);
    localSnapshot.settings.updatedAt = Math.max(localSnapshot.settings.updatedAt || 0, nowMs);
    const encoded = await WebDavPayloadCodec.encodeSnapshot(localSnapshot, passphrase);
    await this.client.putFile(config, encoded);
    await LocalStore.getInstance().putString(Constants.KEY_WEBDAV_LAST_SYNC, JSON.stringify(localSnapshot));

    const statusText = `已以本机覆盖云端 (${localSnapshot.history.length}条历史, ${localSnapshot.dramas.length}部追剧)`;
    this.liveStatusText = statusText;
    await this.saveState({
      config: config,
      lastSyncMs: nowMs,
      lastStatusText: statusText
    });
    RuntimeLogger.getInstance().info('WebDavSync', statusText);
    return {
      historyCount: localSnapshot.history.length,
      favoritesCount: localSnapshot.dramas.length,
      followsCount: localSnapshot.follows.length,
      hadRemote: true,
      syncedAtMs: nowMs
    };
  }

  private async performDownloadOverwrite(config: WebDavConfig): Promise<WebDavSyncOutcome> {
    const nowMs = Date.now();
    const passphrase = this.getEffectiveEncryptionPassword(config);
    const fileSnap = await this.client.getFile(config);
    if (!fileSnap.exists) {
      throw new WebDavSyncError('WebDAV 云端尚未保存同步文件', 'NOT_FOUND');
    }
    const decoded = await WebDavPayloadCodec.decodeSnapshot(fileSnap.content, passphrase);
    const remote = decoded.snapshot;
    await this.applyMergedSnapshot(remote, true);

    const statusText = `已从云端恢复覆盖本地 (${remote.history.length}条历史, ${remote.dramas.length}部追剧)`;
    this.liveStatusText = statusText;
    await this.saveState({
      config: config,
      lastSyncMs: nowMs,
      lastStatusText: statusText
    });
    RuntimeLogger.getInstance().info('WebDavSync', statusText);
    return {
      historyCount: remote.history.length,
      favoritesCount: remote.dramas.length,
      followsCount: remote.follows.length,
      hadRemote: true,
      syncedAtMs: nowMs
    };
  }

  private async performBidirectionalMerge(config: WebDavConfig, retriesLeft: number): Promise<WebDavSyncOutcome> {
    const nowMs = Date.now();
    const passphrase = this.getEffectiveEncryptionPassword(config);
    const localSnapshot = await this.buildLocalSnapshot(nowMs);
    const baseSnapshot = await this.loadBaseSnapshot();

    const fileSnap = await this.client.getFile(config);
    if (!fileSnap.exists) {
      await this.client.ensureDirectory(config);
      localSnapshot.settings.updatedAt = Math.max(localSnapshot.settings.updatedAt || 0, nowMs);
      const encoded = await WebDavPayloadCodec.encodeSnapshot(localSnapshot, passphrase);
      await this.client.putFile(config, encoded);
      await LocalStore.getInstance().putString(Constants.KEY_WEBDAV_LAST_SYNC, JSON.stringify(localSnapshot));

      const statusText = `已在 WebDAV 创建初始同步备份 (${localSnapshot.history.length}条历史, ${localSnapshot.dramas.length}部追剧)`;
      this.liveStatusText = statusText;
      await this.saveState({
        config: config,
        lastSyncMs: nowMs,
        lastStatusText: statusText
      });
      RuntimeLogger.getInstance().info('WebDavSync', statusText);
      return {
        historyCount: localSnapshot.history.length,
        favoritesCount: localSnapshot.dramas.length,
        followsCount: localSnapshot.follows.length,
        hadRemote: false,
        syncedAtMs: nowMs
      };
    }

    const decoded = await WebDavPayloadCodec.decodeSnapshot(fileSnap.content, passphrase);
    const remote = decoded.snapshot;
    const merged = CloudSyncMerger.merge(localSnapshot, remote, baseSnapshot, nowMs);
    await this.applyMergedSnapshot(merged, true);

    const remoteDigest = await CloudSyncMerger.canonicalDigest(remote);
    const mergedDigest = await CloudSyncMerger.canonicalDigest(merged);
    const wantsEncrypted = passphrase.length > 0;
    const needUpload = mergedDigest !== remoteDigest || decoded.wasEncrypted !== wantsEncrypted;

    if (needUpload && !remote.historySkipped && !remote.dramasSkipped) {
      if (merged.settings.updatedAt <= 0) {
        merged.settings.updatedAt = nowMs;
      }
      const encoded = await WebDavPayloadCodec.encodeSnapshot(merged, passphrase);
      try {
        await this.client.ensureDirectory(config);
        await this.client.putFile(config, encoded, fileSnap.etag);
      } catch (e) {
        if (e instanceof WebDavSyncError && e.code === 'PRECONDITION_FAILED' && retriesLeft > 0) {
          return await this.performBidirectionalMerge(config, retriesLeft - 1);
        }
        throw (e instanceof Error ? e : new Error(String(e)));
      }
    }

    const count = Math.min(merged.history.length, WEBDAV_MAX_HISTORY_COUNT);
    const statusText = `已同步 (${count}条历史, ${merged.dramas.length}部追剧)`;
    this.liveStatusText = statusText;
    await this.saveState({
      config: config,
      lastSyncMs: nowMs,
      lastStatusText: statusText
    });
    RuntimeLogger.getInstance().info('WebDavSync', statusText);
    return {
      historyCount: count,
      favoritesCount: merged.dramas.length,
      followsCount: merged.follows.length,
      hadRemote: true,
      syncedAtMs: nowMs
    };
  }
}
