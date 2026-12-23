/**
 * 应用内官网结账：ArkWeb 打开官网购物车，注入现有会话 Cookie 免重新登录。
 * 对齐安卓版「应用内本页面跳转官网网页」；最终人机校验与付款都在官网页内完成，
 * 星泊港不自动扣款。注入失败/页面异常可回退系统浏览器打开（需在浏览器自行登录）。
 * 离开页面即清 Web Cookie，避免会话残留在 Web 沙箱（下次进入重新注入）。
 */
import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { AppState } from '../core/AppState';
import { Theme } from '../core/Theme';

// 原版 openRsiCartWebview 用 /store/pledge/cart；/store/cart 是 404（真机已证）
export const CHECKOUT_URL: string = 'https://robertsspaceindustries.com/store/pledge/cart';

@Entry
@Component
struct CheckoutWebPage {
  private controller: webview.WebviewController = new webview.WebviewController();
  @State status: string = '正在打开官网购物车…';
  @State failed: boolean = false;

  aboutToAppear(): void {
    this.injectCookies();
  }

  aboutToDisappear(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      console.error('clear web cookies failed: ' + JSON.stringify(e));
    }
  }

  /** 首个请求前注入：逐条 configCookieSync（拼成一条会被当属性吞掉） */
  private injectCookies(): void {
    const cookies: string[] = AppState.instance.http.session.webCookieStrings();
    if (cookies.length === 0) {
      this.failed = true;
      this.status = '未找到登录会话，官网页可能需要重新登录；也可回退系统浏览器打开。';
      return;
    }
    try {
      for (const c of cookies) {
        webview.WebCookieManager.configCookieSync(CHECKOUT_URL, c);
      }
      webview.WebCookieManager.configCookieSync(CHECKOUT_URL,
        'CookieConsent=accepted; Domain=.robertsspaceindustries.com; Path=/; Secure');
      this.failed = false;
      this.status = '已带登录会话打开官网购物车，付款在官网页内完成。';
    } catch (e) {
      const be = e as Record<string, Object>;
      this.failed = true;
      this.status = '会话注入失败 code=' + (be['code'] ?? 'none') +
        ' msg=' + (be['message'] ?? 'none') + '，可回退系统浏览器打开。';
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Text('官网付款').fontSize(22).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('刷新').fontSize(15).fontColor($r('app.color.primary'))
          .onClick(() => {
            this.injectCookies();
            this.controller.refresh();
          })
      }.width('100%')
      Text(this.status).fontSize(12).width('100%')
        .fontColor(this.failed ? Theme.BADGE_RED : $r('app.color.text_secondary'))
      Web({ src: CHECKOUT_URL, controller: this.controller })
        .layoutWeight(1).width('100%')
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .zoomAccess(true)
        .onPageBegin((event) => {
          this.status = '加载中：' + event.url;
        })
        .onPageEnd((event) => {
          if (!this.failed) {
            this.status = '官网页已加载，请在页内完成校验与付款。';
          }
        })
      Row() {
        Blank()
        Button('系统浏览器打开').fontSize(13).height(32).borderRadius(16)
          .padding({ left: 14, right: 14 })
          .backgroundColor($r('app.color.primary_soft'))
          .fontColor($r('app.color.primary'))
          .onClick(() => { AppState.instance.openExternal(CHECKOUT_URL); })
      }.width('100%')
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
