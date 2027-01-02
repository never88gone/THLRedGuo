import preferences from '@ohos.data.preferences';
import Context from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { DramaItem } from '../../models/Drama';
import { Constants } from '../../common/Constants';
import { DownloadTask } from '../../models/Download';
import { UserProfile } from '../../models/Account';
import { PlaybackPreferences, DEFAULT_PLAYBACK_PREFERENCES, PlayerFillStyleType } from '../../models/Preferences';
import { LayoutConfig } from '../ui/LayoutConfig';
import { AppTheme } from '../ui/AppTheme';

export interface WatchHistoryItem {
  dramaId: string;
  dramaTitle: string;
  coverUrl: string;
  episodeIndex: number;
  positionMs: number;
  durationMs: number;
  updatedAt: number;
}

export interface BackupPayload {
  format: string;
  version: number;
  exportedAtMs: number;
  history: WatchHistoryItem[];
  favorites: DramaItem[];
  subscriptions: string[];
  recentSearches: string[];
  deletedHistory: Record<string, number>;
  deletedFollows: Record<string, number>;
  settings: PlaybackPreferences;
}

export interface BackupRestoreResult {
  historyCount: number;
  favoritesCount: number;
  subscriptionsCount: number;
  searchesCount: number;
}

export interface LocalBackupStats {
  historyCount: number;
  favoritesCount: number;
  subscriptionsCount: number;
  searchesCount: number;
  downloadsCount: number;
  lastBackupTimeMs: number;
}

const TOMBSTONE_RETENTION_MS: number = 30 * 24 * 60 * 60 * 1000;

export type PreferencesListener = (prefs: PlaybackPreferences) => void;

export class LocalStore {
  private static instance: LocalStore;
  private prefStore: preferences.Preferences | null = null;
  private context: Context.UIAbilityContext | null = null;
  private initPromise: Promise<void> | null = null;
  private cachedPrefs: PlaybackPreferences = LocalStore.clonePrefs(DEFAULT_PLAYBACK_PREFERENCES);
  private prefsListeners: Set<PreferencesListener> = new Set();
  private syncMutationListener: (() => void) | null = null;

  public static getInstance(): LocalStore {
    if (!LocalStore.instance) {
      LocalStore.instance = new LocalStore();
    }
    return LocalStore.instance;
  }

  public setSyncMutationListener(listener: (() => void) | null): void {
    this.syncMutationListener = listener;
  }

  private notifySyncMutation(): void {
    if (this.syncMutationListener) {
      try {
        this.syncMutationListener();
      } catch (_) {}
    }
  }

  private normalizeLocalDramaId(id: string): string {
    const trimmed = String(id || '').trim();
    if (trimmed.startsWith('hongguo:')) {
      return trimmed.substring('hongguo:'.length);
    }
    return trimmed;
  }

  private static clonePrefs(src: PlaybackPreferences): PlaybackPreferences {
    return {
      speed: src.speed,
      quality: src.quality,
      autoAdvance: src.autoAdvance,
      pictureInPicture: src.pictureInPicture,
      danmaku: src.danmaku,
      hardwareDecode: src.hardwareDecode,
      fillStyle: src.fillStyle,
      backgroundAudio: src.backgroundAudio,
      episodeTransition: src.episodeTransition,
      wifiOnlyDownload: src.wifiOnlyDownload,
      verticalEpisodeSwipe: src.verticalEpisodeSwipe,
      quietEpisodeAdvance: src.quietEpisodeAdvance,
      cloudProgressFailureToast: src.cloudProgressFailureToast,
      danmakuOpacity: src.danmakuOpacity,
      danmakuFontSize: src.danmakuFontSize,
      danmakuAreaRatio: src.danmakuAreaRatio,
      sourceUpdatedAt: src.sourceUpdatedAt,
      autoCheckUpdate: src.autoCheckUpdate,
      lastUpdateCheckAtMs: src.lastUpdateCheckAtMs,
      ignoredUpdateKey: src.ignoredUpdateKey,
      displayMode: src.displayMode,
      themeMode: src.themeMode
    };
  }

  public getContext(): Context.UIAbilityContext | null {
    return this.context;
  }

  public async init(ctx: Context.UIAbilityContext): Promise<void> {
    this.context = ctx;
    if (this.prefStore) return;
    if (this.initPromise !== null) {
      await this.initPromise;
      return;
    }
    this.initPromise = this.performInit(ctx);
    try {
      await this.initPromise;
    } finally {
      this.initPromise = null;
    }
  }

  private async performInit(ctx: Context.UIAbilityContext): Promise<void> {
    try {
      this.prefStore = await preferences.getPreferences(ctx, Constants.PREF_STORE_NAME);
      await this.loadPreferencesInternal();
      LayoutConfig.syncAppStorageLayout(this.cachedPrefs.displayMode);
      AppTheme.apply(this.cachedPrefs.themeMode);
    } catch (err) {
      hilog.error(0x0000, 'LocalStore', 'init error: %{public}s', JSON.stringify(err));
    }
  }

  private async ensureStoreReady(): Promise<void> {
    if (!this.prefStore && this.initPromise !== null) {
      await this.initPromise;
    }
  }

  private async loadPreferencesInternal(): Promise<void> {
    if (!this.prefStore) return;
    try {
      const raw = await this.prefStore.get(Constants.KEY_PLAYBACK_SETTINGS, '') as string;
      if (raw) {
        const parsed = JSON.parse(raw) as Partial<PlaybackPreferences>;
        const fillStyle: PlayerFillStyleType =
          parsed.fillStyle === 'theme' || parsed.fillStyle === 'cover' ? parsed.fillStyle : 'black';
        this.cachedPrefs = {
          speed: typeof parsed.speed === 'number' && parsed.speed > 0 ? parsed.speed : DEFAULT_PLAYBACK_PREFERENCES.speed,
          quality: typeof parsed.quality === 'number' ? parsed.quality : DEFAULT_PLAYBACK_PREFERENCES.quality,
          autoAdvance: typeof parsed.autoAdvance === 'boolean' ? parsed.autoAdvance : DEFAULT_PLAYBACK_PREFERENCES.autoAdvance,
          pictureInPicture: typeof parsed.pictureInPicture === 'boolean' ? parsed.pictureInPicture : DEFAULT_PLAYBACK_PREFERENCES.pictureInPicture,
          danmaku: typeof parsed.danmaku === 'boolean' ? parsed.danmaku : DEFAULT_PLAYBACK_PREFERENCES.danmaku,
          hardwareDecode: typeof parsed.hardwareDecode === 'boolean' ? parsed.hardwareDecode : DEFAULT_PLAYBACK_PREFERENCES.hardwareDecode,
          fillStyle: fillStyle,
          backgroundAudio: typeof parsed.backgroundAudio === 'boolean' ? parsed.backgroundAudio : DEFAULT_PLAYBACK_PREFERENCES.backgroundAudio,
          episodeTransition: typeof parsed.episodeTransition === 'boolean' ? parsed.episodeTransition : DEFAULT_PLAYBACK_PREFERENCES.episodeTransition,
          wifiOnlyDownload: typeof parsed.wifiOnlyDownload === 'boolean' ? parsed.wifiOnlyDownload : DEFAULT_PLAYBACK_PREFERENCES.wifiOnlyDownload,
          verticalEpisodeSwipe: typeof parsed.verticalEpisodeSwipe === 'boolean' ? parsed.verticalEpisodeSwipe : DEFAULT_PLAYBACK_PREFERENCES.verticalEpisodeSwipe,
          quietEpisodeAdvance: typeof parsed.quietEpisodeAdvance === 'boolean' ? parsed.quietEpisodeAdvance : DEFAULT_PLAYBACK_PREFERENCES.quietEpisodeAdvance,
          cloudProgressFailureToast: typeof parsed.cloudProgressFailureToast === 'boolean' ? parsed.cloudProgressFailureToast : DEFAULT_PLAYBACK_PREFERENCES.cloudProgressFailureToast,
          danmakuOpacity: typeof parsed.danmakuOpacity === 'number' && parsed.danmakuOpacity >= 0.2 && parsed.danmakuOpacity <= 1.0 ? parsed.danmakuOpacity : DEFAULT_PLAYBACK_PREFERENCES.danmakuOpacity,
          danmakuFontSize: typeof parsed.danmakuFontSize === 'number' && parsed.danmakuFontSize >= 11 && parsed.danmakuFontSize <= 22 ? parsed.danmakuFontSize : DEFAULT_PLAYBACK_PREFERENCES.danmakuFontSize,
          danmakuAreaRatio: typeof parsed.danmakuAreaRatio === 'number' && parsed.danmakuAreaRatio >= 0.25 && parsed.danmakuAreaRatio <= 1.0 ? parsed.danmakuAreaRatio : DEFAULT_PLAYBACK_PREFERENCES.danmakuAreaRatio,
          sourceUpdatedAt: typeof parsed.sourceUpdatedAt === 'number' ? parsed.sourceUpdatedAt : DEFAULT_PLAYBACK_PREFERENCES.sourceUpdatedAt,
          autoCheckUpdate: typeof parsed.autoCheckUpdate === 'boolean' ? parsed.autoCheckUpdate : DEFAULT_PLAYBACK_PREFERENCES.autoCheckUpdate,
          lastUpdateCheckAtMs: typeof parsed.lastUpdateCheckAtMs === 'number' && parsed.lastUpdateCheckAtMs >= 0 ? parsed.lastUpdateCheckAtMs : DEFAULT_PLAYBACK_PREFERENCES.lastUpdateCheckAtMs,
          ignoredUpdateKey: typeof parsed.ignoredUpdateKey === 'string' ? parsed.ignoredUpdateKey : DEFAULT_PLAYBACK_PREFERENCES.ignoredUpdateKey,
          displayMode: LayoutConfig.normalizeDisplayMode(typeof parsed.displayMode === 'string' && parsed.displayMode ? parsed.displayMode : DEFAULT_PLAYBACK_PREFERENCES.displayMode),
          themeMode: typeof parsed.themeMode === 'string' && parsed.themeMode ? parsed.themeMode : DEFAULT_PLAYBACK_PREFERENCES.themeMode
        };
      }
    } catch (_) {}
  }

  public getPlaybackPreferences(): PlaybackPreferences {
    return LocalStore.clonePrefs(this.cachedPrefs);
  }

  public addPreferencesListener(listener: PreferencesListener): void {
    this.prefsListeners.add(listener);
  }

  public removePreferencesListener(listener: PreferencesListener): void {
    this.prefsListeners.delete(listener);
  }

  public async savePlaybackPreferences(next: PlaybackPreferences, fromSync: boolean = false): Promise<void> {
    const prevDanmaku = this.cachedPrefs.danmaku;
    const cloned = LocalStore.clonePrefs(next);
    let shouldNotifySync = false;
    if (!fromSync && cloned.danmaku !== prevDanmaku) {
      cloned.sourceUpdatedAt = Math.max(cloned.sourceUpdatedAt || 0, Date.now());
      shouldNotifySync = true;
    }
    this.cachedPrefs = cloned;
    LayoutConfig.syncAppStorageLayout(this.cachedPrefs.displayMode);
    AppTheme.apply(this.cachedPrefs.themeMode);
    this.prefsListeners.forEach((listener: PreferencesListener) => {
      listener(LocalStore.clonePrefs(this.cachedPrefs));
    });
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_PLAYBACK_SETTINGS, JSON.stringify(this.cachedPrefs));
      await this.prefStore.flush();
      if (shouldNotifySync) {
        this.notifySyncMutation();
      }
    } catch (_) {}
  }

  public async getHistory(): Promise<WatchHistoryItem[]> {
    if (!this.prefStore) return [];
    try {
      const jsonStr = await this.prefStore.get(Constants.KEY_WATCH_HISTORY, '[]') as string;
      return JSON.parse(jsonStr) as WatchHistoryItem[];
    } catch {
      return [];
    }
  }

  public async getHistoryByDramaId(dramaId: string): Promise<WatchHistoryItem | null> {
    const targetId = this.normalizeLocalDramaId(dramaId);
    if (!targetId) return null;
    const list = await this.getHistory();
    for (let i = 0; i < list.length; i++) {
      if (this.normalizeLocalDramaId(list[i].dramaId) === targetId) {
        return list[i];
      }
    }
    return null;
  }

  public async saveHistory(item: WatchHistoryItem): Promise<void> {
    if (!this.prefStore) return;
    try {
      const normalizedId = this.normalizeLocalDramaId(item.dramaId);
      if (!normalizedId) return;
      const savedItem: WatchHistoryItem = {
        dramaId: normalizedId,
        dramaTitle: item.dramaTitle,
        coverUrl: item.coverUrl,
        episodeIndex: item.episodeIndex,
        positionMs: item.positionMs,
        durationMs: item.durationMs,
        updatedAt: item.updatedAt
      };
      let list = await this.getHistory();
      list = list.filter((h: WatchHistoryItem) => this.normalizeLocalDramaId(h.dramaId) !== normalizedId);
      list.unshift(savedItem);
      if (list.length > 200) {
        list = list.slice(0, 200);
      }
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, JSON.stringify(list));
      await this.removeTombstoneKey(Constants.KEY_DELETED_HISTORY, normalizedId);
      await this.prefStore.flush();
      this.notifySyncMutation();
    } catch (_) {}
  }

  public async removeHistory(dramaId: string): Promise<void> {
    if (!this.prefStore) return;
    try {
      const normalizedId = this.normalizeLocalDramaId(dramaId);
      if (!normalizedId) return;
      let list = await this.getHistory();
      list = list.filter((h: WatchHistoryItem) => this.normalizeLocalDramaId(h.dramaId) !== normalizedId);
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, JSON.stringify(list));
      await this.recordTombstoneKey(Constants.KEY_DELETED_HISTORY, normalizedId, Date.now());
      await this.prefStore.flush();
      this.notifySyncMutation();
    } catch (_) {}
  }

  public async clearWatchHistoryOnly(): Promise<void> {
    if (!this.prefStore) return;
    try {
      const existing = await this.getHistory();
      const now = Date.now();
      const tombstones = await this.getTombstones(Constants.KEY_DELETED_HISTORY);
      for (let i = 0; i < existing.length; i++) {
        const key = this.normalizeLocalDramaId(existing[i].dramaId);
        if (key) {
          tombstones[key] = now;
        }
      }
      await this.saveTombstones(Constants.KEY_DELETED_HISTORY, tombstones);
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, '[]');
      await this.prefStore.flush();
      this.notifySyncMutation();
    } catch (_) {}
  }

  public async getFavorites(): Promise<DramaItem[]> {
    if (!this.prefStore) return [];
    try {
      const jsonStr = await this.prefStore.get(Constants.KEY_FAVORITES, '[]') as string;
      return JSON.parse(jsonStr) as DramaItem[];
    } catch {
      return [];
    }
  }

  public async isFavorite(dramaId: string): Promise<boolean> {
    const targetId = this.normalizeLocalDramaId(dramaId);
    if (!targetId) return false;
    const list = await this.getFavorites();
    return list.some((d: DramaItem) => this.normalizeLocalDramaId(d.id) === targetId);
  }

  public async toggleFavorite(item: DramaItem): Promise<boolean> {
    if (!this.prefStore) return false;
    const normalizedId = this.normalizeLocalDramaId(item.id);
    if (!normalizedId) return false;
    let list = await this.getFavorites();
    const exists = list.some((d: DramaItem) => this.normalizeLocalDramaId(d.id) === normalizedId);
    if (exists) {
      list = list.filter((d: DramaItem) => this.normalizeLocalDramaId(d.id) !== normalizedId);
      await this.recordTombstoneKey(Constants.KEY_DELETED_FOLLOWS, normalizedId, Date.now());
      const states = await this.getFollowStates();
      const nextStates: Record<string, string> = {};
      const sKeys = Object.keys(states);
      for (let i = 0; i < sKeys.length; i++) {
        if (this.normalizeLocalDramaId(sKeys[i]) !== normalizedId) {
          nextStates[sKeys[i]] = states[sKeys[i]];
        }
      }
      await this.replaceFollowStates(nextStates);
    } else {
      const savedItem: DramaItem = {
        id: normalizedId,
        title: item.title,
        coverUrl: item.coverUrl,
        remarks: item.remarks,
        episodeCount: item.episodeCount,
        intro: item.intro,
        tags: item.tags,
        category: item.category,
        source: item.source || 'hongguo',
        author: item.author,
        heat: item.heat,
        onlineDate: item.onlineDate,
        releaseStatus: item.releaseStatus,
        onlineSubscribed: item.onlineSubscribed,
        contentType: item.contentType,
        itemType: item.itemType
      };
      list.unshift(savedItem);
      await this.removeTombstoneKey(Constants.KEY_DELETED_FOLLOWS, normalizedId);
    }
    await this.prefStore.put(Constants.KEY_FAVORITES, JSON.stringify(list));
    await this.prefStore.flush();
    this.notifySyncMutation();
    return !exists;
  }

  public async getFollowStates(): Promise<Record<string, string>> {
    if (!this.prefStore) return {};
    try {
      const raw = await this.prefStore.get(Constants.KEY_FOLLOW_STATES, '{}') as string;
      const parsed = JSON.parse(raw) as Record<string, string>;
      return parsed && typeof parsed === 'object' ? parsed : {};
    } catch {
      return {};
    }
  }

  public async replaceFollowStates(states: Record<string, string>): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_FOLLOW_STATES, JSON.stringify(states));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async getLocalSubscriptions(): Promise<string[]> {
    if (!this.prefStore) return [];
    try {
      const raw = await this.prefStore.get(Constants.KEY_LOCAL_SUBSCRIPTIONS, '[]') as string;
      return JSON.parse(raw) as string[];
    } catch {
      return [];
    }
  }

  public async isLocallySubscribed(dramaId: string): Promise<boolean> {
    const ids = await this.getLocalSubscriptions();
    return ids.indexOf(dramaId) >= 0;
  }

  public async setLocallySubscribed(dramaId: string, subscribed: boolean): Promise<void> {
    if (!this.prefStore) return;
    let ids = await this.getLocalSubscriptions();
    ids = ids.filter((id: string) => id !== dramaId);
    if (subscribed) {
      ids.unshift(dramaId);
    }
    try {
      await this.prefStore.put(Constants.KEY_LOCAL_SUBSCRIPTIONS, JSON.stringify(ids));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async getRecentSearches(): Promise<string[]> {
    await this.ensureStoreReady();
    if (!this.prefStore) return [];
    try {
      const jsonStr = await this.prefStore.get(Constants.KEY_SEARCH_HISTORY, '[]') as string;
      return JSON.parse(jsonStr) as string[];
    } catch {
      return [];
    }
  }

  public async saveRecentSearch(keyword: string): Promise<void> {
    if (!this.prefStore || !keyword.trim()) return;
    try {
      let list = await this.getRecentSearches();
      list = list.filter((k: string) => k !== keyword.trim());
      list.unshift(keyword.trim());
      if (list.length > 20) {
        list = list.slice(0, 20);
      }
      await this.prefStore.put(Constants.KEY_SEARCH_HISTORY, JSON.stringify(list));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async clearRecentSearches(): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_SEARCH_HISTORY, '[]');
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async clearAllHistory(): Promise<void> {
    if (!this.prefStore) return;
    try {
      const existing = await this.getHistory();
      const now = Date.now();
      const tombstones = await this.getTombstones(Constants.KEY_DELETED_HISTORY);
      for (let i = 0; i < existing.length; i++) {
        const key = this.normalizeLocalDramaId(existing[i].dramaId);
        if (key) {
          tombstones[key] = now;
        }
      }
      await this.saveTombstones(Constants.KEY_DELETED_HISTORY, tombstones);
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, '[]');
      await this.prefStore.put(Constants.KEY_SEARCH_HISTORY, '[]');
      await this.prefStore.flush();
      this.notifySyncMutation();
    } catch (_) {}
  }

  public async getSavedDownloadTasks(): Promise<DownloadTask[]> {
    if (!this.prefStore) return [];
    try {
      const raw = await this.prefStore.get(Constants.KEY_DOWNLOAD_TASKS, '[]') as string;
      return JSON.parse(raw) as DownloadTask[];
    } catch {
      return [];
    }
  }

  public async saveDownloadTasks(tasks: DownloadTask[]): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_DOWNLOAD_TASKS, JSON.stringify(tasks));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async saveAccountSession(user: UserProfile, cookieHeader: string): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_USER_SESSION, JSON.stringify(user));
      await this.prefStore.put(Constants.KEY_ACCOUNT_COOKIES, cookieHeader);
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async loadSavedUser(): Promise<UserProfile | null> {
    if (!this.prefStore) return null;
    try {
      const raw = await this.prefStore.get(Constants.KEY_USER_SESSION, '') as string;
      if (!raw) return null;
      return JSON.parse(raw) as UserProfile;
    } catch {
      return null;
    }
  }

  public async loadSavedCookies(): Promise<string> {
    if (!this.prefStore) return '';
    try {
      return await this.prefStore.get(Constants.KEY_ACCOUNT_COOKIES, '') as string;
    } catch {
      return '';
    }
  }

  public async clearAccountSession(): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_USER_SESSION, '');
      await this.prefStore.put(Constants.KEY_ACCOUNT_COOKIES, '');
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async getActiveSource(): Promise<string> {
    if (!this.prefStore) return Constants.OFFICIAL_SOURCE_ID;
    try {
      const saved = await this.prefStore.get(Constants.KEY_ACTIVE_SOURCE, Constants.OFFICIAL_SOURCE_ID) as string;
      return saved || Constants.OFFICIAL_SOURCE_ID;
    } catch {
      return Constants.OFFICIAL_SOURCE_ID;
    }
  }

  public async setActiveSource(sourceId: string): Promise<void> {
    if (!this.prefStore || !sourceId) return;
    try {
      await this.prefStore.put(Constants.KEY_ACTIVE_SOURCE, sourceId);
      await this.prefStore.put(`${Constants.KEY_ACTIVE_SOURCE}_updated_at`, Date.now());
      await this.prefStore.flush();
      this.notifySyncMutation();
    } catch (_) {}
  }

  public async getString(key: string, fallback: string = ''): Promise<string> {
    if (!this.prefStore) return fallback;
    try {
      return await this.prefStore.get(key, fallback) as string;
    } catch {
      return fallback;
    }
  }

  public async putString(key: string, value: string): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(key, value);
      await this.prefStore.flush();
    } catch (_) {}
  }

  private async getTombstones(key: string): Promise<Record<string, number>> {
    if (!this.prefStore) return {};
    try {
      const raw = await this.prefStore.get(key, '{}') as string;
      const parsed = JSON.parse(raw) as Record<string, number>;
      const cutoff = Date.now() - TOMBSTONE_RETENTION_MS;
      const cleaned: Record<string, number> = {};
      const keys = Object.keys(parsed);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        const ts = Number(parsed[k] || 0);
        if (k && ts > cutoff) {
          cleaned[k] = ts;
        }
      }
      return cleaned;
    } catch {
      return {};
    }
  }

  private async saveTombstones(key: string, map: Record<string, number>): Promise<void> {
    if (!this.prefStore) return;
    const cutoff = Date.now() - TOMBSTONE_RETENTION_MS;
    const cleaned: Record<string, number> = {};
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const ts = Number(map[k] || 0);
      if (k && ts > cutoff) {
        cleaned[k] = ts;
      }
    }
    try {
      await this.prefStore.put(key, JSON.stringify(cleaned));
      await this.prefStore.flush();
    } catch (_) {}
  }

  private async recordTombstoneKey(key: string, id: string, ts: number): Promise<void> {
    if (!id) return;
    const map = await this.getTombstones(key);
    map[id] = ts;
    await this.saveTombstones(key, map);
  }

  private async removeTombstoneKey(key: string, id: string): Promise<void> {
    if (!id) return;
    const map = await this.getTombstones(key);
    const next: Record<string, number> = {};
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      if (k !== id) {
        next[k] = map[k];
      }
    }
    await this.saveTombstones(key, next);
  }

  public async getDeletedHistory(): Promise<Record<string, number>> {
    return await this.getTombstones(Constants.KEY_DELETED_HISTORY);
  }

  public async saveDeletedHistory(map: Record<string, number>): Promise<void> {
    await this.saveTombstones(Constants.KEY_DELETED_HISTORY, map);
  }

  public async getDeletedFollows(): Promise<Record<string, number>> {
    return await this.getTombstones(Constants.KEY_DELETED_FOLLOWS);
  }

  public async saveDeletedFollows(map: Record<string, number>): Promise<void> {
    await this.saveTombstones(Constants.KEY_DELETED_FOLLOWS, map);
  }

  public async replaceWatchHistory(list: WatchHistoryItem[]): Promise<void> {
    if (!this.prefStore) return;
    try {
      const trimmed = list.length > 200 ? list.slice(0, 200) : list.slice();
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, JSON.stringify(trimmed));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async replaceFavorites(list: DramaItem[]): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_FAVORITES, JSON.stringify(list.slice()));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async replaceLocalSubscriptions(ids: string[]): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_LOCAL_SUBSCRIPTIONS, JSON.stringify(ids.slice()));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async replaceRecentSearches(keywords: string[]): Promise<void> {
    if (!this.prefStore) return;
    try {
      const trimmed = keywords.length > 20 ? keywords.slice(0, 20) : keywords.slice();
      await this.prefStore.put(Constants.KEY_SEARCH_HISTORY, JSON.stringify(trimmed));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async getBackupStats(): Promise<LocalBackupStats> {
    const history = await this.getHistory();
    const favorites = await this.getFavorites();
    const subscriptions = await this.getLocalSubscriptions();
    const searches = await this.getRecentSearches();
    const downloads = await this.getSavedDownloadTasks();
    const lastStr = await this.getString(Constants.KEY_BACKUP_META, '0');
    const parsedTs = Number(lastStr || '0');
    return {
      historyCount: history.length,
      favoritesCount: favorites.length,
      subscriptionsCount: subscriptions.length,
      searchesCount: searches.length,
      downloadsCount: downloads.length,
      lastBackupTimeMs: Number.isFinite(parsedTs) ? parsedTs : 0
    };
  }

  public async markLocalBackupTime(): Promise<number> {
    const now = Date.now();
    await this.putString(Constants.KEY_BACKUP_META, String(now));
    return now;
  }

  public async exportBackupJson(): Promise<string> {
    const payload: BackupPayload = {
      format: 'thl_redlook_backup',
      version: 1,
      exportedAtMs: Date.now(),
      history: await this.getHistory(),
      favorites: await this.getFavorites(),
      subscriptions: await this.getLocalSubscriptions(),
      recentSearches: await this.getRecentSearches(),
      deletedHistory: await this.getDeletedHistory(),
      deletedFollows: await this.getDeletedFollows(),
      settings: this.getPlaybackPreferences()
    };
    return JSON.stringify(payload, null, 2);
  }

  private normalizeFlutterBackup(raw: Record<string, Object>): Partial<BackupPayload> {
    const profiles = Array.isArray(raw['profiles']) ? raw['profiles'] as Array<Record<string, Object>> : [];
    let targetProfileId = 'default';
    for (let i = 0; i < profiles.length; i++) {
      if (profiles[i] && profiles[i]['admin'] === true && typeof profiles[i]['id'] === 'string') {
        targetProfileId = String(profiles[i]['id']);
        break;
      }
    }
    const emptyRec: Record<string, Object> = {};
    const libraries: Record<string, Object> = (raw['libraries'] && typeof raw['libraries'] === 'object')
      ? raw['libraries'] as Record<string, Object>
      : emptyRec;
    const libKeys = Object.keys(libraries);
    const activeLib: Record<string, Object> = libraries[targetProfileId]
      ? libraries[targetProfileId] as Record<string, Object>
      : (libKeys.length > 0 ? libraries[libKeys[0]] as Record<string, Object> : emptyRec);

    const history: WatchHistoryItem[] = [];
    const rawHistory = Array.isArray(activeLib['history']) ? activeLib['history'] as Array<Record<string, Object>> : [];
    for (let i = 0; i < rawHistory.length; i++) {
      const entry = rawHistory[i];
      if (!entry || !entry['drama'] || typeof entry['drama'] !== 'object') continue;
      const d = entry['drama'] as Record<string, Object>;
      const rawId = String(d['id'] || '').trim();
      if (!rawId) continue;
      const ts = typeof entry['updatedAt'] === 'string' ? Date.parse(String(entry['updatedAt'])) : Number(entry['updatedAt'] || 0);
      history.push({
        dramaId: rawId,
        dramaTitle: String(d['title'] || '短剧'),
        coverUrl: String(d['cover'] || d['coverUrl'] || ''),
        episodeIndex: Number(entry['episode'] || 1),
        positionMs: Math.max(0, Math.round(Number(entry['position'] || 0) * 1000)),
        durationMs: Math.max(0, Math.round(Number(entry['duration'] || 0) * 1000)),
        updatedAt: Number.isFinite(ts) && ts > 0 ? ts : 0
      });
    }

    const favorites: DramaItem[] = [];
    const rawFavorites = Array.isArray(activeLib['favorites']) ? activeLib['favorites'] as Array<Record<string, Object>> : [];
    for (let i = 0; i < rawFavorites.length; i++) {
      const d = rawFavorites[i];
      if (!d) continue;
      const rawId = String(d['id'] || '').trim();
      if (!rawId) continue;
      favorites.push({
        id: rawId,
        title: String(d['title'] || '短剧'),
        coverUrl: String(d['cover'] || d['coverUrl'] || ''),
        remarks: String(d['releaseStatus'] || ''),
        episodeCount: Number(d['episodes'] || 0),
        intro: String(d['description'] || ''),
        tags: Array.isArray(d['tags']) ? (d['tags'] as string[]) : [],
        category: String(d['category'] || ''),
        source: String(d['source'] || 'hongguo'),
        heat: String(d['heat'] || ''),
        onlineDate: String(d['onlineDate'] || ''),
        releaseStatus: String(d['releaseStatus'] || '')
      });
    }

    const recentSearches: string[] = [];
    const rawSearches = Array.isArray(activeLib['recentSearches']) ? activeLib['recentSearches'] as Array<Object> : [];
    for (let i = 0; i < rawSearches.length; i++) {
      const kw = String(rawSearches[i] || '').trim();
      if (kw) recentSearches.push(kw);
    }

    const emptyPb: Record<string, Object> = {};
    const pb: Record<string, Object> = (activeLib['playback'] && typeof activeLib['playback'] === 'object')
      ? activeLib['playback'] as Record<string, Object>
      : emptyPb;
    const curPrefs = this.getPlaybackPreferences();
    const mappedFill: PlayerFillStyleType =
      pb['fillStyle'] === 'theme' || pb['fillStyle'] === 'cover' || pb['fillStyle'] === 'black'
        ? pb['fillStyle'] as PlayerFillStyleType
        : curPrefs.fillStyle;
    const rawTheme = String(raw['themeMode'] || '');
    const mappedTheme = rawTheme === 'light' ? '浅色模式'
      : (rawTheme === 'dark' ? '深色模式'
        : (rawTheme === 'system' ? '跟随系统深浅色' : curPrefs.themeMode));

    return {
      history: history,
      favorites: favorites,
      subscriptions: [],
      recentSearches: recentSearches,
      settings: {
        speed: typeof pb['speed'] === 'number' && Number(pb['speed']) > 0 ? Number(pb['speed']) : curPrefs.speed,
        quality: typeof pb['quality'] === 'number' ? Number(pb['quality']) : curPrefs.quality,
        autoAdvance: typeof pb['autoAdvance'] === 'boolean' ? Boolean(pb['autoAdvance']) : curPrefs.autoAdvance,
        pictureInPicture: typeof pb['pictureInPicture'] === 'boolean' ? Boolean(pb['pictureInPicture']) : curPrefs.pictureInPicture,
        danmaku: typeof pb['danmaku'] === 'boolean' ? Boolean(pb['danmaku']) : curPrefs.danmaku,
        hardwareDecode: curPrefs.hardwareDecode,
        fillStyle: mappedFill,
        backgroundAudio: typeof pb['backgroundAudio'] === 'boolean' ? Boolean(pb['backgroundAudio']) : curPrefs.backgroundAudio,
        episodeTransition: typeof pb['episodeTransition'] === 'boolean' ? Boolean(pb['episodeTransition']) : curPrefs.episodeTransition,
        wifiOnlyDownload: curPrefs.wifiOnlyDownload,
        verticalEpisodeSwipe: typeof pb['verticalEpisodeSwipe'] === 'boolean' ? Boolean(pb['verticalEpisodeSwipe']) : curPrefs.verticalEpisodeSwipe,
        quietEpisodeAdvance: typeof pb['quietEpisodeAdvance'] === 'boolean' ? Boolean(pb['quietEpisodeAdvance']) : curPrefs.quietEpisodeAdvance,
        cloudProgressFailureToast: curPrefs.cloudProgressFailureToast,
        danmakuOpacity: curPrefs.danmakuOpacity,
        danmakuFontSize: curPrefs.danmakuFontSize,
        danmakuAreaRatio: curPrefs.danmakuAreaRatio,
        sourceUpdatedAt: curPrefs.sourceUpdatedAt,
        autoCheckUpdate: typeof raw['autoCheckUpdate'] === 'boolean' ? Boolean(raw['autoCheckUpdate']) : curPrefs.autoCheckUpdate,
        lastUpdateCheckAtMs: typeof raw['lastUpdateCheckAtMs'] === 'number' ? Number(raw['lastUpdateCheckAtMs']) : curPrefs.lastUpdateCheckAtMs,
        ignoredUpdateKey: typeof raw['ignoredUpdateKey'] === 'string' ? String(raw['ignoredUpdateKey']) : curPrefs.ignoredUpdateKey,
        displayMode: curPrefs.displayMode,
        themeMode: mappedTheme
      }
    };
  }

  public async importBackupJson(raw: string): Promise<BackupRestoreResult> {
    const decoded = JSON.parse(raw) as Record<string, Object>;
    if (!decoded || typeof decoded !== 'object') {
      throw new Error('无效的备份 JSON 数据');
    }
    const parsed: Partial<BackupPayload> =
      decoded['app'] === 'zhenguojian' && decoded['schema'] === 1
        ? this.normalizeFlutterBackup(decoded)
        : (decoded as Partial<BackupPayload>);
    const existingHistory = await this.getHistory();
    const historyMap: Map<string, WatchHistoryItem> = new Map();
    for (let i = 0; i < existingHistory.length; i++) {
      historyMap.set(existingHistory[i].dramaId, existingHistory[i]);
    }
    const importedHistory = Array.isArray(parsed.history) ? parsed.history : [];
    for (let i = 0; i < importedHistory.length; i++) {
      const h = importedHistory[i];
      if (!h || !h.dramaId) continue;
      const cur = historyMap.get(h.dramaId);
      if (!cur || (h.updatedAt || 0) >= (cur.updatedAt || 0)) {
        historyMap.set(h.dramaId, h);
      }
    }
    const mergedHistory = Array.from(historyMap.values()).sort(
      (a: WatchHistoryItem, b: WatchHistoryItem) => (b.updatedAt || 0) - (a.updatedAt || 0)
    );
    await this.replaceWatchHistory(mergedHistory);

    const existingFavs = await this.getFavorites();
    const favMap: Map<string, DramaItem> = new Map();
    for (let i = 0; i < existingFavs.length; i++) {
      favMap.set(existingFavs[i].id, existingFavs[i]);
    }
    const importedFavs = Array.isArray(parsed.favorites) ? parsed.favorites : [];
    for (let i = 0; i < importedFavs.length; i++) {
      const d = importedFavs[i];
      if (d && d.id) {
        favMap.set(d.id, d);
      }
    }
    const mergedFavs = Array.from(favMap.values());
    await this.replaceFavorites(mergedFavs);

    const existingSubs = await this.getLocalSubscriptions();
    const subSet: Set<string> = new Set(existingSubs);
    const importedSubs = Array.isArray(parsed.subscriptions) ? parsed.subscriptions : [];
    for (let i = 0; i < importedSubs.length; i++) {
      const sid = String(importedSubs[i] || '');
      if (sid) subSet.add(sid);
    }
    const mergedSubs = Array.from(subSet.values());
    await this.replaceLocalSubscriptions(mergedSubs);

    const existingSearches = await this.getRecentSearches();
    const searchSet: Set<string> = new Set(existingSearches);
    const importedSearches = Array.isArray(parsed.recentSearches) ? parsed.recentSearches : [];
    for (let i = 0; i < importedSearches.length; i++) {
      const kw = String(importedSearches[i] || '').trim();
      if (kw) searchSet.add(kw);
    }
    const mergedSearches = Array.from(searchSet.values());
    await this.replaceRecentSearches(mergedSearches);

    if (parsed.settings && typeof parsed.settings === 'object') {
      const curPrefs = this.getPlaybackPreferences();
      const s = parsed.settings;
      const mergedPrefs: PlaybackPreferences = {
        speed: typeof s.speed === 'number' && s.speed > 0 ? s.speed : curPrefs.speed,
        quality: typeof s.quality === 'number' ? s.quality : curPrefs.quality,
        autoAdvance: typeof s.autoAdvance === 'boolean' ? s.autoAdvance : curPrefs.autoAdvance,
        pictureInPicture: typeof s.pictureInPicture === 'boolean' ? s.pictureInPicture : curPrefs.pictureInPicture,
        danmaku: typeof s.danmaku === 'boolean' ? s.danmaku : curPrefs.danmaku,
        hardwareDecode: typeof s.hardwareDecode === 'boolean' ? s.hardwareDecode : curPrefs.hardwareDecode,
        fillStyle: s.fillStyle === 'theme' || s.fillStyle === 'cover' || s.fillStyle === 'black' ? s.fillStyle : curPrefs.fillStyle,
        backgroundAudio: typeof s.backgroundAudio === 'boolean' ? s.backgroundAudio : curPrefs.backgroundAudio,
        episodeTransition: typeof s.episodeTransition === 'boolean' ? s.episodeTransition : curPrefs.episodeTransition,
        wifiOnlyDownload: typeof s.wifiOnlyDownload === 'boolean' ? s.wifiOnlyDownload : curPrefs.wifiOnlyDownload,
        verticalEpisodeSwipe: typeof s.verticalEpisodeSwipe === 'boolean' ? s.verticalEpisodeSwipe : curPrefs.verticalEpisodeSwipe,
        quietEpisodeAdvance: typeof s.quietEpisodeAdvance === 'boolean' ? s.quietEpisodeAdvance : curPrefs.quietEpisodeAdvance,
        cloudProgressFailureToast: typeof s.cloudProgressFailureToast === 'boolean' ? s.cloudProgressFailureToast : curPrefs.cloudProgressFailureToast,
        danmakuOpacity: typeof s.danmakuOpacity === 'number' ? s.danmakuOpacity : curPrefs.danmakuOpacity,
        danmakuFontSize: typeof s.danmakuFontSize === 'number' ? s.danmakuFontSize : curPrefs.danmakuFontSize,
        danmakuAreaRatio: typeof s.danmakuAreaRatio === 'number' ? s.danmakuAreaRatio : curPrefs.danmakuAreaRatio,
        sourceUpdatedAt: typeof s.sourceUpdatedAt === 'number' ? s.sourceUpdatedAt : curPrefs.sourceUpdatedAt,
        autoCheckUpdate: typeof s.autoCheckUpdate === 'boolean' ? s.autoCheckUpdate : curPrefs.autoCheckUpdate,
        lastUpdateCheckAtMs: typeof s.lastUpdateCheckAtMs === 'number' ? s.lastUpdateCheckAtMs : curPrefs.lastUpdateCheckAtMs,
        ignoredUpdateKey: typeof s.ignoredUpdateKey === 'string' ? s.ignoredUpdateKey : curPrefs.ignoredUpdateKey,
        displayMode: typeof s.displayMode === 'string' && s.displayMode ? s.displayMode : curPrefs.displayMode,
        themeMode: typeof s.themeMode === 'string' && s.themeMode ? s.themeMode : curPrefs.themeMode
      };
      await this.savePlaybackPreferences(mergedPrefs);
    }

    return {
      historyCount: importedHistory.length,
      favoritesCount: importedFavs.length,
      subscriptionsCount: importedSubs.length,
      searchesCount: importedSearches.length
    };
  }
}
