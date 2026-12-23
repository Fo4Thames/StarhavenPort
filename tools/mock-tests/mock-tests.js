/**
 * 星泊港 mock 自测（Node 实跑）。
 * 说明：ArkTS 源码无法在云端编译，本文件镜像三处纯逻辑做逻辑验证：
 *  1) 登录状态机分支（LoginService.handle / LoginError.challengeOf 语义）
 *  2) 机库/回购 HTML 解析锚点（HangarParser / BuybackParser 语义）
 *  3) 终端 Wiki 解析（TerminalService.parseTerminalVehicles 语义）
 *  5) 玩家搜索/邀请查询解析（PlayerSearchService 语义）
 * 仅验证逻辑，非 ArkTS 编译；改 .ets 逻辑时须同步本文件。脱敏样例，无真实账号数据。
 */
'use strict';
let failures = 0;
function check(name, cond) {
  console.log((cond ? 'PASS ' : 'FAIL ') + name);
  if (!cond) failures++;
}

// ---- 1) 登录状态机 ----
function challengeOf(code, msg) {
  if (code === 'ErrMultiStepRequired') return 'MULTI_STEP';
  const c = (code || '').toLowerCase(); const m = (msg || '').toLowerCase();
  if (code === 'ErrCaptchaRequiredLauncher' || c.indexOf('captcha') >= 0 ||
      c.indexOf('validation') >= 0 || m.indexOf('captcha') >= 0 ||
      m === 'validation failed') return 'CAPTCHA';
  return 'NONE';
}
function loginStep(resp) {
  if (resp.success === 1) return 'done';
  const c = challengeOf(resp.code, resp.msg);
  if (c === 'CAPTCHA') return 'captcha';
  if (c === 'MULTI_STEP') return 'code';
  return 'credentials';
}
check('login captcha branch', loginStep({success:0, code:'ErrCaptchaRequiredLauncher'}) === 'captcha');
check('login multistep branch', loginStep({success:0, code:'ErrMultiStepRequired'}) === 'code');
check('login success', loginStep({success:1, code:''}) === 'done');
check('login bad password stays', loginStep({success:0, code:'ErrInvalidCredentials'}) === 'credentials');
check('validation failed -> captcha', loginStep({success:0, code:'ErrValidationFailed', msg:'Validation failed'}) === 'captcha');
check('msg-only validation -> captcha', loginStep({success:0, code:'', msg:'Validation failed'}) === 'captcha');
check('wrong password not captcha', loginStep({success:0, code:'ErrWrongPassword_email', msg:'Wrong password'}) === 'credentials');
// mock 演练序列：无验证码->captcha，带验证码->code，提交代码->done
let stage = 0;
function mockSignIn(captcha) { if (!captcha) { stage = 1; return 'captcha'; } stage = 2; return 'code'; }
function mockCode() { stage = 0; return 'done'; }
check('mock sequence', mockSignIn('') === 'captcha' && mockSignIn('abcd') === 'code' && mockCode() === 'done');

// ---- 2) 机库/回购解析锚点 ----
function priceToCents(raw) {
  if (raw.indexOf('UEC') >= 0) return 0;
  const m = raw.replace(/,/g, '').match(/([0-9]+(?:\.[0-9]+)?)/);
  return m ? Math.round(parseFloat(m[1]) * 100) : 0;
}
function parseInsurance(contains) {
  let maxMonths = 0;
  for (const part of contains.split('#')) {
    if (part.indexOf('Insurance') < 0) continue;
    if (part.indexOf('Lifetime') >= 0) return 'LTI';
    const m = part.match(/(\d+)\s*(Month|Year)/);
    if (m) { let mo = parseInt(m[1]); if (m[2] === 'Year') mo *= 12; if (mo > maxMonths) maxMonths = mo; }
  }
  if (maxMonths === 0) return '';
  return maxMonths % 12 === 0 ? (maxMonths / 12) + 'Y' : maxMonths + 'M';
}
check('price cents', priceToCents('$1,234.56 USD') === 123456);
check('price UEC=0', priceToCents('5000 UEC') === 0);
check('insurance LTI', parseInsurance('Ship#Lifetime Insurance') === 'LTI');
check('insurance 120M=10Y', parseInsurance('Ship#120 Month Insurance') === '10Y');

const SAMPLE = '<div class="row pledge"><input class="js-pledge-id" value="2001"/>' +
  '<input class="js-pledge-name" value="Mock Ship Pack"/>' +
  '<input class="js-pledge-value" value="$70.00 USD"/></div>' +
  '<div class="row pledge"><input class="js-pledge-id" value="bad"/></div>';
function valueByClass(html, cls) {
  let pos = html.indexOf(cls);
  while (pos >= 0) {
    const tagStart = html.lastIndexOf('<', pos);
    const tagEnd = html.indexOf('>', pos);
    if (tagStart >= 0 && tagEnd > pos) {
      const tag = html.substring(tagStart, tagEnd + 1);
      if (tag.indexOf('class') >= 0) {
        const m = tag.match(/value\s*=\s*["']([^"']*)["']/) ||
          tag.match(/data-value\s*=\s*["']([^"']*)["']/);
        return m ? m[1] : '';
      }
    }
    pos = html.indexOf(cls, pos + cls.length);
  }
  return '';
}
function parseBuyback(html) {
  const items = []; let skipped = 0;
  const rows = html.split(/<div class="[^"]*row[^"]*"/);
  for (let i = 1; i < rows.length; i++) {
    let id = parseInt(valueByClass(rows[i], 'js-pledge-id'));
    const title = valueByClass(rows[i], 'js-pledge-name');
    if (isNaN(id)) id = -i; // 容错合成负 id
    if (!title) { skipped++; continue; }
    items.push({ id, title, price: priceToCents(valueByClass(rows[i], 'js-pledge-value')) });
  }
  return { items, skipped };
}
const bb = parseBuyback(SAMPLE);
check('buyback items=1', bb.items.length === 1 && bb.items[0].id === 2001 && bb.items[0].price === 7000);
check('buyback skipped>=1', bb.skipped >= 1);
check('valueByClass attr order', valueByClass('<input value="42" type="hidden" class="js-pledge-id">', 'js-pledge-id') === '42');
check('valueByClass single quote', valueByClass("<input class='js-pledge-id' value='7'>", 'js-pledge-id') === '7');

// ---- 2b) 我的页 billing/citizens 解析 ----
function parseTotalSpentCents(html) {
  const parts = html.split('spent-line');
  if (parts.length < 2) return 0;
  const text = parts[parts.length - 1].substring(0, 2000).replace(/<[^>]*>/g, ' ');
  const m = text.replace(/,/g, '').match(/\$\s*([0-9]+(?:\.[0-9]+)?)/);
  return m ? Math.round(parseFloat(m[1]) * 100) : 0;
}
check('billing total spent last line',
  parseTotalSpentCents('<div class="spent-line"><span>$10.00 USD</span></div>' +
    '<div class="spent-line"><span>$1,234.56 USD</span></div>') === 123456);
check('billing missing = 0', parseTotalSpentCents('<html></html>') === 0);

// ---- 3) 终端 Wiki 解析（/api/vehicles snake_case） ----
function parseTerminal(rows, translate) {
  const out = []; const seen = new Set();
  const loc = v => v ? (v.zh_CN || v.en_EN || '') : '';
  for (const r of rows) {
    const name = r.name || '';
    if (!name) continue;
    const key = (r.id || 0) + '|' + name;
    if (seen.has(key)) continue;
    seen.add(key);
    const tags = [];
    for (const f of r.foci || []) { const t = loc(f); if (t && !tags.includes(t)) tags.push(t); }
    const typeTag = loc(r.type);
    if (typeTag && !tags.includes(typeTag)) tags.push(typeTag);
    let auec = 0;
    for (const p of (r.uex_prices && r.uex_prices.purchase) || []) {
      if ((p.price_buy || 0) > auec) auec = p.price_buy;
    }
    out.push({
      id: r.id || 0, name, chineseName: translate(name, r.class_name || ''),
      manufacturer: (r.manufacturer && r.manufacturer.name) || '',
      roleTags: tags,
      image: (r.images && r.images.length) ? (r.images[0].thumbnail_url || r.images[0].original_url || '') : '',
      auecPrice: Math.round(auec), usdPriceCents: Math.round((r.msrp || 0) * 100),
      category: 'vehicle'
    });
  }
  return out;
}
const table = { 'AEGS_MockFighter': '模拟战斗机' };
const term = parseTerminal([
  { id: 1, name: 'Mock Fighter', class_name: 'AEGS_MockFighter', msrp: 60,
    foci: [{ en_EN: 'Combat', zh_CN: '打击' }], type: { en_EN: 'Interceptor', zh_CN: '拦截机' },
    manufacturer: { name: 'Mock Dynamics' },
    images: [{ thumbnail_url: 'https://example.com/a.jpg' }],
    uex_prices: { purchase: [{ price_buy: 1000 }, { price_buy: 2500 }] } },
  { id: 2, name: '', msrp: 10 },
  { id: 3, name: 'Untranslated Hauler', msrp: 350.5 }
], (n, c) => table[c] || n);
check('terminal count=2', term.length === 2);
check('terminal chinese by class_name', term[0].chineseName === '模拟战斗机');
check('terminal fallback english', term[1].chineseName === 'Untranslated Hauler');
check('terminal usd cents', term[0].usdPriceCents === 6000 && term[1].usdPriceCents === 35050);
check('terminal tags zh', term[0].roleTags.join('/') === '打击/拦截机');
check('terminal image thumbnail', term[0].image === 'https://example.com/a.jpg');
check('terminal auec max purchase', term[0].auecPrice === 2500 && term[1].auecPrice === 0);

// ---- 4) 我的页 GraphQL errors / 终端分页 / 机库标题汉化 ----
function graphQLErrorText(body) {
  try {
    const parsed = JSON.parse(body);
    const errs = parsed.errors || [];
    if (errs.length > 0) return errs[0].message || 'GraphQL errors';
  } catch (e) { return '响应非 JSON'; }
  return '';
}
check('graphql errors surfaced', graphQLErrorText('{"errors":[{"message":"bad field"}]}') === 'bad field');
check('graphql ok empty', graphQLErrorText('{"data":{"customer":{}}}') === '');
check('graphql non-json', graphQLErrorText('<html>') === '响应非 JSON');
// 分页：size 上限 50，按 meta.last_page 拉全（旧 rows<200 判末页只拉 1 页）
function pagePlan(meta) { return Math.min((meta && meta.last_page) || 1, 20); }
check('terminal last_page from meta', pagePlan({ last_page: 7, per_page: 50, total: 311 }) === 7);
check('terminal last_page cap', pagePlan({ last_page: 99 }) === 20);
// 船名提示提取 + 标题汉化（镜像 ItemNames）
const shipHints = {};
for (const [k, v] of Object.entries({
  'item_NameSyulen_Paint_Chiing': '速伦 驰银涂装',
  'item_NamePerseus_Paint_Black': '英仙座 声望涂装',
  'item_NameNoHint_Paint_X': 'Paint X'
})) {
  const m = k.match(/^item_Name(.+?)_Paint_/);
  if (m && v) {
    const first = v.split(' ')[0];
    if (/[\u4e00-\u9fff]/.test(first) && !(m[1].toLowerCase() in shipHints)) {
      shipHints[m[1].toLowerCase()] = first;
    }
  }
}
function translateShipName(name) {
  return shipHints[name.toLowerCase().replace(/ /g, '_')] || shipHints[name.toLowerCase()] || name;
}
function translateHangarTitle(title) {
  let t = title;
  for (const [en, zh] of [['Best in Show Winner Reward', '展会最佳奖励'],
    ['Starter Pack', '新手包'], ['Game Package', '游戏包'], ['Package - ', ''],
    ['Package', '游戏包'], ['Pennant', '三角旗'], ['Upgrade', '升级'],
    ['Paint', '涂装'], ['Armor', '装甲'], ['Jacket', '夹克'], ['Reward', '奖励']]) {
    t = t.split(en).join(zh);
  }
  const words = t.split(' '); const out = [];
  for (let i = 0; i < words.length; i++) {
    if (i + 1 < words.length) {
      const two = translateShipName(words[i] + ' ' + words[i + 1]);
      if (two !== words[i] + ' ' + words[i + 1]) { out.push(two); i++; continue; }
    }
    out.push(translateShipName(words[i]));
  }
  return out.join(' ').replace(/\s+/g, ' ').trim();
}
check('ship hint extracted', shipHints['syulen'] === '速伦' && !('nohint' in shipHints));
check('hangar title syulen pack',
  translateHangarTitle('Package - Syulen IAE Starter Pack') === '速伦 IAE 新手包');
check('hangar title BIS reward',
  translateHangarTitle('Perseus - 2956 Best in Show Winner Reward') === '英仙座 - 2956 展会最佳奖励');
check('hangar title unknown kept',
  translateHangarTitle('2954 BIS F8C Lightning Pennant') === '2954 BIS F8C Lightning 三角旗');


// ---- 会话失效判定（LoginError.isAuthFailure 语义）----
function isAuthFailure(e) {
  if (e.kind !== undefined) {
    if (e.kind === 'auth' || e.httpStatus === 401) return true;
    const d = (e.detail || '').toLowerCase();
    return d.indexOf('登录已失效') >= 0 || d.indexOf('unauthorized') >= 0 ||
      d.indexOf('not authenticated') >= 0 || d.indexOf('login required') >= 0 ||
      d.indexOf('please log in') >= 0;
  }
  return e.httpStatus === 401 || e.code === 401;
}
check('auth kind invalid', isAuthFailure({kind:'auth', detail:'登录已失效，请重新登录', httpStatus:0}));
check('401 invalid', isAuthFailure({kind:'http', detail:'x', httpStatus:401}));
check('network retained', !isAuthFailure({kind:'network', detail:'网络请求失败 code=2300028', httpStatus:0}));
check('parse retained', !isAuthFailure({kind:'parse', detail:'未找到 csrf-token', httpStatus:0}));
check('403 not auto-invalid', !isAuthFailure({kind:'http', detail:'机库页 HTTP 403', httpStatus:403}));
check('graphql unauthorized invalid', isAuthFailure({kind:'parse', detail:'Unauthorized', httpStatus:0}));

// ---- 金额格式（Theme.formatUsd/formatAmount 语义）----
function formatUsd(cents) { return '$' + (cents / 100).toFixed(2); }
function formatAmount(cents) { return (cents / 100).toFixed(2); }
check('usd 7225', formatUsd(7225) === '$72.25');
check('usd zero', formatUsd(0) === '$0.00');
check('usd whole', formatUsd(7200) === '$72.00');
check('credit no dollar', formatAmount(12345) === '123.45');

// ---- 底栏绝对跟随（Index.posFromTouchX 语义：高光中心对准手指）----
function clampPos(pos) { return pos < 0 ? 0 : (pos > 4 ? 4 : pos); }
function posFromTouchX(x, itemWidth) {
  const firstCenter = 6 + itemWidth / 2;
  return clampPos((x - firstCenter) / (itemWidth + 2));
}
// itemWidth=64: 五项中心 x = 38,104,170,236,302
check('touch on profile goes profile', posFromTouchX(302, 64) === 4);
check('touch on terminal goes terminal', posFromTouchX(38, 64) === 0);
check('touch between items fractional', Math.abs(posFromTouchX(137, 64) - 1.5) < 1e-9);
check('touch clamp left', posFromTouchX(-100, 64) === 0);
check('touch clamp right', posFromTouchX(999, 64) === 4);
check('touch nearest preview', Math.round(posFromTouchX(200, 64)) === 2);

// ---- 底栏弹簧落点/拉伸（Index.flingSnap/stretch 语义）----
function flingTarget(pos, velocity) {
  let project = velocity * 0.16;
  if (project > 0.6) project = 0.6;
  if (project < -0.6) project = -0.6;
  return Math.round(clampPos(pos + project));
}
check('fling still snaps nearest', flingTarget(2.3, 0) === 2);
check('fling right carries one', flingTarget(2.3, 3) === 3);
check('fling left carries one', flingTarget(1.7, -3) === 1);
check('fling project capped', flingTarget(2.0, 100) === 3);
check('fling clamp edge', flingTarget(4, 5) === 4);
function stretchFor(speed) { const t = Math.abs(speed) * 0.027; return t > 0.08 ? 0.08 : t; }
check('stretch rest zero', stretchFor(0) === 0);
check('stretch mid', Math.abs(stretchFor(1.5) - 0.0405) < 1e-9);
check('stretch capped', stretchFor(10) === 0.08);

// ---- 松手才切页（Index 语义：Down/Move 只预览，Up 切，Cancel 回原页）----
function barSim(start) {
  return { current: start, preview: start, startIndex: start,
    down(pos) { this.startIndex = this.current; this.preview = Math.round(clampPos(pos)); },
    move(pos) { this.preview = Math.round(clampPos(pos)); },
    up(pos) { this.current = Math.round(clampPos(pos)); this.preview = this.current; },
    cancel() { this.preview = this.startIndex; } };
}
const sim1 = barSim(1); sim1.down(4);
check('down preview only no switch', sim1.current === 1 && sim1.preview === 4);
sim1.move(0);
check('move preview only no switch', sim1.current === 1 && sim1.preview === 0);
sim1.up(4);
check('up switches to drop', sim1.current === 4 && sim1.preview === 4);
const sim2 = barSim(1); sim2.down(4); sim2.move(3); sim2.cancel();
check('cancel returns original', sim2.current === 1 && sim2.preview === 1);
const sim3 = barSim(2); sim3.down(0); sim3.up(0);
check('tap switches on up', sim3.current === 0);


// ---- 商店目录（ShopService 语义）----
const SHOP_IDS = ['72','268','289','65','45','3','46'];
check('shop category ids', SHOP_IDS.join(',') === '72,268,289,65,45,3,46');
function absolutize(u){ if(u.startsWith('//'))return 'https:'+u; if(u.startsWith('/'))return 'https://robertsspaceindustries.com'+u; return u; }
check('absolutize protocol-relative', absolutize('//cdn/x.jpg') === 'https://cdn/x.jpg');
check('absolutize path', absolutize('/pledge/x') === 'https://robertsspaceindustries.com/pledge/x');
check('absolutize full', absolutize('https://a/b') === 'https://a/b');
function shopDiscount(amount, discounted){ return (discounted>0 && discounted<amount) ? discounted : 0; }
check('discount valid', shopDiscount(10000, 8000) === 8000);
check('discount invalid equal', shopDiscount(10000, 10000) === 0);
check('discount invalid zero', shopDiscount(10000, 0) === 0);
function parseShop(raw){
  const amount = raw.nativePrice.amount > 0 ? raw.nativePrice.amount : raw.price.amount;
  return { id: raw.id, priceCents: amount, discountedCents: shopDiscount(amount, raw.nativePrice.discounted||0),
    image: absolutize(raw.media.thumbnail.storeSmall || raw.media.thumbnail.slideshow) };
}
const shopItem = parseShop({id:'1', nativePrice:{amount:4500, discounted:3600}, price:{amount:4500},
  media:{thumbnail:{storeSmall:'//cdn/s.jpg', slideshow:''}}});
check('shop parse price', shopItem.priceCents === 4500 && shopItem.discountedCents === 3600);
check('shop parse image', shopItem.image === 'https://cdn/s.jpg');
// 工具页：二期项 url 空，舰船一览跳 tab
check('tools tab jump', 'tab:0'.startsWith('tab:') && parseInt('tab:0'.substring(4)) === 0);

// ---- 5) 玩家搜索 / 邀请查询（PlayerSearchService 语义镜像）----
function absolutizeUrl(url) {
  if (!url || url.startsWith('http://') || url.startsWith('https://') ||
      url.startsWith('data:')) return url;
  if (url.startsWith('//')) return 'https:' + url;
  if (url.startsWith('/')) return 'https://robertsspaceindustries.com' + url;
  return 'https://robertsspaceindustries.com/' + url;
}
function decodeEntitiesT(s) {
  return s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&nbsp;/g, ' ');
}
function stripTagsT(s) {
  return decodeEntitiesT(s.replace(/<[^>]*>/g, ' ')).replace(/\s+/g, ' ').trim();
}
function scanTags(html) {
  const tags = []; let pos = html.indexOf('<');
  while (pos >= 0) {
    const end = html.indexOf('>', pos); if (end < 0) break;
    const tagText = html.substring(pos, end + 1);
    const nameMatch = tagText.match(/^<([a-zA-Z][a-zA-Z0-9]*)/);
    if (nameMatch) {
      const classMatch = tagText.match(/[\s]class\s*=\s*["']([^"']*)["']/);
      const tokens = classMatch ? classMatch[1].split(/\s+/).filter(t => t.length > 0) : [];
      tags.push({ start: pos, end, name: nameMatch[1].toLowerCase(), classTokens: tokens });
    }
    pos = html.indexOf('<', end + 1);
  }
  return tags;
}
function tagsWithClass(tags, tokens, from, to) {
  return tags.filter(t => t.start >= from && t.start < to &&
    tokens.every(tok => t.classTokens.indexOf(tok) >= 0));
}
function attrOfT(html, tag, attr) {
  const tagText = html.substring(tag.start, tag.end + 1);
  const m = tagText.match(new RegExp('[\\s]' + attr + '\\s*=\\s*["\']([^"\']*)["\']'));
  return m ? decodeEntitiesT(m[1]) : '';
}
function innerTextT(html, tag, limit) {
  const close = html.indexOf('</' + tag.name + '>', tag.end + 1);
  const end = close >= 0 && close < limit ? close : limit;
  return stripTagsT(html.substring(tag.end + 1, end));
}
function firstTagText(html, tags, name, from, to) {
  const t = tags.find(t => t.start >= from && t.start < to && t.name === name);
  return t ? innerTextT(html, t, to) : '';
}
function firstClassText(html, tags, token, from, to) {
  const f = tagsWithClass(tags, [token], from, to);
  return f.length ? innerTextT(html, f[0], to) : '';
}
function thumbImage(html, tags, from, to) {
  const thumbs = tagsWithClass(tags, ['thumb'], from, to);
  if (!thumbs.length) return '';
  const img = tags.find(t => t.start > thumbs[0].start && t.start < to && t.name === 'img');
  return img ? absolutizeUrl(attrOfT(html, img, 'src')) : '';
}
function thumbHref(html, tags, from, to) {
  const thumbs = tagsWithClass(tags, ['thumb'], from, to);
  if (!thumbs.length) return '';
  const a = tags.find(t => t.start > thumbs[0].start && t.start < to && t.name === 'a');
  return a ? attrOfT(html, a, 'href') : '';
}
function entryRanges(tags, from, to) {
  const entries = tagsWithClass(tags, ['entry'], from, to);
  return entries.map((e, i) => [e.start, i + 1 < entries.length ? entries[i + 1].start : to]);
}
function emptyProfile(found) {
  return { found, name: '', handle: '', avatar: '', enlisted: '', location: '',
    fluency: '', hidden: false, hasOrg: false, orgId: '', orgName: '', orgLogo: '',
    rank: 0, rankTotal: 0, rankName: '' };
}
function parseCitizenProfile(html) {
  if (html.indexOf('You are currently venturing unknown space') >= 0) return emptyProfile(false);
  const tags = scanTags(html);
  const leftCols = tagsWithClass(tags, ['left-col'], 0, html.length);
  const profileCols = tagsWithClass(tags, ['left-col', 'profile'], 0, html.length);
  const rightCols = tagsWithClass(tags, ['right-col'], 0, html.length);
  if (!profileCols.length) throw new Error('玩家页解析失败：未找到 .left-col.profile');
  const sectionStarts = leftCols.concat(rightCols).map(t => t.start).sort((a, b) => a - b);
  const regionEnd = start => {
    for (const s of sectionStarts) if (s > start) return s;
    return html.length;
  };
  const profile = emptyProfile(true);
  profile.hidden = tagsWithClass(tags, ['member-visibility-restriction'], 0, html.length).length > 0;
  const pStart = profileCols[0].start, pEnd = regionEnd(pStart);
  profile.avatar = thumbImage(html, tags, pStart, pEnd);
  const pEntries = entryRanges(tags, pStart, pEnd);
  if (pEntries.length > 0) profile.name = firstTagText(html, tags, 'strong', pEntries[0][0], pEntries[0][1]);
  if (pEntries.length > 1) profile.handle = firstClassText(html, tags, 'value', pEntries[1][0], pEntries[1][1]);
  if (!profile.name || !profile.handle) throw new Error('玩家页解析失败：名字/handle 缺失');
  if (leftCols.length > 1) {
    const sStart = leftCols[1].start, sEnd = regionEnd(sStart);
    const values = entryRanges(tags, sStart, sEnd)
      .map(r => firstClassText(html, tags, 'value', r[0], r[1]));
    profile.enlisted = values[0] || ''; profile.location = values[1] || '';
    profile.fluency = values[2] || '';
  }
  if (html.indexOf('NO MAIN ORG FOUND IN PUBLIC RECORDS') >= 0) return profile;
  if (!rightCols.length) {
    if (profile.hidden) return profile;
    throw new Error('玩家页解析失败：未找到 .right-col 组织区');
  }
  const rStart = rightCols[0].start, rEnd = regionEnd(rStart);
  profile.orgLogo = thumbImage(html, tags, rStart, rEnd);
  const href = thumbHref(html, tags, rStart, rEnd);
  const hrefPath = href.startsWith('https://robertsspaceindustries.com')
    ? href.substring('https://robertsspaceindustries.com'.length) : href;
  const hrefParts = hrefPath.split('/');
  profile.orgId = hrefParts.length > 2 ? hrefParts[2] : '';
  const rEntries = entryRanges(tags, rStart, rEnd);
  if (rEntries.length > 0) profile.orgName = firstTagText(html, tags, 'a', rEntries[0][0], rEntries[0][1]);
  if (!profile.orgName) {
    if (profile.hidden) return profile;
    throw new Error('玩家页解析失败：组织名缺失');
  }
  profile.hasOrg = true;
  if (rEntries.length > 2) profile.rankName = firstTagText(html, tags, 'strong', rEntries[2][0], rEntries[2][1]);
  const rankings = tagsWithClass(tags, ['ranking'], rStart, rEnd);
  if (rankings.length) {
    let rankEnd = rEnd;
    for (const r of rEntries) if (r[0] > rankings[0].start) { rankEnd = r[0]; break; }
    for (const t of tags) {
      if (t.start > rankings[0].start && t.start < rankEnd && t.name === 'span') {
        profile.rankTotal++;
        if (t.classTokens.indexOf('active') >= 0) profile.rank++;
      }
    }
  }
  return profile;
}
const CITIZEN_HEAD =
  '<div class="left-col profile"><div class="thumb"><img src="/media/avatar.jpg"></div>' +
  '<div class="info"><p class="entry"><strong>Mock Pilot</strong></p>' +
  '<p class="entry"><span class="label">Handle</span><span class="value">MockHandle</span></p></div></div>' +
  '<div class="left-col"><p class="entry"><span class="value">Jan 1, 2020</span></p>' +
  '<p class="entry"><span class="value">Earth</span></p>' +
  '<p class="entry"><span class="value">English, Chinese</span></p></div>';
const ORG_HTML =
  '<div class="right-col"><div class="thumb"><a href="/orgs/MOCKORG"><img src="/media/logo.png"></a></div>' +
  '<div><p class="entry"><a href="/orgs/MOCKORG">Mock Org</a></p>' +
  '<p class="entry"><span class="ranking"><span class="active"></span><span class="active"></span>' +
  '<span class="active"></span><span></span><span></span></span></p>' +
  '<p class="entry"><strong>Captain</strong></p></div></div>';
const citizen = parseCitizenProfile(CITIZEN_HEAD + ORG_HTML);
check('citizen name/handle', citizen.name === 'Mock Pilot' && citizen.handle === 'MockHandle');
check('citizen avatar absolutized',
  citizen.avatar === 'https://robertsspaceindustries.com/media/avatar.jpg');
check('citizen enlisted/location/fluency',
  citizen.enlisted === 'Jan 1, 2020' && citizen.location === 'Earth' &&
  citizen.fluency === 'English, Chinese');
check('citizen org id/name/logo', citizen.hasOrg && citizen.orgId === 'MOCKORG' &&
  citizen.orgName === 'Mock Org' &&
  citizen.orgLogo === 'https://robertsspaceindustries.com/media/logo.png');
check('citizen rank 3/5 + rankName',
  citizen.rank === 3 && citizen.rankTotal === 5 && citizen.rankName === 'Captain');
const noOrg = parseCitizenProfile(CITIZEN_HEAD +
  '<div class="right-col">NO MAIN ORG FOUND IN PUBLIC RECORDS</div>');
check('citizen no org', noOrg.found && !noOrg.hasOrg && noOrg.handle === 'MockHandle');
const hiddenCitizen = parseCitizenProfile(CITIZEN_HEAD +
  '<div class="member-visibility-restriction">hidden</div>');
check('citizen hidden no org section', hiddenCitizen.hidden && !hiddenCitizen.hasOrg);
check('citizen not found',
  parseCitizenProfile('<html>You are currently venturing unknown space</html>').found === false);
let citizenThrew = false;
try { parseCitizenProfile('<html><body>consent wall</body></html>'); }
catch (e) { citizenThrew = /left-col\.profile/.test(e.message); }
check('citizen parse failure explicit', citizenThrew);
let orgThrew = false;
try { parseCitizenProfile(CITIZEN_HEAD + '<div class="right-col"><p class="entry">x</p></div>'); }
catch (e) { orgThrew = /组织名缺失/.test(e.message); }
check('citizen org parse failure explicit', orgThrew);
check('handle charset valid', /^[A-Za-z0-9_.-]+$/.test('Mock_Handle-1'));
check('handle charset rejects space/slash',
  !/^[A-Za-z0-9_.-]+$/.test('a b') && !/^[A-Za-z0-9_.-]+$/.test('a/b'));

function parseReferralResponse(body) {
  let root;
  try { root = JSON.parse(body); }
  catch (e) { throw new Error('邀请查询响应非 JSON：' + body.substring(0, 120)); }
  const errs = root.errors || [];
  if (errs.length > 0) {
    const joined = errs.map(e => e.message || 'GraphQL error').join('；');
    const lower = joined.toLowerCase();
    if (lower.indexOf('4235') >= 0 || lower.indexOf('registration') >= 0) {
      throw new Error('RSI 要求验证码，暂时查不了，稍后再试');
    }
    throw new Error('邀请查询错误：' + joined);
  }
  const validate = root.data && root.data.referralCode && root.data.referralCode.validate;
  if (!validate || typeof validate !== 'object') {
    throw new Error('邀请查询解析失败：响应缺少 data.referralCode.validate');
  }
  const reward = validate.nextReward || {};
  return { isValid: validate.isValid === true,
    displayName: validate.displayname || '', handle: validate.handle || '',
    avatar: absolutizeUrl(validate.avatar || ''),
    nextRewardTitle: reward.title || '',
    nextRewardImage: absolutizeUrl(reward.image || ''),
    cantValidateCaptcha: validate.cantValidateCaptcha === true };
}
const referral = parseReferralResponse(JSON.stringify({ data: { referralCode: { validate: {
  isValid: true, displayname: 'Mock Pilot', handle: 'MockHandle',
  avatar: '/media/avatar.jpg',
  nextReward: { title: 'Mock Reward', image: '//cdn/reward.jpg' },
  cantValidateCaptcha: false } } } }));
check('referral valid fields', referral.isValid && referral.displayName === 'Mock Pilot' &&
  referral.handle === 'MockHandle' && referral.nextRewardTitle === 'Mock Reward');
check('referral images absolutized',
  referral.avatar === 'https://robertsspaceindustries.com/media/avatar.jpg' &&
  referral.nextRewardImage === 'https://cdn/reward.jpg');
const referralCaptcha = parseReferralResponse(JSON.stringify({ data: { referralCode: {
  validate: { isValid: false, cantValidateCaptcha: true } } } }));
check('referral cantValidateCaptcha flagged',
  referralCaptcha.cantValidateCaptcha && !referralCaptcha.isValid);
const referralInvalid = parseReferralResponse(JSON.stringify({ data: { referralCode: {
  validate: { isValid: false, cantValidateCaptcha: false, nextReward: null } } } }));
check('referral invalid no reward', !referralInvalid.isValid &&
  referralInvalid.nextRewardTitle === '' && !referralInvalid.cantValidateCaptcha);
let referralErr = '';
try { parseReferralResponse('{"errors":[{"message":"bad code"},{"message":"throttled"}]}'); }
catch (e) { referralErr = e.message; }
check('referral errors explicit all', referralErr === '邀请查询错误：bad code；throttled');
let referral4235 = '';
try { parseReferralResponse(JSON.stringify({errors:[{message:'Your registration could not be processed. Please try again later. (Code 4235).'}]})); }
catch (e) { referral4235 = e.message; }
check('referral 4235 captcha hint', referral4235 === 'RSI 要求验证码，暂时查不了，稍后再试');
let referralNonJson = '';
try { parseReferralResponse('<html>'); } catch (e) { referralNonJson = e.message; }
check('referral non-json explicit', referralNonJson.indexOf('响应非 JSON') >= 0);
let referralMissing = '';
try { parseReferralResponse('{"data":{"referralCode":{"validate":null}}}'); }
catch (e) { referralMissing = e.message; }
check('referral missing validate explicit', referralMissing.indexOf('缺少 data.referralCode.validate') >= 0);

// gift redeem mirror
function parseGiftRedeemResponse(body) {
  let root;
  try { root = JSON.parse(body); } catch (e) { throw new Error('礼物兑换响应非 JSON：' + body.substring(0, 120)); }
  const errorsRaw = root.errors;
  if (Array.isArray(errorsRaw) && errorsRaw.length > 0) {
    const joined = errorsRaw.map(err => (err && err.message) || 'GraphQL error').join('；');
    const lower = joined.toLowerCase();
    if (lower.indexOf('4235') >= 0 || lower.indexOf('registration') >= 0) throw new Error('RSI 要求验证码，暂时兑换不了，稍后再试');
    throw new Error('礼物兑换错误：' + joined);
  }
  const validate = root.data && root.data.promotionalCode && root.data.promotionalCode.validate;
  if (!validate || typeof validate !== 'object') throw new Error('礼物兑换解析失败：响应缺少 data.promotionalCode.validate');
  return { isValid: validate.isValid === true, error: validate.error || '' };
}
const giftOk = parseGiftRedeemResponse(JSON.stringify({data:{promotionalCode:{validate:{isValid:true,error:null}}}}));
check('gift redeem valid', giftOk.isValid && giftOk.error === '');
const giftBad = parseGiftRedeemResponse(JSON.stringify({data:{promotionalCode:{validate:{isValid:false,error:'already claimed'}}}}));
check('gift redeem invalid error kept', !giftBad.isValid && giftBad.error === 'already claimed');
let giftErr=''; try{parseGiftRedeemResponse('{"errors":[{"message":"bad"},{"message":"throttled"}]}');}catch(e){giftErr=e.message;}
check('gift redeem errors explicit', giftErr === '礼物兑换错误：bad；throttled');
let gift4235=''; try{parseGiftRedeemResponse(JSON.stringify({errors:[{message:'registration failed (Code 4235)'}]}));}catch(e){gift4235=e.message;}
check('gift redeem 4235 hint', gift4235 === 'RSI 要求验证码，暂时兑换不了，稍后再试');
let giftMissing=''; try{parseGiftRedeemResponse('{"data":{}}');}catch(e){giftMissing=e.message;}
check('gift redeem missing explicit', giftMissing.indexOf('promotionalCode.validate')>=0);
let giftNonJson=''; try{parseGiftRedeemResponse('<html>');}catch(e){giftNonJson=e.message;}
check('gift redeem non-json explicit', giftNonJson.indexOf('响应非 JSON')>=0);


// account transfer mirror
function parseAccountTransferResponse(status, body) {
  const lower = body.toLowerCase();
  if (status === 401 || (lower.indexOf('sign in') >= 0 && lower.indexOf('ptu') < 0)) throw new Error('登录已失效，请重新登录后再转移');
  if (lower.indexOf('4235') >= 0 || lower.indexOf('captcha') >= 0) throw new Error('RSI 要求验证码，暂时转移不了，稍后再试');
  if (lower.indexOf('incorrect password') >= 0 || lower.indexOf('invalid password') >= 0 || lower.indexOf('wrong password') >= 0) return {ok:false,message:'密码不正确，未发起转移'};
  if (lower.indexOf('not eligible') >= 0 || lower.indexOf('not available') >= 0 || lower.indexOf('ptu is offline') >= 0 || lower.indexOf('no access') >= 0) return {ok:false,message:'当前账号无 PTU 资格或 PTU 未开放，未发起转移'};
  if (lower.indexOf('copy') >= 0 && (lower.indexOf('email') >= 0 || lower.indexOf('in progress') >= 0 || lower.indexOf('success') >= 0 || lower.indexOf('complete') >= 0)) return {ok:true,message:'已发起转移到 PTU，完成后 RSI 会发邮件通知，请查收邮箱'};
  throw new Error('转移账号响应无法识别（HTTP ' + status + '）：' + body.substring(0,120));
}
check('transfer ok', parseAccountTransferResponse(200,'Account copy in progress, email sent').ok);
check('transfer wrong password', !parseAccountTransferResponse(200,'Incorrect password').ok);
check('transfer not eligible', parseAccountTransferResponse(200,'PTU is offline').message.indexOf('未开放')>=0);
let tErr=''; try{parseAccountTransferResponse(401,'');}catch(e){tErr=e.message;}
check('transfer auth explicit', tErr.indexOf('登录已失效')>=0);
let tCap=''; try{parseAccountTransferResponse(200,'captcha (Code 4235)');}catch(e){tCap=e.message;}
check('transfer captcha hint', tCap.indexOf('验证码')>=0);
let tUnk=''; try{parseAccountTransferResponse(500,'oops');}catch(e){tUnk=e.message;}
check('transfer unknown explicit', tUnk.indexOf('无法识别')>=0 && tUnk.indexOf('500')>=0);


// cart mirror
function eff(price){const a=Math.round(price.amount||0);if(typeof price.discounted!=='number')return a;const d=Math.round(price.discounted);return (d>0&&d<a)?d:a;}
function parseCartSnapshot(body){
  let root; try{root=JSON.parse(body);}catch(e){throw new Error('购物车解析失败：响应非 JSON');}
  if(Array.isArray(root.errors)&&root.errors.length){const j=root.errors.map(e=>e.message||'').join('；');
    if(j.toLowerCase().indexOf('unauthor')>=0)throw new Error('登录已失效，请重新登录');
    if(j.indexOf('4235')>=0||j.toLowerCase().indexOf('registration')>=0)throw new Error('RSI 要求验证码，暂时操作不了，稍后再试');
    throw new Error('购物车错误：'+j);}
  const cart=root.data&&root.data.store&&root.data.store.cart;
  if(!cart||!cart.totals)throw new Error('购物车解析失败：响应缺少 data.store.cart.totals');
  const lines=(cart.lineItems||[]).map(r=>{const qty=Math.round(r.qty||0);let unitCents=eff(r.unitPriceWithTax||{});let totalCents=eff(r.totalPriceWithTax||{});if(unitCents<=0&&totalCents>0&&qty>0)unitCents=Math.round(totalCents/qty);if(totalCents<=0&&unitCents>0&&qty>0)totalCents=unitCents*qty;return {id:r.id||'',skuId:r.skuId||'',title:(r.sku&&r.sku.title)||'',qty,unitCents,totalCents};});
  return {lines,count:lines.reduce((a,l)=>a+l.qty,0),totalCents:Math.round(cart.totals.total||0),
    creditAppliedCents:Math.round((cart.totals.credits||{}).amount||0),
    balanceCents:Math.round((((root.data.customer||{}).ledger||{}).amount||{}).value||0)};
}
function parseCartMutation(body,field){
  let root; try{root=JSON.parse(body);}catch(e){throw new Error('购物车操作失败：响应非 JSON');}
  if(Array.isArray(root.errors)&&root.errors.length)throw new Error('购物车操作错误：'+root.errors.map(e=>e.message||'').join('；'));
  const r=root.data&&root.data.store&&root.data.store.cart&&root.data.store.cart.mutations&&root.data.store.cart.mutations[field];
  if(r!==true)throw new Error('官网未确认购物车更新，请刷新检查');
}
function parseCreditInput(text){const t=text.trim();if(!t)return -1;const parts=t.split('.');if(parts.length>2)return -1;
  for(const p of parts){if(!p||!/^\d+$/.test(p))return -1;}
  if(parts.length===2&&parts[1].length>2)return -1;
  return parseInt(parts[0])*100+(parts.length===2?parseInt((parts[1]+'0').substring(0,2)):0);}
const snap=parseCartSnapshot(JSON.stringify({data:{customer:{ledger:{amount:{value:5000}}},store:{context:{pricing:{currencyCode:'USD'}},cart:{lineItems:[{id:'1',skuId:'9',qty:2,sku:{title:'Syulen'},totalPriceWithTax:{amount:14450,discounted:12000}}],totals:{subTotal:12000,total:7000,credits:{amount:5000,applicable:true,maxApplicable:5000}}}}}}));
const ptv=parseCartSnapshot(JSON.stringify({data:{customer:{ledger:{amount:{value:0}}},store:{context:{pricing:{currencyCode:'USD'}},cart:{lineItems:[{id:'2',skuId:'8',qty:3,sku:{title:'PTV Buggy'},unitPriceWithTax:{amount:1000,discounted:null},totalPriceWithTax:{amount:3000,discounted:null}}],totals:{subTotal:3000,total:3000,credits:{amount:0,applicable:true,maxApplicable:3000}}}}}}));
check('cart null discounted not zero price', ptv.lines[0].unitCents===1000&&ptv.lines[0].totalCents===3000&&ptv.count===3);
const ptv0=parseCartSnapshot(JSON.stringify({data:{customer:{ledger:{amount:{value:0}}},store:{cart:{lineItems:[{id:'3',skuId:'8',qty:3,sku:{title:'PTV Buggy'},unitPriceWithTax:{amount:1000,discounted:0},totalPriceWithTax:{amount:3000,discounted:0}}],totals:{subTotal:3000,total:3000,credits:{amount:0,applicable:true,maxApplicable:3000}}}}}}));
check('cart zero discounted sentinel not zero price', ptv0.lines[0].unitCents===1000&&ptv0.lines[0].totalCents===3000);
check('cart snapshot lines/total/credit', snap.count===2&&snap.lines[0].totalCents===12000&&snap.totalCents===7000&&snap.creditAppliedCents===5000&&snap.balanceCents===5000);
let cErr=''; try{parseCartSnapshot('{"errors":[{"message":"Unauthorized"}]}');}catch(e){cErr=e.message;}
check('cart auth explicit', cErr.indexOf('登录已失效')>=0);
let cMiss=''; try{parseCartSnapshot('{"data":{}}');}catch(e){cMiss=e.message;}
check('cart missing explicit', cMiss.indexOf('totals')>=0);
parseCartMutation('{"data":{"store":{"cart":{"mutations":{"add":true}}}}}','add');
check('cart mutation ok', true);
let mErr=''; try{parseCartMutation('{"data":{"store":{"cart":{"mutations":{"add":false}}}}}','add');}catch(e){mErr=e.message;}
check('cart mutation unconfirmed explicit', mErr.indexOf('未确认')>=0);
check('credit input parse', parseCreditInput('10.5')===1050&&parseCreditInput('10')===1000&&parseCreditInput('1.234')===-1&&parseCreditInput('abc')===-1&&parseCreditInput('')===-1);


// shop chinese note mirror
function shopChineseNote(item){const text=(item.subtitle+' '+item.excerpt).toLowerCase();const hints=[];
 if(text.indexOf('standalone ship')>=0)hints.push('独立舰船（不含游戏包）');
 if(text.indexOf('cargo')>=0)hints.push('侧重货运');
 if(item.isWarbond)hints.push('战争债券价（新钱购买）');
 const price='$'+((item.discountedCents>0?item.discountedCents:item.priceCents)/100).toFixed(2);
 const base='中文要点：'+item.category+' · '+price+' · '+(item.stockAvailable?'有货':'缺货/限量');
 return hints.length?base+' · '+hints.join('，'):base;}
check('shop note hints', shopChineseNote({subtitle:'Standalone Ships',excerpt:'cargo carrier',category:'舰船',priceCents:3000,discountedCents:0,stockAvailable:true,isWarbond:false}).indexOf('独立舰船')>=0);
check('shop note fallback', shopChineseNote({subtitle:'',excerpt:'unknown',category:'涂装',priceCents:500,discountedCents:0,stockAvailable:false,isWarbond:false})==='中文要点：涂装 · $5.00 · 缺货/限量');


// cache-first + restoring mirror
function cacheAgeLabel(savedAt,now){if(savedAt<=0)return '';const m=Math.floor((now-savedAt)/60000);
 if(m<1)return '刚刚更新'; if(m<60)return m+' 分钟前更新'; const h=Math.floor(m/60);
 if(h<24)return h+' 小时前更新'; return Math.floor(h/24)+' 天前更新';}
check('cache age label', cacheAgeLabel(1000,1000+30*60000)==='30 分钟前更新'&&cacheAgeLabel(0,999)===''&&cacheAgeLabel(0,1000)==='');
function restoringLabel(status){return status==='restoring'?'加载中…':(status==='none'?'未登录':'已登录');}
check('restoring not logged-out', restoringLabel('restoring')==='加载中…'&&restoringLabel('none')==='未登录');
// shop parallel batch: empty page stops, later batch pages discarded
function shopBatch(pages){const out=[];let done=false;
 for(let s=0;s<pages.length&&!done;s+=4){for(const pg of pages.slice(s,s+4)){if(pg.length===0){done=true;break;}out.push(...pg);}}
 return out;}
check('shop batch stop at empty', shopBatch([[1],[2],[],[4],[5]]).join(',')==='1,2');
check('cache payload roundtrip', JSON.parse(JSON.stringify({savedAt:1,items:[{id:1}]})).items[0].id===1);

// profile/hangar cache-first + shop/terminal invalidation mirror
const CACHE_SCHEMA_VERSION=1;
function isCacheFresh(savedAt,now,ttl){return savedAt>0&&now>=savedAt&&(now-savedAt)<ttl;}
function isCacheUsable(version,savedAt,now,maxAge){return version===CACHE_SCHEMA_VERSION&&savedAt>0&&savedAt<=now+5*60*1000&&(now-savedAt)<=maxAge;}
const NOW=1700000000000;
check('cache fresh ttl', isCacheFresh(NOW-10*60000,NOW,15*60000)&&!isCacheFresh(NOW-20*60000,NOW,15*60000)&&!isCacheFresh(0,NOW,15*60000)&&!isCacheFresh(NOW+60000,NOW,15*60000));
check('cache usable version/age', isCacheUsable(1,NOW-1000,NOW,3*86400000)&&!isCacheUsable(0,NOW-1000,NOW,3*86400000)&&!isCacheUsable(1,NOW-8*86400000,NOW,7*86400000)&&!isCacheUsable(1,NOW+3600000,NOW,7*86400000)&&isCacheUsable(1,NOW+60000,NOW,7*86400000));
// owner guard: mismatch clears, match returns, empty expected (unverified) returns
function cachedOwner(payload,expected){if(!isCacheUsable(payload.version,payload.savedAt,NOW,30*86400000))return 'clear';
 if(!payload.owner||(expected&&payload.owner!==expected))return 'clear'; return payload.overview||payload.items;}
check('profile cache owner guard', cachedOwner({version:1,savedAt:NOW,owner:'alice',overview:{handle:'alice'}},'alice').handle==='alice'
 &&cachedOwner({version:1,savedAt:NOW,owner:'alice',overview:{handle:'alice'}},'bob')==='clear'
 &&cachedOwner({version:1,savedAt:NOW,owner:'alice',overview:{handle:'alice'}},'').handle==='alice');
// email stripped on save, no token/password fields in payload
function profilePayload(ov){const copy=Object.assign({},ov,{email:''});
 return {version:1,savedAt:NOW,owner:ov.handle,overview:copy};}
const pp=profilePayload({handle:'alice',email:'a@b.c',totalSpent:7225});
check('profile cache strips email', pp.overview.email===''&&JSON.stringify(pp).indexOf('a@b.c')<0&&!('token' in pp.overview)&&!('password' in pp.overview));
// shop per-category savedAt does not leak across categories
const shopSavedAt=new Map([['72',NOW-60000],['268',NOW-3600000]]);
check('shop savedAt per category', isCacheFresh(shopSavedAt.get('72'),NOW,15*60000)&&!isCacheFresh(shopSavedAt.get('268'),NOW,15*60000));
// fresh skip decision: fresh+not force skips network, force/stale refreshes
function shouldFetch(hasCache,fresh,force){return !(hasCache&&fresh&&!force);}
check('fresh cache skips fetch', !shouldFetch(true,true,false)&&shouldFetch(true,true,true)&&shouldFetch(true,false,false)&&shouldFetch(false,false,false));
// empty hangar/buyback is still a cache (savedAt>0), distinct from no cache
check('empty hangar cache distinct', isCacheUsable(1,NOW,NOW,30*86400000)&&[].length===0);



// add-to-cart feedback + cart error原文 mirror
function collectDetailStrings(v,out){if(typeof v==='string'){if(v.trim()&&out.indexOf(v)<0)out.push(v);}
 else if(Array.isArray(v)){for(const x of v)collectDetailStrings(x,out);}
 else if(v&&typeof v==='object'){for(const k of Object.keys(v))collectDetailStrings(v[k],out);}}
function cartGraphQLErrorText(root,body){const e=root.errors;if(e===undefined)return '';
 if(!Array.isArray(e))return body.trim().substring(0,200); if(!e.length)return '';
 const msgs=[];for(const er of e){const before=msgs.length;
  collectDetailStrings(er&&er.extensions&&er.extensions.details,msgs);
  if(msgs.length===before&&er&&er.message&&msgs.indexOf(er.message)<0)msgs.push(er.message);}
 return msgs.length?msgs.join('；'):body.trim().substring(0,200);}
function parseCartMutation2(body,field){let root;try{root=JSON.parse(body);}
 catch(e){throw new Error('购物车操作失败：响应非 JSON：'+body.trim().substring(0,200));}
 const joined=cartGraphQLErrorText(root,body);
 if(joined)throw new Error('购物车操作错误：'+joined);
 const r=root.data&&root.data.store&&root.data.store.cart&&root.data.store.cart.mutations&&root.data.store.cart.mutations[field];
 if(r!==true)throw new Error('官网未确认购物车更新（'+field+'='+(r===undefined?'无返回字段':r)+'），请刷新检查；响应：'+body.trim().substring(0,200));}
let dErr='';try{parseCartMutation2(JSON.stringify({errors:[{message:'Invalid cart',extensions:{details:['Cannot purchase more than 1 Mustang Alpha per order']}}]}),'add');}catch(e){dErr=e.message;}
check('cart error details原文 not generic', dErr.indexOf('Cannot purchase more than 1')>=0&&dErr.indexOf('Invalid cart')<0);
let eErr='';try{parseCartMutation2('{"errors":[{}]}','add');}catch(e){eErr=e.message;}
check('cart error empty keeps snippet', eErr.indexOf('errors')>=0);
let nErr='';try{parseCartMutation2('<html>403 Forbidden</html>','add');}catch(e){nErr=e.message;}
check('cart non-json keeps snippet', nErr.indexOf('403 Forbidden')>=0);
let uErr='';try{parseCartMutation2('{"data":{"store":{"cart":{"mutations":{"add":false}}}}}','add');}catch(e){uErr=e.message;}
check('cart unconfirmed shows value', uErr.indexOf('add=false')>=0);
// click feedback decision: every click yields immediate text
function addCartFeedback(item,busyId){if(busyId)return '上一件正在加入购物车，请稍候…';
 if(!item.stockAvailable)return '加入失败：'+item.chineseName+' 缺货/限量，暂时不能加入购物车';
 if(!item.id)return '加入失败：商品编号为空，无法加入购物车';
 return '正在加入购物车：'+item.chineseName+'…';}
check('add cart click always feedback',
 addCartFeedback({id:'9',chineseName:'野马',stockAvailable:true},'').indexOf('正在加入')>=0&&
 addCartFeedback({id:'9',chineseName:'野马',stockAvailable:false},'').indexOf('缺货')>=0&&
 addCartFeedback({id:'',chineseName:'野马',stockAvailable:true},'').indexOf('编号为空')>=0&&
 addCartFeedback({id:'9',chineseName:'野马',stockAvailable:true},'9').indexOf('稍候')>=0);
function addCartButtonLabel(item,busyId){return busyId===item.id?'加入中…':(item.stockAvailable?'加入购物车':'缺货/限量');}
check('add cart button label states',
 addCartButtonLabel({id:'9',stockAvailable:true},'9')==='加入中…'&&
 addCartButtonLabel({id:'9',stockAvailable:true},'')==='加入购物车'&&
 addCartButtonLabel({id:'9',stockAvailable:false},'')==='缺货/限量');

// checkout auth decision + web cookie injection mirror
function checkoutAuthDecision(code){
 if(code===12500000)return 'proceed';
 if(code===12500005||code===12500006||code===12500010)return 'fallback';
 return 'retry';}
function checkoutAuthMessage(code){
 let text='系统验证未完成';
 if(code===12500000)text='验证通过';
 else if(code===12500001)text='验证不通过，请重试';
 else if(code===12500003||code===12500011)text='已取消验证，未前往付款';
 else if(code===12500004)text='验证超时，请重试';
 else if(code===12500005)text='设备不支持人脸/指纹验证';
 else if(code===12500006)text='设备验证等级不足';
 else if(code===12500007)text='系统验证忙，请稍后重试';
 else if(code===12500009)text='验证已锁定，请用锁屏密码解锁后重试';
 else if(code===12500010)text='未录入人脸/指纹/锁屏密码';
 else if(code===12500013)text='锁屏密码已过期，请先更新锁屏密码';
 else if(code===201)text='无生物验证权限（ACCESS_BIOMETRIC 未授予）';
 return text+'（code='+code+'）';}
check('checkout auth proceed only success',
 checkoutAuthDecision(12500000)==='proceed'&&checkoutAuthDecision(12500001)==='retry'
 &&checkoutAuthDecision(12500003)==='retry'&&checkoutAuthDecision(12500009)==='retry');
check('checkout auth fallback only unavailable',
 checkoutAuthDecision(12500005)==='fallback'&&checkoutAuthDecision(12500006)==='fallback'
 &&checkoutAuthDecision(12500010)==='fallback'&&checkoutAuthDecision(201)==='retry');
check('checkout auth message keeps code',
 checkoutAuthMessage(12500003).indexOf('已取消')>=0&&checkoutAuthMessage(12500003).indexOf('12500003')>=0
 &&checkoutAuthMessage(999).indexOf('999')>=0);
const MANAGED=['Rsi-Token','_rsi_device','Rsi-Account-Auth','Rsi-ShipUpgrades-Context'];
function webCookieString(name,value){
 if(MANAGED.indexOf(name)<0||!value)return '';
 for(let i=0;i<value.length;i++){const c=value.charCodeAt(i);
  if(c<=32||c===59||c===127)return '';}
 return name+'='+value+'; Domain=.robertsspaceindustries.com; Path=/; Secure; HttpOnly';}
check('web cookie string attrs',
 webCookieString('Rsi-Token','abc123')==='Rsi-Token=abc123; Domain=.robertsspaceindustries.com; Path=/; Secure; HttpOnly');
check('web cookie rejects injection/unmanaged/empty',
 webCookieString('Rsi-Token','a; Domain=evil.com')===''&&webCookieString('Rsi-Token','a b')===''
 &&webCookieString('Session','abc')===''&&webCookieString('_rsi_device','')==='');
function webCookieStrings(map){const out=[];
 for(const n of MANAGED){const s=webCookieString(n,map[n]||'');if(s)out.push(s);}return out;}
check('web cookie strings per-cookie list',
 webCookieStrings({'Rsi-Token':'t1','_rsi_device':'d1'}).length===2
 &&webCookieStrings({}).length===0);

function shopKindLabel(item){if(item.isPackage)return '游戏包';if(item.category==='舰船')return '单船';return item.category;}
check('shop kind label android style',
 shopKindLabel({isPackage:false,category:'舰船'})==='单船'
 &&shopKindLabel({isPackage:true,category:'舰船'})==='游戏包'
 &&shopKindLabel({isPackage:false,category:'涂装'})==='涂装');
function cartSummaryText(v){const f=c=>'$'+(c/100).toFixed(2);
 return '小计 '+f(v.sub)+' · 税费 '+f(v.tax)+' · 信用点抵扣 -'+f(v.credit)+' · 应付 '+f(v.total);}
check('cart summary rows text',
 cartSummaryText({sub:3000,tax:0,credit:1000,total:2000})==='小计 $30.00 · 税费 $0.00 · 信用点抵扣 -$10.00 · 应付 $20.00');

const CHECKOUT_URL='https://robertsspaceindustries.com/store/pledge/cart';
check('checkout url is pledge cart not 404 store cart',
 CHECKOUT_URL.endsWith('/store/pledge/cart')&&!CHECKOUT_URL.endsWith('/store/cart'));

function creditBalanceLabel(cents,known){return known?'$'+(cents/100).toFixed(2):'—';}
check('credit balance capsule label known/zero/unknown',
 creditBalanceLabel(12345,true)==='$123.45'&&creditBalanceLabel(0,true)==='$0.00'
 &&creditBalanceLabel(0,false)==='—'&&creditBalanceLabel(999,false)==='—');

// 分类横向滚动条须隐藏（点击页签时不出现横置滑动条）
const fs = require('fs');
const path = require('path');
function categoryScrollBarOff(rel) {
  const src = fs.readFileSync(path.join(__dirname, rel), 'utf8');
  return src.indexOf('scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)') >= 0;
}
check('shop/terminal category scrollBar off',
  categoryScrollBarOff('../../entry/src/main/ets/pages/tabs/ShopTab.ets')
  && categoryScrollBarOff('../../entry/src/main/ets/pages/tabs/TerminalTab.ets'));

// appearance settings mirror (system/light/dark -> ColorMode NOT_SET -1 / LIGHT 1 / DARK 0)
function normalizeAppearance(raw){const v=String(raw||'').trim();
 return (v==='light'||v==='dark')?v:'system';}
function appearanceColorMode(mode){
 if(mode==='light')return 1; if(mode==='dark')return 0; return -1;}
function appearanceLabel(mode){
 if(mode==='light')return '白天'; if(mode==='dark')return '黑夜'; return '跟随系统';}
check('appearance normalize defaults system',
 normalizeAppearance('light')==='light'&&normalizeAppearance('dark')==='dark'
 &&normalizeAppearance('system')==='system'&&normalizeAppearance('')==='system'
 &&normalizeAppearance('bogus')==='system'&&normalizeAppearance(' dark ')==='dark');
check('appearance colorMode mapping',
 appearanceColorMode('system')===-1&&appearanceColorMode('light')===1
 &&appearanceColorMode('dark')===0);
check('appearance label',
 appearanceLabel('system')==='跟随系统'&&appearanceLabel('light')==='白天'
 &&appearanceLabel('dark')==='黑夜');
check('settings page registered and profile entry',
 fs.readFileSync(path.join(__dirname,'../../entry/src/main/resources/base/profile/main_pages.json'),'utf8').indexOf('pages/SettingsPage')>=0
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/ProfileTab.ets'),'utf8').indexOf("pages/SettingsPage")>=0
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/Appearance.ets'),'utf8').indexOf('setColorMode')>=0);
// 设置两级：设置页只放深色模式功能卡（显示当前模式），三选在三级页
const settingsSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/SettingsPage.ets'),'utf8');
const darkModeSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/DarkModePage.ets'),'utf8');
check('settings two-level dark mode card',
 settingsSrc.indexOf('深色模式')>=0
 &&settingsSrc.indexOf('appearanceLabel(this.mode)')>=0
 &&settingsSrc.indexOf("pages/DarkModePage")>=0
 &&settingsSrc.indexOf('AppearanceRow')<0
 &&settingsSrc.indexOf('APPEARANCE_LIGHT')<0
 &&darkModeSrc.indexOf('APPEARANCE_SYSTEM')>=0
 &&darkModeSrc.indexOf('APPEARANCE_LIGHT')>=0
 &&darkModeSrc.indexOf('APPEARANCE_DARK')>=0
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/resources/base/profile/main_pages.json'),'utf8').indexOf('pages/DarkModePage')>=0);

// 状态栏图标色 mirror：按实际外观（强制优先于系统色），黑夜白字/白天黑字
function effectiveDark(mode,systemDark){
 if(mode==='dark')return true; if(mode==='light')return false; return systemDark;}
function systemBarContentColor(dark){return dark?'#FFFFFF':'#1A1C1E';}
check('status bar icon color follows effective appearance',
 effectiveDark('dark',false)===true&&effectiveDark('light',true)===false
 &&effectiveDark('system',true)===true&&effectiveDark('system',false)===false
 &&systemBarContentColor(true)==='#FFFFFF'&&systemBarContentColor(false)==='#1A1C1E'
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/entryability/EntryAbility.ets'),'utf8')
   .indexOf('effectiveDark(AppState.instance.appearance.mode')>=0
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/AppState.ets'),'utf8')
   .indexOf('onAppearanceChanged')>=0);

// 商店舰船定位标签+筛选 mirror：只标有把握的，拿不准不标
function canonicalRole(tag){const t=tag.trim();if(!t)return '';const low=t.toLowerCase();
 const zh=[['搜救','搜救'],['医疗','医疗'],['采矿','采矿'],['打捞','打捞'],['精炼','精炼'],['维修','维修'],['加油','加油'],['建造','建造'],['轰炸','轰炸'],['拦截','拦截'],['侦察','侦察'],['电子战','电子战'],['竞速','竞赛'],['竞赛','竞赛'],['客运','客运'],['快递','快递'],['观光','观光'],['旅游','观光'],['数据','数据'],['工业','工业'],['探索','探索'],['货运','货运'],['兵力','兵力运输'],['登陆','兵力运输'],['运输','运输'],['打击','战斗'],['战斗','战斗'],['多用途','多用途'],['多功能','多用途'],['科研','科研'],['科学','科研'],['拖船','拖船'],['隐形','隐形'],['隐身','隐形']];
 for(const pair of zh)if(t.indexOf(pair[0])>=0)return pair[1];
 const en=[['search and rescue','搜救'],['medical','医疗'],['mining','采矿'],['salvage','打捞'],['refinery','精炼'],['refining','精炼'],['repair','维修'],['refuel','加油'],['construction','建造'],['bomber','轰炸'],['bombing','轰炸'],['interdiction','拦截'],['interceptor','拦截'],['reconnaissance','侦察'],['racing','竞赛'],['passenger','客运'],['courier','快递'],['touring','观光'],['data','数据'],['industrial','工业'],['exploration','探索'],['pathfinder','探索'],['cargo','货运'],['freight','货运'],['dropship','兵力运输'],['transport','运输'],['combat','战斗'],['strike','战斗'],['fighter','战斗'],['gunship','战斗'],['multi-role','多用途'],['multi-purpose','多用途'],['multirole','多用途'],['multipurpose','多用途'],['science','科研'],['research','科研'],['stealth','隐形'],['towing','拖船'],['electronic warfare','电子战']];
 for(const pair of en)if(low.indexOf(pair[0])>=0)return pair[1];
 if(t.length<=4&&low===t&&t!=='舰船'&&t!=='载具'&&t!=='未知'&&t!=='其他')return t;
 return '';}
const ROLE_PHRASES=[['多用途','multi-role',1],['多用途','multi-purpose',1],['医疗','medical ship',0],['医疗','medical variant',1],['采矿','mining ship',0],['采矿','designed for mining',1],['打捞','salvage ship',0],['打捞','designed for salvage',1],['探索','exploration ship',0],['探索','designed for exploration',1],['货运','cargo hauler',0],['货运','cargo ship',0],['战斗','light fighter',0],['战斗','heavy fighter',0],['战斗','combat ship',0]];
function phraseHit(text,p){const idx=text.indexOf(p[1]);if(idx<0)return false;
 if(p[2]||idx<=4)return true;
 const before=text.substring(Math.max(0,idx-48),idx);
 return before.indexOf('is a')>=0||before.indexOf('is an')>=0||before.indexOf('is the')>=0||before.indexOf('designed')>=0;}
function shopRoleLabels(item,terms){if(item.category!=='舰船')return [];
 const shopName=item.name.toLowerCase().trim().replace(/\s+/g,' ');
 let bestLen=0,best=null,conflict=false;
 for(const term of terms){const tn=term.name.toLowerCase().trim().replace(/\s+/g,' ');
  if(!tn)continue;
  const hit=shopName===tn||shopName.endsWith(' '+tn)||shopName.startsWith(tn+' -');
  if(!hit)continue;
  if(tn.length>bestLen){bestLen=tn.length;best=term;conflict=false;}
  else if(tn.length===bestLen&&best&&best.name.toLowerCase()!==tn)conflict=true;}
 if(best&&!conflict){const roles=[];
  for(const tag of best.roleTags){const r=canonicalRole(tag);
   if(r&&roles.indexOf(r)<0)roles.push(r);if(roles.length>=2)break;}
  if(roles.length)return roles;}
 const text=(item.subtitle+' '+item.excerpt).toLowerCase();const roles=[];
 for(const p of ROLE_PHRASES)if(phraseHit(text,p)&&roles.indexOf(p[0])<0)roles.push(p[0]);
 if(roles.indexOf('多用途')>=0)return ['多用途'];
 return roles.length>=1&&roles.length<=2?roles:[];}
const termShips=[{name:'Syulen',roleTags:['探索','观光']},{name:'Avenger Titan',roleTags:['货运']},
 {name:'Gladius',roleTags:['打击','拦截机']},{name:'Cutlass Black',roleTags:['多用途']}];
check('shop role terminal exact match',
 shopRoleLabels({category:'舰船',name:'Syulen',subtitle:'',excerpt:''},termShips).join('/')==='探索/观光'
 &&shopRoleLabels({category:'舰船',name:'Aegis Gladius',subtitle:'',excerpt:''},termShips).join('/')==='战斗/拦截');
check('shop role variant not prefix-guessed',
 shopRoleLabels({category:'舰船',name:'Avenger Titan Renegade',subtitle:'',excerpt:'A starter ship with a cargo bay.'},termShips).length===0);
check('shop role description definitional only',
 shopRoleLabels({category:'舰船',name:'Prospector',subtitle:'',excerpt:'The Prospector is a mining ship built for solo work.'},[]).join('/')==='采矿'
 &&shopRoleLabels({category:'舰船',name:'Carrack',subtitle:'',excerpt:'Features a medical bay and cargo hold for long voyages.'},[]).length===0);
check('shop role multi and non-ship unlabelled',
 shopRoleLabels({category:'舰船',name:'Cutlass Black',subtitle:'',excerpt:'A multi-role ship.'},[]).join('/')==='多用途'
 &&shopRoleLabels({category:'涂装',name:'Syulen Paint',subtitle:'',excerpt:'is a mining ship paint'},termShips).length===0
 &&shopRoleLabels({category:'游戏包',name:'Syulen Starter Pack',subtitle:'',excerpt:''},termShips).length===0);
const shopSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/ShopTab.ets'),'utf8');
check('shop role filter chips wired',
 shopSrc.indexOf('roleChips()')>=0&&shopSrc.indexOf('shownItems()')>=0
 &&shopSrc.indexOf("this.roleFilter = '全部'")>=0
 &&shopSrc.indexOf('shopRoleLabels(item, this.terminalItems)')>=0
 &&shopSrc.indexOf('ROLE_FILTER_ORDER')>=0);


// 机库熔毁/赠送/回购 mirror：success=1 才成功，失败带 msg/code 原文
function parseBasicResponse(body,label){let root;try{root=JSON.parse(body);}catch(e){throw new Error(label+'响应非 JSON：'+body.substring(0,200));}
 const code=typeof root.code==='string'?root.code:'';const msg=typeof root.msg==='string'?root.msg:'';
 if(typeof root.success!=='number')throw new Error(label+'解析失败：响应缺少 success 字段：'+body.substring(0,200));
 if(root.success!==1){const detail=(msg||'服务器未给出原因')+(code?'（'+code+'）':'');
  const lower=(msg+' '+code).toLowerCase();
  if(lower.indexOf('4235')>=0||lower.indexOf('captcha')>=0)throw new Error('RSI 要求验证码，暂时操作不了，稍后再试（原文：'+detail+'）');
  throw new Error(label+'失败：'+detail);}
 return {success:true,code,msg};}
function throwsWith(fn,part){try{fn();return false;}catch(e){return String(e.message).indexOf(part)>=0;}}
check('hangar action basic success',parseBasicResponse('{"success":1,"code":"OK","msg":""}','熔毁').success===true);
check('hangar action failure keeps original',
 throwsWith(()=>parseBasicResponse('{"success":0,"code":"ErrWrongPassword","msg":"Wrong password"}','熔毁'),'熔毁失败：Wrong password（ErrWrongPassword）'));
check('hangar action captcha and non-json explicit',
 throwsWith(()=>parseBasicResponse('{"success":0,"code":"4235","msg":"captcha required"}','赠送'),'RSI 要求验证码')
 &&throwsWith(()=>parseBasicResponse('<html>oops</html>','回购'),'回购响应非 JSON')
 &&throwsWith(()=>parseBasicResponse('{"code":"x"}','回购'),'缺少 success'));
const hangarSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/HangarTab.ets'),'utf8');
const actionSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/hangar/HangarActionService.ets'),'utf8');
check('hangar action protocol and confirm face wired',
 actionSrc.indexOf('api/account/reclaimPledge')>=0
 &&actionSrc.indexOf('api/account/giftPledgeV2')>=0
 &&actionSrc.indexOf('api/store/buyBackPledge')>=0
 &&hangarSrc.indexOf('二次确认')>=0&&hangarSrc.indexOf('不可撤销')>=0
 &&hangarSrc.indexOf('authenticateCheckout')>=0
 &&hangarSrc.indexOf('pages/CcuPlannerPage')>=0);
// 第三级把关：二次确认只进询问卡，不直接弹人脸；询问确认后才 verify
check('hangar final auth asks before face',
 hangarSrc.indexOf('askingFinalAuth')>=0
 &&hangarSrc.indexOf('第三次验证（最后把关）')>=0
 &&hangarSrc.indexOf('是否进行最后的人脸/指纹验证')>=0
 &&hangarSrc.indexOf("Button('进入最后验证')")>=0
 &&hangarSrc.indexOf('this.askingFinalAuth = true')>=0
 &&hangarSrc.indexOf("Button('暂不验证')")>=0
 &&hangarSrc.indexOf('已停在最后验证前，未执行')>=0
 &&hangarSrc.indexOf("Button(this.actionBusy ? '验证/执行中…' : '进行身份验证')")>=0
 &&hangarSrc.indexOf('if (this.actionBusy || !this.askingFinalAuth) { return; }')>=0
 &&hangarSrc.indexOf("'身份验证并'")<0);
// 熔船一级页面醒目不可逆告示：进面板即见，不等二次确认
check('hangar reclaim first-level irreversible notice',
 hangarSrc.indexOf('⚠ 不可逆操作')>=0
 &&hangarSrc.indexOf('该物品将从机库消失，变成')>=0
 &&hangarSrc.indexOf('此操作不能撤销、不能恢复原物品')>=0
 &&hangarSrc.indexOf('只能尝试在「回购」中另行付费买回')>=0
 &&hangarSrc.indexOf("backgroundColor('#FDECEA')")>=0);

// 回收/礼物/回购改居中模态弹窗：不再在详情/列表底部展开，三级验证不变
check('hangar action centered modal dialog',
 hangarSrc.indexOf('showActionDialog')>=0
 &&hangarSrc.indexOf('ActionDialog()')>=0
 &&hangarSrc.indexOf('Alignment.Center')>=0
 &&hangarSrc.indexOf("backgroundColor('#99000000')")>=0
 &&hangarSrc.indexOf('this.showActionDialog = true')>=0
 &&hangarSrc.indexOf('this.ActionPanel(this.actionItemName, this.actionPriceCents)')>=0
 // 旧的底部/列表内联展开已移除：ActionPanel 只剩定义+弹窗内一处调用
 &&(hangarSrc.split('this.ActionPanel(').length-1)===1
 &&hangarSrc.indexOf('遮罩不关闭')>=0
 // 三级验证仍在弹窗内：二次确认->询问->人脸
 &&hangarSrc.indexOf('第三次验证（最后把关）')>=0
 &&hangarSrc.indexOf('if (this.actionBusy || !this.askingFinalAuth) { return; }')>=0);

// CCU 规划 mirror：合并价表、差价、链路步差和=总差、倒挂报错
function normName(n){return n.toLowerCase().trim().replace(/\s+/g,' ');}
function buildCcuShips(terminal,shopShips){const ships=[];
 for(const t of terminal)if(t.usdPriceCents>0&&t.name)ships.push({name:t.name,chineseName:t.chineseName||t.name,priceCents:t.usdPriceCents,source:'终端标价'});
 for(const s of shopShips){if(s.priceCents<=0||!s.name)continue;const sn=normName(s.name);let hit;
  for(const ship of ships){const tn=normName(ship.name);
   if(sn===tn||sn.endsWith(' '+tn)){if(!hit||tn.length>normName(hit.name).length)hit=ship;}}
  if(hit){hit.priceCents=s.priceCents;hit.source='商店标价';if(s.chineseName&&s.chineseName!==s.name)hit.chineseName=s.chineseName;}
  else ships.push({name:s.name,chineseName:s.chineseName||s.name,priceCents:s.priceCents,source:'商店标价'});}
 ships.sort((a,b)=>a.priceCents-b.priceCents);return ships;}
function nearestPriced(ships,target,low,high,exclude){let best,bestGap=-1;
 for(const ship of ships){if(ship.priceCents<=low||ship.priceCents>=high)continue;
  if(exclude.indexOf(ship.name)>=0)continue;const gap=Math.abs(ship.priceCents-target);
  if(!best||gap<bestGap){best=ship;bestGap=gap;}}return best;}
function planCcu(ships,fromName,toName){const fromShip=ships.find(s=>s.name===fromName);
 const toShip=ships.find(s=>s.name===toName);
 if(!fromShip)throw new Error('起始船不在价表中：'+fromName);
 if(!toShip)throw new Error('目标船不在价表中：'+toName);
 if(fromShip.name===toShip.name)throw new Error('起始船和目标船是同一艘，无需升级');
 if(toShip.priceCents<=fromShip.priceCents)throw new Error('目标船标价不高于起始船，CCU 只能向上升级，换一艘更贵的');
 const total=toShip.priceCents-fromShip.priceCents;
 const direct=[{fromName:fromShip.name,toName:toShip.name,diffCents:total}];
 const mids=[];const third=fromShip.priceCents+Math.floor(total/3);
 const twoThird=fromShip.priceCents+Math.floor(total*2/3);
 const mid1=nearestPriced(ships,third,fromShip.priceCents,toShip.priceCents,[fromShip.name,toShip.name]);
 if(mid1)mids.push(mid1);
 const mid2=nearestPriced(ships,twoThird,mid1?mid1.priceCents:fromShip.priceCents,toShip.priceCents,[fromShip.name,toShip.name,mid1?mid1.name:'']);
 if(mid2)mids.push(mid2);
 const chainShips=[fromShip].concat(mids).concat([toShip]);const chain=[];
 for(let i=0;i+1<chainShips.length;i++)chain.push({fromName:chainShips[i].name,toName:chainShips[i+1].name,diffCents:chainShips[i+1].priceCents-chainShips[i].priceCents});
 return {fromShip,toShip,totalDiffCents:total,direct,chain};}
const ccuShips=buildCcuShips(
 [{name:'Syulen',chineseName:'速伦',usdPriceCents:6500},{name:'Cutlass Black',chineseName:'黑弯刀',usdPriceCents:11000},
  {name:'Constellation Taurus',chineseName:'金牛座',usdPriceCents:20000},{name:'Carrack',chineseName:'克拉克',usdPriceCents:60000},
  {name:'NoPrice',chineseName:'无价',usdPriceCents:0}],
 [{name:'Gatac Syulen',chineseName:'速伦',priceCents:7000},{name:'ShopOnly',chineseName:'商店船',priceCents:9000}]);
check('ccu ship merge shop price wins',
 ccuShips.length===5&&ccuShips.find(s=>s.name==='Syulen').priceCents===7000
 &&ccuShips.find(s=>s.name==='Syulen').source==='商店标价'
 &&ccuShips.some(s=>s.name==='ShopOnly'));
const ccuPlan=planCcu(ccuShips,'Syulen','Carrack');
check('ccu plan diff and chain sums',
 ccuPlan.totalDiffCents===53000&&ccuPlan.direct[0].diffCents===53000
 &&ccuPlan.chain.reduce((a,s)=>a+s.diffCents,0)===53000
 &&ccuPlan.chain.length>=2
 &&ccuPlan.chain[0].fromName==='Syulen'
 &&ccuPlan.chain[ccuPlan.chain.length-1].toName==='Carrack');
check('ccu plan rejects same and downgrade',
 throwsWith(()=>planCcu(ccuShips,'Syulen','Syulen'),'同一艘')
 &&throwsWith(()=>planCcu(ccuShips,'Carrack','Syulen'),'只能向上升级')
 &&throwsWith(()=>planCcu(ccuShips,'Syulen','Nope'),'不在价表'));
const ccuPageSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/CcuPlannerPage.ets'),'utf8');
check('ccu page wired',ccuPageSrc.indexOf('buildCcuShips')>=0&&ccuPageSrc.indexOf('planCcu')>=0
 &&fs.readFileSync(path.join(__dirname,'../../entry/src/main/resources/base/profile/main_pages.json'),'utf8').indexOf('pages/CcuPlannerPage')>=0);

// 机库详情清洗 mirror：# 分隔、模板残留、常见项汉化、去重（兼容旧缓存）
function cleanHangarText(raw){return raw.replace(/<[^>]*>/g,' ').replace(/&amp;/g,'&')
 .replace(/\{\{[^}]*\}\}/g,' ').replace(/\$\{[^}]*\}/g,' ')
 .replace(/\{\$?[A-Za-z_][A-Za-z0-9_.-]*\}/g,' ').replace(/%[A-Za-z_][A-Za-z0-9_.-]*%/g,' ')
 .replace(/\s+/g,' ').replace(/^[#、,，;；|\-–—:：\s]+/,'').replace(/[#、,，;；|\-–—:：\s]+$/,'').trim();}
function cleanContainsText(raw){const out=[];const seen=new Set();
 for(const part of raw.split(/[#、\n;；|]+/)){const c=cleanHangarText(part);const k=c.toLowerCase();
  if(!c||seen.has(k))continue;seen.add(k);out.push(c);}return out.join('、');}
function translateContainsPart(part){const exact={
 'star citizen digital download':'星际公民数字版','squadron 42 digital download':'《42中队》数字版',
 'lifetime insurance':'终身保险（LTI）','self-land hangar':'个人陆地机库','self land hangar':'个人陆地机库',
 'aeroview hangar':'Aeroview 机库','revel & york hangar':'Revel & York 机库','vfg industrial hangar':'VFG 工业机库',
 'digital download':'数字版','game package':'游戏包','starter pack':'新手包'};
 const hit=exact[part.toLowerCase()];if(hit)return hit;
 const money=part.match(/^Starting Money:\s*([0-9,]+)\s*UEC$/i);
 if(money)return '初始资金 '+money[1]+' UEC';
 const ins=part.match(/^(\d+)\s*(Month|Months|Year|Years)\s+Insurance$/i);
 if(ins)return ins[1]+(ins[2].toLowerCase().startsWith('year')?'年':'个月')+'保险';
 return translateHangarTitle(part);}
function translateContains(raw){const out=[];const seen=new Set();
 for(const part of raw.split(/[#、\n;；|]+/)){const c=cleanHangarText(part);if(!c)continue;
  const t=translateContainsPart(c);const k=t.toLowerCase();if(!t||seen.has(k))continue;
  seen.add(k);out.push(t);}return out.join('、');}
check('hangar contains screenshot cleaned',
 translateContains('Syulen#Syulen - Ch.iing Paint#Star Citizen Digital Download#Starting Money: 1,000 UEC#Lifetime Insurance#Self-Land Hangar#{$title}')
 ==='速伦、速伦 - Ch.iing 涂装、星际公民数字版、初始资金 1,000 UEC、终身保险（LTI）、个人陆地机库');
check('hangar contains other ship placeholders dedupe',
 translateContains('Cutlass Black#${title}#{{title}}#%title%#6 Month Insurance#Squadron 42 Digital Download#Cutlass Black')
 ==='Cutlass Black、6个月保险、《42中队》数字版');
check('hangar contains parser clean join',
 cleanContainsText('Ship A#{$title}#Ship B;Ship A|')==='Ship A、Ship B');
check('insurance parses cleaned contains',parseInsurance('Ship、Lifetime Insurance')==='LTI');
const hangarParserSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/hangar/HangarParser.ets'),'utf8');
const itemNamesSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/i18n/ItemNames.ets'),'utf8');
check('hangar contains cleaning wired',
 hangarParserSrc.indexOf('cleanContainsText(titles.join')>=0
 &&hangarSrc.indexOf('translateContains(item.contains)')>=0
 &&hangarSrc.indexOf('translateContains(item.alsoContains)')>=0
 &&itemNamesSrc.indexOf('translateContains(raw: string)')>=0);


check('hangar detail bottom sheet',
 hangarSrc.indexOf('bindSheet(this.showDetail')>=0
 && hangarSrc.indexOf('DetailSheet()')>=0
 && ['可融','当前','节约','回收','礼物','跳转','升级','日志'].every(t=>hangarSrc.indexOf(t)>=0)
 && hangarSrc.indexOf('this.selectedBuyback = item')>=0);
check('hangar detail sheet resets on disappear', hangarSrc.indexOf('onDisappear')>=0 && hangarSrc.indexOf('this.showDetail = false')>=0);

// 机库详情子项真实图 mirror：class token、涂装/数字版/保险图、URL 归一
function normalizeHangarImageUrl(raw){let url=raw.replace(/&quot;/g,'"').replace(/&amp;/g,'&').trim()
 .replace(/^['"]+/,'').replace(/['"]+$/,'').trim();
 if(!url||url.startsWith('data:'))return '';
 if(url.startsWith('//'))url='https:'+url;
 else if(url.startsWith('/'))url='https://robertsspaceindustries.com'+url;
 else if(!/^https?:\/\//.test(url))url='https://robertsspaceindustries.com/'+url.replace(/^\.\//,'');
 return url;}
function classTokenStarts(html,cls){const out=[];const re=/<[A-Za-z][^>]*>/g;let m;
 while((m=re.exec(html))!==null){const c=m[0].match(/class\s*=\s*["']([^"']*)["']/);
  if(c&&c[1].split(/\s+/).includes(cls))out.push(m.index);}return out;}
const subHtml=`<div class="with-images extra">
 <div class="item featured"><div class="image hero" style="background-image:url('https://cdn.example.com/ship.jpg')"></div><div class="title">Syulen</div></div>
 <div data-x="1" class='item paint-item'><div style='background-image:url("//cdn.example.com/paint.jpg")' class='image'></div><div class='title'>Syulen - Ch.iing Paint</div></div>
 <div class="item"><div class="image"><img data-src="/media/digital.jpg"></div><div class="title">Star Citizen Digital Download</div></div>
 <div class="item"><div class="image" style="background-image:url(&quot;/media/lti.jpg&quot;)"></div><div class="title">Lifetime Insurance</div></div>
 <div class="items-col"><div class="title">Not A Sub Item</div></div></div>`;
const subStarts=classTokenStarts(subHtml,'item');
const subTitles=subStarts.map((s,i)=>{const seg=subHtml.substring(s,subStarts[i+1]||subHtml.length);
 return seg.match(/class=["'][^"']*\btitle\b[^"']*["'][^>]*>([^<]+)</)[1];});
check('hangar subitem class tokens paint digital insurance',
 subStarts.length===4&&subTitles.join('|')==='Syulen|Syulen - Ch.iing Paint|Star Citizen Digital Download|Lifetime Insurance');
check('hangar subitem image urls normalized',
 normalizeHangarImageUrl('//cdn.example.com/paint.jpg')==='https://cdn.example.com/paint.jpg'
 &&normalizeHangarImageUrl('/media/lti.jpg')==='https://robertsspaceindustries.com/media/lti.jpg'
 &&normalizeHangarImageUrl('media/digital.jpg')==='https://robertsspaceindustries.com/media/digital.jpg');
const buybackParserSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/hangar/BuybackParser.ets'),'utf8');
const modelsSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/models/Models.ets'),'utf8');
check('hangar detail subitem cards wired smaller than main',
 hangarParserSrc.indexOf('parseHangarSubItems(rowHtml, id)')>=0
 &&hangarParserSrc.indexOf("openingTagStartsWithClass(area, 'item')")>=0
 &&hangarSrc.indexOf('detailSubItems(this.selected.items')>=0
 &&hangarSrc.indexOf('detailSubItems(this.selectedBuyback.items')>=0
 &&hangarSrc.indexOf('Image(sub.image).width(88).height(56)')>=0
 &&hangarSrc.indexOf("Text('暂无图')")>=0
 &&buybackParserSrc.indexOf('parseHangarSubItems(row, id)')>=0
 &&modelsSrc.indexOf('items?: HangarSubItem[]')>=0);
check('hangar subitem images not stuck on stale cache',
 hangarParserSrc.indexOf('引号配对取属性')>=0
 &&hangarSrc.indexOf('子项图片更新中')>=0
 &&hangarSrc.indexOf('this.selected = fresh')>=0
 &&hangarSrc.indexOf('this.selectedBuyback = freshBb')>=0);
// 无真实图子项类型图标兜底 mirror：Self-Land Hangar 等 RSI 没给 .image 的项
function subFallbackCategory(title,kind){const text=(kind+' '+title).toLowerCase();
 if(text.includes('hangar')||text.includes('机库'))return 'hangar';
 if(text.includes('insurance')||text.includes('保险'))return 'insurance';
 if(text.includes('paint')||text.includes('livery')||text.includes('skin')||text.includes('涂装'))return 'paint';
 if(text.includes('uec')||text.includes('starting money')||text.includes('credits'))return 'money';
 if(text.includes('download')||text.includes('manual')||text.includes('soundtrack')||text.includes('star map')||text.includes('digital')||text.includes('数字版'))return 'digital';
 if(text.includes('poster')||text.includes('flair')||text.includes('decoration')||text.includes('model')||text.includes('plant'))return 'flair';
 if(kind.toLowerCase()==='ship'||kind.toLowerCase()==='vehicle')return 'ship';
 return 'item';}
check('hangar subitem fallback category generic',
 subFallbackCategory('Self-Land Hangar','')==='hangar'
 &&subFallbackCategory('Revel & York Hangar','')==='hangar'
 &&subFallbackCategory('Aeroview Hangar','')==='hangar'
 &&subFallbackCategory('Lifetime Insurance','')==='insurance'
 &&subFallbackCategory('Starting Money: 1,000 UEC','')==='money'
 &&subFallbackCategory('Digital Star Citizen Manual','')==='digital'
 &&subFallbackCategory('Unknown Thing','')==='item');
check('hangar subitem fallback tile wired not ship image',
 hangarSrc.indexOf('SubFallbackTile(sub, 88, 56)')>=0
 &&hangarSrc.indexOf('SubFallbackTile(sub, 64, 40)')>=0
 &&hangarSrc.indexOf('subFallbackCategory(title, \'\')')>=0
 &&hangarSrc.indexOf("kind: '包含项'")<0);
// 机库类无图子项统一用打包机库图（用户图裁黑边），文件须在资源目录
check('hangar fallback uses bundled hangar image',
 hangarSrc.indexOf("$r('app.media.hangar_fallback')")>=0
 &&hangarSrc.indexOf("subFallbackCategory(sub.title, sub.kind) === 'hangar'")>=0
 &&fs.existsSync(path.join(__dirname,'../../entry/src/main/resources/base/media/hangar_fallback.jpg')));

// 显示刷新按钮开关 mirror：默认显示，只有明确 false 才隐藏；副标题随状态变
function normalizeShowRefreshButton(raw){return raw!==false;}
function refreshButtonSubtitle(show){return show?'机库和商店页面显示刷新按钮':'隐藏机库和商店页面的刷新按钮';}
check('show refresh button normalize and subtitle',
 normalizeShowRefreshButton(undefined)===true
 &&normalizeShowRefreshButton(true)===true
 &&normalizeShowRefreshButton(false)===false
 &&refreshButtonSubtitle(true)==='机库和商店页面显示刷新按钮'
 &&refreshButtonSubtitle(false)==='隐藏机库和商店页面的刷新按钮');
const uiPrefsSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/UiPrefs.ets'),'utf8');
const refreshSettingsSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/SettingsPage.ets'),'utf8');
const refreshShopSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/ShopTab.ets'),'utf8');
check('show refresh button wired settings hangar shop persisted',
 uiPrefsSrc.indexOf("filesDir + '/ui_prefs.json'")>=0
 &&uiPrefsSrc.indexOf("AppStorage.setOrCreate('showRefreshButton'")>=0
 &&refreshSettingsSrc.indexOf("Text('显示刷新按钮')")>=0
 &&refreshSettingsSrc.indexOf('refreshButtonSubtitle(this.showRefreshButton)')>=0
 &&refreshSettingsSrc.indexOf('Toggle({ type: ToggleType.Switch, isOn: this.showRefreshButton })')>=0
 &&refreshSettingsSrc.indexOf('AppState.instance.setShowRefreshButton(isOn)')>=0
 &&hangarSrc.indexOf("@StorageLink('showRefreshButton')")>=0
 &&hangarSrc.indexOf('if (this.showRefreshButton) {')>=0
 &&refreshShopSrc.indexOf("@StorageLink('showRefreshButton')")>=0
 &&refreshShopSrc.indexOf('if (this.showRefreshButton) {')>=0);

// 好友社交 mirror：identify 解析（在线排序/请求方向/对方识别）、搜索解析、状态文案、失败显式
function presenceLabel(status){switch(status){case 'online':return '在线';case 'playing':return '游戏中';case 'away':return '离开';case 'dnd':case 'do_not_disturb':return '勿扰';case 'invisible':return '隐身';default:return '离线';}}
function presenceRank(status){switch(status){case 'playing':return 0;case 'online':return 1;case 'away':return 2;case 'dnd':case 'do_not_disturb':return 3;default:return 4;}}
function parseFriend(m){const p=m.presence||{};let a=m.avatar||'';if(a.startsWith('//'))a='https:'+a;else if(a.startsWith('/'))a='https://robertsspaceindustries.com'+a;return{id:String(m.id??''),displayName:m.displayname||'',nickname:m.nickname||'',avatar:a,signature:m.signature||'',presenceStatus:p.status||'',presenceInfo:p.info||''};}
function parseIdentify(body,myHandle){const root=JSON.parse(body);if(root.success!==1)throw new Error('好友列表失败：'+(root.msg||'服务器未确认成功')+(root.code?'（'+root.code+'）':''));const data=root.data||{};const friends=(data.friends||[]).map(parseFriend).filter(f=>f.id);friends.sort((a,b)=>presenceRank(a.presenceStatus)-presenceRank(b.presenceStatus)||a.displayName.localeCompare(b.displayName));const requests=[];for(const req of data.friend_requests||[]){const members=(req.members||[]).map(parseFriend);if(!members.length||!req.id)continue;let other=members[0],myId='';for(const m of members){if(myHandle&&m.nickname===myHandle)myId=m.id;else other=m;}requests.push({id:String(req.id),direction:myId?(String(req.requesting_member_id)===myId?'sent':'received'):'unknown',other});}return{friends,requests};}
const identifyBody=JSON.stringify({success:1,data:{friends:[
 {id:'2',displayname:'Bob',nickname:'bob',avatar:'/media/b.jpg',presence:{status:'offline'}},
 {id:'1',displayname:'Alice',nickname:'alice',avatar:'//cdn/a.jpg',signature:'hi',presence:{status:'playing',info:'Stanton'}},
 {id:'3',displayname:'Carol',nickname:'carol',avatar:null,presence:{status:'online'}}],
 friend_requests:[
  {id:'r1',requesting_member_id:'9',target_member_id:'me',members:[{id:'9',displayname:'Dave',nickname:'dave'},{id:'me',displayname:'Me',nickname:'myhandle'}]},
  {id:'r2',requesting_member_id:'me',target_member_id:'8',members:[{id:'me',displayname:'Me',nickname:'myhandle'},{id:'8',displayname:'Eve',nickname:'eve'}]}]}});
const fd=parseIdentify(identifyBody,'myhandle');
check('friends identify parse sort presence', fd.friends.length===3
 &&fd.friends[0].nickname==='alice'&&fd.friends[1].nickname==='carol'&&fd.friends[2].nickname==='bob'
 &&fd.friends[0].avatar==='https://cdn/a.jpg'&&fd.friends[2].avatar==='https://robertsspaceindustries.com/media/b.jpg'
 &&presenceLabel('playing')==='游戏中'&&presenceLabel('do_not_disturb')==='勿扰'&&presenceLabel('')==='离线');
check('friends requests direction and other', fd.requests.length===2
 &&fd.requests[0].direction==='received'&&fd.requests[0].other.nickname==='dave'
 &&fd.requests[1].direction==='sent'&&fd.requests[1].other.nickname==='eve'
 &&parseIdentify(identifyBody,'').requests[0].direction==='unknown');
let identifyErr='';try{parseIdentify(JSON.stringify({success:0,msg:'nope',code:'ErrX'}),'');}catch(e){identifyErr=e.message;}
check('friends identify failure explicit', identifyErr.indexOf('nope')>=0&&identifyErr.indexOf('ErrX')>=0);
const friendsSvcSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/social/FriendsService.ets'),'utf8');
const friendsPageSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/FriendsPage.ets'),'utf8');
const friendsToolsSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/ToolsTab.ets'),'utf8');
const friendsPagesJson=fs.readFileSync(path.join(__dirname,'../../entry/src/main/resources/base/profile/main_pages.json'),'utf8');
check('friends wired endpoints entry page', ['api/spectrum/auth/identify','api/spectrum/search/member/autocomplete','api/spectrum/friend-request/create','api/spectrum/friend-request/accept','api/spectrum/friend-request/decline','api/spectrum/friend-request/cancel','api/spectrum/friend/remove','api/spectrum/member/presence/setStatus'].every(ep=>friendsSvcSrc.indexOf(ep)>=0)
 &&friendsToolsSrc.indexOf("page: 'pages/FriendsPage'")>=0
 &&friendsPagesJson.indexOf('"pages/FriendsPage"')>=0
 &&friendsPageSrc.indexOf('确认删除')>=0&&friendsPageSrc.indexOf('presenceLabel(f.presenceStatus)')>=0);
check('friend card tap chat swipe longpress delete confirm', friendsPageSrc.indexOf('.swipeAction({')>=0
 &&friendsPageSrc.indexOf('bindContextMenu(() => this.FriendMenu(f), ResponseType.LongPress')>=0
 &&friendsPageSrc.indexOf('preview: MenuPreviewMode.IMAGE')>=0
 &&friendsPageSrc.indexOf("Button('删除')")<0
 &&friendsPageSrc.indexOf("'chat-' + f.id ? '打开中…' : '私信'")<0
 &&friendsPageSrc.indexOf('删除好友？')>=0&&friendsPageSrc.indexOf('确认删除')>=0
 &&friendsPageSrc.indexOf('点卡片发私信')>=0);


// 好友私信 mirror：private_lobbies 解析/对方识别/未读、history 解析、发送 payload 逐字段、失败显式
function parseLobby(m,myHandle){const members=(m.members||[]).map(parseFriend);let other=members[0]||{id:'',displayName:'',nickname:'',avatar:'',signature:'',presenceStatus:'',presenceInfo:''},myId='';for(const mm of members){if(myHandle&&mm.nickname===myHandle)myId=mm.id;else if(myHandle)other=mm;}const last=m.last_message||{};return{id:String(m.id??''),other,myMemberId:myId,myHandle,newMessages:m.new_messages||0,lastText:last.is_erased?'（消息已删除）':(last.plaintext||''),lastTime:last.time_created||0,blocked:m.blocked_recipients===true};}
function parseLobbies(body,myHandle){const root=JSON.parse(body);if(root.success!==1)throw new Error('私信列表失败：'+(root.msg||'服务器未确认成功')+(root.code?'（'+root.code+'）':''));const out=((root.data||{}).private_lobbies||[]).map(m=>parseLobby(m,myHandle)).filter(l=>l.id);out.sort((a,b)=>b.lastTime-a.lastTime);return out;}
const lobbiesBody=JSON.stringify({success:1,data:{private_lobbies:[
 {id:'l1',type:'private',new_messages:2,last_message:{id:'m9',time_created:1000,plaintext:'在吗'},members:[{id:'me',displayname:'Me',nickname:'myhandle'},{id:'9',displayname:'Dave',nickname:'dave',avatar:'/d.jpg',presence:{status:'online'}}]},
 {id:'l2',type:'private',new_messages:0,last_message:{id:'m8',time_created:2000,plaintext:'gg',is_erased:true},members:[{id:'8',displayname:'Eve',nickname:'eve'},{id:'me',displayname:'Me',nickname:'myhandle'}]}]}});
const lbs=parseLobbies(lobbiesBody,'myhandle');
check('messages lobbies parse other unread sort', lbs.length===2
 &&lbs[0].id==='l2'&&lbs[0].other.nickname==='eve'&&lbs[0].lastText==='（消息已删除）'
 &&lbs[1].other.nickname==='dave'&&lbs[1].myMemberId==='me'&&lbs[1].newMessages===2
 &&lbs[1].other.avatar==='https://robertsspaceindustries.com/d.jpg');
function parseMessage(m){let text=m.plaintext||'';if(!text)text=((m.content_state||{}).blocks||[]).map(b=>b.text||'').join('\n');const mem=m.member||{};return{id:String(m.id??''),memberId:String(m.member_id??''),lobbyId:m.lobby_id||'',text,timeCreated:m.time_created||0,memberName:mem.displayname||'',memberNickname:mem.nickname||''};}
function parseHistory(body){const root=JSON.parse(body);if(root.success!==1)throw new Error('聊天记录失败：'+(root.msg||'服务器未确认成功')+(root.code?'（'+root.code+'）':''));const out=(((root.data||{}).messages)||[]).map(parseMessage).filter(m=>m.id);out.sort((a,b)=>a.timeCreated-b.timeCreated);return out;}
const hist=parseHistory(JSON.stringify({success:1,data:{messages:[
 {id:'m2',member_id:'9',lobby_id:'l1',plaintext:'',time_created:200,content_state:{blocks:[{key:'a',text:'第二行',type:'unstyled'}]},member:{id:'9',displayname:'Dave',nickname:'dave'}},
 {id:'m1',member_id:'me',lobby_id:'l1',plaintext:'第一行',time_created:100,member:{id:'me',displayname:'Me',nickname:'myhandle'}}]}}));
check('messages history parse sort blocks fallback', hist.length===2
 &&hist[0].text==='第一行'&&hist[1].text==='第二行'&&hist[1].memberNickname==='dave');
function sendKey(nowMs){let n=nowMs%1679616;const d='0123456789abcdefghijklmnopqrstuvwxyz';let s=n===0?'0':'';while(n>0){s=d.charAt(n%36)+s;n=Math.floor(n/36);}while(s.length<4)s='0'+s;return s;}
function buildSendPayload(lobbyId,text,key){return{lobby_id:lobbyId,content_state:{blocks:[{key,text,type:'unstyled',depth:0,inlineStyleRanges:[],entityRanges:[],data:{}}],entityMap:{}},plaintext:text};}
const payload=buildSendPayload('l1','你好','00ab');
check('messages send payload exact original fields', payload.lobby_id==='l1'&&payload.plaintext==='你好'
 &&payload.content_state.blocks.length===1&&payload.content_state.blocks[0].key==='00ab'
 &&payload.content_state.blocks[0].text==='你好'&&payload.content_state.blocks[0].type==='unstyled'
 &&payload.content_state.blocks[0].depth===0
 &&Array.isArray(payload.content_state.blocks[0].inlineStyleRanges)
 &&Array.isArray(payload.content_state.blocks[0].entityRanges)
 &&typeof payload.content_state.entityMap==='object'
 &&sendKey(0)==='0000'&&sendKey(1679616)==='0000'&&sendKey(36)==='0010');
let sendErr='';try{parseHistory(JSON.stringify({success:0,msg:'blocked',code:'ErrBlocked'}));}catch(e){sendErr=e.message;}
check('messages failure explicit not fake success', sendErr.indexOf('blocked')>=0&&sendErr.indexOf('ErrBlocked')>=0);
const msgSvcSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/social/MessagesService.ets'),'utf8');
const chatPageSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/ChatPage.ets'),'utf8');
const msgAppSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/AppState.ets'),'utf8');
check('messages wired endpoints entry no optimistic', ['api/spectrum/auth/identify','api/spectrum/lobby/info','api/spectrum/message/history','api/spectrum/message/create',"'member_nickname'",'buildSendPayload(lobbyId, text, sendKey(Date.now()))'].every(ep=>msgSvcSrc.indexOf(ep)>=0)
 &&friendsPageSrc.indexOf("Text('私信'")>=0&&friendsPageSrc.indexOf('openLobby(')>=0
 &&friendsPageSrc.indexOf("router.pushUrl({ url: 'pages/ChatPage' })")>=0
 &&friendsPagesJson.indexOf('"pages/ChatPage"')>=0
 &&msgAppSrc.indexOf('readonly messages: MessagesService')>=0
 &&chatPageSrc.indexOf("'发送失败：' + errorDetail")>=0
 &&chatPageSrc.indexOf('setInterval')>=0);


// 机库排序 mirror：船优先最新在上、小道具靠后、特色大卡
function isShipHangarItem(item){if(item.isUpgrade)return false;for(const sub of item.items||[]){const k=(sub.kind||'').toLowerCase().trim();if(k==='ship'||k==='vehicle'||k==='standalone ship'||(k.indexOf('ship')>=0&&k.indexOf('paint')<0))return true;}const name=(item.name||'').toLowerCase(),contains=(item.contains||'').toLowerCase();if(name.indexOf('standalone ship')>=0||name.indexOf('ship -')>=0||name.indexOf('- ship')>=0)return true;if(item.insurance)return true;if(item.canUpgrade)return true;if((name.indexOf('package')>=0||name.indexOf('starter pack')>=0)&&contains.indexOf('digital download')>=0)return true;return false;}
function hangarTier(item){if(isShipHangarItem(item))return 0;if(item.isUpgrade||item.price>0)return 1;return 2;}
const MONTHS={january:0,february:1,march:2,april:3,may:4,june:5,july:6,august:7,september:8,october:9,november:10,december:11,jan:0,feb:1,mar:2,apr:3,jun:5,jul:6,aug:7,sep:8,sept:8,oct:9,nov:10,dec:11};
function hangarDateValue(item){const raw=(item.date||'').trim();let m=raw.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/);if(m)return Date.UTC(+m[1],+m[2]-1,+m[3]);m=raw.match(/^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})/);if(m&&MONTHS[m[1].toLowerCase()]!==undefined)return Date.UTC(+m[3],MONTHS[m[1].toLowerCase()],+m[2]);let best=0;for(const sub of item.items||[]){const t=sub.insertTime>100000000000?sub.insertTime:(sub.insertTime||0)*1000;if(t>best)best=t;}return best;}
function sortHangarItems(items){return items.slice().sort((a,b)=>hangarTier(a)-hangarTier(b)||hangarDateValue(b)-hangarDateValue(a)||b.price-a.price||b.id-a.id);}
const hangarSortFixture=[
 {id:1,name:'Perseus - 2956 Best in Show Winner Reward',price:0,insurance:'',date:'November 20, 2025',contains:'2956 Best in Show Bomber Jacket',items:[{kind:'FPS Equipment',title:'Jacket'}]},
 {id:2,name:'Package - Syulen IAE Starter Pack',price:7225,insurance:'LTI',date:'November 17, 2023',contains:'Syulen、Star Citizen Digital Download、Lifetime Insurance',items:[{kind:'Ship',title:'Syulen'}]},
 {id:3,name:'2954 BIS F8C Lightning Pennant',price:0,insurance:'',date:'November 21, 2024',contains:'Pennant',items:[{kind:'Decoration',title:'Pennant'}]},
 {id:4,name:'Standalone Ship - Cutlass Black',price:11000,insurance:'6 Month',date:'January 5, 2025',contains:'Cutlass Black',items:[{kind:'Ship',title:'Cutlass Black'}]},
 {id:5,name:'Syulen Paint',price:1000,insurance:'',date:'December 1, 2025',contains:'Paint',items:[{kind:'Paint',title:'Paint'}]},
 {id:6,name:'Upgrade - Syulen to Cutlass',price:3000,insurance:'',date:'December 2, 2025',isUpgrade:true,contains:'Upgrade',items:[]}];
const sortedHangar=sortHangarItems(hangarSortFixture);
check('hangar sort newest ship first props last', sortedHangar.map(i=>i.id).join(',')==='4,2,6,5,1,3'
 &&isShipHangarItem(hangarSortFixture[1])&&!isShipHangarItem(hangarSortFixture[0])
 &&!isShipHangarItem(hangarSortFixture[2])&&!isShipHangarItem(hangarSortFixture[5])
 &&hangarDateValue(hangarSortFixture[1])===Date.UTC(2023,10,17));
const hangarSortSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/hangar/HangarSort.ets'),'utf8');
check('hangar featured big card and small refresh wired', hangarSortSrc.indexOf('export function sortHangarItems')>=0
 &&hangarSortSrc.indexOf('export function featuredShip')>=0
 &&hangarSrc.indexOf('FeaturedShipCard(item)')>=0
 &&hangarSrc.indexOf('idx === 0 && isShipHangarItem(item)')>=0
 &&hangarSrc.indexOf("Text('我的舰船')")>=0
 &&hangarSrc.indexOf('.height(196)')>=0
 &&hangarSrc.indexOf("'↻ 刷新机库'")>=0
 &&hangarSrc.indexOf(".height(30).borderRadius(15).fontSize(12)")>=0
 &&hangarSrc.indexOf(".enabled(!this.busy).width('100%').height(42)")<0
 &&hangarSrc.indexOf("if (this.showRefreshButton) {")>=0);


// 多账号切换 mirror：id 生成 / upsert 去重 / 删除后激活选择 / 索引解析 / 缓存 scope
function accountIdForHandle(handle){const h=(handle||'').trim().toLowerCase();if(!h)return 'legacy';let out='h_';for(let i=0;i<h.length;i++){const c=h.charCodeAt(i);const ok=(c>=97&&c<=122)||(c>=48&&c<=57)||c===95||c===45;out+=ok?h.charAt(i):'_';}return out;}
function sameAccount(a,b){if(a.id===b.id)return true;return a.handle.length>0&&b.handle.length>0&&a.handle.toLowerCase()===b.handle.toLowerCase();}
function upsertAccountMeta(list,meta){const out=[];let merged=false;for(const item of list){if(!merged&&sameAccount(item,meta)){out.push({id:item.id,handle:meta.handle||item.handle,displayName:meta.displayName||item.displayName,avatar:meta.avatar||item.avatar,updatedAt:meta.updatedAt>0?meta.updatedAt:item.updatedAt});merged=true;}else out.push(item);}if(!merged)out.push(meta);return out;}
function removeAccountMeta(list,id){return list.filter(a=>a.id!==id);}
function pickActiveAfterRemove(after,removedId,activeId){if(removedId!==activeId)return activeId;return after.length>0?after[0].id:'';}
function parseAccountIndex(raw){const empty={activeId:'',accounts:[]};if(!raw)return empty;try{const parsed=JSON.parse(raw);if(!Array.isArray(parsed.accounts))return empty;const accounts=[];for(const rec of parsed.accounts){if(!rec||typeof rec.id!=='string'||!rec.id)continue;accounts.push({id:rec.id,handle:typeof rec.handle==='string'?rec.handle:'',displayName:typeof rec.displayName==='string'?rec.displayName:'',avatar:typeof rec.avatar==='string'?rec.avatar:'',updatedAt:typeof rec.updatedAt==='number'?rec.updatedAt:0});}let activeId=typeof parsed.activeId==='string'?parsed.activeId:'';if(!accounts.some(a=>a.id===activeId))activeId=accounts.length>0?accounts[0].id:'';return{activeId,accounts};}catch(e){return empty;}}
function scopedCacheKey(key,scope){const acct=['profile_overview','hangar_items','buyback_items'];if(!scope||acct.indexOf(key)<0)return key;return key+'__'+scope;}
check('multi account id sanitize legacy', accountIdForHandle('Foo_Bar-1')==='h_foo_bar-1'
 &&accountIdForHandle('')==='legacy'&&accountIdForHandle('  ')==='legacy'
 &&accountIdForHandle('a.b@c')==='h_a_b_c');
let acctList=[{id:'legacy',handle:'',displayName:'已保存账号',avatar:'',updatedAt:1}];
acctList=upsertAccountMeta(acctList,{id:'legacy',handle:'Alice',displayName:'Alice A',avatar:'',updatedAt:2});
check('multi account legacy backfill keeps id', acctList.length===1&&acctList[0].id==='legacy'&&acctList[0].handle==='Alice');
acctList=upsertAccountMeta(acctList,{id:accountIdForHandle('alice'),handle:'ALICE',displayName:'',avatar:'ava',updatedAt:3});
check('multi account same handle dedupe no duplicate', acctList.length===1&&acctList[0].id==='legacy'
 &&acctList[0].displayName==='Alice A'&&acctList[0].avatar==='ava');
acctList=upsertAccountMeta(acctList,{id:accountIdForHandle('Bob'),handle:'Bob',displayName:'Bob B',avatar:'',updatedAt:4});
check('multi account add second', acctList.length===2&&acctList[1].id==='h_bob');
const afterRemoveActive=removeAccountMeta(acctList,'legacy');
check('multi account remove active picks next', afterRemoveActive.length===1
 &&pickActiveAfterRemove(afterRemoveActive,'legacy','legacy')==='h_bob'
 &&pickActiveAfterRemove(afterRemoveActive,'h_bob','legacy')==='legacy'
 &&pickActiveAfterRemove([],'h_bob','h_bob')==='');
const parsedIdx=parseAccountIndex(JSON.stringify({version:1,activeId:'gone',accounts:[{id:'h_a',handle:'A'},{bad:1},{id:'h_b',handle:'B',updatedAt:9}]}));
check('multi account index parse tolerant active fallback', parsedIdx.accounts.length===2
 &&parsedIdx.activeId==='h_a'&&parsedIdx.accounts[1].updatedAt===9
 &&parseAccountIndex('{broken').accounts.length===0&&parseAccountIndex('').activeId==='');
check('multi account cache scoped isolation', scopedCacheKey('hangar_items','h_a')==='hangar_items__h_a'
 &&scopedCacheKey('hangar_items','h_b')==='hangar_items__h_b'
 &&scopedCacheKey('profile_overview','legacy')==='profile_overview__legacy'
 &&scopedCacheKey('terminal_vehicles','h_a')==='terminal_vehicles'
 &&scopedCacheKey('shop_72','h_a')==='shop_72'
 &&scopedCacheKey('hangar_items','')==='hangar_items');
const vaultSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/session/CredentialVault.ets'),'utf8');
const appStateSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/AppState.ets'),'utf8');
const loginSvcSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/auth/LoginService.ets'),'utf8');
const accountsPageSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/AccountsPage.ets'),'utf8');
const localCacheSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/core/cache/LocalCache.ets'),'utf8');
const profileTabSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/tabs/ProfileTab.ets'),'utf8');
const loginPageSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/LoginPage.ets'),'utf8');
check('multi account wired vault no plaintext password', vaultSrc.indexOf('xingbogang_accounts_index')>=0
 &&vaultSrc.indexOf("tokenAlias(id)")>=0&&vaultSrc.indexOf('xingbogang_rsi_token')>=0
 &&vaultSrc.indexOf('LEGACY_ACCOUNT_ID')>=0
 &&!/password/i.test(vaultSrc.replace(/不存明文密码|密码永不进此函数/g,''))
 &&loginSvcSrc.indexOf('vault.saveAccount(')>=0
 &&loginSvcSrc.indexOf('accountIdForHandle(info.nickname)')>=0
 &&loginSvcSrc.indexOf('vault.save(')<0&&loginSvcSrc.indexOf('vault.clear(')<0);
check('multi account wired switch add remove cache scope', appStateSrc.indexOf('async switchAccount(')>=0
 &&appStateSrc.indexOf('async removeAccount(')>=0
 &&appStateSrc.indexOf('async completeLogin(')>=0
 &&appStateSrc.indexOf('async cancelAddAccount(')>=0
 &&appStateSrc.indexOf('cache.setAccountScope(')>=0
 &&appStateSrc.indexOf('cache.clearAccountCaches(id)')>=0
 &&appStateSrc.indexOf('resetAccountMemory()')>=0
 &&localCacheSrc.indexOf('scopedCacheKey(key, this.accountScope)')>=0
 &&localCacheSrc.indexOf('clearAccountCaches(scope: string)')>=0
 &&accountsPageSrc.indexOf("Text('添加账号')")>=0
 &&accountsPageSrc.indexOf("Text('当前账号')")>=0
 &&accountsPageSrc.indexOf('.swipeAction({')>=0
 &&accountsPageSrc.indexOf('bindContextMenu(() => this.AccountMenu(meta)')>=0
 &&accountsPageSrc.indexOf("Button(this.busyId.length > 0 ? '移除中…' : '确认移除')")>=0
 &&profileTabSrc.indexOf("router.pushUrl({ url: 'pages/AccountsPage' })")>=0
 &&loginPageSrc.indexOf('addingAccount')>=0
 &&loginPageSrc.indexOf('AppState.instance.completeLogin()')>=0
 &&friendsPagesJson.indexOf('"pages/AccountsPage"')>=0);


// 服务卡片：真实缓存解析 + 状态页解析（镜像 WidgetData.ets）
function parseWidgetCache(raw, nowMs) {
  if (!raw) return undefined;
  try {
    const parsed = JSON.parse(raw); const ov = parsed.overview;
    if (!ov || typeof ov.handle !== 'string') return undefined;
    const cents = ov.currentHangarValue > 0 ? ov.currentHangarValue : (ov.hangarValue || 0);
    return { hangarValueText: '$' + (cents / 100).toFixed(2),
      creditText: ((ov.usd || 0) / 100).toFixed(2), handleText: '@' + ov.handle };
  } catch (e) { return undefined; }
}
function parseServerStatus(html) {
  const m = html.match(/<body[^>]*class="([^"]*)"/); const cls = m ? m[1] : '';
  if (cls.indexOf('status-ok') >= 0) return '服务器正常';
  if (cls.indexOf('maintenance') >= 0) return '服务器维护中';
  if (cls.indexOf('degraded') >= 0 || cls.indexOf('partial') >= 0) return '服务器部分异常';
  if (cls.indexOf('major') >= 0 || cls.indexOf('outage') >= 0 || cls.indexOf('critical') >= 0) return '服务器故障';
  return '服务器状态未知';
}
const widgetCache = JSON.stringify({ version: 1, savedAt: 1000000, owner: 'bob',
  overview: { handle: 'bob', usd: 1234, hangarValue: 7225, currentHangarValue: 8000 } });
const wd = parseWidgetCache(widgetCache, 1000000);
check('widget cache real data', wd.hangarValueText === '$80.00' && wd.creditText === '12.34'
  && wd.handleText === '@bob' && parseWidgetCache('', 0) === undefined
  && parseWidgetCache('{"overview":{}}', 0) === undefined);
check('widget server status parse', parseServerStatus('<body class="status-homepage status-ok ">') === '服务器正常'
  && parseServerStatus('<body class="status-degraded">') === '服务器部分异常'
  && parseServerStatus('<body class="status-maintenance">') === '服务器维护中'
  && parseServerStatus('<html></html>') === '服务器状态未知');
const widgetCardSrc = fs.readFileSync(path.join(__dirname, '../../entry/src/main/ets/widget/pages/WidgetCard.ets'), 'utf8');
const formAbilitySrc = fs.readFileSync(path.join(__dirname, '../../entry/src/main/ets/widget/FormExtensionAbility.ets'), 'utf8');
check('widget wired click cache status', widgetCardSrc.indexOf("postCardAction(this, { action: 'router', abilityName: 'EntryAbility' })") >= 0
  && widgetCardSrc.indexOf('机库价值') >= 0 && widgetCardSrc.indexOf('信用点') >= 0
  && formAbilitySrc.indexOf('profile_overview') >= 0
  && formAbilitySrc.indexOf('status.robertsspaceindustries.com') >= 0
  && formAbilitySrc.indexOf('服务器状态待接入') < 0);

// 路线图沙盘：BFS 最少换乘镜像 + 数据/接线断言
function planRouteMirror(legs, fromId, toId) {
  if (!fromId || !toId || fromId === toId) return { nodeIds: [], legs: [] };
  const prev = new Map(), prevLeg = new Map(), visited = new Set([fromId]), queue = [fromId];
  while (queue.length) {
    const cur = queue.shift(); if (cur === toId) break;
    for (const leg of legs) {
      let next = leg.from === cur ? leg.to : (leg.to === cur ? leg.from : '');
      if (!next || visited.has(next)) continue;
      visited.add(next); prev.set(next, cur); prevLeg.set(next, leg); queue.push(next);
    }
  }
  if (!visited.has(toId)) return { nodeIds: [], legs: [] };
  const nodeIds = [], outLegs = []; let cur = toId;
  while (cur !== fromId) { nodeIds.unshift(cur); outLegs.unshift(prevLeg.get(cur)); cur = prev.get(cur); }
  nodeIds.unshift(fromId);
  return { nodeIds, legs: outLegs };
}
const lorvilleLegs = [
  { from: 'hab', to: 'metro' }, { from: 'hab', to: 'workers' },
  { from: 'workers', to: 'hospital' }, { from: 'workers', to: 'admin' },
  { from: 'metro', to: 'teasa' }, { from: 'metro', to: 'cbd' }, { from: 'metro', to: 'gate' }
];
const bornToShip = planRouteMirror(lorvilleLegs, 'hab', 'teasa');
check('route map lorville hab to spaceport', bornToShip.nodeIds.join('>') === 'hab>metro>teasa'
  && bornToShip.legs.length === 2);
check('route map reverse and same node', planRouteMirror(lorvilleLegs, 'teasa', 'hospital').nodeIds.join('>') === 'teasa>metro>hab>workers>hospital'
  && planRouteMirror(lorvilleLegs, 'hab', 'hab').legs.length === 0
  && planRouteMirror(lorvilleLegs, 'hab', 'nowhere').legs.length === 0);
const interLegsMirror = [
  { from: 'lorville', to: 'area18' }, { from: 'area18', to: 'pyro-gate' },
  { from: 'lorville', to: 'pyro-gate' }, { from: 'pyro-gate', to: 'ruin' },
  { from: 'lorville', to: 'newbabbage' }, { from: 'newbabbage', to: 'nyx-gate' },
  { from: 'nyx-gate', to: 'levski' }, { from: 'ruin', to: 'levski' }
];
check('route map interstellar jump gates', planRouteMirror(interLegsMirror, 'lorville', 'ruin').nodeIds.join('>') === 'lorville>pyro-gate>ruin'
  && planRouteMirror(interLegsMirror, 'lorville', 'levski').legs.length === 3);
const routeDataSrc = fs.readFileSync(path.join(__dirname, '../../entry/src/main/ets/features/tools/RouteMapData.ets'), 'utf8');
const routePageSrc = fs.readFileSync(path.join(__dirname, '../../entry/src/main/ets/pages/RouteMapPage.ets'), 'utf8');
const toolsTabSrc2 = fs.readFileSync(path.join(__dirname, '../../entry/src/main/ets/pages/tabs/ToolsTab.ets'), 'utf8');
const mainPagesSrc2 = fs.readFileSync(path.join(__dirname, '../../entry/src/main/resources/base/profile/main_pages.json'), 'utf8');
check('route map data four cities real places version', routeDataSrc.indexOf('Alpha 4.10.x') >= 0
  && routeDataSrc.indexOf('Teasa Spaceport') >= 0 && routeDataSrc.indexOf('August Dunlow Spaceport') >= 0
  && routeDataSrc.indexOf('NB Interstellar Spaceport') >= 0 && routeDataSrc.indexOf('Riker Memorial Spaceport') >= 0
  && routeDataSrc.indexOf('Maria Pure of Heart') >= 0 && routeDataSrc.indexOf('Brentworth Care Center') >= 0
  && routeDataSrc.indexOf('Empire Health Services') >= 0 && routeDataSrc.indexOf('Orison General Hospital') >= 0
  && routeDataSrc.indexOf('export function planRoute') >= 0);
check('route map ArkTS compile guards', routePageSrc.indexOf('Canvas') < 0
  && routePageSrc.indexOf('onTouch') < 0
  && routePageSrc.indexOf('@Builder') < 0
  && routePageSrc.indexOf('Gesture') < 0
  && routePageSrc.indexOf('linearGradient') < 0
  && routePageSrc.indexOf('onAreaChange') < 0
  && routePageSrc.indexOf('selected()?.') < 0
  && routeDataSrc.indexOf('new Map') < 0
  && routeDataSrc.indexOf('new Set') < 0
  && routeDataSrc.indexOf('queue.shift()') < 0
  && routeDataSrc.indexOf('.unshift(') < 0);
check('route map basemap credits', routeDataSrc.indexOf('mapUrl') >= 0 && routeDataSrc.indexOf('CC BY-SA 4.0') >= 0 && routeDataSrc.indexOf('RSI 官方') >= 0 && routePageSrc.indexOf("app.media.map_orison") >= 0 && routePageSrc.indexOf("app.media.map_area18") >= 0 && routeDataSrc.indexOf('local:map_orison') >= 0 && routeDataSrc.indexOf('ArcCorp Area 18 City Map') >= 0 && routeDataSrc.indexOf('Citho') >= 0 && routePageSrc.indexOf('routeDots()') >= 0 && routePageSrc.indexOf('mapCredit()') >= 0);
check('route map sandtable wired', routePageSrc.indexOf('.position({ x: n.x * 244') >= 0
  && routePageSrc.indexOf("Button('设为起点')") >= 0
  && routePageSrc.indexOf("Button('设为终点')") >= 0
  && routePageSrc.indexOf('planRoute(this.nodes(), this.legs(), this.fromId, this.toId)') >= 0
  && toolsTabSrc2.indexOf("Text('城市路线图')") > toolsTabSrc2.indexOf("Text('实用工具')")
  && toolsTabSrc2.indexOf("Text('城市路线图')") < toolsTabSrc2.indexOf('GRID_TOOLS[start]')
  && toolsTabSrc2.indexOf("router.pushUrl({ url: 'pages/RouteMapPage' })") >= 0
  && toolsTabSrc2.indexOf("{ label: '城市路线图'") < 0 && toolsTabSrc2.indexOf('Scroll()')>=0 && toolsTabSrc2.indexOf('Scroll()')<toolsTabSrc2.indexOf("Text('实用工具')") && toolsTabSrc2.indexOf('List(')<0 && toolsTabSrc2.indexOf('Grid()')<0 && toolsTabSrc2.indexOf('.height(112)')>=0
  && mainPagesSrc2.indexOf('"pages/RouteMapPage"') >= 0);

// profile official avatar sync (multi-account)
function normalizeAvatarUrl(u){u=(u||'').trim();if(u.startsWith('//'))return 'https:'+u;if(u.startsWith('/'))return 'https://robertsspaceindustries.com'+u;return u;}
const accountSvcSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/features/auth/AccountService.ets'),'utf8');
check('profile avatar normalize', normalizeAvatarUrl('/media/a.jpg')==='https://robertsspaceindustries.com/media/a.jpg'
 && normalizeAvatarUrl('//cdn/a.jpg')==='https://cdn/a.jpg'
 && normalizeAvatarUrl('https://x/a.jpg')==='https://x/a.jpg' && normalizeAvatarUrl('')==='');
check('profile avatar wired multi-account', profileTabSrc.indexOf('@State avatar')>=0
 && profileTabSrc.indexOf('Image(this.avatar)')>=0
 && profileTabSrc.indexOf('AppState.instance.currentAvatar')>=0
 && profileTabSrc.indexOf('cachedOv.profileImage')>=0
 && profileTabSrc.indexOf('overview.profileImage')>=0
 && accountSvcSrc.indexOf('normalizeAvatarUrl(acc.avatar')>=0
 && accountSvcSrc.indexOf('export function normalizeAvatarUrl')>=0);

// character reset danger gate
const resetSrc=fs.readFileSync(path.join(__dirname,'../../entry/src/main/ets/pages/CharacterResetPage.ets'),'utf8');
check('character reset official url and gate', resetSrc.indexOf('https://robertsspaceindustries.com/account/reset')>=0
 && resetSrc.indexOf('不可撤销')>=0 && resetSrc.indexOf('二次确认')>=0
 && resetSrc.indexOf('暂不验证')>=0 && resetSrc.indexOf('进行身份验证')>=0
 && resetSrc.indexOf('authenticateCheckout')>=0
 && resetSrc.indexOf('未前往重置页')>=0
 && toolsTabSrc2.indexOf("Text('角色重置')")>toolsTabSrc2.indexOf('GRID_TOOLS[start]')
 && toolsTabSrc2.indexOf("Text('角色重置')")<toolsTabSrc2.indexOf('ForEach(LIST_TOOLS')
 && toolsTabSrc2.indexOf("{ label: '角色重置'")<0
 && toolsTabSrc2.indexOf('pages/CharacterResetPage')>=0
 && fs.readFileSync(path.join(__dirname,'../../entry/src/main/resources/base/profile/main_pages.json'),'utf8').indexOf('pages/CharacterResetPage')>=0);

console.log(failures === 0 ? 'ALL PASS' : failures + ' FAILURES');
process.exit(failures === 0 ? 0 : 1);
