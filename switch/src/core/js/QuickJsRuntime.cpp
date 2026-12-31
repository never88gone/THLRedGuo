#include "core/js/QuickJsRuntime.hpp"

#include <algorithm>
#include <cstdlib>

#include <nlohmann/json.hpp>

#ifdef THL_HAVE_QUICKJS
extern "C" {
#include <quickjs.h>
}
#endif

#include "core/crypto/AesCrypto.hpp"
#include "core/http/HttpClient.hpp"
#include "core/js/HongguoNativeSigningConfig.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

DramaItem parseDramaItem(const json& j, const std::string& sourceId) {
    DramaItem d;
    if (j.contains("vod_id")) d.id = j["vod_id"].is_string() ? j["vod_id"].get<std::string>() : j["vod_id"].dump();
    else if (j.contains("id")) d.id = j["id"].is_string() ? j["id"].get<std::string>() : j["id"].dump();
    d.title = j.value("vod_name", j.value("title", ""));
    d.coverUrl = j.value("vod_pic", j.value("cover", j.value("coverUrl", "")));
    d.remarks = j.value("vod_remarks", j.value("remarks", ""));
    d.episodeCount = j.value("vod_episodes", j.value("episode_cnt", 0));
    d.intro = j.value("vod_content", j.value("intro", ""));
    d.category = j.value("vod_category", "");
    d.heat = j.value("vod_heat", "");
    d.onlineDate = j.value("vod_year", "");
    d.releaseStatus = j.value("vod_release_status", "");
    d.onlineSubscribed = j.value("vod_subscribed", false);
    d.contentType = j.value("vod_content_type", 0);
    d.itemType = j.value("vod_item_type", 0);
    d.source = sourceId;
    if (j.contains("tags") && j["tags"].is_array()) {
        for (const auto& t : j["tags"]) {
            if (t.is_string()) d.tags.push_back(t.get<std::string>());
        }
    }
    return d;
}

std::vector<EpisodeInfo> parseEpisodesFromPlayUrl(const std::string& playFrom, const std::string& playUrl) {
    std::vector<EpisodeInfo> out;
    if (playUrl.empty()) return out;
    std::string flag = "default";
    auto fsep = playFrom.find("$$$");
    flag = fsep != std::string::npos ? playFrom.substr(0, fsep) : (playFrom.empty() ? "default" : playFrom);

    std::string group = playUrl;
    auto gsep = playUrl.find("$$$");
    if (gsep != std::string::npos) group = playUrl.substr(0, gsep);

    size_t start = 0;
    int idx = 1;
    while (start < group.size()) {
        auto hash = group.find('#', start);
        std::string entry = (hash == std::string::npos) ? group.substr(start) : group.substr(start, hash - start);
        if (!entry.empty()) {
            EpisodeInfo ep;
            ep.index = idx++;
            ep.flag = flag;
            auto dollar = entry.find('$');
            if (dollar != std::string::npos) {
                ep.title = entry.substr(0, dollar);
                ep.rawUrl = entry.substr(dollar + 1);
            } else {
                ep.title = "第" + std::to_string(ep.index) + "集";
                ep.rawUrl = entry;
            }
            ep.episodeId = ep.rawUrl;
            out.push_back(ep);
        }
        if (hash == std::string::npos) break;
        start = hash + 1;
    }
    return out;
}

#ifdef THL_HAVE_QUICKJS
JSValue nativeFetch(JSContext* ctx, JSValueConst, int argc, JSValueConst* argv) {
    if (argc < 1) return JS_NewString(ctx, "{}");
    const char* raw = JS_ToCString(ctx, argv[0]);
    if (!raw) return JS_NewString(ctx, "{}");
    std::string payloadStr(raw);
    JS_FreeCString(ctx, raw);

    json reqJson = json::parse(payloadStr, nullptr, false);
    if (reqJson.is_discarded() || !reqJson.is_object()) {
        return JS_NewString(ctx, R"({"status":0,"error":"invalid payload"})");
    }

    HttpRequest req;
    req.url = reqJson.value("url", "");
    req.method = reqJson.value("method", "GET");
    req.followRedirects = reqJson.value("followRedirects", true);
    req.timeoutMs = std::min(30000, std::max(3000, reqJson.value("timeoutMs", 12000)));
    if (reqJson.contains("headers") && reqJson["headers"].is_object()) {
        for (auto it = reqJson["headers"].begin(); it != reqJson["headers"].end(); ++it) {
            if (it.value().is_string()) req.headers[it.key()] = it.value().get<std::string>();
        }
    }
    std::string bodyB64 = reqJson.value("bodyBase64", "");
    if (!bodyB64.empty()) {
        req.body = AesCrypto::base64Decode(bodyB64);
    } else {
        std::string bodyStr = reqJson.value("body", "");
        if (!bodyStr.empty()) {
            req.body.assign(bodyStr.begin(), bodyStr.end());
        }
    }
    std::string responseType = reqJson.value("responseType", "");
    bool wantsBinary = (responseType == "blob" || responseType == "base64");
    req.maxBytes = wantsBinary ? 8 * 1024 * 1024 : 2 * 1024 * 1024;

    HttpResponse resp = HttpClient::instance().perform(req);
    json out;
    out["status"] = resp.status;
    out["headers"] = resp.headers;
    out["setCookies"] = resp.setCookies;
    out["error"] = resp.error;
    if (wantsBinary) {
        out["body"] = "";
        out["bodyBase64"] = AesCrypto::base64Encode(resp.body);
    } else {
        out["body"] = resp.text();
        out["bodyBase64"] = "";
    }
    return JS_NewString(ctx, out.dump().c_str());
}

std::vector<uint8_t> decodeKeyBytes(const std::string& val, const std::string& enc) {
    if (enc == "hex") return AesCrypto::hexDecode(val);
    if (enc == "base64") return AesCrypto::base64Decode(val);
    return std::vector<uint8_t>(val.begin(), val.end());
}

JSValue nativeDecryptAesCbc(JSContext* ctx, JSValueConst, int argc, JSValueConst* argv) {
    if (argc < 2) return JS_NewString(ctx, R"({"error":"missing args"})");
    const char* b64Ptr = JS_ToCString(ctx, argv[0]);
    const char* optsPtr = JS_ToCString(ctx, argv[1]);
    std::string b64 = b64Ptr ? b64Ptr : "";
    std::string optsStr = optsPtr ? optsPtr : "{}";
    if (b64Ptr) JS_FreeCString(ctx, b64Ptr);
    if (optsPtr) JS_FreeCString(ctx, optsPtr);

    auto raw = AesCrypto::base64Decode(b64);
    if (raw.empty()) return JS_NewString(ctx, R"({"error":"empty cipher"})");
    json opts = json::parse(optsStr, nullptr, false);
    if (opts.is_discarded()) opts = json::object();

    bool passthrough = opts.value("passthroughPlainImage", true);
    if (passthrough) {
        std::string plainMime = AesCrypto::detectImageMime(raw);
        if (!plainMime.empty()) {
            json ok = {{"data", AesCrypto::base64Encode(raw)}, {"mimeType", plainMime}};
            return JS_NewString(ctx, ok.dump().c_str());
        }
    }
    auto key = decodeKeyBytes(opts.value("key", ""), opts.value("keyEncoding", "utf8"));
    auto iv = decodeKeyBytes(opts.value("iv", ""), opts.value("ivEncoding", "utf8"));
    std::vector<uint8_t> plain;
    if (!AesCrypto::aes128CbcDecryptPkcs7(key, iv, raw, plain)) {
        return JS_NewString(ctx, R"({"error":"AES-CBC decrypt failed"})");
    }
    std::string mime = AesCrypto::detectImageMime(plain);
    if (mime.empty()) return JS_NewString(ctx, R"({"error":"invalid image output"})");
    json ok = {{"data", AesCrypto::base64Encode(plain)}, {"mimeType", mime}};
    return JS_NewString(ctx, ok.dump().c_str());
}

JSValue nativeRecordDiagnostic(JSContext* ctx, JSValueConst, int argc, JSValueConst* argv) {
    if (argc >= 1) {
        const char* raw = JS_ToCString(ctx, argv[0]);
        if (raw) {
            json j = json::parse(raw, nullptr, false);
            JS_FreeCString(ctx, raw);
            if (!j.is_discarded() && j.is_object()) {
                RuntimeLogger::instance().recordNetwork({
                    j.value("time", static_cast<int64_t>(0)),
                    j.value("method", "GET"),
                    j.value("url", ""),
                    j.value("status", 0),
                    j.value("durationMs", static_cast<int64_t>(0)),
                    j.value("ok", false),
                    j.value("error", "")
                });
            }
        }
    }
    return JS_UNDEFINED;
}

JSValue nativeLog(JSContext* ctx, JSValueConst, int argc, JSValueConst* argv) {
    if (argc >= 2) {
        const char* lvl = JS_ToCString(ctx, argv[0]);
        const char* msg = JS_ToCString(ctx, argv[1]);
        std::string level = lvl ? lvl : "info";
        std::string text = msg ? msg : "";
        if (lvl) JS_FreeCString(ctx, lvl);
        if (msg) JS_FreeCString(ctx, msg);
        if (level == "error") RuntimeLogger::instance().error("JS", text);
        else if (level == "warn") RuntimeLogger::instance().warn("JS", text);
        else RuntimeLogger::instance().info("JS", text);
    }
    return JS_UNDEFINED;
}

void pumpJobs(JSRuntime* rt) {
    JSContext* ctx1 = nullptr;
    for (int i = 0; i < 1024; ++i) {
        int err = JS_ExecutePendingJob(rt, &ctx1);
        if (err <= 0) break;
    }
}
#endif

}

QuickJsRuntime& QuickJsRuntime::instance() {
    static QuickJsRuntime inst;
    return inst;
}

QuickJsRuntime::~QuickJsRuntime() {
    shutdown();
}

void QuickJsRuntime::shutdown() {
    std::lock_guard<std::mutex> lock(mutex_);
    destroyContextLocked();
}

void QuickJsRuntime::destroyContextLocked() {
#ifdef THL_HAVE_QUICKJS
    if (ctx_) {
        JS_FreeContext(static_cast<JSContext*>(ctx_));
        ctx_ = nullptr;
    }
    if (rt_) {
        JS_FreeRuntime(static_cast<JSRuntime*>(rt_));
        rt_ = nullptr;
    }
#endif
    ready_ = false;
}

void QuickJsRuntime::applySigningConfigLocked() {
#ifdef THL_HAVE_QUICKJS
    if (!ctx_ || !rt_) return;
    JS_UpdateStackTop(static_cast<JSRuntime*>(rt_));
    auto* ctx = static_cast<JSContext*>(ctx_);
    JSValue global = JS_GetGlobalObject(ctx);
    JSValue setter = JS_GetPropertyStr(ctx, global, "__thlBridgeSetSigningConfig");
    if (JS_IsFunction(ctx, setter)) {
        auto cfg = HongguoNativeSigningConfig::current();
        if (SourceManager::isOfficialTrusted(meta_) && cfg.has_value()) {
            JSValue argv[2] = {
                JS_NewString(ctx, cfg->id.c_str()),
                JS_NewString(ctx, cfg->material.c_str())
            };
            JSValue r = JS_Call(ctx, setter, global, 2, argv);
            JS_FreeValue(ctx, r);
            JS_FreeValue(ctx, argv[0]);
            JS_FreeValue(ctx, argv[1]);
        } else {
            JSValue argv[2] = {JS_NewString(ctx, ""), JS_NewString(ctx, "")};
            JSValue r = JS_Call(ctx, setter, global, 2, argv);
            JS_FreeValue(ctx, r);
            JS_FreeValue(ctx, argv[0]);
            JS_FreeValue(ctx, argv[1]);
        }
    }
    JS_FreeValue(ctx, setter);
    JS_FreeValue(ctx, global);
#endif
}

bool QuickJsRuntime::loadSource(const JsSourceMeta& source) {
    std::lock_guard<std::mutex> lock(mutex_);
    destroyContextLocked();
    meta_ = source;
#ifdef THL_HAVE_QUICKJS
    std::string envCode = StoragePaths::readTextFile(StoragePaths::instance().romfsJsDir() + "/env.js");
    std::string bridgeCode = StoragePaths::readTextFile(StoragePaths::instance().romfsJsDir() + "/bridge.js");
    std::string srcCode = SourceManager::instance().loadScript(source);
    if (envCode.empty() || bridgeCode.empty() || srcCode.empty()) {
        RuntimeLogger::instance().error("QuickJS", "缺少运行环境脚本或数据源脚本");
        return false;
    }

    auto* rt = JS_NewRuntime();
    if (!rt) return false;
    JS_SetMemoryLimit(rt, 64 * 1024 * 1024);
    JS_SetMaxStackSize(rt, 256 * 1024);
    JS_UpdateStackTop(rt);
    auto* ctx = JS_NewContext(rt);
    if (!ctx) {
        JS_FreeRuntime(rt);
        return false;
    }

    JSValue global = JS_GetGlobalObject(ctx);
    JS_SetPropertyStr(ctx, global, "__nativeFetch", JS_NewCFunction(ctx, nativeFetch, "__nativeFetch", 1));
    JS_SetPropertyStr(ctx, global, "__nativeDecryptAesCbc", JS_NewCFunction(ctx, nativeDecryptAesCbc, "__nativeDecryptAesCbc", 2));
    JS_SetPropertyStr(ctx, global, "__nativeRecordDiagnostic", JS_NewCFunction(ctx, nativeRecordDiagnostic, "__nativeRecordDiagnostic", 1));
    JS_SetPropertyStr(ctx, global, "__nativeLog", JS_NewCFunction(ctx, nativeLog, "__nativeLog", 2));
    JS_FreeValue(ctx, global);

    auto evalChunk = [&](const std::string& code, const char* filename) -> bool {
        JSValue val = JS_Eval(ctx, code.c_str(), code.size(), filename, JS_EVAL_TYPE_GLOBAL);
        if (JS_IsException(val)) {
            JSValue exc = JS_GetException(ctx);
            const char* str = JS_ToCString(ctx, exc);
            RuntimeLogger::instance().error("QuickJS", std::string(filename) + ": " + (str ? str : "exception"));
            if (str) JS_FreeCString(ctx, str);
            JS_FreeValue(ctx, exc);
            JS_FreeValue(ctx, val);
            return false;
        }
        JS_FreeValue(ctx, val);
        pumpJobs(rt);
        return true;
    };

    if (!evalChunk(envCode, "env.js") ||
        !evalChunk(srcCode, source.filePath.c_str()) ||
        !evalChunk(bridgeCode, "bridge.js")) {
        JS_FreeContext(ctx);
        JS_FreeRuntime(rt);
        return false;
    }

    rt_ = rt;
    ctx_ = ctx;
    applySigningConfigLocked();
    if (pendingCookieActive_) {
        JSValue g = JS_GetGlobalObject(ctx);
        JSValue fn = JS_GetPropertyStr(ctx, g, "__thlBridgeSetAccountCookie");
        if (JS_IsFunction(ctx, fn)) {
            JSValue argv[2] = {JS_NewBool(ctx, 1), JS_NewString(ctx, pendingCookie_.c_str())};
            JSValue r = JS_Call(ctx, fn, g, 2, argv);
            JS_FreeValue(ctx, r);
            JS_FreeValue(ctx, argv[0]);
            JS_FreeValue(ctx, argv[1]);
        }
        JS_FreeValue(ctx, fn);
        JS_FreeValue(ctx, g);
    }
    ready_ = true;
    RuntimeLogger::instance().info("QuickJS", "数据源已加载: " + source.name + " (" + source.version + ")");
    return true;
#else
    RuntimeLogger::instance().warn("QuickJS", "当前构建未链接 QuickJS 运行库");
    return false;
#endif
}

bool QuickJsRuntime::reload() {
    if (meta_.filePath.empty()) return false;
    return loadSource(meta_);
}

void QuickJsRuntime::setAccountCookie(bool active, const std::string& cookieHeader) {
    std::lock_guard<std::mutex> lock(mutex_);
    pendingCookieActive_ = active;
    pendingCookie_ = active ? cookieHeader : "";
#ifdef THL_HAVE_QUICKJS
    if (!ctx_ || !rt_) return;
    JS_UpdateStackTop(static_cast<JSRuntime*>(rt_));
    auto* ctx = static_cast<JSContext*>(ctx_);
    JSValue g = JS_GetGlobalObject(ctx);
    JSValue fn = JS_GetPropertyStr(ctx, g, "__thlBridgeSetAccountCookie");
    if (JS_IsFunction(ctx, fn)) {
        JSValue argv[2] = {JS_NewBool(ctx, active ? 1 : 0), JS_NewString(ctx, pendingCookie_.c_str())};
        JSValue r = JS_Call(ctx, fn, g, 2, argv);
        JS_FreeValue(ctx, r);
        JS_FreeValue(ctx, argv[0]);
        JS_FreeValue(ctx, argv[1]);
    }
    JS_FreeValue(ctx, fn);
    JS_FreeValue(ctx, g);
#endif
}

std::string QuickJsRuntime::callBridgeLocked(const std::string& action, const std::string& argsJson) {
#ifdef THL_HAVE_QUICKJS
    if (!ctx_ || !rt_) return R"({"__error":"NOT_READY"})";
    auto* ctx = static_cast<JSContext*>(ctx_);
    auto* rt = static_cast<JSRuntime*>(rt_);
    JS_UpdateStackTop(rt);
    JSValue global = JS_GetGlobalObject(ctx);
    JSValue fn = JS_GetPropertyStr(ctx, global, "__thlBridgeCall");
    if (!JS_IsFunction(ctx, fn)) {
        JS_FreeValue(ctx, fn);
        JS_FreeValue(ctx, global);
        return R"({"__error":"BRIDGE_MISSING"})";
    }
    JSValue argv[2] = {JS_NewString(ctx, action.c_str()), JS_NewString(ctx, argsJson.c_str())};
    JSValue promise = JS_Call(ctx, fn, global, 2, argv);
    JS_FreeValue(ctx, argv[0]);
    JS_FreeValue(ctx, argv[1]);
    JS_FreeValue(ctx, fn);
    JS_FreeValue(ctx, global);

    pumpJobs(rt);

    if (JS_IsException(promise)) {
        JSValue exc = JS_GetException(ctx);
        JS_FreeValue(ctx, exc);
        JS_FreeValue(ctx, promise);
        return R"({"__error":"EXCEPTION"})";
    }

    std::string out = "null";
    JSPromiseStateEnum state = JS_PromiseState(ctx, promise);
    if (state == JS_PROMISE_FULFILLED) {
        JSValue res = JS_PromiseResult(ctx, promise);
        const char* str = JS_ToCString(ctx, res);
        if (str) {
            out = str;
            JS_FreeCString(ctx, str);
        }
        JS_FreeValue(ctx, res);
    } else if (state == JS_PROMISE_REJECTED) {
        JSValue err = JS_PromiseResult(ctx, promise);
        const char* str = JS_ToCString(ctx, err);
        json eObj = {{"__error", str ? str : "REJECTED"}};
        out = eObj.dump();
        if (str) JS_FreeCString(ctx, str);
        JS_FreeValue(ctx, err);
    } else if (JS_IsString(promise)) {
        const char* str = JS_ToCString(ctx, promise);
        if (str) {
            out = str;
            JS_FreeCString(ctx, str);
        }
    }
    JS_FreeValue(ctx, promise);
    return out;
#else
    (void)action;
    (void)argsJson;
    return R"({"__error":"NO_QUICKJS"})";
#endif
}

bool QuickJsRuntime::hasCoverFeature() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!ready_) return false;
    json res = json::parse(callBridgeLocked("hasCoverFeature", "[]"), nullptr, false);
    return !res.is_discarded() && res.value("ok", false);
}

std::string QuickJsRuntime::resolveCoverJson(const std::string& url) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!ready_) return "null";
    return callBridgeLocked("resolveCover", json::array({url}).dump());
}

std::vector<CategoryItem> QuickJsRuntime::getCategories() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<CategoryItem> out;
    if (!ready_) return out;
    json res = json::parse(callBridgeLocked("home", "[false]"), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    std::string arrKey = res.contains("class") ? "class" : "classes";
    if (!res.contains(arrKey) || !res[arrKey].is_array()) return out;
    for (const auto& c : res[arrKey]) {
        if (!c.is_object()) continue;
        CategoryItem item;
        item.id = c.value("type_id", c.value("id", ""));
        item.name = c.value("type_name", c.value("name", ""));
        if (!item.name.empty()) out.push_back(item);
    }
    return out;
}

std::pair<std::vector<DramaItem>, bool> QuickJsRuntime::getCategoryList(const std::string& tid, int page) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<DramaItem> list;
    if (!ready_) return {list, false};
    int reqPage = std::max(1, page);
    json extend = {{"limit", 24}, {"pageSize", 24}};
    json args = json::array({tid, reqPage, false, extend});
    json res = json::parse(callBridgeLocked("category", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return {list, false};
    if (res.contains("list") && res["list"].is_array()) {
        for (const auto& item : res["list"]) {
            if (item.is_object()) list.push_back(parseDramaItem(item, meta_.id));
        }
    }
    int curPage = res.value("page", reqPage);
    int pageCount = res.value("pagecount", res.value("pageCount", 0));
    bool hasMore = false;
    if (res.contains("hasMore") && res["hasMore"].is_boolean()) {
        hasMore = res["hasMore"].get<bool>();
    } else if (pageCount > 0) {
        hasMore = curPage < pageCount;
    } else {
        hasMore = !list.empty();
    }
    if (list.empty()) hasMore = false;
    return {list, hasMore};
}

std::vector<DramaItem> QuickJsRuntime::search(const std::string& query, int page) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<DramaItem> list;
    if (!ready_) return list;
    json args = json::array({query, false, std::max(1, page)});
    json res = json::parse(callBridgeLocked("search", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return list;
    if (res.contains("list") && res["list"].is_array()) {
        for (const auto& item : res["list"]) {
            if (item.is_object()) list.push_back(parseDramaItem(item, meta_.id));
        }
    }
    return list;
}

std::vector<std::string> QuickJsRuntime::getSuggestions(const std::string& query) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<std::string> out;
    if (!ready_ || query.empty()) return out;
    json res = json::parse(callBridgeLocked("suggestions", json::array({query}).dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    if (res.contains("items") && res["items"].is_array()) {
        for (const auto& v : res["items"]) {
            if (v.is_string()) out.push_back(v.get<std::string>());
        }
    }
    return out;
}

DramaDetail QuickJsRuntime::getDetail(const std::string& id, bool* okOut) {
    std::lock_guard<std::mutex> lock(mutex_);
    DramaDetail detail;
    if (okOut) *okOut = false;
    if (!ready_) return detail;
    json res = json::parse(callBridgeLocked("detail", json::array({id}).dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object() || res.contains("__error")) return detail;
    const json* obj = &res;
    if (res.contains("list") && res["list"].is_array() && !res["list"].empty() && res["list"][0].is_object()) {
        obj = &res["list"][0];
    }
    DramaItem base = parseDramaItem(*obj, meta_.id);
    static_cast<DramaItem&>(detail) = base;
    detail.accessibleCount = obj->value("accessible_count", 0);
    std::string playFrom = obj->value("vod_play_from", "");
    std::string playUrl = obj->value("vod_play_url", "");
    detail.episodes = parseEpisodesFromPlayUrl(playFrom, playUrl);
    if (detail.episodeCount == 0) detail.episodeCount = static_cast<int>(detail.episodes.size());
    if (okOut) *okOut = !detail.id.empty();
    return detail;
}

std::vector<SeasonInfo> QuickJsRuntime::getSeriesSeasons(const std::string& dramaId) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<SeasonInfo> out;
    if (!ready_) return out;
    json res = json::parse(callBridgeLocked("seriesSeasons", json::array({dramaId}).dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    if (res.contains("list") && res["list"].is_array()) {
        int idx = 1;
        for (const auto& item : res["list"]) {
            if (!item.is_object()) continue;
            SeasonInfo s;
            s.seasonId = item.value("seasonId", item.value("vod_id", ""));
            s.dramaId = item.value("dramaId", item.value("vod_id", ""));
            s.seasonName = item.value("seasonName", item.value("vod_name", "第" + std::to_string(idx) + "季"));
            s.seasonIndex = item.value("season", idx);
            s.coverUrl = item.value("coverUrl", item.value("vod_pic", ""));
            s.episodeCount = item.value("episodeCount", item.value("episode_cnt", 0));
            s.releaseStatus = item.value("releaseStatus", "");
            s.playable = item.value("playable", true);
            s.isSelected = (s.dramaId == dramaId || s.seasonId == dramaId);
            out.push_back(s);
            ++idx;
        }
    }
    return out;
}

PlayResult QuickJsRuntime::resolvePlay(const std::string& flag,
                                       const std::string& rawUrl,
                                       int quality,
                                       const std::string& seriesId,
                                       const std::string& avoidUrl) {
    std::lock_guard<std::mutex> lock(mutex_);
    PlayResult out;
    if (!ready_) {
        out.error = "JS_NOT_READY";
        return out;
    }
    json extra = {{"quality", quality}, {"seriesId", seriesId}, {"avoidUrl", avoidUrl}};
    json args = json::array({flag.empty() ? "default" : flag, rawUrl, json::array({extra})});
    json res = json::parse(callBridgeLocked("play", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) {
        out.error = "PLAY_PARSE_ERROR";
        return out;
    }
    out.url = res.value("url", "");
    out.parse = res.value("parse", 0);
    out.decryptionKey = res.value("decryptionKey", "");
    out.mediaBytes = res.value("mediaBytes", static_cast<int64_t>(0));
    out.mimeType = res.value("mimeType", "");
    out.quality = res.value("quality", quality);
    out.expiresAt = res.value("expiresAt", static_cast<int64_t>(0));
    out.episodeId = res.value("episodeId", "");
    out.danmakuId = res.value("danmakuId", "");
    out.error = res.value("error", res.value("__error", ""));
    if (res.contains("header") && res["header"].is_object()) {
        for (auto it = res["header"].begin(); it != res["header"].end(); ++it) {
            if (it.value().is_string()) out.headers[it.key()] = it.value().get<std::string>();
        }
    }
    if (res.contains("qualities") && res["qualities"].is_array()) {
        for (const auto& q : res["qualities"]) {
            if (q.is_number_integer()) out.qualities.push_back(q.get<int>());
        }
    }
    return out;
}

DanmakuPageResult QuickJsRuntime::getDanmaku(const std::string& danmakuId, int64_t startMs, int64_t durationMs) {
    std::lock_guard<std::mutex> lock(mutex_);
    DanmakuPageResult out;
    out.episodeId = danmakuId;
    out.startMs = startMs;
    out.nextMs = startMs + durationMs;
    if (!ready_ || danmakuId.empty()) return out;
    json args = json::array({danmakuId, startMs, durationMs});
    json res = json::parse(callBridgeLocked("danmaku", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextMs = res.value("nextMs", out.nextMs);
    if (res.contains("items") && res["items"].is_array()) {
        for (const auto& v : res["items"]) {
            if (!v.is_object()) continue;
            DanmakuItem d;
            d.id = v.value("id", "");
            d.text = v.value("text", v.value("content", ""));
            d.offsetMs = v.value("offsetMs", v.value("timeMs", static_cast<int64_t>(0)));
            d.color = v.value("color", "#FFFFFF");
            d.mode = v.value("mode", 0);
            d.likes = v.value("likes", 0);
            if (!d.text.empty()) out.items.push_back(d);
        }
    }
    return out;
}

std::vector<DramaItem> QuickJsRuntime::getFeed(int page, const std::string& session) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<DramaItem> list;
    if (!ready_) return list;
    json args = json::array({std::max(1, page), session});
    json res = json::parse(callBridgeLocked("feed", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return list;
    if (res.contains("list") && res["list"].is_array()) {
        for (const auto& item : res["list"]) {
            if (item.is_object()) list.push_back(parseDramaItem(item, meta_.id));
        }
    }
    return list;
}

std::vector<RankingBoard> QuickJsRuntime::getRankingBoards() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<RankingBoard> boards;
    if (!ready_) return boards;
    json res = json::parse(callBridgeLocked("rankingBoards", "[]"), nullptr, false);
    if (res.is_discarded()) return boards;
    const json* arr = nullptr;
    if (res.is_array()) arr = &res;
    else if (res.is_object() && res.contains("items") && res["items"].is_array()) arr = &res["items"];
    if (!arr) return boards;
    for (const auto& b : *arr) {
        if (!b.is_object()) continue;
        boards.push_back({b.value("id", ""), b.value("name", ""), b.value("description", "每日实时更新"), {}});
    }
    return boards;
}

RankingPageResult QuickJsRuntime::getRankings(const std::string& boardId, int page) {
    std::lock_guard<std::mutex> lock(mutex_);
    RankingPageResult out;
    out.page = std::max(1, page);
    if (!ready_) return out;
    json args = json::array({boardId, out.page});
    json res = json::parse(callBridgeLocked("rankings", args.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    if (res.contains("list") && res["list"].is_array()) {
        int rank = (out.page - 1) * 20 + 1;
        for (const auto& raw : res["list"]) {
            if (!raw.is_object()) continue;
            DramaItem d = parseDramaItem(raw, meta_.id);
            RankingItem r;
            r.dramaId = d.id;
            r.rank = rank++;
            r.title = d.title;
            r.coverUrl = d.coverUrl;
            r.heat = d.heat;
            r.trend = r.rank == 1 ? "top" : (r.rank % 2 == 0 ? "up" : "same");
            r.remarks = d.remarks;
            r.contentType = d.contentType;
            out.items.push_back(r);
        }
    }
    int curPage = res.value("page", out.page);
    int pageCount = res.value("pagecount", res.value("pageCount", 0));
    out.page = curPage;
    out.pageCount = pageCount;
    if (res.contains("hasMore") && res["hasMore"].is_boolean()) {
        out.hasMore = res["hasMore"].get<bool>();
    } else if (pageCount > 0) {
        out.hasMore = curPage < pageCount;
    } else {
        out.hasMore = !out.items.empty();
    }
    if (out.items.empty()) out.hasMore = false;
    return out;
}

std::string QuickJsRuntime::callAccountJson(const std::string& action, const std::string& payloadJson) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!ready_) return "null";
    json payload = json::parse(payloadJson, nullptr, false);
    if (payload.is_discarded()) payload = json::object();
    json args = json::array({action, payload, json::object()});
    return callBridgeLocked("accountCall", args.dump());
}

std::string QuickJsRuntime::buildAccountRequestJson(const std::string& action, const std::string& payloadJson) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!ready_) return R"({"__error":"NOT_READY"})";
    json payload = json::parse(payloadJson, nullptr, false);
    if (payload.is_discarded()) payload = json::object();
    return callBridgeLocked("accountRequest", json::array({action, payload}).dump());
}

std::string QuickJsRuntime::parseAccountResponseJson(const std::string& action, const std::string& bodyText) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!ready_) return R"({"__error":"NOT_READY"})";
    return callBridgeLocked("accountParse", json::array({action, bodyText}).dump());
}

}
