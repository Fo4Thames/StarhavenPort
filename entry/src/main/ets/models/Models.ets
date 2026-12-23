/**
 * 星泊港数据模型。
 * 字段来源（原作者 Dart 模型，只读参考，AGPLv3）：
 * - HangarItem/HangarSubItem: lib/src/datasource/models/hangar.dart
 * - BuybackItem: lib/src/datasource/models/buyback.dart
 * - AccountOverview: lib/src/datasource/models/user.dart（剔除 password/rsiToken/rsiDevice，
 *   凭据只进 CredentialVault，绝不进 UI 模型）
 * - TerminalItem: 终端截图字段 + Wiki Ship Matrix（报告 4.2）；aUEC 价来源未定，见 TODO
 * 约定：价格为美分整数（price）；日期保留原始字符串；可选字段用 ?。
 * DeepSeek deepseek-flash 已交叉核对 Dart->ArkTS 类型映射（1 次调用）。
 */
export interface LauncherLoginData { session_id?: string; device_id?: string; }
export interface LauncherLoginResponse {
  success: number; code: string; msg: string; data?: LauncherLoginData;
}
export interface AccountInfo {
  isAnonymous: boolean; displayName: string; nickname: string; email: string;
  hasGamePackage: boolean; referralCode: string; avatar: string;
}
/** 我的页概览（user.dart 子集，无凭据字段） */
export interface AccountOverview {
  handle: string; name: string; email: string; profileImage: string;
  referralCode: string; referralCount: number; referralProspectCount: number;
  newReferralsCount: number; usd: number; uec: number; rec: number;
  hangarValue: number; currentHangarValue: number; totalSpent: number;
  organizationName: string; registerTimeString: string; hasGamePackage: boolean;
}
export interface HangarSubItem {
  id: string; image: string; packageId: number; title: string; kind: string;
  subtitle: string; insertTime: number; chineseTitle?: string; chineseSubtitle?: string;
  price: number; fromShipPrice: number; toShipPrice: number;
}
export interface HangarItem {
  id: number; idList: number[]; name: string; chineseName?: string; image: string;
  number: number; status: string; tags: string[];
  /** 原始日期字符串，如 "January 01, 2024"（Dart: date） */
  date: string; contains: string;
  /** 美分整数；含 UEC 的 pledge 记 0（照原版规则） */
  price: number; insurance: string; alsoContains: string; items: HangarSubItem[];
  isUpgrade: boolean; ownedBy: string; currentPrice: number;
  /** Dart 原字段名 canGit（疑似 canGift 笔误），星泊港用 canGift */
  canGift: boolean; canReclaim: boolean; canUpgrade: boolean; page: number;
}
export interface HangarParseResult {
  items: HangarItem[]; skipped: number; totalPages: number;
  /** 调试：第一条解析失败行的原始 HTML 前 500 字符（仅本机页面显示，勿外发） */
  debugSample?: string;
}
export interface BuybackItem {
  id: number; title: string; chineseName?: string; image: string;
  date: number; contains: string; alsoContains: string; insertTime: number;
  isUpgrade: boolean; url?: string; price: number; number: number; idList: number[];
  /** 回购页若带 .with-images 子项则保留真实子项图；旧缓存可缺省 */
  items?: HangarSubItem[];
}
export interface BuybackParseResult { items: BuybackItem[]; skipped: number; totalPages: number; }
/** 终端分类（对齐最新版截图页签） */
export enum TerminalCategory {
  VEHICLE = 'vehicle',
  SHIP_COMPONENT = 'shipComponent',
  PERSONAL = 'personal',
  ATTACHMENT = 'attachment',
  SHIELD = 'shield',
  COOLER = 'cooler'
}
/** 终端卡片模型：图/中文名/厂商/定位标签/aUEC 价/美元价 */
export interface TerminalItem {
  id: number; name: string; chineseName: string; manufacturer: string;
  roleTags: string[]; image: string;
  /** 游戏内 aUEC 价；Wiki Ship Matrix 无此字段，TODO 数据源（见 TerminalService） */
  auecPrice: number;
  /** 美元价（美分），Wiki msrp 换算 */
  usdPriceCents: number; productionStatus: string; size: string;
  cargoCapacity: number; pledgeUrl: string; description: string;
  category: TerminalCategory;
}
export interface ShipMatrixVehicle {
  id: number; name: string; slug: string; manufacturer: string;
  productionStatus: string; size: string; cargoCapacity: number;
  msrp: number; pledgeUrl: string; description: string;
}
/** 商店占位模型（二期接商店 GraphQL，报告 4.1） */
export interface ShopItem {
  id: string; name: string; chineseName: string; image: string;
  kindTag: string; priceCents: number; discountedCents: number; category: string;
  subtitle: string; excerpt: string; url: string; tags: string[];
  isWarbond: boolean; isPackage: boolean; isVip: boolean; stockAvailable: boolean;
}
