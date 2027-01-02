import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../account/hongguo_account_session.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/cover_worker_isolate.dart';
import 'package:THLRedLook/core/js/hongguo_guest_session.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/media/cover_decoder.dart';
import 'package:THLRedLook/core/download/download_manager.dart';
import 'package:THLRedLook/core/download/download_storage_migrator.dart';
import 'package:THLRedLook/core/storage/windows_portable_storage.dart';
import 'package:THLRedLook/utils/settings/resource_settings.dart';
import 'package:THLRedLook/utils/build/app_build.dart';

/// 纯 Dart 核心调度引擎：
/// 承担数据源解析、分类目录、短剧详情、分集列表、播放直链、
/// 下载管理、海报缓存及 JS 插件生命周期的纯端侧闭环。
class DartCoreEngine {
  DartCoreEngine._() : _spiderPool = CatPawRuntimePool();
  static final DartCoreEngine instance = DartCoreEngine._();

  final CatPawRuntimePool _spiderPool;
  final CoverWorkerIsolate _coverWorker = CoverWorkerIsolate();
  final DownloadManager _downloadManager = DownloadManager.instance;
  final _activeReads =
      <String, ({int sequence, String source, String scope})>{};
  final _scopeOwners = <String, String>{};
  int _playbackSequence = 0;

  bool isInitialized = false;
  bool _allSourcesActivated = true;
  String _baseDir = '';
  String _sourcesDir = '';
  String _coversDir = '';
  String _downloadsDir = '';
  String _storageDir = '';

  final http.Client client = http.Client();
  final Map<String, JsSourceMeta> _installedSources = {};
  final Map<String, String> _sourceScripts = {};
  String _activeSourceId = 'hongguo';

  final Map<String, int> _workLeases = {};

  // 内存目录缓存
  final Map<String, Map<String, dynamic>> _catalogCache = {};
  final Map<String, Future<String>> _pendingCovers = {};
  final List<Completer<void>> _coverQueue = [];
  int _activeCoverDownloads = 0;
  int _accountRevision = -1;

  void _clearCatalogCache([String? sourceId]) {
    if (sourceId == null || sourceId.isEmpty) {
      _catalogCache.clear();
      return;
    }
    _catalogCache.removeWhere(
      (key, _) => key == sourceId || key.startsWith('$sourceId:'),
    );
  }

  File get _downloadDirectoryConfigFile =>
      File(p.join(_baseDir, 'download_directory.txt'));

  Future<String> _resolveDownloadsDirectory() async {
    try {
      final configFile = _downloadDirectoryConfigFile;
      if (await configFile.exists()) {
        final configured = (await configFile.readAsString()).trim();
        if (configured.isNotEmpty) {
          if (WindowsPortableStorage.instance.isActivated) {
            return WindowsPortableStorage.instance.resolvePath(configured);
          }
          if (Platform.isIOS) {
            final relocated = await _relocateIosSandboxPath(configured);
            if (relocated != null) {
              if (relocated != configured) {
                unawaited(
                  configFile
                      .writeAsString(relocated, flush: true)
                      .catchError((Object _) => configFile),
                );
              }
              return relocated;
            }
          }
          return configured;
        }
      }
    } catch (_) {}
    if (Platform.isIOS) {
      return await _resolveIosPersistentDownloadsDirectory();
    }
    return p.join(_baseDir, 'downloads');
  }

  Future<String?> _relocateIosSandboxPath(String savedPath) async {
    if (await Directory(savedPath).exists()) return savedPath;
    final match = RegExp(
      r'^/var/mobile/Containers/Data/Application/[^/]+/(Documents|Library/Application Support|Library/Caches)(/.*)?$',
    ).firstMatch(savedPath);
    if (match == null) return null;
    final anchor = match.group(1)!;
    final tail = (match.group(2) ?? '').replaceFirst(RegExp(r'^/+'), '');
    try {
      final Directory base;
      if (anchor == 'Documents') {
        base = await getApplicationDocumentsDirectory();
      } else if (anchor == 'Library/Application Support') {
        base = await getApplicationSupportDirectory();
      } else {
        base = await getApplicationCacheDirectory();
      }
      final candidate = tail.isEmpty ? base.path : p.join(base.path, tail);
      if (await Directory(candidate).exists()) {
        return candidate;
      }
      return candidate;
    } catch (_) {
      return null;
    }
  }

  Future<String> _resolveIosPersistentDownloadsDirectory() async {
    final legacyDir = p.join(_baseDir, 'downloads');
    try {
      final support = await getApplicationSupportDirectory().timeout(
        const Duration(seconds: 3),
      );
      final persistentDir = p.join(support.path, 'pure_core', 'downloads');
      if (p.equals(p.normalize(legacyDir), p.normalize(persistentDir))) {
        return persistentDir;
      }
      await Directory(persistentDir).create(recursive: true);
      final legacy = Directory(legacyDir);
      if (await legacy.exists()) {
        final legacyHasFiles = await legacy
            .list(recursive: false, followLinks: false)
            .isEmpty
            .then((empty) => !empty);
        final persistentHasFiles = await Directory(persistentDir)
            .list(recursive: false, followLinks: false)
            .isEmpty
            .then((empty) => !empty);
        if (legacyHasFiles && !persistentHasFiles) {
          try {
            await DownloadStorageMigrator.moveDirectoryContents(
              legacyDir,
              persistentDir,
            );
          } catch (_) {
            return legacyDir;
          }
        }
      }
      return persistentDir;
    } catch (_) {
      return legacyDir;
    }
  }

  Future<String> _prepareMoveTargetDirectory(String requestedDir) async {
    final trimmed = requestedDir.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('目标下载目录不能为空');
    }
    final resolvedInput = WindowsPortableStorage.instance.isActivated
        ? WindowsPortableStorage.instance.resolvePath(trimmed)
        : p.normalize(trimmed);
    final requested = Directory(resolvedInput);
    final baseName = p.basename(requested.path);
    if (baseName == 'downloads' || baseName == 'THLRedLookDownloads') {
      return requested.path;
    }
    if (!await requested.exists()) {
      return requested.path;
    }
    final hasJobsFile = await File(
      p.join(requested.path, 'jobs.json'),
    ).exists();
    if (hasJobsFile) {
      return requested.path;
    }
    final hasOtherEntries = await requested
        .list(recursive: false, followLinks: false)
        .isEmpty
        .then((empty) => !empty);
    if (hasOtherEntries) {
      return p.join(requested.path, 'THLRedLookDownloads');
    }
    return requested.path;
  }

  Future<void> _ensureDirectories() async {
    if (_baseDir.isEmpty) {
      try {
        final cache = await getApplicationCacheDirectory().timeout(
          const Duration(seconds: 3),
        );
        _baseDir = p.join(cache.path, 'pure_core');
      } catch (_) {
        _baseDir = p.join(Directory.systemTemp.path, appSlug, 'pure_core');
      }
    }
    _sourcesDir = p.join(_baseDir, 'sources');
    _coversDir = p.join(_baseDir, 'covers');
    _downloadsDir = await _resolveDownloadsDirectory();
    _storageDir = p.join(_baseDir, 'source_storage');

    await Directory(_sourcesDir).create(recursive: true);
    await Directory(_coversDir).create(recursive: true);
    await Directory(_downloadsDir).create(recursive: true);
    await Directory(_storageDir).create(recursive: true);
    if (_downloadManager.directory != _downloadsDir) {
      await _downloadManager.init(
        _downloadsDir,
        resolvePlayback: (input) => _resolvePlayback(input),
      );
    }
  }

  Future<String> _switchDataDirectory(String requestedDir) async {
    final portable = WindowsPortableStorage.instance;
    if (!portable.isActivated) {
      throw UnsupportedError('当前平台不支持切换便携数据目录');
    }
    await _ensureDirectories();
    final oldRoot = portable.rootDirectory;
    final currentDownloads = p.normalize(_downloadsDir);
    final downloadsInsideOldRoot = WindowsPortableStorage.isSameOrWithinBase(
      currentDownloads,
      baseDirectory: oldRoot,
    );
    final downloadsRelativeToOldRoot = downloadsInsideOldRoot
        ? p.relative(currentDownloads, from: oldRoot)
        : '';

    await _downloadManager.pauseAllAndWait();
    final newRoot = await portable.switchRootDirectory(requestedDir);

    _baseDir = p.join(portable.cacheDirectory, 'pure_core');
    _sourcesDir = p.join(_baseDir, 'sources');
    _coversDir = p.join(_baseDir, 'covers');
    _storageDir = p.join(_baseDir, 'source_storage');

    if (downloadsInsideOldRoot) {
      final updatedDownloads = downloadsRelativeToOldRoot == '.'
          ? newRoot
          : p.normalize(p.join(newRoot, downloadsRelativeToOldRoot));
      final configFile = _downloadDirectoryConfigFile;
      if (await configFile.exists()) {
        await configFile.writeAsString(
          portable.encodePath(updatedDownloads),
          flush: true,
        );
      }
      _downloadsDir = updatedDownloads;
    }

    _clearCatalogCache();
    _spiderPool.clearTransientCaches();
    await Directory(_sourcesDir).create(recursive: true);
    await Directory(_coversDir).create(recursive: true);
    await Directory(_downloadsDir).create(recursive: true);
    await Directory(_storageDir).create(recursive: true);
    await _downloadManager.init(
      _downloadsDir,
      resolvePlayback: (input) => _resolvePlayback(input),
    );
    return newRoot;
  }

  String _scopeFor(String action, Map<String, dynamic> input) =>
      switch (action) {
        'resolve' => 'playback',
        'preload' || 'prepareHandoff' => 'preload',
        'danmaku' => 'danmaku',
        'suggestions' => 'suggestions',
        'feed' => 'feed',
        'detail' || 'seriesSeasons' => 'detail',
        'catalog' when (input['query']?.toString().trim() ?? '').isNotEmpty =>
          'search',
        _ => 'catalog',
      };

  /// 统一门面入口：分发并处理全部应用操作 Action
  Future<Map<String, dynamic>> dispatch(Map<String, dynamic> input) async {
    final action = input['action'] as String? ?? '';
    final session = input['session']?.toString() ?? '';
    final sequence = (input['sequence'] as num?)?.toInt() ?? 0;
    final trackRead =
        session.isNotEmpty &&
        sequence > 0 &&
        {
          'catalog',
          'categories',
          'suggestions',
          'feed',
          'recommendations',
          'rankings',
          'rankingBoards',
          'seriesSeasons',
          'danmaku',
          'preload',
          'prepareHandoff',
          'detail',
        }.contains(action);
    final source =
        input['source']?.toString() ??
        (input['drama'] is Map
            ? (input['drama'] as Map)['source']?.toString()
            : null) ??
        'hongguo';
    final scope = _scopeFor(action, input);
    final ownerKey = '$source:$scope';
    if (trackRead) {
      final previous = _activeReads[session];
      if (previous != null) {
        if (sequence < previous.sequence) {
          return {'ok': false, 'error': '请求已取消', 'code': 'CANCELLED'};
        }
        final previousKey = '${previous.source}:${previous.scope}';
        if (_scopeOwners[previousKey] == '$session:${previous.sequence}') {
          _spiderPool.cancelPending(
            sourceId: previous.source,
            scope: previous.scope,
          );
        }
      }
      _activeReads[session] = (
        sequence: sequence,
        source: source,
        scope: scope,
      );
      _scopeOwners[ownerKey] = '$session:$sequence';
    }
    try {
      final result = await _handleAction(action, input);
      return {'ok': true, 'data': result};
    } catch (e) {
      final code = switch (e) {
        CatPawSourceFailure f => f.code,
        HongguoAccountFailure f => f.code,
        TimeoutException _ => 'TIMEOUT',
        FormatException _ => 'INVALID_RESPONSE',
        SocketException _ => 'CONNECTION',
        HandshakeException _ || TlsException _ => 'TLS',
        _ => 'CORE_ERROR',
      };
      return {'ok': false, 'error': e.toString(), 'code': code};
    } finally {
      if (trackRead && _activeReads[session]?.sequence == sequence) {
        _activeReads.remove(session);
      }
      if (trackRead && _scopeOwners[ownerKey] == '$session:$sequence') {
        _scopeOwners.remove(ownerKey);
      }
    }
  }

  Future<dynamic> _handleAction(
    String action,
    Map<String, dynamic> input,
  ) async {
    final revision = HongguoAccountSession.shared.revision;
    if (revision != _accountRevision) {
      _accountRevision = revision;
      _catalogCache.clear();
      _spiderPool.clear();
    }
    switch (action) {
      case 'initialize':
        return _initialize(input);
      case 'activateAllSources':
        _allSourcesActivated = true;
        return {'ok': true, 'allSources': true};
      case 'updateSystemProxy':
        throw UnsupportedError('当前版本尚未接入系统代理设置');
      case 'resourceSettings':
        return {
          ...const ResourceSettings().toJson(),
          'warning': '当前版本尚未接入代理、请求并发和下载调度设置。',
        };
      case 'saveResourceSettings':
        throw UnsupportedError('当前版本尚未接入代理、请求并发和下载调度设置');

      // JS 数据源插件管理
      case 'jsSource.list':
        return {
          'items': _installedSources.values.map((m) => m.toJson()).toList(),
          'active': _activeSourceId,
        };
      case 'jsSource.setActive':
        final source = input['source'] as String? ?? '';
        if (_installedSources.containsKey(source)) {
          _activeSourceId = source;
          return {'ok': true, 'active': _activeSourceId};
        }
        return {'ok': false, 'active': _activeSourceId};
      case 'jsSource.getActive':
        final activeMeta = _installedSources[_activeSourceId];
        return {'active': _activeSourceId, 'meta': activeMeta?.toJson()};
      case 'jsSource.inspect':
        final requested = (input['source'] as String? ?? '').trim();
        final targetId = requested.isNotEmpty ? requested : _activeSourceId;
        final meta = _installedSources[targetId];
        final script = _sourceScripts[targetId] ?? '';
        final hash = script.isEmpty
            ? ''
            : sha256.convert(utf8.encode(script)).toString();
        final builtInScript = await _loadBuiltInScriptFileOnly();
        final origin = targetId.isEmpty || script.isEmpty
            ? 'none'
            : (targetId == 'hongguo' &&
                      builtInScript != null &&
                      builtInScript == script
                  ? 'bundled'
                  : (targetId == 'hongguo' ? 'imported' : 'custom'));
        return {
          'active': _activeSourceId,
          'sourceId': targetId,
          'hasBuiltIn':
              builtInScript != null && builtInScript.trim().isNotEmpty,
          'meta': meta?.toJson(),
          'script': script,
          'sha256': hash,
          'origin': origin,
        };
      case 'jsSource.load':
        final script = input['script'] as String? ?? '';
        final fileName = input['fileName'] as String? ?? 'custom.js';
        final meta = _parseScriptMeta(script, fileName);
        if (meta != null) {
          _spiderPool.remove(meta.id);
          _coverWorker.invalidateSource(meta.id);
          _clearCatalogCache(meta.id);
          _installedSources[meta.id] = meta;
          _sourceScripts[meta.id] = script;
          if (_activeSourceId.isEmpty) _activeSourceId = meta.id;
          return {'ok': true, 'meta': meta.toJson()};
        }
        throw Exception('无法识别该脚本的元数据定义');
      case 'jsSource.saveAndLoad':
        final script = input['script'] as String? ?? '';
        final fileName = input['fileName'] as String? ?? 'custom.js';
        if (fileName.isEmpty ||
            fileName.length > 180 ||
            p.posix.basename(fileName) != fileName ||
            p.windows.basename(fileName) != fileName ||
            RegExp(r'[<>:"|?*\x00-\x1F]').hasMatch(fileName) ||
            !fileName.toLowerCase().endsWith('.js')) {
          throw const FormatException('数据源文件名无效');
        }
        final meta = _parseScriptMeta(script, fileName);
        if (meta != null) {
          final isSameScript = _sourceScripts[meta.id] == script;
          await _ensureDirectories();
          final targetFile = File(p.join(_sourcesDir, fileName));
          if (!await targetFile.exists() ||
              await targetFile.readAsString() != script) {
            await targetFile.writeAsString(script);
          }
          if (!isSameScript) {
            _spiderPool.remove(meta.id);
            _coverWorker.invalidateSource(meta.id);
            _clearCatalogCache(meta.id);
          }
          _installedSources[meta.id] = meta;
          _sourceScripts[meta.id] = script;
          if (_activeSourceId.isEmpty) _activeSourceId = meta.id;
          return {'ok': true, 'meta': meta.toJson()};
        }
        throw Exception('未识别到有效的 meta 元数据（需包含 id 与 name）');
      case 'jsSource.remove':
        final source = input['source'] as String? ?? '';
        await _ensureDirectories();
        await for (final entity in Directory(
          _sourcesDir,
        ).list(followLinks: false)) {
          if (entity is! File || !entity.path.endsWith('.js')) continue;
          final meta = _parseScriptMeta(
            await entity.readAsString(),
            p.basename(entity.path),
          );
          if (p.basenameWithoutExtension(entity.path) == source ||
              meta?.id == source) {
            await entity.delete();
          }
        }
        _spiderPool.remove(source);
        _coverWorker.invalidateSource(source);
        _clearCatalogCache(source);
        _installedSources.remove(source);
        _sourceScripts.remove(source);
        if (_activeSourceId == source) {
          _activeSourceId = _installedSources.keys.firstOrNull ?? '';
        }
        return {'ok': true};
      case 'jsSource.clearAll':
        await _ensureDirectories();
        await for (final entity in Directory(
          _sourcesDir,
        ).list(followLinks: false)) {
          if (entity is File && entity.path.endsWith('.js')) {
            await entity.delete();
          }
        }
        _spiderPool.clear();
        _coverWorker.clearSources();
        _clearCatalogCache();
        _installedSources.clear();
        _sourceScripts.clear();
        _activeSourceId = '';
        return {'ok': true};
      case 'jsSource.scan':
        await _scanSources();
        return {'count': _installedSources.length, 'active': _activeSourceId};
      case 'jsSource.resetOfficial':
        return await _resetOfficialSourceAndSession();

      // 站源状态与任务
      case 'sourceStatus':
        final source = input['source'] as String? ?? '';
        final installed = _installedSources.containsKey(source);
        return {
          'source': source,
          'ready': installed,
          'stage': installed ? '已加载' : '尚未导入数据源',
          'running': false,
          'finishedAt': DateTime.now().toIso8601String(),
        };
      case 'sourceJob':
      case 'cancelSourceJob':
        throw UnsupportedError('当前版本尚未实现站源批量更新任务');

      // 分类与目录浏览
      case 'categories':
        final source = input['source'] as String? ?? '';
        return {'items': await _getCategoriesForSourceAsync(source)};
      case 'catalog':
        return _getCatalog(input);
      case 'cached':
        final source = input['source'] as String? ?? '';
        final category = input['category'] as String? ?? '';
        final key = '$source:$category';
        if (_catalogCache.containsKey(key)) {
          return _catalogCache[key]!;
        }
        return {'items': <Map<String, dynamic>>[], 'page': 1, 'hasMore': false};
      case 'suggestions':
        final query = input['query'] as String? ?? '';
        return {'items': await _getSuggestions(query)};
      case 'seriesSeasons':
        return _getSeriesSeasons(input);
      case 'feed':
        return _getVideoFeed(input);
      case 'recommendations':
        return await _getRecommendations(input);
      case 'rankingBoards':
        return {'items': await _getRankingBoards()};
      case 'rankings':
        return await _getRankings(input);

      // 短剧详情与元数据补充
      case 'detail':
        final drama = input['drama'] as Map? ?? {};
        return await _getDetail(Map<String, dynamic>.from(drama));
      case 'metadata':
        final drama = Map<String, dynamic>.from(input['drama'] as Map? ?? {});
        return {'drama': drama};

      // 播放地址解析与切换
      case 'resolve':
        final sequence =
            (input['sequence'] as num?)?.toInt() ?? _playbackSequence + 1;
        if (sequence < _playbackSequence) {
          throw CatPawSourceFailure.playback('cancelled');
        }
        _playbackSequence = sequence;
        _spiderPool.cancelPending(scope: 'playback');
        return await _resolvePlayback(input);
      case 'prepareHandoff':
      case 'preload':
        return await _resolvePlayback(input);
      case 'fallback':
        return _fallbackPlayback(input);
      case 'cancelPlayback':
        final sequence =
            (input['sequence'] as num?)?.toInt() ?? _playbackSequence + 1;
        if (sequence >= _playbackSequence) {
          _playbackSequence = sequence;
          _spiderPool.cancelPending(scope: 'playback');
        }
        return true;
      case 'cancelRead':
        final session = input['session']?.toString() ?? '';
        final sequence = (input['sequence'] as num?)?.toInt() ?? 0;
        final read = _activeReads[session];
        if (read != null &&
            read.sequence == sequence &&
            _scopeOwners['${read.source}:${read.scope}'] ==
                '$session:$sequence') {
          _spiderPool.cancelPending(sourceId: read.source, scope: read.scope);
        }
        return true;
      case 'release':
        return true;

      // 海报加载与解码
      case 'cover':
      case 'prepareCover':
        return await _resolveCover(input);

      case 'downloads':
        await _ensureDirectories();
        return {'jobs': _downloadManager.getJobs()};
      case 'enqueueDownloads':
        await _ensureDirectories();
        final drama = Map<String, dynamic>.from(input['drama'] as Map? ?? {});
        final entries = (input['entries'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final quality = (input['quality'] as num?)?.toInt() ?? 0;
        final force = input['force'] == true;
        final added = await _downloadManager.enqueue(
          drama: drama,
          entries: entries,
          quality: quality,
          force: force,
        );
        return {'added': added};
      case 'controlDownloads':
        await _ensureDirectories();
        final command = input['command']?.toString() ?? '';
        final jobId = input['jobId']?.toString() ?? '';
        await _downloadManager.control(command, jobId: jobId);
        return {'ok': true};
      case 'controlDownloadBatch':
        await _ensureDirectories();
        final command = input['command']?.toString() ?? '';
        final jobIds = (input['jobIds'] as List? ?? [])
            .map((e) => e.toString())
            .toList();
        return await _downloadManager.controlBatch(command, jobIds);
      case 'downloadDirectory':
        await _ensureDirectories();
        return {'directory': _downloadManager.directory};
      case 'storage':
        await _ensureDirectories();
        return await _downloadManager.storage();
      case 'clearCache':
        _clearCatalogCache();
        _spiderPool.clearTransientCaches();
        return {'ok': true};
      case 'moveDownloads':
        await _ensureDirectories();
        final requested = input['directory'] as String? ?? '';
        final resolvedTarget = await _prepareMoveTargetDirectory(requested);
        final actualDir = await _downloadManager.moveDownloads(resolvedTarget);
        _downloadsDir = actualDir;
        final persistedPath = WindowsPortableStorage.instance.isActivated
            ? WindowsPortableStorage.instance.encodePath(actualDir)
            : actualDir;
        await _downloadDirectoryConfigFile.writeAsString(
          persistedPath,
          flush: true,
        );
        return {'directory': actualDir};
      case 'switchDataDirectory':
        return {
          'root': await _switchDataDirectory(
            input['directory'] as String? ?? '',
          ),
        };
      case 'localPlayback':
        await _ensureDirectories();
        final drama = Map<String, dynamic>.from(input['drama'] as Map? ?? {});
        final index = (input['index'] as num?)?.toInt() ?? 1;
        return await _downloadManager.localPlayback(drama, index);
      // 弹幕支持
      case 'danmaku':
        final episodeId = input['episodeId'] as String? ?? '';
        if (!RegExp(r'^hongguo:\d{10,30}:\d{10,30}$').hasMatch(episodeId)) {
          throw StateError('本集暂不支持弹幕');
        }
        final runtime = await _getSpiderRuntime('hongguo', scope: 'danmaku');
        if (runtime == null) throw StateError('弹幕数据源不可用');
        return runtime.danmaku(
          episodeId,
          (input['startMs'] as num?)?.toInt() ?? 0,
          (input['durationMs'] as num?)?.toInt() ?? 0,
        );

      // 设备互联与任务租约
      case 'lan':
        throw UnsupportedError('当前版本尚未实现设备互联传输服务');
      case 'workLease':
        final id = input['jobId'] as String? ?? '';
        final command = input['command'] as String? ?? '';
        if (id.isEmpty || !{'start', 'end'}.contains(command)) {
          throw const FormatException('任务租约参数无效');
        }
        if (command == 'start') {
          _workLeases[id] = (_workLeases[id] ?? 0) + 1;
        } else {
          final count = _workLeases[id] ?? 0;
          if (count <= 1) {
            _workLeases.remove(id);
          } else {
            _workLeases[id] = count - 1;
          }
        }
        return {
          'count': _workLeases.values.fold<int>(0, (sum, count) => sum + count),
        };

      default:
        throw UnsupportedError('当前版本尚未实现操作：$action');
    }
  }

  Future<Map<String, dynamic>> _initialize(Map<String, dynamic> input) async {
    final dir = input['directory'] as String? ?? '';
    if (dir.isNotEmpty) {
      _baseDir = p.join(dir, 'pure_core');
    }
    await _ensureDirectories();
    await _scanSources();

    isInitialized = true;
    return {
      'version': '1.0.0',
      'standalone': true,
      'allSources': _allSourcesActivated,
    };
  }

  Future<void> _scanSources() async {
    await _ensureDirectories();
    final scannedSources = <String, JsSourceMeta>{};
    final scannedScripts = <String, String>{};

    // 默认纯净启动：不自动预载任何数据源，完全由用户按需分别导入或一键导入
    // 扫描 sources 目录下的已导入 js 插件文件
    try {
      final dir = Directory(_sourcesDir);
      if (dir.existsSync()) {
        final files = dir.listSync().whereType<File>().where(
          (f) => f.path.endsWith('.js'),
        );
        for (final file in files) {
          try {
            final content = file.readAsStringSync();
            final meta = _parseScriptMeta(content, p.basename(file.path));
            if (meta != null) {
              final existing = scannedSources[meta.id];
              if (meta.id == 'hongguo' &&
                  existing != null &&
                  !JsSourceMeta.isVersionNewer(
                    meta.version,
                    existing.version,
                  )) {
                continue;
              }
              scannedSources[meta.id] = meta;
              scannedScripts[meta.id] = content;
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
    for (final entry in _sourceScripts.entries) {
      if (scannedScripts[entry.key] != entry.value) {
        _spiderPool.remove(entry.key);
        _coverWorker.invalidateSource(entry.key);
      }
    }
    _installedSources
      ..clear()
      ..addAll(scannedSources);
    _sourceScripts
      ..clear()
      ..addAll(scannedScripts);

    if (_installedSources.isNotEmpty &&
        !_installedSources.containsKey(_activeSourceId)) {
      _activeSourceId = _installedSources.keys.first;
    } else if (_installedSources.isEmpty) {
      _activeSourceId = '';
    }
  }

  Future<String?> _loadBuiltInScriptFileOnly() async {
    try {
      final bundled = await rootBundle.loadString('assets/sources/hongguo.js');
      if (bundled.trim().isNotEmpty) return bundled;
    } catch (_) {}
    try {
      final localFile = File('assets/sources/hongguo.js');
      if (await localFile.exists()) {
        final content = await localFile.readAsString();
        if (content.trim().isNotEmpty) return content;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _loadBuiltInHongguoScript() async {
    final builtIn = await _loadBuiltInScriptFileOnly();
    if (builtIn != null) return builtIn;
    return _sourceScripts['hongguo'];
  }

  Future<Map<String, dynamic>> _resetOfficialSourceAndSession() async {
    await HongguoGuestSession.shared.clear();
    await _ensureDirectories();
    _spiderPool.remove('hongguo');
    _coverWorker.invalidateSource('hongguo');
    _clearCatalogCache();

    final script = await _loadBuiltInHongguoScript();
    if (script != null && script.trim().isNotEmpty) {
      final meta = _parseScriptMeta(script, 'hongguo.js');
      if (meta != null) {
        final targetFile = File(p.join(_sourcesDir, 'hongguo.js'));
        await targetFile.writeAsString(script, flush: true);
        _installedSources[meta.id] = meta;
        _sourceScripts[meta.id] = script;
        _activeSourceId = meta.id;
      }
    } else if (_installedSources.containsKey('hongguo')) {
      _activeSourceId = 'hongguo';
    }
    return {
      'ok': _installedSources.containsKey('hongguo'),
      'active': _activeSourceId,
    };
  }

  JsSourceMeta? _parseScriptMeta(String script, String fileName) {
    try {
      final cleanScript = script.startsWith('\uFEFF')
          ? script.substring(1)
          : script;
      final trimmed = cleanScript.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          jsonDecode(trimmed);
          return null;
        } catch (_) {}
      }
      final rawMetaBlock = _extractMetaObjectBlock(cleanScript);
      final metaBlock = rawMetaBlock != null
          ? _stripJsComments(rawMetaBlock)
          : cleanScript
                .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
                .replaceAll(RegExp(r'^\s*//[^\r\n]*', multiLine: true), ' ');

      final id = _matchMetaStringField(metaBlock, 'id');
      final name = _matchMetaStringField(metaBlock, 'name');
      if (id == null || id.isEmpty || name == null || name.isEmpty) {
        return null;
      }

      final version = _matchMetaStringField(metaBlock, 'version');
      final description = _matchMetaStringField(metaBlock, 'description');
      final author = _matchMetaStringField(metaBlock, 'author');
      final type = _matchMetaStringField(metaBlock, 'type');
      final icon = _matchMetaStringField(metaBlock, 'icon');

      final features = <String>[];
      final featMatch = RegExp(
        r'''(?:^|[\s,{])(?:["'])?features(?:["'])?\s*:\s*\[([\s\S]*?)\]''',
      ).firstMatch(metaBlock);
      if (featMatch != null) {
        final featsRaw = featMatch.group(1)!;
        for (final f in RegExp(
          r'''["'`]([^"'`]+)["'`]''',
        ).allMatches(featsRaw)) {
          final value = f.group(1)!.trim();
          if (value.isNotEmpty) features.add(value);
        }
      }
      if (features.isEmpty) {
        features.addAll(['search', 'categories']);
      }

      return JsSourceMeta(
        id: id,
        name: name,
        version: (version != null && version.isNotEmpty) ? version : '1.0.0',
        description: description ?? '',
        author: author ?? '',
        type: (type != null && type.isNotEmpty) ? type : 'video',
        icon: icon ?? '',
        features: features,
      );
    } catch (_) {
      return null;
    }
  }

  String _stripJsComments(String source) {
    final commentOrString = RegExp(
      r'''"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'|`(?:\\[\s\S]|[^`\\])*`|//[^\r\n]*|/\*[\s\S]*?\*/''',
    );
    return source.replaceAllMapped(commentOrString, (match) {
      final token = match.group(0)!;
      if (token.startsWith('//') || token.startsWith('/*')) {
        return ' ';
      }
      return token;
    });
  }

  String? _extractMetaObjectBlock(String source) {
    final startRe = RegExp(
      r'''(?:\b(?:const|let|var)\s+meta\s*=|\bmeta\s*:)\s*\{''',
    );
    Match? startMatch;
    for (final match in startRe.allMatches(source)) {
      final lineStart = source.lastIndexOf('\n', match.start) + 1;
      final prefix = source.substring(lineStart, match.start).trimLeft();
      if (!prefix.startsWith('//') && !prefix.startsWith('*')) {
        startMatch = match;
        break;
      }
    }
    if (startMatch == null) return null;
    final openIndex = source.indexOf('{', startMatch.start);
    if (openIndex < 0) return null;
    var depth = 0;
    String? quote;
    var escaped = false;
    for (var i = openIndex; i < source.length; i++) {
      final ch = source[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (quote != null) {
        if (ch == r'\') {
          escaped = true;
        } else if (ch == quote) {
          quote = null;
        }
        continue;
      }
      if (ch == '"' || ch == "'" || ch == '`') {
        quote = ch;
        continue;
      }
      if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          return source.substring(openIndex, i + 1);
        }
      }
    }
    return null;
  }

  String? _matchMetaStringField(String block, String field) {
    final escapedField = RegExp.escape(field);
    final match = RegExp(
      '(?:^|[\\s,{])(?:["\'])?$escapedField(?:["\'])?\\s*:\\s*(?:"((?:\\\\.|[^"\\\\])*)"|\'((?:\\\\.|[^\'\\\\])*)\'|`((?:\\\\.|[^`\\\\])*)`)',
    ).firstMatch(block);
    if (match == null) return null;
    final raw = match.group(1) ?? match.group(2) ?? match.group(3);
    if (raw == null) return null;
    return raw.trim();
  }

  Future<CatPawJsRuntime?> _getSpiderRuntime(
    String source, {
    String scope = 'catalog',
    String? detailId,
  }) async {
    final script = _sourceScripts[source];
    if (script == null || script.isEmpty) return null;
    try {
      final runtime = await _spiderPool.get(source, script, scope: scope);
      if (detailId != null) _spiderPool.shareDetail(source, detailId, runtime);
      return runtime;
    } on CatPawSourceFailure {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _getCategoriesForSourceAsync(
    String source,
  ) async {
    final rt = await _getSpiderRuntime(source);
    if (rt != null) {
      try {
        final homeRes = await rt.home(filter: source == 'hongguo');
        if (homeRes.classes.isNotEmpty) {
          return homeRes.classes
              .map(
                (c) => {
                  'id': c['type_id']?.toString() ?? '',
                  'name': c['type_name']?.toString() ?? '分类',
                },
              )
              .toList();
        }
      } catch (_) {
        if (source == 'hongguo') rethrow;
      }
    }
    if (source == 'hongguo') throw StateError('官方找剧分类暂不可用，请重试');
    return _getCategoriesForSource(source);
  }

  List<Map<String, dynamic>> _getCategoriesForSource(String source) {
    switch (source) {
      case 'hongguo':
        return const [
          {'id': 'real-drama', 'name': '真人剧'},
          {'id': 'comic-drama', 'name': '漫剧'},
          {'id': 'ai-drama', 'name': 'AI剧'},
        ];
      default:
        return const [
          {'id': 'all', 'name': '全部'},
        ];
    }
  }

  Map<String, dynamic> _mapVodToDrama(
    String source,
    Map<String, dynamic> vod,
    String category,
  ) {
    final rawId =
        vod['vod_id']?.toString() ?? '${DateTime.now().millisecondsSinceEpoch}';
    final hasPrefix =
        source.isNotEmpty &&
        rawId.startsWith('$source:') &&
        rawId.length > source.length + 1;
    final cleanId = hasPrefix ? rawId.substring(source.length + 1) : rawId;
    final fullId = hasPrefix ? rawId : '$source:$rawId';
    final remarks = vod['vod_remarks']?.toString() ?? '';
    final epMatch = RegExp(r'(\d+)').firstMatch(remarks);
    final episodes = epMatch != null ? int.tryParse(epMatch.group(1)!) ?? 0 : 0;

    final tags = <String>[];
    final rawTags = vod['vod_tag'] ?? vod['tags'];
    if (rawTags is String) {
      tags.addAll(
        rawTags.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
      );
    } else if (rawTags is List) {
      tags.addAll(
        rawTags.map((e) => e.toString().trim()).where((s) => s.isNotEmpty),
      );
    }

    final rawTitle = (vod['vod_name']?.toString() ?? '').trim();
    final title = rawTitle.isNotEmpty ? rawTitle : '短剧';
    final rawDesc = (vod['vod_content']?.toString() ?? '').trim();
    final desc = rawDesc.isNotEmpty ? rawDesc : title;

    final cleanTags = tags.where((t) {
      final lower = t.toLowerCase();
      return lower != 'vip' &&
          lower != '付费' &&
          lower != '付费短剧' &&
          lower != 'vip专享';
    }).toList();

    final isHongguo =
        source.isEmpty || source == 'hongguo' || fullId.startsWith('hongguo:');

    return {
      'id': fullId,
      'source': source,
      'sourceId': cleanId,
      'title': title,
      'cover': normalizeCoverUrl(vod['vod_pic']?.toString() ?? ''),
      'description': desc,
      'episodes': (vod['vod_episodes'] as num?)?.toInt() ?? episodes,
      'heat': vod['vod_heat']?.toString() ?? '',
      'views': vod['vod_views']?.toString() ?? '',
      'onlineDate':
          vod['vod_year']?.toString() ?? vod['onlineDate']?.toString() ?? '',
      'category': dramaCategoryLabel(
        vod['vod_category']?.toString() ?? category,
      ),
      'tags': cleanTags,
      'releaseStatus': vod['vod_release_status']?.toString() ?? '',
      'vip': isHongguo ? false : (vod['vip'] == true),
      if ((intValue(vod['vod_content_type'] ?? vod['content_type'])) > 0)
        'contentType': intValue(vod['vod_content_type'] ?? vod['content_type']),
      if ((intValue(vod['vod_item_type'] ?? vod['item_type'])) > 0)
        'itemType': intValue(vod['vod_item_type'] ?? vod['item_type']),
    };
  }

  List<Map<String, dynamic>> _parseChaptersFromVodPlayUrl(String playUrlRaw) {
    if (playUrlRaw.trim().isEmpty) return <Map<String, dynamic>>[];
    var line = playUrlRaw;
    if (line.contains(r'$$$')) {
      line = line.split(r'$$$').first;
    }
    final items = line.split('#');
    final chapters = <Map<String, dynamic>>[];
    var idx = 1;
    for (final item in items) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      String title = '第 $idx 集';
      String playId = trimmed;
      if (trimmed.contains(r'$')) {
        final parts = trimmed.split(r'$');
        title = parts[0].trim().isNotEmpty ? parts[0].trim() : title;
        playId = parts.sublist(1).join(r'$').trim();
      }
      chapters.add({
        'id': playId.isNotEmpty ? playId : '$idx',
        'title': title,
        'index': idx,
        'raw': playId.isNotEmpty ? playId : '$idx',
      });
      idx++;
    }
    return chapters;
  }

  Future<Map<String, dynamic>> _getCatalog(Map<String, dynamic> input) async {
    final source = input['source'] as String? ?? 'hongguo';
    final page = (input['page'] as num?)?.toInt() ?? 1;
    final query = (input['query'] as String? ?? '').trim();
    final category = input['category'] as String? ?? '';

    // 1. 若为搜索关键词
    if (query.isNotEmpty) {
      final rt = await _getSpiderRuntime(source, scope: 'search');
      if (rt == null) throw StateError('搜索数据源不可用');
      final result = await rt.search(query, page: page);
      return {
        'items': result.list
            .map((vod) => _mapVodToDrama(source, vod, category))
            .toList(),
        'page': result.page,
        'hasMore': result.hasMore,
        'warning': '',
      };
    }

    // 2. 正常分类目录浏览
    final key = '$source:$category';
    List<Map<String, dynamic>> dramas = [];
    bool hasMore = false;
    final rt = await _getSpiderRuntime(source);
    if (rt != null) {
      final res = await rt.category(
        category,
        page,
        extend: source == 'hongguo' && page == 1
            ? const {'initialBatch': 12}
            : null,
      );
      dramas = res.list
          .map((vod) => _mapVodToDrama(source, vod, category))
          .toList();
      hasMore = res.hasMore;
    } else {
      throw StateError('目录数据源不可用');
    }
    final result = {
      'items': dramas,
      'page': page,
      'hasMore': hasMore,
      'warning': '',
      'fresh': true,
    };
    if (page == 1) {
      _catalogCache[key] = {...result, 'fresh': false};
    }
    return result;
  }

  Future<Map<String, dynamic>> _getSeriesSeasons(
    Map<String, dynamic> input,
  ) async {
    final drama = Drama.fromJson(
      Map<String, dynamic>.from(input['drama'] as Map),
    );
    if (drama.source != 'hongguo') return {'items': <Map<String, dynamic>>[]};
    final runtime = await _getSpiderRuntime(drama.source, scope: 'detail');
    if (runtime == null) throw StateError('系列剧数据源不可用');
    final rows = await runtime.seriesSeasons(drama.cleanSourceId);
    return {
      'items': [
        for (final row in rows)
          {
            'drama': _mapVodToDrama(drama.source, row, ''),
            'season': row['season'],
            'playable': row['playable'],
            'status': row['status'],
          },
      ],
    };
  }

  Future<Map<String, dynamic>> _getVideoFeed(Map<String, dynamic> input) async {
    final requestedSource = (input['source'] as String? ?? '').trim();
    final source = requestedSource.isNotEmpty
        ? requestedSource
        : (_activeSourceId.isNotEmpty ? _activeSourceId : 'hongguo');
    final page = (input['page'] as num?)?.toInt() ?? 1;
    final feedSession = input['feedSession'] as String? ?? '';
    final runtime = await _getSpiderRuntime(source, scope: 'feed');
    if (runtime == null) throw StateError('推荐数据源不可用');
    CatPawCategoryResult result;
    if (source == 'hongguo') {
      result = await runtime.feed(page, feedSession);
    } else {
      try {
        result = await runtime.feed(page, feedSession);
      } catch (_) {
        final categories = await _getCategoriesForSourceAsync(source);
        final tid = categories.firstOrNull?['id']?.toString() ?? '';
        result = await runtime.category(tid, page);
      }
    }
    return {
      'items': [
        for (final row in result.list)
          {
            'drama': _mapVodToDrama(source, row, ''),
            'episode': (row['vod_start_episode'] as num?)?.toInt() ?? 1,
            'position': (row['vod_start_position'] as num?)?.toDouble() ?? 0,
          },
      ],
      'page': result.page,
      'hasMore': result.hasMore,
    };
  }

  Future<List<String>> _getSuggestions(String query) async {
    final runtime = await _getSpiderRuntime('hongguo', scope: 'suggestions');
    if (runtime == null) throw StateError('搜索数据源不可用');
    return runtime.suggestions(query);
  }

  Future<Map<String, dynamic>> _getRecommendations(
    Map<String, dynamic> input,
  ) async {
    final source = input['source'] as String? ?? 'hongguo';
    final genre = input['category'] as String? ?? 'short_play';
    final page = (input['page'] as num?)?.toInt() ?? 1;
    final runtime = await _getSpiderRuntime(source);
    if (runtime == null) throw StateError('推荐数据源不可用');
    final result = await runtime.discoveryPage('recommendations', genre, page);
    return {
      'items': result.list
          .map((vod) => _mapVodToDrama(source, vod, genre))
          .toList(),
      'page': result.page,
      'hasMore': result.hasMore,
      'warning': '',
    };
  }

  Future<List<Map<String, dynamic>>> _getRankingBoards() async {
    final runtime = await _getSpiderRuntime('hongguo');
    if (runtime == null) throw StateError('榜单数据源不可用');
    try {
      return await runtime.rankingBoards();
    } catch (_) {
      return const [
        {'id': 'hongguo-hot', 'name': '热播榜'},
        {'id': 'hongguo-new', 'name': '新剧榜'},
        {'id': 'hongguo-search', 'name': '热搜榜'},
      ];
    }
  }

  Future<Map<String, dynamic>> _getRankings(Map<String, dynamic> input) async {
    final board = input['board'] as String? ?? '';
    final page = (input['page'] as num?)?.toInt() ?? 1;
    final runtime = await _getSpiderRuntime('hongguo');
    if (runtime == null) throw StateError('榜单数据源不可用');
    final result = await runtime.discoveryPage('rankings', board, page);
    return {
      'items': [
        for (final vod in result.list)
          {
            'rank': (vod['vod_rank'] as num?)?.toInt() ?? 0,
            'drama': _mapVodToDrama('hongguo', vod, ''),
            'metric': vod['vod_metric']?.toString() ?? '',
          },
      ],
      'page': result.page,
      'hasMore': result.hasMore,
      'updatedText': result.updatedText,
      'warning': '',
    };
  }

  String _seriesId(Map<dynamic, dynamic> drama, String source, String dramaId) {
    final explicit = drama['sourceId']?.toString().trim() ?? '';
    final raw = explicit.isEmpty ? dramaId.trim() : explicit;
    final id = raw.split(':').last.trim();
    return source.isNotEmpty && id.startsWith('${source}_')
        ? id.substring(source.length + 1).trim()
        : id;
  }

  Future<Map<String, dynamic>> _getDetail(Map<String, dynamic> drama) async {
    final dramaId = drama['id']?.toString() ?? '';
    final source = (drama['source']?.toString().isNotEmpty == true)
        ? drama['source']!.toString()
        : (dramaId.contains(':') ? dramaId.split(':').first : 'hongguo');

    final sourceId = _seriesId(drama, source, dramaId);

    late final Map<String, dynamic> spiderVod;
    final rt = await _getSpiderRuntime(
      source,
      scope: 'detail',
      detailId: sourceId,
    );
    if (rt != null && sourceId.isNotEmpty) {
      final detailRes = await rt.detail(
        sourceId,
        contentType: intValue(drama['contentType']),
        itemType: intValue(drama['itemType']),
      );
      spiderVod = detailRes.vod;
    } else {
      throw StateError('详情数据源不可用');
    }

    final fullDrama = Map<String, dynamic>.from(drama);
    fullDrama['source'] = source;
    fullDrama['sourceId'] = sourceId;
    fullDrama['id'] =
        dramaId.startsWith('$source:') && dramaId.length > source.length + 1
        ? dramaId
        : '$source:$sourceId';

    final chapters = <Map<String, dynamic>>[];
    if (spiderVod.isNotEmpty) {
      if ((spiderVod['vod_name']?.toString() ?? '').isNotEmpty) {
        fullDrama['title'] = spiderVod['vod_name'].toString();
      }
      if ((spiderVod['vod_pic']?.toString() ?? '').isNotEmpty) {
        fullDrama['cover'] = normalizeCoverUrl(spiderVod['vod_pic'].toString());
      }
      if ((spiderVod['vod_content']?.toString() ?? '').isNotEmpty) {
        fullDrama['description'] = spiderVod['vod_content'].toString();
      }
      final vodStatus = spiderVod['vod_release_status']?.toString() ?? '';
      if (vodStatus.isNotEmpty) {
        fullDrama['releaseStatus'] = vodStatus;
      }
      final vodContentType = intValue(
        spiderVod['vod_content_type'] ?? spiderVod['content_type'],
      );
      if (vodContentType > 0) {
        fullDrama['contentType'] = vodContentType;
      }
      final vodItemType = intValue(
        spiderVod['vod_item_type'] ?? spiderVod['item_type'],
      );
      if (vodItemType > 0) {
        fullDrama['itemType'] = vodItemType;
      }
      final vodCategory = spiderVod['vod_category']?.toString() ?? '';
      if (vodCategory.isNotEmpty &&
          (fullDrama['category']?.toString().isEmpty ?? true)) {
        fullDrama['category'] = dramaCategoryLabel(vodCategory);
      }
      final rawVodTag = spiderVod['vod_tag']?.toString() ?? '';
      if (rawVodTag.isNotEmpty &&
          ((fullDrama['tags'] as List?)?.isEmpty ?? true)) {
        fullDrama['tags'] = rawVodTag
            .split(RegExp(r'[,，/·\s]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      final playUrlRaw = spiderVod['vod_play_url']?.toString() ?? '';
      chapters.addAll(_parseChaptersFromVodPlayUrl(playUrlRaw));
    }

    final isUpcoming = fullDrama['releaseStatus']?.toString() == 'upcoming';
    if (chapters.isEmpty && !isUpcoming) {
      throw CatPawSourceFailure.playback('MISSING_EPISODE');
    }

    final accessibleCount =
        (spiderVod['accessible_count'] as num?)?.toInt() ??
        (spiderVod['accessible_episode_cnt'] as num?)?.toInt() ??
        (spiderVod['accessibleCount'] as num?)?.toInt() ??
        0;

    // 红果官方短剧全集均可直接解析直连播放，不设试看门槛与虚假 VIP 标签；
    // 仅针对非红果且明确受限的源保留 VIP 标注
    final isHongguoDetail =
        source.isEmpty || source == 'hongguo' || dramaId.startsWith('hongguo:');
    if (!isHongguoDetail &&
        accessibleCount > 0 &&
        accessibleCount < chapters.length) {
      for (var i = 0; i < chapters.length; i++) {
        if (i + 1 > accessibleCount) {
          chapters[i]['vip'] = true;
        } else {
          chapters[i]['vip'] = false;
        }
      }
      fullDrama['vip'] = true;
    } else {
      for (var i = 0; i < chapters.length; i++) {
        chapters[i]['vip'] = false;
      }
      fullDrama['vip'] = false;
    }

    fullDrama['episodes'] = chapters.length;

    return {'drama': fullDrama, 'chapters': chapters};
  }

  static final RegExp _hlsUrlPattern = RegExp(
    r'(?:\.|/)m3u8(?:$|[?&/#])|[?&](?:format|type)=m3u8(?:&|$)',
    caseSensitive: false,
  );

  static String _inferMimeType(String streamUrl) =>
      _hlsUrlPattern.hasMatch(streamUrl)
      ? 'application/x-mpegURL'
      : 'video/mp4';

  Future<Map<String, dynamic>> _resolvePlayback(
    Map<String, dynamic> input,
  ) async {
    final drama = input['drama'] as Map? ?? {};
    final dramaId = drama['id']?.toString() ?? '';
    final source = (drama['source']?.toString().isNotEmpty == true)
        ? drama['source']!.toString()
        : (dramaId.contains(':') ? dramaId.split(':').first : 'hongguo');

    final sourceId = _seriesId(drama, source, dramaId);
    final episodeIndex = (input['index'] as num?)?.toInt() ?? 1;
    final chapter = input['chapter'];

    Object? sourceFailure;
    final requestedScope = input['scope']?.toString().trim();
    CatPawJsRuntime? runtime;
    try {
      runtime = await _getSpiderRuntime(
        source,
        scope: (requestedScope != null && requestedScope.isNotEmpty)
            ? requestedScope
            : _scopeFor(input['action']?.toString() ?? 'resolve', input),
        detailId: sourceId,
      );
    } on CatPawSourceFailure catch (error) {
      if (error.code != 'SOURCE_INIT_FAILED') rethrow;
      sourceFailure = error;
    }
    if (runtime != null) {
      final rt = runtime;
      final flags = <Map<String, dynamic>>[
        {
          'quality': (input['quality'] as num?)?.toInt() ?? 0,
          'seriesId': sourceId,
          if (source == 'hongguo' && intValue(drama['contentType']) > 0)
            'contentType': intValue(drama['contentType']),
        },
        if (input['avoidUrl'] is String &&
            (input['avoidUrl'] as String).isNotEmpty)
          {'avoidUrl': input['avoidUrl'] as String},
      ];
      try {
        var playTarget =
            (chapter is Map
                ? (chapter['raw'] ?? chapter['url'] ?? chapter['id'])
                      ?.toString()
                : null) ??
            (chapter is String ? chapter : null) ??
            '$episodeIndex';
        if (!playTarget.startsWith('http://') &&
            !playTarget.startsWith('https://') &&
            !playTarget.contains('/') &&
            !playTarget.contains('_') &&
            sourceId.isNotEmpty) {
          playTarget = '${sourceId}_$playTarget';
        }
        bool needsChapterRefresh(CatPawPlayResult result) =>
            result.url.isEmpty &&
            sourceId.isNotEmpty &&
            (source != 'hongguo' ||
                const {
                  '',
                  'NO_STREAM',
                  'NO_STREAM_URL',
                  'MISSING_EPISODE',
                  'MISSING_MODEL',
                }.contains(result.errorCode));

        final attempted = <String>{};
        Future<CatPawPlayResult> requestEpisode(String target) async {
          attempted.add(target);
          return rt.play('flag', target, flags: flags);
        }

        late CatPawPlayResult playRes;
        try {
          playRes = await requestEpisode(playTarget);
          if (needsChapterRefresh(playRes)) {
            final fallbackTarget = '${sourceId}_$episodeIndex';
            if (!attempted.contains(fallbackTarget)) {
              playRes = await requestEpisode(fallbackTarget);
            }
          }
        } on CatPawSourceFailure catch (error) {
          if (error.code != 'MISSING_EPISODE' || sourceId.isEmpty) rethrow;
          playRes = CatPawPlayResult(
            url: '',
            header: const {},
            errorCode: error.code,
          );
        }
        if (needsChapterRefresh(playRes) && episodeIndex > 0) {
          final refreshed = await rt.detail(
            sourceId,
            contentType: intValue(drama['contentType']),
            itemType: intValue(drama['itemType']),
          );
          final playUrl = refreshed.vod['vod_play_url']?.toString() ?? '';
          final chapters = _parseChaptersFromVodPlayUrl(playUrl);
          if (chapters.length >= episodeIndex) {
            final target = chapters[episodeIndex - 1]['raw']?.toString() ?? '';
            if (target.isNotEmpty && !attempted.contains(target)) {
              playRes = await requestEpisode(target);
            }
          }
        }
        if (playRes.url.isNotEmpty) {
          final streamUrl = playRes.url;
          final mimeType = _inferMimeType(streamUrl);
          final detected = RegExp(
            r'/(2160|1080|720|480|360)p[./]',
          ).firstMatch(streamUrl);
          final effectiveQuality = playRes.quality > 0
              ? playRes.quality
              : int.tryParse(detected?.group(1) ?? '') ?? 0;
          return {
            'url': streamUrl,
            'session': 'sess_${DateTime.now().microsecondsSinceEpoch}_$source',
            'headers': playRes.header,
            'decryptionKey': playRes.decryptionKey,
            'mediaBytes': playRes.mediaBytes,
            'expiresAt': playRes.expiresAt,
            'quality': effectiveQuality,
            'qualities': playRes.qualities.isNotEmpty
                ? playRes.qualities
                : [if (effectiveQuality > 0) effectiveQuality],
            'local': false,
            'mimeType': mimeType,
            'danmakuId': playRes.danmakuId,
          };
        }
        sourceFailure = CatPawSourceFailure.playback(playRes.errorCode);
      } catch (error) {
        sourceFailure = error;
      }
    }

    if (sourceFailure is CatPawSourceFailure &&
        sourceFailure.code == 'cancelled') {
      throw sourceFailure;
    }
    if (chapter is Map &&
        chapter['url'] is String &&
        !(source == 'hongguo' &&
            (Uri.tryParse(
                  chapter['url'] as String,
                )?.path.startsWith('/video/public/') ??
                false)) &&
        RegExp(
          r'^https?://.+\.(mp4|m3u8)(?:[?#]|$)',
          caseSensitive: false,
        ).hasMatch(chapter['url'] as String)) {
      final streamUrl = chapter['url'] as String;
      final mimeType = _inferMimeType(streamUrl);
      final detected = RegExp(
        r'/(2160|1080|720|480|360)p[./]',
      ).firstMatch(streamUrl);
      final effectiveQuality = int.tryParse(detected?.group(1) ?? '') ?? 0;
      return {
        'url': streamUrl,
        'session': 'sess_${DateTime.now().microsecondsSinceEpoch}_$source',
        'headers': const <String, String>{},
        'quality': effectiveQuality,
        'qualities': [if (effectiveQuality > 0) effectiveQuality],
        'local': false,
        'mimeType': mimeType,
        'danmakuId': '',
      };
    }

    if (sourceFailure != null) throw sourceFailure;
    throw CatPawSourceFailure.playback('NO_STREAM');
  }

  Map<String, dynamic> _fallbackPlayback(Map<String, dynamic> input) {
    throw StateError('无备用播放流');
  }

  Future<Map<String, dynamic>> _resolveCover(Map<String, dynamic> input) async {
    final drama = input['drama'] as Map? ?? {};
    final rawCover = drama['cover'] as String? ?? '';
    final coverUrl = normalizeCoverUrl(rawCover);
    if (coverUrl.isEmpty) {
      return {'path': '', 'heic': false};
    }

    var sourceId = drama['source']?.toString().trim() ?? '';
    if (sourceId.isEmpty) {
      final id = drama['id']?.toString() ?? '';
      if (id.contains(':')) sourceId = id.split(':').first.trim();
    }
    final meta = _installedSources[sourceId];
    if (meta == null || !meta.proxyCover) {
      return {'path': coverUrl, 'heic': false};
    }

    await _ensureDirectories();
    final force = input['force'] == true;
    final cacheKey = sha256
        .convert(utf8.encode('$sourceId|$coverUrl'))
        .toString();
    if (!force) {
      final cachedPath = await _findCachedCoverFile(cacheKey);
      if (cachedPath != null) {
        return {'path': cachedPath, 'heic': false};
      }
    }

    final existing = _pendingCovers[cacheKey];
    if (existing != null) {
      return {'path': await existing, 'heic': false};
    }

    final task = _downloadAndCacheCover(
      cacheKey: cacheKey,
      sourceId: sourceId,
      coverUrl: coverUrl,
    );
    _pendingCovers[cacheKey] = task;
    try {
      return {'path': await task, 'heic': false};
    } finally {
      if (identical(_pendingCovers[cacheKey], task)) {
        _pendingCovers.remove(cacheKey);
      }
    }
  }

  Future<String?> _findCachedCoverFile(String cacheKey) async {
    const exts = ['.jpg', '.png', '.webp', '.gif', '.bmp', '.ico'];
    for (final ext in exts) {
      final file = File(p.join(_coversDir, '$cacheKey$ext'));
      try {
        if (await file.exists() && await file.length() > 16) {
          return file.path;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _acquireCoverSlot() async {
    if (_activeCoverDownloads < 8) {
      _activeCoverDownloads++;
      return;
    }
    final waiter = Completer<void>();
    _coverQueue.add(waiter);
    await waiter.future;
  }

  void _releaseCoverSlot() {
    if (_coverQueue.isNotEmpty) {
      final next = _coverQueue.removeAt(0);
      if (!next.isCompleted) next.complete();
      return;
    }
    if (_activeCoverDownloads > 0) {
      _activeCoverDownloads--;
    }
  }

  Future<String> _downloadAndCacheCover({
    required String cacheKey,
    required String sourceId,
    required String coverUrl,
  }) async {
    final script = _sourceScripts[sourceId];
    if (script == null || script.isEmpty) {
      return coverUrl;
    }
    await _acquireCoverSlot();
    try {
      return await _coverWorker.resolveAndCache(
        sourceId: sourceId,
        script: script,
        coverUrl: coverUrl,
        coversDir: _coversDir,
        cacheKey: cacheKey,
      );
    } finally {
      _releaseCoverSlot();
    }
  }
}
