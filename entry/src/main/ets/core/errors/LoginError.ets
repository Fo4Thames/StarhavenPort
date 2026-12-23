/**
 * RSI 登录错误码映射。依据拆解报告 2.7（原版 lib/src/funcs/login.dart）。
 */

export enum LoginChallenge {
  NONE = 'none',
  CAPTCHA = 'captcha',
  MULTI_STEP = 'multiStep'
}

export function challengeOf(code: string, serverMsg: string = ''): LoginChallenge {
  if (code === 'ErrMultiStepRequired') {
    return LoginChallenge.MULTI_STEP;
  }
  // 原版只认 ErrCaptchaRequiredLauncher；真机出现 msg='Validation failed'
  // 且未走挑战（疑似频繁登录触发图片验证码但 code 变化/缺失），
  // 这类 validation/captcha 类失败一律映射到图片验证码步重提。
  const c = code.toLowerCase();
  const m = serverMsg.toLowerCase();
  if (code === 'ErrCaptchaRequiredLauncher' ||
    c.indexOf('captcha') >= 0 || c.indexOf('validation') >= 0 ||
    m.indexOf('captcha') >= 0 || m === 'validation failed') {
    return LoginChallenge.CAPTCHA;
  }
  return LoginChallenge.NONE;
}

/** code → 用户提示；一律带原始 code/msg 便于真机定位 */
export function loginErrorMessage(code: string, serverMsg: string): string {
  const raw = '（code=' + (code.length > 0 ? code : '空') +
    ' msg=' + (serverMsg.length > 0 ? serverMsg : '空') + '）';
  switch (code) {
    case 'ErrMaxThrottleLogin':
      return '登录过于频繁，请稍后再试' + raw;
    case 'ErrWrongPassword_email':
      return '邮箱或密码错误' + raw;
    case 'ErrNoGamePackage':
      // 原版对此码处理自相矛盾（报告 2.7）；星泊港暂按失败提示，
      // TODO(真机): 用无游戏包账号验证真实响应后再定策略
      return '该账号没有游戏包，暂不支持登录' + raw;
    case 'ErrCaptchaRequiredLauncher':
      return '请输入图片验证码' + raw;
    case 'ErrMultiStepRequired':
      return '请输入邮箱/双因素验证码' + raw;
    default:
      return challengeOf(code, serverMsg) === LoginChallenge.CAPTCHA ?
        '需要图片验证码，请输入后重试' + raw : '登录失败' + raw;
  }
}

export enum RsiErrorKind {
  NETWORK = 'network',
  HTTP = 'http',
  PARSE = 'parse',
  AUTH = 'auth',
  UNKNOWN = 'unknown'
}

/** 错误显式字段提取（ArkTS Error/BusinessError stringify 为 {}，禁止 JSON.stringify(e) 展示） */
export function errorDetail(e: Object): string {
  if (e instanceof RsiError) {
    return e.detail + (e.httpStatus > 0 ? '（HTTP ' + e.httpStatus.toString() + '）' : '');
  }
  const be = e as Record<string, Object>;
  const msg = be['message'] ?? be['detail'];
  return msg !== undefined ? '' + msg :
    'code=' + (be['code'] ?? 'none') + ' msg=none';
}

/** 是否确凿的登录失效（401 / AUTH 类 / 失效文案）。
 * 网络失败、超时、解析失败一律不算失效，保留会话可重试，避免误清 token。 */
export function isAuthFailure(e: Object): boolean {
  if (e instanceof RsiError) {
    if (e.kind === RsiErrorKind.AUTH || e.httpStatus === 401) {
      return true;
    }
    const d = e.detail.toLowerCase();
    return d.indexOf('登录已失效') >= 0 || d.indexOf('unauthorized') >= 0 ||
      d.indexOf('not authenticated') >= 0 || d.indexOf('login required') >= 0 ||
      d.indexOf('please log in') >= 0;
  }
  const be = e as Record<string, Object>;
  return be['httpStatus'] === 401 || be['code'] === 401;
}

export class RsiError extends Error {
  kind: RsiErrorKind;
  httpStatus: number;
  detail: string;

  constructor(kind: RsiErrorKind, message: string, httpStatus: number = 0) {
    super(message);
    this.kind = kind;
    this.httpStatus = httpStatus;
    this.detail = message;
  }
}
