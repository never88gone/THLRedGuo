import UIAbility from '@ohos.app.ability.UIAbility';
import window from '@ohos.window';
import hilog from '@ohos.hilog';
import Want from '@ohos.app.ability.Want';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import { Configuration } from '@ohos.app.ability.Configuration';
import { LocalStore } from '../core/store/LocalStore';
import { CatPawJsRuntime } from '../core/js/CatPawJsRuntime';
import { AccountService } from '../core/account/AccountService';
import { DownloadManager } from '../core/download/DownloadManager';
import { PrivacyLockService } from '../core/privacy/PrivacyLockService';
import { WebDavSyncService } from '../core/sync/WebDavSyncService';
import { LayoutConfig } from '../core/ui/LayoutConfig';
import { AppTheme } from '../core/ui/AppTheme';
import { AppColors } from '../common/AppColors';

const TAG = 'EntryAbility';
const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
    AppStorage.setOrCreate('isAppForeground', true);
    AppTheme.setAbilityContext(this.context);
    this.bootstrapServices();
  }

  private async bootstrapServices(): Promise<void> {
    await LocalStore.getInstance().init(this.context);
    await PrivacyLockService.getInstance().init();
    await CatPawJsRuntime.getInstance().init(this.context);
    await AccountService.getInstance().restoreSession();
    await DownloadManager.getInstance().init();
    await WebDavSyncService.getInstance().initialize();
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    AppTheme.onSystemConfigUpdate(newConfig.colorMode, prefs.themeMode);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageCreate');
    try {
      const windowClass = windowStage.getMainWindowSync();
      this.mainWindow = windowClass;
      PrivacyLockService.getInstance().setMainWindow(windowClass);
      AppTheme.setMainWindow(windowClass, this.context);
      AppTheme.apply(LocalStore.getInstance().getPlaybackPreferences().themeMode, true);
      this.syncWindowMetrics(windowClass);
      try {
        windowClass.on('windowSizeChange', (size: window.Size) => {
          const prefs = LocalStore.getInstance().getPlaybackPreferences();
          LayoutConfig.syncAppStorageLayout(prefs.displayMode, px2vp(size.width), px2vp(size.height));
          this.applyWindowDecorVisibility(windowClass);
        });
      } catch (_) {}
      try {
        windowClass.on('windowStatusChange', () => {
          this.applyWindowDecorVisibility(windowClass);
        });
      } catch (_) {}
      try {
        windowClass.setWindowLayoutFullScreen(true);
      } catch (_) {}
    } catch (_) {}

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      if (this.mainWindow) {
        this.applyWindowDecorVisibility(this.mainWindow);
      }
    });
  }

  private applyWindowDecorVisibility(windowClass: window.Window): void {
    try {
      if (typeof windowClass.setWindowDecorVisible === 'function') {
        windowClass.setWindowDecorVisible(false);
      }
    } catch (_) {}
  }

  private syncWindowMetrics(windowClass: window.Window): void {
    try {
      const props = windowClass.getWindowProperties();
      const wVp = px2vp(props.windowRect.width);
      const hVp = px2vp(props.windowRect.height);
      const prefs = LocalStore.getInstance().getPlaybackPreferences();
      LayoutConfig.syncAppStorageLayout(prefs.displayMode, wVp, hVp);
    } catch (_) {
      LayoutConfig.syncAppStorageLayout('自动识别设备');
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
    if (this.mainWindow) {
      try {
        this.mainWindow.off('windowSizeChange');
      } catch (_) {}
      try {
        this.mainWindow.off('windowStatusChange');
      } catch (_) {}
      this.mainWindow = null;
    }
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
    AppStorage.setOrCreate('isAppForeground', true);
    if (this.mainWindow) {
      this.applyWindowDecorVisibility(this.mainWindow);
    }
    WebDavSyncService.getInstance().onAppForeground();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
    AppStorage.setOrCreate('isAppForeground', false);
    PrivacyLockService.getInstance().handleAppBackground();
  }
}
