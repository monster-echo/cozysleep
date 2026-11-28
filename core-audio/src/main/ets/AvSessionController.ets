import { common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'CozyAvSession';

/** 控制中心 / 锁屏 / 耳机线上显示的「正在播放」。 */
export interface NowPlayingInfo {
  title: string;
  subtitle: string;
  assetId: string;
  /** 定时总时长（毫秒）；0 表示整夜循环、不显示进度 */
  durationMs: number;
}

export interface AvSessionCommands {
  onPlay: () => void;
  onPause: () => void;
  onStop: () => void;
}

/**
 * AVSession 播控（类型 audio）。
 *
 * 踩过的坑（来自棱镜播放器）：
 * - 命令回调只在 createAVSession 之后挂一次，之后只换 commands；每首歌重挂会叠出多个回调；
 * - 上一首 / 下一首 / 停止在部分设备上注册会抛错，要单独吞掉，不能影响播放暂停。
 */
export class AvSessionController {
  private session: avSession.AVSession | null = null;
  private commands: AvSessionCommands | null = null;
  private launchReady: boolean = false;

  get isCreated(): boolean {
    return this.session !== null;
  }

  /** 创建（或复用）会话并挂上命令回调。 */
  async ensure(context: common.UIAbilityContext, commands: AvSessionCommands): Promise<void> {
    this.commands = commands;
    if (this.session) {
      return;
    }
    try {
      const session = await avSession.createAVSession(context, 'CozySleepSession', 'audio');
      session.on('play', () => {
        if (this.commands) {
          this.commands.onPlay();
        }
      });
      session.on('pause', () => {
        if (this.commands) {
          this.commands.onPause();
        }
      });
      try {
        session.on('stop', () => {
          if (this.commands) {
            this.commands.onStop();
          }
        });
      } catch (_e) {
        // 设备不支持 stop 命令：媒体卡片只显示播放 / 暂停
      }
      this.session = session;
      await this.attachLaunch(context);
      hilog.info(0x0001, TAG, 'session created');
    } catch (e) {
      hilog.warn(0x0001, TAG, 'createAVSession failed: %{public}s', AvSessionController.errText(e));
    }
  }

  async setMetadata(info: NowPlayingInfo): Promise<void> {
    if (!this.session) {
      return;
    }
    const metadata: avSession.AVMetadata = {
      assetId: info.assetId,
      title: info.title,
      subtitle: info.subtitle,
      artist: '治愈睡眠',
      duration: info.durationMs
    };
    try {
      await this.session.setAVMetadata(metadata);
    } catch (e) {
      hilog.warn(0x0001, TAG, 'setAVMetadata failed: %{public}s', AvSessionController.errText(e));
    }
  }

  /** 上报播放状态；elapsedMs 是已播放时长，系统据此在锁屏上推进进度。 */
  async setPlaying(playing: boolean, elapsedMs: number): Promise<void> {
    if (!this.session) {
      return;
    }
    const state: avSession.AVPlaybackState = {
      state: playing
        ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
        : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
      position: {
        elapsedTime: Math.max(0, elapsedMs),
        updateTime: Date.now()
      },
      speed: 1.0,
      loopMode: avSession.LoopMode.LOOP_MODE_SEQUENCE
    };
    try {
      await this.session.setAVPlaybackState(state);
    } catch (e) {
      hilog.warn(0x0001, TAG, 'setAVPlaybackState failed: %{public}s', AvSessionController.errText(e));
    }
  }

  async activate(): Promise<void> {
    if (!this.session) {
      return;
    }
    try {
      await this.session.activate();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'activate failed: %{public}s', AvSessionController.errText(e));
    }
  }

  /** 停止播放后让出媒体中心：会话失效，不再占着锁屏 / 控制中心的播控位。 */
  async deactivate(): Promise<void> {
    if (!this.session) {
      return;
    }
    try {
      await this.session.deactivate();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'deactivate failed: %{public}s', AvSessionController.errText(e));
    }
  }

  async destroy(): Promise<void> {
    if (!this.session) {
      return;
    }
    try {
      await this.session.destroy();
    } catch (_e) {
      // 进程即将退出，忽略
    }
    this.session = null;
    this.launchReady = false;
  }

  /** 点媒体卡片回到 App；只挂一次。 */
  private async attachLaunch(context: common.UIAbilityContext): Promise<void> {
    if (this.launchReady || !this.session) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: context.abilityInfo.bundleName,
          abilityName: context.abilityInfo.name
        }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 100,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await this.session.setLaunchAbility(agent);
      this.launchReady = true;
    } catch (e) {
      // 仍能控制播放，只是点击卡片不跳转
      hilog.warn(0x0001, TAG, 'setLaunchAbility failed: %{public}s', AvSessionController.errText(e));
    }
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
