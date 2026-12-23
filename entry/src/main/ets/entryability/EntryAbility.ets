import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want }
  from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { AppState } from '../core/AppState';
import { effectiveDark, systemBarContentColor } from '../core/Appearance';

const DOMAIN: number = 0x0000;
const TAG: string = 'XingBoGang';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    // 外观切换后同步状态栏图标色（强制白天/黑夜未必触发 onConfigurationUpdate）
    AppState.instance.onAppearanceChanged = (): void => {
      this.applyImmersiveSystemBars();
    };
    AppState.instance.init(this.context).catch((e: Object) => {
      hilog.error(DOMAIN, TAG, 'AppState init failed: %{public}s', JSON.stringify(e));
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
  }

  /**
   * 沉浸式状态栏（验收重点）：全屏布局让页面背景延伸到状态栏下，
   * 状态栏/导航栏背景透明与页面融合（不再一条大黑边），
   * 图标颜色按深浅色切换保证可读；各页顶部留 52vp 安全区内边距，标题不被遮挡。
   * TODO(真机): 深/浅模式各验一次图标可读性与标题间距；
   * 若 Configuration/context.config 形状报错，降级为固定中灰图标色 '#9AA3AF'。
   */
  private applyImmersiveSystemBars(): void {
    const win = this.mainWindow;
    if (win === undefined) {
      return;
    }
    // 按应用实际外观算（强制模式以选择为准），不能只看系统色，否则与系统不一致时图标反色
    const systemDark = this.context.config.colorMode ===
      ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const dark = effectiveDark(AppState.instance.appearance.mode, systemDark);
    const contentColor = systemBarContentColor(dark); // 黑夜白字、白天黑字
    AppStorage.setOrCreate('isDark', dark); // 液态玻璃深浅判定
    win.setWindowLayoutFullScreen(true).catch((e: Object) => {
      hilog.error(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: %{public}s',
        JSON.stringify(e));
    });
    win.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      statusBarContentColor: contentColor,
      navigationBarColor: '#00000000',
      navigationBarContentColor: contentColor
    }).catch((e: Object) => {
      hilog.error(DOMAIN, TAG, 'setWindowSystemBarProperties failed: %{public}s',
        JSON.stringify(e));
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    // 系统深浅色切换时同步状态栏图标颜色
    hilog.info(DOMAIN, TAG, 'onConfigurationUpdate colorMode=%{public}d',
      newConfig.colorMode);
    this.applyImmersiveSystemBars();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow((err, mainWindow) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'getMainWindow failed: %{public}s', JSON.stringify(err));
        return;
      }
      this.mainWindow = mainWindow;
      this.applyImmersiveSystemBars();
    });
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'loadContent succeeded');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
  }
}
