import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:THLRedLook/core/download/download_active_task.dart';
import 'package:THLRedLook/core/media/media_pipeline.dart';

/// 负责单个离线分集下载任务的网络请求、断点续传、HLS 分片拉取合并与文件写入执行器
abstract final class DownloadJobExecutor {
  static Future<void> execute({
    required String jobId,
    required Map<String, dynamic> job,
    required String directory,
    required DownloadActiveTask activeTask,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> input)?
    resolvePlayback,
    required Future<void> Function() onSave,
  }) async {
    final drama = Map<String, dynamic>.from(job['drama'] as Map? ?? {});
    final dramaId = drama['id']?.toString() ?? 'drama';
    final cleanId = dramaId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dramaDir = Directory(p.join(directory, cleanId));
    await dramaDir.create(recursive: true);

    final index = (job['index'] as num?)?.toInt() ?? 1;
    final mp4File = File(p.join(dramaDir.path, 'ep_$index.mp4'));
    final partFile = File(p.join(dramaDir.path, 'ep_$index.mp4.part'));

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

    final uri = Uri.parse(url);
    final mimeHint = (resolved['mimeType']?.toString() ?? '').toLowerCase();
    if (_looksLikeHlsUrl(uri, mimeHint)) {
      await _executeHls(
        uri: uri,
        headers: headers,
        dramaDir: dramaDir,
        index: index,
        partFile: partFile,
        mp4File: mp4File,
        job: job,
        activeTask: activeTask,
        onSave: onSave,
      );
      return;
    }

    var downloadedBytes = 0;
    if (await partFile.exists()) {
      downloadedBytes = await partFile.length();
    }

    final request = http.Request('GET', uri)..headers.addAll(headers);
    if (downloadedBytes > 0) {
      request.headers['Range'] = 'bytes=$downloadedBytes-';
    }

    final streamedResponse = await activeTask.client.send(request);
    if (activeTask.isCancelled) return;

    final contentType =
        (streamedResponse.headers['content-type'] ?? '').toLowerCase();
    if (downloadedBytes == 0 &&
        (contentType.contains('mpegurl') ||
            contentType.contains('x-mpegurl'))) {
      final playlistBytes = await _readStreamBytes(
        streamedResponse.stream,
        activeTask,
      );
      if (activeTask.isCancelled) return;
      final playlistText = utf8.decode(playlistBytes, allowMalformed: true);
      if (playlistText.trimLeft().startsWith('#EXTM3U')) {
        await _executeHls(
          uri: uri,
          headers: headers,
          dramaDir: dramaDir,
          index: index,
          partFile: partFile,
          mp4File: mp4File,
          job: job,
          activeTask: activeTask,
          onSave: onSave,
          initialPlaylistText: playlistText,
        );
        return;
      }
    }

    var totalBytes = job['total'] as int? ?? 0;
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
        totalBytes = downloadedBytes;
        mode = FileMode.append;
      } else {
        throw StateError('服务器返回 HTTP 416 Range Not Satisfiable');
      }
    } else {
      throw StateError('下载请求失败: HTTP ${streamedResponse.statusCode}');
    }

    job['total'] = totalBytes;
    job['bytes'] = downloadedBytes;
    if (totalBytes > 0) {
      job['progress'] = (downloadedBytes / totalBytes).clamp(0.0, 1.0);
    }

    final sink = partFile.openWrite(mode: mode);
    activeTask.sink = sink;

    var lastUpdate = DateTime.now();

    await for (final chunk in streamedResponse.stream) {
      if (activeTask.isCancelled) break;
      sink.add(chunk);
      downloadedBytes += chunk.length;
      job['bytes'] = downloadedBytes;
      if (totalBytes > 0) {
        job['progress'] = (downloadedBytes / totalBytes).clamp(0.0, 1.0);
      }

      final now = DateTime.now();
      if (now.difference(lastUpdate).inMilliseconds >= 500) {
        lastUpdate = now;
        onSave();
      }
    }

    await sink.flush();
    await sink.close();
    activeTask.sink = null;

    if (activeTask.isCancelled) {
      return;
    }

    if (await partFile.exists()) {
      if (await mp4File.exists()) {
        await mp4File.delete();
      }
      await partFile.rename(mp4File.path);
    }

    final finalLength = await mp4File.length();
    job['state'] = 'completed';
    job['bytes'] = finalLength;
    job['total'] = finalLength;
    job['progress'] = 1.0;
    job['error'] = '';
    job['revision'] = ((job['revision'] as num?)?.toInt() ?? 0) + 1;
    await onSave();
  }

  static bool _looksLikeHlsUrl(Uri uri, String mimeHint) {
    final path = uri.path.toLowerCase();
    return path.endsWith('.m3u8') ||
        path.contains('.m3u8') ||
        mimeHint.contains('mpegurl');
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
        final resp = await client.send(req).timeout(const Duration(seconds: 30));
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

  static Future<void> _executeHls({
    required Uri uri,
    required Map<String, String> headers,
    required Directory dramaDir,
    required int index,
    required File partFile,
    required File mp4File,
    required Map<String, dynamic> job,
    required DownloadActiveTask activeTask,
    required Future<void> Function() onSave,
    String? initialPlaylistText,
  }) async {
    var playlistUri = uri;
    var playlistText =
        initialPlaylistText ??
        utf8.decode(
          await _fetchBytes(activeTask.client, playlistUri, headers, activeTask),
          allowMalformed: true,
        );
    if (activeTask.isCancelled) return;

    // 若为主播放清单（Master Playlist），挑选最高码率子清单
    for (var depth = 0; depth < 3; depth++) {
      if (!playlistText.contains('#EXT-X-STREAM-INF')) break;
      final subUri = _pickBestVariantUri(playlistUri, playlistText);
      if (subUri == null) break;
      playlistUri = subUri;
      playlistText = utf8.decode(
        await _fetchBytes(activeTask.client, playlistUri, headers, activeTask),
        allowMalformed: true,
      );
      if (activeTask.isCancelled) return;
    }

    final parsed = _parseMediaPlaylist(playlistUri, playlistText);
    if (parsed.segments.isEmpty) {
      throw StateError('HLS 清单未包含可用媒体分片');
    }

    final workDir = Directory(p.join(dramaDir.path, 'ep_${index}_hls'));
    await workDir.create(recursive: true);

    try {
      // 1. 预下载并缓存所有解密密钥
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
        if (activeTask.isCancelled) return;
      }

      // 2. 若有初始化头分片 (#EXT-X-MAP)，下载到工作目录
      String? initFileName;
      if (parsed.initMapUri != null) {
        final initBytes = await _fetchBytes(
          activeTask.client,
          parsed.initMapUri!,
          headers,
          activeTask,
        );
        initFileName = 'init.mp4';
        await File(p.join(workDir.path, initFileName)).writeAsBytes(initBytes);
      }

      // 3. 并发下载分片并按需在端侧 AES-128-CBC 解密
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
              segBytes = await _decryptAes128Cbc(
                aesCbc,
                segBytes,
                keyBytes,
                iv,
              );
            }
            await segFile.writeAsBytes(segBytes, flush: true);
            downloadedBytes += segBytes.length;
            localNames[segIdx] = segName;
            completedSegments++;
          }

          final avgPerSeg = downloadedBytes / completedSegments;
          job['bytes'] = downloadedBytes;
          job['total'] = (avgPerSeg * totalSegments).round();
          job['progress'] = (0.05 + 0.85 * (completedSegments / totalSegments))
              .clamp(0.05, 0.90);

          final now = DateTime.now();
          if (now.difference(lastSave).inMilliseconds >= 500) {
            lastSave = now;
            unawaited(onSave());
          }
        }
      }

      final concurrency = totalSegments < 4 ? totalSegments : 4;
      await Future.wait(List.generate(concurrency, (_) => worker()));
      if (activeTask.isCancelled) return;

      // 4. 构造本地明文 M3U8 清单，交给 FFmpeg 无损重封装为带 +faststart 的标准 MP4
      final m3u8Buf = StringBuffer()
        ..writeln('#EXTM3U')
        ..writeln('#EXT-X-VERSION:3')
        ..writeln('#EXT-X-TARGETDURATION:${parsed.targetDuration}')
        ..writeln('#EXT-X-MEDIA-SEQUENCE:${parsed.mediaSequence}');
      if (initFileName != null) {
        m3u8Buf.writeln('#EXT-X-MAP:URI="$initFileName"');
      }
      for (var i = 0; i < totalSegments; i++) {
        final name = localNames[i];
        if (name == null) {
          throw StateError('第 ${i + 1} 个分片缺失');
        }
        m3u8Buf.writeln('#EXTINF:${parsed.segments[i].duration},');
        m3u8Buf.writeln(name);
      }
      m3u8Buf.writeln('#EXT-X-ENDLIST');

      final localM3u8 = File(p.join(workDir.path, 'local.m3u8'));
      await localM3u8.writeAsString(m3u8Buf.toString(), flush: true);

      if (await partFile.exists()) {
        await partFile.delete();
      }

      final executor = FFmpegExecutor();
      activeTask.onCancel = () {
        unawaited(executor.cancel());
      };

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
      } catch (e) {
        if (activeTask.isCancelled) return;
        // 若平台缺少 FFmpegKit 支持（例如部分桌面环境），降级直接按序合并明文分片
        remuxed = false;
      } finally {
        activeTask.onCancel = null;
      }

      if (activeTask.isCancelled) return;

      if (!remuxed) {
        final sink = partFile.openWrite(mode: FileMode.write);
        activeTask.sink = sink;
        try {
          if (initFileName != null) {
            sink.add(
              await File(p.join(workDir.path, initFileName)).readAsBytes(),
            );
          }
          for (var i = 0; i < totalSegments; i++) {
            if (activeTask.isCancelled) break;
            final segFile = File(p.join(workDir.path, localNames[i]!));
            sink.add(await segFile.readAsBytes());
          }
          await sink.flush();
        } finally {
          await sink.close();
          activeTask.sink = null;
        }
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

  static Future<Uint8List> _decryptAes128Cbc(
    AesCbc aesCbc,
    Uint8List cipherBytes,
    Uint8List keyBytes,
    Uint8List iv,
  ) async {
    if (cipherBytes.isEmpty) return cipherBytes;
    final box = SecretBox(cipherBytes, nonce: iv, mac: Mac.empty);
    final decrypted = await aesCbc.decrypt(
      box,
      secretKey: SecretKey(keyBytes),
    );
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
