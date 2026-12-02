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
