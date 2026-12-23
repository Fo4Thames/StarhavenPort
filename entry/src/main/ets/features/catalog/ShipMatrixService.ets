/**
 * 舰船图鉴（首版线）：Star Citizen Wiki 公共 API Ship Matrix，免登录。
 * 依据拆解报告 4.2。商店目录 GraphQL 线（需登录）后置，见 README TODO。
 */
import { RsiHttpClient } from '../../core/http/RsiHttpClient';
import { ShipMatrixVehicle } from '../../models/Models';
import { RsiError, RsiErrorKind } from '../../core/errors/LoginError';

const WIKI_BASE: string = 'https://api.star-citizen.wiki';

interface WikiVehicleRaw {
  id?: number;
  name?: string;
  slug?: string;
  productionStatus?: string;
  size?: string;
  cargoCapacity?: number;
  msrp?: number;
  pledgeUrl?: string;
  description?: string;
  manufacturer?: WikiManufacturerRaw;
}
interface WikiManufacturerRaw {
  name?: string;
}

interface WikiPageRaw {
  data?: WikiVehicleRaw[];
}

export class ShipMatrixService {
  private http: RsiHttpClient;

  constructor(http: RsiHttpClient) {
    this.http = http;
  }

  /** 分页拉全量（page[size]=200，上限 20 页，照原版） */
  async fetchAll(): Promise<ShipMatrixVehicle[]> {
    const all: ShipMatrixVehicle[] = [];
    for (let page = 1; page <= 20; page++) {
      const url = WIKI_BASE + '/api/shipmatrix/vehicles?page[number]=' + page.toString() +
        '&page[size]=200';
      const result = await this.http.publicGet(url);
      if (result.status !== 200) {
        throw new RsiError(RsiErrorKind.HTTP, '图鉴接口返回 ' + result.status.toString(),
          result.status);
      }
      let parsed: WikiPageRaw;
      try {
        parsed = JSON.parse(result.body) as WikiPageRaw;
      } catch (e) {
        throw new RsiError(RsiErrorKind.PARSE, '图鉴数据解析失败');
      }
      const rows = parsed.data ?? [];
      if (rows.length === 0) {
        break;
      }
      for (const r of rows) {
        all.push({
          id: r.id ?? 0,
          name: r.name ?? '',
          slug: r.slug ?? '',
          manufacturer: r.manufacturer?.name ?? '',
          productionStatus: r.productionStatus ?? '',
          size: r.size ?? '',
          cargoCapacity: r.cargoCapacity ?? 0,
          msrp: r.msrp ?? 0,
          pledgeUrl: r.pledgeUrl ?? '',
          description: r.description ?? ''
        });
      }
      if (rows.length < 200) {
        break;
      }
    }
    // TODO: 按游戏版本本地快照缓存（filesDir），避免每次全量拉取
    return all;
  }
}
