#pragma once

#include <mutex>
#include <string>
#include <vector>

#include "core/js/SourceManager.hpp"
#include "models/Account.hpp"
#include "models/Category.hpp"
#include "models/Comment.hpp"
#include "models/Drama.hpp"
#include "models/Episode.hpp"

namespace thl {

class QuickJsRuntime {
public:
    static QuickJsRuntime& instance();

    bool loadSource(const JsSourceMeta& source);
    bool reload();
    bool isReady() const { return ready_; }
    const JsSourceMeta& currentMeta() const { return meta_; }

    void setAccountCookie(bool active, const std::string& cookieHeader);
    bool hasCoverFeature();
    std::string resolveCoverJson(const std::string& url);

    std::vector<CategoryItem> getCategories();
    std::pair<std::vector<DramaItem>, bool> getCategoryList(const std::string& tid, int page);
    std::vector<DramaItem> search(const std::string& query, int page);
    std::vector<std::string> getSuggestions(const std::string& query);
    DramaDetail getDetail(const std::string& id, bool* okOut = nullptr);
    std::vector<SeasonInfo> getSeriesSeasons(const std::string& dramaId);
    PlayResult resolvePlay(const std::string& flag,
                           const std::string& rawUrl,
                           int quality,
                           const std::string& seriesId,
                           const std::string& avoidUrl);
    DanmakuPageResult getDanmaku(const std::string& danmakuId, int64_t startMs, int64_t durationMs);
    std::vector<DramaItem> getFeed(int page, const std::string& session);
    std::vector<RankingBoard> getRankingBoards();
    RankingPageResult getRankings(const std::string& boardId, int page);

    std::string callAccountJson(const std::string& action, const std::string& payloadJson);
    std::string buildAccountRequestJson(const std::string& action, const std::string& payloadJson);
    std::string parseAccountResponseJson(const std::string& action, const std::string& bodyText);
    void shutdown();

private:
    QuickJsRuntime() = default;
    ~QuickJsRuntime();

    std::string callBridgeLocked(const std::string& action, const std::string& argsJson);
    void destroyContextLocked();
    void applySigningConfigLocked();

    mutable std::mutex mutex_;
    void* rt_ = nullptr;
    void* ctx_ = nullptr;
    bool ready_ = false;
    JsSourceMeta meta_;
    std::string pendingCookie_;
    bool pendingCookieActive_ = false;
};

}
