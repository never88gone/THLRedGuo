import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

export 'package:THLRedLook/utils/build/app_build.dart';

const appVersion = '1.0.0';

ThemeData televisionTheme(ThemeData theme) {
  final colors = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  final highContrastBorder = isDark ? AppColors.white : AppColors.black85;
  final outlineFocusBorder = isDark ? AppColors.white : colors.primary;
  final focusSide = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: outlineFocusBorder, width: 3)
        : null,
  );
  final filledFocusSide = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: highContrastBorder, width: 3)
        : null,
  );
  final focusBackground = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.focused)
        ? colors.primary.withValues(alpha: isDark ? 0.28 : 0.16)
        : null,
  );
  final focusOverlay = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.focused)
        ? (isDark ? AppColors.white24 : AppColors.black12)
        : null,
  );
  final button = ButtonStyle(
    side: focusSide,
    overlayColor: focusOverlay,
    minimumSize: const WidgetStatePropertyAll(Size(52, 48)),
    textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 17)),
  );
  final filledButton = ButtonStyle(
    side: filledFocusSide,
    overlayColor: focusOverlay,
    elevation: WidgetStateProperty.resolveWith<double?>(
      (states) => states.contains(WidgetState.focused) ? 6 : null,
    ),
    minimumSize: const WidgetStatePropertyAll(Size(52, 48)),
    textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 17)),
  );
  return theme.copyWith(
    focusColor: colors.primary.withValues(alpha: isDark ? 0.28 : 0.18),
    iconButtonTheme: IconButtonThemeData(
      style: button.copyWith(backgroundColor: focusBackground),
    ),
    filledButtonTheme: FilledButtonThemeData(style: filledButton),
    elevatedButtonTheme: ElevatedButtonThemeData(style: filledButton),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(backgroundColor: focusBackground),
    ),
    textButtonTheme: TextButtonThemeData(
      style: button.copyWith(backgroundColor: focusBackground),
    ),
    chipTheme: theme.chipTheme.copyWith(
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: highContrastBorder, width: 2.8);
        }
        return theme.chipTheme.side ??
            BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.6),
              width: 0.8,
            );
      }),
      pressElevation: 4,
    ),
    listTileTheme: theme.listTileTheme.copyWith(
      selectedTileColor: colors.primary.withValues(alpha: isDark ? 0.20 : 0.12),
    ),
    switchTheme: theme.switchTheme.copyWith(
      overlayColor: focusOverlay,
    ),
    checkboxTheme: theme.checkboxTheme.copyWith(
      overlayColor: focusOverlay,
    ),
    radioTheme: theme.radioTheme.copyWith(
      overlayColor: focusOverlay,
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: outlineFocusBorder, width: 3),
      ),
    ),
  );
}

class AppDevice {
  const AppDevice({
    this.television = false,
    this.isPad = false,
    this.isMacOSHosted = false,
    this.version = appVersion,
  });
  final bool television;
  final bool isPad;
  final bool isMacOSHosted;
  final String version;
  static const channel = MethodChannel('duanju/device');
  static bool isPadDevice = false;
  static bool isMacOSHostedDevice = false;
  static bool isTelevisionDevice = false;

  static Future<AppDevice> detect({
    AppDevice fallback = const AppDevice(),
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      isPadDevice = false;
      isMacOSHostedDevice = false;
      isTelevisionDevice = false;
      return const AppDevice();
    }
    try {
      final data = await channel
          .invokeMapMethod<String, dynamic>('deviceInfo')
          .timeout(const Duration(seconds: 2));
      final television = data?['television'] == true;
      final rawIsPad = data?['isPad'];
      final isMacOSHosted = data?['isMacOSHosted'] == true;
      var isPad = rawIsPad is bool ? rawIsPad : false;
      if (!isPad && defaultTargetPlatform == TargetPlatform.iOS) {
        final view = PlatformDispatcher.instance.views.firstOrNull;
        if (view != null && view.devicePixelRatio > 0) {
          final logicalShortestSide =
              view.physicalSize.shortestSide / view.devicePixelRatio;
          if (logicalShortestSide >= 600) {
            isPad = true;
          }
        }
      }
      isPadDevice = isPad;
      isMacOSHostedDevice = isMacOSHosted;
      isTelevisionDevice = television;
      final version = data?['version'];
      return AppDevice(
        television: television,
        isPad: isPad,
        isMacOSHosted: isMacOSHosted,
        version: version is String && version.isNotEmpty
            ? version
            : fallback.version,
      );
    } on PlatformException {
      return fallback;
    } on MissingPluginException {
      return fallback;
    } on TimeoutException {
      return fallback;
    }
  }

  static Future<double> getBrightness() async {
    if (defaultTargetPlatform != TargetPlatform.android) return 0.5;
    try {
      final value = await channel.invokeMethod<double>('getBrightness');
      return (value ?? 0.5).clamp(0.0, 1.0);
    } catch (_) {
      return 0.5;
    }
  }

  static Future<void> setBrightness(double brightness) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await channel.invokeMethod('setBrightness', {
        'brightness': brightness.clamp(0.01, 1.0),
      });
    } catch (_) {}
  }

  static Future<void> resetBrightness() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await channel.invokeMethod('resetBrightness');
    } catch (_) {}
  }
}

class AppLayout extends InheritedWidget {
  const AppLayout({
    super.key,
    required this.television,
    this.pad = false,
    this.version = appVersion,
    required super.child,
  });
  final bool television;
  final bool pad;
  final String version;

  static bool isTelevision(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayout>()?.television ??
      false;
  static bool isPad(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayout>()?.pad ??
      AppDevice.isPadDevice;
  static bool isDesktop([BuildContext? context]) {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux;
  }

  static String versionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayout>()?.version ??
      appVersion;

  @override
  bool updateShouldNotify(AppLayout oldWidget) =>
      television != oldWidget.television ||
      pad != oldWidget.pad ||
      version != oldWidget.version;
}
