import preferences from '@ohos.data.preferences';
import Context from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { DramaItem } from '../../models/Drama';
import { Constants } from '../../common/Constants';
import { DownloadTask } from '../../models/Download';
import { UserProfile } from '../../models/Account';
import { PlaybackPreferences, DEFAULT_PLAYBACK_PREFERENCES, PlayerFillStyleType } from '../../models/Preferences';

export interface WatchHistoryItem {
  dramaId: string;
  dramaTitle: string;
  coverUrl: string;
  episodeIndex: number;
  positionMs: number;
  durationMs: number;
  updatedAt: number;
}

export type PreferencesListener = (prefs: PlaybackPreferences) => void;

export class LocalStore {
  private static instance: LocalStore;
  private prefStore: preferences.Preferences | null = null;
  private context: Context.UIAbilityContext | null = null;
  private cachedPrefs: PlaybackPreferences = LocalStore.clonePrefs(DEFAULT_PLAYBACK_PREFERENCES);
  private prefsListeners: Set<PreferencesListener> = new Set();

  public static getInstance(): LocalStore {
    if (!LocalStore.instance) {
      LocalStore.instance = new LocalStore();
    }
    return LocalStore.instance;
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
      displayMode: src.displayMode,
      themeMode: src.themeMode
    };
  }

  public getContext(): Context.UIAbilityContext | null {
    return this.context;
  }

  public async init(ctx: Context.UIAbilityContext): Promise<void> {
    this.context = ctx;
    try {
      this.prefStore = await preferences.getPreferences(ctx, Constants.PREF_STORE_NAME);
      await this.loadPreferencesInternal();
    } catch (err) {
      hilog.error(0x0000, 'LocalStore', 'init error: %{public}s', JSON.stringify(err));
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
          displayMode: typeof parsed.displayMode === 'string' && parsed.displayMode ? parsed.displayMode : DEFAULT_PLAYBACK_PREFERENCES.displayMode,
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

  public async savePlaybackPreferences(next: PlaybackPreferences): Promise<void> {
    this.cachedPrefs = LocalStore.clonePrefs(next);
    this.prefsListeners.forEach((listener: PreferencesListener) => {
      listener(LocalStore.clonePrefs(this.cachedPrefs));
    });
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_PLAYBACK_SETTINGS, JSON.stringify(this.cachedPrefs));
      await this.prefStore.flush();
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
    const list = await this.getHistory();
    for (let i = 0; i < list.length; i++) {
      if (list[i].dramaId === dramaId) {
        return list[i];
      }
    }
    return null;
  }

  public async saveHistory(item: WatchHistoryItem): Promise<void> {
    if (!this.prefStore) return;
    try {
      let list = await this.getHistory();
      list = list.filter((h: WatchHistoryItem) => h.dramaId !== item.dramaId);
      list.unshift(item);
      if (list.length > 100) {
        list = list.slice(0, 100);
      }
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, JSON.stringify(list));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async removeHistory(dramaId: string): Promise<void> {
    if (!this.prefStore) return;
    try {
      let list = await this.getHistory();
      list = list.filter((h: WatchHistoryItem) => h.dramaId !== dramaId);
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, JSON.stringify(list));
      await this.prefStore.flush();
    } catch (_) {}
  }

  public async clearWatchHistoryOnly(): Promise<void> {
    if (!this.prefStore) return;
    try {
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, '[]');
      await this.prefStore.flush();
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
    const list = await this.getFavorites();
    return list.some((d: DramaItem) => d.id === dramaId);
  }

  public async toggleFavorite(item: DramaItem): Promise<boolean> {
    if (!this.prefStore) return false;
    let list = await this.getFavorites();
    const exists = list.some((d: DramaItem) => d.id === item.id);
    if (exists) {
      list = list.filter((d: DramaItem) => d.id !== item.id);
    } else {
      list.unshift(item);
    }
    await this.prefStore.put(Constants.KEY_FAVORITES, JSON.stringify(list));
    await this.prefStore.flush();
    return !exists;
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
      await this.prefStore.put(Constants.KEY_WATCH_HISTORY, '[]');
      await this.prefStore.put(Constants.KEY_SEARCH_HISTORY, '[]');
      await this.prefStore.flush();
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
    } catch (_) {}
  }
}
