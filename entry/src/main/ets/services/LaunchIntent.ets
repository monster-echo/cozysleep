import { Want } from '@kit.AbilityKit';

export interface PendingLaunchIntent {
  code: string;
  recipeId: string;
}

/**
 * 外部唤起意图的中转：桌面卡片（1×2 / 2×2 / 2×4）、桌面长按快捷入口（shortcuts）、
 * 就寝提醒通知都带 menuCode / recipeId 启动 EntryAbility，
 * 这里先暂存，等首页挂载或热唤醒时执行。
 */
export class LaunchIntent {
  /** 一键入睡（桌面卡片 & 桌面快捷方式） */
  static readonly SLEEP_NOW: string = 'sleepNow';
  /** 指定配方入睡（2×4 桌面卡片快捷按钮） */
  static readonly SLEEP_RECIPE: string = 'sleepRecipe';
  /** 午间小憩 20 分钟（桌面长按快捷方式） */
  static readonly NAP_20: string = 'nap20';
  /** 4-7-8 助眠呼吸（桌面长按快捷方式） */
  static readonly BREATHE: string = 'breathe';
  /** 就寝提醒 */
  static readonly BEDTIME: string = 'bedtime';

  private static pendingCode: string = '';
  private static pendingRecipeId: string = '';

  /** EntryAbility.onCreate / onNewWant 里调用。 */
  static read(want: Want): void {
    if (!want.parameters) {
      return;
    }
    const rawCode: Object | undefined = want.parameters['menuCode'];
    let code = '';
    if (typeof rawCode === 'string') {
      code = rawCode;
    } else if (typeof rawCode === 'number') {
      code = `${rawCode}`;
    }
    const rawRecipe: Object | undefined = want.parameters['recipeId'];
    let recipeId = '';
    if (typeof rawRecipe === 'string') {
      recipeId = rawRecipe;
    }
    if (code || recipeId) {
      LaunchIntent.pendingCode = code || LaunchIntent.SLEEP_RECIPE;
      LaunchIntent.pendingRecipeId = recipeId;
    }
  }

  /** 取走并清空待处理意图。 */
  static take(): PendingLaunchIntent {
    const out: PendingLaunchIntent = {
      code: LaunchIntent.pendingCode,
      recipeId: LaunchIntent.pendingRecipeId
    };
    LaunchIntent.pendingCode = '';
    LaunchIntent.pendingRecipeId = '';
    return out;
  }
}
