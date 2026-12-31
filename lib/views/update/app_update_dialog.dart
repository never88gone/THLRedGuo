import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/update/app_update_service.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/app_toast.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info, {
  LocalStore? store,
}) => showDialog<void>(
  context: context,
  builder: (_) => AppUpdateDialog(info: info, store: store),
);

Future<void> triggerCheckUpdate(
  BuildContext context, {
  bool silentIfNoUpdate = false,
  bool force = true,
  LocalStore? store,
}) async {
  if (!AppUpdateService.isSupportedPlatform) {
    if (!silentIfNoUpdate) {
      AppToast.show(context, 'iOS 与 tvOS 端通过 TestFlight 自动更新');
    }
    return;
  }

  if (!force && store != null) {
    if (!store.autoCheckUpdate) return;
    if (!AppUpdateService.shouldAutoCheck(store.lastUpdateCheckAtMs)) return;
  }

  if (!silentIfNoUpdate) {
    AppToast.loading(context, '正在检查新版本...');
  }

  try {
    final info = await AppUpdateService.instance.checkUpdate();
    if (store != null) {
      unawaited(
        store
            .setLastUpdateCheckAtMs(DateTime.now().millisecondsSinceEpoch)
            .catchError((Object _) {}),
      );
    }
    if (!context.mounted) return;
    if (!silentIfNoUpdate) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }

    if (info.hasUpdate) {
      if (!force &&
          store != null &&
          (store.locked ||
              (ModalRoute.of(context)?.isCurrent == false) ||
              (store.ignoredUpdateKey.isNotEmpty &&
                  store.ignoredUpdateKey == info.updateKey))) {
        return;
      }
      await showAppUpdateDialog(context, info, store: store);
    } else if (!silentIfNoUpdate) {
      AppToast.success(context, '当前已是最新版本 (${info.displayCurrentVersion})');
    }
  } on AppUpdateException catch (e) {
    if (!context.mounted) return;
    if (!silentIfNoUpdate) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      AppToast.error(context, e.message);
    }
  } catch (_) {
    if (!context.mounted) return;
    if (!silentIfNoUpdate) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      AppToast.error(context, '检查更新失败，请检查网络或稍后重试');
    }
  }
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({super.key, required this.info, this.store});

  final AppUpdateInfo info;
  final LocalStore? store;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  late UpdateAsset? _selectedAsset;
  bool _showOtherAssets = false;
  bool _loadingChecksum = false;
  String? _selectedSha256;
  bool _checksumChecked = false;

  @override
  void initState() {
    super.initState();
    _selectedAsset = widget.info.primaryAsset;
  }

  IconData _platformIcon() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return Icons.android_rounded;
      case TargetPlatform.windows:
        return Icons.desktop_windows_rounded;
      case TargetPlatform.macOS:
        return Icons.laptop_mac_rounded;
      case TargetPlatform.iOS:
        return Icons.phone_iphone_rounded;
      default:
        return Icons.system_update_rounded;
    }
  }

  Future<void> _copyText(String value, String label) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: value));
    if (messenger == null || !messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadSha256() async {
    final asset = _selectedAsset;
    final checksumAsset = widget.info.checksumAsset;
    if (asset == null || checksumAsset == null || _loadingChecksum) return;
    setState(() => _loadingChecksum = true);
    final hash = await AppUpdateService.fetchSha256ForAsset(
      asset: asset,
      checksumAsset: checksumAsset,
    );
    if (!mounted || _selectedAsset?.name != asset.name) return;
    setState(() {
      _loadingChecksum = false;
      _selectedSha256 = hash;
      _checksumChecked = true;
    });
  }

  Future<void> _ignoreThisVersion() async {
    final store = widget.store;
    if (store != null) {
      try {
        await store.setIgnoredUpdateKey(widget.info.updateKey);
      } catch (_) {
        if (mounted) {
          AppToast.error(context, '保存忽略状态失败，请稍后重试');
        }
        return;
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _downloadSelected() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final targetUrl = _selectedAsset?.downloadUrl ?? widget.info.htmlUrl;
    final fallbackLabel = _selectedAsset?.name ?? '新版本';
    final launched = await AppUpdateService.openDownloadUrl(
      context,
      targetUrl,
      fallbackLabel: fallbackLabel,
      messenger: messenger,
    );
    if (launched && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final info = widget.info;
    final changelogText = info.changelog.isNotEmpty
        ? info.changelog
        : '本次更新包含体验优化及问题修复。';
    final isRecommendedAbi =
        _selectedAsset != null &&
        info.recommendedAbi.isNotEmpty &&
        _selectedAsset!.abi == info.recommendedAbi;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.hongguoRed.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(_platformIcon(), color: AppColors.hongguoRed, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '发现新版本',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.hongguoRed,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'NEW',
                        style: TextStyle(
                          color: AppColors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${info.displayCurrentVersion} → ${info.displayRemoteVersion}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.hongguoRed,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_selectedAsset != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.glassSurfaceDarkTop
                        : AppColors.glassSurfaceLightTop,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.download_rounded,
                            size: 16,
                            color: AppColors.hongguoRed,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _selectedAsset!.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_selectedAsset!.formattedSize.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              _selectedAsset!.formattedSize,
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.textTheme.bodySmall?.color,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_selectedAsset!.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _selectedAsset!.description,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                            ),
                            if (isRecommendedAbi)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.hongguoRed.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  '匹配本机',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.hongguoRed,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          TvFocusHighlight(
                            borderRadius: 6,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                              ),
                              onPressed: () => _copyText(
                                _selectedAsset!.downloadUrl,
                                '下载链接',
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 14),
                              label: const Text(
                                '复制链接',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ),
                          TvFocusHighlight(
                            borderRadius: 6,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                              ),
                              onPressed: () => AppUpdateService.openDownloadUrl(
                                context,
                                info.htmlUrl,
                                fallbackLabel: 'Release 页面',
                                messenger: ScaffoldMessenger.maybeOf(context),
                              ),
                              icon: const Icon(
                                Icons.open_in_new_rounded,
                                size: 14,
                              ),
                              label: const Text(
                                'Release 页面',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ),
                          if (info.checksumAsset != null)
                            TvFocusHighlight(
                              borderRadius: 6,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                ),
                                onPressed: _loadingChecksum
                                    ? null
                                    : _selectedSha256 != null
                                    ? () => _copyText(
                                        _selectedSha256!,
                                        'SHA-256 校验值',
                                      )
                                    : _loadSha256,
                                icon: Icon(
                                  _selectedSha256 != null
                                      ? Icons.verified_user_rounded
                                      : Icons.shield_outlined,
                                  size: 14,
                                ),
                                label: Text(
                                  _loadingChecksum
                                      ? '获取校验值…'
                                      : (_selectedSha256 != null
                                            ? '复制 SHA-256'
                                            : '查看校验值'),
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (_checksumChecked)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: SelectableText(
                            _selectedSha256 != null
                                ? 'SHA-256: $_selectedSha256'
                                : '未在 SHA256SUMS.txt 中找到当前安装包校验值',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: theme.textTheme.bodySmall?.color,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (info.availableAssets.length > 1) ...[
                TvFocusHighlight(
                  borderRadius: 8,
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _showOtherAssets = !_showOtherAssets;
                      });
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _showOtherAssets
                                ? '收起其他架构包'
                                : '选择其他设备架构包 (${info.availableAssets.length})',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Icon(
                            _showOtherAssets
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_showOtherAssets) ...[
                  const SizedBox(height: 6),
                  ...info.availableAssets.map((asset) {
                    final isCur =
                        asset.downloadUrl == _selectedAsset?.downloadUrl;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: TvFocusHighlight(
                        borderRadius: 8,
                        child: Material(
                          color: isCur
                              ? AppColors.hongguoRed.withValues(alpha: 0.08)
                              : (isDark
                                    ? AppColors.glassSurfaceDarkTop
                                    : AppColors.glassSurfaceLightTop),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: BorderSide(
                              color: isCur
                                  ? AppColors.hongguoRed
                                  : AppColors.transparent,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            dense: true,
                            title: Text(
                              asset.name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isCur
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            subtitle: Text(
                              '${asset.description}${asset.formattedSize.isNotEmpty ? " · ${asset.formattedSize}" : ""}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: isCur
                                ? const Icon(
                                    Icons.check_circle_rounded,
                                    size: 16,
                                    color: AppColors.hongguoRed,
                                  )
                                : null,
                            onTap: () {
                              setState(() {
                                _selectedAsset = asset;
                                _selectedSha256 = null;
                                _checksumChecked = false;
                              });
                            },
                          ),
                        ),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 8),
              ],
              Text(
                '更新内容',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                constraints: const BoxConstraints(maxHeight: 180),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.glassSurfaceDarkTop
                      : AppColors.glassSurfaceLightTop,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    changelogText,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: theme.textTheme.bodyMedium?.color,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.store != null)
          TvFocusHighlight(
            borderRadius: 10,
            child: TextButton(
              key: const ValueKey('update-ignore-version'),
              onPressed: _ignoreThisVersion,
              child: const Text('忽略此版本'),
            ),
          ),
        TvFocusHighlight(
          borderRadius: 10,
          child: TextButton(
            key: const ValueKey('update-later'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后再说'),
          ),
        ),
        TvFocusHighlight(
          borderRadius: 10,
          child: FilledButton.icon(
            key: const ValueKey('update-download'),
            icon: const Icon(Icons.file_download_rounded, size: 18),
            label: Text(_selectedAsset != null ? '立即下载' : '前往下载'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.hongguoRed,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _downloadSelected,
          ),
        ),
      ],
    );
  }
}
