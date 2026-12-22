import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_sync_service.dart';
import 'package:THLRedLook/core/sync/webdav_sync_service.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/privacy/privacy_settings_page.dart';
import 'package:THLRedLook/pages/settings/backup_settings_page.dart';
import 'package:THLRedLook/pages/settings/display_mode_page.dart';
import 'package:THLRedLook/pages/settings/icloud_sync_page.dart';
import 'package:THLRedLook/pages/settings/js_sources_page.dart';
import 'package:THLRedLook/pages/settings/playback_settings_page.dart';
import 'package:THLRedLook/pages/settings/player_fill_settings_page.dart';
import 'package:THLRedLook/pages/settings/resource_settings_page.dart';
import 'package:THLRedLook/pages/settings/source_diagnostics_page.dart';
import 'package:THLRedLook/pages/settings/storage_page.dart';
import 'package:THLRedLook/pages/settings/theme_settings_page.dart';
import 'package:THLRedLook/pages/settings/webdav_sync_page.dart';
import 'package:THLRedLook/pages/sources/sources_page.dart';
import 'package:THLRedLook/utils/privacy/privacy_lock_controller.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/settings/settings_about_group_card.dart';
import 'package:THLRedLook/views/settings/settings_group_view.dart';
import 'package:THLRedLook/views/settings/settings_switch_tile.dart';
import 'package:THLRedLook/views/settings/settings_tile.dart';
import 'package:THLRedLook/views/sources/source_switcher_sheet.dart';

export 'storage_page.dart' show storageSize;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    required this.store,
    this.privacyController,
    this.embedded = false,
  });

  final AppRepository repository;
  final LocalStore store;
  final PrivacyLockController? privacyController;
  final bool embedded;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _appVersion = '1.0.0';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = info.version.isNotEmpty ? info.version : '1.0.0';
        });
      }
    } catch (_) {
      // 保持默认 1.0.0
    }
  }

  String _displayModeLabel(String mode) {
    return switch (mode) {
      'television' => '电视 / 遥控器',
      'standard' => '手机 / 电脑',
      _ => '自动识别设备',
    };
  }

  @override
  Widget build(BuildContext context) {
    final isTv = AppLayout.isTelevision(context);

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final playPrefs = widget.store.playbackPreferences;
        final qualityLabel = switch (playPrefs.quality) {
          1080 => '1080P 超清',
          720 => '720P 高清',
          480 => '480P 标清',
          _ => '自动起播',
        };

        return Scaffold(
          appBar: AppBar(
            title: const Text('设置'),
            centerTitle: !widget.embedded,
            automaticallyImplyLeading: !widget.embedded,
          ),
          body: ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              // 1. 界面与显示（收纳原有的页面模式、外观主题）
              SettingsGroupCard(
                title: '界面与显示',
                icon: Icons.dashboard_customize_rounded,
                children: [
                  SettingsTile(
                    key: const ValueKey('settings-display-mode-entry'),
                    autofocus: isTv,
                    leading: const Icon(Icons.devices_rounded),
                    title: const Text('页面模式'),
                    subtitle: Text(
                      '当前：${_displayModeLabel(widget.store.displayMode)} · 电视、手机或电脑适配',
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => DisplayModePage(store: widget.store),
                      ),
                    ),
                  ),
                  SettingsTile(
                    key: const ValueKey('settings-theme-entry'),
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('外观与主题'),
                    subtitle: Text(
                      '当前：${AppTheme.label(widget.store.themeMode)} · 深色模式与品牌色彩',
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => ThemeSettingsPage(store: widget.store),
                      ),
                    ),
                  ),
                ],
              ),

              // 2. 短剧播放
              SettingsGroupCard(
                title: '短剧播放',
                icon: Icons.play_circle_outline_rounded,
                children: [
                  SettingsTile(
                    key: const ValueKey('settings-playback-entry'),
                    leading: const Icon(Icons.tune_rounded),
                    title: const Text('播放设置'),
                    subtitle: Text(
                      '默认 $qualityLabel · ${playPrefs.speed}x · 弹幕${playPrefs.danmaku ? "开启" : "关闭"}${playPrefs.pictureInPicture && !isTv ? " · 画中画开启" : ""}',
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlaybackSettingsPage(store: widget.store),
                      ),
                    ),
                  ),
                  SettingsTile(
                    key: const ValueKey('settings-player-fill-entry'),
                    leading: const Icon(Icons.aspect_ratio_rounded),
                    title: const Text('播放器填充样式'),
                    subtitle: Text(
                      '当前：${playPrefs.fillStyle.label} · 视频未铺满区域背景样式',
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlayerFillSettingsPage(store: widget.store),
                      ),
                    ),
                  ),
                  if (!isTv)
                    SettingsSwitchTile(
                      key: const ValueKey('settings-main-pip-switch'),
                      leading: const Icon(
                        Icons.picture_in_picture_alt_rounded,
                      ),
                      title: const Text('画中画模式'),
                      subtitle: Text(
                        playPrefs.pictureInPicture
                            ? (defaultTargetPlatform == TargetPlatform.macOS ||
                                    defaultTargetPlatform ==
                                        TargetPlatform.windows ||
                                    defaultTargetPlatform ==
                                        TargetPlatform.linux)
                                ? '已开启画中画（支持置顶悬浮迷你小窗）'
                                : '已开启画中画（切出应用或点击按钮悬浮播放）'
                            : '已关闭（开启后可在播放器使用画中画小窗）',
                      ),
                      value: playPrefs.pictureInPicture,
                      onChanged: (val) async {
                        final updated = playPrefs.copyWith(
                          pictureInPicture: val,
                        );
                        await saveUserChange(
                          context,
                          () => widget.store.setPlaybackPreferences(updated),
                        );
                      },
                    ),
                ],
              ),

              // 3. 数据源与插件
              SettingsGroupCard(
                title: '数据源与插件',
                icon: Icons.hub_outlined,
                children: [
                  SettingsTile(
                    key: const ValueKey('settings-switch-source'),
                    leading: const Icon(Icons.swap_horiz_rounded),
                    title: const Text('切换当前数据源'),
                    subtitle: Text(
                      '当前正在使用：${SourceSite.byId(widget.store.source).name} · 轻触切换可用站源',
                    ),
                    onTap: () => showSourceSwitcherSheet(
                      context,
                      store: widget.store,
                      repository: widget.repository,
                      onSelect: (site) async {
                        await saveUserChange(
                          context,
                          () => widget.store.setSource(site.id),
                        );
                        try {
                          await JsSourceService.activateSource(
                            site.id,
                            repository: widget.repository,
                          );
                        } catch (_) {}
                      },
                    ),
                  ),
                  SettingsTile(
                    key: const ValueKey('settings-js-sources'),
                    leading: const Icon(Icons.javascript_rounded),
                    title: const Text('JS 数据源插件管理'),
                    subtitle: const Text('独立沙箱运行 · 数据源列表、导入与删除管理'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => JsSourcesPage(
                          repository: widget.repository,
                          store: widget.store,
                        ),
                      ),
                    ),
                  ),
                  SettingsTile(
                    key: const ValueKey('settings-source-diagnostics'),
                    leading: const Icon(Icons.network_check_rounded),
                    title: const Text('网络与数据源诊断'),
                    subtitle: const Text('检测网络连通性、DNS、JS引擎与搜索详情，生成详细报告'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const SourceDiagnosticsPage(),
                      ),
                    ),
                  ),
                  if (widget.repository.supportsSourceManagement &&
                      (widget.store.isZhenguojianActivated ||
                          widget.store.sources.length > 1))
                    SettingsTile(
                      leading: const Icon(Icons.speed_rounded),
                      title: const Text('站源管理'),
                      subtitle: const Text('多源站启用状态、健康诊断与网络测速'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => SourcesScreen(
                            repository: widget.repository,
                            store: widget.store,
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              // 4. 离线与存储
              SettingsGroupCard(
                title: widget.store.canDownload ? '离线与存储' : '存储与缓存',
                icon: widget.store.canDownload
                    ? Icons.download_rounded
                    : Icons.storage_rounded,
                children: [
                  SettingsTile(
                    key: const ValueKey('settings-cache-entry'),
                    leading: const Icon(Icons.cleaning_services_rounded),
                    title: const Text('缓存查看与清理'),
                    subtitle: const Text('查看并清理海报缩略图、网页及在线播放临时缓存'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => StorageScreen(
                          repository: widget.repository,
                          store: widget.store,
                          title: widget.store.canDownload
                              ? '存储空间与下载目录'
                              : '缓存查看与清理',
                        ),
                      ),
                    ),
                  ),
                  if (widget.store.canDownload) ...[
                    SettingsTile(
                      leading: const Icon(Icons.video_settings_rounded),
                      title: const Text('离线下载偏好'),
                      subtitle: Text(
                        '清晰度：${widget.store.downloadPreferences.qualityLabel}',
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              DownloadPreferencesScreen(store: widget.store),
                        ),
                      ),
                    ),
                    SettingsTile(
                      leading: const Icon(Icons.storage_rounded),
                      title: const Text('存储空间与下载目录'),
                      subtitle: const Text('查看离线短剧空间占用、清理缓存并迁移保存路径'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => StorageScreen(
                            repository: widget.repository,
                            store: widget.store,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // 5. 数据与备份（收纳原有的设置与备份功能）
              SettingsGroupCard(
                title: '数据与备份',
                icon: Icons.settings_backup_restore_rounded,
                children: [
                  if (ICloudSyncService.instance.isSupported)
                    SettingsTile(
                      key: const ValueKey('settings-icloud-sync-entry'),
                      leading: const Icon(Icons.cloud_sync_rounded),
                      title: const Text('iCloud 云端同步'),
                      subtitle: Text(
                        ICloudSyncService.instance.isSyncEnabled(
                              widget.store.preferences,
                            )
                            ? '已开启 · 自动在 iOS、macOS 与 Apple TV 间同步'
                            : '已停用 · 轻触开启苹果生态多端同步',
                      ),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => ICloudSyncPage(store: widget.store),
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                  SettingsTile(
                    key: const ValueKey('settings-webdav-sync-entry'),
                    leading: const Icon(Icons.dns_rounded),
                    title: const Text('WebDAV 云端同步'),
                    subtitle: Text(
                      SyncCoordinator.instance.activeConflict != null
                          ? '存在同步冲突提醒，请点此查看解决'
                          : (WebDavSyncService.instance.isSyncEnabled(
                                  widget.store.preferences,
                                )
                                ? '已开启 · 全平台加密云同步'
                                : '已停用 · 支持 Android / Windows / Apple 跨端同步'),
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
                  SettingsTile(
                    key: const ValueKey('settings-backup-entry'),
                    leading: const Icon(Icons.backup_outlined),
                    title: const Text('备份与恢复'),
                    subtitle: const Text('导出完整 JSON 配置、恢复追剧记录与网络调度设置'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => BackupSettingsPage(
                          store: widget.store,
                          repository: widget.repository,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // 6. 隐私与安全
              SettingsGroupCard(
                title: '隐私与安全',
                icon: Icons.security_rounded,
                children: [
                  SettingsTile(
                    leading: const Icon(Icons.lock_outline_rounded),
                    title: const Text('手势密码与隐私短剧库'),
                    subtitle: Text(
                      (widget.privacyController ??
                                  PrivacyLockController(
                                    widget.store.preferences,
                                  ))
                              .enabled
                          ? '已启用手势解锁 · 保护私密短剧'
                          : '手势隐私锁 · 隐私短剧库密码保护',
                    ),
                    onTap: () async {
                      final lockController =
                          widget.privacyController ??
                          PrivacyLockController(widget.store.preferences);
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => PrivacySettingsPage(
                            controller: lockController,
                            repository: widget.repository,
                            store: widget.store,
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),

              // 7. 关于与支持
              SettingsAboutGroupCard(
                appVersion: _appVersion,
                store: widget.store,
                repository: widget.repository,
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }
}
