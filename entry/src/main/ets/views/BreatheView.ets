import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MixEngine } from 'core-audio';
import { ProBadge, ToastQueue } from 'core-shell';
import { Radius, Space, Type } from '../common/Theme';
import { SoundCatalog } from '../data/SoundCatalog';
import {
  BREATH_SESSION_MINUTES,
  BreathPhaseSpec,
  buildCustomBreathPhases,
  formatCustomCadenceSummary
} from '../model/SleepDiaryLogic';
import { SleepStore } from '../services/SleepStore';

const TAG = 'CozyBreathe';

interface BreathMode {
  id: string;
  name: string;
  subtitle: string;
  pro: boolean;
  phases: BreathPhaseSpec[];
}

const MODES: BreathMode[] = [
  {
    id: '478',
    name: '4-7-8 助眠',
    subtitle: '延长呼气，引导副交感神经入眠',
    pro: false,
    phases: [
      { name: '慢慢吸气', seconds: 4, kind: 'in' },
      { name: '轻柔屏息', seconds: 7, kind: 'hold' },
      { name: '缓缓呼气', seconds: 8, kind: 'out' }
    ]
  },
  {
    id: 'coherent',
    name: '谐振呼吸',
    subtitle: '6 秒吸呼等长，平衡心率变异性',
    pro: false,
    phases: [
      { name: '均匀吸气', seconds: 6, kind: 'in' },
      { name: '均匀呼气', seconds: 6, kind: 'out' }
    ]
  },
  {
    id: 'box',
    name: '箱式放松',
    subtitle: '四角等拍节律，平复睡前思绪',
    pro: true,
    phases: [
      { name: '吸气', seconds: 4, kind: 'in' },
      { name: '屏息', seconds: 4, kind: 'hold' },
      { name: '呼气', seconds: 4, kind: 'out' },
      { name: '屏息', seconds: 4, kind: 'holdOut' }
    ]
  },
  {
    id: 'sigh',
    name: '生理叹息',
    subtitle: '两段吸气接长呼，快速卸下紧绷',
    pro: true,
    phases: [
      { name: '深吸气', seconds: 3, kind: 'inHalf' },
      { name: '再补吸一口', seconds: 1.5, kind: 'inMore' },
      { name: '绵长呼气', seconds: 7, kind: 'out' }
    ]
  },
  {
    id: 'relax48',
    name: '4-8 深松弛',
    subtitle: '不屏息倍长呼气，温和深层放松',
    pro: true,
    phases: [
      { name: '轻柔吸气', seconds: 4, kind: 'in' },
      { name: '深长呼气', seconds: 8, kind: 'out' }
    ]
  },
  {
    id: 'custom',
    name: '自定义节拍',
    subtitle: '自由设定吸气、屏息与呼气秒数',
    pro: true,
    phases: []
  }
];

const HALO_OUT: number = 0.86;
const HALO_HALF: number = 1.12;
const HALO_IN: number = 1.22;
const HALO_IDLE: number = 1.0;

@ComponentV2
struct ModeChip {
  @Param modeIndex: number = 0;
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Row({ space: Space.xxs }) {
      Text(MODES[this.modeIndex].name)
        .fontSize(Type.bodySm)
        .fontWeight(this.selected() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selected() ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
      if (MODES[this.modeIndex].pro && !this.store.isPro) {
        ProBadge()
      }
    }
    .height(44)
    .padding({ left: Space.m, right: Space.m })
    .borderRadius(Radius.pill)
    .backgroundColor(this.selected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
    .border({ width: this.selected() ? 1 : 0, color: $r('app.color.accent') })
    .accessibilitySelected(this.selected())
    .onClick(() => {
      const m = MODES[this.modeIndex];
      if (m.pro && !this.store.isPro) {
        this.store.openProSheet(`「${m.name}」为 Pro 专属呼吸模式`);
        return;
      }
      this.store.setBreatheModeIndex(this.modeIndex);
    })
  }

  private selected(): boolean {
    return this.store.breatheModeIndex === this.modeIndex;
  }
}

/** P4 科学呼吸引导：6 种模式（含自定义节拍）+ 1–20 分钟时长 + 提示音 / 轻震动 / 背景助眠音三开关。 */
@ComponentV2
export struct BreatheView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();
  @Local running: boolean = false;
  @Local phaseIndex: number = 0;
  @Local countDown: number = 4;
  @Local haloScale: number = HALO_IDLE;
  @Local keepAmbient: boolean = true;
  @Local cycles: number = 0;
  private phaseTimer: number = -1;
  private secondTimer: number = -1;
  private endAt: number = 0;
  private startedAt: number = 0;
  private handledAutoStartSeq: number = 0;

  @Monitor('store.breatheModeIndex')
  onModeChanged(): void {
    // 切换呼吸模式时重置阶段下标，防止从多阶段模式切向少阶段模式越界
    this.stopTimers();
    this.phaseIndex = 0;
    if (this.running) {
      this.phaseIndex = -1;
      this.nextPhase();
    } else {
      this.resetIdle();
    }
  }

  @Monitor('store.customBreath')
  onCustomCadenceChanged(): void {
    const phases = this.activePhases();
    if (!this.running) {
      this.resetIdle();
    } else if (this.phaseIndex >= phases.length) {
      this.phaseIndex = 0;
    }
  }

  @Monitor('store.breatheAutoStartSeq')
  onAutoStartRequested(): void {
    if (this.store.breatheAutoStartSeq > this.handledAutoStartSeq) {
      this.handledAutoStartSeq = this.store.breatheAutoStartSeq;
      if (!this.running) {
        this.start();
      }
    }
  }

  aboutToAppear(): void {
    this.resetIdle();
    if (this.store.breatheAutoStartSeq > this.handledAutoStartSeq) {
      this.handledAutoStartSeq = this.store.breatheAutoStartSeq;
      this.start();
    }
  }

  aboutToDisappear(): void {
    this.flushPartialSession();
    this.stopTimers();
    this.running = false;
  }

  private mode(): BreathMode {
    const idx = Math.max(0, Math.min(MODES.length - 1, this.store.breatheModeIndex));
    return MODES[idx];
  }

  private isCustomMode(): boolean {
    return this.mode().id === 'custom';
  }

  private activePhases(): BreathPhaseSpec[] {
    const m = this.mode();
    if (m.id === 'custom') {
      return buildCustomBreathPhases(this.store.customBreath);
    }
    return m.phases;
  }

  private subtitleText(): string {
    if (this.isCustomMode()) {
      return formatCustomCadenceSummary(this.store.customBreath);
    }
    return this.mode().subtitle;
  }

  private currentPhase(): BreathPhaseSpec {
    const phases = this.activePhases();
    const safeIdx = Math.max(0, Math.min(phases.length - 1, this.phaseIndex));
    return phases[safeIdx];
  }

  private resetIdle(): void {
    const phases = this.activePhases();
    this.phaseIndex = 0;
    this.countDown = phases.length > 0 ? Math.ceil(phases[0].seconds) : 4;
    this.cycles = 0;
    this.haloScale = HALO_IDLE;
  }

  private flushPartialSession(): void {
    if (this.running && this.startedAt > 0) {
      const started = this.startedAt;
      this.startedAt = 0;
      this.store.recordBreathingSession(started, Date.now());
    }
  }

  private toggle(): void {
    if (this.running) {
      this.flushPartialSession();
      this.stopTimers();
      this.running = false;
      this.resetIdle();
      return;
    }
    this.start();
  }

  private start(): void {
    if (this.keepAmbient && !this.engine.isPlaying && this.store.mix.length > 0) {
      this.store.play().catch(() => {
      });
    }
    this.running = true;
    this.cycles = 0;
    this.startedAt = Date.now();
    this.endAt = this.startedAt + this.store.breatheSessionMinutes * 60000;
    this.phaseIndex = -1;
    this.nextPhase();
  }

  private nextPhase(): void {
    if (!this.running) {
      return;
    }
    const phases = this.activePhases();
    if (phases.length === 0) {
      this.finish();
      return;
    }
    this.phaseIndex = (this.phaseIndex + 1) % phases.length;
    if (this.phaseIndex === 0) {
      if (Date.now() >= this.endAt) {
        this.finish();
        return;
      }
      this.cycles += 1;
    }
    const phase = phases[this.phaseIndex];
    this.countDown = Math.ceil(phase.seconds);
    this.animateHalo(phase);
    this.cue(phase);
    if (this.phaseTimer >= 0) {
      clearTimeout(this.phaseTimer);
    }
    this.phaseTimer = setTimeout(() => this.nextPhase(), Math.round(phase.seconds * 1000));
    if (this.secondTimer >= 0) {
      clearInterval(this.secondTimer);
    }
    this.secondTimer = setInterval(() => {
      if (this.countDown > 1) {
        this.countDown -= 1;
      }
    }, 1000);
  }

  private animateHalo(phase: BreathPhaseSpec): void {
    let target = this.haloScale;
    if (phase.kind === 'in' || phase.kind === 'inMore') {
      target = HALO_IN;
    } else if (phase.kind === 'inHalf') {
      target = HALO_HALF;
    } else if (phase.kind === 'out') {
      target = HALO_OUT;
    }
    if (this.store.settings.reduceMotion) {
      this.haloScale = target;
      return;
    }
    this.getUIContext().animateTo({
      duration: Math.round(phase.seconds * 1000),
      curve: Curve.EaseInOut
    }, () => {
      this.haloScale = target;
    });
  }

  private cue(phase: BreathPhaseSpec): void {
    const isInhale = phase.kind === 'in' || phase.kind === 'inHalf' || phase.kind === 'inMore';
    if (this.store.settings.breatheTone) {
      const path = isInhale ? SoundCatalog.CUE_IN
        : phase.kind === 'out' ? SoundCatalog.CUE_OUT : SoundCatalog.CUE_HOLD;
      const gain = phase.kind === 'hold' || phase.kind === 'holdOut' ? 0.35 : 0.6;
      this.engine.playCue(path, gain).catch(() => {
      });
    }
    if (this.store.settings.breatheHaptics) {
      const duration = isInhale ? 85 : phase.kind === 'out' ? 120 : 40;
      vibrator.startVibration({ type: 'time', duration: duration }, { id: 0, usage: 'touch' })
        .catch((e: Error) => {
          hilog.debug(0x0001, TAG, 'vibrate skipped: %{public}s', e.message);
        });
    }
  }

  private finish(): void {
    this.flushPartialSession();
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

  private rhythmNumbers(): string {
    const parts: string[] = [];
    for (const phase of this.activePhases()) {
      parts.push(`${phase.seconds}`);
    }
    return parts.join(' · ');
  }

  @Builder
  cadenceSliderRow(label: string, value: number, min: number, max: number, allowSkip: boolean, onUpdate: (v: number) => void) {
    Row({ space: Space.s }) {
      Text(label)
        .width(64)
        .fontSize(Type.bodySm)
        .fontColor($r('app.color.ink_primary'))
      Slider({ value: value, min: min, max: max, step: 1, style: SliderStyle.OutSet })
        .layoutWeight(1)
        .height(44)
        .trackThickness(3)
        .trackColor($r('app.color.field_border'))
        .selectedColor($r('app.color.accent'))
        .blockColor($r('app.color.ink_bright'))
        .blockBorderColor($r('app.color.bg_card'))
        .blockBorderWidth(2)
        .blockSize({ width: 20, height: 20 })
        .accessibilityText(`${label}秒数`)
        .onChange((val: number) => {
          const rounded = Math.round(val);
          if (rounded !== value) {
            onUpdate(rounded);
          }
        })
      Text(allowSkip && value === 0 ? '跳过' : `${value} 秒`)
        .width(44)
        .textAlign(TextAlign.End)
        .fontSize(Type.bodySm)
        .fontWeight(FontWeight.Medium)
        .fontColor(allowSkip && value === 0 ? $r('app.color.ink_secondary') : $r('app.color.ink_bright'))
        .fontFeature('"tnum" on')
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
  }

  @Builder
  customCadenceCard() {
    Column({ space: Space.xs }) {
      Row() {
        Text('自定义节拍设定')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        Blank()
        Text('0 秒自动跳过屏息')
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
      }
      .width('100%')

      this.cadenceSliderRow('吸气', this.store.customBreath.inhaleSec, 2, 8, false, (v: number) => {
        this.store.setCustomBreathCadence({ inhaleSec: v });
      })
      this.cadenceSliderRow('屏息', this.store.customBreath.holdInSec, 0, 8, true, (v: number) => {
        this.store.setCustomBreathCadence({ holdInSec: v });
      })
      this.cadenceSliderRow('呼气', this.store.customBreath.exhaleSec, 2, 10, false, (v: number) => {
        this.store.setCustomBreathCadence({ exhaleSec: v });
      })
      this.cadenceSliderRow('呼后屏息', this.store.customBreath.holdOutSec, 0, 8, true, (v: number) => {
        this.store.setCustomBreathCadence({ holdOutSec: v });
      })
    }
    .width('100%')
    .padding(Space.m)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .margin({ bottom: Space.m })
  }

  @Builder
  togglePill(icon: Resource, label: string, on: boolean, onToggle: () => void) {
    Row({ space: Space.xs }) {
      SymbolGlyph(icon)
        .fontSize(16)
        .fontColor([on ? $r('app.color.accent_text') : $r('app.color.ink_secondary')])
      Text(label)
        .fontSize(Type.bodySm)
        .fontWeight(on ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(on ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
    }
    .height(44)
    .padding({ left: Space.s, right: Space.s })
    .borderRadius(Radius.pill)
    .backgroundColor(on ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
    .border({ width: on ? 1 : 0, color: $r('app.color.accent') })
    .accessibilityText(`${label}，${on ? '已开启' : '已关闭'}`)
    .accessibilityChecked(on)
    .onClick(() => onToggle())
  }

  build() {
    Column() {
      Row() {
        Text('呼吸助眠')
          .fontSize(Type.page)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        Blank()
        if (this.running) {
          Text(`第 ${this.cycles} 轮 · ${Math.max(1, Math.ceil((this.endAt - Date.now()) / 60000))} 分钟后结束`)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
        }
      }
      .width('100%')
      .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.xs })

      // 6 种科学呼吸模式横滑条（含自定义节拍）
      Scroll() {
        Row({ space: Space.xs }) {
          ForEach(MODES, (mode: BreathMode, index: number) => {
            ModeChip({ modeIndex: index })
          }, (mode: BreathMode) => mode.id)
        }
        .constraintSize({ minWidth: '100%' })
        .padding({ left: Space.l, right: Space.l })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')

      Text(this.subtitleText())
        .fontSize(Type.bodySm)
        .fontColor($r('app.color.ink_secondary'))
        .margin({ top: Space.xs, bottom: Space.xs })
        .padding({ left: Space.l, right: Space.l })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Scroll() {
        Column() {
          Column() {
            Stack() {
            Column() {
              if (this.running) {
                Text(this.currentPhase().name)
                  .fontSize(Type.page)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.ink_bright'))
              } else {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(28)
                  .fontColor([$r('app.color.ink_bright')])
              }
              Text(this.running ? `${this.countDown}` : this.rhythmNumbers())
                .fontSize(this.running ? Type.page : Type.body)
                .fontColor(this.running ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
                .margin({ top: Space.xs })
                .textAlign(TextAlign.Center)
                .letterSpacing(3)
            }
            .justifyContent(FlexAlign.Center)
          }
          .width(208)
          .height(208)
          .borderRadius(104)
          .radialGradient({
            center: ['50%', '50%'],
            radius: 104,
            colors: [[$r('app.color.breathe_glow_0'), 0], [$r('app.color.breathe_glow_1'), 0.65], [$r('app.color.transparent'), 0.78]]
          })
          .border({ width: 1, color: $r('app.color.accent_ring') })
          .scale({ x: this.haloScale, y: this.haloScale })
          .margin({ top: this.isCustomMode() ? Space.m : Space.xl, bottom: this.isCustomMode() ? Space.m : Space.xl })
          .accessibilityText(this.running ? `${this.currentPhase().name}，${this.countDown} 秒，点按停止` : '点按开始呼吸练习')
          .onClick(() => this.toggle())

          if (this.isCustomMode()) {
            this.customCadenceCard()
          }

          // 练习时长（1 / 3 / 5 / 10 / 15 / 20 分钟，持久化在 SleepStore）
          Column({ space: Space.xs }) {
            Text('练习时长')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
            Scroll() {
              Row({ space: Space.xs }) {
                ForEach(BREATH_SESSION_MINUTES, (minutes: number) => {
                  Button(`${minutes} 分钟`)
                    .height(44)
                    .fontSize(Type.bodySm)
                    .fontWeight(this.store.breatheSessionMinutes === minutes ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(this.store.breatheSessionMinutes === minutes ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
                    .padding({ left: Space.m, right: Space.m })
                    .borderRadius(Radius.pill)
                    .backgroundColor(this.store.breatheSessionMinutes === minutes ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
                    .border({ width: this.store.breatheSessionMinutes === minutes ? 1 : 0, color: $r('app.color.accent') })
                    .accessibilityText(`练习 ${minutes} 分钟`)
                    .accessibilitySelected(this.store.breatheSessionMinutes === minutes)
                    .onClick(() => {
                      this.store.setBreatheSessionMinutes(minutes);
                      if (this.running && this.startedAt > 0) {
                        this.endAt = this.startedAt + minutes * 60000;
                      }
                    })
                }, (minutes: number) => `${minutes}`)
              }
              .constraintSize({ minWidth: '100%' })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .width('100%')
          }
          .width('100%')

          // 提示音 / 轻震动 / 背景助眠音（SymbolGlyph 图标，禁绝按钮 emoji）
          Row({ space: Space.xs }) {
            this.togglePill(
              this.store.settings.breatheTone ? $r('sys.symbol.speaker_wave_2') : $r('sys.symbol.speaker_slash'),
              '提示音',
              this.store.settings.breatheTone,
              () => {
                this.store.setBreatheTone(!this.store.settings.breatheTone);
              }
            )
            this.togglePill(
              $r('sys.symbol.statusbar_rectangle_portrait_wave_2'),
              '轻震动',
              this.store.settings.breatheHaptics,
              () => {
                this.store.setBreatheHaptics(!this.store.settings.breatheHaptics);
              }
            )
            this.togglePill(
              $r('sys.symbol.waveform'),
              '背景助眠音',
              this.keepAmbient,
              () => {
                this.keepAmbient = !this.keepAmbient;
                if (this.running) {
                  if (this.keepAmbient && !this.engine.isPlaying && this.store.mix.length > 0) {
                    this.store.play().catch(() => {
                    });
                  } else if (!this.keepAmbient && this.engine.isPlaying) {
                    this.store.pause().catch(() => {
                    });
                  }
                }
              }
            )
          }
          .margin({ top: Space.m, bottom: Space.xl })
          }
          .width('100%')
          .constraintSize({ maxWidth: 560 })
          .padding({ left: Space.l, right: Space.l })
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }
}
