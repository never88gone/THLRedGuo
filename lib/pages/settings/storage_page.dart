import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/media/network_image_cache.dart';
import 'package:THLRedLook/core/player/carplay_bridge_service.dart';
import 'package:THLRedLook/core/player/encrypted_playback.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/storage/app_storage.dart';
import 'package:THLRedLook/core/storage/windows_portable_storage.dart';
import 'package:THLRedLook/views/drama/cached_cover_image.dart';
import 'package:THLRedLook/views/settings/settings_group_view.dart';

String storageSize(int bytes) {
  if (bytes < 0) return '暂不可用';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class StorageScreen extends StatefulWidget {
  const StorageScreen({
    super.key,
    required this.repository,
    required this.store,
    this.title,
    this.portableStorage,
    this.directoryPicker,
  });

  final AppRepository repository;
  final LocalStore store;
  final String? title;
  final WindowsPortableStorage? portableStorage;
  final Future<String?> Function(String dialogTitle)? directoryPicker;

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  Map<String, dynamic>? _info;
  String? _error;
  bool _busy = false;

  int _cacheBytes = 0;
  bool _isLoadingCache = false;
  bool _isClearingCache = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (widget.store.canDownload) {
      try {
        final info = await widget.repository.storage();
        if (mounted) {
          setState(() {
            _info = info;
            _error = null;
          });
        }
      } catch (error) {
        if (mounted) setState(() => _error = error.toString());
      }
    }
    await _loadCacheSize();
  }

  Future<void> _loadCacheSize() async {
    if (!mounted) return;
    setState(() => _isLoadingCache = true);
    try {
      final size = await _calculateCacheSize();
      if (mounted) {
        setState(() {
          _cacheBytes = size;
          _isLoadingCache = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingCache = false);
      }
    }
  }

  Future<AppCacheStorage> _createCacheStorage() async {
    final cacheDir = await getApplicationCacheDirectory();
    Directory? tempDir;
    try {
      tempDir = await getTemporaryDirectory();
    } catch (_) {}
    final imageCache = PaintingBinding.instance.imageCache;
    return AppCacheStorage(
      cacheDir,
      temporaryDirectory: tempDir,
      protectedPaths: EncryptedPlayback.activeWorkspacePaths,
      includeVideoEnhancement: true,
      includeNativeCache: true,
      inMemoryCacheBytes: imageCache.currentSizeBytes,
      onClearInMemory: () async {
        imageCache.clear();
        imageCache.clearLiveImages();
        NetworkImageCache.instance.clearMemory();
        CoverCacheEpoch.bump();
        await widget.repository.clearCache();
        CarPlayBridgeService.instance.clearCaches();
      },
    );
  }

  Future<int> _calculateCacheSize() async =>
      (await _createCacheStorage()).size();

  Future<void> _handleClearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清理应用缓存？'),
        content: const Text(
          '将清理海报缩略图、网络请求、网页缓存、临时解密分片及目录运行缓存。数据源插件、离线下载短剧与追剧记录不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('立即清理'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isClearingCache = true);
    try {
      final storage = await _createCacheStorage();
      final freedBytes = await storage.clear();
      await _loadCacheSize();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              freedBytes > 0
                  ? '缓存清理成功，已释放 ${storageSize(freedBytes)} 空间'
                  : '缓存已清理完毕',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('清理缓存失败: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isClearingCache = false);
    }
  }

  WindowsPortableStorage get _portable =>
      widget.portableStorage ?? WindowsPortableStorage.instance;

  bool get _showPortableControls =>
      widget.portableStorage != null ||
      WindowsPortableStorage.instance.isActivated;

  Future<String?> _pickDirectory(String dialogTitle) {
    final customPicker = widget.directoryPicker;
    if (customPicker != null) return customPicker(dialogTitle);
    return FilePicker.getDirectoryPath(dialogTitle: dialogTitle);
  }

  Future<void> _switchDataCacheDirectory({String? targetDirectory}) async {
    final chosen =
        targetDirectory ?? await _pickDirectory('选择数据与缓存目录（支持当前程序目录 / U 盘）');
    if (chosen == null || !mounted) return;
    final resolvedTarget = _portable.resolvePath(chosen);
    final currentRoot = _portable.rootDirectory;
    if (p.equals(p.normalize(resolvedTarget), p.normalize(currentRoot))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前数据与缓存已在该目录，无需迁移'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final portableHint =
        WindowsPortableStorage.isSameOrWithinBase(
          resolvedTarget,
          baseDirectory: _portable.executableDirectory,
        )
        ? '\n便携路径：${_portable.encodePath(resolvedTarget)}（可随 U 盘移动）'
        : '\n自定义路径（更换电脑盘符后可能需要重新定位）';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('迁移数据与缓存目录？'),
        content: Text(
          '将设置、账号凭证、片源与运行缓存迁移到：\n$resolvedTarget$portableHint\n\n迁移期间会先暂停进行中的下载任务，迁移完成后自动清理旧目录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认迁移'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.switchDataDirectory(resolvedTarget);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('数据与缓存目录迁移完成'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move({String? targetDirectory}) async {
    String? parent = targetDirectory;
    if (parent == null) {
      if (Platform.isAndroid || Platform.isIOS) {
        final support = await getApplicationCacheDirectory();
        final defaultDownloads = p.join(support.path, 'pure_core', 'downloads');
        final directories = <String, String>{defaultDownloads: '应用内部存储'};
        if (Platform.isAndroid) {
          final external = await getExternalStorageDirectories() ?? [];
          for (var i = 0; i < external.length; i++) {
            directories[p.join(external[i].path, 'THLRedLookDownloads')] =
                i == 0 ? '设备共享存储（应用目录）' : 'SD 卡 ${i + 1}（应用目录）';
          }
        } else {
          final documents = await getApplicationDocumentsDirectory();
          directories[p.join(documents.path, 'THLRedLookDownloads')] =
              '文件 App 可见目录';
        }
        if (!mounted) return;
        parent = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('选择下载位置'),
            children: [
              for (final entry in directories.entries)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, entry.key),
                  child: Text(entry.value),
                ),
            ],
          ),
        );
      } else {
        parent = await _pickDirectory('选择下载保存位置');
      }
    }
    if (parent == null || !mounted) return;
    final currentDir = _info?['directory'] as String? ?? '';
    if (currentDir.isNotEmpty &&
        p.equals(p.normalize(parent), p.normalize(currentDir))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前下载目录已在该位置，无需迁移'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('迁移已下载内容？'),
        content: Text(
          '将视频及短剧内容迁移到：\n$parent\n\n下载会先暂停，复制成功后清理旧目录。请保证目标有足够空间，并在完成后继续下载。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('迁移'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.moveDownloads(parent);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('下载目录与离线内容迁移完成'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatDisplayDirectory(String raw) {
    if (raw.isEmpty) return '未设置';
    if (Platform.isIOS || raw.contains('/Containers/Data/Application/')) {
      if (raw.contains('/Documents/')) {
        return '应用沙盒：Documents/${raw.split('/Documents/').last}';
      }
      if (raw.contains('/Library/Caches/')) {
        return '应用沙盒：Library/Caches/${raw.split('/Library/Caches/').last}';
      }
      if (raw.contains('/Library/')) {
        return '应用沙盒：Library/${raw.split('/Library/').last}';
      }
      final segments = raw.split('/').where((s) => s.isNotEmpty).toList();
      return '应用专属沙盒：${segments.isNotEmpty ? segments.last : "downloads"}';
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: !_busy && !_isClearingCache,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.title ??
                (widget.store.canDownload ? '存储空间与下载目录' : '缓存查看与清理'),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新用量',
              onPressed: (_busy || _isClearingCache) ? null : _refresh,
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                if (_busy) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Center(child: Text('正在执行迁移，请保持应用运行…')),
                  const SizedBox(height: 16),
                ],
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ],

                // 1. 存储空间概览
                if (widget.store.canDownload)
                  SettingsGroupCard(
                    title: '存储空间占用',
                    icon: Icons.pie_chart_outline_rounded,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_info != null) ...[
                              Text(
                                '离线短剧已占用 ${storageSize(((_info!['bytes'] ?? _info!['usedBytes']) as num?)?.toInt() ?? 0)}',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '设备剩余空间：${storageSize(((_info!['free'] ?? _info!['freeBytes']) as num?)?.toInt() ?? -1)} · 已下载 ${_info!['files'] ?? 0} 个短剧分集',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '在下载页删除不需要的分集，可直接释放设备存储空间。',
                                style: theme.textTheme.bodySmall,
                              ),
                            ] else ...[
                              const SizedBox(
                                height: 24,
                                child: Center(child: Text('正在获取存储信息…')),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),

                // 2. 缓存管理
                SettingsGroupCard(
                  title: '应用缓存管理',
                  icon: Icons.cleaning_services_rounded,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.cached_rounded),
                      title: const Text('临时与图片缓存'),
                      subtitle: Text(
                        _isLoadingCache
                            ? '正在计算中…'
                            : '已占用空间：${storageSize(_cacheBytes)}',
                      ),
                      trailing: FilledButton.tonal(
                        key: const ValueKey('storage-clear-cache-button'),
                        onPressed: (_busy || _isClearingCache)
                            ? null
                            : _handleClearCache,
                        child: _isClearingCache
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('清理缓存'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Text(
                        '包含海报缩略图、网页与网络请求缓存、临时解密分片及运行缓存。海报缩略图超出 400 张或 128 MB 会自动淘汰旧图；在线播放优先按需流式解密，一般不残留大体积视频，清理后不影响追剧记录及已下载短剧。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),

                // 3. 绿色便携与数据缓存目录
                if (_showPortableControls)
                  SettingsGroupCard(
                    title: '绿色便携与数据缓存目录',
                    icon: Icons.usb_rounded,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '程序当前目录',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              _portable.executableDirectory,
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '数据与缓存目录（设置、账号、片源与缓存）',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              _portable.rootDirectory,
                              key: const ValueKey('storage-data-root-path'),
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _portable.isUsingExecutableDirectoryTree
                                  ? '纯绿色便携模式 · 相对路径：${_portable.configuredRelativeOrAbsolutePath}（可直接拷入 U 盘跨电脑使用）'
                                  : '自定义目录 · 当前不随程序目录移动，可一键切回当前程序目录',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.textTheme.bodySmall?.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.store.profile.admin &&
                          widget.repository.supportsDownloads) ...[
                        ListTile(
                          key: const ValueKey(
                            'storage-set-current-data-dir-button',
                          ),
                          leading: const Icon(
                            Icons.drive_folder_upload_outlined,
                          ),
                          title: const Text('设为当前程序目录（U 盘/绿色便携）'),
                          subtitle: Text(
                            '保存到 ${_portable.defaultRootDirectory}（相对路径 ./THLData）',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy
                              ? null
                              : () => _switchDataCacheDirectory(
                                  targetDirectory:
                                      _portable.defaultRootDirectory,
                                ),
                        ),
                        ListTile(
                          key: const ValueKey('storage-pick-data-dir-button'),
                          leading: const Icon(Icons.folder_open_rounded),
                          title: const Text('自定义数据与缓存目录'),
                          subtitle: const Text('选择当前目录或其任意位置保存配置与缓存'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy
                              ? null
                              : () => _switchDataCacheDirectory(),
                        ),
                      ],
                    ],
                  ),

                // 4. 当前下载保存目录
                if (widget.store.canDownload && _info != null)
                  SettingsGroupCard(
                    title: '下载保存目录',
                    icon: Icons.folder_outlined,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '当前保存路径',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              _formatDisplayDirectory(
                                _info!['directory'] as String? ?? '',
                              ),
                              style: theme.textTheme.bodyMedium,
                            ),
                            if (_showPortableControls &&
                                (_info!['directory'] as String? ?? '')
                                    .isNotEmpty &&
                                WindowsPortableStorage.isSameOrWithinBase(
                                  _info!['directory'] as String,
                                  baseDirectory: _portable.executableDirectory,
                                )) ...[
                              const SizedBox(height: 4),
                              Text(
                                'U 盘便携相对路径：${_portable.encodePath(_info!['directory'] as String)}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.copy_rounded),
                        title: const Text('复制保存路径'),
                        subtitle: const Text('点击复制下载目录路径到剪贴板'),
                        onTap: () {
                          final dir = _info!['directory'] as String? ?? '';
                          Clipboard.setData(ClipboardData(text: dir));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                Platform.isIOS
                                    ? '已复制 iOS 应用沙盒路径（系统安全隔离机制仅允许当前 App 读写）'
                                    : '已复制下载路径',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                      if (widget.store.profile.admin &&
                          widget.repository.supportsDownloads) ...[
                        if (_showPortableControls)
                          ListTile(
                            key: const ValueKey(
                              'storage-set-current-download-dir-button',
                            ),
                            leading: const Icon(
                              Icons.download_for_offline_outlined,
                            ),
                            title: const Text('下载到当前程序目录（便携模式）'),
                            subtitle: Text(
                              '保存到 ${p.join(_portable.executableDirectory, 'THLRedLookDownloads')}（相对路径 ./THLRedLookDownloads）',
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: _busy
                                ? null
                                : () => _move(
                                    targetDirectory: p.join(
                                      _portable.executableDirectory,
                                      'THLRedLookDownloads',
                                    ),
                                  ),
                          ),
                        ListTile(
                          leading: const Icon(Icons.drive_file_move_outlined),
                          title: const Text('更改并迁移目录'),
                          subtitle: const Text('将现有下载短剧完整迁移到新的存储位置'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : _move,
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
