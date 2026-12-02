import http from '@ohos.net.http';
import hilog from '@ohos.hilog';

if (!globalThis.console) {
  globalThis.console = {
    log: function() {},
    warn: function() {},
    error: function() {},
    info: function() {}
  };
}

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
  var req = http.createHttp();
  var httpMethod = http.RequestMethod.GET;
  if (method === 'POST') httpMethod = http.RequestMethod.POST;
  else if (method === 'HEAD') httpMethod = http.RequestMethod.HEAD;
  else if (method === 'PUT') httpMethod = http.RequestMethod.PUT;
  else if (method === 'DELETE') httpMethod = http.RequestMethod.DELETE;

  var timeoutMs = Math.min(30000, Math.max(Number(options.timeoutMs) || 15000, 5000));
  var reqOpts = {
    method: httpMethod,
    header: headers,
    expectDataType: http.HttpDataType.STRING,
    readTimeout: timeoutMs,
    connectTimeout: Math.min(timeoutMs, 10000)
  };
  if (httpMethod !== http.RequestMethod.GET && httpMethod !== http.RequestMethod.HEAD && body !== undefined && body !== null) {
    reqOpts.extraData = body;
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
      if (typeof data.result === 'string') {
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
      hilog.info(0x0000, 'HongGuoFetch', 'Fetch %{public}s %{public}s -> %{public}d (%{public}dms, len=%{public}d)', method, String(url).slice(0, 90), respCode, elapsed, resultStr.length);

      var normHeaders = normalizeHeaders(rawRespHeaders);
      resolve({
        status: respCode,
        ok: isOk,
        statusText: String(respCode),
        headers: normHeaders,
        rawSetCookies: setCookies,
        body: resultStr,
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
