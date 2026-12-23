/**
 * RSI 统一 HTTP 层：基于 @ohos.net.http。
 * - launcher 线：几乎不带头，仅 x-rsi-token / x-rsi-device（报告 2.1）
 * - 网页线：Cookie + UA + Referer + x-csrf-token + x-rsi-*（报告 2.5）
 * - 响应 Set-Cookie 回收进 SessionStore
 * 不忽略证书错误（原版 badCertificateCallback 不移植）。
 */
import { http } from '@kit.NetworkKit';
import { SessionStore } from '../session/SessionStore';
import { RsiError, RsiErrorKind } from '../errors/LoginError';

export const RSI_BASE: string = 'https://robertsspaceindustries.com/';

// TODO(真机): 原版写死旧 Chrome UA；先用通用桌面 UA，登录失败再对照原版调整
const USER_AGENT: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

// TODO(真机): 原版 CookieConsent 为写死的同意串（含 GA id，不抄录）。
// 先用占位值；若官网请求被同意墙拦截，再研究合规取值。
const COOKIE_CONSENT: string = 'CookieConsent=accepted';

export interface HttpResult {
  status: number;
  body: string;
}

export class RsiHttpClient {
  readonly session: SessionStore = new SessionStore();

  private webHeaders(extra: Record<string, string>): Record<string, string> {
    const headers: Record<string, string> = {
      'User-Agent': USER_AGENT,
      'Referer': RSI_BASE,
      'Cookie': COOKIE_CONSENT + '; ' + this.session.cookieHeader(),
      'x-csrf-token': this.session.xsrfToken,
      'x-rsi-token': this.session.token,
      'x-rsi-device': this.session.device
    };
    for (const k of Object.keys(extra)) {
      headers[k] = extra[k] ?? '';
    }
    return headers;
  }

  private launcherHeaders(): Record<string, string> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json'
    };
    if (this.session.token.length > 0) {
      headers['x-rsi-token'] = this.session.token;
    }
    if (this.session.device.length > 0) {
      headers['x-rsi-device'] = this.session.device;
    }
    return headers;
  }

  private async raw(url: string, method: http.RequestMethod,
    headers: Record<string, string>, body: string,
    dataType: http.HttpDataType): Promise<http.HttpResponse> {
    const req = http.createHttp();
    try {
      const resp = await req.request(url, {
        method: method,
        header: headers,
        extraData: body,
        expectDataType: dataType,
        connectTimeout: 20000,
        readTimeout: 30000
      });
      this.harvestCookies(resp);
      return resp;
    } catch (e) {
      const be = e as Record<string, Object>;
      throw new RsiError(RsiErrorKind.NETWORK,
        '网络请求失败 code=' + (be['code'] ?? 'none') + ' msg=' + (be['message'] ?? 'none') + ' stack=' + (be['stack'] ?? 'none'));
    } finally {
      req.destroy();
    }
  }

  private harvestCookies(resp: http.HttpResponse): void {
    // TODO(真机): 确认响应头键名大小写（set-cookie / Set-Cookie）与多值形式
    const header = resp.header as Record<string, Object>;
    const v = header['set-cookie'] ?? header['Set-Cookie'];
    let raw = '';
    if (typeof v === 'string') {
      raw = v;
    } else if (Array.isArray(v)) {
      raw = (v as string[]).join(', ');
    }
    if (raw.length > 0) {
      this.session.acceptSetCookie(raw);
    }
  }

  /** Launcher JSON POST，返回原始文本（调用方解析并处理挑战码） */
  async launcherPost(path: string, payload: Record<string, Object>): Promise<HttpResult> {
    const resp = await this.raw(RSI_BASE + path, http.RequestMethod.POST,
      this.launcherHeaders(), JSON.stringify(payload), http.HttpDataType.STRING);
    return { status: resp.responseCode, body: resp.result as string };
  }

  /** Launcher 二进制 POST（图片验证码） */
  async launcherPostBytes(path: string): Promise<ArrayBuffer> {
    const resp = await this.raw(RSI_BASE + path, http.RequestMethod.POST,
      this.launcherHeaders(), '{}', http.HttpDataType.ARRAY_BUFFER);
    return resp.result as ArrayBuffer;
  }

  /** 网页线 GET（HTML 页面） */
  async webGet(path: string): Promise<HttpResult> {
    const resp = await this.raw(RSI_BASE + path, http.RequestMethod.GET,
      this.webHeaders({}), '', http.HttpDataType.STRING);
    return { status: resp.responseCode, body: resp.result as string };
  }

  /** 网页线表单 POST（application/x-www-form-urlencoded） */
  async webPostForm(path: string, form: Record<string, string>): Promise<HttpResult> {
    const pairs: string[] = [];
    for (const k of Object.keys(form)) {
      pairs.push(encodeURIComponent(k) + '=' + encodeURIComponent(form[k] ?? ''));
    }
    const resp = await this.raw(RSI_BASE + path, http.RequestMethod.POST,
      this.webHeaders({ 'Content-Type': 'application/x-www-form-urlencoded' }),
      pairs.join('&'), http.HttpDataType.STRING);
    return { status: resp.responseCode, body: resp.result as string };
  }

  /** 网页线 JSON POST（api/account/* 等 basicPost 同形：Cookie+CSRF 头，JSON 体） */
  async webPostJson(path: string, payload: Record<string, Object>): Promise<HttpResult> {
    const resp = await this.raw(RSI_BASE + path, http.RequestMethod.POST,
      this.webHeaders({ 'Content-Type': 'application/json' }),
      JSON.stringify(payload), http.HttpDataType.STRING);
    return { status: resp.responseCode, body: resp.result as string };
  }

  /** 网页线 GraphQL POST */
  async graphql(query: string, variables: Record<string, Object>): Promise<string> {
    const payload: Record<string, Object> = { 'query': query, 'variables': variables };
    const resp = await this.raw(RSI_BASE + 'graphql', http.RequestMethod.POST,
      this.webHeaders({ 'Content-Type': 'application/json' }),
      JSON.stringify(payload), http.HttpDataType.STRING);
    if (resp.responseCode === 401) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效', 401);
    }
    return resp.result as string;
  }

  /** 外部公开 API GET（如 Wiki Ship Matrix，无需登录态） */
  async publicGet(url: string): Promise<HttpResult> {
    const resp = await this.raw(url, http.RequestMethod.GET,
      { 'User-Agent': USER_AGENT }, '', http.HttpDataType.STRING);
    return { status: resp.responseCode, body: resp.result as string };
  }
}
