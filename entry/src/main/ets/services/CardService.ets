import { hilog } from '@kit.PerformanceAnalysisKit';
import { FormBridge, FormSnapshotStore } from 'core-widget';
import { PrefsStore } from 'core-storage';
import { CardRecipeSlot, CardSnapshot } from '../common/Types';

const TAG = 'CozyCard';

/** 注入卡片页面的数据：全部是基础类型，卡片侧用 @LocalStorageProp 逐个接收。 */
export interface CardPayload {
  hasRecipe: boolean;
  name: string;
  emoji: string;
  timerText: string;
  streak: number;
  bedtimeText: string;
  slot1Id: string;
  slot1Name: string;
  slot1Emoji: string;
  slot2Id: string;
  slot2Name: string;
  slot2Emoji: string;
  slot3Id: string;
  slot3Name: string;
  slot3Emoji: string;
}

const DEFAULT_SLOTS: CardRecipeSlot[] = [
  { id: 'storm_night', name: '雷雨夜', emoji: '☔' },
  { id: 'seaside', name: '海边露营', emoji: '🌊' },
  { id: 'winter_fire', name: '冬夜壁炉', emoji: '🔥' }
];

function sanitizeCardEmoji(raw: string, fallback: string): string {
  if (!raw || raw.indexOf('\uD83C\uDF27') >= 0) {
    return fallback;
  }
  return raw;
}

/**
 * 桌面「一键入睡」与「助眠看板（2×4）」卡片的数据同步。
 */
export class CardService {
  static emptySnapshot(): CardSnapshot {
    const snapshot: CardSnapshot = {
      hasRecipe: false,
      name: '雷雨夜',
      emoji: '☔',
      timerText: '30 分钟渐弱',
      streak: 0,
      bedtimeText: '30 分钟渐弱',
      slots: DEFAULT_SLOTS.slice()
    };
    return snapshot;
  }

  static toPayload(snapshot: CardSnapshot): CardPayload {
    const s0 = snapshot.slots.length > 0 ? snapshot.slots[0] : DEFAULT_SLOTS[0];
    const s1 = snapshot.slots.length > 1 ? snapshot.slots[1] : DEFAULT_SLOTS[1];
    const s2 = snapshot.slots.length > 2 ? snapshot.slots[2] : DEFAULT_SLOTS[2];
    const payload: CardPayload = {
      hasRecipe: snapshot.hasRecipe,
      name: snapshot.name,
      emoji: sanitizeCardEmoji(snapshot.emoji, '☔'),
      timerText: snapshot.timerText,
      streak: snapshot.streak,
      bedtimeText: snapshot.bedtimeText,
      slot1Id: s0.id,
      slot1Name: s0.name,
      slot1Emoji: sanitizeCardEmoji(s0.emoji, '☔'),
      slot2Id: s1.id,
      slot2Name: s1.name,
      slot2Emoji: sanitizeCardEmoji(s1.emoji, '🌊'),
      slot3Id: s2.id,
      slot3Name: s2.name,
      slot3Emoji: sanitizeCardEmoji(s2.emoji, '🔥')
    };
    return payload;
  }

  static read(prefs: PrefsStore): CardSnapshot {
    const json = FormSnapshotStore.readSnapshot(prefs);
    if (!json) {
      return CardService.emptySnapshot();
    }
    try {
      const parsed = JSON.parse(json) as Partial<CardSnapshot>;
      if (!parsed || typeof parsed.name !== 'string') {
        return CardService.emptySnapshot();
      }
      const slots: CardRecipeSlot[] = [];
      if (Array.isArray(parsed.slots)) {
        for (const sl of parsed.slots) {
          if (sl && typeof sl.id === 'string' && typeof sl.name === 'string') {
            slots.push({
              id: sl.id,
              name: sl.name,
              emoji: sanitizeCardEmoji(typeof sl.emoji === 'string' ? sl.emoji : '🌙', '🌙')
            });
          }
        }
      }
      for (const def of DEFAULT_SLOTS) {
        if (slots.length >= 3) {
          break;
        }
        slots.push(def);
      }
      const snapshot: CardSnapshot = {
        hasRecipe: parsed.hasRecipe === true,
        name: parsed.name || '雷雨夜',
        emoji: sanitizeCardEmoji(typeof parsed.emoji === 'string' ? parsed.emoji : '☔', '☔'),
        timerText: typeof parsed.timerText === 'string' ? parsed.timerText : '30 分钟渐弱',
        streak: typeof parsed.streak === 'number' && parsed.streak >= 0 ? parsed.streak : 0,
        bedtimeText: typeof parsed.bedtimeText === 'string' && parsed.bedtimeText
          ? parsed.bedtimeText
          : '30 分钟渐弱',
        slots: slots.slice(0, 3)
      };
      return snapshot;
    } catch (_e) {
      return CardService.emptySnapshot();
    }
  }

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
