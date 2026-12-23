/**
 * RSI 网页会话：4 个受管 Cookie + CSRF token 的内存表。
 * 依据拆解报告 2.5（原版 lib/src/services/rsi_session_service.dart）。
 * 持久化只走 CredentialVault（安全存储），本类不落盘。
 */

export const MANAGED_COOKIES: string[] = [
  'Rsi-Token',
  '_rsi_device',
  'Rsi-Account-Auth',
  'Rsi-ShipUpgrades-Context'
];

/**
 * 拼一条供 ArkWeb WebCookieManager.configCookieSync 注入的 Set-Cookie 串。
 * 只允许受管名；值含分号/空白/控制字符一律拒绝（防 Cookie 注入串改属性），返回空串。
 * 属性写死官网域 + Path=/ + Secure + HttpOnly：只随 HTTPS 发往 RSI，页面脚本读不到。
 * 纯函数，mock 镜像同名逻辑。
 */
export function webCookieString(name: string, value: string): string {
  if (MANAGED_COOKIES.indexOf(name) < 0 || value.length === 0) {
    return '';
  }
  for (let i = 0; i < value.length; i++) {
    const c: number = value.charCodeAt(i);
    if (c <= 32 || c === 59 || c === 127) { // 空白/控制字符/分号
      return '';
    }
  }
  return name + '=' + value +
    '; Domain=.robertsspaceindustries.com; Path=/; Secure; HttpOnly';
}

export class SessionStore {
  private cookies: Map<string, string> = new Map<string, string>();
  xsrfToken: string = '';

  get(name: string): string {
    const v = this.cookies.get(name);
    return v === undefined ? '' : v;
  }

  set(name: string, value: string): void {
    if (value.length > 0) {
      this.cookies.set(name, value);
    }
  }

  get token(): string {
    return this.get('Rsi-Token');
  }

  get device(): string {
    return this.get('_rsi_device');
  }

  get isLoggedIn(): boolean {
    return this.token.length > 0;
  }

  /**
   * 会话重置（报告 2.0）：清空全部 Cookie 与 xsrf，保留旧 _rsi_device。
   * 首次提交账号密码前调用；带验证码重提时不要调用（验证码绑定原会话）。
   */
  resetKeepingDevice(): void {
    const device = this.device;
    this.cookies.clear();
    this.xsrfToken = '';
    if (device.length > 0) {
      this.cookies.set('_rsi_device', device);
    }
  }

  clearAll(): void {
    this.cookies.clear();
    this.xsrfToken = '';
  }

  /** 应用内 Web 结账用：全部受管 Cookie 的注入串（逐条 configCookieSync，不可拼一条） */
  webCookieStrings(): string[] {
    const out: string[] = [];
    for (const name of MANAGED_COOKIES) {
      const s: string = webCookieString(name, this.get(name));
      if (s.length > 0) {
        out.push(s);
      }
    }
    return out;
  }

  /** 拼 Cookie 头（不含 CookieConsent，由 HttpClient 统一加） */
  cookieHeader(): string {
    let parts: string[] = [];
    this.cookies.forEach((value: string, name: string) => {
      parts.push(name + '=' + value);
    });
    return parts.join('; ');
  }

  /**
   * 回收响应 Set-Cookie：只接受 4 个受管名字。
   * TODO(真机): 确认 @ohos.net.http 响应头中 set-cookie 的键名大小写与
   * 多值合并形式（逗号拼接会与 Expires 日期里的逗号冲突，需实测）。
   */
  acceptSetCookie(raw: string): void {
    if (raw.length === 0) {
      return;
    }
    // ArkTS 正则不支持 lookahead，手动按受管名切分
    const segments: string[] = [];
    let rest = raw;
    while (rest.length > 0) {
      let cut = -1;
      for (const n of MANAGED_COOKIES) {
        const idx = rest.indexOf(', ' + n + '=');
        if (idx > 0 && (cut < 0 || idx < cut)) { cut = idx; }
      }
      if (cut < 0) { segments.push(rest); break; }
      segments.push(rest.substring(0, cut));
      rest = rest.substring(cut + 2);
    }
    for (const seg of segments) {
      const firstPair = seg.split(';')[0].trim();
      const eq = firstPair.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = firstPair.substring(0, eq).trim();
      const value = firstPair.substring(eq + 1).trim();
      if (MANAGED_COOKIES.indexOf(name) >= 0 && value.length > 0) {
        // 过期删除（Max-Age=0 / Expires 已过）暂不处理，TODO(真机) 核对
        this.cookies.set(name, value);
      }
    }
  }
}
