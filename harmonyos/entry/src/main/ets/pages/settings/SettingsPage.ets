import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import common from '@ohos.app.ability.common';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { Constants } from '../../common/Constants';
import { LocalStore } from '../../core/store/LocalStore';
import {
  DISPLAY_MODE_AUTO,
  DISPLAY_MODE_MOBILE,
  DISPLAY_MODE_DESKTOP,
  DISPLAY_MODE_TV,
  LayoutConfig
} from '../../core/ui/LayoutConfig';
import {
  AppTheme,
  THEME_DARK,
  THEME_LIGHT,
  THEME_SYSTEM,
  THEME_BRAND
} from '../../core/ui/AppTheme';
import { StorageHelper, formatStorageBytes } from '../../core/storage/StorageHelper';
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
  @State prefs: PlaybackPreferences = DEFAULT_PLAYBACK_PREFERENCES;
  @State storageSubtitle: string = '正在统计存储占用...';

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

  aboutToDisappear(): void {
    LocalStore.getInstance().removePreferencesListener(this.prefsListener);
  }

  private syncState(): void {
    this.prefs = LocalStore.getInstance().getPlaybackPreferences();
    const summary = StorageHelper.getSummary(LocalStore.getInstance().getContext());
    const usedTotal = summary.cacheBytes + summary.downloadsBytes;
    this.storageSubtitle = `已占用 ${formatStorageBytes(usedTotal)} · 机身可用 ${formatStorageBytes(summary.freeBytes)}`;
  }

  private async updateFlag(field: string, value: boolean): Promise<void> {
    const next = LocalStore.getInstance().getPlaybackPreferences();
    if (field === 'autoAdvance') next.autoAdvance = value;
    if (field === 'pictureInPicture') next.pictureInPicture = value;
    if (field === 'danmaku') next.danmaku = value;
    if (field === 'hardwareDecode') next.hardwareDecode = value;
    if (field === 'backgroundAudio') next.backgroundAudio = value;
    if (field === 'wifiOnlyDownload') next.wifiOnlyDownload = value;
    if (field === 'verticalEpisodeSwipe') next.verticalEpisodeSwipe = value;
    if (field === 'quietEpisodeAdvance') next.quietEpisodeAdvance = value;
    next.sourceUpdatedAt = Date.now();
    this.prefs = next;
    await LocalStore.getInstance().savePlaybackPreferences(next);
  }

  private async updateTextPref(field: string, value: string): Promise<void> {
    const next = LocalStore.getInstance().getPlaybackPreferences();
    if (field === 'displayMode') next.displayMode = value;
    if (field === 'themeMode') next.themeMode = value;
    next.sourceUpdatedAt = Date.now();
    this.prefs = next;
    await LocalStore.getInstance().savePlaybackPreferences(next);
  }

  showDisplayModePicker(): void {
    promptAction.showActionMenu({
      title: '切换页面显示模式',
      buttons: [
        { text: '自动识别设备 (推荐)', color: AppColors.textPrimary },
        { text: '手机竖屏版', color: AppColors.textPrimary },
        { text: '电脑 / 平板宽屏版', color: AppColors.textPrimary },
        { text: '电视大屏 / 遥控器版', color: AppColors.textPrimary }
      ]
    }, (err, data) => {
      if (!err) {
        const modes = [DISPLAY_MODE_AUTO, DISPLAY_MODE_MOBILE, DISPLAY_MODE_DESKTOP, DISPLAY_MODE_TV];
        this.updateTextPref('displayMode', modes[data.index]);
        LayoutConfig.syncAppStorageLayout(modes[data.index]);
        promptAction.showToast({ message: `页面模式已切换: ${modes[data.index]}` });
      }
    });
  }

  showThemePicker(): void {
    promptAction.showActionMenu({
      title: '外观与色彩主题',
      buttons: [
        { text: '浅色模式 (明亮清新)', color: AppColors.textPrimary },
        { text: '深色模式 (暗黑质感)', color: AppColors.textPrimary },
        { text: '跟随系统深浅色', color: AppColors.textPrimary },
        { text: '红果品牌红主题', color: AppColors.hongguoRed }
      ]
    }, async (err, data) => {
      if (!err) {
        const themes = [THEME_LIGHT, THEME_DARK, THEME_SYSTEM, THEME_BRAND];
        const chosen = themes[data.index] || THEME_DARK;
        await this.updateTextPref('themeMode', chosen);
        AppTheme.apply(chosen, true);
        promptAction.showToast({ message: `主题已应用: ${chosen}` });
      }
    });
  }

  clearHistoryData(): void {
    promptAction.showDialog({
      title: '清除历史数据',
      message: '确定要清除所有本地播放进度与搜索历史吗？',
      buttons: [
        { text: '取消', color: AppColors.textSecondary },
        { text: '确认清除', color: AppColors.hongguoRed }
      ]
    }, (err, data) => {
      if (!err && data.index === 1) {
        LocalStore.getInstance().clearAllHistory();
        promptAction.showToast({ message: '本地历史记录已清空' });
      }
    });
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
            onShowDisplayModePicker: () => this.showDisplayModePicker(),
            onShowThemePicker: () => this.showThemePicker()
          })

          SettingsPlaybackSection({
            autoAdvance: this.prefs.autoAdvance,
            selectedQuality: getQualityLabel(this.prefs.quality),
            selectedSpeed: getSpeedLabel(this.prefs.speed),
            fillStyleLabel: getFillStyleLabel(this.prefs.fillStyle),
            danmakuEnabled: this.prefs.danmaku,
            backgroundAudio: this.prefs.backgroundAudio,
            hardwareDecode: this.prefs.hardwareDecode,
            onOpenPlaybackSettings: () => {
              router.pushUrl({ url: 'pages/settings/PlaybackSettingsPage' });
            },
            onOpenFillStyleSettings: () => {
              router.pushUrl({ url: 'pages/settings/PlayerFillSettingsPage' });
            },
            onToggleAutoAdvance: (isOn: boolean) => this.updateFlag('autoAdvance', isOn),
            onToggleDanmaku: (isOn: boolean) => this.updateFlag('danmaku', isOn),
            onToggleBackgroundAudio: (isOn: boolean) => this.updateFlag('backgroundAudio', isOn),
            onToggleHardwareDecode: (isOn: boolean) => this.updateFlag('hardwareDecode', isOn)
          })

          SettingsSourceSection({
            onShowSourceSwitcher: () => router.pushUrl({ url: 'pages/settings/SourceSwitcherPage' }),
            onShowJsManagement: () => router.pushUrl({ url: 'pages/settings/JsSourcesPage' }),
            onRunDiagnostics: () => router.pushUrl({ url: 'pages/settings/SourceDiagnosticsPage' })
          })

          SettingsStorageSection({
            wifiOnlyDownload: this.prefs.wifiOnlyDownload,
            storageSubtitle: this.storageSubtitle,
            onToggleWifiOnly: (isOn: boolean) => this.updateFlag('wifiOnlyDownload', isOn),
            onShowDownloads: () => router.pushUrl({ url: 'pages/downloads/DownloadsPage', params: { showBack: true } }),
            onOpenStorageSettings: () => router.pushUrl({ url: 'pages/settings/StorageSettingsPage' })
          })

          SettingsBackupSection({
            onShowBackupDialog: () => router.pushUrl({ url: 'pages/settings/BackupSettingsPage' })
          })

          SettingsPrivacySection({
            onShowPrivacyLock: () => router.pushUrl({ url: 'pages/privacy/PrivacySettingsPage' }),
            onClearHistory: () => this.clearHistoryData()
          })

          SettingsAboutSection({
            appVersion: Constants.APP_VERSION,
            appBuild: Constants.APP_BUILD_NUMBER,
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
