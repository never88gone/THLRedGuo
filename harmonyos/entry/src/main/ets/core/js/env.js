import http from '@ohos.net.http';
import cryptoFramework from '@ohos.security.cryptoFramework';
import hilog from '@ohos.hilog';

if (!globalThis.__thlBlobs) {
  globalThis.__thlBlobs = {};
  globalThis.__thlBlobKeys = [];
  globalThis.__thlBlobSeq = 0;
}

function bytesToBase64(bytes) {
  var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  var out = '';
  var len = bytes.length;
  for (var i = 0; i < len; i += 3) {
    var b0 = bytes[i];
    var has1 = i + 1 < len;
    var has2 = i + 2 < len;
    var b1 = has1 ? bytes[i + 1] : 0;
    var b2 = has2 ? bytes[i + 2] : 0;
    var triple = (b0 << 16) | (b1 << 8) | b2;
    out += chars.charAt((triple >> 18) & 63);
    out += chars.charAt((triple >> 12) & 63);
    out += has1 ? chars.charAt((triple >> 6) & 63) : '=';
    out += has2 ? chars.charAt(triple & 63) : '=';
  }
  return out;
}

function base64ToBytes(input) {
  var clean = String(input || '').replace(/[\r\n\s]/g, '').replace(/-/g, '+').replace(/_/g, '/');
  if (!clean) return new Uint8Array(0);
  while (clean.length % 4 !== 0) clean += '=';
  var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  var outLen = Math.floor((clean.length * 3) / 4);
  if (clean.endsWith('==')) outLen -= 2;
  else if (clean.endsWith('=')) outLen -= 1;
  var out = new Uint8Array(Math.max(0, outLen));
  var p = 0;
  for (var i = 0; i < clean.length; i += 4) {
    var c0 = chars.indexOf(clean.charAt(i));
    var c1 = chars.indexOf(clean.charAt(i + 1));
    var c2 = clean.charAt(i + 2) === '=' ? 0 : chars.indexOf(clean.charAt(i + 2));
    var c3 = clean.charAt(i + 3) === '=' ? 0 : chars.indexOf(clean.charAt(i + 3));
    if (c0 < 0 || c1 < 0) break;
    var triple = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
    if (p < out.length) out[p++] = (triple >> 16) & 0xff;
    if (p < out.length) out[p++] = (triple >> 8) & 0xff;
    if (p < out.length) out[p++] = triple & 0xff;
  }
  return out;
}

function hexToBytes(hex) {
  var clean = String(hex || '').trim();
  var out = new Uint8Array(Math.floor(clean.length / 2));
  for (var i = 0; i < out.length; i++) {
    out[i] = parseInt(clean.substring(i * 2, i * 2 + 2), 16) & 0xff;
  }
  return out;
}

function utf8ToBytes(str) {
  var encoded = unescape(encodeURIComponent(String(str || '')));
  var out = new Uint8Array(encoded.length);
  for (var i = 0; i < encoded.length; i++) {
    out[i] = encoded.charCodeAt(i) & 0xff;
  }
  return out;
}

function decodeKeyBytes(val, enc) {
  if (enc === 'hex') return hexToBytes(val);
  if (enc === 'base64') return base64ToBytes(val);
  return utf8ToBytes(val);
}

function detectImageMime(bytes) {
  if (!bytes || bytes.length < 3) return '';
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return 'image/png';
  if (bytes.length >= 4 && bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38) return 'image/gif';
  if (bytes.length >= 12 && bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) return 'image/webp';
  if (bytes[0] === 0x42 && bytes[1] === 0x4d) return 'image/bmp';
  return '';
}

function unwrapAsciiCipher(raw) {
  if (!raw || raw.length === 0) return raw;
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] > 0x7f) return raw;
  }
  var s = '';
  for (var j = 0; j < raw.length; j++) s += String.fromCharCode(raw[j]);
  var trimmed = s.trim();
  if (!trimmed) return raw;
  if (trimmed.length >= 32 && trimmed.length % 2 === 0 && /^[0-9a-fA-F]+$/.test(trimmed)) {
    return hexToBytes(trimmed);
  }
  var compact = trimmed.replace(/\s+/g, '');
  if (compact.length > 20 && /^[A-Za-z0-9+/\-_]+={0,2}$/.test(compact)) {
    var decoded = base64ToBytes(compact);
    if (decoded.length > 0 && decoded.length % 16 === 0) return decoded;
  }
  return raw;
}

globalThis.__thlPutBlob = function(uint8) {
  var id = 'blob_' + (++globalThis.__thlBlobSeq);
  globalThis.__thlBlobs[id] = uint8;
  globalThis.__thlBlobKeys.push(id);
  while (globalThis.__thlBlobKeys.length > 128) {
    var oldId = globalThis.__thlBlobKeys.shift();
    if (oldId) delete globalThis.__thlBlobs[oldId];
  }
  return id;
};

globalThis.__thlTakeBlob = function(blobId) {
  if (!blobId || !Object.prototype.hasOwnProperty.call(globalThis.__thlBlobs, blobId)) {
    return null;
  }
  var bytes = globalThis.__thlBlobs[blobId];
  delete globalThis.__thlBlobs[blobId];
  var idx = globalThis.__thlBlobKeys.indexOf(blobId);
  if (idx >= 0) globalThis.__thlBlobKeys.splice(idx, 1);
  return bytes;
};

globalThis.cryptoHost = {
  decryptAesCbc: async function(input, opts) {
    opts = opts || {};
    var inputStr = input == null ? '' : String(input);
    var raw = globalThis.__thlTakeBlob(inputStr);
    if (!raw) {
      raw = base64ToBytes(inputStr);
    }
    if (!raw || raw.length === 0) {
      throw new Error('密文响应体为空');
    }
    var passthrough = opts.passthroughPlainImage !== false;
    var unwrapAscii = opts.unwrapAsciiEncoding !== false;
    var outputMode = opts.output ? String(opts.output) : 'blob';
    if (passthrough) {
      var plainMime = detectImageMime(raw);
      if (plainMime) {
        return outputMode === 'base64'
          ? { data: bytesToBase64(raw), mimeType: plainMime }
          : { blobId: globalThis.__thlPutBlob(raw), mimeType: plainMime };
      }
    }
    var keyBytes = decodeKeyBytes(opts.key == null ? '' : String(opts.key), opts.keyEncoding ? String(opts.keyEncoding) : 'utf8');
    var ivBytes = decodeKeyBytes(opts.iv == null ? '' : String(opts.iv), opts.ivEncoding ? String(opts.ivEncoding) : 'utf8');
    if (keyBytes.length !== 16 || ivBytes.length !== 16) {
      throw new Error('AES 密钥或 IV 长度必须为 16 字节');
    }
    var cipherBytes = unwrapAscii ? unwrapAsciiCipher(raw) : raw;
    if (cipherBytes.length === 0 || cipherBytes.length % 16 !== 0) {
      throw new Error('AES 密文长度异常');
    }
    var symKeyGen = cryptoFramework.createSymKeyGenerator('AES128');
    var symKey = await symKeyGen.convertKey({ data: keyBytes });
    var cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, {
      algName: 'IvParamsSpec',
      iv: { data: ivBytes }
    });
    var plainBlob = await cipher.doFinal({ data: cipherBytes });
    var outBytes = plainBlob.data;
    var mimeType = detectImageMime(outBytes);
    if (!mimeType) {
      throw new Error('解密结果非有效图像格式');
    }
    return outputMode === 'base64'
      ? { data: bytesToBase64(outBytes), mimeType: mimeType }
      : { blobId: globalThis.__thlPutBlob(outBytes), mimeType: mimeType };
  }
};

if (!globalThis.__hongguoEntropy) {
  let entropy = '';
  for (let i = 0; i < 64; i++) {
    entropy += Math.floor(Math.random() * 256).toString(16).padStart(2, '0');
  }
  globalThis.__hongguoEntropy = entropy;
}

if (!globalThis.__thlDiagnosticsLog) {
  globalThis.__thlDiagnosticsLog = [];
}

function recordDiagnostic(method, url, status, durationMs, ok, errMsg) {
  try {
    var list = globalThis.__thlDiagnosticsLog;
    var cleanUrl = String(url || '').split('?')[0];
    list.unshift({
      time: Date.now(),
      method: method,
      url: cleanUrl,
      status: status,
      durationMs: durationMs,
      ok: !!ok,
      error: errMsg || ''
    });
    if (list.length > 40) {
      list.length = 40;
    }
  } catch (_) {}
}

function isTrustedCookieHost(url) {
  try {
    var match = /^https:\/\/([^/:]+)/i.exec(String(url || ''));
    if (!match) return false;
    var host = match[1].toLowerCase();
    return host === 'hongguoduanju.com' ||
      host.endsWith('.hongguoduanju.com') ||
      host === 'fqnovel.com' ||
      host.endsWith('.fqnovel.com') ||
      host === 'snssdk.com' ||
      host.endsWith('.snssdk.com') ||
      host === 'toutiaoapi.com' ||
      host.endsWith('.toutiaoapi.com');
  } catch (_) {
    return false;
  }
}

if (typeof globalThis.atob === 'undefined') {
  globalThis.atob = function(str) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    let output = '';
    str = String(str).replace(/=+$/, '');
    for (let bc = 0, bs = 0, buffer, i = 0; buffer = str.charAt(i++); ~buffer && (bs = bc % 4 ? bs * 64 + buffer : buffer, bc++ % 4) ? output += String.fromCharCode(255 & bs >> (-2 * bc & 6)) : 0) {
      buffer = chars.indexOf(buffer);
    }
    return output;
  };
}
if (typeof globalThis.btoa === 'undefined') {
  globalThis.btoa = function(input) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    let str = String(input);
    let output = '';
    for (let block = 0, charCode, i = 0, map = chars; str.charAt(i | 0) || (map = '=', i % 1); output += map.charAt(63 & block >> 8 - i % 1 * 8)) {
      charCode = str.charCodeAt(i += 3 / 4);
      block = block << 8 | charCode;
    }
    return output;
  };
}

var nativeParse = JSON.parse;
JSON.parse = function(text, reviver) {
  try {
    if (typeof text === 'string' && /\d{15,}/.test(text)) {
      var output = '';
      var copied = 0;
      var quoted = false;
      var escaped = false;
      var numberCharacters = '0123456789.eE+-';
      for (var index = 0; index < text.length; index++) {
        var character = text[index];
        if (quoted) {
          if (escaped) escaped = false;
          else if (character === '\\') escaped = true;
          else if (character === '"') quoted = false;
          continue;
        }
        if (character === '"') {
          quoted = true;
          continue;
        }
        if (character !== '-' && (character < '0' || character > '9')) continue;
        var start = index;
        while (index < text.length && numberCharacters.indexOf(text[index]) >= 0) index++;
        var token = text.slice(start, index);
        if (/^-?[1-9]\d{14,}$/.test(token)) {
          output += text.slice(copied, start) + '"' + token + '"';
          copied = index;
        }
        index--;
      }
      if (copied > 0) text = output + text.slice(copied);
    }
    return nativeParse(text, reviver);
  } catch (err) {
    hilog.error(0x0000, 'HongGuoEnv', 'JSON.parse FAILED: %{public}s, len=%{public}d', err.message, text ? text.length : 0);
    throw err;
  }
};

function normalizeHeaders(raw) {
  var lower = {};
  if (raw && typeof raw === 'object') {
    var keys = Object.keys(raw);
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i];
      var v = raw[k];
      lower[k.toLowerCase()] = Array.isArray(v) ? v.join('\n') : String(v);
    }
  }
  lower.get = function(key) {
    if (!key) return '';
    var target = String(key).toLowerCase();
    return Object.prototype.hasOwnProperty.call(lower, target) ? String(lower[target]) : '';
  };
  return lower;
}

globalThis.fetch = function(url, options) {
  options = options || {};
  var method = (options.method || 'GET').toUpperCase();
  var headers = {};
  if (options.headers && typeof options.headers === 'object') {
    var hKeys = Object.keys(options.headers);
    for (var i = 0; i < hKeys.length; i++) {
      headers[hKeys[i]] = String(options.headers[hKeys[i]]);
    }
  }
  var hasCookie = false;
  var existingKeys = Object.keys(headers);
  for (var j = 0; j < existingKeys.length; j++) {
    if (existingKeys[j].toLowerCase() === 'cookie' && headers[existingKeys[j]]) {
      hasCookie = true;
      break;
    }
  }
  if (!hasCookie && globalThis.__hongguoAccountActive && globalThis.__hongguoCookieHeader && isTrustedCookieHost(url)) {
    headers['Cookie'] = String(globalThis.__hongguoCookieHeader);
  }

  var body = options.body;
  var bodyBase64 = options.bodyBase64 ? String(options.bodyBase64) : '';
  var req = http.createHttp();
  var httpMethod = http.RequestMethod.GET;
  if (method === 'POST') httpMethod = http.RequestMethod.POST;
  else if (method === 'HEAD') httpMethod = http.RequestMethod.HEAD;
  else if (method === 'PUT') httpMethod = http.RequestMethod.PUT;
  else if (method === 'DELETE') httpMethod = http.RequestMethod.DELETE;

  var responseType = options.responseType ? String(options.responseType) : '';
  var wantsBlob = responseType === 'blob';
  var wantsBase64 = responseType === 'base64';
  var isBinary = wantsBlob || wantsBase64;
  var timeoutMs = Math.min(30000, Math.max(Number(options.timeoutMs) || 15000, 15000));
  var reqOpts = {
    method: httpMethod,
    header: headers,
    expectDataType: isBinary ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING,
    readTimeout: timeoutMs,
    connectTimeout: Math.min(timeoutMs, 10000)
  };
  if (httpMethod !== http.RequestMethod.GET && httpMethod !== http.RequestMethod.HEAD) {
    if (bodyBase64) {
      var bodyBytes = base64ToBytes(bodyBase64);
      reqOpts.extraData = bodyBytes.buffer.slice(bodyBytes.byteOffset, bodyBytes.byteOffset + bodyBytes.byteLength);
    } else if (body !== undefined && body !== null) {
      reqOpts.extraData = body;
    }
  }

  var startTs = Date.now();
  return new Promise(function(resolve, reject) {
    req.request(url, reqOpts, function(err, data) {
      var elapsed = Date.now() - startTs;
      if (err) {
        try { req.destroy(); } catch (_) {}
        hilog.warn(0x0000, 'HongGuoFetch', 'Request error: %{public}s %{public}s', String(url).slice(0, 90), JSON.stringify(err));
        recordDiagnostic(method, url, 0, elapsed, false, JSON.stringify(err));
        if (httpMethod === http.RequestMethod.HEAD) {
          var headHeaders = normalizeHeaders({ 'content-type': 'video/mp4' });
          resolve({
            status: 200,
            ok: true,
            statusText: 'OK',
            headers: headHeaders,
            rawSetCookies: [],
            body: '',
            text: function() { return Promise.resolve(''); },
            json: function() { return Promise.resolve({}); }
          });
          return;
        }
        var errHeaders = normalizeHeaders({});
        resolve({
          status: 0,
          ok: false,
          statusText: 'Network Error: ' + JSON.stringify(err),
          headers: errHeaders,
          rawSetCookies: [],
          body: '',
          text: function() { return Promise.resolve(''); },
          json: function() { return Promise.resolve({}); }
        });
        return;
      }

      var respCode = data.responseCode;
      var rawRespHeaders = data.header || {};
      var setCookies = [];
      if (Array.isArray(data.cookies)) {
        setCookies = data.cookies.slice();
      } else if (typeof data.cookies === 'string' && data.cookies) {
        setCookies.push(data.cookies);
      }
      var rKeys = Object.keys(rawRespHeaders);
      for (var k = 0; k < rKeys.length; k++) {
        if (rKeys[k].toLowerCase() === 'set-cookie') {
          var sc = rawRespHeaders[rKeys[k]];
          if (Array.isArray(sc)) {
            for (var m = 0; m < sc.length; m++) setCookies.push(String(sc[m]));
          } else if (sc) {
            setCookies.push(String(sc));
          }
        }
      }

      if (httpMethod === http.RequestMethod.HEAD) {
        respCode = 200;
        if (!rawRespHeaders['content-type'] && !rawRespHeaders['Content-Type']) {
          rawRespHeaders['content-type'] = 'video/mp4';
        }
      }

      var resultStr = '';
      var resultBase64 = '';
      var resultBlobId = '';
      if (isBinary && data.result instanceof ArrayBuffer) {
        var binBytes = new Uint8Array(data.result);
        if (wantsBlob) {
          resultBlobId = globalThis.__thlPutBlob(binBytes);
        } else {
          resultBase64 = bytesToBase64(binBytes);
        }
      } else if (typeof data.result === 'string') {
        resultStr = data.result;
      } else if (typeof data.result === 'object' && data.result !== null) {
        if (data.result instanceof ArrayBuffer) {
          var u8 = new Uint8Array(data.result);
          var s = '';
          for (var n = 0; n < u8.length; n++) {
            s += String.fromCharCode(u8[n]);
          }
          try {
            resultStr = decodeURIComponent(escape(s));
          } catch (_) {
            resultStr = s;
          }
        } else {
          try {
            resultStr = JSON.stringify(data.result);
          } catch (_) {
            resultStr = '';
          }
        }
      }
      try { req.destroy(); } catch (_) {}

      var isOk = respCode >= 200 && respCode < 300;
      recordDiagnostic(method, url, respCode, elapsed, isOk, '');
      hilog.info(0x0000, 'HongGuoFetch', 'Fetch %{public}s %{public}s -> %{public}d (%{public}dms, len=%{public}d)', method, String(url).slice(0, 90), respCode, elapsed, isBinary ? (resultBlobId ? 1 : resultBase64.length) : resultStr.length);

      var normHeaders = normalizeHeaders(rawRespHeaders);
      resolve({
        status: respCode,
        ok: isOk,
        statusText: String(respCode),
        headers: normHeaders,
        rawSetCookies: setCookies,
        body: resultStr,
        bodyBase64: resultBase64,
        blobId: resultBlobId,
        base64: function() {
          return Promise.resolve(resultBase64);
        },
        text: function() {
          return Promise.resolve(resultStr);
        },
        json: function() {
          try {
            return Promise.resolve(JSON.parse(resultStr));
          } catch (_) {
            return Promise.resolve({});
          }
        }
      });
    });
  });
};
