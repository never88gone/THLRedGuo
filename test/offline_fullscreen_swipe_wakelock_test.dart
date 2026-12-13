import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/downloads/offline_player_page.dart';
import 'package:THLRedLook/pages/settings/playback_settings_page.dart';
import 'package:THLRedLook/utils/screen/screen_wake_controller.dart';
import 'package:THLRedLook/views/player/player_menu.dart';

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

class _FakeOfflinePlayer implements Player {
  _FakeOfflinePlayer({VideoParams? openVideoParams})
    : _openParams = openVideoParams;

  final VideoParams? _openParams;
  final _FakePlatform _fakePlatform = _FakePlatform();
  final _MockPlayerStream _stream = _MockPlayerStream();

  @override
  PlayerState state = PlayerState(
    duration: const Duration(minutes: 2),
    position: const Duration(seconds: 5),
    playing: true,
    volume: 100.0,
  );

  @override
  PlayerStream get stream => _stream;

  @override
  PlatformPlayer get platform => _fakePlatform;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final vp = _openParams;
    if (vp != null) {
      state = state.copyWith(
        width: vp.w,
        height: vp.h,
        videoParams: vp,
      );
      _stream.videoParamsController.add(vp);
    }
    state = state.copyWith(playing: play);
    _stream.playingController.add(play);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    _stream.playingController.add(false);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    _stream.playingController.add(true);
  }

  @override
  Future<void> seek(Duration position) async {
    state = state.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {}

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
      const PlaybackPlan(
        url: '/tmp/fake_landscape_offline.mp4',
        local: true,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('离线播放全屏横屏、上下滑切集开关与屏幕常亮修复验证', () {
    testWidgets('1. 已下载横屏视频在 open 阶段写入尺寸后点击全屏正确申请横屏方向', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);

      final orientationHistory = <List<String>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            orientationHistory.add(
              List<String>.from(call.arguments as List),
            );
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final player = _FakeOfflinePlayer(
        openVideoParams: const VideoParams(
          w: 1920,
          h: 1080,
          dw: 1920,
          dh: 1080,
        ),
      );
      addTearDown(player.dispose);

      const drama = Drama(
        id: 'hongguo:land_1',
        source: 'hongguo',
        title: '横屏离线短剧',
      );
      final job = DownloadJob(
        id: 'job_land_1',
        drama: drama,
        episode: Episode(const {'id': 'ep_1', 'name': '第1集'}, 1),
        state: 'completed',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OfflinePlayerPage(
            drama: drama,
            completedJobs: [job],
            initialIndex: 0,
            repository: _FakeOfflineRepo(),
            store: store,
            player: player,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final fullscreenBtn = find.byKey(
        const ValueKey('offline-fullscreen-btn'),
      );
      expect(fullscreenBtn, findsOneWidget);
      await tester.tap(fullscreenBtn);
      await tester.pump();
      await tester.pump();

      expect(orientationHistory, isNotEmpty);
      expect(
        orientationHistory.last,
        equals([
          'DeviceOrientation.landscapeLeft',
          'DeviceOrientation.landscapeRight',
        ]),
      );
      expect(ScreenWakeController.instance.isWakeLocked, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(ScreenWakeController.instance.isWakeLocked, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });

    test('2. PlaybackPreferences 支持 verticalEpisodeSwipe 序列化且 PlayerInteractions 遵守开关', () {
      const defaultPrefs = PlaybackPreferences();
      expect(defaultPrefs.verticalEpisodeSwipe, isTrue);

      final disabledPrefs = defaultPrefs.copyWith(verticalEpisodeSwipe: false);
      final restored = PlaybackPreferences.fromJson(disabledPrefs.toJson());
      expect(restored.verticalEpisodeSwipe, isFalse);

      final player = _FakeOfflinePlayer();
      var episodeCalls = 0;
      final interactions = PlayerInteractions(
        player: player,
        available: () => true,
        baseSpeed: () => 1.0,
        onTogglePlayback: () {},
        onFullscreen: () {},
        onEpisode: (dir) {
          episodeCalls++;
          return dir > 0 ? '下一集' : '上一集';
        },
      );
      addTearDown(interactions.dispose);
      addTearDown(player.dispose);

      // 开关关闭时，右半区竖向滑动不应触发上下集切换
      interactions.pointerDown(
        const PointerDownEvent(
          pointer: 1,
          position: Offset(260, 120),
          buttons: kPrimaryButton,
          kind: PointerDeviceKind.touch,
        ),
        swipeEnabled: true,
        episodeSwipeEnabled: false,
        width: 360,
        height: 400,
      );
      interactions.pointerMove(
        const PointerMoveEvent(
          pointer: 1,
          position: Offset(260, 260),
          buttons: kPrimaryButton,
          kind: PointerDeviceKind.touch,
          timeStamp: Duration(milliseconds: 120),
        ),
      );
      interactions.pointerUp(
        const PointerUpEvent(
          pointer: 1,
          position: Offset(260, 260),
          kind: PointerDeviceKind.touch,
          timeStamp: Duration(milliseconds: 160),
        ),
      );
      expect(episodeCalls, 0);

      // 开关开启时，右半区竖向滑动正常触发上下集切换
      interactions.pointerDown(
        const PointerDownEvent(
          pointer: 2,
          position: Offset(260, 260),
          buttons: kPrimaryButton,
          kind: PointerDeviceKind.touch,
        ),
        swipeEnabled: true,
        episodeSwipeEnabled: true,
        width: 360,
        height: 400,
      );
      interactions.pointerMove(
        const PointerMoveEvent(
          pointer: 2,
          position: Offset(260, 120),
          buttons: kPrimaryButton,
          kind: PointerDeviceKind.touch,
          timeStamp: Duration(milliseconds: 300),
        ),
      );
      interactions.pointerUp(
        const PointerUpEvent(
          pointer: 2,
          position: Offset(260, 120),
          kind: PointerDeviceKind.touch,
          timeStamp: Duration(milliseconds: 350),
        ),
      );
      expect(episodeCalls, 1);
    });

    testWidgets('3. PlaybackSettingsPage 与 PlayerMenu 可开关并持久化上下滑动切集开关', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      addTearDown(store.dispose);

      await tester.pumpWidget(
        MaterialApp(home: PlaybackSettingsPage(store: store)),
      );
      await tester.pumpAndSettle();

      final settingsSwitch = find.byKey(
        const ValueKey('settings-vertical-episode-swipe-switch'),
      );
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        settingsSwitch,
        200,
        scrollable: scrollable,
      );
      await tester.ensureVisible(settingsSwitch);
      await tester.pumpAndSettle();
      expect(settingsSwitch, findsOneWidget);
      await tester.tap(settingsSwitch);
      await tester.pumpAndSettle();
      expect(store.playbackPreferences.verticalEpisodeSwipe, isFalse);

      PlaybackPreferences menuLatest = store.playbackPreferences;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlayerMenu(
                section: PlayerMenuSection.settings,
                episodes: [Episode(const {'url': 'u', 'title': '1'}, 1)],
                currentIndex: 0,
                preferences: menuLatest,
                qualities: const [0, 1080],
                actualQuality: 1080,
                local: false,
                favorite: false,
                mobile: true,
                onEpisode: (_) {},
                onPreferences: (updated) async {
                  menuLatest = updated;
                  await store.setPlaybackPreferences(updated);
                },
                onFavorite: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final menuSwitch = find.byKey(
        const ValueKey('player-vertical-episode-swipe'),
      );
      await tester.ensureVisible(menuSwitch);
      expect(menuSwitch, findsOneWidget);
      await tester.tap(menuSwitch);
      await tester.pumpAndSettle();
      expect(menuLatest.verticalEpisodeSwipe, isTrue);
      expect(store.playbackPreferences.verticalEpisodeSwipe, isTrue);
    });

    test('4. ScreenWakeController 在播放视频时自动保持常亮，暂停退出后按全局配置回收', () async {
      final controller = ScreenWakeController.instance;
      final token = Object();

      await controller.sync(false);
      expect(controller.isWakeLocked, isFalse);

      await controller.setPlaybackAwake(token, true);
      expect(controller.isWakeLocked, isTrue);

      await controller.setPlaybackAwake(token, false);
      expect(controller.isWakeLocked, isFalse);

      await controller.sync(true);
      await controller.setPlaybackAwake(token, true);
      await controller.setPlaybackAwake(token, false);
      expect(controller.isWakeLocked, isTrue);

      await controller.sync(false);
      expect(controller.isWakeLocked, isFalse);
    });
  });
}
