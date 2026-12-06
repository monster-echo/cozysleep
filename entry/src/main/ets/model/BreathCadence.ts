/**
 * 纯 TypeScript 自定义呼吸节拍与时长归一、0 秒屏息跳过逻辑。
 * 不依赖任何 @kit.* 原生模块，可在宿主机直接运行单测。
 */

export type BreathPhaseKind = 'in' | 'inHalf' | 'inMore' | 'hold' | 'out' | 'holdOut';

export interface BreathPhaseSpec {
  name: string;
  seconds: number;
  kind: BreathPhaseKind;
}

export interface CustomBreathCadence {
  /** 吸气秒数（2..8） */
  inhaleSec: number;
  /** 吸后屏息秒数（0..8；0 表示跳过） */
  holdInSec: number;
  /** 呼气秒数（2..10） */
  exhaleSec: number;
  /** 呼后屏息秒数（0..8；0 表示跳过） */
  holdOutSec: number;
}

/** 呼吸练习可选时长（分钟）。 */
export const BREATH_SESSION_MINUTES: number[] = [1, 3, 5, 10, 15, 20];

export const DEFAULT_CUSTOM_BREATH: CustomBreathCadence = {
  inhaleSec: 4,
  holdInSec: 4,
  exhaleSec: 6,
  holdOutSec: 2
};

function clampInt(val: unknown, min: number, max: number, fallback: number): number {
  if (typeof val !== 'number' || !Number.isFinite(val)) {
    return fallback;
  }
  return Math.max(min, Math.min(max, Math.round(val)));
}

/** 校验并钳制自定义呼吸四段秒数：吸气 2–8s · 屏息 0–8s · 呼气 2–10s · 呼后屏息 0–8s。 */
export function normalizeCustomBreathCadence(raw?: Partial<CustomBreathCadence> | null): CustomBreathCadence {
  if (!raw || typeof raw !== 'object') {
    return {
      inhaleSec: DEFAULT_CUSTOM_BREATH.inhaleSec,
      holdInSec: DEFAULT_CUSTOM_BREATH.holdInSec,
      exhaleSec: DEFAULT_CUSTOM_BREATH.exhaleSec,
      holdOutSec: DEFAULT_CUSTOM_BREATH.holdOutSec
    };
  }
  return {
    inhaleSec: clampInt(raw.inhaleSec, 2, 8, DEFAULT_CUSTOM_BREATH.inhaleSec),
    holdInSec: clampInt(raw.holdInSec, 0, 8, DEFAULT_CUSTOM_BREATH.holdInSec),
    exhaleSec: clampInt(raw.exhaleSec, 2, 10, DEFAULT_CUSTOM_BREATH.exhaleSec),
    holdOutSec: clampInt(raw.holdOutSec, 0, 8, DEFAULT_CUSTOM_BREATH.holdOutSec)
  };
}

/** 校验练习时长（1 / 3 / 5 / 10 / 15 / 20 分钟），非法值回退 5 分钟。 */
export function normalizeBreathSessionMinutes(minutes: unknown): number {
  if (typeof minutes === 'number' && BREATH_SESSION_MINUTES.indexOf(minutes) >= 0) {
    return minutes;
  }
  return 5;
}

/**
 * 将自定义四段节拍转换为实际运行的阶段数组，自动平滑跳过所有 0 秒屏息阶段。
 */
export function buildCustomBreathPhases(cadence: Partial<CustomBreathCadence> | null | undefined): BreathPhaseSpec[] {
  const c = normalizeCustomBreathCadence(cadence);
  const phases: BreathPhaseSpec[] = [
    { name: '慢慢吸气', seconds: c.inhaleSec, kind: 'in' }
  ];
  if (c.holdInSec > 0) {
    phases.push({ name: '轻柔屏息', seconds: c.holdInSec, kind: 'hold' });
  }
  phases.push({ name: '缓缓呼气', seconds: c.exhaleSec, kind: 'out' });
  if (c.holdOutSec > 0) {
    phases.push({ name: '呼后屏息', seconds: c.holdOutSec, kind: 'holdOut' });
  }
  return phases;
}

/** 生成自定义节拍的简短说明（用于副标题展示）。 */
export function formatCustomCadenceSummary(cadence: Partial<CustomBreathCadence> | null | undefined): string {
  const c = normalizeCustomBreathCadence(cadence);
  const parts: string[] = [`吸气 ${c.inhaleSec}s`];
  if (c.holdInSec > 0) {
    parts.push(`屏息 ${c.holdInSec}s`);
  }
  parts.push(`呼气 ${c.exhaleSec}s`);
  if (c.holdOutSec > 0) {
    parts.push(`呼后屏息 ${c.holdOutSec}s`);
  }
  const cycleSec = c.inhaleSec + c.holdInSec + c.exhaleSec + c.holdOutSec;
  return `${parts.join(' · ')}（每轮 ${cycleSec}s）`;
}
