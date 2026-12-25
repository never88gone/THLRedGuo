import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/views/download/download_picker.dart';
import 'package:THLRedLook/core/series/hongguo_series.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/views/player/player_episode_grid.dart';
import 'package:THLRedLook/views/player/player_synopsis_view.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

/// 移动端半屏沉浸模式下的底部信息与交互面板（选集、简介、下载）
class PlayerMobilePanelView extends StatefulWidget {
  const PlayerMobilePanelView({
    super.key,
    required this.detail,
    required this.currentIndex,
    required this.store,
    required this.repository,
    required this.onSelectEpisode,
    this.onSubmitDownload,
    this.seriesEntries = const [],
    this.onSeasonSelected,
  });

  final DramaDetail detail;
  final int currentIndex;
  final LocalStore store;
  final AppRepository repository;
  final ValueChanged<int> onSelectEpisode;
  final Future<void> Function(DownloadSelection selection)? onSubmitDownload;
  final List<HongguoSeriesEntry> seriesEntries;
  final ValueChanged<Drama>? onSeasonSelected;

  @override
  State<PlayerMobilePanelView> createState() => _PlayerMobilePanelViewState();
}

class _PlayerMobilePanelViewState extends State<PlayerMobilePanelView> {
  int _currentTab = 0;

  Widget _tabButton(int index, String label) {
    final selected = _currentTab == index;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Expanded(
      child: TvFocusHighlight(
        borderRadius: 12,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _currentTab = index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? (theme.brightness == Brightness.dark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight)
                      : colorScheme.onSurfaceVariant,
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: selected ? 22 : 0,
                height: 3,
                decoration: BoxDecoration(
                  color: selected ? AppColors.hongguoRed : AppColors.transparent,
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _synopsisTab() => PlayerSynopsisView(
    detail: widget.detail,
    currentIndex: widget.currentIndex,
    store: widget.store,
    repository: widget.repository,
  );

  Widget _downloadTab() {
    final colors = Theme.of(context).colorScheme;
    if (!widget.repository.supportsDownloads || !widget.store.canDownload) {
      return ColoredBox(
        color: colors.surface,
        child: const Center(child: Text('当前环境或权限暂未开放本地下载')),
      );
    }
    return DownloadPicker(
      detail: widget.detail,
      preferences: widget.store.downloadPreferences,
      repository: widget.repository,
      embedded: true,
      onSubmit: widget.onSubmitDownload,
    );
  }

  Widget _buildSeriesBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentId = widget.detail.drama.id;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.glassElevatedDarkTop : AppColors.glassElevatedLightTop,
        borderRadius: BorderRadius.circular(10),
      ),
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.layers_rounded,
                size: 14,
                color: AppColors.hongguoRed,
              ),
              const SizedBox(width: 4),
              Text(
                '系列多季',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.accentTrack35,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '共 ${widget.seriesEntries.length} 季',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.hongguoRed,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '点击快速切季',
                style: TextStyle(
                  fontSize: 10.5,
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.textTertiaryLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in widget.seriesEntries) ...[
                  Builder(
                    builder: (_) {
                      final isCurrent = entry.drama.id == currentId;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: TvFocusHighlight(
                          borderRadius: 8,
                          highContrast: isCurrent,
                          child: InkWell(
                            key: ValueKey('player-season-${entry.drama.id}'),
                          onTap: isCurrent || !entry.playable
                              ? null
                              : () =>
                                    widget.onSeasonSelected?.call(entry.drama),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? AppColors.hongguoRed
                                  : (isDark
                                        ? AppColors.darkSurfaceHighest
                                        : AppColors.lightSurface),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isCurrent
                                    ? AppColors.hongguoRed
                                    : (isDark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isCurrent) ...[
                                  const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 13,
                                    color: AppColors.white,
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Text(
                                  entry.label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: isCurrent
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isCurrent
                                        ? AppColors.white
                                        : (isDark
                                              ? AppColors.textPrimaryDark
                                              : AppColors.textPrimaryLight),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: SizedBox(
                height: 42,
                child: Row(
                  children: [
                    _tabButton(0, '选集'),
                    _tabButton(1, '简介'),
                    _tabButton(2, '下载'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: _currentTab == 0
                      ? ColoredBox(
                          color: colors.surface,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.seriesEntries.isNotEmpty)
                                _buildSeriesBar(),
                              Expanded(
                                child: PlayerEpisodeGrid(
                                  episodes: widget.detail.episodes,
                                  currentIndex: widget.currentIndex,
                                  compact: true,
                                  title: '剧集',
                                  onSelected: widget.onSelectEpisode,
                                ),
                              ),
                            ],
                          ),
                        )
                      : _currentTab == 1
                      ? _synopsisTab()
                      : _downloadTab(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
