/**
 * 主题色（蓝色，对齐最新版真机截图）+ 金额格式。
 * 深色模式跟随系统：颜色走资源限定符 base/dark，页面用 $r('app.color.xxx') 引用；
 * 此处常量仅用于不便走资源的场合（自绘图标描边、角标等），选深浅两模式都可读的色值。
 */
export class Theme {
  static readonly PRIMARY: string = '#2E7CD6';
  static readonly PRIMARY_LIGHT_BG: string = '#E3EEFA';
  static readonly PRICE_GREEN: string = '#2E9E4F';
  static readonly BADGE_RED: string = '#E5484D';
  static readonly TEXT_SECONDARY: string = '#8A8F98';
  static readonly TAB_INACTIVE: string = '#8A8F98';
}

/** 美分 → $x.xx（两位小数）。消费额/机库价值/卡片价格统一走这里。 */
export function formatUsd(cents: number): string {
  return '$' + (cents / 100).toFixed(2);
}

/** 美分 → x.xx（无 $，信用点用）。 */
export function formatAmount(cents: number): string {
  return (cents / 100).toFixed(2);
}
