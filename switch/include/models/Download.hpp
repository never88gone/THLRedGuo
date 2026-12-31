#pragma once

#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

namespace thl {

enum class DownloadState {
    Queued,
    Downloading,
    Decrypting,
    Paused,
    Completed,
    Failed
};

struct DownloadJob {
    std::string jobId;
    std::string sourceId;
    std::string dramaId;
    std::string dramaTitle;
    std::string coverUrl;
    int episodeIndex = 1;
    std::string episodeTitle;
    std::string episodeId;
    std::string rawUrl;
    std::string flag;
    int quality = 1080;
    std::string localPath;
    int64_t downloadedBytes = 0;
    int64_t totalBytes = 0;
    DownloadState state = DownloadState::Queued;
    std::string errorMessage;
    int64_t createdAtMs = 0;
    int64_t updatedAtMs = 0;

    float progress() const {
        if (state == DownloadState::Completed) return 1.0f;
        if (totalBytes <= 0) return 0.0f;
        float ratio = static_cast<float>(downloadedBytes) / static_cast<float>(totalBytes);
        return ratio < 0.0f ? 0.0f : (ratio > 1.0f ? 1.0f : ratio);
    }
};

struct EpisodeRangeSelection {
    int startEpisode = 1;
    int endEpisode = 1;
    static constexpr int kBatchLimit = 500;

    int count() const {
        return endEpisode >= startEpisode ? (endEpisode - startEpisode + 1) : 0;
    }

    bool exceedsBatchLimit() const {
        return count() > kBatchLimit;
    }

    std::vector<std::pair<int, int>> splitIntoBatches() const {
        std::vector<std::pair<int, int>> batches;
        if (endEpisode < startEpisode) return batches;
        int cur = startEpisode;
        while (cur <= endEpisode) {
            int stop = std::min(endEpisode, cur + kBatchLimit - 1);
            batches.emplace_back(cur, stop);
            cur = stop + 1;
        }
        return batches;
    }
};

}
