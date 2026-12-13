import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/player/encrypted_playback.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';
import 'package:THLRedLook/utils/media/cover_decoder.dart';
import 'package:THLRedLook/utils/privacy/privacy_lock_controller.dart';

class CarPlayBridgeService {
  CarPlayBridgeService({
    MethodChannel? channel,
    EncryptedPlayback Function()? encryptedPlaybackFactory,
    bool? isIosOverride,
  }) : _channel = channel ?? const MethodChannel('duanju/carplay'),
       _encryptedPlaybackFactory =
           encryptedPlaybackFactory ?? EncryptedPlayback.new,
       _isIos = isIosOverride ?? (!kIsWeb && Platform.isIOS);

  static final CarPlayBridgeService instance = CarPlayBridgeService();

  final MethodChannel _channel;
  final EncryptedPlayback Function() _encryptedPlaybackFactory;
  final bool _isIos;

  AppRepository? _repository;
  LocalStore? _store;
  PrivacyLockController? _privacyController;
  JsSourceService? _observedJsService;
  EncryptedPlayback? _encryptedPlayback;

  final Map<Object, VoidCallback> _inAppPauseCallbacks = {};
  final Map<String, DramaDetail> _detailCache = {};
  List<Drama> _cachedRecommendations = const [];
  String _cachedRecommendationSource = '';
  Future<List<Drama>>? _pendingRecommendationsFuture;
  Timer? _notifyDebounce;
  bool _attached = false;

  bool get isSupported => _isIos;

  void bindChannelEarly() {
    if (!_isIos || _attached) return;
    _channel.setMethodCallHandler(handleMethodCall);
    _attached = true;
  }

  void attach({
    required AppRepository repository,
    required LocalStore store,
    PrivacyLockController? privacyController,
  }) {
    if (!_isIos) return;
    _detachListeners();
    _repository = repository;
    _store = store;
    _privacyController = privacyController;
    _observedJsService = JsSourceService.current;

    store.addListener(_scheduleNotifyLibraryChanged);
    privacyController?.addListener(_scheduleNotifyLibraryChanged);
    _observedJsService?.addListener(_scheduleNotifyLibraryChanged);

    if (!_attached) {
      _channel.setMethodCallHandler(handleMethodCall);
      _attached = true;
    }
    _scheduleNotifyLibraryChanged();
  }

  void clearCaches() {
    _detailCache.clear();
    _cachedRecommendations = const [];
    _cachedRecommendationSource = '';
    _pendingRecommendationsFuture = null;
    if (_attached) {
      _scheduleNotifyLibraryChanged();
    }
  }

  void detach() {
    if (!_isIos) return;
    _notifyDebounce?.cancel();
    _notifyDebounce = null;
    _detachListeners();
    if (_attached) {
      _channel.setMethodCallHandler(null);
      _attached = false;
    }
    final encrypted = _encryptedPlayback;
    _encryptedPlayback = null;
    if (encrypted != null) {
      unawaited(encrypted.cancel());
    }
    _repository = null;
    _store = null;
    _privacyController = null;
    _detailCache.clear();
    _cachedRecommendations = const [];
    _cachedRecommendationSource = '';
    _pendingRecommendationsFuture = null;
  }

  void _detachListeners() {
    _store?.removeListener(_scheduleNotifyLibraryChanged);
    _privacyController?.removeListener(_scheduleNotifyLibraryChanged);
    _observedJsService?.removeListener(_scheduleNotifyLibraryChanged);
    _observedJsService = null;
  }

  void registerInAppPauseCallback(Object token, VoidCallback onPause) {
    if (!_isIos) return;
    _inAppPauseCallbacks[token] = onPause;
  }

  void unregisterInAppPauseCallback(Object token) {
    if (!_isIos) return;
    _inAppPauseCallbacks.remove(token);
  }

  Future<void> stopCarPlayPlayback() async {
    if (!_isIos || !_attached) return;
    try {
      await _channel.invokeMethod<void>('stopCarPlayPlayback');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> getConnectionState() async {
    if (!_isIos || !_attached) {
      return const {
        'connected': false,
        'supportsVideoPlayback': false,
        'playing': false,
      };
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getConnectionState',
      );
      return raw ??
          const {
            'connected': false,
            'supportsVideoPlayback': false,
            'playing': false,
          };
    } catch (_) {
      return const {
        'connected': false,
        'supportsVideoPlayback': false,
        'playing': false,
      };
    }
  }

  void _scheduleNotifyLibraryChanged() {
    if (!_isIos || !_attached) return;
    _notifyDebounce?.cancel();
    _notifyDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!_attached) return;
      unawaited(
        _channel
            .invokeMethod<void>('notifyLibraryChanged')
            .catchError((Object _) {}),
      );
    });
  }

  @visibleForTesting
  Future<dynamic> handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'getDashboard':
        return _handleGetDashboard();
      case 'getDramaDetail':
        return _handleGetDramaDetail(_asMap(call.arguments));
      case 'search':
        return _handleSearch(_asMap(call.arguments));
      case 'resolvePlayback':
        return _handleResolvePlayback(_asMap(call.arguments));
      case 'reportProgress':
        return _handleReportProgress(_asMap(call.arguments));
      case 'pauseInAppPlayer':
        return _handlePauseInAppPlayer();
      default:
        throw MissingPluginException('Unsupported CarPlay method: ${call.method}');
    }
  }

  bool get _isLocked =>
      (_privacyController?.isLocked ?? false) || (_store?.locked ?? false);

  String _activeSourceId(LocalStore store) {
    if (store.source.isNotEmpty) return store.source;
    final active = JsSourceService.current?.activeSourceId ?? '';
    return active.isNotEmpty ? active : 'hongguo';
  }

  String _activeSourceName(String sourceId) {
    final active = JsSourceService.current?.activeSource;
    if (active != null && active.name.trim().isNotEmpty) {
      return active.name.trim();
    }
    if (sourceId == 'hongguo') return '红果短剧';
    return '糖葫芦Haw';
  }

  Future<Map<String, dynamic>> _handleGetDashboard() async {
    final repository = _repository;
    final store = _store;
    if (repository == null || store == null) {
      return const {
        'ready': false,
        'locked': false,
        'sourceName': '糖葫芦Haw',
        'history': <Map<String, dynamic>>[],
        'recommendations': <Map<String, dynamic>>[],
        'favorites': <Map<String, dynamic>>[],
        'offlineDramas': <Map<String, dynamic>>[],
      };
    }
    if (_isLocked) {
      return const {
        'ready': false,
        'locked': true,
        'sourceName': '糖葫芦Haw',
        'history': <Map<String, dynamic>>[],
        'recommendations': <Map<String, dynamic>>[],
        'favorites': <Map<String, dynamic>>[],
        'offlineDramas': <Map<String, dynamic>>[],
      };
    }

    final sourceId = _activeSourceId(store);
    final sourceName = _activeSourceName(sourceId);

    final history = store.currentHistory
        .where((entry) => store.allowsSource(entry.drama.source))
        .take(24)
        .map(
          (entry) => {
            'drama': _encodeDrama(entry.drama),
            'episode': entry.episode,
            'position': entry.position,
            'duration': entry.duration,
          },
        )
        .toList();

    final favorites = store.currentFavorites
        .where((drama) => store.allowsSource(drama.source))
        .take(24)
        .map(_encodeDrama)
        .toList();

    final offlineDramas = await _loadOfflineDramas(repository, store);
    final recommendations = await _loadRecommendations(
      repository,
      store,
      sourceId,
    );

    return {
      'ready': true,
      'locked': false,
      'sourceName': sourceName,
      'history': history,
      'recommendations': recommendations.take(24).map(_encodeDrama).toList(),
      'favorites': favorites,
      'offlineDramas': offlineDramas,
    };
  }

  Future<List<Map<String, dynamic>>> _loadOfflineDramas(
    AppRepository repository,
    LocalStore store,
  ) async {
    try {
      final jobs = await repository.downloads();
      final grouped = <String, List<DownloadJob>>{};
      for (final job in jobs) {
        if (!job.completed || !store.allowsSource(job.drama.source)) continue;
        grouped.putIfAbsent(job.drama.id, () => []).add(job);
      }
      final result = <Map<String, dynamic>>[];
      for (final entries in grouped.values) {
        entries.sort((a, b) => a.episode.number.compareTo(b.episode.number));
        final first = entries.first;
        result.add({
          'drama': _encodeDrama(first.drama),
          'downloadedCount': entries.length,
          'firstEpisode': first.episode.number,
        });
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Drama>> _loadRecommendations(
    AppRepository repository,
    LocalStore store,
    String sourceId,
  ) async {
    if (!store.allowsSource(sourceId)) return const [];
    if (_cachedRecommendationSource == sourceId &&
        _cachedRecommendations.isNotEmpty) {
      return _cachedRecommendations;
    }
    try {
      final cachedPage = await repository.cached(sourceId);
      if (cachedPage.items.isNotEmpty) {
        _cachedRecommendationSource = sourceId;
        _cachedRecommendations = cachedPage.items;
        return cachedPage.items;
      }
    } catch (_) {}

    try {
      final fetchFuture = _pendingRecommendationsFuture ??= () async {
        try {
          final page = await repository.catalog(sourceId, page: 1);
          if (page.items.isNotEmpty) {
            _cachedRecommendationSource = sourceId;
            _cachedRecommendations = page.items;
          }
          return page.items;
        } finally {
          _pendingRecommendationsFuture = null;
        }
      }();

      bool timedOut = false;
      final items = await fetchFuture.timeout(
        const Duration(milliseconds: 1800),
        onTimeout: () {
          timedOut = true;
          unawaited(
            fetchFuture.then((loaded) {
              if (loaded.isNotEmpty) {
                _scheduleNotifyLibraryChanged();
              }
            }).catchError((Object _) {}),
          );
          return _cachedRecommendations;
        },
      );
      if (!timedOut) {
        return items;
      }
      return _cachedRecommendations;
    } catch (e) {
      DiaryService.warn('CarPlay', '拉取推荐目录失败', e);
      return _cachedRecommendations;
    }
  }

  Future<Map<String, dynamic>> _handleGetDramaDetail(
    Map<String, dynamic> args,
  ) async {
    final repository = _repository;
    final store = _store;
    if (repository == null || store == null) {
      throw PlatformException(code: 'NOT_READY', message: '数据源尚未初始化完成');
    }
    if (_isLocked) {
      throw PlatformException(code: 'LOCKED', message: '请先在手机上解锁隐私锁');
    }

    final dramaMap = _asMap(args['drama']);
    if (dramaMap.isEmpty) {
      throw PlatformException(code: 'INVALID_ARGS', message: '缺少短剧信息');
    }
    final drama = _decodeDrama(dramaMap);
    if (!store.allowsSource(drama.source)) {
      throw PlatformException(code: 'FORBIDDEN', message: '当前模式不允许访问该数据源');
    }
    final offlineOnly = args['offlineOnly'] == true;

    final completedJobs = await _completedJobsForDrama(repository, drama.id);
    final downloadedSet = completedJobs.map((j) => j.episode.number).toSet();

    DramaDetail? detail;
    if (offlineOnly && completedJobs.isNotEmpty) {
      detail = DramaDetail(
        drama,
        completedJobs.map((j) => j.episode).toList(),
      );
    } else {
      try {
        detail = await repository.detail(drama);
        _detailCache[drama.id] = detail;
      } catch (e) {
        if (completedJobs.isNotEmpty) {
          detail = DramaDetail(
            drama,
            completedJobs.map((j) => j.episode).toList(),
          );
        } else {
          throw PlatformException(
            code: 'DETAIL_FAILED',
            message: e.toString(),
          );
        }
      }
    }

    final watched = store.watched(drama.id);
    return {
      'drama': _encodeDrama(detail.drama),
      'watchedEpisode': watched?.episode ?? 0,
      'watchedPosition': watched?.position ?? 0.0,
      'watchedDuration': watched?.duration ?? 0.0,
      'episodes': [
        for (final ep in detail.episodes)
          {
            'number': ep.number,
            'title': ep.title,
            'downloaded': downloadedSet.contains(ep.number),
          },
      ],
    };
  }

  Future<List<Map<String, dynamic>>> _handleSearch(
    Map<String, dynamic> args,
  ) async {
    final repository = _repository;
    final store = _store;
    if (repository == null || store == null || _isLocked) {
      return const [];
    }
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) return const [];
    final sourceId = _activeSourceId(store);
    if (!store.allowsSource(sourceId)) return const [];

    try {
      final page = await repository.catalog(sourceId, page: 1, query: query);
      return page.items
          .where((d) => store.allowsSource(d.source))
          .take(24)
          .map(_encodeDrama)
          .toList();
    } catch (e) {
      DiaryService.warn('CarPlay', '搜索短剧失败 query=$query', e);
      return const [];
    }
  }

  Future<Map<String, dynamic>> _handleResolvePlayback(
    Map<String, dynamic> args,
  ) async {
    final repository = _repository;
    final store = _store;
    if (repository == null || store == null) {
      throw PlatformException(code: 'NOT_READY', message: '播放引擎尚未就绪');
    }
    if (_isLocked) {
      throw PlatformException(code: 'LOCKED', message: '请先在手机上解锁隐私锁');
    }

    final dramaMap = _asMap(args['drama']);
    if (dramaMap.isEmpty) {
      throw PlatformException(code: 'INVALID_ARGS', message: '缺少短剧参数');
    }
    final drama = _decodeDrama(dramaMap);
    if (!store.allowsSource(drama.source)) {
      throw PlatformException(code: 'FORBIDDEN', message: '当前账户无权播放该数据源');
    }
    final requestedNumber = intValue(args['episodeNumber']);
    final episodeNumber = requestedNumber > 0 ? requestedNumber : 1;
    final preferOffline = args['preferOffline'] == true;

    final completedJobs = await _completedJobsForDrama(repository, drama.id);
    final downloadedMap = {
      for (final job in completedJobs) job.episode.number: job.episode,
    };

    var detail = _detailCache[drama.id];
    if (detail == null && (!preferOffline || !downloadedMap.containsKey(episodeNumber))) {
      try {
        detail = await repository.detail(drama);
        _detailCache[drama.id] = detail;
      } catch (e) {
        if (completedJobs.isNotEmpty) {
          detail = DramaDetail(
            drama,
            completedJobs.map((j) => j.episode).toList(),
          );
        } else {
          throw PlatformException(
            code: 'RESOLVE_DETAIL_FAILED',
            message: e.toString(),
          );
        }
      }
    }

    final allEpisodes = detail?.episodes ??
        completedJobs.map((j) => j.episode).toList();
    Episode? targetEpisode = allEpisodes
        .where((ep) => ep.number == episodeNumber)
        .firstOrNull;
    targetEpisode ??= downloadedMap[episodeNumber] ?? allEpisodes.firstOrNull;

    if (targetEpisode == null) {
      throw PlatformException(
        code: 'EPISODE_NOT_FOUND',
        message: '未找到第 $episodeNumber 集',
      );
    }

    final resolvedDrama = detail?.drama ?? drama;
    PlaybackPlan? plan;
    try {
      plan = await repository.localPlayback(resolvedDrama, targetEpisode);
    } catch (_) {
      plan = null;
    }

    if (plan == null || plan.url.isEmpty) {
      if (preferOffline && detail == null) {
        throw PlatformException(
          code: 'OFFLINE_MISSING',
          message: '未找到本地离线视频文件',
        );
      }
      try {
        plan = await repository.resolve(
          resolvedDrama,
          targetEpisode,
          quality: store.playbackPreferences.quality,
        );
      } catch (e) {
        throw PlatformException(
          code: 'RESOLVE_FAILED',
          message: e.toString(),
        );
      }
    }

    if (plan.url.isEmpty) {
      throw PlatformException(code: 'EMPTY_URL', message: '未获取到可用视频流地址');
    }

    var effectivePlan = plan;
    if (effectivePlan.decryptionKey.isNotEmpty) {
      final decryptor = _encryptedPlayback ??= _encryptedPlaybackFactory();
      try {
        effectivePlan = await decryptor.prepare(effectivePlan);
      } catch (e) {
        throw PlatformException(
          code: 'DECRYPT_FAILED',
          message: '加密视频流准备失败: $e',
        );
      }
    } else if (_encryptedPlayback != null) {
      unawaited(_encryptedPlayback!.cancel());
    }

    final watched = store.watched(resolvedDrama.id);
    final resumePosition =
        (watched != null &&
            watched.episode == targetEpisode.number &&
            !watched.finished)
        ? watched.position
        : 0.0;
    final prefs = store.playbackPreferences;

    DiaryService.add(
      '[CarPlay] 启动车载视频播放: 剧=${resolvedDrama.title}, 集=${targetEpisode.number}, local=${effectivePlan.local}',
    );

    return {
      'url': effectivePlan.url,
      'headers': effectivePlan.headers,
      'local': effectivePlan.local,
      'drama': _encodeDrama(resolvedDrama),
      'episodeNumber': targetEpisode.number,
      'episodeTitle': targetEpisode.title,
      'resumePosition': resumePosition,
      'autoAdvance': prefs.autoAdvance,
      'speed': prefs.speed,
      'episodes': [
        for (final ep in allEpisodes)
          {
            'number': ep.number,
            'title': ep.title,
            'downloaded': downloadedMap.containsKey(ep.number),
          },
      ],
    };
  }

  Future<bool> _handleReportProgress(Map<String, dynamic> args) async {
    final store = _store;
    if (store == null || _isLocked) return false;
    final dramaMap = _asMap(args['drama']);
    if (dramaMap.isEmpty) return false;
    final drama = _decodeDrama(dramaMap);
    final episodeNumber = intValue(args['episodeNumber']);
    final position = (args['position'] as num?)?.toDouble() ?? 0.0;
    final duration = (args['duration'] as num?)?.toDouble() ?? 0.0;
    final force = args['force'] == true;
    if (episodeNumber <= 0 ||
        !position.isFinite ||
        !duration.isFinite ||
        duration <= 0) {
      return false;
    }
    await store.saveWatch(
      WatchEntry(
        drama: drama,
        episode: episodeNumber,
        position: position.clamp(0.0, duration),
        duration: duration,
        updatedAt: DateTime.now(),
      ),
      force: force,
    );
    return true;
  }

  bool _handlePauseInAppPlayer() {
    for (final callback in List<VoidCallback>.from(_inAppPauseCallbacks.values)) {
      try {
        callback();
      } catch (_) {}
    }
    return true;
  }

  Future<List<DownloadJob>> _completedJobsForDrama(
    AppRepository repository,
    String dramaId,
  ) async {
    try {
      final jobs = await repository.downloads();
      final matched = jobs
          .where((job) => job.completed && job.drama.id == dramaId)
          .toList()
        ..sort((a, b) => a.episode.number.compareTo(b.episode.number));
      return matched;
    } catch (_) {
      return const [];
    }
  }

  static Map<String, dynamic> _encodeDrama(Drama drama) => {
    ...drama.toJson(),
    'cover': normalizeCoverUrl(drama.cover),
    'category': drama.displayCategory,
    'rawCategory': drama.category,
  };

  static Drama _decodeDrama(Map<String, dynamic> map) {
    final restored = Map<String, dynamic>.from(map);
    final rawCat = restored['rawCategory'];
    if (rawCat is String) {
      restored['category'] = rawCat;
    }
    return Drama.fromJson(restored);
  }

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return const {};
  }
}
