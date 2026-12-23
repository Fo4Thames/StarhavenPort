/**
 * 机库不可逆操作：熔毁 / 赠送 / 撤回赠送 / 回购到购物车。
 * 协议照原版 api_service.dart（只读参考，AGPLv3）：
 * - 熔毁 POST api/account/reclaimPledge {pledge_id, current_password}
 * - 赠送 POST api/account/giftPledgeV2 {pledge_id, current_password, email, name}
 * - 撤回 POST api/account/cancelGift {pledge_id}
 * - 回购 POST api/store/buyBackPledge {id}（加入购物车，付款在购物车/官网完成）
 * 响应 BasicResponseBody {success, code, msg}：success=1 才算成功，
 * 其余一律抛错并带服务器 msg/code 原文，禁止误报成功。
 * 密码只在内存传参，不落盘不缓存；页面二次确认+身份验证后才调用。
 * 升级包回购原版走 setContextToken+upgrade GraphQL 令牌流，本服务不做，
 * 页面对升级包回购显式提示去官网，不假装成功。
 */
import { RsiHttpClient, HttpResult } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';

export interface HangarActionResult {
  success: boolean;
  code: string;
  msg: string;
}

function str(v: Object | undefined): string {
  return typeof v === 'string' ? v as string : '';
}

/** 解析 BasicResponseBody；非 JSON/缺 success/失败全部显式抛错带原文。纯函数，mock 镜像。 */
export function parseBasicResponse(body: string, actionLabel: string): HangarActionResult {
  let root: Record<string, Object> = {};
  try {
    root = JSON.parse(body) as Record<string, Object>;
  } catch (e) {
    throw new RsiError(RsiErrorKind.PARSE,
      actionLabel + '响应非 JSON：' + body.substring(0, 200));
  }
  const successRaw: Object | undefined = root['success'];
  const code: string = str(root['code']);
  const msg: string = str(root['msg']);
  if (typeof successRaw !== 'number') {
    throw new RsiError(RsiErrorKind.PARSE,
      actionLabel + '解析失败：响应缺少 success 字段：' + body.substring(0, 200));
  }
  if (successRaw !== 1) {
    const detail: string = (msg.length > 0 ? msg : '服务器未给出原因') +
      (code.length > 0 ? '（' + code + '）' : '');
    const lower: string = (msg + ' ' + code).toLowerCase();
    if (lower.indexOf('4235') >= 0 || lower.indexOf('captcha') >= 0) {
      throw new RsiError(RsiErrorKind.PARSE,
        'RSI 要求验证码，暂时操作不了，稍后再试（原文：' + detail + '）');
    }
    throw new RsiError(RsiErrorKind.PARSE, actionLabel + '失败：' + detail);
  }
  return { success: true, code: code, msg: msg };
}

export class HangarActionService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  private async post(path: string, payload: Record<string, Object>,
    actionLabel: string): Promise<HangarActionResult> {
    if (!this.http.session.isLoggedIn) {
      throw new RsiError(RsiErrorKind.AUTH, '未登录，请先登录');
    }
    const resp: HttpResult = await this.http.webPostJson(path, payload);
    if (resp.status === 401) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录', 401);
    }
    if (resp.status !== 200) {
      throw new RsiError(RsiErrorKind.HTTP,
        actionLabel + ' HTTP ' + resp.status.toString() + '：' + resp.body.substring(0, 200),
        resp.status);
    }
    return parseBasicResponse(resp.body, actionLabel);
  }

  /** 熔毁：pledge 换信用点，不可撤销（回购需另付，见回购页）。 */
  async reclaim(pledgeId: number, password: string): Promise<HangarActionResult> {
    if (pledgeId <= 0) {
      throw new RsiError(RsiErrorKind.PARSE, '熔毁失败：pledge 编号无效');
    }
    if (password.length === 0) {
      throw new RsiError(RsiErrorKind.PARSE, '熔毁失败：请输入当前账号密码');
    }
    const payload: Record<string, Object> = {
      'pledge_id': pledgeId.toString(),
      'current_password': password
    };
    return this.post('api/account/reclaimPledge', payload, '熔毁');
  }

  /** 赠送：发到对方邮箱，对方领取后不可撤销；未领取前可撤回。 */
  async gift(pledgeId: number, password: string, emailRaw: string,
    nameRaw: string): Promise<HangarActionResult> {
    const email: string = emailRaw.trim();
    if (pledgeId <= 0) {
      throw new RsiError(RsiErrorKind.PARSE, '赠送失败：pledge 编号无效');
    }
    if (password.length === 0) {
      throw new RsiError(RsiErrorKind.PARSE, '赠送失败：请输入当前账号密码');
    }
    if (email.indexOf('@') <= 0 || email.indexOf('.') < 0) {
      throw new RsiError(RsiErrorKind.PARSE, '赠送失败：对方邮箱格式不对');
    }
    const name: string = nameRaw.trim().length > 0 ? nameRaw.trim() : '星泊港用户';
    const payload: Record<string, Object> = {
      'pledge_id': pledgeId.toString(),
      'current_password': password,
      'email': email,
      'name': name
    };
    return this.post('api/account/giftPledgeV2', payload, '赠送');
  }

  /** 撤回未领取的赠送。 */
  async cancelGift(pledgeId: number): Promise<HangarActionResult> {
    if (pledgeId <= 0) {
      throw new RsiError(RsiErrorKind.PARSE, '撤回赠送失败：pledge 编号无效');
    }
    const payload: Record<string, Object> = { 'pledge_id': pledgeId.toString() };
    return this.post('api/account/cancelGift', payload, '撤回赠送');
  }

  /** 回购普通 pledge：加入购物车（不直接扣款，付款走购物车/官网）。 */
  async buybackToCart(pledgeId: number): Promise<HangarActionResult> {
    if (pledgeId <= 0) {
      throw new RsiError(RsiErrorKind.PARSE, '回购失败：pledge 编号无效');
    }
    const payload: Record<string, Object> = { 'id': pledgeId };
    return this.post('api/store/buyBackPledge', payload, '回购');
  }
}
