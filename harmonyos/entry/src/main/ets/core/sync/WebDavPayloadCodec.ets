import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { WatchHistoryItem } from '../store/LocalStore';
import { DramaItem } from '../../models/Drama';
import { WebDavSyncError } from './WebDavClient';

export const WEBDAV_SYNC_FORMAT: string = 'thl_webdav_sync';
export const WEBDAV_SYNC_VERSION: number = 1;
export const WEBDAV_MAX_HISTORY_COUNT: number = 200;
const PBKDF2_ITERATIONS: number = 100000;
const SALT_BYTES: number = 16;
const NONCE_BYTES: number = 12;
const KEY_BYTES: number = 32;
const GCM_TAG_BYTES: number = 16;

export interface SyncSettingsPayload {
  source: string;
  danmaku: boolean;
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
  followStates: Record<string, string>;
  deletedFollows: Record<string, number>;
  deletedHistory: Record<string, number>;
  settings: SyncSettingsPayload;
  meta: SyncMetaPayload;
  historySkipped?: boolean;
  dramasSkipped?: boolean;
}

export interface DecodedSyncSnapshot {
  snapshot: SyncSnapshotPayload;
  wasEncrypted: boolean;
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

export function toCanonicalDramaId(rawId: string, source: string = 'hongguo'): string {
  const trimmed = String(rawId || '').trim();
  if (!trimmed) return '';
  if (trimmed.indexOf(':') >= 0) {
    return trimmed;
  }
  const src = String(source || '').trim() || 'hongguo';
  if (trimmed.startsWith(`${src}_`)) {
    return `${src}:${trimmed.substring(src.length + 1)}`;
  }
  return `${src}:${trimmed}`;
}

export function extractCleanSourceId(rawId: string, source: string = 'hongguo'): string {
  const trimmed = String(rawId || '').trim();
  if (!trimmed) return '';
  const colonIdx = trimmed.indexOf(':');
  if (colonIdx >= 0) {
    return trimmed.substring(colonIdx + 1);
  }
  const src = String(source || '').trim() || 'hongguo';
  if (trimmed.startsWith(`${src}_`)) {
    return trimmed.substring(src.length + 1);
  }
  return trimmed;
}

export function toLocalDramaId(rawId: string): string {
  const trimmed = String(rawId || '').trim();
  if (!trimmed) return '';
  if (trimmed.startsWith('hongguo:')) {
    return trimmed.substring('hongguo:'.length);
  }
  return trimmed;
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

function parseTimestampMs(raw: Object | undefined): number {
  if (raw === undefined || raw === null) return 0;
  if (typeof raw === 'number') {
    if (!Number.isFinite(raw) || raw <= 0) return 0;
    return raw < 100000000000 ? Math.round(raw * 1000) : Math.round(raw);
  }
  const text = String(raw).trim();
  if (!text) return 0;
  if (/^\d+(\.\d+)?$/.test(text)) {
    const num = Number(text);
    return num < 100000000000 ? Math.round(num * 1000) : Math.round(num);
  }
  const parsed = Date.parse(text);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
}

function parseSecondsToMs(raw: Object | undefined): number {
  if (raw === undefined || raw === null) return 0;
  const num = Number(raw);
  if (!Number.isFinite(num) || num <= 0) return 0;
  return Math.max(0, Math.round(num * 1000));
}

function normalizeFollowStatusName(rawStatus: string): string {
  const lower = rawStatus.trim().toLowerCase();
  if (lower === 'watched' || lower === 'finished' || lower === 'completed') {
    return 'watched';
  }
  if (lower === 'watching') {
    return 'watching';
  }
  return 'planned';
}

function serializeDramaForFlutter(item: DramaItem, fallbackSource: string = 'hongguo'): Record<string, Object> {
  const src = (item.source && item.source.trim()) ? item.source.trim() : fallbackSource;
  const canonicalId = toCanonicalDramaId(item.id, src);
  const cleanId = extractCleanSourceId(canonicalId, src);
  const isHongguo = src === 'hongguo' || canonicalId.startsWith('hongguo:');
  const out: Record<string, Object> = {
    'metadataSchema': 1,
    'id': canonicalId,
    'source': src,
    'sourceId': cleanId,
    'title': item.title || '短剧',
    'description': item.intro || '',
    'cover': item.coverUrl || '',
    'episodes': Number(item.episodeCount || 0),
    'category': item.category || '',
    'vip': isHongguo ? false : false,
    'heat': item.heat || '',
    'views': '',
    'onlineDate': item.onlineDate || '',
    'tags': Array.isArray(item.tags) ? item.tags.slice() : [],
    'releaseStatus': item.releaseStatus || ''
  };
  if (item.contentType && item.contentType > 0) {
    out['contentType'] = item.contentType;
  }
  if (item.itemType && item.itemType > 0) {
    out['itemType'] = item.itemType;
  }
  return out;
}

function serializeHistoryForFlutter(
  h: WatchHistoryItem,
  dramaLookup: Map<string, DramaItem>,
  fallbackSource: string = 'hongguo'
): Record<string, Object> {
  const canonicalId = toCanonicalDramaId(h.dramaId, fallbackSource);
  const richDrama = dramaLookup.get(canonicalId);
  const src = (richDrama?.source && richDrama.source.trim()) ? richDrama.source.trim() : fallbackSource;
  const cleanId = extractCleanSourceId(canonicalId, src);
  const baseDrama: DramaItem = richDrama
    ? {
        id: canonicalId,
        title: richDrama.title || h.dramaTitle || '短剧',
        coverUrl: richDrama.coverUrl || h.coverUrl || '',
        remarks: richDrama.remarks || '',
        episodeCount: richDrama.episodeCount || 0,
        intro: richDrama.intro || '',
        tags: richDrama.tags || [],
        category: richDrama.category || '',
        source: src,
        heat: richDrama.heat || '',
        onlineDate: richDrama.onlineDate || '',
        releaseStatus: richDrama.releaseStatus || '',
        contentType: richDrama.contentType,
        itemType: richDrama.itemType
      }
    : {
        id: canonicalId,
        title: h.dramaTitle || '短剧',
        coverUrl: h.coverUrl || '',
        remarks: '',
        episodeCount: 0,
        intro: '',
        tags: [],
        category: '',
        source: src,
        heat: '',
        onlineDate: '',
        releaseStatus: ''
      };
  if (!baseDrama.coverUrl && h.coverUrl) {
    baseDrama.coverUrl = h.coverUrl;
  }
  const tsMs = h.updatedAt && h.updatedAt > 0 ? h.updatedAt : Date.now();
  return {
    'drama': serializeDramaForFlutter(baseDrama, src),
    'episode': h.episodeIndex > 0 ? h.episodeIndex : 1,
    'position': Math.max(0, Number(h.positionMs || 0)) / 1000.0,
    'duration': Math.max(0, Number(h.durationMs || 0)) / 1000.0,
    'updatedAt': new Date(tsMs).toISOString(),
    'sourceId': cleanId
  };
}

function parseDramaFromRaw(d: Record<string, Object>): DramaItem | null {
  let id = String(d['id'] || '').trim();
  let src = String(d['source'] || '').trim();
  const srcId = String(d['sourceId'] || '').trim();
  if (!src && id.indexOf(':') >= 0) {
    src = id.substring(0, id.indexOf(':'));
  }
  if (!src) {
    src = 'hongguo';
  }
  if (!id && srcId) {
    id = `${src}:${srcId}`;
  }
  const canonicalId = toCanonicalDramaId(id, src);
  if (!canonicalId) return null;
  const rawTags = d['tags'];
  const tags: string[] = [];
  if (Array.isArray(rawTags)) {
    for (let i = 0; i < rawTags.length; i++) {
      const t = String(rawTags[i] || '').trim();
      if (t) tags.push(t);
    }
  }
  const episodeCountRaw = d['episodes'] !== undefined ? d['episodes'] : d['episodeCount'];
  const epCount = Math.max(0, Math.round(Number(episodeCountRaw || 0)));
  const releaseStatus = String(d['releaseStatus'] || '');
  const remarksRaw = String(d['remarks'] || '');
  return {
    id: canonicalId,
    title: String(d['title'] || '短剧'),
    coverUrl: String(d['cover'] || d['coverUrl'] || ''),
    remarks: remarksRaw || (releaseStatus === 'upcoming' ? '待上线' : (epCount > 0 ? `全${epCount}集` : '')),
    intro: String(d['description'] || d['intro'] || ''),
    episodeCount: epCount,
    category: String(d['category'] || ''),
    tags: tags,
    heat: String(d['heat'] || ''),
    onlineDate: String(d['onlineDate'] || ''),
    releaseStatus: releaseStatus,
    contentType: d['contentType'] !== undefined ? Number(d['contentType']) : undefined,
    itemType: d['itemType'] !== undefined ? Number(d['itemType']) : undefined,
    source: src
  };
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
    const trimmedHistory = snapshot.history.slice(0, WEBDAV_MAX_HISTORY_COUNT);
    const dramaLookup = new Map<string, DramaItem>();
    for (let i = 0; i < snapshot.dramas.length; i++) {
      const d = snapshot.dramas[i];
      if (!d || !d.id) continue;
      const cid = toCanonicalDramaId(d.id, d.source || 'hongguo');
      dramaLookup.set(cid, d);
    }
    const orderedDramas = snapshot.dramas.slice().sort((a: DramaItem, b: DramaItem) => {
      return toCanonicalDramaId(a.id, a.source || 'hongguo').localeCompare(
        toCanonicalDramaId(b.id, b.source || 'hongguo')
      );
    });

    const historyArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < trimmedHistory.length; i++) {
      const h = trimmedHistory[i];
      if (!h || !h.dramaId) continue;
      historyArr.push(serializeHistoryForFlutter(h, dramaLookup, snapshot.settings.source || 'hongguo'));
    }

    const dramasArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < orderedDramas.length; i++) {
      const d = orderedDramas[i];
      if (!d || !d.id) continue;
      dramasArr.push(serializeDramaForFlutter(d, snapshot.settings.source || 'hongguo'));
    }

    const followsObj: Record<string, string> = {};
    const followIdSet = new Set<string>();
    for (let i = 0; i < snapshot.follows.length; i++) {
      const cid = toCanonicalDramaId(snapshot.follows[i], snapshot.settings.source || 'hongguo');
      if (cid) followIdSet.add(cid);
    }
    for (let i = 0; i < orderedDramas.length; i++) {
      const cid = toCanonicalDramaId(orderedDramas[i].id, orderedDramas[i].source || 'hongguo');
      if (cid) followIdSet.add(cid);
    }
    const sortedFollowKeys = Array.from(followIdSet).sort();
    for (let i = 0; i < sortedFollowKeys.length; i++) {
      const cid = sortedFollowKeys[i];
      const existingStatus = snapshot.followStates[cid] || snapshot.followStates[toLocalDramaId(cid)] || '';
      if (existingStatus) {
        followsObj[cid] = normalizeFollowStatusName(existingStatus);
      } else {
        const histMatch = trimmedHistory.find(
          (item: WatchHistoryItem) => toCanonicalDramaId(item.dramaId, snapshot.settings.source || 'hongguo') === cid
        );
        if (histMatch && histMatch.positionMs > 0) {
          const epTotal = dramaLookup.get(cid)?.episodeCount || 0;
          const finished = histMatch.durationMs > 1000 && histMatch.positionMs >= histMatch.durationMs - 1000;
          followsObj[cid] = (epTotal > 0 && finished && histMatch.episodeIndex >= epTotal) ? 'watched' : 'watching';
        } else {
          followsObj[cid] = 'planned';
        }
      }
    }

    const body: Record<string, Object> = {
      'format': WEBDAV_SYNC_FORMAT,
      'version': WEBDAV_SYNC_VERSION,
      'encrypted': false,
      'history': historyArr,
      'dramas': dramasArr,
      'follows': followsObj
    };

    const delFollowKeys = Object.keys(snapshot.deletedFollows).sort();
    if (delFollowKeys.length > 0) {
      const dfOut: Record<string, number> = {};
      for (let i = 0; i < delFollowKeys.length; i++) {
        const k = delFollowKeys[i];
        const ts = Number(snapshot.deletedFollows[k] || 0);
        const cid = toCanonicalDramaId(k, snapshot.settings.source || 'hongguo');
        if (cid && ts > 0) dfOut[cid] = ts;
      }
      if (Object.keys(dfOut).length > 0) {
        body['deletedFollows'] = dfOut;
      }
    }

    const delHistKeys = Object.keys(snapshot.deletedHistory).sort();
    if (delHistKeys.length > 0) {
      const dhOut: Record<string, number> = {};
      for (let i = 0; i < delHistKeys.length; i++) {
        const k = delHistKeys[i];
        const ts = Number(snapshot.deletedHistory[k] || 0);
        const cid = toCanonicalDramaId(k, snapshot.settings.source || 'hongguo');
        if (cid && ts > 0) dhOut[cid] = ts;
      }
      if (Object.keys(dhOut).length > 0) {
        body['deletedHistory'] = dhOut;
      }
    }

    const settingsTs = snapshot.settings.updatedAt > 0 ? snapshot.settings.updatedAt : Date.now();
    const settingsObj: Record<string, Object> = {
      'source': snapshot.settings.source || 'hongguo',
      'danmaku': Boolean(snapshot.settings.danmaku),
      'updatedAt': new Date(settingsTs).toISOString()
    };
    body['settings'] = settingsObj;

    const metaObj: Record<string, Object> = {
      'updatedAtMs': snapshot.meta.updatedAtMs > 0 ? snapshot.meta.updatedAtMs : Date.now()
    };
    if (snapshot.meta.device) {
      metaObj['device'] = snapshot.meta.device;
    }
    body['meta'] = metaObj;

    const plainJson = JSON.stringify(body);
    const pwd = encryptionPassword.trim();
    if (!pwd) {
      return plainJson;
    }

    const salt = randomBytes(SALT_BYTES);
    const nonce = randomBytes(NONCE_BYTES);
    const symKey = await deriveAesKey(pwd, salt, PBKDF2_ITERATIONS);
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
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

  private static async decryptPayloadBytes(
    symKey: cryptoFramework.SymKey,
    nonce: Uint8Array,
    cipherData: Uint8Array,
    authTag: Uint8Array,
    transformation: string
  ): Promise<Uint8Array> {
    const cipher = cryptoFramework.createCipher(transformation);
    const gcmParams: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: nonce },
      aad: { data: new Uint8Array(0) },
      authTag: { data: authTag }
    };
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmParams);
    const plainPart = await cipher.update({ data: cipherData });
    const finalPart = await cipher.doFinal(null);
    const p1 = plainPart && plainPart.data ? plainPart.data : new Uint8Array(0);
    const p2 = finalPart && finalPart.data ? finalPart.data : new Uint8Array(0);
    if (p2.length > 0) {
      return concatUint8(p1, p2);
    }
    return p1;
  }

  public static async decodeSnapshot(rawText: string, encryptionPassword: string): Promise<DecodedSyncSnapshot> {
    const trimmed = rawText.trim();
    if (!trimmed) {
      return {
        snapshot: WebDavPayloadCodec.normalizeSnapshot({}),
        wasEncrypted: false
      };
    }
    let parsed: Record<string, Object>;
    try {
      parsed = JSON.parse(trimmed) as Record<string, Object>;
    } catch (_) {
      throw new WebDavSyncError('云端同步文件不是有效的 JSON 格式', 'INVALID_FORMAT');
    }
    if (!parsed || typeof parsed !== 'object') {
      throw new WebDavSyncError('云端同步文件结构无效', 'INVALID_FORMAT');
    }
    if (parsed['encrypted'] === true) {
      const pwd = encryptionPassword.trim();
      if (!pwd) {
        throw new WebDavSyncError('云端备份已启用端到端加密，请输入同步加密口令后重试', 'ENCRYPTION_PASSWORD_REQUIRED');
      }
      const cipherName = String(parsed['cipher'] || '');
      const kdfName = String(parsed['kdf'] || '');
      if (cipherName !== 'aes-256-gcm' || kdfName !== 'pbkdf2-sha256') {
        throw new WebDavSyncError('不支持的云端加密算法格式', 'UNSUPPORTED_CIPHER');
      }
      const saltB64 = String(parsed['salt'] || '');
      const nonceB64 = String(parsed['nonce'] || '');
      const combinedB64 = String(parsed['ciphertext'] || '');
      const iterations = Math.round(Number(parsed['iterations'] || 0));
      if (!saltB64 || !nonceB64 || !combinedB64 || iterations < 1000 || iterations > 1000000) {
        throw new WebDavSyncError('云端加密头参数无效', 'INVALID_FORMAT');
      }
      const salt = fromBase64(saltB64);
      const nonce = fromBase64(nonceB64);
      const combined = fromBase64(combinedB64);
      if (combined.length <= GCM_TAG_BYTES) {
        throw new WebDavSyncError('云端密文数据已损坏', 'INVALID_FORMAT');
      }
      const splitOffset = combined.length - GCM_TAG_BYTES;
      const cipherData = combined.slice(0, splitOffset);
      const authTag = combined.slice(splitOffset);
      const symKey = await deriveAesKey(pwd, salt, iterations);

      let plainBytes: Uint8Array;
      try {
        plainBytes = await WebDavPayloadCodec.decryptPayloadBytes(
          symKey,
          nonce,
          cipherData,
          authTag,
          'AES256|GCM|NoPadding'
        );
      } catch (_) {
        try {
          plainBytes = await WebDavPayloadCodec.decryptPayloadBytes(
            symKey,
            nonce,
            cipherData,
            authTag,
            'AES256|GCM|PKCS7'
          );
        } catch (_) {
          throw new WebDavSyncError('加密口令错误或云端数据已损坏，无法解密', 'ENCRYPTION_WRONG_PASSWORD');
        }
      }
      try {
        const inner = JSON.parse(decodeUtf8(plainBytes)) as Record<string, Object>;
        if (!inner || typeof inner !== 'object') {
          throw new WebDavSyncError('解密后的同步内容无效', 'INVALID_FORMAT');
        }
        return {
          snapshot: WebDavPayloadCodec.normalizeSnapshot(inner),
          wasEncrypted: true
        };
      } catch (e) {
        if (e instanceof WebDavSyncError) throw e;
        throw new WebDavSyncError('加密口令错误或云端数据已损坏，无法解密', 'ENCRYPTION_WRONG_PASSWORD');
      }
    }
    return {
      snapshot: WebDavPayloadCodec.normalizeSnapshot(parsed),
      wasEncrypted: false
    };
  }

  private static normalizeSnapshot(raw: Record<string, Object>): SyncSnapshotPayload {
    const history: WatchHistoryItem[] = [];
    let historySkipped = false;
    if (Array.isArray(raw['history'])) {
      const list = raw['history'] as Array<Record<string, Object>>;
      for (let i = 0; i < list.length; i++) {
        const h = list[i];
        if (!h || typeof h !== 'object') {
          historySkipped = true;
          continue;
        }
        // 支持 Flutter 端 WatchEntry ({ drama, episode, position(秒), duration(秒), updatedAt(ISO) })
        // 同时向下兼容旧鸿蒙端扁平格式 ({ dramaId, dramaTitle, coverUrl, episodeIndex, positionMs, durationMs, updatedAt(ms) })
        const dramaObj = (h['drama'] && typeof h['drama'] === 'object')
          ? parseDramaFromRaw(h['drama'] as Record<string, Object>)
          : null;
        const rawId = dramaObj ? dramaObj.id : String(h['dramaId'] || h['id'] || '').trim();
        const canonicalId = toCanonicalDramaId(rawId, dramaObj?.source || 'hongguo');
        if (!canonicalId) {
          historySkipped = true;
          continue;
        }
        const dramaTitle = dramaObj ? dramaObj.title : String(h['dramaTitle'] || h['title'] || '短剧');
        const coverUrl = dramaObj ? dramaObj.coverUrl : String(h['coverUrl'] || h['cover'] || '');
        const epRaw = h['episode'] !== undefined ? h['episode'] : h['episodeIndex'];
        const episodeIndex = Math.max(1, Math.round(Number(epRaw || 1)));
        const posMs = h['positionMs'] !== undefined
          ? Math.max(0, Math.round(Number(h['positionMs'] || 0)))
          : parseSecondsToMs(h['position']);
        const durMs = h['durationMs'] !== undefined
          ? Math.max(0, Math.round(Number(h['durationMs'] || 0)))
          : parseSecondsToMs(h['duration']);
        const updatedAtMs = parseTimestampMs(h['updatedAt']);

        history.push({
          dramaId: canonicalId,
          dramaTitle: dramaTitle,
          coverUrl: coverUrl,
          episodeIndex: episodeIndex,
          positionMs: posMs,
          durationMs: durMs,
          updatedAt: updatedAtMs
        });
      }
      if (history.length > WEBDAV_MAX_HISTORY_COUNT) {
        history.sort((a: WatchHistoryItem, b: WatchHistoryItem) => (b.updatedAt || 0) - (a.updatedAt || 0));
        history.splice(WEBDAV_MAX_HISTORY_COUNT);
      }
    }

    const dramas: DramaItem[] = [];
    let dramasSkipped = false;
    if (Array.isArray(raw['dramas'])) {
      const list = raw['dramas'] as Array<Record<string, Object>>;
      for (let i = 0; i < list.length; i++) {
        const d = list[i];
        if (!d || typeof d !== 'object') {
          dramasSkipped = true;
          continue;
        }
        const parsedDrama = parseDramaFromRaw(d);
        if (!parsedDrama) {
          dramasSkipped = true;
          continue;
        }
        dramas.push(parsedDrama);
      }
    }

    const follows: string[] = [];
    const followStates: Record<string, string> = {};
    const addFollow = (rawId: string, rawState?: string) => {
      const cid = toCanonicalDramaId(rawId, 'hongguo');
      if (!cid) return;
      if (follows.indexOf(cid) < 0) {
        follows.push(cid);
      }
      if (rawState) {
        followStates[cid] = normalizeFollowStatusName(rawState);
      }
    };

    const rawFollows = raw['follows'];
    if (Array.isArray(rawFollows)) {
      const fList = rawFollows as Array<Object>;
      for (let i = 0; i < fList.length; i++) {
        addFollow(String(fList[i] || ''));
      }
    } else if (rawFollows && typeof rawFollows === 'object') {
      const fMap = rawFollows as Record<string, Object>;
      const keys = Object.keys(fMap);
      for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        const val = fMap[key];
        if (typeof val === 'string') {
          addFollow(key, val);
        } else if (val && typeof val === 'object') {
          const obj = val as Record<string, Object>;
          addFollow(key, String(obj['status'] || 'planned'));
        } else {
          addFollow(key, 'planned');
        }
      }
    }
    for (let i = 0; i < dramas.length; i++) {
      if (dramas[i].id && follows.indexOf(dramas[i].id) < 0) {
        follows.push(dramas[i].id);
      }
    }

    const deletedFollows: Record<string, number> = {};
    const rawDelFollows = raw['deletedFollows'] !== undefined ? raw['deletedFollows'] : raw['deleted'];
    if (Array.isArray(rawDelFollows)) {
      const now = Date.now();
      const arr = rawDelFollows as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const cid = toCanonicalDramaId(String(arr[i] || ''), 'hongguo');
        if (cid) deletedFollows[cid] = now;
      }
    } else if (rawDelFollows && typeof rawDelFollows === 'object') {
      const df = rawDelFollows as Record<string, Object>;
      const keys = Object.keys(df);
      for (let i = 0; i < keys.length; i++) {
        const cid = toCanonicalDramaId(keys[i], 'hongguo');
        const ts = parseTimestampMs(df[keys[i]]);
        if (cid && ts > 0) deletedFollows[cid] = ts;
      }
    }

    const deletedHistory: Record<string, number> = {};
    const rawDelHistory = raw['deletedHistory'];
    if (Array.isArray(rawDelHistory)) {
      const now = Date.now();
      const arr = rawDelHistory as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const cid = toCanonicalDramaId(String(arr[i] || ''), 'hongguo');
        if (cid) deletedHistory[cid] = now;
      }
    } else if (rawDelHistory && typeof rawDelHistory === 'object') {
      const dh = rawDelHistory as Record<string, Object>;
      const keys = Object.keys(dh);
      for (let i = 0; i < keys.length; i++) {
        const cid = toCanonicalDramaId(keys[i], 'hongguo');
        const ts = parseTimestampMs(dh[keys[i]]);
        if (cid && ts > 0) deletedHistory[cid] = ts;
      }
    }

    const emptyRec: Record<string, Object> = {};
    const rawSettings = (raw['settings'] && typeof raw['settings'] === 'object')
      ? raw['settings'] as Record<string, Object>
      : emptyRec;
    const rawMeta = (raw['meta'] && typeof raw['meta'] === 'object')
      ? raw['meta'] as Record<string, Object>
      : emptyRec;

    return {
      format: String(raw['format'] || WEBDAV_SYNC_FORMAT),
      version: Number(raw['version'] || WEBDAV_SYNC_VERSION),
      encrypted: false,
      history: history,
      dramas: dramas,
      follows: follows,
      followStates: followStates,
      deletedFollows: deletedFollows,
      deletedHistory: deletedHistory,
      settings: {
        source: String(rawSettings['source'] || 'hongguo'),
        danmaku: rawSettings['danmaku'] !== undefined ? Boolean(rawSettings['danmaku']) : true,
        updatedAt: parseTimestampMs(rawSettings['updatedAt'])
      },
      meta: {
        device: String(rawMeta['device'] || 'unknown'),
        updatedAtMs: parseTimestampMs(rawMeta['updatedAtMs'])
      },
      historySkipped: historySkipped,
      dramasSkipped: dramasSkipped
    };
  }
}
