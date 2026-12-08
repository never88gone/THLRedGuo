import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/danmaku/danmaku_controller.dart';
import 'package:THLRedLook/core/download/download_active_task.dart';
import 'package:THLRedLook/core/download/download_job_executor.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_preferences.dart';
import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/store/saved_library.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';
import 'package:THLRedLook/pages/settings/playback_settings_page.dart';
import 'package:THLRedLook/pages/home/home_page.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/danmaku/danmaku_overlay.dart';
import 'package:THLRedLook/views/home/home_loading_view.dart';
import 'package:THLRedLook/views/player/player_controls_view.dart';
import 'package:THLRedLook/views/player/player_menu.dart';
import 'package:THLRedLook/views/player/player_viewport_view.dart';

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

      // 切集期间，即便 buffering=true 超过 600ms 也不显示缓冲红圈
      await tester.pumpWidget(buildControls(switchingEpisode: true));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      // 切集结束，非持续缓冲（<450ms）瞬态恢复也不显示红圈
      await tester.pumpWidget(buildControls(switchingEpisode: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      player.emitBuffering(false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('正在缓冲'), findsNothing);

      // 真实卡顿超过 450ms 后正常展示缓冲指示器
      player.emitBuffering(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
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
      expect(find.text('正在切换上一集…'), findsOneWidget);
      expect(find.text('正在切换下一集…'), findsNothing);

      await tester.pumpWidget(buildViewport(1));
      expect(find.text('正在切换下一集…'), findsOneWidget);
      expect(find.text('正在切换上一集…'), findsNothing);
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
