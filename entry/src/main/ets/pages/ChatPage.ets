/**
 * 好友私信聊天页：history 拉记录 / message/create 真发送，协议见 MessagesService。
 * 发送只认服务器 success=1：成功后拉 history 对账显示，失败保留输入并显原文，
 * 不做本地乐观假消息。原版实时收消息走 WebSocket，本页以 8 秒轮询 history 替代。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { errorDetail } from '../core/errors/LoginError';
import { PrivateLobby, ChatMessage } from '../features/social/MessagesService';
import { presenceLabel } from '../features/social/FriendsService';
import { SpectrumWs } from '../features/social/SpectrumWs';

@Entry
@Component
struct ChatPage {
  @State lobby: PrivateLobby | undefined = undefined;
  @State messages: ChatMessage[] = [];
  @State input: string = '';
  @State loading: boolean = true;
  @State loadingMore: boolean = false;
  @State hasMore: boolean = false;
  @State sending: boolean = false;
  @State error: string = '';
  private scroller: Scroller = new Scroller();
  private timer: number = -1;
  private polling: boolean = false;
  private ws: SpectrumWs | undefined = undefined;

  aboutToAppear(): void {
    this.lobby = AppState.instance.selectedLobby;
    this.load();
    this.timer = setInterval(() => { this.poll(); }, 5000);
    this.ws = new SpectrumWs(AppState.instance.messages);
    this.ws.start(() => { this.poll(); });
  }

  aboutToDisappear(): void {
    if (this.ws !== undefined) { this.ws.stop(); this.ws = undefined; }
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private lobbyBlocked(): boolean {
    const lobby = this.lobby;
    return lobby !== undefined && lobby.blocked;
  }

  private isMine(m: ChatMessage): boolean {
    const lobby = this.lobby;
    if (lobby === undefined) {
      return false;
    }
    if (lobby.myMemberId.length > 0 && m.memberId === lobby.myMemberId) {
      return true;
    }
    return lobby.myHandle.length > 0 && m.memberNickname === lobby.myHandle;
  }

  private merge(incoming: ChatMessage[]): void {
    const byId: Record<string, ChatMessage> = {};
    for (const m of this.messages) {
      byId[m.id] = m;
    }
    for (const m of incoming) {
      byId[m.id] = m;
    }
    const all: ChatMessage[] = [];
    for (const id of Object.keys(byId)) {
      all.push(byId[id]);
    }
    all.sort((a: ChatMessage, b: ChatMessage) => a.timeCreated - b.timeCreated);
    this.messages = all;
  }

  private scrollBottom(): void {
    try {
      this.scroller.scrollEdge(Edge.Bottom);
    } catch (e) {
      // 列表未就绪时忽略，下次加载再滚
    }
  }

  private async load(): Promise<void> {
    const lobby = this.lobby;
    if (lobby === undefined) {
      this.loading = false;
      this.error = '会话不存在，请返回好友页重新打开';
      return;
    }
    this.loading = true;
    try {
      const history = await AppState.instance.messages.fetchHistory(lobby.id, '');
      this.messages = history;
      this.hasMore = history.length >= 50;
      this.error = '';
      this.scrollBottom();
    } catch (e) {
      this.error = '加载聊天记录失败：' + errorDetail(e as Object);
    } finally {
      this.loading = false;
    }
  }

  private async poll(): Promise<void> {
    const lobby = this.lobby;
    if (lobby === undefined || this.polling || this.loading || this.sending) {
      return;
    }
    this.polling = true;
    try {
      const history = await AppState.instance.messages.fetchHistory(lobby.id, '');
      const before = this.messages.length;
      this.merge(history);
      if (this.messages.length > before) {
        this.scrollBottom();
      }
    } catch (e) {
      // 轮询失败不打扰正在看的记录，手动刷新/发送时再显错
    } finally {
      this.polling = false;
    }
  }

  private async loadMore(): Promise<void> {
    const lobby = this.lobby;
    if (lobby === undefined || this.loadingMore || !this.hasMore ||
      this.messages.length === 0) {
      return;
    }
    this.loadingMore = true;
    try {
      const older = await AppState.instance.messages.fetchHistory(
        lobby.id, this.messages[0].id);
      this.hasMore = older.length >= 50;
      this.merge(older);
    } catch (e) {
      this.error = '加载更早消息失败：' + errorDetail(e as Object);
    } finally {
      this.loadingMore = false;
    }
  }

  private async send(): Promise<void> {
    const lobby = this.lobby;
    const text = this.input.trim();
    if (lobby === undefined || text.length === 0 || this.sending) {
      return;
    }
    this.sending = true;
    this.error = '';
    try {
      const sent = await AppState.instance.messages.sendMessage(lobby.id, text);
      // 服务器已确认 success=1 才清输入；随后拉 history 对账，显示以服务器记录为准
      this.input = '';
      if (sent !== undefined) {
        this.merge([sent]);
      }
      const history = await AppState.instance.messages.fetchHistory(lobby.id, '');
      this.merge(history);
      this.scrollBottom();
    } catch (e) {
      // 失败保留输入原文，显服务器错误，不假装发出
      this.error = '发送失败：' + errorDetail(e as Object);
    } finally {
      this.sending = false;
    }
  }

  private timeLabel(sec: number): string {
    if (sec <= 0) {
      return '';
    }
    const ms = sec > 100000000000 ? sec : sec * 1000;
    const d = new Date(ms);
    const now = new Date();
    const hh = d.getHours() < 10 ? '0' + d.getHours() : '' + d.getHours();
    const mm = d.getMinutes() < 10 ? '0' + d.getMinutes() : '' + d.getMinutes();
    if (d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() &&
      d.getDate() === now.getDate()) {
      return hh + ':' + mm;
    }
    return (d.getMonth() + 1) + '/' + d.getDate() + ' ' + hh + ':' + mm;
  }

  @Builder
  Header(lobby: PrivateLobby) {
    Row({ space: 12 }) {
      if (lobby.other.avatar.length > 0) {
        Image(lobby.other.avatar).width(44).height(44).borderRadius(22)
          .objectFit(ImageFit.Cover)
      }
      Column({ space: 2 }) {
        Text(lobby.other.displayName.length > 0 ?
          lobby.other.displayName : lobby.other.nickname)
          .fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).maxLines(1)
        Text('@' + lobby.other.nickname + ' · ' +
          presenceLabel(lobby.other.presenceStatus))
          .fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(1)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%')
  }

  @Builder
  Bubble(m: ChatMessage) {
    Row() {
      if (this.isMine(m)) {
        Blank()
      }
      Column({ space: 3 }) {
        Text(m.text).fontSize(15)
          .fontColor(this.isMine(m) ? '#FFFFFF' : $r('app.color.text_primary'))
        Text(this.timeLabel(m.timeCreated)).fontSize(11)
          .fontColor(this.isMine(m) ? '#D6E6FF' : $r('app.color.text_secondary'))
          .alignSelf(this.isMine(m) ? ItemAlign.End : ItemAlign.Start)
      }
      .alignItems(HorizontalAlign.Start)
      .constraintSize({ maxWidth: '78%' })
      .padding({ left: 12, right: 12, top: 9, bottom: 7 })
      .borderRadius(16)
      .backgroundColor(this.isMine(m) ? $r('app.color.primary') :
        $r('app.color.card_background'))
      .border({ width: 1, color: $r('app.color.card_border') })
      if (!this.isMine(m)) {
        Blank()
      }
    }.width('100%')
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
          .onClick(() => { router.back(); })
        Blank()
        Text(this.loading ? '刷新中…' : '刷新').fontSize(14)
          .fontColor($r('app.color.primary'))
          .onClick(() => { this.load(); })
      }.width('100%')
      if (this.lobby !== undefined) {
        this.Header(this.lobby)
      }
      if (this.error.length > 0) {
        Text(this.error).fontSize(14).width('100%').fontColor('#C0392B')
      }
      List({ space: 8, scroller: this.scroller }) {
        if (this.hasMore) {
          ListItem() {
            Text(this.loadingMore ? '加载中…' : '加载更早消息').fontSize(13)
              .fontColor($r('app.color.primary')).width('100%')
              .textAlign(TextAlign.Center).padding({ top: 6, bottom: 6 })
              .onClick(() => { this.loadMore(); })
          }
        }
        if (!this.loading && this.messages.length === 0) {
          ListItem() {
            Text('暂无聊天记录，发第一条吧。').fontSize(14)
              .fontColor($r('app.color.text_secondary')).width('100%')
              .textAlign(TextAlign.Center).padding({ top: 32, bottom: 32 })
          }
        }
        ForEach(this.messages, (m: ChatMessage) => {
          ListItem() { this.Bubble(m) }
        }, (m: ChatMessage) => m.id)
        ListItem() {
          Column() {}.width('100%').height(8)
        }
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
      if (this.lobby !== undefined && this.lobbyBlocked()) {
        Text('对方已屏蔽私信，无法发送。').fontSize(14).width('100%')
          .fontColor('#C0392B').textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 18 })
      } else {
        Row({ space: 10 }) {
          TextInput({ placeholder: '输入消息', text: this.input })
            .type(InputType.Normal).height(46).borderRadius(23).layoutWeight(1)
            .backgroundColor($r('app.color.card_background'))
            .onChange((v: string) => { this.input = v; })
            .onSubmit(() => { this.send(); })
          Button(this.sending ? '发送中…' : '发送').height(46).borderRadius(23)
            .enabled(!this.sending && this.input.trim().length > 0)
            .onClick(() => { this.send(); })
        }.width('100%').padding({ bottom: 18 })
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor($r('app.color.page_background'))
  }
}
