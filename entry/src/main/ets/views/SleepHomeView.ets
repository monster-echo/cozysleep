import { MixEngine } from 'core-audio';
import { Space, Type } from '../common/Theme';
import { IconBtn } from '../components/CozyUi';
import { MixBar } from '../components/MixBar';
import { RecipeStrip } from '../components/RecipeStrip';
import { SleepDial } from '../components/SleepDial';
import { SleepStore } from '../services/SleepStore';

/** 定时档位：6 个常用时长 + 整夜（0）。滑动圆点，圆盘即时反馈。 */
const TIMER_STOPS: number[] = [15, 30, 45, 60, 90, 120, 0];

/**
 * P1 暗夜首页：顶栏 → 精选配方 → 大圆盘 → 定时滑杆 → 当前混音。
 * 读得越少睡得越快：圆盘是唯一的主视觉，其余信息只留形状和图标。
 */
@ComponentV2
export struct SleepHomeView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();
  /** 倒计时剩余毫秒，每 500ms 刷新一次给圆盘用 */
  @Local remainingMs: number = 0;
  /** 问候语跟着时钟走：App 整夜挂后台，醒来时不能还停在昨晚那句 */
  @Local greetingText: string = SleepStore.getInstance().greeting();
  private ticker: number = -1;

  aboutToAppear(): void {
    this.tick();
    this.ticker = setInterval(() => this.tick(), 500);
  }

  aboutToDisappear(): void {
    if (this.ticker >= 0) {
      clearInterval(this.ticker);
      this.ticker = -1;
    }
  }

  private tick(): void {
    const value = this.store.displayRemainingMs();
    if (value !== this.remainingMs) {
      this.remainingMs = value;
    }
    const greeting = this.store.greeting();
    if (greeting !== this.greetingText) {
      this.greetingText = greeting;
    }
  }

  /** 当前定时在滑杆上的位置 */
  private timerIndex(): number {
    const index = TIMER_STOPS.indexOf(this.store.timerMinutes);
    return index >= 0 ? index : 1;
  }

  private onTimerSlide(value: number): void {
    const index = Math.max(0, Math.min(TIMER_STOPS.length - 1, Math.round(value)));
    const minutes = TIMER_STOPS[index];
    if (minutes !== this.store.timerMinutes) {
      this.store.setTimer(minutes);
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.greetingText)
          .fontSize(Type.page)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
        Blank()
        IconBtn({
          icon: $r('sys.symbol.gearshape'),
          label: '设置',
          onTap: () => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/SettingsPage' });
          }
        })
      }
      .width('100%')
      .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.m })

      RecipeStrip()

      Scroll() {
        Column() {
          SleepDial({
            remainingMs: this.remainingMs,
            totalMs: this.engine.isTimerActive ? this.engine.timerDurationMs : this.store.timerMinutes * 60000,
            playing: this.engine.isPlaying,
            preparing: this.engine.isPreparing,
            fading: this.engine.isFading,
            previewing: this.store.previewing,
            reduceMotion: this.store.settings.reduceMotion,
            onTap: () => {
              this.store.togglePlay().catch(() => {
              });
            }
          })
            .margin({ top: Space.xl })

          // 定时：一个原生滑杆，两端用小字标出范围（15 分钟 → 整夜），不排一排胶囊
          Row({ space: Space.s }) {
            Text('15')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
            Slider({ value: this.timerIndex(), min: 0, max: TIMER_STOPS.length - 1, step: 1, style: SliderStyle.OutSet })
              .layoutWeight(1)
              .trackThickness(3)
              .trackColor($r('app.color.line_strong'))
              .selectedColor($r('app.color.accent'))
              .blockColor($r('app.color.ink_bright'))
              .blockBorderColor($r('app.color.bg_primary'))
              .blockBorderWidth(2)
              .blockSize({ width: 20, height: 20 })
              .accessibilityText('定时时长')
              .accessibilityDescription(`${this.store.timerText(this.store.timerMinutes)}，左右滑动调整`)
              .onChange((value: number) => {
                this.onTimerSlide(value);
              })
            Text('∞')
              .fontSize(Type.body)
              .fontColor($r('app.color.ink_secondary'))
          }
          .width('84%')
          .margin({ top: Space.xl })

          MixBar()
            .margin({ top: Space.xxl })
        }
        .width('100%')
        .constraintSize({ maxWidth: 640 })
        .padding({ left: Space.l, right: Space.l, bottom: Space.xxl })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }
}
