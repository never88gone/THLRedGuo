import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/build/app_build.dart';
import 'package:THLRedLook/core/store/local_store.dart';

class SettingsBackupHelper {
  const SettingsBackupHelper();

  static Map<String, int> summarizeBackup(Map<String, dynamic> data) {
    final profiles = data['profiles'] as List? ?? const [];
    final libraries = data['libraries'] as Map? ?? const {};
    var historyCount = 0;
    var favoritesCount = 0;
    var candidateCount = 0;
    for (final profile in profiles) {
      if (profile is! Map) continue;
      final id = profile['id'];
      final library = libraries[id];
      if (library is! Map) continue;
      historyCount += (library['history'] as List? ?? const []).length;
      favoritesCount += (library['favorites'] as List? ?? const []).length;
      candidateCount += (library['seriesCandidates'] as List? ?? const []).length;
    }
    return {
      'profiles': profiles.length,
      'history': historyCount,
      'favorites': favoritesCount,
      'candidates': candidateCount,
    };
  }

  static Future<Uri?> exportBackup(LocalStore store) async {
    final content = await store.exportBackup();
    final fileName =
        '$appSlug-backup-${DateTime.now().toIso8601String().substring(0, 10)}.json';
    return FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(content)),
      mimeType: 'application/json',
    );
  }

  static Future<bool> restoreBackup(
    BuildContext context,
    LocalStore store,
  ) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (file == null || !context.mounted) return false;
    final size = await file.length();
    if (size == null || size > 8 * 1024 * 1024) {
      throw const FormatException('备份文件过大或无法读取');
    }
    final content = utf8.decode(await file.readAsBytes());
    final data = store.validateBackup(content);
    if (!context.mounted) return false;

    final summary = summarizeBackup(data);
    final isHarmony = data['sourcePlatform'] == 'harmonyos';
    final detailLines = <String>[
      if (isHarmony) '检测到鸿蒙版备份，将自动转换并恢复至当前管理员档案。',
      '包含 ${summary['profiles']} 个用户配置、本地观看历史 ${summary['history']} 条、本地追剧 ${summary['favorites']} 部。',
      if ((summary['candidates'] ?? 0) > 0)
        '另含系列元数据缓存 ${summary['candidates']} 条（仅用于多季识别，不会作为追剧导入）。',
      '说明：备份仅含本地记录，不包含红果账号登录后的云端历史与追剧；导入将替换当前本机列表。',
    ];

    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复配置备份？'),
        content: Text(detailLines.join('\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('立即恢复'),
          ),
        ],
      ),
    );
    if (accepted == true && context.mounted) {
      await store.importBackup(content);
      if (!context.mounted) return false;
      Navigator.of(context).popUntil((route) => route.isFirst);
      return true;
    }
    return false;
  }
}
