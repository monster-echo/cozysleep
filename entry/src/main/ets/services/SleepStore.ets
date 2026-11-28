import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapActionResult, IapProduct, IapService, ProLicense } from 'core-iap';
import { MixEngine, MixEngineOptions, MixTrackSpec, NowPlayingInfo } from 'core-audio';
import { Ids, PrefsStore } from 'core-storage';
import { ToastQueue } from 'core-shell';
import { AppConstants } from '../common/Constants';
import { BackupPayload, BackupPreview, BedtimeReminder, CardSnapshot, MixTrack, SleepRecipe, SleepRecord,
  SleepSettings, SleepStats, SoundDef } from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { BackupService } from './BackupService';
import { CardService } from './CardService';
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
const KEY_SETTINGS = 'settings';
const KEY_RECIPES = 'recipes.mine';
const KEY_RECORDS = 'sleep.records';
const KEY_REMINDER = 'bedtime.reminder';
const KEY_REMINDER_ID = 'bedtime.reminderId';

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
    reduceMotion: false
  };
  return settings;
}

function defaultReminder(): BedtimeReminder {
  const reminder: BedtimeReminder = { enabled: false, hour: 23, minute: 0 };
  return reminder;
}

function emptyStats(): SleepStats {
  const stats: SleepStats = { nights: 0, streak: 0, avgMinutes: 0, thisWeek: 0 };
  return stats;
}

/** 本地日期键 YYYY-MM-DD。 */
function dayKey(ms: number): string {
  const d = new Date(ms);
  const m = (d.getMonth() + 1).toString().padStart(2, '0');
  const day = d.getDate().toString().padStart(2, '0');
  return `${d.getFullYear()}-${m}-${day}`;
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
      id: r.id, name: r.name, emoji: r.emoji, tracks: copyTracks(r.tracks),
      isBuiltIn: false, createdAt: r.createdAt
    });
  }
  return out;
}

function hhmm(hour: number, minute: number): string {
  return `${hour.toString().padStart(2, '0')}:${minute.toString().padStart(2, '0')}`;
}

/**
 * 应用状态中心（单例）：当前混音、定时、偏好、我的配方、Pro 状态、入睡记录。
 *
 * 偏好全部落在 Preferences（纯本地，卸载即清）；音频一律经 MixEngine，这里不直接碰 AudioRenderer。
 * 界面只读这里的 @Trace 字段，动作全部走这里的方法。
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
    description: '一次买断 · 40+ 助眠音 · 6 轨混音 · 全部呼吸模式'
  };

  private prefs: PrefsStore = new PrefsStore(AppConstants.PREFS_NAME);
  private engine: MixEngine = MixEngine.getInstance();
  private context: common.UIAbilityContext | null = null;
  private records: SleepRecord[] = [];
  private reminderId: number = 0;
  private sessionStartedAt: number = 0;
  private previewTimer: number = -1;
  private previewRestore: PreviewRestore | null = null;

  @Trace ready: boolean = false;
  @Trace privacyAccepted: boolean = false;
  @Trace isPro: boolean = false;
  @Trace mix: MixTrack[] = [];
  /** 当前对应的配方 id；'' = 用户自己调过的混音 */
  @Trace currentRecipeId: string = DEFAULT_RECIPE_ID;
  /** 0 = 整夜循环 */
  @Trace timerMinutes: number = AppConstants.DEFAULT_TIMER_MINUTES;
  @Trace tab: number = 0;
  @Trace showMixSheet: boolean = false;
  @Trace showProSheet: boolean = false;
  @Trace proReason: string = '';
  @Trace previewing: boolean = false;
  @Trace previewSoundId: string = '';
  @Trace settings: SleepSettings = defaultSettings();
  @Trace recipes: SleepRecipe[] = [];
  @Trace reminder: BedtimeReminder = defaultReminder();
  @Trace stats: SleepStats = emptyStats();
  /** 窗口断点：sm 手机 / md 折叠屏与竖屏平板 / lg 平板横屏与 2in1，由 EntryAbility 在窗口尺寸变化时写入 */
  @Trace breakpoint: string = 'sm';
  /** 声音库当前分类（all / nature / night / indoor / noise / mine） */
  @Trace libraryCategory: string = 'all';
  /** 呼吸页当前模式：0 = 4-7-8，1 = 箱式放松 */
  @Trace breatheModeIndex: number = 0;

  // ------------------------------------------------------------ 初始化

  /** EntryAbility.onCreate 里尽早调用：同步读偏好，首帧前 Pro 状态与混音就已就绪。 */
  init(context: common.UIAbilityContext): void {
    this.context = context;
    this.prefs.openSync(context);
    this.engine.attach(context);
    this.privacyAccepted = this.prefs.getBool(KEY_PRIVACY, false);
    this.isPro = ProLicense.isPro(this.prefs);
    this.timerMinutes = this.normalizeTimer(this.prefs.getNumber(KEY_TIMER, AppConstants.DEFAULT_TIMER_MINUTES));
    this.settings = SleepStore.parseSettings(this.prefs.getString(KEY_SETTINGS, ''));
    this.recipes = SleepStore.parseRecipes(this.prefs.getString(KEY_RECIPES, ''));
    this.records = SleepStore.parseRecords(this.prefs.getString(KEY_RECORDS, ''));
    this.reminder = SleepStore.parseReminder(this.prefs.getString(KEY_REMINDER, ''));
    this.reminderId = this.prefs.getNumber(KEY_REMINDER_ID, 0);
    const savedMix = SleepStore.parseTracks(this.prefs.getString(KEY_MIX, ''));
    if (savedMix.length > 0) {
      this.mix = savedMix;
      this.currentRecipeId = this.prefs.getString(KEY_RECIPE_ID, '');
    } else {
      // 首次安装：直接给「雷雨夜」，点一下圆盘就能睡
      const fallback = SoundCatalog.recipe(DEFAULT_RECIPE_ID);
      this.mix = fallback ? copyTracks(fallback.tracks) : [];
      this.currentRecipeId = DEFAULT_RECIPE_ID;
    }
    this.engine.options = this.engineOptions();
    this.engine.events = {
      onTimerFinished: () => {
        this.closeSession();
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
    this.stats = SleepStore.computeStats(this.records, Date.now());
    this.ready = true;
    this.syncEngine().then(() => this.refreshCard()).catch(() => {
    });
    hilog.info(0x0001, TAG, 'store ready: tracks=%{public}d pro=%{public}s timer=%{public}d',
      this.mix.length, `${this.isPro}`, this.timerMinutes);
  }

  acceptPrivacy(): void {
    this.privacyAccepted = true;
    this.prefs.put(KEY_PRIVACY, true);
    this.prefs.flush().catch(() => {
    });
  }

  setBreakpoint(widthVp: number): void {
    this.breakpoint = widthVp >= 840 ? 'lg' : widthVp >= 600 ? 'md' : 'sm';
  }

  /** 回到前台时刷新连续天数（跨零点后要重算）。 */
  refreshStats(): void {
    this.stats = SleepStore.computeStats(this.records, Date.now());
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
    const views: TrackView[] = [];
    for (const track of this.mix) {
      const def = SoundCatalog.find(track.soundId);
      if (def) {
        const view: TrackView = { track: track, def: def };
        views.push(view);
      }
    }
    return views;
  }

  /** 当前混音的小图标串，如「☔ 🌩️ 🔥」。 */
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

  /** 首页圆盘上显示的剩余毫秒：没在倒计时时就是所选时长本身。 */
  displayRemainingMs(): number {
    if (this.engine.isTimerActive) {
      return this.engine.remainingMs();
    }
    return this.timerMinutes * 60000;
  }

  timerText(minutes: number): string {
    return minutes > 0 ? `${minutes} 分钟` : '整夜';
  }

  /** 某一轨的当前音量（0..1）；不在混音里返回 0。给逐轨的滑块行用，按 soundId 响应式取值。 */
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

  /** 顶栏问候：按时段。 */
  greeting(): string {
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

  // ------------------------------------------------------------ 播放控制

  async togglePlay(): Promise<void> {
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
    const durationMs = this.timerMinutes * 60000;
    // 从停止状态起播：倒计时从头开始；暂停后继续：沿用剩余时间
    if (!this.engine.isTimerActive || this.engine.isTimerFinished) {
      this.engine.startTimer(durationMs, this.settings.fadeSeconds * 1000);
    }
    this.engine.setNowPlaying(this.nowPlayingInfo());
    if (this.sessionStartedAt === 0) {
      this.sessionStartedAt = Date.now();
    }
    await this.engine.play();
  }

  async pause(): Promise<void> {
    this.closeSession();
    await this.engine.pause();
  }

  /** 桌面卡片「一键入睡」：用当前配方直接开始。 */
  async quickSleep(): Promise<void> {
    this.tab = 0;
    await this.play();
  }

  /** 选定时。播放中切换立即生效，从新的总时长重新倒数。 */
  setTimer(minutes: number): void {
    this.timerMinutes = this.normalizeTimer(minutes);
    this.prefs.put(KEY_TIMER, this.timerMinutes);
    this.prefs.flush().catch(() => {
    });
    if (this.engine.isPlaying) {
      this.engine.startTimer(this.timerMinutes * 60000, this.settings.fadeSeconds * 1000);
      this.engine.setNowPlaying(this.nowPlayingInfo());
    } else {
      // 没在播：作废旧倒计时，下次起播按新时长计时
      this.engine.cancelTimer();
    }
    this.refreshCard();
  }

  // ------------------------------------------------------------ 混音编辑

  /**
   * 应用配方。正在播放时各轨平滑淡入淡出地切换；
   * 免费用户点到含 Pro 声音的配方时先试听其中一轨，并弹出 Pro 预览。
   */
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
    this.mix = copyTracks(recipe.tracks);
    this.currentRecipeId = recipe.id;
    this.persistMix();
    this.syncEngine().then(() => {
      if (this.engine.isPlaying) {
        this.engine.setNowPlaying(this.nowPlayingInfo());
      } else if (autoplay) {
        this.play().catch(() => {
        });
      }
    }).catch(() => {
    });
  }

  /** 声音库里点一下：没加入就加入，已加入就移除。 */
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
      // 已经是 Pro 的用户撞到硬上限：只提示，别再给他看购买页
      if (this.isPro) {
        ToastQueue.show(`最多同时混合 ${AppConstants.PRO_MAX_TRACKS} 轨，先移除一轨再添加`);
      } else {
        this.openProSheet(
          `免费版最多同时混合 ${AppConstants.FREE_MAX_TRACKS} 轨，Pro 可混 ${AppConstants.PRO_MAX_TRACKS} 轨`);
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

  /**
   * 调某一轨音量。调过之后就不再是原配方，标题改成「我的混音」。
   * persist=false 只更新内存与引擎（拖动滑块的过程中），松手时再落盘。
   */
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

  /** 混音抽屉里的「全部静音重置」。 */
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

  /** 把当前混音存为「我的配方」。免费版最多存 2 个。返回是否保存成功。 */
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
      createdAt: Date.now()
    };
    const next = this.recipes.slice();
    next.unshift(recipe);
    this.recipes = next;
    this.currentRecipeId = recipe.id;
    this.persistMix();
    this.prefs.put(KEY_RECIPES, JSON.stringify(this.recipes));
    this.prefs.flush().catch(() => {
    });
    return true;
  }

  deleteRecipe(id: string): void {
    this.recipes = this.recipes.filter((r: SleepRecipe) => r.id !== id);
    this.prefs.put(KEY_RECIPES, JSON.stringify(this.recipes));
    this.prefs.flush().catch(() => {
    });
    if (this.currentRecipeId === id) {
      this.currentRecipeId = '';
      this.persistMix();
    }
  }

  // ------------------------------------------------------------ Pro

  /** 需要但未解锁 Pro：弹出半屏预览并返回 true（调用方应就此停下）。 */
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

  async buyPro(context: common.UIAbilityContext): Promise<string> {
    const result: IapActionResult = await IapService.purchase(context, SleepStore.PRODUCT);
    if (result.success) {
      this.grantPro();
    }
    return result.message;
  }

  async restorePro(context: common.UIAbilityContext): Promise<string> {
    const result: IapActionResult = await IapService.restorePurchases(context, [SleepStore.PRODUCT]);
    if (result.success) {
      this.grantPro();
    }
    return result.message;
  }

  private grantPro(): void {
    ProLicense.grant(this.prefs, SleepStore.PRODUCT.productId);
    this.isPro = true;
    this.showProSheet = false;
    if (this.previewing) {
      this.endPreview();
    }
    ToastQueue.show('已解锁 Pro，晚安');
  }

  // ------------------------------------------------------------ Pro 声音试听

  /** 单独试听一个 Pro 声音 15 秒，结束时自动还原之前的混音与播放状态。 */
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
    const spec: MixTrackSpec = { id: def.id, path: def.file, volume: 0.8, preGain: def.preGain };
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

  /** 结束试听：把混音换回来；试听前正在播放的话继续播放。 */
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
    // 试听的 15 秒定时不是用户的睡前定时，直接作废
    this.engine.cancelTimer();
    this.engine.pause().catch(() => {
    });
  }

  // ------------------------------------------------------------ 偏好

  setFadeSeconds(seconds: number): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: seconds, pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics, breatheTone: s.breatheTone, reduceMotion: s.reduceMotion
    };
    this.persistSettings();
    // 正在播放：当前这次定时按新的渐弱时长重排，剩余时间不变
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
      fadeSeconds: s.fadeSeconds, pauseOnHeadsetDisconnect: value,
      breatheHaptics: s.breatheHaptics, breatheTone: s.breatheTone, reduceMotion: s.reduceMotion
    };
    this.persistSettings();
    this.engine.options = this.engineOptions();
  }

  setBreatheHaptics(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds, pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: value, breatheTone: s.breatheTone, reduceMotion: s.reduceMotion
    };
    this.persistSettings();
  }

  setBreatheTone(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds, pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics, breatheTone: value, reduceMotion: s.reduceMotion
    };
    this.persistSettings();
  }

  setReduceMotion(value: boolean): void {
    const s = this.settings;
    this.settings = {
      fadeSeconds: s.fadeSeconds, pauseOnHeadsetDisconnect: s.pauseOnHeadsetDisconnect,
      breatheHaptics: s.breatheHaptics, breatheTone: s.breatheTone, reduceMotion: value
    };
    this.persistSettings();
  }

  /**
   * 就寝提醒：开启时先申请通知授权，再登记系统代理提醒。
   * 返回一句结果说明；任何一步失败都会把开关拨回去。
   */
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
    return `每晚 ${hhmm(h, m)} 提醒你准备入睡`;
  }

  private async saveReminder(enabled: boolean, hour: number, minute: number): Promise<void> {
    const reminder: BedtimeReminder = { enabled: enabled, hour: hour, minute: minute };
    this.reminder = reminder;
    this.prefs.put(KEY_REMINDER, JSON.stringify(reminder));
    await this.prefs.flush().catch(() => {
    });
  }

  // ------------------------------------------------------------ 备份

  buildBackup(): BackupPayload {
    return BackupService.buildPayload(this.recipes, this.settings, this.mix, this.timerMinutes);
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

  /** merge = 保留现有配方并追加；overwrite = 整体替换（配方、偏好、当前混音、定时）。 */
  applyBackup(preview: BackupPreview, overwrite: boolean): void {
    const payload = preview.payload;
    if (overwrite) {
      this.recipes = copyRecipes(payload.recipes);
      this.settings = payload.settings;
      this.engine.options = this.engineOptions();
      this.timerMinutes = this.normalizeTimer(payload.timerMinutes);
      this.prefs.put(KEY_TIMER, this.timerMinutes);
      this.persistSettings();
      this.setMix(copyTracks(payload.mix), '');
      this.engine.cancelTimer();
    } else {
      const merged = this.recipes.slice();
      for (const r of payload.recipes) {
        if (!this.findRecipe(r.id)) {
          merged.push(r);
        }
      }
      this.recipes = merged;
    }
    this.prefs.put(KEY_RECIPES, JSON.stringify(this.recipes));
    this.prefs.flush().catch(() => {
    });
    this.refreshCard();
  }

  // ------------------------------------------------------------ 桌面卡片

  cardSnapshot(): CardSnapshot {
    const snapshot: CardSnapshot = {
      hasRecipe: this.mix.length > 0,
      name: this.recipeLabel,
      emoji: this.recipeEmoji,
      timerText: `${this.timerText(this.timerMinutes)}渐弱`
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
      transportFadeOutMs: 350
    };
  }

  private findRecipe(id: string): SleepRecipe | null {
    for (const r of this.recipes) {
      if (r.id === id) {
        return r;
      }
    }
    return null;
  }

  /** 0 = 整夜；其余只接受快捷档位里的值。 */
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

  private nowPlayingInfo(): NowPlayingInfo {
    const info: NowPlayingInfo = {
      title: this.recipeLabel,
      subtitle: `${this.mix.length} 轨混音 · ${this.timerText(this.timerMinutes)}`,
      assetId: this.currentRecipeId || 'custom',
      durationMs: this.timerMinutes * 60000
    };
    return info;
  }

  /** 换混音的统一入口：落库 + 同步引擎 + 刷新锁屏标题。 */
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
        specs.push({ id: def.id, path: def.file, volume: track.volume, preGain: def.preGain });
      }
    }
    return this.engine.setTracks(specs);
  }

  /** 一次陪伴结束：记一笔，供「睡眠记录」统计。 */
  private closeSession(): void {
    if (this.sessionStartedAt <= 0) {
      return;
    }
    const endedAt = Date.now();
    this.records.push({ startedAt: this.sessionStartedAt, endedAt: endedAt });
    // 只留最近 400 次，够统计又不让偏好文件无限长大
    if (this.records.length > AppConstants.MAX_RECORDS) {
      this.records = this.records.slice(this.records.length - AppConstants.MAX_RECORDS);
    }
    this.sessionStartedAt = 0;
    this.prefs.put(KEY_RECORDS, JSON.stringify(this.records));
    this.prefs.flush().catch(() => {
    });
    this.stats = SleepStore.computeStats(this.records, endedAt);
  }

  private persistMix(): void {
    this.prefs.put(KEY_MIX, JSON.stringify(this.mix));
    this.prefs.put(KEY_RECIPE_ID, this.currentRecipeId);
    this.prefs.flush().catch(() => {
    });
    this.refreshCard();
  }

  private persistSettings(): void {
    this.prefs.put(KEY_SETTINGS, JSON.stringify(this.settings));
    this.prefs.flush().catch(() => {
    });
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
      // 偏好损坏按空处理
    }
    return out;
  }

  private static parseSettings(raw: string): SleepSettings {
    if (!raw) {
      return defaultSettings();
    }
    try {
      const parsed = JSON.parse(raw) as SleepSettings;
      if (!parsed || typeof parsed.fadeSeconds !== 'number') {
        return defaultSettings();
      }
      const settings: SleepSettings = {
        fadeSeconds: AppConstants.FADE_SECONDS_OPTIONS.includes(parsed.fadeSeconds) ? parsed.fadeSeconds : 60,
        pauseOnHeadsetDisconnect: parsed.pauseOnHeadsetDisconnect !== false,
        breatheHaptics: parsed.breatheHaptics !== false,
        breatheTone: parsed.breatheTone !== false,
        reduceMotion: parsed.reduceMotion === true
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
        out.push({
          id: r.id, name: r.name, emoji: typeof r.emoji === 'string' ? r.emoji : '🌙',
          tracks: tracks, isBuiltIn: false, createdAt: typeof r.createdAt === 'number' ? r.createdAt : Date.now()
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
          out.push({ startedAt: r.startedAt, endedAt: r.endedAt });
        }
      }
    } catch (_e) {
      // 偏好损坏按空处理
    }
    return out;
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
      // 偏好损坏按默认处理
    }
    return defaultReminder();
  }

  /** 陪伴统计：夜晚数按日期去重；连续天数允许「今天还没睡」时从昨天起算。 */
  private static computeStats(records: SleepRecord[], now: number): SleepStats {
    const days = new Set<string>();
    let totalMs = 0;
    for (const r of records) {
      days.add(dayKey(r.startedAt));
      totalMs += Math.min(r.endedAt - r.startedAt, 14 * 3600 * 1000);
    }
    if (records.length === 0 || days.size === 0) {
      return emptyStats();
    }
    const nowDate = new Date(now);
    const monday = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
    monday.setDate(monday.getDate() - ((monday.getDay() + 6) % 7));
    const weekStart = dayKey(monday.getTime());
    let thisWeek = 0;
    for (const key of days) {
      if (key >= weekStart) {
        thisWeek += 1;
      }
    }
    const cursor = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
    if (!days.has(dayKey(cursor.getTime()))) {
      cursor.setDate(cursor.getDate() - 1);
    }
    let streak = 0;
    while (days.has(dayKey(cursor.getTime())) && streak < 3660) {
      streak += 1;
      cursor.setDate(cursor.getDate() - 1);
    }
    const stats: SleepStats = {
      nights: days.size,
      streak: streak,
      avgMinutes: Math.round(totalMs / records.length / 60000),
      thisWeek: thisWeek
    };
    return stats;
  }
}
