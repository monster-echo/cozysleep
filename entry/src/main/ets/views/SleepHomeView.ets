import { MixEngine } from 'core-audio';
import { AppConstants } from '../common/Constants';
import { Radius, Space, Type } from '../common/Theme';
import { IconBtn } from '../components/CozyUi';
import { MixBar } from '../components/MixBar';
import { RecipeStrip } from '../components/RecipeStrip';
import { SleepDial } from '../components/SleepDial';
import { SleepStore } from '../services/SleepStore';

/** 夜间定时档位：6 个常用时长 + 整夜（0）。 */
const TIMER_STOPS: number[] = [15, 30, 45, 60, 90, 120, 0];

/**
 * P1 暗夜首页：顶栏 → 夜间助眠 / 午间小憩切换 → 精选配方 → 大圆盘 → 定时/小憩控制 → 当前混音。
 */
@ComponentV2
export struct SleepHomeView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();
  /** 倒计时剩余毫秒，每 500ms 刷新一次给圆盘用 */
  @Local remainingMs: number = 0;
  @Local greetingText: string = SleepStore.getInstance().greeting();
  private ticker: number = -1;

  @Monitor('engine.isPlaying', 'engine.isPreparing', 'store.previewing', 'store.homeMode', 'store.timerMinutes', 'store.napMinutes', 'store.currentRecipeId')
  onPlaybackOrTimerChanged(): void {
    this.tick();
    this.syncTicker();
  }

  aboutToAppear(): void {
    this.tick();
    this.syncTicker();
  }

  aboutToDisappear(): void {
    this.stopTicker();
  }

  private syncTicker(): void {
    const shouldTick = this.engine.isPlaying || this.engine.isPreparing || this.store.previewing;
    if (shouldTick) {
      if (this.ticker < 0) {
        this.ticker = setInterval(() => this.tick(), 500);
      }
    } else {
      this.stopTicker();
    }
  }

  private stopTicker(): void {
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

  @Builder
  modeSwitch() {
    Row({ space: Space.xxs }) {
      Button('夜间助眠')
        .layoutWeight(1)
        .height(44)
        .fontSize(Type.bodySm)
        .fontWeight(this.store.homeMode === 'night' ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.store.homeMode === 'night' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
        .backgroundColor(this.store.homeMode === 'night' ? $r('app.color.accent_soft') : Color.Transparent)
        .borderRadius(Radius.pill)
        .border({ width: this.store.homeMode === 'night' ? 1 : 0, color: $r('app.color.accent') })
        .accessibilitySelected(this.store.homeMode === 'night')
        .onClick(() => this.store.setHomeMode('night'))

      Button('午间小憩')
        .layoutWeight(1)
        .height(44)
        .fontSize(Type.bodySm)
        .fontWeight(this.store.homeMode === 'nap' ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.store.homeMode === 'nap' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
        .backgroundColor(this.store.homeMode === 'nap' ? $r('app.color.accent_soft') : Color.Transparent)
        .borderRadius(Radius.pill)
        .border({ width: this.store.homeMode === 'nap' ? 1 : 0, color: $r('app.color.accent') })
        .accessibilitySelected(this.store.homeMode === 'nap')
        .onClick(() => this.store.setHomeMode('nap'))
    }
    .width('100%')
    .padding(Space.xxs)
    .borderRadius(Radius.pill)
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  napControls() {
    Column({ space: Space.s }) {
      Row({ space: Space.xs }) {
        ForEach(AppConstants.NAP_MINUTES, (mins: number) => {
          Button(`${mins}分`)
            .layoutWeight(1)
            .height(44)
            .fontSize(Type.bodySm)
            .fontWeight(this.store.napMinutes === mins ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.store.napMinutes === mins ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
            .backgroundColor(this.store.napMinutes === mins ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
            .borderRadius(Radius.control)
            .border({ width: this.store.napMinutes === mins ? 1 : 0, color: $r('app.color.accent') })
            .padding({ left: 0, right: 0 })
            .accessibilityText(`小憩 ${mins} 分钟`)
            .accessibilitySelected(this.store.napMinutes === mins)
            .onClick(() => this.store.setNapMinutes(mins))
        }, (mins: number) => `nap_${mins}`)
      }
      .width('100%')

      Row({ space: Space.s }) {
        SymbolGlyph($r('sys.symbol.bell_fill'))
          .fontSize(18)
          .fontColor([$r('app.color.accent_text')])
        Column({ space: 2 }) {
          Text('结束轻柔唤醒')
            .fontSize(Type.body)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
          Text('倒计时归零后环境音渐弱并渐升轻响')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.store.settings.napWakeUp })
          .selectedColor($r('app.color.accent_strong'))
          .accessibilityText('结束轻柔唤醒')
          .onChange((on: boolean) => this.store.setNapWakeUp(on))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: Space.m, right: Space.m, top: Space.xs, bottom: Space.xs })
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_card'))
    }
    .width('100%')
    .margin({ top: Space.l })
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
      .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.s })

      Column() {
        this.modeSwitch()
      }
      .width('100%')
      .constraintSize({ maxWidth: 640 })
      .padding({ left: Space.l, right: Space.l, bottom: Space.s })

      RecipeStrip()

      Scroll() {
        Column() {
          SleepDial({
            remainingMs: this.remainingMs,
            totalMs: this.engine.isTimerActive
              ? this.engine.timerDurationMs
              : this.store.activeDurationMinutes() * 60000,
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
            .margin({ top: Space.l })

          if (this.store.homeMode === 'nap') {
            this.napControls()
          } else {
            Row({ space: Space.s }) {
              Text('15')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
              Slider({ value: this.timerIndex(), min: 0, max: TIMER_STOPS.length - 1, step: 1, style: SliderStyle.OutSet })
                .layoutWeight(1)
                .trackThickness(3)
                .trackColor($r('app.color.field_border'))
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
          }

          MixBar()
            .margin({ top: Space.xl })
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
