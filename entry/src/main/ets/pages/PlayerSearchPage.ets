/**
 * 玩家搜索：输入 Handle → citizens 页解析结果卡片（PlayerSearchService）。
 * 查无此人/资料隐藏/无组织/解析与网络错误均显式展示，不吞。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import { PlayerProfile } from '../features/tools/PlayerSearchService';

@Component
struct PlayerInfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  build() {
    Row() {
      Text(this.label).fontSize(14).fontColor($r('app.color.text_secondary'))
      Blank()
      Text(this.value.length > 0 ? this.value : '—').fontSize(14)
        .fontColor($r('app.color.text_primary'))
    }.width('100%').padding({ top: 10, bottom: 10 })
  }
}

@Entry
@Component
struct PlayerSearchPage {
  @State handle: string = '';
  @State busy: boolean = false;
  @State message: string = '';
  @State profile: PlayerProfile | undefined = undefined;

  private starText(rank: number, total: number): string {
    const denom = total > rank ? total : rank;
    let text = '';
    for (let i = 0; i < denom; i++) {
      text += i < rank ? '★' : '☆';
    }
    return text.length > 0 ? text + '（' + rank.toString() + '/' + denom.toString() + '）' : '—';
  }

  private async search(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.message = '';
    this.profile = undefined;
    try {
      const result: PlayerProfile =
        await AppState.instance.playerSearch.searchPlayer(this.handle);
      if (!result.found) {
        this.message = '查无此人：' + this.handle.trim();
      } else {
        this.profile = result;
      }
    } catch (e) {
      this.message = '查询失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
      }.width('100%')
      Text('玩家搜索').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      TextInput({ placeholder: '输入玩家 Handle', text: this.handle })
        .type(InputType.Normal).height(48).borderRadius(12)
        .backgroundColor($r('app.color.card_background'))
        .onChange((v: string) => { this.handle = v; })
        .onSubmit(() => { this.search(); })
      Button(this.busy ? '查询中…' : '查询').width('100%').height(48).borderRadius(24)
        .enabled(!this.busy)
        .onClick(() => { this.search(); })
      if (this.message.length > 0) {
        Text(this.message).fontSize(14).fontColor('#C0392B').width('100%')
      }
      if (this.profile !== undefined) {
        Scroll() {
          Column({ space: 12 }) {
            Row({ space: 12 }) {
              if (this.profile.avatar.length > 0) {
                Image(this.profile.avatar).width(72).height(72)
                  .objectFit(ImageFit.Cover).borderRadius(36)
              } else {
                Column() {
                  Text('?').fontSize(28).fontColor($r('app.color.text_secondary'))
                }.width(72).height(72).justifyContent(FlexAlign.Center)
                .backgroundColor($r('app.color.primary_soft')).borderRadius(36)
              }
              Column({ space: 4 }) {
                Text(this.profile.name).fontSize(22).fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.text_primary'))
                Text(this.profile.handle).fontSize(14)
                  .fontColor($r('app.color.text_secondary'))
              }.alignItems(HorizontalAlign.Start)
            }.width('100%')
            if (this.profile.hidden) {
              Text('该玩家资料已隐藏（member-visibility-restriction），以下为公开可见信息。')
                .fontSize(13).fontColor('#B7791F').width('100%')
            }
            Column() {
              PlayerInfoRow({ label: '入伍时间', value: this.profile.enlisted })
              PlayerInfoRow({ label: '所在地', value: this.profile.location })
              PlayerInfoRow({ label: '语言', value: this.profile.fluency })
            }.width('100%').padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.card_background')).borderRadius(16)
            .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
            .border({ width: 1, color: $r('app.color.card_border') })
            if (this.profile.hasOrg) {
              Column({ space: 8 }) {
                Row({ space: 12 }) {
                  if (this.profile.orgLogo.length > 0) {
                    Image(this.profile.orgLogo).width(48).height(48)
                      .objectFit(ImageFit.Contain).borderRadius(8)
                  }
                  Column({ space: 2 }) {
                    Text(this.profile.orgName).fontSize(17).fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.text_primary'))
                    Text(this.profile.orgId).fontSize(13)
                      .fontColor($r('app.color.text_secondary'))
                  }.alignItems(HorizontalAlign.Start)
                }.width('100%')
                PlayerInfoRow({ label: '组织阶级',
                  value: this.starText(this.profile.rank, this.profile.rankTotal) })
                PlayerInfoRow({ label: '阶级名称', value: this.profile.rankName })
              }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 4 })
              .backgroundColor($r('app.color.card_background')).borderRadius(16)
              .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
              .border({ width: 1, color: $r('app.color.card_border') })
            } else {
              Text(this.profile.hidden ? '组织信息不可见（资料已隐藏）' : '无主要组织')
                .fontSize(14).fontColor($r('app.color.text_secondary')).width('100%')
            }
          }.width('100%')
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 24 })
    .backgroundColor($r('app.color.page_background'))
  }
}
