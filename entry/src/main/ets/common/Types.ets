import { AutoSleepSession, SleepDiaryEntry, SleepStatsSummary } from '../model/SleepDiaryLogic';

/** 声音分类：自然 / 夜晚 / 室内 / 纯噪音 / 本机导入。 */
export type SoundCategory = 'nature' | 'night' | 'indoor' | 'noise' | 'custom';

/** 声音库里的一个声音。 */
export interface SoundDef {
  id: string;
  name: string;
  emoji: string;
  category: SoundCategory;
  /** 免费版可用；false = Pro */
  free: boolean;
  /** rawfile 下的相对路径或沙箱内绝对路径 */
  file: string;
  /** 预增益 0..1：素材之间响度口味的微调 */
  preGain: number;
  /** 一句话描述 */
  hint: string;
}

/** 用户本机导入的循环 WAV 元数据（保存在应用沙箱 custom_sounds 下）。 */
export interface CustomSoundMeta {
  id: string;
  name: string;
  filePath: string;
  durationSec: number;
  createdAt: number;
}

/** 混音里的一轨。 */
export interface MixTrack {
  soundId: string;
  /** 0..1 */
  volume: number;
}

/** 一套助眠配方：几轨声音 + 可选默认定时。 */
export interface SleepRecipe {
  id: string;
  name: string;
  emoji: string;
  tracks: MixTrack[];
  isBuiltIn: boolean;
  createdAt: number;
  defaultTimerMinutes?: number;
}

export interface SleepSettings {
  /** 结束时平滑渐弱的秒数：30 / 60 / 120 */
  fadeSeconds: number;
  pauseOnHeadsetDisconnect: boolean;
  /** 呼吸引导：闭眼轻震动 */
  breatheHaptics: boolean;
  /** 呼吸引导：柔和提示音 */
  breatheTone: boolean;
  /** 减弱循环光效（系统「减弱动态效果」应用内读不到，这里给用户自己关） */
  reduceMotion: boolean;
  /** 智能声景递减：定时后半程将瞬态细节音轨柔和衰减 50% */
  smartStageFade: boolean;
  /** 午间小憩结束时播放渐升轻柔唤醒提示音 */
  napWakeUp: boolean;
}

/** 一次陪伴会话记录（自动睡眠陪伴 / 小憩 / 呼吸练习）。 */
export type SleepRecord = AutoSleepSession;

export interface BedtimeReminder {
  enabled: boolean;
  hour: number;
  minute: number;
}

export type SleepStats = SleepStatsSummary;

/** 法务页参数：privacy / agreement。 */
export interface LegalDocParams {
  docType: string;
}

/** 备份文件内容（兼容 v1 与 v2）。 */
export interface BackupPayload {
  app: string;
  version: number;
  exportedAt: number;
  recipes: SleepRecipe[];
  settings: SleepSettings;
  mix: MixTrack[];
  timerMinutes: number;
  diaryEntries?: SleepDiaryEntry[];
  records?: SleepRecord[];
}

/** 从备份恢复前的预览结果。 */
export interface BackupPreview {
  payload: BackupPayload;
  recipeCount: number;
  diaryCount: number;
  hasSettings: boolean;
}

/** 2×4 桌面卡片里的一个快捷配方槽位。 */
export interface CardRecipeSlot {
  id: string;
  name: string;
  emoji: string;
}

/** 桌面卡片读取的快照（主进程写入 Preferences）。 */
export interface CardSnapshot {
  hasRecipe: boolean;
  name: string;
  emoji: string;
  timerText: string;
  streak: number;
  bedtimeText: string;
  slots: CardRecipeSlot[];
}
