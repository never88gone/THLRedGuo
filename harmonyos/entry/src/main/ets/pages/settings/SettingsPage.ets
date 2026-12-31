import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import common from '@ohos.app.ability.common';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { Constants } from '../../common/Constants';
import { LocalStore } from '../../core/store/LocalStore';
import { StorageHelper, formatStorageBytes } from '../../core/storage/StorageHelper';
import { WebDavSyncService } from '../../core/sync/WebDavSyncService';
import { getRuntimeVersionInfo } from '../../core/update/AppVersionInfo';
import { AppUpdateService } from '../../core/update/AppUpdateService';
import {
  PlaybackPreferences,
  DEFAULT_PLAYBACK_PREFERENCES,
  getFillStyleLabel,
  getQualityLabel,
  getSpeedLabel
} from '../../models/Preferences';
import { SettingsDisplaySection } from './components/SettingsDisplaySection';
import { SettingsPlaybackSection } from './components/SettingsPlaybackSection';
import { SettingsSourceSection } from './components/SettingsSourceSection';
import { SettingsStorageSection } from './components/SettingsStorageSection';
import { SettingsBackupSection } from './components/SettingsBackupSection';
import { SettingsPrivacySection } from './components/SettingsPrivacySection';
import { SettingsAboutSection } from './components/SettingsAboutSection';

@Entry
@Component
export struct SettingsPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('isIndexVisible') @Watch('onIndexVisibleChange') isIndexVisible: boolean = true;
  @StorageProp('webDavSyncVersion') @Watch('onWebDavSyncChange') webDavSyncVersion: number = 0;
  @State prefs: PlaybackPreferences = DEFAULT_PLAYBACK_PREFERENCES;
  @State storageSubtitle: string = '正在统计存储占用...';
  @State webDavStatus: string = '尚未配置 · 支持跨端加密云同步';
  @State appVersion: string = Constants.APP_VERSION;
  @State appBuild: string = Constants.APP_BUILD_NUMBER;

  private prefsListener = (next: PlaybackPreferences) => {
    this.prefs = next;
  };

  aboutToAppear(): void {
    this.syncState();
    LocalStore.getInstance().addPreferencesListener(this.prefsListener);
  }

  onPageShow(): void {
    this.syncState();
  }

  onIndexVisibleChange(): void {
    if (this.isIndexVisible) {
      this.syncState();
    }
  }

  onWebDavSyncChange(): void {
    this.refreshWebDavStatus();
  }

  aboutToDisappear(): void {
    LocalStore.getInstance().removePreferencesListener(this.prefsListener);
  }

  private syncState(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
    const verInfo = getRuntimeVersionInfo();
    this.appVersion = verInfo.versionName;
    this.appBuild = verInfo.buildNumber;
    const summary = StorageHelper.getSummary(LocalStore.getInstance().getContext());
    const usedTotal = summary.cacheBytes + summary.downloadsBytes;
    this.storageSubtitle = `已占用 ${formatStorageBytes(usedTotal)} · 机身可用 ${formatStorageBytes(summary.freeBytes)}`;
    this.refreshWebDavStatus();
  }

  private async refreshWebDavStatus(): Promise<void> {
    try {
      const state = await WebDavSyncService.getInstance().loadState();
      if (state.lastSyncMs > 0 || state.config.enabled) {
        this.webDavStatus = state.lastStatusText;
      } else if (state.config.username) {
        this.webDavStatus = `已配置账号 (${state.config.username})`;
      } else {
        this.webDavStatus = '尚未配置 · 支持跨端加密云同步';
      }
    } catch (_) {}
  }

  checkAppUpdate(): void {
    promptAction.showToast({ message: '正在检查新版本...' });
    AppUpdateService.getInstance().checkUpdate()
      .then((info) => {
        if (info.hasUpdate) {
          const targetUrl = info.primaryAsset ? info.primaryAsset.downloadUrl : info.htmlUrl;
          const notes = info.releaseNotes ? ('\n\n更新说明:\n' + info.releaseNotes.substring(0, 300)) : '';
          promptAction.showDialog({
            title: `发现新版本: ${info.title}`,
            message: `当前版本: v${info.currentVersion} (Build ${info.currentBuild})\n最新版本: v${info.remoteVersion} (Build ${info.remoteBuild})${notes}`,
            buttons: [
              { text: '前往下载', color: AppColors.hongguoRed },
              { text: '稍后再说', color: AppColors.textSecondary }
            ]
          }, (err, data) => {
            if (!err && data.index === 0) {
              const ctx = getContext(this) as common.UIAbilityContext;
              AppUpdateService.getInstance().openUpdateUrl(ctx, targetUrl);
            }
          });
        } else {
          promptAction.showToast({ message: `当前版本 v${info.currentVersion} (Build ${info.currentBuild}) 已是最新` });
        }
      })
      .catch(() => {
        promptAction.showToast({ message: '检查更新失败，请检查网络或稍后重试' });
      });
  }

  build() {
    Column() {
      Row() {
        Text('设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)

        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 8 })

      Scroll() {
        Column({ space: 16 }) {
          SettingsDisplaySection({
            displayMode: this.prefs.displayMode,
            themeMode: this.prefs.themeMode,
            onShowDisplayModePicker: () => router.pushUrl({ url: 'pages/settings/DisplayModePage' }),
            onShowThemePicker: () => router.pushUrl({ url: 'pages/settings/ThemeSettingsPage' })
          })

          SettingsPlaybackSection({
            autoAdvance: this.prefs.autoAdvance,
            selectedQuality: getQualityLabel(this.prefs.quality),
            selectedSpeed: getSpeedLabel(this.prefs.speed),
            fillStyleLabel: getFillStyleLabel(this.prefs.fillStyle),
            danmakuEnabled: this.prefs.danmaku,
            pictureInPicture: this.prefs.pictureInPicture,
            isTvMode: this.effectiveLayoutMode === 'tv',
            onOpenPlaybackSettings: () => {
              router.pushUrl({ url: 'pages/settings/PlaybackSettingsPage' });
            },
            onOpenFillStyleSettings: () => {
              router.pushUrl({ url: 'pages/settings/PlayerFillSettingsPage' });
            },
            onTogglePictureInPicture: (isOn: boolean) => {
              const next = LocalStore.getInstance().getPlaybackPreferences();
              next.pictureInPicture = isOn;
              next.sourceUpdatedAt = Date.now();
              this.prefs = next;
              LocalStore.getInstance().savePlaybackPreferences(next);
            }
          })

          SettingsSourceSection({
            onShowSourceSwitcher: () => router.pushUrl({ url: 'pages/settings/SourceSwitcherPage' }),
            onShowJsManagement: () => router.pushUrl({ url: 'pages/settings/JsSourcesPage' }),
            onRunDiagnostics: () => router.pushUrl({ url: 'pages/settings/SourceDiagnosticsPage' })
          })

          SettingsStorageSection({
            wifiOnlyDownload: this.prefs.wifiOnlyDownload,
            qualityLabel: getQualityLabel(this.prefs.quality),
            storageSubtitle: this.storageSubtitle,
            onOpenDownloadPreferences: () => router.pushUrl({ url: 'pages/settings/DownloadPreferencesPage' }),
            onShowDownloads: () => router.pushUrl({ url: 'pages/downloads/DownloadsPage', params: { showBack: true } }),
            onOpenStorageSettings: () => router.pushUrl({ url: 'pages/settings/StorageSettingsPage' })
          })

          SettingsBackupSection({
            webDavStatus: this.webDavStatus,
            onOpenWebDavSync: () => router.pushUrl({ url: 'pages/settings/WebDavSyncPage' }),
            onShowBackupDialog: () => router.pushUrl({ url: 'pages/settings/BackupSettingsPage' })
          })

          SettingsPrivacySection({
            onShowPrivacyLock: () => router.pushUrl({ url: 'pages/privacy/PrivacySettingsPage' })
          })

          SettingsAboutSection({
            appVersion: this.appVersion,
            appBuild: this.appBuild,
            onCheckUpdate: () => this.checkAppUpdate(),
            onShowReleaseNotes: () => router.pushUrl({ url: 'pages/about/ReleaseNotesPage' }),
            onShowAppIntro: () => router.pushUrl({ url: 'pages/about/AppIntroPage' }),
            onShowContact: () => router.pushUrl({ url: 'pages/about/ContactPage' }),
            onShowThirdParty: () => router.pushUrl({ url: 'pages/about/ThirdPartyPage' }),
            onShowDiary: () => router.pushUrl({ url: 'pages/about/PlaybackDiaryPage' }),
            onShowAbout: () => router.pushUrl({ url: 'pages/about/AboutPage' })
          })
        }
        .padding(AppDimensions.paddingMd)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
