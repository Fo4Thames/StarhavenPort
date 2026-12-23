/**
 * 路线图数据（沙盘试版）：四大出生点城市内关键地点 + 星系间航线。
 * 数据口径：Alpha 4.10.x（2026-12 核对 RSI 官方城市路线指南与 SC Wiki 地点条目）。
 * 坐标为沙盘示意布局（非游戏内比例/方位），地点与交通方式为真实游戏内容；
 * 店铺库存、任务 NPC 位置随版本变动，页面明示以游戏内为准。
 */

export const ROUTE_DATA_VERSION: string = 'Alpha 4.10.x · 2026-12 核对';

export interface RouteNode {
  id: string;
  name: string;      // 中文名
  en: string;        // 英文原名（游戏内标识）
  kind: string;      // hab/spaceport/transit/medical/shop/district/garage/gate/system
  icon: string;      // 节点徽标字
  x: number;         // 沙盘示意坐标 0..1
  y: number;
  desc: string;      // 一句话用途
  detail: string;    // 关键信息（店铺/服务/注意事项）
}

export interface RouteLeg {
  from: string;
  to: string;
  mode: string;      // 步行/地铁/穿梭机/电梯/量子航行/跳跃点
  note: string;      // 怎么走（一句话）
}

export interface CityRoute {
  id: string;
  name: string;
  en: string;
  planet: string;
  accent: string;
  tagline: string;
  warning: string;
  tips: string[];
  mapUrl: string;      // 高清俯瞰/官方地图底图（本地打包，local: 标识）
  mapCredit: string;   // 底图来源与许可标注
  nodes: RouteNode[];
  legs: RouteLeg[];
}

export interface PlannedRoute {
  nodeIds: string[];
  legs: RouteLeg[];
}

const LORVILLE: CityRoute = {
  id: 'lorville', name: '洛维尔', en: 'Lorville', planet: '赫斯顿 Hurston · Stanton I',
  accent: '#E8A33D', tagline: '赫斯顿动力公司城 ·  Stanton 中心位置，去哪都近',
  warning: '城内禁飞区，只能在 Teasa 太空港起降；城外空气污染，出城穿好防护。',
  tips: ['禁飞区：只能在 Teasa 太空港起降，别往城区飞，会被防空打下来', '城内可呼吸不用穿宇航服；空气污染，出城建议戴头盔/面罩', 'Metro Center 和 Central Station 是两个不同的站，别搞混', 'Perimeter 线只去城门和地面车库，在 Metro Center 别上错', '上车前看站台屏方向（终点站名），坐过站环线会绕回来', '当前版本地铁偶发把人甩出车门，上车后站离车门'],
  mapUrl: 'local:map_lorville',
  mapCredit: '底图：Lorville 地铁俯瞰图 T00dled00（Star Citizen Wiki）CC BY-SA 4.0，Stanton Beacon 适配标注；Star Citizen IP © Cloud Imperium',
  nodes: [
    { id: 'hab', name: 'L19 公寓', en: 'L19 Residences', kind: 'hab', icon: '家', x: 0.20, y: 0.70,
      desc: '出生 / 重生点', detail: '电梯下到地面层出楼，步行去 Metro Center 坐车。' },
    { id: 'metro', name: '地铁中心', en: 'Metro Center', kind: 'transit', icon: '站', x: 0.40, y: 0.58,
      desc: '全城交通枢纽', detail: 'Spaceport Line 往 Teasa 方向 1 站到太空港；Central Line 往 Central Station 1 站到 CBD；Perimeter Line 去城门。上车前看站牌方向（终点站名）。' },
    { id: 'workers', name: '工人区广场', en: 'Leavsden Square', kind: 'district', icon: '区', x: 0.20, y: 0.40,
      desc: '生活区核心', detail: 'Tammany and Sons（护甲/服装）、M&V 酒吧、回收处置 Reclamation & Disposal 都在这一片。' },
    { id: 'hospital', name: '医院', en: 'Maria Pure of Heart', kind: 'medical', icon: '医', x: 0.40, y: 0.30,
      desc: '治疗 / 重生绑定', detail: '工人区内，跟着医疗十字标识走；建议进城先来绑定重生点。' },
    { id: 'cbd', name: '中央商务区', en: 'Central Business District', kind: 'district', icon: '商', x: 0.66, y: 0.28,
      desc: '赫斯顿动力总部', detail: 'HD Showcase 旗舰店、Transfers 商品交易所（TDD 卖货）在总部大楼脚下。' },
    { id: 'teasa', name: 'Teasa 太空港', en: 'Teasa Spaceport', kind: 'spaceport', icon: '港', x: 0.70, y: 0.60,
      desc: '取船 / 起降', detail: '过海关后 ASOP 终端取船；New Deal 买船展厅、租船都在航站楼里。' },
    { id: 'gate', name: '城门车库', en: 'City Gates 01-06', kind: 'garage', icon: '车', x: 0.88, y: 0.84,
      desc: '地面载具出入口', detail: '六座城门都有车库和 ASOP，开地面载具出城走这里，别去太空港。' },
    { id: 'admin', name: '行政 / 回收', en: 'Admin & Reclamation', kind: 'shop', icon: '办', x: 0.08, y: 0.16,
      desc: '行政办公室与回收处置', detail: '卖回收物、接灰色合同找 Clovus Darneely（Reclamation & Disposal）。' }
  ],
  legs: [
    { from: 'hab', to: 'metro', mode: '步行', note: '出 L19 公寓，往 Leavsden Square 方向步行，跟 Metro Center 站牌进站' },
    { from: 'hab', to: 'workers', mode: '步行', note: '公寓旁就是工人区广场' },
    { from: 'workers', to: 'hospital', mode: '步行', note: '广场边跟医疗十字标识' },
    { from: 'workers', to: 'admin', mode: '步行', note: '工人区内步行可达' },
    { from: 'metro', to: 'teasa', mode: '地铁 · Spaceport Line', note: '在 Metro Center 乘 Spaceport Line，往 Teasa Spaceport Station 方向（终点站），坐 1 站下车，出站过海关到 ASOP 取船' },
    { from: 'metro', to: 'cbd', mode: '地铁 · Commerce Line（换乘）', note: 'Metro Center 乘 Spaceport Line 往 Teasa 方向 1 站，换 Commerce Line 往 Central Station 方向 1 站，进总部大楼；别把 Central Station 和 Central Line 搞混' },
    { from: 'metro', to: 'gate', mode: '地铁 · Perimeter Line', note: '在 Metro Center 乘 Perimeter Line，看站牌选离目标城门近的方向（East/West），到站后步行去车库 ASOP' }
  ]
};

const ORISON: CityRoute = {
  id: 'orison', name: '奥里森', en: 'Orison', planet: '十字军 Crusader · Stanton II（气态巨行星云端）',
  accent: '#56B8E6', tagline: '云端浮空城 · 十字军工业造船中心，风景全 Stanton 最好',
  warning: '平台之间靠穿梭机，别乱跳——掉下去就是云海。无地面载具车库。',
  tips: ['平台不是停机坪，只能在 August Dunlow 太空港起降', 'Providence 不是太空港：到站后乘右侧电梯，选 August Dunlow Spaceport', '城内不用穿宇航服', '平台之间靠穿梭机，别乱跳，掉下去就是云海', '电梯里选目的地名字，不用管楼层'],
  mapUrl: 'local:map_orison',
  mapCredit: '底图：Orison Overhead Map（Star Citizen Wiki，2715px 俯瞰标注图，本地打包）；Star Citizen IP © Cloud Imperium',
  nodes: [
    { id: 'hab', name: '绿圈公寓', en: 'Greencircle Habs', kind: 'hab', icon: '家', x: 0.20, y: 0.68,
      desc: '出生 / 重生点', detail: '电梯下到 Green Circle 大堂，出门左转进 Cloudview 中心。' },
    { id: 'cloudview', name: '云景中心', en: 'Cloudview Center', kind: 'district', icon: '区', x: 0.42, y: 0.52,
      desc: '商业与居住枢纽', detail: 'Stratus 购物中心、Voyager 酒吧、TDD 都在这；穿梭机站就在大堂外右侧。' },
    { id: 'hospital', name: '综合医院', en: 'Orison General Hospital', kind: 'medical', icon: '医', x: 0.20, y: 0.32,
      desc: '治疗 / 重生绑定', detail: 'Cloudview 平台上，跟医疗十字标识走。' },
    { id: 'showroom', name: '十字军展厅', en: 'Crusader Showroom', kind: 'shop', icon: '商', x: 0.58, y: 0.30,
      desc: '买十字军的船', detail: 'C2/M2/A2、星际跑者等十字军舰船展厅，旁边 Stratus 买装备服装。' },
    { id: 'providence', name: '普罗维登斯平台', en: 'Providence Platform', kind: 'transit', icon: '站', x: 0.74, y: 0.54,
      desc: '造船厂平台 · 去太空港的中转', detail: '穿梭机到站后跟标识找电梯，选 August Dunlow Spaceport。' },
    { id: 'surplus', name: '工业区商店', en: 'Providence Surplus', kind: 'shop', icon: '店', x: 0.88, y: 0.32,
      desc: '零件与改装', detail: 'Providence Surplus、Cousin Crow 定制改装、Covalex 物流都在工业平台。' },
    { id: 'dunlow', name: '邓洛太空港', en: 'August Dunlow Spaceport', kind: 'spaceport', icon: '港', x: 0.74, y: 0.82,
      desc: '取船 / 起降', detail: '机库电梯旁就是 ASOP 取船终端；蜘蛛形平台，空中很好认。' },
    { id: 'vision', name: '会展中心', en: 'Vision Center', kind: 'district', icon: '展', x: 0.90, y: 0.74,
      desc: '展会平台', detail: 'IAE 等展会举办地，平时以观景为主。' }
  ],
  legs: [
    { from: 'hab', to: 'cloudview', mode: '步行', note: '大堂出门进 Cloudview' },
    { from: 'cloudview', to: 'hospital', mode: '步行', note: '同一平台跟医疗标识' },
    { from: 'cloudview', to: 'showroom', mode: '步行', note: 'Stratus 购物中心一带' },
    { from: 'cloudview', to: 'providence', mode: '穿梭机 · Skyway', note: '云景中心大堂外 Skyway 站台，乘 Main Line 往 Providence 方向，看倒计时上车' },
    { from: 'providence', to: 'surplus', mode: '步行', note: '工业平台内步行' },
    { from: 'providence', to: 'dunlow', mode: '电梯', note: 'Providence 平台跟标识找电梯，选 August Dunlow Spaceport，下到太空港大厅 ASOP 取船' },
    { from: 'dunlow', to: 'vision', mode: '穿梭机 · Skyway', note: '乘 Main Line 往 Vision Center 方向，到会展平台站下车' }
  ]
};

const NEW_BABBAGE: CityRoute = {
  id: 'newbabbage', name: '新巴贝奇', en: 'New Babbage', planet: '微科 microTech · Stanton IV（冰原）',
  accent: '#9FD8FF', tagline: '高科技冰雪之城 · 布局最规整，新手友好',
  warning: '城外极寒，没穿防寒护甲出城会冻死；位于 Stanton 边缘，长途航行偏远。',
  tips: ['穹顶城区禁飞，只能在冰湖对岸的太空港起降', '城外冰湖极寒，没穿防寒护甲出城会冻死；城内和地铁里不用', 'The Plaza 不是车站，是步行区：坐到 The Commons 下车走过去', 'Tobin Expo Center 只在大型活动期间加站，平时没有这一站', '环线看站台屏方向，往 Spaceport 方向第一站下'],
  mapUrl: 'local:map_newbabbage',
  mapCredit: '底图：New Babbage 交通图，游戏内截图 © Stanton Beacon；Star Citizen IP © Cloud Imperium',
  nodes: [
    { id: 'hab', name: '巢穴公寓', en: 'The Nest / Aspire Grand', kind: 'hab', icon: '家', x: 0.22, y: 0.64,
      desc: '出生 / 重生点', detail: 'Aspire Grand 大楼里，电梯下到地面层去 Metroloop 站。' },
    { id: 'hospital', name: '医院', en: 'Brentworth Care Center', kind: 'medical', icon: '医', x: 0.40, y: 0.42,
      desc: '治疗 / 重生绑定', detail: '就在 Aspire Grand 内，出生后顺路先绑定。' },
    { id: 'commons', name: '穹顶区', en: 'The Commons', kind: 'district', icon: '区', x: 0.58, y: 0.60,
      desc: '商业社交核心', detail: '双穹顶商业区，地面出口和车库入口也在这里。' },
    { id: 'shops', name: '装备商店街', en: 'Omega Pro / CenterMass', kind: 'shop', icon: '商', x: 0.74, y: 0.38,
      desc: '买组件与武器', detail: 'Omega Pro 舰船组件、CenterMass 武器、Shubin 采矿装备、Factory Line 买 mobiGlas。' },
    { id: 'promenade', name: '长廊', en: 'The Promenade', kind: 'district', icon: '廊', x: 0.58, y: 0.20,
      desc: '娱乐观景区', detail: '玻璃天桥连到穹顶区，Wally 酒吧一带。' },
    { id: 'expo', name: '托宾会展中心', en: 'Tobin Expo Center', kind: 'district', icon: '展', x: 0.36, y: 0.84,
      desc: '展会场馆', detail: 'IAE 展会举办地，Metroloop Grand Line 可达。' },
    { id: 'spaceport', name: '星际太空港', en: 'NB Interstellar Spaceport', kind: 'spaceport', icon: '港', x: 0.88, y: 0.72,
      desc: '取船 / 起降', detail: '冰湖对岸山体里；从公寓乘 Grand Line 往 Spaceport 方向第一站，过安检上楼 ASOP 取船。' },
    { id: 'garage', name: '地面车库', en: 'Surface Garages', kind: 'garage', icon: '车', x: 0.88, y: 0.48,
      desc: '地面载具出入口', detail: '太空港旁和穹顶区都有车库；出城务必穿防寒护甲。' }
  ],
  legs: [
    { from: 'hab', to: 'hospital', mode: '电梯 / 步行', note: '同一栋 Aspire Grand 内' },
    { from: 'hab', to: 'commons', mode: '地铁 · Metroloop', note: 'Aspire Grand 站乘 Grand Line，往 New Babbage Interstellar Spaceport 方向，坐 1 站在 The Commons 下车' },
    { from: 'hab', to: 'spaceport', mode: '地铁 · Grand Line', note: 'Aspire Grand 站乘 Grand Line，往 New Babbage Interstellar Spaceport 方向（终点站），第一站下车（环线往 Spaceport 方向，以站台屏为准），过安检上楼 ASOP 取船' },
    { from: 'commons', to: 'shops', mode: '步行', note: '穹顶区内商店街' },
    { from: 'commons', to: 'promenade', mode: '步行 · 玻璃天桥', note: '天桥俯瞰全城' },
    { from: 'commons', to: 'expo', mode: '地铁 · Metroloop', note: 'The Commons 站乘 Grand Line，活动期间增停 Tobin Expo Center；非活动期无此站' },
    { from: 'commons', to: 'garage', mode: '步行 · 地面出口', note: '穹顶区地面出口旁车库' },
    { from: 'spaceport', to: 'garage', mode: '步行', note: '太空港旁车库' }
  ]
};

const AREA18: CityRoute = {
  id: 'area18', name: '区域18', en: 'Area18', planet: '弧光公司 ArcCorp · Stanton III（城市星球）',
  accent: '#FF7EB6', tagline: '霓虹不夜城 · 商业最密集，逛街买装备首选',
  warning: '太空港在城外西侧，空中接近时云层厚、难找；认准红色大平顶。',
  tips: ['城区禁飞，只能在 Y 形 Riker 太空港起降', '城内可呼吸不用穿宇航服，空气污染出城建议戴头盔', 'Zone 1/2/3 是步行商业区，不是车站', 'Cityflight 只有一条线：广场 ⇄ 太空港，1 站直达', '活动期间可能加 Bevic Convention Center 站，以站台屏为准'],
  mapUrl: 'local:map_area18',
  mapCredit: '底图：星泊港自绘全城沙盘（布局依社区城市图 Citho）；Star Citizen IP © Cloud Imperium',
  nodes: [
    { id: 'hab', name: '阿迪拉瀑布公寓', en: 'Adira Falls', kind: 'hab', icon: '家', x: 0.74, y: 0.60,
      desc: '出生 / 重生点', detail: '电梯下到地面层，右转穿窄巷去 ArcCorp 广场。' },
    { id: 'zone1', name: '一区商店', en: 'Zone 1', kind: 'shop', icon: '店', x: 0.61, y: 0.76,
      desc: '服装与武器', detail: 'Casaba Outlet 服装、Cubby Blast 武器护甲。' },
    { id: 'plaza', name: '弧光广场', en: 'ArcCorp Plaza', kind: 'district', icon: '区', x: 0.47, y: 0.53,
      desc: '全城枢纽', detail: 'IO-North 塔下广场，通往各区和 CityFlight 站；跟广场标识走不会迷路。' },
    { id: 'hospital', name: '医院', en: 'Empire Health Services', kind: 'medical', icon: '医', x: 0.57, y: 0.43,
      desc: '治疗 / 重生绑定', detail: '广场边，医疗十字标识很显眼。' },
    { id: 'centermass', name: 'IO-North 塔', en: 'CenterMass / Admin', kind: 'shop', icon: '塔', x: 0.46, y: 0.66,
      desc: '武器与行政', detail: 'CenterMass 武器店、行政办公室都在塔楼里。' },
    { id: 'tdd', name: '贸易发展部', en: 'TDD / Jobwell', kind: 'shop', icon: '贸', x: 0.37, y: 0.51,
      desc: '卖货 / 接官方活', detail: 'Jobwell 大楼：TDD 卖商品，官方任务机会也在这。' },
    { id: 'zone2', name: '二区商店', en: 'Zone 2', kind: 'shop', icon: '商', x: 0.93, y: 0.55,
      desc: '买船与零件', detail: 'Astro Armada 船店、Dumper’s Depot 零件店。' },
    { id: 'riker', name: '赖克纪念太空港', en: 'Riker Memorial Spaceport', kind: 'spaceport', icon: '港', x: 0.03, y: 0.50,
      desc: '取船 / 起降', detail: '广场下楼梯进 CityFlight，右支线 Spaceport 站台，第一站下过海关 ASOP 取船。' }
  ],
  legs: [
    { from: 'hab', to: 'plaza', mode: '步行', note: '右转穿窄巷到广场' },
    { from: 'hab', to: 'zone1', mode: '步行', note: '公寓旁一区小广场' },
    { from: 'zone1', to: 'plaza', mode: '步行', note: '跟广场标识走' },
    { from: 'plaza', to: 'hospital', mode: '步行', note: '广场边医疗标识' },
    { from: 'plaza', to: 'centermass', mode: '步行', note: '进 IO-North 塔楼' },
    { from: 'plaza', to: 'tdd', mode: '步行', note: 'Jobwell 大楼' },
    { from: 'plaza', to: 'zone2', mode: '步行', note: '广场通往二区' },
    { from: 'plaza', to: 'riker', mode: '空轨 · AC CityFlight', note: '弧光广场下楼梯进 Cityflight Transit，往 Riker Memorial Spaceport 方向，坐 1 站直达（中间不停），出站过海关 ASOP 取船' }
  ]
};

export const CITIES: CityRoute[] = [LORVILLE, ORISON, NEW_BABBAGE, AREA18];

/** 星系航线沙盘节点：Stanton 四城 + 跳跃点 + Pyro/Nyx 枢纽（示意布局） */
export const INTER_MAP_URL: string = 'local:map_inter';
export const INTER_MAP_CREDIT: string = '底图：RSI 官方 Stanton 星图 © Cloud Imperium / Roberts Space Industries';

export const INTER_NODES: RouteNode[] = [
  { id: 'orison', name: '奥里森', en: 'Orison · Crusader', kind: 'system', icon: '奥', x: 0.16, y: 0.30,
    desc: '十字军云端城', detail: '轨道站 Seraphim；Yela 的 Grim HEX 在附近（灰色地带）。' },
  { id: 'lorville', name: '洛维尔', en: 'Lorville · Hurston', kind: 'system', icon: '洛', x: 0.30, y: 0.68,
    desc: 'Stanton 中心', detail: '轨道站 Everus Harbor；位置居中，长途出发前补给方便。' },
  { id: 'area18', name: '区域18', en: 'Area18 · ArcCorp', kind: 'system', icon: '区', x: 0.50, y: 0.26,
    desc: '商业枢纽', detail: '轨道站 Baijini Point。' },
  { id: 'newbabbage', name: '新巴贝奇', en: 'New Babbage · microTech', kind: 'system', icon: '新', x: 0.60, y: 0.64,
    desc: 'Stanton 边缘', detail: '轨道站 Port Tressler；去 Nyx 方向相对顺路。' },
  { id: 'pyro-gate', name: '派罗跳跃点', en: 'Stanton → Pyro Jump Point', kind: 'gate', icon: '门', x: 0.76, y: 0.26,
    desc: 'Stanton 侧跳跃点', detail: '星图选 Pyro Jump Point 量子航行过去，按提示对准跳跃隧道穿越（约 2 分钟）。出发前查量子燃料。' },
  { id: 'ruin', name: '废墟站', en: 'Ruin Station · Pyro', kind: 'system', icon: '废', x: 0.92, y: 0.14,
    desc: 'Pyro 枢纽站（无法律）', detail: 'Pyro 无 UEE 法律管辖，玩家冲突多；贵重货物慎入，做好被劫准备。' },
  { id: 'nyx-gate', name: '尼克斯跳跃点', en: 'Stanton → Nyx Jump Point', kind: 'gate', icon: '门', x: 0.76, y: 0.74,
    desc: 'Stanton 侧跳跃点（暂定位置）', detail: 'Alpha 4.4 起开放；官方注明 Stanton→Nyx 跳跃点为暂定位置，后续版本可能移位。' },
  { id: 'levski', name: '列夫斯基', en: 'Levski · Nyx', kind: 'system', icon: '列', x: 0.92, y: 0.86,
    desc: 'Nyx 边境枢纽', detail: 'Delamar 小行星内的定居点，医院与商店齐全，Nyx 内最完整的补给点。' }
];

export const INTER_LEGS: RouteLeg[] = [
  { from: 'lorville', to: 'orison', mode: '量子航行', note: '星图设目的地，NAV 模式对准标记校准后跳跃' },
  { from: 'lorville', to: 'area18', mode: '量子航行', note: 'Stanton 内常规航线' },
  { from: 'lorville', to: 'newbabbage', mode: '量子航行', note: '距离偏长，小船先查量子燃料' },
  { from: 'orison', to: 'area18', mode: '量子航行', note: 'Stanton 内常规航线' },
  { from: 'area18', to: 'newbabbage', mode: '量子航行', note: 'Stanton 内常规航线' },
  { from: 'area18', to: 'pyro-gate', mode: '量子航行', note: '往 Pyro 跳跃点，长途先在轨道站补给' },
  { from: 'lorville', to: 'pyro-gate', mode: '量子航行', note: '往 Pyro 跳跃点，长途先补给' },
  { from: 'pyro-gate', to: 'ruin', mode: '跳跃点穿越', note: '对准隧道穿越进 Pyro，再量子航行到废墟站；无法律星系' },
  { from: 'newbabbage', to: 'nyx-gate', mode: '量子航行', note: '往 Nyx 跳跃点，长途先补给' },
  { from: 'lorville', to: 'nyx-gate', mode: '量子航行', note: '往 Nyx 跳跃点，长途先补给' },
  { from: 'nyx-gate', to: 'levski', mode: '跳跃点穿越', note: '穿越进 Nyx 后量子航行到 Delamar 的列夫斯基' },
  { from: 'ruin', to: 'levski', mode: '跳跃点穿越', note: 'Pyro ↔ Nyx 亦有直达跳跃点，三星系成三角、最多跳一次' }
];

export function cityById(id: string): CityRoute {
  for (const c of CITIES) { if (c.id === id) { return c; } }
  return CITIES[0];
}

export function nodeById(nodes: RouteNode[], id: string): RouteNode | undefined {
  for (const n of nodes) { if (n.id === id) { return n; } }
  return undefined;
}

/** BFS 最少换乘路线（纯数组实现）；无路返回空。 */
export function planRoute(nodes: RouteNode[], legs: RouteLeg[], fromId: string, toId: string): PlannedRoute {
  if (fromId.length === 0 || toId.length === 0 || fromId === toId) {
    return { nodeIds: [], legs: [] };
  }
  if (nodeById(nodes, fromId) === undefined || nodeById(nodes, toId) === undefined) {
    return { nodeIds: [], legs: [] };
  }
  const visited: string[] = [fromId];
  const prevId: string[] = [''];
  const prevLeg: RouteLeg[] = [];
  const queue: string[] = [fromId];
  let head: number = 0;
  while (head < queue.length) {
    const cur: string = queue[head];
    head = head + 1;
    if (cur === toId) {
      break;
    }
    for (const leg of legs) {
      let next: string = '';
      if (leg.from === cur) {
        next = leg.to;
      } else if (leg.to === cur) {
        next = leg.from;
      }
      if (next.length === 0 || visited.indexOf(next) >= 0) {
        continue;
      }
      visited.push(next);
      prevId.push(cur);
      prevLeg.push(leg);
      queue.push(next);
    }
  }
  if (visited.indexOf(toId) < 0) {
    return { nodeIds: [], legs: [] };
  }
  const reverseIds: string[] = [];
  const reverseLegs: RouteLeg[] = [];
  let cur: string = toId;
  while (cur !== fromId) {
    reverseIds.push(cur);
    const idx: number = visited.indexOf(cur);
    if (idx <= 0) {
      return { nodeIds: [], legs: [] };
    }
    const parent: string = prevId[idx];
    const leg: RouteLeg = prevLeg[idx - 1];
    reverseLegs.push({ from: parent, to: cur, mode: leg.mode, note: leg.note });
    cur = parent;
  }
  reverseIds.push(fromId);
  const nodeIds: string[] = [];
  for (let i: number = reverseIds.length - 1; i >= 0; i--) {
    nodeIds.push(reverseIds[i]);
  }
  const outLegs: RouteLeg[] = [];
  for (let i: number = reverseLegs.length - 1; i >= 0; i--) {
    outLegs.push(reverseLegs[i]);
  }
  return { nodeIds: nodeIds, legs: outLegs };
}
