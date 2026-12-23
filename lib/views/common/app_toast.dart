import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

enum AppToastTone { info, success, error }

abstract final class AppToast {
  static void show(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    Duration duration = const Duration(seconds: 2),
    SnackBarAction? action,
    bool loading = false,
  }) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;

    final isError = tone == AppToastTone.error;
    final iconColor = isError
        ? AppColors.white
        : tone == AppToastTone.success
        ? AppColors.success
        : accent;
    final badgeBg = isError
        ? AppColors.white15
        : tone == AppToastTone.success
        ? AppColors.successSubtle15
        : (isDark ? AppColors.toastBadgeBgDark : AppColors.toastBadgeBgLight);

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        persist: false,
        duration: duration,
        backgroundColor: isError ? AppColors.toastErrorBackground : null,
        shape: isError
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.white24, width: 1.0),
              )
            : null,
        action: action,
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: badgeBg, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: loading
                  ? SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: iconColor,
                      ),
                    )
                  : Icon(
                      switch (tone) {
                        AppToastTone.success => Icons.check_rounded,
                        AppToastTone.error => Icons.error_outline_rounded,
                        AppToastTone.info => Icons.notifications_none_rounded,
                      },
                      size: 15,
                      color: iconColor,
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: isError
                    ? const TextStyle(
                        color: AppColors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void success(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
    SnackBarAction? action,
  }) => show(
    context,
    message,
    tone: AppToastTone.success,
    duration: duration,
    action: action,
  );

  static void error(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
    SnackBarAction? action,
  }) => show(
    context,
    message,
    tone: AppToastTone.error,
    duration: duration,
    action: action,
  );

  static void loading(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => show(
    context,
    message,
    tone: AppToastTone.info,
    duration: duration,
    loading: true,
  );
}
