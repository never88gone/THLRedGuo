import http from '@ohos.net.http';
import util from '@ohos.util';

export interface WebDavConfig {
  serverUrl: string;
  username: string;
  password: string;
  remotePath: string;
  encryptionPassword: string;
}

export class WebDavClient {
  private buildAuthHeader(username: string, password: string): string {
    const raw = `${username}:${password}`;
    const bytes = new util.TextEncoder().encodeInto(raw);
    const b64 = new util.Base64Helper().encodeToStringSync(bytes);
    return `Basic ${b64}`;
  }

  private normalizeTargetUrl(config: WebDavConfig): string {
    const base = config.serverUrl.trim().replace(/\/+$/, '');
    let rel = config.remotePath.trim().replace(/^\/+/, '');
    if (!rel) {
      rel = 'thl_redlook_sync.json';
    }
    if (!rel.toLowerCase().endsWith('.json')) {
      rel = rel.replace(/\/+$/, '') + '/sync.json';
    }
    return `${base}/${rel}`;
  }

  private async request(
    url: string,
    method: http.RequestMethod,
    authHeader: string,
    body?: string,
    contentType?: string
  ): Promise<http.HttpResponse> {
    const req = http.createHttp();
    const headers: Record<string, string> = {
      'Authorization': authHeader,
      'User-Agent': 'THLRedLook-HarmonyOS/1.0'
    };
    if (contentType) {
      headers['Content-Type'] = contentType;
    }
    try {
      return await req.request(url, {
        method: method,
        header: headers,
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 20000
      });
    } finally {
      try { req.destroy(); } catch (_) {}
    }
  }

  private validateAuthStatus(code: number): void {
    if (code === 401 || code === 403) {
      throw new Error('WebDAV 账号或应用密码认证失败 (HTTP ' + code + ')');
    }
  }

  public async testConnection(config: WebDavConfig): Promise<void> {
    const base = config.serverUrl.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      throw new Error('请输入有效的 HTTP / HTTPS WebDAV 服务器地址');
    }
    const auth = this.buildAuthHeader(config.username, config.password);
    const targetUrl = this.normalizeTargetUrl(config);
    const resp = await this.request(targetUrl, http.RequestMethod.GET, auth);
    this.validateAuthStatus(resp.responseCode);
    if (resp.responseCode === 200 || resp.responseCode === 404) {
      return;
    }
    const optResp = await this.request(base.replace(/\/+$/, '') + '/', http.RequestMethod.OPTIONS, auth);
    this.validateAuthStatus(optResp.responseCode);
    if (optResp.responseCode >= 200 && optResp.responseCode < 300) {
      return;
    }
    throw new Error(`WebDAV 服务器返回异常状态码: HTTP ${resp.responseCode}`);
  }

  public async getRemoteText(config: WebDavConfig): Promise<string | null> {
    const auth = this.buildAuthHeader(config.username, config.password);
    const targetUrl = this.normalizeTargetUrl(config);
    const resp = await this.request(targetUrl, http.RequestMethod.GET, auth);
    this.validateAuthStatus(resp.responseCode);
    if (resp.responseCode === 404) {
      return null;
    }
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      throw new Error(`拉取云端同步文件失败: HTTP ${resp.responseCode}`);
    }
    return typeof resp.result === 'string' ? resp.result : String(resp.result || '');
  }

  public async putRemoteText(config: WebDavConfig, content: string): Promise<void> {
    const auth = this.buildAuthHeader(config.username, config.password);
    const targetUrl = this.normalizeTargetUrl(config);
    const resp = await this.request(
      targetUrl,
      http.RequestMethod.PUT,
      auth,
      content,
      'application/json; charset=utf-8'
    );
    this.validateAuthStatus(resp.responseCode);
    if (resp.responseCode === 409) {
      throw new Error('云端父目录不存在 (HTTP 409)，请先在网盘中创建对应目录或直接填写根目录文件名');
    }
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      throw new Error(`上传云端同步文件失败: HTTP ${resp.responseCode}`);
    }
  }
}
