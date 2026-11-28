import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PrefsStore } from 'core-storage';
import { AppConstants } from '../common/Constants';
import { CardService } from '../services/CardService';

const TAG = 'CozyForm';

/**
 * 「一键入睡」卡片的数据提供方。
 * 只读 Preferences 里的快照，不碰音频、不联网：卡片代码跑在独立进程，
 * 任何一次 onAddForm 卡住都会让桌面留白。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  private prefs(): PrefsStore {
    const prefs = new PrefsStore(AppConstants.PREFS_NAME);
    prefs.openSync(this.context);
    return prefs;
  }

  private formIdOf(want: Want): string {
    const raw: Object | undefined = want.parameters
      ? want.parameters[formInfo.FormParam.IDENTITY_KEY] : undefined;
    return typeof raw === 'string' ? raw : '';
  }

  private binding(prefs: PrefsStore): formBindingData.FormBindingData {
    return formBindingData.createFormBindingData(CardService.toPayload(CardService.read(prefs)));
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    const prefs = this.prefs();
    CardService.trackForm(prefs, this.formIdOf(want));
    return this.binding(prefs);
  }

  onUpdateForm(formId: string): void {
    try {
      formProvider.updateForm(formId, this.binding(this.prefs())).catch((e: Error) => {
        hilog.warn(0x0001, TAG, 'updateForm failed: %{public}s', e.message);
      });
    } catch (e) {
      hilog.warn(0x0001, TAG, 'updateForm threw: %{public}s', (e as BusinessError).message ?? '');
    }
  }

  onRemoveForm(formId: string): void {
    CardService.forgetForm(this.prefs(), formId);
  }
}
