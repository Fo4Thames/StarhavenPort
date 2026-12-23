/**
 * 服务卡片数据（纯函数，mock 同逻辑）：
 * 机库价值/信用点来自个人页概览真实缓存（profile_overview 信封），
 * 服务器状态来自 RSI 官方状态页 body 类名解析。不编造：无缓存明示登录后显示，
 * 状态页解析不出明示未知。
 */
import { formatAmount, formatUsd } from '../core/Theme';

export interface WidgetData {
  hangarValueText: string;
  creditText: string;
  handleText: string;
  updatedText: string;
  serverStatusText: string;
  serverOk: boolean;
}

export function emptyWidgetData(): WidgetData {
  return {
    hangarValueText: '—', creditText: '—', handleText: '登录后显示',
    updatedText: '', serverStatusText: '服务器状态检测中…', serverOk: false
  };
}

function numOf(v: Object | undefined): number {
  return typeof v === 'number' ? v as number : 0;
}

/** 解析 profile_overview 缓存信封 → 卡片数据；结构不对返回 undefined */
export function parseWidgetCache(raw: string, nowMs: number): WidgetData | undefined {
  if (raw.length === 0) { return undefined; }
  try {
    const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    const ov: Record<string, Object> | undefined =
      parsed['overview'] as Record<string, Object> | undefined;
    if (ov === undefined || typeof ov['handle'] !== 'string') { return undefined; }
    const savedAt: number = numOf(parsed['savedAt']);
    const hangarCents: number = numOf(ov['currentHangarValue']) > 0 ?
      numOf(ov['currentHangarValue']) : numOf(ov['hangarValue']);
    const out: WidgetData = emptyWidgetData();
    out.hangarValueText = formatUsd(hangarCents);
    out.creditText = formatAmount(numOf(ov['usd']));
    out.handleText = '@' + (ov['handle'] as string);
    if (savedAt > 0) {
      const mins: number = Math.floor((nowMs - savedAt) / 60000);
      out.updatedText = mins < 1 ? '刚刚更新' :
        mins < 60 ? mins.toString() + ' 分钟前更新' :
        mins < 1440 ? Math.floor(mins / 60).toString() + ' 小时前更新' :
        Math.floor(mins / 1440).toString() + ' 天前更新';
    }
    return out;
  } catch (e) {
    return undefined;
  }
}

/** RSI 状态页解析：body status-ok=正常；含 degraded/partial=部分异常；
 * maintenance=维护中；major/outage=故障；解析不出=未知（不假报正常） */
export function parseServerStatus(html: string): string {
  const body: RegExpMatchArray | null = html.match(new RegExp('<body[^>]*class="([^"]*)"'));
  const cls: string = body !== null ? body[1] : '';
  if (cls.indexOf('status-ok') >= 0) { return '服务器正常'; }
  if (cls.indexOf('maintenance') >= 0) { return '服务器维护中'; }
  if (cls.indexOf('degraded') >= 0 || cls.indexOf('partial') >= 0) { return '服务器部分异常'; }
  if (cls.indexOf('major') >= 0 || cls.indexOf('outage') >= 0 ||
    cls.indexOf('critical') >= 0) { return '服务器故障'; }
  return '服务器状态未知';
}

export function widgetDataRecord(d: WidgetData): Record<string, string | boolean> {
  return {
    'hangarValueText': d.hangarValueText,
    'creditText': d.creditText,
    'handleText': d.handleText,
    'updatedText': d.updatedText,
    'serverStatusText': d.serverStatusText,
    'serverOk': d.serverOk
  };
}
