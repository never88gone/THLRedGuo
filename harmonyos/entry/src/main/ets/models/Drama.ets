export interface DramaItem {
  id: string;
  title: string;
  coverUrl: string;
  remarks: string;
  episodeCount?: number;
  intro?: string;
  tags?: string[];
  category?: string;
  source?: string;
  author?: string;
  heat?: string;
  onlineDate?: string;
  releaseStatus?: string;
  onlineSubscribed?: boolean;
  contentType?: number;
  itemType?: number;
}

export interface SeasonInfo {
  seasonId: string;
  dramaId: string;
  seasonName: string;
  seasonIndex: number;
  coverUrl?: string;
  episodeCount?: number;
  releaseStatus?: string;
  playable?: boolean;
  isSelected: boolean;
}

export interface DramaDetail extends DramaItem {
  seasons: SeasonInfo[];
  episodes: EpisodeInfo[];
  currentSeasonId?: string;
  isFavorited?: boolean;
  lastWatchEpisode?: number;
  lastWatchPosition?: number;
  accessibleCount?: number;
}

export interface EpisodeInfo {
  index: number;
  title: string;
  rawUrl: string;
  episodeId?: string;
  flag?: string;
  isFree?: boolean;
  isCurrent?: boolean;
}

export function getDramaContentTypeLabel(drama?: DramaItem | null): string {
  if (!drama) return '';
  const src = drama.source || '';
  const isHongguo = src === 'hongguo' || src === '' || drama.id.startsWith('hongguo:');
  if (!isHongguo) return '';
  if (drama.contentType === 1003) return '合集';
  if (drama.contentType === 1001) return '短视频';
  return '';
}

export function getDramaDisplayCategory(drama?: DramaItem | null): string {
  if (!drama) return '短剧';
  const base = (drama.category || '').trim() || '短剧';
  const kind = getDramaContentTypeLabel(drama);
  if (kind && (!drama.category || !drama.category.trim() || base === '短剧')) {
    return kind;
  }
  return base;
}
