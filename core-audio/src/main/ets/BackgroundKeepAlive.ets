import { common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'CozyKeepAlive';

/**
 * 后台长时任务（AUDIO_PLAYBACK）。
 *
 * 必须先建好 AVSession 再申请（系统以「有活跃媒体会话」为发放条件）；
 * 定时渐弱结束、用户暂停后立刻注销，不整夜空耗电。
 * module.json5 需要同时声明 backgroundModes: ["audioPlayback"] 与 KEEP_BACKGROUND_RUNNING 权限。
 */
export class BackgroundKeepAlive {
  private running: boolean = false;

  get isRunning(): boolean {
    return this.running;
  }

  async start(context: common.UIAbilityContext): Promise<void> {
    if (this.running) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: context.abilityInfo.bundleName,
          abilityName: context.abilityInfo.name
        }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        context,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent
      );
      this.running = true;
      hilog.info(0x0001, TAG, 'background task started');
    } catch (e) {
      hilog.warn(0x0001, TAG, 'startBackgroundRunning failed: %{public}s', BackgroundKeepAlive.errText(e));
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.running) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      hilog.info(0x0001, TAG, 'background task stopped');
    } catch (e) {
      hilog.warn(0x0001, TAG, 'stopBackgroundRunning failed: %{public}s', BackgroundKeepAlive.errText(e));
    }
    this.running = false;
  }

  private static errText(e: Object): string {
    const biz = e as BusinessError;
    if (biz && biz.code !== undefined) {
      return `${biz.code}: ${biz.message ?? ''}`;
    }
    return JSON.stringify(e);
  }
}
