/**
 * 好友社交（Spectrum）：好友列表+在线状态 / 好友请求（收到·发出）/ 私信会话 / 搜索添加，
 * 顶部可切自己状态。协议照原版 api_service spectrum 段，见 FriendsService/MessagesService。
 * 私信入口：私信栏点会话、点好友卡片（lobby/info 开会话），进 ChatPage 真发送。
 * 好友卡无按钮：左滑露出删除、长按聚焦预览（其余模糊）出菜单，删除二次确认弹窗。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import {
  SpectrumFriend, SpectrumFriendRequest, FriendsData, presenceLabel
} from '../features/social/FriendsService';
import { PrivateLobby } from '../features/social/MessagesService';

interface PresenceChoice { value: string; label: string; color: string; }
const PRESENCE_CHOICES: PresenceChoice[] = [
  { value: 'online', color: '#2EAD33', label: '在线' },
  { value: 'playing', color: '#2E7CF6', label: '游戏中' },
  { value: 'away', color: '#8A939E', label: '离开' },
  { value: 'do_not_disturb', color: '#D64545', label: '勿扰' },
  { value: 'invisible', color: '#E8C33A', label: '隐身' }
];

@Entry
@Component
struct FriendsPage {
  @State tab: number = 0; // 0好友 1请求 2私信 3搜索添加
  @State busy: boolean = false;
  @State message: string = '';
  @State messageOk: boolean = false;
  @State friends: SpectrumFriend[] = [];
  @State requests: SpectrumFriendRequest[] = [];
  @State lobbies: PrivateLobby[] = [];
  @State loaded: boolean = false;
  @State myPresence: string = (AppStorage.get<string>('myPresence') as string) || '';
  @State searchText: string = '';
  @State searchResults: SpectrumFriend[] = [];
  @State searched: boolean = false;
  @State confirmRemoveId: string = '';
  @State confirmRemoveName: string = '';
  @State actionBusyId: string = '';

  aboutToAppear(): void {
    this.load();
  }

  private myHandle(): string {
    if (AppState.instance.currentHandle.length > 0) {
      return AppState.instance.currentHandle;
    }
    const ov = AppState.instance.account.overview ??
      AppState.instance.account.cachedOverview('');
    return ov !== undefined ? ov.handle : '';
  }

  private async load(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      await AppState.instance.whenReady();
      const data: FriendsData =
        await AppState.instance.friends.fetchFriends(this.myHandle());
      this.friends = data.friends;
      this.requests = data.requests;
      this.loaded = true;
      try {
        this.lobbies =
          await AppState.instance.messages.fetchLobbies(this.myHandle());
      } catch (e2) {
        this.messageOk = false;
        this.message = '私信列表加载失败：' + errorDetail(e2 as Object);
      }
    } catch (e) {
      this.messageOk = false;
      this.message = '加载失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  private unreadTotal(): number {
    let n = 0;
    for (const lobby of this.lobbies) {
      n += lobby.newMessages;
    }
    return n;
  }

  private openChat(lobby: PrivateLobby): void {
    AppState.instance.selectedLobby = lobby;
    router.pushUrl({ url: 'pages/ChatPage' });
  }

  private async chatWith(f: SpectrumFriend): Promise<void> {
    if (this.actionBusyId.length > 0) {
      return;
    }
    this.actionBusyId = 'chat-' + f.id;
    this.message = '';
    try {
      const lobby = await AppState.instance.messages.openLobby(
        f.nickname, this.myHandle());
      this.openChat(lobby);
    } catch (e) {
      this.messageOk = false;
      this.message = '打开聊天失败：' + errorDetail(e as Object);
    } finally {
      this.actionBusyId = '';
    }
  }

  private lobbyTimeLabel(sec: number): string {
    if (sec <= 0) {
      return '';
    }
    const ms = sec > 100000000000 ? sec : sec * 1000;
    const d = new Date(ms);
    const now = new Date();
    if (d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() &&
      d.getDate() === now.getDate()) {
      const hh = d.getHours() < 10 ? '0' + d.getHours() : '' + d.getHours();
      const mm = d.getMinutes() < 10 ? '0' + d.getMinutes() : '' + d.getMinutes();
      return hh + ':' + mm;
    }
    return (d.getMonth() + 1) + '/' + d.getDate();
  }

  private onlineCount(): number {
    let n = 0;
    for (const f of this.friends) {
      if (f.presenceStatus !== '' && f.presenceStatus !== 'offline' &&
        f.presenceStatus !== 'invisible') {
        n++;
      }
    }
    return n;
  }

  private presenceColor(status: string): string {
    switch (status) {
      case 'online': return '#2EAD33';
      case 'playing': return '#2E7CF6';
      case 'away': return '#8A939E';
      case 'invisible': return '#E8C33A';
      case 'dnd':
      case 'do_not_disturb': return '#C0392B';
      default: return '#9AA3AF';
    }
  }

  private presenceSeq: number = 0;
  private async setPresenceFast(c: PresenceChoice): Promise<void> {
    const prev: string = this.myPresence;
    this.myPresence = c.value;
    AppState.instance.setMyPresence(c.value);
    const seq: number = ++this.presenceSeq;
    try {
      await AppState.instance.friends.setPresence(c.value);
      if (seq === this.presenceSeq) {
        this.messageOk = true;
        this.message = '状态已设为' + c.label;
      }
    } catch (e) {
      if (seq === this.presenceSeq) {
        this.myPresence = prev;
        AppState.instance.setMyPresence(prev);
        this.messageOk = false;
        this.message = '状态设置失败：' + errorDetail(e as Object);
      }
    }
  }

  private async runAction(id: string, okText: string,
    action: () => Promise<void>): Promise<void> {
    if (this.actionBusyId.length > 0) {
      return;
    }
    this.actionBusyId = id;
    this.message = '';
    try {
      await action();
      this.messageOk = true;
      this.message = okText;
      this.confirmRemoveId = '';
      this.confirmRemoveName = '';
      await this.load();
    } catch (e) {
      this.messageOk = false;
      this.message = '操作失败：' + errorDetail(e as Object);
    } finally {
      this.actionBusyId = '';
    }
  }

  private async search(): Promise<void> {
    if (this.busy || this.searchText.trim().length === 0) {
      return;
    }
    this.busy = true;
    this.message = '';
    try {
      this.searchResults =
        await AppState.instance.friends.searchMembers(this.searchText);
      this.searched = true;
    } catch (e) {
      this.messageOk = false;
      this.message = '搜索失败：' + errorDetail(e as Object);
    } finally {
      this.busy = false;
    }
  }

  private relationOf(memberId: string): string {
    for (const f of this.friends) {
      if (f.id === memberId) {
        return '已是好友';
      }
    }
    for (const r of this.requests) {
      if (r.other.id === memberId) {
        return r.direction === 'received' ? '对方已请求你' : '请求已发送';
      }
    }
    return '';
  }

  @Builder
  FriendCard(f: SpectrumFriend, trailing: string) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (f.avatar.length > 0) {
          Image(f.avatar).width(48).height(48).borderRadius(24)
            .objectFit(ImageFit.Cover)
        } else {
          Text(f.displayName.length > 0 ? f.displayName.substring(0, 1) : '?')
            .fontSize(20).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary')).textAlign(TextAlign.Center)
            .width(48).height(48).borderRadius(24)
            .backgroundColor($r('app.color.primary_soft'))
        }
        Column() {}.width(13).height(13).borderRadius(7)
          .backgroundColor(this.presenceColor(f.presenceStatus))
          .border({ width: 2, color: $r('app.color.card_background') })
      }
      Column({ space: 2 }) {
        Text(f.displayName.length > 0 ? f.displayName : f.nickname)
          .fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).maxLines(1)
        Text('@' + f.nickname + ' · ' + presenceLabel(f.presenceStatus) +
          (f.presenceInfo.length > 0 ? ' · ' + f.presenceInfo : ''))
          .fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(1)
        if (f.signature.length > 0) {
          Text(f.signature).fontSize(12)
            .fontColor($r('app.color.text_secondary')).maxLines(1)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (trailing === 'remove') {
        Text(this.actionBusyId === 'chat-' + f.id ? '打开中…' : '›')
          .fontSize(this.actionBusyId === 'chat-' + f.id ? 13 : 22)
          .fontColor($r('app.color.text_secondary'))
      } else if (trailing === 'add') {
        if (this.relationOf(f.id).length > 0) {
          Text(this.relationOf(f.id)).fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        } else {
          Button(this.actionBusyId === f.id ? '发送中…' : '加好友')
            .height(34).borderRadius(17).fontSize(13)
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              this.runAction(f.id, '好友请求已发送给 ' + f.displayName,
                () => AppState.instance.friends.addFriend(f.id));
            })
        }
      }
    }.width('100%').padding(12)
    .backgroundColor($r('app.color.card_background')).borderRadius(16)
    .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
    .border({ width: 1, color: $r('app.color.card_border') })
    .onClick(() => {
      if (trailing === 'remove') {
        this.chatWith(f);
      }
    })
  }

  @Builder
  FriendMenu(f: SpectrumFriend) {
    Column() {
      Text('发私信').fontSize(16).width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .fontColor($r('app.color.text_primary'))
        .onClick(() => { this.chatWith(f); })
      Divider().color($r('app.color.card_border'))
      Text('删除好友').fontSize(16).width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .fontColor('#C0392B')
        .onClick(() => {
          this.confirmRemoveId = f.id;
          this.confirmRemoveName =
            f.displayName.length > 0 ? f.displayName : f.nickname;
        })
    }.width(200)
    .backgroundColor($r('app.color.card_background')).borderRadius(16)
  }

  @Builder
  DeleteSwipe(f: SpectrumFriend) {
    Text('删除').fontSize(15).fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width(84).height('100%').borderRadius(16)
      .backgroundColor('#C0392B')
      .onClick(() => {
        this.confirmRemoveId = f.id;
        this.confirmRemoveName =
          f.displayName.length > 0 ? f.displayName : f.nickname;
      })
  }

  @Builder
  FriendRow(f: SpectrumFriend, trailing: string) {
    if (trailing === 'remove') {
      Stack() {
        this.FriendCard(f, trailing)
      }.width('100%')
      .bindContextMenu(() => this.FriendMenu(f), ResponseType.LongPress,
        { preview: MenuPreviewMode.IMAGE })
    } else {
      this.FriendCard(f, trailing)
    }
  }

  @Builder
  RequestRow(r: SpectrumFriendRequest) {
    Column({ space: 8 }) {
      this.FriendRow(r.other, '')
      Row({ space: 10 }) {
        if (r.direction === 'sent') {
          Text('你发出的请求，等待对方接受').fontSize(13)
            .fontColor($r('app.color.text_secondary')).layoutWeight(1)
          Button(this.actionBusyId === r.id ? '取消中…' : '取消请求')
            .height(36).borderRadius(18).fontSize(13)
            .backgroundColor($r('app.color.primary_soft'))
            .fontColor($r('app.color.text_primary'))
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              this.runAction(r.id, '已取消好友请求',
                () => AppState.instance.friends.cancelRequest(r.id));
            })
        } else {
          Text('请求加你为好友').fontSize(13)
            .fontColor($r('app.color.text_secondary')).layoutWeight(1)
          Button('拒绝').height(36).borderRadius(18).fontSize(13)
            .backgroundColor($r('app.color.primary_soft'))
            .fontColor('#C0392B')
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              this.runAction(r.id, '已拒绝好友请求',
                () => AppState.instance.friends.declineRequest(r.id));
            })
          Button(this.actionBusyId === r.id ? '处理中…' : '接受')
            .height(36).borderRadius(18).fontSize(13)
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              this.runAction(r.id, '已接受，' + r.other.displayName + ' 成为你的好友',
                () => AppState.instance.friends.acceptRequest(r.id));
            })
        }
      }.width('100%')
    }.width('100%')
  }

  @Builder
  LobbyRow(lobby: PrivateLobby) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        if (lobby.other.avatar.length > 0) {
          Image(lobby.other.avatar).width(48).height(48).borderRadius(24)
            .objectFit(ImageFit.Cover)
        } else {
          Text(lobby.other.displayName.length > 0 ?
            lobby.other.displayName.substring(0, 1) : '?')
            .fontSize(20).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary')).textAlign(TextAlign.Center)
            .width(48).height(48).borderRadius(24)
            .backgroundColor($r('app.color.primary_soft'))
        }
        if (lobby.newMessages > 0) {
          Text(lobby.newMessages > 99 ? '99+' : '' + lobby.newMessages)
            .fontSize(11).fontColor('#FFFFFF').textAlign(TextAlign.Center)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(10).backgroundColor('#C0392B')
        }
      }
      Column({ space: 2 }) {
        Text(lobby.other.displayName.length > 0 ?
          lobby.other.displayName : lobby.other.nickname)
          .fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).maxLines(1)
        Text(lobby.lastText.length > 0 ? lobby.lastText : '暂无消息')
          .fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 2 }) {
        Text(this.lobbyTimeLabel(lobby.lastTime)).fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Text('@' + lobby.other.nickname).fontSize(11)
          .fontColor($r('app.color.text_secondary')).maxLines(1)
      }.alignItems(HorizontalAlign.End)
    }.width('100%').padding(12)
    .backgroundColor($r('app.color.card_background')).borderRadius(16)
    .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
    .border({ width: 1, color: $r('app.color.card_border') })
    .onClick(() => { this.openChat(lobby); })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
        Text(this.busy ? '刷新中…' : '刷新').fontSize(14)
          .fontColor($r('app.color.primary'))
          .onClick(() => { this.load(); })
      }.width('100%')
      Text('好友社交').fontSize(28).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
      // 自己状态
      Row({ space: 8 }) {
        Text('我的状态').fontSize(13).fontColor($r('app.color.text_secondary'))
        ForEach(PRESENCE_CHOICES, (c: PresenceChoice) => {
          Text(c.label).fontSize(13).padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(14)
            .backgroundColor(this.myPresence === c.value ?
              c.color : $r('app.color.primary_soft'))
            .fontColor(this.myPresence === c.value ?
              (c.value === 'invisible' ? '#3A2E00' : '#FFFFFF') :
              $r('app.color.text_primary'))
            .onClick(() => { this.setPresenceFast(c); })
        }, (c: PresenceChoice) => c.value)
      }.width('100%')
      // 四栏切换
      Row({ space: 8 }) {
        Text('好友 ' + this.friends.length + '（在线 ' + this.onlineCount() + '）')
          .fontSize(14).padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(16)
          .backgroundColor(this.tab === 0 ? $r('app.color.primary') :
            $r('app.color.primary_soft'))
          .fontColor(this.tab === 0 ? '#FFFFFF' : $r('app.color.text_primary'))
          .onClick(() => { this.tab = 0; })
        Stack({ alignContent: Alignment.TopEnd }) {
          Text('请求')
            .fontSize(14).padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(this.tab === 1 ? $r('app.color.primary') :
              $r('app.color.primary_soft'))
            .fontColor(this.tab === 1 ? '#FFFFFF' : $r('app.color.text_primary'))
          if (this.requests.length > 0) {
            Text(this.requests.length > 99 ? '99+' : '' + this.requests.length)
              .fontSize(10).fontColor('#FFFFFF').fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 16, minHeight: 16 })
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .backgroundColor('#E53935').borderRadius(8)
              .offset({ x: 6, y: -6 })
          }
        }.onClick(() => { this.tab = 1; })
        Text('私信' + (this.unreadTotal() > 0 ? ' ' + this.unreadTotal() : ''))
          .fontSize(14).padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(16)
          .backgroundColor(this.tab === 2 ? $r('app.color.primary') :
            $r('app.color.primary_soft'))
          .fontColor(this.tab === 2 ? '#FFFFFF' : $r('app.color.text_primary'))
          .onClick(() => { this.tab = 2; })
        Text('搜索添加')
          .fontSize(14).padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(16)
          .backgroundColor(this.tab === 3 ? $r('app.color.primary') :
            $r('app.color.primary_soft'))
          .fontColor(this.tab === 3 ? '#FFFFFF' : $r('app.color.text_primary'))
          .onClick(() => { this.tab = 3; })
      }.width('100%')
      if (this.message.length > 0) {
        Text(this.message).fontSize(14).width('100%')
          .fontColor(this.messageOk ? $r('app.color.primary') : '#C0392B')
      }
      if (this.tab === 0 && this.friends.length > 0) {
        Text('点卡片发私信 · 左滑卡片可删除好友').fontSize(12)
          .fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
      }
      if (this.tab === 3) {
        Row({ space: 10 }) {
          TextInput({ placeholder: '输入玩家名或 Handle', text: this.searchText })
            .type(InputType.Normal).height(46).borderRadius(12).layoutWeight(1)
            .backgroundColor($r('app.color.card_background'))
            .onChange((v: string) => { this.searchText = v; })
            .onSubmit(() => { this.search(); })
          Button(this.busy ? '搜索中…' : '搜索').height(46).borderRadius(23)
            .enabled(!this.busy && this.searchText.trim().length > 0)
            .onClick(() => { this.search(); })
        }.width('100%')
      }
      List({ space: 10 }) {
        if (this.tab === 0) {
          if (this.loaded && this.friends.length === 0) {
            ListItem() {
              Text('还没有好友，去「搜索添加」加一个吧。').fontSize(14)
                .fontColor($r('app.color.text_secondary')).width('100%')
                .textAlign(TextAlign.Center).padding({ top: 32, bottom: 32 })
            }
          }
          ForEach(this.friends, (f: SpectrumFriend) => {
            ListItem() { this.FriendRow(f, 'remove') }
              .swipeAction({
                end: {
                  builder: () => this.DeleteSwipe(f),
                  actionAreaDistance: 160,
                  onAction: () => {
                    this.confirmRemoveId = f.id;
                    this.confirmRemoveName =
                      f.displayName.length > 0 ? f.displayName : f.nickname;
                  }
                }
              })
          }, (f: SpectrumFriend) => f.id)
        } else if (this.tab === 1) {
          if (this.loaded && this.requests.length === 0) {
            ListItem() {
              Text('暂无好友请求。').fontSize(14)
                .fontColor($r('app.color.text_secondary')).width('100%')
                .textAlign(TextAlign.Center).padding({ top: 32, bottom: 32 })
            }
          }
          ForEach(this.requests, (r: SpectrumFriendRequest) => {
            ListItem() { this.RequestRow(r) }
          }, (r: SpectrumFriendRequest) => r.id)
        } else if (this.tab === 2) {
          if (this.loaded && this.lobbies.length === 0) {
            ListItem() {
              Text('暂无私聊消息，点好友卡片开聊吧。').fontSize(14)
                .fontColor($r('app.color.text_secondary')).width('100%')
                .textAlign(TextAlign.Center).padding({ top: 32, bottom: 32 })
            }
          }
          ForEach(this.lobbies, (lobby: PrivateLobby) => {
            ListItem() { this.LobbyRow(lobby) }
          }, (lobby: PrivateLobby) => lobby.id)
        } else {
          if (this.searched && this.searchResults.length === 0) {
            ListItem() {
              Text('没搜到这个玩家，换个名字试试。').fontSize(14)
                .fontColor($r('app.color.text_secondary')).width('100%')
                .textAlign(TextAlign.Center).padding({ top: 32, bottom: 32 })
            }
          }
          ForEach(this.searchResults, (f: SpectrumFriend) => {
            ListItem() { this.FriendRow(f, 'add') }
          }, (f: SpectrumFriend) => f.id)
        }
        ListItem() {
          Column() {}.width('100%').height(24)
        }
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor($r('app.color.page_background'))
    if (this.confirmRemoveId.length > 0) {
      Column() {}.width('100%').height('100%')
        .backgroundColor('rgba(0,0,0,0.45)')
      Column({ space: 14 }) {
        Text('删除好友？').fontSize(19).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Text('确定删除好友「' + this.confirmRemoveName +
          '」吗？删除后对方将从你的好友列表消失，需要重新添加。')
          .fontSize(14).lineHeight(21)
          .fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
        Row({ space: 12 }) {
          Button('取消').layoutWeight(1).height(44).borderRadius(22)
            .backgroundColor($r('app.color.primary_soft'))
            .fontColor($r('app.color.text_primary'))
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              this.confirmRemoveId = '';
              this.confirmRemoveName = '';
            })
          Button(this.actionBusyId === this.confirmRemoveId ?
            '删除中…' : '确认删除')
            .layoutWeight(1).height(44).borderRadius(22)
            .backgroundColor('#C0392B').fontColor('#FFFFFF')
            .enabled(this.actionBusyId.length === 0)
            .onClick(() => {
              const removeId = this.confirmRemoveId;
              const removeName = this.confirmRemoveName;
              this.runAction(removeId, '已删除好友 ' + removeName,
                () => AppState.instance.friends.removeFriend(removeId));
            })
        }.width('100%')
      }.width('86%').padding(20).borderRadius(20)
      .backgroundColor($r('app.color.card_background'))
      .border({ width: 1, color: $r('app.color.card_border') })
      .shadow({ radius: 24, color: 'rgba(0,0,0,0.25)', offsetY: 6 })
    }
    }.width('100%').height('100%')
  }
}
