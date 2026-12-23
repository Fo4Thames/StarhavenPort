/**
 * 汉化加载器：
 * 1) item_names.json（9462 键，游戏内物品名）随包打包 rawfile，异步加载建小写索引。
 *    查表规则照原版 game_item_translation.dart（报告 5.1）。
 * 2) 标题翻译表（机库/图鉴标题）：完整数据不在原仓库、不用作者更新服务器，
 *    数据来源未定——只留接口与 TODO，未命中回退英文（报告 5.2/6.7）。
 */
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

export class ItemNames {
  private index: Map<string, string> = new Map<string, string>();
  /** 舰船英文名(小写/下划线形) → 中文名：从涂装条目提取
   * （item_NameSyulen_Paint_* = "速伦 xxx涂装"，首词即船名；实测约 101 艘） */
  private shipHints: Map<string, string> = new Map<string, string>();
  loaded: boolean = false;

  /**
   * 从 rawfile 异步加载。
   * TODO(DevEco): 核对 resourceManager.getRawFileContent 签名
   * （context.resourceManager.getRawFileContent('item_names.json') → Promise<Uint8Array>）。
   */
  async load(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return;
    }
    const bytes = await context.resourceManager.getRawFileContent('item_names.json');
    const text = util.TextDecoder.create('utf-8').decodeToString(bytes);
    const table = JSON.parse(text) as Record<string, string>;
    for (const key of Object.keys(table)) {
      const value = table[key] ?? '';
      if (value.length > 0) {
        this.index.set(key.toLowerCase(), value);
        const m = key.match(new RegExp('^item_Name(.+?)_Paint_'));
        if (m !== null) {
          const first = value.split(' ')[0];
          if (new RegExp('[\\u4e00-\\u9fff]').test(first) &&
            !this.shipHints.has(m[1].toLowerCase())) {
            this.shipHints.set(m[1].toLowerCase(), first);
          }
        }
      }
    }
    this.loaded = true;
  }

  get size(): number {
    return this.index.size;
  }

  /**
   * className → 中文名：剥 _SCItem 后缀，两种前缀都试，未命中回退原名。
   * 键形：item_Name{className} / item_Name_{className}（报告 5.1）
   */
  translateItem(className: string): string {
    let name = className;
    if (name.endsWith('_SCItem')) {
      name = name.substring(0, name.length - '_SCItem'.length);
    }
    const candidates: string[] = [
      ('item_Name' + name).toLowerCase(),
      ('item_Name_' + name).toLowerCase(),
      name.toLowerCase()
    ];
    for (const c of candidates) {
      const hit = this.index.get(c);
      if (hit !== undefined) {
        return hit;
      }
    }
    return className;
  }

  /** 英文船名 → 中文（提示表），未命中回退原名 */
  translateShipName(name: string): string {
    const hit = this.shipHints.get(name.toLowerCase().replace(new RegExp(' ', 'g'), '_')) ??
      this.shipHints.get(name.toLowerCase());
    return hit ?? name;
  }

  /**
   * 机库 pledge 标题汉化：标题翻译表完整数据不在原仓库（见 TitleTranslation），
   * 先用 item_names 船名提示 + 常见词组替换拼中文，未译部分保留英文。
   * 例：Package - Syulen IAE Starter Pack → 速伦 IAE 新手包
   */
  translateHangarTitle(title: string): string {
    let t = title;
    const phrases: string[][] = [
      ['Best in Show Winner Reward', '展会最佳奖励'],
      ['Starter Pack', '新手包'],
      ['Game Package', '游戏包'],
      ['Package - ', ''],
      ['Package', '游戏包'],
      ['Star Citizen Digital Download', '星际公民数字版'],
      ['Squadron 42 Digital Download', '《42中队》数字版'],
      ['Lifetime Insurance', '终身保险（LTI）'],
      ['Self-Land Hangar', '个人陆地机库'],
      ['Digital Download', '数字版'],
      ['Pennant', '三角旗'],
      ['Upgrade', '升级'],
      ['Paint', '涂装'],
      ['Armor', '装甲'],
      ['Jacket', '夹克'],
      ['Reward', '奖励']
    ];
    for (const pair of phrases) {
      t = t.split(pair[0]).join(pair[1]);
    }
    // 逐词替换船名（多词船名先试两词组合）
    const words = t.split(' ');
    const out: string[] = [];
    for (let i = 0; i < words.length; i++) {
      if (i + 1 < words.length) {
        const two = this.translateShipName(words[i] + ' ' + words[i + 1]);
        if (two !== words[i] + ' ' + words[i + 1]) {
          out.push(two);
          i++;
          continue;
        }
      }
      out.push(this.translateShipName(words[i]));
    }
    return out.join(' ').replace(new RegExp('\\s+', 'g'), ' ').trim();
  }

  /** 机库“包含/另含”展示清洗：兼容旧缓存 # 分隔与 {$title} 模板残留。 */
  translateContains(raw: string): string {
    const out: string[] = [];
    const seen = new Set<string>();
    for (const part of raw.split(new RegExp('[#、\n;；|]+'))) {
      const cleaned = part
        .replace(new RegExp('<[^>]*>', 'g'), ' ')
        .replace(new RegExp('&amp;', 'g'), '&')
        .replace(new RegExp('\\{\\{[^}]*\\}\\}', 'g'), ' ')
        .replace(new RegExp('\\$\\{[^}]*\\}', 'g'), ' ')
        .replace(new RegExp('\\{\\$?[A-Za-z_][A-Za-z0-9_.-]*\\}', 'g'), ' ')
        .replace(new RegExp('%[A-Za-z_][A-Za-z0-9_.-]*%', 'g'), ' ')
        .replace(new RegExp('\\s+', 'g'), ' ')
        .replace(new RegExp('^[#、,，;；|\\-–—:：\\s]+'), '')
        .replace(new RegExp('[#、,，;；|\\-–—:：\\s]+$'), '')
        .trim();
      if (cleaned.length === 0) {
        continue;
      }
      const translated = this.translateContainsPart(cleaned);
      const key = translated.toLowerCase();
      if (translated.length === 0 || seen.has(key)) {
        continue;
      }
      seen.add(key);
      out.push(translated);
    }
    return out.join('、');
  }

  private translateContainsPart(part: string): string {
    const lower = part.toLowerCase();
    const exact: Record<string, string> = {
      'star citizen digital download': '星际公民数字版',
      'squadron 42 digital download': '《42中队》数字版',
      'lifetime insurance': '终身保险（LTI）',
      'self-land hangar': '个人陆地机库',
      'self land hangar': '个人陆地机库',
      'aeroview hangar': 'Aeroview 机库',
      'revel & york hangar': 'Revel & York 机库',
      'vfg industrial hangar': 'VFG 工业机库',
      'digital download': '数字版',
      'game package': '游戏包',
      'starter pack': '新手包'
    };
    const hit = exact[lower];
    if (hit !== undefined) {
      return hit;
    }
    const money = part.match(new RegExp('^Starting Money:\\s*([0-9,]+)\\s*UEC$', 'i'));
    if (money !== null) {
      return '初始资金 ' + money[1] + ' UEC';
    }
    const insurance = part.match(new RegExp('^(\\d+)\\s*(Month|Months|Year|Years)\\s+Insurance$', 'i'));
    if (insurance !== null) {
      const unit = insurance[2].toLowerCase().startsWith('year') ? '年' : '个月';
      return insurance[1] + unit + '保险';
    }
    return this.translateHangarTitle(part);
  }
}

/**
 * 标题翻译（机库 pledge 名 / 图鉴标题）。
 * TODO(数据来源): 完整快照取得方式未定（问作者要快照或自建表）；
 * 定版前只做归一化 + 精确匹配接口，未命中回退英文，不连作者服务器、
 * 不回传未译文本。
 */
export class TitleTranslation {
  private table: Map<string, string> = new Map<string, string>();

  /** 注入离线表（数据来源定版后由打包 JSON 加载） */
  setTable(table: Record<string, string>): void {
    this.table.clear();
    for (const key of Object.keys(table)) {
      this.table.set(this.normalize(key), table[key] ?? '');
    }
  }

  private normalize(s: string): string {
    return s.replace(new RegExp('[“”]', 'g'), '"').replace(new RegExp('\\*', 'g'), '').replace(new RegExp('\\s+', 'g'), ' ').trim();
  }

  translateTitle(title: string): string {
    const hit = this.table.get(this.normalize(title));
    if (hit !== undefined) {
      return hit;
    }
    // 按 " - " 切分逐段翻译（照原版同步版规则简化）
    if (title.indexOf(' - ') >= 0) {
      return title.split(' - ')
        .map((seg: string) => this.table.get(this.normalize(seg)) ?? seg)
        .join(' - ');
    }
    return title;
  }
}
