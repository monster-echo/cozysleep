import { formBindingData, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FormBridge, FormSnapshotStore } from 'core-widget';
import { PrefsStore } from 'core-storage';
import { CardSnapshot } from '../common/Types';

const TAG = 'CozyCard';

/** 注入卡片页面的数据：全部是基础类型，卡片侧用 @LocalStorageProp 逐个接收。 */
export interface CardPayload {
  hasRecipe: boolean;
  name: string;
  emoji: string;
  timerText: string;
}

/**
 * 桌面「一键入睡」卡片的数据同步。
 * 主进程把当前配方写成快照放进 Preferences，并推给桌面上所有卡片；卡片进程只读快照。
 * 卡片由用户在桌面长按图标 → 服务卡片里添加（系统不再允许应用代为添加）。
 */
export class CardService {
  static emptySnapshot(): CardSnapshot {
    const snapshot: CardSnapshot = { hasRecipe: false, name: '雷雨夜', emoji: '☔', timerText: '30 分钟渐弱' };
    return snapshot;
  }

  static toPayload(snapshot: CardSnapshot): CardPayload {
    const payload: CardPayload = {
      hasRecipe: snapshot.hasRecipe,
      name: snapshot.name,
      emoji: snapshot.emoji,
      timerText: snapshot.timerText
    };
    return payload;
  }

  /** 卡片进程：读快照。从未写入过时给一个可用的默认配方，卡片不至于空白。 */
  static read(prefs: PrefsStore): CardSnapshot {
    const json = FormSnapshotStore.readSnapshot(prefs);
    if (!json) {
      return CardService.emptySnapshot();
    }
    try {
      const parsed = JSON.parse(json) as CardSnapshot;
      if (!parsed || typeof parsed.name !== 'string') {
        return CardService.emptySnapshot();
      }
      const snapshot: CardSnapshot = {
        hasRecipe: parsed.hasRecipe === true,
        name: parsed.name || '雷雨夜',
        emoji: typeof parsed.emoji === 'string' ? parsed.emoji : '☔',
        timerText: typeof parsed.timerText === 'string' ? parsed.timerText : '30 分钟渐弱'
      };
      return snapshot;
    } catch (_e) {
      return CardService.emptySnapshot();
    }
  }

  /** 主进程：写快照并刷新桌面上已有的卡片。任何一步失败都不影响主流程。 */
  static publish(prefs: PrefsStore, snapshot: CardSnapshot): void {
    try {
      FormSnapshotStore.saveSnapshot(prefs, JSON.stringify(snapshot));
      prefs.flush().catch(() => {
      });
      FormBridge.updateAll(prefs, CardService.toPayload(snapshot));
    } catch (e) {
      hilog.warn(0x0001, TAG, 'publish snapshot failed: %{public}s', JSON.stringify(e));
    }
  }

  /** 卡片进程：记下新添加的卡片 ID，之后主进程刷新时才知道推给谁。 */
  static trackForm(prefs: PrefsStore, formId: string): void {
    if (formId) {
      FormSnapshotStore.addFormId(prefs, formId);
      prefs.flush().catch(() => {
      });
    }
  }

  static forgetForm(prefs: PrefsStore, formId: string): void {
    if (formId) {
      FormSnapshotStore.removeFormId(prefs, formId);
      prefs.flush().catch(() => {
      });
    }
  }
}
