import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/core/js/js_source_presets.dart';

class JsSourceService extends ChangeNotifier {
  JsSourceService(this._repository, [this._preferences]) {
    current = this;
  }

  static JsSourceService? current;
  static const _activeSourceKey = 'active_js_source_id';
  final AppRepository _repository;
  SharedPreferences? _preferences;
  List<JsSourceMeta> _sources = [];
  String _activeSourceId = '';
  String _lastImportError = '';
  String _lastImportSummary = '';
  bool _initialized = false;
  bool _disposed = false;
  int _pendingOperations = 0;
  Future<void>? _initializing;

  List<JsSourceMeta> get sources => List.unmodifiable(_sources);
  String get activeSourceId => _activeSourceId;
  String get lastImportError => _lastImportError;
  String get lastImportSummary => _lastImportSummary;
  bool get initialized => _initialized;
  bool get loading => _pendingOperations > 0;
  JsSourceMeta? get activeSource =>
      _sources.where((source) => source.id == _activeSourceId).firstOrNull ??
      _sources.firstOrNull;

  Future<T> _withLoading<T>(Future<T> Function() operation) async {
    if (_disposed) throw StateError('数据源管理已关闭');
    _pendingOperations++;
    notifyListeners();
    try {
      return await operation();
    } finally {
      _pendingOperations--;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initializing ??= _withLoading(() async {
      unawaited(CatPawJsRuntime.preloadDeviceSession());
      await _repository.jsSourceScan();
      _sources = await _repository.jsSourceList();
      for (final preset in kPresetJsSources) {
        final script = await preset.loadScript();
        if (_sources.any(
          (source) =>
              source.id == preset.id &&
              JsSourceMeta.isVersionNewer(
                source.version,
                JsSourceMeta.scriptVersion(script),
              ),
        )) {
          continue;
        }
        if (!await _repository.jsSourceSaveAndLoad(script, preset.fileName)) {
          throw StateError('内置数据源导入失败，请重试');
        }
      }
      _sources = await _repository.jsSourceList();
      _preferences ??= await SharedPreferences.getInstance();
      var saved = _preferences?.getString(_activeSourceKey) ?? '';
      if (!_sources.any((source) => source.id == saved)) {
        saved = _sources.firstOrNull?.id ?? '';
      }
      if (saved.isNotEmpty && !await _repository.jsSourceSetActive(saved)) {
        throw StateError('数据源启用失败，请重试');
      }
      _activeSourceId = saved;
      _initialized = true;
    }).whenComplete(() => _initializing = null);
  }

  static Future<void> activateSource(
    String sourceId, {
    AppRepository? repository,
  }) async {
    final service = current;
    if (service != null) {
      await service.switchSource(sourceId);
      return;
    }
    if (repository != null) {
      await repository.jsSourceSetActive(sourceId);
    }
  }

  Future<bool> switchSource(String sourceId) async {
    if (_activeSourceId == sourceId) return true;
    if (!_sources.any((source) => source.id == sourceId)) return false;
    return _withLoading(() async {
      final ok = await _repository.jsSourceSetActive(sourceId);
      if (ok) {
        _activeSourceId = sourceId;
        _preferences ??= await SharedPreferences.getInstance();
        await _preferences?.setString(_activeSourceKey, sourceId);
      }
      return ok;
    });
  }

  static String _stripBom(String value) =>
      value.startsWith('\uFEFF') ? value.substring(1) : value;

  static String _friendlyError(Object error) {
    final text = error.toString().trim();
    if (text.startsWith('Exception: ')) {
      return text.substring('Exception: '.length).trim();
    }
    if (text.startsWith('FormatException: ')) {
      return text.substring('FormatException: '.length).trim();
    }
    if (error is TimeoutException) return '网络请求超时，请检查连接后重试';
    if (error is HandshakeException) return 'TLS 安全连接握手失败，请检查网络或代理设置';
    if (error is SocketException) return '网络连接失败（${error.message}）';
    return text.isEmpty ? '未知错误' : text;
  }

  static Uri? _extractHttpUri(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '').trim();
    if (cleaned.isEmpty) return null;
    final direct = Uri.tryParse(cleaned);
    if (direct != null &&
        {'http', 'https'}.contains(direct.scheme) &&
        direct.host.isNotEmpty &&
        direct.userInfo.isEmpty) {
      return direct;
    }
    final match = RegExp(r'''https?://[^\s<>"'`，。））】]+''').firstMatch(cleaned);
    if (match == null) return null;
    final candidate = match
        .group(0)!
        .replaceAll(RegExp(r'[.,;:!?，。；：！？]+$'), '');
    final parsed = Uri.tryParse(candidate);
    if (parsed != null &&
        {'http', 'https'}.contains(parsed.scheme) &&
        parsed.host.isNotEmpty &&
        parsed.userInfo.isEmpty) {
      return parsed;
    }
    return null;
  }

  static String? _safeIdForFileName(String script) {
    final match = RegExp(
      r'''(?:^|[\s,{])(?:["'])?id(?:["'])?\s*:\s*["'`]([A-Za-z0-9_-]{1,64})["'`]''',
    ).firstMatch(script);
    return match?.group(1);
  }

  Future<bool> importScript(String script, String fileName) => _withLoading(
    () async {
      _lastImportError = '';
      final normalized = _stripBom(script);
      if (normalized.trim().isEmpty) {
        _lastImportError = '脚本内容为空';
        return false;
      }
      try {
        final ok = await _repository.jsSourceSaveAndLoad(normalized, fileName);
        if (ok) {
          _sources = await _repository.jsSourceList();
          if (!_sources.any((source) => source.id == _activeSourceId) &&
              _sources.isNotEmpty) {
            await switchSource(_sources.first.id);
          }
        } else if (_lastImportError.isEmpty) {
          _lastImportError = '未能识别有效的 meta 元数据（需包含 id 与 name）';
        }
        return ok;
      } catch (error) {
        _lastImportError = _friendlyError(error);
        rethrow;
      }
    },
  );

  Future<String?> _fetchRemoteText(Uri uri) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
        final request = await client.getUrl(uri);
        request.headers.set('User-Agent', 'Mozilla/5.0 THLRedLook/1.0.0');
        request.headers.set(
          'Accept',
          'text/javascript, application/javascript, application/json, text/plain, */*',
        );
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          _lastImportError = '服务器返回异常状态 HTTP ${response.statusCode}';
          if (attempt == 0 && response.statusCode >= 500) {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            continue;
          }
          return null;
        }
        if (response.contentLength > 4 * 1024 * 1024) {
          _lastImportError = '数据源文件超过大小限制 (4MB)';
          return null;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 20),
        )) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const FormatException('数据源文件超过大小限制');
          }
          bytes.add(chunk);
        }
        return _stripBom(utf8.decode(bytes.takeBytes(), allowMalformed: true));
      } on Exception catch (error) {
        _lastImportError = _friendlyError(error);
        if (attempt == 0 &&
            (error is TimeoutException ||
                error is SocketException ||
                error is HandshakeException ||
                error is HttpException)) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        return null;
      } finally {
        client?.close(force: true);
      }
    }
    return null;
  }

  static String _sanitizeFileName(String rawName, String fallbackScript) {
    var fileName = rawName.trim();
    if (fileName.isEmpty || !fileName.toLowerCase().endsWith('.js')) {
      final safeId = _safeIdForFileName(fallbackScript);
      fileName = safeId != null
          ? '$safeId.js'
          : (fileName.isEmpty ? 'remote_source.js' : '$fileName.js');
    }
    return fileName.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F/\\]'), '_');
  }

  static List<({String id, String fileName, Uri uri})>? _parseSubscriptionIndex(
    String rawText,
    Uri baseUri,
  ) {
    final trimmed = rawText.trim();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      return null;
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
    final List<dynamic> rawEntries;
    if (decoded is List) {
      rawEntries = decoded;
    } else if (decoded is Map) {
      final candidate = decoded['sources'] ?? decoded['items'];
      if (candidate is! List) return null;
      rawEntries = candidate;
    } else {
      return null;
    }

    final seen = <String>{};
    final entries = <({String id, String fileName, Uri uri})>[];
    for (final raw in rawEntries) {
      String ref = '';
      String id = '';
      String fileName = '';
      if (raw is String) {
        ref = raw.trim();
      } else if (raw is Map) {
        id = raw['id']?.toString().trim() ?? '';
        fileName = raw['fileName']?.toString().trim() ?? '';
        ref =
            raw['url']?.toString().trim() ??
            raw['path']?.toString().trim() ??
            '';
        if (ref.isEmpty && fileName.isNotEmpty) {
          ref = 'sources/$fileName';
        }
      }
      if (ref.isEmpty) continue;
      final resolved = Uri.tryParse(ref);
      final target = resolved != null && resolved.hasScheme
          ? resolved
          : baseUri.resolve(ref);
      if (!{'http', 'https'}.contains(target.scheme) ||
          target.host.isEmpty ||
          target.userInfo.isNotEmpty) {
        continue;
      }
      final segments = target.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.any((segment) => segment == '..' || segment == '.')) {
        continue;
      }
      final lastSeg = segments.lastOrNull ?? '';
      if (!lastSeg.toLowerCase().endsWith('.js')) continue;
      final normalizedUrl = target.toString();
      if (!seen.add(normalizedUrl)) continue;
      entries.add((
        id: id,
        fileName: fileName.isNotEmpty ? fileName : lastSeg,
        uri: target,
      ));
    }
    return entries;
  }

  Future<bool> importFromUrl(String url) => _withLoading(() async {
    _lastImportError = '';
    _lastImportSummary = '';
    final uri = _extractHttpUri(url);
    if (uri == null) {
      _lastImportError = '订阅链接格式无效，请确认包含完整的 http/https 地址';
      return false;
    }
    final content = await _fetchRemoteText(uri);
    if (content == null) return false;
    if (content.trim().isEmpty) {
      _lastImportError = '远程返回的脚本内容为空';
      return false;
    }

    final indexEntries = _parseSubscriptionIndex(content, uri);
    if (indexEntries != null) {
      if (indexEntries.isEmpty) {
        _lastImportError = '订阅索引中未找到有效的 .js 数据源地址';
        return false;
      }
      final hasBuiltInHongguo = _sources.any((s) => s.id == 'hongguo');
      var imported = 0;
      var skipped = 0;
      var failed = 0;
      var firstError = '';
      for (final entry in indexEntries) {
        final isHongguo =
            entry.id == 'hongguo' ||
            entry.fileName.toLowerCase() == 'hongguo.js';
        if (isHongguo && hasBuiltInHongguo) {
          skipped++;
          continue;
        }
        final script = await _fetchRemoteText(entry.uri);
        if (script == null || script.trim().isEmpty) {
          failed++;
          if (firstError.isEmpty && _lastImportError.isNotEmpty) {
            firstError = '${entry.fileName}: $_lastImportError';
          }
          continue;
        }
        final safeName = _sanitizeFileName(entry.fileName, script);
        try {
          final ok = await importScript(script, safeName);
          if (ok) {
            imported++;
          } else {
            failed++;
            if (firstError.isEmpty && _lastImportError.isNotEmpty) {
              firstError = '$safeName: $_lastImportError';
            }
          }
        } catch (error) {
          failed++;
          if (firstError.isEmpty) {
            firstError = '$safeName: ${_friendlyError(error)}';
          }
        }
      }
      if (imported > 0) {
        final parts = <String>['成功导入 $imported 个数据源'];
        if (skipped > 0) parts.add('跳过 $skipped 个内置源');
        if (failed > 0) parts.add('失败 $failed 个');
        _lastImportSummary = parts.join('，');
        _lastImportError = '';
        return true;
      }
      if (skipped > 0 && failed == 0) {
        _lastImportSummary = '跳过 $skipped 个已存在的内置源，无新增数据源';
        _lastImportError = '';
        return true;
      }
      _lastImportError = firstError.isNotEmpty
          ? '订阅索引导入失败（$firstError）'
          : '订阅索引中的所有数据源均导入失败';
      return false;
    }

    final fileName = _sanitizeFileName(
      uri.pathSegments.where((segment) => segment.isNotEmpty).lastOrNull ?? '',
      content,
    );
    try {
      final ok = await importScript(content, fileName);
      if (ok) {
        _lastImportSummary = '成功从网络拉取并装载 JS 数据源插件';
      }
      return ok;
    } catch (error) {
      if (_lastImportError.isEmpty) {
        _lastImportError = _friendlyError(error);
      }
      return false;
    }
  });

  Future<bool> removeSource(String sourceId) => _withLoading(() async {
    if (_activeSourceId == sourceId) {
      final other = _sources
          .where((source) => source.id != sourceId)
          .firstOrNull;
      if (other != null) await switchSource(other.id);
    }
    final ok = await _repository.jsSourceRemove(sourceId);
    if (ok) {
      _sources = await _repository.jsSourceList();
      if (!_sources.any((source) => source.id == _activeSourceId)) {
        _activeSourceId = _sources.firstOrNull?.id ?? '';
        _preferences ??= await SharedPreferences.getInstance();
        if (_activeSourceId.isEmpty) {
          await _preferences?.remove(_activeSourceKey);
        } else {
          await _preferences?.setString(_activeSourceKey, _activeSourceId);
        }
      }
    }
    return ok;
  });

  Future<void> reload() => _withLoading(() async {
    await _repository.jsSourceScan();
    _sources = await _repository.jsSourceList();
    _activeSourceId = await _repository.jsSourceGetActive();
  });

  Future<void> clearAll() => _withLoading(() async {
    if (!await _repository.jsSourceClearAll()) {
      throw StateError('数据源清理失败，请重试');
    }
    _sources = [];
    _activeSourceId = '';
    _preferences ??= await SharedPreferences.getInstance();
    await _preferences?.remove(_activeSourceKey);
  });

  Future<bool> resetOfficialSourceAndSession() => _withLoading(() async {
    final ok = await _repository.jsSourceResetOfficial();
    if (!ok) return false;
    _sources = await _repository.jsSourceList();
    _activeSourceId = await _repository.jsSourceGetActive();
    if (_activeSourceId.isEmpty &&
        _sources.any((source) => source.id == 'hongguo')) {
      if (await _repository.jsSourceSetActive('hongguo')) {
        _activeSourceId = 'hongguo';
      }
    }
    _preferences ??= await SharedPreferences.getInstance();
    if (_activeSourceId.isNotEmpty) {
      await _preferences?.setString(_activeSourceKey, _activeSourceId);
    }
    return true;
  });

  @override
  void dispose() {
    _disposed = true;
    if (identical(current, this)) current = null;
    super.dispose();
  }
}
