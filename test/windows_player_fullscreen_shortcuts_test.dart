import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/downloads/offline_player_page.dart';
import 'package:THLRedLook/views/player/player_controls_view.dart';
import 'package:THLRedLook/views/player/player_desktop_panel_view.dart';

class _MockPlayerStream implements PlayerStream {
  final positionController = StreamController<Duration>.broadcast();
  final durationController = StreamController<Duration>.broadcast();
  final bufferController = StreamController<Duration>.broadcast();
  final playingController = StreamController<bool>.broadcast();
  final bufferingController = StreamController<bool>.broadcast();
  final completedController = StreamController<bool>.broadcast();
  final volumeController = StreamController<double>.broadcast();
  final rateController = StreamController<double>.broadcast();
  final videoParamsController = StreamController<VideoParams>.broadcast();
  final errorController = StreamController<String>.broadcast();

  @override
  Stream<Duration> get position => positionController.stream;
  @override
  Stream<Duration> get duration => durationController.stream;
  @override
  Stream<Duration> get buffer => bufferController.stream;
  @override
  Stream<bool> get playing => playingController.stream;
  @override
  Stream<bool> get buffering => bufferingController.stream;
  @override
  Stream<bool> get completed => completedController.stream;
  @override
  Stream<double> get volume => volumeController.stream;
  @override
  Stream<double> get rate => rateController.stream;
  @override
  Stream<VideoParams> get videoParams => videoParamsController.stream;
  @override
  Stream<String> get error => errorController.stream;

  Future<void> closeAll() async {
    await positionController.close();
    await durationController.close();
    await bufferController.close();
    await playingController.close();
    await bufferingController.close();
    await completedController.close();
    await volumeController.close();
    await rateController.close();
    await videoParamsController.close();
    await errorController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => const Stream<dynamic>.empty();
}

class _FakePlayer implements Player {
  final _FakePlatform _fakePlatform = _FakePlatform();
  final _MockPlayerStream _stream = _MockPlayerStream();
  final List<Duration> seeks = [];
  final List<double> rates = [];
  int playOrPauseCalls = 0;

  @override
  PlayerState state = PlayerState(
    duration: const Duration(minutes: 3),
    position: const Duration(seconds: 30),
    playing: true,
    volume: 60.0,
    rate: 1.0,
  );

  @override
  PlayerStream get stream => _stream;

  @override
  PlatformPlayer get platform => _fakePlatform;

  void setPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    _stream.playingController.add(playing);
  }

  @override
  Future<void> playOrPause() async {
    playOrPauseCalls++;
    setPlaying(!state.playing);
  }

  @override
  Future<void> play() async => setPlaying(true);

  @override
  Future<void> pause() async => setPlaying(false);

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    state = state.copyWith(position: position);
    _stream.positionController.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    _stream.volumeController.add(volume);
  }

  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
    state = state.copyWith(rate: rate);
    _stream.rateController.add(rate);
  }

  @override
  Future<void> dispose({bool synchronized = true}) async {
    await _stream.closeAll();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakePlatform implements PlatformPlayer {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeOfflineRepo extends AppRepository {
  @override
  Future<PlaybackPlan?> localPlayback(Drama drama, Episode episode) async =>
      const PlaybackPlan(url: '/tmp/synthetic_win.mp4', local: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Windows 全屏隐藏鼠标与桌面端快捷键控制', () {
    testWidgets('Windows 全屏播放时自动隐藏鼠标并在悬停、暂停或退出全屏时恢复显示', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      final player = _FakePlayer();
      addTearDown(player.dispose);
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onTogglePlayback: () => unawaited(player.playOrPause()),
        onFullscreen: () {},
        onEpisode: (dir) => dir > 0 ? '下一集' : '上一集',
      );
      addTearDown(interactions.dispose);

      Widget buildControls({
        required bool fullscreen,
        bool desktopFullscreen = false,
        bool backgroundAudio = false,
        bool panelOpen = false,
      }) => MaterialApp(
        home: Scaffold(
          body: PlayerControls(
            player: player,
            interactions: interactions,
            enabled: true,
            fullscreen: fullscreen,
            desktopFullscreen: desktopFullscreen,
            backgroundAudio: backgroundAudio,
            panelOpen: panelOpen,
            showOnPlaybackReady: true,
            onFullscreen: () {},
            onBack: () {},
            onPrevious: null,
            onNext: null,
            title: '测试剧集 · 第 1 集',
            onTogglePlayback: () => unawaited(player.playOrPause()),
            onEpisodes: () async {},
            onSpeed: () async {},
            onQuality: () async {},
            speed: 1.0,
            qualityLabel: '1080P',
            onFocusSurface: () {},
          ),
        ),
      );

      MouseRegion findRegion() => tester.widget<MouseRegion>(
        find.byKey(const ValueKey('player-mouse-cursor-region')),
      );

      try {
        await tester.pumpWidget(buildControls(fullscreen: false));
        await tester.pump();
        expect(findRegion().cursor, MouseCursor.defer);

        await tester.pump(const Duration(seconds: 5));
        expect(
          findRegion().cursor,
          MouseCursor.defer,
          reason: '非全屏窗口模式控制条隐藏后不应隐藏鼠标',
        );

        await tester.pumpWidget(
          buildControls(fullscreen: true, desktopFullscreen: true),
        );
        await tester.pump();
        expect(findRegion().cursor, MouseCursor.defer);

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(
          findRegion().cursor,
          SystemMouseCursors.none,
          reason: 'Windows 全屏播放静止 4 秒隐藏控制栏后应隐藏鼠标',
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(200, 200));
        addTearDown(gesture.removePointer);
        await tester.pump();
        await gesture.moveTo(const Offset(200, 200));
        await tester.pump();
        await gesture.moveTo(const Offset(200.2, 200.2));
        await tester.pump();
        expect(
          findRegion().cursor,
          SystemMouseCursors.none,
          reason: '微小/零位移抖动不应误唤醒鼠标',
        );

        await gesture.moveTo(const Offset(240, 220));
        await tester.pump();
        expect(
          findRegion().cursor,
          MouseCursor.defer,
          reason: '鼠标实际移动时应立即恢复显示鼠标与控制栏',
        );

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(findRegion().cursor, SystemMouseCursors.none);

        player.setPlaying(false);
        await tester.pump();
        expect(
          findRegion().cursor,
          MouseCursor.defer,
          reason: '暂停播放时应恢复鼠标以便点击操控',
        );

        player.setPlaying(true);
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(findRegion().cursor, SystemMouseCursors.none);

        await tester.pumpWidget(
          buildControls(
            fullscreen: true,
            desktopFullscreen: true,
            backgroundAudio: true,
          ),
        );
        await tester.pump();
        expect(findRegion().cursor, MouseCursor.defer);

        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('PlayerInteractions 支持完整桌面快捷键映射（播控、快进退、音量、静音、倍速、切集、全屏）', () async {
      final player = _FakePlayer();
      addTearDown(player.dispose);

      double speed = 1.0;
      int toggleCount = 0;
      int desktopFullscreenCount = 0;
      int rotateCount = 0;
      int danmakuCount = 0;
      final episodeDirs = <int>[];

      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => speed,
        onTogglePlayback: () => toggleCount++,
        onFullscreen: () => rotateCount++,
        onDesktopFullscreen: () => desktopFullscreenCount++,
        onSpeedChanged: (next) => speed = next,
        onToggleDanmaku: () => danmakuCount++,
        onEpisode: (dir) {
          episodeDirs.add(dir);
          return dir > 0 ? '下一集' : '上一集';
        },
      );
      addTearDown(interactions.dispose);

      KeyDownEvent down(LogicalKeyboardKey key) => KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyA,
        logicalKey: key,
        timeStamp: Duration.zero,
      );
      KeyUpEvent up(LogicalKeyboardKey key) => KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.keyA,
        logicalKey: key,
        timeStamp: Duration.zero,
      );

      expect(
        interactions.key(down(LogicalKeyboardKey.space)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.keyK)),
        KeyEventResult.handled,
      );
      expect(toggleCount, 2);

      expect(
        interactions.key(down(LogicalKeyboardKey.keyJ)),
        KeyEventResult.handled,
      );
      expect(player.seeks.last, const Duration(seconds: 20));
      expect(
        interactions.key(down(LogicalKeyboardKey.keyL)),
        KeyEventResult.handled,
      );
      expect(player.seeks.last, const Duration(seconds: 30));
      expect(
        interactions.key(down(LogicalKeyboardKey.arrowLeft)),
        KeyEventResult.handled,
      );
      expect(player.seeks.last, const Duration(seconds: 25));

      expect(
        interactions.key(down(LogicalKeyboardKey.arrowRight)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(up(LogicalKeyboardKey.arrowRight)),
        KeyEventResult.handled,
      );
      expect(player.seeks.last, const Duration(seconds: 30));

      expect(
        interactions.key(down(LogicalKeyboardKey.arrowUp)),
        KeyEventResult.handled,
      );
      expect(player.state.volume, 65.0);
      expect(
        interactions.key(down(LogicalKeyboardKey.arrowDown)),
        KeyEventResult.handled,
      );
      expect(player.state.volume, 60.0);
      expect(
        interactions.key(down(LogicalKeyboardKey.keyM)),
        KeyEventResult.handled,
      );
      expect(player.state.volume, 0.0);
      expect(
        interactions.key(down(LogicalKeyboardKey.keyM)),
        KeyEventResult.handled,
      );
      expect(player.state.volume, 60.0);

      expect(
        interactions.key(down(LogicalKeyboardKey.keyC)),
        KeyEventResult.handled,
      );
      expect(speed, 1.25);
      expect(interactions.feedback, '倍速 1.25x');
      expect(
        interactions.key(down(LogicalKeyboardKey.keyX)),
        KeyEventResult.handled,
      );
      expect(speed, 1.0);
      expect(
        interactions.key(down(LogicalKeyboardKey.keyC)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.keyZ)),
        KeyEventResult.handled,
      );
      expect(speed, 1.0);

      expect(
        interactions.key(down(LogicalKeyboardKey.pageUp)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.pageDown)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.bracketLeft)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.bracketRight)),
        KeyEventResult.handled,
      );
      expect(episodeDirs, [-1, 1, -1, 1]);

      expect(
        interactions.key(down(LogicalKeyboardKey.keyF)),
        KeyEventResult.handled,
      );
      expect(
        interactions.key(down(LogicalKeyboardKey.f11)),
        KeyEventResult.handled,
      );
      expect(desktopFullscreenCount, 2);
      expect(rotateCount, 0);

      expect(
        interactions.key(down(LogicalKeyboardKey.keyD)),
        KeyEventResult.handled,
      );
      expect(danmakuCount, 1);

      await Future<void>.delayed(Duration.zero);
    });

    testWidgets('点击右侧选集栏后键盘快捷键仍可正常控制（焦点不被非 TV 控件窃取）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      final playerFocus = FocusNode();
      addTearDown(playerFocus.dispose);
      final player = _FakePlayer();
      addTearDown(player.dispose);

      var selectedEpisode = 0;
      var toggleCount = 0;
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onTogglePlayback: () => toggleCount++,
        onFullscreen: () {},
        onEpisode: (dir) => dir > 0 ? '下一集' : '上一集',
      );
      addTearDown(interactions.dispose);

      final episodes = [
        Episode({'id': 'ep_1', 'number': 1}, 1),
        Episode({'id': 'ep_2', 'number': 2}, 2),
      ];

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Focus(
              focusNode: playerFocus,
              autofocus: true,
              onKeyEvent: (_, event) => playerFocus.hasFocus
                  ? interactions.key(event)
                  : KeyEventResult.ignored,
              child: Scaffold(
                body: Row(
                  children: [
                    Expanded(
                      child: PlayerControls(
                        player: player,
                        interactions: interactions,
                        enabled: true,
                        fullscreen: false,
                        showOnPlaybackReady: true,
                        onFullscreen: () {},
                        onBack: () {},
                        onPrevious: null,
                        onNext: null,
                        title: '焦点测试',
                        onTogglePlayback: () => toggleCount++,
                        onEpisodes: () async {},
                        onSpeed: () async {},
                        onQuality: () async {},
                        speed: 1.0,
                        qualityLabel: '1080P',
                        onFocusSurface: playerFocus.requestFocus,
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: ExcludeFocus(
                        excluding: true,
                        child: PlayerDesktopPanelView(
                          episodes: episodes,
                          currentIndex: selectedEpisode,
                          onSelectEpisode: (idx) => selectedEpisode = idx,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('2'));
        await tester.pump();
        expect(selectedEpisode, 1);
        expect(playerFocus.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(toggleCount, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.pump();
        expect(player.seeks.last, const Duration(seconds: 20));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('离线播放器 Windows 全屏隐藏鼠标并支持快捷键控制', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);
      final player = _FakePlayer();
      addTearDown(player.dispose);

      final drama = const Drama(
        id: 'hongguo:offline_win',
        source: 'hongguo',
        title: '离线短剧',
        episodes: 2,
      );
      final jobs = [
        DownloadJob(
          id: 'job1',
          drama: drama,
          episode: Episode({'id': 'ep1', 'number': 1}, 1),
          state: 'completed',
        ),
        DownloadJob(
          id: 'job2',
          drama: drama,
          episode: Episode({'id': 'ep2', 'number': 2}, 2),
          state: 'completed',
        ),
      ];

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: OfflinePlayerPage(
              drama: drama,
              completedJobs: jobs,
              initialIndex: 0,
              repository: _FakeOfflineRepo(),
              store: store,
              player: player,
            ),
          ),
        );
        await tester.pump();

        MouseRegion findOfflineRegion() => tester.widget<MouseRegion>(
          find.byKey(const ValueKey('offline-player-mouse-cursor-region')),
        );

        expect(findOfflineRegion().cursor, MouseCursor.defer);

        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await tester.pump();

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(
          findOfflineRegion().cursor,
          SystemMouseCursors.none,
          reason: '离线播放器按 F11 全屏并自动隐藏控制栏后应隐藏鼠标',
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(player.playOrPauseCalls, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.pump();
        expect(player.seeks.last, const Duration(seconds: 40));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(findOfflineRegion().cursor, MouseCursor.defer);

        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
