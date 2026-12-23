/**
 * 礼物兑换：GraphQL promotionalCode.validate（照原版 promote.dart）。
 * 原版兑换码列表由原作者服务器下发（cirno promotion/all），星泊港纯客户端
 * 不用作者服务器，改为手动输入兑换码 + 活动 ID（promo id）。
 * validate 即领取动作（原版 isValid=true 即领取成功），提交前页面二次确认。
 * GraphQL errors / 非 JSON / 缺字段全部显式抛出，不吞错。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';

export interface GiftRedeemResult {
  isValid: boolean;
  error: string;
}

const PROMOTE_QUERY: string =
  'query PromotionCodeQuery($code: String!, $id: ID!){promotionalCode{validate(query:{code:$code,id:$id}){isValid error}}}';

function obj(v: Object | undefined): Record<string, Object> {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return {};
}

function hasObj(v: Object | undefined): boolean {
  return v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v);
}

function str(v: Object | undefined): string {
  return typeof v === 'string' ? v as string : '';
}

export function parseGiftRedeemResponse(body: string): GiftRedeemResult {
  let root: Record<string, Object> = {};
  try {
    root = JSON.parse(body) as Record<string, Object>;
  } catch (e) {
    throw new RsiError(RsiErrorKind.PARSE,
      '礼物兑换响应非 JSON：' + body.substring(0, 120));
  }
  const errorsRaw: Object | undefined = root['errors'];
  if (Array.isArray(errorsRaw) && errorsRaw.length > 0) {
    const messages: string[] = [];
    for (const err of errorsRaw as Object[]) {
      const msg = str(obj(err)['message']);
      messages.push(msg.length > 0 ? msg : 'GraphQL error');
    }
    const joined = messages.join('；');
    const lower = joined.toLowerCase();
    if (lower.indexOf('4235') >= 0 || lower.indexOf('registration') >= 0) {
      throw new RsiError(RsiErrorKind.PARSE,
        'RSI 要求验证码，暂时兑换不了，稍后再试');
    }
    throw new RsiError(RsiErrorKind.PARSE, '礼物兑换错误：' + joined);
  }
  const validateRaw: Object | undefined =
    obj(obj(root['data'])['promotionalCode'])['validate'];
  if (!hasObj(validateRaw)) {
    throw new RsiError(RsiErrorKind.PARSE,
      '礼物兑换解析失败：响应缺少 data.promotionalCode.validate');
  }
  const validate = obj(validateRaw);
  return {
    isValid: validate['isValid'] === true,
    error: str(validate['error'])
  };
}

export class GiftRedeemService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  async redeem(codeRaw: string, idRaw: string): Promise<GiftRedeemResult> {
    const code = codeRaw.trim();
    const id = idRaw.trim();
    if (code.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入兑换码');
    }
    if (id.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入活动 ID');
    }
    const variables: Record<string, Object> = { 'code': code, 'id': id };
    const body: string = await this.http.graphql(PROMOTE_QUERY, variables);
    return parseGiftRedeemResponse(body);
  }
}
