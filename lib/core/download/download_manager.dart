import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import 'package:THLRedLook/core/download/download_active_task.dart';
import 'package:THLRedLook/core/download/download_job_executor.dart';
import 'package:THLRedLook/core/download/download_storage_migrator.dart';
import 'package:THLRedLook/core/storage/app_storage.dart';

class DownloadManager {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  String _directory = '';
  String get directory => _directory;
  File get _jobsFile => File(p.join(_directory, 'jobs.json'));
  File get _jobsBackupFile => File(p.join(_directory, 'jobs.json.bak'));

  final Map<String, Map<String, dynamic>> _jobs = {};
  final Map<String, DownloadActiveTask> _activeTasks = {};
  final Set<String> _runningJobIds = {};

  Future<Map<String, dynamic>> Function(Map<String, dynamic> input)?
  _resolvePlayback;
  bool _isSaving = false;
  bool _hasPendingSave = false;
  bool _pendingSaveFlush = false;
  bool _initialized = false;
  HttpClient? _sharedIoClient;
  IOClient? _sharedClient;

  static const int maxConcurrentDownloads = 3;

  HttpClient _ensureSharedIoClient() {
    return _sharedIoClient ??= HttpClient()
      ..maxConnectionsPerHost = 18
      ..idleTimeout = const Duration(seconds: 25)
      ..connectionTimeout = const Duration(seconds: 15);
  }

  http.Client _createTaskClient() {
    _sharedClient ??= IOClient(_ensureSharedIoClient());
    return _ScopedTaskHttpClient(_sharedClient!);
  }

  Future<void> init(
    String directory, {
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> input)
    resolvePlayback,
  }) async {
    _resolvePlayback = resolvePlayback;
    if (_directory == directory && _initialized) {
      return;
    }
    _initialized = true;
    for (final task in _activeTasks.values) {
      task.cancel();
    }
    _activeTasks.clear();
    _runningJobIds.clear();
    _sharedClient?.close();
    _sharedClient = null;
    _sharedIoClient?.close(force: true);
    _sharedIoClient = null;

    _directory = directory;
    await Directory(_directory).create(recursive: true);
    await _loadJobs();
  }

  Future<void> _loadJobs() async {
    _jobs.clear();
    var loaded = await _tryLoadJobsFromFile(_jobsFile);
    if (!loaded) {
      loaded = await _tryLoadJobsFromFile(_jobsBackupFile);
      if (loaded && _jobs.isNotEmpty) {
        unawaited(_saveJobs(flush: true));
      }
    }
    final recovered = await _recoverOrphanMedia();
    if (recovered) {
      unawaited(_saveJobs(flush: true));
    }
  }

  Future<bool> _tryLoadJobsFromFile(File file) async {
    if (!await file.exists()) return false;
    try {
      final content = await file.readAsString();
      if (content.trim().isEmpty) return false;
      final list = jsonDecode(content);
      if (list is! List) return false;
      for (final item in list) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final id = map['id']?.toString() ?? '';
          if (id.isNotEmpty) {
            if (map['state'] == 'downloading') {
              map['state'] = 'queued';
            }
            _jobs[id] = map;
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  File _metaFileFor(String cleanId, int index) =>
      File(p.join(_directory, cleanId, 'ep_$index.meta.json'));

  Future<Map<String, dynamic>?> _readSidecarMeta(
    String cleanId,
    int index,
  ) async {
    final metaFile = _metaFileFor(cleanId, index);
    if (!await metaFile.exists()) return null;
    try {
      final decoded = jsonDecode(await metaFile.readAsString());
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeSidecarMeta(Map<String, dynamic> job) async {
    try {
      final drama = job['drama'] as Map? ?? {};
      final dramaId = drama['id']?.toString() ?? 'drama';
      final cleanId = _cleanDramaDir(dramaId);
      final index = (job['index'] as num?)?.toInt() ?? 1;
      final metaFile = _metaFileFor(cleanId, index);
      await metaFile.parent.create(recursive: true);
      final payload = <String, dynamic>{
        'id': job['id'],
        'drama': drama,
        'chapter': job['chapter'] ?? const {},
        'index': index,
        'quality': job['quality'] ?? 0,
        'actualQuality': job['actualQuality'] ?? job['quality'] ?? 0,
        'created': job['created'] ?? DateTime.now().millisecondsSinceEpoch,
        if (job['decryptionKey'] != null &&
            job['decryptionKey'].toString().isNotEmpty)
          'decryptionKey': job['decryptionKey'].toString(),
      };
      final tmp = File('${metaFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(payload), flush: true);
      await tmp.rename(metaFile.path);
    } catch (_) {}
  }

  Future<bool> _recoverOrphanMedia() async {
    final rootDir = Directory(_directory);
    if (!await rootDir.exists()) return false;
    var changed = false;
    final indexedKeys = <String, Map<String, dynamic>>{};
    for (final job in _jobs.values) {
      final drama = job['drama'] as Map? ?? {};
      final cleanId = _cleanDramaDir(drama['id']?.toString() ?? 'drama');
      final idx = (job['index'] as num?)?.toInt() ?? 1;
      indexedKeys['$cleanId:$idx'] = job;
    }

    final epPattern = RegExp(r'^ep_(\d+)\.mp4$');
    try {
      await for (final sub in rootDir.list(followLinks: false)) {
        if (sub is! Directory) continue;
        final cleanId = p.basename(sub.path);
        await for (final entry in sub.list(followLinks: false)) {
          if (entry is! File) continue;
          final match = epPattern.firstMatch(p.basename(entry.path));
          if (match == null) continue;
          final index = int.tryParse(match.group(1)!) ?? 0;
          if (index <= 0) continue;
          final length = await entry.length().catchError((Object _) => 0);
          if (length <= 0) continue;

          final existing = indexedKeys['$cleanId:$index'];
          final sidecar = await _readSidecarMeta(cleanId, index);
          final sidecarKey = sidecar?['decryptionKey']?.toString() ?? '';

          if (existing != null) {
            final currentKey = existing['decryptionKey']?.toString() ?? '';
            if (currentKey.isEmpty && sidecarKey.isNotEmpty) {
              existing['decryptionKey'] = sidecarKey;
              changed = true;
            }
            if (currentKey.isNotEmpty && sidecar == null) {
              unawaited(_writeSidecarMeta(existing));
            }
            continue;
          }

          final restoredDrama = sidecar?['drama'] is Map
              ? Map<String, dynamic>.from(sidecar!['drama'] as Map)
              : _inferDramaFromCleanDir(cleanId);
          final dramaId = restoredDrama['id']?.toString() ?? cleanId;
          final jobId = sidecar?['id']?.toString().isNotEmpty == true
              ? sidecar!['id'].toString()
              : '${dramaId}_$index';
          final restoredChapter = sidecar?['chapter'] is Map
              ? Map<String, dynamic>.from(sidecar!['chapter'] as Map)
              : <String, dynamic>{
                  'id': '${dramaId}_ep_$index',
                  'title': '第 $index 集',
                  'currentEpisode': index,
                };
          final restored = <String, dynamic>{
            'id': jobId,
            'drama': restoredDrama,
            'chapter': restoredChapter,
            'index': index,
            'state': 'completed',
            'bytes': length,
            'total': length,
            'progress': 1.0,
            'quality': (sidecar?['quality'] as num?)?.toInt() ?? 0,
            'actualQuality': (sidecar?['actualQuality'] as num?)?.toInt() ?? 0,
            'error': '',
            'created':
                (sidecar?['created'] as num?)?.toInt() ??
                DateTime.now().millisecondsSinceEpoch,
            'revision': 1,
            'archived': false,
            if (sidecarKey.isNotEmpty) 'decryptionKey': sidecarKey,
          };
          _jobs[jobId] = restored;
          indexedKeys['$cleanId:$index'] = restored;
          changed = true;
        }
      }
    } catch (_) {}
    return changed;
  }

  Map<String, dynamic> _inferDramaFromCleanDir(String cleanId) {
    final idx = cleanId.indexOf('_');
    final source = idx > 0 ? cleanId.substring(0, idx) : 'hongguo';
    final sourceId = idx > 0 ? cleanId.substring(idx + 1) : cleanId;
    final dramaId = idx > 0 ? '$source:$sourceId' : cleanId;
    return {
      'id': dramaId,
      'source': source,
      'sourceId': sourceId,
      'title': '已恢复本地剧集 ($sourceId)',
      'cover': '',
    };
  }

  static Future<bool> isEncryptedMp4File(File file) async {
    try {
      final length = await file.length();
      if (length < 64) return false;
      final raf = await file.open();
      try {
        const chunkSize = 256 * 1024;
        final headLen = length < chunkSize ? length : chunkSize;
        final head = await raf.read(headLen);
        if (_containsEncryptedMp4Markers(head)) return true;
        if (length > chunkSize) {
          final tailStart = length - chunkSize;
          await raf.setPosition(tailStart);
          final tail = await raf.read(chunkSize);
          if (_containsEncryptedMp4Markers(tail)) return true;
        }
        return false;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  static bool _containsEncryptedMp4Markers(List<int> bytes) {
    const markers = [
      [0x65, 0x6e, 0x63, 0x76],
      [0x65, 0x6e, 0x63, 0x61],
      [0x73, 0x69, 0x6e, 0x66],
      [0x73, 0x63, 0x68, 0x6d],
    ];
    for (final marker in markers) {
      for (var i = 0; i <= bytes.length - 4; i++) {
        if (bytes[i] == marker[0] &&
            bytes[i + 1] == marker[1] &&
            bytes[i + 2] == marker[2] &&
            bytes[i + 3] == marker[3]) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _saveJobs({bool flush = true}) async {
    if (_isSaving) {
      _hasPendingSave = true;
      _pendingSaveFlush = _pendingSaveFlush || flush;
      return;
    }
    _isSaving = true;
    var shouldFlush = flush;
    try {
      do {
        _hasPendingSave = false;
        final currentFlush = shouldFlush || _pendingSaveFlush;
        _pendingSaveFlush = false;
        shouldFlush = false;
        final snapshot = _jobs.values
            .map((job) => Map<String, dynamic>.from(job))
            .toList();
        await Isolate.run(
          () => _persistJobsSnapshot(_directory, snapshot, currentFlush),
        );
      } while (_hasPendingSave);
    } catch (_) {
    } finally {
      _isSaving = false;
    }
  }

  List<Map<String, dynamic>> getJobs() {
    return _jobs.values.map((job) => Map<String, dynamic>.from(job)).toList();
  }

  Future<int> enqueue({
    required Map<String, dynamic> drama,
    required List<Map<String, dynamic>> entries,
    int quality = 0,
    bool force = false,
  }) async {
    final dramaId = drama['id']?.toString() ?? 'drama';
    final cleanId = _cleanDramaDir(dramaId);
    final dramaDir = Directory(p.join(_directory, cleanId));
    await dramaDir.create(recursive: true);

    var added = 0;
    for (final entry in entries) {
      final chapter = entry['chapter'] is Map
          ? Map<String, dynamic>.from(entry['chapter'] as Map)
          : <String, dynamic>{};
      final index = (entry['index'] as num?)?.toInt() ?? 1;
      final jobId = '${dramaId}_$index';

      final mp4File = File(p.join(dramaDir.path, 'ep_$index.mp4'));
      final existsCompleted =
          await mp4File.exists() && await mp4File.length() > 0;

      final existing = _jobs[jobId];
      var purgedEncryptedOrphan = false;
      if (existsCompleted) {
        var resolvedKey = existing?['decryptionKey']?.toString() ?? '';
        if (resolvedKey.isEmpty) {
          final sidecar = await _readSidecarMeta(cleanId, index);
          resolvedKey = sidecar?['decryptionKey']?.toString() ?? '';
        }
        final encryptedMissingKey =
            resolvedKey.isEmpty && await isEncryptedMp4File(mp4File);
        if (encryptedMissingKey) {
          purgedEncryptedOrphan = true;
          try {
            await mp4File.delete();
          } catch (_) {}
          try {
            final sidecarFile = _metaFileFor(cleanId, index);
            if (await sidecarFile.exists()) {
              await sidecarFile.delete();
            }
          } catch (_) {}
        } else {
          if (existing == null ||
              existing['state'] != 'completed' ||
              (resolvedKey.isNotEmpty &&
                  (existing['decryptionKey']?.toString().isEmpty ?? true))) {
            final restoredJob = <String, dynamic>{
              'id': jobId,
              'drama': drama,
              'chapter': chapter,
              'index': index,
              'state': 'completed',
              'bytes': await mp4File.length(),
              'total': await mp4File.length(),
              'progress': 1.0,
              'quality': quality,
              'actualQuality': existing?['actualQuality'] ?? quality,
              'error': '',
              'created':
                  existing?['created'] ?? DateTime.now().millisecondsSinceEpoch,
              'revision': ((existing?['revision'] as num?)?.toInt() ?? 0) + 1,
              'archived': existing?['archived'] ?? false,
              if (resolvedKey.isNotEmpty) 'decryptionKey': resolvedKey,
            };
            _jobs[jobId] = restoredJob;
            unawaited(_writeSidecarMeta(restoredJob));
          }
          continue;
        }
      }

      if (existing != null && !purgedEncryptedOrphan) {
        final existingState = existing['state']?.toString() ?? '';
        if (existingState == 'completed' ||
            existingState == 'queued' ||
            existingState == 'downloading' ||
            existingState == 'paused') {
          continue;
        }
        if (!force) {
          continue;
        }
      }

      _jobs[jobId] = {
        'id': jobId,
        'drama': drama,
        'chapter': chapter,
        'index': index,
        'state': 'queued',
        'bytes': 0,
        'total': 0,
        'progress': 0.0,
        'quality': quality,
        'actualQuality': quality,
        'error': '',
        'created': DateTime.now().millisecondsSinceEpoch,
        'revision': ((existing?['revision'] as num?)?.toInt() ?? 0) + 1,
        'archived': false,
      };
      added++;
    }

    await _saveJobs();
    _schedule();
    return added;
  }

  void _schedule() {
    if (_runningJobIds.length >= maxConcurrentDownloads) return;

    final queued = _jobs.values
        .where(
          (job) =>
              job['state'] == 'queued' && !_runningJobIds.contains(job['id']),
        )
        .toList();
    if (queued.isEmpty) return;

    queued.sort((a, b) {
      final aCreated = (a['created'] as num?)?.toInt() ?? 0;
      final bCreated = (b['created'] as num?)?.toInt() ?? 0;
      return aCreated.compareTo(bCreated);
    });

    final availableSlots = maxConcurrentDownloads - _runningJobIds.length;
    for (var i = 0; i < availableSlots && i < queued.length; i++) {
      final job = queued[i];
      final jobId = job['id'] as String;
      _runningJobIds.add(jobId);
      _executeJob(jobId);
    }
  }

  Future<void> _executeJob(String jobId) async {
    final job = _jobs[jobId];
    if (job == null || job['state'] != 'queued') {
      _runningJobIds.remove(jobId);
      _schedule();
      return;
    }

    job['state'] = 'downloading';
    job['error'] = '';
    job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
    await _saveJobs();

    final activeTask = DownloadActiveTask(_createTaskClient());
    _activeTasks[jobId] = activeTask;

    try {
      await DownloadJobExecutor.execute(
        jobId: jobId,
        job: job,
        directory: _directory,
        activeTask: activeTask,
        resolvePlayback: _resolvePlayback,
        onSave: () => _saveJobs(flush: job['state'] != 'downloading'),
      );
      if (job['state'] == 'completed') {
        await _writeSidecarMeta(job);
      }
    } catch (e) {
      if (!activeTask.isCancelled) {
        job['state'] = 'failed';
        job['error'] = e.toString();
        job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
        await _saveJobs();
      }
    } finally {
      activeTask.cancel();
      _activeTasks.remove(jobId);
      _runningJobIds.remove(jobId);
      _schedule();
    }
  }

  Future<void> control(String command, {String jobId = ''}) async {
    if (command == 'pauseAll') {
      final activeIds = _jobs.values
          .where((j) => j['state'] != 'completed')
          .map((j) => j['id'] as String)
          .toList();
      for (final id in activeIds) {
        await _pauseJob(id);
      }
      await _saveJobs();
      return;
    }

    if (command == 'resumeAll') {
      final resumable = _jobs.values
          .where((j) => j['state'] == 'paused' || j['state'] == 'failed')
          .toList();
      for (final job in resumable) {
        job['state'] = 'queued';
        job['error'] = '';
        job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
      }
      await _saveJobs();
      _schedule();
      return;
    }

    if (jobId.isEmpty) return;

    if (command == 'pause') {
      await _pauseJob(jobId);
      await _saveJobs();
    } else if (command == 'resume') {
      final job = _jobs[jobId];
      if (job != null &&
          (job['state'] == 'paused' || job['state'] == 'failed')) {
        job['state'] = 'queued';
        job['error'] = '';
        job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
        await _saveJobs();
        _schedule();
      }
    } else if (command == 'remove') {
      await _removeJob(jobId);
      await _saveJobs();
    }
  }

  Future<void> _pauseJob(String jobId) async {
    final active = _activeTasks[jobId];
    if (active != null) {
      active.cancel();
      _activeTasks.remove(jobId);
    }
    _runningJobIds.remove(jobId);
    final job = _jobs[jobId];
    if (job != null && job['state'] != 'completed') {
      job['state'] = 'paused';
      job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
    }
  }

  Future<void> _removeJob(String jobId) async {
    final active = _activeTasks[jobId];
    if (active != null) {
      active.cancel();
      _activeTasks.remove(jobId);
    }
    _runningJobIds.remove(jobId);
    final job = _jobs.remove(jobId);
    if (job != null) {
      final drama = job['drama'] as Map? ?? {};
      final dramaId = drama['id']?.toString() ?? 'drama';
      final cleanId = _cleanDramaDir(dramaId);
      final index = job['index'] ?? 1;
      final mp4File = File(p.join(_directory, cleanId, 'ep_$index.mp4'));
      final metaFile = _metaFileFor(cleanId, (index as num).toInt());
      final partFile = File(p.join(_directory, cleanId, 'ep_$index.mp4.part'));
      final partsDir = Directory(
        p.join(_directory, cleanId, 'ep_${index}_parts'),
      );
      final hlsDir = Directory(p.join(_directory, cleanId, 'ep_${index}_hls'));
      try {
        if (await mp4File.exists()) await mp4File.delete();
        if (await metaFile.exists()) await metaFile.delete();
        if (await partFile.exists()) await partFile.delete();
        if (await partsDir.exists()) await partsDir.delete(recursive: true);
        if (await hlsDir.exists()) await hlsDir.delete(recursive: true);
        final dramaDir = Directory(p.join(_directory, cleanId));
        if (await dramaDir.exists() &&
            await dramaDir.list(followLinks: false).isEmpty) {
          await dramaDir.delete();
        }
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> controlBatch(
    String command,
    List<String> jobIds,
  ) async {
    final completed = <String>[];
    final failures = <String, String>{};

    for (final id in jobIds.toSet()) {
      try {
        if (command == 'pause') {
          await _pauseJob(id);
          completed.add(id);
        } else if (command == 'resume') {
          final job = _jobs[id];
          if (job != null &&
              (job['state'] == 'paused' || job['state'] == 'failed')) {
            job['state'] = 'queued';
            job['error'] = '';
            job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
            completed.add(id);
          } else if (job != null) {
            failures[id] = '该任务无需继续下载';
          } else {
            failures[id] = '任务不存在';
          }
        } else if (command == 'remove') {
          await _removeJob(id);
          completed.add(id);
        }
      } catch (e) {
        failures[id] = e.toString();
      }
    }

    await _saveJobs();
    if (command == 'resume') {
      _schedule();
    }

    return {'completed': completed, 'failures': failures};
  }

  Future<Map<String, dynamic>> localPlayback(
    Map<String, dynamic> drama,
    int index,
  ) async {
    final dramaId = drama['id']?.toString() ?? '';
    final cleanId = _cleanDramaDir(dramaId);
    final filePath = p.join(_directory, cleanId, 'ep_$index.mp4');
    final file = File(filePath);

    if (await file.exists() && await file.length() > 0) {
      final jobId = '${dramaId}_$index';
      final job = _jobs[jobId];
      var decryptionKey = job?['decryptionKey']?.toString() ?? '';
      if (decryptionKey.isEmpty) {
        final sidecar = await _readSidecarMeta(cleanId, index);
        decryptionKey = sidecar?['decryptionKey']?.toString() ?? '';
        if (decryptionKey.isNotEmpty && job != null) {
          job['decryptionKey'] = decryptionKey;
          unawaited(_saveJobs(flush: false));
        }
      }
      return {
        'url': file.uri.toString(),
        'local': true,
        'mimeType': 'video/mp4',
        'mediaBytes': await file.length(),
        if (decryptionKey.isNotEmpty) 'decryptionKey': decryptionKey,
      };
    }

    return {'url': ''};
  }

  Future<Map<String, dynamic>> storage() async {
    final rootDir = Directory(_directory);
    await rootDir.create(recursive: true);

    var usedBytes = 0;
    var mediaFiles = 0;
    await for (final entity in rootDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (p.equals(entity.parent.path, rootDir.path) &&
          (name == 'jobs.json' ||
              name == 'jobs.json.tmp' ||
              name == 'jobs.json.bak')) {
        continue;
      }
      if (name.endsWith('.meta.json') || name.endsWith('.meta.json.tmp')) {
        continue;
      }
      final length = await entity.length();
      usedBytes += length;
      if (length > 0 && !name.endsWith('.part') && !name.endsWith('.tmp')) {
        mediaFiles++;
      }
    }

    final freeBytes = await availableDiskBytesAsync(_directory);
    return {
      'directory': _directory,
      'bytes': usedBytes,
      'usedBytes': usedBytes,
      'free': freeBytes,
      'freeBytes': freeBytes,
      'files': mediaFiles,
    };
  }

  Future<void> pauseAllAndWait() async {
    await control('pauseAll');
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (_runningJobIds.isNotEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<String> moveDownloads(String targetDir) async {
    final trimmed = targetDir.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('目标下载目录不能为空');
    }
    final normalized = p.normalize(trimmed);
    if (p.equals(normalized, p.normalize(_directory))) {
      return _directory;
    }

    await pauseAllAndWait();

    await DownloadStorageMigrator.moveDirectoryContents(_directory, normalized);

    _directory = normalized;
    await Directory(_directory).create(recursive: true);
    await _loadJobs();
    return _directory;
  }

  String _cleanDramaDir(String id) {
    return id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
  }
}

void _persistJobsSnapshot(
  String directory,
  List<Map<String, dynamic>> snapshot,
  bool flush,
) {
  final content = jsonEncode(snapshot);
  final tmpFile = File(p.join(directory, 'jobs.json.tmp'));
  final jobsFile = File(p.join(directory, 'jobs.json'));
  final backupFile = File(p.join(directory, 'jobs.json.bak'));
  if (jobsFile.existsSync()) {
    try {
      final prev = jobsFile.readAsStringSync();
      if (prev.trim().isNotEmpty) {
        final bakTmp = File(p.join(directory, 'jobs.json.bak.tmp'));
        bakTmp.writeAsStringSync(prev, flush: false);
        try {
          bakTmp.renameSync(backupFile.path);
        } catch (_) {
          if (backupFile.existsSync()) backupFile.deleteSync();
          bakTmp.renameSync(backupFile.path);
        }
      }
    } catch (_) {}
  }
  tmpFile.writeAsStringSync(content, flush: flush);
  try {
    tmpFile.renameSync(jobsFile.path);
  } catch (_) {
    if (jobsFile.existsSync()) {
      jobsFile.deleteSync();
    }
    tmpFile.renameSync(jobsFile.path);
  }
}

/// 代理共享底层连接池的轻量客户端，单任务取消时仅标记关闭本身而不破坏公共连接池
class _ScopedTaskHttpClient extends http.BaseClient {
  _ScopedTaskHttpClient(this._inner);

  final http.Client _inner;
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (_closed) {
      throw http.ClientException('下载任务已取消', request.url);
    }
    return _inner.send(request);
  }

  @override
  void close() {
    _closed = true;
  }
}
