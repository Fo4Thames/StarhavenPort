/**
 * 商店目录：原版 store GraphQL（catalog.dart CatalogReq + catalog_types.dart 分类 ID）。
 * 只浏览，购买二期。价格 nativePrice.amount 美分，discounted 为折后美分（catalog_price.dart）。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { ItemNames, TitleTranslation } from '../i18n/ItemNames';
import { ShopItem } from '../../models/Models';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { LocalCache, CACHE_SCHEMA_VERSION, isCacheUsable, isCacheFresh } from '../../core/cache/LocalCache';

export const SHOP_CATEGORY_LABELS: string[] = ['舰船', '涂装', '装备', '订阅', '游戏包', '附加', '组合'];
/** catalog_types.dart: standAloneShip72 paints268 gear289 subscriber65 package45 addOns3 combo46 */
export const SHOP_CATEGORY_IDS: string[] = ['72', '268', '289', '65', '45', '3', '46'];

const CATALOG_QUERY: string = `mutation UpdateCatalogQueryMutation($storeFront: String, $query: SearchQuery!) {
  store(name: $storeFront, browse: true) {
    listing: search(query: $query) { resources { ...TyItemFragment __typename } __typename }
    __typename
  }
}
fragment TyItemFragment on TyItem {
  id name title subtitle url excerpt type
  media { thumbnail { slideshow storeSmall __typename } __typename }
  nativePrice { amount discounted discountDescription __typename }
  price { amount discounted __typename }
  stock { unlimited show available qty __typename }
  tags { name __typename }
  ... on TySku { label isWarbond isPackage isVip __typename }
  ... on TyProduct { isVip __typename }
  ... on TyBundle { isVip __typename }
  __typename
}`;

function str(v: Object | undefined): string { return typeof v === 'string' ? v : ''; }
function num(v: Object | undefined): number { return typeof v === 'number' ? v : 0; }
function bool(v: Object | undefined): boolean { return v === true; }
function obj(v: Object | undefined): Record<string, Object> {
  return (v !== undefined && typeof v === 'object') ? v as Record<string, Object> : {};
}
export function absolutize(url: string): string {
  if (url.startsWith('//')) { return 'https:' + url; }
  if (url.startsWith('/')) { return 'https://robertsspaceindustries.com' + url; }
  return url;
}

export class ShopService {
  private http: RsiHttpClient;
  private itemNames: ItemNames;
  private titleTranslation: TitleTranslation;
  private cache: Map<string, ShopItem[]> = new Map();

  constructor(http: RsiHttpClient, itemNames: ItemNames, titleTranslation: TitleTranslation) {
    this.http = http; this.itemNames = itemNames; this.titleTranslation = titleTranslation;
  }

  private localCache: LocalCache | undefined = undefined;
  /** 每分类独立保存时间（旧实现全分类共用一个，年龄文案会串） */
  private savedAtByCategory: Map<string, number> = new Map();
  attachCache(cache: LocalCache): void { this.localCache = cache; }

  cacheSavedAt(categoryIndex: number): number {
    return this.savedAtByCategory.get(SHOP_CATEGORY_IDS[categoryIndex]) ?? 0;
  }

  /** 15 分钟内视为新鲜，进页/切分类可跳过网络（手动刷新强制） */
  isFresh(categoryIndex: number): boolean {
    return isCacheFresh(this.cacheSavedAt(categoryIndex), Date.now(), 15 * 60 * 1000);
  }

  cached(categoryIndex: number): ShopItem[] {
    const mem: ShopItem[] = this.cache.get(SHOP_CATEGORY_IDS[categoryIndex]) ?? [];
    if (mem.length > 0) { return mem; }
    if (this.localCache !== undefined) {
      try {
        const raw: string = this.localCache.read('shop_' + SHOP_CATEGORY_IDS[categoryIndex]);
        if (raw.length > 0) {
          const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
          const items: ShopItem[] = parsed['items'] as ShopItem[];
          const savedAt: number = typeof parsed['savedAt'] === 'number' ? parsed['savedAt'] as number : 0;
          const version: number = typeof parsed['version'] === 'number' ? parsed['version'] as number : 0;
          // 失效检查：无版本（旧格式）/超 3 天/结构损坏 -> 清文件当无缓存
          if (!isCacheUsable(version, savedAt, Date.now(), 3 * 24 * 3600 * 1000) ||
            !Array.isArray(items) || items.length === 0 ||
            typeof items[0].id !== 'string' || typeof items[0].name !== 'string') {
            this.localCache.clear('shop_' + SHOP_CATEGORY_IDS[categoryIndex]);
            return [];
          }
          this.cache.set(SHOP_CATEGORY_IDS[categoryIndex], items);
          this.savedAtByCategory.set(SHOP_CATEGORY_IDS[categoryIndex], savedAt);
          return items;
        }
      } catch (e) {
      console.error('shop cache parse failed');
      this.localCache.clear('shop_' + SHOP_CATEGORY_IDS[categoryIndex]);
    }
    }
    return [];
  }
  /** 退出/失效：内存 + 文件全清，避免换号看到上一账号的商店缓存 */
  clearCache(): void {
    this.cache.clear();
    this.savedAtByCategory.clear();
    if (this.localCache !== undefined) {
      for (const id of SHOP_CATEGORY_IDS) { this.localCache.clear('shop_' + id); }
    }
  }

  private async fetchPage(productId: string, page: number): Promise<Object[]> {
    const sort: Record<string, Object> = { 'field': 'weight', 'direction': 'desc' };
    const products: string[] = [productId];
    const skus: Record<string, Object> = { 'products': products };
    const query: Record<string, Object> = { 'page': page, 'sort': sort, 'skus': skus };
    const variables: Record<string, Object> = { 'query': query };
    const body: string = await this.http.graphql(CATALOG_QUERY, variables);
    let root: Record<string, Object> = {};
    try { root = JSON.parse(body) as Record<string, Object>; }
    catch (e) { throw new RsiError(RsiErrorKind.PARSE, '商店目录解析失败'); }
    const errorsRaw: Object | undefined = root['errors'];
    if (Array.isArray(errorsRaw) && errorsRaw.length > 0) {
      const errors: Object[] = errorsRaw as Object[];
      const msg: string = str(obj(errors[0])['message']);
      if (msg.toLowerCase().indexOf('unauthor') >= 0) {
        throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录', 401);
      }
      throw new RsiError(RsiErrorKind.PARSE, '商店目录错误：' + msg);
    }
    const resourcesRaw: Object | undefined =
      obj(obj(obj(root['data'])['store'])['listing'])['resources'];
    return Array.isArray(resourcesRaw) ? resourcesRaw as Object[] : [];
  }

  async fetchCategory(categoryIndex: number,
    onProgress?: (loaded: number) => void): Promise<ShopItem[]> {
    const productId: string = SHOP_CATEGORY_IDS[categoryIndex];
    const all: ShopItem[] = [];
    const seen: Set<string> = new Set();
    // 4 页并发投机拉取，遇空页停（空页之后的同批结果丢弃），比串行快约 4 倍
    for (let start = 1; start <= 30; start += 4) {
      const batch: Promise<Object[]>[] = [];
      for (let page = start; page < start + 4 && page <= 30; page++) {
        batch.push(this.fetchPage(productId, page));
      }
      const results: Object[][] = await Promise.all(batch);
      let done = false;
      for (const resources of results) {
        if (resources.length === 0) { done = true; break; }
        for (const raw of resources) {
          const item: ShopItem = this.parseItem(raw, SHOP_CATEGORY_LABELS[categoryIndex]);
          if (item.id.length > 0 && !seen.has(item.id)) { seen.add(item.id); all.push(item); }
        }
      }
      if (onProgress !== undefined) { onProgress(all.length); }
      if (done) { break; }
    }
    all.sort((a: ShopItem, b: ShopItem) => a.priceCents - b.priceCents);
    this.cache.set(productId, all);
    if (this.localCache !== undefined && all.length > 0) {
      const savedAt: number = Date.now();
      this.savedAtByCategory.set(productId, savedAt);
      const payload: Record<string, Object> = {
        'version': CACHE_SCHEMA_VERSION, 'savedAt': savedAt, 'items': all as Object
      };
      this.localCache.write('shop_' + productId, JSON.stringify(payload));
    }
    return all;
  }

  private parseItem(raw: Object, category: string): ShopItem {
    const r: Record<string, Object> = obj(raw);
    const thumb: Record<string, Object> = obj(obj(r['media'])['thumbnail']);
    const nativePrice: Record<string, Object> = obj(r['nativePrice']);
    const price: Record<string, Object> = obj(r['price']);
    const stock: Record<string, Object> = obj(r['stock']);
    const title: string = str(r['title']).length > 0 ? str(r['title']) : str(r['name']);
    const byTitle: string = this.titleTranslation.translateTitle(title);
    const chinese: string = byTitle !== title ? byTitle : this.itemNames.translateHangarTitle(title);
    const amount: number = num(nativePrice['amount']) > 0 ? num(nativePrice['amount']) : num(price['amount']);
    let discounted: number = num(nativePrice['discounted']);
    if (discounted <= 0 || discounted >= amount) { discounted = 0; }
    const tagsRaw: Object | undefined = r['tags'];
    const tags: string[] = [];
    if (Array.isArray(tagsRaw)) {
      const tagList: Object[] = tagsRaw as Object[];
      for (const t of tagList) {
        const tagObj: Object = t;
        const n: string = str(obj(tagObj)['name']);
        if (n.length > 0) { tags.push(n); }
      }
    }
    return {
      id: str(r['id']), name: title, chineseName: chinese,
      image: absolutize(str(thumb['storeSmall']).length > 0 ? str(thumb['storeSmall']) : str(thumb['slideshow'])),
      kindTag: str(r['type']), priceCents: amount, discountedCents: discounted,
      category: category, subtitle: str(r['subtitle']), excerpt: str(r['excerpt']),
      url: absolutize(str(r['url'])), tags: tags,
      isWarbond: bool(r['isWarbond']), isPackage: bool(r['isPackage']), isVip: bool(r['isVip']),
      stockAvailable: bool(stock['unlimited']) || bool(stock['available']) || num(stock['qty']) > 0
    };
  }
}
