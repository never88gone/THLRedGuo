import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import 'package:THLRedLook/core/download/download_active_task.dart';
import 'package:THLRedLook/core/media/media_pipeline.dart';

abstract final class DownloadJobExecutor {
  static const int _rangeProbeSize = 65536;
  static const int _minMultiRangeBytes = 512 * 1024;
  static const int _maxRangeConcurrency = 6;
  static const int _hlsConcurrency = 6;
  static const int _saveThrottleMs = 800;
  static const int _workerProgressThrottleMs = 350;
  static const int _sinkFlushIntervalBytes = 1024 * 1024;

  static Future<void> execute({
    required String jobId,
    required Map<String, dynamic> job,
    required String directory,
    required DownloadActiveTask activeTask,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> input)?
    resolvePlayback,
    required Future<void> Function() onSave,
    bool useWorkerIsolate = true,
  }) async {
    final drama = Map<String, dynamic>.from(job['drama'] as Map? ?? {});
    final dramaId = drama['id']?.toString() ?? 'drama';
    final cleanId = dramaId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dramaDir = Directory(p.join(directory, cleanId));
    await dramaDir.create(recursive: true);

    final index = (job['index'] as num?)?.toInt() ?? 1;
    final mp4File = File(p.join(dramaDir.path, 'ep_$index.mp4'));
    final partFile = File(p.join(dramaDir.path, 'ep_$index.mp4.part'));
    final partsDir = Directory(p.join(dramaDir.path, 'ep_${index}_parts'));

    if (await mp4File.exists() && await mp4File.length() > 0) {
      final length = await mp4File.length();
      job['state'] = 'completed';
      job['bytes'] = length;
      job['total'] = length;
      job['progress'] = 1.0;
      job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
      await onSave();
      return;
    }

    if (resolvePlayback == null) {
      throw StateError('流媒体解析引擎未就绪');
    }

    final resolved = await resolvePlayback({
      'action': 'resolve',
      'scope': 'download',
      'drama': drama,
      'chapter': job['chapter'],
      'index': index,
      'quality': job['quality'] ?? 0,
    });

    if (activeTask.isCancelled) return;

    final url = resolved['url']?.toString() ?? '';
    if (url.isEmpty) {
      throw StateError('解析下载直链失败');
    }

    final rawHeaders = resolved['headers'] as Map? ?? {};
    final headers = <String, String>{};
    rawHeaders.forEach((k, v) {
      if (k != null && v != null) {
        headers[k.toString()] = v.toString();
      }
    });

    final decryptionKey = resolved['decryptionKey']?.toString() ?? '';
    if (decryptionKey.isNotEmpty) {
      job['decryptionKey'] = decryptionKey;
    }
    final resolvedQuality = (resolved['quality'] as num?)?.toInt() ?? 0;
    if (resolvedQuality > 0) {
      job['actualQuality'] = resolvedQuality;
    }

    final mimeHint = (resolved['mimeType']?.toString() ?? '').toLowerCase();

    if (useWorkerIsolate) {
      await _executeTransferInIsolate(
        url: url,
        headers: headers,
        mimeHint: mimeHint,
        dramaDir: dramaDir,
        index: index,
        partFile: partFile,
        mp4File: mp4File,
        partsDir: partsDir,
        job: job,
        activeTask: activeTask,
        onSave: onSave,
      );
      return;
    }

    final uri = Uri.parse(url);
    final outcome = await _executeTransfer(
      uri: uri,
      headers: headers,
      mimeHint: mimeHint,
      dramaDir: dramaDir,
      index: index,
      partFile: partFile,
      mp4File: mp4File,
      partsDir: partsDir,
      initialTotal: (job['total'] as num?)?.toInt() ?? 0,
      activeTask: activeTask,
      onProgress: (bytes, total, progress) {
        _applyProgress(job, bytes: bytes, total: total, progress: progress);
      },
      onSave: onSave,
    );
    await _finishTransferOutcome(
      outcome: outcome,
      partFile: partFile,
      mp4File: mp4File,
      job: job,
      activeTask: activeTask,
      onSave: onSave,
    );
  }

  static void _applyProgress(
    Map<String, dynamic> job, {
    required int bytes,
    required int total,
    required double? progress,
  }) {
    job['bytes'] = bytes;
    if (total > 0) {
      job['total'] = total;
    }
    if (progress != null) {
      job['progress'] = progress;
    }
  }

  static Future<void> _executeTransferInIsolate({
    required String url,
    required Map<String, String> headers,
    required String mimeHint,
    required Directory dramaDir,
    required int index,
    required File partFile,
    required File mp4File,
    required Directory partsDir,
    required Map<String, dynamic> job,
    required DownloadActiveTask activeTask,
    required Future<void> Function() onSave,
  }) async {
    final receivePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final completer = Completer<Map<String, dynamic>?>();
    SendPort? controlPort;
    var lastSave = DateTime.now();

    void cancelWorker() {
      controlPort?.send('cancel');
    }

    activeTask.onCancel = cancelWorker;

    late final StreamSubscription<dynamic> msgSub;
    late final StreamSubscription<dynamic> errSub;
    late final StreamSubscription<dynamic> exitSub;

    void finish(Object? result, [StackTrace? st]) {
      if (completer.isCompleted) return;
      if (result is _WorkerFailure) {
        completer.completeError(result.error, st);
      } else {
        completer.complete(result as Map<String, dynamic>?);
      }
    }

    msgSub = receivePort.listen((dynamic message) {
      if (message is SendPort) {
        controlPort = message;
        if (activeTask.isCancelled) {
          controlPort?.send('cancel');
        }
        return;
      }
      if (message is! Map) return;
      final type = message['type']?.toString() ?? '';
      if (type == 'progress') {
        if (activeTask.isCancelled) return;
        _applyProgress(
          job,
          bytes: (message['bytes'] as num?)?.toInt() ?? 0,
          total: (message['total'] as num?)?.toInt() ?? 0,
          progress: (message['progress'] as num?)?.toDouble(),
        );
        final now = DateTime.now();
        if (now.difference(lastSave).inMilliseconds >= _saveThrottleMs) {
          lastSave = now;
          unawaited(onSave());
        }
      } else if (type == 'done') {
        finish(Map<String, dynamic>.from(message));
      } else if (type == 'cancelled') {
        finish(null);
      } else if (type == 'error') {
        finish(
          _WorkerFailure(StateError(message['error']?.toString() ?? '下载失败')),
        );
      }
    });

    errSub = errorPort.listen((dynamic errorPayload) {
      final msg = errorPayload is List && errorPayload.isNotEmpty
          ? errorPayload.first.toString()
          : errorPayload.toString();
      finish(_WorkerFailure(StateError(msg)));
    });

    exitSub = exitPort.listen((_) {
      if (!completer.isCompleted) {
        if (activeTask.isCancelled) {
          finish(null);
        } else {
          finish(_WorkerFailure(StateError('下载工作线程意外退出')));
        }
      }
    });

    try {
      await Isolate.spawn(
        _downloadTransferWorkerEntry,
        <String, dynamic>{
          'replyPort': receivePort.sendPort,
          'url': url,
          'headers': headers,
          'mimeHint': mimeHint,
          'dramaDirPath': dramaDir.path,
          'index': index,
          'partFilePath': partFile.path,
          'mp4FilePath': mp4File.path,
          'partsDirPath': partsDir.path,
          'initialTotal': (job['total'] as num?)?.toInt() ?? 0,
        },
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
        debugName: 'THLDownloadWorker',
      );
      if (activeTask.isCancelled) {
        cancelWorker();
      }
      final outcome = await completer.future;
      if (outcome == null || activeTask.isCancelled) return;
      await _finishTransferOutcome(
        outcome: outcome,
        partFile: partFile,
        mp4File: mp4File,
        job: job,
        activeTask: activeTask,
        onSave: onSave,
      );
    } finally {
      if (identical(activeTask.onCancel, cancelWorker)) {
        activeTask.onCancel = null;
      }
      await msgSub.cancel();
      await errSub.cancel();
      await exitSub.cancel();
      receivePort.close();
      errorPort.close();
      exitPort.close();
    }
  }

  static Future<void> _finishTransferOutcome({
    required Map<String, dynamic>? outcome,
    required File partFile,
    required File mp4File,
    required Map<String, dynamic> job,
    required DownloadActiveTask activeTask,
    required Future<void> Function() onSave,
  }) async {
    if (outcome == null || activeTask.isCancelled) return;
    if (outcome['needsHlsRemux'] != true) {
      final finalLength =
          (outcome['finalLength'] as num?)?.toInt() ??
          (await mp4File.exists() ? await mp4File.length() : 0);
      job['state'] = 'completed';
      job['bytes'] = finalLength;
      job['total'] = finalLength;
      job['progress'] = 1.0;
      job['error'] = '';
      job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
      await onSave();
      return;
    }

    final workDir = Directory(outcome['workDirPath'] as String);
    final localM3u8 = File(outcome['localM3u8Path'] as String);
    final initFileName = outcome['initFileName'] as String?;
    final localNames = (outcome['localNames'] as List).cast<String>();

    try {
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final executor = FFmpegExecutor();
      void cancelRemux() {
        unawaited(executor.cancel());
      }

      activeTask.onCancel = cancelRemux;
      var remuxed = false;
      try {
        await executor.run([
          '-allowed_extensions',
          'ALL',
          '-extension_picky',
          '0',
          '-i',
          localM3u8.path,
          '-map',
          '0:v:0?',
          '-map',
          '0:a:0?',
          '-c',
          'copy',
          '-map_metadata',
          '-1',
          '-avoid_negative_ts',
          'make_zero',
          '-movflags',
          '+faststart',
          '-f',
          'mp4',
          partFile.path,
        ]);
        remuxed = await partFile.exists() && await partFile.length() > 0;
      } catch (_) {
        if (activeTask.isCancelled) return;
        remuxed = false;
      } finally {
        if (identical(activeTask.onCancel, cancelRemux)) {
          activeTask.onCancel = null;
        }
      }

      if (activeTask.isCancelled) return;

      if (!remuxed) {
        await Isolate.run(
          () => _concatHlsSegmentsSync(
            workDirPath: workDir.path,
            partFilePath: partFile.path,
            initFileName: initFileName,
            localNames: localNames,
          ),
        );
      }

      if (activeTask.isCancelled) return;

      if (await mp4File.exists()) {
        await mp4File.delete();
      }
      await partFile.rename(mp4File.path);

      final finalLength = await mp4File.length();
      job['state'] = 'completed';
      job['bytes'] = finalLength;
      job['total'] = finalLength;
      job['progress'] = 1.0;
      job['error'] = '';
      job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
      await onSave();
    } finally {
      if (!activeTask.isCancelled) {
        try {
          if (await workDir.exists()) {
            await workDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }
  }

  static Future<Map<String, dynamic>?> _executeTransfer({
    required Uri uri,
    required Map<String, String> headers,
    required String mimeHint,
    required Directory dramaDir,
    required int index,
    required File partFile,
    required File mp4File,
    required Directory partsDir,
    required int initialTotal,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
  }) async {
    if (_looksLikeHlsUrl(uri, mimeHint)) {
      return _executeHls(
        uri: uri,
        headers: headers,
        dramaDir: dramaDir,
        index: index,
        jobTotalHint: initialTotal,
        activeTask: activeTask,
        onProgress: onProgress,
        onSave: onSave,
      );
    }

    var downloadedBytes = 0;
    if (await partFile.exists()) {
      downloadedBytes = await partFile.length();
    }

    if (downloadedBytes == 0 && await partsDir.exists()) {
      final resumed = await _tryResumeMultiRange(
        uri: uri,
        headers: headers,
        partsDir: partsDir,
        partFile: partFile,
        mp4File: mp4File,
        activeTask: activeTask,
        onProgress: onProgress,
        onSave: onSave,
      );
      if (activeTask.isCancelled) return null;
      if (resumed != null) return resumed;
    }

    if (downloadedBytes == 0) {
      final probeReq = http.Request('GET', uri)..headers.addAll(headers);
      probeReq.headers['Range'] = 'bytes=0-${_rangeProbeSize - 1}';

      final probeResp = await activeTask.client.send(probeReq);
      if (activeTask.isCancelled) return null;

      final probeType = (probeResp.headers['content-type'] ?? '').toLowerCase();
      if (probeType.contains('mpegurl') || probeType.contains('x-mpegurl')) {
        final range = _parseContentRange(probeResp.headers);
        if (probeResp.statusCode == 200 ||
            (range.total > 0 && range.total <= _rangeProbeSize)) {
          final playlistBytes = await _readStreamBytes(
            probeResp.stream,
            activeTask,
          );
          if (activeTask.isCancelled) return null;
          final playlistText = utf8.decode(playlistBytes, allowMalformed: true);
          if (playlistText.trimLeft().startsWith('#EXTM3U')) {
            return _executeHls(
              uri: uri,
              headers: headers,
              dramaDir: dramaDir,
              index: index,
              jobTotalHint: initialTotal,
              activeTask: activeTask,
              onProgress: onProgress,
              onSave: onSave,
              initialPlaylistText: playlistText,
            );
          }
        }
        return _executeHls(
          uri: uri,
          headers: headers,
          dramaDir: dramaDir,
          index: index,
          jobTotalHint: initialTotal,
          activeTask: activeTask,
          onProgress: onProgress,
          onSave: onSave,
        );
      }

      if (probeResp.statusCode == 206) {
        final range = _parseContentRange(probeResp.headers);
        final totalBytes = range.total;
        if (range.end > _rangeProbeSize * 2) {
          return _writeSingleStreamResponse(
            response: probeResp,
            partFile: partFile,
            mp4File: mp4File,
            initialBytes: 0,
            totalBytes: totalBytes > 0
                ? totalBytes
                : (probeResp.contentLength ?? 0),
            mode: FileMode.write,
            activeTask: activeTask,
            onProgress: onProgress,
            onSave: onSave,
          );
        }
        if (totalBytes > _minMultiRangeBytes) {
          final firstChunk = await _readStreamBytes(
            probeResp.stream,
            activeTask,
          );
          if (activeTask.isCancelled) return null;
          if (firstChunk.length >= totalBytes) {
            await partFile.writeAsBytes(firstChunk);
            return _finalizeFile(partFile, mp4File);
          }
          return _downloadMultiRange(
            uri: uri,
            headers: headers,
            totalBytes: totalBytes,
            firstChunk: firstChunk,
            partsDir: partsDir,
            partFile: partFile,
            mp4File: mp4File,
            activeTask: activeTask,
            onProgress: onProgress,
            onSave: onSave,
          );
        }
        final firstChunk = await _readStreamBytes(probeResp.stream, activeTask);
        if (activeTask.isCancelled) return null;
        await partFile.writeAsBytes(firstChunk);
        downloadedBytes = firstChunk.length;
        if (totalBytes > 0 && downloadedBytes >= totalBytes) {
          return _finalizeFile(partFile, mp4File);
        }
      } else if (probeResp.statusCode == 200) {
        return _writeSingleStreamResponse(
          response: probeResp,
          partFile: partFile,
          mp4File: mp4File,
          initialBytes: 0,
          totalBytes: probeResp.contentLength ?? 0,
          mode: FileMode.write,
          activeTask: activeTask,
          onProgress: onProgress,
          onSave: onSave,
        );
      } else if (probeResp.statusCode != 416) {
        throw StateError('下载请求失败: HTTP ${probeResp.statusCode}');
      }
    }

    final request = http.Request('GET', uri)..headers.addAll(headers);
    if (downloadedBytes > 0) {
      request.headers['Range'] = 'bytes=$downloadedBytes-';
    }

    final streamedResponse = await activeTask.client.send(request);
    if (activeTask.isCancelled) return null;

    final contentType = (streamedResponse.headers['content-type'] ?? '')
        .toLowerCase();
    if (downloadedBytes == 0 &&
        (contentType.contains('mpegurl') ||
            contentType.contains('x-mpegurl'))) {
      final playlistBytes = await _readStreamBytes(
        streamedResponse.stream,
        activeTask,
      );
      if (activeTask.isCancelled) return null;
      final playlistText = utf8.decode(playlistBytes, allowMalformed: true);
      if (playlistText.trimLeft().startsWith('#EXTM3U')) {
        return _executeHls(
          uri: uri,
          headers: headers,
          dramaDir: dramaDir,
          index: index,
          jobTotalHint: initialTotal,
          activeTask: activeTask,
          onProgress: onProgress,
          onSave: onSave,
          initialPlaylistText: playlistText,
        );
      }
    }

    var totalBytes = initialTotal;
    FileMode mode;

    if (streamedResponse.statusCode == 206) {
      final contentLen = streamedResponse.contentLength ?? 0;
      totalBytes = downloadedBytes + contentLen;
      mode = FileMode.append;
    } else if (streamedResponse.statusCode == 200) {
      downloadedBytes = 0;
      totalBytes = streamedResponse.contentLength ?? 0;
      mode = FileMode.write;
    } else if (streamedResponse.statusCode == 416) {
      if (downloadedBytes > 0) {
        return _finalizeFile(partFile, mp4File);
      } else {
        throw StateError('服务器返回 HTTP 416 Range Not Satisfiable');
      }
    } else {
      throw StateError('下载请求失败: HTTP ${streamedResponse.statusCode}');
    }

    return _writeSingleStreamResponse(
      response: streamedResponse,
      partFile: partFile,
      mp4File: mp4File,
      initialBytes: downloadedBytes,
      totalBytes: totalBytes,
      mode: mode,
      activeTask: activeTask,
      onProgress: onProgress,
      onSave: onSave,
    );
  }

  static Future<Map<String, dynamic>?> _writeSingleStreamResponse({
    required http.StreamedResponse response,
    required File partFile,
    required File mp4File,
    required int initialBytes,
    required int totalBytes,
    required FileMode mode,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
  }) async {
    var downloadedBytes = initialBytes;
    onProgress(
      downloadedBytes,
      totalBytes,
      totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : null,
    );

    final sink = partFile.openWrite(mode: mode);
    activeTask.sink = sink;

    var lastUpdate = DateTime.now();
    var pendingFlushBytes = 0;

    try {
      await for (final chunk in response.stream) {
        if (activeTask.isCancelled) break;
        sink.add(chunk);
        downloadedBytes += chunk.length;
        pendingFlushBytes += chunk.length;
        if (pendingFlushBytes >= _sinkFlushIntervalBytes) {
          pendingFlushBytes = 0;
          await sink.flush();
          if (activeTask.isCancelled) break;
        }
        onProgress(
          downloadedBytes,
          totalBytes,
          totalBytes > 0
              ? (downloadedBytes / totalBytes).clamp(0.0, 1.0)
              : null,
        );

        final now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds >= _saveThrottleMs) {
          lastUpdate = now;
          unawaited(onSave());
        }
      }

      if (!activeTask.isCancelled) {
        await sink.flush();
      }
    } finally {
      await sink.close();
      activeTask.sink = null;
    }

    if (activeTask.isCancelled) {
      return null;
    }

    return _finalizeFile(partFile, mp4File);
  }

  static Future<Map<String, dynamic>> _finalizeFile(
    File partFile,
    File mp4File,
  ) async {
    if (await partFile.exists()) {
      if (await mp4File.exists()) {
        await mp4File.delete();
      }
      await partFile.rename(mp4File.path);
    }

    final finalLength = await mp4File.length();
    return {'needsHlsRemux': false, 'finalLength': finalLength};
  }

  static ({int end, int total}) _parseContentRange(
    Map<String, String> headers,
  ) {
    final raw = headers['content-range'];
    if (raw == null || raw.isEmpty) return (end: 0, total: 0);
    final match = RegExp(
      r'bytes\s+\d+-(\d+)/(\d+|\*)',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) return (end: 0, total: 0);
    final end = int.tryParse(match.group(1)!) ?? 0;
    final total = match.group(2) == '*'
        ? 0
        : (int.tryParse(match.group(2)!) ?? 0);
    return (end: end, total: total);
  }

  static Future<Map<String, dynamic>?> _tryResumeMultiRange({
    required Uri uri,
    required Map<String, String> headers,
    required Directory partsDir,
    required File partFile,
    required File mp4File,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
  }) async {
    final metaFile = File(p.join(partsDir.path, 'meta.json'));
    if (!await metaFile.exists()) return null;
    try {
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map) return null;
      final totalBytes = (meta['total'] as num?)?.toInt() ?? 0;
      final rawRanges = meta['chunks'] as List?;
      if (totalBytes <= 0 || rawRanges == null || rawRanges.isEmpty) {
        return null;
      }
      final chunks = <(int, int)>[];
      for (final item in rawRanges) {
        if (item is List && item.length == 2) {
          chunks.add(((item[0] as num).toInt(), (item[1] as num).toInt()));
        }
      }
      if (chunks.isEmpty) return null;
      return await _runRangeWorkers(
        uri: uri,
        headers: headers,
        totalBytes: totalBytes,
        chunks: chunks,
        partsDir: partsDir,
        partFile: partFile,
        mp4File: mp4File,
        activeTask: activeTask,
        onProgress: onProgress,
        onSave: onSave,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _downloadMultiRange({
    required Uri uri,
    required Map<String, String> headers,
    required int totalBytes,
    required Uint8List firstChunk,
    required Directory partsDir,
    required File partFile,
    required File mp4File,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
  }) async {
    if (await partsDir.exists()) {
      await partsDir.delete(recursive: true);
    }
    await partsDir.create(recursive: true);

    final firstLen = firstChunk.length;
    await File(
      p.join(partsDir.path, 'part_00000.bin'),
    ).writeAsBytes(firstChunk);

    final remaining = totalBytes - firstLen;
    final targetChunks = math.max(_maxRangeConcurrency, 12);
    final chunkSize = math.max(256 * 1024, (remaining / targetChunks).ceil());

    final chunks = <(int, int)>[(0, firstLen - 1)];
    var offset = firstLen;
    while (offset < totalBytes) {
      final end = math.min(totalBytes - 1, offset + chunkSize - 1);
      chunks.add((offset, end));
      offset = end + 1;
    }

    final metaFile = File(p.join(partsDir.path, 'meta.json'));
    await metaFile.writeAsString(
      jsonEncode({
        'total': totalBytes,
        'chunks': [
          for (final c in chunks) [c.$1, c.$2],
        ],
      }),
    );

    return _runRangeWorkers(
      uri: uri,
      headers: headers,
      totalBytes: totalBytes,
      chunks: chunks,
      partsDir: partsDir,
      partFile: partFile,
      mp4File: mp4File,
      activeTask: activeTask,
      onProgress: onProgress,
      onSave: onSave,
    );
  }

  static Future<Map<String, dynamic>?> _runRangeWorkers({
    required Uri uri,
    required Map<String, String> headers,
    required int totalBytes,
    required List<(int, int)> chunks,
    required Directory partsDir,
    required File partFile,
    required File mp4File,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
  }) async {
    final chunkProgress = List<int>.filled(chunks.length, 0);
    final pendingIndices = <int>[];
    for (var i = 0; i < chunks.length; i++) {
      final expectedLen = chunks[i].$2 - chunks[i].$1 + 1;
      final file = File(
        p.join(partsDir.path, 'part_${i.toString().padLeft(5, '0')}.bin'),
      );
      if (await file.exists() && await file.length() == expectedLen) {
        chunkProgress[i] = expectedLen;
      } else {
        pendingIndices.add(i);
      }
    }

    var totalDownloaded = chunkProgress.fold<int>(0, (a, b) => a + b);
    onProgress(
      totalDownloaded,
      totalBytes,
      (totalDownloaded / totalBytes).clamp(0.0, 0.99),
    );

    var cursor = 0;
    var lastUpdate = DateTime.now();

    void reportProgress(int idx, int delta) {
      chunkProgress[idx] += delta;
      totalDownloaded += delta;
      onProgress(
        totalDownloaded,
        totalBytes,
        (totalDownloaded / totalBytes).clamp(0.0, 0.99),
      );
      final now = DateTime.now();
      if (now.difference(lastUpdate).inMilliseconds >= _saveThrottleMs) {
        lastUpdate = now;
        unawaited(onSave());
      }
    }

    Future<void> worker() async {
      while (!activeTask.isCancelled) {
        if (cursor >= pendingIndices.length) break;
        final chunkIdx = pendingIndices[cursor++];
        final (start, end) = chunks[chunkIdx];
        final expectedLen = end - start + 1;
        final partTarget = File(
          p.join(
            partsDir.path,
            'part_${chunkIdx.toString().padLeft(5, '0')}.bin',
          ),
        );
        final partTmp = File('${partTarget.path}.tmp');

        Object? lastError;
        var succeeded = false;
        for (var attempt = 0; attempt <= 2; attempt++) {
          if (activeTask.isCancelled) return;
          var chunkWritten = 0;
          try {
            var resumeOffset = 0;
            if (await partTmp.exists()) {
              final existingLen = await partTmp.length();
              if (existingLen > 0 && existingLen < expectedLen) {
                resumeOffset = existingLen;
              } else {
                await partTmp.delete();
              }
            }
            if (resumeOffset > chunkProgress[chunkIdx]) {
              reportProgress(chunkIdx, resumeOffset - chunkProgress[chunkIdx]);
            }
            chunkWritten = resumeOffset;

            final reqStart = start + resumeOffset;
            final req = http.Request('GET', uri)..headers.addAll(headers);
            req.headers['Range'] = 'bytes=$reqStart-$end';
            final resp = await activeTask.client
                .send(req)
                .timeout(const Duration(seconds: 30));
            if (resp.statusCode != 206 &&
                !(reqStart == 0 && resp.statusCode == 200)) {
              throw StateError('分片响应异常 HTTP ${resp.statusCode}');
            }
            final sink = partTmp.openWrite(
              mode: resumeOffset > 0 ? FileMode.append : FileMode.write,
            );
            var pendingFlushBytes = 0;
            try {
              await for (final data in resp.stream) {
                if (activeTask.isCancelled) break;
                final remain = expectedLen - chunkWritten;
                if (remain <= 0) break;
                final slice = data.length <= remain
                    ? data
                    : data.sublist(0, remain);
                sink.add(slice);
                pendingFlushBytes += slice.length;
                if (pendingFlushBytes >= _sinkFlushIntervalBytes) {
                  pendingFlushBytes = 0;
                  await sink.flush();
                  if (activeTask.isCancelled) break;
                }
                chunkWritten += slice.length;
                reportProgress(chunkIdx, slice.length);
              }
              if (!activeTask.isCancelled) {
                await sink.flush();
              }
            } finally {
              await sink.close();
            }
            if (activeTask.isCancelled) return;
            if (chunkWritten != expectedLen) {
              throw StateError('分片大小不完整 ($chunkWritten/$expectedLen)');
            }
            if (await partTarget.exists()) await partTarget.delete();
            await partTmp.rename(partTarget.path);
            succeeded = true;
            break;
          } catch (e) {
            lastError = e;
            if (activeTask.isCancelled || attempt >= 2) break;
            await Future<void>.delayed(
              Duration(milliseconds: 250 * (attempt + 1)),
            );
          }
        }
        if (!succeeded && !activeTask.isCancelled) {
          throw lastError ?? StateError('分片 $chunkIdx 下载失败');
        }
      }
    }

    if (pendingIndices.isNotEmpty) {
      final concurrency = math.min(_maxRangeConcurrency, pendingIndices.length);
      await Future.wait(List.generate(concurrency, (_) => worker()));
    }
    if (activeTask.isCancelled) return null;

    final outSink = partFile.openWrite(mode: FileMode.write);
    activeTask.sink = outSink;
    try {
      for (var i = 0; i < chunks.length; i++) {
        if (activeTask.isCancelled) return null;
        final seg = File(
          p.join(partsDir.path, 'part_${i.toString().padLeft(5, '0')}.bin'),
        );
        await outSink.addStream(seg.openRead());
      }
      await outSink.flush();
    } finally {
      await outSink.close();
      activeTask.sink = null;
    }

    if (activeTask.isCancelled) return null;

    final outcome = await _finalizeFile(partFile, mp4File);
    try {
      if (await partsDir.exists()) {
        await partsDir.delete(recursive: true);
      }
    } catch (_) {}
    return outcome;
  }

  static final RegExp _hlsUrlPattern = RegExp(
    r'(?:\.|/)m3u8(?:$|[?&/#])|[?&](?:format|type)=m3u8(?:&|$)',
    caseSensitive: false,
  );

  static bool _looksLikeHlsUrl(Uri uri, String mimeHint) {
    final full = uri.toString().toLowerCase();
    return _hlsUrlPattern.hasMatch(full) || mimeHint.contains('mpegurl');
  }

  static Future<Uint8List> _readStreamBytes(
    Stream<List<int>> stream,
    DownloadActiveTask activeTask,
  ) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (activeTask.isCancelled) break;
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static Future<Uint8List> _fetchBytes(
    http.Client client,
    Uri uri,
    Map<String, String> headers,
    DownloadActiveTask activeTask, {
    int retries = 2,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= retries; attempt++) {
      if (activeTask.isCancelled) throw StateError('下载已取消');
      try {
        final req = http.Request('GET', uri)..headers.addAll(headers);
        final resp = await client
            .send(req)
            .timeout(const Duration(seconds: 30));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw StateError('HTTP ${resp.statusCode}');
        }
        return await _readStreamBytes(
          resp.stream,
          activeTask,
        ).timeout(const Duration(seconds: 60));
      } catch (e) {
        lastError = e;
        if (activeTask.isCancelled || attempt >= retries) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
    throw lastError ?? StateError('网络请求失败');
  }

  static Future<Map<String, dynamic>?> _executeHls({
    required Uri uri,
    required Map<String, String> headers,
    required Directory dramaDir,
    required int index,
    required int jobTotalHint,
    required DownloadActiveTask activeTask,
    required void Function(int bytes, int total, double? progress) onProgress,
    required Future<void> Function() onSave,
    String? initialPlaylistText,
  }) async {
    var playlistUri = uri;
    var playlistText =
        initialPlaylistText ??
        utf8.decode(
          await _fetchBytes(
            activeTask.client,
            playlistUri,
            headers,
            activeTask,
          ),
          allowMalformed: true,
        );
    if (activeTask.isCancelled) return null;

    for (var depth = 0; depth < 3; depth++) {
      if (!playlistText.contains('#EXT-X-STREAM-INF')) break;
      final subUri = _pickBestVariantUri(playlistUri, playlistText);
      if (subUri == null) break;
      playlistUri = subUri;
      playlistText = utf8.decode(
        await _fetchBytes(activeTask.client, playlistUri, headers, activeTask),
        allowMalformed: true,
      );
      if (activeTask.isCancelled) return null;
    }

    final parsed = _parseMediaPlaylist(playlistUri, playlistText);
    if (parsed.segments.isEmpty) {
      throw StateError('HLS 清单未包含可用媒体分片');
    }

    final workDir = Directory(p.join(dramaDir.path, 'ep_${index}_hls'));
    await workDir.create(recursive: true);

    final keyCache = <String, Uint8List>{};
    for (final seg in parsed.segments) {
      final key = seg.key;
      if (key == null || key.method != 'AES-128' || key.uri == null) {
        continue;
      }
      final keyUrlStr = key.uri.toString();
      if (!keyCache.containsKey(keyUrlStr)) {
        final keyBytes = await _fetchBytes(
          activeTask.client,
          key.uri!,
          headers,
          activeTask,
        );
        if (keyBytes.length != 16) {
          throw StateError('HLS 解密密钥长度无效 (${keyBytes.length})');
        }
        keyCache[keyUrlStr] = keyBytes;
      }
      if (activeTask.isCancelled) return null;
    }

    String? initFileName;
    if (parsed.initMapUri != null) {
      final initBytes = await _fetchBytes(
        activeTask.client,
        parsed.initMapUri!,
        headers,
        activeTask,
      );
      if (activeTask.isCancelled) return null;
      initFileName = 'init.mp4';
      await File(p.join(workDir.path, initFileName)).writeAsBytes(initBytes);
    }

    final totalSegments = parsed.segments.length;
    final localNames = List<String?>.filled(totalSegments, null);
    var completedSegments = 0;
    var downloadedBytes = 0;
    var nextCursor = 0;
    var lastSave = DateTime.now();
    final aesCbc = AesCbc.with128bits(macAlgorithm: MacAlgorithm.empty);

    Future<void> worker() async {
      while (!activeTask.isCancelled) {
        final segIdx = nextCursor++;
        if (segIdx >= totalSegments) break;
        final seg = parsed.segments[segIdx];
        final segName = 'seg_${segIdx.toString().padLeft(5, '0')}.ts';
        final segFile = File(p.join(workDir.path, segName));

        if (await segFile.exists() && await segFile.length() > 0) {
          downloadedBytes += await segFile.length();
          localNames[segIdx] = segName;
          completedSegments++;
        } else {
          var segBytes = await _fetchBytes(
            activeTask.client,
            seg.uri,
            headers,
            activeTask,
          );
          if (activeTask.isCancelled) return;

          final key = seg.key;
          if (key != null && key.method == 'AES-128' && key.uri != null) {
            final keyBytes = keyCache[key.uri.toString()]!;
            final iv = key.iv ?? _sequenceIv(seg.sequence);
            segBytes = await _decryptAes128Cbc(aesCbc, segBytes, keyBytes, iv);
          }
          await segFile.writeAsBytes(segBytes);
          downloadedBytes += segBytes.length;
          localNames[segIdx] = segName;
          completedSegments++;
        }

        final avgPerSeg = downloadedBytes / completedSegments;
        final estimatedTotal = math.max(
          jobTotalHint,
          (avgPerSeg * totalSegments).round(),
        );
        onProgress(
          downloadedBytes,
          estimatedTotal,
          (0.05 + 0.85 * (completedSegments / totalSegments)).clamp(0.05, 0.90),
        );

        final now = DateTime.now();
        if (now.difference(lastSave).inMilliseconds >= _saveThrottleMs) {
          lastSave = now;
          unawaited(onSave());
        }
      }
    }

    final concurrency = totalSegments < _hlsConcurrency
        ? totalSegments
        : _hlsConcurrency;
    await Future.wait(List.generate(concurrency, (_) => worker()));
    if (activeTask.isCancelled) return null;

    final m3u8Buf = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#EXT-X-VERSION:3')
      ..writeln('#EXT-X-TARGETDURATION:${parsed.targetDuration}')
      ..writeln('#EXT-X-MEDIA-SEQUENCE:${parsed.mediaSequence}');
    if (initFileName != null) {
      m3u8Buf.writeln('#EXT-X-MAP:URI="$initFileName"');
    }
    final resolvedNames = <String>[];
    for (var i = 0; i < totalSegments; i++) {
      final name = localNames[i];
      if (name == null) {
        throw StateError('第 ${i + 1} 个分片缺失');
      }
      resolvedNames.add(name);
      m3u8Buf.writeln('#EXTINF:${parsed.segments[i].duration},');
      m3u8Buf.writeln(name);
    }
    m3u8Buf.writeln('#EXT-X-ENDLIST');

    final localM3u8 = File(p.join(workDir.path, 'local.m3u8'));
    await localM3u8.writeAsString(m3u8Buf.toString(), flush: true);

    return {
      'needsHlsRemux': true,
      'workDirPath': workDir.path,
      'localM3u8Path': localM3u8.path,
      'initFileName': initFileName,
      'localNames': resolvedNames,
    };
  }

  static Future<Uint8List> _decryptAes128Cbc(
    AesCbc aesCbc,
    Uint8List cipherBytes,
    Uint8List keyBytes,
    Uint8List iv,
  ) async {
    if (cipherBytes.isEmpty) return cipherBytes;
    final box = SecretBox(cipherBytes, nonce: iv, mac: Mac.empty);
    final decrypted = await aesCbc.decrypt(box, secretKey: SecretKey(keyBytes));
    return Uint8List.fromList(decrypted);
  }

  static Uint8List _sequenceIv(int sequence) {
    final iv = Uint8List(16);
    var value = sequence;
    for (var i = 15; i >= 8 && value > 0; i--) {
      iv[i] = value & 0xff;
      value >>= 8;
    }
    return iv;
  }

  static Uri? _pickBestVariantUri(Uri baseUri, String content) {
    final lines = const LineSplitter().convert(content);
    Uri? bestUri;
    var bestBandwidth = -1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
      final bw = bwMatch != null ? (int.tryParse(bwMatch.group(1)!) ?? 0) : 0;
      for (var j = i + 1; j < lines.length; j++) {
        final next = lines[j].trim();
        if (next.isEmpty || next.startsWith('#')) continue;
        if (bw >= bestBandwidth) {
          bestBandwidth = bw;
          bestUri = baseUri.resolve(next);
        }
        i = j;
        break;
      }
    }
    return bestUri;
  }

  static _HlsPlaylist _parseMediaPlaylist(Uri baseUri, String content) {
    final lines = const LineSplitter().convert(content);
    var mediaSequence = 0;
    var targetDuration = 10;
    Uri? initMapUri;
    _HlsKey? currentKey;
    var nextDuration = '10.0';
    final segments = <_HlsSegment>[];

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        mediaSequence =
            int.tryParse(line.substring('#EXT-X-MEDIA-SEQUENCE:'.length)) ?? 0;
      } else if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        targetDuration =
            int.tryParse(line.substring('#EXT-X-TARGETDURATION:'.length)) ?? 10;
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriMatch != null) {
          initMapUri = baseUri.resolve(uriMatch.group(1)!);
        }
      } else if (line.startsWith('#EXT-X-KEY:')) {
        final methodMatch = RegExp(r'METHOD=([^,\s]+)').firstMatch(line);
        final method = (methodMatch?.group(1) ?? 'NONE').toUpperCase();
        if (method == 'NONE') {
          currentKey = null;
        } else {
          final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
          final ivMatch = RegExp(r'IV=0[xX]([0-9a-fA-F]+)').firstMatch(line);
          Uint8List? iv;
          if (ivMatch != null) {
            iv = _parseHexIv(ivMatch.group(1)!);
          }
          currentKey = _HlsKey(
            method: method,
            uri: uriMatch != null ? baseUri.resolve(uriMatch.group(1)!) : null,
            iv: iv,
          );
        }
      } else if (line.startsWith('#EXTINF:')) {
        final commaIdx = line.indexOf(',');
        final rawDur = commaIdx > 8
            ? line.substring(8, commaIdx)
            : line.substring(8);
        if (rawDur.trim().isNotEmpty) nextDuration = rawDur.trim();
      } else if (!line.startsWith('#')) {
        segments.add(
          _HlsSegment(
            uri: baseUri.resolve(line),
            sequence: mediaSequence + segments.length,
            duration: nextDuration,
            key: currentKey,
          ),
        );
      }
    }

    return _HlsPlaylist(
      mediaSequence: mediaSequence,
      targetDuration: targetDuration,
      initMapUri: initMapUri,
      segments: segments,
    );
  }

  static Uint8List _parseHexIv(String hex) {
    final padded = hex.padLeft(32, '0');
    final bytes = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      bytes[i] = int.parse(padded.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }
}

class _HlsPlaylist {
  const _HlsPlaylist({
    required this.mediaSequence,
    required this.targetDuration,
    required this.initMapUri,
    required this.segments,
  });
  final int mediaSequence;
  final int targetDuration;
  final Uri? initMapUri;
  final List<_HlsSegment> segments;
}

class _HlsKey {
  const _HlsKey({required this.method, required this.uri, required this.iv});
  final String method;
  final Uri? uri;
  final Uint8List? iv;
}

class _HlsSegment {
  const _HlsSegment({
    required this.uri,
    required this.sequence,
    required this.duration,
    required this.key,
  });
  final Uri uri;
  final int sequence;
  final String duration;
  final _HlsKey? key;
}

class _WorkerFailure {
  const _WorkerFailure(this.error);
  final Object error;
}

void _concatHlsSegmentsSync({
  required String workDirPath,
  required String partFilePath,
  required String? initFileName,
  required List<String> localNames,
}) {
  final out = File(partFilePath).openSync(mode: FileMode.write);
  try {
    if (initFileName != null) {
      out.writeFromSync(
        File(p.join(workDirPath, initFileName)).readAsBytesSync(),
      );
    }
    for (final name in localNames) {
      out.writeFromSync(File(p.join(workDirPath, name)).readAsBytesSync());
    }
    out.flushSync();
  } finally {
    out.closeSync();
  }
}

Future<void> _downloadTransferWorkerEntry(Map<String, dynamic> request) async {
  final replyPort = request['replyPort'] as SendPort;
  final controlPort = ReceivePort();
  replyPort.send(controlPort.sendPort);

  final ioClient = HttpClient()
    ..maxConnectionsPerHost = 8
    ..idleTimeout = const Duration(seconds: 20)
    ..connectionTimeout = const Duration(seconds: 15);
  final activeTask = DownloadActiveTask(IOClient(ioClient));

  final controlSub = controlPort.listen((dynamic message) {
    if (message == 'cancel') {
      activeTask.cancel();
    }
  });

  var lastProgressSent = DateTime.fromMillisecondsSinceEpoch(0);

  try {
    final uri = Uri.parse(request['url'] as String);
    final rawHeaders = request['headers'] as Map? ?? const {};
    final headers = <String, String>{
      for (final entry in rawHeaders.entries)
        entry.key.toString(): entry.value.toString(),
    };
    final outcome = await DownloadJobExecutor._executeTransfer(
      uri: uri,
      headers: headers,
      mimeHint: request['mimeHint'] as String? ?? '',
      dramaDir: Directory(request['dramaDirPath'] as String),
      index: (request['index'] as num).toInt(),
      partFile: File(request['partFilePath'] as String),
      mp4File: File(request['mp4FilePath'] as String),
      partsDir: Directory(request['partsDirPath'] as String),
      initialTotal: (request['initialTotal'] as num?)?.toInt() ?? 0,
      activeTask: activeTask,
      onProgress: (bytes, total, progress) {
        if (activeTask.isCancelled) return;
        final now = DateTime.now();
        if (now.difference(lastProgressSent).inMilliseconds <
            DownloadJobExecutor._workerProgressThrottleMs) {
          return;
        }
        lastProgressSent = now;
        replyPort.send({
          'type': 'progress',
          'bytes': bytes,
          'total': total,
          'progress': ?progress,
        });
      },
      onSave: () async {},
    );
    if (activeTask.isCancelled || outcome == null) {
      replyPort.send({'type': 'cancelled'});
    } else {
      replyPort.send({'type': 'done', ...outcome});
    }
  } catch (e) {
    if (activeTask.isCancelled) {
      replyPort.send({'type': 'cancelled'});
    } else {
      replyPort.send({'type': 'error', 'error': e.toString()});
    }
  } finally {
    await controlSub.cancel();
    controlPort.close();
    activeTask.cancel();
    ioClient.close(force: true);
  }
}
