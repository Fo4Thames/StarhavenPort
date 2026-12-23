/**
 * 礼物兑换：手动输入兑换码 + 活动 ID，二次确认后提交
 * （promotionalCode.validate 即领取动作，不可撤销）。
 * 原版列表由原作者服务器下发，星泊港不用作者服务器，故手动输入。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import { GiftRedeemResult } from '../features/tools/GiftRedeemService';

@Entry
@Component
struct GiftRedeemPage {
  @State code: string = '';
  @State promoId: string = '';
  @State busy: boolean = false;
  @State confirming: boolean = false;
  @State message: string = '';
  @State success: boolean = false;

  private async submit(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.confirming = false;
    this.message = '';
    this.success = false;
    try {
      const result: GiftRedeemResult =
        await AppState.instance.giftRedeem.redeem(this.code, this.promoId);
      if (result.isValid) {
        this.success = true;
        this.message = '领取成功，奖励已发放到当前账号机库。';
      } else {
        this.message = '兑换失败：' +
          (result.error.length > 0 ? result.error : '兑换码无效或已领取');
      }
    } catch (e) {
      this.message = '兑换失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
      }.width('100%')
      Text('礼物兑换').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      Text('输入活动兑换码和活动 ID 领取奖励。提交即领取到当前登录账号，不可撤销。')
        .fontSize(14).fontColor($r('app.color.text_secondary')).width('100%')
      TextInput({ placeholder: '兑换码（Code）', text: this.code })
        .type(InputType.Normal).height(48).borderRadius(12)
        .backgroundColor($r('app.color.card_background'))
        .onChange((v: string) => { this.code = v; this.confirming = false; })
      TextInput({ placeholder: '活动 ID（Promo ID）', text: this.promoId })
        .type(InputType.Normal).height(48).borderRadius(12)
        .backgroundColor($r('app.color.card_background'))
        .onChange((v: string) => { this.promoId = v; this.confirming = false; })
      if (!this.confirming) {
        Button(this.busy ? '提交中…' : '兑换').width('100%').height(48).borderRadius(24)
          .enabled(!this.busy && this.code.trim().length > 0 &&
            this.promoId.trim().length > 0)
          .onClick(() => { this.confirming = true; this.message = ''; })
      } else {
        Column({ space: 10 }) {
          Text('确认领取？兑换码 ' + this.code.trim() + '（活动 ' +
            this.promoId.trim() + '）将发放到当前账号，不可撤销。')
            .fontSize(14).fontColor('#B7791F').width('100%')
          Row({ space: 12 }) {
            Button('取消').layoutWeight(1).height(48).borderRadius(24)
              .backgroundColor($r('app.color.card_background'))
              .fontColor($r('app.color.text_primary'))
              .onClick(() => { this.confirming = false; })
            Button('确认领取').layoutWeight(1).height(48).borderRadius(24)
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
