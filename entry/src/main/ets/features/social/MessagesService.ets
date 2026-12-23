/**
 * 好友私信（Spectrum）：照原版 api_service.dart 的 spectrum 私信段逐字段核对。
 * 会话列表：POST api/spectrum/auth/identify -> data.private_lobbies
 *   （原版 FriendsMessagesPage 直接读 identify 的 privateLobbies）
 * 开会话：POST api/spectrum/lobby/info {member_nickname}
 *   （原版好友卡点击 getLobbyInfo(friend.nickname)，返回 data 即 PrivateLobby）
 * 历史：POST api/spectrum/message/history {lobby_id,timeframe:'before',message_id,size:50}
 *   -> data.messages（原版 getMessageHistory）
 * 发送：POST api/spectrum/message/create
 *   {lobby_id, content_state:{blocks:[{key,text,type:'unstyled',depth:0,
 *     inlineStyleRanges:[],entityRanges:[],data:{}}],entityMap:{}},
 *    plaintext, media_id:null, highlight_role_id:null}
 *   （原版 sendMessage；key=(now_ms%1679616) 的 36 进制补 4 位）
 * 全部网页线 JSON（Cookie+CSRF，与原版 basicPost 同形态）。
 * success=1 才算发送成功，失败抛服务器 msg/code 原文，绝不假成功。
 * 原版实时收消息走 Spectrum WebSocket 推送；本版以 history 轮询替代（见 ChatPage），
 * 消息本身仍走同一真实端点。media_id/highlight_role_id 原版为 null，
 * ArkTS Record 值不能为 null，省略该两字段（同搜索 community_id 的既有处理）。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { SpectrumFriend, parseFriend } from './FriendsService';

export interface PrivateLobby {
  id: string;
  other: SpectrumFriend;
  myMemberId: string;
  myHandle: string;
  newMessages: number;
  lastText: string;
  lastTime: number; // 秒（原版 time_created 按秒，显示时 *1000）
  blocked: boolean;
}

export interface ChatMessage {
  id: string;
  memberId: string;
  lobbyId: string;
  text: string;
  timeCreated: number; // 秒
  memberName: string;
  memberNickname: string;
  memberAvatar: string;
}

function obj(v: Object | undefined): Record<string, Object> {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return {};
}

function arr(v: Object | undefined): Object[] {
  return Array.isArray(v) ? v as Object[] : [];
}

function str(v: Object | undefined): string {
  if (typeof v === 'string') {
    return v as string;
  }
  if (typeof v === 'number') {
    return '' + (v as number);
  }
  return '';
}

function num(v: Object | undefined): number {
  return typeof v === 'number' ? v as number : 0;
}

function parseRoot(body: string, what: string): Record<string, Object> {
  let root: Record<string, Object> = {};
  try {
    root = JSON.parse(body) as Record<string, Object>;
  } catch (e) {
    throw new RsiError(RsiErrorKind.PARSE, what + '响应非 JSON：' + body.substring(0, 120));
  }
  if (root['success'] !== 1) {
    const msg = str(root['msg']);
    const code = str(root['code']);
    throw new RsiError(RsiErrorKind.PARSE,
      what + '失败：' + (msg.length > 0 ? msg : '服务器未确认成功') +
      (code.length > 0 ? '（' + code + '）' : ''));
  }
  return root;
}

export function parseLobby(raw: Object, myHandle: string): PrivateLobby {
  const m = obj(raw);
  const members: SpectrumFriend[] = [];
  for (const mRaw of arr(m['members'])) {
    members.push(parseFriend(mRaw));
  }
  // 对方 = members 里 nickname 不是自己的（原版 _getOtherMember 语义）
  let other: SpectrumFriend = members.length > 0 ? members[0] :
    { id: '', displayName: '', nickname: '', avatar: '', signature: '',
      presenceStatus: '', presenceInfo: '' };
  let myMemberId = '';
  for (const member of members) {
    if (myHandle.length > 0 && member.nickname === myHandle) {
      myMemberId = member.id;
    } else if (myHandle.length > 0) {
      other = member;
    }
  }
  const last = obj(m['last_message']);
  return {
    id: str(m['id']),
    other: other,
    myMemberId: myMemberId,
    myHandle: myHandle,
    newMessages: num(m['new_messages']),
    lastText: last['is_erased'] === true ? '（消息已删除）' : str(last['plaintext']),
    lastTime: num(last['time_created']),
    blocked: m['blocked_recipients'] === true
  };
}

export function parseLobbies(body: string, myHandle: string): PrivateLobby[] {
  const root = parseRoot(body, '私信列表');
  const out: PrivateLobby[] = [];
  for (const raw of arr(obj(root['data'])['private_lobbies'])) {
    const lobby = parseLobby(raw, myHandle);
    if (lobby.id.length > 0) {
      out.push(lobby);
    }
  }
  out.sort((a: PrivateLobby, b: PrivateLobby) => b.lastTime - a.lastTime);
  return out;
}

export function parseMessage(raw: Object): ChatMessage {
  const m = obj(raw);
  let text = str(m['plaintext']);
  if (text.length === 0) {
    // 原版 displayText：plaintext 空则拼 content_state.blocks 的 text
    const parts: string[] = [];
    for (const bRaw of arr(obj(m['content_state'])['blocks'])) {
      parts.push(str(obj(bRaw)['text']));
    }
    text = parts.join('\n');
  }
  const member = obj(m['member']);
  let avatar = str(member['avatar']);
  if (avatar.startsWith('//')) {
    avatar = 'https:' + avatar;
  } else if (avatar.startsWith('/')) {
    avatar = 'https://robertsspaceindustries.com' + avatar;
  }
  return {
    id: str(m['id']),
    memberId: str(m['member_id']),
    lobbyId: str(m['lobby_id']),
    text: text,
    timeCreated: num(m['time_created']),
    memberName: str(member['displayname']),
    memberNickname: str(member['nickname']),
    memberAvatar: avatar
  };
}

export function parseHistory(body: string): ChatMessage[] {
  const root = parseRoot(body, '聊天记录');
  const out: ChatMessage[] = [];
  for (const raw of arr(obj(root['data'])['messages'])) {
    const msg = parseMessage(raw);
    if (msg.id.length > 0) {
      out.push(msg);
    }
  }
  out.sort((a: ChatMessage, b: ChatMessage) => a.timeCreated - b.timeCreated);
  return out;
}

/** 原版 key：(now_ms % 1679616) 转 36 进制补足 4 位 */
export function sendKey(nowMs: number): string {
  let n = nowMs % 1679616;
  const digits = '0123456789abcdefghijklmnopqrstuvwxyz';
  let s = '';
  if (n === 0) {
    s = '0';
  }
  while (n > 0) {
    s = digits.charAt(n % 36) + s;
    n = Math.floor(n / 36);
  }
  while (s.length < 4) {
    s = '0' + s;
  }
  return s;
}

export function buildSendPayload(lobbyId: string, text: string,
  key: string): Record<string, Object> {
  const emptyRanges: Object[] = [];
  const emptyObj: Record<string, Object> = {};
  const block: Record<string, Object> = {
    'key': key,
    'text': text,
    'type': 'unstyled',
    'depth': 0,
    'inlineStyleRanges': emptyRanges,
    'entityRanges': emptyRanges,
    'data': emptyObj
  };
  const blocks: Object[] = [block];
  const contentState: Record<string, Object> = {
    'blocks': blocks,
    'entityMap': emptyObj
  };
  // 原版另带 media_id:null / highlight_role_id:null，Record 不能为 null 故省略
  return {
    'lobby_id': lobbyId,
    'content_state': contentState,
    'plaintext': text
  };
}

export class MessagesService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  private async post(path: string, payload: Record<string, Object>,
    what: string): Promise<string> {
    const resp = await this.http.webPostJson(path, payload);
    if (resp.status === 401) {
      throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录', 401);
    }
    if (resp.status !== 200) {
      throw new RsiError(RsiErrorKind.HTTP,
        what + '失败：HTTP ' + resp.status + ' ' + resp.body.substring(0, 120), resp.status);
    }
    return resp.body;
  }

  /** WebSocket 鉴权：identify 的 spectrum_token 与 broadcast 订阅键（原版同） */
  async fetchWsAuth(): Promise<Record<string, string>> {
    const body = await this.post('api/spectrum/auth/identify', {}, '实时推送鉴权');
    const root = parseRoot(body, '实时推送鉴权');
    const data = obj(root['data']);
    const keys = obj(data['subscriptions_keys']);
    return {
      'token': str(data['spectrum_token']),
      'broadcast': str(keys['broadcast'])
    };
  }

  async fetchLobbies(myHandle: string): Promise<PrivateLobby[]> {
    const body = await this.post('api/spectrum/auth/identify', {}, '私信列表');
    return parseLobbies(body, myHandle);
  }

  /** 点好友开会话：原版 getLobbyInfo(nickname)，无 data 即失败显式抛错 */
  async openLobby(memberNickname: string, myHandle: string): Promise<PrivateLobby> {
    const body = await this.post('api/spectrum/lobby/info',
      { 'member_nickname': memberNickname }, '打开聊天');
    const root = parseRoot(body, '打开聊天');
    const data = root['data'];
    if (data === undefined || data === null || typeof data !== 'object') {
      throw new RsiError(RsiErrorKind.PARSE, '打开聊天失败：服务器未返回会话');
    }
    const lobby = parseLobby(data, myHandle);
    if (lobby.id.length === 0) {
      throw new RsiError(RsiErrorKind.PARSE, '打开聊天失败：会话无 ID');
    }
    return lobby;
  }

  async fetchHistory(lobbyId: string, beforeMessageId: string): Promise<ChatMessage[]> {
    const payload: Record<string, Object> = {
      'lobby_id': lobbyId,
      'timeframe': 'before',
      'size': 50
    };
    if (beforeMessageId.length > 0) {
      payload['message_id'] = beforeMessageId;
    }
    const body = await this.post('api/spectrum/message/history', payload, '聊天记录');
    return parseHistory(body);
  }

  /**
   * 真发送：POST message/create，success=1 才返回（服务器确认），
   * 否则抛 msg/code 原文。返回服务器回带的消息（data 为消息对象时），无则 undefined，
   * 调用方随后拉 history 对账显示，不做本地乐观假消息。
   */
  async sendMessage(lobbyId: string, textRaw: string): Promise<ChatMessage | undefined> {
    const text = textRaw.trim();
    if (text.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '消息不能为空');
    }
    if (lobbyId.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '会话无效，无法发送');
    }
    const payload = buildSendPayload(lobbyId, text, sendKey(Date.now()));
    const body = await this.post('api/spectrum/message/create', payload, '发送消息');
    const root = parseRoot(body, '发送消息');
    const data = root['data'];
    if (data !== undefined && data !== null && typeof data === 'object' &&
      !Array.isArray(data)) {
      const msg = parseMessage(data);
      if (msg.id.length > 0) {
        return msg;
      }
    }
    return undefined;
  }
}
