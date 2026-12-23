/**
 * 账号管理：已保存账号列表、切换、添加、移除。
 * 每账号 token/device 存安全存储（不存密码）；点卡片切换，
 * 左滑或长按移除（二次确认，防误触），与好友卡片交互一致。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { Theme } from '../core/Theme';
import { AccountMeta } from '../core/session/CredentialVault';

@Entry
@Component
struct AccountsPage {
  @State accounts: AccountMeta[] = [];
  @State activeId: string = '';
  @State busyId: string = '';
  @State status: string = '';
  @State confirmRemoveId: string = '';
  @State confirmRemoveName: string = '';

  aboutToAppear(): void { this.refreshList(); }
  onPageShow(): void { this.refreshList(); }

  private refreshList(): void {
    this.accounts = AppState.instance.accounts.slice();
    this.activeId = AppState.instance.activeAccountId;
  }

  private accountTitle(meta: AccountMeta): string {
    if (meta.displayName.length > 0) { return meta.displayName; }
    if (meta.handle.length > 0) { return meta.handle; }
    return '已保存账号';
  }

  private async switchTo(meta: AccountMeta): Promise<void> {
    if (this.busyId.length > 0 || meta.id === this.activeId) { return; }
    this.busyId = meta.id;
    this.status = '切换中…';
    try {
      const result: string = await AppState.instance.switchAccount(meta.id);
      this.refreshList();
      if (result === 'valid' && this.activeId === meta.id) {
        this.status = '已切换到 ' + this.accountTitle(meta);
        router.back();
      } else if (result === 'unverified' && this.activeId === meta.id) {
        this.status = AppState.instance.sessionMessage;
        router.back();
      } else if (result === 'valid' || result === 'unverified') {
        // 目标账号失效被移除并自动切到其他账号：留在本页明示，不假装切成功
        this.status = AppState.instance.sessionMessage;
      } else if (result === 'empty') {
        this.status = '该账号会话为空，请点「添加账号」重新登录该账号';
      } else {
        this.status = AppState.instance.sessionMessage.length > 0 ?
          AppState.instance.sessionMessage : '切换失败，请重试';
      }
    } finally {
      this.busyId = '';
    }
  }

  private addAccount(): void {
    AppState.instance.addingAccount = true;
    router.pushUrl({ url: 'pages/LoginPage' });
  }

  private askRemove(meta: AccountMeta): void {
    this.confirmRemoveId = meta.id;
    this.confirmRemoveName = this.accountTitle(meta) +
      (meta.handle.length > 0 ? '（@' + meta.handle + '）' : '');
  }

  private async doRemove(): Promise<void> {
    const id: string = this.confirmRemoveId;
    if (id.length === 0 || this.busyId.length > 0) { return; }
    this.busyId = id;
    try {
      await AppState.instance.removeAccount(id);
      this.confirmRemoveId = '';
      this.confirmRemoveName = '';
      this.refreshList();
      this.status = AppState.instance.sessionMessage;
      if (AppState.instance.accounts.length === 0) {
        router.replaceUrl({ url: 'pages/LoginPage' });
      }
    } finally {
      this.busyId = '';
    }
  }

  @Builder
  AccountRow(meta: AccountMeta) {
    Row({ space: 12 }) {
      if (meta.avatar.length > 0) {
        Image(meta.avatar).width(48).height(48).borderRadius(24)
          .objectFit(ImageFit.Cover)
      } else {
        Stack() {
          Text(this.accountTitle(meta).substring(0, 1).toUpperCase())
            .fontSize(20).fontWeight(FontWeight.Bold).fontColor(Theme.PRIMARY)
        }.width(48).height(48).borderRadius(24)
          .backgroundColor($r('app.color.primary_soft'))
          .alignContent(Alignment.Center)
      }
      Column({ space: 2 }) {
        Text(this.accountTitle(meta)).fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(meta.handle.length > 0 ? '@' + meta.handle : '身份待校验回填')
          .fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.busyId === meta.id) {
        Text('处理中…').fontSize(13).fontColor($r('app.color.text_secondary'))
      } else if (meta.id === this.activeId) {
        Text('当前账号').fontSize(13).fontColor(Theme.PRIMARY)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor($r('app.color.primary_soft')).borderRadius(12)
      } else {
        Text('切换 ›').fontSize(14).fontColor($r('app.color.text_secondary'))
      }
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .backgroundColor($r('app.color.card_background')).borderRadius(20)
      .linearGradient({
        angle: 180,
        colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]]
      })
      .border({
        width: meta.id === this.activeId ? 2 : 1,
        color: meta.id === this.activeId ? Theme.PRIMARY : $r('app.color.card_border')
      })
      .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
      .onClick(() => { this.switchTo(meta); })
      .bindContextMenu(() => this.AccountMenu(meta), ResponseType.LongPress,
        { preview: MenuPreviewMode.IMAGE })
  }

  @Builder
  AccountMenu(meta: AccountMeta) {
    Column() {
      Text('切换到此账号').fontSize(16).width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .fontColor($r('app.color.text_primary'))
        .onClick(() => { this.switchTo(meta); })
      Divider().color($r('app.color.card_border'))
      Text('移除账号').fontSize(16).width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .fontColor('#C0392B')
        .onClick(() => { this.askRemove(meta); })
    }.width(200)
    .backgroundColor($r('app.color.card_background')).borderRadius(16)
  }

  @Builder
  RemoveSwipe(meta: AccountMeta) {
    Text('移除').fontSize(15).fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width(84).height('100%').borderRadius(16)
      .backgroundColor('#C0392B')
      .onClick(() => { this.askRemove(meta); })
  }

  @Builder
  RemoveConfirm() {
    if (this.confirmRemoveId.length > 0) {
      Stack() {
        Column() {}
          .width('100%').height('100%')
          .backgroundColor('#66000000')
          .onClick(() => { /* 遮罩不关闭，防误触 */ })
        Column({ space: 12 }) {
          Text('移除账号').fontSize(19).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('确定移除 ' + this.confirmRemoveName + ' 吗？该账号的登录会话与本地缓存将被清除，之后需重新登录才能再用；其他已保存账号不受影响。')
            .fontSize(14).fontColor($r('app.color.text_secondary'))
            .lineHeight(20)
          Row({ space: 12 }) {
            Button('取消').layoutWeight(1).height(44).borderRadius(22)
              .backgroundColor($r('app.color.primary_soft'))
              .fontColor($r('app.color.text_primary'))
              .enabled(this.busyId.length === 0)
              .onClick(() => {
                this.confirmRemoveId = '';
                this.confirmRemoveName = '';
              })
            Button(this.busyId.length > 0 ? '移除中…' : '确认移除')
              .layoutWeight(1).height(44).borderRadius(22)
              .backgroundColor('#C0392B').fontColor('#FFFFFF')
              .enabled(this.busyId.length === 0)
              .onClick(() => { this.doRemove(); })
          }.width('100%')
        }.width('88%').padding(20)
          .backgroundColor($r('app.color.card_background')).borderRadius(20)
          .border({ width: 1, color: '#C0392B' })
          .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 6 })
      }.width('100%').height('100%').alignContent(Alignment.Center)
    }
  }

  build() {
    Stack() {
      Column({ space: 12 }) {
        Row({ space: 12 }) {
          Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
            .onClick(() => { router.back(); })
          Blank()
        }.width('100%')
        Text('切换账号').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Text('点卡片切换 · 左滑或长按卡片可移除账号')
          .fontSize(12).fontColor($r('app.color.text_secondary'))
          .alignSelf(ItemAlign.Start)
        if (this.status.length > 0) {
          Text(this.status).fontSize(13).fontColor($r('app.color.text_secondary'))
            .alignSelf(ItemAlign.Start)
        }
        if (this.accounts.length === 0) {
          Text('暂无已保存账号').fontSize(15)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 24 })
        }
        List({ space: 12 }) {
          ForEach(this.accounts, (meta: AccountMeta) => {
            ListItem() {
              this.AccountRow(meta)
            }
            .swipeAction({
              end: {
                builder: () => this.RemoveSwipe(meta),
                actionAreaDistance: 160,
                onAction: () => { this.askRemove(meta); }
              }
            })
          }, (meta: AccountMeta) => meta.id)
          ListItem() {
            Row({ space: 12 }) {
              Stack() {
                Text('+').fontSize(24).fontWeight(FontWeight.Bold)
                  .fontColor(Theme.PRIMARY)
              }.width(48).height(48).borderRadius(24)
                .backgroundColor($r('app.color.primary_soft'))
                .alignContent(Alignment.Center)
              Column({ space: 2 }) {
                Text('添加账号').fontSize(17).fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
                Text('登录另一个 RSI 账号，当前账号保留')
                  .fontSize(13).fontColor($r('app.color.text_secondary'))
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
            }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .backgroundColor($r('app.color.card_background')).borderRadius(20)
              .border({ width: 1, color: $r('app.color.card_border') })
              .onClick(() => { this.addAccount(); })
          }
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
        Text('账号会话只保存在本机安全存储，密码不落盘；切换无需重新输入密码，会话失效的账号会被移除并提示。')
          .fontSize(12).fontColor($r('app.color.text_secondary'))
          .lineHeight(17)
      }.width('100%').height('100%')
        .padding({ left: 16, right: 16, top: 52, bottom: 16 })
        .backgroundColor($r('app.color.page_background'))
      this.RemoveConfirm()
    }.width('100%').height('100%')
  }
}
