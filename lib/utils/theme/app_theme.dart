import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';

abstract final class AppTheme {
  static final light = _theme(Brightness.light);
  static final dark = _theme(Brightness.dark);

  static ThemeMode mode(String preference) => switch (preference) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static String label(String preference) => switch (preference) {
    'light' => '浅色',
    'dark' => '深色',
    _ => '跟随系统',
  };

  static SystemUiOverlayStyle systemBars(Brightness brightness) {
    final icons = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: AppColors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: brightness,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: AppColors.transparent,
      systemNavigationBarDividerColor: AppColors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? AppColors.darkSurface : AppColors.lightSurface;
    final accent = dark ? AppColors.hongguoRed : AppColors.hongguoRedDark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: AppColors.white,
      primaryContainer: dark
          ? AppColors.darkSurfaceHighest
          : AppColors.lightSurfaceHighest,
      onPrimaryContainer: dark
          ? AppColors.hongguoRedLight
          : AppColors.hongguoRedDark,
      secondary: AppColors.hongguoOrange,
      onSecondary: AppColors.white,
      secondaryContainer: dark
          ? AppColors.darkSurfaceHigh
          : AppColors.lightSurfaceHigh,
      onSecondaryContainer: dark ? AppColors.white : AppColors.textPrimaryLight,
      tertiary: AppColors.hongguoGold,
      onTertiary: AppColors.black,
      error: AppColors.error,
      onError: AppColors.white,
      surface: surface,
      onSurface: dark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
      onSurfaceVariant: dark
          ? AppColors.textSecondaryDark
          : AppColors.textSecondaryLight,
      outline: dark ? AppColors.darkBorder : AppColors.lightBorder,
      outlineVariant: dark
          ? AppColors.darkBorderSubtle
          : AppColors.lightBorderSubtle,
      surfaceContainerLowest: dark ? AppColors.darkBackground : AppColors.white,
      surfaceContainerLow: dark
          ? AppColors.darkSurface
          : AppColors.lightSurface,
      surfaceContainer: dark ? AppColors.darkCard : AppColors.lightCard,
      surfaceContainerHigh: dark
          ? AppColors.darkSurfaceHigh
          : AppColors.lightSurfaceHigh,
      surfaceContainerHighest: dark
          ? AppColors.darkSurfaceHighest
          : AppColors.lightSurfaceHighest,
      surfaceTint: AppColors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.transparent,
      canvasColor: AppColors.transparent,
      fontFamily: 'Hiragino Sans GB',
      fontFamilyFallback: const ['PingFang SC', 'Helvetica Neue', 'sans-serif'],
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.transparent,
        surfaceTintColor: AppColors.transparent,
        foregroundColor: scheme.onSurface,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: systemBars(brightness),
      ),
      dividerTheme: DividerThemeData(
        color: dark ? AppColors.white10 : AppColors.black10,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.transparent,
        useIndicator: true,
        indicatorColor: dark
            ? AppColors.glassAccentTop
            : AppColors.glassAccentLightTop,
        selectedIconTheme: IconThemeData(color: accent),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: accent,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: AppColors.transparent,
        selectedItemColor: accent,
        unselectedItemColor: dark
            ? AppColors.textSecondaryDark
            : AppColors.textSecondaryLight,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark
            ? AppColors.glassCapsuleDarkTop
            : AppColors.glassCapsuleLightTop,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(
            color: dark ? AppColors.glassRimDarkMid : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(
            color: dark ? AppColors.glassRimDarkMid : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: accent, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          elevation: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          elevation: 0,
          backgroundColor: dark
              ? AppColors.glassCapsuleDarkTop
              : AppColors.glassCapsuleLightTop,
          foregroundColor: scheme.onSurface,
          side: BorderSide(
            color: dark ? AppColors.glassRimDarkTop : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          backgroundColor: dark
              ? AppColors.white06
              : AppColors.white40,
          side: BorderSide(
            color: dark ? AppColors.glassRimDarkTop : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: dark
            ? AppColors.glassSurfaceDarkTop
            : AppColors.glassSurfaceLightTop,
        surfaceTintColor: AppColors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: dark
                ? AppColors.glassRimDarkTop
                : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark
            ? AppColors.glassElevatedDarkTop
            : AppColors.glassElevatedLightTop,
        surfaceTintColor: AppColors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark
            ? AppColors.glassElevatedDarkTop
            : AppColors.glassElevatedLightTop,
        surfaceTintColor: AppColors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(
            color: dark
                ? AppColors.glassRimDarkTop
                : AppColors.glassRimLightTop,
            width: 1.0,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark
            ? AppColors.glassElevatedDarkTop
            : AppColors.glassElevatedLightTop,
        surfaceTintColor: AppColors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: dark
                ? AppColors.glassRimDarkTop
                : AppColors.glassRimLightBottom,
            width: 0.9,
          ),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        tileColor: AppColors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        contentTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          height: 1.35,
        ),
        actionTextColor: accent,
        disabledActionTextColor: scheme.onSurfaceVariant,
        closeIconColor: scheme.onSurfaceVariant,
      ),
    );
  }
}
