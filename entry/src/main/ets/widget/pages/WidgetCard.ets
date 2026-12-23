/**
 * 桌面服务卡片：机库价值 / 信用点 / 服务器状态（真实缓存+状态页），
 * 深蓝渐变底，点卡进应用。数据由 FormExtensionAbility 下发。
 * TODO(真机): postCardAction router 形状与卡片尺寸观感核对。
 */
@Entry
@Component
struct WidgetCard {
  @LocalStorageProp('hangarValueText') hangarValueText: string = '—';
  @LocalStorageProp('creditText') creditText: string = '—';
  @LocalStorageProp('handleText') handleText: string = '登录后显示';
  @LocalStorageProp('updatedText') updatedText: string = '';
  @LocalStorageProp('serverStatusText') serverStatusText: string = '服务器状态检测中…';
  @LocalStorageProp('serverOk') serverOk: boolean = false;

  build() {
    Column() {
      Row() {
        Text('星泊港').fontSize(15).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
        Blank()
        Text(this.handleText).fontSize(11).fontColor('#A9C6E8')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
      Blank()
      Text('机库价值').fontSize(12).fontColor('#A9C6E8')
      Text(this.hangarValueText).fontSize(30).fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF').margin({ top: 2 })
      Blank()
      Row() {
        Column() {
          Text('信用点').fontSize(11).fontColor('#A9C6E8')
          Text(this.creditText).fontSize(16).fontWeight(FontWeight.Bold).fontColor('#7EE2A0')
        }.alignItems(HorizontalAlign.Start)
        Blank()
        Column() {
          Row({ space: 5 }) {
            Circle({ width: 8, height: 8 })
              .fill(this.serverOk ? '#3DDC84' : '#FFB020')
            Text(this.serverStatusText).fontSize(12).fontColor('#FFFFFF')
          }
          if (this.updatedText.length > 0) {
            Text(this.updatedText).fontSize(10).fontColor('#7E97B5').margin({ top: 3 })
          }
        }.alignItems(HorizontalAlign.End)
      }.width('100%').alignItems(VerticalAlign.Bottom)
    }.width('100%').height('100%').padding(16)
    .alignItems(HorizontalAlign.Start)
    .linearGradient({
      angle: 135,
      colors: [['#0B1D33', 0.0], ['#123B66', 0.55], ['#1B5FA8', 1.0]]
    })
    .onClick(() => {
      postCardAction(this, { action: 'router', abilityName: 'EntryAbility' });
    })
  }
}
