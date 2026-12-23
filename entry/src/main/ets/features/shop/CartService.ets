/**
 * 购物车：原版 cart.dart + network/graphql/shop/* 协议。
 * add/update/remove/clear/credit_update 均为 store(name:"pledge").cart.mutations。
 * 最终校验 cart_validate 需 reCAPTCHA token、付款走 Stripe/支付宝外部渠道，
 * 星泊港不自动扣款：结账停在二次确认页，引导官网完成付款。
 * 金额均为美分（cart_snapshot.dart 注释）。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';
import { absolutize } from './ShopService';

export interface CartLine {
  id: string; skuId: string; identifier: string; title: string; image: string;
  qty: number; unitCents: number; totalCents: number; isWarbond: boolean;
}
export interface CartSnapshot {
  lines: CartLine[]; currency: string;
  subtotalCents: number; totalCents: number; discountCents: number;
  shippingCents: number; taxCents: number;
  creditAppliedCents: number; creditMaxCents: number; creditApplicable: boolean;
  balanceCents: number; count: number;
}

const SNAPSHOT_QUERY: string = `query CartSnapshotQuery($storeFront: String) {
  customer { ledger(ledgerCode: "credit") { amount { value currency { code } } } }
  store(name: $storeFront) {
    context { pricing { currencyCode } }
    cart {
      lineItems {
        id skuId identifier qty
        sku { title isWarbond media { thumbnail { storeSmall } } }
        unitPriceWithTax { amount discounted }
        totalPriceWithTax { amount discounted }
      }
      totals {
        subTotal total discount shipping
        tax1 { name amount } tax2 { name amount }
        credits { amount applicable maxApplicable }
      }
    }
  }
}`;

function mutationQuery(field: string, args: string): string {
  return 'mutation CartMutation($storeFront: String) { store(name: $storeFront) { cart { mutations { ' +
    field + args + ' } } } }';
}

function str(v: Object | undefined): string { return typeof v === 'string' ? v : ''; }
function num(v: Object | undefined): number { return typeof v === 'number' ? Math.round(v) : 0; }
function obj(v: Object | undefined): Record<string, Object> {
  return (v !== undefined && typeof v === 'object') ? v as Record<string, Object> : {};
}
function effective(price: Record<string, Object>): number {
  const amount: number = num(price['amount']);
  // 无折扣时 RSI 返回 discounted: null（原版 Dart int? 判 null）。
  // 不能只判 !== undefined：null 会被 num() 转成 0，误判为折后价 $0。
  if (typeof price['discounted'] !== 'number') { return amount; }
  const discounted: number = num(price['discounted']);
  return (discounted > 0 && discounted < amount) ? discounted : amount;
}

function snippet(body: string): string {
  const t: string = body.trim();
  return t.length > 200 ? t.substring(0, 200) + '…' : t;
}

/** 递归收集 extensions.details 里的字符串（原版 cart_operation_error.dart 语义）。 */
function collectDetailStrings(v: Object | undefined, out: string[]): void {
  if (typeof v === 'string') {
    if (v.trim().length > 0 && out.indexOf(v) < 0) { out.push(v); }
  } else if (Array.isArray(v)) {
    for (const x of v as Object[]) { collectDetailStrings(x, out); }
  } else if (v !== undefined && typeof v === 'object') {
    const rec: Record<string, Object> = v as Record<string, Object>;
    for (const k of Object.keys(rec)) { collectDetailStrings(rec[k], out); }
  }
}

/**
 * GraphQL errors 原文：优先 extensions.details（message 常只是泛化的
 * 'Invalid cart'），无 details 才用 message；两者皆空则附响应片段，绝不吞。
 * 无 errors 返回空串。
 */
export function cartGraphQLErrorText(root: Record<string, Object>, body: string): string {
  const errorsRaw: Object | undefined = root['errors'];
  if (errorsRaw === undefined) { return ''; }
  if (!Array.isArray(errorsRaw)) { return snippet(body); }
  if (errorsRaw.length === 0) { return ''; }
  const msgs: string[] = [];
  for (const er of errorsRaw as Object[]) {
    const err: Record<string, Object> = obj(er);
    const before: number = msgs.length;
    collectDetailStrings(obj(err['extensions'])['details'], msgs);
    if (msgs.length === before) {
      const m: string = str(err['message']);
      if (m.length > 0 && msgs.indexOf(m) < 0) { msgs.push(m); }
    }
  }
  return msgs.length > 0 ? msgs.join('；') : snippet(body);
}

function throwIfCartErrors(root: Record<string, Object>, body: string, prefix: string): void {
  const joined: string = cartGraphQLErrorText(root, body);
  if (joined.length === 0) { return; }
  const lower: string = joined.toLowerCase();
  if (lower.indexOf('unauthor') >= 0) {
    throw new RsiError(RsiErrorKind.AUTH, '登录已失效，请重新登录（' + joined + '）', 401);
  }
  if (joined.indexOf('4235') >= 0 || lower.indexOf('registration') >= 0) {
    throw new RsiError(RsiErrorKind.PARSE, 'RSI 要求验证码，暂时操作不了，稍后再试（' + joined + '）');
  }
  throw new RsiError(RsiErrorKind.PARSE, prefix + joined);
}

/** 解析购物车快照；errors/缺字段显式抛错，不吞。 */
export function parseCartSnapshot(body: string): CartSnapshot {
  let root: Record<string, Object> = {};
  try { root = JSON.parse(body) as Record<string, Object>; }
  catch (e) {
    throw new RsiError(RsiErrorKind.PARSE, '购物车解析失败：响应非 JSON：' + snippet(body));
  }
  throwIfCartErrors(root, body, '购物车错误：');
  const data: Record<string, Object> = obj(root['data']);
  const cart: Record<string, Object> = obj(obj(data['store'])['cart']);
  if (data['store'] === undefined || cart['totals'] === undefined) {
    throw new RsiError(RsiErrorKind.PARSE, '购物车解析失败：响应缺少 data.store.cart.totals');
  }
  const totals: Record<string, Object> = obj(cart['totals']);
  const credits: Record<string, Object> = obj(totals['credits']);
  const ledger: Record<string, Object> = obj(obj(obj(data['customer'])['ledger'])['amount']);
  const lines: CartLine[] = [];
  let count: number = 0;
  const rawLines: Object | undefined = cart['lineItems'];
  if (Array.isArray(rawLines)) {
    for (const raw of rawLines as Object[]) {
      const r: Record<string, Object> = obj(raw);
      const sku: Record<string, Object> = obj(r['sku']);
      const qty: number = num(r['qty']);
      count += qty;
      let unitCents: number = effective(obj(r['unitPriceWithTax']));
      let totalCents: number = effective(obj(r['totalPriceWithTax']));
      // 兜底互推，避免单价/行总价一头为 $0 与小计对不上
      if (unitCents <= 0 && totalCents > 0 && qty > 0) {
        unitCents = Math.round(totalCents / qty);
      }
      if (totalCents <= 0 && unitCents > 0 && qty > 0) {
        totalCents = unitCents * qty;
      }
      lines.push({
        id: str(r['id']), skuId: str(r['skuId']), identifier: str(r['identifier']),
        title: str(sku['title']),
        image: absolutize(str(obj(obj(sku['media'])['thumbnail'])['storeSmall'])),
        qty: qty,
        unitCents: unitCents,
        totalCents: totalCents,
        isWarbond: sku['isWarbond'] === true
      });
    }
  }
  return {
    lines: lines,
    currency: str(obj(obj(obj(data['store'])['context'])['pricing'])['currencyCode']),
    subtotalCents: num(totals['subTotal']), totalCents: num(totals['total']),
    discountCents: num(totals['discount']), shippingCents: num(totals['shipping']),
    taxCents: num(obj(totals['tax1'])['amount']) + num(obj(totals['tax2'])['amount']),
    creditAppliedCents: num(credits['amount']),
    creditMaxCents: num(credits['maxApplicable']),
    creditApplicable: credits['applicable'] === true,
    balanceCents: num(ledger['value']), count: count
  };
}

/** mutation 成功确认：字段必须为 true，否则显式抛错（原版 cart_operation_error 语义）。 */
export function parseCartMutation(body: string, field: string): void {
  let root: Record<string, Object> = {};
  try { root = JSON.parse(body) as Record<string, Object>; }
  catch (e) {
    throw new RsiError(RsiErrorKind.PARSE, '购物车操作失败：响应非 JSON：' + snippet(body));
  }
  throwIfCartErrors(root, body, '购物车操作错误：');
  const result: Object | undefined =
    obj(obj(obj(obj(obj(root['data'])['store'])['cart'])['mutations']))[field];
  if (result !== true) {
    throw new RsiError(RsiErrorKind.PARSE,
      '官网未确认购物车更新（' + field + '=' +
      (result === undefined ? '无返回字段' : '' + result) +
      '），请刷新检查；响应：' + snippet(body));
  }
}

/** 信用点输入（美元字符串）→ 美分；非法返回 -1。照 cart_snapshot.dart parseCreditCents。 */
export function parseCreditInput(text: string): number {
  const t: string = text.trim();
  if (t.length === 0) { return -1; }
  const parts: string[] = t.split('.');
  if (parts.length > 2) { return -1; }
  for (const p of parts) {
    if (p.length === 0) { return -1; }
    for (let i = 0; i < p.length; i++) {
      const c: string = p.charAt(i);
      if (c < '0' || c > '9') { return -1; }
    }
  }
  if (parts.length === 2 && parts[1].length > 2) { return -1; }
  const whole: number = parseInt(parts[0]);
  const frac: number = parts.length === 2 ? parseInt((parts[1] + '0').substring(0, 2)) : 0;
  return whole * 100 + frac;
}

export class CartService {
  private http: RsiHttpClient;
  constructor(http: RsiHttpClient) { this.http = http; }

  async fetchSnapshot(): Promise<CartSnapshot> {
    const variables: Record<string, Object> = { 'storeFront': 'pledge' };
    return parseCartSnapshot(await this.http.graphql(SNAPSHOT_QUERY, variables));
  }

  private async mutate(field: string, args: string, variables: Record<string, Object>): Promise<void> {
    variables['storeFront'] = 'pledge';
    parseCartMutation(await this.http.graphql(mutationQuery(field, args), variables), field);
  }

  /** add_cart_item.dart：skuId 即目录 item.id，identifier null。 */
  async add(skuId: string, qty: number): Promise<void> {
    if (skuId.length === 0) {
      throw new RsiError(RsiErrorKind.PARSE, '商品编号为空，无法加入购物车');
    }
    if (qty < 1) {
      throw new RsiError(RsiErrorKind.PARSE, '加入数量不合法：' + qty.toString());
    }
    const q: string = `mutation AddCartItemMutation($skuId: ID!, $qty: Int!, $identifier: String) {
      store(name: "pledge") { cart { mutations { add(skuId: $skuId, qty: $qty, identifier: $identifier) } } } }`;
    const variables: Record<string, Object> = { 'skuId': skuId, 'qty': qty };
    parseCartMutation(await this.http.graphql(q, variables), 'add');
  }
  async updateQty(line: CartLine, qty: number): Promise<void> {
    const q: string = `mutation UpdateCartMutation($skuId: ID!, $qty: Int!, $identifier: String, $storeFront: String) {
      store(name: $storeFront) { cart { mutations { update(skuId: $skuId, qty: $qty, identifier: $identifier) } } } }`;
    const variables: Record<string, Object> =
      { 'skuId': line.skuId, 'qty': qty, 'identifier': line.identifier, 'storeFront': 'pledge' };
    parseCartMutation(await this.http.graphql(q, variables), 'update');
  }
  async remove(line: CartLine): Promise<void> {
    const q: string = `mutation RemoveCartMutation($skuId: ID!, $identifier: String, $storeFront: String) {
      store(name: $storeFront) { cart { mutations { remove(skuId: $skuId, identifier: $identifier) } } } }`;
    const variables: Record<string, Object> =
      { 'skuId': line.skuId, 'identifier': line.identifier, 'storeFront': 'pledge' };
    parseCartMutation(await this.http.graphql(q, variables), 'remove');
  }
  async clear(): Promise<void> {
    await this.mutate('clear', '', {});
  }
  /** add_credit.dart：amount 为美元浮点，credit_update 设置抵扣额（可改回 0）。 */
  async applyCredit(cents: number): Promise<void> {
    const q: string = `mutation AddCreditMutation($amount: Float!, $storeFront: String) {
      store(name: $storeFront) { cart { mutations { credit_update(amount: $amount) } } } }`;
    const variables: Record<string, Object> = { 'amount': cents / 100, 'storeFront': 'pledge' };
    parseCartMutation(await this.http.graphql(q, variables), 'credit_update');
  }
}
