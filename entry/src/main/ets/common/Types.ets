/** 声音分类：自然 / 夜晚 / 室内 / 纯噪音。 */
export type SoundCategory = 'nature' | 'night' | 'indoor' | 'noise';

/** 声音库里的一个声音。 */
export interface SoundDef {
  id: string;
  name: string;
  emoji: string;
  category: SoundCategory;
  /** 免费版可用；false = Pro */
  free: boolean;
  /** rawfile 下的相对路径 */
  file: string;
  /** 预增益 0..1：素材之间响度口味的微调 */
  preGain: number;
  /** 一句话描述 */
  hint: string;
}

/** 混音里的一轨。 */
export interface MixTrack {
  soundId: string;
  /** 0..1 */
  volume: number;
}

/** 一套助眠配方：几轨声音 + 默认定时。 */
export interface SleepRecipe {
  id: string;
  name: string;
  emoji: string;
  tracks: MixTrack[];
  isBuiltIn: boolean;
  createdAt: number;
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
}

/** 一次入睡陪伴：从点下播放到定时结束 / 手动暂停。 */
export interface SleepRecord {
  startedAt: number;
  endedAt: number;
}

export interface BedtimeReminder {
  enabled: boolean;
  hour: number;
  minute: number;
}

export interface SleepStats {
  /** 累计陪伴的夜晚数（按日期去重） */
  nights: number;
  /** 连续陪伴的夜晚数 */
  streak: number;
  /** 平均每次陪伴的分钟数 */
  avgMinutes: number;
  /** 本周陪伴的夜晚数 */
  thisWeek: number;
}

/** 法务页参数：privacy / agreement。 */
export interface LegalDocParams {
  docType: string;
}

/** 备份文件内容。 */
export interface BackupPayload {
  app: string;
  version: number;
  exportedAt: number;
  recipes: SleepRecipe[];
  settings: SleepSettings;
  mix: MixTrack[];
  timerMinutes: number;
}

/** 从备份恢复前的预览结果。 */
export interface BackupPreview {
  payload: BackupPayload;
  recipeCount: number;
  hasSettings: boolean;
}

/** 桌面卡片读取的快照（主进程写入 Preferences）。 */
export interface CardSnapshot {
  hasRecipe: boolean;
  name: string;
  emoji: string;
  timerText: string;
}
