/**
 * 榜单数据条目
 */
export class RankingItem {
  dramaId: string = '';
  rank: number = 0;
  title: string = '';
  coverUrl: string = '';
  heat: string = '';
  trend: string = '';
  remarks: string = '';
  releaseStatus: string = '';
  onlineDate: string = '';
  contentType: number = 0;
  itemType: number = 1;

  constructor(
    dramaId: string,
    rank: number,
    title: string,
    coverUrl: string,
    heat: string,
    trend: string,
    remarks: string,
    releaseStatus: string = '',
    onlineDate: string = '',
    contentType: number = 0,
    itemType: number = 1
  ) {
    this.dramaId = dramaId;
    this.rank = rank;
    this.title = title;
    this.coverUrl = coverUrl;
    this.heat = heat;
    this.trend = trend;
    this.remarks = remarks;
    this.releaseStatus = releaseStatus;
    this.onlineDate = onlineDate;
    this.contentType = contentType;
    this.itemType = itemType;
  }
}

/**
 * 榜单数据模型
 */
export interface RankingBoard {
  boardId: string;
  title: string;
  subTitle?: string;
  items: RankingItem[];
  page?: number;
  hasMore?: boolean;
}

export interface RankingPageResult {
  items: RankingItem[];
  page: number;
  hasMore: boolean;
}
