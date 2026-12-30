import http from '@ohos.net.http';
import hilog from '@ohos.hilog';
import {
  UserProfile,
  QRLoginState,
  LikedVideoPage,
  FollowingCreatorsPage,
  CloudWatchEntry,
  AnchorItem,
  SubscribePageResult,
  SocialDetailResult
} from '../../models/Account';
import { CoreEngine } from '../engine/CoreEngine';
import { CatPawJsRuntime } from '../js/CatPawJsRuntime';
import { LocalStore } from '../store/LocalStore';

const TAG = 'AccountService';
const DOMAIN = 0x0000;

interface RawHttpResult {
  status: number;
  body: string;
  location: string;
  setCookies: string[];
}

export interface SmsSendResult {
  ok: boolean;
  retryAfter: number;
  message: string;
}

export interface SmsLoginResult {
  ok: boolean;
  message: string;
}

export class AccountService {
  private static instance: AccountService;
  private currentUser: UserProfile = {
    userId: '',
    nickname: '未登录用户',
    avatarUrl: '',
    isLoggedIn: false
  };
  private cookieJar: Map<string, string> = new Map();
  private qrTempCookies: Map<string, string> = new Map();
  private smsTempCookies: Map<string, string> = new Map();

  public static getInstance(): AccountService {
    if (!AccountService.instance) {
      AccountService.instance = new AccountService();
    }
    return AccountService.instance;
  }

  public async restoreSession(): Promise<void> {
    try {
      const savedUser = await LocalStore.getInstance().loadSavedUser();
      const savedCookies = await LocalStore.getInstance().loadSavedCookies();
      if (savedUser && savedUser.isLoggedIn && savedCookies) {
        this.currentUser = savedUser;
        this.parseCookieStringIntoJar(savedCookies, this.cookieJar);
        this.syncCookiesToRuntime();
        hilog.info(DOMAIN, TAG, 'Restored account session for %{public}s', savedUser.nickname);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'restoreSession error: %{public}s', JSON.stringify(e));
    }
  }

  private parseCookieStringIntoJar(cookieHeader: string, target: Map<string, string>): void {
    const parts = cookieHeader.split(';');
    for (let i = 0; i < parts.length; i++) {
      const pair = parts[i].trim();
      const idx = pair.indexOf('=');
      if (idx > 0) {
        const name = pair.substring(0, idx).trim();
        const val = pair.substring(idx + 1).trim();
        if (name && val) {
          target.set(name, val);
        }
      }
    }
  }

  private mergeSetCookies(setCookies: string[], target: Map<string, string>): void {
    for (let i = 0; i < setCookies.length; i++) {
      const line = setCookies[i];
      if (!line) continue;
      const segments = line.split(/\r?\n/);
      for (let j = 0; j < segments.length; j++) {
        const firstPart = segments[j].split(';')[0].trim();
        const eqIdx = firstPart.indexOf('=');
        if (eqIdx > 0) {
          const k = firstPart.substring(0, eqIdx).trim();
          const v = firstPart.substring(eqIdx + 1).trim();
          if (k) {
            if (!v || v === 'deleted') {
              target.delete(k);
            } else {
              target.set(k, v);
            }
          }
        }
      }
    }
  }

  private serializeJar(jar: Map<string, string>): string {
    const parts: string[] = [];
    jar.forEach((value: string, key: string) => {
      parts.push(`${key}=${value}`);
    });
    return parts.join('; ');
  }

  private syncCookiesToRuntime(): void {
    const cookieHeader = this.serializeJar(this.cookieJar);
    CatPawJsRuntime.getInstance().syncAccountCookie(this.currentUser.isLoggedIn && cookieHeader.length > 0, cookieHeader);
  }

  private async persistCurrentSession(): Promise<void> {
    const cookieHeader = this.serializeJar(this.cookieJar);
    this.syncCookiesToRuntime();
    await LocalStore.getInstance().saveAccountSession(this.currentUser, cookieHeader);
  }

  private async executeHttp(
    url: string,
    method: string,
    baseHeaders: Record<string, string>,
    body: string | undefined,
    jar: Map<string, string>
  ): Promise<RawHttpResult> {
    const req = http.createHttp();
    const headers: Record<string, string> = {};
    const keys = Object.keys(baseHeaders);
    for (let i = 0; i < keys.length; i++) {
      headers[keys[i]] = baseHeaders[keys[i]];
    }
    const cookieStr = this.serializeJar(jar);
    if (cookieStr) {
      headers['Cookie'] = cookieStr;
    }
    const csrf = jar.get('passport_csrf_token') || jar.get('passport_csrf_token_default') || '';
    if (csrf && url.indexOf('hongguoduanju.com') >= 0) {
      headers['x-tt-passport-csrf-token'] = csrf;
    }

    const httpMethod = method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET;
    const reqOptions: http.HttpRequestOptions = {
      method: httpMethod,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 10000,
      readTimeout: 12000
    };
    if (httpMethod === http.RequestMethod.POST && body !== undefined) {
      reqOptions.extraData = body;
    }

    try {
      const resp = await req.request(url, reqOptions);
      const rawBody = typeof resp.result === 'string' ? resp.result : (resp.result ? JSON.stringify(resp.result) : '');
      const setCookies: string[] = [];
      if (resp.cookies) {
        if (typeof resp.cookies === 'string') {
          setCookies.push(resp.cookies);
        }
      }
      const respHeader = resp.header as Record<string, Object> | undefined;
      let location = '';
      if (respHeader) {
        const hKeys = Object.keys(respHeader);
        for (let i = 0; i < hKeys.length; i++) {
          const hk = hKeys[i];
          const lk = hk.toLowerCase();
          const hv = respHeader[hk];
          if (lk === 'set-cookie') {
            if (Array.isArray(hv)) {
              for (let j = 0; j < hv.length; j++) {
                setCookies.push(String(hv[j]));
              }
            } else if (hv) {
              setCookies.push(String(hv));
            }
          } else if (lk === 'location' && hv) {
            location = String(hv);
          }
        }
      }
      this.mergeSetCookies(setCookies, jar);
      return {
        status: resp.responseCode,
        body: rawBody,
        location: location,
        setCookies: setCookies
      };
    } finally {
      try { req.destroy(); } catch (_) {}
    }
  }

  public getCurrentUser(): UserProfile {
    return {
      userId: this.currentUser.userId,
      bizUserId: this.currentUser.bizUserId,
      encodeUserId: this.currentUser.encodeUserId,
      nickname: this.currentUser.nickname,
      avatarUrl: this.currentUser.avatarUrl,
      isLoggedIn: this.currentUser.isLoggedIn,
      phoneMasked: this.currentUser.phoneMasked,
      vipStatus: this.currentUser.vipStatus
    };
  }

  public isLoggedIn(): boolean {
    return this.currentUser.isLoggedIn;
  }

  public async requestQrCode(): Promise<QRLoginState> {
    this.qrTempCookies.clear();
    const runtime = CatPawJsRuntime.getInstance();
    try {
      const spec = await runtime.buildAccountRequest('qr', {});
      if (spec) {
        const httpRes = await this.executeHttp(spec.url, spec.method, spec.headers, spec.body, this.qrTempCookies);
        if (httpRes.status === 200 && httpRes.body) {
          const parsed = runtime.parseAccountResponse('qr', httpRes.body);
          if (parsed && parsed['token'] && parsed['qrUrl']) {
            return {
              token: String(parsed['token']),
              qrCodeUrl: String(parsed['qrUrl']),
              status: 'pending',
              expiresAt: Number(parsed['expiresAt'] || 0)
            };
          }
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'requestQrCode error: %{public}s', JSON.stringify(e));
    }

    return {
      token: '',
      qrCodeUrl: '',
      status: 'expired'
    };
  }

  public async checkQrStatus(token: string): Promise<'pending' | 'scanned' | 'confirmed' | 'expired'> {
    if (!token) return 'expired';
    const runtime = CatPawJsRuntime.getInstance();
    try {
      const payload: Record<string, Object> = {};
      payload['token'] = token;
      const spec = await runtime.buildAccountRequest('poll', payload);
      if (!spec) return 'pending';
      const httpRes = await this.executeHttp(spec.url, spec.method, spec.headers, spec.body, this.qrTempCookies);
      if (httpRes.status === 200 && httpRes.body) {
        const parsed = runtime.parseAccountResponse('poll', httpRes.body);
        if (parsed) {
          const st = String(parsed['status'] || '');
          const redirect = String(parsed['redirect'] || '');
          if (st === 'confirmed' || st === '3') {
            if (redirect && redirect.startsWith('https://')) {
              try {
                await this.executeHttp(redirect, 'GET', spec.headers, undefined, this.qrTempCookies);
              } catch (_) {}
            }
            const finalized = await this.finalizeLoginFromJar(this.qrTempCookies);
            if (finalized) {
              return 'confirmed';
            }
          }
          if (st === 'scanned' || st === '2') return 'scanned';
          if (st === 'expired' || st === '5' || st === 'refused' || st === '4') return 'expired';
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'checkQrStatus error: %{public}s', JSON.stringify(e));
    }
    return 'pending';
  }

  public async sendSmsCode(phone: string): Promise<SmsSendResult> {
    const cleanPhone = phone.replace(/\D/g, '');
    if (!/^1\d{10}$/.test(cleanPhone)) {
      return { ok: false, retryAfter: 0, message: '请输入正确的11位手机号' };
    }
    this.smsTempCookies.clear();
    const runtime = CatPawJsRuntime.getInstance();
    try {
      const payload: Record<string, Object> = {};
      payload['country'] = '86';
      payload['number'] = cleanPhone;
      const spec = await runtime.buildAccountRequest('phoneCode', payload);
      if (!spec) {
        return { ok: false, retryAfter: 0, message: '无法构造验证码请求' };
      }
      const httpRes = await this.executeHttp(spec.url, spec.method, spec.headers, spec.body, this.smsTempCookies);
      if (httpRes.status === 200 && httpRes.body) {
        const parsed = runtime.parseAccountResponse('phoneCode', httpRes.body);
        if (parsed && parsed['rejected']) {
          return { ok: false, retryAfter: 0, message: '触发安全人机验证，建议切换至「扫码登录」完成授权' };
        }
        if (parsed && parsed['valid']) {
          const retry = Number(parsed['retryAfter'] || 60);
          return { ok: true, retryAfter: retry, message: '短信验证码已发送，请注意查收' };
        }
      }
    } catch (e) {
      const errMsg = e instanceof Error ? e.message : String(e);
      if (errMsg.indexOf('CHALLENGE') >= 0 || errMsg.indexOf('VERIFICATION') >= 0) {
        return { ok: false, retryAfter: 0, message: '上游要求安全验证，请使用红果 App 扫码登录' };
      }
      return { ok: false, retryAfter: 0, message: `发送失败：${errMsg}` };
    }
    return { ok: false, retryAfter: 0, message: '验证码发送失败，请稍后重试或改用扫码登录' };
  }

  public async loginWithPhone(phone: string, code: string): Promise<SmsLoginResult> {
    const cleanPhone = phone.replace(/\D/g, '');
    const cleanCode = code.trim();
    if (!/^1\d{10}$/.test(cleanPhone) || !/^\d{4,8}$/.test(cleanCode)) {
      return { ok: false, message: '手机号或验证码格式不正确' };
    }
    const runtime = CatPawJsRuntime.getInstance();
    try {
      const payload: Record<string, Object> = {};
      payload['country'] = '86';
      payload['number'] = cleanPhone;
      payload['code'] = cleanCode;
      const spec = await runtime.buildAccountRequest('phoneSms', payload);
      if (!spec) {
        return { ok: false, message: '无法构造登录请求' };
      }
      const httpRes = await this.executeHttp(spec.url, spec.method, spec.headers, spec.body, this.smsTempCookies);
      if (httpRes.status === 200 && httpRes.body) {
        const parsed = runtime.parseAccountResponse('phoneSms', httpRes.body);
        if (parsed && parsed['rejected']) {
          return { ok: false, message: '触发安全验证，建议使用「扫码登录」' };
        }
        if (parsed && parsed['valid']) {
          const masked = cleanPhone.replace(/(\d{3})\d{4}(\d{4})/, '$1****$2');
          const ok = await this.finalizeLoginFromJar(this.smsTempCookies, masked);
          if (ok) {
            return { ok: true, message: '登录成功' };
          }
        }
      }
    } catch (e) {
      const errMsg = e instanceof Error ? e.message : String(e);
      return { ok: false, message: `登录失败：${errMsg}` };
    }
    return { ok: false, message: '登录校验未通过，请重试或改用扫码登录' };
  }

  private async finalizeLoginFromJar(sourceJar: Map<string, string>, phoneMasked?: string): Promise<boolean> {
    this.cookieJar.clear();
    sourceJar.forEach((v: string, k: string) => {
      this.cookieJar.set(k, v);
    });
    const runtime = CatPawJsRuntime.getInstance();
    let userId = '';
    let bizUserId = '';
    let encodeUserId = '';
    let nickname = '红果剧友';
    let avatarUrl = '';

    try {
      const profileSpec = await runtime.buildAccountRequest('profile', {});
      if (profileSpec) {
        const res = await this.executeHttp(profileSpec.url, profileSpec.method, profileSpec.headers, profileSpec.body, this.cookieJar);
        if (res.status === 200 && res.body) {
          const profile = runtime.parseAccountResponse('profile', res.body);
          if (profile && profile['id']) {
            userId = String(profile['id']);
            bizUserId = String(profile['bizUserId'] || userId);
            encodeUserId = String(profile['encodeUserId'] || '');
            nickname = String(profile['nickname'] || nickname);
            avatarUrl = String(profile['avatar'] || '');
          }
        }
      }
    } catch (_) {}

    if (!userId) {
      try {
        const webSpec = await runtime.buildAccountRequest('webInfo', {});
        if (webSpec) {
          const res = await this.executeHttp(webSpec.url, webSpec.method, webSpec.headers, webSpec.body, this.cookieJar);
          if (res.status === 200 && res.body) {
            const info = runtime.parseAccountResponse('webInfo', res.body);
            if (info && info['valid']) {
              userId = String(info['id'] || '');
              nickname = String(info['nickname'] || nickname);
              avatarUrl = String(info['avatar'] || '');
            }
          }
        }
      } catch (_) {}
    }

    if (!userId && this.cookieJar.size === 0) {
      return false;
    }

    this.currentUser = {
      userId: userId || String(Date.now()),
      bizUserId: bizUserId || userId,
      encodeUserId: encodeUserId,
      nickname: nickname,
      avatarUrl: avatarUrl,
      isLoggedIn: true,
      phoneMasked: phoneMasked
    };
    await this.persistCurrentSession();
    return true;
  }

  public async logout(): Promise<void> {
    this.cookieJar.clear();
    this.currentUser = {
      userId: '',
      nickname: '未登录用户',
      avatarUrl: '',
      isLoggedIn: false
    };
    this.syncCookiesToRuntime();
    await LocalStore.getInstance().clearAccountSession();
  }

  public async getCloudLibrary(history: boolean): Promise<CloudWatchEntry[]> {
    if (!this.currentUser.isLoggedIn) return [];
    const uid = this.currentUser.bizUserId || this.currentUser.userId;
    return await CoreEngine.getInstance().fetchCloudLibrary(history, uid);
  }

  public async getLikedVideos(offset: number = 0, count: number = 20): Promise<LikedVideoPage> {
    if (!this.currentUser.isLoggedIn) return { items: [], hasMore: false, unsupportedCount: 0 };
    return await CoreEngine.getInstance().fetchLikedVideos(offset, count);
  }

  public async getFollowingCreators(offset: number = 0, count: number = 20): Promise<FollowingCreatorsPage> {
    if (!this.currentUser.isLoggedIn) return { creators: [], hasMore: false };
    const uid = this.currentUser.bizUserId || this.currentUser.userId;
    return await CoreEngine.getInstance().fetchFollowingCreators(uid, offset, count);
  }

  public async getCreatorProfile(userId: string): Promise<AnchorItem | null> {
    return await CoreEngine.getInstance().fetchCreatorProfile(userId);
  }

  public async setCreatorFollowing(userId: string, relativeType: number, follow: boolean): Promise<boolean> {
    if (!this.currentUser.isLoggedIn) return false;
    return await CoreEngine.getInstance().setCreatorFollowing(userId, relativeType, follow);
  }

  public async getSocialDetail(seriesId: string): Promise<SocialDetailResult | null> {
    if (!this.currentUser.isLoggedIn) return null;
    return await CoreEngine.getInstance().getSocialDetail(seriesId);
  }

  public async syncCloudFavorite(seriesId: string, favorite: boolean): Promise<boolean> {
    if (!this.currentUser.isLoggedIn) return false;
    return await CoreEngine.getInstance().updateCloudFavorite(seriesId, favorite);
  }

  public async syncEpisodeLike(seriesId: string, itemId: string, like: boolean): Promise<boolean> {
    if (!this.currentUser.isLoggedIn || !itemId) return false;
    return await CoreEngine.getInstance().updateEpisodeLike(seriesId, itemId, like);
  }

  public async syncCloudProgress(
    seriesId: string,
    itemId: string,
    episode: number,
    positionMs: number,
    durationMs: number
  ): Promise<boolean> {
    if (!this.currentUser.isLoggedIn || !itemId) return false;
    return await CoreEngine.getInstance().updateCloudProgress(seriesId, itemId, episode, positionMs, durationMs);
  }

  public async getSubscribeList(offset: number = 0, count: number = 20): Promise<SubscribePageResult> {
    if (!this.currentUser.isLoggedIn) {
      return { items: [], hasMore: false, nextOffset: 0, onlineTotalCount: 0, offlineTotalCount: 0 };
    }
    return await CoreEngine.getInstance().getSubscribeList(offset, count);
  }

  public async setSubscribe(
    seriesId: string,
    contentType: number,
    itemType: number,
    subscribe: boolean,
    itemId: string = ''
  ): Promise<boolean> {
    if (this.currentUser.isLoggedIn) {
      const ok = await CoreEngine.getInstance().setSubscribe(seriesId, contentType, itemType, subscribe, itemId);
      if (!ok) {
        return false;
      }
    }
    await LocalStore.getInstance().setLocallySubscribed(seriesId, subscribe);
    return true;
  }
}
