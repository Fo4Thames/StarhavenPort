/**
 * 机库 HTML 解析原型：字符串锚点 + 正则（ArkTS 无官方 DOM 解析器，报告 7.2）。
 * 选择器语义照原版 hangar_parser.dart（报告第 3 节）逐项对应：
 *   .list-items .row / .js-pledge-id / .js-pledge-value / div.image style /
 *   .js-pledge-name / .availability / .date-col / .js-gift(-v2) / .js-reclaim /
 *   .js-apply-upgrade / .js-upgrade-data / .title / .with-images .item
 * 与原版差异：单条容错跳过并计数，不整页抛错。
 * TODO(真机): 用真实 pledges 页面 HTML 校准锚点（属性顺序/引号/嵌套层级）。
 */
import { HangarItem, HangarSubItem, HangarParseResult } from '../../models/Models';

/** HTML 实体粗解码（标题/属性值常见实体） */
export function decodeEntities(s: string): string {
  return s.replace(new RegExp('&amp;', 'g'), '&')
    .replace(new RegExp('&lt;', 'g'), '<')
    .replace(new RegExp('&gt;', 'g'), '>')
    .replace(new RegExp('&quot;', 'g'), '"')
    .replace(new RegExp('&#0?39;', 'g'), "'")
    .replace(new RegExp('&nbsp;', 'g'), ' ');
}

function stripTags(s: string): string {
  return decodeEntities(s.replace(new RegExp('<[^>]*>', 'g'), ' ')).replace(new RegExp('\\s+', 'g'), ' ').trim();
}

/** 清掉 RSI 页面模板残留，如 {$title}、${title}、{{title}}、%title%。 */
export function cleanHangarText(raw: string): string {
  return stripTags(raw)
    .replace(new RegExp('\\{\\{[^}]*\\}\\}', 'g'), ' ')
    .replace(new RegExp('\\$\\{[^}]*\\}', 'g'), ' ')
    .replace(new RegExp('\\{\\$?[A-Za-z_][A-Za-z0-9_.-]*\\}', 'g'), ' ')
    .replace(new RegExp('%[A-Za-z_][A-Za-z0-9_.-]*%', 'g'), ' ')
    .replace(new RegExp('\\s+', 'g'), ' ')
    .replace(new RegExp('^[#、,，;；|\\-–—:：\\s]+'), '')
    .replace(new RegExp('[#、,，;；|\\-–—:：\\s]+$'), '')
    .trim();
}

/** 包含项清洗：拆分隔符、过滤模板占位/空项、去重，统一顿号展示。 */
export function cleanContainsText(raw: string): string {
  const out: string[] = [];
  const seen = new Set<string>();
  for (const part of raw.split(new RegExp('[#、\\n;；|]+'))) {
    const cleaned = cleanHangarText(part);
    const key = cleaned.toLowerCase();
    if (cleaned.length === 0 || seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(cleaned);
  }
  return out.join('、');
}

/** 取 class 含 cls 的标签的 value 属性（input 隐藏字段）。
 * 真机校准（2026-12-22 四条全失败后放宽）：属性顺序任意、单/双引号、
 * value/data-value 两种属性名都认；先定位含 cls 的标签，再在标签内取属性，
 * 避免旧正则 class...value 顺序写死导致整行被判失败。 */
function attrOf(tag: string, attr: string): string {
  // 引号配对取属性：style="background-image:url('/media/x.jpg')" 内含单引号，
  // 旧写法 [^"']* 会在 url(' 处截断，子项图全丢。先双引号、再单引号。
  const dq = tag.match(new RegExp(attr + '\\s*=\\s*"([^"]*)"'));
  if (dq !== null) {
    return decodeEntities(dq[1]);
  }
  const sq = tag.match(new RegExp(attr + "\\s*=\\s*'([^']*)'"));
  return sq !== null ? decodeEntities(sq[1]) : '';
}

function tagWithClass(rowHtml: string, cls: string): string {
  let pos = rowHtml.indexOf(cls);
  while (pos >= 0) {
    const tagStart = rowHtml.lastIndexOf('<', pos);
    const tagEnd = rowHtml.indexOf('>', pos);
    if (tagStart >= 0 && tagEnd > pos) {
      const tag = rowHtml.substring(tagStart, tagEnd + 1);
      if (tag.indexOf('class') >= 0) {
        return tag;
      }
    }
    pos = rowHtml.indexOf(cls, pos + cls.length);
  }
  return '';
}

function valueByClass(rowHtml: string, cls: string): string {
  const tag = tagWithClass(rowHtml, cls);
  if (tag.length === 0) {
    return '';
  }
  const v = attrOf(tag, 'value');
  return v.length > 0 ? v : attrOf(tag, 'data-value');
}

function classTokens(tag: string): string[] {
  const cls = attrOf(tag, 'class');
  return cls.length === 0 ? [] : cls.split(new RegExp('\\s+'));
}

function tagHasClassToken(tag: string, cls: string): boolean {
  return classTokens(tag).indexOf(cls) >= 0;
}

/** 所有 class token 精确含 cls 的开标签位置（对齐 DOM querySelector('.cls')，
 * 不把 items-col / item-title 误认成 item / title）。 */
function openingTagStartsWithClass(html: string, cls: string): number[] {
  const starts: number[] = [];
  const re = new RegExp('<[A-Za-z][^>]*>', 'g');
  let m = re.exec(html);
  while (m !== null) {
    if (tagHasClassToken(m[0], cls)) {
      starts.push(m.index);
    }
    m = re.exec(html);
  }
  return starts;
}

function openingTagAt(html: string, start: number): string {
  const end = html.indexOf('>', start);
  return end >= start ? html.substring(start, end + 1) : '';
}

/** 取 class token 精确含 cls 的元素文本（粗略：到下一个闭合标签） */
function textByClass(rowHtml: string, cls: string): string {
  const starts = openingTagStartsWithClass(rowHtml, cls);
  if (starts.length === 0) {
    return '';
  }
  const tag = openingTagAt(rowHtml, starts[0]);
  const contentStart = starts[0] + tag.length;
  const closeIdx = rowHtml.indexOf('</', contentStart);
  return closeIdx >= contentStart ? stripTags(rowHtml.substring(contentStart, closeIdx)) : '';
}

function allTextsByClass(rowHtml: string, cls: string): string[] {
  const out: string[] = [];
  for (const start of openingTagStartsWithClass(rowHtml, cls)) {
    const tag = openingTagAt(rowHtml, start);
    const contentStart = start + tag.length;
    const closeIdx = rowHtml.indexOf('</', contentStart);
    if (closeIdx >= contentStart) {
      const text = cleanHangarText(rowHtml.substring(contentStart, closeIdx));
      if (text.length > 0 && out.indexOf(text) < 0) {
        out.push(text);
      }
    }
  }
  return out;
}

function hasClass(rowHtml: string, cls: string): boolean {
  return tagWithClass(rowHtml, cls).length > 0;
}

/** RSI 图片 URL 归一：实体、协议相对、站内相对路径都转绝对 URL。 */
export function normalizeHangarImageUrl(raw: string): string {
  let url = decodeEntities(raw).trim()
    .replace(new RegExp('^[\\\'"]+'), '')
    .replace(new RegExp('[\\\'"]+$'), '')
    .trim();
  if (url.length === 0 || url.startsWith('data:')) {
    return '';
  }
  if (url.startsWith('//')) {
    url = 'https:' + url;
  } else if (url.startsWith('/')) {
    url = 'https://robertsspaceindustries.com' + url;
  } else if (!url.startsWith('http://') && !url.startsWith('https://')) {
    url = 'https://robertsspaceindustries.com/' + url.replace(new RegExp('^\\./'), '');
  }
  return url;
}

function imageUrlFromTag(tag: string): string {
  const style = decodeEntities(attrOf(tag, 'style'));
  const bg = style.match(new RegExp('background-image\\s*:\\s*url\\(\\s*[\'"]?([^\'")]+)[\'"]?\\s*\\)', 'i'));
  if (bg !== null) {
    return normalizeHangarImageUrl(bg[1]);
  }
  const direct = attrOf(tag, 'data-src') || attrOf(tag, 'src');
  if (direct.length > 0) {
    return normalizeHangarImageUrl(direct);
  }
  const srcset = attrOf(tag, 'srcset');
  if (srcset.length > 0) {
    return normalizeHangarImageUrl(srcset.split(',')[0].trim().split(new RegExp('\\s+'))[0]);
  }
  return '';
}

/** .image 元素真实图片：优先其 style background-image，兼容 img/data-src/srcset。 */
function imageUrl(rowHtml: string): string {
  const starts = openingTagStartsWithClass(rowHtml, 'image');
  for (const start of starts) {
    const url = imageUrlFromTag(openingTagAt(rowHtml, start));
    if (url.length > 0) {
      return url;
    }
    // .image 内嵌 <img> 的形态
    const tail = rowHtml.substring(start, Math.min(rowHtml.length, start + 1200));
    const img = tail.match(new RegExp('<img[^>]*>', 'i'));
    if (img !== null) {
      const imgUrl = imageUrlFromTag(img[0]);
      if (imgUrl.length > 0) {
        return imgUrl;
      }
    }
  }
  // 兜底：旧页面只有 background-image、class 写法异常时仍取第一张
  const decoded = decodeEntities(rowHtml);
  const m = decoded.match(new RegExp('background-image\\s*:\\s*url\\(\\s*[\'"]?([^\'")]+)[\'"]?\\s*\\)', 'i'));
  return m !== null ? normalizeHangarImageUrl(m[1]) : '';
}

/** "$1,234.56 USD" → 美分整数；含 UEC 记 0（照原版） */
export function priceToCents(priceString: string): number {
  if (priceString.indexOf('UEC') >= 0) {
    return 0;
  }
  const m = priceString.replace(new RegExp(',', 'g'), '')
    .match(new RegExp('([0-9]+(?:\\.[0-9]+)?)'));
  if (m === null) {
    return 0;
  }
  const value = parseFloat(m[1]);
  return isNaN(value) ? 0 : Math.round(value * 100);
}

/** 保险时长：Lifetime→LTI，否则 N Month/Year → "NM"/"NY"（照原版语义简化） */
export function parseInsurance(containsTitles: string): string {
  let maxMonths = 0;
  for (const part of containsTitles.split(new RegExp('[#、\\n;；|]+'))) {
    if (part.indexOf('Insurance') < 0) {
      continue;
    }
    if (part.indexOf('Lifetime') >= 0) {
      return 'LTI';
    }
    const m = part.match(new RegExp('(\\d+)\\s*(Month|Year)'));
    if (m !== null) {
      let months = parseInt(m[1]);
      if (m[2] === 'Year') {
        months *= 12;
      }
      if (months > maxMonths) {
        maxMonths = months;
      }
    }
  }
  if (maxMonths === 0) {
    return '';
  }
  return maxMonths % 12 === 0 ? (maxMonths / 12).toString() + 'Y' : maxMonths.toString() + 'M';
}

/** 总页数：.raquo.btn 的 href 中 page=(\d+)，无按钮视为 1（报告第 3 节） */
export function parseTotalPages(html: string): number {
  const idx = html.indexOf('raquo');
  if (idx < 0) {
    return 1;
  }
  const tail = html.substring(idx, Math.min(html.length, idx + 500));
  const m = tail.match(new RegExp('page=(\\d+)'));
  return m !== null ? parseInt(m[1]) : 1;
}

/**
 * 按 pledge id 隐藏字段切分行：每个 .js-pledge-id 出现处往前找行首锚点太脆，
 * 改为以 js-pledge-id 为界切段，段内再取其余字段。
 * TODO(真机): 校准切分边界，避免串到下一条的 .title/子物品。
 */
function splitRows(html: string): string[] {
  // 只在 .list-items 区域内切行，避免页眉/模板里的 js-pledge-id 误切
  let region = html;
  const listIdx = html.indexOf('list-items');
  if (listIdx >= 0) {
    region = html.substring(listIdx);
  }
  const marker = 'js-pledge-id';
  const starts: number[] = [];
  let pos = region.indexOf(marker);
  while (pos >= 0) {
    // 行首锚点：id 之前最近的含 row 的 class，覆盖排在 id 前面的 image/name
    let start = region.lastIndexOf('class="row"', pos);
    const alt = region.lastIndexOf(' row"', pos);
    const alt2 = region.lastIndexOf(" row'", pos);
    if (alt > start) {
      start = alt;
    }
    if (alt2 > start) {
      start = alt2;
    }
    const s0 = start >= 0 ? start : pos;
    // 同一行多个 marker 共用同一行首时去重，避免重复段被 seen 误计失败
    if (starts.length === 0 || starts[starts.length - 1] !== s0) {
      starts.push(s0);
    }
    pos = region.indexOf(marker, pos + marker.length);
  }
  const rows: string[] = [];
  for (let i = 0; i < starts.length; i++) {
    const end = i + 1 < starts.length ? starts[i + 1] : region.length;
    rows.push(region.substring(starts[i], end));
  }
  return rows;
}

/**
 * 子项图卡：照原版 .with-images .item，逐项取 .image/.title/.kind/.liner。
 * 船、涂装、数字版、保险、机库、初始资金等只要 RSI 在 with-images 里给了
 * .item，就保留其真实图片；class 带其它 token、单引号、属性换序也不漏。
 * 图片 URL 缺失时仍保留标题，详情页显示同尺寸占位，不拿主图冒充子项图。
 */
export function parseHangarSubItems(rowHtml: string, packageId: number): HangarSubItem[] {
  const items: HangarSubItem[] = [];
  const areaStarts = openingTagStartsWithClass(rowHtml, 'with-images');
  // 容器 class 写法异常时退回整行找 .item（items-col 的 token 不是 item，不误认）
  const area = areaStarts.length > 0 ? rowHtml.substring(areaStarts[0]) : rowHtml;
  const starts = openingTagStartsWithClass(area, 'item');
  for (let i = 0; i < starts.length; i++) {
    const end = i + 1 < starts.length ? starts[i + 1] : area.length;
    const seg = area.substring(starts[i], end);
    const title = cleanHangarText(textByClass(seg, 'title'));
    if (title.length === 0) {
      continue;
    }
    const subtitle = cleanHangarText(textByClass(seg, 'liner'));
    items.push({
      id: packageId.toString() + '-' + i.toString(),
      image: imageUrl(seg), packageId: packageId, title: title,
      kind: cleanHangarText(textByClass(seg, 'kind')), subtitle: subtitle,
      insertTime: 0, chineseTitle: title, chineseSubtitle: subtitle,
      price: 0, fromShipPrice: 0, toShipPrice: 0
    });
  }
  return items;
}

function parseRow(rowHtml: string, page: number, rowIndex: number): HangarItem | undefined {
  const idStr = valueByClass(rowHtml, 'js-pledge-id');
  let id = parseInt(idStr);
  // 容错：id 缺失/非数字不再整行丢弃，合成负 id 仍展示（真机四条全失败的教训）
  if (isNaN(id)) {
    id = -(rowIndex + 1);
  }
  let name = valueByClass(rowHtml, 'js-pledge-name');
  if (name.length === 0) {
    name = textByClass(rowHtml, 'js-pledge-name');
  }
  if (name.indexOf('nameable ship') >= 0 && name.indexOf(' Contains ') >= 0) {
    name = name.split(' Contains ')[0];
  }
  const dateCol = textByClass(rowHtml, 'date-col');
  const createdIdx = dateCol.indexOf('Created:');
  const dateRaw = createdIdx >= 0 ? dateCol.substring(createdIdx + 8).trim() : dateCol;
  const titles: string[] = allTextsByClass(rowHtml, 'title');
  const contains = cleanContainsText(titles.join('#'));
  if (name.length === 0 && titles.length > 0) {
    name = titles[0];
  }
  if (name.length === 0 && id < 0) {
    return undefined; // 无 id 又无名，确为模板/空行
  }
  const price = priceToCents(valueByClass(rowHtml, 'js-pledge-value'));
  return {
    id: id, idList: [id], name: name, chineseName: name,
    image: imageUrl(rowHtml), number: 1,
    status: textByClass(rowHtml, 'availability'), tags: [],
    date: dateRaw, contains: contains, price: price,
    insurance: parseInsurance(contains), alsoContains: '',
    items: parseHangarSubItems(rowHtml, id),
    isUpgrade: hasClass(rowHtml, 'js-upgrade-data'), ownedBy: '',
    currentPrice: price,
    canGift: hasClass(rowHtml, 'js-gift'),
    canReclaim: hasClass(rowHtml, 'js-reclaim'),
    canUpgrade: hasClass(rowHtml, 'js-apply-upgrade'),
    page: page
  };
}

export function parseHangarPage(html: string, page: number): HangarParseResult {
  const rows = splitRows(html);
  const items: HangarItem[] = [];
  let skipped = 0;
  let debugSample = '';
  const seen = new Set<number>();
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    try {
      const item = parseRow(row, page, i);
      if (item === undefined || seen.has(item.id)) {
        skipped++;
        if (debugSample.length === 0) {
          debugSample = row.substring(0, 500);
        }
        continue;
      }
      seen.add(item.id);
      items.push(item);
    } catch (e) {
      skipped++;
      if (debugSample.length === 0) {
        debugSample = row.substring(0, 500);
      }
    }
  }
  return { items: items, skipped: skipped, totalPages: parseTotalPages(html), debugSample: debugSample };
}
