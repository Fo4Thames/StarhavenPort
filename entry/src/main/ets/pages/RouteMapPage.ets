/**
 * 路线图（沙盘极简版）：四大出生点城市路线 + 星系航线。
 * 只用项目已真机编译验证的最基础 ArkUI：Scroll/Column/Row/Stack/Text/Button/ForEach，
 * 节点用固定坐标 position 摆成沙盘，点节点看详情，设起点/终点后
 * BFS 最少换乘路线在沙盘高亮（绿=起点 红=终点 蓝=途经）并列出分步走法。
 * 坐标为示意布局非游戏比例；数据口径见 RouteMapData.ets。
 */
import { router } from '@kit.ArkUI';
import {
  ROUTE_DATA_VERSION, CITIES, INTER_NODES, INTER_LEGS,
  CityRoute, RouteNode, RouteLeg, PlannedRoute,
  cityById, nodeById, planRoute, INTER_MAP_URL, INTER_MAP_CREDIT
} from '../features/tools/RouteMapData';

@Entry
@Component
struct RouteMapPage {
  @State mode: string = 'city';
  @State cityId: string = (AppStorage.get<string>('defaultCity') as string) || 'lorville';
  @State selectedId: string = 'hab';
  @State fromId: string = 'hab';
  @State toId: string = 'teasa';
  @State zoom: number = 1;

  city(): CityRoute {
    return cityById(this.cityId);
  }

  nodes(): RouteNode[] {
    if (this.mode === 'city') {
      return this.city().nodes;
    }
    return INTER_NODES;
  }

  legs(): RouteLeg[] {
    if (this.mode === 'city') {
      return this.city().legs;
    }
    return INTER_LEGS;
  }

  plan(): PlannedRoute {
    return planRoute(this.nodes(), this.legs(), this.fromId, this.toId);
  }

  selected(): RouteNode {
    const n: RouteNode | undefined = nodeById(this.nodes(), this.selectedId);
    if (n !== undefined) {
      return n;
    }
    return this.nodes()[0];
  }

  nodeName(id: string): string {
    const n: RouteNode | undefined = nodeById(this.nodes(), id);
    if (n !== undefined) {
      return n.name;
    }
    return id;
  }

  aboutToAppear(): void { this.switchCity(this.cityId); }

  switchCity(id: string): void {
    this.cityId = id;
    this.mode = 'city';
    const c: CityRoute = cityById(id);
    this.selectedId = c.nodes[0].id;
    this.fromId = c.nodes[0].id;
    this.toId = c.nodes[0].id;
    for (const n of c.nodes) {
      if (n.kind === 'spaceport') {
        this.toId = n.id;
      }
    }
  }

  switchInter(): void {
    this.mode = 'inter';
    this.selectedId = 'lorville';
    this.fromId = 'lorville';
    this.toId = 'ruin';
  }

  nodeColor(n: RouteNode): string {
    if (n.id === this.fromId) {
      return '#2E9E4F';
    }
    if (n.id === this.toId) {
      return '#E5484D';
    }
    if (this.plan().nodeIds.indexOf(n.id) >= 0) {
      return '#2E7CD6';
    }
    if (n.id === this.selectedId) {
      return '#E8A33D';
    }
    return '#1D3A5F';
  }

  mapUrl(): string { return this.mode === 'city' ? this.city().mapUrl : INTER_MAP_URL; }
  mapCredit(): string { return this.mode === 'city' ? this.city().mapCredit : INTER_MAP_CREDIT; }
  // 规划路线点阵：每段插值 9 个点
  routeDots(): number[] {
    const dots: number[] = [];
    const legs: RouteLeg[] = this.plan().legs;
    for (const leg of legs) {
      const a: RouteNode | undefined = nodeById(this.nodes(), leg.from);
      const b: RouteNode | undefined = nodeById(this.nodes(), leg.to);
      if (a === undefined || b === undefined) { continue; }
      for (let i: number = 1; i < 10; i++) {
        dots.push((a.x + (b.x - a.x) * i / 10) * 1000 + (a.y + (b.y - a.y) * i / 10));
      }
    }
    return dots;
  }
  dotX(v: number): number { return Math.floor(v / 1000) / 1000 * 244 + 40; }
  dotY(v: number): number { return 12 + (v - Math.floor(v / 1000) * 1000) * 296 + 14; }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 12 }) {
          Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
            .onClick(() => { router.back(); })
          Blank()
          Text(ROUTE_DATA_VERSION).fontSize(11).fontColor($r('app.color.text_secondary'))
        }.width('100%')

        Text('路线图').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Text('高清底图沙盘 · 点节点看详情 · 绿起点 红终点 黄点阵为规划路线').fontSize(12)
          .fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)

        Row({ space: 8 }) {
          Text('城市路线').fontSize(14).fontColor('#FFFFFF')
            .padding({ left: 14, right: 14, top: 8, bottom: 8 }).borderRadius(18)
            .backgroundColor(this.mode === 'city' ? '#2E7CD6' : '#8A8F98')
            .onClick(() => { this.switchCity(this.cityId); })
          Text('星系航线').fontSize(14).fontColor('#FFFFFF')
            .padding({ left: 14, right: 14, top: 8, bottom: 8 }).borderRadius(18)
            .backgroundColor(this.mode === 'inter' ? '#2E7CD6' : '#8A8F98')
            .onClick(() => { this.switchInter(); })
        }.width('100%')

        if (this.mode === 'city') {
          Row({ space: 8 }) {
            ForEach(CITIES, (c: CityRoute) => {
              Text(c.name).fontSize(14).fontColor('#FFFFFF')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 }).borderRadius(18)
                .backgroundColor(c.id === this.cityId ? '#2E7CD6' : '#8A8F98')
                .onClick(() => { this.switchCity(c.id); })
            }, (c: CityRoute) => c.id)
          }.width('100%')
          Column({ space: 2 }) {
            Text(this.city().name + ' ' + this.city().en + ' · ' + this.city().planet)
              .fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text(this.city().tagline).fontSize(13)
              .fontColor($r('app.color.text_secondary'))
            Text('注意：' + this.city().warning).fontSize(12).fontColor('#C77700')
            ForEach(this.city().tips, (t: string) => {
              Text('· ' + t).fontSize(12).fontColor($r('app.color.text_secondary'))
            }, (t: string) => t)
          }.alignItems(HorizontalAlign.Start).width('100%')
        } else {
          Column({ space: 2 }) {
            Text('Stanton ↔ Pyro ↔ Nyx').fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text('三星系跳跃点成三角；Pyro 无法律、Nyx 为边境，长途先查量子燃料并在轨道站补给。')
              .fontSize(13).fontColor($r('app.color.text_secondary'))
          }.alignItems(HorizontalAlign.Start).width('100%')
        }

        Row({ space: 8 }) {
          Text('底图缩放').fontSize(13).fontColor($r('app.color.text_secondary'))
          Text('－').fontSize(16).fontColor('#FFFFFF').padding({ left: 14, right: 14, top: 4, bottom: 4 })
            .borderRadius(14).backgroundColor('#2E7CD6')
            .onClick(() => { if (this.zoom > 1) { this.zoom = this.zoom - 0.5; } })
          Text('＋').fontSize(16).fontColor('#FFFFFF').padding({ left: 14, right: 14, top: 4, bottom: 4 })
            .borderRadius(14).backgroundColor('#2E7CD6')
            .onClick(() => { if (this.zoom < 2.5) { this.zoom = this.zoom + 0.5; } })
          Text('复位').fontSize(13).fontColor('#FFFFFF').padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(14).backgroundColor('#8A8F98')
            .onClick(() => { this.zoom = 1; })
        }.width('100%')
        // 沙盘：高清俯瞰/官方地图底图 + 路线点阵 + 节点叠加
        Stack({ alignContent: Alignment.TopStart }) {
          Stack({ alignContent: Alignment.TopStart }) {
            // 五张底图本地打包并全部预渲染，切换只改透明度，即时无等待
            Image($r('app.media.map_lorville')).width('100%').height(372)
              .objectFit(ImageFit.Cover).borderRadius(20)
              .opacity(this.mapUrl() === 'local:map_lorville' ? 1 : 0)
            Image($r('app.media.map_orison')).width('100%').height(372)
              .objectFit(ImageFit.Cover).borderRadius(20)
              .opacity(this.mapUrl() === 'local:map_orison' ? 1 : 0)
            Image($r('app.media.map_newbabbage')).width('100%').height(372)
              .objectFit(ImageFit.Cover).borderRadius(20)
              .opacity(this.mapUrl() === 'local:map_newbabbage' ? 1 : 0)
            Image($r('app.media.map_area18')).width('100%').height(372)
              .objectFit(ImageFit.Cover).borderRadius(20)
              .opacity(this.mapUrl() === 'local:map_area18' ? 1 : 0)
            Image($r('app.media.map_inter')).width('100%').height(372)
              .objectFit(ImageFit.Cover).borderRadius(20)
              .opacity(this.mapUrl() === 'local:map_inter' ? 1 : 0)
            Column() {}.width('100%').height(372).borderRadius(20)
              .backgroundColor('#660B1626')
            ForEach(this.routeDots(), (v: number) => {
              Column() {}.width(7).height(7).borderRadius(4)
                .backgroundColor('#FFD166')
                .position({ x: this.dotX(v), y: this.dotY(v) })
            }, (v: number) => 'dot' + v)
          ForEach(this.nodes(), (n: RouteNode) => {
            Column({ space: 2 }) {
              Text(n.icon).fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
                .width(32).height(32).textAlign(TextAlign.Center)
                .borderRadius(16).backgroundColor(this.nodeColor(n))
              Text(n.name).fontSize(11).fontColor('#FFFFFF')
                .maxLines(1).textAlign(TextAlign.Center)
                .padding({ left: 6, right: 6, top: 1, bottom: 1 }).borderRadius(8)
                .backgroundColor('#14263F')
            }.width(84).alignItems(HorizontalAlign.Center)
            .position({ x: n.x * 244, y: 12 + n.y * 296 })
            .onClick(() => { this.selectedId = n.id; })
          }, (n: RouteNode) => this.mode + this.cityId + n.id)
          }.width('100%').height(372).scale({ x: this.zoom, y: this.zoom })
        }.width('100%').height(372).borderRadius(20).clip(true)
        .backgroundColor('#0B1626')
        Text(this.mapCredit() + '。底图本地打包预加载，切换即时，节点为示意叠加。')
          .fontSize(10).fontColor($r('app.color.text_secondary')).width('100%')

        // 节点详情
        Column({ space: 6 }) {
          Text(this.selected().name + ' · ' + this.selected().en)
            .fontSize(16).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.selected().desc).fontSize(12)
            .fontColor($r('app.color.text_secondary'))
          Text(this.selected().detail).fontSize(13)
            .fontColor($r('app.color.text_primary'))
          Row({ space: 8 }) {
            Button('设为起点').layoutWeight(1).height(38).borderRadius(19)
              .backgroundColor('#2E9E4F')
              .onClick(() => { this.fromId = this.selectedId; })
            Button('设为终点').layoutWeight(1).height(38).borderRadius(19)
              .backgroundColor('#E5484D')
              .onClick(() => { this.toId = this.selectedId; })
          }.width('100%')
        }.alignItems(HorizontalAlign.Start)
        .width('100%').padding(14).borderRadius(16)
        .backgroundColor($r('app.color.card_background'))

        // 规划路线分步
        Column({ space: 8 }) {
          Text('🧭 导航：' + this.nodeName(this.fromId) + ' → ' + this.nodeName(this.toId) + ' · 共 ' + this.plan().legs.length + ' 步')
            .fontSize(16).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          if (this.plan().legs.length === 0) {
            Text('起点和终点相同，或暂无路线——点沙盘节点重新设起点/终点。')
              .fontSize(13).fontColor($r('app.color.text_secondary'))
          } else {
            ForEach(this.plan().legs, (leg: RouteLeg) => {
              Column({ space: 1 }) {
                Text('▶ ' + leg.mode + '：' + this.nodeName(leg.from) + ' → ' + this.nodeName(leg.to))
                  .fontSize(14).fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.text_primary'))
                Text(leg.note).fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
              }.alignItems(HorizontalAlign.Start).width('100%')
            }, (leg: RouteLeg) => leg.from + '>' + leg.to + '>' + leg.mode)
            Text('最少换乘走法；沙盘为示意布局，实际方位以游戏内标识为准。')
              .fontSize(12).fontColor($r('app.color.text_secondary'))
          }
        }.alignItems(HorizontalAlign.Start)
        .width('100%').padding(14).borderRadius(16)
        .backgroundColor($r('app.color.card_background'))

        Text('数据来源：RSI 官方城市路线指南 / SC Wiki（' + ROUTE_DATA_VERSION +
          '）。店铺库存与设施随版本变动，以游戏内为准。')
          .fontSize(11).fontColor($r('app.color.text_secondary')).width('100%')
        Column() {}.width('100%').height(28)
      }.width('100%').padding({ left: 16, right: 16, top: 52, bottom: 16 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
    .backgroundColor($r('app.color.page_background'))
  }
}
