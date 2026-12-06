import { eq, ok, suite } from './harness';
import { decodeRecipeCode, encodeRecipeCode } from '../entry/src/main/ets/model/RecipeCodec';
import {
  buildBasicAuthHeader,
  decodeBase64Utf8,
  encodeBase64Utf8,
  normalizeWebDavFileUrl,
  parseWebDavConfig
} from '../entry/src/main/ets/model/SyncProtocol';

suite('RecipeCodec CSLP1 share code encode & decode', () => {
  const code = encodeRecipeCode({
    name: '冬夜读书',
    emoji: '🔥',
    defaultTimerMinutes: 45,
    tracks: [
      { soundId: 'fireplace', volume: 0.72 },
      { soundId: 'rain_light', volume: 0.45 },
      { soundId: 'page_turn', volume: 0.3 }
    ]
  });
  ok(code.startsWith('CSLP1:'), 'starts with CSLP1: prefix');

  // Supports extracting from surrounding share text
  const wrapped = `分享我的助眠配方给你：${code} 复制到治愈睡眠打开`;
  const decoded = decodeRecipeCode(wrapped, ['fireplace', 'rain_light', 'page_turn', 'pink']);
  ok(decoded.ok && decoded.data !== undefined, 'decoded embedded CSLP1 code');
  if (decoded.data) {
    eq(decoded.data.name, '冬夜读书', 'CJK name preserved');
    eq(decoded.data.emoji, '🔥', 'surrogate-pair emoji preserved');
    eq(decoded.data.defaultTimerMinutes, 45, 'defaultTimerMinutes preserved');
    eq(decoded.data.tracks.length, 3, 'all 3 tracks decoded');
    eq(decoded.data.tracks[0].volume, 0.72, 'track volume preserved');
  }

  // Filters unknown custom sound IDs while keeping valid built-in ones
  const partial = decodeRecipeCode(code, ['fireplace', 'rain_light']);
  ok(partial.ok && partial.data !== undefined, 'partial decode succeeds when valid tracks remain');
  eq(partial.skippedCount, 1, 'reports 1 skipped unknown sound');
  eq(partial.data?.tracks.length, 2, '2 known tracks kept');

  const bad = decodeRecipeCode('hello world');
  ok(!bad.ok, 'rejects string without CSLP1:');

  const corrupt = decodeRecipeCode('CSLP1:!!!not_base64!!!');
  ok(!corrupt.ok, 'rejects corrupt base64');
});

suite('SyncProtocol Base64 & WebDAV URL normalization', () => {
  eq(encodeBase64Utf8('alice:secret123'), 'YWxpY2U6c2VjcmV0MTIz', 'ASCII Base64 encoding');
  const cjk = '治愈睡眠:口令🌙123';
  eq(decodeBase64Utf8(encodeBase64Utf8(cjk)), cjk, 'UTF-8 + emoji Base64 round-trip');
  eq(buildBasicAuthHeader('用户', '密码'), `Basic ${encodeBase64Utf8('用户:密码')}`, 'Basic Auth header');

  eq(
    normalizeWebDavFileUrl('https://dav.jianguoyun.com/dav/cozysleep/'),
    'https://dav.jianguoyun.com/dav/cozysleep/cozy-sleep-backup.json',
    'trailing slash appends default backup filename'
  );
  eq(
    normalizeWebDavFileUrl('https://dav.example.com/cozysleep'),
    'https://dav.example.com/cozysleep/cozy-sleep-backup.json',
    'folder path appends default backup filename'
  );
  eq(
    normalizeWebDavFileUrl('https://dav.example.com/cozysleep/my-sleep.json'),
    'https://dav.example.com/cozysleep/my-sleep.json',
    'explicit .json file URL preserved'
  );

  const cfg = parseWebDavConfig(JSON.stringify({
    enabled: true,
    url: 'https://dav.example.com/dav/',
    username: 'echo',
    password: 'tok',
    autoSync: true,
    lastSyncAt: 1700000000000,
    lastStatus: '同步完成'
  }));
  ok(cfg.enabled && cfg.autoSync && cfg.username === 'echo' && cfg.lastStatus === '同步完成', 'config parsed');
  eq(parseWebDavConfig('{broken').enabled, false, 'corrupt JSON falls back safely');
});
