/**
 * 界面偏好：显示刷新按钮（对齐原版设置项）。
 * 开=机库和商店页面显示刷新按钮，关=隐藏。默认开（保持现有手动刷新入口，
 * 本应用暂无下拉刷新，默认隐藏会让用户无处手动刷新）。
 * 持久化到 filesDir（非 cacheDir），并同步 AppStorage('showRefreshButton')，
 * 机库/商店页 @StorageLink 订阅，切换即时显隐、无需重启。
 */
import { common } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';

/** 归一化持久化值（纯函数，mock 同逻辑）：只有明确 false 才隐藏，其余默认显示 */
export function normalizeShowRefreshButton(raw: Object | undefined): boolean {
  return raw !== false;
}

/** 设置卡副标题（纯函数，mock 同逻辑）：随开关状态变，与原版文案一致 */
export function refreshButtonSubtitle(show: boolean): string {
  return show ? '机库和商店页面显示刷新按钮' : '隐藏机库和商店页面的刷新按钮';
}

export class UiPrefs {
  showRefreshButton: boolean = true;
  showSplash: boolean = true;
  defaultCity: string = 'lorville';
  myPresence: string = '';
  firstFlightDone: string = '';
  private filePath: string = '';

  /** 启动同步初始化：读持久化选择并写入 AppStorage（须在页面构建前） */
  init(context: common.UIAbilityContext): void {
    this.filePath = context.filesDir + '/ui_prefs.json';
    const rec: Record<string, Object> | undefined = this.readRecord();
    this.showRefreshButton = normalizeShowRefreshButton(rec ? rec['showRefreshButton'] : undefined);
    this.showSplash = rec !== undefined && rec['showSplash'] === true;
    AppStorage.setOrCreate('showRefreshButton', this.showRefreshButton);
    const dc: Object | undefined = rec ? rec['defaultCity'] : undefined;
    if (typeof dc === 'string' && dc.length > 0) { this.defaultCity = dc; }
    AppStorage.setOrCreate('showSplash', this.showSplash);
    const mp: Object | undefined = rec ? rec['myPresence'] : undefined;
    if (typeof mp === 'string') { this.myPresence = mp; }
    AppStorage.setOrCreate('defaultCity', this.defaultCity);
    const ff: Object | undefined = rec ? rec['firstFlightDone'] : undefined;
    if (typeof ff === 'string') { this.firstFlightDone = ff; }
    AppStorage.setOrCreate('myPresence', this.myPresence);
    AppStorage.setOrCreate('firstFlightDone', this.firstFlightDone);
  }

  /** 用户切换：持久化 + AppStorage 即时通知机库/商店页显隐 */
  setShowRefreshButton(show: boolean): void {
    this.showRefreshButton = show;
    AppStorage.setOrCreate('showRefreshButton', show);
    this.writeRaw();
  }
  setFirstFlightDone(v: string): void {
    this.firstFlightDone = v;
    AppStorage.setOrCreate('firstFlightDone', v);
    this.writeRaw();
  }
  setMyPresence(v: string): void {
    this.myPresence = v;
    AppStorage.setOrCreate('myPresence', v);
    this.writeRaw();
  }
  setDefaultCity(city: string): void {
    this.defaultCity = city;
    AppStorage.setOrCreate('defaultCity', city);
    this.writeRaw();
  }
  setShowSplash(show: boolean): void {
    this.showSplash = show;
    AppStorage.setOrCreate('showSplash', show);
    this.writeRaw();
  }

  private readRecord(): Record<string, Object> | undefined {
    if (this.filePath.length === 0) { return undefined; }
    try {
      if (!fs.accessSync(this.filePath)) { return undefined; }
      const stat: fs.Stat = fs.statSync(this.filePath);
      if (stat.size <= 0 || stat.size > 4096) { return undefined; }
      const file: fs.File = fs.openSync(this.filePath, fs.OpenMode.READ_ONLY);
      try {
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        fs.readSync(file.fd, buffer);
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        const parsed: Object = JSON.parse(decoder.decodeToString(new Uint8Array(buffer))) as Object;
        return parsed as Record<string, Object>;
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('ui prefs read failed');
      return undefined;
    }
  }

  private writeRaw(): void {
    if (this.filePath.length === 0) { return; }
    try {
      const file: fs.File = fs.openSync(this.filePath,
        fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify({ 'showRefreshButton': this.showRefreshButton, 'showSplash': this.showSplash, 'defaultCity': this.defaultCity, 'myPresence': this.myPresence, 'firstFlightDone': this.firstFlightDone }));
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('ui prefs write failed');
    }
  }
}
