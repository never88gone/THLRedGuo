import Context from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { DramaItem, DramaDetail, EpisodeInfo, SeasonInfo } from '../../models/Drama';
import { PlayResult, DanmakuItem, DanmakuPageResult } from '../../models/Episode';
import { CategoryItem } from '../../models/Category';
import { CommentItem, CommentReplyItem, CommentPageResult, CommentReplyPageResult } from '../../models/Comment';
import {
  LikedVideoItem,
  LikedVideoPage,
  AnchorItem,
  FollowingCreatorsPage,
  CloudWatchEntry,
  SubscribeDramaItem,
  SubscribePageResult,
  SocialDetailResult,
  SocialEpisodeState
} from '../../models/Account';
import { normalizeCoverUrl } from '../../common/CoverUtils';
import { RuntimeLogger } from '../log/RuntimeLogger';
import {
  bridgeInit,
  getSpiderVersion,
  getSpiderMeta,
  bridgeReload,
  getDiagnosticsLogs,
  setAccountSessionCookie,
  setNativeSigningConfig,
  bridgeHome,
  bridgeCategory,
  bridgeSearch,
  bridgeDetail,
  bridgePlay,
  bridgeFeed,
  bridgeRankingBoards,
  bridgeRankings,
  bridgeSuggestions,
  bridgeSeriesSeasons,
  bridgeDanmaku,
  bridgeAccountRequest,
  bridgeAccountParse,
  bridgeComments,
  bridgeCommentReplies,
  bridgeCreatorWorks,
  bridgeLikedVideos,
  bridgeFollowingCreators,
  bridgeCloudLibrary,
  bridgeCreatorProfile,
  bridgeCreatorFollow,
  bridgeSocialDetail,
  bridgeFavoriteUpdate,
  bridgeLikeUpdate,
  bridgeProgressUpdate,
  bridgeSubscribeList,
  bridgeSubscribeAction,
  bridgeHasCoverFeature,
  bridgeResolveCover,
  bridgeTakeBlob
} from './HongGuoBridge';
import { getNativeHongguoSigningConfig } from './HongguoNativeSigningConfig';

const TAG = 'CatPawJsRuntime';
const DOMAIN = 0x0000;

interface RawVodItem {
  vod_id?: string | number;
  id?: string | number;
  vod_name?: string;
  title?: string;
  vod_pic?: string;
  cover?: string;
  coverUrl?: string;
  vod_remarks?: string;
  remarks?: string;
  vod_content?: string;
  intro?: string;
  vod_episodes?: number;
  episode_cnt?: number;
  vod_play_url?: string;
  vod_play_from?: string;
  vod_release_status?: string;
  vod_category?: string;
  vod_tag?: string | string[];
  tags?: string[];
  vod_heat?: string;
  vod_year?: string;
  vod_subscribed?: boolean;
  vod_content_type?: number;
  vod_item_type?: number;
  accessible_count?: number;
  season?: number;
  playable?: boolean;
}

interface RawCategoryResponse {
  list?: RawVodItem[];
  page?: number;
  pagecount?: number;
  hasMore?: boolean;
  total?: number;
}

interface RawHomeResponse {
  class?: Array<Record<string, string>>;
  classes?: Array<Record<string, string>>;
}

interface RawPlayResponse {
  url?: string;
  header?: Record<string, string>;
  parse?: number;
  decryptionKey?: string;
  mediaBytes?: number;
  mimeType?: string;
  quality?: number;
  qualities?: number[];
  expiresAt?: number;
  episodeId?: string;
  danmakuId?: string;
  error?: string;
}

export interface RawRankingBoard {
  id: string;
  name: string;
  description: string;
}

export interface RawRankingResult {
  list: DramaItem[];
  page: number;
  hasMore: boolean;
}

export interface SpiderMetaInfo {
  id: string;
  name: string;
  version: string;
  description: string;
  features: string[];
}

export interface NetworkDiagnosticLog {
  time: number;
  method: string;
  url: string;
  status: number;
  durationMs: number;
  ok: boolean;
  error: string;
}

export interface AccountHttpRequestSpec {
  url: string;
  method: string;
  headers: Record<string, string>;
  body?: string;
}

export class CatPawJsRuntime {
  private static instance: CatPawJsRuntime;
  private isInitialized: boolean = false;
  private initPromise: Promise<void> | null = null;

  public static getInstance(): CatPawJsRuntime {
    if (!CatPawJsRuntime.instance) {
      CatPawJsRuntime.instance = new CatPawJsRuntime();
    }
    return CatPawJsRuntime.instance;
  }

  private syncNativeSigningConfig(): void {
    const cfg = getNativeHongguoSigningConfig();
    if (cfg !== null) {
      setNativeSigningConfig(cfg.id, cfg.material);
    }
  }

  public async init(_context?: Context.UIAbilityContext): Promise<void> {
    if (this.isInitialized) return;
    if (this.initPromise !== null) {
      await this.initPromise;
      return;
    }
    this.initPromise = this.performInit();
    try {
      await this.initPromise;
    } finally {
      this.initPromise = null;
    }
  }

  private async performInit(): Promise<void> {
    if (this.isInitialized) return;
    try {
      this.syncNativeSigningConfig();
      const ok = bridgeInit();
      if (ok) {
        this.isInitialized = true;
        RuntimeLogger.getInstance().info('JsSandbox', `CatPawOpen 运行时初始化成功，版本 v${getSpiderVersion()}`);
      } else {
        hilog.error(DOMAIN, TAG, 'Failed to initialize hongguo.js in bridge');
        RuntimeLogger.getInstance().error('JsSandbox', 'hongguo.js 沙箱初始化失败');
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'CatPawJsRuntime init error: %{public}s', JSON.stringify(err));
      RuntimeLogger.getInstance().error('JsSandbox', `沙箱初始化异常: ${JSON.stringify(err)}`);
    }
  }

  public getVersion(): string {
    return getSpiderVersion();
  }

  public getMeta(): SpiderMetaInfo {
    const raw = getSpiderMeta() as Record<string, Object>;
    return {
      id: String(raw['id'] || 'hongguo'),
      name: String(raw['name'] || '官方免费短剧'),
      version: String(raw['version'] || this.getVersion()),
      description: String(raw['description'] || ''),
      features: Array.isArray(raw['features']) ? (raw['features'] as string[]).slice() : []
    };
  }

  public async reload(): Promise<boolean> {
    try {
      this.syncNativeSigningConfig();
      const ok = bridgeReload();
      this.isInitialized = Boolean(ok);
      if (ok) {
        RuntimeLogger.getInstance().info('JsSandbox', `JS 站源沙箱已重载，当前版本 v${getSpiderVersion()}`);
      } else {
        RuntimeLogger.getInstance().warn('JsSandbox', 'JS 站源沙箱重载返回未就绪');
      }
      return this.isInitialized;
    } catch (err) {
      RuntimeLogger.getInstance().error('JsSandbox', `JS 站源沙箱重载失败: ${JSON.stringify(err)}`);
      return false;
    }
  }

  public isReady(): boolean {
    return this.isInitialized;
  }

  public getDiagnosticsLogs(): NetworkDiagnosticLog[] {
    const raw = getDiagnosticsLogs() as Array<Record<string, Object>>;
    const logs: NetworkDiagnosticLog[] = [];
    for (let i = 0; i < raw.length; i++) {
      const r = raw[i];
      logs.push({
        time: Number(r['time'] || 0),
        method: String(r['method'] || 'GET'),
        url: String(r['url'] || ''),
        status: Number(r['status'] || 0),
        durationMs: Number(r['durationMs'] || 0),
        ok: Boolean(r['ok']),
        error: String(r['error'] || '')
      });
    }
    return logs;
  }

  public syncAccountCookie(active: boolean, cookieHeader: string): void {
    setAccountSessionCookie(active, cookieHeader);
  }

  private async ensureReady(): Promise<void> {
    if (!this.isInitialized) {
      await this.init();
    }
  }

  public async getCategories(): Promise<CategoryItem[]> {
    await this.ensureReady();
    try {
      const homeRes = (await bridgeHome(false)) as RawHomeResponse;
      const rawClasses = homeRes.class || homeRes.classes || [];
      if (Array.isArray(rawClasses) && rawClasses.length > 0) {
        const list: CategoryItem[] = [];
        const seenNames = new Set<string>();
        for (let i = 0; i < rawClasses.length; i++) {
          const c = rawClasses[i];
          const tid = String(c['type_id'] || c['id'] || '').trim();
          const tname = String(c['type_name'] || c['name'] || '').trim();
          if (tid && tname && !seenNames.has(tname)) {
            seenNames.add(tname);
            list.push({ typeId: tid, typeName: tname, isSelected: list.length === 0 });
          }
        }
        if (list.length > 0) {
          return list;
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'getCategories fallback error: %{public}s', JSON.stringify(e));
    }

    return [
      { typeId: 'app:discover:all', typeName: '全部', isSelected: true },
      { typeId: 'app:discover:playlet', typeName: '真人剧', isSelected: false },
      { typeId: 'app:discover:motion_comic', typeName: '漫剧', isSelected: false },
      { typeId: 'app:discover:ai_playlet', typeName: 'AI剧', isSelected: false },
      { typeId: 'app:discover:subscribe', typeName: '新剧预约', isSelected: false }
    ];
  }

  public async getCategoryList(tid: string, page: number): Promise<DramaItem[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeCategory(tid, page, false, {})) as RawCategoryResponse;
      const rawList = res && res.list ? res.list : [];
      return this.mapRawList(rawList);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCategoryList error: %{public}s', JSON.stringify(e));
      return [];
    }
  }

  public async search(keyword: string, page: number = 1): Promise<DramaItem[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeSearch(keyword, false, page)) as RawCategoryResponse;
      const rawList = res && res.list ? res.list : [];
      return this.mapRawList(rawList);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'search error: %{public}s', JSON.stringify(e));
      return [];
    }
  }

  public async getSuggestions(query: string): Promise<string[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeSuggestions(query)) as string[];
      return Array.isArray(res) ? res : [];
    } catch (_) {
      return [];
    }
  }

  public async getFeed(page: number = 1, session: string = ''): Promise<DramaItem[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeFeed(page, session)) as RawCategoryResponse;
      const rawList = res && res.list ? res.list : [];
      if (rawList.length > 0) {
        return this.mapRawList(rawList);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'feed fallback error: %{public}s', JSON.stringify(e));
    }
    return await this.getCategoryList('app:discover:playlet', page);
  }

  public async getDetail(dramaId: string, hintContentType: number = 0, hintItemType: number = 0): Promise<DramaDetail | null> {
    await this.ensureReady();
    try {
      const res = (await bridgeDetail(dramaId, hintContentType, hintItemType)) as Record<string, Object>;
      if (!res) return null;

      let vod: RawVodItem = res as RawVodItem;
      if (res['vod'] && typeof res['vod'] === 'object') {
        vod = res['vod'] as RawVodItem;
      } else if (Array.isArray(res['list']) && (res['list'] as RawVodItem[]).length > 0) {
        vod = (res['list'] as RawVodItem[])[0];
      }

      const id = String(vod.vod_id || vod.id || dramaId);
      const title = String(vod.vod_name || vod.title || '');
      const coverUrl = normalizeCoverUrl(String(vod.vod_pic || vod.cover || vod.coverUrl || ''));
      const remarks = String(vod.vod_remarks || vod.remarks || '');
      const intro = String(vod.vod_content || vod.intro || '');
      const releaseStatus = String(vod.vod_release_status || '');
      const onlineSubscribed = Boolean(vod.vod_subscribed);
      const contentType = Number(vod.vod_content_type || 0);
      const itemType = Number(vod.vod_item_type || 1);
      const category = String(vod.vod_category || '');
      const tags = this.parseTags(vod.vod_tag, vod.tags);
      const episodes: EpisodeInfo[] = [];

      const playUrlRaw = String(vod.vod_play_url || '');
      if (playUrlRaw.trim()) {
        let line = playUrlRaw.trim();
        if (line.indexOf('$$$') >= 0) {
          line = line.split('$$$')[0];
        }
        const parts = line.split('#');
        for (let i = 0; i < parts.length; i++) {
          const item = parts[i].trim();
          if (!item) continue;
          let epTitle = `第${i + 1}集`;
          let rawUrl = item;
          if (item.indexOf('$') >= 0) {
            const sp = item.split('$');
            epTitle = sp[0].trim() || epTitle;
            rawUrl = sp.slice(1).join('$').trim() || rawUrl;
          }
          const epIdMatch = /\/player\/[^/]+\/(\d+)/.exec(rawUrl);
          episodes.push({
            index: i + 1,
            title: epTitle,
            rawUrl: rawUrl,
            episodeId: epIdMatch ? epIdMatch[1] : '',
            flag: 'hongguo',
            isFree: true
          });
        }
      }

      if (episodes.length === 0 && releaseStatus !== 'upcoming') {
        const epCnt = typeof vod.vod_episodes === 'number' && vod.vod_episodes > 0
          ? vod.vod_episodes
          : (typeof vod.episode_cnt === 'number' && vod.episode_cnt > 0 ? vod.episode_cnt : 0);
        for (let i = 1; i <= epCnt; i++) {
          episodes.push({
            index: i,
            title: `第${i}集`,
            rawUrl: `${id}_${i}`,
            flag: 'hongguo',
            isFree: true
          });
        }
      }

      const seasons: SeasonInfo[] = [
        {
          seasonId: id,
          dramaId: id,
          seasonName: '第1季',
          seasonIndex: 1,
          coverUrl: coverUrl,
          episodeCount: episodes.length,
          releaseStatus: releaseStatus,
          playable: releaseStatus !== 'upcoming',
          isSelected: true
        }
      ];

      return {
        id: id,
        title: title,
        coverUrl: coverUrl,
        remarks: remarks || (releaseStatus === 'upcoming' ? '待上线' : `全${episodes.length}集`),
        episodeCount: episodes.length,
        intro: intro,
        category: category,
        tags: tags,
        releaseStatus: releaseStatus,
        onlineSubscribed: onlineSubscribed,
        contentType: contentType,
        itemType: itemType,
        accessibleCount: Number(vod.accessible_count || 0),
        source: 'hongguo',
        seasons: seasons,
        episodes: episodes,
        currentSeasonId: id
      };
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getDetail error: %{public}s', JSON.stringify(e));
      return null;
    }
  }

  public async getSeriesSeasons(dramaId: string): Promise<SeasonInfo[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeSeriesSeasons(dramaId)) as RawCategoryResponse;
      const rawList = res && Array.isArray(res.list) ? res.list : [];
      const seasons: SeasonInfo[] = [];
      for (let i = 0; i < rawList.length; i++) {
        const item = rawList[i];
        const vid = String(item.vod_id || item.id || '');
        if (!vid) continue;
        const seasonIndex = Number(item.season || i + 1);
        seasons.push({
          seasonId: vid,
          dramaId: vid,
          seasonName: `第${seasonIndex}季`,
          seasonIndex: seasonIndex,
          coverUrl: normalizeCoverUrl(String(item.vod_pic || '')),
          episodeCount: Number(item.vod_episodes || 0),
          releaseStatus: String(item.vod_release_status || ''),
          playable: item.playable !== false,
          isSelected: vid === dramaId
        });
      }
      return seasons;
    } catch (_) {
      return [];
    }
  }

  public async resolvePlay(
    flag: string,
    rawUrl: string,
    quality: number = 1080,
    seriesId: string = '',
    avoidUrl: string = '',
    contentType: number = 0
  ): Promise<PlayResult | null> {
    await this.ensureReady();
    try {
      const flags: Array<Record<string, Object>> = [];
      const metaFlag: Record<string, Object> = {};
      if (quality > 0) metaFlag['quality'] = quality;
      if (seriesId) metaFlag['seriesId'] = seriesId;
      if (contentType > 0) metaFlag['contentType'] = contentType;
      flags.push(metaFlag);
      if (avoidUrl) {
        const avoidFlag: Record<string, Object> = {};
        avoidFlag['avoidUrl'] = avoidUrl;
        flags.push(avoidFlag);
      }

      const res = (await bridgePlay(flag || 'flag', rawUrl, flags)) as RawPlayResponse;
      if (res && res.url) {
        return {
          url: res.url,
          headers: res.header || {},
          duration: 0,
          quality: res.quality || quality,
          qualities: Array.isArray(res.qualities) ? res.qualities : [1080, 720, 480],
          expiresAt: res.expiresAt || 0,
          episodeId: res.episodeId || '',
          danmakuId: res.danmakuId || '',
          isEncrypted: !!res.decryptionKey,
          decryptionKey: res.decryptionKey || '',
          mediaBytes: res.mediaBytes || 0,
          mimeType: res.mimeType || ''
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'resolvePlay error: %{public}s', JSON.stringify(e));
    }
    return null;
  }

  public hasCoverFeature(): boolean {
    return Boolean(bridgeHasCoverFeature());
  }

  public async resolveCoverHook(url: string): Promise<Record<string, Object> | null> {
    await this.ensureReady();
    try {
      const res = (await bridgeResolveCover(url)) as Record<string, Object> | null;
      if (res && typeof res === 'object') {
        return res;
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'resolveCoverHook error: %{public}s', JSON.stringify(e));
    }
    return null;
  }

  public takeBlob(blobId: string): Uint8Array | null {
    const raw = bridgeTakeBlob(blobId) as Uint8Array | null;
    if (raw instanceof Uint8Array) {
      return raw;
    }
    return null;
  }

  public async getDanmaku(danmakuId: string, startMs: number, durationMs: number): Promise<DanmakuPageResult> {
    await this.ensureReady();
    try {
      const res = (await bridgeDanmaku(danmakuId, startMs, durationMs)) as Record<string, Object>;
      const rawItems = Array.isArray(res['items']) ? (res['items'] as Array<Record<string, Object>>) : [];
      const items: DanmakuItem[] = [];
      for (let i = 0; i < rawItems.length; i++) {
        const it = rawItems[i];
        items.push({
          id: String(it['id'] || `${startMs}_${i}`),
          timeMs: Number(it['timeMs'] || 0),
          text: String(it['text'] || ''),
          color: String(it['color'] || '#FFFFFF')
        });
      }
      return {
        episodeId: String(res['episodeId'] || danmakuId),
        startMs: Number(res['startMs'] || startMs),
        nextMs: Number(res['nextMs'] || startMs + 30000),
        items: items
      };
    } catch (_) {
      return { episodeId: danmakuId, startMs: startMs, nextMs: startMs + 30000, items: [] };
    }
  }

  public async getRankingBoards(): Promise<RawRankingBoard[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeRankingBoards()) as RawRankingBoard[];
      if (Array.isArray(res) && res.length > 0) {
        return res;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getRankingBoards error: %{public}s', JSON.stringify(e));
    }
    return [
      { id: 'hongguo-app:all:ranklist_hot_sc', name: '热播榜', description: '全网观众都在看的火爆短剧' },
      { id: 'hongguo-app:all:ranklist_soar_sc', name: '飙升榜', description: '人气极速上涨好剧' },
      { id: 'hongguo-app:all:ranklist_new_sc', name: '新剧榜', description: '本周新鲜出炉短剧首发' }
    ];
  }

  public async getRankings(boardId: string, page: number = 1): Promise<RawRankingResult> {
    await this.ensureReady();
    try {
      const res = (await bridgeRankings(boardId, page)) as RawCategoryResponse;
      const rawList = res && res.list ? res.list : [];
      const dramaList = this.mapRawList(rawList);
      const curPage = typeof res.page === 'number' ? res.page : page;
      const pagecount = typeof res.pagecount === 'number' ? res.pagecount : 1;
      const hasMore = typeof res.hasMore === 'boolean'
        ? res.hasMore
        : (curPage < pagecount && dramaList.length > 0);
      return {
        list: dramaList,
        page: curPage,
        hasMore: hasMore
      };
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getRankings error: %{public}s', JSON.stringify(e));
      return { list: [], page: page, hasMore: false };
    }
  }

  public async buildAccountRequest(action: string, payload: Record<string, Object>): Promise<AccountHttpRequestSpec | null> {
    await this.ensureReady();
    try {
      const raw = (await bridgeAccountRequest(action, payload)) as Record<string, Object> | null;
      if (!raw || !raw['url']) return null;
      const rawHeaders = raw['headers'] as Record<string, string> | undefined;
      return {
        url: String(raw['url']),
        method: String(raw['method'] || 'GET').toUpperCase(),
        headers: rawHeaders || {},
        body: raw['body'] !== undefined ? String(raw['body']) : undefined
      };
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'buildAccountRequest %{public}s error: %{public}s', action, JSON.stringify(e));
      return null;
    }
  }

  public parseAccountResponse(action: string, body: string): Record<string, Object> | null {
    try {
      return bridgeAccountParse(action, body) as Record<string, Object> | null;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'parseAccountResponse %{public}s error: %{public}s', action, JSON.stringify(e));
      throw e as Error;
    }
  }

  public async getComments(bookId: string, cursor: string = '', count: number = 20): Promise<CommentPageResult> {
    await this.ensureReady();
    try {
      const res = (await bridgeComments(bookId, cursor, count)) as Record<string, Object>;
      if (res && Array.isArray(res['list'])) {
        const rawList = res['list'] as Array<Record<string, Object>>;
        const list: CommentItem[] = [];
        for (let i = 0; i < rawList.length; i++) {
          const item = rawList[i];
          list.push({
            id: String(item['id'] || ''),
            text: String(item['text'] || ''),
            userName: String(item['userName'] || '剧友'),
            userAvatar: normalizeCoverUrl(String(item['userAvatar'] || '')),
            userId: String(item['userId'] || ''),
            createTime: Number(item['createTime'] || 0),
            diggCount: Number(item['diggCount'] || 0),
            replyCount: Number(item['replyCount'] || 0)
          });
        }
        return {
          total: Number(res['total'] || list.length),
          hasMore: Boolean(res['hasMore']),
          cursor: String(res['cursor'] || ''),
          list: list
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getComments error: %{public}s', JSON.stringify(e));
    }
    return { total: 0, hasMore: false, cursor: '', list: [] };
  }

  public async getCommentReplies(
    commentId: string,
    bookId: string,
    cursor: string = '',
    count: number = 20
  ): Promise<CommentReplyPageResult> {
    await this.ensureReady();
    try {
      const res = (await bridgeCommentReplies(commentId, bookId, cursor, count)) as Record<string, Object>;
      if (res && Array.isArray(res['list'])) {
        const rawList = res['list'] as Array<Record<string, Object>>;
        const list: CommentReplyItem[] = [];
        for (let i = 0; i < rawList.length; i++) {
          const item = rawList[i];
          list.push({
            id: String(item['id'] || ''),
            text: String(item['text'] || ''),
            userName: String(item['userName'] || '剧友'),
            userAvatar: normalizeCoverUrl(String(item['userAvatar'] || '')),
            userId: String(item['userId'] || ''),
            replyToUserName: String(item['replyToUserName'] || ''),
            createTime: Number(item['createTime'] || 0),
            diggCount: Number(item['diggCount'] || 0)
          });
        }
        return {
          total: Number(res['total'] || list.length),
          hasMore: Boolean(res['hasMore']),
          cursor: String(res['cursor'] || ''),
          list: list
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCommentReplies error: %{public}s', JSON.stringify(e));
    }
    return { total: 0, hasMore: false, cursor: '', list: [] };
  }

  public async getCreatorWorks(userId: string, cursor: string = '', count: number = 20): Promise<DramaItem[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeCreatorWorks(userId, cursor, count)) as Record<string, Object>;
      if (res && Array.isArray(res['items'])) {
        const rawItems = res['items'] as Array<Record<string, Object>>;
        const list: DramaItem[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const item = rawItems[i];
          const id = String(item['id'] || '');
          const title = String(item['title'] || '');
          if (!id || !title) continue;
          const episodes = Number(item['episodes'] || 0);
          list.push({
            id: id,
            title: title,
            coverUrl: normalizeCoverUrl(String(item['cover'] || '')),
            remarks: episodes > 0 ? `全${episodes}集` : '',
            intro: String(item['description'] || ''),
            episodeCount: episodes,
            contentType: Number(item['contentType'] || 0),
            itemType: Number(item['itemType'] || 1),
            source: 'hongguo'
          });
        }
        return list;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCreatorWorks error: %{public}s', JSON.stringify(e));
    }
    return [];
  }

  public async getLikedVideos(offset: number = 0, count: number = 20): Promise<LikedVideoPage> {
    await this.ensureReady();
    try {
      const res = (await bridgeLikedVideos(offset, count)) as Record<string, Object>;
      if (res && Array.isArray(res['items'])) {
        const rawItems = res['items'] as Array<Record<string, Object>>;
        const list: LikedVideoItem[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const item = rawItems[i];
          list.push({
            id: String(item['id'] || ''),
            title: String(item['title'] || ''),
            seriesId: String(item['seriesId'] || item['id'] || ''),
            cover: normalizeCoverUrl(String(item['cover'] || '')),
            description: String(item['description'] || ''),
            episode: item['episode'] !== undefined && item['episode'] !== null ? Number(item['episode']) : undefined,
            episodes: Number(item['episodes'] || 0),
            kind: String(item['kind'] || 'episode'),
            likedAt: item['likedAt'] !== undefined ? Number(item['likedAt']) : undefined
          });
        }
        return {
          items: list,
          hasMore: Boolean(res['hasMore']),
          nextOffset: res['nextOffset'] !== undefined && res['nextOffset'] !== null ? Number(res['nextOffset']) : undefined,
          unsupportedCount: Number(res['unsupportedCount'] || 0)
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getLikedVideos error: %{public}s', JSON.stringify(e));
    }
    return { items: [], hasMore: false, unsupportedCount: 0 };
  }

  public async getFollowingCreators(userId: string, offset: number = 0, count: number = 20): Promise<FollowingCreatorsPage> {
    await this.ensureReady();
    try {
      const res = (await bridgeFollowingCreators(userId, offset, count)) as Record<string, Object>;
      if (res && Array.isArray(res['creators'])) {
        const rawItems = res['creators'] as Array<Record<string, Object>>;
        const list: AnchorItem[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const item = rawItems[i];
          list.push({
            id: String(item['id'] || ''),
            name: String(item['name'] || '红果主播'),
            avatar: normalizeCoverUrl(String(item['avatar'] || '')),
            bio: String(item['description'] || ''),
            worksCount: item['worksCount'] !== undefined && item['worksCount'] !== null ? Number(item['worksCount']) : undefined,
            isFollowed: item['following'] === false ? false : true,
            officialFollowing: item['following'] !== undefined ? Boolean(item['following']) : undefined,
            canFollow: item['canFollow'] !== undefined ? Boolean(item['canFollow']) : true,
            relativeType: item['relativeType'] !== undefined ? Number(item['relativeType']) : 2
          });
        }
        return {
          creators: list,
          hasMore: Boolean(res['hasMore']),
          nextOffset: res['nextOffset'] !== undefined && res['nextOffset'] !== null ? Number(res['nextOffset']) : undefined,
          followingDouyinNextOffset: res['followingDouyinNextOffset'] !== undefined && res['followingDouyinNextOffset'] !== null ? Number(res['followingDouyinNextOffset']) : undefined
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getFollowingCreators error: %{public}s', JSON.stringify(e));
    }
    return { creators: [], hasMore: false };
  }

  public async getCloudLibrary(history: boolean, userId: string): Promise<CloudWatchEntry[]> {
    await this.ensureReady();
    try {
      const res = (await bridgeCloudLibrary(history, userId)) as Record<string, Object>;
      if (res && Array.isArray(res['items'])) {
        const rawItems = res['items'] as Array<Record<string, Object>>;
        const list: CloudWatchEntry[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const item = rawItems[i];
          const id = String(item['id'] || '');
          if (!id) continue;
          list.push({
            dramaId: id,
            dramaTitle: String(item['title'] || '未知短剧'),
            coverUrl: normalizeCoverUrl(String(item['cover'] || '')),
            episodeIndex: Number(item['episode'] || 1),
            episodes: Number(item['episodes'] || 0),
            positionMs: Number(item['positionMs'] || 0),
            durationMs: Number(item['durationMs'] || 0),
            updatedAt: Number(item['updatedAt'] || Date.now())
          });
        }
        return list;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCloudLibrary error: %{public}s', JSON.stringify(e));
    }
    return [];
  }

  public async getCreatorProfile(userId: string): Promise<AnchorItem | null> {
    await this.ensureReady();
    try {
      const res = (await bridgeCreatorProfile(userId)) as Record<string, Object>;
      if (res && res['creator'] && typeof res['creator'] === 'object') {
        const c = res['creator'] as Record<string, Object>;
        return {
          id: String(c['id'] || userId),
          name: String(c['name'] || '红果主播'),
          avatar: normalizeCoverUrl(String(c['avatar'] || '')),
          bio: String(c['description'] || ''),
          worksCount: c['worksCount'] !== undefined && c['worksCount'] !== null ? Number(c['worksCount']) : undefined,
          isFollowed: c['following'] === true,
          officialFollowing: c['following'] !== undefined ? Boolean(c['following']) : undefined,
          canFollow: c['canFollow'] !== undefined ? Boolean(c['canFollow']) : true,
          relativeType: c['relativeType'] !== undefined ? Number(c['relativeType']) : 2
        };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCreatorProfile error: %{public}s', JSON.stringify(e));
    }
    return null;
  }

  public async setCreatorFollowing(userId: string, relativeType: number, follow: boolean): Promise<boolean> {
    await this.ensureReady();
    try {
      const res = (await bridgeCreatorFollow(userId, relativeType, follow)) as Record<string, Object>;
      return Boolean(res && res['valid'] === true);
    } catch (_) {
      return false;
    }
  }

  public async getSocialDetail(seriesId: string): Promise<SocialDetailResult | null> {
    await this.ensureReady();
    try {
      const res = (await bridgeSocialDetail(seriesId)) as Record<string, Object> | null;
      if (!res) return null;
      const rawEps = Array.isArray(res['episodes']) ? (res['episodes'] as Array<Record<string, Object>>) : [];
      const episodes: SocialEpisodeState[] = [];
      for (let i = 0; i < rawEps.length; i++) {
        const ep = rawEps[i];
        episodes.push({
          id: String(ep['id'] || ''),
          number: Number(ep['number'] || 0),
          liked: Boolean(ep['liked']),
          count: Number(ep['count'] || 0)
        });
      }
      return {
        id: String(res['id'] || seriesId),
        episodes: episodes,
        onlineSubscribed: Boolean(res['onlineSubscribed']),
        isOnline: Boolean(res['isOnline']),
        contentType: Number(res['contentType'] || 0),
        itemType: Number(res['itemType'] || 1)
      };
    } catch (_) {
      return null;
    }
  }

  public async updateCloudFavorite(seriesId: string, favorite: boolean): Promise<boolean> {
    await this.ensureReady();
    try {
      const res = (await bridgeFavoriteUpdate(seriesId, favorite)) as Record<string, Object> | null;
      return Boolean(res && res['valid'] === true);
    } catch (_) {
      return false;
    }
  }

  public async updateEpisodeLike(seriesId: string, itemId: string, like: boolean): Promise<boolean> {
    await this.ensureReady();
    try {
      const res = (await bridgeLikeUpdate(seriesId, itemId, like)) as Record<string, Object> | null;
      return Boolean(res && res['valid'] === true);
    } catch (_) {
      return false;
    }
  }

  public async updateCloudProgress(
    seriesId: string,
    itemId: string,
    episode: number,
    positionMs: number,
    durationMs: number
  ): Promise<boolean> {
    await this.ensureReady();
    try {
      const res = (await bridgeProgressUpdate(seriesId, itemId, episode, positionMs, durationMs)) as Record<string, Object> | null;
      return Boolean(res && res['valid'] === true);
    } catch (_) {
      return false;
    }
  }

  public async getSubscribeList(offset: number = 0, count: number = 20): Promise<SubscribePageResult> {
    await this.ensureReady();
    try {
      const res = (await bridgeSubscribeList(offset, count)) as Record<string, Object> | null;
      if (res && Array.isArray(res['items'])) {
        const rawItems = res['items'] as Array<Record<string, Object>>;
        const items: SubscribeDramaItem[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const it = rawItems[i];
          items.push({
            id: String(it['id'] || ''),
            itemId: String(it['itemId'] || it['id'] || ''),
            title: String(it['title'] || ''),
            coverUrl: normalizeCoverUrl(String(it['cover'] || '')),
            intro: String(it['description'] || ''),
            episodes: Number(it['episodes'] || 0),
            category: String(it['category'] || '短剧'),
            tags: Array.isArray(it['tags']) ? (it['tags'] as string[]) : [],
            heat: String(it['heat'] || ''),
            onlineDate: String(it['onlineDate'] || ''),
            releaseStatus: String(it['releaseStatus'] || ''),
            isOnline: Boolean(it['isOnline']),
            subscribed: it['subscribed'] !== false,
            contentType: Number(it['contentType'] || 1002),
            itemType: Number(it['itemType'] || 1)
          });
        }
        return {
          items: items,
          hasMore: Boolean(res['hasMore']),
          nextOffset: Number(res['nextOffset'] || 0),
          onlineTotalCount: Number(res['onlineTotalCount'] || 0),
          offlineTotalCount: Number(res['offlineTotalCount'] || 0)
        };
      }
    } catch (_) {}
    return { items: [], hasMore: false, nextOffset: 0, onlineTotalCount: 0, offlineTotalCount: 0 };
  }

  public async setSubscribe(
    seriesId: string,
    contentType: number,
    itemType: number,
    subscribe: boolean,
    itemId: string = ''
  ): Promise<boolean> {
    await this.ensureReady();
    try {
      const res = (await bridgeSubscribeAction(seriesId, contentType, itemType, subscribe, itemId)) as Record<string, Object> | null;
      if (!res || res['valid'] !== true) {
        return false;
      }
      if (!subscribe && Array.isArray(res['delFailList'])) {
        const failList = res['delFailList'] as Array<Object>;
        const cleanSeriesId = seriesId.replace(/^hongguo:/, '');
        const cleanItemId = itemId.replace(/^hongguo:/, '');
        for (let i = 0; i < failList.length; i++) {
          const failed = String(failList[i] || '').trim();
          if (failed && (failed === cleanSeriesId || (cleanItemId && failed === cleanItemId) || failed === '0')) {
            return false;
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  private parseTags(vodTag?: string | string[], tags?: string[]): string[] {
    if (Array.isArray(tags) && tags.length > 0) {
      return tags;
    }
    if (Array.isArray(vodTag) && vodTag.length > 0) {
      return vodTag;
    }
    if (typeof vodTag === 'string' && vodTag.trim()) {
      return vodTag.split(',').map((t: string) => t.trim()).filter((t: string) => t.length > 0);
    }
    return [];
  }

  private mapRawList(rawList: RawVodItem[]): DramaItem[] {
    const list: DramaItem[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const item = rawList[i];
      const id = String(item.vod_id || item.id || '');
      const title = String(item.vod_name || item.title || '');
      if (!id || !title) continue;

      const rawPic = String(item.vod_pic || item.cover || item.coverUrl || '');
      const coverUrl = normalizeCoverUrl(rawPic);
      const remarks = String(item.vod_remarks || item.remarks || '');
      const intro = String(item.vod_content || item.intro || '');
      const episodeCount = typeof item.vod_episodes === 'number'
        ? item.vod_episodes
        : (typeof item.episode_cnt === 'number' ? item.episode_cnt : 0);
      const releaseStatus = String(item.vod_release_status || '');

      list.push({
        id: id,
        title: title,
        coverUrl: coverUrl,
        remarks: remarks || (releaseStatus === 'upcoming' ? '待上线' : (episodeCount > 0 ? `全${episodeCount}集` : '')),
        intro: intro,
        episodeCount: episodeCount,
        category: String(item.vod_category || ''),
        tags: this.parseTags(item.vod_tag, item.tags),
        heat: String(item.vod_heat || ''),
        onlineDate: String(item.vod_year || ''),
        releaseStatus: releaseStatus,
        onlineSubscribed: Boolean(item.vod_subscribed),
        contentType: Number(item.vod_content_type || 0),
        itemType: Number(item.vod_item_type || 1),
        source: 'hongguo'
      });
    }
    return list;
  }
}
