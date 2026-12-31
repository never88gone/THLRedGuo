import http from '@ohos.net.http';
import util from '@ohos.util';

export const DEFAULT_WEBDAV_FOLDER: string = '/THLRedGuo';
export const DEFAULT_WEBDAV_FILE_NAME: string = 'sync_v1.json';

export interface WebDavConfig {
  enabled: boolean;
  serverUrl: string;
  username: string;
  password: string;
  remoteFolder: string;
  fileName: string;
  remotePath?: string;
  encryptionEnabled: boolean;
  encryptionPassword: string;
}

export interface WebDavFileSnapshot {
  exists: boolean;
  content: string;
  etag: string;
}

export class WebDavSyncError extends Error {
  public readonly code: string;

  constructor(message: string, code: string = 'WEBDAV_ERROR') {
    super(message);
    this.code = code;
  }
}

export class WebDavClient {
  public static formatErrorMessage(err: Object, fallback: string = '请求失败'): string {
    if (!err) return fallback;
    if (err instanceof WebDavSyncError) {
      return err.message;
    }
    if (err instanceof Error) {
      return err.message || fallback;
    }
    if (typeof err === 'object') {
      const rec = err as Record<string, Object>;
      const code = Number(rec['code'] || 0);
      const rawMsg = String(rec['message'] || '');
      if (code === 2300028) {
        return '连接 WebDAV 服务器超时，请检查网络与地址';
      }
      if (code === 2300006) {
        return '无法解析 WebDAV 服务器域名，请检查地址与 DNS';
      }
      if (code === 2300007) {
        return '无法连接 WebDAV 服务器，请检查地址、端口与网络';
      }
      if (code === 2300060 || code === 2300051 || code === 2300077) {
        return 'WebDAV TLS/SSL 证书校验失败';
      }
      if (rawMsg) {
        return code ? `${rawMsg} (${code})` : rawMsg;
      }
      if (code) {
        return `${fallback} (错误码 ${code})`;
      }
    }
    return fallback;
  }

  public static validateAndNormalizeBaseUrl(raw: string): string {
    const trimmed = raw.trim();
    const match = /^(https?):\/\/([^/?#]+)([^?#]*)/i.exec(trimmed);
    if (!match) {
      throw new WebDavSyncError('请输入有效的 WebDAV 服务器地址（http 或 https）', 'INVALID_URL');
    }
    const scheme = match[1].toLowerCase();
    const authority = match[2];
    let path = match[3] || '';
    while (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    }
    if (path === '/') {
      path = '';
    }
    return `${scheme}://${authority}${path}`;
  }

  public static normalizeFolderSegments(folder: string): string[] {
    const normalized = folder.trim().replace(/\\/g, '/');
    if (!normalized || normalized === '/') {
      return [];
    }
    const rawParts = normalized.split('/');
    const segments: string[] = [];
    for (let i = 0; i < rawParts.length; i++) {
      const seg = rawParts[i].trim();
      if (!seg) continue;
      if (seg === '.' || seg === '..' || seg.indexOf('\u0000') >= 0) {
        throw new WebDavSyncError('同步目录路径无效', 'INVALID_PATH');
      }
      segments.push(seg);
    }
    return segments;
  }

  public static validateFileName(fileName: string): string {
    const name = fileName.trim();
    if (
      !name ||
      name === '.' ||
      name === '..' ||
      name.indexOf('/') >= 0 ||
      name.indexOf('\\') >= 0 ||
      name.length > 120 ||
      /[<>:"|?*\x00-\x1F]/.test(name)
    ) {
      throw new WebDavSyncError('同步文件名格式无效，不能包含特殊字符或路径分隔符', 'INVALID_FILENAME');
    }
    return name.toLowerCase().endsWith('.json') ? name : `${name}.json`;
  }

  public static splitLegacyRemotePath(remotePath: string): [string, string] {
    const cleaned = remotePath.trim().replace(/\\/g, '/').replace(/^\/+/, '');
    if (!cleaned || cleaned === 'thl_redlook/sync.json') {
      return [DEFAULT_WEBDAV_FOLDER, DEFAULT_WEBDAV_FILE_NAME];
    }
    const lastSlash = cleaned.lastIndexOf('/');
    if (lastSlash < 0) {
      if (cleaned.toLowerCase().endsWith('.json')) {
        return ['/', cleaned];
      }
      return [`/${cleaned}`, DEFAULT_WEBDAV_FILE_NAME];
    }
    const folder = cleaned.substring(0, lastSlash).trim();
    const tail = cleaned.substring(lastSlash + 1).trim();
    const normalizedFolder = folder ? `/${folder.replace(/^\/+/, '')}` : '/';
    const normalizedFile = tail ? (tail.toLowerCase().endsWith('.json') ? tail : `${tail}.json`) : DEFAULT_WEBDAV_FILE_NAME;
    return [normalizedFolder, normalizedFile];
  }

  private buildAuthHeader(username: string, password: string): string {
    const raw = `${username}:${password}`;
    const bytes = new util.TextEncoder().encodeInto(raw);
    const b64 = new util.Base64Helper().encodeToStringSync(bytes);
    return `Basic ${b64}`;
  }

  private buildUri(baseUrl: string, segments: string[], trailingSlash: boolean = false): string {
    if (segments.length === 0) {
      return baseUrl.endsWith('/') ? baseUrl : `${baseUrl}/`;
    }
    const encodedParts: string[] = [];
    for (let i = 0; i < segments.length; i++) {
      encodedParts.push(encodeURIComponent(segments[i]));
    }
    const suffix = trailingSlash ? '/' : '';
    return `${baseUrl}/${encodedParts.join('/')}${suffix}`;
  }

  private resolveTargetSegments(config: WebDavConfig): [string, string[], string] {
    const baseUrl = WebDavClient.validateAndNormalizeBaseUrl(config.serverUrl);
    const folderText = config.remoteFolder !== undefined && config.remoteFolder !== null
      ? config.remoteFolder
      : DEFAULT_WEBDAV_FOLDER;
    const fileText = config.fileName && config.fileName.trim()
      ? config.fileName
      : DEFAULT_WEBDAV_FILE_NAME;
    const segments = WebDavClient.normalizeFolderSegments(folderText);
    const fileName = WebDavClient.validateFileName(fileText);
    return [baseUrl, segments, fileName];
  }

  private async request(
    url: string,
    method: http.RequestMethod,
    authHeader: string,
    extraHeaders?: Record<string, string>,
    body?: string,
    customMethod?: string
  ): Promise<http.HttpResponse> {
    const req = http.createHttp();
    const headers: Record<string, string> = {
      'Authorization': authHeader,
      'User-Agent': 'THLRedLook-WebDAV/1.0'
    };
    if (extraHeaders) {
      const keys = Object.keys(extraHeaders);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        headers[k] = extraHeaders[k];
      }
    }
    const opts: http.HttpRequestOptions = {
      method: method,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    };
    if (body !== undefined) {
      opts.extraData = body;
    }
    if (customMethod) {
      opts.customMethod = customMethod;
    }
    try {
      return await req.request(url, opts);
    } finally {
      try { req.destroy(); } catch (_) {}
    }
  }

  private throwForStatus(code: number, context: string = '请求失败'): never {
    if (code === 401 || code === 403) {
      throw new WebDavSyncError('WebDAV 账号或密码认证失败（请确认已使用应用专用密码）', 'AUTH_FAILED');
    }
    if (code === 404) {
      throw new WebDavSyncError('远端路径不存在（404），请检查服务器地址', 'NOT_FOUND');
    }
    if (code === 409) {
      throw new WebDavSyncError('云端父目录不存在或冲突（HTTP 409）', 'CONFLICT');
    }
    if (code === 412) {
      throw new WebDavSyncError('云端文件已被其他设备更新，需要重新合并', 'PRECONDITION_FAILED');
    }
    if (code === 423) {
      throw new WebDavSyncError('云端文件处于锁定状态（423），请稍后重试', 'LOCKED');
    }
    if (code === 507) {
      throw new WebDavSyncError('WebDAV 云盘剩余空间不足（507）', 'INSUFFICIENT_STORAGE');
    }
    throw new WebDavSyncError(`WebDAV ${context}（HTTP ${code}）`, `HTTP_${code}`);
  }

  private async sendCustomMethod(
    url: string,
    customMethod: string,
    authHeader: string,
    extraHeaders?: Record<string, string>
  ): Promise<http.HttpResponse> {
    return await this.request(url, http.RequestMethod.GET, authHeader, extraHeaders, undefined, customMethod);
  }

  private async probeRoot(baseUrl: string, authHeader: string): Promise<void> {
    const rootUrl = this.buildUri(baseUrl, [], true);
    const res = await this.sendCustomMethod(rootUrl, 'PROPFIND', authHeader, { 'Depth': '0' });
    if (res.responseCode === 200 || res.responseCode === 207) {
      return;
    }
    if (res.responseCode === 405 || res.responseCode === 501) {
      const optRes = await this.request(rootUrl, http.RequestMethod.OPTIONS, authHeader);
      if (optRes.responseCode >= 200 && optRes.responseCode < 300) {
        return;
      }
      this.throwForStatus(optRes.responseCode, '探测服务根目录失败');
    }
    this.throwForStatus(res.responseCode, '探测服务根目录失败');
  }

  public async ensureDirectory(config: WebDavConfig): Promise<void> {
    const resolved = this.resolveTargetSegments(config);
    const baseUrl = resolved[0];
    const segments = resolved[1];
    const authHeader = this.buildAuthHeader(config.username, config.password);
    if (segments.length === 0) {
      await this.probeRoot(baseUrl, authHeader);
      return;
    }
    const partial: string[] = [];
    for (let i = 0; i < segments.length; i++) {
      partial.push(segments[i]);
      const dirUrl = this.buildUri(baseUrl, partial, true);
      const propRes = await this.sendCustomMethod(dirUrl, 'PROPFIND', authHeader, { 'Depth': '0' });
      if (propRes.responseCode === 200 || propRes.responseCode === 207) {
        continue;
      }
      if (propRes.responseCode === 401 || propRes.responseCode === 403) {
        this.throwForStatus(propRes.responseCode);
      }
      if (propRes.responseCode === 404 || propRes.responseCode === 405 || propRes.responseCode === 409) {
        const mkRes = await this.sendCustomMethod(dirUrl, 'MKCOL', authHeader);
        if ((mkRes.responseCode >= 200 && mkRes.responseCode < 300) || mkRes.responseCode === 405) {
          continue;
        }
        this.throwForStatus(mkRes.responseCode, '创建远端目录失败');
      }
      if (propRes.responseCode === 501) {
        continue;
      }
      this.throwForStatus(propRes.responseCode, '检查远端目录失败');
    }
  }

  public async testConnection(config: WebDavConfig): Promise<void> {
    this.resolveTargetSegments(config);
    await this.ensureDirectory(config);
  }

  private extractEtag(headerObj: Object | undefined): string {
    if (!headerObj || typeof headerObj !== 'object') {
      return '';
    }
    const headers = headerObj as Record<string, Object>;
    const keys = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      if (k.toLowerCase() === 'etag') {
        return String(headers[k] || '').trim();
      }
    }
    return '';
  }

  public async getFile(config: WebDavConfig): Promise<WebDavFileSnapshot> {
    const resolved = this.resolveTargetSegments(config);
    const baseUrl = resolved[0];
    const segments = resolved[1];
    const fileName = resolved[2];
    const authHeader = this.buildAuthHeader(config.username, config.password);
    const fileSegments = segments.concat([fileName]);
    const fileUrl = this.buildUri(baseUrl, fileSegments, false);
    const resp = await this.request(fileUrl, http.RequestMethod.GET, authHeader, {
      'Cache-Control': 'no-cache'
    });
    if (resp.responseCode === 404) {
      return { exists: false, content: '', etag: '' };
    }
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      this.throwForStatus(resp.responseCode, '读取云端文件失败');
    }
    const text = typeof resp.result === 'string' ? resp.result : String(resp.result || '');
    return {
      exists: true,
      content: text,
      etag: this.extractEtag(resp.header)
    };
  }

  public async putFile(config: WebDavConfig, content: string, ifMatchEtag: string = ''): Promise<string> {
    const resolved = this.resolveTargetSegments(config);
    const baseUrl = resolved[0];
    const segments = resolved[1];
    const fileName = resolved[2];
    const authHeader = this.buildAuthHeader(config.username, config.password);
    const fileSegments = segments.concat([fileName]);
    const fileUrl = this.buildUri(baseUrl, fileSegments, false);
    const headers: Record<string, string> = {
      'Content-Type': 'application/json; charset=utf-8'
    };
    if (ifMatchEtag && ifMatchEtag.trim().length > 0) {
      headers['If-Match'] = ifMatchEtag.trim();
    }
    const resp = await this.request(fileUrl, http.RequestMethod.PUT, authHeader, headers, content);
    if (resp.responseCode >= 200 && resp.responseCode < 300) {
      return this.extractEtag(resp.header);
    }
    this.throwForStatus(resp.responseCode, '上传云端文件失败');
  }
}
