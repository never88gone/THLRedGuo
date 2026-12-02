@Concurrent
export function decryptCencBufferTask(buffer: ArrayBuffer, keyHex: string): ArrayBuffer {
  if (!keyHex || keyHex.length !== 32) {
    return buffer;
  }

  const data = new Uint8Array(buffer);

  const SBOX = new Uint8Array([
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16
  ]);

  const RCON = new Uint32Array([
    0x01000000, 0x02000000, 0x04000000, 0x08000000, 0x10000000,
    0x20000000, 0x40000000, 0x80000000, 0x1b000000, 0x36000000
  ]);

  const T0 = new Uint32Array(256);
  const T1 = new Uint32Array(256);
  const T2 = new Uint32Array(256);
  const T3 = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    const s = SBOX[i];
    const s2 = ((s << 1) ^ (((s >> 7) & 1) * 0x1b)) & 0xff;
    const s3 = s2 ^ s;
    T0[i] = ((s2 << 24) | (s << 16) | (s << 8) | s3) >>> 0;
    T1[i] = ((s3 << 24) | (s2 << 16) | (s << 8) | s) >>> 0;
    T2[i] = ((s << 24) | (s3 << 16) | (s2 << 8) | s) >>> 0;
    T3[i] = ((s << 24) | (s << 16) | (s3 << 8) | s2) >>> 0;
  }

  const key = new Uint8Array(16);
  for (let i = 0; i < 16; i++) {
    key[i] = parseInt(keyHex.substring(i * 2, i * 2 + 2), 16);
  }

  const rk = new Uint32Array(44);
  for (let i = 0; i < 4; i++) {
    rk[i] = ((key[i * 4] << 24) | (key[i * 4 + 1] << 16) | (key[i * 4 + 2] << 8) | key[i * 4 + 3]) >>> 0;
  }
  for (let i = 4; i < 44; i++) {
    let temp = rk[i - 1];
    if (i % 4 === 0) {
      const rot = ((temp << 8) | (temp >>> 24)) >>> 0;
      const sub = ((SBOX[rot >>> 24] << 24) | (SBOX[(rot >>> 16) & 0xff] << 16) | (SBOX[(rot >>> 8) & 0xff] << 8) | SBOX[rot & 0xff]) >>> 0;
      temp = (sub ^ RCON[(i / 4) - 1]) >>> 0;
    }
    rk[i] = (rk[i - 4] ^ temp) >>> 0;
  }

  const read32 = (off: number): number => {
    return ((data[off] << 24) | (data[off + 1] << 16) | (data[off + 2] << 8) | data[off + 3]) >>> 0;
  };

  const read16 = (off: number): number => {
    return (data[off] << 8) | data[off + 1];
  };

  const fourCC = (off: number): string => {
    return String.fromCharCode(data[off], data[off + 1], data[off + 2], data[off + 3]);
  };

  const writeFourCC = (off: number, cc: string): void => {
    data[off] = cc.charCodeAt(0);
    data[off + 1] = cc.charCodeAt(1);
    data[off + 2] = cc.charCodeAt(2);
    data[off + 3] = cc.charCodeAt(3);
  };

  const parseBoxes = (start: number, end: number): number[] => {
    const out: number[] = [];
    let cursor = start;
    while (cursor < end) {
      if (cursor + 8 > end) break;
      const rawSize = read32(cursor);
      const header = rawSize === 1 ? 16 : 8;
      if (cursor + header > end) break;
      const size = rawSize === 1 ? read32(cursor + 12) : rawSize === 0 ? end - cursor : rawSize;
      if (size < header || cursor + size > end) break;
      out.push(cursor, cursor + header, cursor + size);
      cursor += size;
    }
    return out;
  };

  const findChild = (parentPayload: number, parentEnd: number, targetType: string): number[] => {
    const boxes = parseBoxes(parentPayload, parentEnd);
    for (let i = 0; i < boxes.length; i += 3) {
      if (fourCC(boxes[i] + 4) === targetType) {
        return [boxes[i], boxes[i + 1], boxes[i + 2]];
      }
    }
    return [];
  };

  const moov = findChild(0, data.length, 'moov');
  if (moov.length === 0) {
    return buffer;
  }

  const moovBoxes = parseBoxes(moov[1], moov[2]);
  const regOffset: number[] = [];
  const regCount: number[] = [];
  const regCipherOffset: number[] = [];
  const regW0: number[] = [];
  const regW1: number[] = [];
  const regW2: number[] = [];
  const regW3: number[] = [];

  for (let t = 0; t < moovBoxes.length; t += 3) {
    if (fourCC(moovBoxes[t] + 4) !== 'trak') continue;
    const mdia = findChild(moovBoxes[t + 1], moovBoxes[t + 2], 'mdia');
    if (mdia.length === 0) continue;
    const minf = findChild(mdia[1], mdia[2], 'minf');
    if (minf.length === 0) continue;
    const stbl = findChild(minf[1], minf[2], 'stbl');
    if (stbl.length === 0) continue;

    const stblBoxes = parseBoxes(stbl[1], stbl[2]);
    let stsdStart = -1;
    let stsdPayload = -1;
    let stsdEnd = -1;
    let stszPayload = -1;
    let stscPayload = -1;
    let offPayload = -1;
    let offIs64 = false;
    let sencPayload = -1;

    for (let i = 0; i < stblBoxes.length; i += 3) {
      const bt = fourCC(stblBoxes[i] + 4);
      if (bt === 'stsd') {
        stsdStart = stblBoxes[i];
        stsdPayload = stblBoxes[i + 1];
        stsdEnd = stblBoxes[i + 2];
      } else if (bt === 'stsz') {
        stszPayload = stblBoxes[i + 1];
      } else if (bt === 'stsc') {
        stscPayload = stblBoxes[i + 1];
      } else if (bt === 'stco' || bt === 'co64') {
        offPayload = stblBoxes[i + 1];
        offIs64 = bt === 'co64';
      } else if (bt === 'senc') {
        sencPayload = stblBoxes[i + 1];
      }
    }

    if (stsdStart < 0) continue;
    const descs = parseBoxes(stsdPayload + 8, stsdEnd);
    if (descs.length < 3) continue;
    const entryStart = descs[0];
    const entryEnd = descs[2];
    const entryType = fourCC(entryStart + 4);
    if (entryType !== 'encv' && entryType !== 'enca') continue;

    const extStart = entryStart + (entryType === 'encv' ? 86 : 36);
    const sinf = findChild(extStart, entryEnd, 'sinf');
    if (sinf.length === 0) continue;
    const frma = findChild(sinf[1], sinf[2], 'frma');
    if (frma.length === 0) continue;

    let ivSize = 8;
    const schi = findChild(sinf[1], sinf[2], 'schi');
    if (schi.length > 0) {
      const tenc = findChild(schi[1], schi[2], 'tenc');
      if (tenc.length > 0 && tenc[1] + 7 < tenc[2]) {
        ivSize = data[tenc[1] + 7];
      }
    }

    const origCodec = fourCC(frma[1]);
    writeFourCC(entryStart + 4, origCodec);
    writeFourCC(sinf[0] + 4, 'free');

    if (stszPayload < 0 || stscPayload < 0 || offPayload < 0 || sencPayload < 0) continue;

    const uniform = read32(stszPayload + 4);
    const sampleCount = read32(stszPayload + 8);
    const sampleSizes = new Uint32Array(sampleCount);
    for (let i = 0; i < sampleCount; i++) {
      sampleSizes[i] = uniform > 0 ? uniform : read32(stszPayload + 12 + i * 4);
    }

    const mappingCount = read32(stscPayload + 4);
    const mapChunks = new Uint32Array(mappingCount);
    const mapSamples = new Uint32Array(mappingCount);
    for (let i = 0; i < mappingCount; i++) {
      const p = stscPayload + 8 + i * 12;
      mapChunks[i] = read32(p);
      mapSamples[i] = read32(p + 4);
    }

    const width = offIs64 ? 8 : 4;
    const chunks = read32(offPayload + 4);
    const sampleOffsets = new Uint32Array(sampleCount);
    let sampleIdx = 0;
    let mapIndex = 0;
    for (let chunk = 1; chunk <= chunks; chunk++) {
      while (mapIndex + 1 < mappingCount && mapChunks[mapIndex + 1] <= chunk) {
        mapIndex++;
      }
      const p = offPayload + 8 + (chunk - 1) * width;
      let offset = offIs64 ? read32(p + 4) : read32(p);
      const spc = mapSamples[mapIndex];
      for (let s = 0; s < spc; s++) {
        if (sampleIdx >= sampleCount) break;
        sampleOffsets[sampleIdx] = offset;
        offset += sampleSizes[sampleIdx];
        sampleIdx++;
      }
    }

    const sencFlags = read32(sencPayload) & 0x00ffffff;
    let cursor = sencPayload + 4;
    if (sencFlags & 1) {
      cursor += 20;
    }
    cursor += 4;

    const iv = new Uint8Array(16);
    for (let s = 0; s < sampleCount; s++) {
      iv.fill(0);
      for (let b = 0; b < ivSize && b < 16; b++) {
        iv[b] = data[cursor + b];
      }
      cursor += ivSize;

      const iw0 = ((iv[0] << 24) | (iv[1] << 16) | (iv[2] << 8) | iv[3]) >>> 0;
      const iw1 = ((iv[4] << 24) | (iv[5] << 16) | (iv[6] << 8) | iv[7]) >>> 0;
      const iw2 = ((iv[8] << 24) | (iv[9] << 16) | (iv[10] << 8) | iv[11]) >>> 0;
      const iw3 = ((iv[12] << 24) | (iv[13] << 16) | (iv[14] << 8) | iv[15]) >>> 0;

      if ((sencFlags & 2) === 0) {
        regOffset.push(sampleOffsets[s]);
        regCount.push(sampleSizes[s]);
        regCipherOffset.push(0);
        regW0.push(iw0);
        regW1.push(iw1);
        regW2.push(iw2);
        regW3.push(iw3);
        continue;
      }

      const subsamples = read16(cursor);
      cursor += 2;
      let total = 0;
      let cipher = 0;
      for (let sub = 0; sub < subsamples; sub++) {
        const clear = read16(cursor);
        const encrypted = read32(cursor + 2);
        cursor += 6;
        total += clear;
        if (encrypted > 0) {
          regOffset.push(sampleOffsets[s] + total);
          regCount.push(encrypted);
          regCipherOffset.push(cipher);
          regW0.push(iw0);
          regW1.push(iw1);
          regW2.push(iw2);
          regW3.push(iw3);
          total += encrypted;
          cipher += encrypted;
        }
      }
    }

    for (let i = 0; i < stblBoxes.length; i += 3) {
      const bt = fourCC(stblBoxes[i] + 4);
      if (bt === 'senc' || bt === 'saio' || bt === 'saiz') {
        writeFourCC(stblBoxes[i] + 4, 'free');
      }
    }
  }

  const keystream = new Uint8Array(16);
  const rk0 = rk[0];
  const rk1 = rk[1];
  const rk2 = rk[2];
  const rk3 = rk[3];
  const rk40 = rk[40];
  const rk41 = rk[41];
  const rk42 = rk[42];
  const rk43 = rk[43];

  const aesBlock = (b0: number, b1: number, b2: number, b3: number): void => {
    let s0 = (b0 ^ rk0) >>> 0;
    let s1 = (b1 ^ rk1) >>> 0;
    let s2 = (b2 ^ rk2) >>> 0;
    let s3 = (b3 ^ rk3) >>> 0;

    for (let r = 1; r < 10; r++) {
      const base = r * 4;
      const t0 = (T0[s0 >>> 24] ^ T1[(s1 >>> 16) & 0xff] ^ T2[(s2 >>> 8) & 0xff] ^ T3[s3 & 0xff] ^ rk[base]) >>> 0;
      const t1 = (T0[s1 >>> 24] ^ T1[(s2 >>> 16) & 0xff] ^ T2[(s3 >>> 8) & 0xff] ^ T3[s0 & 0xff] ^ rk[base + 1]) >>> 0;
      const t2 = (T0[s2 >>> 24] ^ T1[(s3 >>> 16) & 0xff] ^ T2[(s0 >>> 8) & 0xff] ^ T3[s1 & 0xff] ^ rk[base + 2]) >>> 0;
      const t3 = (T0[s3 >>> 24] ^ T1[(s0 >>> 16) & 0xff] ^ T2[(s1 >>> 8) & 0xff] ^ T3[s2 & 0xff] ^ rk[base + 3]) >>> 0;
      s0 = t0;
      s1 = t1;
      s2 = t2;
      s3 = t3;
    }

    const o0 = (((SBOX[s0 >>> 24] << 24) | (SBOX[(s1 >>> 16) & 0xff] << 16) | (SBOX[(s2 >>> 8) & 0xff] << 8) | SBOX[s3 & 0xff]) ^ rk40) >>> 0;
    const o1 = (((SBOX[s1 >>> 24] << 24) | (SBOX[(s2 >>> 16) & 0xff] << 16) | (SBOX[(s3 >>> 8) & 0xff] << 8) | SBOX[s0 & 0xff]) ^ rk41) >>> 0;
    const o2 = (((SBOX[s2 >>> 24] << 24) | (SBOX[(s3 >>> 16) & 0xff] << 16) | (SBOX[(s0 >>> 8) & 0xff] << 8) | SBOX[s1 & 0xff]) ^ rk42) >>> 0;
    const o3 = (((SBOX[s3 >>> 24] << 24) | (SBOX[(s0 >>> 16) & 0xff] << 16) | (SBOX[(s1 >>> 8) & 0xff] << 8) | SBOX[s2 & 0xff]) ^ rk43) >>> 0;

    keystream[0] = (o0 >>> 24) & 0xff;
    keystream[1] = (o0 >>> 16) & 0xff;
    keystream[2] = (o0 >>> 8) & 0xff;
    keystream[3] = o0 & 0xff;
    keystream[4] = (o1 >>> 24) & 0xff;
    keystream[5] = (o1 >>> 16) & 0xff;
    keystream[6] = (o1 >>> 8) & 0xff;
    keystream[7] = o1 & 0xff;
    keystream[8] = (o2 >>> 24) & 0xff;
    keystream[9] = (o2 >>> 16) & 0xff;
    keystream[10] = (o2 >>> 8) & 0xff;
    keystream[11] = o2 & 0xff;
    keystream[12] = (o3 >>> 24) & 0xff;
    keystream[13] = (o3 >>> 16) & 0xff;
    keystream[14] = (o3 >>> 8) & 0xff;
    keystream[15] = o3 & 0xff;
  };

  const regionTotal = regOffset.length;
  for (let r = 0; r < regionTotal; r++) {
    const w0 = regW0[r];
    const w1 = regW1[r];
    let w2 = regW2[r];
    let w3 = regW3[r];
    const cipherOffset = regCipherOffset[r];
    const blk = Math.floor(cipherOffset / 16);
    if (blk > 0) {
      const sum3 = (w3 >>> 0) + (blk >>> 0);
      w3 = sum3 >>> 0;
      if (sum3 > 0xffffffff) {
        w2 = (w2 + 1) >>> 0;
      }
    }

    aesBlock(w0, w1, w2, w3);
    let ksIdx = cipherOffset % 16;
    const startPos = regOffset[r];
    const endPos = startPos + regCount[r];
    for (let pos = startPos; pos < endPos; pos++) {
      if (ksIdx === 16) {
        w3 = (w3 + 1) >>> 0;
        if (w3 === 0) {
          w2 = (w2 + 1) >>> 0;
        }
        aesBlock(w0, w1, w2, w3);
        ksIdx = 0;
      }
      data[pos] ^= keystream[ksIdx++];
    }
  }

  return buffer;
}
