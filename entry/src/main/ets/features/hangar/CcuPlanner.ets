/**
 * CCU 升级规划（确定性算法）：选起始船/目标船，算差价与分段链路。
 * 数据用终端 Wiki msrp + 商店舰船标价合并（商店价优先，为当前在售标价；
 * 终端补全不在售船）。链路为标价分段：中间船取价格约 1/3、2/3 处的
 * 最近价船，每步差价相加等于总差价。
 * 诚实边界：不含战争债券（Warbond）CCU 优惠、限时折扣与税费，
 * 实际最省链路取决于在售 Warbond CCU，本规划只给标价差价与分段参考，
 * 页面明示，不冒充最优解。
 */
import { TerminalItem, ShopItem } from '../../models/Models';

export interface CcuShip {
  name: string;
  chineseName: string;
  priceCents: number;
  /** 价格来源：商店标价 / 终端标价 */
  source: string;
}

export interface CcuStep {
  fromName: string;
  toName: string;
  diffCents: number;
}

export interface CcuPlan {
  fromShip: CcuShip;
  toShip: CcuShip;
  totalDiffCents: number;
  /** 直升一步 */
  direct: CcuStep[];
  /** 分段链路（无合适中间船时与直升相同） */
  chain: CcuStep[];
  note: string;
}

function norm(name: string): string {
  return name.toLowerCase().trim().replace(/\s+/g, ' ');
}

/** 合并终端+商店船价表：同名（或商店名带厂商前缀）合并，商店价优先。纯函数，mock 镜像。 */
export function buildCcuShips(terminal: TerminalItem[], shopShips: ShopItem[]): CcuShip[] {
  const ships: CcuShip[] = [];
  for (const t of terminal) {
    if (t.usdPriceCents > 0 && t.name.length > 0) {
      ships.push({
        name: t.name,
        chineseName: t.chineseName.length > 0 ? t.chineseName : t.name,
        priceCents: t.usdPriceCents,
        source: '终端标价'
      });
    }
  }
  for (const s of shopShips) {
    if (s.priceCents <= 0 || s.name.length === 0) { continue; }
    const sn: string = norm(s.name);
    let hit: CcuShip | undefined = undefined;
    for (const ship of ships) {
      const tn: string = norm(ship.name);
      if (sn === tn || sn.endsWith(' ' + tn)) {
        if (hit === undefined || tn.length > norm(hit.name).length) { hit = ship; }
      }
    }
    if (hit !== undefined) {
      hit.priceCents = s.priceCents;
      hit.source = '商店标价';
      if (s.chineseName.length > 0 && s.chineseName !== s.name) {
        hit.chineseName = s.chineseName;
      }
    } else {
      ships.push({
        name: s.name,
        chineseName: s.chineseName.length > 0 ? s.chineseName : s.name,
        priceCents: s.priceCents,
        source: '商店标价'
      });
    }
  }
  ships.sort((a: CcuShip, b: CcuShip) => a.priceCents - b.priceCents);
  return ships;
}

function nearestPriced(ships: CcuShip[], targetCents: number,
  lowCents: number, highCents: number, exclude: string[]): CcuShip | undefined {
  let best: CcuShip | undefined = undefined;
  let bestGap: number = -1;
  for (const ship of ships) {
    if (ship.priceCents <= lowCents || ship.priceCents >= highCents) { continue; }
    if (exclude.indexOf(ship.name) >= 0) { continue; }
    const gap: number = Math.abs(ship.priceCents - targetCents);
    if (best === undefined || gap < bestGap) {
      best = ship;
      bestGap = gap;
    }
  }
  return best;
}

/**
 * 算规划。目标价须高于起始价（CCU 只能升不能降），同船/无价/倒挂显式抛错。
 * 纯函数，mock 镜像。
 */
export function planCcu(ships: CcuShip[], fromName: string, toName: string): CcuPlan {
  let fromShip: CcuShip | undefined = undefined;
  let toShip: CcuShip | undefined = undefined;
  for (const ship of ships) {
    if (ship.name === fromName) { fromShip = ship; }
    if (ship.name === toName) { toShip = ship; }
  }
  if (fromShip === undefined) {
    throw new Error('起始船不在价表中：' + fromName);
  }
  if (toShip === undefined) {
    throw new Error('目标船不在价表中：' + toName);
  }
  if (fromShip.name === toShip.name) {
    throw new Error('起始船和目标船是同一艘，无需升级');
  }
  if (toShip.priceCents <= fromShip.priceCents) {
    throw new Error('目标船标价不高于起始船，CCU 只能向上升级，换一艘更贵的');
  }
  const total: number = toShip.priceCents - fromShip.priceCents;
  const direct: CcuStep[] = [{
    fromName: fromShip.name, toName: toShip.name, diffCents: total
  }];
  // 分段链路：1/3、2/3 价格点最近价中间船（须严格递增）
  const mids: CcuShip[] = [];
  const third: number = fromShip.priceCents + Math.floor(total / 3);
  const twoThird: number = fromShip.priceCents + Math.floor(total * 2 / 3);
  const mid1: CcuShip | undefined = nearestPriced(
    ships, third, fromShip.priceCents, toShip.priceCents,
    [fromShip.name, toShip.name]);
  if (mid1 !== undefined) { mids.push(mid1); }
  const mid2: CcuShip | undefined = nearestPriced(
    ships, twoThird,
    mid1 !== undefined ? mid1.priceCents : fromShip.priceCents,
    toShip.priceCents,
    [fromShip.name, toShip.name, mid1 !== undefined ? mid1.name : '']);
  if (mid2 !== undefined) { mids.push(mid2); }
  const chainShips: CcuShip[] = [fromShip].concat(mids).concat([toShip]);
  const chain: CcuStep[] = [];
  for (let i = 0; i + 1 < chainShips.length; i++) {
    chain.push({
      fromName: chainShips[i].name,
      toName: chainShips[i + 1].name,
      diffCents: chainShips[i + 1].priceCents - chainShips[i].priceCents
    });
  }
  return {
    fromShip: fromShip,
    toShip: toShip,
    totalDiffCents: total,
    direct: direct,
    chain: chain,
    note: '按标价差价估算，不含战争债券 CCU 优惠、限时折扣与税费；' +
      '分段链路总价与直升相同，实际最省取决于在售 Warbond CCU。'
  };
}
