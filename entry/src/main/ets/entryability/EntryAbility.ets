import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeChrome, ThemeManager } from 'core-shell';
import { MixEngine } from 'core-audio';
import { LaunchIntent } from '../services/LaunchIntent';
import { SleepStore } from '../services/SleepStore';
import { WebDavSync } from '../services/WebDavSync';

const DOMAIN = 0x0001;

/**
 * 应用入口。
 *
 * 治愈睡眠强制深色：首帧之前就把 ColorMode 定成 dark（系统栏文字也用暖灰），
 * 用户不会先看到一帧浅色再被刷暗。音频引擎挂在应用级单例上，Ability 被销毁时才释放。
 */
export default class EntryAbility extends UIAbility {
  /** 治愈睡眠自己的窗口底色与系统栏前景，明暗两套给成一样的值即可。 */
  private static readonly CHROME: ThemeChrome = new ThemeChrome('#080A0F', '#CFC8BE', '#080A0F', '#CFC8BE');
  private mainWindow: window.Window | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'CozyAbility', 'onCreate');
    ThemeManager.init(this.context.getApplicationContext(), EntryAbility.CHROME);
    ThemeManager.applyMode('dark');
    // 同步读偏好并挂上引擎：loadContent 之前就绪，首帧直接是用户上次的混音
    const store = SleepStore.getInstance();
    store.init(this.context);
    LaunchIntent.read(want);
    const dav = WebDavSync.getInstance();
    dav.ensureLoaded(store);
    if (dav.config.autoSync && dav.config.url.trim().length > 0) {
      dav.syncNow(store, true).catch(() => {
      });
    }
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    LaunchIntent.read(want);
    const store = SleepStore.getInstance();
    if (store.ready) {
      const intent = LaunchIntent.take();
      if (intent.code.length > 0 || intent.recipeId.length > 0) {
        if (this.mainWindow) {
          try {
            this.mainWindow.getUIContext().getRouter().back({ url: 'pages/Index' });
          } catch (_e) {
            // 已在主页面
          }
        }
        store.applyLaunchIntent(intent);
      }
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow((err, win) => {
      // 回调成功时 err 也是个 code=0 的对象，不能写 !err
      if ((err ? err.code : 0) !== 0 || !win) {
        return;
      }
      this.mainWindow = win;
      ThemeManager.attachWindow(win);
      // 窗口创建会把 colorMode 打回系统色，这里重新定色
      ThemeManager.applyMode('dark');
      try {
        const density = display.getDefaultDisplaySync().densityPixels || 1;
        const props = win.getWindowProperties();
        SleepStore.getInstance().setBreakpoint(props.windowRect.width / density);
        win.on('windowSizeChange', (size) => {
          SleepStore.getInstance().setBreakpoint(size.width / density);
        });
      } catch (e) {
        hilog.warn(DOMAIN, 'CozyAbility', 'window size watch failed: %{public}s', JSON.stringify(e));
      }
    });
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'CozyAbility', 'Failed to load Index: %{public}s', JSON.stringify(err));
      }
    });
  }

  onForeground(): void {
    SleepStore.getInstance().refreshStats();
  }

  onDestroy(): void {
    MixEngine.getInstance().release().catch(() => {
    });
  }
}
