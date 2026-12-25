import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_sync_service.dart';
import 'package:THLRedLook/core/sync/webdav_client.dart';
import 'package:THLRedLook/core/sync/webdav_sync_service.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/app_toast.dart';

class WebDavSyncPage extends StatefulWidget {
  const WebDavSyncPage({super.key, required this.store, this.service});

  final LocalStore store;
  final WebDavSyncService? service;

  @override
  State<WebDavSyncPage> createState() => _WebDavSyncPageState();
}

class _WebDavSyncPageState extends State<WebDavSyncPage> {
  late final WebDavSyncService _service =
      widget.service ?? WebDavSyncService.instance;
  final SyncCoordinator _coordinator = SyncCoordinator.instance;

  final _serverCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _folderCtrl = TextEditingController();
  final _fileCtrl = TextEditingController();
  final _encPasswordCtrl = TextEditingController();

  bool _loadingConfig = true;
  bool _testing = false;
  bool _saving = false;
  bool _obscurePassword = true;
  bool _obscureEncPassword = true;
  bool _encryptionEnabled = false;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onChanged);
    _coordinator.addListener(_onChanged);
    unawaited(_loadInitialConfig());
  }

  @override
  void dispose() {
    _service.removeListener(_onChanged);
    _coordinator.removeListener(_onChanged);
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _passwordCtrl.dispose();
    _folderCtrl.dispose();
    _fileCtrl.dispose();
    _encPasswordCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInitialConfig() async {
    final config = await _service.loadConfig(widget.store.preferences);
    if (!mounted) return;
    setState(() {
      _serverCtrl.text = config.serverUrl;
      _userCtrl.text = config.username;
      _passwordCtrl.text = config.password;
      _folderCtrl.text = config.remoteFolder;
      _fileCtrl.text = config.fileName;
      _encryptionEnabled = _service.isEncryptionEnabled(
        widget.store.preferences,
      );
      _encPasswordCtrl.text = config.encryptionPassword;
      _loadingConfig = false;
    });
  }

  WebDavConfig _draftConfig() => WebDavConfig(
    serverUrl: _serverCtrl.text,
    username: _userCtrl.text,
    password: _passwordCtrl.text,
    remoteFolder: _folderCtrl.text.trim().isEmpty
        ? '/THLRedGuo'
        : _folderCtrl.text,
    fileName: _fileCtrl.text.trim().isEmpty ? 'sync_v1.json' : _fileCtrl.text,
    encryptionPassword: _encryptionEnabled ? _encPasswordCtrl.text : '',
  );

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    if (isError) {
      AppToast.error(context, message);
    } else {
      AppToast.show(context, message);
    }
  }

  Future<bool> _saveConfig({bool silentSuccess = false}) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await _service.saveConfig(
        widget.store.preferences,
        serverUrl: _serverCtrl.text,
        username: _userCtrl.text,
        password: _passwordCtrl.text,
        remoteFolder: _folderCtrl.text,
        fileName: _fileCtrl.text,
        encryptionEnabled: _encryptionEnabled,
        encryptionPassword: _encPasswordCtrl.text,
      );
      if (!silentSuccess) {
        _showSnack('WebDAV 配置已安全保存');
      }
      return true;
    } catch (e) {
      _showSnack('保存失败：$e', isError: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final config = _draftConfig();
      if (!config.isComplete) {
        _showSnack('请先填写服务器地址、用户名和密码', isError: true);
        return;
      }
      await _service.testConnection(config);
      _showSnack('连接成功，目录读写校验正常');
    } catch (e) {
      _showSnack('连接失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _toggleSync(bool enabled) async {
    if (enabled) {
      final ok = await _saveConfig(silentSuccess: true);
      if (!ok || !mounted) return;
    }
    try {
      await _service.setSyncEnabled(enabled, widget.store);
    } catch (e) {
      _showSnack('$e', isError: true);
    }
  }

  Future<void> _confirmOverwrite(WebDavSyncMode mode) async {
    final upload = mode == WebDavSyncMode.uploadOverwrite;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(upload ? '以本地覆盖云端' : '以云端覆盖本地'),
        content: Text(
          upload
              ? '将使用当前设备上的本地观看记录（${widget.store.history.length}条）、本地追剧（${widget.store.favorites.length}部）与偏好覆盖 WebDAV 远端文件（不含红果账号云端记录），确认继续？'
              : '将使用 WebDAV 远端备份彻底覆盖当前设备本地数据，确认继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final saved = await _saveConfig(silentSuccess: true);
    if (!saved || !mounted) return;
    await _service.syncWithCloud(widget.store, mode: mode);
  }

  Widget _buildConflictCard(
    ThemeData theme,
    bool isDark,
    SyncConflictNotice conflict,
  ) {
    return Card(
      key: const ValueKey('webdav-conflict-card'),
      elevation: 0,
      color: AppColors.hongguoRedWithAlpha(isDark ? 0.2 : 0.1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.hongguoRed, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.hongguoRed,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    conflict.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.hongguoRed,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(conflict.message, style: theme.textTheme.bodySmall),
            if (conflict.details.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final detail in conflict.details)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '• $detail',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('webdav-conflict-upload-btn'),
                  onPressed: _service.isSyncing
                      ? null
                      : () => _confirmOverwrite(WebDavSyncMode.uploadOverwrite),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.hongguoRed,
                    foregroundColor: AppColors.white,
                  ),
                  child: const Text('以本机为准上传覆盖'),
                ),
                OutlinedButton(
                  key: const ValueKey('webdav-conflict-download-btn'),
                  onPressed: _service.isSyncing
                      ? null
                      : () =>
                            _confirmOverwrite(WebDavSyncMode.downloadOverwrite),
                  child: const Text('以云端为准拉取覆盖'),
                ),
                TextButton(
                  key: const ValueKey('webdav-conflict-dismiss-btn'),
                  onPressed: () => _coordinator.clearConflict(),
                  child: const Text('忽略并恢复联动'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final enabled = _service.isSyncEnabled(widget.store.preferences);
    final conflict = _coordinator.activeConflict;
    final iCloudAlsoEnabled =
        ICloudSyncService.instance.isSupported &&
        ICloudSyncService.instance.isSyncEnabled(widget.store.preferences);

    return Scaffold(
      appBar: AppBar(title: const Text('WebDAV 云端同步'), centerTitle: true),
      body: _loadingConfig
          ? const Center(child: CircularProgressIndicator())
          : ListView(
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
                          padding: const EdgeInsets.all(12),
                          decoration: const BoxDecoration(
                            color: AppColors.accentSubtle12,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.dns_rounded,
                            color: AppColors.hongguoRed,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '全平台自由云同步',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '支持 Android、Windows、macOS 与 iOS 间借助个人网盘（坚果云 / Alist / NAS 等）双向同步，支持自定义备份文件名与端到端密码加密。',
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
                if (conflict != null) ...[
                  const SizedBox(height: 12),
                  _buildConflictCard(theme, isDark, conflict),
                ],
                if (iCloudAlsoEnabled) ...[
                  const SizedBox(height: 12),
                  Card(
                    elevation: 0,
                    color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const ListTile(
                      leading: Icon(
                        Icons.sync_lock_rounded,
                        color: AppColors.hongguoRed,
                      ),
                      title: Text('已启用双云并行保护'),
                      subtitle: Text(
                        '当前同时开启了 iCloud 与 WebDAV；出现设置冲突或连续往返改写时将自动暂停联动并提示确认，防止反复覆盖。',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                Card(
                  elevation: 0,
                  color: isDark ? AppColors.glassSurfaceDarkTop : AppColors.glassSurfaceLightTop,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SwitchListTile.adaptive(
                    key: const ValueKey('webdav-sync-switch'),
                    secondary: Icon(
                      enabled
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_off_rounded,
                      color: enabled
                          ? AppColors.hongguoRed
                          : theme.iconTheme.color,
                    ),
                    title: const Text(
                      '启用 WebDAV 自动同步',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      enabled
                          ? '已开启 · 本地进度或追剧变动时自动双向合并'
                          : '已停用 · 仅手动操作时读写 WebDAV',
                    ),
                    value: enabled,
                    activeTrackColor: AppColors.hongguoRed,
                    onChanged: _toggleSync,
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  '服务器与文件配置',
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
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              label: const Text('坚果云模板'),
                              onPressed: () {
                                _serverCtrl.text =
                                    'https://dav.jianguoyun.com/dav/';
                                if (_folderCtrl.text.trim().isEmpty) {
                                  _folderCtrl.text = '/THLRedGuo';
                                }
                                _showSnack('已填入坚果云地址，请使用坚果云“应用密码”而非登录密码');
                              },
                            ),
                            ActionChip(
                              label: const Text('Alist / NAS 模板'),
                              onPressed: () {
                                _serverCtrl.text =
                                    'http://192.168.1.1:5244/dav';
                                if (_folderCtrl.text.trim().isEmpty) {
                                  _folderCtrl.text = '/THLRedGuo';
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('webdav-server-field'),
                          controller: _serverCtrl,
                          decoration: const InputDecoration(
                            labelText: 'WebDAV 服务器地址',
                            hintText: 'https://dav.jianguoyun.com/dav/',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.url,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('webdav-user-field'),
                          controller: _userCtrl,
                          decoration: const InputDecoration(
                            labelText: '用户名 / 邮箱',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('webdav-password-field'),
                          controller: _passwordCtrl,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: '密码 / 应用专用密码',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const ValueKey('webdav-folder-field'),
                                controller: _folderCtrl,
                                decoration: const InputDecoration(
                                  labelText: '远端目录',
                                  hintText: '/THLRedGuo',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                key: const ValueKey('webdav-filename-field'),
                                controller: _fileCtrl,
                                decoration: const InputDecoration(
                                  labelText: '自定义同步文件名',
                                  hintText: 'sync_v1.json',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          key: const ValueKey('webdav-encryption-switch'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('端到端密码加密（AES-256-GCM）'),
                          subtitle: const Text('开启后同步数据先在本地加密再上传，保护观影隐私'),
                          value: _encryptionEnabled,
                          activeTrackColor: AppColors.hongguoRed,
                          onChanged: (val) =>
                              setState(() => _encryptionEnabled = val),
                        ),
                        if (_encryptionEnabled) ...[
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey('webdav-enc-password-field'),
                            controller: _encPasswordCtrl,
                            obscureText: _obscureEncPassword,
                            decoration: InputDecoration(
                              labelText: '端到端加密口令（多设备需一致）',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                  () => _obscureEncPassword =
                                      !_obscureEncPassword,
                                ),
                                icon: Icon(
                                  _obscureEncPassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('webdav-test-btn'),
                                onPressed: _testing || _saving
                                    ? null
                                    : _testConnection,
                                icon: _testing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.network_check_rounded),
                                label: Text(_testing ? '测试中...' : '测试连接'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                key: const ValueKey('webdav-save-btn'),
                                onPressed: _saving || _testing
                                    ? null
                                    : () => _saveConfig(),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.hongguoRed,
                                  foregroundColor: AppColors.white,
                                ),
                                icon: const Icon(Icons.save_outlined),
                                label: Text(_saving ? '保存中...' : '保存配置'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  '同步状态与操作',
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
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '当前状态：${_service.lastStatusMessage}',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                        if (_service.lastSyncDate != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Icon(Icons.access_time_rounded, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '上次同步：${_formatDateTime(_service.lastSyncDate!)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.textTheme.bodySmall?.color
                                        ?.withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('webdav-manual-sync-btn'),
                            onPressed: _service.isSyncing
                                ? null
                                : () async {
                                    final saved = await _saveConfig(
                                      silentSuccess: true,
                                    );
                                    if (!saved || !mounted) return;
                                    if (!_service.isSyncEnabled(
                                      widget.store.preferences,
                                    )) {
                                      await widget.store.preferences.setBool(
                                        WebDavSyncService.prefSyncEnabled,
                                        true,
                                      );
                                    }
                                    await _service.syncWithCloud(widget.store);
                                  },
                            icon: _service.isSyncing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded),
                            label: Text(
                              _service.isSyncing ? '正在同步...' : '立即双向同步',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.hongguoRed,
                              foregroundColor: AppColors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                key: const ValueKey('webdav-force-upload-btn'),
                                onPressed: _service.isSyncing
                                    ? null
                                    : () => _confirmOverwrite(
                                        WebDavSyncMode.uploadOverwrite,
                                      ),
                                child: const Text('本地覆盖云端'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton(
                                key: const ValueKey(
                                  'webdav-force-download-btn',
                                ),
                                onPressed: _service.isSyncing
                                    ? null
                                    : () => _confirmOverwrite(
                                        WebDavSyncMode.downloadOverwrite,
                                      ),
                                child: const Text('云端覆盖本地'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  '同步数据范围',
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
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            Icons.history_rounded,
                            color: AppColors.hongguoRed,
                          ),
                          title: Text('观看记录 (Watch History)'),
                          subtitle: Text('按数据源保留最近 200 条短剧集数、秒数进度与观看时间戳'),
                        ),
                        Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(
                            Icons.bookmark_added_rounded,
                            color: AppColors.hongguoRed,
                          ),
                          title: Text('追剧信息与删除墓碑'),
                          subtitle: Text('追剧清单、在追/追完状态及 30 天删除同步记录'),
                        ),
                        Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(
                            Icons.tune_rounded,
                            color: AppColors.hongguoRed,
                          ),
                          title: Text('基础配置信息'),
                          subtitle: Text('默认数据源与弹幕开启偏好（仅同步本地记录，不同步红果账号云端历史/追剧与隐私空间内容）'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  String _formatDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:$s';
  }
}
