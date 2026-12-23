import { router } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { AppState } from '../core/AppState';
import { LoginStep } from '../features/auth/LoginService';
import { errorDetail } from '../core/errors/LoginError';

/**
 * 登录页：三步状态机 credentials / captcha / code（照原版 UI 状态机语义）。
 * 密码只在内存，登录完成即清空输入框；mock 开关供无真机联调时演练。
 */
@Entry
@Component
struct LoginPage {
  @State step: LoginStep = LoginStep.CREDENTIALS;
  @State username: string = '';
  @State password: string = '';
  @State captcha: string = '';
  @State code: string = '';
  @State message: string = '';
  @State busy: boolean = false;
  @State mockMode: boolean = false;
  @State captchaPixelMap: image.PixelMap | undefined = undefined;
  @State vaultStatus: string = '';
  @State canEnterMain: boolean = false;
  @State addingAccount: boolean = false;

  aboutToAppear(): void {
    this.checkRestoredSession();
  }

  /** 仅当恢复的会话已校验有效才自动进主界面；
   * 失效已在启动校验时清除并在此提示重登；未校验成（网络）保留会话，
   * 给「进入主界面重试」入口，不误判失效也不自动跳。
   * 添加账号模式不自动跳（当前账号保留，登录新账号后切换过去）。 */
  private async checkRestoredSession(): Promise<void> {
    await AppState.instance.whenReady();
    this.vaultStatus = AppState.instance.vault.status;
    this.addingAccount = AppState.instance.addingAccount;
    if (this.addingAccount) {
      this.message = '';
      return;
    }
    if (AppState.instance.sessionValid) {
      router.replaceUrl({ url: 'pages/Index' });
      return;
    }
    if (AppState.instance.sessionStatus === 'invalid') {
      this.message = AppState.instance.sessionMessage;
    } else if (AppState.instance.sessionStatus === 'unverified' &&
      AppState.instance.isLoggedIn) {
      this.canEnterMain = true;
      this.message = AppState.instance.sessionMessage;
    }
  }

  /** 放弃添加：恢复原账号会话后返回账号列表 */
  private async cancelAdd(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.password = '';
    this.code = '';
    try {
      await AppState.instance.cancelAddAccount();
    } finally {
      this.busy = false;
    }
    router.back();
  }

  private async refreshCaptcha(): Promise<void> {
    try {
      const bytes = await AppState.instance.login.fetchCaptchaImage();
      if (bytes.byteLength === 0) {
        return;
      }
      // TODO(DevEco): 核对 createImageSource(ArrayBuffer).createPixelMap() 签名
      const source = image.createImageSource(bytes);
      this.captchaPixelMap = await source.createPixelMap();
    } catch (e) {
      const be = e as Record<string, Object>;
      this.message = '验证码图片加载失败，点击图片重试（code=' +
        (be['code'] ?? 'none') + ' msg=' + (be['message'] ?? 'none') + '）';
    }
  }

  private async submitCredentials(): Promise<void> {
    this.busy = true;
    this.message = '';
    try {
      AppState.instance.login.mockMode = this.mockMode;
      const outcome = await AppState.instance.login.signIn(
        this.username.trim(), this.password,
        this.step === LoginStep.CAPTCHA ? this.captcha.trim() : '');
      this.step = outcome.step;
      this.message = outcome.message;
      if (outcome.step === LoginStep.CAPTCHA) {
        this.captcha = '';
        await this.refreshCaptcha();
      }
      if (outcome.step === LoginStep.DONE) {
        await AppState.instance.completeLogin();
        this.password = '';
        router.replaceUrl({ url: 'pages/Index' });
      }
    } catch (e) {
      this.message = '登录失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  private async submitCode(): Promise<void> {
    this.busy = true;
    this.message = '';
    try {
      const outcome = await AppState.instance.login.submitCode(this.code.trim());
      this.step = outcome.step;
      this.message = outcome.message;
      if (outcome.step === LoginStep.CAPTCHA) {
        this.captcha = '';
        await this.refreshCaptcha();
      }
      if (outcome.step === LoginStep.DONE) {
        await AppState.instance.completeLogin();
        this.password = '';
        this.code = '';
        router.replaceUrl({ url: 'pages/Index' });
      }
    } catch (e) {
      this.message = '验证失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 14 }) {
      if (this.addingAccount) {
        Row() {
          Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
            .padding({ top: 8, bottom: 8, right: 16 })
            .onClick(() => { this.cancelAdd(); })
          Blank()
        }.width('100%')
      }
      Text(this.addingAccount ? '添加 RSI 账号' : '登录 RSI 账号')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .margin({ top: this.addingAccount ? 8 : 40 })
      if (this.addingAccount) {
        Text('登录后将切换到新账号，当前账号保留在账号列表中。')
          .fontSize(13).fontColor($r('app.color.text_secondary'))
      }

      if (this.step !== LoginStep.CODE) {
        TextInput({ placeholder: '邮箱', text: this.username })
          .type(InputType.Email)
          .height(48).borderRadius(12)
          .backgroundColor($r('app.color.card_background'))
          .onChange((v: string) => {
            this.username = v;
          })
        TextInput({ placeholder: '密码', text: this.password })
          .type(InputType.Password)
          .height(48).borderRadius(12)
          .backgroundColor($r('app.color.card_background'))
          .onChange((v: string) => {
            this.password = v;
          })
      }

      if (this.step === LoginStep.CAPTCHA) {
        if (this.captchaPixelMap !== undefined) {
          Image(this.captchaPixelMap)
            .width(180)
            .height(60)
            .objectFit(ImageFit.Contain)
            .onClick(() => {
              this.refreshCaptcha();
            })
        } else {
          Text('验证码图片加载中，点击刷新')
            .onClick(() => {
              this.refreshCaptcha();
            })
        }
        TextInput({ placeholder: '图片验证码', text: this.captcha })
          .type(InputType.Normal)
          .onChange((v: string) => {
            this.captcha = v;
          })
        Button('换一张')
          .fontSize(13)
          .onClick(() => {
            this.captcha = '';
            this.refreshCaptcha();
          })
      }

      if (this.step === LoginStep.CODE) {
        Text('请输入邮箱/双因素验证码')
        TextInput({ placeholder: '验证码', text: this.code })
          .type(InputType.Normal)
          .onChange((v: string) => {
            this.code = v;
          })
      }

      if (this.message.length > 0) {
        Text(this.message)
          .fontColor('#C0392B')
          .fontSize(14)
      }

      Button(this.busy ? '处理中…' : (this.step === LoginStep.CODE ? '验证' : '登录'))
        .width('100%').height(48).borderRadius(24)
        .enabled(!this.busy)
        .onClick(() => {
          if (this.step === LoginStep.CODE) {
            this.submitCode();
          } else {
            this.submitCredentials();
          }
        })

      if (this.canEnterMain) {
        Button('进入主界面重试')
          .width('100%')
          .onClick(() => { router.replaceUrl({ url: 'pages/Index' }); })
      }

      Row() {
        Text('Mock 演练模式')
          .fontSize(13)
          .fontColor('#888888')
        Toggle({ type: ToggleType.Switch, isOn: this.mockMode })
          .onChange((isOn: boolean) => {
            this.mockMode = isOn;
          })
      }

      if (this.vaultStatus.length > 0) {
        Text(this.vaultStatus)
          .fontSize(12)
          .fontColor('#888888')
      }
      Text('凭据只保存在本机安全存储，密码不落盘；应用直连 RSI，无自有服务器。')
        .fontSize(12)
        .fontColor('#999999')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 24, right: 24, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
