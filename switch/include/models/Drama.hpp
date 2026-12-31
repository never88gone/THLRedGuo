#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace thl {

struct DramaItem {
    std::string id;
    std::string title;
    std::string coverUrl;
    std::string remarks;
    int episodeCount = 0;
    std::string intro;
    std::vector<std::string> tags;
    std::string category;
    std::string source;
    std::string author;
    std::string heat;
    std::string onlineDate;
    std::string releaseStatus;
    bool onlineSubscribed = false;
    int contentType = 0;
    int itemType = 0;

    std::string contentTypeLabel() const {
        bool isHongguo = source.empty() || source == "hongguo" || id.rfind("hongguo:", 0) == 0;
        if (!isHongguo) return "";
        if (contentType == 1003) return "合集";
        if (contentType == 1001) return "短视频";
        return "";
    }

    std::string displayCategory() const {
        std::string kind = contentTypeLabel();
        if (!kind.empty() && (category.empty() || category == "短剧")) {
            return kind;
        }
        return category.empty() ? "短剧" : category;
    }
};

struct SeasonInfo {
    std::string seasonId;
    std::string dramaId;
    std::string seasonName;
    int seasonIndex = 0;
    std::string coverUrl;
    int episodeCount = 0;
    std::string releaseStatus;
    bool playable = true;
    bool isSelected = false;
};

struct EpisodeInfo {
    int index = 0;
    std::string title;
    std::string rawUrl;
    std::string episodeId;
    std::string flag;
    bool isFree = true;
    bool isCurrent = false;
};

struct DramaDetail : public DramaItem {
    std::vector<SeasonInfo> seasons;
    std::vector<EpisodeInfo> episodes;
    std::string currentSeasonId;
    bool isFavorited = false;
    int lastWatchEpisode = 0;
    int64_t lastWatchPositionMs = 0;
    int accessibleCount = 0;
};

}
