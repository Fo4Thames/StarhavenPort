/**
 * 机库排序：自己的船优先（多船最新买的在最上、做特色大卡），
 * 升级包/有价物品次之，$0 小道具（夹克/三角旗等奖励）靠后。
 * 船判定通用：子项 kind 为 Ship/Vehicle、带保险、可升级，
 * 或标题为 Standalone Ship / 游戏包（含数字版+保险）；
 * BIS 夹克/三角旗这类只有 FPS/装饰子项、无保险的绝不误判为船。
 */
import { HangarItem } from '../../models/Models';

function lower(s: string): string { return s.toLowerCase(); }

export function isShipHangarItem(item: HangarItem): boolean {
  if (item.isUpgrade) { return false; } // CCU 升级包不是已拥有的船
  for (const sub of item.items) {
    const kind: string = lower(sub.kind).trim();
    if (kind === 'ship' || kind === 'vehicle' || kind === 'standalone ship' ||
      (kind.indexOf('ship') >= 0 && kind.indexOf('paint') < 0)) {
      return true;
    }
  }
  const name: string = lower(item.name);
  const contains: string = lower(item.contains);
  if (name.indexOf('standalone ship') >= 0 || name.indexOf('ship -') >= 0 ||
    name.indexOf('- ship') >= 0) {
    return true;
  }
  // 带保险的 pledge 基本是船/含船游戏包（速伦新手包 LTI 即此）
  if (item.insurance.length > 0) { return true; }
  if (item.canUpgrade) { return true; }
  // 游戏包：含数字版且标题是 package/starter pack
  if ((name.indexOf('package') >= 0 || name.indexOf('starter pack') >= 0) &&
    contains.indexOf('digital download') >= 0) {
    return true;
  }
  return false;
}

/** 0 船 / 1 升级包与有价物品 / 2 $0 小道具 */
export function hangarTier(item: HangarItem): number {
  if (isShipHangarItem(item)) { return 0; }
  if (item.isUpgrade || item.price > 0) { return 1; }
  return 2;
}

const MONTHS: Record<string, number> = {
  'january': 0, 'february': 1, 'march': 2, 'april': 3, 'may': 4, 'june': 5,
  'july': 6, 'august': 7, 'september': 8, 'october': 9, 'november': 10, 'december': 11,
  'jan': 0, 'feb': 1, 'mar': 2, 'apr': 3, 'jun': 5, 'jul': 6, 'aug': 7,
  'sep': 8, 'sept': 8, 'oct': 9, 'nov': 10, 'dec': 11
};

/** 日期字符串 -> 时间戳；解析不了返回 0（排后面，不乱序） */
export function hangarDateValue(item: HangarItem): number {
  const raw: string = item.date.trim();
  // ISO / 斜杠：2023-11-17、2023/11/17
  const iso: RegExpMatchArray | null = raw.match(new RegExp('^(\\d{4})[-/](\\d{1,2})[-/](\\d{1,2})'));
  if (iso !== null) {
    return Date.UTC(parseInt(iso[1]), parseInt(iso[2]) - 1, parseInt(iso[3]));
  }
  // 英文：November 17, 2023
  const en: RegExpMatchArray | null = raw.match(new RegExp('^([A-Za-z]+)\\s+(\\d{1,2}),?\\s+(\\d{4})'));
  if (en !== null) {
    const month: number | undefined = MONTHS[lower(en[1])];
    if (month !== undefined) {
      return Date.UTC(parseInt(en[3]), month, parseInt(en[2]));
    }
  }
  // 子项 insertTime 兜底（秒或毫秒都归一）
  let best: number = 0;
  for (const sub of item.items) {
    const t: number = sub.insertTime > 100000000000 ? sub.insertTime : sub.insertTime * 1000;
    if (t > best) { best = t; }
  }
  return best;
}

/**
 * 排序：船在前（最新买的船最上），其次升级包/有价物品，
 * $0 小道具靠后；同层内按日期新->旧、价格高->低、id 大->小。
 * 不改原数组。
 */
export function sortHangarItems(items: HangarItem[]): HangarItem[] {
  const out: HangarItem[] = items.slice();
  out.sort((a: HangarItem, b: HangarItem) => {
    const tierDiff: number = hangarTier(a) - hangarTier(b);
    if (tierDiff !== 0) { return tierDiff; }
    const dateDiff: number = hangarDateValue(b) - hangarDateValue(a);
    if (dateDiff !== 0) { return dateDiff; }
    if (b.price !== a.price) { return b.price - a.price; }
    return b.id - a.id;
  });
  return out;
}

/** 特色大卡 = 排序后第一艘船；无船返回 undefined（不拿小道具充大卡） */
export function featuredShip(items: HangarItem[]): HangarItem | undefined {
  const sorted: HangarItem[] = sortHangarItems(items);
  for (const item of sorted) {
    if (isShipHangarItem(item)) { return item; }
  }
  return undefined;
}
