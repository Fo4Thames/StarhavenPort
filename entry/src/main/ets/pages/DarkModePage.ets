/**
 * 深色模式（三级页）：跟随系统 / 白天 / 黑夜三选一。
 * 切换即时生效（ApplicationContext.setColorMode）并持久化，重启保持。
 * 跟随系统时显示系统当前实际模式（isDark 由 EntryAbility 配置回调维护）。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import {
  APPEARANCE_SYSTEM, APPEARANCE_LIGHT, APPEARANCE_DARK, appearanceLabel
} from '../core/Appearance';

@Component
struct AppearanceRow {
  @Prop mode: string = '';
  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop selected: boolean = false;
  onPick: (mode: string) => void = () => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(this.title).fontSize(16)
          .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Normal)
          .fontColor($r('app.color.text_primary'))
        Text(this.desc).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.selected) {
        Text('✓').fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.primary'))
      }
    }.width('100%').padding({ top: 14, bottom: 14 })
      .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
      .onClick(() => { this.onPick(this.mode); })
  }
}

@Entry
@Component
struct DarkModePage {
  @State mode: string = APPEARANCE_SYSTEM;
  @StorageProp('isDark') isDark: boolean = false;

  aboutToAppear(): void {
    this.mode = AppState.instance.appearance.mode;
  }

  private pick(mode: string): void {
    this.mode = mode;
    AppState.instance.setAppearance(mode);
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
      }.width('100%')
      Text('深色模式').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)

      Column() {
        AppearanceRow({
          mode: APPEARANCE_SYSTEM, title: '跟随系统',
          desc: '随系统深浅色自动切换（当前系统：' + (this.isDark ? '黑夜' : '白天') + '）',
          selected: this.mode === APPEARANCE_SYSTEM,
          onPick: (m: string) => { this.pick(m); }
        })
        AppearanceRow({
          mode: APPEARANCE_LIGHT, title: '白天',
          desc: '始终使用浅色外观',
          selected: this.mode === APPEARANCE_LIGHT,
          onPick: (m: string) => { this.pick(m); }
        })
        AppearanceRow({
          mode: APPEARANCE_DARK, title: '黑夜',
          desc: '始终使用深色外观',
          selected: this.mode === APPEARANCE_DARK,
          onPick: (m: string) => { this.pick(m); }
        })
      }.width('100%').padding({ left: 16, right: 16 }).margin({ top: 8 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .linearGradient({
          angle: 180,
          colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]]
        })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })

      Text('当前模式：' + appearanceLabel(this.mode) + '，切换即时生效并保存，重启应用保持。')
        .fontSize(12).fontColor($r('app.color.text_secondary'))
        .alignSelf(ItemAlign.Start)
      Blank()
    }.width('100%').height('100%')
      .padding({ left: 16, right: 16, top: 52, bottom: 16 })
      .backgroundColor($r('app.color.page_background'))
  }
}
