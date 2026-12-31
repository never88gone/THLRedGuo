import deviceInfo from '@ohos.deviceInfo';

export type EffectiveLayoutMode = 'mobile' | 'desktop' | 'tv';

export const DISPLAY_MODE_AUTO: string = '自动识别设备';
export const DISPLAY_MODE_MOBILE: string = '手机竖屏版';
export const DISPLAY_MODE_DESKTOP: string = '电脑 / 平板宽屏版';
export const DISPLAY_MODE_TV: string = '电视大屏 / 遥控器版';

export class LayoutConfig {
  public static normalizeDisplayMode(raw: string): string {
    if (raw === DISPLAY_MODE_MOBILE || raw === DISPLAY_MODE_DESKTOP || raw === DISPLAY_MODE_TV) {
      return raw;
    }
    if (raw === '手机 / 电脑标准版') {
      return DISPLAY_MODE_AUTO;
    }
    return DISPLAY_MODE_AUTO;
  }

  public static resolveEffectiveMode(displayMode: string, windowWidthVp: number): EffectiveLayoutMode {
    const mode = LayoutConfig.normalizeDisplayMode(displayMode);
    if (mode === DISPLAY_MODE_MOBILE) {
      return 'mobile';
    }
    if (mode === DISPLAY_MODE_DESKTOP) {
      return 'desktop';
    }
    if (mode === DISPLAY_MODE_TV) {
      return 'tv';
    }
    const devType = String(deviceInfo.deviceType || '').toLowerCase();
    if (devType === 'tv') {
      return 'tv';
    }
    if (devType === '2in1' || devType === 'tablet' || windowWidthVp >= 680) {
      return 'desktop';
    }
    return 'mobile';
  }

  public static syncAppStorageLayout(displayMode: string, widthVp?: number, heightVp?: number): EffectiveLayoutMode {
    const curW = widthVp && widthVp > 0 ? widthVp : (AppStorage.get<number>('windowWidthVp') || 390);
    if (widthVp && widthVp > 0) {
      AppStorage.setOrCreate<number>('windowWidthVp', widthVp);
    }
    if (heightVp && heightVp > 0) {
      AppStorage.setOrCreate<number>('windowHeightVp', heightVp);
    }
    const effective = LayoutConfig.resolveEffectiveMode(displayMode, curW);
    AppStorage.setOrCreate<string>('effectiveLayoutMode', effective);
    return effective;
  }

  public static isWideViewport(effectiveMode: string, windowWidthVp: number): boolean {
    if (effectiveMode === 'mobile') {
      return windowWidthVp >= 840;
    }
    return effectiveMode === 'desktop' || effectiveMode === 'tv' || windowWidthVp >= 680;
  }

  public static getDeviceType(): string {
    return String(deviceInfo.deviceType || '').toLowerCase();
  }

  public static isNativeTabletOrDesktopDevice(): boolean {
    const devType = String(deviceInfo.deviceType || '').toLowerCase();
    return devType === 'tablet' || devType === '2in1' || devType === 'tv';
  }

  public static isTabletOrDesktopDevice(windowWidthVp: number = 0): boolean {
    return LayoutConfig.isNativeTabletOrDesktopDevice() || windowWidthVp >= 680;
  }

  public static getHomeColumns(effectiveMode: string, windowWidthVp: number): number {
    const w = windowWidthVp > 0 ? windowWidthVp : 390;
    if (effectiveMode === 'mobile') {
      return w >= 560 ? 4 : 3;
    }
    if (effectiveMode === 'tv') {
      if (w >= 1150) return 6;
      if (w >= 850) return 5;
      if (w >= 600) return 4;
      return 3;
    }
    if (w >= 1220) return 6;
    if (w >= 960) return 5;
    if (w >= 680) return 4;
    return 3;
  }

  public static getAccountColumns(effectiveMode: string, windowWidthVp: number): number {
    const w = windowWidthVp > 0 ? windowWidthVp : 390;
    if (effectiveMode === 'mobile') {
      return w >= 560 ? 4 : 3;
    }
    if (w >= 1220) return 6;
    if (w >= 960) return 5;
    if (w >= 680) return 4;
    return 3;
  }

  public static getColumnsTemplate(cols: number): string {
    const parts: string[] = [];
    const safeCols = Math.max(2, cols);
    for (let i = 0; i < safeCols; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }
}
