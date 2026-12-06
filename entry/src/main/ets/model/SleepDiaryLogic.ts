/**
 * 纯 TypeScript 睡眠日记、05:00 分界夜晚归属、90 分钟睡眠周期推算、
 * 睡前放松清单、0-100 睡眠综合指数、趋势统计与 Markdown / CSV 导出逻辑。
 * 不依赖任何 @kit.* 原生模块，可在宿主机直接运行单测。
 */

export {
  BREATH_SESSION_MINUTES,
  BreathPhaseKind,
  BreathPhaseSpec,
  CustomBreathCadence,
  DEFAULT_CUSTOM_BREATH,
  buildCustomBreathPhases,
  formatCustomCadenceSummary,
  normalizeBreathSessionMinutes,
  normalizeCustomBreathCadence
} from './BreathCadence';

export type WakeUpState = '充沛' | '平静' | '一般' | '疲惫';

export const WAKE_UP_STATES: WakeUpState[] = ['充沛', '平静', '一般', '疲惫'];

export const SLEEP_TAGS: string[] = ['运动', '阅读', '呼吸练习', '咖啡因', '晚睡看屏', '压力'];

/** 自动记录的最短有效入睡会话：短于 3 分钟视为试听/误触，不计入正式睡眠会话。 */
export const MIN_AUTO_SLEEP_MS: number = 3 * 60 * 1000;

/** 呼吸练习完成记录的最短有效时长：1 分钟。 */
export const MIN_BREATHE_SESSION_MS: number = 60 * 1000;

/** 睡眠归属分界小时：凌晨 05:00 之前入睡仍归入前一晚。 */
export const SLEEP_DAY_BOUNDARY_HOUR: number = 5;

/** 标准睡眠周期时长：90 分钟（浅睡 → 深睡 → REM 循环）。 */
export const SLEEP_CYCLE_MINUTES: number = 90;

/** 平均入睡缓冲分钟数：躺下后约 15 分钟进入首个睡眠周期。 */
export const FALL_ASLEEP_BUFFER_MINUTES: number = 15;

/** 最晚咖啡因建议提前小时数：睡前 8 小时停止摄入咖啡/浓茶。 */
export const CAFFEINE_CUTOFF_HOURS: number = 8;

/** CSV UTF-8 BOM 头，确保 Excel / WPS 直接双击打开中文无乱码。 */
export const UTF8_BOM: string = '\uFEFF';

export interface SleepDiaryEntry {
  id: string;
  /** 归属夜晚 YYYY-MM-DD（以凌晨 05:00 为分界） */
  sleepDate: string;
  /** 入睡时间 HH:mm */
  bedtime: string;
  /** 醒来时间 HH:mm */
  wakeTime: string;
  /** 计算所得睡眠时长（分钟） */
  durationMinutes: number;
  /** 睡眠质量评分 1..5 */
  quality: number;
  /** 醒来状态 */
  wakeState: WakeUpState;
  /** 睡前影响因素 */
  tags: string[];
  /** 简短备注（<= 80 字） */
  note: string;
  /** 关联伴睡配方名称 */
  recipeName?: string;
  createdAt: number;
  updatedAt: number;
}

export interface AutoSleepSession {
  startedAt: number;
  endedAt: number;
  recipeId?: string;
  recipeName?: string;
  kind?: 'sleep' | 'nap' | 'breathe';
}

export interface SleepStatsSummary {
  /** 累计陪伴的夜晚数（按 05:00 睡眠日去重） */
  nights: number;
  /** 连续陪伴的夜晚数 */
  streak: number;
  /** 平均每晚时长（分钟） */
  avgMinutes: number;
  /** 本周陪伴的夜晚数 */
  thisWeek: number;
  /** 平均睡眠质量（1..5，无打卡时为 0） */
  avgQuality: number;
  /** 最常听配方名称 */
  topRecipe: string;
  /** 已完成呼吸练习次数（>= 1 分钟） */
  breatheCount: number;
  /** 累计呼吸练习分钟数 */
  breatheMinutes: number;
  /** 手动打卡条数 */
  diaryCount: number;
  /** 0..100 睡眠综合指数（无日记时为 0） */
  sleepScore: number;
}

export interface DailyTrendPoint {
  dateKey: string;
  shortLabel: string;
  durationMinutes: number;
  quality: number;
  hasDiary: boolean;
  hasAuto: boolean;
}

/** 睡眠周期推算模式：wakeAt = 我计划几点起床；sleepNow = 我现在准备入睡。 */
export type CycleCalcMode = 'wakeAt' | 'sleepNow';

export interface SleepCycleOption {
  /** 周期数：6 / 5 / 4 */
  cycles: number;
  /** 净睡眠分钟数：540 / 450 / 360 */
  sleepMinutes: number;
  /** 目标时刻 HH:mm（wakeAt 模式为建议上床时间，sleepNow 模式为建议醒来时间） */
  time: string;
  /** 时长标签，如 "7.5 小时" */
  hoursLabel: string;
  /** 推荐角标，如 "黄金推荐" */
  badge: string;
  /** 是否为 5 周期黄金推荐 */
  recommended: boolean;
  /** 该方案对应的最晚咖啡因建议时间 HH:mm（上床时间前推 8 小时） */
  caffeineCutoff: string;
}

export interface SleepCyclePlan {
  mode: CycleCalcMode;
  /** 归一后的锚点时刻 HH:mm */
  anchorTime: string;
  /** 预计入睡缓冲分钟（默认 15 分钟） */
  bufferMinutes: number;
  /** 黄金推荐上床时间 HH:mm */
  recommendedBedtime: string;
  /** 今日最晚咖啡因建议时间 HH:mm（黄金推荐上床时间 - 8h） */
  caffeineCutoff: string;
  /** 3 档周期方案 */
  options: SleepCycleOption[];
}

export interface WindDownItemDef {
  id: string;
  title: string;
  subtitle: string;
  action?: 'breathe' | 'play';
}

/** 睡前放松仪式清单（按 05:00 睡眠日归属持久化，次日自动翻篇）。 */
export const WIND_DOWN_ITEMS: WindDownItemDef[] = [
  { id: 'dim_lights', title: '调暗房间灯光', subtitle: '减少强光刺激，帮身体进入夜晚节律' },
  { id: 'mute_work', title: '放下工作消息', subtitle: '开启免打扰或飞行模式，把琐事留给明天' },
  { id: 'warm_relax', title: '温水热饮 / 泡脚', subtitle: '温暖末梢循环，温和卸下白天紧绷感' },
  { id: 'breathe_once', title: '完成一次呼吸引导', subtitle: '跟随 4-7-8 节律放慢呼吸与心率', action: 'breathe' },
  { id: 'ambient_ready', title: '调好伴睡音与渐弱定时', subtitle: '选一段柔和环境音，闭眼安心入睡', action: 'play' }
];

export interface WindDownState {
  /** 归属睡眠日 YYYY-MM-DD（以凌晨 05:00 为分界） */
  sleepDate: string;
  /** 已完成项 id 列表 */
  completedIds: string[];
  updatedAt: number;
}

export interface SleepScoreResult {
  /** 综合睡眠指数 0..100（无睡眠日记时为 0） */
  score: number;
  /** 等级：优佳 / 良好 / 平稳 / 待改善 / 待记录 */
  grade: string;
  /** 时长充足度子分 0..45（7–9 小时满分） */
  durationScore: number;
  /** 主观恢复感子分 0..35（基于 1–5 星评分） */
  qualityScore: number;
  /** 入睡规律度子分 0..20（基于近期入睡时刻波动） */
  regularityScore: number;
  /** 近期入睡时刻平均偏差（分钟） */
  bedtimeDeviationMinutes: number;
  /** 一句话温和解读（不做任何医疗诊断宣称） */
  summary: string;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function formatLocalYmd(d: Date): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

/**
 * 按凌晨 05:00 分界计算归属夜晚 YYYY-MM-DD：
 * 23:40 与次日 00:30 均归属同一晚，避免跨零点拆成两天。
 */
export function sleepDayKey(timestampMs: number): string {
  const d = new Date(timestampMs);
  const shift = d.getHours() < SLEEP_DAY_BOUNDARY_HOUR ? 1 : 0;
  const base = new Date(d.getFullYear(), d.getMonth(), d.getDate() - shift);
  return formatLocalYmd(base);
}

/** 解析 YYYY-MM-DD 为本地中午 Date，避免夏令时边界偏移。 */
export function parseYmdLocal(ymd: string): Date {
  const parts = ymd.split('-');
  if (parts.length !== 3) {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12, 0, 0);
  }
  const y = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10) - 1;
  const d = parseInt(parts[2], 10);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12, 0, 0);
  }
  return new Date(y, m, d, 12, 0, 0);
}

export function shiftSleepDate(ymd: string, deltaDays: number): string {
  const d = parseYmdLocal(ymd);
  d.setDate(d.getDate() + deltaDays);
  return formatLocalYmd(d);
}

export function parseHhMm(hhmm: string): { hour: number; minute: number } {
  const parts = (hhmm || '').trim().split(':');
  const h = parts.length > 0 ? parseInt(parts[0], 10) : 23;
  const m = parts.length > 1 ? parseInt(parts[1], 10) : 0;
  return {
    hour: isNaN(h) ? 23 : Math.max(0, Math.min(23, h)),
    minute: isNaN(m) ? 0 : Math.max(0, Math.min(59, m))
  };
}

export function formatHhMm(hour: number, minute: number): string {
  const h = Math.max(0, Math.min(23, Math.floor(hour)));
  const m = Math.max(0, Math.min(59, Math.floor(minute)));
  return `${pad2(h)}:${pad2(m)}`;
}

/** 按分钟偏移时钟时刻（支持跨午夜正负回绕）。 */
export function shiftClockMinutes(hhmm: string, deltaMinutes: number): string {
  const p = parseHhMm(hhmm);
  const total = (((p.hour * 60 + p.minute + Math.round(deltaMinutes)) % 1440) + 1440) % 1440;
  return formatHhMm(Math.floor(total / 60), total % 60);
}

/** 根据建议上床时间计算最晚咖啡因建议时间（bedtime - 8 小时）。 */
export function computeCaffeineCutoff(bedtimeHhMm: string): string {
  return shiftClockMinutes(bedtimeHhMm, -CAFFEINE_CUTOFF_HOURS * 60);
}

function cycleHoursLabel(sleepMinutes: number): string {
  const hours = sleepMinutes / 60;
  return Number.isInteger(hours) ? `${hours} 小时` : `${hours.toFixed(1)} 小时`;
}

function cycleBadge(cycles: number): string {
  if (cycles === 5) {
    return '黄金推荐';
  }
  if (cycles >= 6) {
    return '饱睡修复';
  }
  return '轻盈保底';
}

/**
 * 90 分钟睡眠周期推算器：
 * - Mode A ('wakeAt'，我计划几点起床)：倒推 6 / 5（黄金推荐）/ 4 个周期 + 15 分钟入睡缓冲的建议上床时间，并给出最晚咖啡因时间（上床前 8h）。
 * - Mode B ('sleepNow'，我现在准备入睡)：正推 15 分钟入睡缓冲 + 4 / 5（黄金推荐）/ 6 个周期后的最佳浅睡唤醒时间。
 */
export function calculateSleepCycles(
  mode: CycleCalcMode,
  anchorTime: string,
  bufferMinutes: number = FALL_ASLEEP_BUFFER_MINUTES
): SleepCyclePlan {
  const parsed = parseHhMm(anchorTime);
  const normAnchor = formatHhMm(parsed.hour, parsed.minute);
  const buf = Math.max(0, Math.min(60, Math.round(bufferMinutes)));
  const cycleList: number[] = mode === 'wakeAt' ? [6, 5, 4] : [4, 5, 6];
  const options: SleepCycleOption[] = [];

  for (let i = 0; i < cycleList.length; i++) {
    const c = cycleList[i];
    const sleepMins = c * SLEEP_CYCLE_MINUTES;
    const totalOffset = sleepMins + buf;
    const targetTime = mode === 'wakeAt'
      ? shiftClockMinutes(normAnchor, -totalOffset)
      : shiftClockMinutes(normAnchor, totalOffset);
    const optionBedtime = mode === 'wakeAt' ? targetTime : normAnchor;
    options.push({
      cycles: c,
      sleepMinutes: sleepMins,
      time: targetTime,
      hoursLabel: cycleHoursLabel(sleepMins),
      badge: cycleBadge(c),
      recommended: c === 5,
      caffeineCutoff: computeCaffeineCutoff(optionBedtime)
    });
  }

  let recommendedBedtime = normAnchor;
  if (mode === 'wakeAt') {
    for (let i = 0; i < options.length; i++) {
      if (options[i].recommended) {
        recommendedBedtime = options[i].time;
        break;
      }
    }
  }

  return {
    mode: mode,
    anchorTime: normAnchor,
    bufferMinutes: buf,
    recommendedBedtime: recommendedBedtime,
    caffeineCutoff: computeCaffeineCutoff(recommendedBedtime),
    options: options
  };
}

function isValidWindDownId(id: string): boolean {
  for (let i = 0; i < WIND_DOWN_ITEMS.length; i++) {
    if (WIND_DOWN_ITEMS[i].id === id) {
      return true;
    }
  }
  return false;
}

/**
 * 解析并按 05:00 睡眠日对齐睡前放松清单状态：
 * 跨过次日凌晨 05:00 后自动开启新一晚的空白清单；同一睡眠日（如 23:45 → 00:30）保持勾选。
 */
export function resolveWindDownState(rawJson: string, nowMs: number): WindDownState {
  const todayKey = sleepDayKey(nowMs);
  if (!rawJson) {
    return { sleepDate: todayKey, completedIds: [], updatedAt: nowMs };
  }
  try {
    const parsed = JSON.parse(rawJson) as Partial<WindDownState>;
    if (!parsed || parsed.sleepDate !== todayKey || !Array.isArray(parsed.completedIds)) {
      return { sleepDate: todayKey, completedIds: [], updatedAt: nowMs };
    }
    const cleanIds: string[] = [];
    for (let i = 0; i < parsed.completedIds.length; i++) {
      const id = parsed.completedIds[i];
      if (typeof id === 'string' && isValidWindDownId(id) && cleanIds.indexOf(id) < 0) {
        cleanIds.push(id);
      }
    }
    return {
      sleepDate: todayKey,
      completedIds: cleanIds,
      updatedAt: typeof parsed.updatedAt === 'number' ? parsed.updatedAt : nowMs
    };
  } catch (_e) {
    return { sleepDate: todayKey, completedIds: [], updatedAt: nowMs };
  }
}

/** 切换某项睡前放松习惯的勾选状态（自动对齐当前 05:00 睡眠日）。 */
export function toggleWindDownItem(state: WindDownState, itemId: string, nowMs: number): WindDownState {
  const todayKey = sleepDayKey(nowMs);
  const baseIds: string[] = state.sleepDate === todayKey ? state.completedIds.slice() : [];
  if (!isValidWindDownId(itemId)) {
    return { sleepDate: todayKey, completedIds: baseIds, updatedAt: nowMs };
  }
  const idx = baseIds.indexOf(itemId);
  if (idx >= 0) {
    baseIds.splice(idx, 1);
  } else {
    baseIds.push(itemId);
  }
  return {
    sleepDate: todayKey,
    completedIds: baseIds,
    updatedAt: nowMs
  };
}

/** 根据入睡时间与醒来时间（HH:mm）计算睡眠分钟数，支持跨午夜。 */
export function computeSleepDurationMinutes(bedtime: string, wakeTime: string): number {
  const b = parseHhMm(bedtime);
  const w = parseHhMm(wakeTime);
  const startMin = b.hour * 60 + b.minute;
  const endMin = w.hour * 60 + w.minute;
  if (endMin > startMin) {
    return endMin - startMin;
  }
  if (endMin < startMin) {
    return (24 * 60 - startMin) + endMin;
  }
  return 0;
}

export function formatDurationText(minutes: number): string {
  const m = Math.max(0, Math.round(minutes));
  const h = Math.floor(m / 60);
  const rem = m % 60;
  if (h <= 0) {
    return `${rem} 分钟`;
  }
  if (rem === 0) {
    return `${h} 小时`;
  }
  return `${h} 小时 ${rem} 分`;
}

export function isValidAutoSleepSession(s: AutoSleepSession): boolean {
  if (!s || typeof s.startedAt !== 'number' || typeof s.endedAt !== 'number') {
    return false;
  }
  const dur = s.endedAt - s.startedAt;
  if (s.kind === 'breathe') {
    return dur >= MIN_BREATHE_SESSION_MS;
  }
  return dur >= MIN_AUTO_SLEEP_MS;
}

export function normalizeDiaryEntry(raw: Partial<SleepDiaryEntry>): SleepDiaryEntry | null {
  if (!raw || typeof raw.id !== 'string' || !raw.id) {
    return null;
  }
  const sleepDate = typeof raw.sleepDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(raw.sleepDate)
    ? raw.sleepDate
    : sleepDayKey(typeof raw.createdAt === 'number' ? raw.createdAt : Date.now());
  const bt = parseHhMm(typeof raw.bedtime === 'string' ? raw.bedtime : '23:30');
  const wt = parseHhMm(typeof raw.wakeTime === 'string' ? raw.wakeTime : '07:30');
  const bedtime = formatHhMm(bt.hour, bt.minute);
  const wakeTime = formatHhMm(wt.hour, wt.minute);
  const computedDur = computeSleepDurationMinutes(bedtime, wakeTime);
  const durationMinutes = typeof raw.durationMinutes === 'number' && raw.durationMinutes > 0
    ? Math.min(1440, Math.round(raw.durationMinutes))
    : computedDur;
  const qRaw = typeof raw.quality === 'number' ? Math.round(raw.quality) : 4;
  const quality = Math.max(1, Math.min(5, qRaw));
  const wakeState: WakeUpState = typeof raw.wakeState === 'string'
    && (WAKE_UP_STATES as string[]).indexOf(raw.wakeState) >= 0
    ? (raw.wakeState as WakeUpState)
    : '平静';
  const tags: string[] = [];
  if (Array.isArray(raw.tags)) {
    for (let i = 0; i < raw.tags.length; i++) {
      const t = raw.tags[i];
      if (typeof t === 'string' && t.trim() && tags.indexOf(t.trim()) < 0) {
        tags.push(t.trim());
      }
    }
  }
  const note = typeof raw.note === 'string' ? raw.note.trim().substring(0, 80) : '';
  const createdAt = typeof raw.createdAt === 'number' ? raw.createdAt : Date.now();
  const updatedAt = typeof raw.updatedAt === 'number' ? raw.updatedAt : createdAt;
  const recipeName = typeof raw.recipeName === 'string' && raw.recipeName.trim()
    ? raw.recipeName.trim()
    : undefined;
  return {
    id: raw.id,
    sleepDate: sleepDate,
    bedtime: bedtime,
    wakeTime: wakeTime,
    durationMinutes: durationMinutes,
    quality: quality,
    wakeState: wakeState,
    tags: tags,
    note: note,
    recipeName: recipeName,
    createdAt: createdAt,
    updatedAt: updatedAt
  };
}

/** 按 id 与 updatedAt 智能合并本地与云端睡眠日记，按夜晚倒序排列。 */
export function mergeDiaryEntries(local: SleepDiaryEntry[], remote: SleepDiaryEntry[]): SleepDiaryEntry[] {
  const byId = new Map<string, SleepDiaryEntry>();
  for (let i = 0; i < local.length; i++) {
    const norm = normalizeDiaryEntry(local[i]);
    if (norm) {
      byId.set(norm.id, norm);
    }
  }
  for (let i = 0; i < remote.length; i++) {
    const norm = normalizeDiaryEntry(remote[i]);
    if (!norm) {
      continue;
    }
    const existing = byId.get(norm.id);
    if (!existing || norm.updatedAt >= existing.updatedAt) {
      byId.set(norm.id, norm);
    }
  }
  const out: SleepDiaryEntry[] = [];
  byId.forEach((v: SleepDiaryEntry) => {
    out.push(v);
  });
  out.sort((a: SleepDiaryEntry, b: SleepDiaryEntry) => {
    if (a.sleepDate !== b.sleepDate) {
      return a.sleepDate > b.sleepDate ? -1 : 1;
    }
    return b.updatedAt - a.updatedAt;
  });
  return out;
}

/** 单晚时长子分（0..45）：7–9 小时（420–540 分钟）为满分黄金区间。 */
function scoreDurationMinutes(durationMinutes: number): number {
  const d = Math.max(0, durationMinutes);
  if (d >= 420 && d <= 540) {
    return 45;
  }
  if (d < 420) {
    if (d <= 180) {
      return Math.max(5, Math.round((d / 180) * 10));
    }
    return Math.round(10 + ((d - 180) / 240) * 35);
  }
  // > 9 小时：温和回落，最低保留 30 分
  return Math.max(30, Math.round(45 - ((d - 540) / 180) * 15));
}

/** 将入睡时刻映射到以正午 12:00 为起点的连续分钟轴，使 23:50 与 00:10 仅相差 20 分钟。 */
function bedtimeNoonOffsetMinutes(bedtime: string): number {
  const p = parseHhMm(bedtime);
  const raw = p.hour * 60 + p.minute;
  return raw < 720 ? raw + 1440 : raw;
}

/**
 * 计算 0–100 睡眠综合指数：
 * - 时长充足度（0..45）：7–9 小时最佳
 * - 主观星级质量（0..35）：1–5 星映射
 * - 入睡规律度（0..20）：近 14 晚入睡时刻平均绝对偏差（<= 15 分钟满分）
 */
export function computeSleepScore(entries: SleepDiaryEntry[]): SleepScoreResult {
  if (!entries || entries.length === 0) {
    return {
      score: 0,
      grade: '待记录',
      durationScore: 0,
      qualityScore: 0,
      regularityScore: 0,
      bedtimeDeviationMinutes: 0,
      summary: '记一晚入睡与醒来时间，即可生成 0–100 睡眠综合指数'
    };
  }

  const sorted = entries.slice().sort((a: SleepDiaryEntry, b: SleepDiaryEntry) => {
    return a.sleepDate > b.sleepDate ? -1 : a.sleepDate < b.sleepDate ? 1 : b.updatedAt - a.updatedAt;
  });
  const recent = sorted.slice(0, 14);
  const n = recent.length;

  let durPtsSum = 0;
  let qualSum = 0;
  const bedtimeOffsets: number[] = [];

  for (let i = 0; i < n; i++) {
    const e = recent[i];
    durPtsSum += scoreDurationMinutes(e.durationMinutes);
    qualSum += Math.max(1, Math.min(5, e.quality));
    bedtimeOffsets.push(bedtimeNoonOffsetMinutes(e.bedtime));
  }

  const durationScore = Math.max(0, Math.min(45, Math.round(durPtsSum / n)));
  const avgQual = qualSum / n;
  const qualityScore = Math.max(7, Math.min(35, Math.round((avgQual / 5) * 35)));

  let regularityScore = 16;
  let deviationMinutes = 0;
  if (n >= 2) {
    let offsetSum = 0;
    for (let i = 0; i < n; i++) {
      offsetSum += bedtimeOffsets[i];
    }
    const meanOffset = offsetSum / n;
    let absDiffSum = 0;
    for (let i = 0; i < n; i++) {
      absDiffSum += Math.abs(bedtimeOffsets[i] - meanOffset);
    }
    const mad = absDiffSum / n;
    deviationMinutes = Math.round(mad);
    if (mad <= 15) {
      regularityScore = 20;
    } else if (mad >= 120) {
      regularityScore = 4;
    } else {
      regularityScore = Math.round(20 - ((mad - 15) / 105) * 16);
    }
  }

  const score = Math.max(1, Math.min(100, durationScore + qualityScore + regularityScore));
  let grade = '待改善';
  if (score >= 85) {
    grade = '优佳';
  } else if (score >= 70) {
    grade = '良好';
  } else if (score >= 60) {
    grade = '平稳';
  }

  let summary = '作息平稳、时长充足，继续保持柔和的睡前节奏';
  if (durationScore < 36) {
    summary = '近期睡眠时长偏短，今晚不妨提前半小时放下屏幕';
  } else if (n >= 2 && regularityScore < 13) {
    summary = '近期入睡时间波动较大，可开启固定就寝轻提醒稳定节律';
  } else if (qualityScore < 24) {
    summary = '醒来恢复感偏弱，睡前可做一轮 4-7-8 呼吸引导放松身心';
  } else if (n === 1) {
    summary = '已记录首晚睡眠，连续打卡 2 晚以上可评估入睡规律度';
  }

  return {
    score: score,
    grade: grade,
    durationScore: durationScore,
    qualityScore: qualityScore,
    regularityScore: regularityScore,
    bedtimeDeviationMinutes: deviationMinutes,
    summary: summary
  };
}

/** 计算单晚日记的睡眠指数（用于列表与 CSV 表格参考）。 */
export function computeSingleEntryScore(entry: SleepDiaryEntry): number {
  const durScore = scoreDurationMinutes(entry.durationMinutes);
  const qualScore = Math.max(7, Math.min(35, Math.round((Math.max(1, Math.min(5, entry.quality)) / 5) * 35)));
  // 单晚无跨夜波动对比，规律基准取 18/20，再按比例折算到百分制
  return Math.max(1, Math.min(100, Math.round(((durScore + qualScore) / 80) * 100)));
}

export function emptyStatsSummary(): SleepStatsSummary {
  return {
    nights: 0,
    streak: 0,
    avgMinutes: 0,
    thisWeek: 0,
    avgQuality: 0,
    topRecipe: '暂无',
    breatheCount: 0,
    breatheMinutes: 0,
    diaryCount: 0,
    sleepScore: 0
  };
}

/**
 * 综合计算陪伴夜晚、连续天数（基于 05:00 睡眠日）、平均时长、平均质量、常听配方、呼吸统计与睡眠指数。
 * 自动滤除 < 3 分钟的误触短播。
 */
export function computeCombinedStats(
  entries: SleepDiaryEntry[],
  records: AutoSleepSession[],
  nowMs: number
): SleepStatsSummary {
  const days = new Set<string>();
  const nightDurationMap = new Map<string, number>();
  const recipeCounts = new Map<string, number>();

  let qualitySum = 0;
  let qualityCount = 0;
  let breatheCount = 0;
  let breatheMs = 0;

  // 1. 先聚合有效的自动播放会话（>= 3 分钟）和呼吸会话（>= 1 分钟）
  for (let i = 0; i < records.length; i++) {
    const r = records[i];
    if (!isValidAutoSleepSession(r)) {
      continue;
    }
    const durMs = Math.min(r.endedAt - r.startedAt, 14 * 3600 * 1000);
    const key = sleepDayKey(r.startedAt);
    days.add(key);

    if (r.kind === 'breathe') {
      breatheCount += 1;
      breatheMs += durMs;
    } else if (r.kind !== 'nap') {
      const prev = nightDurationMap.get(key) || 0;
      nightDurationMap.set(key, Math.min(14 * 60, prev + Math.round(durMs / 60000)));
    } else {
      // 午间小憩计入陪伴日期，若当晚无夜间数据也可保底展示时长
      if (!nightDurationMap.has(key)) {
        nightDurationMap.set(key, Math.round(durMs / 60000));
      }
    }

    if (r.recipeName && r.recipeName.trim()) {
      const name = r.recipeName.trim();
      recipeCounts.set(name, (recipeCounts.get(name) || 0) + 1);
    }
  }

  // 2. 合并手动睡眠日记（手动记录的睡眠时长优先覆盖同夜自动估算时长）
  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    days.add(e.sleepDate);
    if (e.durationMinutes > 0) {
      nightDurationMap.set(e.sleepDate, e.durationMinutes);
    }
    if (e.quality >= 1 && e.quality <= 5) {
      qualitySum += e.quality;
      qualityCount += 1;
    }
    if (e.recipeName && e.recipeName.trim()) {
      const name = e.recipeName.trim();
      recipeCounts.set(name, (recipeCounts.get(name) || 0) + 1);
    }
  }

  if (days.size === 0) {
    return emptyStatsSummary();
  }

  // 本周陪伴夜晚数（以当前睡眠日所在自然周的周一为起点）
  const todaySleepKey = sleepDayKey(nowMs);
  const todaySleepDate = parseYmdLocal(todaySleepKey);
  const monday = new Date(todaySleepDate.getFullYear(), todaySleepDate.getMonth(), todaySleepDate.getDate(), 12, 0, 0);
  monday.setDate(monday.getDate() - ((monday.getDay() + 6) % 7));
  const weekStartKey = formatLocalYmd(monday);

  let thisWeek = 0;
  days.forEach((key: string) => {
    if (key >= weekStartKey && key <= todaySleepKey) {
      thisWeek += 1;
    }
  });

  // 连续夜晚：允许今晚还没睡时从昨晚起算
  let cursorKey = todaySleepKey;
  if (!days.has(cursorKey)) {
    cursorKey = shiftSleepDate(cursorKey, -1);
  }
  let streak = 0;
  while (days.has(cursorKey) && streak < 3660) {
    streak += 1;
    cursorKey = shiftSleepDate(cursorKey, -1);
  }

  let totalMinutes = 0;
  let durationNights = 0;
  nightDurationMap.forEach((mins: number) => {
    if (mins > 0) {
      totalMinutes += mins;
      durationNights += 1;
    }
  });

  let topRecipe = '暂无';
  let topCount = 0;
  recipeCounts.forEach((count: number, name: string) => {
    if (count > topCount) {
      topCount = count;
      topRecipe = name;
    }
  });

  const avgQuality = qualityCount > 0 ? Math.round((qualitySum / qualityCount) * 10) / 10 : 0;
  const scoreRes = computeSleepScore(entries);

  return {
    nights: days.size,
    streak: streak,
    avgMinutes: durationNights > 0 ? Math.round(totalMinutes / durationNights) : 0,
    thisWeek: thisWeek,
    avgQuality: avgQuality,
    topRecipe: topRecipe,
    breatheCount: breatheCount,
    breatheMinutes: Math.round(breatheMs / 60000),
    diaryCount: entries.length,
    sleepScore: scoreRes.score
  };
}

/** 生成最近 N 晚（7 或 30）的柱状图序列（从早到晚排列）。 */
export function buildTrendSeries(
  entries: SleepDiaryEntry[],
  records: AutoSleepSession[],
  daysCount: number,
  nowMs: number
): DailyTrendPoint[] {
  const count = Math.max(1, Math.min(90, daysCount));
  const endKey = sleepDayKey(nowMs);

  const diaryByDate = new Map<string, SleepDiaryEntry>();
  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    if (!diaryByDate.has(e.sleepDate)) {
      diaryByDate.set(e.sleepDate, e);
    }
  }

  const autoMinutesByDate = new Map<string, number>();
  for (let i = 0; i < records.length; i++) {
    const r = records[i];
    if (!isValidAutoSleepSession(r) || r.kind === 'breathe') {
      continue;
    }
    const key = sleepDayKey(r.startedAt);
    const durMin = Math.round(Math.min(r.endedAt - r.startedAt, 14 * 3600 * 1000) / 60000);
    autoMinutesByDate.set(key, Math.min(14 * 60, (autoMinutesByDate.get(key) || 0) + durMin));
  }

  const series: DailyTrendPoint[] = [];
  for (let offset = count - 1; offset >= 0; offset--) {
    const key = shiftSleepDate(endKey, -offset);
    const d = parseYmdLocal(key);
    const shortLabel = `${d.getMonth() + 1}/${d.getDate()}`;
    const diary = diaryByDate.get(key);
    const autoMin = autoMinutesByDate.get(key) || 0;
    const durationMinutes = diary ? diary.durationMinutes : autoMin;
    series.push({
      dateKey: key,
      shortLabel: shortLabel,
      durationMinutes: durationMinutes,
      quality: diary ? diary.quality : 0,
      hasDiary: diary !== undefined,
      hasAuto: autoMin > 0
    });
  }
  return series;
}

function starsText(quality: number): string {
  const q = Math.max(0, Math.min(5, Math.round(quality)));
  let s = '';
  for (let i = 0; i < 5; i++) {
    s += i < q ? '★' : '☆';
  }
  return s;
}

/** 导出睡眠日记与陪伴统计为结构化 Markdown 文本。 */
export function formatSleepDiaryMarkdown(
  entries: SleepDiaryEntry[],
  records: AutoSleepSession[],
  stats: SleepStatsSummary,
  exportedAtMs: number
): string {
  const expDate = new Date(exportedAtMs);
  const expStr = `${formatLocalYmd(expDate)} ${formatHhMm(expDate.getHours(), expDate.getMinutes())}`;
  const scoreRes = computeSleepScore(entries);
  const lines: string[] = [
    '# 治愈睡眠 · 睡眠记录导出',
    '',
    `> 导出时间：${expStr}`,
    '',
    '## 概览统计',
    '',
    `- **睡眠综合指数**：${scoreRes.score > 0 ? `${scoreRes.score} / 100（${scoreRes.grade}）` : '待记录'}`,
    `- **累计陪伴夜晚**：${stats.nights} 晚`,
    `- **当前连续陪伴**：${stats.streak} 晚`,
    `- **平均睡眠时长**：${formatDurationText(stats.avgMinutes)}`,
    `- **平均睡眠质量**：${stats.avgQuality > 0 ? `${stats.avgQuality.toFixed(1)} / 5.0` : '暂无评分'}`,
    `- **最常听配方**：${stats.topRecipe}`,
    `- **呼吸练习完成**：${stats.breatheCount} 次（共 ${stats.breatheMinutes} 分钟）`,
    ''
  ];

  lines.push('## 睡眠日记');
  lines.push('');
  if (entries.length === 0) {
    lines.push('_暂无手动睡眠打卡记录。_');
    lines.push('');
  } else {
    const sorted = entries.slice().sort((a: SleepDiaryEntry, b: SleepDiaryEntry) => {
      return a.sleepDate > b.sleepDate ? -1 : a.sleepDate < b.sleepDate ? 1 : b.updatedAt - a.updatedAt;
    });
    for (let i = 0; i < sorted.length; i++) {
      const e = sorted[i];
      lines.push(`### ${e.sleepDate} · ${starsText(e.quality)}（${e.wakeState}）`);
      lines.push(`- **作息时段**：${e.bedtime} → ${e.wakeTime}（${formatDurationText(e.durationMinutes)}）`);
      lines.push(`- **单晚指数**：${computeSingleEntryScore(e)} / 100`);
      if (e.recipeName) {
        lines.push(`- **伴睡配方**：${e.recipeName}`);
      }
      if (e.tags.length > 0) {
        lines.push(`- **影响因素**：${e.tags.join('、')}`);
      }
      if (e.note) {
        lines.push(`- **备注**：${e.note}`);
      }
      lines.push('');
    }
  }

  const validAuto = records.filter((r: AutoSleepSession) => isValidAutoSleepSession(r));
  if (validAuto.length > 0) {
    lines.push('## 自动陪伴会话（最近 30 条）');
    lines.push('');
    const recent = validAuto.slice(-30).reverse();
    for (let i = 0; i < recent.length; i++) {
      const r = recent[i];
      const start = new Date(r.startedAt);
      const mins = Math.max(1, Math.round((r.endedAt - r.startedAt) / 60000));
      const kindLabel = r.kind === 'nap' ? '午间小憩' : r.kind === 'breathe' ? '呼吸练习' : '夜间助眠';
      const recipePart = r.recipeName ? ` · ${r.recipeName}` : '';
      lines.push(
        `- ${sleepDayKey(r.startedAt)} ${formatHhMm(start.getHours(), start.getMinutes())} · ${kindLabel} ${mins} 分钟${recipePart}`
      );
    }
    lines.push('');
  }

  return lines.join('\n');
}

function escapeCsvCell(raw: string): string {
  let val = raw || '';
  // 防范电子表格公式注入（= + - @ 开头时前置撇号）
  if (val.length > 0) {
    const first = val.charAt(0);
    if (first === '=' || first === '+' || first === '-' || first === '@') {
      val = `'${val}`;
    }
  }
  if (val.indexOf('"') >= 0 || val.indexOf(',') >= 0 || val.indexOf('\n') >= 0 || val.indexOf('\r') >= 0) {
    return `"${val.replace(/"/g, '""')}"`;
  }
  return val;
}

/**
 * 导出睡眠日记与自动陪伴会话为带 UTF-8 BOM（\uFEFF）的标准 CSV 表格，
 * 确保 Excel / WPS 直接打开中文列名与内容零乱码。
 */
export function formatSleepDiaryCsv(
  entries: SleepDiaryEntry[],
  records: AutoSleepSession[]
): string {
  const header: string[] = [
    '记录类型',
    '归属夜晚',
    '入睡或开始时间',
    '醒来或结束时间',
    '时长(分钟)',
    '睡眠质量(1-5)',
    '单晚指数(0-100)',
    '醒来状态',
    '伴睡配方',
    '睡前因素',
    '备注'
  ];
  const rows: string[] = [header.join(',')];

  const sortedDiary = entries.slice().sort((a: SleepDiaryEntry, b: SleepDiaryEntry) => {
    return a.sleepDate > b.sleepDate ? -1 : a.sleepDate < b.sleepDate ? 1 : b.updatedAt - a.updatedAt;
  });

  for (let i = 0; i < sortedDiary.length; i++) {
    const e = sortedDiary[i];
    const cols: string[] = [
      '睡眠日记',
      e.sleepDate,
      e.bedtime,
      e.wakeTime,
      `${e.durationMinutes}`,
      `${e.quality}`,
      `${computeSingleEntryScore(e)}`,
      e.wakeState,
      e.recipeName || '',
      e.tags.join('、'),
      e.note
    ];
    rows.push(cols.map(escapeCsvCell).join(','));
  }

  const validAuto = records
    .filter((r: AutoSleepSession) => isValidAutoSleepSession(r))
    .slice()
    .sort((a: AutoSleepSession, b: AutoSleepSession) => b.startedAt - a.startedAt);

  for (let i = 0; i < validAuto.length; i++) {
    const r = validAuto[i];
    const start = new Date(r.startedAt);
    const end = new Date(r.endedAt);
    const mins = Math.max(1, Math.round((r.endedAt - r.startedAt) / 60000));
    const kindLabel = r.kind === 'nap' ? '午间小憩' : r.kind === 'breathe' ? '呼吸练习' : '自动陪伴';
    const cols: string[] = [
      kindLabel,
      sleepDayKey(r.startedAt),
      formatHhMm(start.getHours(), start.getMinutes()),
      formatHhMm(end.getHours(), end.getMinutes()),
      `${mins}`,
      '',
      '',
      '',
      r.recipeName || '',
      '',
      ''
    ];
    rows.push(cols.map(escapeCsvCell).join(','));
  }

  return UTF8_BOM + rows.join('\r\n') + '\r\n';
}
