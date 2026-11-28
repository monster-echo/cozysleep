import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { LaunchIntent } from './LaunchIntent';

const TAG = 'CozyReminder';
const SLOT_ID: number = 1001;

/**
 * 就寝轻提醒：系统代理提醒（离线可用，应用不运行也会按时弹）。
 * 只保留一条（每天固定时刻），登记新的之前先取消旧的。
 */
export class ReminderService {
  static async isNotificationEnabled(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch (_e) {
      return false;
    }
  }

  /** 首次开启提醒时弹系统授权框。用户拒绝返回 false，不打断设置流程。 */
  static async requestEnable(context: common.UIAbilityContext): Promise<boolean> {
    if (await ReminderService.isNotificationEnabled()) {
      return true;
    }
    try {
      await notificationManager.requestEnableNotification(context);
    } catch (e) {
      hilog.info(0x0001, TAG, 'notification not enabled: %{public}s', JSON.stringify(e));
    }
    return ReminderService.isNotificationEnabled();
  }

  private static async ensureSlot(): Promise<void> {
    // API 26 的 NotificationSlot：类型用 notificationType，没有 id / name 字段
    const slot: notificationManager.NotificationSlot = {
      notificationType: notificationManager.SlotType.SERVICE_INFORMATION,
      level: notificationManager.SlotLevel.LEVEL_DEFAULT,
      desc: '每晚提醒你放下手机准备入睡'
    };
    try {
      await reminderAgentManager.addNotificationSlot(slot);
    } catch (e) {
      // 已经添加过会报错，忽略
      hilog.debug(0x0001, TAG, 'addNotificationSlot: %{public}s', JSON.stringify(e));
    }
  }

  /** 登记每天 hour:minute 的提醒，返回新的 reminderId（失败返回 0）。 */
  static async schedule(context: common.UIAbilityContext, previousId: number, hour: number,
    minute: number): Promise<number> {
    await ReminderService.cancel(context, previousId);
    if (!(await ReminderService.isNotificationEnabled())) {
      return 0;
    }
    await ReminderService.ensureSlot();
    const request: reminderAgentManager.ReminderRequestAlarm = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
      hour: Math.max(0, Math.min(23, hour)),
      minute: Math.max(0, Math.min(59, minute)),
      daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
      title: '该准备入睡了',
      content: '放下手机，让治愈睡眠陪你慢慢睡着',
      expiredContent: '晚安，好梦',
      notificationId: SLOT_ID,
      slotType: notificationManager.SlotType.SERVICE_INFORMATION,
      tapDismissed: true,
      actionButton: [{
        title: '知道了',
        type: reminderAgentManager.ActionButtonType.ACTION_BUTTON_TYPE_CLOSE
      }],
      wantAgent: {
        pkgName: AppConstants.BUNDLE_NAME,
        abilityName: 'EntryAbility',
        parameters: { menuCode: LaunchIntent.BEDTIME }
      }
    };
    try {
      const id = await reminderAgentManager.publishReminder(request);
      const hh: string = `${hour}`.padStart(2, '0');
      const mm: string = `${minute}`.padStart(2, '0');
      hilog.info(0x0001, TAG, 'bedtime reminder published id=%{public}d at %{public}s:%{public}s', id, hh, mm);
      return id;
    } catch (e) {
      const code: number | undefined = (e as BusinessError)?.code;
      hilog.warn(0x0001, TAG, 'publishReminder failed code=%{public}d', code ?? 0);
      return 0;
    }
  }

  static async cancel(context: common.UIAbilityContext, reminderId: number): Promise<void> {
    if (reminderId <= 0) {
      return;
    }
    try {
      await reminderAgentManager.cancelReminder(reminderId);
    } catch (e) {
      hilog.debug(0x0001, TAG, 'cancelReminder: %{public}s', JSON.stringify(e));
    }
  }
}
