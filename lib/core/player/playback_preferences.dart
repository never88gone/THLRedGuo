import 'package:flutter/painting.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_preferences.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';

const playbackSpeeds = [.5, .75, 1.0, 1.25, 1.5, 2.0, 3.0];
const playbackBufferSizeMbOptions = [4, 16, 32, 64, 128, 256];
const playbackCacheDurationSecsOptions = [8, 16, 30, 60, 120];
const defaultPlaybackBufferSizeMb = 32;
const defaultPlaybackCacheDurationSecs = 16;

enum PlayerVideoScaleMode {
  contain('自适应居中', '保持画面比例完整显示并居中'),
  topContain('置顶自适应', '保持画面比例贴近顶部显示，减少上方黑边'),
  cover('铺满裁剪', '等比放大填满视口，自动裁剪边缘消除黑边'),
  stretch('拉伸填满', '拉伸画面填满整个播放视口区域');

  const PlayerVideoScaleMode(this.label, this.description);
  final String label;
  final String description;

  BoxFit get boxFit => switch (this) {
    PlayerVideoScaleMode.contain => BoxFit.contain,
    PlayerVideoScaleMode.topContain => BoxFit.contain,
    PlayerVideoScaleMode.cover => BoxFit.cover,
    PlayerVideoScaleMode.stretch => BoxFit.fill,
  };

  Alignment get alignment => switch (this) {
    PlayerVideoScaleMode.topContain => Alignment.topCenter,
    _ => Alignment.center,
  };
}

enum PlayerFillStyle {
  black('纯黑', '传统经典纯黑底色，沉浸无干扰'),
  theme('目前应该使用的主题色', '融合当前应用深色或浅色主题背景色'),
  cover('短剧的图片', '提取当前播放短剧海报进行氛围高斯模糊填充');

  const PlayerFillStyle(this.label, this.description);
  final String label;
  final String description;
}

enum PlaybackDecoderMode {
  hardware('极速硬解优先', '启用 GPU/MediaCodec 硬件加速，大屏低功耗更流畅'),
  compatible('兼容稳定模式', 'MediaKit 兼容软解引擎，专治黑屏无画面、声音正常但无图像');

  const PlaybackDecoderMode(this.label, this.description);
  final String label;
  final String description;
}

enum FeedPlayerMode {
  single('单播放器（默认）', '仅保留当前 1 个播放器，省内存与解码资源'),
  triple('三播放器预加载', '同时预加载上下相邻视频，滑动无感秒切');

  const FeedPlayerMode(this.label, this.description);
  final String label;
  final String description;
}

class PlaybackPreferences {
  const PlaybackPreferences({
    this.speed = 1,
    this.quality = 0,
    this.autoAdvance = true,
    this.pictureInPicture = true,
    this.danmaku = true,
    this.danmakuStyle = const DanmakuStyle(),
    this.preload = true,
    this.enhancement = const VideoEnhancementPreferences(),
    this.decoderMode = PlaybackDecoderMode.hardware,
    this.volume = 100.0,
    this.fillStyle = PlayerFillStyle.black,
    this.videoScaleMode = PlayerVideoScaleMode.contain,
    this.bufferSizeMb = defaultPlaybackBufferSizeMb,
    this.cacheDurationSecs = defaultPlaybackCacheDurationSecs,
    this.backgroundAudio = false,
    this.episodeTransition = true,
    this.quietEpisodeAdvance = true,
    this.verticalEpisodeSwipe = true,
    this.dualPlayerSwitch = true,
    this.feedPlayerMode = FeedPlayerMode.single,
  });

  final double speed;
  final int quality;
  final bool autoAdvance;
  final bool pictureInPicture;
  final bool danmaku;
  final DanmakuStyle danmakuStyle;
  final bool preload;
  final VideoEnhancementPreferences enhancement;
  final PlaybackDecoderMode decoderMode;
  final double volume;
  final PlayerFillStyle fillStyle;
  final PlayerVideoScaleMode videoScaleMode;
  final int bufferSizeMb;
  final int cacheDurationSecs;
  final bool backgroundAudio;
  final bool episodeTransition;
  final bool quietEpisodeAdvance;
  final bool verticalEpisodeSwipe;
  final bool dualPlayerSwitch;
  final FeedPlayerMode feedPlayerMode;

  int get nextEpisodeWarmupBytes => (bufferSizeMb.clamp(4, 256) * 256 * 1024)
      .clamp(4 * 1024 * 1024, 16 * 1024 * 1024);

  PlaybackPreferences copyWith({
    double? speed,
    int? quality,
    bool? autoAdvance,
    bool? pictureInPicture,
    bool? danmaku,
    DanmakuStyle? danmakuStyle,
    bool? preload,
    VideoEnhancementPreferences? enhancement,
    PlaybackDecoderMode? decoderMode,
    double? volume,
    PlayerFillStyle? fillStyle,
    PlayerVideoScaleMode? videoScaleMode,
    int? bufferSizeMb,
    int? cacheDurationSecs,
    bool? backgroundAudio,
    bool? episodeTransition,
    bool? quietEpisodeAdvance,
    bool? verticalEpisodeSwipe,
    bool? dualPlayerSwitch,
    FeedPlayerMode? feedPlayerMode,
  }) => PlaybackPreferences(
    speed: speed ?? this.speed,
    quality: quality ?? this.quality,
    autoAdvance: autoAdvance ?? this.autoAdvance,
    pictureInPicture: pictureInPicture ?? this.pictureInPicture,
    danmaku: danmaku ?? this.danmaku,
    danmakuStyle: danmakuStyle ?? this.danmakuStyle,
    preload: preload ?? this.preload,
    enhancement: enhancement ?? this.enhancement,
    decoderMode: decoderMode ?? this.decoderMode,
    volume: volume ?? this.volume,
    fillStyle: fillStyle ?? this.fillStyle,
    videoScaleMode: videoScaleMode ?? this.videoScaleMode,
    bufferSizeMb: (bufferSizeMb ?? this.bufferSizeMb).clamp(4, 256),
    cacheDurationSecs: (cacheDurationSecs ?? this.cacheDurationSecs).clamp(
      4,
      300,
    ),
    backgroundAudio: backgroundAudio ?? this.backgroundAudio,
    episodeTransition: episodeTransition ?? this.episodeTransition,
    quietEpisodeAdvance: quietEpisodeAdvance ?? this.quietEpisodeAdvance,
    verticalEpisodeSwipe: verticalEpisodeSwipe ?? this.verticalEpisodeSwipe,
    dualPlayerSwitch: dualPlayerSwitch ?? this.dualPlayerSwitch,
    feedPlayerMode: feedPlayerMode ?? this.feedPlayerMode,
  );

  Map<String, dynamic> toJson() => {
    'speed': speed,
    'quality': quality,
    'autoAdvance': autoAdvance,
    'pictureInPicture': pictureInPicture,
    'danmaku': danmaku,
    'danmakuStyle': danmakuStyle.toJson(),
    'preload': preload,
    'enhancement': enhancement.toJson(),
    'decoderMode': decoderMode.name,
    'volume': volume,
    'fillStyle': fillStyle.name,
    'videoScaleMode': videoScaleMode.name,
    'bufferSizeMb': bufferSizeMb,
    'cacheDurationSecs': cacheDurationSecs,
    'backgroundAudio': backgroundAudio,
    'episodeTransition': episodeTransition,
    'quietEpisodeAdvance': quietEpisodeAdvance,
    'verticalEpisodeSwipe': verticalEpisodeSwipe,
    'dualPlayerSwitch': dualPlayerSwitch,
    'feedPlayerMode': feedPlayerMode.name,
  };

  factory PlaybackPreferences.fromJson(Map<String, dynamic> value) {
    final speed = (value['speed'] as num? ?? 1).toDouble();
    final quality = value['quality'] as int? ?? 0;
    final autoAdvance = value['autoAdvance'] as bool? ?? true;
    final pictureInPicture = value['pictureInPicture'] as bool? ?? true;
    final danmaku = value['danmaku'] as bool? ?? true;
    final danmakuStyle = value['danmakuStyle'] is Map
        ? DanmakuStyle.fromJson(value['danmakuStyle'] as Map<String, dynamic>)
        : const DanmakuStyle();
    final preload = value['preload'] as bool? ?? true;
    final decoderModeStr = value['decoderMode'] as String?;
    final decoderMode = PlaybackDecoderMode.values.firstWhere(
      (e) => e.name == decoderModeStr,
      orElse: () => PlaybackDecoderMode.hardware,
    );
    final volume = (value['volume'] as num? ?? 100.0).toDouble().clamp(
      0.0,
      100.0,
    );
    final fillStyleStr = value['fillStyle'] as String?;
    final fillStyle = PlayerFillStyle.values.firstWhere(
      (e) => e.name == fillStyleStr,
      orElse: () => PlayerFillStyle.black,
    );
    final videoScaleModeStr = value['videoScaleMode'] as String?;
    final videoScaleMode = PlayerVideoScaleMode.values.firstWhere(
      (e) => e.name == videoScaleModeStr,
      orElse: () => PlayerVideoScaleMode.contain,
    );
    final bufferSizeMb =
        (value['bufferSizeMb'] as num? ?? defaultPlaybackBufferSizeMb)
            .toInt()
            .clamp(4, 256);
    final cacheDurationSecs =
        (value['cacheDurationSecs'] as num? ?? defaultPlaybackCacheDurationSecs)
            .toInt()
            .clamp(4, 300);
    final backgroundAudio = value['backgroundAudio'] as bool? ?? false;
    final episodeTransition = value['episodeTransition'] as bool? ?? true;
    final quietEpisodeAdvance = value['quietEpisodeAdvance'] as bool? ?? true;
    final verticalEpisodeSwipe = value['verticalEpisodeSwipe'] as bool? ?? true;
    final dualPlayerSwitch = value['dualPlayerSwitch'] as bool? ?? true;
    final feedPlayerModeStr = value['feedPlayerMode'] as String?;
    final feedPlayerMode = FeedPlayerMode.values.firstWhere(
      (e) => e.name == feedPlayerModeStr,
      orElse: () => FeedPlayerMode.single,
    );
    if (!playbackSpeeds.contains(speed) || quality < 0 || quality > 4320) {
      throw const FormatException('播放偏好无效');
    }
    return PlaybackPreferences(
      speed: speed,
      quality: quality,
      autoAdvance: autoAdvance,
      pictureInPicture: pictureInPicture,
      danmaku: danmaku,
      danmakuStyle: danmakuStyle,
      preload: preload,
      enhancement: VideoEnhancementPreferences.fromJson(value['enhancement']),
      decoderMode: decoderMode,
      volume: volume,
      fillStyle: fillStyle,
      videoScaleMode: videoScaleMode,
      bufferSizeMb: bufferSizeMb,
      cacheDurationSecs: cacheDurationSecs,
      backgroundAudio: backgroundAudio,
      episodeTransition: episodeTransition,
      quietEpisodeAdvance: quietEpisodeAdvance,
      verticalEpisodeSwipe: verticalEpisodeSwipe,
      dualPlayerSwitch: dualPlayerSwitch,
      feedPlayerMode: feedPlayerMode,
    );
  }
}
