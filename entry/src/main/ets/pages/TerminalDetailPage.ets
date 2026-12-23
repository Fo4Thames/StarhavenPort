/**
 * 终端详情：大图/参数/价格/厂商（Wiki 数据已有字段），数据经 AppState.selectedTerminal 传入。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { Theme, formatUsd } from '../core/Theme';
import { TerminalItem } from '../models/Models';

@Component
struct InfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  build() {
    Row() {
      Text(this.label).fontSize(14).fontColor($r('app.color.text_secondary'))
      Blank()
      Text(this.value).fontSize(14).fontColor($r('app.color.text_primary'))
    }.width('100%').padding({ top: 10, bottom: 10 })
  }
}

@Entry
@Component
struct TerminalDetailPage {
  @State item: TerminalItem | undefined = undefined;

  aboutToAppear(): void { this.item = AppState.instance.selectedTerminal; }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
      }.width('100%')
      if (this.item === undefined) {
        Text('无数据').fontSize(16).fontColor($r('app.color.text_secondary'))
      } else {
        Scroll() {
          Column({ space: 12 }) {
            if (this.item.image.length > 0) {
              Image(this.item.image).width('100%').height(220)
                .objectFit(ImageFit.Cover).borderRadius(16)
            }
            Text(this.item.chineseName).fontSize(24).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
            if (this.item.chineseName !== this.item.name) {
              Text(this.item.name).fontSize(15).fontColor($r('app.color.text_secondary'))
                .alignSelf(ItemAlign.Start)
            }
            Row({ space: 6 }) {
              ForEach(this.item.roleTags, (tag: string) => {
                Text(tag).fontSize(12).fontColor(Theme.PRIMARY)
                  .backgroundColor($r('app.color.primary_soft'))
                  .padding({ left: 8, right: 8, top: 2, bottom: 2 }).borderRadius(6)
              }, (tag: string) => tag)
            }.alignSelf(ItemAlign.Start)
            Column() {
              InfoRow({ label: '厂商', value: this.item.manufacturer.length > 0 ? this.item.manufacturer : '—' })
              InfoRow({ label: '生产状态', value: this.item.productionStatus.length > 0 ? this.item.productionStatus : '—' })
              InfoRow({ label: '尺寸', value: this.item.size.length > 0 ? this.item.size : '—' })
              InfoRow({ label: '货舱', value: this.item.cargoCapacity > 0 ? this.item.cargoCapacity.toString() + ' SCU' : '—' })
              InfoRow({ label: 'aUEC 价', value: this.item.auecPrice > 0 ? this.item.auecPrice.toString() : '—' })
              InfoRow({ label: '美元价', value: this.item.usdPriceCents > 0 ? formatUsd(this.item.usdPriceCents) : '—' })
            }.width('100%').padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.card_background')).borderRadius(16)
            .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
            .border({ width: 1, color: $r('app.color.card_border') })
            if (this.item.description.length > 0) {
              Text(this.item.description).fontSize(14).lineHeight(22)
                .fontColor($r('app.color.text_primary')).width('100%')
            }
            if (this.item.pledgeUrl.length > 0) {
              Button('官网页面').width('100%').height(44).borderRadius(22)
                .onClick(() => {
                  const url: string = this.item !== undefined ? this.item.pledgeUrl : '';
                  AppState.instance.openExternal(
                    url.startsWith('http') ? url : 'https://robertsspaceindustries.com' + url);
                })
            }
          }.width('100%')
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
