#include "core/engine/CoreEngine.hpp"

#include <nlohmann/json.hpp>

#include "core/js/QuickJsRuntime.hpp"
#include "core/js/SourceManager.hpp"
#include "core/storage/LocalStore.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

std::string stripPrefix(const std::string& id) {
    if (id.rfind("hongguo:", 0) == 0) return id.substr(8);
    return id;
}

}

CoreEngine& CoreEngine::instance() {
    static CoreEngine inst;
    return inst;
}

bool CoreEngine::initialize() {
    SourceManager::instance().scan();
    JsSourceMeta active = SourceManager::instance().activeSource();
    if (active.id.empty()) return false;
    return QuickJsRuntime::instance().loadSource(active);
}

bool CoreEngine::switchSource(const std::string& sourceId) {
    if (!SourceManager::instance().setActiveSource(sourceId)) return false;
    JsSourceMeta active = SourceManager::instance().activeSource();
    return QuickJsRuntime::instance().loadSource(active);
}

bool CoreEngine::reloadSpider() {
    return QuickJsRuntime::instance().reload();
}

bool CoreEngine::isReady() const {
    return QuickJsRuntime::instance().isReady();
}

std::string CoreEngine::activeSourceId() const {
    return QuickJsRuntime::instance().currentMeta().id;
}

std::string CoreEngine::activeSourceName() const {
    const auto& m = QuickJsRuntime::instance().currentMeta();
    return m.name.empty() ? "未加载数据源" : m.name;
}

std::string CoreEngine::spiderVersion() const {
    return QuickJsRuntime::instance().currentMeta().version;
}

std::vector<CategoryItem> CoreEngine::getCategories() {
    return QuickJsRuntime::instance().getCategories();
}

std::pair<std::vector<DramaItem>, bool> CoreEngine::loadCategoryDramas(const std::string& typeId, int page) {
    return QuickJsRuntime::instance().getCategoryList(typeId, page);
}

std::vector<DramaItem> CoreEngine::searchDramas(const std::string& query, int page) {
    if (query.empty()) return {};
    return QuickJsRuntime::instance().search(query, page);
}

std::vector<std::string> CoreEngine::getSearchSuggestions(const std::string& query) {
    return QuickJsRuntime::instance().getSuggestions(query);
}

DramaDetail CoreEngine::getDramaDetail(const std::string& id, bool* okOut) {
    DramaDetail detail = QuickJsRuntime::instance().getDetail(id, okOut);
    if (!detail.id.empty()) {
        detail.isFavorited = LocalStore::instance().isFollowed(detail.id);
        auto h = LocalStore::instance().findHistory(detail.id);
        if (!h.dramaId.empty()) {
            detail.lastWatchEpisode = h.episode;
            detail.lastWatchPositionMs = h.positionMs;
        }
    }
    return detail;
}

std::vector<SeasonInfo> CoreEngine::getSeriesSeasons(const std::string& dramaId) {
    return QuickJsRuntime::instance().getSeriesSeasons(dramaId);
}

PlayResult CoreEngine::resolvePlayback(const std::string& flag,
                                       const std::string& rawUrl,
                                       int quality,
                                       const std::string& seriesId,
                                       const std::string& avoidUrl) {
    return QuickJsRuntime::instance().resolvePlay(flag, rawUrl, quality, seriesId, avoidUrl);
}

DanmakuPageResult CoreEngine::getDanmaku(const std::string& danmakuId, int64_t startMs, int64_t durationMs) {
    return QuickJsRuntime::instance().getDanmaku(danmakuId, startMs, durationMs);
}

std::vector<DramaItem> CoreEngine::getFeedDramas(int page, const std::string& session) {
    return QuickJsRuntime::instance().getFeed(page, session);
}

std::vector<RankingBoard> CoreEngine::getRankingBoards() {
    auto boards = QuickJsRuntime::instance().getRankingBoards();
    if (boards.empty()) {
        return {
            {"hongguo-app:all:ranklist_hot_sc", "热播榜", "全网观众都在看的火爆短剧", {}},
            {"hongguo-app:all:ranklist_soar_sc", "飙升榜", "人气极速上涨好剧", {}},
            {"hongguo-app:all:ranklist_new_sc", "新剧榜", "本周新鲜出炉短剧首发", {}}
        };
    }
    return boards;
}

RankingPageResult CoreEngine::getRankings(const std::string& boardId, int page) {
    return QuickJsRuntime::instance().getRankings(boardId, page);
}

CommentPageResult CoreEngine::getComments(const std::string& bookId, const std::string& cursor, int count) {
    CommentPageResult out;
    json payload = {{"bookId", stripPrefix(bookId)}, {"cursor", cursor}, {"count", count}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("commentList", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextCursor = res.value("nextCursor", res.value("cursor", ""));
    out.hasMore = res.value("hasMore", false);
    out.total = res.value("total", 0);
    const json* arr = res.contains("items") && res["items"].is_array() ? &res["items"]
                    : (res.contains("list") && res["list"].is_array() ? &res["list"] : nullptr);
    if (arr) {
        for (const auto& c : *arr) {
            if (!c.is_object()) continue;
            CommentItem item;
            item.id = c.value("id", "");
            item.userId = c.value("userId", "");
            item.userName = c.value("userName", c.value("nickname", c.value("author", "")));
            item.avatarUrl = c.value("avatar", c.value("avatarUrl", ""));
            item.content = c.value("content", c.value("text", ""));
            item.createdAt = c.value("createdAt", static_cast<int64_t>(0));
            item.likeCount = c.value("likeCount", c.value("likes", 0));
            item.replyCount = c.value("replyCount", c.value("replies", 0));
            item.liked = c.value("liked", false);
            out.items.push_back(item);
        }
    }
    return out;
}

CommentReplyPageResult CoreEngine::getCommentReplies(const std::string& commentId,
                                                     const std::string& bookId,
                                                     const std::string& cursor,
                                                     int count) {
    CommentReplyPageResult out;
    json payload = {{"commentId", commentId}, {"bookId", stripPrefix(bookId)}, {"cursor", cursor}, {"count", count}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("commentReplyList", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextCursor = res.value("nextCursor", res.value("cursor", ""));
    out.hasMore = res.value("hasMore", false);
    const json* arr = res.contains("items") && res["items"].is_array() ? &res["items"]
                    : (res.contains("list") && res["list"].is_array() ? &res["list"] : nullptr);
    if (arr) {
        for (const auto& c : *arr) {
            if (!c.is_object()) continue;
            CommentReplyItem item;
            item.id = c.value("id", "");
            item.userId = c.value("userId", "");
            item.userName = c.value("userName", c.value("author", c.value("nickname", "")));
            item.replyToName = c.value("replyToName", "");
            item.avatarUrl = c.value("avatar", "");
            item.content = c.value("content", c.value("text", ""));
            item.createdAt = c.value("createdAt", static_cast<int64_t>(0));
            item.likeCount = c.value("likeCount", c.value("likes", 0));
            out.items.push_back(item);
        }
    }
    return out;
}

std::vector<DramaItem> CoreEngine::getCreatorWorks(const std::string& userId, const std::string& cursor, int count) {
    std::vector<DramaItem> out;
    json payload = {{"userId", userId}, {"cursor", cursor}, {"count", count}, {"commentSource", 1506}, {"tabType", 23}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("creatorWorks", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object() || !res.contains("items") || !res["items"].is_array()) return out;
    for (const auto& item : res["items"]) {
        if (!item.is_object()) continue;
        DramaItem d;
        d.id = item.value("id", item.value("vod_id", ""));
        d.title = item.value("title", item.value("vod_name", ""));
        d.coverUrl = item.value("cover", item.value("vod_pic", ""));
        d.remarks = item.value("remarks", "");
        d.source = activeSourceId();
        out.push_back(d);
    }
    return out;
}

AnchorItem CoreEngine::getCreatorProfile(const std::string& userId) {
    AnchorItem a;
    json payload = {{"userId", userId}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("creatorProfile", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object() || res.contains("__error")) return a;
    a.userId = res.value("userId", userId);
    a.nickname = res.value("nickname", res.value("name", ""));
    a.avatarUrl = res.value("avatar", res.value("avatarUrl", ""));
    a.bio = res.value("bio", res.value("signature", ""));
    a.followerCount = res.value("followerCount", static_cast<int64_t>(0));
    a.worksCount = res.value("worksCount", static_cast<int64_t>(0));
    a.relativeType = res.value("relativeType", 2);
    a.isFollowing = res.value("isFollowing", false);
    return a;
}

bool CoreEngine::setCreatorFollowing(const std::string& userId, int relativeType, bool follow) {
    json payload = {{"userId", userId}, {"relativeType", relativeType}, {"follow", follow ? "1" : "0"}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("creatorFollow", payload.dump()), nullptr, false);
    return !res.is_discarded() && res.is_object() && !res.contains("__error");
}

LikedVideoPage CoreEngine::getLikedVideos(int offset, int count) {
    LikedVideoPage out;
    json payload = {{"offset", offset}, {"count", count}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("likedVideos", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextOffset = res.value("nextOffset", offset + count);
    out.hasMore = res.value("hasMore", false);
    if (res.contains("items") && res["items"].is_array()) {
        for (const auto& v : res["items"]) {
            if (!v.is_object()) continue;
            out.items.push_back({
                v.value("id", ""),
                v.value("seriesId", ""),
                v.value("itemId", ""),
                v.value("title", ""),
                v.value("cover", ""),
                v.value("episode", 1)
            });
        }
    }
    return out;
}

FollowingCreatorsPage CoreEngine::getFollowingCreators(const std::string& userId, int offset, int count) {
    FollowingCreatorsPage out;
    json payload = {{"userId", userId}, {"offset", offset}, {"count", count}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("followingCreators", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextOffset = res.value("nextOffset", offset + count);
    out.hasMore = res.value("hasMore", false);
    if (res.contains("items") && res["items"].is_array()) {
        for (const auto& v : res["items"]) {
            if (!v.is_object()) continue;
            AnchorItem a;
            a.userId = v.value("userId", "");
            a.nickname = v.value("nickname", "");
            a.avatarUrl = v.value("avatar", "");
            a.isFollowing = true;
            out.items.push_back(a);
        }
    }
    return out;
}

std::vector<CloudWatchEntry> CoreEngine::getCloudLibrary(bool history, const std::string& userId) {
    std::vector<CloudWatchEntry> out;
    json payload = history ? json::object() : json({{"userId", userId}});
    json res = json::parse(QuickJsRuntime::instance().callAccountJson(history ? "history" : "favorites", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object() || !res.contains("items") || !res["items"].is_array()) return out;
    for (const auto& v : res["items"]) {
        if (!v.is_object()) continue;
        CloudWatchEntry e;
        e.id = v.value("id", "");
        e.title = v.value("title", "");
        e.coverUrl = v.value("cover", "");
        e.episode = v.value("episode", 1);
        e.episodes = v.value("episodes", 0);
        e.positionMs = v.value("positionMs", static_cast<int64_t>(0));
        e.durationMs = v.value("durationMs", static_cast<int64_t>(0));
        e.updatedAtMs = v.value("updatedAtMs", static_cast<int64_t>(0));
        out.push_back(e);
    }
    return out;
}

SubscribePageResult CoreEngine::getSubscribeList(int offset, int count) {
    SubscribePageResult out;
    json payload = {{"offset", offset}, {"count", count}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("subscribeList", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.nextOffset = res.value("nextOffset", offset + count);
    out.hasMore = res.value("hasMore", false);
    if (res.contains("items") && res["items"].is_array()) {
        for (const auto& v : res["items"]) {
            if (!v.is_object()) continue;
            out.items.push_back({
                v.value("id", ""),
                v.value("itemId", ""),
                v.value("title", ""),
                v.value("cover", ""),
                v.value("onlineDate", ""),
                v.value("contentType", 1002),
                v.value("itemType", 1)
            });
        }
    }
    return out;
}

bool CoreEngine::setSubscribe(const std::string& seriesId, int contentType, int itemType, bool subscribe, const std::string& itemId) {
    std::string action = subscribe ? "subscribeAction" : "subscribeDelete";
    json payload = {{"seriesId", stripPrefix(seriesId)}, {"contentType", contentType}, {"itemType", itemType}};
    if (!subscribe && !itemId.empty()) payload["itemId"] = stripPrefix(itemId);
    json res = json::parse(QuickJsRuntime::instance().callAccountJson(action, payload.dump()), nullptr, false);
    return !res.is_discarded() && res.is_object() && !res.contains("__error");
}

SocialDetailResult CoreEngine::getSocialDetail(const std::string& seriesId) {
    SocialDetailResult out;
    json payload = {{"seriesId", stripPrefix(seriesId)}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("socialDetail", payload.dump()), nullptr, false);
    if (res.is_discarded() || !res.is_object()) return out;
    out.seriesId = stripPrefix(seriesId);
    out.favorited = res.value("favorited", false);
    out.favoriteCount = res.value("favoriteCount", static_cast<int64_t>(0));
    return out;
}

bool CoreEngine::updateCloudFavorite(const std::string& seriesId, bool favorite) {
    json payload = {{"seriesId", stripPrefix(seriesId)}, {"favorite", favorite}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("favoriteUpdate", payload.dump()), nullptr, false);
    return !res.is_discarded() && res.is_object() && !res.contains("__error");
}

bool CoreEngine::updateEpisodeLike(const std::string& seriesId, const std::string& itemId, bool like) {
    json payload = {{"seriesId", stripPrefix(seriesId)}, {"itemId", itemId}, {"like", like}};
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("likeUpdate", payload.dump()), nullptr, false);
    return !res.is_discarded() && res.is_object() && !res.contains("__error");
}

bool CoreEngine::updateCloudProgress(const std::string& seriesId, const std::string& itemId, int episode, int64_t posMs, int64_t durMs) {
    json payload = {
        {"seriesId", stripPrefix(seriesId)},
        {"itemId", itemId},
        {"episode", episode},
        {"positionMs", posMs},
        {"durationMs", durMs}
    };
    json res = json::parse(QuickJsRuntime::instance().callAccountJson("progressUpdate", payload.dump()), nullptr, false);
    return !res.is_discarded() && res.is_object() && !res.contains("__error");
}

}
