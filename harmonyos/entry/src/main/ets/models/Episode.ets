export interface PlayResult {
  url: string;
  headers: Record<string, string>;
  danmakuUrl?: string;
  danmakuId?: string;
  episodeId?: string;
  duration?: number;
  width?: number;
  height?: number;
  quality?: number;
  qualities?: number[];
  expiresAt?: number;
  isEncrypted?: boolean;
  decryptionKey?: string;
  mediaBytes?: number;
  mimeType?: string;
  localFilePath?: string;
}

export interface PlaybackState {
  dramaId: string;
  dramaTitle: string;
  episodeIndex: number;
  currentPosition: number;
  duration: number;
  isPlaying: boolean;
  isBuffering: boolean;
  speed: number;
  autoAdvance: boolean;
  videoWidth?: number;
  videoHeight?: number;
  aspectRatio?: number;
  errorMessage?: string;
}

export interface DanmakuItem {
  id: string;
  timeMs: number;
  text: string;
  color: string;
}

export interface DanmakuPageResult {
  episodeId: string;
  startMs: number;
  nextMs: number;
  items: DanmakuItem[];
}
