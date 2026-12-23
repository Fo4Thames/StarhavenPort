/**
 * 机库抓取：GET account/pledges?page=N 分页（报告第 3 节）。
 * 原版 10 页并发；首版串行拉取降风控，TODO(真机) 评估限流后再并发。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { HangarItem, BuybackItem } from '../../models/Models';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { parseHangarPage, parseTotalPages } from './HangarParser';
import { LocalCache, CACHE_SCHEMA_VERSION, isCacheUsable, isCacheFresh } from '../../core/cache/LocalCache';

export interface HangarFetchResult {
  items: HangarItem[];
  skipped: number;
  totalPages: number;
  debugSample?: string;
}

export class HangarService {
  private http: RsiHttpClient;
  /** 最近一次成功拉取的缓存（我的页机库价值/重复进页免重拉） */
  lastItems: HangarItem[] = [];
  lastDebugSample: string = '';
  lastBuyback: BuybackItem[] = [];
  private localCache: LocalCache | undefined = undefined;
  cacheSavedAt: number = 0;
  buybackCacheSavedAt: number = 0;

  attachCache(cache: LocalCache): void { this.localCache = cache; }

  /** 先显缓存机库（空机库也算有缓存，看 cacheSavedAt）；owner 不符/信封失效清文件。
   * 不缓存 debugSample（账号页面片段）。 */
  cachedItems(expectedOwner: string): HangarItem[] {
    if (this.lastItems.length > 0) { return this.lastItems; }
    const items: HangarItem[] | undefined =
      this.readList<HangarItem>('hangar_items', expectedOwner);
    if (items === undefined) { return []; }
    this.lastItems = items;
    return items;
  }

  cachedBuyback(expectedOwner: string): BuybackItem[] {
    if (this.lastBuyback.length > 0) { return this.lastBuyback; }
    const items: BuybackItem[] | undefined =
      this.readList<BuybackItem>('buyback_items', expectedOwner);
    if (items === undefined) { return []; }
    this.lastBuyback = items;
    return items;
  }

  buybackFresh(): boolean {
    return isCacheFresh(this.buybackCacheSavedAt, Date.now(), 15 * 60 * 1000);
  }

  private readList<T>(key: string, expectedOwner: string): T[] | undefined {
    if (this.localCache === undefined) { return undefined; }
    try {
      const raw: string = this.localCache.read(key);
      if (raw.length === 0) { return undefined; }
      const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const savedAt: number = typeof parsed['savedAt'] === 'number' ? parsed['savedAt'] as number : 0;
      const version: number = typeof parsed['version'] === 'number' ? parsed['version'] as number : 0;
      const owner: string = typeof parsed['owner'] === 'string' ? parsed['owner'] as string : '';
      const items: T[] = parsed['items'] as T[];
      if (!isCacheUsable(version, savedAt, Date.now(), 30 * 24 * 3600 * 1000) ||
        owner.length === 0 || !Array.isArray(items) ||
        (expectedOwner.length > 0 && owner !== expectedOwner)) {
        this.localCache.clear(key);
        return undefined;
      }
      if (key === 'hangar_items') { this.cacheSavedAt = savedAt; }
      else { this.buybackCacheSavedAt = savedAt; }
      return items;
    } catch (e) {
      console.error(key + ' cache parse failed');
      this.localCache.clear(key);
      return undefined;
    }
  }

  /** 中文名回填后再落盘一次，缓存先显即中文 */
  saveItemsCache(items: HangarItem[], owner: string): void {
    this.lastItems = items;
    if (this.localCache === undefined || owner.length === 0) { return; }
    this.cacheSavedAt = Date.now();
    const payload: Record<string, Object> = {
      'version': CACHE_SCHEMA_VERSION, 'savedAt': this.cacheSavedAt,
      'owner': owner, 'items': items as Object
    };
    this.localCache.write('hangar_items', JSON.stringify(payload));
  }

  saveBuybackCache(items: BuybackItem[], owner: string): void {
    this.lastBuyback = items;
    if (this.localCache === undefined || owner.length === 0) { return; }
    this.buybackCacheSavedAt = Date.now();
    const payload: Record<string, Object> = {
      'version': CACHE_SCHEMA_VERSION, 'savedAt': this.buybackCacheSavedAt,
      'owner': owner, 'items': items as Object
    };
    this.localCache.write('buyback_items', JSON.stringify(payload));
  }

  get lastTotalValueCents(): number {
    let sum = 0;
    for (const it of this.lastItems) {
      sum += it.price * it.number;
    }
    return sum;
  }

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  /** 切账号时只清内存（文件缓存按账号隔离保留，切回可先显） */
  resetMemory(): void {
    this.lastItems = [];
    this.lastDebugSample = '';
    this.lastBuyback = [];
    this.cacheSavedAt = 0;
    this.buybackCacheSavedAt = 0;
  }

  /** 移除/失效当前账号时清内存 + 其文件缓存 */
  clearCache(): void {
    this.resetMemory();
    if (this.localCache !== undefined) {
      this.localCache.clear('hangar_items');
      this.localCache.clear('buyback_items');
    }
  }

  /** pledges 页失效形态：401，或被重定向到登录页（无 list-items 且含 signin 标记）。
   * 真空机库页面仍有 list-items 容器，不会误判。 */
  private assertAuthedPage(status: number, body: string): void {
    if (status === 401) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录', 401);
    }
    if (body.indexOf('list-items') < 0 &&
      (body.indexOf('signin') >= 0 || body.indexOf('Sign In') >= 0)) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录');
    }
    if (status !== 200) {
      throw new RsiError(RsiErrorKind.HTTP, '机库页 HTTP ' + status.toString(), status);
    }
  }

  async fetchAll(onProgress?: (page: number, total: number) => void,
    owner: string = ''): Promise<HangarFetchResult> {
    const first = await this.http.webGet('account/pledges?page=0');
    this.assertAuthedPage(first.status, first.body);
    const totalPages = parseTotalPages(first.body);
    const all: HangarItem[] = [];
    const seen = new Set<number>();
    let skipped = 0;
    let debugSample = '';
    for (let page = 1; page <= totalPages; page++) {
      const result = await this.http.webGet('account/pledges?page=' + page.toString());
      this.assertAuthedPage(result.status, result.body);
      const parsed = parseHangarPage(result.body, page);
      skipped += parsed.skipped;
      if (debugSample.length === 0 && (parsed.debugSample ?? '').length > 0) {
        debugSample = parsed.debugSample as string;
      }
      for (const item of parsed.items) {
        if (!seen.has(item.id)) {
          seen.add(item.id);
          all.push(item);
        }
      }
      if (onProgress !== undefined) {
        onProgress(page, totalPages);
      }
    }
    this.lastItems = all;
    this.lastDebugSample = debugSample;
    if (this.localCache !== undefined && owner.length > 0) {
      this.cacheSavedAt = Date.now();
      const payload: Record<string, Object> = {
        'version': CACHE_SCHEMA_VERSION, 'savedAt': this.cacheSavedAt,
        'owner': owner, 'items': all as Object
      };
      this.localCache.write('hangar_items', JSON.stringify(payload));
    }
    return { items: all, skipped: skipped, totalPages: totalPages, debugSample: debugSample };
  }
}
