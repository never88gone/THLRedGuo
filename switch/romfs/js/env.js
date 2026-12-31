if (!globalThis.__thlBlobs) {
  globalThis.__thlBlobs = {};
  globalThis.__thlBlobKeys = [];
  globalThis.__thlBlobSeq = 0;
}

if (!globalThis.__hongguoEntropy) {
  var entropy = '';
  for (var i = 0; i < 64; i++) {
    entropy += Math.floor(Math.random() * 256).toString(16).padStart(2, '0');
  }
  globalThis.__hongguoEntropy = entropy;
}

if (!globalThis.__thlDiagnosticsLog) {
  globalThis.__thlDiagnosticsLog = [];
}

function recordDiagnostic(method, url, status, durationMs, ok, errMsg) {
  try {
    var cleanUrl = String(url || '').split('?')[0];
    var entry = {
      time: Date.now(),
      method: String(method || 'GET'),
      url: cleanUrl,
      status: Number(status || 0),
      durationMs: Number(durationMs || 0),
      ok: !!ok,
      error: String(errMsg || '')
    };
    globalThis.__thlDiagnosticsLog.unshift(entry);
    if (globalThis.__thlDiagnosticsLog.length > 60) {
      globalThis.__thlDiagnosticsLog.length = 60;
    }
    if (typeof globalThis.__nativeRecordDiagnostic === 'function') {
      globalThis.__nativeRecordDiagnostic(JSON.stringify(entry));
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
    var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    var output = '';
    str = String(str).replace(/=+$/, '');
    for (var bc = 0, bs = 0, buffer, idx = 0; (buffer = str.charAt(idx++)); ~buffer && (bs = bc % 4 ? bs * 64 + buffer : buffer, bc++ % 4) ? output += String.fromCharCode(255 & bs >> (-2 * bc & 6)) : 0) {
      buffer = chars.indexOf(buffer);
    }
    return output;
  };
}

if (typeof globalThis.btoa === 'undefined') {
  globalThis.btoa = function(input) {
    var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    var str = String(input);
    var output = '';
    for (var block = 0, charCode, idx = 0, map = chars; str.charAt(idx | 0) || (map = '=', idx % 1); output += map.charAt(63 & block >> 8 - idx % 1 * 8)) {
      charCode = str.charCodeAt(idx += 3 / 4);
      block = block << 8 | charCode;
    }
    return output;
  };
}

if (typeof globalThis.console === 'undefined') {
  globalThis.console = {};
}
['log', 'info', 'warn', 'error', 'debug'].forEach(function(level) {
  if (typeof globalThis.console[level] !== 'function') {
    globalThis.console[level] = function() {
      if (typeof globalThis.__nativeLog === 'function') {
        var parts = [];
        for (var i = 0; i < arguments.length; i++) {
          var v = arguments[i];
          if (typeof v === 'string') parts.push(v);
          else {
            try { parts.push(JSON.stringify(v)); } catch (_) { parts.push(String(v)); }
          }
        }
        globalThis.__nativeLog(level, parts.join(' '));
      }
    };
  }
});

var nativeJsonParse = JSON.parse;
JSON.parse = function(text, reviver) {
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
  return nativeJsonParse(text, reviver);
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

globalThis.__thlPutBlob = function(b64) {
  var id = 'blob_' + (++globalThis.__thlBlobSeq);
  globalThis.__thlBlobs[id] = String(b64 || '');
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
  var val = globalThis.__thlBlobs[blobId];
  delete globalThis.__thlBlobs[blobId];
  var idx = globalThis.__thlBlobKeys.indexOf(blobId);
  if (idx >= 0) globalThis.__thlBlobKeys.splice(idx, 1);
  return val;
};

globalThis.cryptoHost = {
  decryptAesCbc: function(input, opts) {
    opts = opts || {};
    var inputStr = input == null ? '' : String(input);
    var b64 = globalThis.__thlTakeBlob(inputStr);
    if (b64 == null) b64 = inputStr;
    if (typeof globalThis.__nativeDecryptAesCbc !== 'function') {
      return Promise.reject(new Error('Native AES-CBC host unavailable'));
    }
    try {
      var resJson = globalThis.__nativeDecryptAesCbc(b64, JSON.stringify(opts));
      var res = nativeJsonParse(resJson);
      if (res.error) return Promise.reject(new Error(res.error));
      var outMode = opts.output ? String(opts.output) : 'blob';
      if (outMode === 'base64') {
        return Promise.resolve({ data: res.data || '', mimeType: res.mimeType || 'image/jpeg' });
      }
      return Promise.resolve({ blobId: globalThis.__thlPutBlob(res.data || ''), mimeType: res.mimeType || 'image/jpeg' });
    } catch (err) {
      return Promise.reject(err);
    }
  }
};

globalThis.fetch = function(url, options) {
  options = options || {};
  var method = String(options.method || 'GET').toUpperCase();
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
  var responseType = options.responseType ? String(options.responseType) : '';
  var timeoutMs = Math.min(30000, Math.max(Number(options.timeoutMs) || 12000, 3000));
  var payload = {
    url: String(url || ''),
    method: method,
    headers: headers,
    body: options.body != null ? String(options.body) : '',
    bodyBase64: options.bodyBase64 ? String(options.bodyBase64) : '',
    responseType: responseType,
    timeoutMs: timeoutMs
  };
  var startTs = Date.now();
  return new Promise(function(resolve) {
    if (typeof globalThis.__nativeFetch !== 'function') {
      resolve({
        status: 0,
        ok: false,
        statusText: 'Native fetch unavailable',
        headers: normalizeHeaders({}),
        rawSetCookies: [],
        body: '',
        text: function() { return Promise.resolve(''); },
        json: function() { return Promise.resolve({}); }
      });
      return;
    }
    var rawResp = globalThis.__nativeFetch(JSON.stringify(payload));
    var elapsed = Date.now() - startTs;
    var parsed;
    try {
      parsed = nativeJsonParse(rawResp);
    } catch (e) {
      recordDiagnostic(method, url, 0, elapsed, false, 'invalid native response');
      resolve({
        status: 0,
        ok: false,
        statusText: 'Parse Error',
        headers: normalizeHeaders({}),
        rawSetCookies: [],
        body: '',
        text: function() { return Promise.resolve(''); },
        json: function() { return Promise.resolve({}); }
      });
      return;
    }
    var status = Number(parsed.status || 0);
    var ok = status >= 200 && status < 300;
    var bodyStr = String(parsed.body || '');
    var bodyB64 = String(parsed.bodyBase64 || '');
    var blobId = responseType === 'blob' && bodyB64 ? globalThis.__thlPutBlob(bodyB64) : '';
    recordDiagnostic(method, url, status, elapsed, ok, String(parsed.error || ''));
    resolve({
      status: status,
      ok: ok,
      statusText: String(status),
      headers: normalizeHeaders(parsed.headers || {}),
      rawSetCookies: Array.isArray(parsed.setCookies) ? parsed.setCookies : [],
      body: bodyStr,
      bodyBase64: bodyB64,
      blobId: blobId,
      base64: function() { return Promise.resolve(bodyB64); },
      text: function() { return Promise.resolve(bodyStr); },
      json: function() {
        try { return Promise.resolve(JSON.parse(bodyStr)); } catch (_) { return Promise.resolve({}); }
      }
    });
  });
};
