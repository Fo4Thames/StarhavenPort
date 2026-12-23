/**
 * 终端（图鉴）：分类页签 载具/舰载/单兵/配件/护盾/冷却器（对齐最新版截图），
 * 排序/筛选/版本 UI 骨架，卡片：图/中文名/厂商/定位标签/aUEC 价/美元价。
 * 数据走 Wiki 免登录线；非载具分类与 aUEC 价为 TODO 占位。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../../core/AppState';
import { Theme, formatUsd } from '../../core/Theme';
import { TerminalItem, TerminalCategory } from '../../models/Models';
import { cacheAgeLabel } from '../../core/cache/LocalCache';

const CATEGORIES: string[] = ['载具', '舰载', '单兵', '配件', '护盾', '冷却器'];
const CATEGORY_KEYS: TerminalCategory[] = [
  TerminalCategory.VEHICLE, TerminalCategory.SHIP_COMPONENT, TerminalCategory.PERSONAL,
  TerminalCategory.ATTACHMENT, TerminalCategory.SHIELD, TerminalCategory.COOLER
];

@Component
export struct TerminalTab {
  @State categoryIndex: number = 0;
  @State items: TerminalItem[] = [];
  @State status: string = '尚未加载';
  @State busy: boolean = false;
  @State keyword: string = '';
  @State sortLabel: string = '默认';
  private loadedCategory: number = -1;

  aboutToAppear(): void {
    // 进页自动加载；载具走缓存新鲜判定，非载具占位分类只拉一次
    if (!this.busy && (this.categoryIndex === 0 ||
      this.loadedCategory !== this.categoryIndex)) {
      this.load();
    }
  }

  private async load(force: boolean = false): Promise<void> {
    if (this.busy) { return; }
    const cached: TerminalItem[] = this.categoryIndex === 0 ?
      AppState.instance.terminal.cachedItems() : [];
    const hasCache: boolean = cached.length > 0;
    if (hasCache) {
      this.items = cached;
      this.loadedCategory = this.categoryIndex;
      const age: string = cacheAgeLabel(
        AppState.instance.terminal.cacheSavedAt, Date.now());
      // 新鲜缓存（6 小时内）直接用，不发网络；手动刷新走 force
      if (!force && AppState.instance.terminal.isFresh()) {
        this.status = '共 ' + cached.length.toString() + ' 项（缓存' +
          (age.length > 0 ? ' · ' + age : '') + '）';
        return;
      }
      this.status = '共 ' + cached.length.toString() + ' 项（缓存，后台更新中…）';
    }
    this.busy = true;
    if (!hasCache) { this.status = '加载中…'; }
    try {
      const list: TerminalItem[] = await AppState.instance.terminal.fetchCategory(
        CATEGORY_KEYS[this.categoryIndex],
        (loaded: number, total: number) => {
          if (!hasCache) {
            this.status = '加载中 ' + loaded.toString() + '/' + total.toString() + '…';
          }
        });
      this.items = list;
      this.loadedCategory = this.categoryIndex;
      this.status = list.length > 0 ?
        ('共 ' + list.length.toString() + ' 项' + AppState.instance.terminal.lastFetchNote)
        : '该分类数据源待接入（首版占位）';
    } catch (e) {
      const be = e as Record<string, Object>;
      this.status = hasCache ?
        '共 ' + cached.length.toString() + ' 项（缓存，更新失败）' :
        '加载失败：' + (be['detail'] ?? be['message'] ?? '未知错误');
    } finally { this.busy = false; }
  }

  private visible(): TerminalItem[] {
    let list: TerminalItem[] = this.items;
    if (this.keyword.length > 0) {
      const k: string = this.keyword.toLowerCase();
      list = list.filter((it: TerminalItem) =>
        it.name.toLowerCase().indexOf(k) >= 0 || it.chineseName.indexOf(this.keyword) >= 0);
    }
    if (this.sortLabel === '价格↑') {
      list = list.slice().sort((a: TerminalItem, b: TerminalItem) => a.usdPriceCents - b.usdPriceCents);
    } else if (this.sortLabel === '价格↓') {
      list = list.slice().sort((a: TerminalItem, b: TerminalItem) => b.usdPriceCents - a.usdPriceCents);
    }
    return list;
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('终端').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.status).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.width('100%')
      // 分类页签
      Scroll() {
        Row({ space: 18 }) {
          ForEach(CATEGORIES, (label: string, idx: number) => {
            Text(label)
              .fontSize(16)
              .fontColor(this.categoryIndex === idx ? $r('app.color.primary') : $r('app.color.text_primary'))
              .fontWeight(this.categoryIndex === idx ? FontWeight.Bold : FontWeight.Normal)
              .padding({ bottom: 6 })
              .border({ width: { bottom: this.categoryIndex === idx ? 3 : 0 }, color: Theme.PRIMARY })
              .onClick(() => { this.categoryIndex = idx; this.load(); })
          }, (label: string) => label)
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      // 排序 / 筛选 / 版本（骨架：排序可切换，筛选与版本 TODO）
      Row({ space: 10 }) {
        Button('排序：' + this.sortLabel).fontSize(13)
          .backgroundColor($r('app.color.card_background')).fontColor(Theme.PRIMARY)
          .borderRadius(18).height(36)
          .onClick(() => {
            this.sortLabel = this.sortLabel === '默认' ? '价格↑'
              : (this.sortLabel === '价格↑' ? '价格↓' : '默认');
          })
        Button('筛选').fontSize(13)
          .backgroundColor($r('app.color.card_background')).fontColor(Theme.PRIMARY)
          .borderRadius(18).height(36)
          .onClick(() => { this.status = '筛选面板待接入（TODO）'; })
        Button('版本：最新').fontSize(13)
          .backgroundColor($r('app.color.card_background')).fontColor(Theme.PRIMARY)
          .borderRadius(18).height(36)
          .onClick(() => { this.status = '版本切换待接入（TODO）'; })
        Button(this.busy ? '加载中…' : '刷新').fontSize(13).enabled(!this.busy)
          .onClick(() => { this.load(true); })
      }.width('100%')
      Search({ placeholder: '搜索载具' })
        .width('100%').height(42).borderRadius(21)
        .backgroundColor($r('app.color.card_background'))
        .onChange((value: string) => { this.keyword = value; })
      List({ space: 10 }) {
        ForEach(this.visible(), (item: TerminalItem) => {
          ListItem() {
            Row({ space: 12 }) {
              if (item.image.length > 0) {
                Image(item.image).width(128).height(80)
                  .objectFit(ImageFit.Cover).borderRadius(12)
              } else {
                Column() { Text('暂无图').fontSize(12).fontColor(Theme.TEXT_SECONDARY) }
                  .width(128).height(80).justifyContent(FlexAlign.Center)
                  .backgroundColor($r('app.color.page_background')).borderRadius(12)
              }
              Column({ space: 4 }) {
                Text(item.chineseName).fontSize(16).fontWeight(FontWeight.Bold).maxLines(1)
                  .fontColor($r('app.color.text_primary'))
                Text(item.manufacturer).fontSize(13).fontColor($r('app.color.text_secondary'))
                Row({ space: 6 }) {
                  ForEach(item.roleTags, (tag: string) => {
                    Text(tag).fontSize(11).fontColor(Theme.PRIMARY)
                      .backgroundColor($r('app.color.primary_soft'))
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 }).borderRadius(6)
                  }, (tag: string) => tag)
                }
                Row() {
                  Text(item.auecPrice > 0 ? (item.auecPrice.toString() + ' aUEC') : '— aUEC')
                    .fontSize(14).fontColor(Theme.PRICE_GREEN)
                  Blank()
                  Text(item.usdPriceCents > 0 ? formatUsd(item.usdPriceCents) : '—')
                    .fontSize(16).fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
                }.width('100%')
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }.padding(12).width('100%')
              .backgroundColor($r('app.color.card_background')).borderRadius(16)
                .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
              .border({ width: 1, color: $r('app.color.card_border') })
              .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
              .onClick(() => {
                AppState.instance.selectedTerminal = item;
                router.pushUrl({ url: 'pages/TerminalDetailPage' });
              })
          }
        }, (item: TerminalItem) => item.id.toString())
          ListItem() {
            Column() {}.width('100%').height(112)
          }
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor('#00000000')
  }
}
