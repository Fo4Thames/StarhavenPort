/**
 * 服务卡片扩展能力：机库价值/信用点读个人页概览真实缓存
 * （cacheDir 下 profile_overview*.json 取最新一份，多账号分文件兼容），
 * 服务器状态实时拉 RSI 官方状态页解析。无缓存明示登录后显示，不编造。
 * TODO(真机): FormExtensionAbility context.cacheDir 与 fs.listFileSync 形状核对。
 */
import { FormExtensionAbility, formBindingData, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';
import { WidgetData, emptyWidgetData, parseServerStatus, parseWidgetCache, widgetDataRecord }
  from './WidgetData';

export default class XingBoGangFormAbility extends FormExtensionAbility {
  private readCacheData(): WidgetData {
    try {
      const dir: string = this.context.cacheDir;
      const names: string[] = fs.listFileSync(dir);
      let bestPath: string = '';
      let bestTime: number = 0;
      for (const name of names) {
        if (name.startsWith('profile_overview') && name.endsWith('.json')) {
          const p: string = dir + '/' + name;
          const stat: fs.Stat = fs.statSync(p);
          if (stat.mtime > bestTime) { bestTime = stat.mtime; bestPath = p; }
        }
      }
      if (bestPath.length === 0) { return emptyWidgetData(); }
      const stat: fs.Stat = fs.statSync(bestPath);
      if (stat.size <= 0 || stat.size > 1024 * 1024) { return emptyWidgetData(); }
      const file: fs.File = fs.openSync(bestPath, fs.OpenMode.READ_ONLY);
      try {
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        fs.readSync(file.fd, buffer);
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        const raw: string = decoder.decodeToString(new Uint8Array(buffer));
        const data: WidgetData | undefined = parseWidgetCache(raw, Date.now());
        return data !== undefined ? data : emptyWidgetData();
      } finally { fs.closeSync(file); }
    } catch (e) {
      console.error('widget cache read failed');
      return emptyWidgetData();
    }
  }

  private async refresh(formId: string): Promise<void> {
    const data: WidgetData = this.readCacheData();
    try {
      const req: http.HttpRequest = http.createHttp();
      const resp: http.HttpResponse = await req.request(
        'https://status.robertsspaceindustries.com/',
        { method: http.RequestMethod.GET, connectTimeout: 8000, readTimeout: 8000 });
      req.destroy();
      if (resp.responseCode === 200 && typeof resp.result === 'string') {
        data.serverStatusText = parseServerStatus(resp.result as string);
        data.serverOk = data.serverStatusText === '服务器正常';
      } else {
        data.serverStatusText = '服务器状态未知';
      }
    } catch (e) {
      data.serverStatusText = '服务器状态未知';
    }
    try {
      await formProvider.updateForm(formId,
        formBindingData.createFormBindingData(widgetDataRecord(data)));
    } catch (e) {
      console.error('widget updateForm failed');
    }
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = want.parameters?.['ohos.extra.param.key.form_identity'] as string ?? '';
    if (formId.length > 0) { this.refresh(formId); }
    return formBindingData.createFormBindingData(widgetDataRecord(this.readCacheData()));
  }

  onUpdateForm(formId: string): void {
    this.refresh(formId);
  }
}
