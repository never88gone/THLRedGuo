import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' as kit;
import 'package:video_player/video_player.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/core/player/playback_diagnostics.dart';
import 'package:THLRedLook/core/player/mpv_lifecycle_guard.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/player/playback_recovery.dart';

/// 模拟与 media_kit.PlayerStream 接口对齐的流集合
class LunaPlayerStreams implements PlayerStream {
  final StreamController<Duration> positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> durationController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> bufferController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> bufferingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> completedController =
      StreamController<bool>.broadcast();
  final StreamController<String> errorController =
      StreamController<String>.broadcast();
  final StreamController<double> volumeController =
      StreamController<double>.broadcast();
  final StreamController<double> rateController =
      StreamController<double>.broadcast();
  final StreamController<VideoParams> videoParamsController =
      StreamController<VideoParams>.broadcast();
  final StreamController<PlayerLog> logController =
      StreamController<PlayerLog>.broadcast();
  final StreamController<double> pitchController =
      StreamController<double>.broadcast();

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
  Stream<String> get error => errorController.stream;

  @override
  Stream<double> get volume => volumeController.stream;

  @override
  Stream<double> get rate => rateController.stream;

  @override
  Stream<VideoParams> get videoParams => videoParamsController.stream;

  @override
  Stream<PlayerLog> get log => logController.stream;

  @override
  Stream<double> get pitch => pitchController.stream;

  void dispose() {
    positionController.close();
    durationController.close();
    bufferController.close();
    playingController.close();
    bufferingController.close();
    completedController.close();
    errorController.close();
    volumeController.close();
    rateController.close();
    videoParamsController.close();
    logController.close();
    pitchController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isGetter) {
      return const Stream<dynamic>.empty();
    }
    return null;
  }
}

class _LunaVideoPlayerController extends VideoPlayerController {
  _LunaVideoPlayerController.file(super.file, {super.videoPlayerOptions})
    : super.file();

  _LunaVideoPlayerController.networkUrl(
    super.uri, {
    super.formatHint,
    super.httpHeaders,
    super.videoPlayerOptions,
  }) : super.networkUrl();

  final _pendingSeeks = <Future<void>>{};
  bool _retiring = false;
  Future<void>? _releaseFuture;

  @override
  Future<void> seekTo(Duration position) async {
    if (_retiring) return;
    final completion = Completer<void>();
    _pendingSeeks.add(completion.future);
    try {
      await super.seekTo(position);
    } finally {
      _pendingSeeks.remove(completion.future);
      completion.complete();
    }
  }

  @override
  Future<void> dispose() {
    _retiring = true;
    return _releaseFuture ??= () async {
      await Future.wait(_pendingSeeks.toList());
      await super.dispose();
    }();
  }
}

typedef VideoControllerBuilder =
    VideoPlayerController Function({
      required String url,
      Uri? uri,
      VideoFormat? formatHint,
      required Map<String, String> httpHeaders,
    });

/// 采用和 LunaTV-Mobile 完全相同架构的 ExoPlayer (AndroidX Media3) 播放器封装，
/// 同时对上层播控 UI (PlayerControls & TelevisionControls) 暴露完全兼容的 Player 契约。
class LunaExoPlayer implements Player {
  LunaExoPlayer({
    this.initializationTimeout = const Duration(seconds: 30),
    @visibleForTesting this.controllerBuilder,
  }) {
    state = const PlayerState().copyWith(volume: 100.0);
  }

  static final HttpClient _sniffClient = HttpClient()
    ..connectionTimeout = const Duration(milliseconds: 1500)
    ..idleTimeout = const Duration(seconds: 8);
  static final Map<String, ({bool isHls, bool confirmedMp4})> _formatCache = {};

  final VideoControllerBuilder? controllerBuilder;
  VideoPlayerController? _controller;
  final Duration initializationTimeout;
  VoidCallback? _valueListener;
  Timer? _positionPollTimer;
  Timer? _watchdogTimer;
  int _consecutiveZeroSizeTicks = 0;
  int _bufferingEventsCount = 0;
  PlaybackDecoderMode _decoderMode = PlaybackDecoderMode.hardware;
  int _bufferSizeMb = defaultPlaybackBufferSizeMb;
  int _cacheDurationSecs = defaultPlaybackCacheDurationSecs;
  Media? _currentMedia;
  bool _currentPlay = true;

  void setBufferConfig({
    required int bufferSizeMb,
    required int cacheDurationSecs,
  }) {
    _bufferSizeMb = bufferSizeMb.clamp(4, 256);
    _cacheDurationSecs = cacheDurationSecs.clamp(4, 300);
    final backend = _streamPlayer?.platform;
    if (backend is NativePlayer) {
      final backBytes = (_bufferSizeMb ~/ 4).clamp(2, 64) * 1024 * 1024;
      unawaited(
        backend.setProperty('demuxer-readahead-secs', '$_cacheDurationSecs'),
      );
      unawaited(
        backend.setProperty(
          'demuxer-max-bytes',
          '${_bufferSizeMb * 1024 * 1024}',
        ),
      );
      unawaited(backend.setProperty('demuxer-max-back-bytes', '$backBytes'));
    }
  }

  VideoPlayerController? _prewarmedController;
  String? _prewarmedKey;
  bool _prewarmedIsHls = false;
  bool _prewarmedConfirmedMp4 = false;
  Future<void>? _prewarmFuture;
  int _prewarmGeneration = 0;
  bool _allowConcurrentPrewarm = true;
  bool _mixWithOthers = false;

  void setMixWithOthers(bool value) {
    _mixWithOthers = value;
  }

  PlaybackDecoderMode get decoderMode => _decoderMode;
  bool get isHardwareDecoding => _decoderMode == PlaybackDecoderMode.hardware;
  int get bufferingEventsCount => _bufferingEventsCount;

  void setDecoderMode(PlaybackDecoderMode mode) {
    if (_decoderMode == mode) return;
    _decoderMode = mode;
    if (mode != PlaybackDecoderMode.hardware) {
      clearPrepared();
    }
    DiaryService.add('[ExoPlayer] 设置解码模式: ${mode.label}');
  }

  int _openGeneration = 0;
  int _seekSequence = 0;
  int _pendingSeekSequence = 0;
  Future<void> _seekOperations = Future<void>.value();
  Future<void> _lifecycleQueue = Future<void>.value();
  bool _disposed = false;
  Future<void>? _disposeFuture;
  String? _controllerError;
  Player? _streamPlayer;
  kit.VideoController? _streamVideo;
  bool? _streamHwdec;
  final List<StreamSubscription<dynamic>> _streamSubscriptions = [];

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  @override
  PlayerState state = const PlayerState();

  void prepareForDispose() {
    _disposed = true;
    _openGeneration++;
    _prewarmGeneration++;
    _positionPollTimer?.cancel();
    _positionPollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
  }

  String _mediaHeadersKey(Map<String, String> headers) {
    if (headers.isEmpty) return '';
    final entries = headers.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries.map((e) => '${e.key}=${e.value}').join('&');
  }

  String _prewarmCacheKey(String url, Map<String, String> headers) =>
      '$url\u0000${_mediaHeadersKey(headers)}';

  Map<String, String> _resolveHeaders(Media media) {
    final headers = <String, String>{};
    try {
      if (media.httpHeaders != null) {
        headers.addAll(Map<String, String>.from(media.httpHeaders!));
      }
    } catch (_) {}
    if (!headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] =
          'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
    }
    return headers;
  }

  Future<({bool isHls, bool confirmedMp4})> _probeMediaFormat(
    Uri? uri,
    String url,
    Map<String, String> headers,
  ) async {
    final lowerUrl = url.toLowerCase();
    final acceptHeader = headers.entries
        .where((entry) => entry.key.toLowerCase() == 'accept')
        .map((entry) => entry.value.toLowerCase())
        .join(',');
    bool isHls =
        RegExp(
          r'(?:\.|/)m3u8(?:$|[?&/#])|[?&](?:format|type)=m3u8(?:&|$)',
        ).hasMatch(lowerUrl) ||
        lowerUrl.contains('hls') ||
        acceptHeader.contains('mpegurl');
    var confirmedMp4 = false;

    final isLoopbackStream =
        uri != null &&
        (uri.host == '127.0.0.1' ||
            uri.host == 'localhost' ||
            uri.host == '::1') &&
        uri.path.endsWith('.mp4');

    final lowerPath = uri?.path.toLowerCase() ?? '';
    final isKnownContainer =
        lowerPath.endsWith('.mp4') ||
        lowerPath.endsWith('.mkv') ||
        lowerPath.endsWith('.mov') ||
        lowerPath.endsWith('.webm') ||
        lowerPath.endsWith('.flv');
    if (isLoopbackStream || isKnownContainer) {
      confirmedMp4 = lowerPath.endsWith('.mp4') || isLoopbackStream;
      isHls = false;
      return (isHls: isHls, confirmedMp4: confirmedMp4);
    }

    final cached = _formatCache[url];
    if (cached != null) {
      return cached;
    }

    if (!isHls &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      try {
        await (() async {
          final req = await _sniffClient.getUrl(uri);
          headers.forEach((k, v) => req.headers.set(k, v));
          req.headers.set('Range', 'bytes=0-512');
          final resp = await req.close();
          final cType =
              resp.headers.contentType?.toString().toLowerCase() ?? '';
          final chunks = await resp.take(1).toList();
          final firstChunk = chunks.isNotEmpty
              ? String.fromCharCodes(chunks.first)
              : '';
          confirmedMp4 =
              cType.contains('video/mp4') ||
              firstChunk.length >= 8 && firstChunk.substring(4, 8) == 'ftyp';
          DiaryService.add(
            '[Sniff] 探测结果: status=${resp.statusCode}, contentType=$cType, prefix=${firstChunk.length > 20 ? firstChunk.substring(0, 20) : firstChunk}',
          );
          if (cType.contains('mpegurl') || firstChunk.contains('#EXTM3U')) {
            isHls = true;
            DiaryService.add(
              '[Sniff] 自动识别为 HLS 流，注入 formatHint: VideoFormat.hls',
            );
          }
          if (_formatCache.length >= 32) {
            _formatCache.remove(_formatCache.keys.first);
          }
          _formatCache[url] = (isHls: isHls, confirmedMp4: confirmedMp4);
        })().timeout(const Duration(milliseconds: 1800));
      } catch (e) {
        DiaryService.add('[Sniff] 探测警告 (非致命): $e');
      }
    }
    return (isHls: isHls, confirmedMp4: confirmedMp4);
  }

  VideoPlayerController _buildVideoController(
    String url,
    Uri? uri, {
    VideoFormat? formatHint,
    required Map<String, String> headers,
    bool mixWithOthers = false,
  }) {
    final customBuilder = controllerBuilder;
    if (customBuilder != null) {
      return customBuilder(
        url: url,
        uri: uri,
        formatHint: formatHint,
        httpHeaders: headers,
      );
    }
    final effectiveMixWithOthers = !Platform.isIOS && mixWithOthers;
    if (url.startsWith('/') || (uri != null && uri.scheme == 'file')) {
      final filePath = uri != null && uri.scheme == 'file'
          ? uri.toFilePath()
          : url;
      return _LunaVideoPlayerController.file(
        File(filePath),
        videoPlayerOptions: VideoPlayerOptions(
          mixWithOthers: effectiveMixWithOthers,
          allowBackgroundPlayback: true,
        ),
      );
    }
    return _LunaVideoPlayerController.networkUrl(
      uri!,
      formatHint: formatHint,
      httpHeaders: headers,
      videoPlayerOptions: VideoPlayerOptions(
        mixWithOthers: effectiveMixWithOthers,
        allowBackgroundPlayback: true,
      ),
    );
  }

  void clearPrepared() {
    _prewarmGeneration++;
    _prewarmFuture = null;
    final stale = _prewarmedController;
    _prewarmedController = null;
    _prewarmedKey = null;
    if (stale != null) {
      unawaited(_disposeControllerSafely(stale));
    }
  }

  Future<void> prepareNext(Media media) {
    final isAndroid =
        Platform.isAndroid || defaultTargetPlatform == TargetPlatform.android;
    if (_disposed ||
        !_allowConcurrentPrewarm ||
        !isAndroid ||
        _streamPlayer != null ||
        _decoderMode != PlaybackDecoderMode.hardware) {
      return Future<void>.value();
    }
    final url = media.uri;
    final key = media.extras?['decryptionKey']?.toString() ?? '';
    if (url.isEmpty || key.isNotEmpty || url == _currentMedia?.uri) {
      return Future<void>.value();
    }
    final headers = _resolveHeaders(media);
    final cacheKey = _prewarmCacheKey(url, headers);
    if (_prewarmedKey == cacheKey) {
      if (_prewarmedController != null &&
          _prewarmedController!.value.isInitialized) {
        return Future<void>.value();
      }
      if (_prewarmFuture != null) {
        return _prewarmFuture!;
      }
    }

    clearPrepared();
    final gen = _prewarmGeneration;
    _prewarmedKey = cacheKey;

    final future = () async {
      VideoPlayerController? candidate;
      try {
        final uri = Uri.tryParse(url);
        if (uri == null && !url.startsWith('/')) return;
        final probed = await _probeMediaFormat(uri, url, headers);
        if (_disposed || gen != _prewarmGeneration) return;
        final formatHint = probed.isHls ? VideoFormat.hls : null;
        candidate = _buildVideoController(
          url,
          uri,
          formatHint: formatHint,
          headers: headers,
          mixWithOthers: true,
        );
        await candidate.initialize().timeout(const Duration(seconds: 12));
        if (_disposed || gen != _prewarmGeneration) {
          await _disposeControllerSafely(candidate);
          return;
        }
        await candidate.setVolume(0);
        _prewarmedController = candidate;
        _prewarmedIsHls = probed.isHls;
        _prewarmedConfirmedMp4 = probed.confirmedMp4;
        DiaryService.add('[ExoPlayer] 下一集后台预热完成: host=${uri?.host}');
      } catch (e) {
        if (candidate != null) {
          unawaited(_disposeControllerSafely(candidate));
        }
        if (gen == _prewarmGeneration && _prewarmedController == null) {
          _prewarmedKey = null;
        }
        DiaryService.add('[ExoPlayer] 下一集预热跳过（切集时常规加载）: $e');
      } finally {
        if (gen == _prewarmGeneration) {
          _prewarmFuture = null;
        }
      }
    }();
    _prewarmFuture = future;
    return future;
  }

  ({VideoPlayerController controller, bool isHls, bool confirmedMp4})?
  _takePrewarmedController(String cacheKey) {
    final c = _prewarmedController;
    if (c == null || _prewarmedKey != cacheKey) {
      return null;
    }
    _prewarmedController = null;
    _prewarmedKey = null;
    _prewarmFuture = null;
    _prewarmGeneration++;
    if (!c.value.isInitialized) {
      unawaited(_disposeControllerSafely(c));
      return null;
    }
    return (
      controller: c,
      isHls: _prewarmedIsHls,
      confirmedMp4: _prewarmedConfirmedMp4,
    );
  }

  Future<T> _enqueueLifecycle<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _lifecycleQueue = _lifecycleQueue.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> _disposeControllerSafely(
    VideoPlayerController? controller, {
    VoidCallback? listener,
  }) async {
    if (controller == null) return;
    if (listener != null) {
      try {
        controller.removeListener(listener);
      } catch (_) {}
    }
    try {
      await controller.setVolume(0);
    } catch (_) {}
    try {
      await controller.pause();
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}
  }

  Future<void> _disposeNativePlayerSafely(Player? native) async {
    if (native == null) return;
    try {
      await native.setVolume(0);
    } catch (_) {}
    try {
      await native.pause();
    } catch (_) {}
    if (Platform.isIOS || Platform.isMacOS) {
      try {
        final platform = native.platform;
        if (platform is NativePlayer) {
          await platform.command(['stop']);
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    try {
      await MpvLifecycleGuard.disposePlayer(native);
    } catch (_) {}
  }

  Future<void> _fallbackToMediaKit({
    required Media media,
    String? key,
    required bool play,
    required int sourceGeneration,
  }) {
    if (_disposed || sourceGeneration != _openGeneration) {
      return Future<void>.value();
    }
    final fallbackGen = ++_openGeneration;
    return _enqueueLifecycle(() async {
      if (_disposed || fallbackGen != _openGeneration) return;
      await _openWithMediaKitLocked(
        media,
        key: key,
        play: play,
        hwdec: false,
        expectedGen: fallbackGen,
      );
    });
  }

  @override
  final LunaPlayerStreams stream = LunaPlayerStreams();

  @override
  PlatformPlayer? get platform => _streamPlayer?.platform;

  @override
  Future<int> get handle => Future<int>.value(0);

  VideoPlayerController? get controller => _controller;
  bool get streamingDecryption => _streamPlayer != null;
  String get mediaUri {
    final playlist = _streamPlayer?.state.playlist.medias;
    if (playlist != null && playlist.isNotEmpty) return playlist.first.uri;
    return _controller?.dataSource ?? '';
  }

  Future<void> waitForVideoFrame() async {
    final native = _streamPlayer;
    if (native != null && _streamVideo != null) {
      if (native.state.buffering || (native.state.width ?? 0) <= 0) {
        final ready = Completer<void>();
        late final StreamSubscription<bool> bufSub;
        late final StreamSubscription<VideoParams> paramSub;
        void check() {
          if (ready.isCompleted) return;
          if (!native.state.buffering && (native.state.width ?? 0) > 0) {
            ready.complete();
          }
        }

        bufSub = native.stream.buffering.listen((_) => check());
        paramSub = native.stream.videoParams.listen((_) => check());
        check();
        await ready.future.timeout(
          const Duration(milliseconds: 450),
          onTimeout: () {},
        );
        await bufSub.cancel();
        await paramSub.cancel();
      }
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 36),
        onTimeout: () {},
      );
      return;
    }
    final c = _controller;
    if (c != null && c.value.isInitialized) {
      if (c.value.size.width <= 0 || c.value.size.height <= 0) {
        final ready = Completer<void>();
        void listener() {
          if (!ready.isCompleted &&
              c.value.isInitialized &&
              c.value.size.width > 0 &&
              c.value.size.height > 0) {
            ready.complete();
          }
        }

        c.addListener(listener);
        await ready.future.timeout(
          const Duration(milliseconds: 240),
          onTimeout: () {},
        );
        c.removeListener(listener);
      }
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 32),
        onTimeout: () {},
      );
    }
  }

  Future<int> audioTrackCount() async {
    final native = _streamPlayer;
    if (native != null) {
      return native.state.tracks.audio
          .where((track) => track.id != 'auto' && track.id != 'no')
          .length;
    }
    return (await _controller?.getAudioTracks())?.length ?? 0;
  }

  void _attachMediaKitListeners(
    Player native, {
    required Media media,
    String? key,
    required bool play,
    required bool hwdec,
    required int generation,
  }) {
    void mirror<T>(
      Stream<T> input,
      StreamController<T> output, {
      bool repaint = false,
    }) {
      _streamSubscriptions.add(
        input.listen((value) {
          if (_disposed ||
              generation != _openGeneration ||
              !identical(native, _streamPlayer)) {
            return;
          }
          state = native.state;
          _safeAdd(output, value);
          if (repaint) revision.value++;
        }),
      );
    }

    mirror(native.stream.position, stream.positionController);
    mirror(native.stream.duration, stream.durationController);
    mirror(native.stream.buffer, stream.bufferController);
    mirror(native.stream.playing, stream.playingController, repaint: true);
    _streamSubscriptions.add(
      native.stream.buffering.listen((buffering) {
        if (_disposed ||
            generation != _openGeneration ||
            !identical(native, _streamPlayer)) {
          return;
        }
        if (buffering) {
          _bufferingEventsCount++;
          DiaryService.add(
            '[MediaKit] 发生缓冲卡顿等待 (累计卡顿: $_bufferingEventsCount 次)',
          );
        }
        state = native.state;
        _safeAdd(stream.bufferingController, buffering);
        revision.value++;
      }),
    );
    mirror(native.stream.completed, stream.completedController, repaint: true);
    mirror(
      native.stream.videoParams,
      stream.videoParamsController,
      repaint: true,
    );
    mirror(native.stream.error, stream.errorController);
    _streamSubscriptions.add(
      native.stream.log.listen((log) {
        if (_disposed ||
            generation != _openGeneration ||
            !identical(native, _streamPlayer)) {
          return;
        }
        _safeAdd(stream.logController, log);
        final logText = log.text.toLowerCase();
        if (hwdec &&
            (logText.contains('hardware decoding failed') ||
                logText.contains('mediacodec error') ||
                logText.contains('mediacodec failed') ||
                PlaybackRecovery.videoOutputFailed(log.text))) {
          DiaryService.add(
            '[MediaKit] 捕获硬件解码/输出异常: ${log.text}，自动回退到兼容软解引擎...',
          );
          final startPos = native.state.position;
          final recoveryMedia = Media(
            media.uri,
            httpHeaders: media.httpHeaders,
            start: startPos > Duration.zero ? startPos : null,
            extras: media.extras,
          );
          unawaited(
            _fallbackToMediaKit(
              media: recoveryMedia,
              key: key,
              play: play,
              sourceGeneration: generation,
            ).catchError((Object e) {
              DiaryService.add('[MediaKit] 软解回退自愈失败: $e');
              if (!_disposed && generation == _openGeneration) {
                _safeAdd(stream.errorController, log.text);
              }
            }),
          );
          return;
        }
        if (PlaybackRecovery.videoOutputFailed(log.text)) {
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (_disposed ||
                generation != _openGeneration ||
                !identical(native, _streamPlayer)) {
              return;
            }
            if ((native.state.width ?? 0) > 0 &&
                (native.state.height ?? 0) > 0) {
              return;
            }
            _safeAdd(stream.errorController, log.text);
          });
        }
      }),
    );
    mirror(native.stream.volume, stream.volumeController);
    mirror(native.stream.rate, stream.rateController);
  }

  Future<void> _openWithMediaKitLocked(
    Media media, {
    String? key,
    bool play = true,
    bool hwdec = false,
    required int expectedGen,
  }) async {
    if (key != null &&
        key.isNotEmpty &&
        !RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(key)) {
      throw const FormatException('视频内容密钥无效');
    }
    clearPrepared();
    final canReuseNative =
        Platform.isAndroid &&
        _streamPlayer != null &&
        _streamVideo != null &&
        _streamHwdec == hwdec &&
        _controller == null;
    Player native;
    if (canReuseNative) {
      native = _streamPlayer!;
      _watchdogTimer?.cancel();
      _watchdogTimer = null;
      for (final subscription in _streamSubscriptions.toList()) {
        await subscription.cancel();
      }
      _streamSubscriptions.clear();
      state = state.copyWith(completed: false);
      _safeAdd(stream.completedController, false);
    } else {
      await _stopInternal();
      if (_disposed || expectedGen != _openGeneration) return;
      MpvLifecycleGuard.ensureMediaKitInitialized();
      native = MpvLifecycleGuard.createPlayer(
        configuration: PlayerConfiguration(
          bufferSize: _bufferSizeMb * 1024 * 1024,
          logLevel: MPVLogLevel.error,
        ),
      );
      _streamPlayer = native;
      _streamVideo = kit.VideoController(
        native,
        configuration: kit.VideoControllerConfiguration(
          enableHardwareAcceleration: hwdec,
          hwdec: hwdec ? (Platform.isAndroid ? null : 'videotoolbox') : 'no',
        ),
      );
      _streamHwdec = hwdec;
      WidgetsBinding.instance.scheduleFrame();
    }
    if (_disposed || expectedGen != _openGeneration) return;
    final generation = expectedGen;
    final volume = state.volume;
    final rate = state.rate;
    _attachMediaKitListeners(
      native,
      media: media,
      key: key,
      play: play,
      hwdec: hwdec,
      generation: generation,
    );
    try {
      final backend = native.platform as NativePlayer;
      final isLocalMedia =
          media.uri.startsWith('/') || media.uri.startsWith('file://');
      final lavfOptions = <String>[
        if (!isLocalMedia) ...[
          'reconnect=1',
          'reconnect_streamed=1',
          'reconnect_on_http_error=4xx,5xx',
          'reconnect_delay_max=2',
          'rw_timeout=6000000',
        ],
        if (key != null && key.isNotEmpty) 'decryption_key=$key',
      ];
      await backend.setProperty('demuxer-lavf-o', lavfOptions.join(','));
      if (!canReuseNative) {
        await backend.setProperty('network-timeout', '8');
        if (Platform.isIOS || Platform.isMacOS) {
          await backend.setProperty('audio-channels', 'stereo');
          await backend.setProperty('audio-format', 'float');
          await backend.setProperty('audio-stream-silence', 'yes');
          await backend.setProperty('audio-wait-open', '0.1');
          await backend.setProperty('hwdec', hwdec ? 'videotoolbox' : 'no');
        } else if (Platform.isAndroid) {
          if (hwdec) {
            await backend.setProperty('hwdec', 'mediacodec');
            await backend.setProperty('hwdec-codecs', 'all');
          } else {
            await backend.setProperty('hwdec', 'no');
          }
          await backend.setProperty('framedrop', 'vo');
          await backend.setProperty('video-sync', 'audio');
          await backend.setProperty('vd-lavc-fast', 'yes');
          await backend.setProperty('vd-lavc-threads', '4');
          final backBytes = (_bufferSizeMb ~/ 4).clamp(2, 64) * 1024 * 1024;
          await backend.setProperty(
            'demuxer-readahead-secs',
            '$_cacheDurationSecs',
          );
          await backend.setProperty(
            'demuxer-max-bytes',
            '${_bufferSizeMb * 1024 * 1024}',
          );
          await backend.setProperty('demuxer-max-back-bytes', '$backBytes');
          await backend.setProperty('scale', 'bilinear');
          await backend.setProperty('cscale', 'bilinear');
          await backend.setProperty('dscale', 'bilinear');
        }
      }
      await native.setVolume(volume);
      await native.setRate(rate);
      if (_disposed || generation != _openGeneration) {
        if (identical(_streamPlayer, native)) {
          _streamPlayer = null;
          _streamVideo = null;
          _streamHwdec = null;
        }
        for (final subscription in _streamSubscriptions.toList()) {
          await subscription.cancel();
        }
        _streamSubscriptions.clear();
        await _disposeNativePlayerSafely(native);
        return;
      }
      await native.open(media, play: false);
      if (_disposed || generation != _openGeneration) return;
      revision.value++;
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 60),
        onTimeout: () {},
      );
      if (!_disposed && generation == _openGeneration) {
        if (play) {
          final ready = Completer<void>();
          late final StreamSubscription<VideoParams> paramSub;
          void check() {
            if (!ready.isCompleted && (native.state.width ?? 0) > 0) {
              ready.complete();
            }
          }

          paramSub = native.stream.videoParams.listen((_) => check());
          check();
          await ready.future.timeout(
            const Duration(milliseconds: 450),
            onTimeout: () {},
          );
          await paramSub.cancel();
          if (!_disposed && generation == _openGeneration) {
            await native.play();
          }
        }
        _startMediaKitWatchdog(
          native,
          media,
          key: key,
          play: play,
          hwdec: hwdec,
          generation: generation,
        );
      }
    } catch (_) {
      if (identical(native, _streamPlayer)) {
        await _stopInternal();
      } else {
        await _disposeNativePlayerSafely(native);
      }
      rethrow;
    }
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) {
    if (_disposed || playable is! Media) return Future<void>.value();
    final url = playable.uri;
    if (url.isEmpty) return Future<void>.value();
    final requestGen = ++_openGeneration;
    return _enqueueLifecycle(
      () => _openLocked(playable, requestGen: requestGen, play: play),
    );
  }

  Future<void> _openLocked(
    Media media, {
    required int requestGen,
    bool play = true,
  }) async {
    if (_disposed || requestGen != _openGeneration) return;
    final url = media.uri;
    _bufferingEventsCount = 0;
    _currentMedia = media;
    _currentPlay = play;
    final key = media.extras?['decryptionKey']?.toString() ?? '';
    if (key.isNotEmpty) {
      return _openWithMediaKitLocked(
        media,
        key: key,
        play: play,
        hwdec: _decoderMode == PlaybackDecoderMode.hardware,
        expectedGen: requestGen,
      );
    }
    if (_decoderMode == PlaybackDecoderMode.compatible) {
      DiaryService.add('[LunaExoPlayer] 启用兼容模式：采用 MediaKit 软解兼容引擎起播');
      return _openWithMediaKitLocked(
        media,
        play: play,
        hwdec: false,
        expectedGen: requestGen,
      );
    }
    if (_streamPlayer != null) await _stopInternal();
    if (_disposed || requestGen != _openGeneration) return;

    final myGen = requestGen;
    final headers = _resolveHeaders(media);
    final uri = Uri.tryParse(url);
    if (uri == null && !url.startsWith('/')) {
      DiaryService.add('[ExoPlayer] 错误: 无效的播放地址 $url');
      throw Exception('无效的播放地址: $url');
    }

    final cacheKey = _prewarmCacheKey(url, headers);
    if (_prewarmedKey == cacheKey && _prewarmFuture != null) {
      await _prewarmFuture!.timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () {},
      );
      if (_disposed || myGen != _openGeneration) return;
    }

    var prewarmed = _takePrewarmedController(cacheKey);
    if (prewarmed == null) {
      clearPrepared();
    }

    bool isHls = prewarmed?.isHls ?? false;
    var confirmedMp4 = prewarmed?.confirmedMp4 ?? false;
    if (prewarmed == null) {
      final probed = await _probeMediaFormat(uri, url, headers);
      isHls = probed.isHls;
      confirmedMp4 = probed.confirmedMp4;
    }

    if (_disposed || myGen != _openGeneration) {
      if (prewarmed != null) {
        unawaited(_disposeControllerSafely(prewarmed.controller));
      }
      return;
    }

    _pendingSeekSequence = 0;
    _seekOperations = Future<void>.value();
    _positionPollTimer?.cancel();
    _watchdogTimer?.cancel();

    var old = _controller;
    if (old != null) {
      final listener = _valueListener;
      _valueListener = null;
      if (listener != null) {
        try {
          old.removeListener(listener);
        } catch (_) {}
      }
      try {
        await old.setVolume(0);
      } catch (_) {}
      try {
        await old.pause();
      } catch (_) {}
    }

    if (_disposed || myGen != _openGeneration) {
      if (prewarmed != null) {
        unawaited(_disposeControllerSafely(prewarmed.controller));
      }
      return;
    }

    state = state.copyWith(completed: false);
    _safeAdd(stream.completedController, false);

    VideoFormat? formatHint = isHls ? VideoFormat.hls : null;

    DiaryService.add(
      '[ExoPlayer] open(gen=$myGen, prewarmed=${prewarmed != null}): local=${url.startsWith('/') || uri?.scheme == 'file'}, host=${uri?.host}, isHls=$isHls, formatHint=$formatHint',
    );

    VideoPlayerController c;
    if (prewarmed != null) {
      c = prewarmed.controller;
    } else {
      c = _buildVideoController(
        url,
        uri,
        formatHint: formatHint,
        headers: headers,
        mixWithOthers: _mixWithOthers,
      );

      Future<void> releaseOldNow() async {
        final retiring = old;
        old = null;
        if (retiring != null) {
          if (identical(_controller, retiring)) {
            _controller = null;
            revision.value++;
          }
          await _disposeControllerSafely(retiring);
          if (Platform.isAndroid) {
            await Future<void>.delayed(const Duration(milliseconds: 40));
          }
        }
      }

      try {
        DiaryService.add(
          '[ExoPlayer] c.initialize() 开始 (formatHint=$formatHint)...',
        );
        await c.initialize().timeout(initializationTimeout);
        DiaryService.add(
          '[ExoPlayer] c.initialize() 成功! duration=${c.value.duration}, size=${c.value.size}, isInitialized=${c.value.isInitialized}',
        );
      } catch (e, stack) {
        Object activeError = e;
        StackTrace activeStack = stack;
        DiaryService.add('[ExoPlayer] 首次 initialize 失败: $e');
        if (old != null) {
          _allowConcurrentPrewarm = false;
          try {
            await c.dispose();
          } catch (_) {}
          await releaseOldNow();
          if (_disposed || myGen != _openGeneration) return;
          c = _buildVideoController(
            url,
            uri,
            formatHint: formatHint,
            headers: headers,
            mixWithOthers: _mixWithOthers,
          );
          try {
            await c.initialize().timeout(initializationTimeout);
            DiaryService.add(
              '[ExoPlayer] 释放旧解码器后重试 initialize 成功! duration=${c.value.duration}',
            );
          } catch (codecErr, codecStack) {
            activeError = codecErr;
            activeStack = codecStack;
          }
        }
        if (!c.value.isInitialized) {
          if (!confirmedMp4 &&
              uri != null &&
              (uri.scheme == 'http' || uri.scheme == 'https')) {
            final alternateFormat = formatHint == VideoFormat.hls
                ? null
                : VideoFormat.hls;
            DiaryService.add(
              '[ExoPlayer] 启动自愈重试，切换格式为 formatHint=$alternateFormat...',
            );
            try {
              await c.dispose();
            } catch (_) {}
            await releaseOldNow();

            final retryHeaders = Map<String, String>.from(headers);
            if (alternateFormat == VideoFormat.hls) {
              retryHeaders['Accept'] =
                  'application/vnd.apple.mpegurl,application/x-mpegURL,*/*';
            }
            c = _buildVideoController(
              url,
              uri,
              formatHint: alternateFormat,
              headers: retryHeaders,
              mixWithOthers: _mixWithOthers,
            );
            try {
              await c.initialize().timeout(initializationTimeout);
              formatHint = alternateFormat;
              DiaryService.add(
                '[ExoPlayer] 自愈重试成功! duration=${c.value.duration}',
              );
            } catch (retryErr, retryStack) {
              DiaryService.add(
                '[ExoPlayer] 自愈重试依然失败! 异常: $retryErr\n堆栈: $retryStack',
              );
              if (myGen == _openGeneration) {
                _safeAdd(stream.errorController, retryErr.toString());
              }
              try {
                await c.dispose();
              } catch (_) {}
              rethrow;
            }
          } else {
            await releaseOldNow();
            DiaryService.add(
              '[ExoPlayer] c.initialize() 失败! 异常: $activeError\n堆栈: $activeStack',
            );
            if (myGen == _openGeneration) {
              _safeAdd(stream.errorController, activeError.toString());
            }
            try {
              await c.dispose();
            } catch (_) {}
            Error.throwWithStackTrace(activeError, activeStack);
          }
        }
      }
    }

    if (_disposed || myGen != _openGeneration) {
      try {
        await c.dispose();
      } catch (_) {}
      return;
    }

    try {
      await c.setVolume((state.volume / 100.0).clamp(0.0, 1.0));
    } catch (_) {}
    if (state.rate != 1.0) {
      try {
        await c.setPlaybackSpeed(state.rate.clamp(0.25, 4.0));
      } catch (_) {}
    }
    if (media.start != null && media.start! > Duration.zero) {
      try {
        await c.seekTo(media.start!);
      } catch (_) {}
    }

    _controller = c;
    _controllerError = null;
    final dur = c.value.duration;
    final w = c.value.size.width.round();
    final h = c.value.size.height.round();
    final videoParams = VideoParams(w: w, h: h, dw: w, dh: h);
    final initialPosition =
        (media.start != null && media.start! > Duration.zero)
        ? media.start!
        : Duration.zero;

    state = state.copyWith(
      duration: dur,
      position: initialPosition,
      playing: false,
      buffering: c.value.isBuffering,
      width: w > 0 ? w : 1920,
      height: h > 0 ? h : 1080,
      videoParams: videoParams,
    );

    _safeAdd(stream.durationController, dur);
    _safeAdd(stream.positionController, initialPosition);
    _safeAdd(stream.playingController, false);
    _safeAdd(stream.bufferingController, c.value.isBuffering);
    _safeAdd(stream.videoParamsController, videoParams);

    _valueListener = () => _onControllerValue(c);
    c.addListener(_valueListener!);

    // 定时轮询真实播放位置 (与 LunaTV-Mobile 对齐)
    _startPositionPolling();

    // 启动大屏黑屏与首帧无画面自愈看门狗
    _startWatchdog(c, myGen, media, play);

    // 触发视图树挂载新 VideoPlayer 纹理，再统一开声播放，并在后台异步释放旧控制器
    revision.value++;
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(milliseconds: 36),
      onTimeout: () {},
    );
    if (old != null) {
      unawaited(_disposeControllerSafely(old));
      old = null;
    }
    if (_disposed || myGen != _openGeneration || _controller != c) return;

    if (play) {
      try {
        await c.play();
      } catch (_) {}
    }
  }

  void _startPositionPolling() {
    _positionPollTimer?.cancel();
    _positionPollTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      final c = _controller;
      if (c == null || !c.value.isInitialized || !c.value.isPlaying) return;
      final pos = c.value.position;
      if (_pendingSeekSequence == 0 && pos != state.position) {
        state = state.copyWith(position: pos);
        _safeAdd(stream.positionController, pos);
      }
    });
  }

  void _startWatchdog(
    VideoPlayerController c,
    int gen,
    Media media,
    bool play,
  ) {
    _watchdogTimer?.cancel();
    _consecutiveZeroSizeTicks = 0;
    _watchdogTimer = Timer.periodic(const Duration(milliseconds: 1000), (
      timer,
    ) async {
      if (_disposed || gen != _openGeneration || _controller != c) {
        timer.cancel();
        return;
      }
      if (!c.value.isInitialized) return;
      if (c.value.isPlaying && c.value.position > const Duration(seconds: 1)) {
        final size = c.value.size;
        if (size.width == 0 || size.height == 0) {
          _consecutiveZeroSizeTicks++;
          DiaryService.add(
            '[ExoPlayer Watchdog] 警告: 正在播放中但视频画面尺寸为 0x0 (tick=$_consecutiveZeroSizeTicks)',
          );
          if (_consecutiveZeroSizeTicks == 2) {
            DiaryService.add(
              '[ExoPlayer Watchdog] 尝试触发硬解管线冲洗 (Keyframe Flush)...',
            );
            try {
              final pos = c.value.position;
              await c.seekTo(pos);
            } catch (_) {}
          } else if (Platform.isAndroid && _consecutiveZeroSizeTicks >= 3) {
            timer.cancel();
            DiaryService.add(
              '[ExoPlayer Watchdog] 判定电视硬解黑屏无画面：立即激活 MediaKit 软解兼容模式自愈恢复画面！',
            );
            if (!_disposed && gen == _openGeneration) {
              final startPos = c.value.position;
              final recoveryMedia = Media(
                media.uri,
                httpHeaders: media.httpHeaders,
                start: startPos > Duration.zero ? startPos : null,
                extras: media.extras,
              );
              try {
                await _fallbackToMediaKit(
                  media: recoveryMedia,
                  play: play,
                  sourceGeneration: gen,
                );
              } catch (e) {
                DiaryService.add('[ExoPlayer Watchdog] 软解自愈失败: $e');
              }
            }
          }
        } else {
          _consecutiveZeroSizeTicks = 0;
          timer.cancel();
        }
      }
    });
  }

  void _startMediaKitWatchdog(
    Player native,
    Media media, {
    String? key,
    bool play = true,
    bool hwdec = false,
    required int generation,
  }) {
    _watchdogTimer?.cancel();
    _consecutiveZeroSizeTicks = 0;
    if (!hwdec) return;

    _watchdogTimer = Timer.periodic(const Duration(milliseconds: 1000), (
      timer,
    ) async {
      if (_disposed ||
          generation != _openGeneration ||
          !identical(native, _streamPlayer)) {
        timer.cancel();
        return;
      }
      if (native.state.playing &&
          native.state.position > const Duration(seconds: 1)) {
        final w = native.state.videoParams.w ?? 0;
        final h = native.state.videoParams.h ?? 0;
        if (w == 0 || h == 0) {
          _consecutiveZeroSizeTicks++;
          DiaryService.add(
            '[MediaKit Watchdog] 警告: 播放中画面尺寸为 0x0 (tick=$_consecutiveZeroSizeTicks)',
          );
          if (_consecutiveZeroSizeTicks >= 3) {
            timer.cancel();
            DiaryService.add(
              '[MediaKit Watchdog] 判定电视硬解黑屏/无画面：立即激活 MediaKit 软解兼容模式自愈恢复画面！',
            );
            if (!_disposed && generation == _openGeneration) {
              final startPos = native.state.position;
              final recoveryMedia = Media(
                media.uri,
                httpHeaders: media.httpHeaders,
                start: startPos > Duration.zero ? startPos : null,
                extras: media.extras,
              );
              try {
                await _fallbackToMediaKit(
                  media: recoveryMedia,
                  key: key,
                  play: play,
                  sourceGeneration: generation,
                );
              } catch (e) {
                DiaryService.add('[MediaKit Watchdog] 软解自愈失败: $e');
              }
            }
          }
        } else {
          _consecutiveZeroSizeTicks = 0;
          timer.cancel();
        }
      }
    });
  }

  String? _readMpvString(NativePlayer player, String property) {
    if (player.disposed || player.ctx == nullptr) return null;
    final name = property.toNativeUtf8();
    try {
      final value = player.mpv.mpv_get_property_string(player.ctx, name.cast());
      if (value == nullptr) return null;
      try {
        return value.cast<Utf8>().toDartString();
      } finally {
        player.mpv.mpv_free(value.cast());
      }
    } catch (_) {
      return null;
    } finally {
      calloc.free(name);
    }
  }

  Future<PlaybackTechnicalDiagnostics> getDiagnostics({
    int requestedQuality = 0,
    int actualQuality = 0,
    List<int> availableQualities = const [],
    String? mediaHost,
  }) async {
    final native = _streamPlayer;
    final c = _controller;
    final isStream = native != null;
    final engine = isStream
        ? 'MediaKit (libmpv)'
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => 'ExoPlayer (AndroidX Media3)',
            TargetPlatform.iOS || TargetPlatform.macOS => 'AVPlayer',
            _ => 'video_player',
          };

    String decoder = '未知';
    bool? hwActive;
    int? w;
    int? h;
    double? fps;
    int dropped = 0;
    Duration buf = Duration.zero;

    if (isStream) {
      final params = native.state.videoParams;
      w = params.w;
      h = params.h;
      decoder = 'hevc';
      buf = native.state.buffer;

      if (native.platform is NativePlayer) {
        final backend = native.platform as NativePlayer;
        final mpvCodec =
            _readMpvString(backend, 'video-codec') ??
            _readMpvString(backend, 'video-format');
        if (mpvCodec != null && mpvCodec.isNotEmpty) {
          decoder = mpvCodec;
        }
        final hwdecCurrent = _readMpvString(backend, 'hwdec-current');
        if (hwdecCurrent != null &&
            hwdecCurrent != 'no' &&
            hwdecCurrent.isNotEmpty) {
          hwActive = true;
          decoder = '$decoder ($hwdecCurrent)';
        } else {
          hwActive = false;
          decoder = '$decoder (software)';
        }
        final dropStr =
            _readMpvString(backend, 'decoder-frame-drop-count') ??
            _readMpvString(backend, 'frame-drop-count');
        if (dropStr != null) {
          dropped = int.tryParse(dropStr) ?? 0;
        }
        final fpsStr =
            _readMpvString(backend, 'container-fps') ??
            _readMpvString(backend, 'estimated-vf-fps');
        if (fpsStr != null) {
          fps = double.tryParse(fpsStr);
        }
      }
    } else if (c != null && c.value.isInitialized) {
      w = c.value.size.width.toInt();
      h = c.value.size.height.toInt();
      if (defaultTargetPlatform == TargetPlatform.android) {
        final resolved = resolveAndroidExoCodecDiagnostics(
          await _queryAndroidMediaCodecDiagnostics(),
          _decoderMode,
        );
        decoder = resolved.decoder;
        hwActive = resolved.hwActive;
      }
      if (c.value.buffered.isNotEmpty) {
        final last = c.value.buffered.last.end;
        final pos = c.value.position;
        if (last > pos) buf = last - pos;
      }
    }

    return PlaybackTechnicalDiagnostics(
      playerEngine: engine,
      decoderName: decoder,
      isHardwareAccelerated: hwActive,
      videoWidth: w,
      videoHeight: h,
      fps: fps,
      droppedFrames: dropped,
      bufferDuration: buf,
      bufferingEventsCount: _bufferingEventsCount,
      requestedQuality: requestedQuality,
      actualQuality: actualQuality,
      availableQualities: availableQualities,
      isEncrypted:
          streamingDecryption ||
          (mediaUri.contains('crypto') ||
              (c == null &&
                  _currentMedia?.extras?['decryptionKey']
                          ?.toString()
                          .isNotEmpty ==
                      true)),
      mediaHost: mediaHost ?? (Uri.tryParse(mediaUri)?.host),
      timestamp: DateTime.now(),
    );
  }

  void _onControllerValue(VideoPlayerController c) {
    if (_disposed || _controller != c) return;
    final v = c.value;

    bool stateChanged = false;
    final size = v.size;
    final w = size.width.round();
    final h = size.height.round();
    if (w > 0 && h > 0 && (w != state.width || h != state.height)) {
      final vp = VideoParams(w: w, h: h, dw: w, dh: h);
      state = state.copyWith(width: w, height: h, videoParams: vp);
      _safeAdd(stream.videoParamsController, vp);
      stateChanged = true;
    }

    if (v.isPlaying != state.playing) {
      DiaryService.add('[ExoPlayer] isPlaying 变为: ${v.isPlaying}');
      state = state.copyWith(playing: v.isPlaying);
      _safeAdd(stream.playingController, v.isPlaying);
      stateChanged = true;
    }
    if (v.isBuffering != state.buffering) {
      if (v.isBuffering) {
        _bufferingEventsCount++;
        DiaryService.add(
          '[ExoPlayer] 发生缓冲卡顿等待 (累计卡顿: $_bufferingEventsCount 次)',
        );
      }
      DiaryService.add('[ExoPlayer] isBuffering 变为: ${v.isBuffering}');
      state = state.copyWith(buffering: v.isBuffering);
      _safeAdd(stream.bufferingController, v.isBuffering);
      stateChanged = true;
    }
    if (v.hasError) {
      final error = v.errorDescription ?? '视频读取失败';
      if (_controllerError != error) {
        _controllerError = error;
        DiaryService.add('[ExoPlayer] controller error: $error');
        // 当发生底层硬件解码器错误且当前在硬解模式时，自动切换到 MediaKit 软解兼容模式自愈
        if (Platform.isAndroid &&
            _controller == c &&
            !_disposed &&
            _decoderMode == PlaybackDecoderMode.hardware &&
            RegExp(
              r'(MediaCodec|DecoderInitializationException|ERROR_CODE_DECOD(?:ER|ING)|decoder.*(?:fail|error|exception|initializ)|(?:cannot|failed to) decode)',
              caseSensitive: false,
            ).hasMatch(error) &&
            _currentMedia != null) {
          DiaryService.add('[ExoPlayer] 捕获硬件解码异常，自动回退到 MediaKit 兼容软解引擎进行重播...');
          final sourceGen = _openGeneration;
          final lastMedia = _currentMedia!;
          final startPos = v.position;
          final recoveryMedia = Media(
            lastMedia.uri,
            httpHeaders: lastMedia.httpHeaders,
            start: startPos > Duration.zero ? startPos : null,
            extras: lastMedia.extras,
          );
          unawaited(
            _fallbackToMediaKit(
              media: recoveryMedia,
              play: _currentPlay,
              sourceGeneration: sourceGen,
            ).catchError((Object failure) {
              if (!_disposed && identical(_currentMedia, lastMedia)) {
                _safeAdd(stream.errorController, error);
              }
            }),
          );
          return;
        }
        _safeAdd(stream.errorController, error);
      }
    }
    final dur = v.duration;
    if (dur > Duration.zero && dur != state.duration) {
      state = state.copyWith(duration: dur);
      _safeAdd(stream.durationController, dur);
      stateChanged = true;
    }
    final pos = v.position;
    if (_pendingSeekSequence == 0 && pos != state.position) {
      state = state.copyWith(position: pos);
      _safeAdd(stream.positionController, pos);
    }
    if (v.buffered.isNotEmpty) {
      final lastRange = v.buffered.last;
      if (lastRange.end != state.buffer) {
        state = state.copyWith(buffer: lastRange.end);
        _safeAdd(stream.bufferController, state.buffer);
      }
    }
    if (v.isCompleted != state.completed) {
      state = state.copyWith(completed: v.isCompleted);
      _safeAdd(stream.completedController, v.isCompleted);
      stateChanged = true;
    }

    if (stateChanged) {
      revision.value++;
    }
  }

  @override
  Future<void> play() async {
    if (_streamPlayer != null) return _streamPlayer!.play();
    final c = _controller;
    if (c == null) return;
    try {
      await c.play();
    } catch (e) {
      DiaryService.warn('ExoPlayer', 'controller.play() 失败', e);
    }
  }

  @override
  Future<void> pause() async {
    if (_streamPlayer != null) return _streamPlayer!.pause();
    final c = _controller;
    if (c == null) return;
    try {
      await c.pause();
    } catch (e) {
      DiaryService.warn('ExoPlayer', 'controller.pause() 失败', e);
    }
  }

  @override
  Future<void> playOrPause() async {
    if (_streamPlayer != null) return _streamPlayer!.playOrPause();
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration target) async {
    if (_streamPlayer != null) return _streamPlayer!.seek(target);
    final c = _controller;
    if (c == null) return;
    final generation = _openGeneration;
    final sequence = ++_seekSequence;
    final bounded = target < Duration.zero
        ? Duration.zero
        : c.value.duration > Duration.zero && target > c.value.duration
        ? c.value.duration
        : target;
    _pendingSeekSequence = sequence;
    final operation = _seekOperations.catchError((Object _) {}).then((_) async {
      bool current() =>
          !_disposed &&
          _controller == c &&
          generation == _openGeneration &&
          sequence == _seekSequence;
      if (!current()) return;
      try {
        await c.seekTo(bounded);
        if (!current()) return;
        state = state.copyWith(position: bounded);
        _safeAdd(stream.positionController, bounded);
        if (state.completed) {
          state = state.copyWith(completed: false);
          _safeAdd(stream.completedController, false);
        }
      } finally {
        if (current()) _pendingSeekSequence = 0;
      }
    });
    _seekOperations = operation;
    await operation;
  }

  Future<void> refreshPausedFrame() async {
    if (_disposed || _streamPlayer != null || !Platform.isAndroid) return;
    final c = _controller;
    if (c == null ||
        !c.value.isInitialized ||
        c.value.isPlaying ||
        state.playing ||
        state.completed ||
        _pendingSeekSequence != 0) {
      return;
    }
    final generation = _openGeneration;
    final currentPos = c.value.position < Duration.zero
        ? Duration.zero
        : c.value.duration > Duration.zero &&
              c.value.position > c.value.duration
        ? c.value.duration
        : c.value.position;
    await _seekOperations.catchError((Object _) {}).then((_) async {
      if (_disposed ||
          _controller != c ||
          generation != _openGeneration ||
          _pendingSeekSequence != 0 ||
          c.value.isPlaying ||
          state.playing) {
        return;
      }
      try {
        await c.seekTo(currentPos);
      } catch (_) {}
    });
  }

  @override
  Future<void> setRate(double rate) async {
    if (_streamPlayer != null) return _streamPlayer!.setRate(rate);
    final r = rate.clamp(0.25, 4.0);
    state = state.copyWith(rate: r);
    _safeAdd(stream.rateController, r);
    final c = _controller;
    if (c == null) return;
    try {
      await c.setPlaybackSpeed(r);
    } catch (e) {
      DiaryService.warn('ExoPlayer', 'setPlaybackSpeed($r) 失败', e);
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_streamPlayer != null) return _streamPlayer!.setVolume(volume);
    final v = volume.clamp(0.0, 100.0);
    state = state.copyWith(volume: v);
    _safeAdd(stream.volumeController, v);
    final c = _controller;
    if (c == null) return;
    try {
      await c.setVolume(v / 100.0);
    } catch (e) {
      DiaryService.warn('ExoPlayer', 'setVolume($v) 失败', e);
    }
  }

  @override
  Future<void> stop() {
    _openGeneration++;
    _positionPollTimer?.cancel();
    _positionPollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    return _enqueueLifecycle(_stopInternal);
  }

  Future<void> _stopInternal() async {
    clearPrepared();
    _pendingSeekSequence = 0;
    _seekOperations = Future<void>.value();
    _positionPollTimer?.cancel();
    _positionPollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    final c = _controller;
    _controller = null;
    _controllerError = null;
    final native = _streamPlayer;
    _streamPlayer = null;
    _streamVideo = null;
    _streamHwdec = null;
    for (final subscription in _streamSubscriptions.toList()) {
      await subscription.cancel();
    }
    _streamSubscriptions.clear();
    final listener = _valueListener;
    _valueListener = null;
    state = state.copyWith(
      playlist: const Playlist([]),
      playing: false,
      buffering: false,
      completed: false,
      position: Duration.zero,
      duration: Duration.zero,
      buffer: Duration.zero,
    );
    _safeAdd(stream.playingController, false);
    _safeAdd(stream.bufferingController, false);
    _safeAdd(stream.positionController, Duration.zero);
    if (!_disposed) revision.value++;
    await _disposeControllerSafely(c, listener: listener);
    await _disposeNativePlayerSafely(native);
  }

  @override
  Future<void> dispose() => _disposeFuture ??= _disposePlayer();

  Future<void> _disposePlayer() async {
    prepareForDispose();
    await _enqueueLifecycle(_stopInternal);
    stream.dispose();
  }

  Future<Map<String, dynamic>?> _queryAndroidMediaCodecDiagnostics() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    final cached = _androidCodecDiagCache[this];
    if (cached != null) return cached;
    try {
      final raw = await AppDevice.channel
          .invokeMapMethod<String, dynamic>('mediaCodecDiagnostics')
          .timeout(const Duration(milliseconds: 500));
      if (raw != null && raw.isNotEmpty) {
        final normalized = Map<String, dynamic>.from(raw);
        _androidCodecDiagCache[this] = normalized;
        return normalized;
      }
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
    return null;
  }

  void _safeAdd<T>(StreamController<T> ctl, T value) {
    if (!ctl.isClosed) ctl.add(value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isGetter) return null;
    if (invocation.isMethod) return Future<void>.value();
    return null;
  }
}

/// 采用和 LunaTV-Mobile 完全相同架构的 ExoPlayer 视图组件
class LunaExoVideoView extends StatelessWidget {
  const LunaExoVideoView({
    super.key,
    required this.player,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.controls,
  });

  final LunaExoPlayer player;
  final BoxFit fit;
  final Alignment alignment;
  final Widget Function(BuildContext)? controls;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player.revision,
      builder: (context, _) {
        final nativeVideo = player._streamVideo;
        final c = player.controller;
        final hasVideo = c != null && c.value.isInitialized;
        final rawRatio = hasVideo ? c.value.aspectRatio : 16 / 9;
        final ratio = (rawRatio > 0 && !rawRatio.isNaN && !rawRatio.isInfinite)
            ? rawRatio
            : 16 / 9;

        return Stack(
          fit: StackFit.expand,
          children: [
            if (nativeVideo != null)
              kit.Video(
                key: ObjectKey(nativeVideo),
                controller: nativeVideo,
                fit: fit,
                alignment: alignment,
                fill: AppColors.transparent,
                controls: kit.NoVideoControls,
                wakelock: false,
              )
            else if (hasVideo)
              ClipRect(
                child: SizedBox.expand(
                  child: FittedBox(
                    fit: fit,
                    alignment: alignment,
                    child: SizedBox(
                      width: 1000 * ratio,
                      height: 1000,
                      child: VideoPlayer(key: ObjectKey(c), c),
                    ),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            if (controls != null) controls!(context),
          ],
        );
      },
    );
  }
}

final Expando<Map<String, dynamic>> _androidCodecDiagCache =
    Expando<Map<String, dynamic>>('_androidCodecDiagCache');

@visibleForTesting
({String decoder, bool hwActive}) resolveAndroidExoCodecDiagnostics(
  Map<String, dynamic>? diag,
  PlaybackDecoderMode mode,
) {
  final hwFallback = mode == PlaybackDecoderMode.hardware;
  if (diag == null || diag.isEmpty) {
    return (decoder: 'MediaCodec', hwActive: hwFallback);
  }
  String? trimOrNull(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  final hevcHw = trimOrNull(diag['hevcHardware']);
  final avcHw = trimOrNull(diag['avcHardware']);
  final hevcSw = trimOrNull(diag['hevcSoftware']);
  final avcSw = trimOrNull(diag['avcSoftware']);
  final hw = trimOrNull(diag['hardware']);
  final refreshRate = diag['refreshRate'] is num
      ? (diag['refreshRate'] as num).toDouble()
      : null;

  final hasHw = hevcHw != null || avcHw != null;
  final hwActive = hwFallback && hasHw;

  final codecParts = <String>[];
  if (hevcHw != null) {
    codecParts.add('HEVC:$hevcHw');
  } else if (hevcSw != null) {
    codecParts.add('HEVC:$hevcSw(仅软解)');
  }
  if (avcHw != null) {
    codecParts.add('AVC:$avcHw');
  } else if (avcSw != null) {
    codecParts.add('AVC:$avcSw(仅软解)');
  }

  final envParts = <String>[
    ?hw,
    if (refreshRate != null && refreshRate.isFinite && refreshRate > 0)
      '${refreshRate.toStringAsFixed(0)}Hz',
  ];
  final envLabel = envParts.isEmpty ? '' : ' [${envParts.join(' · ')}]';
  final codecLabel = codecParts.isEmpty ? '' : ' (${codecParts.join(' / ')})';
  return (decoder: 'MediaCodec$envLabel$codecLabel', hwActive: hwActive);
}
