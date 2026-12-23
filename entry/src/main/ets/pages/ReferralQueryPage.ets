/**
 * 邀请查询：输入邀请码 → GraphQL referralCode.validate（ReferralService）。
 * cantValidateCaptcha=true 显式提示需验证码暂无法校验（不误报为无效码）；
 * GraphQL errors / 网络错误显式展示。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import { ReferralResult } from '../features/tools/PlayerSearchService';

@Component
struct ReferralInfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  build() {
    Row() {
      Text(this.label).fontSize(14).fontColor($r('app.color.text_secondary'))
      Blank()
      Text(this.value.length > 0 ? this.value : '—').fontSize(14)
        .fontColor($r('app.color.text_primary'))
    }.width('100%').padding({ top: 10, bottom: 10 })
  }
}

@Entry
@Component
struct ReferralQueryPage {
  @State code: string = '';
  @State busy: boolean = false;
  @State message: string = '';
  @State result: ReferralResult | undefined = undefined;

  private async query(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.message = '';
    this.result = undefined;
    try {
      this.result = await AppState.instance.referral.validateCode(this.code);
    } catch (e) {
      this.message = '查询失败：' + errorDetail(e as Object);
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
      Text('邀请查询').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      TextInput({ placeholder: '输入邀请码（Referral Code）', text: this.code })
        .type(InputType.Normal).height(48).borderRadius(12)
        .backgroundColor($r('app.color.card_background'))
        .onChange((v: string) => { this.code = v; })
        .onSubmit(() => { this.query(); })
      Button(this.busy ? '查询中…' : '查询').width('100%').height(48).borderRadius(24)
        .enabled(!this.busy)
        .onClick(() => { this.query(); })
      if (this.message.length > 0) {
        Text(this.message).fontSize(14).fontColor('#C0392B').width('100%')
      }
      if (this.result !== undefined) {
        Scroll() {
          Column({ space: 12 }) {
            if (this.result.cantValidateCaptcha) {
              Text('需要验证码，暂无法校验该邀请码（cantValidateCaptcha）。' +
                '这不代表邀请码无效，请稍后重试或到官网邀请页校验。')
                .fontSize(14).fontColor('#B7791F').width('100%')
                .padding(12).backgroundColor($r('app.color.card_background'))
                .borderRadius(12)
                .border({ width: 1, color: $r('app.color.card_border') })
            } else if (this.result.isValid) {
              Text('邀请码有效').fontSize(17).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.primary')).alignSelf(ItemAlign.Start)
            } else {
              Text('邀请码无效').fontSize(17).fontWeight(FontWeight.Bold)
                .fontColor('#C0392B').alignSelf(ItemAlign.Start)
            }
            if (this.result.displayName.length > 0 || this.result.handle.length > 0 ||
              this.result.avatar.length > 0) {
              Row({ space: 12 }) {
                if (this.result.avatar.length > 0) {
                  Image(this.result.avatar).width(64).height(64)
                    .objectFit(ImageFit.Cover).borderRadius(32)
                }
                Column({ space: 4 }) {
                  Text(this.result.displayName.length > 0 ?
                    this.result.displayName : this.result.handle)
                    .fontSize(20).fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.text_primary'))
                  if (this.result.handle.length > 0) {
                    Text(this.result.handle).fontSize(14)
                      .fontColor($r('app.color.text_secondary'))
                  }
                }.alignItems(HorizontalAlign.Start)
              }.width('100%')
            }
            if (this.result.nextRewardTitle.length > 0 ||
              this.result.nextRewardImage.length > 0) {
              Column({ space: 8 }) {
                Text('下一档奖励').fontSize(15).fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
                if (this.result.nextRewardImage.length > 0) {
                  Image(this.result.nextRewardImage).width('100%').height(180)
                    .objectFit(ImageFit.Cover).borderRadius(12)
                }
                ReferralInfoRow({ label: '奖励', value: this.result.nextRewardTitle })
              }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 4 })
              .backgroundColor($r('app.color.card_background')).borderRadius(16)
              .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
              .border({ width: 1, color: $r('app.color.card_border') })
            }
          }.width('100%')
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
