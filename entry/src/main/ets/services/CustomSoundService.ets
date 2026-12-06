import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MIX_SAMPLE_RATE, PcmClip, WavCodec } from 'core-audio';
import { Ids } from 'core-storage';
import { AppConstants } from '../common/Constants';
import { CustomSoundMeta, SoundDef } from '../common/Types';

const TAG = 'CozyCustomWav';
const SUB_DIR = 'custom_sounds';

export interface CustomImportOutcome {
  ok: boolean;
  cancelled?: boolean;
  meta?: CustomSoundMeta;
  message: string;
}

function cleanWavName(uri: string): string {
  let raw = uri;
  const slash = raw.lastIndexOf('/');
  if (slash >= 0) {
    raw = raw.substring(slash + 1);
  }
  try {
    raw = decodeURIComponent(raw);
  } catch (_e) {
    // keep raw
  }
  raw = raw.replace(/\.wav$/i, '').trim();
  if (!raw) {
    return '本机环境音';
  }
  return raw.substring(0, 18);
}

/**
 * 零存储权限的本机 WAV 循环音导入服务：
 * 通过系统 DocumentViewPicker 让用户选择单个 .wav（<= 25 MB），经 WavCodec 校验后拷入应用沙箱。
 */
export class CustomSoundService {
  static toSoundDef(meta: CustomSoundMeta): SoundDef {
    const secLabel = meta.durationSec >= 1 ? `${Math.round(meta.durationSec)}s 循环` : '本机循环';
    return {
      id: meta.id,
      name: meta.name,
      emoji: '🎵',
      category: 'custom',
      free: true,
      file: meta.filePath,
      preGain: 0.9,
      hint: `本机导入 · ${secLabel}`
    };
  }

  static ensureDir(context: common.UIAbilityContext): string {
    const dir = `${context.filesDir}/${SUB_DIR}`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (_e) {
      try {
        fs.mkdirSync(dir);
      } catch (_e2) {
        // already exists
      }
    }
    return dir;
  }

  static async pickAndImport(context: common.UIAbilityContext): Promise<CustomImportOutcome> {
    try {
      const selectOptions = new picker.DocumentSelectOptions();
      selectOptions.maxSelectNumber = 1;
      selectOptions.fileSuffixFilters = ['WAV 音频(.wav)|.wav'];
      const viewPicker = new picker.DocumentViewPicker(context);
      const uris = await viewPicker.select(selectOptions);
      if (!uris || uris.length === 0 || !uris[0]) {
        return { ok: false, cancelled: true, message: '' };
      }
      const uri = uris[0];
      const srcFile = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      let buffer: ArrayBuffer;
      let readBytes = 0;
      try {
        const size = fs.statSync(srcFile.fd).size;
        if (size <= 44) {
          return { ok: false, message: '所选文件为空或不是有效的 WAV 音频' };
        }
        if (size > AppConstants.MAX_CUSTOM_WAV_BYTES) {
          return { ok: false, message: '单个 WAV 文件不能超过 25 MB' };
        }
        buffer = new ArrayBuffer(size);
        readBytes = fs.readSync(srcFile.fd, buffer);
      } finally {
        fs.closeSync(srcFile);
      }

      let clip: PcmClip;
      try {
        clip = WavCodec.decode(new Uint8Array(buffer, 0, readBytes), MIX_SAMPLE_RATE);
      } catch (e) {
        hilog.warn(0x0001, TAG, 'wav decode rejected: %{public}s', e instanceof Error ? e.message : 'invalid');
        return { ok: false, message: '仅支持标准 PCM / Float WAV 音频文件' };
      }

      const id = `custom_${Ids.newId()}`;
      const dir = CustomSoundService.ensureDir(context);
      const destPath = `${dir}/${id}.wav`;
      const dstFile = fs.openSync(destPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(dstFile.fd, buffer.slice(0, readBytes));
        fs.fsyncSync(dstFile.fd);
      } finally {
        fs.closeSync(dstFile);
      }

      const durationSec = Math.max(0.5, Math.round((clip.frames / clip.sampleRate) * 10) / 10);
      const meta: CustomSoundMeta = {
        id: id,
        name: cleanWavName(uri),
        filePath: destPath,
        durationSec: durationSec,
        createdAt: Date.now()
      };
      return { ok: true, meta: meta, message: `已导入「${meta.name}」` };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'pick wav failed: %{public}s', JSON.stringify(e));
      return { ok: false, message: '导入未完成，请重试' };
    }
  }

  static removeFile(filePath: string): void {
    if (!filePath || !filePath.startsWith('/')) {
      return;
    }
    try {
      fs.unlinkSync(filePath);
    } catch (_e) {
      // 文件已不存在
    }
  }
}
