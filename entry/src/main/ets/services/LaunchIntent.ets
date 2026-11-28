import { Want } from '@kit.AbilityKit';

/**
 * 外部唤起意图的中转：桌面卡片、就寝提醒通知都带 menuCode 启动 EntryAbility，
 * 这里先暂存，等首页挂载后再执行（onCreate 早于页面 aboutToAppear）。
 */
export class LaunchIntent {
  /** 一键入睡（桌面卡片） */
  static readonly SLEEP_NOW: string = 'sleepNow';
  /** 就寝提醒 */
  static readonly BEDTIME: string = 'bedtime';

  private static pending: string = '';

  /** EntryAbility.onCreate / onNewWant 里调用。 */
  static read(want: Want): void {
    if (!want.parameters) {
      return;
    }
    const raw: Object | undefined = want.parameters['menuCode'];
    let code = '';
    if (typeof raw === 'string') {
      code = raw;
    } else if (typeof raw === 'number') {
      code = `${raw}`;
    }
    if (code) {
      LaunchIntent.pending = code;
    }
  }

  /** 首页取走并清空。 */
  static take(): string {
    const code = LaunchIntent.pending;
    LaunchIntent.pending = '';
    return code;
  }
}
