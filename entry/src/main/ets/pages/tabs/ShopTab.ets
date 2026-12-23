/**
 * 商店：原版 store GraphQL 目录浏览（分类 舰船/涂装/装备/订阅/游戏包/附加/组合）。
 * 点卡片展开详情占位（简介/标签/官网链接）；点加入购物车，结账在购物车页二次确认，付款去官网（不自动扣款）。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../../core/AppState';
import { Theme, formatUsd } from '../../core/Theme';
import { ShopItem, TerminalItem } from '../../models/Models';
import { SHOP_CATEGORY_LABELS } from '../../features/shop/ShopService';
import { isAuthFailure, errorDetail } from '../../core/errors/LoginError';
import { cacheAgeLabel } from '../../core/cache/LocalCache';
import { CreditBalanceCapsule } from '../CreditBalanceCapsule';
import { CartSnapshot } from '../../features/shop/CartService';
import { AccountOverview } from '../../models/Models';

/** 本地词典/模板中文注释：命中关键句给中文要点，未命中给类型/价格/库存要点。 */
export function shopChineseNote(item: ShopItem): string {
  const text: string = (item.subtitle + ' ' + item.excerpt).toLowerCase();
  const hints: string[] = [];
  if (text.indexOf('standalone ship') >= 0) { hints.push('独立舰船（不含游戏包）'); }
  if (text.indexOf('game package') >= 0 || text.indexOf('starter pack') >= 0) { hints.push('含游戏资格的游戏包'); }
  if (text.indexOf('lifetime insurance') >= 0 || text.indexOf('lti') >= 0) { hints.push('含终身保险'); }
  if (text.indexOf('cargo') >= 0) { hints.push('侧重货运'); }
  if (text.indexOf('combat') >= 0 || text.indexOf('fighter') >= 0) { hints.push('侧重战斗'); }
  if (text.indexOf('exploration') >= 0 || text.indexOf('explorer') >= 0) { hints.push('侧重探索'); }
  if (text.indexOf('mining') >= 0) { hints.push('侧重采矿'); }
  if (text.indexOf('paint') >= 0 || text.indexOf('skin') >= 0) { hints.push('涂装外观'); }
  if (text.indexOf('subscription') >= 0) { hints.push('订阅服务'); }
  if (item.isWarbond) { hints.push('战争债券价（新钱购买）'); }
  const price: string = formatUsd(item.discountedCents > 0 ? item.discountedCents : item.priceCents);
  const base: string = '中文要点：' + item.category + ' · ' + price + ' · ' + (item.stockAvailable ? '有货' : '缺货/限量');
  return hints.length > 0 ? base + ' · ' + hints.join('，') : base;
}

/** 标签胶囊文案（对齐安卓版「单船」）：游戏包优先，舰船类显示单船，其余显示分类。 */
export function shopKindLabel(item: ShopItem): string {
  if (item.isPackage) { return '游戏包'; }
  if (item.category === '舰船') { return '单船'; }
  return item.category;
}

/**
 * 舰船定位标签：分类不能错，只标有把握的，拿不准不标，禁止猜。
 * 来源一（权威）：终端 Wiki foci/type，按船名精确匹配（或厂商前缀/版本后缀），
 *   多候选同长冲突则不标；变体名（如 Titan Renegade）不靠前缀硬套。
 * 来源二（兜底）：商品描述里的定义性短语（is a mining ship / designed for salvage /
 *   medical variant 等），普通提及（带医疗舱、货舱容量）不算；多定位冲突不标。
 * 仅舰船分类标注，涂装/装备/游戏包等一律不标。
 */
interface RolePhrase { role: string; phrase: string; strong: boolean; }
const ROLE_PHRASES: RolePhrase[] = [
  { role: '多用途', phrase: 'multi-role', strong: true },
  { role: '多用途', phrase: 'multi-purpose', strong: true },
  { role: '多用途', phrase: 'multirole', strong: true },
  { role: '多用途', phrase: 'multipurpose', strong: true },
  { role: '医疗', phrase: 'medical ship', strong: false },
  { role: '医疗', phrase: 'medical vessel', strong: false },
  { role: '医疗', phrase: 'hospital ship', strong: false },
  { role: '医疗', phrase: 'medical variant', strong: true },
  { role: '医疗', phrase: 'designed for medical', strong: true },
  { role: '搜救', phrase: 'search and rescue ship', strong: false },
  { role: '搜救', phrase: 'search and rescue vessel', strong: false },
  { role: '搜救', phrase: 'search and rescue variant', strong: true },
  { role: '采矿', phrase: 'mining ship', strong: false },
  { role: '采矿', phrase: 'mining vessel', strong: false },
  { role: '采矿', phrase: 'mining variant', strong: true },
  { role: '采矿', phrase: 'designed for mining', strong: true },
  { role: '采矿', phrase: 'dedicated mining', strong: true },
  { role: '打捞', phrase: 'salvage ship', strong: false },
  { role: '打捞', phrase: 'salvage vessel', strong: false },
  { role: '打捞', phrase: 'salvage variant', strong: true },
  { role: '打捞', phrase: 'designed for salvage', strong: true },
  { role: '打捞', phrase: 'dedicated salvage', strong: true },
  { role: '探索', phrase: 'exploration ship', strong: false },
  { role: '探索', phrase: 'exploration vessel', strong: false },
  { role: '探索', phrase: 'pathfinder ship', strong: false },
  { role: '探索', phrase: 'exploration variant', strong: true },
  { role: '探索', phrase: 'designed for exploration', strong: true },
  { role: '货运', phrase: 'cargo ship', strong: false },
  { role: '货运', phrase: 'cargo vessel', strong: false },
  { role: '货运', phrase: 'cargo hauler', strong: false },
  { role: '货运', phrase: 'freight hauler', strong: false },
  { role: '货运', phrase: 'cargo carrier', strong: false },
  { role: '货运', phrase: 'cargo variant', strong: true },
  { role: '货运', phrase: 'dedicated cargo', strong: true },
  { role: '战斗', phrase: 'light fighter', strong: false },
  { role: '战斗', phrase: 'medium fighter', strong: false },
  { role: '战斗', phrase: 'heavy fighter', strong: false },
  { role: '战斗', phrase: 'stealth fighter', strong: false },
  { role: '战斗', phrase: 'superiority fighter', strong: false },
  { role: '战斗', phrase: 'combat ship', strong: false },
  { role: '战斗', phrase: 'combat vessel', strong: false },
  { role: '战斗', phrase: 'combat variant', strong: true },
  { role: '拦截', phrase: 'light interceptor', strong: false },
  { role: '拦截', phrase: 'is an interceptor', strong: true },
  { role: '轰炸', phrase: 'stealth bomber', strong: false },
  { role: '轰炸', phrase: 'heavy bomber', strong: false },
  { role: '轰炸', phrase: 'is a bomber', strong: true },
  { role: '客运', phrase: 'passenger transport', strong: false },
  { role: '客运', phrase: 'passenger ship', strong: false },
  { role: '运输', phrase: 'transport ship', strong: false },
  { role: '运输', phrase: 'transport vessel', strong: false },
  { role: '兵力运输', phrase: 'is a dropship', strong: true },
  { role: '维修', phrase: 'repair ship', strong: false },
  { role: '维修', phrase: 'repair vessel', strong: false },
  { role: '加油', phrase: 'refueling ship', strong: false },
  { role: '加油', phrase: 'refuelling ship', strong: false },
  { role: '加油', phrase: 'fuel tanker', strong: false },
  { role: '精炼', phrase: 'refinery ship', strong: false },
  { role: '建造', phrase: 'construction ship', strong: false },
  { role: '侦察', phrase: 'reconnaissance ship', strong: false },
  { role: '侦察', phrase: 'scout ship', strong: false },
  { role: '竞赛', phrase: 'racing ship', strong: false },
  { role: '竞赛', phrase: 'racing vessel', strong: false },
  { role: '快递', phrase: 'courier ship', strong: false },
  { role: '数据', phrase: 'data runner', strong: false },
  { role: '工业', phrase: 'industrial ship', strong: false },
  { role: '工业', phrase: 'industrial vessel', strong: false }
];

/** 终端 foci/type 原始标签 → 统一中文定位；未知英文不猜，未知短中文保留 Wiki 原词。 */
export function canonicalRole(tag: string): string {
  const t: string = tag.trim();
  if (t.length === 0) { return ''; }
  const low: string = t.toLowerCase();
  const zhMap: string[][] = [
    ['搜救', '搜救'], ['医疗', '医疗'], ['采矿', '采矿'], ['打捞', '打捞'],
    ['精炼', '精炼'], ['维修', '维修'], ['加油', '加油'], ['建造', '建造'],
    ['轰炸', '轰炸'], ['拦截', '拦截'], ['侦察', '侦察'], ['电子战', '电子战'],
    ['竞速', '竞赛'], ['竞赛', '竞赛'], ['客运', '客运'], ['快递', '快递'],
    ['观光', '观光'], ['旅游', '观光'], ['数据', '数据'], ['工业', '工业'],
    ['探索', '探索'], ['货运', '货运'], ['兵力', '兵力运输'], ['登陆', '兵力运输'],
    ['运输', '运输'], ['打击', '战斗'], ['战斗', '战斗'], ['多用途', '多用途'],
    ['多功能', '多用途'], ['科研', '科研'], ['科学', '科研'], ['拖船', '拖船'],
    ['隐形', '隐形'], ['隐身', '隐形']
  ];
  for (const pair of zhMap) {
    if (t.indexOf(pair[0]) >= 0) { return pair[1]; }
  }
  const enMap: string[][] = [
    ['search and rescue', '搜救'], ['medical', '医疗'], ['mining', '采矿'],
    ['salvage', '打捞'], ['refinery', '精炼'], ['refining', '精炼'],
    ['repair', '维修'], ['refuel', '加油'], ['construction', '建造'],
    ['bomber', '轰炸'], ['bombing', '轰炸'], ['interdiction', '拦截'],
    ['interceptor', '拦截'], ['reconnaissance', '侦察'], ['racing', '竞赛'],
    ['passenger', '客运'], ['courier', '快递'], ['touring', '观光'],
    ['data', '数据'], ['industrial', '工业'], ['exploration', '探索'],
    ['pathfinder', '探索'], ['cargo', '货运'], ['freight', '货运'],
    ['dropship', '兵力运输'], ['transport', '运输'], ['combat', '战斗'],
    ['strike', '战斗'], ['fighter', '战斗'], ['gunship', '战斗'],
    ['multi-role', '多用途'], ['multi-purpose', '多用途'],
    ['multirole', '多用途'], ['multipurpose', '多用途'],
    ['science', '科研'], ['research', '科研'], ['stealth', '隐形'],
    ['towing', '拖船'], ['electronic warfare', '电子战']
  ];
  for (const pair of enMap) {
    if (low.indexOf(pair[0]) >= 0) { return pair[1]; }
  }
  // 未知短中文是 Wiki foci 原词，保留原样不猜译；泛称不标
  if (t.length <= 4 && low === t && t !== '舰船' && t !== '载具' && t !== '未知' && t !== '其他') {
    return t;
  }
  return '';
}

function normShipName(name: string): string {
  return name.toLowerCase().trim().replace(new RegExp('\\s+', 'g'), ' ');
}

/** 描述定义性短语判定：强短语直接认；弱短语须在 is a/designed 等定义语境里。 */
function phraseHit(text: string, p: RolePhrase): boolean {
  const idx: number = text.indexOf(p.phrase);
  if (idx < 0) { return false; }
  if (p.strong || idx <= 4) { return true; }
  const before: string = text.substring(idx > 48 ? idx - 48 : 0, idx);
  return before.indexOf('is a') >= 0 || before.indexOf('is an') >= 0 ||
    before.indexOf('is the') >= 0 || before.indexOf('designed') >= 0 ||
    before.indexOf('purpose-built') >= 0 || before.indexOf('built as') >= 0 ||
    before.indexOf('classified as') >= 0 || before.indexOf('classed as') >= 0;
}

export function shopRoleLabels(item: ShopItem, terminalItems: TerminalItem[]): string[] {
  if (item.category !== '舰船') { return []; }
  // 来源一：终端 Wiki 精确匹配（最长船名胜出，同长多候选冲突不标）
  const shopName: string = normShipName(item.name);
  let bestLen: number = 0;
  let best: TerminalItem | undefined = undefined;
  let conflict: boolean = false;
  for (const term of terminalItems) {
    const tn: string = normShipName(term.name);
    if (tn.length === 0) { continue; }
    const hit: boolean = shopName === tn ||
      shopName.endsWith(' ' + tn) || shopName.startsWith(tn + ' -');
    if (!hit) { continue; }
    if (tn.length > bestLen) { bestLen = tn.length; best = term; conflict = false; }
    else if (tn.length === bestLen && best !== undefined && normShipName(best.name) !== tn) {
      conflict = true;
    }
  }
  if (best !== undefined && !conflict) {
    const roles: string[] = [];
    for (const tag of best.roleTags) {
      const role: string = canonicalRole(tag);
      if (role.length > 0 && roles.indexOf(role) < 0) { roles.push(role); }
      if (roles.length >= 2) { break; }
    }
    if (roles.length > 0) { return roles; }
  }
  // 来源二：描述定义性短语；多用途明示优先，其余 1~2 个才标，冲突不标
  const text: string = (item.subtitle + ' ' + item.excerpt).toLowerCase();
  const roles: string[] = [];
  for (const p of ROLE_PHRASES) {
    if (phraseHit(text, p) && roles.indexOf(p.role) < 0) { roles.push(p.role); }
  }
  if (roles.indexOf('多用途') >= 0) { return ['多用途']; }
  if (roles.length >= 1 && roles.length <= 2) { return roles; }
  return [];
}

/** 筛选 chips 顺序（只显示当前商品里确实有的定位，避免点出空列表）。 */
export const ROLE_FILTER_ORDER: string[] = [
  '战斗', '货运', '探索', '采矿', '打捞', '医疗', '多用途', '运输', '客运',
  '工业', '维修', '加油', '精炼', '建造', '轰炸', '拦截', '侦察', '搜救',
  '竞赛', '快递', '观光', '数据', '科研', '兵力运输', '电子战', '隐形', '拖船'
];

@Component
export struct ShopTab {
  @StorageLink('showRefreshButton') showRefreshButton: boolean = true;
  @State categoryIndex: number = 0;
  @State items: ShopItem[] = [];
  @State status: string = '尚未加载';
  @State busy: boolean = false;
  @State loggedIn: boolean = false;
  @State restoring: boolean = true;
  @State expandedId: string = '';
  @State cartBusyId: string = '';
  @State cartFeedbackId: string = '';
  @State cartFeedback: string = '';
  @State cartFeedbackOk: boolean = false;
  @State creditBalanceCents: number = 0;
  @State creditBalanceKnown: boolean = false;
  @State roleFilter: string = '全部';
  @State terminalItems: TerminalItem[] = [];
  private autoLoaded: boolean = false;
  private seenAccountId: string = '';
  private balanceBusy: boolean = false;
  private balanceAt: number = 0;
  private roleCache: Map<string, string[]> = new Map();

  aboutToAppear(): void { this.handleAppear(); }

  private async handleAppear(): Promise<void> {
    await AppState.instance.whenReady();
    this.terminalItems = AppState.instance.terminal.cachedItems();
    this.roleCache.clear();
    this.restoring = false;
    if (this.seenAccountId !== AppState.instance.activeAccountId) {
      // 切账号：信用点余额是账号数据，清掉重拉；商店目录公共保留
      this.seenAccountId = AppState.instance.activeAccountId;
      this.creditBalanceCents = 0;
      this.creditBalanceKnown = false;
      this.cartFeedback = '';
      this.expandedId = '';
    }
    this.loggedIn = AppState.instance.isLoggedIn;
    if (this.loggedIn) {
      // 余额先显个人页缓存（usd 为美分），再后台用购物车快照刷新准确值
      const nickname: string = AppState.instance.account.current?.nickname ??
        AppState.instance.currentHandle;
      const ov: AccountOverview | undefined =
        AppState.instance.account.cachedOverview(nickname);
      if (ov !== undefined && !this.creditBalanceKnown) {
        this.creditBalanceCents = ov.usd;
        this.creditBalanceKnown = true;
      }
      this.refreshBalance(false);
    }
    if (this.loggedIn && !this.autoLoaded && !this.busy) {
      this.autoLoaded = true;
      this.load();
    }
  }

  /** 刷新信用点余额：购物车快照 ledger 余额（与购物车页同源）；
   * 60 秒内不重复拉，手动刷新 force；失败保留缓存值，不误报 $0。 */
  private async refreshBalance(force: boolean): Promise<void> {
    if (!AppState.instance.isLoggedIn || this.balanceBusy) { return; }
    if (!force && this.creditBalanceKnown && Date.now() - this.balanceAt < 60000) { return; }
    this.balanceBusy = true;
    try {
      const snap: CartSnapshot = await AppState.instance.cart.fetchSnapshot();
      this.creditBalanceCents = snap.balanceCents;
      this.creditBalanceKnown = true;
      this.balanceAt = Date.now();
    } catch (e) {
      console.error('shop balance refresh failed: ' + errorDetail(e as Object));
    } finally { this.balanceBusy = false; }
  }

  private async load(force: boolean = false): Promise<void> {
    if (this.terminalItems.length === 0) {
      this.terminalItems = AppState.instance.terminal.cachedItems();
      this.roleCache.clear();
    }
    if (this.busy) { return; }
    if (!AppState.instance.isLoggedIn) { this.loggedIn = false; this.status = '未登录'; return; }
    const cached: ShopItem[] = AppState.instance.shop.cached(this.categoryIndex);
    const hasCache: boolean = cached.length > 0;
    if (hasCache) {
      this.items = cached;
      const age: string = cacheAgeLabel(
        AppState.instance.shop.cacheSavedAt(this.categoryIndex), Date.now());
      // 新鲜缓存（15 分钟内）直接用，不发网络；手动刷新走 force
      if (!force && AppState.instance.shop.isFresh(this.categoryIndex)) {
        this.status = '共 ' + cached.length.toString() + ' 项（缓存' +
          (age.length > 0 ? ' · ' + age : '') + '）';
        return;
      }
      this.status = '共 ' + cached.length.toString() + ' 项（缓存，后台更新中…）';
    }
    this.busy = true;
    if (!hasCache) { this.status = '加载中…'; }
    try {
      const list: ShopItem[] = await AppState.instance.shop.fetchCategory(this.categoryIndex,
        (loaded: number) => { if (!hasCache) { this.status = '加载中 ' + loaded.toString() + ' 项…'; } });
      this.items = list;
      this.status = '共 ' + list.length.toString() + ' 项';
    } catch (e) {
      if (isAuthFailure(e as Object)) {
        await AppState.instance.invalidateSession('登录已失效，请重新登录');
        this.loggedIn = false; this.items = []; this.autoLoaded = false;
        this.creditBalanceCents = 0; this.creditBalanceKnown = false; this.balanceAt = 0;
        this.status = '登录已失效，请重新登录';
      } else {
        this.status = hasCache ?
          '共 ' + cached.length.toString() + ' 项（缓存，更新失败）' :
          '加载失败：' + errorDetail(e as Object);
      }
    } finally { this.busy = false; }
  }

  /** 点击必有即时反馈：先在卡片内显示进行中，成功/失败原文同显卡片与顶部状态行。 */
  private setCartFeedback(item: ShopItem, text: string, ok: boolean): void {
    this.cartFeedbackId = item.id;
    this.cartFeedback = text;
    this.cartFeedbackOk = ok;
    this.status = text;
  }

  private async addToCart(item: ShopItem): Promise<void> {
    if (this.cartBusyId.length > 0) {
      this.setCartFeedback(item, '上一件正在加入购物车，请稍候…', false);
      return;
    }
    if (!item.stockAvailable) {
      this.setCartFeedback(item, '加入失败：' + item.chineseName + ' 缺货/限量，暂时不能加入购物车', false);
      return;
    }
    if (item.id.length === 0) {
      this.setCartFeedback(item, '加入失败：商品编号为空，无法加入购物车', false);
      return;
    }
    this.cartBusyId = item.id;
    this.setCartFeedback(item, '正在加入购物车：' + item.chineseName + '…', true);
    try {
      await AppState.instance.cart.add(item.id, 1);
      this.setCartFeedback(item, '已加入购物车：' + item.chineseName + '（点上方「购物车」查看）', true);
    } catch (e) {
      this.setCartFeedback(item, '加入失败：' + errorDetail(e as Object), false);
    } finally {
      this.cartBusyId = '';
    }
  }


  private labelsFor(item: ShopItem): string[] {
    const key: string = item.category + '|' + item.id + '|' + item.name + '|' +
      item.excerpt.length.toString();
    const hit: string[] | undefined = this.roleCache.get(key);
    if (hit !== undefined) { return hit; }
    const labels: string[] = shopRoleLabels(item, this.terminalItems);
    this.roleCache.set(key, labels);
    return labels;
  }

  /** 当前舰船商品里确实有的定位 chips（全部 + 按固定顺序），无定位商品不进任何定位筛选。 */
  private roleChips(): string[] {
    if (SHOP_CATEGORY_LABELS[this.categoryIndex] !== '舰船') { return []; }
    const present: string[] = [];
    for (const item of this.items) {
      for (const role of this.labelsFor(item)) {
        if (present.indexOf(role) < 0) { present.push(role); }
      }
    }
    const chips: string[] = ['全部'];
    for (const role of ROLE_FILTER_ORDER) {
      if (present.indexOf(role) >= 0) { chips.push(role); }
    }
    for (const role of present) {
      if (chips.indexOf(role) < 0) { chips.push(role); }
    }
    return chips.length > 1 ? chips : [];
  }

  private shownItems(): ShopItem[] {
    if (SHOP_CATEGORY_LABELS[this.categoryIndex] !== '舰船' || this.roleFilter === '全部') {
      return this.items;
    }
    const out: ShopItem[] = [];
    for (const item of this.items) {
      if (this.labelsFor(item).indexOf(this.roleFilter) >= 0) {
        out.push(item);
      }
    }
    return out;
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('商店').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        if (this.loggedIn && !this.restoring) {
          CreditBalanceCapsule({
            balanceCents: this.creditBalanceCents, known: this.creditBalanceKnown
          })
        }
        Blank()
        if (this.loggedIn && !this.restoring) {
          if (this.showRefreshButton) {
            Button(this.busy ? '加载中…' : '刷新').fontSize(13)
              .height(34).borderRadius(17).enabled(!this.busy)
              .padding({ left: 12, right: 12, top: 0, bottom: 0 })
              .backgroundColor($r('app.color.primary_soft'))
              .fontColor($r('app.color.primary'))
              .onClick(() => { this.load(true); this.refreshBalance(true); })
          }
          Button('购物车 ›').fontSize(13).fontWeight(FontWeight.Bold)
            .height(34).borderRadius(17)
            .padding({ left: 12, right: 12, top: 0, bottom: 0 })
            .backgroundColor(Theme.PRIMARY).fontColor('#FFFFFF')
            .onClick(() => { router.pushUrl({ url: 'pages/CartPage' }); })
        }
      }.width('100%').alignItems(VerticalAlign.Center)
      Scroll() {
        Row({ space: 22 }) {
          ForEach(SHOP_CATEGORY_LABELS, (label: string, idx: number) => {
            Text(label).fontSize(16)
              .fontColor(this.categoryIndex === idx ? $r('app.color.primary') : $r('app.color.text_secondary'))
              .fontWeight(this.categoryIndex === idx ? FontWeight.Bold : FontWeight.Normal)
              .padding({ bottom: 7 })
              .border({ width: { bottom: this.categoryIndex === idx ? 3 : 0 }, color: Theme.PRIMARY })
              .onClick(() => {
                this.categoryIndex = idx; this.expandedId = ''; this.roleFilter = '全部';
                if (this.loggedIn) { this.load(); }
              })
          }, (label: string) => label)
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      if (this.loggedIn && !this.restoring && this.roleChips().length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.roleChips(), (chip: string) => {
              Text(chip).fontSize(13)
                .fontWeight(this.roleFilter === chip ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.roleFilter === chip ? '#FFFFFF' : $r('app.color.primary'))
                .backgroundColor(this.roleFilter === chip ? Theme.PRIMARY : $r('app.color.primary_soft'))
                .padding({ left: 14, right: 14, top: 6, bottom: 6 }).borderRadius(15)
                .onClick(() => { this.roleFilter = chip; this.expandedId = ''; })
            }, (chip: string) => chip)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      }
      if (this.loggedIn && !this.restoring) {
        Text(this.roleFilter === '全部' ? this.status :
          '定位「' + this.roleFilter + '」共 ' + this.shownItems().length.toString() + ' 项').fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
      }
      if (this.restoring) {
        Column({ space: 12 }) {
          LoadingProgress().width(48).height(48).color(Theme.PRIMARY)
          Text('加载中…').fontSize(15).fontColor($r('app.color.text_secondary'))
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else if (!this.loggedIn) {
        Column({ space: 12 }) {
          Text('登录后浏览商店').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Button('登录 RSI 账号').width('70%').height(44).borderRadius(22)
            .backgroundColor(Theme.PRIMARY).fontColor('#FFFFFF')
            .onClick(() => { router.pushUrl({ url: 'pages/LoginPage' }); })
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else {
        List({ space: 12 }) {
          ForEach(this.shownItems(), (item: ShopItem) => {
            ListItem() {
              Column({ space: 10 }) {
                Row({ space: 14 }) {
                  if (item.image.length > 0) {
                    Image(item.image).width(142).height(98)
                      .objectFit(ImageFit.Cover).borderRadius(14)
                  } else {
                    Column() { Text('暂无图').fontSize(12).fontColor(Theme.TEXT_SECONDARY) }
                      .width(142).height(98).justifyContent(FlexAlign.Center)
                      .backgroundColor($r('app.color.primary_soft')).borderRadius(14)
                  }
                  Column({ space: 5 }) {
                    Text(item.chineseName).fontSize(17).fontWeight(FontWeight.Bold).maxLines(2)
                      .fontColor($r('app.color.text_primary'))
                    if (item.chineseName !== item.name) {
                      Text(item.name).fontSize(12).maxLines(1)
                        .fontColor($r('app.color.text_secondary'))
                    }
                    Row({ space: 6 }) {
                      Text(shopKindLabel(item)).fontSize(11).fontColor($r('app.color.primary'))
                        .backgroundColor($r('app.color.primary_soft'))
                        .padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(9)
                      ForEach(this.labelsFor(item).slice(0, (item.isWarbond || !item.stockAvailable) ? 1 : 2), (role: string) => {
                        Text(role).fontSize(11).fontWeight(FontWeight.Bold)
                          .fontColor(Theme.PRICE_GREEN)
                          .border({ width: 1, color: Theme.PRICE_GREEN })
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 }).borderRadius(9)
                      }, (role: string) => role)
                      if (item.isWarbond) {
                        Text('战争债券').fontSize(11).fontColor(Theme.BADGE_RED)
                          .border({ width: 1, color: Theme.BADGE_RED })
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 }).borderRadius(9)
                      }
                      if (!item.stockAvailable) {
                        Text('缺货/限量').fontSize(11).fontColor($r('app.color.text_secondary'))
                          .backgroundColor($r('app.color.primary_soft'))
                          .padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(9)
                      }
                    }
                    Blank()
                    Row({ space: 8 }) {
                      Blank()
                      if (item.discountedCents > 0) {
                        Text(formatUsd(item.priceCents)).fontSize(13)
                          .fontColor($r('app.color.text_secondary'))
                          .decoration({ type: TextDecorationType.LineThrough })
                      }
                      Text(formatUsd(item.discountedCents > 0 ? item.discountedCents : item.priceCents))
                        .fontSize(21).fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
                    }.width('100%').alignItems(VerticalAlign.Bottom)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1).height(98)
                }.width('100%')
                if (this.expandedId === item.id) {
                  Divider().color($r('app.color.divider'))
                  if (item.subtitle.length > 0) {
                    Text(item.subtitle).fontSize(13).fontColor($r('app.color.text_secondary'))
                      .width('100%')
                  }
                  if (item.excerpt.length > 0) {
                    Text(item.excerpt).fontSize(13).lineHeight(19)
                      .fontColor($r('app.color.text_primary')).width('100%')
                  }
                  Text(shopChineseNote(item)).fontSize(11).lineHeight(16)
                    .fontColor($r('app.color.text_secondary')).width('100%')
                    .backgroundColor($r('app.color.primary_soft'))
                    .padding({ left: 10, right: 10, top: 7, bottom: 7 }).borderRadius(10)
                  Row({ space: 10 }) {
                    Button('官网商品页').fontSize(13).height(38).borderRadius(19)
                      .backgroundColor($r('app.color.primary_soft'))
                      .fontColor($r('app.color.primary'))
                      .onClick((event: ClickEvent) => {
                        AppState.instance.openExternal(item.url);
                      })
                    Button(this.cartBusyId === item.id ? '加入中…' :
                      (item.stockAvailable ? '加入购物车' : '缺货/限量'))
                      .fontSize(13).fontWeight(FontWeight.Bold)
                      .layoutWeight(1).height(38).borderRadius(19)
                      .backgroundColor(item.stockAvailable ? Theme.PRIMARY : $r('app.color.primary_soft'))
                      .fontColor(item.stockAvailable ? '#FFFFFF' : $r('app.color.text_secondary'))
                      .enabled(this.cartBusyId !== item.id)
                      .onClick((event: ClickEvent) => {
                        this.addToCart(item);
                      })
                  }.width('100%')
                  if (this.cartFeedbackId === item.id && this.cartFeedback.length > 0) {
                    Text(this.cartFeedback).fontSize(13).lineHeight(18).width('100%')
                      .fontColor(this.cartFeedbackOk ? Theme.PRIMARY : Theme.BADGE_RED)
                      .backgroundColor($r('app.color.primary_soft'))
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 }).borderRadius(10)
                  }
                }
              }.padding(12).width('100%')
              .backgroundColor($r('app.color.card_background')).borderRadius(18)
              .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
              .border({ width: 1, color: $r('app.color.card_border') })
              .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
              .onClick(() => {
                this.expandedId = this.expandedId === item.id ? '' : item.id;
              })
            }
          }, (item: ShopItem) => item.id)
            ListItem() {
              Column() {}.width('100%').height(112)
            }
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor('#00000000')
  }
}
