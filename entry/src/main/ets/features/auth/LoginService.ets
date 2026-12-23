/**
 * 登录状态机：credentials → (captcha) → (multiStep code) → 建立网页会话。
 * 时序依据拆解报告第 2 节。密码只在内存中短暂持有，绝不落盘。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { CredentialVault, accountIdForHandle } from '../../core/session/CredentialVault';
import { LauncherLoginResponse, AccountInfo } from '../../models/Models';
import { LoginChallenge, challengeOf, loginErrorMessage, RsiError, RsiErrorKind }
  from '../../core/errors/LoginError';
import { AccountService } from './AccountService';

export enum LoginStep {
  CREDENTIALS = 'credentials',
  CAPTCHA = 'captcha',
  CODE = 'code',
  DONE = 'done'
}

export interface LoginOutcome {
  step: LoginStep;
  message: string;
}

export class LoginService {
  private http: RsiHttpClient;
  private vault: CredentialVault;
  private account: AccountService;
  /** mock 开关：true 时不发真请求，走假响应演练状态机（联调前 UI 自检用） */
  mockMode: boolean = false;
  private mockStage: number = 0;
  /** 最近一次登录成功身份（AppState.completeLogin 读取并设为当前账号） */
  lastIdentity: AccountInfo | undefined = undefined;
  /** 最近一次登录成功落入的账号 id（同 handle 复用旧 id，含 legacy） */
  lastAccountId: string = '';

  constructor(http: RsiHttpClient, vault: CredentialVault) {
    this.http = http;
    this.vault = vault;
    this.account = new AccountService(http);
  }

  private parseLauncher(body: string): LauncherLoginResponse {
    try {
      const obj = JSON.parse(body) as LauncherLoginResponse;
      // data 可能是 []：absorb 中对 device_id/session_id 的 undefined 守卫
      // 已覆盖该情形（数组上取不到这两个字段），无需 Array.isArray 归一
      // （其参数类型与 LauncherLoginData|undefined 在 ArkTS 下易报类型不符）
      return obj;
    } catch (e) {
      throw new RsiError(RsiErrorKind.PARSE, '登录响应解析失败');
    }
  }

  /** 吸收挑战/成功响应带回的 device/session 到内存会话（报告 2.1）。
   * 多账号下挑战阶段不落盘：此时还不知道是哪个账号，落盘会串号；
   * 登录成功 finalize 拿到 handle 后才存入对应账号（密码永不落盘）。 */
  private async absorb(resp: LauncherLoginResponse): Promise<void> {
    if (resp.data !== undefined) {
      if (resp.data.device_id !== undefined && resp.data.device_id.length > 0) {
        this.http.session.set('_rsi_device', resp.data.device_id);
      }
      if (resp.data.session_id !== undefined && resp.data.session_id.length > 0) {
        this.http.session.set('Rsi-Token', resp.data.session_id);
      }
    }
  }

  private async handle(resp: LauncherLoginResponse): Promise<LoginOutcome> {
    await this.absorb(resp);
    if (resp.success === 1) {
      await this.finalizeWebSession();
      return { step: LoginStep.DONE, message: '登录成功' };
    }
    const code = resp.code ?? '';
    const msg = resp.msg ?? '';
    const challenge = challengeOf(code, msg);
    if (challenge === LoginChallenge.CAPTCHA) {
      return { step: LoginStep.CAPTCHA, message: loginErrorMessage(code, msg) };
    }
    if (challenge === LoginChallenge.MULTI_STEP) {
      return { step: LoginStep.CODE, message: loginErrorMessage(code, msg) };
    }
    return { step: LoginStep.CREDENTIALS, message: loginErrorMessage(code, msg) };
  }

  /**
   * 第一步：账号密码。captcha 为空表示首次提交（先重置会话保留 device）；
   * 带验证码重提不重置（报告 2.0/2.2）。
   */
  async signIn(username: string, password: string, captcha: string = ''): Promise<LoginOutcome> {
    if (this.mockMode) {
      return this.mockSignIn(captcha);
    }
    if (captcha.length === 0) {
      this.http.session.resetKeepingDevice();
    }
    // 原版始终带 captcha 字段（无验证码时 null）；字段缺失疑似触发
    // 服务端 Validation failed，ArkTS 下以空串占位保持字段存在
    const payload: Record<string, Object> = {
      'username': username,
      'password': password,
      'captcha': captcha,
      'remember': true
    };
    const result = await this.http.launcherPost('api/launcher/v3/signin', payload);
    return this.handle(this.parseLauncher(result.body));
  }

  /** 取图片验证码字节（报告 2.2）；UI 层转 PixelMap 显示 */
  async fetchCaptchaImage(): Promise<ArrayBuffer> {
    if (this.mockMode) {
      return new ArrayBuffer(0);
    }
    return this.http.launcherPostBytes('api/launcher/v3/signin/captcha');
  }

  /** 第二步：多步验证码（邮箱/TOTP，报告 2.3） */
  async submitCode(code: string): Promise<LoginOutcome> {
    if (this.mockMode) {
      return this.mockCode();
    }
    const payload: Record<string, Object> = {
      'code': code,
      // TODO(真机): 原版硬编码 "Refuge"；改自家应用名是否被 RSI 校验待测
      'device_name': 'XingBoGang',
      'device_type': 'computer',
      'duration': 'year'
    };
    const result = await this.http.launcherPost('api/launcher/v3/signin/multiStep', payload);
    return this.handle(this.parseLauncher(result.body));
  }

  /** 登录成功后：刷 CSRF + 拉账号身份，再把 token/device 存入该账号并设为当前。
   * 身份拉取失败则不落盘（避免无主 token），用户重试登录即可。 */
  private async finalizeWebSession(): Promise<void> {
    await this.account.refreshCsrfToken();
    const info: AccountInfo = await this.account.fetchAccount();
    this.lastIdentity = info;
    this.lastAccountId = await this.vault.saveAccount({
      id: accountIdForHandle(info.nickname),
      handle: info.nickname,
      displayName: info.displayName,
      avatar: info.avatar.startsWith('/') ?
        'https://robertsspaceindustries.com' + info.avatar : info.avatar,
      updatedAt: Date.now()
    }, this.http.session.token, this.http.session.device, true);
  }

  /** 只清内存会话；账号条目移除由 AppState.removeAccount 走 vault，
   * 不能在这里清全部账号（多账号下退出一个不能连带其他） */
  async logout(): Promise<void> {
    this.http.session.clearAll();
    this.lastIdentity = undefined;
    this.lastAccountId = '';
  }

  // ---- mock 演练：依次模拟 验证码挑战 → 多步挑战 → 成功 ----
  private mockSignIn(captcha: string): LoginOutcome {
    if (captcha.length === 0) {
      this.mockStage = 1;
      return { step: LoginStep.CAPTCHA, message: '[mock] 请输入图片验证码' };
    }
    this.mockStage = 2;
    return { step: LoginStep.CODE, message: '[mock] 请输入邮箱/双因素验证码' };
  }

  private mockCode(): LoginOutcome {
    this.mockStage = 0;
    this.http.session.set('Rsi-Token', 'mock-token');
    // mock 不落盘任何账号，只给假身份供 UI 演练
    this.lastIdentity = {
      isAnonymous: false, displayName: 'Mock Citizen', nickname: 'mock_handle',
      email: '', hasGamePackage: false, referralCode: '', avatar: ''
    };
    this.lastAccountId = '';
    return { step: LoginStep.DONE, message: '[mock] 登录成功' };
  }
}
