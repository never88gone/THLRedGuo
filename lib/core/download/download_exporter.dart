import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/media/media_pipeline.dart';
import 'package:THLRedLook/models/download/download_job.dart';

enum DownloadExportDestination { filesystem, iosFiles, gallery }

class DownloadExportCancelledException implements Exception {
  const DownloadExportCancelledException([this.message = '已取消视频导出']);
  final String message;

  @override
  String toString() => message;
}

/// 导出进度通知载荷
class DownloadExportProgress {
  const DownloadExportProgress({
    required this.total,
    required this.current,
    required this.job,
    required this.status,
    this.fraction = 0.0,
    this.targetPath = '',
    this.completed = false,
  });

  final int total;
  final int current;
  final DownloadJob job;
  final String status;
  final double fraction;
  final String targetPath;
  final bool completed;
}

/// 导出结果汇总
class DownloadExportResult {
  const DownloadExportResult({
    required this.successCount,
    required this.failureCount,
    required this.outputDirectory,
    this.cancelled = false,
    this.errorMessage,
  });

  final int successCount;
  final int failureCount;
  final String outputDirectory;
  final bool cancelled;
  final String? errorMessage;
}

/// 负责将已下载的（含加密流的）分集视频解密、去DRM并无损封装导出到用户指定公共目录或系统相册
class DownloadExporter {
  DownloadExporter({
    required this.repository,
    MediaExecutor? executor,
    this.gallerySaver,
    this.galleryAccessChecker,
    this.iosFilesExporter,
    this.safDirectoryProber,
    this.safFileWriter,
    this.workingDirectory,
  }) : _executor = executor ?? FFmpegExecutor();

  final AppRepository repository;
  final MediaExecutor _executor;
  final Future<void> Function(String filePath, {String? album})? gallerySaver;
  final Future<bool> Function()? galleryAccessChecker;
  final Future<bool> Function(List<String> filePaths)? iosFilesExporter;
  final Future<void> Function(String treeUri)? safDirectoryProber;
  final Future<String> Function({
    required String treeUri,
    required String subDir,
    required String fileName,
    required String sourcePath,
  })?
  safFileWriter;
  final String? workingDirectory;
  bool _cancelled = false;

  static const MethodChannel _deviceChannel = MethodChannel('duanju/device');
  static const String _prefLastExportDir = 'last_video_export_directory';

  static bool isSafUri(String path) => path.trim().startsWith('content://');

  void cancel() {
    _cancelled = true;
    _executor.cancel();
  }

  /// 获取上次记忆的导出目录
  static Future<String?> getLastExportDirectory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dir = prefs.getString(_prefLastExportDir);
      if (dir != null && dir.isNotEmpty) {
        if (isSafUri(dir) || await Directory(dir).exists()) {
          return dir;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 记忆本次导出的目标目录
  static Future<void> saveLastExportDirectory(String path) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefLastExportDir, path);
    } catch (_) {}
  }

  /// 获取移动端/桌面端默认可访问的导出共享目录
  static Future<String> defaultShareableDirectory() async {
    Directory base;
    if (Platform.isAndroid) {
      base =
          (await getExternalStorageDirectory()) ??
          await getApplicationDocumentsDirectory();
    } else if (Platform.isIOS || Platform.isMacOS) {
      base = await getApplicationDocumentsDirectory();
    } else {
      base =
          (await getDownloadsDirectory()) ??
          await getApplicationDocumentsDirectory();
    }
    final dir = Directory(p.join(base.path, 'THLRedLookExports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// 唤起系统原生目录选择器
  static Future<String?> pickExportDirectory({
    String? initialDirectory,
    Future<String?> Function()? androidSafPicker,
    Future<String?> Function(String? initial)? systemDirectoryPicker,
  }) async {
    if (Platform.isAndroid && systemDirectoryPicker == null) {
      try {
        final safSelected = androidSafPicker != null
            ? await androidSafPicker()
            : await _deviceChannel.invokeMethod<String>(
                'pickSafExportDirectory',
              );
        if (safSelected != null && safSelected.isNotEmpty) {
          await saveLastExportDirectory(safSelected);
        }
        return safSelected;
      } on MissingPluginException {
        // Fallback to FilePicker when native channel is absent (e.g. unit tests).
      } on PlatformException catch (e) {
        if (e.code != 'picker_unavailable') {
          rethrow;
        }
      }
    }

    var initial = initialDirectory ?? await getLastExportDirectory();
    if (initial != null &&
        (isSafUri(initial) || !await Directory(initial).exists())) {
      initial = null;
    }
    final selected = systemDirectoryPicker != null
        ? await systemDirectoryPicker(initial)
        : await FilePicker.getDirectoryPath(
            dialogTitle: '选择本机导出文件夹',
            initialDirectory: initial,
          );
    if (selected != null && selected.isNotEmpty) {
      await saveLastExportDirectory(selected);
    }
    return selected;
  }

  /// 将本地播放返回的 file:// URI 或文件路径统一转换为原生文件系统路径
  static String resolveLocalSourcePath(String url) {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme == 'file') {
      return uri.toFilePath();
    }
    return trimmed;
  }

  /// 校验目标导出目录真实可创建与写入
  static Future<void> ensureDirectoryWritable(
    String targetDirectory, {
    Future<void> Function(String treeUri)? safProber,
  }) async {
    final trimmed = targetDirectory.trim();
    if (trimmed.isEmpty) {
      throw AppFailure('导出目录不能为空');
    }
    if (isSafUri(trimmed)) {
      try {
        if (safProber != null) {
          await safProber(trimmed);
        } else {
          await _deviceChannel.invokeMethod<bool>('probeSafDirectory', {
            'treeUri': trimmed,
          });
        }
      } catch (e) {
        throw AppFailure('所选本机目录无写入权限，请重新选择其他文件夹：$e');
      }
      return;
    }
    final dir = Directory(trimmed);
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = File(
        p.join(
          dir.path,
          '.thl_export_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probe.writeAsString('ok', flush: true);
      if (await probe.exists()) {
        await probe.delete();
      }
    } catch (e) {
      final hint = Platform.isIOS
          ? '建议改用“导出到手机‘文件’”或“导出到手机相册”'
          : Platform.isAndroid
          ? '请重新选择可写入文件夹或改用“保存到手机相册”'
          : '请选择本机具有读写权限的文件夹（如“下载”或“桌面”目录）';
      throw AppFailure('目标目录无写入权限（$hint）：$e');
    }
  }

  /// 清洗操作系统非法文件名字符
  static String safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_').trim();
    if (cleaned.isEmpty || cleaned.replaceAll('_', '').isEmpty) {
      return '未命名短剧';
    }
    return cleaned;
  }

  Future<void> _exportSingleEpisodeToFile({
    required DownloadJob job,
    required File outputFile,
    required Directory destinationDir,
  }) async {
    final epNum = job.episode.number;
    final plan = await repository.localPlayback(job.drama, job.episode);
    if (_cancelled) throw AppFailure('已取消视频导出');
    if (plan == null || !plan.local || plan.url.trim().isEmpty) {
      throw AppFailure('未找到第 $epNum 集的本地视频文件');
    }

    final sourcePath = resolveLocalSourcePath(plan.url);
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists() || await sourceFile.length() == 0) {
      throw AppFailure('第 $epNum 集本地源文件缺失或为空');
    }

    if (!await destinationDir.exists()) {
      await destinationDir.create(recursive: true);
    }

    final tempFileName =
        '.${p.basenameWithoutExtension(outputFile.path)}.part.mp4';
    final tempOutputFile = File(p.join(destinationDir.path, tempFileName));

    try {
      if (await tempOutputFile.exists()) {
        await tempOutputFile.delete();
      }

      if (plan.decryptionKey.isNotEmpty) {
        final inputArgs = <String>[
          '-decryption_key',
          plan.decryptionKey,
          if (p.extension(sourcePath).toLowerCase() == '.m3u8') ...[
            '-allowed_extensions',
            'ALL',
            '-extension_picky',
            '0',
          ],
          '-i',
          sourceFile.path,
        ];
        // 使用 FFmpeg 进行无损流解密复制 (Remux)，保留 .mp4 后缀并显式声明 MP4 容器
        await _executor.run([
          ...inputArgs,
          '-map',
          '0:v:0',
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
          tempOutputFile.path,
        ]);
      } else {
        await sourceFile.copy(tempOutputFile.path);
      }

      if (_cancelled) {
        if (await tempOutputFile.exists()) await tempOutputFile.delete();
        throw AppFailure('已取消视频导出');
      }

      if (await tempOutputFile.exists() && await tempOutputFile.length() > 0) {
        if (await outputFile.exists()) {
          await outputFile.delete();
        }
        await tempOutputFile.rename(outputFile.path);
      } else {
        throw AppFailure('导出生成的目标文件无效');
      }
    } catch (e) {
      if (await tempOutputFile.exists()) {
        try {
          await tempOutputFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  ({String dramaTitle, String epLabel}) _episodeNaming(
    DownloadJob job,
    int total,
  ) {
    final dramaTitle = safeFileName(
      job.drama.title.isNotEmpty ? job.drama.title : '短剧',
    );
    final epNum = job.episode.number;
    final padCount = total >= 100 || (job.drama.episodes >= 100) ? 3 : 2;
    return (
      dramaTitle: dramaTitle,
      epLabel: '第${epNum.toString().padLeft(padCount, '0')}集',
    );
  }

  /// 执行解密并导出视频文件列表到指定目录（支持常规文件系统与 Android SAF 目录 URI）
  Stream<DownloadExportProgress> exportJobs({
    required List<DownloadJob> jobs,
    required String targetDirectory,
  }) async* {
    _cancelled = false;
    final validJobs = jobs.where((job) => job.completed).toList();
    if (validJobs.isEmpty) return;

    await ensureDirectoryWritable(
      targetDirectory,
      safProber: safDirectoryProber,
    );

    final isSingleDrama = validJobs.map((j) => j.drama.id).toSet().length == 1;
    final total = validJobs.length;
    final safMode = isSafUri(targetDirectory);

    Directory? tempSafWorkDir;
    if (safMode) {
      final workBase = workingDirectory ?? (await getTemporaryDirectory()).path;
      tempSafWorkDir = await Directory(
        p.join(
          workBase,
          'thl_saf_export_${DateTime.now().microsecondsSinceEpoch}',
        ),
      ).create(recursive: true);
    }

    try {
      final targetDir = safMode ? null : Directory(targetDirectory);
      for (var i = 0; i < total; i++) {
        if (_cancelled) {
          throw AppFailure('已取消视频导出');
        }

        final job = validJobs[i];
        final epNum = job.episode.number;
        final naming = _episodeNaming(job, total);
        final dramaTitle = naming.dramaTitle;
        final epLabel = naming.epLabel;

        final useSubDir = isSingleDrama && total > 1;
        final subDirName = useSubDir ? dramaTitle : '';
        final fileName = useSubDir
            ? '$epLabel.mp4'
            : '$dramaTitle - $epLabel.mp4';

        if (safMode) {
          final tempFile = File(p.join(tempSafWorkDir!.path, fileName));
          final targetDisplayPath = useSubDir
              ? '$subDirName/$fileName'
              : fileName;
          yield DownloadExportProgress(
            total: total,
            current: i + 1,
            job: job,
            status: '正在解密并导出 $dramaTitle $epLabel...',
            fraction: i / total,
            targetPath: targetDisplayPath,
          );
          try {
            await _exportSingleEpisodeToFile(
              job: job,
              outputFile: tempFile,
              destinationDir: tempSafWorkDir,
            );
            if (_cancelled) throw AppFailure('已取消视频导出');
            final writtenUri = safFileWriter != null
                ? await safFileWriter!(
                    treeUri: targetDirectory,
                    subDir: subDirName,
                    fileName: fileName,
                    sourcePath: tempFile.path,
                  )
                : (await _deviceChannel
                          .invokeMethod<String>('writeFileToSafDirectory', {
                            'treeUri': targetDirectory,
                            'subDir': subDirName,
                            'fileName': fileName,
                            'sourcePath': tempFile.path,
                            'mimeType': 'video/mp4',
                          })) ??
                      targetDisplayPath;
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
            yield DownloadExportProgress(
              total: total,
              current: i + 1,
              job: job,
              status: '已导出 $dramaTitle $epLabel',
              fraction: (i + 1) / total,
              targetPath: writtenUri,
              completed: true,
            );
          } catch (e) {
            if (await tempFile.exists()) {
              try {
                await tempFile.delete();
              } catch (_) {}
            }
            if (_cancelled) rethrow;
            throw AppFailure('导出第 $epNum 集失败: $e');
          }
          continue;
        }

        // 目录规划：单剧多集导出时置于独立剧名文件夹下；单集导出直出
        final destinationDir = useSubDir
            ? Directory(p.join(targetDirectory, dramaTitle))
            : targetDir!;
        final outputFile = File(p.join(destinationDir.path, fileName));

        yield DownloadExportProgress(
          total: total,
          current: i + 1,
          job: job,
          status: '正在解密并导出 $dramaTitle $epLabel...',
          fraction: i / total,
          targetPath: outputFile.path,
        );

        try {
          await _exportSingleEpisodeToFile(
            job: job,
            outputFile: outputFile,
            destinationDir: destinationDir,
          );

          yield DownloadExportProgress(
            total: total,
            current: i + 1,
            job: job,
            status: '已导出 $dramaTitle $epLabel',
            fraction: (i + 1) / total,
            targetPath: outputFile.path,
            completed: true,
          );
        } catch (e) {
          if (_cancelled) rethrow;
          throw AppFailure('导出第 $epNum 集失败: $e');
        }
      }
    } finally {
      if (tempSafWorkDir != null && await tempSafWorkDir.exists()) {
        try {
          await tempSafWorkDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// 解密全部选中视频并通过 iOS 系统“文件”选择器保存到用户指定位置
  Stream<DownloadExportProgress> exportToIosFilesApp({
    required List<DownloadJob> jobs,
    String? workingDirectory,
  }) async* {
    _cancelled = false;
    final validJobs = jobs.where((job) => job.completed).toList();
    if (validJobs.isEmpty) return;

    final workBase = workingDirectory ?? (await getTemporaryDirectory()).path;
    final tempWorkDir = await Directory(
      p.join(
        workBase,
        'thl_ios_files_export_${DateTime.now().microsecondsSinceEpoch}',
      ),
    ).create(recursive: true);

    final total = validJobs.length;
    final totalSteps = total + 1;
    final preparedPaths = <String>[];
    final usedNames = <String, int>{};

    try {
      for (var i = 0; i < total; i++) {
        if (_cancelled) {
          throw AppFailure('已取消视频导出');
        }

        final job = validJobs[i];
        final epNum = job.episode.number;
        final naming = _episodeNaming(job, total);
        final dramaTitle = naming.dramaTitle;
        final epLabel = naming.epLabel;
        final baseFileName = '$dramaTitle - $epLabel';
        final count = (usedNames[baseFileName] ?? 0) + 1;
        usedNames[baseFileName] = count;
        final fileName = count == 1
            ? '$baseFileName.mp4'
            : '$baseFileName ($count).mp4';
        final tempMp4 = File(p.join(tempWorkDir.path, fileName));

        yield DownloadExportProgress(
          total: total,
          current: i + 1,
          job: job,
          status: '正在解密准备 $dramaTitle $epLabel...',
          fraction: i / totalSteps,
          targetPath: '手机“文件”',
        );

        try {
          await _exportSingleEpisodeToFile(
            job: job,
            outputFile: tempMp4,
            destinationDir: tempWorkDir,
          );
          if (_cancelled) throw AppFailure('已取消视频导出');
          preparedPaths.add(tempMp4.path);

          yield DownloadExportProgress(
            total: total,
            current: i + 1,
            job: job,
            status: '已就绪 $dramaTitle $epLabel，等待保存...',
            fraction: (i + 1) / totalSteps,
            targetPath: '手机“文件”',
            completed: false,
          );
        } catch (e) {
          if (_cancelled) rethrow;
          throw AppFailure('准备第 $epNum 集导出文件失败: $e');
        }
      }

      if (_cancelled) throw AppFailure('已取消视频导出');

      yield DownloadExportProgress(
        total: total,
        current: total,
        job: validJobs.last,
        status: '请在“文件”中选择保存位置...',
        fraction: total / totalSteps,
        targetPath: '手机“文件”',
      );

      final bool saved;
      if (iosFilesExporter != null) {
        saved = await iosFilesExporter!(
          List<String>.unmodifiable(preparedPaths),
        );
      } else {
        final raw = await _deviceChannel.invokeMapMethod<String, dynamic>(
          'exportVideoFilesToFilesApp',
          {'paths': preparedPaths},
        );
        saved = raw?['saved'] == true;
      }

      if (!saved) {
        throw const DownloadExportCancelledException('已取消保存至手机“文件”');
      }

      yield DownloadExportProgress(
        total: total,
        current: total,
        job: validJobs.last,
        status: '已全部保存至手机“文件”',
        fraction: 1.0,
        targetPath: '手机“文件”',
        completed: true,
      );
    } finally {
      if (await tempWorkDir.exists()) {
        try {
          await tempWorkDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// 解密视频并写入手机系统相册（适用于 Android 10+ / iOS 等相册直接查看与分享）
  Stream<DownloadExportProgress> exportToGallery({
    required List<DownloadJob> jobs,
    String album = '糖葫芦Haw',
    String? workingDirectory,
  }) async* {
    _cancelled = false;
    final validJobs = jobs.where((job) => job.completed).toList();
    if (validJobs.isEmpty) return;

    final hasAccess = galleryAccessChecker != null
        ? await galleryAccessChecker!()
        : (await Gal.hasAccess(toAlbum: true) ||
              await Gal.requestAccess(toAlbum: true));
    if (!hasAccess) {
      throw AppFailure('未获得相册写入权限，请在系统设置中授权相册权限或改用文件夹导出');
    }

    final workBase = workingDirectory ?? (await getTemporaryDirectory()).path;
    final tempWorkDir = await Directory(
      p.join(
        workBase,
        'thl_gallery_export_${DateTime.now().microsecondsSinceEpoch}',
      ),
    ).create(recursive: true);

    final total = validJobs.length;
    try {
      for (var i = 0; i < total; i++) {
        if (_cancelled) {
          throw AppFailure('已取消视频导出');
        }

        final job = validJobs[i];
        final dramaTitle = safeFileName(
          job.drama.title.isNotEmpty ? job.drama.title : '短剧',
        );
        final epNum = job.episode.number;
        final padCount = total >= 100 || (job.drama.episodes >= 100) ? 3 : 2;
        final epLabel = '第${epNum.toString().padLeft(padCount, '0')}集';
        final tempMp4 = File(
          p.join(tempWorkDir.path, '$dramaTitle - $epLabel.mp4'),
        );

        yield DownloadExportProgress(
          total: total,
          current: i + 1,
          job: job,
          status: '正在准备并保存 $dramaTitle $epLabel 到相册...',
          fraction: i / total,
          targetPath: album,
        );

        try {
          await _exportSingleEpisodeToFile(
            job: job,
            outputFile: tempMp4,
            destinationDir: tempWorkDir,
          );
          if (_cancelled) throw AppFailure('已取消视频导出');

          if (gallerySaver != null) {
            await gallerySaver!(tempMp4.path, album: album);
          } else {
            await Gal.putVideo(tempMp4.path, album: album);
          }

          if (await tempMp4.exists()) {
            await tempMp4.delete();
          }

          yield DownloadExportProgress(
            total: total,
            current: i + 1,
            job: job,
            status: '已保存 $dramaTitle $epLabel 到系统相册',
            fraction: (i + 1) / total,
            targetPath: album,
            completed: true,
          );
        } catch (e) {
          if (await tempMp4.exists()) {
            try {
              await tempMp4.delete();
            } catch (_) {}
          }
          if (_cancelled) rethrow;
          throw AppFailure('保存第 $epNum 集到相册失败: $e');
        }
      }
    } finally {
      if (await tempWorkDir.exists()) {
        try {
          await tempWorkDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }
}
