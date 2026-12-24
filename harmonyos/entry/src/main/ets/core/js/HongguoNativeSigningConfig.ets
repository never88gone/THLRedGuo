export interface NativeHongguoSigningConfig {
  id: string;
  material: string;
}

const MASK: number[] = [];
const MASKED_ID: number[] = [];
const MASKED_MATERIAL: number[] = [];
const BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function unmask(encoded: number[], mask: number[]): number[] {
  const out: number[] = [];
  for (let i = 0; i < encoded.length; i++) {
    out.push((encoded[i] ^ mask[i % mask.length]) & 0xff);
  }
  return out;
}

function encodeBase64(bytes: number[]): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i] & 0xff;
    const has1 = i + 1 < bytes.length;
    const has2 = i + 2 < bytes.length;
    const b1 = has1 ? (bytes[i + 1] & 0xff) : 0;
    const b2 = has2 ? (bytes[i + 2] & 0xff) : 0;
    const triple = (b0 << 16) | (b1 << 8) | b2;
    out += BASE64_CHARS.charAt((triple >> 18) & 63);
    out += BASE64_CHARS.charAt((triple >> 12) & 63);
    out += has1 ? BASE64_CHARS.charAt((triple >> 6) & 63) : '=';
    out += has2 ? BASE64_CHARS.charAt(triple & 63) : '=';
  }
  return out;
}

export function getNativeHongguoSigningConfig(): NativeHongguoSigningConfig | null {
  if (MASK.length === 0 || MASKED_ID.length === 0 || MASKED_MATERIAL.length === 0) {
    return null;
  }
  return {
    id: encodeBase64(unmask(MASKED_ID, MASK)),
    material: encodeBase64(unmask(MASKED_MATERIAL, MASK))
  };
}
