/**
 * 网页会话建立与账号信息：CSRF 刷新、account GraphQL、身份探针。
 * 依据拆解报告 2.4/2.5。billing/citizens HTML 抓取首版跳过（降级策略）。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { AccountInfo, AccountOverview } from '../../models/Models';
import { RsiError, RsiErrorKind, isAuthFailure } from '../../core/errors/LoginError';
import { LocalCache, CACHE_SCHEMA_VERSION, isCacheUsable } from '../../core/cache/LocalCache';

const ACCOUNT_QUERY: string = `query account {
  account {
    isAnonymous
    ... on RsiAuthenticatedAccount {
      displayname
      nickname
      email
      hasGamePackage
      referral_code
      avatar
      createdAt
    }
  }
}`;

// ArkTS 禁止接口内嵌匿名对象类型（arkts-no-obj-literals-as-types），逐层具名
interface AccountGraphQLAccount {
  isAnonymous?: boolean;
  displayname?: string;
  nickname?: string;
  email?: string;
  hasGamePackage?: boolean;
  referral_code?: string;
  avatar?: string;
  createdAt?: string;
}
interface AccountGraphQLData {
  account?: AccountGraphQLAccount;
}
interface AccountGraphQL {
  data?: AccountGraphQLData;
}

const CREDIT_QUERY: string = `query credit {
  customer {
    ledgerCredit: ledger(ledgerCode: "credit") { amount { value } }
    ledgerUec: ledger(ledgerCode: "uec") { amount { value } }
    ledgerRec: ledger(ledgerCode: "rec") { amount { value } }
  }
}`;

const REFERRAL_COUNT_QUERY: string =
  'query ReferralCountByCampaign($campaignId: ID!) { referralCountByCampaign(campaignId: $campaignId) }';

interface LedgerRaw { amount?: LedgerAmountRaw; }
interface LedgerAmountRaw { value?: number; }
interface CreditCustomerRaw {
  ledgerCredit?: LedgerRaw; ledgerUec?: LedgerRaw; ledgerRec?: LedgerRaw;
}
interface CreditGraphQLData { customer?: CreditCustomerRaw; }
interface CreditGraphQL { data?: CreditGraphQLData; }
interface ReferralGraphQLData { referralCountByCampaign?: number; }
interface ReferralGraphQL { data?: ReferralGraphQLData; }
interface GraphQLErrorRaw { message?: string; }
interface GraphQLErrorsRaw { errors?: GraphQLErrorRaw[]; }

/** GraphQL 顶层 errors 提取（原版每 query 都查 response.data["errors"] 并抛错；
 * 旧实现只看 data，query 报错时静默变全 0，是我的页全空的嫌疑之一） */
export function graphQLErrorText(body: string): string {
  try {
    const parsed = JSON.parse(body) as GraphQLErrorsRaw;
    const errs = parsed.errors ?? [];
    if (errs.length > 0) {
      return errs[0].message ?? 'GraphQL errors';
    }
  } catch (e) { return '响应非 JSON'; }
  return '';
}

function errText(e: Object): string {
  if (e instanceof RsiError) {
    return e.detail + (e.httpStatus > 0 ? '（HTTP ' + e.httpStatus.toString() + '）' : '');
  }
  const be = e as Record<string, Object>;
  return 'code=' + (be['code'] ?? 'none') + ' msg=' + (be['message'] ?? 'none');
}

export function normalizeAvatarUrl(url: string): string {
  const u: string = url.trim();
  if (u.startsWith('//')) { return 'https:' + u; }
  if (u.startsWith('/')) { return 'https://robertsspaceindustries.com' + u; }
  return u;
}

function stripTagsLocal(html: string): string {
  return html.replace(new RegExp('<[^>]*>', 'g'), ' ')
    .replace(new RegExp('&amp;', 'g'), '&')
    .replace(new RegExp('\\s+', 'g'), ' ').trim();
}

/** billing 页 .spent-line 最后一行首个子元素文本 → 美分（照原版 user_parser） */
export function parseTotalSpentCents(billingHtml: string): number {
  const parts = billingHtml.split('spent-line');
  if (parts.length < 2) {
    return 0;
  }
  const tail = parts[parts.length - 1].substring(0, 2000);
  const text = stripTagsLocal(tail);
  const m = text.replace(new RegExp(',', 'g'), '')
    .match(new RegExp('\\$\\s*([0-9]+(?:\\.[0-9]+)?)'));
  if (m === null) {
    return 0;
  }
  const v = parseFloat(m[1]);
  return isNaN(v) ? 0 : Math.round(v * 100);
}

/** citizens 页 .left-col 最后一个 .entry strong → 注册日期原文；组织名 .right-col .entry a */
export function parseCitizenPage(html: string): Record<string, string> {
  const out: Record<string, string> = { 'enlisted': '', 'orgName': '', 'image': '' };
  const leftParts = html.split('left-col');
  if (leftParts.length > 1) {
    const lastLeft = leftParts[leftParts.length - 1];
    const m = lastLeft.match(new RegExp('entry[^>]*>[\\s\\S]*?<strong[^>]*>([\\s\\S]*?)</strong>'));
    if (m !== null) {
      out['enlisted'] = stripTagsLocal(m[1]);
    }
    const img = html.match(new RegExp('thumb[^>]*>[\\s\\S]*?<img[^>]*src=["\']([^"\']+)["\']'));
    if (img !== null) {
      out['image'] = normalizeAvatarUrl(img[1]);
    }
  }
  const rightIdx = html.indexOf('right-col');
  if (rightIdx >= 0) {
    const right = html.substring(rightIdx, Math.min(html.length, rightIdx + 4000));
    const a = right.match(new RegExp('entry[^>]*>[\\s\\S]*?<a[^>]*>([\\s\\S]*?)</a>'));
    if (a !== null) {
      out['orgName'] = stripTagsLocal(a[1]);
    }
  }
  return out;
}

export class AccountService {
  private http: RsiHttpClient;
  current: AccountInfo | undefined = undefined;
  overview: AccountOverview | undefined = undefined;
  /** 最近一次 fetchOverview 各步失败汇总（空=全成功），供我的页状态文案 */
  overviewDiagnostics: string[] = [];
  private createdAt: string = '';
  private localCache: LocalCache | undefined = undefined;
  cacheSavedAt: number = 0;

  attachCache(cache: LocalCache): void { this.localCache = cache; }

  /** 先显缓存概览：owner 与当前账号不一致（换号）或信封失效则清文件返回 undefined。
   * 缓存不存邮箱/令牌/密码，恢复时 email 为空串，刷新后补齐。 */
  cachedOverview(expectedHandle: string): AccountOverview | undefined {
    if (this.overview !== undefined) { return this.overview; }
    if (this.localCache === undefined) { return undefined; }
    try {
      const raw: string = this.localCache.read('profile_overview');
      if (raw.length === 0) { return undefined; }
      const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const savedAt: number = typeof parsed['savedAt'] === 'number' ? parsed['savedAt'] as number : 0;
      const version: number = typeof parsed['version'] === 'number' ? parsed['version'] as number : 0;
      const owner: string = typeof parsed['owner'] === 'string' ? parsed['owner'] as string : '';
      if (!isCacheUsable(version, savedAt, Date.now(), 30 * 24 * 3600 * 1000) ||
        owner.length === 0 || (expectedHandle.length > 0 && owner !== expectedHandle)) {
        this.localCache.clear('profile_overview');
        return undefined;
      }
      const ov: AccountOverview = parsed['overview'] as AccountOverview;
      if (ov === undefined || typeof ov.handle !== 'string' || ov.handle !== owner) {
        this.localCache.clear('profile_overview');
        return undefined;
      }
      ov.email = '';
      ov.profileImage = normalizeAvatarUrl(ov.profileImage ?? '');
      this.overview = ov;
      this.cacheSavedAt = savedAt;
      return ov;
    } catch (e) {
      console.error('profile cache parse failed');
      this.localCache.clear('profile_overview');
      return undefined;
    }
  }

  /** 落盘概览（剔除邮箱）；机库价值回填后由个人页再调一次 */
  saveOverviewCache(overview: AccountOverview): void {
    if (this.localCache === undefined || overview.handle.length === 0) { return; }
    const copy: AccountOverview = {
      handle: overview.handle, name: overview.name, email: '',
      profileImage: normalizeAvatarUrl(overview.profileImage), referralCode: overview.referralCode,
      referralCount: overview.referralCount,
      referralProspectCount: overview.referralProspectCount,
      newReferralsCount: overview.newReferralsCount,
      usd: overview.usd, uec: overview.uec, rec: overview.rec,
      hangarValue: overview.hangarValue, currentHangarValue: overview.currentHangarValue,
      totalSpent: overview.totalSpent, organizationName: overview.organizationName,
      registerTimeString: overview.registerTimeString,
      hasGamePackage: overview.hasGamePackage
    };
    this.cacheSavedAt = Date.now();
    const payload: Record<string, Object> = {
      'version': CACHE_SCHEMA_VERSION, 'savedAt': this.cacheSavedAt,
      'owner': overview.handle, 'overview': copy as Object
    };
    this.localCache.write('profile_overview', JSON.stringify(payload));
  }

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  /** GET 首页 HTML 提取 csrf-token（报告 2.4 步骤 1） */
  async refreshCsrfToken(): Promise<string> {
    const result = await this.http.webGet('');
    const marker = 'csrf-token" content="';
    const idx = result.body.indexOf(marker);
    if (idx < 0) {
      throw new RsiError(RsiErrorKind.PARSE, '未找到 csrf-token，官网结构可能已变化');
    }
    const start = idx + marker.length;
    const end = result.body.indexOf('"', start);
    const token = result.body.substring(start, end);
    this.http.session.xsrfToken = token;
    return token;
  }

  async fetchAccount(): Promise<AccountInfo> {
    const body = await this.http.graphql(ACCOUNT_QUERY, {});
    const gqlErr = graphQLErrorText(body);
    if (gqlErr.length > 0) {
      const probe = new RsiError(RsiErrorKind.PARSE, gqlErr);
      if (isAuthFailure(probe)) {
        throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录');
      }
      throw new RsiError(RsiErrorKind.PARSE, 'account 查询失败：' + gqlErr);
    }
    let parsed: AccountGraphQL;
    try {
      parsed = JSON.parse(body) as AccountGraphQL;
    } catch (e) {
      throw new RsiError(RsiErrorKind.PARSE, '账号信息解析失败');
    }
    const acc = parsed.data?.account;
    if (acc === undefined || acc.isAnonymous === true) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录');
    }
    const info: AccountInfo = {
      isAnonymous: false,
      displayName: acc.displayname ?? '',
      nickname: acc.nickname ?? '',
      email: acc.email ?? '',
      hasGamePackage: acc.hasGamePackage ?? false,
      referralCode: acc.referral_code ?? '',
      avatar: normalizeAvatarUrl(acc.avatar ?? '')
    };
    this.current = info;
    this.createdAt = acc.createdAt ?? '';
    return info;
  }

  private async fetchCredit(diag: string[]): Promise<Record<string, number>> {
    const out: Record<string, number> = { 'usd': 0, 'uec': 0, 'rec': 0 };
    try {
      const body = await this.http.graphql(CREDIT_QUERY, {});
      const gqlErr = graphQLErrorText(body);
      if (gqlErr.length > 0) { throw new RsiError(RsiErrorKind.PARSE, gqlErr); }
      const parsed = JSON.parse(body) as CreditGraphQL;
      const c = parsed.data?.customer;
      if (c === undefined) { throw new RsiError(RsiErrorKind.PARSE, '响应无 customer 字段'); }
      out['usd'] = c.ledgerCredit?.amount?.value ?? 0;
      out['uec'] = c.ledgerUec?.amount?.value ?? 0;
      out['rec'] = c.ledgerRec?.amount?.value ?? 0;
    } catch (e) { diag.push('信用点/UEC/REC：' + errText(e as Object)); }
    return out;
  }

  private async fetchReferralCount(diag: string[]): Promise<number> {
    let total = 0;
    for (const campaignId of ['1', '2']) {
      try {
        const vars: Record<string, Object> = { 'campaignId': campaignId };
        const body = await this.http.graphql(REFERRAL_COUNT_QUERY, vars);
        const gqlErr = graphQLErrorText(body);
        if (gqlErr.length > 0) { throw new RsiError(RsiErrorKind.PARSE, gqlErr); }
        const parsed = JSON.parse(body) as ReferralGraphQL;
        total += parsed.data?.referralCountByCampaign ?? 0;
      } catch (e) { diag.push('邀请数(campaign ' + campaignId + ')：' + errText(e as Object)); }
    }
    return total;
  }

  /**
   * 我的页概览：account + credit + referral GraphQL 优先，
   * billing 页补消费额、citizens 页补注册时间/组织（照原版 user_parser）。
   * hangarValue/currentHangarValue 由机库拉取后回填（原版同理），此处保留旧值。
   */
  async fetchOverview(): Promise<AccountOverview> {
    const diag: string[] = [];
    // 照原版 user_parser：查概览前先刷新 CSRF（重启后 xsrf 不持久化，
    // 空 csrf 时部分 GraphQL/页面请求会被拒，旧实现漏了这步）
    try { await this.refreshCsrfToken(); }
    catch (e) { diag.push('CSRF 刷新：' + errText(e as Object)); }
    const info = await this.fetchAccount();
    const credit = await this.fetchCredit(diag);
    const referralCount = await this.fetchReferralCount(diag);
    let totalSpent = 0;
    try {
      const billing = await this.http.webGet('account/billing');
      if (billing.status !== 200) {
        throw new RsiError(RsiErrorKind.HTTP, 'billing 页 HTTP ' + billing.status.toString(), billing.status);
      }
      totalSpent = parseTotalSpentCents(billing.body);
      if (totalSpent === 0) { diag.push('消费额：billing 页未解析到 spent-line 金额'); }
    } catch (e) { diag.push('消费额：' + errText(e as Object)); }
    let enlisted = '';
    let orgName = '';
    let image = normalizeAvatarUrl(info.avatar);
    if (info.nickname.length > 0) {
      try {
        const citizen = await this.http.webGet('citizens/' + info.nickname);
        if (citizen.status !== 200) {
          throw new RsiError(RsiErrorKind.HTTP, 'citizens 页 HTTP ' + citizen.status.toString(), citizen.status);
        }
        const parsed = parseCitizenPage(citizen.body);
        enlisted = parsed['enlisted'] ?? '';
        orgName = parsed['orgName'] ?? '';
        if ((parsed['image'] ?? '').length > 0) {
          image = parsed['image'] as string;
        }
      } catch (e) { diag.push('注册时间/组织：' + errText(e as Object)); }
    }
    this.overviewDiagnostics = diag;
    const prev = this.overview;
    const overview: AccountOverview = {
      handle: info.nickname, name: info.displayName, email: info.email,
      profileImage: image, referralCode: info.referralCode,
      referralCount: referralCount, referralProspectCount: prev?.referralProspectCount ?? 0,
      newReferralsCount: prev?.newReferralsCount ?? 0,
      usd: credit['usd'] ?? 0, uec: credit['uec'] ?? 0, rec: credit['rec'] ?? 0,
      hangarValue: prev?.hangarValue ?? 0,
      currentHangarValue: prev?.currentHangarValue ?? 0,
      totalSpent: totalSpent, organizationName: orgName,
      registerTimeString: enlisted.length > 0 ? enlisted :
        (this.createdAt.length > 10 ? this.createdAt.substring(0, 10) : this.createdAt),
      hasGamePackage: info.hasGamePackage
    };
    this.overview = overview;
    this.saveOverviewCache(overview);
    return overview;
  }

  /** 切账号时只清内存（文件缓存按账号隔离保留，切回可先显） */
  resetMemory(): void {
    this.current = undefined;
    this.overview = undefined;
    this.overviewDiagnostics = [];
    this.createdAt = '';
    this.cacheSavedAt = 0;
  }

  /** 移除/失效当前账号时清内存 + 其文件缓存，避免旧概览残留展示 */
  clearCache(): void {
    this.resetMemory();
    if (this.localCache !== undefined) { this.localCache.clear('profile_overview'); }
  }

  /** 启动时校验登录态（报告 2.4 身份探针）：true=仍有效 */
  async probeIdentity(): Promise<boolean> {
    try {
      if (this.http.session.xsrfToken.length === 0) {
        await this.refreshCsrfToken();
      }
      const info = await this.fetchAccount();
      return !info.isAnonymous;
    } catch (e) {
      return false;
    }
  }
}
