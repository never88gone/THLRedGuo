import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:THLRedLook/core/feed/video_feed_controller.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/sources/source_reset_coordinator.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/pages/detail/detail_page.dart';
import 'package:THLRedLook/pages/player/player_page.dart';
import 'package:THLRedLook/utils/navigation/app_route_observer.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/feed/feed_player_overlay.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';
import 'package:THLRedLook/views/sources/source_reset_guide_action.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

class VideoFeedScreen extends StatefulWidget {
  const VideoFeedScreen({
    super.key,
    required this.controller,
    required this.active,
    this.playerFactory,
    this.videoBuilder,
  });
  final VideoFeedController controller;
  final bool active;
  @visibleForTesting
  final Player Function()? playerFactory;
  @visibleForTesting
  final Widget Function(Widget controls)? videoBuilder;

  @override
  State<VideoFeedScreen> createState() => _VideoFeedScreenState();
}

class _VideoFeedScreenState extends State<VideoFeedScreen>
    with RouteAware, WidgetsBindingObserver {
  final _pages = PageController(keepPage: false);
  PageRoute<dynamic>? _route;
  bool _covered = false;
  bool _opening = false;
  bool _foreground = true;
  bool _chromeVisible = true;
  VideoFeedController get feed => widget.controller;

  void _syncActive() =>
      feed.setActive(widget.active && !_covered && !_opening && _foreground);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _syncActive();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _syncActive();
  }

  @override
  void didUpdateWidget(covariant VideoFeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActive();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      appRouteObserver.unsubscribe(this);
      _route = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    _covered = true;
    _syncActive();
  }

  @override
  void didPopNext() {
    _covered = false;
    if (!_chromeVisible && mounted) {
      setState(() => _chromeVisible = true);
    }
    _syncActive();
  }

  Future<void> _openDetail() async {
    final drama = feed.detail?.drama ?? feed.current?.drama;
    if (_opening || drama == null) return;
    _opening = true;
    _syncActive();
    await feed.playback.idle;
    if (!mounted) return;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DetailScreen(
            drama: drama,
            repository: feed.repository,
            store: feed.store,
          ),
        ),
      );
    } finally {
      if (mounted) {
        _opening = false;
        _syncActive();
      }
    }
  }

  Future<void> _openPlayerFullscreen(int episodeIndex, double position) async {
    final dramaDetail = feed.detail;
    if (_opening || dramaDetail == null) return;
    _opening = true;
    _syncActive();
    await feed.playback.idle;
    if (!mounted) return;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            detail: dramaDetail,
            initialIndex: episodeIndex.clamp(
              0,
              dramaDetail.episodes.length - 1,
            ),
            initialPosition: position,
            repository: feed.repository,
            store: feed.store,
            initialFullscreen: true,
            playerFactory: widget.playerFactory,
            videoBuilder: widget.videoBuilder,
          ),
        ),
      );
    } finally {
      if (mounted) {
        _opening = false;
        _syncActive();
      }
    }
  }

  Future<void> _move(int direction) async {
    var target = feed.index + direction;
    if (target >= feed.items.length) {
      if (feed.hasMore) {
        await feed.loadMore();
      } else {
        await feed.nextBatch();
      }
    }
    if (!mounted ||
        !_pages.hasClients ||
        target < 0 ||
        target >= feed.items.length) {
      return;
    }
    await _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  void _refresh() {
    if (_pages.hasClients) _pages.jumpToPage(0);
    unawaited(feed.refresh());
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    feed.setActive(false);
    _pages.dispose();
    super.dispose();
  }

  Widget _page(int index, {required bool tripleMode}) {
    final current = index == feed.index;
    final inWindow = tripleMode && (index - feed.index).abs() <= 1;
    final detail = current
        ? feed.detail
        : inWindow
        ? feed.detailFor(feed.items[index].drama.id)
        : null;
    final shouldMountPlayer =
        feed.active &&
        detail != null &&
        ((current && !feed.loadingDetail) || inWindow);
    if (shouldMountPlayer) {
      final watched = feed.store.watched(detail.drama.id);
      final initial = watched == null
          ? (feed.items[index].episode - 1).clamp(0, detail.episodes.length - 1)
          : resumeEpisodeIndex(detail.episodes, watched);
      return PlayerScreen(
        key: ValueKey('feed-player-${detail.drama.id}'),
        detail: detail,
        initialIndex: initial,
        initialPosition:
            watched?.position.toDouble() ?? feed.items[index].position,
        repository: feed.repository,
        store: feed.store,
        feed: true,
        feedActive: current && feed.active,
        playbackQueue: tripleMode ? null : feed.playback,
        playerFactory: widget.playerFactory,
        videoBuilder: widget.videoBuilder,
        onOpenDetail: () => unawaited(_openDetail()),
        onOpenFeedFullscreen: (epIndex, pos) =>
            unawaited(_openPlayerFullscreen(epIndex, pos)),
        onSeasonChanged: feed.switchSeason,
      );
    }
    return ColoredBox(
      color: AppColors.black,
      child: Center(
        child: !current || !feed.active
            ? Text(
                feed.items[index].drama.title,
                style: const TextStyle(color: AppColors.white54),
              )
            : feed.detailError != null
            ? StatusPanel(
                title: '这部暂时无法播放',
                message: feed.detailError!,
                onRetry: () => unawaited(feed.prepare()),
                secondaryAction:
                    SourceResetCoordinator.shouldOfferReset(
                      errorCode: feed.detailErrorCode,
                      errorMessage: feed.detailError,
                      dramaSource: feed.items[index].drama.source,
                      dramaId: feed.items[index].drama.id,
                      supportsSourceManagement:
                          feed.repository.supportsSourceManagement,
                    )
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SourceResetHintBanner(),
                          SourceResetButton(
                            repository: feed.repository,
                            store: feed.store,
                            compact: true,
                          ),
                        ],
                      )
                    : null,
              )
            : const CircularProgressIndicator(color: AppColors.white),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([feed, feed.store]),
    builder: (context, _) {
      final tripleMode =
          feed.store.playbackPreferences.feedPlayerMode ==
          FeedPlayerMode.triple;
      return Theme(
        data: AppTheme.dark,
        child: ColoredBox(
          key: const ValueKey('video-feed'),
          color: AppColors.black,
          child: !feed.allowed
              ? const StatusPanel(title: '当前用户未开放精选短剧', message: '可在设置中调整站源权限。')
              : feed.items.isEmpty
              ? feed.loading
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: AppColors.white70),
                            SizedBox(height: 16),
                            Text(
                              '正在加载精彩短剧视频...',
                              style: TextStyle(
                                color: AppColors.white70,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      )
                    : StatusPanel(
                        title: feed.error == null ? '暂无推荐' : '推荐暂时无法加载',
                        message: feed.error ?? '刷新后获取新的推荐',
                        onRetry: _refresh,
                        secondaryAction:
                            feed.error != null &&
                                SourceResetCoordinator.shouldOfferReset(
                                  errorCode: feed.errorCode,
                                  errorMessage: feed.error,
                                  dramaSource: feed.sourceId,
                                  supportsSourceManagement:
                                      feed.repository.supportsSourceManagement,
                                )
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SourceResetHintBanner(),
                                  SourceResetButton(
                                    repository: feed.repository,
                                    store: feed.store,
                                    compact: true,
                                  ),
                                ],
                              )
                            : null,
                      )
              : CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                        unawaited(_move(1)),
                    const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                        unawaited(_move(-1)),
                  },
                  child: NotificationListener<FeedChromeVisibilityNotification>(
                    onNotification: (notification) {
                      if (_chromeVisible != notification.visible && mounted) {
                        setState(() => _chromeVisible = notification.visible);
                      }
                      return true;
                    },
                    child: Stack(
                      children: [
                        PageView.builder(
                          key: const ValueKey('feed-pager'),
                          controller: _pages,
                          scrollDirection: Axis.vertical,
                          allowImplicitScrolling: tripleMode,
                          itemCount: feed.items.length,
                          onPageChanged: (index) {
                            if (!_chromeVisible && mounted) {
                              setState(() => _chromeVisible = true);
                            }
                            feed.select(index);
                          },
                          itemBuilder: (context, index) =>
                              _page(index, tripleMode: tripleMode),
                        ),
                        SafeArea(
                          bottom: false,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final isLandscapeWide =
                                  constraints.maxWidth >= 680 &&
                                  constraints.maxWidth >
                                      MediaQuery.sizeOf(context).height;
                              final isDesktop =
                                  defaultTargetPlatform ==
                                      TargetPlatform.macOS ||
                                  defaultTargetPlatform ==
                                      TargetPlatform.windows ||
                                  defaultTargetPlatform == TargetPlatform.linux;
                              final isTv =
                                  feed.store.displayMode == 'television' ||
                                  (!isDesktop &&
                                      AppLayout.isTelevision(context));
                              final hintText = isTv
                                  ? 'PageUp/Down 换剧'
                                  : isDesktop
                                  ? '拖拽或 PageUp/Down 换剧'
                                  : '上滑换剧';
                              final headerLabel = feed.sourceName.isNotEmpty
                                  ? '${feed.sourceName} · $hintText'
                                  : hintText;
                              Widget headerButton({
                                required Key key,
                                required String tooltip,
                                required VoidCallback? onPressed,
                                required IconData icon,
                              }) {
                                final btn = IconButton(
                                  key: key,
                                  tooltip: tooltip,
                                  onPressed: onPressed,
                                  color: AppColors.white,
                                  icon: Icon(icon),
                                );
                                if (!isLandscapeWide) return btn;
                                return TvFocusHighlight(
                                  shape: BoxShape.circle,
                                  borderWidth: 2.2,
                                  highContrast: true,
                                  ensureVisible: false,
                                  child: btn,
                                );
                              }

                              final navActions = [
                                headerButton(
                                  key: const ValueKey('feed-refresh'),
                                  tooltip: '刷新推荐',
                                  onPressed: feed.loading ? null : _refresh,
                                  icon: Icons.refresh,
                                ),
                                headerButton(
                                  key: const ValueKey('feed-previous'),
                                  tooltip: '上一部',
                                  onPressed: feed.index > 0
                                      ? () => unawaited(_move(-1))
                                      : null,
                                  icon: Icons.keyboard_arrow_up,
                                ),
                                headerButton(
                                  key: const ValueKey('feed-next'),
                                  tooltip: '下一部',
                                  onPressed: () => unawaited(_move(1)),
                                  icon: Icons.keyboard_arrow_down,
                                ),
                              ];

                              final topRightInset =
                                  WindowsWindowTitleBar.topRightInsetOf(
                                    context,
                                  );

                              return AnimatedOpacity(
                                opacity: _chromeVisible ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: ExcludeFocus(
                                  excluding: !_chromeVisible,
                                  child: IgnorePointer(
                                    ignoring: !_chromeVisible,
                                    child: Padding(
                                      padding: isLandscapeWide
                                          ? EdgeInsets.fromLTRB(
                                              28,
                                              14,
                                              28 + topRightInset,
                                              0,
                                            )
                                          : EdgeInsets.fromLTRB(
                                              16,
                                              4,
                                              8 + topRightInset,
                                              0,
                                            ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                '推荐',
                                                style: TextStyle(
                                                  color: AppColors.white,
                                                  fontSize: isLandscapeWide
                                                      ? 23
                                                      : 21,
                                                  fontWeight: FontWeight.bold,
                                                  shadows: const [
                                                    Shadow(
                                                      color: AppColors.black,
                                                      blurRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              if (isLandscapeWide)
                                                Expanded(
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    heightFactor: 1.0,
                                                    child: DecoratedBox(
                                                      decoration: BoxDecoration(
                                                        color:
                                                            AppColors.blackWithAlpha(
                                                              0.38,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              999,
                                                            ),
                                                        border: Border.all(
                                                          color:
                                                              AppColors.white12,
                                                          width: 0.7,
                                                        ),
                                                      ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 10,
                                                              vertical: 4,
                                                            ),
                                                        child: Text(
                                                          headerLabel,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                                color: AppColors
                                                                    .white80,
                                                                fontSize: 12,
                                                              ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                )
                                              else
                                                Expanded(
                                                  child: Text(
                                                    headerLabel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: AppColors.white70,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              if (isLandscapeWide) ...[
                                                const SizedBox(width: 16),
                                                DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    color:
                                                        AppColors.blackWithAlpha(
                                                          0.45,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                    border: Border.all(
                                                      color: AppColors.white12,
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                          vertical: 2,
                                                        ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: navActions,
                                                    ),
                                                  ),
                                                ),
                                              ] else
                                                ...navActions,
                                            ],
                                          ),
                                          if (feed.loadingMore)
                                            const LinearProgressIndicator(
                                              minHeight: 2,
                                            ),
                                          if (feed.moreError != null)
                                            Material(
                                              color: AppColors.feedOverlayDark,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: Row(
                                                children: [
                                                  const SizedBox(width: 10),
                                                  const Expanded(
                                                    child: Text(
                                                      '更多推荐暂时加载失败',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                  TextButton(
                                                    key: const ValueKey(
                                                      'feed-retry-more',
                                                    ),
                                                    onPressed: () => unawaited(
                                                      feed.retryMore(),
                                                    ),
                                                    child: Text(
                                                      feed.restartRequired
                                                          ? '刷新'
                                                          : '重试',
                                                    ),
                                                  ),
                                                ],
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
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
