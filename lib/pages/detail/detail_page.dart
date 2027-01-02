import 'package:THLRedLook/core/sources/source_reset_coordinator.dart';
import 'package:THLRedLook/views/sources/source_reset_guide_action.dart';
import '../../views/account/hongguo_social_dialog.dart';
import '../../core/account/hongguo_account_session.dart';
import '../../core/account/hongguo_account_social.dart';
import '../account/login_page.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/views/download/download_picker.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/player/player_page.dart';
import 'package:THLRedLook/views/remote/remote_widgets.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/pages/sources/sources_page.dart';
import 'package:THLRedLook/views/browser/episode_browser.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/series/hongguo_series.dart';
import 'package:THLRedLook/utils/privacy/privacy_vault_controller.dart';
import 'package:THLRedLook/views/privacy/vault_password_setup_dialog.dart';
import 'package:THLRedLook/utils/theme/app_gradients.dart';
import 'package:THLRedLook/utils/theme/app_shadows.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

class DetailScreen extends StatefulWidget {
  const DetailScreen({
    super.key,
    required this.drama,
    required this.repository,
    required this.store,
    this.initialDetail,
    this.resumeOnOpen = false,
    this.downloadOnOpen = false,
    this.initialSeriesEntries,
    this.playerFactory,
    this.videoBuilder,
  });
  final Drama drama;
  final DramaDetail? initialDetail;
  final AppRepository repository;
  final LocalStore store;
  final bool resumeOnOpen;
  final bool downloadOnOpen;
  final List<HongguoSeriesEntry>? initialSeriesEntries;
  @visibleForTesting
  final Player Function()? playerFactory;
  @visibleForTesting
  final Widget Function(Widget controls)? videoBuilder;
  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  DramaDetail? _detail;
  String? _error;
  String _errorCode = '';
  String _lastPromptedResetKey = '';
  bool _loading = true;
  int _generation = 0;
  int _episodePage = 0;
  bool _expandedDescription = false;
  bool _episodesExpanded = false;
  final _episodeAnchor = GlobalKey();
  final _detailScroll = ScrollController();
  final _seriesScroll = ScrollController();
  final _currentSeasonKey = GlobalKey();
  bool _didEnsureCurrentSeasonVisible = false;
  bool _initialActionHandled = false;
  late final int _profileEpoch;
  late final PrivacyVaultController _vaultController = PrivacyVaultController(
    widget.store.preferences,
  );
  List<HongguoSeriesEntry>? _seriesEntries;
  bool _reserving = false;
  Future<void> _togglePrivacyVault(Drama drama) async {
    if (_vaultController.isInVault(drama.id)) {
      await _vaultController.removeFromVault(drama.id);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已将《${drama.title}》移出隐私短剧库')));
      }
      return;
    }
    if (!_vaultController.hasPassword) {
      final ok = await VaultPasswordSetupDialog.show(
        context,
        controller: _vaultController,
      );
      if (!ok || !mounted) return;
    }
    await _vaultController.addToVault(drama);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已将《${drama.title}》加入隐私短剧库')));
    }
  }

  Widget? get _sourceDiagnostics => widget.repository.supportsSourceManagement
      ? SourceDiagnosticsButton(
          repository: widget.repository,
          store: widget.store,
          drama: _detail?.drama ?? widget.drama,
        )
      : null;

  void _promptSourceResetIfNeeded(
    Drama drama, {
    required String errorCode,
    String? errorMessage,
  }) {
    if (!SourceResetCoordinator.shouldAutoDialog(
      errorCode: errorCode,
      errorMessage: errorMessage,
      dramaSource: drama.source,
      dramaId: drama.id,
      supportsSourceManagement: widget.repository.supportsSourceManagement,
    )) {
      return;
    }
    final promptKey =
        '${drama.id}:${errorCode.isNotEmpty ? errorCode : errorMessage ?? ''}';
    if (promptKey == _lastPromptedResetKey) {
      return;
    }
    _lastPromptedResetKey = promptKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _error == null) return;
      unawaited(
        showSourceResetPromptDialog(
          context,
          repository: widget.repository,
          store: widget.store,
          errorCode: errorCode,
        ),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _profileEpoch = widget.store.profileEpoch;
    widget.store.addListener(_onStoreChanged);
    _vaultController.addListener(_onStoreChanged);
    HongguoAccountSocial.shared.addListener(_onStoreChanged);
    _seriesEntries = widget.initialSeriesEntries;
    if (HongguoAccountSocial.shared.active) {
      unawaited(
        HongguoAccountSocial.shared
            .load(widget.drama)
            .catchError((Object _) {}),
      );
    }
    if (widget.initialDetail != null) {
      _detail = widget.initialDetail;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant DetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_onStoreChanged);
      widget.store.addListener(_onStoreChanged);
    }
  }

  @override
  void dispose() {
    _detailScroll.dispose();
    _seriesScroll.dispose();
    widget.store.removeListener(_onStoreChanged);
    _vaultController.removeListener(_onStoreChanged);
    _vaultController.dispose();
    HongguoAccountSocial.shared.removeListener(_onStoreChanged);
    _generation++;
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    var drama = _detail?.drama ?? widget.drama;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _errorCode = '';
    });
    try {
      drama = await resolveHongguoSeriesIdentity(
        drama: drama,
        repository: widget.repository,
        store: widget.store,
      );
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      final detail = await widget.repository.detail(drama);
      await widget.store.prepareAccountDrama(detail.drama);
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      final merged = widget.repository.catalogUpdates
          .current(drama)
          .merge(detail.drama);
      final finalEpisodes = detail.episodes.isNotEmpty
          ? detail.episodes
          : (merged.releaseStatus != 'upcoming' && merged.episodes > 0
                ? List.generate(
                    merged.episodes,
                    (index) => Episode({
                      'id': '${merged.cleanSourceId}_${index + 1}',
                      'title': '第 ${index + 1} 集',
                      'currentEpisode': index + 1,
                    }, index + 1),
                  )
                : <Episode>[]);
      setState(() {
        _detail = DramaDetail(merged, finalEpisodes, warning: detail.warning);
        _seriesEntries = hongguoSeriesEntries(merged, [
          ...?_seriesEntries?.map((entry) => entry.drama),
          ...widget.store.seriesDramasFor(merged),
        ], lockedEntries: _seriesEntries);
        _loading = false;
        _episodePage =
            resumeEpisodeIndex(
              finalEpisodes,
              widget.store.watched(merged.id),
            ) ~/
            episodePageSize;
      });
      widget.repository.catalogUpdates.publish(merged, retryCover: true);
      if (HongguoAccountSocial.shared.active && merged.source == 'hongguo') {
        unawaited(
          HongguoAccountSocial.shared.load(merged).catchError((Object _) {}),
        );
      }
      unawaited(_supplement(merged, generation));
      unawaited(_discoverSeasons(merged, generation));
      await saveUserChange(context, () => widget.store.refreshDrama(merged));
      if (mounted &&
          generation == _generation &&
          _profileEpoch == widget.store.profileEpoch &&
          !_initialActionHandled &&
          detail.episodes.isNotEmpty) {
        _initialActionHandled = true;
        if (widget.resumeOnOpen) {
          unawaited(
            _play(
              resumeEpisodeIndex(
                detail.episodes,
                widget.store.watched(merged.id),
              ),
              resume: true,
            ),
          );
        } else if (widget.downloadOnOpen && widget.store.canDownload) {
          unawaited(_download());
        }
      }
    } catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      final code = SourceResetCoordinator.extractErrorCode(error);
      final message = error.toString();
      setState(() {
        _error = message;
        _errorCode = code;
        _loading = false;
      });
      _promptSourceResetIfNeeded(drama, errorCode: code, errorMessage: message);
      widget.repository.catalogUpdates.publish(
        widget.repository.catalogUpdates.current(drama),
        retryCover: true,
      );
    }
  }

  Future<void> _supplement(Drama drama, int generation) async {
    try {
      final fresh = await widget.repository.supplementMetadata(drama);
      if (!mounted ||
          generation != _generation ||
          fresh == null ||
          _detail == null) {
        return;
      }
      final updated = _detail!.drama.merge(fresh);
      setState(() {
        _detail = DramaDetail(
          updated,
          _detail!.episodes,
          warning: _detail!.warning,
        );
      });
      widget.repository.catalogUpdates.publish(updated);
      await saveUserChange(context, () => widget.store.refreshDrama(updated));
    } catch (_) {}
  }

  Future<void> _discoverSeasons(Drama drama, int generation) async {
    try {
      final entries = await discoverSeriesSeasons(
        anchor: drama,
        repository: widget.repository,
        store: widget.store,
        existingEntries: _seriesEntries,
      );
      if (mounted && generation == _generation && entries.isNotEmpty) {
        setState(() {
          _seriesEntries = entries;
        });
      }
    } catch (_) {}
  }

  bool _isUpcoming(Drama drama, List<Episode> episodes) =>
      episodes.isEmpty &&
      (drama.releaseStatus == 'upcoming' || drama.onlineDate.isNotEmpty);

  Future<void> _toggleReserve(Drama drama) async {
    if (_reserving) return;
    if (!HongguoAccountSession.shared.loggedIn) {
      final goLogin = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('需要登录红果账号'),
          content: const Text('登录后即可预约新剧，并同步至「我的预约」列表。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('去登录'),
            ),
          ],
        ),
      );
      if (goLogin != true || !mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const HongguoLoginScreen()),
      );
      if (!mounted || !HongguoAccountSession.shared.loggedIn) return;
      try {
        await HongguoAccountSocial.shared.load(drama);
      } catch (_) {}
      if (!mounted) return;
      if (HongguoAccountSocial.shared.isSubscribed(drama)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('该剧已在您的预约列表中')));
        return;
      }
    }
    final nextSubscribed = !HongguoAccountSocial.shared.isSubscribed(drama);
    setState(() => _reserving = true);
    try {
      await HongguoAccountSocial.shared.subscribe(drama, nextSubscribed);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nextSubscribed ? '预约成功，可在个人中心「我的预约」查看' : '已取消预约'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${nextSubscribed ? '预约' : '取消预约'}失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _reserving = false);
    }
  }

  Future<void> _download() async {
    final detail = _detail;
    if (detail == null ||
        !widget.store.canDownload ||
        _profileEpoch != widget.store.profileEpoch) {
      return;
    }
    var existingNumbers = <int>{};
    if (widget.repository.supportsDownloads) {
      try {
        final jobs = await widget.repository.downloads();
        if (!mounted ||
            !widget.store.canDownload ||
            _profileEpoch != widget.store.profileEpoch) {
          return;
        }
        existingNumbers = {
          for (final job in jobs)
            if (job.drama.id == detail.drama.id && job.state != 'failed')
              job.episode.number,
        };
      } catch (_) {}
    }
    final selection = await Navigator.of(context).push<DownloadSelection>(
      MaterialPageRoute(
        builder: (_) => DownloadPicker(
          detail: detail,
          preferences: widget.store.downloadPreferences,
          existingNumbers: existingNumbers,
          repository: widget.repository,
        ),
      ),
    );
    if (selection == null ||
        !mounted ||
        !widget.store.canDownload ||
        _profileEpoch != widget.store.profileEpoch) {
      return;
    }
    try {
      final added = await widget.repository.enqueueDownloads(
        detail,
        selection.episodes,
        quality: selection.quality,
      );
      if (!mounted) return;
      showDownloadEnqueuedSnackBar(
        context,
        added: added,
        repository: widget.repository,
        store: widget.store,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString()),
            duration: const Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _play(int index, {bool resume = false}) async {
    final detail = _detail;
    if (detail == null ||
        index < 0 ||
        index >= detail.episodes.length ||
        _profileEpoch != widget.store.profileEpoch ||
        !widget.store.allowsSource(detail.drama.source)) {
      return;
    }
    try {
      await widget.store.prepareAccountDrama(detail.drama);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('账号进度获取失败，请重试')));
      }
      return;
    }
    if (!mounted) return;
    final saved = widget.store.watched(detail.drama.id);
    final position =
        resume &&
            saved?.episode == detail.episodes[index].number &&
            !saved!.finished
        ? saved.position
        : 0.0;
    if (!mounted || _profileEpoch != widget.store.profileEpoch) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          detail: detail,
          initialIndex: index,
          initialPosition: position,
          repository: widget.repository,
          store: widget.store,
          playerFactory: widget.playerFactory,
          videoBuilder: widget.videoBuilder,
          initialSeriesEntries: _seriesEntries,
          onSeasonChanged: _playerSeasonChanged,
        ),
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  void _playerSeasonChanged(DramaDetail detail) {
    if (!mounted || _profileEpoch != widget.store.profileEpoch) return;
    _generation++;
    setState(() {
      _detail = detail;
      _seriesEntries = hongguoSeriesEntries(detail.drama, [
        ...?_seriesEntries?.map((entry) => entry.drama),
        ...widget.store.seriesDramasFor(detail.drama),
      ], lockedEntries: _seriesEntries);
      _loading = false;
      _error = null;
      _expandedDescription = false;
      _episodePage =
          resumeEpisodeIndex(
            detail.episodes,
            widget.store.watched(detail.drama.id),
          ) ~/
          episodePageSize;
    });
  }

  Future<void> _openSeriesDrama(Drama drama) async {
    if (_profileEpoch != widget.store.profileEpoch ||
        drama.id == (_detail?.drama.id ?? widget.drama.id)) {
      return;
    }
    final anchor = _detail?.drama ?? widget.drama;
    if (widget.store.following(anchor.id)?.seriesSeasons[drama.id]?.read ==
        false) {
      await saveUserChange(
        context,
        () => widget.store.markSeriesSeasonRead(anchor.id, drama.id),
      );
      if (!mounted) return;
    }
    final safeDrama = drama.sourceId.isEmpty || drama.sourceId.contains(':')
        ? Drama(
            id: drama.id,
            source: drama.source,
            sourceId: drama.cleanSourceId,
            title: drama.title,
            description: drama.description,
            cover: drama.cover,
            episodes: drama.episodes,
            category: drama.category,
            heat: drama.heat,
            views: drama.views,
            onlineDate: drama.onlineDate,
            tags: drama.tags,
            releaseStatus: drama.releaseStatus,
          )
        : drama;
    // 原地无缝切换季：不触发路由跳转，直接在当前页面刷新短剧数据
    final generation = ++_generation;
    setState(() {
      _detail = DramaDetail(safeDrama, const <Episode>[]);
      _loading = true;
      _error = null;
      _errorCode = '';
      _expandedDescription = false;
    });

    try {
      final detail = await widget.repository.detail(safeDrama);
      await widget.store.prepareAccountDrama(detail.drama);
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      final merged = widget.repository.catalogUpdates
          .current(safeDrama)
          .merge(detail.drama);
      final finalEpisodes = detail.episodes.isNotEmpty
          ? detail.episodes
          : (merged.releaseStatus != 'upcoming' && merged.episodes > 0
                ? List.generate(
                    merged.episodes,
                    (index) => Episode({
                      'id': '${merged.cleanSourceId}_${index + 1}',
                      'title': '第 ${index + 1} 集',
                      'currentEpisode': index + 1,
                    }, index + 1),
                  )
                : <Episode>[]);

      setState(() {
        _detail = DramaDetail(merged, finalEpisodes, warning: detail.warning);
        _seriesEntries = hongguoSeriesEntries(merged, [
          ...?_seriesEntries?.map((entry) => entry.drama),
          ...widget.store.seriesDramasFor(merged),
        ], lockedEntries: _seriesEntries);
        _loading = false;
        _episodePage =
            resumeEpisodeIndex(
              finalEpisodes,
              widget.store.watched(merged.id),
            ) ~/
            episodePageSize;
      });
      widget.repository.catalogUpdates.publish(merged, retryCover: true);
      if (HongguoAccountSocial.shared.active && merged.source == 'hongguo') {
        unawaited(
          HongguoAccountSocial.shared.load(merged).catchError((Object _) {}),
        );
      }
      unawaited(_supplement(merged, generation));
      unawaited(_discoverSeasons(merged, generation));
      await saveUserChange(context, () => widget.store.refreshDrama(merged));
    } catch (error) {
      if (!mounted || generation != _generation) return;
      final code = SourceResetCoordinator.extractErrorCode(error);
      final message = error.toString();
      setState(() {
        _error = message;
        _errorCode = code;
        _loading = false;
      });
      _promptSourceResetIfNeeded(
        safeDrama,
        errorCode: code,
        errorMessage: message,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final drama = _detail?.drama ?? widget.drama;
    final watched = widget.store.watched(drama.id);
    final episodes = _detail?.episodes ?? <Episode>[];
    final resumeIndex = resumeEpisodeIndex(episodes, watched);
    final dramaSource = drama.source.isNotEmpty
        ? drama.source
        : (widget.drama.source.isNotEmpty
              ? widget.drama.source
              : (drama.id.contains(':')
                    ? drama.id.split(':').first
                    : widget.store.source));
    final television = AppLayout.isTelevision(context);
    final allowed =
        widget.store.profileEpoch == _profileEpoch &&
        (widget.store.allowsSource(dramaSource) ||
            widget.store.allowsSource(widget.store.source));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.goBack): () =>
            Navigator.of(context).maybePop(),
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: AppColors.transparent,
          surfaceTintColor: AppColors.transparent,
          elevation: 0,
          toolbarHeight: television ? 64 : null,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          foregroundColor: AppColors.white,
          iconTheme: const IconThemeData(color: AppColors.white),
          leading: Navigator.of(context).canPop()
              ? Center(
                  child: TvFocusHighlight(
                    shape: BoxShape.circle,
                    highContrast: true,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.black40,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.white20,
                          width: 0.8,
                        ),
                      ),
                      child: IconButton(
                        tooltip: '返回',
                        constraints: const BoxConstraints.tightFor(
                          width: 40,
                          height: 40,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: AppColors.white,
                          size: 18,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                )
              : null,
          title: Text(
            drama.title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.white,
              shadows: [
                Shadow(
                  color: AppColors.black85,
                  blurRadius: 6,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: TvFocusHighlight(
                  shape: BoxShape.circle,
                  highContrast: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.black40,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.white20, width: 0.8),
                    ),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: IconButton(
                        key: const ValueKey('detail-privacy-vault-toggle'),
                        tooltip: _vaultController.isInVault(drama.id)
                            ? '移出隐私短剧库'
                            : '加入隐私短剧库',
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          _vaultController.isInVault(drama.id)
                              ? Icons.shield_rounded
                              : Icons.shield_outlined,
                          color: _vaultController.isInVault(drama.id)
                              ? AppColors.hongguoRed
                              : AppColors.white,
                          size: 20,
                        ),
                        onPressed: () => unawaited(_togglePrivacyVault(drama)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.black40,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.white20, width: 0.8),
                  ),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: RefreshAction(
                      loading: _loading,
                      tooltip: '更新剧集信息',
                      onPressed: allowed ? _load : null,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Stack(
              children: [
                // 1. 顶部大图海报毛玻璃托底背景（深度暗色渐变遮罩，保证强光背景下文字极致清晰）
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 560,
                  child: DramaBackdrop(
                    drama: drama,
                    repository: widget.repository,
                    sigma: 36.0,
                    fadeBottom: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.blackWithAlpha(0.55),
                        AppColors.blackWithAlpha(0.80),
                        Theme.of(
                          context,
                        ).colorScheme.surface.withValues(alpha: 0.96),
                        Theme.of(context).colorScheme.surface,
                      ],
                      stops: const [0.0, 0.45, 0.82, 1.0],
                    ),
                  ),
                ),
                // 2. 页面前景内容区域
                Positioned.fill(
                  child: SafeArea(
                    top: true,
                    bottom: false,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (!allowed) {
                          return const StatusPanel(
                            title: '当前用户无权访问',
                            message: '请返回剧库后重新选择。',
                          );
                        }
                        if (television || constraints.maxWidth >= 960) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: (constraints.maxWidth * .34).clamp(
                                  250.0,
                                  360.0,
                                ),
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(20),
                                  child: _overview(drama),
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                child: Column(
                                  children: [
                                    _seriesSelector(drama),
                                    Expanded(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        child:
                                            _loading ||
                                                _error != null ||
                                                episodes.isEmpty
                                            ? _episodeStatus(drama, episodes)
                                            : EpisodeBrowser(
                                                key: const ValueKey(
                                                  'episode-browser',
                                                ),
                                                episodes: episodes,
                                                currentNumber: watched?.episode,
                                                onSelected: (index) =>
                                                    _play(index),
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }
                        final start = _episodePage * episodePageSize;
                        final visible = episodes
                            .skip(start)
                            .take(episodePageSize)
                            .toList();
                        final showEpisodes = _episodesExpanded;
                        return CustomScrollView(
                          controller: _detailScroll,
                          slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  8,
                                ),
                                child: _overview(drama),
                              ),
                            ),
                            SliverToBoxAdapter(child: _seriesSelector(drama)),
                            if (_error != null ||
                                (!_loading && episodes.isEmpty))
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: _episodeStatus(drama, episodes),
                              )
                            else if (_loading && episodes.isEmpty)
                              SliverToBoxAdapter(
                                child: _episodeSummaryPlaceholder(drama),
                              )
                            else ...[
                              SliverToBoxAdapter(
                                child: _episodeSummary(
                                  episodes,
                                  currentNumber: watched?.episode,
                                  expanded: showEpisodes,
                                ),
                              ),
                              if (showEpisodes) ...[
                                SliverToBoxAdapter(
                                  child: EpisodeRangeBar(
                                    key: _episodeAnchor,
                                    episodes: episodes,
                                    page: _episodePage,
                                    title: '分组',
                                    currentNumber: watched?.episode,
                                    onLocate: _locateEpisode,
                                  ),
                                ),
                                SliverPadding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    4,
                                    20,
                                    24,
                                  ),
                                  sliver: SliverGrid(
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: _episodeColumns(
                                            constraints.maxWidth,
                                            episodes,
                                          ),
                                          mainAxisExtent: math.max(
                                            54,
                                            MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(20) +
                                                30,
                                          ),
                                          crossAxisSpacing: 10,
                                          mainAxisSpacing: 10,
                                        ),
                                    delegate: SliverChildBuilderDelegate((
                                      context,
                                      index,
                                    ) {
                                      final episode = visible[index];
                                      return RemoteEpisodeButton(
                                        key: ValueKey(
                                          'episode-${episode.number}',
                                        ),
                                        number: episode.number,
                                        vip: episode.vip,
                                        current:
                                            episode.number == watched?.episode,
                                        onPressed: () => _play(start + index),
                                      );
                                    }, childCount: visible.length),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            gradient: Theme.of(context).brightness == Brightness.dark
                ? AppGradients.bottomNavGlass
                : null,
            color: Theme.of(context).brightness == Brightness.dark
                ? null
                : Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppColors.white15
                    : Theme.of(
                        context,
                      ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                width: 0.6,
              ),
            ),
            boxShadow: const [
              BoxShadow(
                color: AppColors.black20,
                blurRadius: 16,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Builder(
                    builder: (context) {
                      final upcoming =
                          !_loading &&
                          _error == null &&
                          _isUpcoming(drama, episodes);
                      final subscribed = HongguoAccountSocial.shared
                          .isSubscribed(drama);
                      if (upcoming) {
                        return Row(
                          children: [
                            Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(28),
                                  boxShadow: !subscribed
                                      ? AppShadows.primaryGlow
                                      : null,
                                ),
                                child: FilledButton.icon(
                                  key: const ValueKey('reserve-drama-button'),
                                  autofocus: television,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: subscribed
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.surfaceContainerHighest
                                        : AppColors.hongguoRed,
                                    foregroundColor: subscribed
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                        : AppColors.white,
                                    shape: const StadiumBorder(),
                                    minimumSize: const Size(0, 52),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
                                    ),
                                  ),
                                  onPressed: (!allowed || _reserving)
                                      ? null
                                      : () => _toggleReserve(drama),
                                  icon: _reserving
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                          ),
                                        )
                                      : Icon(
                                          subscribed
                                              ? Icons
                                                    .notifications_active_rounded
                                              : Icons
                                                    .notifications_none_rounded,
                                          size: 24,
                                        ),
                                  label: Text(
                                    subscribed ? '已预约（点击取消）' : '立即预约',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          if (widget.repository.supportsDownloads &&
                              widget.store.canDownload) ...[
                            IconButton.filledTonal(
                              tooltip: '下载选集',
                              onPressed:
                                  allowed && !_loading && episodes.isNotEmpty
                                  ? _download
                                  : null,
                              style: IconButton.styleFrom(
                                minimumSize: const Size(52, 52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              icon: const Icon(Icons.download_rounded),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                boxShadow:
                                    allowed && !_loading && episodes.isNotEmpty
                                    ? AppShadows.primaryGlow
                                    : null,
                              ),
                              child: FilledButton.icon(
                                key: const ValueKey('start-play'),
                                autofocus: television,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.hongguoRed,
                                  foregroundColor: AppColors.white,
                                  disabledBackgroundColor: AppColors.hongguoRed
                                      .withValues(alpha: 0.65),
                                  disabledForegroundColor:
                                      AppColors.whiteWithAlpha(0.85),
                                  shape: const StadiumBorder(),
                                  minimumSize: const Size(0, 52),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                ),
                                onPressed:
                                    !allowed || _loading || episodes.isEmpty
                                    ? null
                                    : () => _play(resumeIndex, resume: true),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 28,
                                ),
                                label: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  child: Text(
                                    _loading
                                        ? (watched != null
                                              ? '继续播放 · 第 ${watched.episode} 集'
                                              : '立即播放')
                                        : (watched != null &&
                                                  episodes.isNotEmpty
                                              ? '继续播放 · 第 ${episodes[resumeIndex].number} 集'
                                              : '立即播放'),
                                    key: ValueKey(
                                      'play-label-${_loading ? "loading" : "ready"}-${watched?.episode}',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _episodeSummaryPlaceholder(Drama drama) {
    final colors = Theme.of(context).colorScheme;
    final total = drama.episodes > 0 ? ' · 共 ${drama.episodes} 集' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.25),
              width: 0.8,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                Icons.grid_view_rounded,
                color: colors.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '选集$total',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _episodeStatus(Drama drama, List<Episode> episodes) {
    if (_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(height: 16),
              Text(
                '正在加载选集与播放信息...',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '正在获取剧集分集列表，请稍候片刻',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_error == null && _isUpcoming(drama, episodes)) {
      final colors = Theme.of(context).colorScheme;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final subscribed = HongguoAccountSocial.shared.isSubscribed(drama);
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Container(
            key: const ValueKey('upcoming-status-card'),
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 480),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.glassSurfaceDarkTop
                  : colors.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.hongguoRedWithAlpha(isDark ? 0.35 : 0.25),
                width: 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  subscribed
                      ? Icons.notifications_active_rounded
                      : Icons.event_available_rounded,
                  size: 40,
                  color: AppColors.hongguoRed,
                ),
                const SizedBox(height: 12),
                Text(
                  '待上线 · 敬请期待',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (drama.onlineDate.isNotEmpty || drama.heat.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      if (drama.onlineDate.isNotEmpty)
                        Chip(
                          avatar: const Icon(Icons.schedule_rounded, size: 16),
                          label: Text('预计上线：${drama.onlineDate}'),
                        ),
                      if (drama.heat.isNotEmpty)
                        Chip(
                          avatar: const Icon(
                            Icons.local_fire_department_rounded,
                            size: 16,
                          ),
                          label: Text('预约热度：${drama.heat}'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  '当前剧集尚未正式上线，暂无可播放正片。\n立即预约后可在「我的 -> 我的预约」随时查看上线动态。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _reserving ? null : () => _toggleReserve(drama),
                  style: FilledButton.styleFrom(
                    backgroundColor: subscribed
                        ? colors.surfaceContainerHighest
                        : AppColors.hongguoRed,
                    foregroundColor: subscribed
                        ? colors.onSurface
                        : AppColors.white,
                  ),
                  icon: Icon(
                    subscribed
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_none_rounded,
                    size: 20,
                  ),
                  label: Text(subscribed ? '已预约（点击取消）' : '立即预约'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final currentDrama = _detail?.drama ?? widget.drama;
    final showSourceReset =
        _error != null &&
        SourceResetCoordinator.shouldOfferReset(
          errorCode: _errorCode,
          errorMessage: _error,
          dramaSource: currentDrama.source,
          dramaId: currentDrama.id,
          supportsSourceManagement: widget.repository.supportsSourceManagement,
        );
    final diagnostics = _sourceDiagnostics;
    final secondaryAction = showSourceReset
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SourceResetHintBanner(),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  SourceResetButton(
                    repository: widget.repository,
                    store: widget.store,
                    compact: true,
                  ),
                  ?diagnostics,
                ],
              ),
            ],
          )
        : diagnostics;
    return StatusPanel(
      title: _error != null ? '剧集信息暂时不可用' : '暂时没有可播放的集数',
      message: _error ?? '可以更新剧集信息后重试。',
      onRetry: _load,
      secondaryAction: secondaryAction,
    );
  }

  Widget _episodeSummary(
    List<Episode> episodes, {
    required int? currentNumber,
    required bool expanded,
  }) {
    final colors = Theme.of(context).colorScheme;
    final current = currentNumber == null ? '' : ' · 当前第 $currentNumber 集';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: TvFocusHighlight(
        borderRadius: 16,
        child: Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _episodesExpanded = !expanded),
            key: const ValueKey('detail-episodes-toggle'),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.25),
                  width: 0.8,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.grid_view_rounded, color: colors.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '选集 · ${episodes.length} 集$current',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(expanded ? '收起' : '展开'),
                  const SizedBox(width: 2),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _locateEpisode(int index) {
    final episodes = _detail!.episodes;
    setState(() {
      _episodePage = index ~/ episodePageSize;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _episodeAnchor.currentContext;
      if (!mounted || anchor == null || !_detailScroll.hasClients) return;
      final render = anchor.findRenderObject();
      if (render is! RenderBox || !render.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(render);
      if (viewport == null) return;
      final start = viewport.getOffsetToReveal(render, 0).offset;
      final extent = math.max(
        54,
        MediaQuery.textScalerOf(context).scale(20) + 30,
      );
      final columns = _episodeColumns(render.size.width, episodes);
      final target =
          start +
          render.size.height +
          (index % episodePageSize ~/ columns) * (extent + 10) -
          _detailScroll.position.viewportDimension * .3;
      _detailScroll.animateTo(
        target.clamp(0.0, _detailScroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  int _episodeColumns(double width, List<Episode> episodes) {
    final digits = episodes.fold<int>(
      1,
      (value, episode) => math.max(value, episode.number.toString().length),
    );
    final minimum = math.max(
      82,
      MediaQuery.textScalerOf(context).scale(20) * digits * .65 + 40,
    );
    return ((width - 40) / minimum).floor().clamp(1, 12);
  }

  void _showCoverBigImage(BuildContext context, Drama drama) {
    if (drama.cover.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierColor: AppColors.blackWithAlpha(0.92),
      builder: (dialogContext) {
        return GestureDetector(
          onTap: () => Navigator.of(dialogContext).pop(),
          child: Scaffold(
            backgroundColor: AppColors.transparent,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 3.5,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: DramaCover(
                          drama: drama,
                          repository: widget.repository,
                          radius: 16,
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        16,
                        16 +
                            WindowsWindowTitleBar.topRightInsetOf(
                              dialogContext,
                            ),
                        16,
                      ),
                      child: TvFocusHighlight(
                        shape: BoxShape.circle,
                        highContrast: true,
                        child: IconButton(
                          autofocus: true,
                          tooltip: '关闭大图',
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppColors.white,
                            size: 28,
                          ),
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _overview(Drama drama) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final metaInfo = [
      if (drama.releaseStatus.isNotEmpty && drama.releaseStatus != 'unknown')
        drama.releaseLabel,
      if (drama.onlineDate.isNotEmpty) '${drama.onlineDate} 上线',
      if (drama.heat.isNotEmpty) '热度 ${drama.heat}',
      if (drama.views.isNotEmpty) '播放 ${drama.views}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TvFocusableControl(
              key: const ValueKey('drama-cover-preview'),
              borderRadius: 14,
              highContrast: true,
              semanticLabel: '查看海报大图',
              onTap: () => _showCoverBigImage(context, drama),
              child: Tooltip(
                message: '点击查看海报大图',
                child: Hero(
                  tag: 'drama-cover-${widget.drama.id}',
                  child: SizedBox(
                    width: 126,
                    height: 189,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DramaCover(
                            drama: drama,
                            repository: widget.repository,
                            radius: 14,
                          ),
                        ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: AppColors.blackWithAlpha(0.6),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.zoom_in_rounded,
                              size: 14,
                              color: AppColors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    drama.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 19,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: HongguoSocialButton(
                      drama: drama,
                      repository: widget.repository,
                      store: widget.store,
                      episode: widget.store.watched(drama.id)?.episode ?? 1,
                      anchorOnly: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.hongguoRed.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.hongguoRed.withValues(alpha: 0.35),
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          SourceSite.byId(drama.source).name,
                          style: const TextStyle(
                            color: AppColors.hongguoRed,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (drama.episodes > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest.withValues(
                              alpha: 0.7,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '共 ${drama.episodes} 集',
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (drama.category.isNotEmpty ||
                          drama.contentTypeLabel.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest.withValues(
                              alpha: 0.7,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            drama.displayCategory,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (drama.tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final tag in drama.tags.take(4))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest
                                    .withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                tag,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 10.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (metaInfo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.glassSurfaceDarkTop
                              : colors.surfaceContainerHighest.withValues(
                                  alpha: 0.7,
                                ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : colors.outlineVariant.withValues(alpha: 0.4),
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          metaInfo.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isDark
                                ? AppColors.textSecondaryDark
                                : colors.onSurfaceVariant,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (drama.vip &&
                      drama.source != 'hongguo' &&
                      !drama.id.startsWith('hongguo:'))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'VIP 内容',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 8),
                  _followingControls(drama),
                ],
              ),
            ),
          ],
        ),
        if (drama.description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.2),
                width: 0.6,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  drama.description,
                  maxLines: _expandedDescription ? null : 3,
                  overflow: _expandedDescription
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface.withValues(alpha: 0.95),
                    fontSize: 13,
                    height: 1.6,
                  ),
                ),
                if (drama.description.length > 40)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TvFocusableControl(
                      borderRadius: 6,
                      borderWidth: 2,
                      semanticLabel: _expandedDescription ? '收起简介' : '展开简介',
                      onTap: () => setState(
                        () => _expandedDescription = !_expandedDescription,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          _expandedDescription ? '收起简介' : '展开简介',
                          style: const TextStyle(
                            color: AppColors.hongguoRed,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (_detail?.warning.isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _detail!.warning,
              style: TextStyle(color: colors.error),
            ),
          ),
      ],
    );
  }

  Widget _seriesSelector(Drama drama) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final localEntries = hongguoSeriesEntries(
      drama,
      widget.store.seriesDramasFor(drama),
    );
    final entries = (_seriesEntries != null && _seriesEntries!.isNotEmpty)
        ? _seriesEntries!
        : localEntries;

    final notices = widget.store.following(drama.id)?.seriesSeasons ?? const {};

    if (!_didEnsureCurrentSeasonVisible && entries.isNotEmpty) {
      _didEnsureCurrentSeasonVisible = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _currentSeasonKey.currentContext;
        if (!mounted || ctx == null || !_seriesScroll.hasClients) return;
        final render = ctx.findRenderObject();
        final scrollBox = _seriesScroll.position.context.storageContext
            .findRenderObject();
        if (render is! RenderBox ||
            scrollBox is! RenderBox ||
            !render.hasSize ||
            !scrollBox.hasSize) {
          return;
        }
        final dx = render.localToGlobal(Offset.zero, ancestor: scrollBox).dx;
        final target = (_seriesScroll.offset + dx - scrollBox.size.width * 0.3)
            .clamp(0.0, _seriesScroll.position.maxScrollExtent);
        if ((target - _seriesScroll.offset).abs() > 1) {
          _seriesScroll.animateTo(
            target,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
        }
      });
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: entries.isEmpty
          ? const SizedBox.shrink()
          : Container(
              margin: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.glassElevatedDarkTop
                    : colors.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? AppColors.darkBorder
                      : colors.outlineVariant.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.layers_rounded,
                        size: 18,
                        color: AppColors.hongguoRed,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '系列多季',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : colors.onSurface,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentTrack35,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '共 ${entries.length} 季',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.hongguoRed,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '快速切季',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppColors.textTertiaryDark
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  MouseHorizontalScroll(
                    controller: _seriesScroll,
                    child: SingleChildScrollView(
                      controller: _seriesScroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in entries) ...[
                            Builder(
                              builder: (context) {
                                final isCurrent = entry.drama.id == drama.id;
                                final watched = widget.store.watched(
                                  entry.drama.id,
                                );
                                final isNew =
                                    notices[entry.drama.id]?.read == false;

                                return Padding(
                                  key: isCurrent ? _currentSeasonKey : null,
                                  padding: const EdgeInsets.only(right: 8),
                                  child: TvFocusHighlight(
                                    borderRadius: 14,
                                    highContrast: isCurrent,
                                    child: InkWell(
                                      key: ValueKey('series-${entry.drama.id}'),
                                      onTap: isCurrent
                                          ? null
                                          : () => _openSeriesDrama(entry.drama),
                                      borderRadius: BorderRadius.circular(14),
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          gradient: isCurrent
                                              ? AppGradients.primary
                                              : null,
                                          color: isCurrent
                                              ? null
                                              : (isDark
                                                    ? AppColors
                                                          .darkSurfaceElevated
                                                    : colors.surface),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          boxShadow: isCurrent
                                              ? AppShadows.pillGlow
                                              : null,
                                          border: Border.all(
                                            color: isCurrent
                                                ? AppColors.hongguoRed
                                                : (isNew
                                                      ? AppColors.hongguoRedWithAlpha(
                                                          0.6,
                                                        )
                                                      : (isDark
                                                            ? AppColors
                                                                  .darkBorder
                                                            : colors
                                                                  .outlineVariant
                                                                  .withValues(
                                                                    alpha: 0.45,
                                                                  ))),
                                            width: isCurrent ? 1.2 : 0.8,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  entry.label,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color: isCurrent
                                                        ? AppColors.white
                                                        : (isDark
                                                              ? AppColors
                                                                    .textPrimaryDark
                                                              : colors
                                                                    .onSurface),
                                                  ),
                                                ),
                                                if (isCurrent) ...[
                                                  const SizedBox(width: 4),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                          vertical: 1,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color:
                                                          AppColors.whiteWithAlpha(
                                                            0.25,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            4,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      '当前',
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: AppColors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ] else if (isNew) ...[
                                                  const SizedBox(width: 4),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                          vertical: 1,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color:
                                                          AppColors.hongguoRed,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            4,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      'NEW',
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: AppColors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 160,
                                              ),
                                              child: Text(
                                                watched != null
                                                    ? '看至第${watched.episode}集'
                                                    : (isCurrent
                                                          ? '正在浏览'
                                                          : entry.drama.title),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: isCurrent
                                                      ? AppColors.whiteWithAlpha(
                                                          0.85,
                                                        )
                                                      : (isDark
                                                            ? AppColors
                                                                  .textTertiaryDark
                                                            : colors
                                                                  .onSurfaceVariant),
                                                ),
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
                  ),
                ],
              ),
            ),
    );
  }

  Color _followStatusColor(FollowStatus status) {
    switch (status) {
      case FollowStatus.planned:
        return AppColors.hongguoAmber;
      case FollowStatus.watching:
        return AppColors.hongguoRed;
      case FollowStatus.watched:
        return AppColors.success;
    }
  }

  IconData _followStatusIcon(FollowStatus status, {bool filled = true}) {
    switch (status) {
      case FollowStatus.planned:
        return filled ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded;
      case FollowStatus.watching:
        return filled
            ? Icons.play_circle_fill_rounded
            : Icons.play_circle_outline_rounded;
      case FollowStatus.watched:
        return filled
            ? Icons.check_circle_rounded
            : Icons.check_circle_outline_rounded;
    }
  }

  String _followStatusDescription(FollowStatus status) {
    switch (status) {
      case FollowStatus.planned:
        return '加入想看清单，不错过更新提醒';
      case FollowStatus.watching:
        return '正在追更中，首页常驻快速观看';
      case FollowStatus.watched:
        return '已看完本剧全部集数';
    }
  }

  Widget _buildStatusOptionTile({
    required BuildContext sheetContext,
    required Drama drama,
    required FollowStatus status,
    required bool isSelected,
  }) {
    final colors = Theme.of(sheetContext).colorScheme;
    final statusColor = _followStatusColor(status);

    return TvFocusHighlight(
      borderRadius: 16,
      highContrast: isSelected,
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          onTap: () async {
            Navigator.of(sheetContext).pop();
            if (_profileEpoch != widget.store.profileEpoch) return;
            await saveUserChange(
              context,
              () => widget.store.setFollowStatus(drama, status),
            );
          },
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            decoration: BoxDecoration(
              color: isSelected
                  ? statusColor.withValues(alpha: 0.12)
                  : colors.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? statusColor.withValues(alpha: 0.55)
                    : colors.outlineVariant.withValues(alpha: 0.25),
                width: isSelected ? 1.4 : 0.8,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? statusColor.withValues(alpha: 0.2)
                        : colors.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _followStatusIcon(status, filled: isSelected),
                    color: isSelected ? statusColor : colors.onSurfaceVariant,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: isSelected ? statusColor : colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _followStatusDescription(status),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle_rounded, color: statusColor, size: 22)
                else
                  Icon(
                    Icons.circle_outlined,
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showFollowStatusSheet(
    BuildContext context,
    Drama drama,
    FollowState? state,
  ) async {
    final colors = Theme.of(context).colorScheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.2),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.black.withValues(alpha: 0.25),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colors.onSurfaceVariant.withValues(
                              alpha: 0.3,
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '追剧与观看状态',
                                  style: Theme.of(sheetContext)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  drama.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            color: colors.onSurfaceVariant,
                            onPressed: () => Navigator.of(sheetContext).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      for (final status in FollowStatus.values) ...[
                        _buildStatusOptionTile(
                          sheetContext: sheetContext,
                          drama: drama,
                          status: status,
                          isSelected: state?.status == status,
                        ),
                        if (status != FollowStatus.values.last)
                          const SizedBox(height: 8),
                      ],
                      if (state != null) ...[
                        const SizedBox(height: 14),
                        Divider(
                          height: 1,
                          thickness: 0.8,
                          color: colors.outlineVariant.withValues(alpha: 0.25),
                        ),
                        const SizedBox(height: 10),
                        TvFocusHighlight(
                          borderRadius: 12,
                          child: InkWell(
                            onTap: () async {
                              Navigator.of(sheetContext).pop();
                              if (_profileEpoch != widget.store.profileEpoch) {
                                return;
                              }
                              await saveUserChange(
                                context,
                                () => widget.store.toggleFavorite(drama),
                              );
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 16,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.bookmark_remove_outlined,
                                    size: 18,
                                    color: AppColors.hongguoRed,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    '从追剧清单中移出',
                                    style: TextStyle(
                                      color: AppColors.hongguoRed,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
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

  Widget _followingControls(Drama drama) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final state = widget.store.following(drama.id);
        final colors = Theme.of(context).colorScheme;
        final isFollowed = state != null;
        final statusColor = isFollowed
            ? _followStatusColor(state.status)
            : colors.onSurface;

        return Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Material(
              color: AppColors.transparent,
              child: Tooltip(
                message: isFollowed ? '取消追剧（长按更多状态）' : '点击追剧（长按更多状态）',
                child: TvFocusHighlight(
                  borderRadius: 14,
                  highContrast: isFollowed,
                  child: InkWell(
                    key: const ValueKey('follow-status'),
                    onTap: () => saveUserChange(
                      context,
                      () => widget.store.setFavorite(drama, !isFollowed),
                    ),
                    onLongPress: widget.store.usesAccountLibrary(drama.id)
                        ? null
                        : () => _showFollowStatusSheet(context, drama, state),
                    borderRadius: BorderRadius.circular(14),
                    child: Ink(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: isFollowed
                            ? statusColor.withValues(alpha: 0.14)
                            : colors.surfaceContainerHighest.withValues(
                                alpha: 0.7,
                              ),
                        borderRadius: BorderRadius.circular(14),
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
                                ? _followStatusIcon(state.status, filled: true)
                                : Icons.bookmark_add_outlined,
                            size: 14,
                            color: isFollowed ? statusColor : colors.onSurface,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isFollowed
                                ? ((state.status != FollowStatus.planned)
                                      ? state.label
                                      : '已追剧')
                                : '追剧',
                            style: TextStyle(
                              color: isFollowed
                                  ? statusColor
                                  : colors.onSurface,
                              fontSize: 11.5,
                              fontWeight: isFollowed
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (state != null && state.hasUpdates)
              ActionChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                label: Text(
                  '${state.updateLabel} · 标为已读',
                  style: const TextStyle(fontSize: 10.5),
                ),
                onPressed: () => saveUserChange(
                  context,
                  () => widget.store.markUpdatesRead(drama.id),
                ),
              ),
            HongguoSocialButton(
              drama: drama,
              repository: widget.repository,
              store: widget.store,
              episode: widget.store.watched(drama.id)?.episode ?? 1,
              likeOnly: true,
            ),
          ],
        );
      },
    );
  }
}
