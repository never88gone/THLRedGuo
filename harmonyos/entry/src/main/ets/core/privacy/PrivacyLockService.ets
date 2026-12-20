import cryptoFramework from '@ohos.security.cryptoFramework';
import window from '@ohos.window';
import util from '@ohos.util';
import { Constants } from '../../common/Constants';
import { LocalStore } from '../store/LocalStore';

export interface PrivacyLockConfig {
  enabled: boolean;
  pinHash: string;
  hideInRecents: boolean;
  lockOnBackground: boolean;
}

const DEFAULT_PRIVACY_CONFIG: PrivacyLockConfig = {
  enabled: false,
  pinHash: '',
  hideInRecents: true,
  lockOnBackground: true
};

const PIN_SALT: string = 'thl_redlook_harmony_pin_v1:';

export class PrivacyLockService {
  private static instance: PrivacyLockService;
  private config: PrivacyLockConfig = {
    enabled: false,
    pinHash: '',
    hideInRecents: true,
    lockOnBackground: true
  };
  private mainWindow: window.Window | null = null;
  private loaded: boolean = false;

  public static getInstance(): PrivacyLockService {
    if (!PrivacyLockService.instance) {
      PrivacyLockService.instance = new PrivacyLockService();
    }
    return PrivacyLockService.instance;
  }

  public setMainWindow(win: window.Window | null): void {
    this.mainWindow = win;
    if (this.loaded) {
      this.applyWindowPrivacyMode();
    }
  }

  public getMainWindow(): window.Window | null {
    return this.mainWindow;
  }

  public async init(): Promise<PrivacyLockConfig> {
    const raw = await LocalStore.getInstance().getString(Constants.KEY_PRIVACY_LOCK_CONFIG, '');
    if (raw) {
      try {
        const parsed = JSON.parse(raw) as Partial<PrivacyLockConfig>;
        this.config = {
          enabled: Boolean(parsed.enabled) && Boolean(parsed.pinHash),
          pinHash: String(parsed.pinHash || ''),
          hideInRecents: parsed.hideInRecents !== undefined ? Boolean(parsed.hideInRecents) : true,
          lockOnBackground: parsed.lockOnBackground !== undefined ? Boolean(parsed.lockOnBackground) : true
        };
      } catch {
        this.config = {
          enabled: DEFAULT_PRIVACY_CONFIG.enabled,
          pinHash: DEFAULT_PRIVACY_CONFIG.pinHash,
          hideInRecents: DEFAULT_PRIVACY_CONFIG.hideInRecents,
          lockOnBackground: DEFAULT_PRIVACY_CONFIG.lockOnBackground
        };
      }
    }
    this.loaded = true;
    AppStorage.setOrCreate<boolean>('isPrivacyLocked', this.isLockActive());
    AppStorage.setOrCreate<boolean>('hideInRecentsEnabled', this.config.enabled && this.config.hideInRecents);
    await this.applyWindowPrivacyMode();
    return this.getConfig();
  }

  public getConfig(): PrivacyLockConfig {
    return {
      enabled: this.config.enabled,
      pinHash: this.config.pinHash,
      hideInRecents: this.config.hideInRecents,
      lockOnBackground: this.config.lockOnBackground
    };
  }

  public isLockActive(): boolean {
    return this.config.enabled && this.config.pinHash.length > 0;
  }

  public async hashPin(pin: string): Promise<string> {
    const md = cryptoFramework.createMd('SHA256');
    const bytes = new util.TextEncoder().encodeInto(PIN_SALT + pin);
    await md.update({ data: bytes });
    const digest = await md.digest();
    let hex = '';
    for (let i = 0; i < digest.data.length; i++) {
      hex += digest.data[i].toString(16).padStart(2, '0');
    }
    return hex;
  }

  public async setPinAndEnable(pin: string): Promise<void> {
    const clean = pin.trim();
    const hash = await this.hashPin(clean);
    this.config.pinHash = hash;
    this.config.enabled = true;
    await this.saveConfig();
    AppStorage.setOrCreate<boolean>('isPrivacyLocked', false);
  }

  public async verifyPin(pin: string): Promise<boolean> {
    if (!this.config.pinHash) return false;
    const hash = await this.hashPin(pin.trim());
    return hash === this.config.pinHash;
  }

  public async unlockWithPin(pin: string): Promise<boolean> {
    const ok = await this.verifyPin(pin);
    if (ok) {
      AppStorage.setOrCreate<boolean>('isPrivacyLocked', false);
    }
    return ok;
  }

  public async disableLock(): Promise<void> {
    this.config.enabled = false;
    this.config.pinHash = '';
    await this.saveConfig();
    AppStorage.setOrCreate<boolean>('isPrivacyLocked', false);
  }

  public async updateOptions(hideInRecents: boolean, lockOnBackground: boolean): Promise<void> {
    this.config.hideInRecents = hideInRecents;
    this.config.lockOnBackground = lockOnBackground;
    await this.saveConfig();
  }

  public handleAppBackground(): void {
    if (this.isLockActive() && this.config.lockOnBackground) {
      AppStorage.setOrCreate<boolean>('isPrivacyLocked', true);
    }
  }

  public async applyWindowPrivacyMode(): Promise<void> {
    const shouldHide = this.config.enabled && this.config.hideInRecents;
    AppStorage.setOrCreate<boolean>('hideInRecentsEnabled', shouldHide);
    if (!this.mainWindow) return;
    try {
      await this.mainWindow.setWindowPrivacyMode(shouldHide);
    } catch (_) {}
  }

  private async saveConfig(): Promise<void> {
    await LocalStore.getInstance().putString(Constants.KEY_PRIVACY_LOCK_CONFIG, JSON.stringify(this.config));
    await this.applyWindowPrivacyMode();
  }
}
