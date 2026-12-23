/**
 * 转移账号：将当前账号复制到 PTU。输入当前密码（仅内存，提交/离开即清空，
 * 不落盘），二次确认后提交；成功/失败显式展示。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import { AccountTransferResult } from '../features/tools/AccountTransferService';

@Entry
@Component
struct AccountTransferPage {
  @State password: string = '';
  @State busy: boolean = false;
  @State confirming: boolean = false;
  @State message: string = '';
  @State success: boolean = false;

  aboutToDisappear(): void {
    this.password = '';
  }

  private async submit(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.confirming = false;
    this.message = '';
    this.success = false;
    const password = this.password;
    this.password = '';
    try {
      const result: AccountTransferResult =
        await AppState.instance.accountTransfer.transferToPtu(password);
      this.success = result.ok;
      this.message = result.message;
    } catch (e) {
      this.message = '转移失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { this.password = ''; router.back(); })
        Blank()
      }.width('100%')
      Text('转移账号').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      Text('将当前账号复制到 PTU（测试服），含机库与设置；PTU 旧数据将被覆盖。' +
        '完成后 RSI 会发邮件通知。密码仅用于本次确认，不保存。')
        .fontSize(14).fontColor($r('app.color.text_secondary')).width('100%')
      TextInput({ placeholder: '当前账号密码', text: this.password })
        .type(InputType.Password).height(48).borderRadius(12)
        .backgroundColor($r('app.color.card_background'))
        .onChange((v: string) => { this.password = v; this.confirming = false; })
      if (!this.confirming) {
        Button(this.busy ? '提交中…' : '转移到 PTU').width('100%').height(48).borderRadius(24)
          .enabled(!this.busy && this.password.length > 0)
          .onClick(() => { this.confirming = true; this.message = ''; })
      } else {
        Column({ space: 10 }) {
          Text('确认转移？当前账号将复制到 PTU 并覆盖 PTU 旧数据，此操作不可撤销。')
            .fontSize(14).fontColor('#B7791F').width('100%')
          Row({ space: 12 }) {
            Button('取消').layoutWeight(1).height(48).borderRadius(24)
              .backgroundColor($r('app.color.card_background'))
              .fontColor($r('app.color.text_primary'))
              .onClick(() => { this.confirming = false; })
            Button('确认转移').layoutWeight(1).height(48).borderRadius(24)
              .enabled(!this.busy)
              .onClick(() => { this.submit(); })
          }.width('100%')
        }.width('100%').padding(12)
        .backgroundColor($r('app.color.card_background')).borderRadius(12)
        .border({ width: 1, color: $r('app.color.card_border') })
      }
      if (this.message.length > 0) {
        Text(this.message).fontSize(14)
          .fontColor(this.success ? $r('app.color.primary') : '#C0392B')
          .width('100%')
      }
      Blank()
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
