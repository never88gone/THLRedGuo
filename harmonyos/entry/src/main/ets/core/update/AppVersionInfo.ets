import bundleManager from '@ohos.bundle.bundleManager';
import { Constants } from '../../common/Constants';

export interface RuntimeVersionInfo {
  versionName: string;
  buildNumber: string;
  buildTimeLabel: string;
  updateTimeMs: number;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

function formatBuildTimeFromCode(buildNumber: string): string {
  const digits = buildNumber.replace(/\D/g, '');
  if (digits.length !== 9) {
    return '';
  }
  const yy = parseInt(digits.substring(0, 2), 10);
  const ddd = parseInt(digits.substring(2, 5), 10);
  const hh = parseInt(digits.substring(5, 7), 10);
  const mm = parseInt(digits.substring(7, 9), 10);
  if (isNaN(yy) || isNaN(ddd) || ddd < 1 || ddd > 366 || isNaN(hh) || hh > 23 || isNaN(mm) || mm > 59) {
    return '';
  }
  const year = 2000 + yy;
  const dt = new Date(Date.UTC(year, 0, ddd, hh, mm));
  return `${dt.getUTCFullYear()}-${pad2(dt.getUTCMonth() + 1)}-${pad2(dt.getUTCDate())} ${pad2(dt.getUTCHours())}:${pad2(dt.getUTCMinutes())}`;
}

export function getRuntimeVersionInfo(): RuntimeVersionInfo {
  let versionName = Constants.APP_VERSION || '1.0.0';
  let buildNumber = Constants.APP_BUILD_NUMBER || '';
  let updateTimeMs = 0;

  try {
    const flags = bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION;
    const bundleInfo = bundleManager.getBundleInfoForSelfSync(flags);
    if (bundleInfo) {
      if (bundleInfo.versionName) {
        versionName = bundleInfo.versionName;
      }
      if (bundleInfo.versionCode > 0) {
        buildNumber = String(bundleInfo.versionCode);
      }
      if (bundleInfo.updateTime > 0) {
        updateTimeMs = bundleInfo.updateTime;
      } else if (bundleInfo.installTime > 0) {
        updateTimeMs = bundleInfo.installTime;
      }
    }
  } catch (_) {}

  let buildTimeLabel = formatBuildTimeFromCode(buildNumber);
  if (!buildTimeLabel && updateTimeMs > 0) {
    const d = new Date(updateTimeMs);
    buildTimeLabel = `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }

  return {
    versionName,
    buildNumber,
    buildTimeLabel,
    updateTimeMs
  };
}
