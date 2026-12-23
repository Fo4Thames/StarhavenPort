/**
 * 转移账号：将当前账号复制到 PTU（Public Test Universe）。
 * 原版 utility_page.dart 此项未实现（仅 toast「该功能未实现~」），无协议可照；
 * 按 RSI 官网 account/ptu 页流程：登录态下提交当前密码确认后发起复制，
 * 完成后 RSI 发邮件通知。密码仅作本次请求参数，不落盘、不缓存、不打日志。
 * 响应按成功/密码错误/未开放/登录失效/验证码标记解析，未知响应显式抛错，
 * 绝不误报成功。TODO(真机): account/ptu 表单字段与成功标记需真机校准。
 */
import { RsiHttpClient, HttpResult } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';

export interface AccountTransferResult {
  ok: boolean;
  message: string;
}

export function parseAccountTransferResponse(status: number, body: string): AccountTransferResult {
  const lower = body.toLowerCase();
  if (status === 401 || lower.indexOf('sign in') >= 0 && lower.indexOf('ptu') < 0) {
    throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录后再转移', status);
  }
  if (lower.indexOf('4235') >= 0 || lower.indexOf('captcha') >= 0) {
    throw new RsiError(RsiErrorKind.PARSE, 'RSI 要求验证码，暂时转移不了，稍后再试');
  }
  if (lower.indexOf('incorrect password') >= 0 || lower.indexOf('invalid password') >= 0 ||
    lower.indexOf('wrong password') >= 0) {
    return { ok: false, message: '密码不正确，未发起转移' };
  }
  if (lower.indexOf('not eligible') >= 0 || lower.indexOf('not available') >= 0 ||
    lower.indexOf('ptu is offline') >= 0 || lower.indexOf('no access') >= 0) {
    return { ok: false, message: '当前账号无 PTU 资格或 PTU 未开放，未发起转移' };
  }
  if (lower.indexOf('copy') >= 0 && (lower.indexOf('email') >= 0 ||
    lower.indexOf('in progress') >= 0 || lower.indexOf('success') >= 0 ||
    lower.indexOf('complete') >= 0)) {
    return { ok: true, message: '已发起转移到 PTU，完成后 RSI 会发邮件通知，请查收邮箱' };
  }
  throw new RsiError(RsiErrorKind.PARSE,
    '转移账号响应无法识别（HTTP ' + status + '）：' + body.substring(0, 120));
}

export class AccountTransferService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  /** password 仅本次使用，调用方提交后立即清空输入框 */
  async transferToPtu(password: string): Promise<AccountTransferResult> {
    if (password.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入当前账号密码');
    }
    if (!this.http.session.isLoggedIn) {
      throw new RsiError(RsiErrorKind.AUTH, '未登录，请先登录再转移账号');
    }
    const form: Record<string, string> = { 'password': password };
    const resp: HttpResult = await this.http.webPostForm('account/ptu', form);
    return parseAccountTransferResponse(resp.status, resp.body);
  }
}
