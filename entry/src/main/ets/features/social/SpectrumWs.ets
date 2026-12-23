/**
 * Spectrum 实时推送（WebSocket）：照原版 spectrum_ws_service.dart。
 * identify 拿 spectrum_token + broadcast 订阅键，wss 连 /ws/spectrum，
 * 订阅 broadcast，30 秒心跳发 '8'，断线指数退避重连。
 * 事件只作「有新动态」信号，内容仍拉 history 对账，不解析推送正文。
 */
import { webSocket } from '@kit.NetworkKit';
import { MessagesService } from './MessagesService';

export class SpectrumWs {
  private messages: MessagesService;
  private ws: webSocket.WebSocket | undefined = undefined;
  private connected: boolean = false;
  private connecting: boolean = false;
  private shouldReconnect: boolean = false;
  private attempts: number = 0;
  private heartbeat: number = -1;
  private reconnectTimer: number = -1;
  private onEvent: (() => void) | undefined = undefined;

  constructor(messages: MessagesService) {
    this.messages = messages;
  }

  start(onEvent: () => void): void {
    this.onEvent = onEvent;
    this.shouldReconnect = true;
    this.connect();
  }

  stop(): void {
    this.shouldReconnect = false;
    this.onEvent = undefined;
    if (this.heartbeat >= 0) { clearInterval(this.heartbeat); this.heartbeat = -1; }
    if (this.reconnectTimer >= 0) { clearTimeout(this.reconnectTimer); this.reconnectTimer = -1; }
    if (this.ws !== undefined) {
      try { this.ws.close(); } catch (e) { /* ignore */ }
      this.ws = undefined;
    }
    this.connected = false;
    this.connecting = false;
  }

  private async connect(): Promise<void> {
    if (this.connected || this.connecting) { return; }
    this.connecting = true;
    try {
      const auth = await this.messages.fetchWsAuth();
      if (auth.token.length === 0) {
        this.connecting = false;
        this.scheduleReconnect();
        return;
      }
      const ws = webSocket.createWebSocket();
      this.ws = ws;
      ws.on('open', () => {
        this.connected = true;
        this.connecting = false;
        this.attempts = 0;
        if (auth.broadcast.length > 0) {
          const sub: Record<string, Object> = {
            'type': 'subscribe',
            'subscription_keys': [auth.broadcast],
            'subscription_scope': 'content'
          };
          ws.send(JSON.stringify(sub));
        }
        if (this.heartbeat >= 0) { clearInterval(this.heartbeat); }
        this.heartbeat = setInterval(() => {
          try { ws.send('8'); } catch (e) { /* ignore */ }
        }, 30000);
      });
      ws.on('message', (err: Object, value: string | ArrayBuffer) => {
        if (typeof value !== 'string') { return; }
        const t = value.trim();
        if (t === '1' || t.length === 0) { return; }
        if (this.onEvent !== undefined) { this.onEvent(); }
      });
      ws.on('close', () => {
        this.connected = false;
        this.connecting = false;
        this.ws = undefined;
        if (this.heartbeat >= 0) { clearInterval(this.heartbeat); this.heartbeat = -1; }
        this.scheduleReconnect();
      });
      ws.on('error', () => {
        this.connected = false;
        this.connecting = false;
      });
      ws.connect('wss://robertsspaceindustries.com/ws/spectrum?token=' +
        encodeURIComponent(auth.token), (err: Object, value: boolean) => {
        if (!value) {
          this.connecting = false;
          this.scheduleReconnect();
        }
      });
    } catch (e) {
      this.connecting = false;
      this.scheduleReconnect();
    }
  }

  private scheduleReconnect(): void {
    if (!this.shouldReconnect) { return; }
    if (this.reconnectTimer >= 0) { clearTimeout(this.reconnectTimer); }
    let delay = 1000;
    for (let i = 0; i < this.attempts && delay < 30000; i++) { delay = delay * 2; }
    if (delay > 30000) { delay = 30000; }
    this.attempts++;
    this.reconnectTimer = setTimeout(() => { this.connect(); }, delay);
  }
}
