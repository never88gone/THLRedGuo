import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/dual_player_controller.dart';
import 'package:THLRedLook/core/player/mpv_lifecycle_guard.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/player/player_page.dart';

class _MockPlayerStream implements PlayerStream {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _bufferController = StreamController<Duration>.broadcast();
  final _playingController = StreamController<bool>.broadcast();
  final _bufferingController = StreamController<bool>.broadcast();
  final _completedController = StreamController<bool>.broadcast();
  final _volumeController = StreamController<double>.broadcast();
  final _rateController = StreamController<double>.broadcast();
  final _videoParamsController = StreamController<VideoParams>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  final _playlistController = StreamController<Playlist>.broadcast();
  final _tracksController = StreamController<Tracks>.broadcast();
  final _trackController = StreamController<Track>.broadcast();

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
  Stream<bool> get completed => _completedController.stream;
  @override
  Stream<double> get volume => _volumeController.stream;
  @override
  Stream<double> get rate => _rateController.stream;
  @override
  Stream<VideoParams> get videoParams => _videoParamsController.stream;
  @override
  Stream<String> get error => _errorController.stream;
  @override
  Stream<Playlist> get playlist => _playlistController.stream;
  @override
  Stream<Tracks> get tracks => _tracksController.stream;
  @override
  Stream<Track> get track => _trackController.stream;

  Future<void> closeAll() async {
    await _positionController.close();
    await _durationController.close();
    await _bufferController.close();
    await _playingController.close();
    await _bufferingController.close();
    await _completedController.close();
    await _volumeController.close();
    await _rateController.close();
    await _videoParamsController.close();
    await _errorController.close();
    await _playlistController.close();
    await _tracksController.close();
    await _trackController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => const Stream<dynamic>.empty();
}

class _FakePlayer implements Player {
  final _stream = _MockPlayerStream();
  int openCalls = 0;
  int pauseCalls = 0;
  int disposeCalls = 0;
  double lastVolume = 100;

  @override
  PlayerState state = PlayerState(
    duration: const Duration(minutes: 2),
    position: Duration.zero,
    playing: false,
    buffering: true,
    volume: 100,
    rate: 1.0,
    width: 1080,
    height: 1920,
  );

  @override
  PlayerStream get stream => _stream;

  @override
  PlatformPlayer? get platform => null;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    openCalls++;
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true, buffering: false);
    _stream._playingController.add(true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    state = state.copyWith(playing: false);
    _stream._playingController.add(false);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _stream.closeAll();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _DelayedPlaybackRepository extends AppRepository {
  Completer<PlaybackPlan>? pendingResolve;
  int cancelCalls = 0;
  int releaseCalls = 0;

  @override
  Future<PlaybackPlan> resolve(
    Drama drama,
    Episode episode, {
    int quality = 0,
  }) {
    final completer = Completer<PlaybackPlan>();
    pendingResolve = completer;
    return completer.future;
  }

  @override
  Future<void> cancelPlayback() async {
    cancelCalls++;
    final pending = pendingResolve;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(AppFailure('已取消播放准备', code: 'cancelled'));
    }
  }

  @override
  Future<void> release(String session) async {
    releaseCalls++;
  }

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'DualPlayerPool cancelPending aborts pending standby preparation',
    () async {
      final created = <_FakePlayer>[];
      final pool = DualPlayerPool(
        enabled: true,
        createRawPlayer: () {
          final player = _FakePlayer();
          created.add(player);
          return player;
        },
        createVideoController: (_) => null,
        deferTextureDispose: false,
      );

      final gate =
          Completer<({PlaybackPlan plan, Future<void> Function()? cleanup})>();
      final standbyPool = DualPlayerPool(
        enabled: true,
        createRawPlayer: () {
          final player = _FakePlayer();
          created.add(player);
          return player;
        },
        createVideoController: (_) => null,
        deferTextureDispose: false,
        prepareStandbyPlan: (_) => gate.future,
      );

      unawaited(
        standbyPool.prepareStandby(
          episodeIndex: 1,
          plan: const PlaybackPlan(url: 'https://example.com/2.mp4'),
          rate: 1.0,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      standbyPool.cancelPending();
      gate.complete((
        plan: const PlaybackPlan(url: 'https://example.com/2.mp4'),
        cleanup: null,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(standbyPool.standbySlot, isNull);

      await standbyPool.disposeAll();
      await pool.disposeAll();
      for (final p in created) {
        expect(p.disposeCalls, 1);
      }
    },
  );

  testWidgets(
    'Windows early back & double back exit PlayerScreen without double-popping host',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final repo = _DelayedPlaybackRepository();
      final created = <_FakePlayer>[];

      final drama = const Drama(
        id: 'hongguo:early_back',
        source: 'hongguo',
        title: '测试短剧',
        episodes: 2,
      );
      final detail = DramaDetail(drama, [
        Episode({'id': 'ep1', 'number': 1}, 1),
        Episode({'id': 'ep2', 'number': 2}, 2),
      ]);

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const ValueKey('open-player'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PlayerScreen(
                            detail: detail,
                            initialIndex: 0,
                            repository: repo,
                            store: store,
                            playerFactory: () {
                              final p = _FakePlayer();
                              created.add(p);
                              return p;
                            },
                            videoBuilder: (_) => const SizedBox.expand(),
                          ),
                        ),
                      );
                    },
                    child: const Text('Play'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open-player')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        expect(find.byType(Hero), findsNothing);

        final backButton = find.byType(BackButton);
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pump();
        for (final p in created) {
          expect(p.lastVolume, 0);
          expect(p.pauseCalls, greaterThanOrEqualTo(1));
        }
        await tester.tap(backButton, warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('open-player')), findsOneWidget);
        expect(find.byType(PlayerScreen), findsNothing);
        for (final p in created) {
          expect(p.disposeCalls, 1);
        }
        expect(MpvLifecycleGuard.trackedCount, 0);
        expect(MpvLifecycleGuard.resolveWindowsLibraryPath(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        store.dispose();
      }
    },
  );
}
