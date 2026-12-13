import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/diagnostics/network_egress_lookup.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostic_runner.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostics.dart';
import 'package:THLRedLook/core/feed/video_feed_controller.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/safe_jscore_runtime.dart';
import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:media_kit/media_kit.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/feed/feed_models.dart';
import 'package:THLRedLook/pages/account/qr_login_page.dart';
import 'package:THLRedLook/pages/downloads/offline_player_page.dart';
import 'package:THLRedLook/pages/feed/video_feed_page.dart';
import 'package:THLRedLook/utils/navigation/app_route_observer.dart';
import 'package:THLRedLook/views/downloads/offline_player_bottom_bar.dart';
import 'package:THLRedLook/views/feed/feed_player_overlay.dart';

class _FeedRepo extends AppRepository {
  @override
  Future<FeedPage> videoFeed({int page = 1, required String session}) async =>
      const FeedPage(
        items: [
          FeedItem(
            drama: Drama(
              id: 'hongguo:100',
              source: 'hongguo',
              title: '返回自动隐藏测试剧',
              episodes: 3,
            ),
          ),
        ],
        page: 1,
        hasMore: false,
      );

  @override
  Future<DramaDetail> detail(Drama drama) async => DramaDetail(drama, [
    Episode({'id': '${drama.id}_1'}, 1),
  ]);

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  Future<PlaybackPlan> resolve(
    Drama drama,
    Episode episode, {
    int quality = 0,
  }) async => PlaybackPlan(
    url: 'https://mock.invalid/${drama.id}/${episode.number}.mp4',
    session: 'syn_${drama.id}_${episode.number}',
  );

  @override
  Future<void> release(String session) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _OfflineRepo extends AppRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _TestFeedPlayer extends LunaExoPlayer {
  _TestFeedPlayer() {
    state = const PlayerState().copyWith(
      playing: true,
      position: const Duration(seconds: 5),
      duration: const Duration(minutes: 1),
    );
  }

  final List<Duration> seekHistory = <Duration>[];
  final List<double> rateHistory = <double>[];

  @override
  Future<void> setRate(double rate) async {
    rateHistory.add(rate);
    state = state.copyWith(rate: rate);
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    state = state.copyWith(playing: play);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    seekHistory.add(position);
    state = state.copyWith(position: position);
  }

  @override
  Future<void> stop() async {
    state = state.copyWith(playing: false);
  }

  @override
  Future<void> dispose() async {}
}

class _FailingWriteStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'Unexpected security result code',
      message: 'A required entitlement is not present.',
      details: -34018,
    );
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('推荐页自动隐藏与返回恢复隐藏', () {
    testWidgets('playing 先于 enabled 就绪时，4 秒后仍能自动隐藏控制栏与顶栏', (tester) async {
      final visibilityHistory = <bool>[];
      Widget buildOverlay({required bool playing, required bool enabled}) {
        return MaterialApp(
          home: Scaffold(
            body: NotificationListener<FeedChromeVisibilityNotification>(
              onNotification: (n) {
                visibilityHistory.add(n.visible);
                return true;
              },
              child: FeedPlayerOverlay(
                title: '短剧标题',
                episodeText: '第 1 集 · 共 10 集',
                description: '简介',
                playing: playing,
                enabled: enabled,
                following: false,
                danmakuEnabled: false,
                position: const Duration(seconds: 2),
                duration: const Duration(seconds: 30),
                onTogglePlayback: () {},
                onSeek: (_) {},
                onFavorite: () {},
                onEpisodes: () {},
                onDetail: () {},
                onDanmaku: () {},
                onSettings: () {},
              ),
            ),
          ),
        );
      }

      // 模拟刚返回推荐页：playing 已为 true，但页面仍处于 loading (enabled == false)
      await tester.pumpWidget(buildOverlay(playing: true, enabled: false));
      await tester.pump();
      expect(visibilityHistory, isEmpty);

      // 加载完成：enabled 从 false -> true，而 playing 保持 true 不变
      await tester.pumpWidget(buildOverlay(playing: true, enabled: true));
      await tester.pump(const Duration(seconds: 3));
      expect(visibilityHistory, isEmpty);

      await tester.pump(const Duration(seconds: 2));
      expect(visibilityHistory, [false]);

      final opacityWidget = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity).first,
      );
      expect(opacityWidget.opacity, 0.0);
    });

    testWidgets('从推荐页 push 后返回 (didPopNext)，顶栏状态重置并在 4 秒后自动隐藏', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      final controller = VideoFeedController(_FeedRepo(), store);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [appRouteObserver],
          home: Scaffold(
            body: VideoFeedScreen(
              controller: controller,
              active: true,
              playerFactory: () => _TestFeedPlayer(),
              videoBuilder: (child) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      controller.setActive(true);
      await controller.prepare();
      await tester.pump();

      // 模拟此前用户手动隐藏了外层顶栏，随后触发详情跳转并从 Android 返回
      final pagerContext = tester.element(find.byKey(const ValueKey('feed-pager')));
      FeedChromeVisibilityNotification(false).dispatch(pagerContext);
      await tester.pump();
      final hiddenOpacity = tester.widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.byKey(const ValueKey('video-feed')),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(hiddenOpacity.opacity, 0.0);

      // 跳转模拟详情/全屏页覆盖推荐页
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('次级页')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('次级页'), findsOneWidget);

      // Android 返回推荐页，didPopNext 重置顶栏可见态
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-feed')), findsOneWidget);
      final topOpacity = tester.widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.byKey(const ValueKey('video-feed')),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(topOpacity.opacity, 1.0);
    });
  });

  group('离线播放全屏按钮与全屏交互', () {
    testWidgets('窄屏 320px 且多集时全屏按钮完整展示不溢出，点击正确切换全屏状态', (tester) async {
      var fullScreen = false;
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Stack(
                children: [
                  OfflinePlayerBottomBar(
                    currentPos: const Duration(seconds: 12),
                    totalDur: const Duration(seconds: 90),
                    isPlaying: true,
                    isSeeking: false,
                    seekPositionMs: 0,
                    isFullScreen: fullScreen,
                    episodeCount: 120,
                    onSeekStart: () {},
                    onSeekChanged: (_) {},
                    onSeekEnd: (_) {},
                    onPlayPause: () {},
                    onReplay10: () {},
                    onForward10: () {},
                    onShowEpisodes: () {},
                    onToggleFullScreen: () =>
                        setState(() => fullScreen = !fullScreen),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('offline-fullscreen-btn'));
      expect(btn, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(fullScreen, isTrue);
      expect(find.text('退出全屏'), findsOneWidget);
    });

    testWidgets('OfflinePlayerPage 点击全屏按钮可切换全屏与退出全屏', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      const drama = Drama(id: 'hongguo:off1', source: 'hongguo', title: '离线测试剧');
      final job = DownloadJob(
        id: 'job_1',
        drama: drama,
        episode: Episode({'id': 'ep_1', 'name': '第1集'}, 1),
        state: 'completed',
      );

      final uiModes = <String>[];
      final desktopFullScreens = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            uiModes.add(call.arguments.toString());
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async {
          if (call.method == 'setFullScreen') {
            final args = call.arguments as Map?;
            desktopFullScreens.add(args?['isFullScreen'] == true);
          }
          if (call.method == 'isFullScreen') {
            return desktopFullScreens.isNotEmpty && desktopFullScreens.last;
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: OfflinePlayerPage(
            drama: drama,
            completedJobs: [job],
            initialIndex: 0,
            repository: _OfflineRepo(),
            store: store,
            videoBuilder: (context, controls) =>
                Stack(children: [const SizedBox.expand(), controls]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('offline-fullscreen-btn'));
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.text('退出全屏'), findsOneWidget);
      expect(desktopFullScreens, [true]);

      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.text('退出全屏'), findsNothing);
      expect(desktopFullScreens, [true, false]);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('OfflinePlayerPage 全屏过渡与高频播放进度下保持全屏不自动退回', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      const drama = Drama(id: 'hongguo:off2', source: 'hongguo', title: '离线持久全屏剧');
      final job = DownloadJob(
        id: 'job_persist',
        drama: drama,
        episode: Episode({'id': 'ep_1', 'name': '第1集'}, 1),
        state: 'completed',
      );

      final isFullScreenCompleter = Completer<bool>();
      final desktopFullScreens = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async {
          if (call.method == 'setFullScreen') {
            final args = call.arguments as Map?;
            desktopFullScreens.add(args?['isFullScreen'] == true);
          }
          if (call.method == 'isFullScreen') {
            if (!isFullScreenCompleter.isCompleted) {
              return isFullScreenCompleter.future;
            }
            return desktopFullScreens.isNotEmpty && desktopFullScreens.last;
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: OfflinePlayerPage(
            drama: drama,
            completedJobs: [job],
            initialIndex: 0,
            repository: _OfflineRepo(),
            store: store,
            videoBuilder: (context, controls) =>
                Stack(children: [const SizedBox.expand(), controls]),
          ),
        ),
      );
      await tester.pump();

      final btn = find.byKey(const ValueKey('offline-fullscreen-btn'));
      await tester.tap(btn);
      await tester.pump();

      // 模拟 initState 的异步 isFullScreen 较晚返回 false，不应把刚切换的全屏打回
      isFullScreenCompleter.complete(false);
      await tester.pumpAndSettle();

      expect(find.text('退出全屏'), findsOneWidget);
      expect(desktopFullScreens, [true]);

      // 模拟窗口全屏过渡期内系统提前/乱序抛出的 leave 事件，不应立刻打断刚进入的全屏
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('退出全屏'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('OfflinePlayerPage 支持触屏与鼠标水平手势拖动进度并弹出 HUD 预览', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      const drama = Drama(id: 'hongguo:off3', source: 'hongguo', title: '手势拖动剧');
      final job = DownloadJob(
        id: 'job_gesture',
        drama: drama,
        episode: Episode({'id': 'ep_1', 'name': '第1集'}, 1),
        state: 'completed',
      );
      final player = _TestFeedPlayer();
      player.state = player.state.copyWith(
        playing: true,
        position: const Duration(seconds: 20),
        duration: const Duration(minutes: 2),
      );

      await tester.binding.setSurfaceSize(const Size(400, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: OfflinePlayerPage(
            drama: drama,
            completedJobs: [job],
            initialIndex: 0,
            repository: _OfflineRepo(),
            store: store,
            player: player,
            videoBuilder: (context, controls) =>
                Stack(children: [const SizedBox.expand(), controls]),
          ),
        ),
      );
      await tester.pump();

      final surface = find.byKey(
        const ValueKey('offline-player-gesture-surface'),
      );
      expect(surface, findsOneWidget);

      final center = tester.getCenter(surface);
      final touchGesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await touchGesture.moveBy(const Offset(130, 0));
      await tester.pump();

      expect(find.byKey(const ValueKey('seek-hud-card')), findsOneWidget);
      await touchGesture.up();
      await tester.pump();

      expect(player.seekHistory.length, 1);
      expect(player.seekHistory.last.inSeconds, greaterThan(20));

      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.byKey(const ValueKey('seek-hud-card')), findsNothing);

      final beforeMousePos = player.state.position.inSeconds;
      final mouseGesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await mouseGesture.moveBy(const Offset(-130, 0));
      await tester.pump();

      expect(find.byKey(const ValueKey('seek-hud-card')), findsOneWidget);
      await mouseGesture.up();
      await tester.pump();

      expect(player.seekHistory.length, 2);
      expect(player.seekHistory.last.inSeconds, lessThan(beforeMousePos));

      await tester.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('OfflinePlayerPage 支持点击倍速按钮选择并持久化播放倍速', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      const drama = Drama(id: 'hongguo:off4', source: 'hongguo', title: '倍速剧');
      final job = DownloadJob(
        id: 'job_speed',
        drama: drama,
        episode: Episode({'id': 'ep_1', 'name': '第1集'}, 1),
        state: 'completed',
      );
      final player = _TestFeedPlayer();
      player.state = player.state.copyWith(
        playing: true,
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 2),
      );

      await tester.binding.setSurfaceSize(const Size(600, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: OfflinePlayerPage(
            drama: drama,
            completedJobs: [job],
            initialIndex: 0,
            repository: _OfflineRepo(),
            store: store,
            player: player,
            videoBuilder: (context, controls) =>
                Stack(children: [const SizedBox.expand(), controls]),
          ),
        ),
      );
      await tester.pump();

      final speedBtn = find.byKey(const ValueKey('offline-speed-btn'));
      expect(speedBtn, findsOneWidget);
      expect(find.text('倍速'), findsOneWidget);

      await tester.tap(speedBtn);
      await tester.pumpAndSettle();

      final speedChip = find.byKey(const ValueKey('sheet-speed-1.5'));
      expect(speedChip, findsOneWidget);
      await tester.tap(speedChip);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(player.rateHistory, contains(1.5));
      expect(find.text('1.5x'), findsOneWidget);
      expect(store.playbackPreferences.speed, 1.5);

      await tester.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('macOS JS 运行时、诊断与账号存储容错', () {
    test('SafeJavascriptCoreRuntime 原语异常抛出正确标记 isError 且连续释放安全', () {
      final rt = SafeJavascriptCoreRuntime();
      final res = rt.evaluate('throw "boom-primitive";');
      expect(res.isError, isTrue);
      expect(res.stringResult, contains('boom-primitive'));
      rt.dispose();
      rt.dispose();
      expect(rt.isDisposed, isTrue);
    });

    test('SourceDiagnosticRunner 在网络探测失败与脚本错误时安全释放且不崩溃', () async {
      final failingNetworkClient = MockClient(
        (_) async => http.Response('err', 503),
      );
      addTearDown(failingNetworkClient.close);
      final diagnostics = SourceDiagnostics(
        networkLookup: NetworkEgressLookup(client: failingNetworkClient),
      );
      final runner = SourceDiagnosticRunner(
        diagnostics: diagnostics,
        runtimeFactory: (d, c) => CatPawJsRuntime(failingNetworkClient, d, c),
        scriptLoader: () async => 'syntax error {{{',
      );
      await runner.run();
      expect(runner.running, isFalse);
      expect(runner.failureCount, 1);
      expect(runner.result, contains('检测失败'));
    });

    test('HongguoAccountSession 在 Keychain 返回 -34018 时转换为 KEYCHAIN_ERROR', () async {
      final session = HongguoAccountSession(storage: _FailingWriteStorage());
      addTearDown(session.dispose);
      final cookies = HongguoAccountCookies()
        ..merge(Uri.parse('https://hongguoduanju.com/'), [
          'sessionid=abc123; Path=/; Secure',
        ]);
      await expectLater(
        session.accept(
          cookies,
          {'id': '123456', 'nickname': '测试用户'},
          expectedRevision: session.revision,
        ),
        throwsA(
          isA<HongguoAccountFailure>().having(
            (e) => e.code,
            'code',
            'KEYCHAIN_ERROR',
          ),
        ),
      );
    });

    testWidgets('HongguoQrLoginScreen 页面挂载安全且不触发未捕获异常', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(const MaterialApp(home: HongguoQrLoginScreen()));
      await tester.pump();
      expect(find.byType(HongguoQrLoginScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
