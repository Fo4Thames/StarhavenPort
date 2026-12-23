/**
 * 多账号凭据安全存储：每账号只存 session token / device，绝不存明文密码。
 * 原版明文存密码（users.json）明确不移植（报告 2.6）。
 *
 * 实现：Asset Store Kit（@ohos.security.asset，底层 HUKS 保护）。
 * 布局：
 *  - 索引 xingbogang_accounts_index：JSON {version, activeId, accounts:[meta]}
 *    meta 只含 id/handle/displayName/avatar/updatedAt，不含 token。
 *  - 每账号 xingbogang_acct_<id>_token / _device：token 与 device 分开存。
 * 旧版单账号别名 xingbogang_rsi_token/_device 首次加载自动迁移为
 * id='legacy' 账号（handle 待校验后回填），迁移成功后删除旧别名。
 */
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';

const ALIAS_INDEX: string = 'xingbogang_accounts_index';
const ALIAS_LEGACY_TOKEN: string = 'xingbogang_rsi_token';
const ALIAS_LEGACY_DEVICE: string = 'xingbogang_rsi_device';
export const LEGACY_ACCOUNT_ID: string = 'legacy';

export interface StoredSession {
  token: string;
  device: string;
}

export interface AccountMeta {
  id: string;
  handle: string;
  displayName: string;
  avatar: string;
  updatedAt: number;
}

export interface AccountIndex {
  activeId: string;
  accounts: AccountMeta[];
}

/** handle → 稳定账号 id（纯函数，mock 同逻辑）：小写、非 [a-z0-9_-] 换 _ */
export function accountIdForHandle(handle: string): string {
  const h: string = handle.trim().toLowerCase();
  if (h.length === 0) { return LEGACY_ACCOUNT_ID; }
  let out: string = 'h_';
  for (let i = 0; i < h.length; i++) {
    const c: number = h.charCodeAt(i);
    const ok: boolean = (c >= 97 && c <= 122) || (c >= 48 && c <= 57) ||
      c === 95 || c === 45;
    out += ok ? h.charAt(i) : '_';
  }
  return out;
}

/** 同一账号判定：id 相同，或 handle 非空且不分大小写相同（legacy 回填后去重） */
export function sameAccount(a: AccountMeta, b: AccountMeta): boolean {
  if (a.id === b.id) { return true; }
  return a.handle.length > 0 && b.handle.length > 0 &&
    a.handle.toLowerCase() === b.handle.toLowerCase();
}

/** 插入/更新账号 meta（纯函数）：命中已有账号保留其 id（缓存 scope 稳定），
 * 空字段不覆盖已有非空值；未命中追加到末尾。返回新数组，不改入参。 */
export function upsertAccountMeta(list: AccountMeta[], meta: AccountMeta): AccountMeta[] {
  const out: AccountMeta[] = [];
  let merged: boolean = false;
  for (const item of list) {
    if (!merged && sameAccount(item, meta)) {
      out.push({
        id: item.id,
        handle: meta.handle.length > 0 ? meta.handle : item.handle,
        displayName: meta.displayName.length > 0 ? meta.displayName : item.displayName,
        avatar: meta.avatar.length > 0 ? meta.avatar : item.avatar,
        updatedAt: meta.updatedAt > 0 ? meta.updatedAt : item.updatedAt
      });
      merged = true;
    } else {
      out.push(item);
    }
  }
  if (!merged) { out.push(meta); }
  return out;
}

export function removeAccountMeta(list: AccountMeta[], id: string): AccountMeta[] {
  const out: AccountMeta[] = [];
  for (const item of list) {
    if (item.id !== id) { out.push(item); }
  }
  return out;
}

/** 删除账号后应激活谁（纯函数）：删的不是当前则不变；是当前则取剩余第一个，无剩余为空 */
export function pickActiveAfterRemove(listAfter: AccountMeta[], removedId: string,
  activeId: string): string {
  if (removedId !== activeId) { return activeId; }
  return listAfter.length > 0 ? listAfter[0].id : '';
}

/** 解析索引 JSON（纯函数）：损坏/字段缺失一律降级为空索引，绝不抛错丢账号列表外数据 */
export function parseAccountIndex(raw: string): AccountIndex {
  const empty: AccountIndex = { activeId: '', accounts: [] };
  if (raw.length === 0) { return empty; }
  try {
    const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    const rawList: Object = parsed['accounts'];
    if (!Array.isArray(rawList)) { return empty; }
    const accounts: AccountMeta[] = [];
    for (const entry of rawList as Object[]) {
      const rec: Record<string, Object> = entry as Record<string, Object>;
      const id: string = typeof rec['id'] === 'string' ? rec['id'] as string : '';
      if (id.length === 0) { continue; }
      accounts.push({
        id: id,
        handle: typeof rec['handle'] === 'string' ? rec['handle'] as string : '',
        displayName: typeof rec['displayName'] === 'string' ? rec['displayName'] as string : '',
        avatar: typeof rec['avatar'] === 'string' ? rec['avatar'] as string : '',
        updatedAt: typeof rec['updatedAt'] === 'number' ? rec['updatedAt'] as number : 0
      });
    }
    let activeId: string = typeof parsed['activeId'] === 'string' ?
      parsed['activeId'] as string : '';
    // activeId 指向不存在的账号时回退到第一个，避免启动无当前账号
    let found: boolean = false;
    for (const a of accounts) { if (a.id === activeId) { found = true; } }
    if (!found) { activeId = accounts.length > 0 ? accounts[0].id : ''; }
    return { activeId: activeId, accounts: accounts };
  } catch (e) {
    return empty;
  }
}

export function serializeAccountIndex(index: AccountIndex): string {
  const payload: Record<string, Object> = {
    'version': 1, 'activeId': index.activeId,
    'accounts': index.accounts as Object
  };
  return JSON.stringify(payload);
}

function encode(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text);
}

function decode(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(bytes);
}

async function put(alias: string, value: string): Promise<void> {
  // add 同 alias 重复写入的行为不确定（可能抛错），先 remove 再 add
  await removeQuiet(alias);
  const attrs: asset.AssetMap = new Map();
  attrs.set(asset.Tag.ALIAS, encode(alias));
  attrs.set(asset.Tag.SECRET, encode(value));
  attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
  attrs.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
  await asset.add(attrs);
}

async function get(alias: string): Promise<string> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, encode(alias));
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  const results: asset.AssetMap[] = await asset.query(query);
  if (results.length === 0) {
    return '';
  }
  const secret = results[0].get(asset.Tag.SECRET);
  if (secret === undefined) {
    return '';
  }
  return decode(secret as Uint8Array);
}

async function removeQuiet(alias: string): Promise<void> {
  try {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, encode(alias));
    await asset.remove(query);
  } catch (e) {
    // 不存在时 remove 可能抛错，忽略
  }
}

function errText(e: Object): string {
  const be = e as Record<string, Object>;
  return 'code=' + (be['code'] ?? 'none') + ' msg=' + (be['message'] ?? 'none');
}

function tokenAlias(id: string): string { return 'xingbogang_acct_' + id + '_token'; }
function deviceAlias(id: string): string { return 'xingbogang_acct_' + id + '_device'; }

export class CredentialVault {
  /** 内存兜底：asset 失败时当前账号本次运行内仍可用，重启后需重新登录 */
  private memorySessions: Map<string, StoredSession> = new Map<string, StoredSession>();
  private index: AccountIndex = { activeId: '', accounts: [] };
  private indexLoaded: boolean = false;
  /** 最近一次持久化状态，UI 可见（真机定位 asset 是否真存入） */
  status: string = '未保存';

  get accounts(): AccountMeta[] { return this.index.accounts; }
  get activeId(): string { return this.index.activeId; }

  metaOf(id: string): AccountMeta | undefined {
    for (const a of this.index.accounts) {
      if (a.id === id) { return a; }
    }
    return undefined;
  }

  private async persistIndex(): Promise<void> {
    await put(ALIAS_INDEX, serializeAccountIndex(this.index));
  }

  /**
   * 加载账号索引；无索引但有旧版单账号 token 时迁移为 legacy 账号。
   * 迁移顺序：写账号别名 → 写索引 → 删旧别名，中途失败旧别名仍在，下次重试。
   */
  async loadIndex(): Promise<AccountIndex> {
    if (this.indexLoaded) { return this.index; }
    try {
      const raw: string = await get(ALIAS_INDEX);
      this.index = parseAccountIndex(raw);
      if (this.index.accounts.length === 0) {
        const legacyToken: string = await get(ALIAS_LEGACY_TOKEN);
        const legacyDevice: string = await get(ALIAS_LEGACY_DEVICE);
        if (legacyToken.length > 0 || legacyDevice.length > 0) {
          if (legacyToken.length > 0) {
            await put(tokenAlias(LEGACY_ACCOUNT_ID), legacyToken);
          }
          if (legacyDevice.length > 0) {
            await put(deviceAlias(LEGACY_ACCOUNT_ID), legacyDevice);
          }
          this.index = {
            activeId: LEGACY_ACCOUNT_ID,
            accounts: [{
              id: LEGACY_ACCOUNT_ID, handle: '', displayName: '已保存账号',
              avatar: '', updatedAt: Date.now()
            }]
          };
          await this.persistIndex();
          await removeQuiet(ALIAS_LEGACY_TOKEN);
          await removeQuiet(ALIAS_LEGACY_DEVICE);
          this.status = '旧账号已迁移到多账号存储';
        } else {
          this.status = '无已保存账号';
        }
      } else {
        this.status = '已恢复 ' + this.index.accounts.length.toString() + ' 个账号';
      }
    } catch (e) {
      this.status = '读取安全存储失败：' + errText(e as Object);
      console.error('CredentialVault.loadIndex failed: ' + this.status);
    }
    this.indexLoaded = true;
    return this.index;
  }

  /** 读某账号会话（内存兜底优先合并：asset 有值用 asset，空缺用内存） */
  async loadSession(id: string): Promise<StoredSession> {
    const mem: StoredSession = this.memorySessions.get(id) ?? { token: '', device: '' };
    try {
      const token: string = await get(tokenAlias(id));
      const device: string = await get(deviceAlias(id));
      const merged: StoredSession = {
        token: token.length > 0 ? token : mem.token,
        device: device.length > 0 ? device : mem.device
      };
      this.memorySessions.set(id, merged);
      return merged;
    } catch (e) {
      this.status = '读取账号会话失败：' + errText(e as Object);
      return mem;
    }
  }

  /**
   * 保存/更新账号（登录成功后调用，handle 已知）：upsert meta（同 handle 复用旧 id，
   * 含 legacy 回填去重）、写 token/device（空值不覆盖）、可选设为当前账号。
   * 返回最终账号 id。密码永不进此函数。
   */
  async saveAccount(meta: AccountMeta, token: string, device: string,
    makeActive: boolean): Promise<string> {
    await this.loadIndex();
    const before: AccountMeta[] = this.index.accounts;
    const after: AccountMeta[] = upsertAccountMeta(before, meta);
    // upsert 命中的条目 id 即最终 id（新账号为 meta.id）
    let finalId: string = meta.id;
    for (const a of after) {
      if (sameAccount(a, meta)) { finalId = a.id; }
    }
    this.index.accounts = after;
    if (makeActive) { this.index.activeId = finalId; }
    const mem: StoredSession = this.memorySessions.get(finalId) ?? { token: '', device: '' };
    if (token.length > 0) { mem.token = token; }
    if (device.length > 0) { mem.device = device; }
    this.memorySessions.set(finalId, mem);
    try {
      if (token.length > 0) { await put(tokenAlias(finalId), token); }
      if (device.length > 0) { await put(deviceAlias(finalId), device); }
      await this.persistIndex();
      this.status = '账号已存入安全存储';
    } catch (e) {
      this.status = '安全存储失败（仅内存，重启需重登）：' + errText(e as Object);
      console.error('CredentialVault.saveAccount failed: ' + this.status);
    }
    return finalId;
  }

  /** 只更新 meta（如校验后回填 handle/显示名/头像），不动 token/device */
  async updateMeta(meta: AccountMeta): Promise<string> {
    return this.saveAccount(meta, '', '', false);
  }

  async setActive(id: string): Promise<void> {
    await this.loadIndex();
    this.index.activeId = id;
    try {
      await this.persistIndex();
    } catch (e) {
      this.status = '保存当前账号失败：' + errText(e as Object);
    }
  }

  /**
   * 移除账号：删其 token/device 别名 + 索引条目并回读验证。
   * 返回删除后的索引（activeId 已按 pickActiveAfterRemove 调整）。
   */
  async removeAccount(id: string): Promise<AccountIndex> {
    await this.loadIndex();
    this.memorySessions.delete(id);
    await removeQuiet(tokenAlias(id));
    await removeQuiet(deviceAlias(id));
    const after: AccountMeta[] = removeAccountMeta(this.index.accounts, id);
    const nextActive: string = pickActiveAfterRemove(after, id, this.index.activeId);
    this.index = { activeId: nextActive, accounts: after };
    try {
      await this.persistIndex();
      const tokenLeft: string = await get(tokenAlias(id));
      const deviceLeft: string = await get(deviceAlias(id));
      this.status = (tokenLeft.length === 0 && deviceLeft.length === 0) ?
        '账号已移除，安全存储已清除' : '移除警告：安全存储仍有残留凭据';
    } catch (e) {
      this.status = '账号已移除（安全存储回读验证失败：' + errText(e as Object) + '）';
    }
    return this.index;
  }
}
