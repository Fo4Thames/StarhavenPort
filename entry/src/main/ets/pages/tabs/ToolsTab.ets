/**
 * 工具：八格 + 网页入口。玩家搜索/邀请查询跳应用内页（PlayerSearchPage/
 * ReferralQueryPage/GiftRedeemPage/AccountTransferPage）；其余跳终端/浏览器打开 RSI 页。
 * TODO(真机): 网页入口 URL 逐个核对（邀请计划/我的舰队为推测路径）。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../../core/AppState';

interface ToolEntry { label: string; url: string; page?: string; }
const GRID_TOOLS: ToolEntry[] = [
  { label: '游戏连接', url: 'https://robertsspaceindustries.com/download' },
  { label: '众筹查询', url: 'https://robertsspaceindustries.com/funding-goals' },
  { label: '邀请查询', url: '', page: 'pages/ReferralQueryPage' },
  { label: '礼物兑换', url: '', page: 'pages/GiftRedeemPage' },
  { label: '舰船一览', url: 'tab:0' },
  { label: '转移账号', url: '', page: 'pages/AccountTransferPage' }
];
const LIST_TOOLS: ToolEntry[] = [
  { label: 'CCU 升级规划', url: '', page: 'pages/CcuPlannerPage' },
  { label: '网页机库', url: 'https://robertsspaceindustries.com/account/pledges' },
  { label: '网页回购', url: 'https://robertsspaceindustries.com/account/buy-back-pledges' },
  { label: '我的舰队', url: 'https://robertsspaceindustries.com/account/pledges' },
  { label: '邀请计划', url: 'https://robertsspaceindustries.com/account/referral-program' },
  { label: '光谱论坛', url: 'https://robertsspaceindustries.com/spectrum/community/SC' },
  { label: '服务中心', url: 'https://support.robertsspaceindustries.com/' },
  { label: '开发进度路线图', url: 'https://robertsspaceindustries.com/roadmap/progress-tracker' },
  { label: '服务状态', url: 'https://status.robertsspaceindustries.com/' }
];

@Component
export struct ToolsTab {
  @State status: string = '';

  private async open(entry: ToolEntry): Promise<void> {
    if (entry.page !== undefined && entry.page.length > 0) {
      router.pushUrl({ url: entry.page });
      return;
    }
    if (entry.url.length === 0) {
      this.status = entry.label + ' 二期接入（需账号接口）';
      return;
    }
    if (entry.url.startsWith('tab:')) {
      AppStorage.setOrCreate('requestedTab', parseInt(entry.url.substring(4)));
      return;
    }
    const ok: boolean = await AppState.instance.openExternal(entry.url);
    this.status = ok ? ('已打开 ' + entry.label) : (entry.label + ' 打开失败');
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('实用工具').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Row({ space: 12 }) {
          Text('⌖').fontSize(26).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .width(48).height(48).textAlign(TextAlign.Center)
            .backgroundColor('#33FFFFFF').borderRadius(24)
          Column({ space: 3 }) {
            Text('城市路线图').fontSize(19).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            Text('四大出生点 · 沙盘路线规划').fontSize(13).fontColor('#D6E9FF')
          }.alignItems(HorizontalAlign.Start)
          Blank()
          Text('›').fontSize(26).fontColor('#FFFFFF')
        }.width('100%').height(80).padding({ left: 16, right: 16 })
        .backgroundColor('#1668C4').borderRadius(18)
        .linearGradient({ angle: 135, colors: [['#2E7CF6', 0], ['#0B3D91', 1]] })
        .border({ width: 1, color: '#66FFFFFF' })
        .shadow({ radius: 14, color: '#331668C4', offsetX: 0, offsetY: 4 })
        .onClick(() => { router.pushUrl({ url: 'pages/RouteMapPage' }); })
        if (this.status.length > 0) {
          Text(this.status).fontSize(13).fontColor($r('app.color.primary')).alignSelf(ItemAlign.Start)
        }
        Row({ space: 12 }) {
          Text('👥').fontSize(24).width(48).height(48).textAlign(TextAlign.Center)
            .backgroundColor('#33FFFFFF').borderRadius(24)
          Column({ space: 3 }) {
            Text('好友社交').fontSize(19).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            Text('好友 · 私信 · 搜索添加玩家').fontSize(13).fontColor('#FFE3D6')
          }.alignItems(HorizontalAlign.Start)
          Blank()
          Text('›').fontSize(26).fontColor('#FFFFFF')
        }.width('100%').height(80).padding({ left: 16, right: 16 })
        .backgroundColor('#C4501B').borderRadius(18)
        .linearGradient({ angle: 135, colors: [['#E8734A', 0], ['#8F2D0E', 1]] })
        .border({ width: 1, color: '#66FFFFFF' })
        .shadow({ radius: 14, color: '#33C4501B', offsetX: 0, offsetY: 4 })
        .onClick(() => { router.pushUrl({ url: 'pages/FriendsPage' }); })
        Row({ space: 12 }) {
          Text('🚀').fontSize(24).width(48).height(48).textAlign(TextAlign.Center)
            .backgroundColor('#33FFFFFF').borderRadius(24)
          Column({ space: 3 }) {
            Text('萌新首飞任务链').fontSize(19).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            Text('从出生到第一笔钱 · 一步步打勾').fontSize(13).fontColor('#D9F2E3')
          }.alignItems(HorizontalAlign.Start)
          Blank()
          Text('›').fontSize(26).fontColor('#FFFFFF')
        }.width('100%').height(80).padding({ left: 16, right: 16 })
        .backgroundColor('#1E7A46').borderRadius(18)
        .linearGradient({ angle: 135, colors: [['#2EAD66', 0], ['#0E4D2A', 1]] })
        .border({ width: 1, color: '#66FFFFFF' })
        .shadow({ radius: 14, color: '#331E7A46', offsetX: 0, offsetY: 4 })
        .onClick(() => { router.pushUrl({ url: 'pages/FirstFlightPage' }); })
        ForEach([0, 2, 4], (start: number) => {
          Row({ space: 12 }) {
            Column({ space: 4 }) {
              Text(GRID_TOOLS[start].label).fontSize(15).fontColor($r('app.color.text_primary'))
            }.layoutWeight(1).height(72).justifyContent(FlexAlign.Center)
            .backgroundColor($r('app.color.card_background')).borderRadius(16)
            .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
            .border({ width: 1, color: $r('app.color.card_border') })
            .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
            .onClick(() => { this.open(GRID_TOOLS[start]); })
            Column({ space: 4 }) {
              Text(GRID_TOOLS[start + 1].label).fontSize(15).fontColor($r('app.color.text_primary'))
            }.layoutWeight(1).height(72).justifyContent(FlexAlign.Center)
            .backgroundColor($r('app.color.card_background')).borderRadius(16)
            .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
            .border({ width: 1, color: $r('app.color.card_border') })
            .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
            .onClick(() => { this.open(GRID_TOOLS[start + 1]); })
          }.width('100%')
        }, (start: number) => start.toString())
        Column({ space: 4 }) {
          Text('角色重置').fontSize(15).fontColor($r('app.color.text_primary'))
        }.width('100%').height(72).justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.card_background')).borderRadius(16)
        .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 10, color: '#12000000', offsetX: 0, offsetY: 2 })
        .onClick(() => { router.pushUrl({ url: 'pages/CharacterResetPage' }); })
        ForEach(LIST_TOOLS, (entry: ToolEntry) => {
          Row() {
            Text(entry.label).fontSize(16).fontColor($r('app.color.text_primary'))
            Blank()
            Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
          }.width('100%').padding({ top: 14, bottom: 14 })
          .onClick(() => { this.open(entry); })
        }, (entry: ToolEntry) => entry.label)
        Column() {}.width('100%').height(112)
      }.width('100%')
      .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    }.width('100%').height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor('#00000000')
  }
}
