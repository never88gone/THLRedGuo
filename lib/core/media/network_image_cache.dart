import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:THLRedLook/utils/media/cover_decoder.dart';

class NetworkImageCache {
  NetworkImageCache._();

  static final NetworkImageCache instance = NetworkImageCache._();

  static const int maxFiles = 320;
  static const int maxBytes = 64 * 1024 * 1024;
  static const int maxSingleImageBytes = 8 * 1024 * 1024;
  static const Duration requestTimeout = Duration(seconds: 15);
  static const List<String> _knownExtensions = [
    '.jpg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
    '.ico',
  ];

  final Map<String, String> _memoryPaths = {};
  final Map<String, Future<String?>> _inFlight = {};
  final http.Client _client = http.Client();
  String? _cacheDirPath;
  bool _pruning = false;
  DateTime _lastPrune = DateTime.fromMillisecondsSinceEpoch(0);
  int _generation = 0;

  @Deprecated('仅供测试指定临时目录')
  void configureDirectoryForTest(Directory directory) {
    _cacheDirPath = directory.path;
    _memoryPaths.clear();
    _inFlight.clear();
    _generation++;
  }

  String normalizeUrl(String rawUrl) => normalizeCoverUrl(rawUrl.trim());

  bool isRemoteUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String? cachedPathSync(String rawUrl) {
    final url = normalizeUrl(rawUrl);
    if (!isRemoteUrl(url)) return null;
    final cached = _memoryPaths[url];
    if (cached != null && cached.isNotEmpty) return cached;
    return null;
  }

  String _keyFor(String url) => sha256.convert(utf8.encode(url)).toString();

  Future<Directory?> _ensureDirectory() async {
    if (_cacheDirPath != null) {
      final dir = Directory(_cacheDirPath!);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    try {
      final base = await getApplicationCacheDirectory();
      final dir = Directory(p.join(base.path, 'pure_core', 'network_images'));
      if (!await dir.exists()) await dir.create(recursive: true);
      _cacheDirPath = dir.path;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _findOnDisk(Directory dir, String key) async {
    for (final ext in _knownExtensions) {
      final candidate = File(p.join(dir.path, '$key$ext'));
      try {
        final stat = await candidate.stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          unawaited(
            candidate
                .setLastModified(DateTime.now())
                .catchError((_) => candidate),
          );
          return candidate.path;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<String?> resolve(
    String rawUrl, {
    Map<String, String>? headers,
    bool force = false,
  }) async {
    final url = normalizeUrl(rawUrl);
    if (!isRemoteUrl(url)) return null;
    if (!force) {
      final mem = _memoryPaths[url];
      if (mem != null && mem.isNotEmpty) {
        try {
          if (await File(mem).exists()) return mem;
        } catch (_) {}
        _memoryPaths.remove(url);
      }
    } else {
      await evict(url);
    }

    final existing = _inFlight[url];
    if (existing != null) return existing;

    final epoch = _generation;
    final task = _fetchAndStore(url, headers: headers, epoch: epoch);
    _inFlight[url] = task;
    try {
      return await task;
    } finally {
      if (identical(_inFlight[url], task)) {
        _inFlight.remove(url);
      }
    }
  }

  Future<String?> _fetchAndStore(
    String url, {
    Map<String, String>? headers,
    required int epoch,
  }) async {
    final dir = await _ensureDirectory();
    final key = _keyFor(url);
    if (dir != null) {
      final disk = await _findOnDisk(dir, key);
      if (disk != null) {
        if (epoch == _generation) _memoryPaths[url] = disk;
        return disk;
      }
    }

    try {
      final response = await _client
          .get(Uri.parse(url), headers: headers)
          .timeout(requestTimeout);
      if (response.statusCode != 200) return null;
      final bytes = response.bodyBytes;
      if (bytes.isEmpty || bytes.length > maxSingleImageBytes) return null;
      final ext = detectImageExtension(Uint8List.fromList(bytes));
      if (ext == null || dir == null) return null;
      if (epoch != _generation) return null;

      final target = File(p.join(dir.path, '$key$ext'));
      final temp = File(
        '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      try {
        await temp.writeAsBytes(bytes, flush: true);
        if (await target.exists()) await target.delete();
        await temp.rename(target.path);
      } catch (_) {
        try {
          if (await temp.exists()) await temp.delete();
        } catch (_) {}
        return null;
      }
      if (epoch != _generation) {
        try {
          if (await target.exists()) await target.delete();
        } catch (_) {}
        return null;
      }
      _memoryPaths[url] = target.path;
      _schedulePrune(dir);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  void clearMemory() {
    _generation++;
    _memoryPaths.clear();
    _inFlight.clear();
  }

  Future<void> evict(String rawUrl) async {
    final url = normalizeUrl(rawUrl);
    final mem = _memoryPaths.remove(url);
    if (mem != null) {
      try {
        final file = File(mem);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    final dir = await _ensureDirectory();
    if (dir == null || !isRemoteUrl(url)) return;
    final key = _keyFor(url);
    for (final ext in _knownExtensions) {
      try {
        final file = File(p.join(dir.path, '$key$ext'));
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  void _schedulePrune(Directory dir) {
    if (_pruning) return;
    if (DateTime.now().difference(_lastPrune) < const Duration(minutes: 2)) {
      return;
    }
    _pruning = true;
    _lastPrune = DateTime.now();
    unawaited(_prune(dir).whenComplete(() => _pruning = false));
  }

  Future<void> _prune(Directory dir) async {
    try {
      final files = <(File, FileStat)>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (entity.path.endsWith('.part')) {
          if (DateTime.now().difference(stat.modified) >
              const Duration(minutes: 5)) {
            await entity.delete().catchError((_) => entity);
          }
          continue;
        }
        files.add((entity, stat));
        total += stat.size;
      }
      if (files.length <= maxFiles && total <= maxBytes) return;
      files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var count = files.length;
      for (final (file, stat) in files) {
        if (count <= maxFiles && total <= maxBytes) break;
        await file.delete().catchError((_) => file);
        _memoryPaths.removeWhere((_, value) => value == file.path);
        count--;
        total -= stat.size;
      }
    } catch (_) {}
  }
}
