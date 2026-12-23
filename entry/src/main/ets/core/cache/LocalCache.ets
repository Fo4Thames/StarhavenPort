/**
 * 本地文件缓存（cacheDir）：商店/终端/个人页/机库先显缓存、后台刷新。
 * 绝不存令牌/密码（个人页缓存另剔除邮箱）；账号类缓存带 owner 校验，
 * 退出/失效时清文件。读写失败静默降级为无缓存。
 * TODO(真机): fs 同步 API 形状核对（openSync/readSync/writeSync）。
 */
import { common } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';

/** 账号类缓存键：按当前账号分文件隔离；终端/商店目录为公共数据不隔离 */
const ACCOUNT_CACHE_KEYS: string[] = ['profile_overview', 'hangar_items', 'buyback_items'];

/** 账号缓存文件名（纯函数，mock 同逻辑）：scope 为空或公共键返回原键 */
export function scopedCacheKey(key: string, scope: string): string {
  if (scope.length === 0 || ACCOUNT_CACHE_KEYS.indexOf(key) < 0) { return key; }
  return key + '__' + scope;
}

export class LocalCache {
  private dir: string = '';
  /** 当前账号 id（AppState 切换/登录/退出时同步）；账号类缓存据此分文件 */
  private accountScope: string = '';

  init(context: common.UIAbilityContext): void {
    this.dir = context.cacheDir;
  }

  setAccountScope(scope: string): void {
    this.accountScope = scope;
  }

  get scope(): string { return this.accountScope; }

  private path(key: string): string {
    return this.dir + '/' + scopedCacheKey(key, this.accountScope) + '.json';
  }

  private legacyPath(key: string): string {
    return this.dir + '/' + key + '.json';
  }

  read(key: string): string {
    const scoped: string = this.readPath(this.path(key));
    if (scoped.length > 0) { return scoped; }
    // 多账号改造前的旧文件兜底：内容 owner 校验在服务层，错账号不会展示；
    // 首次 scoped 写入时删除旧文件，避免陈旧数据复活
    if (scopedCacheKey(key, this.accountScope) !== key) {
      return this.readPath(this.legacyPath(key));
    }
    return '';
  }

  private readPath(p: string): string {
    if (this.dir.length === 0) { return ''; }
    try {
      if (!fs.accessSync(p)) { return ''; }
      const stat: fs.Stat = fs.statSync(p);
      if (stat.size <= 0 || stat.size > 8 * 1024 * 1024) { return ''; }
      const file: fs.File = fs.openSync(p, fs.OpenMode.READ_ONLY);
      try {
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        fs.readSync(file.fd, buffer);
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        return decoder.decodeToString(new Uint8Array(buffer));
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('LocalCache read failed: ' + p);
      return '';
    }
  }

  write(key: string, value: string): void {
    if (this.dir.length === 0 || value.length === 0) { return; }
    try {
      const file: fs.File = fs.openSync(this.path(key),
        fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { fs.writeSync(file.fd, value); } finally { fs.closeSync(file); }
      // scoped 写入成功后清掉改造前旧文件，防止旧账号数据被兜底读回
      if (scopedCacheKey(key, this.accountScope) !== key) {
        const legacy: string = this.legacyPath(key);
        if (fs.accessSync(legacy)) { fs.unlinkSync(legacy); }
      }
    } catch (e) {
      console.error('LocalCache write failed: ' + key);
    }
  }

  clear(key: string): void {
    this.clearPath(this.path(key));
  }

  /** 移除/失效某账号时清其全部账号类缓存文件（不影响其他账号与公共缓存） */
  clearAccountCaches(scope: string): void {
    for (const key of ACCOUNT_CACHE_KEYS) {
      this.clearPath(this.dir + '/' + scopedCacheKey(key, scope) + '.json');
    }
  }

  clearAll(): void {
    if (this.dir.length === 0) { return; }
    try {
      const names: string[] = fs.listFileSync(this.dir);
      for (const n of names) {
        if (n.endsWith('.json')) { this.clearPath(this.dir + '/' + n); }
      }
    } catch (e) { /* ignore */ }
  }

  private clearPath(p: string): void {
    if (this.dir.length === 0) { return; }
    try {
      if (fs.accessSync(p)) { fs.unlinkSync(p); }
    } catch (e) { /* ignore */ }
  }
}

/** 缓存新鲜度判定（纯函数，mock 同逻辑）：ageMs 内视为新鲜 */
export function cacheAgeLabel(savedAtMs: number, nowMs: number): string {
  if (savedAtMs <= 0) { return ''; }
  const mins: number = Math.floor((nowMs - savedAtMs) / 60000);
  if (mins < 1) { return '刚刚更新'; }
  if (mins < 60) { return mins.toString() + ' 分钟前更新'; }
  const hours: number = Math.floor(mins / 60);
  if (hours < 24) { return hours.toString() + ' 小时前更新'; }
  return Math.floor(hours / 24).toString() + ' 天前更新';
}

/** 缓存信封版本：结构变更时 +1，旧版本缓存直接丢弃（失效检查） */
export const CACHE_SCHEMA_VERSION: number = 1;

/** 新鲜判定（纯函数，mock 同逻辑）：TTL 内可跳过网络刷新 */
export function isCacheFresh(savedAtMs: number, nowMs: number, ttlMs: number): boolean {
  return savedAtMs > 0 && nowMs >= savedAtMs && (nowMs - savedAtMs) < ttlMs;
}

/** 可用判定：版本对、时间戳合理（容忍 5 分钟时钟偏差）、未超最大年龄。
 * 过期但可用 = 先显 + 后台刷新；不可用 = 丢弃文件当无缓存。 */
export function isCacheUsable(version: number, savedAtMs: number, nowMs: number,
  maxAgeMs: number): boolean {
  return version === CACHE_SCHEMA_VERSION && savedAtMs > 0 &&
    savedAtMs <= nowMs + 5 * 60 * 1000 && (nowMs - savedAtMs) <= maxAgeMs;
}
