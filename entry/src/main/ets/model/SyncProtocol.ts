/**
 * 纯 TypeScript 同步协议工具：WebDAV Basic Auth Base64 编解码、目标文件 URL 规范化与配置解析。
 * 零原生依赖，可在宿主机直接单测。
 */

export interface WebDavConfig {
  enabled: boolean;
  url: string;
  username: string;
  password: string;
  autoSync: boolean;
  lastSyncAt: number;
  lastStatus: string;
}

export const DEFAULT_WEBDAV_BACKUP_FILE: string = 'cozy-sleep-backup.json';

export function defaultWebDavConfig(): WebDavConfig {
  return {
    enabled: false,
    url: '',
    username: '',
    password: '',
    autoSync: false,
    lastSyncAt: 0,
    lastStatus: ''
  };
}

export function parseWebDavConfig(raw: string): WebDavConfig {
  const def = defaultWebDavConfig();
  if (!raw || !raw.trim()) {
    return def;
  }
  try {
    const obj = JSON.parse(raw) as Partial<WebDavConfig>;
    return {
      enabled: Boolean(obj.enabled),
      url: typeof obj.url === 'string' ? obj.url : '',
      username: typeof obj.username === 'string' ? obj.username : '',
      password: typeof obj.password === 'string' ? obj.password : '',
      autoSync: Boolean(obj.autoSync),
      lastSyncAt: typeof obj.lastSyncAt === 'number' ? obj.lastSyncAt : 0,
      lastStatus: typeof obj.lastStatus === 'string' ? obj.lastStatus : ''
    };
  } catch (_e) {
    return def;
  }
}

/** 规范化用户输入的 WebDAV 同步地址；若传入目录路径则自动补全 cozy-sleep-backup.json。 */
export function normalizeWebDavFileUrl(raw: string): string {
  const s = (raw || '').trim();
  if (!s) {
    return '';
  }
  if (s.endsWith('/')) {
    return `${s}${DEFAULT_WEBDAV_BACKUP_FILE}`;
  }
  const schemeEnd = s.indexOf('://');
  const pathStart = schemeEnd >= 0 ? s.indexOf('/', schemeEnd + 3) : s.indexOf('/');
  if (pathStart < 0) {
    return `${s}/${DEFAULT_WEBDAV_BACKUP_FILE}`;
  }
  const lastSlash = s.lastIndexOf('/');
  const tail = s.substring(lastSlash + 1);
  if (tail.indexOf('.') < 0) {
    return `${s}/${DEFAULT_WEBDAV_BACKUP_FILE}`;
  }
  return s;
}

const B64_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** 纯 TypeScript UTF-8 -> Base64 编码，兼容 ArkTS 与宿主 Node。 */
export function encodeBase64Utf8(text: string): string {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
    } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const next = text.charCodeAt(++i);
      const cp = 0x10000 + (((code & 0x3FF) << 10) | (next & 0x3FF));
      bytes.push(
        0xF0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3F),
        0x80 | ((cp >> 6) & 0x3F),
        0x80 | (cp & 0x3F)
      );
    } else {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
    }
  }
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i];
    const hasB1 = i + 1 < bytes.length;
    const hasB2 = i + 2 < bytes.length;
    const b1 = hasB1 ? bytes[i + 1] : 0;
    const b2 = hasB2 ? bytes[i + 2] : 0;
    const trip = (b0 << 16) | (b1 << 8) | b2;
    out += B64_CHARS.charAt((trip >> 18) & 0x3F);
    out += B64_CHARS.charAt((trip >> 12) & 0x3F);
    out += hasB1 ? B64_CHARS.charAt((trip >> 6) & 0x3F) : '=';
    out += hasB2 ? B64_CHARS.charAt(trip & 0x3F) : '=';
  }
  return out;
}

/** 纯 TypeScript Base64 / Base64URL -> UTF-8 解码，失败时抛 Error。 */
export function decodeBase64Utf8(input: string): string {
  let clean = (input || '').trim().replace(/-/g, '+').replace(/_/g, '/').replace(/\s+/g, '');
  const mod = clean.length % 4;
  if (mod === 1) {
    throw new Error('invalid base64 length');
  }
  if (mod === 2) {
    clean += '==';
  } else if (mod === 3) {
    clean += '=';
  }
  const bytes: number[] = [];
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = B64_CHARS.indexOf(clean.charAt(i));
    const c1 = B64_CHARS.indexOf(clean.charAt(i + 1));
    const ch2 = clean.charAt(i + 2);
    const ch3 = clean.charAt(i + 3);
    const c2 = ch2 === '=' ? 0 : B64_CHARS.indexOf(ch2);
    const c3 = ch3 === '=' ? 0 : B64_CHARS.indexOf(ch3);
    if (c0 < 0 || c1 < 0 || c2 < 0 || c3 < 0) {
      throw new Error('invalid base64 character');
    }
    const trip = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
    bytes.push((trip >> 16) & 0xFF);
    if (ch2 !== '=') {
      bytes.push((trip >> 8) & 0xFF);
    }
    if (ch3 !== '=') {
      bytes.push(trip & 0xFF);
    }
  }
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i++];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
    } else if ((b0 & 0xE0) === 0xC0 && i < bytes.length) {
      const b1 = bytes[i++] & 0x3F;
      out += String.fromCharCode(((b0 & 0x1F) << 6) | b1);
    } else if ((b0 & 0xF0) === 0xE0 && i + 1 < bytes.length) {
      const b1 = bytes[i++] & 0x3F;
      const b2 = bytes[i++] & 0x3F;
      out += String.fromCharCode(((b0 & 0x0F) << 12) | (b1 << 6) | b2);
    } else if ((b0 & 0xF8) === 0xF0 && i + 2 < bytes.length) {
      const b1 = bytes[i++] & 0x3F;
      const b2 = bytes[i++] & 0x3F;
      const b3 = bytes[i++] & 0x3F;
      const cp = (((b0 & 0x07) << 18) | (b1 << 12) | (b2 << 6) | b3) - 0x10000;
      out += String.fromCharCode(0xD800 + ((cp >> 10) & 0x3FF), 0xDC00 + (cp & 0x3FF));
    } else {
      throw new Error('invalid utf8 sequence');
    }
  }
  return out;
}

export function buildBasicAuthHeader(username: string, password: string): string {
  return `Basic ${encodeBase64Utf8(`${username}:${password}`)}`;
}
