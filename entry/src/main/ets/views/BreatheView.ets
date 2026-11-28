import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MixEngine } from 'core-audio';
import { ProBadge, ToastQueue } from 'core-shell';
import { SoundCatalog } from '../data/SoundCatalog';
import { SleepStore } from '../services/SleepStore';

const TAG = 'CozyBreathe';

/** 一个呼吸阶段：吸气 / 屏息 / 呼气（holdOut = 呼气后的屏息，光晕保持收缩）。 */
interface BreathPhase {
  name: string;
  seconds: number;
  kind: string;
}

interface BreathMode {
  id: string;
  name: string;
  pro: boolean;
  phases: BreathPhase[];
}

const MODES: BreathMode[] = [
  {
    id: '478', name: '4-7-8 助眠', pro: false, phases: [
      { name: '慢慢吸气', seconds: 4, kind: 'in' },
      { name: '轻柔屏息', seconds: 7, kind: 'hold' },
      { name: '缓缓呼气', seconds: 8, kind: 'out' }
    ]
  },
  {
    id: 'box', name: '箱式放松', pro: true, phases: [
      { name: '吸气', seconds: 4, kind: 'in' },
      { name: '屏息', seconds: 4, kind: 'hold' },
      { name: '呼气', seconds: 4, kind: 'out' },
      { name: '屏息', seconds: 4, kind: 'holdOut' }
    ]
  }
];

const SESSION_MINUTES: number[] = [3, 5, 10];

/** 光晕缩放：呼气末最小、吸气末最大。 */
const HALO_OUT: number = 0.86;
const HALO_IN: number = 1.22;
const HALO_IDLE: number = 1.0;

/** 模式切换胶囊。 */
@ComponentV2
struct ModeChip {
  @Param modeIndex: number = 0;
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Row({ space: 4 }) {
      Text(MODES[this.modeIndex].name)
        .fontSize(13)
        .fontWeight(this.selected() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selected() ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
      if (MODES[this.modeIndex].pro && !this.store.isPro) {
        ProBadge()
      }
    }
    .height(36)
    .padding({ left: 14, right: 14 })
    .borderRadius(999)
    .backgroundColor(this.selected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
    .border({ width: this.selected() ? 1 : 0, color: $r('app.color.accent') })
    .onClick(() => {
      if (MODES[this.modeIndex].pro && !this.store.isPro) {
        this.store.openProSheet('「箱式放松」呼吸为 Pro 专属');
        return;
      }
      this.store.breatheModeIndex = this.modeIndex;
    })
  }

  private selected(): boolean {
    return this.store.breatheModeIndex === this.modeIndex;
  }
}

/** P4 呼吸助眠：柔和光晕随节奏舒张收缩，阶段起始给一声轻提示音 / 一下轻震动。 */
@ComponentV2
export struct BreatheView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();
  @Local running: boolean = false;
  @Local phaseIndex: number = 0;
  @Local countDown: number = 4;
  @Local haloScale: number = HALO_IDLE;
  @Local sessionMinutes: number = 5;
  @Local keepAmbient: boolean = true;
  /** 已完成的呼吸循环数，练习中显示「第 N 轮」 */
  @Local cycles: number = 0;
  private phaseTimer: number = -1;
  private secondTimer: number = -1;
  private endAt: number = 0;

  aboutToAppear(): void {
    this.resetIdle();
  }

  aboutToDisappear(): void {
    // 离开呼吸页就停掉节律提示；背景助眠音不受影响
    this.stopTimers();
    this.running = false;
  }

  private mode(): BreathMode {
    return MODES[this.store.breatheModeIndex];
  }

  private resetIdle(): void {
    this.phaseIndex = 0;
    this.countDown = this.mode().phases[0].seconds;
    this.cycles = 0;
    this.haloScale = HALO_IDLE;
  }

  private toggle(): void {
    if (this.running) {
      this.stopTimers();
      this.running = false;
      this.resetIdle();
      return;
    }
    this.start();
  }

  private start(): void {
    // 「保留背景助眠音」：没在放的话先把当前配方带起来，练习结束后不打断它
    if (this.keepAmbient && !this.engine.isPlaying && this.store.mix.length > 0) {
      this.store.play().catch(() => {
      });
    }
    this.running = true;
    this.cycles = 0;
    this.endAt = Date.now() + this.sessionMinutes * 60000;
    this.phaseIndex = -1;
    this.nextPhase();
  }

  private nextPhase(): void {
    if (!this.running) {
      return;
    }
    const phases = this.mode().phases;
    this.phaseIndex = (this.phaseIndex + 1) % phases.length;
    if (this.phaseIndex === 0) {
      if (Date.now() >= this.endAt) {
        this.finish();
        return;
      }
      this.cycles += 1;
    }
    const phase = phases[this.phaseIndex];
    this.countDown = phase.seconds;
    this.animateHalo(phase);
    this.cue(phase);
    if (this.phaseTimer >= 0) {
      clearTimeout(this.phaseTimer);
    }
    this.phaseTimer = setTimeout(() => this.nextPhase(), phase.seconds * 1000);
    if (this.secondTimer >= 0) {
      clearInterval(this.secondTimer);
    }
    this.secondTimer = setInterval(() => {
      if (this.countDown > 1) {
        this.countDown -= 1;
      }
    }, 1000);
  }

  /** 吸气时光晕慢慢放大，呼气时缩小，屏息保持不动；关掉动效后直接跳到目标大小。 */
  private animateHalo(phase: BreathPhase): void {
    let target = this.haloScale;
    if (phase.kind === 'in') {
      target = HALO_IN;
    } else if (phase.kind === 'out') {
      target = HALO_OUT;
    }
    if (this.store.settings.reduceMotion) {
      this.haloScale = target;
      return;
    }
    this.getUIContext().animateTo({
      duration: phase.seconds * 1000,
      curve: Curve.EaseInOut
    }, () => {
      this.haloScale = target;
    });
  }

  /** 阶段起始的节律提示：极轻的一声，或一下微震动（闭眼也能跟上）。 */
  private cue(phase: BreathPhase): void {
    if (this.store.settings.breatheTone) {
      const path = phase.kind === 'in' ? SoundCatalog.CUE_IN
        : phase.kind === 'out' ? SoundCatalog.CUE_OUT : SoundCatalog.CUE_HOLD;
      this.engine.playCue(path, phase.kind === 'hold' || phase.kind === 'holdOut' ? 0.35 : 0.6)
        .catch(() => {
        });
    }
    if (this.store.settings.breatheHaptics) {
      const duration = phase.kind === 'in' ? 90 : phase.kind === 'out' ? 120 : 40;
      vibrator.startVibration({ type: 'time', duration: duration }, { id: 0, usage: 'touch' })
        .catch((e: Error) => {
          hilog.debug(0x0001, TAG, 'vibrate skipped: %{public}s', e.message);
        });
    }
  }

  private finish(): void {
    this.stopTimers();
    this.running = false;
    if (this.store.settings.breatheTone) {
      this.engine.playCue(SoundCatalog.CUE_DONE, 0.6).catch(() => {
      });
    }
    ToastQueue.show('练习结束，安心睡吧');
    this.resetIdle();
  }

  private stopTimers(): void {
    if (this.phaseTimer >= 0) {
      clearTimeout(this.phaseTimer);
      this.phaseTimer = -1;
    }
    if (this.secondTimer >= 0) {
      clearInterval(this.secondTimer);
      this.secondTimer = -1;
    }
  }

  /** 空闲时只用数字表达节奏（4 · 7 · 8），模式名在上面的胶囊里。 */
  private rhythmNumbers(): string {
    const parts: string[] = [];
    for (const phase of this.mode().phases) {
      parts.push(`${phase.seconds}`);
    }
    return parts.join(' · ');
  }

  build() {
    Column() {
      Row() {
        Text('呼吸助眠')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        Blank()
        if (this.running) {
          Text(`第 ${this.cycles} 轮 · ${Math.ceil((this.endAt - Date.now()) / 60000)} 分钟后结束`)
            .fontSize(13)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 4 })

      Column() {
        // 模式切换
        Row({ space: 8 }) {
          ForEach(MODES, (mode: BreathMode, index: number) => {
            ModeChip({ modeIndex: index })
          }, (mode: BreathMode) => mode.id)
        }

        Stack() {
          Column() {
            if (this.running) {
              Text(this.mode().phases[this.phaseIndex].name)
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_bright'))
            } else {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(28)
                .fontColor([$r('app.color.ink_bright')])
            }
            Text(this.running ? `${this.countDown}` : this.rhythmNumbers())
              .fontSize(this.running ? 22 : 15)
              .fontColor(this.running ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
              .margin({ top: 6 })
              .textAlign(TextAlign.Center)
              .letterSpacing(4)
          }
          .justifyContent(FlexAlign.Center)
        }
        .width(214)
        .height(214)
        .borderRadius(107)
        .radialGradient({
          center: ['50%', '50%'],
          radius: 107,
          colors: [['#3D6C7BD9', 0], ['#0F6C7BD9', 0.65], ['#006C7BD9', 0.78]]
        })
        .border({ width: 1, color: $r('app.color.accent_ring') })
        .scale({ x: this.haloScale, y: this.haloScale })
        .margin({ top: 40, bottom: 34 })
        .accessibilityText(this.running ? `${this.mode().phases[this.phaseIndex].name}，${this.countDown} 秒，点按停止` : '点按开始呼吸练习')
        .onClick(() => this.toggle())

        // 练习时长
        Row({ space: 8 }) {
          Text('练习时长')
            .fontSize(13)
            .fontColor($r('app.color.ink_secondary'))
          ForEach(SESSION_MINUTES, (minutes: number) => {
            Text(`${minutes} 分钟`)
              .fontSize(13)
              .fontWeight(this.sessionMinutes === minutes ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.sessionMinutes === minutes ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
              .height(32)
              .padding({ left: 12, right: 12 })
              .borderRadius(999)
              .backgroundColor(this.sessionMinutes === minutes ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
              .accessibilityText(`练习 ${minutes} 分钟`)
              .accessibilitySelected(this.sessionMinutes === minutes)
              .onClick(() => {
                this.sessionMinutes = minutes;
              })
          }, (minutes: number) => `${minutes}`)
        }
        .alignItems(VerticalAlign.Center)

        // 两个开关：闭眼轻震动 / 保留背景助眠音
        Row({ space: 10 }) {
          this.togglePill('📳', '闭眼轻震动', this.store.settings.breatheHaptics, () => {
            this.store.setBreatheHaptics(!this.store.settings.breatheHaptics);
          })
          this.togglePill('🌧️', '保留背景助眠音', this.keepAmbient, () => {
            this.keepAmbient = !this.keepAmbient;
          })
        }
        .margin({ top: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .constraintSize({ maxWidth: 560 })

      Blank()
        .height(24)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  togglePill(icon: string, label: string, on: boolean, onToggle: () => void) {
    Row({ space: 6 }) {
      Text(icon)
        .fontSize(14)
      Text(label)
        .fontSize(13)
        .fontWeight(on ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(on ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
    }
    .height(36)
    .padding({ left: 14, right: 14 })
    .borderRadius(999)
    .backgroundColor(on ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
    .accessibilityText(`${label}，${on ? '已开启' : '已关闭'}`)
    .accessibilityChecked(on)
    .onClick(() => onToggle())
  }
}
