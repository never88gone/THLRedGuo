#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace thl {

struct AnchorItem {
    std::string userId;
    std::string nickname;
    std::string avatarUrl;
    std::string bio;
    int64_t followerCount = 0;
    int64_t worksCount = 0;
    int relativeType = 2;
    bool isFollowing = false;
};

struct AccountSession {
    bool loggedIn = false;
    std::string userId;
    std::string nickname;
    std::string avatarUrl;
    std::string cookieHeader;
    int64_t updatedAtMs = 0;
};

struct CloudWatchEntry {
    std::string id;
    std::string title;
    std::string coverUrl;
    int episode = 1;
    int episodes = 0;
    int64_t positionMs = 0;
    int64_t durationMs = 0;
    int64_t updatedAtMs = 0;
};

struct LikedVideoItem {
    std::string id;
    std::string seriesId;
    std::string itemId;
    std::string title;
    std::string coverUrl;
    int episode = 1;
};

struct LikedVideoPage {
    std::vector<LikedVideoItem> items;
    int nextOffset = 0;
    bool hasMore = false;
};

struct FollowingCreatorsPage {
    std::vector<AnchorItem> items;
    int nextOffset = 0;
    bool hasMore = false;
};

struct SubscribeDramaItem {
    std::string id;
    std::string itemId;
    std::string title;
    std::string coverUrl;
    std::string onlineDate;
    int contentType = 1002;
    int itemType = 1;
};

struct SubscribePageResult {
    std::vector<SubscribeDramaItem> items;
    int nextOffset = 0;
    bool hasMore = false;
};

struct SocialEpisodeState {
    std::string itemId;
    bool liked = false;
    int64_t likeCount = 0;
};

struct SocialDetailResult {
    std::string seriesId;
    bool favorited = false;
    int64_t favoriteCount = 0;
    std::map<std::string, SocialEpisodeState> episodes;
};

}
