import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import { decryptAes128Cbc } from '../player/AesCbcHelper';
import { hexToBytes } from '../../common/CoverDecoder';

interface HlsKey {
  method: string;
  uri: string;
  iv: Uint8Array | null;
}

interface HlsSegment {
  uri: string;
  sequence: number;
  duration: string;
  key: HlsKey | null;
}

interface HlsPlaylist {
  mediaSequence: number;
  targetDuration: number;
  initMapUri: string;
  segments: HlsSegment[];
}

export interface HlsDownloadResult {
  filePath: string;
  totalBytes: number;
}

export type HlsProgressCallback = (progress: number, downloadedBytes: number, estimatedTotal: number, speedText: string) => void;

export class HlsDownloadController {
  public cancelled: boolean = false;
  private requests: Set<http.HttpRequest> = new Set();

  public track(req: http.HttpRequest): void {
    this.requests.add(req);
  }

  public untrack(req: http.HttpRequest): void {
    this.requests.delete(req);
  }

  public cancel(): void {
    this.cancelled = true;
    this.requests.forEach((req: http.HttpRequest) => {
      try { req.destroy(); } catch (_) {}
    });
    this.requests.clear();
  }
}

export function looksLikeHlsUrl(url: string, mimeHint: string = ''): boolean {
  const lowerUrl = (url || '').toLowerCase();
  const pathOnly = lowerUrl.split('?')[0].split('#')[0];
  const lowerMime = (mimeHint || '').toLowerCase();
  return pathOnly.endsWith('.m3u8') || pathOnly.indexOf('.m3u8') >= 0 || lowerMime.indexOf('mpegurl') >= 0;
}

function resolveRelativeUrl(baseUrl: string, ref: string): string {
  const trimmed = ref.trim();
  if (!trimmed) return baseUrl;
  if (/^https?:\/\//i.test(trimmed)) return trimmed;
  const schemeMatch = /^(https?:)\/\/([^/?#]+)(\/[^?#]*)?/i.exec(baseUrl);
  if (!schemeMatch) return trimmed;
  const scheme = schemeMatch[1];
  const host = schemeMatch[2];
  const basePath = schemeMatch[3] || '/';
  if (trimmed.startsWith('//')) {
    return `${scheme}${trimmed}`;
  }
  if (trimmed.startsWith('/')) {
    return `${scheme}//${host}${trimmed}`;
  }
  const slashIdx = basePath.lastIndexOf('/');
  const dirPath = slashIdx >= 0 ? basePath.substring(0, slashIdx + 1) : '/';
  const combined = `${dirPath}${trimmed}`;
  const parts = combined.split('/');
  const stack: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const seg = parts[i];
    if (seg === '' || seg === '.') continue;
    if (seg === '..') {
      if (stack.length > 0) stack.pop();
    } else {
      stack.push(seg);
    }
  }
  return `${scheme}//${host}/${stack.join('/')}`;
}

function sequenceIv(sequence: number): Uint8Array {
  const iv = new Uint8Array(16);
  let value = sequence;
  for (let i = 15; i >= 8 && value > 0; i--) {
    iv[i] = value & 0xff;
    value = Math.floor(value / 256);
  }
  return iv;
}

function parseHexIv(hex: string): Uint8Array {
  const clean = hex.trim();
  const padded = clean.length >= 32 ? clean.substring(clean.length - 32) : '0'.repeat(32 - clean.length) + clean;
  return hexToBytes(padded);
}

function pickBestVariantUrl(baseUrl: string, content: string): string {
  const lines = content.split(/\r?\n/);
  let bestUrl = '';
  let bestBandwidth = -1;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
    const bwMatch = /BANDWIDTH=(\d+)/.exec(line);
    const bw = bwMatch ? parseInt(bwMatch[1], 10) : 0;
    for (let j = i + 1; j < lines.length; j++) {
      const next = lines[j].trim();
      if (!next || next.startsWith('#')) continue;
      if (bw >= bestBandwidth) {
        bestBandwidth = bw;
        bestUrl = resolveRelativeUrl(baseUrl, next);
      }
      i = j;
      break;
    }
  }
  return bestUrl;
}

function parseMediaPlaylist(baseUrl: string, content: string): HlsPlaylist {
  const lines = content.split(/\r?\n/);
  let mediaSequence = 0;
  let targetDuration = 10;
  let initMapUri = '';
  let currentKey: HlsKey | null = null;
  let nextDuration = '10.0';
  const segments: HlsSegment[] = [];

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line) continue;
    if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
      mediaSequence = parseInt(line.substring('#EXT-X-MEDIA-SEQUENCE:'.length), 10) || 0;
    } else if (line.startsWith('#EXT-X-TARGETDURATION:')) {
      targetDuration = parseInt(line.substring('#EXT-X-TARGETDURATION:'.length), 10) || 10;
    } else if (line.startsWith('#EXT-X-MAP:')) {
      const uriMatch = /URI="([^"]+)"/.exec(line);
      if (uriMatch) {
        initMapUri = resolveRelativeUrl(baseUrl, uriMatch[1]);
      }
    } else if (line.startsWith('#EXT-X-KEY:')) {
      const methodMatch = /METHOD=([^,\s]+)/.exec(line);
      const method = (methodMatch ? methodMatch[1] : 'NONE').toUpperCase();
      if (method === 'NONE') {
        currentKey = null;
      } else {
        const uriMatch = /URI="([^"]+)"/.exec(line);
        const ivMatch = /IV=0[xX]([0-9a-fA-F]+)/.exec(line);
        currentKey = {
          method: method,
          uri: uriMatch ? resolveRelativeUrl(baseUrl, uriMatch[1]) : '',
          iv: ivMatch ? parseHexIv(ivMatch[1]) : null
        };
      }
    } else if (line.startsWith('#EXTINF:')) {
      const commaIdx = line.indexOf(',');
      const rawDur = commaIdx > 8 ? line.substring(8, commaIdx) : line.substring(8);
      if (rawDur.trim()) nextDuration = rawDur.trim();
    } else if (!line.startsWith('#')) {
      segments.push({
        uri: resolveRelativeUrl(baseUrl, line),
        sequence: mediaSequence + segments.length,
        duration: nextDuration,
        key: currentKey
      });
    }
  }

  return {
    mediaSequence: mediaSequence,
    targetDuration: targetDuration,
    initMapUri: initMapUri,
    segments: segments
  };
}

function decodeUtf8Bytes(bytes: Uint8Array): string {
  let raw = '';
  for (let i = 0; i < bytes.length; i++) {
    raw += String.fromCharCode(bytes[i]);
  }
  try {
    return decodeURIComponent(escape(raw));
  } catch (_) {
    return raw;
  }
}

async function fetchBinaryWithRetry(
  url: string,
  headers: Record<string, string>,
  controller: HlsDownloadController,
  retries: number = 2
): Promise<Uint8Array> {
  let lastErr: Error | null = null;
  for (let attempt = 0; attempt <= retries; attempt++) {
    if (controller.cancelled) {
      throw new Error('下载已取消');
    }
    const req = http.createHttp();
    controller.track(req);
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        header: headers,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 15000,
        readTimeout: 45000
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300 || !(resp.result instanceof ArrayBuffer)) {
        throw new Error(`HTTP ${resp.responseCode}`);
      }
      return new Uint8Array(resp.result as ArrayBuffer);
    } catch (e) {
      lastErr = e instanceof Error ? e : new Error(String(e));
      if (controller.cancelled || attempt >= retries) {
        throw lastErr;
      }
      await new Promise<void>((resolve) => setTimeout(resolve, 300 * (attempt + 1)));
    } finally {
      controller.untrack(req);
      try { req.destroy(); } catch (_) {}
    }
  }
  throw lastErr ?? new Error('网络请求失败');
}

function removeDirRecursive(dirPath: string): void {
  try {
    if (!fs.accessSync(dirPath)) return;
    const names = fs.listFileSync(dirPath);
    for (let i = 0; i < names.length; i++) {
      const full = `${dirPath}/${names[i]}`;
      try {
        const stat = fs.statSync(full);
        if (stat.isDirectory()) {
          removeDirRecursive(full);
        } else {
          fs.unlinkSync(full);
        }
      } catch (_) {}
    }
    fs.rmdirSync(dirPath);
  } catch (_) {}
}

export async function downloadHlsToFile(
  playlistUrl: string,
  headers: Record<string, string>,
  downloadsDir: string,
  safeBaseName: string,
  controller: HlsDownloadController,
  onProgress: HlsProgressCallback,
  initialPlaylistText: string = ''
): Promise<HlsDownloadResult> {
  let currentUrl = playlistUrl;
  let playlistText = initialPlaylistText;
  if (!playlistText) {
    const raw = await fetchBinaryWithRetry(currentUrl, headers, controller);
    playlistText = decodeUtf8Bytes(raw);
  }
  if (controller.cancelled) {
    throw new Error('下载已取消');
  }

  for (let depth = 0; depth < 3; depth++) {
    if (playlistText.indexOf('#EXT-X-STREAM-INF') < 0) break;
    const variantUrl = pickBestVariantUrl(currentUrl, playlistText);
    if (!variantUrl) break;
    currentUrl = variantUrl;
    const raw = await fetchBinaryWithRetry(currentUrl, headers, controller);
    playlistText = decodeUtf8Bytes(raw);
    if (controller.cancelled) {
      throw new Error('下载已取消');
    }
  }

  const parsed = parseMediaPlaylist(currentUrl, playlistText);
  if (parsed.segments.length === 0) {
    throw new Error('HLS 清单未包含可用媒体分片');
  }

  const workDir = `${downloadsDir}/${safeBaseName}_hls`;
  try {
    if (!fs.accessSync(workDir)) {
      fs.mkdirSync(workDir, true);
    }
  } catch (_) {}

  try {
    const keyCache: Map<string, Uint8Array> = new Map();
    for (let i = 0; i < parsed.segments.length; i++) {
      const key = parsed.segments[i].key;
      if (!key || key.method !== 'AES-128' || !key.uri) continue;
      if (!keyCache.has(key.uri)) {
        const keyBytes = await fetchBinaryWithRetry(key.uri, headers, controller);
        if (keyBytes.length !== 16) {
          throw new Error(`HLS 解密密钥长度无效 (${keyBytes.length})`);
        }
        keyCache.set(key.uri, keyBytes);
      }
      if (controller.cancelled) {
        throw new Error('下载已取消');
      }
    }

    let initPath = '';
    if (parsed.initMapUri) {
      const initBytes = await fetchBinaryWithRetry(parsed.initMapUri, headers, controller);
      initPath = `${workDir}/init.mp4`;
      const f = fs.openSync(initPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(f.fd, initBytes.buffer.slice(initBytes.byteOffset, initBytes.byteOffset + initBytes.byteLength));
      } finally {
        fs.closeSync(f);
      }
    }

    const totalSegments = parsed.segments.length;
    const localPaths: string[] = new Array<string>(totalSegments).fill('');
    let completed = 0;
    let downloadedBytes = 0;
    let cursor = 0;
    const startTs = Date.now();
    let lastEmit = 0;

    const worker = async (): Promise<void> => {
      while (!controller.cancelled) {
        const segIdx = cursor++;
        if (segIdx >= totalSegments) break;
        const seg = parsed.segments[segIdx];
        const segPath = `${workDir}/seg_${String(segIdx).padStart(5, '0')}.ts`;
        let reused = false;
        try {
          if (fs.accessSync(segPath)) {
            const st = fs.statSync(segPath);
            if (st.size > 0) {
              downloadedBytes += st.size;
              localPaths[segIdx] = segPath;
              completed++;
              reused = true;
            }
          }
        } catch (_) {}

        if (!reused) {
          let segBytes = await fetchBinaryWithRetry(seg.uri, headers, controller);
          if (controller.cancelled) return;
          if (seg.key && seg.key.method === 'AES-128' && seg.key.uri) {
            const keyBytes = keyCache.get(seg.key.uri);
            if (keyBytes) {
              const iv = seg.key.iv ?? sequenceIv(seg.sequence);
              segBytes = await decryptAes128Cbc(segBytes, keyBytes, iv);
            }
          }
          const outFile = fs.openSync(segPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          try {
            fs.writeSync(outFile.fd, segBytes.buffer.slice(segBytes.byteOffset, segBytes.byteOffset + segBytes.byteLength));
          } finally {
            fs.closeSync(outFile);
          }
          downloadedBytes += segBytes.length;
          localPaths[segIdx] = segPath;
          completed++;
        }

        const now = Date.now();
        if (now - lastEmit >= 350 || completed === totalSegments) {
          lastEmit = now;
          const pct = Math.min(90, Math.max(5, Math.round(5 + 85 * (completed / totalSegments))));
          const estTotal = Math.round((downloadedBytes / Math.max(1, completed)) * totalSegments);
          const elapsedSec = Math.max(0.2, (now - startTs) / 1000);
          const kbps = Math.round((downloadedBytes / 1024) / elapsedSec);
          const speedStr = kbps > 1024 ? `${(kbps / 1024).toFixed(1)} MB/s` : `${kbps} KB/s`;
          onProgress(pct, downloadedBytes, estTotal, `${speedStr} (${completed}/${totalSegments})`);
        }
      }
    };

    const concurrency = Math.min(4, totalSegments);
    const workers: Promise<void>[] = [];
    for (let w = 0; w < concurrency; w++) {
      workers.push(worker());
    }
    await Promise.all(workers);
    if (controller.cancelled) {
      throw new Error('下载已取消');
    }

    onProgress(93, downloadedBytes, downloadedBytes, '合并封装中...');
    const targetExt = initPath ? '.mp4' : '.ts';
    const partPath = `${downloadsDir}/${safeBaseName}${targetExt}.part`;
    const finalPath = `${downloadsDir}/${safeBaseName}${targetExt}`;

    const out = fs.openSync(partPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    const copyBuf = new ArrayBuffer(256 * 1024);
    let writtenBytes = 0;
    try {
      const appendFile = (srcPath: string): void => {
        const src = fs.openSync(srcPath, fs.OpenMode.READ_ONLY);
        try {
          let readLen = fs.readSync(src.fd, copyBuf);
          while (readLen > 0) {
            fs.writeSync(out.fd, copyBuf, { length: readLen });
            writtenBytes += readLen;
            readLen = fs.readSync(src.fd, copyBuf);
          }
        } finally {
          fs.closeSync(src);
        }
      };
      if (initPath) {
        appendFile(initPath);
      }
      for (let i = 0; i < totalSegments; i++) {
        if (controller.cancelled) {
          throw new Error('下载已取消');
        }
        if (!localPaths[i]) {
          throw new Error(`第 ${i + 1} 个分片缺失`);
        }
        appendFile(localPaths[i]);
      }
    } finally {
      fs.closeSync(out);
    }

    try {
      if (fs.accessSync(finalPath)) {
        fs.unlinkSync(finalPath);
      }
    } catch (_) {}
    fs.renameSync(partPath, finalPath);
    return {
      filePath: finalPath,
      totalBytes: writtenBytes
    };
  } finally {
    if (!controller.cancelled) {
      removeDirRecursive(workDir);
    }
  }
}
