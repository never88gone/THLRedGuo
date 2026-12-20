export interface UserProfile {
  userId: string;
  bizUserId?: string;
  encodeUserId?: string;
  nickname: string;
  avatarUrl: string;
  isLoggedIn: boolean;
  phoneMasked?: string;
  vipStatus?: string;
}

export interface QRLoginState {
  token: string;
  qrCodeUrl: string;
  status: 'pending' | 'scanned' | 'confirmed' | 'expired';
  expiresAt?: number;
}

export interface AccountSession {
  token: string;
  deviceId: string;
  installId: string;
  expireTime: number;
}

export interface QrDataPayload {
  token?: string;
  qrcode_index_url?: string;
  qrcode?: string;
  status?: string;
  expire_time?: number;
}

export interface QrApiResponse {
  data?: QrDataPayload;
  message?: string;
}

export interface LikedVideoItem {
  id: string;
  title: string;
  seriesId: string;
  cover: string;
  description: string;
  episode?: number;
  episodes: number;
  kind: string;
  likedAt?: number;
}

export interface LikedVideoPage {
  items: LikedVideoItem[];
  hasMore: boolean;
  nextOffset?: number;
  unsupportedCount: number;
}

export interface AnchorItem {
  id: string;
  name: string;
  avatar: string;
  bio: string;
  fansCount?: number;
  worksCount?: number;
  isFollowed?: boolean;
  officialFollowing?: boolean;
  canFollow?: boolean;
  relativeType?: number;
}

export interface FollowingCreatorsPage {
  creators: AnchorItem[];
  hasMore: boolean;
  nextOffset?: number;
  followingDouyinNextOffset?: number;
}

export interface CloudWatchEntry {
  dramaId: string;
  dramaTitle: string;
  coverUrl: string;
  episodeIndex: number;
  episodes: number;
  positionMs?: number;
  durationMs?: number;
  updatedAt: number;
}

export interface SubscribeDramaItem {
  id: string;
  itemId?: string;
  title: string;
  coverUrl: string;
  intro: string;
  episodes: number;
  category: string;
  tags: string[];
  heat: string;
  onlineDate: string;
  releaseStatus: string;
  isOnline: boolean;
  subscribed: boolean;
  contentType: number;
  itemType: number;
}

export interface SubscribePageResult {
  items: SubscribeDramaItem[];
  hasMore: boolean;
  nextOffset: number;
  onlineTotalCount: number;
  offlineTotalCount: number;
}

export interface SocialEpisodeState {
  id: string;
  number: number;
  liked: boolean;
  count: number;
}

export interface SocialDetailResult {
  id: string;
  episodes: SocialEpisodeState[];
  onlineSubscribed: boolean;
  isOnline: boolean;
  contentType: number;
  itemType: number;
}
