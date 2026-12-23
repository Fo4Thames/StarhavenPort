/**
 * 萌新首飞任务链：一步步打勾，从出生到第一笔钱。
 * 数据口径 Alpha 4.10.3 核对（RSI 官方指南 + 任务数据库），
 * 报酬以游戏内合同面板为准；进度存本地。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../core/AppState';

interface FlightStep {
  title: string;
  detail: string;
}

const STEPS: FlightStep[] = [
  { title: '1. 选出生城（Stanton 四城）',
    detail: '区域18/新巴贝奇换乘少；洛维尔在系统中心但当前版本电车偶发把人甩出车门；奥里森景色好但换乘最多。新手别选 Pyro/Nyx。' },
  { title: '2. 做完新手教程三连',
    detail: 'Tutorial - Your First Steps → Your First Outing → Your First Flight（40,000，借你一台 C8 Pisces 练飞，不是你的船；前两段报酬以游戏内为准）。教程一次性，千万别点 Abandon 放弃，放弃了接不回来。' },
  { title: '3. 记住基础键',
    detail: 'Y 下床 · WASD 移动 · F 交互 · I 背包 · F1 mobiGlas · F2 星图。' },
  { title: '4. 绑医院（再生点）',
    detail: '默认再生点就是出生城医院。想改：去医院找 Regeneration Terminal（不是普通 check-in 终端），F 交互选 Transfer Imprint。跑合同前先确认绑在就近医院。' },
  { title: '5. 去太空港取自己的船（ASOP）',
    detail: '按城市路线图坐车到太空港，黄色 ASOP 终端 F 交互，先 Deliver 再 Retrieve，记下机库编号，乘电梯过去登船。终端不显示 Deliver 就换一台。' },
  { title: '6. 起飞',
    detail: '坐进驾驶座，Right Alt+R（Flight Ready）启动引擎。Alt+N 联系塔台申请起飞。Space 上升、Left Ctrl 下降，出库慢速，离开后按 N 收起落架。N 是起落架，Alt+N 才是塔台，别按错。' },
  { title: '7. 量子航行',
    detail: '飞出大气层（高度标记消失）后 F2 星图选目的地 Route，再按 B 切 NAV 模式，鼠标中键切 QT，对准标记等校准 100%，按住左键跳跃。机库和大气层里不能量子。' },
  { title: '8. 降落',
    detail: '距着陆点 5-7km 按 Alt+N 申请，跟着标记飞，N 放起落架，Left Ctrl 缓降，X 刹车。没申请别硬闯禁飞区，会罚款扣船；野外前哨找空停机坪直接落。' },
  { title: '9. 第一份合同：入门配送评估（5,000-6,000）',
    detail: 'F1 合同管理器，只看 General/Verified 合法合同。Covalex Evaluation 6,000 / UDM、Red Wind 5,750 / Ling Family 5,000，取一个包裹送到。带手持牵引枪。Personal/Unverified 可能是非法任务，别碰。' },
  { title: '10. 刷本地配送线（4,750-15,500/个）',
    detail: '解锁 Jr. Runner 后接 Local Delivery Route，小箱配送无战斗，可叠同区域合同。先接 1-2 个熟悉流程。' },
  { title: '11. 有 6 SCU 货舱再接大单（50,250）',
    detail: 'Opportunity for Independent Cargo Hauler 要装 6 个 1 SCU 箱子。原装小船货舱不够别接，超时未交会被当盗窃。' },
  { title: '12. 想打架再考赏金证（4,000 起）',
    detail: 'Tracker Training Permit Certification 4,000，极低风险目标。地堡、非法任务、采矿回收都等熟练了再说。' },
  { title: '13. 下线前落库',
    detail: '把船 Store Vehicle 落库再下线，别在飞船床上直接下线（当前版本有 30k 问题）。改过装备记得 ASOP 里 Insure Loadout，Claim 只赔船体和投保的装备。' }
];

@Entry
@Component
struct FirstFlightPage {
  @StorageLink('firstFlightDone') doneRaw: string = '';

  private isDone(i: number): boolean {
    return this.doneRaw.split(',').indexOf('' + i) >= 0;
  }

  private toggle(i: number): void {
    const parts: string[] = this.doneRaw.length > 0 ? this.doneRaw.split(',') : [];
    const key: string = '' + i;
    const idx: number = parts.indexOf(key);
    if (idx >= 0) { parts.splice(idx, 1); } else { parts.push(key); }
    AppState.instance.setFirstFlightDone(parts.join(','));
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Text('‹ 返回').fontSize(16).fontColor($r('app.color.primary'))
            .onClick(() => { router.back(); })
          Blank()
        }.width('100%')
        Text('萌新首飞任务链').fontSize(28).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).alignSelf(ItemAlign.Start)
        Text('从出生到第一笔钱，一步步打勾。数据按 Alpha 4.10.3 核对，报酬以游戏内合同面板为准。')
          .fontSize(13).fontColor($r('app.color.text_secondary')).alignSelf(ItemAlign.Start)
        ForEach(STEPS, (s: FlightStep, i: number) => {
          Row({ space: 12 }) {
            Text(this.isDone(i) ? '✓' : '○').fontSize(20).width(28).textAlign(TextAlign.Center)
              .fontColor(this.isDone(i) ? '#2EAD33' : $r('app.color.text_secondary'))
            Column({ space: 4 }) {
              Text(s.title).fontSize(16).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
              Text(s.detail).fontSize(13).fontColor($r('app.color.text_secondary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .backgroundColor($r('app.color.card_background')).borderRadius(20)
            .border({ width: 1, color: $r('app.color.card_border') })
            .onClick(() => { this.toggle(i); })
        }, (s: FlightStep) => s.title)
        Blank().height(40)
      }.width('100%').padding({ left: 16, right: 16, top: 52, bottom: 16 })
    }.width('100%').height('100%')
      .backgroundColor($r('app.color.page_background'))
      .scrollBar(BarState.Off)
  }
}
