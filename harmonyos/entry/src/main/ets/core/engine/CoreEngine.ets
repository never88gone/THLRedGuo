import { DramaItem, DramaDetail, SeasonInfo } from '../../models/Drama';
import { CategoryItem } from '../../models/Category';
import { RankingBoard, RankingItem, RankingPageResult } from '../../models/Ranking';
import { PlayResult, DanmakuPageResult } from '../../models/Episode';
import { CommentPageResult, CommentReplyPageResult } from '../../models/Comment';
import {
  LikedVideoPage,
  FollowingCreatorsPage,
  CloudWatchEntry,
  AnchorItem,
  SubscribePageResult,
  SocialDetailResult
} from '../../models/Account';
import { CatPawJsRuntime, NetworkDiagnosticLog, SpiderMetaInfo } from '../js/CatPawJsRuntime';
import { CoverCacheService } from '../js/CoverCacheService';

export class CoreEngine {
  private static instance: CoreEngine;
  private runtime: CatPawJsRuntime = CatPawJsRuntime.getInstance();

  public static getInstance(): CoreEngine {
    if (!CoreEngine.instance) {
      CoreEngine.instance = new CoreEngine();
    }
    return CoreEngine.instance;
  }

  public getSpiderVersion(): string {
    return this.runtime.getVersion();
  }

  public getSpiderMeta(): SpiderMetaInfo {
    return this.runtime.getMeta();
  }

  public async reloadSpider(): Promise<boolean> {
    return await this.runtime.reload();
  }

  public isRuntimeReady(): boolean {
    return this.runtime.isReady();
  }

  public getNetworkDiagnostics(): NetworkDiagnosticLog[] {
    return this.runtime.getDiagnosticsLogs();
  }

  public hasCoverFeature(): boolean {
    return this.runtime.hasCoverFeature();
  }

  public async resolveCover(coverUrl: string, force: boolean = false): Promise<string> {
    return await CoverCacheService.getInstance().resolveCover(coverUrl, force);
  }

  public async getCategories(): Promise<CategoryItem[]> {
    return await this.runtime.getCategories();
  }

  public async loadCategoryDramas(typeId: string, page: number): Promise<DramaItem[]> {
    return await this.runtime.getCategoryList(typeId, page);
  }

  public async searchDramas(query: string, page: number = 1): Promise<DramaItem[]> {
    if (!query.trim()) return [];
    return await this.runtime.search(query.trim(), page);
  }

  public async getSearchSuggestions(query: string): Promise<string[]> {
    return await this.runtime.getSuggestions(query);
  }

  public async getDramaDetail(id: string, contentType: number = 0, itemType: number = 0): Promise<DramaDetail | null> {
    return await this.runtime.getDetail(id, contentType, itemType);
  }

  public async getSeriesSeasons(dramaId: string): Promise<SeasonInfo[]> {
    return await this.runtime.getSeriesSeasons(dramaId);
  }

  public async resolvePlayback(
    flag: string,
    rawUrl: string,
    quality: number = 1080,
    seriesId: string = '',
    avoidUrl: string = '',
    contentType: number = 0
  ): Promise<PlayResult | null> {
    return await this.runtime.resolvePlay(flag, rawUrl, quality, seriesId, avoidUrl, contentType);
  }

  public async getDanmaku(danmakuId: string, startMs: number, durationMs: number): Promise<DanmakuPageResult> {
    return await this.runtime.getDanmaku(danmakuId, startMs, durationMs);
  }

  public async getFeedDramas(page: number = 1, session: string = ''): Promise<DramaItem[]> {
    return await this.runtime.getFeed(page, session);
  }

  public async getRankingBoards(): Promise<RankingBoard[]> {
    try {
      const rawBoards = await this.runtime.getRankingBoards();
      const boards: RankingBoard[] = [];
      for (let i = 0; i < rawBoards.length; i++) {
        const b = rawBoards[i];
        boards.push({
          boardId: b.id,
          title: b.name,
          subTitle: b.description || '每日实时更新',
          items: []
        });
      }
      return boards;
    } catch (_) {
      return [
        { boardId: 'hongguo-app:all:ranklist_hot_sc', title: '热播榜', subTitle: '全网观众都在看的火爆短剧', items: [] },
        { boardId: 'hongguo-app:all:ranklist_soar_sc', title: '飙升榜', subTitle: '人气极速上涨好剧', items: [] },
        { boardId: 'hongguo-app:all:ranklist_new_sc', title: '新剧榜', subTitle: '本周新鲜出炉短剧首发', items: [] }
      ];
    }
  }

  public async getRankings(boardId: string, page: number = 1): Promise<RankingPageResult> {
    try {
      const res = await this.runtime.getRankings(boardId, page);
      const items: RankingItem[] = [];
      const startIndex = (page - 1) * 20;
      for (let i = 0; i < res.list.length; i++) {
        const d = res.list[i];
        const rank = startIndex + i + 1;
        const heat = d.heat || `${(Math.max(10, 99.8 - rank * 0.8)).toFixed(1)}万`;
        const trend = rank === 1 ? 'top' : (rank % 2 === 0 ? 'up' : 'same');
        items.push(new RankingItem(
          d.id,
          rank,
          d.title,
          d.coverUrl,
          heat,
          trend,
          d.remarks,
          d.releaseStatus || '',
          d.onlineDate || '',
          d.contentType || 0,
          d.itemType || 1
        ));
      }
      return {
        items: items,
        page: res.page,
        hasMore: res.hasMore
      };
    } catch (_) {
      return { items: [], page: page, hasMore: false };
    }
  }

  public async getDramaComments(bookId: string, cursor: string = '', count: number = 20): Promise<CommentPageResult> {
    return await this.runtime.getComments(bookId, cursor, count);
  }

  public async getCommentReplies(
    commentId: string,
    bookId: string,
    cursor: string = '',
    count: number = 20
  ): Promise<CommentReplyPageResult> {
    return await this.runtime.getCommentReplies(commentId, bookId, cursor, count);
  }

  public async getCreatorWorks(userId: string, cursor: string = '', count: number = 20): Promise<DramaItem[]> {
    return await this.runtime.getCreatorWorks(userId, cursor, count);
  }

  public async fetchLikedVideos(offset: number = 0, count: number = 20): Promise<LikedVideoPage> {
    return await this.runtime.getLikedVideos(offset, count);
  }

  public async fetchFollowingCreators(userId: string, offset: number = 0, count: number = 20): Promise<FollowingCreatorsPage> {
    return await this.runtime.getFollowingCreators(userId, offset, count);
  }

  public async fetchCloudLibrary(history: boolean, userId: string): Promise<CloudWatchEntry[]> {
    return await this.runtime.getCloudLibrary(history, userId);
  }

  public async fetchCreatorProfile(userId: string): Promise<AnchorItem | null> {
    return await this.runtime.getCreatorProfile(userId);
  }

  public async setCreatorFollowing(userId: string, relativeType: number, follow: boolean): Promise<boolean> {
    return await this.runtime.setCreatorFollowing(userId, relativeType, follow);
  }

  public async getSocialDetail(seriesId: string): Promise<SocialDetailResult | null> {
    return await this.runtime.getSocialDetail(seriesId);
  }

  public async updateCloudFavorite(seriesId: string, favorite: boolean): Promise<boolean> {
    return await this.runtime.updateCloudFavorite(seriesId, favorite);
  }

  public async updateEpisodeLike(seriesId: string, itemId: string, like: boolean): Promise<boolean> {
    return await this.runtime.updateEpisodeLike(seriesId, itemId, like);
  }

  public async updateCloudProgress(
    seriesId: string,
    itemId: string,
    episode: number,
    positionMs: number,
    durationMs: number
  ): Promise<boolean> {
    return await this.runtime.updateCloudProgress(seriesId, itemId, episode, positionMs, durationMs);
  }

  public async getSubscribeList(offset: number = 0, count: number = 20): Promise<SubscribePageResult> {
    return await this.runtime.getSubscribeList(offset, count);
  }

  public async setSubscribe(
    seriesId: string,
    contentType: number,
    itemType: number,
    subscribe: boolean,
    itemId: string = ''
  ): Promise<boolean> {
    return await this.runtime.setSubscribe(seriesId, contentType, itemType, subscribe, itemId);
  }
}
