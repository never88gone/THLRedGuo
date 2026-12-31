import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:THLRedLook/core/player/luna_exo_player.dart';
import 'package:THLRedLook/core/player/mpv_lifecycle_guard.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';

class PlayerSlot {
  PlayerSlot({
    required this.id,
    required this.player,
    required this.video,
    this.episodeIndex,
    this.plan,
    this.mediaKey,
    this.ready = false,
    this.preparing = false,
    this.ownsPlanSession = false,
    this.onDisposeExtra,
  });

  final int id;
  final Player player;
  final VideoController? video;
  int? episodeIndex;
  PlaybackPlan? plan;
  String? mediaKey;
  bool ready;
  bool preparing;
  bool ownsPlanSession;
  Future<void> Function()? onDisposeExtra;
  bool disposed = false;
  bool sharedSingleton = false;
}

class DualPlayerTransition {
  const DualPlayerTransition({
    required this.id,
    required this.direction,
    required this.fromOffsetY,
    required this.outgoingSlotId,
    required this.incomingSlotId,
    required this.animate,
  });

  final int id;
  final int direction;
  final double fromOffsetY;
  final int outgoingSlotId;
  final int incomingSlotId;
  final bool animate;
}

class DualPlayerDiagnostics {
  const DualPlayerDiagnostics({
    required this.enabled,
    required this.createdCount,
    required this.disposedCount,
    required this.liveSlotCount,
    required this.maxConcurrentLiveSlots,
    required this.standbyHits,
    required this.standbyMisses,
    required this.standbyFailures,
    required this.hasStandbyReady,
    required this.activeTransitionId,
  });

  final bool enabled;
  final int createdCount;
  final int disposedCount;
  final int liveSlotCount;
  final int maxConcurrentLiveSlots;
  final int standbyHits;
  final int standbyMisses;
  final int standbyFailures;
  final bool hasStandbyReady;
  final int? activeTransitionId;
}

class DualPlayerStreamProxy implements PlayerStream {
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _volume = StreamController<double>.broadcast();
  final _rate = StreamController<double>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _buffer = StreamController<Duration>.broadcast();
  final _error = StreamController<String>.broadcast();
  final _videoParams = StreamController<VideoParams>.broadcast();
  final _width = StreamController<int?>.broadcast();
  final _height = StreamController<int?>.broadcast();
  final _log = StreamController<PlayerLog>.broadcast();
  final _playlist = StreamController<Playlist>.broadcast();
  final _audioParams = StreamController<AudioParams>.broadcast();
  final _audioBitrate = StreamController<double?>.broadcast();
  final _audioDevice = StreamController<AudioDevice>.broadcast();
  final _audioDevices = StreamController<List<AudioDevice>>.broadcast();
  final _track = StreamController<Track>.broadcast();
  final _tracks = StreamController<Tracks>.broadcast();
  final _subtitle = StreamController<List<String>>.broadcast();
  final _pitch = StreamController<double>.broadcast();
  final _playlistMode = StreamController<PlaylistMode>.broadcast();
  final _shuffle = StreamController<bool>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _disposed = false;

  void _listen<T>(Stream<T> Function() getter, StreamController<T> target) {
    try {
      final source = getter();
      _subscriptions.add(
        source.listen((value) {
          if (!_disposed && !target.isClosed) {
            target.add(value);
          }
        }, onError: (Object _) {}),
      );
    } catch (_) {}
  }

  void _safeAdd<T>(StreamController<T> target, T value) {
    if (!_disposed && !target.isClosed) {
      target.add(value);
    }
  }

  void attach(Player source, {bool emitSnapshot = false}) {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    _subscriptions.clear();
    if (_disposed) return;

    final s = source.stream;
    _listen(() => s.playing, _playing);
    _listen(() => s.completed, _completed);
    _listen(() => s.position, _position);
    _listen(() => s.duration, _duration);
    _listen(() => s.volume, _volume);
    _listen(() => s.rate, _rate);
    _listen(() => s.buffering, _buffering);
    _listen(() => s.buffer, _buffer);
    _listen(() => s.error, _error);
    _listen(() => s.videoParams, _videoParams);
    _listen(() => s.width, _width);
    _listen(() => s.height, _height);
    _listen(() => s.log, _log);
    _listen(() => s.playlist, _playlist);
    _listen(() => s.audioParams, _audioParams);
    _listen(() => s.audioBitrate, _audioBitrate);
    _listen(() => s.audioDevice, _audioDevice);
    _listen(() => s.audioDevices, _audioDevices);
    _listen(() => s.track, _track);
    _listen(() => s.tracks, _tracks);
    _listen(() => s.subtitle, _subtitle);
    _listen(() => s.pitch, _pitch);
    _listen(() => s.playlistMode, _playlistMode);
    _listen(() => s.shuffle, _shuffle);

    if (emitSnapshot) {
      final st = source.state;
      _safeAdd(_completed, false);
      _safeAdd(_playing, st.playing);
      _safeAdd(_position, st.position);
      _safeAdd(_duration, st.duration);
      _safeAdd(_buffering, st.buffering);
      _safeAdd(_buffer, st.buffer);
      _safeAdd(_rate, st.rate);
      _safeAdd(_volume, st.volume);
      _safeAdd(_videoParams, st.videoParams);
      _safeAdd(_width, st.width);
      _safeAdd(_height, st.height);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subscriptions) {
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    _subscriptions.clear();
    for (final ctl in <StreamController<dynamic>>[
      _playing,
      _completed,
      _position,
      _duration,
      _volume,
      _rate,
      _buffering,
      _buffer,
      _error,
      _videoParams,
      _width,
      _height,
      _log,
      _playlist,
      _audioParams,
      _audioBitrate,
      _audioDevice,
      _audioDevices,
      _track,
      _tracks,
      _subtitle,
      _pitch,
      _playlistMode,
      _shuffle,
    ]) {
      if (!ctl.isClosed) {
        unawaited(ctl.close());
      }
    }
  }

  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<bool> get completed => _completed.stream;
  @override
  Stream<Duration> get position => _position.stream;
  @override
  Stream<Duration> get duration => _duration.stream;
  @override
  Stream<double> get volume => _volume.stream;
  @override
  Stream<double> get rate => _rate.stream;
  @override
  Stream<bool> get buffering => _buffering.stream;
  @override
  Stream<Duration> get buffer => _buffer.stream;
  @override
  Stream<String> get error => _error.stream;
  @override
  Stream<VideoParams> get videoParams => _videoParams.stream;
  @override
  Stream<int?> get width => _width.stream;
  @override
  Stream<int?> get height => _height.stream;
  @override
  Stream<PlayerLog> get log => _log.stream;
  @override
  Stream<Playlist> get playlist => _playlist.stream;
  @override
  Stream<AudioParams> get audioParams => _audioParams.stream;
  @override
  Stream<double?> get audioBitrate => _audioBitrate.stream;
  @override
  Stream<AudioDevice> get audioDevice => _audioDevice.stream;
  @override
  Stream<List<AudioDevice>> get audioDevices => _audioDevices.stream;
  @override
  Stream<Track> get track => _track.stream;
  @override
  Stream<Tracks> get tracks => _tracks.stream;
  @override
  Stream<List<String>> get subtitle => _subtitle.stream;
  @override
  Stream<double> get pitch => _pitch.stream;
  @override
  Stream<PlaylistMode> get playlistMode => _playlistMode.stream;
  @override
  Stream<bool> get shuffle => _shuffle.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class DualPlayerFacade implements Player {
  DualPlayerFacade(this._pool);

  final DualPlayerPool _pool;
  final DualPlayerStreamProxy _stream = DualPlayerStreamProxy();

  Player get rawPlayer => _pool.activeSlot.player;

  void attachActive(PlayerSlot slot, {bool emitSnapshot = false}) {
    _stream.attach(slot.player, emitSnapshot: emitSnapshot);
  }

  void disposeProxy() {
    _stream.dispose();
  }

  @override
  PlayerStream get stream => _stream;

  @override
  PlayerState get state => rawPlayer.state;

  @override
  PlatformPlayer? get platform => rawPlayer.platform;

  @override
  Future<void> open(Playable playable, {bool play = true}) =>
      rawPlayer.open(playable, play: play);

  @override
  Future<void> play() => rawPlayer.play();

  @override
  Future<void> pause() => rawPlayer.pause();

  @override
  Future<void> playOrPause() => rawPlayer.playOrPause();

  @override
  Future<void> stop() => rawPlayer.stop();

  @override
  Future<void> seek(Duration duration) => rawPlayer.seek(duration);

  @override
  Future<void> setRate(double rate) => rawPlayer.setRate(rate);

  @override
  Future<void> setVolume(double volume) => rawPlayer.setVolume(volume);

  @override
  Future<void> setPitch(double pitch) => rawPlayer.setPitch(pitch);

  @override
  Future<void> setAudioTrack(AudioTrack track) =>
      rawPlayer.setAudioTrack(track);

  @override
  Future<void> setVideoTrack(VideoTrack track) =>
      rawPlayer.setVideoTrack(track);

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      rawPlayer.setSubtitleTrack(track);

  @override
  Future<void> setAudioDevice(AudioDevice audioDevice) =>
      rawPlayer.setAudioDevice(audioDevice);

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) =>
      rawPlayer.setPlaylistMode(playlistMode);

  @override
  Future<void> setShuffle(bool shuffle) => rawPlayer.setShuffle(shuffle);

  @override
  Future<int> get handle => rawPlayer.handle;

  @override
  Future<void> dispose() => _pool.disposeAll();

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isGetter) return null;
    if (invocation.isMethod) return Future<void>.value();
    return null;
  }
}

class DualPlayerPool extends ChangeNotifier {
  DualPlayerPool({
    required bool enabled,
    required this.createRawPlayer,
    required this.createVideoController,
    this.configureNativePlayer,
    this.prepareStandbyPlan,
    this.releaseSession,
    this.onActiveSlotChanged,
    this.deferTextureDispose = true,
  }) {
    _enabled = enabled;
    _facade = DualPlayerFacade(this);
    _activeSlot = _spawnSlot();
    _facade.attachActive(_activeSlot);
    _recordLiveSlots();
  }

  final Player Function() createRawPlayer;
  final VideoController? Function(Player player) createVideoController;
  final Future<void> Function(Player player, PlaybackPlan plan)?
  configureNativePlayer;
  final Future<({PlaybackPlan plan, Future<void> Function()? cleanup})>
  Function(PlaybackPlan plan)?
  prepareStandbyPlan;
  final Future<void> Function(String session)? releaseSession;
  final void Function(PlayerSlot activeSlot)? onActiveSlotChanged;
  final bool deferTextureDispose;

  late final DualPlayerFacade _facade;
  late PlayerSlot _activeSlot;
  PlayerSlot? _standbySlot;
  PlayerSlot? _outgoingSlot;
  DualPlayerTransition? _transition;
  Timer? _transitionSafetyTimer;

  late bool _enabled;
  bool _disposed = false;
  bool _singletonFactoryDetected = false;
  int _nextSlotId = 1;
  int _standbyTicket = 0;
  int _transitionSeq = 0;
  Future<void>? _standbyPrepareFuture;
  final Set<VoidCallback> _waitAbortCallbacks = <VoidCallback>{};
  final Set<PlayerSlot> _retiringSlots = <PlayerSlot>{};
  final List<Future<void>> _pendingDisposals = <Future<void>>[];

  int _createdCount = 0;
  int _disposedCount = 0;
  int _standbyHits = 0;
  int _standbyMisses = 0;
  int _standbyFailures = 0;
  int _maxConcurrentLiveSlots = 0;

  DualPlayerFacade get facade => _facade;
  PlayerSlot get activeSlot => _activeSlot;
  PlayerSlot? get standbySlot => _standbySlot;
  PlayerSlot? get outgoingSlot => _outgoingSlot;
  DualPlayerTransition? get transition => _transition;
  bool get enabled => _enabled;
  bool get isDisposed => _disposed;
  bool get canUseDualSlots =>
      _enabled && !_disposed && !_singletonFactoryDetected;

  int get createdCount => _createdCount;
  int get disposedCount => _disposedCount;
  int get standbyHits => _standbyHits;
  int get standbyMisses => _standbyMisses;
  int get standbyFailures => _standbyFailures;
  int get maxConcurrentLiveSlots => _maxConcurrentLiveSlots;

  int get liveSlotCount {
    final ids = <int>{};
    if (!_activeSlot.disposed && !_activeSlot.sharedSingleton) {
      ids.add(_activeSlot.id);
    }
    final standby = _standbySlot;
    if (standby != null && !standby.disposed && !standby.sharedSingleton) {
      ids.add(standby.id);
    }
    final outgoing = _outgoingSlot;
    if (outgoing != null && !outgoing.disposed && !outgoing.sharedSingleton) {
      ids.add(outgoing.id);
    }
    for (final retiring in _retiringSlots) {
      if (!retiring.disposed && !retiring.sharedSingleton) {
        ids.add(retiring.id);
      }
    }
    return ids.length;
  }

  bool hasReadyStandbyFor(int episodeIndex) {
    final slot = _standbySlot;
    return slot != null &&
        !slot.disposed &&
        slot.ready &&
        slot.episodeIndex == episodeIndex;
  }

  List<PlayerSlot> get mountedSlots {
    final list = <PlayerSlot>[];
    final standby = _standbySlot;
    if (standby != null && !standby.disposed && standby.ready) {
      list.add(standby);
    }
    final outgoing = _outgoingSlot;
    if (outgoing != null && !outgoing.disposed) {
      list.add(outgoing);
    }
    if (!_activeSlot.disposed) {
      list.add(_activeSlot);
    }
    list.sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  DualPlayerDiagnostics get diagnostics => DualPlayerDiagnostics(
    enabled: _enabled,
    createdCount: _createdCount,
    disposedCount: _disposedCount,
    liveSlotCount: liveSlotCount,
    maxConcurrentLiveSlots: _maxConcurrentLiveSlots,
    standbyHits: _standbyHits,
    standbyMisses: _standbyMisses,
    standbyFailures: _standbyFailures,
    hasStandbyReady: _standbySlot?.ready == true,
    activeTransitionId: _transition?.id,
  );

  static String mediaKeyFor(PlaybackPlan plan) =>
      '${plan.url}\u0000${plan.decryptionKey}';

  PlayerSlot _spawnSlot() {
    final raw = createRawPlayer();
    final video = createVideoController(raw);
    _createdCount++;
    final slot = PlayerSlot(id: _nextSlotId++, player: raw, video: video);
    return slot;
  }

  PlayerSlot? _spawnDistinctSlot() {
    if (_disposed || _singletonFactoryDetected) return null;
    final raw = createRawPlayer();
    if (identical(raw, _activeSlot.player) ||
        identical(raw, _standbySlot?.player) ||
        identical(raw, _outgoingSlot?.player)) {
      _singletonFactoryDetected = true;
      return null;
    }
    final video = createVideoController(raw);
    _createdCount++;
    final slot = PlayerSlot(id: _nextSlotId++, player: raw, video: video);
    _recordLiveSlots();
    return slot;
  }

  void _recordLiveSlots() {
    final live = liveSlotCount;
    if (live > _maxConcurrentLiveSlots) {
      _maxConcurrentLiveSlots = live;
    }
  }

  void setEnabled(bool value) {
    if (_disposed || _enabled == value) return;
    _enabled = value;
    if (!value) {
      clearStandby();
      finishOutgoingImmediately();
    }
    notifyListeners();
  }

  void markActiveEpisode(int episodeIndex, PlaybackPlan? plan) {
    _activeSlot.episodeIndex = episodeIndex;
    _activeSlot.plan = plan;
    _activeSlot.mediaKey = plan != null ? mediaKeyFor(plan) : null;
    _activeSlot.ready = plan != null;
  }

  void clearStandby({bool releaseOwnedSession = true}) {
    _standbyTicket++;
    _standbyPrepareFuture = null;
    final stale = _standbySlot;
    _standbySlot = null;
    if (stale != null) {
      if (!_disposed) notifyListeners();
      _retireSlot(stale, releaseOwnedSession: releaseOwnedSession);
    }
  }

  Future<void> prepareStandby({
    required int episodeIndex,
    required PlaybackPlan plan,
    required double rate,
    bool ownsPlanSession = false,
  }) {
    if (!canUseDualSlots || plan.url.isEmpty) {
      return Future<void>.value();
    }
    final key = mediaKeyFor(plan);
    final existing = _standbySlot;
    if (existing != null &&
        !existing.disposed &&
        existing.episodeIndex == episodeIndex &&
        existing.mediaKey == key) {
      if (existing.ready) return Future<void>.value();
      if (existing.preparing && _standbyPrepareFuture != null) {
        return _standbyPrepareFuture!;
      }
    }

    clearStandby();
    final ticket = ++_standbyTicket;
    final candidate = _spawnDistinctSlot();
    if (candidate == null) {
      return Future<void>.value();
    }
    candidate.episodeIndex = episodeIndex;
    candidate.plan = plan;
    candidate.mediaKey = key;
    candidate.preparing = true;
    candidate.ownsPlanSession = ownsPlanSession;
    _standbySlot = candidate;
    _recordLiveSlots();

    final future = () async {
      try {
        var effectivePlan = plan;
        if (prepareStandbyPlan != null) {
          final prepared = await prepareStandbyPlan!(plan);
          effectivePlan = prepared.plan;
          candidate.onDisposeExtra = prepared.cleanup;
          candidate.plan = effectivePlan;
        }
        if (_disposed || !_enabled || ticket != _standbyTicket) {
          _discardCandidate(candidate);
          return;
        }
        final raw = candidate.player;
        if (raw is LunaExoPlayer) {
          raw.setMixWithOthers(true);
        }
        await raw.setVolume(0).catchError((Object _) {});
        if (_disposed || !_enabled || ticket != _standbyTicket) {
          _discardCandidate(candidate);
          return;
        }
        if (configureNativePlayer != null) {
          await configureNativePlayer!(raw, effectivePlan);
        }
        if (_disposed || !_enabled || ticket != _standbyTicket) {
          _discardCandidate(candidate);
          return;
        }
        await raw.open(
          Media(
            effectivePlan.url,
            httpHeaders: effectivePlan.headers,
            extras: {'decryptionKey': effectivePlan.decryptionKey},
          ),
          play: false,
        );
        if (_disposed || !_enabled || ticket != _standbyTicket) {
          _discardCandidate(candidate);
          return;
        }
        await raw.setVolume(0).catchError((Object _) {});
        await raw.setRate(rate).catchError((Object _) {});
        await _waitSlotFrameReady(candidate, fast: true);
        if (_disposed || !_enabled || ticket != _standbyTicket) {
          _discardCandidate(candidate);
          return;
        }
        candidate.preparing = false;
        candidate.ready = true;
        DiaryService.add(
          '[DualPlayer] 备用播放器已预加载就绪: 槽位=#${candidate.id}, index=$episodeIndex',
        );
        if (!_disposed) notifyListeners();
      } catch (e) {
        _standbyFailures++;
        DiaryService.add(
          '[DualPlayer] 备用播放器预加载降级（不影响主播放）: index=$episodeIndex, err=$e',
        );
        _discardCandidate(candidate);
      } finally {
        if (ticket == _standbyTicket) {
          _standbyPrepareFuture = null;
        }
      }
    }();
    _standbyPrepareFuture = future;
    return future;
  }

  void _discardCandidate(PlayerSlot candidate) {
    final wasStandby = identical(_standbySlot, candidate);
    if (wasStandby) {
      _standbySlot = null;
      if (!_disposed) notifyListeners();
    }
    _retireSlot(candidate, releaseOwnedSession: candidate.ownsPlanSession);
  }

  Future<PlaybackPlan?> tryPromoteStandby({
    required int targetIndex,
    required double volume,
    required double rate,
    required bool shouldPlay,
    required int direction,
    required bool animate,
    double fromOffsetY = 0.0,
    double startPosition = 0.0,
    bool Function()? isCancelled,
  }) async {
    if (!canUseDualSlots) return null;
    var candidate = _standbySlot;
    if (candidate == null ||
        candidate.disposed ||
        candidate.episodeIndex != targetIndex) {
      _standbyMisses++;
      return null;
    }

    if (candidate.preparing && _standbyPrepareFuture != null) {
      await _standbyPrepareFuture!.timeout(
        const Duration(milliseconds: 650),
        onTimeout: () {},
      );
      if (_disposed || (isCancelled?.call() ?? false)) return null;
      candidate = _standbySlot;
      if (candidate == null ||
          candidate.disposed ||
          !candidate.ready ||
          candidate.episodeIndex != targetIndex) {
        _standbyMisses++;
        return null;
      }
    }

    if (!candidate.ready || candidate.plan == null) {
      _standbyMisses++;
      return null;
    }

    _standbyTicket++;
    _standbyPrepareFuture = null;
    _standbySlot = null;
    candidate.ownsPlanSession = false;
    _standbyHits++;

    if (startPosition > 0) {
      await candidate.player
          .seek(Duration(milliseconds: (startPosition * 1000).round()))
          .catchError((Object _) {});
      if (_disposed || (isCancelled?.call() ?? false)) {
        _retireSlot(candidate, releaseOwnedSession: false);
        return null;
      }
    }

    await _commitSlotSwap(
      incoming: candidate,
      volume: volume,
      rate: rate,
      shouldPlay: shouldPlay,
      direction: direction,
      animate: animate,
      fromOffsetY: fromOffsetY,
    );
    return candidate.plan;
  }

  Future<bool> openInFreshSlot({
    required int targetIndex,
    required PlaybackPlan plan,
    required double volume,
    required double rate,
    required bool shouldPlay,
    required int direction,
    required bool animate,
    double fromOffsetY = 0.0,
    double startPosition = 0.0,
    bool Function()? isCancelled,
  }) async {
    if (!canUseDualSlots) return false;
    clearStandby();

    final candidate = _spawnDistinctSlot();
    if (candidate == null) return false;
    candidate.episodeIndex = targetIndex;
    candidate.plan = plan;
    candidate.mediaKey = mediaKeyFor(plan);
    candidate.preparing = true;

    try {
      final raw = candidate.player;
      if (raw is LunaExoPlayer) {
        raw.setMixWithOthers(true);
      }
      await raw.setVolume(0).catchError((Object _) {});
      if (_disposed || (isCancelled?.call() ?? false)) {
        _retireSlot(candidate, releaseOwnedSession: false);
        return false;
      }
      if (configureNativePlayer != null) {
        await configureNativePlayer!(raw, plan);
      }
      if (_disposed || (isCancelled?.call() ?? false)) {
        _retireSlot(candidate, releaseOwnedSession: false);
        return false;
      }
      await raw.open(
        Media(
          plan.url,
          httpHeaders: plan.headers,
          extras: {'decryptionKey': plan.decryptionKey},
          start: startPosition > 0
              ? Duration(milliseconds: (startPosition * 1000).round())
              : null,
        ),
        play: false,
      );
      if (_disposed || (isCancelled?.call() ?? false)) {
        _retireSlot(candidate, releaseOwnedSession: false);
        return false;
      }
      await _waitSlotFrameReady(candidate, fast: true);
      if (_disposed || (isCancelled?.call() ?? false)) {
        _retireSlot(candidate, releaseOwnedSession: false);
        return false;
      }
      candidate.preparing = false;
      candidate.ready = true;
      await _commitSlotSwap(
        incoming: candidate,
        volume: volume,
        rate: rate,
        shouldPlay: shouldPlay,
        direction: direction,
        animate: animate,
        fromOffsetY: fromOffsetY,
      );
      return true;
    } catch (e) {
      DiaryService.add(
        '[DualPlayer] 新槽位加载失败，回退单槽位打开: index=$targetIndex, err=$e',
      );
      _retireSlot(candidate, releaseOwnedSession: false);
      return false;
    }
  }

  Future<void> _commitSlotSwap({
    required PlayerSlot incoming,
    required double volume,
    required double rate,
    required bool shouldPlay,
    required int direction,
    required bool animate,
    required double fromOffsetY,
  }) async {
    finishOutgoingImmediately();

    final outgoing = _activeSlot;
    unawaited(outgoing.player.setVolume(0).catchError((Object _) {}));
    unawaited(outgoing.player.pause().catchError((Object _) {}));

    final rawIncoming = incoming.player;
    if (rawIncoming is LunaExoPlayer) {
      rawIncoming.setMixWithOthers(false);
    }

    _activeSlot = incoming;
    _outgoingSlot = animate ? outgoing : null;

    _facade.attachActive(incoming, emitSnapshot: true);
    onActiveSlotChanged?.call(incoming);

    await rawIncoming.setVolume(volume).catchError((Object _) {});
    await rawIncoming.setRate(rate).catchError((Object _) {});
    if (shouldPlay) {
      await rawIncoming.play().catchError((Object _) {});
    }

    if (animate) {
      final transitionId = ++_transitionSeq;
      _transition = DualPlayerTransition(
        id: transitionId,
        direction: direction >= 0 ? 1 : -1,
        fromOffsetY: fromOffsetY,
        outgoingSlotId: outgoing.id,
        incomingSlotId: incoming.id,
        animate: true,
      );
      _transitionSafetyTimer?.cancel();
      _transitionSafetyTimer = Timer(const Duration(milliseconds: 650), () {
        if (!_disposed && _transition?.id == transitionId) {
          completeTransition(transitionId);
        }
      });
      _recordLiveSlots();
      if (!_disposed) notifyListeners();
    } else {
      _transition = null;
      _recordLiveSlots();
      if (!_disposed) notifyListeners();
      _retireSlot(outgoing, releaseOwnedSession: false);
    }
  }

  void completeTransition(int transitionId) {
    if (_transition?.id != transitionId) return;
    _transitionSafetyTimer?.cancel();
    _transitionSafetyTimer = null;
    final outgoing = _outgoingSlot;
    _outgoingSlot = null;
    _transition = null;
    if (!_disposed) notifyListeners();
    if (outgoing != null) {
      _retireSlot(outgoing, releaseOwnedSession: false);
    }
  }

  void finishOutgoingImmediately() {
    _transitionSafetyTimer?.cancel();
    _transitionSafetyTimer = null;
    final outgoing = _outgoingSlot;
    final hadTransition = _transition != null;
    _outgoingSlot = null;
    _transition = null;
    if (outgoing != null) {
      if (!_disposed) notifyListeners();
      _retireSlot(outgoing, releaseOwnedSession: false);
    } else if (hadTransition && !_disposed) {
      notifyListeners();
    }
  }

  void _abortPendingWaits() {
    for (final cancel in _waitAbortCallbacks.toList()) {
      cancel();
    }
    _waitAbortCallbacks.clear();
  }

  void cancelPending() {
    _standbyTicket++;
    _standbyPrepareFuture = null;
    _abortPendingWaits();
    clearStandby();
  }

  Future<void> _waitSlotFrameReady(
    PlayerSlot slot, {
    required bool fast,
  }) async {
    if (_disposed || slot.disposed) return;
    final abort = Completer<void>();
    void triggerAbort() {
      if (!abort.isCompleted) abort.complete();
    }

    _waitAbortCallbacks.add(triggerAbort);
    try {
      final player = slot.player;
      if (player is LunaExoPlayer) {
        try {
          await Future.any<void>([
            player.waitForVideoFrame(),
            abort.future,
          ]).timeout(Duration(milliseconds: fast ? 360 : 520));
        } catch (_) {}
        return;
      }
      final video = slot.video;
      if (video == null) return;
      final ready = Completer<void>();
      StreamSubscription<VideoParams>? paramSub;
      void check() {
        if (ready.isCompleted) return;
        if (_disposed || slot.disposed) {
          ready.complete();
          return;
        }
        final hasDims =
            (player.state.width ?? 0) > 0 &&
            player.state.duration > Duration.zero;
        if (hasDims) ready.complete();
      }

      try {
        paramSub = player.stream.videoParams.listen((_) => check());
      } catch (_) {}
      check();
      await Future.any<void>([
        ready.future,
        abort.future,
      ]).timeout(Duration(milliseconds: fast ? 260 : 500), onTimeout: () {});
      await paramSub?.cancel();
      if (_disposed || slot.disposed) return;
      try {
        await Future.any<void>([
          video.waitUntilFirstFrameRendered,
          abort.future,
        ]).timeout(Duration(milliseconds: fast ? 220 : 350));
      } catch (_) {}
    } finally {
      _waitAbortCallbacks.remove(triggerAbort);
    }
  }

  void _retireSlot(PlayerSlot slot, {required bool releaseOwnedSession}) {
    if (slot.disposed) return;
    if (!_retiringSlots.add(slot)) return;
    final sessionToRelease = releaseOwnedSession
        ? (slot.plan?.session ?? '')
        : '';
    final task = _disposeSlotAsync(slot, sessionToRelease: sessionToRelease);
    _pendingDisposals.add(task);
    task.whenComplete(() {
      _pendingDisposals.remove(task);
    });
  }

  Future<void> _disposeSlotAsync(
    PlayerSlot slot, {
    required String sessionToRelease,
  }) async {
    try {
      if (slot.disposed) return;
      final player = slot.player;
      if (player is LunaExoPlayer) {
        player.prepareForDispose();
      } else {
        await player.setVolume(0).catchError((Object _) {});
        await player.pause().catchError((Object _) {});
      }

      if (deferTextureDispose && !_disposed) {
        await _waitForNextPostFrame();
      }

      if (!slot.sharedSingleton) {
        if (player is LunaExoPlayer) {
          await player.dispose().catchError((Object _) {});
        } else {
          if (Platform.isIOS || Platform.isMacOS) {
            try {
              final platform = player.platform;
              if (platform is NativePlayer) {
                await platform.command(['stop']);
              }
            } catch (_) {}
          }
          await MpvLifecycleGuard.disposePlayer(
            player,
          ).catchError((Object _) {});
        }
      }

      if (sessionToRelease.isNotEmpty && releaseSession != null) {
        await releaseSession!(sessionToRelease).catchError((Object _) {});
      }
      final extraDispose = slot.onDisposeExtra;
      slot.onDisposeExtra = null;
      if (extraDispose != null) {
        await extraDispose().catchError((Object _) {});
      }
    } finally {
      slot.disposed = true;
      _retiringSlots.remove(slot);
      if (!slot.sharedSingleton) {
        _disposedCount++;
      }
    }
  }

  Future<void> _waitForNextPostFrame() async {
    try {
      final binding = SchedulerBinding.instance;
      if (binding.schedulerPhase == SchedulerPhase.idle &&
          !binding.hasScheduledFrame) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        return;
      }
      final completer = Completer<void>();
      binding.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future.timeout(
        const Duration(milliseconds: 60),
        onTimeout: () {},
      );
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  Future<void> waitForPendingDisposals() async {
    while (_pendingDisposals.isNotEmpty) {
      final batch = List<Future<void>>.from(_pendingDisposals);
      await Future.wait(batch);
    }
  }

  Future<void> disposeAll() async {
    if (_disposed) {
      await waitForPendingDisposals();
      return;
    }
    _disposed = true;
    _standbyTicket++;
    _standbyPrepareFuture = null;
    _abortPendingWaits();
    _transitionSafetyTimer?.cancel();
    _transitionSafetyTimer = null;
    _transition = null;

    _facade.disposeProxy();

    final standby = _standbySlot;
    _standbySlot = null;
    if (standby != null) {
      _retireSlot(standby, releaseOwnedSession: standby.ownsPlanSession);
    }

    final outgoing = _outgoingSlot;
    _outgoingSlot = null;
    if (outgoing != null) {
      _retireSlot(outgoing, releaseOwnedSession: false);
    }

    _retireSlot(_activeSlot, releaseOwnedSession: false);
    await waitForPendingDisposals();
    super.dispose();
  }
}
