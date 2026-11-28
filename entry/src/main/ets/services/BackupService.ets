import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { BackupPayload, BackupPreview, MixTrack, SleepRecipe, SleepSettings } from '../common/Types';

const TAG = 'CozyBackup';
const BACKUP_VERSION: number = 1;

function dateStamp(now: Date): string {
  const m = (now.getMonth() + 1).toString().padStart(2, '0');
  const d = now.getDate().toString().padStart(2, '0');
  return `${now.getFullYear()}${m}${d}`;
}

function clamp01(value: number, fallback: number): number {
  return typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : fallback;
}

/**
 * 配方与偏好的本地备份：一个 JSON 文件，走系统文件面板存取。
 * 不包含 Pro 状态（那是华为账号的购买记录，由「恢复购买」找回）与入睡记录（纯属本机习惯）。
 */
export class BackupService {
  static buildPayload(recipes: SleepRecipe[], settings: SleepSettings, mix: MixTrack[],
    timerMinutes: number): BackupPayload {
    const payload: BackupPayload = {
      app: AppConstants.BUNDLE_NAME,
      version: BACKUP_VERSION,
      exportedAt: Date.now(),
      recipes: recipes,
      settings: settings,
      mix: mix,
      timerMinutes: timerMinutes
    };
    return payload;
  }

  static serialize(payload: BackupPayload): string {
    return JSON.stringify(payload);
  }

  /** 校验并归一一份备份文本；格式不对返回 null。 */
  static parse(text: string): BackupPreview | null {
    let raw: BackupPayload | null = null;
    try {
      raw = JSON.parse(text) as BackupPayload;
    } catch (_e) {
      return null;
    }
    if (!raw || raw.app !== AppConstants.BUNDLE_NAME || !Array.isArray(raw.recipes)) {
      return null;
    }
    const recipes: SleepRecipe[] = [];
    for (const r of raw.recipes) {
      if (!r || typeof r.id !== 'string' || typeof r.name !== 'string' || !Array.isArray(r.tracks)) {
        continue;
      }
      const tracks: MixTrack[] = [];
      for (const t of r.tracks) {
        if (t && typeof t.soundId === 'string') {
          tracks.push({ soundId: t.soundId, volume: clamp01(t.volume, AppConstants.DEFAULT_VOLUME) });
        }
      }
      recipes.push({
        id: r.id, name: r.name, emoji: typeof r.emoji === 'string' ? r.emoji : '🌙',
        tracks: tracks, isBuiltIn: false, createdAt: typeof r.createdAt === 'number' ? r.createdAt : Date.now()
      });
    }
    const src: SleepSettings | undefined = raw.settings;
    const settings: SleepSettings = {
      fadeSeconds: src && AppConstants.FADE_SECONDS_OPTIONS.includes(src.fadeSeconds) ? src.fadeSeconds : 60,
      pauseOnHeadsetDisconnect: src ? src.pauseOnHeadsetDisconnect !== false : true,
      breatheHaptics: src ? src.breatheHaptics !== false : true,
      breatheTone: src ? src.breatheTone !== false : true,
      reduceMotion: src ? src.reduceMotion === true : false
    };
    const mix: MixTrack[] = [];
    if (Array.isArray(raw.mix)) {
      for (const t of raw.mix) {
        if (t && typeof t.soundId === 'string') {
          mix.push({ soundId: t.soundId, volume: clamp01(t.volume, AppConstants.DEFAULT_VOLUME) });
        }
      }
    }
    const timerMinutes = typeof raw.timerMinutes === 'number' && raw.timerMinutes >= 0 ? raw.timerMinutes : 30;
    const payload: BackupPayload = {
      app: AppConstants.BUNDLE_NAME, version: BACKUP_VERSION, exportedAt: raw.exportedAt ?? Date.now(),
      recipes: recipes, settings: settings, mix: mix, timerMinutes: timerMinutes
    };
    const preview: BackupPreview = {
      payload: payload, recipeCount: recipes.length, hasSettings: src !== undefined
    };
    return preview;
  }

  /** 写到用户在系统面板选定的位置；返回是否成功。 */
  static async exportTo(context: common.UIAbilityContext, payload: BackupPayload): Promise<boolean> {
    const temp = `${context.tempDir}/cozy_backup_${Date.now()}.json`;
    const fileName = `治愈睡眠_备份_${dateStamp(new Date())}.json`;
    let uri = '';
    try {
      const file = fs.openSync(temp, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, BackupService.serialize(payload));
      fs.fsyncSync(file.fd);
      fs.closeSync(file);
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];
      saveOptions.fileSuffixChoices = ['备份文件(.json)|.json'];
      const pickerInstance = new picker.DocumentViewPicker(context);
      const uris = await pickerInstance.save(saveOptions);
      if (!uris || uris.length === 0) {
        return false;
      }
      uri = uris[0];
      fs.copyFileSync(temp, uri);
      hilog.info(0x0001, TAG, 'backup exported');
      return true;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'export cancelled or failed: %{public}s', JSON.stringify(e));
      return false;
    } finally {
      try {
        fs.unlinkSync(temp);
      } catch (_e) {
        // 临时文件已不存在
      }
    }
  }

  /** 从系统面板选一个文件并解析；用户取消或文件不合格返回 null。 */
  static async pickAndParse(context: common.UIAbilityContext): Promise<BackupPreview | null> {
    try {
      const selectOptions = new picker.DocumentSelectOptions();
      selectOptions.maxSelectNumber = 1;
      selectOptions.fileSuffixFilters = ['备份文件(.json)|.json'];
      const pickerInstance = new picker.DocumentViewPicker(context);
      const uris = await pickerInstance.select(selectOptions);
      if (!uris || uris.length === 0) {
        return null;
      }
      const file = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      try {
        const size = fs.statSync(file.fd).size;
        const buffer = new ArrayBuffer(Math.min(size, 2 * 1024 * 1024));
        const read = fs.readSync(file.fd, buffer);
        const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer, 0, read));
        return BackupService.parse(text);
      } finally {
        fs.closeSync(file);
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'import cancelled or failed: %{public}s', JSON.stringify(e));
      return null;
    }
  }

}
