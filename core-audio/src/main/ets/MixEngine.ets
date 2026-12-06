import { common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AvSessionCommands, AvSessionController, NowPlayingInfo } from './AvSessionController';
import { BackgroundKeepAlive } from './BackgroundKeepAlive';
import { LoopMixer, MIX_SAMPLE_RATE, MixTrack } from './LoopMixer';
import { PcmClip, WavCodec } from './PcmWav';

const TAG = 'CozyAudio';

/** 回调模式下 1.2 秒内没等到系统要数据，就退回主动 write() 的推流模式。 */
const FLOW_CHECK_MS = 1200;
/** 推流模式每块 4096 帧 ≈ 93 ms。 */
const PUSH_FRAMES = 4096;
/** 解码后的素材缓存上限（约 20 轨 × 1~2.5 MB）。 */
const MAX_CACHE = 20;

/** 交给引擎的一轨。path 可以是 rawfile 下的相对路径，也可以是应用沙箱内的绝对路径（/ 开头）。 */
export interface MixTrackSpec {
  id: string;
  path: string;
  /** 用户音量 0..1 */
  volume: number;
  /** 素材预增益 0..1；小于等于 0 时按 1 处理 */
  preGain: number;
  /** 是否为细节/瞬态音轨（开启智能声景递减时在后半程柔和衰减 50%） */
  transient?: boolean;
}

export interface MixEngineOptions {
  /** 耳机 / 蓝牙断开时自动暂停，防止外放惊扰 */
  pauseOnHeadsetDisconnect: boolean;
  transportFadeInMs: number;
  transportFadeOutMs: number;
  /** 智能声景递减：定时后半程将细节音轨渐降 50%，保留平稳底噪 */
  smartStageFade?: boolean;
}

/** 引擎通知外界的事件；业务层据此记录入睡时长、弹提示等。 */
export interface MixEngineEvents {
  onTimerFinished: () => void;
  onInterrupted: () => void;
  onHeadsetDisconnected: () => void;
  onError: (message: string) => void;
}

/** 给界面绑定的单轨状态。 */
@ObservedV2
export class EngineTrackState {
  @Trace id: string;
  @Trace volume: number;

  constructor(id: string, volume: number) {
    this.id = id;
    this.volume = volume;
  }
}

/**
 * 多轨环境音引擎（应用级单例）。
 *
 * 数据通路：rawfile WAV → 解码重采样（缓存）→ LoopMixer 逐块混音 → 单路 AudioRenderer。
 * 只开一路音频流：音频焦点、设备切换、后台保活都只需处理一份，各轨音量与渐弱在软件里精确控制。
 *
 * 播放器实例挂在引擎上而不是页面上：退出页面、切后台、锁屏都继续放，页面只是它的一个视图。
 *
 * 状态：
 * - wantPlaying：用户想听（点击播放 / 锁屏播放键）
 * - rendering：渲染器在跑（有数据请求）；提示音单独播放时也会为 true
 * - transport：起播淡入 / 暂停淡出的 0..1 斜坡，真正停渲染器发生在它回到 0 之后
 * - 定时：timerEndAt 是墙上时钟，后台定时器被限流也不会走慢；最后 fadeMs 按等响度指数曲线衰减，-60dB 归零
 */
@ObservedV2
export class MixEngine {
  private static instance: MixEngine | null = null;

  static getInstance(): MixEngine {
    if (!MixEngine.instance) {
      MixEngine.instance = new MixEngine();
    }
    return MixEngine.instance;
  }

  private context: common.UIAbilityContext | null = null;
  private renderer: audio.AudioRenderer | null = null;
  private mixer: LoopMixer = new LoopMixer();
  private session: AvSessionController = new AvSessionController();
  private keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();
  private cache: Map<string, PcmClip> = new Map<string, PcmClip>();
  private cacheOrder: string[] = [];
  private specs: MixTrackSpec[] = [];
  private nowPlaying: NowPlayingInfo = { title: '', subtitle: '', assetId: '', durationMs: 0 };

  private wantPlaying: boolean = false;
  private rendering: boolean = false;
  private transport: number = 0;
  private interrupted: boolean = false;
  private outputWasHeadset: boolean = false;
  private cueSeq: number = 0;
  private haltScheduled: boolean = false;
  private idleStopTimer: number = -1;
  private flowCheckTimer: number = -1;
  private settleTimer: number = -1;
  private diagTimer: number = -1;
  private wakeTimers: number[] = [];
  private pushMode: boolean = false;
  private pushing: boolean = false;

  private timerActive: boolean = false;
  private timerEndAt: number = 0;
  private timerRemainingMs: number = 0;
  private timerTotalMs: number = 0;
  private timerFadeMs: number = 60000;
  private timerFinished: boolean = false;

  private callbackCount: number = 0;
  private renderMsTotal: number = 0;
  private renderMsMax: number = 0;

  options: MixEngineOptions = {
    pauseOnHeadsetDisconnect: true,
    transportFadeInMs: 600,
    transportFadeOutMs: 350
  };
  events: MixEngineEvents = {
    onTimerFinished: () => {
    },
    onInterrupted: () => {
    },
    onHeadsetDisconnected: () => {
    },
    onError: (message: string) => {
      hilog.error(0x0001, TAG, 'engine error: %{public}s', message);
    }
  };

  @Trace trackStates: EngineTrackState[] = [];
  /** 环境音正在出声 */
  @Trace isPlaying: boolean = false;
  /** 定时进入最后的渐弱段 */
  @Trace isFading: boolean = false;
  @Trace isPreparing: boolean = false;
  @Trace lastError: string = '';
  /** 诊断：系统缓冲欠载数（大于 0 说明渲染没跟上） */
  @Trace underflowCount: number = 0;
  @Trace bufferBytes: number = 0;
  @Trace flowMode: string = '';

  attach(context: common.UIAbilityContext): void {
    this.context = context;
  }

  setNowPlaying(info: NowPlayingInfo): void {
    this.nowPlaying = info;
    if (this.wantPlaying) {
      this.session.setMetadata(info).catch(() => {
      });
    }
  }

  get isTimerActive(): boolean {
    return this.timerActive;
  }

  get isTimerFinished(): boolean {
    return this.timerFinished;
  }

  get timerDurationMs(): number {
    return this.timerTotalMs;
  }

  get fadeDurationMs(): number {
    return this.timerFadeMs;
  }

  /** 轨道 ID → 对应素材路径，给界面显示用。 */
  pathOf(id: string): string {
    for (const spec of this.specs) {
      if (spec.id === id) {
        return spec.path;
      }
    }
    return '';
  }

  /** 定时剩余毫秒；暂停期间取冻结值。 */
  remainingMs(): number {
    if (!this.timerActive) {
      return 0;
    }
    if (this.wantPlaying) {
      return Math.max(0, this.timerEndAt - Date.now());
    }
    return Math.max(0, this.timerRemainingMs);
  }

  /** 已播放的毫秒数（整段定时里已经过去的时间），锁屏进度用它。 */
  elapsedMs(): number {
    if (!this.timerActive || this.timerTotalMs <= 0) {
      return 0;
    }
    return Math.max(0, this.timerTotalMs - this.remainingMs());
  }

  /**
   * 设置环境音的轨集合。与当前做差：新增的淡入、去掉的淡出后再拿掉、音量变化平滑过渡。
   * 全部素材先解码完再动混音器，避免解码途中出现半新半旧的状态。
   */
  async setTracks(specs: MixTrackSpec[]): Promise<void> {
    this.specs = specs;
    if (!this.context) {
      return;
    }
    const loaded: (PcmClip | null)[] = [];
    for (const spec of specs) {
      loaded.push(await this.loadClip(spec.path));
    }
    for (const state of this.trackStates) {
      if (!MixEngine.hasSpec(specs, state.id)) {
        this.mixer.remove(state.id, 400);
      }
    }
    const next: EngineTrackState[] = [];
    for (let i = 0; i < specs.length; i++) {
      const spec = specs[i];
      const clip = loaded[i];
      if (!clip) {
        continue;
      }
      const gain = MixEngine.gainOf(spec);
      if (this.mixer.has(spec.id)) {
        this.mixer.setVolume(spec.id, gain);
      } else {
        this.mixer.add(new MixTrack(spec.id, clip, gain, true, 700, spec.transient === true));
      }
      let state = this.findState(spec.id);
      if (!state) {
        state = new EngineTrackState(spec.id, spec.volume);
      }
      state.volume = spec.volume;
      next.push(state);
    }
    this.trackStates = next;
  }

  /** 调某一轨音量（0..1）。 */
  setTrackVolume(id: string, volume: number): void {
    for (const spec of this.specs) {
      if (spec.id === id) {
        spec.volume = volume;
      }
    }
    const state = this.findState(id);
    if (state) {
      state.volume = volume;
    }
    this.mixer.setVolume(id, MixEngine.gainOf({ id: id, path: '', volume: volume, preGain: MixEngine.preGainOf(this.specs, id) }));
  }

  /** 清空全部环境音轨（淡出后拿掉）。 */
  clearTracks(): void {
    this.specs = [];
    for (const state of this.trackStates) {
      this.mixer.remove(state.id, 400);
    }
    this.trackStates = [];
    if (!this.wantPlaying) {
      this.scheduleIdleStop();
    }
  }

  /**
   * 开始（或继续）播放。整夜模式也走这里；定时由 startTimer 另行设置。
   * 顺序：建会话 → 激活 → 申请后台长时任务 → 起渲染器。少一步都可能在锁屏后被冻结。
   */
  async play(): Promise<void> {
    if (this.wantPlaying || this.isPreparing) {
      return;
    }
    this.cancelWakeSequence();
    const context = this.context;
    if (!context || this.mixer.size() === 0) {
      return;
    }
    this.isPreparing = true;
    this.wantPlaying = true;
    this.interrupted = false;
    this.clearIdleStop();
    this.clearSettle();
    try {
      const renderer = await this.ensureRenderer();
      if (!this.wantPlaying) {
        return;
      }
      if (this.timerActive) {
        this.timerEndAt = Date.now() + this.timerRemainingMs;
        this.timerFinished = false;
      }
      await this.session.ensure(context, this.sessionCommands());
      await this.session.setMetadata(this.nowPlaying);
      await this.session.activate();
      await this.session.setPlaying(true, this.elapsedMs());
      await this.keepAlive.start(context);
      this.outputWasHeadset = this.readOutputIsHeadset();
      if (renderer.state !== audio.AudioState.STATE_RUNNING) {
        await renderer.start();
      }
      this.rendering = true;
      this.watchFlow();
      this.watchDiagnostics();
      this.isPlaying = true;
      hilog.info(0x0001, TAG, 'play: tracks=%{public}d timer=%{public}dms fade=%{public}dms',
        this.mixer.size(), this.timerTotalMs, this.timerFadeMs);
    } catch (e) {
      this.wantPlaying = false;
      this.transport = 0;
      this.lastError = MixEngine.errText(e);
      hilog.error(0x0001, TAG, 'play failed: %{public}s', this.lastError);
      this.events.onError('播放启动失败，请重试');
    } finally {
      this.isPreparing = false;
    }
  }

  /** 暂停。真正停渲染器要等淡出结束（由渲染回调触发）。 */
  async pause(): Promise<void> {
    if (!this.wantPlaying) {
      return;
    }
    this.beginPause();
  }

  /**
   * 表达「不想听了」并冻结定时。渲染回调会把走带淡出到 0 再停渲染器；
   * 但被来电强制抢占时系统已经把渲染器停了、回调不再来，所以另起一个兜底定时器收尾。
   */
  private beginPause(): void {
    this.wantPlaying = false;
    this.freezeTimer();
    this.isPlaying = false;
    this.isFading = false;
    this.clearSettle();
    this.settleTimer = setTimeout(() => {
      this.settleTimer = -1;
      if (!this.wantPlaying && !this.mixer.hasOneShot()) {
        this.halt().catch(() => {
        });
      }
    }, this.options.transportFadeOutMs + 250);
  }

  /** 启动 / 重置定时。durationMs = 0 表示整夜循环（取消定时）。 */
  startTimer(durationMs: number, fadeMs: number): void {
    this.timerTotalMs = durationMs;
    this.timerFadeMs = durationMs > 0 ? Math.min(fadeMs, Math.max(1000, durationMs * 0.5)) : fadeMs;
    this.timerRemainingMs = durationMs;
    this.timerEndAt = Date.now() + durationMs;
    this.timerActive = durationMs > 0;
    this.timerFinished = false;
    this.isFading = false;
    if (this.wantPlaying) {
      this.session.setMetadata(this.nowPlaying).catch(() => {
      });
    }
  }

  cancelTimer(): void {
    this.timerActive = false;
    this.timerFinished = false;
    this.timerRemainingMs = 0;
    this.isFading = false;
  }

  /**
   * 播一段一次性提示音（呼吸引导的节律音）。环境音在放就叠在上面，没在放则临时拉起渲染器。
   * 提示音不建会话、不申请后台任务。
   */
  async playCue(path: string, gain: number): Promise<void> {
    const context = this.context;
    if (!context) {
      return;
    }
    const clip = await this.loadClip(path);
    if (!clip) {
      return;
    }
    this.clearIdleStop();
    this.cueSeq += 1;
    this.mixer.add(new MixTrack(`cue_${this.cueSeq}`, clip, gain, false, 6));
    if (this.rendering) {
      return;
    }
    try {
      const renderer = await this.ensureRenderer();
      if (renderer.state !== audio.AudioState.STATE_RUNNING) {
        await renderer.start();
      }
      this.rendering = true;
      this.watchFlow();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'cue renderer start failed: %{public}s', MixEngine.errText(e));
    }
  }

  /**
   * 渐升轻柔唤醒钟声序列：按递增增益依次触发多声轻柔提示音，期间任意起播自动取消。
   */
  playWakeSequence(paths: string[], gains: number[], intervalMs: number): void {
    this.cancelWakeSequence();
    const count = Math.min(paths.length, gains.length);
    for (let i = 0; i < count; i++) {
      const path = paths[i];
      const gain = gains[i];
      const tid = setTimeout(() => {
        this.playCue(path, gain).catch(() => {
        });
      }, i * intervalMs);
      this.wakeTimers.push(tid);
    }
  }

  cancelWakeSequence(): void {
    for (const tid of this.wakeTimers) {
      clearTimeout(tid);
    }
    this.wakeTimers = [];
  }

  evictCache(path: string): void {
    if (this.cache.delete(path)) {
      this.cacheOrder = this.cacheOrder.filter((p: string) => p !== path);
    }
  }

  /** 应用退出时释放；播放中的状态一并清掉。 */
  async release(): Promise<void> {
    this.cancelWakeSequence();
    this.wantPlaying = false;
    this.pushing = false;
    this.rendering = false;
    this.isPlaying = false;
    this.transport = 0;
    this.clearIdleStop();
    this.clearFlowCheck();
    this.clearSettle();
    this.stopWatchDiagnostics();
    const renderer = this.renderer;
    this.renderer = null;
    if (renderer) {
      try {
        await renderer.release();
      } catch (_e) {
        // 进程即将退出
      }
    }
    if (this.context) {
      await this.keepAlive.stop(this.context);
    }
    await this.session.destroy();
  }

  /** 给「关于」页连点版本号用的诊断信息。 */
  diagnostics(): string {
    const lines: string[] = [
      `renderer=${this.renderer ? this.renderer.state : 'none'} flow=${this.flowMode}`,
      `buffer=${this.bufferBytes}B rate=${MIX_SAMPLE_RATE} callbacks=${this.callbackCount}`,
      `render avg=${(this.renderMsTotal / Math.max(1, this.callbackCount)).toFixed(2)}ms max=${this.renderMsMax.toFixed(2)}ms`,
      `underflow=${this.underflowCount} cache=${this.cache.size} tracks=${this.mixer.size()}`,
      `wantPlaying=${this.wantPlaying} rendering=${this.rendering} transport=${this.transport.toFixed(2)}`,
      `timer active=${this.timerActive} total=${this.timerTotalMs} fade=${this.timerFadeMs} remaining=${this.remainingMs()}`,
      `background=${this.keepAlive.isRunning} session=${this.session.isCreated}`
    ];
    if (this.lastError) {
      lines.push(`lastError=${this.lastError}`);
    }
    return lines.join('\n');
  }

  // ---------------------------------------------------------------- 内部

  private async ensureRenderer(): Promise<audio.AudioRenderer> {
    if (this.renderer) {
      return this.renderer;
    }
    // 极少数设备（部分智慧屏 / 轻量系统）没有音频渲染能力
    if (!canIUse('SystemCapability.Multimedia.Audio.Renderer')) {
      throw new Error('audio renderer not supported on this device');
    }
    const options: audio.AudioRendererOptions = {
      streamInfo: {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_44100,
        channels: audio.AudioChannel.CHANNEL_2,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      },
      rendererInfo: {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0
      }
    };
    const renderer = await audio.createAudioRenderer(options);
    // 官方推荐的回调写入：系统要数据时把缓冲区递过来，填满即排队播放。
    // 回调里只能写数据，不能调用任何 AudioRenderer 接口。
    renderer.on('writeData', (data: ArrayBuffer) => {
      this.onWriteData(data);
    });
    renderer.on('audioInterrupt', (event: audio.InterruptEvent) => {
      this.onInterrupt(event);
    });
    renderer.on('outputDeviceChange', (descriptors: audio.AudioDeviceDescriptors) => {
      this.onOutputDevice(descriptors);
    });
    try {
      this.bufferBytes = await renderer.getBufferSize();
    } catch (_e) {
      // 非关键信息
    }
    this.renderer = renderer;
    this.callbackCount = 0;
    this.renderMsTotal = 0;
    this.renderMsMax = 0;
    hilog.info(0x0001, TAG, 'renderer created, buffer=%{public}dB', this.bufferBytes);
    return renderer;
  }

  private onWriteData(data: ArrayBuffer): void {
    const frames = data.byteLength >> 2;
    if (frames <= 0) {
      return;
    }
    if (this.pushMode) {
      // 已退到推流模式：这块填静音交还，避免和推流的数据交错
      new Int16Array(data).fill(0);
      return;
    }
    const started = Date.now();
    this.renderInto(new Int16Array(data), frames);
    this.noteRender(Date.now() - started);
  }

  /** 回调模式迟迟不来数据请求时，退回主动 write()。 */
  private async pushLoop(): Promise<void> {
    if (this.pushing) {
      return;
    }
    this.pushing = true;
    this.flowMode = 'push';
    const chunk = new Int16Array(PUSH_FRAMES * 2);
    const buffer = chunk.buffer as ArrayBuffer;
    hilog.warn(0x0001, TAG, 'writeData not delivered, fall back to push mode');
    while (this.pushing && this.rendering && this.renderer) {
      const renderer = this.renderer;
      if (renderer.state !== audio.AudioState.STATE_RUNNING) {
        break;
      }
      const started = Date.now();
      this.renderInto(chunk, PUSH_FRAMES);
      this.noteRender(Date.now() - started);
      try {
        await renderer.write(buffer);
      } catch (e) {
        hilog.warn(0x0001, TAG, 'push write failed: %{public}s', MixEngine.errText(e));
        break;
      }
    }
    this.pushing = false;
  }

  /**
   * 混出一块并推进所有状态机。时间一律取墙上时钟：
   * 后台 / 锁屏时系统会限流定时器，但音频回调照常来，倒计时因此不会走慢。
   */
  private renderInto(out: Int16Array, frames: number): void {
    const now = Date.now();
    const chunkMs = frames / MIX_SAMPLE_RATE * 1000;
    // 1) 走带淡入淡出
    const goal = this.wantPlaying ? 1 : 0;
    const span = goal > this.transport ? this.options.transportFadeInMs : this.options.transportFadeOutMs;
    const step = chunkMs / Math.max(1, span);
    if (this.transport < goal) {
      this.transport = Math.min(goal, this.transport + step);
    } else if (this.transport > goal) {
      this.transport = Math.max(goal, this.transport - step);
    }
    // 2) 定时渐弱：最后 fadeMs 按等响度指数曲线衰减（10^(-3(1-left))，-60dB 归零）
    let level = this.transport;
    let transientScale = 1;
    if (this.timerActive && this.wantPlaying) {
      const remaining = this.timerEndAt - now;
      if (remaining <= 0) {
        level = 0;
        this.scheduleTimerFinished();
      } else if (remaining < this.timerFadeMs) {
        const left = remaining / this.timerFadeMs;
        level = Math.min(level, Math.pow(10, -3 * (1 - left)));
        this.setFading(true);
      } else {
        this.setFading(false);
      }
      if (this.options.smartStageFade && this.timerTotalMs > 0 && remaining > 0) {
        const progress = 1 - Math.max(0, Math.min(1, remaining / this.timerTotalMs));
        if (progress > 0.5) {
          const k = Math.min(1, (progress - 0.5) / 0.35);
          transientScale = 1 - 0.5 * k;
        }
      }
    }
    this.mixer.setTransientScale(transientScale, chunkMs);
    this.mixer.setMaster(level, chunkMs);
    this.mixer.render(out, frames, chunkMs);
    const done = this.mixer.collectFinished();
    for (const t of done) {
      if (!t.loop) {
        hilog.debug(0x0001, TAG, 'one-shot finished: %{public}s', t.id);
      }
    }
    if (this.transport <= 0 && !this.wantPlaying && !this.mixer.hasOneShot()) {
      this.scheduleHalt();
    } else if (this.mixer.size() === 0 && !this.wantPlaying) {
      this.scheduleIdleStop();
    }
  }

  private setFading(value: boolean): void {
    if (this.isFading !== value) {
      this.isFading = value;
    }
  }

  /** 渲染器停掉并让出媒体中心与后台任务。定时结束、用户暂停、被抢占都走这里。 */
  private async halt(): Promise<void> {
    this.haltScheduled = false;
    this.rendering = false;
    this.pushing = false;
    this.isPlaying = false;
    this.transport = 0;
    const renderer = this.renderer;
    if (renderer && renderer.state === audio.AudioState.STATE_RUNNING) {
      try {
        await renderer.pause();
      } catch (e) {
        hilog.warn(0x0001, TAG, 'renderer pause failed: %{public}s', MixEngine.errText(e));
      }
    }
    this.clearFlowCheck();
    this.stopWatchDiagnostics();
    if (this.context) {
      await this.keepAlive.stop(this.context);
    }
    await this.session.setPlaying(false, this.elapsedMs());
    await this.session.deactivate();
  }

  /** 只有提示音、环境音已停：渲染器空转一会儿后停下，省电。 */
  private scheduleIdleStop(): void {
    if (this.idleStopTimer >= 0) {
      return;
    }
    this.idleStopTimer = setTimeout(() => {
      this.idleStopTimer = -1;
      if (!this.wantPlaying && this.mixer.size() === 0 && !this.mixer.hasOneShot()) {
        this.halt().catch(() => {
        });
      }
    }, 600);
  }

  private scheduleHalt(): void {
    if (this.haltScheduled) {
      return;
    }
    this.haltScheduled = true;
    setTimeout(() => {
      if (!this.wantPlaying) {
        this.halt().catch(() => {
        });
      } else {
        this.haltScheduled = false;
      }
    }, 0);
  }

  private scheduleTimerFinished(): void {
    if (this.timerFinished) {
      return;
    }
    this.timerFinished = true;
    this.wantPlaying = false;
    this.isFading = false;
    hilog.info(0x0001, TAG, 'timer finished after %{public}dms', this.timerTotalMs);
    // 渲染回调之外执行：先停渲染器 / 注销后台任务与会话，再通知业务层
    setTimeout(() => {
      this.halt().then(() => this.events.onTimerFinished())
        .catch(() => this.events.onTimerFinished());
    }, 20);
  }

  private freezeTimer(): void {
    if (!this.timerActive) {
      return;
    }
    this.timerRemainingMs = Math.max(0, this.timerEndAt - Date.now());
  }

  private onInterrupt(event: audio.InterruptEvent): void {
    const hint = event.hintType;
    if (hint === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      // 来电 / 其它应用抢占：先让出，对方释放后系统会回 RESUME
      this.interrupted = true;
      this.beginPause();
      hilog.info(0x0001, TAG, 'interrupted -> pause');
      this.events.onInterrupted();
    } else if (hint === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      this.interrupted = false;
      this.beginPause();
    } else if (hint === audio.InterruptHint.INTERRUPT_HINT_RESUME && this.interrupted) {
      this.interrupted = false;
      hilog.info(0x0001, TAG, 'interrupt released -> resume');
      this.play().catch(() => {
      });
    }
  }

  private onOutputDevice(descriptors: audio.AudioDeviceDescriptors): void {
    const headset = MixEngine.anyHeadset(descriptors);
    const wasHeadset = this.outputWasHeadset;
    this.outputWasHeadset = headset;
    hilog.info(0x0001, TAG, 'output device changed headset %{public}s -> %{public}s',
      `${wasHeadset}`, `${headset}`);
    // 耳机拔出 / 蓝牙断开后声音会自动切到外放，睡着时容易惊到自己或家人：直接暂停
    if (wasHeadset && !headset && this.options.pauseOnHeadsetDisconnect && this.wantPlaying) {
      this.events.onHeadsetDisconnected();
      this.pause().catch(() => {
      });
    }
  }

  private readOutputIsHeadset(): boolean {
    if (!this.renderer) {
      return false;
    }
    try {
      return MixEngine.anyHeadset(this.renderer.getCurrentOutputDevicesSync());
    } catch (_e) {
      return false;
    }
  }

  private sessionCommands(): AvSessionCommands {
    return {
      onPlay: () => {
        this.play().catch(() => {
        });
      },
      onPause: () => {
        this.pause().catch(() => {
        });
      },
      onStop: () => {
        this.cancelTimer();
        this.pause().catch(() => {
        });
      }
    };
  }

  private watchFlow(): void {
    this.clearFlowCheck();
    if (this.pushMode) {
      this.flowMode = 'push';
      this.pushLoop().catch(() => {
      });
      return;
    }
    this.flowMode = 'callback';
    const base = this.callbackCount;
    this.flowCheckTimer = setTimeout(() => {
      this.flowCheckTimer = -1;
      if (this.rendering && this.callbackCount === base) {
        this.pushMode = true;
        this.flowMode = 'push';
        this.pushLoop().catch(() => {
        });
      }
    }, FLOW_CHECK_MS);
  }

  private watchDiagnostics(): void {
    this.stopWatchDiagnostics();
    this.diagTimer = setInterval(() => {
      if (!this.renderer) {
        return;
      }
      try {
        this.underflowCount = this.renderer.getUnderflowCountSync();
      } catch (_e) {
        // 个别设备不支持
      }
    }, 10000);
  }

  private stopWatchDiagnostics(): void {
    if (this.diagTimer >= 0) {
      clearInterval(this.diagTimer);
      this.diagTimer = -1;
    }
  }

  private noteRender(ms: number): void {
    this.callbackCount += 1;
    this.renderMsTotal += ms;
    if (ms > this.renderMsMax) {
      this.renderMsMax = ms;
    }
    // 每 300 块打一次运行状况，真机验收时看渲染有没有跟上
    if (this.callbackCount % 300 === 0) {
      hilog.info(0x0001, TAG, 'flow=%{public}s blocks=%{public}d avg=%{public}sms max=%{public}sms transport=%{public}s',
        this.flowMode, this.callbackCount, (this.renderMsTotal / this.callbackCount).toFixed(2),
        this.renderMsMax.toFixed(2), this.transport.toFixed(2));
    }
  }

  private clearFlowCheck(): void {
    if (this.flowCheckTimer >= 0) {
      clearTimeout(this.flowCheckTimer);
      this.flowCheckTimer = -1;
    }
  }

  private clearSettle(): void {
    if (this.settleTimer >= 0) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
  }

  private clearIdleStop(): void {
    if (this.idleStopTimer >= 0) {
      clearTimeout(this.idleStopTimer);
      this.idleStopTimer = -1;
    }
  }

  private findState(id: string): EngineTrackState | null {
    for (const state of this.trackStates) {
      if (state.id === id) {
        return state;
      }
    }
    return null;
  }

  private async loadClip(path: string): Promise<PcmClip | null> {
    const hit = this.cache.get(path);
    if (hit) {
      return hit;
    }
    const context = this.context;
    if (!context) {
      return null;
    }
    try {
      let bytes: Uint8Array;
      if (path.startsWith('/')) {
        const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
        try {
          const size = fs.statSync(file.fd).size;
          const buffer = new ArrayBuffer(size);
          const read = fs.readSync(file.fd, buffer);
          bytes = new Uint8Array(buffer, 0, read);
        } finally {
          fs.closeSync(file);
        }
      } else {
        bytes = await context.resourceManager.getRawFileContent(path);
      }
      const clip = WavCodec.decode(bytes, MIX_SAMPLE_RATE);
      this.cache.set(path, clip);
      this.cacheOrder.push(path);
      while (this.cacheOrder.length > MAX_CACHE) {
        const oldest = this.cacheOrder.shift();
        if (oldest !== undefined) {
          this.cache.delete(oldest);
        }
      }
      return clip;
    } catch (e) {
      this.lastError = `load ${path}: ${MixEngine.errText(e)}`;
      hilog.error(0x0001, TAG, 'load clip failed %{public}s', this.lastError);
      return null;
    }
  }

  private static gainOf(spec: MixTrackSpec): number {
    const pre = spec.preGain > 0 ? spec.preGain : 1;
    return Math.max(0, Math.min(1, spec.volume * pre));
  }

  private static preGainOf(specs: MixTrackSpec[], id: string): number {
    for (const spec of specs) {
      if (spec.id === id) {
        return spec.preGain;
      }
    }
    return 1;
  }

  private static hasSpec(specs: MixTrackSpec[], id: string): boolean {
    for (const spec of specs) {
      if (spec.id === id) {
        return true;
      }
    }
    return false;
  }

  private static anyHeadset(list: audio.AudioDeviceDescriptors): boolean {
    for (const device of list) {
      if (MixEngine.isHeadset(device.deviceType)) {
        return true;
      }
    }
    return false;
  }

  private static isHeadset(type: audio.DeviceType): boolean {
    return type === audio.DeviceType.WIRED_HEADSET || type === audio.DeviceType.WIRED_HEADPHONES
      || type === audio.DeviceType.BLUETOOTH_SCO || type === audio.DeviceType.BLUETOOTH_A2DP
      || type === audio.DeviceType.USB_HEADSET || type === audio.DeviceType.HEARING_AID
      || type === audio.DeviceType.NEARLINK;
  }

  private static errText(e: Object): string {
    if (e instanceof Error) {
      return e.message;
    }
    const biz = e as BusinessError;
    if (biz && biz.code !== undefined) {
      return `${biz.code}: ${biz.message ?? ''}`;
    }
    return JSON.stringify(e);
  }
}
