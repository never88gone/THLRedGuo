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
  bool _initialized = false;
  bool _disposed = false;
  int _pendingOperations = 0;
  Future<void>? _initializing;

  List<JsSourceMeta> get sources => List.unmodifiable(_sources);
  String get activeSourceId => _activeSourceId;
  String get lastImportError => _lastImportError;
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

  Future<bool> importFromUrl(String url) => _withLoading(() async {
    _lastImportError = '';
    final uri = _extractHttpUri(url);
    if (uri == null) {
      _lastImportError = '订阅链接格式无效，请确认包含完整的 http/https 地址';
      return false;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
        final request = await client.getUrl(uri);
        request.headers.set('User-Agent', 'Mozilla/5.0 THLRedLook/1.0.0');
        request.headers.set(
          'Accept',
          'text/javascript, application/javascript, text/plain, */*',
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
          return false;
        }
        if (response.contentLength > 4 * 1024 * 1024) {
          _lastImportError = '数据源脚本超过大小限制 (4MB)';
          return false;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 20),
        )) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const FormatException('数据源脚本超过大小限制');
          }
          bytes.add(chunk);
        }
        final script = _stripBom(
          utf8.decode(bytes.takeBytes(), allowMalformed: true),
        );
        if (script.trim().isEmpty) {
          _lastImportError = '远程返回的脚本内容为空';
          return false;
        }
        var fileName =
            uri.pathSegments
                .where((segment) => segment.isNotEmpty)
                .lastOrNull ??
            '';
        if (fileName.isEmpty) {
          final safeId = _safeIdForFileName(script);
          fileName = safeId != null ? '$safeId.js' : 'remote_source.js';
        } else if (!fileName.toLowerCase().endsWith('.js')) {
          final safeId = _safeIdForFileName(script);
          fileName = safeId != null ? '$safeId.js' : '$fileName.js';
        }
        fileName = fileName.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F/\\]'), '_');
        try {
          return await importScript(script, fileName);
        } catch (error) {
          if (_lastImportError.isEmpty) {
            _lastImportError = _friendlyError(error);
          }
          return false;
        }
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
        return false;
      } finally {
        client?.close(force: true);
      }
    }
    return false;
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
