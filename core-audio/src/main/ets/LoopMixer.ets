import { PcmClip } from './PcmWav';

/** 混音器统一输出格式：44.1 kHz / 立体声 / 16-bit（每帧 2 个采样）。 */
export const MIX_SAMPLE_RATE: number = 44100;
export const MIX_CHANNELS: number = 2;

/** 软削波的拐点：超过它的样本被平滑压回 1.0 以内，只在多轨同时拉满时才会碰到。 */
const KNEE: number = 0.9;

/** int16 采样归一到 ±1.0。折算进每轨的增益里，内层循环仍然只做一次乘法。 */
const INV: number = 1 / 32768;

/** 混音器里的一轨。 */
export class MixTrack {
  readonly id: string;
  readonly clip: PcmClip;
  /** true = 循环播放；false = 一次性提示音，放完自动结束 */
  readonly loop: boolean;
  /** 是否属于事件/细节型音轨（智能声景递减在后半程对其做温和衰减） */
  readonly transient: boolean;
  /** 用户设定的音量（0..1，已含素材预增益） */
  volume: number;
  /** 当前实际增益，含斜坡过程 */
  gain: number;
  /** 斜坡目标 */
  target: number;
  /** 斜坡剩余毫秒数；<=0 表示已到位 */
  rampLeft: number = 0;
  /** 下一帧要读的采样帧位置 */
  cursor: number = 0;
  /** 一次性音频已读完，或被标记移除且已淡出到静音 */
  finished: boolean = false;
  /** 调用方要求移除：先淡出，静音后才真正拿掉 */
  removing: boolean = false;

  constructor(id: string, clip: PcmClip, volume: number, loop: boolean, fadeInMs: number,
    transient: boolean = false) {
    this.id = id;
    this.clip = clip;
    this.loop = loop;
    this.transient = transient;
    this.volume = Math.max(0, Math.min(1, volume));
    this.gain = 0;
    this.target = this.volume;
    this.rampLeft = fadeInMs;
  }
}

/**
 * 多轨无缝循环混音器（纯计算，不依赖任何系统能力）。
 *
 * - 每轨按帧游标循环读取，到尾就回绕到 0：素材首尾已在离线合成时交叉淡化，所以循环点没有接缝；
 * - 每轨增益在本块内逐样本线性插值，拖音量滑块 / 淡入淡出都不会有拉链噪声；
 * - 总增益单独一层，定时渐弱、起播淡入、暂停淡出都走这里；一次性音频（提示音）走旁路，
 *   不受总增益影响，否则环境音暂停时提示音会跟着消失、环境音渐弱时会被提示音顶得一胀一缩；
 * - 多轨同时较响时按 sqrt(Σ v²) 自动留出余量，再用软削波兜底，不产生硬削顶的破音。
 */
export class LoopMixer {
  private tracks: MixTrack[] = [];
  /** 循环轨的累加器：要乘总增益 */
  private acc: Float32Array = new Float32Array(0);
  /** 一次性音频的累加器：自带包络，不乘总增益 */
  private accCue: Float32Array = new Float32Array(0);
  private master: number = 1;
  private masterTarget: number = 1;
  private masterRampLeft: number = 0;
  /** 智能声景递减：对 transient 细节轨的缩放系数（1..0.5） */
  private transientScale: number = 1;
  private transientTarget: number = 1;
  private transientRampLeft: number = 0;
  /** 由轨数与音量决定的余量系数，轨集合变化时重算 */
  private headroom: number = 1;

  size(): number {
    return this.tracks.length;
  }

  has(id: string): boolean {
    return LoopMixer.find(this.tracks, id) !== null;
  }

  /** 余量系数只看循环轨；一次性音频不参与。 */
  hasLooping(): boolean {
    for (const t of this.tracks) {
      if (t.loop && !t.removing) {
        return true;
      }
    }
    return false;
  }

  /** 是否还有没放完的一次性音频（呼吸提示音之类）。 */
  hasOneShot(): boolean {
    for (const t of this.tracks) {
      if (!t.loop && !t.finished) {
        return true;
      }
    }
    return false;
  }

  /** 加入一轨（同 id 的旧轨立即让位）。新轨从静音淡入，避免切歌时的爆音。 */
  add(track: MixTrack): void {
    LoopMixer.splice(this.tracks, track.id);
    this.tracks.push(track);
    this.rebuildHeadroom();
  }

  /** 移除一轨：先淡出，真正拿掉发生在 collectFinished 里。 */
  remove(id: string, rampMs: number = 300): void {
    const track = LoopMixer.find(this.tracks, id);
    if (!track) {
      return;
    }
    track.removing = true;
    track.target = 0;
    track.rampLeft = rampMs;
    this.rebuildHeadroom();
  }

  removeNow(id: string): void {
    if (LoopMixer.splice(this.tracks, id)) {
      this.rebuildHeadroom();
    }
  }

  clear(): void {
    this.tracks = [];
    this.headroom = 1;
  }

  /** 调某一轨音量；rampMs 内平滑过渡。 */
  setVolume(id: string, volume: number, rampMs: number = 120): void {
    const track = LoopMixer.find(this.tracks, id);
    if (!track) {
      return;
    }
    track.volume = Math.max(0, Math.min(1, volume));
    if (!track.removing) {
      track.target = track.volume;
      track.rampLeft = rampMs;
    }
    this.rebuildHeadroom();
  }

  /**
   * 设置总增益目标。定时渐弱时每个块都调用一次、rampMs 取本块时长，
   * 总增益就会贴着曲线逐块走，不会有台阶。
   */
  setMaster(target: number, rampMs: number): void {
    this.masterTarget = Math.max(0, target);
    this.masterRampLeft = Math.max(0, rampMs);
  }

  setTransientScale(target: number, rampMs: number): void {
    this.transientTarget = Math.max(0, Math.min(1, target));
    this.transientRampLeft = Math.max(0, rampMs);
  }

  masterNow(): number {
    return this.master;
  }

  /** 取走本块之后已经结束的轨（一次性提示音放完、或淡出完毕的被移除轨）。 */
  collectFinished(): MixTrack[] {
    const done: MixTrack[] = [];
    for (let i = this.tracks.length - 1; i >= 0; i--) {
      if (this.tracks[i].finished) {
        done.push(this.tracks[i]);
        this.tracks.splice(i, 1);
      }
    }
    if (done.length > 0) {
      this.rebuildHeadroom();
    }
    return done;
  }

  /**
   * 渲染一块：frames 帧 × 2 声道写进 out。
   * chunkMs 是这一块的时长，所有斜坡都以它为步长推进。
   */
  render(out: Int16Array, frames: number, chunkMs: number): void {
    const count = frames * MIX_CHANNELS;
    if (this.acc.length < count) {
      this.acc = new Float32Array(count);
    }
    if (this.accCue.length < count) {
      this.accCue = new Float32Array(count);
    }
    const accMix = this.acc;
    const accCue = this.accCue;
    accMix.fill(0, 0, count);
    accCue.fill(0, 0, count);
    const ts0 = this.transientScale;
    let ts1 = this.transientTarget;
    if (this.transientRampLeft > 0) {
      const kt = Math.min(1, chunkMs / this.transientRampLeft);
      ts1 = ts0 + (this.transientTarget - ts0) * kt;
      this.transientRampLeft -= chunkMs;
    }
    this.transientScale = ts1;
    for (const t of this.tracks) {
      if (t.gain < 0.00001 && t.target < 0.00001 && !t.removing && t.rampLeft <= 0 && t.cursor === 0) {
        continue;
      }
      const acc = t.loop ? accMix : accCue;
      const src = t.clip.samples;
      const framesInClip = t.clip.frames;
      const stereo = t.clip.channels === 2;
      // 本块首尾的增益
      const g0 = t.gain;
      let g1 = t.target;
      if (t.rampLeft > 0) {
        const k = Math.min(1, chunkMs / t.rampLeft);
        g1 = g0 + (t.target - g0) * k;
        t.rampLeft -= chunkMs;
      }
      t.gain = g1;
      const eff0 = t.loop && t.transient ? g0 * ts0 : g0;
      const eff1 = t.loop && t.transient ? g1 * ts1 : g1;
      // 增益里预先乘上 int16 的归一系数
      const gStep = (eff1 - eff0) / frames * INV;
      let g = eff0 * INV;
      let pos = t.cursor;
      if (!stereo) {
        for (let i = 0; i < frames; i++) {
          const s = src[pos] * g;
          const o = i * 2;
          acc[o] += s;
          acc[o + 1] += s;
          g += gStep;
          pos++;
          if (pos >= framesInClip) {
            if (t.loop) {
              pos = 0;
            } else {
              t.finished = true;
              break;
            }
          }
        }
      } else {
        for (let i = 0; i < frames; i++) {
          const p = pos * 2;
          const o = i * 2;
          acc[o] += src[p] * g;
          acc[o + 1] += src[p + 1] * g;
          g += gStep;
          pos++;
          if (pos >= framesInClip) {
            if (t.loop) {
              pos = 0;
            } else {
              t.finished = true;
              break;
            }
          }
        }
      }
      t.cursor = pos;
      // 被要求移除的轨，淡到听不见就算结束
      if (t.removing && t.gain < 0.0005 && t.rampLeft <= 0) {
        t.finished = true;
      }
    }
    // 总增益：同样在本块内线性走到位
    const m0 = this.master;
    let m1 = this.masterTarget;
    if (this.masterRampLeft > 0) {
      const k = Math.min(1, chunkMs / this.masterRampLeft);
      m1 = m0 + (this.masterTarget - m0) * k;
      this.masterRampLeft -= chunkMs;
    }
    this.master = m1;
    const mStep = (m1 - m0) / frames;
    let m = m0 * this.headroom;
    const mInc = mStep * this.headroom;
    for (let i = 0; i < count; i++) {
      let v = accMix[i] * m + accCue[i];
      m += mInc;
      if (v > KNEE) {
        // 软削波：0.9 以上平滑压向 1.0
        v = KNEE + (1 - KNEE) * ((v - KNEE) / (1 - KNEE)) / (1 + (v - KNEE) / (1 - KNEE));
      } else if (v < -KNEE) {
        const x = (-v - KNEE) / (1 - KNEE);
        v = -(KNEE + (1 - KNEE) * x / (1 + x));
      }
      out[i] = v * 32767;
    }
  }

  /**
   * 余量系数：轨越多、音量越大，总增益越往回收，但单轨或音量小时不放大。
   * 单轨满音量时系数为 1；6 轨全开满音量约 -5 dB。
   */
  private rebuildHeadroom(): void {
    let sum = 0;
    for (const t of this.tracks) {
      if (!t.removing && t.loop) {
        sum += t.volume * t.volume;
      }
    }
    this.headroom = Math.min(1, 1 / Math.sqrt(sum * 0.45 + 0.000001));
  }

  private static find(list: MixTrack[], id: string): MixTrack | null {
    for (const t of list) {
      if (t.id === id) {
        return t;
      }
    }
    return null;
  }

  private static splice(list: MixTrack[], id: string): boolean {
    for (let i = list.length - 1; i >= 0; i--) {
      if (list[i].id === id) {
        list.splice(i, 1);
        return true;
      }
    }
    return false;
  }
}
