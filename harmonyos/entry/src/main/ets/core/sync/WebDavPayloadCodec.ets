import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { WatchHistoryItem } from '../store/LocalStore';
import { DramaItem } from '../../models/Drama';

export const WEBDAV_SYNC_FORMAT: string = 'thl_webdav_sync';
export const WEBDAV_SYNC_VERSION: number = 1;
const PBKDF2_ITERATIONS: number = 100000;
const SALT_BYTES: number = 16;
const NONCE_BYTES: number = 12;
const KEY_BYTES: number = 32;
const GCM_TAG_BYTES: number = 16;

export interface SyncSettingsPayload {
  source: string;
  danmaku: boolean;
  speed: number;
  quality: number;
  autoAdvance: boolean;
  verticalEpisodeSwipe: boolean;
  quietEpisodeAdvance: boolean;
  updatedAt: number;
}

export interface SyncMetaPayload {
  device: string;
  updatedAtMs: number;
}

export interface SyncSnapshotPayload {
  format: string;
  version: number;
  encrypted: boolean;
  history: WatchHistoryItem[];
  dramas: DramaItem[];
  follows: string[];
  deletedFollows: Record<string, number>;
  deletedHistory: Record<string, number>;
  settings: SyncSettingsPayload;
  meta: SyncMetaPayload;
}

interface EncryptedEnvelope {
  format: string;
  version: number;
  encrypted: boolean;
  kdf: string;
  iterations: number;
  cipher: string;
  salt: string;
  nonce: string;
  ciphertext: string;
}

function encodeUtf8(text: string): Uint8Array {
  const encoder = new util.TextEncoder();
  return encoder.encodeInto(text);
}

function decodeUtf8(bytes: Uint8Array): string {
  const decoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

function toBase64(bytes: Uint8Array): string {
  const helper = new util.Base64Helper();
  return helper.encodeToStringSync(bytes);
}

function fromBase64(b64: string): Uint8Array {
  const helper = new util.Base64Helper();
  return helper.decodeSync(b64);
}

function randomBytes(length: number): Uint8Array {
  const rand = cryptoFramework.createRandom();
  const blob = rand.generateRandomSync(length);
  return blob.data;
}

function concatUint8(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
}

async function deriveAesKey(password: string, salt: Uint8Array, iterations: number): Promise<cryptoFramework.SymKey> {
  const kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
  const spec: cryptoFramework.PBKDF2Spec = {
    algName: 'PBKDF2',
    password: password,
    salt: salt,
    iterations: iterations,
    keySize: KEY_BYTES
  };
  const secret = await kdf.generateSecret(spec);
  const gen = cryptoFramework.createSymKeyGenerator('AES256');
  return await gen.convertKey({ data: secret.data });
}

export class WebDavPayloadCodec {
  public static isEncryptedEnvelope(rawText: string): boolean {
    try {
      const parsed = JSON.parse(rawText) as Record<string, Object>;
      return Boolean(parsed && parsed['encrypted'] === true);
    } catch {
      return false;
    }
  }

  public static async encodeSnapshot(snapshot: SyncSnapshotPayload, encryptionPassword: string): Promise<string> {
    const plainJson = JSON.stringify(snapshot);
    const pwd = encryptionPassword.trim();
    if (!pwd) {
      return plainJson;
    }
    const salt = randomBytes(SALT_BYTES);
    const nonce = randomBytes(NONCE_BYTES);
    const symKey = await deriveAesKey(pwd, salt, PBKDF2_ITERATIONS);
    const cipher = cryptoFramework.createCipher('AES256|GCM|PKCS7');
    const gcmParams: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: nonce },
      aad: { data: new Uint8Array(0) },
      authTag: { data: new Uint8Array(GCM_TAG_BYTES) }
    };
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcmParams);
    const encryptedPart = await cipher.update({ data: encodeUtf8(plainJson) });
    const finalTagPart = await cipher.doFinal(null);
    const ctBytes = encryptedPart ? encryptedPart.data : new Uint8Array(0);
    const tagBytes = finalTagPart ? finalTagPart.data : new Uint8Array(0);
    const combined = concatUint8(ctBytes, tagBytes);

    const envelope: EncryptedEnvelope = {
      format: WEBDAV_SYNC_FORMAT,
      version: WEBDAV_SYNC_VERSION,
      encrypted: true,
      kdf: 'pbkdf2-sha256',
      iterations: PBKDF2_ITERATIONS,
      cipher: 'aes-256-gcm',
      salt: toBase64(salt),
      nonce: toBase64(nonce),
      ciphertext: toBase64(combined)
    };
    return JSON.stringify(envelope);
  }

  public static async decodeSnapshot(rawText: string, encryptionPassword: string): Promise<SyncSnapshotPayload> {
    const parsed = JSON.parse(rawText) as Record<string, Object>;
    if (!parsed || typeof parsed !== 'object') {
      throw new Error('云端同步文件格式无效');
    }
    if (parsed['encrypted'] === true) {
      const pwd = encryptionPassword.trim();
      if (!pwd) {
        throw new Error('云端备份已启用端到端加密，请填写同步加密密码');
      }
      const saltB64 = String(parsed['salt'] || '');
      const nonceB64 = String(parsed['nonce'] || '');
      const combinedB64 = String(parsed['ciphertext'] || '');
      const iterations = Number(parsed['iterations'] || PBKDF2_ITERATIONS);
      if (!saltB64 || !nonceB64 || !combinedB64) {
        throw new Error('云端加密负载缺失关键字段');
      }
      const salt = fromBase64(saltB64);
      const nonce = fromBase64(nonceB64);
      const combined = fromBase64(combinedB64);
      if (combined.length <= GCM_TAG_BYTES) {
        throw new Error('云端加密数据已损坏');
      }
      const splitOffset = combined.length - GCM_TAG_BYTES;
      const cipherData = combined.slice(0, splitOffset);
      const authTag = combined.slice(splitOffset);
      const symKey = await deriveAesKey(pwd, salt, iterations);
      const cipher = cryptoFramework.createCipher('AES256|GCM|PKCS7');
      const gcmParams: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: nonce },
        aad: { data: new Uint8Array(0) },
        authTag: { data: authTag }
      };
      try {
        await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmParams);
        const plainPart = await cipher.update({ data: cipherData });
        const finalPart = await cipher.doFinal(null);
        const plainBytes = finalPart && finalPart.data.length > 0
          ? concatUint8(plainPart ? plainPart.data : new Uint8Array(0), finalPart.data)
          : (plainPart ? plainPart.data : new Uint8Array(0));
        const inner = JSON.parse(decodeUtf8(plainBytes)) as Record<string, Object>;
        return WebDavPayloadCodec.normalizeSnapshot(inner);
      } catch (_) {
        throw new Error('云端数据解密失败，请核对加密密码是否正确');
      }
    }
    return WebDavPayloadCodec.normalizeSnapshot(parsed);
  }

  private static normalizeSnapshot(raw: Record<string, Object>): SyncSnapshotPayload {
    const history: WatchHistoryItem[] = [];
    if (Array.isArray(raw['history'])) {
      const list = raw['history'] as Array<Record<string, Object>>;
      for (let i = 0; i < list.length; i++) {
        const h = list[i];
        if (!h) continue;
        const dramaId = String(h['dramaId'] || h['id'] || '');
        if (!dramaId) continue;
        history.push({
          dramaId: dramaId,
          dramaTitle: String(h['dramaTitle'] || h['title'] || ''),
          coverUrl: String(h['coverUrl'] || h['cover'] || ''),
          episodeIndex: Number(h['episodeIndex'] || 1),
          positionMs: Number(h['positionMs'] || 0),
          durationMs: Number(h['durationMs'] || 0),
          updatedAt: Number(h['updatedAt'] || 0)
        });
      }
    }

    const dramas: DramaItem[] = [];
    if (Array.isArray(raw['dramas'])) {
      const list = raw['dramas'] as Array<Record<string, Object>>;
      for (let i = 0; i < list.length; i++) {
        const d = list[i];
        if (!d) continue;
        const id = String(d['id'] || '');
        if (!id) continue;
        dramas.push({
          id: id,
          title: String(d['title'] || ''),
          coverUrl: String(d['coverUrl'] || d['cover'] || ''),
          remarks: String(d['remarks'] || ''),
          intro: String(d['intro'] || ''),
          episodeCount: Number(d['episodeCount'] || 0),
          source: String(d['source'] || 'hongguo')
        });
      }
    }

    const follows: string[] = [];
    if (Array.isArray(raw['follows'])) {
      const fList = raw['follows'] as Array<Object>;
      for (let i = 0; i < fList.length; i++) {
        const id = String(fList[i] || '').trim();
        if (id && follows.indexOf(id) < 0) follows.push(id);
      }
    }

    const deletedFollows: Record<string, number> = {};
    if (raw['deletedFollows'] && typeof raw['deletedFollows'] === 'object') {
      const df = raw['deletedFollows'] as Record<string, Object>;
      const keys = Object.keys(df);
      for (let i = 0; i < keys.length; i++) {
        const ts = Number(df[keys[i]] || 0);
        if (ts > 0) deletedFollows[keys[i]] = ts;
      }
    }

    const deletedHistory: Record<string, number> = {};
    if (raw['deletedHistory'] && typeof raw['deletedHistory'] === 'object') {
      const dh = raw['deletedHistory'] as Record<string, Object>;
      const keys = Object.keys(dh);
      for (let i = 0; i < keys.length; i++) {
        const ts = Number(dh[keys[i]] || 0);
        if (ts > 0) deletedHistory[keys[i]] = ts;
      }
    }

    const rawSettings = (raw['settings'] || {}) as Record<string, Object>;
    const rawMeta = (raw['meta'] || {}) as Record<string, Object>;
    return {
      format: String(raw['format'] || WEBDAV_SYNC_FORMAT),
      version: Number(raw['version'] || WEBDAV_SYNC_VERSION),
      encrypted: false,
      history: history,
      dramas: dramas,
      follows: follows,
      deletedFollows: deletedFollows,
      deletedHistory: deletedHistory,
      settings: {
        source: String(rawSettings['source'] || 'hongguo'),
        danmaku: rawSettings['danmaku'] !== undefined ? Boolean(rawSettings['danmaku']) : true,
        speed: Number(rawSettings['speed'] || 1.0),
        quality: Number(rawSettings['quality'] || 1080),
        autoAdvance: rawSettings['autoAdvance'] !== undefined ? Boolean(rawSettings['autoAdvance']) : true,
        verticalEpisodeSwipe: rawSettings['verticalEpisodeSwipe'] !== undefined ? Boolean(rawSettings['verticalEpisodeSwipe']) : true,
        quietEpisodeAdvance: Boolean(rawSettings['quietEpisodeAdvance']),
        updatedAt: Number(rawSettings['updatedAt'] || 0)
      },
      meta: {
        device: String(rawMeta['device'] || 'unknown'),
        updatedAtMs: Number(rawMeta['updatedAtMs'] || 0)
      }
    };
  }
}
