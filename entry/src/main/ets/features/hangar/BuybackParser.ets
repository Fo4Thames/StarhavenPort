/**
 * 回购页解析：照原版 buyback_parser.dart 选择器语义。
 * 页面 GET account/buy-back-pledges?page=N&pagesize=100；
 * 行 = article.pledge，标题 .information h1，图 img src，
 * dl 中 dt/dd 定义表（Reclaim Date / Contained），按钮 .holosmallbtn
 * （href 末段为 pledgeId，或 data-pledgeid 等属性表示升级回购）。
 * 与原版差异：单条容错跳过计数，不整页抛错；价格回购页无字段，记 0。
 */
import { BuybackItem, BuybackParseResult } from '../../models/Models';
import {
  parseTotalPages, cleanContainsText, cleanHangarText,
  parseHangarSubItems, normalizeHangarImageUrl
} from './HangarParser';

function stripTags(html: string): string {
  return html.replace(new RegExp('<[^>]*>', 'g'), ' ')
    .replace(new RegExp('&amp;', 'g'), '&')
    .replace(new RegExp('\\s+', 'g'), ' ').trim();
}

function attrOf(tag: string, attr: string): string {
  const m = tag.match(new RegExp(attr + '\\s*=\\s*["\']([^"\']*)["\']'));
  return m !== null ? m[1] : '';
}

/** dl 定义表：dt 标签 → dd 文本（标签小写归一；不用正则反向引用） */
function readDefinitions(row: string): Record<string, string> {
  const defs: Record<string, string> = {};
  let label = '';
  let pos = 0;
  while (pos < row.length) {
    const dtIdx = row.indexOf('<dt', pos);
    const ddIdx = row.indexOf('<dd', pos);
    let idx = -1;
    let isDt = false;
    if (dtIdx >= 0 && (ddIdx < 0 || dtIdx < ddIdx)) {
      idx = dtIdx; isDt = true;
    } else if (ddIdx >= 0) {
      idx = ddIdx;
    }
    if (idx < 0) { break; }
    const closeTag = isDt ? '</dt>' : '</dd>';
    const end = row.indexOf(closeTag, idx);
    if (end < 0) { break; }
    const text = stripTags(row.substring(idx, end));
    if (isDt) {
      label = text.toLowerCase();
    } else if (label.length > 0) {
      defs[label] = text;
      label = '';
    }
    pos = end + closeTag.length;
  }
  return defs;
}

export function parseBuybackPage(html: string): BuybackParseResult {
  const items: BuybackItem[] = [];
  let skipped = 0;
  const parts = html.split(new RegExp('<article[^>]*class=["\'][^"\']*pledge[^"\']*["\'][^>]*>'));
  for (let i = 1; i < parts.length; i++) {
    const row = parts[i];
    try {
      const h1 = row.match(new RegExp('<h1[^>]*>([\\s\\S]*?)</h1>'));
      const title = h1 !== null ? cleanHangarText(h1[1]) : '';
      if (title.length === 0) { skipped++; continue; }
      const img = row.match(new RegExp('<img[^>]*>'));
      const image = img !== null ?
        normalizeHangarImageUrl(attrOf(img[0], 'data-src') || attrOf(img[0], 'src')) : '';
      const defs = readDefinitions(row);
      const contains = cleanContainsText(defs['contained'] ?? '');
      const btnIdx = row.indexOf('holosmallbtn');
      let id = 0;
      let url = '';
      let isUpgrade = false;
      if (btnIdx >= 0) {
        const tagStart = row.lastIndexOf('<', btnIdx);
        const tagEnd = row.indexOf('>', btnIdx);
        const tag = tagStart >= 0 && tagEnd > btnIdx ? row.substring(tagStart, tagEnd + 1) : '';
        const href = attrOf(tag, 'href');
        if (href.length > 0) {
          url = href.startsWith('/') ? 'https://robertsspaceindustries.com' + href : href;
          const segs = url.split('/');
          id = parseInt(segs[segs.length - 1]);
        } else {
          id = parseInt(attrOf(tag, 'data-pledgeid'));
          isUpgrade = true;
        }
      }
      if (isNaN(id) || id <= 0) {
        id = -i; // 容错：无 id 也展示
      }
      items.push({
        id: id, title: title, chineseName: title, image: image,
        date: 0, contains: contains, alsoContains: '回购此物品将会消耗一次回购机会',
        insertTime: 0, isUpgrade: isUpgrade,
        url: url, price: 0, number: 1, idList: [id],
        items: parseHangarSubItems(row, id)
      });
    } catch (e) {
      skipped++;
    }
  }
  return { items: items, skipped: skipped, totalPages: parseTotalPages(html) };
}
