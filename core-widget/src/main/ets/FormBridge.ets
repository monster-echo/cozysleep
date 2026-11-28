import { formBindingData, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PrefsStore } from 'core-storage';
import { FormSnapshotStore } from './FormSnapshotStore';

/** 桌面卡片刷新：把「更新哪些卡片」的簿记从业务代码里收走。
 *
 * 这里没有「添加到桌面」：API 26 的 formProvider 已不再提供 requestPublishForm，第三方应用不能替用户添加卡片，
 * 只能在设置页引导用户长按桌面图标 → 服务卡片。 */
export class FormBridge {
  /** 向所有已添加的卡片推送新数据。失败只记日志，不打断业务流程。 */
  static updateAll(prefs: PrefsStore, data: object): void {
    const binding = formBindingData.createFormBindingData(data);
    for (const formId of FormSnapshotStore.formIds(prefs)) {
      try {
        formProvider.updateForm(formId, binding).catch((e: Error) => {
          hilog.warn(0x0001, 'CoreWidget', 'updateForm failed %{public}s', e.message);
        });
      } catch (e) {
        hilog.warn(0x0001, 'CoreWidget', 'updateForm threw %{public}s', JSON.stringify(e));
      }
    }
  }
}
