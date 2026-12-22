import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/download/download_preferences.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/views/account/hongguo_social_dialog.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/download/download_picker.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

/// 剧集简介、追剧与点赞复用内容区
class PlayerSynopsisView extends StatelessWidget {
  const PlayerSynopsisView({
    super.key,
    required this.detail,
    required this.currentIndex,
    required this.store,
    required this.repository,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(12),
  });

  final DramaDetail detail;
  final int currentIndex;
  final LocalStore store;
  final AppRepository repository;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final drama = detail.drama;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      SourceSite.byId(drama.source).name,
      if (drama.episodes > 0) '共 ${drama.episodes} 集',
      if (drama.releaseStatus.isNotEmpty && drama.releaseStatus != 'unknown')
        drama.releaseLabel,
      if (drama.category.isNotEmpty) drama.displayCategory,
    ];
    final body = drama.description.trim().isEmpty ? '暂无简介' : drama.description;
    final currentEpisode = detail.episodes.isEmpty
        ? 1
        : detail.episodes[currentIndex.clamp(0, detail.episodes.length - 1)]
              .number;

    return ColoredBox(
      color: backgroundColor ?? colors.surface,
      child: ListView(
        padding: padding,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 82,
                height: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: DramaCover(drama: drama, repository: repository),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      drama.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        meta.join(' · '),
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (drama.onlineDate.isNotEmpty ||
                        drama.heat.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (drama.onlineDate.isNotEmpty)
                            '${drama.onlineDate} 上线',
                          if (drama.heat.isNotEmpty) '热度 ${drama.heat}',
                        ].join(' · '),
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _PlayerFollowButton(drama: drama, store: store),
              HongguoSocialButton(
                drama: drama,
                repository: repository,
                store: store,
                episode: currentEpisode,
                likeOnly: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            body,
            style: TextStyle(
              height: 1.5,
              fontSize: 13,
              color: colors.onSurface.withValues(alpha: 0.90),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerFollowButton extends StatelessWidget {
  const _PlayerFollowButton({required this.drama, required this.store});

  final Drama drama;
  final LocalStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final state = store.following(drama.id);
        final colors = Theme.of(context).colorScheme;
        final isFollowed = state != null;
        final statusColor = isFollowed
            ? (state.status == FollowStatus.watched
                  ? AppColors.success
                  : (state.status == FollowStatus.planned
                        ? AppColors.hongguoAmber
                        : AppColors.hongguoRed))
            : colors.onSurface;

        return Material(
          color: AppColors.transparent,
          child: Tooltip(
            message: isFollowed ? '取消追剧' : '加入追剧',
            child: TvFocusHighlight(
              borderRadius: 16,
              highContrast: isFollowed,
              child: InkWell(
                key: const ValueKey('player-follow-status'),
                onTap: () => saveUserChange(
                  context,
                  () => store.setFavorite(drama, !isFollowed),
                ),
                borderRadius: BorderRadius.circular(16),
                child: Ink(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: isFollowed
                        ? statusColor.withValues(alpha: 0.14)
                        : colors.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isFollowed
                          ? statusColor.withValues(alpha: 0.45)
                          : colors.outlineVariant.withValues(alpha: 0.3),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isFollowed
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_add_outlined,
                        size: 16,
                        color: isFollowed ? statusColor : colors.onSurface,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isFollowed
                            ? ((state.status != FollowStatus.planned)
                                  ? state.label
                                  : '已追剧')
                            : '追剧',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isFollowed
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: isFollowed ? statusColor : colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

ThemeData _darkSheetTheme(BuildContext context) {
  final parent = Theme.of(context);
  if (parent.brightness == Brightness.dark) return parent;
  final bodyStyle = parent.textTheme.bodyMedium;
  final family = bodyStyle?.fontFamily;
  final fallback = bodyStyle?.fontFamilyFallback;
  if (family == null && fallback == null) return AppTheme.dark;
  return AppTheme.dark.copyWith(
    textTheme: AppTheme.dark.textTheme.apply(
      fontFamily: family,
      fontFamilyFallback: fallback,
    ),
  );
}

/// 沉浸播放模式下的剧集简介浮层抽屉
class PlayerSynopsisSheetView extends StatelessWidget {
  const PlayerSynopsisSheetView({
    super.key,
    required this.detail,
    required this.currentIndex,
    required this.store,
    required this.repository,
  });

  final DramaDetail detail;
  final int currentIndex;
  final LocalStore store;
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isLandscape = mediaQuery.orientation == Orientation.landscape ||
        mediaQuery.size.width > mediaQuery.size.height;
    final sheetHeight = isLandscape
        ? mediaQuery.size.height * 0.86
        : mediaQuery.size.height * 0.60;

    return Theme(
      data: _darkSheetTheme(context),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: sheetHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Center(
                child: Container(
                  width: 38,
                  height: 3.5,
                  decoration: BoxDecoration(
                    color: AppColors.whiteWithAlpha(0.18),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Row(
                  children: [
                    const Text(
                      '剧集简介',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimaryDark,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondaryDark,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PlayerSynopsisView(
                  detail: detail,
                  currentIndex: currentIndex,
                  store: store,
                  repository: repository,
                  backgroundColor: AppColors.darkSurface,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 沉浸播放模式下的缓存下载选集浮层抽屉
class PlayerDownloadSheetView extends StatelessWidget {
  const PlayerDownloadSheetView({
    super.key,
    required this.detail,
    required this.preferences,
    required this.repository,
    this.onSubmit,
  });

  final DramaDetail detail;
  final DownloadPreferences preferences;
  final AppRepository repository;
  final Future<void> Function(DownloadSelection selection)? onSubmit;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isLandscape = mediaQuery.orientation == Orientation.landscape ||
        mediaQuery.size.width > mediaQuery.size.height;
    final sheetHeight = isLandscape
        ? mediaQuery.size.height * 0.88
        : mediaQuery.size.height * 0.68;

    return Theme(
      data: _darkSheetTheme(context),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: sheetHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Center(
                child: Container(
                  width: 38,
                  height: 3.5,
                  decoration: BoxDecoration(
                    color: AppColors.whiteWithAlpha(0.18),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        detail.drama.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimaryDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondaryDark,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: DownloadPicker(
                  detail: detail,
                  preferences: preferences,
                  repository: repository,
                  embedded: true,
                  onSubmit: (selection) async {
                    await onSubmit?.call(selection);
                    if (context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
