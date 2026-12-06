import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { BackupPayload, BackupPreview, MixTrack, SleepRecipe, SleepRecord, SleepSettings } from '../common/Types';
import { SleepDiaryEntry, normalizeDiaryEntry } from '../model/SleepDiaryLogic';

const TAG = 'CozyBackup';
const BACKUP_VERSION: number = 2;

function dateStamp(now: Date): string {
  const m = (now.getMonth() + 1).toString().padStart(2, '0');
  const d = now.getDate().toString().padStart(2, '0');
  return `${now.getFullYear()}${m}${d}`;
}

function clamp01(value: number, fallback: number): number {
  return typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : fallback;
}

/**
 * 配方、睡眠日记与偏好的本地备份与 Markdown 导出服务（走系统文件面板存取，零存储权限）。
 */
export class BackupService {
  static buildPayload(
    recipes: SleepRecipe[],
    settings: SleepSettings,
    mix: MixTrack[],
    timerMinutes: number,
    diaryEntries: SleepDiaryEntry[] = [],
    records: SleepRecord[] = []
  ): BackupPayload {
    const payload: BackupPayload = {
      app: AppConstants.BUNDLE_NAME,
      version: BACKUP_VERSION,
      exportedAt: Date.now(),
      recipes: recipes,
      settings: settings,
      mix: mix,
      timerMinutes: timerMinutes,
      diaryEntries: diaryEntries,
      records: records
    };
    return payload;
  }

  static serialize(payload: BackupPayload): string {
    return JSON.stringify(payload);
  }

  /** 校验并归一一份备份文本；兼容 v1 与 v2，格式不对返回 null。 */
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
      const defTimer = typeof r.defaultTimerMinutes === 'number' && r.defaultTimerMinutes >= 0
        ? Math.round(r.defaultTimerMinutes)
        : undefined;
      recipes.push({
        id: r.id,
        name: r.name,
        emoji: typeof r.emoji === 'string' ? r.emoji : '🌙',
        tracks: tracks,
        isBuiltIn: false,
        createdAt: typeof r.createdAt === 'number' ? r.createdAt : Date.now(),
        defaultTimerMinutes: defTimer
      });
    }
    const src: SleepSettings | undefined = raw.settings;
    const settings: SleepSettings = {
      fadeSeconds: src && AppConstants.FADE_SECONDS_OPTIONS.includes(src.fadeSeconds) ? src.fadeSeconds : 60,
      pauseOnHeadsetDisconnect: src ? src.pauseOnHeadsetDisconnect !== false : true,
      breatheHaptics: src ? src.breatheHaptics !== false : true,
      breatheTone: src ? src.breatheTone !== false : true,
      reduceMotion: src ? src.reduceMotion === true : false,
      smartStageFade: src ? src.smartStageFade === true : false,
      napWakeUp: src ? src.napWakeUp !== false : true
    };
    const mix: MixTrack[] = [];
    if (Array.isArray(raw.mix)) {
      for (const t of raw.mix) {
        if (t && typeof t.soundId === 'string') {
          mix.push({ soundId: t.soundId, volume: clamp01(t.volume, AppConstants.DEFAULT_VOLUME) });
        }
      }
    }
    const diaryEntries: SleepDiaryEntry[] = [];
    if (Array.isArray(raw.diaryEntries)) {
      for (const item of raw.diaryEntries) {
        const norm = normalizeDiaryEntry(item);
        if (norm) {
          diaryEntries.push(norm);
        }
      }
    }
    const records: SleepRecord[] = [];
    if (Array.isArray(raw.records)) {
      for (const rec of raw.records) {
        if (rec && typeof rec.startedAt === 'number' && typeof rec.endedAt === 'number' && rec.endedAt > rec.startedAt) {
          records.push({
            startedAt: rec.startedAt,
            endedAt: rec.endedAt,
            recipeId: typeof rec.recipeId === 'string' ? rec.recipeId : undefined,
            recipeName: typeof rec.recipeName === 'string' ? rec.recipeName : undefined,
            kind: rec.kind === 'nap' || rec.kind === 'breathe' ? rec.kind : 'sleep'
          });
        }
      }
    }
    const timerMinutes = typeof raw.timerMinutes === 'number' && raw.timerMinutes >= 0 ? raw.timerMinutes : 30;
    const payload: BackupPayload = {
      app: AppConstants.BUNDLE_NAME,
      version: BACKUP_VERSION,
      exportedAt: raw.exportedAt ?? Date.now(),
      recipes: recipes,
      settings: settings,
      mix: mix,
      timerMinutes: timerMinutes,
      diaryEntries: diaryEntries,
      records: records
    };
    const preview: BackupPreview = {
      payload: payload,
      recipeCount: recipes.length,
      diaryCount: diaryEntries.length,
      hasSettings: src !== undefined
    };
    return preview;
  }

  /** 写 JSON 备份到用户在系统面板选定的位置；返回是否成功。 */
  static async exportTo(context: common.UIAbilityContext, payload: BackupPayload): Promise<boolean> {
    const temp = `${context.tempDir}/cozy_backup_${Date.now()}.json`;
    const fileName = `治愈睡眠_备份_${dateStamp(new Date())}.json`;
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
      fs.copyFileSync(temp, uris[0]);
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

  /** 导出睡眠日记 Markdown 文件到用户选定目录。 */
  static async exportMarkdownTo(context: common.UIAbilityContext, markdown: string): Promise<boolean> {
    const temp = `${context.tempDir}/cozy_diary_${Date.now()}.md`;
    const fileName = `治愈睡眠_睡眠记录_${dateStamp(new Date())}.md`;
    try {
      const file = fs.openSync(temp, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, markdown);
      fs.fsyncSync(file.fd);
      fs.closeSync(file);
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];
      saveOptions.fileSuffixChoices = ['Markdown 文档(.md)|.md'];
      const pickerInstance = new picker.DocumentViewPicker(context);
      const uris = await pickerInstance.save(saveOptions);
      if (!uris || uris.length === 0) {
        return false;
      }
      fs.copyFileSync(temp, uris[0]);
      hilog.info(0x0001, TAG, 'diary markdown exported');
      return true;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'markdown export cancelled or failed: %{public}s', JSON.stringify(e));
      return false;
    } finally {
      try {
        fs.unlinkSync(temp);
      } catch (_e) {
        // ignore
      }
    }
  }

  /** 导出睡眠日记 CSV 表格（带 UTF-8 BOM 头）到用户选定目录，Excel / WPS 可直接无乱码打开。 */
  static async exportCsvTo(context: common.UIAbilityContext, csvContent: string): Promise<boolean> {
    const temp = `${context.tempDir}/cozy_diary_${Date.now()}.csv`;
    const fileName = `治愈睡眠_睡眠记录_${dateStamp(new Date())}.csv`;
    try {
      const file = fs.openSync(temp, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, csvContent);
      fs.fsyncSync(file.fd);
      fs.closeSync(file);
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];
      saveOptions.fileSuffixChoices = ['CSV 表格(.csv)|.csv'];
      const pickerInstance = new picker.DocumentViewPicker(context);
      const uris = await pickerInstance.save(saveOptions);
      if (!uris || uris.length === 0) {
        return false;
      }
      fs.copyFileSync(temp, uris[0]);
      hilog.info(0x0001, TAG, 'diary csv exported');
      return true;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'csv export cancelled or failed: %{public}s', JSON.stringify(e));
      return false;
    } finally {
      try {
        fs.unlinkSync(temp);
      } catch (_e) {
        // ignore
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
        const buffer = new ArrayBuffer(Math.min(size, 4 * 1024 * 1024));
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
