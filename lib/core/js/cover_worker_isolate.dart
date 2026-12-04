import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/utils/media/cover_decoder.dart';

class CoverWorkerIsolate {
  SendPort? _workerPort;
  Isolate? _isolate;
  ReceivePort? _receivePort;
  Future<SendPort>? _starting;
  final Map<int, Completer<String>> _pending = {};
  final Map<String, String> _pushedScriptDigests = {};
  int _nextId = 1;
  bool _disposed = false;

  Future<SendPort> _ensureStarted() async {
    if (_disposed) {
      throw StateError('CoverWorkerIsolate 已销毁');
    }
    final existing = _workerPort;
    if (existing != null) return existing;
    if (_starting != null) return _starting!;

    final initCompleter = Completer<SendPort>();
    final startup = () async {
      final rx = ReceivePort();
      _receivePort = rx;
      rx.listen((dynamic message) {
        if (message is SendPort) {
          if (!initCompleter.isCompleted) initCompleter.complete(message);
          return;
        }
        if (message is Map) {
          final id = message['id'] as int?;
          if (id == null) return;
          final completer = _pending.remove(id);
          if (completer == null || completer.isCompleted) return;
          if (message['ok'] == true) {
            completer.complete(message['path'] as String? ?? '');
          } else {
            completer.completeError(
              StateError(message['error']?.toString() ?? '封面加载失败'),
            );
          }
        }
      });

      _isolate = await Isolate.spawn(
        _coverWorkerEntry,
        rx.sendPort,
        debugName: 'THLCoverWorker',
      );
      final port = await initCompleter.future;
      _workerPort = port;
      return port;
    }();

    _starting = startup;
    try {
      return await startup;
    } catch (e) {
      _cleanupLocal();
      rethrow;
    } finally {
      if (identical(_starting, startup)) _starting = null;
    }
  }

  Future<String> resolveAndCache({
    required String sourceId,
    required String script,
    required String coverUrl,
    required String coversDir,
    required String cacheKey,
  }) async {
    final port = await _ensureStarted();
    final digest = sha256.convert(utf8.encode(script)).toString();
    final needsScript = _pushedScriptDigests[sourceId] != digest;
    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;

    port.send({
      'id': id,
      'sourceId': sourceId,
      if (needsScript) 'script': script,
      'digest': digest,
      'coverUrl': coverUrl,
      'coversDir': coversDir,
      'cacheKey': cacheKey,
    });
    if (needsScript) {
      _pushedScriptDigests[sourceId] = digest;
    }
    return completer.future;
  }

  void invalidateSource(String sourceId) {
    _pushedScriptDigests.remove(sourceId);
  }

  void clearSources() {
    _pushedScriptDigests.clear();
  }

  void dispose() {
    _disposed = true;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('CoverWorkerIsolate 已销毁'));
      }
    }
    _pending.clear();
    _cleanupLocal();
  }

  void _cleanupLocal() {
    _workerPort = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _pushedScriptDigests.clear();
  }
}

class _WorkerRuntimeHolder {
  final String digest;
  final CatPawJsRuntime runtime;
  _WorkerRuntimeHolder(this.digest, this.runtime);
}

@pragma('vm:entry-point')
void _coverWorkerEntry(SendPort replyTo) {
  final port = ReceivePort();
  replyTo.send(port.sendPort);

  final httpClient = http.Client();
  final runtimes = <String, _WorkerRuntimeHolder>{};
  final loading = <String, Future<CatPawJsRuntime>>{};
  final storedScripts = <String, String>{};
  var activePruneMs = 0;

  Future<CatPawJsRuntime> acquireRuntime(
    String sourceId,
    String? script,
    String digest,
  ) async {
    if (script != null && script.isNotEmpty) {
      storedScripts[sourceId] = script;
    }
    final current = runtimes[sourceId];
    if (current != null && current.digest == digest) {
      return current.runtime;
    }
    final pending = loading[sourceId];
    if (pending != null && (script == null || script.isEmpty)) {
      return pending;
    }

    final resolvedScript = storedScripts[sourceId];
    if (resolvedScript == null || resolvedScript.isEmpty) {
      throw StateError('数据源脚本缺失: $sourceId');
    }

    runtimes.remove(sourceId)?.runtime.dispose();
    final future = () async {
      final rt = CatPawJsRuntime.configured(
        client: httpClient,
        persistentDeviceSession: false,
        enableHongguoBindings: false,
      );
      try {
        await rt.init(resolvedScript);
        runtimes[sourceId] = _WorkerRuntimeHolder(digest, rt);
        return rt;
      } catch (_) {
        rt.dispose();
        rethrow;
      }
    }();
    loading[sourceId] = future;
    try {
      return await future;
    } finally {
      if (identical(loading[sourceId], future)) {
        loading.remove(sourceId);
      }
    }
  }

  Future<void> pruneCacheIfNeeded(String coversDir) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - activePruneMs < 30000) return;
    activePruneMs = now;
    try {
      final dir = Directory(coversDir);
      if (!await dir.exists()) return;
      final entries = <(File, FileStat)>[];
      var totalBytes = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (entity.path.endsWith('.part')) {
          if (DateTime.now().difference(stat.modified) >
              const Duration(minutes: 2)) {
            await entity.delete();
          }
          continue;
        }
        entries.add((entity, stat));
        totalBytes += stat.size;
      }
      if (entries.length <= 400 && totalBytes <= 128 * 1024 * 1024) return;
      entries.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var remaining = entries.length;
      for (final item in entries) {
        if (remaining <= 400 && totalBytes <= 128 * 1024 * 1024) break;
        await item.$1.delete();
        remaining--;
        totalBytes -= item.$2.size;
      }
    } catch (_) {}
  }

  Future<String> processTask(Map<String, dynamic> task) async {
    final sourceId = task['sourceId'] as String;
    final script = task['script'] as String?;
    final digest = task['digest'] as String;
    final coverUrl = task['coverUrl'] as String;
    final coversDir = task['coversDir'] as String;
    final cacheKey = task['cacheKey'] as String;

    final rt = await acquireRuntime(sourceId, script, digest);
    final resolved = await rt.resolveCover(coverUrl);
    if (resolved == null) return coverUrl;

    final Uint8List imageBytes;
    final blobId = resolved['blobId']?.toString().trim() ?? '';
    final rawData = resolved['data']?.toString().trim() ?? '';
    if (blobId.isNotEmpty) {
      final blobBytes = rt.takeBlob(blobId);
      if (blobBytes == null || blobBytes.isEmpty) {
        throw StateError('封面二进制句柄已失效');
      }
      if (!isStandardImageBytes(blobBytes)) {
        throw StateError('封面响应非标准图像格式');
      }
      imageBytes = blobBytes;
    } else if (rawData.isNotEmpty) {
      imageBytes = base64Decode(rawData.replaceAll(RegExp(r'\s+'), ''));
      if (!isStandardImageBytes(imageBytes)) {
        throw StateError('封面响应非标准图像格式');
      }
    } else {
      final targetUrl = (resolved['url']?.toString().trim() ?? '').isNotEmpty
          ? resolved['url'].toString().trim()
          : coverUrl;
      final uri = Uri.tryParse(targetUrl);
      if (uri == null || !{'http', 'https'}.contains(uri.scheme)) {
        throw StateError('无效的封面地址');
      }
      final headers = <String, String>{};
      final rawHeaders = resolved['header'] ?? resolved['headers'];
      if (rawHeaders is Map) {
        for (final entry in rawHeaders.entries) {
          final k = entry.key?.toString().trim() ?? '';
          final v = entry.value?.toString() ?? '';
          if (k.isNotEmpty) headers[k] = v;
        }
      }
      final response = await httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          '封面请求失败 (${response.statusCode})',
          uri: uri,
        );
      }
      final rawBytes = response.bodyBytes;
      if (!isStandardImageBytes(rawBytes)) {
        throw StateError('封面响应非标准图像格式');
      }
      imageBytes = rawBytes;
    }

    final ext = detectImageExtension(imageBytes) ?? '.jpg';
    final target = File(p.join(coversDir, '$cacheKey$ext'));
    final temp = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    await temp.writeAsBytes(imageBytes, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(target.path);
    unawaited(pruneCacheIfNeeded(coversDir));
    return target.path;
  }

  port.listen((dynamic message) {
    if (message is! Map) return;
    final id = message['id'];
    final task = Map<String, dynamic>.from(message);
    unawaited(
      processTask(task)
          .then((path) => replyTo.send({'id': id, 'ok': true, 'path': path}))
          .catchError(
            (Object err) =>
                replyTo.send({'id': id, 'ok': false, 'error': err.toString()}),
          ),
    );
  });
}
