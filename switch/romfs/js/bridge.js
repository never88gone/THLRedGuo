function __thlResetSession() {
  try {
    delete globalThis.__hongguoCachedDevice;
    if (globalThis.spider && typeof globalThis.spider.resetGuestSession === 'function') {
      globalThis.spider.resetGuestSession();
    }
  } catch (_) {}
}

globalThis.__thlBridgeSetSigningConfig = function(id, material) {
  if (typeof id === 'string' && id && typeof material === 'string' && material) {
    Object.defineProperty(globalThis, '__native_hongguo_signing_config', {
      value: function() {
        return { id: String(id), material: String(material) };
      },
      writable: false,
      enumerable: false,
      configurable: true
    });
  } else {
    try { delete globalThis.__native_hongguo_signing_config; } catch (_) {}
  }
};

globalThis.__thlBridgeSetAccountCookie = function(active, cookieHeader) {
  globalThis.__hongguoAccountActive = !!active;
  globalThis.__hongguoCookieHeader = active && cookieHeader ? String(cookieHeader) : '';
};

globalThis.__thlBridgeMeta = function() {
  var sp = globalThis.spider || {};
  var m = sp.meta || {};
  return JSON.stringify({
    id: String(m.id || ''),
    name: String(m.name || ''),
    version: String(m.version || '1.0.0'),
    description: String(m.description || ''),
    features: Array.isArray(m.features) ? m.features : ['search', 'categories']
  });
};

globalThis.__thlBridgeCall = function(action, argsJson) {
  var sp = globalThis.spider;
  if (!sp) {
    return JSON.stringify({ __error: 'SPIDER_NOT_LOADED' });
  }
  var args = [];
  try {
    args = argsJson ? JSON.parse(argsJson) : [];
  } catch (_) {
    args = [];
  }
  var fn = null;
  if (action === 'accountRequest') {
    var reqAct = String(args[0] || '');
    var reqPayload = args[1] || {};
    if (typeof sp.accountRequest !== 'function') {
      return Promise.resolve(JSON.stringify({ __error: 'UNSUPPORTED' }));
    }
    return Promise.resolve(sp.accountRequest(reqAct, reqPayload)).then(function(req) {
      return JSON.stringify(req == null ? null : req);
    }).catch(function(err) {
      return JSON.stringify({ __error: String((err && err.message) || err || 'ACCOUNT_REQ_ERROR') });
    });
  }
  if (action === 'accountParse') {
    var parseAct = String(args[0] || '');
    var parseBody = String(args[1] || '');
    if (typeof sp.accountParse !== 'function') {
      return Promise.resolve(JSON.stringify({ __error: 'UNSUPPORTED' }));
    }
    return Promise.resolve(sp.accountParse(parseAct, parseBody)).then(function(res) {
      return JSON.stringify(res == null ? null : res);
    }).catch(function(err) {
      return JSON.stringify({ __error: String((err && err.message) || err || 'ACCOUNT_PARSE_ERROR') });
    });
  }
  if (action === 'accountCall') {
    var subAction = String(args[0] || '');
    var subPayload = args[1] || {};
    var extraHeaders = args[2] || {};
    if (typeof sp.accountRequest !== 'function' || typeof sp.accountParse !== 'function') {
      return Promise.resolve(JSON.stringify({ __error: 'UNSUPPORTED' }));
    }
    return Promise.resolve(sp.accountRequest(subAction, subPayload)).then(function(req) {
      if (!req || !req.url) return JSON.stringify(null);
      var headers = Object.assign({}, req.headers || {}, extraHeaders);
      return globalThis.fetch(req.url, {
        method: (req.method || 'GET').toUpperCase(),
        headers: headers,
        body: req.body || req.data || ''
      }).then(function(res) {
        return res.text();
      }).then(function(txt) {
        if (!txt) return JSON.stringify(null);
        return JSON.stringify(sp.accountParse(subAction, txt));
      });
    }).catch(function(err) {
      return JSON.stringify({ __error: String((err && err.message) || err || 'ACCOUNT_ERROR') });
    });
  }
  if (action === 'hasCoverFeature') {
    var features = sp.meta && Array.isArray(sp.meta.features) ? sp.meta.features : [];
    return Promise.resolve(JSON.stringify({ ok: features.indexOf('cover') >= 0 && typeof sp.cover === 'function' }));
  }
  if (action === 'resolveCover') {
    var coverUrl = String(args[0] || '');
    if (typeof sp.cover !== 'function') {
      return Promise.resolve(JSON.stringify(null));
    }
    return Promise.resolve(sp.cover(coverUrl)).then(function(res) {
      if (res == null) return JSON.stringify(null);
      if (typeof res === 'string') {
        var trimmed = res.trim();
        if (!trimmed) return JSON.stringify(null);
        if (trimmed.indexOf('data:') === 0) {
          var comma = trimmed.indexOf(',');
          if (comma > 5) {
            var mime = trimmed.substring(5, comma).split(';')[0].trim();
            return JSON.stringify({ data: trimmed.substring(comma + 1), mimeType: mime });
          }
        }
        return JSON.stringify({ url: trimmed });
      }
      if (typeof res === 'object') {
        if (res.blobId && typeof globalThis.__thlTakeBlob === 'function') {
          var rawB64 = globalThis.__thlTakeBlob(String(res.blobId));
          if (rawB64) {
            return JSON.stringify({ data: rawB64, mimeType: String(res.mimeType || 'image/jpeg') });
          }
        }
        return JSON.stringify(res);
      }
      return JSON.stringify(null);
    }).catch(function() {
      return JSON.stringify(null);
    });
  }
  if (action === 'resetSession') {
    __thlResetSession();
    return Promise.resolve(JSON.stringify({ ok: true }));
  }
  if (typeof sp[action] !== 'function') {
    return Promise.resolve(JSON.stringify({ __error: 'METHOD_NOT_FOUND:' + action }));
  }
  fn = sp[action];
  return Promise.resolve().then(function() {
    return fn.apply(sp, args);
  }).then(function(result) {
    return JSON.stringify(result == null ? null : result);
  }).catch(function(err) {
    __thlResetSession();
    return Promise.resolve().then(function() {
      return fn.apply(sp, args);
    }).then(function(retryRes) {
      return JSON.stringify(retryRes == null ? null : retryRes);
    }).catch(function(retryErr) {
      return JSON.stringify({ __error: String((retryErr && retryErr.message) || retryErr || 'CALL_FAILED') });
    });
  });
};
