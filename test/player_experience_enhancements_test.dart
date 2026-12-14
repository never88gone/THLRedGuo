import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/danmaku/danmaku_controller.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_preferences.dart';
import 'package:THLRedLook/core/player/background_audio_service.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/downloads/offline_player_page.dart';
import 'package:THLRedLook/pages/player/player_pip_bounds.dart';
import 'package:THLRedLook/views/feed/feed_player_overlay.dart';
import 'package:THLRedLook/views/player/episode_transition_view.dart';
import 'package:THLRedLook/views/player/player_bottom_bar_view.dart';
import 'package:THLRedLook/views/player/player_controls_view.dart';
import 'package:THLRedLook/views/player/player_top_bar_view.dart';
import 'package:THLRedLook/views/player/player_menu.dart';
import 'package:THLRedLook/views/player/player_save_warning_banner.dart';
import 'package:THLRedLook/views/player/player_viewport_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('播放器视听与系统能力优化验证', () {
    testWidgets('1. 播放器全屏控制收敛至底部操作栏且顶部栏左侧提供退出全屏', (tester) async {
      bool backToggled = false;
      bool fullscreenToggled = false;

      // 验证非全屏状态下：顶部栏无多余全屏按钮，左侧为返回按钮
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerTopBarView(
              title: '精选短剧第一季',
              fullscreen: false,
              compact: true,
              onBack: () => backToggled = true,
              onFullscreen: () => fullscreenToggled = true,
            ),
          ),
        ),
      );

      // 顶部栏不再包含多余的全屏图标按钮
      expect(find.widgetWithIcon(IconButton, Icons.fullscreen_rounded), findsNothing);
      expect(find.widgetWithIcon(IconButton, Icons.fullscreen_exit_rounded), findsNothing);

      // 点击左上角返回按钮
      final backBtnFinder = find.widgetWithIcon(IconButton, Icons.arrow_back_ios_new_rounded);
      expect(backBtnFinder, findsOneWidget);
      await tester.tap(backBtnFinder);
      expect(backToggled, isTrue);

      // 验证全屏状态下：左上角返回按钮触发退出全屏
      fullscreenToggled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerTopBarView(
              title: '精选短剧第一季',
              fullscreen: true,
              compact: false,
              onBack: () {},
              onFullscreen: () => fullscreenToggled = true,
            ),
          ),
        ),
      );

      expect(find.widgetWithIcon(IconButton, Icons.fullscreen_rounded), findsNothing);
      expect(find.widgetWithIcon(IconButton, Icons.fullscreen_exit_rounded), findsNothing);

      final exitBackFinder = find.widgetWithIcon(IconButton, Icons.arrow_back_rounded);
      expect(exitBackFinder, findsOneWidget);
      await tester.tap(exitBackFinder);
      expect(fullscreenToggled, isTrue);

      // 验证底部操作栏常驻且唯一提供全屏控制按钮
      bool bottomFullscreenToggled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerBottomBarView(
              constraints: const BoxConstraints(maxWidth: 800, maxHeight: 600),
              fullscreen: false,
              swipeEnabled: false,
              enabled: true,
              speed: 1.0,
              qualityLabel: '自动',
              duration: 100.0,
              position: 20.0,
              buffered: 40.0,
              seekValue: null,
              onSpeed: () {},
              onQuality: () {},
              onFullscreen: () => bottomFullscreenToggled = true,
              onSeekStart: (_) {},
              onSeekChange: (_) {},
              onSeekEnd: (_) {},
            ),
          ),
        ),
      );

      final bottomFullscreenBtn = find.byKey(const ValueKey('player-fullscreen'));
      expect(bottomFullscreenBtn, findsOneWidget);
      expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
      await tester.tap(bottomFullscreenBtn);
      expect(bottomFullscreenToggled, isTrue);
    });

    testWidgets('2. 底部操作栏向下滑动手势收起与后台听剧模式按钮验证', (tester) async {
      bool dismissed = false;
      bool audioToggled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerBottomBarView(
              constraints: const BoxConstraints(maxWidth: 800, maxHeight: 600),
              fullscreen: false,
              swipeEnabled: true,
              enabled: true,
              speed: 1.0,
              qualityLabel: '自动',
              duration: 100.0,
              position: 20.0,
              buffered: 40.0,
              seekValue: null,
              backgroundAudio: false,
              onToggleBackgroundAudio: () => audioToggled = true,
              onDismiss: () => dismissed = true,
              onFullscreen: () {},
              onSpeed: () async {},
              onQuality: () async {},
              onSeekStart: (_) {},
              onSeekChange: (_) {},
              onSeekEnd: (_) {},
            ),
          ),
        ),
      );

      // 验证后台听剧按钮存在并可点击
      final audioBtnFinder = find.byKey(const ValueKey('player-background-audio'));
      expect(audioBtnFinder, findsOneWidget);
      await tester.tap(audioBtnFinder);
      expect(audioToggled, isTrue);

      // 在底部控制栏上执行向下滑动手势
      await tester.drag(
        audioBtnFinder,
        const Offset(0, 150),
      );
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    });

    testWidgets('3. 推荐流 Overlay 包含全屏播放按钮及联动', (tester) async {
      bool fullscreenClicked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedPlayerOverlay(
              title: '测试精选短剧',
              episodeText: '第 1 集 · 共 50 集',
              description: '精彩剧情介绍',
              playing: true,
              enabled: true,
              following: false,
              danmakuEnabled: true,
              position: const Duration(seconds: 10),
              duration: const Duration(seconds: 60),
              onTogglePlayback: () {},
              onSeek: (_) {},
              onFavorite: () {},
              onEpisodes: () {},
              onDetail: () {},
              onDanmaku: () {},
              onSettings: () {},
              onFullscreen: () => fullscreenClicked = true,
            ),
          ),
        ),
      );

      final feedFullscreenFinder = find.byKey(const ValueKey('feed-fullscreen'));
      expect(feedFullscreenFinder, findsOneWidget);

      await tester.tap(feedFullscreenFinder);
      expect(fullscreenClicked, isTrue);
    });

    testWidgets('4. 播放器菜单中的后台听剧模式开关呈现与联动', (tester) async {
      PlaybackPreferences? updatedPrefs;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlayerMenu(
                section: PlayerMenuSection.settings,
                episodes: const [],
                currentIndex: 0,
                preferences: const PlaybackPreferences(backgroundAudio: true),
                qualities: const [1080, 720],
                actualQuality: 1080,
                local: false,
                favorite: false,
                mobile: true,
                onEpisode: (_) {},
                preloadStatus: '就绪',
                onPreferences: (prefs) async {
                  updatedPrefs = prefs;
                },
                onFavorite: () async {},
              ),
            ),
          ),
        ),
      );

      final bgAudioSwitch = find.byKey(const ValueKey('player-background-audio-enabled'));
      expect(bgAudioSwitch, findsOneWidget);

      // 确保进入可视区域后点击切换关闭
      await tester.ensureVisible(bgAudioSwitch);
      await tester.tap(bgAudioSwitch);
      await tester.pumpAndSettle();

      expect(updatedPrefs?.backgroundAudio, isFalse);
    });

    testWidgets('5. 系列观看切集过渡组件动画驱动验证', (tester) async {
      int currentEpisode = 1;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: EpisodeTransitionView(
                        episodeIndex: currentEpisode,
                        child: Text('当前第 $currentEpisode 集'),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () => setState(() => currentEpisode++),
                      child: const Text('下一集'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('当前第 1 集'), findsOneWidget);

      // 点击切到第 2 集，触发过渡动画
      await tester.tap(find.text('下一集'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(SlideTransition), findsWidgets);

      await tester.pumpAndSettle();
      expect(find.text('当前第 2 集'), findsOneWidget);
    });

    test('6. 后台听剧模式服务状态机与画中画比例安全钳位验证', () {
      // 验证画中画比例计算器在极端比例下的边界限制 (0.4184 ~ 2.39)
      final (ultraNarrowWidth, ultraNarrowHeight) =
          PlayerPipBoundsCalculator.aspectDimensions(0.1);
      final ultraNarrowRatio = ultraNarrowWidth / ultraNarrowHeight;
      expect(ultraNarrowRatio, greaterThanOrEqualTo(1 / 2.39 - 0.01));

      final (ultraWideWidth, ultraWideHeight) =
          PlayerPipBoundsCalculator.aspectDimensions(10.0);
      final ultraWideRatio = ultraWideWidth / ultraWideHeight;
      expect(ultraWideRatio, lessThanOrEqualTo(2.39 + 0.01));

      // 验证 BackgroundAudioService 单例与通知动作处理
      bool toggleCalled = false;
      bool prevCalled = false;
      bool nextCalled = false;

      BackgroundAudioService.instance.registerCallbacks(
        onTogglePlayback: () => toggleCalled = true,
        onPrevious: () => prevCalled = true,
        onNext: () => nextCalled = true,
      );

      BackgroundAudioService.instance.handleNotificationAction('toggle');
      expect(toggleCalled, isTrue);

      BackgroundAudioService.instance.handleNotificationAction('prev');
      expect(prevCalled, isTrue);

      BackgroundAudioService.instance.handleNotificationAction('next');
      expect(nextCalled, isTrue);

      BackgroundAudioService.instance.unregisterCallbacks();
    });

    testWidgets('7. 播放器进度保存异常横幅呈现、重试及手动一键关闭验证', (tester) async {
      bool retryToggled = false;
      bool dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                PlayerSaveWarningBanner(
                  message: '账号观看进度尚未同步，请检查网络后重试。',
                  onRetry: () => retryToggled = true,
                  onDismiss: () => dismissed = true,
                ),
              ],
            ),
          ),
        ),
      );

      // 验证横幅展示
      expect(find.byKey(const ValueKey('player-save-warning-bar')), findsOneWidget);
      expect(find.text('账号观看进度尚未同步，请检查网络后重试。'), findsOneWidget);

      // 点击重试按钮
      final retryFinder = find.byKey(const ValueKey('player-save-warning-retry'));
      expect(retryFinder, findsOneWidget);
      await tester.tap(retryFinder);
      expect(retryToggled, isTrue);

      // 点击关闭按钮
      final dismissFinder = find.byKey(const ValueKey('player-save-warning-dismiss'));
      expect(dismissFinder, findsOneWidget);
      await tester.tap(dismissFinder);
      expect(dismissed, isTrue);
    });

    testWidgets('8. 切集过渡动画关闭时移除居中缓冲红圈；开启时过滤 500ms 内瞬时缓冲且切集中不显示', (
      tester,
    ) async {
      final player = _MockPlaybackPlayer();
      addTearDown(player.dispose);
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onVolumeChanged: (_) {},
        onTogglePlayback: () {},
        onSeek: (_) async {},
        onFullscreen: () {},
        onEpisode: (_) => '',
      );
      addTearDown(interactions.dispose);

      Widget buildControls({
        required bool episodeTransition,
        required bool switchingEpisode,
      }) => MaterialApp(
        home: Scaffold(
          body: PlayerControls(
            player: player,
            interactions: interactions,
            enabled: true,
            fullscreen: false,
            showOnPlaybackReady: false,
            onFullscreen: () {},
            onBack: () {},
            onPrevious: null,
            onNext: null,
            title: '测试剧集',
            onTogglePlayback: () {},
            onEpisodes: () async {},
            onSpeed: () async {},
            onQuality: () async {},
            speed: 1.0,
            qualityLabel: '自动',
            onFocusSurface: () {},
            switchingEpisode: switchingEpisode,
            episodeTransition: episodeTransition,
          ),
        ),
      );

      final indicatorFinder = find.bySemanticsLabel('正在缓冲');

      // 情况 1：关闭切集过渡动画时，即使持续缓冲超过 600ms，也不显示居中红圈
      await tester.pumpWidget(
        buildControls(episodeTransition: false, switchingEpisode: false),
      );
      player.setBuffering(true);
      await tester.pump(const Duration(milliseconds: 650));
      expect(indicatorFinder, findsNothing);

      // 情况 2：开启切集过渡动画，但在切集过程中，不提前显示居中红圈
      await tester.pumpWidget(
        buildControls(episodeTransition: true, switchingEpisode: true),
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(indicatorFinder, findsNothing);

      // 情况 3：刚切完集后的瞬时缓冲（<500ms 后恢复），不产生一闪而过的红圈
      await tester.pumpWidget(
        buildControls(episodeTransition: true, switchingEpisode: false),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(indicatorFinder, findsNothing);
      player.setBuffering(false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(indicatorFinder, findsNothing);

      // 情况 4：开启切集过渡动画且播放途中真卡顿超过 500ms，正常显示缓冲指示
      player.setBuffering(true);
      await tester.pump(const Duration(milliseconds: 520));
      expect(indicatorFinder, findsOneWidget);
    });

    testWidgets('9. PlayerViewportView 切集提示清晰区分上一集、下一集与重加载当前集', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final repo = _ViewportMockRepo();
      final player = _MockPlaybackPlayer();
      addTearDown(player.dispose);
      final danmaku = DanmakuController(repo);
      addTearDown(danmaku.dispose);
      final enhancement = VideoEnhancementController(
        player: player,
        video: null,
        preferences: const VideoEnhancementPreferences(),
        category: '',
        tags: const [],
      );
      addTearDown(enhancement.dispose);
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onVolumeChanged: (_) {},
        onTogglePlayback: () {},
        onSeek: (_) async {},
        onFullscreen: () {},
        onEpisode: (_) => '',
      );
      addTearDown(interactions.dispose);
      final detail = DramaDetail(
        const Drama(id: 'hongguo:vp-1', source: 'hongguo', title: '测试短剧'),
        [
          Episode({'id': 'ep1'}, 1),
          Episode({'id': 'ep2'}, 2),
          Episode({'id': 'ep3'}, 3),
        ],
      );

      Widget buildViewport({required int index, required int direction}) =>
          MaterialApp(
            home: Scaffold(
              body: PlayerViewportView(
                television: false,
                fullscreen: false,
                pictureInPictureVisible: false,
                mobile: true,
                detail: detail,
                index: index,
                plan: null,
                loading: false,
                loadingMessage: '',
                error: null,
                localFailure: false,
                saveWarning: null,
                player: player,
                playbackRequested: true,
                videoController: null,
                danmaku: danmaku,
                danmakuEnabled: false,
                aspectRatio: 9 / 16,
                interactions: interactions,
                enhancement: enhancement,
                enhancementForUi: enhancement,
                speed: 1.0,
                qualityLabel: '自动',
                showControlsOnPlaybackReady: false,
                panelOpen: false,
                canUsePictureInPicture: false,
                playerFocus: FocusNode(),
                videoPaneKey: GlobalKey(),
                allowOnlineFallback: false,
                localOnly: false,
                isMediaIdNull: true,
                repository: repo,
                store: store,
                videoBuilder: (controls) => controls,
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
                transitionDirection: direction,
                switchingEpisode: true,
                switchingSlowHint: true,
              ),
            ),
          );

      await tester.pumpWidget(buildViewport(index: 0, direction: -1));
      await tester.pump();
      expect(find.text('正在切换上一集（第 1 集）…'), findsOneWidget);

      await tester.pumpWidget(buildViewport(index: 2, direction: 1));
      await tester.pump();
      expect(find.text('正在切换下一集（第 3 集）…'), findsOneWidget);

      await tester.pumpWidget(buildViewport(index: 1, direction: 0));
      await tester.pump();
      expect(find.text('正在重新加载第 2 集…'), findsOneWidget);
    });

    test('10. PlayerInteractions 滑动切集提示不被 cancel(clearHint: false) 擦除', () {
      final player = _MockPlaybackPlayer();
      addTearDown(player.dispose);
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onVolumeChanged: (_) {},
        onTogglePlayback: () {},
        onSeek: (_) async {},
        onFullscreen: () {},
        onEpisode: (dir) => dir < 0 ? '上一集 · 第 1 集' : '下一集 · 第 3 集',
      );
      addTearDown(interactions.dispose);

      interactions.hint('上一集 · 第 1 集');
      interactions.cancel(clearHint: false);
      expect(interactions.feedback, '上一集 · 第 1 集');

      interactions.cancel();
      expect(interactions.feedback, isEmpty);
    });

    test(
      '11. BackgroundAudioService 通道正确传递 setPolicy / start / update / stop(clearPolicy)',
      () async {
        final calls = <MethodCall>[];
        const channel = MethodChannel('duanju/background_audio');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        await BackgroundAudioService.instance.setPolicy(true);
        await BackgroundAudioService.instance.start(
          title: '测试短剧',
          episode: '第 1 集',
          isPlaying: true,
          positionMs: 12000,
          durationMs: 60000,
        );
        await BackgroundAudioService.instance.update(
          isPlaying: false,
          positionMs: 15000,
          durationMs: 60000,
        );
        await BackgroundAudioService.instance.stop(clearPolicy: true);

        expect(calls.map((c) => c.method).toList(), [
          'setPolicy',
          'start',
          'update',
          'stop',
        ]);
        expect((calls[0].arguments as Map)['enabled'], isTrue);
        expect((calls[1].arguments as Map)['positionMs'], 12000);
        expect((calls[1].arguments as Map)['durationMs'], 60000);
        expect((calls[2].arguments as Map)['playing'], isFalse);
        expect((calls[3].arguments as Map)['clearPolicy'], isTrue);
      },
      skip: !(Platform.isIOS || Platform.isMacOS),
    );

    testWidgets(
      '12. 离线播放器开启后台收听时退后台不暂停播放且同步锁屏控制',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = LocalStore(prefs);
        await store.setPlaybackPreferences(
          const PlaybackPreferences(backgroundAudio: true),
        );

        final bgCalls = <MethodCall>[];
        const bgChannel = MethodChannel('duanju/background_audio');
        const deviceChannel = MethodChannel('duanju/device');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bgChannel, (call) async {
              bgCalls.add(call);
              return null;
            });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(deviceChannel, (call) async => null);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(bgChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(deviceChannel, null);
        });

        final player = _MockPlaybackPlayer();
        addTearDown(player.dispose);

        final drama = Drama(
          id: 'hongguo:9001',
          source: 'hongguo',
          title: '离线听剧测试',
          cover: '',
          description: '',
          episodes: 2,
        );
        final jobs = [
          DownloadJob(
            id: 'job-1',
            drama: drama,
            episode: Episode({'currentEpisode': 1, 'title': '第1集'}, 1),
            state: 'completed',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: OfflinePlayerPage(
              drama: drama,
              completedJobs: jobs,
              initialIndex: 0,
              repository: _ViewportMockRepo(),
              store: store,
              player: player,
              videoBuilder: (context, controls) => controls,
            ),
          ),
        );
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        await tester.pump();

        expect(player.pauseCount, 0);
        if (Platform.isIOS || Platform.isMacOS) {
          expect(
            bgCalls.any(
              (c) =>
                  c.method == 'setPolicy' &&
                  (c.arguments as Map)['enabled'] == true,
            ),
            isTrue,
          );
          expect(bgCalls.any((c) => c.method == 'start'), isTrue);
        }

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pump();
        if (Platform.isIOS || Platform.isMacOS) {
          expect(
            bgCalls.any(
              (c) =>
                  c.method == 'stop' &&
                  (c.arguments as Map)['clearPolicy'] == true,
            ),
            isTrue,
          );
        }
      },
    );
  });
}

class _ViewportMockRepo extends AppRepository {
  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockPlayerStream implements PlayerStream {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _bufferController = StreamController<Duration>.broadcast();
  final _playingController = StreamController<bool>.broadcast();
  final _bufferingController = StreamController<bool>.broadcast();
  final _volumeController = StreamController<double>.broadcast();

  @override
  Stream<Duration> get position => _positionController.stream;

  @override
  Stream<Duration> get duration => _durationController.stream;

  @override
  Stream<Duration> get buffer => _bufferController.stream;

  @override
  Stream<bool> get playing => _playingController.stream;

  @override
  Stream<bool> get buffering => _bufferingController.stream;

  @override
  Stream<double> get volume => _volumeController.stream;

  void dispose() {
    _positionController.close();
    _durationController.close();
    _bufferController.close();
    _playingController.close();
    _bufferingController.close();
    _volumeController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockPlaybackPlayer implements Player {
  final _stream = _MockPlayerStream();
  PlayerState _state = const PlayerState(
    playing: true,
    position: Duration(seconds: 10),
    duration: Duration(minutes: 3),
    buffer: Duration(minutes: 1),
    buffering: false,
  );

  @override
  PlayerStream get stream => _stream;

  @override
  PlayerState get state => _state;

  @override
  PlatformPlayer? get platform => null;

  void setBuffering(bool value) {
    _state = PlayerState(
      playing: _state.playing,
      position: _state.position,
      duration: _state.duration,
      buffer: _state.buffer,
      buffering: value,
    );
    _stream._bufferingController.add(value);
  }

  int pauseCount = 0;

  @override
  Future<void> pause() async {
    pauseCount++;
  }

  @override
  Future<void> dispose() async {
    _stream.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
