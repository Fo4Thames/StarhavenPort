/**
 * 外观设置：跟随系统 / 白天 / 黑夜。
 * 真正切换走 ApplicationContext.setColorMode（API 11+）：
 * NOT_SET=跟随系统（系统深浅色变化自动加载 dark/ 资源并回调 onConfigurationUpdate），
 * LIGHT=强制白天，DARK=强制黑夜。选择持久化到 filesDir（非 cacheDir，不会被系统清缓存清掉），
 * 启动时同步读出并在 loadContent 前应用，避免先闪默认模式再切换。
 */
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';

export const APPEARANCE_SYSTEM: string = 'system';
export const APPEARANCE_LIGHT: string = 'light';
export const APPEARANCE_DARK: string = 'dark';

/** 归一化持久化值（纯函数，mock 同逻辑）：非法/空一律跟随系统 */
export function normalizeAppearance(raw: string): string {
  const v: string = raw.trim();
  if (v === APPEARANCE_LIGHT || v === APPEARANCE_DARK) {
    return v;
  }
  return APPEARANCE_SYSTEM;
}

/** 外观选择 → 系统 ColorMode（纯函数，mock 同逻辑） */
export function appearanceColorMode(mode: string): ConfigurationConstant.ColorMode {
  if (mode === APPEARANCE_LIGHT) {
    return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
  }
  if (mode === APPEARANCE_DARK) {
    return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }
  return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
}

/**
 * 应用实际是否黑夜（纯函数，mock 同逻辑）：强制白天/黑夜以选择为准，
 * 跟随系统才看系统色。状态栏图标色必须按这个算——按 context.config（系统色）
 * 算会在强制模式与系统不一致时反色（黑夜黑字、白天白字看不清）。
 */
export function effectiveDark(mode: string, systemDark: boolean): boolean {
  if (mode === APPEARANCE_DARK) { return true; }
  if (mode === APPEARANCE_LIGHT) { return false; }
  return systemDark;
}

/** 状态栏/导航栏图标色（纯函数，mock 同逻辑）：黑夜白字、白天黑字 */
export function systemBarContentColor(dark: boolean): string {
  return dark ? '#FFFFFF' : '#1A1C1E';
}

export function appearanceLabel(mode: string): string {
  if (mode === APPEARANCE_LIGHT) { return '白天'; }
  if (mode === APPEARANCE_DARK) { return '黑夜'; }
  return '跟随系统';
}

export class AppearanceSettings {
  mode: string = APPEARANCE_SYSTEM;
  private filePath: string = '';

  /** 启动同步初始化：读持久化选择并立即应用（须在 loadContent 前调用） */
  init(context: common.UIAbilityContext): void {
    this.filePath = context.filesDir + '/appearance.json';
    this.mode = normalizeAppearance(this.readRaw());
    this.apply(context);
  }

  /** 用户切换：持久化 + 即时应用到整个应用 */
  setMode(context: common.UIAbilityContext, mode: string): void {
    this.mode = normalizeAppearance(mode);
    this.writeRaw(this.mode);
    this.apply(context);
  }

  private apply(context: common.UIAbilityContext): void {
    try {
      context.getApplicationContext().setColorMode(appearanceColorMode(this.mode));
    } catch (e) {
      console.error('setColorMode failed: ' + JSON.stringify(e));
    }
    // isDark 按实际外观立即定（跟随系统读当前系统色，之后系统变化由回调校正）
    const systemDark: boolean = context.config.colorMode ===
      ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('isDark', effectiveDark(this.mode, systemDark));
  }

  private readRaw(): string {
    if (this.filePath.length === 0) { return ''; }
    try {
      if (!fs.accessSync(this.filePath)) { return ''; }
      const stat: fs.Stat = fs.statSync(this.filePath);
      if (stat.size <= 0 || stat.size > 4096) { return ''; }
      const file: fs.File = fs.openSync(this.filePath, fs.OpenMode.READ_ONLY);
      try {
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        fs.readSync(file.fd, buffer);
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        const parsed: Object = JSON.parse(decoder.decodeToString(new Uint8Array(buffer))) as Object;
        const rec: Record<string, Object> = parsed as Record<string, Object>;
        const v: Object | undefined = rec['appearance'];
        return typeof v === 'string' ? v : '';
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('appearance read failed');
      return '';
    }
  }

  private writeRaw(mode: string): void {
    if (this.filePath.length === 0) { return; }
    try {
      const file: fs.File = fs.openSync(this.filePath,
        fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify({ 'appearance': mode }));
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('appearance write failed');
    }
  }
}
