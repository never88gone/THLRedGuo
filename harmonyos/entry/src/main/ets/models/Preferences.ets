export type PlayerFillStyleType = 'black' | 'theme' | 'cover';

export interface PlaybackPreferences {
  speed: number;
  quality: number;
  autoAdvance: boolean;
  pictureInPicture: boolean;
  danmaku: boolean;
  hardwareDecode: boolean;
  fillStyle: PlayerFillStyleType;
  backgroundAudio: boolean;
  episodeTransition: boolean;
  wifiOnlyDownload: boolean;
  verticalEpisodeSwipe: boolean;
  quietEpisodeAdvance: boolean;
  cloudProgressFailureToast: boolean;
  danmakuOpacity: number;
  danmakuFontSize: number;
  danmakuAreaRatio: number;
  sourceUpdatedAt: number;
  autoCheckUpdate: boolean;
  lastUpdateCheckAtMs: number;
  ignoredUpdateKey: string;
  displayMode: string;
  themeMode: string;
}

export const DEFAULT_PLAYBACK_PREFERENCES: PlaybackPreferences = {
  speed: 1.0,
  quality: 1080,
  autoAdvance: true,
  pictureInPicture: true,
  danmaku: true,
  hardwareDecode: true,
  fillStyle: 'black',
  backgroundAudio: true,
  episodeTransition: true,
  wifiOnlyDownload: true,
  verticalEpisodeSwipe: true,
  quietEpisodeAdvance: false,
  cloudProgressFailureToast: false,
  danmakuOpacity: 0.85,
  danmakuFontSize: 14,
  danmakuAreaRatio: 0.55,
  sourceUpdatedAt: 0,
  autoCheckUpdate: true,
  lastUpdateCheckAtMs: 0,
  ignoredUpdateKey: '',
  displayMode: '自动识别设备',
  themeMode: '深色模式'
};

export function getFillStyleLabel(style: PlayerFillStyleType): string {
  if (style === 'theme') return '主题色';
  if (style === 'cover') return '短剧海报氛围';
  return '纯黑';
}

export function getQualityLabel(quality: number): string {
  if (quality === 1080) return '1080P 超清';
  if (quality === 720) return '720P 高清';
  if (quality === 480) return '480P 标清';
  return '自动（优先原画）';
}

export function getSpeedLabel(speed: number): string {
  return speed === 1.0 ? '1.0x (正常)' : `${speed}x`;
}
