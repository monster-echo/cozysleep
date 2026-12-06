/**
 * WAV（16-bit PCM）解码 + 线性插值重采样。
 *
 * 素材是离线合成好、首尾已经交叉淡化的无缝循环音，采样率有 32k / 22.05k 两种；
 * 混音器只认一种采样率，所以解码时统一重采样到 MIX_SAMPLE_RATE。
 * 只依赖标准库，不碰任何系统能力，方便单测。
 */

/** 解码后的一轨音频：交错存放的 16-bit 采样。 */
export interface PcmClip {
  samples: Int16Array;
  channels: number;
  sampleRate: number;
  frames: number;
}

export class WavCodec {
  /**
   * 解析 WAV 并重采样到 targetRate。
   * 解析失败或格式不支持时抛 Error，由调用方决定是跳过这一轨还是提示用户。
   */
  static decode(bytes: Uint8Array, targetRate: number): PcmClip {
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    if (view.byteLength < 12 || WavCodec.tag(view, 0) !== 'RIFF' || WavCodec.tag(view, 8) !== 'WAVE') {
      throw new Error('not a RIFF/WAVE file');
    }
    let format = 1;
    let channels = 1;
    let rate = 44100;
    let bits = 16;
    let dataStart = -1;
    let dataLen = 0;
    let pos = 12;
    while (pos + 8 <= view.byteLength) {
      const id = WavCodec.tag(view, pos);
      const size = view.getUint32(pos + 4, true);
      const body = pos + 8;
      if (id === 'fmt ' && body + 16 <= view.byteLength) {
        format = view.getUint16(body, true);
        channels = view.getUint16(body + 2, true);
        rate = view.getUint32(body + 4, true);
        bits = view.getUint16(body + 14, true);
      } else if (id === 'data') {
        dataStart = body;
        dataLen = Math.min(size, view.byteLength - body);
        break;
      }
      // 块按 2 字节对齐，奇数长度后面垫一个字节
      pos = body + size + (size & 1);
    }
    if (dataStart < 0) {
      throw new Error('wav has no data chunk');
    }
    const isPcm = format === 1 || format === 0xFFFE;
    const isFloat = format === 3 && bits === 32;
    if (!isFloat && !(isPcm && (bits === 8 || bits === 16 || bits === 24 || bits === 32))) {
      throw new Error(`unsupported wav format: fmt=${format} bits=${bits}`);
    }
    if (channels < 1 || channels > 2 || rate < 8000 || rate > 96000) {
      throw new Error(`unsupported wav layout: ch=${channels} rate=${rate}`);
    }
    const bytesPerSample = bits >> 3;
    const total = Math.floor(dataLen / bytesPerSample);
    if (total < channels) {
      throw new Error('wav data chunk is empty');
    }
    // 逐样本解码为统一 16-bit 有符号整型：data 块起始偏移不保证字节对齐
    const samples = new Int16Array(total);
    if (bits === 16) {
      for (let i = 0; i < total; i++) {
        samples[i] = view.getInt16(dataStart + i * 2, true);
      }
    } else if (bits === 24) {
      for (let i = 0; i < total; i++) {
        const off = dataStart + i * 3;
        const b1 = view.getUint8(off + 1);
        const b2 = view.getInt8(off + 2);
        samples[i] = (b2 << 8) | b1;
      }
    } else if (isFloat) {
      for (let i = 0; i < total; i++) {
        const f = Math.max(-1, Math.min(1, view.getFloat32(dataStart + i * 4, true)));
        samples[i] = Math.round(f * 32767);
      }
    } else if (bits === 32) {
      for (let i = 0; i < total; i++) {
        samples[i] = view.getInt32(dataStart + i * 4, true) >> 16;
      }
    } else {
      for (let i = 0; i < total; i++) {
        samples[i] = (view.getUint8(dataStart + i) - 128) << 8;
      }
    }
    const clip: PcmClip = {
      samples: samples,
      channels: channels,
      sampleRate: rate,
      frames: Math.floor(total / channels)
    };
    return WavCodec.resample(clip, targetRate);
  }

  /** 线性插值重采样。最后一帧与第一帧之间插值时回绕到开头，循环点保持连续。 */
  static resample(clip: PcmClip, targetRate: number): PcmClip {
    if (clip.sampleRate === targetRate) {
      return clip;
    }
    const src = clip.samples;
    const ch = clip.channels;
    const frames = clip.frames;
    const outFrames = Math.floor(frames * targetRate / clip.sampleRate);
    const out = new Int16Array(outFrames * ch);
    const step = clip.sampleRate / targetRate;
    for (let j = 0; j < outFrames; j++) {
      const where = j * step;
      const i0 = Math.floor(where);
      const frac = where - i0;
      const i1 = (i0 + 1) % frames;
      const a0 = i0 * ch;
      const b0 = i1 * ch;
      const o0 = j * ch;
      for (let c = 0; c < ch; c++) {
        const a = src[a0 + c];
        out[o0 + c] = a + (src[b0 + c] - a) * frac;
      }
    }
    const resampled: PcmClip = {
      samples: out,
      channels: ch,
      sampleRate: targetRate,
      frames: outFrames
    };
    return resampled;
  }

  private static tag(view: DataView, at: number): string {
    return String.fromCharCode(view.getUint8(at), view.getUint8(at + 1), view.getUint8(at + 2),
      view.getUint8(at + 3));
  }
}
