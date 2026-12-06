import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapActionResult, IapProduct, IapService, ProLicense } from 'core-iap';
import { MixEngine, MixEngineOptions, MixTrackSpec, NowPlayingInfo } from 'core-audio';
import { Ids, PrefsStore } from 'core-storage';
import { ToastQueue } from 'core-shell';
import { AppConstants } from '../common/Constants';
import {
  BackupPayload,
  BackupPreview,
  BedtimeReminder,
  CardRecipeSlot,
  CardSnapshot,
  CustomSoundMeta,
  MixTrack,
  SleepRecipe,
  SleepRecord,
  SleepSettings,
  SleepStats,
  SoundDef
} from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { decodeRecipeCode, encodeRecipeCode } from '../model/RecipeCodec';
import {
  CustomBreathCadence,
  DEFAULT_CUSTOM_BREATH,
  MIN_BREATHE_SESSION_MS,
  SleepDiaryEntry,
  WindDownState,
  computeCombinedStats,
  emptyStatsSummary,
  formatSleepDiaryCsv,
  formatSleepDiaryMarkdown,
  isValidAutoSleepSession,
  mergeDiaryEntries,
  normalizeBreathSessionMinutes,
  normalizeCustomBreathCadence,
  normalizeDiaryEntry,
  resolveWindDownState,
  toggleWindDownItem
} from '../model/SleepDiaryLogic';
import { BackupService } from './BackupService';
import { CardService } from './CardService';
import { CustomSoundService } from './CustomSoundService';
import { LaunchIntent, PendingLaunchIntent } from './LaunchIntent';
import { ReminderService } from './ReminderService';

const TAG = 'CozyStore';

/** 界面用：混音里的一轨 + 它的声音定义。 */
export interface TrackView {
  track: MixTrack;
  def: SoundDef;
}

/** 试听结束时要还原的现场。 */
interface PreviewRestore {
  mix: MixTrack[];
  recipeId: string;
  wasPlaying: boolean;
}

const KEY_PRIVACY = 'privacy.accepted';
const KEY_MIX = 'mix.tracks';
const KEY_RECIPE_ID = 'mix.recipeId';
const KEY_TIMER = 'timer.minutes';
const KEY_NAP_TIMER = 'nap.minutes';
const KEY_SETTINGS = 'settings';
const KEY_SETTINGS_UPDATED_AT = 'settings.updatedAt';
const KEY_RECIPES = 'recipes.mine';
const KEY_RECORDS = 'sleep.records';
const KEY_DIARY = 'sleep.diary';
const KEY_WIND_DOWN = 'sleep.windDown';
const KEY_CUSTOM_SOUNDS = 'sounds.custom';
const KEY_REMINDER = 'bedtime.reminder';
const KEY_REMINDER_ID = 'bedtime.reminderId';
const KEY_BREATHE_MODE = 'breathe.modeIndex';
const KEY_BREATHE_MINUTES = 'breathe.sessionMinutes';
const KEY_BREATHE_CUSTOM = 'breathe.customCadence';

const DEFAULT_RECIPE_ID = 'storm_night';

function clamp01(value: number, fallback: number): number {
  return typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : fallback;
}

function defaultSettings(): SleepSettings {
  const settings: SleepSettings = {
    fadeSeconds: 60,
    pauseOnHeadsetDisconnect: true,
    breatheHaptics: true,
    breatheTone: true,
    reduceMotion: false,
    smartStageFade: false,
    napWakeUp: true
  };
  return settings;
}

function defaultReminder(): BedtimeReminder {
  const reminder: BedtimeReminder = { enabled: false, hour: 23, minute: 0 };
  return reminder;
}

function copyTracks(tracks: MixTrack[]): MixTrack[] {
  const out: MixTrack[] = [];
  for (const t of tracks) {
    out.push({ soundId: t.soundId, volume: t.volume });
  }
  return out;
}

function copyRecipes(recipes: SleepRecipe[]): SleepRecipe[] {
  const out: SleepRecipe[] = [];
  for (const r of recipes) {
    out.push({
      id: r.id,
      name: r.name,
      emoji: r.emoji,
      tracks: copyTracks(r.tracks),
      isBuiltIn: false,
      createdAt: r.createdAt,
      defaultTimerMinutes: r.defaultTimerMinutes
    });
  }
  return out;
}

function hhmm(hour: number, minute: number): string {
  return `${hour.toString().padStart(2, '0')}:${minute.toString().padStart(2, '0')}`;
}

export function copyTextToPasteboard(text: string): boolean {
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setDataSync(data);
    return true;
  } catch (_e) {
    return false;
  }
}

/**
 * 应用状态中心（单例）：当前混音、定时、小憩、偏好、我的配方、本机导入音频、Pro 状态、睡眠日记与陪伴统计。
 */
@ObservedV2
export class SleepStore {
  private static instance: SleepStore | null = null;

  static getInstance(): SleepStore {
    if (!SleepStore.instance) {
      SleepStore.instance = new SleepStore();
    }
    return SleepStore.instance;
  }

  /** AGC 里配置的非消耗型商品；priceText 只是没同步到价格时的占位文案。 */
  static readonly PRODUCT: IapProduct = {
    productId: AppConstants.IAP_PRO_LIFETIME,
    title: '治愈睡眠 Pro',
    priceText: AppConstants.PRO_PRICE_TEXT,
    description: '一次买断 · 40+ 助眠音 · 6 轨混音 · 自定义呼吸与床头钟'
  };

  private prefs: PrefsStore = new PrefsStore(AppConstants.PREFS_NAME);
  private engine: MixEngine = MixEngine.getInstance();
  private context: common.UIAbilityContext | null = null;
  private records: SleepRecord[] = [];
  private reminderId: number = 0;
  private sessionStartedAt: number = 0;
  private sessionKind: 'sleep' | 'nap' = 'sleep';
  private sessionRecipeId: string = '';
  private sessionRecipeName: string = '';
  private settingsUpdatedAt: number = 0;
  private previewTimer: number = -1;
  private previewRestore: PreviewRestore | null = null;

  @Trace ready: boolean = false;
  @Trace privacyAccepted: boolean = false;
  @Trace isPro: boolean = false;
  @Trace mix: MixTrack[] = [];
  /** 当前对应的配方 id；'' = 用户自己调过的混音 */
  @Trace currentRecipeId: string = DEFAULT_RECIPE_ID;
  /** 夜间助眠定时（分钟）；0 = 整夜循环 */
  @Trace timerMinutes: number = AppConstants.DEFAULT_TIMER_MINUTES;
  /** 首页模式：night = 夜间助眠，nap = 午间小憩 */
  @Trace homeMode: 'night' | 'nap' = 'night';
  /** 午间小憩时长（分钟）：15 / 20 / 30 / 45 / 60 */
  @Trace napMinutes: number = AppConstants.DEFAULT_NAP_MINUTES;
  @Trace tab: number = 0;
  @Trace showMixSheet: boolean = false;
  @Trace showProSheet: boolean = false;
  @Trace proReason: string = '';
  @Trace previewing: boolean = false;
  @Trace previewSoundId: string = '';
  @Trace settings: SleepSettings = defaultSettings();
  @Trace recipes: SleepRecipe[] = [];
  @Trace customSounds: CustomSoundMeta[] = [];
  @Trace diaryEntries: SleepDiaryEntry[] = [];
  @Trace autoRecords: SleepRecord[] = [];
  @Trace reminder: BedtimeReminder = defaultReminder();
  @Trace stats: SleepStats = emptyStatsSummary();
  /** 窗口断点：sm 手机 / md 折叠屏与竖屏平板 / lg 平板横屏与 2in1 */
  @Trace breakpoint: string = 'sm';
  /** 声音库当前分类（all / nature / night / indoor / noise / custom / mine） */
  @Trace libraryCategory: string = 'all';
  /** 呼吸页当前模式下标（0..5，5 = 自定义节拍） */
  @Trace breatheModeIndex: number = 0;
  /** 呼吸页练习时长（分钟：1 / 3 / 5 / 10 / 15 / 20） */
  @Trace breatheSessionMinutes: number = 5;
  /** 自定义呼吸四段秒数（吸气 / 屏息 / 呼气 / 呼后屏息） */
  @Trace customBreath: CustomBreathCadence = normalizeCustomBreathCadence(DEFAULT_CUSTOM_BREATH);
  /** 桌面快捷方式触发自动开始 4-7-8 呼吸的递增序号 */
  @Trace breatheAutoStartSeq: number = 0;
  /** 今夜睡前放松清单状态（按 05:00 睡眠日自动翻篇） */
  @Trace windDown: WindDownState = resolveWindDownState('', Date.now());

  // ------------------------------------------------------------ 初始化

  init(context: common.UIAbilityContext): void {
    this.context = context;
    this.prefs.openSync(context);
    this.engine.attach(context);
    this.privacyAccepted = true;
    this.prefs.put(KEY_PRIVACY, true);
    this.isPro = ProLicense.isPro(this.prefs);
    this.timerMinutes = this.normalizeTimer(this.prefs.getNumber(KEY_TIMER, AppConstants.DEFAULT_TIMER_MINUTES));
    this.napMinutes = this.normalizeNapTimer(this.prefs.getNumber(KEY_NAP_TIMER, AppConstants.DEFAULT_NAP_MINUTES));
    this.settings = SleepStore.parseSettings(this.prefs.getString(KEY_SETTINGS, ''));
    this.settingsUpdatedAt = this.prefs.getNumber(KEY_SETTINGS_UPDATED_AT, 0);
    this.customSounds = SleepStore.parseCustomSounds(this.prefs.getString(KEY_CUSTOM_SOUNDS, ''));
    this.syncCustomCatalog();
    this.recipes = SleepStore.parseRecipes(this.prefs.getString(KEY_RECIPES, ''));
    this.records = SleepStore.parseRecords(this.prefs.getString(KEY_RECORDS, ''));
    this.diaryEntries = SleepStore.parseDiary(this.prefs.getString(KEY_DIARY, ''));
    this.windDown = resolveWindDownState(this.prefs.getString(KEY_WIND_DOWN, ''), Date.now());
    this.breatheSessionMinutes = normalizeBreathSessionMinutes(this.prefs.getNumber(KEY_BREATHE_MINUTES, 5));
    this.customBreath = SleepStore.parseCustomBreath(this.prefs.getString(KEY_BREATHE_CUSTOM, ''));
    const savedMode = Math.round(this.prefs.getNumber(KEY_BREATHE_MODE, 0));
    this.breatheModeIndex = (savedMode >= 0 && savedMode <= 5 && (this.isPro || savedMode <= 1)) ? savedMode : 0;
    this.reminder = SleepStore.parseReminder(this.prefs.getString(KEY_REMINDER, ''));
    this.reminderId = this.prefs.getNumber(KEY_REMINDER_ID, 0);
    const savedMix = SleepStore.parseTracks(this.prefs.getString(KEY_MIX, ''));
    if (savedMix.length > 0) {
      this.mix = savedMix;
      this.currentRecipeId = this.prefs.getString(KEY_RECIPE_ID, '');
    } else {
      const fallback = SoundCatalog.recipe(DEFAULT_RECIPE_ID);
      this.mix = fallback ? copyTracks(fallback.tracks) : [];
      this.currentRecipeId = DEFAULT_RECIPE_ID;
    }
    this.engine.options = this.engineOptions();
    this.engine.events = {
      onTimerFinished: () => {
        const finishedKind = this.sessionKind;
        this.closeSession();
        if (finishedKind === 'nap' && this.settings.napWakeUp) {
          this.triggerNapWakeUp();
        }
      },
      onInterrupted: () => {
        this.closeSession();
        ToastQueue.show('被其它应用打断，播放已暂停');
      },
      onHeadsetDisconnected: () => {
        ToastQueue.show('耳机已断开，播放已暂停');
      },
      onError: (message: string) => {
        ToastQueue.show(message);
      }
    };
    this.rebuildStatsAndAutoList(Date.now());
    this.ready = true;
    this.syncEngine().then(() => this.refreshCard()).catch(() => {
    });
    hilog.info(0x0001, TAG, 'store ready: tracks=%{public}d pro=%{public}s timer=%{public}d',
      this.mix.length, `${this.isPro}`, this.timerMinutes);
  }

  getPrefString(key: string, fallback: string): string {
    return this.prefs.getString(key, fallback);
  }

  async putPrefString(key: string, value: string): Promise<void> {
    this.prefs.put(key, value);
    await this.prefs.flush().catch(() => {
    });
  }

  setBreakpoint(widthVp: number): void {
    this.breakpoint = widthVp >= 840 ? 'lg' : widthVp >= 600 ? 'md' : 'sm';
  }

  /** 回到前台时刷新连续天数与今夜放松清单（跨 05:00 睡眠日后重算）。 */
  refreshStats(): void {
    const now = Date.now();
    this.windDown = resolveWindDownState(this.prefs.getString(KEY_WIND_DOWN, ''), now);
    this.rebuildStatsAndAutoList(now);
    this.refreshCard();
  }

  private rebuildStatsAndAutoList(nowMs: number): void {
    this.stats = computeCombinedStats(this.diaryEntries, this.records, nowMs);
    const valid: SleepRecord[] = [];
    for (let i = this.records.length - 1; i >= 0; i--) {
      if (isValidAutoSleepSession(this.records[i])) {
        valid.push(this.records[i]);
      }
    }
    this.autoRecords = valid;
  }

  private syncCustomCatalog(): void {
    const defs: SoundDef[] = [];
    for (const meta of this.customSounds) {
      defs.push(CustomSoundService.toSoundDef(meta));
    }
    SoundCatalog.setCustomSounds(defs);
  }

  // ------------------------------------------------------------ 界面读取

  @Computed
  get maxTracks(): number {
    return this.isPro ? AppConstants.PRO_MAX_TRACKS : AppConstants.FREE_MAX_TRACKS;
  }

  @Computed
  get currentRecipe(): SleepRecipe | null {
    if (!this.currentRecipeId) {
      return null;
    }
    return SoundCatalog.recipe(this.currentRecipeId);
  }

  @Computed
  get currentCustomRecipe(): SleepRecipe | null {
    if (!this.currentRecipeId) {
      return null;
    }
    return this.findRecipe(this.currentRecipeId);
  }

  @Computed
  get recipeLabel(): string {
    const recipe = this.currentRecipe;
    if (recipe) {
      return recipe.name;
    }
    const mine = this.findRecipe(this.currentRecipeId);
    if (mine) {
      return mine.name;
    }
    if (this.mix.length === 0) {
      return '还没有选声音';
    }
    return '我的混音';
  }

  @Computed
  get recipeEmoji(): string {
    const recipe = this.currentRecipe;
    if (recipe) {
      return recipe.emoji;
    }
    const mine = this.findRecipe(this.currentRecipeId);
    if (mine) {
      return mine.emoji;
    }
    return this.trackViews.length > 0 ? this.trackViews[0].def.emoji : '🌙';
  }

  @Computed
  get trackViews(): TrackView[] {
    // 访问 customSounds 以确保导入/删除后响应式刷新
    const _customLen = this.customSounds.length;
    const views: TrackView[] = [];
    for (const track of this.mix) {
      const def = SoundCatalog.find(track.soundId);
      if (def && _customLen >= 0) {
        const view: TrackView = { track: track, def: def };
        views.push(view);
      }
    }
    return views;
  }

  @Computed
  get mixEmoji(): string {
    const parts: string[] = [];
    for (const view of this.trackViews) {
      parts.push(view.def.emoji);
    }
    return parts.join(' ');
  }

  @Computed
  get mixSummary(): string {
    if (this.trackViews.length === 0) {
      return '去声音库挑几个声音';
    }
    const names: string[] = [];
    for (const view of this.trackViews) {
      names.push(view.def.name);
    }
    return names.join(' + ');
  }

  activeDurationMinutes(): number {
    return this.homeMode === 'nap' ? this.napMinutes : this.timerMinutes;
  }

  /** 首页圆盘上显示的剩余毫秒：没在倒计时时就是当前模式所选时长本身。 */
  displayRemainingMs(): number {
    if (this.engine.isTimerActive) {
      return this.engine.remainingMs();
    }
    return this.activeDurationMinutes() * 60000;
  }

  timerText(minutes: number): string {
    return minutes > 0 ? `${minutes} 分钟` : '整夜';
  }

  volumeOf(soundId: string): number {
    for (const track of this.mix) {
      if (track.soundId === soundId) {
        return track.volume;
      }
    }
    return 0;
  }

  isSoundSelected(soundId: string): boolean {
    for (const track of this.mix) {
      if (track.soundId === soundId) {
        return true;
      }
    }
    return false;
  }

  greeting(): string {
    if (this.homeMode === 'nap') {
      return '午间小憩';
    }
    const hour = new Date().getHours();
    if (hour >= 18 || hour < 5) {
      return '晚安';
    }
    if (hour < 11) {
      return '早安';
    }
    if (hour < 14) {
      return '午安';
    }
    return '下午好';
  }

  // ------------------------------------------------------------ 夜间 / 小憩模式与播放控制

  setHomeMode(mode: 'night' | 'nap'): void {
    if (this.homeMode === mode) {
      return;
    }
    this.engine.cancelWakeSequence();
    this.homeMode = mode;
    const mins = this.activeDurationMinutes();
    if (this.engine.isPlaying) {
      this.sessionKind = mode === 'nap' ? 'nap' : 'sleep';
      const fadeSec = mode === 'nap' ? Math.min(30, this.settings.fadeSeconds) : this.settings.fadeSeconds;
      this.engine.startTimer(mins * 60000, fadeSec * 1000);
      this.engine.setNowPlaying(this.nowPlayingInfo());
    } else {
      this.engine.cancelTimer();
    }
  }

  setNapMinutes(minutes: number): void {
    this.napMinutes = this.normalizeNapTimer(minutes);
    this.prefs.put(KEY_NAP_TIMER, this.napMinutes);
    this.prefs.flush().catch(() => {
    });
    if (this.homeMode === 'nap') {
      if (this.engine.isPlaying) {
        const fadeSec = Math.min(30, this.settings.fadeSeconds);
        this.engine.startTimer(this.napMinutes * 60000, fadeSec * 1000);
        this.engine.setNowPlaying(this.nowPlayingInfo());
      } else {
        this.engine.cancelTimer();
      }
    }
  }

  private triggerNapWakeUp(): void {
    this.engine.playWakeSequence(
      [SoundCatalog.CUE_IN, SoundCatalog.CUE_HOLD, SoundCatalog.CUE_IN, SoundCatalog.CUE_DONE],
      [0.22, 0.38, 0.58, 0.78],
      1300
    );
    if (this.settings.breatheHaptics) {
      vibrator.startVibration({ type: 'time', duration: 180 }, { id: 0, usage: 'alarm' })
        .catch(() => {
        });
    }
    ToastQueue.show('小憩结束，轻柔唤醒');
  }

  async togglePlay(): Promise<void> {
    this.engine.cancelWakeSequence();
    if (this.previewing) {
      this.endPreview();
      return;
    }
    if (this.engine.isPlaying || this.engine.isPreparing) {
      await this.pause();
    } else {
      await this.play();
    }
  }

  async play(): Promise<void> {
    this.engine.cancelWakeSequence();
    if (this.mix.length === 0) {
      const fallback = SoundCatalog.recipe(DEFAULT_RECIPE_ID);
      if (fallback) {
        this.applyRecipe(fallback, false);
      }
      if (this.mix.length === 0) {
        ToastQueue.show('先去声音库挑一个声音吧');
        return;
      }
    }
    if (this.previewing) {
      this.endPreview();
    }
    const mins = this.activeDurationMinutes();
    const durationMs = mins * 60000;
    const fadeSec = this.homeMode === 'nap' ? Math.min(30, this.settings.fadeSeconds) : this.settings.fadeSeconds;
    if (!this.engine.isTimerActive || this.engine.isTimerFinished) {
      this.engine.startTimer(durationMs, fadeSec * 1000);
    }
    this.engine.setNowPlaying(this.nowPlayingInfo());
    if (this.sessionStartedAt === 0) {
      this.sessionStartedAt = Date.now();
      this.sessionKind = this.homeMode === 'nap' ? 'nap' : 'sleep';
      this.sessionRecipeId = this.currentRecipeId;
      this.sessionRecipeName = this.recipeLabel;
    }
    await this.engine.play();
  }

  async pause(): Promise<void> {
    this.engine.cancelWakeSequence();
    this.closeSession();
    await this.engine.pause();
  }

  /** 桌面卡片 / 快捷入口「一键入睡」：切回夜间助眠并用当前配方开始。 */
  async quickSleep(): Promise<void> {
    this.tab = 0;
    this.setHomeMode('night');
    await this.play();
  }

  /** 桌面快捷入口「午间小憩 20 分钟」：切换午间小憩、设定时长并立即起播。 */
  async quickNap(minutes: number = 20): Promise<void> {
    this.tab = 0;
    this.setHomeMode('nap');
    this.setNapMinutes(minutes);
    await this.play();
  }

  /** 桌面快捷入口「4-7-8 助眠呼吸」：切换到呼吸页并自动开始 4-7-8 节律。 */
  quickBreathe478(): void {
    this.setBreatheModeIndex(0);
    this.tab = 2;
    this.breatheAutoStartSeq += 1;
  }

  /** 统一响应桌面卡片、桌面快捷方式（shortcuts）与就寝提醒意图。 */
  applyLaunchIntent(intent: PendingLaunchIntent): void {
    if (intent.recipeId.length > 0 || intent.code === LaunchIntent.SLEEP_RECIPE) {
      this.playRecipeById(intent.recipeId);
    } else if (intent.code === LaunchIntent.SLEEP_NOW) {
      this.quickSleep().catch(() => {
      });
    } else if (intent.code === LaunchIntent.NAP_20) {
      this.quickNap(20).catch(() => {
      });
    } else if (intent.code === LaunchIntent.BREATHE) {
      this.quickBreathe478();
    } else if (intent.code === LaunchIntent.BEDTIME) {
      this.tab = 0;
      this.setHomeMode('night');
    }
  }

  /** 桌面 2×4 卡片点击指定配方起播。 */
  playRecipeById(recipeId: string): void {
    this.tab = 0;
    this.homeMode = 'night';
    const custom = this.findRecipe(recipeId);
    if (custom) {
      this.applyRecipe(custom, true);
      return;
    }
    const builtin = SoundCatalog.recipe(recipeId);
    if (builtin) {
      this.applyRecipe(builtin, true);
      return;
    }
    this.quickSleep().catch(() => {
    });
  }

  /** 选夜间定时。播放中切换立即生效。 */
  setTimer(minutes: number): void {
    this.timerMinutes = this.normalizeTimer(minutes);
    this.prefs.put(KEY_TIMER, this.timerMinutes);
    this.prefs.flush().catch(() => {
    });
    if (this.homeMode === 'night') {
      if (this.engine.isPlaying) {
        this.engine.startTimer(this.timerMinutes * 60000, this.settings.fadeSeconds * 1000);
        this.engine.setNowPlaying(this.nowPlayingInfo());
      } else {
        this.engine.cancelTimer();
      }
    }
    this.refreshCard();
  }

  // ------------------------------------------------------------ 混音与配方生命周期

  applyRecipe(recipe: SleepRecipe, autoplay: boolean): void {
    if (SoundCatalog.isRecipePro(recipe) && !this.isPro) {
      if (recipe.tracks.length > 0) {
        this.startPreview(recipe.tracks[0].soundId);
      }
      this.openProSheet(`「${recipe.name}」包含 Pro 专属声音`);
      return;
    }
    if (this.previewing) {
      this.endPreview();
    }
    if (typeof recipe.defaultTimerMinutes === 'number') {
      this.timerMinutes = this.normalizeTimer(recipe.defaultTimerMinutes);
      this.prefs.put(KEY_TIMER, this.timerMinutes);
    }
    this.mix = copyTracks(recipe.tracks);
    this.currentRecipeId = recipe.id;
    this.persistMix();
    this.syncEngine().then(() => {
      if (this.engine.isPlaying) {
        if (this.homeMode === 'night' && typeof recipe.defaultTimerMinutes === 'number') {
          this.engine.startTimer(this.timerMinutes * 60000, this.settings.fadeSeconds * 1000);
        }
        this.engine.setNowPlaying(this.nowPlayingInfo());
      } else if (autoplay) {
        this.play().catch(() => {
        });
      }
    }).catch(() => {
    });
  }

  toggleSound(soundId: string): void {
    if (this.isSoundSelected(soundId)) {
      this.removeSound(soundId);
      return;
    }
    const def = SoundCatalog.find(soundId);
    if (!def) {
      return;
    }
    if (!def.free && !this.isPro) {
      this.startPreview(soundId);
      this.openProSheet(`「${def.name}」为 Pro 专属声音`);
      return;
    }
    if (this.mix.length >= this.maxTracks) {
      if (this.isPro) {
        ToastQueue.show(`最多同时混合 ${AppConstants.PRO_MAX_TRACKS} 轨，先移除一轨再添加`);
      } else {
        this.openProSheet(
          `免费版最多同时混合 ${AppConstants.FREE_MAX_TRACKS} 轨，Pro 可混 ${AppConstants.PRO_MAX_TRACKS} 轨`
        );
      }
      return;
    }
    if (this.previewing) {
      this.endPreview();
    }
    const next = copyTracks(this.mix);
    next.push({ soundId: soundId, volume: AppConstants.DEFAULT_VOLUME });
    this.setMix(next, '');
  }

  removeSound(soundId: string): void {
    this.setMix(this.mix.filter((t: MixTrack) => t.soundId !== soundId), '');
    if (this.mix.length === 0) {
      this.closeSession();
      this.engine.pause().catch(() => {
      });
    }
  }

  setVolume(soundId: string, volume: number, persist: boolean = true): void {
    const v = clamp01(volume, AppConstants.DEFAULT_VOLUME);
    const next = copyTracks(this.mix);
    for (const t of next) {
      if (t.soundId === soundId) {
        t.volume = v;
      }
    }
    this.mix = next;
    this.currentRecipeId = '';
    this.engine.setTrackVolume(soundId, v);
    if (persist) {
      this.persistMix();
    }
  }

  clearMix(): void {
    if (this.previewing) {
      this.endPreview();
    }
    this.closeSession();
    this.mix = [];
    this.currentRecipeId = '';
    this.persistMix();
    this.engine.clearTracks();
    this.engine.cancelTimer();
    this.engine.pause().catch(() => {
    });
  }

  /** 把当前混音存为「我的配方」（记录当前默认定时）。 */
  saveCurrentAsRecipe(name: string): boolean {
    if (this.mix.length === 0) {
      ToastQueue.show('当前混音是空的');
      return false;
    }
    if (!this.isPro && this.recipes.length >= AppConstants.FREE_MAX_RECIPES) {
      this.openProSheet(`免费版最多保存 ${AppConstants.FREE_MAX_RECIPES} 个配方，Pro 不限数量`);
      return false;
    }
    const recipe: SleepRecipe = {
      id: Ids.newId(),
      name: name.trim() || `我的配方 ${this.recipes.length + 1}`,
      emoji: this.trackViews.length > 0 ? this.trackViews[0].def.emoji : '🌙',
      tracks: copyTracks(this.mix),
      isBuiltIn: false,
      createdAt: Date.now(),
      defaultTimerMinutes: this.timerMinutes
    };
    const next = this.recipes.slice();
    next.unshift(recipe);
    this.recipes = next;
    this.currentRecipeId = recipe.id;
    this.persistMix();
    this.persistRecipes();
    return true;
  }

  /** 重命名或用当前混音更新已有自定义配方。 */
  updateCustomRecipe(id: string, newName: string, overwriteWithCurrentMix: boolean): boolean {
    const idx = this.recipes.findIndex((r: SleepRecipe) => r.id === id);
    if (idx < 0) {
      return false;
    }
    if (overwriteWithCurrentMix && this.mix.length === 0) {
      ToastQueue.show('当前混音为空，无法覆盖配方');
      return false;
    }
    const old = this.recipes[idx];
    const trimmed = newName.trim() || old.name;
    const updated: SleepRecipe = {
      id: old.id,
      name: trimmed.substring(0, 20),
      emoji: overwriteWithCurrentMix && this.trackViews.length > 0 ? this.trackViews[0].def.emoji : old.emoji,
      tracks: overwriteWithCurrentMix ? copyTracks(this.mix) : copyTracks(old.tracks),
      isBuiltIn: false,
      createdAt: old.createdAt,
      defaultTimerMinutes: overwriteWithCurrentMix ? this.timerMinutes : old.defaultTimerMinutes
    };
    const next = this.recipes.slice();
    next[idx] = updated;
    this.recipes = next;
    if (overwriteWithCurrentMix) {
      this.currentRecipeId = updated.id;
      this.persistMix();
    }
    this.persistRecipes();
    this.refreshCard();
    return true;
  }

  deleteRecipe(id: string): void {
    this.recipes = this.recipes.filter((r: SleepRecipe) => r.id !== id);
    this.persistRecipes();
    if (this.currentRecipeId === id) {
      this.currentRecipeId = '';
      this.persistMix();
    }
    this.refreshCard();
  }

  /** 复制配方分享口令 CSLP1:... 到系统剪贴板。传 null 表示复制当前混音。 */
  copyRecipeShareCode(recipe: SleepRecipe | null): boolean {
    const tracks = recipe ? recipe.tracks : this.mix;
    if (tracks.length === 0) {
      ToastQueue.show('当前没有可分享的音轨');
      return false;
    }
    const name = recipe ? recipe.name : this.recipeLabel;
    const emoji = recipe ? recipe.emoji : this.recipeEmoji;
    const timer = recipe && typeof recipe.defaultTimerMinutes === 'number'
      ? recipe.defaultTimerMinutes
      : this.timerMinutes;
    const code = encodeRecipeCode({
      name: name,
      emoji: emoji,
      tracks: tracks,
      defaultTimerMinutes: timer
    });
    const copied = copyTextToPasteboard(code);
    if (copied) {
      ToastQueue.show('配方口令已复制');
    } else {
      ToastQueue.show('复制失败，请稍后重试');
    }
    return copied;
  }

  /** 解析并导入 CSLP1:... 配方口令；成功时返回空串，失败返回错误原因。 */
  importRecipeShareCode(rawText: string): string {
    const res = decodeRecipeCode(rawText, SoundCatalog.allValidIds());
    if (!res.ok || !res.data) {
      return res.error || '口令解析失败';
    }
    if (!this.isPro && this.recipes.length >= AppConstants.FREE_MAX_RECIPES) {
      this.openProSheet(`免费版最多保存 ${AppConstants.FREE_MAX_RECIPES} 个配方，Pro 不限数量`);
      return '已达免费版配方数量上限';
    }
    const data = res.data;
    const imported: SleepRecipe = {
      id: Ids.newId(),
      name: data.name,
      emoji: data.emoji,
      tracks: copyTracks(data.tracks),
      isBuiltIn: false,
      createdAt: Date.now(),
      defaultTimerMinutes: data.defaultTimerMinutes
    };
    const next = this.recipes.slice();
    next.unshift(imported);
    this.recipes = next;
    this.persistRecipes();
    if (!SoundCatalog.isRecipePro(imported) || this.isPro) {
      this.applyRecipe(imported, false);
    }
    this.refreshCard();
    ToastQueue.show(`已导入配方「${imported.name}」`);
    return '';
  }

  // ------------------------------------------------------------ 本机导入 WAV

  async importLocalWav(): Promise<void> {
    if (!this.context) {
      return;
    }
    const outcome = await CustomSoundService.pickAndImport(this.context);
    if (outcome.cancelled) {
      return;
    }
    if (!outcome.ok || !outcome.meta) {
      if (outcome.message) {
        ToastQueue.show(outcome.message);
      }
      return;
    }
    const next = this.customSounds.slice();
    next.unshift(outcome.meta);
    this.customSounds = next;
    this.syncCustomCatalog();
    this.prefs.put(KEY_CUSTOM_SOUNDS, JSON.stringify(this.customSounds));
    this.prefs.flush().catch(() => {
    });
    this.libraryCategory = 'custom';
    ToastQueue.show(outcome.message);
  }

  deleteCustomSound(id: string): void {
    const target = this.customSounds.find((c: CustomSoundMeta) => c.id === id);
    if (!target) {
      return;
    }
    if (this.isSoundSelected(id)) {
      this.removeSound(id);
    }
    this.engine.evictCache(target.filePath);
    CustomSoundService.removeFile(target.filePath);
    this.customSounds = this.customSounds.filter((c: CustomSoundMeta) => c.id !== id);
    this.syncCustomCatalog();
    this.prefs.put(KEY_CUSTOM_SOUNDS, JSON.stringify(this.customSounds));
    this.prefs.flush().catch(() => {
    });
    ToastQueue.show(`已移除「${target.name}」`);
  }

  // ------------------------------------------------------------ 睡眠日记与呼吸统计

  recordBreathingSession(startedAt: number, endedAt: number): void {
    if (endedAt - startedAt < MIN_BREATHE_SESSION_MS) {
      return;
    }
    const rec: SleepRecord = {
      startedAt: startedAt,
      endedAt: endedAt,
      kind: 'breathe',
      recipeId: this.engine.isPlaying ? this.currentRecipeId : undefined,
      recipeName: this.engine.isPlaying ? this.recipeLabel : undefined
    };
    this.records.push(rec);
    if (this.records.length > AppConstants.MAX_RECORDS) {
      this.records = this.records.slice(this.records.length - AppConstants.MAX_RECORDS);
    }
    this.persistRecords();
    this.rebuildStatsAndAutoList(endedAt);
    this.refreshCard();
  }

  saveDiaryEntry(draft: Partial<SleepDiaryEntry>): boolean {
    const now = Date.now();
    const id = typeof draft.id === 'string' && draft.id ? draft.id : Ids.newId();
    const existing = this.diaryEntries.find((e: SleepDiaryEntry) => e.id === id);
    const normalized = normalizeDiaryEntry({
      id: id,
      sleepDate: draft.sleepDate,
      bedtime: draft.bedtime,
      wakeTime: draft.wakeTime,
      quality: draft.quality,
      wakeState: draft.wakeState,
      tags: draft.tags,
      note: draft.note,
      recipeName: draft.recipeName !== undefined ? draft.recipeName : (existing ? existing.recipeName : this.recipeLabel),
      createdAt: existing ? existing.createdAt : now,
      updatedAt: now
    });
    if (!normalized) {
      return false;
    }
    const filtered = this.diaryEntries.filter((e: SleepDiaryEntry) => e.id !== id);
    const merged = mergeDiaryEntries(filtered, [normalized]);
    this.diaryEntries = merged.slice(0, AppConstants.MAX_DIARY_ENTRIES);
    this.persistDiary();
    this.rebuildStatsAndAutoList(now);
    this.refreshCard();
    return true;
  }

  deleteDiaryEntry(id: string): void {
    this.diaryEntries = this.diaryEntries.filter((e: SleepDiaryEntry) => e.id !== id);
    this.persistDiary();
    this.rebuildStatsAndAutoList(Date.now());
    this.refreshCard();
  }

  deleteAutoRecord(startedAt: number): void {
    this.records = this.records.filter((r: SleepRecord) => r.startedAt !== startedAt);
    this.persistRecords();
    this.rebuildStatsAndAutoList(Date.now());
    this.refreshCard();
  }

  async exportDiaryMarkdown(): Promise<boolean> {
    if (!this.context) {
      return false;
    }
    const md = formatSleepDiaryMarkdown(this.diaryEntries, this.records, this.stats, Date.now());
    return BackupService.exportMarkdownTo(this.context, md);
  }

  async exportDiaryCsv(): Promise<boolean> {
    if (!this.context) {
      return false;
    }
    const csv = formatSleepDiaryCsv(this.diaryEntries, this.records);
    return BackupService.exportCsvTo(this.context, csv);
  }

  toggleWindDown(itemId: string): void {
    this.windDown = toggleWindDownItem(this.windDown, itemId, Date.now());
    this.prefs.put(KEY_WIND_DOWN, JSON.stringify(this.windDown));
    this.prefs.flush().catch(() => {
    });
  }

  isWindDownDone(itemId: string): boolean {
    return this.windDown.completedIds.indexOf(itemId) >= 0;
  }

  setBreatheModeIndex(index: number): void {
    const clamped = Math.max(0, Math.min(5, Math.round(index)));
    this.breatheModeIndex = clamped;
    this.prefs.put(KEY_BREATHE_MODE, clamped);
    this.prefs.flush().catch(() => {
    });
  }

  setBreatheSessionMinutes(minutes: number): void {
    const norm = normalizeBreathSessionMinutes(minutes);
    this.breatheSessionMinutes = norm;
    this.prefs.put(KEY_BREATHE_MINUTES, norm);
    this.prefs.flush().catch(() => {
    });
  }

  setCustomBreathCadence(patch: Partial<CustomBreathCadence>): void {
    const merged: Partial<CustomBreathCadence> = {
      inhaleSec: patch.inhaleSec !== undefined ? patch.inhaleSec : this.customBreath.inhaleSec,
      holdInSec: patch.holdInSec !== undefined ? patch.holdInSec : this.customBreath.holdInSec,
      exhaleSec: patch.exhaleSec !== undefined ? patch.exhaleSec : this.customBreath.exhaleSec,
      holdOutSec: patch.holdOutSec !== undefined ? patch.holdOutSec : this.customBreath.holdOutSec
    };
    this.customBreath = normalizeCustomBreathCadence(merged);
    this.prefs.put(KEY_BREATHE_CUSTOM, JSON.stringify(this.customBreath));
    this.prefs.flush().catch(() => {
    });
  }

  // ------------------------------------------------------------ Pro 与内购

  requirePro(reason: string): boolean {
    if (this.isPro) {
      return false;
    }
    this.openProSheet(reason);
    return true;
  }

  openProSheet(reason: string): void {
    this.proReason = reason;
    this.showProSheet = true;
  }

  async buyProAction(context: common.UIAbilityContext): Promise<IapActionResult> {
    const result: IapActionResult = await IapService.purchase(context, SleepStore.PRODUCT);
    if (result.success) {
      this.grantPro(true);
    }
    return result;
  }

  async buyPro(context: common.UIAbilityContext): Promise<string> {
    const result = await this.buyProAction(context);
    return result.message;
  }

  async restorePro(context: common.UIAbilityContext): Promise<string> {
    const result: IapActionResult = await IapService.restorePurchases(context, [SleepStore.PRODUCT]);
    if (result.success) {
      this.grantPro(true);
    }
    return result.message;
  }

  /** 进入购买页时静默检查账号下是否已有历史买断权益。 */
  async silentRestorePro(context: common.UIAbilityContext): Promise<boolean> {
    if (this.isPro || !IapService.isSupported()) {
      return this.isPro;
    }
    const result = await IapService.restorePurchases(context, [SleepStore.PRODUCT]);
    if (result.success) {
      this.grantPro(false);
      return true;
    }
    return false;
  }

  private grantPro(toast: boolean): void {
    ProLicense.grant(this.prefs, SleepStore.PRODUCT.productId);
    this.isPro = true;
    this.showProSheet = false;
    if (this.previewing) {
      this.endPreview();
    }
    this.refreshCard();
    if (toast) {
      ToastQueue.show('已解锁 Pro，晚安');
    }
  }

  // ------------------------------------------------------------ Pro 声音试听

  startPreview(soundId: string): void {
    const def = SoundCatalog.find(soundId);
    if (!def) {
      return;
    }
    if (this.previewing) {
      this.stopPreviewEngine();
    } else {
      const restore: PreviewRestore = {
        mix: copyTracks(this.mix),
        recipeId: this.currentRecipeId,
        wasPlaying: this.engine.isPlaying
      };
      this.previewRestore = restore;
    }
    this.previewing = true;
    this.previewSoundId = soundId;
    const spec: MixTrackSpec = { id: def.id, path: def.file, volume: 0.8, preGain: def.preGain, transient: false };
    this.engine.startTimer(AppConstants.PREVIEW_MS, 2000);
    this.engine.setNowPlaying({
      title: `试听 · ${def.name}`,
      subtitle: '解锁 Pro 可加入混音',
      assetId: `preview_${soundId}`,
      durationMs: AppConstants.PREVIEW_MS
    });
    this.engine.setTracks([spec]).then(() => this.engine.play()).catch(() => {
    });
    if (this.previewTimer >= 0) {
      clearTimeout(this.previewTimer);
    }
    this.previewTimer = setTimeout(() => this.endPreview(), AppConstants.PREVIEW_MS + 600);
  }

  endPreview(): void {
    if (!this.previewing) {
      return;
    }
    const restore = this.previewRestore;
    this.stopPreviewEngine();
    this.previewing = false;
    this.previewSoundId = '';
    this.previewRestore = null;
    if (restore) {
      this.mix = restore.mix;
      this.currentRecipeId = restore.recipeId;
    }
    this.syncEngine().then(() => {
      if (restore && restore.wasPlaying && this.mix.length > 0) {
        this.play().catch(() => {
        });
      }
    }).catch(() => {
    });
  }

  private stopPreviewEngine(): void {
    if (this.previewTimer >= 0) {
      clearTimeout(this.previewTimer);
      this.previewTimer = -1;
    }
    this.engine.cancelTimer();
    this.engine.pause().catch(() => {
    });
  }

  // ------------------------------------------------------------ 偏好

  setFadeSeconds(seconds: number): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: seconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics,
      breatheTone: s.breatheTone,
      reduceMotion: s.reduceMotion,
      smartStageFade: s.smartStageFade,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
    if (this.engine.isPlaying && this.engine.isTimerActive && !this.engine.isTimerFinished) {
      const remaining = this.engine.remainingMs();
      if (remaining > 0) {
        this.engine.startTimer(remaining, seconds * 1000);
      }
    }
  }

  setPauseOnHeadsetDisconnect(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: value,
      breatheHaptics: s.breatheHaptics,
      breatheTone: s.breatheTone,
      reduceMotion: s.reduceMotion,
      smartStageFade: s.smartStageFade,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
    this.engine.options = this.engineOptions();
  }

  setBreatheHaptics(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: value,
      breatheTone: s.breatheTone,
      reduceMotion: s.reduceMotion,
      smartStageFade: s.smartStageFade,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
  }

  setBreatheTone(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics,
      breatheTone: value,
      reduceMotion: s.reduceMotion,
      smartStageFade: s.smartStageFade,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
  }

  setReduceMotion(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics,
      breatheTone: s.breatheTone,
      reduceMotion: value,
      smartStageFade: s.smartStageFade,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
  }

  setSmartStageFade(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics,
      breatheTone: s.breatheTone,
      reduceMotion: s.reduceMotion,
      smartStageFade: value,
      napWakeUp: s.napWakeUp
    };
    this.persistSettings();
    this.engine.options = this.engineOptions();
  }

  setNapWakeUp(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds,
      pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics,
      breatheTone: s.breatheTone,
      reduceMotion: s.reduceMotion,
      smartStageFade: s.smartStageFade,
      napWakeUp: value
    };
    this.persistSettings();
  }

  async setBedtimeReminder(enabled: boolean, hour: number, minute: number): Promise<string> {
    const h = Math.max(0, Math.min(23, hour));
    const m = Math.max(0, Math.min(59, minute));
    const context = this.context;
    if (!enabled || !context) {
      if (context) {
        await ReminderService.cancel(context, this.reminderId);
        this.reminderId = 0;
        this.prefs.put(KEY_REMINDER_ID, 0);
      }
      await this.saveReminder(false, h, m);
      this.refreshCard();
      return enabled ? '暂不可用' : '已关闭就寝提醒';
    }
    if (!(await ReminderService.requestEnable(context))) {
      await this.saveReminder(false, h, m);
      return '未获得通知权限，提醒没有开启';
    }
    const id = await ReminderService.schedule(context, this.reminderId, h, m);
    this.reminderId = id;
    this.prefs.put(KEY_REMINDER_ID, id);
    if (id <= 0) {
      await this.saveReminder(false, h, m);
      return '提醒登记失败，请稍后重试';
    }
    await this.saveReminder(true, h, m);
    this.refreshCard();
    return `每晚 ${hhmm(h, m)} 提醒你准备入睡`;
  }

  private async saveReminder(enabled: boolean, hour: number, minute: number): Promise<void> {
    const reminder: BedtimeReminder = { enabled: enabled, hour: hour, minute: minute };
    this.reminder = reminder;
    this.prefs.put(KEY_REMINDER, JSON.stringify(reminder));
    await this.prefs.flush().catch(() => {
    });
  }

  // ------------------------------------------------------------ 备份与 WebDAV 合并

  buildBackup(): BackupPayload {
    return BackupService.buildPayload(
      this.recipes,
      this.settings,
      this.mix,
      this.timerMinutes,
      this.diaryEntries,
      this.records
    );
  }

  async exportBackup(): Promise<boolean> {
    if (!this.context) {
      return false;
    }
    return BackupService.exportTo(this.context, this.buildBackup());
  }

  async pickBackup(): Promise<BackupPreview | null> {
    if (!this.context) {
      return null;
    }
    return BackupService.pickAndParse(this.context);
  }

  applyBackup(preview: BackupPreview, overwrite: boolean): void {
    const payload = preview.payload;
    if (overwrite) {
      this.recipes = copyRecipes(payload.recipes);
      this.settings = payload.settings;
      this.engine.options = this.engineOptions();
      this.timerMinutes = this.normalizeTimer(payload.timerMinutes);
      this.prefs.put(KEY_TIMER, this.timerMinutes);
      this.persistSettings();
      if (payload.diaryEntries) {
        this.diaryEntries = payload.diaryEntries.slice(0, AppConstants.MAX_DIARY_ENTRIES);
        this.persistDiary();
      }
      if (payload.records) {
        this.records = payload.records.slice(-AppConstants.MAX_RECORDS);
        this.persistRecords();
      }
      this.setMix(copyTracks(payload.mix), '');
      this.engine.cancelTimer();
    } else {
      this.mergeRemoteBackup(payload);
      return;
    }
    this.persistRecipes();
    this.rebuildStatsAndAutoList(Date.now());
    this.refreshCard();
  }

  /** 智能合并云端/备份数据（配方去重合并、睡眠日记按 updatedAt 合并、会话去重）。 */
  mergeRemoteBackup(payload: BackupPayload): string {
    let addedRecipes = 0;
    const mergedRecipes = this.recipes.slice();
    for (const r of payload.recipes) {
      const validTracks = r.tracks.filter((t: MixTrack) => SoundCatalog.find(t.soundId) !== null);
      if (validTracks.length === 0) {
        continue;
      }
      if (!this.findRecipe(r.id)) {
        mergedRecipes.push({
          id: r.id,
          name: r.name,
          emoji: r.emoji,
          tracks: copyTracks(validTracks),
          isBuiltIn: false,
          createdAt: r.createdAt,
          defaultTimerMinutes: r.defaultTimerMinutes
        });
        addedRecipes += 1;
      }
    }
    this.recipes = mergedRecipes;
    this.persistRecipes();

    const beforeDiary = this.diaryEntries.length;
    if (payload.diaryEntries && payload.diaryEntries.length > 0) {
      this.diaryEntries = mergeDiaryEntries(this.diaryEntries, payload.diaryEntries)
        .slice(0, AppConstants.MAX_DIARY_ENTRIES);
      this.persistDiary();
    }
    const addedDiary = Math.max(0, this.diaryEntries.length - beforeDiary);

    if (payload.records && payload.records.length > 0) {
      const seenStart = new Set<number>();
      for (const rec of this.records) {
        seenStart.add(rec.startedAt);
      }
      for (const rec of payload.records) {
        if (!seenStart.has(rec.startedAt)) {
          seenStart.add(rec.startedAt);
          this.records.push(rec);
        }
      }
      this.records.sort((a: SleepRecord, b: SleepRecord) => a.startedAt - b.startedAt);
      if (this.records.length > AppConstants.MAX_RECORDS) {
        this.records = this.records.slice(this.records.length - AppConstants.MAX_RECORDS);
      }
      this.persistRecords();
    }

    if (payload.exportedAt > this.settingsUpdatedAt && payload.settings) {
      this.settings = payload.settings;
      this.engine.options = this.engineOptions();
      this.persistSettings();
    }

    this.rebuildStatsAndAutoList(Date.now());
    this.refreshCard();
    return `配方 ${this.recipes.length} 个 · 日记 ${this.diaryEntries.length} 晚` +
      (addedRecipes + addedDiary > 0 ? `，新增 ${addedRecipes + addedDiary} 项` : '');
  }

  // ------------------------------------------------------------ 桌面卡片

  private buildCardSlots(): CardRecipeSlot[] {
    const slots: CardRecipeSlot[] = [];
    for (const r of this.recipes) {
      if (slots.length >= 3) {
        break;
      }
      if (!this.isPro && SoundCatalog.isRecipePro(r)) {
        continue;
      }
      slots.push({ id: r.id, name: r.name, emoji: r.emoji });
    }
    const defaults: string[] = ['storm_night', 'seaside', 'winter_fire'];
    for (const bid of defaults) {
      if (slots.length >= 3) {
        break;
      }
      if (slots.some((s: CardRecipeSlot) => s.id === bid)) {
        continue;
      }
      const b = SoundCatalog.recipe(bid);
      if (b) {
        slots.push({ id: b.id, name: b.name, emoji: b.emoji });
      }
    }
    return slots;
  }

  cardSnapshot(): CardSnapshot {
    const bedtimeText = this.reminder.enabled
      ? `就寝目标 ${hhmm(this.reminder.hour, this.reminder.minute)}`
      : `${this.timerText(this.timerMinutes)}渐弱`;
    const snapshot: CardSnapshot = {
      hasRecipe: this.mix.length > 0,
      name: this.recipeLabel,
      emoji: this.recipeEmoji,
      timerText: `${this.timerText(this.timerMinutes)}渐弱`,
      streak: this.stats.streak,
      bedtimeText: bedtimeText,
      slots: this.buildCardSlots()
    };
    return snapshot;
  }

  refreshCard(): void {
    if (this.ready) {
      CardService.publish(this.prefs, this.cardSnapshot());
    }
  }

  // ------------------------------------------------------------ 内部

  private engineOptions(): MixEngineOptions {
    return {
      pauseOnHeadsetDisconnect: this.settings.pauseOnHeadsetDisconnect,
      transportFadeInMs: 600,
      transportFadeOutMs: 350,
      smartStageFade: this.settings.smartStageFade
    };
  }

  findRecipe(id: string): SleepRecipe | null {
    for (const r of this.recipes) {
      if (r.id === id) {
        return r;
      }
    }
    return null;
  }

  private normalizeTimer(minutes: number): number {
    if (minutes === 0) {
      return 0;
    }
    for (const option of AppConstants.TIMER_MINUTES) {
      if (option === minutes) {
        return minutes;
      }
    }
    return AppConstants.DEFAULT_TIMER_MINUTES;
  }

  private normalizeNapTimer(minutes: number): number {
    for (const option of AppConstants.NAP_MINUTES) {
      if (option === minutes) {
        return minutes;
      }
    }
    return AppConstants.DEFAULT_NAP_MINUTES;
  }

  private nowPlayingInfo(): NowPlayingInfo {
    const mins = this.activeDurationMinutes();
    const modePrefix = this.homeMode === 'nap' ? '小憩 · ' : '';
    const info: NowPlayingInfo = {
      title: `${modePrefix}${this.recipeLabel}`,
      subtitle: `${this.mix.length} 轨混音 · ${this.timerText(mins)}`,
      assetId: this.currentRecipeId || 'custom',
      durationMs: mins * 60000
    };
    return info;
  }

  private setMix(tracks: MixTrack[], recipeId: string): void {
    if (this.previewing) {
      this.endPreview();
    }
    this.mix = tracks;
    this.currentRecipeId = recipeId;
    this.persistMix();
    this.syncEngine().then(() => {
      if (this.engine.isPlaying) {
        this.engine.setNowPlaying(this.nowPlayingInfo());
      }
    }).catch(() => {
    });
  }

  private syncEngine(): Promise<void> {
    const specs: MixTrackSpec[] = [];
    for (const track of this.mix) {
      const def = SoundCatalog.find(track.soundId);
      if (def) {
        specs.push({
          id: def.id,
          path: def.file,
          volume: track.volume,
          preGain: def.preGain,
          transient: SoundCatalog.isTransient(def.id)
        });
      }
    }
    return this.engine.setTracks(specs);
  }

  /** 一次陪伴结束：仅当时长 >= 3 分钟时记入正式睡眠会话，滤除误触短播。 */
  private closeSession(): void {
    if (this.sessionStartedAt <= 0) {
      return;
    }
    const startedAt = this.sessionStartedAt;
    const kind = this.sessionKind;
    const recipeId = this.sessionRecipeId;
    const recipeName = this.sessionRecipeName;
    this.sessionStartedAt = 0;
    const endedAt = Date.now();
    const rec: SleepRecord = {
      startedAt: startedAt,
      endedAt: endedAt,
      recipeId: recipeId || undefined,
      recipeName: recipeName || undefined,
      kind: kind
    };
    if (!isValidAutoSleepSession(rec)) {
      return;
    }
    this.records.push(rec);
    if (this.records.length > AppConstants.MAX_RECORDS) {
      this.records = this.records.slice(this.records.length - AppConstants.MAX_RECORDS);
    }
    this.persistRecords();
    this.rebuildStatsAndAutoList(endedAt);
    this.refreshCard();
  }

  private persistMix(): void {
    this.prefs.put(KEY_MIX, JSON.stringify(this.mix));
    this.prefs.put(KEY_RECIPE_ID, this.currentRecipeId);
    this.prefs.flush().catch(() => {
    });
    this.refreshCard();
  }

  private persistRecipes(): void {
    this.prefs.put(KEY_RECIPES, JSON.stringify(this.recipes));
    this.prefs.flush().catch(() => {
    });
  }

  private persistRecords(): void {
    this.prefs.put(KEY_RECORDS, JSON.stringify(this.records));
    this.prefs.flush().catch(() => {
    });
  }

  private persistDiary(): void {
    this.prefs.put(KEY_DIARY, JSON.stringify(this.diaryEntries));
    this.prefs.flush().catch(() => {
    });
  }

  private persistSettings(): void {
    this.settingsUpdatedAt = Date.now();
    this.prefs.put(KEY_SETTINGS, JSON.stringify(this.settings));
    this.prefs.put(KEY_SETTINGS_UPDATED_AT, this.settingsUpdatedAt);
    this.prefs.flush().catch(() => {
    });
  }

  private static parseCustomSounds(raw: string): CustomSoundMeta[] {
    const out: CustomSoundMeta[] = [];
    if (!raw) {
      return out;
    }
    try {
      const arr = JSON.parse(raw) as CustomSoundMeta[];
      if (!Array.isArray(arr)) {
        return out;
      }
      for (const item of arr) {
        if (item && typeof item.id === 'string' && typeof item.name === 'string' && typeof item.filePath === 'string') {
          out.push({
            id: item.id,
            name: item.name,
            filePath: item.filePath,
            durationSec: typeof item.durationSec === 'number' ? item.durationSec : 10,
            createdAt: typeof item.createdAt === 'number' ? item.createdAt : Date.now()
          });
        }
      }
    } catch (_e) {
      // ignore
    }
    return out;
  }

  private static parseTracks(raw: string): MixTrack[] {
    const out: MixTrack[] = [];
    if (!raw) {
      return out;
    }
    try {
      const arr = JSON.parse(raw) as MixTrack[];
      if (!Array.isArray(arr)) {
        return out;
      }
      for (const t of arr) {
        if (t && typeof t.soundId === 'string' && SoundCatalog.find(t.soundId)) {
          out.push({ soundId: t.soundId, volume: clamp01(t.volume, AppConstants.DEFAULT_VOLUME) });
        }
      }
    } catch (_e) {
      // ignore
    }
    return out;
  }

  private static parseSettings(raw: string): SleepSettings {
    if (!raw) {
      return defaultSettings();
    }
    try {
      const parsed = JSON.parse(raw) as Partial<SleepSettings>;
      if (!parsed || typeof parsed.fadeSeconds !== 'number') {
        return defaultSettings();
      }
      const settings: SleepSettings = {
        fadeSeconds: AppConstants.FADE_SECONDS_OPTIONS.includes(parsed.fadeSeconds) ? parsed.fadeSeconds : 60,
        pauseOnHeadsetDisconnect: parsed.pauseOnHeadsetDisconnect !== false,
        breatheHaptics: parsed.breatheHaptics !== false,
        breatheTone: parsed.breatheTone !== false,
        reduceMotion: parsed.reduceMotion === true,
        smartStageFade: parsed.smartStageFade === true,
        napWakeUp: parsed.napWakeUp !== false
      };
      return settings;
    } catch (_e) {
      return defaultSettings();
    }
  }

  private static parseRecipes(raw: string): SleepRecipe[] {
    if (!raw) {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as SleepRecipe[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: SleepRecipe[] = [];
      for (const r of arr) {
        if (!r || typeof r.id !== 'string' || typeof r.name !== 'string' || !Array.isArray(r.tracks)) {
          continue;
        }
        const tracks: MixTrack[] = [];
        for (const t of r.tracks) {
          if (t && typeof t.soundId === 'string' && SoundCatalog.find(t.soundId)) {
            tracks.push({ soundId: t.soundId, volume: clamp01(t.volume, AppConstants.DEFAULT_VOLUME) });
          }
        }
        if (tracks.length === 0) {
          continue;
        }
        const defTimer = typeof r.defaultTimerMinutes === 'number' && r.defaultTimerMinutes >= 0
          ? Math.round(r.defaultTimerMinutes)
          : undefined;
        out.push({
          id: r.id,
          name: r.name,
          emoji: typeof r.emoji === 'string' ? r.emoji : '🌙',
          tracks: tracks,
          isBuiltIn: false,
          createdAt: typeof r.createdAt === 'number' ? r.createdAt : Date.now(),
          defaultTimerMinutes: defTimer
        });
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  private static parseRecords(raw: string): SleepRecord[] {
    const out: SleepRecord[] = [];
    if (!raw) {
      return out;
    }
    try {
      const arr = JSON.parse(raw) as SleepRecord[];
      if (!Array.isArray(arr)) {
        return out;
      }
      for (const r of arr) {
        if (r && typeof r.startedAt === 'number' && typeof r.endedAt === 'number' && r.endedAt > r.startedAt) {
          out.push({
            startedAt: r.startedAt,
            endedAt: r.endedAt,
            recipeId: typeof r.recipeId === 'string' ? r.recipeId : undefined,
            recipeName: typeof r.recipeName === 'string' ? r.recipeName : undefined,
            kind: r.kind === 'nap' || r.kind === 'breathe' ? r.kind : 'sleep'
          });
        }
      }
    } catch (_e) {
      // ignore
    }
    return out;
  }

  private static parseDiary(raw: string): SleepDiaryEntry[] {
    const out: SleepDiaryEntry[] = [];
    if (!raw) {
      return out;
    }
    try {
      const arr = JSON.parse(raw) as Partial<SleepDiaryEntry>[];
      if (!Array.isArray(arr)) {
        return out;
      }
      for (const item of arr) {
        const norm = normalizeDiaryEntry(item);
        if (norm) {
          out.push(norm);
        }
      }
      return mergeDiaryEntries([], out);
    } catch (_e) {
      return [];
    }
  }

  private static parseReminder(raw: string): BedtimeReminder {
    if (!raw) {
      return defaultReminder();
    }
    try {
      const parsed = JSON.parse(raw) as BedtimeReminder;
      if (parsed && typeof parsed.hour === 'number') {
        const reminder: BedtimeReminder = {
          enabled: parsed.enabled === true,
          hour: Math.max(0, Math.min(23, parsed.hour)),
          minute: Math.max(0, Math.min(59, parsed.minute ?? 0))
        };
        return reminder;
      }
    } catch (_e) {
      // ignore
    }
    return defaultReminder();
  }

  private static parseCustomBreath(raw: string): CustomBreathCadence {
    if (!raw) {
      return normalizeCustomBreathCadence(DEFAULT_CUSTOM_BREATH);
    }
    try {
      const parsed = JSON.parse(raw) as Partial<CustomBreathCadence>;
      return normalizeCustomBreathCadence(parsed);
    } catch (_e) {
      return normalizeCustomBreathCadence(DEFAULT_CUSTOM_BREATH);
    }
  }
}
