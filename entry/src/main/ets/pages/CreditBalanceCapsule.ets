/**
 * 信用点余额胶囊：商店/购物车标题行共用，紧贴标题右侧方便玩家随时看余额。
 * 紧凑版（高 36，与标题行按钮齐平）：金币圆标 + 小字标签/加粗金额两行；
 * 未知（未加载/失败且无缓存）显示 —，不误报 $0。
 */
import { Theme, formatUsd } from '../core/Theme';

/** 余额文案：known=false 时显示 —（区别于真实余额 $0.00）。 */
export function creditBalanceLabel(balanceCents: number, known: boolean): string {
  return known ? formatUsd(balanceCents) : '—';
}

@Component
export struct CreditBalanceCapsule {
  @Prop balanceCents: number = 0;
  @Prop known: boolean = false;

  build() {
    Row({ space: 7 }) {
      Column() {
        Text('$').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
      }.width(24).height(24).justifyContent(FlexAlign.Center).borderRadius(12)
      .linearGradient({ angle: 135, colors: [[Theme.PRIMARY, 0], [Theme.PRICE_GREEN, 1]] })
      .shadow({ radius: 5, color: '#332E9E4F', offsetX: 0, offsetY: 2 })
      Column({ space: 0 }) {
        Text('信用点余额').fontSize(9).fontColor($r('app.color.text_secondary'))
        Text(creditBalanceLabel(this.balanceCents, this.known))
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor(Theme.PRICE_GREEN)
      }.alignItems(HorizontalAlign.Start)
    }
    .height(36)
    .padding({ left: 6, right: 12, top: 4, bottom: 4 }).borderRadius(18)
    .backgroundColor($r('app.color.card_background'))
    .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
    .border({ width: 1, color: $r('app.color.card_border') })
    .shadow({ radius: 8, color: '#14000000', offsetX: 0, offsetY: 2 })
  }
}
