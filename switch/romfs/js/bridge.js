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
