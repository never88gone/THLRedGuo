import window from '@ohos.window';
import common from '@ohos.app.ability.common';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { AppColors } from '../../common/AppColors';

export const THEME_DARK: string = '深色模式';
export const THEME_LIGHT: string = '浅色模式';
export const THEME_SYSTEM: string = '跟随系统深浅色';
export const THEME_BRAND: string = '红果品牌红主题';

export class AppTheme {
  private static systemColorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  private static mainWindow: window.Window | null = null;
  private static abilityContext: common.UIAbilityContext | null = null;
  private static currentApplied: string = '';
  private static lastSetColorMode: number = -999;
  private static isApplying: boolean = false;

  private static normalizeColorMode(colorMode: ConfigurationConstant.ColorMode | undefined): ConfigurationConstant.ColorMode {
    if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT ||
      colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      return colorMode;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  public static setMainWindow(win: window.Window | null, ctx?: common.UIAbilityContext): void {
    AppTheme.mainWindow = win;
    if (ctx) {
      AppTheme.abilityContext = ctx;
      if (ctx.config && ctx.config.colorMode !== undefined) {
        AppTheme.systemColorMode = AppTheme.normalizeColorMode(ctx.config.colorMode);
      }
    }
  }

  public static setAbilityContext(ctx: common.UIAbilityContext): void {
    AppTheme.abilityContext = ctx;
    if (ctx.config && ctx.config.colorMode !== undefined) {
      AppTheme.systemColorMode = AppTheme.normalizeColorMode(ctx.config.colorMode);
    }
  }

  public static onSystemConfigUpdate(colorMode: ConfigurationConstant.ColorMode | undefined, themeMode: string): void {
    if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT ||
      colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      AppTheme.systemColorMode = colorMode;
    }
    if (themeMode === THEME_SYSTEM) {
      AppTheme.apply(themeMode, false, false);
    }
  }

  public static isLightActive(themeMode: string): boolean {
    if (themeMode === THEME_LIGHT) {
      return true;
    }
    if (themeMode === THEME_SYSTEM) {
      return AppTheme.systemColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    return false;
  }

  public static apply(themeMode: string, force: boolean = false, syncSystemColorMode: boolean = true): void {
    if (AppTheme.isApplying) {
      return;
    }
    const mode = themeMode || THEME_DARK;
    const isLight = AppTheme.isLightActive(mode);
    const resolvedKey = mode === THEME_SYSTEM ? (isLight ? 'system_light' : 'system_dark') : mode;
    if (!force && AppTheme.currentApplied === resolvedKey) {
      return;
    }
    AppTheme.isApplying = true;
    AppTheme.currentApplied = resolvedKey;

    if (isLight) {
      AppColors.bgDark = '#F4F5F7';
      AppColors.bgCard = '#FFFFFF';
      AppColors.bgCardHover = '#EAECEF';
      AppColors.bgElevated = '#FFFFFF';
      AppColors.bgDialog = '#FFFFFF';
      AppColors.darkSurfaceHighest70 = 'rgba(0, 0, 0, 0.06)';
      AppColors.bottomNavBg = '#F7FFFFFF';
      AppColors.bottomNavBorder = 'rgba(0, 0, 0, 0.08)';
      AppColors.textPrimary = '#18181B';
      AppColors.textSecondary = '#52525B';
      AppColors.textSecondaryDark = '#71717A';
      AppColors.textMuted = '#9CA3AF';
      AppColors.textDisabled = '#D4D4D8';
      AppColors.divider = '#1A000000';
      AppColors.hongguoRed = '#E80E21';
      AppColors.hongguoRedLight = '#FF3647';
      AppColors.hongguoRedDark = '#C40818';
      AppColors.hongguoOrange = '#C40C1E';
    } else if (mode === THEME_BRAND) {
      AppColors.bgDark = '#1A090D';
      AppColors.bgCard = '#291016';
      AppColors.bgCardHover = '#38161E';
      AppColors.bgElevated = '#30131A';
      AppColors.bgDialog = '#291016';
      AppColors.darkSurfaceHighest70 = 'rgba(72, 24, 34, 0.80)';
      AppColors.bottomNavBg = '#F515070A';
      AppColors.bottomNavBorder = 'rgba(255, 110, 128, 0.22)';
      AppColors.textPrimary = '#FFF5F6';
      AppColors.textSecondary = '#D9A7B0';
      AppColors.textSecondaryDark = '#C78E98';
      AppColors.textMuted = '#88FFD8DF';
      AppColors.textDisabled = '#44FFD8DF';
      AppColors.divider = 'rgba(255, 120, 140, 0.16)';
      AppColors.hongguoRed = '#FF1F38';
      AppColors.hongguoRedLight = '#FF4D64';
      AppColors.hongguoRedDark = '#D90922';
      AppColors.hongguoOrange = '#FF5232';
    } else {
      AppColors.bgDark = '#161619';
      AppColors.bgCard = '#1C1C21';
      AppColors.bgCardHover = '#24242A';
      AppColors.bgElevated = '#24242A';
      AppColors.bgDialog = '#1C1C21';
      AppColors.darkSurfaceHighest70 = 'rgba(43, 43, 49, 0.70)';
      AppColors.bottomNavBg = '#F5131316';
      AppColors.bottomNavBorder = 'rgba(255, 255, 255, 0.12)';
      AppColors.textPrimary = '#F5F5F7';
      AppColors.textSecondary = '#A1A1AA';
      AppColors.textSecondaryDark = '#A1A1AA';
      AppColors.textMuted = '#66FFFFFF';
      AppColors.textDisabled = '#33FFFFFF';
      AppColors.divider = '#1FFFFFFF';
      AppColors.hongguoRed = '#F50F23';
      AppColors.hongguoRedLight = '#FF3647';
      AppColors.hongguoRedDark = '#E30B1E';
      AppColors.hongguoOrange = '#C9081A';
    }

    try {
      if (syncSystemColorMode && AppTheme.abilityContext) {
        const targetColorMode = mode === THEME_SYSTEM
          ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
          : (isLight ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
        if (AppTheme.lastSetColorMode !== targetColorMode) {
          AppTheme.lastSetColorMode = targetColorMode;
          AppTheme.abilityContext.getApplicationContext().setColorMode(targetColorMode);
        }
      }
    } catch (_) {}

    try {
      if (AppTheme.mainWindow) {
        AppTheme.mainWindow.setWindowSystemBarProperties({
          statusBarColor: AppColors.transparent,
          navigationBarColor: AppColors.transparent,
          statusBarContentColor: isLight ? '#18181B' : '#FFFFFF',
          navigationBarContentColor: isLight ? '#18181B' : '#FFFFFF'
        }).catch(() => {});
      }
    } catch (_) {}

    AppStorage.setOrCreate<boolean>('isLightTheme', isLight);
    AppStorage.setOrCreate<string>('activeThemeMode', mode);
    const nextVer = (AppStorage.get<number>('themeVersion') || 0) + 1;
    AppStorage.setOrCreate<number>('themeVersion', nextVer);
    AppTheme.isApplying = false;
  }
}
