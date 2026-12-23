/**
 * 机库：机库/回购/升级三页签（对齐最新版截图）。
 * 机库卡片：图（LTI 角标）/中文名/数量/价格/日期/状态；回购走 BuybackParser 骨架
 * （真实页面结构 TODO 真机校准）；升级为 CCU 规划占位。未登录引导登录。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../../core/AppState';
import { Theme, formatUsd } from '../../core/Theme';
import { HangarItem, BuybackItem, HangarSubItem, BuybackParseResult } from '../../models/Models';
import { HangarFetchResult } from '../../features/hangar/HangarService';
import { HttpResult } from '../../core/http/RsiHttpClient';
import { parseBuybackPage } from '../../features/hangar/BuybackParser';
import { isAuthFailure, errorDetail } from '../../core/errors/LoginError';
import { cacheAgeLabel } from '../../core/cache/LocalCache';
import { authenticateCheckout, CheckoutAuthOutcome } from '../../features/shop/CheckoutAuth';
import { sortHangarItems, isShipHangarItem } from '../../features/hangar/HangarSort';

const SUB_TABS: string[] = ['机库', '回购', '升级'];

@Component
export struct HangarTab {
  @StorageLink('showRefreshButton') showRefreshButton: boolean = true;
  @State subIndex: number = 0;
  @State items: HangarItem[] = [];
  @State buyback: BuybackItem[] = [];
  @State status: string = '尚未加载';
  @State busy: boolean = false;
  @State loggedIn: boolean = false;
  @State restoring: boolean = true;
  @State debugSample: string = '';
  @State expandedId: number = -1;
  @State showDetail: boolean = false;
  @State selected: HangarItem | undefined = undefined;
  @State selectedBuyback: BuybackItem | undefined = undefined;
  @State detailMsg: string = '';
  // 不可逆操作面板：reclaim 熔毁 / gift 赠送 / buyback 回购到购物车
  @State actionKind: string = '';
  @State actionId: number = -1;
  // 操作弹窗（居中模态）：物品名/价在打开时快照，成功移除物品后弹窗仍能显示
  @State showActionDialog: boolean = false;
  @State actionItemName: string = '';
  @State actionPriceCents: number = 0;
  @State actionPassword: string = '';
  @State giftEmail: string = '';
  @State giftName: string = '';
  @State confirming: boolean = false;
  // 第三级把关：先询问是否进行最后身份验证，确认后才弹系统验证
  @State askingFinalAuth: boolean = false;
  @State actionBusy: boolean = false;
  @State actionMsg: string = '';
  @State actionOk: boolean = false;
  @State authFallback: boolean = false;
  private autoLoadedForLogin: boolean = false;
  private seenAccountId: string = '';

  aboutToAppear(): void { this.handleAppear(); }

  private async handleAppear(): Promise<void> {
    await AppState.instance.whenReady();
    this.restoring = false;
    const nowLoggedIn: boolean = AppState.instance.isLoggedIn;
    if (this.seenAccountId !== AppState.instance.activeAccountId) {
      // 切账号：清旧账号机库页面态，避免旧物品残留展示
      this.seenAccountId = AppState.instance.activeAccountId;
      this.items = [];
      this.buyback = [];
      this.selected = undefined;
      this.selectedBuyback = undefined;
      this.showDetail = false;
      this.debugSample = '';
      this.autoLoadedForLogin = false;
    }
    if (nowLoggedIn !== this.loggedIn) {
      this.autoLoadedForLogin = false; // 登录态变化后重新自动加载
    }
    this.loggedIn = nowLoggedIn;
    if (!nowLoggedIn) {
      this.items = [];
      this.buyback = [];
      this.status = AppState.instance.sessionStatus === 'invalid' ?
        AppState.instance.sessionMessage : '未登录';
    } else if (AppState.instance.sessionStatus === 'unverified' && this.items.length === 0) {
      this.status = AppState.instance.sessionMessage;
    }
    if (this.loggedIn) {
      // 先显本地缓存机库，后台刷新替换
      const owner: string = AppState.instance.account.current?.nickname ??
        AppState.instance.currentHandle;
      const cached: HangarItem[] = AppState.instance.hangar.cachedItems(owner);
      if (cached.length > 0 && this.items.length === 0) {
        this.items = cached.map((item: HangarItem) => {
          if ((item.chineseName ?? '').length === 0) {
            const byTitle: string = AppState.instance.titleTranslation.translateTitle(item.name);
            item.chineseName = byTitle !== item.name ? byTitle :
              AppState.instance.itemNames.translateHangarTitle(item.name);
          }
          return item;
        });
        const age: string = cacheAgeLabel(AppState.instance.hangar.cacheSavedAt, Date.now());
        this.status = '共 ' + cached.length.toString() + ' 条（缓存' +
          (age.length > 0 ? ' · ' + age : '') + '，后台更新中…）';
      }
    }
    if (this.loggedIn && !this.busy && !this.autoLoadedForLogin) {
      this.autoLoadedForLogin = true;
      this.loadHangar();
    }
  }

  private async loadHangar(): Promise<void> {
    if (this.busy) { return; }
    if (!AppState.instance.isLoggedIn) { this.loggedIn = false; this.status = '未登录，请先登录'; return; }
    const hasCache: boolean = this.items.length > 0;
    this.busy = true;
    if (!hasCache) { this.status = '加载中…'; }
    try {
      const owner: string = AppState.instance.account.current?.nickname ??
        AppState.instance.currentHandle;
      const result: HangarFetchResult = await AppState.instance.hangar.fetchAll((page: number, total: number) => {
        if (!hasCache) {
          this.status = '加载中 ' + page.toString() + '/' + total.toString() + ' 页';
        }
      }, owner);
      this.items = result.items.map((item: HangarItem) => {
        const byTitle: string = AppState.instance.titleTranslation.translateTitle(item.name);
        item.chineseName = byTitle !== item.name ? byTitle :
          AppState.instance.itemNames.translateHangarTitle(item.name);
        return item;
      });
      AppState.instance.hangar.saveItemsCache(this.items, owner);
      // 详情页开着时刷新完成：把 selected 重绑到新数据，否则详情一直显示
      // 旧缓存对象（子项图全暂无图，刷新了也不更新）
      if (this.selected !== undefined) {
        const fresh: HangarItem | undefined =
          this.items.find((it: HangarItem) => it.id === this.selected?.id);
        if (fresh !== undefined) { this.selected = fresh; if (this.detailMsg === '子项图片更新中…') { this.detailMsg = ''; } }
      }
      AppState.instance.markSessionValid();
      this.debugSample = result.debugSample ?? '';
      this.status = result.items.length === 0 ?
        '共 0 条（机库为空，或页面结构已变化）' :
        '共 ' + result.items.length.toString() + ' 条' +
        (result.skipped > 0 ? '，跳过解析失败 ' + result.skipped.toString() + ' 条' : '');
    } catch (e) {
      if (isAuthFailure(e as Object)) {
        await AppState.instance.invalidateSession('登录已失效，请重新登录');
        this.loggedIn = false;
        this.items = [];
        this.buyback = [];
        this.autoLoadedForLogin = false;
        this.status = '登录已失效，请重新登录';
      } else {
        this.status = hasCache ?
          '共 ' + this.items.length.toString() + ' 条（缓存，更新失败）' :
          '加载失败：' + errorDetail(e as Object) + '（会话保留，可重试）';
      }
    }
    finally { this.busy = false; }
  }

  private async loadBuyback(force: boolean = false): Promise<void> {
    if (this.busy) { return; }
    // 回购页 URL 照原版 buyback.dart
    if (!AppState.instance.isLoggedIn) { this.loggedIn = false; this.status = '未登录，请先登录'; return; }
    const owner: string = AppState.instance.account.current?.nickname ??
        AppState.instance.currentHandle;
    const cachedBb: BuybackItem[] = AppState.instance.hangar.cachedBuyback(owner);
    const hasBbCache: boolean = AppState.instance.hangar.buybackCacheSavedAt > 0;
    if (hasBbCache && this.buyback.length === 0) { this.buyback = cachedBb; }
    if (!force && hasBbCache && AppState.instance.hangar.buybackFresh()) {
      this.status = '回购共 ' + this.buyback.length.toString() + ' 条（缓存）';
      return;
    }
    this.busy = true;
    this.status = hasBbCache ? '回购后台更新中…' : '回购加载中…';
    try {
      const page: HttpResult = await AppState.instance.http.webGet('account/buy-back-pledges?page=1&pagesize=100');
      if (page.status === 401 ||
        (page.body.indexOf('signin') >= 0 && page.body.indexOf('pledge') < 0)) {
        throw new Error('登录已失效，请重新登录');
      }
      if (page.status !== 200) {
        throw new Error('回购页 HTTP ' + page.status.toString());
      }
      const parsed: BuybackParseResult = parseBuybackPage(page.body);
      this.buyback = parsed.items.map((item: BuybackItem) => {
        item.chineseName = AppState.instance.itemNames.translateHangarTitle(item.title);
        return item;
      });
      AppState.instance.hangar.saveBuybackCache(this.buyback, owner);
      if (this.selectedBuyback !== undefined) {
        const freshBb: BuybackItem | undefined =
          this.buyback.find((it: BuybackItem) => it.id === this.selectedBuyback?.id);
        if (freshBb !== undefined) { this.selectedBuyback = freshBb; }
      }
      this.status = parsed.items.length === 0 ? '回购共 0 条' :
        '回购共 ' + parsed.items.length.toString() + ' 条';
    } catch (e) {
      if (isAuthFailure(e as Object) ||
        errorDetail(e as Object).indexOf('登录已失效') >= 0) {
        await AppState.instance.invalidateSession('登录已失效，请重新登录');
        this.loggedIn = false;
        this.items = [];
        this.buyback = [];
        this.autoLoadedForLogin = false;
        this.status = '登录已失效，请重新登录';
      } else {
        this.status = hasBbCache ?
          '回购共 ' + this.buyback.length.toString() + ' 条（缓存，更新失败）' :
          '回购加载失败：' + errorDetail(e as Object) + '（会话保留，可重试）';
      }
    }
    finally { this.busy = false; }
  }

  private openAction(kind: string, id: number): void {
    this.actionKind = kind;
    this.actionId = id;
    // 快照物品名/价供弹窗显示（详情页/列表两种入口都走这里）
    if (kind === 'buyback') {
      const bb: BuybackItem | undefined = this.buyback.find((it: BuybackItem) => it.id === id);
      this.actionItemName = bb?.chineseName ?? bb?.title ??
        (this.selectedBuyback?.chineseName ?? this.selectedBuyback?.title ?? '');
      this.actionPriceCents = bb?.price ?? this.selectedBuyback?.price ?? 0;
    } else {
      const it: HangarItem | undefined = this.items.find((x: HangarItem) => x.id === id);
      this.actionItemName = it?.chineseName ?? it?.name ??
        (this.selected?.chineseName ?? this.selected?.name ?? '');
      this.actionPriceCents = it?.price ?? this.selected?.price ?? 0;
    }
    this.actionPassword = '';
    this.giftEmail = '';
    this.giftName = '';
    this.confirming = false;
    this.askingFinalAuth = false;
    this.actionMsg = '';
    this.actionOk = false;
    this.authFallback = false;
    this.showActionDialog = true;
  }

  private closeAction(): void {
    // 熔毁/赠送成功后关弹窗：物品已不在机库，详情页一并关掉免得看已消失物品
    if (this.actionOk && (this.actionKind === 'reclaim' || this.actionKind === 'gift')) {
      this.showDetail = false;
      this.selected = undefined;
    }
    this.showActionDialog = false;
    this.actionKind = '';
    this.actionId = -1;
    this.actionItemName = '';
    this.actionPriceCents = 0;
    this.actionPassword = '';
    this.confirming = false;
    this.askingFinalAuth = false;
    this.authFallback = false;
  }

  private actionLabel(): string {
    if (this.actionKind === 'reclaim') { return '熔毁'; }
    if (this.actionKind === 'gift') { return '赠送'; }
    return '回购';
  }

  /** 第一步校验后进二次确认（改输入自动取消确认，见 onChange） */
  private toConfirm(): void {
    if (this.actionKind === 'reclaim' || this.actionKind === 'gift') {
      if (this.actionPassword.length === 0) {
        this.actionMsg = '请输入当前账号密码';
        this.actionOk = false;
        return;
      }
    }
    if (this.actionKind === 'gift' &&
      (this.giftEmail.trim().indexOf('@') <= 0)) {
      this.actionMsg = '对方邮箱格式不对';
      this.actionOk = false;
      return;
    }
    this.actionMsg = '';
    this.askingFinalAuth = false;
    this.authFallback = false;
    this.confirming = true;
  }

  /** 第三级：用户在询问卡明确点「进行身份验证」后才弹系统验证，通过才执行 */
  private async verifyAndExecute(): Promise<void> {
    if (this.actionBusy || !this.askingFinalAuth) { return; }
    this.actionBusy = true;
    this.actionMsg = '';
    const outcome: CheckoutAuthOutcome =
      await authenticateCheckout('确认是本人后执行' + this.actionLabel());
    if (!outcome.ok) {
      this.actionBusy = false;
      this.actionOk = false;
      this.authFallback = outcome.fallback;
      this.actionMsg = outcome.fallback ?
        outcome.message + '。可点下方仍要执行（密码已校验）。' :
        outcome.message + '，未执行。';
      return;
    }
    await this.executeAction();
  }

  private async executeAction(): Promise<void> {
    this.actionBusy = true;
    this.authFallback = false;
    const kind: string = this.actionKind;
    const id: number = this.actionId;
    const password: string = this.actionPassword;
    this.actionPassword = ''; // 提交即清密码，不留内存外
    try {
      if (kind === 'reclaim') {
        await AppState.instance.hangarAction.reclaim(id, password);
        this.items = this.items.filter((it: HangarItem) => it.id !== id);
        this.actionOk = true;
        this.actionMsg = '熔毁成功，信用点已到账（个人页刷新可见）。';
        this.status = '共 ' + this.items.length.toString() + ' 条';
      } else if (kind === 'gift') {
        await AppState.instance.hangarAction.gift(
          id, password, this.giftEmail, this.giftName);
        this.items = this.items.filter((it: HangarItem) => it.id !== id);
        this.actionOk = true;
        this.actionMsg = '赠送已发出，对方邮箱查收；对方领取前可在官网撤回。';
        this.status = '共 ' + this.items.length.toString() + ' 条';
      } else {
        await AppState.instance.hangarAction.buybackToCart(id);
        this.actionOk = true;
        this.actionMsg = '已加入购物车，去购物车结账（信用点可抵扣）。';
      }
      this.confirming = false;
      this.askingFinalAuth = false;
    } catch (e) {
      this.actionOk = false;
      this.actionMsg = this.actionLabel() + '失败：' + errorDetail(e as Object);
      if (isAuthFailure(e as Object)) {
        await AppState.instance.invalidateSession('登录已失效，请重新登录');
        this.loggedIn = false;
        this.items = [];
        this.buyback = [];
        this.autoLoadedForLogin = false;
        this.status = '登录已失效，请重新登录';
      }
    } finally {
      this.actionBusy = false;
    }
  }


  /** 不可逆操作面板：密码 -> 二次确认 -> 询问是否最后验证 -> 身份验证执行 */
  @Builder
  ActionPanel(itemName: string, priceCents: number) {
    Column({ space: 8 }) {
      if (this.actionKind === 'reclaim') {
        // 一级页面醒目告示：进面板第一眼就看到，不等二次确认才提醒。
        Column({ space: 6 }) {
          Text('⚠ 不可逆操作').fontSize(16).fontWeight(FontWeight.Bold)
            .fontColor('#C0392B').width('100%')
          Text('熔毁「' + itemName + '」后，该物品将从机库消失，变成 ' +
            formatUsd(priceCents) + ' 信用点。此操作不能撤销、不能恢复原物品；' +
            '之后只能尝试在「回购」中另行付费买回（能否回购及价格以官网为准）。' +
            '请确认这正是你要熔毁的物品，再继续。')
            .fontSize(13).fontColor('#7B1F16').width('100%').lineHeight(19)
        }.width('100%').padding(12).borderRadius(12)
        .backgroundColor('#FDECEA')
        .border({ width: 1, color: '#C0392B' })
      } else if (this.actionKind === 'gift') {
        Text('赠送「' + itemName + '」到对方邮箱。对方领取后不可撤销，请核对邮箱。')
          .fontSize(13).fontColor('#C0392B').width('100%')
      } else {
        Text('回购「' + itemName + '」加入购物车（' + formatUsd(priceCents) +
          '），付款在购物车/官网完成，不直接扣款。')
          .fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
      }
      if (this.actionOk) {
        // 成功后只显示结果，不再回到输密码表单
        Text(this.actionMsg).fontSize(14).fontColor(Theme.PRIMARY).width('100%')
        if (this.actionKind === 'buyback') {
          Button('去购物车').width('100%').height(42).borderRadius(21)
            .onClick(() => {
              this.closeAction(); this.showDetail = false;
              router.pushUrl({ url: 'pages/CartPage' });
            })
        }
        Button('关闭').width('100%').height(42).borderRadius(21)
          .backgroundColor($r('app.color.page_background'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => { this.closeAction(); })
      } else if (!this.confirming) {
        if (this.actionKind === 'gift') {
          TextInput({ placeholder: '对方邮箱', text: this.giftEmail })
            .type(InputType.Email).height(44).borderRadius(12)
            .backgroundColor($r('app.color.page_background'))
            .onChange((v: string) => { this.giftEmail = v; this.confirming = false; })
          TextInput({ placeholder: '对方称呼（可选）', text: this.giftName })
            .type(InputType.Normal).height(44).borderRadius(12)
            .backgroundColor($r('app.color.page_background'))
            .onChange((v: string) => { this.giftName = v; this.confirming = false; })
        }
        if (this.actionKind !== 'buyback') {
          TextInput({ placeholder: '当前账号密码', text: this.actionPassword })
            .type(InputType.Password).height(44).borderRadius(12)
            .backgroundColor($r('app.color.page_background'))
            .onChange((v: string) => { this.actionPassword = v; this.confirming = false; })
        }
        Row({ space: 10 }) {
          Button('取消').layoutWeight(1).height(42).borderRadius(21)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => { this.closeAction(); })
          Button('下一步').layoutWeight(1).height(42).borderRadius(21)
            .backgroundColor(this.actionKind === 'buyback' ? Theme.PRIMARY : '#C0392B')
            .onClick(() => { this.toConfirm(); })
        }.width('100%')
      } else if (!this.askingFinalAuth) {
        // 第二级：二次确认。此处不弹人脸，只进入第三级询问。
        Text('二次确认：' + this.actionLabel() + '「' + itemName + '」' +
          (this.actionKind === 'gift' ? ' → ' + this.giftEmail.trim() : '') +
          (this.actionKind === 'buyback' ? '，加入购物车后结账。' : '，不可撤销！'))
          .fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).width('100%')
        Row({ space: 10 }) {
          Button('再想想').layoutWeight(1).height(42).borderRadius(21)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => {
              this.confirming = false;
              this.askingFinalAuth = false;
              this.authFallback = false;
            })
          Button('进入最后验证').layoutWeight(1).height(42).borderRadius(21)
            .enabled(!this.actionBusy)
            .backgroundColor(this.actionKind === 'buyback' ? Theme.PRIMARY : '#C0392B')
            .onClick(() => { this.askingFinalAuth = true; this.actionMsg = ''; })
        }.width('100%')
      } else {
        // 第三级把关：先询问，点「进行身份验证」后才弹系统人脸/指纹。
        Text('第三次验证（最后把关）').fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor('#C0392B').width('100%')
        Text('是否进行最后的人脸/指纹验证？验证通过后将立即' + this.actionLabel() +
          '「' + itemName + '」' +
          (this.actionKind === 'gift' ? ' → ' + this.giftEmail.trim() : '') +
          (this.actionKind === 'buyback' ? '并加入购物车。' : '，不可撤销。') +
          '点「暂不验证」不会执行任何操作。')
          .fontSize(13).fontColor($r('app.color.text_primary')).width('100%')
        Row({ space: 10 }) {
          Button('暂不验证').layoutWeight(1).height(42).borderRadius(21)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .enabled(!this.actionBusy)
            .onClick(() => {
              this.askingFinalAuth = false;
              this.authFallback = false;
              this.actionMsg = '已停在最后验证前，未执行' + this.actionLabel() + '。';
              this.actionOk = false;
            })
          Button(this.actionBusy ? '验证/执行中…' : '进行身份验证')
            .layoutWeight(1).height(42).borderRadius(21)
            .enabled(!this.actionBusy)
            .backgroundColor(this.actionKind === 'buyback' ? Theme.PRIMARY : '#C0392B')
            .onClick(() => { this.verifyAndExecute(); })
        }.width('100%')
        if (this.authFallback) {
          Button('设备无可用验证，仍要执行').width('100%').height(42)
            .borderRadius(21).enabled(!this.actionBusy)
            .backgroundColor($r('app.color.page_background'))
            .fontColor('#C0392B')
            .onClick(() => { this.executeAction(); })
        }
      }
      if (!this.actionOk && this.actionMsg.length > 0) {
        Text(this.actionMsg).fontSize(13)
          .fontColor('#C0392B').width('100%')
      }
    }.width('100%')
  }


  /**
   * 回收/礼物/回购居中模态弹窗：遮罩 + 居中卡，点回收按钮直接弹到屏幕
   * 中间，不再展开在详情底部（人在详情顶部也看得见、点得到）。
   * 遮罩点击不关闭（防误触丢流程），用「取消/关闭/✕」显式关；
   * 执行中（actionBusy）✕ 禁用。三级验证流程与原面板完全一致。
   * 详情页打开时弹窗渲染在详情页内（盖在详情之上），否则渲染在主页。
   */
  @Builder
  ActionDialog() {
    if (this.showActionDialog && this.actionKind.length > 0) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {}.width('100%').height('100%')
          .backgroundColor('#99000000')
          .onClick(() => { /* 遮罩不关闭，防误触 */ })
        Column({ space: 10 }) {
          Row() {
            Text(this.actionLabel()).fontSize(18).fontWeight(FontWeight.Bold)
              .fontColor(this.actionKind === 'buyback' ?
                $r('app.color.text_primary') : '#C0392B')
            Blank()
            Button('✕').width(36).height(36).borderRadius(18)
              .enabled(!this.actionBusy)
              .backgroundColor($r('app.color.page_background'))
              .fontColor($r('app.color.text_primary'))
              .onClick(() => { this.closeAction(); })
          }.width('100%')
          Scroll() {
            this.ActionPanel(this.actionItemName, this.actionPriceCents)
          }.width('100%').scrollBar(BarState.Off)
          .constraintSize({ maxHeight: '78%' })
        }.width('88%').padding(16).borderRadius(20)
        .backgroundColor($r('app.color.card_background'))
        .border({ width: 1, color: this.actionKind === 'buyback' ? Theme.PRIMARY : '#C0392B' })
        .shadow({ radius: 24, color: '#40000000', offsetX: 0, offsetY: 6 })
      }.width('100%').height('100%')
    }
  }

  @Builder
  StatBox(label: string, value: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(12).fontColor($r('app.color.text_secondary'))
      Text(value).fontSize(16).fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
    }.layoutWeight(1).padding(10).borderRadius(12)
    .backgroundColor($r('app.color.page_background'))
  }

  private detailTitleKey(title: string): string {
    return title.toLowerCase().replace(new RegExp('[^a-z0-9\\u4e00-\\u9fff]+', 'g'), '');
  }

  /**
   * 子项类型分类（通用，所有用户物品）：RSI 机库页 .with-images 只给部分子项
   * .image，原版解析直接丢弃无 .image 的子项（如 Self-Land Hangar 只剩标题
   * 进 contains，页面本身没有它的真实图）。无真实图时按类型给图标兜底，
   * 绝不拿船主图冒充。分类只看 kind+标题关键词，未知归「物品」。
   */
  private subFallbackCategory(title: string, kind: string): string {
    const text = (kind + ' ' + title).toLowerCase();
    if (text.indexOf('hangar') >= 0 || text.indexOf('机库') >= 0) { return 'hangar'; }
    if (text.indexOf('insurance') >= 0 || text.indexOf('保险') >= 0) { return 'insurance'; }
    if (text.indexOf('paint') >= 0 || text.indexOf('livery') >= 0 ||
      text.indexOf('skin') >= 0 || text.indexOf('涂装') >= 0) { return 'paint'; }
    if (text.indexOf('uec') >= 0 || text.indexOf('starting money') >= 0 ||
      text.indexOf('credits') >= 0) { return 'money'; }
    if (text.indexOf('download') >= 0 || text.indexOf('manual') >= 0 ||
      text.indexOf('soundtrack') >= 0 || text.indexOf('star map') >= 0 ||
      text.indexOf('digital') >= 0 || text.indexOf('数字版') >= 0) { return 'digital'; }
    if (text.indexOf('poster') >= 0 || text.indexOf('flair') >= 0 ||
      text.indexOf('decoration') >= 0 || text.indexOf('model') >= 0 ||
      text.indexOf('plant') >= 0) { return 'flair'; }
    if (kind.toLowerCase() === 'ship' || kind.toLowerCase() === 'vehicle') { return 'ship'; }
    return 'item';
  }

  private subFallbackLabel(category: string): string {
    if (category === 'hangar') { return '机库'; }
    if (category === 'insurance') { return '保险'; }
    if (category === 'paint') { return '涂装'; }
    if (category === 'money') { return '初始资金'; }
    if (category === 'digital') { return '数字版'; }
    if (category === 'flair') { return '装饰'; }
    if (category === 'ship') { return '舰船'; }
    return '物品';
  }

  /** 类型图标线条（30×30 坐标系，与底栏图标同风格） */
  private subFallbackIconPath(category: string): string {
    if (category === 'hangar') {
      return 'M3.75 25 L3.75 12.5 L15 5 L26.25 12.5 L26.25 25 M10 25 L10 17.5 L20 17.5 L20 25';
    }
    if (category === 'insurance') {
      return 'M15 3.75 L24 7.5 L24 15 C24 20.5 20.5 24 15 26.25 C9.5 24 6 20.5 6 15 L6 7.5 Z M11 15 L14 18 L19.5 11.5';
    }
    if (category === 'paint') {
      return 'M15 4 C15 4 7 13 7 18.5 A8 8 0 0 0 23 18.5 C23 13 15 4 15 4 Z';
    }
    if (category === 'money') {
      return 'M15 5 A10 10 0 1 1 14.9 5 M15 10 L15 20 M18.5 12.5 C17.5 11 12.5 11 12.5 13.75 C12.5 16.5 17.5 15.5 17.5 18 C17.5 20.5 12.5 20 11.5 18.5';
    }
    if (category === 'digital') {
      return 'M15 4 L15 18 M9.5 13 L15 18.5 L20.5 13 M5 22.5 L25 22.5 L25 26 L5 26 Z';
    }
    if (category === 'flair') {
      return 'M4 6 L26 6 L26 24 L4 24 Z M4 19 L11 12 L16 17 L20 13.5 L26 19 M20 10.5 A1.75 1.75 0 1 1 19.9 10.5';
    }
    if (category === 'ship') {
      return 'M15 3.5 C19 7 21 12 21 18 L24.5 22.5 L20.5 21.5 C19 23.5 11 23.5 9.5 21.5 L5.5 22.5 L9 18 C9 12 11 7 15 3.5 Z M15 10 A2.5 2.5 0 1 1 14.9 10';
    }
    return 'M5 10 L15 5 L25 10 L25 20 L15 25 L5 20 Z M5 10 L15 15 L25 10 M15 15 L15 25';
  }

  /** 无真实图子项兜底块（与真实图同尺寸）：机库类统一用打包的机库图
   * （用户提供、已裁上下黑边，media/hangar_fallback.jpg），其余类型图标。 */
  @Builder
  SubFallbackTile(sub: HangarSubItem, tileWidth: number, tileHeight: number) {
    if (this.subFallbackCategory(sub.title, sub.kind) === 'hangar') {
      Image($r('app.media.hangar_fallback'))
        .width(tileWidth).height(tileHeight)
        .objectFit(ImageFit.Cover).borderRadius(10)
    } else {
      Column({ space: 1 }) {
        Path({ commands: this.subFallbackIconPath(this.subFallbackCategory(sub.title, sub.kind)) })
          .width(tileHeight > 48 ? 28 : 20).height(tileHeight > 48 ? 28 : 20)
          .stroke(Theme.PRIMARY).strokeWidth(1.9).fill('#00000000')
        Text(this.subFallbackLabel(this.subFallbackCategory(sub.title, sub.kind)))
          .fontSize(10).fontColor($r('app.color.text_secondary'))
      }.width(tileWidth).height(tileHeight).justifyContent(FlexAlign.Center)
      .borderRadius(10).backgroundColor($r('app.color.page_background'))
      .border({ width: 1, color: $r('app.color.card_border') })
    }
  }

  /** 详情子项卡：优先真实解析图；contains 里有而 with-images 没给图的项也成卡，
   * 用类型图标兜底，绝不拿主图冒充涂装/数字版/保险/机库图。 */
  private detailSubItems(parsed: HangarSubItem[] | undefined, contains: string,
    packageId: number): HangarSubItem[] {
    const out: HangarSubItem[] = [];
    const seen = new Set<string>();
    for (const sub of parsed ?? []) {
      const key = this.detailTitleKey(sub.title);
      if (key.length === 0 || seen.has(key)) { continue; }
      seen.add(key);
      out.push(sub);
    }
    let missingIndex = 0;
    for (const part of contains.split(new RegExp('[#、\\n;；|]+'))) {
      const title = part.trim();
      const key = this.detailTitleKey(title);
      if (title.length === 0 || key.length === 0 || seen.has(key) ||
        title.indexOf('{$') >= 0 || title.indexOf('${') >= 0) {
        continue;
      }
      seen.add(key);
      out.push({
        id: packageId.toString() + '-contains-' + missingIndex.toString(),
        image: '', packageId: packageId, title: title,
        kind: this.subFallbackLabel(this.subFallbackCategory(title, '')), subtitle: '',
        insertTime: 0, chineseTitle: title, chineseSubtitle: '',
        price: 0, fromShipPrice: 0, toShipPrice: 0
      });
      missingIndex++;
    }
    return out;
  }

  private subKindLabel(kind: string, title: string = ''): string {
    const lower = kind.toLowerCase();
    if (lower === 'ship' || lower === 'vehicle') { return '舰船'; }
    if (lower.indexOf('paint') >= 0) { return '涂装'; }
    if (lower.indexOf('insurance') >= 0) { return '保险'; }
    if (lower.indexOf('hangar') >= 0) { return '机库'; }
    if (lower.indexOf('download') >= 0 || lower.indexOf('game') >= 0) { return '数字版'; }
    if (kind.length > 0 && kind !== '包含项') { return kind; }
    // kind 缺失/泛称时按标题分类（如 Self-Land Hangar → 机库）
    return this.subFallbackLabel(this.subFallbackCategory(title, kind));
  }

  @Builder
  SubItemCard(sub: HangarSubItem) {
    Row({ space: 12 }) {
      if (sub.image.length > 0) {
        // 子项图比详情主图小一两号：88×56（主图全宽×200）
        Image(sub.image).width(88).height(56).objectFit(ImageFit.Cover).borderRadius(10)
      } else {
        // RSI 没给真实图（如 Self-Land Hangar）：类型图标兜底，不冒充船图
        this.SubFallbackTile(sub, 88, 56)
      }
      Column({ space: 3 }) {
        Text(AppState.instance.itemNames.translateContains(sub.title))
          .fontSize(14).fontWeight(FontWeight.Bold).maxLines(2)
          .fontColor($r('app.color.text_primary'))
        if (AppState.instance.itemNames.translateContains(sub.title) !== sub.title) {
          Text(sub.title).fontSize(11).maxLines(1)
            .fontColor($r('app.color.text_secondary'))
        }
        if (sub.kind.length > 0 || sub.subtitle.length > 0) {
          Text(this.subKindLabel(sub.kind, sub.title) +
            (sub.subtitle.length > 0 ? ' · ' + sub.subtitle : ''))
            .fontSize(12).fontColor($r('app.color.text_secondary'))
        }
        if (sub.price > 0) {
          Text(formatUsd(sub.price)).fontSize(13).fontColor(Theme.PRIMARY)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }.width('100%').padding(10).borderRadius(14)
    .backgroundColor($r('app.color.card_background'))
    .border({ width: 1, color: $r('app.color.card_border') })
  }

  @Builder
  DetailSheet() {
    Stack() {
    Column() {
      Scroll() {
        Column({ space: 12 }) {
          if (this.selected !== undefined) {
            if (this.selected.image.length > 0) {
              Image(this.selected.image).width('100%').height(200)
                .objectFit(ImageFit.Cover).borderRadius(16)
            }
            Text(this.selected.chineseName ?? this.selected.name).fontSize(22)
              .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary')).width('100%')
            Text(this.selected.name).fontSize(13)
              .fontColor($r('app.color.text_secondary')).width('100%')
            Row({ space: 10 }) {
              this.StatBox('可融', formatUsd(this.selected.price))
              this.StatBox('当前', formatUsd(this.selected.currentPrice > 0 ? this.selected.currentPrice : this.selected.price))
              this.StatBox('节约', formatUsd(Math.max(0, this.selected.currentPrice - this.selected.price)))
            }.width('100%')
            Text('保险：' + (this.selected.insurance.length > 0 ? this.selected.insurance : '—') +
              ' · ' + this.selected.date + (this.selected.status.length > 0 ? ' · ' + this.selected.status : ''))
              .fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
            ForEach(this.detailSubItems(this.selected.items, this.selected.contains, this.selected.id),
              (sub: HangarSubItem) => {
                this.SubItemCard(sub)
              }, (sub: HangarSubItem) => sub.id + sub.title + sub.image)
          } else if (this.selectedBuyback !== undefined) {
            if (this.selectedBuyback.image.length > 0) {
              Image(this.selectedBuyback.image).width('100%').height(200)
                .objectFit(ImageFit.Cover).borderRadius(16)
            }
            Text(this.selectedBuyback.chineseName ?? this.selectedBuyback.title).fontSize(22)
              .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary')).width('100%')
            Text(this.selectedBuyback.title).fontSize(13)
              .fontColor($r('app.color.text_secondary')).width('100%')
            Row({ space: 10 }) {
              this.StatBox('回购价', formatUsd(this.selectedBuyback.price))
              this.StatBox('数量', 'x' + this.selectedBuyback.number.toString())
              this.StatBox('类型', this.selectedBuyback.isUpgrade ? '升级包' : '物品')
            }.width('100%')
            ForEach(this.detailSubItems(this.selectedBuyback.items,
              this.selectedBuyback.contains, this.selectedBuyback.id),
              (sub: HangarSubItem) => {
                this.SubItemCard(sub)
              }, (sub: HangarSubItem) => sub.id + sub.title + sub.image)
          }
          if (this.detailMsg.length > 0) {
            Text(this.detailMsg).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          }
          Column() {}.width('100%').height(8)
        }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
      // 底部操作栏（所有物品通用）
      Row({ space: 8 }) {
        if (this.selected !== undefined) {
          Button('回收').layoutWeight(1).height(46).borderRadius(23)
            .enabled(this.selected.canReclaim)
            .backgroundColor($r('app.color.page_background')).fontColor('#C0392B')
            .onClick(() => { if (this.selected !== undefined) { this.openAction('reclaim', this.selected.id); } })
          Button('礼物').layoutWeight(1).height(46).borderRadius(23)
            .enabled(this.selected.canGift)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => { if (this.selected !== undefined) { this.openAction('gift', this.selected.id); } })
          Button('跳转').layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => { AppState.instance.openExternal('https://robertsspaceindustries.com/account/pledges'); })
          Button('升级').layoutWeight(1).height(46).borderRadius(23)
            .enabled(this.selected.canUpgrade)
            .backgroundColor(Theme.PRIMARY)
            .onClick(() => { this.showDetail = false; router.pushUrl({ url: 'pages/CcuPlannerPage' }); })
          Button('日志').layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => {
              if (this.selected !== undefined) {
                this.detailMsg = '日志：' + this.selected.date + ' 入库 · ' +
                  (this.selected.status.length > 0 ? this.selected.status : 'Attributed') +
                  ' · 保险 ' + (this.selected.insurance.length > 0 ? this.selected.insurance : '—');
              }
            })
        } else if (this.selectedBuyback !== undefined) {
          Button(this.selectedBuyback.isUpgrade ? '网页回购' : '回购到购物车')
            .layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor(Theme.PRIMARY)
            .onClick(() => {
              if (this.selectedBuyback !== undefined) {
                if (this.selectedBuyback.isUpgrade) {
                  AppState.instance.openExternal('https://robertsspaceindustries.com/account/buy-back-pledges');
                } else { this.openAction('buyback', this.selectedBuyback.id); }
              }
            })
          Button('跳转').layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => { AppState.instance.openExternal('https://robertsspaceindustries.com/account/buy-back-pledges'); })
          Button('日志').layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor($r('app.color.page_background'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => { this.detailMsg = '日志：回购物品，付款在购物车/官网完成。'; })
        }
      }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 28 })
    }.width('100%').height('100%')
    .backgroundColor($r('app.color.card_background'))
    // 操作弹窗盖在详情页之上（居中模态，不在详情底部展开）
    this.ActionDialog()
    }.width('100%').height('100%')
  }


  /** 排序后机库：船在前（最新船最上），小道具靠后 */
  private sortedItems(): HangarItem[] { return sortHangarItems(this.items); }

  private openHangarDetail(item: HangarItem): void {
    this.selected = item; this.selectedBuyback = undefined;
    this.detailMsg = ''; this.closeAction(); this.showDetail = true;
    if (!this.busy && (item.items.length === 0 ||
      item.items.every((sub: HangarSubItem) => sub.image.length === 0))) {
      this.detailMsg = '子项图片更新中…';
      this.loadHangar();
    }
  }

  /** 特色大卡：最新买的船占最大块，整宽大图 */
  @Builder
  FeaturedShipCard(item: HangarItem) {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (item.image.length > 0) {
          Image(item.image).width('100%').height(196)
            .objectFit(ImageFit.Cover).borderRadius({ topLeft: 20, topRight: 20 })
        } else {
          Column() { Text('暂无图').fontSize(13).fontColor(Theme.TEXT_SECONDARY) }
            .width('100%').height(196).justifyContent(FlexAlign.Center)
            .backgroundColor($r('app.color.page_background'))
            .borderRadius({ topLeft: 20, topRight: 20 })
        }
        Row({ space: 6 }) {
          Text('我的舰船').fontSize(11).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .backgroundColor(Theme.PRIMARY)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(10)
          if (item.insurance === 'LTI') {
            Text('LTI').fontSize(11).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
              .backgroundColor(Theme.BADGE_RED)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(10)
          }
        }.padding(12)
      }.width('100%')
      Column({ space: 4 }) {
        Row() {
          Text(item.chineseName ?? item.name).fontSize(20)
            .fontWeight(FontWeight.Bold).maxLines(2)
            .fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text(formatUsd(item.price)).fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(Theme.PRIMARY)
        }.width('100%')
        Text((item.insurance.length > 0 ? '保险 ' + item.insurance + ' · ' : '') +
          item.date + (item.status.length > 0 ? ' · ' + item.status : ''))
          .fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
      }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
    }.width('100%')
    .backgroundColor($r('app.color.card_background')).borderRadius(20)
    .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
    .border({ width: 1, color: $r('app.color.card_border') })
    .shadow({ radius: 14, color: '#16000000', offsetX: 0, offsetY: 3 })
    .clip(true)
    .onClick(() => { this.openHangarDetail(item); })
  }

  build() {
    Stack() {
    Column({ space: 10 }) {
      Row() {
        Text('我的机库').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.status).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.width('100%')
      Row({ space: 28 }) {
        ForEach(SUB_TABS, (label: string, idx: number) => {
          Text(label).fontSize(16)
            .fontColor(this.subIndex === idx ? $r('app.color.primary') : $r('app.color.text_primary'))
            .fontWeight(this.subIndex === idx ? FontWeight.Bold : FontWeight.Normal)
            .padding({ bottom: 6 })
            .border({ width: { bottom: this.subIndex === idx ? 3 : 0 }, color: Theme.PRIMARY })
            .onClick(() => {
            this.subIndex = idx;
            if (idx === 1 && this.loggedIn && !this.busy) {
              this.loadBuyback();
            }
          })
        }, (label: string) => label)
      }.width('100%').justifyContent(FlexAlign.Center)

      if (this.restoring) {
        Column({ space: 12 }) {
          LoadingProgress().width(48).height(48).color(Theme.PRIMARY)
          Text('加载中…').fontSize(15).fontColor($r('app.color.text_secondary'))
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else if (!this.loggedIn) {
        Column({ space: 12 }) {
          Text('登录后查看机库').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          if (this.status.length > 0) {
            Text(this.status).fontSize(13).fontColor('#C0392B').textAlign(TextAlign.Center)
          }
          Button('登录 RSI 账号').width('70%')
            .onClick(() => { router.pushUrl({ url: 'pages/LoginPage' }); })
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else if (this.subIndex === 2) {
        Column({ space: 8 }) {
          Text('舰船升级规划').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('选起始船和目标船，算标价差价与分段链路。')
            .fontSize(14).fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
          Button('打开 CCU 升级规划').width('80%').height(46).borderRadius(23)
            .onClick(() => { router.pushUrl({ url: 'pages/CcuPlannerPage' }); })
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%').padding(24)
      } else {
        if (this.showRefreshButton) {
          Row() {
            Blank()
            Button(this.busy ? '加载中…' : (this.subIndex === 0 ? '↻ 刷新机库' : '↻ 刷新回购'))
              .enabled(!this.busy).height(30).borderRadius(15).fontSize(12)
              .padding({ left: 12, right: 12, top: 0, bottom: 0 })
              .backgroundColor($r('app.color.page_background'))
              .fontColor($r('app.color.text_secondary'))
              .onClick(() => {
                if (this.subIndex === 0) { this.loadHangar(); } else { this.loadBuyback(true); }
              })
          }.width('100%')
        }
        if (this.subIndex === 0 && this.items.length === 0 && this.debugSample.length > 0) {
          // 调试开关：解析失败样本仅本机显示，含账号页面片段勿截图外发
          Text('调试样本（勿外发）：' + this.debugSample)
            .fontSize(10).fontColor($r('app.color.text_secondary')).maxLines(8)
            .width('100%')
        }
        if (this.subIndex === 0) {
          List({ space: 10 }) {
            ForEach(this.sortedItems(), (item: HangarItem, idx: number) => {
              ListItem() {
                if (idx === 0 && isShipHangarItem(item)) {
                  this.FeaturedShipCard(item)
                } else {
                Column({ space: 6 }) {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    if (item.image.length > 0) {
                      Image(item.image).width(128).height(80)
                        .objectFit(ImageFit.Cover).borderRadius(12)
                    } else {
                      Column() { Text('暂无图').fontSize(12).fontColor(Theme.TEXT_SECONDARY) }
                        .width(128).height(80).justifyContent(FlexAlign.Center)
                        .backgroundColor($r('app.color.page_background')).borderRadius(12)
                    }
                    if (item.insurance === 'LTI') {
                      Text('LTI').fontSize(11).fontColor('#FFFFFF')
                        .backgroundColor(Theme.BADGE_RED)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(4)
                    }
                  }
                  Column({ space: 4 }) {
                    Text(item.chineseName ?? item.name).fontSize(15)
                      .fontWeight(FontWeight.Bold).maxLines(2)
                      .fontColor($r('app.color.text_primary'))
                    Row() {
                      Text(formatUsd(item.price))
                        .fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
                      Blank()
                      Text('x' + item.number.toString()).fontSize(12)
                        .fontColor($r('app.color.text_secondary'))
                    }.width('100%')
                    Text(item.date + (item.status.length > 0 ? ' · ' + item.status : ''))
                      .fontSize(12).fontColor($r('app.color.text_secondary'))
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                }.width('100%')
                if (this.expandedId === item.id) {
                  Text('保险：' + (item.insurance.length > 0 ? item.insurance : '—') +
                    ' · 日期：' + item.date +
                    (item.status.length > 0 ? ' · ' + item.status : ''))
                    .fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
                  if (AppState.instance.itemNames.translateContains(item.contains).length > 0) {
                    Text('包含：' + AppState.instance.itemNames.translateContains(item.contains)).fontSize(13)
                      .fontColor($r('app.color.text_primary')).width('100%')
                  }
                  if (AppState.instance.itemNames.translateContains(item.alsoContains).length > 0) {
                    Text('另含：' + AppState.instance.itemNames.translateContains(item.alsoContains)).fontSize(13)
                      .fontColor($r('app.color.text_primary')).width('100%')
                  }
                  ForEach(item.items, (sub: HangarSubItem) => {
                    Row({ space: 10 }) {
                      if (sub.image.length > 0) {
                        Image(sub.image).width(64).height(40)
                          .objectFit(ImageFit.Cover).borderRadius(8)
                      } else {
                        this.SubFallbackTile(sub, 64, 40)
                      }
                      Column({ space: 2 }) {
                        Text(sub.chineseTitle ?? AppState.instance.itemNames.translateContains(sub.title)).fontSize(13).maxLines(2)
                          .fontColor($r('app.color.text_primary'))
                        Text(sub.kind + (sub.subtitle.length > 0 ? ' · ' + sub.subtitle : ''))
                          .fontSize(12).fontColor($r('app.color.text_secondary'))
                      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    }.width('100%')
                  }, (sub: HangarSubItem) => sub.id + sub.title)
                  Text((item.canGift ? '可赠送 ' : '') + (item.canReclaim ? '可回收 ' : '') +
                    (item.canUpgrade ? '可升级' : ''))
                    .fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
                  Row({ space: 10 }) {
                    if (item.canReclaim) {
                      Button('熔毁').layoutWeight(1).height(40).borderRadius(20)
                        .backgroundColor($r('app.color.page_background'))
                        .fontColor('#C0392B')
                        .onClick(() => { this.openAction('reclaim', item.id); })
                    }
                    if (item.canGift) {
                      Button('赠送').layoutWeight(1).height(40).borderRadius(20)
                        .backgroundColor($r('app.color.page_background'))
                        .fontColor($r('app.color.text_primary'))
                        .onClick(() => { this.openAction('gift', item.id); })
                    }
                    if (item.canUpgrade) {
                      Button('升级规划').layoutWeight(1).height(40).borderRadius(20)
                        .backgroundColor($r('app.color.page_background'))
                        .fontColor(Theme.PRIMARY)
                        .onClick(() => { router.pushUrl({ url: 'pages/CcuPlannerPage' }); })
                    }
                  }.width('100%')
                }
                }.padding(12).width('100%')
                .backgroundColor($r('app.color.card_background')).borderRadius(16)
                .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
                .border({ width: 1, color: $r('app.color.card_border') })
                .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
                .onClick(() => { this.openHangarDetail(item); })
                }
              }
            }, (item: HangarItem) => item.id.toString())
            ListItem() {
              Column() {}.width('100%').height(112)
            }
          }.layoutWeight(1).width('100%')
        } else {
          List({ space: 10 }) {
            ForEach(this.buyback, (item: BuybackItem) => {
              ListItem() {
                Column({ space: 8 }) {
                Row({ space: 12 }) {
                  if (item.image.length > 0) {
                    Image(item.image).width(128).height(80)
                      .objectFit(ImageFit.Cover).borderRadius(8)
                  }
                  Column({ space: 4 }) {
                    Text(item.chineseName ?? item.title).fontSize(15)
                      .fontWeight(FontWeight.Bold).maxLines(2)
                      .fontColor($r('app.color.text_primary'))
                    Text(formatUsd(item.price))
                      .fontSize(15).fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                }.width('100%')
                if (item.isUpgrade) {
                  Text('升级包回购需官网令牌流程，请到网页回购操作。')
                    .fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
                } else {
                  Button('回购到购物车').width('100%').height(40).borderRadius(20)
                    .onClick(() => { this.openAction('buyback', item.id); })
                }
                }.padding(12).width('100%')
                .backgroundColor($r('app.color.card_background')).borderRadius(16)
                .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
                .border({ width: 1, color: $r('app.color.card_border') })
                .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
                .onClick(() => {
                  this.selectedBuyback = item; this.selected = undefined;
                  this.detailMsg = ''; this.closeAction(); this.showDetail = true;
                })
              }
            }, (item: BuybackItem) => item.id.toString())
            ListItem() {
              Column() {}.width('100%').height(112)
            }
          }.layoutWeight(1).width('100%')
        }
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor('#00000000')
    // 列表入口（回购到购物车等）的操作弹窗；详情打开时由详情页内那份渲染
    if (!this.showDetail) {
      this.ActionDialog()
    }
    }.width('100%').height('100%')
    .bindSheet(this.showDetail, this.DetailSheet(), {
      height: SheetSize.LARGE, dragBar: true, showClose: true,
      onDisappear: () => {
        this.showDetail = false;
        this.closeAction();
      }
    })
  }
}
