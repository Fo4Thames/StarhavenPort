/**
 * 设置（二级页）：软件设置集中页，只放各功能卡入口，
 * 具体选项在各自三级页里选，避免设置项全堆在一页。
 * 首张卡：深色模式，右侧显示当前模式，点进 DarkModePage 选择。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { APPEARANCE_SYSTEM, appearanceLabel } from '../core/Appearance';
import { refreshButtonSubtitle } from '../core/UiPrefs';

@Entry
@Component
struct SettingsPage {
  @State mode: string = APPEARANCE_SYSTEM;
  @StorageLink('showRefreshButton') showRefreshButton: boolean = true;
  @StorageLink('showSplash') showSplash: boolean = true;
  @StorageLink('defaultCity') defaultCity: string = 'lorville';
  @State cacheMsg: string = '';

  aboutToAppear(): void {
    this.mode = AppState.instance.appearance.mode;
  }

  // 从三级页返回时刷新卡上显示的当前模式
  onPageShow(): void {
    this.mode = AppState.instance.appearance.mode;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
      }.width('100%')
      Text('设置').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)

      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('深色模式').fontSize(16)
            .fontColor($r('app.color.text_primary'))
          Text('跟随系统、白天或黑夜').fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text(appearanceLabel(this.mode)).fontSize(14)
          .fontColor($r('app.color.text_secondary'))
        Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .margin({ top: 8 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .linearGradient({
          angle: 180,
          colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]]
        })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
        .onClick(() => { router.pushUrl({ url: 'pages/DarkModePage' }); })

      // 显示刷新按钮（对齐安卓版设置项）：蓝图标 + 标题/副标题 + 开关，
      // 副标题随状态变；关=隐藏机库和商店页面的刷新按钮，即时生效并持久化
      Row({ space: 12 }) {
        Stack() {
          Path({ commands: 'M17.65 6.35A8 8 0 1 0 19.73 14h-2.08a6 6 0 1 1-1.41-6.24L13 11h7V4z' })
            .width(24).height(24).fill('#FFFFFF')
        }.width(42).height(42).borderRadius(12)
          .backgroundColor('#2E7CF6')
          .alignContent(Alignment.Center)
        Column({ space: 2 }) {
          Text('显示刷新按钮').fontSize(16)
            .fontColor($r('app.color.text_primary'))
          Text(refreshButtonSubtitle(this.showRefreshButton)).fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.showRefreshButton })
          .selectedColor($r('app.color.primary'))
          .onChange((isOn: boolean) => {
            AppState.instance.setShowRefreshButton(isOn);
          })
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .linearGradient({
          angle: 180,
          colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]]
        })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })

        Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('开屏动画').fontSize(16).fontColor($r('app.color.text_primary'))
          Text(this.showSplash ? '启动时播放开屏动画，点一下可跳过' : '启动直接进入，不播放动画').fontSize(12).fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.showSplash })
          .selectedColor($r('app.color.primary'))
          .onChange((isOn: boolean) => { AppState.instance.setShowSplash(isOn); })
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .border({ width: 1, color: $r('app.color.card_border') })
      Column({ space: 8 }) {
        Text('默认出生城').fontSize(16).fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Text('路线图打开时默认显示的城市').fontSize(12).fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
        Row({ space: 8 }) {
          ForEach([['lorville', '洛维尔'], ['orison', '奥里森'], ['newbabbage', '新巴贝奇'], ['area18', '区域18']], (c: string[]) => {
            Text(c[1]).fontSize(13).padding({ left: 12, right: 12, top: 7, bottom: 7 }).borderRadius(16)
              .backgroundColor(this.defaultCity === c[0] ? '#2E7CF6' : '#8A8F98')
              .fontColor('#FFFFFF')
              .onClick(() => { AppState.instance.setDefaultCity(c[0]); })
          }, (c: string[]) => c[0])
        }
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .border({ width: 1, color: $r('app.color.card_border') })


      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('关于与鸣谢').fontSize(16).fontColor($r('app.color.text_primary'))
          Text('版本、原作者鸣谢与开源许可').fontSize(12).fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .border({ width: 1, color: $r('app.color.card_border') })
        .onClick(() => { router.pushUrl({ url: 'pages/AboutPage' }); })



      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('清理缓存').fontSize(16).fontColor($r('app.color.text_primary'))
          Text(this.cacheMsg.length > 0 ? this.cacheMsg : '清除本地缓存数据，不影响账号登录').fontSize(12).fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text('清理').fontSize(14).fontColor($r('app.color.primary'))
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .border({ width: 1, color: $r('app.color.card_border') })
        .onClick(() => { AppState.instance.clearAllCache(); this.cacheMsg = '已清理，下次打开各页会重新加载'; })

      Blank()
    }.width('100%').height('100%')
      .padding({ left: 16, right: 16, top: 52, bottom: 16 })
      .backgroundColor($r('app.color.page_background'))
  }
}
