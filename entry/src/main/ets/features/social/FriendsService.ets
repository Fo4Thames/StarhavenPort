/**
 * 好友社交（Spectrum）：照原版 api_service.dart 的 spectrum 段。
 * 列表+请求：POST api/spectrum/auth/identify -> data.friends / data.friend_requests
 * 搜索：POST api/spectrum/search/member/autocomplete {community_id:null,text,ignore_self:true}
 * 添加/接受/拒绝/取消：api/spectrum/friend-request/{create,accept,decline,cancel}
 * 删除：api/spectrum/friend/remove；自己状态：api/spectrum/member/presence/setStatus
 * 全部网页线 JSON（Cookie+CSRF），success=1 才算成功，失败抛服务器 msg/code 原文。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';

export interface SpectrumFriend {
  id: string;
  displayName: string;
  nickname: string;
  avatar: string;
  signature: string;
  presenceStatus: string; // online/playing/away/dnd/do_not_disturb/offline/invisible/''（未知按离线）
  presenceInfo: string;
}

export interface SpectrumFriendRequest {
  id: string;
  direction: string; // received=收到 / sent=发出 / unknown=无法判定（handle 未知）
  other: SpectrumFriend;
}

export interface FriendsData {
  friends: SpectrumFriend[];
  requests: SpectrumFriendRequest[];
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

export function presenceLabel(status: string): string {
  switch (status) {
    case 'online': return '在线';
    case 'playing': return '游戏中';
    case 'away': return '离开';
    case 'dnd':
    case 'do_not_disturb': return '勿扰';
    case 'invisible': return '隐身';
    default: return '离线';
  }
}

export function presenceRank(status: string): number {
  switch (status) {
    case 'playing': return 0;
    case 'online': return 1;
    case 'away': return 2;
    case 'dnd':
    case 'do_not_disturb': return 3;
    default: return 4;
  }
}

export function parseFriend(raw: Object): SpectrumFriend {
  const m = obj(raw);
  const presence = obj(m['presence']);
  let avatar = str(m['avatar']);
  if (avatar.startsWith('//')) {
    avatar = 'https:' + avatar;
  } else if (avatar.startsWith('/')) {
    avatar = 'https://robertsspaceindustries.com' + avatar;
  }
  return {
    id: str(m['id']),
    displayName: str(m['displayname']),
    nickname: str(m['nickname']),
    avatar: avatar,
    signature: str(m['signature']),
    presenceStatus: str(presence['status']),
    presenceInfo: str(presence['info'])
  };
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

export function parseIdentify(body: string, myHandle: string): FriendsData {
  const root = parseRoot(body, '好友列表');
  const data = obj(root['data']);
  const friends: SpectrumFriend[] = [];
  for (const raw of arr(data['friends'])) {
    const f = parseFriend(raw);
    if (f.id.length > 0) {
      friends.push(f);
    }
  }
  friends.sort((a: SpectrumFriend, b: SpectrumFriend) => {
    const r = presenceRank(a.presenceStatus) - presenceRank(b.presenceStatus);
    return r !== 0 ? r : a.displayName.localeCompare(b.displayName);
  });
  const requests: SpectrumFriendRequest[] = [];
  for (const raw of arr(data['friend_requests'])) {
    const req = obj(raw);
    const members: SpectrumFriend[] = [];
    for (const mRaw of arr(req['members'])) {
      members.push(parseFriend(mRaw));
    }
    if (members.length === 0 || str(req['id']).length === 0) {
      continue;
    }
    // 对方 = members 里不是自己的那个（照原版 friend_request_modal 语义）
    let other: SpectrumFriend = members[0];
    let myId = '';
    for (const m of members) {
      if (myHandle.length > 0 && m.nickname === myHandle) {
        myId = m.id;
      } else {
        other = m;
      }
    }
    let direction = 'unknown';
    if (myId.length > 0) {
      direction = str(req['requesting_member_id']) === myId ? 'sent' : 'received';
    }
    requests.push({ id: str(req['id']), direction: direction, other: other });
  }
  return { friends: friends, requests: requests };
}

export function parseSearchMembers(body: string): SpectrumFriend[] {
  const root = parseRoot(body, '搜索成员');
  const out: SpectrumFriend[] = [];
  for (const raw of arr(obj(root['data'])['members'])) {
    const f = parseFriend(raw);
    if (f.id.length > 0) {
      out.push(f);
    }
  }
  return out;
}

export class FriendsService {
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

  async fetchFriends(myHandle: string): Promise<FriendsData> {
    const body = await this.post('api/spectrum/auth/identify', {}, '好友列表');
    return parseIdentify(body, myHandle);
  }

  async searchMembers(textRaw: string): Promise<SpectrumFriend[]> {
    const text = textRaw.trim();
    if (text.length === 0) {
      throw new RsiError(RsiErrorKind.UNKNOWN, '请输入要搜索的玩家名');
    }
    // 原版带 community_id:null，ArkTS Record 值不能为 null，省略该字段等价
    const payload: Record<string, Object> = { 'text': text, 'ignore_self': true };
    const body = await this.post('api/spectrum/search/member/autocomplete', payload, '搜索成员');
    return parseSearchMembers(body);
  }

  async addFriend(memberId: string): Promise<void> {
    const body = await this.post('api/spectrum/friend-request/create',
      { 'member_id': memberId }, '发送好友请求');
    parseRoot(body, '发送好友请求');
  }

  async acceptRequest(requestId: string): Promise<void> {
    const body = await this.post('api/spectrum/friend-request/accept',
      { 'request_id': requestId }, '接受好友请求');
    parseRoot(body, '接受好友请求');
  }

  async declineRequest(requestId: string): Promise<void> {
    const body = await this.post('api/spectrum/friend-request/decline',
      { 'request_id': requestId }, '拒绝好友请求');
    parseRoot(body, '拒绝好友请求');
  }

  async cancelRequest(requestId: string): Promise<void> {
    const body = await this.post('api/spectrum/friend-request/cancel',
      { 'request_id': requestId }, '取消好友请求');
    parseRoot(body, '取消好友请求');
  }

  async removeFriend(memberId: string): Promise<void> {
    const body = await this.post('api/spectrum/friend/remove',
      { 'member_id': memberId }, '删除好友');
    parseRoot(body, '删除好友');
  }

  async setPresence(status: string): Promise<void> {
    const body = await this.post('api/spectrum/member/presence/setStatus',
      { 'status': status }, '设置在线状态');
    parseRoot(body, '设置在线状态');
  }
}
