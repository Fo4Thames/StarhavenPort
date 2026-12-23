/**
 * 终端数据：Wiki 公共 API /api/vehicles 免登录线（原版 GameVehicleRepo 同源）。
 * 2026-12-22 真机校准：旧实现用 /api/shipmatrix/vehicles + camelCase 字段假设，
 * 该端点实际返回 snake_case 且根本没有图片字段，故终端无图/无定位标签。
 * /api/vehicles 实际字段：images[].thumbnail_url、uex_prices.purchase[].price_buy
 * （aUEC，原版取各终端最高购买价）、foci[].zh_CN、class_name（走 item_names 汉化）、
 * msrp、pledge_url、cargo_capacity、production_status.zh_CN、size.zh_CN。
 * 分类：载具走 /api/vehicles；舰载/单兵/配件/护盾/冷却器为占位分类，
 * TODO 数据源（Wiki /api/vehicle-items 等端点），首版返回空并由 UI 显示占位。
 * 汉化：class_name 经 ItemNames 查表，未命中再试标题翻译表，最后回退英文；
 * 标题翻译表完整数据不在原仓库、不用作者更新服务器（见 ItemNames 注释）。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { TerminalItem, TerminalCategory } from '../../models/Models';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { ItemNames, TitleTranslation } from '../i18n/ItemNames';
import { LocalCache, CACHE_SCHEMA_VERSION, isCacheUsable, isCacheFresh } from '../../core/cache/LocalCache';

const WIKI_BASE: string = 'https://api.star-citizen.wiki';

interface WikiLocalizedRaw { en_EN?: string; zh_CN?: string; }
interface WikiManufacturerRaw { name?: string; }
interface WikiImageRaw { thumbnail_url?: string; original_url?: string; }
interface WikiUexPriceRaw { price_buy?: number; }
interface WikiUexRaw { purchase?: WikiUexPriceRaw[]; }

export interface WikiVehicleRaw {
  id?: number; name?: string; slug?: string; class_name?: string;
  cargo_capacity?: number; msrp?: number; pledge_url?: string;
  manufacturer?: WikiManufacturerRaw;
  images?: WikiImageRaw[];
  uex_prices?: WikiUexRaw;
  foci?: WikiLocalizedRaw[];
  type?: WikiLocalizedRaw;
  production_status?: WikiLocalizedRaw;
  size?: WikiLocalizedRaw;
  description?: WikiLocalizedRaw;
}
interface WikiMetaRaw { current_page?: number; last_page?: number; per_page?: number; total?: number; }
interface WikiPageRaw { data?: WikiVehicleRaw[]; meta?: WikiMetaRaw; }

function localized(v: WikiLocalizedRaw | undefined): string {
  if (v === undefined) {
    return '';
  }
  const zh = v.zh_CN ?? '';
  return zh.length > 0 ? zh : (v.en_EN ?? '');
}

function firstImageUrl(r: WikiVehicleRaw): string {
  const images = r.images;
  if (images === undefined || images.length === 0) {
    return '';
  }
  const thumb = images[0].thumbnail_url ?? '';
  return thumb.length > 0 ? thumb : (images[0].original_url ?? '');
}

/** aUEC：UEX 各终端最高购买价（照原版 database_page._auec） */
function auecPrice(r: WikiVehicleRaw): number {
  let best = 0;
  const purchases = r.uex_prices?.purchase ?? [];
  for (const p of purchases) {
    const b = p.price_buy ?? 0;
    if (b > best) {
      best = b;
    }
  }
  return Math.round(best);
}

/** 纯解析函数（mock 自测同逻辑，见 tools/mock-tests） */
export function parseTerminalVehicles(rows: WikiVehicleRaw[],
  translate: (name: string, className: string) => string): TerminalItem[] {
  const out: TerminalItem[] = [];
  const seen = new Set<string>();
  for (const r of rows) {
    const name = r.name ?? '';
    if (name.length === 0) { continue; }
    const key = (r.id ?? 0).toString() + '|' + name;
    if (seen.has(key)) { continue; }
    seen.add(key);
    const tags: string[] = [];
    const foci = r.foci ?? [];
    for (const f of foci) {
      const t = localized(f);
      if (t.length > 0 && tags.indexOf(t) < 0) { tags.push(t); }
    }
    const typeTag = localized(r.type);
    if (typeTag.length > 0 && tags.indexOf(typeTag) < 0) { tags.push(typeTag); }
    out.push({
      id: r.id ?? 0, name: name,
      chineseName: translate(name, r.class_name ?? ''),
      manufacturer: r.manufacturer?.name ?? '', roleTags: tags,
      image: firstImageUrl(r),
      auecPrice: auecPrice(r), usdPriceCents: Math.round((r.msrp ?? 0) * 100),
      productionStatus: localized(r.production_status), size: localized(r.size),
      cargoCapacity: r.cargo_capacity ?? 0, pledgeUrl: r.pledge_url ?? '',
      description: localized(r.description), category: TerminalCategory.VEHICLE
    });
  }
  return out;
}

export class TerminalService {
  private http: RsiHttpClient;
  private itemNames: ItemNames;
  private titleTranslation: TitleTranslation;
  constructor(http: RsiHttpClient, itemNames: ItemNames, titleTranslation: TitleTranslation) {
    this.http = http; this.itemNames = itemNames; this.titleTranslation = titleTranslation;
  }
  private translate(name: string, className: string): string {
    if (className.length > 0) {
      const byClass = this.itemNames.translateItem(className);
      if (byClass !== className) { return byClass; }
    }
    const byTitle = this.titleTranslation.translateTitle(name);
    if (byTitle !== name) { return byTitle; }
    const byItem = this.itemNames.translateItem(name);
    if (byItem !== name) { return byItem; }
    // 船名提示表（涂装条目提取）+ 变体后缀保留英文
    return this.itemNames.translateHangarTitle(name);
  }
  /** 最近一次拉取说明（部分失败/总数），供终端状态文案 */
  lastFetchNote: string = '';
  private cache: LocalCache | undefined = undefined;
  private memory: TerminalItem[] = [];
  cacheSavedAt: number = 0;

  attachCache(cache: LocalCache): void { this.cache = cache; }

  /** 6 小时内视为新鲜，进页可跳过网络（手动刷新强制） */
  isFresh(): boolean {
    return isCacheFresh(this.cacheSavedAt, Date.now(), 6 * 3600 * 1000);
  }

  clearCache(): void {
    this.memory = [];
    this.cacheSavedAt = 0;
    if (this.cache !== undefined) { this.cache.clear('terminal_vehicles'); }
  }

  /** 先显缓存：内存优先，其次本地文件；无缓存返回空 */
  cachedItems(): TerminalItem[] {
    if (this.memory.length > 0) { return this.memory; }
    if (this.cache !== undefined) {
      try {
        const raw: string = this.cache.read('terminal_vehicles');
        if (raw.length > 0) {
          const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
          const items: TerminalItem[] = parsed['items'] as TerminalItem[];
          const savedAt: number = typeof parsed['savedAt'] === 'number' ? parsed['savedAt'] as number : 0;
          const version: number = typeof parsed['version'] === 'number' ? parsed['version'] as number : 0;
          // 失效检查：无版本（旧格式）/超 7 天/结构损坏 -> 清文件当无缓存
          if (!isCacheUsable(version, savedAt, Date.now(), 7 * 24 * 3600 * 1000) ||
            !Array.isArray(items) || items.length === 0 ||
            typeof items[0].name !== 'string' || typeof items[0].chineseName !== 'string') {
            this.cache.clear('terminal_vehicles');
            return [];
          }
          this.memory = items;
          this.cacheSavedAt = savedAt;
          return items;
        }
      } catch (e) {
        console.error('terminal cache parse failed');
        this.cache.clear('terminal_vehicles');
      }
    }
    return [];
  }

  private saveCache(items: TerminalItem[]): void {
    this.memory = items;
    this.cacheSavedAt = Date.now();
    if (this.cache !== undefined && items.length > 0) {
      const payload: Record<string, Object> = {
        'version': CACHE_SCHEMA_VERSION, 'savedAt': this.cacheSavedAt, 'items': items as Object
      };
      this.cache.write('terminal_vehicles', JSON.stringify(payload));
    }
  }

  private async fetchPage(page: number): Promise<WikiPageRaw> {
    // 实测：page[size] 上限 50（传 200 也只回 50），meta.last_page 给总页数；
    // 旧实现按 rows<200 判末页，第一页就停，故真机只有 45 项
    const url = WIKI_BASE + '/api/vehicles?page[number]=' + page.toString() + '&page[size]=50';
    const result = await this.http.publicGet(url);
    if (result.status !== 200) {
      throw new RsiError(RsiErrorKind.HTTP, '终端接口第' + page.toString() + '页返回 ' + result.status.toString(), result.status);
    }
    try { return JSON.parse(result.body) as WikiPageRaw; }
    catch (e) { throw new RsiError(RsiErrorKind.PARSE, '终端数据解析失败（第' + page.toString() + '页）'); }
  }

  async fetchCategory(category: TerminalCategory,
    onProgress?: (loaded: number, total: number) => void): Promise<TerminalItem[]> {
    if (category !== TerminalCategory.VEHICLE) {
      // TODO: 舰载/单兵/配件/护盾/冷却器数据源未定，首版占位
      this.lastFetchNote = '';
      return [];
    }
    const first = await this.fetchPage(1);
    const lastPage = Math.min(first.meta?.last_page ?? 1, 20);
    const total = first.meta?.total ?? 0;
    const pages: WikiPageRaw[] = [first];
    const failedPages: number[] = [];
    // 其余页 3 并发分批拉（单页 payload 约 3MB，串行太慢、全并发太占带宽）；
    // 单页失败不丢已加载，记入 lastFetchNote
    for (let start = 2; start <= lastPage; start += 6) {
      const batch: Promise<WikiPageRaw>[] = [];
      const batchPages: number[] = [];
      for (let page = start; page < start + 6 && page <= lastPage; page++) {
        batchPages.push(page);
        batch.push(this.fetchPage(page).catch((e: Object) => {
          failedPages.push(page);
          const empty: WikiPageRaw = { data: [] };
          return empty;
        }));
      }
      const results = await Promise.all(batch);
      for (const r of results) { pages.push(r); }
      if (onProgress !== undefined) {
        let loaded = 0;
        for (const pg of pages) { loaded += (pg.data ?? []).length; }
        onProgress(loaded, total);
      }
    }
    const all: TerminalItem[] = [];
    const seen = new Set<string>();
    for (const pg of pages) {
      const items = parseTerminalVehicles(pg.data ?? [],
        (n: string, c: string) => this.translate(n, c));
      for (const it of items) {
        const key = it.id.toString() + '|' + it.name;
        if (seen.has(key)) { continue; }
        seen.add(key);
        all.push(it);
      }
    }
    this.lastFetchNote = failedPages.length > 0 ?
      '（第 ' + failedPages.join(',') + ' 页拉取失败，已显示其余）' : '';
    if (all.length > 0) { this.saveCache(all); }
    return all;
  }
}
