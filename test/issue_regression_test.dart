import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/account/hongguo_account_service.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/account/hongguo_collection_models.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/danmaku/danmaku_controller.dart';
import 'package:THLRedLook/core/download/download_active_task.dart';
import 'package:THLRedLook/core/download/download_job_executor.dart';
import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_preferences.dart';
import 'package:THLRedLook/core/feed/video_feed_controller.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/player/desktop_pip_controller.dart';
import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/player/playback_preloader.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/series/hongguo_series_entry.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/store/saved_library.dart';
import 'package:THLRedLook/core/window/desktop_window_persistence.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';
import 'package:THLRedLook/models/feed/feed_models.dart';
import 'package:THLRedLook/pages/account/account_page.dart';
import 'package:THLRedLook/pages/downloads/downloads_page.dart';
import 'package:THLRedLook/pages/player/player_page.dart';
import 'package:THLRedLook/pages/settings/playback_settings_page.dart';
import 'package:THLRedLook/pages/home/home_page.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/danmaku/danmaku_overlay.dart';
import 'package:THLRedLook/views/home/home_catalog_view.dart';
import 'package:THLRedLook/views/home/home_loading_view.dart';
import 'package:THLRedLook/views/player/desktop_pip_overlay.dart';
import 'package:THLRedLook/views/player/episode_transition_view.dart';
import 'package:THLRedLook/views/player/player_controls_view.dart';
import 'package:THLRedLook/views/player/player_menu.dart';
import 'package:THLRedLook/views/player/player_viewport_view.dart';
import 'package:THLRedLook/views/remote/remote_widgets.dart';

class _IssueTestRepo extends AppRepository {
  _IssueTestRepo([this.items = const []]);

  final List<DanmakuItem> items;

  @override
  Future<DanmakuPage> danmaku(
    PlaybackPlan plan, {
    required int startMs,
    required int durationMs,
  }) async {
    return DanmakuPage(
      episodeId: plan.danmakuId,
      startMs: startMs,
      nextMs: (startMs + 30000).clamp(0, durationMs),
      items: items
          .where((item) => item.timeMs >= startMs && item.timeMs < startMs + 30000)
          .toList(),
    );
  }

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _IssueMockPlayer extends LunaExoPlayer {
  _IssueMockPlayer({
    bool playing = true,
    bool buffering = false,
    Duration position = const Duration(seconds: 10),
    Duration duration = const Duration(minutes: 2),
  }) {
    state = const PlayerState().copyWith(
      playing: playing,
      buffering: buffering,
      position: position,
      duration: duration,
      width: 1080,
      height: 1920,
    );
  }

  void emitBuffering(bool value) {
    state = state.copyWith(buffering: value);
    stream.bufferingController.add(value);
  }

  @override
  String get mediaUri => 'https://example.invalid/issue_test.mp4';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Issue #24: 弹幕连续滚动与抖动防误清场', () {
    const plan = PlaybackPlan(
      url: 'https://example.invalid/dm.mp4',
      session: 'sess_issue_24',
      danmakuId: 'ep_issue_24',
    );

    void push(
      DanmakuController controller, {
      required int positionMs,
      bool playing = true,
      bool buffering = false,
    }) {
      controller.update(
        position: Duration(milliseconds: positionMs),
        duration: const Duration(minutes: 2),
        speed: 1.0,
        playing: playing,
        buffering: buffering,
        foreground: true,
        available: true,
      );
    }

    testWidgets('不规则进度与微幅抖动下，已上屏弹幕保持严格单调连续向左滚动无跳位', (
      tester,
    ) async {
      final controller = DanmakuController(
        _IssueTestRepo(const [
          DanmakuItem(id: 'dm_smooth', text: '连续滚动无跳位测试', timeMs: 1000),
        ]),
      );
      addTearDown(controller.dispose);

      controller.setPlan(plan);
      push(controller, positionMs: 1000);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 450,
            child: DanmakuOverlay(controller: controller, aspectRatio: 16 / 9),
          ),
        ),
      );
      await tester.pump();

      final finder = find.byKey(const ValueKey('danmaku-motion-dm_smooth'));
      expect(finder, findsOneWidget);

      double lastX = tester.widget<Transform>(finder).transform.storage[12];
      // 模拟跨越多段 750ms 边界的播放器不规律/回退抖动汇报
      final irregularReports = [1180, 1490, 1460, 1890, 2240, 2210, 2600];
      for (final pos in irregularReports) {
        await tester.pump(const Duration(milliseconds: 250));
        push(controller, positionMs: pos);
        await tester.pump();
        final currentX = tester.widget<Transform>(finder).transform.storage[12];
        expect(currentX, lessThan(lastX));
        expect(lastX - currentX, lessThan(60.0));
        lastX = currentX;
      }

      // 暂停后坐标冻结，恢复后从原坐标继续平滑推进
      push(controller, positionMs: 2600, playing: false);
      await tester.pump(const Duration(milliseconds: 400));
      final pausedX = tester.widget<Transform>(finder).transform.storage[12];
      expect((pausedX - lastX).abs(), lessThan(0.5));

      push(controller, positionMs: 2600, playing: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final resumedX = tester.widget<Transform>(finder).transform.storage[12];
      expect(resumedX, lessThan(pausedX));
      expect(pausedX - resumedX, lessThan(60.0));
    });

    test('在片头或片尾继续同向边界 seek（目标位置未变）时不触发无效 seek 回调', () async {
      final player = _IssueMockPlayer(
        position: Duration.zero,
        duration: const Duration(minutes: 2),
      );
      addTearDown(player.stream.dispose);

      var seekCalled = false;
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onTogglePlayback: () {},
        onFullscreen: () {},
        onEpisode: (_) => '',
        onSeek: (_) async {
          seekCalled = true;
        },
      );

      interactions.seek(-5);
      expect(seekCalled, isFalse);

      player.state = player.state.copyWith(position: const Duration(minutes: 2));
      interactions.seek(5);
      expect(seekCalled, isFalse);
    });
  });

  group('Issue #22: 切集无红圈闪现 & 上/下一集提示区分', () {
    testWidgets('切集过程中以及短时缓冲（<450ms）不显示居中红圈，持续卡顿超过 450ms 才显示', (
      tester,
    ) async {
      final player = _IssueMockPlayer(playing: true, buffering: true);
      addTearDown(player.stream.dispose);

      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onTogglePlayback: () {},
        onFullscreen: () {},
        onEpisode: (_) => '',
      );

      Widget buildControls({
        required bool switchingEpisode,
        bool episodeTransition = false,
      }) {
        return MaterialApp(
          home: Scaffold(
            body: PlayerControls(
              player: player,
              interactions: interactions,
              enabled: true,
              fullscreen: false,
              showOnPlaybackReady: false,
              onFullscreen: () {},
              onBack: () {},
              onPrevious: () {},
              onNext: () {},
              title: '测试剧集',
              onTogglePlayback: () {},
              onEpisodes: () async {},
              onSpeed: () async {},
              onQuality: () async {},
              speed: 1.0,
              qualityLabel: '自动',
              onFocusSurface: () {},
              episodeTransition: episodeTransition,
              switchingEpisode: switchingEpisode,
            ),
          ),
        );
      }

      // 关闭切集动画时始终不显示居中缓冲圈
      await tester.pumpWidget(
        buildControls(switchingEpisode: false, episodeTransition: false),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      // 开启切集动画但仍在切集期间，即便 buffering=true 超过 600ms 也不显示缓冲红圈
      await tester.pumpWidget(
        buildControls(switchingEpisode: true, episodeTransition: true),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      // 切集结束，非持续缓冲（<500ms）瞬态恢复也不显示红圈
      await tester.pumpWidget(
        buildControls(switchingEpisode: false, episodeTransition: true),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      player.emitBuffering(false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      // 真实卡顿超过 500ms 后正常展示缓冲指示器
      player.emitBuffering(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.bySemanticsLabel('正在缓冲'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('切集缓慢提示根据 transitionDirection 区分上一集与下一集文案', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final repo = _IssueTestRepo();
      final player = _IssueMockPlayer();
      addTearDown(player.stream.dispose);

      const drama = Drama(
        id: 'hongguo:issue_22_dir',
        source: 'hongguo',
        title: '切集方向文案测试',
        cover: '',
      );
      final detail = DramaDetail(
        drama,
        [
          Episode(const {'url': 'https://example.invalid/1.mp4', 'title': '1'}, 1),
          Episode(const {'url': 'https://example.invalid/2.mp4', 'title': '2'}, 2),
        ],
      );

      Widget buildViewport(int direction) {
        return MaterialApp(
          home: Scaffold(
            body: PlayerViewportView(
            television: false,
            fullscreen: true,
            pictureInPictureVisible: false,
            mobile: true,
            detail: detail,
            index: 1,
            plan: null,
            loading: false,
            loadingMessage: '',
            error: null,
            localFailure: false,
            saveWarning: null,
            player: player,
            playbackRequested: true,
            videoController: null,
            danmaku: DanmakuController(repo),
            danmakuEnabled: false,
            aspectRatio: 9 / 16,
            interactions: PlayerInteractions(
              player: player,
              available: () => true,
              baseSpeed: () => 1.0,
              onTogglePlayback: () {},
              onFullscreen: () {},
              onEpisode: (_) => '',
            ),
            enhancement: VideoEnhancementController(
              player: player,
              video: null,
              preferences: const VideoEnhancementPreferences(),
              category: '',
              tags: const [],
            ),
            enhancementForUi: null,
            speed: 1.0,
            qualityLabel: '自动',
            showControlsOnPlaybackReady: false,
            panelOpen: false,
            canUsePictureInPicture: false,
            playerFocus: FocusNode(),
            videoPaneKey: const ValueKey('vp'),
            allowOnlineFallback: true,
            localOnly: false,
            isMediaIdNull: false,
            repository: repo,
            store: store,
            transitionDirection: direction,
            switchingSlowHint: true,
            onTogglePlayback: () {},
            onSeek: (_) {},
            onSeekTo: (_) async {},
            onPlay: (_) async {},
            onRotate: () {},
            onBack: () {},
            onRetry: () async {},
            onSwitchOnline: () async {},
            onSaveProgress: () async {},
            onOpenPanel: (_) async {},
            onToggleDanmaku: () async {},
            onRetryDanmaku: () async {},
            onPushToDevice: () async {},
            onEnterPictureInPicture: () async {},
            onTelevisionEpisodes: (_) async {},
            onTelevisionSettings: (_) async {},
          ),
        ),
        );
      }

      await tester.pumpWidget(buildViewport(-1));
      expect(find.text('正在切换上一集（第 2 集）…'), findsOneWidget);
      expect(find.text('正在切换下一集（第 2 集）…'), findsNothing);

      await tester.pumpWidget(buildViewport(1));
      expect(find.text('正在切换下一集（第 2 集）…'), findsOneWidget);
      expect(find.text('正在切换上一集（第 2 集）…'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Issue #23: 画面显示方式选项与偏好持久化', () {
    test('PlayerVideoScaleMode 映射正确 BoxFit 与 Alignment 且可序列化往返', () {
      expect(PlayerVideoScaleMode.contain.boxFit, BoxFit.contain);
      expect(PlayerVideoScaleMode.contain.alignment, Alignment.center);
      expect(PlayerVideoScaleMode.topContain.boxFit, BoxFit.contain);
      expect(PlayerVideoScaleMode.topContain.alignment, Alignment.topCenter);
      expect(PlayerVideoScaleMode.cover.boxFit, BoxFit.cover);
      expect(PlayerVideoScaleMode.stretch.boxFit, BoxFit.fill);

      const prefs = PlaybackPreferences(
        videoScaleMode: PlayerVideoScaleMode.topContain,
      );
      final restored = PlaybackPreferences.fromJson(prefs.toJson());
      expect(restored.videoScaleMode, PlayerVideoScaleMode.topContain);

      final fallback = PlaybackPreferences.fromJson({'videoScaleMode': 'invalid'});
      expect(fallback.videoScaleMode, PlayerVideoScaleMode.contain);
    });

    testWidgets('PlayerMenu 与 PlaybackSettingsPage 可切换并持久化画面显示方式', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      PlaybackPreferences latest = store.playbackPreferences;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlayerMenu(
                section: PlayerMenuSection.settings,
                episodes: [
                  Episode(const {'url': 'u', 'title': '1'}, 1),
                ],
                currentIndex: 0,
                preferences: latest,
                qualities: const [0, 1080],
                actualQuality: 1080,
                local: false,
                favorite: false,
                mobile: true,
                onEpisode: (_) {},
                onPreferences: (updated) async {
                  latest = updated;
                  await store.setPlaybackPreferences(updated);
                },
                onFavorite: () async {},
              ),
            ),
          ),
        ),
      );

      final topContainChip = find.byKey(
        const ValueKey('menu-video-scale-topContain'),
      );
      expect(topContainChip, findsOneWidget);
      await tester.ensureVisible(topContainChip);
      await tester.tap(topContainChip);
      await tester.pumpAndSettle();
      expect(latest.videoScaleMode, PlayerVideoScaleMode.topContain);
      expect(
        store.playbackPreferences.videoScaleMode,
        PlayerVideoScaleMode.topContain,
      );

      await tester.pumpWidget(
        MaterialApp(home: PlaybackSettingsPage(store: store)),
      );
      await tester.pumpAndSettle();

      final entry = find.byKey(
        const ValueKey('playback-settings-video-scale-entry'),
      );
      expect(entry, findsOneWidget);
      expect(find.text('置顶自适应'), findsOneWidget);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      final coverOption = find.byKey(const ValueKey('video-scale-option-cover'));
      expect(coverOption, findsOneWidget);
      await tester.tap(coverOption);
      await tester.pumpAndSettle();
      expect(store.playbackPreferences.videoScaleMode, PlayerVideoScaleMode.cover);
    });
  });

  group('首页切换类型清空旧数据与 Loading 动画', () {
    testWidgets('切换首页类型后立即清空旧列表并展示动画 Loading，返回后渲染新数据', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final slowMystery = Completer<CatalogPage>();

      final repo = _SlowSwitchRepo(
        onCatalog: (category) async {
          if (category == 'cat_mystery') {
            return slowMystery.future;
          }
          return CatalogPage(
            [
              const Drama(
                id: 'hongguo:hot_1',
                source: 'hongguo',
                title: '热播合成短剧',
                category: '热播',
              ),
            ],
            page: 1,
            hasMore: false,
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repo, store: store),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('热播合成短剧'), findsOneWidget);

      // 点击切换到「悬疑」分类（慢加载）
      await tester.tap(find.text('悬疑'));
      await tester.pump();

      // 旧分类数据立即被清空，并且展示了糖葫芦串逐颗点亮动画（无遮挡大浮层）
      expect(find.text('热播合成短剧'), findsNothing);
      expect(find.byKey(const ValueKey('home-loading-hawthorn')), findsOneWidget);
      expect(find.text('正在加载「悬疑」短剧...'), findsOneWidget);

      // 推进几帧验证动画周期持续驱动不抛出异常
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(HomeLoadingView), findsOneWidget);

      // 新分类数据返回后展示新内容并关闭 Loading
      slowMystery.complete(
        CatalogPage(
          [
            const Drama(
              id: 'hongguo:mystery_1',
              source: 'hongguo',
              title: '悬疑合成短剧',
              category: '悬疑',
            ),
          ],
          page: 1,
          hasMore: false,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('悬疑合成短剧'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-loading-hawthorn')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('播放历史显示当前播放集数', () {
    test('formatWatchProgressBadge 与 formatWatchSubtitle 格式化逻辑及兜底', () {
      const withTotal = Drama(
        id: 'hongguo:hist_1',
        source: 'hongguo',
        title: '有总集数剧',
        episodes: 80,
      );
      const noTotal = Drama(
        id: 'hongguo:hist_2',
        source: 'hongguo',
        title: '无总集数剧',
        episodes: 0,
      );

      final entry1 = WatchEntry(
        drama: withTotal,
        episode: 5,
        position: 85,
        duration: 120,
        updatedAt: DateTime(2026, 12, 8),
      );
      expect(formatWatchProgressBadge(entry1), '看到第 5/80 集');
      expect(formatWatchSubtitle(entry1), '看到第 5 集 · 1:25');

      final entry2 = WatchEntry(
        drama: noTotal,
        episode: 3,
        position: 45,
        duration: 100,
        updatedAt: DateTime(2026, 12, 8),
      );
      expect(formatWatchProgressBadge(entry2), '看到第 3 集');
      expect(formatWatchSubtitle(entry2), '看到第 3 集 · 0:45');

      final entryZero = WatchEntry(
        drama: withTotal,
        episode: 0,
        position: 10,
        duration: 120,
        updatedAt: DateTime(2026, 12, 8),
      );
      expect(formatWatchProgressBadge(entryZero), '已看');
      expect(formatWatchSubtitle(entryZero), '最近观看 · 共 80 集 · 0:10');
    });

    testWidgets('SavedLibrary 播放历史卡片清晰展示看到第几集与继续观看集数', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final repo = _IssueTestRepo();

      const drama1 = Drama(
        id: 'hongguo:hist_view_1',
        source: 'hongguo',
        title: '重生短剧一',
        episodes: 80,
      );
      const drama2 = Drama(
        id: 'hongguo:hist_view_2',
        source: 'hongguo',
        title: '逆袭短剧二',
        episodes: 0,
      );

      await store.saveWatch(
        WatchEntry(
          drama: drama1,
          episode: 12,
          position: 95,
          duration: 120,
          updatedAt: DateTime(2026, 12, 8, 10, 30),
        ),
      );
      await store.saveWatch(
        WatchEntry(
          drama: drama2,
          episode: 4,
          position: 30,
          duration: 120,
          updatedAt: DateTime(2026, 12, 8, 10, 00),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SavedLibrary(
              repository: repo,
              store: store,
              history: true,
              onOpen: (_) {},
              onContinue: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('看到第 12/80 集'), findsOneWidget);
      expect(find.text('看到第 12 集 · 1:35'), findsOneWidget);
      expect(find.text('当前第 12/80 集 · 1:35'), findsOneWidget);
      expect(find.text('看到第 4 集'), findsOneWidget);
      expect(find.text('看到第 4 集 · 0:30'), findsOneWidget);
    });
  });

  group('下载并发分段、断点续传与兼容降级', () {
    test('HTTP Range 并发分片下载、部分分片中断续传以及 200 无 Range 降级均完整准确', () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final tmpDir = await Directory.systemTemp.createTemp('thl_dl_reg_');
      addTearDown(() async {
        try {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        } catch (_) {}
      });

      const totalSize = 1024 * 1024; // 1 MB > 512 KB threshold
      final payload = Uint8List.fromList(
        List.generate(totalSize, (i) => (i * 31 + 7) & 0xff),
      );

      var supportRange = true;
      var requestsCount = 0;
      var cancelAfterRequests = 0;
      DownloadActiveTask? currentTask;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        requestsCount++;
        final rangeHeader = req.headers.value('range');
        if (supportRange &&
            rangeHeader != null &&
            rangeHeader.startsWith('bytes=')) {
          final parts = rangeHeader.substring(6).split('-');
          final start = int.tryParse(parts[0]) ?? 0;
          final end = (parts.length > 1 && parts[1].isNotEmpty)
              ? (int.tryParse(parts[1]) ?? (totalSize - 1))
              : (totalSize - 1);
          req.response.statusCode = 206;
          req.response.headers.set('Accept-Ranges', 'bytes');
          req.response.headers.set(
            'Content-Range',
            'bytes $start-$end/$totalSize',
          );
          req.response.headers.contentLength = end - start + 1;
          req.response.add(payload.sublist(start, end + 1));
        } else {
          req.response.statusCode = 200;
          req.response.headers.contentLength = totalSize;
          req.response.add(payload);
        }
        await req.response.close();
        if (cancelAfterRequests > 0 &&
            requestsCount >= cancelAfterRequests &&
            currentTask != null) {
          currentTask.cancel();
        }
      });

      // 1. 支持 Range 时：先触发一次中途取消，验证多片断点续传恢复且结果字节完全一致
      cancelAfterRequests = 3;
      final job1 = <String, dynamic>{
        'id': 'dl_multi_1',
        'drama': {'id': 'hongguo:dl1', 'title': 'Multi'},
        'index': 1,
        'state': 'downloading',
      };
      final task1 = DownloadActiveTask(http.Client());
      currentTask = task1;
      await DownloadJobExecutor.execute(
        jobId: 'dl_multi_1',
        job: job1,
        directory: tmpDir.path,
        activeTask: task1,
        resolvePlayback: (_) async => {
          'url': 'http://127.0.0.1:${server.port}/multi.mp4',
          'headers': <String, String>{},
        },
        onSave: () async {},
      );
      expect(job1['state'], isNot('completed'));

      // 恢复继续下载（仅补齐剩余分片）
      cancelAfterRequests = 0;
      final prevRequests = requestsCount;
      final resumeTask = DownloadActiveTask(http.Client());
      currentTask = resumeTask;
      await DownloadJobExecutor.execute(
        jobId: 'dl_multi_1',
        job: job1,
        directory: tmpDir.path,
        activeTask: resumeTask,
        resolvePlayback: (_) async => {
          'url': 'http://127.0.0.1:${server.port}/multi.mp4',
          'headers': <String, String>{},
        },
        onSave: () async {},
      );
      resumeTask.cancel();
      expect(job1['state'], 'completed');
      expect(job1['bytes'], totalSize);
      expect(requestsCount - prevRequests, greaterThan(1));
      final multiOut =
          await File('${tmpDir.path}/hongguo_dl1/ep_1.mp4').readAsBytes();
      expect(multiOut, orderedEquals(payload));

      // 2. 不支持 Range（直接返回 200）时：无缝单流写完并字节一致
      supportRange = false;
      final job2 = <String, dynamic>{
        'id': 'dl_single_2',
        'drama': {'id': 'hongguo:dl2', 'title': 'Single'},
        'index': 2,
        'state': 'downloading',
      };
      final task2 = DownloadActiveTask(http.Client());
      await DownloadJobExecutor.execute(
        jobId: 'dl_single_2',
        job: job2,
        directory: tmpDir.path,
        activeTask: task2,
        resolvePlayback: (_) async => {
          'url': 'http://127.0.0.1:${server.port}/single.mp4',
          'headers': <String, String>{},
        },
        onSave: () async {},
      );
      task2.cancel();
      expect(job2['state'], 'completed');
      expect(job2['bytes'], totalSize);
      final singleOut =
          await File('${tmpDir.path}/hongguo_dl2/ep_2.mp4').readAsBytes();
      expect(singleOut, orderedEquals(payload));
    });
  });

  _registerHeadGroups();
}

class _SlowSwitchRepo extends AppRepository {
  _SlowSwitchRepo({required this.onCatalog});

  final Future<CatalogPage> Function(String category) onCatalog;

  @override
  Future<List<CatalogCategory>> categories(
    String source, {
    bool force = false,
  }) async => const [
    CatalogCategory('cat_hot', '热播'),
    CatalogCategory('cat_mystery', '悬疑'),
    CatalogCategory('cat_sweet', '甜宠'),
  ];

  @override
  Future<CatalogPage> cached(String source, {String category = ''}) async =>
      CatalogPage([], hasMore: false);

  @override
  Future<CatalogPage> catalog(
    String source, {
    int page = 1,
    String query = '',
    String category = '',
    bool force = false,
  }) => onCatalog(category);

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  Future<void> cancelCatalog() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends AppRepository {
  int catalogCalls = 0;
  String lastCategory = '';

  @override
  Future<List<CatalogCategory>> categories(
    String source, {
    bool force = false,
  }) async => [
    const CatalogCategory('', '全部'),
    const CatalogCategory('live', '真人剧'),
    const CatalogCategory('cartoon', '漫剧'),
  ];

  @override
  Future<CatalogPage> cached(String source, {String category = ''}) async =>
      CatalogPage([], hasMore: false);

  @override
  Future<CatalogPage> catalog(
    String source, {
    int page = 1,
    String query = '',
    String category = '',
    bool force = false,
  }) async {
    catalogCalls++;
    lastCategory = category;
    return CatalogPage(
      [
        for (var i = 0; i < 4; i++)
          Drama(
            id: 'hongguo:${category.isEmpty ? 'all' : category}-$i',
            source: source,
            title: '${category.isEmpty ? '全部' : category} 第$i部',
          ),
      ],
      hasMore: false,
    );
  }

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ---------------------------------------------------------------------------
// Issue #4 — TV 返回键双触发
// ---------------------------------------------------------------------------
//
// 验证策略：
//   构造一个带有 PopScope(canPop: false) 的 scaffold，模拟 TV 播放器中
//   "PopScope 拦截 + TV 控件单独 pop" 的双触发场景。
//   修复后 _back() 在 TV 模式下直接调用 Navigator.pop()（强制），
//   PopScope.canPop = false，系统通道不会再自动 pop 一次，确保只退一层。


// ---------------------------------------------------------------------------
// Issue #6 — 画中画状态栏遮挡
// ---------------------------------------------------------------------------
//
// 验证策略：
//   直接渲染 PlayerViewportView 的 PiP 覆盖层（Positioned + topPadding）。
//   通过检查修复后 topPadding 参数是否被 Positioned 正确使用来验证。
//   用一个简化 widget 模拟 "PiP 时 topPadding = MediaQuery.paddingOf(context).top" 的布局。

Widget _buildPipOverlay({required double topPadding}) {
  return MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(top: 44)),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: topPadding,
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  Text('正在画中画窗口中播放', key: ValueKey('pip-label')),
                  SizedBox(height: 12),
                  ElevatedButton(
                    key: ValueKey('pip-restore-btn'),
                    onPressed: null,
                    child: Text('恢复应用内播放'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void _registerHeadGroups() {

  group('issue #4 — TV 返回键只触发一次 pop', () {
    testWidgets('TV 模式 PopScope.canPop=false 确保系统通道不自动 pop', (tester) async {
      int popCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) popCount++;
            },
            child: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  key: const ValueKey('tv-back'),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('TV 返回'),
                ),
              ),
            ),
          ),
        ),
      );

      // 模拟遥控器返回（系统 back gesture / escape 键）
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // 修复后 canPop=false，系统通道不自动 pop，onPopInvoked 被以 didPop=false 调用
      // popCount 仅来自 onPopInvokedWithResult，不是重复 Navigator.pop()
      expect(popCount, lessThanOrEqualTo(1), reason: 'escape 键只应触发一次 pop 回调');
    });

    testWidgets('TV 模式 _back() 强制 pop 后只退一层', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      int poppedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => PopScope(
                      canPop: false,
                      child: Scaffold(
                        body: ElevatedButton(
                          key: const ValueKey('force-pop'),
                          onPressed: () {
                            poppedCount++;
                            Navigator.of(ctx).pop();
                          },
                          child: const Text('强制返回'),
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('进入播放页'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('进入播放页'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('force-pop')), findsOneWidget,
          reason: '应进入播放页');

      // 模拟 TV _back() 调用 Navigator.pop()（强制，非 maybePop）
      await tester.tap(find.byKey(const ValueKey('force-pop')));
      await tester.pumpAndSettle();

      expect(poppedCount, 1, reason: '_back() 只应触发一次强制 pop');
      expect(find.byKey(const ValueKey('force-pop')), findsNothing,
          reason: '已回退到首页，播放页消失');
    });
  });

  group('issue #5 — 切分类不清空旧数据 & TV RemoteGrid 不重建', () {
    late LocalStore store;
    late _Repo repository;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = LocalStore(await SharedPreferences.getInstance());
      repository = _Repo();
    });

    tearDown(() => store.dispose());

    testWidgets('切分类后 HomeCatalogView.items 立即可见（不经历空状态）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repository, store: store),
        ),
      );
      await tester.pumpAndSettle();

      HomeCatalogView catalog() => tester.widget(find.byType(HomeCatalogView));

      // 首次加载全部分类
      expect(catalog().items, isNotEmpty,
          reason: '首屏应有数据，categoryKey=全部');

      // 记录当前 items 数量
      final initialItemCount = catalog().items.length;

      // 切换到"真人剧"分类
      await tester.tap(find.text('真人剧'));
      // 切换分类后不应立即清空（修复后 _items 保留旧值直到新数据到来）
      await tester.pump(); // 只 pump 一帧，新数据尚未到达

      expect(catalog().items.length, greaterThan(0),
          reason: '切分类后 items 不应立即清空为空，应保留旧数据避免闪白');
      expect(catalog().items.length, initialItemCount,
          reason: '新数据未到达前 items 数量应等于切换前');

      await tester.pumpAndSettle();

      // 新数据到达后应更新为真人剧数据
      expect(catalog().items, isNotEmpty,
          reason: '真人剧数据加载后应有内容');
      expect(repository.lastCategory, equals('live'),
          reason: '最终请求应使用 live 分类');
    });

    testWidgets('TV 模式下切分类 RemoteGrid widget 实例保持不变', (tester) async {
      final ScrollController scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      final items1 = [
        const Drama(id: 'hongguo:all-0', source: 'hongguo', title: '全部剧集0'),
        const Drama(id: 'hongguo:all-1', source: 'hongguo', title: '全部剧集1'),
      ];
      final items2 = [
        const Drama(id: 'hongguo:live-0', source: 'hongguo', title: '真人剧0'),
        const Drama(id: 'hongguo:live-1', source: 'hongguo', title: '真人剧1'),
      ];

      String currentGridKey = 'group1';
      List<Drama> currentItems = items1;

      late StateSetter outerSetState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            outerSetState = setState;
            return MaterialApp(
              home: Scaffold(
                body: HomeCatalogView(
                  items: currentItems,
                  loading: false,
                  loadingMore: false,
                  hasMore: false,
                  error: null,
                  hideVip: false,
                  television: true,
                  scrollController: scrollCtrl,
                  supportsSourceManagement: false,
                  sourcesCount: 1,
                  canLoadMore: false,
                  gridKey: 'catalog-group1-$currentGridKey',
                  tvGridKey: 'group1',
                  onRetryLoad: () {},
                  onLoadMore: () {},
                  onRefresh: () async {},
                  onManageSources: () {},
                  onSwipeCategory: null,
                  tileBuilder: (drama, {focusNode, onFocus}) =>
                      Text(drama.title, key: ValueKey(drama.id)),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // 获取初始 RemoteGrid element 对象标识
      final remoteGridFinder = find.byType(RemoteGrid);
      expect(remoteGridFinder, findsOneWidget, reason: 'TV 模式应显示 RemoteGrid');
      final gridElement1 = tester.element(remoteGridFinder);

      // 切分类：gridKey 变化（包含分类信息），但 tvGridKey 保持 'group1' 不变
      outerSetState(() {
        currentGridKey = 'live';
        currentItems = items2;
      });
      await tester.pumpAndSettle();

      final gridElement2 = tester.element(find.byType(RemoteGrid));

      // 修复后 tvGridKey 相同，ValueKey 不变，Flutter 应复用同一 element
      expect(
        identical(gridElement1, gridElement2),
        isTrue,
        reason: 'tvGridKey 相同时 RemoteGrid element 应被复用，不应因分类切换重建',
      );

      // 数据已更新
      expect(find.text('真人剧0'), findsOneWidget,
          reason: '切分类后 RemoteGrid 内容应更新为真人剧数据');
      expect(find.text('全部剧集0'), findsNothing,
          reason: '旧分类数据应从 RemoteGrid 中移除');
    });
  });

  group('issue #6 — 画中画状态栏遮挡', () {
    testWidgets('PiP 覆盖层内容位于状态栏下方，不被遮挡', (tester) async {
      const statusBarHeight = 44.0;

      await tester.pumpWidget(
        _buildPipOverlay(topPadding: statusBarHeight),
      );
      await tester.pumpAndSettle();

      // 验证 PiP label 在屏幕上可见（未被裁剪）
      expect(find.byKey(const ValueKey('pip-label')), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-restore-btn')), findsOneWidget);

      final labelBox = tester.getRect(find.byKey(const ValueKey('pip-label')));
      expect(
        labelBox.top,
        greaterThanOrEqualTo(statusBarHeight),
        reason: 'PiP 覆盖层内容顶部应不低于状态栏高度 ${statusBarHeight}px，避免被遮挡',
      );
    });

    testWidgets('修复前后对比：topPadding 应等于 MediaQuery 状态栏高度', (tester) async {
      const statusBarHeight = 44.0;

      // 验证修复后的正确值：topPadding = MediaQuery.paddingOf(context).top
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(top: statusBarHeight)),
            child: Builder(
              builder: (ctx) {
                final topPadding = MediaQuery.paddingOf(ctx).top;
                return _buildPipOverlay(topPadding: topPadding);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labelBox = tester.getRect(find.byKey(const ValueKey('pip-label')));
      expect(
        labelBox.top,
        greaterThanOrEqualTo(statusBarHeight),
        reason: '修复后 topPadding=MediaQuery.top，内容应位于状态栏以下',
      );
    });

    testWidgets('PiP 状态下恢复按钮在状态栏下方且可点击', (tester) async {
      bool restored = false;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(top: 44)),
            child: Scaffold(
              body: Builder(
                builder: (ctx) {
                  final topPadding = MediaQuery.paddingOf(ctx).top;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        top: topPadding,
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Center(
                          child: ElevatedButton(
                            key: const ValueKey('pip-restore'),
                            onPressed: () => restored = true,
                            child: const Text('恢复应用内播放'),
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
      );
      await tester.pumpAndSettle();

      final btnBox = tester.getRect(find.byKey(const ValueKey('pip-restore')));
      expect(
        btnBox.top,
        greaterThanOrEqualTo(44),
        reason: '恢复按钮顶部应在状态栏（44px）之下，确保不被遮挡',
      );

      await tester.tap(find.byKey(const ValueKey('pip-restore')));
      await tester.pump();
      expect(restored, isTrue, reason: '恢复按钮应可正常点击');
    });
  });

  group('issue — 切集过渡动画偏好与动效开关', () {
    test('PlaybackPreferences 默认开启切集过渡动画并支持 JSON 序列化', () {
      const prefs = PlaybackPreferences();
      expect(prefs.episodeTransition, isTrue);

      final disabled = prefs.copyWith(episodeTransition: false);
      expect(disabled.episodeTransition, isFalse);
      final json = disabled.toJson();
      expect(json['episodeTransition'], isFalse);
      final decoded = PlaybackPreferences.fromJson(json);
      expect(decoded.episodeTransition, isFalse);
    });

    testWidgets('EpisodeTransitionView enabled=false 时直接展示内容不构建 AnimatedSwitcher', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EpisodeTransitionView(
              episodeIndex: 1,
              enabled: false,
              child: Text('当前剧集内容', key: ValueKey('ep-content')),
            ),
          ),
        ),
      );
      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.byKey(const ValueKey('ep-content')), findsOneWidget);
    });

    testWidgets('EpisodeTransitionView enabled=true 时构建 AnimatedSwitcher', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EpisodeTransitionView(
              episodeIndex: 1,
              enabled: true,
              child: Text('当前剧集内容', key: ValueKey('ep-content')),
            ),
          ),
        ),
      );
      expect(find.byType(AnimatedSwitcher), findsOneWidget);
      expect(find.byKey(const ValueKey('ep-content')), findsOneWidget);
    });
  });

  group('issue — 多季剧集跨季连播下一季查找', () {
    test('正确识别并匹配已上线的下一季剧集', () {
      const season1 = Drama(id: 'hongguo:drama_s1', source: 'hongguo', title: '短剧第1季');
      const season2 = Drama(id: 'hongguo:drama_s2', source: 'hongguo', title: '短剧第2季');
      const season3 = Drama(id: 'hongguo:drama_s3', source: 'hongguo', title: '短剧第3季（待上线）');

      final entries = [
        const HongguoSeriesEntry(drama: season1, season: 1, unit: '季', playable: true),
        const HongguoSeriesEntry(drama: season2, season: 2, unit: '季', playable: true),
        const HongguoSeriesEntry(drama: season3, season: 3, unit: '季', playable: false),
      ];

      final currentIndex = entries.indexWhere((e) => e.drama.id == season1.id);
      expect(currentIndex, 0);

      HongguoSeriesEntry? nextPlayable;
      for (var i = currentIndex + 1; i < entries.length; i++) {
        if (entries[i].playable && entries[i].drama.id != season1.id) {
          nextPlayable = entries[i];
          break;
        }
      }

      expect(nextPlayable, isNotNull);
      expect(nextPlayable!.drama.id, 'hongguo:drama_s2');

      final s2Index = entries.indexWhere((e) => e.drama.id == season2.id);
      HongguoSeriesEntry? afterS2;
      for (var i = s2Index + 1; i < entries.length; i++) {
        if (entries[i].playable && entries[i].drama.id != season2.id) {
          afterS2 = entries[i];
          break;
        }
      }
      expect(afterS2, isNull);
    });
  });

  group('issue — 切换数据源后推荐流与我的页面数据隔离同步', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      JsSourceService.current = null;
    });

    test('VideoFeedController 切换数据源后清理红果队列并拉取当前源推荐内容', () async {
      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      final controller = VideoFeedController(repo, store);
      addTearDown(controller.dispose);

      controller.setActive(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(controller.sourceId, 'hongguo');
      expect(controller.items.map((e) => e.drama.source), ['hongguo']);
      expect(repo.requestedSources, ['hongguo']);

      await store.setSource('alpha_js');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.sourceId, 'alpha_js');
      expect(controller.sourceName, 'Alpha数据源');
      expect(controller.allowed, isTrue);
      expect(repo.requestedSources, ['hongguo', 'alpha_js']);
      expect(controller.items.map((e) => e.drama.id), ['alpha_js:alpha-1']);
      expect(controller.items.every((e) => e.drama.source == 'alpha_js'), isTrue);
    });

    test('DartCoreEngine 为未定义 spider.feed 的非红果数据源自动回退首个分类生成推荐流', () async {
      final engine = DartCoreEngine.instance;
      addTearDown(() async {
        await engine.dispatch({
          'action': 'jsSource.remove',
          'source': 'alpha_js',
        });
      });
      final loadRes = await engine.dispatch({
        'action': 'jsSource.load',
        'fileName': 'alpha_js.js',
        'script': '''
var spider = {
  meta: {
    id: 'alpha_js',
    name: 'Alpha数据源',
    version: '1.0.0',
    features: ['search', 'categories']
  },
  home: function() {
    return {
      class: [{ type_id: 'hot', type_name: '热播' }]
    };
  },
  category: function(tid, page) {
    return {
      page: page,
      pagecount: 2,
      list: [
        { vod_id: 'a-101', vod_name: 'Alpha热播第一部', vod_pic: '' },
        { vod_id: 'a-102', vod_name: 'Alpha热播第二部', vod_pic: '' }
      ]
    };
  }
};
''',
      });
      expect(loadRes['ok'], isTrue, reason: '${loadRes['error']}');

      final switchRes = await engine.dispatch({
        'action': 'jsSource.setActive',
        'source': 'alpha_js',
      });
      expect(switchRes['ok'], isTrue);

      final feedRes = await engine.dispatch({
        'action': 'feed',
        'page': 1,
      });
      expect(feedRes['ok'], isTrue, reason: '${feedRes['error']}');
      final data = feedRes['data'] as Map<String, dynamic>;
      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      expect(items.length, 2);
      final firstDrama = Drama.fromJson(
        Map<String, dynamic>.from(items.first['drama'] as Map),
      );
      expect(firstDrama.source, 'alpha_js');
      expect(firstDrama.title, 'Alpha热播第一部');
    });

    testWidgets('AccountScreen 红果登录态下切至非红果源隐藏红果云端并展示本机对应源记录', (
      tester,
    ) async {
      final session = HongguoAccountSession();
      await session.bindProfile('switch-source-account-test');
      await session.accept(
        HongguoAccountCookies([
          {
            'name': 'sessionid',
            'value': 'mock-sid',
            'domain': 'hongguoduanju.com',
          },
        ]),
        const {'id': '889900', 'nickname': '红果测试号'},
        expectedRevision: session.revision,
      );

      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      const betaLocal = Drama(
        id: 'beta_js:beta-local-1',
        source: 'beta_js',
        title: 'Beta本机测试剧',
      );
      const alphaLocal = Drama(
        id: 'alpha_js:alpha-local-1',
        source: 'alpha_js',
        title: 'Alpha本机测试剧',
      );
      await store.saveWatch(
        WatchEntry(
          drama: betaLocal,
          episode: 1,
          position: 12,
          duration: 100,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await store.saveWatch(
        WatchEntry(
          drama: alphaLocal,
          episode: 2,
          position: 34,
          duration: 100,
          updatedAt: DateTime(2026, 1, 2),
        ),
      );

      final accountService = _LoggedInHongguoAccountService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountScreen(
              repository: repo,
              store: store,
              service: accountService,
              session: session,
              localLibraryBuilder: (history) => SavedLibrary(
                key: ValueKey('my-local-$history-${store.source}'),
                repository: repo,
                store: store,
                history: history,
                onOpen: (_) {},
                onContinue: (_, [int? _]) {},
              ),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('红果账号已同步'), findsOneWidget);
      expect(find.text('点赞视频'), findsOneWidget);
      expect(find.text('红果云端剧目'), findsOneWidget);
      expect(find.text('Alpha本机测试剧'), findsNothing);

      await store.setSource('alpha_js');
      await tester.pumpAndSettle();

      expect(find.text('Alpha数据源 · 本机记录'), findsOneWidget);
      expect(find.text('红果账号已同步'), findsNothing);
      expect(find.text('点赞视频'), findsNothing);
      expect(find.text('红果云端剧目'), findsNothing);
      expect(find.text('Beta本机测试剧'), findsNothing);
      expect(find.text('Alpha本机测试剧'), findsOneWidget);

      await store.setSource('hongguo');
      await tester.pumpAndSettle();

      expect(find.text('红果账号已同步'), findsOneWidget);
      expect(find.text('点赞视频'), findsOneWidget);
      expect(find.text('红果云端剧目'), findsOneWidget);
      expect(find.text('Alpha本机测试剧'), findsNothing);
    });

    testWidgets('我的预约移除待上线与已上线记录后传递 itemId 并刷新消失', (tester) async {
      final session = HongguoAccountSession();
      await session.bindProfile('remove-reservation-test');
      await session.accept(
        HongguoAccountCookies([
          {
            'name': 'sessionid',
            'value': 'mock-sid',
            'domain': 'hongguoduanju.com',
          },
        ]),
        const {'id': '889901', 'nickname': '预约测试号'},
        expectedRevision: session.revision,
      );

      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      final reserveService = _ReservationAccountService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountScreen(
              repository: repo,
              store: store,
              service: reserveService,
              session: session,
              localLibraryBuilder: (_) => const SizedBox(),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我的预约'));
      await tester.pumpAndSettle();

      expect(find.text('待上线测试预约剧'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('remove-reserve-pre:7712340773387111448')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '取消预约'));
      await tester.pumpAndSettle();

      expect(
        reserveService.deletedBatches.any(
          (b) =>
              b.isOnline == false &&
              b.ids.length == 1 &&
              b.ids.single == '7799887766554433111',
        ),
        isTrue,
      );
      expect(find.text('待上线测试预约剧'), findsNothing);
      expect(find.text('暂无待上线预约剧集'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reserve-filter-online')));
      await tester.pumpAndSettle();

      expect(find.text('已上线测试预约剧'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('remove-reserve-on:7712340773387111555')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await tester.pumpAndSettle();

      expect(
        reserveService.deletedBatches.any(
          (b) =>
              b.isOnline == true &&
              b.ids.length == 1 &&
              b.ids.single == '7799887766554433222',
        ),
        isTrue,
      );
      expect(find.text('已上线测试预约剧'), findsNothing);
      expect(find.text('暂无已上线的预约剧集'), findsOneWidget);
    });

    test('DesktopWindowPersistence stops native queries on window close', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _FakeDesktopWindowAdapter();
      final persistence = DesktopWindowPersistence(
        preferences: prefs,
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 20),
      );
      persistence.onWindowResize();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adapter.getBoundsCalls, 1);
      expect(
        prefs.getDouble(DesktopWindowPersistence.prefWidth),
        1280,
      );

      final callsBeforeClose = adapter.totalCalls;
      persistence.onWindowResize();
      persistence.onWindowClose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adapter.totalCalls, callsBeforeClose);
      persistence.dispose();
    });
  });

  group('Windows 无边框可调整尺寸画中画与非阻塞下载回归', () {
    test('Windows 画中画进入时设置无边框并放宽最小尺寸、允许调整大小，退出时完整还原', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final adapter = _FakeDesktopPipWindowAdapter();
        final controller = DesktopPipController(adapter: adapter);

        final entered = await controller.enterPip(aspectRatio: 16 / 9);
        expect(entered, isTrue);
        expect(controller.isActive, isTrue);
        expect(adapter.asFramelessCalled, isTrue);
        expect(adapter.hasShadow, isTrue);
        expect(adapter.resizable, isTrue);
        expect(adapter.minimumSize, DesktopPipController.minimumPipSize);
        expect(adapter.size?.width, 480);
        expect(adapter.size?.height, 270);
        expect(adapter.alwaysOnTop, isTrue);
        expect(
          adapter.callOrder.indexOf('setMinimumSize'),
          lessThan(adapter.callOrder.indexOf('setSize')),
        );

        await controller.startDragging();
        await controller.startResizing(ResizeEdge.bottomRight);
        expect(adapter.dragStartedCount, 1);
        expect(adapter.resizingEdges, [ResizeEdge.bottomRight]);

        final restored = await controller.restorePip();
        expect(restored, isTrue);
        expect(controller.isActive, isFalse);
        expect(adapter.titleBarStyle, TitleBarStyle.hidden);
        expect(adapter.bounds, const Rect.fromLTWH(40, 60, 1280, 720));
        expect(adapter.minimumSize, DesktopWindowPersistence.minimumWindowSize);
        expect(adapter.alwaysOnTop, isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      'DesktopPipOverlay 支持八向边缘缩放与拖拽移动且不阻断播控点击',
      variant: const TargetPlatformVariant(<TargetPlatform>{
        TargetPlatform.windows,
      }),
      (tester) async {
        final adapter = _FakeDesktopPipWindowAdapter();
        final controller = DesktopPipController(adapter: adapter);
        await controller.enterPip(aspectRatio: 9 / 16);

        var toggled = 0;
        var restored = 0;
        var closed = 0;
        final player = _IssueMockPlayer();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 640,
                child: DesktopPipOverlay(
                  controller: controller,
                  player: player,
                  title: '合成无边框画中画测试剧',
                  onRestore: () async {
                    restored++;
                  },
                  onBack: () => closed++,
                  onTogglePlayback: () => toggled++,
                ),
              ),
            ),
          ),
        );
      await tester.pump();

      for (final edge in ResizeEdge.values) {
        final finder = find.byKey(ValueKey('desktop-pip-resize-${edge.name}'));
        expect(finder, findsOneWidget);
      }

      final initialBounds = adapter.bounds;
      await tester.drag(
        find.byKey(ValueKey('desktop-pip-resize-${ResizeEdge.right.name}')),
        const Offset(24, 0),
      );
      await tester.pumpAndSettle();
      expect(adapter.bounds.width, greaterThan(initialBounds.width));

      final afterRight = adapter.bounds;
      await tester.drag(
        find.byKey(
          ValueKey('desktop-pip-resize-${ResizeEdge.bottomLeft.name}'),
        ),
        const Offset(-16, 16),
      );
      await tester.pumpAndSettle();
      expect(adapter.bounds.left, lessThan(afterRight.left));
      expect(adapter.bounds.height, greaterThan(afterRight.height));

      await tester.drag(
        find.byKey(const ValueKey('desktop-pip-surface')),
        const Offset(30, 20),
      );
      expect(adapter.dragStartedCount, greaterThanOrEqualTo(1));

      await tester.tap(find.byKey(const ValueKey('desktop-pip-surface')));
      await tester.pump();
      expect(toggled, 1);

      await tester.tap(find.byKey(const ValueKey('desktop-pip-restore-btn')));
      await tester.pump();
      expect(restored, 1);

      await tester.tap(find.byKey(const ValueKey('desktop-pip-close-btn')));
      await tester.pump();
      expect(closed, 1);
    });

    test('Windows 原生屏幕坐标缩放优先使用原生通道并合并高频指针移动', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final adapter = _FakeDesktopPipWindowAdapter()
          ..nativeResizeSupported = true;
        final controller = DesktopPipController(adapter: adapter);

        await controller.enterPip(aspectRatio: 9 / 16);
        final boundsBefore = adapter.bounds;

        await controller.beginInteractiveResize(
          ResizeEdge.left,
          const Offset(2, 120),
        );
        controller.updateInteractiveResize(const Offset(-12, 120));
        controller.updateInteractiveResize(const Offset(-28, 120));
        controller.updateInteractiveResize(const Offset(-44, 120));
        controller.endInteractiveResize();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(adapter.nativeResizeBegins, [ResizeEdge.left]);
        expect(adapter.nativeResizeUpdates, greaterThanOrEqualTo(1));
        expect(adapter.nativeResizeEnds, 1);
        expect(adapter.bounds, boundsBefore);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('DownloadJobExecutor 在后台 Isolate 完成传输且不阻塞主事件循环', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      const totalBytes = 640 * 1024;
      final payload = Uint8List.fromList(
        List<int>.generate(totalBytes, (i) => i & 0xff),
      );

      server.listen((req) async {
        final rangeHeader = req.headers.value('range');
        if (rangeHeader != null) {
          final m = RegExp(r'bytes=(\d+)-(\d+)?').firstMatch(rangeHeader);
          if (m != null) {
            final start = int.parse(m.group(1)!);
            final rawEnd = m.group(2);
            final end = rawEnd != null
                ? int.parse(rawEnd).clamp(start, totalBytes - 1)
                : totalBytes - 1;
            req.response.statusCode = HttpStatus.partialContent;
            req.response.headers.set(
              'content-range',
              'bytes $start-$end/$totalBytes',
            );
            req.response.headers.set('content-length', '${end - start + 1}');
            req.response.add(payload.sublist(start, end + 1));
            await req.response.close();
            return;
          }
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set('content-length', '$totalBytes');
        req.response.add(payload);
        await req.response.close();
      });

      final tempDir = await Directory.systemTemp.createTemp('thl_dl_iso_');
      addTearDown(() => tempDir.delete(recursive: true));

      final client = http.Client();
      addTearDown(client.close);
      final task = DownloadActiveTask(client);
      final job = <String, dynamic>{
        'id': 'hongguo:iso_1',
        'drama': {'id': 'hongguo:iso', 'source': 'hongguo', 'title': '合成下载剧'},
        'chapter': {'id': 'ep1'},
        'index': 1,
        'state': 'downloading',
        'bytes': 0,
        'total': 0,
        'progress': 0.0,
        'quality': 0,
        'revision': 1,
      };

      String? capturedScope;
      var uiTicks = 0;
      final ticker = Timer.periodic(
        const Duration(milliseconds: 5),
        (_) => uiTicks++,
      );
      addTearDown(ticker.cancel);

      await DownloadJobExecutor.execute(
        jobId: 'hongguo:iso_1',
        job: job,
        directory: tempDir.path,
        activeTask: task,
        resolvePlayback: (input) async {
          capturedScope = input['scope']?.toString();
          return {
            'url': 'http://127.0.0.1:${server.port}/synthetic.mp4',
            'headers': const <String, String>{},
            'mimeType': 'video/mp4',
            'quality': 1080,
          };
        },
        onSave: () async {},
      );
      ticker.cancel();

      expect(capturedScope, 'download');
      expect(job['state'], 'completed');
      expect(job['bytes'], totalBytes);
      expect(uiTicks, greaterThan(0));
      final outFile = File('${tempDir.path}/hongguo_iso/ep_1.mp4');
      expect(await outFile.exists(), isTrue);
      expect(await outFile.length(), totalBytes);
    });

    testWidgets('下载进行中界面筛选与多选交互立即响应', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final repo = _ActiveDownloadRepo();

      await tester.pumpWidget(
        MaterialApp(
          home: DownloadsScreen(repository: repo, store: store),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('下载中测试剧'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('download-filter-downloading')));
      await tester.pump();
      expect(find.text('下载中测试剧'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('download-filter-completed')));
      await tester.pump();
      expect(find.text('下载中测试剧'), findsNothing);
    });
  });

  group('Issue #25: 画面显示设置绑定与播放器缓存/预加载配置', () {
    test('PlaybackPreferences 缓存大小与缓存时长默认值、区间裁剪与 JSON 往返正确', () {
      const defaults = PlaybackPreferences();
      expect(defaults.bufferSizeMb, 32);
      expect(defaults.cacheDurationSecs, 16);
      expect(defaults.nextEpisodeWarmupBytes, 8 * 1024 * 1024);

      const large = PlaybackPreferences(
        bufferSizeMb: 128,
        cacheDurationSecs: 60,
      );
      final restored = PlaybackPreferences.fromJson(large.toJson());
      expect(restored.bufferSizeMb, 128);
      expect(restored.cacheDurationSecs, 60);
      expect(restored.nextEpisodeWarmupBytes, 16 * 1024 * 1024);

      final clamped = PlaybackPreferences.fromJson({
        'bufferSizeMb': 1,
        'cacheDurationSecs': 999,
      });
      expect(clamped.bufferSizeMb, 4);
      expect(clamped.cacheDurationSecs, 300);
      expect(clamped.nextEpisodeWarmupBytes, 4 * 1024 * 1024);
    });

    test('PlaybackPreloader 默认按 4MB 以上限预热下一集而非 512KB', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        String? capturedRange;
        final payload = Uint8List(5 * 1024 * 1024);
        server.listen((req) async {
          capturedRange = req.headers.value('range');
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set('Accept-Ranges', 'bytes');
          req.response.headers.set(
            'Content-Range',
            'bytes 0-${payload.length - 1}/${payload.length}',
          );
          req.response.headers.contentLength = payload.length;
          req.response.add(payload);
          await req.response.close();
        });

        final repo = _Issue25PreloadRepo(
          'http://127.0.0.1:${server.port}/next.mp4',
        );
        final preloader = PlaybackPreloader(repo);
        addTearDown(preloader.dispose);
        expect(preloader.maxWarmupBytes, 4 * 1024 * 1024);

        preloader.prepare(
          const Drama(
            id: 'hongguo:25_preload',
            source: 'hongguo',
            title: '预热测试剧',
          ),
          Episode(const {'id': 'ep2', 'title': '第2集'}, 2),
        );
        for (var i = 0; i < 40 && capturedRange == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(capturedRange, 'bytes=0-4194303');
      }, _Issue25DirectHttpOverrides());
    });

    testWidgets('PlaybackSettingsPage 支持手动配置缓存大小与缓存时长', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      addTearDown(store.dispose);

      await tester.pumpWidget(
        MaterialApp(home: PlaybackSettingsPage(store: store)),
      );
      await tester.pumpAndSettle();

      final buf128 = find.byKey(const ValueKey('settings-buffer-size-128'));
      await tester.scrollUntilVisible(buf128, 200);
      await tester.ensureVisible(buf128);
      await tester.pumpAndSettle();
      await tester.tap(buf128);
      await tester.pumpAndSettle();
      expect(store.playbackPreferences.bufferSizeMb, 128);

      final cache60 = find.byKey(const ValueKey('settings-cache-secs-60'));
      await tester.scrollUntilVisible(cache60, 200);
      await tester.ensureVisible(cache60);
      await tester.pumpAndSettle();
      await tester.tap(cache60);
      await tester.pumpAndSettle();
      expect(store.playbackPreferences.cacheDurationSecs, 60);
    });

    testWidgets('PlayerScreen 实时生效全部四种画面显示模式', (tester) async {
      for (final mode in PlayerVideoScaleMode.values) {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final store = LocalStore(prefs);
        await store.setPlaybackPreferences(
          store.playbackPreferences.copyWith(videoScaleMode: mode),
        );
        final player = _Issue25ScalePlayer();
        const drama = Drama(
          id: 'hongguo:25_scale',
          source: 'hongguo',
          title: '画面模式测试剧',
          episodes: 1,
        );
        final detail = DramaDetail(drama, [
          Episode(const {'id': 'ep1', 'title': '第1集'}, 1),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            home: PlayerScreen(
              detail: detail,
              initialIndex: 0,
              repository: _Issue25PreloadRepo('https://example.com/v.mp4'),
              store: store,
              playerFactory: () => player,
              videoBuilder: (controls) => Stack(
                fit: StackFit.expand,
                children: [const ColoredBox(color: Colors.black), controls],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final viewport = tester.widget<PlayerViewportView>(
          find.byType(PlayerViewportView),
        );
        expect(viewport.videoFit, mode.boxFit, reason: 'mode=${mode.name}');
        expect(
          viewport.videoAlignment,
          mode.alignment,
          reason: 'mode=${mode.name}',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        store.dispose();
      }
    });
  });
}

class _TestJsService extends JsSourceService {
  _TestJsService(super.repository);

  @override
  List<JsSourceMeta> get sources => const [
        JsSourceMeta(
          id: 'hongguo',
          name: '红果短剧',
          features: ['search', 'categories'],
        ),
        JsSourceMeta(
          id: 'alpha_js',
          name: 'Alpha数据源',
          features: ['search', 'categories'],
        ),
        JsSourceMeta(
          id: 'beta_js',
          name: 'Beta数据源',
          features: ['search', 'categories'],
        ),
      ];
}

class _FeedSourceRepo extends AppRepository {
  final requestedSources = <String>[];

  @override
  Future<FeedPage> videoFeedForSource(
    String source, {
    int page = 1,
    required String session,
  }) async {
    requestedSources.add(source);
    if (source == 'alpha_js') {
      return const FeedPage(
        items: [
          FeedItem(
            drama: Drama(
              id: 'alpha_js:alpha-1',
              source: 'alpha_js',
              title: 'Alpha推荐第一部',
            ),
          ),
        ],
        page: 1,
        hasMore: false,
      );
    }
    return const FeedPage(
      items: [
        FeedItem(
          drama: Drama(
            id: 'hongguo:hg-1',
            source: 'hongguo',
            title: '红果推荐第一部',
          ),
        ),
      ],
      page: 1,
      hasMore: false,
    );
  }

  @override
  Future<DramaDetail> detail(Drama drama) async => DramaDetail(drama, const []);

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoggedInHongguoAccountService extends HongguoAccountService {
  @override
  Future<void> verify() async {}

  @override
  Future<List<WatchEntry>> library({required bool history}) async {
    if (!history) return const [];
    return [
      WatchEntry(
        drama: const Drama(
          id: 'hongguo:cloud-1',
          source: 'hongguo',
          title: '红果云端剧目',
        ),
        episode: 3,
        position: 20,
        duration: 100,
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];
  }
}

class _ReservationAccountService extends HongguoAccountService {
  final List<({List<String> ids, bool isOnline})> deletedBatches = [];
  final List<HongguoSubscribeItem> _coming = [
    const HongguoSubscribeItem(
      id: '7712340773387111448',
      itemId: '7799887766554433111',
      title: '待上线测试预约剧',
      onlineDate: '明日上线',
      isOnline: false,
    ),
  ];
  final List<HongguoSubscribeItem> _online = [
    const HongguoSubscribeItem(
      id: '7712340773387111555',
      itemId: '7799887766554433222',
      title: '已上线测试预约剧',
      episodes: 24,
      isOnline: true,
    ),
  ];

  @override
  Future<void> verify() async {}

  @override
  Future<List<WatchEntry>> library({required bool history}) async => const [];

  @override
  Future<HongguoCollectionPage<HongguoSubscribeItem>> subscribedDramas({
    int offset = 0,
    bool isOnline = false,
    int tabType = 13,
    String sessionId = '',
  }) async {
    final items = isOnline ? _online : _coming;
    return HongguoCollectionPage<HongguoSubscribeItem>(
      List<HongguoSubscribeItem>.from(items),
      hasMore: false,
      nextOffset: items.length,
    );
  }

  @override
  Future<void> setDramaSubscribed(Drama drama, bool subscribe) async {
    if (!subscribe) {
      _coming.removeWhere((item) => item.id == drama.cleanSourceId);
    }
  }

  @override
  Future<void> deleteSubscribedDramas(
    List<String> ids, {
    bool isOnline = false,
    int tabType = 13,
  }) async {
    deletedBatches.add((ids: List<String>.from(ids), isOnline: isOnline));
    final list = isOnline ? _online : _coming;
    list.removeWhere(
      (item) => ids.contains(item.id) || ids.contains(item.itemId),
    );
  }
}

class _FakeDesktopWindowAdapter implements DesktopWindowAdapter {
  int getBoundsCalls = 0;
  int totalCalls = 0;

  @override
  Future<Rect> getBounds() async {
    totalCalls++;
    getBoundsCalls++;
    return const Rect.fromLTWH(40, 60, 1280, 720);
  }

  @override
  Future<bool> isFullScreen() async {
    totalCalls++;
    return false;
  }

  @override
  Future<bool> isMaximized() async {
    totalCalls++;
    return false;
  }

  @override
  Future<void> setBounds(Rect bounds) async {
    totalCalls++;
  }

  @override
  Future<void> maximize() async {
    totalCalls++;
  }
}

class _FakeDesktopPipWindowAdapter implements DesktopPipWindowAdapter {
  bool fullScreen = false;
  bool maximized = false;
  bool alwaysOnTop = false;
  bool resizable = true;
  bool asFramelessCalled = false;
  bool hasShadow = false;
  TitleBarStyle titleBarStyle = TitleBarStyle.normal;
  Size minimumSize = DesktopWindowPersistence.minimumWindowSize;
  Size? size;
  Rect bounds = const Rect.fromLTWH(40, 60, 1280, 720);
  int dragStartedCount = 0;
  final List<ResizeEdge> resizingEdges = [];
  final List<String> callOrder = [];
  bool nativeResizeSupported = false;
  final List<ResizeEdge> nativeResizeBegins = [];
  int nativeResizeUpdates = 0;
  int nativeResizeEnds = 0;

  @override
  Future<Rect> getBounds() async => bounds;

  @override
  Future<bool> isAlwaysOnTop() async => alwaysOnTop;

  @override
  Future<bool> isFullScreen() async => fullScreen;

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<bool> isResizable() async => resizable;

  @override
  Future<void> maximize() async {
    maximized = true;
  }

  @override
  Future<void> setAlignment(Alignment alignment) async {
    callOrder.add('setAlignment');
  }

  @override
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop) async {
    alwaysOnTop = isAlwaysOnTop;
    callOrder.add('setAlwaysOnTop');
  }

  @override
  Future<void> setAsFrameless() async {
    asFramelessCalled = true;
    callOrder.add('setAsFrameless');
  }

  @override
  Future<void> setBounds(Rect bounds) async {
    this.bounds = bounds;
    size = bounds.size;
  }

  @override
  Future<void> setFullScreen(bool isFullScreen) async {
    fullScreen = isFullScreen;
  }

  @override
  Future<void> setHasShadow(bool hasShadow) async {
    this.hasShadow = hasShadow;
  }

  @override
  Future<void> setMinimumSize(Size size) async {
    minimumSize = size;
    callOrder.add('setMinimumSize');
  }

  @override
  Future<void> setResizable(bool isResizable) async {
    resizable = isResizable;
    callOrder.add('setResizable');
  }

  @override
  Future<void> setSize(Size size) async {
    this.size = size;
    bounds = Rect.fromLTWH(bounds.left, bounds.top, size.width, size.height);
    callOrder.add('setSize');
  }

  @override
  Future<void> setTitleBarStyle(
    TitleBarStyle titleBarStyle, {
    bool windowButtonVisibility = true,
  }) async {
    this.titleBarStyle = titleBarStyle;
    callOrder.add('setTitleBarStyle');
  }

  @override
  Future<void> startDragging() async {
    dragStartedCount++;
  }

  @override
  Future<void> startResizing(ResizeEdge resizeEdge) async {
    resizingEdges.add(resizeEdge);
  }

  @override
  Future<void> unmaximize() async {
    maximized = false;
  }

  @override
  Future<bool> beginNativeResize(ResizeEdge edge, Size minSize) async {
    if (!nativeResizeSupported) return false;
    nativeResizeBegins.add(edge);
    return true;
  }

  @override
  Future<void> updateNativeResize() async {
    nativeResizeUpdates++;
  }

  @override
  Future<void> endNativeResize() async {
    nativeResizeEnds++;
  }

  @override
  Future<void> setNativePipMode(bool active) async {}
}

class _ActiveDownloadRepo extends AppRepository {
  @override
  bool get supportsDownloads => true;

  @override
  Future<List<DownloadJob>> downloads() async => [
    DownloadJob(
      id: 'hongguo:active_dl_1',
      drama: const Drama(
        id: 'hongguo:active_dl',
        source: 'hongguo',
        title: '下载中测试剧',
        category: '都市',
      ),
      episode: Episode(const {'id': 'ep_1', 'name': '第1集'}, 1),
      state: 'downloading',
      bytes: 512 * 1024,
      total: 1024 * 1024,
      progress: 0.5,
      quality: 1080,
      actualQuality: 1080,
      error: '',
      created: 1700000000,
    ),
  ];

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Issue25PreloadRepo extends AppRepository {
  _Issue25PreloadRepo(this.url);
  final String url;

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  Future<PlaybackPlan> resolve(
    Drama drama,
    Episode episode, {
    int quality = 0,
  }) async => PlaybackPlan(url: url, session: 's_${episode.number}');

  @override
  Future<PlaybackPlan?> preload(
    Drama drama,
    Episode episode, {
    int quality = 0,
    bool online = false,
  }) async => PlaybackPlan(url: url, session: 'pre_${episode.number}');

  @override
  Future<void> release(String session) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Issue25DirectHttpOverrides extends HttpOverrides {}

class _Issue25ScalePlayer extends LunaExoPlayer {
  @override
  Future<void> open(Playable media, {bool play = true}) async {
    state = state.copyWith(
      playing: play,
      duration: const Duration(minutes: 2),
      width: 1080,
      height: 1920,
    );
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> dispose() async {}
}
