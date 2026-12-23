/**
 * 全局单例：服务装配与登录态恢复。
 * 启动恢复照原版 userInit 语义：读安全存储 token/device → 恢复会话；
 * 不存密码，token 失效走重新登录（报告 2.6）。
 */
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { RsiHttpClient } from './http/RsiHttpClient';
import { CredentialVault, StoredSession, AccountMeta, AccountIndex }
  from './session/CredentialVault';
import { LoginService } from '../features/auth/LoginService';
import { AccountService } from '../features/auth/AccountService';
import { HangarService } from '../features/hangar/HangarService';
import { HangarActionService } from '../features/hangar/HangarActionService';
import { ShipMatrixService } from '../features/catalog/ShipMatrixService';
import { TerminalService } from '../features/terminal/TerminalService';
import { ShopService } from '../features/shop/ShopService';
import { CartService } from '../features/shop/CartService';
import { PlayerSearchService, ReferralService } from '../features/tools/PlayerSearchService';
import { GiftRedeemService } from '../features/tools/GiftRedeemService';
import { AccountTransferService } from '../features/tools/AccountTransferService';
import { FriendsService } from '../features/social/FriendsService';
import { MessagesService, PrivateLobby } from '../features/social/MessagesService';
import { TerminalItem } from '../models/Models';
import { ItemNames, TitleTranslation } from '../features/i18n/ItemNames';
import { isAuthFailure, errorDetail } from './errors/LoginError';
import { LocalCache } from './cache/LocalCache';
import { AppearanceSettings } from './Appearance';
import { UiPrefs } from './UiPrefs';

export class AppState {
  static readonly instance: AppState = new AppState();

  readonly http: RsiHttpClient = new RsiHttpClient();
  readonly cache: LocalCache = new LocalCache();
  readonly appearance: AppearanceSettings = new AppearanceSettings();
  readonly uiPrefs: UiPrefs = new UiPrefs();
  readonly vault: CredentialVault = new CredentialVault();
  readonly login: LoginService = new LoginService(this.http, this.vault);
  readonly account: AccountService = new AccountService(this.http);
  readonly hangar: HangarService = new HangarService(this.http);
  readonly hangarAction: HangarActionService = new HangarActionService(this.http);
  readonly catalog: ShipMatrixService = new ShipMatrixService(this.http);
  readonly itemNames: ItemNames = new ItemNames();
  readonly titleTranslation: TitleTranslation = new TitleTranslation();
  readonly terminal: TerminalService = new TerminalService(this.http, this.itemNames, this.titleTranslation);
  readonly shop: ShopService = new ShopService(this.http, this.itemNames, this.titleTranslation);
  readonly cart: CartService = new CartService(this.http);
  readonly playerSearch: PlayerSearchService = new PlayerSearchService(this.http);
  readonly referral: ReferralService = new ReferralService(this.http);
  readonly giftRedeem: GiftRedeemService = new GiftRedeemService(this.http);
  readonly accountTransfer: AccountTransferService = new AccountTransferService(this.http);
  readonly friends: FriendsService = new FriendsService(this.http);
  readonly messages: MessagesService = new MessagesService(this.http);
  /** 终端详情页传参（router params 传对象不便，走单例） */
  selectedTerminal: TerminalItem | undefined = undefined;
  /** 私信聊天页传参（同 selectedTerminal 走单例） */
  selectedLobby: PrivateLobby | undefined = undefined;
  private uiContext: common.UIAbilityContext | undefined = undefined;

  private readyPromise: Promise<void> | undefined = undefined;
  /** 会话状态：none=无 token，valid=已校验有效，unverified=有 token 但网络等原因未校验成（保留可重试），
   * invalid=已确认失效且已清除。登录页自动跳主界面只认 valid。 */
  sessionStatus: string = 'restoring'; // 恢复校验完成前为 restoring，页面显示加载中而非未登录
  sessionMessage: string = '';
  /** 多账号：已保存账号列表与当前账号（vault 索引的内存镜像，UI 读这里） */
  accounts: AccountMeta[] = [];
  activeAccountId: string = '';
  /** 当前账号身份（meta/校验回填；页面 owner 判定用，不等个人页刷新） */
  currentHandle: string = '';
  currentDisplayName: string = '';
  currentAvatar: string = '';
  /** 添加账号流程中：登录页不自动跳主界面，放弃时恢复原账号会话 */
  addingAccount: boolean = false;
  private switching: boolean = false;

  /** 启动恢复只跑一次；页面须先 await whenReady() 再判登录态，
   * 否则首屏在 vault.load() 完成前就判未登录（重启免登录失效的主因） */
  init(context: common.UIAbilityContext): Promise<void> {
    this.uiContext = context;
    // 外观须在 loadContent 前同步应用，避免首帧闪默认深浅色
    this.appearance.init(context);
    this.uiPrefs.init(context);
    this.cache.init(context);
    this.terminal.attachCache(this.cache);
    this.shop.attachCache(this.cache);
    this.account.attachCache(this.cache);
    this.hangar.attachCache(this.cache);
    if (this.readyPromise === undefined) {
      this.readyPromise = this.doInit(context);
    }
    return this.readyPromise;
  }

  /** 外观切换后回调（EntryAbility 注册，同步状态栏图标色；强制切换未必触发配置回调） */
  onAppearanceChanged: (() => void) | undefined = undefined;

  /** 设置页切换外观：持久化 + setColorMode 即时生效 */
  setAppearance(mode: string): void {
    if (this.uiContext !== undefined) {
      this.appearance.setMode(this.uiContext, mode);
      if (this.onAppearanceChanged !== undefined) {
        this.onAppearanceChanged();
      }
    }
  }

  /** 设置页切换「显示刷新按钮」：持久化 + 机库/商店即时显隐 */
  setShowRefreshButton(show: boolean): void {
    this.uiPrefs.setShowRefreshButton(show);
  }
  setShowSplash(show: boolean): void {
    this.uiPrefs.setShowSplash(show);
  }
  setFirstFlightDone(v: string): void {
    this.uiPrefs.setFirstFlightDone(v);
  }
  setMyPresence(v: string): void {
    this.uiPrefs.setMyPresence(v);
  }
  setDefaultCity(city: string): void {
    this.uiPrefs.setDefaultCity(city);
  }
  clearAllCache(): void {
    this.cache.clearAll();
  }

  async whenReady(): Promise<void> {
    if (this.readyPromise !== undefined) {
      await this.readyPromise;
    }
  }

  private async doInit(context: common.UIAbilityContext): Promise<void> {
    const index: AccountIndex = await this.vault.loadIndex();
    this.accounts = index.accounts;
    this.activeAccountId = index.activeId;
    this.applyActiveMeta();
    this.cache.setAccountScope(this.activeAccountId);
    if (this.activeAccountId.length > 0) {
      const stored: StoredSession = await this.vault.loadSession(this.activeAccountId);
      if (stored.device.length > 0) {
        this.http.session.set('_rsi_device', stored.device);
      }
      if (stored.token.length > 0) {
        this.http.session.set('Rsi-Token', stored.token);
        await this.validateSession();
      } else {
        this.sessionStatus = 'none';
        this.sessionMessage = '已保存账号会话为空，请重新登录';
      }
    } else {
      this.sessionStatus = 'none';
    }
    // 汉化表异步加载，不阻塞首屏
    this.itemNames.load(context).catch((e: Object) => {
      console.error('item_names load failed: ' + JSON.stringify(e));
    });
  }

  /** 有 token 即视为登录态（含 unverified 保留重试）；invalid 已清 token 故为 false */
  get isLoggedIn(): boolean {
    return this.http.session.isLoggedIn;
  }

  get sessionValid(): boolean {
    return this.sessionStatus === 'valid' && this.http.session.isLoggedIn;
  }

  /** 校验恢复的 token：刷 CSRF + account GraphQL（isAnonymous 即失效）。
   * 确凿失效（401/AUTH/失效文案）才清 session+vault+缓存；
   * 网络/解析失败保留会话标 unverified，页面可重试，不误清。 */
  async validateSession(): Promise<string> {
    if (!this.http.session.isLoggedIn) {
      this.sessionStatus = 'none';
      return this.sessionStatus;
    }
    try {
      await this.account.refreshCsrfToken();
      const info = await this.account.fetchAccount();
      this.sessionStatus = 'valid';
      this.sessionMessage = '';
      await this.noteIdentity(info.nickname, info.displayName, info.avatar);
    } catch (e) {
      if (isAuthFailure(e as Object)) {
        await this.invalidateSession('登录已失效，请重新登录');
      } else {
        this.sessionStatus = 'unverified';
        this.sessionMessage = '会话校验未完成（' + errorDetail(e as Object) + '），可重试';
        console.error('session validate unverified: ' + this.sessionMessage);
      }
    }
    return this.sessionStatus;
  }

  /** 登录成功后标记有效（finalize 已拉过 account） */
  markSessionValid(): void {
    this.sessionStatus = 'valid';
    this.sessionMessage = '';
  }

  /** 当前账号 meta → 身份字段（无当前账号时清空） */
  private applyActiveMeta(): void {
    const meta: AccountMeta | undefined = this.vault.metaOf(this.activeAccountId);
    this.currentHandle = meta !== undefined ? meta.handle : '';
    this.currentDisplayName = meta !== undefined ? meta.displayName : '';
    this.currentAvatar = meta !== undefined ? meta.avatar : '';
  }

  /** 校验/刷新拿到真实身份后回填当前账号 meta（legacy 账号靠此补 handle） */
  async noteIdentity(handle: string, displayName: string, avatar: string): Promise<void> {
    if (handle.length === 0 || this.activeAccountId.length === 0) { return; }
    if (handle === this.currentHandle && displayName === this.currentDisplayName &&
      avatar === this.currentAvatar) { return; }
    this.currentHandle = handle;
    if (displayName.length > 0) { this.currentDisplayName = displayName; }
    if (avatar.length > 0) { this.currentAvatar = avatar; }
    const finalId: string = await this.vault.updateMeta({
      id: this.activeAccountId, handle: handle,
      displayName: displayName, avatar: avatar, updatedAt: Date.now()
    });
    this.accounts = this.vault.accounts;
    if (finalId !== this.activeAccountId) {
      this.activeAccountId = finalId;
      this.cache.setAccountScope(finalId);
      await this.vault.setActive(finalId);
    }
  }

  /** 切账号前清各服务内存态（文件缓存按账号隔离保留）；公共目录缓存不动 */
  private resetAccountMemory(): void {
    this.account.resetMemory();
    this.hangar.resetMemory();
    this.selectedLobby = undefined;
  }

  /**
   * 登录页 DONE 后调用：finalize 已把账号存入 vault 并设为当前。
   * 同步账号列表/缓存 scope/身份，清旧账号内存态，结束添加流程。
   */
  async completeLogin(): Promise<void> {
    const identity = this.login.lastIdentity;
    const accountId: string = this.login.lastAccountId;
    this.addingAccount = false;
    if (accountId.length > 0) {
      if (accountId !== this.activeAccountId) {
        this.resetAccountMemory();
      }
      this.activeAccountId = accountId;
      this.accounts = this.vault.accounts;
      this.cache.setAccountScope(accountId);
      this.applyActiveMeta();
    }
    if (identity !== undefined) {
      this.account.current = identity;
      this.currentHandle = identity.nickname;
      this.currentDisplayName = identity.displayName;
      this.currentAvatar = identity.avatar;
    }
    this.clearWebCookies();
    this.markSessionValid();
  }

  /** 放弃添加账号：恢复原当前账号会话（登录尝试已清内存 Cookie）并重新校验 */
  async cancelAddAccount(): Promise<void> {
    this.addingAccount = false;
    this.clearWebCookies();
    this.http.session.clearAll();
    this.resetAccountMemory();
    if (this.activeAccountId.length === 0) {
      this.sessionStatus = 'none';
      this.sessionMessage = '';
      return;
    }
    const stored: StoredSession = await this.vault.loadSession(this.activeAccountId);
    if (stored.device.length > 0) {
      this.http.session.set('_rsi_device', stored.device);
    }
    if (stored.token.length > 0) {
      this.http.session.set('Rsi-Token', stored.token);
      await this.validateSession();
    } else {
      this.sessionStatus = 'none';
      this.sessionMessage = '已保存账号会话为空，请重新登录';
    }
  }

  /**
   * 切换到已保存账号：换 token/device、缓存 scope、清内存态后校验。
   * 返回 sessionStatus；目标会话为空返回 'empty'（UI 提示重新登录该账号，
   * 不自动删条目）。校验确凿失效走 invalidateSession（移除该账号并切下一个）。
   */
  async switchAccount(id: string, force: boolean = false): Promise<string> {
    if ((this.switching && !force) || id.length === 0) { return this.sessionStatus; }
    if (id === this.activeAccountId && this.isLoggedIn) {
      return this.sessionStatus;
    }
    const meta: AccountMeta | undefined = this.vault.metaOf(id);
    if (meta === undefined) { return 'notfound'; }
    this.switching = true;
    try {
      const stored: StoredSession = await this.vault.loadSession(id);
      if (stored.token.length === 0) {
        this.sessionMessage = '该账号会话为空，请重新登录';
        return 'empty';
      }
      this.clearWebCookies();
      this.http.session.clearAll();
      this.resetAccountMemory();
      if (stored.device.length > 0) {
        this.http.session.set('_rsi_device', stored.device);
      }
      this.http.session.set('Rsi-Token', stored.token);
      this.activeAccountId = id;
      this.accounts = this.vault.accounts;
      this.cache.setAccountScope(id);
      this.applyActiveMeta();
      await this.vault.setActive(id);
      this.sessionStatus = 'restoring';
      this.sessionMessage = '';
      return await this.validateSession();
    } finally {
      this.switching = false;
    }
  }

  /**
   * 移除账号（= 退出该账号）：删 vault 条目与其账号类缓存文件。
   * 移除当前账号且还有其他账号时自动切到下一个；无剩余则回到未登录。
   */
  async removeAccount(id: string): Promise<string> {
    if (id.length === 0) { return this.sessionStatus; }
    const wasActive: boolean = id === this.activeAccountId;
    this.cache.clearAccountCaches(id);
    const index: AccountIndex = await this.vault.removeAccount(id);
    this.accounts = index.accounts;
    if (!wasActive) {
      return this.sessionStatus;
    }
    this.clearWebCookies();
    this.http.session.clearAll();
    this.resetAccountMemory();
    this.activeAccountId = '';
    this.currentHandle = '';
    this.currentDisplayName = '';
    this.currentAvatar = '';
    if (index.activeId.length > 0) {
      this.sessionMessage = '已移除账号，切换到其他已保存账号';
      return await this.switchAccount(index.activeId, true);
    }
    this.cache.setAccountScope('');
    this.sessionStatus = 'none';
    this.sessionMessage = '';
    return this.sessionStatus;
  }

  /** 清应用内 Web 结账注入的 Cookie（退出/失效时防会话残留在 Web 沙箱） */
  private clearWebCookies(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      console.error('clear web cookies failed: ' + JSON.stringify(e));
    }
  }

  /** 确凿失效：移除当前账号（token 已无用）与其缓存；还有其他账号则自动切换，
   * 无剩余标 invalid 引导重登。绝不连带删除其他账号。 */
  async invalidateSession(reason: string): Promise<void> {
    const deadId: string = this.activeAccountId;
    this.clearWebCookies();
    await this.login.logout();
    if (deadId.length === 0) {
      this.account.clearCache();
      this.hangar.clearCache();
      this.sessionStatus = 'invalid';
      this.sessionMessage = reason;
      return;
    }
    const status: string = await this.removeAccount(deadId);
    if (this.accounts.length === 0) {
      this.sessionStatus = 'invalid';
      this.sessionMessage = reason;
    } else if (status === 'valid' || status === 'unverified') {
      this.sessionMessage = reason + '，已切换到其他已保存账号';
    }
  }

  /** 主动退出：清 session+vault+账号/机库缓存 */
  /** 系统浏览器打开外部链接（工具页网页入口/商店商品页）。TODO(真机): Want 形状验证 */
  async openExternal(url: string): Promise<boolean> {
    if (this.uiContext === undefined || url.length === 0) { return false; }
    try {
      await this.uiContext.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      });
      return true;
    } catch (e) {
      console.error('openExternal failed: ' + JSON.stringify(e));
      return false;
    }
  }

  /** 退出当前账号 = 移除当前账号条目（其他已保存账号保留，可自动切换） */
  async logout(): Promise<void> {
    if (this.activeAccountId.length > 0) {
      await this.removeAccount(this.activeAccountId);
      return;
    }
    this.clearWebCookies();
    await this.login.logout();
    this.account.clearCache();
    this.hangar.clearCache();
    this.sessionStatus = 'none';
    this.sessionMessage = '';
  }
}
