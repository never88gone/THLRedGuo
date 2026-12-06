export function detectImageExtension(bytes: Uint8Array): string {
  if (bytes.length >= 3 && bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return '.jpg';
  }
  if (
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4E &&
    bytes[3] === 0x47 &&
    bytes[4] === 0x0D &&
    bytes[5] === 0x0A &&
    bytes[6] === 0x1A &&
    bytes[7] === 0x0A
  ) {
    return '.png';
  }
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x47 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x38
  ) {
    return '.gif';
  }
  if (bytes.length >= 2 && bytes[0] === 0x42 && bytes[1] === 0x4D) {
    return '.bmp';
  }
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x00 &&
    bytes[1] === 0x00 &&
    bytes[2] === 0x01 &&
    bytes[3] === 0x00
  ) {
    return '.ico';
  }
  if (
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  ) {
    return '.webp';
  }
  return '';
}

export function isStandardImageBytes(bytes: Uint8Array): boolean {
  return detectImageExtension(bytes).length > 0;
}

export function mimeFromImageBytes(bytes: Uint8Array): string {
  const ext = detectImageExtension(bytes);
  if (ext === '.jpg') return 'image/jpeg';
  if (ext === '.png') return 'image/png';
  if (ext === '.gif') return 'image/gif';
  if (ext === '.webp') return 'image/webp';
  if (ext === '.bmp') return 'image/bmp';
  if (ext === '.ico') return 'image/x-icon';
  return '';
}

export function base64ToBytes(input: string): Uint8Array {
  const clean = input.replace(/[\r\n\s]/g, '').replace(/-/g, '+').replace(/_/g, '/');
  if (!clean) return new Uint8Array(0);
  const pad = clean.length % 4 === 0 ? '' : '='.repeat(4 - (clean.length % 4));
  const padded = clean + pad;
  const table = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let outLen = Math.floor((padded.length * 3) / 4);
  if (padded.endsWith('==')) outLen -= 2;
  else if (padded.endsWith('=')) outLen -= 1;
  const out = new Uint8Array(Math.max(0, outLen));
  let p = 0;
  for (let i = 0; i < padded.length; i += 4) {
    const c0 = table.indexOf(padded.charAt(i));
    const c1 = table.indexOf(padded.charAt(i + 1));
    const c2 = padded.charAt(i + 2) === '=' ? 0 : table.indexOf(padded.charAt(i + 2));
    const c3 = padded.charAt(i + 3) === '=' ? 0 : table.indexOf(padded.charAt(i + 3));
    if (c0 < 0 || c1 < 0) break;
    const triple = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
    if (p < out.length) out[p++] = (triple >> 16) & 0xFF;
    if (p < out.length) out[p++] = (triple >> 8) & 0xFF;
    if (p < out.length) out[p++] = triple & 0xFF;
  }
  return out;
}

export function bytesToBase64(bytes: Uint8Array): string {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let result = '';
  const len = bytes.length;
  for (let i = 0; i < len; i += 3) {
    const b0 = bytes[i];
    const has1 = i + 1 < len;
    const has2 = i + 2 < len;
    const b1 = has1 ? bytes[i + 1] : 0;
    const b2 = has2 ? bytes[i + 2] : 0;
    const triple = (b0 << 16) | (b1 << 8) | b2;
    result += chars.charAt((triple >> 18) & 0x3F);
    result += chars.charAt((triple >> 12) & 0x3F);
    result += has1 ? chars.charAt((triple >> 6) & 0x3F) : '=';
    result += has2 ? chars.charAt(triple & 0x3F) : '=';
  }
  return result;
}

export function hexToBytes(hex: string): Uint8Array {
  const clean = hex.trim();
  const len = Math.floor(clean.length / 2);
  const out = new Uint8Array(len);
  for (let i = 0; i < len; i++) {
    out[i] = parseInt(clean.substring(i * 2, i * 2 + 2), 16) & 0xFF;
  }
  return out;
}

export function unwrapAsciiCipherBytes(raw: Uint8Array): Uint8Array {
  if (raw.length === 0) return raw;
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] > 0x7F) return raw;
  }
  let text = '';
  for (let i = 0; i < raw.length; i++) {
    text += String.fromCharCode(raw[i]);
  }
  const trimmed = text.trim();
  if (!trimmed) return raw;
  if (trimmed.length >= 32 && trimmed.length % 2 === 0 && /^[0-9a-fA-F]+$/.test(trimmed)) {
    return hexToBytes(trimmed);
  }
  const compact = trimmed.replace(/\s+/g, '');
  if (compact.length > 20 && /^[A-Za-z0-9+/\-_]+={0,2}$/.test(compact)) {
    const decoded = base64ToBytes(compact);
    if (decoded.length > 0 && decoded.length % 16 === 0) {
      return decoded;
    }
  }
  return raw;
}
