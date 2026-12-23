/**
 * 工具页：玩家搜索 + 邀请码查询（协议照原版已核口径）。
 * - 玩家搜索：GET citizens/<handle> HTML，404 页含
 *   "You are currently venturing unknown space" 为查无此人。
 *   ArkTS 无 DOM，按原版选择器语义做标签锚点扫描（写法仿 HangarParser）：
 *     头像 .left-col.profile .thumb img src
 *     名字 .left-col.profile .entry:first-child strong
 *     handle .left-col.profile .entry 列表第 2 项 .value
 *     第二个 div.left-col 的 .entry .value 依次 enlisted/location/fluency
 *     .member-visibility-restriction → 资料隐藏
 *     "NO MAIN ORG FOUND IN PUBLIC RECORDS" → 无主要组织
 *     否则组织 logo .right-col .thumb img、orgId .right-col .thumb a href split[2]、
 *     orgName .right-col .entry:first-child a、rank=.ranking span.active 个数、
 *     rankName .right-col .entry:nth-child(3) strong（即 entry 列表第 3 项）
 *   相对图补 https://robertsspaceindustries.com。
 *   核心字段（名字/handle/组织名）缺失即显式抛解析错误，不吞、不猜。
 * - 邀请查询：GraphQL referralCode.validate，captcha_token 传空串；
 *   cantValidateCaptcha=true 时由页面显式提示需验证码暂无法校验；
 *   GraphQL errors 全部显式抛出展示。
 * TODO(真机): citizens 页真实 HTML 校准锚点（属性值含 '>'、嵌套同名标签、
 *   publicGet 无 Cookie 是否被同意墙拦截）；邀请码在未登录/csrf 缺失时响应形态。
 */
import { RsiHttpClient, RSI_BASE, HttpResult } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { decodeEntities } from '../hangar/HangarParser';

export interface PlayerProfile {
  /** false=查无此人（404 特征文案），其余字段为空 */
  found: boolean;
  name: string;
  handle: string;
  avatar: string;
  enlisted: string;
  location: string;
  fluency: string;
  /** .member-visibility-restriction 存在：资料被隐藏 */
  hidden: boolean;
  hasOrg: boolean;
  orgId: string;
  orgName: string;
  orgLogo: string;
  /** .ranking span.active 个数 */
  rank: number;
  /** .ranking span 总数（展示星级分母） */
  rankTotal: number;
  rankName: string;
}

export interface ReferralResult {
  isValid: boolean;
  displayName: string;
  handle: string;
  avatar: string;
  nextRewardTitle: string;
  nextRewardImage: string;
  cantValidateCaptcha: boolean;
}

const NOT_FOUND_MARK: string = 'You are currently venturing unknown space';
const NO_ORG_MARK: string = 'NO MAIN ORG FOUND IN PUBLIC RECORDS';
const REFERRAL_QUERY: string =
  'query referralCode($query: ValidateReferralCodeInput!){referralCode{validate(query:$query){isValid displayname handle avatar nextReward{title image} cantValidateCaptcha}}}';

/** 相对 URL 补全：//host → https:，/path 与裸相对路径 → RSI 域名 */
export function absolutizeUrl(url: string): string {
  if (url.length === 0 || url.startsWith('http://') || url.startsWith('https://') ||
    url.startsWith('data:')) {
    return url;
  }
  if (url.startsWith('//')) {
    return 'https:' + url;
  }
  if (url.startsWith('/')) {
    return 'https://robertsspaceindustries.com' + url;
  }
  return RSI_BASE + url;
}

function stripTags(s: string): string {
  return decodeEntities(s.replace(new RegExp('<[^>]*>', 'g'), ' '))
    .replace(new RegExp('\\s+', 'g'), ' ').trim();
}

interface TagInfo {
  start: number;
  end: number; // '>' 的下标
  name: string;
  classTokens: string[];
}

/** 扫描全部开标签（属性值含 '>' 时会截断，真机校准点） */
function scanTags(html: string): TagInfo[] {
  const tags: TagInfo[] = [];
  let pos = html.indexOf('<');
  while (pos >= 0) {
    const end = html.indexOf('>', pos);
    if (end < 0) {
      break;
    }
    const tagText = html.substring(pos, end + 1);
    const nameMatch = tagText.match(new RegExp('^<([a-zA-Z][a-zA-Z0-9]*)'));
    if (nameMatch !== null) {
      const classMatch = tagText.match(new RegExp('[\\s]class\\s*=\\s*["\']([^"\']*)["\']'));
      const tokens: string[] = [];
      if (classMatch !== null) {
        for (const t of classMatch[1].split(new RegExp('\\s+'))) {
          if (t.length > 0) {
            tokens.push(t);
          }
        }
      }
      tags.push({ start: pos, end: end, name: nameMatch[1].toLowerCase(), classTokens: tokens });
    }
    pos = html.indexOf('<', end + 1);
  }
  return tags;
}

function hasToken(tag: TagInfo, token: string): boolean {
  return tag.classTokens.indexOf(token) >= 0;
}

/** 区间内 class 含全部 tokens 的标签（按文档序） */
function tagsWithClass(tags: TagInfo[], tokens: string[], from: number, to: number): TagInfo[] {
  const out: TagInfo[] = [];
  for (const tag of tags) {
    if (tag.start < from || tag.start >= to) {
      continue;
    }
    let ok = true;
    for (const token of tokens) {
      if (!hasToken(tag, token)) {
        ok = false;
        break;
      }
    }
    if (ok) {
      out.push(tag);
    }
  }
  return out;
}

function attrOf(html: string, tag: TagInfo, attr: string): string {
  const tagText = html.substring(tag.start, tag.end + 1);
  const m = tagText.match(new RegExp('[\\s]' + attr + '\\s*=\\s*["\']([^"\']*)["\']'));
  return m !== null ? decodeEntities(m[1]) : '';
}

/** 元素内文本：开标签后到同名闭合标签（嵌套同名标签会提前截断，真机校准点） */
function innerText(html: string, tag: TagInfo, limit: number): string {
  const close = html.indexOf('</' + tag.name + '>', tag.end + 1);
  const end = close >= 0 && close < limit ? close : limit;
  return stripTags(html.substring(tag.end + 1, end));
}

/** 区间内第一个指定标签名的内文本 */
function firstTagText(html: string, tags: TagInfo[], name: string, from: number, to: number): string {
  for (const tag of tags) {
    if (tag.start >= from && tag.start < to && tag.name === name) {
      return innerText(html, tag, to);
    }
  }
  return '';
}

/** 区间内第一个 class 含 token 的元素内文本（如 .value） */
function firstClassText(html: string, tags: TagInfo[], token: string, from: number, to: number): string {
  const found = tagsWithClass(tags, [token], from, to);
  return found.length > 0 ? innerText(html, found[0], to) : '';
}

/** .thumb 之后第一个 img 的 src（补全为绝对 URL） */
function thumbImage(html: string, tags: TagInfo[], from: number, to: number): string {
  const thumbs = tagsWithClass(tags, ['thumb'], from, to);
  if (thumbs.length === 0) {
    return '';
  }
  for (const tag of tags) {
    if (tag.start > thumbs[0].start && tag.start < to && tag.name === 'img') {
      return absolutizeUrl(attrOf(html, tag, 'src'));
    }
  }
  return '';
}

/** .thumb 之后第一个 a 的 href */
function thumbHref(html: string, tags: TagInfo[], from: number, to: number): string {
  const thumbs = tagsWithClass(tags, ['thumb'], from, to);
  if (thumbs.length === 0) {
    return '';
  }
  for (const tag of tags) {
    if (tag.start > thumbs[0].start && tag.start < to && tag.name === 'a') {
      return attrOf(html, tag, 'href');
    }
  }
  return '';
}

/** entry 列表每项的区间 [start, end)，end 为下一项起点或区间末尾 */
function entryRanges(tags: TagInfo[], from: number, to: number): number[][] {
  const entries = tagsWithClass(tags, ['entry'], from, to);
  const ranges: number[][] = [];
  for (let i = 0; i < entries.length; i++) {
    const end = i + 1 < entries.length ? entries[i + 1].start : to;
    ranges.push([entries[i].start, end]);
  }
  return ranges;
}

function emptyProfile(found: boolean): PlayerProfile {
  return {
    found: found, name: '', handle: '', avatar: '', enlisted: '', location: '',
    fluency: '', hidden: false, hasOrg: false, orgId: '', orgName: '', orgLogo: '',
    rank: 0, rankTotal: 0, rankName: ''
  };
}

/** citizens 页 HTML → PlayerProfile；查无此人返回 found=false，结构不符显式抛错 */
export function parseCitizenProfile(html: string): PlayerProfile {
  if (html.indexOf(NOT_FOUND_MARK) >= 0) {
    return emptyProfile(false);
  }
  const tags = scanTags(html);
  const leftCols = tagsWithClass(tags, ['left-col'], 0, html.length);
  const profileCols = tagsWithClass(tags, ['left-col', 'profile'], 0, html.length);
  const rightCols = tagsWithClass(tags, ['right-col'], 0, html.length);
  if (profileCols.length === 0) {
    throw new RsiError(RsiErrorKind.PARSE,
      '玩家页解析失败：未找到 .left-col.profile（left-col ' + leftCols.length.toString() +
      ' 个，页面结构可能已变更）');
  }
  // 各区起点排序，区末尾为下一个区起点
  const sectionStarts: number[] = [];
  for (const t of leftCols) {
    sectionStarts.push(t.start);
  }
  for (const t of rightCols) {
    sectionStarts.push(t.start);
  }
  sectionStarts.sort((a: number, b: number) => a - b);
  const regionEnd = (start: number): number => {
    for (const s of sectionStarts) {
      if (s > start) {
        return s;
      }
    }
    return html.length;
  };

  const profile = emptyProfile(true);
  profile.hidden = tagsWithClass(tags, ['member-visibility-restriction'], 0, html.length).length > 0;

  const pStart = profileCols[0].start;
  const pEnd = regionEnd(pStart);
  profile.avatar = thumbImage(html, tags, pStart, pEnd);
  const pEntries = entryRanges(tags, pStart, pEnd);
  if (pEntries.length > 0) {
    profile.name = firstTagText(html, tags, 'strong', pEntries[0][0], pEntries[0][1]);
  }
  if (pEntries.length > 1) {
    profile.handle = firstClassText(html, tags, 'value', pEntries[1][0], pEntries[1][1]);
  }
  if (profile.name.length === 0 || profile.handle.length === 0) {
    throw new RsiError(RsiErrorKind.PARSE,
      '玩家页解析失败：名字/handle 缺失（profile entry ' + pEntries.length.toString() +
      ' 项，name=' + (profile.name.length > 0 ? profile.name : '空') +
      ' handle=' + (profile.handle.length > 0 ? profile.handle : '空') + '）');
  }

  // 第二个 div.left-col（文档序 leftCols[1]，照原版）：entry .value 依次 enlisted/location/fluency
  if (leftCols.length > 1) {
    const sStart = leftCols[1].start;
    const sEnd = regionEnd(sStart);
    const sEntries = entryRanges(tags, sStart, sEnd);
    const values: string[] = [];
    for (const range of sEntries) {
      values.push(firstClassText(html, tags, 'value', range[0], range[1]));
    }
    profile.enlisted = values.length > 0 ? values[0] : '';
    profile.location = values.length > 1 ? values[1] : '';
    profile.fluency = values.length > 2 ? values[2] : '';
  }

  // 组织：无组织标记优先；隐藏资料时组织区可能不存在，不判失败
  if (html.indexOf(NO_ORG_MARK) >= 0) {
    profile.hasOrg = false;
    return profile;
  }
  if (rightCols.length === 0) {
    if (profile.hidden) {
      profile.hasOrg = false;
      return profile;
    }
    throw new RsiError(RsiErrorKind.PARSE,
      '玩家页解析失败：未找到 .right-col 组织区，且无 NO MAIN ORG 标记');
  }
  const rStart = rightCols[0].start;
  const rEnd = regionEnd(rStart);
  profile.orgLogo = thumbImage(html, tags, rStart, rEnd);
  const href = thumbHref(html, tags, rStart, rEnd);
  // 原版 href.split('/')[2]（href 为 /orgs/<id> 形态）；绝对 URL 先剥域名再同法取
  const hrefPath = href.startsWith('https://robertsspaceindustries.com') ?
    href.substring('https://robertsspaceindustries.com'.length) : href;
  const hrefParts = hrefPath.split('/');
  profile.orgId = hrefParts.length > 2 ? hrefParts[2] : '';
  const rEntries = entryRanges(tags, rStart, rEnd);
  if (rEntries.length > 0) {
    profile.orgName = firstTagText(html, tags, 'a', rEntries[0][0], rEntries[0][1]);
  }
  if (profile.orgName.length === 0) {
    if (profile.hidden) {
      profile.hasOrg = false;
      return profile;
    }
    throw new RsiError(RsiErrorKind.PARSE,
      '玩家页解析失败：组织名缺失（right-col entry ' + rEntries.length.toString() + ' 项）');
  }
  profile.hasOrg = true;
  if (rEntries.length > 2) {
    profile.rankName = firstTagText(html, tags, 'strong', rEntries[2][0], rEntries[2][1]);
  }
  // rank：.ranking 区间内 span.active 个数（区间止于其后第一个 entry，避免串到别处 active）
  const rankings = tagsWithClass(tags, ['ranking'], rStart, rEnd);
  if (rankings.length > 0) {
    let rankEnd = rEnd;
    for (const range of rEntries) {
      if (range[0] > rankings[0].start) {
        rankEnd = range[0];
        break;
      }
    }
    for (const tag of tags) {
      if (tag.start > rankings[0].start && tag.start < rankEnd && tag.name === 'span') {
        profile.rankTotal++;
        if (hasToken(tag, 'active')) {
          profile.rank++;
        }
      }
    }
  }
  return profile;
}

function str(v: Object | undefined): string { return typeof v === 'string' ? v : ''; }
function bool(v: Object | undefined): boolean { return v === true; }
function obj(v: Object | undefined): Record<string, Object> {
  return (v !== undefined && v !== null && typeof v === 'object') ?
    v as Record<string, Object> : {};
}
function hasObj(v: Object | undefined): boolean {
  return v !== undefined && v !== null && typeof v === 'object';
}

/** 邀请查询 GraphQL 响应 → ReferralResult；errors/结构缺失显式抛错 */
export function parseReferralResponse(body: string): ReferralResult {
  let root: Record<string, Object> = {};
  try {
    root = JSON.parse(body) as Record<string, Object>;
  } catch (e) {
    throw new RsiError(RsiErrorKind.PARSE,
      '邀请查询响应非 JSON：' + body.substring(0, 120));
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
        'RSI 要求验证码，暂时查不了，稍后再试');
    }
    throw new RsiError(RsiErrorKind.PARSE, '邀请查询错误：' + joined);
  }
  const validateRaw: Object | undefined =
    obj(obj(root['data'])['referralCode'])['validate'];
  if (!hasObj(validateRaw)) {
    throw new RsiError(RsiErrorKind.PARSE,
      '邀请查询解析失败：响应缺少 data.referralCode.validate');
  }
  const validate = obj(validateRaw);
  const nextReward = obj(validate['nextReward']);
  return {
    isValid: bool(validate['isValid']),
    displayName: str(validate['displayname']),
    handle: str(validate['handle']),
    avatar: absolutizeUrl(str(validate['avatar'])),
    nextRewardTitle: str(nextReward['title']),
    nextRewardImage: absolutizeUrl(str(nextReward['image'])),
    cantValidateCaptcha: bool(validate['cantValidateCaptcha'])
  };
}

export class PlayerSearchService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  async searchPlayer(handleRaw: string): Promise<PlayerProfile> {
    const handle = handleRaw.trim();
    if (handle.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入玩家 Handle');
    }
    if (!new RegExp('^[A-Za-z0-9_.-]+$').test(handle)) {
      throw new RsiError(RsiErrorKind.UNKNOWN,
        'Handle 含非法字符（只允许字母/数字/下划线/连字符/点）：' + handle);
    }
    const result: HttpResult = await this.http.publicGet(RSI_BASE + 'citizens/' + handle);
    if (result.body.indexOf(NOT_FOUND_MARK) >= 0) {
      return emptyProfile(false);
    }
    if (result.status !== 200) {
      throw new RsiError(RsiErrorKind.HTTP,
        '玩家页请求失败（HTTP ' + result.status.toString() + '）', result.status);
    }
    return parseCitizenProfile(result.body);
  }
}

export class ReferralService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  async validateCode(codeRaw: string): Promise<ReferralResult> {
    const code = codeRaw.trim();
    if (code.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入邀请码');
    }
    const inner: Record<string, Object> = { 'captcha_token': '', 'code': code };
    const variables: Record<string, Object> = { 'query': inner };
    const body: string = await this.http.graphql(REFERRAL_QUERY, variables);
    return parseReferralResponse(body);
  }
}
