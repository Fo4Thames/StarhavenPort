import { AppState } from '../core/AppState';

@Entry
@Component
struct AboutPage {
  @State itemNamesSize: number = 0;

  aboutToAppear(): void {
    this.itemNamesSize = AppState.instance.itemNames.size;
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('星泊港')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .margin({ top: 40 })
        Text('版本 0.1.0')
          .fontSize(13)
          .fontColor('#888888')

        Text('纯血鸿蒙 Star Citizen 伴侣应用：登录、机库、舰船图鉴、汉化。' +
          '纯客户端直连 RSI，无自有服务器；凭据只存本机安全存储。')
          .fontSize(14)

        Text('出处与许可')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .margin({ top: 16 })
        Text('本项目协议层参考开源项目「星河避难所 RefugeNext」，' +
          '原作者 summerkirakira。经原作者确认，按 GNU AGPLv3 使用其源码逻辑与汉化文件；' +
          '本应用以不同名称「星泊港」发布，避免与原版混淆。')
          .fontSize(14)
        Text('鸿蒙版开发者：Fo4Thames')
          .fontSize(14)
        Text('本应用源码按 AGPLv3 开源，完整许可见工程 LICENSE，署名见 NOTICE。')
          .fontSize(14)

        Text('数据来源')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .margin({ top: 16 })
        Text('账号与机库数据来自 RSI 官网接口（登录后直连）；' +
          '舰船图鉴来自 Star Citizen Wiki 公共 API；' +
          '物品汉化表 item_names.json 随包打包' +
          (this.itemNamesSize > 0 ? '（已加载 ' + this.itemNamesSize.toString() + ' 条）' : '') + '。')
          .fontSize(14)
        Text('Star Citizen® 为 Cloud Imperium Rights LLC 商标，本应用为非官方粉丝作品。')
          .fontSize(12)
          .fontColor('#999999')
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 52, bottom: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
