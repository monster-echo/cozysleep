/**
 * 纯 TypeScript 助眠配方分享口令编解码器（CSLP1:<base64url>）。
 * 支持从聊天分享文案中提取口令，零原生依赖，可在宿主机直接单测。
 */
import { decodeBase64Utf8, encodeBase64Utf8 } from './SyncProtocol';

export const RECIPE_CODE_PREFIX: string = 'CSLP1:';

export interface RecipeCodecTrack {
  soundId: string;
  volume: number;
}

export interface RecipeShareData {
  name: string;
  emoji: string;
  tracks: RecipeCodecTrack[];
  defaultTimerMinutes?: number;
}

interface WireTrack {
  s: string;
  v: number;
}

interface WirePayload {
  v: number;
  n: string;
  e?: string;
  m?: number;
  t: WireTrack[];
}

export interface RecipeDecodeResult {
  ok: boolean;
  data?: RecipeShareData;
  skippedCount?: number;
  error?: string;
}

function clampVol(v: number): number {
  if (typeof v !== 'number' || !Number.isFinite(v)) {
    return 0.6;
  }
  const c = Math.max(0.05, Math.min(1, v));
  return Math.round(c * 100) / 100;
}

/** 编码助眠配方为紧凑 URL-safe 口令 `CSLP1:...`。 */
export function encodeRecipeCode(recipe: RecipeShareData): string {
  const tracks: WireTrack[] = [];
  for (let i = 0; i < recipe.tracks.length && tracks.length < 6; i++) {
    const tr = recipe.tracks[i];
    if (tr && typeof tr.soundId === 'string' && tr.soundId.trim()) {
      tracks.push({ s: tr.soundId.trim(), v: clampVol(tr.volume) });
    }
  }
  const wire: WirePayload = {
    v: 1,
    n: (recipe.name || '分享配方').trim().substring(0, 20) || '分享配方',
    e: (recipe.emoji || '🌙').trim() || '🌙',
    t: tracks
  };
  if (typeof recipe.defaultTimerMinutes === 'number' && recipe.defaultTimerMinutes >= 0) {
    wire.m = Math.round(recipe.defaultTimerMinutes);
  }
  const b64 = encodeBase64Utf8(JSON.stringify(wire))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
  return `${RECIPE_CODE_PREFIX}${b64}`;
}

/** 从任意分享文本中提取并解码 `CSLP1:...` 助眠配方口令。 */
export function decodeRecipeCode(rawText: string, validSoundIds?: string[]): RecipeDecodeResult {
  const input = (rawText || '').trim();
  if (!input) {
    return { ok: false, error: '口令不能为空' };
  }
  const match = input.match(/CSLP1:([A-Za-z0-9+/=_-]+)/);
  if (!match || !match[1]) {
    return { ok: false, error: '未识别到 CSLP1: 配方口令' };
  }
  let jsonText = '';
  try {
    jsonText = decodeBase64Utf8(match[1]);
  } catch (_e) {
    return { ok: false, error: '配方口令已损坏，无法解码' };
  }
  let parsed: Partial<WirePayload> | null = null;
  try {
    parsed = JSON.parse(jsonText) as Partial<WirePayload>;
  } catch (_e) {
    return { ok: false, error: '配方口令格式无效' };
  }
  if (!parsed || parsed.v !== 1 || !Array.isArray(parsed.t) || parsed.t.length === 0) {
    return { ok: false, error: '配方口令缺少有效音轨' };
  }
  const allowSet = validSoundIds ? new Set<string>(validSoundIds) : null;
  const seen = new Set<string>();
  const tracks: RecipeCodecTrack[] = [];
  let skipped = 0;
  for (let i = 0; i < parsed.t.length && tracks.length < 6; i++) {
    const item = parsed.t[i];
    if (!item || typeof item.s !== 'string' || !item.s.trim()) {
      continue;
    }
    const sid = item.s.trim();
    if (seen.has(sid)) {
      continue;
    }
    if (allowSet && !allowSet.has(sid)) {
      skipped += 1;
      continue;
    }
    seen.add(sid);
    tracks.push({ soundId: sid, volume: clampVol(item.v) });
  }
  if (tracks.length === 0) {
    return {
      ok: false,
      error: skipped > 0 ? '该配方仅包含本机不存在的自定义音频' : '配方口令中没有可用音轨'
    };
  }
  const name = typeof parsed.n === 'string' && parsed.n.trim()
    ? parsed.n.trim().substring(0, 20)
    : '导入的配方';
  const emoji = typeof parsed.e === 'string' && parsed.e.trim() && parsed.e.indexOf('\uD83C\uDF27') < 0
    ? parsed.e.trim()
    : '🌙';
  const timer = typeof parsed.m === 'number' && parsed.m >= 0 && parsed.m <= 720
    ? Math.round(parsed.m)
    : undefined;
  return {
    ok: true,
    data: {
      name: name,
      emoji: emoji,
      tracks: tracks,
      defaultTimerMinutes: timer
    },
    skippedCount: skipped
  };
}
