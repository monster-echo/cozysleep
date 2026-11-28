import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MixEngine } from 'core-audio';
import { SleepStore } from '../services/SleepStore';

const WEEKDAYS: string[] = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];

/** 极暗暖橙：亮度压得很低，夜里看一眼不刺眼，也不至于看不清。 */
const AMBER: string = '#B8683C';
const AMBER_DIM: string = '#7A4A33';
const NIGHT: string = '#050608';

/**
 * 床头微光时钟（Pro）：架在床头整夜常亮的极暗大字时钟。
 * 进入时窗口常亮 + 亮度压到最低 + 隐藏系统栏；离开时全部还原。
 * 2in1 没有全屏布局，只压亮度和常亮（系统窗框保留）。
 * 时钟每分钟挪几个像素，护 OLED。点屏幕任意处退出。
 */
@Entry
@ComponentV2
struct BedsideClockPage {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();
  @Local clock: string = '--:--';
  @Local dateText: string = '';
  @Local shiftX: number = 0;
  @Local shiftY: number = 0;
  private ticker: number = -1;
  private ticks: number = 0;
  private win: window.Window | null = null;

  aboutToAppear(): void {
    this.tick();
    this.ticker = setInterval(() => this.tick(), 1000);
    this.setupWindow().catch(() => {
    });
  }

  aboutToDisappear(): void {
    if (this.ticker >= 0) {
      clearInterval(this.ticker);
      this.ticker = -1;
    }
    this.restoreWindow().catch(() => {
    });
  }

  private async setupWindow(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const win = await window.getLastWindow(context);
      this.win = win;
      await win.setWindowKeepScreenOn(true);
      await win.setWindowBrightness(0.08);
      // 2in1 的窗口没有「全屏布局」，这两个接口不可用（编译期会告警）；桌面窗口保持系统窗框
      if (deviceInfo.deviceType !== '2in1') {
        await win.setWindowLayoutFullScreen(true);
        await win.setWindowSystemBarEnable([]);
      }
    } catch (e) {
      hilog.warn(0x0001, 'CozyClock', 'window setup failed: %{public}s', JSON.stringify(e));
    }
  }

  private async restoreWindow(): Promise<void> {
    const win = this.win;
    this.win = null;
    if (!win) {
      return;
    }
    try {
      await win.setWindowKeepScreenOn(false);
      await win.setWindowBrightness(-1);
      if (deviceInfo.deviceType !== '2in1') {
        await win.setWindowLayoutFullScreen(false);
        await win.setWindowSystemBarEnable(['status', 'navigation']);
      }
    } catch (e) {
      hilog.warn(0x0001, 'CozyClock', 'window restore failed: %{public}s', JSON.stringify(e));
    }
  }

  private tick(): void {
    const now = new Date();
    this.clock = `${now.getHours().toString().padStart(2, '0')}:${now.getMinutes().toString().padStart(2, '0')}`;
    this.dateText = `${now.getMonth() + 1}月${now.getDate()}日 ${WEEKDAYS[now.getDay()]}`;
    this.ticks += 1;
    if (this.ticks % 60 === 0) {
      this.shiftX = Math.round((Math.random() - 0.5) * 12);
      this.shiftY = Math.round((Math.random() - 0.5) * 8);
    }
  }

  build() {
    Column() {
      // 上半部分撑满并把时钟垂直居中；控件固定贴底，不会压到数字上
      Column() {
        Column({ space: 10 }) {
          Text(this.clock)
            .fontSize(156)
            .fontWeight(FontWeight.Bolder)
            .fontColor(AMBER)
            .fontFeature('"tnum" on')
            .accessibilityText(`现在是 ${this.clock}`)
          Text(this.dateText)
            .fontSize(18)
            .fontColor(AMBER_DIM)
        }
        .offset({ x: this.shiftX, y: this.shiftY })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      Row({ space: 14 }) {
        Text(`${this.store.recipeEmoji} ${this.store.recipeLabel}`)
          .fontSize(15)
          .fontColor(AMBER_DIM)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.engine.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(22)
            .fontColor([AMBER])
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .backgroundColor('#1A120D')
        .accessibilityText(this.engine.isPlaying ? '暂停助眠音' : '播放助眠音')
        .onClick(() => {
          this.store.togglePlay().catch(() => {
          });
        })
      }
      .margin({ bottom: 56 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(NIGHT)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    .accessibilityText('床头时钟，点按任意位置退出')
    .onClick(() => {
      this.getUIContext().getRouter().back();
    })
  }
}
