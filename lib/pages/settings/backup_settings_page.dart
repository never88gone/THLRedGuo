import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_sync_service.dart';
import 'package:THLRedLook/core/sync/webdav_sync_service.dart';
import 'package:THLRedLook/pages/settings/icloud_sync_page.dart';
import 'package:THLRedLook/pages/settings/resource_settings_page.dart';
import 'package:THLRedLook/pages/settings/webdav_sync_page.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/settings/settings_backup_helper.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/settings/settings_tile.dart';

class BackupSettingsPage extends StatefulWidget {
  const BackupSettingsPage({
    super.key,
    required this.store,
    required this.repository,
  });

  final LocalStore store;
  final AppRepository repository;

  @override
  State<BackupSettingsPage> createState() => _BackupSettingsPageState();
}

class _BackupSettingsPageState extends State<BackupSettingsPage> {
  bool _busy = false;
  String? _message;

  Future<void> _backup(bool restore) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!restore) {
        final historyCount = widget.store.history.length;
        final favoriteCount = widget.store.favorites.length;
        final saved = await SettingsBackupHelper.exportBackup(widget.store);
        if (saved != null && mounted) {
          setState(
            () => _message =
                '配置备份已导出：本地历史 $historyCount 条、本地追剧 $favoriteCount 部（不含红果账号云端记录）',
          );
        }
      } else {
        final success =
            await SettingsBackupHelper.restoreBackup(context, widget.store);
        if (success && mounted) {
          setState(() => _message = '配置备份恢复成功');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _message = '操作失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isTv = AppLayout.isTelevision(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('备份与恢复'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            elevation: 0,
            color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: AppColors.accentSubtle12,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.settings_backup_restore_rounded,
                      color: AppColors.hongguoRed,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '本地数据安全备份',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '当前本地历史 ${widget.store.history.length} 条 · 本地追剧 ${widget.store.favorites.length} 部。\n完整备份与 WebDAV 仅含本地记录，不含红果账号云端历史与追剧；系列候选缓存仅用于多季识别，不会作为追剧导入。支持与鸿蒙版备份互通。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.textTheme.bodySmall?.color
                                ?.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          Text(
            '云端同步',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.hongguoRed,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  if (ICloudSyncService.instance.isSupported) ...[
                    SettingsTile(
                      key: const ValueKey('backup-icloud-sync-entry'),
                      leading: const Icon(
                        Icons.cloud_sync_rounded,
                        color: AppColors.hongguoRed,
                      ),
                      title: const Text('iCloud 云端多端同步'),
                      subtitle: Text(
                        ICloudSyncService.instance
                                .isSyncEnabled(widget.store.preferences)
                            ? '已开启 · 自动在 iOS、macOS 与 Apple TV 间同步'
                            : '已停用 · 轻触进入设置开启云端同步',
                      ),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ICloudSyncPage(store: widget.store),
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                    const Divider(height: 1, indent: 56),
                  ],
                  SettingsTile(
                    key: const ValueKey('backup-webdav-sync-entry'),
                    leading: const Icon(
                      Icons.dns_rounded,
                      color: AppColors.hongguoRed,
                    ),
                    title: const Text('WebDAV 云端多端同步'),
                    subtitle: Text(
                      SyncCoordinator.instance.activeConflict != null
                          ? '检测到双端同步冲突，轻触查看并处理'
                          : (WebDavSyncService.instance
                                    .isSyncEnabled(widget.store.preferences)
                                ? '已开启 · 支持 Android / Windows / Apple 全平台互通'
                                : '已停用 · 轻触配置个人 WebDAV 网盘同步'),
                    ),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => WebDavSyncPage(store: widget.store),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          Text(
            '备份操作',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.hongguoRed,
            ),
          ),
          const SizedBox(height: 8),

          Card(
            elevation: 0,
            color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsTile(
                    autofocus: isTv,
                    leading: const Icon(Icons.backup_outlined),
                    title: const Text('导出完整配置备份'),
                    subtitle: const Text('导出当前设备本地历史、追剧与设置（不含红果账号云端记录）'),
                    onTap: _busy ? null : () => _backup(false),
                  ),
                  const Divider(height: 1, indent: 56),
                  SettingsTile(
                    leading: const Icon(Icons.restore_rounded),
                    title: const Text('从备份文件恢复配置'),
                    subtitle: const Text('支持本端及鸿蒙版导出的 JSON 备份文件'),
                    onTap: _busy ? null : () => _backup(true),
                  ),
                ],
              ),
            ),
          ),

          if (widget.store.profile.admin) ...[
            const SizedBox(height: 20),
            Text(
              '网络调度与资源高级设置',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.hongguoRed,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SettingsTile(
                  leading: const Icon(Icons.settings_ethernet_rounded),
                  title: const Text('网络请求与资源调度'),
                  subtitle: const Text('代理服务器、请求频次间隔与下载并发数配置'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ResourceSettingsScreen(
                        repository: widget.repository,
                        store: widget.store,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],

          if (_busy)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),

          if (_message != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.accentSubtle12,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.hongguoRed,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _message!,
                        style: const TextStyle(
                          color: AppColors.hongguoRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
