#pragma once

#include <mutex>
#include <optional>
#include <string>

#include "models/Drama.hpp"
#include "models/Episode.hpp"

namespace thl {

struct PreloadedEpisode {
    std::string dramaId;
    int episodeIndex = 0;
    PlayResult playResult;
    std::string localFilePath;
};

class PlaybackPreloader {
public:
    static PlaybackPreloader& instance();

    void preloadAsync(const std::string& dramaId, const EpisodeInfo& ep, int quality);
    std::optional<PreloadedEpisode> take(const std::string& dramaId, int episodeIndex);
    void clear();

private:
    std::mutex mutex_;
    std::optional<PreloadedEpisode> preloaded_;
};

}
