import http from '@ohos.net.http';
import hilog from '@ohos.hilog';
import promptAction from '@ohos.promptAction';
import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import pasteboard from '@ohos.pasteboard';
import { AppColors } from '../../common/AppColors';
import { Constants } from '../../common/Constants';
import { LocalStore } from '../store/LocalStore';
import { getRuntimeVersionInfo } from './AppVersionInfo';

const TAG = 'AppUpdateService';
const DOMAIN = 0x0000;
const AUTO_CHECK_INTERVAL_MS: number = 24 * 60 * 60 * 1000;

export interface UpdateAsset {
  name: string;
  downloadUrl: string;
  sizeBytes: number;
  buildNumber: string;
  isSigned: boolean;
  description: string;
}

export interface AppUpdateInfo {
  currentVersion: string;
  currentBuild: string;
  remoteVersion: string;
  remoteBuild: string;
  remoteTagName: string;
  updateKey: string;
  buildSource: string;
  title: string;
  releaseNotes: string;
  htmlUrl: string;
  publishedAt: string;
  hasUpdate: boolean;
  primaryAsset?: UpdateAsset;
  availableAssets: UpdateAsset[];
  checksumAsset?: UpdateAsset;
  sha256: string;
}

export class AppUpdateService {
  private static instance: AppUpdateService;
  static readonly GITHUB_RELEASES_API = 'https://api.github.com/repos/never88gone/THLRedGuo/releases/latest';
  static readonly GITHUB_RELEASES_LIST_API = 'https://api.github.com/repos/never88gone/THLRedGuo/releases?per_page=10';
  private startupCheckTriggered: boolean = false;
  private activeCheckPromise: Promise<AppUpdateInfo> | null = null;

  public static getInstance(): AppUpdateService {
    if (!AppUpdateService.instance) {
      AppUpdateService.instance = new AppUpdateService();
    }
    return AppUpdateService.instance;
  }

  public async checkUpdate(overrideCurrentVersion?: string, overrideCurrentBuild?: string): Promise<AppUpdateInfo> {
    if (this.activeCheckPromise !== null && !overrideCurrentVersion && !overrideCurrentBuild) {
      return await this.activeCheckPromise;
    }
    const task = this.performCheckUpdate(overrideCurrentVersion, overrideCurrentBuild);
    if (!overrideCurrentVersion && !overrideCurrentBuild) {
      this.activeCheckPromise = task;
    }
    try {
      return await task;
    } finally {
      if (this.activeCheckPromise === task) {
        this.activeCheckPromise = null;
      }
    }
  }

  private async performCheckUpdate(overrideCurrentVersion?: string, overrideCurrentBuild?: string): Promise<AppUpdateInfo> {
    const runtimeInfo = getRuntimeVersionInfo();
    const curVer = overrideCurrentVersion || runtimeInfo.versionName || Constants.APP_VERSION || '1.0.0';
    const curBuild = overrideCurrentBuild || runtimeInfo.buildNumber || Constants.APP_BUILD_NUMBER || '';

    const rawJson = await this.fetchLatestReleaseJson(curVer);
    const info = this.parseReleaseJson(rawJson, curVer, curBuild);
    if (info.hasUpdate && info.primaryAsset && info.checksumAsset) {
      info.sha256 = await this.fetchSha256ForAsset(info.primaryAsset.name, info.checksumAsset.downloadUrl);
    }
    return info;
  }

  private async fetchLatestReleaseJson(curVer: string): Promise<Record<string, Object>> {
    const cleanVer = this.cleanVersion(curVer);
    const candidates: string[] = [AppUpdateService.GITHUB_RELEASES_API];
    if (cleanVer) {
      candidates.push(`https://api.github.com/repos/never88gone/THLRedGuo/releases/tags/v${cleanVer}`);
    }
    candidates.push(AppUpdateService.GITHUB_RELEASES_LIST_API);

    let lastError = '未找到 GitHub 发布信息';
    for (let i = 0; i < candidates.length; i++) {
      const url = candidates[i];
      const req = http.createHttp();
      try {
        const response = await req.request(url, {
          method: http.RequestMethod.GET,
          header: {
            'Accept': 'application/vnd.github.v3+json',
            'User-Agent': `THLRedGuo-UpdateChecker/${curVer}`
          },
          readTimeout: 12000,
          connectTimeout: 8000
        });

        if (response.responseCode === 200) {
          const decoded = (typeof response.result === 'string'
            ? JSON.parse(response.result)
            : response.result) as Object;
          if (Array.isArray(decoded)) {
            const list = decoded as Array<Record<string, Object>>;
            for (let j = 0; j < list.length; j++) {
              const entry = list[j];
              if (entry && entry['draft'] !== true && entry['prerelease'] !== true) {
                return entry;
              }
            }
            lastError = '未找到有效的正式发布记录';
            continue;
          }
          if (decoded && typeof decoded === 'object') {
            return decoded as Record<string, Object>;
          }
          lastError = 'GitHub 返回数据格式异常';
          continue;
        }

        if (response.responseCode === 403 || response.responseCode === 429) {
          const headersObj = (response.header || {}) as Record<string, Object>;
          const remaining = this.readHeaderCaseInsensitive(headersObj, 'x-ratelimit-remaining');
          const resetRaw = this.readHeaderCaseInsensitive(headersObj, 'x-ratelimit-reset');
          if (remaining === '0' || response.responseCode === 429) {
            const resetHint = this.formatRateLimitReset(resetRaw);
            throw new Error(resetHint ? `GitHub API 请求过于频繁，请于 ${resetHint} 后重试` : 'GitHub API 请求过于频繁，请稍后再试');
          }
        }

        lastError = `GitHub API 请求失败 (HTTP ${response.responseCode})`;
        if (response.responseCode !== 404) {
          throw new Error(lastError);
        }
      } catch (e) {
        if (e instanceof Error && (e.message.indexOf('请求过于频繁') >= 0 || e.message.indexOf('HTTP ') >= 0)) {
          throw e;
        }
        lastError = e instanceof Error ? e.message : '网络请求失败';
      } finally {
        try {
          req.destroy();
        } catch (_) {}
      }
    }
    throw new Error(lastError);
  }

  private readHeaderCaseInsensitive(headers: Record<string, Object>, targetKey: string): string {
    const keys = Object.keys(headers);
    const target = targetKey.toLowerCase();
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === target) {
        return String(headers[keys[i]] || '').trim();
      }
    }
    return '';
  }

  private formatRateLimitReset(resetRaw: string): string {
    const epochSec = parseInt(resetRaw, 10);
    if (isNaN(epochSec) || epochSec <= 0) return '';
    const d = new Date(epochSec * 1000);
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    return `${hh}:${mm}`;
  }

  private async fetchSha256ForAsset(assetName: string, checksumUrl: string): Promise<string> {
    if (!this.isHttpUrl(checksumUrl)) return '';
    const req = http.createHttp();
    try {
      const resp = await req.request(checksumUrl, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': 'THLRedGuo-UpdateChecker' },
        readTimeout: 8000,
        connectTimeout: 6000
      });
      if (resp.responseCode !== 200 || typeof resp.result !== 'string') return '';
      return this.parseSha256FromSums(resp.result, assetName);
    } catch (_) {
      return '';
    } finally {
      try {
        req.destroy();
      } catch (_) {}
    }
  }

  public parseSha256FromSums(sumsText: string, assetName: string): string {
    const lines = sumsText.split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      if (!line) continue;
      const match = /^([0-9a-fA-F]{64})\s+\*?(.+)$/.exec(line);
      if (!match) continue;
      const hash = match[1].toLowerCase();
      const name = match[2].trim();
      if (name === assetName || name.endsWith(`/${assetName}`)) {
        return hash;
      }
    }
    return '';
  }

  public extractBuildNumberFromAssetName(name: string): string {
    const plusMatch = /\+(\d{6,})(?:[-._]|$)/.exec(name);
    if (plusMatch && plusMatch[1]) {
      return plusMatch[1];
    }
    const nineDigitMatch = /(?:^|[-_.])(\d{9})(?:[-._]|$)/.exec(name);
    if (nineDigitMatch && nineDigitMatch[1]) {
      return nineDigitMatch[1];
    }
    return '';
  }

  parseReleaseJson(json: Record<string, Object>, curVer: string, curBuild: string): AppUpdateInfo {
    const tagName = String(json['tag_name'] || '').trim();
    const title = String(json['name'] || tagName).trim();
    const body = String(json['body'] || '').trim();
    const htmlUrl = String(json['html_url'] || 'https://github.com/never88gone/THLRedGuo/releases').trim();
    const publishedAt = String(json['published_at'] || '').trim();

    const remoteVersion = this.cleanVersion(tagName);
    const rawAssets = (json['assets'] as Array<Record<string, Object>>) || [];
    const hapAssets: UpdateAsset[] = [];
    let checksumAsset: UpdateAsset | undefined = undefined;

    for (let i = 0; i < rawAssets.length; i++) {
      const item = rawAssets[i];
      if (!item) continue;
      const name = String(item['name'] || '').trim();
      const downloadUrl = String(item['browser_download_url'] || '').trim();
      const sizeBytes = Number(item['size'] || 0);
      if (!name || !downloadUrl) continue;

      if (name.toUpperCase() === 'SHA256SUMS.TXT') {
        checksumAsset = {
          name: name,
          downloadUrl: downloadUrl,
          sizeBytes: sizeBytes,
          buildNumber: '',
          isSigned: false,
          description: '完整性校验文件'
        };
        continue;
      }

      if (name.toLowerCase().endsWith('.hap')) {
        const lower = name.toLowerCase();
        const isSigned = lower.indexOf('unsigned') < 0;
        hapAssets.push({
          name: name,
          downloadUrl: downloadUrl,
          sizeBytes: sizeBytes,
          buildNumber: this.extractBuildNumberFromAssetName(name),
          isSigned: isSigned,
          description: isSigned ? 'HarmonyOS 已签名安装包 (.hap)' : 'HarmonyOS 未签名安装包 (.hap)'
        });
      }
    }

    hapAssets.sort((a: UpdateAsset, b: UpdateAsset) => {
      const ba = parseInt(a.buildNumber || '0', 10) || 0;
      const bb = parseInt(b.buildNumber || '0', 10) || 0;
      if (bb !== ba) return bb - ba;
      if (a.isSigned !== b.isSigned) return a.isSigned ? -1 : 1;
      return a.name.localeCompare(b.name);
    });

    const primaryAsset = hapAssets.length > 0 ? hapAssets[0] : undefined;
    let assetBuild = primaryAsset && primaryAsset.buildNumber ? primaryAsset.buildNumber : '';
    if (!assetBuild) {
      for (let i = 0; i < hapAssets.length; i++) {
        if (hapAssets[i].buildNumber) {
          assetBuild = hapAssets[i].buildNumber;
          break;
        }
      }
    }

    let remoteBuild = assetBuild;
    let buildSource = assetBuild ? 'asset' : '';
    if (!remoteBuild) {
      remoteBuild = this.extractBuildNumber(title, tagName, body);
      buildSource = remoteBuild ? 'release' : '';
    }

    const hasUpdate = this.isNewerVersion(curVer, curBuild, remoteVersion, remoteBuild);
    const updateKey = remoteBuild ? `${remoteVersion}+${remoteBuild}` : remoteVersion;

    return {
      currentVersion: curVer,
      currentBuild: curBuild,
      remoteVersion: remoteVersion,
      remoteBuild: remoteBuild,
      remoteTagName: tagName,
      updateKey: updateKey,
      buildSource: buildSource,
      title: title,
      releaseNotes: body,
      htmlUrl: htmlUrl,
      publishedAt: publishedAt,
      hasUpdate: hasUpdate,
      primaryAsset: primaryAsset,
      availableAssets: hapAssets,
      checksumAsset: checksumAsset,
      sha256: ''
    };
  }

  cleanVersion(raw: string): string {
    let v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1).trim();
    }
    if (v.includes('+')) {
      v = v.split('+')[0];
    }
    if (v.includes('-')) {
      v = v.split('-')[0];
    }
    return v;
  }

  extractBuildNumber(title: string, tag: string, body: string): string {
    const titleMatch = title.match(/Build\s*(\d+)/i);
    if (titleMatch && titleMatch[1]) {
      return titleMatch[1];
    }
    const tagMatch = tag.match(/\+(\d+)/) || tag.match(/-(\d{6,})/);
    if (tagMatch && tagMatch[1]) {
      return tagMatch[1];
    }
    const bodyMatch = body.match(/Build\s*(\d+)/i);
    if (bodyMatch && bodyMatch[1]) {
      return bodyMatch[1];
    }
    return '';
  }

  isNewerVersion(curVer: string, curBuild: string, remVer: string, remBuild: string): boolean {
    const curParts = this.parseVersionParts(curVer);
    const remParts = this.parseVersionParts(remVer);
    const maxLen = Math.max(curParts.length, remParts.length);

    for (let i = 0; i < maxLen; i++) {
      const c = i < curParts.length ? curParts[i] : 0;
      const r = i < remParts.length ? remParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }

    const cBuild = parseInt(curBuild, 10);
    const rBuild = parseInt(remBuild, 10);
    if (!isNaN(cBuild) && !isNaN(rBuild)) {
      return rBuild > cBuild;
    }
    return false;
  }

  private parseVersionParts(version: string): number[] {
    const clean = this.cleanVersion(version);
    if (!clean) return [0];
    return clean.split('.').map(p => parseInt(p, 10) || 0);
  }

  private formatBytes(bytes: number): string {
    if (!bytes || bytes <= 0) return '';
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
    }
    return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  }

  private formatSummary(body: string): string {
    if (!body) return '';
    const cleaned = body
      .replace(/^#{1,6}\s*/gm, '')
      .replace(/\*\*/g, '')
      .replace(/`([^`]+)`/g, '$1')
      .trim();
    return cleaned.length > 260 ? `${cleaned.substring(0, 260)}...` : cleaned;
  }

  public async checkSilentOnStartup(context: common.UIAbilityContext): Promise<void> {
    if (this.startupCheckTriggered) return;
    this.startupCheckTriggered = true;
    const prefs = LocalStore.getInstance().getPlaybackPreferences();
    if (!prefs.autoCheckUpdate) return;
    const now = Date.now();
    if (prefs.lastUpdateCheckAtMs > 0 && now - prefs.lastUpdateCheckAtMs < AUTO_CHECK_INTERVAL_MS) {
      return;
    }
    await this.triggerCheckUpdate(context, true, false);
  }

  public async triggerCheckUpdate(
    context: common.UIAbilityContext,
    silentIfNoUpdate: boolean = false,
    force: boolean = true
  ): Promise<void> {
    if (!silentIfNoUpdate) {
      promptAction.showToast({ message: '正在从 GitHub Releases 检测最新版本...' });
    }
    try {
      const info = await this.checkUpdate();
      const prefs = LocalStore.getInstance().getPlaybackPreferences();
      if (prefs.lastUpdateCheckAtMs !== Date.now()) {
        const updated = LocalStore.getInstance().getPlaybackPreferences();
        updated.lastUpdateCheckAtMs = Date.now();
        await LocalStore.getInstance().savePlaybackPreferences(updated, true);
      }

      if (!info.hasUpdate) {
        if (!silentIfNoUpdate) {
          const curBuildLabel = info.currentBuild ? ` (Build ${info.currentBuild})` : '';
          promptAction.showToast({ message: `当前版本 v${info.currentVersion}${curBuildLabel} 已是最新` });
        }
        return;
      }

      if (!force && silentIfNoUpdate && prefs.ignoredUpdateKey && prefs.ignoredUpdateKey === info.updateKey) {
        return;
      }

      const targetUrl = info.primaryAsset ? info.primaryAsset.downloadUrl : info.htmlUrl;
      const lines: string[] = [];
      lines.push(`当前版本：v${info.currentVersion}${info.currentBuild ? ` (Build ${info.currentBuild})` : ''}`);
      lines.push(`最新版本：v${info.remoteVersion}${info.remoteBuild ? ` (Build ${info.remoteBuild})` : ''}`);
      if (info.primaryAsset) {
        const sizeText = this.formatBytes(info.primaryAsset.sizeBytes);
        lines.push(`安装包：${info.primaryAsset.name}${sizeText ? ` (${sizeText})` : ''}`);
        if (!info.primaryAsset.isSigned) {
          lines.push('提示：当前公开 HAP 为未签名安装包，侧载安装前需本地重签，或通过华为 AGC 内测安装。');
        }
      }
      if (info.sha256) {
        lines.push(`SHA-256：${info.sha256.substring(0, 16)}...`);
      }
      const summary = this.formatSummary(info.releaseNotes);
      if (summary) {
        lines.push(`\n更新摘要：\n${summary}`);
      }

      promptAction.showDialog({
        title: `发现新版本：${info.title || info.remoteTagName}`,
        message: lines.join('\n'),
        buttons: [
          { text: '忽略此版本', color: AppColors.textMuted },
          { text: '稍后再说', color: AppColors.textSecondary },
          { text: '前往下载', color: AppColors.hongguoRed }
        ]
      }, async (err, data) => {
        if (err) return;
        if (data.index === 0) {
          const next = LocalStore.getInstance().getPlaybackPreferences();
          next.ignoredUpdateKey = info.updateKey;
          await LocalStore.getInstance().savePlaybackPreferences(next, true);
          promptAction.showToast({ message: `已忽略版本 ${info.updateKey}` });
        } else if (data.index === 2) {
          if (prefs.ignoredUpdateKey === info.updateKey) {
            const next = LocalStore.getInstance().getPlaybackPreferences();
            next.ignoredUpdateKey = '';
            await LocalStore.getInstance().savePlaybackPreferences(next, true);
          }
          this.openUpdateUrl(context, targetUrl);
        }
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'triggerCheckUpdate failed: %{public}s', JSON.stringify(e));
      if (!silentIfNoUpdate) {
        const msg = e instanceof Error && e.message ? e.message : '检查更新失败，请检查网络或稍后重试';
        promptAction.showToast({ message: msg });
      }
    }
  }

  private isHttpUrl(url: string): boolean {
    const trimmed = String(url || '').trim().toLowerCase();
    return trimmed.startsWith('https://') || trimmed.startsWith('http://');
  }

  openUpdateUrl(context: common.UIAbilityContext, url: string): void {
    const trimmed = String(url || '').trim();
    if (!this.isHttpUrl(trimmed)) {
      this.copyToClipboard(trimmed || 'https://github.com/never88gone/THLRedGuo/releases');
      return;
    }
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: trimmed
      };
      context.startAbility(want).catch(() => {
        this.copyToClipboard(trimmed);
      });
    } catch (_) {
      this.copyToClipboard(trimmed);
    }
  }

  copyToClipboard(text: string): void {
    try {
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      const systemPasteboard = pasteboard.getSystemPasteboard();
      systemPasteboard.setData(pasteData);
      promptAction.showToast({ message: '已复制链接到剪贴板，可在浏览器中打开' });
    } catch (_) {
      promptAction.showToast({ message: '复制失败，请在浏览器中访问 GitHub Releases' });
    }
  }
}
