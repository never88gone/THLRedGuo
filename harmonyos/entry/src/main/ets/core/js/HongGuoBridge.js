import './env.js';
import spider from './sources/hongguo.js';
import hilog from '@ohos.hilog';

const TAG = 'HongGuoBridge';
const DOMAIN = 0x0000;

function formatError(e) {
  if (!e) return 'Unknown error';
  var msg = (e.name ? e.name + ': ' : '') + (e.message || '') + (e.code ? ' [' + e.code + ']' : '');
  return msg;
}

function resetSession() {
  try {
    delete globalThis.__hongguoCachedDevice;
    if (spider && typeof spider.resetGuestSession === 'function') {
      spider.resetGuestSession();
    }
  } catch (_) {}
}

let isReady = false;

export function bridgeInit() {
  if (isReady) return true;
  try {
    if (spider) {
      if (typeof spider.init === 'function') {
        spider.init();
      }
      isReady = true;
      hilog.info(DOMAIN, TAG, 'HongGuo spider loaded: %{public}s', spider.meta ? spider.meta.version : 'unknown');
      return true;
    }
  } catch (err) {
    hilog.error(DOMAIN, TAG, 'bridgeInit error: %{public}s', formatError(err));
  }
  return false;
}

export function getSpiderVersion() {
  return (spider && spider.meta && spider.meta.version) ? String(spider.meta.version) : '1.1.0';
}

export function getSpiderMeta() {
  const m = (spider && spider.meta) ? spider.meta : {};
  return {
    id: String(m.id || 'hongguo'),
    name: String(m.name || '官方免费短剧'),
    version: String(m.version || '1.1.0'),
    description: String(m.description || ''),
    features: Array.isArray(m.features) ? m.features.slice() : []
  };
}

export function bridgeReload() {
  isReady = false;
  resetSession();
  return bridgeInit();
}

export function getDiagnosticsLogs() {
  return Array.isArray(globalThis.__thlDiagnosticsLog) ? globalThis.__thlDiagnosticsLog.slice() : [];
}

export function setAccountSessionCookie(active, cookieHeader) {
  globalThis.__hongguoAccountActive = !!active;
  globalThis.__hongguoCookieHeader = active && cookieHeader ? String(cookieHeader) : '';
}

export function setNativeSigningConfig(id, material) {
  if (typeof id === 'string' && id && typeof material === 'string' && material) {
    Object.defineProperty(globalThis, '__native_hongguo_signing_config', {
      value: function () {
        return { id: String(id), material: String(material) };
      },
      writable: false,
      enumerable: false,
      configurable: true
    });
  } else {
    try {
      delete globalThis.__native_hongguo_signing_config;
    } catch (_) {}
  }
}

export function isBridgeReady() {
  if (!isReady && spider) {
    bridgeInit();
  }
  return isReady;
}

export async function bridgeHome(filter) {
  if (!isBridgeReady()) return { class: [], filters: {} };
  try {
    return await spider.home(!!filter);
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeHome failed, retrying after reset: %{public}s', formatError(e));
    resetSession();
    try {
      return await spider.home(!!filter);
    } catch (retryErr) {
      hilog.error(DOMAIN, TAG, 'bridgeHome retry error: %{public}s', formatError(retryErr));
      return { class: [], filters: {} };
    }
  }
}

export async function bridgeCategory(tid, page, filter, extend) {
  if (!isBridgeReady()) return { list: [], page: page || 1, pagecount: 1, hasMore: false };
  try {
    return await spider.category(tid, page, !!filter, extend || {});
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeCategory failed for %{public}s, retrying: %{public}s', tid, formatError(e));
    resetSession();
    try {
      return await spider.category(tid, page, !!filter, extend || {});
    } catch (retryErr) {
      hilog.error(DOMAIN, TAG, 'bridgeCategory retry error: %{public}s', formatError(retryErr));
      return { list: [], page: page || 1, pagecount: 1, hasMore: false };
    }
  }
}

export async function bridgeSearch(word, quick, page) {
  if (!isBridgeReady()) return { list: [], page: page || 1, pagecount: 1 };
  try {
    if (typeof spider.search === 'function') {
      return await spider.search(word, !!quick, page || 1);
    }
    return { list: [], page: page || 1, pagecount: 1 };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeSearch failed for %{public}s, retrying: %{public}s', word, formatError(e));
    resetSession();
    try {
      if (typeof spider.search === 'function') {
        return await spider.search(word, !!quick, page || 1);
      }
      return { list: [], page: page || 1, pagecount: 1 };
    } catch (retryErr) {
      hilog.error(DOMAIN, TAG, 'bridgeSearch retry error: %{public}s', formatError(retryErr));
      return { list: [], page: page || 1, pagecount: 1 };
    }
  }
}

export async function bridgeDetail(id, contentType, itemType) {
  if (!isBridgeReady()) return null;
  const seedHint = () => {
    try {
      const ct = Number(contentType || 0);
      const it = Number(itemType || 0);
      const cleanId = String(id || '').replace(/^hongguo:/, '').trim();
      if ((ct > 0 || it > 0) && /^[1-9]\d{0,29}$/.test(cleanId)) {
        const map = (globalThis.__hongguoSeriesHints = globalThis.__hongguoSeriesHints || new Map());
        const prev = map.get(cleanId) || {};
        const next = {
          contentType: ct > 0 ? ct : (prev.contentType || 0),
          itemType: it > 0 ? it : (prev.itemType || 0)
        };
        if (next.contentType || next.itemType) {
          if (map.has(cleanId)) map.delete(cleanId);
          map.set(cleanId, next);
          while (map.size > 200) map.delete(map.keys().next().value);
        }
      }
    } catch (_) {}
  };
  seedHint();
  try {
    return await spider.detail(String(id));
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeDetail failed for %{public}s, retrying: %{public}s', String(id), formatError(e));
    resetSession();
    seedHint();
    try {
      return await spider.detail(String(id));
    } catch (retryErr) {
      hilog.error(DOMAIN, TAG, 'bridgeDetail retry error: %{public}s', formatError(retryErr));
      return null;
    }
  }
}

export async function bridgePlay(flag, id, flags) {
  if (!isBridgeReady()) return { url: '', parse: 0, header: {} };
  try {
    const res = await spider.play(flag || 'flag', id, flags || []);
    if (!res || !res.url) {
      hilog.warn(DOMAIN, TAG, 'bridgePlay returned no url: %{public}s', JSON.stringify(res));
    }
    return res;
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'bridgePlay error: %{public}s', formatError(e));
    return { url: '', parse: 0, header: {}, error: e.code || 'PLAY_ERROR' };
  }
}

export async function bridgeFeed(page, session) {
  if (!isBridgeReady()) return { list: [], hasMore: false };
  try {
    if (typeof spider.feed === 'function') {
      return await spider.feed(page || 1, session || '');
    }
    return { list: [], hasMore: false };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeFeed failed, retrying: %{public}s', formatError(e));
    resetSession();
    try {
      return await spider.feed(page || 1, session || '');
    } catch (retryErr) {
      hilog.error(DOMAIN, TAG, 'bridgeFeed retry error: %{public}s', formatError(retryErr));
      return { list: [], hasMore: false };
    }
  }
}

export async function bridgeRankingBoards() {
  if (!isBridgeReady()) return [];
  try {
    if (typeof spider.rankingBoards === 'function') {
      const res = await spider.rankingBoards();
      if (Array.isArray(res)) return res;
      return (res && res.items) || [];
    }
    return [];
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeRankingBoards failed, retrying: %{public}s', formatError(e));
    resetSession();
    try {
      const res = await spider.rankingBoards();
      if (Array.isArray(res)) return res;
      return (res && res.items) || [];
    } catch (_) {
      return [];
    }
  }
}

export async function bridgeRankings(board, page) {
  if (!isBridgeReady()) return { list: [], page: page || 1, pagecount: 1 };
  try {
    if (typeof spider.rankings === 'function') {
      return await spider.rankings(board, page || 1);
    }
    return { list: [], page: page || 1, pagecount: 1 };
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'bridgeRankings error: %{public}s', formatError(e));
    return { list: [], page: page || 1, pagecount: 1 };
  }
}

export async function bridgeSuggestions(query) {
  if (!isBridgeReady()) return [];
  try {
    if (typeof spider.suggestions === 'function') {
      const res = await spider.suggestions(query || '');
      return (res && res.items) || [];
    }
    return [];
  } catch (_) {
    return [];
  }
}

export async function bridgeSeriesSeasons(rawId) {
  if (!isBridgeReady()) return { list: [] };
  try {
    if (typeof spider.seriesSeasons === 'function') {
      return await spider.seriesSeasons(String(rawId || ''));
    }
    return { list: [] };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeSeriesSeasons error: %{public}s', formatError(e));
    return { list: [] };
  }
}

export async function bridgeDanmaku(danmakuId, startMs, durationMs) {
  if (!isBridgeReady()) return { episodeId: danmakuId, startMs: startMs || 0, nextMs: startMs || 0, items: [] };
  try {
    if (typeof spider.danmaku === 'function') {
      return await spider.danmaku(String(danmakuId || ''), Number(startMs || 0), Number(durationMs || 60000));
    }
    return { episodeId: danmakuId, startMs: startMs || 0, nextMs: startMs || 0, items: [] };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeDanmaku error: %{public}s', formatError(e));
    return { episodeId: danmakuId, startMs: startMs || 0, nextMs: startMs || 0, items: [] };
  }
}

export async function bridgeAccountRequest(action, payload) {
  if (!isBridgeReady() || !spider || typeof spider.accountRequest !== 'function') {
    return null;
  }
  return await spider.accountRequest(action, payload || {});
}

export function bridgeAccountParse(action, text) {
  if (!isBridgeReady() || !spider || typeof spider.accountParse !== 'function') {
    return null;
  }
  return spider.accountParse(action, text);
}

export async function bridgeAccountCall(action, payload, extraHeaders) {
  if (!isBridgeReady()) return null;
  try {
    if (!spider || typeof spider.accountRequest !== 'function' || typeof spider.accountParse !== 'function') {
      return null;
    }
    const req = await spider.accountRequest(action, payload || {});
    if (!req || !req.url) return null;
    const headers = Object.assign({}, req.headers || {}, extraHeaders || {});
    const fetchOptions = {
      method: (req.method || 'GET').toUpperCase(),
      headers: headers,
      body: req.body || req.data
    };
    const res = await globalThis.fetch(req.url, fetchOptions);
    const text = await res.text();
    if (!text) return null;
    return spider.accountParse(action, text);
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeAccountCall %{public}s error: %{public}s', action, formatError(e));
    return null;
  }
}

export async function bridgeComments(bookId, cursor, count) {
  const cleanId = String(bookId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('commentList', {
    bookId: cleanId,
    cursor: cursor || '',
    count: count || 20
  });
}

export async function bridgeCommentReplies(commentId, bookId, cursor, count) {
  const cleanId = String(bookId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('commentReplyList', {
    commentId: String(commentId || ''),
    bookId: cleanId,
    cursor: cursor || '',
    count: count || 20
  });
}

export async function bridgeCreatorWorks(userId, cursor, count) {
  return await bridgeAccountCall('creatorWorks', {
    userId: String(userId || ''),
    cursor: cursor || '',
    count: count || 20,
    commentSource: 1506,
    tabType: 23
  });
}

export async function bridgeLikedVideos(offset, count) {
  return await bridgeAccountCall('likedVideos', {
    offset: Number(offset || 0),
    count: Number(count || 20)
  });
}

export async function bridgeFollowingCreators(userId, offset, count) {
  return await bridgeAccountCall('followingCreators', {
    userId: String(userId || ''),
    offset: Number(offset || 0),
    count: Number(count || 20)
  });
}

export async function bridgeCloudLibrary(history, userId) {
  const payload = history ? {} : { userId: String(userId || '') };
  const res = await bridgeAccountCall(history ? 'history' : 'favorites', payload);
  if (!res || !Array.isArray(res.items)) {
    return { items: [] };
  }
  const items = res.items;
  const missing = items.filter(v => !v.title || !v.cover).map(v => v.id).filter(Boolean);
  if (missing.length > 0) {
    for (let offset = 0; offset < missing.length; offset += 50) {
      const chunkIds = missing.slice(offset, offset + 50).join(',');
      try {
        const details = await bridgeAccountCall('libraryDetails', { ids: chunkIds });
        if (details && Array.isArray(details.items)) {
          const map = new Map();
          for (const d of details.items) {
            if (d.id) map.set(String(d.id), d);
          }
          for (const item of items) {
            const d = map.get(String(item.id));
            if (d) {
              if (!item.title && d.title) item.title = d.title;
              if (!item.cover && d.cover) item.cover = d.cover;
              if ((!item.episodes || item.episodes <= 0) && d.episodes) item.episodes = d.episodes;
            }
          }
        }
      } catch (_) {}
    }
  }
  return { items };
}

export async function bridgeCreatorProfile(userId) {
  return await bridgeAccountCall('creatorProfile', {
    userId: String(userId || '')
  });
}

export async function bridgeCreatorFollow(userId, relativeType, follow) {
  return await bridgeAccountCall('creatorFollow', {
    userId: String(userId || ''),
    relativeType: Number(relativeType || 2),
    follow: follow ? '1' : '0'
  });
}

export async function bridgeSocialDetail(seriesId) {
  const cleanId = String(seriesId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('socialDetail', { seriesId: cleanId });
}

export async function bridgeFavoriteUpdate(seriesId, favorite) {
  const cleanId = String(seriesId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('favoriteUpdate', { seriesId: cleanId, favorite: !!favorite });
}

export async function bridgeLikeUpdate(seriesId, itemId, like) {
  const cleanId = String(seriesId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('likeUpdate', {
    seriesId: cleanId,
    itemId: String(itemId || ''),
    like: !!like
  });
}

export async function bridgeProgressUpdate(seriesId, itemId, episode, positionMs, durationMs) {
  const cleanId = String(seriesId || '').replace(/^hongguo:/, '');
  return await bridgeAccountCall('progressUpdate', {
    seriesId: cleanId,
    itemId: String(itemId || ''),
    episode: Number(episode || 1),
    positionMs: Number(positionMs || 0),
    durationMs: Number(durationMs || 0)
  });
}

export async function bridgeSubscribeList(offset, count) {
  return await bridgeAccountCall('subscribeList', {
    offset: Number(offset || 0),
    count: Number(count || 20)
  });
}

export async function bridgeSubscribeAction(seriesId, contentType, itemType, subscribe, itemId) {
  const cleanId = String(seriesId || '').replace(/^hongguo:/, '');
  const cleanItemId = String(itemId || '').replace(/^hongguo:/, '').trim();
  const action = subscribe ? 'subscribeAction' : 'subscribeDelete';
  const payload = {
    seriesId: cleanId,
    contentType: Number(contentType || 1002),
    itemType: Number(itemType || 1)
  };
  if (!subscribe && cleanItemId) {
    payload.itemId = cleanItemId;
  }
  return await bridgeAccountCall(action, payload);
}

export function bridgeHasCoverFeature() {
  if (!isBridgeReady() || !spider) return false;
  const features = spider.meta && Array.isArray(spider.meta.features) ? spider.meta.features : [];
  return features.indexOf('cover') >= 0 && typeof spider.cover === 'function';
}

export async function bridgeResolveCover(url) {
  if (!bridgeHasCoverFeature()) return null;
  try {
    const res = await spider.cover(String(url || ''));
    if (res == null) return null;
    if (typeof res === 'string') {
      const trimmed = res.trim();
      if (!trimmed) return null;
      if (trimmed.indexOf('data:') === 0) {
        const commaIdx = trimmed.indexOf(',');
        if (commaIdx <= 5) return null;
        const header = trimmed.substring(5, commaIdx);
        const mimeType = header.split(';')[0].trim();
        return { data: trimmed.substring(commaIdx + 1), mimeType: mimeType };
      }
      return { url: trimmed };
    }
    if (typeof res === 'object') {
      return res;
    }
    return null;
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'bridgeResolveCover error: %{public}s', formatError(e));
    return null;
  }
}

export function bridgeTakeBlob(blobId) {
  if (typeof globalThis.__thlTakeBlob === 'function') {
    return globalThis.__thlTakeBlob(String(blobId || ''));
  }
  return null;
}
