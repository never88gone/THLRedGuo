import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_settings.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';
import 'package:THLRedLook/views/player/player_episode_grid.dart';

enum PlayerMenuSection { episodes, speed, quality, settings }

class PlayerMenu extends StatefulWidget {
  const PlayerMenu({
    super.key,
    required this.section,
    required this.episodes,
    required this.currentIndex,
    required this.preferences,
    required this.qualities,
    required this.actualQuality,
    required this.local,
    required this.favorite,
    required this.mobile,
    required this.onEpisode,
    required this.onPreferences,
    required this.onFavorite,
    this.showDanmaku = false,
    this.danmakuStatus = '',
    this.onDanmakuSettings,
    this.onRetryDanmaku,
    this.preloadStatus = '',
    this.enhancement,
    this.onCompareEnhancement,
    this.accountActions,
  });

  final Widget? accountActions;
  final PlayerMenuSection section;
  final List<Episode> episodes;
  final int currentIndex;
  final PlaybackPreferences preferences;
  final List<int> qualities;
  final int actualQuality;
  final bool local;
  final bool favorite;
  final bool mobile;
  final bool showDanmaku;
  final String danmakuStatus;
  final VoidCallback? onDanmakuSettings;
  final VoidCallback? onRetryDanmaku;
  final String preloadStatus;
  final VideoEnhancementController? enhancement;
  final VoidCallback? onCompareEnhancement;
  final ValueChanged<int> onEpisode;
  final Future<void> Function(PlaybackPreferences) onPreferences;
  final Future<void> Function() onFavorite;

  @override
  State<PlayerMenu> createState() => _PlayerMenuState();
}

class _PlayerMenuState extends State<PlayerMenu> {
  bool _busy = false;
  String? _error;
  late PlaybackPreferences _preferences;

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences;
  }

  @override
  void didUpdateWidget(covariant PlayerMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preferences != widget.preferences) {
      _preferences = widget.preferences;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _error = '未能保存设置，请检查存储空间后重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final colors = Theme.of(context).colorScheme;
    final title = switch (widget.section) {
      PlayerMenuSection.episodes => '选集 · 共 ${widget.episodes.length} 集',
      PlayerMenuSection.speed => '播放倍速',
      PlayerMenuSection.quality => '清晰度',
      PlayerMenuSection.settings => '播放设置',
    };
    return Dialog(
      key: const ValueKey('player-menu'),
      alignment: landscape ? Alignment.centerRight : Alignment.bottomCenter,
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: colors.surface,
      child: SizedBox(
        width: landscape ? math.min(440, size.width * .6) : 600,
        height: landscape ? size.height : size.height * .72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭菜单',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.error),
                ),
              ),
            Expanded(
              child: widget.section == PlayerMenuSection.episodes
                  ? PlayerEpisodeGrid(
                      episodes: widget.episodes,
                      currentIndex: widget.currentIndex,
                      keyPrefix: 'menu-episode',
                      onSelected: widget.onEpisode,
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                      child: _settings(),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settings() {
    final preferences = _preferences;
    final all = widget.section == PlayerMenuSection.settings;
    final colors = Theme.of(context).colorScheme;
    final helperStyle = TextStyle(
      fontSize: 13,
      color: colors.onSurfaceVariant,
      height: 1.5,
    );
    final available = widget.qualities.isNotEmpty
        ? widget.qualities
        : const [1080, 720, 360];
    final qualities = {
      0,
      1080,
      720,
      360,
      ...available.where((quality) => quality > 0),
    }.toList();
    qualities.sort((a, b) {
      if (a == 0) return -1;
      if (b == 0) return 1;
      return b.compareTo(a);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (all || widget.section == PlayerMenuSection.speed) ...[
          const Text('倍速'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final speed in playbackSpeeds)
                ChoiceChip(
                  key: ValueKey('menu-speed-$speed'),
                  label: Text('${speed}x'),
                  selected: speed == preferences.speed,
                  onSelected: _busy
                      ? null
                      : (_) {
                          setState(() {
                            _preferences = _preferences.copyWith(speed: speed);
                          });
                          _run(() => widget.onPreferences(_preferences));
                        },
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        if (all || widget.section == PlayerMenuSection.quality) ...[
          const Text('清晰度'),
          const SizedBox(height: 8),
          Text(
            widget.local
                ? '本集正在播放本地原画，画质偏好用于后续在线播放。'
                : widget.actualQuality > 0
                ? '当前播放 ${widget.actualQuality >= 1080 ? "1080P 超清" : (widget.actualQuality >= 720 ? "720P 高清" : "360P 标清")}（端侧超分锐化生效中）'
                : '智能优选当前最高可用画质',
            style: helperStyle,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final quality in qualities)
                ChoiceChip(
                  key: ValueKey('menu-quality-$quality'),
                  label: Text(quality == 0 ? '自动（优先高清）' : '${quality}P'),
                  selected: quality == preferences.quality,
                  onSelected: _busy
                      ? null
                      : (_) {
                          setState(() {
                            _preferences = _preferences.copyWith(
                              quality: quality,
                            );
                          });
                          _run(() => widget.onPreferences(_preferences));
                        },
                ),
            ],
          ),
          if (!qualities.contains(preferences.quality))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '已保存 ${preferences.quality}P 偏好，本集暂无此画质。',
                style: helperStyle,
              ),
            ),
          const SizedBox(height: 20),
        ],
        if ((all || widget.section == PlayerMenuSection.quality) &&
            widget.enhancement != null)
          VideoEnhancementSettings(
            controller: widget.enhancement!,
            busy: _busy,
            onChanged: (enhancement) {
              setState(() {
                _preferences = _preferences.copyWith(enhancement: enhancement);
              });
              _run(() => widget.onPreferences(_preferences));
            },
            onCompare: widget.onCompareEnhancement ?? () {},
          ),
        if (all && widget.showDanmaku) ...[
          SwitchListTile.adaptive(
            key: const ValueKey('player-danmaku-enabled'),
            contentPadding: EdgeInsets.zero,
            title: const Text('弹幕'),
            subtitle: Text(widget.danmakuStatus),
            value: preferences.danmaku,
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _preferences = _preferences.copyWith(danmaku: value);
                    });
                    _run(() => widget.onPreferences(_preferences));
                  },
          ),
          if (preferences.danmaku) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '弹幕不透明度',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  '${(preferences.danmakuStyle.opacity * 100).toInt()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final (op, label) in [
                  (0.4, '40%'),
                  (0.6, '60%'),
                  (0.8, '80%'),
                  (1.0, '100%'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        key: ValueKey('menu-danmaku-opacity-$op'),
                        label: Center(
                          child: Text(
                            label,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        selected:
                            (preferences.danmakuStyle.opacity - op).abs() <
                            0.05,
                        onSelected: _busy
                            ? null
                            : (_) {
                                setState(() {
                                  _preferences = _preferences.copyWith(
                                    danmakuStyle: preferences.danmakuStyle
                                        .copyWith(opacity: op),
                                  );
                                });
                                _run(() => widget.onPreferences(_preferences));
                              },
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.onDanmakuSettings != null)
                TextButton.icon(
                  key: const ValueKey('player-danmaku-settings'),
                  onPressed: _busy ? null : widget.onDanmakuSettings,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('弹幕样式设置'),
                ),
              if (widget.onRetryDanmaku != null)
                TextButton.icon(
                  key: const ValueKey('player-danmaku-retry'),
                  onPressed: _busy ? null : widget.onRetryDanmaku,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('重试弹幕'),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (all) ...[
          const Text('画面显示方式'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in PlayerVideoScaleMode.values)
                ChoiceChip(
                  key: ValueKey('menu-video-scale-${mode.name}'),
                  label: Text(mode.label),
                  selected: preferences.videoScaleMode == mode,
                  onSelected: _busy
                      ? null
                      : (_) {
                          setState(() {
                            _preferences = _preferences.copyWith(
                              videoScaleMode: mode,
                            );
                          });
                          _run(() => widget.onPreferences(_preferences));
                        },
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 16),
            child: Text(
              preferences.videoScaleMode.description,
              style: helperStyle,
            ),
          ),
          ListTile(
            key: const ValueKey('player-decoder-mode'),
            contentPadding: EdgeInsets.zero,
            title: const Text('解码模式'),
            subtitle: Text(
              preferences.decoderMode == PlaybackDecoderMode.hardware
                  ? '⚡ 优先使用设备硬件解码'
                  : '🛡️ 兼容稳定模式（MediaKit 软解兼容引擎）',
            ),
            trailing: DropdownButton<PlaybackDecoderMode>(
              value: preferences.decoderMode,
              underline: const SizedBox.shrink(),
              items: PlaybackDecoderMode.values
                  .map(
                    (mode) =>
                        DropdownMenuItem(value: mode, child: Text(mode.label)),
                  )
                  .toList(),
              onChanged: _busy
                  ? null
                  : (mode) {
                      if (mode == null) return;
                      setState(() {
                        _preferences = _preferences.copyWith(decoderMode: mode);
                      });
                      _run(() => widget.onPreferences(_preferences));
                    },
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const ValueKey('player-preload-enabled'),
            contentPadding: EdgeInsets.zero,
            title: const Text('下一集预加载'),
            subtitle: Text(widget.local ? '本地播放不预取网络视频' : widget.preloadStatus),
            value: preferences.preload,
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _preferences = _preferences.copyWith(preload: value);
                    });
                    _run(() => widget.onPreferences(_preferences));
                  },
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const ValueKey('player-dual-player-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('双播放器无缝切集'),
            subtitle: const Text('提前用第二播放器预载下一集并滚动切换，性能不足设备可关闭'),
            value: preferences.dualPlayerSwitch,
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _preferences = _preferences.copyWith(
                        dualPlayerSwitch: value,
                      );
                    });
                    _run(() => widget.onPreferences(_preferences));
                  },
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const ValueKey('player-auto-advance'),
            contentPadding: EdgeInsets.zero,
            title: const Text('自动连播'),
            subtitle: const Text('关闭后，播放结束停在当前集'),
            value: preferences.autoAdvance,
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _preferences = _preferences.copyWith(autoAdvance: value);
                    });
                    _run(() => widget.onPreferences(_preferences));
                  },
          ),
          if (widget.mobile) ...[
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              key: const ValueKey('player-vertical-episode-swipe'),
              contentPadding: EdgeInsets.zero,
              title: const Text('上下滑动切换上下集'),
              subtitle: const Text('关闭后可防止拉通知栏等操作误触切集'),
              value: preferences.verticalEpisodeSwipe,
              onChanged: _busy
                  ? null
                  : (value) {
                      setState(() {
                        _preferences = _preferences.copyWith(
                          verticalEpisodeSwipe: value,
                        );
                      });
                      _run(() => widget.onPreferences(_preferences));
                    },
            ),
          ],
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const ValueKey('player-background-audio-enabled'),
            contentPadding: EdgeInsets.zero,
            title: const Text('后台收听（听剧模式）'),
            subtitle: const Text('退至后台或锁屏时保持声音连续播放，接管锁屏控制'),
            value: preferences.backgroundAudio,
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _preferences = _preferences.copyWith(
                        backgroundAudio: value,
                      );
                    });
                    _run(() => widget.onPreferences(_preferences));
                  },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('player-favorite'),
            onPressed: _busy ? null : () => _run(widget.onFavorite),
            icon: Icon(
              widget.favorite
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
            ),
            label: Text(widget.favorite ? '取消追剧' : '加入追剧'),
          ),
          if (widget.accountActions != null) widget.accountActions!,
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('player-diary-btn'),
            onPressed: () => DiaryService.showDiaryDialog(context),
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('查看播放调试日记'),
          ),
          const SizedBox(height: 20),
          Text(
            widget.mobile
                ? '${preferences.verticalEpisodeSwipe ? '上下滑切集；' : ''}长按画面临时 3 倍速，松开恢复。轻点显示控制；双击播放或暂停。'
                : '空格：播放 / 暂停\n左右键：后退 / 快进 5 秒\n长按右键或画面：临时 3 倍速\n上下键：音量 ±5%，M：静音\nF、F11、Ctrl+F：全屏\nEsc：先关闭菜单，再退出全屏',
            style: helperStyle.copyWith(height: 1.6),
          ),
        ],
      ],
    );
  }
}
