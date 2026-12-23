/**
 * 角色重置（Character Reset / Repair）：原版 RefugeNext 未实现此功能，
 * 官方入口为 RSI 账号页 https://robertsspaceindustries.com/account/reset
 * （Character Repair 工具，可能被 CIG 临时禁用，禁用时官网页会明示）。
 * 危险操作三级门（对齐机库熔毁）：后果警告 → 二次确认 → 先询问再身份验证，
 * 通过后才在应用内打开官网重置页（注入会话 Cookie），最终提交在官网页内完成，
 * 星泊港不代提交、不假报成功；验证失败显原文停留，暂不验证不执行任何操作。
 * 离开页面即清 Web Cookie。
 */
import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { AppState } from '../core/AppState';
import { Theme } from '../core/Theme';
import { authenticateCheckout, CheckoutAuthOutcome } from '../features/shop/CheckoutAuth';

export const CHARACTER_RESET_URL: string =
  'https://robertsspaceindustries.com/account/reset';

@Entry
@Component
struct CharacterResetPage {
  private controller: webview.WebviewController = new webview.WebviewController();
  /** 0 警告 / 1 二次确认 / 2 询问人脸 / 3 官网页 */
  @State stage: number = 0;
  @State busy: boolean = false;
  @State message: string = '';
  @State failed: boolean = false;
  @State authFallback: boolean = false;
  @State webStatus: string = '';

  aboutToDisappear(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      console.error('clear web cookies failed: ' + JSON.stringify(e));
    }
  }

  /** 第三级：明确点「进行身份验证」后才弹系统验证，通过才开官网页 */
  private async verifyAndOpen(): Promise<void> {
    if (this.busy || this.stage !== 2) { return; }
    this.busy = true;
    this.message = '';
    this.authFallback = false;
    const outcome: CheckoutAuthOutcome =
      await authenticateCheckout('确认是本人后前往角色重置');
    this.busy = false;
    if (!outcome.ok) {
      this.failed = true;
      this.authFallback = outcome.fallback;
      this.message = outcome.fallback ?
        outcome.message + '。可点下方仍要前往（已二次确认）。' :
        outcome.message + '，未前往重置页。';
      return;
    }
    this.openOfficialPage();
  }

  private openOfficialPage(): void {
    const cookies: string[] = AppState.instance.http.session.webCookieStrings();
    if (cookies.length === 0) {
      this.failed = true;
      this.message = '未找到登录会话，请先登录后再重置；未执行任何操作。';
      return;
    }
    try {
      for (const c of cookies) {
        webview.WebCookieManager.configCookieSync(CHARACTER_RESET_URL, c);
      }
      webview.WebCookieManager.configCookieSync(CHARACTER_RESET_URL,
        'CookieConsent=accepted; Domain=.robertsspaceindustries.com; Path=/; Secure');
    } catch (e) {
      const be = e as Record<string, Object>;
      this.failed = true;
      this.message = '会话注入失败 code=' + (be['code'] ?? 'none') +
        ' msg=' + (be['message'] ?? 'none') + '，未前往重置页。';
      return;
    }
    this.failed = false;
    this.message = '';
    this.webStatus = '已带登录会话打开官网重置页，最终提交在官网页内完成。';
    this.stage = 3;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Text('角色重置').fontSize(22).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        if (this.stage === 3) {
          Text('刷新').fontSize(15).fontColor($r('app.color.primary'))
            .onClick(() => { this.controller.refresh(); })
        }
      }.width('100%')

      if (this.stage < 3) {
        Column({ space: 10 }) {
          Text('⚠ 危险操作：角色重置不可撤销').fontSize(18)
            .fontWeight(FontWeight.Bold).fontColor(Theme.BADGE_RED)
          Text('重置后游戏内角色恢复默认状态：aUEC、游戏内购买的舰船/装备/物品、'
            + '位置与外观等进度将被清除，只保留账号机库里的认捐物品。'
            + '重置有冷却期，期间不能再次重置；工具也可能被官方临时禁用。'
            + '卡死/数据损坏时才建议使用，正常游玩不要重置。')
            .fontSize(14).fontColor($r('app.color.text_primary'))
          Text('流程：二次确认 → 身份验证 → 官网重置页内最终提交。'
            + '星泊港不会替你提交，官网页显示的结果为准。')
            .fontSize(13).fontColor($r('app.color.text_secondary'))
        }.width('100%').padding(16).borderRadius(16)
        .backgroundColor($r('app.color.card_background'))
        .border({ width: 1, color: Theme.BADGE_RED })
      }

      if (this.message.length > 0) {
        Text(this.message).fontSize(13).width('100%')
          .fontColor(this.failed ? Theme.BADGE_RED : $r('app.color.text_secondary'))
      }

      if (this.stage === 0) {
        Button('我已了解后果，继续').width('100%').height(48).borderRadius(24)
          .backgroundColor(Theme.BADGE_RED).fontColor('#FFFFFF')
          .onClick(() => { this.stage = 1; this.message = ''; })
        Button('取消').width('100%').height(44).borderRadius(22)
          .backgroundColor($r('app.color.primary_soft'))
          .fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
      } else if (this.stage === 1) {
        Text('二次确认：真的要重置当前账号的角色吗？此操作不可撤销。')
          .fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).width('100%')
        Button('确认重置，继续验证').width('100%').height(48).borderRadius(24)
          .backgroundColor(Theme.BADGE_RED).fontColor('#FFFFFF')
          .onClick(() => { this.stage = 2; this.message = ''; })
        Button('取消，不重置').width('100%').height(44).borderRadius(22)
          .backgroundColor($r('app.color.primary_soft'))
          .fontColor($r('app.color.primary'))
          .onClick(() => { this.stage = 0; })
      } else if (this.stage === 2) {
        Text('最后把关：是否进行身份验证？点「暂不验证」不会执行任何操作。')
          .fontSize(15).fontColor($r('app.color.text_primary')).width('100%')
        Row({ space: 12 }) {
          Button('暂不验证').layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor($r('app.color.primary_soft'))
            .fontColor($r('app.color.primary'))
            .onClick(() => { this.stage = 0; this.message = ''; })
          Button(this.busy ? '验证中…' : '进行身份验证')
            .layoutWeight(1).height(46).borderRadius(23)
            .backgroundColor(Theme.BADGE_RED).fontColor('#FFFFFF')
            .enabled(!this.busy)
            .onClick(() => { this.verifyAndOpen(); })
        }.width('100%')
        if (this.authFallback) {
          Button('设备无可用验证，仍要前往官网重置页').width('100%')
            .height(44).borderRadius(22)
            .backgroundColor($r('app.color.card_background'))
            .fontColor(Theme.BADGE_RED)
            .onClick(() => { this.openOfficialPage(); })
        }
      } else {
        Text(this.webStatus).fontSize(12).width('100%')
          .fontColor($r('app.color.text_secondary'))
        Web({ src: CHARACTER_RESET_URL, controller: this.controller })
          .layoutWeight(1).width('100%')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .zoomAccess(true)
          .onPageBegin((event) => {
            this.webStatus = '加载中：' + event.url;
          })
          .onPageEnd((event) => {
            this.webStatus = '官网页已加载，请在页内确认并提交重置，结果以官网显示为准。';
          })
        Row() {
          Blank()
          Button('系统浏览器打开').fontSize(13).height(32).borderRadius(16)
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.primary_soft'))
            .fontColor($r('app.color.primary'))
            .onClick(() => { AppState.instance.openExternal(CHARACTER_RESET_URL); })
        }.width('100%')
      }
      Blank()
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
