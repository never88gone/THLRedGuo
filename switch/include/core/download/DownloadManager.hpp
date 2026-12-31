#pragma once

#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "models/Download.hpp"
#include "models/Drama.hpp"

namespace thl {

class DownloadManager {
public:
    static DownloadManager& instance();

    void load();
    void save() const;

    std::vector<DownloadJob> jobs() const;
    std::string findLocalFile(const std::string& dramaId, int episodeIndex) const;

    int enqueueRange(const DramaDetail& detail, const EpisodeRangeSelection& range, int quality);
    bool enqueueEpisode(const DramaDetail& detail, const EpisodeInfo& ep, int quality);
    void pauseJob(const std::string& jobId);
    void resumeJob(const std::string& jobId);
    void retryJob(const std::string& jobId);
    void removeJob(const std::string& jobId, bool deleteFile = true);
    void clearCompleted();

private:
    void saveLocked() const;
    void pumpQueue();
    void runJob(std::string jobId);

    mutable std::mutex mutex_;
    std::vector<DownloadJob> jobs_;
    std::map<std::string, std::shared_ptr<std::atomic<bool>>> cancelFlags_;
    std::atomic<int> activeCount_{0};
};

}
