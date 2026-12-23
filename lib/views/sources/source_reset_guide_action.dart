import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/sources/source_reset_coordinator.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';

Future<void> showSourceResetPromptDialog(
  BuildContext context, {
  required AppRepository repository,
  required LocalStore store,
  String errorCode = '',
  String? notice,
  Future<void> Function()? onBeforeNavigate,
}) async {
  if (!context.mounted) return;
  final isEmptyResp = errorCode == 'EMPTY_RESPONSE';
  final confirm = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.restart_alt_rounded, color: AppColors.hongguoRed),
          const SizedBox(width: 8),
          Expanded(child: Text(isEmptyResp ? '播放接口返回空数据' : '视频接口请求失败')),
        ],
      ),
      content: const Text(
        '当前官方数据源会话可能已过期或异常，导致视频接口调用失败。是否前往「设置 → 站源管理 → 重置数据源与凭证」重置后重试？',
      ),
      actions: [
        TextButton(
          key: const ValueKey('source-reset-dialog-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('暂不'),
        ),
        FilledButton.icon(
          key: const ValueKey('source-reset-dialog-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.hongguoRed,
            foregroundColor: AppColors.white,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          icon: const Icon(Icons.restart_alt_rounded, size: 18),
          label: const Text('前往重置'),
        ),
      ],
    ),
  );
  if (confirm == true && context.mounted) {
    await SourceResetCoordinator.instance.navigateToSourceReset(
      context,
      repository: repository,
      store: store,
      notice: notice,
      onBeforeNavigate: onBeforeNavigate,
    );
  }
}

class SourceResetButton extends StatelessWidget {
  const SourceResetButton({
    super.key,
    required this.repository,
    required this.store,
    this.compact = false,
    this.notice,
    this.onBeforeNavigate,
  });

  final AppRepository repository;
  final LocalStore store;
  final bool compact;
  final String? notice;
  final Future<void> Function()? onBeforeNavigate;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('error-open-source-reset'),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.hongguoRed,
        foregroundColor: AppColors.white,
      ),
      onPressed: () => unawaited(
        SourceResetCoordinator.instance.navigateToSourceReset(
          context,
          repository: repository,
          store: store,
          notice: notice,
          onBeforeNavigate: onBeforeNavigate,
        ),
      ),
      icon: const Icon(Icons.restart_alt_rounded, size: 18),
      label: Text(compact ? '去重置凭证' : '重置数据源与凭证'),
    );
  }
}

class SourceResetHintBanner extends StatelessWidget {
  const SourceResetHintBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Text(
        '检测到旧会话或凭证异常，建议前往「设置 → 站源管理 → 重置数据源与凭证」重建官方连接后再重试。',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          color: AppColors.hongguoAmber,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
