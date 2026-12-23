/**
 * 我的：账号概览三格（消费额/机库价值/信用点）+ 信息列表（对齐最新版截图）。
 * 数据源 AccountService（GraphQL account/credit，报告第 2 节）；
 * 概览字段补全 TODO：totalSpent/hangarValue 等需 billing/citizens 页解析后填充。
 */
import { router } from '@kit.ArkUI';
import { AppState } from '../../core/AppState';
import { Theme, formatUsd, formatAmount } from '../../core/Theme';
import { AccountOverview } from '../../models/Models';
import { isAuthFailure, errorDetail } from '../../core/errors/LoginError';
import { cacheAgeLabel } from '../../core/cache/LocalCache';

/** 数值格/信息行用独立组件 + @Prop：旧实现用 @Builder 传参，
 * 真机表现为参数停在初始值（全 —），而直接绑定的名字/状态正常更新 */
@Component
struct StatCell {
  @Prop value: string = '—';
  @Prop label: string = '';
  build() {
    Column({ space: 4 }) {
      Text(this.value).fontSize(21).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text(this.label).fontSize(13).fontColor($r('app.color.text_secondary'))
    }.layoutWeight(1)
  }
}

@Component
struct InfoRow {
  @Prop label: string = '';
  @Prop value: string = '—';
  build() {
    Row() {
      Text(this.label).fontSize(16).fontColor($r('app.color.text_primary'))
      Blank()
      Text(this.value).fontSize(16).fontColor($r('app.color.text_secondary'))
    }.width('100%').padding({ top: 15, bottom: 15 })
      .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
  }
}

@Component
export struct ProfileTab {
  @State loggedIn: boolean = false;
  @State restoring: boolean = true;
  @State displayName: string = '';
  @State nickname: string = '';
  @State avatar: string = '';
  @State overview: AccountOverview | undefined = undefined;
  @State status: string = '';
  @State busy: boolean = false;
  private autoLoadedForLogin: boolean = false;
  private seenAccountId: string = '';

  aboutToAppear(): void { this.handleAppear(); }

  private async handleAppear(): Promise<void> {
    await AppState.instance.whenReady();
    this.restoring = false;
    const nowLoggedIn = AppState.instance.isLoggedIn;
    if (nowLoggedIn !== this.loggedIn) {
      this.autoLoadedForLogin = false; // 登录态变化后重新自动加载
    }
    if (this.seenAccountId !== AppState.instance.activeAccountId) {
      // 切账号：清旧账号页面态，避免旧概览残留展示
      this.seenAccountId = AppState.instance.activeAccountId;
      this.overview = undefined;
      this.displayName = AppState.instance.currentDisplayName;
      this.nickname = AppState.instance.currentHandle;
      this.avatar = AppState.instance.currentAvatar;
      this.status = '';
      this.autoLoadedForLogin = false;
    }
    this.loggedIn = nowLoggedIn;
    if (!nowLoggedIn && AppState.instance.sessionStatus === 'invalid') {
      this.status = AppState.instance.sessionMessage;
      this.overview = undefined;
      this.displayName = '';
      this.nickname = '';
      this.avatar = '';
    } else if (nowLoggedIn && AppState.instance.sessionStatus === 'unverified') {
      this.status = AppState.instance.sessionMessage;
    }
    const cur = AppState.instance.account.current;
    if (cur !== undefined) {
      this.displayName = cur.displayName;
      this.nickname = cur.nickname;
      this.avatar = cur.avatar.length > 0 ? cur.avatar : AppState.instance.currentAvatar;
    } else if (AppState.instance.currentHandle.length > 0) {
      this.displayName = AppState.instance.currentDisplayName;
      this.nickname = AppState.instance.currentHandle;
      this.avatar = AppState.instance.currentAvatar;
    }
    if (this.loggedIn) {
      // 先显本地缓存概览（按账号隔离 + owner 校验），后台 refresh 再替换
      const cachedOv = AppState.instance.account.cachedOverview(
        this.nickname.length > 0 ? this.nickname : AppState.instance.currentHandle);
      if (cachedOv !== undefined) {
        this.overview = cachedOv;
        this.displayName = cachedOv.name;
        this.nickname = cachedOv.handle;
        if (cachedOv.profileImage.length > 0) { this.avatar = cachedOv.profileImage; }
        const age: string = cacheAgeLabel(AppState.instance.account.cacheSavedAt, Date.now());
        this.status = '缓存' + (age.length > 0 ? ' · ' + age : '') + '，后台更新中…';
      }
      // 机库缓存先载入，机库价值可直接回填，不等机库全量抓取
      AppState.instance.hangar.cachedItems(this.nickname);
      if (this.overview !== undefined &&
        AppState.instance.hangar.lastTotalValueCents > 0) {
        this.overview.hangarValue = AppState.instance.hangar.lastTotalValueCents;
        this.overview.currentHangarValue = AppState.instance.hangar.lastTotalValueCents;
      }
    }
    if (this.loggedIn && !this.busy && !this.autoLoadedForLogin) {
      this.autoLoadedForLogin = true;
      this.refresh();
    }
  }

  private async refresh(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.status = this.overview !== undefined ? '后台更新中…' : '刷新中…';
    try {
      const overview = await AppState.instance.account.fetchOverview();
      const diag = AppState.instance.account.overviewDiagnostics.slice();
      // 机库价值：未拉过机库时顺带拉一次回填（原版拉机库后回填，此处主动补齐）
      let hangarTotal = AppState.instance.hangar.lastTotalValueCents;
      if (hangarTotal === 0) {
        try {
          await AppState.instance.hangar.fetchAll(undefined, overview.handle);
          hangarTotal = AppState.instance.hangar.lastTotalValueCents;
        } catch (e) { diag.push('机库价值：机库拉取失败'); }
      }
      if (hangarTotal > 0) {
        overview.hangarValue = hangarTotal;
        overview.currentHangarValue = hangarTotal;
      }
      AppState.instance.account.saveOverviewCache(overview);
      AppState.instance.markSessionValid();
      await AppState.instance.noteIdentity(overview.handle, overview.name,
        overview.profileImage);
      this.overview = overview;
      this.displayName = overview.name;
      this.nickname = overview.handle;
      if (overview.profileImage.length > 0) { this.avatar = overview.profileImage; }
      this.loggedIn = true;
      this.status = diag.length === 0 ? '已刷新' :
        '已刷新，部分失败：' + diag.join('；');
    } catch (e) {
      if (isAuthFailure(e as Object)) {
        await AppState.instance.invalidateSession('登录已失效，请重新登录');
        this.loggedIn = false;
        this.overview = undefined;
        this.displayName = '';
        this.nickname = '';
        this.avatar = '';
        this.autoLoadedForLogin = false;
        this.status = '登录已失效，请重新登录';
      } else {
        // 网络等失败保留会话与旧数据，可点刷新重试
        this.status = this.overview !== undefined ?
          '更新失败，显示缓存：' + errorDetail(e as Object) :
          '刷新失败：' + errorDetail(e as Object) + '（会话保留，可重试）';
      }
    }
    finally { this.busy = false; }
  }


  /** 切换/添加/移除账号统一进账号管理页（移除当前账号=退出该账号） */
  private openAccounts(): void {
    router.pushUrl({ url: 'pages/AccountsPage' });
  }

  build() {
    Column({ space: 12 }) {
      if (this.restoring) {
        Column({ space: 12 }) {
          LoadingProgress().width(48).height(48).color(Theme.PRIMARY)
          Text('加载中…').fontSize(15).fontColor($r('app.color.text_secondary'))
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else if (!this.loggedIn) {
        Column({ space: 12 }) {
          Text('尚未登录').fontSize(22).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('登录 RSI 账号后查看消费额、机库价值与邀请信息。')
            .fontSize(14).fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
          if (this.status.length > 0) {
            Text(this.status).fontSize(13).fontColor('#C0392B').textAlign(TextAlign.Center)
          }
          Button('登录 RSI 账号').width('70%')
            .onClick(() => { router.pushUrl({ url: 'pages/LoginPage' }); })
          Text('设置 ›').fontSize(15).fontColor($r('app.color.primary'))
            .padding({ top: 10, bottom: 10, left: 16, right: 16 })
            .onClick(() => { router.pushUrl({ url: 'pages/SettingsPage' }); })
        }.layoutWeight(1).justifyContent(FlexAlign.Center).width('100%')
      } else {
        Row({ space: 12 }) {
          if (this.avatar.length > 0) {
            Image(this.avatar).width(64).height(64).borderRadius(32)
              .objectFit(ImageFit.Cover)
              .border({ width: 1, color: $r('app.color.card_border') })
          } else {
            Column() {
              Text('👤').fontSize(28)
            }.width(64).height(64).borderRadius(32)
            .backgroundColor($r('app.color.card_background'))
            .border({ width: 1, color: $r('app.color.card_border') })
            .justifyContent(FlexAlign.Center)
          }
          Column({ space: 2 }) {
            Text(this.displayName.length > 0 ? this.displayName : '星际公民')
              .fontSize(28).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
            Text(this.nickname).fontSize(15).fontColor($r('app.color.text_secondary'))
            Text(this.busy ? '处理中…' : '切换账号').fontSize(13).fontColor(Theme.PRIMARY)
              .padding({ top: 6, bottom: 6, right: 12 })
              .onClick(() => { this.openAccounts(); })
          }.alignItems(HorizontalAlign.Start)
          Blank()
          Button(this.busy ? '刷新中…' : '刷新').fontSize(13).height(36).borderRadius(18).enabled(!this.busy).onClick(() => { this.refresh(); })
        }.width('100%')
        if (this.status.length > 0) {
          Text(this.status).fontSize(12).fontColor($r('app.color.text_secondary'))
            .alignSelf(ItemAlign.Start)
        }
        Row() {
          StatCell({ value: this.overview !== undefined ? formatUsd(this.overview.totalSpent) : '—', label: '消费额' })
          StatCell({ value: this.overview !== undefined ? formatUsd(this.overview.hangarValue) : '—', label: '机库价值' })
          StatCell({ value: this.overview !== undefined ? formatAmount(this.overview.usd) : '—', label: '信用点' })
        }.width('100%').padding({ top: 20, bottom: 20, left: 8, right: 8 })
        .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
        .border({ width: 1, color: $r('app.color.card_border') })
        .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
        Scroll() {
          Column() {
          Column() {
            InfoRow({ label: '注册时间', value: (this.overview?.registerTimeString ?? '').length > 0 ? (this.overview?.registerTimeString as string) : '—' })
            InfoRow({ label: 'UEC', value: this.overview !== undefined ? this.overview.uec.toString() : '—' })
            InfoRow({ label: 'REC', value: this.overview !== undefined ? this.overview.rec.toString() : '—' })
            InfoRow({ label: '当前机库价值',
              value: this.overview !== undefined ? formatUsd(this.overview.currentHangarValue) : '—' })
            InfoRow({ label: '拥有游戏资格',
              value: this.overview !== undefined ? (this.overview.hasGamePackage ? '是' : '否') : '—' })
            InfoRow({ label: '总邀请人数',
              value: this.overview !== undefined ? this.overview.referralCount.toString() : '—' })
            InfoRow({ label: '邀请码', value: (this.overview?.referralCode ?? '').length > 0 ? (this.overview?.referralCode as string) : '—' })
            Row() {
              Text('设置').fontSize(16).fontColor($r('app.color.text_primary'))
              Blank()
              Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
            }.width('100%').padding({ top: 14, bottom: 14 })
            .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
            .onClick(() => { router.pushUrl({ url: 'pages/SettingsPage' }); })
            Row() {
              Text('关于星泊港').fontSize(16).fontColor($r('app.color.text_primary'))
              Blank()
              Text('›').fontSize(18).fontColor($r('app.color.text_secondary'))
            }.width('100%').padding({ top: 14, bottom: 14 })
            .onClick(() => { router.pushUrl({ url: 'pages/AboutPage' }); })
          }.width('100%').padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.card_background')).borderRadius(20)
        .linearGradient({ angle: 180, colors: [[$r('app.color.glass_card_top'), 0], [$r('app.color.glass_card_bottom'), 1]] })
            .border({ width: 1, color: $r('app.color.card_border') })
            .shadow({ radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 })
          Column() {}.width('100%').height(112)
          }.width('100%')
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 52, bottom: 0 })
    .backgroundColor('#00000000')
  }
}
