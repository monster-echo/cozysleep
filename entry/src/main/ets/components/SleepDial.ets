import { Motion, Type } from '../common/Theme';

/**
 * 首页的大圆盘：环形进度 + 播放/暂停 + 剩余时间。
 * 能用图形表达的都不写字：播放/暂停靠图标，进度靠圆环，整夜用 ∞。
 * 只有「准备 / 试听 / 渐弱」这类异常状态才补一行极短的状态词。
 */
@ComponentV2
export struct SleepDial {
  /** 倒计时剩余毫秒 */
  @Param remainingMs: number = 0;
  /** 定时总时长；0 = 整夜循环 */
  @Param totalMs: number = 0;
  @Param playing: boolean = false;
  @Param preparing: boolean = false;
  @Param fading: boolean = false;
  @Param previewing: boolean = false;
  @Param reduceMotion: boolean = false;
  @Event onTap: () => void = () => {};

  private progressValue(): number {
    if (this.totalMs <= 0) {
      return 100;
    }
    const elapsed = this.totalMs - this.remainingMs;
    return Math.max(0, Math.min(100, elapsed / this.totalMs * 100));
  }

  private timeText(): string {
    if (this.totalMs <= 0) {
      return '∞';
    }
    const totalSeconds = Math.ceil(Math.max(0, this.remainingMs) / 1000);
    const m = Math.floor(totalSeconds / 60);
    const s = totalSeconds % 60;
    return `${m}:${s.toString().padStart(2, '0')}`;
  }

  private timeSize(): number {
    if (this.timeText() === '∞') {
      return Type.heroGlyph;
    }
    return this.timeText().length >= 6 ? 40 : Type.hero;
  }

  /** 常态不写字；异常状态一行说清。 */
  private statusText(): string {
    if (this.preparing) {
      return '正在准备';
    }
    if (this.previewing) {
      return '试听中 · 15 秒';
    }
    if (this.fading) {
      return '渐弱中';
    }
    return '';
  }

  private scaleNow(): number {
    return this.playing && !this.reduceMotion ? 1.02 : 1;
  }

  build() {
    Stack() {
      Progress({ value: this.progressValue(), total: 100, type: ProgressType.Ring })
        .width(250)
        .height(250)
        .color(this.fading ? $r('app.color.accent_text') : $r('app.color.accent'))
        .backgroundColor($r('app.color.accent_ring_dim'))
        .style({ strokeWidth: 3, enableSmoothEffect: true })
        .accessibilityLevel('no')

      Column({ space: 6 }) {
        SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
          .fontSize(24)
          .fontColor([$r('app.color.ink_primary')])
        Text(this.timeText())
          .fontSize(this.timeSize())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_bright'))
          .fontFeature('"tnum" on')
        if (this.statusText().length > 0) {
          Text(this.statusText())
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
        }
      }
      .width(222)
      .height(222)
      .borderRadius(111)
      .justifyContent(FlexAlign.Center)
      .radialGradient({
        center: ['50%', '50%'],
        radius: 111,
        colors: [[$r('app.color.dial_glow_inner'), 0], [$r('app.color.dial_glow_outer'), 0.72]]
      })
      .border({ width: 1, color: $r('app.color.accent_ring') })
      .shadow({ radius: 28, color: $r('app.color.dial_shadow') })
      .scale({ x: this.scaleNow(), y: this.scaleNow() })
      .animation({
        duration: this.playing && !this.reduceMotion ? Motion.breathe : 0,
        iterations: this.playing && !this.reduceMotion ? -1 : 1,
        playMode: PlayMode.Alternate,
        curve: Curve.EaseInOut
      })
      .onClick(() => this.onTap())
      .accessibilityText(this.playing ? '暂停' : '播放')
    }
    .width(250)
    .height(250)
  }
}
