/**
 * 购物车/结账确认：改量、移除、清空、信用点抵扣。
 * 二次确认 → 系统人脸/指纹（或锁屏密码）验证本人 → 应用内 Web 打开官网购物车付款，
 * 对齐安卓版流程。星泊港绝不自动扣款；验证取消/不通过停在此页，
 * 设备无可用验证时显式回退由用户自选（应用内官网页 / 系统浏览器）。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { formatUsd, Theme } from '../core/Theme';
import { CartLine, CartSnapshot, parseCreditInput } from '../features/shop/CartService';
import { authenticateCheckout, CheckoutAuthOutcome } from '../features/shop/CheckoutAuth';
import { errorDetail } from '../core/errors/LoginError';
import { CreditBalanceCapsule } from './CreditBalanceCapsule';

@Entry
@Component
struct CartPage {
  @State lines: CartLine[] = [];
  @State status: string = '加载中…';
  @State busy: boolean = false;
  @State creditText: string = '';
  @State confirming: boolean = false;
  @State subtotalCents: number = 0;
  @State taxCents: number = 0;
  @State creditAppliedCents: number = 0;
  @State totalCents: number = 0;
  @State balanceCents: number = 0;
  @State creditMaxCents: number = 0;
  @State hasSummary: boolean = false;
  @State authBusy: boolean = false;
  @State authMessage: string = '';
  @State authFallback: boolean = false;
  private snap: CartSnapshot | undefined = undefined;

  aboutToAppear(): void { this.load(); }

  private async load(): Promise<void> {
    this.busy = true;
    try {
      const s: CartSnapshot = await AppState.instance.cart.fetchSnapshot();
      this.snap = s;
      this.lines = s.lines;
      this.status = s.lines.length === 0 ? '购物车是空的' : '共 ' + s.count.toString() + ' 件';
      this.subtotalCents = s.subtotalCents;
      this.taxCents = s.taxCents;
      this.creditAppliedCents = s.creditAppliedCents;
      this.totalCents = s.totalCents;
      this.balanceCents = s.balanceCents;
      this.creditMaxCents = s.creditMaxCents;
      this.hasSummary = true;
    } catch (e) {
      this.status = '加载失败：' + errorDetail(e as Object);
    } finally { this.busy = false; }
  }

  private summaryText(): string {
    return '小计 ' + formatUsd(this.subtotalCents) + ' · 税费 ' + formatUsd(this.taxCents) +
      ' · 信用点抵扣 -' + formatUsd(this.creditAppliedCents) +
      ' · 应付 ' + formatUsd(this.totalCents);
  }

  /** 结账：先系统验证本人，通过才应用内打开官网购物车；失败显式提示不放行 */
  private async startCheckout(): Promise<void> {
    if (this.busy || this.authBusy) { return; }
    this.authBusy = true;
    this.authMessage = '正在进行人脸/指纹验证…';
    this.authFallback = false;
    try {
      const outcome: CheckoutAuthOutcome = await authenticateCheckout();
      if (outcome.ok) {
        this.authMessage = '';
        this.confirming = false;
        router.pushUrl({ url: 'pages/CheckoutWebPage' });
      } else {
        this.authMessage = outcome.message;
        this.authFallback = outcome.fallback;
      }
    } finally {
      this.authBusy = false;
    }
  }

  private async act(fn: () => Promise<void>): Promise<void> {
    if (this.busy) { return; }
    this.busy = true; this.confirming = false;
    this.authMessage = ''; this.authFallback = false;
    try { await fn(); } catch (e) { this.status = '操作失败：' + errorDetail(e as Object); }
    finally { this.busy = false; }
    await this.load();
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Text('购物车').fontSize(26).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        CreditBalanceCapsule({ balanceCents: this.balanceCents, known: this.hasSummary })
        Blank()
        Text(this.status).fontSize(12).maxLines(1).fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.primary_soft'))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(12)
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.lines.length === 0 && !this.busy) {
        Column({ space: 10 }) {
          Text('购物车是空的').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('去商店挑一件，点「加入购物车」').fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else {
        List({ space: 12 }) {
          ForEach(this.lines, (line: CartLine) => {
            ListItem() {
              Column({ space: 10 }) {
                Row({ space: 14 }) {
                  if (line.image.length > 0) {
                    Image(line.image).width(112).height(74)
                      .objectFit(ImageFit.Cover).borderRadius(12)
                  } else {
                    Column() { Text('暂无图').fontSize(12).fontColor(Theme.TEXT_SECONDARY) }
                      .width(112).height(74).justifyContent(FlexAlign.Center)
                      .backgroundColor($r('app.color.primary_soft')).borderRadius(12)
                  }
                  Column({ space: 5 }) {
                    Text(line.title).fontSize(16).fontWeight(FontWeight.Bold).maxLines(2)
                      .fontColor($r('app.color.text_primary'))
                    Row({ space: 6 }) {
                      Text('单价 ' + formatUsd(line.unitCents)).fontSize(12)
                        .fontColor($r('app.color.text_secondary'))
                      if (line.isWarbond) {
                        Text('战争债券').fontSize(11).fontColor(Theme.BADGE_RED)
                          .border({ width: 1, color: Theme.BADGE_RED })
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 }).borderRadius(9)
                      }
                    }
                    Blank()
                    Row() {
                      Blank()
                      Text(formatUsd(line.totalCents)).fontSize(20)
                        .fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
                    }.width('100%')
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1).height(74)
                }.width('100%')
                Row({ space: 10 }) {
                  Row({ space: 2 }) {
                    Button('−').width(38).height(34).borderRadius(17)
                      .fontSize(16).enabled(!this.busy && line.qty > 1)
                      .backgroundColor('#00000000').fontColor($r('app.color.primary'))
                      .onClick(() => { this.act(async () => {
                        await AppState.instance.cart.updateQty(line, line.qty - 1); }); })
                    Text(line.qty.toString()).fontSize(15).fontWeight(FontWeight.Bold)
                      .width(30).textAlign(TextAlign.Center)
                      .fontColor($r('app.color.text_primary'))
                    Button('+').width(38).height(34).borderRadius(17)
                      .fontSize(16).enabled(!this.busy)
                      .backgroundColor('#00000000').fontColor($r('app.color.primary'))
                      .onClick(() => { this.act(async () => {
                        await AppState.instance.cart.updateQty(line, line.qty + 1); }); })
                  }.backgroundColor($r('app.color.primary_soft')).borderRadius(17)
                  .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                  Blank()
                  Button('移除').fontSize(13).height(34).borderRadius(17)
                    .enabled(!this.busy)
                    .backgroundColor('#00000000').fontColor(Theme.BADGE_RED)
                    .onClick(() => { this.act(async () => {
                      await AppState.instance.cart.remove(line); }); })
                }.width('100%').alignItems(VerticalAlign.Center)
              }.padding(12).width('100%')
              .backgroundColor($r('app.color.card_background')).borderRadius(18)
              .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
              .border({ width: 1, color: $r('app.color.card_border') })
              .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
            }
          }, (line: CartLine) => line.id)
        }.layoutWeight(1).width('100%')
      }
      if (this.hasSummary) {
        Column({ space: 8 }) {
          Row() {
            Text('小计').fontSize(14).fontColor($r('app.color.text_secondary'))
            Blank()
            Text(formatUsd(this.subtotalCents)).fontSize(14)
              .fontColor($r('app.color.text_primary'))
          }.width('100%')
          Row() {
            Text('税费').fontSize(14).fontColor($r('app.color.text_secondary'))
            Blank()
            Text(formatUsd(this.taxCents)).fontSize(14)
              .fontColor($r('app.color.text_primary'))
          }.width('100%')
          Row() {
            Text('信用点抵扣').fontSize(14).fontColor($r('app.color.text_secondary'))
            Blank()
            Text('-' + formatUsd(this.creditAppliedCents)).fontSize(14)
              .fontColor(Theme.PRICE_GREEN)
          }.width('100%')
          Divider().color($r('app.color.divider'))
          Row() {
            Text('应付').fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text(formatUsd(this.totalCents)).fontSize(24).fontWeight(FontWeight.Bold)
              .fontColor(Theme.PRIMARY)
          }.width('100%').alignItems(VerticalAlign.Center)
          Text('信用点最多可抵 ' + formatUsd(this.creditMaxCents))
            .fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
          Row({ space: 10 }) {
            TextInput({ placeholder: '信用点抵扣（美元）', text: this.creditText })
              .layoutWeight(1).height(42).borderRadius(21).fontSize(14)
              .backgroundColor($r('app.color.primary_soft'))
              .onChange((v: string) => { this.creditText = v; this.confirming = false; })
            Button('抵扣').fontSize(14).fontWeight(FontWeight.Bold)
              .height(42).borderRadius(21).enabled(!this.busy)
              .backgroundColor(Theme.PRIMARY).fontColor('#FFFFFF')
              .onClick(() => {
                const cents: number = parseCreditInput(this.creditText);
                if (cents < 0) { this.status = '抵扣金额格式不对，例：10 或 10.50'; return; }
                this.act(async () => { await AppState.instance.cart.applyCredit(cents); });
              })
            Button('清空').fontSize(14).height(42).borderRadius(21)
              .enabled(!this.busy && this.lines.length > 0)
              .backgroundColor('#00000000').fontColor(Theme.BADGE_RED)
              .onClick(() => { this.act(async () => { await AppState.instance.cart.clear(); }); })
          }.width('100%')
        }.padding(16).width('100%')
        .backgroundColor($r('app.color.card_background')).borderRadius(18)
        .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
      }
      if (!this.confirming) {
        Button('结账确认').width('100%').height(50).borderRadius(25)
          .fontSize(16).fontWeight(FontWeight.Bold)
          .backgroundColor(Theme.PRIMARY).fontColor('#FFFFFF')
          .enabled(!this.busy && this.lines.length > 0)
          .onClick(() => { this.confirming = true; })
      } else {
        Column({ space: 10 }) {
          Text('确认订单').fontSize(16).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary')).width('100%')
          Text(this.summaryText()).fontSize(14).lineHeight(20)
            .fontColor($r('app.color.text_primary')).width('100%')
          Text('星泊港不会自动扣款。点付款后先系统人脸/指纹（或锁屏密码）验证本人，再在应用内打开官网购物车，RSI 人机校验与 Stripe/支付宝等付款都在官网页内完成；购物车与信用点抵扣已同步到你的账号。')
            .fontSize(13).lineHeight(19)
            .fontColor($r('app.color.text_secondary')).width('100%')
          if (this.authMessage.length > 0) {
            Text(this.authMessage).fontSize(13).lineHeight(18).width('100%')
              .fontColor(this.authBusy ? $r('app.color.text_secondary') : Theme.BADGE_RED)
              .backgroundColor($r('app.color.primary_soft'))
              .padding({ left: 10, right: 10, top: 8, bottom: 8 }).borderRadius(10)
          }
          Row({ space: 10 }) {
            Button(this.authBusy ? '验证中…' : '验证并付款')
              .fontSize(15).fontWeight(FontWeight.Bold)
              .layoutWeight(1).height(46).borderRadius(23)
              .backgroundColor(Theme.PRIMARY).fontColor('#FFFFFF')
              .enabled(!this.busy && !this.authBusy)
              .onClick(() => { this.startCheckout(); })
            Button('再想想').fontSize(15)
              .layoutWeight(1).height(46).borderRadius(23)
              .backgroundColor($r('app.color.primary_soft'))
              .fontColor($r('app.color.primary'))
              .enabled(!this.authBusy)
              .onClick(() => {
                this.confirming = false;
                this.authMessage = ''; this.authFallback = false;
              })
          }.width('100%')
          if (this.authFallback) {
            Row({ space: 10 }) {
              Button('仍在应用内打开官网').fontSize(13)
                .layoutWeight(1).height(42).borderRadius(21)
                .backgroundColor($r('app.color.primary_soft'))
                .fontColor($r('app.color.primary'))
                .onClick(() => {
                  this.confirming = false;
                  this.authMessage = ''; this.authFallback = false;
                  router.pushUrl({ url: 'pages/CheckoutWebPage' });
                })
              Button('系统浏览器打开').fontSize(13)
                .layoutWeight(1).height(42).borderRadius(21)
                .backgroundColor($r('app.color.primary_soft'))
                .fontColor($r('app.color.primary'))
                .onClick(() => {
                  AppState.instance.openExternal('https://robertsspaceindustries.com/store/pledge/cart');
                })
            }.width('100%')
          }
        }.padding(16).width('100%')
        .backgroundColor($r('app.color.card_background')).borderRadius(18)
        .border({ width: 1, color: Theme.PRIMARY })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
