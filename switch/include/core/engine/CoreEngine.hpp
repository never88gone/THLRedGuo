#pragma once

#include <string>
#include <vector>

#include "models/Account.hpp"
#include "models/Category.hpp"
#include "models/Comment.hpp"
#include "models/Drama.hpp"
#include "models/Episode.hpp"

namespace thl {

class CoreEngine {
public:
    static CoreEngine& instance();

    bool initialize();
    bool switchSource(const std::string& sourceId);
    bool reloadSpider();
    bool isReady() const;
    std::string activeSourceId() const;
    std::string activeSourceName() const;
    std::string spiderVersion() const;

    std::vector<CategoryItem> getCategories();
    std::pair<std::vector<DramaItem>, bool> loadCategoryDramas(const std::string& typeId, int page);
    std::vector<DramaItem> searchDramas(const std::string& query, int page = 1);
    std::vector<std::string> getSearchSuggestions(const std::string& query);
    DramaDetail getDramaDetail(const std::string& id, bool* okOut = nullptr);
    std::vector<SeasonInfo> getSeriesSeasons(const std::string& dramaId);
    PlayResult resolvePlayback(const std::string& flag,
                               const std::string& rawUrl,
                               int quality = 1080,
                               const std::string& seriesId = "",
                               const std::string& avoidUrl = "");
    DanmakuPageResult getDanmaku(const std::string& danmakuId, int64_t startMs, int64_t durationMs = 60000);
    std::vector<DramaItem> getFeedDramas(int page = 1, const std::string& session = "");
    std::vector<RankingBoard> getRankingBoards();
    RankingPageResult getRankings(const std::string& boardId, int page = 1);

    CommentPageResult getComments(const std::string& bookId, const std::string& cursor = "", int count = 20);
    CommentReplyPageResult getCommentReplies(const std::string& commentId,
                                             const std::string& bookId,
                                             const std::string& cursor = "",
                                             int count = 20);
    std::vector<DramaItem> getCreatorWorks(const std::string& userId, const std::string& cursor = "", int count = 20);
    AnchorItem getCreatorProfile(const std::string& userId);
    bool setCreatorFollowing(const std::string& userId, int relativeType, bool follow);
    LikedVideoPage getLikedVideos(int offset = 0, int count = 20);
    FollowingCreatorsPage getFollowingCreators(const std::string& userId, int offset = 0, int count = 20);
    std::vector<CloudWatchEntry> getCloudLibrary(bool history, const std::string& userId);
    SubscribePageResult getSubscribeList(int offset = 0, int count = 20);
    bool setSubscribe(const std::string& seriesId, int contentType, int itemType, bool subscribe, const std::string& itemId = "");
    SocialDetailResult getSocialDetail(const std::string& seriesId);
    bool updateCloudFavorite(const std::string& seriesId, bool favorite);
    bool updateEpisodeLike(const std::string& seriesId, const std::string& itemId, bool like);
    bool updateCloudProgress(const std::string& seriesId, const std::string& itemId, int episode, int64_t posMs, int64_t durMs);
};

}
