/**
 * CCU 升级规划：选起始船/目标船 → 差价与分段链路。
 * 数据：终端 Wiki 标价 + 商店舰船标价合并（缓存优先，无缓存可拉取）。
 * 标价估算，不含战争债券优惠/税费，页面明示。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { Theme, formatUsd } from '../core/Theme';
import { TerminalCategory, TerminalItem, ShopItem } from '../models/Models';
import { CcuShip, CcuStep, CcuPlan, buildCcuShips, planCcu } from '../features/hangar/CcuPlanner';
import { errorDetail } from '../core/errors/LoginError';

@Entry
@Component
struct CcuPlannerPage {
  @State ships: CcuShip[] = [];
  @State status: string = '加载价表中…';
  @State busy: boolean = false;
  @State picking: string = 'from'; // from | to
  @State keyword: string = '';
  @State fromName: string = '';
  @State toName: string = '';
  @State plan: CcuPlan | undefined = undefined;
  @State message: string = '';

  aboutToAppear(): void { this.handleAppear(); }

  private async handleAppear(): Promise<void> {
    await AppState.instance.whenReady();
    this.rebuild();
    if (this.ships.length === 0) {
      this.status = '暂无价表数据，点下方拉取终端/商店数据';
    }
  }

  private rebuild(): void {
    const terminal: TerminalItem[] = AppState.instance.terminal.cachedItems();
    const shopShips: ShopItem[] = AppState.instance.shop.cached(0);
    this.ships = buildCcuShips(terminal, shopShips);
    if (this.ships.length > 0) {
      this.status = '价表共 ' + this.ships.length.toString() + ' 艘（终端+商店标价）';
    }
    this.recalc();
  }

  private async fetchData(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.status = '拉取终端与商店数据中…';
    try {
      await AppState.instance.terminal.fetchCategory(TerminalCategory.VEHICLE);
    } catch (e) {
      this.message = '终端拉取失败：' + errorDetail(e as Object);
    }
    try {
      if (AppState.instance.isLoggedIn) {
        await AppState.instance.shop.fetchCategory(0);
      }
    } catch (e) {
      this.message = '商店拉取失败：' + errorDetail(e as Object) + '（终端价表仍可用）';
    }
    this.busy = false;
    this.rebuild();
  }

  private recalc(): void {
    this.plan = undefined;
    if (this.fromName.length === 0 || this.toName.length === 0) { return; }
    try {
      this.plan = planCcu(this.ships, this.fromName, this.toName);
      this.message = '';
    } catch (e) {
      this.message = errorDetail(e as Object);
    }
  }

  private shownShips(): CcuShip[] {
    const kw: string = this.keyword.trim().toLowerCase();
    const out: CcuShip[] = [];
    for (const ship of this.ships) {
      if (kw.length === 0 || ship.name.toLowerCase().indexOf(kw) >= 0 ||
        ship.chineseName.indexOf(this.keyword.trim()) >= 0) {
        out.push(ship);
      }
      if (out.length >= 60) { break; }
    }
    return out;
  }

  private shipLabel(name: string): string {
    for (const ship of this.ships) {
      if (ship.name === name) {
        return ship.chineseName + ' · ' + formatUsd(ship.priceCents);
      }
    }
    return '未选择';
  }

  @Builder
  StepRows(steps: CcuStep[]) {
    ForEach(steps, (step: CcuStep) => {
      Row({ space: 8 }) {
        Text(step.fromName + ' → ' + step.toName).fontSize(14)
          .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2)
        Text('+' + formatUsd(step.diffCents)).fontSize(15)
          .fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
      }.width('100%').padding({ top: 6, bottom: 6 })
    }, (step: CcuStep) => step.fromName + '>' + step.toName)
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
        Text(this.status).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.width('100%')
      Text('CCU 升级规划').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      Text('选起始船和目标船，算标价差价与分段链路。不含战争债券优惠与税费。')
        .fontSize(14).fontColor($r('app.color.text_secondary')).width('100%')

      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text('起始船').fontSize(12).fontColor($r('app.color.text_secondary'))
          Text(this.fromName.length > 0 ? this.shipLabel(this.fromName) : '点选起始船')
            .fontSize(15).fontWeight(FontWeight.Bold).maxLines(2)
            .fontColor(this.picking === 'from' ? Theme.PRIMARY : $r('app.color.text_primary'))
        }.layoutWeight(1).padding(12).borderRadius(14)
        .backgroundColor($r('app.color.card_background'))
        .border({ width: this.picking === 'from' ? 2 : 1,
          color: this.picking === 'from' ? Theme.PRIMARY : $r('app.color.card_border') })
        .onClick(() => { this.picking = 'from'; })
        Text('→').fontSize(20).fontColor($r('app.color.text_secondary'))
        Column({ space: 4 }) {
          Text('目标船').fontSize(12).fontColor($r('app.color.text_secondary'))
          Text(this.toName.length > 0 ? this.shipLabel(this.toName) : '点选目标船')
            .fontSize(15).fontWeight(FontWeight.Bold).maxLines(2)
            .fontColor(this.picking === 'to' ? Theme.PRIMARY : $r('app.color.text_primary'))
        }.layoutWeight(1).padding(12).borderRadius(14)
        .backgroundColor($r('app.color.card_background'))
        .border({ width: this.picking === 'to' ? 2 : 1,
          color: this.picking === 'to' ? Theme.PRIMARY : $r('app.color.card_border') })
        .onClick(() => { this.picking = 'to'; })
      }.width('100%')

      if (this.plan !== undefined) {
        Column({ space: 6 }) {
          Row() {
            Text('总差价').fontSize(15).fontColor($r('app.color.text_primary'))
            Blank()
            Text(formatUsd(this.plan.totalDiffCents)).fontSize(24)
              .fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
          }.width('100%')
          Text('直升一步').fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
          this.StepRows(this.plan.direct)
          if (this.plan.chain.length > 1) {
            Text('分段链路（中间船为价格点最近价船）').fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
            this.StepRows(this.plan.chain)
          }
          Text(this.plan.note).fontSize(12)
            .fontColor($r('app.color.text_secondary')).width('100%')
        }.width('100%').padding(14).borderRadius(16)
        .backgroundColor($r('app.color.card_background'))
        .border({ width: 1, color: $r('app.color.card_border') })
      }
      if (this.message.length > 0) {
        Text(this.message).fontSize(13).fontColor('#C0392B').width('100%')
      }
      if (this.ships.length === 0) {
        Button(this.busy ? '拉取中…' : '拉取终端/商店数据').enabled(!this.busy)
          .width('100%').height(44).borderRadius(22)
          .onClick(() => { this.fetchData(); })
      } else {
        TextInput({ placeholder: '搜索' + (this.picking === 'from' ? '起始船' : '目标船'),
          text: this.keyword })
          .type(InputType.Normal).height(44).borderRadius(12)
          .backgroundColor($r('app.color.card_background'))
          .onChange((v: string) => { this.keyword = v; })
        List({ space: 8 }) {
          ForEach(this.shownShips(), (ship: CcuShip) => {
            ListItem() {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(ship.chineseName).fontSize(15).fontWeight(FontWeight.Bold)
                    .maxLines(1).fontColor($r('app.color.text_primary'))
                  Text(ship.name + ' · ' + ship.source).fontSize(12).maxLines(1)
                    .fontColor($r('app.color.text_secondary'))
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(formatUsd(ship.priceCents)).fontSize(15)
                  .fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
              }.width('100%').padding(12).borderRadius(14)
              .backgroundColor($r('app.color.card_background'))
              .border({ width: 1, color: $r('app.color.card_border') })
              .onClick(() => {
                if (this.picking === 'from') {
                  this.fromName = ship.name;
                  this.picking = 'to';
                } else {
                  this.toName = ship.name;
                }
                this.keyword = '';
                this.recalc();
              })
            }
          }, (ship: CcuShip) => ship.name)
          ListItem() {
            Column() {}.width('100%').height(40)
          }
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 16 })
    .backgroundColor($r('app.color.page_background'))
  }
}
