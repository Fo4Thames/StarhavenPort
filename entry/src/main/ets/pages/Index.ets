/**
 * 星泊港主界面：底部五栏 终端 / 商店 / 机库 / 工具 / 我的（首版不做 AI）。
 * 底栏：悬浮中性玻璃胶囊 + 液态高光胶囊；手指按在底栏任意位置，高光中心移到手指正下方并绝对跟随、轻微拉伸、
 * 拖动只悬停预览、大主页停留当前页，松手才切换并弹簧吸附；点击/滑页同样弹簧过渡。
 * Tabs 自带栏压到 0 高度只借页面保活，导航由悬浮栏驱动。
 * API 26 沉浸光感：官方 HdsTabs 悬浮胶囊 + barFloatingStyle systemMaterialEffect
 * (IMMERSIVE + MaterialLevel.ADAPTIVE，档位系统按机型算力自适应)，液态折射高光由系统材质提供；
 * 自定义栏 systemMaterial 真机证实 out of scope 全透明，已弃用。
 * 低版本（<API20 无 HdsTabs）降级旧自定义玻璃栏（绝对跟随/松手切换逻辑保留）。
 */
import { curves } from '@kit.ArkUI';
// TODO(DevEco): BottomTabBarStyle 若 UIDesignKit 未导出，改回 ArkUI 全局类（删此导入项）
import { hdsMaterial, HdsTabs, HdsTabsController } from '@kit.UIDesignKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { TerminalTab } from './tabs/TerminalTab';
import { ShopTab } from './tabs/ShopTab';
import { HangarTab } from './tabs/HangarTab';
import { ToolsTab } from './tabs/ToolsTab';
import { ProfileTab } from './tabs/ProfileTab';

const TAB_LABELS: string[] = ['终端', '商店', '机库', '工具', '我的'];
const TAB_COUNT: number = 5;
const BAR_PADDING: number = 6;
const ITEM_SPACE: number = 2;
const ITEM_HEIGHT: number = 60;
/** 弹簧参数：response 约等于时长感（秒），dampingRatio 0.82 = 临界阻尼附近、轻微回弹不晃 */
const SPRING_RESPONSE: number = 0.38;
const SPRING_DAMPING: number = 0.82;
/** 松手速度投影时间（秒）：落点 = 当前位置 + 速度 * 投影时间，投影量封顶 ±0.6 格 */
const FLING_PROJECT_SEC: number = 0.16;
const FLING_MAX_PROJECT: number = 0.6;
/** 液态拉伸上限：scaleX 1.0→1.08，scaleY 反向微缩到约 0.97 */
const MAX_STRETCH: number = 0.08;
/** 30x30 图标路径：终端=显示器 / 商店=购物袋 / 机库=库房 / 工具=滑杆 / 我的=人像 */
const TAB_ICON_PATHS: string[] = [
  'M3.75 6.25 L26.25 6.25 L26.25 20 L3.75 20 Z M15 20 L15 25 M10 25 L20 25',
  'M6.25 10 L23.75 10 L22.5 25 L7.5 25 Z M11.25 12.5 L11.25 8.75 A3.75 3.75 0 0 1 18.75 8.75 L18.75 12.5',
  'M3.75 25 L3.75 12.5 L15 5 L26.25 12.5 L26.25 25 M10 25 L10 17.5 L20 17.5 L20 25',
  'M5 8.75 L25 8.75 M5 15 L25 15 M5 21.25 L25 21.25',
  'M15 5.625 A4.375 4.375 0 1 1 14.875 5.625 M5.625 25.625 C6.875 20.625 10.625 18.125 15 18.125 C19.375 18.125 23.125 20.625 24.375 25.625'
];


/**
 * 液态玻璃边缘（GPT 方案）：Canvas 渐变描边——上沿白高光、底边弱、左右微色散。
 * TODO(真机): Canvas/RenderingContextSettings 形状；报错降级为普通 border 描边（删本组件引用）。
 */
@Component
struct GlassRim {
  @Prop w: number = 100;
  @Prop h: number = 60;
  @Prop r: number = 28;
  @Prop inner: boolean = false;
  @Prop dark: boolean = true;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private path(w: number, h: number, r: number): void {
    const c = this.ctx;
    const x = 0.75; const y = 0.75; const ww = w - 1.5; const hh = h - 1.5;
    c.beginPath();
    c.moveTo(x + r, y);
    c.lineTo(x + ww - r, y); c.arc(x + ww - r, y + r, r, -Math.PI / 2, 0);
    c.lineTo(x + ww, y + hh - r); c.arc(x + ww - r, y + hh - r, r, 0, Math.PI / 2);
    c.lineTo(x + r, y + hh); c.arc(x + r, y + hh - r, r, Math.PI / 2, Math.PI);
    c.lineTo(x, y + r); c.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5);
    c.closePath();
  }

  private draw(): void {
    const c = this.ctx;
    if (this.w < 4 || this.h < 4) return;
    c.clearRect(0, 0, this.w, this.h);
    const boost = this.inner ? 1.5 : 1;
    // 第一遍：左右色散（左冷蓝 → 透明 → 右暖粉）
    const g1 = c.createLinearGradient(0, 0, this.w, 0);
    g1.addColorStop(0, 'rgba(135,200,255,' + (0.32 * boost).toFixed(2) + ')');
    g1.addColorStop(0.25, 'rgba(135,200,255,0)');
    g1.addColorStop(0.75, 'rgba(252,175,151,0)');
    g1.addColorStop(1, 'rgba(252,175,151,' + (0.25 * boost).toFixed(2) + ')');
    this.path(this.w, this.h, this.r);
    c.strokeStyle = g1; c.lineWidth = this.inner ? 1 : 0.8; c.stroke();
    // 第二遍：纵向高光（上沿亮、底边弱）
    const topA = (this.dark ? 0.55 : 0.85) * boost;
    const g2 = c.createLinearGradient(0, 0, 0, this.h);
    g2.addColorStop(0, 'rgba(255,255,255,' + Math.min(topA, 0.95).toFixed(2) + ')');
    g2.addColorStop(0.35, 'rgba(255,255,255,0.06)');
    g2.addColorStop(1, this.dark ? 'rgba(255,255,255,0.10)' : 'rgba(120,140,170,0.18)');
    this.path(this.w, this.h, this.r);
    c.strokeStyle = g2; c.lineWidth = this.inner ? 1 : 0.8; c.stroke();
  }



  build() {
    Canvas(this.ctx)
      .width(this.w).height(this.h)
      .hitTestBehavior(HitTestMode.None)
      .onReady(() => { this.draw(); })
      .onSizeChange(() => { this.draw(); })
  }
}

/** 开屏动画：星球/空间站定格，站体两侧喷气，苏伦自镜头后带动态模糊飞入定格位 */
@Component
struct SplashOverlay {
  @State shipScale: number = 2.4;
  @State shipY: number = 300;
  @State shipX: number = -90;
  @State shipRotate: number = -14;
  @State shipBlur: number = 0;
  @State shipOpacity: number = 0;
  @State trailOpacity: number = 0;
  @State jetScale: number = 0.2;
  @State jetOpacity: number = 0;
  @State screenOpacity: number = 1;
  @State planetX: number = -78;
  @State planetOpacity: number = 0;
  @State char1: number = 0;
  @State char2: number = 0;
  @State char3: number = 0;
  animated: boolean = true;
  onDone: () => void = () => {};
  aboutToAppear(): void {
    if (!this.animated) {
      this.shipScale = 1; this.shipY = 0; this.shipX = 0; this.shipRotate = 0; this.shipOpacity = 1;
      this.planetX = 78; this.planetOpacity = 1; this.char1 = 1; this.char2 = 1; this.char3 = 1;
      setTimeout(() => {
        animateTo({ duration: 350, curve: Curve.EaseInOut }, () => { this.screenOpacity = 0; });
        setTimeout(() => { this.onDone(); }, 380);
      }, 650);
      return;
    }
    setTimeout(() => {
      animateTo({ duration: 500, curve: Curve.EaseOut }, () => { this.shipOpacity = 1; });
      animateTo({ duration: 1250, curve: curves.cubicBezierCurve(0.12, 0.8, 0.18, 1) }, () => {
        this.shipScale = 1; this.shipY = 0; this.shipX = 0;
        this.shipRotate = 0; this.shipBlur = 0;
      });
      setTimeout(() => {
        animateTo({ duration: 900, curve: Curve.EaseOut }, () => { this.trailOpacity = 0; });
      }, 700);
    }, 200);
    setTimeout(() => {
      animateTo({ duration: 420, curve: Curve.EaseOut }, () => {
        this.jetScale = 1; this.jetOpacity = 0.8;
      });
      this.planetOpacity = 1;
      animateTo({ duration: 800, curve: curves.cubicBezierCurve(0.3, 0.7, 0.2, 1) }, () => { this.planetX = 78; });
      setTimeout(() => { animateTo({ duration: 350 }, () => { this.char1 = 1; }); }, 60);
      setTimeout(() => { animateTo({ duration: 350 }, () => { this.char2 = 1; }); }, 320);
      setTimeout(() => { animateTo({ duration: 350 }, () => { this.char3 = 1; }); }, 580);
      setTimeout(() => {
        animateTo({ duration: 650, curve: Curve.EaseOut }, () => { this.jetOpacity = 0; });
      }, 380);
    }, 850);
    setTimeout(() => {
      animateTo({ duration: 420, curve: Curve.EaseInOut }, () => { this.screenOpacity = 0; });
      setTimeout(() => { this.onDone(); }, 450);
    }, 1950);
  }
  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.splash_bg')).width('100%').height('100%').objectFit(ImageFit.Cover)
      // 空间站两侧喷气：两道细长气流向外扩散淡出
      Row() {
        Column().width(90).height(5).borderRadius(3).backgroundColor('#CFE6F2').blur(6)
        Blank().width(120)
        Column().width(90).height(5).borderRadius(3).backgroundColor('#CFE6F2').blur(6)
      }
      .opacity(this.jetOpacity)
      .scale({ x: this.jetScale, y: 1 })
      .offset({ y: -92 })
      Image($r('app.media.splash_ship'))
        .width(130).aspectRatio(0.75).objectFit(ImageFit.Contain)
        .opacity(this.shipOpacity).blur(this.shipBlur)
        .scale({ x: this.shipScale, y: this.shipScale })
        .rotate({ angle: this.shipRotate })
        .offset({ x: this.shipX, y: 118 + this.shipY })
      Row() {
        Text('星').fontSize(30).fontWeight(FontWeight.Medium).fontColor('#E8F1F8').opacity(this.char1)
        Text('泊').fontSize(30).fontWeight(FontWeight.Medium).fontColor('#E8F1F8').opacity(this.char2).margin({ left: 14 })
        Text('港').fontSize(30).fontWeight(FontWeight.Medium).fontColor('#E8F1F8').opacity(this.char3).margin({ left: 14 })
      }.offset({ y: 250 })
      // 小星球图标：自左向右滑，依次带出三字
      Stack({ alignContent: Alignment.Center }) {
        Column().width(16).height(16).borderRadius(8).border({ width: 1.5, color: '#E8F1F8' })
        Column().width(30).height(8).borderRadius(4).border({ width: 1, color: '#9FC6DC' }).rotate({ angle: -18 })
      }.opacity(this.planetOpacity).offset({ x: this.planetX, y: 250 })
    }
    .width('100%').height('100%')
    .backgroundColor('#101826')
    .opacity(this.screenOpacity)
    .onClick(() => { this.onDone(); })
  }
}

@Entry
@Component
struct Index {
  @State currentIndex: number = 2;
  /** 高光胶囊连续位置 0..4（拖动时为小数，松手弹簧吸附整数） */
  @State highlightPos: number = 2;
  @State previewIndex: number = 2;
  @State barWidth: number = 360;
  /** 液态拉伸量 0..0.08：scaleX=1+stretch，scaleY=1-stretch*0.4 */
  @State stretch: number = 0;
  @StorageLink('isDark') isDark: boolean = true;
  /** 工具页等请求跳页（-1 无请求），处理后复位 */
  @State showSplash: boolean = true;
  splashAnimated: boolean = AppStorage.get<boolean>('showSplash') === true;
  @StorageLink('requestedTab') @Watch('onRequestedTab') requestedTab: number = -1;

  private hdsController: HdsTabsController = new HdsTabsController();

  private onRequestedTab(): void {
    if (this.requestedTab >= 0 && this.requestedTab < TAB_COUNT) {
      const target: number = this.requestedTab;
      AppStorage.setOrCreate('requestedTab', -1);
      if (this.useHdsTabs()) { this.hdsController.changeIndex(target); } else { this.snapTo(target); }
    }
  }
  private dragging: boolean = false;
  private touchDownTime: number = 0;
  private touchDownPos: number = 2;
  private touchStartIndex: number = 2;
  /** 拖动速度跟踪（格/秒），手动算，不依赖 GestureEvent.velocity 形状 */
  private lastDragPos: number = 2;
  private lastDragTime: number = 0;
  private dragVelocity: number = 0;

  private itemWidth(): number {
    const w = (this.barWidth - BAR_PADDING * 2 - ITEM_SPACE * (TAB_COUNT - 1)) / TAB_COUNT;
    return w > 40 ? w : 64;
  }

  private clampPos(pos: number): number {
    if (pos < 0) return 0;
    if (pos > TAB_COUNT - 1) return TAB_COUNT - 1;
    return pos;
  }

  /** 触摸 x（相对底栏左上角 vp）→ 高光连续位置：高光中心对准手指 */
  private posFromTouchX(x: number): number {
    const firstCenter = BAR_PADDING + this.itemWidth() / 2;
    const step = this.itemWidth() + ITEM_SPACE;
    return this.clampPos((x - firstCenter) / step);
  }

  /** 按下：高光短弹簧滑到手指正下方，只预览选中态、不切页 */
  private touchDown(x: number): void {
    const pos = this.posFromTouchX(x);
    this.dragging = true;
    this.touchDownTime = Date.now();
    this.touchDownPos = pos;
    this.lastDragPos = pos;
    this.lastDragTime = Date.now();
    this.dragVelocity = 0;
    this.touchStartIndex = this.currentIndex;
    this.previewIndex = Math.round(pos); // 只预览，不切页
    const distance = Math.abs(pos - this.highlightPos);
    if (distance > 0.05 && this.stretch < 0.03) {
      let pulse = distance * 0.02;
      if (pulse > 0.05) pulse = 0.05;
      this.stretch = pulse;
    }
    animateTo({ curve: curves.springMotion(0.25, 0.85) }, () => {
      this.highlightPos = pos;
    });
  }

  /** 弹簧动画到目标位置，拉伸同步回弹到 0（液态恢复） */
  private springTo(index: number): void {
    animateTo({ curve: curves.springMotion(SPRING_RESPONSE, SPRING_DAMPING) }, () => {
      this.highlightPos = index;
      this.stretch = 0;
    });
  }

  /** scrub：高光跟手悬停预览，大主页停留当前页 */
  private scrubTo(pos: number): void {
    const clamped = this.clampPos(pos);
    const now = Date.now();
    const dt = (now - this.lastDragTime) / 1000;
    if (dt > 0.001 && dt < 0.5) {
      const instantVelocity = (clamped - this.lastDragPos) / dt;
      // 速度平滑，避免单帧抖动
      this.dragVelocity = this.dragVelocity * 0.6 + instantVelocity * 0.4;
    }
    this.lastDragPos = clamped;
    this.lastDragTime = now;
    this.highlightPos = clamped;
    // 拉伸随 |速度|：约 3 格/秒时拉满 0.08，平滑逼近目标
    const speed = Math.abs(this.dragVelocity);
    let targetStretch = speed * 0.027;
    if (targetStretch > MAX_STRETCH) targetStretch = MAX_STRETCH;
    this.stretch = this.stretch + (targetStretch - this.stretch) * 0.45;
    this.previewIndex = Math.round(clamped); // 只悬停预览，松手才切页
  }

  /** 点击/吸附：先按距离给一点拉伸，再弹簧滑过去并回弹 */
  private snapTo(index: number): void {
    this.previewIndex = index;
    this.currentIndex = index;
    const distance = Math.abs(index - this.highlightPos);
    if (distance > 0.05 && this.stretch < 0.03) {
      let pulse = distance * 0.025;
      if (pulse > 0.06) pulse = 0.06;
      this.stretch = pulse;
    }
    this.springTo(index);
  }

  /** 松手：速度投影定落点，此时才真正切换页并弹簧吸附 */
  private flingSnap(): void {
    let project = this.dragVelocity * FLING_PROJECT_SEC;
    if (project > FLING_MAX_PROJECT) project = FLING_MAX_PROJECT;
    if (project < -FLING_MAX_PROJECT) project = -FLING_MAX_PROJECT;
    const target = Math.round(this.clampPos(this.highlightPos + project));
    this.dragVelocity = 0;
    this.snapTo(target);
  }

  @Builder
  TabIcon(index: number, selected: boolean) {
    Stack() {
      // 精致线条图标：无填充，选中蓝 / 未选中中灰（深浅色资源）
      Path({ commands: TAB_ICON_PATHS[index] })
        .width(30).height(30)
        .stroke(selected ? $r('app.color.tab_icon_selected') : $r('app.color.tab_icon_unselected'))
        .strokeWidth(selected ? 2.1 : 1.9)
        .fill('#00000000')
      if (index === 3) {
        Circle({ width: 5.5, height: 5.5 })
          .fill(selected ? $r('app.color.tab_icon_selected') : $r('app.color.tab_icon_unselected'))
          .position({ x: 7, y: 5.1 })
        Circle({ width: 5.5, height: 5.5 })
          .fill(selected ? $r('app.color.tab_icon_selected') : $r('app.color.tab_icon_unselected'))
          .position({ x: 15.8, y: 11.4 })
        Circle({ width: 5.5, height: 5.5 })
          .fill(selected ? $r('app.color.tab_icon_selected') : $r('app.color.tab_icon_unselected'))
          .position({ x: 9.5, y: 17.6 })
      }
    }.width(30).height(30)
  }

  @Builder
  TabItem(label: string, index: number) {
    Column({ space: 3 }) {
      this.TabIcon(index, this.previewIndex === index)
      Text(label).fontSize(11.5)
        .fontColor(this.previewIndex === index ? $r('app.color.tab_icon_selected') : $r('app.color.tab_icon_unselected'))
        .fontWeight(this.previewIndex === index ? FontWeight.Medium : FontWeight.Normal)
    }
    .layoutWeight(1).height(ITEM_HEIGHT).justifyContent(FlexAlign.Center)
    // 选中过渡：轻微放大 + 颜色渐变（animation 覆盖可动画属性），不跳变
    .scale({ x: this.previewIndex === index ? 1.05 : 1, y: this.previewIndex === index ? 1.05 : 1 })
    .animation({ duration: 280, curve: Curve.EaseOut })
  }

  /**
   * 液态高光胶囊（分层近似真实玻璃）：
   * 纵向渐变底（上亮下透）+ 顶部内高光线 + 底部微暗边 + 1px 折射亮边描边；
   * 拖动/滑动时横向拉伸、纵向微缩，静止弹簧恢复。
   */
  @Builder
  HighlightCapsule() {
    // 透镜面：不二次模糊，只叠透镜渐变 + 更亮内缘（GlassRim inner），随胶囊移动/拉伸
    Stack({ alignContent: Alignment.TopStart }) {
      GlassRim({ w: this.itemWidth(), h: ITEM_HEIGHT, r: 28, inner: true, dark: this.isDark })
    }
    .width(this.itemWidth()).height(ITEM_HEIGHT)
    .borderRadius(28)
    .clip(true)
    .linearGradient({ angle: 180,
      colors: [[$r('app.color.lens_top'), 0],
        [$r('app.color.lens_mid'), 0.45],
        [$r('app.color.lens_bottom'), 1]] })
    .shadow({ radius: 10, color: '#14000000', offsetX: 0, offsetY: 2 })
    .scale({ x: 1 + this.stretch, y: 1 - this.stretch * 0.4 })
    .position({ x: BAR_PADDING + this.highlightPos * (this.itemWidth() + ITEM_SPACE), y: BAR_PADDING })
  }

  /** 底栏触摸：绝对跟随预览、松手切换（逻辑不变，两材质分支共用） */
  handleBarTouch(event: TouchEvent): void {
    if (event.changedTouches.length === 0) {
      return;
    }
    const x = event.changedTouches[0].x;
    if (event.type === TouchType.Down) {
      this.touchDown(x);
    } else if (event.type === TouchType.Move) {
      if (this.dragging) {
        this.scrubTo(this.posFromTouchX(x));
      }
    } else if (event.type === TouchType.Up) {
      this.dragging = false;
      const quickTap = Date.now() - this.touchDownTime < 300 &&
        Math.abs(this.highlightPos - this.touchDownPos) < 0.3;
      if (quickTap) {
        this.dragVelocity = 0;
        this.snapTo(Math.round(this.posFromTouchX(x)));
      } else {
        this.flingSnap();
      }
    } else if (event.type === TouchType.Cancel) {
      this.dragging = false;
      this.dragVelocity = 0;
      this.snapTo(this.touchStartIndex);
    }
  }

  /** HdsTabs 自 API20(6.0.0) 提供，IMMERSIVE 材质 API23+；低版本降级旧自定义栏。
   * TODO(真机): sdkApiVersion 在 API26 设备返回值形状（26 vs 26000）需核对，异常则改 distributionOSApiVersion */
  private useHdsTabs(): boolean {
    return canIUse('SystemCapability.UIDesign.HDSComponent.Core') && deviceInfo.sdkApiVersion >= 20;
  }

  @Builder
  HdsBar() {
    HdsTabs({ controller: this.hdsController, index: this.currentIndex }) {
      TabContent() { TerminalTab() }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_terminal'), '终端')
          .labelStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') })
          .iconStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') }))
      TabContent() { ShopTab() }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_shop'), '商店')
          .labelStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') })
          .iconStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') }))
      TabContent() { HangarTab() }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_hangar'), '机库')
          .labelStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') })
          .iconStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') }))
      TabContent() { ToolsTab() }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_tools'), '工具')
          .labelStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') })
          .iconStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') }))
      TabContent() { ProfileTab() }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_profile'), '我的')
          .labelStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') })
          .iconStyle({ selectedColor: $r('app.color.tab_icon_selected'), unselectedColor: $r('app.color.tab_icon_unselected') }))
    }
    .barOverlap(true)
    .barPosition(BarPosition.End)
    .vertical(false)
    .scrollable(true)
    .onChange((index: number) => {
      this.currentIndex = index;
      this.previewIndex = index;
      this.highlightPos = index;
    })
    .barFloatingStyle({
      barBottomMargin: 18,
      systemMaterialEffect: {
        materialType: hdsMaterial.MaterialType.IMMERSIVE,
        materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
      }
    })
    .width('100%').height('100%')
    .backgroundColor('#00000000')
  }

  /** 底栏内容层（高光胶囊 + 图标文字），官方材质/手工降级两分支共用 */
  @Builder
  BarContent() {
    this.HighlightCapsule()
    Row({ space: ITEM_SPACE }) {
      ForEach(TAB_LABELS, (label: string, idx: number) => {
        this.TabItem(label, idx)
      }, (label: string) => label)
    }
    .width('100%')
    .padding(BAR_PADDING)
  }

  /** 手工玻璃降级层（API<26）：backdropBlur 采样 + tint 渐变 + Canvas 描边 */
  @Builder
  ManualGlassLayers() {
    Stack().width('100%').height(ITEM_HEIGHT + BAR_PADDING * 2)
      .backdropBlur(20)
      .backgroundColor(this.isDark ? '#26161E2A' : '#33FFFFFF')
      .hitTestBehavior(HitTestMode.None)
    Stack().width('100%').height(ITEM_HEIGHT + BAR_PADDING * 2).borderRadius(34).clip(true)
      .linearGradient({ angle: 180,
        colors: [[$r('app.color.glass_tint_top'), 0],
          [$r('app.color.glass_tint_mid'), 0.5],
          [$r('app.color.glass_tint_bottom'), 1]] })
      .hitTestBehavior(HitTestMode.None)
    GlassRim({ w: this.barWidth, h: ITEM_HEIGHT + BAR_PADDING * 2, r: 34, inner: false, dark: this.isDark })
  }

  build() {
    Stack() {
    if (this.useHdsTabs()) {
      Stack() { this.HdsBar() }
      .width('100%').height('100%')
      .backgroundColor($r('app.color.page_background'))
      .linearGradient({ angle: 155,
        colors: [['#0D64748C', 0], ['#00000000', 0.45], ['#0A64748C', 1]] })
    } else {
    Stack({ alignContent: Alignment.Bottom }) {
      Tabs({ barPosition: BarPosition.End, index: this.currentIndex }) {
        TabContent() { TerminalTab() }
        TabContent() { ShopTab() }
        TabContent() { HangarTab() }
        TabContent() { ToolsTab() }
        TabContent() { ProfileTab() }
      }
      .barMode(BarMode.Fixed)
      .barHeight(0)
      .vertical(false)
      .barOverlap(true)
      .scrollable(true)
      .onChange((index: number) => {
        this.currentIndex = index;
        if (!this.dragging) {
          // 页面区滑页：高光弹簧跟过去，带一点拉伸脉冲
          this.previewIndex = index;
          if (Math.abs(index - this.highlightPos) > 0.05 && this.stretch < 0.03) {
            this.stretch = 0.04;
          }
          this.springTo(index);
        }
      })
      .width('100%').height('100%')
      .backgroundColor('#00000000')

      // 低版本降级：旧自定义悬浮玻璃胶囊（手工 backdropBlur+tint）
        Stack({ alignContent: Alignment.TopStart }) {
          this.ManualGlassLayers()
          this.BarContent()
        }
        .width('92%')
        .margin({ bottom: 18 })
        .borderRadius(34)
        .clip(true)
        .backgroundColor('#00000000')
        .shadow({ radius: 32, color: '#1F000000', offsetX: 0, offsetY: 8 })
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          this.barWidth = newValue.width as number;
        })
        .onTouch((event: TouchEvent) => { this.handleBarTouch(event); })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.page_background'))
    .linearGradient({ angle: 155,
      colors: [['#0D64748C', 0], ['#00000000', 0.45], ['#0A64748C', 1]] })
    }
    if (this.showSplash) {
      SplashOverlay({ animated: this.splashAnimated, onDone: () => { this.showSplash = false; } })
    }
    }
    .width('100%').height('100%')
  }
}
